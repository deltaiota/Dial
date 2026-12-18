import SFSafeSymbols
import SwiftUI

struct VolumeSymbol: View {
    let level: Float
    let muted: Bool
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let glyph = VolumeGlyph(level: level, muted: muted)
        glyph
            .frame(width: size * 1.6, height: size)
            .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: glyph.strength)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: glyph.slash)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(muted ? Text("Muted") : Text("Volume"))
    }
}

/// Interpolate the level itself, not three independent toggles. A large jump
/// crosses the waves in order and a reversal starts at the displayed level.
struct VolumeGlyph: View, @MainActor Animatable {
    var strength: Double
    var slash: Double

    init(level: Float, muted: Bool) {
        let silent = muted || level <= 0
        self.strength = silent ? 0 : max(0.16, Double(level) * 3)
        self.slash = silent ? 1 : 0
    }

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(strength, slash) }
        set { (strength, slash) = (newValue.first, newValue.second) }
    }

    func wave(_ index: Int) -> Double {
        let fraction = min(1, max(0, strength - Double(index)))
        return 1 - (1 - fraction) * (1 - fraction)
    }

    var body: some View {
        Canvas { context, size in
            let height = size.height
            let waveVisibility = max(0, 1 - slash * 1.7)
            let spread = (wave(0) + wave(1) + wave(2)) * waveVisibility
            let center = CGPoint(x: size.width / 2 - spread * height * 0.115, y: height / 2)
            let speaker = context.resolve(Image(systemSymbol: .speakerFill))
            let width = height * speaker.size.width / speaker.size.height
            let box = CGRect(x: center.x - width / 2, y: 0, width: width, height: height)
            context.draw(speaker, in: box)
            for index in 0 ..< 3 {
                let amount = wave(index) * waveVisibility
                guard amount > 0 else { continue }
                let angle = 32 * (0.55 + 0.45 * amount)
                let radius = height * (0.35 + Double(index) * 0.21)
                var path = Path()
                path.addArc(
                    center: CGPoint(x: box.maxX - height * 0.15, y: center.y),
                    radius: radius,
                    startAngle: .degrees(-angle),
                    endAngle: .degrees(angle),
                    clockwise: false
                )
                context.stroke(path, with: .color(.primary.opacity(min(1, amount * 2.7))), style: .init(lineWidth: height * 0.09, lineCap: .round))
            }
            guard slash > 0 else { return }
            let start = CGPoint(x: center.x - height * 0.45, y: height * 0.05)
            var line = Path()
            line.move(to: start)
            line.addLine(to: CGPoint(x: start.x + height * 0.9 * slash, y: start.y + height * 0.9 * slash))
            context.opacity = min(1, slash * 5)
            context.blendMode = .destinationOut
            context.stroke(line, with: .color(.black), style: .init(lineWidth: height * 0.19, lineCap: .round))
            context.blendMode = .normal
            context.stroke(line, with: .color(.primary), style: .init(lineWidth: height * 0.09, lineCap: .round))
        }
        .fontWeight(.semibold)
        .flipsForRightToLeftLayoutDirection(true)
    }
}
