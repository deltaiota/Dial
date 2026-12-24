import DialAdapterKit
import Foundation

public actor CommonAdapterHandler: DialAdapterHandler {
    private enum Session {
        case counter(increment: Int)
        case shortcut(Shortcut)
    }

    private var session: Session?
    private var count = 0

    public init() {}

    public func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse {
        switch request {
        case .metadata: return .metadata(Self.metadata)
        case .ping: return .pong
        case let .beginSession(details): return begin(details)
        case let .executeCommand(details): return executeCommand(details)
        case .endSession, .handle(.cancelled):
            session = nil
            return .acknowledged
        case let .handle(event):
            guard let session else { return failure("no-session", "Start an action before sending input.") }
            switch session {
            case let .counter(increment): return counter(event, increment: increment)
            case let .shortcut(shortcut): return shortcut.handle(event)
            }
        }
    }

    private func executeCommand(_ details: DialAdapterSession) -> DialAdapterResponse {
        guard let command = Self.commands.first(where: { $0.action.id == details.actionID }) else {
            return failure("unknown-command", "This command is unavailable.")
        }
        return .handled(command.output)
    }

    private func begin(_ details: DialAdapterSession) -> DialAdapterResponse {
        session = nil
        if details.actionID == Self.counterID {
            let values = Self.metadata.configurationValues(for: details.actionID, overrides: details.configuration)
            guard case let .number(increment) = values[Self.incrementID] else {
                return failure("invalid-configuration", "Invalid counter increment.")
            }
            session = .counter(increment: Int(increment))
        } else if let shortcut = Self.shortcuts.first(where: { $0.action.id == details.actionID }) {
            session = .shortcut(shortcut)
        } else {
            return failure("unknown-action", "This action is unavailable.")
        }
        return .acknowledged
    }

    private func counter(_ event: DialAdapterEvent, increment: Int) -> DialAdapterResponse {
        let haptic: DialAdapterOutput.Haptic
        switch event {
        case let .rotation(delta, _, _, _) where delta != 0:
            let (change, overflow) = delta.multipliedReportingOverflow(by: increment)
            let (next, exceeded) = count.addingReportingOverflow(change)
            guard !overflow, !exceeded else { return failure("counter-overflow", "The counter reached its numeric limit.") }
            count = next
            haptic = .detent
        case .click:
            count = 0
            haptic = .confirmation
        default: return .acknowledged
        }
        return .handled(.init(displayValue: count.formatted(), displaySubtitle: String(localized: "Counter", bundle: .module), haptic: haptic))
    }

    private func failure(_ code: String, _ message: String.LocalizationValue) -> DialAdapterResponse {
        .failure(.init(code: code, message: String(localized: message, bundle: .module), isRecoverable: true))
    }
}
