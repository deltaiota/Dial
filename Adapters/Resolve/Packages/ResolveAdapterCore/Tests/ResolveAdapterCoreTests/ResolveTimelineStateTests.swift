@testable import ResolveAdapterCore
import Testing

struct ResolveTimelineStateTests {
    @Test func invalidTimelineDurationHasNoFrameRange() {
        let state = ResolveTimelineState(
            resolveVersion: "21",
            page: "edit",
            timecode: "01:00:00:00",
            startTimecode: "01:00:00:00",
            frameRate: 24,
            startFrame: 100,
            endFrame: 99
        )

        #expect(state.frameRange == nil)
    }
}
