@testable import Dial
import Foundation
import SFSafeSymbols
import Testing

@MainActor
struct RotationSessionTests {
    @Test func modeChangeAndReleaseEndExactlyOnce() {
        var ended: [Int] = []
        let session = RotationSession<Int> { ended.append($0) }
        #expect(session.update(pressed: false) { 1 } == 1)
        #expect(session.update(pressed: false) { 2 } == 1)
        #expect(session.update(pressed: true) { 3 } == 3)
        #expect(ended == [1])
        session.finish()
        session.finish()
        #expect(ended == [1, 3])
    }

    @Test func freeTurnExpiresButHeldTurnWaitsForRelease() async throws {
        var ended: [Int] = []
        let session = RotationSession<Int>(idle: .milliseconds(15)) { ended.append($0) }
        _ = session.update(pressed: false) { 1 }
        try await Task.sleep(for: .milliseconds(90))
        #expect(ended == [1])
        _ = session.update(pressed: true) { 2 }
        try await Task.sleep(for: .milliseconds(90))
        #expect(session.context == 2)
        session.cancel()
        #expect(ended == [1])
        #expect(session.context == nil)
    }
}

private actor TestPlayer: MediaTransport {
    enum Operation: Equatable {
        case seek(Double)
        case command(MediaCommand)
    }

    private(set) var operations: [Operation] = []
    private(set) var snapshots: [MediaTarget] = []
    private var state = PlaybackState(itemID: "A", position: 30, duration: 100, isPlaying: false)
    private let failure: MediaFailure?
    private var onFirstSeek: (@MainActor @Sendable () -> Void)?

    init(failure: MediaFailure? = nil) { self.failure = failure }

    func interruptFirstWrite(_ action: @escaping @MainActor @Sendable () -> Void) { onFirstSeek = action }
    func access(_ target: MediaTarget, prompt: Bool) -> MediaAccess { .granted }
    func snapshot(_ target: MediaTarget) throws -> PlaybackState {
        snapshots.append(target)
        if let failure { throw failure }
        return state
    }

    func seek(_ position: Double, itemID: String, on target: MediaTarget) async throws -> PlaybackState {
        guard itemID == state.itemID else { throw MediaFailure.itemChanged }
        operations.append(.seek(position))
        state.position = position
        let action = onFirstSeek
        onFirstSeek = nil
        await action?()
        return state
    }

    func send(_ command: MediaCommand, to target: MediaTarget) {
        operations.append(.command(command))
        if command == .toggle {
            state = PlaybackState(itemID: state.itemID, position: state.position, duration: state.duration, isPlaying: !state.isPlaying)
        }
    }
}

@MainActor
struct MediaActionControllerTests {
    private let music = MediaTarget(player: .music, pid: 12)
    private let quickTime = MediaTarget(player: .quickTime, pid: 13)

    @Test func mediaUsesContinuousSeekAndSteppedTrackChanges() throws {
        let action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.mediaID })
        var transformer = ActionInputTransformer(stepsPerRotation: 8)
        func turn(_ gesture: DialGesture) -> DialGesture? {
            transformer.transform(gesture, for: action, actionsDirectionReversed: false)
        }
        #expect(turn(.rotation(delta: 1, velocity: 45)) == .rotation(delta: 1, velocity: 45))
        #expect(turn(.pressRotation(delta: 44, velocity: 0)) == nil)
        #expect(turn(.pressRotation(delta: 1, velocity: 90)) == .pressRotation(delta: 1, velocity: 2))
        #expect(turn(.pressRotation(delta: -90, velocity: -90)) == .pressRotation(delta: -2, velocity: -2))
    }

    @Test func speedAndDirection() {
        #expect(MediaActionController.seconds(delta: 360, velocity: 0) == 15)
        #expect(MediaActionController.seconds(delta: -360, velocity: -180) == -60)
        #expect(MediaActionController.seconds(delta: 360, velocity: 2400) == 180)
    }

    @Test func inFlightUpdatesCoalesceAndOldReplyDoesNotRollBackHUD() async {
        let player = TestPlayer()
        let controller = MediaActionController(transport: player, running: { [music] in [music] }, destination: { .automatic })
        var positions: [Double] = []
        controller.onHUDChange = { if case let .playback(state) = $0 { positions.append(state.position) } }
        await player.interruptFirstWrite {
            for _ in 0 ..< 10 { controller.perform(.rotation(delta: 6, velocity: 180)) }
            controller.finishTurn()
        }
        controller.perform(.rotation(delta: 60, velocity: 180))
        await controller.drain()
        #expect(await player.operations == [.seek(40), .seek(50)])
        #expect(positions.last == 50)
        #expect(positions == positions.sorted())
        #expect(await player.snapshots == [music])
    }

    @Test func cancelledTurnDropsPendingWritesCommandsAndLateFeedback() async {
        let player = TestPlayer()
        let controller = MediaActionController(transport: player, running: { [music] in [music] }, destination: { .automatic })
        var lateFeedback = false
        await player.interruptFirstWrite {
            controller.perform(.rotation(delta: 6, velocity: 180))
            controller.perform(.click)
            controller.cancel()
            controller.onHUDChange = { _ in lateFeedback = true }
        }
        controller.perform(.rotation(delta: 60, velocity: 180))
        await controller.drain()
        #expect(await player.operations == [.seek(40)])
        #expect(!lateFeedback)
    }

    @Test func seeksClampAndNewTurnsReadExternalState() async {
        let player = TestPlayer()
        let controller = MediaActionController(transport: player, running: { [music] in [music] }, destination: { .automatic })
        controller.perform(.rotation(delta: -360, velocity: -720))
        controller.finishTurn()
        controller.perform(.rotation(delta: 360, velocity: 720))
        controller.finishTurn()
        await controller.drain()
        #expect(await player.operations == [.seek(0), .seek(100)])
        #expect(await player.snapshots == [music, music])
    }

    @Test func commandsKeepOrderAndRespectTargetSelection() async {
        let player = TestPlayer()
        let controller = MediaActionController(
            transport: player,
            running: { [music, quickTime] in [music, quickTime] },
            destination: { .music }
        )
        controller.perform(.click)
        controller.perform(.doubleClick)
        controller.perform(.pressRotation(delta: -2, velocity: 0))
        controller.perform(.pressRotation(delta: 1, velocity: 0))
        controller.perform(.interactionEnded)
        await controller.drain()
        #expect(await player.operations == [.command(.toggle), .command(.next), .command(.previous), .command(.previous), .command(.next)])
        #expect(await player.snapshots == [music])
    }

    @Test func unavailableOrAmbiguousTargetNeverFallsBackToKeys() async {
        let player = TestPlayer()
        var notices: [MediaNotice] = []
        var keys: [MediaCommand] = []
        for targets in [[], [music, quickTime], [quickTime]] {
            let controller = MediaActionController(transport: player, running: { targets }, destination: { .automatic }, sendKey: { keys.append($0) })
            controller.onHUDChange = { if case let .mediaNotice(notice) = $0 { notices.append(notice) } }
            controller.perform(.doubleClick)
            await controller.drain()
        }
        #expect(notices == [.noPlayer, .multiplePlayers, .unsupported])
        #expect(keys.isEmpty)
        #expect(await player.operations.isEmpty)
    }

    @Test func failureStopsOneTurnWithoutRepeatedRequests() async {
        let player = TestPlayer(failure: .unauthorized)
        var notices: [MediaNotice] = []
        let controller = MediaActionController(transport: player, running: { [music] in [music] }, destination: { .music })
        controller.onHUDChange = { if case let .mediaNotice(notice) = $0 { notices.append(notice) } }
        controller.perform(.rotation(delta: 12, velocity: 13))
        await controller.drain()
        controller.perform(.rotation(delta: 10, velocity: 30))
        await controller.drain()
        #expect(notices == [.needsAccess])
        #expect(await player.snapshots == [music])
        #expect(await player.operations.isEmpty)
    }

    @Test func explicitMediaKeysNeverMapSeeksToArrowKeys() {
        var keys: [MediaCommand] = []
        var notice: MediaNotice?
        let controller = MediaActionController(running: { [] }, destination: { .systemKeys }, sendKey: { keys.append($0) })
        var symbols: [SFSymbol] = []
        controller.onHUDChange = {
            if case let .mediaNotice(reason) = $0 { notice = reason }
            if case let .symbol(symbol, _) = $0 { symbols.append(symbol) }
        }
        controller.perform(.rotation(delta: 120, velocity: 14))
        controller.perform(.click)
        controller.perform(.pressRotation(delta: -1, velocity: 14))
        controller.perform(.doubleClick)
        #expect(notice == .unsupported)
        #expect(symbols == [.playpauseFill, .backwardEndFill, .forwardEndFill])
        #expect(keys == [.toggle, .previous, .next])
    }

    @Test func commandWithUnreadableTimelineShowsCommandNotPlaybackState() async {
        let player = TestPlayer(failure: .unsupported)
        let controller = MediaActionController(transport: player, running: { [music] in [music] }, destination: { .music })
        var feedback: ActionHUD?
        controller.onHUDChange = { feedback = $0 }
        controller.perform(.click)
        await controller.drain()
        guard case let .symbol(symbol, _) = feedback else {
            Issue.record("Expected a play/pause command without an inferred player state")
            return
        }
        #expect(symbol == .playpauseFill)
    }

    @Test func pidWithDifferentBundleCannotBeControlled() async {
        let transport = AppleEventTransport()
        let wrong = MediaTarget(player: .music, pid: ProcessInfo.processInfo.processIdentifier)
        #expect(await transport.access(wrong, prompt: false) == .unavailable)
        await #expect(throws: MediaFailure.unavailable) { try await transport.snapshot(wrong) }
    }
}
