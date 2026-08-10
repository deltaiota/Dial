import Defaults
@testable import Dial
import Foundation
import Testing

struct DialActionTests {
    @Test func defaultActionIDsAreStableAndUnique() {
        let actions = SystemActionCatalog.defaults

        #expect(Set(actions.map(\.id)).count == actions.count)
        #expect(actions.first?.id == SystemActionCatalog.scrollID)
    }

    @Test func availableActionsExcludeExistingActions() {
        let existingIDs = Set([SystemActionCatalog.scrollID, SystemActionCatalog.mediaID])
        let available = AvailableActionPickerModel.availableActions(
            catalog: SystemActionCatalog.defaults,
            existingIDs: existingIDs
        )

        #expect(!available.contains(where: { existingIDs.contains($0.id) }))
        #expect(available.map(\.id) == [
            SystemActionCatalog.volumeID,
            SystemActionCatalog.brightnessID,
            SystemActionCatalog.missionControlID
        ])
    }

    @Test func availableActionSearchSupportsSubsequenceMatches() {
        let matches = AvailableActionPickerModel.filteredActions(
            SystemActionCatalog.defaults,
            query: "brt"
        )

        #expect(matches.map(\.id) == [SystemActionCatalog.brightnessID])
    }

    @Test func keyboardActionRoundTripsThroughCodable() throws {
        let action = DialAction(
            name: "Timeline",
            symbolName: "film.stack",
            kind: .keyboard(
                .init(
                    clockwise: .init(keyCode: 0x7C, modifiers: [.shift]),
                    counterclockwise: .init(keyCode: 0x7B)
                )
            )
        )

        let decoded = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(action))

        #expect(decoded == action)
    }

    @Test func continuousScrollingUsesContinuousFeedback() {
        let action = DialAction(
            name: "Continuous Scroll",
            symbolName: "arrow.up.and.down",
            kind: .scroll(.init(mode: .continuous))
        )

        #expect(action.rotationFeedback == .continuous)
    }

    @Test func steppedScrollingUsesDetentFeedback() {
        let action = DialAction(
            name: "Step Scroll",
            symbolName: "arrow.up.and.down",
            kind: .scroll(.init(mode: .stepped))
        )

        #expect(action.rotationFeedback == .stepped)
    }

    @Test func disabledActionHapticsProduceNoFeedback() {
        let action = DialAction(
            name: "Volume",
            symbolName: "speaker.wave.2",
            kind: .volume,
            hapticsEnabled: false
        )

        #expect(action.rotationFeedback == .none)
    }

    @Test func legacyScrollConfigurationDefaultsToContinuous() throws {
        let data = try #require("""
        {"axis":"vertical","pointsPerStep":24}
        """.data(using: .utf8))

        let configuration = try JSONDecoder().decode(
            DialAction.ScrollConfiguration.self,
            from: data
        )

        #expect(configuration.mode == .continuous)
        #expect(configuration.pointsPerStep == 24)
    }
}
