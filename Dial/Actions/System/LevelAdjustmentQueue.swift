import Foundation

/// Keep input order within each frame, with at most one hardware operation in flight.
@MainActor
final class LevelAdjustmentQueue<Feedback: Sendable> {
    private let apply: @Sendable ([DialGesture]) async -> Feedback?
    private var pending: [DialGesture] = []
    private var worker: Task<Void, Never>?
    private var nextWrite = ContinuousClock.now
    private var hapticsEnabled = false
    var onFeedback: ((Feedback, Bool) -> Void)?

    init(apply: @escaping @Sendable ([DialGesture]) async -> Feedback?) {
        self.apply = apply
    }

    func perform(_ gesture: DialGesture, hapticsEnabled: Bool) {
        guard gesture.rotation != nil || gesture == .click else { return }
        pending.append(gesture)
        self.hapticsEnabled = hapticsEnabled
        guard worker == nil else { return }
        worker = Task { [weak self] in await self?.flush() }
    }

    private func flush() async {
        var batch: [DialGesture] = []
        while !Task.isCancelled, !pending.isEmpty {
            if nextWrite > .now {
                try? await Task.sleep(until: nextWrite, clock: .continuous)
                guard !Task.isCancelled else { return }
            }
            swap(&batch, &pending)
            let pulse = hapticsEnabled
            nextWrite = .now + .seconds(1.0 / 60)
            let result = await apply(batch)
            guard !Task.isCancelled else { return }
            if let result { onFeedback?(result, pulse) }
            batch.removeAll(keepingCapacity: true)
        }
        if !Task.isCancelled { worker = nil }
    }

    func cancel() {
        worker?.cancel()
        worker = nil
        pending.removeAll()
        nextWrite = .now
    }

    #if DEBUG
        func drain() async { await worker?.value }
    #endif
}
