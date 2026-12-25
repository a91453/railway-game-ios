package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTerrainGovernorLabel.EXACT_MATH
import io.github.a91453.railwaygame.Map3DTerrainGovernorLabel.GAME_DEFAULT
import io.github.a91453.railwaygame.Map3DTerrainPatchTerrain.COAST
import io.github.a91453.railwaygame.Map3DTerrainPatchTerrain.PLAIN
import io.github.a91453.railwaygame.Map3DTerrainPatchTerrain.STEEP_SLOPE
import io.github.a91453.railwaygame.Map3DTerrainRegion.HONG_KONG
import io.github.a91453.railwaygame.Map3DTerrainRegion.JAPAN
import io.github.a91453.railwaygame.Map3DTerrainRegion.TAIWAN
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB12_PLUS
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB4
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB6
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB8
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.CANCEL
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.COMPLETE
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.DECODE_FAILURE
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.ENQUEUE
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.ENTER_3D
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.EXIT_3D
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.FAST_CITY_SWITCH
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.SWITCH_TO_NEAR_VIEW
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.TICK
import io.github.a91453.railwaygame.Map3DTileLoadPolicy.GOVERNED
import io.github.a91453.railwaygame.Map3DTileLoadPolicy.LEGACY_RETAIN_POOL
import io.github.a91453.railwaygame.Map3DTrackStructure.AT_GRADE
import io.github.a91453.railwaygame.Map3DTrackStructure.BRIDGE
import io.github.a91453.railwaygame.Map3DTrackStructure.EMBANKMENT
import io.github.a91453.railwaygame.Map3DTrackStructure.PLATFORM
import io.github.a91453.railwaygame.Map3DTrackStructure.TUNNEL
import io.github.a91453.railwaygame.Map3DTerrainGovernorConstant as Constant
import io.github.a91453.railwaygame.Map3DTerrainGovernorStandardCase as Case
import io.github.a91453.railwaygame.Map3DTerrainPatchBucket as Bucket
import io.github.a91453.railwaygame.Map3DTerrainTileScenario as Tile
import io.github.a91453.railwaygame.Map3DTileLifecycleScenario as Lifecycle
import io.github.a91453.railwaygame.Map3DTileLoadEvent as Event
import io.github.a91453.railwaygame.Map3DTrackProfileProbe as Probe

/*
 * Decision 2043: iOS's contract of the 3D map's terrain tiles (decision 1507,
 * `Map3DTerrainPatchTileGovernorSpec.swift`), every name and number kept:
 *
 * 1. a 513 x 513 tile is a 65 x 65 coarse grid plus up to 256 residual patches,
 *    or the full grid when that would save too little;
 * 2. track heights and gradients come from the uncompressed authoritative
 *    heights only, and a gap to the drawn ground is closed on the ground's side;
 * 3. only so many tiles decode at once, and idle decode workers are given back.
 *
 * The rules are in [Map3DTerrainGovernorEngine]. Nothing reads either yet, and
 * nothing is saved. Change them on iOS first: `Map3DTerrainPatchTileGovernorEngineTest`
 * reads the Swift source.
 *
 * Heights (mm), sizes (B), residuals (quanta), ratios (permille) and times (ms)
 * are Long, because iOS's Int has 64 bits and the engine multiplies them; counts
 * (samples, patches, tiles, workers) are Int.
 */

/** Whether a value follows from a formula, or is the game's own choice still waiting for a measurement on devices. */
internal enum class Map3DTerrainGovernorLabel(val rawValue: String) {
    EXACT_MATH("exactMath"),
    GAME_DEFAULT("gameDefault"),
}

/** One constant of the contract with its unit and provenance. */
internal data class Map3DTerrainGovernorConstant(
    val name: String,
    val value: Long,
    val unit: String,
    val label: Map3DTerrainGovernorLabel,
    val note: String,
)

/** The constants. Each has one provenance row in [constants]. */
internal object Map3DTerrainGovernorSpec {
    // Grid definition (exactMath).
    const val FULL_GRID_SIDE = 513
    const val FULL_GRID_SAMPLES = 263_169
    const val COARSE_STEP = 8
    const val COARSE_SIDE = 65
    const val COARSE_SAMPLES = 4_225
    const val PATCHES_PER_SIDE = 16
    const val PATCH_COUNT = 256
    const val PATCH_SIDE = 32
    const val PATCH_RESIDUAL_SAMPLES = 1_024

    // Storage (exactMath).
    const val SAMPLE_BYTES = 2L
    const val AUTHORITATIVE_SAMPLE_BYTES = 4L
    const val FULL_GRID_BYTES = 526_338L
    const val AUTHORITATIVE_GRID_BYTES = 1_052_676L
    const val COARSE_BYTES = 8_450L
    const val PATCH_HEADER_BYTES = 16L
    const val PATCH_RESIDUAL_BYTES = 2_048L
    const val PATCH_BYTES = 2_064L
    const val TILE_HEADER_BYTES = 16L
    const val RESIDUAL_MAX_QUANTA = 32_767L
    const val HALF_QUANTUM_MM = 50L
    const val MAX_PATCHES_BEFORE_FALLBACK = 225
    const val BREAK_EVEN_PATCHES = 251
    const val BOUNDARY_TEAR_TOLERANCE_MM = 0L
    const val DECODE_SCRATCH_BYTES_PER_WORKER = 526_338L

    // Quantization, compression guard and error tolerances (gameDefault).
    const val HEIGHT_QUANTUM_MM = 100L
    const val COMPRESSION_RATIO_THRESHOLD_PERMILLE = 900L
    const val COAST_TOLERANCE_MM = 300L
    const val STEEP_SLOPE_TOLERANCE_MM = 1_500L
    const val PLAIN_TOLERANCE_MM = 500L
    const val TILE_BOUNDARY_EDGE_TOLERANCE_MM = 500L

    // Track profile isolation tolerances (gameDefault).
    const val AT_GRADE_TOLERANCE_MM = 300L
    const val PLATFORM_TOLERANCE_MM = 150L
    const val EMBANKMENT_TOLERANCE_MM = 3_000L
    const val BRIDGE_DECK_CLEARANCE_MM = 1_500L
    const val TUNNEL_COVER_MM = 7_000L

    // Tile loading (gameDefault).
    const val STARTUP_FAR_VIEW_MAX_CONCURRENT_LOADS = 8
    const val GB4_MAX_CONCURRENT_LOADS = 4
    const val GB6_MAX_CONCURRENT_LOADS = 6
    const val GB8_MAX_CONCURRENT_LOADS = 8
    const val GB12_PLUS_MAX_CONCURRENT_LOADS = 8
    const val WORKER_RECLAIM_GRACE_MS = 2_000L

    /** Every constant with its provenance, by iOS's names; decision 1507's table holds the same rows. */
    val constants: List<Constant> = listOf(
        Constant("fullGridSide", 513, "samples", EXACT_MATH, "2^9 + 1 samples per side"),
        Constant("fullGridSamples", 263_169, "samples", EXACT_MATH, "513 * 513"),
        Constant("coarseStep", 8, "samples", EXACT_MATH, "coarse sample every 8th full sample"),
        Constant("coarseSide", 65, "samples", EXACT_MATH, "512 / 8 + 1, rows 0, 8, ..., 512"),
        Constant("coarseSamples", 4_225, "samples", EXACT_MATH, "65 * 65"),
        Constant("patchesPerSide", 16, "patches", EXACT_MATH, "16 patches per side"),
        Constant("patchCount", 256, "patches", EXACT_MATH, "16 * 16"),
        Constant("patchSide", 32, "samples", EXACT_MATH, "512 / 16"),
        Constant("patchResidualSamples", 1_024, "samples", EXACT_MATH, "32 * 32"),
        Constant("sampleBytes", 2, "B", EXACT_MATH, "UInt16 visual height, Int16 residual"),
        Constant("authoritativeSampleBytes", 4, "B", EXACT_MATH, "Int32 mm authoritative height"),
        Constant("fullGridBytes", 526_338, "B", EXACT_MATH, "263169 * 2"),
        Constant("authoritativeGridBytes", 1_052_676, "B", EXACT_MATH, "263169 * 4"),
        Constant("coarseBytes", 8_450, "B", EXACT_MATH, "4225 * 2"),
        Constant("patchHeaderBytes", 16, "B", EXACT_MATH, "index 2 + flags 2 + min 2 + max 2 + checksum 4 + reserved 4"),
        Constant("patchResidualBytes", 2_048, "B", EXACT_MATH, "1024 * 2"),
        Constant("patchBytes", 2_064, "B", EXACT_MATH, "2048 + 16"),
        Constant("tileHeaderBytes", 16, "B", EXACT_MATH, "magic 4 + version 2 + mode 2 + base height 4 + checksum 4, both modes"),
        Constant("residualMaxQuanta", 32_767, "quanta", EXACT_MATH, "Int16.max"),
        Constant("halfQuantumMm", 50, "mm", EXACT_MATH, "heightQuantumMm / 2, rounding error bound"),
        Constant("maxPatchesBeforeFallback", 225, "patches", EXACT_MATH, "largest n with (8450 + 2064 n) * 1000 < 526338 * 900"),
        Constant("breakEvenPatches", 251, "patches", EXACT_MATH, "smallest n with 8450 + 2064 n >= 526338"),
        Constant("boundaryTearToleranceMm", 0, "mm", EXACT_MATH, "edges are coarse-only, neighbours match exactly"),
        Constant("decodeScratchBytesPerWorker", 526_338, "B", EXACT_MATH, "one full visual grid per decode worker"),
        Constant("heightQuantumMm", 100, "mm", GAME_DEFAULT, "visual height step; measure seams and shading on device"),
        Constant("compressionRatioThresholdPermille", 900, "permille", GAME_DEFAULT, "fallback when compressed >= 90 % of full; measure decode cost"),
        Constant("coastToleranceMm", 300, "mm", GAME_DEFAULT, "shoreline must not flip land and sea; measure at tide-flat coasts"),
        Constant("steepSlopeToleranceMm", 1_500, "mm", GAME_DEFAULT, "ridge and valley error; measure at mountain tiles"),
        Constant("plainToleranceMm", 500, "mm", GAME_DEFAULT, "levees and canals; measure at plain tiles"),
        Constant("tileBoundaryEdgeToleranceMm", 500, "mm", GAME_DEFAULT, "coarse-only edge error against the authority"),
        Constant("atGradeToleranceMm", 300, "mm", GAME_DEFAULT, "at-grade formation gap before a retaining wall"),
        Constant("platformToleranceMm", 150, "mm", GAME_DEFAULT, "platform edge gap before the ground is trimmed"),
        Constant("embankmentToleranceMm", 3_000, "mm", GAME_DEFAULT, "embankment or cutting skirt reach"),
        Constant("bridgeDeckClearanceMm", 1_500, "mm", GAME_DEFAULT, "ground kept below a deck"),
        Constant("tunnelCoverMm", 7_000, "mm", GAME_DEFAULT, "ground kept above a tunnel's rail"),
        Constant("startupFarViewMaxConcurrentLoads", 8, "loads", GAME_DEFAULT, "opening far view, before a tier is known"),
        Constant("gb4MaxConcurrentLoads", 4, "loads", GAME_DEFAULT, "4 GB devices"),
        Constant("gb6MaxConcurrentLoads", 6, "loads", GAME_DEFAULT, "6 GB devices"),
        Constant("gb8MaxConcurrentLoads", 8, "loads", GAME_DEFAULT, "8 GB devices"),
        Constant("gb12PlusMaxConcurrentLoads", 8, "loads", GAME_DEFAULT, "12 GB and more"),
        Constant("workerReclaimGraceMs", 2_000, "ms", GAME_DEFAULT, "idle worker lifetime after its last load"),
    )
}

/** The region a terrain tile scenario stands for. */
internal enum class Map3DTerrainRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN("japan"),
    HONG_KONG("hongKong"),
}

/** The error class of a patch: its tolerance is the class's. */
internal enum class Map3DTerrainPatchTerrain(val rawValue: String, val toleranceMm: Long) {
    COAST("coast", Map3DTerrainGovernorSpec.COAST_TOLERANCE_MM),
    STEEP_SLOPE("steepSlope", Map3DTerrainGovernorSpec.STEEP_SLOPE_TOLERANCE_MM),
    PLAIN("plain", Map3DTerrainGovernorSpec.PLAIN_TOLERANCE_MM),
}

/** [patches] patches of one class whose coarse-only heights differ from the authoritative ones by at most [coarseErrorMm]. */
internal data class Map3DTerrainPatchBucket(val terrain: Map3DTerrainPatchTerrain, val patches: Int, val coarseErrorMm: Long)

/** One representative 513 x 513 tile. */
internal data class Map3DTerrainTileScenario(
    val id: String,
    val region: Map3DTerrainRegion,
    val label: String,
    /** The coarse-only error along its edge. */
    val edgeCoarseErrorMm: Long,
    /** The largest difference between its edge and its neighbour's; must be 0. */
    val edgeTearMm: Long,
    /** Its patches by class and coarse error. */
    val buckets: List<Bucket>,
)

/** The structure a stretch of track stands on. */
internal enum class Map3DTrackStructure(val rawValue: String) {
    AT_GRADE("atGrade"),
    EMBANKMENT("embankment"),
    BRIDGE("bridge"),
    TUNNEL("tunnel"),
    PLATFORM("platform"),
}

/** A stretch of track: its authoritative formation heights at both ends and the drawn ground's at the same points. */
internal data class Map3DTrackProfileProbe(
    val id: String,
    val label: String,
    val structure: Map3DTrackStructure,
    /** Whether the track's code read the drawn ground, which it never may. */
    val trackReadsVisualTerrain: Boolean,
    val authoritativeStartMm: Long,
    val authoritativeEndMm: Long,
    val visualStartMm: Long,
    val visualEndMm: Long,
    /** The horizontal distance between the ends; not 0. */
    val runMm: Long,
)

/** The device memory tiers and how many tiles each decodes at once. */
internal enum class Map3DTileLoadDeviceTier(val rawValue: String, val nominalMemoryGB: Int, val maxConcurrentLoads: Int) {
    GB4("gb4", 4, Map3DTerrainGovernorSpec.GB4_MAX_CONCURRENT_LOADS),
    GB6("gb6", 6, Map3DTerrainGovernorSpec.GB6_MAX_CONCURRENT_LOADS),
    GB8("gb8", 8, Map3DTerrainGovernorSpec.GB8_MAX_CONCURRENT_LOADS),
    GB12_PLUS("gb12Plus", 12, Map3DTerrainGovernorSpec.GB12_PLUS_MAX_CONCURRENT_LOADS),
    ;

    companion object {
        /** The tier of a device with [memoryGB] of memory: nominal, whole GB, not what Android has left of it. */
        fun forMemoryGB(memoryGB: Int): Map3DTileLoadDeviceTier = when {
            memoryGB >= 12 -> GB12_PLUS
            memoryGB >= 8 -> GB8
            memoryGB >= 6 -> GB6
            else -> GB4
        }
    }
}

/**
 * [GOVERNED] is this contract; [LEGACY_RETAIN_POOL] is what it replaces (no
 * limit, workers kept for ever), kept to prove that the checks catch it.
 */
internal enum class Map3DTileLoadPolicy(val rawValue: String) {
    GOVERNED("governed"),
    LEGACY_RETAIN_POOL("legacyRetainPool"),
}

/** What happens to the tile queue at a moment. */
internal enum class Map3DTileLoadEventKind(val rawValue: String) {
    ENQUEUE("enqueue"),
    COMPLETE("complete"),
    DECODE_FAILURE("decodeFailure"),
    CANCEL("cancel"),
    SWITCH_TO_NEAR_VIEW("switchToNearView"),
    FAST_CITY_SWITCH("fastCitySwitch"),
    EXIT_3D("exit3D"),
    ENTER_3D("enter3D"),
    TICK("tick"),
}

/** One event at [atMs]; [count] is the number of tiles it concerns (0 for leaving 3D, entering it and a tick). */
internal data class Map3DTileLoadEvent(val atMs: Long, val kind: Map3DTileLoadEventKind, val count: Int)

/** A tile loading lifecycle on one device tier. */
internal data class Map3DTileLifecycleScenario(
    val id: String,
    val label: String,
    val tier: Map3DTileLoadDeviceTier,
    val policy: Map3DTileLoadPolicy,
    val events: List<Event>,
)

/** A standard case: the engine's summary line of [subject] (a tile `T..`, a track probe `P..` or a lifecycle `L..`) is [expected] to the letter. */
internal data class Map3DTerrainGovernorStandardCase(
    val id: String,
    val title: String,
    val subject: String,
    val expected: String,
)

/** The scenarios and the 16 standard cases. */
internal object Map3DTerrainGovernorRegistry {
    val deviceTiers: List<Map3DTileLoadDeviceTier> = Map3DTileLoadDeviceTier.entries

    val terrainScenarios: List<Tile> = listOf(
        Tile(id = "T01", region = TAIWAN, label = "嘉南平原", edgeCoarseErrorMm = 210, edgeTearMm = 0, buckets = listOf(
            Bucket(PLAIN, 248, 220),
            Bucket(PLAIN, 6, 640),
            Bucket(COAST, 2, 180),
        )),
        Tile(id = "T02", region = TAIWAN, label = "台北盆地與淡水河口", edgeCoarseErrorMm = 380, edgeTearMm = 0, buckets = listOf(
            Bucket(PLAIN, 150, 260),
            Bucket(PLAIN, 40, 720),
            Bucket(COAST, 30, 420),
            Bucket(COAST, 10, 200),
            Bucket(STEEP_SLOPE, 26, 1_100),
        )),
        Tile(id = "T03", region = TAIWAN, label = "花東縱谷與東海岸陡坡", edgeCoarseErrorMm = 460, edgeTearMm = 0, buckets = listOf(
            Bucket(STEEP_SLOPE, 120, 2_400),
            Bucket(STEEP_SLOPE, 40, 1_200),
            Bucket(COAST, 36, 650),
            Bucket(PLAIN, 60, 380),
        )),
        Tile(id = "T04", region = TAIWAN, label = "阿里山與中央山脈", edgeCoarseErrorMm = 490, edgeTearMm = 0, buckets = listOf(
            Bucket(STEEP_SLOPE, 231, 4_800),
            Bucket(STEEP_SLOPE, 25, 1_300),
        )),
        Tile(id = "T05", region = JAPAN, label = "關西大阪灣平原", edgeCoarseErrorMm = 240, edgeTearMm = 0, buckets = listOf(
            Bucket(PLAIN, 170, 240),
            Bucket(PLAIN, 20, 560),
            Bucket(COAST, 52, 200),
            Bucket(COAST, 14, 360),
        )),
        Tile(id = "T06", region = JAPAN, label = "六甲山陡坡與神戶港", edgeCoarseErrorMm = 470, edgeTearMm = 0, buckets = listOf(
            Bucket(STEEP_SLOPE, 110, 3_100),
            Bucket(STEEP_SLOPE, 50, 1_400),
            Bucket(PLAIN, 60, 450),
            Bucket(COAST, 36, 330),
        )),
        Tile(id = "T07", region = JAPAN, label = "箱根與富士山麓", edgeCoarseErrorMm = 480, edgeTearMm = 0, buckets = listOf(
            Bucket(STEEP_SLOPE, 150, 2_200),
            Bucket(STEEP_SLOPE, 60, 900),
            Bucket(PLAIN, 46, 520),
        )),
        Tile(id = "T08", region = HONG_KONG, label = "維多利亞港海岸山坡", edgeCoarseErrorMm = 450, edgeTearMm = 0, buckets = listOf(
            Bucket(COAST, 80, 900),
            Bucket(STEEP_SLOPE, 90, 2_600),
            Bucket(STEEP_SLOPE, 30, 1_000),
            Bucket(PLAIN, 56, 300),
        )),
        Tile(id = "T09", region = TAIWAN, label = "全海面圖磚", edgeCoarseErrorMm = 0, edgeTearMm = 0, buckets = listOf(
            Bucket(PLAIN, 256, 0),
        )),
        Tile(id = "T10", region = TAIWAN, label = "接縫撕裂攔截", edgeCoarseErrorMm = 300, edgeTearMm = 200, buckets = listOf(
            Bucket(PLAIN, 200, 200),
            Bucket(PLAIN, 56, 700),
        )),
        Tile(id = "T11", region = JAPAN, label = "東京灣臨海平地", edgeCoarseErrorMm = 260, edgeTearMm = 0, buckets = listOf(
            Bucket(COAST, 60, 450),
            Bucket(COAST, 40, 150),
            Bucket(PLAIN, 156, 280),
        )),
        Tile(id = "T12", region = TAIWAN, label = "蘭陽平原與雪山山脈", edgeCoarseErrorMm = 440, edgeTearMm = 0, buckets = listOf(
            Bucket(STEEP_SLOPE, 180, 3_600),
            Bucket(PLAIN, 45, 800),
            Bucket(PLAIN, 31, 300),
        )),
        Tile(id = "T13", region = TAIWAN, label = "太魯閣峽谷", edgeCoarseErrorMm = 495, edgeTearMm = 0, buckets = listOf(
            Bucket(STEEP_SLOPE, 200, 6_500),
            Bucket(COAST, 26, 1_200),
            Bucket(STEEP_SLOPE, 30, 1_000),
        )),
        Tile(id = "T14", region = HONG_KONG, label = "大嶼山陡坡海岸", edgeCoarseErrorMm = 430, edgeTearMm = 0, buckets = listOf(
            Bucket(STEEP_SLOPE, 100, 2_900),
            Bucket(COAST, 64, 500),
            Bucket(COAST, 6, 250),
            Bucket(PLAIN, 86, 100),
        )),
    )

    val trackProbes: List<Probe> = listOf(
        Probe(id = "P01", label = "縱貫線嘉義平面段", structure = AT_GRADE, trackReadsVisualTerrain = false, authoritativeStartMm = 24_300, authoritativeEndMm = 24_900, visualStartMm = 24_420, visualEndMm = 24_810, runMm = 200_000),
        Probe(id = "P02", label = "阿里山林鐵誤讀視覺地形", structure = AT_GRADE, trackReadsVisualTerrain = true, authoritativeStartMm = 2_150_000, authoritativeEndMm = 2_162_500, visualStartMm = 2_151_800, visualEndMm = 2_160_900, runMm = 200_000),
        Probe(id = "P03", label = "六甲山麓路基", structure = EMBANKMENT, trackReadsVisualTerrain = false, authoritativeStartMm = 58_000, authoritativeEndMm = 60_000, visualStartMm = 53_800, visualEndMm = 56_200, runMm = 400_000),
        Probe(id = "P04", label = "嘉南平原高架橋", structure = BRIDGE, trackReadsVisualTerrain = false, authoritativeStartMm = 32_000, authoritativeEndMm = 32_400, visualStartMm = 21_000, visualEndMm = 21_300, runMm = 400_000),
        Probe(id = "P05", label = "香港山坡隧道覆土", structure = TUNNEL, trackReadsVisualTerrain = false, authoritativeStartMm = 12_000, authoritativeEndMm = 10_800, visualStartMm = 24_000, visualEndMm = 16_200, runMm = 300_000),
        Probe(id = "P06", label = "大阪站月台", structure = PLATFORM, trackReadsVisualTerrain = false, authoritativeStartMm = 3_200, authoritativeEndMm = 3_200, visualStartMm = 3_650, visualEndMm = 3_350, runMm = 160_000),
    )

    val lifecycleScenarios: List<Lifecycle> = listOf(
        Lifecycle(id = "L01", label = "開場遠景 24 塊（8 GB）", tier = GB8, policy = GOVERNED, events = listOf(
            Event(0, ENQUEUE, 24),
            Event(400, COMPLETE, 8),
            Event(800, COMPLETE, 8),
            Event(1_200, COMPLETE, 8),
            Event(3_200, TICK, 0),
        )),
        Lifecycle(id = "L02", label = "開場遠景 12 塊（4 GB）", tier = GB4, policy = GOVERNED, events = listOf(
            Event(0, ENQUEUE, 12),
            Event(300, COMPLETE, 4),
            Event(600, COMPLETE, 4),
            Event(900, COMPLETE, 4),
            Event(2_900, TICK, 0),
        )),
        Lifecycle(id = "L03", label = "遠景切近景（6 GB）", tier = GB6, policy = GOVERNED, events = listOf(
            Event(0, ENQUEUE, 18),
            Event(300, COMPLETE, 6),
            Event(350, SWITCH_TO_NEAR_VIEW, 9),
            Event(700, COMPLETE, 6),
            Event(1_000, COMPLETE, 6),
            Event(1_300, COMPLETE, 3),
            Event(3_300, TICK, 0),
        )),
        Lifecycle(id = "L04", label = "取消排隊中的圖磚", tier = GB8, policy = GOVERNED, events = listOf(
            Event(0, ENQUEUE, 16),
            Event(100, CANCEL, 8),
            Event(500, COMPLETE, 8),
            Event(2_500, TICK, 0),
        )),
        Lifecycle(id = "L05", label = "解碼失敗", tier = GB8, policy = GOVERNED, events = listOf(
            Event(0, ENQUEUE, 12),
            Event(300, DECODE_FAILURE, 3),
            Event(400, COMPLETE, 5),
            Event(700, COMPLETE, 4),
            Event(2_700, TICK, 0),
        )),
        Lifecycle(id = "L06", label = "離開 3D 再進入", tier = GB8, policy = GOVERNED, events = listOf(
            Event(0, ENQUEUE, 24),
            Event(200, EXIT_3D, 0),
            Event(250, ENQUEUE, 4),
            Event(600, COMPLETE, 8),
            Event(2_600, TICK, 0),
            Event(2_700, ENTER_3D, 0),
            Event(2_700, ENQUEUE, 24),
            Event(3_100, COMPLETE, 8),
            Event(3_500, COMPLETE, 8),
            Event(3_900, COMPLETE, 8),
            Event(4_000, EXIT_3D, 0),
            Event(6_000, TICK, 0),
        )),
        Lifecycle(id = "L07", label = "快速切城", tier = GB8, policy = GOVERNED, events = listOf(
            Event(0, ENQUEUE, 24),
            Event(300, COMPLETE, 8),
            Event(350, FAST_CITY_SWITCH, 20),
            Event(700, COMPLETE, 8),
            Event(1_100, COMPLETE, 8),
            Event(1_500, COMPLETE, 8),
            Event(1_800, COMPLETE, 4),
            Event(3_800, TICK, 0),
        )),
        Lifecycle(id = "L08", label = "舊版常駐池回歸（未治理）", tier = GB12_PLUS, policy = LEGACY_RETAIN_POOL, events = listOf(
            Event(0, ENQUEUE, 24),
            Event(500, COMPLETE, 24),
            Event(600, EXIT_3D, 0),
            Event(2_600, TICK, 0),
        )),
    )

    val standardCases: List<Case> = listOf(
        Case(id = "C01", title = "嘉南平原少量修正塊", subject = "T01", expected = "T01 mode=coarsePlusPatches reason=none active=6 payload=20834 saved=505504 permille=960 coast=180 steep=- plain=220 edge=210 tear=0 issues=none"),
        Case(id = "C02", title = "台北盆地河谷海岸", subject = "T02", expected = "T02 mode=coarsePlusPatches reason=none active=70 payload=152930 saved=373408 permille=709 coast=200 steep=1100 plain=260 edge=380 tear=0 issues=none"),
        Case(id = "C03", title = "花東縱谷海岸陡坡", subject = "T03", expected = "T03 mode=coarsePlusPatches reason=none active=156 payload=330434 saved=195904 permille=372 coast=50 steep=1200 plain=380 edge=460 tear=0 issues=none"),
        Case(id = "C04", title = "阿里山極陡坡退回完整網格", subject = "T04", expected = "T04 mode=fullGrid reason=ratioGuard active=231 payload=526338 saved=0 permille=0 coast=- steep=50 plain=- edge=490 tear=0 issues=none"),
        Case(id = "C05", title = "關西大阪灣平原", subject = "T05", expected = "T05 mode=coarsePlusPatches reason=none active=34 payload=78626 saved=447712 permille=850 coast=200 steep=- plain=240 edge=240 tear=0 issues=none"),
        Case(id = "C06", title = "六甲山陡坡", subject = "T06", expected = "T06 mode=coarsePlusPatches reason=none active=146 payload=309794 saved=216544 permille=411 coast=50 steep=1400 plain=450 edge=470 tear=0 issues=none"),
        Case(id = "C07", title = "箱根與富士山麓", subject = "T07", expected = "T07 mode=coarsePlusPatches reason=none active=196 payload=412994 saved=113344 permille=215 coast=- steep=900 plain=50 edge=480 tear=0 issues=none"),
        Case(id = "C08", title = "香港維港海岸山坡", subject = "T08", expected = "T08 mode=coarsePlusPatches reason=none active=170 payload=359330 saved=167008 permille=317 coast=50 steep=1000 plain=300 edge=450 tear=0 issues=none"),
        Case(id = "C09", title = "全海面零修正塊", subject = "T09", expected = "T09 mode=coarsePlusPatches reason=none active=0 payload=8450 saved=517888 permille=983 coast=- steep=- plain=0 edge=0 tear=0 issues=none"),
        Case(id = "C10", title = "接縫撕裂攔截", subject = "T10", expected = "T10 mode=coarsePlusPatches reason=none active=56 payload=124034 saved=402304 permille=764 coast=- steep=- plain=200 edge=300 tear=200 issues=tileBoundaryTear"),
        Case(id = "C11", title = "225 塊仍壓縮", subject = "T12", expected = "T12 mode=coarsePlusPatches reason=none active=225 payload=472850 saved=53488 permille=101 coast=- steep=50 plain=300 edge=440 tear=0 issues=none"),
        Case(id = "C12", title = "226 塊退回完整網格", subject = "T13", expected = "T13 mode=fullGrid reason=ratioGuard active=226 payload=526338 saved=0 permille=0 coast=50 steep=50 plain=- edge=495 tear=0 issues=none"),
        Case(id = "C13", title = "軌道誤讀視覺地形攔截", subject = "P02", expected = "P02 structure=atGrade gradient=62 visualGradient=45 delta=1800 issues=trackReadsVisualTerrain,formationGapNeedsRetainingWall hard=yes"),
        Case(id = "C14", title = "開場遠景超過 8 塊節流", subject = "L01", expected = "L01 tier=gb8 cap=8 peakActive=8 peakWorkers=8 peakBuffer=4210704 throttled=yes installed=24 discarded=0 failed=0 cancelled=0 rejected=0 drainMs=1200 residualWorkers=0 residualBuffer=0 issues=none"),
        Case(id = "C15", title = "離開 3D 再進入 Worker 歸零", subject = "L06", expected = "L06 tier=gb8 cap=8 peakActive=8 peakWorkers=8 peakBuffer=4210704 throttled=yes installed=24 discarded=8 failed=0 cancelled=16 rejected=4 drainMs=3900 residualWorkers=0 residualBuffer=0 issues=none"),
        Case(id = "C16", title = "快速切城 Worker 歸零", subject = "L07", expected = "L07 tier=gb8 cap=8 peakActive=8 peakWorkers=8 peakBuffer=4210704 throttled=yes installed=28 discarded=8 failed=0 cancelled=8 rejected=0 drainMs=1800 residualWorkers=0 residualBuffer=0 issues=none"),
    )
}
