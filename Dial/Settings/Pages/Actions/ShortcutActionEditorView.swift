import AppKit
import Carbon.HIToolbox
import DialAdapterKit
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

struct ShortcutActionEditorView: View {
    @Binding var action: DialAction
    let onCancel: () -> Void
    let onSave: (DialAction) -> Void

    private var saveTitle: LocalizedStringKey {
        action.isCommand ? "Add Command" : "Add Shortcut"
    }

    private var editorPrefix: String {
        action.isCommand ? "command" : "shortcut"
    }

    var body: some View {
        VStack(spacing: 0) {
            LuminareForm {
                ShortcutConfigurationView(action: $action)

                if action.isCommand {
                    LuminareSection("Command") {
                        CommandDismissalPicker(action: $action, top: true, bottom: true)
                    }
                }
            }

            Divider()

            HStack {
                Button("Cancel", role: .cancel, action: onCancel)
                    .buttonStyle(.luminare)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("\(editorPrefix)-editor-cancel")

                Spacer()

                Button(saveTitle, action: save)
                    .buttonStyle(.luminare(overrideUseMainStyle: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(action.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("\(editorPrefix)-editor-save")
            }
            .luminareCornerRadius(8)
            .frame(height: 32)
            .padding(16)
        }
    }

    private func save() {
        var result = action
        result.name = result.name.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(result)
    }
}

struct ShortcutConfigurationView: View {
    private enum Field: Hashable { case name }

    @Binding var action: DialAction
    @State private var choosingIcon = false
    @FocusState private var focusedField: Field?

    private var configurationTitle: LocalizedStringKey {
        action.isCommand ? "Command" : "Shortcut"
    }

    private var editorPrefix: String {
        action.isCommand ? "command" : "shortcut"
    }

    private static let symbols: [SFSymbol] = [
        .keyboard, .command, .boltFill, .wandAndSparkles, .starFill, .heartFill,
        .playpauseFill, .arrowLeftArrowRight, .arrowUpArrowDown, .rectangleOnRectangle,
        .documentOnDocument, .trash, .magnifyingglass, .cameraFill, .microphoneFill, .speakerWave2Fill,
        .paintbrushFill, .pencil, .scissors, .link, .globe, .appleTerminalFill, .gearshapeFill, .appFill
    ]

    var body: some View {
        Group {
            LuminareSection(configurationTitle) {
                LuminareCompose("Name") {
                    HStack(spacing: 8) {
                        Button { choosingIcon = true } label: {
                            Image(systemSymbol: action.shortcutSymbol)
                                .frame(width: 30, height: 24)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.luminare)
                        .luminareContentSize(contentMode: .fit, hasFixedHeight: true)
                        .luminareRoundingBehavior(top: true, bottom: true)
                        .accessibilityLabel("Icon")
                        .accessibilityIdentifier("\(editorPrefix)-editor-icon")
                        .luminarePopover(isPresented: $choosingIcon, arrowEdge: .top, shouldHideAnchor: true) {
                            ShortcutIconGrid(symbols: Self.symbols, selection: $action.shortcutSymbol) {
                                choosingIcon = false
                            }
                        }

                        TextField("Name", text: $action.name)
                            .textFieldStyle(.roundedBorder)
                            .focused($focusedField, equals: .name)
                            .accessibilityIdentifier("\(editorPrefix)-editor-name")
                            .frame(width: 190)
                    }
                }
                .luminareRoundingBehavior(top: true, bottom: true)
            }

            if action.isCommand {
                LuminareSection(
                    "Shortcut",
                    "Hold or tap each modifier, then press the final key. Press Esc to cancel."
                ) {
                    shortcutRow("Shortcut", chord: chord(\.press), top: true, bottom: true)
                }
            } else {
                LuminareSection(
                    "Dial Shortcuts",
                    "Hold or tap each modifier, then press the final key. Press Esc to cancel."
                ) {
                    shortcutRow("Rotate clockwise", chord: chord(\.clockwise), top: true)
                    shortcutRow("Rotate counterclockwise", chord: chord(\.counterclockwise))
                    shortcutRow("Hold and release", chord: chord(\.press))
                    if action.secondaryActionID == nil {
                        shortcutRow("Hold and rotate clockwise", chord: chord(\.pressClockwise))
                        shortcutRow("Hold and rotate counterclockwise", chord: chord(\.pressCounterclockwise), bottom: true)
                    } else {
                        shortcutRow("Tap, hold and rotate clockwise", chord: chord(\.pressClockwise))
                        shortcutRow(
                            "Tap, hold and rotate counterclockwise",
                            chord: chord(\.pressCounterclockwise),
                            bottom: true
                        )
                    }
                }
            }
        }
        .task {
            // Luminare makes its hosting view first responder when the panel becomes key.
            await Task.yield()
            focusedField = .name
        }
    }

    private func chord(
        _ keyPath: WritableKeyPath<DialAction.KeyboardConfiguration, KeyChord?>
    ) -> Binding<KeyChord?> {
        Binding(
            get: { action.keyboardConfiguration?[keyPath: keyPath] },
            set: { value in
                guard var configuration = action.keyboardConfiguration else { return }
                configuration[keyPath: keyPath] = value
                action.keyboardConfiguration = configuration
            }
        )
    }

    private func shortcutRow(
        _ title: LocalizedStringKey,
        chord: Binding<KeyChord?>,
        top: Bool = false,
        bottom: Bool = false
    ) -> some View {
        LuminareCompose {
            HStack(spacing: 6) {
                KeyChordRecorder(chord: chord)
                    .frame(width: 150, height: 24)

                Button {
                    chord.wrappedValue = nil
                } label: {
                    Image(systemSymbol: .xmark)
                        .frame(width: 20, height: 20)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(chord.wrappedValue == nil)
                .accessibilityLabel("Clear shortcut")
            }
        } label: {
            Text(title)
        }
        .luminareRoundingBehavior(top: top, bottom: bottom)
    }
}

struct CommandDismissalPicker: View {
    @Binding var action: DialAction
    var top = false
    var bottom = false

    var body: some View {
        LuminareCompose("After running") {
            Picker("", selection: dismissal) {
                Text("Keep menu open").tag(DialAdapterCommandDismissal.keepOpen)
                Text("Close menu").tag(DialAdapterCommandDismissal.dismiss)
            }
            .labelsHidden()
            .frame(width: 170)
            .accessibilityLabel("After running")
            .accessibilityIdentifier("command-dismissal-picker")
        }
        .luminareRoundingBehavior(top: top, bottom: bottom)
    }

    private var dismissal: Binding<DialAdapterCommandDismissal> {
        Binding(
            get: { action.commandDismissal ?? .dismiss },
            set: { action.commandDismissal = $0 }
        )
    }
}

private struct ShortcutIconGrid: View {
    let symbols: [SFSymbol]
    @Binding var selection: SFSymbol
    let dismiss: () -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 4), count: 6), spacing: 4) {
            ForEach(symbols, id: \.self) { symbol in
                let selected = selection == symbol
                Button {
                    selection = symbol
                    dismiss()
                } label: {
                    Image(systemSymbol: symbol)
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 32, height: 32)
                        .background(.tint.opacity(selected ? 0.22 : 0), in: .rect(cornerRadius: 8))
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("shortcut-icon-\(symbol.rawValue)")
            }
        }
        .frame(width: 212)
        .padding(10)
    }
}

struct ShortcutRecording {
    private(set) var modifiers: NSEvent.ModifierFlags = []
    private var held: NSEvent.ModifierFlags = []

    mutating func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        let down = flags.intersection([.command, .option, .shift, .control, .function])
        modifiers.formSymmetricDifference(down.subtracting(held))
        held = down
    }

    @MainActor func chord(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> KeyChord? {
        SystemKeyController.recordedChord(keyCode: keyCode, modifierFlags: flags.union(modifiers))
    }
}

private struct KeyChordRecorder: NSViewRepresentable {
    @Binding var chord: KeyChord?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton(title: "", target: context.coordinator, action: #selector(Coordinator.beginRecording))
        button.bezelStyle = .rounded
        button.setButtonType(.momentaryPushIn)
        button.coordinator = context.coordinator
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        context.coordinator.parent = self
        context.coordinator.updateTitle(button)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: KeyChordRecorder

        init(_ parent: KeyChordRecorder) { self.parent = parent }

        @objc func beginRecording(_ sender: RecorderButton) {
            guard sender.window?.makeFirstResponder(sender) == true else { return }
            sender.recording = ShortcutRecording()
            updateTitle(sender)
        }

        func updateTitle(_ sender: RecorderButton) {
            if let recording = sender.recording {
                let prefix = SystemKeyController.modifierLabel(for: recording.modifiers)
                sender.title = prefix.isEmpty ? #tk("Type shortcut…") : prefix + "…"
            } else {
                sender.title = parent.chord.map(SystemKeyController.displayName) ?? #tk("Record Shortcut")
            }
        }

        func record(_ event: NSEvent, sender: RecorderButton) {
            guard !event.isARepeat, let recording = sender.recording else { return }
            if event.keyCode == UInt16(kVK_Escape), event.modifierFlags.intersection([.command, .control, .shift, .option]).isEmpty {
                sender.finishRecording()
                return
            }
            guard let chord = recording.chord(keyCode: event.keyCode, flags: event.modifierFlags) else { return }
            parent.chord = chord
            sender.finishRecording()
        }
    }
}

private final class RecorderButton: NSButton {
    weak var coordinator: KeyChordRecorder.Coordinator?
    var recording: ShortcutRecording?

    override var acceptsFirstResponder: Bool { true }

    override func flagsChanged(with event: NSEvent) {
        guard recording != nil else { return super.flagsChanged(with: event) }
        recording?.flagsChanged(event.modifierFlags)
        coordinator?.updateTitle(self)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording != nil, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        coordinator?.record(event, sender: self)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording != nil else {
            super.keyDown(with: event)
            return
        }
        coordinator?.record(event, sender: self)
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        if recording != nil {
            recording = nil
            coordinator?.updateTitle(self)
        }
        return true
    }

    func finishRecording() {
        window?.makeFirstResponder(nil)
    }
}
