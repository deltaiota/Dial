import CryptoKit
import DialAdapterKit
import Foundation

nonisolated struct ActionProvider: Hashable, Identifiable {
    static let builtinID = "builtin"

    let id: String
    let name: String
    let sourceName: String?
    let actions: [DialAction]
    let isBuiltin: Bool

    init(
        id: String,
        name: String,
        sourceName: String? = nil,
        actions: [DialAction],
        isBuiltin: Bool
    ) {
        self.id = id
        self.name = name
        self.sourceName = sourceName
        self.actions = actions
        self.isBuiltin = isBuiltin
    }

    static func builtin(actions: [DialAction] = SystemActionCatalog.defaults) -> Self {
        Self(id: builtinID, name: "Builtin", actions: actions, isBuiltin: true)
    }
}

@MainActor
enum ActionProviderCatalog {
    static func providers(adapters: [AdapterClient]) -> [ActionProvider] {
        [.builtin()] + adapters.compactMap(adapterProvider)
    }

    private static func adapterProvider(_ client: AdapterClient) -> ActionProvider? {
        guard let metadata = client.metadata, !metadata.actions.isEmpty else { return nil }
        let configuration = Dictionary(uniqueKeysWithValues: metadata.configuration.map { field in
            (field.id, field.defaultValue)
        })
        let actions = metadata.actions.map { action in
            let seed = "\(client.id):\(metadata.identifier):\(action.id)"
            let compatibility: DialAction.ApplicationCompatibility = switch action.availability {
            case .general:
                .allApplications
            case let .applications(bundleIdentifiers):
                .init(mode: .whitelist, bundleIdentifiers: bundleIdentifiers)
            }
            return DialAction(
                id: stableUUID(seed),
                name: action.name,
                symbol: action.symbol,
                kind: .adapter(
                    .init(
                        extensionBundleIdentifier: client.id,
                        adapterIdentifier: metadata.identifier,
                        actionID: action.id,
                        configuration: configuration,
                        clickPolicy: action.clickPolicy
                    )
                ),
                inputDescriptions: action.inputDescriptions,
                defaultApplicationCompatibility: compatibility
            )
        }
        return ActionProvider(
            id: "adapter:\(client.id):\(metadata.identifier)",
            name: metadata.name,
            sourceName: client.providerName,
            actions: actions,
            isBuiltin: false
        )
    }

    private static func stableUUID(_ seed: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

private extension DialAdapterConfigurationField {
    var defaultValue: DialAdapterConfigurationValue {
        switch kind {
        case let .toggle(defaultValue): .bool(defaultValue)
        case let .number(defaultValue, _, _): .number(defaultValue)
        case let .choice(defaultValue, _): .string(defaultValue)
        case let .text(defaultValue): .string(defaultValue)
        }
    }
}
