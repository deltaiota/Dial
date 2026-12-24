import AppKit
import DialAdapterKit
import Foundation

@MainActor
final class CommandDispatcher {
    private struct QueuedCommand {
        enum Payload {
            case keyboard(KeyChord)
            case adapter(AdapterClient, DialAction.AdapterConfiguration)
        }

        let payload: Payload
        let target: ActionTarget
        let cancellationGeneration: UInt
    }

    private let adapterProvider: @MainActor (String) -> AdapterClient?
    private let applicationProvider: @MainActor () -> ActionTarget?
    private let keyboardExecutor: @MainActor (KeyChord, pid_t) -> Bool
    private let adapterHostExecutor: @MainActor (DialAdapterHostAction, pid_t) -> Bool

    private var cancellationGeneration: UInt = 0
    private var commands: [QueuedCommand] = []
    private var nextCommandIndex = 0
    private var processingTask: Task<Void, Never>?

    convenience init() {
        self.init(
            adapterProvider: { identifier in
                AdapterRegistry.shared.adapters.first { $0.id == identifier }
            },
            applicationProvider: ActionTarget.frontmost,
            keyboardExecutor: { chord, processIdentifier in
                SystemKeyController.sendChord(
                    CGKeyCode(chord.keyCode),
                    modifiers: chord.modifiers,
                    post: { $0.postToPid(processIdentifier) }
                )
            },
            adapterHostExecutor: { action, processIdentifier in
                SystemKeyController.perform(
                    action,
                    targeting: processIdentifier,
                    event: .click(timestamp: DispatchTime.now().uptimeNanoseconds),
                    mode: .stepped
                )
            }
        )
    }

    init(
        adapterProvider: @escaping @MainActor (String) -> AdapterClient?,
        applicationProvider: @escaping @MainActor () -> ActionTarget?,
        keyboardExecutor: @escaping @MainActor (KeyChord, pid_t) -> Bool = { _, _ in false },
        adapterHostExecutor: @escaping @MainActor (DialAdapterHostAction, pid_t) -> Bool = { _, _ in false }
    ) {
        self.adapterProvider = adapterProvider
        self.applicationProvider = applicationProvider
        self.keyboardExecutor = keyboardExecutor
        self.adapterHostExecutor = adapterHostExecutor
    }

    func execute(_ action: DialAction, bundleIdentifier: String?) {
        guard action.isCommand,
              let application = applicationProvider(),
              application.bundleIdentifier == bundleIdentifier
        else { return }

        let payload: QueuedCommand.Payload
        switch action.kind {
        case let .keyboard(configuration):
            guard let chord = configuration.press else { return }
            payload = .keyboard(chord)
        case let .adapter(configuration):
            guard let adapter = adapterProvider(configuration.extensionBundleIdentifier) else { return }
            payload = .adapter(adapter, configuration)
        default:
            return
        }

        commands.append(.init(
            payload: payload,
            target: application,
            cancellationGeneration: cancellationGeneration
        ))
        startProcessingIfNeeded()
    }

    /// Discards commands that have not started and prevents an in-flight response from delivering host input.
    func cancel() {
        cancellationGeneration &+= 1
        guard nextCommandIndex < commands.endIndex else { return }
        commands.removeSubrange(nextCommandIndex...)
    }

    #if DEBUG
        func drain() async {
            await processingTask?.value
        }
    #endif

    private func startProcessingIfNeeded() {
        guard processingTask == nil else { return }
        processingTask = Task { [weak self] in
            await self?.processCommands()
        }
    }

    private func processCommands() async {
        while nextCommandIndex < commands.endIndex {
            let command = commands[nextCommandIndex]
            nextCommandIndex += 1
            guard isCurrent(command) else { continue }

            switch command.payload {
            case let .keyboard(chord):
                _ = keyboardExecutor(chord, command.target.processIdentifier)
            case let .adapter(adapter, configuration):
                guard let bundleIdentifier = command.target.bundleIdentifier,
                      adapterProvider(configuration.extensionBundleIdentifier) === adapter else { continue }
                if adapter.state != .ready { await adapter.connect() }
                guard isCurrent(command), adapterProvider(configuration.extensionBundleIdentifier) === adapter,
                      let metadata = adapter.metadata, metadata.identifier == configuration.adapterIdentifier,
                      metadata.actions.contains(where: { $0.id == configuration.actionID && $0.commandDismissal != nil })
                else { continue }
                let session = DialAdapterSession(
                    targetBundleIdentifier: bundleIdentifier,
                    targetProcessIdentifier: command.target.processIdentifier,
                    targetApplicationVersion: command.target.version,
                    actionID: configuration.actionID,
                    configuration: metadata.configurationValues(for: configuration.actionID, overrides: configuration.configuration)
                )
                let output = try? await adapter.executeCommand(session)
                guard isCurrent(command), let hostAction = output?.hostAction else { continue }
                _ = adapterHostExecutor(hostAction, command.target.processIdentifier)
            }
        }

        commands.removeAll(keepingCapacity: true)
        nextCommandIndex = 0
        processingTask = nil
    }

    private func isCurrent(_ command: QueuedCommand) -> Bool {
        command.cancellationGeneration == cancellationGeneration && applicationProvider() == command.target
    }
}
