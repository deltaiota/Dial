import Defaults
import LaunchAtLogin
import Luminare
import SwiftUI

struct GeneralSettingsView: View {
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon

    var body: some View {
        LuminareForm {
            LuminareSection {
                DialToggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { LaunchAtLogin.isEnabled },
                        set: { LaunchAtLogin.isEnabled = $0 }
                    )
                )
                .luminareRoundingBehavior(top: true)

                DialToggle("Hide menu bar icon", isOn: $hideMenuBarIcon)
                    .luminareRoundingBehavior(bottom: true)
            }

            LuminareSection("Permissions") {
                AccessibilityPermissionView()
                    .luminareRoundingBehavior(top: true, bottom: true)
            }
        }
    }
}
