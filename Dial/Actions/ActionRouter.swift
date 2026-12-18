import Defaults
import DialAdapterKit
import Foundation
import Observation

@MainActor
@Observable
final class ActionRouter {
    static let shared = ActionRouter()

    private(set) var actions: [DialAction] = []
    private(set) var selectedIndex = 0
    private(set) var selectionPosition = 0
    private(set) var menuIsPresented = false
    private(set) var activeApplicationBundleIdentifier: String?
    private(set) var adapterReadout: ActionHUD?

    var currentAction: DialAction? {
        actions.indices.contains(selectedIndex) ? actions[selectedIndex] : nil
    }

    @ObservationIgnored weak var presentation: DialMenuController?
    private let systemExecutor: SystemActionExecutor
    private let adapterExecutor: AdapterActionExecutor
    private let device: SurfaceDialDevice
    private var inputTransformer = ActionInputTransformer(stepsPerRotation: Defaults[.steppedActionStepsPerRotation])

    init(
        systemExecutor: SystemActionExecutor? = nil,
        device: SurfaceDialDevice = .shared
    ) {
        let systemExecutor = systemExecutor ?? SystemActionExecutor(device: device)
        self.systemExecutor = systemExecutor
        self.device = device
        self.adapterExecutor = AdapterActionExecutor(
            systemExecutor: systemExecutor,
            device: device
        )
        systemExecutor.onHUDChange = { [weak self] hud in
            self?.presentation?.showHUD(hud)
        }
        adapterExecutor.outputHandler = { [weak self] output in
            guard let self else { return }
            guard let output else {
                self.adapterReadout = nil
                return
            }
            guard let currentAction, let hud = ActionHUD.adapter(output, action: currentAction) else { return }
            if case .readout = hud { self.adapterReadout = hud } else { self.adapterReadout = nil }
            presentation?.showHUD(hud)
        }
        reloadActions()
    }

    func applicationDidChange(to bundleIdentifier: String?) {
        adapterExecutor.endSession()
        activeApplicationBundleIdentifier = bundleIdentifier
        reloadActions()
    }

    func buttonChanged(pressed: Bool) {
        systemExecutor.media.finishTurn()
        presentation?.buttonChanged(pressed: pressed)
    }

    func mediaDestinationChanged() {
        guard case .media = currentAction?.kind else { return }
        systemExecutor.media.cancel()
        inputTransformer.reset()
        presentation?.showHUD(nil)
    }

    #if DEBUG
        private var hudTestAdapter: HUDTestAdapter?
        var isTestingHUD: Bool { hudTestAdapter != nil }

        func setHUDTesting(_ enabled: Bool) {
            guard enabled != isTestingHUD else { return }
            hudTestAdapter = enabled ? HUDTestAdapter() : nil
            if let hudTestAdapter {
                actions = hudTestAdapter.actions
                selectedIndex = 0
                selectionPosition = 0
            } else {
                reloadActions()
            }
        }

        func finishReplay() async {
            systemExecutor.media.finishTurn()
            await systemExecutor.media.drain()
            await adapterExecutor.drain()
        }
    #endif

    func handle(_ gesture: DialGesture) {
        switch gesture {
        case .menuBegan:
            inputTransformer.reset()
            adapterExecutor.invalidateFeedback()
            systemExecutor.cancelAll()
            menuIsPresented = true
            presentation?.openMenu()
        case let .menuChanged(delta):
            selectRelative(delta)
        case .menuCommitted:
            menuIsPresented = false
            presentation?.close()
        case .clickPending:
            guard let currentAction,
                  ActionInputResolver.hapticsEnabled(
                      globalEnabled: Defaults[.globalHapticsEnabled],
                      actionEnabled: currentAction.hapticsEnabled
                  )
            else { return }
            device.playSteppedHaptic()
        case .cancelled:
            inputTransformer.reset()
            menuIsPresented = false
            systemExecutor.cancelAll()
            adapterExecutor.endSession(cancelled: true)
            presentation?.cancel()
        default:
            guard let currentAction,
                  let transformedGesture = inputTransformer.transform(
                      gesture,
                      for: currentAction,
                      actionsDirectionReversed: Defaults[.actionsDirectionReversed]
                  )
            else { return }

            let hapticsEnabled = ActionInputResolver.hapticsEnabled(
                globalEnabled: Defaults[.globalHapticsEnabled],
                actionEnabled: currentAction.hapticsEnabled
            )
            #if DEBUG
                if let hudTestAdapter {
                    if let output = hudTestAdapter.performOutput(transformedGesture, for: currentAction) {
                        presentation?.showHUD(output.hud)
                        if hapticsEnabled, case .detent = output.haptic {
                            device.playSteppedHaptic()
                        }
                    }
                    return
                }
            #endif
            switch currentAction.kind {
            case let .adapter(configuration):
                adapterExecutor.perform(
                    transformedGesture,
                    configuration: configuration,
                    hapticsEnabled: hapticsEnabled
                )
            default:
                systemExecutor.perform(
                    transformedGesture,
                    for: currentAction,
                    hapticsEnabled: hapticsEnabled
                )
            }
        }
    }

    func selectAction(id: UUID) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        presentation?.showHUD(nil)
        adapterExecutor.endSession()
        systemExecutor.cancelAll()
        inputTransformer.reset()
        selectionPosition = DialRingLayout.nearestPosition(index: index, count: actions.count, relativeTo: selectionPosition)
        selectedIndex = index
        persistSelection()
    }

    private func persistSelection() {
        #if DEBUG
            guard !isTestingHUD else { return }
        #endif
        Defaults[.currentActionID] = currentAction?.id
    }

    func reloadActions() {
        #if DEBUG
            guard !isTestingHUD else { return }
        #endif
        let previousAction = currentAction
        presentation?.showHUD(nil)
        systemExecutor.cancelAll()
        let storedCatalog = Defaults[.systemActions]
        var catalog = SystemActionCatalog.refreshingBuiltinInputDescriptions(in: storedCatalog)
        for index in catalog.indices {
            guard case var .adapter(config) = catalog[index].kind,
                  let metadata = AdapterRegistry.shared.adapters.first(where: { $0.id == config.extensionBundleIdentifier })?.metadata,
                  metadata.identifier == config.adapterIdentifier,
                  let definition = metadata.actions.first(where: { $0.id == config.actionID }) else { continue }
            config.rotationMode = definition.rotationMode
            config.clickPolicy = definition.clickPolicy
            config.configuration = metadata.configurationValues(for: config.actionID, overrides: config.configuration)
            catalog[index].kind = .adapter(config)
            catalog[index].inputDescriptions = definition.inputDescriptions
        }
        if catalog != storedCatalog {
            Defaults[.systemActions] = catalog
        }
        let configuredIDs = activeApplicationBundleIdentifier
            .flatMap { Defaults[.applicationActionIDs][$0] }
            ?? Defaults[.activeActionIDs]
        var available: [DialAction] = []
        available.reserveCapacity(min(configuredIDs.count, DialRingLayout.capacity))
        for id in configuredIDs {
            guard let action = catalog.first(where: { $0.id == id }), isActionAvailable(action) else { continue }
            available.append(action)
            if available.count == DialRingLayout.capacity { break }
        }
        actions = available

        if let currentID = Defaults[.currentActionID],
           let index = actions.firstIndex(where: { $0.id == currentID }) {
            selectedIndex = index
        } else {
            selectedIndex = 0
            Defaults[.currentActionID] = actions.first?.id
        }
        selectionPosition = selectedIndex
        if case .adapter = previousAction?.kind, currentAction != previousAction { adapterExecutor.endSession() }
        // Command-Tab changes the frontmost app at each step, not the ongoing turn.
        if currentAction != previousAction || currentAction?.rotationInputMode(pressed: false) != .stepped {
            inputTransformer.reset()
        }
    }

    private func selectRelative(_ delta: Int) {
        guard !actions.isEmpty, delta != 0 else { return }
        adapterExecutor.endSession()
        systemExecutor.cancelAll()
        inputTransformer.reset()
        let steps = delta
        selectionPosition += steps
        selectedIndex = (selectedIndex + steps % actions.count + actions.count) % actions.count
        persistSelection()
        if Defaults[.globalHapticsEnabled] {
            device.playSteppedHaptic()
        }
    }

    func setStepsPerRotation(_ steps: Double) {
        inputTransformer = ActionInputTransformer(stepsPerRotation: steps)
    }

    private func isActionAvailable(_ action: DialAction) -> Bool {
        guard action.isCompatible(with: activeApplicationBundleIdentifier) else { return false }
        guard case let .adapter(configuration) = action.kind else { return true }
        return AdapterRegistry.shared.adapters.contains { adapter in
            adapter.id == configuration.extensionBundleIdentifier && adapter.metadata?.identifier == configuration.adapterIdentifier &&
                adapter.metadata?.actions.contains(where: { $0.id == configuration.actionID }) == true
        }
    }
}
