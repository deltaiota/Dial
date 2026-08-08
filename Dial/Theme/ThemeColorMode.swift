import Defaults
import Luminare
import SwiftUI
import TranslateKit

enum ThemeColorMode: String, CaseIterable, Codable, Defaults.Serializable, LuminareSelectionData {
    case system
    case custom

    var title: String {
        switch self {
        case .system: #tk("System")
        case .custom: #tk("Custom")
        }
    }

    var image: Image {
        switch self {
        case .system: Image(systemName: "apple.logo")
        case .custom: Image(systemName: "eyedropper.halffull")
        }
    }
}
