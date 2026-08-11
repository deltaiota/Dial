import Foundation
import SFSafeSymbols

public struct DialAdapterMetadata: Codable, Equatable, Sendable {
    public let identifier: String
    public let name: String
    public let version: String
    private let symbolName: String
    public let description: String?
    public let link: URL?
    public let applicationCompatibility: DialAdapterApplicationCompatibility
    public let actions: [DialAdapterAction]
    public let configuration: [DialAdapterConfigurationField]

    public init(
        identifier: String,
        name: String,
        version: String,
        symbol: SFSymbol = .puzzlepieceExtensionFill,
        description: String? = nil,
        applicationCompatibility: DialAdapterApplicationCompatibility = .blacklist([]),
        link: URL? = nil,
        actions: [DialAdapterAction],
        configuration: [DialAdapterConfigurationField] = []
    ) {
        self.identifier = identifier
        self.name = name
        self.version = version
        self.symbolName = symbol.rawValue
        self.description = description
        self.applicationCompatibility = applicationCompatibility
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
        self.applicationCompatibility = try container.decodeIfPresent(
            DialAdapterApplicationCompatibility.self,
            forKey: .applicationCompatibility
        ) ?? .blacklist([])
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
        try container.encode(applicationCompatibility, forKey: .applicationCompatibility)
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
        case applicationCompatibility
        case actions
        case configuration
        case description
        case link
    }
}

public enum DialAdapterApplicationCompatibility: Codable, Equatable, Sendable {
    case blacklist([String])
    case whitelist([String])
}

public enum DialClickPolicy: String, CaseIterable, Codable, Sendable {
    case singleOnly
    case additiveDoubleClick
    case exclusiveDoubleClick
}

public enum DialActionInput: String, CaseIterable, Codable, Hashable, Sendable {
    case generic = "input"
    case rotate
    case rotateClockwise = "rotate-clockwise"
    case rotateCounterclockwise = "rotate-counterclockwise"
    case click
    case doubleClick = "double-click"
    case press
    case pressRotateClockwise = "press-rotate-clockwise"
    case pressRotateCounterclockwise = "press-rotate-counterclockwise"
    case release

    public var symbol: SFSymbol {
        switch self {
        case .generic: .bolt
        case .rotate: .dialMedium
        case .rotateClockwise, .pressRotateClockwise: .arrowClockwise
        case .rotateCounterclockwise, .pressRotateCounterclockwise: .arrowCounterclockwise
        case .click: .handTap
        case .doubleClick: .handTapFill
        case .press: .handRaised
        case .release: .handRaisedSlash
        }
    }
}

public struct DialActionInputDescription: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let input: DialActionInput
    public let title: String
    public let description: String

    public init(input: DialActionInput, title: String, description: String) {
        precondition(!title.isEmpty, "Input description titles must not be empty.")
        precondition(!description.isEmpty, "Input descriptions must not be empty.")
        self.input = input
        self.title = title
        self.description = description
    }

    public var id: DialActionInput {
        input
    }

    private enum CodingKeys: String, CodingKey {
        case input = "id"
        case title
        case description
    }
}

public struct DialAdapterAction: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    private let symbolName: String
    public let description: String?
    public let inputDescriptions: [DialActionInputDescription]
    public let clickPolicy: DialClickPolicy

    public init(
        id: String,
        name: String,
        symbol: SFSymbol,
        inputDescriptions: [DialActionInputDescription],
        description: String? = nil,
        clickPolicy: DialClickPolicy = .singleOnly
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbol.rawValue
        precondition(!inputDescriptions.isEmpty, "Adapter actions must describe at least one input.")
        precondition(
            Set(inputDescriptions.map(\.id)).count == inputDescriptions.count,
            "Adapter action input description IDs must be unique."
        )
        self.inputDescriptions = inputDescriptions
        self.description = description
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
        self.inputDescriptions = try container.decode([DialActionInputDescription].self, forKey: .inputDescriptions)
        guard !inputDescriptions.isEmpty,
              Set(inputDescriptions.map(\.id)).count == inputDescriptions.count
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .inputDescriptions,
                in: container,
                debugDescription: "Adapter actions must provide uniquely identified input descriptions."
            )
        }
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.clickPolicy = try container.decodeIfPresent(DialClickPolicy.self, forKey: .clickPolicy) ?? .singleOnly
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbolName, forKey: .symbolName)
        try container.encode(inputDescriptions, forKey: .inputDescriptions)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encode(clickPolicy, forKey: .clickPolicy)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case symbolName
        case inputDescriptions
        case description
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
