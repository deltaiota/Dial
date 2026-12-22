import SwiftUI

struct DialMenuSegment: Shape {
    var angle: Double
    var sweep: Double
    var ringThickness: CGFloat
    var edgePadding: CGFloat
    var tangentialPadding: CGFloat
    var cornerRadius: CGFloat
    var buttonProgress: CGFloat = 0

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(sweep, buttonProgress) }
        set { (sweep, buttonProgress) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let band = DialMenuGeometry.selectionBand(
            outerRadius: min(rect.width, rect.height) / 2,
            ringThickness: ringThickness,
            edgePadding: edgePadding
        )
        guard band.lineWidth > 0, band.centerlineRadius > 0 else { return Path() }

        let outerRadius = band.centerlineRadius + band.lineWidth / 2
        let innerRadius = band.centerlineRadius - band.lineWidth / 2
        guard innerRadius > 0 else { return Path() }

        let spacingInset = tangentialPadding / band.centerlineRadius * 180 / .pi
        let start = angle - sweep / 2 + spacingInset
        let end = angle + sweep / 2 - spacingInset
        let availableSweep = CGFloat(max(0, end - start) * .pi / 180)
        let radius = min(
            max(0, cornerRadius),
            band.lineWidth / 2,
            innerRadius * availableSweep / 4
        )
        let outerCornerAngle = radius / outerRadius * 180 / .pi
        let innerCornerAngle = radius / innerRadius * 180 / .pi
        let center = CGPoint(x: rect.midX, y: rect.midY)

        func point(radius: CGFloat, angle: Double) -> CGPoint {
            let radians = angle * .pi / 180
            return CGPoint(
                x: center.x + cos(radians) * radius,
                y: center.y + sin(radians) * radius
            )
        }

        let icon = point(radius: band.centerlineRadius, angle: angle)
        let buttonRadius = band.lineWidth / 2
        func disk(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: icon.x - radius, y: icon.y - radius, width: radius * 2, height: radius * 2))
        }
        if buttonProgress >= 1 { return disk(buttonRadius) }

        var path = Path()
        path.move(to: point(radius: outerRadius, angle: start + outerCornerAngle))
        path.addArc(
            center: center,
            radius: outerRadius,
            startAngle: .degrees(start + outerCornerAngle),
            endAngle: .degrees(end - outerCornerAngle),
            clockwise: false
        )
        path.addQuadCurve(
            to: point(radius: outerRadius - radius, angle: end),
            control: point(radius: outerRadius, angle: end)
        )
        path.addLine(to: point(radius: innerRadius + radius, angle: end))
        path.addQuadCurve(
            to: point(radius: innerRadius, angle: end - innerCornerAngle),
            control: point(radius: innerRadius, angle: end)
        )
        path.addArc(
            center: center,
            radius: innerRadius,
            startAngle: .degrees(end - innerCornerAngle),
            endAngle: .degrees(start + innerCornerAngle),
            clockwise: true
        )
        path.addQuadCurve(
            to: point(radius: innerRadius + radius, angle: start),
            control: point(radius: innerRadius, angle: start)
        )
        path.addLine(to: point(radius: outerRadius - radius, angle: start))
        path.addQuadCurve(
            to: point(radius: outerRadius, angle: start + outerCornerAngle),
            control: point(radius: outerRadius, angle: start)
        )
        path.closeSubpath()
        guard buttonProgress > 0 else { return path }
        let corner = point(radius: outerRadius, angle: end)
        let reach = hypot(corner.x - icon.x, corner.y - icon.y)
        return path.intersection(disk(buttonRadius + (reach - buttonRadius) * (1 - buttonProgress)))
    }
}
