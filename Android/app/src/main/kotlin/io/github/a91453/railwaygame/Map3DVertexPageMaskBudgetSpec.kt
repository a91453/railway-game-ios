package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DBudgetRegion.HONG_KONG
import io.github.a91453.railwaygame.Map3DBudgetRegion.JAPAN_CHUBU
import io.github.a91453.railwaygame.Map3DBudgetRegion.JAPAN_KANSAI
import io.github.a91453.railwaygame.Map3DBudgetRegion.JAPAN_KANTO
import io.github.a91453.railwaygame.Map3DBudgetRegion.SYNTHETIC
import io.github.a91453.railwaygame.Map3DBudgetRegion.TAIWAN
import io.github.a91453.railwaygame.Map3DBudgetSourceLevel.EXACT_MATH
import io.github.a91453.railwaygame.Map3DBudgetSourceLevel.GAME_DEFAULT
import io.github.a91453.railwaygame.Map3DBudgetSourceLevel.METAL_SPEC
import io.github.a91453.railwaygame.Map3DBuildingDrawMode.MERGED_ADAPTIVE
import io.github.a91453.railwaygame.Map3DBuildingDrawMode.PER_PAGE_UINT16
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_12GB_PLUS
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_4GB
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_6GB
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_8GB
import io.github.a91453.railwaygame.Map3DMaskChannel.COAST
import io.github.a91453.railwaygame.Map3DMaskChannel.FARMLAND
import io.github.a91453.railwaygame.Map3DMaskChannel.ROAD_OCCLUSION
import io.github.a91453.railwaygame.Map3DMaskChannel.WATER
import io.github.a91453.railwaygame.Map3DVertexLayoutID.LEGACY_FLOAT32
import io.github.a91453.railwaygame.Map3DVertexLayoutID.PACKED_QUANTIZED8

/*
 * Decision 2060: the Android copy of iOS's decision 1506
 * (Sources/GamePresentation/Map3DVertexPageMaskBudgetSpec.swift), the integer
 * reference model of how the 3D map's town buildings and ground masks are laid
 * out in GPU memory: 512-vertex pages with a six-vertex recent window,
 * 20/24-byte quantized vertices beside the 40/48-byte float32 baseline, 16- or
 * 32-bit indices, R8/RG8/RGBA8 mask textures with an exact mip chain, a 4 KiB
 * allocation alignment and a per-device budget gate.
 *
 * Pure values, no renderer, no floating point: [Map3DVertexPageMaskBudgetEngine]
 * computes every byte from these numbers. Every number is a Long because
 * Swift's Int has 64 bits (and `uint32VertexLimit` is 4,294,967,295). Change
 * iOS first: `Map3DVertexPageMaskBudgetEngineTest` reads the Swift files and
 * holds these to them.
 */

/** Where a number comes from. */
internal enum class Map3DBudgetSourceLevel(val rawValue: String) {
    /** Arithmetic: a sum of component sizes, a power of two. */
    EXACT_MATH("exactMath"),

    /** A rule of the Metal API or its pixel and vertex formats. */
    METAL_SPEC("metalSpec"),

    /** The game's own choice, not yet measured on a device. */
    GAME_DEFAULT("gameDefault"),
}

/** One named number of the decision, with its source. */
internal data class Map3DBudgetConstant(
    val id: String,
    val value: Long,
    val source: Map3DBudgetSourceLevel,
    val note: String,
)

// Vertices and indices

internal enum class Map3DVertexLayoutID(val rawValue: String) {
    /** float3 position, float3 normal, float4 colour (float2 UV). */
    LEGACY_FLOAT32("legacyFloat32"),

    /** float3 position, SNORM8x3 normal plus a flags byte, RGBA8 colour (UNORM16x2 UV). */
    PACKED_QUANTIZED8("packedQuantized8"),
}

/** The bytes of one vertex, attribute by attribute. */
internal data class Map3DVertexLayoutFormat(
    val id: Map3DVertexLayoutID,
    val positionBytes: Long,
    val normalBytes: Long,
    val colorBytes: Long,
    val uvBytes: Long,
    val source: Map3DBudgetSourceLevel,
) {
    /** Bytes per vertex, with or without the UV attribute. */
    fun stride(includesUV: Boolean): Long =
        Math.addExact(
            Math.addExact(Math.addExact(positionBytes, normalBytes), colorBytes),
            if (includesUV) uvBytes else 0L,
        )
}

internal enum class Map3DIndexWidth(val rawValue: String) {
    UINT16("uint16"),
    UINT32("uint32");

    val bytes: Long
        get() = when (this) {
            UINT16 -> Map3DVertexPageMaskBudgetRegistry.UINT16_INDEX_BYTES
            UINT32 -> Map3DVertexPageMaskBudgetRegistry.UINT32_INDEX_BYTES
        }
}

/** How a tile's building pages are drawn. */
internal enum class Map3DBuildingDrawMode(val rawValue: String) {
    /** One draw per page, page-local 16-bit indices (base vertex per draw). */
    PER_PAGE_UINT16("perPageUInt16"),

    /** One draw for every page, 16-bit indices while the vertices fit, 32-bit beyond. */
    MERGED_ADAPTIVE("mergedAdaptive"),

    /** One draw with 16-bit indices whatever the count: only to show the overflow is refused, never silently truncated. */
    MERGED_FORCED_UINT16("mergedForcedUInt16"),
}

/**
 * A tile's buildings in the budget model: independent flat-shaded quads (two
 * triangles, four vertices after the recent window) written first, then loose
 * triangles (three vertices each).
 */
internal data class Map3DBuildingMeshLoad(
    val quadCount: Long,
    val looseTriangleCount: Long,
    val includesUV: Boolean,
    val drawMode: Map3DBuildingDrawMode,
)

// Masks

internal enum class Map3DMaskChannel(val rawValue: String) {
    WATER("water"),
    FARMLAND("farmland"),
    COAST("coast"),
    ROAD_OCCLUSION("roadOcclusion"),
}

/** How many texels of the tile's mask a channel actually covers; zero is an empty channel, dropped before the format is chosen. */
internal data class Map3DMaskChannelCoverage(
    val channel: Map3DMaskChannel,
    val coveredTexels: Long,
)

internal enum class Map3DMaskTextureFormat(val rawValue: String) {
    NONE("none"),
    R8_UNORM("r8Unorm"),
    RG8_UNORM("rg8Unorm"),
    RGBA8_UNORM("rgba8Unorm");

    val bytesPerTexel: Long
        get() = when (this) {
            NONE -> 0L
            R8_UNORM -> Map3DVertexPageMaskBudgetRegistry.R8_BYTES_PER_TEXEL
            RG8_UNORM -> Map3DVertexPageMaskBudgetRegistry.RG8_BYTES_PER_TEXEL
            RGBA8_UNORM -> Map3DVertexPageMaskBudgetRegistry.RGBA8_BYTES_PER_TEXEL
        }

    /** Channels the format stores (Metal has no three-channel 8-bit format, so three masks take RGBA8 and leave one slot empty). */
    val channelSlots: Long
        get() = when (this) {
            NONE -> 0L
            R8_UNORM -> 1L
            RG8_UNORM -> 2L
            RGBA8_UNORM -> 4L
        }
}

internal enum class Map3DMaskColorSpace(val rawValue: String) {
    /** Masks are data: always linear. */
    LINEAR("linear"),

    /** Refused for masks: sampling would bend coverage by the sRGB curve. */
    SRGB("sRGB"),
}

internal enum class Map3DMaskOrientation(val rawValue: String) {
    /** Texel (0, 0) is the tile's north-west corner, rows run south, +u is east: Metal's top-left texture origin. */
    NORTH_UP_TOP_LEFT_ORIGIN("northUpTopLeftOrigin"),

    /** A bottom-left origin: refused, it would mirror the tile north-south. */
    SOUTH_UP_BOTTOM_LEFT_ORIGIN("southUpBottomLeftOrigin"),
}

/** One tile's mask texture, square. */
internal data class Map3DMaskTextureRequest(
    val edgeTexels: Long,
    val mipmapped: Boolean,
    val colorSpace: Map3DMaskColorSpace,
    val orientation: Map3DMaskOrientation,
    val channels: List<Map3DMaskChannelCoverage>,
)

// Devices and scenarios

internal enum class Map3DDeviceMemoryTierID(val rawValue: String) {
    RAM_4GB("ram4GB"),
    RAM_6GB("ram6GB"),
    RAM_8GB("ram8GB"),
    RAM_12GB_PLUS("ram12GBPlus"),
}

/** The soft and hard limits of the 3D buildings plus masks on a device with this much RAM. */
internal data class Map3DDeviceMemoryTier(
    val id: Map3DDeviceMemoryTierID,
    val name: String,
    val minimumRAMGiB: Long,
    val softLimitMiB: Long,
    val hardLimitMiB: Long,
    val source: Map3DBudgetSourceLevel,
) {
    val softLimitBytes: Long get() = Math.multiplyExact(softLimitMiB, Map3DVertexPageMaskBudgetRegistry.MEBIBYTE)
    val hardLimitBytes: Long get() = Math.multiplyExact(hardLimitMiB, Map3DVertexPageMaskBudgetRegistry.MEBIBYTE)
}

internal enum class Map3DBudgetRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN_KANTO("japanKanto"),
    JAPAN_CHUBU("japanChubu"),
    JAPAN_KANSAI("japanKansai"),
    HONG_KONG("hongKong"),
    SYNTHETIC("synthetic"),
}

/** A representative district: how many tiles stay resident and what one tile holds. The amounts are estimates (`gameDefault`), not real data. */
internal data class Map3DBudgetScenario(
    val id: String,
    val name: String,
    val region: Map3DBudgetRegion,
    val residentTiles: Long,
    val building: Map3DBuildingMeshLoad,
    val mask: Map3DMaskTextureRequest,
)

// Reference cases

internal data class Map3DVertexPageReferenceCase(
    val id: String,
    val load: Map3DBuildingMeshLoad,
    /** The canonical line after the id, character by character. */
    val expected: String,
)

internal data class Map3DMaskReferenceCase(
    val id: String,
    val request: Map3DMaskTextureRequest,
    val expected: String,
)

internal data class Map3DBudgetReferenceCase(
    val id: String,
    val scenarioID: String,
    val tier: Map3DDeviceMemoryTierID,
    val expected: String,
)

// The registry

internal object Map3DVertexPageMaskBudgetRegistry {
    const val PAGE_VERTEX_CAPACITY = 512L
    const val COMPARISON_PAGE_CAPACITY_SMALL = 256L
    const val COMPARISON_PAGE_CAPACITY_LARGE = 1024L
    const val RECENT_WINDOW = 6L
    const val UINT16_VERTEX_LIMIT = 65_535L
    const val UINT32_VERTEX_LIMIT = 4_294_967_295L
    const val UINT16_INDEX_BYTES = 2L
    const val UINT32_INDEX_BYTES = 4L
    const val VERTEX_STRIDE_ALIGNMENT = 4L
    const val ALLOCATION_ALIGNMENT_BYTES = 4096L
    const val R8_BYTES_PER_TEXEL = 1L
    const val RG8_BYTES_PER_TEXEL = 2L
    const val RGBA8_BYTES_PER_TEXEL = 4L
    const val MASK_EDGE_SMALL = 256L
    const val MASK_EDGE_MEDIUM = 512L
    const val MASK_EDGE_LARGE = 1024L
    const val MASK_MINIMUM_EDGE_AFTER_HALVING = 256L
    const val RESIDENT_RING_TRIM_NUMERATOR = 3L
    const val RESIDENT_RING_TRIM_DENOMINATOR = 4L
    const val MEBIBYTE = 1_048_576L

    val constants: List<Map3DBudgetConstant> = listOf(
        constant("pageVertexCapacity", 512, GAME_DEFAULT, "每頁頂點上限；本決策的基準頁長"),
        constant("comparisonPageCapacitySmall", 256, GAME_DEFAULT, "頁長對比用的短頁"),
        constant("comparisonPageCapacityLarge", 1024, GAME_DEFAULT, "頁長對比用的長頁"),
        constant("recentWindow", 6, GAME_DEFAULT, "去重只比對最近寫入的 6 個頂點"),
        constant("uint16VertexLimit", 65_535, METAL_SPEC, "16-bit 索引可指的頂點數；0xFFFF 是 primitive restart 值，保留不用"),
        constant("uint32VertexLimit", 4_294_967_295, METAL_SPEC, "32-bit 索引可指的頂點數；0xFFFFFFFF 保留"),
        constant("uint16IndexBytes", 2, EXACT_MATH, "UInt16 索引的位元組"),
        constant("uint32IndexBytes", 4, EXACT_MATH, "UInt32 索引的位元組"),
        constant("vertexStrideAlignment", 4, METAL_SPEC, "頂點緩衝步幅必須是 4 的倍數"),
        constant("allocationAlignmentBytes", 4096, GAME_DEFAULT, "每次配置向上對齊的位元組；裝置實際對齊待量"),
        constant("r8BytesPerTexel", 1, METAL_SPEC, "R8Unorm 每 texel 位元組"),
        constant("rg8BytesPerTexel", 2, METAL_SPEC, "RG8Unorm 每 texel 位元組"),
        constant("rgba8BytesPerTexel", 4, METAL_SPEC, "RGBA8Unorm 每 texel 位元組"),
        constant("maskEdgeSmall", 256, GAME_DEFAULT, "遮罩邊長：小"),
        constant("maskEdgeMedium", 512, GAME_DEFAULT, "遮罩邊長：中"),
        constant("maskEdgeLarge", 1024, GAME_DEFAULT, "遮罩邊長：大"),
        constant("maskMinimumEdgeAfterHalving", 256, GAME_DEFAULT, "降級減半解析度時的下限"),
        constant("residentRingTrimNumerator", 3, GAME_DEFAULT, "降級縮常駐圈：留下的分子"),
        constant("residentRingTrimDenominator", 4, GAME_DEFAULT, "降級縮常駐圈：分母"),
        constant("mebibyte", 1_048_576, EXACT_MATH, "1 MiB"),
    )

    val vertexLayouts: List<Map3DVertexLayoutFormat> = listOf(
        layout(LEGACY_FLOAT32, position = 12, normal = 12, color = 16, uv = 8, EXACT_MATH),
        layout(PACKED_QUANTIZED8, position = 12, normal = 4, color = 4, uv = 4, EXACT_MATH),
    )

    val deviceTiers: List<Map3DDeviceMemoryTier> = listOf(
        tier(RAM_4GB, "4 GB 機種", ram = 4, softMiB = 96, hardMiB = 128, GAME_DEFAULT),
        tier(RAM_6GB, "6 GB 機種", ram = 6, softMiB = 160, hardMiB = 224, GAME_DEFAULT),
        tier(RAM_8GB, "8 GB 機種", ram = 8, softMiB = 256, hardMiB = 352, GAME_DEFAULT),
        tier(RAM_12GB_PLUS, "12 GB 以上機種", ram = 12, softMiB = 384, hardMiB = 512, GAME_DEFAULT),
    )

    /**
     * Twelve districts and tiles of Taiwan, Japan and Hong Kong. The amounts are
     * the game's estimates for a near-view ring, not counts from real data.
     */
    val scenarios: List<Map3DBudgetScenario> = listOf(
        scenario("taipei-xinyi-highrise", "台北信義計畫區高密街廓", TAIWAN, tiles = 16, quads = 42_000, loose = 6_000, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 9_000), cover(ROAD_OCCLUSION, 412_000))),
        scenario("taipei-daan-midrise", "台北大安中高層街廓", TAIWAN, tiles = 16, quads = 30_000, loose = 5_000, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 4_000), cover(ROAD_OCCLUSION, 438_000))),
        scenario("taichung-7th-redevelopment", "台中七期重劃區", TAIWAN, tiles = 16, quads = 26_000, loose = 3_000, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 12_000), cover(FARMLAND, 18_000), cover(ROAD_OCCLUSION, 380_000))),
        scenario("huadong-rift-farmland", "花東縱谷農田平原磚", TAIWAN, tiles = 36, quads = 1_500, loose = 400, uv = false, draw = PER_PAGE_UINT16, edge = 512, mip = true, channels = listOf(cover(WATER, 21_000), cover(FARMLAND, 168_000))),
        scenario("osaka-umeda", "大阪梅田", JAPAN_KANSAI, tiles = 16, quads = 45_000, loose = 6_500, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 15_000), cover(ROAD_OCCLUSION, 455_000))),
        scenario("osaka-namba", "大阪難波", JAPAN_KANSAI, tiles = 16, quads = 38_000, loose = 5_200, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 7_000), cover(ROAD_OCCLUSION, 470_000))),
        scenario("tokyo-shinjuku", "東京新宿", JAPAN_KANTO, tiles = 20, quads = 52_000, loose = 7_000, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 3_000), cover(ROAD_OCCLUSION, 501_000))),
        scenario("tokyo-marunouchi", "東京丸之內", JAPAN_KANTO, tiles = 16, quads = 40_000, loose = 5_000, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 52_000), cover(ROAD_OCCLUSION, 430_000))),
        scenario("nagoya-sakae", "名古屋榮", JAPAN_CHUBU, tiles = 16, quads = 28_000, loose = 4_000, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 2_000), cover(ROAD_OCCLUSION, 460_000))),
        scenario("hongkong-victoria-harbour", "香港維港海岸高樓磚", HONG_KONG, tiles = 20, quads = 50_000, loose = 6_000, uv = true, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 380_000), cover(COAST, 26_000), cover(ROAD_OCCLUSION, 300_000))),
        scenario("open-sea-empty", "全空外海磚", SYNTHETIC, tiles = 25, quads = 0, loose = 0, uv = false, draw = PER_PAGE_UINT16, edge = 1024, mip = true, channels = listOf(cover(WATER, 0), cover(COAST, 0))),
        scenario("tokyo-nishi-shinjuku-megablock", "西新宿超高頂點合併磚（強制 32-bit 索引）", JAPAN_KANTO, tiles = 36, quads = 24_000, loose = 2_000, uv = true, draw = MERGED_ADAPTIVE, edge = 256, mip = false, channels = listOf(cover(ROAD_OCCLUSION, 32_000))),
    )

    val vertexCases: List<Map3DVertexPageReferenceCase> = listOf(
        vertexCase("vp-01-page-511", quads = 127, loose = 1, uv = false, draw = PER_PAGE_UINT16, expected = "vertices=511 pages=1 index=uint16 draws=1 vertexBytes=10220 indexBytes=1530 alignedBytes=16384 legacyBytes=23500 savedPermille=500"),
        vertexCase("vp-02-page-512", quads = 128, loose = 0, uv = false, draw = PER_PAGE_UINT16, expected = "vertices=512 pages=1 index=uint16 draws=1 vertexBytes=10240 indexBytes=1536 alignedBytes=16384 legacyBytes=23552 savedPermille=500"),
        vertexCase("vp-03-page-513", quads = 126, loose = 3, uv = false, draw = PER_PAGE_UINT16, expected = "vertices=513 pages=2 index=uint16 draws=2 vertexBytes=10260 indexBytes=1530 alignedBytes=16384 legacyBytes=23580 savedPermille=500"),
        vertexCase("vp-04-merged-65535-uint16", quads = 16_383, loose = 1, uv = false, draw = MERGED_ADAPTIVE, expected = "vertices=65535 pages=128 index=uint16 draws=1 vertexBytes=1310700 indexBytes=196602 alignedBytes=1507328 legacyBytes=3014604 savedPermille=500"),
        vertexCase("vp-05-merged-65536-uint32", quads = 16_384, loose = 0, uv = false, draw = MERGED_ADAPTIVE, expected = "vertices=65536 pages=128 index=uint32 draws=1 vertexBytes=1310720 indexBytes=393216 alignedBytes=1703936 legacyBytes=3014656 savedPermille=434"),
        vertexCase("vp-06-uv-24b-per-page", quads = 1_000, loose = 200, uv = true, draw = PER_PAGE_UINT16, expected = "vertices=4600 pages=9 index=uint16 draws=9 vertexBytes=110400 indexBytes=13200 alignedBytes=126976 legacyBytes=247200 savedPermille=500"),
    )

    val maskCases: List<Map3DMaskReferenceCase> = listOf(
        maskCase("mk-01-r8-1024", edge = 1024, mip = false, channels = listOf(cover(WATER, 120_000)), expected = "format=r8Unorm mipLevels=1 rawBytes=1048576 alignedBytes=1048576 emptyDropped=0 wastedSlots=0 savedBytes=0"),
        maskCase("mk-02-rg8-1024", edge = 1024, mip = false, channels = listOf(cover(WATER, 120_000), cover(FARMLAND, 300_000)), expected = "format=rg8Unorm mipLevels=1 rawBytes=2097152 alignedBytes=2097152 emptyDropped=0 wastedSlots=0 savedBytes=0"),
        maskCase("mk-03-rgba8-1024", edge = 1024, mip = false, channels = listOf(cover(WATER, 120_000), cover(FARMLAND, 300_000), cover(COAST, 30_000), cover(ROAD_OCCLUSION, 200_000)), expected = "format=rgba8Unorm mipLevels=1 rawBytes=4194304 alignedBytes=4194304 emptyDropped=0 wastedSlots=0 savedBytes=0"),
        maskCase("mk-04-rgba8-1024-mip-three", edge = 1024, mip = true, channels = listOf(cover(WATER, 380_000), cover(COAST, 26_000), cover(ROAD_OCCLUSION, 300_000)), expected = "format=rgba8Unorm mipLevels=11 rawBytes=5592404 alignedBytes=5595136 emptyDropped=0 wastedSlots=1 savedBytes=0"),
        maskCase("mk-05-rg8-512-mip-empty-dropped", edge = 512, mip = true, channels = listOf(cover(WATER, 21_000), cover(FARMLAND, 168_000), cover(COAST, 0)), expected = "format=rg8Unorm mipLevels=10 rawBytes=699050 alignedBytes=700416 emptyDropped=1 wastedSlots=0 savedBytes=700416"),
        maskCase("mk-06-empty-256", edge = 256, mip = false, channels = listOf(cover(WATER, 0), cover(FARMLAND, 0)), expected = "format=none mipLevels=0 rawBytes=0 alignedBytes=0 emptyDropped=2 wastedSlots=0 savedBytes=131072"),
    )

    val budgetCases: List<Map3DBudgetReferenceCase> = listOf(
        budgetCase("bg-01-victoria-harbour-4gb", scenario = "hongkong-victoria-harbour", tier = RAM_4GB, expected = "total=229376000 status=exceeded actions=dropMaskMipmaps,halveMaskResolution,trimResidentRing projected=103833600 projectedStatus=pressureWarning"),
        budgetCase("bg-02-daan-4gb", scenario = "taipei-daan-midrise", tier = RAM_4GB, expected = "total=102957056 status=pressureWarning actions=dropMaskMipmaps projected=91750400 projectedStatus=withinBudget"),
        budgetCase("bg-03-shinjuku-8gb", scenario = "tokyo-shinjuku", tier = RAM_8GB, expected = "total=179240960 status=withinBudget actions=none projected=179240960 projectedStatus=withinBudget"),
        budgetCase("bg-04-megablock-4gb", scenario = "tokyo-nishi-shinjuku-megablock", tier = RAM_4GB, expected = "total=112214016 status=pressureWarning actions=switchToPerPageUInt16,trimResidentRing projected=76087296 projectedStatus=withinBudget"),
    )

    // Lookups

    fun layout(id: Map3DVertexLayoutID): Map3DVertexLayoutFormat? = vertexLayouts.firstOrNull { it.id == id }

    fun tier(id: Map3DDeviceMemoryTierID): Map3DDeviceMemoryTier? = deviceTiers.firstOrNull { it.id == id }

    fun scenario(id: String): Map3DBudgetScenario? = scenarios.firstOrNull { it.id == id }

    fun constant(id: String): Map3DBudgetConstant? = constants.firstOrNull { it.id == id }

    /** The edges a mask may have, small to large. */
    val maskEdges: List<Long> get() = listOf(MASK_EDGE_SMALL, MASK_EDGE_MEDIUM, MASK_EDGE_LARGE)

    // Row builders

    private fun constant(id: String, value: Long, source: Map3DBudgetSourceLevel, note: String) =
        Map3DBudgetConstant(id = id, value = value, source = source, note = note)

    private fun layout(
        id: Map3DVertexLayoutID,
        position: Long,
        normal: Long,
        color: Long,
        uv: Long,
        source: Map3DBudgetSourceLevel,
    ) = Map3DVertexLayoutFormat(
        id = id,
        positionBytes = position,
        normalBytes = normal,
        colorBytes = color,
        uvBytes = uv,
        source = source,
    )

    private fun tier(
        id: Map3DDeviceMemoryTierID,
        name: String,
        ram: Long,
        softMiB: Long,
        hardMiB: Long,
        source: Map3DBudgetSourceLevel,
    ) = Map3DDeviceMemoryTier(
        id = id,
        name = name,
        minimumRAMGiB = ram,
        softLimitMiB = softMiB,
        hardLimitMiB = hardMiB,
        source = source,
    )

    private fun cover(channel: Map3DMaskChannel, texels: Long) =
        Map3DMaskChannelCoverage(channel = channel, coveredTexels = texels)

    private fun mask(edge: Long, mip: Boolean, channels: List<Map3DMaskChannelCoverage>) =
        Map3DMaskTextureRequest(
            edgeTexels = edge,
            mipmapped = mip,
            colorSpace = Map3DMaskColorSpace.LINEAR,
            orientation = Map3DMaskOrientation.NORTH_UP_TOP_LEFT_ORIGIN,
            channels = channels,
        )

    private fun scenario(
        id: String,
        name: String,
        region: Map3DBudgetRegion,
        tiles: Long,
        quads: Long,
        loose: Long,
        uv: Boolean,
        draw: Map3DBuildingDrawMode,
        edge: Long,
        mip: Boolean,
        channels: List<Map3DMaskChannelCoverage>,
    ) = Map3DBudgetScenario(
        id = id,
        name = name,
        region = region,
        residentTiles = tiles,
        building = Map3DBuildingMeshLoad(
            quadCount = quads,
            looseTriangleCount = loose,
            includesUV = uv,
            drawMode = draw,
        ),
        mask = mask(edge = edge, mip = mip, channels = channels),
    )

    private fun vertexCase(
        id: String,
        quads: Long,
        loose: Long,
        uv: Boolean,
        draw: Map3DBuildingDrawMode,
        expected: String,
    ) = Map3DVertexPageReferenceCase(
        id = id,
        load = Map3DBuildingMeshLoad(
            quadCount = quads,
            looseTriangleCount = loose,
            includesUV = uv,
            drawMode = draw,
        ),
        expected = expected,
    )

    private fun maskCase(
        id: String,
        edge: Long,
        mip: Boolean,
        channels: List<Map3DMaskChannelCoverage>,
        expected: String,
    ) = Map3DMaskReferenceCase(
        id = id,
        request = mask(edge = edge, mip = mip, channels = channels),
        expected = expected,
    )

    private fun budgetCase(
        id: String,
        scenario: String,
        tier: Map3DDeviceMemoryTierID,
        expected: String,
    ) = Map3DBudgetReferenceCase(
        id = id,
        scenarioID = scenario,
        tier = tier,
        expected = expected,
    )
}
