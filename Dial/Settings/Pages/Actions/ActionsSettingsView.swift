import Defaults
import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI

nonisolated enum ActionsSettingsModel {
    static func customCommand() -> DialAction {
        var command = DialAction.customShortcut(
            name: String(localized: "Command"),
            symbol: .boltFill
        )
        command.commandDismissal = .dismiss
        return command
    }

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

    private let router = ActionRouter.shared

    var body: some View {
        LuminareForm {
            LuminareSection {
                DialToggle("Reverse direction for all actions", isOn: $actionsDirectionReversed)
                    .luminareRoundingBehavior(top: true)
                ActionProfilePicker(selection: $manager.editingProfileID, router: router)
                    .luminareRoundingBehavior(bottom: true)
            }

            ActionListEditor(profile: profileBinding(for: manager.editingProfileID), previewedActionID: $manager.previewedActionID)
                .id(manager.editingProfileID)
        }
        .onChange(of: manager.editingProfileID) {
            manager.previewedActionID = nil
            manager.mockedApplicationBundleIdentifier = nil
        }
        .onDisappear {
            manager.previewedActionID = nil
            manager.mockedApplicationBundleIdentifier = nil
            manager.editingProfileID = nil
        }
    }

    private func profileBinding(for identifier: String?) -> Binding<ActionProfile> {
        Binding(
            get: { router.profiles.profile(for: identifier) },
            set: { updated in
                var profile = updated
                profile.synchronizeOrder()
                router.updateProfile(profile, for: identifier)
            }
        )
    }
}

private struct ActionListEditor: View {
    @Binding var profile: ActionProfile
    @Binding var previewedActionID: UUID?
    @State private var selectedActions: Set<DialAction> = []
    @State private var isActionPickerPresented = false
    @State private var isCustomActionEditorPresented = false
    @State private var customActionDraft = DialAction.customShortcut()
    private let adapterRegistry = AdapterRegistry.shared
    private var actions: [DialAction] { profile.actions }
    private var activeActionIDs: [UUID] { profile.activeIDs }

    var body: some View {
        let enabled = Set(activeActionIDs)
        LuminareSection(footerSpacing: 8) {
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
                .accessibilityIdentifier("actions-add")
                .disabled(activeActionIDs.count >= DialRingLayout.capacity)
                .luminarePopover(
                    isPresented: $isActionPickerPresented,
                    arrowEdge: .top,
                    shouldHideAnchor: true,
                    shouldAnimate: false
                ) {
                    AvailableActionPickerView(
                        providers: availableProviders,
                        onCreateShortcut: beginCreatingShortcut,
                        onCreateCommand: beginCreatingCommand
                    ) { action in
                        addAction(action)
                    }
                }

                Button("Remove", role: .destructive, action: removeSelectedActions)
                    .disabled(selectedActions.isEmpty)
                    .keyboardShortcut(.delete)
            }
            .luminareRoundingBehavior(top: true)

            LuminareList(
                items: $profile.actions,
                selection: $selectedActions,
                id: \.id
            ) { action in
                ActionSettingsRow(
                    action: action,
                    profileActions: actions,
                    enabledActionIDs: enabled,
                    mediaDestination: $profile.mediaDestination,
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
            .onChange(of: selectedActions) { _, selection in selectionChanged(selection) }
            .onChange(of: activeActionIDs) { selectionChanged(selectedActions) }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if activeActionIDs.count >= DialRingLayout.capacity {
                    Text("You can enable up to 24 actions. Turn one off to enable another.")
                }
                Text("Tap to open the menu, turn to browse, then tap to select. Double-tap to switch back to the previous tool.")
                Text("Hold and release to close the menu without selecting.")
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
        }
        .luminareModal(isPresented: $isCustomActionEditorPresented) {
            ShortcutActionEditorView(
                action: $customActionDraft,
                onCancel: { isCustomActionEditorPresented = false },
                onSave: finishCreatingCustomAction
            )
            .frame(width: 440, height: 520)
        }
        .luminareModalClosesOnDefocus(false)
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

        var updated = profile
        guard updated.insert(action) else { return }
        profile = updated
        selectedActions = [action]
    }

    private func beginCreatingShortcut() {
        customActionDraft = .customShortcut()
        isCustomActionEditorPresented = true
    }

    private func beginCreatingCommand() {
        customActionDraft = ActionsSettingsModel.customCommand()
        isCustomActionEditorPresented = true
    }

    private func finishCreatingCustomAction(_ action: DialAction) {
        addAction(action)
        isCustomActionEditorPresented = false
    }

    private func removeSelectedActions() {
        let selectedIDs = Set(selectedActions.map(\.id))
        profile.remove(ids: selectedIDs)
        selectedActions = []
    }

    private func moveAction(_ action: DialAction, down: Bool) {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else { return }
        let destination = index + (down ? 1 : -1)
        guard actions.indices.contains(destination) else { return }
        profile.actions.swapAt(index, destination)
    }

    private func setAction(_ id: UUID, isEnabled: Bool) {
        if isEnabled {
            guard activeActionIDs.count < DialRingLayout.capacity else { return }
            profile.activeIDs.append(id)
        } else {
            profile.activeIDs.removeAll { $0 == id }
        }
    }

    private func updateAction(_ action: DialAction) {
        let updatedActions = ActionsSettingsModel.replacing(action, in: actions)
        guard updatedActions != actions else { return }
        profile.actions = updatedActions
    }

    private func selectionChanged(_ selection: Set<DialAction>) {
        previewedActionID = ActionsSettingsModel.previewedActionID(
            selection: selection,
            activeActionIDs: activeActionIDs
        )
    }
}

private struct ActionSettingsRow: View {
    @Environment(\.luminareItemBeingHovered) private var isHovering
    @State private var isDetailsPresented = false

    @Binding var action: DialAction
    let profileActions: [DialAction]
    let enabledActionIDs: Set<UUID>
    @Binding var mediaDestination: MediaDestination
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
                if action.isCommand {
                    Image(systemSymbol: .boltFill)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Command")
                }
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
                profileActions: profileActions,
                enabledActionIDs: enabledActionIDs,
                mediaDestination: $mediaDestination,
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
