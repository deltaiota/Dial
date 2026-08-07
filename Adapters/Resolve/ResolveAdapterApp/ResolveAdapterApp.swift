import SwiftUI

@main
struct ResolveAdapterApp: App {
    var body: some Scene {
        WindowGroup("Dial Resolve Adapter") {
            ResolveAdapterSetupView()
                .frame(width: 520, height: 460)
        }
        .windowResizability(.contentSize)
    }
}
