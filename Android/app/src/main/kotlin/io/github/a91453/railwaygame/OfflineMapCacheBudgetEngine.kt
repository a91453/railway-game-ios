package io.github.a91453.railwaygame

/*
 * Decision 2093: the Android 1:1 port of iOS's decision 1525 engine
 * (`Sources/GamePresentation/OfflineMapCacheBudgetEngine.swift`): stateless,
 * deterministic, whole-byte (`Long`) rules for storage tier classification,
 * manifest integrity and zip-bomb defence, catalogue validation, download
 * admission, protected/ordered eviction planning, storage audit summary and
 * verbatim reference lines.
 *
 * Pure Kotlin, whole numbers only: no floating point, no clock, no file system
 * and no Android dependency. Change iOS first:
 * `OfflineMapCacheBudgetEngineTest` reads the Swift sources and holds this file
 * to them.
 */

/** The state of a region's pack on the device (iOS `PackInstallState`). */
enum class PackInstallState(val rawValue: String) {
    /** Downloaded, unpacked and its checksum matched. */
    VERIFIED("verified"),

    /** The download stopped part way. */
    PARTIAL_DOWNLOAD("partialDownload"),

    /** The checksum or the unpacked files did not match. */
    CORRUPTED("corrupted"),

    /** Readable, but an older pack format than the app's. */
    STALE_SCHEMA("staleSchema"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): PackInstallState? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** How the device is connected (iOS `NetworkKind`). */
enum class NetworkKind(val rawValue: String) {
    WIFI("wifi"),
    CELLULAR("cellular"),
    OFFLINE("offline"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): NetworkKind? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** One region's pack as it is on the device (iOS `InstalledPackRecord`). */
data class InstalledPackRecord(
    val region: MapPackRegion,
    val schemaVersion: Int,
    /** Bytes the pack takes on the device now. */
    val installedBytes: Long,
    /**
     * When the region was last played or viewed, in whole seconds of any
     * monotonic clock the caller keeps (only the order matters).
     */
    val lastAccessSeconds: Long,
    /** A save not yet synced is on this region: never removed. */
    val isBoundToSave: Boolean,
    /** The player chose to keep it: never removed to make room while it works. */
    val isUserPinned: Boolean,
    val state: PackInstallState,
)

/** The device's storage and network when a decision is asked for (iOS `DeviceStorageSnapshot`). */
data class DeviceStorageSnapshot(
    /** Free bytes on the device. */
    val freeBytes: Long,
    /** Bytes the app's container takes (packs, caches, saves). */
    val appContainerBytes: Long,
    val network: NetworkKind,
    val isLowPowerMode: Boolean,
)

/** Which installed regions to remove to free a number of bytes (iOS `EvictionPlan`). */
data class EvictionPlan(
    /** Bytes asked for. */
    val targetBytes: Long,
    /** Regions that must go at least (the tier's region limit). */
    val minimumCount: Int,
    /** In removal order. */
    val candidates: List<EvictionCandidate>,
    val freeableBytes: Long,
    val satisfiesTarget: Boolean,
    /** Bytes still missing after every candidate goes; 0 when satisfied. */
    val shortfallBytes: Long,
    /** Regions that may never be removed now, ordered by raw value. */
    val protectedRegions: List<MapPackRegion>,
)

/** A problem of the whole catalogue (iOS `CatalogIssue`). */
sealed interface CatalogIssue {
    data class DuplicateRegion(val region: MapPackRegion) : CatalogIssue
    data class MissingRegion(val region: MapPackRegion) : CatalogIssue

    /** A catalogue pack marked as pinned: only a save on the device pins one. */
    data class CatalogPinnedBySave(val region: MapPackRegion) : CatalogIssue

    data class BundledBudgetExceeded(val bytes: Long) : CatalogIssue
    data class PackExceedsConstrainedBudget(val region: MapPackRegion) : CatalogIssue
    data class GenerousBudgetTooSmall(val totalUncompressedBytes: Long) : CatalogIssue
    data class Manifest(val region: MapPackRegion, val issue: ManifestIntegrityIssue) : CatalogIssue
}

/** The languages a storage hint is written in (iOS `StorageHintLanguage`). */
enum class StorageHintLanguage(val rawValue: String) {
    TRADITIONAL_CHINESE("zh-Hant"),
    ENGLISH("en"),
    JAPANESE("ja"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): StorageHintLanguage? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** A line the storage screen shows; most urgent first (iOS `StorageHint`). */
enum class StorageHint(val rawValue: String) {
    LOW_DEVICE_SPACE("lowDeviceSpace"),
    BROKEN_PACKS_FOUND("brokenPacksFound"),
    CLEANUP_SUGGESTED("cleanupSuggested"),
    RUNTIME_CACHE_OVER_BUDGET("runtimeCacheOverBudget"),
    HEALTHY("healthy"),
    ;

    /** The String Catalog key. */
    val localizationKey: String
        get() = "offlineMap.storage.$rawValue"

    /** The line in one language. */
    fun text(language: StorageHintLanguage): String = when (this) {
        LOW_DEVICE_SPACE -> when (language) {
            StorageHintLanguage.TRADITIONAL_CHINESE -> "裝置空間不足，請先清出空間再下載地圖。"
            StorageHintLanguage.ENGLISH -> "Your device is low on space. Free up some space before downloading maps."
            StorageHintLanguage.JAPANESE -> "端末の空き容量が不足しています。地図をダウンロードする前に空き容量を確保してください。"
        }
        BROKEN_PACKS_FOUND -> when (language) {
            StorageHintLanguage.TRADITIONAL_CHINESE -> "有地區的地圖沒有下載完整，可以移除後重新下載。"
            StorageHintLanguage.ENGLISH -> "Some region maps did not finish downloading. Remove them and download again."
            StorageHintLanguage.JAPANESE -> "ダウンロードが完了していない地域の地図があります。削除して再度ダウンロードできます。"
        }
        CLEANUP_SUGGESTED -> when (language) {
            StorageHintLanguage.TRADITIONAL_CHINESE -> "離線地圖快滿了，可以移除久未使用的地區。"
            StorageHintLanguage.ENGLISH -> "Offline maps are nearly full. You can remove regions you have not used for a while."
            StorageHintLanguage.JAPANESE -> "オフライン地図の容量が残りわずかです。しばらく使っていない地域を削除できます。"
        }
        RUNTIME_CACHE_OVER_BUDGET -> when (language) {
            StorageHintLanguage.TRADITIONAL_CHINESE -> "3D 地景暫存變大了，可以清除，需要時會自動重建。"
            StorageHintLanguage.ENGLISH -> "The 3D scenery cache has grown. You can clear it; it is rebuilt when needed."
            StorageHintLanguage.JAPANESE -> "3D 景観のキャッシュが大きくなっています。消去しても必要なときに自動で作り直されます。"
        }
        HEALTHY -> when (language) {
            StorageHintLanguage.TRADITIONAL_CHINESE -> "離線地圖空間充足。"
            StorageHintLanguage.ENGLISH -> "Offline maps have enough space."
            StorageHintLanguage.JAPANESE -> "オフライン地図の容量は十分です。"
        }
    }

    companion object {
        fun fromRawValue(rawValue: String): StorageHint? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** One region's line on the storage screen (iOS `RegionStorageUsage`). */
data class RegionStorageUsage(
    val region: MapPackRegion,
    val bytes: Long,
    /** Share of all managed bytes (packs and 3D cache), per mille, rounded down. */
    val sharePermille: Long,
    val state: PackInstallState,
    val isProtected: Boolean,
    /** Why it may be removed, or `null` when it may not. */
    val reclaimReason: EvictionReason?,
)

/** What the storage screen shows (iOS `StorageAuditSummary`). */
data class StorageAuditSummary(
    val tier: StorageTierProfile,
    val installedPackBytes: Long,
    val runtimeCacheBytes: Long,
    val totalManagedBytes: Long,
    val appContainerBytes: Long,
    /** Largest first, then by raw value. */
    val usages: List<RegionStorageUsage>,
    val runtimeCacheSharePermille: Long,
    /** Corrupted, partial and stale packs that may go. */
    val brokenReclaimableBytes: Long,
    /** Working packs that may go, least recently used first. */
    val evictableVerifiedBytes: Long,
    /** Broken packs and the 3D cache: removing them loses nothing. */
    val safelyReclaimableBytes: Long,
    val packBudgetBytes: Long,
    val packUsagePermille: Long,
    val autoCleanupRecommended: Boolean,
    val cleanupTargetBytes: Long,
    val hints: List<StorageHint>,
)

/** Decision 1525's rules: stateless, deterministic, whole bytes only (iOS `OfflineMapCacheBudgetEngine`). */
object OfflineMapCacheBudgetEngine {
    // MARK: Arithmetic

    /** `numerator * 1000 / denominator`, truncated toward zero; `Long.MAX_VALUE` on overflow or when `denominator <= 0`. */
    internal fun permille(numerator: Long, denominator: Long): Long {
        if (denominator <= 0L) return Long.MAX_VALUE
        val scaled = try {
            Math.multiplyExact(numerator, 1_000L)
        } catch (_: ArithmeticException) {
            return Long.MAX_VALUE
        }
        return scaled / denominator
    }

    /** `bytes * permille / 1000`, truncated toward zero; `Long.MAX_VALUE` on overflow. */
    internal fun scale(bytes: Long, permille: Long): Long {
        val scaled = try {
            Math.multiplyExact(bytes, permille)
        } catch (_: ArithmeticException) {
            return Long.MAX_VALUE
        }
        return scaled / 1_000L
    }

    /** A sum that stops at `Long.MAX_VALUE` instead of overflowing. */
    internal fun saturatingSum(values: List<Long>): Long {
        var total = 0L
        for (value in values) {
            total = try {
                Math.addExact(total, value)
            } catch (_: ArithmeticException) {
                return Long.MAX_VALUE
            }
        }
        return total
    }

    // MARK: Tiers

    /** The storage tier of a device with this much free space. */
    fun classifyStorageTier(
        freeBytes: Long,
        policy: OfflineMapCachePolicy = OfflineMapCachePolicy.standard,
    ): StorageTierProfile {
        if (freeBytes < policy.constrainedTierUpperBoundBytes) return StorageTierProfile.CONSTRAINED
        if (freeBytes > policy.generousTierLowerBoundBytes) return StorageTierProfile.GENEROUS
        return StorageTierProfile.STANDARD
    }

    // MARK: Integrity

    /** Every problem of a manifest, in a fixed order; empty when it can be trusted. */
    fun validateManifestIntegrity(
        manifest: RegionPackManifest,
        policy: OfflineMapCachePolicy = OfflineMapCachePolicy.standard,
    ): List<ManifestIntegrityIssue> {
        val issues = mutableListOf<ManifestIntegrityIssue>()
        if (manifest.schemaVersion != policy.currentPackSchemaVersion) {
            issues += ManifestIntegrityIssue.UnsupportedSchemaVersion(manifest.schemaVersion)
        }
        if (!isValidChecksumPrefix(manifest.sha256Prefix)) {
            issues += ManifestIntegrityIssue.InvalidChecksumPrefix
        }
        if (!isValidAppVersion(manifest.minAppVersion)) {
            issues += ManifestIntegrityIssue.InvalidMinAppVersion
        }

        val totalsValid = sizeIssues(
            compressed = manifest.compressedBytes,
            uncompressed = manifest.uncompressedBytes,
            layer = null,
            policy = policy,
            into = issues,
        )
        if (totalsValid) {
            val computed = permille(manifest.compressedBytes, manifest.uncompressedBytes)
            if (computed != manifest.compressionRatioPermille) {
                issues += ManifestIntegrityIssue.CompressionRatioMismatch(
                    stated = manifest.compressionRatioPermille,
                    computed = computed,
                )
            }
        }
        if (manifest.compressedBytes > policy.maxCompressedPackBytes) {
            issues += ManifestIntegrityIssue.CompressedPackTooLarge(manifest.compressedBytes)
        }
        if (manifest.uncompressedBytes > policy.maxUncompressedPackBytes) {
            issues += ManifestIntegrityIssue.UncompressedPackTooLarge(manifest.uncompressedBytes)
        }

        val seen = HashSet<MapPackAssetLayer>()
        val reportedDuplicates = HashSet<MapPackAssetLayer>()
        var runtimeReported = false
        for (entry in manifest.layers) {
            if (entry.layer.isRuntimeOnly && !runtimeReported) {
                issues += ManifestIntegrityIssue.RuntimeLayerInManifest
                runtimeReported = true
            }
            if (!seen.add(entry.layer) && reportedDuplicates.add(entry.layer)) {
                issues += ManifestIntegrityIssue.DuplicateLayer(entry.layer)
            }
            sizeIssues(
                compressed = entry.compressedBytes,
                uncompressed = entry.uncompressedBytes,
                layer = entry.layer,
                policy = policy,
                into = issues,
            )
        }

        val compressedSum = saturatingSum(manifest.layers.map { it.compressedBytes })
        if (compressedSum != manifest.compressedBytes) {
            issues += ManifestIntegrityIssue.CompressedSumMismatch(
                stated = manifest.compressedBytes,
                layerSum = compressedSum,
            )
        }
        val uncompressedSum = saturatingSum(manifest.layers.map { it.uncompressedBytes })
        if (uncompressedSum != manifest.uncompressedBytes) {
            issues += ManifestIntegrityIssue.UncompressedSumMismatch(
                stated = manifest.uncompressedBytes,
                layerSum = uncompressedSum,
            )
        }

        for (layer in MapPackAssetLayer.entries) {
            if (layer.isRequiredInPack && layer !in seen) {
                issues += ManifestIntegrityIssue.MissingRequiredLayer(layer)
            }
        }
        return issues
    }

    /** Appends the size problems of one pair; returns whether both sizes are positive. */
    private fun sizeIssues(
        compressed: Long,
        uncompressed: Long,
        layer: MapPackAssetLayer?,
        policy: OfflineMapCachePolicy,
        into: MutableList<ManifestIntegrityIssue>,
    ): Boolean {
        if (compressed <= 0L || uncompressed <= 0L) {
            into += ManifestIntegrityIssue.NonPositiveSize(layer)
            return false
        }
        if (compressed > uncompressed) {
            into += ManifestIntegrityIssue.CompressedLargerThanUncompressed(layer)
        }
        val expansion = permille(uncompressed, compressed)
        if (expansion > policy.maxExpansionRatioPermille) {
            into += ManifestIntegrityIssue.ExpansionRatioExceeded(layer, expansion)
        }
        return true
    }

    /** Sixteen lowercase hexadecimal digits, not all zero. */
    internal fun isValidChecksumPrefix(text: String): Boolean {
        val digits = text.encodeToByteArray()
        if (digits.size != OfflineMapCacheBudgetSpec.CHECKSUM_PREFIX_LENGTH) return false
        var hasNonZero = false
        for (byte in digits) {
            val code = byte.toInt() and 0xFF
            val hex = code in 0x30..0x39 || code in 0x61..0x66
            if (!hex) return false
            if (code != 0x30) hasNonZero = true
        }
        return hasNonZero
    }

    /** `major.minor.patch`, each 1 to 4 ASCII decimal digits. */
    internal fun isValidAppVersion(text: String): Boolean {
        val parts = text.split('.')
        if (parts.size != 3) return false
        return parts.all { part ->
            val bytes = part.encodeToByteArray()
            bytes.isNotEmpty() && bytes.size <= 4 && bytes.all { (it.toInt() and 0xFF) in 0x30..0x39 }
        }
    }

    // MARK: Catalogue

    /**
     * Every problem of a catalogue: each region once, the bundled packs within
     * the app's budget, each pack within the constrained tier, all of them
     * within the generous tier, none pinned, each manifest sound.
     */
    fun validateCatalog(
        catalog: List<RegionPackManifest>,
        policy: OfflineMapCachePolicy = OfflineMapCachePolicy.standard,
    ): List<CatalogIssue> {
        val issues = mutableListOf<CatalogIssue>()
        val seen = HashSet<MapPackRegion>()
        for (manifest in catalog) {
            if (!seen.add(manifest.region)) {
                issues += CatalogIssue.DuplicateRegion(manifest.region)
            }
        }
        for (region in MapPackRegion.entries) {
            if (region !in seen) {
                issues += CatalogIssue.MissingRegion(region)
            }
        }
        val bundled = saturatingSum(catalog.filter { it.region.isBundledAtLaunch }.map { it.compressedBytes })
        if (bundled > policy.bundledBinaryBudgetBytes) {
            issues += CatalogIssue.BundledBudgetExceeded(bundled)
        }
        for (manifest in catalog) {
            if (manifest.uncompressedBytes > policy.constrained.packBudgetBytes) {
                issues += CatalogIssue.PackExceedsConstrainedBudget(manifest.region)
            }
        }
        val total = saturatingSum(catalog.map { it.uncompressedBytes })
        if (total > policy.generous.packBudgetBytes) {
            issues += CatalogIssue.GenerousBudgetTooSmall(total)
        }
        for (manifest in catalog) {
            if (manifest.isPinnedByActiveSave) {
                issues += CatalogIssue.CatalogPinnedBySave(manifest.region)
            }
            for (issue in validateManifestIntegrity(manifest, policy)) {
                issues += CatalogIssue.Manifest(manifest.region, issue)
            }
        }
        return issues
    }

    // MARK: Eviction

    /**
     * Whether a record may never be removed now: the region being played, a
     * region an unsynced save is on, or the pack that ships in the app.
     */
    fun isProtected(record: InstalledPackRecord, activeRegion: MapPackRegion?): Boolean =
        record.region == activeRegion || record.isBoundToSave || record.region.isBundledAtLaunch

    /**
     * Why a record may be removed, or `null` when it may not. A player's pin
     * keeps a working (or stale but readable) pack; a broken one goes anyway,
     * since it has to be downloaded again.
     */
    fun evictionReason(record: InstalledPackRecord, activeRegion: MapPackRegion?): EvictionReason? {
        if (isProtected(record, activeRegion)) return null
        return when (record.state) {
            PackInstallState.CORRUPTED -> EvictionReason.CORRUPTED
            PackInstallState.PARTIAL_DOWNLOAD -> EvictionReason.PARTIAL_DOWNLOAD
            PackInstallState.STALE_SCHEMA -> if (record.isUserPinned) null else EvictionReason.STALE_SCHEMA
            PackInstallState.VERIFIED -> if (record.isUserPinned) null else EvictionReason.LEAST_RECENTLY_USED
        }
    }

    /**
     * The regions to remove, in order, to free [neededBytes] and at least
     * [minimumCount] regions: corrupted, then partial, then stale, then the
     * least recently used working pack; ties by raw value. Never the active
     * region, a save's region or the bundled pack.
     */
    fun planEviction(
        neededBytes: Long,
        installed: List<InstalledPackRecord>,
        activeRegion: MapPackRegion?,
        minimumCount: Int = 0,
    ): EvictionPlan {
        val target = maxOf(0L, neededBytes)
        val count = maxOf(0, minimumCount)
        val ordered = installed
            .mapNotNull { record -> evictionReason(record, activeRegion)?.let { record to it } }
            .sortedWith(
                compareBy<Pair<InstalledPackRecord, EvictionReason>>(
                    { it.second.rank },
                    { it.first.lastAccessSeconds },
                    { it.first.region.rawValue },
                ),
            )

        val candidates = mutableListOf<EvictionCandidate>()
        var freed = 0L
        for ((record, reason) in ordered) {
            if (freed >= target && candidates.size >= count) break
            val bytes = maxOf(0L, record.installedBytes)
            candidates += EvictionCandidate(record.region, bytes, reason)
            freed = saturatingSum(listOf(freed, bytes))
        }
        val protectedRegions = installed
            .filter { isProtected(it, activeRegion) }
            .map { it.region }
            .toSet()
            .sortedBy { it.rawValue }
        val satisfied = freed >= target && candidates.size >= count
        return EvictionPlan(
            targetBytes = target,
            minimumCount = count,
            candidates = candidates,
            freeableBytes = freed,
            satisfiesTarget = satisfied,
            shortfallBytes = maxOf(0L, target - freed),
            protectedRegions = protectedRegions,
        )
    }

    // MARK: Admission

    /**
     * Bytes a download needs free: the download itself, the unpacked pack
     * beside it at the peak, and the system's reserve on top.
     */
    fun requiredFreeBytes(
        pack: RegionPackManifest,
        policy: OfflineMapCachePolicy = OfflineMapCachePolicy.standard,
    ): Long = saturatingSum(listOf(pack.compressedBytes, pack.uncompressedBytes, policy.osReserveFloorBytes))

    /**
     * Whether and how a pack may be downloaded now.
     *
     * A corrupted or partial copy of the same region is replaced: its bytes
     * count as free. A stale copy stays until the new one is verified.
     */
    fun evaluateDownloadAdmission(
        pack: RegionPackManifest,
        installed: List<InstalledPackRecord>,
        device: DeviceStorageSnapshot,
        policy: OfflineMapCachePolicy = OfflineMapCachePolicy.standard,
        activeRegion: MapPackRegion? = null,
    ): CachePolicyDecision {
        val issues = validateManifestIntegrity(pack, policy)
        if (issues.any { it.isExpansionBomb }) return CachePolicyDecision.RejectExpansionBomb(issues)
        if (issues.isNotEmpty()) return CachePolicyDecision.RejectCorruptedIntegrity(issues)

        val sameRegion = installed.filter { it.region == pack.region }
        if (sameRegion.any { it.state == PackInstallState.VERIFIED && it.schemaVersion >= pack.schemaVersion }) {
            return CachePolicyDecision.AlreadyInstalled
        }
        if (device.network == NetworkKind.OFFLINE) return CachePolicyDecision.BlockOffline

        val replacedBytes = saturatingSum(
            sameRegion
                .filter { it.state == PackInstallState.CORRUPTED || it.state == PackInstallState.PARTIAL_DOWNLOAD }
                .map { maxOf(0L, it.installedBytes) },
        )
        val available = saturatingSum(listOf(maxOf(0L, device.freeBytes), replacedBytes))
        val spaceShortfall = maxOf(0L, requiredFreeBytes(pack, policy) - available)

        val others = installed.filter { it.region != pack.region }
        val quota = policy.quota(classifyStorageTier(device.freeBytes, policy))
        val installedOthers = saturatingSum(others.map { maxOf(0L, it.installedBytes) })
        val budgetOverflow = maxOf(0L, saturatingSum(listOf(installedOthers, pack.uncompressedBytes)) - quota.packBudgetBytes)
        val countOverflow = maxOf(0, others.size + 1 - quota.maxResidentRegions)
        val needed = maxOf(spaceShortfall, budgetOverflow)

        if (needed > 0L || countOverflow > 0) {
            val plan = planEviction(needed, others, activeRegion, countOverflow)
            if (plan.satisfiesTarget) return CachePolicyDecision.RequireEvictionFirst(plan.candidates)
            if (plan.shortfallBytes > 0L) return CachePolicyDecision.BlockInsufficientFreeSpace(plan.shortfallBytes)
            return CachePolicyDecision.BlockRegionLimitReached(quota.maxResidentRegions)
        }
        if (device.isLowPowerMode && pack.compressedBytes > policy.lowPowerDeferThresholdBytes) {
            return CachePolicyDecision.DeferUntilCharging
        }
        if (device.network == NetworkKind.CELLULAR && pack.compressedBytes > policy.cellularWarningThresholdBytes) {
            return CachePolicyDecision.WarnCellularData(pack.compressedBytes)
        }
        return CachePolicyDecision.AllowDownload
    }

    // MARK: Storage screen

    /**
     * The storage screen's numbers: each region's share, what can go safely,
     * whether to suggest a clean-up and how much it should free.
     */
    fun computeStorageAuditSummary(
        installed: List<InstalledPackRecord>,
        runtimeCacheBytes: Long,
        device: DeviceStorageSnapshot,
        policy: OfflineMapCachePolicy = OfflineMapCachePolicy.standard,
        activeRegion: MapPackRegion? = null,
    ): StorageAuditSummary {
        val tier = classifyStorageTier(device.freeBytes, policy)
        val quota = policy.quota(tier)
        val runtime = maxOf(0L, runtimeCacheBytes)
        val packBytes = saturatingSum(installed.map { maxOf(0L, it.installedBytes) })
        val total = saturatingSum(listOf(packBytes, runtime))

        fun share(bytes: Long): Long = if (total > 0L) permille(bytes, total) else 0L

        var broken = 0L
        var evictable = 0L
        val usages = installed.map { record ->
            val bytes = maxOf(0L, record.installedBytes)
            val reason = evictionReason(record, activeRegion)
            when (reason) {
                EvictionReason.CORRUPTED,
                EvictionReason.PARTIAL_DOWNLOAD,
                EvictionReason.STALE_SCHEMA,
                -> broken = saturatingSum(listOf(broken, bytes))
                EvictionReason.LEAST_RECENTLY_USED -> evictable = saturatingSum(listOf(evictable, bytes))
                null -> Unit
            }
            RegionStorageUsage(
                region = record.region,
                bytes = bytes,
                sharePermille = share(bytes),
                state = record.state,
                isProtected = isProtected(record, activeRegion),
                reclaimReason = reason,
            )
        }.sortedWith(
            compareByDescending<RegionStorageUsage> { it.bytes }
                .thenBy { it.region.rawValue },
        )

        val overHighWater = permille(packBytes, maxOf(1L, quota.packBudgetBytes)) >= quota.highWaterPermille
        val lowWaterBytes = scale(quota.packBudgetBytes, quota.lowWaterPermille)
        val packTarget = maxOf(if (overHighWater) maxOf(0L, packBytes - lowWaterBytes) else 0L, broken)
        val runtimeOver = runtime > quota.runtimeCacheBudgetBytes
        val runtimeTarget = if (runtimeOver) runtime - quota.runtimeCacheBudgetBytes else 0L
        val lowSpace = device.freeBytes < policy.osReserveFloorBytes

        val hints = mutableListOf<StorageHint>()
        if (lowSpace) hints += StorageHint.LOW_DEVICE_SPACE
        if (broken > 0L) hints += StorageHint.BROKEN_PACKS_FOUND
        if (overHighWater) hints += StorageHint.CLEANUP_SUGGESTED
        if (runtimeOver) hints += StorageHint.RUNTIME_CACHE_OVER_BUDGET
        if (hints.isEmpty()) hints += StorageHint.HEALTHY

        return StorageAuditSummary(
            tier = tier,
            installedPackBytes = packBytes,
            runtimeCacheBytes = runtime,
            totalManagedBytes = total,
            appContainerBytes = maxOf(0L, device.appContainerBytes),
            usages = usages,
            runtimeCacheSharePermille = share(runtime),
            brokenReclaimableBytes = broken,
            evictableVerifiedBytes = evictable,
            safelyReclaimableBytes = saturatingSum(listOf(broken, runtime)),
            packBudgetBytes = quota.packBudgetBytes,
            packUsagePermille = permille(packBytes, maxOf(1L, quota.packBudgetBytes)),
            autoCleanupRecommended = lowSpace || broken > 0L || overHighWater || runtimeOver,
            cleanupTargetBytes = saturatingSum(listOf(packTarget, runtimeTarget)),
            hints = hints,
        )
    }

    // MARK: Reference lines

    /**
     * One line per tier and per catalogue pack; decision 1525's text holds the
     * same lines, and the audit recomputes them.
     */
    fun referenceLines(
        policy: OfflineMapCachePolicy = OfflineMapCachePolicy.standard,
        catalog: List<RegionPackManifest> = OfflineMapCacheBudgetSpec.defaultCatalog,
    ): List<String> {
        val tiers = StorageTierProfile.entries.map { tier ->
            val quota = policy.quota(tier)
            "tier ${tier.rawValue} packBudget=${quota.packBudgetBytes} maxRegions=${quota.maxResidentRegions}" +
                " runtimeCache=${quota.runtimeCacheBudgetBytes} highWater=${quota.highWaterPermille} lowWater=${quota.lowWaterPermille}"
        }
        val packs = catalog.map { manifest ->
            "pack ${manifest.region.rawValue} bundled=${manifest.region.isBundledAtLaunch} compressed=${manifest.compressedBytes}" +
                " uncompressed=${manifest.uncompressedBytes} ratio=${manifest.compressionRatioPermille}" +
                " expansion=${permille(manifest.uncompressedBytes, manifest.compressedBytes)}" +
                " required=${requiredFreeBytes(manifest, policy)} sha=${manifest.sha256Prefix}"
        }
        return tiers + packs
    }
}
