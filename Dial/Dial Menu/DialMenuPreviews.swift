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

    #Preview("Live Settings Preview") {
        SettingsPreviewView(selectedActionID: nil)
            .frame(width: 520, height: 620)
    }
#endif
