import DialAdapterKit
import ExtensionFoundation
import Foundation
import KritaAdapterCore

private struct KritaConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        DialAdapterService.accept(connection, handler: KritaAdapterHandler())
    }
}

@main
private final class KritaAdapterExtension: AppExtension {
    var configuration: KritaConfiguration { KritaConfiguration() }

    @available(macOS 26, *)
    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
    }

    required init() {}
}
