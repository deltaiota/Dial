import AppKit
import Observation

@MainActor
@Observable
final class FrontmostApplicationObserver {
    private(set) var application: NSRunningApplication?
    var didChange: ((NSRunningApplication?) -> Void)?

    private var observer: NSObjectProtocol?

    init() {
        self.application = NSWorkspace.shared.frontmostApplication
    }

    func start() {
        guard observer == nil else { return }
        application = NSWorkspace.shared.frontmostApplication
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self, self.application != application else { return }
                self.application = application
                didChange?(application)
            }
        }
    }
}
