package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DCityDenseCaseKind.BATCH_SPLIT
import io.github.a91453.railwaygame.Map3DCityDenseCaseKind.CROSS_PASS_MIX
import io.github.a91453.railwaygame.Map3DCityDenseCaseKind.RING_BYTES
import io.github.a91453.railwaygame.Map3DCityDenseDeviceClass.GB12_PLUS
import io.github.a91453.railwaygame.Map3DCityDenseDeviceClass.GB4
import io.github.a91453.railwaygame.Map3DCityDenseDeviceClass.GB6
import io.github.a91453.railwaygame.Map3DCityDenseDeviceClass.GB8
import io.github.a91453.railwaygame.Map3DCityDenseLODTier.CULLED
import io.github.a91453.railwaygame.Map3DCityDenseLODTier.FAR_MASSING_BOX
import io.github.a91453.railwaygame.Map3DCityDenseLODTier.MID_SIMPLIFIED
import io.github.a91453.railwaygame.Map3DCityDenseLODTier.NEAR_DETAILED
import io.github.a91453.railwaygame.Map3DCityDenseRenderPass.OPAQUE_STRUCTURE
import io.github.a91453.railwaygame.Map3DCityDenseRenderPass.ROLLING_STOCK
import io.github.a91453.railwaygame.Map3DCityDenseRenderPass.TRANSPARENT_GLASS
import io.github.a91453.railwaygame.Map3DCityDenseValueKind.EXACT_MATH
import io.github.a91453.railwaygame.Map3DCityDenseValueKind.GAME_DEFAULT

/*
 * Decision 2072: the Android copy of iOS's decision 1512
 * (Sources/GamePresentation/Map3DCityDenseLODBatchSpec.swift), the contract for
 * the dense city blocks of the 3D map: which of four distance tiers a building is
 * drawn at (with a hysteresis band so a slow camera does not make it pop), how a
 * frame's visible instances are merged into instanced draws in three strictly
 * ordered passes, how many bytes the triple-buffered instance ring takes, and the
 * per-frame draw call, triangle and ring budget of four device memory classes.
 *
 * Rules and data only, in whole numbers: metres, bytes, instances, triangles and
 * permille, all Long because Swift's Int has 64 bits. Nothing here draws, and
 * nothing on Android reads it yet; decision 2072 says how that is to come. The
 * rules are in Map3DCityDenseLODBatchEngine. Change iOS first:
 * Map3DCityDenseLODBatchEngineTest reads the Swift files and holds these to them.
 */

/** The four distance tiers of a dense city building; [rank] is nearest first. */
internal enum class Map3DCityDenseLODTier(val rawValue: String, val rank: Int) {
    /** Roof equipment, balconies and facade detail: from 0 to under 350 m. */
    NEAR_DETAILED("nearDetailed", 0),

    /** Merged facades and a simplified roof: from 350 to under 1,100 m. */
    MID_SIMPLIFIED("midSimplified", 1),

    /** The bare massing box, its silhouette only: from 1,100 to under 2,800 m. */
    FAR_MASSING_BOX("farMassingBox", 2),

    /** Not drawn: from 2,800 m (a hero landmark from 4,200 m). */
    CULLED("culled", 3),
}

/** The three passes a frame draws, in the order of [rank]; no batch crosses them. */
internal enum class Map3DCityDenseRenderPass(val rawValue: String, val rank: Int) {
    /** Opaque buildings, ground and station structures. */
    OPAQUE_STRUCTURE("opaqueStructure", 0),

    /** Train cars and their door animation. */
    ROLLING_STOCK("rollingStock", 1),

    /** Translucent glass, glow and water reflection, drawn last. */
    TRANSPARENT_GLASS("transparentGlass", 2),
}

/** The device memory classes the frame budget is set for. */
internal enum class Map3DCityDenseDeviceClass(val rawValue: String) {
    GB4("gb4"),
    GB6("gb6"),
    GB8("gb8"),
    GB12_PLUS("gb12Plus"),
}

/** What the frame budget gate says of a frame. */
internal enum class Map3DCityDenseBudgetVerdict(val rawValue: String) {
    /** At or under every soft limit and the ring's hard limit. */
    WITHIN_BUDGET("withinBudget"),

    /** Over a soft limit, under every hard limit: bias the LOD farther. */
    THROTTLE_LOD_BIAS("throttleLodBias"),

    /** Over a hard limit: fall back to massing boxes. */
    EXCEEDED_FORCE_BOX_FALLBACK("exceededForceBoxFallback"),
}

/** The downgrade ladder, in the order it is climbed. */
internal enum class Map3DCityDenseDowngradeStep(val rawValue: String) {
    /** Opaque buildings at `midSimplified` are drawn as `farMassingBox`. */
    DEMOTE_MID_TO_FAR_MASSING("demoteMidToFarMassing"),

    /**
     * The near radius shrinks to [Map3DCityDenseLODBatchRegistry.SHRUNK_NEAR_RADIUS_METERS];
     * opaque buildings past it are drawn as `farMassingBox`.
     */
    SHRINK_NEAR_RADIUS("shrinkNearRadius"),

    /** Every opaque building still drawn is drawn as `farMassingBox`. */
    FORCE_BOX_FALLBACK("forceBoxFallback"),
}

/** Where a constant's value comes from. */
internal enum class Map3DCityDenseValueKind(val rawValue: String) {
    /** Follows from arithmetic or a data layout; no measurement moves it. */
    EXACT_MATH("exactMath"),

    /** The game's choice, not yet measured on a device's frame. */
    GAME_DEFAULT("gameDefault"),
}

/** One named constant of the contract. */
internal data class Map3DCityDenseConstant(
    val name: String,
    val value: Long,
    val unit: String,
    val kind: Map3DCityDenseValueKind,
    val note: String,
)

/** One device class's per-frame limits (all `gameDefault`). */
internal data class Map3DCityDenseDeviceBudget(
    val deviceClass: Map3DCityDenseDeviceClass,
    val maxDrawCallsSoft: Long,
    val maxDrawCallsHard: Long,
    val maxTrianglesSoft: Long,
    val maxTrianglesHard: Long,
    /** All three ring slots together, in bytes. */
    val maxInstanceRingBytesHard: Long,
)

/** A group of identical instances in view: one mesh, one material bucket, one distance from the camera. */
internal data class Map3DCityDenseInstanceGroup(
    val pass: Map3DCityDenseRenderPass,
    val meshAssetID: Long,
    /** Its pass is `materialBucketID / materialBucketPassSpan` (0 opaque, 1 rolling stock, 2 transparent). */
    val materialBucketID: Long,
    val distanceMeters: Long,
    /** The tier it was drawn at last frame; null when it just came into view. */
    val previousTier: Map3DCityDenseLODTier?,
    val isHeroLandmark: Boolean,
    val instanceCount: Long,
    /** Triangles of one instance at each drawn tier. */
    val trianglesNear: Long,
    val trianglesMid: Long,
    val trianglesFar: Long,
) {
    /** Triangles of one instance at [tier] (0 when culled). */
    fun trianglesPerInstance(tier: Map3DCityDenseLODTier): Long = when (tier) {
        NEAR_DETAILED -> trianglesNear
        MID_SIMPLIFIED -> trianglesMid
        FAR_MASSING_BOX -> trianglesFar
        CULLED -> 0
    }
}

/** A representative camera view of a dense city (or of one rule). */
internal data class Map3DCityDenseViewScenario(
    val id: String,
    val slug: String,
    val title: String,
    val deviceClass: Map3DCityDenseDeviceClass,
    /**
     * Draw calls and triangles of what this contract does not batch: terrain
     * chunks, roads, track, sky and the interface.
     */
    val fixedDrawCalls: Long,
    val fixedTriangles: Long,
    val groups: List<Map3DCityDenseInstanceGroup>,
    /** [Map3DCityDenseLODBatchEngine.summary] of its run, verbatim. */
    val expected: String,
)

/** What a standard verification case checks. */
internal enum class Map3DCityDenseCaseKind(val rawValue: String) {
    LOD_TIER("lodTier"),
    BATCH_SPLIT("batchSplit"),
    RING_BYTES("ringBytes"),
    CROSS_PASS_MIX("crossPassMix"),
    BUDGET_GATE("budgetGate"),
}

/**
 * One standard verification case. Each kind reads only its own inputs: `lodTier`
 * the distance, previous tier and hero flag; `batchSplit`, `ringBytes` and
 * `crossPassMix` one group of [instanceCount] at the distance, in [pass] with
 * [materialBucketID]; `budgetGate` the device, draw calls, triangles and ring bytes.
 */
internal data class Map3DCityDenseVerificationCase(
    val id: String,
    val title: String,
    val kind: Map3DCityDenseCaseKind,
    val distanceMeters: Long,
    val previousTier: Map3DCityDenseLODTier?,
    val isHeroLandmark: Boolean,
    val pass: Map3DCityDenseRenderPass,
    val materialBucketID: Long,
    val instanceCount: Long,
    val deviceClass: Map3DCityDenseDeviceClass,
    val drawCalls: Long,
    val triangles: Long,
    val ringBytes: Long,
    /** [Map3DCityDenseLODBatchEngine.outcome], verbatim. */
    val expected: String,
)

/** The constants, device budgets, scenarios and cases of decision 1512. */
internal object Map3DCityDenseLODBatchRegistry {
    // LOD distances (metres)
    const val NEAR_DETAILED_MAX_METERS = 350L
    const val MID_SIMPLIFIED_MAX_METERS = 1_100L
    const val FAR_MASSING_MAX_METERS = 2_800L
    const val LOD_HYSTERESIS_METERS = 35L
    const val HERO_LANDMARK_REACH_PERMILLE = 1_500L
    const val HERO_LANDMARK_CULL_METERS = 4_200L
    const val SHRUNK_NEAR_RADIUS_PERMILLE = 500L
    const val SHRUNK_NEAR_RADIUS_METERS = 175L

    // Instances and the ring (bytes)
    const val MAX_INSTANCES_PER_BATCH = 1_024L
    const val INSTANCE_STRIDE_BYTES = 64L
    const val RING_PAGE_ALIGNMENT_BYTES = 4_096L
    const val INSTANCES_PER_PAGE = 64L
    const val FULL_BATCH_BYTES = 65_536L
    const val TRIPLE_BUFFER_SLOT_COUNT = 3L

    // Conventions
    const val PERMILLE_BASE = 1_000L
    const val MATERIAL_BUCKET_PASS_SPAN = 1_000L

    val constants: List<Map3DCityDenseConstant> = listOf(
        Map3DCityDenseConstant("nearDetailedMaxMeters", NEAR_DETAILED_MAX_METERS, "m", GAME_DEFAULT, "nearDetailed ends here"),
        Map3DCityDenseConstant("midSimplifiedMaxMeters", MID_SIMPLIFIED_MAX_METERS, "m", GAME_DEFAULT, "midSimplified ends here"),
        Map3DCityDenseConstant("farMassingMaxMeters", FAR_MASSING_MAX_METERS, "m", GAME_DEFAULT, "farMassingBox ends here; culled from it"),
        Map3DCityDenseConstant("lodHysteresisMeters", LOD_HYSTERESIS_METERS, "m", GAME_DEFAULT, "a tier is kept within this of its range"),
        Map3DCityDenseConstant("heroLandmarkReachPermille", HERO_LANDMARK_REACH_PERMILLE, "permille", GAME_DEFAULT, "a hero landmark's cull distance over farMassingMaxMeters"),
        Map3DCityDenseConstant("heroLandmarkCullMeters", HERO_LANDMARK_CULL_METERS, "m", EXACT_MATH, "farMassingMaxMeters x heroLandmarkReachPermille / permilleBase"),
        Map3DCityDenseConstant("shrunkNearRadiusPermille", SHRUNK_NEAR_RADIUS_PERMILLE, "permille", GAME_DEFAULT, "the near radius after shrinkNearRadius"),
        Map3DCityDenseConstant("shrunkNearRadiusMeters", SHRUNK_NEAR_RADIUS_METERS, "m", EXACT_MATH, "nearDetailedMaxMeters x shrunkNearRadiusPermille / permilleBase"),
        Map3DCityDenseConstant("maxInstancesPerBatch", MAX_INSTANCES_PER_BATCH, "instances", GAME_DEFAULT, "a merged key past it splits"),
        Map3DCityDenseConstant("instanceStrideBytes", INSTANCE_STRIDE_BYTES, "B", EXACT_MATH, "a 4 x 4 Float32 matrix, 16 x 4 B"),
        Map3DCityDenseConstant("ringPageAlignmentBytes", RING_PAGE_ALIGNMENT_BYTES, "B", GAME_DEFAULT, "each batch starts on this boundary"),
        Map3DCityDenseConstant("instancesPerPage", INSTANCES_PER_PAGE, "instances", EXACT_MATH, "ringPageAlignmentBytes / instanceStrideBytes"),
        Map3DCityDenseConstant("fullBatchBytes", FULL_BATCH_BYTES, "B", EXACT_MATH, "maxInstancesPerBatch x instanceStrideBytes, a whole number of pages"),
        Map3DCityDenseConstant("tripleBufferSlotCount", TRIPLE_BUFFER_SLOT_COUNT, "slots", GAME_DEFAULT, "frames in flight the ring holds"),
        Map3DCityDenseConstant("permilleBase", PERMILLE_BASE, "permille", EXACT_MATH, "1000 permille is one"),
        Map3DCityDenseConstant("materialBucketPassSpan", MATERIAL_BUCKET_PASS_SPAN, "id", GAME_DEFAULT, "material bucket numbering per pass, to align with the material table"),
    )

    /** One budget per device class, smallest first (all `gameDefault`). */
    val deviceBudgets: List<Map3DCityDenseDeviceBudget> = listOf(
        Map3DCityDenseDeviceBudget(GB4, maxDrawCallsSoft = 220, maxDrawCallsHard = 300, maxTrianglesSoft = 350_000, maxTrianglesHard = 500_000, maxInstanceRingBytesHard = 4_194_304),
        Map3DCityDenseDeviceBudget(GB6, maxDrawCallsSoft = 320, maxDrawCallsHard = 420, maxTrianglesSoft = 550_000, maxTrianglesHard = 800_000, maxInstanceRingBytesHard = 6_291_456),
        Map3DCityDenseDeviceBudget(GB8, maxDrawCallsSoft = 450, maxDrawCallsHard = 600, maxTrianglesSoft = 850_000, maxTrianglesHard = 1_200_000, maxInstanceRingBytesHard = 8_388_608),
        Map3DCityDenseDeviceBudget(GB12_PLUS, maxDrawCallsSoft = 600, maxDrawCallsHard = 800, maxTrianglesSoft = 1_200_000, maxTrianglesHard = 1_800_000, maxInstanceRingBytesHard = 12_582_912),
    )

    /** The budget of [deviceClass]. */
    fun budget(deviceClass: Map3DCityDenseDeviceClass): Map3DCityDenseDeviceBudget =
        deviceBudgets.firstOrNull { it.deviceClass == deviceClass } ?: deviceBudgets[0]

    /** The pass a material bucket belongs to; null past the last pass. */
    fun pass(ofMaterialBucket: Long): Map3DCityDenseRenderPass? {
        if (ofMaterialBucket < 0) return null
        val index = ofMaterialBucket / MATERIAL_BUCKET_PASS_SPAN
        return Map3DCityDenseRenderPass.entries.firstOrNull { it.rank.toLong() == index }
    }

    /** The 12 view scenarios. */
    val scenarios: List<Map3DCityDenseViewScenario> = listOf(
        Map3DCityDenseViewScenario(
            "S01", "tokyo-shinjuku-marunouchi", "東京新宿／丸之內超高密摩天群", GB8, fixedDrawCalls = 260, fixedTriangles = 320_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 101, material = 11, at = 260, count = 24, near = 5_200, mid = 900, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 102, material = 12, at = 620, count = 70, near = 4_800, mid = 860, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 103, material = 11, at = 1_450, count = 380, near = 2_400, mid = 420, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 104, material = 13, at = 300, count = 160, near = 900, mid = 180, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 105, material = 14, at = 1_800, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(ROLLING_STOCK, mesh = 121, material = 1_001, at = 410, count = 22, near = 3_200, mid = 820, far = 40),
                group(TRANSPARENT_GLASS, mesh = 131, material = 2_001, at = 260, count = 24, near = 240, mid = 60, far = 10),
                group(TRANSPARENT_GLASS, mesh = 132, material = 2_002, at = 3_100, count = 300, near = 240, mid = 60, far = 10),
            ),
            expected = "tiers=near:208,mid:92,far:381,culled:300;batches=7;drawCalls=267;triangles=677000;frameBytes=61440;ringBytes=184320;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=267;finalTriangles=677000;finalRingBytes=184320",
        ),
        Map3DCityDenseViewScenario(
            "S02", "osaka-umeda-namba", "大阪梅田／難波高密複合樞紐", GB8, fixedDrawCalls = 250, fixedTriangles = 300_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 201, material = 21, at = 1_300, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 202, material = 22, at = 280, count = 30, near = 5_000, mid = 900, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 203, material = 23, at = 900, count = 300, near = 2_000, mid = 380, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 204, material = 24, at = 180, count = 140, near = 1_100, mid = 220, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 205, material = 25, at = 2_200, count = 900, near = 1_600, mid = 300, far = 10),
                group(ROLLING_STOCK, mesh = 221, material = 1_002, at = 260, count = 16, near = 3_200, mid = 820, far = 40),
                group(TRANSPARENT_GLASS, mesh = 231, material = 2_003, at = 280, count = 30, near = 240, mid = 60, far = 10),
            ),
            expected = "tiers=near:216,mid:300,far:901,culled:0;batches=7;drawCalls=257;triangles=785800;frameBytes=110592;ringBytes=331776;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=257;finalTriangles=785800;finalRingBytes=331776",
        ),
        Map3DCityDenseViewScenario(
            "S03", "nagoya-station-sakae", "名古屋車站與榮商圈", GB6, fixedDrawCalls = 210, fixedTriangles = 240_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 301, material = 31, at = 450, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 302, material = 32, at = 700, count = 40, near = 4_800, mid = 860, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 303, material = 33, at = 1_600, count = 400, near = 2_000, mid = 400, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 304, material = 34, at = 200, count = 120, near = 1_400, mid = 260, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 305, material = 35, at = 2_900, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(ROLLING_STOCK, mesh = 321, material = 1_003, at = 330, count = 12, near = 3_000, mid = 800, far = 40),
                group(TRANSPARENT_GLASS, mesh = 331, material = 2_004, at = 700, count = 40, near = 240, mid = 60, far = 10),
            ),
            expected = "tiers=near:132,mid:81,far:401,culled:0;batches=7;drawCalls=217;triangles=497200;frameBytes=57344;ringBytes=172032;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=217;finalTriangles=497200;finalRingBytes=172032",
        ),
        Map3DCityDenseViewScenario(
            "S04", "taipei-xinyi-main-station", "台北信義／台北車站高密街廓", GB6, fixedDrawCalls = 230, fixedTriangles = 260_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 401, material = 41, at = 2_600, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 402, material = 42, at = 520, count = 60, near = 5_200, mid = 900, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 403, material = 43, at = 150, count = 1, near = 24_000, mid = 4_800, far = 60),
                group(OPAQUE_STRUCTURE, mesh = 404, material = 44, at = 260, count = 220, near = 1_200, mid = 240, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 405, material = 45, at = 1_900, count = 1_400, near = 1_400, mid = 280, far = 10),
                group(ROLLING_STOCK, mesh = 421, material = 1_004, at = 120, count = 10, near = 3_200, mid = 820, far = 40),
                group(TRANSPARENT_GLASS, mesh = 431, material = 2_005, at = 520, count = 60, near = 240, mid = 60, far = 10),
            ),
            expected = "tiers=near:231,mid:120,far:1401,culled:0;batches=8;drawCalls=238;triangles=652000;frameBytes=126976;ringBytes=380928;rejected=0;verdict=throttleLodBias;applied=demoteMidToFarMassing,shrinkNearRadius;final=withinBudget;finalDrawCalls=238;finalTriangles=336800;finalRingBytes=380928",
        ),
        Map3DCityDenseViewScenario(
            "S05", "taichung-seventh-redevelopment", "台中七期重劃區", GB6, fixedDrawCalls = 170, fixedTriangles = 180_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 501, material = 51, at = 900, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 502, material = 52, at = 400, count = 50, near = 4_400, mid = 820, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 502, material = 52, at = 620, count = 30, near = 4_400, mid = 820, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 503, material = 53, at = 240, count = 40, near = 1_800, mid = 360, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 504, material = 52, at = 1_800, count = 160, near = 4_400, mid = 820, far = 10),
                group(ROLLING_STOCK, mesh = 521, material = 1_005, at = 1_400, count = 8, near = 2_800, mid = 760, far = 40),
                group(TRANSPARENT_GLASS, mesh = 531, material = 2_006, at = 400, count = 50, near = 240, mid = 60, far = 10),
            ),
            expected = "tiers=near:40,mid:131,far:168,culled:0;batches=6;drawCalls=176;triangles=334520;frameBytes=36864;ringBytes=110592;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=176;finalTriangles=334520;finalRingBytes=110592",
        ),
        Map3DCityDenseViewScenario(
            "S06", "hong-kong-central-yau-tsim-mong", "香港維港中環／油尖旺超高密高樓群", GB12_PLUS, fixedDrawCalls = 320, fixedTriangles = 420_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 601, material = 61, at = 900, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 602, material = 62, at = 320, count = 40, near = 5_600, mid = 980, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 603, material = 63, at = 1_200, count = 520, near = 2_600, mid = 500, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 604, material = 64, at = 700, count = 900, near = 1_800, mid = 360, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 605, material = 65, at = 240, count = 180, near = 900, mid = 200, far = 10),
                group(ROLLING_STOCK, mesh = 621, material = 1_006, at = 380, count = 16, near = 3_000, mid = 800, far = 40),
                group(TRANSPARENT_GLASS, mesh = 631, material = 2_007, at = 600, count = 40, near = 300, mid = 80, far = 10),
                group(TRANSPARENT_GLASS, mesh = 632, material = 2_008, at = 320, count = 40, near = 240, mid = 60, far = 10),
            ),
            expected = "tiers=near:260,mid:957,far:520,culled:0;batches=8;drawCalls=328;triangles=1172800;frameBytes=131072;ringBytes=393216;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=328;finalTriangles=1172800;finalRingBytes=393216",
        ),
        Map3DCityDenseViewScenario(
            "S07", "hualien-taitung-towns", "花東低密城鎮", GB4, fixedDrawCalls = 120, fixedTriangles = 90_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 701, material = 71, at = 150, count = 60, near = 700, mid = 160, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 702, material = 72, at = 600, count = 220, near = 500, mid = 120, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 703, material = 73, at = 90, count = 1, near = 8_000, mid = 1_600, far = 30),
                group(OPAQUE_STRUCTURE, mesh = 702, material = 72, at = 2_400, count = 400, near = 500, mid = 120, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 705, material = 74, at = 3_600, count = 200, near = 500, mid = 120, far = 10),
                group(ROLLING_STOCK, mesh = 721, material = 1_007, at = 140, count = 8, near = 3_000, mid = 800, far = 40),
            ),
            expected = "tiers=near:69,mid:220,far:400,culled:200;batches=5;drawCalls=125;triangles=194400;frameBytes=57344;ringBytes=172032;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=125;finalTriangles=194400;finalRingBytes=172032",
        ),
        Map3DCityDenseViewScenario(
            "S08", "hysteresis-350-crossing", "鏡頭跨 350 m 遲滯帶不抖動", GB6, fixedDrawCalls = 200, fixedTriangles = 200_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 801, material = 81, at = 384, count = 50, near = 2_000, mid = 400, far = 10, previous = NEAR_DETAILED),
                group(OPAQUE_STRUCTURE, mesh = 802, material = 81, at = 315, count = 50, near = 2_000, mid = 400, far = 10, previous = MID_SIMPLIFIED),
                group(OPAQUE_STRUCTURE, mesh = 803, material = 81, at = 385, count = 50, near = 2_000, mid = 400, far = 10, previous = NEAR_DETAILED),
                group(OPAQUE_STRUCTURE, mesh = 804, material = 81, at = 314, count = 50, near = 2_000, mid = 400, far = 10, previous = MID_SIMPLIFIED),
                group(OPAQUE_STRUCTURE, mesh = 805, material = 82, at = 1_130, count = 40, near = 1_600, mid = 300, far = 10, previous = MID_SIMPLIFIED),
                group(OPAQUE_STRUCTURE, mesh = 806, material = 83, at = 2_830, count = 100, near = 1_200, mid = 240, far = 10, previous = FAR_MASSING_BOX),
            ),
            expected = "tiers=near:100,mid:140,far:100,culled:0;batches=6;drawCalls=206;triangles=453000;frameBytes=28672;ringBytes=86016;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=206;finalTriangles=453000;finalRingBytes=86016",
        ),
        Map3DCityDenseViewScenario(
            "S09", "batch-split-over-1024", "單批超過 1,024 實例自動拆批", GB8, fixedDrawCalls = 200, fixedTriangles = 240_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 901, material = 91, at = 1_500, count = 1_025, near = 1_600, mid = 300, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 902, material = 91, at = 1_500, count = 1_024, near = 1_600, mid = 300, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 903, material = 92, at = 2_000, count = 600, near = 1_600, mid = 300, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 903, material = 92, at = 2_400, count = 500, near = 1_600, mid = 300, far = 10),
            ),
            expected = "tiers=near:0,mid:0,far:3149,culled:0;batches=5;drawCalls=205;triangles=271490;frameBytes=208896;ringBytes=626688;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=205;finalTriangles=271490;finalRingBytes=626688",
        ),
        Map3DCityDenseViewScenario(
            "S10", "hero-landmark-reach-1500-permille", "主角地標 1.5 倍延距保護", GB8, fixedDrawCalls = 180, fixedTriangles = 200_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 951, material = 95, at = 4_199, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 952, material = 95, at = 4_199, count = 1, near = 64_000, mid = 12_000, far = 400),
                group(OPAQUE_STRUCTURE, mesh = 953, material = 95, at = 4_200, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 954, material = 95, at = 4_180, count = 1, near = 64_000, mid = 12_000, far = 400, previous = CULLED, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 955, material = 96, at = 2_799, count = 200, near = 1_400, mid = 280, far = 10),
            ),
            expected = "tiers=near:0,mid:0,far:202,culled:2;batches=3;drawCalls=183;triangles=202800;frameBytes=24576;ringBytes=73728;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=183;finalTriangles=202800;finalRingBytes=73728",
        ),
        Map3DCityDenseViewScenario(
            "S11", "hong-kong-harbour-gb4-downgrade", "4 GB 裝置於維港視角觸發降級", GB4, fixedDrawCalls = 190, fixedTriangles = 160_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 1_101, material = 61, at = 900, count = 1, near = 64_000, mid = 12_000, far = 400, hero = true),
                group(OPAQUE_STRUCTURE, mesh = 1_102, material = 62, at = 320, count = 40, near = 5_600, mid = 980, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 1_103, material = 63, at = 1_200, count = 520, near = 2_600, mid = 500, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 1_104, material = 64, at = 700, count = 260, near = 1_800, mid = 360, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 1_105, material = 65, at = 240, count = 180, near = 900, mid = 200, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 1_106, material = 66, at = 120, count = 30, near = 6_000, mid = 1_200, far = 10),
                group(ROLLING_STOCK, mesh = 1_111, material = 1_006, at = 380, count = 16, near = 3_000, mid = 800, far = 40),
                group(TRANSPARENT_GLASS, mesh = 1_121, material = 2_007, at = 600, count = 40, near = 300, mid = 80, far = 10),
                group(TRANSPARENT_GLASS, mesh = 1_122, material = 2_008, at = 320, count = 40, near = 240, mid = 60, far = 10),
            ),
            expected = "tiers=near:290,mid:317,far:520,culled:0;batches=9;drawCalls=199;triangles=862400;frameBytes=94208;ringBytes=282624;rejected=0;verdict=exceededForceBoxFallback;applied=demoteMidToFarMassing,shrinkNearRadius,forceBoxFallback;final=withinBudget;finalDrawCalls=199;finalTriangles=196300;finalRingBytes=282624",
        ),
        Map3DCityDenseViewScenario(
            "S12", "cross-pass-mix-intercept", "不透明與透明區間嚴禁混批攔截", GB6, fixedDrawCalls = 200, fixedTriangles = 220_000,
            groups = listOf(
                group(OPAQUE_STRUCTURE, mesh = 1_201, material = 101, at = 300, count = 80, near = 1_500, mid = 300, far = 10),
                group(OPAQUE_STRUCTURE, mesh = 1_202, material = 2_009, at = 300, count = 80, near = 240, mid = 60, far = 10),
                group(TRANSPARENT_GLASS, mesh = 1_203, material = 2_009, at = 300, count = 80, near = 240, mid = 60, far = 10),
                group(ROLLING_STOCK, mesh = 1_204, material = 102, at = 300, count = 6, near = 3_000, mid = 800, far = 40),
            ),
            expected = "tiers=near:246,mid:0,far:0,culled:0;batches=2;drawCalls=202;triangles=359200;frameBytes=16384;ringBytes=49152;rejected=86;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=202;finalTriangles=359200;finalRingBytes=49152",
        ),
    )

    /** The 16 standard verification cases. */
    val cases: List<Map3DCityDenseVerificationCase> = listOf(
        tierCase("C01", "349 m 仍是近景精細", at = 349, expected = "tier=nearDetailed"),
        tierCase("C02", "350 m 進入中景簡化", at = 350, expected = "tier=midSimplified"),
        tierCase("C03", "2,799 m 仍是遠景量體", at = 2_799, expected = "tier=farMassingBox"),
        tierCase("C04", "2,800 m 起裁切", at = 2_800, expected = "tier=culled"),
        tierCase("C05", "原近景於 384 m 維持近景", at = 384, previous = NEAR_DETAILED, expected = "tier=nearDetailed"),
        tierCase("C06", "原近景於 385 m 換中景", at = 385, previous = NEAR_DETAILED, expected = "tier=midSimplified"),
        tierCase("C07", "原中景於 315 m 維持中景", at = 315, previous = MID_SIMPLIFIED, expected = "tier=midSimplified"),
        tierCase("C08", "主角地標 4,199 m 保持量體", at = 4_199, hero = true, expected = "tier=farMassingBox"),
        tierCase("C09", "主角地標 4,200 m 起裁切", at = 4_200, hero = true, expected = "tier=culled"),
        instanceCase("C10", "1,024 實例恰好一批", BATCH_SPLIT, material = 1, count = 1_024, expected = "batches=1;sizes=1024"),
        instanceCase("C11", "1,025 實例拆成兩批", BATCH_SPLIT, material = 1, count = 1_025, expected = "batches=2;sizes=1024,1"),
        instanceCase("C12", "1,025 實例三槽環形緩衝位元組", RING_BYTES, material = 1, count = 1_025, expected = "frameBytes=69632;ringBytes=208896"),
        instanceCase("C13", "玻璃材質送進不透明區間被攔下", CROSS_PASS_MIX, material = 2_001, count = 12, expected = "batches=0;rejectedItems=1;rejectedInstances=12"),
        gateCase("C14", "4 GB 恰在軟上限", drawCalls = 220, triangles = 350_000, ringBytes = 4_194_304, expected = "verdict=withinBudget;recommended=none"),
        gateCase("C15", "4 GB 多一個 draw call 進入節流", drawCalls = 221, triangles = 350_000, ringBytes = 0, expected = "verdict=throttleLodBias;recommended=demoteMidToFarMassing,shrinkNearRadius"),
        gateCase("C16", "4 GB 三角形超過硬上限", drawCalls = 220, triangles = 500_001, ringBytes = 0, expected = "verdict=exceededForceBoxFallback;recommended=demoteMidToFarMassing,shrinkNearRadius,forceBoxFallback"),
    )

    private fun group(
        pass: Map3DCityDenseRenderPass,
        mesh: Long,
        material: Long,
        at: Long,
        count: Long,
        near: Long,
        mid: Long,
        far: Long,
        previous: Map3DCityDenseLODTier? = null,
        hero: Boolean = false,
    ) = Map3DCityDenseInstanceGroup(pass, mesh, material, at, previous, hero, count, near, mid, far)

    private fun tierCase(
        id: String,
        title: String,
        at: Long,
        previous: Map3DCityDenseLODTier? = null,
        hero: Boolean = false,
        expected: String,
    ) = Map3DCityDenseVerificationCase(
        id, title, Map3DCityDenseCaseKind.LOD_TIER, at, previous, hero, OPAQUE_STRUCTURE,
        materialBucketID = 0, instanceCount = 0, GB4, drawCalls = 0, triangles = 0, ringBytes = 0, expected,
    )

    private fun instanceCase(id: String, title: String, kind: Map3DCityDenseCaseKind, material: Long, count: Long, expected: String) =
        Map3DCityDenseVerificationCase(
            id, title, kind, distanceMeters = 200, previousTier = null, isHeroLandmark = false, OPAQUE_STRUCTURE,
            material, count, GB4, drawCalls = 0, triangles = 0, ringBytes = 0, expected,
        )

    private fun gateCase(id: String, title: String, drawCalls: Long, triangles: Long, ringBytes: Long, expected: String) =
        Map3DCityDenseVerificationCase(
            id, title, Map3DCityDenseCaseKind.BUDGET_GATE, distanceMeters = 0, previousTier = null, isHeroLandmark = false, OPAQUE_STRUCTURE,
            materialBucketID = 0, instanceCount = 0, GB4, drawCalls, triangles, ringBytes, expected,
        )

    /**
     * What is wrong with the registry; empty when nothing is. iOS's takes no
     * tables: here a test may pass broken ones to see each fault named.
     */
    fun problems(
        constants: List<Map3DCityDenseConstant> = this.constants,
        deviceBudgets: List<Map3DCityDenseDeviceBudget> = this.deviceBudgets,
        scenarios: List<Map3DCityDenseViewScenario> = this.scenarios,
        cases: List<Map3DCityDenseVerificationCase> = this.cases,
    ): List<String> {
        val found = mutableListOf<String>()
        if (!(NEAR_DETAILED_MAX_METERS < MID_SIMPLIFIED_MAX_METERS && MID_SIMPLIFIED_MAX_METERS < FAR_MASSING_MAX_METERS)) {
            found += "LOD thresholds must increase"
        }
        val narrowest = minOf(
            NEAR_DETAILED_MAX_METERS,
            MID_SIMPLIFIED_MAX_METERS - NEAR_DETAILED_MAX_METERS,
            FAR_MASSING_MAX_METERS - MID_SIMPLIFIED_MAX_METERS,
        )
        if (!(LOD_HYSTERESIS_METERS > 0 && 2 * LOD_HYSTERESIS_METERS < narrowest)) {
            found += "hysteresis band must be positive and under half the narrowest tier"
        }
        if (HERO_LANDMARK_CULL_METERS != FAR_MASSING_MAX_METERS * HERO_LANDMARK_REACH_PERMILLE / PERMILLE_BASE) {
            found += "heroLandmarkCullMeters must be farMassingMaxMeters x heroLandmarkReachPermille / permilleBase"
        }
        if (HERO_LANDMARK_REACH_PERMILLE < PERMILLE_BASE) {
            found += "a hero landmark must not be culled sooner than other buildings"
        }
        if (SHRUNK_NEAR_RADIUS_METERS != NEAR_DETAILED_MAX_METERS * SHRUNK_NEAR_RADIUS_PERMILLE / PERMILLE_BASE) {
            found += "shrunkNearRadiusMeters must be nearDetailedMaxMeters x shrunkNearRadiusPermille / permilleBase"
        }
        if (INSTANCES_PER_PAGE * INSTANCE_STRIDE_BYTES != RING_PAGE_ALIGNMENT_BYTES) {
            found += "instancesPerPage x instanceStrideBytes must be one page"
        }
        if (FULL_BATCH_BYTES != MAX_INSTANCES_PER_BATCH * INSTANCE_STRIDE_BYTES || FULL_BATCH_BYTES % RING_PAGE_ALIGNMENT_BYTES != 0L) {
            found += "a full batch must be a whole number of pages"
        }
        if (TRIPLE_BUFFER_SLOT_COUNT < 1) found += "the ring needs a slot"
        if (constants.distinctBy { it.name }.size != constants.size) found += "a constant is listed twice"

        if (deviceBudgets.map { it.deviceClass } != Map3DCityDenseDeviceClass.entries) {
            found += "one budget per device class, in order"
        }
        for (budget in deviceBudgets) {
            if (budget.maxDrawCallsSoft > budget.maxDrawCallsHard || budget.maxTrianglesSoft > budget.maxTrianglesHard) {
                found += "${budget.deviceClass.rawValue}: a soft limit over its hard limit"
            }
        }
        for ((lower, higher) in deviceBudgets.zipWithNext()) {
            val allowsMore = lower.maxDrawCallsHard < higher.maxDrawCallsHard && lower.maxTrianglesHard < higher.maxTrianglesHard &&
                lower.maxInstanceRingBytesHard < higher.maxInstanceRingBytesHard
            if (!allowsMore) found += "${higher.deviceClass.rawValue}: must allow more than ${lower.deviceClass.rawValue}"
        }

        if (scenarios.map { it.id } != numbered("S", 12)) found += "scenarios must be S01 to S12 in order"
        if (scenarios.distinctBy { it.slug }.size != scenarios.size) found += "a scenario slug is used twice"
        for (scenario in scenarios) {
            if (scenario.groups.isEmpty()) found += "${scenario.id}: no groups"
            for (group in scenario.groups) {
                if (group.instanceCount <= 0 || group.distanceMeters < 0 || group.trianglesNear < group.trianglesMid ||
                    group.trianglesMid < group.trianglesFar || group.trianglesFar <= 0
                ) {
                    found += "${scenario.id}: mesh ${group.meshAssetID} has a bad count, distance or triangles"
                }
            }
        }
        if (cases.map { it.id } != numbered("C", 16)) found += "cases must be C01 to C16 in order"
        if (cases.map { it.kind }.toSet() != Map3DCityDenseCaseKind.entries.toSet()) found += "a case kind has no case"
        return found
    }

    /** [prefix] followed by 01, 02, … up to [count]. */
    fun numbered(prefix: String, count: Int): List<String> = (1..count).map { prefix + (if (it < 10) "0" else "") + it }
}
