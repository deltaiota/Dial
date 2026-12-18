import CoreAudio
@testable import Dial
import DialAdapterKit
import Foundation
import Testing

@MainActor
struct DialGestureRecognizerTests {
    @Test func releasedRotationEmitsVelocityAwareRotation() async {
        let recognizer = makeRecognizer()
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .released, delta: 1))
        try? await Task.sleep(for: .milliseconds(12))
        recognizer.process(report(button: .released, delta: 2))
        try? await Task.sleep(for: .milliseconds(12))

        #expect(gestures.count == 2)
        #expect(gestures[0] == .rotation(delta: 1, velocity: 0))
        guard case let .rotation(delta, velocity) = gestures[1] else {
            Issue.record("Expected rotation")
            return
        }
        #expect(delta == 2)
        #expect(velocity > 0)
    }

    @Test func batchedDeliveryUsesHardwareTimeAndDoesNotAccelerateOnReversal() {
        let recognizer = makeRecognizer()
        var output: [DialGesture] = []
        recognizer.handler = { output.append($0) }
        func turn(_ degrees: Int, at milliseconds: UInt64) {
            let timestamp = AudioConvertNanosToHostTime(milliseconds * 1_000_000)
            recognizer.process(.init(buttonState: .released, rotationDelta: degrees, timestamp: timestamp, bytes: Data()))
        }
        turn(6, at: 100)
        turn(1, at: 120)
        turn(1, at: 120)
        turn(1, at: 160)
        turn(-1, at: 165)
        turn(-1, at: 185)
        #expect(output.count == 6)
        let velocities = output.compactMap { $0.rotation?.velocity }
        for (value, expected) in zip(velocities, [0.0, 50, 50, 50, 0, -50]) {
            #expect(abs(value - expected) < 0.01)
        }
        turn(6, at: 700)
        #expect(output.last == .rotation(delta: 6, velocity: 0))
    }

    @Test func switchingAppsDropsBufferedInputsAndWaitsForPhysicalRelease() async {
        let recognizer = makeRecognizer(policy: .exclusiveDoubleClick)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }
        click(recognizer)
        recognizer.process(report(button: .released, delta: 1))
        recognizer.discardPendingInput()
        await recognizer.finishReplay()
        #expect(gestures == [.clickPending])
        recognizer.process(report(button: .pressed))
        recognizer.discardPendingInput()
        recognizer.process(report(button: .pressed, delta: 60))
        recognizer.process(report(button: .released))
        recognizer.process(report(button: .released, delta: 10))
        #expect(gestures == [.clickPending, .cancelled, .rotation(delta: 10, velocity: 0)])
    }

    @Test func smallPressedRotationStillRecognizesClick() {
        let recognizer = makeRecognizer(policy: .singleOnly)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed, delta: 2))
        recognizer.process(report(button: .pressed, delta: 2))
        recognizer.process(report(button: .released))

        #expect(gestures == [.click])
    }

    @Test func exclusiveSingleDeadlineStartsAtFirstPress() async {
        let recognizer = makeRecognizer(
            policy: .exclusiveDoubleClick,
            doubleClickInterval: .milliseconds(40),
            pressDelay: .seconds(1),
            menuDelay: .seconds(2)
        )
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(25))
        recognizer.process(report(button: .released))
        #expect(gestures == [.clickPending])
        try? await Task.sleep(for: .milliseconds(25))

        #expect(gestures == [.clickPending, .click])
    }

    @Test func secondPressClaimsDoubleBeforeDeadline() async {
        let recognizer = makeRecognizer(
            policy: .exclusiveDoubleClick,
            doubleClickInterval: .milliseconds(30),
            pressDelay: .seconds(1),
            menuDelay: .seconds(2)
        )
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        try? await Task.sleep(for: .milliseconds(10))
        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(35))
        #expect(gestures == [.clickPending])
        recognizer.process(report(button: .released))

        #expect(gestures == [.clickPending, .doubleClick])
    }

    @Test func additivePolicyEmitsClickThenDoubleClick() {
        let recognizer = makeRecognizer(policy: .additiveDoubleClick)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        #expect(gestures == [.click])
        click(recognizer)

        #expect(gestures == [.click, .doubleClick])
    }

    @Test func singleOnlyPolicyEmitsEveryClickImmediately() {
        let recognizer = makeRecognizer(policy: .singleOnly)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        click(recognizer)

        #expect(gestures == [.click, .click])
    }

    @Test func rapidTripleExclusiveClickEmitsDoubleThenSingle() async {
        let recognizer = makeRecognizer(policy: .exclusiveDoubleClick)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        click(recognizer)
        click(recognizer)
        #expect(gestures == [.clickPending, .doubleClick, .clickPending])
        try? await Task.sleep(for: .milliseconds(30))
        #expect(gestures == [.clickPending, .doubleClick, .clickPending, .click])
    }

    @Test func heldButtonEmitsPressingStateChanges() async {
        let recognizer = makeRecognizer()
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(12))
        #expect(gestures == [.pressingChanged(isPressed: true, followsClick: false)])
        recognizer.process(report(button: .released))

        #expect(gestures == [
            .pressingChanged(isPressed: true, followsClick: false),
            .pressingChanged(isPressed: false, followsClick: false),
            .interactionEnded
        ])
    }

    @Test func pressedRotationConsumesClickSlopBeforeEmission() {
        let recognizer = makeRecognizer(pressDelay: .seconds(1), menuDelay: .seconds(2))
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed, delta: 3))
        recognizer.process(report(button: .pressed, delta: 3))
        recognizer.process(report(button: .released))

        #expect(gestures.count == 4)
        #expect(gestures[0] == .pressingChanged(isPressed: true, followsClick: false))
        guard case let .pressRotation(delta, _) = gestures[1] else {
            Issue.record("Expected pressed rotation")
            return
        }
        #expect(delta == 1)
        #expect(gestures[2] == .pressingChanged(isPressed: false, followsClick: false))
        #expect(gestures[3] == .interactionEnded)
    }

    @Test func steppedPressKeepsFirstDetentWithoutTurningClickJitterIntoSteps() {
        let recognizer = DialGestureRecognizer(configuration: .init(rotationInputMode: .stepped))
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }
        recognizer.process(report(button: .pressed, delta: 4))
        recognizer.process(report(button: .released))
        #expect(gestures == [.click])
        recognizer.process(report(button: .pressed, delta: -3))
        recognizer.process(report(button: .pressed, delta: -42))
        guard case let .pressRotation(delta, _) = gestures.last else {
            Issue.record("Expected a pressed turn")
            return
        }
        #expect(delta == -45)
        recognizer.process(report(button: .released))
        #expect(gestures.last == .interactionEnded)
    }

    @Test func releasedMicroRotationImmediatelyBeforePressBecomesClickSlop() async {
        let recognizer = makeRecognizer(policy: .singleOnly)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .released, delta: 2))
        recognizer.process(report(button: .pressed))
        recognizer.process(report(button: .released))
        try? await Task.sleep(for: .milliseconds(12))
        #expect(gestures == [.click])
    }

    @Test func exclusiveClickThenPressCommitsClickAndMarksContext() {
        let recognizer = makeRecognizer(
            policy: .exclusiveDoubleClick,
            pressDelay: .seconds(1),
            menuDelay: .seconds(2)
        )
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        recognizer.process(report(button: .pressed, delta: 6))

        #expect(gestures.count == 4)
        #expect(gestures[0] == .clickPending)
        #expect(gestures[1] == .click)
        #expect(gestures[2] == .pressingChanged(isPressed: true, followsClick: true))
        guard case .pressRotation = gestures[3] else {
            Issue.record("Expected pressed rotation")
            return
        }
    }

    @Test func additiveClickThenPressDoesNotRepeatFirstClick() {
        let recognizer = makeRecognizer(
            policy: .additiveDoubleClick,
            pressDelay: .seconds(1),
            menuDelay: .seconds(2)
        )
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        recognizer.process(report(button: .pressed, delta: 6))

        #expect(gestures.count == 3)
        #expect(gestures[0] == .click)
        #expect(gestures[1] == .pressingChanged(isPressed: true, followsClick: true))
        guard case .pressRotation = gestures[2] else {
            Issue.record("Expected pressed rotation")
            return
        }
    }

    @Test func menuHoldReleasesAdapterBeforeHighPriorityMenu() async {
        let recognizer = makeRecognizer(pressDelay: .milliseconds(5), menuDelay: .milliseconds(18))
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 1 }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(10))
        #expect(gestures == [.pressingChanged(isPressed: true, followsClick: false)])
        try? await Task.sleep(for: .milliseconds(20))
        recognizer.process(report(button: .pressed, delta: 90))
        recognizer.process(report(button: .released))

        #expect(gestures == [
            .pressingChanged(isPressed: true, followsClick: false),
            .pressingChanged(isPressed: false, followsClick: false),
            .interactionEnded,
            .menuBegan,
            .menuChanged(delta: 1),
            .menuCommitted
        ])
    }

    @Test(arguments: [8, 9, 16, 24])
    func largeMenuUsesOnePhysicalStepPerSlot(_ count: Int) async {
        let recognizer = makeRecognizer(pressDelay: .milliseconds(2), menuDelay: .milliseconds(5))
        recognizer.menuActionCountProvider = { count }
        recognizer.menuSensitivityProvider = { 1 }
        var changes: [Int] = []
        var started = false
        recognizer.handler = { event in
            if event == .menuBegan { started = true }
            if case let .menuChanged(delta) = event { changes.append(delta) }
        }
        recognizer.process(report(button: .pressed))
        let deadline = ContinuousClock.now + .seconds(1)
        while !started, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(2)) }
        recognizer.process(report(button: .pressed, delta: 44))
        #expect(changes.isEmpty)
        recognizer.process(report(button: .pressed, delta: 1))
        recognizer.process(report(button: .pressed, delta: -90))
        recognizer.process(report(button: .released))
        #expect(changes == [1, -2])
    }

    @Test func menuSensitivityIsClampedToSupportedMaximum() async {
        let recognizer = makeRecognizer(pressDelay: .milliseconds(2), menuDelay: .milliseconds(5))
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 100 }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(15))
        recognizer.process(report(button: .pressed, delta: 9))

        #expect(gestures.last == .menuChanged(delta: 1))
    }

    private func makeRecognizer(
        policy: DialClickPolicy = .singleOnly,
        doubleClickInterval: Duration = .milliseconds(15),
        pressDelay: Duration = .milliseconds(5),
        menuDelay: Duration = .milliseconds(50)
    ) -> DialGestureRecognizer {
        let recognizer = DialGestureRecognizer(
            configuration: .init(
                pressHoldDelay: pressDelay,
                menuHoldDelay: menuDelay,
                doubleClickInterval: doubleClickInterval,
                clickRotationTolerance: 5,
                releasedRotationDelay: .milliseconds(5),
                velocityResetDelay: .milliseconds(250)
            )
        )
        recognizer.clickPolicyProvider = { policy }
        return recognizer
    }

    private func click(_ recognizer: DialGestureRecognizer) {
        recognizer.process(report(button: .pressed))
        recognizer.process(report(button: .released))
    }

    private func report(
        button: SurfaceDialReport.ButtonState,
        delta: Int = 0
    ) -> SurfaceDialReport {
        let rawDelta = UInt16(bitPattern: Int16(clamping: delta))
        return SurfaceDialReport(
            buttonState: button,
            rotationDelta: delta,
            timestamp: 0,
            bytes: Data([
                0x01,
                button == .pressed ? 0x01 : 0x00,
                UInt8(truncatingIfNeeded: rawDelta),
                UInt8(truncatingIfNeeded: rawDelta >> 8)
            ])
        )
    }
}
