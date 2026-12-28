import AppKit
import Luminare
import SwiftUI

struct BrightnessTargetPicker: View {
    @Binding var selection: BrightnessTarget
    @State private var displays: [BrightnessDisplay] = []

    var body: some View {
        LuminareCompose("Target Display") {
            LuminareCompactPicker(selection: $selection) {
                Text("Under Cursor").tag(BrightnessTarget.underCursor)
                Text("Main Display").tag(BrightnessTarget.main)
                Text("Built-in Display").tag(BrightnessTarget.builtIn)
                Text("All Displays").tag(BrightnessTarget.all)

                Divider()

                ForEach(displays, id: \.uuid) { display in
                    Text(verbatim: display.name)
                        .tag(BrightnessTarget.display(display.uuid))
                }

                if case let .display(uuid) = selection,
                   !displays.contains(where: { $0.uuid == uuid }) {
                    Text("Disconnected Display")
                        .tag(BrightnessTarget.display(uuid))
                }
            }
            .luminareCompactPickerStyle(.menu)
            .accessibilityLabel("Target Display")
            .labelsHidden()
            .frame(maxWidth: 180, alignment: .trailing)
        }
        .onAppear(perform: refreshDisplays)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            refreshDisplays()
        }
    }

    private func refreshDisplays() {
        displays = BrightnessDisplay.connected
    }
}
