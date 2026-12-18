@testable import Dial
import Foundation
import Testing

@MainActor
struct HIDDeviceManagerLifecycleTests {
    @Test func repeatedReconnectsDoNotOverlapManagers() async {
        #expect(SurfaceDialDevice.shared.connectionState == .stopped)
        // Exercise IOHIDManager cancellation without seizing an attached Surface Dial.
        let device = SurfaceDialDevice(manager: .init(serialNumber: UUID().uuidString))
        device.start()
        defer { device.stop() }

        for _ in 0 ..< 8 {
            device.reconnect()
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(300))

        if case let .failed(failure) = device.connectionState {
            Issue.record("Reconnect failed: \(failure.operation.rawValue) \(failure.code)")
        }
    }

    @Test func releasingOwnerDuringReconnectFinishesCancellation() async throws {
        weak var released: HIDDeviceManager?
        do {
            let manager = HIDDeviceManager(serialNumber: UUID().uuidString)
            released = manager
            manager.start()
            manager.restart()
            manager.stop()
        }
        for _ in 0 ..< 100 where released != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(released == nil)
    }

    @Test func hapticReportsUseDistinctProtocolModes() {
        let rotation = HIDDeviceManager.rotationReport
        let continuousRotation = HIDDeviceManager.outputReport(mode: .continuous, repetitions: 1)
        let steppedPulse = HIDDeviceManager.outputReport(mode: .buzz, repetitions: 1)
        let stoppedRotation = HIDDeviceManager.outputReport(mode: .none, repetitions: 1)

        #expect(Int(rotation[1]) | (Int(rotation[2]) << 8) == 360)
        #expect(rotation[4] == 0x02)
        #expect(continuousRotation == [0x01, 0x00, 0x04, 0x00, 0x00])
        #expect(steppedPulse == [0x01, 0x00, 0x03, 0x00, 0x00])
        #expect(stoppedRotation == [0x01, 0x00, 0x02, 0x00, 0x00])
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
