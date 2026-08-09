import Defaults
import Luminare
import SwiftUI
import TranslateKit

nonisolated enum DeviceSettingsPresentation {
    static func artworkOpacity(isConnected: Bool) -> Double {
        isConnected ? 1 : 0.35
    }

    static func artworkSaturation(isConnected: Bool) -> Double {
        isConnected ? 1 : 0.15
    }

    static func canTestHaptic(isConnected: Bool, hapticsEnabled: Bool) -> Bool {
        isConnected && hapticsEnabled
    }
}

struct DeviceSettingsView: View {
    @State private var device = SurfaceDialDevice.shared

    @Default(.globalDirectionReversed) private var directionReversed
    @Default(.dialMenuSensitivity) private var sensitivity
    @Default(.globalHapticsEnabled) private var hapticsEnabled

    var body: some View {
        LuminareForm {
            Image("DialModel")
                .resizable()
                .scaledToFit()
                .frame(height: 110)
                .frame(maxWidth: .infinity)
                .saturation(DeviceSettingsPresentation.artworkSaturation(isConnected: isConnected))
                .opacity(DeviceSettingsPresentation.artworkOpacity(isConnected: isConnected))
                .accessibilityHidden(true)
                .animation(.smooth(duration: 0.2), value: isConnected)

            LuminareSection {
                LuminareButton {
                    HStack {
                        Image(systemName: connectionSymbol)
                            .foregroundStyle(connectionColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(connectionTitle)
                            Text(connectionDetail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } content: {
                    Text("Reconnect")
                } action: {
                    device.reconnect()
                }
            }

            LuminareSection("Input") {
                DialToggle("Reverse direction", isOn: $directionReversed)
                LuminareSlider(
                    "Sensitivity",
                    value: $sensitivity,
                    in: 0.1 ... 10,
                    format: .number.precision(.fractionLength(1))
                )
                DialToggle("Haptic feedback", isOn: $hapticsEnabled)
                LuminareButtonRow {
                    Button("Test haptic") {
                        device.playSteppedHaptic()
                    }
                    .disabled(!DeviceSettingsPresentation.canTestHaptic(
                        isConnected: isConnected,
                        hapticsEnabled: hapticsEnabled
                    ))
                }
            }

            if let report = device.lastReport {
                LuminareSection("Latest Report") {
                    LabeledContent("Button", value: report.buttonState == .pressed ? #tk("Pressed") : #tk("Released"))
                    LabeledContent("Rotation", value: report.rotationDelta.formatted())
                    LabeledContent("Bytes", value: report.bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
                        .fontDesign(.monospaced)
                }
            }
        }
        .onChange(of: hapticsEnabled) {
            let feedback = hapticsEnabled
                ? ActionRouter.shared.currentAction?.rotationFeedback ?? .none
                : .none
            device.configureRotationFeedback(feedback)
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

    private var connectionSymbol: String {
        switch device.connectionState {
        case .connected: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        default: "circle.dotted"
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
