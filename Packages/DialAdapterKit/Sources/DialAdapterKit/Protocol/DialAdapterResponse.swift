import Foundation

public enum DialAdapterResponse: Codable, Equatable, Sendable {
    case metadata(DialAdapterMetadata)
    case handled(DialAdapterOutput)
    case acknowledged
    case failure(DialAdapterFailure)
    case pong
}

public struct DialAdapterOutput: Codable, Equatable, Sendable {
    public enum Haptic: String, Codable, Sendable {
        case none
        case detent
        case confirmation
        case error
    }

    public let displayValue: String?
    public let displaySubtitle: String?
    public let haptic: Haptic
    public let hostAction: DialAdapterHostAction?

    public init(
        displayValue: String? = nil,
        displaySubtitle: String? = nil,
        haptic: Haptic = .none,
        hostAction: DialAdapterHostAction? = nil
    ) {
        self.displayValue = displayValue
        self.displaySubtitle = displaySubtitle
        self.haptic = haptic
        self.hostAction = hostAction
    }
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
