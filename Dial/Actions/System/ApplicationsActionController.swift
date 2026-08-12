import CoreGraphics

@MainActor
final class ApplicationsActionController {
    typealias KeyHandler = (_ keyCode: CGKeyCode, _ flags: CGEventFlags) -> Void
    typealias ModifierHandler = (_ keyCode: CGKeyCode, _ isDown: Bool, _ flags: CGEventFlags) -> Void

    private enum KeyCode {
        static let command: CGKeyCode = 0x37
        static let escape: CGKeyCode = 0x35
        static let tab: CGKeyCode = 0x30
        static let grave: CGKeyCode = 0x32
    }

    private let postKey: KeyHandler
    private let postModifier: ModifierHandler
    private var appSwitcherIsActive = false

    init(
        postKey: @escaping KeyHandler,
        postModifier: @escaping ModifierHandler
    ) {
        self.postKey = postKey
        self.postModifier = postModifier
    }

    func perform(_ gesture: DialGesture) {
        switch gesture {
        case let .rotation(delta, _):
            cycleWindows(delta)
        case .click:
            switchApplications(1)
        case .doubleClick:
            switchApplications(-1)
        case let .pressRotation(delta, _):
            moveApplicationSwitcher(delta)
        case .pressingChanged(isPressed: false, followsClick: _), .interactionEnded:
            commitApplicationSwitcher()
        case .cancelled:
            cancel()
        default:
            break
        }
    }

    func cancel() {
        guard appSwitcherIsActive else { return }
        postKey(KeyCode.escape, .maskCommand)
        releaseCommandModifier()
    }

    private func cycleWindows(_ delta: Int) {
        let flags: CGEventFlags = delta > 0 ? .maskCommand : [.maskCommand, .maskShift]
        repeatInput(delta) {
            postKey(KeyCode.grave, flags)
        }
    }

    private func switchApplications(_ delta: Int) {
        let flags: CGEventFlags = delta > 0 ? .maskCommand : [.maskCommand, .maskShift]
        repeatInput(delta) {
            postKey(KeyCode.tab, flags)
        }
    }

    private func moveApplicationSwitcher(_ delta: Int) {
        guard delta != 0 else { return }
        if !appSwitcherIsActive {
            appSwitcherIsActive = true
            postModifier(KeyCode.command, true, .maskCommand)
        }

        switchApplications(delta)
    }

    private func commitApplicationSwitcher() {
        guard appSwitcherIsActive else { return }
        releaseCommandModifier()
    }

    private func releaseCommandModifier() {
        postModifier(KeyCode.command, false, [])
        appSwitcherIsActive = false
    }

    private func repeatInput(_ delta: Int, action: () -> Void) {
        for _ in 0 ..< abs(delta) {
            action()
        }
    }
}
