@testable import Dial
import DialAdapterKit
import Foundation
import Testing

@MainActor
struct SettingsPreviewModelTests {
    @Test func previewFollowsEditingProfileEvenWithASelectedRow() {
        let selected = SystemActionCatalog.mediaID
        #expect(SettingsPreviewModel.applicationID(editingProfileID: "editor", mockedID: "other", selectedActionID: selected) == "editor")
        #expect(SettingsPreviewModel.applicationID(editingProfileID: nil, mockedID: "other", selectedActionID: selected) == nil)
        #expect(SettingsPreviewModel.applicationID(editingProfileID: nil, mockedID: "other", selectedActionID: nil) == "other")
    }

    @Test func previewRespectsOrderingEnabledStateAndCompatibility() {
        var editorOnly = SystemActionCatalog.defaults[3]
        editorOnly.applicationCompatibility = .init(mode: .whitelist, bundleIdentifiers: ["editor"])
        let general = SystemActionCatalog.defaults[0]
        let ids = [editorOnly.id, general.id]
        var profile = ActionProfile(actions: [general, editorOnly], activeIDs: ids, mediaDestination: .automatic)
        #expect(profile.availableActions(for: "editor").map(\.id) == ids)
        #expect(profile.availableActions(for: "other").map(\.id) == [general.id])
        #expect(profile.availableActions(for: nil, previewAll: true).map(\.id) == ids)
        profile.activeIDs.removeAll()
        #expect(profile.availableActions(for: nil, previewAll: true).isEmpty)
    }

    @Test func mockApplicationMenuIncludesConfiguredApplications() {
        var editorOnly = SystemActionCatalog.defaults[3]
        editorOnly.defaultApplicationCompatibility = .init(
            mode: .whitelist,
            bundleIdentifiers: ["com.example.Editor"]
        )

        let applications = MockApplicationCatalog.applications(
            actions: [editorOnly],
            profileIDs: ["com.example.Editor", "com.example.Closed"],
            runningApplications: []
        )

        #expect(applications.first == .allApplications)
        #expect(applications.filter { $0.bundleIdentifier == "com.example.Editor" }.count == 1)
        #expect(applications.contains { $0.bundleIdentifier == "com.example.Closed" })
    }

    @Test func previewKeepsTheSelectedApplicationWhenItQuits() {
        let selected = "com.example.TestEditor"
        let applications = MockApplicationCatalog.applications(actions: [], selection: selected, runningApplications: [])
        #expect(applications.map(\.bundleIdentifier) == [nil, selected])
        var action = SystemActionCatalog.defaults[0]
        action.defaultApplicationCompatibility = .init(mode: .whitelist, bundleIdentifiers: [selected])
        let configured = MockApplicationCatalog.applications(actions: [action], selection: selected, runningApplications: [])
        #expect(configured == applications)
    }

    @Test func selectedApplicationsMergeUniquelyIntoCompatibilityList() {
        let merged = ActionApplicationSelection.adding(
            ["com.example.Second", "com.example.First"],
            to: ["com.example.First"]
        )

        #expect(merged == ["com.example.First", "com.example.Second"])
    }

    @Test func customCommandUsesOneShortcutAndDismissesByDefault() {
        var command = ActionsSettingsModel.customCommand()
        var configuration = command.keyboardConfiguration
        configuration?.press = KeyChord(keyCode: 1, modifiers: [.command])
        command.keyboardConfiguration = configuration

        #expect(command.isCommand)
        #expect(command.commandDismissal == .dismiss)
        #expect(command.keyboardConfiguration?.press == KeyChord(keyCode: 1, modifiers: [.command]))
        #expect(command.keyboardConfiguration?.clockwise == nil)
        #expect(command.keyboardConfiguration?.counterclockwise == nil)
        #expect(command.keyboardConfiguration?.pressClockwise == nil)
        #expect(command.keyboardConfiguration?.pressCounterclockwise == nil)
    }

    @Test func mixedToolsAndCommandsKeepTheirProfileOrder() {
        let firstTool = SystemActionCatalog.defaults[0]
        let command = ActionsSettingsModel.customCommand()
        let secondTool = SystemActionCatalog.defaults[1]
        var profile = ActionProfile(
            actions: [firstTool, command, secondTool],
            activeIDs: [secondTool.id, command.id, firstTool.id],
            mediaDestination: .automatic
        )

        profile.synchronizeOrder()

        #expect(profile.actions.map(\.id) == [firstTool.id, command.id, secondTool.id])
        #expect(profile.activeIDs == [firstTool.id, command.id, secondTool.id])
    }

    @Test func detailEditsReplacePersistedActionByID() {
        let original = SystemActionCatalog.defaults
        var updated = original[0]
        updated.applicationCompatibilityOverride = .init(
            mode: .whitelist,
            bundleIdentifiers: ["com.example.Editor"]
        )

        let result = ActionsSettingsModel.replacing(updated, in: original)

        #expect(result[0] == updated)
        #expect(Array(result.dropFirst()) == Array(original.dropFirst()))
    }

    @Test func disabledSelectedActionDoesNotEnterPreview() {
        let first = SystemActionCatalog.defaults[0]
        let second = SystemActionCatalog.defaults[1]

        #expect(ActionsSettingsModel.previewedActionID(
            selection: [first],
            activeActionIDs: [first.id]
        ) == first.id)
        #expect(ActionsSettingsModel.previewedActionID(
            selection: [first],
            activeActionIDs: []
        ) == nil)
        #expect(ActionsSettingsModel.previewedActionID(
            selection: [first, second],
            activeActionIDs: [first.id, second.id]
        ) == nil)
    }

    @Test func secondaryActionChoicesAllowMutualPairingButNotSelfCommandsOrDisabledActions() {
        let primary = SystemActionCatalog.defaults[0]
        var recursive = SystemActionCatalog.defaults[1]
        recursive.secondaryActionID = primary.id
        let eligible = SystemActionCatalog.defaults[2]
        let disabled = SystemActionCatalog.defaults[3]
        let command = ActionsSettingsModel.customCommand()

        let choices = ActionDetailsPresentation.secondaryActions(
            for: primary,
            profileActions: [primary, recursive, command, eligible, disabled],
            enabledActionIDs: [primary.id, recursive.id, command.id, eligible.id]
        )

        #expect(choices.map(\.id) == [recursive.id, eligible.id])
        #expect(ActionDetailsPresentation.secondaryActions(
            for: command,
            profileActions: [primary, recursive, command, eligible],
            enabledActionIDs: [primary.id, recursive.id, command.id, eligible.id]
        ).isEmpty)
    }

    @Test func presentedInputsHideLegacyDoubleTapAndDescribePrimaryBypass() {
        var action = SystemActionCatalog.defaults[4]
        action.inputDescriptions.append(.init(input: .doubleClick, title: "Legacy", description: "Unavailable"))
        let secondary = SystemActionCatalog.defaults[1]
        let clockwise = action.inputDescriptions.first { $0.input == .pressRotateClockwise }

        let presented = ActionDetailsPresentation.inputDescriptions(
            action.inputDescriptions,
            secondaryAction: secondary
        )

        #expect(!presented.contains { $0.input == .doubleClick })
        #expect(presented.contains { $0.input == .click })
        let originalTurn = presented.first { $0.input == .pressRotateClockwise }
        #expect(originalTurn?.description == clockwise?.description)
        #expect(originalTurn?.title != clockwise?.title)
    }

    @Test func applicationChooserResolvesSelectedBundleURL() {
        let bundleIdentifier = ActionApplicationSelection.bundleIdentifier(for: Bundle.main.bundleURL)

        #expect(bundleIdentifier == Bundle.main.bundleIdentifier)
    }
}
