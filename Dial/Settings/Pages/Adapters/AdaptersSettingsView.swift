import DialAdapterKit
import Luminare
import SwiftUI
import TranslateKit

struct AdaptersSettingsView: View {
    @State private var registry = AdapterRegistry.shared
    @State private var isManagingAdapters = false

    var body: some View {
        LuminareForm {
            LuminareSection("Installed Adapters") {
                if registry.adapters.isEmpty {
                    ContentUnavailableView(
                        "No adapters installed",
                        systemImage: "puzzlepiece.extension",
                        description: Text("Install an adapter application to add actions for apps such as DaVinci Resolve or Krita.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .luminareRoundingBehavior(top: true, bottom: true)
                } else {
                    ForEach(Array(registry.adapters.enumerated()), id: \.element.id) { index, adapter in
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
                        .luminareRoundingBehavior(
                            top: index == registry.adapters.startIndex,
                            bottom: index == registry.adapters.index(before: registry.adapters.endIndex)
                        )
                    }
                }
            }

            LuminareSection {
                LuminareButtonRow {
                    Button("Manage Adapters") {
                        isManagingAdapters = true
                    }
                }
                .luminareRoundingBehavior(top: true, bottom: true)
            }
            .luminareModal(isPresented: $isManagingAdapters) {
                VStack(spacing: 0) {
                    HStack {
                        Text("Manage Adapters")
                            .font(.title2.weight(.semibold))
                        Spacer()
                        Button("Done") {
                            isManagingAdapters = false
                        }
                    }
                    .padding(16)

                    Divider()

                    ExtensionBrowserView()
                }
                .frame(width: 520, height: 420)
            }
            .luminareModalCornerRadius(20)
        }
    }

    private func adapterStatus(_ adapter: AdapterClient) -> String {
        switch adapter.state {
        case .idle: #tk("Idle")
        case .connecting: #tk("Connecting…")
        case .ready: adapter.metadata.map { #tk("Version \($0.version)") } ?? #tk("Ready")
        case let .failed(message): message
        }
    }
}
