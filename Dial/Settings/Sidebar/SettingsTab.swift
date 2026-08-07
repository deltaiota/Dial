import Luminare
import SwiftUI

@MainActor
enum SettingsTab: @MainActor LuminareTabItem, CaseIterable {
    case device
    case actions
    case dialMenu
    case adapters
    case general
    case about

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .device: "Device"
        case .actions: "Actions"
        case .dialMenu: "Dial Menu"
        case .adapters: "Adapters"
        case .general: "General"
        case .about: "About"
        }
    }

    var color: Color {
        switch self {
        case .device: .indigo
        case .actions: .orange
        case .dialMenu: .cyan
        case .adapters: .purple
        case .general: .green
        case .about: .gray
        }
    }

    var image: Image {
        switch self {
        case .device: Image(systemName: "dial.medium")
        case .actions: Image(systemName: "switch.2")
        case .dialMenu: Image(systemName: "circle.circle")
        case .adapters: Image(systemName: "puzzlepiece.extension.fill")
        case .general: Image(systemName: "gearshape.fill")
        case .about: Image(systemName: "info.circle.fill")
        }
    }

    var icon: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(color.gradient)
            .overlay {
                image
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 22, height: 22)
    }

    var showIndicator: Bool {
        false
    }

    @ViewBuilder
    func view() -> some View {
        switch self {
        case .device: DeviceSettingsView()
        case .actions: ActionsSettingsView()
        case .dialMenu: DialMenuSettingsView()
        case .adapters: AdaptersSettingsView()
        case .general: GeneralSettingsView()
        case .about: AboutSettingsView()
        }
    }

    static let dialTabs: [Self] = [.device, .actions, .dialMenu]
    static let extensionTabs: [Self] = [.adapters]
    static let applicationTabs: [Self] = [.general, .about]
}
