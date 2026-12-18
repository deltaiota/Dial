import SFSafeSymbols
import SwiftUI

@main
struct CounterAdapterApp: App {
    var body: some Scene {
        Window("Dial Counter Adapter", id: "setup") {
            CounterSetupView()
                .frame(width: 440, height: 300)
        }
        .windowResizability(.contentSize)
    }
}

private struct CounterSetupView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label {
                Text("Counter")
                    .font(.title2.weight(.semibold))
            } icon: {
                Image(systemSymbol: .dialMedium)
                    .font(.title)
                    .foregroundStyle(.tint)
            }

            GroupBox("Set up") {
                Text("In Dial, enable Dial Counter Adapter under Adapters → Manage Adapters. Then add Counter Value under Actions.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            }

            GroupBox("Try it") {
                Text("Turn one step to count. Click to reset to zero. Change the increment in the action’s settings.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            }
        }
        .padding(24)
    }
}
