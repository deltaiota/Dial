import Defaults
import LaunchAtLogin
import Luminare
import SwiftUI

struct GeneralSettingsView: View {
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon
    @Default(.gesturePressDelayMilliseconds) private var pressDelay
    @Default(.gestureMenuDelayMilliseconds) private var menuDelay
    @Default(.gestureDoubleClickIntervalMilliseconds) private var doubleClickInterval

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

            LuminareSection("Gesture Recognition") {
                LuminareSlider(
                    "Press trigger",
                    value: $pressDelay,
                    in: 150 ... 400,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("ms")
                )
                .luminareRoundingBehavior(top: true)

                LuminareSlider(
                    "Dial menu trigger",
                    value: $menuDelay,
                    in: 450 ... 1200,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("ms")
                )

                LuminareSlider(
                    "Double-click interval",
                    value: $doubleClickInterval,
                    in: 150 ... 600,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("ms")
                )
                .luminareRoundingBehavior(bottom: true)
            }

            LuminareSection("Permissions") {
                AccessibilityPermissionView()
                    .luminareRoundingBehavior(top: true, bottom: true)
            }
        }
    }
}
