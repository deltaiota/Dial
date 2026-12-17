import SwiftUI

struct ActionHubArc: View {
    let progress: Double
    let lineWidth: CGFloat
    let track: AnyShapeStyle
    let fill: AnyShapeStyle
    var span: CGFloat = 0.75
    var startAngle: Angle = .degrees(135)

    private var boundedProgress: CGFloat {
        guard progress.isFinite else { return 0 }
        return min(1, max(0, CGFloat(progress)))
    }

    private var boundedSpan: CGFloat {
        min(1, max(0, span))
    }

    var body: some View {
        let stroke = StrokeStyle(lineWidth: max(0, lineWidth), lineCap: .round)
        ZStack {
            Circle()
                .trim(from: 0, to: boundedSpan)
                .stroke(track, style: stroke)
            if boundedProgress > 0 {
                Circle()
                    .trim(from: 0, to: boundedSpan * boundedProgress)
                    .stroke(fill, style: stroke)
            }
        }
        .rotationEffect(startAngle)
        .accessibilityHidden(true)
    }
}

struct ActionHubSteps: View {
    let position: Int
    let count: Int
    let radius: CGFloat
    let dotSize: CGFloat
    let track: AnyShapeStyle
    let fill: AnyShapeStyle

    private var boundedCount: Int {
        max(0, count)
    }

    private var boundedPosition: Int {
        min(max(0, position), max(0, boundedCount - 1))
    }

    var body: some View {
        ZStack {
            ForEach(0 ..< boundedCount, id: \.self) { index in
                Circle()
                    .fill(index == boundedPosition ? fill : track)
                    .frame(width: max(0, dotSize), height: max(0, dotSize))
                    .scaleEffect(index == boundedPosition ? 1.5 : 1)
                    .offset(offset(for: index))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    private func offset(for index: Int) -> CGSize {
        guard boundedCount > 0 else { return .zero }
        let angle = -.pi / 2 + 2 * .pi * CGFloat(index) / CGFloat(boundedCount)
        return CGSize(width: cos(angle) * radius, height: sin(angle) * radius)
    }
}
