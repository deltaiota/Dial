import SwiftUI

struct ActionTrack: View {
    let hud: ActionHUD
    let size: CGFloat
    let accent: AnyShapeStyle
    @Environment(\.colorSchemeContrast) private var contrast

    private var track: Color { .primary.opacity(contrast == .increased ? 0.32 : 0.15) }

    var body: some View {
        indicator
            .frame(width: size * 0.81, height: size * 0.81)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var indicator: some View {
        switch hud {
        case let .gauge(gauge):
            if gauge.bipolar {
                BipolarArc(progress: Double(gauge.value), track: track, fill: accent)
            } else {
                ActionHubArc(
                    progress: Double(gauge.value),
                    track: track,
                    fill: gauge.muted ? AnyShapeStyle(Color.secondary) : accent
                )
            }
        case let .timeline(progress, _, markers, _):
            TimelineArc(progress: progress, markers: markers, track: track, fill: accent)
        case let .playback(state):
            ActionHubArc(progress: state.position / state.duration, track: track, fill: accent)
        case let .steps(_, detents):
            ActionHubSteps(detents: detents, track: track, fill: accent)
        case .color, .selector, .symbol, .readout, .mediaNotice:
            EmptyView()
        }
    }
}

private struct TimelineArc: View {
    let progress: Double
    let markers: [Double]
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        Canvas { context, size in
            let radius = size.width / 2
            let center = CGPoint(x: radius, y: radius)
            func angle(_ fraction: Double) -> Angle { .degrees(135 + 270 * fraction) }
            func point(_ fraction: Double, scale: Double) -> CGPoint {
                let radians = angle(fraction).radians
                return .init(x: radius * (1 + scale * cos(radians)), y: radius * (1 + scale * sin(radians)))
            }
            func arc(_ fraction: Double) -> Path {
                Path { path in
                    path.addArc(center: center, radius: radius, startAngle: angle(0), endAngle: angle(fraction), clockwise: false)
                }
            }
            let stroke = StrokeStyle(lineWidth: radius * 0.085, lineCap: .round)
            context.stroke(arc(1), with: .color(track), style: stroke)
            if progress > 0 { context.stroke(arc(progress), with: .style(fill), style: stroke) }
            var ticks = Path()
            for marker in markers {
                ticks.move(to: point(marker, scale: 1.09))
                ticks.addLine(to: point(marker, scale: 1.16))
            }
            context.stroke(ticks, with: .color(.primary.opacity(0.8)), style: .init(lineWidth: max(1.5, radius * 0.035), lineCap: .round))
            let position = point(progress, scale: 1)
            let dot = Path(ellipseIn: CGRect(origin: position, size: .zero).insetBy(dx: -radius * 0.1, dy: -radius * 0.1))
            context.fill(dot, with: .style(fill))
            context.stroke(dot, with: .color(.primary), lineWidth: 1.5)
        }
        .transaction { $0.animation = nil }
    }
}

private struct BipolarArc: View {
    let progress: Double
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        GeometryReader { geometry in
            let diameter = geometry.size.width
            let stroke = StrokeStyle(lineWidth: diameter * 0.06, lineCap: .round)
            let zero = 0.375
            let end = zero * (1 + progress)
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(track, style: stroke)
                if progress != 0 {
                    Circle().trim(from: min(zero, end), to: max(zero, end)).stroke(fill, style: stroke)
                }
            }
            .rotationEffect(.degrees(135))
            .overlay(alignment: .top) {
                Capsule()
                    .fill(.primary)
                    .frame(width: max(2, diameter * 0.025), height: diameter * 0.13)
                    .offset(y: -diameter * 0.065)
            }
            .transaction { $0.animation = nil }
        }
    }
}

private struct ActionHubArc: View {
    let progress: Double
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        GeometryReader { geometry in
            let diameter = geometry.size.width
            let stroke = StrokeStyle(lineWidth: diameter * 0.06, lineCap: .round)
            let end = 0.75 * min(1, max(0, progress))
            // Leave a clear break between the two round caps, including near the upper bound.
            let start = end > 0 ? end + 0.028 : 0
            ZStack {
                if start < 0.75 {
                    Circle().trim(from: start, to: 0.75).stroke(track, style: stroke)
                }
                if end > 0 {
                    Circle().trim(from: 0, to: end).stroke(fill, style: stroke)
                }
            }
            .rotationEffect(.degrees(135))
        }
    }
}

private struct ActionHubSteps: View {
    let detents: ActionDetents
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        GeometryReader { geometry in
            let diameter = geometry.size.width
            let dot = diameter * min(0.072, .pi * 0.56 / CGFloat(detents.count))
            let radius = diameter / 2
            ZStack {
                ForEach(0 ..< detents.count, id: \.self) { index in
                    let selected = index == detents.position
                    let side = selected ? dot * 1.55 : dot
                    Circle()
                        .fill(selected ? fill : AnyShapeStyle(track))
                        .frame(width: side, height: side)
                        .offset(DialMenuGeometry.iconOffset(index: index, actionCount: detents.count, radius: radius))
                }
            }
            .frame(width: diameter, height: diameter)
        }
    }
}
