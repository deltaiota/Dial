import Defaults
import Foundation

extension Defaults.Keys {
    static let globalDirectionReversed = Key<Bool>("globalDirectionReversed", default: false)
    static let globalSensitivity = Key<Double>("globalSensitivity", default: 10)
    static let globalHapticsEnabled = Key<Bool>("globalHapticsEnabled", default: true)

    static let systemActions = Key<[DialAction]>("systemActions", default: SystemActionCatalog.defaults)
    static let activeActionIDs = Key<[UUID]>(
        "activeActionIDs",
        default: SystemActionCatalog.defaults.map(\.id)
    )
    static let currentActionID = Key<UUID?>("currentActionID", default: SystemActionCatalog.scrollID)
    static let applicationActionIDs = Key<[String: [UUID]]>("applicationActionIDs", default: [:])

    static let dialMenuAtCursor = Key<Bool>("dialMenuAtCursor", default: true)
    static let dialMenuThickness = Key<Double>("dialMenuThickness", default: 24)
    static let dialMenuCornerRadius = Key<Double>("dialMenuCornerRadius", default: 50)
    static let showSettingsInspector = Key<Bool>("showSettingsInspector", default: true)
    static let hideMenuBarIcon = Key<Bool>("hideMenuBarIcon", default: false)
}
