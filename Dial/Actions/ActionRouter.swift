import Defaults
import DialAdapterKit
import Foundation
import Observation
import SFSafeSymbols
import TranslateKit

@MainActor
@Observable
final class ActionRouter {
    static let shared = ActionRouter()

    private var selection = ActionSelection()
    var actions: [DialAction] { selection.actions }
    var selectedIndex: Int { selection.index }
    var selectionPosition: Int { selection.position }
    var menuIsPresented: Bool { selection.menuIsPresented }
    private(set) var activeApplicationBundleIdentifier: String?
    private(set) var adapterReadout: ActionHUD?
    @ObservationIgnored private var lastAdapterGauge: (style: ActionGauge.Style, value: Float)?

    var currentAction: DialAction? { selection.current }

    @ObservationIgnored weak var presentation: DialMenuController?
    let profiles = ActionProfiles()
    private var frontmostIdentifier: String?
    private var needsResolution = false
    @ObservationIgnored private var menuFeedback = MenuDetentFeedback()
    @ObservationIgnored private var previousTap: (action: UUID, position: Int, saved: UUID?)?
    @ObservationIgnored private var secondary: DialAction?
    @ObservationIgnored private var outputAction: DialAction?
    @ObservationIgnored private var buttonDown = false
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
            guard let outputAction, let hud = ActionHUD.adapter(output, action: outputAction) else { return }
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
        if bundleIdentifier == activeApplicationBundleIdentifier, case .adapter = outputAction?.kind {
            adapterExecutor.endSession()
        }
        applyFrontmostApplication()
    }

    private func applyFrontmostApplication() {
        guard !keepsApplicationContext else { return }
        if activeApplicationBundleIdentifier != frontmostIdentifier {
            previousTap = nil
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
        buttonDown = pressed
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
        static let commands = [
            DialAction.customShortcut(name: String(localized: "Undo"), symbol: .arrowUturnBackward),
            DialAction.customShortcut(name: String(localized: "Save"), symbol: .squareAndArrowDown)
        ]
        private(set) var commandCount = 0
        var keepsMenuOpen: Bool { isTestingHUD && currentAction?.id == Self.commands.first?.id }
        var isTestingHUD: Bool { hudTestAdapter != nil }
        func disarmCommand() {
            guard isTestingHUD, Self.commands.contains(where: { $0.id == currentAction?.id }) else { return }
            presentation?.buttonChanged(pressed: false)
            pulse()
        }

        func setHUDTesting(_ enabled: Bool) {
            guard enabled != isTestingHUD else { return }
            cancelTurn(preserveGauge: false)
            hudTestAdapter = enabled ? HUDTestAdapter() : nil
            if let hudTestAdapter {
                selection.load(hudTestAdapter.actions)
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

    private func secondaryAction(followsTap: Bool) -> DialAction? {
        guard !followsTap, let action = currentAction, let id = action.secondaryActionID, id != action.id else { return nil }
        return actions.first { $0.id == id }
    }

    func pressedRotationMode(followsTap: Bool) -> DialRotationInputMode {
        if let secondary = secondaryAction(followsTap: followsTap) { return secondary.rotationInputMode(pressed: false) }
        return currentAction?.rotationInputMode(pressed: true) ?? .continuous
    }

    func handle(_ interaction: DialInteraction) {
        defer {
            if !buttonDown, needsResolution, turn.context == nil, !menuIsPresented { applyFrontmostApplication() }
        }
        switch interaction {
        case .switchAction:
            guard let currentAction else { return }
            previousTap = (currentAction.id, selection.position, profiles.storedSelection(for: activeApplicationBundleIdentifier))
            selection.advance()
            pauseForSelection()
            if self.currentAction?.id != currentAction.id { persistSelection() }
            showSelection()
        case .restoreAction:
            guard let previousTap else { return }
            self.previousTap = nil
            selection.restore(id: previousTap.action, position: previousTap.position)
            if !usesDebugActions { profiles.remember(previousTap.saved, for: activeApplicationBundleIdentifier) }
            showSelection()
        case .holdArmed:
            guard let currentAction, currentAction.inputDescriptions.contains(where: { $0.input == .click }),
                  currentAction.keyboardConfiguration.map({ $0.press != nil }) ?? true else { return }
            if currentAction.hapticsEnabled { pulse() }
            presentation?.showHUD(.symbol(currentAction.symbol, label: #tk("Release to run")))
        case .click:
            perform(.click)
        case let .rotation(delta, velocity):
            previousTap = nil
            perform(.rotation(delta: delta, velocity: velocity))
        case let .pressingChanged(pressed, followsTap):
            if pressed {
                secondary = secondaryAction(followsTap: followsTap)
                if let secondary {
                    presentation?.showHUD(.symbol(secondary.symbol, label: secondary.name))
                } else {
                    presentation?.showHUD(nil)
                }
            }
            if secondary == nil { perform(.pressingChanged(isPressed: pressed, followsClick: followsTap)) }
        case let .pressRotation(delta, velocity):
            let gesture: DialGesture = secondary == nil
                ? .pressRotation(delta: delta, velocity: velocity)
                : .rotation(delta: delta, velocity: velocity)
            perform(gesture, physicallyPressed: true)
        case .interactionEnded:
            perform(.interactionEnded)
            secondary = nil
            turn.finish()
        case .menuBegan:
            turn.finish()
            guard !actions.isEmpty, !menuIsPresented else { return }
            pauseForSelection()
            menuFeedback = MenuDetentFeedback()
            selection.beginMenu()
            #if DEBUG
                if isTestingHUD {
                    commandCount = 0
                    selection.appendCommands(Self.commands)
                }
            #endif
            presentation?.openMenu()
        case let .menuChanged(delta):
            guard menuIsPresented, actions.count > 1, delta != 0 else { return }
            selection.move(delta)
            if menuFeedback.shouldPulse(steps: delta, at: .now) { pulse() }
        case .menuCommitted, .menuDismissed:
            guard menuIsPresented else { return }
            var commit = interaction == .menuCommitted
            #if DEBUG
                if isTestingHUD {
                    if commit, Self.commands.contains(where: { $0.id == currentAction?.id }) {
                        commandCount += 1
                        pulse()
                        if keepsMenuOpen { return }
                        commit = false
                    }
                    selection.removeCommands(Self.commands.count)
                }
            #endif
            selection.finishMenu(commit: commit)
            if commit {
                if let outputAction, currentAction?.id != outputAction.id { stopOutput() }
                persistSelection()
                pulse()
            }
            presentation?.close()
            applyFrontmostApplication()
        case .cancelled:
            cancelTurn(preserveGauge: false)
        }
    }

    private func showSelection() {
        guard let currentAction else { return }
        presentation?.showHUD(.symbol(currentAction.symbol, label: currentAction.name))
    }

    private func pulse() {
        if Defaults[.globalHapticsEnabled] { device.playSteppedHaptic() }
    }

    private func perform(_ gesture: DialGesture, physicallyPressed: Bool = false) {
        guard let currentAction = secondary ?? currentAction else { return }
        if let rotation = gesture.rotation {
            _ = turn.update(pressed: physicallyPressed || rotation.isPressed) {
                if case .missionControl = currentAction.kind { return .appSwitcher }
                return .action
            }
            presentation?.rotationContinued()
        }
        guard !interruptedTurn else { return }
        if let outputAction, outputAction.id != currentAction.id { stopOutput() }
        outputAction = currentAction
        guard let transformedGesture = inputTransformer.transform(
            gesture,
            for: currentAction,
            actionsDirectionReversed: Defaults[.actionsDirectionReversed]
        ) else { return }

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

    private func pauseForSelection() {
        // Ending a provisional adapter session would reset e.g. Krita's current brush parameter.
        adapterExecutor.invalidateFeedback()
        adapterReadout = nil
        lastAdapterGauge = nil
        inputTransformer.reset()
        systemExecutor.cancelAll()
    }

    private func stopOutput(cancelled: Bool = false) {
        outputAction = nil
        inputTransformer.reset()
        systemExecutor.cancelAll()
        adapterExecutor.endSession(cancelled: cancelled)
    }

    func cancelTurn(preserveGauge: Bool) {
        turn.cancel()
        buttonDown = false
        interruptedTurn = false
        previousTap = nil
        secondary = nil
        if menuIsPresented {
            #if DEBUG
                if isTestingHUD { selection.removeCommands(Self.commands.count) }
            #endif
            selection.finishMenu(commit: false)
        }
        stopOutput(cancelled: true)
        if !preserveGauge || presentation?.rotationContinued() != true { presentation?.cancel() }
        applyFrontmostApplication()
    }

    func selectAction(id: UUID) {
        turn.finish()
        guard !menuIsPresented, let index = actions.firstIndex(where: { $0.id == id }) else { return }
        previousTap = nil
        presentation?.showHUD(nil)
        stopOutput()
        selection.select(index: index)
        persistSelection()
    }

    private var usesDebugActions: Bool {
        #if DEBUG
            isTestingHUD
        #else
            false
        #endif
    }

    private func persistSelection() {
        if !usesDebugActions, let id = currentAction?.id {
            profiles.remember(id, for: activeApplicationBundleIdentifier)
        }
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
        needsResolution = buttonDown || menuIsPresented || turn.context != nil
        guard !needsResolution else { return }
        let previousAction = currentAction
        let profile = profiles.profile(for: activeApplicationBundleIdentifier)
        let available = profile.availableActions(for: activeApplicationBundleIdentifier)
        presentation?.showHUD(nil)
        systemExecutor.cancelAll()
        systemExecutor.media.destination = profile.mediaDestination
        selection.load(available, selectedID: profiles.selectedID(for: activeApplicationBundleIdentifier))
        if currentAction != previousAction || outputAction?.id != currentAction?.id {
            outputAction = nil
            adapterExecutor.endSession()
            inputTransformer.reset()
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
