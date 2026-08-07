import Luminare
import SwiftUI

struct AdaptersSettingsView: View {
    var body: some View {
        LuminareForm {
            LuminareSection("Installed adapters") {
                ContentUnavailableView(
                    "No adapters installed",
                    systemImage: "puzzlepiece.extension",
                    description: Text("Install an adapter application to add actions for apps such as DaVinci Resolve or Krita.")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            }
        }
    }
}
