import Defaults
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

nonisolated enum DeviceSettingsPresentation {
    enum RotationDirection: Equatable {
        case none
        case clockwise
        case counterclockwise
    }

    static func artworkOpacity(isConnected: Bool) -> Double {
        isConnected ? 1 : 0.35
    }

    static func artworkSaturation(isConnected: Bool) -> Double {
        isConnected ? 1 : 0.15
    }

    static func canTestHaptic(isConnected: Bool, hapticsEnabled: Bool) -> Bool {
        isConnected && hapticsEnabled
    }

    static func isPressed(_ report: SurfaceDialReport?) -> Bool {
        report?.buttonState == .pressed
    }

    static func rotationDirection(_ delta: Double) -> RotationDirection {
        if delta > 0 {
            return .clockwise
        }
        if delta < 0 {
            return .counterclockwise
        }
        return .none
    }
}

struct DeviceSettingsView: View {
    @State private var device = SurfaceDialDevice.shared
    @State private var detentInfoIsPresented = false

    @Default(.globalDirectionReversed) private var directionReversed
    @Default(.dialMenuSensitivity) private var sensitivity
    @Default(.globalHapticsEnabled) private var hapticsEnabled
    @Default(.steppedActionStepsPerRotation) private var steppedActionStepsPerRotation

    @Environment(\.luminareFormSpacing) private var formSpacing

    var body: some View {
        GeometryReader { geometry in
            LuminareForm {
                VStack(alignment: .leading, spacing: formSpacing) {
                    Image("DialModel")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 64)
                        .frame(maxWidth: .infinity)
                        .saturation(DeviceSettingsPresentation.artworkSaturation(isConnected: isConnected))
                        .opacity(DeviceSettingsPresentation.artworkOpacity(isConnected: isConnected))
                        .accessibilityHidden(true)
                        .animation(.smooth(duration: 0.2), value: isConnected)

                    LuminareSection {
                        LuminareButton {
                            HStack {
                                Image(systemSymbol: connectionSymbol)
                                    .foregroundStyle(connectionColor)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(connectionTitle)
                                        .font(.callout)
                                        .lineLimit(1)
                                    Text(connectionDetail)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(height: 28, alignment: .leading)
                            }
                        } content: {
                            Text("Reconnect")
                        } action: {
                            device.reconnect()
                        }
                        .luminareRoundingBehavior(top: true, bottom: true)
                    }

                    LuminareSection {
                        LuminareToggle("Reverse direction", isOn: $directionReversed)
                            .luminareRoundingBehavior(top: true)
                        LuminareSlider(
                            value: $sensitivity,
                            in: 0.1 ... 10,
                            format: .number.precision(.fractionLength(1))
                        ) { value in
                            value
                        } label: {
                            ResettableSliderLabel(title: "Sensitivity", resetTitle: "Reset sensitivity", setting: _sensitivity)
                        }

                        LuminareSlider(
                            value: $steppedActionStepsPerRotation,
                            in: SteppedRotationConfiguration.supportedStepsPerRotation,
                            sliderStep: 1,
                            format: .number.precision(.fractionLength(0))
                        ) { value in
                            HStack(spacing: 4) {
                                value
                                Text("steps").fontDesign(.monospaced)
                            }
                        } label: {
                            ResettableSliderLabel(
                                title: "Detents per rotation",
                                resetTitle: "Reset detents per rotation",
                                setting: _steppedActionStepsPerRotation
                            )
                        }

                        LuminareSectionStack(hasDividers: false) {
                            LuminareToggle("Haptic feedback", isOn: $hapticsEnabled)
                                .luminareRoundingBehavior(bottom: false)

                            LuminareButtonRow {
                                Button("Test Haptic") {
                                    device.playSteppedHaptic()
                                }
                                .disabled(!DeviceSettingsPresentation.canTestHaptic(
                                    isConnected: isConnected,
                                    hapticsEnabled: hapticsEnabled
                                ))
                            }
                            .luminareRoundingBehavior(top: false, bottom: true)
                        }
                        .luminareSectionDisableInnerPadding(true)
                        .luminareRoundingBehavior(bottom: true)
                    } header: {
                        inputHeader
                    } footer: {
                        EmptyView()
                    }

                    latestReportView
                }
                .frame(maxWidth: .infinity)
                .frame(height: max(0, geometry.size.height - 24), alignment: .top)
                .padding(12)
            }
            .luminareFormLayout(.none)
        }
        .onChange(of: hapticsEnabled) {
            if !hapticsEnabled { device.stopContinuousFeedback() }
        }
        .onChange(of: steppedActionStepsPerRotation) {
            ActionRouter.shared.setStepsPerRotation(steppedActionStepsPerRotation)
        }
    }

    private var inputHeader: some View {
        HStack(spacing: 6) {
            Text("Input")

            Button {
                detentInfoIsPresented.toggle()
            } label: {
                Image(systemSymbol: .infoCircle)
                    .foregroundStyle(.secondary)
                    .contentShape(.circle)
            }
            .buttonStyle(.luminareIcon)
            .frame(width: 18, height: 18)
            .accessibilityLabel("About rotation modes")
            .luminarePopover(
                isPresented: $detentInfoIsPresented,
                arrowEdge: .top,
                shouldHideAnchor: false
            ) {
                rotationModesPopover
            }
        }
    }

    private var rotationModesPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rotation modes")
                .font(.headline)

            rotationModeDescription(
                symbol: .waveformPath,
                title: #tk("Continuous"),
                description: #tk("Actions like scrolling respond as you turn. Dial adds small movements together and scales the result by the action’s sensitivity.")
            )

            Divider()

            rotationModeDescription(
                symbol: .circleGrid3x3Fill,
                title: #tk("Stepped"),
                description: #tk("Dial triggers one step per detent and keeps any extra movement toward the next step. At 1× sensitivity, 8 detents means one step every 45°. Individual actions can override this setting.")
            )
        }
        .padding(14)
        .frame(width: 290, alignment: .leading)
    }

    private func rotationModeDescription(
        symbol: SFSymbol,
        title: String,
        description: String
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemSymbol: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var latestReportView: some View {
        HStack(spacing: 24) {
            rotationKnob

            VStack(alignment: .leading, spacing: 6) {
                reportRow(symbol: buttonSymbol, title: #tk("Button"), value: buttonValue)
                reportRow(symbol: rotationSymbol, title: #tk("Rotation"), value: rotationValue)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(isConnected ? 1 : 0.4)
        .disabled(!isConnected)
        .animation(.smooth(duration: 0.2), value: isConnected)
    }

    private var rotationKnob: some View {
        ZStack {
            Circle()
                .fill(isButtonPressed ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))

            ForEach(0 ..< 18, id: \.self) { marker in
                Capsule()
                    .fill(isButtonPressed ? AnyShapeStyle(selectedMarkerColor) : AnyShapeStyle(.secondary.opacity(0.45)))
                    .frame(width: 2, height: 5)
                    .offset(y: -28)
                    .rotationEffect(.degrees(Double(marker) * 20))
            }
        }
        .frame(width: 72, height: 72)
        .rotationEffect(.degrees(device.physicalRotationDegrees))
        .animation(.smooth(duration: 0.15), value: isButtonPressed)
        .accessibilityHidden(true)
    }

    private func reportRow(symbol: SFSymbol, title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemSymbol: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 28, height: 18)
            Text(title)
                .font(.callout.weight(.semibold))
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(height: 22)
    }

    private var selectedMarkerColor: Color {
        Color(nsColor: .alternateSelectedControlTextColor)
    }

    private var isButtonPressed: Bool {
        DeviceSettingsPresentation.isPressed(device.lastReport)
    }

    private var buttonSymbol: SFSymbol {
        isButtonPressed ? .circleFill : .circle
    }

    private var buttonValue: String {
        isButtonPressed ? #tk("Pressing") : #tk("Released")
    }

    private var rotationDirection: DeviceSettingsPresentation.RotationDirection {
        DeviceSettingsPresentation.rotationDirection(device.latestPhysicalRotationDegrees)
    }

    private var rotationSymbol: SFSymbol {
        switch rotationDirection {
        case .none: .pause
        case .clockwise: .chevronRight2
        case .counterclockwise: .chevronLeft2
        }
    }

    private var rotationValue: String {
        switch rotationDirection {
        case .none: #tk("None")
        case .clockwise: #tk("Clockwise")
        case .counterclockwise: #tk("Counterclockwise")
        }
    }

    private var isConnected: Bool {
        if case .connected = device.connectionState {
            true
        } else {
            false
        }
    }

    private var connectionTitle: String {
        #if DEBUG
            if device.useSimulator {
                switch device.connectionState {
                case .discovering: return #tk("Waiting for Dial Simulator")
                case .connected: return #tk("Dial Simulator Connected")
                default: break
                }
            }
        #endif
        return switch device.connectionState {
        case .stopped: #tk("Stopped")
        case .discovering: #tk("Looking for Surface Dial")
        case .connected: #tk("Surface Dial Connected")
        case .failed: #tk("Connection Failed")
        }
    }

    private var connectionDetail: String {
        #if DEBUG
            if device.useSimulator {
                switch device.connectionState {
                case .discovering: return #tk("Open Dial Simulator to connect.")
                case .connected: return #tk("Using simulated input.")
                case .failed: return #tk("Cannot open the simulator connection.")
                case .stopped: break
                }
            }
        #endif
        return switch device.connectionState {
        case .stopped: #tk("The device service is not running.")
        case .discovering: #tk("Pair the dial in Bluetooth settings.")
        case let .connected(identity): identity.serialNumber ?? identity.product
        case let .failed(failure):
            switch failure.operation {
            case .createManager: #tk("Couldn’t create HID manager (IOKit \(failure.code))")
            case .openManager: #tk("Couldn’t open HID manager (IOKit \(failure.code))")
            case .featureReport: #tk("Couldn’t configure Dial (IOKit \(failure.code))")
            case .outputReport: #tk("Couldn’t send feedback (IOKit \(failure.code))")
            case .inputReport: #tk("Couldn’t read input (IOKit \(failure.code))")
            }
        }
    }

    private var connectionSymbol: SFSymbol {
        switch device.connectionState {
        case .connected: .checkmarkCircleFill
        case .failed: .exclamationmarkTriangleFill
        default: .circleDotted
        }
    }

    private var connectionColor: Color {
        switch device.connectionState {
        case .connected: .green
        case .failed: .red
        default: .secondary
        }
    }
}
