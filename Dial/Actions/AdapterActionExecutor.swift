import AppKit
import DialAdapterKit
import Foundation
import TranslateKit

@MainActor
final class AdapterActionExecutor {
    var outputHandler: ((DialAdapterOutput?, Bool) -> Void)?

    private let registry: AdapterRegistry
    private let systemExecutor: SystemActionExecutor
    private let device: SurfaceDialDevice
    private var activeAdapter: AdapterClient?
    private var activeAction: DialAction.AdapterConfiguration?
    private var targetPID: pid_t?
    private var operationTask: Task<Void, Never>?
    private var generation = 0
    private var feedbackGeneration = 0
    private var pendingRotation: PendingRotation?

    private final class PendingRotation {
        var event: DialAdapterEvent
        init(_ event: DialAdapterEvent) { self.event = event }
    }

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
        guard let event = adapterEvent(for: gesture) else { return }
        let pending: PendingRotation?
        if configuration.rotationMode == .coalesced, case .rotation = event {
            if let pendingRotation, let merged = pendingRotation.event.mergingRotation(event) {
                pendingRotation.event = merged
                return
            }
            pending = PendingRotation(event)
        } else {
            pending = nil
        }
        pendingRotation = pending
        let previousTask = operationTask
        let generation = generation
        let feedback = feedbackGeneration
        operationTask = Task { [weak self] in
            await previousTask?.value
            guard let self, self.generation == generation else { return }
            if pendingRotation === pending { pendingRotation = nil }
            await execute(
                pending?.event ?? event,
                configuration: configuration,
                hapticsEnabled: hapticsEnabled,
                generation: generation,
                feedback: feedback
            )
        }
    }

    /// Queued adapter events still need to finish (e.g. stop shuttle), but must not reopen the HUD.
    func invalidateFeedback() {
        feedbackGeneration &+= 1
        pendingRotation = nil
    }

    func endSession(cancelled: Bool = false) {
        invalidateFeedback()
        generation &+= 1
        outputHandler?(nil, false)
        guard activeAdapter != nil || operationTask != nil else { return }
        let previousTask = operationTask
        operationTask = Task { [weak self] in
            await previousTask?.value
            guard let self else { return }
            if cancelled {
                _ = try? await activeAdapter?.handle(.cancelled(timestamp: DispatchTime.now().uptimeNanoseconds))
            }
            await finish()
        }
    }

    private func finish() async {
        await activeAdapter?.end()
        activeAdapter = nil
        activeAction = nil
        targetPID = nil
    }

    #if DEBUG
        func drain() async { await operationTask?.value }
    #endif

    private func execute(
        _ event: DialAdapterEvent,
        configuration: DialAction.AdapterConfiguration,
        hapticsEnabled: Bool,
        generation: Int,
        feedback: Int
    ) async {
        do {
            let adapter = try await prepareAdapter(configuration)
            guard generation == self.generation else { return }
            if let output = try await adapter.handle(event), generation == self.generation {
                if let command = output.hostAction {
                    guard let targetPID, NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID else { return }
                    let result = await systemExecutor.perform(command, targeting: targetPID) { [weak self] in
                        self?.generation == generation && NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID
                    }
                    guard generation == self.generation else { return }
                    switch result {
                    case .dispatched: break
                    case .cancelled: return
                    case .disabled, .failed, .needsAccess:
                        guard feedback == feedbackGeneration else { return }
                        let subtitle = result == .needsAccess ? #tk("Accessibility access") : output.symbolOverride?.name
                        outputHandler?(.init(displayValue: #tk("Unavailable"), displaySubtitle: subtitle), false)
                        return
                    }
                }
                if feedback == feedbackGeneration {
                    let allowsGaugePulse: Bool = if case .rotation = event, case .none = output.haptic {
                        hapticsEnabled
                    } else {
                        false
                    }
                    outputHandler?(output, allowsGaugePulse)
                }
                if hapticsEnabled, feedback == feedbackGeneration { play(output.haptic) }
            }
        } catch {
            guard generation == self.generation else { return }
            self.generation &+= 1
            pendingRotation = nil
            await finish()
            guard feedback == feedbackGeneration else { return }
            outputHandler?(
                .init(
                    displayValue: #tk("Unavailable"),
                    displaySubtitle: error.localizedDescription,
                    haptic: .error
                ), false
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

        await finish()
        guard let adapter = registry.adapters.first(where: { $0.id == configuration.extensionBundleIdentifier }),
              let metadata = adapter.metadata, metadata.identifier == configuration.adapterIdentifier,
              metadata.actions.contains(where: { $0.id == configuration.actionID }),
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
                configuration: metadata.configurationValues(for: configuration.actionID, overrides: configuration.configuration)
            )
        )
        activeAdapter = adapter
        activeAction = configuration
        targetPID = application.processIdentifier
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

    private func play(_ haptic: DialAdapterOutput.Haptic) {
        switch haptic {
        case .none:
            break
        case .detent, .confirmation:
            device.playSteppedHaptic()
        case .error:
            device.playSteppedHaptic(repetitions: 2)
        }
    }
}

extension DialAdapterEvent {
    func mergingRotation(_ newer: Self) -> Self? {
        guard case let .rotation(delta, _, pressed, _) = self,
              case let .rotation(next, velocity, nextPressed, time) = newer,
              pressed == nextPressed, delta.signum() == next.signum() else { return nil }
        let (sum, overflow) = delta.addingReportingOverflow(next)
        guard !overflow else { return nil }
        return .rotation(delta: sum, velocity: velocity, isPressed: pressed, timestamp: time)
    }
}
