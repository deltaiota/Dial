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
}
