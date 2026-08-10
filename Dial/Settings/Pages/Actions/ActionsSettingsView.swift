import Defaults
import Luminare
import SwiftUI

struct ActionsSettingsView: View {
    @Bindable var manager: SettingsWindowManager

    @Default(.systemActions) private var actions
    @Default(.activeActionIDs) private var activeActionIDs
    @State private var selectedActions: Set<DialAction> = []
    @State private var isActionPickerPresented = false

    var body: some View {
        LuminareForm {
            LuminareSection {
                LuminareButtonRow {
                    Button {
                        isActionPickerPresented = true
                    } label: {
                        HStack(spacing: 6) {
                            Text("Add")
                            Image(systemName: "chevron.down")
                                .font(.caption)
                        }
                    }
                    .disabled(availableActions.isEmpty)
                    .luminarePopover(
                        isPresented: $isActionPickerPresented,
                        arrowEdge: .top,
                        shouldAnimate: false
                    ) {
                        AvailableActionPickerView(actions: availableActions) { action in
                            addAction(action)
                            isActionPickerPresented = false
                        }
                    }

                    Button("Remove", role: .destructive, action: removeSelectedActions)
                        .disabled(selectedActions.isEmpty)
                        .keyboardShortcut(.delete)
                }
                .luminareRoundingBehavior(top: true)

                LuminareList(
                    items: $actions,
                    selection: $selectedActions,
                    id: \.id
                ) { action in
                    ActionSettingsRow(
                        action: action,
                        isEnabled: Binding(
                            get: { activeActionIDs.contains(action.wrappedValue.id) },
                            set: { setAction(action.wrappedValue.id, isEnabled: $0) }
                        ),
                        moveUp: { moveAction(action.wrappedValue, down: false) },
                        moveDown: { moveAction(action.wrappedValue, down: true) }
                    )
                } emptyView: {
                    ContentUnavailableView(
                        "No Actions",
                        systemImage: "switch.2",
                        description: Text("Press Add to create an action.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
                .luminareRoundingBehavior(bottom: true)
                .onChange(of: actions) { _ in synchronizeActiveActionOrder() }
                .onChange(of: selectedActions) { selectionChanged($0) }
            }

            LuminareSection {
                Text("Hold the dial to open the menu, rotate to choose an action, and release to commit the selection.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .luminareRoundingBehavior(top: true, bottom: true)
            }
        }
        .onDisappear {
            manager.previewedActionID = nil
        }
    }

    private var availableActions: [DialAction] {
        AvailableActionPickerModel.availableActions(
            catalog: SystemActionCatalog.defaults,
            existingIDs: Set(actions.map(\.id))
        )
    }

    private func addAction(_ action: DialAction) {
        guard action.kind != .none,
              !actions.contains(where: { $0.id == action.id })
        else { return }

        actions.insert(action, at: 0)
        activeActionIDs.insert(action.id, at: 0)
        selectedActions = [action]
        ActionRouter.shared.reloadActions()
    }

    private func removeSelectedActions() {
        let selectedIDs = Set(selectedActions.map(\.id))
        actions.removeAll { selectedIDs.contains($0.id) }
        activeActionIDs.removeAll { selectedIDs.contains($0) }
        selectedActions = []
        ActionRouter.shared.reloadActions()
    }

    private func moveAction(_ action: DialAction, down: Bool) {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else { return }
        let destination = index + (down ? 1 : -1)
        guard actions.indices.contains(destination) else { return }
        actions.swapAt(index, destination)
        synchronizeActiveActionOrder()
    }

    private func setAction(_ id: UUID, isEnabled: Bool) {
        var enabledIDs = Set(activeActionIDs)
        if isEnabled {
            enabledIDs.insert(id)
        } else {
            enabledIDs.remove(id)
        }
        activeActionIDs = actions.map(\.id).filter(enabledIDs.contains)
        ActionRouter.shared.reloadActions()
    }

    private func synchronizeActiveActionOrder() {
        let enabledIDs = Set(activeActionIDs)
        let orderedIDs = actions.map(\.id).filter(enabledIDs.contains)
        guard activeActionIDs != orderedIDs else { return }
        activeActionIDs = orderedIDs
        ActionRouter.shared.reloadActions()
    }

    private func selectionChanged(_ selection: Set<DialAction>) {
        manager.previewedActionID = selection.count == 1 ? selection.first?.id : nil
    }
}

private struct ActionSettingsRow: View {
    @Environment(\.luminareItemBeingHovered) private var isHovering
    @State private var isDetailsPresented = false

    @Binding var action: DialAction
    let isEnabled: Binding<Bool>
    let moveUp: () -> Void
    let moveDown: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)

            actionButton

            Spacer()

            HStack(spacing: 8) {
                moveButton(systemName: "arrow.up", action: moveUp)
                moveButton(systemName: "arrow.down", action: moveDown)
            }
            .foregroundStyle(isHovering ? .primary : .secondary)
        }
        .padding(.horizontal, 12)
    }

    private var actionButton: some View {
        Button {
            isDetailsPresented = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: action.symbolName)
                    .frame(width: 18, alignment: .center)

                Text(action.name)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .luminareContentSize(contentMode: .fit, hasFixedHeight: true)
        .luminareRoundingBehavior(top: true, bottom: true)
        .luminareFilledStates([.hovering, .pressed])
        .luminareBorderedStates(.hovering)
        .luminareMinHeight(24)
        .padding(.leading, -4)
        .luminareModal(isPresented: $isDetailsPresented) {
            Rectangle()
                .fill(.windowBackground)
                .frame(width: 400, height: 300)
        }
        .luminareModalClosesOnDefocus()
    }

    private func moveButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 27, height: 27)
                .font(.callout)
                .contentShape(.rect)
        }
        .luminareContentSize(aspectRatio: 1, contentMode: .fit, hasFixedHeight: true)
        .luminareRoundingBehavior(top: true, bottom: true)
    }
}
