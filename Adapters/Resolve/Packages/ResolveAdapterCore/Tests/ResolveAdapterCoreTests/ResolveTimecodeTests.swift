@testable import ResolveAdapterCore
import Testing

struct ResolveTimecodeTests {
    @Test func nonDropTimecodeRoundTrips() throws {
        let original = try #require(ResolveTimecode("01:02:03:12"))
        let frames = original.frameNumber(frameRate: 24)
        let restored = ResolveTimecode(frameNumber: frames, frameRate: 24, dropFrame: false)

        #expect(restored == original)
        #expect(restored.stringValue == "01:02:03:12")
    }

    @Test func dropFrameMinuteSkipsTwoFrameNumbers() throws {
        let firstMinute = try #require(ResolveTimecode("00:01:00;02"))
        #expect(firstMinute.frameNumber(frameRate: 29.97) == 1800)

        let restored = ResolveTimecode(frameNumber: 1800, frameRate: 29.97, dropFrame: true)
        #expect(restored.stringValue == "00:01:00;02")
    }

    @Test func tenMinuteBoundaryDoesNotDrop() throws {
        let boundary = try #require(ResolveTimecode("00:10:00;00"))
        #expect(boundary.frameNumber(frameRate: 29.97) == 17982)

        let restored = ResolveTimecode(frameNumber: 17982, frameRate: 29.97, dropFrame: true)
        #expect(restored.stringValue == "00:10:00;00")
    }

    @Test func timelineRangeUsesStartTimecodeAndDuration() throws {
        let state = ResolveTimelineState(
            resolveVersion: "21.0.3",
            page: "edit",
            timecode: "01:00:00:00",
            startTimecode: "01:00:00:00",
            frameRate: 24,
            startFrame: 0,
            endFrame: 239
        )

        let range = try #require(state.frameRange)
        #expect(range.count == 240)
    }
}
