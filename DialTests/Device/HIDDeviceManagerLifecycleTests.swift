@testable import Dial
import Foundation
import IOKit.hid
import Testing

private extension RotationStreamHealth {
    mutating func shouldReconfigure(
        _ report: SurfaceDialReport, at now: ContinuousClock.Instant, delayed: Bool, canWrite: Bool
    ) -> Bool {
        record(report, at: now, delayed: delayed)
        return canWrite && takeRecovery(at: now) != nil
    }
}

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

        #expect(Int(rotation[1]) | (Int(rotation[2]) << 8) == 3600)
        #expect(rotation[4] == 0)
        #expect(HIDReportWrite.Request.resetResolution(.degrees).bytes == [1, 104, 1, 0, 2, 5, 80, 0])
        #expect(HIDReportWrite.Request.restoreResolution(.tenths).bytes == rotation)
        let wholeDegrees = HIDReportWrite.Request.configure(.degrees).bytes
        #expect(wholeDegrees == [1, 104, 1, 0, 0, 5, 80, 0])
        #expect(HIDReportWrite.Request.restoreResolution(.degrees).bytes == wholeDegrees)
        #expect(HIDReportWrite.Request.adjustResolution(.twoDegrees).bytes == [1, 180, 0, 0, 0, 5, 80, 0])
        #expect(HIDReportWrite.Request.adjustResolution(.degrees).bytes == wholeDegrees)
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

    @Test(arguments: [false, true]) func fadingPressedInputAcrossTimeBucketsRearmsOnce(released: Bool) {
        var health = RotationStreamHealth()
        var now = ContinuousClock.now
        var refreshes = 0
        func input(_ ticks: Int, pressed: Bool = true, after milliseconds: Int) {
            now += .milliseconds(milliseconds)
            let report = SurfaceDialReport(
                buttonState: pressed ? .pressed : .released,
                rotationDelta: ticks,
                timestamp: 0,
                bytes: Data(),
                resolution: .tenths
            )
            if health.shouldReconfigure(report, at: now, delayed: false, canWrite: true) { refreshes += 1 }
        }
        // Four seconds with increasingly sparse nonzero deltas, never a full turn in a two-second bucket.
        for second in 0 ..< 4 {
            for index in 0 ..< 200 { input(index.isMultiple(of: second + 1) ? 7 : 0, after: 5) }
        }
        #expect(refreshes == 0)
        if released { input(0, pressed: false, after: 20) }
        for _ in 0 ..< 80 { input(0, after: 50) }
        #expect(refreshes == 1)
        input(-20, after: 5)
        for _ in 0 ..< 40 { input(0, after: 50) }
        #expect(refreshes == 1)
    }

    @Test(arguments: [0, 118]) func rotationRateZeroesRecoverPromptlyWithoutInterruptingNormalHolds(busyFrames: Int) {
        var health = RotationStreamHealth()
        let start = ContinuousClock.now
        let movement = SurfaceDialReport(buttonState: .pressed, rotationDelta: -2, timestamp: 0, bytes: Data(), resolution: .tenths)
        let held = SurfaceDialReport(buttonState: .pressed, rotationDelta: 0, timestamp: 0, bytes: Data(), resolution: .tenths)
        _ = health.shouldReconfigure(movement, at: start, delayed: false, canWrite: true)
        var refreshes: [Int] = []
        for frame in 1 ... 200 {
            if health.shouldReconfigure(held, at: start + .milliseconds(frame * 5), delayed: false, canWrite: frame > busyFrames) {
                refreshes.append(frame)
            }
        }
        #expect(refreshes == [max(100, busyFrames + 1)])
        _ = health.shouldReconfigure(movement, at: start + .seconds(2), delayed: false, canWrite: true)
        for frame in 1 ... 40 {
            let now = start + .seconds(2) + .milliseconds(frame * 50)
            if health.shouldReconfigure(held, at: now, delayed: false, canWrite: true) { Issue.record("Reconfigured a stationary press") }
        }
    }

    @Test func pressedHeartbeatExpiresOnceAndReleaseDisarmsIt() async {
        let queue = DispatchQueue(label: "DialTests.held-button")
        let (events, continuation) = AsyncStream<String>.makeStream()
        let monitor = PressedReportWatchdog(queue: queue, timeout: .milliseconds(40)) {
            continuation.yield("timeout")
        }
        queue.async {
            monitor.receive(.pressed)
            monitor.receive(.released)
        }
        queue.asyncAfter(deadline: .now() + .milliseconds(80)) {
            continuation.yield("press")
            monitor.receive(.pressed)
        }
        queue.asyncAfter(deadline: .now() + .milliseconds(100)) { monitor.receive(.pressed) }
        queue.asyncAfter(deadline: .now() + .milliseconds(130)) { continuation.yield("still held") }
        queue.asyncAfter(deadline: .now() + .milliseconds(260)) {
            monitor.receive(.released)
            continuation.finish()
        }
        var observed: [String] = []
        for await event in events { observed.append(event) }
        #expect(observed == ["press", "still held", "timeout"])
    }

    #if DEBUG
        @Test func motionSampleDistinguishesReversalFromZeroInputAndCountsTouchIndependently() throws {
            var sample = HIDMotionSample()
            let parser = SurfaceDialReportParser(resolution: .tenths)
            let start = ContinuousClock.now
            for (index, delta) in [0, -12, 0, 8, 0, 0].enumerated() {
                let flags: UInt8 = index == 0 ? 1 : 3
                let report = try parser.parse(Data([1, flags, UInt8(truncatingIfNeeded: delta), delta < 0 ? 255 : 0, 10, 11, 12, 13, 58]))
                let now = start + .milliseconds(index * 10)
                #expect(sample.boundary(before: report, at: now) == nil)
                sample.record(report, at: now)
                if index == 2 { sample.recordFeedback(at: now) }
            }
            let result = sample.summary(at: start + .milliseconds(50))
            #expect(result.contains("tenths=-4 travel=20"))
            #expect(result.contains("frames=6 moving=2 trailingZeroes=2"))
            #expect(result.contains("touch=5 transitions=1"))
            #expect(result.contains("feedbackWrites=1"))
            let press = try parser.parse(Data([1, 1, 0, 0]))
            let release = try parser.parse(Data([1, 0, 0, 0]))
            let coarse = try SurfaceDialReportParser().parse(Data([1, 1, 1, 0]))
            #expect(sample.boundary(before: coarse, at: start + .milliseconds(60)) == "resolution")
            #expect(sample.boundary(before: release, at: start + .milliseconds(60)) == "button")
            #expect(sample.boundary(before: press, at: start + .seconds(4)) == "idle")
            sample.record(press, at: start + .milliseconds(60))
            #expect(sample.touchEnded)
        }
    #endif

    @Test(arguments: [-1, 1]) func repeatedFullTurnStallsRecoverWithinOneTenthOfASecond(sign: Int) {
        var health = RotationStreamHealth()
        var now = ContinuousClock.now
        var refreshes: [Int] = []
        for _ in 0 ..< 6 {
            for frame in 1 ... 400 {
                now += .milliseconds(5)
                let ticks = frame <= 360 && frame.isMultiple(of: 2) ? sign * 20 : 0
                let report = SurfaceDialReport(buttonState: .pressed, rotationDelta: ticks, timestamp: 0, bytes: Data(), resolution: .tenths)
                if health.shouldReconfigure(report, at: now, delayed: false, canWrite: true) { refreshes.append(frame) }
            }
        }
        #expect(refreshes.count == 6)
        #expect(refreshes.allSatisfy { (361 ... 380).contains($0) })
    }

    @Test func shortGapsDuringFastRotationDoNotWriteFeatureReports() {
        var health = RotationStreamHealth()
        let moving = SurfaceDialReport(buttonState: .pressed, rotationDelta: 20, timestamp: 0, bytes: Data(), resolution: .tenths)
        let held = SurfaceDialReport(buttonState: .pressed, rotationDelta: 0, timestamp: 0, bytes: Data(), resolution: .tenths)
        let start = ContinuousClock.now
        var refreshes: [Int] = []
        for frame in 0 ..< 1000 {
            let report = frame % 200 < 120 ? moving : held
            if health.shouldReconfigure(report, at: start + .milliseconds(frame * 5), delayed: false, canWrite: true) { refreshes.append(frame) }
        }
        #expect(refreshes.isEmpty)
    }

    @Test(arguments: [false, true]) func silentEncoderRecoversOnceAcrossEmptyHolds(afterTurn: Bool) {
        var health = RotationStreamHealth()
        let start = ContinuousClock.now
        let press = SurfaceDialReport(buttonState: .pressed, rotationDelta: 0, timestamp: 0, bytes: Data())
        let release = SurfaceDialReport(buttonState: .released, rotationDelta: 0, timestamp: 0, bytes: Data())
        if afterTurn {
            health.record(.init(buttonState: .released, rotationDelta: 3, timestamp: 0, bytes: Data()), at: start, delayed: false)
        }
        #expect(health.takeRecovery(at: start + .seconds(30)) == nil)
        var attempts: [Int] = []
        for hold in 1 ... 4 {
            let down = start + .seconds(hold * 40)
            for tick in 0 ..< 80 {
                let now = down + .milliseconds(50 * tick)
                health.record(press, at: now, delayed: false)
                if health.takeRecovery(at: now) == .repeatedEmptyHolds { attempts.append(hold) }
            }
            health.record(release, at: down + .seconds(4), delayed: false)
        }
        #expect(attempts == [2])
    }

    @Test(arguments: [false, true]) func releaseAfterRecoveryDoesNotDependOnASecondPress(resumes: Bool) {
        var health = RotationStreamHealth()
        let start = ContinuousClock.now
        func record(_ ms: Int, _ ticks: Int, pressed: Bool) {
            let report = SurfaceDialReport(
                buttonState: pressed ? .pressed : .released,
                rotationDelta: ticks,
                timestamp: 0,
                bytes: Data(),
                resolution: .tenths
            )
            health.record(report, at: start + .milliseconds(ms), delayed: false)
        }
        record(0, 200, pressed: true)
        for frame in 1 ... 96 { record(frame * 5, 0, pressed: true) }
        #expect(health.takeRecovery(at: start + .milliseconds(510)) == .rapidZeroes)
        record(700, 800, pressed: true)
        record(820, 869, pressed: true)
        record(850, 0, pressed: false)
        #expect(health.takeRecovery(at: start + .seconds(2)) == nil)
        if resumes { record(2100, -1, pressed: false) }
        #expect(health.takeRecovery(at: start + .seconds(3)) == (resumes ? nil : .releasedAfterStall))
        #expect(health.takeRecovery(at: start + .seconds(60)) == nil)
    }

    @Test func ordinaryClicksAndStationaryHoldsWithMotionBetweenThemNeverResetTheDial() {
        var health = RotationStreamHealth()
        var now = ContinuousClock.now
        func input(_ pressed: Bool, _ delta: Int = 0) {
            now += .milliseconds(50)
            health.record(.init(buttonState: pressed ? .pressed : .released, rotationDelta: delta, timestamp: 0, bytes: Data()), at: now, delayed: false)
            #expect(health.deadline == nil)
        }
        for _ in 0 ..< 10 { input(true); input(false) }
        for _ in 0 ..< 2 {
            for _ in 0 ..< 100 { input(true) }
            input(false)
            input(false, 1)
        }
    }

    @Test(arguments: [false, true]) func zeroBurstCanEndInSilenceWithoutAnotherReport(cancelWithMotion: Bool) {
        var health = RotationStreamHealth()
        let start = ContinuousClock.now
        let zero = SurfaceDialReport(buttonState: .released, rotationDelta: 0, timestamp: 0, bytes: Data())
        for frame in 1 ... 16 {
            health.record(zero, at: start + .milliseconds(frame * 6), delayed: false)
        }
        #expect(health.takeRecovery(at: start + .milliseconds(200)) == nil)
        if cancelWithMotion {
            health.record(.init(buttonState: .released, rotationDelta: -1, timestamp: 0, bytes: Data()), at: start + .milliseconds(300), delayed: false)
        }
        #expect(health.takeRecovery(at: start + .seconds(1)) == (cancelWithMotion ? nil : .rapidZeroes))
        #expect(health.takeRecovery(at: start + .seconds(5)) == nil)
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
