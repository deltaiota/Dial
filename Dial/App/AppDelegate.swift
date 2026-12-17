import AppKit
import LaunchAtLogin

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_: Notification) {
        #if DEBUG
            if CommandLine.arguments.contains("--dial-adapters") {
                Task { await AdapterInspector.run() }
                return
            }
            if let index = CommandLine.arguments.firstIndex(of: "--dial-replay") {
                let argument = CommandLine.arguments.dropFirst(index + 1).first ?? ""
                Task { await DialInputReplay.runCommand(argument) }
                return
            }
            if CommandLine.arguments.contains("--dial-simulator") {
                SurfaceDialDevice.shared.useSimulator = true
            }
        #endif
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
