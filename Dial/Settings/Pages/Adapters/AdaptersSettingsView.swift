import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

nonisolated struct AdapterListItem: Hashable, Identifiable {
    let id: String
    let providerName: String
    let detail: String
    let version: String?
    let actionCount: Int?
    let symbol: SFSymbol
    let link: URL?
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
                detail: status(adapter),
                version: readyMetadata?.version,
                actionCount: readyMetadata?.actions.count,
                symbol: adapter.metadata?.symbol ?? .puzzlepieceExtensionFill,
                link: adapter.metadata?.link
            )
        })
    }

    nonisolated static func sorted(items: [AdapterListItem]) -> [AdapterListItem] {
        items.sorted { lhs, rhs in
            let comparison = lhs.providerName.localizedStandardCompare(rhs.providerName)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }

    @MainActor
    static func status(_ adapter: AdapterClient) -> String {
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
    @State private var inspectedAdapter: AdapterClient?

    private var showingDetails: Binding<Bool> {
        Binding(get: { inspectedAdapter != nil }, set: { if !$0 { inspectedAdapter = nil } })
    }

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
                    let item = adapter.wrappedValue
                    AdapterListRow(adapter: item) {
                        inspectedAdapter = registry.adapters.first { $0.id == item.id }
                    }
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
                .luminareModal(isPresented: showingDetails) {
                    if let inspectedAdapter {
                        AdapterDetailsView(adapter: inspectedAdapter, isPresented: showingDetails)
                    }
                }
            }
        }
        .onChange(of: registry.adapters.map(\.id)) { _, ids in
            if let inspectedAdapter, !ids.contains(inspectedAdapter.id) { self.inspectedAdapter = nil }
        }
        .luminareModal(isPresented: $isManagingAdapters) {
            ExtensionBrowserSheet(isPresented: $isManagingAdapters)
        }
        .luminareModalCornerRadius(20)
        .luminareModalClosesOnDefocus(false)
    }
}

private struct AdapterListRow: View {
    let adapter: AdapterListItem
    let showDetails: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 8) {
            Button(action: showDetails) {
                HStack(spacing: 10) {
                    Image(systemSymbol: adapter.symbol)
                        .font(.title3)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(adapter.providerName).lineLimit(1)
                        subtitle
                    }
                    Spacer()
                    Image(systemSymbol: .infoCircle)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show adapter details")
            .accessibilityIdentifier("adapter-details-\(adapter.id)")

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
                .accessibilityLabel("Open website")
            }
        }
        .padding(.horizontal, 12)
    }

    private var subtitle: some View {
        HStack(spacing: 4) {
            if let version = adapter.version, let actionCount = adapter.actionCount {
                Image(systemSymbol: .clockArrowTriangleheadCounterclockwiseRotate90)
                Text(version)
                separator
                Image(systemSymbol: .switch2)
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
