import CoreGraphics

@MainActor
final class ApplicationsActionController {
    typealias KeyHandler = (_ keyCode: CGKeyCode, _ flags: CGEventFlags) -> Void
    typealias ModifierHandler = (_ keyCode: CGKeyCode, _ isDown: Bool, _ flags: CGEventFlags) -> Void

    private enum KeyCode {
        static let command: CGKeyCode = 0x37
        static let tab: CGKeyCode = 0x30
        static let grave: CGKeyCode = 0x32
    }

    private enum PressScrollState {
        case idle
        case active
        case ignoredUntilRelease
    }

    private let postKey: KeyHandler
    private let postModifier: ModifierHandler
    private let dismissalMonitor: any ApplicationSwitcherDismissalMonitoring
    private var pressScrollState = PressScrollState.idle

    init(
        postKey: @escaping KeyHandler,
        postModifier: @escaping ModifierHandler,
        dismissalMonitor: any ApplicationSwitcherDismissalMonitoring = GlobalApplicationSwitcherDismissalMonitor()
    ) {
        self.postKey = postKey
        self.postModifier = postModifier
        self.dismissalMonitor = dismissalMonitor
    }

    func perform(_ gesture: DialGesture) {
        switch gesture {
        case let .rotation(delta, _):
            switchApplications(delta, commandIsHeld: false)
        case .click:
            cycleWindows(1)
        case .doubleClick:
            cycleWindows(-1)
        case let .pressRotation(delta, _):
            moveApplicationSwitcher(delta)
        case .pressingChanged(isPressed: true, followsClick: _):
            if pressScrollState == .ignoredUntilRelease {
                pressScrollState = .idle
            }
        case .pressingChanged(isPressed: false, followsClick: _), .interactionEnded:
            finishPressScroll()
        case .cancelled:
            cancelGesture()
        default:
            break
        }
    }

    func cancel() {
        abortPressScroll()
    }

    private func cycleWindows(_ delta: Int) {
        let flags: CGEventFlags = delta > 0 ? .maskCommand : [.maskCommand, .maskShift]
        repeatInput(delta) {
            postKey(KeyCode.grave, flags)
        }
    }

    private func switchApplications(_ delta: Int, commandIsHeld: Bool) {
        let flags: CGEventFlags = delta > 0 ? .maskCommand : [.maskCommand, .maskShift]
        repeatInput(delta) {
            if !commandIsHeld {
                postModifier(KeyCode.command, true, .maskCommand)
            }
            postKey(KeyCode.tab, flags)
            if !commandIsHeld {
                postModifier(KeyCode.command, false, [])
            }
        }
    }

    private func moveApplicationSwitcher(_ delta: Int) {
        guard delta != 0, pressScrollState != .ignoredUntilRelease else { return }
        if pressScrollState == .idle {
            pressScrollState = .active
            postModifier(KeyCode.command, true, .maskCommand)
            switchApplications(delta, commandIsHeld: true)
            dismissalMonitor.start { [weak self] in
                self?.abortPressScroll()
            }
            return
        }

        switchApplications(delta, commandIsHeld: true)
    }

    private func finishPressScroll() {
        switch pressScrollState {
        case .active:
            dismissalMonitor.stop()
            postModifier(KeyCode.command, false, [])
            pressScrollState = .idle
        case .ignoredUntilRelease:
            pressScrollState = .idle
        case .idle:
            break
        }
    }

    private func abortPressScroll() {
        guard pressScrollState == .active else { return }
        dismissalMonitor.stop()
        postModifier(KeyCode.command, false, [])
        pressScrollState = .ignoredUntilRelease
    }

    private func cancelGesture() {
        abortPressScroll()
        pressScrollState = .idle
    }

    private func repeatInput(_ delta: Int, action: () -> Void) {
        for _ in 0 ..< abs(delta) {
            action()
        }
    }
}
