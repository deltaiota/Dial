import Foundation

public struct DialAdapterMetadata: Codable, Equatable, Sendable {
    public let identifier: String
    public let name: String
    public let version: String
    public let supportedBundleIdentifiers: [String]
    public let actions: [DialAdapterAction]
    public let configuration: [DialAdapterConfigurationField]

    public init(
        identifier: String,
        name: String,
        version: String,
        supportedBundleIdentifiers: [String],
        actions: [DialAdapterAction],
        configuration: [DialAdapterConfigurationField] = []
    ) {
        self.identifier = identifier
        self.name = name
        self.version = version
        self.supportedBundleIdentifiers = supportedBundleIdentifiers
        self.actions = actions
        self.configuration = configuration
    }
}

public struct DialAdapterAction: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let symbolName: String
    public let description: String?

    public init(
        id: String,
        name: String,
        symbolName: String,
        description: String? = nil
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.description = description
    }
}

public struct DialAdapterConfigurationField: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
        case toggle(defaultValue: Bool)
        case number(defaultValue: Double, range: ClosedRange<Double>, step: Double)
        case choice(defaultValue: String, options: [String])
        case text(defaultValue: String)
    }

    public let id: String
    public let name: String
    public let description: String?
    public let kind: Kind

    public init(
        id: String,
        name: String,
        description: String? = nil,
        kind: Kind
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.kind = kind
    }
}
