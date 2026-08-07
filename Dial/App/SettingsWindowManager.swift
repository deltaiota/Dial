import AppKit
import Luminare
import SwiftUI

@MainActor
final class SettingsWindowManager {
    static let shared = SettingsWindowManager()

    private var controller: NSWindowController?

    private init() {}

    func show() {
        if controller == nil {
            let window = LuminareWindow {
                Text("Dial")
                    .font(.largeTitle)
                    .frame(width: 900, height: 600)
            }
            controller = NSWindowController(window: window)
        }

        NSApp.setActivationPolicy(.regular)
        controller?.showWindow(self)
        controller?.window?.orderFrontRegardless()
        NSApp.activate()
    }

    func close() {
        controller?.close()
        controller = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
