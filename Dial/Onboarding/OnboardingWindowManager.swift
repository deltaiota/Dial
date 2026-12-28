import AppKit
import Luminare
import SwiftUI

@MainActor
final class OnboardingWindowManager {
    static let shared = OnboardingWindowManager()

    private let completionStore: OnboardingCompletionStore
    private var controller: LuminareWindowController?
    private var model: OnboardingModel?

    init(completionStore: OnboardingCompletionStore = .init()) {
        self.completionStore = completionStore
    }

    var isPresented: Bool { controller?.window != nil }

    func needsSetup() -> Bool {
        completionStore.prepareForLaunch()
    }

    func show() {
        if let controller {
            controller.show()
            model?.refresh()
            return
        }

        let model = OnboardingModel(completionStore: completionStore) { [weak self] in
            self?.close()
        }
        let controller = LuminareWindowController(onShow: { window in
            window.title = String(localized: "Set up Dial")
            window.backgroundColor = .windowBackgroundColor
            WindowEffects.setBackgroundBlur(20, on: window)
        }, onClose: { [weak self] in
            self?.controller = nil
            self?.model = nil
            DialController.shared.endOnboardingCapture()
            if !model.isFinished { model.skip() }
        }) {
            OnboardingView(model: model)
        }
        self.model = model
        self.controller = controller
        DialController.shared.beginOnboardingCapture(model)
        controller.show()
    }

    func close() {
        controller?.close()
    }
}
