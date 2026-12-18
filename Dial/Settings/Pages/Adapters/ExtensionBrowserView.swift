import ExtensionKit
import Luminare
import SwiftUI
import TranslateKit

private struct ExtensionBrowserView: NSViewControllerRepresentable {
    func makeNSViewController(context _: Context) -> Container { Container() }
    func updateNSViewController(_: Container, context _: Context) {}

    final class Container: NSViewController {
        override func loadView() { view = NSView() }

        override func viewDidAppear() {
            super.viewDidAppear()
            guard let window = view.window else { return }
            if let owner = NSApp.mainWindow, owner !== window, window.parent == nil {
                owner.addChildWindow(window, ordered: .above)
            }

            // Keep ExtensionKit's remote view out of Luminare's initial window measurement.
            guard children.isEmpty else { return }
            let browser = EXAppExtensionBrowserViewController()
            addChild(browser)
            browser.view.frame = view.bounds
            browser.view.autoresizingMask = [.width, .height]
            view.addSubview(browser.view)
        }

        override func viewWillDisappear() {
            if let window = view.window { window.parent?.removeChildWindow(window) }
            super.viewWillDisappear()
        }
    }
}

struct ExtensionBrowserSheet: View {
    @Binding var isPresented: Bool

    var body: some View {
        LuminareForm {
            Text("Manage Adapters")
                .bold()
                .frame(maxWidth: .infinity)

            LuminareSection(outerPadding: 0) {
                ExtensionBrowserView()
                    .background {
                        Rectangle()
                            .fill(.windowBackground)
                    }
                    .clipShape(.rect(cornerRadius: 8))
            }
            .frame(height: 308)

            Button(TK.Action.done) { isPresented = false }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.luminare(overrideUseMainStyle: true))
                .luminareCornerRadius(8)
        }
        .frame(width: 520, height: 420)
        .onExitCommand { isPresented = false }
    }
}

#Preview {
    LuminareView {
        ExtensionBrowserSheet(isPresented: .constant(true))
    }
}
