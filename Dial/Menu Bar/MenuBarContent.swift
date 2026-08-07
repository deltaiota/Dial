import SwiftUI

struct MenuBarContent: View {
    @State private var device = SurfaceDialDevice.shared
    @State private var router = ActionRouter.shared

    var body: some View {
        Section {
            Label(connectionTitle, systemImage: connectionSymbol)
            if let action = router.currentAction {
                Label(action.name, systemImage: action.symbolName)
            }
        }

        Divider()

        Button("Settings…") {
            SettingsWindowManager.shared.show()
        }
        .keyboardShortcut(",", modifiers: .command)

        Button("Quit Dial") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private var connectionTitle: String {
        if case .connected = device.connectionState { "Surface Dial connected" } else { "Surface Dial disconnected" }
    }

    private var connectionSymbol: String {
        if case .connected = device.connectionState { "dial.medium.fill" } else { "dial.medium" }
    }
}
