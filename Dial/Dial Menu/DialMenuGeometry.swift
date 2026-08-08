import Foundation

nonisolated enum DialMenuGeometry {
    static func angle(selectionPosition: Int, actionCount: Int) -> Double {
        guard actionCount > 0 else { return -90 }
        return -90 + Double(selectionPosition) * 360 / Double(actionCount)
    }

    static func iconOffset(index: Int, actionCount: Int, radius: CGFloat) -> CGSize {
        let radians = angle(selectionPosition: index, actionCount: actionCount) * .pi / 180
        return CGSize(width: cos(radians) * radius, height: sin(radians) * radius)
    }
}
