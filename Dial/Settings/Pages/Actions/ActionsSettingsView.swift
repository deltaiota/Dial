import Defaults
import Luminare
import SwiftUI

struct ActionsSettingsView: View {
    @Default(.systemActions) private var actions
    @Default(.activeActionIDs) private var activeActionIDs

    var body: some View {
        LuminareForm {
            LuminareSection("Available actions") {
                ForEach(actions) { action in
                    LuminareToggle(
                        isOn: Binding(
                            get: { activeActionIDs.contains(action.id) },
                            set: { setAction(action.id, isEnabled: $0) }
                        )
                    ) {
                        Label(action.name, systemImage: action.symbolName)
                    }
                }
            }

            LuminareSection {
                Text("Hold the dial to open the menu, rotate to choose an action, and release to commit the selection.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func setAction(_ id: UUID, isEnabled: Bool) {
        if isEnabled {
            guard !activeActionIDs.contains(id) else { return }
            activeActionIDs.append(id)
        } else {
            activeActionIDs.removeAll { $0 == id }
        }
        ActionRouter.shared.reloadActions()
    }
}
