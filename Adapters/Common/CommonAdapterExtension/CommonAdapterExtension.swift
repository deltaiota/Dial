import CommonAdapterCore
import DialAdapterKit
import ExtensionFoundation
import Foundation

private struct CommonConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        DialAdapterService.accept(connection, handler: CommonAdapterHandler())
    }
}

@main
private final class CommonAdapterExtension: AppExtension {
    var configuration: CommonConfiguration { CommonConfiguration() }

    @available(macOS 26, *)
    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
    }

    required init() {}
}
