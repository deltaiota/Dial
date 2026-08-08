import Defaults
import DialAdapterKit
import Foundation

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
    }

    let id: UUID
    var name: String
    var symbolName: String
    var kind: Kind
    var hapticsEnabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String,
        kind: Kind,
        hapticsEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.kind = kind
        self.hapticsEnabled = hapticsEnabled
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
