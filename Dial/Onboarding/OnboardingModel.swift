import Defaults
import DialAdapterKit
import Foundation
import LaunchAtLogin
import Observation
import SFSafeSymbols
import TranslateKit

protocol OnboardingCompletionStoring: AnyObject {
    var isComplete: Bool { get }
    func markComplete()
}

final class OnboardingCompletionStore: OnboardingCompletionStoring {
    static let completionKey = "onboarding.p6.completed"

    private let defaults: UserDefaults
    private let domainName: String?

    init(defaults: UserDefaults = .standard, domainName: String? = Bundle.main.bundleIdentifier) {
        self.defaults = defaults
        self.domainName = domainName
    }

    /// Missing state is only a first run when the app has no persistent preferences yet.
    /// This migrates existing installations without interrupting them.
    func prepareForLaunch() -> Bool {
        if defaults.object(forKey: Self.completionKey) != nil { return !isComplete }
        let persistentDomain = domainName.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        let appKitPrefixes = ["Apple", "NS"]
        let existingInstallation = persistentDomain.keys.contains { key in
            !appKitPrefixes.contains(where: key.hasPrefix)
        }
        defaults.set(existingInstallation, forKey: Self.completionKey)
        return !existingInstallation
    }

    var isComplete: Bool {
        defaults.bool(forKey: Self.completionKey)
    }

    func markComplete() {
        defaults.set(true, forKey: Self.completionKey)
    }
}

@MainActor
struct OnboardingEnvironment {
    var deviceIsConnected: () -> Bool
    var reconnectDevice: () -> Void
    var accessibilityIsGranted: () -> Bool
    var requestAccessibility: () -> Void
    var playHaptic: () -> Void
    var sensitivity: () -> Double
    var setSensitivity: (Double) -> Void
    var hapticsEnabled: () -> Bool
    var setHapticsEnabled: (Bool) -> Void
    var launchAtLoginEnabled: () -> Bool
    var setLaunchAtLoginEnabled: (Bool) -> Void

    static let live = Self(
        deviceIsConnected: {
            if case .connected = SurfaceDialDevice.shared.connectionState { true } else { false }
        },
        reconnectDevice: { SurfaceDialDevice.shared.reconnect() },
        accessibilityIsGranted: { AccessibilityManager.shared.isTrusted },
        requestAccessibility: { AccessibilityManager.shared.request() },
        playHaptic: { SurfaceDialDevice.shared.playSteppedHaptic() },
        sensitivity: { Defaults[.dialMenuSensitivity] },
        setSensitivity: { Defaults[.dialMenuSensitivity] = $0 },
        hapticsEnabled: { Defaults[.globalHapticsEnabled] },
        setHapticsEnabled: { Defaults[.globalHapticsEnabled] = $0 },
        launchAtLoginEnabled: { LaunchAtLogin.isEnabled },
        setLaunchAtLoginEnabled: { LaunchAtLogin.isEnabled = $0 }
    )
}

@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable, Identifiable {
        case device
        case accessibility
        case sensitivity
        case haptics
        case launchAtLogin
        case finish

        var id: Self { self }

        var title: String {
            switch self {
            case .device: String(localized: "Connect Surface Dial")
            case .accessibility: String(localized: "Allow Accessibility")
            case .sensitivity: String(localized: "Set Sensitivity")
            case .haptics: String(localized: "Choose Haptics")
            case .launchAtLogin: String(localized: "Launch at Login")
            case .finish: String(localized: "Start Using Dial")
            }
        }

        var detail: String {
            switch self {
            case .device: String(localized: "Turn on Surface Dial, then connect or reconnect it.")
            case .accessibility: String(localized: "Accessibility lets Dial control the app under the pointer.")
            case .sensitivity: String(localized: "Turn to adjust sensitivity. Click again when it feels right.")
            case .haptics: String(localized: "Click to turn physical feedback on or off.")
            case .launchAtLogin: String(localized: "Click to choose whether Dial starts when you sign in.")
            case .finish: String(localized: "Your settings are ready. You can change them at any time.")
            }
        }

        var symbol: SFSymbol {
            switch self {
            case .device: .hockeyPuckFill
            case .accessibility: .checkmarkSealFill
            case .sensitivity: .rotateRight
            case .haptics: .waveformPath
            case .launchAtLogin: .arrowClockwise
            case .finish: .checkmarkCircleFill
            }
        }

        var action: DialAction {
            DialAction(
                name: title,
                symbol: symbol,
                kind: .none,
                inputDescriptions: self == .finish ? [] : [
                    .init(input: .click, title: #tk("Click"), description: #tk("Select this setup step."))
                ],
                commandDismissal: self == .finish ? .dismiss : nil
            )
        }
    }

    private(set) var selectedIndex = 0
    private(set) var selectionPosition = 0
    var deviceIsConnected: Bool { environment.deviceIsConnected() }
    var accessibilityIsGranted: Bool { environment.accessibilityIsGranted() }
    private(set) var launchAtLogin = false
    private(set) var isFinished = false
    private(set) var buttonDown = false
    private(set) var isEditingSensitivity = false

    @ObservationIgnored private let completionStore: any OnboardingCompletionStoring
    @ObservationIgnored private let environment: OnboardingEnvironment
    @ObservationIgnored private let didFinish: () -> Void

    let actions = Step.allCases.map(\.action)

    init(
        completionStore: any OnboardingCompletionStoring = OnboardingCompletionStore(),
        environment: OnboardingEnvironment = .live,
        didFinish: @escaping () -> Void = {}
    ) {
        self.completionStore = completionStore
        self.environment = environment
        self.didFinish = didFinish
        refresh()
    }

    var selectedStep: Step {
        Step(rawValue: selectedIndex) ?? .device
    }

    func select(_ step: Step) {
        if step != .sensitivity { isEditingSensitivity = false }
        selectedIndex = step.rawValue
        selectionPosition = step.rawValue
    }

    func move(_ delta: Int) {
        guard delta != 0 else { return }
        selectionPosition += delta
        let count = Step.allCases.count
        selectedIndex = (selectionPosition % count + count) % count
    }

    func setButtonDown(_ pressed: Bool) {
        buttonDown = pressed
    }

    func rotate(_ steps: Int) {
        guard steps != 0 else { return }
        if isEditingSensitivity {
            let value = min(10, max(0.1, environment.sensitivity() + Double(steps) * 0.1))
            environment.setSensitivity(value)
        } else {
            move(steps)
        }
    }

    func refresh() {
        AccessibilityManager.shared.refresh()
        launchAtLogin = environment.launchAtLoginEnabled()
    }

    func activateSelection() {
        switch selectedStep {
        case .device:
            if deviceIsConnected { move(1) } else { environment.reconnectDevice() }
        case .accessibility:
            if accessibilityIsGranted { move(1) } else { environment.requestAccessibility() }
        case .sensitivity:
            isEditingSensitivity.toggle()
        case .haptics:
            let enabled = !environment.hapticsEnabled()
            environment.setHapticsEnabled(enabled)
            if enabled { environment.playHaptic() }
        case .launchAtLogin:
            environment.setLaunchAtLoginEnabled(!environment.launchAtLoginEnabled())
            launchAtLogin = environment.launchAtLoginEnabled()
        case .finish:
            finish()
        }
    }

    func testHaptic() {
        environment.playHaptic()
    }

    func skip() {
        finish()
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        completionStore.markComplete()
        didFinish()
    }
}
