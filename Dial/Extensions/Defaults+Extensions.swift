import Defaults
import Foundation
import SwiftUI

extension Defaults.Keys {
    private static var actionSuite: UserDefaults {
        #if DEBUG
            if DialApp.isTestHost { return UserDefaults(suiteName: "d.iota.DialTests.actions")! }
        #endif
        return .standard
    }

    static let globalDirectionReversed = Key<Bool>("globalDirectionReversed", default: false)
    static let globalHapticsEnabled = Key<Bool>("globalHapticsEnabled", default: true, suite: actionSuite)
    static let actionsDirectionReversed = Key<Bool>("actionsDirectionReversed", default: false)
    static let steppedActionStepsPerRotation = Key<Double>(
        "steppedActionStepsPerRotation",
        default: SteppedRotationConfiguration.defaultStepsPerRotation
    )

    static let gesturePressDelayMilliseconds = Key<Double>("gesturePressDelayMilliseconds", default: 250)
    static let gestureDoubleClickIntervalMilliseconds = Key<Double>(
        "gestureDoubleClickIntervalMilliseconds",
        default: 300
    )

    static let mediaDestination = Key<MediaDestination>("mediaDestination", default: .automatic, suite: actionSuite)
    static let applicationProfiles = Key<[String: ActionProfile]>("applicationProfiles", default: [:], suite: actionSuite)
    static let applicationSelections = Key<[String: UUID]>("applicationSelections", default: [:], suite: actionSuite)
    static let systemActions = Key<[DialAction]>("systemActions", default: SystemActionCatalog.defaults, suite: actionSuite)
    static let activeActionIDs = Key<[UUID]>(
        "activeActionIDs",
        default: SystemActionCatalog.defaults.map(\.id),
        suite: actionSuite
    )
    static let currentActionID = Key<UUID?>("currentActionID", default: SystemActionCatalog.scrollID, suite: actionSuite)
    static let applicationActionIDs = Key<[String: [UUID]]>("applicationActionIDs", default: [:], suite: actionSuite)

    static let dialMenuAtCursor = Key<Bool>("dialMenuAtCursor", default: true)
    static let hudPosition = Key<HUDPosition>("hudPosition", default: .bottom)
    static let dialMenuSensitivity = Key<Double>("dialMenuSensitivity", default: DialGestureRecognizer.defaultMenuSensitivity)
    static let dialMenuStageSize = Key<Double>("dialMenuStageSize", default: 112)
    static let dialMenuThickness = Key<Double>("dialMenuThicknessV3", default: 44)
    static let dialMenuRotationMode = Key<DialMenuRotationMode>("dialMenuRotationMode", default: .selectionFan)
    static let themeColorMode = Key<ThemeColorMode>("themeColorMode", default: .system)
    static let customThemeColorPrimary = Key<Color>("customThemeColorPrimary", default: .blue)
    static let themeUsesGradient = Key<Bool>("themeUsesGradientV2", default: false)
    static let customThemeColorSecondary = Key<Color>("customThemeColorSecondaryV2", default: .purple)
    static let lastUsedThemeColorSecondary = Key<Color>("lastUsedThemeColorSecondaryV2", default: .blue)
    static let lastUsedThemeColorPrimary = Key<Color>("lastUsedThemeColorPrimary", default: .accentColor)

    static let showSettingsInspector = Key<Bool>("showSettingsInspector", default: true)
    static let hideMenuBarIcon = Key<Bool>("hideMenuBarIcon", default: false)
}
