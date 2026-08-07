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

        var axis: Axis = .vertical
        var pointsPerStep: Int = 24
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
