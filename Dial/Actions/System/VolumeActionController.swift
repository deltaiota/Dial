import AudioToolbox
import CoreAudio

@MainActor
protocol VolumeOutput {
    var id: AudioDeviceID { get }
    var volume: Float? { get }
    var muted: Bool? { get }
    func setVolume(_ value: Float) -> Bool
    func setMuted(_ value: Bool)
}

@MainActor
struct SystemVolumeOutput: VolumeOutput {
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

@MainActor
struct VolumeActionController {
    private var deviceID: AudioDeviceID?
    private var lastReadback: Float?
    private var target = 0.0

    /// Keep sub-step motion on devices that round writes to hardware levels.
    mutating func perform(_ gesture: DialGesture, on output: any VolumeOutput) -> Bool {
        if gesture == .click {
            if let muted = output.muted { output.setMuted(!muted) }
            return false
        }
        guard let turn = gesture.rotation, turn.delta != 0, let current = output.volume else { return false }
        if deviceID != output.id || lastReadback != current {
            deviceID = output.id
            target = Double(current)
        }
        let previous = target
        let next = min(1, max(0, previous + Double(turn.delta) / (turn.isPressed ? 1800 : 360)))
        if next != previous {
            guard output.setVolume(Float(next)) else { return false }
            target = next
            lastReadback = output.volume
        }
        if turn.delta > 0, output.muted == true { output.setMuted(false) }
        return next != previous && (next == 0 || next == 1)
    }
}
