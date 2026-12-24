import SwiftUI

struct ActionTrack: View {
    let hud: ActionHUD
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            let progress = Double(gauge.value)
            InterpolatedGauge(progress: progress) { progress in
                switch gauge.style {
                case .bipolar:
                    BipolarArc(progress: progress, track: track, fill: accent)
                case .position:
                    PositionArc(progress: progress, track: track, fill: accent)
                case .progress, .remaining:
                    let remaining = gauge.style == .remaining
                    ActionHUDArc(
                        progress: remaining ? 1 - progress : progress,
                        track: track,
                        fill: gauge.muted ? AnyShapeStyle(Color.secondary) : accent
                    )
                    .scaleEffect(x: remaining ? -1 : 1, y: 1)
                }
            }
            .id(gauge.style)
            .animation(reduceMotion ? nil : .smooth(duration: 0.1), value: progress)
        case let .rotation(_, degrees, _):
            RotationDial(track: track, fill: accent)
                .rotationEffect(.degrees(degrees.truncatingRemainder(dividingBy: 360)))
                .transaction { $0.animation = nil }
        case let .timeline(progress, _, markers, _, _):
            TimelineArc(progress: progress, markers: markers, track: track, fill: accent)
        case let .playback(state):
            ActionHUDArc(progress: state.position / state.duration, track: track, fill: accent)
        case let .steps(_, detents):
            ActionHUDSteps(detents: detents, track: track, fill: accent)
        case .color, .selector, .symbol, .readout, .mediaNotice:
            EmptyView()
        }
    }
}

private struct InterpolatedGauge<Content: View>: View, @MainActor Animatable {
    var progress: Double
    @ViewBuilder let content: (Double) -> Content

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View { content(progress) }
}

private struct TimelineArc: View {
    let progress: Double
    let markers: [Double]
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        ActionHUDArc(progress: progress, track: track, fill: fill)
            .overlay {
                Canvas { context, size in
                    let radius = size.width / 2
                    let dotRadius = size.width * 0.016
                    TimelineMarkers.forEach(markers, progress: progress) { turn, played in
                        let angle = (0.375 + turn) * 2 * Double.pi
                        let point = CGPoint(x: radius * (1 + cos(angle)), y: radius * (1 + sin(angle)))
                        let rect = CGRect(origin: point, size: .zero).insetBy(dx: -dotRadius, dy: -dotRadius)
                        context.fill(Path(ellipseIn: rect), with: .color(played ? .white : .primary.opacity(0.55)))
                    }
                }
            }
    }
}

enum TimelineMarkers {
    /// Walk outwards from the playhead so the next jump in either direction wins a collision.
    static func forEach(_ sorted: [Double], progress: Double, draw: (Double, Bool) -> Void) {
        let arc = ActionHUDArcGeometry(progress: progress)
        let split = sorted.firstIndex { $0 >= progress } ?? sorted.endIndex
        let spacing = 0.022
        var previous = Double.infinity
        for marker in sorted[..<split].reversed() {
            let turn = min(marker * ActionHUDArcGeometry.end, arc.filledEnd)
            guard previous - turn >= spacing else { continue }
            draw(turn, true)
            previous = turn
        }
        previous = -.infinity
        for marker in sorted[split...] where marker > progress {
            let turn = max(marker * ActionHUDArcGeometry.end, arc.remainingStart)
            guard turn - previous >= spacing else { continue }
            draw(turn, false)
            previous = turn
        }
    }
}

struct ActionHUDArcGeometry {
    // Fractions of a turn. Reserve both round caps plus a visible break.
    static let gap = 0.026
    static let end = 0.75
    static let zeroInset = 0.02

    static func degreesFromTop(at progress: Double) -> Double {
        (progress - 0.5) * end * 360
    }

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

private struct PositionArc: View {
    let progress: Double
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        GeometryReader { proxy in
            let diameter = proxy.size.width
            Circle()
                .trim(from: 0, to: ActionHUDArcGeometry.end)
                .stroke(track, style: .init(lineWidth: diameter * 0.04, lineCap: .round))
                .rotationEffect(.degrees(135))
                .overlay {
                    Circle()
                        .fill(fill)
                        .frame(width: diameter * 0.11, height: diameter * 0.11)
                        .offset(y: -diameter / 2)
                        .rotationEffect(.degrees(ActionHUDArcGeometry.degreesFromTop(at: progress)))
                        .transaction { $0.animation = nil }
                }
        }
    }
}

private struct RotationDial: View {
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        GeometryReader { proxy in
            let diameter = proxy.size.width
            Ticks(highlighted: false)
                .stroke(track, style: .init(lineWidth: diameter * 0.026, lineCap: .round))
                .overlay {
                    Ticks(highlighted: true)
                        .stroke(fill, style: .init(lineWidth: diameter * 0.038, lineCap: .round))
                }
        }
    }

    private struct Ticks: Shape {
        let highlighted: Bool

        func path(in rect: CGRect) -> Path {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            var ticks = Path()
            for index in 0 ..< 36 where index.isMultiple(of: 9) == highlighted {
                let inner = index.isMultiple(of: 3) ? 0.39 : 0.44
                let angle = Double(index) * .pi / 18
                let x = sin(angle) * rect.width
                let y = -cos(angle) * rect.width
                ticks.move(to: CGPoint(x: center.x + x * inner, y: center.y + y * inner))
                ticks.addLine(to: CGPoint(x: center.x + x * 0.49, y: center.y + y * 0.49))
            }
            return ticks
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
                ActionHUDArc(progress: -progress, track: track, fill: fill, half: true)
                    .scaleEffect(x: -1, y: 1)
                ActionHUDArc(progress: progress, track: track, fill: fill, half: true)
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

private struct ActionHUDArc: View {
    let progress: Double
    let track: Color
    let fill: AnyShapeStyle
    var half = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let arc = ActionHUDArcGeometry(progress: progress, half: half)
        let fade: Animation = reduceMotion ? .linear(duration: 0.1) : .smooth(duration: 0.16)
        ZStack {
            ArcSegment(start: arc.remainingStart, end: ActionHUDArcGeometry.end)
                .fill(track)
            ArcSegment(start: ActionHUDArcGeometry.end, end: ActionHUDArcGeometry.end)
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

extension ActionDetents {
    func offset(fraction: Double, reduceMotion: Bool) -> Double {
        if !wraps, (position == 0 && fraction < 0) || (position == count - 1 && fraction > 0) { return 0 }
        return DialMenuGeometry.detentOffset(fraction: fraction, count: count, reduceMotion: reduceMotion, wraps: wraps)
    }

    func degreesFromTop(at index: Int) -> Double {
        if wraps { return Double(index) * 360 / Double(count) }
        return ActionHUDArcGeometry.degreesFromTop(at: count == 1 ? 0.5 : Double(index) / Double(count - 1))
    }
}

private struct ActionHUDSteps: View {
    @Environment(DialMenuVisibilityState.self) private var visibility: DialMenuVisibilityState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let detents: ActionDetents
    let track: Color
    let fill: AnyShapeStyle

    var body: some View {
        GeometryReader { geometry in
            let diameter = geometry.size.width
            let sweep = detents.wraps ? 1 : ActionHUDArcGeometry.end
            let dot = diameter * min(0.072, .pi * 0.56 * sweep / CGFloat(detents.count))
            let radius = diameter / 2
            ZStack {
                ForEach(0 ..< detents.count, id: \.self) { index in
                    Circle()
                        .fill(track)
                        .frame(width: dot, height: dot)
                        .offset(y: -radius)
                        .rotationEffect(.degrees(detents.degreesFromTop(at: index)))
                }
                let position = visibility?.selectorPosition ?? detents.position
                Circle()
                    .fill(fill)
                    .frame(width: dot * 1.55, height: dot * 1.55)
                    .offset(y: -radius)
                    .rotationEffect(.degrees(detents.degreesFromTop(at: position)))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: position)
                    .detentRotation(detents.offset(fraction: visibility?.detentFraction ?? 0, reduceMotion: reduceMotion))
            }
            .frame(width: diameter, height: diameter)
        }
    }
}
