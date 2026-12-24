import DialAdapterKit
import SFSafeSymbols
import SwiftUI

#if DEBUG
    #Preview("Spatial Preview") { SpatialPreview() }

    #Preview("Selection Fan") {
        DialMenuContentView(
            actions: SystemActionCatalog.defaults,
            selectedIndex: 1,
            selectionPosition: 1,
            rotationMode: .selectionFan
        )
        .padding(24)
    }

    #Preview("Rotating Dial Pan") {
        DialMenuContentView(
            actions: SystemActionCatalog.defaults,
            selectedIndex: 1,
            selectionPosition: 1,
            rotationMode: .dialPan
        )
        .padding(24)
    }

    #Preview("HUD to Menu") {
        @Previewable @State var expanded = false
        @Previewable @State var progress = 0.64
        VStack {
            HStack {
                ForEach(0 ..< 3) { index in
                    let hud: ActionHUD = switch index {
                    case 0: .gauge(.volume(level: Float(progress), muted: false))
                    case 1: .steps(symbol: .keyboard, detents: .init(position: Int(progress * 12), count: 12))
                    default: .color(.init(.init(turns: progress)))
                    }
                    DialMenuContentView(
                        actions: SystemActionCatalog.defaults,
                        selectedIndex: 1,
                        selectionPosition: 1,
                        rotationMode: .selectionFan,
                        hud: expanded ? nil : hud
                    )
                }
            }
            Slider(value: $progress).accessibilityLabel("Progress")
            Toggle("Dial Menu", isOn: $expanded)
        }
        .padding(24)
    }

    #Preview("Media HUD") {
        @Previewable @State var position = 3723.0
        @Previewable @State var isPlaying = true
        @Previewable @State var showsNotice = false
        let duration = 7384.0
        let hud: ActionHUD = showsNotice
            ? .mediaNotice(.needsAccess)
            : .playback(.init(
                itemID: "Preview",
                position: position,
                duration: duration,
                isPlaying: isPlaying
            ))

        VStack {
            DialMenuContentView(
                actions: SystemActionCatalog.defaults,
                selectedIndex: 1,
                selectionPosition: 1,
                rotationMode: .selectionFan,
                hud: hud
            )
            Slider(value: $position, in: 0 ... duration)
                .accessibilityLabel("Elapsed time")
            Toggle("Playing", isOn: $isPlaying)
            Toggle("Media notice", isOn: $showsNotice)
        }
        .padding(24)
    }

    #Preview("Live Settings Preview") {
        SettingsPreviewView(selectedActionID: nil)
            .frame(width: 520, height: 620)
    }
#endif
