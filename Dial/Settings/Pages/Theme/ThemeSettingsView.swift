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
            }

            if colorMode == .custom {
                LuminareSection("Custom Color") {
                    LuminareColorPicker(color: $customPrimary, style: .textFieldWithColorWell())
                }
            }
        }
    }
}
