import Foundation
import SFSafeSymbols

public struct DialAdapterMetadata: Codable, Equatable, Sendable {
    public let identifier: String
    public let name: String
    public let version: String
    public let developer: String?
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
        developer: String? = nil,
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
        self.developer = developer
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
        self.developer = try container.decodeIfPresent(String.self, forKey: .developer)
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
        try container.encodeIfPresent(developer, forKey: .developer)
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
        case developer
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

public enum DialAdapterRotationMode: String, Codable, Sendable {
    case continuous
    case stepped
    case coalesced
}

public enum DialAdapterCommandDismissal: String, Codable, Hashable, Sendable {
    case keepOpen
    case dismiss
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
    public let configuration: [DialAdapterConfigurationField]
    public let rotationMode: DialAdapterRotationMode
    public let commandDismissal: DialAdapterCommandDismissal?

    public init(
        id: String,
        name: String,
        symbol: SFSymbol,
        inputDescriptions: [DialActionInputDescription],
        description: String? = nil,
        clickPolicy: DialClickPolicy = .singleOnly,
        configuration: [DialAdapterConfigurationField] = [],
        rotationMode: DialAdapterRotationMode = .continuous,
        commandDismissal: DialAdapterCommandDismissal? = nil
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbol.rawValue
        precondition(
            commandDismissal != nil || !inputDescriptions.isEmpty,
            "Adapter tool actions must describe at least one input."
        )
        precondition(
            Set(inputDescriptions.map(\.id)).count == inputDescriptions.count,
            "Adapter action input description IDs must be unique."
        )
        self.inputDescriptions = inputDescriptions
        self.description = description
        self.clickPolicy = clickPolicy
        self.configuration = configuration
        self.rotationMode = rotationMode
        self.commandDismissal = commandDismissal
    }

    public static func command(
        id: String,
        name: String,
        symbol: SFSymbol,
        description: String? = nil,
        configuration: [DialAdapterConfigurationField] = [],
        commandDismissal: DialAdapterCommandDismissal = .dismiss
    ) -> Self {
        .init(
            id: id,
            name: name,
            symbol: symbol,
            inputDescriptions: [],
            description: description,
            configuration: configuration,
            commandDismissal: commandDismissal
        )
    }

    public var symbol: SFSymbol {
        SFSymbol(rawValue: symbolName)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.symbolName = try container.decode(String.self, forKey: .symbolName)
        self.commandDismissal = try container.decodeIfPresent(
            DialAdapterCommandDismissal.self,
            forKey: .commandDismissal
        )
        self.inputDescriptions = try container.decode([DialActionInputDescription].self, forKey: .inputDescriptions)
        guard commandDismissal != nil || !inputDescriptions.isEmpty,
              Set(inputDescriptions.map(\.id)).count == inputDescriptions.count
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .inputDescriptions,
                in: container,
                debugDescription: "Adapter actions must provide valid, uniquely identified input descriptions."
            )
        }
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.clickPolicy = try container.decodeIfPresent(DialClickPolicy.self, forKey: .clickPolicy) ?? .singleOnly
        self.configuration = try container.decodeIfPresent(
            [DialAdapterConfigurationField].self,
            forKey: .configuration
        ) ?? []
        self.rotationMode = try container.decodeIfPresent(
            DialAdapterRotationMode.self,
            forKey: .rotationMode
        ) ?? .continuous
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbolName, forKey: .symbolName)
        try container.encode(inputDescriptions, forKey: .inputDescriptions)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encode(clickPolicy, forKey: .clickPolicy)
        try container.encode(configuration, forKey: .configuration)
        try container.encode(rotationMode, forKey: .rotationMode)
        try container.encodeIfPresent(commandDismissal, forKey: .commandDismissal)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case symbolName
        case inputDescriptions
        case description
        case clickPolicy
        case configuration
        case rotationMode
        case commandDismissal
    }
}

public extension DialAdapterMetadata {
    func configurationFields(for actionID: String) -> [DialAdapterConfigurationField] {
        guard let action = actions.first(where: { $0.id == actionID }) else { return [] }

        var identifiers = Set<String>()
        var fields: [DialAdapterConfigurationField] = []
        fields.reserveCapacity(configuration.count + action.configuration.count)
        for field in configuration where field.isValid && identifiers.insert(field.id).inserted {
            fields.append(field)
        }
        for field in action.configuration where field.isValid && identifiers.insert(field.id).inserted {
            fields.append(field)
        }
        return fields
    }

    func configurationValues(
        for actionID: String,
        overrides: [String: DialAdapterConfigurationValue]
    ) -> [String: DialAdapterConfigurationValue] {
        let fields = configurationFields(for: actionID)
        var values = [String: DialAdapterConfigurationValue](minimumCapacity: fields.count)
        for field in fields {
            values[field.id] = field.normalizedValue(overrides[field.id])
        }
        return values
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
    /// Localized labels keyed by the stable values of a choice field.
    public let choiceLabels: [String: String]?

    public init(
        id: String,
        name: String,
        description: String? = nil,
        kind: Kind,
        choiceLabels: [String: String]? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.kind = kind
        self.choiceLabels = choiceLabels
    }

    public func label(forChoice value: String) -> String {
        guard let label = choiceLabels?[value], !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return value
        }
        return label
    }

    fileprivate var isValid: Bool {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return false }

        return switch kind {
        case .toggle, .text:
            true
        case let .number(defaultValue, range, step):
            defaultValue.isFinite
                && range.lowerBound.isFinite
                && range.upperBound.isFinite
                && range.lowerBound < range.upperBound
                && range.contains(defaultValue)
                && step.isFinite
                && step > 0
        case let .choice(defaultValue, options):
            !options.isEmpty
                && Set(options).count == options.count
                && options.contains(defaultValue)
        }
    }

    fileprivate func normalizedValue(
        _ value: DialAdapterConfigurationValue?
    ) -> DialAdapterConfigurationValue {
        switch kind {
        case let .toggle(defaultValue):
            guard case let .bool(value) = value else { return .bool(defaultValue) }
            return .bool(value)
        case let .number(defaultValue, range, step):
            let candidate: Double = if case let .number(value) = value, value.isFinite {
                value
            } else {
                defaultValue
            }
            let clamped = min(max(candidate, range.lowerBound), range.upperBound)
            let stepCount = (clamped - range.lowerBound) / step
            guard stepCount.isFinite else { return .number(clamped) }
            let stepped = range.lowerBound + stepCount.rounded() * step
            return .number(min(max(stepped, range.lowerBound), range.upperBound))
        case let .choice(defaultValue, options):
            guard case let .string(value) = value, options.contains(value) else {
                return .string(defaultValue)
            }
            return .string(value)
        case let .text(defaultValue):
            guard case let .string(value) = value else { return .string(defaultValue) }
            return .string(value)
        }
    }
}
