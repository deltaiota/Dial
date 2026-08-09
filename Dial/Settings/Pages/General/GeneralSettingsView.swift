import Defaults
import LaunchAtLogin
import Luminare
import SwiftUI

struct GeneralSettingsView: View {
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon

    var body: some View {
        LuminareForm {
            LuminareSection("Startup") {
                DialToggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { LaunchAtLogin.isEnabled },
                        set: { LaunchAtLogin.isEnabled = $0 }
                    )
                )
                .luminareRoundingBehavior(top: true, bottom: true)
            }

            LuminareSection("Menu Bar") {
                DialToggle("Hide menu bar icon", isOn: $hideMenuBarIcon)
                    .luminareRoundingBehavior(top: true, bottom: true)
            }
        }
    }
}
