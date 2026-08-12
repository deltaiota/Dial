import CoreGraphics
@testable import Dial
import Testing

@MainActor
struct ApplicationsActionControllerTests {
    private enum Event: Equatable {
        case key(CGKeyCode, CGEventFlags)
        case modifier(CGKeyCode, isDown: Bool, CGEventFlags)
    }

    private final class Recorder {
        var events: [Event] = []
    }

    @Test func rotationCyclesCurrentApplicationWindowsByDetent() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.rotation(delta: 2, velocity: 0))
        controller.perform(.rotation(delta: -1, velocity: 0))

        #expect(recorder.events == [
            .key(0x32, .maskCommand),
            .key(0x32, .maskCommand),
            .key(0x32, [.maskCommand, .maskShift])
        ])
    }

    @Test func clickMovesForwardAndDoubleClickMovesBackwardThroughApplications() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.click)
        controller.perform(.doubleClick)

        #expect(recorder.events == [
            .key(0x30, .maskCommand),
            .key(0x30, [.maskCommand, .maskShift])
        ])
    }

    @Test func pressRotationHoldsCommandAndStepsUntilRelease() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.pressingChanged(isPressed: true, followsClick: false))
        controller.perform(.pressRotation(delta: 1, velocity: 0))
        controller.perform(.pressRotation(delta: -2, velocity: 0))
        controller.perform(.pressingChanged(isPressed: false, followsClick: false))
        controller.perform(.interactionEnded)

        #expect(recorder.events == [
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, .maskCommand),
            .key(0x30, [.maskCommand, .maskShift]),
            .key(0x30, [.maskCommand, .maskShift]),
            .modifier(0x37, isDown: false, [])
        ])
    }

    @Test func cancellationDismissesSwitcherBeforeReleasingCommand() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.pressRotation(delta: 1, velocity: 0))
        controller.cancel()
        controller.cancel()

        #expect(recorder.events == [
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, .maskCommand),
            .key(0x35, .maskCommand),
            .modifier(0x37, isDown: false, [])
        ])
    }

    @Test func zeroPressRotationDoesNotHoldCommand() {
        let recorder = Recorder()
        let controller = makeController(recorder: recorder)

        controller.perform(.pressRotation(delta: 0, velocity: 0))
        controller.perform(.interactionEnded)

        #expect(recorder.events.isEmpty)
    }

    private func makeController(recorder: Recorder) -> ApplicationsActionController {
        ApplicationsActionController(
            postKey: { keyCode, flags in
                recorder.events.append(.key(keyCode, flags))
            },
            postModifier: { keyCode, isDown, flags in
                recorder.events.append(.modifier(keyCode, isDown: isDown, flags))
            }
        )
    }
}
