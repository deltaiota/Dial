import Foundation

/// A pause ends free rotation, never a held turn. Cancellation discards the context without committing it.
@MainActor
final class RotationSession<Context> {
    private let idle: Duration
    private let onFinish: (Context) -> Void
    private var deadline: ContinuousClock.Instant?
    private var timer: Task<Void, Never>?
    private(set) var context: Context?
    private var pressed = false

    init(idle: Duration = .milliseconds(180), onFinish: @escaping (Context) -> Void) {
        self.idle = idle
        self.onFinish = onFinish
    }

    func update(pressed: Bool, begin: () -> Context) -> Context {
        let now = ContinuousClock.now
        if self.pressed != pressed || deadline.map({ $0 <= now }) == true { finish() }
        self.pressed = pressed
        if !pressed {
            deadline = now + idle
            if timer == nil {
                timer = Task { [weak self] in
                    while let next = self?.deadline {
                        try? await Task.sleep(until: next, clock: .continuous)
                        guard !Task.isCancelled else { return }
                        if self?.deadline == next {
                            self?.finish()
                            return
                        }
                    }
                }
            }
        }
        if let context { return context }
        let initial = begin()
        context = initial
        return initial
    }

    func finish() {
        guard let context else { return }
        cancel()
        onFinish(context)
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        deadline = nil
        context = nil
    }
}
