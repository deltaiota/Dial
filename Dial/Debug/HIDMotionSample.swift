#if DEBUG
    import Foundation

    /// Observe raw input only. No routing or recovery decision depends on the Touch bit.
    struct HIDMotionSample {
        private var pressed = false
        private var resolution: SurfaceDialReport.Resolution = .tenths
        private var touch = false
        private var first: ContinuousClock.Instant?
        private var last: ContinuousClock.Instant?
        private var firstMotion: ContinuousClock.Instant?
        private var lastMotion: ContinuousClock.Instant?
        private var lastWrite: ContinuousClock.Instant?
        private var feedbackWrites = 0
        private var frames = 0
        private var moving = 0
        private var trailingZeroes = 0
        private var tenths = 0
        private var travel = 0
        private var touched = 0
        private var transitions = 0

        var isEmpty: Bool { frames == 0 }
        var touchEnded: Bool { !touch && touched > 0 }

        func boundary(before report: SurfaceDialReport, at now: ContinuousClock.Instant) -> String? {
            guard let last else { return nil }
            if resolution != report.resolution { return "resolution" }
            if now - last > .seconds(1) { return "idle" }
            if pressed != (report.buttonState == .pressed) { return "button" }
            return nil
        }

        mutating func record(_ report: SurfaceDialReport, at now: ContinuousClock.Instant) {
            if first == nil { first = now }
            last = now
            pressed = report.buttonState == .pressed
            resolution = report.resolution
            let bit = report.touchBit
            if bit { touched += 1 }
            if frames > 0, touch != bit { transitions += 1 }
            touch = bit
            frames += 1
            if report.rotationDelta == 0 {
                trailingZeroes += 1
            } else {
                if firstMotion == nil { firstMotion = now }
                lastMotion = now
                moving += 1
                tenths += report.rotationTenths
                travel += abs(report.rotationTenths)
                trailingZeroes = 0
            }
        }

        mutating func recordFeedback(at now: ContinuousClock.Instant) {
            guard !isEmpty else { return }
            feedbackWrites += 1
            lastWrite = now
        }

        func summary(at now: ContinuousClock.Instant, live: Bool = true) -> String {
            guard let first, let last else { return "no reports" }
            let motion = (lastMotion ?? first) - (firstMotion ?? first)
            let age = lastWrite.map { String(describing: now - $0) } ?? "none"
            let feedback = live ? "feedbackWrites=\(feedbackWrites) lastWriteAge=\(age)" : "feedbackWrites=unrecorded"
            return "pressed=\(pressed) unitsPerTurn=\(resolution.rawValue) duration=\(last - first) motion=\(motion) " +
                "tenths=\(tenths) travel=\(travel) " +
                "frames=\(frames) moving=\(moving) trailingZeroes=\(trailingZeroes) " +
                "silence=\(now - (lastMotion ?? first)) touch=\(touched) transitions=\(transitions) \(feedback)"
        }
    }
#endif
