import Defaults
import SwiftUI

@main
struct DialApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon

    var body: some Scene {
        MenuBarExtra(
            "Dial",
            systemImage: "dial.medium",
            isInserted: Binding(
                get: { !hideMenuBarIcon },
                set: { hideMenuBarIcon = !$0 }
            )
        ) {
            MenuBarContent()
        }
        .menuBarExtraStyle(.menu)
    }
}
