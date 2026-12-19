import AppKit
import Carbon.HIToolbox
import Luminare
import SFSafeSymbols
import SwiftUI
import TranslateKit

struct ShortcutActionEditorView: View {
    @Binding var action: DialAction
    let onCancel: () -> Void
    let onSave: (DialAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            LuminareForm {
                ShortcutConfigurationView(action: $action, includesIdentity: true)
            }

            Divider()

            HStack {
                Button("Cancel", role: .cancel, action: onCancel)
                    .buttonStyle(.luminare)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("shortcut-editor-cancel")

                Spacer()

                Button("Add Shortcut", action: save)
                    .buttonStyle(.luminare(overrideUseMainStyle: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(action.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("shortcut-editor-save")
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
    var includesIdentity = false
    @FocusState private var focusedField: Field?

    private static let symbols: [SFSymbol] = [
        .keyboard, .command, .boltFill, .wandAndSparkles, .starFill, .heartFill,
        .playpauseFill, .arrowLeftArrowRight, .arrowUpArrowDown, .rectangleOnRectangle,
        .documentOnDocument, .trash, .magnifyingglass, .cameraFill, .microphoneFill, .speakerWave2Fill,
        .paintbrushFill, .pencil, .scissors, .link, .globe, .appleTerminalFill, .gearshapeFill, .appFill
    ]

    var body: some View {
        Group {
            if includesIdentity {
                LuminareSection("Shortcut") {
                    LuminareCompose {
                        TextField("Name", text: $action.name)
                            .textFieldStyle(.roundedBorder)
                            .focused($focusedField, equals: .name)
                            .accessibilityIdentifier("shortcut-editor-name")
                            .frame(width: 190)
                    } label: {
                        Text("Name")
                    }
                    .luminareRoundingBehavior(top: true)

                    LuminareCompose {
                        Picker("", selection: $action.shortcutSymbol) {
                            ForEach(Self.symbols, id: \.self) { symbol in
                                Image(systemSymbol: symbol).tag(symbol)
                            }
                        }
                        .labelsHidden()
                        .accessibilityLabel("Icon")
                        .frame(width: 190)
                    } label: {
                        Text("Icon")
                    }
                    .luminareRoundingBehavior(bottom: true)
                }
            }

            LuminareSection("Dial Shortcuts") {
                shortcutRow("Rotate clockwise", chord: chord(\.clockwise), top: true)
                shortcutRow("Rotate counterclockwise", chord: chord(\.counterclockwise))
                shortcutRow("Click", chord: chord(\.press))
                shortcutRow("Double click", chord: chord(\.doublePress))
                shortcutRow("Press and rotate clockwise", chord: chord(\.pressClockwise))
                shortcutRow("Press and rotate counterclockwise", chord: chord(\.pressCounterclockwise), bottom: true)
            }
        }
        .task {
            guard includesIdentity else { return }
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
        button.title = button.isRecording ? #tk("Type shortcut…") : chord.map(SystemKeyController.displayName) ?? #tk("Record Shortcut")
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: KeyChordRecorder

        init(_ parent: KeyChordRecorder) { self.parent = parent }

        @objc func beginRecording(_ sender: RecorderButton) {
            sender.isRecording = true
            sender.title = #tk("Type shortcut…")
            sender.window?.makeFirstResponder(sender)
        }

        func record(_ event: NSEvent, sender: RecorderButton) {
            guard !event.isARepeat else { return }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == UInt16(kVK_Escape), flags.isEmpty {
                sender.finishRecording()
                return
            }
            guard let chord = SystemKeyController.recordedChord(keyCode: event.keyCode, modifierFlags: flags) else { return }
            parent.chord = chord
            sender.finishRecording()
        }

        func stopped(_ sender: RecorderButton) {
            sender.title = parent.chord.map(SystemKeyController.displayName) ?? #tk("Record Shortcut")
        }
    }
}

private final class RecorderButton: NSButton {
    weak var coordinator: KeyChordRecorder.Coordinator?
    var isRecording = false

    override var acceptsFirstResponder: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        coordinator?.record(event, sender: self)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        coordinator?.record(event, sender: self)
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        if isRecording {
            isRecording = false
            coordinator?.stopped(self)
        }
        return true
    }

    func finishRecording() {
        window?.makeFirstResponder(nil)
    }
}
