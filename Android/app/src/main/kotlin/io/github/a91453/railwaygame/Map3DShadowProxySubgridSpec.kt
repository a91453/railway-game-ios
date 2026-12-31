package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DShadowProxySubgridValueKind.EXACT_MATH
import io.github.a91453.railwaygame.Map3DShadowProxySubgridValueKind.GAME_DEFAULT

/*
 * Decision 2056: the Android copy of iOS's decision 1576
 * (Sources/GamePresentation/Map3DShadowProxySubgridSpec.swift), value by value
 * the same: four contracts inside the 3D map's 512 m chunks, on a grid of 8 x 8
 * squares of 64 m.
 *
 * 1. A shadow proxy of each building (one box, or a box on a podium), sorted by
 *    the Morton code of its square into one index buffer, so the sun's shadow
 *    pass draws the squares near its own in at most four index ranges.
 * 2. A chunk's buildings split into a `body` and a `detail` that can be dropped
 *    alone and replayed from a small summary.
 * 3. A GPU residency ledger per device memory class with a 32 MiB band, so a
 *    scene near the threshold does not load and drop the same chunks for ever.
 * 4. Releases and rebuilds sliced over frames, 4 ms (6 ms in an emergency) and
 *    6 ms at most.
 *
 * Whole numbers throughout; Swift's 64-bit `Int` is `Long` here. Nothing reads
 * it yet, on iOS or here. Map3DShadowProxySubgridEngineTest reads the Swift file
 * and holds every table and constant to it, so change the two together.
 */

/** The device memory classes the ledger is set for. */
internal enum class Map3DShadowProxySubgridDeviceClass(val rawValue: String) {
    GB4("gb4"),
    GB6("gb6"),
    GB8("gb8"),
    GB12_PLUS("gb12Plus"),
}

/** The three states of the GPU residency ledger's gate. */
internal enum class Map3DShadowProxySubgridLedgerState(val rawValue: String) {
    /** At or under the threshold (or back under it by the hysteresis band). */
    NORMAL("normal"),

    /** Over the threshold: the radii shrink, detail goes first, no prefetch of detail ahead. */
    SHEDDING_ACTIVE("sheddingActive"),

    /** Over the hard ceiling: the radii shrink further, the release slice is 6 ms, nothing is prefetched or rebuilt. */
    EMERGENCY_SHEDDING("emergencyShedding"),
}

/** How the shadow pass draws the squares it chose. */
internal enum class Map3DShadowProxySubgridRangeMode(val rawValue: String) {
    /** One range from the first chosen square's indices to the last's. */
    SINGLE_DRAW_RANGE("singleDrawRange"),

    /** The chosen squares' own runs, the closest merged until at most `MAX_MERGED_RANGES` are left. */
    MERGED_RANGES("mergedRanges"),
}

/** The two parts of a chunk's buildings. */
internal enum class Map3DShadowProxySubgridSegment(val rawValue: String) {
    /** The shell and roof massing, with the shadow proxy. */
    BODY("body"),

    /** Arcades, balconies, awnings and roof plant. */
    DETAIL("detail"),
}

/** Where a constant's value comes from. */
internal enum class Map3DShadowProxySubgridValueKind(val rawValue: String) {
    /** Follows from arithmetic, a data layout or existing code; no measurement moves it. */
    EXACT_MATH("exactMath"),

    /** The game's choice, not yet measured on a device. */
    GAME_DEFAULT("gameDefault"),
}

/** What a standard verification case checks. */
internal enum class Map3DShadowProxySubgridCaseKind(val rawValue: String) {
    MORTON_ENCODE("mortonEncode"),
    MORTON_DECODE("mortonDecode"),
    MORTON_BIJECTION("mortonBijection"),
    PROXY_BOX("proxyBox"),
    RANGE_MERGE("rangeMerge"),
    EXTENT_CLAMP("extentClamp"),
    RESIDENCY("residency"),
    LEDGER("ledger"),
    DROP_SLICE("dropSlice"),
    REBUILD_SLICE("rebuildSlice"),
    LOOKAHEAD("lookahead"),
}

/** One named constant of the contract, under its Swift [name]. */
internal data class Map3DShadowProxySubgridConstant(
    val name: String,
    val value: Long,
    val unit: String,
    val kind: Map3DShadowProxySubgridValueKind,
    val note: String,
)

/** One device class's radii and ledger limits (all [GAME_DEFAULT]). */
internal data class Map3DShadowProxySubgridDeviceBudget(
    val device: Map3DShadowProxySubgridDeviceClass,
    /** How far from the camera (or the point ahead) a chunk's body stays. */
    val bodyRadiusMeters: Long,
    /** How far its detail stays. */
    val detailRadiusMeters: Long,
    /** Over this the gate starts shedding. */
    val thresholdMiB: Long,
    /** Over this the gate sheds in an emergency. */
    val hardCeilingMiB: Long,
)

/** A value this contract takes from existing iOS code, which must still say so. */
internal data class Map3DShadowProxySubgridBoundary(
    /** The type and the property, as in the code. */
    val symbol: String,
    /** The file that declares it, from the repository's root. */
    val file: String,
    /** The property's name in that file. */
    val name: String,
    /** The literal the file writes after `=`. */
    val literal: String,
    /** The same value as a whole number in [unit]. */
    val value: Long,
    val unit: String,
)

/** An operating scenario: a camera following a train (or standing still) over a window of chunks, frame by frame. */
internal data class Map3DShadowProxySubgridScenario(
    val id: String,
    val slug: String,
    val title: String,
    val device: Map3DShadowProxySubgridDeviceClass,
    /** The window of chunks: its north-west chunk and its size in chunks. */
    val originColumn: Long,
    val originRow: Long,
    val columns: Long,
    val rows: Long,
    /** The seed of every chunk's lots (with the chunk's column and row). */
    val seed: ULong,
    /** Lots tried in each chunk; those in an empty square are not built. */
    val lots: Long,
    /** The share of lots that are a tower on a podium (two boxes). */
    val steppedPermille: Long,
    /** Squares with no buildings (water, parks, yards), bit `row * 8 + column`. */
    val emptyCellMask: ULong,
    /** Triangles of a building's body, one box or a stepped one. */
    val bodyTrianglesSingle: Long,
    val bodyTrianglesStepped: Long,
    /** Triangles of a building's detail. */
    val detailTriangles: Long,
    val maxHeightMeters: Long,
    /** Where the camera looks at frame 0, in world metres (x east, z south). */
    val startX: Long,
    val startZ: Long,
    /** Which way it moves, each `-1`, `0` or `1`. */
    val headingX: Long,
    val headingZ: Long,
    val speedKmh: Long,
    val frames: Long,
    /** The sun shadow square's half side asked for (clamped to 220 to 1,800). */
    val shadowExtentMeters: Long,
    val rangeMode: Map3DShadowProxySubgridRangeMode,
    /** What else the GPU holds: terrain, roads, textures, the shadow map. */
    val fixedResidentMiB: Long,
    /**
     * A spike of other memory (a texture pack, the weather) from
     * [spikeFromFrame] until before [spikeUntilFrame], repeated every
     * [spikePeriodFrames] frames when that is above zero.
     */
    val spikeMiB: Long,
    val spikeFromFrame: Long,
    val spikeUntilFrame: Long,
    val spikePeriodFrames: Long,
    /** [Map3DShadowProxySubgridEngine.summary], verbatim. */
    val expected: String,
)

/** A standard verification case: a kind, its inputs and the outcome [Map3DShadowProxySubgridEngine.outcome] must write. */
internal data class Map3DShadowProxySubgridCase(
    val id: String,
    val title: String,
    val kind: Map3DShadowProxySubgridCaseKind,
    val inputs: List<Long>,
    val expected: String,
)

/** The constants, device table, boundaries, scenarios and cases of decision 1576. */
internal object Map3DShadowProxySubgridRegistry {
    // Grid and Morton order (exactMath)

    const val CHUNK_SIZE_METERS = 512L
    const val SUBGRID_CELLS_PER_SIDE = 8L
    const val SUBGRID_CELL_METERS = 64L
    const val SUBGRID_CELL_COUNT = 64L
    const val MORTON_BITS_PER_AXIS = 3
    const val MAP_DETAIL_RADIUS_METERS = 2_000L

    // Shadow proxy (exactMath)

    const val SINGLE_BOX_TRIANGLES = 12L
    const val SINGLE_BOX_INDICES = 36L
    const val SINGLE_BOX_VERTICES = 8L
    const val STEPPED_BOX_TRIANGLES = 24L
    const val STEPPED_BOX_INDICES = 72L
    const val STEPPED_BOX_VERTICES = 16L
    const val INDICES_PER_TRIANGLE = 3L
    const val PROXY_VERTEX_STRIDE_BYTES = 12L
    const val INDEX_BYTES = 4L
    const val SCENE_VERTEX_STRIDE_BYTES = 32L
    const val SHADOW_EXTENT_MIN_METERS = 220L
    const val SHADOW_EXTENT_MAX_METERS = 1_800L
    const val SHADOW_COVER_PERMILLE = 1_415L

    // Units (exactMath)

    const val MEBIBYTE_BYTES = 1_048_576L
    const val PERMILLE_BASE = 1_000L
    const val METRES_PER_KILOMETRE = 1_000L
    const val SECONDS_PER_HOUR = 3_600L

    // The game's choices (gameDefault)

    const val MAX_MERGED_RANGES = 4L
    const val CASTER_REACH_PERMILLE = 2_000L
    const val RESIDENCY_HYSTERESIS_METERS = 64L
    const val HYSTERESIS_MIB = 32L
    const val DROP_SLICE_BUDGET_US = 4_000L
    const val EMERGENCY_DROP_SLICE_BUDGET_US = 6_000L
    const val REBUILD_SLICE_BUDGET_US = 6_000L
    const val DROP_FIXED_COST_US = 120L
    const val DROP_BYTES_PER_MICROSECOND = 65_536L
    const val REBUILD_FIXED_COST_US = 200L
    const val REBUILD_VERTICES_PER_MICROSECOND = 24L
    const val PREFETCH_LOOKAHEAD_SECONDS = 10L
    const val FRAME_MILLISECONDS = 16L
    const val SHEDDING_BODY_RADIUS_PERMILLE = 750L
    const val SHEDDING_DETAIL_RADIUS_PERMILLE = 500L
    const val EMERGENCY_BODY_RADIUS_PERMILLE = 500L
    const val EMERGENCY_DETAIL_RADIUS_PERMILLE = 250L
    const val DETAIL_SUMMARY_BYTES_PER_CHUNK = 64L
    const val DETAIL_SUMMARY_BYTES_PER_LOT = 8L
    const val LOT_HALF_MIN_METERS = 4L
    const val LOT_HALF_SPAN_METERS = 13L
    const val LOT_MIN_HEIGHT_METERS = 8L

    // Algorithm constants (published values, not tunable)

    /** SplitMix64's increment, multipliers and shifts. */
    const val SPLIT_MIX_INCREMENT: ULong = 0x9E37_79B9_7F4A_7C15uL
    const val SPLIT_MIX_MULTIPLIER_A: ULong = 0xBF58_476D_1CE4_E5B9uL
    const val SPLIT_MIX_MULTIPLIER_B: ULong = 0x94D0_49BB_1331_11EBuL
    const val SPLIT_MIX_SHIFT_A = 30
    const val SPLIT_MIX_SHIFT_B = 27
    const val SPLIT_MIX_SHIFT_C = 31
    /** How a chunk's column and row move the scenario's seed. */
    const val CHUNK_SEED_ROW_MULTIPLIER: ULong = 0xD6E8_FEB8_6659_FD93uL
    const val CHUNK_SEED_COLUMN_MULTIPLIER: ULong = 0xC2B2_AE3D_27D4_EB4FuL
    /** 64-bit FNV-1a. */
    const val FNV_OFFSET_BASIS: ULong = 0xCBF2_9CE4_8422_2325uL
    const val FNV_PRIME: ULong = 0x0000_0100_0000_01B3uL
    const val HEX_RADIX = 16
    const val DIGEST_HEX_DIGITS = 16

    /**
     * FNV-1a 64 of every scenario's and case's line, `S01` to `C16`, each
     * `<id> <expected>`, joined by a line feed; the decision and the audit
     * write the same.
     */
    const val EXPECTED_DIGEST = "e0eb5545750ec7a2"

    val CONSTANTS: List<Map3DShadowProxySubgridConstant> = listOf(
        Map3DShadowProxySubgridConstant("chunkSizeMeters", CHUNK_SIZE_METERS, "m", EXACT_MATH, "Map3DScene.chunkSize, unchanged"),
        Map3DShadowProxySubgridConstant("subgridCellsPerSide", SUBGRID_CELLS_PER_SIDE, "cells", EXACT_MATH, "Map3DSeeThrough.cells"),
        Map3DShadowProxySubgridConstant("subgridCellMeters", SUBGRID_CELL_METERS, "m", EXACT_MATH, "512 / 8"),
        Map3DShadowProxySubgridConstant("subgridCellCount", SUBGRID_CELL_COUNT, "cells", EXACT_MATH, "8 x 8"),
        Map3DShadowProxySubgridConstant("mortonBitsPerAxis", MORTON_BITS_PER_AXIS.toLong(), "bits", EXACT_MATH, "2 to the 3rd is 8"),
        Map3DShadowProxySubgridConstant("mapDetailRadiusMeters", MAP_DETAIL_RADIUS_METERS, "m", EXACT_MATH, "Map3DScene.detailRadius, the most a body radius may be"),
        Map3DShadowProxySubgridConstant("singleBoxTriangles", SINGLE_BOX_TRIANGLES, "triangles", EXACT_MATH, "six faces of two"),
        Map3DShadowProxySubgridConstant("singleBoxIndices", SINGLE_BOX_INDICES, "indices", EXACT_MATH, "12 x 3"),
        Map3DShadowProxySubgridConstant("singleBoxVertices", SINGLE_BOX_VERTICES, "vertices", EXACT_MATH, "a box's corners, shared: depth needs no normals"),
        Map3DShadowProxySubgridConstant("steppedBoxTriangles", STEPPED_BOX_TRIANGLES, "triangles", EXACT_MATH, "two boxes"),
        Map3DShadowProxySubgridConstant("steppedBoxIndices", STEPPED_BOX_INDICES, "indices", EXACT_MATH, "24 x 3"),
        Map3DShadowProxySubgridConstant("steppedBoxVertices", STEPPED_BOX_VERTICES, "vertices", EXACT_MATH, "two boxes' corners"),
        Map3DShadowProxySubgridConstant("indicesPerTriangle", INDICES_PER_TRIANGLE, "indices", EXACT_MATH, "a triangle list"),
        Map3DShadowProxySubgridConstant("proxyVertexStrideBytes", PROXY_VERTEX_STRIDE_BYTES, "B", EXACT_MATH, "three 4-byte coordinates"),
        Map3DShadowProxySubgridConstant("indexBytes", INDEX_BYTES, "B", EXACT_MATH, "a 32-bit index"),
        Map3DShadowProxySubgridConstant("sceneVertexStrideBytes", SCENE_VERTEX_STRIDE_BYTES, "B", EXACT_MATH, "Map3DPackedVertex: 12 + 4 + 4 + 8 + 4"),
        Map3DShadowProxySubgridConstant("shadowExtentMinMeters", SHADOW_EXTENT_MIN_METERS, "m", EXACT_MATH, "Map3DSunShadow.nearest"),
        Map3DShadowProxySubgridConstant("shadowExtentMaxMeters", SHADOW_EXTENT_MAX_METERS, "m", EXACT_MATH, "Map3DSunShadow.farthest"),
        Map3DShadowProxySubgridConstant("shadowCoverPermille", SHADOW_COVER_PERMILLE, "permille", EXACT_MATH, "the square root of 2 rounded up: a square turned any way"),
        Map3DShadowProxySubgridConstant("mebibyteBytes", MEBIBYTE_BYTES, "B", EXACT_MATH, "1024 x 1024"),
        Map3DShadowProxySubgridConstant("permilleBase", PERMILLE_BASE, "permille", EXACT_MATH, "1000 permille is one"),
        Map3DShadowProxySubgridConstant("metresPerKilometre", METRES_PER_KILOMETRE, "m", EXACT_MATH, "a kilometre"),
        Map3DShadowProxySubgridConstant("secondsPerHour", SECONDS_PER_HOUR, "s", EXACT_MATH, "an hour"),
        Map3DShadowProxySubgridConstant("maxMergedRanges", MAX_MERGED_RANGES, "ranges", GAME_DEFAULT, "draws of one chunk's shadow proxies"),
        Map3DShadowProxySubgridConstant("casterReachPermille", CASTER_REACH_PERMILLE, "permille", GAME_DEFAULT, "a shadow up to twice a building's height long"),
        Map3DShadowProxySubgridConstant("residencyHysteresisMeters", RESIDENCY_HYSTERESIS_METERS, "m", GAME_DEFAULT, "one square past a radius before a segment goes"),
        Map3DShadowProxySubgridConstant("hysteresisMiB", HYSTERESIS_MIB, "MiB", GAME_DEFAULT, "below the threshold before shedding ends"),
        Map3DShadowProxySubgridConstant("dropSliceBudgetUs", DROP_SLICE_BUDGET_US, "us", GAME_DEFAULT, "buffer releases a frame"),
        Map3DShadowProxySubgridConstant("emergencyDropSliceBudgetUs", EMERGENCY_DROP_SLICE_BUDGET_US, "us", GAME_DEFAULT, "buffer releases a frame over the hard ceiling"),
        Map3DShadowProxySubgridConstant("rebuildSliceBudgetUs", REBUILD_SLICE_BUDGET_US, "us", GAME_DEFAULT, "detail replay a frame"),
        Map3DShadowProxySubgridConstant("dropFixedCostUs", DROP_FIXED_COST_US, "us", GAME_DEFAULT, "one buffer release"),
        Map3DShadowProxySubgridConstant("dropBytesPerMicrosecond", DROP_BYTES_PER_MICROSECOND, "B", GAME_DEFAULT, "released bytes a microsecond"),
        Map3DShadowProxySubgridConstant("rebuildFixedCostUs", REBUILD_FIXED_COST_US, "us", GAME_DEFAULT, "one chunk's replay set-up and upload"),
        Map3DShadowProxySubgridConstant("rebuildVerticesPerMicrosecond", REBUILD_VERTICES_PER_MICROSECOND, "vertices", GAME_DEFAULT, "replayed vertices a microsecond"),
        Map3DShadowProxySubgridConstant("prefetchLookaheadSeconds", PREFETCH_LOOKAHEAD_SECONDS, "s", GAME_DEFAULT, "how far ahead of the train is kept"),
        Map3DShadowProxySubgridConstant("frameMilliseconds", FRAME_MILLISECONDS, "ms", GAME_DEFAULT, "a frame at 60 fps, whole"),
        Map3DShadowProxySubgridConstant("sheddingBodyRadiusPermille", SHEDDING_BODY_RADIUS_PERMILLE, "permille", GAME_DEFAULT, "body radius while shedding"),
        Map3DShadowProxySubgridConstant("sheddingDetailRadiusPermille", SHEDDING_DETAIL_RADIUS_PERMILLE, "permille", GAME_DEFAULT, "detail radius while shedding"),
        Map3DShadowProxySubgridConstant("emergencyBodyRadiusPermille", EMERGENCY_BODY_RADIUS_PERMILLE, "permille", GAME_DEFAULT, "body radius in an emergency"),
        Map3DShadowProxySubgridConstant("emergencyDetailRadiusPermille", EMERGENCY_DETAIL_RADIUS_PERMILLE, "permille", GAME_DEFAULT, "detail radius in an emergency"),
        Map3DShadowProxySubgridConstant("detailSummaryBytesPerChunk", DETAIL_SUMMARY_BYTES_PER_CHUNK, "B", GAME_DEFAULT, "a dropped detail's summary: column, row, seed, counts, digest"),
        Map3DShadowProxySubgridConstant("detailSummaryBytesPerLot", DETAIL_SUMMARY_BYTES_PER_LOT, "B", GAME_DEFAULT, "and its lots' ids"),
        Map3DShadowProxySubgridConstant("lotHalfMinMeters", LOT_HALF_MIN_METERS, "m", GAME_DEFAULT, "the scenarios' smallest half footprint"),
        Map3DShadowProxySubgridConstant("lotHalfSpanMeters", LOT_HALF_SPAN_METERS, "m", GAME_DEFAULT, "the spread of half footprints"),
        Map3DShadowProxySubgridConstant("lotMinHeightMeters", LOT_MIN_HEIGHT_METERS, "m", GAME_DEFAULT, "the scenarios' lowest building"),
    )

    val DEVICE_BUDGETS: List<Map3DShadowProxySubgridDeviceBudget> = listOf(
        Map3DShadowProxySubgridDeviceBudget(Map3DShadowProxySubgridDeviceClass.GB4, bodyRadiusMeters = 600, detailRadiusMeters = 200, thresholdMiB = 260, hardCeilingMiB = 320),
        Map3DShadowProxySubgridDeviceBudget(Map3DShadowProxySubgridDeviceClass.GB6, bodyRadiusMeters = 900, detailRadiusMeters = 280, thresholdMiB = 380, hardCeilingMiB = 460),
        Map3DShadowProxySubgridDeviceBudget(Map3DShadowProxySubgridDeviceClass.GB8, bodyRadiusMeters = 1_200, detailRadiusMeters = 360, thresholdMiB = 520, hardCeilingMiB = 620),
        Map3DShadowProxySubgridDeviceBudget(Map3DShadowProxySubgridDeviceClass.GB12_PLUS, bodyRadiusMeters = 1_600, detailRadiusMeters = 480, thresholdMiB = 720, hardCeilingMiB = 860),
    )

    val BOUNDARIES: List<Map3DShadowProxySubgridBoundary> = listOf(
        Map3DShadowProxySubgridBoundary("Map3DScene.chunkSize", "Sources/GamePresentation/Map3DScene.swift", "chunkSize", "512", 512, "m"),
        Map3DShadowProxySubgridBoundary("Map3DScene.detailRadius", "Sources/GamePresentation/Map3DScene.swift", "detailRadius", "2_000", 2_000, "m"),
        Map3DShadowProxySubgridBoundary("Map3DSeeThrough.cells", "Sources/GamePresentation/Map3DSeeThrough.swift", "cells", "8", 8, "cells"),
        Map3DShadowProxySubgridBoundary("Map3DSunShadow.nearest", "Sources/GamePresentation/Map3DSunShadow.swift", "nearest", "220", 220, "m"),
        Map3DShadowProxySubgridBoundary("Map3DSunShadow.farthest", "Sources/GamePresentation/Map3DSunShadow.swift", "farthest", "1_800", 1_800, "m"),
        Map3DShadowProxySubgridBoundary("Map3DSunShadow.interval", "Sources/GamePresentation/Map3DSunShadow.swift", "interval", "0.25", 250, "ms"),
        Map3DShadowProxySubgridBoundary("Map3DSunShadow.loweredInterval", "Sources/GamePresentation/Map3DSunShadow.swift", "loweredInterval", "1.0", 1_000, "ms"),
    )

    fun budget(device: Map3DShadowProxySubgridDeviceClass): Map3DShadowProxySubgridDeviceBudget =
        DEVICE_BUDGETS.firstOrNull { it.device == device } ?: DEVICE_BUDGETS[0]

    /**
     * Twelve operating scenarios. Their buildings, triangles and fixed memory
     * are representative game values, not measurements.
     */
    val SCENARIOS: List<Map3DShadowProxySubgridScenario> = listOf(
        Map3DShadowProxySubgridScenario(
            id = "S01", slug = "taipei-main-station-gb4-follow", title = "台北車站 gb4 跟車 90 km/h 向東",
            device = Map3DShadowProxySubgridDeviceClass.GB4, originColumn = 20, originRow = 20, columns = 5, rows = 4,
            seed = 0x15760001uL, lots = 420, steppedPermille = 250, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 36, bodyTrianglesStepped = 72, detailTriangles = 160, maxHeightMeters = 96,
            startX = 10_952, startZ = 11_052, headingX = 1, headingZ = 0, speedKmh = 90, frames = 900,
            shadowExtentMeters = 520, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 150, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb4;chunks=20;lots=8400;firstChunk=6932aa278f3d58f3;shadow=cells:701/767,ranges:30,drawn:209772,exact:208872,baseline:3099276,savings:932,bodyOnlySavings:691;peakMiB=188;finalMiB=188;state=normal;transitions=0;sheddingFrames=0;loads=2;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=1;summaryBytes=0",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S02", slug = "taipei-xinyi-hover-gb6", title = "台北信義 gb6 靜止俯視超高密",
            device = Map3DShadowProxySubgridDeviceClass.GB6, originColumn = 30, originRow = 30, columns = 5, rows = 5,
            seed = 0x15760002uL, lots = 560, steppedPermille = 450, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 36, bodyTrianglesStepped = 72, detailTriangles = 180, maxHeightMeters = 200,
            startX = 16_640, startZ = 16_640, headingX = 1, headingZ = 0, speedKmh = 0, frames = 600,
            shadowExtentMeters = 900, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 220, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb6;chunks=25;lots=14000;firstChunk=d1a45612a496d882;shadow=cells:1344/1344,ranges:21,drawn:617976,exact:617976,baseline:8204328,savings:924,bodyOnlySavings:666;peakMiB=339;finalMiB=339;state=normal;transitions=0;sheddingFrames=0;loads=0;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=0",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S03", slug = "thsr-300kmh-taichung-gb6", title = "高鐵 300 km/h 台中進站 gb6",
            device = Map3DShadowProxySubgridDeviceClass.GB6, originColumn = 40, originRow = 40, columns = 11, rows = 5,
            seed = 0x15760003uL, lots = 380, steppedPermille = 300, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 36, bodyTrianglesStepped = 72, detailTriangles = 160, maxHeightMeters = 120,
            startX = 21_604, startZ = 21_760, headingX = 1, headingZ = 0, speedKmh = 300, frames = 1_800,
            shadowExtentMeters = 700, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 200, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb6;chunks=55;lots=20900;firstChunk=ea7bfcf1c3a0924d;shadow=cells:1343/1658,ranges:64,drawn:380592,exact:378396,baseline:6126312,savings:937,bodyOnlySavings:724;peakMiB=325;finalMiB=318;state=normal;transitions=0;sheddingFrames=0;loads=25;drops=37;dropUsMax=440;dropDeferred=0;rebuilds=13;rebuildUsMax=6000;rebuildDeferred=13;detailMisses=0;missesWithoutLookahead=20;summaryBytes=46560",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S04", slug = "thsr-300kmh-dense-gb4-prefetch", title = "高鐵 300 km/h 高密 gb4 前方預取",
            device = Map3DShadowProxySubgridDeviceClass.GB4, originColumn = 50, originRow = 50, columns = 9, rows = 3,
            seed = 0x15760004uL, lots = 520, steppedPermille = 350, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 36, bodyTrianglesStepped = 72, detailTriangles = 200, maxHeightMeters = 150,
            startX = 26_212, startZ = 26_368, headingX = 1, headingZ = 0, speedKmh = 300, frames = 1_500,
            shadowExtentMeters = 520, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 150, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb4;chunks=27;lots=14040;firstChunk=5230cd8ad196d169;shadow=cells:779/959,ranges:31,drawn:310932,exact:308520,baseline:5813244,savings:946,bodyOnlySavings:725;peakMiB=234;finalMiB=223;state=normal;transitions=0;sheddingFrames=0;loads=12;drops=13;dropUsMax=329;dropDeferred=0;rebuilds=3;rebuildUsMax=6000;rebuildDeferred=663;detailMisses=0;missesWithoutLookahead=8;summaryBytes=16896",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S05", slug = "tokyo-marunouchi-gb8-north", title = "東京丸之內 gb8 60 km/h 向北",
            device = Map3DShadowProxySubgridDeviceClass.GB8, originColumn = 60, originRow = 60, columns = 6, rows = 9,
            seed = 0x15760005uL, lots = 540, steppedPermille = 400, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 40, bodyTrianglesStepped = 80, detailTriangles = 190, maxHeightMeters = 180,
            startX = 32_044, startZ = 33_992, headingX = 0, headingZ = -1, speedKmh = 60, frames = 1_200,
            shadowExtentMeters = 1_100, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 300, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb8;chunks=54;lots=29160;firstChunk=78835f5656624bf0;shadow=cells:1791/1791,ranges:28,drawn:761220,exact:761220,baseline:11155800,savings:931,bodyOnlySavings:700;peakMiB=476;finalMiB=476;state=normal;transitions=0;sheddingFrames=0;loads=2;drops=3;dropUsMax=289;dropDeferred=0;rebuilds=2;rebuildUsMax=6000;rebuildDeferred=4;detailMisses=0;missesWithoutLookahead=2;summaryBytes=4384",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S06", slug = "osaka-umeda-gb12plus-south", title = "大阪梅田 gb12Plus 120 km/h 向南",
            device = Map3DShadowProxySubgridDeviceClass.GB12_PLUS, originColumn = 70, originRow = 70, columns = 8, rows = 9,
            seed = 0x15760006uL, lots = 500, steppedPermille = 400, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 40, bodyTrianglesStepped = 80, detailTriangles = 190, maxHeightMeters = 170,
            startX = 37_636, startZ = 36_964, headingX = 0, headingZ = 1, speedKmh = 120, frames = 1_200,
            shadowExtentMeters = 1_400, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 420, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb12Plus;chunks=72;lots=36000;firstChunk=159882f23de1ea32;shadow=cells:3058/3070,ranges:57,drawn:1204128,exact:1204128,baseline:17707200,savings:931,bodyOnlySavings:701;peakMiB=680;finalMiB=663;state=normal;transitions=0;sheddingFrames=0;loads=10;drops=5;dropUsMax=276;dropDeferred=0;rebuilds=4;rebuildUsMax=6000;rebuildDeferred=8;detailMisses=0;missesWithoutLookahead=10;summaryBytes=12192",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S07", slug = "hong-kong-kowloon-gb4-emergency", title = "香港九龍 gb4 外部記憶體突增緊急卸載",
            device = Map3DShadowProxySubgridDeviceClass.GB4, originColumn = 80, originRow = 80, columns = 5, rows = 5,
            seed = 0x15760007uL, lots = 600, steppedPermille = 500, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 40, bodyTrianglesStepped = 80, detailTriangles = 220, maxHeightMeters = 220,
            startX = 42_240, startZ = 42_240, headingX = 1, headingZ = 0, speedKmh = 40, frames = 1_200,
            shadowExtentMeters = 600, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 170, spikeMiB = 160, spikeFromFrame = 200, spikeUntilFrame = 520, spikePeriodFrames = 0,
            expected = "device=gb4;chunks=25;lots=15000;firstChunk=a752cab9d16e8337;shadow=cells:768/768,ranges:12,drawn:390888,exact:390888,baseline:6054960,savings:935,bodyOnlySavings:700;peakMiB=371;finalMiB=244;state=normal;transitions=2;sheddingFrames=320;loads=5;drops=2;dropUsMax=364;dropDeferred=0;rebuilds=1;rebuildUsMax=6000;rebuildDeferred=202;detailMisses=2;missesWithoutLookahead=2;summaryBytes=0",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S08", slug = "hualien-town-gb4-sparse", title = "花蓮小鎮 gb4 稀疏街廓",
            device = Map3DShadowProxySubgridDeviceClass.GB4, originColumn = 90, originRow = 90, columns = 5, rows = 3,
            seed = 0x15760008uL, lots = 90, steppedPermille = 100, emptyCellMask = 0x6DB6DB6DB6DB6DB6uL,
            bodyTrianglesSingle = 24, bodyTrianglesStepped = 48, detailTriangles = 90, maxHeightMeters = 30,
            startX = 46_692, startZ = 46_848, headingX = 1, headingZ = 0, speedKmh = 110, frames = 900,
            shadowExtentMeters = 400, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 120, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb4;chunks=15;lots=490;firstChunk=13ba80b71bc26302;shadow=cells:103/204,ranges:24,drawn:7560,exact:7560,baseline:136494,savings:944,bodyOnlySavings:751;peakMiB=122;finalMiB=121;state=normal;transitions=0;sheddingFrames=0;loads=3;drops=1;dropUsMax=124;dropDeferred=0;rebuilds=1;rebuildUsMax=470;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=312",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S09", slug = "riverside-holes-merge-gb6", title = "河岸空洞多區間合併 gb6",
            device = Map3DShadowProxySubgridDeviceClass.GB6, originColumn = 100, originRow = 100, columns = 5, rows = 5,
            seed = 0x15760009uL, lots = 420, steppedPermille = 300, emptyCellMask = 0x18581A1818581A18uL,
            bodyTrianglesSingle = 36, bodyTrianglesStepped = 72, detailTriangles = 160, maxHeightMeters = 110,
            startX = 52_480, startZ = 52_480, headingX = 1, headingZ = 0, speedKmh = 0, frames = 300,
            shadowExtentMeters = 260, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 200, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb6;chunks=25;lots=7233;firstChunk=8ef8b71a2185ff9a;shadow=cells:218/396,ranges:30,drawn:70920,exact:70272,baseline:1636044,savings:956,bodyOnlySavings:808;peakMiB=254;finalMiB=254;state=normal;transitions=0;sheddingFrames=0;loads=0;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=0",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S10", slug = "riverside-single-draw-range-gb6", title = "河岸空洞單區間對照 gb6",
            device = Map3DShadowProxySubgridDeviceClass.GB6, originColumn = 100, originRow = 100, columns = 5, rows = 5,
            seed = 0x15760009uL, lots = 420, steppedPermille = 300, emptyCellMask = 0x18581A1818581A18uL,
            bodyTrianglesSingle = 36, bodyTrianglesStepped = 72, detailTriangles = 160, maxHeightMeters = 110,
            startX = 52_480, startZ = 52_480, headingX = 1, headingZ = 0, speedKmh = 0, frames = 300,
            shadowExtentMeters = 260, rangeMode = Map3DShadowProxySubgridRangeMode.SINGLE_DRAW_RANGE,
            fixedResidentMiB = 200, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb6;chunks=25;lots=7233;firstChunk=8ef8b71a2185ff9a;shadow=cells:218/396,ranges:9,drawn:101196,exact:70272,baseline:1636044,savings:938,bodyOnlySavings:727;peakMiB=254;finalMiB=254;state=normal;transitions=0;sheddingFrames=0;loads=0;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=0",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S11", slug = "threshold-hover-hysteresis-gb6", title = "門檻邊緣週期突增遲滯防抖 gb6",
            device = Map3DShadowProxySubgridDeviceClass.GB6, originColumn = 110, originRow = 110, columns = 6, rows = 5,
            seed = 0x1576000BuL, lots = 520, steppedPermille = 400, emptyCellMask = 0x0uL,
            bodyTrianglesSingle = 40, bodyTrianglesStepped = 80, detailTriangles = 200, maxHeightMeters = 160,
            startX = 57_544, startZ = 57_600, headingX = 1, headingZ = 0, speedKmh = 30, frames = 1_500,
            shadowExtentMeters = 600, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 255, spikeMiB = 12, spikeFromFrame = 0, spikeUntilFrame = 60, spikePeriodFrames = 120,
            expected = "device=gb6;chunks=30;lots=15600;firstChunk=20cce9f4b629ebd4;shadow=cells:1160/1344,ranges:44,drawn:481284,exact:480240,baseline:8398080,savings:942,bodyOnlySavings:739;peakMiB=376;finalMiB=376;state=normal;transitions=6;sheddingFrames=3;loads=27;drops=39;dropUsMax=2699;dropDeferred=0;rebuilds=12;rebuildUsMax=6000;rebuildDeferred=1060;detailMisses=226;missesWithoutLookahead=226;summaryBytes=4224",
        ),
        Map3DShadowProxySubgridScenario(
            id = "S12", slug = "kaohsiung-harbour-gb8-west", title = "高雄港 gb8 130 km/h 向西",
            device = Map3DShadowProxySubgridDeviceClass.GB8, originColumn = 120, originRow = 120, columns = 9, rows = 5,
            seed = 0x1576000CuL, lots = 440, steppedPermille = 300, emptyCellMask = 0xFFFFFF0000000000uL,
            bodyTrianglesSingle = 36, bodyTrianglesStepped = 72, detailTriangles = 160, maxHeightMeters = 140,
            startX = 64_812, startZ = 62_564, headingX = -1, headingZ = 0, speedKmh = 130, frames = 1_200,
            shadowExtentMeters = 800, rangeMode = Map3DShadowProxySubgridRangeMode.MERGED_RANGES,
            fixedResidentMiB = 330, spikeMiB = 0, spikeFromFrame = 0, spikeUntilFrame = 0, spikePeriodFrames = 0,
            expected = "device=gb8;chunks=45;lots=12493;firstChunk=1a29c0263e9326e8;shadow=cells:1040/1118,ranges:41,drawn:343188,exact:343188,baseline:4857780,savings:929,bodyOnlySavings:688;peakMiB=408;finalMiB=407;state=normal;transitions=0;sheddingFrames=0;loads=5;drops=8;dropUsMax=193;dropDeferred=0;rebuilds=4;rebuildUsMax=5800;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=4512",
        ),
    )

    /** Sixteen standard cases, one formula each. */
    val CASES: List<Map3DShadowProxySubgridCase> = listOf(
        Map3DShadowProxySubgridCase(
            "C01", "Morton 編碼 (5, 3)", Map3DShadowProxySubgridCaseKind.MORTON_ENCODE,
            inputs = listOf(5L, 3L),
            expected = "code=27",
        ),
        Map3DShadowProxySubgridCase(
            "C02", "Morton 解碼 42", Map3DShadowProxySubgridCaseKind.MORTON_DECODE,
            inputs = listOf(42L),
            expected = "column=0;row=7",
        ),
        Map3DShadowProxySubgridCase(
            "C03", "8 x 8 雙射", Map3DShadowProxySubgridCaseKind.MORTON_BIJECTION,
            inputs = emptyList(),
            expected = "cells=64;distinct=64;roundTrip=64;rejected=3",
        ),
        Map3DShadowProxySubgridCase(
            "C04", "三單盒加兩階梯盒", Map3DShadowProxySubgridCaseKind.PROXY_BOX,
            inputs = listOf(3L, 2L),
            expected = "triangles=84;indices=252;vertices=56;bytes=1680",
        ),
        Map3DShadowProxySubgridCase(
            "C05", "一個空洞兩段", Map3DShadowProxySubgridCaseKind.RANGE_MERGE,
            inputs = listOf(0L, 36L, 0xFF3FL, 0L, 0xFFFFL, 0L),
            expected = "runs=2;ranges=2;spans=0..216,288..576;drawn=504;exact=504;waste=0",
        ),
        Map3DShadowProxySubgridCase(
            "C06", "九段併成四段", Map3DShadowProxySubgridCaseKind.RANGE_MERGE,
            inputs = listOf(0L, 36L, 0xF005555L, 0L, 0xFFFFFFFFL, 0L),
            expected = "runs=9;ranges=4;spans=0..396,432..468,504..540,864..1008;drawn=612;exact=432;waste=180",
        ),
        Map3DShadowProxySubgridCase(
            "C07", "同上單區間", Map3DShadowProxySubgridCaseKind.RANGE_MERGE,
            inputs = listOf(1L, 36L, 0xF005555L, 0L, 0xFFFFFFFFL, 0L),
            expected = "runs=9;ranges=1;spans=0..1008;drawn=1008;exact=432;waste=576",
        ),
        Map3DShadowProxySubgridCase(
            "C08", "空格橋接成一段", Map3DShadowProxySubgridCaseKind.RANGE_MERGE,
            inputs = listOf(0L, 72L, 545L, 0L, 545L, 256L),
            expected = "runs=1;ranges=1;spans=0..216;drawn=216;exact=216;waste=0",
        ),
        Map3DShadowProxySubgridCase(
            "C09", "陰影半徑夾在 220 到 1800 m", Map3DShadowProxySubgridCaseKind.EXTENT_CLAMP,
            inputs = listOf(100L, 220L, 900L, 1800L, 5000L),
            expected = "extents=220,220,900,1800,1800;cover=311,311,1273,2547,2547",
        ),
        Map3DShadowProxySubgridCase(
            "C10", "gb4 平常半徑與 64 m 遲滯", Map3DShadowProxySubgridCaseKind.RESIDENCY,
            inputs = listOf(0L, 0L, 199L, 0L, 0L, 200L, 0L, 0L, 263L, 1L, 1L, 264L, 1L, 1L, 599L, 0L, 0L, 600L, 0L, 0L, 663L, 1L, 0L, 664L, 1L, 0L),
            expected = "radii=600/200;199:body+detail,200:body,263:body+detail,264:body,599:body,600:none,663:body,664:none",
        ),
        Map3DShadowProxySubgridCase(
            "C11", "gb4 卸載中半徑", Map3DShadowProxySubgridCaseKind.RESIDENCY,
            inputs = listOf(0L, 1L, 99L, 0L, 0L, 100L, 0L, 0L, 449L, 0L, 0L, 450L, 0L, 0L, 513L, 1L, 0L, 514L, 1L, 0L),
            expected = "radii=450/100;99:body+detail,100:body,449:body,450:none,513:body,514:none",
        ),
        Map3DShadowProxySubgridCase(
            "C12", "gb4 帳本三態", Map3DShadowProxySubgridCaseKind.LEDGER,
            inputs = listOf(0L, 250L, 261L, 240L, 229L, 228L, 261L, 321L, 300L, 289L, 288L, 228L),
            expected = "states=normal,sheddingActive,sheddingActive,sheddingActive,normal,sheddingActive,emergencyShedding,emergencyShedding,emergencyShedding,sheddingActive,normal;transitions=6",
        ),
        Map3DShadowProxySubgridCase(
            "C13", "gb6 門檻邊緣不抖", Map3DShadowProxySubgridCaseKind.LEDGER,
            inputs = listOf(1L, 381L, 360L, 381L, 360L, 381L, 360L, 348L, 381L),
            expected = "states=sheddingActive,sheddingActive,sheddingActive,sheddingActive,sheddingActive,sheddingActive,normal,sheddingActive;transitions=3",
        ),
        Map3DShadowProxySubgridCase(
            "C14", "4 ms 卸載切片截斷", Map3DShadowProxySubgridCaseKind.DROP_SLICE,
            inputs = listOf(4_000L, 1_500L, 1_500L, 1_500L),
            expected = "taken=2;spentUs=3000;deferred=1",
        ),
        Map3DShadowProxySubgridCase(
            "C15", "6 ms 重建跨幀", Map3DShadowProxySubgridCaseKind.REBUILD_SLICE,
            inputs = listOf(201_600L, 30_000L),
            expected = "costs=8600,1450;frames=2;spentUs=6000,4050",
        ),
        Map3DShadowProxySubgridCase(
            "C16", "前方預測距離", Map3DShadowProxySubgridCaseKind.LOOKAHEAD,
            inputs = listOf(300L, 130L, 0L),
            expected = "lookahead=833,361,0;millimetresPerFrame=1333,577,0",
        ),
    )

    /**
     * Every [GAME_DEFAULT] value still to be measured on a device, as
     * `name = value unit (gameDefault)`; iOS's audit prints the same lines.
     */
    val PENDING_ASSUMPTIONS: List<String> = buildList {
        for (constant in CONSTANTS) {
            if (constant.kind == GAME_DEFAULT) add("${constant.name} = ${constant.value} ${constant.unit} (gameDefault)")
        }
        for (budget in DEVICE_BUDGETS) {
            val device = budget.device.rawValue
            add("$device.bodyRadiusMeters = ${budget.bodyRadiusMeters} m (gameDefault)")
            add("$device.detailRadiusMeters = ${budget.detailRadiusMeters} m (gameDefault)")
            add("$device.thresholdMiB = ${budget.thresholdMiB} MiB (gameDefault)")
            add("$device.hardCeilingMiB = ${budget.hardCeilingMiB} MiB (gameDefault)")
        }
    }

    /** What is wrong with the tables, or nothing; only the tests hand it other tables than its own. */
    fun problems(
        constants: List<Map3DShadowProxySubgridConstant> = CONSTANTS,
        deviceBudgets: List<Map3DShadowProxySubgridDeviceBudget> = DEVICE_BUDGETS,
        scenarios: List<Map3DShadowProxySubgridScenario> = SCENARIOS,
        cases: List<Map3DShadowProxySubgridCase> = CASES,
    ): List<String> {
        val found = mutableListOf<String>()
        fun require(holds: Boolean, what: String) {
            if (!holds) found.add(what)
        }
        fun ids(letter: Char, count: Int) = (1..count).map { letter + "$it".padStart(2, '0') }

        require(constants.distinctBy { it.name }.size == constants.size, "a constant is listed twice")
        require(SUBGRID_CELL_METERS * SUBGRID_CELLS_PER_SIDE == CHUNK_SIZE_METERS, "64 m squares do not tile a 512 m chunk")
        require(SUBGRID_CELLS_PER_SIDE * SUBGRID_CELLS_PER_SIDE == SUBGRID_CELL_COUNT, "the grid is not 8 x 8")
        require(1L shl MORTON_BITS_PER_AXIS == SUBGRID_CELLS_PER_SIDE, "the Morton bits do not cover a side")
        require(SINGLE_BOX_INDICES == SINGLE_BOX_TRIANGLES * INDICES_PER_TRIANGLE, "a box's indices")
        require(STEPPED_BOX_INDICES == STEPPED_BOX_TRIANGLES * INDICES_PER_TRIANGLE, "a stepped box's indices")
        require(STEPPED_BOX_TRIANGLES == SINGLE_BOX_TRIANGLES + SINGLE_BOX_TRIANGLES, "a stepped box is two boxes")
        require(STEPPED_BOX_VERTICES == SINGLE_BOX_VERTICES + SINGLE_BOX_VERTICES, "a stepped box's corners")
        val square = PERMILLE_BASE * PERMILLE_BASE
        require(
            (SHADOW_COVER_PERMILLE - 1) * (SHADOW_COVER_PERMILLE - 1) < square + square &&
                SHADOW_COVER_PERMILLE * SHADOW_COVER_PERMILLE >= square + square,
            "the cover is not the square root of 2 rounded up",
        )
        require(SHADOW_EXTENT_MIN_METERS < SHADOW_EXTENT_MAX_METERS, "the shadow extents")
        require(deviceBudgets.map { it.device } == Map3DShadowProxySubgridDeviceClass.entries, "the device order")
        for ((index, budget) in deviceBudgets.withIndex()) {
            val name = budget.device.rawValue
            require(budget.detailRadiusMeters < budget.bodyRadiusMeters, "$name: detail reaches past body")
            require(budget.bodyRadiusMeters <= MAP_DETAIL_RADIUS_METERS, "$name: body reaches past Map3DScene.detailRadius")
            require(budget.thresholdMiB > HYSTERESIS_MIB, "$name: the threshold is inside the band")
            require(budget.hardCeilingMiB - budget.thresholdMiB > HYSTERESIS_MIB, "$name: the hard ceiling is inside the band")
            if (index > 0) {
                val before = deviceBudgets[index - 1]
                require(
                    budget.bodyRadiusMeters > before.bodyRadiusMeters && budget.detailRadiusMeters > before.detailRadiusMeters &&
                        budget.thresholdMiB > before.thresholdMiB && budget.hardCeilingMiB > before.hardCeilingMiB,
                    "$name: not above ${before.device.rawValue}",
                )
            }
        }
        require(
            EMERGENCY_BODY_RADIUS_PERMILLE <= SHEDDING_BODY_RADIUS_PERMILLE && SHEDDING_BODY_RADIUS_PERMILLE <= PERMILLE_BASE,
            "the body radius does not shrink step by step",
        )
        require(
            EMERGENCY_DETAIL_RADIUS_PERMILLE <= SHEDDING_DETAIL_RADIUS_PERMILLE && SHEDDING_DETAIL_RADIUS_PERMILLE <= PERMILLE_BASE,
            "the detail radius does not shrink step by step",
        )
        require(DROP_SLICE_BUDGET_US <= EMERGENCY_DROP_SLICE_BUDGET_US, "an emergency releases less")
        require(MAX_MERGED_RANGES >= 1, "no range to draw")
        require(scenarios.map { it.id } == ids('S', 12), "the scenarios are not S01 to S12")
        require(scenarios.distinctBy { it.slug }.size == scenarios.size, "a scenario slug is used twice")
        for (scenario in scenarios) {
            require(scenario.headingX in -1..1 && scenario.headingZ in -1..1, "${scenario.id}: heading")
            require(scenario.frames > 0 && scenario.columns > 0 && scenario.rows > 0 && scenario.lots > 0, "${scenario.id}: sizes")
            require(scenario.maxHeightMeters >= LOT_MIN_HEIGHT_METERS, "${scenario.id}: height")
            require(scenario.spikeFromFrame <= scenario.spikeUntilFrame, "${scenario.id}: spike")
            require(
                scenario.bodyTrianglesSingle >= SINGLE_BOX_TRIANGLES && scenario.bodyTrianglesStepped >= STEPPED_BOX_TRIANGLES,
                "${scenario.id}: a body lighter than its proxy",
            )
        }
        require(cases.map { it.id } == ids('C', 16), "the cases are not C01 to C16")
        require(cases.map { it.kind }.toSet() == Map3DShadowProxySubgridCaseKind.entries.toSet(), "a case kind has no case")
        require(EXPECTED_DIGEST.length == DIGEST_HEX_DIGITS, "the digest is not 16 hex digits")
        return found
    }
}
