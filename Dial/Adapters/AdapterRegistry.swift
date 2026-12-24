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
    var didUpdate: (() -> Void)?

    private var legacyTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var monitor: AnyObject?
    private var discoveryGeneration: UInt = 0
    private var knownIdentities: [String: [AppExtensionIdentity]] = [:]
    private let logger = Logger(subsystem: "d.iota.Dial", category: "Adapters")

    private convenience init() {
        self.init(adapters: [])
    }

    init(adapters: [AdapterClient]) {
        self.adapters = adapters
    }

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

    func retry(_ adapter: AdapterClient) async {
        switch adapter.state {
        case .idle, .failed:
            break
        case .connecting, .ready:
            return
        }
        guard adapters.contains(where: { $0 === adapter }) else { return }

        let generation = discoveryGeneration
        await adapter.connect()

        guard generation == discoveryGeneration,
              adapters.contains(where: { $0 === adapter }),
              adapter.state == .ready else { return }
        didUpdate?()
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
        knownIdentities = [:]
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
            knownIdentities = [:]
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
            knownIdentities = [:]
            didUpdate?()
        }
    }

    private func replaceAdapters(with identities: [AppExtensionIdentity]) async {
        discoveryGeneration &+= 1
        let generation = discoveryGeneration

        let groups = Dictionary(grouping: identities, by: \.bundleIdentifier)
        let previousIdentities = knownIdentities
        knownIdentities = groups
        var existing = Dictionary(uniqueKeysWithValues: adapters.map { ($0.id, $0) })
        var next = [AdapterClient]()
        var processed = Set<String>()
        next.reserveCapacity(groups.count)
        for identity in identities {
            let id = identity.bundleIdentifier
            guard processed.insert(id).inserted, let candidates = groups[id] else { continue }
            if let client = existing.removeValue(forKey: id) {
                let identitiesAreUnchanged = previousIdentities[id].map {
                    Self.sameIdentities($0, candidates)
                } ?? false
                if identitiesAreUnchanged, client.state == .ready || client.state == .connecting {
                    next.append(client)
                    continue
                }
                client.invalidate()
            }
            next.append(AdapterClient(
                id: id, providerName: identity.localizedName,
                transport: XPCAdapterTransport(identities: candidates)
            ))
        }
        existing.values.forEach { $0.invalidate() }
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

    private static func sameIdentities(_ lhs: [AppExtensionIdentity], _ rhs: [AppExtensionIdentity]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var unmatched = rhs
        for identity in lhs {
            guard let index = unmatched.firstIndex(where: {
                $0 == identity &&
                    $0.id == identity.id &&
                    $0.extensionPointIdentifier == identity.extensionPointIdentifier &&
                    $0.bundleIdentifier == identity.bundleIdentifier &&
                    $0.localizedName == identity.localizedName
            }) else { return false }
            unmatched.remove(at: index)
        }
        return true
    }
}
