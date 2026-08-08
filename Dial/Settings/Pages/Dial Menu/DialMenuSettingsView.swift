import Defaults
import Luminare
import SwiftUI

struct DialMenuSettingsView: View {
    @Default(.dialMenuAtCursor) private var appearsAtCursor
    @Default(.dialMenuThickness) private var thickness
    @Default(.dialMenuRotationMode) private var rotationMode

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
                LuminareCompactPicker(selection: $rotationMode) {
                    ForEach(DialMenuRotationMode.allCases, id: \.self) { mode in
                        Text(mode == .selectionFan ? "Selection Fan" : "Dial Pan")
                            .tag(mode)
                    }
                }
                .luminareCompactPickerStyle(.segmented)
            }
        }
    }
}
