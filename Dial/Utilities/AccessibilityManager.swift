import AppKit
import ApplicationServices
import Observation

@MainActor
@Observable
final class AccessibilityManager {
    static let shared = AccessibilityManager()

    private(set) var isTrusted = false

    private var monitoringTask: Task<Void, Never>?

    private init() {
        refresh()
        self.monitoringTask = Task { [weak self] in
            let notifications = DistributedNotificationCenter.default().notifications(
                named: .accessibilityPermissionsChanged
            )
            for await _ in notifications {
                try? await Task.sleep(for: .milliseconds(250))
                self?.refresh()
            }
        }
    }

    func refresh() {
        isTrusted = AXIsProcessTrusted()
    }

    func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.refresh()
            try? await Task.sleep(for: .seconds(1))
            self?.refresh()
        }
    }
}

private extension Notification.Name {
    static let accessibilityPermissionsChanged = Notification.Name(
        "com.apple.accessibility.api"
    )
}
