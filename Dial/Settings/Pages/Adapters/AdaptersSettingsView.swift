import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

nonisolated struct AdapterListItem: Hashable, Identifiable {
    let id: String
    let providerName: String
    let name: String
    let detail: String
}

nonisolated struct AdapterProviderGroup: Hashable, Identifiable {
    let id: String
    let name: String
    let adapters: [AdapterListItem]
}

enum AdapterSettingsPresentation {
    @MainActor
    static func groups(adapters: [AdapterClient]) -> [AdapterProviderGroup] {
        groups(items: adapters.map { adapter in
            AdapterListItem(
                id: adapter.id,
                providerName: adapter.metadata?.name ?? adapter.id,
                name: adapter.metadata?.identifier ?? adapter.id,
                detail: status(adapter)
            )
        })
    }

    nonisolated static func groups(items: [AdapterListItem]) -> [AdapterProviderGroup] {
        Dictionary(grouping: items, by: \.providerName)
            .map { providerName, adapters in
                AdapterProviderGroup(
                    id: providerName,
                    name: providerName,
                    adapters: adapters.sorted { lhs, rhs in
                        let comparison = lhs.name.localizedStandardCompare(rhs.name)
                        return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
                    }
                )
            }
            .sorted { lhs, rhs in
                let comparison = lhs.name.localizedStandardCompare(rhs.name)
                return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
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
    @State private var registry = AdapterRegistry.shared
    @State private var isManagingAdapters = false

    private var groups: [AdapterProviderGroup] {
        AdapterSettingsPresentation.groups(adapters: registry.adapters)
    }

    var body: some View {
        LuminareForm {
            LuminareSection {
                LuminareButtonRow {
                    Button("Manage Adapters") {
                        isManagingAdapters = true
                    }
                }
                .luminareRoundingBehavior(top: true)

                if groups.isEmpty {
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
                    .luminareRoundingBehavior(bottom: true)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groups) { group in
                            AdapterProviderGroupView(group: group)
                        }
                    }
                    .padding(8)
                    .luminareSectionDisableInnerPadding(true)
                    .luminareRoundingBehavior(bottom: true)
                }
            }
            .luminareModal(isPresented: $isManagingAdapters) {
                ExtensionBrowserSheet(isManagingAdapters: $isManagingAdapters)
            }
            .luminareModalCornerRadius(20)
            .luminareModalClosesOnDefocus(false)
        }
    }
}

private struct AdapterProviderGroupView: View {
    let group: AdapterProviderGroup
    @State private var selection: Set<AdapterListItem> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(group.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)

            LuminareList(
                items: .constant(group.adapters),
                selection: $selection,
                id: \.id
            ) { adapter in
                AdapterListRow(adapter: adapter.wrappedValue)
            }
            .luminareListFixedHeight(until: .infinity)
        }
    }
}

private struct AdapterListRow: View {
    let adapter: AdapterListItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemSymbol: .puzzlepieceExtensionFill)
                .font(.title3)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(adapter.name)
                    .lineLimit(1)
                Text(adapter.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
    }
}
