import Defaults
import Foundation
import Luminare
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
}
