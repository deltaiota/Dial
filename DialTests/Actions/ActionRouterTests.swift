import Defaults
@testable import Dial
import Foundation
import Testing

@MainActor
struct ActionRouterTests {
    @Test func applicationAssignmentOverridesGlobalActions() {
        let bundleIdentifier = "com.example.Editor"
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID]
        Defaults[.applicationActionIDs] = [bundleIdentifier: [SystemActionCatalog.mediaID]]
        defer { Defaults.removeAll() }

        let router = ActionRouter()
        router.applicationDidChange(to: bundleIdentifier)

        #expect(router.actions.map(\.id) == [SystemActionCatalog.mediaID])
    }

    @Test func menuRotationWrapsSelection() {
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID]
        Defaults[.currentActionID] = SystemActionCatalog.scrollID
        defer { Defaults.removeAll() }

        let router = ActionRouter()
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: -1))

        #expect(router.currentAction?.id == SystemActionCatalog.volumeID)
        #expect(router.menuIsPresented)

        router.handle(.menuCommitted)
        #expect(!router.menuIsPresented)
    }
}
