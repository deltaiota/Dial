import Foundation

@MainActor
final class OnboardingInputCapture {
    private let model: OnboardingModel
    private var accumulatedTenths = 0
    private var editing = false

    init(model: OnboardingModel) {
        self.model = model
    }

    func receive(_ report: SurfaceDialReport) {
        let pressed = report.buttonState == .pressed
        if pressed != model.buttonDown {
            reset()
            model.setButtonDown(pressed)
            if !pressed { model.activateSelection() }
            return
        }
        guard !pressed else { return }
        if editing != model.isEditingSensitivity {
            editing = model.isEditingSensitivity
            accumulatedTenths = 0
        }
        let threshold = editing ? 30 : 240
        accumulatedTenths += report.rotationTenths
        let steps = accumulatedTenths / threshold
        accumulatedTenths %= threshold
        model.rotate(steps)
    }

    func reset() {
        accumulatedTenths = 0
        model.setButtonDown(false)
    }
}
