import Defaults
import Luminare
import Observation
import SFSafeSymbols
import SwiftUI

struct SettingsContentView: View {
    @Bindable var manager: SettingsWindowManager
    @State private var adapterTab: AdaptersSettingsView.Tab = .installed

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
                manager.selectedTab.view(manager: manager, adapterTab: $adapterTab)
            } header: {
                HStack(spacing: 10) {
                    manager.selectedTab.icon.accessibilityHidden(true)
                    Text(manager.selectedTab.title)
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if manager.selectedTab == .adapters {
                        AdapterTabPicker(selection: $adapterTab)
                    }
                    Button {
                        manager.showsInspector.toggle()
                    } label: {
                        Image(systemSymbol: .sidebarRight)
                    }
                    .buttonStyle(.luminareToolbar)
                    .accessibilityLabel(manager.showsInspector ? Text("Hide preview") : Text("Show preview"))
                    .help(manager.showsInspector ? Text("Hide preview") : Text("Show preview"))
                }
            }
            .frame(width: 390)

            if manager.showsInspector {
                let editingActions = manager.selectedTab == .actions
                SettingsPreviewView(
                    selectedActionID: editingActions ? manager.previewedActionID : nil,
                    editingProfileID: editingActions ? manager.editingProfileID : nil,
                    mockedApplicationBundleIdentifier: editingActions ? $manager.mockedApplicationBundleIdentifier : .constant(nil),
                    showsMockApplicationPicker: editingActions && manager.previewedActionID == nil && manager.editingProfileID == nil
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
