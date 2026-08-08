import Foundation

nonisolated enum DialMenuGeometry {
    static func angle(selectionPosition: Int, actionCount: Int) -> Double {
        guard actionCount > 0 else { return -90 }
        return -90 + Double(selectionPosition) * 360 / Double(actionCount)
    }
}
