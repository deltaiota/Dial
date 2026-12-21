import AppKit
import Carbon.HIToolbox
@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

struct CustomShortcutTests {
    @Test func customShortcutRoundTripsAllOptionalChordsAndIdentity() throws {
        let configuration = DialAction.KeyboardConfiguration(
            clockwise: .init(keyCode: UInt16(kVK_ANSI_RightBracket), modifiers: [.command, .shift]),
            counterclockwise: nil,
            press: .init(keyCode: UInt16(kVK_Space), modifiers: []),
            doublePress: nil,
            pressClockwise: .init(keyCode: UInt16(kVK_UpArrow), modifiers: [.option]),
            pressCounterclockwise: nil
        )
        let original = try DialAction.customShortcut(
            id: #require(UUID(uuidString: "9A728227-B085-45D6-A675-076B5E4E13F1")),
            name: "Timeline",
            symbol: .scissors,
            configuration: configuration
        )

        let decoded = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(original))

        #expect(decoded == original)
        #expect(decoded.isCustomShortcut)
        #expect(decoded.name == "Timeline")
        #expect(decoded.symbol == .scissors)
        #expect(decoded.inputDescriptions.map(\.input) == [
            .rotateClockwise,
            .rotateCounterclockwise,
            .click,
            .doubleClick,
            .pressRotateClockwise,
            .pressRotateCounterclockwise
        ])
    }

    @Test func actionProfilePersistenceKeepsCustomShortcutConfiguration() throws {
        let shortcut = DialAction.customShortcut(
            name: "Editing",
            configuration: .init(
                clockwise: nil,
                counterclockwise: nil,
                press: .init(keyCode: UInt16(kVK_ANSI_E), modifiers: [.command]),
                doublePress: nil,
                pressClockwise: nil,
                pressCounterclockwise: nil
            )
        )
        let profile = ActionProfile(
            actions: [shortcut],
            activeIDs: [shortcut.id],
            mediaDestination: .quickTime
        )

        let decoded = try JSONDecoder().decode(ActionProfile.self, from: JSONEncoder().encode(profile))

        #expect(decoded == profile)
        #expect(decoded.activeIDs == [shortcut.id])
        #expect(decoded.actions.first?.keyboardConfiguration?.press?.modifiers == [.command])
    }

    @Test func profileInsertionRejectsDuplicateAndRemovalCleansEnabledIDs() {
        let shortcut = DialAction.customShortcut(name: "One")
        var profile = ActionProfile(actions: [], activeIDs: [], mediaDestination: .automatic)

        let inserted = profile.insert(shortcut)
        let duplicate = profile.insert(shortcut)
        #expect(inserted)
        #expect(!duplicate)
        #expect(profile.actions == [shortcut])
        #expect(profile.activeIDs == [shortcut.id])

        profile.remove(ids: [shortcut.id])
        #expect(profile.actions.isEmpty)
        #expect(profile.activeIDs.isEmpty)
    }

    @MainActor
    @Test func recorderIgnoresModifierKeysAndUnrelatedEventFlags() {
        #expect(SystemKeyController.recordedChord(
            keyCode: UInt16(kVK_Command),
            modifierFlags: [.command]
        ) == nil)

        let chord = SystemKeyController.recordedChord(
            keyCode: UInt16(kVK_ANSI_K),
            modifierFlags: [.command, .shift, .capsLock, .numericPad]
        )
        #expect(chord == KeyChord(keyCode: UInt16(kVK_ANSI_K), modifiers: [.command, .shift]))
        #expect(chord.map(SystemKeyController.displayName) == "⇧⌘K")
    }

    @MainActor
    @Test func modifierTapsComposeOneShortcutWithoutHoldingSystemKeys() {
        var recording = ShortcutRecording()
        for flag: NSEvent.ModifierFlags in [.command, .shift, .option] {
            recording.flagsChanged(flag)
            recording.flagsChanged([])
        }
        let key = UInt16(kVK_ANSI_K)
        #expect(recording.chord(keyCode: key, flags: []) == KeyChord(keyCode: key, modifiers: [.command, .shift, .option]))
        recording.flagsChanged(.shift)
        recording.flagsChanged([])
        #expect(recording.chord(keyCode: key, flags: [.control])?.modifiers == [.command, .option, .control])
        #expect(ShortcutRecording().chord(keyCode: key, flags: [])?.modifiers == [])
    }

    @MainActor
    @Test func releasingOverlappingModifiersDoesNotToggleHeldKeys() {
        var recording = ShortcutRecording()
        recording.flagsChanged([.command, .capsLock])
        recording.flagsChanged([.command, .control, .capsLock])
        recording.flagsChanged(.control)
        recording.flagsChanged([])
        #expect(recording.chord(keyCode: UInt16(kVK_Space), flags: [])?.modifiers == [.command, .control])
        #expect(recording.chord(keyCode: UInt16(kVK_Option), flags: .option) == nil)
    }

    @MainActor
    @Test func zeroRotationDoesNotDispatchEitherDirectionalShortcut() {
        let configuration = DialAction.KeyboardConfiguration(
            clockwise: .init(keyCode: UInt16(kVK_RightArrow)),
            counterclockwise: .init(keyCode: UInt16(kVK_LeftArrow)),
            press: nil,
            doublePress: nil,
            pressClockwise: nil,
            pressCounterclockwise: nil
        )

        #expect(!SystemKeyController.performKeyboard(.rotation(delta: 0, velocity: 0), configuration: configuration))
        #expect(!SystemKeyController.performKeyboard(.pressRotation(delta: 0, velocity: 0), configuration: configuration))
    }
}
