import AppKit
import Defaults
import DialAdapterKit
import Observation
import SFSafeSymbols
import SwiftUI

nonisolated enum DialMenuLayout {
    static let shadowPadding: CGFloat = 12

    static func diameter(stageSize: CGFloat, ringThickness: CGFloat) -> CGFloat {
        stageSize + ringThickness * 2
    }

    static func windowSize(stageSize: CGFloat, ringThickness: CGFloat) -> CGFloat {
        diameter(stageSize: stageSize, ringThickness: ringThickness) + shadowPadding * 2
    }
}

@MainActor
@Observable
final class DialMenuVisibilityState {
    var isPresented = false
    var buttonDown = false
    var exitingMenu: ActionSelection?
    private(set) var selectorPosition = 0
    var hud: ActionHUD? {
        didSet {
            guard case let .selector(items, index) = hud else { return }
            if case let .selector(previous, _) = oldValue, previous == items {
                selectorPosition = DialRingLayout.nearestPosition(index: index, count: items.count, relativeTo: selectorPosition)
            } else {
                selectorPosition = index
            }
        }
    }
}

struct DialMenuView: View {
    @Bindable var router: ActionRouter
    @Bindable var visibility: DialMenuVisibilityState
    @Default(.dialMenuRotationMode) private var rotationMode

    init(
        router: ActionRouter = .shared,
        visibility: DialMenuVisibilityState
    ) {
        self.router = router
        self.visibility = visibility
    }

    var body: some View {
        let selection = visibility.exitingMenu ?? router.selection
        DialMenuContentView(
            actions: selection.actions,
            selectedIndex: selection.index,
            selectionPosition: selection.position,
            selectorPosition: visibility.selectorPosition,
            rotationMode: rotationMode,
            adapterReadout: router.adapterReadout,
            isPresented: visibility.isPresented,
            buttonDown: visibility.buttonDown,
            hud: visibility.hud
        )
    }
}

struct DialMenuContentView: View {
    let actions: [DialAction]
    let selectedIndex: Int
    let selectionPosition: Int
    let selectorPosition: Int?
    let rotationMode: DialMenuRotationMode
    let adapterReadout: ActionHUD?
    var previewFanAngle: Double?
    var previewPanAngle: Double?
    var colorOverride: Color?
    var animatesPanRotation: Bool
    var isPresented: Bool
    let buttonDown: Bool
    let hud: ActionHUD?

    @Default(.dialMenuStageSize) private var stageSize
    @Default(.dialMenuThickness) private var thickness
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let theme = ThemeColorController.shared
    private var diameter: CGFloat {
        DialMenuLayout.diameter(stageSize: stageSize, ringThickness: thickness)
    }

    init(
        actions: [DialAction],
        selectedIndex: Int,
        selectionPosition: Int,
        selectorPosition: Int? = nil,
        rotationMode: DialMenuRotationMode,
        adapterReadout: ActionHUD? = nil,
        previewFanAngle: Double? = nil,
        previewPanAngle: Double? = nil,
        animatesPanRotation: Bool = true,
        isPresented: Bool = true,
        buttonDown: Bool = false,
        colorOverride: Color? = nil,
        hud: ActionHUD? = nil
    ) {
        self.actions = actions
        self.selectedIndex = selectedIndex
        self.selectionPosition = selectionPosition
        self.selectorPosition = selectorPosition
        self.rotationMode = rotationMode
        self.adapterReadout = adapterReadout
        self.previewFanAngle = previewFanAngle
        self.previewPanAngle = previewPanAngle
        self.animatesPanRotation = animatesPanRotation
        self.isPresented = isPresented
        self.buttonDown = buttonDown
        self.colorOverride = colorOverride
        self.hud = hud
    }

    private var surface: DialMenuSurface {
        #if DEBUG
            guard hud == nil, let id = selectedAction?.id else { return .tool }
            if id == ActionRouter.commands.first?.id { return .center }
            if id == ActionRouter.commands.last?.id { return .full }
        #endif
        return .tool
    }

    var body: some View {
        let surface = surface
        let travel = buttonDown && !reduceMotion ? surface.depth : 0
        let pressAnimation: Animation? = reduceMotion ? nil : .timingCurve(
            0.23, 1, 0.32, 1, duration: buttonDown ? 0.1 : 0.12
        )
        ZStack {
            ActionHUDExpandedStage(
                size: stageSize, thickness: thickness, hud: hud, isPresented: isPresented,
                rotationMode: rotationMode, showsStageShadow: surface == .tool
            ) {
                // Keep rotation and portal progress alive when only the material changes.
                outerRing
                    .offset(y: surface == .full ? travel : 0)
                    .animation(pressAnimation, value: buttonDown)
                    .animation(ringAnimation, value: fanAngle)
                    .animation(animatesPanRotation ? ringAnimation : nil, value: panAngle)
                    .background {
                        #if DEBUG
                            if actions.last?.id == ActionRouter.commands.last?.id {
                                CommandKeycap(
                                    color: theme.primary, stageSize: stageSize, diameter: diameter,
                                    surface: surface, travel: travel
                                )
                                .animation(pressAnimation, value: buttonDown)
                            }
                        #endif
                    }
            }

            ActionHUDStage(
                size: stageSize, hud: hud, accent: effectiveThemeStyle,
                buttonDown: buttonDown && surface == .tool, showsGlass: surface == .tool
            ) {
                centerContent
                    .foregroundStyle(surface == .tool ? Color.primary : Color(nsColor: .alternateSelectedControlTextColor))
                    .offset(y: travel)
                    .animation(pressAnimation, value: buttonDown)
            }
            .scaleEffect(reduceMotion || isPresented ? 1 : 0.94)
            .opacity(isPresented ? 1 : 0)
            .animation(centerAnimation, value: isPresented)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(.circle)
        .fixedSize()
        .animation(reduceMotion ? nil : .smooth(duration: 0.15), value: surface)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: selectedAction?.id)
    }

    private var ringAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.24)
    }

    @ViewBuilder private var outerRing: some View {
        if case let .selector(items, index) = hud {
            DialSelectionRing(
                items: items, layout: DialRingLayout(count: items.count, selectedIndex: index, position: ringPosition, mode: rotationMode),
                thickness: thickness, diameter: diameter, fanAngle: fanAngle, panAngle: panAngle, accent: effectiveThemeStyle
            )
        } else {
            DialSelectionRing(
                items: actions, layout: DialRingLayout(count: actions.count, selectedIndex: normalizedSelectedIndex, position: selectionPosition, mode: rotationMode),
                thickness: thickness, diameter: diameter, fanAngle: fanAngle, panAngle: panAngle, accent: effectiveThemeStyle,
                surface: surface
            )
        }
    }

    private var centerAnimation: Animation {
        if reduceMotion {
            return .easeOut(duration: 0.15)
        }
        return isPresented
            ? .smooth(duration: 0.18)
            : .smooth(duration: 0.14).delay(0.035)
    }

    private var effectiveThemeStyle: AnyShapeStyle {
        colorOverride.map(AnyShapeStyle.init) ?? theme.accentStyle
    }

    private var centerContent: some View {
        HUDReadoutLayout(size: stageSize) {
            if let adapterReadout {
                ActionHUDReadout(hud: adapterReadout, size: stageSize)
            } else {
                ActionHUDSymbol(symbol: selectedAction?.symbol ?? .hockeyPuck, size: min(28, stageSize * 0.24))
            }
        } detail: {
            Text(selectedAction?.name ?? "Dial")
                .font(.caption.weight(.medium))
                .foregroundStyle(surface == .tool ? .secondary : .primary)
                .contentTransition(reduceMotion ? .opacity : .numericText())
        }
    }

    private var selectedAction: DialAction? {
        guard actions.indices.contains(normalizedSelectedIndex) else { return nil }
        return actions[normalizedSelectedIndex]
    }

    private var normalizedSelectedIndex: Int {
        guard !actions.isEmpty else { return 0 }
        return (selectedIndex % actions.count + actions.count) % actions.count
    }

    private var ringCount: Int {
        if case let .selector(items, _) = hud { return items.count }
        return actions.count
    }

    private var ringPosition: Int {
        if case let .selector(_, index) = hud { return selectorPosition ?? index }
        return selectionPosition
    }

    private var fanAngle: Double {
        previewFanAngle ?? DialMenuGeometry.fanAngle(
            selectionPosition: ringPosition,
            actionCount: ringCount,
            mode: rotationMode
        )
    }

    private var panAngle: Double {
        previewPanAngle ?? DialMenuGeometry.panAngle(
            selectionPosition: ringPosition,
            actionCount: ringCount,
            mode: rotationMode
        )
    }
}

private enum DialMenuSurface {
    case tool, center, full

    var depth: CGFloat {
        switch self {
        case .tool: 0
        case .center: 3
        case .full: 4
        }
    }
}

#if DEBUG
    private struct CommandKeycap: View {
        let color: Color
        let stageSize: CGFloat
        let diameter: CGFloat
        let surface: DialMenuSurface
        let travel: CGFloat

        private var full: Bool { surface == .full }

        var body: some View {
            let size = full ? diameter : stageSize
            let bevel = min(5, size * 0.04)
            ZStack {
                Circle()
                    .fill(color)
                    .overlay(Circle().fill(.black.opacity(0.28)))
                    .offset(y: surface.depth)
                    .shadow(color: .black.opacity(0.16), radius: max(0, surface.depth - travel) * 0.6, y: 1)

                Circle()
                    .fill(color)
                    .overlay {
                        Circle().fill(LinearGradient(
                            colors: [.white.opacity(0.13), .clear, .black.opacity(0.08)],
                            startPoint: .top, endPoint: .bottom
                        ))
                    }
                    .overlay {
                        // Light rolls over a curved lip rather than tracing a hard outline.
                        Circle().fill(LinearGradient(
                            colors: [.white.opacity(0.55), .clear, .black.opacity(0.25)],
                            startPoint: .top, endPoint: .bottom
                        ))
                        .mask(RadialGradient(
                            colors: [.clear, .white.opacity(0.26), .white, .white.opacity(0.36)],
                            center: .center, startRadius: size / 2 - bevel, endRadius: size / 2
                        ))
                    }
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.4))
                            .frame(width: stageSize, height: stageSize)
                            .opacity(full ? 1 : 0)
                    }
                    .offset(y: travel)
            }
            .frame(width: size, height: size)
            .opacity(surface == .tool ? 0 : 1)
            .accessibilityHidden(true)
        }
    }
#endif

private protocol DialRingItem {
    var name: String { get }
    var symbol: SFSymbol { get }
}

extension DialAction: DialRingItem {}
extension DialAdapterChoice: DialRingItem {}

private struct DialSelectionRing<Item: DialRingItem>: View {
    let items: [Item]
    let layout: DialRingLayout
    let thickness: CGFloat
    let diameter: CGFloat
    let fanAngle: Double
    let panAngle: Double
    let accent: AnyShapeStyle
    var surface = DialMenuSurface.tool
    private var inverted: Bool { surface == .full }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = layout.slots
        let radius = (diameter - thickness) / 2
        ZStack {
            if count > 0 {
                DialMenuSegment(
                    angle: -90, sweep: DialMenuGeometry.selectionSweep(count: count),
                    ringThickness: thickness, edgePadding: 5,
                    tangentialPadding: count == 1 ? 0 : 3, cornerRadius: 5,
                    buttonProgress: surface == .tool ? 0 : 1
                )
                .fill(inverted ? AnyShapeStyle(.white) : accent)
                .animation(reduceMotion ? nil : .smooth(duration: 0.15), value: surface)
                .rotationEffect(.degrees(count == 1 ? 0 : fanAngle + 90))
            }
            if layout.hasPortal {
                PortalIcons(
                    items: items, layout: layout, radius: radius, thickness: thickness,
                    position: Double(layout.position), fanAngle: fanAngle, inverted: inverted
                )
                .id(layout.mode)
                .transition(.opacity)
            } else {
                ZStack {
                    ForEach(0 ..< count, id: \.self) { slot in
                        if let index = layout.item(at: slot) {
                            let item = items[index]
                            let selected = index == layout.selectedIndex
                            Image(systemSymbol: item.symbol)
                                .font(.system(size: selected ? 14 : 12, weight: .semibold))
                                .foregroundStyle(selected ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary.opacity(0.8))
                                .frame(width: 24, height: 24)
                                .rotationEffect(.degrees(-panAngle))
                                .contentTransition(.symbolEffect(.replace))
                                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: item.symbol)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                                .offset(DialMenuGeometry.iconOffset(index: slot, actionCount: count, radius: radius))
                                .accessibilityLabel(Text(verbatim: item.name))
                        }
                    }
                }
                .rotationEffect(.degrees(panAngle))
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

private struct PortalIcons<Item: DialRingItem>: View, @MainActor Animatable {
    let items: [Item]
    let layout: DialRingLayout
    let radius: CGFloat
    let thickness: CGFloat
    var position: Double
    var fanAngle: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(position, fanAngle) }
        set { (position, fanAngle) = (newValue.first, newValue.second) }
    }

    var inverted = false
    var body: some View {
        let nearest = Int(position.rounded()) % items.count
        let selectedIndex = nearest < 0 ? nearest + items.count : nearest
        ZStack {
            ForEach(items.indices, id: \.self) { index in
                if let placement = layout.placement(for: index, at: position) {
                    let angle = fanAngle + placement.degrees
                    let item = items[index]
                    let selected = index == selectedIndex
                    Image(systemSymbol: item.symbol)
                        .font(.system(size: selected ? 14 : 12, weight: .semibold))
                        .foregroundStyle(inverted ? (selected ? Color.black : Color.white.opacity(0.8)) : (selected ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary.opacity(0.8)))
                        .frame(width: 24, height: 24)
                        .blur(radius: 1.5 * placement.compression)
                        .opacity(1 - 0.38 * placement.compression)
                        .rotationEffect(.degrees(-angle))
                        .scaleEffect(x: placement.radialScale, y: placement.tangentialScale)
                        .offset(x: radius - thickness * 0.32 * placement.pull * placement.pull)
                        .rotationEffect(.degrees(angle))
                        .transition(.identity)
                        .accessibilityLabel(Text(verbatim: item.name))
                        .accessibilityHidden(placement.isCompressed)
                }
            }
        }
        .transaction { $0.animation = nil }
    }
}
