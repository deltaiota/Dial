@testable import Dial
import Foundation
import Testing

@MainActor
struct OnboardingInputCaptureTests {
    private final class CompletionStore: OnboardingCompletionStoring {
        var isComplete = false
        var completionCount = 0

        func markComplete() {
            isComplete = true
            completionCount += 1
        }
    }

    private func makeModel(store: CompletionStore = .init()) -> OnboardingModel {
        OnboardingModel(
            completionStore: store,
            environment: .init(
                deviceIsConnected: { true },
                reconnectDevice: {},
                accessibilityIsGranted: { true },
                requestAccessibility: {},
                playHaptic: {},
                sensitivity: { 1 },
                setSensitivity: { _ in },
                hapticsEnabled: { true },
                setHapticsEnabled: { _ in },
                launchAtLoginEnabled: { false },
                setLaunchAtLoginEnabled: { _ in }
            )
        )
    }

    @Test func capturedRotationUsesDegreeThresholdsAndWraps() {
        let model = makeModel()
        let capture = OnboardingInputCapture(model: model)

        capture.receive(report(degrees: 23))
        #expect(model.selectedStep == .device)
        capture.receive(report(degrees: 25))
        #expect(model.selectedStep == .sensitivity)
        #expect(model.selectionPosition == 2)
        capture.receive(report(degrees: -72))
        #expect(model.selectedStep == .finish)
        #expect(model.selectionPosition == -1)
    }

    @Test func physicalClickPreservesPressFeedbackAndEntersSensitivityEditing() {
        let model = makeModel()
        let capture = OnboardingInputCapture(model: model)
        model.select(.sensitivity)

        capture.receive(report(down: true))
        #expect(model.buttonDown)
        #expect(!model.isEditingSensitivity)

        capture.receive(report())
        #expect(!model.buttonDown)
        #expect(model.isEditingSensitivity)
    }

    @Test func sensitivityEditUsesFineDegreeThresholdAndClickToExit() {
        var sensitivity = 1.0
        let model = OnboardingModel(
            completionStore: CompletionStore(),
            environment: .init(
                deviceIsConnected: { true },
                reconnectDevice: {},
                accessibilityIsGranted: { true },
                requestAccessibility: {},
                playHaptic: {},
                sensitivity: { sensitivity },
                setSensitivity: { sensitivity = $0 },
                hapticsEnabled: { true },
                setHapticsEnabled: { _ in },
                launchAtLoginEnabled: { false },
                setLaunchAtLoginEnabled: { _ in }
            )
        )
        let capture = OnboardingInputCapture(model: model)
        model.select(.sensitivity)
        capture.receive(report(down: true))
        capture.receive(report())

        capture.receive(report(degrees: 2))
        #expect(sensitivity == 1)
        capture.receive(report(degrees: 1))
        #expect(abs(sensitivity - 1.1) < 0.001)

        capture.receive(report(down: true))
        capture.receive(report())
        #expect(!model.isEditingSensitivity)
    }

    @Test func interruptedPressCannotConfirmAfterReconnection() {
        let model = makeModel()
        let capture = OnboardingInputCapture(model: model)
        model.select(.finish)
        capture.receive(report(down: true))
        capture.reset()
        capture.receive(report())
        #expect(!model.isFinished)
        #expect(!model.buttonDown)
    }

    @Test func finishCommandCompletesOnlyOnce() {
        let store = CompletionStore()
        var callbackCount = 0
        let model = OnboardingModel(
            completionStore: store,
            environment: .init(
                deviceIsConnected: { true },
                reconnectDevice: {},
                accessibilityIsGranted: { true },
                requestAccessibility: {},
                playHaptic: {},
                sensitivity: { 1 },
                setSensitivity: { _ in },
                hapticsEnabled: { true },
                setHapticsEnabled: { _ in },
                launchAtLoginEnabled: { false },
                setLaunchAtLoginEnabled: { _ in }
            ),
            didFinish: { callbackCount += 1 }
        )
        model.select(.finish)

        model.activateSelection()
        model.activateSelection()
        model.skip()

        #expect(model.isFinished)
        #expect(store.isComplete)
        #expect(store.completionCount == 1)
        #expect(callbackCount == 1)
    }

    private func report(degrees: Int = 0, down: Bool = false) -> SurfaceDialReport {
        SurfaceDialReport(
            buttonState: down ? .pressed : .released,
            rotationDelta: degrees,
            timestamp: 0,
            bytes: Data()
        )
    }
}
