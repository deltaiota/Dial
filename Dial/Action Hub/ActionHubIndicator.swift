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

struct ActionHubArcGeometry {
    // Fractions of a turn. Reserve both round caps plus a visible break.
    static let gap = 0.026
    static let zeroInset = 0.02
    static let end = 0.75
    let start: Double
    let filledEnd: Double
    let remainingStart: Double
    let empty: Bool
    let full: Bool

    init(progress: Double, half: Bool = false) {
        self.start = half ? Self.end / 2 + Self.zeroInset : 0
        self.empty = progress <= 0
        self.full = progress >= 1
        let available = Self.end - start - Self.gap
        self.filledEnd = start + available * min(1, max(0, progress))
        if half, empty {
            self.remainingStart = start
        } else {
            self.remainingStart = full ? Self.end : filledEnd + Self.gap
        }
    }
}

private struct BipolarArc: View {
    let progress: Double
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        GeometryReader { proxy in
            let diameter = proxy.size.width
            ZStack {
                ActionHubArc(progress: -progress, track: track, fill: fill, half: true)
                    .scaleEffect(x: -1, y: 1)
                ActionHubArc(progress: progress, track: track, fill: fill, half: true)
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(fill)
                    .frame(width: max(1.5, diameter * 0.018), height: diameter * 0.12)
                    .offset(y: -diameter * 0.06)
            }
        }
    }
}

private struct ActionHubArc: View {
    let progress: Double
    let track: Color
    let fill: AnyShapeStyle
    var half = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let arc = ActionHubArcGeometry(progress: progress, half: half)
        let fade: Animation = reduceMotion ? .linear(duration: 0.1) : .smooth(duration: 0.16)
        ZStack {
            ArcSegment(start: arc.remainingStart, end: ActionHubArcGeometry.end)
                .fill(track)
            ArcSegment(start: ActionHubArcGeometry.end, end: ActionHubArcGeometry.end)
                .fill(fill)
                .opacity(arc.full ? 1 : 0)
                .animation(arc.full ? fade : nil, value: arc.full)
            if !half {
                ArcSegment(start: 0, end: 0)
                    .fill(track)
                    .opacity(arc.empty ? 1 : 0)
                    .animation(arc.empty ? fade : nil, value: arc.empty)
            }
            ArcSegment(start: arc.start, end: arc.filledEnd)
                .fill(fill)
                .opacity(arc.empty ? 0 : 1)
                .animation(arc.empty && !half ? fade : nil, value: arc.empty)
        }
    }

    /// Geometry tracks each report immediately. Only the endpoint color fades.
    private struct ArcSegment: Shape {
        let start: Double
        let end: Double

        func path(in rect: CGRect) -> Path {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let radius = rect.width / 2
            let width = rect.width * 0.06
            let angle = Angle.degrees(135 + 360 * start)
            if start >= end {
                let point = CGPoint(x: center.x + radius * cos(angle.radians), y: center.y + radius * sin(angle.radians))
                return Path(ellipseIn: CGRect(origin: point, size: .zero).insetBy(dx: -width / 2, dy: -width / 2))
            }
            var path = Path()
            path.addArc(center: center, radius: radius, startAngle: angle, endAngle: .degrees(135 + 360 * end), clockwise: false)
            return path.strokedPath(.init(lineWidth: width, lineCap: .round))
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
