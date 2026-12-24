import SwiftUI

extension DialMenuPlacement {
    struct Snap: Equatable {
        let reach: CGFloat
        let edges: Edge.Set

        static let launchScale: CGFloat = 0.9
        var radius: CGFloat { reach - DialMenuLayout.shadowPadding }

        var isCorner: Bool {
            !edges.isDisjoint(with: .horizontal) && !edges.isDisjoint(with: .vertical)
        }

        /// Draw once at the top or top-left, then rotate the entire light clockwise.
        var lightRotation: Angle {
            if edges.contains(.top) { return edges.contains(.trailing) ? .degrees(90) : .zero }
            if edges.contains(.bottom) { return edges.contains(.leading) ? .degrees(-90) : .degrees(180) }
            return edges.contains(.leading) ? .degrees(-90) : .degrees(90)
        }

        var launchOffset: CGSize {
            let horizontal: CGFloat = edges.contains(.leading) ? -1 : edges.contains(.trailing) ? 1 : 0
            let vertical: CGFloat = edges.contains(.top) ? -1 : edges.contains(.bottom) ? 1 : 0
            // At a corner the nearest visible point is the corner itself, not either infinite edge.
            let travel = reach + (radius * Self.launchScale + 1) / hypot(horizontal, vertical)
            return CGSize(width: horizontal * travel, height: vertical * travel)
        }

        init?(center: CGPoint, radius: CGFloat, frame: CGRect) {
            let reach = radius + DialMenuLayout.shadowPadding
            var edges: Edge.Set = []
            // AppKit coordinates grow upwards. Only light the final contact, not the attraction zone.
            if abs(center.x - frame.minX - reach) < 0.5 { edges.insert(.leading) }
            if abs(frame.maxX - center.x - reach) < 0.5 { edges.insert(.trailing) }
            if abs(center.y - frame.minY - reach) < 0.5 { edges.insert(.bottom) }
            if abs(frame.maxY - center.y - reach) < 0.5 { edges.insert(.top) }
            guard !edges.isEmpty else { return nil }
            self.reach = reach
            self.edges = edges
        }
    }
}

@Observable @MainActor
final class DialEdgeFlow {
    private(set) var turns = 0.0

    func rotate(tenths: Int) {
        turns += Double(tenths) / 900
    }
}

struct EdgePassage: ViewModifier, Animatable {
    let snap: DialMenuPlacement.Snap?
    var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let launch = snap?.launchOffset ?? .zero
        let distance = 1 - progress
        let scale = 1 - distance * (1 - DialMenuPlacement.Snap.launchScale)
        let offset = CGSize(width: distance * launch.width, height: distance * launch.height)
        content
            .scaleEffect(scale)
            .offset(offset)
            .clipShape(EdgeViewport(reach: snap?.reach))
            .overlay {
                if let snap, progress > 0, progress < 1 {
                    let diameter = 2 * snap.radius * scale
                    let tint = ThemeColorController.shared.primary
                    let glow = Gradient(stops: [
                        .init(color: tint.mix(with: .white, by: 0.86).opacity(0.72), location: 0),
                        .init(color: tint.mix(with: .white, by: 0.54).opacity(0.62), location: 0.16),
                        .init(color: tint.opacity(0.27), location: 0.52),
                        .init(color: .clear, location: 1)
                    ])
                    // The band stays on the desktop. Only the silhouette moves through it.
                    Group {
                        if snap.isCorner {
                            RadialGradient(gradient: glow, center: .topLeading, startRadius: 0, endRadius: snap.reach)
                        } else {
                            LinearGradient(gradient: glow, startPoint: .top, endPoint: .bottom)
                                .frame(height: snap.radius * 0.48)
                        }
                    }
                    .frame(width: 2 * snap.reach, height: 2 * snap.reach, alignment: .top)
                    .rotationEffect(snap.lightRotation)
                    .mask { Circle().frame(width: diameter, height: diameter).offset(offset) }
                    .opacity(min(1, distance * 5))
                }
            }
    }
}

private struct EdgeViewport: Shape {
    let reach: CGFloat?

    func path(in rect: CGRect) -> Path {
        // The compact HUD uses a menu-sized window that can extend beyond the visible desktop.
        let half = reach ?? rect.width / 2 + DialMenuLayout.shadowPadding
        return Path(CGRect(x: rect.midX - half, y: rect.midY - half, width: 2 * half, height: 2 * half))
    }
}

struct DialEdgeLight: View {
    let snap: DialMenuPlacement.Snap
    let reduceMotion: Bool
    var flow: DialEdgeFlow?

    var body: some View {
        EdgeSweep(reach: snap.reach, isCorner: snap.isCorner, reduceMotion: reduceMotion, flow: flow)
            .frame(width: 2 * snap.reach, height: 2 * snap.reach, alignment: .top)
            .rotationEffect(snap.lightRotation)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct EdgeSweep: View {
    let reach: CGFloat
    let isCorner: Bool
    let reduceMotion: Bool
    let flow: DialEdgeFlow?
    @State private var spread = false

    var body: some View {
        let tint = ThemeColorController.shared.primary
        // Project one moving highlight along the diagonal, then mask it to the rounded bend.
        let length = isCorner ? reach * sqrt(2) : reach
        let depth = isCorner ? 2 * reach : DialMenuLayout.shadowPadding
        ZStack(alignment: .top) {
            if !isCorner {
                LinearGradient(
                    colors: [tint.opacity(0.17), tint.opacity(0.045), .clear],
                    startPoint: .top, endPoint: .bottom
                )
            }
            ZStack {
                tint.opacity(0.43)
                if !reduceMotion {
                    if let flow {
                        TravelingLight(phase: flow.turns, reach: length)
                            .animation(.smooth(duration: 0.14), value: flow.turns)
                    }
                    ForEach([-1, 1], id: \.self) { direction in
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.11), .clear],
                            startPoint: .leading, endPoint: .trailing
                        )
                        .frame(width: length * 0.55)
                        .offset(x: spread ? CGFloat(direction) * length * 1.3 : 0)
                    }
                }
            }
            .frame(width: 2 * length, height: isCorner ? 2 * length : LightTrace.width)
            .rotationEffect(.degrees(isCorner ? -45 : 0))
            .frame(width: 2 * reach, height: depth, alignment: isCorner ? .center : .top)
            .mask { LightTrace(isCorner: isCorner).stroke(.white, lineWidth: LightTrace.width) }
            .shadow(color: tint.opacity(isCorner ? 0.55 : 0.24), radius: 3)
        }
        .frame(width: 2 * reach, height: depth)
        .mask(LinearGradient(
            colors: [.clear, .white, .clear],
            startPoint: isCorner ? .bottomLeading : .leading, endPoint: isCorner ? .topTrailing : .trailing
        ))
        .onAppear {
            guard !reduceMotion else {
                spread = true
                return
            }
            withAnimation(.easeInOut(duration: 0.6)) { spread = true }
        }
    }
}

private struct LightTrace: Shape {
    let isCorner: Bool
    static let width: CGFloat = 1.5

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let bend = CGPoint(x: Self.width / 2, y: Self.width / 2)
        let end = CGPoint(x: rect.maxX, y: bend.y)
        if isCorner {
            path.move(to: CGPoint(x: bend.x, y: rect.maxY))
            path.addArc(tangent1End: bend, tangent2End: end, radius: DialMenuLayout.shadowPadding)
        } else {
            path.move(to: bend)
        }
        path.addLine(to: end)
        return path
    }
}

private struct TravelingLight: View, Animatable {
    var phase: Double
    let reach: CGFloat

    nonisolated var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        // Wrap only the rendered position so reversals interpolate through the seam.
        let offset = phase - phase.rounded()
        ZStack {
            ForEach(-1 ... 1, id: \.self) { index in
                LinearGradient(
                    colors: [.clear, .white.opacity(0.19), .clear], startPoint: .leading, endPoint: .trailing
                )
                .frame(width: reach * 0.52)
                .offset(x: (CGFloat(index) + offset) * reach)
            }
        }
    }
}
