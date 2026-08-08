import SwiftUI

struct DialMenuSegment: InsettableShape {
    var angle: Double
    var sweep: Double
    private var insetAmount: CGFloat = 0

    init(angle: Double, sweep: Double) {
        self.angle = angle
        self.sweep = sweep
    }

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(angle, sweep) }
        set {
            angle = newValue.first
            sweep = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        var path = Path()
        path.addArc(
            center: CGPoint(x: insetRect.midX, y: insetRect.midY),
            radius: min(insetRect.width, insetRect.height) / 2,
            startAngle: .degrees(angle - sweep / 2),
            endAngle: .degrees(angle + sweep / 2),
            clockwise: false
        )
        return path
    }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}
