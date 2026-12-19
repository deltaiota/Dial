@testable import Dial
import Testing

@MainActor
struct VolumeActionControllerTests {
    private final class Output: VolumeOutput {
        var id: UInt32 = 1
        var volume: Float? = 0.5
        var muted: Bool? = false
        var writable = true
        var rounded = false
        var writes: [Float] = []
        func setMuted(_ value: Bool) { muted = value }
        func setVolume(_ value: Float) -> Bool {
            guard writable else { return false }
            writes.append(value)
            volume = rounded ? (value * 10).rounded() / 10 : value
            return true
        }
    }

    @Test func gaugeFollowsHardwareAndPreservesMutedLevel() throws {
        let output = Output()
        var mixer = VolumeMixer()
        let unmutedResult = mixer.apply([.click, .click], on: output)
        let audible = try #require(unmutedResult)
        let mutedResult = mixer.apply([.click], on: output)
        let muted = try #require(mutedResult)
        #expect(!audible.muted && muted.muted)
        #expect(VolumeGlyph(level: audible.level, muted: audible.muted).strength > 0)
        #expect(VolumeGlyph(level: muted.level, muted: muted.muted).strength == 0)
        #expect(muted.level == 0.5)
        output.volume = nil
        let unavailable = mixer.apply([.rotation(delta: 12, velocity: 0)], on: output)
        #expect(unavailable == nil)
        #expect(output.muted == true)
    }

    @Test func speakerWavesGrowInOrderAndResetOnMute() {
        let zero = VolumeGlyph(level: 0, muted: false)
        #expect(zero.slash == 1 && zero.strength == 0)
        for level: Float in [0.001, 0.33, 0.34, 0.5, 0.66, 0.67, 1] {
            let glyph = VolumeGlyph(level: level, muted: false)
            #expect(glyph.slash == 0)
            #expect(glyph.wave(0) > 0 && glyph.wave(0) >= glyph.wave(1) && glyph.wave(1) >= glyph.wave(2))
            let muted = VolumeGlyph(level: level, muted: true)
            #expect(muted.slash == 1 && muted.wave(0) == 0)
        }
        let half = VolumeGlyph(level: 0.5, muted: false)
        #expect(half.wave(0) == 1 && half.wave(1) > 0 && half.wave(1) < 1 && half.wave(2) == 0)
        #expect(VolumeGlyph(level: 1, muted: false).wave(2) == 1)
    }

    @Test func turnsAndBoundaries() {
        let output = Output()
        var mixer = VolumeMixer()
        func turn(_ degrees: Int) -> Bool {
            mixer.apply([.rotation(delta: degrees, velocity: 0)], on: output)?.reachedLimit == true
        }
        let click = mixer.apply([.click], on: output)
        #expect(click?.reachedLimit == false)
        #expect(output.muted == true)
        #expect(!turn(90))
        #expect(output.volume == 0.75 && output.muted == false)
        let fine = mixer.apply([.pressRotation(delta: -360, velocity: 0)], on: output)
        #expect(fine?.reachedLimit == false)
        #expect(output.volume == 0.55)
        #expect(turn(360))
        #expect(!turn(1))
        #expect(turn(-360))
        #expect(!turn(-1))
        #expect(output.volume == 0)
    }

    @Test func roundedOutputAndExternalChanges() {
        let output = Output()
        output.rounded = true
        var mixer = VolumeMixer()
        func turn(_ degrees: Int) {
            _ = mixer.apply([.rotation(delta: degrees, velocity: 0)], on: output)
        }
        for _ in 0 ..< 36 { turn(1) }
        #expect(output.volume == 0.6)
        turn(12)
        output.id = 2
        turn(12)
        #expect(output.volume == 0.6)
        output.volume = 0.3
        turn(36)
        #expect(output.volume == 0.4)
        output.writable = false
        let failed = mixer.apply([.rotation(delta: 360, velocity: 0)], on: output)
        #expect(failed == nil)
        #expect(output.volume == 0.4)
    }

    @Test func burstClampsBeforeReversalAndWritesOnlyFinalLevel() {
        let output = Output()
        var mixer = VolumeMixer()
        let result = mixer.apply([
            .rotation(delta: 270, velocity: 0), .rotation(delta: -36, velocity: 0),
            .click, .pressRotation(delta: 90, velocity: 0)
        ], on: output)
        #expect(output.writes == [0.95])
        #expect(result?.muted == false)
        #expect(result?.reachedLimit == true)
        let silent = mixer.apply([.rotation(delta: 36, velocity: 0), .click], on: output)
        #expect(silent?.muted == true)
        #expect(silent?.level == 1)
    }

    @Test func fastReportsDuringSlowIOAreMergedWithoutLosingTheLastTurn() async {
        let (requests, received) = AsyncStream<[DialGesture]>.makeStream()
        let (replies, send) = AsyncStream<VolumeFeedback>.makeStream()
        let controller = LevelAdjustmentQueue<VolumeFeedback> { batch, _ in
            received.yield(batch)
            var iterator = replies.makeAsyncIterator()
            return await iterator.next()
        }
        var values: [Float] = []
        controller.onFeedback = { value, _ in values.append(value.level) }
        var iterator = requests.makeAsyncIterator()
        let step = DialGesture.rotation(delta: 1, velocity: 240)
        controller.perform(step, hapticsEnabled: false)
        let first = await iterator.next()
        #expect(first == [step])
        for _ in 0 ..< 120 { controller.perform(step, hapticsEnabled: false) }
        let reverse = DialGesture.rotation(delta: -17, velocity: -180)
        controller.perform(reverse, hapticsEnabled: false)
        send.yield(.init(level: 0.3, muted: false, reachedLimit: false))
        let second = await iterator.next()
        #expect(second == Array(repeating: step, count: 120) + [reverse])
        send.yield(.init(level: 0.59, muted: false, reachedLimit: false))
        send.finish()
        await controller.drain()
        #expect(values == [0.3, 0.59])
    }

    @Test func switchingActionsRejectsLateAudioFeedback() async throws {
        let (started, markStarted) = AsyncStream<Void>.makeStream()
        let (gate, resume) = AsyncStream<Void>.makeStream()
        let controller = LevelAdjustmentQueue<VolumeFeedback> { _, _ in
            markStarted.yield()
            var iterator = gate.makeAsyncIterator()
            _ = await iterator.next()
            return .init(level: 1, muted: false, reachedLimit: true)
        }
        let executor = SystemActionExecutor(volume: controller)
        let action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.volumeID })
        var feedback = false
        executor.onHUDChange = { _ in feedback = true }
        executor.perform(.rotation(delta: 180, velocity: 0), for: action, hapticsEnabled: false)
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        Task { @MainActor in
            executor.cancelAll()
            resume.finish()
        }
        await controller.drain()
        #expect(!feedback)
    }
}
