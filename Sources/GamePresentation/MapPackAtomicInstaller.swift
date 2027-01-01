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

    /// Evaluates whether downloading `city` (or an optional part with
    /// `requiredBytesOverride`) is admitted given real `freeBytes` and
    /// `network`. Delegates to
    /// `OfflineMapCacheBudgetEngine.evaluateDownloadAdmission` so the OS
    /// reserve floor and manifest integrity policy stay in one place.
    ///
    /// - Note: Always checks offline first so airplane mode fails immediately.
    ///   If `freeBytes` is `nil` (filesystem did not report capacity), only
    ///   network and manifest integrity are enforced.
    public static func evaluateDownloadAdmission(
        city: OverseasMap,
        freeBytes: Int64?,
        network: NetworkKind,
        requiredBytesOverride: Int64? = nil,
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
            if clampedFree < needed {
                return .blockedInsufficientSpace(shortfallBytes: needed - clampedFree)
            }
            return .allowed
        }
        let snapshot = DeviceStorageSnapshot(
            freeBytes: clampedFree,
            appContainerBytes: 0,
            network: network,
            isLowPowerMode: isLowPowerMode
        )
        let decision = OfflineMapCacheBudgetEngine.evaluateDownloadAdmission(
            pack: specManifest,
            installed: [],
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
    /// admitted given real `freeBytes`. Local copies do not require network
    /// reachability, so `.wifi` is passed to `evaluateDownloadAdmission`.
    public static func evaluateCopyAdmission(
        city: OverseasMap,
        requiredBytes: Int64,
        freeBytes: Int64?,
        isFullPack: Bool = false,
        policy: OfflineMapCachePolicy = .standard
    ) -> AdmissionVerdict {
        guard let freeBytes else { return .allowed }
        let clampedFree = max(0, freeBytes)
        // Always guarantee the requested copy plus the OS reserve floor fit.
        if requiredBytes > 0 {
            let directNeeded = OfflineMapCacheBudgetEngine.saturatingSum([requiredBytes, policy.osReserveFloorBytes])
            if clampedFree < directNeeded {
                return .blockedInsufficientSpace(shortfallBytes: directNeeded - clampedFree)
            }
        }
        return evaluateDownloadAdmission(
            city: city,
            freeBytes: clampedFree,
            network: .wifi,
            requiredBytesOverride: isFullPack ? nil : (requiredBytes > 0 ? requiredBytes : nil),
            isLowPowerMode: false,
            policy: policy
        )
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
