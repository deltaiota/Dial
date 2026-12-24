import AppKit

struct ActionTarget: Equatable {
    let bundleIdentifier: String?
    let processIdentifier: pid_t
    @MainActor var version: String? {
        NSRunningApplication(processIdentifier: processIdentifier)?.bundleURL
            .flatMap(Bundle.init(url:))?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    @MainActor static func frontmost() -> Self? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return Self(bundleIdentifier: app.bundleIdentifier, processIdentifier: app.processIdentifier)
    }
}
