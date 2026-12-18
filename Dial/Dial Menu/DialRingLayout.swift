import Foundation

/// Logical indices wrap at the item count; the physical slots wrap independently at eight.
nonisolated struct DialRingLayout {
    static let capacity = 24
    static let maxSlots = 8

    let count: Int
    let slots: Int
    let visible: Range<Int>
    let selectedIndex: Int
    let position: Int
    let mode: DialMenuRotationMode

    init(count: Int, selectedIndex: Int, position: Int, mode: DialMenuRotationMode) {
        self.count = count
        self.slots = min(count, Self.maxSlots)
        self.selectedIndex = selectedIndex
        self.position = position
        self.mode = mode
        let length = count > slots ? slots - 1 : slots
        let first = min(max(0, selectedIndex - length / 2), count - length)
        self.visible = first ..< first + length
    }

    var hasPortal: Bool { visible.count < slots }

    struct Placement {
        let degrees: Double
        let depth: Int
        var seam: Int = 0
    }

    /// Map the hidden interval onto the spare slot from both ends. Even when
    /// there are only two or three hidden items, no icon is shown twice.
    func placement(for index: Int) -> Placement? {
        let direction = mode == .dialPan ? -1.0 : 1.0
        if visible.contains(index) {
            return Placement(degrees: direction * Double(index - selectedIndex) * 360 / Double(slots), depth: 0)
        }
        let hidden = count - visible.count
        let offset = (index - visible.upperBound + count) % count
        let depth = min(offset, hidden - 1 - offset) + 1
        guard depth <= 2 else { return nil }
        let distance = offset == hidden - 1 - offset ? 0.0 : (depth == 1 ? 19.0 : 6.0)
        // Keep the leading edge on the negative turn so an icon entering or
        // leaving the window travels a few degrees, never the long way around.
        let leading = offset >= hidden / 2
        let center = Double(visible.upperBound - selectedIndex) * 45
        return Placement(
            degrees: direction * (center + (leading ? distance - 360 : -distance)), depth: depth,
            seam: leading && index >= visible.upperBound ? -1 : !leading && index < visible.lowerBound ? 1 : 0
        )
    }

    func item(at slot: Int) -> Int? {
        let logical = mode == .dialPan ? -slot : slot
        let firstPosition = position - selectedIndex + visible.lowerBound
        let distance = ((logical - firstPosition) % slots + slots) % slots
        return distance < visible.count ? visible.lowerBound + distance : nil
    }

    /// Relative to the fan, independent of the number of completed turns.
    var portalOffset: Double {
        let distance = visible.upperBound - selectedIndex
        return Double(mode == .dialPan ? slots - distance : distance) * 360 / Double(slots)
    }

    static func nearestPosition(index: Int, count: Int, relativeTo position: Int) -> Int {
        let previous = (position % count + count) % count
        let forward = (index - previous + count) % count
        return position + (forward <= count / 2 ? forward : forward - count)
    }
}
