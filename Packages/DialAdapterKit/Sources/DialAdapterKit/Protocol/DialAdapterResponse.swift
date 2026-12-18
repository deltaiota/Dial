import Foundation
import SFSafeSymbols

public enum DialAdapterResponse: Codable, Equatable, Sendable {
    case metadata(DialAdapterMetadata)
    case handled(DialAdapterOutput)
    case acknowledged
    case failure(DialAdapterFailure)
    case pong
}

public struct DialAdapterChoice: Codable, Equatable, Sendable {
    public let name: String
    private let symbolName: String

    public var symbol: SFSymbol { SFSymbol(rawValue: symbolName) }

    public init(name: String, symbol: SFSymbol) {
        self.name = name
        self.symbolName = symbol.rawValue
    }
}

public enum DialAdapterFeedback: Codable, Equatable, Sendable {
    case color(current: HUDColor, original: HUDColor?, channel: HUDColor.Channel)
    case gauge(progress: Double, value: String)
    /// Highlight from the current position to the maximum, without reversing the readout.
    case remaining(progress: Double, value: String)
    /// Mark a single position on the bounded arc. Progress runs clockwise from 0 to 1.
    case position(progress: Double, value: String)
    /// Absolute clockwise angle from twelve o’clock. Negative angles and multiple turns are valid.
    case rotation(degrees: Double)
    /// Signed progress from −1 to 1. Zero is at twelve o’clock; positive values extend clockwise.
    case bipolar(progress: Double, value: String)
    /// A confirmed playhead and up to 96 marker positions, each normalized to 0...1.
    case timeline(progress: Double, timecode: String, markers: [Double] = [])
    /// Zero-based cyclic detents on a full ring.
    case steps(position: Int, count: Int)
    /// Zero-based detents on a bounded arc, including both endpoints.
    case boundedSteps(position: Int, count: Int)
    case selector(items: [DialAdapterChoice], selectedIndex: Int)
    case symbol
}

public struct DialAdapterOutput: Codable, Equatable, Sendable {
    public enum Haptic: String, Codable, Sendable {
        case none
        case detent
        case confirmation
        case error
    }

    /// Localized width references, never displayed. Dial measures up to eight per line.
    public struct ReadoutSamples: Codable, Equatable, Sendable {
        public let values: [String]
        public let subtitles: [String]

        public init(values: [String] = [], subtitles: [String] = []) {
            self.values = values
            self.subtitles = subtitles
        }
    }

    public let displayValue: String?
    public let displaySubtitle: String?
    public let readoutSamples: ReadoutSamples?
    public let haptic: Haptic
    public let hostAction: DialAdapterHostAction?
    public let feedback: DialAdapterFeedback?
    public let symbolOverride: DialAdapterChoice?

    public init(
        displayValue: String? = nil,
        displaySubtitle: String? = nil,
        readoutSamples: ReadoutSamples? = nil,
        haptic: Haptic = .none,
        hostAction: DialAdapterHostAction? = nil,
        feedback: DialAdapterFeedback? = nil,
        symbolOverride: DialAdapterChoice? = nil
    ) {
        self.displayValue = displayValue
        self.displaySubtitle = displaySubtitle
        self.readoutSamples = readoutSamples
        self.haptic = haptic
        self.hostAction = hostAction
        self.feedback = feedback
        self.symbolOverride = symbolOverride
    }
}

/// Modifier bits for a host key chord. These are not CGEventFlags.
public struct DialKeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public static let command = Self(rawValue: 1 << 0)
    public static let control = Self(rawValue: 1 << 1)
    public static let option = Self(rawValue: 1 << 2)
    public static let shift = Self(rawValue: 1 << 3)
    public static let function = Self(rawValue: 1 << 4)
}

public enum DialAdapterHostAction: Codable, Equatable, Sendable {
    case keyChord(keyCode: UInt16, modifiers: UInt64)
    case auxiliaryKey(Int32)
}

public struct DialAdapterFailure: Error, Codable, Equatable, Sendable {
    public let code: String
    public let message: String
    public let isRecoverable: Bool

    public init(code: String, message: String, isRecoverable: Bool) {
        self.code = code
        self.message = message
        self.isRecoverable = isRecoverable
    }
}
