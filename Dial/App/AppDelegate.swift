import AppKit
import LaunchAtLogin

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_: Notification) {
        DialController.shared.start()
        DialMenuController.shared.start()
        AdapterRegistry.shared.didUpdate = {
            ActionRouter.shared.reloadActions()
        }
        AdapterRegistry.shared.start()
        if LaunchAtLogin.wasLaunchedAtLogin {
            SettingsWindowManager.shared.close()
        } else {
            SettingsWindowManager.shared.show()
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        SettingsWindowManager.shared.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        SettingsWindowManager.shared.close()
        return false
    }

    func applicationWillTerminate(_: Notification) {
        DialController.shared.stop()
        DialMenuController.shared.stop()
        AdapterRegistry.shared.stop()
    }
}
