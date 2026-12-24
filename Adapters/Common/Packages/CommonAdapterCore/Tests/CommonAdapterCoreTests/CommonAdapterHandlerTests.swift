import Carbon.HIToolbox
@testable import CommonAdapterCore
import DialAdapterKit
import Foundation
import Testing

struct CommonAdapterHandlerTests {
    private func session(_ action: String, increment: Double = 1) -> DialAdapterRequest {
        .beginSession(.init(
            targetBundleIdentifier: "com.apple.TextEdit",
            targetProcessIdentifier: 42,
            targetApplicationVersion: nil,
            actionID: action,
            configuration: ["increment": .number(increment)]
        ))
    }

    private func turn(_ delta: Int) -> DialAdapterRequest {
        .handle(.rotation(delta: delta, velocity: 0, isPressed: false, timestamp: 1))
    }

    private func command(_ action: String) -> DialAdapterRequest {
        .executeCommand(.init(
            targetBundleIdentifier: "com.apple.TextEdit",
            targetProcessIdentifier: 42,
            targetApplicationVersion: nil,
            actionID: action
        ))
    }

    @Test func counterSurvivesActionChangesButNotASecondConnection() async {
        let handler = CommonAdapterHandler()
        _ = await handler.handle(session("counter.value", increment: 4))
        #expect(await handler.handle(turn(3)).output?.displayValue == "12")
        guard case .failure = await handler.handle(turn(.max)) else {
            Issue.record("Overflow changed the count")
            return
        }
        _ = await handler.handle(.endSession)
        _ = await handler.handle(session("view.zoom"))
        _ = await handler.handle(.endSession)
        _ = await handler.handle(session("counter.value", increment: 2))
        #expect(await handler.handle(turn(-1)).output?.displayValue == "10")
        let another = CommonAdapterHandler()
        _ = await another.handle(session("counter.value"))
        #expect(await another.handle(turn(1)).output?.displayValue == "1")
        #expect(await handler.handle(.handle(.click(timestamp: 3))).output?.displayValue == "0")
    }

    @Test func commandsUseIndependentKeyChordsAndDeclareDismissal() async throws {
        let handler = CommonAdapterHandler()
        let codec = DialAdapterCodec()
        let expectations: [(id: String, keyCode: Int, modifiers: UInt64, dismissal: DialAdapterCommandDismissal)] = [
            ("edit.undo", kVK_ANSI_Z, 1, .keepOpen),
            ("edit.redo", kVK_ANSI_Z, 9, .keepOpen),
            ("file.save", kVK_ANSI_S, 1, .dismiss),
            ("view.zoom-in", kVK_ANSI_Equal, 1, .keepOpen),
            ("view.zoom-out", kVK_ANSI_Minus, 1, .keepOpen),
            ("system.screenshot", kVK_ANSI_5, 9, .dismiss)
        ]

        for expected in expectations {
            let action = try #require(CommonAdapterHandler.metadata.actions.first { $0.id == expected.id })
            #expect(action.commandDismissal == expected.dismissal)
            #expect(action.inputDescriptions.isEmpty)

            let request = command(expected.id)
            let transported = try codec.decodeRequest(codec.encode(request))
            let output = try #require(await handler.handle(transported).output)
            #expect(output.hostAction == .keyChord(
                keyCode: UInt16(expected.keyCode),
                modifiers: expected.modifiers
            ))
            #expect(output.haptic == .confirmation)
            #expect(output.feedback == .symbol)
            #expect(output.symbolOverride?.name == action.name)
            #expect(output.symbolOverride?.symbol == action.symbol)
        }
    }

    @Test func commandExecutionDoesNotChangeTheActiveToolSession() async {
        let handler = CommonAdapterHandler()
        _ = await handler.handle(session("counter.value", increment: 2))
        #expect(await handler.handle(turn(1)).output?.displayValue == "2")

        _ = await handler.handle(command("file.save"))
        #expect(await handler.handle(turn(1)).output?.displayValue == "4")

        guard case .failure = await handler.handle(command("view.zoom")) else {
            Issue.record("A tool was accepted as a command")
            return
        }
        #expect(await handler.handle(turn(-1)).output?.displayValue == "2")
    }

    @Test func rejectedOrCancelledSessionCannotIssueShortcuts() async {
        let handler = CommonAdapterHandler()
        for request in [session("unknown"), .handle(.cancelled(timestamp: 1)), .endSession] {
            _ = await handler.handle(session("edit.history"))
            _ = await handler.handle(request)
            guard case .failure = await handler.handle(turn(-1)) else {
                Issue.record("Undo was still active")
                return
            }
        }
    }

    @Test func historyDirectionMatchesShortcutAndFeedbackAfterTransport() async throws {
        let handler = CommonAdapterHandler()
        _ = await handler.handle(session("edit.history"))
        let codec = DialAdapterCodec()
        for delta in [-1, 1, -1] {
            let response = await handler.handle(turn(delta))
            let output = try #require(codec.decodeResponse(codec.encode(response)).output)
            let expected: DialAdapterChoice = delta > 0
                ? .init(name: String(localized: "Redo", bundle: .module), symbol: .arrowUturnForward)
                : .init(name: String(localized: "Undo", bundle: .module), symbol: .arrowUturnBackward)
            #expect(output.symbolOverride == expected)
            #expect(output.feedback == .symbol)
            #expect(output.hostAction == .keyChord(keyCode: UInt16(kVK_ANSI_Z), modifiers: delta > 0 ? 9 : 1))
        }
    }

    @Test func legacyToolsRemainToolActions() {
        let ids = ["counter.value", "view.zoom", "edit.history", "navigation.tabs", "navigation.pages"]
        for id in ids {
            let action = CommonAdapterHandler.metadata.actions.first { $0.id == id }
            #expect(action?.commandDismissal == nil)
            #expect(action?.inputDescriptions.isEmpty == false)
        }
    }

    @Test func shortcutsFollowDirectionAndIgnoreRelease() async {
        let handler = CommonAdapterHandler()
        func chord(_ key: Int, _ flags: UInt64) -> DialAdapterHostAction {
            .keyChord(keyCode: UInt16(key), modifiers: flags)
        }
        let pairs = [
            "view.zoom": (chord(kVK_ANSI_Equal, 1), chord(kVK_ANSI_Minus, 1)),
            "edit.history": (chord(kVK_ANSI_Z, 9), chord(kVK_ANSI_Z, 1)),
            "navigation.tabs": (chord(kVK_Tab, 2), chord(kVK_Tab, 10)),
            "navigation.pages": (chord(kVK_PageDown, 0), chord(kVK_PageUp, 0))
        ]
        for (id, (next, previous)) in pairs {
            _ = await handler.handle(session(id))
            #expect(await handler.handle(turn(1)).output?.hostAction == next)
            #expect(await handler.handle(turn(-1)).output?.hostAction == previous)
            #expect(await handler.handle(turn(0)) == .acknowledged)
            #expect(await handler.handle(.handle(.interactionEnded(timestamp: 2))) == .acknowledged)
            let click = await handler.handle(.handle(.click(timestamp: 3)))
            if id == "view.zoom" {
                #expect(click.output?.hostAction == .keyChord(keyCode: UInt16(kVK_ANSI_0), modifiers: 1))
            } else {
                #expect(click == .acknowledged)
            }
        }
    }
}

private extension DialAdapterResponse {
    var output: DialAdapterOutput? {
        guard case let .handled(output) = self else { return nil }
        return output
    }
}
