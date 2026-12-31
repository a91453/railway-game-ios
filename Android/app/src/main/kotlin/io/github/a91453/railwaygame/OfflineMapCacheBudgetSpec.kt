package io.github.a91453.railwaygame

/*
 * Decision 2093: the Android 1:1 port of iOS's decision 1525
 * (`Sources/GamePresentation/OfflineMapCacheBudgetSpec.swift`): the declarative
 * contract for the real-world map packs a player keeps on a phone or tablet —
 * which regions ship inside the app and which are optional downloads, the
 * layers a pack is made of, how much a pack may weigh compressed and unpacked,
 * the three device storage tiers and their quotas, and the answers a download,
 * an integrity check or a clean-up may give.
 *
 * Pure values, whole bytes only (`Long`), no clock, no file system and no
 * floating point: [OfflineMapCacheBudgetEngine] decides from these numbers and
 * the snapshots it is handed. Change iOS first:
 * `OfflineMapCacheBudgetEngineTest` reads the Swift sources, decision 1525 and
 * the Python audit script and holds these files to them.
 */

// MARK: - Regions

/**
 * A region whose map can be kept on the device as a pack (iOS `MapPackRegion`).
 *
 * [rawValue] is the pack's file key. [gameRegionKey] names GameCore's `RegionID`
 * raw value the pack serves: `finland` is the map played round Rovaniemi.
 */
enum class MapPackRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    FUKUOKA("fukuoka"),
    JP_KANSAI("jp-kansai"),
    JP_SANYO("jp-sanyo"),
    JP_NAGOYA("jp-nagoya"),
    JP_TOKYO("jp-tokyo"),
    HONG_KONG("hongKong"),
    FINLAND("finland"),
    ;

    /** GameCore's `RegionID` raw value of the map this pack serves. */
    val gameRegionKey: String
        get() = when (this) {
            TAIWAN -> "taiwan"
            FUKUOKA -> "fukuoka"
            JP_KANSAI -> "jp-kansai"
            JP_SANYO -> "jp-sanyo"
            JP_NAGOYA -> "jp-nagoya"
            JP_TOKYO -> "jp-tokyo"
            HONG_KONG -> "hongKong"
            FINLAND -> "rovaniemi"
        }

    /**
     * Whether the pack ships inside the app (first launch works with no
     * network); every other region is an optional download.
     */
    val isBundledAtLaunch: Boolean
        get() = when (this) {
            TAIWAN -> true
            FUKUOKA, JP_KANSAI, JP_SANYO, JP_NAGOYA, JP_TOKYO, HONG_KONG, FINLAND -> false
        }

    companion object {
        fun fromRawValue(rawValue: String): MapPackRegion? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

// MARK: - Layers

/** One layer of a region's map data (iOS `MapPackAssetLayer`). */
enum class MapPackAssetLayer(val rawValue: String) {
    /** Elevation grid of the ground. */
    ELEVATION_DEM("elevationDEM"),

    /** Sea, rivers, lakes and the coastline. */
    COASTLINE_WATER("coastlineWater"),

    /** Land cover and field grid (farmland, forest, town). */
    LANDCOVER_GRID("landcoverGrid"),

    /** Compressed building footprint tiles. */
    BUILDING_FOOTPRINTS("buildingFootprints"),

    /** Real track and station geometry. */
    RAIL_CORRIDOR_GEOMETRY("railCorridorGeometry"),

    /** Timetables and station names. */
    TIMETABLE_METADATA("timetableMetadata"),

    /**
     * The 3D ground texture cache the map builds while it runs. Never part of a
     * downloaded pack: it is rebuilt on demand and counted on its own.
     */
    MAP_3D_TILE_CACHE("map3DTileCache"),
    ;

    /** Whether the layer exists only at run time (never in a manifest). */
    val isRuntimeOnly: Boolean
        get() = this == MAP_3D_TILE_CACHE

    /**
     * Whether every pack must carry the layer: without the ground, water, track
     * and timetable a region cannot be played. Land cover and buildings may be
     * left out of a small region's pack.
     */
    val isRequiredInPack: Boolean
        get() = when (this) {
            ELEVATION_DEM, COASTLINE_WATER, RAIL_CORRIDOR_GEOMETRY, TIMETABLE_METADATA -> true
            LANDCOVER_GRID, BUILDING_FOOTPRINTS, MAP_3D_TILE_CACHE -> false
        }

    companion object {
        fun fromRawValue(rawValue: String): MapPackAssetLayer? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** The size of one layer inside a pack (iOS `LayerSizeBreakdown`). */
data class LayerSizeBreakdown(
    val layer: MapPackAssetLayer,
    val compressedBytes: Long,
    val uncompressedBytes: Long,
)

// MARK: - Manifest

/**
 * The manifest of one region's downloadable (or bundled) pack (iOS
 * `RegionPackManifest`).
 *
 * A decoded manifest is trusted only after
 * [OfflineMapCacheBudgetEngine.validateManifestIntegrity] returns no issue.
 */
data class RegionPackManifest(
    val region: MapPackRegion,
    val schemaVersion: Int,
    /** The pack as downloaded. */
    val compressedBytes: Long,
    /** The pack once unpacked on the device. */
    val uncompressedBytes: Long,
    /** `compressedBytes * 1000 / uncompressedBytes`, rounded down. */
    val compressionRatioPermille: Long,
    /** The first [OfflineMapCacheBudgetSpec.CHECKSUM_PREFIX_LENGTH] lowercase hex digits of SHA-256. */
    val sha256Prefix: String,
    /** The oldest app version that can read the pack, `major.minor.patch`. */
    val minAppVersion: String,
    val layers: List<LayerSizeBreakdown>,
    /** Set when a save in progress is on this region: copied to the install record. */
    val isPinnedByActiveSave: Boolean,
)

// MARK: - Storage tiers

/** How much room the device has left, which sets the quota used (iOS `StorageTierProfile`). */
enum class StorageTierProfile(val rawValue: String) {
    /** Under 2 GiB free (a full 64 GB phone). */
    CONSTRAINED("constrained"),

    /** 2 GiB to 8 GiB free, both ends included. */
    STANDARD("standard"),

    /** Over 8 GiB free (a tablet or a 256 GB phone). */
    GENEROUS("generous"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): StorageTierProfile? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** The quota of one storage tier (iOS `StorageTierQuota`). */
data class StorageTierQuota(
    val tier: StorageTierProfile,
    /** Most bytes all installed packs may take, unpacked, together. */
    val packBudgetBytes: Long,
    /** Most regions installed at once. */
    val maxResidentRegions: Int,
    /** Most bytes the 3D ground texture cache may take at run time. */
    val runtimeCacheBudgetBytes: Long,
    /** Clean-up is suggested once installed packs reach this share of [packBudgetBytes] (per mille). */
    val highWaterPermille: Long,
    /** Clean-up frees packs down to this share (per mille). */
    val lowWaterPermille: Long,
)

// MARK: - Decisions and issues

/** What a manifest check found wrong (iOS `ManifestIntegrityIssue`). */
sealed interface ManifestIntegrityIssue {
    /** A size of zero or less; `null` layer means the pack's totals. */
    data class NonPositiveSize(val layer: MapPackAssetLayer?) : ManifestIntegrityIssue

    /** More bytes compressed than unpacked. */
    data class CompressedLargerThanUncompressed(val layer: MapPackAssetLayer?) : ManifestIntegrityIssue

    /** Unpacks to more than the expansion limit allows (a zip bomb). */
    data class ExpansionRatioExceeded(val layer: MapPackAssetLayer?, val permille: Long) : ManifestIntegrityIssue

    data class CompressedPackTooLarge(val bytes: Long) : ManifestIntegrityIssue

    /** Unpacked size over the per-pack limit (treated as a zip bomb). */
    data class UncompressedPackTooLarge(val bytes: Long) : ManifestIntegrityIssue

    data class CompressedSumMismatch(val stated: Long, val layerSum: Long) : ManifestIntegrityIssue

    data class UncompressedSumMismatch(val stated: Long, val layerSum: Long) : ManifestIntegrityIssue

    data class CompressionRatioMismatch(val stated: Long, val computed: Long) : ManifestIntegrityIssue

    data class MissingRequiredLayer(val layer: MapPackAssetLayer) : ManifestIntegrityIssue

    data class DuplicateLayer(val layer: MapPackAssetLayer) : ManifestIntegrityIssue

    data object RuntimeLayerInManifest : ManifestIntegrityIssue

    data object InvalidChecksumPrefix : ManifestIntegrityIssue

    data object InvalidMinAppVersion : ManifestIntegrityIssue

    data class UnsupportedSchemaVersion(val version: Int) : ManifestIntegrityIssue

    /** Whether the issue means the pack would unpack far beyond its size. */
    val isExpansionBomb: Boolean
        get() = this is ExpansionRatioExceeded || this is UncompressedPackTooLarge
}

/** One installed region proposed for removal, and why it goes first (iOS `EvictionCandidate`). */
data class EvictionCandidate(
    val region: MapPackRegion,
    val bytes: Long,
    val reason: EvictionReason,
)

/** Why an installed region may be removed, in the order removal tries them (iOS `EvictionReason`). */
enum class EvictionReason(val rawValue: String, val rank: Int) {
    CORRUPTED("corrupted", 0),
    PARTIAL_DOWNLOAD("partialDownload", 1),
    STALE_SCHEMA("staleSchema", 2),
    LEAST_RECENTLY_USED("leastRecentlyUsed", 3),
    ;

    companion object {
        fun fromRawValue(rawValue: String): EvictionReason? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** What to do about a pack download (iOS `CachePolicyDecision`). */
sealed interface CachePolicyDecision {
    /** Download now. */
    data object AllowDownload : CachePolicyDecision

    /** Remove these installed regions first (player confirms); then the download fits. */
    data class RequireEvictionFirst(val candidates: List<EvictionCandidate>) : CachePolicyDecision

    /** Ask before using mobile data for this many bytes. */
    data class WarnCellularData(val bytes: Long) : CachePolicyDecision

    /** Even after every removable region goes, this many bytes are missing. */
    data class BlockInsufficientFreeSpace(val shortfallBytes: Long) : CachePolicyDecision

    /** The region limit of the tier is reached and nothing can be removed. */
    data class BlockRegionLimitReached(val limit: Int) : CachePolicyDecision

    /** No network. */
    data object BlockOffline : CachePolicyDecision

    /** Low Power Mode is on and the pack is large: wait for charging. */
    data object DeferUntilCharging : CachePolicyDecision

    /** The region is already installed, verified and current. */
    data object AlreadyInstalled : CachePolicyDecision

    /** The manifest does not add up (sizes, layers, checksum, version). */
    data class RejectCorruptedIntegrity(val issues: List<ManifestIntegrityIssue>) : CachePolicyDecision

    /** The manifest would unpack far beyond its download size. */
    data class RejectExpansionBomb(val issues: List<ManifestIntegrityIssue>) : CachePolicyDecision
}

// MARK: - Policy

/** Every limit the engine applies; [standard] is the decision's values (iOS `OfflineMapCachePolicy`). */
data class OfflineMapCachePolicy(
    val currentPackSchemaVersion: Int,
    val maxCompressedPackBytes: Long,
    val maxUncompressedPackBytes: Long,
    val maxExpansionRatioPermille: Long,
    val bundledBinaryBudgetBytes: Long,
    val osReserveFloorBytes: Long,
    val constrainedTierUpperBoundBytes: Long,
    val generousTierLowerBoundBytes: Long,
    val cellularWarningThresholdBytes: Long,
    val lowPowerDeferThresholdBytes: Long,
    val constrained: StorageTierQuota,
    val standardQuota: StorageTierQuota,
    val generous: StorageTierQuota,
) {
    /** The quota of a tier. */
    fun quota(tier: StorageTierProfile): StorageTierQuota = when (tier) {
        StorageTierProfile.CONSTRAINED -> constrained
        StorageTierProfile.STANDARD -> standardQuota
        StorageTierProfile.GENEROUS -> generous
    }

    companion object {
        /** The decision's values. */
        val standard: OfflineMapCachePolicy = OfflineMapCachePolicy(
            currentPackSchemaVersion = OfflineMapCacheBudgetSpec.CURRENT_PACK_SCHEMA_VERSION,
            maxCompressedPackBytes = OfflineMapCacheBudgetSpec.MAX_COMPRESSED_PACK_BYTES,
            maxUncompressedPackBytes = OfflineMapCacheBudgetSpec.MAX_UNCOMPRESSED_PACK_BYTES,
            maxExpansionRatioPermille = OfflineMapCacheBudgetSpec.MAX_EXPANSION_RATIO_PERMILLE,
            bundledBinaryBudgetBytes = OfflineMapCacheBudgetSpec.BUNDLED_BINARY_BUDGET_BYTES,
            osReserveFloorBytes = OfflineMapCacheBudgetSpec.OS_RESERVE_FLOOR_BYTES,
            constrainedTierUpperBoundBytes = OfflineMapCacheBudgetSpec.CONSTRAINED_TIER_UPPER_BOUND_BYTES,
            generousTierLowerBoundBytes = OfflineMapCacheBudgetSpec.GENEROUS_TIER_LOWER_BOUND_BYTES,
            cellularWarningThresholdBytes = OfflineMapCacheBudgetSpec.CELLULAR_WARNING_THRESHOLD_BYTES,
            lowPowerDeferThresholdBytes = OfflineMapCacheBudgetSpec.LOW_POWER_DEFER_THRESHOLD_BYTES,
            constrained = OfflineMapCacheBudgetSpec.constrainedQuota,
            standardQuota = OfflineMapCacheBudgetSpec.standardQuota,
            generous = OfflineMapCacheBudgetSpec.generousQuota,
        )
    }
}

// MARK: - The decision's numbers

/** Decision 1525's constants, tiers and pack catalogue (iOS `OfflineMapCacheBudgetSpec`). */
object OfflineMapCacheBudgetSpec {
    const val MEBIBYTE: Long = 1_048_576L
    const val GIBIBYTE: Long = 1_073_741_824L

    /** The pack format the app reads today. */
    const val CURRENT_PACK_SCHEMA_VERSION: Int = 3

    /** Hexadecimal digits of a pack's SHA-256 kept in its manifest. */
    const val CHECKSUM_PREFIX_LENGTH: Int = 16

    /** One pack as downloaded: at most 256 MiB. */
    const val MAX_COMPRESSED_PACK_BYTES: Long = 268_435_456L

    /** One pack unpacked: at most 1 GiB. */
    const val MAX_UNCOMPRESSED_PACK_BYTES: Long = 1_073_741_824L

    /** A pack or a layer unpacks to at most 6x its compressed size. */
    const val MAX_EXPANSION_RATIO_PERMILLE: Long = 6_000L

    /** The packs shipped inside the app take at most 200 MiB compressed. */
    const val BUNDLED_BINARY_BUDGET_BYTES: Long = 209_715_200L

    /** Room always left to the system: a download never eats into it. */
    const val OS_RESERVE_FLOOR_BYTES: Long = 1_073_741_824L

    /** Under this much free space the device is `constrained` (2 GiB). */
    const val CONSTRAINED_TIER_UPPER_BOUND_BYTES: Long = 2_147_483_648L

    /** Over this much free space the device is `generous` (8 GiB). */
    const val GENEROUS_TIER_LOWER_BOUND_BYTES: Long = 8_589_934_592L

    /** Downloads over this size on mobile data ask first (20 MiB). */
    const val CELLULAR_WARNING_THRESHOLD_BYTES: Long = 20_971_520L

    /** In Low Power Mode, downloads over this size wait (100 MiB). */
    const val LOW_POWER_DEFER_THRESHOLD_BYTES: Long = 104_857_600L

    // Tier quotas.
    const val CONSTRAINED_PACK_BUDGET_BYTES: Long = 1_073_741_824L
    const val CONSTRAINED_MAX_RESIDENT_REGIONS: Int = 2
    const val CONSTRAINED_RUNTIME_CACHE_BUDGET_BYTES: Long = 134_217_728L
    const val CONSTRAINED_HIGH_WATER_PERMILLE: Long = 900L
    const val CONSTRAINED_LOW_WATER_PERMILLE: Long = 700L

    const val STANDARD_PACK_BUDGET_BYTES: Long = 3_221_225_472L
    const val STANDARD_MAX_RESIDENT_REGIONS: Int = 4
    const val STANDARD_RUNTIME_CACHE_BUDGET_BYTES: Long = 402_653_184L
    const val STANDARD_HIGH_WATER_PERMILLE: Long = 900L
    const val STANDARD_LOW_WATER_PERMILLE: Long = 750L

    const val GENEROUS_PACK_BUDGET_BYTES: Long = 6_442_450_944L
    const val GENEROUS_MAX_RESIDENT_REGIONS: Int = 8
    const val GENEROUS_RUNTIME_CACHE_BUDGET_BYTES: Long = 1_073_741_824L
    const val GENEROUS_HIGH_WATER_PERMILLE: Long = 950L
    const val GENEROUS_LOW_WATER_PERMILLE: Long = 800L

    val constrainedQuota: StorageTierQuota = StorageTierQuota(
        tier = StorageTierProfile.CONSTRAINED,
        packBudgetBytes = CONSTRAINED_PACK_BUDGET_BYTES,
        maxResidentRegions = CONSTRAINED_MAX_RESIDENT_REGIONS,
        runtimeCacheBudgetBytes = CONSTRAINED_RUNTIME_CACHE_BUDGET_BYTES,
        highWaterPermille = CONSTRAINED_HIGH_WATER_PERMILLE,
        lowWaterPermille = CONSTRAINED_LOW_WATER_PERMILLE,
    )

    val standardQuota: StorageTierQuota = StorageTierQuota(
        tier = StorageTierProfile.STANDARD,
        packBudgetBytes = STANDARD_PACK_BUDGET_BYTES,
        maxResidentRegions = STANDARD_MAX_RESIDENT_REGIONS,
        runtimeCacheBudgetBytes = STANDARD_RUNTIME_CACHE_BUDGET_BYTES,
        highWaterPermille = STANDARD_HIGH_WATER_PERMILLE,
        lowWaterPermille = STANDARD_LOW_WATER_PERMILLE,
    )

    val generousQuota: StorageTierQuota = StorageTierQuota(
        tier = StorageTierProfile.GENEROUS,
        packBudgetBytes = GENEROUS_PACK_BUDGET_BYTES,
        maxResidentRegions = GENEROUS_MAX_RESIDENT_REGIONS,
        runtimeCacheBudgetBytes = GENEROUS_RUNTIME_CACHE_BUDGET_BYTES,
        highWaterPermille = GENEROUS_HIGH_WATER_PERMILLE,
        lowWaterPermille = GENEROUS_LOW_WATER_PERMILLE,
    )

    /** The minimum app version of every catalogue pack. */
    const val CATALOG_MIN_APP_VERSION: String = "1.0.0"

    /**
     * The eight packs, in this order. Sizes are estimates until real packs are
     * built. Each `sha256Prefix` is a placeholder: the first 16 digits of
     * SHA-256 of `offline-map-pack:<raw value>:<schema version>`.
     */
    val defaultCatalog: List<RegionPackManifest> = listOf(
        pack(
            region = MapPackRegion.TAIWAN,
            sha = "c4e86b5892669b54",
            compressed = 173_015_040L,
            uncompressed = 671_088_640L,
            ratio = 257L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 41_943_040L, 125_829_120L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 8_388_608L, 31_457_280L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 20_971_520L, 94_371_840L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 62_914_560L, 272_629_760L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 26_214_400L, 83_886_080L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 12_582_912L, 62_914_560L),
            ),
        ),
        pack(
            region = MapPackRegion.FUKUOKA,
            sha = "6e9549fa6f962484",
            compressed = 127_926_272L,
            uncompressed = 488_636_416L,
            ratio = 261L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 31_457_280L, 94_371_840L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 6_291_456L, 23_068_672L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 15_728_640L, 69_206_016L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 47_185_920L, 199_229_440L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 18_874_368L, 60_817_408L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 8_388_608L, 41_943_040L),
            ),
        ),
        pack(
            region = MapPackRegion.JP_KANSAI,
            sha = "f3f204de4e0b32f5",
            compressed = 173_015_040L,
            uncompressed = 677_380_096L,
            ratio = 255L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 35_651_584L, 106_954_752L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 7_340_032L, 27_262_976L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 16_777_216L, 75_497_472L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 73_400_320L, 314_572_800L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 27_262_976L, 88_080_384L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 12_582_912L, 65_011_712L),
            ),
        ),
        pack(
            region = MapPackRegion.JP_SANYO,
            sha = "1df193e419fc27b6",
            compressed = 102_760_448L,
            uncompressed = 392_167_424L,
            ratio = 262L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 29_360_128L, 88_080_384L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 6_291_456L, 25_165_824L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 14_680_064L, 66_060_288L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 31_457_280L, 134_217_728L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 14_680_064L, 47_185_920L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 6_291_456L, 31_457_280L),
            ),
        ),
        pack(
            region = MapPackRegion.JP_NAGOYA,
            sha = "f0b6638f34bb0920",
            compressed = 122_683_392L,
            uncompressed = 478_150_656L,
            ratio = 256L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 27_262_976L, 81_788_928L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 5_242_880L, 19_922_944L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 13_631_488L, 60_817_408L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 50_331_648L, 214_958_080L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 17_825_792L, 57_671_680L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 8_388_608L, 42_991_616L),
            ),
        ),
        pack(
            region = MapPackRegion.JP_TOKYO,
            sha = "47167c9607ac0953",
            compressed = 233_832_448L,
            uncompressed = 930_086_912L,
            ratio = 251L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 37_748_736L, 113_246_208L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 7_340_032L, 28_311_552L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 18_874_368L, 83_886_080L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 115_343_360L, 492_830_720L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 35_651_584L, 115_343_360L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 18_874_368L, 96_468_992L),
            ),
        ),
        pack(
            region = MapPackRegion.HONG_KONG,
            sha = "e3c7f35a25d6e02d",
            compressed = 81_788_928L,
            uncompressed = 327_155_712L,
            ratio = 250L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 12_582_912L, 37_748_736L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 6_291_456L, 25_165_824L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 5_242_880L, 23_068_672L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 41_943_040L, 180_355_072L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 10_485_760L, 33_554_432L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 5_242_880L, 27_262_976L),
            ),
        ),
        pack(
            region = MapPackRegion.FINLAND,
            sha = "ec5795044339a512",
            compressed = 59_768_832L,
            uncompressed = 217_055_232L,
            ratio = 275L,
            layers = listOf(
                Triple(MapPackAssetLayer.ELEVATION_DEM, 23_068_672L, 69_206_016L),
                Triple(MapPackAssetLayer.COASTLINE_WATER, 9_437_184L, 35_651_584L),
                Triple(MapPackAssetLayer.LANDCOVER_GRID, 12_582_912L, 56_623_104L),
                Triple(MapPackAssetLayer.BUILDING_FOOTPRINTS, 6_291_456L, 25_165_824L),
                Triple(MapPackAssetLayer.RAIL_CORRIDOR_GEOMETRY, 6_291_456L, 19_922_944L),
                Triple(MapPackAssetLayer.TIMETABLE_METADATA, 2_097_152L, 10_485_760L),
            ),
        ),
    )

    /** The catalogue's manifest of a region. */
    fun manifest(region: MapPackRegion): RegionPackManifest? =
        defaultCatalog.firstOrNull { it.region == region }

    private fun pack(
        region: MapPackRegion,
        sha: String,
        compressed: Long,
        uncompressed: Long,
        ratio: Long,
        layers: List<Triple<MapPackAssetLayer, Long, Long>>,
    ): RegionPackManifest = RegionPackManifest(
        region = region,
        schemaVersion = CURRENT_PACK_SCHEMA_VERSION,
        compressedBytes = compressed,
        uncompressedBytes = uncompressed,
        compressionRatioPermille = ratio,
        sha256Prefix = sha,
        minAppVersion = CATALOG_MIN_APP_VERSION,
        layers = layers.map { LayerSizeBreakdown(it.first, it.second, it.third) },
        isPinnedByActiveSave = false,
    )
}
