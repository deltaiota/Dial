import SwiftUI

struct DialMenuSegment: Shape {
    var angle: Double
    var sweep: Double = 45

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: center)
        path.addArc(
            center: center,
            radius: max(rect.width, rect.height),
            startAngle: .degrees(angle - sweep / 2),
            endAngle: .degrees(angle + sweep / 2),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}
