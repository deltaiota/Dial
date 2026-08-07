import DialAdapterKit
import Luminare
import SwiftUI

struct DiagnosticsSettingsView: View {
    @State private var device = SurfaceDialDevice.shared
    @State private var registry = AdapterRegistry.shared
    @State private var permissions = AccessibilityManager.shared

    var body: some View {
        LuminareForm {
            LuminareSection("Runtime") {
                LabeledContent("macOS", value: ProcessInfo.processInfo.operatingSystemVersionString)
                LabeledContent("Application", value: "Dial 0.1.0")
                LabeledContent("Frontmost app", value: ActionRouter.shared.activeApplicationBundleIdentifier ?? "Unknown")
            }

            LuminareSection("Device") {
                LabeledContent("State", value: deviceState)
                LabeledContent("Last report", value: lastReport)
                    .fontDesign(.monospaced)
            }

            LuminareSection("Extensions") {
                LabeledContent("Enabled adapters", value: registry.adapters.count.formatted())
                ForEach(registry.adapters) { adapter in
                    LabeledContent(
                        adapter.metadata?.name ?? adapter.id,
                        value: String(describing: adapter.state)
                    )
                }
            }

            LuminareSection("Permissions") {
                LabeledContent("Accessibility", value: permissions.isTrusted ? "Granted" : "Required")
                LuminareButtonRow {
                    Button("Refresh") {
                        permissions.refresh()
                    }
                    Button("Request access") {
                        permissions.request()
                    }
                    .disabled(permissions.isTrusted)
                }
            }
        }
    }

    private var deviceState: String {
        switch device.connectionState {
        case .stopped: "Stopped"
        case .discovering: "Discovering"
        case let .connected(identity): "Connected — \(identity.product)"
        case let .failed(failure): "Failed — \(failure.operation.rawValue) \(failure.code)"
        }
    }

    private var lastReport: String {
        device.lastReport?.bytes.map { String(format: "%02X", $0) }.joined(separator: " ") ?? "None"
    }
}
