import DialAdapterKit
import Foundation

public actor CounterAdapterHandler: DialAdapterHandler {
    private struct Session {
        let increment: Int
        var value = 0
    }

    private var session: Session?

    public init() {}

    public func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse {
        switch request {
        case .metadata:
            .metadata(Self.metadata)
        case .ping:
            .pong
        case let .beginSession(details):
            begin(details)
        case let .executeCommand(details):
            executeCommand(details)
        case .endSession:
            end()
        case let .handle(event):
            handle(event)
        }
    }

    private func begin(_ details: DialAdapterSession) -> DialAdapterResponse {
        guard details.actionID == Self.actionID else {
            session = nil
            return failure(code: "unknown-action", message: String(localized: "The selected counter action is unavailable.", bundle: .module))
        }

        let configuration = Self.metadata.configurationValues(
            for: details.actionID,
            overrides: details.configuration
        )
        guard case let .number(increment) = configuration[Self.incrementConfigurationID] else {
            session = nil
            return failure(code: "invalid-configuration", message: String(localized: "The counter increment is invalid.", bundle: .module))
        }

        session = Session(increment: Int(increment))
        return .acknowledged
    }

    private func executeCommand(_ details: DialAdapterSession) -> DialAdapterResponse {
        failure(
            code: "unknown-command",
            message: String(localized: "The selected counter command is unavailable.", bundle: .module)
        )
    }

    private func end() -> DialAdapterResponse {
        session = nil
        return .acknowledged
    }

    private func handle(_ event: DialAdapterEvent) -> DialAdapterResponse {
        guard var session else {
            return failure(code: "no-session", message: String(localized: "Start a counter session before sending input.", bundle: .module))
        }

        switch event {
        case let .rotation(delta, _, _, _):
            let (change, multiplicationOverflow) = delta.multipliedReportingOverflow(by: session.increment)
            let (value, additionOverflow) = session.value.addingReportingOverflow(change)
            guard !multiplicationOverflow, !additionOverflow else {
                return failure(code: "counter-overflow", message: String(localized: "The counter reached its numeric limit.", bundle: .module))
            }
            session.value = value
            self.session = session
            return output(value: value, haptic: delta == 0 ? .none : .detent)
        case .click:
            session.value = 0
            self.session = session
            return output(value: 0, haptic: .confirmation)
        case .cancelled:
            self.session = nil
            return .acknowledged
        case .doubleClick, .pressingChanged, .interactionEnded:
            return .acknowledged
        }
    }

    private func output(value: Int, haptic: DialAdapterOutput.Haptic) -> DialAdapterResponse {
        .handled(.init(
            displayValue: value.formatted(),
            displaySubtitle: String(localized: "Counter", bundle: .module),
            haptic: haptic
        ))
    }

    private func failure(code: String, message: String) -> DialAdapterResponse {
        .failure(.init(code: code, message: message, isRecoverable: true))
    }
}
