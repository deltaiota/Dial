@testable import Dial
import Foundation
import IOKit.hid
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
        let rotation = HapticPlayback.configuration
        let continuousRotation = HapticPlayback.Command.continuous.bytes
        let steppedPulse = HapticPlayback.Command.click(1).bytes
        let stoppedRotation = HapticPlayback.Command.stop.bytes

        #expect(Int(rotation[1]) | (Int(rotation[2]) << 8) == 360)
        #expect(rotation[4] == 0x02)
        #expect(continuousRotation == [0x01, 0x00, 0x04, 0x00, 0x00])
        #expect(steppedPulse == [0x01, 0x00, 0x03, 0x00, 0x00])
        #expect(stoppedRotation == [0x01, 0x00, 0x02, 0x00, 0x00])
    }

    @Test func steppedHapticGateRejectsOverlappingPlayback() {
        var feedback = HapticPlayback()
        let start = ContinuousClock.now
        feedback.click(2, at: start)
        #expect(feedback.take(at: start) == .click(2))
        feedback.click(1, at: start + .milliseconds(46))
        #expect(feedback.take(at: start + .milliseconds(46)) == nil)
        feedback.click(1, at: start + .milliseconds(100))
        #expect(feedback.take(at: start + .milliseconds(100)) == .click(1))
    }

    @Test func sustainedScrollRenewsBeforeHardwareCutoffButNeverWhenIdle() {
        var feedback = HapticPlayback()
        let start = ContinuousClock.now
        let cutoff = Duration.seconds(Int(HapticPlayback.configuration[5]))
        feedback.start()
        #expect(feedback.take(at: start) == .continuous)
        var last = start
        var renewals = 0
        for frame in 1 ... 12000 {
            let now = start + .milliseconds(frame * 10)
            feedback.rotation(at: now)
            if let command = feedback.take(at: now) {
                #expect(command == .continuous)
                #expect(now - last >= .seconds(1) && now - last < cutoff)
                last = now
                renewals += 1
            }
        }
        #expect(renewals >= 24)
        #expect(feedback.take(at: last + .seconds(10)) == nil)
        feedback.stop()
        #expect(feedback.take(at: last + .seconds(10)) == .stop)
        feedback.rotation(at: last + .seconds(20))
        #expect(feedback.take(at: last + .seconds(20)) == nil)
        feedback.start()
        #expect(feedback.take(at: last + .seconds(21)) == .continuous)
    }

    @Test func cancelledRenewalCannotRestartMotorBehindABlockedWrite() {
        var feedback = HapticPlayback()
        let start = ContinuousClock.now
        feedback.start()
        #expect(feedback.take(at: start) == .continuous)
        feedback.rotation(at: start + .seconds(4))
        feedback.stop()
        feedback.start()
        feedback.stop()
        #expect(feedback.take(at: start + .seconds(5)) == .stop)
        #expect(feedback.take(at: start + .seconds(6)) == nil)
    }

    @Test func failedBuzzCanRecoverOnMotionWithoutFloodingBluetooth() {
        var feedback = HapticPlayback()
        let start = ContinuousClock.now
        feedback.start()
        #expect(feedback.take(at: start) == .continuous)
        feedback.failed(.continuous, at: start)
        feedback.rotation(at: start + .milliseconds(10))
        #expect(feedback.take(at: start + .milliseconds(10)) == nil)
        feedback.rotation(at: start + .milliseconds(400))
        #expect(feedback.take(at: start + .milliseconds(400)) == .continuous)
    }

    @Test func restoresResolutionOnceForSustainedZeroesAfterAStallButNotForNormalHolds() {
        let moving = SurfaceDialReport(buttonState: .pressed, rotationDelta: 2, timestamp: 1, bytes: Data())
        let held = SurfaceDialReport(buttonState: .pressed, rotationDelta: 0, timestamp: 2, bytes: Data())
        let start = ContinuousClock.now
        for delayed in [false, true] {
            var health = RotationStreamHealth()
            let first = health.shouldReconfigure(moving, at: start, delayed: delayed, canWrite: true)
            #expect(!first)
            var refreshes: [Int] = []
            for step in 1 ... 100 {
                let refresh = health.shouldReconfigure(held, at: start + .milliseconds(step * 50), delayed: false, canWrite: step > 22)
                if refresh { refreshes.append(step) }
            }
            #expect(refreshes == (delayed ? [23] : []))
        }
    }

    @Test func fivePressedRotationsCanRecoverAgainWithoutASecondQueueStall() {
        var health = RotationStreamHealth()
        var now = ContinuousClock.now
        let moving = SurfaceDialReport(buttonState: .pressed, rotationDelta: 2, timestamp: 1, bytes: Data())
        let held = SurfaceDialReport(buttonState: .pressed, rotationDelta: 0, timestamp: 2, bytes: Data())
        var refreshes = 0
        for _ in 0 ..< 2 {
            for _ in 0 ..< 900 {
                now += .milliseconds(5)
                if health.shouldReconfigure(moving, at: now, delayed: false, canWrite: true) { Issue.record("Interrupted valid motion") }
            }
            for _ in 0 ..< 60 {
                now += .milliseconds(50)
                if health.shouldReconfigure(held, at: now, delayed: false, canWrite: true) { refreshes += 1 }
            }
        }
        #expect(refreshes == 2)
    }

    @Test func outputTimeoutDoesNotDisconnectHealthyInput() {
        var recovery = HIDRecovery()
        recovery.beganWrite()
        recovery.receivedInput()
        let timeout = HIDDeviceManager.HIDFailure(operation: .outputReport, code: kIOReturnTimeout)
        #expect(recovery.action(for: timeout) == .keepInput)
        #expect(recovery.action(for: .init(operation: .outputReport, code: kIOReturnError)) == .keepInput)
        recovery.beganWrite()
        #expect(recovery.action(for: timeout) == .restart)
        #expect(recovery.action(for: .init(operation: .featureReport, code: kIOReturnNotOpen)) == .fail)
        recovery.receivedInput()
        #expect(recovery.action(for: .init(operation: .inputReport, code: kIOReturnAborted)) == .restart)
        #expect(recovery.action(for: .init(operation: .openManager, code: kIOReturnExclusiveAccess)) == .fail)
    }
}
