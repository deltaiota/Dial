import Defaults
import SwiftUI

struct DialMenuView: View {
    @Bindable var router: ActionRouter
    let isSettingsPreview: Bool

    @Default(.dialMenuThickness) private var thickness

    private let theme = ThemeColorController.shared
    private let diameter: CGFloat = 200

    init(
        router: ActionRouter = .shared,
        isSettingsPreview: Bool = false
    ) {
        self.router = router
        self.isSettingsPreview = isSettingsPreview
    }

    var body: some View {
        ZStack {
            ZStack {
                VisualEffectView(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    state: .active
                )

                DialMenuSegment(angle: selectionAngle, sweep: selectionSweep)
                    .strokeBorder(
                        theme.menuStyle,
                        style: StrokeStyle(
                            lineWidth: thickness,
                            lineCap: .butt,
                            lineJoin: .round
                        )
                    )
                    .padding(1)

                Circle()
                    .stroke(.quinary, lineWidth: 2)

                Circle()
                    .stroke(.quinary, lineWidth: 2)
                    .padding(thickness)
            }
            .mask {
                Circle()
            }

            actionIcons
            centerContent
        }
        .frame(width: diameter, height: diameter)
        .contentShape(.circle)
        .shadow(radius: 10)
        .fixedSize()
        .animation(.smooth(duration: 0.24), value: router.selectionPosition)
        .animation(.smooth(duration: 0.2), value: router.currentAction?.id)
    }

    private var actionIcons: some View {
        ZStack {
            ForEach(router.actions.indices, id: \.self) { index in
                let action = router.actions[index]
                let isSelected = action.id == router.currentAction?.id

                Image(systemName: action.symbolName)
                    .font(.system(size: isSelected ? 13 : 11, weight: .semibold))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.8)))
                    .frame(width: 20, height: 20)
                    .background {
                        if isSelected {
                            Circle()
                                .fill(.black.opacity(0.18))
                        }
                    }
                    .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
                    .offset(iconOffset(for: index))
                    .accessibilityLabel(action.name)
            }
        }
    }

    private var centerContent: some View {
        VStack(spacing: 6) {
            if let value = router.adapterDisplayValue {
                VStack(spacing: 2) {
                    Text(value)
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                        .lineLimit(1)
                    if let subtitle = router.adapterDisplaySubtitle {
                        Text(subtitle)
                            .font(.caption2)
                            .lineLimit(1)
                    }
                }
            } else {
                Image(systemName: router.currentAction?.symbolName ?? "dial.medium")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(theme.menuStyle)
            }

            Text(router.currentAction?.name ?? "Dial")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: max(40, diameter - thickness * 2 - 20))
    }

    private func iconOffset(for index: Int) -> CGSize {
        DialMenuGeometry.iconOffset(
            index: index,
            actionCount: router.actions.count,
            radius: diameter / 2 - thickness / 2 - 3
        )
    }

    private var selectionAngle: Double {
        DialMenuGeometry.angle(
            selectionPosition: router.selectionPosition,
            actionCount: router.actions.count
        )
    }

    private var selectionSweep: Double {
        360 / Double(max(router.actions.count, 1))
    }
}
