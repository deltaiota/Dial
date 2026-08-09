import Defaults
import Luminare
import SwiftUI

struct DialMenuSettingsView: View {
    @Default(.dialMenuAtCursor) private var appearsAtCursor
    @Default(.dialMenuThickness) private var thickness
    @Default(.dialMenuStageSize) private var stageSize
    @Default(.dialMenuRotationMode) private var rotationMode

    var body: some View {
        LuminareForm {
            LuminareSection("Position") {
                DialToggle("Appear at the cursor", isOn: $appearsAtCursor)
                    .luminareRoundingBehavior(top: true, bottom: true)
            }

            LuminareSection("Appearance") {
                LuminareSlider(
                    "Center Diameter",
                    value: $stageSize,
                    in: 84 ... 148,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("pt")
                )
                .luminareRoundingBehavior(top: true)

                LuminareSlider(
                    "Ring Thickness",
                    value: $thickness,
                    in: 28 ... 60,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("pt")
                )
                LuminarePicker(
                    compactElements: DialMenuRotationMode.allCases,
                    selection: $rotationMode
                ) { mode in
                    Text(mode == .selectionFan ? "Selection Highlight Rotates" : "Action Ring Rotates")
                }
                .luminareRoundingBehavior(bottom: true)
            }
        }
    }
}
