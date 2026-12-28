import Defaults
import LaunchAtLogin
import Luminare
import SwiftUI

struct GeneralSettingsView: View {
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon
    @Default(.gesturePressDelayMilliseconds) private var pressDelay
    @Default(.gestureDoubleClickIntervalMilliseconds) private var doubleClickInterval

    var body: some View {
        LuminareForm {
            LuminareSection {
                LuminareToggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { LaunchAtLogin.isEnabled },
                        set: { LaunchAtLogin.isEnabled = $0 }
                    )
                )
                .luminareRoundingBehavior(top: true)

                LuminareToggle("Hide menu bar icon", isOn: $hideMenuBarIcon)
                    .luminareRoundingBehavior(bottom: true)
            }

            LuminareSection("Gesture Recognition") {
                LuminareSlider(
                    "Hold time",
                    value: $pressDelay,
                    in: 150 ... 400,
                    format: .number.precision(.fractionLength(0)),
                    suffix: Text("ms")
                )
                .luminareRoundingBehavior(top: true)

                LuminareSlider(
                    "Double-tap interval",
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

            LuminareSection("Setup") {
                LuminareButtonRow {
                    Button("Open Setup…") {
                        OnboardingWindowManager.shared.show()
                    }
                }
                .luminareRoundingBehavior(top: true, bottom: true)
            }
        }
    }
}
