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
            adapterDisplayValue: router.adapterDisplayValue,
            adapterDisplaySubtitle: router.adapterDisplaySubtitle,
            isPresented: visibility.isPresented
        )
    }
}

struct DialMenuContentView: View {
    let actions: [DialAction]
    let selectedIndex: Int
    let selectionPosition: Int
    let rotationMode: DialMenuRotationMode
    let adapterDisplayValue: String?
    let adapterDisplaySubtitle: String?
    var previewFanAngle: Double?
    var previewPanAngle: Double?
    var colorOverride: Color?
    var animatesPanRotation: Bool
    var isPresented: Bool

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
        adapterDisplayValue: String? = nil,
        adapterDisplaySubtitle: String? = nil,
        previewFanAngle: Double? = nil,
        previewPanAngle: Double? = nil,
        animatesPanRotation: Bool = true,
        isPresented: Bool = true,
        colorOverride: Color? = nil
    ) {
        self.actions = actions
        self.selectedIndex = selectedIndex
        self.selectionPosition = selectionPosition
        self.rotationMode = rotationMode
        self.adapterDisplayValue = adapterDisplayValue
        self.adapterDisplaySubtitle = adapterDisplaySubtitle
        self.previewFanAngle = previewFanAngle
        self.previewPanAngle = previewPanAngle
        self.animatesPanRotation = animatesPanRotation
        self.isPresented = isPresented
        self.colorOverride = colorOverride
    }

    var body: some View {
        ZStack {
            outerRing
                .compositingGroup()
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                .scaleEffect(reduceMotion || isPresented ? 1 : collapsedRingScale)
                .opacity(isPresented ? 1 : 0)
                .animation(ringAnimation, value: isPresented)

            centralCircle
                .compositingGroup()
                .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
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
            Circle()
                .strokeBorder(.regularMaterial, lineWidth: thickness)

            DialMenuSegment(
                angle: fanAngle,
                sweep: selectionSweep,
                ringThickness: thickness,
                edgePadding: 5,
                tangentialPadding: 3,
                cornerRadius: 5
            )
            .fill(effectiveThemeStyle)

            Circle()
                .strokeBorder(.quinary, lineWidth: 1)

            Circle()
                .stroke(.quinary, lineWidth: 1)
                .padding(thickness)

            actionIcons
        }
        .frame(width: diameter, height: diameter)
    }

    private var centralCircle: some View {
        ZStack {
            Circle()
                .fill(.regularMaterial)
            centerContent
        }
        .frame(width: innerDiameter, height: innerDiameter)
    }

    private var innerDiameter: CGFloat {
        stageSize
    }

    private var collapsedRingScale: CGFloat {
        innerDiameter / diameter
    }

    private var centerAnimation: Animation {
        if reduceMotion {
            return .easeOut(duration: 0.15)
        }
        return isPresented
            ? .smooth(duration: 0.18)
            : .smooth(duration: 0.14).delay(0.035)
    }

    private var ringAnimation: Animation {
        if reduceMotion {
            return .easeOut(duration: 0.15)
        }
        return isPresented
            ? .smooth(duration: 0.22).delay(0.035)
            : .smooth(duration: 0.16)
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
        VStack(spacing: 6) {
            if let adapterDisplayValue {
                VStack(spacing: 2) {
                    Text(adapterDisplayValue)
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                        .lineLimit(1)
                    if let adapterDisplaySubtitle {
                        Text(adapterDisplaySubtitle)
                            .font(.caption2)
                            .lineLimit(1)
                    }
                }
            } else {
                Image(systemSymbol: selectedAction?.symbol ?? .hockeyPuck)
                    .font(.system(size: 28, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .foregroundStyle(.primary)
                    .contentTransition(.symbolEffect(.replace))
            }

            Text(selectedAction?.name ?? "Dial")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .frame(width: max(40, diameter - thickness * 2 - 20))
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
