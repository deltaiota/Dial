@testable import Dial
import SwiftUI
import Testing

@MainActor
struct ThemeColorControllerTests {
    @Test("System mode uses the system accent")
    func systemModeUsesSystemAccent() {
        let accent = Color.orange
        let color = ThemeColorController.resolveColor(
            mode: .system,
            customColor: .red,
            systemAccent: accent
        )

        #expect(color == accent)
    }

    @Test("System mode defaults to the app blue")
    func systemModeDefaultsToAppBlue() {
        let color = ThemeColorController.resolveColor(
            mode: .system,
            customColor: .red
        )

        #expect(color == .blue)
    }

    @Test("Custom mode uses the selected color")
    func customModeUsesSelectedColor() {
        let color = ThemeColorController.resolveColor(
            mode: .custom,
            customColor: .red
        )

        #expect(color == .red)
    }
}
