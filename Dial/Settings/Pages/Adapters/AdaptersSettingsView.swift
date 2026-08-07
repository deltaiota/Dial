import DialAdapterKit
import Luminare
import SwiftUI

struct AdaptersSettingsView: View {
    @State private var registry = AdapterRegistry.shared

    var body: some View {
        LuminareForm {
            LuminareSection("Installed adapters") {
                if registry.adapters.isEmpty {
                    ContentUnavailableView(
                        "No adapters installed",
                        systemImage: "puzzlepiece.extension",
                        description: Text("Install an adapter application to add actions for apps such as DaVinci Resolve or Krita.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    ForEach(registry.adapters) { adapter in
                        HStack {
                            Image(systemName: "puzzlepiece.extension.fill")
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading) {
                                Text(adapter.metadata?.name ?? adapter.id)
                                Text(adapterStatus(adapter))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
            }

            LuminareSection("Manage adapters") {
                ExtensionBrowserView()
                    .frame(height: 240)
            }
        }
    }

    private func adapterStatus(_ adapter: AdapterClient) -> String {
        switch adapter.state {
        case .idle: "Idle"
        case .connecting: "Connecting…"
        case .ready: adapter.metadata.map { "Version \($0.version)" } ?? "Ready"
        case let .failed(message): message
        }
    }
}
