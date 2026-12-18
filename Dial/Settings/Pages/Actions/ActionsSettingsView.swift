import Defaults
import Luminare
import SFSafeSymbols
import SwiftUI

nonisolated enum ActionsSettingsModel {
    static func replacing(_ action: DialAction, in actions: [DialAction]) -> [DialAction] {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else { return actions }
        var actions = actions
        actions[index] = action
        return actions
    }

    static func previewedActionID(
        selection: Set<DialAction>,
        activeActionIDs: [UUID]
    ) -> UUID? {
        guard selection.count == 1,
              let selectedAction = selection.first,
              activeActionIDs.contains(selectedAction.id)
        else { return nil }
        return selectedAction.id
    }
}

struct ActionsSettingsView: View {
    @Bindable var manager: SettingsWindowManager
    @Default(.actionsDirectionReversed) private var actionsDirectionReversed

    @Default(.systemActions) private var actions
    @Default(.activeActionIDs) private var activeActionIDs
    @State private var selectedActions: Set<DialAction> = []
    @State private var isActionPickerPresented = false
    @State private var adapterRegistry = AdapterRegistry.shared

    var body: some View {
        LuminareForm {
            LuminareSection {
                DialToggle("Reverse direction for all actions", isOn: $actionsDirectionReversed)
                    .luminareRoundingBehavior(top: true, bottom: true)
            }

            LuminareSection(
                footerKey: activeActionIDs.count >= DialRingLayout.capacity
                    ? "You can enable up to 24 actions. Turn one off to enable another."
                    : "Hold the dial to open the menu, rotate to choose an action, and release to commit the selection."
            ) {
                LuminareButtonRow {
                    Button {
                        isActionPickerPresented = true
                    } label: {
                        HStack(spacing: 6) {
                            Text("Add")
                            Image(systemSymbol: .chevronDown)
                                .font(.caption)
                        }
                    }
                    .disabled(availableProviders.isEmpty || activeActionIDs.count >= DialRingLayout.capacity)
                    .luminarePopover(
                        isPresented: $isActionPickerPresented,
                        arrowEdge: .top,
                        shouldHideAnchor: true,
                        shouldAnimate: false
                    ) {
                        AvailableActionPickerView(providers: availableProviders) { action in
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
                        canEnable: activeActionIDs.count < DialRingLayout.capacity,
                        moveUp: { moveAction(action.wrappedValue, down: false) },
                        moveDown: { moveAction(action.wrappedValue, down: true) },
                        onActionChange: updateAction
                    )
                } emptyView: {
                    HStack {
                        Spacer()
                        VStack {
                            Text("No actions")
                                .font(.title3)
                            Text("Press \"Add\" to add an action")
                                .font(.caption)
                        }
                        Spacer()
                    }
                    .foregroundStyle(.secondary)
                    .padding()
                }
                .luminareRoundingBehavior(bottom: true)
                .onChange(of: actions) { _, _ in synchronizeActiveActionOrder() }
                .onChange(of: selectedActions) { _, selection in selectionChanged(selection) }
            }
        }
        .onDisappear {
            manager.previewedActionID = nil
            manager.mockedApplicationBundleIdentifier = nil
        }
    }

    private var availableProviders: [ActionProvider] {
        AvailableActionPickerModel.availableProviders(
            ActionProviderCatalog.providers(adapters: adapterRegistry.adapters),
            existingIDs: Set(actions.map(\.id))
        )
    }

    private func addAction(_ action: DialAction) {
        guard activeActionIDs.count < DialRingLayout.capacity, action.kind != .none,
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
        selectionChanged(selectedActions)
        ActionRouter.shared.reloadActions()
    }

    private func synchronizeActiveActionOrder() {
        let enabledIDs = Set(activeActionIDs)
        let orderedIDs = actions.map(\.id).filter(enabledIDs.contains)
        if activeActionIDs != orderedIDs {
            activeActionIDs = orderedIDs
        }
        ActionRouter.shared.reloadActions()
    }

    private func updateAction(_ action: DialAction) {
        let updatedActions = ActionsSettingsModel.replacing(action, in: actions)
        guard updatedActions != actions else { return }
        actions = updatedActions
        ActionRouter.shared.reloadActions()
    }

    private func selectionChanged(_ selection: Set<DialAction>) {
        manager.previewedActionID = ActionsSettingsModel.previewedActionID(
            selection: selection,
            activeActionIDs: activeActionIDs
        )
    }
}

private struct ActionSettingsRow: View {
    @Environment(\.luminareItemBeingHovered) private var isHovering
    @State private var isDetailsPresented = false

    @Binding var action: DialAction
    let isEnabled: Binding<Bool>
    let canEnable: Bool
    let moveUp: () -> Void
    let moveDown: () -> Void
    let onActionChange: (DialAction) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!canEnable && !isEnabled.wrappedValue)

            actionButton

            Spacer()

            HStack(spacing: 8) {
                moveButton(symbol: .arrowUp, action: moveUp)
                moveButton(symbol: .arrowDown, action: moveDown)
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
                Image(systemSymbol: action.symbol)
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
            ActionDetailsView(
                action: action,
                isPresented: $isDetailsPresented,
                onActionChange: onActionChange
            )
            .frame(width: 400, height: 460)
        }
        .luminareModalClosesOnDefocus(false)
    }

    private func moveButton(symbol: SFSymbol, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemSymbol: symbol)
                .frame(width: 27, height: 27)
                .font(.callout)
                .contentShape(.rect)
        }
        .luminareContentSize(aspectRatio: 1, contentMode: .fit, hasFixedHeight: true)
        .luminareRoundingBehavior(top: true, bottom: true)
    }
}
