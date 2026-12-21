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
