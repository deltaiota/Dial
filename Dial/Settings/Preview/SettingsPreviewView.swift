import SwiftUI

struct SettingsPreviewView: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(0.03), Color.cyan.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            DialMenuView(isSettingsPreview: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
