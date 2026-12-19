import CoreGraphics
@testable import Dial
import Foundation
import Testing

@MainActor
struct BrightnessAdjustmentTests {
    // These are simulated endpoints. Tests never send a command to a connected monitor.
    private let main = BrightnessDisplay(id: 3, uuid: UUID(), name: "Mi Monitor", isBuiltIn: false)
    private let other = BrightnessDisplay(id: 2, uuid: UUID(), name: "Redmi", isBuiltIn: false)
    private let panel = BrightnessDisplay(id: 1, uuid: UUID(), name: "Panel", isBuiltIn: true)

    @Test func ddcReadsActualMaximumAndRejectsInvalidReplies() throws {
        let reading = try #require(DDCLuminance(current: 100, maximum: 200))
        #expect(reading.normalized == 0.5)
        #expect(reading.applying(0.501)?.current == 100)
        #expect(reading.applying(0.506)?.current == 101)
        #expect(reading.applying(1.2)?.current == 200)
        #expect(reading.applying(-0.1)?.current == 0)
        #expect(reading.applying(.nan) == nil)
        #expect(DDCLuminance(current: 0, maximum: 0) == nil)
        #expect(DDCLuminance(current: 125, maximum: 100) == nil)
    }

    @Test func targetSelectionIgnoresEnumerationOrderAndRejectsMissingIdentity() throws {
        let displays = [other, panel, main]
        func resolve(_ target: BrightnessTarget) -> [BrightnessDisplay] {
            target.resolve(in: displays, main: main.id, cursor: panel.id)
        }
        #expect(resolve(.underCursor) == [panel])
        #expect(resolve(.main) == [main])
        #expect(resolve(.builtIn) == [panel])
        #expect(resolve(.display(other.uuid)) == [other])
        #expect(resolve(.all) == [panel, other, main])
        #expect(resolve(.display(UUID())).isEmpty)
        let duplicate = BrightnessTarget.display(main.uuid).resolve(in: [main, main], main: main.id, cursor: nil)
        #expect(duplicate.isEmpty)
        let encoded = try JSONEncoder().encode(BrightnessTarget.display(other.uuid))
        #expect(try JSONDecoder().decode(BrightnessTarget.self, from: encoded) == .display(other.uuid))
    }

    @Test func allDisplaysPreserveTheirDifferencesAndFineTurns() async {
        let io = Output(values: [main.id: 0.63, other.id: 0.88, panel.id: 0.25])
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [main, other, panel] }
        var reference: BrightnessDisplay?
        adjustment.onFeedback = { result, _ in
            if case let .level(level, all: true, reachedLimit: _) = result { reference = level.display }
        }
        adjustment.perform(.rotation(delta: 36, velocity: 300), target: .all, hapticsEnabled: true)
        adjustment.perform(.pressRotation(delta: -90, velocity: -90), target: .all, hapticsEnabled: true)
        adjustment.finishTurn()
        await adjustment.drain()
        #expect(reference == main)
        #expect(await io.percentages == [3: 68, 2: 93, 1: 30])
        #expect(await io.writes.count == 1)
        #expect(await io.verifications == 1)
    }

    @Test func keepsTheSameTargetUntilIdleAndReadsExternalChanges() async {
        let io = Output(values: [main.id: 0.5, other.id: 0.2])
        final class Pointer { var screen: BrightnessDisplay? }
        let pointer = Pointer()
        pointer.screen = main
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [pointer.screen!] }
        let gesture = DialGesture.rotation(delta: 36, velocity: 0)
        adjustment.perform(gesture, target: .underCursor, hapticsEnabled: true)
        pointer.screen = other
        await adjustment.drain()
        adjustment.perform(gesture, target: .underCursor, hapticsEnabled: true)
        adjustment.finishTurn()
        await adjustment.drain()
        #expect(await io.percentages == [3: 70, 2: 20])
        await io.externalChange(other.id, to: 0.45)
        adjustment.perform(gesture, target: .underCursor, hapticsEnabled: true)
        adjustment.finishTurn()
        await adjustment.drain()
        #expect(await io.percentages == [3: 70, 2: 55])
    }

    @Test func slowWriteDoesNotBlockHUDOrQueueIntermediateLevels() async {
        let io = Output(values: [main.id: 0.5], holdFirstWrite: true)
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [main] }
        var latest: Double?
        var pulses = 0
        adjustment.onFeedback = { result, enabled in
            if case let .level(level, _, reachedLimit) = result {
                latest = level.value
                if enabled, reachedLimit { pulses += 1 }
            }
        }
        adjustment.perform(.rotation(delta: 18, velocity: 250), target: .main, hapticsEnabled: true)
        await io.waitForWrite()
        for _ in 0 ..< 200 {
            adjustment.perform(.rotation(delta: 1, velocity: 360), target: .main, hapticsEnabled: true)
        }
        adjustment.perform(.rotation(delta: -36, velocity: -300), target: .main, hapticsEnabled: true)
        #expect(latest == 0.9)
        #expect(pulses == 1)
        adjustment.finishTurn()
        await io.releaseWrite()
        await adjustment.drain()
        #expect(await io.writes.map { $0.first?.value } == [0.55, 0.9])
        #expect(await io.percentages[main.id] == 90)
    }

    @Test func roundedOutputCarriesSmallStepsAndReconcilesHUD() async {
        let io = Output(values: [main.id: 0.5])
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [main] }
        var latest = 0.0
        adjustment.onFeedback = { result, _ in
            if case let .level(level, _, _) = result { latest = level.value }
        }
        for _ in 0 ..< 2 {
            adjustment.perform(.rotation(delta: 1, velocity: 0), target: .main, hapticsEnabled: false)
            adjustment.finishTurn()
            await adjustment.drain()
        }
        #expect(latest == 0.51)
        #expect(await io.percentages[main.id] == 51)
    }

    @Test func unpluggedTargetCannotFallThroughToKeysOrAnotherDisplay() async {
        let io = Output(values: [main.id: 0.4, panel.id: 0.5], disconnected: main.id)
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [main] }
        var unavailable = false
        adjustment.onFeedback = { result, _ in
            switch result {
            case .keys: Issue.record("Unexpected brightness key fallback")
            case .unavailable: unavailable = true
            case .level: break
            }
        }
        for _ in 0 ..< 2 {
            adjustment.perform(.rotation(delta: 90, velocity: 250), target: .main, hapticsEnabled: true)
            await adjustment.drain()
        }
        #expect(unavailable)
        #expect(await io.writes.count == 1)
        #expect(await io.percentages == [3: 40, 1: 50])
    }

    @Test func screenChangesRequireANewTurnBeforeResolvingAgain() async {
        let io = Output(values: [main.id: 0.4, panel.id: 0.5])
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [panel] }
        let gesture = DialGesture.rotation(delta: 36, velocity: 300)
        adjustment.perform(gesture, target: .underCursor, hapticsEnabled: false)
        adjustment.interruptForDisplayChange()
        adjustment.interruptForDisplayChange()
        adjustment.perform(gesture, target: .underCursor, hapticsEnabled: false)
        await adjustment.drain()
        #expect(await io.writes.isEmpty)
        adjustment.finishTurn()
        adjustment.perform(gesture, target: .underCursor, hapticsEnabled: false)
        await adjustment.drain()
        #expect(await io.percentages == [3: 40, 1: 60])
    }

    @Test func eachCompletedTurnKeepsItsOwnScreenWhileTheFirstWriteIsBlocked() async {
        let io = Output(values: [main.id: 0.1, other.id: 0.3, panel.id: 0.5], holdFirstWrite: true)
        let displays = [main, other, panel]
        let adjustment = BrightnessAdjustment(hardware: io) { target in
            target.resolve(in: displays, main: main.id, cursor: other.id)
        }
        for display in displays {
            adjustment.perform(.rotation(delta: 36, velocity: 0), target: .display(display.uuid), hapticsEnabled: false)
            if display == main { await io.waitForWrite() }
            adjustment.finishTurn()
        }
        await io.releaseWrite()
        await adjustment.drain()
        #expect(await io.percentages == [3: 20, 2: 40, 1: 60])
    }

    @Test func noReadbackOnlyAllowsKeysOnAnExplicitBuiltInTarget() async {
        let io = Output(values: [:])
        let adjustment = BrightnessAdjustment(hardware: io) { selection in
            selection.resolve(in: [main, panel], main: main.id, cursor: main.id)
        }
        var fallbacks: [Bool] = []
        var misses = 0
        adjustment.onFeedback = { outcome, _ in
            switch outcome {
            case let .keys(_, first): fallbacks.append(first)
            case .unavailable: misses += 1
            case .level: Issue.record("No readable level")
            }
        }
        for target in [BrightnessTarget.main, .all, .display(UUID()), .builtIn] {
            adjustment.perform(.rotation(delta: 45, velocity: 0), target: target, hapticsEnabled: false)
            adjustment.finishTurn()
            await adjustment.drain()
        }
        #expect(fallbacks == [true])
        #expect(misses == 3)
        #expect(await io.writes.isEmpty)
    }

    @Test func clampedLevelsDoNotGenerateRedundantWrites() async {
        let io = Output(values: [main.id: 1])
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [main] }
        adjustment.perform(.rotation(delta: 80, velocity: 0), target: .main, hapticsEnabled: false)
        await adjustment.drain()
        #expect(await io.writes.isEmpty)
        adjustment.perform(.rotation(delta: -720, velocity: -90), target: .main, hapticsEnabled: false)
        adjustment.finishTurn()
        await adjustment.drain()
        #expect(await io.percentages[3] == 0)
        #expect(await io.writes.count == 1)
    }

    @Test func cancellationDropsPendingWriteAndReadback() async {
        let io = Output(values: [main.id: 0.45], holdFirstWrite: true)
        let adjustment = BrightnessAdjustment(hardware: io) { _ in [main] }
        let gesture = DialGesture.rotation(delta: 36, velocity: 260)
        adjustment.perform(gesture, target: .main, hapticsEnabled: true)
        await io.waitForWrite()
        adjustment.perform(gesture, target: .main, hapticsEnabled: true)
        adjustment.finishTurn()
        Task { @MainActor in
            adjustment.cancel()
            await io.releaseWrite()
        }
        await adjustment.drain()
        #expect(await io.writes.count == 1)
        #expect(await io.verifications == 0)
        #expect(await io.percentages[3] == 45)
    }
}

private actor Output: BrightnessHardware {
    private var values: [CGDirectDisplayID: Double]
    private var displays: [BrightnessDisplay] = []
    private let holdFirstWrite: Bool
    private let disconnected: CGDirectDisplayID?
    private var waiting: CheckedContinuation<Void, Never>?
    private var blocked: CheckedContinuation<Void, Never>?
    private(set) var writes: [[BrightnessLevel]] = []
    private(set) var verifications = 0
    var percentages: [CGDirectDisplayID: Int] { values.mapValues { Int(($0 * 100).rounded()) } }

    init(values: [CGDirectDisplayID: Double], holdFirstWrite: Bool = false, disconnected: CGDirectDisplayID? = nil) {
        self.values = values
        self.holdFirstWrite = holdFirstWrite
        self.disconnected = disconnected
    }

    func waitForWrite() async {
        if writes.isEmpty { await withCheckedContinuation { waiting = $0 } }
    }

    func releaseWrite() {
        blocked?.resume()
        blocked = nil
    }

    func externalChange(_ id: CGDirectDisplayID, to value: Double) { values[id] = value }

    func open(_ displays: [BrightnessDisplay]) -> [BrightnessLevel] {
        self.displays = displays
        return levels
    }

    func write(_ levels: [BrightnessLevel]) async -> Set<UUID> {
        writes.append(levels)
        if holdFirstWrite, writes.count == 1 {
            await withCheckedContinuation { continuation in
                blocked = continuation
                waiting?.resume()
                waiting = nil
            }
        }
        var failed: Set<UUID> = []
        for level in levels where !Task.isCancelled {
            if level.display.id == disconnected { failed.insert(level.display.uuid) }
            else { values[level.display.id] = (level.value * 100).rounded() / 100 }
        }
        return failed
    }

    func readback() -> [BrightnessLevel] {
        verifications += 1
        return levels
    }

    private var levels: [BrightnessLevel] {
        displays.compactMap { display in values[display.id].map { .init(display: display, value: $0) } }
    }
}
