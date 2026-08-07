import Defaults
import Luminare
import SwiftUI

struct DialMenuSettingsView: View {
    @Default(.dialMenuAtCursor) private var appearsAtCursor
    @Default(.dialMenuThickness) private var thickness
    @Default(.dialMenuCornerRadius) private var cornerRadius

    var body: some View {
        LuminareForm {
            LuminareSection("Position") {
                LuminareToggle("Appear at the cursor", isOn: $appearsAtCursor)
            }

            LuminareSection("Appearance") {
                LuminareSlider(
                    "Thickness",
                    value: $thickness,
                    in: 12 ... 42,
                    format: .number.precision(.fractionLength(0))
                )
                LuminareSlider(
                    "Corner radius",
                    value: $cornerRadius,
                    in: 24 ... 64,
                    format: .number.precision(.fractionLength(0))
                )
            }
        }
    }
}
