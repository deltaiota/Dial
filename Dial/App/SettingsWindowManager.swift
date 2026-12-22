import AppKit
import Defaults
import Luminare
import Observation
import SwiftUI

@MainActor
@Observable
final class SettingsWindowManager {
    static let shared = SettingsWindowManager()

    var selectedTab: SettingsTab = .device
    var previewedActionID: UUID?
    var editingProfileID: String?
    var mockedApplicationBundleIdentifier: String?
    var showsInspector: Bool = Defaults[.showSettingsInspector] {
        didSet {
            Defaults[.showSettingsInspector] = showsInspector
        }
    }

    @ObservationIgnored private var window: LuminareWindow?
    @ObservationIgnored private var closeObserver: NSObjectProtocol?

    private init() {}

    func show() {
        let window = window ?? makeWindow()
        window.showAccessoryWindow()
        WindowEffects.setBackgroundBlur(20, on: window)
    }

    private func makeWindow() -> LuminareWindow {
        let window = LuminareWindow {
            SettingsContentView(manager: self)
                .frame(height: 620)
        }
        window.isReleasedWhenClosed = false
        window.backgroundColor = .white.withAlphaComponent(0.001)
        self.window = window
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let observer = self.closeObserver else { return }
                NotificationCenter.default.removeObserver(observer)
                self.closeObserver = nil
                self.window = nil
            }
        }
        return window
    }
}

extension NSWindow {
    func showAccessoryWindow() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        if isMiniaturized { deminiaturize(nil) }
        makeKeyAndOrderFront(nil)
        guard !NSApp.isActive else { return }
        if let front = NSWorkspace.shared.frontmostApplication, front != .current {
            NSRunningApplication.current.activate(from: front)
        } else {
            NSApp.activate()
        }
    }
}
