import Defaults
import Luminare
import SwiftUI

struct ThemeSettingsView: View {
    @Default(.themeColorMode) private var colorMode
    @Default(.customThemeColorPrimary) private var customPrimary

    var body: some View {
        LuminareForm {
            LuminareSection("Color") {
                LuminarePicker(
                    compactElements: ThemeColorMode.allCases,
                    selection: $colorMode
                ) { mode in
                    Text(mode.title)
                }
            }

            if colorMode == .custom {
                LuminareSection("Custom Color") {
                    LuminareColorPicker(color: $customPrimary, style: .textFieldWithColorWell())
                }
            }
        }
    }
}
