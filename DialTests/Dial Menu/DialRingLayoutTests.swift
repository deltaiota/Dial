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

    private func clockwise(_ ring: DialRingLayout) -> [Int?] {
        let direction = ring.mode == .dialPan ? -1 : 1
        let first = (ring.position * direction % ring.slots + ring.slots) % ring.slots
        return (0 ..< ring.slots).map { ring.item(at: (first + $0) % ring.slots).map { $0 + 1 } }
    }

    @Test func portalStaysAtTheBoundaryUntilBothSidesFit() {
        #expect(clockwise(layout(2)) == [2, 3, 4, 5, 6, 7, nil, 1])
        #expect(clockwise(layout(15)) == [15, 16, nil, 10, 11, 12, 13, 14])
        for number in 1 ... 4 {
            let ring = layout(number)
            #expect(ring.item(at: 7) == nil)
            #expect(ring.visible == 0 ..< 7)
        }
        #expect(layout(5).item(at: 0) == nil)
    }

    @Test func portalCompressesTwoNeighborsOnEachSideWithoutMovingOtherIcons() {
        for mode in DialMenuRotationMode.allCases {
            let ring = layout(10, mode: mode)
            let next = layout(11, mode: mode)
            #expect((0 ..< 16).map { ring.placement(for: $0)?.depth } == [nil, nil, nil, nil, 2, 1, 0, 0, 0, 0, 0, 0, 0, 1, 2, nil])
            for index in 0 ..< 16 {
                guard let a = ring.placement(for: index), let b = next.placement(for: index) else { continue }
                let movement = b.degrees - a.degrees + (mode == .selectionFan ? 45 : 0)
                #expect(abs(movement) <= 45)
                if mode == .selectionFan, a.depth == 0, b.depth == 0 { #expect(movement == 0) }
            }
        }
    }

    @Test(arguments: 9 ... 24)
    func previewIconsRemainDistinctAtBothEnds(count: Int) {
        for number in 1 ... count {
            let ring = layout(number, count: count)
            let icons = (0 ..< count).compactMap { ring.placement(for: $0) }
            #expect(icons.filter { $0.depth == 0 }.count == 7)
            #expect(Set(icons.map { ($0.degrees + 360).truncatingRemainder(dividingBy: 360) }).count == min(count, 11))
        }
    }

    @Test func portalSwapsOnlyTheFarthestItems() {
        let before = layout(10)
        let after = layout(11)
        #expect(clockwise(before) == [10, 11, 12, 13, nil, 7, 8, 9])
        #expect(clockwise(after) == [11, 12, 13, 14, nil, 8, 9, 10])
        #expect(clockwise(layout(10, mode: .dialPan)) == [10, 9, 8, 7, nil, 13, 12, 11])
        #expect(clockwise(layout(11, mode: .dialPan)) == [11, 10, 9, 8, nil, 14, 13, 12])
        for slot in 0 ..< 8 where before.item(at: slot) != nil && after.item(at: slot) != nil {
            #expect(before.item(at: slot) == after.item(at: slot))
        }
    }

    @Test(arguments: 1 ... 24)
    func wrapPreservesTheActiveSlotAndAUniqueWindow(count: Int) {
        for mode in DialMenuRotationMode.allCases {
            for number in -count ... 2 * count {
                let ring = layout(number, count: count, mode: mode)
                let slots = clockwise(ring)
                #expect(slots[0] == ring.selectedIndex + 1)
                #expect(slots.count == min(count, 8))
                #expect(slots.compactMap { $0 }.sorted() == ring.visible.map { $0 + 1 })
                #expect(ring.hasPortal == (count > 8))
                if count > 8 {
                    #expect(slots.firstIndex(of: nil) == Int(ring.portalOffset / 45))
                    #expect(slots[mode == .dialPan ? 7 : 1] == (ring.selectedIndex == count - 1 ? nil : ring.selectedIndex + 2))
                }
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
