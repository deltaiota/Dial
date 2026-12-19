import AudioToolbox
import CoreAudio
import Foundation

protocol VolumeOutput {
    var id: AudioDeviceID { get }
    var volume: Float? { get }
    var muted: Bool? { get }
    func setVolume(_ value: Float) -> Bool
    func setMuted(_ value: Bool)
}

private struct SystemVolumeOutput: VolumeOutput {
    let id: AudioDeviceID
    private let level = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    init?() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        self.id = device
    }

    var volume: Float? { read(level).map { Float(bitPattern: $0) } }
    var muted: Bool? { read(kAudioDevicePropertyMute).map { $0 != 0 } }
    func setVolume(_ value: Float) -> Bool { write(level, value.bitPattern) }
    func setMuted(_ value: Bool) { _ = write(kAudioDevicePropertyMute, value ? 1 : 0) }

    private func output(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private func read(_ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = output(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func write(_ selector: AudioObjectPropertySelector, _ value: UInt32) -> Bool {
        var address = output(selector)
        var writable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(id, &address, &writable) == noErr, writable.boolValue else { return false }
        var value = value
        return AudioObjectSetPropertyData(id, &address, 0, nil, 4, &value) == noErr
    }
}

struct VolumeFeedback: Sendable {
    let level: Float
    let muted: Bool
    let reachedLimit: Bool
}

struct VolumeMixer {
    private var deviceID: AudioDeviceID?
    private var lastReadback: Float?
    private var target = 0.0

    mutating func apply(_ gestures: [DialGesture], on output: any VolumeOutput) -> VolumeFeedback? {
        let current = output.volume
        let muted = output.muted
        var nextMute = muted
        if let current, current.isFinite, deviceID != output.id || lastReadback != current {
            deviceID = output.id
            target = Double(current)
        }
        var next = target
        var reachedLimit = false
        for gesture in gestures {
            if gesture == .click {
                nextMute?.toggle()
            } else if let turn = gesture.rotation, current?.isFinite == true {
                // Clamp in input order: overshooting a limit must not absorb the first reverse tick.
                let previous = next
                next = min(1, max(0, next + Double(turn.delta) / (turn.isPressed ? 1800 : 360)))
                if previous != next, next == 0 || next == 1 { reachedLimit = true }
                if turn.delta > 0, nextMute == true { nextMute = false }
            }
        }

        var level = current
        guard !Task.isCancelled else { return nil }
        if next != target {
            guard output.setVolume(Float(next)) else { return nil }
            // Keep sub-step motion on devices that round writes to hardware levels.
            target = next
            level = output.volume
            lastReadback = level
        }
        var actualMute = muted
        if let nextMute, nextMute != muted, !Task.isCancelled {
            output.setMuted(nextMute)
            actualMute = output.muted
        }
        guard let level, level.isFinite else { return nil }
        return VolumeFeedback(level: level, muted: actualMute == true, reachedLimit: reachedLimit)
    }
}

private actor SystemVolumeMixer {
    private var mixer = VolumeMixer()

    func apply(_ gestures: [DialGesture]) -> VolumeFeedback? {
        guard !Task.isCancelled, let output = SystemVolumeOutput(), !Task.isCancelled else { return nil }
        return mixer.apply(gestures, on: output)
    }
}

@MainActor
final class VolumeActionController {
    private let apply: @Sendable ([DialGesture]) async -> VolumeFeedback?
    private var pending: [DialGesture] = []
    private var worker: Task<Void, Never>?
    private var nextWrite = ContinuousClock.now
    private var hapticsEnabled = false
    var onFeedback: ((VolumeFeedback, Bool) -> Void)?

    convenience init() {
        let mixer = SystemVolumeMixer()
        self.init { await mixer.apply($0) }
    }

    init(apply: @escaping @Sendable ([DialGesture]) async -> VolumeFeedback?) {
        self.apply = apply
    }

    func perform(_ gesture: DialGesture, hapticsEnabled: Bool) {
        guard gesture.rotation != nil || gesture == .click else { return }
        pending.append(gesture)
        self.hapticsEnabled = hapticsEnabled
        guard worker == nil else { return }
        worker = Task { [weak self] in await self?.flush() }
    }

    private func flush() async {
        var batch: [DialGesture] = []
        while !Task.isCancelled, !pending.isEmpty {
            if nextWrite > .now {
                try? await Task.sleep(until: nextWrite, clock: .continuous)
                guard !Task.isCancelled else { return }
            }
            swap(&batch, &pending)
            let pulse = hapticsEnabled
            nextWrite = .now + .seconds(1.0 / 60)
            let result = await apply(batch)
            guard !Task.isCancelled else { return }
            if let result { onFeedback?(result, pulse) }
            batch.removeAll(keepingCapacity: true)
        }
        if !Task.isCancelled { worker = nil }
    }

    func cancel() {
        worker?.cancel()
        worker = nil
        pending.removeAll()
        nextWrite = .now
    }

    #if DEBUG
        func drain() async { await worker?.value }
    #endif
}
