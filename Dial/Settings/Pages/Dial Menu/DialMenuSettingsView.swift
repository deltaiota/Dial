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
                    "Center diameter",
                    value: $stageSize,
                    in: 84 ... 148,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("pt")
                )
                .luminareRoundingBehavior(top: true)

                LuminareSlider(
                    "Ring thickness",
                    value: $thickness,
                    in: 28 ... 60,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("pt")
                )
                LuminareSectionStack(hasDividers: false) {
                    Text("Rotate by")
                        .font(.callout.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)

                    LuminarePicker(
                        elements: DialMenuRotationMode.allCases,
                        selection: $rotationMode,
                        columns: 2
                    ) { mode in
                        VStack(spacing: 6) {
                            mode.image
                                .font(.title2)
                            Text(mode.title)
                                .font(.callout)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 72)
                    }
                    .luminareRoundingBehavior(top: false, bottom: true)
                }
                .luminareSectionDisableInnerPadding(true)
                .luminareRoundingBehavior(bottom: true)
            }
        }
    }
}
