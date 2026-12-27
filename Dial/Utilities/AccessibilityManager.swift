import AppKit
import ApplicationServices
import Observation

enum AccessibilityPermission {
    case accessibility, protectionOverride

    static var current: Self {
        if #available(macOS 27, *) { .protectionOverride } else { .accessibility }
    }

    var name: String {
        switch self {
        case .accessibility: String(localized: "Accessibility access")
        case .protectionOverride: String(localized: "System & App Protection Override")
        }
    }

    var prompt: String {
        switch self {
        case .accessibility: String(localized: "Allow Accessibility")
        case .protectionOverride: name
        }
    }
}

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
