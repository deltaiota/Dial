import Foundation

struct DialMenuPreviewState: Equatable {
    private(set) var selectedIndex: Int
    private(set) var selectionPosition: Int
    private(set) var rotationMode: DialMenuRotationMode
    private(set) var fanAngle: Double
    private(set) var panAngle: Double

    init(
        selectedIndex: Int = 0,
        selectionPosition: Int = 0,
        rotationMode: DialMenuRotationMode = .selectionFan,
        actionCount: Int
    ) {
        self.selectedIndex = selectedIndex
        self.selectionPosition = selectionPosition
        self.rotationMode = rotationMode
        self.fanAngle = DialMenuGeometry.fanAngle(
            selectionPosition: selectionPosition,
            actionCount: actionCount,
            mode: rotationMode
        )
        self.panAngle = DialMenuGeometry.panAngle(
            selectionPosition: selectionPosition,
            actionCount: actionCount,
            mode: rotationMode
        )
        normalizeSelection(actionCount: actionCount)
    }

    mutating func transition(to mode: DialMenuRotationMode, actionCount: Int) {
        normalizeSelection(actionCount: actionCount)
        rotationMode = mode

        let fanTarget = DialMenuGeometry.fanAngle(
            selectionPosition: selectionPosition,
            actionCount: actionCount,
            mode: mode
        )
        fanAngle = DialMenuGeometry.nearestEquivalentAngle(
            fanTarget,
            relativeTo: fanAngle
        )
        let panTarget = DialMenuGeometry.panAngle(
            selectionPosition: selectionPosition,
            actionCount: actionCount,
            mode: mode
        )
        panAngle = DialMenuGeometry.nearestEquivalentAngle(
            panTarget,
            relativeTo: panAngle
        )
    }

    mutating func switchMode(to mode: DialMenuRotationMode, actionCount: Int) {
        rotationMode = mode
        selectedIndex = 0
        selectionPosition = 0
        fanAngle = DialMenuGeometry.nearestEquivalentAngle(-90, relativeTo: fanAngle)
        panAngle = 0
        normalizeSelection(actionCount: actionCount)
    }

    mutating func select(index: Int, actionCount: Int) {
        guard actionCount > 0 else {
            selectedIndex = 0
            selectionPosition = 0
            return
        }

        let normalizedIndex = (index % actionCount + actionCount) % actionCount
        let cycle = (Double(selectionPosition - normalizedIndex) / Double(actionCount)).rounded()
        selectionPosition = normalizedIndex + Int(cycle) * actionCount
        selectedIndex = normalizedIndex

        let fanTarget = DialMenuGeometry.fanAngle(
            selectionPosition: selectionPosition,
            actionCount: actionCount,
            mode: rotationMode
        )
        fanAngle = DialMenuGeometry.nearestEquivalentAngle(fanTarget, relativeTo: fanAngle)
        let panTarget = DialMenuGeometry.panAngle(
            selectionPosition: selectionPosition,
            actionCount: actionCount,
            mode: rotationMode
        )
        panAngle = DialMenuGeometry.nearestEquivalentAngle(panTarget, relativeTo: panAngle)
    }

    mutating func advance(actionCount: Int) {
        guard actionCount > 0 else {
            selectedIndex = 0
            selectionPosition = 0
            return
        }

        selectionPosition += 1
        selectedIndex = (selectedIndex + 1) % actionCount

        switch rotationMode {
        case .selectionFan:
            fanAngle += DialMenuGeometry.stepAngle(actionCount: actionCount)
        case .dialPan:
            panAngle += DialMenuGeometry.stepAngle(actionCount: actionCount)
        }
    }

    mutating func normalizeSelection(actionCount: Int) {
        guard actionCount > 0 else {
            selectedIndex = 0
            selectionPosition = 0
            return
        }
        selectedIndex = (selectionPosition % actionCount + actionCount) % actionCount
    }
}
