import Foundation
import SFSafeSymbols

public struct DialAdapterMetadata: Codable, Equatable, Sendable {
    public let identifier: String
    public let name: String
    public let version: String
    private let symbolName: String
    public let description: String?
    public let link: URL?
    public let actions: [DialAdapterAction]
    public let configuration: [DialAdapterConfigurationField]

    public init(
        identifier: String,
        name: String,
        version: String,
        symbol: SFSymbol = .puzzlepieceExtensionFill,
        description: String? = nil,
        link: URL? = nil,
        actions: [DialAdapterAction],
        configuration: [DialAdapterConfigurationField] = []
    ) {
        self.identifier = identifier
        self.name = name
        self.version = version
        self.symbolName = symbol.rawValue
        self.description = description
        self.link = link
        self.actions = actions
        self.configuration = configuration
    }

    public var symbol: SFSymbol {
        SFSymbol(rawValue: symbolName)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.identifier = try container.decode(String.self, forKey: .identifier)
        self.name = try container.decode(String.self, forKey: .name)
        self.version = try container.decode(String.self, forKey: .version)
        self.symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName)
            ?? SFSymbol.puzzlepieceExtensionFill.rawValue
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.link = try container.decodeIfPresent(URL.self, forKey: .link)
        self.actions = try container.decode([DialAdapterAction].self, forKey: .actions)
        self.configuration = try container.decodeIfPresent(
            [DialAdapterConfigurationField].self,
            forKey: .configuration
        ) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(identifier, forKey: .identifier)
        try container.encode(name, forKey: .name)
        try container.encode(version, forKey: .version)
        try container.encode(symbolName, forKey: .symbolName)
        try container.encode(actions, forKey: .actions)
        try container.encode(configuration, forKey: .configuration)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(link, forKey: .link)
    }

    private enum CodingKeys: String, CodingKey {
        case identifier
        case name
        case version
        case symbolName
        case actions
        case configuration
        case description
        case link
    }
}

public enum DialClickPolicy: String, CaseIterable, Codable, Sendable {
    case singleOnly
    case additiveDoubleClick
    case exclusiveDoubleClick
}

public struct DialAdapterAction: Codable, Equatable, Identifiable, Sendable {
    public enum Availability: Codable, Equatable, Sendable {
        case general
        case applications([String])
    }

    public let id: String
    public let name: String
    private let symbolName: String
    public let description: String?
    public let availability: Availability
    public let clickPolicy: DialClickPolicy

    public init(
        id: String,
        name: String,
        symbol: SFSymbol,
        description: String? = nil,
        availability: Availability = .general,
        clickPolicy: DialClickPolicy = .singleOnly
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbol.rawValue
        self.description = description
        self.availability = availability
        self.clickPolicy = clickPolicy
    }

    public var symbol: SFSymbol {
        SFSymbol(rawValue: symbolName)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.symbolName = try container.decode(String.self, forKey: .symbolName)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.availability = try container.decodeIfPresent(Availability.self, forKey: .availability) ?? .general
        self.clickPolicy = try container.decodeIfPresent(DialClickPolicy.self, forKey: .clickPolicy) ?? .singleOnly
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbolName, forKey: .symbolName)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encode(availability, forKey: .availability)
        try container.encode(clickPolicy, forKey: .clickPolicy)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case symbolName
        case description
        case availability
        case clickPolicy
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
