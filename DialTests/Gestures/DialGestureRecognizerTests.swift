import CoreAudio
@testable import Dial
import Foundation
import Testing

@MainActor
struct DialGestureRecognizerTests {
    @MainActor private final class Input {
        let recognizer: DialGestureRecognizer
        var events: [DialInteraction] = []
        var count = 8
        var sensitivity = 1.0

        init(_ config: DialGestureRecognizer.Configuration = .init()) {
            self.recognizer = .init(configuration: config)
            recognizer.handler = { [weak self] in self?.events.append($0) }
            recognizer.menuActionCountProvider = { [weak self] in self?.count ?? 0 }
            recognizer.menuSensitivityProvider = { [weak self] in self?.sensitivity ?? 1 }
        }

        func send(_ milliseconds: UInt64, _ degrees: Int = 0, down: Bool = false) {
            recognizer.process(.init(
                buttonState: down ? .pressed : .released, rotationDelta: degrees,
                timestamp: AudioConvertNanosToHostTime((milliseconds + 1) * 1_000_000), bytes: Data()
            ))
        }

        func tap(_ start: UInt64) {
            send(start, down: true)
            send(start + 30)
        }

        func open() {
            tap(0)
            tap(100)
        }
    }

    @Test func releasedRotationEmitsVelocityAwareRotation() async {
        let input = Input()
        input.send(0, 1)
        await input.recognizer.finishReplay()
        input.send(12, 2)
        await input.recognizer.finishReplay()
        #expect(input.events.first == .rotation(delta: 1, velocity: 0))
        guard case let .rotation(delta, velocity) = input.events.last else {
            Issue.record("Missing free rotation")
            return
        }
        #expect(delta == 2 && velocity > 0)
    }

    @Test func batchedDeliveryUsesHardwareTimeAndDoesNotAccelerateOnReversal() {
        let input = Input()
        for (time, degrees) in [(100, 6), (120, 1), (120, 1), (160, 1), (165, -1), (185, -1), (700, 6)] {
            input.send(UInt64(time), degrees)
        }
        let velocities = input.events.compactMap { event -> Double? in
            if case let .rotation(_, velocity) = event { return velocity }
            return nil
        }
        #expect(velocities.count == 7)
        for (value, expected) in zip(velocities, [0.0, 50, 50, 50, 0, -50, 0]) {
            #expect(abs(value - expected) < 0.01)
        }
    }

    @Test func shortTapToleratesJitterBeforeDuringAndOnRelease() async {
        let input = Input()
        input.send(0, 2)
        input.send(4, 1, down: true)
        input.send(14, 1, down: true)
        input.send(38, 1)
        #expect(input.events == [.switchAction])
        await input.recognizer.finishReplay()
        #expect(input.events == [.switchAction])
    }

    @Test func secondDownClaimsDoubleTapEvenWhenReleaseIsLate() {
        let input = Input()
        input.tap(0)
        #expect(input.events == [.switchAction])
        input.send(325, down: true)
        #expect(input.events == [.switchAction, .restoreAction])
        input.send(800)
        #expect(input.events == [.switchAction, .restoreAction, .menuBegan])
        #expect(input.recognizer.menuIsActive && !input.recognizer.isPressed)
    }

    @Test func expiredOrConsumedTapsAreNotRewound() {
        let input = Input()
        input.tap(0)
        input.tap(331)
        input.send(365, 6)
        input.tap(380)
        #expect(input.events == [.switchAction, .switchAction, .rotation(delta: 6, velocity: 0), .switchAction])
    }

    @Test func holdArmsBeforeReleaseAndNeverOpensMenu() async throws {
        let input = Input(.init(pressHoldDelay: .milliseconds(10)))
        input.send(0, down: true)
        try await Task.sleep(for: .milliseconds(45))
        #expect(input.events == [.holdArmed])
        input.send(850, 3, down: true)
        input.send(1900)
        #expect(input.events == [.holdArmed, .click])
    }

    @Test func turningAfterArmingWithdrawsClickEvenWhenReleaseCarriesLastTick() async throws {
        let input = Input(.init(pressHoldDelay: .milliseconds(10)))
        input.send(0, down: true)
        try await Task.sleep(for: .milliseconds(45))
        input.send(100, 4, down: true)
        input.send(110, 2)
        #expect(input.events == [
            .holdArmed, .pressingChanged(isPressed: true, followsClick: false),
            .pressRotation(delta: 1, velocity: 0), .pressingChanged(isPressed: false, followsClick: false), .interactionEnded
        ])
    }

    @Test func secondPressTurnRestoresBeforeChoosingSteppedModeAndRetainsFirstDetent() {
        let input = Input()
        var bypass = false
        input.recognizer.pressedModeProvider = { followsTap in
            bypass = followsTap
            return followsTap ? .stepped : .continuous
        }
        input.tap(0)
        input.send(120, -3, down: true)
        input.send(500, -42, down: true)
        input.send(540)
        #expect(bypass)
        #expect(input.events == [
            .switchAction, .restoreAction, .pressingChanged(isPressed: true, followsClick: true),
            .pressRotation(delta: -45, velocity: 0), .pressingChanged(isPressed: false, followsClick: true), .interactionEnded
        ])
    }

    @Test func switchingAppsDropsBufferedInputsAndWaitsForPhysicalRelease() async {
        let input = Input()
        input.tap(0)
        input.send(44, 1)
        input.recognizer.discardPendingInput()
        input.send(85, down: true)
        input.recognizer.discardPendingInput()
        input.send(100, 60, down: true)
        input.send(140)
        input.send(200, 10)
        await input.recognizer.finishReplay()
        #expect(input.events == [.switchAction, .cancelled, .rotation(delta: 10, velocity: 0)])
    }

    @Test(arguments: [8, 9, 16, 24]) func largeMenuUsesOnePhysicalStepPerSlot(_ count: Int) {
        let input = Input()
        input.count = count
        input.open()
        input.send(140, 44)
        #expect(input.events.last == .menuBegan)
        input.send(160, 1)
        input.send(170, -90)
        #expect(input.events.suffix(2) == [.menuChanged(delta: 1), .menuChanged(delta: -2)])
    }

    @Test func menuRecomputesSensitivityAndDetentsAfterScopeChange() {
        let input = Input()
        input.open()
        input.send(160, 44)
        input.send(180, down: true)
        input.count = 4
        input.sensitivity = 100
        input.send(600)
        input.send(620, 8)
        #expect(input.events.last == .menuToggleScope)
        input.send(625, 1)
        #expect(input.events.last == .menuChanged(delta: 1))
    }

    @Test func freeTurnCommitsPendingSelectionBeforeExecutingNewAction() async {
        let input = Input()
        input.open()
        input.tap(170)
        input.send(225, 8)
        #expect(input.events.suffix(3) == [.menuConfirmPending, .menuCommitted, .rotation(delta: 8, velocity: 0)])
        await input.recognizer.finishReplay()
        #expect(!input.recognizer.menuIsActive)
    }

    @Test func newPressClaimsMenuTapBeforeTimerAndCancellationCannotSelect() async throws {
        let input = Input(.init(doubleClickInterval: .milliseconds(100)))
        input.open()
        input.tap(155)
        input.send(215, down: true)
        try await Task.sleep(for: .milliseconds(140))
        input.send(440)
        #expect(input.events.suffix(2) == [.menuConfirmPending, .menuToggleFavorite])
        input.tap(500)
        input.recognizer.cancel()
        await input.recognizer.finishReplay()
        #expect(!input.events.contains(.menuCommitted))
    }

    @Test func menuPagingNeverSendsActionReleaseOnCancellation() {
        let input = Input()
        input.count = 20
        input.open()
        input.send(150, down: true)
        input.send(600, 90, down: true)
        input.recognizer.cancel()
        #expect(input.events.suffix(3) == [.menuBegan, .menuPage(delta: 2), .cancelled])
    }

    @Test func idleMenuCancelsWithoutSelectingOrLeavingTheCursorHidden() async throws {
        let input = Input(.init(menuIdleDelay: .milliseconds(15)))
        input.open()
        try await Task.sleep(for: .milliseconds(60))
        #expect(input.events.last == .cancelled)
        #expect(!input.recognizer.menuIsActive)
        input.send(300, -12)
        #expect(input.events.last == .rotation(delta: -12, velocity: 0))
    }
}
