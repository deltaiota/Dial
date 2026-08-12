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
    private(set) var adapterDisplayValue: String?
    private(set) var adapterDisplaySubtitle: String?

    var currentAction: DialAction? {
        actions.indices.contains(selectedIndex) ? actions[selectedIndex] : nil
    }

    private let systemExecutor: SystemActionExecutor
    private let adapterExecutor: AdapterActionExecutor
    private let device: SurfaceDialDevice
    private var inputTransformer = ActionInputTransformer()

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
        adapterExecutor.outputHandler = { [weak self] output in
            self?.adapterDisplayValue = output?.displayValue
            self?.adapterDisplaySubtitle = output?.displaySubtitle
        }
        reloadActions()
    }

    func applicationDidChange(to bundleIdentifier: String?) {
        adapterExecutor.endSession()
        activeApplicationBundleIdentifier = bundleIdentifier
        reloadActions()
    }

    func handle(_ gesture: DialGesture) {
        switch gesture {
        case .menuBegan:
            inputTransformer.reset()
            systemExecutor.cancelAll()
            device.configureRotationFeedback(.none)
            menuIsPresented = true
        case let .menuChanged(delta):
            selectRelative(delta)
        case .menuCommitted:
            menuIsPresented = false
            synchronizeRotationFeedback()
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
            synchronizeRotationFeedback()
            systemExecutor.cancelAll()
            adapterExecutor.cancel()
        default:
            guard let currentAction,
                  let transformedGesture = inputTransformer.transform(
                      gesture,
                      for: currentAction,
                      actionsDirectionReversed: Defaults[.actionsDirectionReversed],
                      steppedRotationStepsPerRotation: steppedRotationStepsPerRotation
                  )
            else { return }

            let hapticsEnabled = ActionInputResolver.hapticsEnabled(
                globalEnabled: Defaults[.globalHapticsEnabled],
                actionEnabled: currentAction.hapticsEnabled
            )
            let feedback = hapticsEnabled ? automaticRotationFeedback(for: currentAction) : .none
            device.configureRotationFeedback(feedback)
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
        adapterExecutor.endSession()
        systemExecutor.cancelAll()
        inputTransformer.reset()
        let count = actions.count
        let direct = index - selectedIndex
        let forward = direct >= 0 ? direct : direct + count
        let backward = direct <= 0 ? direct : direct - count
        selectionPosition += abs(forward) <= abs(backward) ? forward : backward
        selectedIndex = index
        Defaults[.currentActionID] = id
        synchronizeRotationFeedback()
    }

    func reloadActions() {
        systemExecutor.cancelAll()
        let storedCatalog = Defaults[.systemActions]
        let catalog = SystemActionCatalog.refreshingBuiltinInputDescriptions(in: storedCatalog)
        if catalog != storedCatalog {
            Defaults[.systemActions] = catalog
        }
        let configuredIDs = activeApplicationBundleIdentifier
            .flatMap { Defaults[.applicationActionIDs][$0] }
            ?? Defaults[.activeActionIDs]
        actions = configuredIDs.compactMap { id in
            catalog.first(where: { $0.id == id })
        }
        .filter(isActionAvailable)

        if let currentID = Defaults[.currentActionID],
           let index = actions.firstIndex(where: { $0.id == currentID }) {
            selectedIndex = index
        } else {
            selectedIndex = 0
            Defaults[.currentActionID] = actions.first?.id
        }
        selectionPosition = selectedIndex
        inputTransformer.reset()
        synchronizeRotationFeedback()
    }

    private func selectRelative(_ delta: Int) {
        guard !actions.isEmpty, delta != 0 else { return }
        adapterExecutor.endSession()
        systemExecutor.cancelAll()
        inputTransformer.reset()
        let steps = delta
        selectionPosition += steps
        selectedIndex = (selectedIndex + steps % actions.count + actions.count) % actions.count
        Defaults[.currentActionID] = actions[selectedIndex].id
        if Defaults[.globalHapticsEnabled] {
            device.playSteppedHaptic()
        }
    }

    func refreshRotationFeedback() {
        synchronizeRotationFeedback()
    }

    private func effectiveRotationFeedback(for action: DialAction) -> DialRotationFeedback {
        guard ActionInputResolver.hapticsEnabled(
            globalEnabled: Defaults[.globalHapticsEnabled],
            actionEnabled: action.hapticsEnabled
        ) else { return .none }
        return automaticRotationFeedback(for: action)
    }

    private func automaticRotationFeedback(for action: DialAction) -> DialRotationFeedback {
        if case .adapter = action.kind { return .none }
        if case .none = action.kind { return .none }
        return switch action.rotationInputMode {
        case .continuous:
            .continuous
        case .stepped:
            .stepped(
                stepsPerRotation: SteppedRotationConfiguration.effectiveStepsPerRotation(
                    configuredSteps: steppedRotationStepsPerRotation,
                    sensitivity: action.effectiveSensitivity
                )
            )
        }
    }

    private var steppedRotationStepsPerRotation: Int {
        SteppedRotationConfiguration.normalizedStepsPerRotation(
            Defaults[.steppedActionStepsPerRotation]
        )
    }

    private func synchronizeRotationFeedback() {
        if menuIsPresented {
            device.configureRotationFeedback(.none)
            return
        }
        guard let currentAction else {
            device.configureRotationFeedback(.none)
            return
        }
        device.configureRotationFeedback(effectiveRotationFeedback(for: currentAction))
    }

    private func isActionAvailable(_ action: DialAction) -> Bool {
        guard action.isCompatible(with: activeApplicationBundleIdentifier) else { return false }
        guard case let .adapter(configuration) = action.kind else { return true }
        return AdapterRegistry.shared.adapters.contains { adapter in
            adapter.id == configuration.extensionBundleIdentifier && adapter.metadata != nil
        }
    }
}
