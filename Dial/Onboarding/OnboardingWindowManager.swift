import AppKit
import Luminare

@MainActor
final class OnboardingWindowManager {
    static let shared = OnboardingWindowManager()

    private let completionStore: OnboardingCompletionStore
    private var window: LuminareWindow?
    private var model: OnboardingModel?
    private var closeObserver: NSObjectProtocol?

    init(completionStore: OnboardingCompletionStore = .init()) {
        self.completionStore = completionStore
    }

    var isPresented: Bool { window != nil }

    func needsSetup() -> Bool {
        completionStore.prepareForLaunch()
    }

    func show() {
        if let window {
            window.showAccessoryWindow()
            model?.refresh()
            return
        }

        let model = OnboardingModel(completionStore: completionStore) { [weak self] in
            self?.close()
        }
        let window = LuminareWindow {
            OnboardingView(model: model)
        }
        window.title = String(localized: "Set up Dial")
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        self.model = model
        self.window = window

        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowWillClose() }
        }

        DialController.shared.beginOnboardingCapture(model)
        window.showAccessoryWindow()
        WindowEffects.setBackgroundBlur(20, on: window)
    }

    func close() {
        window?.close()
    }

    private func windowWillClose() {
        let closingModel = model
        window = nil
        model = nil
        DialController.shared.endOnboardingCapture()
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
        closeObserver = nil
        if closingModel?.isFinished == false {
            closingModel?.skip()
        }
    }
}
