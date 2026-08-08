import Defaults
import Luminare
import Observation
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
                manager.selectedTab.view()
            } header: {
                HStack(spacing: 10) {
                    manager.selectedTab.icon
                    Text(manager.selectedTab.title)
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button {
                        manager.showsInspector.toggle()
                    } label: {
                        Image(systemName: "sidebar.right")
                    }
                    .luminareContentSize(aspectRatio: 1, contentMode: .fit, hasFixedHeight: true)
                }
            }
            .frame(width: 390)

            if manager.showsInspector {
                Color.clear.overlay {
                    SettingsPreviewView()
                }
                .padding(12)
                .frame(width: 520)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .animation(animation, value: manager.showsInspector)
        .luminareTint(overridingWith: theme.primary)
        .ignoresSafeArea()
    }
}
