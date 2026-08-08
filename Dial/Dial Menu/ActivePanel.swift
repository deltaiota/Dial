import AppKit

@MainActor
final class ActivePanel: NSPanel {
    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    @objc dynamic var hasKeyAppearance: Bool {
        true
    }

    @objc dynamic var hasActiveAppearance: Bool {
        true
    }
}
