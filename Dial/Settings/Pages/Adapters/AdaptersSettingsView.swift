import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

nonisolated struct AdapterListItem: Hashable, Identifiable {
    let id: String
    let providerName: String
    let registeredName: String
    let detail: String
    let symbol: SFSymbol
    let description: String?
    let link: URL?

    var subtitle: String {
        providerName == registeredName ? detail : "\(registeredName) · \(detail)"
    }
}

enum AdapterSettingsPresentation {
    @MainActor
    static func items(adapters: [AdapterClient]) -> [AdapterListItem] {
        sorted(items: adapters.map { adapter in
            AdapterListItem(
                id: adapter.id,
                providerName: adapter.providerName,
                registeredName: adapter.metadata?.name ?? adapter.id,
                detail: status(adapter),
                symbol: adapter.metadata?.symbol ?? .puzzlepieceExtensionFill,
                description: adapter.metadata?.description,
                link: adapter.metadata?.link
            )
        })
    }

    nonisolated static func sorted(items: [AdapterListItem]) -> [AdapterListItem] {
        items.sorted { lhs, rhs in
            let providerComparison = lhs.providerName.localizedStandardCompare(rhs.providerName)
            if providerComparison != .orderedSame {
                return providerComparison == .orderedAscending
            }
            let nameComparison = lhs.registeredName.localizedStandardCompare(rhs.registeredName)
            return nameComparison == .orderedSame ? lhs.id < rhs.id : nameComparison == .orderedAscending
        }
    }

    @MainActor
    private static func status(_ adapter: AdapterClient) -> String {
        switch adapter.state {
        case .idle: #tk("Idle")
        case .connecting: #tk("Connecting…")
        case .ready: adapter.metadata.map { #tk("Version \($0.version)") } ?? #tk("Ready")
        case let .failed(message): message
        }
    }
}

struct AdaptersSettingsView: View {
    @Bindable private var registry = AdapterRegistry.shared
    @State private var isManagingAdapters = false

    private var adapters: [AdapterListItem] {
        AdapterSettingsPresentation.items(adapters: registry.adapters)
    }

    var body: some View {
        LuminareForm {
            VStack(spacing: 0) {
                LuminareButtonRow {
                    Button("Manage Adapters") {
                        isManagingAdapters = true
                    }
                }
                .luminareRoundingBehavior(top: true, bottom: false)
                .padding(4)

                Divider()
                    .padding(.horizontal, 1)

                AdapterRowsContent(adapters: adapters)
            }
            .luminareSurface()
            .luminareCornerRadius(12)
            .clipShape(.rect(cornerRadius: 12))
            .luminareModal(isPresented: $isManagingAdapters) {
                ExtensionBrowserSheet(isManagingAdapters: $isManagingAdapters)
            }
            .luminareModalCornerRadius(20)
            .luminareModalClosesOnDefocus(false)
        }
    }
}

private struct AdapterRowsContent: View {
    let adapters: [AdapterListItem]

    var body: some View {
        VStack(spacing: 0) {
            if adapters.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemSymbol: .puzzlepieceExtension)
                            .font(.title2)
                        Text("No adapters installed")
                            .font(.title3)
                        Text("Choose Manage Adapters to enable an adapter.")
                            .font(.caption)
                    }
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding()
            } else {
                ForEach(adapters.indices, id: \.self) { index in
                    AdapterListRow(adapter: adapters[index])
                        .frame(height: 50)

                    if index < adapters.count - 1 {
                        Divider()
                            .padding(.horizontal, 1)
                    }
                }
            }
        }
    }
}

private struct AdapterListRow: View {
    let adapter: AdapterListItem
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let description = adapter.description {
            rowContent
                .luminareToolTip(arrowEdge: .trailing) {
                    Text(description)
                        .multilineTextAlignment(.leading)
                        .frame(width: 240, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(8)
                }
        } else {
            rowContent
        }
    }

    private var rowContent: some View {
        HStack(spacing: 10) {
            Image(systemSymbol: adapter.symbol)
                .font(.title3)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(adapter.providerName)
                    .lineLimit(1)
                Text(adapter.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if let link = adapter.link {
                Button {
                    openURL(link)
                } label: {
                    Image(systemSymbol: .link)
                        .padding(4)
                        .contentShape(.rect)
                }
                .luminareContentSize(aspectRatio: 1, contentMode: .fit, hasFixedHeight: true)
                .luminareRoundingBehavior(top: true, bottom: true)
                .luminareSurfaceStyle(.flat)
            }
        }
        .padding(.horizontal, 12)
    }
}
