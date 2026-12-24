import AppKit
import CoreGraphics
@testable import Dial
import DialAdapterKit
import SFSafeSymbols
import SwiftUI
import Testing

struct DialMenuGeometryTests {
    @Test func singleChoiceLeavesTheLowerThirdOpenWithoutChangingTheStep() {
        let sweep = DialMenuGeometry.selectionSweep(count: 1)
        #expect(sweep == 240)
        #expect(DialMenuGeometry.stepAngle(actionCount: 1) == 360)
        let path = DialMenuSegment(angle: -90, sweep: sweep, ringThickness: 44, edgePadding: 5, tangentialPadding: 0, cornerRadius: 5)
            .path(in: CGRect(x: 0, y: 0, width: 200, height: 200))
        for angle in [-121.0, -119, 0, 119, 121, 180] {
            let radians = angle * .pi / 180
            let point = CGPoint(x: 100 + 78 * sin(radians), y: 100 - 78 * cos(radians))
            #expect(path.contains(point) == (abs(angle) < 120))
        }
    }

    @Test(arguments: [2, 3, 4, 5, 6, 7, 8])
    func multipleChoicesDivideTheFullCircle(_ count: Int) {
        let sweep = DialMenuGeometry.selectionSweep(count: count)
        #expect(sweep * Double(count) == 360)
        #expect(DialMenuGeometry.iconAngle(index: 1, actionCount: count, mode: .selectionFan) == -90 + sweep)
    }

    @Test(arguments: [84.0, 112, 148], [28.0, 44, 60])
    func commandHighlightKeepsTheIconCoveredThroughReversals(stage: CGFloat, thickness: CGFloat) {
        let diameter = stage + 2 * thickness
        let rect = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        let icon = CGPoint(x: rect.midX, y: thickness / 2)
        var highlight = DialMenuSegment(
            angle: -90, sweep: 45, ringThickness: thickness, edgePadding: 5, tangentialPadding: 3, cornerRadius: 5
        )
        let original = highlight.path(in: rect).boundingRect
        for progress in [0.3, 0.8, 0.4, 1.0, 0.5, 0.0] {
            highlight.buttonProgress = progress
            let path = highlight.path(in: rect)
            #expect(path.contains(icon))
            #expect(!path.contains(CGPoint(x: rect.midX, y: thickness - 2)))
            if progress == 1 {
                let bounds = path.boundingRect
                #expect(abs(bounds.width - (thickness - 10)) < 0.01)
                #expect(bounds.width == bounds.height)
                #expect(original.width > bounds.width)
            }
        }
        #expect(highlight.path(in: rect).boundingRect == original)
    }

    @Test func fullRotationContinuesForwardAcrossWrap() {
        let count = 5
        let beforeWrap = DialMenuGeometry.angle(selectionPosition: 4, actionCount: count)
        let afterWrap = DialMenuGeometry.angle(selectionPosition: 5, actionCount: count)

        #expect(afterWrap - beforeWrap == 72)
    }

    @Test func reverseRotationContinuesBackwardAcrossWrap() {
        let count = 5
        let beforeWrap = DialMenuGeometry.angle(selectionPosition: 0, actionCount: count)
        let afterWrap = DialMenuGeometry.angle(selectionPosition: -1, actionCount: count)

        #expect(afterWrap - beforeWrap == -72)
    }

    @Test func iconsAreDistributedAroundRing() {
        let top = DialMenuGeometry.iconOffset(index: 0, actionCount: 4, radius: 50)
        let right = DialMenuGeometry.iconOffset(index: 1, actionCount: 4, radius: 50)
        let bottom = DialMenuGeometry.iconOffset(index: 2, actionCount: 4, radius: 50)

        #expect(abs(top.width) < 0.0001)
        #expect(abs(top.height + 50) < 0.0001)
        #expect(abs(right.width - 50) < 0.0001)
        #expect(abs(right.height) < 0.0001)
        #expect(abs(bottom.width) < 0.0001)
        #expect(abs(bottom.height - 50) < 0.0001)
    }

    @Test func dialPanPlacesNextActionOnLeftAndRotatesItToTop() {
        let nextIcon = DialMenuGeometry.iconAngle(index: 1, actionCount: 4, mode: .dialPan)
        let oneStepClockwise = DialMenuGeometry.panAngle(
            selectionPosition: 1,
            actionCount: 4,
            mode: .dialPan
        )

        #expect(nextIcon == -180)
        #expect(nextIcon + oneStepClockwise == -90)
        #expect(DialMenuGeometry.fanAngle(selectionPosition: 3, actionCount: 4, mode: .dialPan) == -90)
    }

    @Test func topAlignmentUsesShortestDirection() {
        #expect(DialMenuGeometry.nearestEquivalentAngle(-90, relativeTo: 180) == 270)
        #expect(DialMenuGeometry.nearestEquivalentAngle(-90, relativeTo: 0) == -90)
    }

    @Test func previewAdvancesOnlyTheActiveRotatingLayer() {
        var fanState = DialMenuPreviewState(rotationMode: .selectionFan, actionCount: 4)
        fanState.advance(actionCount: 4)
        #expect(fanState.selectedIndex == 1)
        #expect(fanState.fanAngle == 0)
        #expect(fanState.panAngle == 0)

        var panState = DialMenuPreviewState(rotationMode: .dialPan, actionCount: 4)
        panState.advance(actionCount: 4)
        #expect(panState.selectedIndex == 1)
        #expect(panState.fanAngle == -90)
        #expect(panState.panAngle == 90)
    }

    @Test func previewSelectsExactActionUsingConfiguredRotationMode() {
        var fanState = DialMenuPreviewState(rotationMode: .selectionFan, actionCount: 4)
        fanState.select(index: 3, actionCount: 4)
        #expect(fanState.selectedIndex == 3)
        #expect(fanState.selectionPosition == -1)
        #expect(fanState.fanAngle == -180)
        #expect(fanState.panAngle == 0)

        var panState = DialMenuPreviewState(rotationMode: .dialPan, actionCount: 4)
        panState.select(index: 3, actionCount: 4)
        #expect(panState.selectedIndex == 3)
        #expect(panState.selectionPosition == -1)
        #expect(panState.fanAngle == -90)
        #expect(panState.panAngle == -90)
    }

    @Test func previewCompletesFullRoundBeforeReset() {
        let count = 5
        var fanState = DialMenuPreviewState(rotationMode: .selectionFan, actionCount: count)
        var panState = DialMenuPreviewState(rotationMode: .dialPan, actionCount: count)

        for _ in 0 ..< count {
            fanState.advance(actionCount: count)
            panState.advance(actionCount: count)
        }

        #expect(fanState.selectedIndex == 0)
        #expect(fanState.selectionPosition == count)
        #expect(fanState.fanAngle == 270)
        #expect(panState.selectedIndex == 0)
        #expect(panState.selectionPosition == count)
        #expect(panState.panAngle == 360)
    }

    @Test func previewFanTakesShortestPathToTopBeforePanning() {
        var state = DialMenuPreviewState(
            selectedIndex: 3,
            selectionPosition: 3,
            rotationMode: .selectionFan,
            actionCount: 4
        )
        #expect(state.fanAngle == 180)

        state.transition(to: .dialPan, actionCount: 4)

        #expect(state.fanAngle == 270)
        #expect(state.panAngle == -90)

        state.advance(actionCount: 4)
        #expect(state.panAngle == 0)
    }

    @Test func previewModeSwitchReplacesIconsWithoutPanMovement() {
        var state = DialMenuPreviewState(
            selectedIndex: 2,
            selectionPosition: 2,
            rotationMode: .selectionFan,
            actionCount: 4
        )

        state.switchMode(to: .dialPan, actionCount: 4)

        #expect(state.selectedIndex == 0)
        #expect(state.selectionPosition == 0)
        #expect(state.panAngle == 0)
        #expect(state.fanAngle == 270)
    }

    @Test func previewRebasesSelectionWhenActionCountChanges() {
        var state = DialMenuPreviewState(
            selectedIndex: 4,
            selectionPosition: 4,
            actionCount: 5
        )

        state.normalizeSelection(actionCount: 3)

        #expect(state.selectedIndex == 1)
        #expect(state.selectionPosition == 4)
    }

    @Test func cursorHidingUsesCircularHUDBounds() {
        let frame = CGRect(x: 100, y: 100, width: 200, height: 200)

        #expect(BackgroundCursorController.shouldHideCursor(at: CGPoint(x: 200, y: 200), within: frame))
        #expect(!BackgroundCursorController.shouldHideCursor(at: CGPoint(x: 100, y: 100), within: frame))
    }

    @Test func hueTextContrastsWithTheActualSwatch() {
        #expect(HUDColor(turns: 0).textColor == .black)
        #expect(HUDColor(turns: 1.0 / 6).textColor == .black)
        #expect(HUDColor(turns: 2.0 / 3).textColor == .white)
        #expect(HUDColor(turns: 2.0 / 3, saturation: 0.1).textColor == .black)
        #expect(HUDColor(turns: 1.0 / 6, brightness: 0.3).textColor == .white)
    }

    @Test func cyclicIndicatorsWrapInBothDirections() {
        for count in [4, 8, 36] {
            #expect(ActionDetents(position: -1, count: count).position == count - 1)
            #expect(ActionDetents(position: count * 2, count: count).position == 0)
        }
        #expect(HUDColor(turns: -0.25).value(.hue) == 270)
        #expect(HUDColor(turns: 1.25).value(.hue) == 90)
    }

    @Test func dialMenuSizingKeepsStageIndependentFromRing() {
        #expect(DialMenuLayout.diameter(stageSize: 112, ringThickness: 44) == 200)
        #expect(DialMenuLayout.diameter(stageSize: 112, ringThickness: 60) == 232)
        #expect(DialMenuLayout.diameter(stageSize: 140, ringThickness: 44) == 228)
        #expect(DialMenuLayout.windowSize(stageSize: 112, ringThickness: 44) == 224)
    }

    @Test func selectionBandIsInsetFromBothRingEdges() {
        let band = DialMenuGeometry.selectionBand(
            outerRadius: 100,
            ringThickness: 44,
            edgePadding: 5
        )

        #expect(band.centerlineRadius == 78)
        #expect(band.lineWidth == 34)
        #expect(band.centerlineRadius + band.lineWidth / 2 == 95)
        #expect(band.centerlineRadius - band.lineWidth / 2 == 61)
    }
}

struct DialMenuPlacementTests {
    @Test func cornerSnapAndPenClearance() {
        let frame = CGRect(x: -800, y: 0, width: 800, height: 600)
        for x in [-800.0, 0] {
            for y in [0.0, 600] {
                let point = CGPoint(x: x, y: y)
                for radius: CGFloat in [56, 100] {
                    let center = DialMenuPlacement.center(at: point, radius: radius, in: frame, pen: false)
                    let inset = radius + DialMenuLayout.shadowPadding
                    let expected = CGPoint(
                        x: x == 0 ? frame.maxX - inset : frame.minX + inset,
                        y: y == 0 ? frame.minY + inset : frame.maxY - inset
                    )
                    #expect(center == expected)
                    let snap = DialMenuPlacement.Snap(center: center, radius: radius, frame: frame)
                    let edges: Edge.Set = [x == 0 ? .trailing : .leading, y == 0 ? .bottom : .top]
                    #expect(snap?.edges == edges)
                    #expect(snap?.reach == inset)
                    let launch = snap?.launchOffset ?? .zero
                    #expect(x == 0 ? launch.width > 0 : launch.width < 0)
                    #expect(y == 0 ? launch.height > 0 : launch.height < 0)
                    let pen = DialMenuPlacement.center(at: point, radius: radius, in: frame, pen: true)
                    #expect(abs(pen.x - x) >= radius + 30)
                }
            }
        }
    }

    #if DEBUG
        @MainActor @Test func spatialPreviewWrapsWithoutChangingTheLiveSelection() async {
            var original = ActionSelection()
            original.load(SystemActionCatalog.defaults)
            let preview = SpatialPreviewModel(selection: original)
            preview.rotate(-0.5)
            #expect(preview.selection.position == 0)
            #expect(preview.visibility.detentFraction == -0.5)
            preview.rotate(-0.5)
            #expect(preview.selection.position == -1)
            #expect(preview.selection.current == original.actions.last)
            #expect(preview.visibility.flow.turns < 0)
            preview.step(1)
            #expect(preview.selection.current == original.current)
            #expect(abs(preview.visibility.flow.turns) <= 1.0 / 900)
            preview.step(1)
            preview.expanded = false
            let before = preview.visibility.hud
            preview.step(-1)
            guard case let .gauge(initial) = before, case let .gauge(adjusted) = preview.visibility.hud else {
                Issue.record("Missing preview gauge")
                return
            }
            #expect(adjusted.value < initial.value)
            preview.expanded = true
            await preview.present()
            #expect(preview.visibility.isPresented)
            #expect(preview.selection.position == 1)
            #expect(original.position == 0)
        }
    #endif

    @MainActor @Test func edgeFlowReversesAcrossTheRepeatBoundary() {
        let flow = DialEdgeFlow()
        flow.rotate(tenths: 840)
        let start = flow.turns
        flow.rotate(tenths: 180)
        #expect(flow.turns > 1)
        flow.rotate(tenths: -180)
        #expect(abs(flow.turns - start) < 0.0001)
    }

    @Test(arguments: [42.0, 56, 100, 134])
    func passageStartsEntirelyOutsideTheVisibleFrame(radius: CGFloat) throws {
        let frame = CGRect(x: -800, y: -600, width: 800, height: 600)
        for horizontal in [frame.minX, frame.midX, frame.maxX] {
            for vertical in [frame.minY, frame.midY, frame.maxY] {
                let point = CGPoint(x: horizontal, y: vertical)
                let center = DialMenuPlacement.center(at: point, radius: radius, in: frame, pen: false)
                let contact = DialMenuPlacement.Snap(center: center, radius: radius, frame: frame)
                if point == CGPoint(x: frame.midX, y: frame.midY) {
                    #expect(contact == nil)
                    continue
                }
                let launch = try #require(contact).launchOffset
                let start = CGPoint(x: center.x + launch.width, y: center.y - launch.height)
                let nearest = CGPoint(
                    x: min(frame.maxX, max(frame.minX, start.x)),
                    y: min(frame.maxY, max(frame.minY, start.y))
                )
                #expect(hypot(start.x - nearest.x, start.y - nearest.y) > radius * DialMenuPlacement.Snap.launchScale)
            }
        }
    }

    @Test func lightOriginMatchesTheSnappedEdgeOrCorner() throws {
        let frame = CGRect(x: -800, y: -600, width: 800, height: 600)
        for horizontal in [frame.minX, frame.midX, frame.maxX] {
            for vertical in [frame.minY, frame.midY, frame.maxY] {
                let point = CGPoint(x: horizontal, y: vertical)
                guard point != CGPoint(x: frame.midX, y: frame.midY) else { continue }
                let center = DialMenuPlacement.center(at: point, radius: 100, in: frame, pen: false)
                let snap = try #require(DialMenuPlacement.Snap(center: center, radius: 100, frame: frame))
                let origin = CGPoint(x: snap.isCorner ? -snap.reach : 0, y: -snap.reach)
                    .applying(CGAffineTransform(rotationAngle: snap.lightRotation.radians))
                #expect(abs(center.x + origin.x - point.x) < 0.001)
                #expect(abs(center.y - origin.y - point.y) < 0.001)
            }
        }
    }

    @Test func edgeLightFollowsOnlyTheSnappedAxis() {
        let frame = CGRect(x: -800, y: -600, width: 800, height: 600)
        func edges(_ x: CGFloat, _ y: CGFloat) -> Edge.Set? {
            let center = DialMenuPlacement.center(at: CGPoint(x: x, y: y), radius: 100, in: frame, pen: false)
            return DialMenuPlacement.Snap(center: center, radius: 100, frame: frame)?.edges
        }
        #expect(edges(-798, -300) == .leading)
        #expect(edges(-2, -300) == .trailing)
        #expect(edges(-400, -598) == .bottom)
        #expect(edges(-400, -2) == .top)
        #expect(edges(-400, -300) == nil)
        #expect(edges(-676, -300) == nil)
    }

    @Test func brightnessHUDUsesStableDisplayRouting() {
        let firstDisplay: CGDirectDisplayID = 41
        let secondDisplay: CGDirectDisplayID = 73

        #expect(DialMenuPlacement.shouldPositionBrightnessHUD(
            on: firstDisplay,
            lastPositionedOn: nil,
            continuing: false
        ))
        #expect(!DialMenuPlacement.shouldPositionBrightnessHUD(
            on: firstDisplay,
            lastPositionedOn: firstDisplay,
            continuing: true
        ))
        #expect(DialMenuPlacement.shouldPositionBrightnessHUD(
            on: secondDisplay,
            lastPositionedOn: firstDisplay,
            continuing: true
        ))
        #expect(!DialMenuPlacement.shouldPositionBrightnessHUD(
            on: nil,
            lastPositionedOn: firstDisplay,
            continuing: true
        ))
    }

    @Test func hudGeometryUsesNegativeVisibleFrameAndClampsToItsEdges() {
        let visibleFrame = CGRect(x: -1920, y: -1080, width: 1920, height: 1055)
        let size = CGSize(width: 224, height: 224)
        let target = DialMenuPlacement.hudTarget(in: visibleFrame, panelHeight: size.height, stageSize: 112)

        #expect(target == CGPoint(x: -960, y: -944))
        #expect(DialMenuPlacement.clampedOrigin(
            around: CGPoint(x: -2000, y: -1200),
            size: size,
            within: visibleFrame
        ) == CGPoint(x: -1920, y: -1080))
        #expect(DialMenuPlacement.clampedOrigin(
            around: CGPoint(x: 100, y: 100),
            size: size,
            within: visibleFrame
        ) == CGPoint(x: -224, y: -249))
    }

    @Test func hudPositionsAndCornerAttractionRespectTheVisibleDesktop() {
        let frame = CGRect(x: -1000, y: -200, width: 1000, height: 800)
        let cursor = CGPoint(x: -888, y: 488)
        func target(_ mode: HUDPosition) -> CGPoint {
            DialMenuPlacement.target(mode, in: frame, cursor: cursor, height: 200, stage: 100)
        }
        #expect(target(.center) == CGPoint(x: -500, y: 200))
        #expect(target(.bottom) == CGPoint(x: -500, y: -76))
        #expect(target(.cursor) == cursor)
        let origin = DialMenuPlacement.clampedOrigin(around: cursor, size: CGSize(width: 200, height: 200), within: frame)
        #expect(origin.x > frame.minX && origin.x < cursor.x - 100)
        #expect(origin.y > cursor.y - 100 && origin.y < frame.maxY - 200)
    }

    @Test func oversizedPanelPinsToTheVisibleFrameOrigin() {
        let visibleFrame = CGRect(x: -800, y: -300, width: 120, height: 80)

        #expect(DialMenuPlacement.clampedOrigin(
            around: CGPoint(x: -500, y: 100),
            size: CGSize(width: 224, height: 224),
            within: visibleFrame
        ) == visibleFrame.origin)
    }

    @Test func placementUsesTheContainingDisplayAndFallsBackAfterRemoval() {
        let main = DialMenuPlacement.Screen(
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055)
        )
        let external = DialMenuPlacement.Screen(
            frame: CGRect(x: -1280, y: -200, width: 1280, height: 1024),
            visibleFrame: CGRect(x: -1280, y: -200, width: 1280, height: 1000)
        )
        let anchor = CGPoint(x: -640, y: 400)

        #expect(DialMenuPlacement.visibleFrame(
            containing: anchor,
            screens: [main, external],
            fallback: main
        ) == external.visibleFrame)
        #expect(DialMenuPlacement.visibleFrame(
            containing: anchor,
            screens: [main],
            fallback: main
        ) == main.visibleFrame)
    }

    @Test func resizingKeepsThePlacementAnchorStable() {
        let visibleFrame = CGRect(x: 100, y: -500, width: 1000, height: 800)
        let anchor = CGPoint(x: 600, y: -100)
        let compactOrigin = DialMenuPlacement.clampedOrigin(
            around: anchor,
            size: CGSize(width: 200, height: 200),
            within: visibleFrame
        )
        let expandedOrigin = DialMenuPlacement.clampedOrigin(
            around: anchor,
            size: CGSize(width: 400, height: 400),
            within: visibleFrame
        )

        #expect(compactOrigin == CGPoint(x: 500, y: -200))
        #expect(expandedOrigin == CGPoint(x: 400, y: -300))
    }
}

@MainActor
struct DialMenuVisibilityTests {
    @Test func holdKeepsStageAliveAndExpandsInPlace() async throws {
        let router = ActionRouter()
        let controller = DialMenuController(router: router)
        controller.start()
        defer { controller.stop() }
        controller.showHUD(.gauge(.volume(level: 0.64, muted: false)))
        let before = try #require(controller.panelFrameForTesting)
        controller.setTestPresentationPoint(CGPoint(x: before.midX, y: before.midY))
        controller.buttonChanged(pressed: true)
        try await Task.sleep(for: .milliseconds(950))
        #expect(controller.isPanelVisibleForTesting)
        #expect(!controller.isCursorHidingForTesting)
        router.handle(.menuBegan)
        #expect(controller.hudForTesting == nil)
        #expect(controller.panelFrameForTesting == before)
        #expect(controller.isContentPresentedForTesting)
        controller.buttonChanged(pressed: false)
        router.handle(.menuCommitted)
        controller.showHUD(.steps(symbol: .keyboard, detents: .init(position: 7, count: 8)))
        try await Task.sleep(for: .milliseconds(250))
        #expect(controller.isPanelVisibleForTesting)
        router.handle(.cancelled)
        #expect(!controller.isPanelVisibleForTesting)
    }

    @Test func releasedHUDExpiresEvenAfterInterruptedDismissal() async throws {
        let controller = DialMenuController(router: ActionRouter())
        controller.start()
        defer { controller.stop() }
        controller.showHUD(.color(.init(.init(turns: 0.25))))
        controller.buttonChanged(pressed: true)
        controller.buttonChanged(pressed: false)
        try await Task.sleep(for: .milliseconds(1000))
        #expect(!controller.isPanelVisibleForTesting)
    }

    @Test func panelStaysVisibleUntilExitAnimationCompletes() async throws {
        let router = ActionRouter.shared
        let controller = DialMenuController.shared
        controller.start()

        router.handle(.menuCommitted)
        try await Task.sleep(for: .milliseconds(250))
        router.handle(.menuBegan)
        try await Task.sleep(for: .milliseconds(50))

        #expect(controller.isContentPresentedForTesting)
        #expect(controller.isPanelVisibleForTesting)

        router.handle(.menuCommitted)
        try await Task.sleep(for: .milliseconds(20))

        #expect(!controller.isContentPresentedForTesting)
        #expect(controller.isPanelVisibleForTesting)

        try await Task.sleep(for: .milliseconds(220))
        #expect(!controller.isPanelVisibleForTesting)
    }
}
