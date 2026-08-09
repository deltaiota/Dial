import Defaults
import Luminare
import SwiftUI

struct ActionsSettingsView: View {
    @Default(.systemActions) private var actions
    @Default(.activeActionIDs) private var activeActionIDs

    var body: some View {
        LuminareForm {
            LuminareSection("Available Actions") {
                ForEach(actions.indices, id: \.self) { index in
                    let action = actions[index]
                    DialToggle(
                        isOn: Binding(
                            get: { activeActionIDs.contains(action.id) },
                            set: { setAction(action.id, isEnabled: $0) }
                        )
                    ) {
                        Label(action.name, systemImage: action.symbolName)
                    }
                    .luminareRoundingBehavior(
                        top: index == actions.startIndex,
                        bottom: index == actions.index(before: actions.endIndex)
                    )
                }
            }

            LuminareSection {
                Text("Hold the dial to open the menu, rotate to choose an action, and release to commit the selection.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .luminareRoundingBehavior(top: true, bottom: true)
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
