import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

nonisolated enum AdapterApplicationScope: Equatable {
    case all, none, only([String]), except([String])

    init(_ compatibility: DialAdapterApplicationCompatibility) {
        switch compatibility {
        case let .blacklist(ids): self = ids.isEmpty ? .all : .except(ids)
        case let .whitelist(ids): self = ids.isEmpty ? .none : .only(ids)
        }
    }
}

struct AdapterDetailsView: View {
    let item: AdapterListItem
    @Binding var isPresented: Bool
    let installed: () -> Void
    @Environment(\.locale) private var locale
    @State private var isInstalling = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemSymbol: item.symbol)
                    .font(.title2)
                Text(verbatim: item.entry?.name ?? item.name)
                    .font(.headline)
                Spacer()
                if let version = item.container?.version ?? item.client?.metadata?.version ?? item.entry?.release?.version {
                    Text("Version \(version)").foregroundStyle(.secondary)
                }
            }
            .padding(16)
            Divider()
            LuminareForm {
                let metadata = item.client?.metadata
                if let description = metadata?.description ?? item.entry?.localizedSummary(locale: locale) {
                    Text(verbatim: description)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let adapter = item.client, adapter.state != .ready {
                    if adapter.incompatibleProtocol {
                        Text("The adapter and Dial use different protocol versions. Install compatible versions of both.")
                    } else {
                        Text(verbatim: AdapterSettingsPresentation.status(adapter))
                        if adapter.state != .connecting {
                            LuminareSection {
                                Button("Retry") { Task { await AdapterRegistry.shared.retry(adapter) } }
                                    .luminareRoundingBehavior(top: true, bottom: true)
                            }
                        }
                    }
                }
                if let entry = item.entry {
                    AdapterSetupView(entry: entry, item: item, isInstalling: $isInstalling) {
                        isPresented = false
                        installed()
                    }
                }
                if item.entry != nil || metadata != nil {
                    LuminareSection {
                        if let developer = metadata?.developer ?? item.entry?.developer, !developer.isEmpty {
                            LuminareCompose("Developer") { Text(verbatim: developer) }
                        }
                        if let metadata {
                            applications(AdapterApplicationScope(metadata.applicationCompatibility))
                        }
                        if let entry = item.entry {
                            LuminareCompose("Requires") { Text("macOS \(entry.minimumMacOS)+") }
                            Link("Source Code", destination: entry.website)
                                .luminareRoundingBehavior(top: false, bottom: true)
                        }
                    }
                }
                if let metadata {
                    if !metadata.actions.isEmpty {
                        LuminareSection("Supported Actions") {
                            ForEach(metadata.actions) { action in
                                HStack(spacing: 10) {
                                    Image(systemSymbol: action.symbol).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: action.name)
                                        if let description = action.description {
                                            Text(verbatim: description)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            Divider()
            Button(TK.Action.done) { isPresented = false }
                .disabled(isInstalling)
                .buttonStyle(.luminare(overrideUseMainStyle: true))
                .keyboardShortcut(.defaultAction)
                .luminareCornerRadius(8)
                .frame(height: 32)
                .padding(16)
        }
        .frame(width: 440, height: 460)
        .onExitCommand { if !isInstalling { isPresented = false } }
    }

    @ViewBuilder
    private func applications(_ scope: AdapterApplicationScope) -> some View {
        switch scope {
        case .all:
            LuminareCompose("Supported Applications") { Text("All Applications") }
        case .none:
            LuminareCompose("Supported Applications") { Text("None") }
        case let .only(ids):
            applicationList("Supported Applications", identifiers: ids)
        case let .except(ids):
            applicationList("All Applications Except", identifiers: ids)
        }
    }

    private func applicationList(_ title: LocalizedStringKey, identifiers: [String]) -> some View {
        let names = Set(identifiers.map { MockApplicationCatalog.displayName(for: $0) })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return LuminareCompose(title) {
            Text(verbatim: names.joined(separator: "\n"))
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}
