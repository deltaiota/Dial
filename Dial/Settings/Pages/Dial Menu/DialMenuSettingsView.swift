import Defaults
import Luminare
import SwiftUI

struct DialMenuSettingsView: View {
    @Default(.dialMenuAtCursor) private var appearsAtCursor
    @Default(.hudPosition) private var hudPosition
    @Default(.dialMenuThickness) private var thickness
    @Default(.dialMenuStageSize) private var stageSize
    @Default(.dialMenuRotationMode) private var rotationMode

    var body: some View {
        LuminareForm {
            LuminareSection("Position") {
                LuminareToggle("Appear at the cursor", isOn: $appearsAtCursor)
                    .luminareRoundingBehavior(top: true)
                LuminareCompose("Action HUD position") {
                    LuminareCompactPicker(selection: $hudPosition) {
                        Text("Bottom Center").tag(HUDPosition.bottom)
                        Text("Screen Center").tag(HUDPosition.center)
                        Text("Under Cursor").tag(HUDPosition.cursor)
                    }
                    .luminareCompactPickerStyle(.menu)
                    .accessibilityLabel("Action HUD position")
                }
                .luminareRoundingBehavior(bottom: true)
            }

            LuminareSection("Appearance") {
                LuminareSlider(
                    value: $stageSize,
                    in: 84 ... 148,
                    format: .number.precision(.fractionLength(0))
                ) { value in
                    HStack(spacing: 4) { value; Text("pt").fontDesign(.monospaced) }
                } label: {
                    ResettableSliderLabel(title: "Center diameter", resetTitle: "Reset center diameter", setting: _stageSize)
                }
                .luminareRoundingBehavior(top: true)

                LuminareSlider(
                    value: $thickness,
                    in: 28 ... 60,
                    format: .number.precision(.fractionLength(0))
                ) { value in
                    HStack(spacing: 4) { value; Text("pt").fontDesign(.monospaced) }
                } label: {
                    ResettableSliderLabel(title: "Ring thickness", resetTitle: "Reset ring thickness", setting: _thickness)
                }
                LuminareSectionStack(hasDividers: false) {
                    LuminareCompose("Rotate by") {
                        EmptyView()
                    }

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
