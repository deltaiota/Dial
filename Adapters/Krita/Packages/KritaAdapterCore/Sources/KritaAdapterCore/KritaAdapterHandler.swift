import DialAdapterKit
import Foundation

public actor KritaAdapterHandler: DialAdapterHandler {
    private let send: @Sendable (KritaBridge.Request) async throws -> KritaBridge.Response
    private var session: DialAdapterSession?
    private var color: ColorEdit?
    private var brushParameter = KritaBridge.BrushParameter.size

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
                case (.brushParameters, .click):
                    let parameter = brushParameter.next
                    let response = try await send(.init(op: .brushParameter, pid: pid, parameter: parameter, delta: 0, fine: false))
                    brushParameter = parameter
                    return try .handled(brushParameterReadout(response, parameter: parameter, haptic: .detent))
                case let (.brushParameters, .rotation(delta, _, pressed, _)):
                    let response = try await send(.init(op: .brushParameter, pid: pid, parameter: brushParameter, delta: delta, fine: pressed))
                    return try .handled(brushParameterReadout(response, parameter: brushParameter, haptic: .none))
                case (.canvasRotation, .click):
                    let response = try await send(.init(op: .canvasRotation, pid: pid, delta: 0, fine: false))
                    return try .handled(canvasRotationReadout(response))
                case let (.canvasRotation, .rotation(delta, _, pressed, _)):
                    let response = try await send(.init(op: .canvasRotation, pid: pid, delta: delta, fine: pressed))
                    let rotationDelta = Double(delta) * (pressed ? 0.1 : 1)
                    return try .handled(canvasRotationReadout(response, rotationDelta: rotationDelta))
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
        brushParameter = .size
    }

    private func brushReadout(_ response: KritaBridge.Response, haptic: DialAdapterOutput.Haptic) throws -> DialAdapterOutput {
        guard let size = response.value, size.isFinite, size > 0, response.unit == "px" else { throw KritaBridge.Failure.invalidReply }
        return .init(
            displayValue: String(localized: "\(size.formatted(.number.precision(.fractionLength(0 ... 2)))) px", bundle: .module),
            displaySubtitle: String(localized: "Brush Size", bundle: .module), haptic: haptic
        )
    }

    private func brushParameterReadout(
        _ response: KritaBridge.Response,
        parameter: KritaBridge.BrushParameter,
        haptic: DialAdapterOutput.Haptic
    ) throws -> DialAdapterOutput {
        switch parameter {
        case .size:
            return try brushReadout(response, haptic: haptic)
        case .opacity, .flow:
            guard let value = response.value, (0 ... 1).contains(value), response.unit == "fraction" else { throw KritaBridge.Failure.invalidReply }
            let name = parameter.localizedName
            return .init(
                displaySubtitle: name,
                haptic: haptic,
                feedback: .gauge(
                    progress: value,
                    value: value.formatted(.percent.precision(.fractionLength(0 ... 1)))
                )
            )
        }
    }

    private static func angleText(_ degrees: Double) -> String {
        String(localized: "\(degrees.formatted(.number.precision(.fractionLength(0 ... 1))))°", bundle: .module)
    }

    private static let angleSamples = DialAdapterOutput.ReadoutSamples(values: [angleText(-179.9)])

    private func canvasRotationReadout(_ response: KritaBridge.Response, rotationDelta: Double? = nil) throws -> DialAdapterOutput {
        guard let value = response.value, let previous = response.previous,
              value.isFinite, previous.isFinite,
              (-180 ... 180).contains(value), (-180 ... 180).contains(previous),
              response.unit == "degrees" else { throw KritaBridge.Failure.invalidReply }
        let displayedValue = value == 0 ? 0 : value
        let returnedToZero = displayedValue == 0 && previous != 0
        let crossedZero = if let rotationDelta, rotationDelta > 0 {
            floor((previous + rotationDelta) / 360) > floor(previous / 360)
        } else if let rotationDelta, rotationDelta < 0 {
            ceil((previous + rotationDelta) / 360) < ceil(previous / 360)
        } else {
            false
        }
        return .init(
            displaySubtitle: String(localized: "Rotation", bundle: .module),
            readoutSamples: Self.angleSamples,
            haptic: returnedToZero || crossedZero ? .detent : .none,
            feedback: .bipolar(
                progress: displayedValue / 180,
                value: Self.angleText(displayedValue)
            )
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

private extension KritaBridge.BrushParameter {
    var next: Self {
        switch self {
        case .size: .opacity
        case .opacity: .flow
        case .flow: .size
        }
    }

    var localizedName: String {
        switch self {
        case .size: String(localized: "Brush Size", bundle: .module)
        case .opacity: String(localized: "Opacity", bundle: .module)
        case .flow: String(localized: "Flow", bundle: .module)
        }
    }
}

private struct ColorEdit {
    var selection: HUDColorSelection
    var conditional: Bool
    private(set) var readback: [Double]

    init(_ response: KritaBridge.Response, session: DialAdapterSession, channel: HUDColor.Channel?) throws {
        let settings = KritaAdapterHandler.metadata.configurationValues(for: session.actionID, overrides: session.configuration)
        guard case let .string(name) = settings["space"], let space = HUDColor.Space(rawValue: name),
              let rgba = response.rgba else { throw KritaBridge.Failure.invalidReply }
        let sample = try response.foreground().converted(to: space)
        self.selection = HUDColorSelection(sample, original: settings["compare"] == .bool(true) ? sample : nil, allowsAlpha: settings["alpha"] == .bool(true))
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
