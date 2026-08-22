@testable import Dial
import Testing

@MainActor
struct HIDDeviceManagerLifecycleTests {
    @Test func repeatedReconnectsDoNotOverlapManagers() async {
        let device = SurfaceDialDevice.shared
        if device.connectionState == .stopped {
            device.start()
        }

        for _ in 0 ..< 8 {
            device.reconnect()
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(300))

        if case let .failed(failure) = device.connectionState {
            Issue.record("Reconnect failed: \(failure.operation.rawValue) \(failure.code)")
        }
    }

    @Test func hapticReportsUseDistinctProtocolModes() {
        let disabledDetents = HIDDeviceManager.detentReport(for: .none)
        let steppedDetents = HIDDeviceManager.detentReport(for: .stepped(stepsPerRotation: 8))
        let continuousRotation = HIDDeviceManager.outputReport(mode: .continuous, repetitions: 1)
        let steppedPulse = HIDDeviceManager.outputReport(mode: .buzz, repetitions: 1)
        let stoppedRotation = HIDDeviceManager.outputReport(mode: .none, repetitions: 1)

        #expect(disabledDetents[4] == 0x02)
        #expect(steppedDetents[4] == 0x03)
        #expect(steppedDetents[1] == 8)
        #expect(steppedDetents[2] == 0)
        #expect(continuousRotation == [0x01, 0x00, 0x04, 0x00, 0x00])
        #expect(steppedPulse == [0x01, 0x00, 0x03, 0x00, 0x00])
        #expect(stoppedRotation == [0x01, 0x00, 0x02, 0x00, 0x00])
        #expect(DialRotationFeedback.none.subdivisionsPerRotation == 360)
        #expect(DialRotationFeedback.continuous.subdivisionsPerRotation == 360)
        #expect(DialRotationFeedback.stepped(stepsPerRotation: 8).subdivisionsPerRotation == 8)
        #expect(DialRotationFeedback.stepped(stepsPerRotation: 4000).subdivisionsPerRotation == 3600)
    }

    @Test func steppedHapticGateRejectsOverlappingPlayback() {
        var gate = HapticPlaybackGate()

        let firstPlayback = gate.begin()
        let overlappingPlayback = gate.begin()
        gate.end()
        let playbackAfterCompletion = gate.begin()

        #expect(firstPlayback)
        #expect(!overlappingPlayback)
        #expect(playbackAfterCompletion)
    }
}
