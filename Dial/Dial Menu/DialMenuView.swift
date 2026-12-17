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
            adapterDisplayValue: router.adapterDisplayValue,
            adapterDisplaySubtitle: router.adapterDisplaySubtitle,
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
    let adapterDisplayValue: String?
    let adapterDisplaySubtitle: String?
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
        adapterDisplayValue: String? = nil,
        adapterDisplaySubtitle: String? = nil,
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
        self.adapterDisplayValue = adapterDisplayValue
        self.adapterDisplaySubtitle = adapterDisplaySubtitle
        self.previewFanAngle = previewFanAngle
        self.previewPanAngle = previewPanAngle
        self.animatesPanRotation = animatesPanRotation
        self.isPresented = isPresented
        self.colorOverride = colorOverride
        self.hud = hud
    }

    var body: some View {
        ZStack {
            ZStack {
                DialGlassPlate(layer: .base)
                if case let .hue(hue) = hud {
                    HueRing(hue: hue, thickness: thickness, diameter: diameter)
                } else if hud == nil {
                    outerRing
                }
                Circle()
                    .stroke(.black.opacity(0.18), lineWidth: 4)
                    .blur(radius: 4)
                    .offset(y: 2)
                    .padding(thickness)
            }
            .frame(width: diameter, height: diameter)
            .scaleEffect(reduceMotion || expanded ? 1 : stageSize / diameter)
            .opacity(expanded ? 1 : 0)
            .animation(ringAnimation, value: expanded)
            .animation(.easeOut(duration: 0.14), value: hud == nil)

            centralCircle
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

    private var expanded: Bool {
        isPresented && (hud?.usesOuterPlate ?? true)
    }

    private var centralCircle: some View {
        ZStack {
            DialGlassPlate(layer: .stage)
            if let hud {
                ActionTrack(hud: hud, size: stageSize, accent: effectiveThemeStyle)
            }
            centerContent
        }
        .frame(width: stageSize, height: stageSize)
        .animation(.easeOut(duration: 0.14), value: hud == nil)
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
        return expanded ? .smooth(duration: 0.24) : .smooth(duration: 0.16)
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
        let iconSize = min(28, stageSize * 0.24)
        return VStack(spacing: stageSize * 0.04) {
            if case let .hue(hue) = hud {
                Circle()
                    .fill(Color(hue: hue, saturation: 1, brightness: 1))
                    .frame(width: stageSize * 0.45, height: stageSize * 0.45)
            } else if hud == nil, let adapterDisplayValue {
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
                Image(systemSymbol: hud?.symbol ?? selectedAction?.symbol ?? .hockeyPuck)
                    .font(.system(size: iconSize, weight: .semibold))
                    .frame(width: 32, height: iconSize + 4)
                    .foregroundStyle(.primary)
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    .animation(.easeOut(duration: 0.16), value: hud?.symbol)
            }

            switch hud {
            case let .gauge(gauge):
                Text(gauge.value, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: stageSize * 0.16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            case let .hue(hue):
                Text(Measurement(value: hue * 360, unit: UnitAngle.degrees), format: .measurement(
                    width: .narrow, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))
                ))
                .monospacedDigit()
            case .steps:
                EmptyView()
            case nil:
                Text(selectedAction?.name ?? "Dial")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
            }
        }
        .frame(width: stageSize - 20)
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
