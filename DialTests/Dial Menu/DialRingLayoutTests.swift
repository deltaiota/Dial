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
                #expect((0 ..< count).filter { ring.placement(for: $0)?.isCompressed == false } == expected.sorted())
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

    @Test(arguments: 9 ... 24)
    func portalLeavesCenterEmptyWithoutMovingItsNeighbors(count: Int) {
        for mode in DialMenuRotationMode.allCases {
            for number in -count ... count * 2 {
                let ring = layout(number, count: count, mode: mode)
                let placements = (0 ..< count).compactMap { ring.placement(for: $0) }
                let folded = placements.filter(\.isCompressed).map { normalizedDegrees($0.degrees) }
                #expect(placements.count == 9)
                #expect(folded.sorted() == [161, 199])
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

    @Test(arguments: [9, 10, 18, 24])
    func portalSwallowsBeforeItReleasesAcrossEitherSeam(count: Int) throws {
        for mode in DialMenuRotationMode.allCases {
            for direction in [-1, 1] {
                let ring = layout(1, count: count, mode: mode)
                let outgoing = (count - 4 * direction) % count
                let incoming = (count + 5 * direction) % count
                let halfway = 0.5 * Double(direction)
                #expect(ring.placement(for: outgoing, at: halfway) == nil)
                #expect(ring.placement(for: incoming, at: halfway) == nil)
                var previous = try #require(ring.placement(for: outgoing))
                for frame in 1 ..< 10 {
                    let t = Double(frame * direction) / 20
                    let retiring = try #require(ring.placement(for: outgoing, at: t))
                    let emerging = try #require(ring.placement(for: incoming, at: Double(direction) - t))
                    #expect(retiring.radialScale < previous.radialScale)
                    #expect(retiring.radialScale < retiring.tangentialScale)
                    #expect(abs(retiring.radialScale - emerging.radialScale) < 1e-10)
                    #expect(abs(retiring.degrees - previous.degrees) < 3)
                    if count > 9 {
                        #expect(ring.placement(for: incoming, at: t) == nil)
                        #expect(ring.placement(for: outgoing, at: Double(direction) - t) == nil)
                    }
                    previous = retiring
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
