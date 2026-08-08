import Defaults
import Observation
import SwiftUI

@MainActor
@Observable
final class ThemeColorController {
    static let shared = ThemeColorController()

    private(set) var primary: Color

    @ObservationIgnored private var observationTask: Task<Void, Never>?

    private init() {
        self.primary = Self.resolveColor(
            mode: Defaults[.themeColorMode],
            customColor: Defaults[.customThemeColorPrimary]
        )
        Defaults[.lastUsedThemeColorPrimary] = primary
        observePreferences()
    }

    deinit {
        observationTask?.cancel()
    }

    func refresh() {
        let color = Self.resolveColor(
            mode: Defaults[.themeColorMode],
            customColor: Defaults[.customThemeColorPrimary]
        )
        primary = color
        Defaults[.lastUsedThemeColorPrimary] = color
    }

    static func resolveColor(
        mode: ThemeColorMode,
        customColor: Color,
        systemAccent: Color = .blue
    ) -> Color {
        mode == .system ? systemAccent : customColor
    }

    private func observePreferences() {
        observationTask = Task { [weak self] in
            guard let self else { return }
            for await _ in Defaults.updates(
                .themeColorMode,
                .customThemeColorPrimary
            ) {
                guard !Task.isCancelled else { return }
                refresh()
            }
        }
    }
}
