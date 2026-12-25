import Luminare
import SwiftUI

#if DEBUG
    private struct SettingsPagePreview<Content: View>: View {
        let title: String
        @ViewBuilder let content: () -> Content

        var body: some View {
            LuminareView {
                content()
            }
            .frame(width: 390, height: 620)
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
            ActionsSettingsView(manager: .shared)
        }
    }

    #Preview("Dial Menu") {
        SettingsPagePreview(title: "Dial Menu") {
            DialMenuSettingsView()
        }
    }

    #Preview("Adapters") {
        @Previewable @State var tab: AdaptersSettingsView.Tab = .installed
        SettingsPagePreview(title: "Adapters") {
            LuminarePane {
                AdaptersSettingsView(tab: $tab)
            } header: {
                HStack {
                    Text("Adapters").font(.title2.weight(.semibold))
                    Spacer()
                    AdapterTabPicker(selection: $tab)
                }
            }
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
