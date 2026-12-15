// MARK: - Decision 1525: OFFLINE-MAP-CACHE-STORAGE-BUDGET-SPEC (engine)

/// The state of a region's pack on the device.
public enum PackInstallState: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Downloaded, unpacked and its checksum matched.
    case verified
    /// The download stopped part way.
    case partialDownload
    /// The checksum or the unpacked files did not match.
    case corrupted
    /// Readable, but an older pack format than the app's.
    case staleSchema
}

/// How the device is connected.
public enum NetworkKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case wifi
    case cellular
    case offline
}

/// One region's pack as it is on the device.
public struct InstalledPackRecord: Sendable, Equatable, Hashable, Codable {
    public let region: MapPackRegion
    public let schemaVersion: Int
    /// Bytes the pack takes on the device now.
    public let installedBytes: Int64
    /// When the region was last played or viewed, in whole seconds of any
    /// monotonic clock the caller keeps (only the order matters).
    public let lastAccessSeconds: Int64
    /// A save not yet synced is on this region: never removed.
    public let isBoundToSave: Bool
    /// The player chose to keep it: never removed to make room while it works.
    public let isUserPinned: Bool
    public let state: PackInstallState

    public init(
        region: MapPackRegion,
        schemaVersion: Int,
        installedBytes: Int64,
        lastAccessSeconds: Int64,
        isBoundToSave: Bool,
        isUserPinned: Bool,
        state: PackInstallState
    ) {
        self.region = region
        self.schemaVersion = schemaVersion
        self.installedBytes = installedBytes
        self.lastAccessSeconds = lastAccessSeconds
        self.isBoundToSave = isBoundToSave
        self.isUserPinned = isUserPinned
        self.state = state
    }
}

/// The device's storage and network when a decision is asked for.
public struct DeviceStorageSnapshot: Sendable, Equatable, Hashable, Codable {
    /// Free bytes on the device.
    public let freeBytes: Int64
    /// Bytes the app's container takes (packs, caches, saves).
    public let appContainerBytes: Int64
    public let network: NetworkKind
    public let isLowPowerMode: Bool

    public init(freeBytes: Int64, appContainerBytes: Int64, network: NetworkKind, isLowPowerMode: Bool) {
        self.freeBytes = freeBytes
        self.appContainerBytes = appContainerBytes
        self.network = network
        self.isLowPowerMode = isLowPowerMode
    }
}

/// Which installed regions to remove to free a number of bytes.
public struct EvictionPlan: Sendable, Equatable, Hashable, Codable {
    /// Bytes asked for.
    public let targetBytes: Int64
    /// Regions that must go at least (the tier's region limit).
    public let minimumCount: Int
    /// In removal order.
    public let candidates: [EvictionCandidate]
    public let freeableBytes: Int64
    public let satisfiesTarget: Bool
    /// Bytes still missing after every candidate goes; 0 when satisfied.
    public let shortfallBytes: Int64
    /// Regions that may never be removed now, by raw value.
    public let protectedRegions: [MapPackRegion]

    public init(
        targetBytes: Int64,
        minimumCount: Int,
        candidates: [EvictionCandidate],
        freeableBytes: Int64,
        satisfiesTarget: Bool,
        shortfallBytes: Int64,
        protectedRegions: [MapPackRegion]
    ) {
        self.targetBytes = targetBytes
        self.minimumCount = minimumCount
        self.candidates = candidates
        self.freeableBytes = freeableBytes
        self.satisfiesTarget = satisfiesTarget
        self.shortfallBytes = shortfallBytes
        self.protectedRegions = protectedRegions
    }
}

/// A problem of the whole catalogue.
public enum CatalogIssue: Sendable, Equatable, Hashable, Codable {
    case duplicateRegion(MapPackRegion)
    case missingRegion(MapPackRegion)
    /// A catalogue pack marked as pinned: only a save on the device pins one.
    case catalogPinnedBySave(MapPackRegion)
    case bundledBudgetExceeded(bytes: Int64)
    case packExceedsConstrainedBudget(MapPackRegion)
    case generousBudgetTooSmall(totalUncompressedBytes: Int64)
    case manifest(region: MapPackRegion, issue: ManifestIntegrityIssue)
}

/// The languages a storage hint is written in.
public enum StorageHintLanguage: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case traditionalChinese = "zh-Hant"
    case english = "en"
    case japanese = "ja"
}

/// A line the storage screen shows; most urgent first.
public enum StorageHint: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case lowDeviceSpace
    case brokenPacksFound
    case cleanupSuggested
    case runtimeCacheOverBudget
    case healthy

    /// The String Catalog key.
    public var localizationKey: String { "offlineMap.storage.\(rawValue)" }

    /// The line in one language.
    public func text(_ language: StorageHintLanguage) -> String {
        switch (self, language) {
        case (.lowDeviceSpace, .traditionalChinese): "裝置空間不足，請先清出空間再下載地圖。"
        case (.lowDeviceSpace, .english): "Your device is low on space. Free up some space before downloading maps."
        case (.lowDeviceSpace, .japanese): "端末の空き容量が不足しています。地図をダウンロードする前に空き容量を確保してください。"
        case (.brokenPacksFound, .traditionalChinese): "有地區的地圖沒有下載完整，可以移除後重新下載。"
        case (.brokenPacksFound, .english): "Some region maps did not finish downloading. Remove them and download again."
        case (.brokenPacksFound, .japanese): "ダウンロードが完了していない地域の地図があります。削除して再度ダウンロードできます。"
        case (.cleanupSuggested, .traditionalChinese): "離線地圖快滿了，可以移除久未使用的地區。"
        case (.cleanupSuggested, .english): "Offline maps are nearly full. You can remove regions you have not used for a while."
        case (.cleanupSuggested, .japanese): "オフライン地図の容量が残りわずかです。しばらく使っていない地域を削除できます。"
        case (.runtimeCacheOverBudget, .traditionalChinese): "3D 地景暫存變大了，可以清除，需要時會自動重建。"
        case (.runtimeCacheOverBudget, .english): "The 3D scenery cache has grown. You can clear it; it is rebuilt when needed."
        case (.runtimeCacheOverBudget, .japanese): "3D 景観のキャッシュが大きくなっています。消去しても必要なときに自動で作り直されます。"
        case (.healthy, .traditionalChinese): "離線地圖空間充足。"
        case (.healthy, .english): "Offline maps have enough space."
        case (.healthy, .japanese): "オフライン地図の容量は十分です。"
        }
    }
}

/// One region's line on the storage screen.
public struct RegionStorageUsage: Sendable, Equatable, Hashable, Codable {
    public let region: MapPackRegion
    public let bytes: Int64
    /// Share of all managed bytes (packs and 3D cache), per mille, rounded down.
    public let sharePermille: Int64
    public let state: PackInstallState
    public let isProtected: Bool
    /// Why it may be removed, or `nil` when it may not.
    public let reclaimReason: EvictionReason?

    public init(region: MapPackRegion, bytes: Int64, sharePermille: Int64, state: PackInstallState, isProtected: Bool, reclaimReason: EvictionReason?) {
        self.region = region
        self.bytes = bytes
        self.sharePermille = sharePermille
        self.state = state
        self.isProtected = isProtected
        self.reclaimReason = reclaimReason
    }
}

/// What the storage screen shows.
public struct StorageAuditSummary: Sendable, Equatable, Hashable, Codable {
    public let tier: StorageTierProfile
    public let installedPackBytes: Int64
    public let runtimeCacheBytes: Int64
    public let totalManagedBytes: Int64
    public let appContainerBytes: Int64
    /// Largest first, then by raw value.
    public let usages: [RegionStorageUsage]
    public let runtimeCacheSharePermille: Int64
    /// Corrupted, partial and stale packs that may go.
    public let brokenReclaimableBytes: Int64
    /// Working packs that may go, least recently used first.
    public let evictableVerifiedBytes: Int64
    /// Broken packs and the 3D cache: removing them loses nothing.
    public let safelyReclaimableBytes: Int64
    public let packBudgetBytes: Int64
    public let packUsagePermille: Int64
    public let autoCleanupRecommended: Bool
    public let cleanupTargetBytes: Int64
    public let hints: [StorageHint]

    public init(
        tier: StorageTierProfile,
        installedPackBytes: Int64,
        runtimeCacheBytes: Int64,
        totalManagedBytes: Int64,
        appContainerBytes: Int64,
        usages: [RegionStorageUsage],
        runtimeCacheSharePermille: Int64,
        brokenReclaimableBytes: Int64,
        evictableVerifiedBytes: Int64,
        safelyReclaimableBytes: Int64,
        packBudgetBytes: Int64,
        packUsagePermille: Int64,
        autoCleanupRecommended: Bool,
        cleanupTargetBytes: Int64,
        hints: [StorageHint]
    ) {
        self.tier = tier
        self.installedPackBytes = installedPackBytes
        self.runtimeCacheBytes = runtimeCacheBytes
        self.totalManagedBytes = totalManagedBytes
        self.appContainerBytes = appContainerBytes
        self.usages = usages
        self.runtimeCacheSharePermille = runtimeCacheSharePermille
        self.brokenReclaimableBytes = brokenReclaimableBytes
        self.evictableVerifiedBytes = evictableVerifiedBytes
        self.safelyReclaimableBytes = safelyReclaimableBytes
        self.packBudgetBytes = packBudgetBytes
        self.packUsagePermille = packUsagePermille
        self.autoCleanupRecommended = autoCleanupRecommended
        self.cleanupTargetBytes = cleanupTargetBytes
        self.hints = hints
    }
}

/// Decision 1525's rules: stateless, deterministic, whole bytes only.
public enum OfflineMapCacheBudgetEngine {
    // MARK: Arithmetic

    /// `a × 1000 ÷ b`, rounded down; `Int64.max` on overflow or when `b ≤ 0`.
    static func permille(_ numerator: Int64, of denominator: Int64) -> Int64 {
        guard denominator > 0 else { return Int64.max }
        let (scaled, overflow) = numerator.multipliedReportingOverflow(by: 1000)
        return overflow ? Int64.max : scaled / denominator
    }

    /// `bytes × permille ÷ 1000`, rounded down; `Int64.max` on overflow.
    static func scale(_ bytes: Int64, permille: Int64) -> Int64 {
        let (scaled, overflow) = bytes.multipliedReportingOverflow(by: permille)
        return overflow ? Int64.max : scaled / 1000
    }

    /// A sum that stops at `Int64.max` instead of trapping.
    static func saturatingSum(_ values: [Int64]) -> Int64 {
        var total: Int64 = 0
        for value in values {
            let (sum, overflow) = total.addingReportingOverflow(value)
            if overflow { return Int64.max }
            total = sum
        }
        return total
    }

    // MARK: Tiers

    /// The storage tier of a device with this much free space.
    public static func classifyStorageTier(freeBytes: Int64, policy: OfflineMapCachePolicy = .standard) -> StorageTierProfile {
        if freeBytes < policy.constrainedTierUpperBoundBytes { return .constrained }
        if freeBytes > policy.generousTierLowerBoundBytes { return .generous }
        return .standard
    }

    // MARK: Integrity

    /// Every problem of a manifest, in a fixed order; empty when it can be
    /// trusted.
    public static func validateManifestIntegrity(_ manifest: RegionPackManifest, policy: OfflineMapCachePolicy = .standard) -> [ManifestIntegrityIssue] {
        var issues: [ManifestIntegrityIssue] = []
        if manifest.schemaVersion != policy.currentPackSchemaVersion {
            issues.append(.unsupportedSchemaVersion(manifest.schemaVersion))
        }
        if !isValidChecksumPrefix(manifest.sha256Prefix) {
            issues.append(.invalidChecksumPrefix)
        }
        if !isValidAppVersion(manifest.minAppVersion) {
            issues.append(.invalidMinAppVersion)
        }

        let totalsValid = sizeIssues(compressed: manifest.compressedBytes, uncompressed: manifest.uncompressedBytes, layer: nil, policy: policy, into: &issues)
        if totalsValid {
            let computed = permille(manifest.compressedBytes, of: manifest.uncompressedBytes)
            if computed != manifest.compressionRatioPermille {
                issues.append(.compressionRatioMismatch(stated: manifest.compressionRatioPermille, computed: computed))
            }
        }
        if manifest.compressedBytes > policy.maxCompressedPackBytes {
            issues.append(.compressedPackTooLarge(bytes: manifest.compressedBytes))
        }
        if manifest.uncompressedBytes > policy.maxUncompressedPackBytes {
            issues.append(.uncompressedPackTooLarge(bytes: manifest.uncompressedBytes))
        }

        var seen: Set<MapPackAssetLayer> = []
        var reportedDuplicates: Set<MapPackAssetLayer> = []
        var runtimeReported = false
        for entry in manifest.layers {
            if entry.layer.isRuntimeOnly, !runtimeReported {
                issues.append(.runtimeLayerInManifest)
                runtimeReported = true
            }
            if !seen.insert(entry.layer).inserted, reportedDuplicates.insert(entry.layer).inserted {
                issues.append(.duplicateLayer(entry.layer))
            }
            _ = sizeIssues(compressed: entry.compressedBytes, uncompressed: entry.uncompressedBytes, layer: entry.layer, policy: policy, into: &issues)
        }

        let compressedSum = saturatingSum(manifest.layers.map(\.compressedBytes))
        if compressedSum != manifest.compressedBytes {
            issues.append(.compressedSumMismatch(stated: manifest.compressedBytes, layerSum: compressedSum))
        }
        let uncompressedSum = saturatingSum(manifest.layers.map(\.uncompressedBytes))
        if uncompressedSum != manifest.uncompressedBytes {
            issues.append(.uncompressedSumMismatch(stated: manifest.uncompressedBytes, layerSum: uncompressedSum))
        }

        for layer in MapPackAssetLayer.allCases where layer.isRequiredInPack && !seen.contains(layer) {
            issues.append(.missingRequiredLayer(layer))
        }
        return issues
    }

    /// Appends the size problems of one pair; returns whether both sizes are
    /// positive.
    private static func sizeIssues(
        compressed: Int64,
        uncompressed: Int64,
        layer: MapPackAssetLayer?,
        policy: OfflineMapCachePolicy,
        into issues: inout [ManifestIntegrityIssue]
    ) -> Bool {
        guard compressed > 0, uncompressed > 0 else {
            issues.append(.nonPositiveSize(layer: layer))
            return false
        }
        if compressed > uncompressed {
            issues.append(.compressedLargerThanUncompressed(layer: layer))
        }
        let expansion = permille(uncompressed, of: compressed)
        if expansion > policy.maxExpansionRatioPermille {
            issues.append(.expansionRatioExceeded(layer: layer, permille: expansion))
        }
        return true
    }

    /// Sixteen lowercase hexadecimal digits, not all zero.
    static func isValidChecksumPrefix(_ text: String) -> Bool {
        let digits = Array(text.utf8)
        guard digits.count == OfflineMapCacheBudgetSpec.checksumPrefixLength else { return false }
        let hex = digits.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
        return hex && digits.contains { $0 != 0x30 }
    }

    /// `major.minor.patch`, each a run of decimal digits.
    static func isValidAppVersion(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.utf8.count <= 4 && part.utf8.allSatisfy { (0x30...0x39).contains($0) }
        }
    }

    // MARK: Catalogue

    /// Every problem of a catalogue: each region once, the bundled packs
    /// within the app's budget, each pack within the constrained tier, all
    /// of them within the generous tier, none pinned, each manifest sound.
    public static func validateCatalog(_ catalog: [RegionPackManifest], policy: OfflineMapCachePolicy = .standard) -> [CatalogIssue] {
        var issues: [CatalogIssue] = []
        var seen: Set<MapPackRegion> = []
        for manifest in catalog where !seen.insert(manifest.region).inserted {
            issues.append(.duplicateRegion(manifest.region))
        }
        for region in MapPackRegion.allCases where !seen.contains(region) {
            issues.append(.missingRegion(region))
        }
        let bundled = saturatingSum(catalog.filter { $0.region.isBundledAtLaunch }.map(\.compressedBytes))
        if bundled > policy.bundledBinaryBudgetBytes {
            issues.append(.bundledBudgetExceeded(bytes: bundled))
        }
        for manifest in catalog where manifest.uncompressedBytes > policy.constrained.packBudgetBytes {
            issues.append(.packExceedsConstrainedBudget(manifest.region))
        }
        let total = saturatingSum(catalog.map(\.uncompressedBytes))
        if total > policy.generous.packBudgetBytes {
            issues.append(.generousBudgetTooSmall(totalUncompressedBytes: total))
        }
        for manifest in catalog {
            if manifest.isPinnedByActiveSave {
                issues.append(.catalogPinnedBySave(manifest.region))
            }
            for issue in validateManifestIntegrity(manifest, policy: policy) {
                issues.append(.manifest(region: manifest.region, issue: issue))
            }
        }
        return issues
    }

    // MARK: Eviction

    /// Whether a record may never be removed now: the region being played,
    /// a region an unsynced save is on, or the pack that ships in the app.
    public static func isProtected(_ record: InstalledPackRecord, activeRegion: MapPackRegion?) -> Bool {
        record.region == activeRegion || record.isBoundToSave || record.region.isBundledAtLaunch
    }

    /// Why a record may be removed, or `nil` when it may not. A player's pin
    /// keeps a working (or stale but readable) pack; a broken one goes
    /// anyway, since it has to be downloaded again.
    public static func evictionReason(_ record: InstalledPackRecord, activeRegion: MapPackRegion?) -> EvictionReason? {
        if isProtected(record, activeRegion: activeRegion) { return nil }
        switch record.state {
        case .corrupted: return .corrupted
        case .partialDownload: return .partialDownload
        case .staleSchema: return record.isUserPinned ? nil : .staleSchema
        case .verified: return record.isUserPinned ? nil : .leastRecentlyUsed
        }
    }

    /// The regions to remove, in order, to free `neededBytes` and at least
    /// `minimumCount` regions: corrupted, then partial, then stale, then the
    /// least recently used working pack; ties by raw value. Never the active
    /// region, a save's region or the bundled pack.
    public static func planEviction(
        neededBytes: Int64,
        installed: [InstalledPackRecord],
        activeRegion: MapPackRegion?,
        minimumCount: Int = 0
    ) -> EvictionPlan {
        let target = max(0, neededBytes)
        let count = max(0, minimumCount)
        let ordered = installed
            .compactMap { record -> (InstalledPackRecord, EvictionReason)? in
                evictionReason(record, activeRegion: activeRegion).map { (record, $0) }
            }
            .sorted { lhs, rhs in
                if lhs.1.rank != rhs.1.rank { return lhs.1.rank < rhs.1.rank }
                if lhs.0.lastAccessSeconds != rhs.0.lastAccessSeconds { return lhs.0.lastAccessSeconds < rhs.0.lastAccessSeconds }
                return lhs.0.region.rawValue < rhs.0.region.rawValue
            }

        var candidates: [EvictionCandidate] = []
        var freed: Int64 = 0
        for (record, reason) in ordered {
            if freed >= target, candidates.count >= count { break }
            let bytes = max(0, record.installedBytes)
            candidates.append(EvictionCandidate(region: record.region, bytes: bytes, reason: reason))
            freed = saturatingSum([freed, bytes])
        }
        let protectedRegions = Set(installed.filter { isProtected($0, activeRegion: activeRegion) }.map(\.region))
            .sorted { $0.rawValue < $1.rawValue }
        let satisfied = freed >= target && candidates.count >= count
        return EvictionPlan(
            targetBytes: target,
            minimumCount: count,
            candidates: candidates,
            freeableBytes: freed,
            satisfiesTarget: satisfied,
            shortfallBytes: max(0, target - freed),
            protectedRegions: protectedRegions
        )
    }

    // MARK: Admission

    /// Bytes a download needs free: the download itself, the unpacked pack
    /// beside it at the peak, and the system's reserve on top.
    public static func requiredFreeBytes(for pack: RegionPackManifest, policy: OfflineMapCachePolicy = .standard) -> Int64 {
        saturatingSum([pack.compressedBytes, pack.uncompressedBytes, policy.osReserveFloorBytes])
    }

    /// Whether and how a pack may be downloaded now. In order: a manifest
    /// that does not add up is rejected; a verified current copy is already
    /// there; no network blocks; missing room (free space under the reserve,
    /// the tier's pack budget or its region limit) asks for removals or
    /// blocks with the exact shortfall; Low Power Mode defers a large pack;
    /// mobile data asks first; otherwise the download goes.
    ///
    /// A corrupted or partial copy of the same region is replaced: its bytes
    /// count as free. A stale copy stays until the new one is verified.
    public static func evaluateDownloadAdmission(
        pack: RegionPackManifest,
        installed: [InstalledPackRecord],
        device: DeviceStorageSnapshot,
        policy: OfflineMapCachePolicy = .standard,
        activeRegion: MapPackRegion? = nil
    ) -> CachePolicyDecision {
        let issues = validateManifestIntegrity(pack, policy: policy)
        if issues.contains(where: \.isExpansionBomb) { return .rejectExpansionBomb(issues: issues) }
        if !issues.isEmpty { return .rejectCorruptedIntegrity(issues: issues) }

        let sameRegion = installed.filter { $0.region == pack.region }
        if sameRegion.contains(where: { $0.state == .verified && $0.schemaVersion >= pack.schemaVersion }) {
            return .alreadyInstalled
        }
        if device.network == .offline { return .blockOffline }

        let replacedBytes = saturatingSum(sameRegion.filter { $0.state == .corrupted || $0.state == .partialDownload }.map { max(0, $0.installedBytes) })
        let available = saturatingSum([max(0, device.freeBytes), replacedBytes])
        let spaceShortfall = max(0, requiredFreeBytes(for: pack, policy: policy) - available)

        let others = installed.filter { $0.region != pack.region }
        let quota = policy.quota(for: classifyStorageTier(freeBytes: device.freeBytes, policy: policy))
        let installedOthers = saturatingSum(others.map { max(0, $0.installedBytes) })
        let budgetOverflow = max(0, saturatingSum([installedOthers, pack.uncompressedBytes]) - quota.packBudgetBytes)
        let countOverflow = max(0, others.count + 1 - quota.maxResidentRegions)
        let needed = max(spaceShortfall, budgetOverflow)

        if needed > 0 || countOverflow > 0 {
            let plan = planEviction(neededBytes: needed, installed: others, activeRegion: activeRegion, minimumCount: countOverflow)
            if plan.satisfiesTarget { return .requireEvictionFirst(candidates: plan.candidates) }
            if plan.shortfallBytes > 0 { return .blockInsufficientFreeSpace(shortfallBytes: plan.shortfallBytes) }
            return .blockRegionLimitReached(limit: quota.maxResidentRegions)
        }
        if device.isLowPowerMode, pack.compressedBytes > policy.lowPowerDeferThresholdBytes {
            return .deferUntilCharging
        }
        if device.network == .cellular, pack.compressedBytes > policy.cellularWarningThresholdBytes {
            return .warnCellularData(bytes: pack.compressedBytes)
        }
        return .allowDownload
    }

    // MARK: Storage screen

    /// The storage screen's numbers: each region's share, what can go
    /// safely, whether to suggest a clean-up and how much it should free.
    public static func computeStorageAuditSummary(
        installed: [InstalledPackRecord],
        runtimeCacheBytes: Int64,
        device: DeviceStorageSnapshot,
        policy: OfflineMapCachePolicy = .standard,
        activeRegion: MapPackRegion? = nil
    ) -> StorageAuditSummary {
        let tier = classifyStorageTier(freeBytes: device.freeBytes, policy: policy)
        let quota = policy.quota(for: tier)
        let runtime = max(0, runtimeCacheBytes)
        let packBytes = saturatingSum(installed.map { max(0, $0.installedBytes) })
        let total = saturatingSum([packBytes, runtime])

        func share(_ bytes: Int64) -> Int64 { total > 0 ? permille(bytes, of: total) : 0 }

        var broken: Int64 = 0
        var evictable: Int64 = 0
        let usages = installed.map { record -> RegionStorageUsage in
            let bytes = max(0, record.installedBytes)
            let reason = evictionReason(record, activeRegion: activeRegion)
            switch reason {
            case .corrupted, .partialDownload, .staleSchema: broken = saturatingSum([broken, bytes])
            case .leastRecentlyUsed: evictable = saturatingSum([evictable, bytes])
            case nil: break
            }
            return RegionStorageUsage(
                region: record.region,
                bytes: bytes,
                sharePermille: share(bytes),
                state: record.state,
                isProtected: isProtected(record, activeRegion: activeRegion),
                reclaimReason: reason
            )
        }
        .sorted { lhs, rhs in
            lhs.bytes != rhs.bytes ? lhs.bytes > rhs.bytes : lhs.region.rawValue < rhs.region.rawValue
        }

        let overHighWater = permille(packBytes, of: max(1, quota.packBudgetBytes)) >= quota.highWaterPermille
        let lowWaterBytes = scale(quota.packBudgetBytes, permille: quota.lowWaterPermille)
        let packTarget = max(overHighWater ? max(0, packBytes - lowWaterBytes) : 0, broken)
        let runtimeOver = runtime > quota.runtimeCacheBudgetBytes
        let runtimeTarget = runtimeOver ? runtime - quota.runtimeCacheBudgetBytes : 0
        let lowSpace = device.freeBytes < policy.osReserveFloorBytes

        var hints: [StorageHint] = []
        if lowSpace { hints.append(.lowDeviceSpace) }
        if broken > 0 { hints.append(.brokenPacksFound) }
        if overHighWater { hints.append(.cleanupSuggested) }
        if runtimeOver { hints.append(.runtimeCacheOverBudget) }
        if hints.isEmpty { hints.append(.healthy) }

        return StorageAuditSummary(
            tier: tier,
            installedPackBytes: packBytes,
            runtimeCacheBytes: runtime,
            totalManagedBytes: total,
            appContainerBytes: max(0, device.appContainerBytes),
            usages: usages,
            runtimeCacheSharePermille: share(runtime),
            brokenReclaimableBytes: broken,
            evictableVerifiedBytes: evictable,
            safelyReclaimableBytes: saturatingSum([broken, runtime]),
            packBudgetBytes: quota.packBudgetBytes,
            packUsagePermille: permille(packBytes, of: max(1, quota.packBudgetBytes)),
            autoCleanupRecommended: lowSpace || broken > 0 || overHighWater || runtimeOver,
            cleanupTargetBytes: saturatingSum([packTarget, runtimeTarget]),
            hints: hints
        )
    }

    // MARK: Reference lines

    /// One line per tier and per catalogue pack; the decision's text holds
    /// the same lines, and the audit recomputes them.
    public static func referenceLines(policy: OfflineMapCachePolicy = .standard, catalog: [RegionPackManifest] = OfflineMapCacheBudgetSpec.defaultCatalog) -> [String] {
        let tiers = StorageTierProfile.allCases.map { tier -> String in
            let quota = policy.quota(for: tier)
            return "tier \(tier.rawValue) packBudget=\(quota.packBudgetBytes) maxRegions=\(quota.maxResidentRegions)"
                + " runtimeCache=\(quota.runtimeCacheBudgetBytes) highWater=\(quota.highWaterPermille) lowWater=\(quota.lowWaterPermille)"
        }
        let packs = catalog.map { manifest -> String in
            "pack \(manifest.region.rawValue) bundled=\(manifest.region.isBundledAtLaunch) compressed=\(manifest.compressedBytes)"
                + " uncompressed=\(manifest.uncompressedBytes) ratio=\(manifest.compressionRatioPermille)"
                + " expansion=\(permille(manifest.uncompressedBytes, of: manifest.compressedBytes))"
                + " required=\(requiredFreeBytes(for: manifest, policy: policy)) sha=\(manifest.sha256Prefix)"
        }
        return tiers + packs
    }
}
