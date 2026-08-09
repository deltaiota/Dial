import Luminare
import SwiftUI
import TranslateKit

@MainActor
enum SettingsTab: @MainActor LuminareTabItem, CaseIterable {
    case device
    case actions
    case dialMenu
    case adapters
    case theme
    case general
    case diagnostics
    case about

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .device: #tk("Device")
        case .actions: #tk("Actions")
        case .dialMenu: #tk("Dial Menu")
        case .adapters: #tk("Adapters")
        case .theme: #tk("Theme")
        case .general: #tk("General")
        case .diagnostics: #tk("Diagnostics")
        case .about: #tk("About")
        }
    }

    var color: Color {
        switch self {
        case .device: .indigo
        case .actions: .orange
        case .dialMenu: .cyan
        case .adapters: .purple
        case .theme: .blue
        case .general: .green
        case .diagnostics: .pink
        case .about: .gray
        }
    }

    var image: Image {
        switch self {
        case .device: Image(systemName: "hockey.puck.fill")
        case .actions: Image(systemName: "switch.2")
        case .dialMenu: Image(systemName: "circle.circle")
        case .adapters: Image(systemName: "puzzlepiece.extension.fill")
        case .theme: Image(systemName: "paintpalette.fill")
        case .general: Image(systemName: "gearshape.fill")
        case .diagnostics: Image(systemName: "stethoscope")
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
        case .theme: ThemeSettingsView()
        case .general: GeneralSettingsView()
        case .diagnostics: DiagnosticsSettingsView()
        case .about: AboutSettingsView()
        }
    }

    static let dialTabs: [Self] = [.device, .actions, .dialMenu]
    static let extensionTabs: [Self] = [.adapters]
    static let applicationTabs: [Self] = [.theme, .general, .diagnostics, .about]
}
