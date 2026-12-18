import DialAdapterKit
import Foundation
@testable import KritaAdapterCore
import Testing

private actor Canvas {
    var color = [1.0, 0, 0, 1]
    var size = 10.0
    var steps: [Int] = []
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
            actionID: "foreground.color", configuration: ["space": .string(HubColor.Space.lab.rawValue), "alpha": .bool(true)]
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
