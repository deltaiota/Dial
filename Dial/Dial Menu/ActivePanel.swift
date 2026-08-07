import AppKit

@MainActor
final class ActivePanel: NSPanel {
    @objc dynamic var hasKeyAppearance: Bool {
        true
    }

    @objc dynamic var hasActiveAppearance: Bool {
        true
    }
}
