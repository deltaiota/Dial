import CoreGraphics
@testable import Dial
import Testing

@MainActor
struct BrightnessActionControllerTests {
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
}
