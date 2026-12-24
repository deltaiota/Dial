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
    var snap: DialMenuPlacement.Snap?
    let flow = DialEdgeFlow()
    var offset = CGSize.zero
    var buttonDown = false
    var dismissalArmed = false
    var exitingMenu: ActionSelection?
    var detentFraction = 0.0
    @ObservationIgnored var detentDelta = 0
    private(set) var selectorPosition = 0
    var hud: ActionHUD? {
        didSet {
            defer { detentDelta = 0 }
            switch hud {
            case let .selector(items, index):
                if case let .selector(previous, _) = oldValue, previous == items {
                    selectorPosition = unwrapped(index, count: items.count)
                } else {
                    selectorPosition = index
                }
            case let .steps(symbol, points):
                if points.wraps, case let .steps(oldSymbol, previous) = oldValue,
                   previous.wraps, previous.count == points.count, oldSymbol == symbol {
                    selectorPosition = unwrapped(points.position, count: points.count)
                } else {
                    selectorPosition = points.position
                }
            default: break
            }
        }
    }

    private func unwrapped(_ index: Int, count: Int) -> Int {
        // Use input direction to disambiguate a half-turn, but never predict an adapter's selection.
        let target = selectorPosition + detentDelta
        if (target % count + count) % count == index { return target }
        return DialRingLayout.nearestPosition(index: index, count: count, relativeTo: selectorPosition)
    }
}

struct DialMenuView: View {
    @Bindable var router: ActionRouter
    let visibility: DialMenuVisibilityState

    init(
        router: ActionRouter = .shared,
        visibility: DialMenuVisibilityState
    ) {
        self.router = router
        self.visibility = visibility
    }

    var body: some View {
        DialMenuPresentation(
            selection: visibility.exitingMenu ?? router.selection, visibility: visibility,
            snap: visibility.snap, adapterReadout: router.adapterReadout
        )
    }
}

struct DialMenuPresentation: View {
    let selection: ActionSelection
    let visibility: DialMenuVisibilityState
    let snap: DialMenuPlacement.Snap?
    var adapterReadout: ActionHUD?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Default(.dialMenuRotationMode) private var rotationMode

    var body: some View {
        let passage = reduceMotion ? nil : snap
        DialMenuContentView(
            actions: selection.actions,
            selectedIndex: selection.index,
            selectionPosition: selection.position,
            selectorPosition: visibility.selectorPosition,
            rotationMode: rotationMode,
            adapterReadout: adapterReadout,
            isPresented: passage != nil || visibility.isPresented,
            buttonDown: visibility.buttonDown && !visibility.dismissalArmed,
            dismissalArmed: visibility.dismissalArmed,
            hud: visibility.hud
        )
        .environment(visibility)
        .modifier(EdgePassage(snap: passage, progress: passage == nil || visibility.isPresented ? 1 : 0))
        .animation(
            passage == nil ? nil : .easeOut(duration: visibility.isPresented ? 0.29 : 0.18),
            value: visibility.isPresented
        )
        .offset(visibility.offset)
        .background {
            if visibility.isPresented, let snap {
                DialEdgeLight(snap: snap, reduceMotion: reduceMotion, flow: visibility.flow)
                    .transition(.asymmetric(
                        insertion: .identity,
                        removal: .opacity.animation(.easeOut(duration: 0.1).delay(reduceMotion ? 0 : 0.09))
                    ))
            }
        }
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
    let dismissalArmed: Bool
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
        dismissalArmed: Bool = false,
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
        self.dismissalArmed = dismissalArmed
        self.colorOverride = colorOverride
        self.hud = hud
    }

    private var surface: DialMenuSurface {
        if hud == nil, let dismissal = selectedAction?.commandDismissal { return dismissal == .keepOpen ? .center : .full }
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
                    .animation(ringAnimation, value: fanAngle)
                    .animation(animatesPanRotation ? ringAnimation : nil, value: panAngle)
                    .background {
                        if actions.contains(where: \.isCommand) {
                            CommandKeycap(
                                color: theme.primary, stageSize: stageSize, diameter: diameter,
                                surface: surface, travel: travel
                            )
                            .animation(pressAnimation, value: buttonDown)
                        }
                    }
                    .offset(y: surface == .full ? travel : 0)
            }
            .animation(pressAnimation, value: buttonDown)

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
                surface: surface, dismissalArmed: dismissalArmed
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
            if dismissalArmed {
                ActionHUDSymbol(symbol: .xmark, size: min(24, stageSize * 0.21))
                    .accessibilityHidden(true)
            } else if let adapterReadout {
                ActionHUDReadout(hud: adapterReadout, size: stageSize)
            } else {
                ActionHUDSymbol(symbol: selectedAction?.symbol ?? .hockeyPuck, size: min(28, stageSize * 0.24))
            }
        } detail: {
            (dismissalArmed ? Text("Release to close") : Text(verbatim: selectedAction?.name ?? "Dial"))
                .font(.caption.weight(.medium))
                .foregroundStyle(surface == .tool && !dismissalArmed ? .secondary : .primary)
                .contentTransition(reduceMotion || dismissalArmed ? .opacity : .numericText())
        }
        .animation(.easeOut(duration: 0.12), value: dismissalArmed)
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
                .offset(y: full ? surface.depth - travel : surface.depth)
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
                        colors: [.clear, .white.opacity(0.12), .white.opacity(0.45), .white.opacity(0.85)],
                        center: .center, startRadius: size / 2 - bevel, endRadius: size / 2
                    ))
                }
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.4))
                        .frame(width: stageSize, height: stageSize)
                        .opacity(full ? 1 : 0)
                }
                .offset(y: full ? 0 : travel)
        }
        .frame(width: size, height: size)
        .opacity(surface == .tool ? 0 : 1)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Isolate the short pull from the longer snap, so new reports can't restart a step animation.
    func detentRotation(_ degrees: Double) -> some View {
        animation(.smooth(duration: 0.1)) { $0.rotationEffect(.degrees(degrees)) }
    }
}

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
    var dismissalArmed = false
    private var inverted: Bool { surface == .full }
    private var selectedInk: Color {
        if dismissalArmed { return Color(nsColor: .unemphasizedSelectedTextColor) }
        return inverted ? .black : Color(nsColor: .alternateSelectedControlTextColor)
    }

    private var highlight: AnyShapeStyle {
        if dismissalArmed { return AnyShapeStyle(Color(nsColor: .unemphasizedSelectedContentBackgroundColor)) }
        return inverted ? AnyShapeStyle(.white) : accent
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(DialMenuVisibilityState.self) private var visibility: DialMenuVisibilityState?

    var body: some View {
        let count = layout.slots
        let radius = (diameter - thickness) / 2
        let offset = DialMenuGeometry.detentOffset(
            fraction: visibility?.detentFraction ?? 0, count: count, reduceMotion: reduceMotion
        )
        let panOffset = layout.mode == .dialPan ? offset : 0
        ZStack {
            if count > 0 {
                DialMenuSegment(
                    angle: -90, sweep: DialMenuGeometry.selectionSweep(count: count),
                    ringThickness: thickness, edgePadding: 5,
                    tangentialPadding: count == 1 ? 0 : 3, cornerRadius: 5,
                    buttonProgress: surface == .tool ? 0 : 1
                )
                .fill(highlight)
                .animation(.easeOut(duration: 0.12), value: dismissalArmed)
                .animation(reduceMotion ? nil : .smooth(duration: 0.15), value: surface)
                .rotationEffect(.degrees(count == 1 ? 0 : fanAngle + 90))
                .detentRotation(layout.mode == .selectionFan ? offset : 0)
            }
            if layout.hasPortal {
                PortalIcons(
                    items: items, layout: layout, radius: radius, thickness: thickness,
                    position: Double(layout.position), fanAngle: fanAngle, panOffset: panOffset, inverted: inverted, selectedInk: selectedInk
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
                                .resizable().scaledToFit().fontWeight(.semibold).frame(width: selected ? 16 : 14, height: selected ? 16 : 14)
                                .foregroundStyle(selected ? selectedInk : Color.primary.opacity(0.8))
                                .frame(width: 24, height: 24)
                                .rotationEffect(.degrees(-panAngle))
                                .detentRotation(-panOffset)
                                .contentTransition(.symbolEffect(.replace))
                                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: item.symbol)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                                .offset(DialMenuGeometry.iconOffset(index: slot, actionCount: count, radius: radius))
                                .accessibilityLabel(Text(verbatim: item.name))
                        }
                    }
                }
                .rotationEffect(.degrees(panAngle))
                .detentRotation(panOffset)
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
    let panOffset: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(position, fanAngle) }
        set { (position, fanAngle) = (newValue.first, newValue.second) }
    }

    let inverted: Bool
    let selectedInk: Color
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
                        .resizable().scaledToFit().fontWeight(.semibold).frame(width: selected ? 16 : 14, height: selected ? 16 : 14)
                        .foregroundStyle(selected ? selectedInk : (inverted ? Color.white : Color.primary).opacity(0.8))
                        .frame(width: 24, height: 24)
                        .blur(radius: 1.5 * placement.compression)
                        .opacity(1 - 0.38 * placement.compression)
                        .rotationEffect(.degrees(-angle))
                        .detentRotation(-panOffset)
                        .scaleEffect(x: placement.radialScale, y: placement.tangentialScale)
                        .offset(x: radius - thickness * 0.32 * placement.pull * placement.pull)
                        .rotationEffect(.degrees(angle))
                        .detentRotation(panOffset)
                        .transition(.identity)
                        .accessibilityLabel(Text(verbatim: item.name))
                        .accessibilityHidden(placement.isCompressed)
                }
            }
        }
        .transaction { $0.animation = nil }
    }
}
