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
        let depth: Int
    }

    /// Keep seven full-size neighbors around the selection. The two nearest
    /// hidden neighbors on either side fold into the unused opposite slot.
    func placement(for index: Int) -> Placement? {
        guard hasPortal else { return nil }
        let unwrappedIndex = Self.nearestPosition(index: index, count: count, relativeTo: position)
        let offset = unwrappedIndex - position
        let steps = abs(offset)
        let distance: Double
        switch steps {
        case 0 ... 2: distance = Double(steps) * 45
        case 3: distance = 128
        case 4: distance = 161
        case 5: distance = steps * 2 == count ? 180 : 174
        default: return nil
        }
        // A logical lap crosses the portal once, even when the item count isn't a multiple of eight.
        let laps = (unwrappedIndex - index) / count
        let degrees = Double(offset.signum()) * distance - Double(laps) * 360
        return Placement(degrees: mode == .dialPan ? -degrees : degrees, depth: max(0, steps - 3))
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
