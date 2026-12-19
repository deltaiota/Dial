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

extension LevelAdjustmentQueue where Feedback == VolumeFeedback {
    convenience init() {
        let mixer = SystemVolumeMixer()
        self.init { batch, _ in await mixer.apply(batch) }
    }
}
