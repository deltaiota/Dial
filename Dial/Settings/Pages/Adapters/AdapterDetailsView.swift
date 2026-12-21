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
    let adapter: AdapterClient
    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemSymbol: adapter.metadata?.symbol ?? .puzzlepieceExtensionFill)
                    .font(.title2)
                Text(verbatim: adapter.providerName)
                    .font(.headline)
                Spacer()
                if let version = adapter.metadata?.version {
                    Text("Version \(version)").foregroundStyle(.secondary)
                }
            }
            .padding(16)
            Divider()
            LuminareForm {
                if let metadata = adapter.metadata {
                    if let description = metadata.description {
                        Text(verbatim: description)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    LuminareSection {
                        if let developer = metadata.developer, !developer.isEmpty {
                            LuminareCompose("Developer") { Text(verbatim: developer) }
                        }
                        applications(AdapterApplicationScope(metadata.applicationCompatibility))
                    }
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
                } else {
                    Text(verbatim: AdapterSettingsPresentation.status(adapter))
                }
            }
            Divider()
            Button(TK.Action.done) { isPresented = false }
                .buttonStyle(.luminare(overrideUseMainStyle: true))
                .keyboardShortcut(.defaultAction)
                .luminareCornerRadius(8)
                .frame(height: 32)
                .padding(16)
        }
        .frame(width: 440, height: 460)
        .onExitCommand { isPresented = false }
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
