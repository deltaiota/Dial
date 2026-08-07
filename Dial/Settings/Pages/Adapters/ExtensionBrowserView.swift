import ExtensionKit
import SwiftUI

struct ExtensionBrowserView: NSViewControllerRepresentable {
    func makeNSViewController(context _: Context) -> EXAppExtensionBrowserViewController {
        EXAppExtensionBrowserViewController()
    }

    func updateNSViewController(
        _: EXAppExtensionBrowserViewController,
        context _: Context
    ) {}
}
