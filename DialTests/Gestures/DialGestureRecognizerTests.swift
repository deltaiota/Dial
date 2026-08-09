@testable import Dial
import Foundation
import Testing

@MainActor
struct DialGestureRecognizerTests {
    @Test func releasedRotationEmitsRotate() {
        let recognizer = DialGestureRecognizer()
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .released, delta: 1))

        #expect(gestures.count == 1)
        guard case let .rotate(delta, _) = gestures[0] else {
            Issue.record("Expected rotate")
            return
        }
        #expect(delta == 1)
    }

    @Test func releasedRotationHonorsReversedDirection() {
        let recognizer = DialGestureRecognizer()
        recognizer.directionReversedProvider = { true }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .released, delta: 2))

        guard case let .rotate(delta, _) = gestures.first else {
            Issue.record("Expected rotate")
            return
        }
        #expect(delta == -2)
    }

    @Test func menuRotationHonorsReversedDirection() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .milliseconds(5), doublePressInterval: .milliseconds(10))
        )
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 1 }
        recognizer.directionReversedProvider = { true }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(15))
        recognizer.process(report(button: .pressed, delta: 90))

        #expect(gestures == [.menuBegan, .menuChanged(delta: -1)])
    }

    @Test func pressedRotationCancelsMenuAndEmitsModifiedRotation() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .milliseconds(10), doublePressInterval: .milliseconds(10))
        )
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        recognizer.process(report(button: .pressed, delta: -1))
        try? await Task.sleep(for: .milliseconds(20))
        recognizer.process(report(button: .released))

        #expect(gestures.contains { if case .pressAndRotate = $0 { true } else { false } })
        #expect(!gestures.contains(.menuBegan))
        #expect(gestures.last == .interactionEnded)
    }

    @Test func longPressOpensAndCommitsMenu() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .milliseconds(5), doublePressInterval: .milliseconds(10))
        )
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 1 }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(15))
        recognizer.process(report(button: .pressed, delta: 90))
        recognizer.process(report(button: .released))

        #expect(gestures == [.menuBegan, .menuChanged(delta: 1), .menuCommitted])
    }

    @Test func doublePressDoesNotEmitSinglePress() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .seconds(1), doublePressInterval: .milliseconds(15))
        )
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        click(recognizer)
        click(recognizer)
        try? await Task.sleep(for: .milliseconds(25))

        #expect(gestures == [.doublePress])
    }

    @Test func menuAdvancesOnlyAfterOneEqualAngularStep() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .milliseconds(5), doublePressInterval: .milliseconds(10))
        )
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 1 }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(15))
        recognizer.process(report(button: .pressed, delta: 45))
        #expect(gestures == [.menuBegan])

        recognizer.process(report(button: .pressed, delta: 45))
        #expect(gestures == [.menuBegan, .menuChanged(delta: 1)])
    }

    @Test func menuCanAdvanceMultipleEqualAngularSteps() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .milliseconds(5), doublePressInterval: .milliseconds(10))
        )
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 1 }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(15))
        recognizer.process(report(button: .pressed, delta: 180))

        #expect(gestures == [.menuBegan, .menuChanged(delta: 2)])
    }

    @Test func menuSensitivityTwoMapsHalfPhysicalAngleToOneStep() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .milliseconds(5), doublePressInterval: .milliseconds(10))
        )
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 2 }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(15))
        recognizer.process(report(button: .pressed, delta: 44))
        #expect(gestures == [.menuBegan])

        recognizer.process(report(button: .pressed, delta: 1))
        #expect(gestures == [.menuBegan, .menuChanged(delta: 1)])
    }

    @Test func menuSensitivityIsClampedToSupportedMaximum() async {
        let recognizer = DialGestureRecognizer(
            configuration: .init(longPressDelay: .milliseconds(5), doublePressInterval: .milliseconds(10))
        )
        recognizer.menuActionCountProvider = { 4 }
        recognizer.menuSensitivityProvider = { 100 }
        var gestures: [DialGesture] = []
        recognizer.handler = { gestures.append($0) }

        recognizer.process(report(button: .pressed))
        try? await Task.sleep(for: .milliseconds(15))
        recognizer.process(report(button: .pressed, delta: 9))

        #expect(gestures == [.menuBegan, .menuChanged(delta: 1)])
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
