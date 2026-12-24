import AppKit
import Observation

struct AdapterContainer: Equatable {
    let url: URL
    let version: String

    static func locate(_ product: AdapterCatalog.Product) -> Self? {
        let applications = [FileManager.SearchPathDomainMask.userDomainMask, .localDomainMask]
            .flatMap { FileManager.default.urls(for: .applicationDirectory, in: $0) }
        var urls = applications.map { $0.appending(path: product.containerName + ".app") }
        urls += NSWorkspace.shared.urlsForApplications(withBundleIdentifier: product.rawValue).filter { url in
            applications.contains { url.path.hasPrefix($0.path + "/") }
        }
        for url in urls {
            guard let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  info["CFBundleIdentifier"] as? String == product.rawValue,
                  let version = info["CFBundleShortVersionString"] as? String else { continue }
            return Self(url: url, version: version)
        }
        return nil
    }
}

@Observable @MainActor
final class AdapterInventory {
    static let shared = AdapterInventory()
    private(set) var entries: [AdapterCatalog.Entry]
    private(set) var containers: [AdapterCatalog.Product: AdapterContainer] = [:]
    private(set) var refreshing = false
    private(set) var refreshFailed = false

    init(catalog: AdapterCatalog? = try? .bundled()) {
        self.entries = catalog?.adapters ?? []
    }

    func rescan() {
        var found: [AdapterCatalog.Product: AdapterContainer] = [:]
        for product in AdapterCatalog.Product.allCases {
            found[product] = AdapterContainer.locate(product)
        }
        containers = found
    }

    func refresh(fetch: () async throws -> AdapterCatalog = AdapterCatalog.fetch) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        refreshFailed = false
        rescan()
        do {
            let catalog = try await fetch()
            try Task.checkCancellation()
            entries = catalog.adapters
        } catch {
            refreshFailed = !Task.isCancelled
        }
    }
}
