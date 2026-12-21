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
    @ObservationIgnored private var lastAdapterGauge: (style: ActionGauge.Style, value: Float)?

    var currentAction: DialAction? {
        actions.indices.contains(selectedIndex) ? actions[selectedIndex] : nil
    }

    @ObservationIgnored weak var presentation: DialMenuController?
    let profiles = ActionProfiles()
    private var frontmostIdentifier: String?
    private var needsResolution = false
    @ObservationIgnored private var menuFeedback = MenuDetentFeedback()
    @ObservationIgnored private var menuStartPosition = 0
    private enum TurnOwner { case action, appSwitcher }
    @ObservationIgnored private var interruptedTurn = false
    @ObservationIgnored private lazy var turn = RotationSession<TurnOwner> { [weak self] _ in
        self?.systemExecutor.finishTurn()
        self?.interruptedTurn = false
        self?.applyFrontmostApplication()
    }

    /// Only the menu and the app switcher may consume input after a focus change.
    var keepsApplicationContext: Bool { menuIsPresented || turn.context == .appSwitcher }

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
        self.adapterExecutor = AdapterActionExecutor(device: device)
        systemExecutor.onHUDChange = { [weak self] hud in
            self?.presentation?.showHUD(hud)
        }
        adapterExecutor.outputHandler = { [weak self] output, allowsGaugePulse in
            guard let self else { return }
            guard let output else {
                self.adapterReadout = nil
                self.lastAdapterGauge = nil
                return
            }
            guard let currentAction, let hud = ActionHUD.adapter(output, action: currentAction) else { return }
            if case .readout = hud { self.adapterReadout = hud } else { self.adapterReadout = nil }
            if case let .gauge(gauge) = hud {
                let previous = lastAdapterGauge?.style == gauge.style ? lastAdapterGauge?.value : nil
                self.lastAdapterGauge = (gauge.style, gauge.value)
                if allowsGaugePulse, gauge.reachedDetent(from: previous) { self.device.playSteppedHaptic() }
            }
            presentation?.showHUD(hud)
        }
        reloadActions()
    }

    func applicationDidChange(to bundleIdentifier: String?) {
        frontmostIdentifier = bundleIdentifier
        if turn.context == .action {
            guard !interruptedTurn else { return }
            interruptedTurn = true
            inputTransformer.reset()
            adapterExecutor.endSession(cancelled: true)
            systemExecutor.cancelAll()
            presentation?.showHUD(nil)
            return
        }
        if bundleIdentifier == activeApplicationBundleIdentifier, case .adapter = currentAction?.kind {
            adapterExecutor.endSession()
        }
        applyFrontmostApplication()
    }

    private func applyFrontmostApplication() {
        guard !keepsApplicationContext else { return }
        if activeApplicationBundleIdentifier != frontmostIdentifier {
            adapterExecutor.endSession()
            inputTransformer.reset()
            activeApplicationBundleIdentifier = frontmostIdentifier
        } else if !needsResolution {
            return
        }
        resolveActions()
    }

    func buttonChanged(pressed: Bool) {
        if pressed { turn.finish() }
        systemExecutor.media.finishTurn()
        presentation?.buttonChanged(pressed: pressed)
    }

    func updateProfile(_ profile: ActionProfile, for identifier: String?) {
        profiles.save(profile, for: identifier)
        if profiles.profileID(for: activeApplicationBundleIdentifier) == identifier { resolveActions() }
    }

    func removeProfile(for identifier: String) {
        profiles.remove(identifier)
        if activeApplicationBundleIdentifier == identifier { resolveActions() }
    }

    #if DEBUG
        private var hudTestAdapter: HUDTestAdapter?
        var isTestingHUD: Bool { hudTestAdapter != nil }

        func setHUDTesting(_ enabled: Bool) {
            guard enabled != isTestingHUD else { return }
            turn.finish()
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
            await systemExecutor.volume.drain()
            systemExecutor.brightness.finishTurn()
            await systemExecutor.brightness.drain()
            await systemExecutor.media.drain()
            await adapterExecutor.drain()
        }
    #endif

    func handle(_ gesture: DialGesture) {
        if let rotation = gesture.rotation {
            _ = turn.update(pressed: rotation.isPressed) {
                if case .missionControl = currentAction?.kind { return .appSwitcher }
                return .action
            }
            guard !interruptedTurn else { return }
            presentation?.rotationContinued()
        }
        defer {
            switch gesture {
            case .interactionEnded: turn.finish()
            case .menuCommitted: applyFrontmostApplication()
            default: break
            }
        }
        switch gesture {
        case .menuBegan:
            turn.finish()
            guard !actions.isEmpty else { return }
            inputTransformer.reset()
            menuFeedback = MenuDetentFeedback()
            menuStartPosition = selectionPosition
            adapterExecutor.endSession()
            systemExecutor.cancelAll()
            menuIsPresented = true
            presentation?.openMenu()
        case let .menuChanged(delta):
            selectRelative(delta)
        case .menuCommitted:
            guard menuIsPresented else { return }
            persistSelection()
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
            cancelTurn(preserveGauge: false)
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

    func cancelTurn(preserveGauge: Bool) {
        turn.cancel()
        interruptedTurn = false
        if menuIsPresented, !actions.isEmpty {
            selectionPosition = menuStartPosition
            selectedIndex = (selectionPosition % actions.count + actions.count) % actions.count
        }
        inputTransformer.reset()
        menuIsPresented = false
        systemExecutor.cancelAll()
        adapterExecutor.endSession(cancelled: true)
        if !preserveGauge || presentation?.rotationContinued() != true { presentation?.cancel() }
        applyFrontmostApplication()
    }

    func selectAction(id: UUID) {
        turn.finish()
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
        if let id = currentAction?.id { profiles.remember(id, for: activeApplicationBundleIdentifier) }
    }

    func reloadActions() {
        profiles.refreshActions(using: refreshedCatalog)
        resolveActions()
    }

    private func refreshedCatalog(_ storedCatalog: [DialAction]) -> [DialAction] {
        var catalog = SystemActionCatalog.refreshingLocalizedText(in: storedCatalog)
        for index in catalog.indices {
            guard case var .adapter(config) = catalog[index].kind,
                  let metadata = AdapterRegistry.shared.adapters.first(where: { $0.id == config.extensionBundleIdentifier })?.metadata,
                  metadata.identifier == config.adapterIdentifier,
                  let definition = metadata.actions.first(where: { $0.id == config.actionID }) else { continue }
            config.rotationMode = definition.rotationMode
            config.clickPolicy = definition.clickPolicy
            config.configuration = metadata.configurationValues(for: config.actionID, overrides: config.configuration)
            catalog[index].kind = .adapter(config)
            catalog[index].name = definition.name
            catalog[index].inputDescriptions = definition.inputDescriptions
        }
        return catalog
    }

    private func resolveActions() {
        #if DEBUG
            guard !isTestingHUD else { return }
        #endif
        needsResolution = menuIsPresented || turn.context != nil
        guard !needsResolution else { return }
        let previousAction = currentAction
        let profile = profiles.profile(for: activeApplicationBundleIdentifier)
        let available = profile.availableActions(for: activeApplicationBundleIdentifier)
        presentation?.showHUD(nil)
        systemExecutor.cancelAll()
        systemExecutor.media.destination = profile.mediaDestination
        actions = available
        restoreSelection()
        if case .adapter = previousAction?.kind, currentAction != previousAction { adapterExecutor.endSession() }
        if currentAction != previousAction { inputTransformer.reset() }
    }

    private func restoreSelection() {
        let id = profiles.selectedID(for: activeApplicationBundleIdentifier)
        selectedIndex = actions.firstIndex { $0.id == id } ?? 0
        selectionPosition = selectedIndex
    }

    private func selectRelative(_ delta: Int) {
        guard menuIsPresented, !actions.isEmpty, delta != 0 else { return }
        selectionPosition += delta
        selectedIndex = (selectedIndex + delta % actions.count + actions.count) % actions.count
        if menuFeedback.shouldPulse(steps: delta, at: .now), Defaults[.globalHapticsEnabled] {
            device.playSteppedHaptic()
        }
    }

    func setStepsPerRotation(_ steps: Double) {
        inputTransformer = ActionInputTransformer(stepsPerRotation: steps)
    }
}

struct MenuDetentFeedback {
    private var previousStep: ContinuousClock.Instant?

    mutating func shouldPulse(steps: Int, at now: ContinuousClock.Instant) -> Bool {
        // Track the last crossing, not the last pulse: a fast sweep must stay quiet until it slows down.
        defer { previousStep = now }
        guard steps == 1 || steps == -1 else { return false }
        guard let previousStep else { return true }
        return now - previousStep >= .milliseconds(150)
    }
}

@MainActor
extension DialAction {
    var isInstalled: Bool {
        guard case let .adapter(configuration) = kind else { return true }
        return AdapterRegistry.shared.adapters.contains { adapter in
            adapter.id == configuration.extensionBundleIdentifier && adapter.metadata?.identifier == configuration.adapterIdentifier &&
                adapter.metadata?.actions.contains(where: { $0.id == configuration.actionID }) == true
        }
    }
}
