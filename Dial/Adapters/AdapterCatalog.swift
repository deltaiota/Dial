import DialAdapterKit
import Foundation
import SFSafeSymbols

nonisolated struct AdapterCatalog: Decodable, Equatable, Sendable {
    enum Product: String, Decodable, CaseIterable, Sendable {
        case phonebook = "d.iota.Dial.CommonAdapter"
        case krita = "d.iota.Dial.KritaAdapter"
        case resolve = "d.iota.Dial.ResolveAdapter"

        var extensionID: String { rawValue + ".Extension" }

        var containerName: String {
            switch self {
            case .phonebook: "The Phonebook"
            case .krita: "Dial Krita Adapter"
            case .resolve: "Dial Resolve Adapter"
            }
        }

        var symbol: SFSymbol {
            switch self {
            case .phonebook: .bookClosed
            case .krita: .paintpaletteFill
            case .resolve: .filmStack
            }
        }

        var slug: String {
            switch self {
            case .phonebook: "phonebook"
            case .krita: "krita"
            case .resolve: "resolve"
            }
        }
    }

    enum Bridge: String, Decodable, Sendable { case krita, resolve }
    enum Compatibility: Equatable { case supported, newerSystem, newerDial, olderProtocol }

    struct Release: Decodable, Hashable, Sendable {
        let version: String
        let asset: String
    }

    struct Entry: Decodable, Hashable, Identifiable, Sendable {
        let id: Product
        let name: String
        let developer: String
        let summary: [String: String]
        let minimumMacOS: String
        let protocolVersion: Int
        let bridge: Bridge?
        let release: Release?

        @MainActor var downloadURL: URL? {
            guard let release else { return nil }
            let tag = "\(id.slug)-v\(release.version)"
            return DialUpdates.releases.appending(components: "download", tag, release.asset)
        }

        @MainActor var website: URL {
            let directory = id == .phonebook ? "Common" : id.slug.capitalized
            return DialUpdates.repository.appending(components: "tree", "main", "Adapters", directory)
        }

        func localizedSummary(locale: Locale) -> String {
            let language = locale.language.languageCode == .chinese ? "zh-Hans" : "en"
            return summary[language] ?? name
        }

        func matches(_ query: String) -> Bool {
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            return term.isEmpty || name.localizedStandardContains(term) || developer.localizedStandardContains(term) ||
                summary.values.contains { $0.localizedStandardContains(term) }
        }

        func compatibility(
            system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
            hostProtocol: Int = DialAdapterKit.protocolVersion
        ) -> Compatibility {
            let current = [system.majorVersion, system.minorVersion, system.patchVersion]
            guard !current.lexicographicallyPrecedes(AdapterCatalog.components(minimumMacOS)) else { return .newerSystem }
            if protocolVersion > hostProtocol { return .newerDial }
            if protocolVersion < hostProtocol { return .olderProtocol }
            return .supported
        }

        func offersUpdate(from installed: String) -> Bool {
            guard let release, compatibility() == .supported else { return false }
            let current = AdapterCatalog.components(installed)
            return !current.isEmpty && current.lexicographicallyPrecedes(AdapterCatalog.components(release.version))
        }
    }

    let schemaVersion: Int
    let adapters: [Entry]

    private static func components(_ string: String) -> [Int] {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard (1 ... 3).contains(parts.count) else { return [] }
        var values = [Int]()
        for part in parts {
            guard let value = Int(part), value >= 0, String(value) == part else { return [] }
            values.append(value)
        }
        while values.count < 3 { values.append(0) }
        return values
    }

    static func decode(_ data: Data) throws -> Self {
        let catalog = try JSONDecoder().decode(Self.self, from: data)
        guard catalog.schemaVersion == 1, Set(catalog.adapters.map(\.id)) == Set(Product.allCases),
              catalog.adapters.count == Product.allCases.count else { throw URLError(.cannotParseResponse) }
        for entry in catalog.adapters {
            guard !components(entry.minimumMacOS).isEmpty, entry.protocolVersion > 0,
                  !entry.name.isEmpty, !entry.developer.isEmpty,
                  ["en", "zh-Hans"].allSatisfy({ entry.summary[$0]?.isEmpty == false }) else {
                throw URLError(.cannotParseResponse)
            }
            if let release = entry.release {
                guard !components(release.version).isEmpty,
                      release.asset.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9._-]*\.zip/) != nil else {
                    throw URLError(.cannotParseResponse)
                }
            }
        }
        return catalog
    }

    static func bundled(in bundle: Bundle = .main) throws -> Self {
        guard let url = bundle.url(forResource: "AdapterCatalog", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(Data(contentsOf: url))
    }

    static func fetch() async throws -> Self {
        let url = URL(string: "https://raw.githubusercontent.com/deltaiota/Dial/main/Dial/Resources/AdapterCatalog.json")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 256 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try decode(data)
    }
}
