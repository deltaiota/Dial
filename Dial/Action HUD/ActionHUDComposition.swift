import SFSafeSymbols
import SwiftUI

struct ActionHUDStage<MenuContent: View>: View {
    let size: CGFloat
    let hud: ActionHUD?
    let accent: AnyShapeStyle
    var buttonDown = false
    var showsGlass = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder var menuContent: () -> MenuContent

    var body: some View {
        ZStack {
            DialGlassPlate(layer: .stage)
                .opacity(showsGlass ? 1 : 0)
            if let hud {
                ActionTrack(hud: hud, size: size, accent: accent)
                ActionHUDReadout(hud: hud, size: size)
            } else {
                menuContent()
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.14), value: hud == nil)
        .scaleEffect(buttonDown && !reduceMotion ? 0.965 : 1)
        .animation(reduceMotion ? nil : buttonDown ? .easeOut(duration: 0.1) : .smooth(duration: 0.16), value: buttonDown)
    }
}

struct ActionHUDSymbol: View {
    let symbol: SFSymbol
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Each glyph keeps its own aspect ratio through the replacement.
            Image(systemSymbol: symbol)
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .frame(width: size * 1.6, height: size)
                .id(symbol)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
        }
        .foregroundStyle(.primary)
        .animation(.easeOut(duration: 0.16), value: symbol)
    }
}

struct HUDReadoutLayout<Primary: View, Detail: View>: View {
    let size: CGFloat
    var spacing: CGFloat?
    @ViewBuilder var primary: () -> Primary
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        VStack(spacing: spacing ?? size * 0.045) {
            primary()
            detail()
        }
        .frame(width: size * 0.8)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .multilineTextAlignment(.center)
    }
}
