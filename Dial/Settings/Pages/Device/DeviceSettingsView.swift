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

    static func rotationDirection(_ delta: Int) -> RotationDirection {
        if delta > 0 { return .clockwise }
        if delta < 0 { return .counterclockwise }
        return .none
    }
}

struct DeviceSettingsView: View {
    @State private var device = SurfaceDialDevice.shared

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

                    LuminareSection("Input") {
                        DialToggle("Reverse direction", isOn: $directionReversed)
                            .luminareRoundingBehavior(top: true)
                        LuminareSlider(
                            "Sensitivity",
                            value: $sensitivity,
                            in: 0.1 ... 10,
                            format: .number.precision(.fractionLength(1))
                        )

                        LuminareSlider(
                            "Detents per rotation",
                            value: $steppedActionStepsPerRotation,
                            in: SteppedRotationConfiguration.supportedStepsPerRotation,
                            format: .number.precision(.fractionLength(0)),
                            suffix: Text("steps")
                        )

                        LuminareSectionStack(hasDividers: false) {
                            DialToggle("Haptic feedback", isOn: $hapticsEnabled)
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
                    }

                    latestReportSection
                }
                .frame(maxWidth: .infinity)
                .frame(height: max(0, geometry.size.height - 24), alignment: .top)
                .padding(12)
            }
            .luminareFormLayout(.none)
        }
        .onChange(of: hapticsEnabled) {
            ActionRouter.shared.refreshRotationFeedback()
        }
        .onChange(of: steppedActionStepsPerRotation) {
            ActionRouter.shared.refreshRotationFeedback()
        }
    }

    private var latestReportSection: some View {
        LuminareSection("Latest Report") {
            HStack(spacing: 28) {
                rotationKnob

                VStack(alignment: .leading, spacing: 8) {
                    reportRow(symbol: buttonSymbol, title: #tk("Button"), value: buttonValue)
                    reportRow(symbol: rotationSymbol, title: #tk("Rotation"), value: rotationValue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .frame(height: 116)
            .opacity(isConnected ? 1 : 0.4)
            .disabled(!isConnected)
            .animation(.smooth(duration: 0.2), value: isConnected)
            .luminareRoundingBehavior(top: true, bottom: true)
        }
    }

    private var rotationKnob: some View {
        ZStack {
            Circle()
                .fill(isButtonPressed ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))

            ForEach(0 ..< 18, id: \.self) { marker in
                Capsule()
                    .fill(isButtonPressed ? AnyShapeStyle(selectedMarkerColor) : AnyShapeStyle(.secondary.opacity(0.45)))
                    .frame(width: 2, height: 6)
                    .offset(y: -35)
                    .rotationEffect(.degrees(Double(marker) * 20))
            }
        }
        .frame(width: 88, height: 88)
        .rotationEffect(.degrees(Double(device.rawRotationDegrees)))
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
        DeviceSettingsPresentation.rotationDirection(device.displayedRotationDelta)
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
        if case .connected = device.connectionState { true } else { false }
    }

    private var connectionTitle: String {
        switch device.connectionState {
        case .stopped: #tk("Stopped")
        case .discovering: #tk("Looking for Surface Dial")
        case .connected: #tk("Surface Dial Connected")
        case .failed: #tk("Connection Failed")
        }
    }

    private var connectionDetail: String {
        switch device.connectionState {
        case .stopped: #tk("The device service is not running.")
        case .discovering: #tk("Pair the dial in Bluetooth settings.")
        case let .connected(identity): identity.serialNumber ?? identity.product
        case let .failed(failure): #tk("\(failure.operation.rawValue): IOKit \(failure.code)")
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
