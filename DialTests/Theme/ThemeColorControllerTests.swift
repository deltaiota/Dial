@testable import Dial
import SwiftUI
import Testing

@MainActor
struct ThemeColorControllerTests {
    @Test("System solid uses one accent color")
    func systemSolidUsesAccent() {
        let colors = ThemeColorController.resolveColors(
            mode: .system,
            usesGradient: false,
            customPrimary: .red,
            customSecondary: .green,
            systemAccent: .orange,
            systemSecondary: .purple
        )

        #expect(colors == .init(primary: .orange, secondary: .orange))
    }

    @Test("System gradient uses blended secondary")
    func systemGradientUsesSecondary() {
        let colors = ThemeColorController.resolveColors(
            mode: .system,
            usesGradient: true,
            customPrimary: .red,
            customSecondary: .green,
            systemAccent: .orange,
            systemSecondary: .purple
        )

        #expect(colors == .init(primary: .orange, secondary: .purple))
    }

    @Test("Custom gradient uses both selected colors")
    func customGradientUsesSelectedColors() {
        let colors = ThemeColorController.resolveColors(
            mode: .custom,
            usesGradient: true,
            customPrimary: .red,
            customSecondary: .green
        )

        #expect(colors == .init(primary: .red, secondary: .green))
    }
}
