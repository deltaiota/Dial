import Defaults
import Luminare
import SwiftUI

struct DialMenuSettingsView: View {
    @Default(.dialMenuAtCursor) private var appearsAtCursor
    @Default(.dialMenuThickness) private var thickness

    var body: some View {
        LuminareForm {
            LuminareSection("Position") {
                DialToggle("Appear at the cursor", isOn: $appearsAtCursor)
            }

            LuminareSection("Appearance") {
                LuminareSlider(
                    "Thickness",
                    value: $thickness,
                    in: 36 ... 56,
                    format: .number.precision(.fractionLength(0))
                )
            }
        }
    }
}
