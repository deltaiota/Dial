import AppKit
import Foundation

nonisolated enum BrightnessFeedback: Sendable {
    case level(BrightnessLevel, all: Bool, reachedLimit: Bool)
    case keys([DialGesture], beginsTurn: Bool)
    case unavailable
}

@MainActor
final class BrightnessAdjustment {
    typealias Resolve = @MainActor (BrightnessTarget) -> [BrightnessDisplay]
    var onFeedback: ((BrightnessFeedback, Bool) -> Void)?

    private final class Turn {
        let displays: [BrightnessDisplay]
        let all: Bool
        var levels: [BrightnessLevel] = []
        var pending: [DialGesture] = []
        var ready = false
        var usesKeys = false
        var finished = false
        var dirty = false
        var haptics = false
        var nextWrite = ContinuousClock.now
        var lastInput = ContinuousClock.now

        init(_ displays: [BrightnessDisplay], all: Bool) {
            self.displays = displays
            self.all = all
        }
    }

    private let hardware: any BrightnessHardware
    private let resolve: Resolve
    private var turn: Turn?
    private var waiting: [Turn] = []
    private var worker: Task<Void, Never>?
    private var lastLevels: [UUID: (target: Double, measured: Double)] = [:]
    private var generation = 0
    private var displayObserver: Task<Void, Never>?
    private var interrupted = false

    init(hardware: any BrightnessHardware = DisplayBrightnessHardware(), resolve: @escaping Resolve = { $0.snapshot() }) {
        self.hardware = hardware
        self.resolve = resolve
    }

    deinit { displayObserver?.cancel() }

    private func observeDisplays() {
        guard displayObserver == nil, let device = hardware as? DisplayBrightnessHardware else { return }
        displayObserver = Task { [weak self] in
            let changes = NotificationCenter.default.notifications(named: NSApplication.didChangeScreenParametersNotification)
            for await _ in changes {
                guard let self else { return }
                interruptForDisplayChange()
                await device.invalidate()
            }
        }
    }

    func perform(_ gesture: DialGesture, target: BrightnessTarget, hapticsEnabled: Bool) {
        guard !interrupted, gesture.rotation != nil else { return }
        if turn == nil || turn?.finished == true {
            observeDisplays()
            let next = Turn(resolve(target), all: target == .all)
            if worker != nil { waiting.append(next) }
            turn = next
        }
        guard let turn else { return }
        turn.haptics = hapticsEnabled
        turn.lastInput = .now
        if !turn.ready {
            turn.pending.append(gesture)
        } else if turn.levels.isEmpty {
            if turn.usesKeys { onFeedback?(.keys([gesture], beginsTurn: false), hapticsEnabled) }
            return
        } else {
            update(turn, gestures: CollectionOfOne(gesture))
        }
        schedule()
    }

    func finishTurn() {
        interrupted = false
        guard let turn, !turn.finished else { return }
        turn.finished = true
        schedule()
    }

    func interruptForDisplayChange() {
        let wasActive = interrupted || turn?.finished == false
        cancel()
        interrupted = wasActive
    }

    func cancel() {
        interrupted = false
        generation &+= 1
        worker?.cancel()
        worker = nil
        turn = nil
        lastLevels.removeAll()
        waiting.removeAll()
    }

    private func schedule() {
        guard worker == nil, let first = turn else { return }
        let generation = generation
        worker = Task { [weak self] in
            guard let self else { return }
            var active = first
            while !Task.isCancelled {
                await flush(active)
                guard self.generation == generation else { return }
                guard !waiting.isEmpty else { break }
                active = waiting.removeFirst()
            }
            worker = nil
        }
    }

    private func prepare(_ active: Turn) async {
        active.levels = await hardware.open(active.displays)
        guard !Task.isCancelled else { return }
        active.ready = true
        defer { active.pending.removeAll() }
        guard !active.levels.isEmpty else {
            guard active === turn else { return }
            active.usesKeys = !active.all && active.displays.first?.isBuiltIn == true
            let feedback: BrightnessFeedback = active.usesKeys ? .keys(active.pending, beginsTurn: true) : .unavailable
            onFeedback?(feedback, active.haptics)
            return
        }
        for index in active.levels.indices {
            let level = active.levels[index]
            if let last = lastLevels[level.display.uuid], last.measured == level.value {
                active.levels[index].value = last.target
            }
        }
        update(active, gestures: active.pending)
    }

    private func flush(_ active: Turn) async {
        if !active.ready { await prepare(active) }
        guard !Task.isCancelled else { return }
        while active.dirty {
            if active.nextWrite > .now {
                try? await Task.sleep(until: active.nextWrite, clock: .continuous)
            }
            guard !Task.isCancelled else { return }
            active.dirty = false
            active.nextWrite = .now + .seconds(1.0 / 60)
            let failed = await hardware.write(active.levels)
            guard !Task.isCancelled else { return }
            if !failed.isEmpty {
                active.levels.removeAll { failed.contains($0.display.uuid) }
                if active === turn { show(active) }
                if active.levels.isEmpty { return }
            }
        }
        guard active.finished, active === turn else { return }
        if !active.levels.isEmpty { await reconcile(active) }
        if active === turn { turn = nil }
    }

    private func reconcile(_ active: Turn) async {
        let measured = await hardware.readback()
        guard !Task.isCancelled, active === turn else { return }
        lastLevels.removeAll(keepingCapacity: true)
        for output in measured {
            guard let sent = active.levels.first(where: { $0.display == output.display }) else { continue }
            // Carry only sub-percent rounding, never an ignored write or an external level change.
            if abs(sent.value - output.value) <= 0.005 {
                lastLevels[output.display.uuid] = (sent.value, output.value)
            }
        }
        // Late verification must not reopen a HUD that has already timed out.
        guard ContinuousClock.now - active.lastInput < ActionHUDTiming.idle else { return }
        if let reference = active.levels.first, let actual = measured.first(where: { $0.display == reference.display }) {
            if reference.value != actual.value { onFeedback?(.level(actual, all: active.all, reachedLimit: false), false) }
        } else {
            onFeedback?(.unavailable, false)
        }
    }

    private func update(_ active: Turn, gestures: some Sequence<DialGesture>) {
        var pulse = false
        for gesture in gestures {
            guard let motion = gesture.rotation else { continue }
            let delta = Double(motion.delta) / (motion.isPressed ? 1800 : 360)
            for index in active.levels.indices {
                let old = active.levels[index].value
                let next = min(1, max(0, old + delta))
                guard next != old else { continue }
                active.levels[index].value = next
                active.dirty = true
                if index == 0, next == 0 || next == 1 { pulse = true }
            }
        }
        if active === turn { show(active, pulse: pulse) }
    }

    private func show(_ active: Turn, pulse: Bool = false) {
        guard ContinuousClock.now - active.lastInput < ActionHUDTiming.idle else { return }
        guard let reference = active.levels.first else {
            onFeedback?(.unavailable, false)
            return
        }
        onFeedback?(.level(reference, all: active.all, reachedLimit: pulse), active.haptics)
    }

    #if DEBUG
        func drain() async { await worker?.value }
    #endif
}
