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
            .click
        ])
    }

    @Test func upgradingAnAdapterPreservesProfilesAcrossToolAndCommandChanges() throws {
        let original = DialAction(
            name: "Old", symbol: .keyboard,
            kind: .adapter(.init(extensionBundleIdentifier: "editor.ext", adapterIdentifier: "editor", actionID: "play")),
            inputDescriptions: inputDescriptions, sensitivity: 2,
            applicationCompatibilityOverride: .init(mode: .blacklist, bundleIdentifiers: ["excluded"])
        )
        var action = original
        let command = DialAdapterMetadata(
            identifier: "editor", name: "Editor", version: "2", applicationCompatibility: .whitelist(["included"]),
            actions: [.command(id: "play", name: "Play", symbol: .playFill, commandDismissal: .keepOpen)]
        )
        action.refreshAdapter(from: command)
        #expect(action.id == original.id && action.sensitivity == 2)
        #expect(action.name == "Play" && action.symbol == .playFill)
        #expect(action.commandDismissal == .keepOpen && action.inputDescriptions.isEmpty)
        #expect(action.defaultApplicationCompatibility == .init(mode: .whitelist, bundleIdentifiers: ["included"]))
        #expect(action.applicationCompatibilityOverride == original.applicationCompatibilityOverride)
        let saved = try JSONEncoder().encode([action, original])
        #expect(try JSONDecoder().decode([DialAction].self, from: saved) == [action, original])
        action.commandDismissal = .dismiss
        action.refreshAdapter(from: command)
        #expect(action.commandDismissal == .dismiss)
        action.refreshAdapter(from: .init(
            identifier: "editor", name: "Editor", version: "3",
            actions: [.init(id: "play", name: "Play", symbol: .play, inputDescriptions: inputDescriptions)]
        ))
        #expect(!action.isCommand && action.inputDescriptions == inputDescriptions)
    }

    @Test func resetInputPreservesShortcutAndCompatibilityAfterSaving() throws {
        var shortcut = DialAction.customShortcut(
            name: "Cut",
            symbol: .scissors,
            configuration: .init(clockwise: .init(keyCode: 7, modifiers: .command))
        )
        shortcut.applicationCompatibility = .init(mode: .whitelist, bundleIdentifiers: ["org.example.Editor"])
        let original = shortcut
        shortcut.directionReversed = true
        shortcut.sensitivity = 2.5
        shortcut.detentsPerRotation = 12
        shortcut.hapticsEnabled = false
        shortcut.resetInput()

        let saved = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(shortcut))
        #expect(saved == original)
        #expect(!saved.hasCustomInput)
    }

    @Test func resetInputRestoresDetentInheritanceButNotTheDisplayTarget() throws {
        var brightness = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.brightnessID })
        brightness.brightnessTarget = .display(UUID())
        #expect(!brightness.hasCustomInput)
        let original = brightness
        brightness.directionReversed = true
        #expect(brightness.hasCustomInput)
        brightness.resetInput()
        #expect(brightness == original)

        var stepped = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        stepped.detentsPerRotation = SteppedRotationConfiguration.defaultStepsPerRotation
        #expect(stepped.hasCustomInput)
        stepped.resetInput()
        #expect(stepped.detentsPerRotation == nil)
    }

    @Test func availableActionsExcludeExistingActions() {
        let existingIDs = Set([SystemActionCatalog.scrollID, SystemActionCatalog.mediaID])
        let available = AvailableActionPickerModel.availableActions(
            catalog: SystemActionCatalog.defaults,
            existingIDs: existingIDs
        )

        #expect(!available.contains(where: { existingIDs.contains($0.id) }))
        let expected = SystemActionCatalog.defaults.map(\.id).filter { !existingIDs.contains($0) }
        #expect(available.map(\.id) == expected)
    }

    @Test func availableActionSearchSupportsSubsequenceMatches() {
        let actions = [DialAction.customShortcut(name: "Brightness"), DialAction.customShortcut(name: "调整亮度")]
        #expect(AvailableActionPickerModel.filteredActions(actions, query: "brt") == [actions[0]])
        #expect(AvailableActionPickerModel.filteredActions(actions, query: "调亮") == [actions[1]])
    }

    @Test func builtinInputDescriptionsRefreshWithoutReplacingUserSettings() throws {
        var applications = try #require(
            SystemActionCatalog.defaults.first(where: { $0.id == SystemActionCatalog.missionControlID })
        )
        let localizedName = applications.name
        let localizedInputs = applications.inputDescriptions
        applications.name = "Previous language"
        applications.inputDescriptions = inputDescriptions
        applications.sensitivity = 1.5
        applications.hapticsEnabled = false

        var shortcut = DialAction.customShortcut(name: "剪辑 Timeline")
        shortcut.inputDescriptions = inputDescriptions
        let refreshed = SystemActionCatalog.refreshingLocalizedText(in: [applications, shortcut])
        let result = try #require(refreshed.first)

        #expect(result.name == localizedName)
        #expect(refreshed.last?.name == shortcut.name)
        #expect(refreshed.last?.inputDescriptions == DialAction.customShortcut().inputDescriptions)

        #expect(result.inputDescriptions == localizedInputs)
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
        let describe = ActionDetailsPresentation.rotationDirectionDescription
        let forward = describe(false, false, false)
        let reversed = describe(true, false, false)
        #expect(forward != reversed)
        #expect(describe(true, true, false) == forward)
        #expect(describe(true, true, true) == reversed)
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
            actionsDirectionReversed: false
        ) == nil)
        #expect(transformer.transform(
            .rotation(delta: 1, velocity: 4),
            for: action,
            actionsDirectionReversed: false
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
            actionsDirectionReversed: true
        ) == .rotation(delta: 1, velocity: 4))
    }

    @Test func hapticsRequireGlobalAndPerActionEnablement() {
        #expect(ActionInputResolver.hapticsEnabled(globalEnabled: true, actionEnabled: true))
        #expect(!ActionInputResolver.hapticsEnabled(globalEnabled: false, actionEnabled: true))
        #expect(!ActionInputResolver.hapticsEnabled(globalEnabled: true, actionEnabled: false))
    }

    @Test func secondaryAssignmentIsScopedAndBackwardCompatible() throws {
        var action = SystemActionCatalog.defaults[0]
        action.secondaryActionID = SystemActionCatalog.volumeID
        let stored = try JSONEncoder().encode(action)
        let decoded = try JSONDecoder().decode(DialAction.self, from: stored)
        #expect(decoded.secondaryActionID == SystemActionCatalog.volumeID)
        #expect(decoded.hasCustomInput)
        var profile = ActionProfile(actions: [decoded], activeIDs: [decoded.id], mediaDestination: .automatic)
        profile.remove(ids: [SystemActionCatalog.volumeID])
        #expect(profile.actions[0].secondaryActionID == nil)
        action.resetInput()
        #expect(action.secondaryActionID == nil)
        #expect(!action.hasCustomInput)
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
        object.removeValue(forKey: "detentsPerRotation")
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
        #expect(decoded.detentsPerRotation == nil)
        #expect(decoded.hapticsEnabled)
        #expect(decoded.applicationCompatibility == .allApplications)
        #expect(decoded.inputDescriptions.count == 1)
        #expect(decoded.inputDescriptions[0].id == .generic)
        #expect(decoded.secondaryActionID == nil)
    }

    @Test func legacyBrightnessActionDefaultsToDisplayUnderCursor() throws {
        let action = DialAction(
            name: "Brightness",
            symbol: .sunMax,
            kind: .brightness,
            inputDescriptions: inputDescriptions,
            brightnessTarget: .all
        )
        let encoded = try JSONEncoder().encode(action)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "brightnessTarget")

        let decoded = try JSONDecoder().decode(
            DialAction.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(decoded.brightnessTarget == .underCursor)
    }

    @Test func brightnessTargetRoundTripsThroughCodable() throws {
        let displayID = try #require(UUID(uuidString: "80EE1464-5BF0-4A56-90BE-BB3FF3573FE1"))
        let action = DialAction(
            name: "Brightness",
            symbol: .sunMax,
            kind: .brightness,
            inputDescriptions: inputDescriptions,
            brightnessTarget: .display(displayID)
        )

        let decoded = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(action))

        #expect(decoded == action)
        #expect(decoded.brightnessTarget == .display(displayID))
    }

    @Test func nonBrightnessActionsDoNotPersistBrightnessTarget() throws {
        let action = DialAction(
            name: "Volume",
            symbol: .speaker,
            kind: .volume,
            inputDescriptions: inputDescriptions
        )
        let encoded = try JSONEncoder().encode(action)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])

        #expect(object["brightnessTarget"] == nil)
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

        #expect(action.rotationInputMode(pressed: false) == .continuous)
        #expect(action.rotationInputMode(pressed: true) == .continuous)
    }

    @Test func pressedScrollCanStepWithoutQuantizingPlainRotation() throws {
        let action = DialAction(
            name: "Scroll",
            symbol: .arrowUpAndDown,
            kind: .scroll(.init(pressedMode: .stepped)),
            inputDescriptions: inputDescriptions
        )
        let restored = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(action))
        var transformer = ActionInputTransformer(stepsPerRotation: 8)
        func turn(_ gesture: DialGesture) -> DialGesture? {
            transformer.transform(gesture, for: restored, actionsDirectionReversed: false)
        }
        #expect(turn(.rotation(delta: 2, velocity: 90)) == .rotation(delta: 2, velocity: 90))
        #expect(turn(.pressRotation(delta: 44, velocity: 90)) == nil)
        #expect(turn(.pressRotation(delta: 1, velocity: 90)) == .pressRotation(delta: 1, velocity: 2))
        #expect(turn(.rotation(delta: -3, velocity: -90)) == .rotation(delta: -3, velocity: -90))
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

        for pressed in [true, false] {
            #expect(steppedScroll.rotationInputMode(pressed: pressed) == .stepped)
            #expect(applications.rotationInputMode(pressed: pressed) == .stepped)
        }
    }

    @Test func perActionDetentsOverrideTheGlobalValueAndRoundTrip() throws {
        var action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        action.detentsPerRotation = 12
        let restored = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(action))
        var transformer = ActionInputTransformer(stepsPerRotation: 4)

        var total = 0
        for _ in 1 ... 360 {
            if case let .rotation(delta, _) = transformer.transform(
                .rotation(delta: 1, velocity: 0),
                for: restored,
                actionsDirectionReversed: false
            ) {
                total += delta
            }
        }

        #expect(restored.detentsPerRotation == 12)
        #expect(total == 12)
    }

    @Test(arguments: [4, 6, 7, 8, 19, 36])
    func fullTurnsPreserveEveryStepInBothDirections(steps: Int) throws {
        let action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        var transformer = ActionInputTransformer(stepsPerRotation: Double(steps))
        for direction in [1, -1] {
            var total = 0
            for degree in 1 ... 360 {
                if case let .rotation(delta, _) = transformer.transform(
                    .rotation(delta: direction, velocity: 0),
                    for: action,
                    actionsDirectionReversed: false
                ) {
                    total += delta
                }
                #expect(total == direction * (degree * steps / 360))
            }
        }
    }

    @Test func lowSensitivityAccumulatesSmallReportsToAnExactDetent() throws {
        var action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        action.sensitivity = 0.1
        var transformer = ActionInputTransformer(stepsPerRotation: 8)
        for degree in 1 ... 450 {
            let output = transformer.transform(.rotation(delta: 1, velocity: 450), for: action, actionsDirectionReversed: false)
            #expect(output == (degree == 450 ? .rotation(delta: 1, velocity: 1) : nil))
        }
    }

    @Test func steppedRotationCarriesOvershootButNotCancellation() throws {
        let action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        var transformer = ActionInputTransformer(stepsPerRotation: 8)
        func rotate(_ delta: Int) -> DialGesture? {
            transformer.transform(.rotation(delta: delta, velocity: 90), for: action, actionsDirectionReversed: true)
        }
        #expect(rotate(100) == .rotation(delta: -2, velocity: -2))
        #expect(rotate(35) == .rotation(delta: -1, velocity: -2))
        #expect(rotate(44) == nil)
        _ = transformer.transform(.cancelled, for: action, actionsDirectionReversed: true)
        #expect(rotate(1) == nil)
    }

    @Test func steppedRotationResetsFractionalRemainderAcrossPressState() {
        var transformer = ActionInputTransformer()
        let action = DialAction(
            name: "Applications",
            symbol: .squareOnSquare,
            kind: .missionControl,
            inputDescriptions: inputDescriptions,
            sensitivity: 0.5
        )

        #expect(transformer.transform(
            .rotation(delta: -45, velocity: 0),
            for: action,
            actionsDirectionReversed: false
        ) == nil)
        #expect(transformer.transform(
            .pressRotation(delta: -45, velocity: -90),
            for: action,
            actionsDirectionReversed: false
        ) == nil)
        #expect(transformer.transform(
            .pressRotation(delta: -45, velocity: -90),
            for: action,
            actionsDirectionReversed: false
        ) == .pressRotation(delta: -1, velocity: -1))
    }

    @Test func steppedRotationConfigurationClampsAndRounds() {
        #expect(SteppedRotationConfiguration.normalizedStepsPerRotation(1) == 4)
        #expect(SteppedRotationConfiguration.normalizedStepsPerRotation(7.6) == 8)
        #expect(SteppedRotationConfiguration.normalizedStepsPerRotation(100) == 36)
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
