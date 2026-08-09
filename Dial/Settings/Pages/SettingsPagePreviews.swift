import Luminare
import SwiftUI

#if DEBUG
    private struct SettingsPagePreview<Content: View>: View {
        let title: String
        @ViewBuilder let content: () -> Content

        var body: some View {
            LuminareView {
                LuminarePane(title) {
                    content()
                }
                .frame(width: 390, height: 620)
                .luminareFormLayout(.form)
                .environment(\.appearsActive, true)
            }
            .luminareTint(overridingWith: .blue)
        }
    }

    #Preview("Device") {
        SettingsPagePreview(title: "Device") {
            DeviceSettingsView()
        }
    }

    #Preview("Actions") {
        SettingsPagePreview(title: "Actions") {
            ActionsSettingsView()
        }
    }

    #Preview("Dial Menu") {
        SettingsPagePreview(title: "Dial Menu") {
            DialMenuSettingsView()
        }
    }

    #Preview("Adapters") {
        SettingsPagePreview(title: "Adapters") {
            AdaptersSettingsView()
        }
    }

    #Preview("Theme") {
        SettingsPagePreview(title: "Theme") {
            ThemeSettingsView()
        }
    }

    #Preview("General") {
        SettingsPagePreview(title: "General") {
            GeneralSettingsView()
        }
    }

    #Preview("About") {
        SettingsPagePreview(title: "About") {
            AboutSettingsView()
        }
    }
#endif
