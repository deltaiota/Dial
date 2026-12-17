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
        #expect(muted.symbol != audible.symbol)
        #expect(muted.value == 0.5)
        output.volume = nil
        #expect(ActionGauge.volume(output) == nil)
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
