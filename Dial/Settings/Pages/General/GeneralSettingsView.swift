import Defaults
import LaunchAtLogin
import Luminare
import SwiftUI

struct GeneralSettingsView: View {
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon

    var body: some View {
        LuminareForm {
            LuminareSection("Startup") {
                LuminareToggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { LaunchAtLogin.isEnabled },
                        set: { LaunchAtLogin.isEnabled = $0 }
                    )
                )
            }

            LuminareSection("Menu bar") {
                LuminareToggle("Hide menu bar icon", isOn: $hideMenuBarIcon)
            }
        }
    }
}
