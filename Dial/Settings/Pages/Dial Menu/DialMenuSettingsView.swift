import Defaults
import Luminare
import SwiftUI

struct DialMenuSettingsView: View {
    @Default(.dialMenuAtCursor) private var appearsAtCursor
    @Default(.dialMenuThickness) private var thickness

    var body: some View {
        LuminareForm {
            LuminareSection("Position") {
                LuminareToggle("Appear at the cursor", isOn: $appearsAtCursor)
            }

            LuminareSection("Appearance") {
                LuminareSlider(
                    "Thickness",
                    value: $thickness,
                    in: 12 ... 44,
                    format: .number.precision(.fractionLength(0))
                )
            }
        }
    }
}
