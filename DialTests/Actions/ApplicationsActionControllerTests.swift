import CoreGraphics
@testable import Dial
import Testing

@MainActor
struct ApplicationsActionControllerTests {
    private enum Event: Equatable {
        case key(CGKeyCode, CGEventFlags)
        case modifier(CGKeyCode, isDown: Bool, CGEventFlags)
        case monitorStarted
        case monitorStopped
    }

    private final class Recorder {
        var events: [Event] = []
    }

    private final class DismissalMonitor: ApplicationSwitcherDismissalMonitoring {
        let recorder: Recorder
        private var onDismissal: (@MainActor () -> Void)?

        init(recorder: Recorder) {
            self.recorder = recorder
        }

        func start(onDismissal: @escaping @MainActor () -> Void) {
            self.onDismissal = onDismissal
            recorder.events.append(.monitorStarted)
        }

        func stop() {
            guard onDismissal != nil else { return }
            onDismissal = nil
            recorder.events.append(.monitorStopped)
        }

        func dismiss() {
            onDismissal?()
        }
    }

    @Test func clickCyclesForwardAndDoubleClickCyclesBackwardThroughWindows() {
        let context = makeController()

        context.controller.perform(.click)
        context.controller.perform(.doubleClick)

        #expect(context.recorder.events == [
            .key(0x32, .maskCommand),
            .key(0x32, [.maskCommand, .maskShift])
        ])
    }

    @Test func rotationSwitchesApplicationsOncePerDetent() {
        let context = makeController()

        context.controller.perform(.rotation(delta: 2, velocity: 0))
        context.controller.perform(.rotation(delta: -1, velocity: 0))

        #expect(context.recorder.events == [
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, .maskCommand),
            .modifier(0x37, isDown: false, []),
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, .maskCommand),
            .modifier(0x37, isDown: false, []),
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, [.maskCommand, .maskShift]),
            .modifier(0x37, isDown: false, [])
        ])
    }

    @Test func pressRotationHoldsCommandAndStepsUntilRelease() {
        let context = makeController()

        context.controller.perform(.pressingChanged(isPressed: true, followsClick: false))
        context.controller.perform(.pressRotation(delta: 1, velocity: 0))
        context.controller.perform(.pressRotation(delta: -2, velocity: 0))
        context.controller.perform(.pressingChanged(isPressed: false, followsClick: false))
        context.controller.perform(.interactionEnded)

        #expect(context.recorder.events == [
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, .maskCommand),
            .monitorStarted,
            .key(0x30, [.maskCommand, .maskShift]),
            .key(0x30, [.maskCommand, .maskShift]),
            .monitorStopped,
            .modifier(0x37, isDown: false, [])
        ])
    }

    @Test func externalDismissalReleasesCommandAndIgnoresGestureRemainder() {
        let context = makeController()

        context.controller.perform(.pressRotation(delta: 1, velocity: 0))
        context.monitor.dismiss()
        context.controller.perform(.pressRotation(delta: 3, velocity: 0))
        context.controller.perform(.pressRotation(delta: -2, velocity: 0))

        #expect(context.recorder.events == [
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, .maskCommand),
            .monitorStarted,
            .monitorStopped,
            .modifier(0x37, isDown: false, [])
        ])

        context.controller.perform(.pressingChanged(isPressed: false, followsClick: false))
        context.controller.perform(.pressingChanged(isPressed: true, followsClick: false))
        context.controller.perform(.pressRotation(delta: -1, velocity: 0))
        context.controller.perform(.interactionEnded)

        #expect(context.recorder.events.suffix(5) == [
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, [.maskCommand, .maskShift]),
            .monitorStarted,
            .monitorStopped,
            .modifier(0x37, isDown: false, [])
        ])
    }

    @Test func cancellationReleasesCommandWithoutSendingEscape() {
        let context = makeController()

        context.controller.perform(.pressRotation(delta: 1, velocity: 0))
        context.controller.cancel()
        context.controller.perform(.pressRotation(delta: 1, velocity: 0))

        #expect(context.recorder.events == [
            .modifier(0x37, isDown: true, .maskCommand),
            .key(0x30, .maskCommand),
            .monitorStarted,
            .monitorStopped,
            .modifier(0x37, isDown: false, [])
        ])
    }

    @Test func zeroPressRotationDoesNotHoldCommand() {
        let context = makeController()

        context.controller.perform(.pressRotation(delta: 0, velocity: 0))
        context.controller.perform(.interactionEnded)

        #expect(context.recorder.events.isEmpty)
    }

    private struct Context {
        let controller: ApplicationsActionController
        let recorder: Recorder
        let monitor: DismissalMonitor
    }

    private func makeController() -> Context {
        let recorder = Recorder()
        let monitor = DismissalMonitor(recorder: recorder)
        let controller = ApplicationsActionController(
            postKey: { keyCode, flags in
                recorder.events.append(.key(keyCode, flags))
            },
            postModifier: { keyCode, isDown, flags in
                recorder.events.append(.modifier(keyCode, isDown: isDown, flags))
            },
            dismissalMonitor: monitor
        )
        return Context(controller: controller, recorder: recorder, monitor: monitor)
    }
}
