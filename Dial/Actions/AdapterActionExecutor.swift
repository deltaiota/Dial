import AppKit
import DialAdapterKit
import Foundation
import TranslateKit

@MainActor
final class AdapterActionExecutor {
    var outputHandler: ((DialAdapterOutput?, Bool) -> Void)?

    private let lookup: (String) -> AdapterClient?
    private let device: SurfaceDialDevice
    private var activeAdapter: AdapterClient?
    private var activeAction: DialAction.AdapterConfiguration?
    private let applicationProvider: @MainActor () -> ActionTarget?
    private var activeTarget: ActionTarget?
    private var operationTask: Task<Void, Never>?
    private var generation = 0
    private var feedbackGeneration = 0
    private var pendingRotation: PendingRotation?
    private var freeTurn: DialAction.AdapterConfiguration?

    private final class PendingRotation {
        let target: ActionTarget
        let action: DialAction.AdapterConfiguration
        var event: DialAdapterEvent

        init(_ event: DialAdapterEvent, target: ActionTarget, action: DialAction.AdapterConfiguration) {
            self.event = event
            self.target = target
            self.action = action
        }
    }

    init(
        device: SurfaceDialDevice = .shared,
        applicationProvider: @escaping @MainActor () -> ActionTarget? = ActionTarget.frontmost,
        lookup: @escaping (String) -> AdapterClient? = { id in AdapterRegistry.shared.adapters.first { $0.id == id } }
    ) {
        self.lookup = lookup
        self.applicationProvider = applicationProvider
        self.device = device
    }

    func perform(
        _ gesture: DialGesture,
        configuration: DialAction.AdapterConfiguration,
        hapticsEnabled: Bool
    ) {
        guard let target = applicationProvider() else {
            endSession(cancelled: true)
            return
        }
        switch gesture {
        case .rotation: freeTurn = configuration
        case .interactionEnded, .cancelled: freeTurn = nil
        default: break
        }
        let event = adapterEvent(for: gesture)
        let pending: PendingRotation?
        if configuration.rotationMode == .coalesced, case .rotation = event {
            if let pendingRotation, pendingRotation.target == target, pendingRotation.action == configuration,
               let merged = pendingRotation.event.mergingRotation(event) {
                pendingRotation.event = merged
                return
            }
            pending = PendingRotation(event, target: target, action: configuration)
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
                target: target,
                configuration: configuration,
                hapticsEnabled: hapticsEnabled,
                generation: generation,
                feedback: feedback
            )
        }
    }

    func finishTurn() {
        guard let freeTurn else { return }
        // Keep the boundary in the same queue as the edits, without closing the tool session.
        perform(.interactionEnded, configuration: freeTurn, hapticsEnabled: false)
    }

    /// Queued adapter events still need to finish (e.g. stop shuttle), but must not reopen the HUD.
    func invalidateFeedback() {
        feedbackGeneration &+= 1
        pendingRotation = nil
    }

    func endSession(cancelled: Bool = false) {
        freeTurn = nil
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
        activeTarget = nil
    }

    #if DEBUG
        func drain() async { await operationTask?.value }
    #endif

    private func execute(
        _ event: DialAdapterEvent,
        target: ActionTarget,
        configuration: DialAction.AdapterConfiguration,
        hapticsEnabled: Bool,
        generation: Int,
        feedback: Int
    ) async {
        do {
            guard target == applicationProvider() else { return }
            if case .interactionEnded = event, activeAction != configuration || activeTarget != target { return }
            guard let adapter = try await prepareAdapter(configuration, target: target, generation: generation),
                  generation == self.generation, target == applicationProvider() else { return }
            if let output = try await adapter.handle(event), generation == self.generation, target == applicationProvider() {
                if let command = output.hostAction {
                    guard CGPreflightPostEventAccess() else {
                        guard feedback == feedbackGeneration else { return }
                        outputHandler?(.init(displayValue: #tk("Unavailable"), displaySubtitle: AccessibilityPermission.current.name), false)
                        return
                    }
                    guard SystemKeyController.perform(
                        command, targeting: target.processIdentifier, event: event, mode: configuration.rotationMode
                    ) else { return }
                }
                if feedback == feedbackGeneration {
                    let allowsGaugePulse: Bool = if case .rotation = event, case .none = output.haptic {
                        hapticsEnabled
                    } else {
                        false
                    }
                    outputHandler?(output, allowsGaugePulse)
                }
                if hapticsEnabled, feedback == feedbackGeneration {
                    if case .detent = output.haptic, configuration.rotationMode == .stepped,
                       case let .rotation(delta, _, _, _) = event {
                        device.playDetent(steps: delta)
                    } else {
                        play(output.haptic)
                    }
                }
            }
        } catch {
            guard generation == self.generation else { return }
            self.generation &+= 1
            pendingRotation = nil
            await finish()
            guard feedback == feedbackGeneration, target == applicationProvider() else { return }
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

    private func prepareAdapter(
        _ configuration: DialAction.AdapterConfiguration, target: ActionTarget, generation: Int
    ) async throws -> AdapterClient? {
        guard let adapter = lookup(configuration.extensionBundleIdentifier), let bundleIdentifier = target.bundleIdentifier else {
            throw AdapterHostError.unavailable
        }
        if activeAction == configuration, activeTarget == target, activeAdapter === adapter, adapter.state == .ready {
            return adapter
        }

        await finish()
        guard generation == self.generation, target == applicationProvider() else { return nil }
        if adapter.state != .ready { await adapter.connect() }
        guard generation == self.generation, target == applicationProvider(),
              lookup(configuration.extensionBundleIdentifier) === adapter else { return nil }
        guard let metadata = adapter.metadata, metadata.identifier == configuration.adapterIdentifier,
              metadata.actions.contains(where: { $0.id == configuration.actionID && $0.commandDismissal == nil }) else {
            throw AdapterHostError.unavailable
        }
        try await adapter.begin(
            .init(
                targetBundleIdentifier: bundleIdentifier,
                targetProcessIdentifier: target.processIdentifier,
                targetApplicationVersion: target.version,
                actionID: configuration.actionID,
                configuration: metadata.configurationValues(for: configuration.actionID, overrides: configuration.configuration)
            )
        )
        activeAdapter = adapter
        activeAction = configuration
        activeTarget = target
        return adapter
    }

    private func adapterEvent(for gesture: DialGesture) -> DialAdapterEvent {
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
