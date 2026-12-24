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

    private(set) var selection = ActionSelection()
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
    private enum ToolContext: Hashable {
        case application(String?)
        case debug
    }

    @ObservationIgnored private var previousTools: [ToolContext: UUID] = [:]
    private var toolContext: ToolContext {
        usesDebugActions ? .debug : .application(activeApplicationBundleIdentifier)
    }

    @ObservationIgnored private var secondary: DialAction?
    @ObservationIgnored private var outputAction: DialAction?
    @ObservationIgnored private var buttonDown = false
    private enum TurnOwner { case action, appSwitcher }
    @ObservationIgnored private var interruptedTurn = false
    @ObservationIgnored private lazy var turn = RotationSession<TurnOwner> { [weak self] _ in
        self?.systemExecutor.finishTurn()
        self?.adapterExecutor.finishTurn()
        self?.presentation?.settleDetent()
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
        dispatcher.cancel()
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
        previousTools[.application(identifier)] = nil
        if activeApplicationBundleIdentifier == identifier { resolveActions() }
    }

    private let dispatcher = CommandDispatcher()
    var keepsMenuOpen: Bool { currentAction?.commandDismissal == .keepOpen }

    #if DEBUG
        private var hudTestAdapter: HUDTestAdapter?
        static let commands = [
            DialAction.customShortcut(name: String(localized: "Undo"), symbol: .arrowUturnBackward),
            DialAction.customShortcut(name: String(localized: "Save"), symbol: .squareAndArrowDown)
        ]
        private(set) var commandCount = 0

        var isTestingHUD: Bool { hudTestAdapter != nil }

        func setHUDTesting(_ enabled: Bool) {
            guard enabled != isTestingHUD else { return }
            cancelTurn(preserveGauge: false)
            hudTestAdapter = enabled ? HUDTestAdapter() : nil
            previousTools[.debug] = nil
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
        return actions.first { $0.id == id && !$0.isCommand }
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
        case .previousAction:
            guard let previous = previousTools[toolContext], selectAction(id: previous), let currentAction else { return }
            presentation?.showHUD(.symbol(currentAction.symbol, label: currentAction.name))
            pulse()
        case .holdArmed:
            guard let currentAction, currentAction.inputDescriptions.contains(where: { $0.input == .click }),
                  currentAction.keyboardConfiguration.map({ $0.press != nil }) ?? true else { return }
            if currentAction.hapticsEnabled { pulse() }
            presentation?.showHUD(.symbol(currentAction.symbol, label: #tk("Release to run")))
        case .click:
            perform(.click)
        case let .rotation(delta, velocity):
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
            selection.beginMenu()
            #if DEBUG
                if isTestingHUD {
                    commandCount = 0
                    selection.appendCommands(Self.commands.enumerated().map { i, command in var item = command; item.commandDismissal = i == 0 ? .keepOpen : .dismiss; return item })
                }
            #endif
            presentation?.openMenu()
        case let .menuChanged(delta):
            guard menuIsPresented, actions.count > 1, delta != 0 else { return }
            selection.move(delta)
            if Defaults[.globalHapticsEnabled] { device.playDetent(steps: delta) }
        case .menuDismissArmed:
            guard menuIsPresented else { return }
            presentation?.armMenuDismissal()
            pulse()
        case .menuCommitted, .menuDismissed:
            guard menuIsPresented else { return }
            let closingSelection = selection
            var commit = interaction == .menuCommitted
            if commit, let command = currentAction, command.isCommand {
                if !usesDebugActions { dispatcher.execute(command, bundleIdentifier: activeApplicationBundleIdentifier) }
                #if DEBUG
                    if isTestingHUD { commandCount += 1 }
                #endif
                if command.hapticsEnabled { pulse() }
                if keepsMenuOpen { return }
                commit = false
            }
            #if DEBUG
                if isTestingHUD { selection.removeCommands(Self.commands.count) }
            #endif
            let origin = selection.finishMenu(commit: commit)
            if commit {
                if let outputAction, currentAction?.id != outputAction.id { stopOutput() }
                persistSelection(replacing: origin)
                pulse()
            }
            presentation?.closeMenu(showing: closingSelection)
            applyFrontmostApplication()
        case .cancelled:
            cancelTurn(preserveGauge: false)
        }
    }

    private func pulse() {
        if Defaults[.globalHapticsEnabled] { device.playSteppedHaptic() }
    }

    private func perform(_ gesture: DialGesture, physicallyPressed: Bool = false) {
        guard let currentAction = secondary ?? currentAction, !currentAction.isCommand else { return }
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
        let transformed = inputTransformer.transform(
            gesture,
            for: currentAction,
            actionsDirectionReversed: Defaults[.actionsDirectionReversed]
        )
        if let rotation = gesture.rotation, let fraction = inputTransformer.detentFraction {
            presentation?.trackAction(
                fraction: fraction, steps: transformed?.rotation?.delta ?? 0,
                initialHUD: detentHUD(for: currentAction, pressed: rotation.isPressed)
            )
        }
        guard let transformedGesture = transformed else { return }

        let hapticsEnabled = ActionInputResolver.hapticsEnabled(
            globalEnabled: Defaults[.globalHapticsEnabled],
            actionEnabled: currentAction.hapticsEnabled
        )
        #if DEBUG
            if let hudTestAdapter {
                if let output = hudTestAdapter.performOutput(transformedGesture, for: currentAction) {
                    presentation?.showHUD(output.hud)
                    if hapticsEnabled, case .detent = output.haptic {
                        if let rotation = transformedGesture.rotation, inputTransformer.detentFraction != nil {
                            device.playDetent(steps: rotation.delta)
                        } else {
                            device.playSteppedHaptic()
                        }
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

    private func detentHUD(for action: DialAction, pressed: Bool) -> ActionHUD? {
        #if DEBUG
            if let hudTestAdapter { return hudTestAdapter.detentHUD(for: action) }
        #endif
        return systemExecutor.detentHUD(for: action, pressed: pressed)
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
        presentation?.settleDetent()
        outputAction = nil
        inputTransformer.reset()
        systemExecutor.cancelAll()
        adapterExecutor.endSession(cancelled: cancelled)
    }

    func cancelTurn(preserveGauge: Bool) {
        dispatcher.cancel()
        turn.cancel()
        buttonDown = false
        interruptedTurn = false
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

    @discardableResult
    func selectAction(id: UUID) -> Bool {
        guard !menuIsPresented,
              let index = actions.firstIndex(where: { $0.id == id && !$0.isCommand }) else { return false }
        let origin = currentAction?.id
        if origin == id {
            persistSelection(replacing: origin)
            return false
        }
        turn.finish()
        stopOutput()
        selection.select(index: index)
        persistSelection(replacing: origin)
        return true
    }

    private var usesDebugActions: Bool {
        #if DEBUG
            isTestingHUD
        #else
            false
        #endif
    }

    private func persistSelection(replacing origin: UUID?) {
        guard let id = currentAction?.id else { return }
        if let origin, origin != id { previousTools[toolContext] = origin }
        if !usesDebugActions {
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
            guard case let .adapter(config) = catalog[index].kind,
                  let metadata = AdapterRegistry.shared.adapters.first(where: { $0.id == config.extensionBundleIdentifier })?.metadata
            else { continue }
            catalog[index].refreshAdapter(from: metadata)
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
        if let previous = previousTools[toolContext],
           previous == currentAction?.id || !available.contains(where: { $0.id == previous && !$0.isCommand }) {
            previousTools[toolContext] = nil
        }
        if currentAction != previousAction || outputAction?.id != currentAction?.id {
            outputAction = nil
            adapterExecutor.endSession()
            inputTransformer.reset()
        }
    }

    func setStepsPerRotation(_ steps: Double) {
        presentation?.settleDetent()
        inputTransformer = ActionInputTransformer(stepsPerRotation: steps)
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
