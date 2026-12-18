import DialAdapterKit
import ExtensionFoundation
import Foundation
import ResolveAdapterCore

private struct ResolveConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        DialAdapterService.accept(connection, handler: ResolveAdapterHandler())
    }
}

@main
private final class ResolveAdapterExtension: AppExtension {
    var configuration: ResolveConfiguration { ResolveConfiguration() }

    @available(macOS 26, *)
    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
    }

    required init() {}
}
