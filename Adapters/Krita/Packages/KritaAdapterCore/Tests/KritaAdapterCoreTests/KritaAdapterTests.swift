import DialAdapterKit
import Foundation
@testable import KritaAdapterCore
import Testing

private actor Counter {
    private(set) var value = 0

    func increment() { value += 1 }
}

private actor Canvas {
    var color = [1.0, 0, 0, 1]
    var size = 10.0
    var opacity = 0.75
    var flow = 0.5
    var rotation = 0.0
    var steps: [Int] = []
    var parameters: [KritaBridge.BrushParameter] = []
    var parameterDeltas: [Int] = []
    var parameterFine: [Bool] = []
    var rotationDeltas: [Int] = []
    var rotationFine: [Bool] = []
    var writes = 0
    var reads = 0
    var conflicts = 0
    var contextualTool = KritaBridge.ContextTool.brush
    var tokens: [String?] = []
    var receivedMappings: [[String: KritaBridge.ContextMapping]] = []
    private var locked: KritaBridge.ContextTool?

    func changeTool(_ tool: KritaBridge.ContextTool) { contextualTool = tool }
    private let conditional: Bool

    init(conditional: Bool = true) { self.conditional = conditional }

    func pick(_ value: [Double]) { color = value }

    func send(_ request: KritaBridge.Request) throws -> KritaBridge.Response {
        guard request.pid == 42 else { throw KritaBridge.Failure.wrongProcess }
        var result = KritaBridge.Response(ok: true, pid: 42)
        switch request.op {
        case .color:
            reads += 1
            result.rgba = color
            result.conditional = conditional ? true : nil
        case .setColor:
            if conditional {
                result.applied = request.expected == color
                if result.applied == false {
                    conflicts += 1
                    result.rgba = color
                    return result
                }
            }
            writes += 1
            color = try #require(request.rgba).map { ($0 * 255).rounded() / 255 }
            result.rgba = color
        case .contextTool:
            tokens.append(request.token)
            if request.token == nil { locked = contextualTool }
            guard locked == contextualTool else { throw KritaBridge.Failure.remote("Target changed") }
            let delta = try Double(#require(request.delta))
            let mappings = try #require(request.mappings)
            receivedMappings.append(mappings)
            let mapping = try #require(mappings[contextualTool.rawValue])
            let selection = request.fine == true ? mapping.held : mapping.normal
            let fine = selection == .fine
            let parameter = try #require(fine ? mapping.normal.parameter : selection.parameter)
            result.parameter = parameter
            result.tool = contextualTool
            result.token = String(repeating: "a", count: 32)
            switch parameter {
            case .size:
                size *= pow(fine ? 1.001 : 1.01, delta)
                result.value = size
                result.unit = "px"
            case .opacity:
                opacity = min(1, max(0, opacity + delta * (fine ? 0.001 : 0.01)))
                result.value = opacity
                result.unit = "fraction"
            case .flow:
                flow = min(1, max(0, flow + delta * (fine ? 0.001 : 0.01)))
                result.value = flow
                result.unit = "fraction"
            case .zoom:
                result.value = 2
                result.unit = "scale"
            case .rotation:
                result.previous = rotation
                rotation += delta * (fine ? 0.1 : 1)
                result.value = rotation
                result.unit = "degrees"
            }
        case .adjustTool:
            let scale = request.fine == true ? 1.001 : 1.01
            try size *= pow(scale, Double(#require(request.delta)))
            result.value = size
            result.unit = "px"
        case .stepTool: try steps.append(#require(request.delta))
        case .brushParameter:
            let parameter = try #require(request.parameter)
            let delta = try #require(request.delta)
            let fine = try #require(request.fine)
            parameters.append(parameter)
            parameterDeltas.append(delta)
            parameterFine.append(fine)
            let scale = fine ? 0.1 : 1
            switch parameter {
            case .size:
                size *= pow(fine ? 1.001 : 1.01, Double(delta))
                result.value = size
                result.unit = "px"
            case .opacity:
                opacity = min(1, max(0, opacity + Double(delta) * scale / 100))
                result.value = opacity
                result.unit = "fraction"
            case .flow:
                flow = min(1, max(0, flow + Double(delta) * scale / 100))
                result.value = flow
                result.unit = "fraction"
            }
        case .canvasRotation:
            let delta = try #require(request.delta)
            let fine = try #require(request.fine)
            rotationDeltas.append(delta)
            rotationFine.append(fine)
            result.previous = rotation
            if delta == 0 {
                rotation = 0
            } else {
                rotation += Double(delta) * (fine ? 0.1 : 1)
                rotation.formTruncatingRemainder(dividingBy: 360)
                if rotation > 180 { rotation -= 360 }
                if rotation < -180 { rotation += 360 }
            }
            result.value = rotation
            result.unit = "degrees"
        case .status: result.hasView = true
        }
        return result
    }
}

struct KritaAdapterTests {
    private func target(_ id: String, bundle: String = "org.krita", alpha: Bool = false) -> DialAdapterSession {
        .init(targetBundleIdentifier: bundle, targetProcessIdentifier: 42, targetApplicationVersion: "5.3.5", actionID: id, configuration: ["alpha": .bool(alpha)])
    }

    private func session(_ id: String, bundle: String = "org.krita", alpha: Bool = false) -> DialAdapterRequest {
        .beginSession(target(id, bundle: bundle, alpha: alpha))
    }

    private func turn(_ degrees: Int, fine: Bool = false) -> DialAdapterRequest {
        .handle(.rotation(delta: degrees, velocity: 0, isPressed: fine, timestamp: 0))
    }

    @Test func changingColorRetainsReferenceUntilAnExternalPick() async throws {
        let canvas = Canvas()
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        #expect(await adapter.handle(session("foreground.color")) == .acknowledged)
        guard case let .handled(output) = await adapter.handle(turn(120)),
              case let .color(current, original, channel) = output.feedback else {
            Issue.record("Expected a color readout")
            return
        }
        #expect(channel == .hue)
        #expect(current.value(channel) == 120)
        #expect(original?.value(channel) == 0)
        #expect(await canvas.color == [0, 1, 0, 1])
        await canvas.pick([0, 0, 1, 1])
        guard case let .handled(fine) = await adapter.handle(turn(-5, fine: true)),
              case let .color(updated, reference, _) = fine.feedback else {
            Issue.record("Expected a fine color readout")
            return
        }
        #expect(abs(updated.value(.hue) - 239.5) < 0.001)
        #expect(try abs(#require(reference).value(.hue) - 240) < 0.001)
        #expect(await adapter.handle(.endSession) == .acknowledged)
        guard case .failure = await adapter.handle(turn(5)) else {
            Issue.record("A closed session accepted input")
            return
        }
        #expect(await canvas.writes == 2)
        #expect(await canvas.conflicts == 1)
    }

    @Test(arguments: [true, false])
    func fineTurnsAccumulateBelowCanvasPrecision(_ conditional: Bool) async {
        let canvas = Canvas(conditional: conditional)
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        _ = await adapter.handle(session("foreground.color"))
        for _ in 0 ..< 10 { _ = await adapter.handle(turn(1, fine: true)) }
        #expect(await canvas.color == [1, 4.0 / 255, 0, 1])
        #expect(await canvas.writes == 10)
        #expect(await canvas.reads == (conditional ? 1 : 10))
        #expect(await canvas.conflicts == 0)
    }

    @Test func continuousExternalPicksTakePrecedenceOverTheDial() async {
        let canvas = Canvas()
        let adapter = KritaAdapterHandler { request in
            if request.op == .setColor {
                await canvas.pick(canvas.conflicts == 0 ? [0, 1, 0, 1] : [0, 0, 1, 1])
            }
            return try await canvas.send(request)
        }
        _ = await adapter.handle(session("foreground.color"))
        guard case let .handled(result) = await adapter.handle(turn(20)),
              case let .color(current, original, _) = result.feedback else {
            Issue.record("Expected the last externally selected color")
            return
        }
        #expect(await canvas.conflicts == 2)
        #expect(await canvas.writes == 0)
        #expect(current == original)
        #expect(abs(current.value(.hue) - 240) < 0.001)
    }

    @Test func alphaInLabKeepsTheExactReadbackChannels() async {
        let canvas = Canvas()
        let picked = [17.0 / 255, 58.0 / 255, 199.0 / 255, 1]
        await canvas.pick(picked)
        let adapter = KritaAdapterHandler { request in
            if request.op == .setColor {
                #expect(request.rgba == [picked[0], picked[1], picked[2], 0.5])
            }
            return try await canvas.send(request)
        }
        _ = await adapter.handle(.beginSession(.init(
            targetBundleIdentifier: "org.krita", targetProcessIdentifier: 42, targetApplicationVersion: nil,
            actionID: "foreground.color", configuration: ["space": .string(HUDColor.Space.lab.rawValue), "alpha": .bool(true)]
        )))
        for _ in 0 ..< 3 { _ = await adapter.handle(.handle(.click(timestamp: 0))) }
        _ = await adapter.handle(turn(-180))
        #expect(await canvas.writes == 1)
        #expect(await canvas.color == [picked[0], picked[1], picked[2], 128.0 / 255])
    }

    @Test func contextualTurnsDoNotRetargetUntilTheBoundary() async throws {
        let canvas = Canvas()
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        let declaration = try #require(KritaAdapterHandler.metadata.actions.first { $0.id == "tool.contextual" })
        #expect(declaration.rotationMode == .coalesced)
        #expect(await adapter.handle(session(declaration.id)) == .acknowledged)
        guard case let .handled(size) = await adapter.handle(turn(10, fine: true)) else {
            Issue.record("Missing contextual size")
            return
        }
        #expect(size.displaySubtitle == "Brush Size")
        #expect(await canvas.size == 10 * pow(1.001, 10.0))
        await canvas.changeTool(.fill)
        guard case let .handled(stopped) = await adapter.handle(turn(10, fine: true)) else {
            Issue.record("Missing target change")
            return
        }
        #expect(stopped.displayValue == "Target changed")
        #expect(await adapter.handle(turn(1, fine: true)) == .acknowledged)
        #expect(await canvas.opacity == 0.75)
        #expect(await canvas.tokens == [nil, String(repeating: "a", count: 32)])
        _ = await adapter.handle(.handle(.interactionEnded(timestamp: 1)))
        guard case let .handled(result) = await adapter.handle(turn(-5)), case let .gauge(progress, _) = result.feedback else {
            Issue.record("Expected an opacity gauge after the boundary")
            return
        }
        #expect(progress == 0.7 && result.displaySubtitle == "Opacity")
        _ = await adapter.handle(.handle(.interactionEnded(timestamp: 2)))
        await canvas.changeTool(.zoom)
        guard case let .handled(zoom) = await adapter.handle(turn(20)) else {
            Issue.record("Missing contextual zoom")
            return
        }
        #expect(zoom.displaySubtitle == "Canvas Zoom" && zoom.displayValue == 2.0.formatted(.percent))
        #expect(await canvas.tokens.suffix(2) == [nil, nil])
    }

    @Test func contextualMappingsConfigureEveryToolAndKeepOneLockedTarget() async throws {
        let declaration = try #require(KritaAdapterHandler.metadata.actions.first { $0.id == "tool.contextual" })
        #expect(declaration.configuration.count == KritaBridge.ContextTool.allCases.count * 2)
        #expect(Set(declaration.configuration.map(\.id)) == Set(KritaBridge.ContextTool.allCases.flatMap {
            ["\($0.rawValue).normal", "\($0.rawValue).held"]
        }))
        let heldBrush = try #require(declaration.configuration.first { $0.id == "brush.held" })
        #expect(heldBrush.label(forChoice: "fine") == "Fine adjustment")
        #expect(heldBrush.label(forChoice: "rotation") == "Canvas Rotation")

        let canvas = Canvas()
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        let configuration: [String: DialAdapterConfigurationValue] = [
            "brush.held": .string("opacity"),
            "zoom.held": .string("rotation")
        ]
        #expect(await adapter.handle(.beginSession(.init(
            targetBundleIdentifier: "org.krita",
            targetProcessIdentifier: 42,
            targetApplicationVersion: "5.3.5",
            actionID: declaration.id,
            configuration: configuration
        ))) == .acknowledged)

        guard case let .handled(size) = await adapter.handle(turn(10)) else {
            Issue.record("Missing configured brush size")
            return
        }
        #expect(size.displaySubtitle == "Brush Size")
        guard case let .handled(opacity) = await adapter.handle(turn(10, fine: true)),
              case let .gauge(opacityProgress, _) = opacity.feedback else {
            Issue.record("Missing configured held opacity")
            return
        }
        #expect(opacity.displaySubtitle == "Opacity")
        #expect(abs(opacityProgress - 0.85) < 0.000_001)
        #expect(await canvas.tokens == [nil, String(repeating: "a", count: 32)])

        _ = await adapter.handle(.handle(.interactionEnded(timestamp: 1)))
        await canvas.changeTool(.zoom)
        guard case let .handled(zoom) = await adapter.handle(turn(10)) else {
            Issue.record("Missing configured canvas zoom")
            return
        }
        #expect(zoom.displaySubtitle == "Canvas Zoom")
        guard case let .handled(rotation) = await adapter.handle(turn(10, fine: true)),
              case let .bipolar(progress, value) = rotation.feedback else {
            Issue.record("Missing configured held canvas rotation")
            return
        }
        #expect(rotation.displaySubtitle == "Rotation")
        #expect(abs(progress - 10.0 / 180) < 0.000_001)
        #expect(value.contains("10"))
        #expect(await canvas.rotation == 10)

        let mappings = try #require(await canvas.receivedMappings.first)
        #expect(Set(mappings.keys) == Set(KritaBridge.ContextTool.allCases.map(\.rawValue)))
        #expect(mappings["brush"] == .init(normal: .size, held: .opacity))
        #expect(mappings["fill"] == .init(normal: .opacity, held: .fine))
        #expect(mappings["zoom"] == .init(normal: .zoom, held: .rotation))
    }

    @Test func contextualMappingsRequireTheUpdatedBridgeWithoutLegacyFallback() async {
        let requests = Counter()
        let adapter = KritaAdapterHandler { request in
            await requests.increment()
            #expect(request.mappings?.count == KritaBridge.ContextTool.allCases.count)
            throw KritaBridge.Failure.remote("unexpected field")
        }
        _ = await adapter.handle(session("tool.contextual"))
        guard case let .handled(output) = await adapter.handle(turn(1)) else {
            Issue.record("Missing bridge update guidance")
            return
        }
        #expect(output.displayValue == "Update Dial Bridge")
        #expect(await adapter.handle(turn(1)) == .acknowledged)
        #expect(await requests.value == 1)
    }

    @Test func contextualTurnDoesNotRetryAnUnconfirmedWrite() async {
        let adapter = KritaAdapterHandler { _ in throw KritaBridge.Failure.offline }
        _ = await adapter.handle(session("tool.contextual"))
        guard case .handled = await adapter.handle(turn(1)) else {
            Issue.record("Missing bridge error")
            return
        }
        #expect(await adapter.handle(turn(1)) == .acknowledged)
        _ = await adapter.handle(.handle(.cancelled(timestamp: 3)))
        guard case .failure = await adapter.handle(turn(1)) else {
            Issue.record("A cancelled session accepted another edit")
            return
        }
    }

    @Test func toolStepsShowMeasuredSizesOnly() async {
        let adapter = KritaAdapterHandler { _ in .init(ok: true, pid: 42, value: 23.5, unit: "px") }
        _ = await adapter.handle(session("tool.primary"))
        guard case let .handled(result) = await adapter.handle(turn(2)) else {
            Issue.record("Missing native tool readout")
            return
        }
        #expect(result.displayValue == "\(23.5.formatted()) px")
        #expect(result.haptic == .detent)
    }

    @Test func alphaChannelOptInAndSwitchesNeverWriteColor() async {
        for alpha in [false, true] {
            let canvas = Canvas()
            let adapter = KritaAdapterHandler { try await canvas.send($0) }
            _ = await adapter.handle(session("foreground.color", alpha: alpha))
            for _ in 0 ..< 3 { _ = await adapter.handle(.handle(.click(timestamp: 1))) }
            #expect(await canvas.writes == 0)
            guard case let .handled(result) = await adapter.handle(turn(-180)),
                  case let .color(value, _, channel) = result.feedback else {
                Issue.record("Missing color feedback")
                return
            }
            #expect(channel == (alpha ? .alpha : .hue))
            #expect(value.alpha == (alpha ? 0.5 : 1))
        }
    }

    @Test func nativeStepsAndBrushPixelsRemainDistinct() async {
        let canvas = Canvas()
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        _ = await adapter.handle(session("tool.primary"))
        let result = await adapter.handle(turn(-35))
        #expect(result == .handled(.init(haptic: .detent, feedback: .symbol)))
        #expect(await canvas.steps == [-32, -3])
        _ = await adapter.handle(session("brush.size"))
        _ = await adapter.handle(turn(7))
        let readout = await adapter.handle(turn(-5, fine: true))
        let expected: Double = 10 * pow(1.01, 7.0) * pow(1.001, -5.0)
        #expect(await abs(canvas.size - expected) < 0.000_001)
        guard case let .handled(output) = readout else { Issue.record("No brush readback"); return }
        #expect(output.displayValue?.contains(expected.formatted(.number.precision(.fractionLength(0 ... 2)))) == true)
        #expect(output.displayValue?.contains("px") == true)
    }

    @Test func brushParametersCycleWithoutChangingTheNewSelection() async {
        let canvas = Canvas()
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        _ = await adapter.handle(session("brush.parameters"))

        guard case let .handled(size) = await adapter.handle(turn(5)) else {
            Issue.record("Missing brush size readout")
            return
        }
        let expectedSize: Double = 10 * pow(1.01, 5.0)
        #expect(size.displaySubtitle == String(localized: "Brush Size", bundle: .module))
        #expect(size.displayValue?.contains(expectedSize.formatted(.number.precision(.fractionLength(0 ... 2)))) == true)
        #expect(size.feedback == nil)

        guard case let .handled(opacity) = await adapter.handle(.handle(.click(timestamp: 0))),
              case let .gauge(opacityProgress, opacityValue) = opacity.feedback else {
            Issue.record("Missing brush opacity gauge")
            return
        }
        #expect(opacityProgress == 0.75)
        #expect(opacityValue == 0.75.formatted(.percent.precision(.fractionLength(0 ... 1))))
        #expect(opacity.displaySubtitle == String(localized: "Opacity", bundle: .module))
        #expect(opacity.haptic == .detent)

        guard case let .handled(fineOpacity) = await adapter.handle(turn(-5, fine: true)),
              case let .gauge(fineProgress, _) = fineOpacity.feedback else {
            Issue.record("Missing fine brush opacity gauge")
            return
        }
        #expect(abs(fineProgress - 0.745) < 0.000_001)
        #expect(fineOpacity.haptic == .none)

        guard case let .handled(flow) = await adapter.handle(.handle(.click(timestamp: 0))),
              case let .gauge(flowProgress, _) = flow.feedback else {
            Issue.record("Missing brush flow gauge")
            return
        }
        #expect(flowProgress == 0.5)
        #expect(flow.displaySubtitle == String(localized: "Flow", bundle: .module))
        #expect(flow.haptic == .detent)

        guard case let .handled(cycledSize) = await adapter.handle(.handle(.click(timestamp: 0))) else {
            Issue.record("Missing cycled brush size readout")
            return
        }
        #expect(cycledSize.displayValue?.contains(expectedSize.formatted(.number.precision(.fractionLength(0 ... 2)))) == true)
        #expect(cycledSize.haptic == .detent)
        #expect(await canvas.parameters == [.size, .opacity, .opacity, .flow, .size])
        #expect(await canvas.parameterDeltas == [5, 0, -5, 0, 0])
        #expect(await canvas.parameterFine == [false, false, true, false, false])
        let finalOpacity = await canvas.opacity
        #expect(abs(finalOpacity - 0.745) < 0.000_001)
        #expect(await canvas.flow == 0.5)
    }

    @Test func canvasRotationHapticsMarkZeroButNotTheWrapBoundary() async {
        let canvas = Canvas()
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        _ = await adapter.handle(session("canvas.rotation"))

        guard case let .handled(first) = await adapter.handle(turn(170)),
              case let .bipolar(firstProgress, _) = first.feedback else {
            Issue.record("Missing canvas rotation feedback")
            return
        }
        #expect(abs(firstProgress - 170.0 / 180) < 0.000_001)
        #expect(first.displaySubtitle == String(localized: "Rotation", bundle: .module))
        #expect(first.haptic == .none)

        guard case let .handled(wrapped) = await adapter.handle(turn(20)),
              case let .bipolar(wrappedProgress, _) = wrapped.feedback else {
            Issue.record("Missing wrapped canvas rotation feedback")
            return
        }
        #expect(abs(wrappedProgress + 170.0 / 180) < 0.000_001)
        #expect(wrapped.haptic == .none)

        guard case let .handled(crossed) = await adapter.handle(turn(175)) else {
            Issue.record("Missing zero-crossing canvas feedback")
            return
        }
        #expect(crossed.haptic == .detent)

        guard case let .handled(returned) = await adapter.handle(turn(-5)),
              case let .bipolar(returnedProgress, returnedValue) = returned.feedback else {
            Issue.record("Missing centered canvas feedback")
            return
        }
        #expect(returnedProgress == 0)
        #expect(returnedValue == String(localized: "\(0.0.formatted(.number.precision(.fractionLength(0 ... 1))))°", bundle: .module))
        #expect(returned.haptic == .detent)

        guard case let .handled(fine) = await adapter.handle(turn(1, fine: true)),
              case let .bipolar(fineProgress, _) = fine.feedback else {
            Issue.record("Missing fine canvas rotation feedback")
            return
        }
        #expect(abs(fineProgress - 0.1 / 180) < 0.000_001)
        #expect(fine.haptic == .none)

        guard case let .handled(reset) = await adapter.handle(.handle(.click(timestamp: 0))) else {
            Issue.record("Missing reset canvas feedback")
            return
        }
        #expect(reset.haptic == .detent)
        #expect(await canvas.rotation == 0)
        #expect(await canvas.rotationDeltas == [170, 20, 175, -5, 1, 0])
        #expect(await canvas.rotationFine == [false, false, false, false, true, false])
    }

    @Test func resetCanvasRotationCommandKeepsTheActiveToolSession() async {
        let canvas = Canvas()
        let adapter = KritaAdapterHandler { try await canvas.send($0) }
        #expect(await adapter.handle(session("canvas.rotation")) == .acknowledged)
        _ = await adapter.handle(turn(45))

        guard case let .handled(reset) = await adapter.handle(
            .executeCommand(target("canvas.rotation.reset"))
        ) else {
            Issue.record("Missing reset canvas command feedback")
            return
        }
        #expect(reset.haptic == .detent)
        #expect(await canvas.rotation == 0)

        guard case .handled = await adapter.handle(turn(5)) else {
            Issue.record("Reset command replaced the active canvas tool session")
            return
        }
        #expect(await canvas.rotation == 5)
        #expect(await canvas.rotationDeltas == [45, 0, 5])

        let command = KritaAdapterHandler.metadata.actions.first { $0.id == "canvas.rotation.reset" }
        #expect(command?.commandDismissal == .dismiss)
        #expect(command?.inputDescriptions.isEmpty == true)
    }

    @Test func remoteFailurePreservesUnknownDetail() {
        let detail = "host detail: profile conversion refused"
        #expect(KritaBridge.Failure.remote(detail).errorDescription == detail)
    }

    @Test func serviceRejectsIncompatibleHostAndWrongTarget() async throws {
        let handler = KritaAdapterHandler()
        let service = DialAdapterService(handler: handler)
        let codec = DialAdapterCodec()
        for request in [DialAdapterRequest.metadata(protocolVersion: -1), session("tool.primary", bundle: "com.apple.finder"), session("unknown")] {
            let data = try codec.encode(request)
            let response = await withCheckedContinuation { reply in service.send(data) { reply.resume(returning: $0) } }
            guard case .failure = try codec.decodeResponse(response) else { Issue.record("Accepted invalid request"); return }
        }
    }
}
