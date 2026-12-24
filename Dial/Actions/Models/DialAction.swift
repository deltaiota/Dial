import Defaults
import DialAdapterKit
import Foundation
import SFSafeSymbols
import TranslateKit

nonisolated enum DialRotationInputMode: String, Codable {
    case continuous
    case stepped
}

extension DialAction.ApplicationCompatibility {
    init(_ compatibility: DialAdapterApplicationCompatibility) {
        switch compatibility {
        case let .blacklist(identifiers): self.init(mode: .blacklist, bundleIdentifiers: identifiers)
        case let .whitelist(identifiers): self.init(mode: .whitelist, bundleIdentifiers: identifiers)
        }
    }
}

nonisolated struct DialAction: Codable, Defaults.Serializable, Hashable, Identifiable {
    enum Kind: Codable, Hashable {
        case scroll(ScrollConfiguration)
        case volume
        case brightness
        case adjustUnderCursor
        case media
        case missionControl
        case keyboard(KeyboardConfiguration)
        case adapter(AdapterConfiguration)
        case none
    }

    struct ScrollConfiguration: Codable, Hashable {
        var mode: DialRotationInputMode
        var pressedMode: DialRotationInputMode?
        var pointsPerStep: Int

        init(
            mode: DialRotationInputMode = .continuous,
            pressedMode: DialRotationInputMode? = nil,
            pointsPerStep: Int = 24
        ) {
            self.mode = mode
            self.pressedMode = pressedMode
            self.pointsPerStep = pointsPerStep
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.mode = try container.decodeIfPresent(DialRotationInputMode.self, forKey: .mode) ?? .continuous
            self.pressedMode = try container.decodeIfPresent(DialRotationInputMode.self, forKey: .pressedMode)
            self.pointsPerStep = try container.decodeIfPresent(Int.self, forKey: .pointsPerStep) ?? 24
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(mode, forKey: .mode)
            try container.encodeIfPresent(pressedMode, forKey: .pressedMode)
            try container.encode(pointsPerStep, forKey: .pointsPerStep)
        }

        private enum CodingKeys: String, CodingKey {
            case mode, pressedMode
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
        var rotationMode: DialAdapterRotationMode = .continuous

        init(
            extensionBundleIdentifier: String,
            adapterIdentifier: String,
            actionID: String,
            configuration: [String: DialAdapterConfigurationValue] = [:],
            clickPolicy: DialClickPolicy = .singleOnly,
            rotationMode: DialAdapterRotationMode = .continuous
        ) {
            self.extensionBundleIdentifier = extensionBundleIdentifier
            self.adapterIdentifier = adapterIdentifier
            self.actionID = actionID
            self.configuration = configuration
            self.clickPolicy = clickPolicy
            self.rotationMode = rotationMode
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
            self.rotationMode = try container.decodeIfPresent(DialAdapterRotationMode.self, forKey: .rotationMode) ?? .continuous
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
    var inputDescriptions: [DialActionInputDescription]
    var directionReversed: Bool
    var sensitivity: Double
    var detentsPerRotation: Double?
    var hapticsEnabled: Bool
    var secondaryActionID: UUID?
    var commandDismissal: DialAdapterCommandDismissal?
    var isCommand: Bool { commandDismissal != nil }
    var brightnessTarget: BrightnessTarget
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
        detentsPerRotation: Double? = nil,
        hapticsEnabled: Bool = true,
        brightnessTarget: BrightnessTarget = .underCursor,
        defaultApplicationCompatibility: ApplicationCompatibility = .allApplications,
        applicationCompatibilityOverride: ApplicationCompatibility? = nil,
        commandDismissal: DialAdapterCommandDismissal? = nil
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbol.rawValue
        self.commandDismissal = commandDismissal
        precondition(commandDismissal != nil || !inputDescriptions.isEmpty, "Actions must describe at least one input.")
        precondition(
            Set(inputDescriptions.map(\.id)).count == inputDescriptions.count,
            "Action input description IDs must be unique."
        )
        self.inputDescriptions = inputDescriptions
        self.kind = kind
        self.directionReversed = directionReversed
        self.sensitivity = sensitivity
        self.detentsPerRotation = detentsPerRotation
        self.hapticsEnabled = hapticsEnabled
        self.brightnessTarget = brightnessTarget
        self.defaultApplicationCompatibility = defaultApplicationCompatibility
        self.applicationCompatibilityOverride = applicationCompatibilityOverride
    }

    var symbol: SFSymbol {
        SFSymbol(rawValue: symbolName)
    }

    mutating func refreshAdapter(from metadata: DialAdapterMetadata) {
        guard case var .adapter(config) = kind, config.adapterIdentifier == metadata.identifier,
              let definition = metadata.actions.first(where: { $0.id == config.actionID }) else { return }
        config.rotationMode = definition.rotationMode
        config.clickPolicy = definition.clickPolicy
        config.configuration = metadata.configurationValues(for: config.actionID, overrides: config.configuration)
        kind = .adapter(config)
        name = definition.name
        symbolName = definition.symbol.rawValue
        defaultApplicationCompatibility = .init(metadata.applicationCompatibility)
        inputDescriptions = definition.inputDescriptions
        // Commands may omit inputs. Persist the type change atomically with the descriptions.
        if isCommand != (definition.commandDismissal != nil) { commandDismissal = definition.commandDismissal }
    }

    var isCustomShortcut: Bool {
        if case .keyboard = kind { true } else { false }
    }

    var keyboardConfiguration: KeyboardConfiguration? {
        get {
            guard case let .keyboard(configuration) = kind else { return nil }
            return configuration
        }
        set {
            guard let newValue, isCustomShortcut else { return }
            kind = .keyboard(newValue)
        }
    }

    var shortcutSymbol: SFSymbol {
        get { symbol }
        set {
            guard isCustomShortcut else { return }
            symbolName = newValue.rawValue
        }
    }

    private static let defaultShortcutName = #tk("Shortcut")

    static func customShortcut(
        id: UUID = UUID(),
        name: String = defaultShortcutName,
        symbol: SFSymbol = .keyboard,
        configuration: KeyboardConfiguration = .init()
    ) -> Self {
        Self(
            id: id,
            name: name,
            symbol: symbol,
            kind: .keyboard(configuration),
            inputDescriptions: shortcutInputDescriptions
        )
    }

    static let shortcutInputDescriptions: [DialActionInputDescription] = [
        .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: #tk("Send the assigned shortcut.")),
        .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: #tk("Send the assigned shortcut.")),
        .init(input: .click, title: #tk("Click"), description: #tk("Send the assigned shortcut.")),
        .init(input: .pressRotateClockwise, title: #tk("Press and rotate clockwise"), description: #tk("Send the assigned shortcut.")),
        .init(input: .pressRotateCounterclockwise, title: #tk("Press and rotate counterclockwise"), description: #tk("Send the assigned shortcut."))
    ]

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
        self.commandDismissal = try container.decodeIfPresent(DialAdapterCommandDismissal.self, forKey: .commandDismissal)
        guard commandDismissal != nil || !inputDescriptions.isEmpty,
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
        self.detentsPerRotation = try container.decodeIfPresent(Double.self, forKey: .detentsPerRotation)
        self.hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        self.secondaryActionID = try container.decodeIfPresent(UUID.self, forKey: .secondaryActionID)
        self.brightnessTarget = try container.decodeIfPresent(BrightnessTarget.self, forKey: .brightnessTarget) ?? .underCursor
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
        try container.encodeIfPresent(detentsPerRotation, forKey: .detentsPerRotation)
        try container.encode(hapticsEnabled, forKey: .hapticsEnabled)
        try container.encodeIfPresent(secondaryActionID, forKey: .secondaryActionID)
        try container.encodeIfPresent(commandDismissal, forKey: .commandDismissal)
        if case .brightness = kind {
            try container.encode(brightnessTarget, forKey: .brightnessTarget)
        }
        try container.encode(defaultApplicationCompatibility, forKey: .defaultApplicationCompatibility)
        try container.encodeIfPresent(applicationCompatibilityOverride, forKey: .applicationCompatibilityOverride)
    }

    var hasCustomInput: Bool {
        directionReversed || sensitivity != 1 || detentsPerRotation != nil || !hapticsEnabled || secondaryActionID != nil
    }

    mutating func resetInput() {
        directionReversed = false
        sensitivity = 1
        detentsPerRotation = nil
        hapticsEnabled = true
        secondaryActionID = nil
    }

    var effectiveSensitivity: Double {
        min(max(sensitivity, 0.1), 10)
    }

    var applicationCompatibility: ApplicationCompatibility {
        get { applicationCompatibilityOverride ?? defaultApplicationCompatibility }
        set { applicationCompatibilityOverride = newValue }
    }

    func isCompatible(with bundleIdentifier: String?) -> Bool {
        applicationCompatibility.allows(bundleIdentifier: bundleIdentifier)
    }

    func rotationInputMode(pressed: Bool) -> DialRotationInputMode {
        switch kind {
        case let .scroll(configuration):
            pressed ? configuration.pressedMode ?? configuration.mode : configuration.mode
        case .media:
            pressed ? .stepped : .continuous
        case .missionControl, .keyboard:
            .stepped
        case let .adapter(configuration):
            configuration.rotationMode == .stepped ? .stepped : .continuous
        case .brightness, .volume, .adjustUnderCursor, .none:
            .continuous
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
        case detentsPerRotation
        case hapticsEnabled
        case secondaryActionID, commandDismissal
        case brightnessTarget
        case defaultApplicationCompatibility
        case applicationCompatibilityOverride
    }

    private static let legacyInputDescriptions: [DialActionInputDescription] = [
        .init(input: .generic, title: #tk("Input"), description: #tk("Uses the input behavior configured for this action."))
    ]
}

nonisolated struct KeyChord: Codable, Defaults.Serializable, Hashable {
    var keyCode: UInt16
    var modifiers: DialKeyModifiers = []
}
