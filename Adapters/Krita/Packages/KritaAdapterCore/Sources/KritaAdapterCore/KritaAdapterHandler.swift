import DialAdapterKit
import Foundation

public actor KritaAdapterHandler: DialAdapterHandler {
    private let send: @Sendable (KritaBridge.Request) async throws -> KritaBridge.Response
    private var session: DialAdapterSession?
    private var color: ColorEdit?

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
                    return try .handled(brushReadout(response, haptic: .none))
                case let (.tool, .rotation(delta, _, _, _)) where delta != 0:
                    var remaining = delta
                    while remaining != 0 {
                        let batch = min(32, max(-32, remaining))
                        let result = try await send(.init(op: .stepTool, pid: pid, delta: batch))
                        remaining -= batch
                        if remaining == 0, result.value != nil {
                            return try .handled(brushReadout(result, haptic: .detent))
                        }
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
        color = nil
    }

    private func brushReadout(_ response: KritaBridge.Response, haptic: DialAdapterOutput.Haptic) throws -> DialAdapterOutput {
        guard let size = response.value, size.isFinite, size > 0, response.unit == "px" else { throw KritaBridge.Failure.invalidReply }
        return .init(
            displayValue: String(localized: "\(size.formatted(.number.precision(.fractionLength(0 ... 2)))) px"),
            displaySubtitle: String(localized: "Brush Size"), haptic: haptic
        )
    }

    private func changeColor(_ event: DialAdapterEvent, session: DialAdapterSession) async throws -> DialAdapterOutput {
        let pid = session.targetProcessIdentifier
        var edit: ColorEdit
        if case .rotation = event, let color, color.conditional {
            edit = color
        } else {
            let sample = try await send(.init(op: .color, pid: pid))
            if var color, color.readback == sample.rgba {
                color.conditional = sample.conditional == true
                edit = color
            } else {
                edit = try ColorEdit(sample, session: session, channel: color?.selection.channel)
            }
        }
        switch event {
        case .click:
            let channels = edit.selection.channels
            let index = channels.firstIndex(of: edit.selection.channel) ?? 0
            edit.selection.select(channels[(index + 1) % channels.count])
            color = edit
            return edit.output(haptic: .detent)
        case let .rotation(delta, _, pressed, _):
            // Rebase only an explicitly rejected write. Never replay a possibly applied edit.
            for attempt in 0 ... 1 {
                edit.selection.rotate(degrees: Double(delta) * (pressed ? 0.1 : 1))
                let result = try await send(edit.request(pid: pid))
                if result.applied == false {
                    edit = try ColorEdit(result, session: session, channel: edit.selection.channel)
                    if attempt == 0 { continue }
                } else {
                    try edit.accept(result)
                }
                break
            }
            color = edit
            return edit.output(haptic: .none)
        default: return .init()
        }
    }
}

private struct ColorEdit {
    var selection: HubColorSelection
    var conditional: Bool
    private(set) var readback: [Double]

    init(_ response: KritaBridge.Response, session: DialAdapterSession, channel: HubColor.Channel?) throws {
        let settings = KritaAdapterHandler.metadata.configurationValues(for: session.actionID, overrides: session.configuration)
        guard case let .string(name) = settings["space"], let space = HubColor.Space(rawValue: name),
              let rgba = response.rgba else { throw KritaBridge.Failure.invalidReply }
        let sample = try response.foreground().converted(to: space)
        self.selection = HubColorSelection(sample, original: settings["compare"] == .bool(true) ? sample : nil, allowsAlpha: settings["alpha"] == .bool(true))
        if let channel { selection.select(channel) }
        self.conditional = response.conditional == true || response.applied == false
        self.readback = rgba
    }

    func request(pid: Int32) -> KritaBridge.Request {
        let rgba: [Double]
        if selection.channel == .alpha {
            rgba = [readback[0], readback[1], readback[2], selection.current.alpha]
        } else {
            let rgb = selection.current.converted(to: .rgb).components / 255
            rgba = [rgb.x, rgb.y, rgb.z, readback[3]].map { min(1, max(0, $0)) }
        }
        return .init(op: .setColor, pid: pid, rgba: rgba, expected: conditional ? readback : nil)
    }

    mutating func accept(_ result: KritaBridge.Response) throws {
        guard let rgba = result.rgba, !conditional || result.applied == true else { throw KritaBridge.Failure.invalidReply }
        _ = try result.foreground()
        // Keep fractional channel values and hue on gray separately from Krita's quantized sample.
        readback = rgba
    }

    func output(haptic: DialAdapterOutput.Haptic) -> DialAdapterOutput {
        .init(haptic: haptic, feedback: .color(current: selection.current, original: selection.original, channel: selection.channel))
    }
}
