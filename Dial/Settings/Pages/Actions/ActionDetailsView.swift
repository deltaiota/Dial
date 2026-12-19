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
    @State private var adapterRegistry = AdapterRegistry.shared
    @Default(.globalDirectionReversed) private var globalDirectionReversed
    @Default(.actionsDirectionReversed) private var actionsDirectionReversed
    @Default(.steppedActionStepsPerRotation) private var globalDetentsPerRotation

    private let onActionChange: (DialAction) -> Void

    init(
        action: DialAction,
        mediaDestination: Binding<MediaDestination>,
        isPresented: Binding<Bool>,
        initiallyExpandedInputDescriptionIDs: Set<DialActionInput> = [],
        onActionChange: @escaping (DialAction) -> Void
    ) {
        self._action = State(initialValue: action)
        self._mediaDestination = mediaDestination
        self._isPresented = isPresented
        self._expandedInputDescriptionIDs = State(initialValue: initiallyExpandedInputDescriptionIDs)
        self.onActionChange = onActionChange
    }

    @Environment(\.luminareAnimation) private var animation

    private var tabs: [Tab] {
        configurationFields.isEmpty && !action.isCustomShortcut && !action.isBrightness
            ? [.input, .compatibility]
            : [.input, .settings, .compatibility]
    }

    private var adapterMetadata: DialAdapterMetadata? {
        guard case let .adapter(configuration) = action.kind else { return nil }
        return adapterRegistry.adapters.first { adapter in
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
                        Image(systemSymbol: tab.symbol)
                        Text(tab.title)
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
                    if action.isCustomShortcut {
                        ShortcutConfigurationView(action: $action, includesIdentity: true)
                    } else if action.isBrightness {
                        LuminareSection {
                            BrightnessTargetPicker(selection: $action.brightnessTarget)
                                .luminareRoundingBehavior(top: true, bottom: true)
                        }
                    } else if let adapterMetadata {
                        AdapterActionConfigurationSettings(
                            action: $action,
                            metadata: adapterMetadata,
                            fields: configurationFields
                        )
                    }
                case .compatibility:
                    compatibilitySettings
                }
            }

            Divider()

            Button(TK.Action.done) {
                if action.isCustomShortcut {
                    action.name = action.name.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                isPresented = false
            }
            .buttonStyle(.luminare(overrideUseMainStyle: true))
            .disabled(action.isCustomShortcut && action.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

    @ViewBuilder private var inputSettings: some View {
        if case .media = action.kind { MediaPlayerSettings(destination: $mediaDestination) }

        LuminareSection(footerSpacing: 8) {
            DialToggle(isOn: $action.directionReversed) {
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
                DialToggle("Custom detents", isOn: customDetentsEnabled)

                if action.detentsPerRotation != nil {
                    LuminareSlider(
                        value: detentsPerRotation,
                        in: SteppedRotationConfiguration.supportedStepsPerRotation,
                        step: 1,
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

            DialToggle("Haptic feedback", isOn: $action.hapticsEnabled)
                .luminareRoundingBehavior(bottom: true)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("This action supports the following Dial inputs.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                ForEach(action.inputDescriptions) { input in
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
        }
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
            ? #tk("Final rotation is opposite the physical rotation direction.")
            : #tk("Final rotation matches the physical rotation direction.")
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

private extension DialAction {
    var isBrightness: Bool {
        if case .brightness = kind { true } else { false }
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
