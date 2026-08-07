import ApplicationServices
import Observation

@MainActor
@Observable
final class AccessibilityManager {
    static let shared = AccessibilityManager()

    private(set) var isTrusted = false

    private init() {
        refresh()
    }

    func refresh() {
        let options = ["AXTrustedCheckOptionPrompt": false] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
    }

    func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
    }
}
