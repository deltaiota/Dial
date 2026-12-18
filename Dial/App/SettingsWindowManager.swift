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

    private var controller: NSWindowController?

    private init() {}

    func show() {
        if controller == nil {
            let window = LuminareWindow {
                SettingsContentView(manager: self)
                    .frame(height: 620)
            }
            window.backgroundColor = .white.withAlphaComponent(0.001)
            controller = NSWindowController(window: window)
        }

        NSApp.setActivationPolicy(.regular)
        controller?.showWindow(self)
        controller?.window?.orderFrontRegardless()
        if let window = controller?.window {
            WindowEffects.setBackgroundBlur(20, on: window)
        }
        NSApp.activate()
    }

    func close() {
        controller?.close()
        controller = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
