import Defaults
@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

struct DialActionTests {
    private let inputDescriptions: [DialActionInputDescription] = [
        .init(input: .generic, title: "Input", description: "Perform the configured action.")
    ]

    @Test func defaultActionIDsAreStableAndUnique() throws {
        let actions = SystemActionCatalog.defaults

        #expect(Set(actions.map(\.id)).count == actions.count)
        #expect(actions.first?.id == SystemActionCatalog.scrollID)
        #expect(actions.allSatisfy { !$0.inputDescriptions.isEmpty })
        #expect(actions.allSatisfy { action in
            Set(action.inputDescriptions.map(\.id)).count == action.inputDescriptions.count
        })
        #expect(actions[0].inputDescriptions.map(\.input) == [
            .rotateClockwise,
            .rotateCounterclockwise,
            .pressRotateClockwise,
            .pressRotateCounterclockwise,
            .click
        ])

        let applications = try #require(
            actions.first(where: { $0.id == SystemActionCatalog.missionControlID })
        )
        #expect(applications.inputDescriptions.map(\.input) == [
            .rotateClockwise,
            .rotateCounterclockwise,
            .pressRotateClockwise,
            .pressRotateCounterclockwise,
            .click,
            .doubleClick
        ])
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

    @Test func builtinInputDescriptionsRefreshWithoutReplacingUserSettings() throws {
        var applications = try #require(
            SystemActionCatalog.defaults.first(where: { $0.id == SystemActionCatalog.missionControlID })
        )
        applications.inputDescriptions = inputDescriptions
        applications.sensitivity = 1.5
        applications.hapticsEnabled = false

        let refreshed = SystemActionCatalog.refreshingBuiltinInputDescriptions(in: [applications])
        let result = try #require(refreshed.first)

        #expect(result.inputDescriptions.count == 6)
        #expect(result.sensitivity == 1.5)
        #expect(!result.hapticsEnabled)
    }

    @Test func availableProvidersKeepBuiltinFirstAndSortAdapters() {
        let builtin = ActionProvider.builtin(actions: [SystemActionCatalog.defaults[0]])
        let beta = ActionProvider(
            id: "beta",
            name: "Beta",
            actions: [SystemActionCatalog.defaults[1]],
            isBuiltin: false
        )
        let alpha = ActionProvider(
            id: "alpha",
            name: "Alpha",
            actions: [SystemActionCatalog.defaults[2]],
            isBuiltin: false
        )

        let providers = AvailableActionPickerModel.availableProviders(
            [beta, builtin, alpha],
            existingIDs: []
        )

        #expect(providers.map(\.id) == [ActionProvider.builtinID, "alpha", "beta"])
    }

    @Test func availableProvidersHideFullyAddedCategoriesAndEmptySearchResults() {
        let builtin = ActionProvider.builtin(actions: [SystemActionCatalog.defaults[0]])
        let adapter = ActionProvider(
            id: "adapter",
            name: "Adapter",
            actions: [SystemActionCatalog.defaults[1]],
            isBuiltin: false
        )
        let available = AvailableActionPickerModel.availableProviders(
            [builtin, adapter],
            existingIDs: [SystemActionCatalog.scrollID]
        )

        #expect(available.map(\.id) == ["adapter"])
        #expect(AvailableActionPickerModel.filteredProviders(available, query: "missing").isEmpty)
    }

    @Test func scopedDirectionUsesGlobalActionsAndPerActionParity() {
        #expect(!ActionInputResolver.directionIsReversed(
            globalDirectionReversed: false,
            actionsDirectionReversed: false,
            actionDirectionReversed: false
        ))
        #expect(ActionInputResolver.directionIsReversed(
            globalDirectionReversed: true,
            actionsDirectionReversed: false,
            actionDirectionReversed: false
        ))
        #expect(!ActionInputResolver.directionIsReversed(
            globalDirectionReversed: true,
            actionsDirectionReversed: true,
            actionDirectionReversed: false
        ))
        #expect(ActionInputResolver.directionIsReversed(
            globalDirectionReversed: true,
            actionsDirectionReversed: true,
            actionDirectionReversed: true
        ))
    }

    @Test func directionSubtitleReflectsAllReversalLayers() {
        #expect(ActionDetailsPresentation.rotationDirectionDescription(
            globalDirectionReversed: false,
            actionsDirectionReversed: false,
            actionDirectionReversed: false
        ) == "Final rotation matches the physical rotation direction.")
        #expect(ActionDetailsPresentation.rotationDirectionDescription(
            globalDirectionReversed: true,
            actionsDirectionReversed: false,
            actionDirectionReversed: false
        ) == "Final rotation is opposite the physical rotation direction.")
        #expect(ActionDetailsPresentation.rotationDirectionDescription(
            globalDirectionReversed: true,
            actionsDirectionReversed: true,
            actionDirectionReversed: false
        ) == "Final rotation matches the physical rotation direction.")
        #expect(ActionDetailsPresentation.rotationDirectionDescription(
            globalDirectionReversed: true,
            actionsDirectionReversed: true,
            actionDirectionReversed: true
        ) == "Final rotation is opposite the physical rotation direction.")
    }

    @Test func perActionSensitivityAccumulatesFractionalRotation() {
        var transformer = ActionInputTransformer()
        let action = DialAction(
            name: "Slow",
            symbol: .tortoise,
            kind: .scroll(.init(mode: .continuous)),
            inputDescriptions: inputDescriptions,
            sensitivity: 0.5
        )

        #expect(transformer.transform(
            .rotation(delta: 1, velocity: 4),
            for: action,
            actionsDirectionReversed: false,
            steppedRotationStepsPerRotation: 8
        ) == nil)
        #expect(transformer.transform(
            .rotation(delta: 1, velocity: 4),
            for: action,
            actionsDirectionReversed: false,
            steppedRotationStepsPerRotation: 8
        ) == .rotation(delta: 1, velocity: 2))
    }

    @Test func actionAndActionsDirectionReversalsCancel() {
        var transformer = ActionInputTransformer()
        let action = DialAction(
            name: "Reverse",
            symbol: .arrowLeftArrowRight,
            kind: .scroll(.init(mode: .continuous)),
            inputDescriptions: inputDescriptions,
            directionReversed: true
        )

        #expect(transformer.transform(
            .rotation(delta: 1, velocity: 4),
            for: action,
            actionsDirectionReversed: true,
            steppedRotationStepsPerRotation: 8
        ) == .rotation(delta: 1, velocity: 4))
    }

    @Test func hapticsRequireGlobalAndPerActionEnablement() {
        #expect(ActionInputResolver.hapticsEnabled(globalEnabled: true, actionEnabled: true))
        #expect(!ActionInputResolver.hapticsEnabled(globalEnabled: false, actionEnabled: true))
        #expect(!ActionInputResolver.hapticsEnabled(globalEnabled: true, actionEnabled: false))
    }

    @Test func builtInActionsChooseResponsiveClickPolicies() {
        let media = DialAction(
            name: "Media",
            symbol: .playpause,
            kind: .media,
            inputDescriptions: inputDescriptions
        )
        let volume = DialAction(
            name: "Volume",
            symbol: .speaker,
            kind: .volume,
            inputDescriptions: inputDescriptions
        )
        let keyboard = DialAction(
            name: "Keyboard",
            symbol: .keyboard,
            kind: .keyboard(.init(doublePress: .init(keyCode: 1))),
            inputDescriptions: inputDescriptions
        )
        let applications = DialAction(
            name: "Applications",
            symbol: .squareOnSquare,
            kind: .missionControl,
            inputDescriptions: inputDescriptions
        )

        #expect(media.clickPolicy == .exclusiveDoubleClick)
        #expect(volume.clickPolicy == .singleOnly)
        #expect(keyboard.clickPolicy == .exclusiveDoubleClick)
        #expect(applications.clickPolicy == .exclusiveDoubleClick)
    }

    @Test func legacyAdapterConfigurationDefaultsToSingleOnlyClicks() throws {
        let configuration = DialAction.AdapterConfiguration(
            extensionBundleIdentifier: "example.extension",
            adapterIdentifier: "example.adapter",
            actionID: "timeline",
            clickPolicy: .exclusiveDoubleClick
        )
        let encoded = try JSONEncoder().encode(configuration)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "clickPolicy")

        let decoded = try JSONDecoder().decode(
            DialAction.AdapterConfiguration.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(decoded.clickPolicy == .singleOnly)
    }

    @Test func compatibilityOverrideCoversProviderDefaultAndCanRevert() {
        var action = DialAction(
            name: "Timeline",
            symbol: .filmStack,
            kind: .volume,
            inputDescriptions: inputDescriptions,
            defaultApplicationCompatibility: .init(
                mode: .whitelist,
                bundleIdentifiers: ["com.example.Editor"]
            )
        )
        #expect(action.isCompatible(with: "com.example.Editor"))
        #expect(!action.isCompatible(with: "com.example.Other"))

        action.applicationCompatibility = .init(
            mode: .blacklist,
            bundleIdentifiers: ["com.example.Blocked"]
        )
        #expect(action.isCompatible(with: "com.example.Editor"))
        #expect(!action.isCompatible(with: "com.example.Blocked"))

        action.applicationCompatibilityOverride = nil
        #expect(!action.isCompatible(with: "com.example.Other"))
    }

    @Test func legacyActionsReceiveScopedInputAndCompatibilityDefaults() throws {
        let original = DialAction(
            name: "Legacy",
            symbol: .clock,
            kind: .volume,
            inputDescriptions: inputDescriptions
        )
        let encoded = try JSONEncoder().encode(original)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "directionReversed")
        object.removeValue(forKey: "sensitivity")
        object.removeValue(forKey: "hapticsEnabled")
        object.removeValue(forKey: "defaultApplicationCompatibility")
        object.removeValue(forKey: "applicationCompatibilityOverride")
        object.removeValue(forKey: "inputDescriptions")

        let decoded = try JSONDecoder().decode(
            DialAction.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(!decoded.directionReversed)
        #expect(decoded.sensitivity == 1)
        #expect(decoded.hapticsEnabled)
        #expect(decoded.applicationCompatibility == .allApplications)
        #expect(decoded.inputDescriptions.count == 1)
        #expect(decoded.inputDescriptions[0].id == .generic)
    }

    @Test func keyboardActionRoundTripsThroughCodable() throws {
        let action = DialAction(
            name: "Timeline",
            symbol: .filmStack,
            kind: .keyboard(
                .init(
                    clockwise: .init(keyCode: 0x7C, modifiers: [.shift]),
                    counterclockwise: .init(keyCode: 0x7B)
                )
            ),
            inputDescriptions: inputDescriptions
        )

        let decoded = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(action))

        #expect(decoded == action)
    }

    @Test func continuousScrollingUsesContinuousInput() {
        let action = DialAction(
            name: "Continuous Scroll",
            symbol: .arrowUpAndDown,
            kind: .scroll(.init(mode: .continuous)),
            inputDescriptions: inputDescriptions
        )

        #expect(action.rotationInputMode == .continuous)
    }

    @Test func steppedActionsUseDetentInput() {
        let steppedScroll = DialAction(
            name: "Step Scroll",
            symbol: .arrowUpAndDown,
            kind: .scroll(.init(mode: .stepped)),
            inputDescriptions: inputDescriptions
        )
        let applications = DialAction(
            name: "Applications",
            symbol: .squareOnSquare,
            kind: .missionControl,
            inputDescriptions: inputDescriptions
        )

        #expect(steppedScroll.rotationInputMode == .stepped)
        #expect(applications.rotationInputMode == .stepped)
    }

    @Test func steppedRotationEmitsOnlyAfterCrossingConfiguredDetent() {
        var transformer = ActionInputTransformer()
        let action = DialAction(
            name: "Applications",
            symbol: .squareOnSquare,
            kind: .missionControl,
            inputDescriptions: inputDescriptions
        )

        #expect(transformer.transform(
            .rotation(delta: 44, velocity: 90),
            for: action,
            actionsDirectionReversed: false,
            steppedRotationStepsPerRotation: 8
        ) == nil)
        #expect(transformer.transform(
            .rotation(delta: 1, velocity: 90),
            for: action,
            actionsDirectionReversed: false,
            steppedRotationStepsPerRotation: 8
        ) == .rotation(delta: 1, velocity: 2))
    }

    @Test func steppedRotationPreservesDirectionAndResetsAcrossPressState() {
        var transformer = ActionInputTransformer()
        let action = DialAction(
            name: "Applications",
            symbol: .squareOnSquare,
            kind: .missionControl,
            inputDescriptions: inputDescriptions
        )

        #expect(transformer.transform(
            .rotation(delta: 40, velocity: 0),
            for: action,
            actionsDirectionReversed: false,
            steppedRotationStepsPerRotation: 8
        ) == nil)
        #expect(transformer.transform(
            .pressRotation(delta: -44, velocity: -90),
            for: action,
            actionsDirectionReversed: false,
            steppedRotationStepsPerRotation: 8
        ) == nil)
        #expect(transformer.transform(
            .pressRotation(delta: -1, velocity: -90),
            for: action,
            actionsDirectionReversed: false,
            steppedRotationStepsPerRotation: 8
        ) == .pressRotation(delta: -1, velocity: -2))
    }

    @Test func steppedRotationConfigurationClampsAndRounds() {
        #expect(SteppedRotationConfiguration.normalizedStepsPerRotation(1) == 4)
        #expect(SteppedRotationConfiguration.normalizedStepsPerRotation(7.6) == 8)
        #expect(SteppedRotationConfiguration.normalizedStepsPerRotation(100) == 36)
        #expect(SteppedRotationConfiguration.effectiveStepsPerRotation(
            configuredSteps: 8,
            sensitivity: 1.5
        ) == 12)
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
