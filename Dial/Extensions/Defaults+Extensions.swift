import Defaults
import Foundation
import SwiftUI

extension Defaults.Keys {
    static let globalDirectionReversed = Key<Bool>("globalDirectionReversed", default: false)
    static let globalHapticsEnabled = Key<Bool>("globalHapticsEnabled", default: true)

    static let systemActions = Key<[DialAction]>("systemActions", default: SystemActionCatalog.defaults)
    static let activeActionIDs = Key<[UUID]>(
        "activeActionIDs",
        default: SystemActionCatalog.defaults.map(\.id)
    )
    static let currentActionID = Key<UUID?>("currentActionID", default: SystemActionCatalog.scrollID)
    static let applicationActionIDs = Key<[String: [UUID]]>("applicationActionIDs", default: [:])

    static let dialMenuAtCursor = Key<Bool>("dialMenuAtCursor", default: true)
    static let dialMenuSensitivity = Key<Double>("dialMenuSensitivity", default: 2)
    static let dialMenuThickness = Key<Double>("dialMenuThickness", default: 24)
    static let dialMenuCornerRadius = Key<Double>("dialMenuCornerRadius", default: 50)
    static let themeColorMode = Key<ThemeColorMode>("themeColorMode", default: .system)
    static let themeUsesGradient = Key<Bool>("themeUsesGradient", default: true)
    static let customThemeColorPrimary = Key<Color>("customThemeColorPrimary", default: .blue)
    static let customThemeColorSecondary = Key<Color>("customThemeColorSecondary", default: .purple)
    static let lastUsedThemeColorPrimary = Key<Color>("lastUsedThemeColorPrimary", default: .accentColor)
    static let lastUsedThemeColorSecondary = Key<Color>("lastUsedThemeColorSecondary", default: .gray)

    static let showSettingsInspector = Key<Bool>("showSettingsInspector", default: true)
    static let hideMenuBarIcon = Key<Bool>("hideMenuBarIcon", default: false)
}
