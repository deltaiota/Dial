import Foundation

/// Logical indices wrap at the item count; the physical slots wrap independently at eight.
nonisolated struct DialRingLayout {
    static let capacity = 24
    static let maxSlots = 8

    let slots: Int
    let visible: Range<Int>
    let selectedIndex: Int
    let position: Int
    let mode: DialMenuRotationMode

    init(count: Int, selectedIndex: Int, position: Int, mode: DialMenuRotationMode) {
        self.slots = min(count, Self.maxSlots)
        self.selectedIndex = selectedIndex
        self.position = position
        self.mode = mode
        let length = count > slots ? slots - 1 : slots
        let first = min(max(0, selectedIndex - length / 2), count - length)
        self.visible = first ..< first + length
    }

    var hasPortal: Bool { visible.count < slots }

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
