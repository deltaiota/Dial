import AppKit
import Defaults
import DialAdapterKit

@MainActor
final class SystemActionExecutor {
    private let device: SurfaceDialDevice
    private let scroll: ScrollActionController
    private var volume = VolumeActionController()
    let media: MediaActionController
    var onHUDChange: ((ActionHUD?) -> Void)?
    private var stepPosition = 0
    private let applications = ApplicationsActionController(
        postKey: { SystemKeyController.postKey($0, flags: $1) },
        postModifier: { SystemKeyController.postModifier($0, isDown: $1, flags: $2) }
    )
    init(device: SurfaceDialDevice = .shared, media: MediaActionController = .init()) {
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
        case .brightness: SystemKeyController.performBrightness(gesture)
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
        media.cancel()
        scroll.cancel()
        applications.cancel()
    }

    func perform(_ hostAction: DialAdapterHostAction) { SystemKeyController.perform(hostAction) }
}
