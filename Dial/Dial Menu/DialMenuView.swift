import AppKit
import Defaults
import SwiftUI

struct DialMenuView: View {
    @Bindable var router: ActionRouter
    @Default(.dialMenuRotationMode) private var rotationMode

    init(router: ActionRouter = .shared) {
        self.router = router
    }

    var body: some View {
        DialMenuContentView(
            actions: router.actions,
            selectedIndex: router.selectedIndex,
            selectionPosition: router.selectionPosition,
            rotationMode: rotationMode,
            adapterDisplayValue: router.adapterDisplayValue,
            adapterDisplaySubtitle: router.adapterDisplaySubtitle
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
    var animatesPanRotation: Bool

    @Default(.dialMenuThickness) private var thickness
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let theme = ThemeColorController.shared
    private let diameter: CGFloat = 200

    init(
        actions: [DialAction],
        selectedIndex: Int,
        selectionPosition: Int,
        rotationMode: DialMenuRotationMode,
        adapterDisplayValue: String? = nil,
        adapterDisplaySubtitle: String? = nil,
        previewFanAngle: Double? = nil,
        previewPanAngle: Double? = nil,
        animatesPanRotation: Bool = true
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
    }

    var body: some View {
        ZStack {
            VisualEffectView(
                material: .hudWindow,
                blendingMode: .behindWindow,
                state: .active
            )
            .clipShape(Circle())

            DialMenuSegment(
                angle: fanAngle,
                sweep: selectionSweep,
                ringThickness: thickness,
                edgePadding: 5,
                tangentialPadding: 3,
                cornerRadius: 5
            )
            .fill(theme.primary)

            Circle()
                .strokeBorder(.quinary, lineWidth: 1)

            Circle()
                .stroke(.quinary, lineWidth: 1)
                .padding(thickness)

            actionIcons
            centerContent
        }
        .frame(width: diameter, height: diameter)
        .contentShape(.circle)
        .shadow(radius: 10)
        .fixedSize()
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: fanAngle)
        .animation(reduceMotion || !animatesPanRotation ? nil : .smooth(duration: 0.24), value: panAngle)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: selectedAction?.id)
    }

    private var actionIcons: some View {
        ZStack {
            ForEach(actions.indices, id: \.self) { slot in
                let actionIndex = actionIndex(forSlot: slot)
                let action = actions[actionIndex]
                let isSelected = actionIndex == normalizedSelectedIndex

                Image(systemName: action.symbolName)
                    .font(.system(size: isSelected ? 14 : 12, weight: .semibold))
                    .foregroundStyle(isSelected ? AnyShapeStyle(selectedIconColor) : AnyShapeStyle(.primary.opacity(0.8)))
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
                Image(systemName: selectedAction?.symbolName ?? "dial.medium")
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
