import Defaults
import Luminare
import SwiftUI

struct ThemeSettingsView: View {
    @Default(.themeColorMode) private var colorMode
    @Default(.customThemeColorPrimary) private var customPrimary
    @Default(.themeUsesGradient) private var usesGradient
    @Default(.customThemeColorSecondary) private var customSecondary

    @Environment(\.luminareAnimation) private var animation

    var body: some View {
        LuminareForm {
            LuminareSection {
                LuminarePicker(
                    elements: ThemeColorMode.allCases,
                    selection: $colorMode,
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
                .luminareRoundingBehavior(top: true)

                LuminareToggle("Gradient", isOn: $usesGradient)
                    .luminareRoundingBehavior(bottom: true)
            }

            if colorMode == .custom {
                LuminareSection("Custom Colors") {
                    LuminareCompose("Primary") {
                        LuminareColorPicker(color: $customPrimary, style: .textFieldWithColorWell())
                            .accessibilityLabel("Primary color")
                    }
                    .luminareRoundingBehavior(top: true, bottom: !usesGradient)

                    if usesGradient {
                        LuminareCompose("Secondary") {
                            LuminareColorPicker(color: $customSecondary, style: .textFieldWithColorWell())
                                .accessibilityLabel("Secondary color")
                        }
                        .luminareRoundingBehavior(bottom: true)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .luminareModalClosesOnDefocus()
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(animation, value: colorMode)
        .animation(animation, value: usesGradient)
    }
}
