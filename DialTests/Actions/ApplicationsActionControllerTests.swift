import CoreGraphics
@testable import Dial
import Testing

@MainActor
struct ApplicationsActionControllerTests {
    private struct KeyEvent: Equatable {
        let keyCode: CGKeyCode
        let flags: CGEventFlags
    }

    private final class Recorder {
        var events: [KeyEvent] = []
    }

    @Test func rotationCyclesCurrentApplicationWindowsByDetent() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.rotation(delta: 2, velocity: 0))
        controller.perform(.rotation(delta: -1, velocity: 0))

        #expect(recorder.events == [
            .init(keyCode: 0x32, flags: .maskCommand),
            .init(keyCode: 0x32, flags: .maskCommand),
            .init(keyCode: 0x32, flags: [.maskCommand, .maskShift])
        ])
    }

    @Test func clickMovesForwardAndDoubleClickMovesBackwardThroughApplications() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.click)
        controller.perform(.doubleClick)

        #expect(recorder.events == [
            .init(keyCode: 0x30, flags: .maskCommand),
            .init(keyCode: 0x30, flags: [.maskCommand, .maskShift])
        ])
    }

    @Test func pressRotationUsesSystemApplicationSwitcherShortcutsPerDetent() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.pressRotation(delta: 1, velocity: 0))
        controller.perform(.pressRotation(delta: -2, velocity: 0))

        #expect(recorder.events == [
            .init(keyCode: 0x30, flags: .maskCommand),
            .init(keyCode: 0x30, flags: [.maskCommand, .maskShift]),
            .init(keyCode: 0x30, flags: [.maskCommand, .maskShift])
        ])
    }

    @Test func interactionEndDoesNotEmitExtraShortcuts() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.pressingChanged(isPressed: false, followsClick: false))
        controller.perform(.interactionEnded)
        controller.perform(.cancelled)

        #expect(recorder.events.isEmpty)
    }

    private func makeController(recorder: Recorder) -> ApplicationsActionController {
        ApplicationsActionController { keyCode, flags in
            recorder.events.append(.init(keyCode: keyCode, flags: flags))
        }
    }
}
