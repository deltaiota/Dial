import Defaults
import SFSafeSymbols
import SwiftUI

@main
struct DialApp: App {
    #if DEBUG
        nonisolated static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
    #endif

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon

    var body: some Scene {
        MenuBarExtra(
            "Dial",
            systemSymbol: .hockeyPuckFill,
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
