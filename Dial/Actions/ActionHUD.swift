import SFSafeSymbols
import SwiftUI

struct ActionGauge {
    let value: Float
    let symbol: SFSymbol
    let muted: Bool

    @MainActor
    static func volume(_ output: any VolumeOutput) -> Self? {
        guard let level = output.volume, level.isFinite else { return nil }
        let muted = output.muted == true
        let icon: SFSymbol = switch level {
        case ...0: .speakerFill
        case ..<0.34: .speakerWave1Fill
        case ..<0.67: .speakerWave2Fill
        default: .speakerWave3Fill
        }
        return Self(value: min(1, max(0, level)), symbol: muted ? .speakerSlashFill : icon, muted: muted)
    }
}

enum ActionHUD {
    case gauge(ActionGauge)
    case steps(symbol: SFSymbol, position: Int, count: Int)
    case hue(Double)

    var usesOuterPlate: Bool {
        if case .hue = self { return true }
        return false
    }

    var symbol: SFSymbol? {
        switch self {
        case let .gauge(gauge): gauge.symbol
        case let .steps(symbol, _, _): symbol
        case .hue: nil
        }
    }
}

struct ActionTrack: View {
    let hud: ActionHUD
    let size: CGFloat
    let accent: AnyShapeStyle
    @Environment(\.colorSchemeContrast) private var contrast

    private var track: Color { .primary.opacity(contrast == .increased ? 0.28 : 0.13) }

    var body: some View {
        let inset = size * 0.095
        switch hud {
        case let .gauge(gauge):
            let stroke = StrokeStyle(lineWidth: size * 0.042, lineCap: .round)
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(track, style: stroke)
                if gauge.value > 0 {
                    Circle().trim(from: 0, to: 0.75 * CGFloat(gauge.value))
                        .stroke(gauge.muted ? AnyShapeStyle(Color.gray) : accent, style: stroke)
                }
            }
            .rotationEffect(.degrees(135))
            .padding(inset)
        case let .steps(_, position, count):
            let radius = size / 2 - inset
            let dot = min(size * 0.065, 2 * .pi * radius / CGFloat(count) * 0.65)
            ForEach(0 ..< count, id: \.self) { index in
                Circle()
                    .fill(index == position ? accent : AnyShapeStyle(track))
                    .frame(width: dot, height: dot)
                    .scaleEffect(index == position ? 1.5 : 1)
                    .offset(DialMenuGeometry.iconOffset(index: index, actionCount: count, radius: radius))
            }
        case .hue:
            EmptyView()
        }
    }
}

struct HueRing: View {
    let hue: Double
    let thickness: CGFloat
    let diameter: CGFloat

    private static let spectrum = AngularGradient(
        colors: (0 ... 12).map { Color(hue: Double($0) / 12, saturation: 1, brightness: 1) },
        center: .center
    )

    var body: some View {
        ZStack {
            Circle().strokeBorder(Self.spectrum, lineWidth: thickness - 12).padding(6)
            Circle()
                .fill(Color(hue: hue, saturation: 1, brightness: 1))
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .frame(width: thickness - 8, height: thickness - 8)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .offset(x: (diameter - thickness) / 2)
                .rotationEffect(.degrees(360 * hue))
        }
        .rotationEffect(.degrees(-90))
    }
}
