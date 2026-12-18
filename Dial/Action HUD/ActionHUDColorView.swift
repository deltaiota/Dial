import DialAdapterKit
import SwiftUI

extension HUDColor {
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
    let sample: HUDColor

    var body: some View {
        ZStack {
            if sample.alpha < 1 { TransparencyGrid() }
            sample.color.opacity(sample.alpha)
        }
    }
}

struct ActionHUDColorReadout: View {
    let selection: HUDColorSelection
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

    private func swatch(_ sample: HUDColor, diameter: CGFloat) -> some View {
        ColorSample(sample: sample)
            .clipShape(Circle())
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

nonisolated enum ActionHUDColorRingGeometry {
    static let boundedSpan = 288.0

    static func span(for channel: HUDColor.Channel) -> Double {
        channel == .hue ? 360 : boundedSpan
    }

    static func startAngle(for channel: HUDColor.Channel) -> Double {
        channel == .hue ? -90 : 126
    }

    static func clampedFraction(_ fraction: Double) -> Double {
        min(1, max(0, fraction))
    }

    static func selectionFanMarkerAngle(channel: HUDColor.Channel, fraction: Double) -> Double {
        startAngle(for: channel) + span(for: channel) * clampedFraction(fraction)
    }

    static func dialPanTrackRotation(channel: HUDColor.Channel, fraction: Double) -> Double {
        let span = span(for: channel)
        // A reversed bounded ramp starts with its minimum at the far cap. Align that cap
        // to twelve o'clock, then turn the complete track clockwise through its range.
        let minimumAlignment = channel == .hue ? 0 : -span / 2
        return minimumAlignment + span * clampedFraction(fraction)
    }
}

struct ActionHUDColorRing: View {
    let selection: HUDColorSelection
    let thickness: CGFloat
    let diameter: CGFloat
    let rotationMode: DialMenuRotationMode

    var body: some View {
        let band = DialMenuGeometry.selectionBand(outerRadius: diameter / 2, ringThickness: thickness, edgePadding: 5)
        let span = ActionHUDColorRingGeometry.span(for: selection.channel)
        let reversed = rotationMode == .dialPan
        let rotation = reversed ? ActionHUDColorRingGeometry.dialPanTrackRotation(channel: selection.channel, fraction: selection.fraction) : 0
        let start = ActionHUDColorRingGeometry.startAngle(for: selection.channel) + rotation
        let track = Circle().inset(by: thickness / 2).trim(from: 0, to: span / 360)
            .stroke(style: StrokeStyle(lineWidth: band.lineWidth, lineCap: .round))
            .rotation(.degrees(start))

        ZStack {
            trackFill(track: track, band: band, start: start, span: span, reversed: reversed)
            channelLabel(rotation: -rotation, radius: band.centerlineRadius)
                .rotationEffect(.degrees(rotation))
            if reversed {
                fixedMarker(radius: band.centerlineRadius, lineWidth: band.lineWidth)
            } else {
                selectionMarker(radius: band.centerlineRadius, lineWidth: band.lineWidth)
            }
        }
        .frame(width: diameter, height: diameter)
        .transaction { $0.animation = nil }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func trackFill(
        track: some Shape,
        band: (centerlineRadius: CGFloat, lineWidth: CGFloat),
        start: Double,
        span: Double,
        reversed: Bool
    ) -> some View {
        let extensionAngle = capExtension(radius: band.centerlineRadius, lineWidth: band.lineWidth, span: span)
        ZStack {
            if selection.channel == .alpha { TransparencyGrid() }
            AngularGradient(
                gradient: gradient(reversed: reversed, capExtension: extensionAngle, span: span),
                center: .center,
                startAngle: .degrees(start - extensionAngle),
                endAngle: .degrees(start + span + extensionAngle)
            )
        }
        .mask(track)
    }

    @ViewBuilder
    private func channelLabel(rotation: Double, radius: CGFloat) -> some View {
        if selection.channel != .hue {
            Text(verbatim: selection.channel.label)
                .font(.system(size: min(17, thickness * 0.44), weight: .semibold, design: .rounded))
                .rotationEffect(.degrees(rotation))
                .offset(y: radius)
        }
    }

    private func selectionMarker(radius: CGFloat, lineWidth: CGFloat) -> some View {
        let angle = ActionHUDColorRingGeometry.selectionFanMarkerAngle(channel: selection.channel, fraction: selection.fraction) * .pi / 180
        let offset = CGSize(width: radius * cos(angle), height: radius * sin(angle))
        let lens = Circle().frame(width: lineWidth + 4, height: lineWidth + 4)
        // Clip a stationary, ring-sized sample rather than moving a checkerboard with the lens.
        return ColorSample(sample: selection.current)
            .mask { lens.offset(offset) }
            .overlay {
                Circle().strokeBorder(.white, lineWidth: min(3, thickness * 0.08))
                    .frame(width: lineWidth + 4, height: lineWidth + 4)
                    .offset(offset)
            }
            // Shadow the finished lens, not each translucent layer and the rim separately.
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
    }

    private func fixedMarker(radius: CGFloat, lineWidth: CGFloat) -> some View {
        Capsule()
            .fill(.white)
            .overlay(Capsule().stroke(.black.opacity(0.42), lineWidth: 1))
            .frame(width: min(6, max(4, lineWidth * 0.14)), height: min(20, max(13, lineWidth * 0.48)))
            .shadow(color: .black.opacity(0.65), radius: 2, y: 1)
            .offset(y: -radius)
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

    private func capExtension(radius: CGFloat, lineWidth: CGFloat, span: Double) -> Double {
        guard span < 360, radius > 0 else { return 0 }
        return asin(min(1, lineWidth / (2 * radius))) * 180 / .pi
    }

    private func gradient(reversed: Bool, capExtension: Double, span: Double) -> Gradient {
        let colors = reversed ? Array(ramp.reversed()) : ramp
        guard colors.count > 1, capExtension > 0 else { return Gradient(colors: colors) }
        let total = span + capExtension * 2
        var stops = [Gradient.Stop(color: colors[0], location: 0)]
        stops += colors.enumerated().map { index, color in
            Gradient.Stop(
                color: color,
                location: (capExtension + span * Double(index) / Double(colors.count - 1)) / total
            )
        }
        stops.append(.init(color: colors[colors.count - 1], location: 1))
        return Gradient(stops: stops)
    }
}
