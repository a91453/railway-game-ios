import Foundation
import GamePresentation

/// Decision 397: the saves' folder in the player's own iCloud, the app's
/// iCloud Drive container, `Saves/` (not under `Documents/`: the saves are
/// the game's, not files the player sees in Files). The device's saves
/// folder stays the one the game reads and writes; ``SaveSync`` keeps this
/// one in step with it. Every read and write is coordinated with iCloud's
/// own (`NSFileCoordinator`), and a file iCloud has not brought to the
/// device yet is asked for and listed as not there yet.
struct ICloudSaveFolder: SaveSyncFolder {
    let directory: URL
    /// The iCloud account's token, archived and fingerprinted: another
    /// account signed in on the device gives another.
    let owner: UInt64?

    /// The folder, or `nil`: no iCloud account, iCloud Drive off for the
    /// app, or a build without the iCloud entitlement (the container is
    /// then `nil` too). Takes a moment the first time: never on the main
    /// thread.
    static func current() -> ICloudSaveFolder? {
        let manager = FileManager.default
        guard let token = manager.ubiquityIdentityToken,
              let container = manager.url(forUbiquityContainerIdentifier: nil) else { return nil }
        let archived = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
        return ICloudSaveFolder(
            directory: container.appendingPathComponent("Saves", isDirectory: true),
            owner: archived.map(SaveSync.fingerprint)
        )
    }

    func files() throws -> [String: SaveSyncFolderFile] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return [:] }
        let urls = try manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsUploadedKey], options: []
        )
        var files: [String: SaveSyncFolderFile] = [:]
        for url in urls {
            let name = url.lastPathComponent
            // An older system lists a file not brought down yet as a
            // stand-in, `.<name>.icloud`, which ``SaveSync`` reads as that
            // file, not there yet.
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let real = directory.appendingPathComponent(String(name.dropFirst().dropLast(".icloud".count)))
                try? manager.startDownloadingUbiquitousItem(at: real)
                files[name] = SaveSyncFolderFile(isAvailable: false)
                continue
            }
            let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsUploadedKey])
            let status = values?.ubiquitousItemDownloadingStatus
            // Only the latest version is compared: an older one on the
            // device would read as changed here.
            let isCurrent = status == nil || status == .current
            if !isCurrent {
                try? manager.startDownloadingUbiquitousItem(at: url)
            }
            // Decision 397, later: written here but not yet up in iCloud
            // (offline, or going up), so the list says it waits.
            files[name] = .inICloud(isCurrent: isCurrent, isUploaded: values?.ubiquitousItemIsUploaded)
        }
        return files
    }

    func read(_ name: String) throws -> Data {
        try coordinated(name, writing: false) { try Data(contentsOf: $0) }
    }

    func write(_ data: Data, to name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try coordinated(name, writing: true) { try data.write(to: $0, options: .atomic) }
    }

    func remove(_ name: String) throws {
        try coordinated(name, writing: true, options: .forDeleting) { url in
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            try FileManager.default.removeItem(at: url)
        }
    }

    func otherVersions(of name: String) -> [SaveSyncConflictVersion] {
        let url = directory.appendingPathComponent(name)
        guard let initial = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !initial.isEmpty else {
            return []
        }
        return (try? coordinated(name, writing: false) { coordinatedURL in
            (NSFileVersion.unresolvedConflictVersionsOfItem(at: coordinatedURL) ?? []).compactMap { version in
                guard let data = try? Data(contentsOf: version.url) else { return nil }
                return SaveSyncConflictVersion(id: Self.versionIdentifier(for: version), data: data)
            }
        }) ?? []
    }

    func discardOtherVersions(of name: String, ids: Set<String>?) {
        let url = directory.appendingPathComponent(name)
        if let ids {
            guard !ids.isEmpty else { return }
            guard let initial = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !initial.isEmpty else {
                return
            }
            try? coordinated(name, writing: true) { coordinatedURL in
                // Decision 1795: only mark and remove conflict versions that
                // were actually saved as copies; never call
                // `removeOtherVersionsOfItem(at:)`, which would silently wipe
                // a conflict version that arrived after `otherVersions(of:)`.
                for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: coordinatedURL) ?? []
                    where ids.contains(Self.versionIdentifier(for: version)) {
                    version.isResolved = true
                    try? version.remove()
                }
            }
            return
        }
        // Sidecar files (`.news.json`, `.name`) do not keep conflict copies:
        // resolve and remove all other versions.
        let hasUnresolved = !(NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).isEmpty
        let hasOther = !(NSFileVersion.otherVersionsOfItem(at: url) ?? []).isEmpty
        guard hasUnresolved || hasOther else { return }
        try? coordinated(name, writing: true) { coordinatedURL in
            for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: coordinatedURL) ?? [] {
                version.isResolved = true
            }
            try NSFileVersion.removeOtherVersionsOfItem(at: coordinatedURL)
        }
    }

    /// A stable identifier for `version` across separate
    /// `unresolvedConflictVersionsOfItem(at:)` calls (which may return fresh
    /// `NSFileVersion` instances for the same underlying version).
    private static func versionIdentifier(for version: NSFileVersion) -> String {
        let persistentID = version.persistentIdentifier
        // XML property lists sort dictionary keys deterministically (unlike
        // binary property lists or raw `NSKeyedArchiver` archives).
        if PropertyListSerialization.propertyList(persistentID, isValidFor: .xml),
           let xml = try? PropertyListSerialization.data(fromPropertyList: persistentID, format: .xml, options: 0) {
            return "plist:" + xml.base64EncodedString()
        }
        if let archived = try? NSKeyedArchiver.archivedData(withRootObject: persistentID, requiringSecureCoding: false) {
            return "archive:" + archived.base64EncodedString()
        }
        return "url:" + version.url.standardizedFileURL.path
    }

    /// Runs `body` on file `name` while iCloud keeps off it.
    private func coordinated<T>(
        _ name: String, writing: Bool, options: NSFileCoordinator.WritingOptions = .forReplacing, _ body: (URL) throws -> T
    ) throws -> T {
        let url = directory.appendingPathComponent(name)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<T, any Error>?
        if writing {
            coordinator.coordinate(writingItemAt: url, options: options, error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
