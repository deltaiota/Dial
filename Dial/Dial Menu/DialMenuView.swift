import Defaults
import Luminare
import SwiftUI

struct DialMenuView: View {
    @Bindable var router: ActionRouter
    let isSettingsPreview: Bool

    @Default(.dialMenuThickness) private var thickness
    @Default(.dialMenuCornerRadius) private var cornerRadius

    init(
        router: ActionRouter = .shared,
        isSettingsPreview: Bool = false
    ) {
        self.router = router
        self.isSettingsPreview = isSettingsPreview
    }

    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, state: .active)

            Circle()
                .stroke(.white.opacity(0.12), lineWidth: thickness)

            if !router.actions.isEmpty {
                Circle()
                    .trim(from: selectedStart, to: selectedEnd)
                    .stroke(
                        AngularGradient(colors: [.cyan, .indigo, .cyan], center: .center),
                        style: StrokeStyle(lineWidth: thickness, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            VStack(spacing: 5) {
                Image(systemName: router.currentAction?.symbolName ?? "dial.medium")
                    .font(.system(size: 28, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text(router.adapterDisplayValue ?? router.currentAction?.name ?? "No Action")
                    .font(router.adapterDisplayValue == nil ? .caption.weight(.medium) : .system(.callout, design: .monospaced, weight: .semibold))
                    .lineLimit(1)
                if let subtitle = router.adapterDisplaySubtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 28)
        }
        .frame(width: 160, height: 160)
        .clipShape(.rect(cornerRadius: min(cornerRadius, 80), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: min(cornerRadius, 80), style: .continuous)
                .stroke(.white.opacity(0.15), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .padding(32)
        .fixedSize()
        .animation(.snappy(duration: 0.18), value: router.selectedIndex)
        .opacity(isSettingsPreview || router.menuIsPresented ? 1 : 0)
        .scaleEffect(isSettingsPreview || router.menuIsPresented ? 1 : 0.88)
    }

    private var selectedStart: CGFloat {
        CGFloat(router.selectedIndex) / CGFloat(max(router.actions.count, 1))
    }

    private var selectedEnd: CGFloat {
        CGFloat(router.selectedIndex + 1) / CGFloat(max(router.actions.count, 1))
    }
}
