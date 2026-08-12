import CoreGraphics

@MainActor
final class ApplicationsActionController {
    typealias KeyHandler = (_ keyCode: CGKeyCode, _ flags: CGEventFlags) -> Void

    private enum KeyCode {
        static let tab: CGKeyCode = 0x30
        static let grave: CGKeyCode = 0x32
    }

    private let postKey: KeyHandler

    init(postKey: @escaping KeyHandler) {
        self.postKey = postKey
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
            switchApplications(delta)
        default:
            break
        }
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

    private func repeatInput(_ delta: Int, action: () -> Void) {
        for _ in 0 ..< abs(delta) {
            action()
        }
    }
}
