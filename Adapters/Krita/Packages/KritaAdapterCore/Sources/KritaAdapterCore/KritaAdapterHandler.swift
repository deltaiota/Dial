import DialAdapterKit
import Foundation

public actor KritaAdapterHandler: DialAdapterHandler {
    private let send: @Sendable (KritaBridge.Request) async throws -> KritaBridge.Response
    private var session: DialAdapterSession?
    private var selection: HubColorSelection?
    private var lastReadback: HubColor?

    public init() { self.send = KritaBridge().send }

    init(send: @escaping @Sendable (KritaBridge.Request) async throws -> KritaBridge.Response) {
        self.send = send
    }

    public func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse {
        do {
            switch request {
            case .metadata: return .metadata(Self.metadata)
            case .ping: return .pong
            case .endSession:
                reset()
                return .acknowledged
            case let .beginSession(target):
                reset()
                guard case let .whitelist(apps) = Self.metadata.applicationCompatibility,
                      apps.contains(target.targetBundleIdentifier), target.targetProcessIdentifier > 0,
                      KritaAction(rawValue: target.actionID) != nil else { throw KritaBridge.Failure.wrongProcess }
                session = target
                return .acknowledged
            case let .handle(event):
                guard let session, let action = KritaAction(rawValue: session.actionID) else { throw KritaBridge.Failure.wrongProcess }
                let pid = session.targetProcessIdentifier
                switch (action, event) {
                case (.color, .click), (.color, .rotation):
                    return try await .handled(changeColor(event, session: session))
                case let (.brush, .rotation(delta, _, pressed, _)):
                    let response = try await send(.init(op: .adjustTool, pid: pid, delta: delta, fine: pressed))
                    guard let size = response.value, size.isFinite, size > 0, response.unit == "px" else { throw KritaBridge.Failure.invalidReply }
                    return .handled(.init(displayValue: String(localized: "\(size.formatted(.number.precision(.fractionLength(0 ... 2)))) px"), displaySubtitle: String(localized: "Brush Size")))
                case let (.tool, .rotation(delta, _, _, _)) where delta != 0:
                    var remaining = delta
                    while remaining != 0 {
                        let batch = min(32, max(-32, remaining))
                        _ = try await send(.init(op: .stepTool, pid: pid, delta: batch))
                        remaining -= batch
                    }
                    return .handled(.init(haptic: .detent, feedback: .symbol))
                case (_, .cancelled):
                    reset()
                    return .acknowledged
                default: return .acknowledged
                }
            }
        } catch {
            return .failure(.init(code: "krita", message: error.localizedDescription, isRecoverable: true))
        }
    }

    private func reset() {
        session = nil
        selection = nil
        lastReadback = nil
    }

    private func changeColor(_ event: DialAdapterEvent, session: DialAdapterSession) async throws -> DialAdapterOutput {
        let pid = session.targetProcessIdentifier
        let current = try await send(.init(op: .color, pid: pid)).foreground()
        var edit: HubColorSelection
        if let selection, current == lastReadback {
            edit = selection
        } else {
            let settings = Self.metadata.configurationValues(for: session.actionID, overrides: session.configuration)
            guard case let .string(name) = settings["space"], let space = HubColor.Space(rawValue: name) else { throw KritaBridge.Failure.invalidReply }
            let sample = current.converted(to: space)
            edit = HubColorSelection(sample, original: settings["compare"] == .bool(true) ? sample : nil, allowsAlpha: settings["alpha"] == .bool(true))
            if let selection { edit.select(selection.channel) }
        }
        let haptic: DialAdapterOutput.Haptic
        switch event {
        case .click:
            let channels = edit.channels
            let index = channels.firstIndex(of: edit.channel) ?? 0
            edit.select(channels[(index + 1) % channels.count])
            lastReadback = current
            haptic = .detent
        case let .rotation(delta, _, pressed, _):
            edit.rotate(degrees: Double(delta) * (pressed ? 0.1 : 1))
            let rgb = edit.current.converted(to: .rgb)
            let values = rgb.components / 255
            let rgba = [values.x, values.y, values.z, rgb.alpha].map { min(1, max(0, $0)) }
            lastReadback = try await send(.init(op: .setColor, pid: pid, rgba: rgba)).foreground()
            haptic = .none
        default: return .init()
        }
        // Retain sub-pixel edits and hue on gray; a different readback next time means Krita changed the foreground externally.
        selection = edit
        return .init(haptic: haptic, feedback: .color(current: edit.current, original: edit.original, channel: edit.channel))
    }
}
