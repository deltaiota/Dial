import AppKit
import ApplicationServices
import Defaults
import SFSafeSymbols
import TranslateKit

@MainActor
final class SystemActionExecutor {
    private let device: SurfaceDialDevice
    private let scroll: ScrollActionController
    let volume: LevelAdjustmentQueue<VolumeFeedback>
    let brightness: BrightnessAdjustment
    private var brightnessKeys = BrightnessKeyStepper()
    private var adjustUnderCursor: AdjustUnderCursorActionController
    let media: MediaActionController
    var onHUDChange: ((ActionHUD?) -> Void)?
    private var stepPosition = 0
    private let applications: ApplicationsActionController

    init(
        device: SurfaceDialDevice = .shared,
        volume: LevelAdjustmentQueue<VolumeFeedback> = .init(),
        brightness: BrightnessAdjustment = .init(),
        adjustUnderCursor: AdjustUnderCursorActionController = .init(),
        media: MediaActionController = .init(),
        applications: ApplicationsActionController = .init(
            postKey: { SystemKeyController.postKey($0, flags: $1) },
            postModifier: { SystemKeyController.postModifier($0, isDown: $1, flags: $2) }
        )
    ) {
        self.applications = applications
        self.device = device
        self.scroll = ScrollActionController(device: device)
        self.media = media
        self.volume = volume
        self.brightness = brightness
        self.adjustUnderCursor = adjustUnderCursor
        brightness.onFeedback = { [weak self] feedback, hapticsEnabled in
            self?.showBrightness(feedback, hapticsEnabled: hapticsEnabled)
        }
        volume.onFeedback = { [weak self] feedback, hapticsEnabled in
            if feedback.reachedLimit, hapticsEnabled { self?.device.playSteppedHaptic() }
            self?.onHUDChange?(.gauge(.volume(level: feedback.level, muted: feedback.muted)))
        }
        media.onHUDChange = { [weak self] hud in self?.onHUDChange?(hud) }
    }

    func detentHUD(for action: DialAction, pressed: Bool) -> ActionHUD? {
        guard case let .keyboard(keys) = action.kind,
              pressed ? keys.pressClockwise != nil || keys.pressCounterclockwise != nil : keys.clockwise != nil || keys.counterclockwise != nil
        else { return nil }
        return keyboardHUD(for: action, delta: 0)
    }

    private func keyboardHUD(for action: DialAction, delta: Int) -> ActionHUD {
        let count = SteppedRotationConfiguration.normalizedStepsPerRotation(
            action.detentsPerRotation ?? Defaults[.steppedActionStepsPerRotation]
        )
        let detents = ActionDetents(position: stepPosition + delta % count, count: count)
        stepPosition = detents.position
        return .steps(symbol: action.symbol, detents: detents)
    }

    func perform(_ gesture: DialGesture, for action: DialAction, hapticsEnabled: Bool) {
        let rotation = gesture.rotation
        let mode = action.rotationInputMode(pressed: rotation?.isPressed == true)
        if hapticsEnabled, mode == .stepped, let rotation, !action.isCustomShortcut {
            device.playDetent(steps: rotation.delta)
        }
        if case let .scroll(configuration) = action.kind {
            scroll.perform(gesture, configuration: configuration, mode: mode, hapticsEnabled: hapticsEnabled)
            return
        }
        scroll.cancel()
        switch action.kind {
        case .volume:
            volume.perform(gesture, hapticsEnabled: hapticsEnabled)
        case .brightness:
            if gesture == .click {
                SystemKeyController.toggleKeyboardIllumination()
                onHUDChange?(.symbol(action.symbol, label: action.name))
                return
            }
            brightness.perform(gesture, target: action.brightnessTarget, hapticsEnabled: hapticsEnabled)
        case .adjustUnderCursor:
            if let value = adjustUnderCursor.perform(gesture) {
                onHUDChange?(.gauge(.init(value: Float(value), icon: .symbol(action.symbol), label: adjustUnderCursor.label)))
            } else if rotation != nil, adjustUnderCursor.shouldShowHint {
                let hint = AXIsProcessTrusted() ? #tk("Point at a slider") : AccessibilityPermission.current.prompt
                onHUDChange?(.symbol(action.symbol, label: hint))
            }
        case .media: media.perform(gesture)
        case .missionControl: applications.perform(gesture)
        case let .keyboard(configuration):
            guard SystemKeyController.performKeyboard(gesture, configuration: configuration) else { return }
            guard let rotation else {
                onHUDChange?(.symbol(action.symbol, label: action.name))
                return
            }
            if hapticsEnabled { device.playDetent(steps: rotation.delta) }
            onHUDChange?(keyboardHUD(for: action, delta: rotation.delta))
        case .scroll, .adapter, .none: break
        }
    }

    private func showBrightness(_ feedback: BrightnessFeedback, hapticsEnabled: Bool) {
        switch feedback {
        case let .level(level, all, reachedLimit):
            if reachedLimit, hapticsEnabled { device.playSteppedHaptic() }
            let display = level.display
            let label = all ? #tk("All · \(display.name)") : display.name
            onHUDChange?(.gauge(.init(
                value: Float(level.value), icon: .symbol(.sunMaxFill), label: label, displayID: display.id
            )))
            return
        case .unavailable:
            onHUDChange?(.symbol(.sunMaxFill, label: #tk("Brightness unavailable")))
            return
        case let .keys(gestures, beginsTurn):
            if beginsTurn { brightnessKeys = BrightnessKeyStepper() }
            let count = SteppedRotationConfiguration.normalizedStepsPerRotation(Defaults[.steppedActionStepsPerRotation])
            var emitted = false
            for gesture in gestures where brightnessKeys.takeStep(gesture, stepsPerRotation: count) {
                SystemKeyController.performBrightnessKey(gesture)
                emitted = true
            }
            guard emitted else { return }
            if hapticsEnabled { device.playSteppedHaptic() }
        }
        onHUDChange?(.symbol(.sunMaxFill, label: #tk("Brightness")))
    }

    func finishTurn() {
        adjustUnderCursor.reset()
        brightness.finishTurn()
    }

    func cancelAll() {
        stepPosition = 0
        brightnessKeys = BrightnessKeyStepper()
        adjustUnderCursor.reset()
        brightness.cancel()
        volume.cancel()
        media.cancel()
        scroll.cancel()
        applications.cancel()
    }
}
