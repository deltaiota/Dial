import AppKit
import Defaults
import DialAdapterKit

@MainActor
final class SystemActionExecutor {
    private let device: SurfaceDialDevice
    private let scroll: ScrollActionController
    private var volume = VolumeActionController()
    private var brightness = BrightnessActionController()
    private var brightnessKeys = BrightnessKeyStepper()
    let media: MediaActionController
    var onHUDChange: ((ActionHUD?) -> Void)?
    private var stepPosition = 0
    private let applications: ApplicationsActionController
    private let history = EditHistoryController()

    init(
        device: SurfaceDialDevice = .shared,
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
            guard rotation != nil || gesture == .click, let output = SystemVolumeOutput() else { return }
            if volume.perform(gesture, on: output), hapticsEnabled { device.playSteppedHaptic() }
            onHUDChange?(ActionGauge.volume(output).map(ActionHUD.gauge))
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
        media.cancel()
        scroll.cancel()
        applications.cancel()
    }

    enum HostResult {
        case dispatched, disabled, failed, needsAccess, cancelled
    }

    func perform(
        _ hostAction: DialAdapterHostAction, targeting pid: pid_t,
        ifCurrent: @escaping @MainActor @Sendable () -> Bool
    ) async -> HostResult {
        if let command = EditHistoryController.Command(hostAction), AXIsProcessTrusted() {
            switch await history.perform(command, in: pid, ifCurrent: ifCurrent) {
            case .performed: return .dispatched
            case .disabled: return .disabled
            case .failed: return .failed
            case .cancelled: return .cancelled
            case .noMenuItem: break
            }
        }
        guard ifCurrent() else { return .cancelled }
        return SystemKeyController.perform(hostAction, targeting: pid) ? .dispatched : .needsAccess
    }
}
