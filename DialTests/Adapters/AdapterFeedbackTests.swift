@testable import Dial
import DialAdapterKit
import Foundation
import Testing

@MainActor
struct AdapterFeedbackTests {
    @Test func colorAndBrushFeedbackSurviveTheWire() throws {
        let codec = DialAdapterCodec()
        let action = try #require(SystemActionCatalog.defaults.first)
        let current = HubColor(space: .lab, components: .init(50, 11, -8), alpha: 0.6)
        let original = HubColor(space: .lab, components: .init(50, 11, -8))
        let encoded = try codec.encode(DialAdapterResponse.handled(.init(feedback: .color(current: current, original: original, channel: .alpha))))
        guard case let .handled(output) = try codec.decodeResponse(encoded),
              case let .color(selection) = ActionHUD.adapter(output, action: action) else {
            Issue.record("Expected the adapter color comparison")
            return
        }
        #expect(selection.original == original)
        #expect(selection.current == current)
        #expect(selection.channel == .alpha)
        guard case let .readout(value, _) = ActionHUD.adapter(.init(displayValue: "12.5 px"), action: action) else {
            Issue.record("Expected legacy displayValue")
            return
        }
        #expect(value == "12.5 px")
    }

    @Test func invalidFeedbackCannotCrashOrOverflowTheStage() throws {
        let action = try #require(SystemActionCatalog.defaults.first)
        let invalid: [DialAdapterFeedback] = [.color(current: .init(turns: 0), original: nil, channel: .red), .gauge(progress: .nan, value: "0"), .steps(position: 0, count: 0), .steps(position: 0, count: Int.max)]
        for feedback in invalid { #expect(ActionHUD.adapter(.init(feedback: feedback), action: action) == nil) }
        let codec = DialAdapterCodec()
        let corrupt = HubColor(space: .rgb, components: .init(.nan, 0, 0))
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
