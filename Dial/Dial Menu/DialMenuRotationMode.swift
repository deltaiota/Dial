import Defaults
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

enum DialMenuRotationMode: String, CaseIterable, Codable, Defaults.Serializable, LuminareSelectionData {
    case selectionFan
    case dialPan

    var image: Image {
        switch self {
        case .selectionFan: Image("Symbols/dial.selectionfan.rotate.fill")
        case .dialPan: Image(systemSymbol: .arrowTrianglehead2ClockwiseRotate90CircleFill)
        }
    }

    var title: String {
        switch self {
        case .selectionFan: #tk("Selection Fan")
        case .dialPan: #tk("Action Ring")
        }
    }
}
