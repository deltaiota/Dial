import ApplicationServices
@testable import Dial
import Testing

@MainActor
struct AccessibilityManagerTests {
    @Test func refreshMatchesCurrentProcessTrust() {
        let manager = AccessibilityManager.shared
        manager.refresh()

        #expect(manager.isTrusted == AXIsProcessTrusted())
    }
}
