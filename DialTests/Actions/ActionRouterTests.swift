import Defaults
@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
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

    @Test func actionCompatibilityFiltersForFrontmostApplication() {
        let action = DialAction(
            id: SystemActionCatalog.mediaID,
            name: "Editor",
            symbol: .filmStack,
            kind: .media,
            inputDescriptions: [
                .init(input: .generic, title: "Input", description: "Perform the configured action.")
            ],
            defaultApplicationCompatibility: .init(
                mode: .whitelist,
                bundleIdentifiers: ["com.example.Editor"]
            )
        )
        Defaults[.systemActions] = [action]
        Defaults[.activeActionIDs] = [action.id]
        defer { Defaults.removeAll() }

        let router = ActionRouter()
        router.applicationDidChange(to: "com.example.Other")
        #expect(router.actions.isEmpty)

        router.applicationDidChange(to: "com.example.Editor")
        #expect(router.actions.map(\.id) == [action.id])
    }

    @Test func emptyActiveActionSelectionStaysEmpty() {
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = []
        defer { Defaults.removeAll() }

        let router = ActionRouter()

        #expect(router.actions.isEmpty)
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
        #expect(router.selectionPosition == -1)
        #expect(router.menuIsPresented)

        router.handle(.menuCommitted)
        #expect(!router.menuIsPresented)
    }

    @Test func longMenuSkipsThePortalAndCommitsOnlyRealActions() {
        let catalog = (1 ... 25).map { number in
            DialAction(id: UUID(), name: String(number), symbol: .pencil, kind: .volume, inputDescriptions: [
                .init(input: .generic, title: "Test", description: "Test rotation")
            ])
        }
        Defaults[.systemActions] = catalog
        Defaults[.activeActionIDs] = catalog.map(\.id)
        Defaults[.currentActionID] = catalog[0].id
        Defaults[.globalHapticsEnabled] = false
        defer { Defaults.removeAll() }
        let router = ActionRouter()
        #expect(router.actions.map(\.id) == catalog.prefix(24).map(\.id))
        router.handle(.menuBegan)
        for position in 1 ... 25 {
            router.handle(.menuChanged(delta: 1))
            #expect(router.currentAction?.id == catalog[position % 24].id)
            #expect(router.selectionPosition == position)
        }
        router.handle(.menuChanged(delta: -2))
        router.handle(.menuCommitted)
        #expect(Defaults[.currentActionID] == catalog[23].id)
    }

    #if DEBUG
        @Test func hudTestingKeepsRealSelectionAcrossMenuAndApplicationChanges() throws {
            let volume = SystemActionCatalog.volumeID
            Defaults[.systemActions] = SystemActionCatalog.defaults
            Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, volume]
            Defaults[.applicationActionIDs] = ["com.example.Editor": [volume]]
            Defaults[.currentActionID] = volume
            Defaults[.globalHapticsEnabled] = false
            defer { Defaults.removeAll() }

            let router = ActionRouter()
            router.setHUDTesting(true)
            let demo = try #require(router.actions.last)
            router.handle(.menuBegan)
            router.handle(.menuChanged(delta: -1))
            router.handle(.menuCommitted)
            router.applicationDidChange(to: "com.example.Editor")
            #expect(router.currentAction == demo)
            router.selectAction(id: router.actions[0].id)
            #expect(Defaults[.currentActionID] == volume)
            router.setHUDTesting(false)
            #expect(router.actions.map(\.id) == [volume])
            #expect(router.currentAction?.id == volume)
        }
    #endif

    @Test func fullMenuRotationKeepsIncreasingPosition() {
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID]
        Defaults[.currentActionID] = SystemActionCatalog.scrollID
        defer { Defaults.removeAll() }

        let router = ActionRouter()
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: 1))
        router.handle(.menuChanged(delta: 1))

        #expect(router.currentAction?.id == SystemActionCatalog.scrollID)
        #expect(router.selectionPosition == 2)
    }
}
