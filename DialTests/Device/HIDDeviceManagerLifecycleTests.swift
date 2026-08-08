@testable import Dial
import Testing

@MainActor
struct HIDDeviceManagerLifecycleTests {
    @Test func repeatedReconnectsDoNotOverlapManagers() async {
        let device = SurfaceDialDevice.shared
        if device.connectionState == .stopped {
            device.start()
        }

        for _ in 0 ..< 8 {
            device.reconnect()
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(300))

        if case let .failed(failure) = device.connectionState {
            Issue.record("Reconnect failed: \(failure.operation.rawValue) \(failure.code)")
        }
    }
}
