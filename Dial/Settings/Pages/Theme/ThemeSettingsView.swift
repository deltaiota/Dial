import Defaults
import Luminare
import SwiftUI

struct ThemeSettingsView: View {
    @Default(.themeColorMode) private var colorMode
    @Default(.themeUsesGradient) private var usesGradient
    @Default(.customThemeColorPrimary) private var customPrimary
    @Default(.customThemeColorSecondary) private var customSecondary

    var body: some View {
        LuminareForm {
            LuminareSection("Color") {
                LuminarePicker(
                    elements: ThemeColorMode.allCases,
                    selection: $colorMode,
                    columns: 2
                ) { mode in
                    Label {
                        Text(mode.title)
                    } icon: {
                        mode.image
                    }
                }

                LuminareToggle("Gradient", isOn: $usesGradient)
            }

            if colorMode == .custom {
                LuminareSection("Custom Colors") {
                    LuminareColorPicker(color: $customPrimary, style: .textFieldWithColorWell())

                    if usesGradient {
                        LuminareColorPicker(color: $customSecondary, style: .textFieldWithColorWell())
                    }
                }
            }
        }
    }
}
