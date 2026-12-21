import Defaults
import Luminare
import Observation
import SFSafeSymbols
import SwiftUI

struct SettingsContentView: View {
    @Bindable var manager: SettingsWindowManager

    private let theme = ThemeColorController.shared
    @Environment(\.luminareAnimation) private var animation
    @Environment(\.luminareTitleBarHeight) private var titleBarHeight

    var body: some View {
        LuminareDividedStack {
            LuminareSidebar {
                LuminareSidebarSection("Dial", selection: $manager.selectedTab, items: SettingsTab.dialTabs)
                LuminareSidebarSection("Extensions", selection: $manager.selectedTab, items: SettingsTab.extensionTabs)
                LuminareSidebarSection("Application", selection: $manager.selectedTab, items: SettingsTab.applicationTabs)
            }
            .frame(width: 230)
            .padding(.top, titleBarHeight)
            .luminareBackground()

            LuminarePane {
                manager.selectedTab.view(manager: manager)
            } header: {
                HStack(spacing: 10) {
                    manager.selectedTab.icon
                    Text(manager.selectedTab.title)
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button {
                        manager.showsInspector.toggle()
                    } label: {
                        Image(systemSymbol: .sidebarRight)
                    }
                    .luminareContentSize(aspectRatio: 1, contentMode: .fit, hasFixedHeight: true)
                    .accessibilityLabel(manager.showsInspector ? Text("Hide preview") : Text("Show preview"))
                }
            }
            .frame(width: 390)

            if manager.showsInspector {
                SettingsPreviewView(
                    selectedActionID: manager.previewedActionID,
                    editingProfileID: manager.editingProfileID,
                    mockedApplicationBundleIdentifier: $manager.mockedApplicationBundleIdentifier,
                    showsMockApplicationPicker: manager.selectedTab == .actions && manager.previewedActionID == nil && manager.editingProfileID == nil
                )
                .frame(width: 520)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .animation(animation, value: manager.showsInspector)
        .luminareTint(overridingWith: theme.primary)
        .accentColor(theme.primary)
        .ignoresSafeArea()
    }
}
