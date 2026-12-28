import AppKit
import Defaults
import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit
import UniformTypeIdentifiers

struct ActionDetailsView: View {
    private enum Tab: Equatable {
        case input
        case settings
        case compatibility

        var title: LocalizedStringKey {
            switch self {
            case .input: "Input"
            case .settings: "Settings"
            case .compatibility: "Compatibility"
            }
        }

        var symbol: SFSymbol {
            switch self {
            case .input: .dialMedium
            case .settings: .gearshape
            case .compatibility: .appBadge
            }
        }
    }

    @Binding var isPresented: Bool
    @Binding var mediaDestination: MediaDestination
    @State private var action: DialAction
    @State private var selectedTab = Tab.input
    @State private var selectedApplications: Set<String> = []
    @State private var expandedInputDescriptionIDs: Set<DialActionInput> = []
    @Default(.globalDirectionReversed) private var globalDirectionReversed
    @Default(.actionsDirectionReversed) private var actionsDirectionReversed
    @Default(.steppedActionStepsPerRotation) private var globalDetentsPerRotation

    private let profileActions: [DialAction]
    private let enabledActionIDs: Set<UUID>
    private let adapters: () -> [AdapterClient]
    private let onActionChange: (DialAction) -> Void

    init(
        action: DialAction,
        profileActions: [DialAction] = [],
        enabledActionIDs: Set<UUID> = [],
        mediaDestination: Binding<MediaDestination>,
        isPresented: Binding<Bool>,
        initiallyExpandedInputDescriptionIDs: Set<DialActionInput> = [],
        adapters: @escaping () -> [AdapterClient] = { AdapterRegistry.shared.adapters },
        onActionChange: @escaping (DialAction) -> Void
    ) {
        self._action = State(initialValue: action)
        self.profileActions = profileActions
        self.enabledActionIDs = enabledActionIDs
        self._mediaDestination = mediaDestination
        self._isPresented = isPresented
        self._expandedInputDescriptionIDs = State(initialValue: initiallyExpandedInputDescriptionIDs)
        self.adapters = adapters
        self.onActionChange = onActionChange
    }

    @Environment(\.luminareAnimation) private var animation

    private var tabs: [Tab] {
        if action.isCommand {
            switch action.kind {
            case .keyboard: [.input, .settings, .compatibility]
            case .adapter where !configurationFields.isEmpty: [.input, .settings, .compatibility]
            default: [.input, .compatibility]
            }
        } else {
            switch action.kind {
            case .keyboard, .brightness, .media: [.input, .settings, .compatibility]
            case .adapter where !configurationFields.isEmpty: [.input, .settings, .compatibility]
            default: [.input, .compatibility]
            }
        }
    }

    private var adapterMetadata: DialAdapterMetadata? {
        guard case let .adapter(configuration) = action.kind else { return nil }
        return adapters().first { adapter in
            adapter.id == configuration.extensionBundleIdentifier
                && adapter.metadata?.identifier == configuration.adapterIdentifier
        }?.metadata
    }

    private var configurationFields: [DialAdapterConfigurationField] {
        guard case let .adapter(configuration) = action.kind,
              let adapterMetadata
        else { return [] }
        return adapterMetadata.configurationFields(for: configuration.actionID)
    }

    var body: some View {
        VStack(spacing: 0) {
            LuminareSection {
                LuminarePicker(elements: tabs, selection: $selectedTab, columns: tabs.count) { tab in
                    HStack(spacing: 6) {
                        Image(systemSymbol: tab == .input && action.isCommand ? .boltFill : tab.symbol)
                        if tab == .input, action.isCommand {
                            Text("Command")
                        } else {
                            Text(tab.title)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .luminareRoundingBehavior(top: true, bottom: true)
                .luminareContentSize(hasFixedHeight: true)
            }
            .luminareSectionMaxWidth(.infinity)
            .padding(16)

            Divider()

            LuminareForm {
                switch selectedTab {
                case .input:
                    inputSettings
                case .settings:
                    settings
                case .compatibility:
                    compatibilitySettings
                }
            }

            Divider()

            HStack(spacing: 8) {
                resetMenu
                Button(TK.Action.done) {
                    if action.keyboardConfiguration != nil {
                        action.name = action.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    isPresented = false
                }
                .buttonStyle(.luminare(overrideUseMainStyle: true))
                .disabled(action.keyboardConfiguration != nil && action.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .luminareCornerRadius(8)
            .frame(height: 32)
            .padding(16)
        }
        .animation(animation, value: selectedTab)
        .onChange(of: action) { _, action in
            onActionChange(action)
        }
        .onChange(of: tabs) { _, tabs in
            if !tabs.contains(selectedTab) {
                selectedTab = .input
            }
        }
    }

    private var resetMenu: some View {
        Menu {
            Button("Reset Input") { action.resetInput() }
                .disabled(!action.hasCustomInput)

            if action.isCommand {
                Button("Reset Settings", action: resetCommandSettings)
                    .disabled(!hasCustomCommandSettings)
            } else {
                switch action.kind {
                case .brightness:
                    Button("Reset Settings") { action.brightnessTarget = .underCursor }
                        .disabled(action.brightnessTarget == .underCursor)
                case .media:
                    let defaultPlayer = Defaults.Keys.mediaDestination.defaultValue
                    Button("Reset Settings") { mediaDestination = defaultPlayer }
                        .disabled(mediaDestination == defaultPlayer)
                case let .adapter(configuration):
                    if let adapterMetadata {
                        let defaults = adapterMetadata.configurationValues(for: configuration.actionID, overrides: [:])
                        if !defaults.isEmpty {
                            let values = adapterMetadata.configurationValues(
                                for: configuration.actionID, overrides: configuration.configuration
                            )
                            Button("Reset Settings") {
                                var restored = configuration
                                restored.configuration = defaults
                                action.kind = .adapter(restored)
                            }
                            .disabled(values == defaults)
                        }
                    }
                default:
                    EmptyView()
                }
            }
        } label: {
            Image(systemSymbol: .arrowCounterclockwise)
                .frame(width: 32, height: 32)
        }
        .menuIndicator(.hidden)
        .fixedSize(horizontal: true, vertical: false)
        .luminareRoundingBehavior(top: true, bottom: true)
        .accessibilityLabel("Restore Defaults")
        .help("Restore Defaults")
    }

    @ViewBuilder private var settings: some View {
        switch action.kind {
        case .keyboard:
            ShortcutConfigurationView(action: $action)
        case .media:
            MediaPlayerSettings(destination: $mediaDestination)
        case .brightness:
            LuminareSection {
                BrightnessTargetPicker(selection: $action.brightnessTarget)
                    .luminareRoundingBehavior(top: true, bottom: true)
            }
        case .adapter:
            if let adapterMetadata {
                AdapterActionConfigurationSettings(
                    action: $action,
                    metadata: adapterMetadata,
                    fields: configurationFields
                )
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var inputSettings: some View {
        if action.isCommand {
            commandInputSettings
        } else {
            toolInputSettings
        }
    }

    private var commandInputSettings: some View {
        LuminareSection {
            CommandDismissalPicker(action: $action, top: true)

            LuminareToggle("Haptic feedback", isOn: $action.hapticsEnabled)
                .luminareRoundingBehavior(bottom: true)
        }
    }

    private var toolInputSettings: some View {
        LuminareSection(footerSpacing: 8) {
            LuminareToggle(isOn: $action.directionReversed) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Reverse direction")
                    Text(rotationDirectionDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .luminareRoundingBehavior(top: true)

            LuminareSlider(
                "Sensitivity",
                value: $action.sensitivity,
                in: 0.1 ... 10,
                format: .number.precision(.fractionLength(1))
            )

            if supportsSteppedInput {
                LuminareToggle("Custom detents", isOn: customDetentsEnabled)

                if action.detentsPerRotation != nil {
                    LuminareSlider(
                        value: detentsPerRotation,
                        in: SteppedRotationConfiguration.supportedStepsPerRotation,
                        sliderStep: 1,
                        format: .number.precision(.fractionLength(0))
                    ) { value in
                        HStack(spacing: 4) {
                            value
                            Text("steps").fontDesign(.monospaced)
                        }
                    } label: {
                        Text("Detents per rotation")
                    }
                }
            }

            LuminareCompose("Secondary action") {
                LuminareCompactPicker(selection: $action.secondaryActionID) {
                    Text("Original hold-and-turn").tag(UUID?.none)

                    ForEach(secondaryActions) { secondaryAction in
                        Text(verbatim: secondaryAction.name).tag(Optional(secondaryAction.id))
                    }

                    if secondarySelectionIsUnavailable, let secondaryActionID = action.secondaryActionID {
                        Text("Unavailable — Uses original hold-and-turn").tag(Optional(secondaryActionID))
                    }
                }
                .luminareCompactPickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: 180, alignment: .trailing)
                .accessibilityLabel("Secondary action")
                .accessibilityIdentifier("action-secondary-picker")
            }
            .help("Hold and turn to use the secondary action. Tap, then hold and turn to use the original action instead.")

            LuminareToggle("Haptic feedback", isOn: $action.hapticsEnabled)
                .luminareRoundingBehavior(bottom: true)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let secondary = selectedSecondaryAction {
                    Text("Hold and turn to use \(secondary.name). Tap, then hold and turn for the original controls.")
                } else {
                    Text("This action supports the following Dial inputs.")
                }

                ForEach(presentedInputDescriptions) { input in
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            withAnimation(animation) {
                                if expandedInputDescriptionIDs.contains(input.id) {
                                    expandedInputDescriptionIDs.remove(input.id)
                                } else {
                                    expandedInputDescriptionIDs.insert(input.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemSymbol: input.input.symbol)
                                    .frame(width: 14)
                                Text(input.title)
                                    .fontWeight(.medium)
                                Image(systemSymbol: .chevronRight)
                                    .font(.caption2.weight(.semibold))
                                    .rotationEffect(
                                        .degrees(expandedInputDescriptionIDs.contains(input.id) ? 90 : 0)
                                    )
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        if expandedInputDescriptionIDs.contains(input.id) {
                            Text(input.description)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .font(.caption)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
        }
    }

    private var defaultCommandDismissal: DialAdapterCommandDismissal? {
        switch action.kind {
        case .keyboard:
            .dismiss
        case let .adapter(configuration):
            adapterMetadata?.actions
                .first(where: { $0.id == configuration.actionID })?
                .commandDismissal
        default:
            nil
        }
    }

    private var defaultAdapterConfiguration: [String: DialAdapterConfigurationValue]? {
        guard case let .adapter(configuration) = action.kind, let adapterMetadata else { return nil }
        return adapterMetadata.configurationValues(for: configuration.actionID, overrides: [:])
    }

    private var hasCustomCommandSettings: Bool {
        guard let defaultCommandDismissal else { return false }
        if action.commandDismissal != defaultCommandDismissal { return true }
        guard case let .adapter(configuration) = action.kind,
              let defaults = defaultAdapterConfiguration,
              let adapterMetadata
        else { return false }
        return adapterMetadata.configurationValues(
            for: configuration.actionID,
            overrides: configuration.configuration
        ) != defaults
    }

    private func resetCommandSettings() {
        guard let defaultCommandDismissal else { return }
        action.commandDismissal = defaultCommandDismissal
        guard case var .adapter(configuration) = action.kind,
              let defaults = defaultAdapterConfiguration
        else { return }
        configuration.configuration = defaults
        action.kind = .adapter(configuration)
    }

    private var secondaryActions: [DialAction] {
        ActionDetailsPresentation.secondaryActions(
            for: action,
            profileActions: profileActions,
            enabledActionIDs: enabledActionIDs
        )
    }

    private var selectedSecondaryAction: DialAction? {
        guard let secondaryActionID = action.secondaryActionID else { return nil }
        return secondaryActions.first { $0.id == secondaryActionID }
    }

    private var secondarySelectionIsUnavailable: Bool {
        action.secondaryActionID != nil && selectedSecondaryAction == nil
    }

    private var presentedInputDescriptions: [DialActionInputDescription] {
        ActionDetailsPresentation.inputDescriptions(
            action.inputDescriptions,
            secondaryAction: selectedSecondaryAction
        )
    }

    private var supportsSteppedInput: Bool {
        action.rotationInputMode(pressed: false) == .stepped
            || action.rotationInputMode(pressed: true) == .stepped
    }

    private var customDetentsEnabled: Binding<Bool> {
        Binding(
            get: { action.detentsPerRotation != nil },
            set: { enabled in
                action.detentsPerRotation = enabled ? globalDetentsPerRotation : nil
            }
        )
    }

    private var detentsPerRotation: Binding<Double> {
        Binding(
            get: { action.detentsPerRotation ?? globalDetentsPerRotation },
            set: { action.detentsPerRotation = $0 }
        )
    }

    private var rotationDirectionDescription: String {
        ActionDetailsPresentation.rotationDirectionDescription(
            globalDirectionReversed: globalDirectionReversed,
            actionsDirectionReversed: actionsDirectionReversed,
            actionDirectionReversed: action.directionReversed
        )
    }

    @ViewBuilder
    private var compatibilitySettings: some View {
        LuminareSection {
            LuminarePicker(
                elements: DialAction.ApplicationCompatibility.Mode.allCases,
                selection: compatibilityMode,
                columns: 2
            ) { mode in
                Text(mode.title)
                    .frame(maxWidth: .infinity)
            }
            .luminareRoundingBehavior(top: true, bottom: true)
        }

        LuminareSection("Applications") {
            LuminareButtonRow {
                Button("Add", action: showApplicationChooser)

                Button("Remove", role: .destructive, action: removeSelectedApplications)
                    .disabled(selectedApplications.isEmpty)
                    .keyboardShortcut(.delete)
            }
            .luminareRoundingBehavior(top: true)

            LuminareList(
                items: compatibilityBundleIdentifiers,
                selection: $selectedApplications,
                id: \.self
            ) { bundleIdentifier in
                ActionApplicationRow(bundleIdentifier: bundleIdentifier.wrappedValue)
            } emptyView: {
                HStack {
                    Spacer()
                    VStack {
                        Text("No applications")
                            .font(.title3)
                        Text("Press \"Add\" to add an application")
                            .font(.caption)
                    }
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding()
            }
            .luminareRoundingBehavior(bottom: true)
            .luminareListFixedHeight(until: .infinity)
        }

        Button("Revert to Default", role: .destructive, action: revertCompatibility)
            .disabled(action.applicationCompatibilityOverride == nil)
            .buttonStyle(.luminare(overrideUseMainStyle: true))
            .luminareCornerRadius(8)
    }

    private var compatibilityMode: Binding<DialAction.ApplicationCompatibility.Mode> {
        Binding(
            get: { action.applicationCompatibility.mode },
            set: { mode in
                var compatibility = action.applicationCompatibility
                compatibility.mode = mode
                action.applicationCompatibilityOverride = compatibility
            }
        )
    }

    private var compatibilityBundleIdentifiers: Binding<[String]> {
        Binding(
            get: { action.applicationCompatibility.bundleIdentifiers },
            set: { bundleIdentifiers in
                var compatibility = action.applicationCompatibility
                compatibility.bundleIdentifiers = bundleIdentifiers
                action.applicationCompatibilityOverride = compatibility
            }
        )
    }

    private func showApplicationChooser() {
        Task { @MainActor in
            let selectedBundleIdentifiers = await ActionApplicationSelection.choose(multiple: true)
            guard !selectedBundleIdentifiers.isEmpty else { return }
            compatibilityBundleIdentifiers.wrappedValue = ActionApplicationSelection.adding(
                selectedBundleIdentifiers,
                to: action.applicationCompatibility.bundleIdentifiers
            )
        }
    }

    private func removeSelectedApplications() {
        var compatibility = action.applicationCompatibility
        compatibility.bundleIdentifiers.removeAll(where: selectedApplications.contains)
        action.applicationCompatibilityOverride = compatibility
        selectedApplications = []
    }

    private func revertCompatibility() {
        action.applicationCompatibilityOverride = nil
        selectedApplications = []
    }
}

nonisolated enum ActionDetailsPresentation {
    static func rotationDirectionDescription(
        globalDirectionReversed: Bool,
        actionsDirectionReversed: Bool,
        actionDirectionReversed: Bool
    ) -> String {
        ActionInputResolver.directionIsReversed(
            globalDirectionReversed: globalDirectionReversed,
            actionsDirectionReversed: actionsDirectionReversed,
            actionDirectionReversed: actionDirectionReversed
        )
            ? #tk("This action currently moves opposite to the dial’s rotation.")
            : #tk("This action currently follows the dial’s rotation.")
    }

    static func secondaryActions(
        for action: DialAction,
        profileActions: [DialAction],
        enabledActionIDs: Set<UUID>
    ) -> [DialAction] {
        guard !action.isCommand else { return [] }
        // A secondary runs only its free turn. Two tools can therefore safely point at each other.
        return profileActions.filter {
            !$0.isCommand && $0.id != action.id && enabledActionIDs.contains($0.id)
        }
    }

    static func inputDescriptions(
        _ inputDescriptions: [DialActionInputDescription],
        secondaryAction: DialAction?
    ) -> [DialActionInputDescription] {
        inputDescriptions.compactMap { inputDescription in
            switch inputDescription.input {
            case .doubleClick:
                nil
            case .click:
                .init(
                    input: inputDescription.input,
                    title: #tk("Hold and release"),
                    description: inputDescription.description
                )
            case .pressRotateClockwise:
                .init(
                    input: inputDescription.input,
                    title: secondaryAction == nil ? #tk("Hold and rotate clockwise") : #tk("Tap, then hold and rotate clockwise"),
                    description: inputDescription.description
                )
            case .pressRotateCounterclockwise:
                .init(
                    input: inputDescription.input,
                    title: secondaryAction == nil ? #tk("Hold and rotate counterclockwise") : #tk("Tap, then hold and rotate counterclockwise"),
                    description: inputDescription.description
                )
            default:
                inputDescription
            }
        }
    }
}

nonisolated enum ActionApplicationSelection {
    @MainActor static func choose(multiple: Bool) async -> [String] {
        guard let window = NSApp.keyWindow else { return [] }
        let panel = NSOpenPanel()
        panel.worksWhenModal = true
        panel.allowsMultipleSelection = multiple
        panel.allowedContentTypes = [.application]
        panel.prompt = #tk("Add")
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        guard await panel.beginSheetModal(for: window) == .OK else { return [] }
        return panel.urls.compactMap { bundleIdentifier(for: $0) }
    }

    static func adding(_ selectedBundleIdentifiers: [String], to existing: [String]) -> [String] {
        selectedBundleIdentifiers.reduce(into: existing) { result, bundleIdentifier in
            if !result.contains(bundleIdentifier) {
                result.append(bundleIdentifier)
            }
        }
    }

    static func bundleIdentifier(for url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
            ?? NSMetadataItem(url: url)?.value(forAttribute: NSMetadataItemCFBundleIdentifierKey) as? String
    }
}

private struct ActionApplicationRow: View {
    let bundleIdentifier: String

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(displayName)
                    .lineLimit(1)
                Text(bundleIdentifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
    }

    private var applicationURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    private var displayName: String {
        guard let applicationURL else { return bundleIdentifier }
        return Bundle(url: applicationURL)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle(url: applicationURL)?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? applicationURL.deletingPathExtension().lastPathComponent
    }

    private var icon: NSImage {
        guard let applicationURL else {
            return NSWorkspace.shared.icon(for: .applicationBundle)
        }
        return NSWorkspace.shared.icon(forFile: applicationURL.path)
    }
}

private extension DialAction.ApplicationCompatibility.Mode {
    var title: LocalizedStringKey {
        switch self {
        case .blacklist: "Blacklist"
        case .whitelist: "Whitelist"
        }
    }
}
