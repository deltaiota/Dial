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
    let version: String?
    let actionCount: Int?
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
            let readyMetadata: DialAdapterMetadata? = if case .ready = adapter.state {
                adapter.metadata
            } else {
                nil
            }

            return AdapterListItem(
                id: adapter.id,
                providerName: adapter.providerName,
                registeredName: adapter.metadata?.name ?? adapter.id,
                detail: status(adapter),
                version: readyMetadata?.version,
                actionCount: readyMetadata?.actions.count,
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
        case .ready: #tk("Ready")
        case let .failed(message): message
        }
    }
}

struct AdaptersSettingsView: View {
    @Bindable private var registry = AdapterRegistry.shared
    @State private var isManagingAdapters = false
    @State private var selection: Set<AdapterListItem> = []

    private var adapters: [AdapterListItem] {
        AdapterSettingsPresentation.items(adapters: registry.adapters)
    }

    var body: some View {
        LuminareForm {
            LuminareSection {
                LuminareButtonRow {
                    Button("Manage Adapters") {
                        isManagingAdapters = true
                    }
                }
                .luminareRoundingBehavior(top: true, bottom: false)

                LuminareList(
                    items: .constant(adapters),
                    selection: $selection,
                    id: \.id
                ) { adapter in
                    AdapterListRow(adapter: adapter.wrappedValue)
                } emptyView: {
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
                }
                .id(adapters)
                .luminareRoundingBehavior(bottom: true)
                .luminareListFixedHeight(until: .infinity)
            }
            .luminareModal(isPresented: $isManagingAdapters) {
                ExtensionBrowserSheet(isManagingAdapters: $isManagingAdapters)
            }
            .luminareModalCornerRadius(20)
            .luminareModalClosesOnDefocus(false)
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
                subtitle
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

    private var subtitle: some View {
        HStack(spacing: 4) {
            if adapter.providerName != adapter.registeredName {
                Text(adapter.registeredName)
                separator
            }

            if let version = adapter.version, let actionCount = adapter.actionCount {
                Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                Text(version)
                separator
                Image(systemName: "switch.2")
                Text("\(actionCount)")
            } else {
                Text(adapter.detail)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var separator: some View {
        Text("·")
    }
}
