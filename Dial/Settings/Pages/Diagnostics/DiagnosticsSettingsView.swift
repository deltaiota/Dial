import DialAdapterKit
import Luminare
import SwiftUI
import TranslateKit

struct DiagnosticsSettingsView: View {
    @State private var device = SurfaceDialDevice.shared
    @State private var registry = AdapterRegistry.shared

    var body: some View {
        LuminareForm {
            LuminareSection("Runtime") {
                LabeledContent("macOS", value: ProcessInfo.processInfo.operatingSystemVersionString)
                LabeledContent("Application", value: "Dial 0.1.0")
                LabeledContent("Frontmost app", value: ActionRouter.shared.activeApplicationBundleIdentifier ?? #tk("Unknown"))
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
                AccessibilityPermissionView()
            }
        }
    }

    private var deviceState: String {
        switch device.connectionState {
        case .stopped: #tk("Stopped")
        case .discovering: #tk("Discovering")
        case let .connected(identity): #tk("Connected — \(identity.product)")
        case let .failed(failure): #tk("Failed — \(failure.operation.rawValue) \(failure.code)")
        }
    }

    private var lastReport: String {
        device.lastReport?.bytes.map { String(format: "%02X", $0) }.joined(separator: " ") ?? #tk("None")
    }
}
