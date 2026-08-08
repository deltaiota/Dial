import SwiftUI
import TranslateKit

struct MenuBarContent: View {
    @State private var device = SurfaceDialDevice.shared
    @State private var router = ActionRouter.shared

    var body: some View {
        Section {
            Button {
                guard !isConnected else { return }
                device.stop()
                device.start()
            } label: {
                Label(connectionTitle, systemImage: connectionSymbol)
            }
            .disabled(isConnected)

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

    private var isConnected: Bool {
        if case .connected = device.connectionState { true } else { false }
    }

    private var connectionTitle: String {
        isConnected ? #tk("Surface Dial Connected") : #tk("Connect to Surface Dial")
    }

    private var connectionSymbol: String {
        if case .connected = device.connectionState { "dial.medium.fill" } else { "dial.medium" }
    }
}
