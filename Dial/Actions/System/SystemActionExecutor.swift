import AppKit
import Defaults

@MainActor
final class SystemActionExecutor {
    private let device: SurfaceDialDevice
    private let scroll: ScrollActionController
    let volume: VolumeActionController
    private var brightness = BrightnessActionController()
    private var brightnessKeys = BrightnessKeyStepper()
    let media: MediaActionController
    var onHUDChange: ((ActionHUD?) -> Void)?
    private var stepPosition = 0
    private let applications: ApplicationsActionController

    init(
        device: SurfaceDialDevice = .shared,
        volume: VolumeActionController = .init(),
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
        volume.onFeedback = { [weak self] feedback, hapticsEnabled in
            if feedback.reachedLimit, hapticsEnabled { self?.device.playSteppedHaptic() }
            self?.onHUDChange?(.gauge(.volume(level: feedback.level, muted: feedback.muted)))
        }
        media.onHUDChange = { [weak self] hud in self?.onHUDChange?(hud) }
    }

    func perform(_ gesture: DialGesture, for action: DialAction, hapticsEnabled: Bool) {
        let rotation = gesture.rotation
        let mode = action.rotationInputMode(pressed: rotation?.isPressed == true)
        if hapticsEnabled, mode == .stepped, rotation != nil { device.playSteppedHaptic() }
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
            guard rotation != nil else {
                if gesture == .interactionEnded { brightnessKeys = BrightnessKeyStepper() }
                return
            }
            let outcome = brightness.perform(gesture, on: SystemBrightnessOutput())
            if outcome != .unsupported { brightnessKeys = BrightnessKeyStepper() }
            switch outcome {
            case let .measured(value):
                if hapticsEnabled, mode != .stepped, brightness.reachedLimit { device.playSteppedHaptic() }
                onHUDChange?(.gauge(.init(value: value, icon: .symbol(action.symbol))))
            case .unmeasured:
                onHUDChange?(.symbol(action.symbol, label: action.name))
            case .unsupported:
                let count = SteppedRotationConfiguration.normalizedStepsPerRotation(Defaults[.steppedActionStepsPerRotation])
                guard brightnessKeys.takeStep(gesture, stepsPerRotation: count) else { return }
                if hapticsEnabled { device.playSteppedHaptic() }
                SystemKeyController.performBrightnessKey(gesture)
                onHUDChange?(.symbol(action.symbol, label: action.name))
            }
        case .media: media.perform(gesture)
        case .missionControl: applications.perform(gesture)
        case let .keyboard(configuration):
            guard SystemKeyController.performKeyboard(gesture, configuration: configuration) else { return }
            guard let rotation else {
                onHUDChange?(.symbol(action.symbol, label: action.name))
                return
            }
            let count = SteppedRotationConfiguration.normalizedStepsPerRotation(
                Defaults[.steppedActionStepsPerRotation]
            )
            let detents = ActionDetents(position: stepPosition + rotation.delta % count, count: count)
            stepPosition = detents.position
            onHUDChange?(.steps(symbol: action.symbol, detents: detents))
        case .scroll, .adapter, .none: break
        }
    }

    func cancelAll() {
        stepPosition = 0
        brightnessKeys = BrightnessKeyStepper()
        volume.cancel()
        media.cancel()
        scroll.cancel()
        applications.cancel()
    }
}
