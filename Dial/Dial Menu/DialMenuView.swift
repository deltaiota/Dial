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
    var hud: ActionHUD?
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
            rotationMode: rotationMode,
            adapterReadout: router.adapterReadout,
            isPresented: visibility.isPresented,
            hud: visibility.hud
        )
    }
}

struct DialMenuContentView: View {
    let actions: [DialAction]
    let selectedIndex: Int
    let selectionPosition: Int
    let rotationMode: DialMenuRotationMode
    let adapterReadout: ActionHUD?
    var previewFanAngle: Double?
    var previewPanAngle: Double?
    var colorOverride: Color?
    var animatesPanRotation: Bool
    var isPresented: Bool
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
        rotationMode: DialMenuRotationMode,
        adapterReadout: ActionHUD? = nil,
        previewFanAngle: Double? = nil,
        previewPanAngle: Double? = nil,
        animatesPanRotation: Bool = true,
        isPresented: Bool = true,
        colorOverride: Color? = nil,
        hud: ActionHUD? = nil
    ) {
        self.actions = actions
        self.selectedIndex = selectedIndex
        self.selectionPosition = selectionPosition
        self.rotationMode = rotationMode
        self.adapterReadout = adapterReadout
        self.previewFanAngle = previewFanAngle
        self.previewPanAngle = previewPanAngle
        self.animatesPanRotation = animatesPanRotation
        self.isPresented = isPresented
        self.colorOverride = colorOverride
        self.hud = hud
    }

    var body: some View {
        ZStack {
            ActionHubExpandedStage(size: stageSize, thickness: thickness, hud: hud, isPresented: isPresented) {
                outerRing
            }

            ActionHubStage(size: stageSize, hud: hud, accent: effectiveThemeStyle) {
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
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: fanAngle)
        .animation(reduceMotion || !animatesPanRotation ? nil : .smooth(duration: 0.24), value: panAngle)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: selectedAction?.id)
    }

    @ViewBuilder private var outerRing: some View {
        if case let .selector(items, index) = hud {
            DialSelectionRing(
                items: items, selectedIndex: index, thickness: thickness, diameter: diameter,
                fanAngle: DialMenuGeometry.angle(selectionPosition: index, actionCount: items.count),
                panAngle: 0, mode: .selectionFan, accent: effectiveThemeStyle
            )
        } else {
            DialSelectionRing(
                items: actions, selectedIndex: normalizedSelectedIndex, thickness: thickness, diameter: diameter,
                fanAngle: fanAngle, panAngle: panAngle, mode: rotationMode, accent: effectiveThemeStyle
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
        ActionHubReadout(size: stageSize) {
            if let adapterReadout {
                ActionHUDReadout(hud: adapterReadout, size: stageSize)
            } else {
                ActionHubSymbol(symbol: selectedAction?.symbol ?? .hockeyPuck, size: min(28, stageSize * 0.24))
            }
        } detail: {
            Text(selectedAction?.name ?? "Dial")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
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

    private var fanAngle: Double {
        previewFanAngle ?? DialMenuGeometry.fanAngle(
            selectionPosition: selectionPosition,
            actionCount: actions.count,
            mode: rotationMode
        )
    }

    private var panAngle: Double {
        previewPanAngle ?? DialMenuGeometry.panAngle(
            selectionPosition: selectionPosition,
            actionCount: actions.count,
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
    let selectedIndex: Int
    let thickness: CGFloat
    let diameter: CGFloat
    let fanAngle: Double
    let panAngle: Double
    let mode: DialMenuRotationMode
    let accent: AnyShapeStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = items.count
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
            ZStack {
                ForEach(items.indices, id: \.self) { slot in
                    let index = mode == .selectionFan ? slot : (count - slot) % count
                    let item = items[index]
                    let selected = index == selectedIndex
                    Image(systemSymbol: item.symbol)
                        .font(.system(size: selected ? 14 : 12, weight: .semibold))
                        .foregroundStyle(selected ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary.opacity(0.8))
                        .shadow(color: selected ? .black.opacity(0.55) : .clear, radius: selected ? 1 : 0)
                        .frame(width: 24, height: 24)
                        .rotationEffect(.degrees(-panAngle))
                        .offset(DialMenuGeometry.iconOffset(index: slot, actionCount: count, radius: (diameter - thickness) / 2))
                        .contentTransition(.symbolEffect(.replace))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: item.symbol)
                        .accessibilityLabel(Text(verbatim: item.name))
                }
            }
            .rotationEffect(.degrees(panAngle))
        }
        .frame(width: diameter, height: diameter)
    }
}
