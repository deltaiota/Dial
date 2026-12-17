import DialAdapterKit
import ExtensionFoundation
import Foundation

extension ResolveAdapterHandler: DialAdapterHandler {}

private struct ResolveAdapterConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        guard let script = Bundle.main.url(forResource: "resolve_bridge", withExtension: "py") else { return false }
        return DialAdapterService.accept(connection, handler: ResolveAdapterHandler(scriptURL: script))
    }
}

@main
private final class ResolveAdapterExtension: AppExtension {
    var configuration: ResolveAdapterConfiguration { ResolveAdapterConfiguration() }

    @available(macOS 26.0, *)
    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
    }

    required init() {}
}
