import AppKit
import Luminare
import SwiftUI

struct AccessibilityPermissionView: View {
    @State private var manager = AccessibilityManager.shared

    @Environment(\.luminareAnimation) private var animation

    var body: some View {
        LuminareButton {
            HStack {
                if manager.isTrusted {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                }
                Text("Accessibility access")
            }
        } content: {
            if manager.isTrusted {
                Text("Granted")
            } else {
                Text("Request…")
            }
        } action: {
            manager.request()
        }
        .disabled(manager.isTrusted)
        .animation(animation, value: manager.isTrusted)
        .task {
            manager.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            manager.refresh()
        }
    }
}
