import DialAdapterKit
import SwiftUI

extension HubColor {
    var color: Color { Color(cgColor: displayColor) }

    func readout(_ channel: Channel) -> Text {
        let number = value(channel)
        switch channel {
        case .hue: return Text(verbatim: "\(Int(number.rounded()) % 360)°")
        case .alpha, .saturation, .brightness:
            return Text(number / 100, format: .percent.precision(.fractionLength(0)))
        case .red, .green, .blue:
            return Text(number, format: .number.precision(.fractionLength(0)))
        default:
            return Text(number, format: .number.precision(.fractionLength(0 ... 1)))
        }
    }

    var textColor: Color {
        // Resolve the translucent sample over the midpoint of the two checker shades.
        let rgb = color.resolve(in: EnvironmentValues())
        let opacity = Float(alpha)
        let gray = 0.85 * (1 - opacity)
        let background = Color.Resolved(
            red: rgb.red * opacity + gray,
            green: rgb.green * opacity + gray,
            blue: rgb.blue * opacity + gray
        )
        let luminance = 0.2126 * background.linearRed + 0.7152 * background.linearGreen + 0.0722 * background.linearBlue
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05) ? .black : .white
    }
}

private struct TransparencyGrid: View {
    var body: some View {
        Canvas { context, size in
            let side = 5.0
            var checks = Path()
            for row in 0 ..< Int(ceil(size.height / side)) {
                for column in stride(from: row % 2, to: Int(ceil(size.width / side)), by: 2) {
                    checks.addRect(.init(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
                }
            }
            context.fill(checks, with: .color(Color(white: 0.77)))
        }
        .background(Color(white: 0.93))
    }
}

private struct ColorSample: View {
    let sample: HubColor

    var body: some View {
        ZStack {
            if sample.alpha < 1 { TransparencyGrid() }
            sample.color.opacity(sample.alpha)
        }
        .clipShape(Circle())
    }
}

struct ActionHubColorReadout: View {
    let selection: HubColorSelection
    let size: CGFloat

    var body: some View {
        let diameter = size - 8
        VStack(spacing: diameter * 0.04) {
            swatch(selection.current, diameter: selection.original == nil ? diameter : diameter * 0.60)
                .accessibilityLabel("Current color, \(selection.channel.label)")
            if let original = selection.original {
                swatch(original, diameter: diameter * 0.36)
                    .accessibilityLabel("Original color, \(selection.channel.label)")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func swatch(_ sample: HubColor, diameter: CGFloat) -> some View {
        ColorSample(sample: sample)
            .overlay {
                sample.readout(selection.channel)
                    .font(.system(size: max(10, diameter * 0.24), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(sample.textColor)
                    .frame(width: diameter * 0.87)
            }
            .frame(width: diameter, height: diameter)
            .accessibilityElement(children: .ignore)
            .accessibilityValue(sample.readout(selection.channel))
    }
}

struct ActionHubColorRing: View {
    let selection: HubColorSelection
    let thickness: CGFloat
    let diameter: CGFloat

    var body: some View {
        let band = DialMenuGeometry.selectionBand(outerRadius: diameter / 2, ringThickness: thickness, edgePadding: 5)
        let cyclic = selection.channel == .hue
        let span = cyclic ? 360.0 : 288.0
        let start = cyclic ? -90.0 : 126.0
        let track = Circle().inset(by: thickness / 2).trim(from: 0, to: span / 360)
            .stroke(style: StrokeStyle(lineWidth: band.lineWidth, lineCap: .round))
            .rotation(.degrees(start))
        let marker = band.lineWidth + 4
        ZStack {
            if selection.channel == .alpha { TransparencyGrid().mask(track) }
            track.fill(AngularGradient(colors: ramp, center: .center, startAngle: .degrees(start), endAngle: .degrees(start + span)))
            if !cyclic {
                Text(verbatim: selection.channel.label)
                    .font(.system(size: min(17, thickness * 0.44), weight: .semibold, design: .rounded))
                    .offset(y: band.centerlineRadius)
            }
            ColorSample(sample: selection.current)
                .overlay(Circle().strokeBorder(.white, lineWidth: min(3, thickness * 0.08)))
                .frame(width: marker, height: marker)
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                .offset(x: band.centerlineRadius)
                .rotationEffect(.degrees(start + span * selection.fraction))
                .transaction { $0.animation = nil }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    private static let spectrum = (0 ... 6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) }

    private var ramp: [Color] {
        let channel = selection.channel
        if channel == .hue { return Self.spectrum }
        if channel == .alpha {
            let color = selection.current.color
            return [color.opacity(0), color]
        }
        let count = selection.current.space == .lab || selection.current.space == .xyz ? 12 : 1
        let range = channel.range
        return (0 ... count).map { index in
            let value = range.lowerBound + Double(index) / Double(count) * (range.upperBound - range.lowerBound)
            return selection.current.changing(channel, to: value).color
        }
    }
}
