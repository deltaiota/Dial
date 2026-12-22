import CoreAudio
@testable import Dial
import Foundation
import Testing

struct HIDResolutionPolicyTests {
    private typealias Resolution = SurfaceDialReport.Resolution

    private func report(
        _ milliseconds: Int, _ ticks: Int, scale: Resolution = .degrees, pressed: Bool = false
    ) -> SurfaceDialReport {
        SurfaceDialReport(
            buttonState: pressed ? .pressed : .released,
            rotationDelta: ticks,
            timestamp: AudioConvertNanosToHostTime(UInt64(milliseconds + 1) * 1_000_000),
            bytes: Data(),
            resolution: scale
        )
    }

    private func sweep(_ policy: inout HIDResolutionPolicy, direction: Int = 1, from start: Int = 0) {
        for batch in 0 ... 7 {
            for _ in 0 ..< 3 {
                policy.record(report(start + 15 * batch, direction), delayed: false)
            }
        }
    }

    @Test(arguments: [-1, 1]) func onlySustainedMenuSweepsReduceResolution(_ direction: Int) {
        var policy = HIDResolutionPolicy()
        sweep(&policy, direction: direction)
        #expect(policy.target == .degrees)
        policy.setMenuActive(true)
        for index in 0 ..< 30 {
            policy.record(report(200 + 30 * index, direction), delayed: false)
            #expect(policy.target == .degrees)
        }
        sweep(&policy, direction: direction, from: 1500)
        #expect(policy.target == .twoDegrees)
        // 100°/s stays coarse, including when reversing. The raw ticks now represent 2° each.
        for index in 1 ... 30 {
            policy.record(report(1605 + index * 20, -direction, scale: .twoDegrees), delayed: false)
            #expect(policy.target == .twoDegrees)
        }
        for index in 1 ... 12 {
            policy.record(report(2205 + index * 50, -direction, scale: .twoDegrees), delayed: false)
        }
        #expect(policy.target == .degrees)
    }

    @Test func oneBurstAndSmallReversalsAreNotFastTurns() {
        var policy = HIDResolutionPolicy()
        policy.setMenuActive(true)
        for _ in 0 ..< 3 { policy.record(report(0, 10), delayed: false) }
        policy.record(report(100, 0), delayed: false)
        #expect(policy.target == .degrees)
        for batch in 0 ... 24 {
            policy.record(report(300 + batch * 15, 2), delayed: false)
            policy.record(report(300 + batch * 15, -2), delayed: false)
            #expect(policy.target == .degrees)
        }
    }

    @Test func stationaryHeartbeatsReturnToFineWithoutEndingMenu() {
        var policy = HIDResolutionPolicy()
        policy.setMenuActive(true)
        sweep(&policy)
        #expect(policy.target == .twoDegrees)
        policy.record(report(180, 0, scale: .twoDegrees), delayed: false)
        #expect(policy.target == .twoDegrees)
        policy.record(report(310, 0, scale: .twoDegrees), delayed: false)
        #expect(policy.target == .degrees)
        sweep(&policy, from: 500)
        #expect(policy.target == .twoDegrees)
    }

    @Test func pageTurnAndReleaseKeepHandsFreeMenuActive() {
        var policy = HIDResolutionPolicy()
        policy.setMenuActive(true)
        policy.record(report(0, 15, pressed: true), delayed: false)
        policy.record(report(10, 0), delayed: false)
        sweep(&policy, from: 20)
        #expect(policy.target == .twoDegrees)
    }

    enum End: CaseIterable { case cancel, backlog }

    @Test(arguments: End.allCases) func exitDisarmsMenuEvenBeforeTheWriteReturns(_ end: End) {
        var policy = HIDResolutionPolicy()
        policy.setMenuActive(true)
        sweep(&policy)
        #expect(policy.target == .twoDegrees)
        switch end {
        case .cancel: policy.setMenuActive(false)
        case .backlog: policy.record(report(120, 1), delayed: true)
        }
        #expect(policy.target == .degrees)
        sweep(&policy, from: 200)
        #expect(policy.target == .degrees)
    }

    @Test func fixedInspectionAndFailureDoNotKeepRequestingChanges() {
        var locked = HIDResolutionPolicy(fixed: .threeDegrees)
        var live = HIDResolutionPolicy()
        live.setMenuActive(true)
        sweep(&live)
        #expect(live.target == .twoDegrees)
        live.suspendUntilReconnect()
        for start in [200, 400] {
            locked.setMenuActive(true)
            live.setMenuActive(true)
            sweep(&locked, from: start)
            sweep(&live, from: start)
            #expect(locked.target == .threeDegrees)
            #expect(live.target == .degrees)
            locked.setMenuActive(false)
            live.setMenuActive(false)
        }
    }
}
