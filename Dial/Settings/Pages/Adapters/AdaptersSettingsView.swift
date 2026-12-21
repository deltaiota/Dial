import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

struct AdapterListItem: Hashable, Identifiable {
    let client: AdapterClient

    var id: ObjectIdentifier { ObjectIdentifier(client) }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.client === rhs.client }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
enum AdapterSettingsPresentation {
    static func items(adapters: [AdapterClient]) -> [AdapterListItem] {
        adapters.sorted { lhs, rhs in
            let comparison = lhs.providerName.localizedStandardCompare(rhs.providerName)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }.map(AdapterListItem.init)
    }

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
    @State private var isManagingAdapters = false
    @State private var selection: Set<AdapterListItem> = []
    let adapters: [AdapterListItem]

    init(adapters: [AdapterClient] = AdapterRegistry.shared.adapters) {
        self.adapters = AdapterSettingsPresentation.items(adapters: adapters)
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
                    AdapterListRow(adapter: adapter.wrappedValue.client)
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
                .luminareRoundingBehavior(bottom: true)
                .luminareListFixedHeight(until: .infinity)
            }
        }
        .luminareModal(isPresented: $isManagingAdapters) {
            ExtensionBrowserSheet(isPresented: $isManagingAdapters)
        }
        .luminareModalCornerRadius(20)
        .luminareModalClosesOnDefocus(false)
    }
}

private struct AdapterListRow: View {
    let adapter: AdapterClient
    @State private var showingDetails = false

    var body: some View {
        Button { showingDetails = true } label: {
            HStack(spacing: 10) {
                Image(systemSymbol: adapter.metadata?.symbol ?? .puzzlepieceExtensionFill)
                    .font(.title3)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(adapter.providerName).lineLimit(1)
                    subtitle
                }
                Spacer(minLength: adapter.metadata?.link == nil ? 0 : 28)
                Image(systemSymbol: .infoCircle)
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Show adapter details")
        .accessibilityIdentifier("adapter-details-\(adapter.id)")
        .overlay(alignment: .trailing) {
            if let link = adapter.metadata?.link {
                Link(destination: link) {
                    Image(systemSymbol: .link)
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open website")
                .padding(.trailing, 24)
            }
        }
        .padding(.horizontal, 12)
        .luminareModal(isPresented: $showingDetails) {
            AdapterDetailsView(adapter: adapter, isPresented: $showingDetails)
        }
    }

    private var subtitle: some View {
        HStack(spacing: 4) {
            if adapter.state == .ready, let metadata = adapter.metadata {
                Image(systemSymbol: .clockArrowTriangleheadCounterclockwiseRotate90)
                Text(metadata.version)
                separator
                Image(systemSymbol: .switch2)
                Text("\(metadata.actions.count)")
            } else {
                Text(AdapterSettingsPresentation.status(adapter))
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
