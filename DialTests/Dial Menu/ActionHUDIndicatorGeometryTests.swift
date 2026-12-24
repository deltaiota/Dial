@testable import Dial
import Foundation
import SFSafeSymbols
import Testing

struct ActionHUDIndicatorGeometryTests {
    @Test func pullIsReversibleDampedAndStopsAtBounds() {
        let points = ActionDetents(position: 0, count: 12)
        let half = points.offset(fraction: 0.5, reduceMotion: false)
        let end = points.offset(fraction: 1, reduceMotion: false)
        #expect(half > 0 && half < end && end - half < half)
        #expect(end < points.degreesFromTop(at: 1) / 2)
        #expect(points.offset(fraction: -0.5, reduceMotion: false) == -half)
        #expect(points.offset(fraction: 0.8, reduceMotion: true) == 0)
        #expect(ActionDetents(position: 0, count: 1).offset(fraction: 0.8, reduceMotion: false) == 0)
        for index in [0, 11] {
            let bounded = ActionDetents(position: index, count: 12, wraps: false)
            let outward = index == 0 ? -0.9 : 0.9
            #expect(bounded.offset(fraction: outward, reduceMotion: false) == 0)
            #expect(bounded.offset(fraction: -outward, reduceMotion: false) != 0)
        }
    }

    @MainActor @Test func indicatorFollowsTheSignedStepAcrossTheSeamAndResetsOnShapeChange() {
        let state = DialMenuVisibilityState()
        state.hud = .steps(symbol: .keyboard, detents: .init(position: 0, count: 8))
        state.hud = .steps(symbol: .keyboard, detents: .init(position: 7, count: 8))
        #expect(state.selectorPosition == -1)
        state.detentDelta = -4
        state.hud = .steps(symbol: .keyboard, detents: .init(position: 3, count: 8))
        #expect(state.selectorPosition == -5)
        state.hud = .steps(symbol: .keyboard, detents: .init(position: 3, count: 8, wraps: false))
        #expect(state.selectorPosition == 3)
    }

    @Test func boundedPointsIncludeBothEndsWithoutClosingTheRing() {
        #expect(ActionHUDArcGeometry.degreesFromTop(at: 0.5) == 0)
        #expect(ActionDetents(position: 0, count: 1, wraps: false).degreesFromTop(at: 0) == 0)
        for count in 2 ... 36 {
            let bounded = ActionDetents(position: 0, count: count, wraps: false)
            #expect(bounded.degreesFromTop(at: 0) == -135)
            #expect(bounded.degreesFromTop(at: count - 1) == 135)
            let ring = ActionDetents(position: 0, count: count)
            #expect(ring.degreesFromTop(at: 0) == 0)
            #expect(abs(360 - ring.degreesFromTop(at: count - 1) - 360 / Double(count)) < 1e-10)
        }
    }

    @Test func markerClustersKeepTheClosestOnEachSideWithoutCoveringTheGap() {
        var before: [Double] = []
        var after: [Double] = []
        TimelineMarkers.forEach([0, 0.15, 0.16, 0.499, 0.5, 0.501, 0.8, 0.81, 1], progress: 0.5) { turn, played in
            if played { before.append(turn) } else { after.append(turn) }
        }
        let arc = ActionHUDArcGeometry(progress: 0.5)
        #expect(before == [arc.filledEnd, 0.16 * 0.75, 0])
        #expect(after == [arc.remainingStart, 0.8 * 0.75, 0.75])
    }

    @Test(arguments: [0.0, 1]) func exactMarkerUsesThePlayheadInsteadOfADot(progress: Double) {
        var dots: [Double] = []
        TimelineMarkers.forEach([0, 0, 1, 1], progress: progress) { turn, _ in dots.append(turn) }
        #expect(dots == [progress == 0 ? 0.75 : 0])
    }

    @Test(arguments: [0.0001, 0.01, 0.25, 0.5, 0.99, 0.9999, 1], [false, true])
    func roundCapsStaySeparated(_ progress: Double, half: Bool) {
        let arc = ActionHUDArcGeometry(progress: progress, half: half)
        #expect(arc.filledEnd > arc.start)
        #expect(arc.remainingStart <= 0.75)
        #expect(abs(arc.remainingStart - arc.filledEnd - ActionHUDArcGeometry.gap) < 1e-12)
        #expect(sin(.pi * (arc.remainingStart - arc.filledEnd)) > 0.06)
        #expect(arc.full == (progress == 1))
    }

    @Test func continuousEndpointDisksStayInsideTheSweep() {
        let empty = ActionHUDArcGeometry(progress: 0)
        #expect(empty.empty && empty.filledEnd == 0 && empty.remainingStart > 0)
        for half in [false, true] {
            let full = ActionHUDArcGeometry(progress: 1, half: half)
            #expect(full.full && full.remainingStart == 0.75)
            #expect(full.filledEnd < full.remainingStart)
        }
    }

    @Test(arguments: [-1.0, -0.0001, 0, 0.0001, 1])
    func bipolarNeutralHasNoEndpointDisk(_ value: Double) {
        let left = ActionHUDArcGeometry(progress: -value, half: true)
        let right = ActionHUDArcGeometry(progress: value, half: true)
        #expect(left.empty == (value >= 0))
        #expect(right.empty == (value <= 0))
        for half in [left, right] where half.empty {
            #expect(half.start == half.remainingStart)
            #expect(half.start > 0.375)
        }
    }
}
