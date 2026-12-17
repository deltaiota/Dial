import AppKit
import Defaults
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

    private var outerRing: some View {
        ZStack {
            DialMenuSegment(
                angle: fanAngle,
                sweep: selectionSweep,
                ringThickness: thickness,
                edgePadding: 5,
                tangentialPadding: 3,
                cornerRadius: 5
            )
            .fill(effectiveThemeStyle)

            actionIcons
        }
        .frame(width: diameter, height: diameter)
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

    private var actionIcons: some View {
        ZStack {
            ForEach(actions.indices, id: \.self) { slot in
                let actionIndex = actionIndex(forSlot: slot)
                let action = actions[actionIndex]
                let isSelected = actionIndex == normalizedSelectedIndex

                Image(systemSymbol: action.symbol)
                    .font(.system(size: isSelected ? 14 : 12, weight: .semibold))
                    .foregroundStyle(isSelected ? AnyShapeStyle(selectedIconColor) : AnyShapeStyle(.primary.opacity(0.8)))
                    .shadow(
                        color: isSelected ? .black.opacity(0.55) : .clear,
                        radius: isSelected ? 1 : 0
                    )
                    .frame(width: 24, height: 24)
                    .rotationEffect(.degrees(-panAngle))
                    .offset(iconOffset(for: slot))
                    .contentTransition(.symbolEffect(.replace))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: action.id)
                    .accessibilityLabel(action.name)
            }
        }
        .rotationEffect(.degrees(panAngle))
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

    private func actionIndex(forSlot slot: Int) -> Int {
        guard !actions.isEmpty else { return 0 }
        return rotationMode == .selectionFan
            ? slot
            : (actions.count - slot) % actions.count
    }

    private var selectedIconColor: Color {
        Color(nsColor: .alternateSelectedControlTextColor)
    }

    private func iconOffset(for slot: Int) -> CGSize {
        DialMenuGeometry.iconOffset(
            index: slot,
            actionCount: actions.count,
            radius: diameter / 2 - thickness / 2
        )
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

    private var selectionSweep: Double {
        DialMenuGeometry.stepAngle(actionCount: actions.count)
    }
}
