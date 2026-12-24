import Darwin
import Foundation
import Security

nonisolated enum AdapterInstallation {
    enum Failure: Error, Equatable {
        case wrongApp
        case invalidSignature
        case alreadyInstalled
        case copyFailed
    }

    static func install(
        _ source: URL,
        bundleID: String,
        extensionID: String,
        target: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    ) async throws -> URL {
        let source = source.standardizedFileURL
        let target = target.standardizedFileURL
        return try await Task.detached(priority: .userInitiated) {
            try installSynchronously(source, bundleID: bundleID, extensionID: extensionID, target: target)
        }.value
    }

    private static func installSynchronously(
        _ source: URL,
        bundleID: String,
        extensionID: String,
        target: URL
    ) throws -> URL {
        let sourceIdentity = try identity(of: source, bundleID: bundleID, extensionID: extensionID)

        let fileManager = FileManager()
        do {
            try fileManager.createDirectory(
                at: target,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o755]
            )
        } catch {
            throw Failure.copyFailed
        }

        let destination = target.appendingPathComponent(sourceIdentity.installationName, isDirectory: true)
        guard !itemExists(at: destination, fileManager: fileManager) else {
            throw Failure.alreadyInstalled
        }

        let stagingDirectory = target.appendingPathComponent(".Dial-install-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(
                at: stagingDirectory,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw Failure.copyFailed
        }
        defer { try? fileManager.removeItem(at: stagingDirectory) }

        let stagedApp = stagingDirectory.appendingPathComponent(source.lastPathComponent, isDirectory: true)
        do {
            try fileManager.copyItem(at: source, to: stagedApp)
        } catch {
            throw Failure.copyFailed
        }

        let stagedIdentity = try identity(of: stagedApp, bundleID: bundleID, extensionID: extensionID)
        guard stagedIdentity.installationName == sourceIdentity.installationName else {
            throw Failure.wrongApp
        }
        try validateSignatures(of: stagedApp, extensionURL: stagedIdentity.extensionURL)

        guard !itemExists(at: destination, fileManager: fileManager) else {
            throw Failure.alreadyInstalled
        }
        let renameResult: Int32 = stagedApp.withUnsafeFileSystemRepresentation { stagedPath in
            guard let stagedPath else { return -1 }
            return destination.withUnsafeFileSystemRepresentation { destinationPath in
                guard let destinationPath else { return -1 }
                return renamex_np(stagedPath, destinationPath, UInt32(RENAME_EXCL))
            }
        }
        guard renameResult == 0 else {
            let renameError = errno
            if renameError == EEXIST || itemExists(at: destination, fileManager: fileManager) {
                throw Failure.alreadyInstalled
            }
            throw Failure.copyFailed
        }
        return destination
    }

    private static func itemExists(at url: URL, fileManager: FileManager) -> Bool {
        if fileManager.fileExists(atPath: url.path) {
            return true
        }
        let parent = url.deletingLastPathComponent()
        return (try? fileManager.contentsOfDirectory(atPath: parent.path))?.contains(url.lastPathComponent) == true
    }

    private struct AppIdentity {
        let extensionURL: URL
        let installationName: String
    }

    private static func identity(of appURL: URL, bundleID: String, extensionID: String) throws -> AppIdentity {
        guard appURL.pathExtension.lowercased() == "app",
              let values = try? appURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true,
              values.isSymbolicLink != true,
              let appInfo = propertyList(at: appURL.appendingPathComponent("Contents/Info.plist")),
              appInfo["CFBundlePackageType"] as? String == "APPL",
              appInfo["CFBundleIdentifier"] as? String == bundleID,
              let installationName = installationName(from: appInfo)
        else {
            throw Failure.wrongApp
        }

        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let extensionDirectories = ["Extensions", "PlugIns"].map {
            contents.appendingPathComponent($0, isDirectory: true)
        }
        var matches: [URL] = []
        for directory in extensionDirectories {
            guard let candidates = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for candidate in candidates where candidate.pathExtension.lowercased() == "appex" {
                guard let candidateValues = try? candidate.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      candidateValues.isDirectory == true,
                      candidateValues.isSymbolicLink != true,
                      let info = propertyList(at: candidate.appendingPathComponent("Contents/Info.plist")),
                      info["CFBundlePackageType"] as? String == "XPC!",
                      info["CFBundleIdentifier"] as? String == extensionID,
                      let attributes = info["EXAppExtensionAttributes"] as? [String: Any],
                      attributes["EXExtensionPointIdentifier"] as? String == "d.iota.Dial.adapter"
                else { continue }
                matches.append(candidate)
            }
        }

        guard matches.count == 1, let extensionURL = matches.first else {
            throw Failure.wrongApp
        }
        return AppIdentity(extensionURL: extensionURL, installationName: installationName)
    }

    private static func installationName(from info: [String: Any]) -> String? {
        for key in ["CFBundleName", "CFBundleExecutable"] {
            guard let component = info[key] as? String else { continue }
            let invalidCharacters = component.unicodeScalars.contains { scalar in
                CharacterSet.controlCharacters.contains(scalar) || scalar.value == 47 || scalar.value == 58
            }
            guard !component.isEmpty,
                  component == component.trimmingCharacters(in: .whitespacesAndNewlines),
                  !component.hasPrefix("."),
                  !component.lowercased().hasSuffix(".app"),
                  !invalidCharacters,
                  component.utf8.count <= 240
            else { continue }
            return component + ".app"
        }
        return nil
    }

    private static func propertyList(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let propertyList = try? PropertyListSerialization.propertyList(from: data, format: nil)
        else { return nil }
        return propertyList as? [String: Any]
    }

    private static func validateSignatures(of appURL: URL, extensionURL: URL) throws {
        guard let teamIdentifier = hostTeamIdentifier(),
              teamIdentifier.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let requirement = teamRequirement(teamIdentifier),
              hasValidSignature(appURL, teamIdentifier: teamIdentifier, requirement: requirement),
              hasValidSignature(extensionURL, teamIdentifier: teamIdentifier, requirement: requirement)
        else {
            throw Failure.invalidSignature
        }
    }

    private static func hostTeamIdentifier() -> String? {
        var hostCode: SecCode?
        guard SecCodeCopySelf(SecCSFlags(), &hostCode) == errSecSuccess,
              let hostCode,
              SecCodeCheckValidity(hostCode, SecCSFlags(), nil) == errSecSuccess
        else { return nil }

        var staticHostCode: SecStaticCode?
        guard SecCodeCopyStaticCode(hostCode, SecCSFlags(), &staticHostCode) == errSecSuccess,
              let staticHostCode
        else { return nil }
        return teamIdentifier(of: staticHostCode)
    }

    private static func teamRequirement(_ teamIdentifier: String) -> SecRequirement? {
        var requirement: SecRequirement?
        let source = "anchor apple generic and certificate leaf[subject.OU] = \"\(teamIdentifier)\"" as CFString
        guard SecRequirementCreateWithString(source, SecCSFlags(), &requirement) == errSecSuccess else {
            return nil
        }
        return requirement
    }

    private static func hasValidSignature(
        _ url: URL,
        teamIdentifier: String,
        requirement: SecRequirement
    ) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &staticCode) == errSecSuccess,
              let staticCode
        else { return false }

        let flags = SecCSFlags(
            rawValue: kSecCSCheckAllArchitectures |
                kSecCSCheckNestedCode |
                kSecCSStrictValidate |
                kSecCSRestrictSymlinks
        )
        return SecStaticCodeCheckValidity(staticCode, flags, requirement) == errSecSuccess &&
            Self.teamIdentifier(of: staticCode) == teamIdentifier
    }

    private static func teamIdentifier(of code: SecStaticCode) -> String? {
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &information) == errSecSuccess,
              let information
        else { return nil }
        return (information as NSDictionary)[kSecCodeInfoTeamIdentifier] as? String
    }
}
