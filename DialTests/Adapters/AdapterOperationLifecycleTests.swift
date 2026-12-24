import Carbon.HIToolbox
import CoreGraphics
@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

@MainActor
struct AdapterOperationLifecycleTests {
    @Test func batchedUndoAndRedoUseOneMatchedKeyPairPerStepInOrder() throws {
        var keys = [CGEvent]()
        let now: UInt64 = 1_000_000_000
        let key = UInt16(kVK_ANSI_Z)
        for delta in [-2, 1, -1, 2] {
            let flags: DialKeyModifiers = delta > 0 ? [.command, .shift] : .command
            let action = DialAdapterHostAction.keyChord(keyCode: key, modifiers: flags.rawValue)
            let turn = DialAdapterEvent.rotation(delta: delta, velocity: 0, isPressed: false, timestamp: now)
            let shortcut = try #require(EditHistoryShortcut(action, event: turn, mode: .stepped))
            try #require(shortcut.dispatch(now: { now }, isCurrent: { true }, post: { keys.append($0) }))
        }
        let undo: CGEventFlags = .maskCommand
        let redo: CGEventFlags = [.maskCommand, .maskShift]
        let sequence = [undo, undo, redo, undo, redo, redo]
        #expect(keys.map(\.flags) == sequence.flatMap { [$0, $0] })
        #expect(keys.map(\.type) == sequence.flatMap { _ in [CGEventType.keyDown, .keyUp] })
        #expect(keys.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == kVK_ANSI_Z })
    }

    @Test func staleHistoryDoesNotReplayOrCrossIntoAnotherApp() throws {
        let event = DialAdapterEvent.rotation(delta: -3, velocity: 0, isPressed: false, timestamp: 1)
        let command = DialAdapterHostAction.keyChord(keyCode: UInt16(kVK_ANSI_Z), modifiers: DialKeyModifiers.command.rawValue)
        let shortcut = try #require(EditHistoryShortcut(command, event: event, mode: .stepped))
        var keys = [CGEventType]()
        #expect(!shortcut.dispatch(now: { 300_000_000 }, isCurrent: { true }, post: { keys.append($0.type) }))
        #expect(keys.isEmpty)
        #expect(!shortcut.dispatch(now: { 2 }, isCurrent: { keys.isEmpty }, post: { keys.append($0.type) }))
        #expect(keys == [.keyDown, .keyUp])
    }

    @Test func continuousHistoryAndUnrelatedCommandsDoNotExpandIntoMultipleEdits() throws {
        let event = DialAdapterEvent.rotation(delta: -90, velocity: 0, isPressed: false, timestamp: 1)
        let command = DialAdapterHostAction.keyChord(keyCode: UInt16(kVK_ANSI_Z), modifiers: DialKeyModifiers.command.rawValue)
        let shortcut = try #require(EditHistoryShortcut(command, event: event, mode: .continuous))
        var keys = [CGEventType]()
        try #require(shortcut.dispatch(now: { 2 }, isCurrent: { true }, post: { keys.append($0.type) }))
        #expect(keys == [.keyDown, .keyUp])
        let controlZ = DialAdapterHostAction.keyChord(keyCode: UInt16(kVK_ANSI_Z), modifiers: DialKeyModifiers.control.rawValue)
        #expect(EditHistoryShortcut(controlZ, event: event, mode: .stepped) == nil)
        let other = DialAdapterHostAction.keyChord(keyCode: UInt16(kVK_ANSI_Y), modifiers: DialKeyModifiers.command.rawValue)
        #expect(EditHistoryShortcut(other, event: event, mode: .stepped) == nil)
    }

    @Test(arguments: [false, true]) func targetedChordHoldsAndReleasesOnlyItsOwnModifiers(redo: Bool) throws {
        var events: [CGEvent] = []
        let modifiers: DialKeyModifiers = redo ? [.command, .shift] : .command
        let expected: CGEventFlags = redo ? [.maskCommand, .maskShift] : .maskCommand
        try #require(SystemKeyController.sendChord(CGKeyCode(kVK_Tab), modifiers: modifiers) { events.append($0) })
        let strokes = events.filter { $0.type == .keyDown || $0.type == .keyUp }
        #expect(strokes.map(\.type) == [.keyDown, .keyUp])
        #expect(strokes.allSatisfy { $0.flags == expected && $0.getIntegerValueField(.keyboardEventKeycode) == kVK_Tab })
        let flags = events.filter { $0.type == .flagsChanged }.map(\.flags)
        #expect(flags == (redo ? [.maskCommand, expected, .maskCommand, []] : [.maskCommand, []]))
        #expect(events.last?.flags == [])
    }

    @Test func staleInstallationDoesNotMaskItsLiveReplacement() async throws {
        var attempted = [String]()
        let live = try await XPCAdapterTransport.launch(["trashed", "installed", "older"]) { identity in
            attempted.append(identity)
            if identity == "trashed" { throw AdapterHostError.unavailable }
            return identity
        }
        #expect(live == "installed")
        #expect(attempted == ["trashed", "installed"])
    }

    @Test func invalidationStopsLaunchBeforeAnotherInstallation() async {
        var attempted = [Int]()
        await #expect(throws: CancellationError.self) {
            try await XPCAdapterTransport.launch([1, 2]) { identity in
                attempted.append(identity)
                throw CancellationError()
            }
        }
        #expect(attempted == [1])
    }

    @Test func coalescingStopsAtTurnBoundariesWithoutEndingTheSession() async {
        let transport = LifecycleTransport()
        let client = AdapterClient(id: "test.adapter", transport: transport)
        await client.connect()
        let executor = AdapterActionExecutor(applicationProvider: { Self.editor }) { _ in client }
        func send(_ event: DialGesture) {
            executor.perform(event, configuration: Self.timeline, hapticsEnabled: false)
        }
        send(.rotation(delta: 2, velocity: 0))
        send(.rotation(delta: 3, velocity: 0))
        executor.finishTurn()
        send(.rotation(delta: 1, velocity: 0))
        send(.interactionEnded)
        executor.finishTurn()
        await executor.drain()
        let events = transport.requests.compactMap { request -> Int? in
            switch request {
            case let .handle(.rotation(delta, _, _, _)): delta
            case .handle(.interactionEnded): 0
            default: nil
            }
        }
        #expect(events == [5, 0, 1, 0])
        #expect(!transport.requests.contains(.endSession))
        executor.endSession()
        await executor.drain()
    }

    private static let editor = ActionTarget(bundleIdentifier: "com.example.Editor", processIdentifier: 42)
    private static let timeline = DialAction.AdapterConfiguration(
        extensionBundleIdentifier: "test.adapter", adapterIdentifier: "test.adapter", actionID: "timeline", rotationMode: .coalesced
    )

    @MainActor private final class Focus {
        var app: ActionTarget? = AdapterOperationLifecycleTests.editor
    }

    @Test func queuedRotationNeverMergesAcrossProcessesWithTheSameBundleID() async {
        let focus = Focus()
        let transport = LifecycleTransport()
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let executor = AdapterActionExecutor(applicationProvider: { focus.app }) { _ in client }
        executor.perform(.rotation(delta: 5, velocity: 0), configuration: Self.timeline, hapticsEnabled: false)
        focus.app = ActionTarget(bundleIdentifier: Self.editor.bundleIdentifier, processIdentifier: 84)
        executor.perform(.rotation(delta: 2, velocity: 0), configuration: Self.timeline, hapticsEnabled: false)
        await executor.drain()
        #expect(transport.turns == [2])
        #expect(transport.targets == [84])
    }

    @Test func losingFocusDuringNegotiationDoesNotOpenASession() async {
        let focus = Focus()
        let transport = LifecycleTransport(pauseFirstMetadata: true)
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let executor = AdapterActionExecutor(applicationProvider: { focus.app }) { _ in client }
        executor.perform(.rotation(delta: 5, velocity: 0), configuration: Self.timeline, hapticsEnabled: false)
        await transport.waitForFirstMetadataRequest()
        focus.app = nil
        transport.releaseFirstMetadata()
        await executor.drain()
        #expect(transport.targets.isEmpty)
        #expect(transport.turns.isEmpty)
    }

    @Test func freshTurnReconnectsButNeverReplaysAnUncertainEdit() async {
        let transport = LifecycleTransport(failNextHandle: true)
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let executor = AdapterActionExecutor(applicationProvider: { Self.editor }) { _ in client }
        executor.perform(.rotation(delta: 5, velocity: 0), configuration: Self.timeline, hapticsEnabled: false)
        executor.perform(.rotation(delta: -4, velocity: 0), configuration: Self.timeline, hapticsEnabled: false)
        await executor.drain()
        executor.finishTurn()
        await executor.drain()
        executor.perform(.rotation(delta: 1, velocity: 0), configuration: Self.timeline, hapticsEnabled: false)
        await executor.drain()
        #expect(transport.turns == [5, 1])
        #expect(transport.targets == [42, 42])
        #expect(client.state == .ready)
    }

    @Test func nextBeginReconnectsAfterHandleFailureWithoutReplayingEvent() async throws {
        let transport = LifecycleTransport(failNextHandle: true)
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let session = makeSession()
        let event = DialAdapterEvent.click(timestamp: 1)

        await client.connect()
        try await client.begin(session)
        await #expect(throws: LifecycleTransport.Failure.disconnected) {
            try await client.handle(event)
        }
        guard case .failed = client.state else {
            Issue.record("Expected the failed transport to leave the client disconnected")
            return
        }

        await client.end()
        try await client.begin(session)

        #expect(transport.connectCount == 2)
        #expect(transport.invalidationCount == 1)
        #expect(transport.requests == [
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .beginSession(session),
            .handle(event),
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .beginSession(session)
        ])
    }

    @Test func concurrentConnectCallersShareOneMetadataNegotiation() async {
        let transport = LifecycleTransport(pauseFirstMetadata: true)
        let client = AdapterClient(id: "test.adapter", transport: transport)

        let first = Task { await client.connect() }
        await transport.waitForFirstMetadataRequest()
        let second = Task { await client.connect() }
        await Task.yield()
        transport.releaseFirstMetadata()
        await first.value
        await second.value

        #expect(client.state == .ready)
        #expect(transport.connectCount == 1)
        #expect(transport.requests == [
            .metadata(protocolVersion: DialAdapterKit.protocolVersion)
        ])
    }

    @Test func invalidationPreventsAnInFlightConnectionFromRestoringStaleState() async throws {
        let transport = LifecycleTransport(pauseFirstMetadata: true)
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let session = makeSession()

        let staleConnection = Task { await client.connect() }
        await transport.waitForFirstMetadataRequest()
        client.invalidate()
        transport.releaseFirstMetadata()
        await staleConnection.value

        #expect(client.state == .idle)
        #expect(client.metadata == nil)

        try await client.begin(session)
        #expect(client.state == .ready)
        #expect(transport.connectCount == 2)
        #expect(transport.requests == [
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .beginSession(session)
        ])
    }

    private func makeSession() -> DialAdapterSession {
        .init(
            targetBundleIdentifier: "com.example.Editor",
            targetProcessIdentifier: 42,
            targetApplicationVersion: "1.0",
            actionID: "timeline"
        )
    }
}

@MainActor
private final class LifecycleTransport: AdapterTransport {
    enum Failure: Error, Equatable {
        case disconnected
    }

    var requests: [DialAdapterRequest] = []
    var turns: [Int] {
        requests.compactMap {
            guard case let .handle(.rotation(delta, _, _, _)) = $0 else { return nil }
            return delta
        }
    }

    var targets: [Int32] {
        requests.compactMap {
            guard case let .beginSession(session) = $0 else { return nil }
            return session.targetProcessIdentifier
        }
    }

    private(set) var connectCount = 0
    private(set) var invalidationCount = 0

    private var failNextHandle: Bool
    private let pauseFirstMetadata: Bool
    private var metadataRequestCount = 0
    private var metadataContinuation: CheckedContinuation<Void, Never>?
    private var metadataRequestWaiters: [CheckedContinuation<Void, Never>] = []

    init(failNextHandle: Bool = false, pauseFirstMetadata: Bool = false) {
        self.failNextHandle = failNextHandle
        self.pauseFirstMetadata = pauseFirstMetadata
    }

    func connect() async throws {
        connectCount += 1
    }

    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse {
        requests.append(request)
        switch request {
        case .metadata:
            metadataRequestCount += 1
            let waiters = metadataRequestWaiters
            metadataRequestWaiters = []
            waiters.forEach { $0.resume() }
            if pauseFirstMetadata, metadataRequestCount == 1 {
                await withCheckedContinuation { metadataContinuation = $0 }
            }
            return .metadata(
                .init(
                    identifier: "test.adapter",
                    name: "Test Adapter",
                    version: "1.0",
                    actions: [
                        .init(
                            id: "timeline",
                            name: "Timeline",
                            symbol: .filmStack,
                            inputDescriptions: [.init(input: .click, title: "Click", description: "Start playback.")]
                        )
                    ]
                )
            )
        case .beginSession, .executeCommand, .endSession:
            return .acknowledged
        case .handle:
            if failNextHandle {
                failNextHandle = false
                throw Failure.disconnected
            }
            return .handled(.init())
        case .ping:
            return .pong
        }
    }

    func invalidate() {
        invalidationCount += 1
    }

    func waitForFirstMetadataRequest() async {
        guard metadataRequestCount == 0 else { return }
        await withCheckedContinuation { metadataRequestWaiters.append($0) }
    }

    func releaseFirstMetadata() {
        metadataContinuation?.resume()
        metadataContinuation = nil
    }
}
