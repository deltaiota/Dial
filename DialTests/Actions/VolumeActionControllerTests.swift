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
        func setMuted(_ value: Bool) { muted = value }
        func setVolume(_ value: Float) -> Bool {
            guard writable else { return false }
            volume = rounded ? (value * 10).rounded() / 10 : value
            return true
        }
    }

    @Test func gaugeFollowsHardwareAndPreservesMutedLevel() throws {
        let output = Output()
        let audible = try #require(ActionGauge.volume(output))
        output.muted = true
        let muted = try #require(ActionGauge.volume(output))
        #expect(!audible.muted && muted.muted)
        #expect(VolumeGlyph(level: audible.value, muted: audible.muted).strength > 0)
        #expect(VolumeGlyph(level: muted.value, muted: muted.muted).strength == 0)
        #expect(muted.value == 0.5)
        output.volume = nil
        #expect(ActionGauge.volume(output) == nil)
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
        var controller = VolumeActionController()
        func turn(_ degrees: Int) -> Bool {
            controller.perform(.rotation(delta: degrees, velocity: 0), on: output)
        }
        let clickPulse = controller.perform(.click, on: output)
        #expect(!clickPulse)
        #expect(output.muted == true)
        #expect(!turn(90))
        #expect(output.volume == 0.75 && output.muted == false)
        let finePulse = controller.perform(.pressRotation(delta: -360, velocity: 0), on: output)
        #expect(!finePulse)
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
        var controller = VolumeActionController()
        func turn(_ degrees: Int) {
            _ = controller.perform(.rotation(delta: degrees, velocity: 0), on: output)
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
        let failedPulse = controller.perform(.rotation(delta: 360, velocity: 0), on: output)
        #expect(!failedPulse)
        #expect(output.volume == 0.4)
    }
}
