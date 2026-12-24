@testable import Dial
import DialAdapterKit
import Foundation
import Testing

@MainActor
struct AdapterCatalogTests {
    @Test func discoveryMatchesBothLanguagesWithoutRequiringAnActiveClient() throws {
        let catalog = try AdapterCatalog.bundled()
        let matches = AdapterSettingsPresentation.items(
            adapters: [], entries: catalog.adapters, discover: true, query: "  笔刷  "
        )
        let krita = try #require(matches.first?.entry)
        #expect(matches.count == 1)
        #expect(krita.id == .krita)
        #expect(krita.matches("BRUSH"))
        #expect(krita.localizedSummary(locale: Locale(identifier: "zh-Hans-CN")).contains("笔刷"))
        #expect(krita.localizedSummary(locale: Locale(identifier: "en-US")).contains("brush"))
        #expect(!krita.matches("Resolve"))
        #expect(catalog.adapters.allSatisfy { $0.protocolVersion == DialAdapterKit.protocolVersion })
    }

    @Test func installedListMergesActiveExtensionsAndInactiveContainers() throws {
        let catalog = try AdapterCatalog.bundled()
        let installed = AdapterContainer(url: URL(filePath: "/Applications/The Phonebook.app"), version: "0.1.0")
        let client = AdapterClient(
            id: AdapterCatalog.Product.phonebook.extensionID, transport: XPCAdapterTransport(identities: [])
        )
        let external = AdapterClient(id: "org.example.Adapter", transport: XPCAdapterTransport(identities: []))
        let containerOnly = AdapterSettingsPresentation.items(
            adapters: [], entries: catalog.adapters, containers: [.phonebook: installed]
        )
        #expect(containerOnly.count == 1 && containerOnly.first?.client == nil)
        let enabled = AdapterSettingsPresentation.items(
            adapters: [client, external], entries: catalog.adapters, containers: [.phonebook: installed]
        )
        #expect(enabled.count == 2)
        #expect(enabled.first { $0.client === client }?.container == installed)
        #expect(enabled.contains { $0.client === external })
        let discovery = AdapterSettingsPresentation.items(
            adapters: [external, client], entries: catalog.adapters, containers: [.phonebook: installed], discover: true
        )
        #expect(discovery.count == catalog.adapters.count)
        #expect(!discovery.contains { $0.client === external })
        #expect(discovery.first { $0.entry?.id == .phonebook }?.client === client)
    }

    @Test func downloadsUseTheProductTagAndOnlyRecommendCompatibleUpgrades() throws {
        let release = try #require(try AdapterCatalog.decode(fixture()).adapters.first)
        let url = "https://github.com/deltaiota/Dial/releases/download/phonebook-v0.10.0/Phonebook.zip"
        #expect(release.downloadURL?.absoluteString == url)
        #expect(release.offersUpdate(from: "0.9.9"))
        #expect(!release.offersUpdate(from: "0.10"))
        #expect(!release.offersUpdate(from: "0.11.0"))
        #expect(!release.offersUpdate(from: "unknown"))
        let old = OperatingSystemVersion(majorVersion: 14, minorVersion: 7, patchVersion: 0)
        #expect(release.compatibility(system: old) == .newerSystem)
        #expect(release.compatibility(hostProtocol: release.protocolVersion - 1) == .newerDial)
        #expect(release.compatibility(hostProtocol: release.protocolVersion + 1) == .olderProtocol)
        let incompatible = try AdapterCatalog.decode(fixture(version: DialAdapterKit.protocolVersion + 1))
        #expect(incompatible.adapters.first?.offersUpdate(from: "0.9") == false)
    }

    @Test func invalidCatalogCannotReplaceALastKnownGoodRelease() async throws {
        let good = try AdapterCatalog.decode(fixture())
        let inventory = AdapterInventory(catalog: nil)
        await inventory.refresh { good }
        #expect(inventory.entries == good.adapters)
        for data in try [fixture(asset: "../Another.zip"), fixture(asset: "https://example.org/app.zip"),
                         fixture(duplicate: true), fixture(schema: 42), fixture(marketing: "1/other")] {
            await inventory.refresh { try AdapterCatalog.decode(data) }
            #expect(inventory.refreshFailed && !inventory.refreshing)
            #expect(inventory.entries == good.adapters)
        }
        await inventory.refresh { throw URLError(.notConnectedToInternet) }
        #expect(inventory.entries == good.adapters)
        await inventory.refresh { good }
        #expect(!inventory.refreshFailed)
    }

    private func fixture(
        version: Int = DialAdapterKit.protocolVersion, asset: String = "Phonebook.zip", duplicate: Bool = false,
        schema: Int = 1, marketing: String = "0.10.0"
    ) throws -> Data {
        let url = try #require(Bundle.main.url(forResource: "AdapterCatalog", withExtension: "json"))
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let object = try #require(json as? [String: Any])
        var entries = try #require(object["adapters"] as? [[String: Any]])
        entries[0]["release"] = ["asset": asset, "version": marketing]
        entries[0]["protocolVersion"] = version
        if duplicate { entries.append(entries[0]) }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": schema, "adapters": entries])
    }
}
