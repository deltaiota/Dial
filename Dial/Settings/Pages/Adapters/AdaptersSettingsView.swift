import AppKit
import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

struct AdapterListItem: Hashable, Identifiable {
    let client: AdapterClient?
    let entry: AdapterCatalog.Entry?
    let container: AdapterContainer?

    struct Identity: Hashable {
        let extensionID: String
        let connection: ObjectIdentifier?
    }

    let id: Identity
    let name: String

    init(client: AdapterClient, entry: AdapterCatalog.Entry? = nil, container: AdapterContainer? = nil) {
        self.client = client
        self.entry = entry
        self.container = container
        self.id = Identity(extensionID: client.id, connection: ObjectIdentifier(client))
        self.name = client.providerName
    }

    init(entry: AdapterCatalog.Entry, container: AdapterContainer?) {
        self.client = nil
        self.entry = entry
        self.container = container
        self.id = Identity(extensionID: entry.id.extensionID, connection: nil)
        self.name = entry.name
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
enum AdapterSettingsPresentation {
    static func items(
        adapters: [AdapterClient], entries: [AdapterCatalog.Entry] = [],
        containers: [AdapterCatalog.Product: AdapterContainer] = [:], discover: Bool = false, query: String = ""
    ) -> [AdapterListItem] {
        var remaining = Dictionary(uniqueKeysWithValues: adapters.map { ($0.id, $0) })
        var rows: [AdapterListItem] = []
        for entry in entries {
            let client = remaining.removeValue(forKey: entry.id.extensionID)
            let container = containers[entry.id]
            if discover {
                guard entry.matches(query) else { continue }
            } else if client == nil, container == nil { continue }
            if let client {
                rows.append(AdapterListItem(client: client, entry: entry, container: container))
            } else {
                rows.append(AdapterListItem(entry: entry, container: container))
            }
        }
        guard !discover else { return rows }
        rows += remaining.values.map { AdapterListItem(client: $0) }
        return rows.sorted { lhs, rhs in
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            if comparison == .orderedSame { return lhs.id.extensionID < rhs.id.extensionID }
            return comparison == .orderedAscending
        }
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

struct AdapterTabPicker: View {
    @Binding var selection: AdaptersSettingsView.Tab

    var body: some View {
        LuminareCompactPicker(selection: $selection) {
            ForEach(AdaptersSettingsView.Tab.allCases, id: \.self) { tab in
                Text(tab.title)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .luminareCompactPickerStyle(.segmented)
        .frame(width: 184, height: 36)
    }
}

struct AdaptersSettingsView: View {
    enum Tab: CaseIterable {
        case installed, discover

        var title: LocalizedStringKey {
            switch self {
            case .installed: "Installed"
            case .discover: "Discover"
            }
        }
    }

    @State private var isManagingAdapters = false
    @State private var selection: Set<AdapterListItem> = []
    @Binding var tab: Tab
    @State private var query = ""
    private let inventory = AdapterInventory.shared

    var body: some View {
        let items = AdapterSettingsPresentation.items(
            adapters: AdapterRegistry.shared.adapters,
            entries: inventory.entries, containers: inventory.containers,
            discover: tab == .discover, query: query
        )
        LuminareForm {
            LuminareSection {
                if tab == .installed {
                    LuminareButtonRow {
                        Button("Manage Adapters") { isManagingAdapters = true }
                        Button("Refresh Catalog") { Task { await inventory.refresh() } }
                            .disabled(inventory.refreshing)
                    }
                    .luminareRoundingBehavior(top: true, bottom: false)
                } else {
                    LuminareButtonRow {
                        LuminareSearchField("Search adapters…", text: $query)
                        refreshButton
                            .luminareContentSize(aspectRatio: 1, contentMode: .fit, hasFixedHeight: true)
                    }
                    .luminareRoundingBehavior(top: true, bottom: false)
                }
                LuminareList(items: .constant(items), selection: $selection, id: \.id) { item in
                    AdapterListRow(item: item.wrappedValue, discover: tab == .discover) {
                        isManagingAdapters = true
                    } installed: {
                        inventory.rescan()
                        tab = .installed
                    }
                } emptyView: {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemSymbol: .puzzlepieceExtension).font(.title2)
                            if tab == .installed {
                                Text("No adapters installed").font(.title3)
                                Button("Discover Adapters") { tab = .discover }
                                    .buttonStyle(.link)
                            } else if inventory.entries.isEmpty {
                                Text("Adapter catalog unavailable")
                            } else {
                                Text("No matching adapters")
                            }
                        }
                        .foregroundStyle(.secondary)
                        .padding()
                        Spacer()
                    }
                }
                .luminareRoundingBehavior(top: false, bottom: true)
                .id(tab == .discover ? items.map(\.id) : nil)
                .luminareListItemHeight(tab == .discover ? 72 : 52)
                .luminareListFixedHeight(until: .infinity)
            } footer: {
                if inventory.refreshFailed, !inventory.entries.isEmpty {
                    Text("Couldn’t refresh the catalog. Showing the last available version.")
                }
            }
        }
        .onAppear { inventory.rescan() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            inventory.rescan()
        }
        .onChange(of: tab) { selection.removeAll() }
        .onChange(of: isManagingAdapters) { if !isManagingAdapters { inventory.rescan() } }
        .luminareModal(isPresented: $isManagingAdapters) {
            ExtensionBrowserSheet(isPresented: $isManagingAdapters)
        }
        .luminareModalCornerRadius(20)
        .luminareModalClosesOnDefocus(false)
    }

    private var refreshButton: some View {
        Button { Task { await inventory.refresh() } } label: {
            if inventory.refreshing {
                ProgressView().controlSize(.small)
            } else {
                Image(systemSymbol: .arrowClockwise)
            }
        }
        .disabled(inventory.refreshing)
        .help("Refresh adapter catalog")
        .accessibilityLabel("Refresh adapter catalog")
    }
}

private struct AdapterListRow: View {
    let item: AdapterListItem
    let discover: Bool
    let manage: () -> Void
    let installed: () -> Void
    @State private var showingDetails = false
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 6) {
            Button { showingDetails = true } label: {
                HStack(spacing: 10) {
                    Image(systemSymbol: item.symbol)
                        .font(.title3)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.entry?.name ?? item.name).lineLimit(1).minimumScaleFactor(0.85)
                        subtitle.font(.caption).foregroundStyle(.secondary).lineLimit(discover ? 2 : 1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .accessibilityHint("Show adapter details")
            .accessibilityIdentifier("adapter-details-\(item.id.extensionID)")
            if discover {
                discoverStatus.font(.caption).foregroundStyle(.secondary).frame(maxWidth: 80, alignment: .trailing)
            } else if item.client == nil {
                Button("Enable…", action: manage).foregroundStyle(.tint)
            } else if let link = item.client?.metadata?.link {
                Link(destination: link) {
                    Image(systemSymbol: .link).frame(width: 24, height: 28).contentShape(.rect)
                }.accessibilityLabel("Open website")
            }
            Button { showingDetails = true } label: {
                Image(systemSymbol: .infoCircle).foregroundStyle(.secondary).frame(width: 20, height: 28)
            }
            .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .luminareModal(isPresented: $showingDetails) {
            AdapterDetailsView(item: item, isPresented: $showingDetails, installed: installed)
        }
        .luminareModalClosesOnDefocus(false)
    }

    @ViewBuilder private var discoverStatus: some View {
        if item.updateAvailable {
            Text("Update available").foregroundStyle(.tint)
        } else if item.client != nil || item.container != nil {
            Text("Installed")
        } else if let entry = item.entry {
            if entry.compatibility() != .supported {
                Text("Incompatible")
            } else if entry.release != nil {
                Text("Download available").foregroundStyle(.tint)
            }
        }
    }

    @ViewBuilder private var subtitle: some View {
        if discover, let entry = item.entry {
            Text(verbatim: entry.localizedSummary(locale: locale))
        } else if let adapter = item.client {
            if adapter.incompatibleProtocol {
                Text("Incompatible Dial protocol")
            } else if adapter.state == .ready, let metadata = adapter.metadata {
                HStack(spacing: 4) {
                    Image(systemSymbol: .clockArrowTriangleheadCounterclockwiseRotate90)
                    Text(metadata.version)
                    Text("·")
                    Image(systemSymbol: .switch2)
                    Text("\(metadata.actions.count)")
                    if item.updateAvailable { Text("Update available").foregroundStyle(.tint) }
                }
            } else {
                Text(verbatim: AdapterSettingsPresentation.status(adapter))
            }
        } else {
            Text("Extension not active")
        }
    }
}

@MainActor
extension AdapterListItem {
    var symbol: SFSymbol {
        client?.metadata?.symbol ?? entry?.id.symbol ?? .puzzlepieceExtensionFill
    }

    var updateAvailable: Bool {
        guard let version = container?.version ?? client?.metadata?.version else { return false }
        return entry?.offersUpdate(from: version) == true
    }
}
