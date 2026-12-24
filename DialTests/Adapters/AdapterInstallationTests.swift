@testable import Dial
import Foundation
import Testing

@MainActor
struct AdapterInstallationTests {
    @Test func rejectsWrongContainerAndExtensionIdentities() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        await #expect(throws: AdapterInstallation.Failure.wrongApp) {
            try await AdapterInstallation.install(
                fixture.source,
                bundleID: "com.example.WrongAdapter",
                extensionID: fixture.extensionID,
                target: fixture.target
            )
        }
        await #expect(throws: AdapterInstallation.Failure.wrongApp) {
            try await AdapterInstallation.install(
                fixture.source,
                bundleID: fixture.bundleID,
                extensionID: "com.example.WrongExtension",
                target: fixture.target
            )
        }

        try fixture.writeExtensionInfo(extensionPoint: "com.example.not-dial")
        await #expect(throws: AdapterInstallation.Failure.wrongApp) {
            try await AdapterInstallation.install(
                fixture.source,
                bundleID: fixture.bundleID,
                extensionID: fixture.extensionID,
                target: fixture.target
            )
        }
    }

    @Test func rejectsUnsignedAppWithoutLeavingAStagedCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        await #expect(throws: AdapterInstallation.Failure.invalidSignature) {
            try await AdapterInstallation.install(
                fixture.source,
                bundleID: fixture.bundleID,
                extensionID: fixture.extensionID,
                target: fixture.target
            )
        }

        #expect(FileManager.default.fileExists(atPath: fixture.source.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.target.path).isEmpty)
    }

    @Test func detectsExistingDeterministicDestinationWithoutReplacingIt() async throws {
        let fixture = try Fixture(sourceName: "Official Adapter download (2).app")
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.target, withIntermediateDirectories: true)
        let installed = fixture.target.appendingPathComponent("Official Adapter.app", isDirectory: true)
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: false)
        let sentinel = installed.appendingPathComponent("existing")
        try Data("keep".utf8).write(to: sentinel)

        await #expect(throws: AdapterInstallation.Failure.alreadyInstalled) {
            try await AdapterInstallation.install(
                fixture.source,
                bundleID: fixture.bundleID,
                extensionID: fixture.extensionID,
                target: fixture.target
            )
        }

        #expect(try Data(contentsOf: sentinel) == Data("keep".utf8))
        #expect(FileManager.default.fileExists(atPath: fixture.source.path))
    }

    @Test func reportsAnUnusableTargetAsCopyFailure() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try Data("not a directory".utf8).write(to: fixture.target)

        await #expect(throws: AdapterInstallation.Failure.copyFailed) {
            try await AdapterInstallation.install(
                fixture.source,
                bundleID: fixture.bundleID,
                extensionID: fixture.extensionID,
                target: fixture.target
            )
        }
        #expect(try Data(contentsOf: fixture.target) == Data("not a directory".utf8))
    }
}

private final class Fixture {
    let bundleID = "com.example.OfficialAdapter"
    let extensionID = "com.example.OfficialAdapter.Extension"
    let root: URL
    let source: URL
    let target: URL
    let extensionURL: URL

    init(sourceName: String = "Official Adapter.app") throws {
        self.root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        self.source = root.appendingPathComponent(sourceName, isDirectory: true)
        self.target = root.appendingPathComponent("Applications", isDirectory: true)
        self.extensionURL = source.appendingPathComponent(
            "Contents/Extensions/OfficialAdapterExtension.appex",
            isDirectory: true
        )

        try FileManager.default.createDirectory(
            at: extensionURL.appendingPathComponent("Contents", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Self.writePropertyList(
            [
                "CFBundleExecutable": "OfficialAdapter",
                "CFBundleIdentifier": bundleID,
                "CFBundleName": "Official Adapter",
                "CFBundlePackageType": "APPL"
            ],
            to: source.appendingPathComponent("Contents/Info.plist")
        )
        try writeExtensionInfo(extensionPoint: "d.iota.Dial.adapter")
    }

    func writeExtensionInfo(extensionPoint: String) throws {
        try Self.writePropertyList(
            [
                "CFBundleExecutable": "OfficialAdapterExtension",
                "CFBundleIdentifier": extensionID,
                "CFBundlePackageType": "XPC!",
                "EXAppExtensionAttributes": ["EXExtensionPointIdentifier": extensionPoint]
            ],
            to: extensionURL.appendingPathComponent("Contents/Info.plist")
        )
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    private static func writePropertyList(_ value: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        try data.write(to: url)
    }
}
