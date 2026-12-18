@testable import Dial
import Foundation
import Testing

struct SettingsPreviewModelTests {
    @Test func noActiveActionsProducesEmptyPreview() {
        let actions = SystemActionCatalog.defaults
        let resolved = SettingsPreviewModel.actions(catalog: actions, activeIDs: [])

        #expect(resolved.isEmpty)
    }

    @Test func activeActionsPreserveConfiguredOrder() {
        let actions = SystemActionCatalog.defaults
        let ids = [SystemActionCatalog.mediaID, SystemActionCatalog.scrollID]
        let resolved = SettingsPreviewModel.actions(catalog: actions, activeIDs: ids)

        #expect(resolved.map(\.id) == ids)
    }

    @Test func selectedInactiveActionIsIncludedForPreview() {
        let actions = SystemActionCatalog.defaults
        let resolved = SettingsPreviewModel.actions(
            catalog: actions,
            activeIDs: [SystemActionCatalog.scrollID],
            selectedID: SystemActionCatalog.mediaID
        )

        #expect(resolved.map(\.id) == [SystemActionCatalog.scrollID, SystemActionCatalog.mediaID])
    }

    @Test func mockedApplicationFiltersAnimatedPreview() {
        let general = SystemActionCatalog.defaults[0]
        var editorOnly = SystemActionCatalog.defaults[3]
        editorOnly.defaultApplicationCompatibility = .init(
            mode: .whitelist,
            bundleIdentifiers: ["com.example.Editor"]
        )
        let catalog = [general, editorOnly]
        let activeIDs = catalog.map(\.id)

        let editorPreview = SettingsPreviewModel.actions(
            catalog: catalog,
            activeIDs: activeIDs,
            mockedApplicationBundleIdentifier: "com.example.Editor"
        )
        let otherPreview = SettingsPreviewModel.actions(
            catalog: catalog,
            activeIDs: activeIDs,
            mockedApplicationBundleIdentifier: "com.example.Other"
        )

        #expect(editorPreview.map(\.id) == activeIDs)
        #expect(otherPreview.map(\.id) == [general.id])
    }

    @Test func explicitActionSelectionBypassesMockedApplicationFilter() {
        let general = SystemActionCatalog.defaults[0]
        var editorOnly = SystemActionCatalog.defaults[3]
        editorOnly.defaultApplicationCompatibility = .init(
            mode: .whitelist,
            bundleIdentifiers: ["com.example.Editor"]
        )

        let preview = SettingsPreviewModel.actions(
            catalog: [general, editorOnly],
            activeIDs: [general.id],
            selectedID: editorOnly.id,
            mockedApplicationBundleIdentifier: "com.example.Other"
        )

        #expect(preview.map(\.id) == [general.id, editorOnly.id])
    }

    @MainActor
    @Test func mockApplicationMenuIncludesConfiguredApplications() {
        var editorOnly = SystemActionCatalog.defaults[3]
        editorOnly.defaultApplicationCompatibility = .init(
            mode: .whitelist,
            bundleIdentifiers: ["com.example.Editor"]
        )

        let applications = MockApplicationCatalog.applications(
            actions: [editorOnly],
            runningApplications: []
        )

        #expect(applications.first == .allApplications)
        #expect(applications.contains(where: { $0.bundleIdentifier == "com.example.Editor" }))
    }

    @MainActor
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

    @Test func applicationChooserResolvesSelectedBundleURL() {
        let bundleIdentifier = ActionApplicationSelection.bundleIdentifier(for: Bundle.main.bundleURL)

        #expect(bundleIdentifier == Bundle.main.bundleIdentifier)
    }
}
