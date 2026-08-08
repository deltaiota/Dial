import Defaults
import Luminare
import SwiftUI

struct ThemeSettingsView: View {
    @Default(.themeColorMode) private var colorMode
    @Default(.customThemeColorPrimary) private var customPrimary

    var body: some View {
        LuminareForm {
            LuminareSection("Color") {
                LuminareCompactPicker(selection: $colorMode) {
                    ForEach(ThemeColorMode.allCases, id: \.self) { mode in
                        Text(mode.title)
                            .tag(mode)
                    }
                }
                .luminareCompactPickerStyle(.segmented)
            }

            if colorMode == .custom {
                LuminareSection("Custom Color") {
                    LuminareColorPicker(color: $customPrimary, style: .textFieldWithColorWell())
                }
            }
        }
    }
}
