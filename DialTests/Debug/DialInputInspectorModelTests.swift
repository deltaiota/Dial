#if DEBUG
    @testable import Dial
    import Foundation
    import Testing

    @MainActor
    struct DialInputInspectorModelTests {
        @Test func galleryFollowsRawTurnsAcrossZeroWithoutDependingOnReportHistory() {
            let model = DialInputInspectorModel()
            model.showsActionHUD = true
            model.clear()
            func rotate(_ delta: Int) {
                model.record(.init(buttonState: .pressed, rotationDelta: delta, timestamp: 0, bytes: Data()))
            }
            rotate(-45)
            #expect(model.previewRotation == 315)
            rotate(45)
            #expect(model.previewRotation == 360)
            rotate(90)
            #expect(model.previewRotation == 90)
            #expect(model.physicalButtonIsPressed)
            model.clear()
            #expect(model.previewRotation == 0)
        }

        @Test func adjacentActionsCollapseByCategory() {
            let model = DialInputInspectorModel()

            model.record(.rotation(delta: 1, velocity: 10))
            model.record(.rotation(delta: 2, velocity: 20))
            model.record(.click)
            model.record(.rotation(delta: -1, velocity: -10))

            #expect(model.actions.count == 4)
            #expect(model.actionGroups.count == 3)
            #expect(model.actionGroups[0].category == .rotation)
            #expect(model.actionGroups[0].entries.count == 2)
            #expect(model.actionGroups[0].summary == "2 events · net +3°")
            #expect(model.actionGroups[1].category == .click)
            #expect(model.actionGroups[2].category == .rotation)
            #expect(model.actionGroups[2].entries.count == 1)
        }

        @Test func actionGroupsToggleAndClearExpansion() {
            let model = DialInputInspectorModel()
            model.record(.rotation(delta: 1, velocity: 10))
            model.record(.rotation(delta: 2, velocity: 20))
            let groupID = model.actionGroups[0].id

            #expect(!model.isActionGroupExpanded(groupID))
            model.toggleActionGroup(groupID)
            #expect(model.isActionGroupExpanded(groupID))

            model.clear()
            #expect(!model.isActionGroupExpanded(groupID))
        }

        @Test func plainAndPressedRotationsRemainDistinct() {
            let model = DialInputInspectorModel()

            model.record(.rotation(delta: 1, velocity: 10))
            model.record(.pressRotation(delta: 2, velocity: 20))
            model.record(.pressRotation(delta: 3, velocity: 30))

            #expect(model.actionGroups.count == 2)
            #expect(model.actionGroups[0].category == .rotation)
            #expect(model.actionGroups[1].category == .pressedRotation)
            #expect(model.actionGroups[1].entries.count == 2)
            #expect(model.actionGroups[1].summary == "2 events · net +5°")
        }
    }
#endif
