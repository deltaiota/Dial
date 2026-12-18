@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

struct DialRingLayoutTests {
    private func layout(_ number: Int, count: Int = 16, mode: DialMenuRotationMode = .selectionFan) -> DialRingLayout {
        let index = ((number - 1) % count + count) % count
        return DialRingLayout(count: count, selectedIndex: index, position: number - 1, mode: mode)
    }

    private func worldDegrees(_ placement: DialRingLayout.Placement, in ring: DialRingLayout) -> Double {
        placement.degrees + (ring.mode == .selectionFan ? Double(ring.position) * 45 : 0)
    }

    private func normalizedDegrees(_ degrees: Double) -> Double {
        (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    }

    @Test(arguments: 9 ... 24)
    func sevenFullIconsStayCenteredAcrossWraps(count: Int) {
        for mode in DialMenuRotationMode.allCases {
            for number in -count * 3 ... count * 3 {
                let ring = layout(number, count: count, mode: mode)
                let expected = (-3 ... 3).map { (ring.selectedIndex + $0 + count) % count }
                #expect((0 ..< count).filter { ring.placement(for: $0)?.depth == 0 } == expected.sorted())
                for (slot, index) in expected.enumerated() {
                    let target = [-128.0, -90, -45, 0, 45, 90, 128][slot]
                    let angle = mode == .dialPan ? -target : target
                    #expect(ring.placement(for: index).map { normalizedDegrees($0.degrees) } == normalizedDegrees(angle))
                }
            }
        }
    }

    @Test(arguments: 9 ... 24)
    func spacingTapersBeforeTheFirstCompressedIcon(count: Int) throws {
        for mode in DialMenuRotationMode.allCases {
            let ring = layout(1, count: count, mode: mode)
            for sign in [-1, 1] {
                let angles = try (1 ... 4).map { step in
                    let placement = try #require(ring.placement(for: (count + sign * step) % count))
                    return abs(DialMenuGeometry.nearestEquivalentAngle(placement.degrees, relativeTo: 0))
                }
                let gaps = zip(angles.dropFirst(), angles).map(-)
                #expect(gaps[0] > gaps[1] && gaps[1] > gaps[2] && gaps[2] > 0)
            }
        }
    }

    @Test(arguments: [9, 10])
    func shortPortalsShowEveryIconOnce(count: Int) {
        for mode in DialMenuRotationMode.allCases {
            for number in -count ... count * 2 {
                let ring = layout(number, count: count, mode: mode)
                let placements = (0 ..< count).compactMap { ring.placement(for: $0) }
                let angles = placements.map { normalizedDegrees($0.degrees) }
                #expect(placements.count == count)
                #expect(Set(angles).count == count)
                #expect(placements.filter { $0.depth == 0 }.count == 7)
                #expect(placements.filter { $0.depth == 1 }.count == 2)
                #expect(placements.filter { $0.depth == 2 }.count == count - 9)
            }
        }
    }

    @Test(arguments: 9 ... 24)
    func compressedIconsStayDistinctAndProgressTowardTheOppositePole(count: Int) {
        for mode in DialMenuRotationMode.allCases {
            let ring = layout(count * 5 + 1, count: count, mode: mode)
            let placements = (0 ..< count).compactMap { ring.placement(for: $0) }
            let angles = placements.map { normalizedDegrees($0.degrees) }
            #expect(placements.count == min(count, 11))
            #expect(Set(angles).count == placements.count)
            #expect(Set(placements.filter { $0.depth == 1 }.map { abs(DialMenuGeometry.nearestEquivalentAngle($0.degrees, relativeTo: 0)) }) == [161])
            if count >= 10 {
                let deepest = placements.filter { $0.depth == 2 }.map { abs(DialMenuGeometry.nearestEquivalentAngle($0.degrees, relativeTo: 0)) }
                #expect(deepest.allSatisfy { $0 > 161 && $0 <= 180 })
                if count == 10 { #expect(deepest == [180]) }
            }
        }
    }

    @Test(arguments: 9 ... 24)
    func iconsNeverTakeTheLongWayAcrossSeamsOrLongTurns(count: Int) {
        for mode in DialMenuRotationMode.allCases {
            for number in -count * 4 ... count * 4 {
                let before = layout(number, count: count, mode: mode)
                let after = layout(number + 1, count: count, mode: mode)
                for index in 0 ..< count {
                    guard let a = before.placement(for: index), let b = after.placement(for: index) else { continue }
                    let movement = worldDegrees(b, in: after) - worldDegrees(a, in: before)
                    #expect((0 ... 45).contains(movement))
                }
            }
        }
    }

    @Test(arguments: 1 ... 8)
    func compactRingsWrapWithoutDuplicateSlots(count: Int) {
        for mode in DialMenuRotationMode.allCases {
            for number in -count * 3 ... count * 3 {
                let ring = layout(number, count: count, mode: mode)
                let items = (0 ..< ring.slots).compactMap { ring.item(at: $0) }
                #expect(items.count == count)
                #expect(Set(items) == Set(0 ..< count))
                #expect(!ring.hasPortal)
            }
        }
    }

    @MainActor @Test func adapterKeepsRotatingForwardAtNonMultipleOfEight() {
        let state = DialMenuVisibilityState()
        let choices = (1 ... 13).map { DialAdapterChoice(name: String($0), symbol: .pencil) }
        for index in [11, 12, 0, 1] { state.hud = .selector(items: choices, selectedIndex: index) }
        #expect(state.selectorPosition == 14)
        state.hud = .selector(items: choices, selectedIndex: 12)
        #expect(state.selectorPosition == 12)
        state.hud = nil
        state.hud = .selector(items: choices, selectedIndex: 0)
        #expect(state.selectorPosition == 0)
        state.hud = .selector(items: choices, selectedIndex: 12)
        #expect(state.selectorPosition == -1)
    }

    @Test func previewDoesNotResetTheRingAfterEightSteps() {
        for mode in DialMenuRotationMode.allCases {
            var state = DialMenuPreviewState(rotationMode: mode, actionCount: 17)
            for step in 1 ... 18 {
                state.advance(actionCount: 17)
                #expect(state.selectedIndex == step % 17)
                #expect(state.fanAngle + state.panAngle == Double(step * 45 - 90))
            }
        }
        let offset = DialMenuGeometry.iconOffset(index: 9, actionCount: 36, radius: 50)
        #expect(abs(offset.width - 50) < 0.001 && abs(offset.height) < 0.001)
    }
}
