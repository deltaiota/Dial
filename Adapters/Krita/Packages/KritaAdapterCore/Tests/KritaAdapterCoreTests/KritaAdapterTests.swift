import DialAdapterKit
import Foundation
@testable import KritaAdapterCore
import Testing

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
        case .adjustTool:
            try size += Double(#require(request.delta)) * (request.fine == true ? 0.1 : 1)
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
                size += Double(delta) * scale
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
    private func session(_ id: String, bundle: String = "org.krita", alpha: Bool = false) -> DialAdapterRequest {
        .beginSession(.init(targetBundleIdentifier: bundle, targetProcessIdentifier: 42, targetApplicationVersion: "5.3.5", actionID: id, configuration: ["alpha": .bool(alpha)]))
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
        #expect(await canvas.size == 16.5)
        guard case let .handled(output) = readout else { Issue.record("No brush readback"); return }
        #expect(output.displayValue?.contains(16.5.formatted()) == true)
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
        #expect(size.displaySubtitle == String(localized: "Brush Size", bundle: .module))
        #expect(size.displayValue?.contains(15.formatted()) == true)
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
        #expect(cycledSize.displayValue?.contains(15.formatted()) == true)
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
