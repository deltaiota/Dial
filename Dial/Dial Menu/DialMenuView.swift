import Defaults
import SwiftUI

struct DialMenuView: View {
    @Bindable var router: ActionRouter
    let isSettingsPreview: Bool

    @Default(.dialMenuThickness) private var thickness

    private let diameter: CGFloat = 100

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
                        .tint,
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

            centerContent
        }
        .frame(width: diameter, height: diameter)
        .contentShape(.circle)
        .shadow(radius: 10)
        .fixedSize()
        .animation(.smooth(duration: 0.24), value: router.selectionPosition)
    }

    @ViewBuilder
    private var centerContent: some View {
        if let value = router.adapterDisplayValue {
            VStack(spacing: 2) {
                Text(value)
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .lineLimit(1)
                if let subtitle = router.adapterDisplaySubtitle {
                    Text(subtitle)
                        .font(.system(size: 7))
                        .lineLimit(1)
                }
            }
            .frame(width: max(20, diameter - thickness * 2 - 6))
        } else {
            Image(systemName: router.currentAction?.symbolName ?? "dial.medium")
                .font(.system(size: 18, weight: .semibold))
        }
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
