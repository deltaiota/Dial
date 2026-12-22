import Defaults
import SFSafeSymbols
import SwiftUI

@main
struct DialApp: App {
    #if DEBUG
        nonisolated static let isPreviewHost = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        nonisolated static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
    #endif

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon

    private var menuBarInsertion: Binding<Bool> {
        #if DEBUG
            if Self.isPreviewHost || Self.isTestHost { return .constant(false) }
        #endif
        return Binding(get: { !hideMenuBarIcon }, set: { hideMenuBarIcon = !$0 })
    }

    var body: some Scene {
        MenuBarExtra(
            "Dial",
            systemSymbol: .hockeyPuckFill,
            isInserted: menuBarInsertion
        ) {
            MenuBarContent()
        }
        .menuBarExtraStyle(.menu)
    }
}
