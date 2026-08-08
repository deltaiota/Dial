import Defaults
import Luminare

enum DialMenuRotationMode: String, CaseIterable, Codable, Defaults.Serializable, LuminareSelectionData {
    case selectionFan
    case dialPan
}
