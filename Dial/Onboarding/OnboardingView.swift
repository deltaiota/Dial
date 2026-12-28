import AppKit
import Defaults
import Luminare
import SFSafeSymbols
import SwiftUI

struct OnboardingView: View {
    @Bindable var model: OnboardingModel

    @Default(.dialMenuSensitivity) private var sensitivity
    @Default(.globalHapticsEnabled) private var hapticsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var acceptsKeyboardInput: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 28) {
                dialPreview
                    .frame(width: 252)
                setupContent
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(30)
            Divider()
            footer
        }
        .frame(width: 718, height: 448)
        .luminareTint(overridingWith: ThemeColorController.shared.primary)
        .background(.background)
        .focusable()
        .focused($acceptsKeyboardInput)
        .onMoveCommand { direction in
            switch direction {
            case .left, .up: model.rotate(-1)
            case .right, .down: model.rotate(1)
            @unknown default: break
            }
        }
        .onAppear {
            acceptsKeyboardInput = true
            model.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }

    private var header: some View {
        VStack(spacing: 5) {
            Text("Set up Dial")
                .font(.title2.weight(.semibold))
            Text("Turn the dial to choose a setting. Press to change it.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private var dialPreview: some View {
        VStack(spacing: 22) {
            DialMenuContentView(
                actions: model.actions,
                selectedIndex: model.selectedIndex,
                selectionPosition: model.selectionPosition,
                rotationMode: .selectionFan,
                isPresented: true,
                buttonDown: model.buttonDown,
                hud: model.isEditingSensitivity ? previewHUD : nil
            )
            .accessibilityHidden(true)

            HStack(spacing: 5) {
                ForEach(OnboardingModel.Step.allCases) { step in
                    Button {
                        model.select(step)
                    } label: {
                        Image(systemSymbol: step.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(step == model.selectedStep ? Color.white : Color.secondary)
                            .frame(width: 28, height: 24)
                            .background(
                                step == model.selectedStep ? Color.accentColor : Color.secondary.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(step.title)
                    .accessibilityLabel(Text(step.title))
                    .accessibilityAddTraits(step == model.selectedStep ? .isSelected : [])
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: model.selectedIndex)
    }

    private var setupContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.selectedStep.title)
                    .font(.title3.weight(.semibold))
                Text(model.selectedStep.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Group {
                switch model.selectedStep {
                case .device: deviceControl
                case .accessibility: accessibilityControl
                case .sensitivity: sensitivityControl
                case .haptics: hapticsControl
                case .launchAtLogin: launchAtLoginControl
                case .finish: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(model.selectedStep)
    }

    private var deviceControl: some View {
        HStack {
            Image(systemSymbol: model.deviceIsConnected ? .checkmarkCircleFill : .hockeyPuckFill)
            if model.deviceIsConnected { Text("Surface Dial connected") } else { Text("Waiting for Surface Dial") }
        }
        .foregroundStyle(model.deviceIsConnected ? Color.green : Color.secondary)
    }

    private var accessibilityControl: some View {
        HStack {
            Image(systemSymbol: model.accessibilityIsGranted ? .checkmarkSealFill : .accessibility)
            if model.accessibilityIsGranted { Text("Access Granted") } else { Text("Not granted") }
        }
        .foregroundStyle(model.accessibilityIsGranted ? Color.green : Color.secondary)
    }

    private var sensitivityControl: some View {
        LuminareSection {
            LuminareSlider(
                "Menu sensitivity",
                value: $sensitivity,
                in: 0.1 ... 10,
                format: .number.precision(.fractionLength(1))
            )
            .luminareRoundingBehavior(top: true, bottom: true)
        }
    }

    private var hapticsControl: some View {
        LuminareSection {
            LuminareToggle("Haptic feedback", isOn: $hapticsEnabled)
                .luminareRoundingBehavior(top: true, bottom: false)
            LuminareButtonRow {
                Button("Test Haptic") {
                    model.testHaptic()
                }
                .disabled(!hapticsEnabled || !model.deviceIsConnected)
            }
            .luminareRoundingBehavior(top: false, bottom: true)
        }
    }

    private var launchAtLoginControl: some View {
        LuminareSection {
            LuminareToggle(
                "Launch at login",
                isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { if $0 != model.launchAtLogin { model.activateSelection() } }
                )
            )
            .luminareRoundingBehavior(top: true, bottom: true)
        }
    }

    private var footer: some View {
        HStack {
            Button { model.skip() } label: {
                Text("Skip Setup").padding(.horizontal, 12)
            }
            .buttonStyle(.luminare)
            .fixedSize()

            Spacer()

            Button { model.activateSelection() } label: {
                Text(continueTitle).padding(.horizontal, 12)
            }
            .buttonStyle(.luminare(overrideUseMainStyle: true))
            .fixedSize()
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var isSatisfied: Bool {
        model.selectedStep == .device && model.deviceIsConnected || model.selectedStep == .accessibility && model.accessibilityIsGranted
    }

    private var continueTitle: String {
        if isSatisfied { return String(localized: "Continue") }
        return switch model.selectedStep {
        case .device: String(localized: "Reconnect")
        case .accessibility: String(localized: "Request Access…")
        case .sensitivity where model.isEditingSensitivity: String(localized: "Done Adjusting")
        case .sensitivity: String(localized: "Adjust with Dial")
        case .haptics: hapticsEnabled ? String(localized: "Turn Haptics Off") : String(localized: "Turn Haptics On")
        case .launchAtLogin: model.launchAtLogin ? String(localized: "Don't Launch at Login") : String(localized: "Launch at Login")
        case .finish: String(localized: "Start Using Dial")
        }
    }

    private var previewHUD: ActionHUD {
        .gauge(.init(
            value: Float((sensitivity - 0.1) / 9.9),
            icon: .symbol(.rotateRight),
            readout: sensitivity.formatted(.number.precision(.fractionLength(1))),
            label: String(localized: "Sensitivity"),
            style: .position
        ))
    }
}
