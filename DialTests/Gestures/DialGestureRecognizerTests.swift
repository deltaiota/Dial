@testable import Dial
import Foundation
import Testing

@MainActor
struct DialGestureRecognizerTests {
    @Test func releasedRotationEmitsVelocityAwareRotation() async {
        let recognizer = makeRecognizer()
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .released, delta: 1))
        try? await Task.sleep(for: .milliseconds(2))
        recognizer.process(report(button: .released, delta: 2))

        #expect(gestures.count == 2)
        #expect(gestures[0] == .rotation(delta: 1, velocity: 0))
        guard case let .rotation(delta, velocity) = gestures[1] else {
            Issue.record("Expected rotation")
            return
        }
        #expect(delta == 2)
        #expect(velocity > 0)
    }

    @Test func smallPressedRotationStillRecognizesClick() {
        let recognizer = makeRecognizer(doubleClickEnabled: false)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed, delta: 1))
        recognizer.process(report(button: .pressed, delta: 1))
        recognizer.process(report(button: .released))

        #expect(gestures == [.click])
    }

    @Test func doubleClickIsEmittedAsSoonAsSecondClickCompletes() async {
        let recognizer = makeRecognizer(doubleClickEnabled: true)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        #expect(gestures.isEmpty)
        click(recognizer)
        #expect(gestures == [.doubleClick])
        try? await Task.sleep(for: .milliseconds(30))
        #expect(gestures == [.doubleClick])
    }

    @Test func rapidTripleClickEmitsDoubleThenSingle() async {
        let recognizer = makeRecognizer(doubleClickEnabled: true)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        click(recognizer)
        click(recognizer)
        #expect(gestures == [.doubleClick])
        try? await Task.sleep(for: .milliseconds(30))
        #expect(gestures == [.doubleClick, .click])
    }

    @Test func disabledDoubleClickEmitsEveryClickImmediately() {
        let recognizer = makeRecognizer(doubleClickEnabled: false)
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        click(recognizer)

        #expect(gestures == [.click, .click])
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

    @Test func pressedRotationActivatesPressImmediatelyAfterTolerance() {
        let recognizer = makeRecognizer(pressDelay: .seconds(1), menuDelay: .seconds(2))
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed, delta: 1))
        recognizer.process(report(button: .pressed, delta: 2))
        recognizer.process(report(button: .released))

        #expect(gestures.count == 4)
        #expect(gestures[0] == .pressingChanged(isPressed: true, followsClick: false))
        guard case let .pressRotation(delta, _) = gestures[1] else {
            Issue.record("Expected pressed rotation")
            return
        }
        #expect(delta == 3)
        #expect(gestures[2] == .pressingChanged(isPressed: false, followsClick: false))
        #expect(gestures[3] == .interactionEnded)
    }

    @Test func clickThenPressMarksFollowingClick() {
        let recognizer = makeRecognizer(
            doubleClickEnabled: true,
            pressDelay: .seconds(1),
            menuDelay: .seconds(2)
        )
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        recognizer.process(report(button: .pressed, delta: 3))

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
        doubleClickEnabled: Bool = false,
        pressDelay: Duration = .milliseconds(5),
        menuDelay: Duration = .milliseconds(50)
    ) -> DialGestureRecognizer {
        let recognizer = DialGestureRecognizer(
            configuration: .init(
                pressHoldDelay: pressDelay,
                menuHoldDelay: menuDelay,
                doubleClickInterval: .milliseconds(15),
                clickRotationTolerance: 2,
                velocityResetDelay: .milliseconds(250)
            )
        )
        recognizer.doubleClickEnabledProvider = { doubleClickEnabled }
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
