import SFSafeSymbols
import SwiftUI

#if DEBUG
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
                    case 0: .gauge(.init(value: Float(progress), symbol: .speakerWave2Fill, muted: false))
                    case 1: .steps(symbol: .keyboard, position: Int(progress * 12) % 12, count: 12)
                    default: .hue(progress)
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

    #Preview("Live Settings Preview") {
        SettingsPreviewView(selectedActionID: nil)
            .frame(width: 520, height: 620)
    }
#endif
