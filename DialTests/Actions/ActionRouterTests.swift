import CoreGraphics
import Defaults
@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

@MainActor
@Suite(.serialized)
struct ActionRouterTests {
    init() throws {
        try #require(Defaults.Keys.systemActions.suite !== UserDefaults.standard)
        Defaults.reset(
            .systemActions,
            .activeActionIDs,
            .applicationActionIDs,
            .currentActionID,
            .globalHapticsEnabled,
            .applicationProfiles,
            .applicationSelections,
            .mediaDestination
        )
    }

    @Test func applicationAssignmentOverridesGlobalActions() {
        let bundleIdentifier = "com.example.Editor"
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID]
        Defaults[.applicationActionIDs] = [bundleIdentifier: [SystemActionCatalog.mediaID]]

        let router = ActionRouter()
        router.applicationDidChange(to: bundleIdentifier)

        #expect(router.actions.map(\.id) == [SystemActionCatalog.mediaID])
        #expect(Defaults[.applicationActionIDs].isEmpty)
        let reopened = ActionRouter()
        reopened.applicationDidChange(to: bundleIdentifier)
        #expect(reopened.actions.map(\.id) == [SystemActionCatalog.mediaID])
    }

    @Test func doubleTapShowsOnlyThePreviousToolAndNeverOpensTheMenu() async {
        Defaults[.globalHapticsEnabled] = false
        let router = ActionRouter()
        router.setHUDTesting(true)
        let presentation = DialMenuController(router: router)
        presentation.start()
        defer { presentation.stop() }
        let first = router.actions[0]
        router.selectAction(id: router.actions[1].id)
        let recognizer = DialController.makeRecognizer(router: router)
        recognizer.buttonChanged = { router.buttonChanged(pressed: $0) }
        recognizer.handler = { router.handle($0) }
        for down in [true, false, true, false] {
            recognizer.process(.init(buttonState: down ? .pressed : .released, rotationDelta: 0, timestamp: 0, bytes: Data()))
            #expect(!router.menuIsPresented)
        }
        await recognizer.finishReplay()
        #expect(router.currentAction == first)
        guard case let .symbol(symbol, label) = presentation.hudForTesting else {
            Issue.record("Missing previous tool HUD")
            return
        }
        #expect(symbol == first.symbol && label == first.name)
    }

    @Test func oneShotCommandStaysOnScreenDuringExitButRestoresTheToolImmediately() async throws {
        Defaults[.globalHapticsEnabled] = false
        let router = ActionRouter()
        router.setHUDTesting(true)
        let presentation = DialMenuController(router: router)
        presentation.start()
        defer { presentation.stop() }
        let original = router.currentAction?.id
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: -1))
        let selected = router.selection
        try #require(selected.current?.id == ActionRouter.commands.last?.id)
        try await Task.sleep(for: .milliseconds(50))
        router.handle(.menuCommitted)
        #expect(!router.menuIsPresented && router.currentAction?.id == original)
        let closing = try #require(presentation.exitingMenuForTesting)
        #expect(closing.current?.id == selected.current?.id)
        #expect(closing.position == selected.position && closing.actions.count == selected.actions.count)
        #expect(!presentation.isContentPresentedForTesting && presentation.isPanelVisibleForTesting)
        router.handle(.menuBegan)
        #expect(presentation.exitingMenuForTesting == nil)
        try await Task.sleep(for: .milliseconds(230))
        #expect(presentation.isPanelVisibleForTesting && router.currentAction?.id == original)
        router.handle(.menuDismissed)
        try await Task.sleep(for: .milliseconds(230))
        #expect(!presentation.isPanelVisibleForTesting && presentation.exitingMenuForTesting == nil)
    }

    @Test func volumeGaugeSurvivesReadbackGapsAndDelayedInputButExpiresAfterStopping() async throws {
        Defaults[.globalHapticsEnabled] = false
        Defaults[.activeActionIDs] = [SystemActionCatalog.volumeID]
        let volume = LevelAdjustmentQueue<VolumeFeedback> { gestures in
            guard let delta = gestures.last?.rotation?.delta, abs(delta) > 1 else { return nil }
            return .init(level: delta > 0 ? 1 : 0.8, muted: false, reachedLimit: false)
        }
        let router = ActionRouter(systemExecutor: .init(volume: volume))
        let controller = DialMenuController(router: router)
        controller.start()
        defer { controller.stop() }
        router.handle(.rotation(delta: 180, velocity: 360))
        await volume.drain()
        try await Task.sleep(for: .milliseconds(350))
        try #require(controller.isContentPresentedForTesting)
        router.cancelTurn(preserveGauge: true)
        #expect(controller.isContentPresentedForTesting)
        for _ in 0 ..< 3 {
            for _ in 0 ..< 36 { router.handle(.rotation(delta: 1, velocity: 360)) }
            await volume.drain()
            try await Task.sleep(for: .milliseconds(250))
            #expect(controller.isContentPresentedForTesting)
        }
        router.handle(.rotation(delta: -72, velocity: -360))
        await volume.drain()
        guard case let .gauge(gauge) = controller.hudForTesting else {
            Issue.record("The last volume gauge vanished during reversal")
            return
        }
        #expect(gauge.value == 0.8)
        try await Task.sleep(for: .milliseconds(1000))
        #expect(!controller.isPanelVisibleForTesting)
    }

    @Test func menuPullSettlesWithoutLosingThePhysicalRemainder() async throws {
        Defaults[.globalHapticsEnabled] = false
        let router = ActionRouter()
        router.setHUDTesting(true)
        let panel = DialMenuController(router: router)
        panel.setTestPresentationPoint(.init(x: 160, y: 160))
        panel.start()
        defer { panel.stop() }
        let input = DialController.makeRecognizer(router: router)
        input.handler = { router.handle($0) }
        input.menuProgress = { panel.trackMenu(fraction: $0) }
        input.menuSensitivityProvider = { 1 }
        func send(_ degrees: Int, down: Bool = false) {
            input.process(.init(buttonState: down ? .pressed : .released, rotationDelta: degrees, timestamp: 0, bytes: Data()))
        }
        send(0, down: true); send(0)
        let original = router.selectionPosition
        send(-36)
        #expect(panel.detentFractionForTesting == -0.8 && router.selectionPosition == original)
        try await Task.sleep(for: .milliseconds(300))
        #expect(panel.detentFractionForTesting == 0 && router.menuIsPresented)
        send(-10)
        #expect(router.selectionPosition == original - 1 && panel.detentFractionForTesting < 0)
        input.cancel()
        #expect(panel.detentFractionForTesting == 0 && router.selectionPosition == original)
    }

    @Test func steppedHUDShowsConfirmedValuesBeforeCrossingAndSettlesOnRelease() throws {
        Defaults[.globalHapticsEnabled] = false
        let router = ActionRouter()
        router.setHUDTesting(true)
        router.setStepsPerRotation(8)
        let panel = DialMenuController(router: router)
        panel.start()
        defer { panel.stop() }
        func select(_ id: String) throws {
            let action = try #require(router.actions.first {
                if case let .adapter(config) = $0.kind { return config.actionID == id }
                return false
            })
            router.selectAction(id: action.id)
        }
        try select("steps")
        router.handle(.rotation(delta: 36, velocity: 0))
        guard case let .steps(_, initial) = panel.hudForTesting else {
            Issue.record("Missing step preview")
            return
        }
        #expect(initial.position == 0 && panel.detentFractionForTesting == 0.8)
        router.handle(.rotation(delta: -36, velocity: 0))
        #expect(panel.detentFractionForTesting == 0)
        router.handle(.rotation(delta: -54, velocity: 0))
        guard case let .steps(_, wrapped) = panel.hudForTesting else {
            Issue.record("Missing confirmed step")
            return
        }
        #expect(wrapped.position == 11 && panel.detentFractionForTesting == -0.2)
        try select("selector-tools")
        router.handle(.pressingChanged(isPressed: true, followsClick: false))
        router.handle(.pressRotation(delta: 27, velocity: 0))
        guard case let .selector(_, index) = panel.hudForTesting else {
            Issue.record("Missing tool preview")
            return
        }
        #expect(index == 0 && panel.detentFractionForTesting == 0.6)
        router.handle(.pressRotation(delta: 27, velocity: 0))
        router.handle(.pressingChanged(isPressed: false, followsClick: false))
        router.handle(.interactionEnded)
        guard case let .selector(_, selected) = panel.hudForTesting else {
            Issue.record("Missing selected tool")
            return
        }
        #expect(selected == 1 && panel.detentFractionForTesting == 0)
    }

    @Test func fastSweepsKeepEverySelectionButDoNotQueueClicks() {
        var feedback = DetentFeedback()
        let start = ContinuousClock.now
        var pulses: [Int] = []
        for crossing in 0 ..< 80 {
            if feedback.shouldPulse(steps: 1, at: start + .milliseconds(crossing * 65)) {
                pulses.append(crossing)
            }
        }
        #expect(pulses == [0])
        let slow = feedback.shouldPulse(steps: -1, at: start + .seconds(6))
        let jump = feedback.shouldPulse(steps: 3, at: start + .seconds(7))
        #expect(slow && !jump)
    }

    @Test func rapidFiveRevolutionsStillAllowAnotherStepAndTap() async throws {
        Defaults[.globalHapticsEnabled] = false
        let router = ActionRouter()
        let recognizer = DialGestureRecognizer(configuration: .init(doubleClickInterval: .milliseconds(50)))
        recognizer.menuSensitivityProvider = { 2 }
        recognizer.menuActionCountProvider = { router.actions.count }
        recognizer.handler = { router.handle($0) }
        func send(_ degrees: Int, button: SurfaceDialReport.ButtonState = .released) {
            recognizer.process(.init(buttonState: button, rotationDelta: degrees, timestamp: 0, bytes: Data()))
        }
        let initial = router.selectionPosition
        send(0, button: .pressed); send(0)
        await recognizer.finishReplay()
        try #require(router.menuIsPresented)
        for _ in 0 ..< 900 { send(2) }
        #expect(router.selectionPosition == initial + 10 * router.actions.count)
        send(-36)
        #expect(router.selectionPosition == initial + 10 * router.actions.count - 1)
        send(0, button: .pressed)
        send(0)
        await recognizer.finishReplay()
        #expect(!router.menuIsPresented)
    }

    @Test(arguments: [false, true]) func previousToolTracksTheOriginOfEachConfirmedSelection(fromA: Bool) {
        Defaults[.globalHapticsEnabled] = false
        let router = ActionRouter()
        router.setHUDTesting(true)
        let tools = router.actions
        func choose(_ delta: Int) {
            router.handle(.menuBegan)
            router.handle(.menuChanged(delta: delta))
            router.handle(.menuCommitted)
        }
        router.handle(.previousAction)
        #expect(router.currentAction == tools[0])
        choose(1)
        for index in [0, 1] {
            router.handle(.previousAction)
            #expect(router.currentAction == tools[index])
        }
        if fromA { router.handle(.previousAction) }
        choose(fromA ? 5 : 4)
        #expect(router.currentAction == tools[5])
        choose(0)
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: 2))
        router.handle(.menuDismissed)
        choose(-6) // Save is a one-shot command.
        #expect(!router.menuIsPresented && router.commandCount == 1)
        for index in [fromA ? 0 : 1, 5] {
            router.handle(.previousAction)
            #expect(router.currentAction == tools[index])
        }
    }

    @Test func previousToolIsLocalToEachAppAndMustRemainAvailable() {
        Defaults[.globalHapticsEnabled] = false
        let ids = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID, SystemActionCatalog.mediaID]
        Defaults[.activeActionIDs] = ids
        Defaults[.currentActionID] = ids[0]
        let router = ActionRouter()
        router.applicationDidChange(to: "editor")
        router.selectAction(id: ids[1])
        router.applicationDidChange(to: "reader")
        router.handle(.previousAction)
        #expect(Defaults[.applicationSelections]["reader"] == nil)
        router.selectAction(id: ids[2])
        router.applicationDidChange(to: "editor")
        router.handle(.previousAction)
        #expect(router.currentAction?.id == ids[0])
        var profile = router.profiles.global
        profile.activeIDs = [ids[0], ids[2]]
        router.updateProfile(profile, for: "editor")
        router.handle(.previousAction)
        #expect(router.currentAction?.id == ids[0])
        router.applicationDidChange(to: "reader")
        router.handle(.previousAction)
        #expect(router.currentAction?.id == ids[0])
        router.handle(.previousAction)
        #expect(router.currentAction?.id == ids[2])
    }

    @Test func secondaryUsesOnlyFreeTurnAndSecondPressBypassesItWithoutRebinding() throws {
        Defaults[.globalHapticsEnabled] = false
        var primary = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        var secondary = DialAction(name: "Other", symbol: .keyboard, kind: .missionControl, inputDescriptions: primary.inputDescriptions)
        primary.secondaryActionID = secondary.id
        secondary.secondaryActionID = primary.id
        secondary.detentsPerRotation = 12
        secondary.directionReversed = true
        var keys: [UInt16] = []
        var reversed: [Bool] = []
        var modifiers: [Bool] = []
        let controller = ApplicationsActionController(postKey: { key, flags in
            keys.append(key)
            reversed.append(flags.contains(.maskShift))
        }, postModifier: { _, pressed, _ in modifiers.append(pressed) })
        let router = ActionRouter(systemExecutor: .init(applications: controller))
        router.setStepsPerRotation(8)
        router.updateProfile(.init(actions: [primary, secondary], activeIDs: [primary.id, secondary.id], mediaDestination: .automatic), for: "editor")
        router.applicationDidChange(to: "editor")
        let recognizer = DialController.makeRecognizer(router: router)
        recognizer.handler = { router.handle($0) }
        recognizer.buttonChanged = { router.buttonChanged(pressed: $0) }
        func send(_ pressed: Bool, _ delta: Int = 0) {
            recognizer.process(.init(buttonState: pressed ? .pressed : .released, rotationDelta: delta, timestamp: 0, bytes: Data()))
        }
        send(true, 30); send(false)
        #expect(keys == [0x30] && reversed == [true])
        #expect(!modifiers.contains(true))
        #expect(router.currentAction?.id == primary.id)
        send(false, 45)
        #expect(keys == [0x30, 0x30] && reversed == [true, false])
        send(true); send(false); send(true, 45)
        #expect(router.currentAction?.id == primary.id && !router.menuIsPresented)
        #expect(keys == [0x30, 0x30, 0x30] && modifiers.last == true)
        send(false)
        #expect(modifiers.last == false && !router.menuIsPresented)
        #expect(!keys.contains(0x32))
    }

    @Test func holdCommitsExactlyOnceButLateMotionCancelsTheCommand() {
        Defaults[.globalHapticsEnabled] = false
        var keys: [UInt16] = []
        let controller = ApplicationsActionController(postKey: { key, _ in keys.append(key) }, postModifier: { _, _, _ in })
        let router = ActionRouter(systemExecutor: .init(applications: controller))
        router.setStepsPerRotation(8)
        router.selectAction(id: SystemActionCatalog.missionControlID)
        router.handle(.holdArmed)
        #expect(keys.isEmpty)
        router.handle(.click)
        #expect(keys == [0x32])
        router.handle(.holdArmed)
        router.handle(.pressingChanged(isPressed: true, followsClick: false))
        router.handle(.pressRotation(delta: 45, velocity: 0))
        router.handle(.pressingChanged(isPressed: false, followsClick: false))
        router.handle(.interactionEnded)
        #expect(keys == [0x32, 0x30])
    }

    @Test func missingSecondaryFallsBackToPrimaryAndDoesNotChangeSelection() throws {
        let router = ActionRouter()
        var profile = router.profiles.global
        let media = try #require(profile.actions.firstIndex { $0.id == SystemActionCatalog.mediaID })
        profile.actions[media].secondaryActionID = SystemActionCatalog.volumeID
        router.updateProfile(profile, for: nil)
        router.selectAction(id: SystemActionCatalog.mediaID)
        #expect(router.pressedRotationMode(followsTap: false) == .continuous)
        #expect(router.pressedRotationMode(followsTap: true) == .stepped)
        profile.activeIDs.removeAll { $0 == SystemActionCatalog.volumeID }
        router.updateProfile(profile, for: nil)
        #expect(router.pressedRotationMode(followsTap: false) == .stepped)
        #expect(router.currentAction?.id == SystemActionCatalog.mediaID)
    }

    @Test func independentProfilesPersistEvenWhenGlobalActionsChange() throws {
        let router = ActionRouter()
        var profile = router.profiles.global
        let scroll = try #require(profile.actions.first { $0.id == SystemActionCatalog.scrollID })
        var media = try #require(profile.actions.first { $0.id == SystemActionCatalog.mediaID })
        media.sensitivity = 2.5
        media.directionReversed = true
        media.hapticsEnabled = false
        profile.actions = [media, scroll]
        profile.synchronizeOrder()
        profile.mediaDestination = .quickTime
        router.updateProfile(profile, for: "editor")
        var global = router.profiles.global
        global.actions.removeAll { $0.id == media.id }
        global.synchronizeOrder()
        router.updateProfile(global, for: nil)

        let executor = SystemActionExecutor()
        let reopened = ActionRouter(systemExecutor: executor)
        reopened.applicationDidChange(to: "editor")
        #expect(reopened.actions == [media, scroll])
        #expect(reopened.currentAction == media)
        #expect(executor.media.destination == .quickTime)
        reopened.selectAction(id: scroll.id)
        profile.activeIDs = []
        reopened.updateProfile(profile, for: "editor")
        #expect(reopened.actions.isEmpty)
        reopened.handle(.menuBegan)
        #expect(!reopened.menuIsPresented)
        reopened.handle(.menuCommitted)
        reopened.removeProfile(for: "editor")
        #expect(reopened.actions == global.actions)
        #expect(executor.media.destination == .automatic)
        #expect(ActionProfiles().applications["editor"] == nil)
        #expect(Defaults[.applicationSelections]["editor"] == nil)
    }

    @Test func eachAppRemembersItsOwnCommittedSelectionWithoutNeedingAProfile() {
        Defaults[.globalHapticsEnabled] = false
        Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID]
        let router = ActionRouter()
        router.applicationDidChange(to: "editor")
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: 1))
        router.applicationDidChange(to: "browser")
        router.handle(.menuCommitted)
        #expect(router.currentAction?.id == SystemActionCatalog.scrollID)
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: 1))
        router.handle(.cancelled)
        #expect(router.currentAction?.id == SystemActionCatalog.scrollID)
        let reopened = ActionRouter()
        reopened.applicationDidChange(to: "editor")
        #expect(reopened.currentAction?.id == SystemActionCatalog.volumeID)
        reopened.applicationDidChange(to: "browser")
        #expect(reopened.currentAction?.id == SystemActionCatalog.scrollID)
        #expect(reopened.profiles.applications.isEmpty)
    }

    @Test func temporarilyIncompatibleActionsDoNotEraseRememberedSelection() throws {
        let router = ActionRouter()
        let id = SystemActionCatalog.volumeID
        router.applicationDidChange(to: "editor")
        router.selectAction(id: id)
        var profile = router.profiles.global
        let index = try #require(profile.actions.firstIndex { $0.id == id })
        profile.actions[index].applicationCompatibilityOverride = .init(mode: .blacklist, bundleIdentifiers: ["editor"])
        router.updateProfile(profile, for: "editor")
        #expect(!router.actions.contains { $0.id == id })
        #expect(router.currentAction?.id == profile.activeIDs.first)
        profile.actions[index].applicationCompatibilityOverride = nil
        router.updateProfile(profile, for: "editor")
        #expect(router.currentAction?.id == id)
    }

    @Test func focusChangeDoesNotRedirectAnOrdinaryTurnToAnotherAction() async throws {
        Defaults[.globalHapticsEnabled] = false
        var inert = try #require(SystemActionCatalog.defaults.first)
        inert.kind = .keyboard(.init())
        let switcher = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        var tabs = 0
        let controller = ApplicationsActionController(postKey: { key, _ in
            if key == 0x30 { tabs += 1 }
        }, postModifier: { _, _, _ in })
        let router = ActionRouter(systemExecutor: .init(applications: controller))
        router.setStepsPerRotation(8)
        router.updateProfile(.init(actions: [inert], activeIDs: [inert.id], mediaDestination: .automatic), for: "drawing")
        router.updateProfile(.init(actions: [switcher], activeIDs: [switcher.id], mediaDestination: .automatic), for: "browser")
        router.applicationDidChange(to: "drawing")
        router.handle(.rotation(delta: 20, velocity: 0))
        router.applicationDidChange(to: "browser")
        router.handle(.rotation(delta: 90, velocity: 0))
        #expect(tabs == 0)
        for _ in 0 ..< 100 where router.activeApplicationBundleIdentifier != "browser" {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(router.currentAction?.id == switcher.id)
        router.handle(.rotation(delta: 45, velocity: 0))
        #expect(tabs == 1)
        router.handle(.cancelled)
    }

    @Test func profileRefreshWaitsUntilReleaseAndKeepsExplicitSelection() throws {
        Defaults[.globalHapticsEnabled] = false
        var inert = try #require(SystemActionCatalog.defaults.first)
        inert.kind = .keyboard(.init())
        let other = try #require(SystemActionCatalog.defaults.first { $0.id != inert.id })
        let router = ActionRouter()
        var profile = ActionProfile(actions: [inert, other], activeIDs: [inert.id, other.id], mediaDestination: .automatic)
        router.updateProfile(profile, for: "drawing")
        router.applicationDidChange(to: "drawing")
        router.selectAction(id: inert.id)
        router.handle(.pressRotation(delta: 45, velocity: 0))
        profile.activeIDs.reverse()
        router.updateProfile(profile, for: "drawing")
        #expect(router.selectedIndex == 0)
        router.handle(.interactionEnded)
        #expect(router.selectedIndex == 1)
        #expect(router.currentAction?.id == inert.id)
    }

    @Test func applicationTurnFinishesOnTheLastFrontmostProfile() async throws {
        Defaults[.globalHapticsEnabled] = false
        let switcher = SystemActionCatalog.missionControlID
        let volume = SystemActionCatalog.volumeID
        Defaults[.applicationActionIDs] = ["first": [switcher], "second": [], "last": [volume]]
        var tabs = 0
        let controller = ApplicationsActionController(postKey: { key, _ in
            if key == 0x30 { tabs += 1 }
        }, postModifier: { _, _, _ in })
        let router = ActionRouter(systemExecutor: .init(applications: controller))
        router.setStepsPerRotation(8)
        router.applicationDidChange(to: "first")
        router.handle(.rotation(delta: 60, velocity: 0))
        router.applicationDidChange(to: "second")
        router.handle(.rotation(delta: 30, velocity: 0))
        router.applicationDidChange(to: "last")
        #expect(tabs == 2)
        #expect(router.currentAction?.id == switcher)
        for _ in 0 ..< 100 where router.keepsApplicationContext {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(router.currentAction?.id == volume)
        #expect(Defaults[.applicationSelections].isEmpty)
    }

    @Test func heldSwitcherReleasesCommandBeforeChangingProfile() {
        Defaults[.globalHapticsEnabled] = false
        Defaults[.applicationActionIDs] = ["first": [SystemActionCatalog.missionControlID], "second": []]
        var held: [Bool] = []
        let controller = ApplicationsActionController(postKey: { _, _ in }, postModifier: { _, pressed, _ in held.append(pressed) })
        let router = ActionRouter(systemExecutor: .init(applications: controller))
        router.applicationDidChange(to: "first")
        router.handle(.pressRotation(delta: 90, velocity: 0))
        router.applicationDidChange(to: "second")
        #expect(held == [true])
        router.handle(.pressingChanged(isPressed: false, followsClick: false))
        router.handle(.interactionEnded)
        #expect(held == [true, false])
        #expect(router.actions.isEmpty)
    }

    @Test func actionCompatibilityFiltersForFrontmostApplication() {
        let action = DialAction(
            id: SystemActionCatalog.mediaID,
            name: "Editor",
            symbol: .filmStack,
            kind: .media,
            inputDescriptions: [
                .init(input: .generic, title: "Input", description: "Perform the configured action.")
            ],
            defaultApplicationCompatibility: .init(
                mode: .whitelist,
                bundleIdentifiers: ["com.example.Editor"]
            )
        )
        Defaults[.systemActions] = [action]
        Defaults[.activeActionIDs] = [action.id]

        let router = ActionRouter()
        router.applicationDidChange(to: "com.example.Other")
        #expect(router.actions.isEmpty)

        router.applicationDidChange(to: "com.example.Editor")
        #expect(router.actions.map(\.id) == [action.id])
    }

    @Test func doubleTapWithoutAvailableActionsDoesNotCaptureTheNextTurn() {
        let input = DialGestureRecognizer()
        input.menuActionCountProvider = { 0 }
        var output: [DialInteraction] = []
        input.handler = { output.append($0) }
        for _ in 0 ..< 2 {
            input.process(.init(buttonState: .pressed, rotationDelta: 0, timestamp: 0, bytes: Data()))
            input.process(.init(buttonState: .released, rotationDelta: 0, timestamp: 0, bytes: Data()))
        }
        input.process(.init(buttonState: .released, rotationDelta: 20, timestamp: 0, bytes: Data()))
        #expect(!input.menuIsActive)
        #expect(output.last == .rotation(delta: 20, velocity: 0))
    }

    @Test func emptyActiveActionSelectionStaysEmpty() {
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = []

        let router = ActionRouter()

        #expect(router.actions.isEmpty)
    }

    @Test func menuRotationWrapsSelection() {
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID]
        Defaults[.currentActionID] = SystemActionCatalog.scrollID

        let router = ActionRouter()
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: -1))

        #expect(router.currentAction?.id == SystemActionCatalog.volumeID)
        #expect(router.selectionPosition == -1)
        #expect(router.menuIsPresented)

        router.handle(.menuCommitted)
        #expect(!router.menuIsPresented)
    }

    @Test func longMenuSkipsThePortalAndCommitsOnlyRealActions() {
        let catalog = (1 ... 25).map { number in
            DialAction(id: UUID(), name: String(number), symbol: .pencil, kind: .volume, inputDescriptions: [
                .init(input: .generic, title: "Test", description: "Test rotation")
            ])
        }
        Defaults[.systemActions] = catalog
        Defaults[.activeActionIDs] = catalog.map(\.id)
        Defaults[.currentActionID] = catalog[0].id
        Defaults[.globalHapticsEnabled] = false
        let router = ActionRouter()
        #expect(router.actions.map(\.id) == catalog.prefix(24).map(\.id))
        router.handle(.menuBegan)
        for position in 1 ... 25 {
            router.handle(.menuChanged(delta: 1))
            #expect(router.currentAction?.id == catalog[position % 24].id)
            #expect(router.selectionPosition == position)
        }
        router.handle(.menuChanged(delta: -2))
        router.handle(.menuCommitted)
        #expect(Defaults[.currentActionID] == catalog[23].id)
    }

    #if DEBUG
        @Test(arguments: [1.0, 2.0]) func nativeSweepsPassThe24ItemPortalInBothDirections(sensitivity: Double) async throws {
            Defaults[.globalHapticsEnabled] = false
            let router = ActionRouter()
            router.setHUDTesting(true)
            let recognizer = DialGestureRecognizer(configuration: .init(doubleClickInterval: .milliseconds(50)))
            recognizer.menuActionCountProvider = { router.actions.count }
            recognizer.menuSensitivityProvider = { sensitivity }
            recognizer.handler = { router.handle($0) }
            func send(_ ticks: Int, button: SurfaceDialReport.ButtonState = .released) {
                recognizer.process(.init(buttonState: button, rotationDelta: ticks, timestamp: 0, bytes: Data(), resolution: .tenths))
            }
            send(0, button: .pressed); send(0)
            await recognizer.finishReplay()
            try #require(router.menuIsPresented)
            let step = Int(450 / sensitivity)
            send(step * 11 - 1)
            #expect(router.selectedIndex == 10)
            send(1)
            guard case let .adapter(configuration) = router.currentAction?.kind else {
                Issue.record("Expected a debug action")
                return
            }
            #expect(configuration.actionID == "selector-portal")
            for _ in 0 ..< 40 { send(0) }
            send(step)
            #expect(router.selectedIndex == 12)
            for _ in 0 ..< 900 { send(20) }
            #expect(router.selectionPosition == 12 + Int(40 * sensitivity))
            for _ in 0 ..< 900 { send(-20) }
            #expect(router.selectionPosition == 12)
            send(-step)
            #expect(router.selectedIndex == 11)
            send(-step)
            send(0, button: .pressed)
            send(0)
            await recognizer.finishReplay()
            #expect(router.selectedIndex == 10 && !router.menuIsPresented)
        }

        @Test func interruptedPressRestoresTheLastCommittedDebugSelection() {
            Defaults[.globalHapticsEnabled] = false
            let router = ActionRouter()
            router.setHUDTesting(true)
            router.handle(.menuBegan)
            router.handle(.menuChanged(delta: -7))
            router.handle(.menuCommitted)
            let original = router.currentAction
            let committedPosition = router.selectionPosition
            router.handle(.menuBegan)
            router.handle(.menuChanged(delta: 80))
            router.handle(.cancelled)
            #expect(!router.menuIsPresented)
            #expect(router.selectionPosition == committedPosition)
            #expect(router.currentAction == original)
        }

        @Test func hudTestingKeepsRealSelectionAcrossMenuAndApplicationChanges() throws {
            let volume = SystemActionCatalog.volumeID
            Defaults[.systemActions] = SystemActionCatalog.defaults
            Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, volume]
            Defaults[.applicationActionIDs] = ["com.example.Editor": [volume]]
            Defaults[.currentActionID] = volume
            Defaults[.globalHapticsEnabled] = false

            let router = ActionRouter()
            router.setHUDTesting(true)
            let demo = try #require(router.actions.last)
            let first = router.currentAction
            router.handle(.menuBegan)
            router.handle(.menuChanged(delta: -1))
            router.handle(.menuCommitted)
            #expect(router.currentAction == first && !router.menuIsPresented)
            router.handle(.menuBegan)
            router.handle(.menuChanged(delta: -2))
            router.handle(.menuCommitted)
            #expect(router.menuIsPresented && router.commandCount == 1)
            router.handle(.menuChanged(delta: -1))
            router.handle(.menuCommitted)
            router.applicationDidChange(to: "com.example.Editor")
            #expect(router.currentAction == demo)
            router.selectAction(id: router.actions[0].id)
            #expect(Defaults[.currentActionID] == volume)
            router.setHUDTesting(false)
            #expect(router.actions.map(\.id) == [volume])
            #expect(router.currentAction?.id == volume)
        }
    #endif

    @Test func fullMenuRotationKeepsIncreasingPosition() {
        Defaults[.systemActions] = SystemActionCatalog.defaults
        Defaults[.activeActionIDs] = [SystemActionCatalog.scrollID, SystemActionCatalog.volumeID]
        Defaults[.currentActionID] = SystemActionCatalog.scrollID

        let router = ActionRouter()
        router.handle(.menuBegan)
        router.handle(.menuChanged(delta: 1))
        router.handle(.menuChanged(delta: 1))

        #expect(router.currentAction?.id == SystemActionCatalog.scrollID)
        #expect(router.selectionPosition == 2)
    }
}
