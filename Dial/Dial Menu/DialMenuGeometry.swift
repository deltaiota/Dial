import CoreGraphics
import Foundation

nonisolated enum DialMenuGeometry {
    static func stepAngle(actionCount: Int) -> Double {
        360 / Double(min(max(actionCount, 1), DialRingLayout.maxSlots))
    }

    static func detentOffset(fraction: Double, count: Int, reduceMotion: Bool, wraps: Bool = true) -> Double {
        guard !reduceMotion, count > 1, fraction != 0 else { return 0 }
        let spacing = wraps ? 360 / Double(count) : 270 / Double(count - 1)
        let limit = min(4.5, spacing * 0.12)
        return limit * (2 * fraction / (1 + abs(fraction)))
    }

    static func selectionSweep(count: Int) -> Double {
        count == 1 ? 240 : stepAngle(actionCount: count)
    }

    static func angle(selectionPosition: Int, actionCount: Int) -> Double {
        guard actionCount > 0 else { return -90 }
        return -90 + Double(selectionPosition) * stepAngle(actionCount: actionCount)
    }

    static func fanAngle(
        selectionPosition: Int,
        actionCount: Int,
        mode: DialMenuRotationMode
    ) -> Double {
        mode == .selectionFan
            ? angle(selectionPosition: selectionPosition, actionCount: actionCount)
            : -90
    }

    static func panAngle(
        selectionPosition: Int,
        actionCount: Int,
        mode: DialMenuRotationMode
    ) -> Double {
        mode == .dialPan
            ? Double(selectionPosition) * stepAngle(actionCount: actionCount)
            : 0
    }

    static func iconAngle(
        index: Int,
        actionCount: Int,
        mode: DialMenuRotationMode
    ) -> Double {
        guard actionCount > 0 else { return -90 }
        let direction = mode == .dialPan ? -1.0 : 1.0
        return -90 + direction * Double(index) * 360 / Double(actionCount)
    }

    static func iconOffset(
        index: Int,
        actionCount: Int,
        radius: CGFloat,
        mode: DialMenuRotationMode = .selectionFan
    ) -> CGSize {
        let radians = iconAngle(index: index, actionCount: actionCount, mode: mode) * .pi / 180
        return CGSize(width: cos(radians) * radius, height: sin(radians) * radius)
    }

    static func nearestEquivalentAngle(_ target: Double, relativeTo reference: Double) -> Double {
        target + ((reference - target) / 360).rounded() * 360
    }

    static func selectionBand(
        outerRadius: CGFloat,
        ringThickness: CGFloat,
        edgePadding: CGFloat
    ) -> (centerlineRadius: CGFloat, lineWidth: CGFloat) {
        let thickness = min(max(0, ringThickness), max(0, outerRadius))
        let padding = min(max(0, edgePadding), thickness / 2)
        return (
            centerlineRadius: max(0, outerRadius - thickness / 2),
            lineWidth: max(0, thickness - padding * 2)
        )
    }
}
