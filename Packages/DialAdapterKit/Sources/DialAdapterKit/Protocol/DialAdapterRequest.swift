import Foundation

public enum DialAdapterRequest: Codable, Equatable, Sendable {
    case metadata(protocolVersion: Int)
    case beginSession(DialAdapterSession)
    case executeCommand(DialAdapterSession)
    case handle(DialAdapterEvent)
    case endSession
    case ping
}

public struct DialAdapterSession: Codable, Equatable, Sendable {
    public let targetBundleIdentifier: String
    public let targetProcessIdentifier: Int32
    public let targetApplicationVersion: String?
    public let actionID: String
    public let configuration: [String: DialAdapterConfigurationValue]

    public init(
        targetBundleIdentifier: String,
        targetProcessIdentifier: Int32,
        targetApplicationVersion: String?,
        actionID: String,
        configuration: [String: DialAdapterConfigurationValue] = [:]
    ) {
        self.targetBundleIdentifier = targetBundleIdentifier
        self.targetProcessIdentifier = targetProcessIdentifier
        self.targetApplicationVersion = targetApplicationVersion
        self.actionID = actionID
        self.configuration = configuration
    }
}

public enum DialAdapterConfigurationValue: Codable, Equatable, Hashable, Sendable {
    case bool(Bool)
    case number(Double)
    case string(String)
}

public enum DialAdapterEvent: Codable, Equatable, Sendable {
    case rotation(
        delta: Int,
        velocity: Double,
        isPressed: Bool,
        timestamp: UInt64
    )
    case click(timestamp: UInt64)
    case doubleClick(timestamp: UInt64)
    case pressingChanged(
        isPressed: Bool,
        followsClick: Bool,
        timestamp: UInt64
    )
    case interactionEnded(timestamp: UInt64)
    case cancelled(timestamp: UInt64)

    public var isPressed: Bool {
        switch self {
        case let .rotation(_, _, isPressed, _),
             let .pressingChanged(isPressed, _, _):
            isPressed
        case .click, .doubleClick, .interactionEnded, .cancelled:
            false
        }
    }

    public var timestamp: UInt64 {
        switch self {
        case let .rotation(_, _, _, timestamp),
             let .click(timestamp),
             let .doubleClick(timestamp),
             let .pressingChanged(_, _, timestamp),
             let .interactionEnded(timestamp),
             let .cancelled(timestamp):
            timestamp
        }
    }
}
