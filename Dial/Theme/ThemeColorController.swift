import AppKit
import Defaults
import Observation
import SwiftUI

@MainActor
@Observable
final class ThemeColorController {
    static let shared = ThemeColorController()

    private(set) var primary: Color
    private(set) var secondary: Color

    @ObservationIgnored private var observationTask: Task<Void, Never>?

    private init() {
        self.primary = Defaults[.lastUsedThemeColorPrimary]
        self.secondary = Defaults[.lastUsedThemeColorSecondary]
        observePreferences()
    }

    deinit {
        observationTask?.cancel()
    }

    var menuStyle: AnyShapeStyle {
        if Defaults[.themeUsesGradient] {
            AnyShapeStyle(
                AngularGradient(
                    colors: [primary, secondary, primary],
                    center: .center
                )
            )
        } else {
            AnyShapeStyle(primary)
        }
    }

    func refresh() {
        let colors = Self.resolveColors(
            mode: Defaults[.themeColorMode],
            usesGradient: Defaults[.themeUsesGradient],
            customPrimary: Defaults[.customThemeColorPrimary],
            customSecondary: Defaults[.customThemeColorSecondary]
        )
        primary = colors.primary
        secondary = colors.secondary
        Defaults[.lastUsedThemeColorPrimary] = colors.primary
        Defaults[.lastUsedThemeColorSecondary] = colors.secondary
    }

    static func resolveColors(
        mode: ThemeColorMode,
        usesGradient: Bool,
        customPrimary: Color,
        customSecondary: Color,
        systemAccent: Color = Color(nsColor: .controlAccentColor),
        systemSecondary: Color = Color(nsColor: .systemGray)
    ) -> (primary: Color, secondary: Color) {
        let primary = mode == .system ? systemAccent : customPrimary
        let gradientColor = mode == .system ? systemSecondary : customSecondary
        let secondary = usesGradient ? gradientColor : primary
        return (primary, secondary)
    }

    private func observePreferences() {
        observationTask = Task { [weak self] in
            guard let self else { return }
            for await _ in Defaults.updates(
                .themeColorMode,
                .themeUsesGradient,
                .customThemeColorPrimary,
                .customThemeColorSecondary
            ) {
                guard !Task.isCancelled else { return }
                refresh()
            }
        }
    }
}
