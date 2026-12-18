import Foundation

/// Logical indices wrap at the item count; the physical slots wrap independently at eight.
nonisolated struct DialRingLayout {
    static let capacity = 24
    static let maxSlots = 8

    let count: Int
    let slots: Int
    let selectedIndex: Int
    let position: Int
    let mode: DialMenuRotationMode

    init(count: Int, selectedIndex: Int, position: Int, mode: DialMenuRotationMode) {
        self.count = count
        self.slots = min(count, Self.maxSlots)
        self.selectedIndex = selectedIndex
        self.position = position
        self.mode = mode
    }

    var hasPortal: Bool { count > Self.maxSlots }

    struct Placement {
        let degrees: Double
        let compression: Double
        let pull: Double

        var isCompressed: Bool { compression > 0 }
        var radialScale: Double { (1 - 0.22 * compression) * (1 - pull) * (1 - pull) }
        var tangentialScale: Double { (1 - 0.22 * compression) * (1 - pull * pull) }
    }

    func placement(for index: Int, at progress: Double? = nil) -> Placement? {
        guard hasPortal else { return nil }
        let progress = progress ?? Double(position)
        let unwrappedIndex = Self.nearestPosition(index: index, count: count, relativeTo: Int(progress.rounded()))
        let offset = Double(unwrappedIndex) - progress
        let steps = abs(offset)
        guard steps < 4.5 else { return nil }

        // Match the slope at each slot. The two outer paths meet halfway through a step.
        let distance: Double
        if steps <= 2 {
            distance = steps * 45
        } else if steps <= 3 {
            let t = steps - 2
            distance = steps * 45 - 7 * t * t
        } else if steps <= 4 {
            let t = steps - 3
            distance = 128 + 31 * t + 2 * t * t
        } else {
            let t = steps - 4
            distance = 161 + 35 * t + 6 * t * t
        }
        let laps = (unwrappedIndex - index) / count
        let degrees = (offset < 0 ? -distance : distance) - Double(laps) * 360
        return Placement(
            degrees: mode == .dialPan ? -degrees : degrees,
            compression: min(1, max(0, steps - 3)),
            pull: max(0, (steps - 4) * 2)
        )
    }

    func item(at slot: Int) -> Int? {
        guard !hasPortal, slots > 0 else { return nil }
        let logical = mode == .dialPan ? -slot : slot
        return ((logical - position + selectedIndex) % slots + slots) % slots
    }

    static func nearestPosition(index: Int, count: Int, relativeTo position: Int) -> Int {
        let previous = (position % count + count) % count
        let forward = (index - previous + count) % count
        return position + (forward <= count / 2 ? forward : forward - count)
    }
}
