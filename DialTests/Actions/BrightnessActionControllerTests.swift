import CoreGraphics
@testable import Dial
import Testing

@MainActor
struct BrightnessActionControllerTests {
    private final class Output: BrightnessOutput {
        var id: CGDirectDisplayID = 1
        var brightness: Float? = 0.5
        var writable = true
        var rounded = false
        var loseReadbackAfterWrite = false
        private(set) var writes: [Float] = []

        func setBrightness(_ value: Float) -> Bool {
            guard writable else { return false }
            writes.append(value)
            brightness = rounded ? (value * 10).rounded() / 10 : value
            if loseReadbackAfterWrite { brightness = nil }
            return true
        }
    }

    @Test func prefersNativeMainThenBuiltInAndNeverAnUnrelatedDisplay() {
        func select(_ supported: Set<CGDirectDisplayID>, builtIn: CGDirectDisplayID? = 2) -> CGDirectDisplayID? {
            SystemBrightnessOutput.preferred(main: 1, builtIn: { builtIn }, readable: supported.contains)?.id
        }
        #expect(select([1, 2]) == 1)
        #expect(select([2, 3]) == 2)
        #expect(select([3]) == nil)
        #expect(select([2], builtIn: nil) == nil)
    }

    @Test func rapidReversalClampsBeforeReversingAndWritesOnlyOnce() {
        let output = Output()
        var controller = BrightnessActionController()
        let result = controller.perform([
            .rotation(delta: 270, velocity: 360), .rotation(delta: -36, velocity: -200),
            .pressRotation(delta: -90, velocity: -180)
        ], on: output)
        #expect(result == .measured(0.85))
        #expect(output.writes == [0.85])
    }

    @Test func brightnessReusesTheDisplayUntilTheTurnEnds() async {
        let queue = LevelAdjustmentQueue<BrightnessFeedback> { _, first in
            .measured(first ? 0.25 : 0.75, reachedLimit: false)
        }
        var values: [Float] = []
        queue.onFeedback = { feedback, _ in
            if case let .measured(value, _) = feedback { values.append(value) }
        }
        for index in 0 ... 2 {
            if index == 2 { queue.finishTurn() }
            queue.perform(.rotation(delta: 9, velocity: 0), hapticsEnabled: false)
            await queue.drain()
        }
        #expect(values == [0.25, 0.75, 0.25])
    }

    @Test func smallTurnsReachTheDisplayBeforeADetent() throws {
        let action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.brightnessID })
        var input = ActionInputTransformer(stepsPerRotation: 8)
        for turn in [DialGesture.rotation(delta: 3, velocity: 0), .pressRotation(delta: 3, velocity: 0)] {
            #expect(input.transform(turn, for: action, actionsDirectionReversed: false) == turn)
        }
    }

    @Test func fallbackAccumulatesDetentsWithoutBurstingOrCarryingAcrossPresses() {
        var keys = BrightnessKeyStepper()
        let turns: [DialGesture] = [
            .rotation(delta: 44, velocity: 0), .rotation(delta: 1, velocity: 0),
            .rotation(delta: -180, velocity: 0), .rotation(delta: -1, velocity: 0),
            .pressRotation(delta: -224, velocity: 0), .pressRotation(delta: -1, velocity: 0)
        ]
        let emitted = turns.map { keys.takeStep($0, stepsPerRotation: 8) }
        #expect(emitted == [false, true, true, false, false, true])
    }

    @Test func regularAndFineTurnsUseVolumeScaling() {
        let output = Output()
        var controller = BrightnessActionController()

        #expect(controller.perform([.rotation(delta: 90, velocity: 0)], on: output) == .measured(0.75))
        #expect(controller.perform([.pressRotation(delta: -360, velocity: 0)], on: output) == .measured(0.55))
        #expect(output.writes.count == 2)
    }

    @Test func clampsAtEdgesWithoutRedundantWrites() {
        let output = Output()
        var controller = BrightnessActionController()

        #expect(controller.perform([.rotation(delta: 360, velocity: 0)], on: output) == .measured(1))
        #expect(controller.reachedLimit)
        #expect(controller.perform([.rotation(delta: 1, velocity: 0)], on: output) == .measured(1))
        #expect(!controller.reachedLimit)
        #expect(output.writes.count == 1)
        #expect(controller.perform([.rotation(delta: -720, velocity: 0)], on: output) == .measured(0))
        #expect(controller.reachedLimit)
        #expect(controller.perform([.rotation(delta: -1, velocity: 0)], on: output) == .measured(0))
        #expect(!controller.reachedLimit)
        #expect(output.writes.count == 2)
    }

    @Test func preservesSubstepsAndResetsForDisplayOrExternalChange() {
        let output = Output()
        output.rounded = true
        var controller = BrightnessActionController()

        for _ in 0 ..< 36 {
            _ = controller.perform([.rotation(delta: 1, velocity: 0)], on: output)
        }
        #expect(output.brightness == 0.6)

        _ = controller.perform([.rotation(delta: 12, velocity: 0)], on: output)
        output.id = 2
        _ = controller.perform([.rotation(delta: 12, velocity: 0)], on: output)
        #expect(output.brightness == 0.6)

        output.brightness = 0.3
        #expect(controller.perform([.rotation(delta: 36, velocity: 0)], on: output) == .measured(0.4))
    }

    @Test func reportsOnlyHardwareReadback() {
        let output = Output()
        var controller = BrightnessActionController()

        output.rounded = true
        #expect(controller.perform([.rotation(delta: 36, velocity: 0)], on: output) == .measured(0.6))

        output.loseReadbackAfterWrite = true
        #expect(controller.perform([.rotation(delta: 36, velocity: 0)], on: output) == .unmeasured)
    }

    @Test func unsupportedAndFailedWritesRequestFallback() {
        let output = Output()
        var controller = BrightnessActionController()

        output.brightness = nil
        #expect(controller.perform([.rotation(delta: 10, velocity: 0)], on: output) == .unsupported)

        output.brightness = .nan
        #expect(controller.perform([.rotation(delta: 10, velocity: 0)], on: output) == .unsupported)

        output.brightness = 0.5
        output.writable = false
        #expect(controller.perform([.rotation(delta: 10, velocity: 0)], on: output) == .unsupported)
        #expect(output.writes.isEmpty)
    }
}
