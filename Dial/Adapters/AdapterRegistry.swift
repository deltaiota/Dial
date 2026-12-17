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
    private var discoveryGeneration: UInt = 0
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
        discoveryGeneration &+= 1
        legacyTask?.cancel()
        legacyTask = nil
        monitorTask?.cancel()
        monitorTask = nil
        monitor = nil
        adapters.forEach { $0.invalidate() }
        adapters = []
    }

    @available(macOS 26.0, *)
    private func startModernDiscovery() async {
        do {
            let point = try AppExtensionPoint(identifier: "d.iota.Dial.adapter")
            let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: point)
            guard !Task.isCancelled else { return }
            self.monitor = monitor
            await replaceAdapters(with: monitor.identities)

            for await identities in Observations({ monitor.identities }) {
                guard !Task.isCancelled else { return }
                await replaceAdapters(with: identities)
            }
        } catch {
            guard !Task.isCancelled else { return }
            logger.error("Modern adapter discovery failed: \(error.localizedDescription, privacy: .public)")
            discoveryGeneration &+= 1
            monitor = nil
            adapters.forEach { $0.invalidate() }
            adapters = []
            didUpdate?()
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
            discoveryGeneration &+= 1
            adapters.forEach { $0.invalidate() }
            adapters = []
            didUpdate?()
        }
    }

    private func replaceAdapters(with identities: [AppExtensionIdentity]) async {
        discoveryGeneration &+= 1
        let generation = discoveryGeneration

        var seenIDs = Set<String>()
        let uniqueIdentities = identities.filter { identity in
            seenIDs.insert(identity.bundleIdentifier).inserted
        }
        var existing: [String: AdapterClient] = [:]
        for adapter in adapters {
            if existing[adapter.id] == nil {
                existing[adapter.id] = adapter
            } else {
                adapter.invalidate()
            }
        }
        let next = uniqueIdentities.map { identity in
            existing[identity.bundleIdentifier]
                ?? AdapterClient(
                    id: identity.bundleIdentifier,
                    providerName: identity.localizedName,
                    transport: XPCAdapterTransport(identity: identity)
                )
        }

        let activeIDs = Set(next.map(\.id))
        adapters.filter { !activeIDs.contains($0.id) }.forEach { $0.invalidate() }
        adapters = next
        logger.info("Discovered \(next.count) enabled adapter extensions")

        for adapter in next {
            guard generation == discoveryGeneration, !Task.isCancelled else { return }
            guard adapter.state == .idle || adapter.state == .connecting else { continue }
            await adapter.connect()
            guard generation == discoveryGeneration, !Task.isCancelled else { return }
            logger.info(
                "Adapter \(adapter.id, privacy: .public) state: \(String(describing: adapter.state), privacy: .public)"
            )
        }
        guard generation == discoveryGeneration, !Task.isCancelled else { return }
        didUpdate?()
    }
}
