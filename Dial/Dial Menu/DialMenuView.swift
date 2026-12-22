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
        DialMenuContentView(
            actions: router.actions,
            selectedIndex: router.selectedIndex,
            selectionPosition: router.selectionPosition,
            menuScope: router.menuScope,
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
    let menuScope: ActionSelection.Scope?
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
        menuScope: ActionSelection.Scope? = nil,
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
        self.menuScope = menuScope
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

    var body: some View {
        ZStack {
            ActionHUDExpandedStage(size: stageSize, thickness: thickness, hud: hud, isPresented: isPresented, rotationMode: rotationMode) {
                outerRing
            }

            ActionHUDStage(size: stageSize, hud: hud, accent: effectiveThemeStyle, buttonDown: buttonDown) {
                centerContent
            }
            .scaleEffect(reduceMotion || isPresented ? 1 : 0.94)
            .opacity(isPresented ? 1 : 0)
            .animation(centerAnimation, value: isPresented)
            .zIndex(1)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(.circle)
        .fixedSize()
        .animation(ringAnimation, value: fanAngle)
        .animation(animatesPanRotation ? ringAnimation : nil, value: panAngle)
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
                thickness: thickness, diameter: diameter, fanAngle: fanAngle, panAngle: panAngle, accent: effectiveThemeStyle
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
            VStack(spacing: 2) {
                Text(selectedAction?.name ?? "Dial")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                if let menuScope {
                    HStack(spacing: 3) {
                        if selectedAction?.isQuickAction == true {
                            Image(systemSymbol: .starFill).accessibilityLabel("Quick action")
                        }
                        switch menuScope {
                        case .all: Text("All actions")
                        case .quick: Text("Quick set")
                        case .emptyQuick: Text("No quick actions")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = layout.slots
        let radius = (diameter - thickness) / 2
        ZStack {
            if count > 0 {
                DialMenuSegment(
                    angle: count == 1 ? -90 : fanAngle,
                    sweep: DialMenuGeometry.selectionSweep(count: count),
                    ringThickness: thickness, edgePadding: 5,
                    tangentialPadding: count == 1 ? 0 : 3, cornerRadius: 5
                )
                .fill(accent)
            }
            if layout.hasPortal {
                PortalIcons(
                    items: items, layout: layout, radius: radius, thickness: thickness,
                    position: Double(layout.position), fanAngle: fanAngle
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
                        .foregroundStyle(selected ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary.opacity(0.8))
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
