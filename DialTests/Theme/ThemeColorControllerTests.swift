@testable import Dial
import SwiftUI
import Testing

@MainActor
struct ThemeColorControllerTests {
    @Test("Disabled gradients use one color")
    func disabledGradientUsesPrimaryColor() {
        let primary = Color.red
        let colors = ThemeColorController.resolveColors(
            mode: .custom,
            usesGradient: false,
            customPrimary: primary,
            customSecondary: .blue
        )

        #expect(colors.primary == primary)
        #expect(colors.secondary == primary)
    }

    @Test("System mode uses the system gradient colors")
    func systemModeUsesSystemColors() {
        let accent = Color.orange
        let secondary = Color.green
        let colors = ThemeColorController.resolveColors(
            mode: .system,
            usesGradient: true,
            customPrimary: .red,
            customSecondary: .blue,
            systemAccent: accent,
            systemSecondary: secondary
        )

        #expect(colors.primary == accent)
        #expect(colors.secondary == secondary)
    }

    @Test("Custom gradient preserves both colors")
    func customGradientPreservesBothColors() {
        let colors = ThemeColorController.resolveColors(
            mode: .custom,
            usesGradient: true,
            customPrimary: .red,
            customSecondary: .blue
        )

        #expect(colors.primary == .red)
        #expect(colors.secondary == .blue)
    }
}
