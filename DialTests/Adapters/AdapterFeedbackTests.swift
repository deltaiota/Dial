@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

@MainActor
struct AdapterFeedbackTests {
    @Test func symbolFeedbackCanDistinguishTheTwoDirectionsOfOneAction() throws {
        let action = try #require(SystemActionCatalog.defaults.first)
        for choice in [DialAdapterChoice(name: "Redo", symbol: .arrowUturnForward), .init(name: "Undo", symbol: .arrowUturnBackward)] {
            let output = DialAdapterOutput(feedback: .symbol, symbolOverride: choice)
            guard case let .symbol(symbol, name) = ActionHUD.adapter(output, action: action) else {
                Issue.record("Missing direction feedback")
                return
            }
            #expect(symbol == choice.symbol && name == choice.name)
        }
        guard case let .symbol(symbol, name) = ActionHUD.adapter(.init(feedback: .symbol), action: action) else {
            Issue.record("Missing default symbol")
            return
        }
        #expect(symbol == action.symbol && name == action.name)
    }

    @Test func timelinePreservesFrameTextAndChecksEveryPosition() throws {
        let action = try #require(SystemActionCatalog.defaults.first)
        let codec = DialAdapterCodec()
        for position in [0.0, 0.5, 1] {
            let output = DialAdapterOutput(displaySubtitle: "Intro", feedback: .timeline(progress: position, timecode: "01:01:00;02", markers: [0, 0.25, 1]))
            let data = try codec.encode(DialAdapterResponse.handled(output))
            guard case let .handled(reply) = try codec.decodeResponse(data),
                  case let .timeline(actual, label, markers, subtitle, _) = ActionHUD.adapter(reply, action: action) else {
                Issue.record("Lost timeline feedback")
                return
            }
            #expect(actual == position && label == "01:01:00;02")
            #expect(markers == [0, 0.25, 1] && subtitle == "Intro")
        }
        for invalid in [-0.01, 1.01, .infinity, .nan] {
            #expect(ActionHUD.adapter(.init(feedback: .timeline(progress: invalid, timecode: "0:00")), action: action) == nil)
            #expect(ActionHUD.adapter(.init(feedback: .timeline(progress: 0, timecode: "0:00", markers: [0, invalid])), action: action) == nil)
        }
        #expect(ActionHUD.adapter(.init(feedback: .timeline(progress: 0, timecode: "")), action: action) == nil)
        #expect(ActionHUD.adapter(.init(feedback: .timeline(progress: 1, timecode: "End", markers: Array(repeating: 1, count: 97))), action: action) == nil)
    }

    @Test func signedGaugeKeepsNeutralDistinctFromAnEmptyGauge() throws {
        let action = try #require(SystemActionCatalog.defaults.first)
        let codec = DialAdapterCodec()
        for progress in [-1.0, -0.5, 0, 0.5, 1] {
            let output = DialAdapterOutput(displaySubtitle: "Pan", feedback: .bipolar(progress: progress, value: progress.formatted()))
            guard case let .handled(decoded) = try codec.decodeResponse(codec.encode(DialAdapterResponse.handled(output))),
                  case let .gauge(gauge) = ActionHUD.adapter(decoded, action: action) else {
                Issue.record("Missing signed gauge")
                return
            }
            #expect(gauge.style == .bipolar && gauge.value == Float(progress))
            #expect(gauge.label == "Pan")
        }
        for invalid in [-1.1, 1.1, .nan, .infinity] {
            #expect(ActionHUD.adapter(.init(feedback: .bipolar(progress: invalid, value: "Pan")), action: action) == nil)
        }
        #expect(ActionHUD.adapter(.init(feedback: .gauge(progress: -0.5, value: "Pan")), action: action) == nil)
        guard case let .gauge(opacity) = ActionHUD.adapter(.init(displaySubtitle: "Opacity", feedback: .gauge(progress: 0, value: "0%")), action: action) else {
            Issue.record("Missing opacity")
            return
        }
        #expect(opacity.style == .progress && opacity.label == "Opacity")
    }

    @Test func newIndicatorsPreserveTheReportedPositionAcrossXPC() throws {
        let action = try #require(SystemActionCatalog.defaults.first)
        let codec = DialAdapterCodec()
        func decode(_ feedback: DialAdapterFeedback) throws -> ActionHUD? {
            let packet = try codec.encode(DialAdapterResponse.handled(.init(displaySubtitle: "Angle", feedback: feedback)))
            guard case let .handled(output) = try codec.decodeResponse(packet) else { return nil }
            return ActionHUD.adapter(output, action: action)
        }

        for level in [0.0, 0.25, 1] {
            let text = level.formatted(.percent)
            guard case let .gauge(position) = try decode(.position(progress: level, value: text)),
                  case let .gauge(remaining) = try decode(.remaining(progress: level, value: text)) else {
                Issue.record("Expected both bounded indicators")
                return
            }
            #expect(position.style == .position && remaining.style == .remaining)
            for gauge in [position, remaining] {
                #expect(gauge.value == Float(level) && gauge.readout == text && gauge.label == "Angle")
            }
        }
        for angle in [-721.5, 0, 360, 1090] {
            guard case let .rotation(symbol, actual, name) = try decode(.rotation(degrees: angle)) else {
                Issue.record("Lost unbounded rotation")
                return
            }
            #expect(symbol == action.symbol && actual == angle && name == action.name)
        }
        for index in [Int.min, -1, 0, 2, 3, Int.max] {
            guard case let .steps(_, bounded) = try decode(.boundedSteps(position: index, count: 3)),
                  case let .steps(_, cyclic) = try decode(.steps(position: index, count: 3)) else {
                Issue.record("Missing discrete indicator")
                return
            }
            #expect(!bounded.wraps && bounded.position == min(2, max(0, index)))
            #expect(cyclic.wraps && cyclic.position == (index % 3 + 3) % 3)
        }
    }

    @Test func widthSamplesSurviveTransportWithoutReplacingDisplayedText() throws {
        let action = try #require(SystemActionCatalog.defaults.first)
        let codec = DialAdapterCodec()
        let samples = DialAdapterOutput.ReadoutSamples(values: ["−100.0°", "Center"], subtitles: ["Canvas Rotation"])
        for feedback: DialAdapterFeedback? in [nil, .bipolar(progress: 0, value: "0°"), .timeline(progress: 0, timecode: "0:00")] {
            let output = DialAdapterOutput(displayValue: "0", displaySubtitle: "Angle", readoutSamples: samples, feedback: feedback)
            guard case let .handled(decoded) = try codec.decodeResponse(codec.encode(DialAdapterResponse.handled(output))) else {
                Issue.record("Missing adapter response")
                return
            }
            switch ActionHUD.adapter(decoded, action: action) {
            case let .gauge(gauge):
                #expect(gauge.readout == "0°" && gauge.label == "Angle" && gauge.readoutSamples == samples)
            case let .timeline(_, value, _, label, references):
                #expect(value == "0:00" && label == "Angle" && references == samples)
            case let .readout(value, label, references):
                #expect(value == "0" && label == "Angle" && references == samples)
            default: Issue.record("Missing HUD readout")
            }
        }
    }

    @Test func selectorValidatesWireDataBeforeDrawingTheRing() throws {
        let codec = DialAdapterCodec()
        let action = try #require(SystemActionCatalog.defaults.first)
        let brush = DialAdapterChoice(name: "Brush", symbol: .paintbrushFill)
        for count in [1, 2, 3, 8, 9, 12, 16, 24] {
            let choices = Array(repeating: brush, count: count)
            let result = DialAdapterResponse.handled(.init(feedback: .selector(items: choices, selectedIndex: count - 1)))
            guard case let .handled(output) = try codec.decodeResponse(codec.encode(result)),
                  let hud = ActionHUD.adapter(output, action: action), case let .selector(items, index) = hud else {
                Issue.record("Missing selector")
                return
            }
            #expect(hud.usesOuterPlate && index == count - 1 && items == choices)
        }
        for (count, index) in [(0, 0), (1, -1), (2, 2), (25, 0)] {
            let output = DialAdapterOutput(feedback: .selector(items: Array(repeating: brush, count: count), selectedIndex: index))
            #expect(ActionHUD.adapter(output, action: action) == nil)
        }
    }

    @Test func colorAndBrushFeedbackSurviveTheWire() throws {
        let codec = DialAdapterCodec()
        let action = try #require(SystemActionCatalog.defaults.first)
        let current = HUDColor(space: .lab, components: .init(50, 11, -8), alpha: 0.6)
        let original = HUDColor(space: .lab, components: .init(50, 11, -8))
        let encoded = try codec.encode(DialAdapterResponse.handled(.init(feedback: .color(current: current, original: original, channel: .alpha))))
        guard case let .handled(output) = try codec.decodeResponse(encoded),
              case let .color(selection) = ActionHUD.adapter(output, action: action) else {
            Issue.record("Expected the adapter color comparison")
            return
        }
        #expect(selection.original == original)
        #expect(selection.current == current)
        #expect(selection.channel == .alpha)
        guard case let .readout(value, _, _) = ActionHUD.adapter(.init(displayValue: "12.5 px"), action: action) else {
            Issue.record("Expected legacy displayValue")
            return
        }
        #expect(value == "12.5 px")
    }

    @Test func invalidFeedbackCannotCrashOrOverflowTheStage() throws {
        let action = try #require(SystemActionCatalog.defaults.first)
        let invalid: [DialAdapterFeedback] = [
            .color(current: .init(turns: 0), original: nil, channel: .red), .gauge(progress: .nan, value: "0"),
            .steps(position: 0, count: 0), .steps(position: 0, count: Int.max),
            .boundedSteps(position: 0, count: -1), .boundedSteps(position: 0, count: 37),
            .rotation(degrees: .nan), .rotation(degrees: .infinity),
            .position(progress: -0.01, value: "0"), .remaining(progress: 1.01, value: "1"),
            .position(progress: 1, value: ""), .remaining(progress: 0, value: "")
        ]
        for feedback in invalid { #expect(ActionHUD.adapter(.init(feedback: feedback), action: action) == nil) }
        let codec = DialAdapterCodec()
        let corrupt = HUDColor(space: .rgb, components: .init(.nan, 0, 0))
        let data = try codec.encode(DialAdapterResponse.handled(.init(feedback: .color(current: corrupt, original: nil, channel: .red))))
        #expect(throws: DecodingError.self) { try codec.decodeResponse(data) }
    }

    @Test func coalescingDoesNotCrossReversalsPressesOrClicks() {
        let event = DialAdapterEvent.rotation(delta: 3, velocity: 12, isPressed: false, timestamp: 10)
        #expect(event.mergingRotation(.rotation(delta: 7, velocity: 22, isPressed: false, timestamp: 14)) == .rotation(delta: 10, velocity: 22, isPressed: false, timestamp: 14))
        #expect(event.mergingRotation(.rotation(delta: -7, velocity: -22, isPressed: false, timestamp: 15)) == nil)
        #expect(event.mergingRotation(.rotation(delta: 7, velocity: 22, isPressed: true, timestamp: 16)) == nil)
        #expect(event.mergingRotation(.click(timestamp: 17)) == nil)
    }
}
