import Defaults
import DialAdapterKit
import Foundation
import SFSafeSymbols
import TranslateKit

nonisolated struct DialAction: Codable, Defaults.Serializable, Hashable, Identifiable {
    enum Kind: Codable, Hashable {
        case scroll(ScrollConfiguration)
        case volume
        case brightness
        case media
        case missionControl
        case keyboard(KeyboardConfiguration)
        case adapter(AdapterConfiguration)
        case none
    }

    struct ScrollConfiguration: Codable, Hashable {
        enum Axis: String, Codable {
            case horizontal
            case vertical
        }

        enum Mode: String, Codable {
            case continuous
            case stepped
        }

        var axis: Axis
        var mode: Mode
        var pointsPerStep: Int

        init(
            axis: Axis = .vertical,
            mode: Mode = .continuous,
            pointsPerStep: Int = 24
        ) {
            self.axis = axis
            self.mode = mode
            self.pointsPerStep = pointsPerStep
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.axis = try container.decodeIfPresent(Axis.self, forKey: .axis) ?? .vertical
            self.mode = try container.decodeIfPresent(Mode.self, forKey: .mode) ?? .continuous
            self.pointsPerStep = try container.decodeIfPresent(Int.self, forKey: .pointsPerStep) ?? 24
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(axis, forKey: .axis)
            try container.encode(mode, forKey: .mode)
            try container.encode(pointsPerStep, forKey: .pointsPerStep)
        }

        private enum CodingKeys: String, CodingKey {
            case axis
            case mode
            case pointsPerStep
        }
    }

    struct KeyboardConfiguration: Codable, Hashable {
        var clockwise: KeyChord?
        var counterclockwise: KeyChord?
        var press: KeyChord?
        var doublePress: KeyChord?
        var pressClockwise: KeyChord?
        var pressCounterclockwise: KeyChord?
    }

    struct AdapterConfiguration: Codable, Hashable {
        var extensionBundleIdentifier: String
        var adapterIdentifier: String
        var actionID: String
        var configuration: [String: DialAdapterConfigurationValue] = [:]
        var clickPolicy: DialClickPolicy = .singleOnly

        init(
            extensionBundleIdentifier: String,
            adapterIdentifier: String,
            actionID: String,
            configuration: [String: DialAdapterConfigurationValue] = [:],
            clickPolicy: DialClickPolicy = .singleOnly
        ) {
            self.extensionBundleIdentifier = extensionBundleIdentifier
            self.adapterIdentifier = adapterIdentifier
            self.actionID = actionID
            self.configuration = configuration
            self.clickPolicy = clickPolicy
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.extensionBundleIdentifier = try container.decode(String.self, forKey: .extensionBundleIdentifier)
            self.adapterIdentifier = try container.decode(String.self, forKey: .adapterIdentifier)
            self.actionID = try container.decode(String.self, forKey: .actionID)
            self.configuration = try container.decodeIfPresent(
                [String: DialAdapterConfigurationValue].self,
                forKey: .configuration
            ) ?? [:]
            self.clickPolicy = try container.decodeIfPresent(
                DialClickPolicy.self,
                forKey: .clickPolicy
            ) ?? .singleOnly
        }
    }

    struct ApplicationCompatibility: Codable, Hashable {
        enum Mode: String, CaseIterable, Codable {
            case blacklist
            case whitelist
        }

        static let allApplications = Self(mode: .blacklist, bundleIdentifiers: [])

        var mode: Mode
        var bundleIdentifiers: [String]

        func allows(bundleIdentifier: String?) -> Bool {
            guard let bundleIdentifier else { return mode == .blacklist }
            let containsApplication = bundleIdentifiers.contains(bundleIdentifier)
            return mode == .whitelist ? containsApplication : !containsApplication
        }
    }

    let id: UUID
    var name: String
    private var symbolName: String
    var kind: Kind
    let inputDescriptions: [DialActionInputDescription]
    var directionReversed: Bool
    var sensitivity: Double
    var hapticsEnabled: Bool
    var defaultApplicationCompatibility: ApplicationCompatibility
    var applicationCompatibilityOverride: ApplicationCompatibility?

    init(
        id: UUID = UUID(),
        name: String,
        symbol: SFSymbol,
        kind: Kind,
        inputDescriptions: [DialActionInputDescription],
        directionReversed: Bool = false,
        sensitivity: Double = 1,
        hapticsEnabled: Bool = true,
        defaultApplicationCompatibility: ApplicationCompatibility = .allApplications,
        applicationCompatibilityOverride: ApplicationCompatibility? = nil
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbol.rawValue
        precondition(!inputDescriptions.isEmpty, "Actions must describe at least one input.")
        precondition(
            Set(inputDescriptions.map(\.id)).count == inputDescriptions.count,
            "Action input description IDs must be unique."
        )
        self.inputDescriptions = inputDescriptions
        self.kind = kind
        self.directionReversed = directionReversed
        self.sensitivity = sensitivity
        self.hapticsEnabled = hapticsEnabled
        self.defaultApplicationCompatibility = defaultApplicationCompatibility
        self.applicationCompatibilityOverride = applicationCompatibilityOverride
    }

    var symbol: SFSymbol {
        SFSymbol(rawValue: symbolName)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.symbolName = try container.decode(String.self, forKey: .symbolName)
        self.kind = try container.decode(Kind.self, forKey: .kind)
        let inputDescriptions = try container.decodeIfPresent(
            [DialActionInputDescription].self,
            forKey: .inputDescriptions
        ) ?? Self.legacyInputDescriptions
        guard !inputDescriptions.isEmpty,
              Set(inputDescriptions.map(\.id)).count == inputDescriptions.count
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .inputDescriptions,
                in: container,
                debugDescription: "Actions must provide uniquely identified input descriptions."
            )
        }
        self.inputDescriptions = inputDescriptions
        self.directionReversed = try container.decodeIfPresent(Bool.self, forKey: .directionReversed) ?? false
        self.sensitivity = try container.decodeIfPresent(Double.self, forKey: .sensitivity) ?? 1
        self.hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        self.defaultApplicationCompatibility = try container.decodeIfPresent(
            ApplicationCompatibility.self,
            forKey: .defaultApplicationCompatibility
        ) ?? .allApplications
        self.applicationCompatibilityOverride = try container.decodeIfPresent(
            ApplicationCompatibility.self,
            forKey: .applicationCompatibilityOverride
        )
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbolName, forKey: .symbolName)
        try container.encode(kind, forKey: .kind)
        try container.encode(inputDescriptions, forKey: .inputDescriptions)
        try container.encode(directionReversed, forKey: .directionReversed)
        try container.encode(sensitivity, forKey: .sensitivity)
        try container.encode(hapticsEnabled, forKey: .hapticsEnabled)
        try container.encode(defaultApplicationCompatibility, forKey: .defaultApplicationCompatibility)
        try container.encodeIfPresent(applicationCompatibilityOverride, forKey: .applicationCompatibilityOverride)
    }

    var effectiveSensitivity: Double {
        min(max(sensitivity, 0.1), 10)
    }

    var clickPolicy: DialClickPolicy {
        switch kind {
        case .media:
            .exclusiveDoubleClick
        case let .keyboard(configuration):
            configuration.doublePress == nil ? .singleOnly : .exclusiveDoubleClick
        case let .adapter(configuration):
            configuration.clickPolicy
        case .scroll, .volume, .brightness, .missionControl, .none:
            .singleOnly
        }
    }

    var applicationCompatibility: ApplicationCompatibility {
        get { applicationCompatibilityOverride ?? defaultApplicationCompatibility }
        set { applicationCompatibilityOverride = newValue }
    }

    func isCompatible(with bundleIdentifier: String?) -> Bool {
        applicationCompatibility.allows(bundleIdentifier: bundleIdentifier)
    }

    var rotationFeedback: DialRotationFeedback {
        guard hapticsEnabled else { return .none }
        return switch kind {
        case let .scroll(configuration):
            configuration.mode == .continuous ? .continuous : .stepped
        case .volume, .brightness, .media, .missionControl, .keyboard:
            .stepped
        case .adapter, .none:
            .none
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case symbolName
        case inputDescriptions
        case kind
        case directionReversed
        case sensitivity
        case hapticsEnabled
        case defaultApplicationCompatibility
        case applicationCompatibilityOverride
    }

    private static let legacyInputDescriptions: [DialActionInputDescription] = [
        .init(
            id: "input",
            title: #tk("Input"),
            description: #tk("Uses the input behavior configured for this action.")
        )
    ]
}

nonisolated struct KeyChord: Codable, Defaults.Serializable, Hashable {
    struct Modifiers: OptionSet, Codable, Hashable {
        let rawValue: UInt64

        static let command = Self(rawValue: 1 << 0)
        static let control = Self(rawValue: 1 << 1)
        static let option = Self(rawValue: 1 << 2)
        static let shift = Self(rawValue: 1 << 3)
        static let function = Self(rawValue: 1 << 4)
    }

    var keyCode: UInt16
    var modifiers: Modifiers = []
}
