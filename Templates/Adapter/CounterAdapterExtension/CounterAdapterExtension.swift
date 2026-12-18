import CounterAdapterCore
import DialAdapterKit
import ExtensionFoundation
import Foundation

private struct CounterConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        DialAdapterService.accept(connection, handler: CounterAdapterHandler())
    }
}

@main
private final class CounterAdapterExtension: AppExtension {
    var configuration: CounterConfiguration { CounterConfiguration() }

    @available(macOS 26, *)
    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
    }

    required init() {}
}
