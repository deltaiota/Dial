import Foundation
import SFSafeSymbols
import TranslateKit

nonisolated enum SystemActionCatalog {
    static let scrollID = UUID(uuidString: "9E0BE888-B5AE-4C3E-891C-1586629A374D")!
    static let volumeID = UUID(uuidString: "E744E397-DA81-416C-AF85-872C8CD80CBC")!
    static let brightnessID = UUID(uuidString: "988840A7-FD62-445B-99DE-8E179C03B12C")!
    static let mediaID = UUID(uuidString: "51E48576-2170-4029-B81F-6B8C6B4D6386")!
    static let missionControlID = UUID(uuidString: "BB756843-77D6-4301-9850-A4B12996D264")!

    static let defaults: [DialAction] = [
        .init(
            id: scrollID,
            name: #tk("Scroll"),
            symbol: .arrowUpAndDown,
            kind: .scroll(.init())
        ),
        .init(
            id: volumeID,
            name: #tk("Volume"),
            symbol: .speakerWave2Fill,
            kind: .volume
        ),
        .init(
            id: brightnessID,
            name: #tk("Brightness"),
            symbol: .sunMaxFill,
            kind: .brightness
        ),
        .init(
            id: mediaID,
            name: #tk("Media"),
            symbol: .playpauseFill,
            kind: .media
        ),
        .init(
            id: missionControlID,
            name: #tk("Applications"),
            symbol: .squareOnSquare,
            kind: .missionControl
        )
    ]
}
