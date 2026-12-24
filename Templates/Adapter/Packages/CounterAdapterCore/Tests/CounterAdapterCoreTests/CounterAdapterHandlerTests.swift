@testable import CounterAdapterCore
import DialAdapterKit
import Testing

struct CounterAdapterHandlerTests {
    @Test func rotationUsesConfiguredIncrementAndReturnsReadout() async throws {
        let handler = CounterAdapterHandler()
        #expect(await handler.handle(session(increment: 4)) == .acknowledged)

        let response = await handler.handle(turn(3))
        let output = try #require(response.output)
        #expect(output.displayValue == "12")
        #expect(output.displaySubtitle == CounterAdapterHandler.metadata.name)
        #expect(output.haptic == .detent)
    }

    @Test func clickResetsTheCurrentSession() async throws {
        let handler = CounterAdapterHandler()
        _ = await handler.handle(session(increment: 5))
        _ = await handler.handle(turn(-2))

        let response = await handler.handle(.handle(.click(timestamp: 2)))
        let output = try #require(response.output)
        #expect(output.displayValue == "0")
        #expect(output.haptic == .confirmation)
    }

    @Test func commandsAreRejectedWithoutReplacingTheActiveToolSession() async throws {
        let handler = CounterAdapterHandler()
        _ = await handler.handle(session(increment: 3))
        _ = await handler.handle(turn(2))

        let command = DialAdapterRequest.executeCommand(.init(
            targetBundleIdentifier: "com.example.AnyApp",
            targetProcessIdentifier: 42,
            targetApplicationVersion: nil,
            actionID: "counter.command",
            configuration: [:]
        ))
        #expect(await handler.handle(command).failureCode == "unknown-command")

        let output = try #require(await handler.handle(turn(1)).output)
        #expect(output.displayValue == "9")
    }

    @Test func sessionsDoNotLeakStateAndEndedSessionsRejectInput() async throws {
        let handler = CounterAdapterHandler()
        _ = await handler.handle(session(increment: 3))
        _ = await handler.handle(turn(2))
        #expect(await handler.handle(.endSession) == .acknowledged)
        #expect(await handler.handle(turn(1)).failureCode == "no-session")

        #expect(await handler.handle(session(increment: 2)) == .acknowledged)
        let freshOutput = try #require(await handler.handle(turn(1)).output)
        #expect(freshOutput.displayValue == "2")

        #expect(await handler.handle(.handle(.cancelled(timestamp: 3))) == .acknowledged)
        #expect(await handler.handle(turn(1)).failureCode == "no-session")
    }

    private func session(increment: Double) -> DialAdapterRequest {
        .beginSession(.init(
            targetBundleIdentifier: "com.example.AnyApp",
            targetProcessIdentifier: 42,
            targetApplicationVersion: nil,
            actionID: CounterAdapterHandler.actionID,
            configuration: [CounterAdapterHandler.incrementConfigurationID: .number(increment)]
        ))
    }

    private func turn(_ delta: Int) -> DialAdapterRequest {
        .handle(.rotation(delta: delta, velocity: 0, isPressed: false, timestamp: 1))
    }
}

private extension DialAdapterResponse {
    var output: DialAdapterOutput? {
        guard case let .handled(output) = self else { return nil }
        return output
    }

    var failureCode: String? {
        guard case let .failure(failure) = self else { return nil }
        return failure.code
    }
}
