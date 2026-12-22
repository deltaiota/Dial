import DialAdapterKit
import SwiftUI

struct ActionHUDExpandedStage<MenuRing: View>: View {
    let size: CGFloat
    let thickness: CGFloat
    let hud: ActionHUD?
    let isPresented: Bool
    let rotationMode: DialMenuRotationMode
    var showsStageShadow = true
    @ViewBuilder var menuRing: () -> MenuRing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var expanded: Bool { isPresented && (hud?.usesOuterPlate ?? true) }

    var body: some View {
        let diameter = DialMenuLayout.diameter(stageSize: size, ringThickness: thickness)
        ZStack {
            DialGlassPlate(layer: .base)
            if case let .color(selection) = hud {
                ActionHUDColorRing(
                    selection: selection, thickness: thickness, diameter: diameter, rotationMode: rotationMode
                )
            } else if hud?.usesOuterPlate ?? true {
                menuRing()
            }
            Circle()
                .stroke(.black.opacity(0.18), lineWidth: 4)
                .blur(radius: 4)
                .offset(y: 2)
                .padding(thickness)
                .opacity(showsStageShadow ? 1 : 0)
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
