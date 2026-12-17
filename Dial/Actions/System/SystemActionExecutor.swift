import AppKit
import DialAdapterKit

@MainActor
final class SystemActionExecutor {
    private let device: SurfaceDialDevice
    private let scroll: ScrollActionController
    private var volume = VolumeActionController()
    private let hud = ActionHUD()
    private let applications = ApplicationsActionController(
        postKey: { SystemKeyController.postKey($0, flags: $1) },
        postModifier: { SystemKeyController.postModifier($0, isDown: $1, flags: $2) }
    )
    init(device: SurfaceDialDevice = .shared) {
        self.device = device
        self.scroll = ScrollActionController(device: device)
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
            if let gauge = ActionGauge.volume(output) { hud.show(gauge) } else { hud.hide() }
        case .brightness: SystemKeyController.performBrightness(gesture)
        case .media: SystemKeyController.performMedia(gesture)
        case .missionControl: applications.perform(gesture)
        case let .keyboard(configuration): SystemKeyController.performKeyboard(gesture, configuration: configuration)
        case .scroll, .adapter, .none: break
        }
    }

    func cancelAll() {
        hud.hide()
        scroll.cancel()
        applications.cancel()
    }

    func perform(_ hostAction: DialAdapterHostAction) { SystemKeyController.perform(hostAction) }
}
