import Luminare
import SFSafeSymbols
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
        case .about: #tk("About")
        }
    }

    var color: Color {
        switch self {
        case .device: Color(red: 0.43, green: 0.45, blue: 0.64)
        case .actions: Color(red: 0.65, green: 0.50, blue: 0.30)
        case .dialMenu: Color(red: 0.34, green: 0.57, blue: 0.61)
        case .adapters: Color(red: 0.55, green: 0.43, blue: 0.60)
        case .theme: Color(red: 0.38, green: 0.52, blue: 0.68)
        case .general: Color(red: 0.43, green: 0.58, blue: 0.45)
        case .about: .gray
        }
    }

    var image: Image {
        switch self {
        case .device: Image(systemSymbol: .hockeyPuckFill)
        case .actions: Image(systemSymbol: .switch2)
        case .dialMenu: Image(systemSymbol: .circleCircle)
        case .adapters: Image(systemSymbol: .puzzlepieceExtensionFill)
        case .theme: Image(systemSymbol: .paintpaletteFill)
        case .general: Image(systemSymbol: .gearshapeFill)
        case .about: Image(systemSymbol: .infoCircleFill)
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
    func view(manager: SettingsWindowManager, adapterTab: Binding<AdaptersSettingsView.Tab>) -> some View {
        switch self {
        case .device: DeviceSettingsView()
        case .actions: ActionsSettingsView(manager: manager)
        case .dialMenu: DialMenuSettingsView()
        case .adapters: AdaptersSettingsView(tab: adapterTab)
        case .theme: ThemeSettingsView()
        case .general: GeneralSettingsView()
        case .about: AboutSettingsView()
        }
    }

    static let dialTabs: [Self] = [.device, .actions, .dialMenu]
    static let extensionTabs: [Self] = [.adapters]
    static let applicationTabs: [Self] = [.theme, .general, .about]
}
