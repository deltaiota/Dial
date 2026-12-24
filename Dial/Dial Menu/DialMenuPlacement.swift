import CoreGraphics
import Defaults

nonisolated enum HUDPosition: String, Defaults.Serializable {
    case bottom, center, cursor
}

nonisolated enum DialMenuPlacement {
    struct Screen: Equatable, Sendable {
        let frame: CGRect
        let visibleFrame: CGRect
    }

    static func shouldPositionBrightnessHUD(
        on displayID: CGDirectDisplayID?,
        lastPositionedOn positionedDisplayID: CGDirectDisplayID?,
        continuing: Bool
    ) -> Bool {
        guard let displayID else { return false }
        return !continuing || displayID != positionedDisplayID
    }

    static func visibleFrame(
        containing target: CGPoint,
        screens: [Screen],
        fallback: Screen?
    ) -> CGRect? {
        screens.first { $0.frame.contains(target) }?.visibleFrame
            ?? fallback?.visibleFrame
            ?? screens.first?.visibleFrame
    }

    static func hudTarget(in visibleFrame: CGRect, panelHeight: CGFloat, stageSize: CGFloat) -> CGPoint {
        // Reserve the full menu footprint so expanding never pushes the stage upward.
        let centerY = visibleFrame.minY + max(panelHeight / 2, stageSize / 2 + 48) + 24
        return CGPoint(x: visibleFrame.midX, y: centerY)
    }

    static func target(_ position: HUDPosition, in frame: CGRect, cursor: CGPoint, height: CGFloat, stage: CGFloat) -> CGPoint {
        switch position {
        case .bottom: hudTarget(in: frame, panelHeight: height, stageSize: stage)
        case .center: CGPoint(x: frame.midX, y: frame.midY)
        case .cursor: cursor
        }
    }

    static func center(at point: CGPoint, radius: CGFloat, in frame: CGRect, pen: Bool) -> CGPoint {
        let half = radius + DialMenuLayout.shadowPadding
        let size = CGSize(width: half * 2, height: half * 2)
        var target = point
        if pen {
            let distance = radius + 38
            let dx = point.x < frame.midX ? distance : -distance
            target.x += dx
            target.y += point.y < frame.midY ? distance / 2 : -distance / 2
        }
        let origin = clampedOrigin(around: target, size: size, within: frame)
        return CGPoint(x: origin.x + half, y: origin.y + half)
    }

    static func clampedOrigin(around target: CGPoint, size: CGSize, within visibleFrame: CGRect) -> CGPoint {
        let proposed = CGPoint(x: target.x - size.width / 2, y: target.y - size.height / 2)
        return CGPoint(
            x: clamped(proposed.x, length: size.width, minimum: visibleFrame.minX, maximum: visibleFrame.maxX),
            y: clamped(proposed.y, length: size.height, minimum: visibleFrame.minY, maximum: visibleFrame.maxY)
        )
    }

    private static func clamped(
        _ proposed: CGFloat,
        length: CGFloat,
        minimum: CGFloat,
        maximum: CGFloat
    ) -> CGFloat {
        let latestOrigin = maximum - max(0, length)
        guard latestOrigin >= minimum else { return minimum }
        let distance = min(proposed - minimum, latestOrigin - proposed)
        let range = min(24, (latestOrigin - minimum) / 2)
        guard range > 0 else { return minimum }
        guard distance < range else { return proposed }
        // Blend into the edge with zero slope at contact and unit slope at the free end.
        let t = max(0, distance / range)
        let inset = range * t * t * (2 - t)
        return proposed - minimum < latestOrigin - proposed ? minimum + inset : latestOrigin - inset
    }
}
