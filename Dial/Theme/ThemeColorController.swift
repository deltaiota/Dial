import AppKit
import Defaults
import Observation
import SwiftUI

@MainActor
@Observable
final class ThemeColorController {
    struct ResolvedColors: Equatable {
        let primary: Color
        let secondary: Color
    }

    static let shared = ThemeColorController()

    private(set) var primary: Color
    private(set) var secondary: Color

    @ObservationIgnored private var systemColorTask: Task<Void, Never>?
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    private init() {
        let colors = Self.resolveColors(
            mode: Defaults[.themeColorMode],
            usesGradient: Defaults[.themeUsesGradient],
            customPrimary: Defaults[.customThemeColorPrimary],
            customSecondary: Defaults[.customThemeColorSecondary]
        )
        self.primary = colors.primary
        self.secondary = colors.secondary
        persist(colors)
        self.systemColorTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: NSColor.systemColorsDidChangeNotification) {
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
        observePreferences()
    }

    deinit {
        systemColorTask?.cancel()
        observationTask?.cancel()
    }

    var accentStyle: AnyShapeStyle {
        if primary == secondary {
            return AnyShapeStyle(primary)
        }
        return AnyShapeStyle(
            LinearGradient(
                colors: [primary, secondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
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
        persist(colors)
    }

    static func resolveColors(
        mode: ThemeColorMode,
        usesGradient: Bool,
        customPrimary: Color,
        customSecondary: Color,
        systemAccent: Color = .accentColor,
        systemSecondary: Color = Color(nsColor: NSColor.controlAccentColor.blended(withFraction: 0.5, of: .black)!)
    ) -> ResolvedColors {
        let primary = mode == .system ? systemAccent : customPrimary
        let gradientColor = mode == .system ? systemSecondary : customSecondary
        return ResolvedColors(
            primary: primary,
            secondary: usesGradient ? gradientColor : primary
        )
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

    private func persist(_ colors: ResolvedColors) {
        Defaults[.lastUsedThemeColorPrimary] = colors.primary
        Defaults[.lastUsedThemeColorSecondary] = colors.secondary
    }
}
