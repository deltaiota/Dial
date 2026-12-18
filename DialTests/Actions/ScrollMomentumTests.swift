@testable import Dial
import Testing

struct ScrollMomentumStateTests {
    @Test func inertiaBeginsImmediatelyAndDecaysWithoutGaps() {
        var state = ScrollMomentumState()
        state.ingest(delta: 1, reportedVelocity: 0, pointsPerStep: 24)

        var samples: [Double] = []
        while !state.isAtRest, samples.count < 240 {
            samples.append(state.advance(by: 1.0 / 120.0))
        }

        #expect(!samples.isEmpty)
        #expect(samples.allSatisfy { $0 > 0 })
        let peak = samples.max() ?? 0
        #expect(peak > samples[0])
        #expect(samples.last.map(abs) ?? 0 < peak)
        #expect(state.isAtRest)
    }

    @Test func oppositeInputImmediatelyReversesMomentum() {
        var state = ScrollMomentumState()
        state.ingest(delta: 1, reportedVelocity: 100, pointsPerStep: 24)
        _ = state.advance(by: 1.0 / 120.0)
        state.ingest(delta: -1, reportedVelocity: -100, pointsPerStep: 24)

        #expect(state.targetVelocity < 0)
        #expect(state.advance(by: 1.0 / 120.0) < 0)
    }

    @Test func slowSmallRotationIsPreciseWhileFastRotationAccelerates() {
        var slow = ScrollMomentumState()
        slow.ingest(delta: 1, reportedVelocity: 0, pointsPerStep: 24)
        var slowSamples: [Double] = []
        while !slow.isAtRest, slowSamples.count < 240 {
            slowSamples.append(slow.advance(by: 1.0 / 120.0))
        }

        var fast = ScrollMomentumState()
        fast.ingest(delta: 1, reportedVelocity: 100, pointsPerStep: 24)
        var fastSamples: [Double] = []
        while !fast.isAtRest, fastSamples.count < 240 {
            fastSamples.append(fast.advance(by: 1.0 / 120.0))
        }

        let slowDistance = slowSamples.reduce(0, +)
        let fastDistance = fastSamples.reduce(0, +)
        #expect(slowSamples[0] < 1)
        #expect(slowDistance < 12)
        #expect(fastDistance > slowDistance * 10)
        #expect((fastSamples.max() ?? 0) > (slowSamples.max() ?? 0) * 10)
    }

    @Test(arguments: [60.0, 120, 144]) func pixelRemainderPreservesSlowTurnsWithoutLeakingAcrossReversals(hertz: Double) {
        var state = ScrollMomentumState()
        state.ingest(delta: 1, reportedVelocity: 0, pointsPerStep: 24)
        var precise = state
        var intended = 0.0
        var emitted = 0.0
        for _ in 0 ..< 100 where !state.isAtRest {
            intended += precise.advance(by: 1 / hertz)
            emitted += state.advancePixels(by: 1 / hertz)
            #expect(abs(intended - emitted) <= 0.5)
        }
        #expect(emitted > 0)
        state.ingest(delta: 1, reportedVelocity: 0, pointsPerStep: 24)
        _ = state.advancePixels(by: 1 / hertz)
        state.ingest(delta: -1, reportedVelocity: -60, pointsPerStep: 24)
        var reversed = ScrollMomentumState()
        reversed.ingest(delta: -1, reportedVelocity: -60, pointsPerStep: 24)
        for _ in 0 ..< 12 {
            #expect(state.advancePixels(by: 1 / hertz) == reversed.advancePixels(by: 1 / hertz))
        }
    }

    @Test func physicalAndPressedRotationMapToIntuitiveAxes() {
        #expect(ScrollAxis.forPressState(false) == .vertical)
        #expect(ScrollAxis.forPressState(true) == .horizontal)

        let vertical = ScrollEventMapping.deltas(for: 4, axis: .vertical)
        #expect(vertical.vertical == 4)
        #expect(vertical.horizontal == 0)

        let horizontal = ScrollEventMapping.deltas(for: 4, axis: .horizontal)
        #expect(horizontal.vertical == 0)
        #expect(horizontal.horizontal == -4)
    }

    @MainActor
    @Test func changingAxisDoesNotCarryPriorMomentum() async {
        var emitted: [(Double, ScrollAxis)] = []
        let controller = ScrollMomentumController(
            emit: { pixels, axis in emitted.append((pixels, axis)) },
            activityChanged: { _ in }
        )
        controller.ingest(
            delta: 1,
            velocity: 100,
            axis: .vertical,
            configuration: .init(pointsPerStep: 24),
            hapticsEnabled: false
        )
        try? await Task.sleep(for: .milliseconds(20))
        let firstHorizontalIndex = emitted.count
        controller.ingest(
            delta: -1,
            velocity: -20,
            axis: .horizontal,
            configuration: .init(pointsPerStep: 24),
            hapticsEnabled: false
        )
        try? await Task.sleep(for: .milliseconds(20))
        controller.cancel()

        let horizontal = emitted.dropFirst(firstHorizontalIndex)
        #expect(!horizontal.isEmpty)
        #expect(horizontal.allSatisfy { $0.1 == .horizontal && $0.0 < 0 })
    }
}

@MainActor
struct ScrollMomentumControllerTests {
    @Test func hapticLifetimeMatchesMomentumLifetime() async {
        var emitted: [Double] = []
        var activity: [Bool] = []
        var outputCountWhenStopped: Int?
        let controller = ScrollMomentumController(
            emit: { pixels, _ in emitted.append(pixels) },
            activityChanged: { active in
                activity.append(active)
                if !active {
                    outputCountWhenStopped = emitted.count
                }
            }
        )

        controller.ingest(
            delta: 1,
            velocity: 0,
            axis: .vertical,
            configuration: .init(pointsPerStep: 24),
            hapticsEnabled: true
        )
        #expect(controller.isActive)
        #expect(activity == [true])

        try? await Task.sleep(for: .milliseconds(700))

        #expect(!controller.isActive)
        #expect(!emitted.isEmpty)
        #expect(emitted.allSatisfy { $0 > 0 && $0 == $0.rounded() })
        #expect(activity == [true, false])
        #expect(outputCountWhenStopped == emitted.count)
    }

    @Test func cancellationStopsOutputAndHapticImmediately() async {
        var emitted: [Double] = []
        var activity: [Bool] = []
        let controller = ScrollMomentumController(
            emit: { pixels, _ in emitted.append(pixels) },
            activityChanged: { activity.append($0) }
        )
        controller.ingest(
            delta: 3,
            velocity: 200,
            axis: .vertical,
            configuration: .init(pointsPerStep: 24),
            hapticsEnabled: true
        )
        try? await Task.sleep(for: .milliseconds(20))
        controller.cancel()
        let outputCountAtCancellation = emitted.count
        try? await Task.sleep(for: .milliseconds(30))

        #expect(!controller.isActive)
        #expect(activity == [true, false])
        #expect(emitted.count == outputCountAtCancellation)
    }
}
