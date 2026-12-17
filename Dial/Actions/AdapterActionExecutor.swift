import AppKit
import DialAdapterKit
import Foundation
import TranslateKit

@MainActor
final class AdapterActionExecutor {
    var outputHandler: ((DialAdapterOutput?) -> Void)?

    private let registry: AdapterRegistry
    private let systemExecutor: SystemActionExecutor
    private let device: SurfaceDialDevice
    private var activeAdapter: AdapterClient?
    private var activeAction: DialAction.AdapterConfiguration?
    private var operationTask: Task<Void, Never>?
    private var feedbackGeneration = 0

    init(
        registry: AdapterRegistry = .shared,
        systemExecutor: SystemActionExecutor,
        device: SurfaceDialDevice = .shared
    ) {
        self.registry = registry
        self.systemExecutor = systemExecutor
        self.device = device
    }

    func perform(
        _ gesture: DialGesture,
        configuration: DialAction.AdapterConfiguration,
        hapticsEnabled: Bool
    ) {
        let previousTask = operationTask
        let generation = feedbackGeneration
        operationTask = Task { [weak self] in
            await previousTask?.value
            guard !Task.isCancelled, let self else { return }
            await execute(gesture, configuration: configuration, hapticsEnabled: hapticsEnabled, generation: generation)
        }
    }

    /// Queued adapter events still need to finish (e.g. stop shuttle), but must not reopen the HUD.
    func invalidateFeedback() {
        feedbackGeneration &+= 1
    }

    func endSession() {
        invalidateFeedback()
        outputHandler?(nil)
        let previousTask = operationTask
        operationTask = Task { [weak self] in
            await previousTask?.value
            guard let self else { return }
            await activeAdapter?.end()
            activeAdapter = nil
            activeAction = nil
        }
    }

    func cancel() {
        invalidateFeedback()
        outputHandler?(nil)
        operationTask?.cancel()
        operationTask = nil
        Task { [weak self] in
            guard let self else { return }
            _ = try? await activeAdapter?.handle(.cancelled(timestamp: DispatchTime.now().uptimeNanoseconds))
            await activeAdapter?.end()
            activeAdapter = nil
            activeAction = nil
        }
    }

    private func execute(
        _ gesture: DialGesture,
        configuration: DialAction.AdapterConfiguration,
        hapticsEnabled: Bool,
        generation: Int
    ) async {
        do {
            let adapter = try await prepareAdapter(configuration)
            guard let event = adapterEvent(for: gesture) else { return }
            if let output = try await adapter.handle(event) {
                if generation == feedbackGeneration { outputHandler?(output) }
                apply(output, hapticsEnabled: hapticsEnabled)
            }
        } catch {
            guard generation == feedbackGeneration else { return }
            outputHandler?(
                .init(
                    displayValue: #tk("Unavailable"),
                    displaySubtitle: error.localizedDescription,
                    haptic: .error
                )
            )
            if hapticsEnabled {
                device.playSteppedHaptic(repetitions: 2)
            }
        }
    }

    private func prepareAdapter(_ configuration: DialAction.AdapterConfiguration) async throws -> AdapterClient {
        if activeAction == configuration, let activeAdapter {
            return activeAdapter
        }

        await activeAdapter?.end()
        guard let adapter = registry.adapters.first(where: { $0.id == configuration.extensionBundleIdentifier }),
              let application = NSWorkspace.shared.frontmostApplication,
              let bundleIdentifier = application.bundleIdentifier
        else {
            throw AdapterHostError.unavailable
        }

        let version = application.bundleURL
            .flatMap(Bundle.init(url:))?
            .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        try await adapter.begin(
            .init(
                targetBundleIdentifier: bundleIdentifier,
                targetProcessIdentifier: application.processIdentifier,
                targetApplicationVersion: version,
                actionID: configuration.actionID,
                configuration: configuration.configuration
            )
        )
        activeAdapter = adapter
        activeAction = configuration
        return adapter
    }

    private func adapterEvent(for gesture: DialGesture) -> DialAdapterEvent? {
        let timestamp = DispatchTime.now().uptimeNanoseconds
        return switch gesture {
        case let .rotation(delta, velocity):
            .rotation(delta: delta, velocity: velocity, isPressed: false, timestamp: timestamp)
        case let .pressRotation(delta, velocity):
            .rotation(delta: delta, velocity: velocity, isPressed: true, timestamp: timestamp)
        case .click:
            .click(timestamp: timestamp)
        case .doubleClick:
            .doubleClick(timestamp: timestamp)
        case let .pressingChanged(isPressed, followsClick):
            .pressingChanged(
                isPressed: isPressed,
                followsClick: followsClick,
                timestamp: timestamp
            )
        case .interactionEnded:
            .interactionEnded(timestamp: timestamp)
        case .cancelled:
            .cancelled(timestamp: timestamp)
        case .clickPending, .menuBegan, .menuChanged, .menuCommitted:
            nil
        }
    }

    private func apply(_ output: DialAdapterOutput, hapticsEnabled: Bool) {
        if let hostAction = output.hostAction {
            systemExecutor.perform(hostAction)
        }

        guard hapticsEnabled else { return }
        switch output.haptic {
        case .none:
            break
        case .detent, .confirmation:
            device.playSteppedHaptic()
        case .error:
            device.playSteppedHaptic(repetitions: 2)
        }
    }
}
