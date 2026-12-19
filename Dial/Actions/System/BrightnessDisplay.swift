import AppKit
import CoreGraphics

nonisolated enum BrightnessTarget: Codable, Hashable, Sendable {
    case underCursor, main, builtIn, all
    case display(UUID)

    func resolve(
        in displays: [BrightnessDisplay], main: CGDirectDisplayID, cursor: CGDirectDisplayID?
    ) -> [BrightnessDisplay] {
        switch self {
        case .underCursor: return displays.filter { $0.id == cursor }
        case .main: return displays.filter { $0.id == main }
        case .builtIn: return displays.filter(\.isBuiltIn)
        case let .display(uuid):
            let matches = displays.filter { $0.uuid == uuid }
            return matches.count == 1 ? matches : []
        case .all:
            var ordered = displays
            if let index = ordered.firstIndex(where: { $0.id == (cursor ?? main) }) { ordered.swapAt(0, index) }
            return ordered
        }
    }

    @MainActor func snapshot() -> [BrightnessDisplay] {
        let point = NSEvent.mouseLocation
        let cursor = NSScreen.screens.first { $0.frame.contains(point) }?.brightnessDisplayID
        return resolve(in: BrightnessDisplay.connected, main: CGMainDisplayID(), cursor: cursor)
    }
}

nonisolated struct BrightnessDisplay: Equatable, Sendable {
    let id: CGDirectDisplayID
    let uuid: UUID
    let name: String
    let isBuiltIn: Bool

    @MainActor static var connected: [Self] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.brightnessDisplayID, let uuid = identity(of: id) else { return nil }
            return Self(id: id, uuid: uuid, name: screen.localizedName, isBuiltIn: CGDisplayIsBuiltin(id) != 0)
        }
    }

    var isCurrent: Bool { CGDisplayIsActive(id) != 0 && Self.identity(of: id) == uuid }

    private static func identity(of id: CGDirectDisplayID) -> UUID? {
        guard let value = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return UUID(uuidString: CFUUIDCreateString(nil, value) as String)
    }
}

private extension NSScreen {
    var brightnessDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
