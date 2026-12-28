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

    @ObservationIgnored private lazy var controller = LuminareWindowController(onShow: { window in
        window.backgroundColor = .white.withAlphaComponent(0.001)
        WindowEffects.setBackgroundBlur(20, on: window)
    }) { [unowned self] in
        SettingsContentView(manager: self).frame(height: 620)
    }

    private init() {}

    func show() {
        controller.show()
    }
}

#if DEBUG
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
#endif
