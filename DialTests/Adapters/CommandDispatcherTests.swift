@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

@MainActor
struct CommandDispatcherTests {
    @Test func adapterCommandsExecuteInFIFOOrderWithoutMerging() async {
        let context = await makeContext()

        context.dispatcher.execute(context.actions[0], bundleIdentifier: context.application.bundleIdentifier)
        context.dispatcher.execute(context.actions[1], bundleIdentifier: context.application.bundleIdentifier)

        await context.transport.waitForFirstCommand()
        #expect(context.transport.commandActionIDs == ["first"])

        context.transport.releaseFirstCommand()
        await context.dispatcher.drain()

        #expect(context.transport.commandActionIDs == ["first", "second"])
    }

    @Test func disconnectedCommandRevalidatesMetadataBeforeDispatch() async {
        let context = await makeContext()
        context.client.invalidate()
        context.transport.releaseFirstCommand()
        context.dispatcher.execute(context.actions[1], bundleIdentifier: context.application.bundleIdentifier)
        await context.dispatcher.drain()
        #expect(context.transport.commandActionIDs == ["second"])
    }

    @Test func cancellationDropsCommandsThatHaveNotStarted() async {
        let context = await makeContext()

        context.dispatcher.execute(context.actions[0], bundleIdentifier: context.application.bundleIdentifier)
        context.dispatcher.execute(context.actions[1], bundleIdentifier: context.application.bundleIdentifier)
        await context.transport.waitForFirstCommand()

        context.dispatcher.cancel()
        context.transport.releaseFirstCommand()
        await context.dispatcher.drain()

        #expect(context.transport.commandActionIDs == ["first"])
    }

    @Test func changingFocusDuringACommandDropsTheNextAdapterCommand() async {
        let transport = CommandTransport()
        let client = AdapterClient(id: "test.extension", transport: transport)
        await client.connect()
        let actions = ActionProviderCatalog.providers(adapters: [client])[1].actions
        let state = ApplicationState(.init(bundleIdentifier: "editor", processIdentifier: 42))
        let dispatcher = CommandDispatcher(adapterProvider: { _ in client }, applicationProvider: { state.application })
        for action in actions { dispatcher.execute(action, bundleIdentifier: "editor") }
        await transport.waitForFirstCommand()
        state.application = .init(bundleIdentifier: "editor", processIdentifier: 84)
        transport.releaseFirstCommand()
        await dispatcher.drain()
        #expect(transport.commandActionIDs == ["first"])
    }

    @Test func keyboardCommandUsesOnlyItsPressShortcutAndTargetsTheCapturedProcess() async {
        let application = ActionTarget(
            bundleIdentifier: "com.example.Editor",
            processIdentifier: 42
        )
        let recorder = KeyboardRecorder()
        let dispatcher = CommandDispatcher(
            adapterProvider: { _ in nil },
            applicationProvider: { application },
            keyboardExecutor: { chord, processIdentifier in
                recorder.commands.append((chord, processIdentifier))
                return true
            }
        )
        let press = KeyChord(keyCode: 36, modifiers: .command)
        var action = DialAction.customShortcut(configuration: .init(
            clockwise: .init(keyCode: 1),
            counterclockwise: .init(keyCode: 2),
            press: press,
            doublePress: .init(keyCode: 3),
            pressClockwise: .init(keyCode: 4),
            pressCounterclockwise: .init(keyCode: 5)
        ))
        action.commandDismissal = .dismiss

        dispatcher.execute(action, bundleIdentifier: application.bundleIdentifier)
        await dispatcher.drain()

        #expect(recorder.commands.count == 1)
        #expect(recorder.commands.first?.0 == press)
        #expect(recorder.commands.first?.1 == 42)
    }

    @Test func keyboardCommandIsNotDeliveredAfterTheFrontmostPIDChanges() async {
        let state = ApplicationState(.init(
            bundleIdentifier: "com.example.Editor",
            processIdentifier: 42
        ))
        let recorder = KeyboardRecorder()
        let dispatcher = CommandDispatcher(
            adapterProvider: { _ in nil },
            applicationProvider: { state.application },
            keyboardExecutor: { chord, processIdentifier in
                recorder.commands.append((chord, processIdentifier))
                return true
            }
        )
        var action = DialAction.customShortcut(configuration: .init(
            clockwise: nil,
            counterclockwise: nil,
            press: .init(keyCode: 36),
            doublePress: nil,
            pressClockwise: nil,
            pressCounterclockwise: nil
        ))
        action.commandDismissal = .dismiss

        dispatcher.execute(action, bundleIdentifier: state.application.bundleIdentifier)
        state.application = .init(
            bundleIdentifier: "com.example.Editor",
            processIdentifier: 84
        )
        await dispatcher.drain()

        #expect(recorder.commands.isEmpty)
    }

    private final class ApplicationState {
        var application: ActionTarget

        init(_ application: ActionTarget) {
            self.application = application
        }
    }

    private final class KeyboardRecorder {
        var commands: [(KeyChord, pid_t)] = []
    }

    private struct Context {
        let dispatcher: CommandDispatcher
        let transport: CommandTransport
        let client: AdapterClient
        let application: ActionTarget
        let actions: [DialAction]
    }

    private func makeContext() async -> Context {
        let transport = CommandTransport()
        let client = AdapterClient(id: "test.extension", transport: transport)
        await client.connect()
        let actions = ActionProviderCatalog.providers(adapters: [client])[1].actions
        let application = ActionTarget(
            bundleIdentifier: "com.example.Editor",
            processIdentifier: 42
        )
        let dispatcher = CommandDispatcher(
            adapterProvider: { identifier in identifier == client.id ? client : nil },
            applicationProvider: { application }
        )
        return Context(
            dispatcher: dispatcher,
            transport: transport,
            client: client,
            application: application,
            actions: actions
        )
    }
}

@MainActor
private final class CommandTransport: AdapterTransport {
    private(set) var commandActionIDs: [String] = []
    private var firstCommandContinuation: CheckedContinuation<Void, Never>?
    private var pauseFirstCommand = true
    private var firstCommandWaiters: [CheckedContinuation<Void, Never>] = []

    func connect() async throws {}

    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse {
        switch request {
        case .metadata:
            return .metadata(.init(
                identifier: "test.adapter",
                name: "Test Adapter",
                version: "1.0",
                actions: [
                    .command(id: "first", name: "First", symbol: .filmStack),
                    .command(id: "second", name: "Second", symbol: .filmStack)
                ]
            ))
        case let .executeCommand(session):
            commandActionIDs.append(session.actionID)
            if commandActionIDs.count == 1, pauseFirstCommand {
                let waiters = firstCommandWaiters
                firstCommandWaiters = []
                waiters.forEach { $0.resume() }
                await withCheckedContinuation { firstCommandContinuation = $0 }
            }
            return .acknowledged
        case .beginSession, .endSession:
            return .acknowledged
        case .handle:
            return .handled(.init())
        case .ping:
            return .pong
        }
    }

    func invalidate() {}

    func waitForFirstCommand() async {
        guard commandActionIDs.isEmpty else { return }
        await withCheckedContinuation { firstCommandWaiters.append($0) }
    }

    func releaseFirstCommand() {
        pauseFirstCommand = false
        firstCommandContinuation?.resume()
        firstCommandContinuation = nil
    }
}
