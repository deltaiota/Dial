import DialAdapterKit
import ExtensionFoundation
import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class AdapterRegistry {
    static let shared = AdapterRegistry()

    private(set) var adapters: [AdapterClient] = []
    private(set) var unavailableAdapterCount = 0
    var didUpdate: (() -> Void)?

    private var legacyTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var monitor: AnyObject?
    private let logger = Logger(subsystem: "d.iota.Dial", category: "Adapters")

    private init() {}

    func start() {
        guard legacyTask == nil, monitorTask == nil else { return }

        if #available(macOS 26.0, *) {
            monitorTask = Task { [weak self] in
                await self?.startModernDiscovery()
            }
        } else {
            startLegacyDiscovery()
        }
    }

    func stop() {
        legacyTask?.cancel()
        legacyTask = nil
        monitorTask?.cancel()
        monitorTask = nil
        monitor = nil
        adapters.forEach { $0.invalidate() }
        adapters = []
    }

    func adapterSupporting(bundleIdentifier: String) -> AdapterClient? {
        adapters.first { client in
            client.metadata?.supportedBundleIdentifiers.contains(bundleIdentifier) == true
        }
    }

    @available(macOS 26.0, *)
    private func startModernDiscovery() async {
        do {
            let point = try AppExtensionPoint(identifier: "d.iota.Dial.adapter")
            let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: point)
            self.monitor = monitor
            await replaceAdapters(with: monitor.identities)

            for await identities in Observations({ monitor.identities }) {
                guard !Task.isCancelled else { return }
                await replaceAdapters(with: identities)
            }
        } catch {
            logger.error("Modern adapter discovery failed: \(error.localizedDescription, privacy: .public)")
            adapters = []
        }
    }

    private func startLegacyDiscovery() {
        do {
            let identities = try AppExtensionIdentity.matching(
                appExtensionPointIDs: DialAdapterExtensionPoint.identifier
            )
            legacyTask = Task { [weak self] in
                for await update in identities {
                    guard !Task.isCancelled else { return }
                    await self?.replaceAdapters(with: update)
                }
            }
        } catch {
            logger.error("Legacy adapter discovery failed: \(error.localizedDescription, privacy: .public)")
            adapters = []
        }
    }

    private func replaceAdapters(with identities: [AppExtensionIdentity]) async {
        let existing = Dictionary(uniqueKeysWithValues: adapters.map { ($0.id, $0) })
        let next = identities.map { identity in
            existing[identity.bundleIdentifier]
                ?? AdapterClient(
                    id: identity.bundleIdentifier,
                    transport: XPCAdapterTransport(identity: identity)
                )
        }

        let activeIDs = Set(next.map(\.id))
        adapters.filter { !activeIDs.contains($0.id) }.forEach { $0.invalidate() }
        adapters = next
        logger.info("Discovered \(identities.count) enabled adapter extensions")

        for adapter in adapters where adapter.state == .idle {
            await adapter.connect()
            logger.info("Adapter \(adapter.id, privacy: .public) state: \(String(describing: adapter.state), privacy: .public)")
        }
        didUpdate?()
    }
}
