import SwiftUI

@main
struct DialApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Dial", systemImage: "dial.medium") {
            MenuBarContent()
        }
        .menuBarExtraStyle(.menu)
    }
}
