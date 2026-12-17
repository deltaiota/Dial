import AppKit
import Defaults
import SFSafeSymbols
import TranslateKit

@MainActor
final class MediaActionController {
    private enum Route {
        case player(MediaTarget)
        case keys
        case unavailable(MediaNotice)
    }

    private enum Job {
        case seek(Seek)
        case command(MediaTarget, MediaCommand, Int)
    }

    @MainActor
    private final class Seek {
        let target: MediaTarget
        var state: PlaybackState?
        var initialOffset = 0.0
        var dirty = false
        var scheduled = false
        var finished = false
        var failed = false
        var nextWrite = ContinuousClock.now

        init(_ target: MediaTarget) { self.target = target }

        func move(by seconds: Double) {
            if var state {
                let position = min(state.duration, max(0, state.position + seconds))
                guard position != state.position else { return }
                state.position = position
                self.state = state
                dirty = true
            } else {
                initialOffset += seconds
            }
        }
    }

    private struct Turn {
        let route: Route
        let seek: Seek?
    }

    private let transport: any MediaTransport
    private let running: @MainActor () -> [MediaTarget]
    private let destination: @MainActor () -> MediaDestination
    private let sendKey: @MainActor (MediaCommand) -> Void
    private lazy var session = RotationSession<Turn> { turn in turn.seek?.finished = true }
    private var queue: [Job] = []
    private var worker: Task<Void, Never>?
    var onHUDChange: ((ActionHUD?) -> Void)?

    init(
        transport: any MediaTransport = AppleEventTransport(),
        running: @escaping @MainActor () -> [MediaTarget] = MediaTarget.running,
        destination: @escaping @MainActor () -> MediaDestination = { Defaults[.mediaDestination] },
        sendKey: @escaping @MainActor (MediaCommand) -> Void = SystemKeyController.sendMediaKey
    ) {
        self.transport = transport
        self.running = running
        self.destination = destination
        self.sendKey = sendKey
    }

    func perform(_ gesture: DialGesture) {
        switch gesture {
        case let .rotation(delta, velocity):
            rotate(delta: delta, velocity: velocity)
        case let .pressRotation(delta, _):
            guard delta != 0 else { return }
            let turn = session.update(pressed: true) { beginTurn(pressed: true) }
            dispatch(delta > 0 ? .next : .previous, count: abs(delta), route: turn.route)
        case .click, .doubleClick:
            session.finish()
            dispatch(gesture == .click ? .toggle : .next, count: 1, route: resolve())
        case .pressingChanged, .interactionEnded, .clickPending:
            session.finish()
        case .cancelled, .menuBegan: cancel()
        case .menuChanged, .menuCommitted: break
        }
    }

    private func rotate(delta: Int, velocity: Double) {
        guard delta != 0 else { return }
        let turn = session.update(pressed: false) { beginTurn(pressed: false) }
        guard let seek = turn.seek, !seek.failed else { return }
        seek.move(by: Self.seconds(delta: delta, velocity: velocity))
        if let state = seek.state { onHUDChange?(.playback(state)) }
        if !seek.scheduled {
            seek.scheduled = true
            enqueue(.seek(seek))
        }
    }

    func finishTurn() { session.finish() }

    func cancel() {
        session.cancel()
        worker?.cancel()
        worker = nil
        queue.removeAll()
    }

    func drain() async { await worker?.value }

    static func seconds(delta: Int, velocity: Double) -> Double {
        // Slow, normal and fast turns span 15, 60 and 180 seconds per revolution.
        let speed = abs(velocity)
        let span = speed <= 180 ? 15 + speed / 4 : min(180, 60 + (speed - 180) / 4.5)
        return Double(delta) * span / 360
    }

    private func resolve() -> Route {
        let selection = destination()
        if selection == .systemKeys { return .keys }
        do {
            return try .player(MediaTarget.resolve(running(), preferred: selection.player))
        } catch {
            return .unavailable(error)
        }
    }

    private func beginTurn(pressed: Bool) -> Turn {
        let route = resolve()
        if !pressed {
            switch route {
            case let .player(target): return Turn(route: route, seek: Seek(target))
            case .keys: onHUDChange?(.mediaNotice(.unsupported))
            case let .unavailable(reason): onHUDChange?(.mediaNotice(reason))
            }
        }
        return Turn(route: route, seek: nil)
    }

    private func dispatch(_ command: MediaCommand, count: Int, route: Route) {
        switch route {
        case .keys:
            for _ in 0 ..< count { sendKey(command) }
            onHUDChange?(command.feedback)
        case let .unavailable(reason): onHUDChange?(.mediaNotice(reason))
        case let .player(target):
            if target.player == .quickTime, command != .toggle {
                onHUDChange?(.mediaNotice(.unsupported))
                return
            }
            enqueue(.command(target, command, count))
        }
    }

    private func enqueue(_ job: Job) {
        queue.append(job)
        guard worker == nil else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            while !queue.isEmpty, !Task.isCancelled {
                let job = queue.removeFirst()
                do {
                    try await execute(job)
                } catch {
                    guard !Task.isCancelled else { return }
                    if case let .seek(seek) = job { seek.failed = true }
                    let notice: MediaNotice = switch error {
                    case MediaFailure.unauthorized: .needsAccess
                    case MediaFailure.unsupported: .unsupported
                    default: .unavailable
                    }
                    onHUDChange?(.mediaNotice(notice))
                }
            }
            if !Task.isCancelled { worker = nil }
        }
    }

    private func execute(_ job: Job) async throws {
        switch job {
        case let .seek(seek):
            try await flush(seek)
            seek.scheduled = false
        case let .command(target, command, count):
            for _ in 0 ..< count {
                try Task.checkCancellation()
                try await transport.send(command, to: target)
            }
            try Task.checkCancellation()
            guard queue.isEmpty else { return }
            let state = try? await transport.snapshot(target)
            guard !Task.isCancelled, queue.isEmpty else { return }
            onHUDChange?(state.map(ActionHUD.playback) ?? command.feedback)
        }
    }

    private func flush(_ seek: Seek) async throws {
        if seek.state == nil {
            let initial = try await transport.snapshot(seek.target)
            try Task.checkCancellation()
            seek.state = initial
            seek.move(by: seek.initialOffset)
            if let state = seek.state, queue.isEmpty { onHUDChange?(.playback(state)) }
        }
        while seek.dirty {
            if !seek.finished, seek.nextWrite > .now {
                try await Task.sleep(until: seek.nextWrite, clock: .continuous)
            }
            try Task.checkCancellation()
            guard let request = seek.state else { return }
            seek.dirty = false
            seek.nextWrite = .now + .milliseconds(50)
            let confirmed = try await transport.seek(request.position, itemID: request.itemID, on: seek.target)
            try Task.checkCancellation()
            guard confirmed.itemID == request.itemID else { throw MediaFailure.itemChanged }
            // Never overwrite a newer local target with an older acknowledgement.
            if !seek.dirty {
                seek.state = confirmed
                if queue.isEmpty { onHUDChange?(.playback(confirmed)) }
            }
        }
    }
}

private extension MediaCommand {
    var feedback: ActionHUD {
        switch self {
        case .toggle: .symbol(.playpauseFill, label: #tk("Play or pause"))
        case .next: .symbol(.forwardEndFill, label: #tk("Next track"))
        case .previous: .symbol(.backwardEndFill, label: #tk("Previous track"))
        }
    }
}
