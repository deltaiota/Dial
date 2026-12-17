import SwiftUI

struct ActionHubExpandedStage<MenuRing: View>: View {
    let size: CGFloat
    let thickness: CGFloat
    let hud: ActionHUD?
    let isPresented: Bool
    @ViewBuilder var menuRing: () -> MenuRing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var expanded: Bool { isPresented && (hud?.usesOuterPlate ?? true) }

    var body: some View {
        let diameter = DialMenuLayout.diameter(stageSize: size, ringThickness: thickness)
        ZStack {
            DialGlassPlate(layer: .base)
            if case let .hue(hue, _) = hud {
                HueRing(hue: hue, thickness: thickness, diameter: diameter)
            } else if hud == nil {
                menuRing()
            }
            Circle()
                .stroke(.black.opacity(0.18), lineWidth: 4)
                .blur(radius: 4)
                .offset(y: 2)
                .padding(thickness)
                .accessibilityHidden(true)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(reduceMotion || expanded ? 1 : size / diameter)
        .opacity(expanded ? 1 : 0)
        .accessibilityHidden(!expanded)
        .animation(ringAnimation, value: expanded)
        .animation(.easeOut(duration: 0.14), value: hud == nil)
    }

    private var ringAnimation: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return expanded ? .smooth(duration: 0.24) : .smooth(duration: 0.16)
    }
}

extension ActionHue {
    var color: Color { Color(hue: turns, saturation: saturation, brightness: brightness) }

    var textColor: Color {
        let rgb = color.resolve(in: EnvironmentValues())
        let luminance = 0.2126 * rgb.linearRed + 0.7152 * rgb.linearGreen + 0.0722 * rgb.linearBlue
        // Compare WCAG contrast against black and white in linear sRGB.
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05) ? .black : .white
    }
}

private struct HueRing: View {
    let hue: ActionHue
    let thickness: CGFloat
    let diameter: CGFloat

    private static let spectrum = AngularGradient(
        colors: (0 ... 6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) },
        center: .center,
        angle: .degrees(-90)
    )

    var body: some View {
        let band = DialMenuGeometry.selectionBand(outerRadius: diameter / 2, ringThickness: thickness, edgePadding: 5)
        let marker = band.lineWidth + 4
        Circle()
            .stroke(Self.spectrum, lineWidth: band.lineWidth)
            .frame(width: 2 * band.centerlineRadius, height: 2 * band.centerlineRadius)
            .overlay {
                Circle()
                    .fill(hue.color)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: marker, height: marker)
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(y: -band.centerlineRadius)
                    .rotationEffect(.degrees(hue.turns * 360))
                    .transaction { $0.animation = nil }
            }
            .accessibilityHidden(true)
    }
}

struct ActionHubHueReadout: View {
    let hue: ActionHue
    let original: ActionHue?
    let size: CGFloat

    var body: some View {
        let diameter = size - 8
        let referenceSize = diameter * 0.36
        ZStack(alignment: .bottom) {
            Circle()
                .fill(hue.color)
                .overlay {
                    angle(hue, fontSize: diameter * 0.22)
                        .offset(y: original == nil ? 0 : -diameter * 0.13)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Hue")
                .accessibilityValue("\(hue.degrees) degrees")
            if let original {
                Circle()
                    .fill(original.color)
                    .overlay(Circle().strokeBorder(original.textColor.opacity(0.4), lineWidth: 1))
                    .overlay { angle(original, fontSize: referenceSize * 0.32) }
                    .frame(width: referenceSize, height: referenceSize)
                    .padding(.bottom, diameter * 0.045)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Original hue")
                    .accessibilityValue("\(original.degrees) degrees")
            }
        }
        .frame(width: diameter, height: diameter)
        .monospacedDigit()
        .accessibilityElement(children: .contain)
    }

    private func angle(_ sample: ActionHue, fontSize: CGFloat) -> some View {
        Text(Measurement(value: Double(sample.degrees), unit: UnitAngle.degrees), format: .measurement(
            width: .narrow, usage: .asProvided
        ))
        .font(.system(size: fontSize, weight: .semibold, design: .rounded))
        .foregroundStyle(sample.textColor)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}
