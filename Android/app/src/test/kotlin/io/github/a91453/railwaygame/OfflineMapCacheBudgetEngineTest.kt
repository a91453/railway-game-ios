package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.security.MessageDigest
import io.github.a91453.railwaygame.OfflineMapCacheBudgetEngine as Engine
import io.github.a91453.railwaygame.OfflineMapCacheBudgetSpec as Spec

/**
 * Decision 2093: the Android 1:1 port of iOS's decision 1525
 * (`OfflineMapCacheBudgetSpec.swift` and `OfflineMapCacheBudgetEngine.swift`).
 *
 * First runs all 29 test cases of
 * `Tests/GamePresentationTests/OfflineMapCacheBudgetTests.swift` by matching
 * names and exact numbers, then checks arithmetic saturation and admission
 * boundaries, and finally reads the Swift sources, GameCore `RegionID`,
 * decision 1525 and the Python audit script directly to guard against drift.
 */
class OfflineMapCacheBudgetEngineTest {
    private val mib: Long = 1_048_576L
    private val gib: Long = 1_073_741_824L

    // region Helpers

    private fun record(
        region: MapPackRegion,
        mibSize: Long,
        access: Long,
        state: PackInstallState = PackInstallState.VERIFIED,
        save: Boolean = false,
        pin: Boolean = false,
        schemaVersion: Int = Spec.CURRENT_PACK_SCHEMA_VERSION,
    ) = InstalledPackRecord(
        region = region,
        schemaVersion = schemaVersion,
        installedBytes = mibSize * mib,
        lastAccessSeconds = access,
        isBoundToSave = save,
        isUserPinned = pin,
        state = state,
    )

    private fun device(
        free: Long,
        network: NetworkKind = NetworkKind.WIFI,
        lowPower: Boolean = false,
        appContainer: Long = 2L * gib,
    ) = DeviceStorageSnapshot(
        freeBytes = free,
        appContainerBytes = appContainer,
        network = network,
        isLowPowerMode = lowPower,
    )

    private fun pack(region: MapPackRegion): RegionPackManifest =
        requireNotNull(Spec.manifest(region)) { "Missing manifest for $region" }

    private fun manifest(
        layers: List<LayerSizeBreakdown>,
        sha: String = "0123456789abcdef",
        version: String = "1.2.3",
        schema: Int = Spec.CURRENT_PACK_SCHEMA_VERSION,
    ): RegionPackManifest {
        val compressed = layers.sumOf { it.compressedBytes }
        val uncompressed = layers.sumOf { it.uncompressedBytes }
        return RegionPackManifest(
            region = MapPackRegion.FINLAND,
            schemaVersion = schema,
            compressedBytes = compressed,
            uncompressedBytes = uncompressed,
            compressionRatioPermille = if (uncompressed > 0L) compressed * 1_000L / uncompressed else 0L,
            sha256Prefix = sha,
            minAppVersion = version,
            layers = layers,
            isPinnedByActiveSave = false,
        )
    }

    private fun requiredLayers(compressed: Long = 10L, uncompressed: Long = 30L): MutableList<LayerSizeBreakdown> =
        mutableListOf(
            MapPackAssetLayer.ELEVATION_DEM,
            MapPackAssetLayer.COASTLINE_WATER,
            MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY,
            MapPackAssetLayer.TIMETABLE_METADATA,
        ).mapTo(mutableListOf()) {
            LayerSizeBreakdown(it, compressed * mib, uncompressed * mib)
        }

    // endregion

    // region iOS's 29 cases (Tests/GamePresentationTests/OfflineMapCacheBudgetTests.swift)

    @Test
    fun defaultCatalogValidatesWithEightUniqueRegions() {
        assertEquals(emptyList<CatalogIssue>(), Engine.validateCatalog(Spec.defaultCatalog))
        assertEquals(MapPackRegion.entries, Spec.defaultCatalog.map { it.region })
        assertEquals(8, Spec.defaultCatalog.map { it.region }.toSet().size)
        assertEquals(8, Spec.defaultCatalog.map { it.sha256Prefix }.toSet().size)
    }

    @Test
    fun catalogLayerSumsRatiosAndExpansionHold() {
        for (manifest in Spec.defaultCatalog) {
            assertEquals("${manifest.region}", manifest.compressedBytes, manifest.layers.sumOf { it.compressedBytes })
            assertEquals("${manifest.region}", manifest.uncompressedBytes, manifest.layers.sumOf { it.uncompressedBytes })
            assertEquals(manifest.compressedBytes * 1_000L / manifest.uncompressedBytes, manifest.compressionRatioPermille)
            assertTrue(manifest.uncompressedBytes * 1_000L / manifest.compressedBytes <= Spec.MAX_EXPANSION_RATIO_PERMILLE)
            assertTrue(manifest.compressedBytes <= Spec.MAX_COMPRESSED_PACK_BYTES)
            assertTrue(manifest.uncompressedBytes <= Spec.MAX_UNCOMPRESSED_PACK_BYTES)
            assertFalse(manifest.layers.any { it.layer.isRuntimeOnly })
            for (layer in manifest.layers) {
                assertTrue(layer.uncompressedBytes * 1_000L / layer.compressedBytes <= Spec.MAX_EXPANSION_RATIO_PERMILLE)
            }
            assertEquals(Spec.CURRENT_PACK_SCHEMA_VERSION, manifest.schemaVersion)
            assertFalse(manifest.isPinnedByActiveSave)
        }
    }

    @Test
    fun bundledPackFitsTheAppBudgetAndOthersAreDownloads() {
        val bundled = Spec.defaultCatalog.filter { it.region.isBundledAtLaunch }
        assertEquals(listOf(MapPackRegion.TAIWAN), bundled.map { it.region })
        assertTrue(bundled.sumOf { it.compressedBytes } <= Spec.BUNDLED_BINARY_BUDGET_BYTES)
        assertEquals(7, MapPackRegion.entries.count { !it.isBundledAtLaunch })
        assertEquals("rovaniemi", MapPackRegion.FINLAND.gameRegionKey)
        assertEquals("jp-kansai", MapPackRegion.JP_KANSAI.gameRegionKey)
        assertEquals("hongKong", MapPackRegion.HONG_KONG.gameRegionKey)
    }

    @Test
    fun catalogIssuesCatchDuplicateMissingAndOverBudget() {
        val catalog = Spec.defaultCatalog.toMutableList()
        catalog[1] = pack(MapPackRegion.TAIWAN)
        val issues = Engine.validateCatalog(catalog)
        assertTrue(CatalogIssue.DuplicateRegion(MapPackRegion.TAIWAN) in issues)
        assertTrue(CatalogIssue.MissingRegion(MapPackRegion.FUKUOKA) in issues)
        assertTrue(CatalogIssue.BundledBudgetExceeded(2L * 173_015_040L) in issues)
    }

    @Test
    fun storageTierBoundaries() {
        assertEquals(StorageTierProfile.CONSTRAINED, Engine.classifyStorageTier(-1L))
        assertEquals(StorageTierProfile.CONSTRAINED, Engine.classifyStorageTier(0L))
        assertEquals(StorageTierProfile.CONSTRAINED, Engine.classifyStorageTier(2L * gib - 1L))
        assertEquals(StorageTierProfile.STANDARD, Engine.classifyStorageTier(2L * gib))
        assertEquals(StorageTierProfile.STANDARD, Engine.classifyStorageTier(8L * gib))
        assertEquals(StorageTierProfile.GENEROUS, Engine.classifyStorageTier(8L * gib + 1L))
        assertEquals(StorageTierProfile.GENEROUS, Engine.classifyStorageTier(Long.MAX_VALUE))
    }

    @Test
    fun tierQuotasAreOrderedAndGenerousHoldsEveryRegion() {
        val quotas = StorageTierProfile.entries.map { OfflineMapCachePolicy.standard.quota(it) }
        assertEquals(
            listOf(StorageTierProfile.CONSTRAINED, StorageTierProfile.STANDARD, StorageTierProfile.GENEROUS),
            quotas.map { it.tier },
        )
        for ((lower, upper) in quotas.zipWithNext()) {
            assertTrue(lower.packBudgetBytes < upper.packBudgetBytes)
            assertTrue(lower.maxResidentRegions < upper.maxResidentRegions)
            assertTrue(lower.runtimeCacheBudgetBytes < upper.runtimeCacheBudgetBytes)
        }
        for (quota in quotas) {
            assertTrue(quota.lowWaterPermille < quota.highWaterPermille)
            assertTrue(quota.highWaterPermille <= 1_000L)
        }
        val total = Spec.defaultCatalog.sumOf { it.uncompressedBytes }
        assertTrue(total <= Spec.GENEROUS_PACK_BUDGET_BYTES)
        assertEquals(MapPackRegion.entries.size, Spec.GENEROUS_MAX_RESIDENT_REGIONS)
        assertTrue(Spec.defaultCatalog.all { it.uncompressedBytes <= Spec.CONSTRAINED_PACK_BUDGET_BYTES })
    }

    @Test
    fun wifiDownloadIsAllowed() {
        val decision = Engine.evaluateDownloadAdmission(
            pack = pack(MapPackRegion.FUKUOKA),
            installed = emptyList(),
            device = device(free = 10L * gib),
        )
        assertEquals(CachePolicyDecision.AllowDownload, decision)
    }

    @Test
    fun cellularDownloadWarnsWithItsSize() {
        val fukuoka = pack(MapPackRegion.FUKUOKA)
        val decision = Engine.evaluateDownloadAdmission(
            pack = fukuoka,
            installed = emptyList(),
            device = device(free = 10L * gib, network = NetworkKind.CELLULAR),
        )
        assertEquals(CachePolicyDecision.WarnCellularData(127_926_272L), decision)
    }

    @Test
    fun offlineIsBlockedAndAlreadyInstalledIsReported() {
        val fukuoka = pack(MapPackRegion.FUKUOKA)
        assertEquals(
            CachePolicyDecision.BlockOffline,
            Engine.evaluateDownloadAdmission(fukuoka, emptyList(), device(free = 10L * gib, network = NetworkKind.OFFLINE)),
        )
        val installed = listOf(record(MapPackRegion.FUKUOKA, mibSize = 466L, access = 1L))
        assertEquals(
            CachePolicyDecision.AlreadyInstalled,
            Engine.evaluateDownloadAdmission(fukuoka, installed, device(free = 10L * gib, network = NetworkKind.OFFLINE)),
        )
    }

    @Test
    fun lowPowerModeDefersOnlyLargePacks() {
        val tokyo = pack(MapPackRegion.JP_TOKYO)
        val finland = pack(MapPackRegion.FINLAND)
        assertEquals(
            CachePolicyDecision.DeferUntilCharging,
            Engine.evaluateDownloadAdmission(tokyo, emptyList(), device(free = 10L * gib, lowPower = true)),
        )
        assertEquals(
            CachePolicyDecision.AllowDownload,
            Engine.evaluateDownloadAdmission(finland, emptyList(), device(free = 10L * gib, lowPower = true)),
        )
    }

    @Test
    fun systemReserveFloorIsNeverEaten() {
        val fukuoka = pack(MapPackRegion.FUKUOKA)
        val required = Engine.requiredFreeBytes(fukuoka)
        assertEquals(127_926_272L + 488_636_416L + Spec.OS_RESERVE_FLOOR_BYTES, required)
        assertEquals(
            CachePolicyDecision.AllowDownload,
            Engine.evaluateDownloadAdmission(fukuoka, emptyList(), device(free = required)),
        )
        assertEquals(
            CachePolicyDecision.BlockInsufficientFreeSpace(1L),
            Engine.evaluateDownloadAdmission(fukuoka, emptyList(), device(free = required - 1L)),
        )
    }

    @Test
    fun regionLimitAsksToRemoveTheLeastRecentlyUsed() {
        val installed = listOf(
            record(MapPackRegion.JP_KANSAI, mibSize = 646L, access = 5L),
            record(MapPackRegion.JP_SANYO, mibSize = 374L, access = 9L),
            record(MapPackRegion.JP_NAGOYA, mibSize = 456L, access = 7L),
            record(MapPackRegion.HONG_KONG, mibSize = 312L, access = 8L),
        )
        val decision = Engine.evaluateDownloadAdmission(
            pack = pack(MapPackRegion.JP_TOKYO),
            installed = installed,
            device = device(free = 5L * gib / 2L),
        )
        assertEquals(
            CachePolicyDecision.RequireEvictionFirst(
                listOf(EvictionCandidate(MapPackRegion.JP_KANSAI, 646L * mib, EvictionReason.LEAST_RECENTLY_USED)),
            ),
            decision,
        )
    }

    @Test
    fun tightSpaceRemovesACorruptedPackBeforeAnOlderWorkingOne() {
        val installed = listOf(
            record(MapPackRegion.HONG_KONG, mibSize = 100L, access = 50L, state = PackInstallState.CORRUPTED),
            record(MapPackRegion.FUKUOKA, mibSize = 466L, access = 1L),
        )
        val decision = Engine.evaluateDownloadAdmission(
            pack = pack(MapPackRegion.FINLAND),
            installed = installed,
            device = device(free = 1_288_490_188L),
        )
        assertEquals(
            CachePolicyDecision.RequireEvictionFirst(
                listOf(EvictionCandidate(MapPackRegion.HONG_KONG, 100L * mib, EvictionReason.CORRUPTED)),
            ),
            decision,
        )
    }

    @Test
    fun everyRegionPinnedGivesTheExactShortfall() {
        val installed = listOf(
            record(MapPackRegion.FUKUOKA, mibSize = 466L, access = 1L, save = true),
            record(MapPackRegion.HONG_KONG, mibSize = 312L, access = 2L),
        )
        val free = gib + 100L * mib
        val finland = pack(MapPackRegion.FINLAND)
        val decision = Engine.evaluateDownloadAdmission(
            pack = finland,
            installed = installed,
            device = device(free = free),
            activeRegion = MapPackRegion.HONG_KONG,
        )
        assertEquals(CachePolicyDecision.BlockInsufficientFreeSpace(Engine.requiredFreeBytes(finland) - free), decision)
        assertEquals(CachePolicyDecision.BlockInsufficientFreeSpace(171_966_464L), decision)
    }

    @Test
    fun regionLimitWithNothingRemovableBlocks() {
        val installed = listOf(
            record(MapPackRegion.FUKUOKA, mibSize = 100L, access = 1L, save = true),
            record(MapPackRegion.JP_SANYO, mibSize = 100L, access = 2L, pin = true),
            record(MapPackRegion.JP_NAGOYA, mibSize = 100L, access = 3L, pin = true),
            record(MapPackRegion.HONG_KONG, mibSize = 100L, access = 4L),
        )
        val decision = Engine.evaluateDownloadAdmission(
            pack = pack(MapPackRegion.FINLAND),
            installed = installed,
            device = device(free = 5L * gib),
            activeRegion = MapPackRegion.HONG_KONG,
        )
        assertEquals(CachePolicyDecision.BlockRegionLimitReached(4), decision)
    }

    @Test
    fun corruptedCopyOfTheSameRegionCountsAsFreeSpace() {
        val finland = pack(MapPackRegion.FINLAND)
        val required = Engine.requiredFreeBytes(finland)
        val broken = listOf(record(MapPackRegion.FINLAND, mibSize = 60L, access = 1L, state = PackInstallState.CORRUPTED))
        assertEquals(
            CachePolicyDecision.AllowDownload,
            Engine.evaluateDownloadAdmission(finland, broken, device(free = required - 50L * mib)),
        )
        val stale = listOf(record(MapPackRegion.FINLAND, mibSize = 60L, access = 1L, state = PackInstallState.STALE_SCHEMA))
        assertEquals(
            CachePolicyDecision.BlockInsufficientFreeSpace(50L * mib),
            Engine.evaluateDownloadAdmission(finland, stale, device(free = required - 50L * mib)),
        )
    }

    @Test
    fun evictionOrderAndProtections() {
        val installed = listOf(
            record(MapPackRegion.TAIWAN, mibSize = 640L, access = 0L),
            record(MapPackRegion.JP_KANSAI, mibSize = 646L, access = 3L),
            record(MapPackRegion.JP_TOKYO, mibSize = 887L, access = 1L, save = true),
            record(MapPackRegion.JP_SANYO, mibSize = 100L, access = 9L, state = PackInstallState.CORRUPTED),
            record(MapPackRegion.JP_NAGOYA, mibSize = 50L, access = 8L, state = PackInstallState.PARTIAL_DOWNLOAD),
            record(MapPackRegion.HONG_KONG, mibSize = 312L, access = 7L, state = PackInstallState.STALE_SCHEMA),
            record(MapPackRegion.FUKUOKA, mibSize = 466L, access = 0L, state = PackInstallState.CORRUPTED),
            record(MapPackRegion.FINLAND, mibSize = 207L, access = 2L),
        )
        val plan = Engine.planEviction(Long.MAX_VALUE, installed, activeRegion = MapPackRegion.FUKUOKA)
        assertEquals(
            listOf(
                MapPackRegion.JP_SANYO,
                MapPackRegion.JP_NAGOYA,
                MapPackRegion.HONG_KONG,
                MapPackRegion.FINLAND,
                MapPackRegion.JP_KANSAI,
            ),
            plan.candidates.map { it.region },
        )
        assertEquals(
            listOf(
                EvictionReason.CORRUPTED,
                EvictionReason.PARTIAL_DOWNLOAD,
                EvictionReason.STALE_SCHEMA,
                EvictionReason.LEAST_RECENTLY_USED,
                EvictionReason.LEAST_RECENTLY_USED,
            ),
            plan.candidates.map { it.reason },
        )
        assertEquals(listOf(MapPackRegion.FUKUOKA, MapPackRegion.JP_TOKYO, MapPackRegion.TAIWAN), plan.protectedRegions)
        assertEquals((100L + 50L + 312L + 207L + 646L) * mib, plan.freeableBytes)
        assertFalse(plan.satisfiesTarget)
        assertEquals(Long.MAX_VALUE - plan.freeableBytes, plan.shortfallBytes)
    }

    @Test
    fun evictionStopsAtTheTargetAndTiesGoByRegionID() {
        val installed = listOf(
            record(MapPackRegion.JP_KANSAI, mibSize = 300L, access = 4L),
            record(MapPackRegion.FUKUOKA, mibSize = 300L, access = 4L),
            record(MapPackRegion.HONG_KONG, mibSize = 300L, access = 9L),
        )
        val plan = Engine.planEviction(300L * mib, installed, activeRegion = null)
        assertEquals(listOf(MapPackRegion.FUKUOKA), plan.candidates.map { it.region })
        assertTrue(plan.satisfiesTarget)
        assertEquals(0L, plan.shortfallBytes)

        val two = Engine.planEviction(300L * mib + 1L, installed, activeRegion = null)
        assertEquals(listOf(MapPackRegion.FUKUOKA, MapPackRegion.JP_KANSAI), two.candidates.map { it.region })

        val none = Engine.planEviction(0L, installed, activeRegion = null)
        assertEquals(emptyList<EvictionCandidate>(), none.candidates)
        assertTrue(none.satisfiesTarget)
    }

    @Test
    fun userPinKeepsWorkingPacksButNotBrokenOnes() {
        val installed = listOf(
            record(MapPackRegion.JP_KANSAI, mibSize = 300L, access = 1L, pin = true),
            record(MapPackRegion.HONG_KONG, mibSize = 200L, access = 2L, state = PackInstallState.STALE_SCHEMA, pin = true),
            record(MapPackRegion.JP_SANYO, mibSize = 100L, access = 3L, state = PackInstallState.PARTIAL_DOWNLOAD, pin = true),
        )
        val plan = Engine.planEviction(Long.MAX_VALUE, installed, activeRegion = null)
        assertEquals(
            listOf(EvictionCandidate(MapPackRegion.JP_SANYO, 100L * mib, EvictionReason.PARTIAL_DOWNLOAD)),
            plan.candidates,
        )
    }

    @Test
    fun zipBombLayerIsRejected() {
        val layers = requiredLayers()
        layers += LayerSizeBreakdown(MapPackAssetLayer.BUILDING_FOOTPRINTS, 1L * mib, 7L * mib)
        val bomb = manifest(layers)
        val issues = Engine.validateManifestIntegrity(bomb)
        assertEquals(
            listOf(ManifestIntegrityIssue.ExpansionRatioExceeded(MapPackAssetLayer.BUILDING_FOOTPRINTS, 7_000L)),
            issues,
        )
        assertEquals(
            CachePolicyDecision.RejectExpansionBomb(issues),
            Engine.evaluateDownloadAdmission(bomb, emptyList(), device(free = 10L * gib)),
        )
    }

    @Test
    fun oversizedAndOverflowingPacksAreBombs() {
        val huge = manifest(requiredLayers(compressed = 60L, uncompressed = 300L))
        assertTrue(
            ManifestIntegrityIssue.UncompressedPackTooLarge(1_200L * mib) in Engine.validateManifestIntegrity(huge),
        )
        val overflow = RegionPackManifest(
            region = MapPackRegion.FINLAND,
            schemaVersion = Spec.CURRENT_PACK_SCHEMA_VERSION,
            compressedBytes = 1L,
            uncompressedBytes = Long.MAX_VALUE,
            compressionRatioPermille = 0L,
            sha256Prefix = "0123456789abcdef",
            minAppVersion = "1.0.0",
            layers = requiredLayers(),
            isPinnedByActiveSave = false,
        )
        val issues = Engine.validateManifestIntegrity(overflow)
        assertTrue(ManifestIntegrityIssue.ExpansionRatioExceeded(null, Long.MAX_VALUE) in issues)
        val decision = Engine.evaluateDownloadAdmission(overflow, emptyList(), device(free = 10L * gib))
        assertTrue("an overflowing pack must be rejected as a bomb", decision is CachePolicyDecision.RejectExpansionBomb)
    }

    @Test
    fun zeroAndNegativeSizesAreRejected() {
        val layers = requiredLayers()
        layers[0] = LayerSizeBreakdown(MapPackAssetLayer.ELEVATION_DEM, 0L, 10L)
        layers[1] = LayerSizeBreakdown(MapPackAssetLayer.COASTLINE_WATER, -5L, -1L)
        val bad = manifest(layers)
        val issues = Engine.validateManifestIntegrity(bad)
        assertTrue(ManifestIntegrityIssue.NonPositiveSize(MapPackAssetLayer.ELEVATION_DEM) in issues)
        assertTrue(ManifestIntegrityIssue.NonPositiveSize(MapPackAssetLayer.COASTLINE_WATER) in issues)

        val empty = manifest(emptyList())
        assertTrue(ManifestIntegrityIssue.NonPositiveSize(null) in Engine.validateManifestIntegrity(empty))

        val decision = Engine.evaluateDownloadAdmission(bad, emptyList(), device(free = 10L * gib))
        assertTrue("bad sizes must be rejected", decision is CachePolicyDecision.RejectCorruptedIntegrity)
    }

    @Test
    fun integrityCatchesSumsRatioChecksumVersionAndLayers() {
        val good = pack(MapPackRegion.FINLAND)
        val tampered = RegionPackManifest(
            region = MapPackRegion.FINLAND,
            schemaVersion = 2,
            compressedBytes = good.compressedBytes + 1L,
            uncompressedBytes = good.uncompressedBytes,
            compressionRatioPermille = 999L,
            sha256Prefix = "0000000000000000",
            minAppVersion = "1.0",
            layers = good.layers.drop(1) + listOf(
                good.layers[1],
                LayerSizeBreakdown(MapPackAssetLayer.MAP_3D_TILE_CACHE, 1L, 2L),
            ),
            isPinnedByActiveSave = false,
        )
        val issues = Engine.validateManifestIntegrity(tampered)
        assertEquals(ManifestIntegrityIssue.UnsupportedSchemaVersion(2), issues.first())
        for (expected in listOf(
            ManifestIntegrityIssue.InvalidChecksumPrefix,
            ManifestIntegrityIssue.InvalidMinAppVersion,
            ManifestIntegrityIssue.RuntimeLayerInManifest,
            ManifestIntegrityIssue.DuplicateLayer(MapPackAssetLayer.COASTLINE_WATER),
            ManifestIntegrityIssue.MissingRequiredLayer(MapPackAssetLayer.ELEVATION_DEM),
            ManifestIntegrityIssue.CompressionRatioMismatch(stated = 999L, computed = 275L),
        )) {
            assertTrue("$expected", expected in issues)
        }
        assertTrue(issues.any { it is ManifestIntegrityIssue.CompressedSumMismatch })
        assertTrue(issues.any { it is ManifestIntegrityIssue.UncompressedSumMismatch })
        assertFalse(Engine.isValidChecksumPrefix("C4E86B5892669B54"))
        assertFalse(Engine.isValidAppVersion("1..0"))
        assertTrue(Engine.isValidAppVersion("12.0.3"))
    }

    /**
     * Android does not use Swift `Codable`; checks value equality, enum
     * `rawValue` round-trips, and deterministic repeatability across all contract types.
     */
    @Test
    fun codableRoundTrip() {
        for (region in MapPackRegion.entries) assertEquals(region, MapPackRegion.fromRawValue(region.rawValue))
        for (layer in MapPackAssetLayer.entries) assertEquals(layer, MapPackAssetLayer.fromRawValue(layer.rawValue))
        for (tier in StorageTierProfile.entries) assertEquals(tier, StorageTierProfile.fromRawValue(tier.rawValue))
        for (reason in EvictionReason.entries) assertEquals(reason, EvictionReason.fromRawValue(reason.rawValue))
        for (state in PackInstallState.entries) assertEquals(state, PackInstallState.fromRawValue(state.rawValue))
        for (network in NetworkKind.entries) assertEquals(network, NetworkKind.fromRawValue(network.rawValue))
        for (lang in StorageHintLanguage.entries) assertEquals(lang, StorageHintLanguage.fromRawValue(lang.rawValue))
        for (hint in StorageHint.entries) assertEquals(hint, StorageHint.fromRawValue(hint.rawValue))
        assertNull(MapPackRegion.fromRawValue("unknown"))

        assertEquals(Spec.defaultCatalog, Spec.defaultCatalog.map { it.copy() })
        assertEquals(OfflineMapCachePolicy.standard, OfflineMapCachePolicy.standard.copy())
        val decisions = listOf(
            CachePolicyDecision.AllowDownload,
            CachePolicyDecision.RequireEvictionFirst(listOf(EvictionCandidate(MapPackRegion.JP_TOKYO, 5L, EvictionReason.STALE_SCHEMA))),
            CachePolicyDecision.WarnCellularData(9L),
            CachePolicyDecision.BlockInsufficientFreeSpace(3L),
            CachePolicyDecision.BlockRegionLimitReached(2),
            CachePolicyDecision.BlockOffline,
            CachePolicyDecision.DeferUntilCharging,
            CachePolicyDecision.AlreadyInstalled,
            CachePolicyDecision.RejectCorruptedIntegrity(listOf(ManifestIntegrityIssue.MissingRequiredLayer(MapPackAssetLayer.ELEVATION_DEM))),
            CachePolicyDecision.RejectExpansionBomb(listOf(ManifestIntegrityIssue.ExpansionRatioExceeded(null, 9_000L))),
        )
        assertEquals(10, decisions.toSet().size)
        val one = Engine.computeStorageAuditSummary(
            installed = listOf(record(MapPackRegion.JP_SANYO, mibSize = 10L, access = 1L, state = PackInstallState.CORRUPTED)),
            runtimeCacheBytes = 5L,
            device = device(free = gib),
        )
        val two = Engine.computeStorageAuditSummary(
            installed = listOf(record(MapPackRegion.JP_SANYO, mibSize = 10L, access = 1L, state = PackInstallState.CORRUPTED)),
            runtimeCacheBytes = 5L,
            device = device(free = gib),
        )
        assertEquals(one, two)
        assertEquals(one.hashCode(), two.hashCode())
    }

    @Test
    fun resultsDoNotDependOnInputOrder() {
        val installed = listOf(
            record(MapPackRegion.JP_KANSAI, mibSize = 646L, access = 3L),
            record(MapPackRegion.FINLAND, mibSize = 207L, access = 3L),
            record(MapPackRegion.JP_SANYO, mibSize = 100L, access = 9L, state = PackInstallState.CORRUPTED),
            record(MapPackRegion.HONG_KONG, mibSize = 312L, access = 7L, state = PackInstallState.STALE_SCHEMA),
            record(MapPackRegion.FUKUOKA, mibSize = 466L, access = 3L),
        )
        val forward = Engine.planEviction(1_000L * mib, installed, activeRegion = null)
        val backward = Engine.planEviction(1_000L * mib, installed.reversed(), activeRegion = null)
        assertEquals(forward, backward)
        assertEquals(
            listOf(MapPackRegion.JP_SANYO, MapPackRegion.HONG_KONG, MapPackRegion.FINLAND, MapPackRegion.FUKUOKA),
            forward.candidates.map { it.region },
        )
        val snapshot = device(free = 3L * gib)
        assertEquals(
            Engine.computeStorageAuditSummary(installed, 0L, snapshot),
            Engine.computeStorageAuditSummary(installed.reversed(), 0L, snapshot),
        )
    }

    @Test
    fun storageAuditSummaryIsExact() {
        val installed = listOf(
            record(MapPackRegion.TAIWAN, mibSize = 640L, access = 0L),
            record(MapPackRegion.JP_KANSAI, mibSize = 646L, access = 3L),
            record(MapPackRegion.JP_TOKYO, mibSize = 887L, access = 9L, pin = true),
            record(MapPackRegion.JP_SANYO, mibSize = 100L, access = 4L, state = PackInstallState.CORRUPTED),
            record(MapPackRegion.HONG_KONG, mibSize = 312L, access = 5L, state = PackInstallState.STALE_SCHEMA),
            record(MapPackRegion.FUKUOKA, mibSize = 50L, access = 6L, state = PackInstallState.PARTIAL_DOWNLOAD),
        )
        val summary = Engine.computeStorageAuditSummary(
            installed = installed,
            runtimeCacheBytes = 500L * mib,
            device = device(free = 3L * gib),
            activeRegion = MapPackRegion.FUKUOKA,
        )
        assertEquals(StorageTierProfile.STANDARD, summary.tier)
        assertEquals(2_635L * mib, summary.installedPackBytes)
        assertEquals(3_135L * mib, summary.totalManagedBytes)
        assertEquals(
            listOf(
                MapPackRegion.JP_TOKYO,
                MapPackRegion.JP_KANSAI,
                MapPackRegion.TAIWAN,
                MapPackRegion.HONG_KONG,
                MapPackRegion.JP_SANYO,
                MapPackRegion.FUKUOKA,
            ),
            summary.usages.map { it.region },
        )
        assertEquals(listOf(282L, 206L, 204L, 99L, 31L, 15L), summary.usages.map { it.sharePermille })
        assertEquals(159L, summary.runtimeCacheSharePermille)
        assertEquals(listOf(false, false, true, false, false, true), summary.usages.map { it.isProtected })
        assertEquals(
            listOf(null, EvictionReason.LEAST_RECENTLY_USED, null, EvictionReason.STALE_SCHEMA, EvictionReason.CORRUPTED, null),
            summary.usages.map { it.reclaimReason },
        )
        assertEquals(412L * mib, summary.brokenReclaimableBytes)
        assertEquals(646L * mib, summary.evictableVerifiedBytes)
        assertEquals(912L * mib, summary.safelyReclaimableBytes)
        assertEquals(857L, summary.packUsagePermille)
        assertEquals((412L + 116L) * mib, summary.cleanupTargetBytes)
        assertTrue(summary.autoCleanupRecommended)
        assertEquals(listOf(StorageHint.BROKEN_PACKS_FOUND, StorageHint.RUNTIME_CACHE_OVER_BUDGET), summary.hints)
        assertEquals(2L * gib, summary.appContainerBytes)
    }

    @Test
    fun highWaterSuggestsCleanupDownToLowWater() {
        val installed = listOf(
            record(MapPackRegion.FUKUOKA, mibSize = 466L, access = 1L),
            record(MapPackRegion.HONG_KONG, mibSize = 312L, access = 2L),
            record(MapPackRegion.FINLAND, mibSize = 207L, access = 3L),
        )
        val summary = Engine.computeStorageAuditSummary(
            installed = installed,
            runtimeCacheBytes = 0L,
            device = device(free = 3L * gib / 2L),
        )
        assertEquals(StorageTierProfile.CONSTRAINED, summary.tier)
        assertEquals(961L, summary.packUsagePermille)
        assertEquals(985L * mib - 751_619_276L, summary.cleanupTargetBytes)
        assertEquals(listOf(StorageHint.CLEANUP_SUGGESTED), summary.hints)

        val low = Engine.computeStorageAuditSummary(emptyList(), 0L, device(free = 512L * mib))
        assertEquals(listOf(StorageHint.LOW_DEVICE_SPACE), low.hints)
        assertTrue(low.autoCleanupRecommended)

        val fine = Engine.computeStorageAuditSummary(emptyList(), 0L, device(free = 20L * gib))
        assertEquals(listOf(StorageHint.HEALTHY), fine.hints)
        assertFalse(fine.autoCleanupRecommended)
        assertEquals(0L, fine.runtimeCacheSharePermille)
    }

    @Test
    fun hintsHaveKeysAndThreeLanguages() {
        assertEquals(StorageHint.entries.size, StorageHint.entries.map { it.localizationKey }.toSet().size)
        for (hint in StorageHint.entries) {
            assertTrue(hint.localizationKey.startsWith("offlineMap.storage."))
            val texts = StorageHintLanguage.entries.map { hint.text(it) }
            assertEquals("$hint", 3, texts.toSet().size)
            assertFalse(texts.any { it.isEmpty() })
        }
    }

    @Test
    fun referenceLinesMatchTheDecision() {
        val doc = repository("docs/decisions/1525.md")
        val lines = Engine.referenceLines()
        assertEquals(11, lines.size)
        for (line in lines) {
            assertTrue("Missing reference line: $line", doc.contains("$line\n"))
        }
        assertTrue(doc.startsWith("### 1525. "))
    }

    // endregion

    // region Additional edge cases and arithmetic saturation

    @Test
    fun arithmeticHelpersSaturateWithoutOverflowing() {
        assertEquals(Long.MAX_VALUE, Engine.permille(10L, 0L))
        assertEquals(Long.MAX_VALUE, Engine.permille(10L, -5L))
        assertEquals(Long.MAX_VALUE, Engine.permille(Long.MAX_VALUE, 1L))
        assertEquals(Long.MAX_VALUE, Engine.permille(Long.MIN_VALUE, 1L))
        assertEquals(250L, Engine.permille(1L, 4L))

        assertEquals(Long.MAX_VALUE, Engine.scale(Long.MAX_VALUE, 2L))
        assertEquals(750L, Engine.scale(1_000L, 750L))

        assertEquals(Long.MAX_VALUE, Engine.saturatingSum(listOf(Long.MAX_VALUE, 1L)))
        assertEquals(Long.MAX_VALUE, Engine.saturatingSum(listOf(Long.MIN_VALUE, -1L)))
        assertEquals(0L, Engine.saturatingSum(emptyList()))
    }

    @Test
    fun catalogChecksumsMatchSha256PlaceholderFormula() {
        val sha256 = MessageDigest.getInstance("SHA-256")
        for (manifest in Spec.defaultCatalog) {
            val seed = "offline-map-pack:${manifest.region.rawValue}:${manifest.schemaVersion}"
            val digest = sha256.digest(seed.encodeToByteArray())
                .joinToString("") { "%02x".format(it) }
                .take(Spec.CHECKSUM_PREFIX_LENGTH)
            assertEquals("${manifest.region}", digest, manifest.sha256Prefix)
        }
    }

    @Test
    fun additionalIntegrityAndCatalogIssuesAreCaught() {
        // Compressed larger than uncompressed and compressed pack too large.
        val layers = requiredLayers(compressed = 80L, uncompressed = 70L)
        val inverted = manifest(layers)
        val issues = Engine.validateManifestIntegrity(inverted)
        assertTrue(ManifestIntegrityIssue.CompressedLargerThanUncompressed(null) in issues)
        assertTrue(ManifestIntegrityIssue.CompressedLargerThanUncompressed(MapPackAssetLayer.ELEVATION_DEM) in issues)
        assertTrue(ManifestIntegrityIssue.CompressedPackTooLarge(320L * mib) in issues)

        // Duplicate layer reported once even when appearing 3 times; runtime layer reported once even when appearing twice.
        val tripled = manifest(
            requiredLayers() + listOf(
                LayerSizeBreakdown(MapPackAssetLayer.ELEVATION_DEM, 1L * mib, 2L * mib),
                LayerSizeBreakdown(MapPackAssetLayer.ELEVATION_DEM, 1L * mib, 2L * mib),
                LayerSizeBreakdown(MapPackAssetLayer.MAP_3D_TILE_CACHE, 1L * mib, 2L * mib),
                LayerSizeBreakdown(MapPackAssetLayer.MAP_3D_TILE_CACHE, 1L * mib, 2L * mib),
            ),
        )
        val tripledIssues = Engine.validateManifestIntegrity(tripled)
        assertEquals(1, tripledIssues.count { it == ManifestIntegrityIssue.DuplicateLayer(MapPackAssetLayer.ELEVATION_DEM) })
        assertEquals(1, tripledIssues.count { it == ManifestIntegrityIssue.RuntimeLayerInManifest })

        // Pinned catalog entry and tight custom policy bounds.
        val pinned = Spec.defaultCatalog.map {
            if (it.region == MapPackRegion.FINLAND) it.copy(isPinnedByActiveSave = true) else it
        }
        val tightPolicy = OfflineMapCachePolicy.standard.copy(
            constrained = Spec.constrainedQuota.copy(packBudgetBytes = 500L * mib),
            generous = Spec.generousQuota.copy(packBudgetBytes = 1_000L * mib),
        )
        val catalogIssues = Engine.validateCatalog(pinned, tightPolicy)
        assertTrue(CatalogIssue.CatalogPinnedBySave(MapPackRegion.FINLAND) in catalogIssues)
        assertTrue(CatalogIssue.PackExceedsConstrainedBudget(MapPackRegion.JP_TOKYO) in catalogIssues)
        assertTrue(catalogIssues.any { it is CatalogIssue.GenerousBudgetTooSmall })

        // App version & checksum edge cases (non-ASCII digits, 5 digits, 4 parts).
        assertFalse(Engine.isValidAppVersion("1.0.0.0"))
        assertFalse(Engine.isValidAppVersion("10000.0.0"))
        assertFalse(Engine.isValidAppVersion("١.0.0"))
        assertFalse(Engine.isValidChecksumPrefix("0123456789abcde"))
        assertFalse(Engine.isValidChecksumPrefix("0123456789abcdeg"))
    }

    @Test
    fun cellularAndLowPowerThresholdBoundariesAndPartialReplacement() {
        val threshold = OfflineMapCachePolicy.standard
        val smallPack = manifest(requiredLayers(compressed = 5L, uncompressed = 15L)) // 20 MiB exact == cellular threshold
        assertEquals(Spec.CELLULAR_WARNING_THRESHOLD_BYTES, smallPack.compressedBytes)
        assertEquals(
            CachePolicyDecision.AllowDownload,
            Engine.evaluateDownloadAdmission(smallPack, emptyList(), device(free = 10L * gib, network = NetworkKind.CELLULAR), threshold),
        )

        val exactLowPower = manifest(requiredLayers(compressed = 25L, uncompressed = 75L)) // 100 MiB exact == low power threshold
        assertEquals(Spec.LOW_POWER_DEFER_THRESHOLD_BYTES, exactLowPower.compressedBytes)
        assertEquals(
            CachePolicyDecision.AllowDownload,
            Engine.evaluateDownloadAdmission(exactLowPower, emptyList(), device(free = 10L * gib, lowPower = true), threshold),
        )

        val finland = pack(MapPackRegion.FINLAND)
        val partial = listOf(record(MapPackRegion.FINLAND, mibSize = 60L, access = 1L, state = PackInstallState.PARTIAL_DOWNLOAD))
        assertEquals(
            CachePolicyDecision.AllowDownload,
            Engine.evaluateDownloadAdmission(finland, partial, device(free = Engine.requiredFreeBytes(finland) - 50L * mib)),
        )
    }

    // endregion

    // region Held to iOS's source, decision 1525 and Python audit (zero drift guard)

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private val specSwift = repository("Sources/GamePresentation/OfflineMapCacheBudgetSpec.swift")
    private val engineSwift = repository("Sources/GamePresentation/OfflineMapCacheBudgetEngine.swift")
    private val iosTests = repository("Tests/GamePresentationTests/OfflineMapCacheBudgetTests.swift")
    private val regionsSwift = repository("Sources/GameCore/World/MultiRegionContracts.swift")
    private val pythonAudit = repository("tools/map-packs/offline_map_cache_budget_audit.py")

    private fun upper(name: String): String =
        name.replace(Regex("([a-z])(3D)([A-Z])"), "$1_$2_$3")
            .replace(Regex("([a-z])([A-Z])"), "$1_$2")
            .uppercase()

    private fun rawValue(value: Any): String = value.javaClass.getMethod("getRawValue").invoke(value) as String

    private fun typeHere(name: String): Class<*> = Class.forName("${javaClass.packageName}.$name")

    @Test
    fun everyIosCaseIsHereByItsName() {
        val ios = all("""func test(\w+)\(""", iosTests).map { (name) -> name.replaceFirstChar { it.lowercase() } }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }
        assertEquals(29, ios.size)
        assertEquals(emptyList<String>(), ios - here.toSet())
    }

    @Test
    fun everyConstantMatchesSwiftAndPythonAudit() {
        val ios = all("""(?m)^    public static let (\w+): (?:Int64|Int) = ([\d_]+)$""", specSwift)
            .associate { (name, value) -> upper(name) to value.replace("_", "").toLong() }
        val here = Spec.javaClass.declaredFields
            .filter {
                Modifier.isStatic(it.modifiers) &&
                    !it.isSynthetic &&
                    '$' !in it.name &&
                    (it.type == Long::class.java || it.type == Int::class.java)
            }
            .associate { it.name to (if (it.type == Long::class.java) it.getLong(null) else it.getInt(null).toLong()) }
        assertEquals(28, ios.size)
        assertEquals(ios, here)

        val pinnedBlock = pythonAudit.substringAfter("PINNED = {").substringBefore("\n}")
        val pythonPinned = all(""""(\w+)": ([\d_]+),""", pinnedBlock)
            .associate { (name, value) -> upper(name) to value.replace("_", "").toLong() }
        assertEquals(ios, pythonPinned)

        val minApp = Regex("""public static let catalogMinAppVersion = "([^"]+)"""").find(specSwift)!!.groupValues[1]
        assertEquals(minApp, Spec.CATALOG_MIN_APP_VERSION)
    }

    @Test
    fun everyEnumMatchesSwiftAndGameRegionKeysMatchGameCore() {
        val iosEnums = all("""(?ms)^public enum (\w+): String,[^{]*\{(.*?)^}""", specSwift + "\n" + engineSwift)
        assertEquals(8, iosEnums.size)
        for ((name, body) in iosEnums) {
            val cases = all("""(?m)^    case (\w+)(?: = "([^"]+)")?$""", body)
                .map { (caseName, explicit) -> caseName to explicit.ifEmpty { caseName } }
            val here = typeHere(name).enumConstants!!
            assertEquals(name, cases.map { it.second }, here.map { rawValue(it) })
            assertEquals(name, cases.map { upper(it.first) }, here.map { (it as Enum<*>).name })

            val rankBlock = body.substringAfter("var rank: Int", "")
            val swiftRanks = all("""case \.(\w+): (\d+)""", rankBlock).map { (c, r) -> c to r.toInt() }
            if (swiftRanks.isNotEmpty()) {
                val hereRanks = here.map { rawValue(it) to (it.javaClass.getMethod("getRank").invoke(it) as Int) }
                assertEquals(name, swiftRanks, hereRanks)
            }
        }

        // Verify gameRegionKey values exist in GameCore's RegionID.
        val regionIdBlock = regionsSwift.substringAfter("public enum RegionID").substringBefore("public var isJapanRegion")
        val gameCoreRegionIds = all("""(?m)^    case (\w+)(?: = "([^"]+)")?$""", regionIdBlock)
            .map { (caseName, explicit) -> explicit.ifEmpty { caseName } }
            .toSet()
        for (region in MapPackRegion.entries) {
            assertTrue("${region.rawValue} -> ${region.gameRegionKey}", region.gameRegionKey in gameCoreRegionIds)
        }
    }

    @Test
    fun everyCatalogPackAndLayerMatchesSwiftSpecVerbatim() {
        val packPattern = Regex(
            """pack\(\.(\w+), sha: "([^"]*)", compressed: ([\d_]+), uncompressed: ([\d_]+), ratio: (\d+), layers: \[(.*?)\]\),""",
            RegexOption.DOT_MATCHES_ALL,
        )
        val layerPattern = Regex("""\(\.(\w+), ([\d_]+), ([\d_]+)\)""")
        val swiftPacks = packPattern.findAll(specSwift).map { match ->
            val regionName = upper(match.groupValues[1])
            val sha = match.groupValues[2]
            val compressed = match.groupValues[3].replace("_", "").toLong()
            val uncompressed = match.groupValues[4].replace("_", "").toLong()
            val ratio = match.groupValues[5].toLong()
            val layers = layerPattern.findAll(match.groupValues[6]).map { lm ->
                LayerSizeBreakdown(
                    layer = MapPackAssetLayer.valueOf(upper(lm.groupValues[1])),
                    compressedBytes = lm.groupValues[2].replace("_", "").toLong(),
                    uncompressedBytes = lm.groupValues[3].replace("_", "").toLong(),
                )
            }.toList()
            RegionPackManifest(
                region = MapPackRegion.valueOf(regionName),
                schemaVersion = Spec.CURRENT_PACK_SCHEMA_VERSION,
                compressedBytes = compressed,
                uncompressedBytes = uncompressed,
                compressionRatioPermille = ratio,
                sha256Prefix = sha,
                minAppVersion = Spec.CATALOG_MIN_APP_VERSION,
                layers = layers,
                isPinnedByActiveSave = false,
            )
        }.toList()

        assertEquals(8, swiftPacks.size)
        assertEquals(swiftPacks, Spec.defaultCatalog)
    }

    @Test
    fun everyStructAndPublicEngineFunctionMatchesSwift() {
        val iosStructs = all("""(?ms)^public struct (\w+):[^{]*\{(.*?)^}""", specSwift + "\n" + engineSwift)
        assertEquals(10, iosStructs.size)
        for ((name, body) in iosStructs) {
            val swiftFields = all("""(?m)^    public let (\w+):""", body).map { (field) -> field }
            val kotlinFields = typeHere(name).declaredFields
                .filter { !Modifier.isStatic(it.modifiers) }
                .map { it.name }
            assertEquals(name, swiftFields, kotlinFields)
        }

        val engineBody = engineSwift.substringAfter("public enum OfflineMapCacheBudgetEngine {")
        val swiftFunctions = all("""(?m)^    public static func (\w+)\(""", engineBody).map { (fn) -> fn }.sorted()
        val kotlinFunctions = Engine.javaClass.declaredMethods
            .filter { Modifier.isPublic(it.modifiers) && '$' !in it.name && !it.name.startsWith("get") && it.name != "hashCode" && it.name != "equals" && it.name != "toString" }
            .map { it.name }
            .distinct()
            .sorted()
        assertEquals(swiftFunctions, kotlinFunctions)
    }

    @Test
    fun everyStorageHintTextMatchesSwiftVerbatim() {
        val switchBlock = engineSwift.substringAfter("public func text(_ language: StorageHintLanguage)").substringBefore("\n    }\n}")
        val swiftHints = all("""case \(\.(\w+), \.(\w+)\): "([^"]+)"""", switchBlock)
        assertEquals(15, swiftHints.size)
        for ((hintName, langName, text) in swiftHints) {
            val hint = StorageHint.valueOf(upper(hintName))
            val lang = StorageHintLanguage.valueOf(upper(langName))
            assertEquals("$hint/$lang", text, hint.text(lang))
        }
    }

    @Test
    fun iosSourceFilesAreTheOnesPorted() {
        fun stripped(swift: String) = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertEquals("OfflineMapCacheBudgetSpec.swift", "acad5afa275c75dc", fnv(stripped(specSwift)))
        assertEquals("OfflineMapCacheBudgetEngine.swift", "5d3a2868e8bcfb4a", fnv(stripped(engineSwift)))
    }

    @Test
    fun bothKotlinFilesAreWholeIntegerAndPlatformFree() {
        for (suffix in listOf("Spec", "Engine")) {
            val code = StringsAndWiringTestSources.source("OfflineMapCacheBudget$suffix.kt")
                .replace(Regex("""(?s)/\*.*?\*/"""), "")
                .replace(Regex("//.*"), "")
            assertNotNull(code)
            assertFalse(
                "OfflineMapCacheBudget$suffix.kt must stay pure whole-number Kotlin",
                Regex("""\b(android|androidx)\.|java\.io\.|java\.time\.|\b(Float|Double|Random|Date)\b""").containsMatchIn(code),
            )
        }
    }

    private fun fnv(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        }
        return digest.toString(16)
    }

    // endregion
}
