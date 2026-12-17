import SFSafeSymbols
import SwiftUI
import TranslateKit

struct MenuBarContent: View {
    @State private var device = SurfaceDialDevice.shared
    @State private var router = ActionRouter.shared

    var body: some View {
        Section {
            Button {
                guard !isConnected else { return }
                device.reconnect()
            } label: {
                Label(connectionTitle, systemSymbol: connectionSymbol)
            }
            .disabled(isConnected)

            if let action = router.currentAction {
                Label(action.name, systemSymbol: action.symbol)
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
        #if DEBUG
            if device.useSimulator {
                return isConnected ? #tk("Dial Simulator Connected") : #tk("Reconnect to Dial Simulator")
            }
        #endif
        return isConnected ? #tk("Surface Dial Connected") : #tk("Connect to Surface Dial")
    }

    private var connectionSymbol: SFSymbol {
        .hockeyPuckFill
    }
}
