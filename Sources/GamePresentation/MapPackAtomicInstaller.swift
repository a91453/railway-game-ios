import Foundation

// Decision 2557 (P1-5): pre-download / pre-copy storage admission checks via
// `OfflineMapCacheBudgetEngine.evaluateDownloadAdmission` and atomic staged
// directory / file replacement so a full disk, power loss, I/O error or
// cancellation never destroys an already-working map pack on the device.

/// Pure-Swift storage admission preflight and atomic staged installation for
/// offline map packs (decision 2557). Testable on both macOS and Linux.
public enum MapPackAtomicInstaller {
    /// Result of checking network reachability and free disk capacity before
    /// downloading or copying a map pack.
    public enum AdmissionVerdict: Equatable, Sendable {
        case allowed
        case blockedOffline
        case blockedInsufficientSpace(shortfallBytes: Int64)
        case rejectedManifest
    }

    /// One file that must be present (and optionally match an exact byte size)
    /// inside a staging directory before atomic commit.
    public struct StagedFileExpectation: Equatable, Sendable {
        public let relativePath: String
        public let expectedBytes: Int64?

        public init(relativePath: String, expectedBytes: Int64?) {
            self.relativePath = relativePath
            self.expectedBytes = expectedBytes
        }
    }

    /// Errors raised while verifying or atomically committing a staged pack.
    public enum InstallError: Error, Equatable, Sendable {
        case insufficientFreeSpace(shortfallBytes: Int64)
        case emptyStagedPack
        case missingStagedFile(String)
        case sizeMismatch(file: String, expected: Int64, actual: Int64)
        case validationFailed(String)
    }

    /// Maps an `OverseasMap` to `OfflineMapCacheBudgetSpec`'s `MapPackRegion`.
    public static func cacheRegion(for city: OverseasMap) -> MapPackRegion {
        switch city {
        case .hongKong: .hongKong
        case .rovaniemi: .finland
        case .fukuoka: .fukuoka
        case .kansai: .jpKansai
        case .tokyo: .jpTokyo
        }
    }

    /// Queries the real available disk capacity at `url` via
    /// `volumeAvailableCapacityForImportantUsageKey` on Apple platforms,
    /// falling back to `FileManager.attributesOfFileSystem` `.systemFreeSize`
    /// on Linux or when the resource value is unavailable.
    public static func availableDiskBytes(at url: URL, fileManager: FileManager = .default) -> Int64? {
        #if os(iOS) || os(macOS)
        if let free = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        {
            return free
        }
        #endif
        let attributes = try? fileManager.attributesOfFileSystem(forPath: url.path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
    }

    /// Decision 2580: what the files under `folder` take, hidden ones too;
    /// 0 when it is not there.
    public static func fileBytes(under folder: URL, fileManager: FileManager = .default) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let walker = fileManager.enumerator(at: folder, includingPropertiesForKeys: Array(keys), options: []) else { return 0 }
        var sizes: [Int64] = []
        for case let url as URL in walker {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            sizes.append(Int64(values.fileSize ?? 0))
        }
        return OfflineMapCacheBudgetEngine.saturatingSum(sizes)
    }

    /// Decision 2580: the room that removing a pack gives back before it is
    /// fetched again: the app's own copies of it, and the system's files of
    /// it as measured (`systemBytes`), or as its `pack.json` lists them
    /// (`listedBytes`) where the system says it holds the pack but its
    /// files cannot be seen.
    public static func replacedBytes(copyBytes: Int64, systemBytes: Int64, listedBytes: Int64, isOnDevice: Bool) -> Int64 {
        let system = systemBytes > 0 ? systemBytes : (isOnDevice ? max(0, listedBytes) : 0)
        return OfflineMapCacheBudgetEngine.saturatingSum([max(0, copyBytes), system])
    }

    /// Evaluates whether downloading `city`'s pack, or a part of it, is
    /// admitted given real `freeBytes` and `network`.
    ///
    /// Decision 2580: `requiredBytesOverride` is the pack's real size, as
    /// its `pack.json` lists it: that and the system's reserve must be free.
    /// Only where it is not known is the estimate of
    /// `OfflineMapCacheBudgetSpec.defaultCatalog` asked for instead.
    /// `replacedBytes` is what goes before the pack is fetched again
    /// (``replacedBytes(copyBytes:systemBytes:listedBytes:isOnDevice:)``),
    /// counted as free.
    ///
    /// - Note: Always checks offline first so airplane mode fails immediately.
    ///   If `freeBytes` is `nil` (filesystem did not report capacity), only
    ///   network and manifest integrity are enforced.
    public static func evaluateDownloadAdmission(
        city: OverseasMap,
        freeBytes: Int64?,
        network: NetworkKind,
        requiredBytesOverride: Int64? = nil,
        replacedBytes: Int64 = 0,
        isLowPowerMode: Bool = false,
        policy: OfflineMapCachePolicy = .standard
    ) -> AdmissionVerdict {
        if network == .offline {
            return .blockedOffline
        }
        let region = cacheRegion(for: city)
        guard let specManifest = OfflineMapCacheBudgetSpec.manifest(for: region) else {
            return .rejectedManifest
        }
        guard let freeBytes else {
            return .allowed
        }
        let clampedFree = max(0, freeBytes)
        if let overrideBytes = requiredBytesOverride, overrideBytes > 0 {
            let issues = OfflineMapCacheBudgetEngine.validateManifestIntegrity(specManifest, policy: policy)
            if !issues.isEmpty {
                return .rejectedManifest
            }
            let needed = OfflineMapCacheBudgetEngine.saturatingSum([overrideBytes, policy.osReserveFloorBytes])
            let available = OfflineMapCacheBudgetEngine.saturatingSum([clampedFree, max(0, replacedBytes)])
            if available < needed {
                return .blockedInsufficientSpace(shortfallBytes: needed - available)
            }
            return .allowed
        }
        // The engine counts a broken pack of the same region as room.
        let replaced = replacedBytes > 0 ? [InstalledPackRecord(
            region: region, schemaVersion: specManifest.schemaVersion, installedBytes: replacedBytes,
            lastAccessSeconds: 0, isBoundToSave: false, isUserPinned: false, state: .corrupted
        )] : []
        let snapshot = DeviceStorageSnapshot(
            freeBytes: clampedFree,
            appContainerBytes: 0,
            network: network,
            isLowPowerMode: isLowPowerMode
        )
        let decision = OfflineMapCacheBudgetEngine.evaluateDownloadAdmission(
            pack: specManifest,
            installed: replaced,
            device: snapshot,
            policy: policy
        )
        switch decision {
        case .blockOffline:
            return .blockedOffline
        case let .blockInsufficientFreeSpace(shortfallBytes):
            return .blockedInsufficientSpace(shortfallBytes: shortfallBytes)
        case .rejectCorruptedIntegrity, .rejectExpansionBomb:
            return .rejectedManifest
        case .allowDownload, .warnCellularData, .deferUntilCharging, .alreadyInstalled,
             .requireEvictionFirst, .blockRegionLimitReached:
            return .allowed
        }
    }

    /// Evaluates whether copying `requiredBytes` of `city` to local disk is
    /// admitted given real `freeBytes`: the copy and the system's reserve
    /// must fit beside what is there, as a copy is staged before it replaces
    /// another. Local copies need no network.
    ///
    /// Decision 2580: a whole pack (`isFullPack`) is judged by its real size
    /// too; only one whose size is not known (0) by the estimate.
    public static func evaluateCopyAdmission(
        city: OverseasMap,
        requiredBytes: Int64,
        freeBytes: Int64?,
        isFullPack: Bool = false,
        policy: OfflineMapCachePolicy = .standard
    ) -> AdmissionVerdict {
        guard let freeBytes else { return .allowed }
        if isFullPack, requiredBytes <= 0 {
            return evaluateDownloadAdmission(city: city, freeBytes: freeBytes, network: .wifi, policy: policy)
        }
        let clampedFree = max(0, freeBytes)
        let needed = OfflineMapCacheBudgetEngine.saturatingSum([max(0, requiredBytes), policy.osReserveFloorBytes])
        guard clampedFree < needed else { return .allowed }
        return .blockedInsufficientSpace(shortfallBytes: needed - clampedFree)
    }

    /// Decision 2613: how much room to free after a copy of `requiredBytes`
    /// found the disk full: what the reserve is short of with `freeBytes`
    /// left, or the copy itself where that says there is room.
    public static func diskFullShortfall(city: OverseasMap, requiredBytes: Int64, freeBytes: Int64?) -> Int64 {
        if case let .blockedInsufficientSpace(shortfall) = evaluateCopyAdmission(
            city: city, requiredBytes: requiredBytes, freeBytes: freeBytes
        ) {
            return shortfall
        }
        return max(1, requiredBytes)
    }

    /// Decision 2613: the room an extra pack (no city's, so in no estimate)
    /// must find beside the system's reserve.
    public static let extraPackBytes: Int64 = 64 * 1_048_576

    /// Decision 2613: whether there is room to fetch an extra pack; `true`
    /// when the system does not say how much is free.
    public static func admitsExtraPack(freeBytes: Int64?, policy: OfflineMapCachePolicy = .standard) -> Bool {
        guard let freeBytes else { return true }
        return freeBytes >= OfflineMapCacheBudgetEngine.saturatingSum([policy.osReserveFloorBytes, extraPackBytes])
    }

    /// Stages a complete map pack directory into a sibling temporary directory
    /// next to `destination`, verifies every expected file exists with the
    /// listed byte size and passes `verifyFile`, and then atomically replaces
    /// `destination` via `FileManager.replaceItemAt` (or `moveItem` if
    /// `destination` does not yet exist).
    ///
    /// On any thrown error, size mismatch, or validation failure, the `defer`
    /// block deletes the staging directory and leaves `destination` untouched.
    public static func installDirectoryAtomically(
        destination: URL,
        stagingRun: String,
        expectedFiles: [StagedFileExpectation],
        fileManager: FileManager = .default,
        stageInto: (_ stagingDirectory: URL) throws -> Void,
        verifyFile: ((_ relativePath: String, _ stagedURL: URL) throws -> Void)? = nil
    ) throws {
        guard !expectedFiles.isEmpty else {
            throw InstallError.emptyStagedPack
        }
        let parent = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let stagingDirectory = parent.appendingPathComponent(
            MapPackCopyBudget.stagingName(run: stagingRun),
            isDirectory: true
        )
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        defer {
            if fileManager.fileExists(atPath: stagingDirectory.path) {
                try? fileManager.removeItem(at: stagingDirectory)
            }
        }

        try stageInto(stagingDirectory)

        for expectation in expectedFiles {
            let stagedFile = stagingDirectory.appendingPathComponent(expectation.relativePath)
            guard fileManager.fileExists(atPath: stagedFile.path),
                  let size = (try? fileManager.attributesOfItem(atPath: stagedFile.path)[.size] as? NSNumber)?.int64Value
            else {
                throw InstallError.missingStagedFile(expectation.relativePath)
            }
            if let expectedBytes = expectation.expectedBytes, size != expectedBytes {
                throw InstallError.sizeMismatch(file: expectation.relativePath, expected: expectedBytes, actual: size)
            }
            if let verifyFile {
                try verifyFile(expectation.relativePath, stagedFile)
            }
        }

        try commitStagedItem(stagingURL: stagingDirectory, destination: destination, fileManager: fileManager)
    }

    /// Atomically replaces a single file at `destination` with `stagedFile`
    /// via `FileManager.replaceItemAt` (or `moveItem` when absent), never
    /// unlinking `destination` before the replacement is ready.
    public static func replaceFileAtomically(
        stagedFile: URL,
        at destination: URL,
        fileManager: FileManager = .default
    ) throws {
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try commitStagedItem(stagingURL: stagedFile, destination: destination, fileManager: fileManager)
    }

    /// Atomically swaps `stagingURL` into `destination`. Uses
    /// `FileManager.replaceItemAt` when `destination` already exists.
    private static func commitStagedItem(
        stagingURL: URL,
        destination: URL,
        fileManager: FileManager
    ) throws {
        if fileManager.fileExists(atPath: destination.path) {
            #if canImport(Darwin)
            _ = try fileManager.replaceItemAt(destination, withItemAt: stagingURL)
            #else
            do {
                _ = try fileManager.replaceItemAt(destination, withItemAt: stagingURL)
            } catch {
                // Fallback for non-Darwin filesystems where `replaceItemAt`
                // cannot directly overwrite a non-empty directory: swap via a
                // sibling backup and roll back if the move fails.
                let backup = destination.deletingLastPathComponent()
                    .appendingPathComponent(".backup-\(UUID().uuidString)")
                try fileManager.moveItem(at: destination, to: backup)
                do {
                    try fileManager.moveItem(at: stagingURL, to: destination)
                    try? fileManager.removeItem(at: backup)
                } catch {
                    try? fileManager.moveItem(at: backup, to: destination)
                    throw error
                }
            }
            #endif
        } else {
            try fileManager.moveItem(at: stagingURL, to: destination)
        }
    }
}
