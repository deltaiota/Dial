import Foundation

public enum DialAdapterRequest: Codable, Equatable, Sendable {
    case metadata(protocolVersion: Int)
    case beginSession(DialAdapterSession)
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

public struct DialAdapterEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case began
        case changed
        case ended
        case cancelled
        case press
        case doublePress
    }

    public let kind: Kind
    public let delta: Int
    public let velocity: Double
    public let isPressed: Bool
    public let timestamp: UInt64

    public init(
        kind: Kind,
        delta: Int = 0,
        velocity: Double = 0,
        isPressed: Bool = false,
        timestamp: UInt64 = 0
    ) {
        self.kind = kind
        self.delta = delta
        self.velocity = velocity
        self.isPressed = isPressed
        self.timestamp = timestamp
    }
}
