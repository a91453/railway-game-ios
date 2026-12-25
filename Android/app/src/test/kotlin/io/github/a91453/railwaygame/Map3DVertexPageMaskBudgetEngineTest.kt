package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DBudgetDowngradeAction.DROP_MASK_MIPMAPS
import io.github.a91453.railwaygame.Map3DBudgetDowngradeAction.HALVE_MASK_RESOLUTION
import io.github.a91453.railwaygame.Map3DBudgetDowngradeAction.SWITCH_TO_PER_PAGE_UINT16
import io.github.a91453.railwaygame.Map3DBudgetDowngradeAction.TRIM_RESIDENT_RING
import io.github.a91453.railwaygame.Map3DBudgetGateStatus.EXCEEDED
import io.github.a91453.railwaygame.Map3DBudgetGateStatus.PRESSURE_WARNING
import io.github.a91453.railwaygame.Map3DBudgetGateStatus.WITHIN_BUDGET
import io.github.a91453.railwaygame.Map3DBudgetRegion.HONG_KONG
import io.github.a91453.railwaygame.Map3DBudgetRegion.JAPAN_CHUBU
import io.github.a91453.railwaygame.Map3DBudgetRegion.JAPAN_KANSAI
import io.github.a91453.railwaygame.Map3DBudgetRegion.JAPAN_KANTO
import io.github.a91453.railwaygame.Map3DBudgetRegion.TAIWAN
import io.github.a91453.railwaygame.Map3DBudgetSourceLevel.GAME_DEFAULT
import io.github.a91453.railwaygame.Map3DBudgetSourceLevel.METAL_SPEC
import io.github.a91453.railwaygame.Map3DBuildingDrawMode.MERGED_ADAPTIVE
import io.github.a91453.railwaygame.Map3DBuildingDrawMode.MERGED_FORCED_UINT16
import io.github.a91453.railwaygame.Map3DBuildingDrawMode.PER_PAGE_UINT16
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_12GB_PLUS
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_4GB
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_6GB
import io.github.a91453.railwaygame.Map3DDeviceMemoryTierID.RAM_8GB
import io.github.a91453.railwaygame.Map3DIndexWidth.UINT16
import io.github.a91453.railwaygame.Map3DIndexWidth.UINT32
import io.github.a91453.railwaygame.Map3DMaskChannel.COAST
import io.github.a91453.railwaygame.Map3DMaskChannel.FARMLAND
import io.github.a91453.railwaygame.Map3DMaskChannel.ROAD_OCCLUSION
import io.github.a91453.railwaygame.Map3DMaskChannel.WATER
import io.github.a91453.railwaygame.Map3DMaskColorSpace.LINEAR
import io.github.a91453.railwaygame.Map3DMaskColorSpace.SRGB
import io.github.a91453.railwaygame.Map3DMaskOrientation.NORTH_UP_TOP_LEFT_ORIGIN
import io.github.a91453.railwaygame.Map3DMaskOrientation.SOUTH_UP_BOTTOM_LEFT_ORIGIN
import io.github.a91453.railwaygame.Map3DMaskTextureFormat.NONE
import io.github.a91453.railwaygame.Map3DMaskTextureFormat.R8_UNORM
import io.github.a91453.railwaygame.Map3DMaskTextureFormat.RG8_UNORM
import io.github.a91453.railwaygame.Map3DMaskTextureFormat.RGBA8_UNORM
import io.github.a91453.railwaygame.Map3DVertexLayoutID.LEGACY_FLOAT32
import io.github.a91453.railwaygame.Map3DVertexLayoutID.PACKED_QUANTIZED8
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import kotlin.math.abs
import kotlin.math.max
import io.github.a91453.railwaygame.Map3DVertexPageMaskBudgetEngine as Engine
import io.github.a91453.railwaygame.Map3DVertexPageMaskBudgetError as Failure
import io.github.a91453.railwaygame.Map3DVertexPageMaskBudgetRegistry as Registry

/**
 * Decision 2060: Android's 1:1 port of iOS's decision 1506
 * (`Map3DVertexPageMaskBudgetSpec.swift` and `...Engine.swift`).
 *
 * First all 23 iOS tests by their names with identical numbers, then Android
 * edge-case, 64-bit overflow and mutation-hardening tests, then 120,000 random
 * and boundary questions locked against the compiled Swift 6.4.4 engine, and
 * finally direct source-level anti-drift checks reading the Swift files,
 * decision 1506 and the Python audit script.
 */
class Map3DVertexPageMaskBudgetEngineTest {
    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val specSwift: String by lazy { repository("Sources/GamePresentation/Map3DVertexPageMaskBudgetSpec.swift") }
    private val engineSwift: String by lazy { repository("Sources/GamePresentation/Map3DVertexPageMaskBudgetEngine.swift") }

    // region Helpers

    private fun key(
        x: Int,
        y: Int,
        z: Int,
        normal: Triple<Byte, Byte, Byte> = Triple(0, 0, 127),
        rgba: UInt = 0xFF80_8080u,
        material: UShort = 0u,
    ) = Map3DPackedVertexKey(
        xMillimetres = x,
        yMillimetres = y,
        zMillimetres = z,
        normalX = normal.first,
        normalY = normal.second,
        normalZ = normal.third,
        rgba = rgba,
        material = material,
    )

    private fun triangle(a: Map3DPackedVertexKey, b: Map3DPackedVertexKey, c: Map3DPackedVertexKey) =
        Map3DPackedTriangle(a = a, b = b, c = c)

    /** `quads` independent quads (two triangles each) and then `loose` triangles, every one at its own place. */
    private fun stream(quads: Int, loose: Int): List<Map3DPackedTriangle> {
        val triangles = ArrayList<Map3DPackedTriangle>(quads * 2 + loose)
        for (index in 0 until quads) {
            val x = index * 10_000
            val a = key(x, 0, 0)
            val b = key(x + 1_000, 0, 0)
            val c = key(x + 1_000, 1_000, 0)
            val d = key(x, 1_000, 0)
            triangles.add(triangle(a, b, c))
            triangles.add(triangle(a, c, d))
        }
        for (index in 0 until loose) {
            val x = index * 10_000
            triangles.add(triangle(key(x, 50_000, 0), key(x + 1_000, 50_000, 0), key(x, 51_000, 0)))
        }
        return triangles
    }

    private fun packer(capacity: Long = Registry.PAGE_VERTEX_CAPACITY, recentWindow: Long = Registry.RECENT_WINDOW) =
        Map3DVertexPagePacker(pageCapacity = capacity, recentWindow = recentWindow)

    private fun load(
        quads: Long,
        loose: Long = 0L,
        uv: Boolean = false,
        draw: Map3DBuildingDrawMode = PER_PAGE_UINT16,
    ) = Map3DBuildingMeshLoad(quadCount = quads, looseTriangleCount = loose, includesUV = uv, drawMode = draw)

    private fun mask(
        edge: Long = 1024L,
        mip: Boolean = false,
        colorSpace: Map3DMaskColorSpace = LINEAR,
        orientation: Map3DMaskOrientation = NORTH_UP_TOP_LEFT_ORIGIN,
        channels: List<Pair<Map3DMaskChannel, Long>>,
    ) = Map3DMaskTextureRequest(
        edgeTexels = edge,
        mipmapped = mip,
        colorSpace = colorSpace,
        orientation = orientation,
        channels = channels.map { (channel, covered) -> Map3DMaskChannelCoverage(channel, covered) },
    )

    private fun expectError(expected: Failure, body: () -> Unit) {
        val thrown = assertThrows(Map3DVertexPageMaskBudgetException::class.java) { body() }
        assertEquals(expected, thrown.error)
    }

    // endregion

    // region iOS's 23 tests (same names, same numbers)

    @Test
    fun constantsAreUniqueAndMatchTheirStaticLets() {
        val ids = Registry.constants.map { it.id }
        assertEquals("a constant appears twice", ids.toSet().size, ids.size)
        val lets: Map<String, Long> = mapOf(
            "pageVertexCapacity" to Registry.PAGE_VERTEX_CAPACITY,
            "comparisonPageCapacitySmall" to Registry.COMPARISON_PAGE_CAPACITY_SMALL,
            "comparisonPageCapacityLarge" to Registry.COMPARISON_PAGE_CAPACITY_LARGE,
            "recentWindow" to Registry.RECENT_WINDOW,
            "uint16VertexLimit" to Registry.UINT16_VERTEX_LIMIT,
            "uint32VertexLimit" to Registry.UINT32_VERTEX_LIMIT,
            "uint16IndexBytes" to Registry.UINT16_INDEX_BYTES,
            "uint32IndexBytes" to Registry.UINT32_INDEX_BYTES,
            "vertexStrideAlignment" to Registry.VERTEX_STRIDE_ALIGNMENT,
            "allocationAlignmentBytes" to Registry.ALLOCATION_ALIGNMENT_BYTES,
            "r8BytesPerTexel" to Registry.R8_BYTES_PER_TEXEL,
            "rg8BytesPerTexel" to Registry.RG8_BYTES_PER_TEXEL,
            "rgba8BytesPerTexel" to Registry.RGBA8_BYTES_PER_TEXEL,
            "maskEdgeSmall" to Registry.MASK_EDGE_SMALL,
            "maskEdgeMedium" to Registry.MASK_EDGE_MEDIUM,
            "maskEdgeLarge" to Registry.MASK_EDGE_LARGE,
            "maskMinimumEdgeAfterHalving" to Registry.MASK_MINIMUM_EDGE_AFTER_HALVING,
            "residentRingTrimNumerator" to Registry.RESIDENT_RING_TRIM_NUMERATOR,
            "residentRingTrimDenominator" to Registry.RESIDENT_RING_TRIM_DENOMINATOR,
            "mebibyte" to Registry.MEBIBYTE,
        )
        assertEquals(lets.keys, ids.toSet())
        for (constant in Registry.constants) {
            assertEquals(constant.id, lets[constant.id], constant.value)
            assertFalse(constant.id, constant.note.isEmpty())
        }
        assertEquals(512L, Registry.PAGE_VERTEX_CAPACITY)
        assertEquals(6L, Registry.RECENT_WINDOW)
        assertEquals(65_535L, Registry.UINT16_VERTEX_LIMIT)
        assertEquals(4096L, Registry.ALLOCATION_ALIGNMENT_BYTES)
        for (id in listOf("pageVertexCapacity", "recentWindow", "allocationAlignmentBytes", "maskMinimumEdgeAfterHalving")) {
            assertEquals(id, GAME_DEFAULT, Registry.constant(id)!!.source)
        }
        assertEquals(METAL_SPEC, Registry.constant("uint16VertexLimit")!!.source)
        assertNull(Registry.constant("missing"))
    }

    @Test
    fun vertexLayoutStrides() {
        assertEquals(Map3DVertexLayoutID.entries, Registry.vertexLayouts.map { it.id })
        val legacy = Registry.layout(LEGACY_FLOAT32)!!
        val packed = Registry.layout(PACKED_QUANTIZED8)!!
        assertEquals(40L, legacy.stride(includesUV = false))
        assertEquals(48L, legacy.stride(includesUV = true))
        assertEquals(20L, packed.stride(includesUV = false))
        assertEquals(24L, packed.stride(includesUV = true))
        assertEquals("positions stay full float32 metres", 12L, packed.positionBytes)
        assertEquals("SNORM8x3 plus a flags byte", 4L, packed.normalBytes)
        for (layout in Registry.vertexLayouts) {
            for (uv in listOf(false, true)) {
                assertEquals("${layout.id} uv $uv", 0L, layout.stride(uv) % Registry.VERTEX_STRIDE_ALIGNMENT)
            }
        }
    }

    @Test
    fun deviceTiersAscendAndAreGameDefaults() {
        assertEquals(Map3DDeviceMemoryTierID.entries, Registry.deviceTiers.map { it.id })
        assertEquals(listOf(4L, 6L, 8L, 12L), Registry.deviceTiers.map { it.minimumRAMGiB })
        var previous: Map3DDeviceMemoryTier? = null
        for (tier in Registry.deviceTiers) {
            assertTrue("${tier.id}", tier.softLimitBytes < tier.hardLimitBytes)
            assertEquals(tier.softLimitMiB * 1_048_576L, tier.softLimitBytes)
            assertEquals(tier.hardLimitMiB * 1_048_576L, tier.hardLimitBytes)
            assertEquals(GAME_DEFAULT, tier.source)
            if (previous != null) {
                assertTrue(tier.hardLimitBytes > previous.hardLimitBytes)
                assertTrue(tier.softLimitBytes > previous.softLimitBytes)
            }
            previous = tier
        }
    }

    @Test
    fun twelveScenariosCoverTheRegionsAndEdgeCases() {
        val scenarios = Registry.scenarios
        assertEquals(12, scenarios.size)
        assertEquals(12, scenarios.map { it.id }.toSet().size)
        val regions = scenarios.groupingBy { it.region }.eachCount()
        assertTrue((regions[TAIWAN] ?: 0) >= 3)
        assertTrue((regions[JAPAN_KANSAI] ?: 0) >= 2)
        assertTrue((regions[JAPAN_KANTO] ?: 0) >= 2)
        assertTrue((regions[JAPAN_CHUBU] ?: 0) >= 1)
        assertTrue((regions[HONG_KONG] ?: 0) >= 1)
        for (scenario in scenarios) {
            assertNotNull(scenario.id, Engine.evaluateBuilding(scenario.building))
            assertNotNull(scenario.id, Engine.evaluateMask(scenario.mask))
            assertNotEquals(scenario.id, MERGED_FORCED_UINT16, scenario.building.drawMode)
        }
        val empty = Registry.scenario("open-sea-empty")!!
        assertEquals(NONE, Engine.evaluateMask(empty.mask).format)
        assertEquals(0L, Engine.evaluateBuilding(empty.building).alignedBytes)
        val mega = Registry.scenario("tokyo-nishi-shinjuku-megablock")!!
        assertEquals(UINT32, Engine.evaluateBuilding(mega.building).indexWidth)
        assertEquals(16, Registry.vertexCases.size + Registry.maskCases.size + Registry.budgetCases.size)
    }

    @Test
    fun pageCountJumpsAt513() {
        assertEquals(1L, Engine.pageCount(511))
        assertEquals(1L, Engine.pageCount(512))
        assertEquals(2L, Engine.pageCount(513))
        assertEquals(0L, Engine.pageCount(0))
        // 127 quads + 1 triangle = 511, 128 quads = 512, 126 quads + 3 triangles = 513.
        assertEquals(1L, Engine.evaluateBuilding(load(quads = 127, loose = 1)).pageCount)
        assertEquals(1L, Engine.evaluateBuilding(load(quads = 128)).pageCount)
        assertEquals(2L, Engine.evaluateBuilding(load(quads = 126, loose = 3)).pageCount)
        assertEquals(511L, Engine.evaluateBuilding(load(quads = 127, loose = 1)).vertexCount)
        assertEquals(513L, Engine.evaluateBuilding(load(quads = 126, loose = 3)).vertexCount)
    }

    @Test
    fun packerMatchesTheBudgetModel() {
        val p = packer()
        for ((quads, loose) in listOf(127 to 1, 128 to 0, 126 to 3, 300 to 50, 1_000 to 200, 0 to 171, 0 to 170, 5 to 0)) {
            val result = p.pack(stream(quads, loose))
            val model = Engine.evaluateBuilding(load(quads.toLong(), loose.toLong()))
            assertEquals("$quads+$loose", model.pageCount, result.pages.size.toLong())
            assertEquals("$quads+$loose", model.vertexCount, result.vertexCount)
            assertEquals("$quads+$loose", model.indexCount, result.indexCount)
            assertEquals("$quads+$loose", model.windowDedupSavedVertices, result.windowHits)
            assertEquals(0L, result.hardEdgeRejections)
            assertEquals(0L, result.seamReemits)
            for (page in result.pages) {
                assertTrue(page.vertices.size.toLong() <= Registry.PAGE_VERTEX_CAPACITY)
                assertEquals("a triangle split across pages", 0, page.indices.size % 3)
                assertTrue(page.indices.all { it.toInt() < page.vertices.size })
            }
        }
    }

    @Test
    fun pageLengthComparison() {
        val xinyi = Registry.scenario("taipei-xinyi-highrise")!!.building
        val pages = listOf(
            Registry.COMPARISON_PAGE_CAPACITY_SMALL,
            Registry.PAGE_VERTEX_CAPACITY,
            Registry.COMPARISON_PAGE_CAPACITY_LARGE,
        ).map { Engine.packedPageCount(xinyi.quadCount, xinyi.looseTriangleCount, pageCapacity = it) }
        assertEquals(listOf(727L, 364L, 182L), pages)
        expectError(Failure.InvalidPageCapacity(510)) { Engine.packedPageCount(1, 0, pageCapacity = 510) }
        expectError(Failure.InvalidPageCapacity(65_536)) { Map3DVertexPagePacker(pageCapacity = 65_536) }
    }

    @Test
    fun windowComparesOnlyTheLastSixVertices() {
        val v = List(8) { key(it * 1_000, 0, 0) }
        val reused = packer().pack(listOf(triangle(v[0], v[1], v[2]), triangle(v[3], v[4], v[5]), triangle(v[0], v[6], v[7])))
        assertEquals(8L, reused.vertexCount)
        assertEquals(1L, reused.windowHits)
        val rewritten = packer().pack(listOf(triangle(v[0], v[1], v[2]), triangle(v[3], v[4], v[5]), triangle(v[6], v[7], v[0])))
        assertEquals(9L, rewritten.vertexCount)
        assertEquals(0L, rewritten.windowHits)
    }

    @Test
    fun hardEdgeNormalsAreNeverMerged() {
        val corners = listOf(0 to 0, 10_000 to 0, 10_000 to 10_000, 0 to 10_000)
        val normals: List<Triple<Byte, Byte, Byte>> = listOf(
            Triple(0, -127, 0),
            Triple(127, 0, 0),
            Triple(0, 127, 0),
            Triple(-127, 0, 0),
        )
        val triangles = mutableListOf<Map3DPackedTriangle>()
        for (wall in 0 until 4) {
            val (x0, y0) = corners[wall]
            val (x1, y1) = corners[(wall + 1) % 4]
            val n = normals[wall]
            val a = key(x0, y0, 0, normal = n)
            val b = key(x1, y1, 0, normal = n)
            val c = key(x1, y1, 3_000, normal = n)
            val d = key(x0, y0, 3_000, normal = n)
            triangles += listOf(triangle(a, b, c), triangle(a, c, d))
        }
        val result = packer().pack(triangles)
        assertEquals("no wall corner merged with its neighbour's", 16L, result.vertexCount)
        assertEquals(8L, result.windowHits)
        assertEquals(6L, result.hardEdgeRejections)
        val page = result.pages.first()
        for (wall in 0 until 4) {
            val indices = page.indices.subList(wall * 6, wall * 6 + 6)
            assertTrue("wall $wall uses another wall's vertex", indices.all { it.toInt() / 4 == wall })
        }
    }

    @Test
    fun differentColourOrMaterialIsNeverMerged() {
        val base = key(0, 0, 0)
        val otherColour = key(0, 0, 0, rgba = 0xFF00_00FFu)
        val otherMaterial = key(0, 0, 0, material = 3u)
        val b = key(1_000, 0, 0)
        val c = key(0, 1_000, 0)
        val result = packer().pack(
            listOf(triangle(base, b, c), triangle(otherColour, b, c), triangle(otherMaterial, b, c), triangle(base, b, c)),
        )
        assertEquals(5L, result.vertexCount)
        assertEquals(2L, result.hardEdgeRejections)
        assertEquals(7L, result.windowHits)
    }

    @Test
    fun seamVerticesAreWrittenOnceIntoTheNextPage() {
        val a = key(0, 0, 0)
        val b = key(1_000, 0, 0)
        val c = key(1_000, 1_000, 0)
        val d = key(0, 1_000, 0)
        val e = key(2_000, 1_000, 0)
        val f = key(2_000, 2_000, 0)
        val result = packer(capacity = 4).pack(
            listOf(triangle(a, b, c), triangle(a, c, d), triangle(c, d, e), triangle(d, e, f)),
        )
        assertEquals(2, result.pages.size)
        assertEquals(listOf(4, 4), result.pages.map { it.vertices.size })
        assertEquals(2L, result.seamReemits)
        assertEquals(4L, result.windowHits)
    }

    @Test
    fun mergedDrawSwitchesTo32BitAbove65535() {
        val atLimit = Engine.evaluateBuilding(load(quads = 16_383, loose = 1, draw = MERGED_ADAPTIVE))
        assertEquals(65_535L, atLimit.vertexCount)
        assertEquals(UINT16, atLimit.indexWidth)
        assertEquals(atLimit.indexCount * 2L, atLimit.indexBufferBytes)
        assertEquals(1L, atLimit.drawCalls)
        val over = Engine.evaluateBuilding(load(quads = 16_384, draw = MERGED_ADAPTIVE))
        assertEquals(65_536L, over.vertexCount)
        assertEquals(UINT32, over.indexWidth)
        assertEquals(over.indexCount * 4L, over.indexBufferBytes)
        assertEquals(UINT16, Engine.indexWidth(65_535, MERGED_FORCED_UINT16))
        expectError(Failure.IndexOverflow(65_536, 65_535)) {
            Engine.evaluateBuilding(load(quads = 16_384, draw = MERGED_FORCED_UINT16))
        }
        expectError(Failure.IndexOverflow(4_294_967_296L, 4_294_967_295L)) {
            Engine.indexWidth(4_294_967_296L, MERGED_ADAPTIVE)
        }
        expectError(Failure.NegativeCount("quads", -1)) { Engine.evaluateBuilding(load(quads = -1)) }
    }

    @Test
    fun perPageDrawsAlwaysUse16BitIndices() {
        val big = Engine.evaluateBuilding(load(quads = 16_384, draw = PER_PAGE_UINT16))
        assertEquals(UINT16, big.indexWidth)
        assertEquals(big.pageCount, big.drawCalls)
        assertEquals(128L, big.pageCount)
        assertEquals(2L, big.bufferAllocations)
    }

    @Test
    fun savingsAgainstTheFloat32Baseline() {
        val page = Engine.evaluateBuilding(load(quads = 128))
        assertEquals(512L * 20L, page.vertexBufferBytes)
        assertEquals(512L * 40L + 768L * 4L, page.legacyBytes)
        assertEquals(page.legacyBytes - page.vertexBufferBytes - page.indexBufferBytes, page.savedBytes)
        assertEquals(500L, page.savedPermille)
        assertEquals(12_288L + 4_096L, page.alignedBytes)
        val empty = Engine.evaluateBuilding(load(quads = 0))
        assertEquals(listOf(0L, 0L, 0L, 0L), listOf(empty.alignedBytes, empty.bufferAllocations, empty.savedPermille, empty.drawCalls))
    }

    @Test
    fun mask1024IsExactlyOneTwoFourMiB() {
        val r = Engine.evaluateMask(mask(channels = listOf(WATER to 1L)))
        val rg = Engine.evaluateMask(mask(channels = listOf(WATER to 1L, FARMLAND to 1L)))
        val rgba = Engine.evaluateMask(mask(channels = listOf(WATER to 1L, FARMLAND to 1L, COAST to 1L, ROAD_OCCLUSION to 1L)))
        assertEquals(listOf(R8_UNORM, RG8_UNORM, RGBA8_UNORM), listOf(r.format, rg.format, rgba.format))
        assertEquals(listOf(1_048_576L, 2_097_152L, 4_194_304L), listOf(r.rawBytes, rg.rawBytes, rgba.rawBytes))
        assertEquals(listOf(1_048_576L, 2_097_152L, 4_194_304L), listOf(r.alignedBytes, rg.alignedBytes, rgba.alignedBytes))
    }

    @Test
    fun threeMasksTakeRGBAWithOneSlotWasted() {
        val three = Engine.evaluateMask(mask(channels = listOf(WATER to 5L, COAST to 5L, ROAD_OCCLUSION to 5L)))
        assertEquals(RGBA8_UNORM, three.format)
        assertEquals(1L, three.wastedChannelSlots)
    }

    @Test
    fun exactMipChainAndAlignment() {
        assertEquals(1_398_101L, Engine.mipTexelCount(1024, mipmapped = true))
        assertEquals(11L, Engine.mipLevelCount(1024, mipmapped = true))
        assertEquals(1L, Engine.mipLevelCount(256, mipmapped = false))
        val rgba = Engine.evaluateMask(mask(mip = true, channels = listOf(WATER to 1L, COAST to 1L, ROAD_OCCLUSION to 1L)))
        assertEquals(5_592_404L, rgba.rawBytes)
        assertEquals("4/3 of 4 MiB, rounded down", 5_592_405L, rgba.approximateMipBytes)
        assertEquals(5_595_136L, rgba.alignedBytes)
        assertEquals(0L, rgba.alignedBytes % Registry.ALLOCATION_ALIGNMENT_BYTES)
        val small = Engine.evaluateMask(mask(edge = 256, mip = true, channels = listOf(WATER to 1L)))
        assertEquals(87_381L, small.rawBytes)
        assertEquals(90_112L, small.alignedBytes)
    }

    @Test
    fun emptyChannelsAreDroppedDownToNone() {
        val empty = Engine.evaluateMask(mask(edge = 256, channels = listOf(WATER to 0L, FARMLAND to 0L)))
        assertEquals(NONE, empty.format)
        assertEquals(0L, empty.alignedBytes)
        assertEquals(0L, empty.mipLevels)
        assertEquals(2L, empty.emptyChannelsDropped)
        assertEquals(256L * 256L * 2L, empty.emptyChannelSavedBytes)
        val one = Engine.evaluateMask(mask(channels = listOf(WATER to 0L, FARMLAND to 10L, COAST to 0L)))
        assertEquals(R8_UNORM, one.format)
        assertEquals(listOf(FARMLAND), one.activeChannels)
        assertEquals(4_194_304L - 1_048_576L, one.emptyChannelSavedBytes)
        assertEquals(NONE, Engine.evaluateMask(mask(channels = emptyList())).format)
    }

    @Test
    fun masksAreLinearNorthUpAndValidated() {
        expectError(Failure.SRGBMaskRejected) {
            Engine.evaluateMask(mask(colorSpace = SRGB, channels = listOf(WATER to 1L)))
        }
        expectError(Failure.OrientationRejected(SOUTH_UP_BOTTOM_LEFT_ORIGIN)) {
            Engine.evaluateMask(mask(orientation = SOUTH_UP_BOTTOM_LEFT_ORIGIN, channels = listOf(WATER to 1L)))
        }
        expectError(Failure.InvalidMaskEdge(2_000)) {
            Engine.evaluateMask(mask(edge = 2_000, channels = listOf(WATER to 1L)))
        }
        expectError(Failure.DuplicateMaskChannel(WATER)) {
            Engine.evaluateMask(mask(channels = listOf(WATER to 1L, WATER to 2L)))
        }
        expectError(Failure.CoverageOutOfRange(COAST, 65_537, 65_536)) {
            Engine.evaluateMask(mask(edge = 256, channels = listOf(COAST to 65_537L)))
        }
        // Even an empty sRGB mask is refused: the rule is about the texture, not its content.
        expectError(Failure.SRGBMaskRejected) {
            Engine.evaluateMask(mask(colorSpace = SRGB, channels = emptyList()))
        }
    }

    @Test
    fun gateStatusesAndDowngradeOrder() {
        val harbour = Engine.evaluateGate("hongkong-victoria-harbour", RAM_4GB)
        assertEquals(EXCEEDED, harbour.status)
        assertEquals(listOf(DROP_MASK_MIPMAPS, HALVE_MASK_RESOLUTION, TRIM_RESIDENT_RING), harbour.actions)
        assertEquals("the listed downgrades are not enough on a 4 GB device", PRESSURE_WARNING, harbour.projectedStatus)
        assertTrue(harbour.projectedBytes < harbour.totalBytes)
        val mega = Engine.evaluateGate("tokyo-nishi-shinjuku-megablock", RAM_4GB)
        assertEquals("no mipmaps to drop, the mask is already at its smallest", SWITCH_TO_PER_PAGE_UINT16, mega.actions.first())
        val roomy = Engine.evaluateGate("tokyo-shinjuku", RAM_12GB_PLUS)
        assertEquals(WITHIN_BUDGET, roomy.status)
        assertEquals(emptyList<Map3DBudgetDowngradeAction>(), roomy.actions)
        assertEquals(roomy.totalBytes, roomy.projectedBytes)
        for (scenario in Registry.scenarios) {
            var last = Int.MAX_VALUE
            for (tier in Registry.deviceTiers) {
                val result = Engine.evaluateGate(scenario, tier)
                assertEquals(scenario.residentTiles * (result.buildingBytesPerTile + result.maskBytesPerTile), result.totalBytes)
                assertTrue(result.projectedBytes <= result.totalBytes)
                assertTrue("a larger device needs more downgrades for ${scenario.id}", result.actions.size <= last)
                last = result.actions.size
            }
        }
        expectError(Failure.UnknownScenario("nowhere")) { Engine.evaluateGate("nowhere", RAM_4GB) }
    }

    @Test
    fun referenceCasesMatchTheRegistry() {
        assertEquals(emptyList<String>(), Engine.referenceProblems())
        assertEquals(Engine.expectedReferenceLines(), Engine.referenceLines())
        assertEquals(16, Engine.referenceLines().size)
    }

    @Test
    fun referenceCasesMatchTheDecisionTextVerbatim() {
        val decision = repository("docs/decisions/1506.md")
        val block = decision.substringAfter("```text\n").substringBefore("\n```")
        assertEquals(block.lines(), Engine.referenceLines())
    }

    /** Nothing is saved on Android: what remains of iOS's Codable case is determinism, raw names and value equality. */
    @Test
    fun deterministicAndCodable() {
        assertEquals(Engine.referenceLines(), Engine.referenceLines())
        assertEquals(Registry.scenarios, Registry.scenarios.map { it.copy() })
        val result = Engine.evaluateGate("osaka-umeda", RAM_6GB)
        assertEquals(result, Engine.evaluateGate("osaka-umeda", RAM_6GB))
        assertEquals(Failure.IndexOverflow(65_536, 65_535), Failure.IndexOverflow(65_536, 65_535))
        val packed = packer().pack(stream(3, 1))
        assertEquals(packed, packer().pack(stream(3, 1)))
    }

    // endregion

    // region Android: edge cases, 64-bit overflow and branch coverage

    @Test
    fun packerEdgeCasesAndWindowEviction() {
        // Empty input produces no pages.
        val empty = packer().pack(emptyList())
        assertEquals(emptyList<Map3DVertexPage>(), empty.pages)
        assertEquals(0L, empty.vertexCount)
        assertEquals(0L, empty.indexCount)
        assertEquals(0L, empty.windowHits)
        assertEquals(0L, empty.hardEdgeRejections)
        assertEquals(0L, empty.seamReemits)

        // recentWindow == 0 disables all deduplication, even within a single triangle.
        val a = key(10, 20, 30)
        val b = key(40, 50, 60)
        val noWindow = packer(capacity = 4, recentWindow = 0).pack(listOf(triangle(a, a, a)))
        assertEquals(3L, noWindow.vertexCount)
        assertEquals(0L, noWindow.windowHits)

        // recentWindow == 1 evicts `a` when `b` is written inside the same triangle (a, b, a).
        val win1 = packer(capacity = 4, recentWindow = 1).pack(listOf(triangle(a, b, a)))
        assertEquals(3L, win1.vertexCount)
        assertEquals(0L, win1.windowHits)

        // With capacity 4 and 2 vertices already on page 0, triangle (a, b, a) needs 3 writes under win=1 -> forces page 1!
        val c = key(70, 80, 90)
        val d = key(100, 110, 120)
        val evictAcrossPage = packer(capacity = 4, recentWindow = 1).pack(listOf(triangle(c, c, d), triangle(a, b, a)))
        assertEquals(2, evictAcrossPage.pages.size)
        assertEquals(listOf(2, 3), evictAcrossPage.pages.map { it.vertices.size })

        // Negative recentWindow and invalid capacities are rejected.
        expectError(Failure.InvalidRecentWindow(-1)) { packer(recentWindow = -1) }
        expectError(Failure.InvalidPageCapacity(0)) { packer(capacity = 0) }
        expectError(Failure.InvalidPageCapacity(-4)) { packer(capacity = -4) }
        expectError(Failure.InvalidPageCapacity(3)) { packer(capacity = 3) }
        expectError(Failure.InvalidPageCapacity(65_535)) { packer(capacity = 65_535) }
        assertEquals(4L, packer(capacity = 4).pageCapacity)
        assertEquals(65_532L, packer(capacity = 65_532).pageCapacity)

        // sharesPosition checks every coordinate independently.
        assertTrue(a.sharesPosition(key(10, 20, 30, rgba = 0x1234_5678u, material = 9u)))
        assertFalse(a.sharesPosition(key(11, 20, 30)))
        assertFalse(a.sharesPosition(key(10, 21, 30)))
        assertFalse(a.sharesPosition(key(10, 20, 31)))
    }

    @Test
    fun buildingMaskAndGateBranchesAndErrors() {
        // Building error & boundary cases.
        expectError(Failure.NegativeCount("looseTriangles", -2)) { Engine.evaluateBuilding(load(quads = 0, loose = -2)) }
        expectError(Failure.NegativeCount("vertexCount", -1)) { Engine.indexWidth(-1, PER_PAGE_UINT16) }
        assertEquals(UINT32, Engine.indexWidth(4_294_967_295L, MERGED_ADAPTIVE))
        expectError(Failure.IndexOverflow(4_294_967_296L, 4_294_967_295L)) {
            Engine.indexWidth(4_294_967_296L, MERGED_FORCED_UINT16)
        }
        assertEquals(UINT16, Engine.indexWidth(4_294_967_296L, PER_PAGE_UINT16))
        assertEquals(0L, Engine.evaluateBuilding(load(quads = 0, draw = MERGED_ADAPTIVE)).drawCalls)
        assertEquals(0L, Engine.alignUp(0))
        assertEquals(4096L, Engine.alignUp(1))
        assertEquals(4096L, Engine.alignUp(4096))
        assertEquals(8192L, Engine.alignUp(4097))
        assertEquals(2L, Engine.packedPageCount(quads = 1, looseTriangles = 170, pageCapacity = 512))
        assertEquals(1L, Engine.packedPageCount(quads = 1, looseTriangles = 169, pageCapacity = 512))

        // Mask helper & precedence cases.
        assertEquals(NONE, Engine.selectFormat(-1))
        assertEquals(NONE, Engine.selectFormat(0))
        assertEquals(R8_UNORM, Engine.selectFormat(1))
        assertEquals(RG8_UNORM, Engine.selectFormat(2))
        assertEquals(RGBA8_UNORM, Engine.selectFormat(3))
        assertEquals(RGBA8_UNORM, Engine.selectFormat(4))
        assertEquals(0L, Engine.mipTexelCount(0, mipmapped = true))
        assertEquals(0L, Engine.mipTexelCount(-1, mipmapped = false))
        assertEquals(1L, Engine.mipTexelCount(1, mipmapped = true))
        assertEquals(0L, Engine.mipLevelCount(0, mipmapped = true))
        assertEquals(0L, Engine.mipLevelCount(-4, mipmapped = false))
        assertEquals(1L, Engine.mipLevelCount(1, mipmapped = true))
        assertEquals(10L, Engine.mipLevelCount(512, mipmapped = true))
        assertEquals(9L, Engine.mipLevelCount(256, mipmapped = true))
        assertEquals(
            1_048_576L,
            Engine.evaluateMask(mask(edge = 1024, mip = false, channels = listOf(WATER to 1L))).approximateMipBytes,
        )
        expectError(Failure.CoverageOutOfRange(WATER, -1, 65_536)) {
            Engine.evaluateMask(mask(edge = 256, channels = listOf(WATER to -1L)))
        }
        // Validation precedence: edge -> sRGB -> orientation -> duplicate -> coverage.
        expectError(Failure.InvalidMaskEdge(128)) {
            Engine.evaluateMask(mask(edge = 128, colorSpace = SRGB, orientation = SOUTH_UP_BOTTOM_LEFT_ORIGIN, channels = listOf(WATER to -1L, WATER to -1L)))
        }
        expectError(Failure.SRGBMaskRejected) {
            Engine.evaluateMask(mask(edge = 256, colorSpace = SRGB, orientation = SOUTH_UP_BOTTOM_LEFT_ORIGIN, channels = listOf(WATER to -1L, WATER to -1L)))
        }
        expectError(Failure.OrientationRejected(SOUTH_UP_BOTTOM_LEFT_ORIGIN)) {
            Engine.evaluateMask(mask(edge = 256, colorSpace = LINEAR, orientation = SOUTH_UP_BOTTOM_LEFT_ORIGIN, channels = listOf(WATER to -1L, WATER to -1L)))
        }
        expectError(Failure.DuplicateMaskChannel(WATER)) {
            Engine.evaluateMask(mask(edge = 256, channels = listOf(WATER to 1L, WATER to -1L)))
        }

        // Gate status exact boundaries and all-four-actions path.
        val tier4 = Registry.tier(RAM_4GB)!!
        assertEquals(WITHIN_BUDGET, Engine.status(tier4.softLimitBytes, tier4))
        assertEquals(PRESSURE_WARNING, Engine.status(tier4.softLimitBytes + 1, tier4))
        assertEquals(PRESSURE_WARNING, Engine.status(tier4.hardLimitBytes, tier4))
        assertEquals(EXCEEDED, Engine.status(tier4.hardLimitBytes + 1, tier4))
        expectError(Failure.InvalidResidentTiles(0)) {
            Engine.evaluateGate(Registry.scenario("open-sea-empty")!!.copy(residentTiles = 0), tier4)
        }
        val allFourScenario = Map3DBudgetScenario(
            id = "all-four",
            name = "all-four",
            region = TAIWAN,
            residentTiles = 36,
            building = load(quads = 25_000, loose = 0, uv = true, draw = MERGED_ADAPTIVE),
            mask = mask(edge = 1024, mip = true, channels = listOf(WATER to 1L, FARMLAND to 0L, COAST to 5L, ROAD_OCCLUSION to 10L)),
        )
        val allFour = Engine.evaluateGate(allFourScenario, tier4)
        assertEquals(
            listOf(DROP_MASK_MIPMAPS, HALVE_MASK_RESOLUTION, SWITCH_TO_PER_PAGE_UINT16, TRIM_RESIDENT_RING),
            allFour.actions,
        )
        // Early stop after halveMaskResolution when soft limit is reached.
        assertEquals(
            listOf(DROP_MASK_MIPMAPS, HALVE_MASK_RESOLUTION),
            Engine.evaluateGate(allFourScenario.copy(residentTiles = 20), tier4).actions,
        )
        // Single resident tile skips trimResidentRing.
        val singleTile = allFourScenario.copy(residentTiles = 1)
        val tightTier = tier4.copy(softLimitMiB = 1, hardLimitMiB = 2)
        assertEquals(
            listOf(DROP_MASK_MIPMAPS, HALVE_MASK_RESOLUTION, SWITCH_TO_PER_PAGE_UINT16),
            Engine.evaluateGate(singleTile, tightTier).actions,
        )

        // referenceProblems catches mismatches and thrown errors.
        val badExpected = Registry.vertexCases.first().copy(expected = "wrong")
        val mismatch = Engine.referenceProblems(listOf(badExpected), emptyList(), emptyList())
        assertEquals(1, mismatch.size)
        assertTrue(mismatch.single().startsWith("got vp-01-page-511 "))
        assertTrue(mismatch.single().endsWith(", expected vp-01-page-511 wrong"))
        val badCase = Map3DBudgetReferenceCase("bg-bad", "missing", RAM_4GB, "x")
        assertEquals(listOf("unknownScenario(\"missing\")"), Engine.referenceProblems(emptyList(), emptyList(), listOf(badCase)))

        // All 12 error toString representations are non-empty and distinct.
        val allErrors = listOf(
            Failure.NegativeCount("quads", -1),
            Failure.InvalidPageCapacity(5),
            Failure.InvalidRecentWindow(-1),
            Failure.IndexOverflow(65_536, 65_535),
            Failure.InvalidMaskEdge(128),
            Failure.SRGBMaskRejected,
            Failure.OrientationRejected(SOUTH_UP_BOTTOM_LEFT_ORIGIN),
            Failure.DuplicateMaskChannel(WATER),
            Failure.CoverageOutOfRange(COAST, 10, 5),
            Failure.InvalidResidentTiles(0),
            Failure.UnknownScenario("x"),
            Failure.UnknownTier(RAM_4GB),
        )
        assertEquals(12, allErrors.map { it.toString() }.toSet().size)
    }

    /** Where Swift traps on 64-bit signed overflow, Kotlin throws ArithmeticException instead of silently wrapping. */
    @Test
    fun numbersPast64BitsThrowArithmeticException() {
        val most = Long.MAX_VALUE
        // Swift evaluates (numerator + denominator - 1) / denominator left-to-right.
        assertThrows(ArithmeticException::class.java) { Engine.ceilDiv(most - 1, 2) }
        assertEquals((most - 1) / 2, Engine.ceilDiv(most - 2, 2))
        assertThrows(ArithmeticException::class.java) { Engine.alignUp(most - 4095, 4096) }
        assertEquals(most - 4095, Engine.alignUp(most - 4096, 4096))
        assertThrows(ArithmeticException::class.java) { Engine.mipTexelCount(3_037_000_500L, mipmapped = false) }
        assertThrows(ArithmeticException::class.java) {
            Engine.evaluateBuilding(load(quads = most / 4, draw = PER_PAGE_UINT16))
        }
        assertThrows(ArithmeticException::class.java) {
            Map3DDeviceMemoryTier(RAM_4GB, "x", 4, softLimitMiB = most / Registry.MEBIBYTE + 1, hardLimitMiB = 1, source = GAME_DEFAULT).softLimitBytes
        }
        assertThrows(ArithmeticException::class.java) {
            val hugeScenario = Registry.scenario("taipei-daan-midrise")!!.copy(residentTiles = most)
            Engine.evaluateGate(hugeScenario, Registry.tier(RAM_4GB)!!)
        }
    }

    // endregion

    // region 120,000 random and boundary questions against compiled Swift 6.4.4

    /** Deterministic LCG matching decision 2060's standalone Swift verifier draw for draw. */
    private class Draw(private var state: ULong = 2060uL) {
        fun below(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun <T> one(of: List<T>): T = of[below(of.size)]
        fun flag(): Boolean = below(2) == 0
        fun near(value: Long): Long = value + below(3) - 1
    }

    private fun formatError(e: Failure): String = when (e) {
        is Failure.NegativeCount -> "err:negativeCount(${e.field},${e.value})"
        is Failure.InvalidPageCapacity -> "err:invalidPageCapacity(${e.capacity})"
        is Failure.InvalidRecentWindow -> "err:invalidRecentWindow(${e.recentWindow})"
        is Failure.IndexOverflow -> "err:indexOverflow(${e.vertexCount},${e.limit})"
        is Failure.InvalidMaskEdge -> "err:invalidMaskEdge(${e.edgeTexels})"
        Failure.SRGBMaskRejected -> "err:sRGBMaskRejected"
        is Failure.OrientationRejected -> "err:orientationRejected(${e.orientation.rawValue})"
        is Failure.DuplicateMaskChannel -> "err:duplicateMaskChannel(${e.channel.rawValue})"
        is Failure.CoverageOutOfRange -> "err:coverageOutOfRange(${e.channel.rawValue},${e.covered},${e.texels})"
        is Failure.InvalidResidentTiles -> "err:invalidResidentTiles(${e.residentTiles})"
        is Failure.UnknownScenario -> "err:unknownScenario(${e.scenarioID})"
        is Failure.UnknownTier -> "err:unknownTier(${e.tierID.rawValue})"
    }

    private fun buildingQuestion(d: Draw): String {
        val quads = if (d.below(4) == 0) {
            d.below(20_000).toLong()
        } else {
            d.near(d.one(listOf(0L, 1, 126, 127, 128, 129, 1_000, 16_383, 16_384, 52_000, 1_073_741_823, 1_073_741_824, 2_000_000_000, -1)))
        }
        val loose = if (d.below(4) == 0) {
            d.below(600).toLong()
        } else {
            d.near(d.one(listOf(0L, 1, 2, 3, 170, 171, 200, 7_000, -1)))
        }
        val uv = d.flag()
        val drawMode = d.one(Map3DBuildingDrawMode.entries)
        val cap = if (d.below(5) == 0) {
            d.one(listOf(-4L, 0, 1, 3, 5, 510, 65_535, 65_536))
        } else {
            d.one(listOf(4L, 8, 256, 512, 1024, 65_532))
        }
        val align = d.one(listOf(4096L, 16_384, 1, 64, 256))
        val load = Map3DBuildingMeshLoad(quads, loose, uv, drawMode)

        val evalText = try {
            val r = Engine.evaluateBuilding(load, pageCapacity = cap, alignment = align)
            "${r.vertexCount},${r.indexCount},${r.pageCount},${r.indexWidth.rawValue},${r.drawCalls}," +
                "${r.windowDedupSavedVertices},${r.vertexBufferBytes},${r.indexBufferBytes},${r.bufferAllocations}," +
                "${r.alignedBytes},${r.legacyBytes},${r.savedBytes},${r.savedPermille}"
        } catch (e: Map3DVertexPageMaskBudgetException) {
            formatError(e.error)
        }

        val probeV = d.near(d.one(listOf(-1L, 0, 512, 65_535, 65_536, 4_294_967_295L, 4_294_967_296L)))
        val idxText = try {
            Engine.indexWidth(probeV, drawMode).rawValue
        } catch (e: Map3DVertexPageMaskBudgetException) {
            formatError(e.error)
        }
        val pc = Engine.pageCount(max(0L, probeV), max(1L, abs(cap)))
        val st = Engine.stride(d.one(Map3DVertexLayoutID.entries), uv)
        return "$evalText|$idxText|$pc|$st"
    }

    private fun maskQuestion(d: Draw): String {
        val edge = if (d.below(5) == 0) {
            d.one(listOf(-1L, 0, 1, 128, 384, 2000, 2048))
        } else {
            d.one(listOf(256L, 512, 1024))
        }
        val mip = d.flag()
        val cs = if (d.below(8) == 0) SRGB else LINEAR
        val ori = if (d.below(8) == 0) SOUTH_UP_BOTTOM_LEFT_ORIGIN else NORTH_UP_TOP_LEFT_ORIGIN
        val count = d.below(6)
        val allowDup = d.below(5) == 0
        val pool = Map3DMaskChannel.entries.toMutableList()
        val channels = mutableListOf<Map3DMaskChannelCoverage>()
        val maxTex = if (edge > 0L) edge * edge else 65_536L
        repeat(count) {
            val ch = if (allowDup || pool.isEmpty()) {
                d.one(Map3DMaskChannel.entries)
            } else {
                pool.removeAt(d.below(pool.size))
            }
            val cov = if (d.below(3) == 0) {
                d.below(maxTex.toInt() + 1).toLong()
            } else {
                d.near(d.one(listOf(-1L, 0, 1, 100, 65_536, 262_144, 1_048_576, maxTex)))
            }
            channels.add(Map3DMaskChannelCoverage(ch, cov))
        }
        val align = d.one(listOf(4096L, 16_384, 1, 512))
        val req = Map3DMaskTextureRequest(edge, mip, cs, ori, channels)

        val evalText = try {
            val r = Engine.evaluateMask(req, alignment = align)
            val active = r.activeChannels.joinToString(",") { it.rawValue }
            "${r.format.rawValue}|[$active]|${r.emptyChannelsDropped}|${r.wastedChannelSlots}|${r.mipLevels}|" +
                "${r.rawBytes}|${r.approximateMipBytes}|${r.alignedBytes}|${r.emptyChannelSavedBytes}"
        } catch (e: Map3DVertexPageMaskBudgetException) {
            formatError(e.error)
        }

        val sel = Engine.selectFormat(d.below(7).toLong() - 1L).rawValue
        val e2 = d.one(listOf(-1L, 0, 1, 2, 3, 16, 256, 512, 1024))
        val mt = Engine.mipTexelCount(e2, mip)
        val ml = Engine.mipLevelCount(e2, mip)
        return "$evalText||$sel|$mt|$ml"
    }

    private fun gateQuestion(d: Draw): String {
        if (d.below(6) == 0) {
            val ids = Registry.scenarios.map { it.id } + listOf("nowhere", "")
            val sid = d.one(ids)
            val tid = d.one(Map3DDeviceMemoryTierID.entries)
            return try {
                val r = Engine.evaluateGate(sid, tid)
                val acts = r.actions.joinToString(",") { it.rawValue }
                "id:${r.scenarioID}|${r.tier.rawValue}|${r.buildingBytesPerTile}|${r.maskBytesPerTile}|${r.totalBytes}|" +
                    "${r.status.rawValue}|[$acts]|${r.projectedBytes}|${r.projectedStatus.rawValue}"
            } catch (e: Map3DVertexPageMaskBudgetException) {
                "id:${formatError(e.error)}"
            }
        }

        val tiles = d.one(listOf(-1L, 0, 1, 2, 3, 4, 5, 16, 20, 36, 64))
        val quads = d.one(listOf(0L, 128, 1_500, 16_383, 16_384, 24_000, 50_000, 80_000, -1))
        val loose = d.one(listOf(0L, 1, 400, 2_000, 6_000))
        val uv = d.flag()
        val drawMode = if (d.below(12) == 0) MERGED_FORCED_UINT16 else d.one(listOf(PER_PAGE_UINT16, MERGED_ADAPTIVE))
        val edge = if (d.below(15) == 0) 128L else d.one(listOf(256L, 512, 1024))
        val mip = d.flag()
        val cs = if (d.below(20) == 0) SRGB else LINEAR
        val ori = if (d.below(20) == 0) SOUTH_UP_BOTTOM_LEFT_ORIGIN else NORTH_UP_TOP_LEFT_ORIGIN
        val pool = Map3DMaskChannel.entries.toMutableList()
        val chCount = d.below(5)
        val channels = mutableListOf<Map3DMaskChannelCoverage>()
        repeat(chCount) {
            val ch = pool.removeAt(d.below(pool.size))
            val cov = d.one(listOf(0L, 1, 2, 3, 4, 5, 10_000, edge * edge))
            channels.add(Map3DMaskChannelCoverage(ch, cov))
        }
        val scenario = Map3DBudgetScenario(
            id = "syn",
            name = "syn",
            region = d.one(Map3DBudgetRegion.entries),
            residentTiles = tiles,
            building = Map3DBuildingMeshLoad(quads, loose, uv, drawMode),
            mask = Map3DMaskTextureRequest(edge, mip, cs, ori, channels),
        )
        val baseTier = d.one(Registry.deviceTiers)
        val tier = if (d.flag()) {
            baseTier
        } else {
            val soft = d.one(listOf(1L, 4, 16, 48, 96, 160, 256))
            val hard = soft + d.one(listOf(1L, 16, 32, 64))
            Map3DDeviceMemoryTier(baseTier.id, baseTier.name, baseTier.minimumRAMGiB, soft, hard, GAME_DEFAULT)
        }

        val statusProbe = Engine.status(d.near(d.one(listOf(0L, tier.softLimitBytes, tier.hardLimitBytes))), tier).rawValue
        return try {
            val r = Engine.evaluateGate(scenario, tier)
            val acts = r.actions.joinToString(",") { it.rawValue }
            "${r.buildingBytesPerTile}|${r.maskBytesPerTile}|${r.totalBytes}|${r.status.rawValue}|[$acts]|" +
                "${r.projectedBytes}|${r.projectedStatus.rawValue}|$statusProbe"
        } catch (e: Map3DVertexPageMaskBudgetException) {
            "${formatError(e.error)}|$statusProbe"
        }
    }

    private fun packerQuestion(d: Draw): String {
        val cap = if (d.below(8) == 0) {
            d.one(listOf(-4L, 0, 1, 3, 5, 510, 65_536))
        } else {
            d.one(listOf(4L, 8, 12, 16, 24, 512))
        }
        val win = if (d.below(8) == 0) {
            d.one(listOf(-1L, -6))
        } else {
            d.one(listOf(0L, 1, 2, 3, 4, 6, 8, 12))
        }
        val p = try {
            Map3DVertexPagePacker(pageCapacity = cap, recentWindow = win)
        } catch (e: Map3DVertexPageMaskBudgetException) {
            return formatError(e.error)
        }

        val posCount = 3 + d.below(5)
        val xs = listOf(0, 1_000, -1_000, 10_000, Int.MIN_VALUE, Int.MAX_VALUE)
        val ys = listOf(0, 1_000, -5_000, 50_000)
        val zs = listOf(0, 3_000, -3_000)
        val normals: List<Triple<Byte, Byte, Byte>> = listOf(
            Triple(0, 0, 127),
            Triple(0, -127, 0),
            Triple(127, 0, 0),
            Triple(-128, 0, 0),
        )
        val colors = listOf(0xFF80_8080u, 0xFF00_00FFu, 0u, 0xFFFF_FFFFu)
        val mats = listOf<UShort>(0u, 1u, 3u, 65_535u)

        val basePos = List(posCount) { Triple(d.one(xs), d.one(ys), d.one(zs)) }
        val keys = mutableListOf<Map3DPackedVertexKey>()
        for (pos in basePos) {
            val variants = 1 + d.below(3)
            repeat(variants) {
                val n = d.one(normals)
                keys.add(
                    Map3DPackedVertexKey(
                        xMillimetres = pos.first,
                        yMillimetres = pos.second,
                        zMillimetres = pos.third,
                        normalX = n.first,
                        normalY = n.second,
                        normalZ = n.third,
                        rgba = d.one(colors),
                        material = d.one(mats),
                    ),
                )
            }
        }

        val triCount = d.below(24)
        val triangles = ArrayList<Map3DPackedTriangle>(triCount)
        var i = 0
        while (i < triCount) {
            if (d.below(3) == 0 && i + 1 < triCount && keys.size >= 4) {
                val a = d.one(keys)
                val b = d.one(keys)
                val c = d.one(keys)
                val e = d.one(keys)
                triangles.add(Map3DPackedTriangle(a, b, c))
                triangles.add(Map3DPackedTriangle(a, c, e))
                i += 2
            } else {
                triangles.add(Map3DPackedTriangle(d.one(keys), d.one(keys), d.one(keys)))
                i += 1
            }
        }

        val res = p.pack(triangles)
        val pageSummaries = res.pages.joinToString(";") { page ->
            val idxs = page.indices.joinToString(",") { it.toString() }
            var vsum = 0uL
            for (v in page.vertices) {
                vsum = vsum + v.xMillimetres.toLong().toULong() +
                    v.yMillimetres.toLong().toULong() * 3uL +
                    v.zMillimetres.toLong().toULong() * 7uL +
                    v.normalX.toLong().toULong() * 13uL +
                    v.normalY.toLong().toULong() * 17uL +
                    v.normalZ.toLong().toULong() * 19uL +
                    v.rgba.toULong() * 23uL +
                    v.material.toULong() * 29uL
            }
            "${page.vertices.size}:$vsum:[$idxs]"
        }
        return "${res.pages.size}|${res.vertexCount}|${res.indexCount}|${res.windowHits}|" +
            "${res.hardEdgeRejections}|${res.seamReemits}|$pageSummaries"
    }

    private fun runSuite(seed: ULong): Pair<Map<String, String>, Set<String>> {
        val draw = Draw(seed)
        val suites: List<Pair<String, (Draw) -> String>> = listOf(
            "building" to ::buildingQuestion,
            "mask" to ::maskQuestion,
            "gate" to ::gateQuestion,
            "packer" to ::packerQuestion,
        )
        val digests = LinkedHashMap<String, String>()
        val tokens = HashSet<String>()
        for ((name, question) in suites) {
            var digest = 0xCBF2_9CE4_8422_2325uL
            repeat(15_000) {
                val line = question(draw)
                for (token in line.split('|', ',', '[', ']', '(', ')')) {
                    if (token.isNotEmpty() && token.length <= 40) tokens.add(token)
                }
                for (byte in "$line\n".encodeToByteArray()) {
                    digest = (digest xor byte.toUByte().toULong()) * 0x100_0000_01B3uL
                }
            }
            digests[name] = digest.toString(16)
        }
        return digests to tokens
    }

    @Test
    fun answersSixtyThousandRandomQuestionsAsSwiftDoes() {
        val (primary, tokens) = runSuite(2060uL)
        assertEquals(SWIFT_ANSWERS_SEED_2060, primary)

        val (secondary, _) = runSuite(20602060uL)
        assertEquals(SWIFT_ANSWERS_SEED_20602060, secondary)

        // Confirm the randomized suite actually hits every status, action, format, index width and reachable error.
        val expectedTokens = listOf(
            "uint16", "uint32",
            "none", "r8Unorm", "rg8Unorm", "rgba8Unorm",
            "withinBudget", "pressureWarning", "exceeded",
            "dropMaskMipmaps", "halveMaskResolution", "switchToPerPageUInt16", "trimResidentRing",
            "err:negativeCount", "err:invalidPageCapacity", "err:invalidRecentWindow",
            "err:indexOverflow", "err:invalidMaskEdge", "err:sRGBMaskRejected",
            "err:orientationRejected", "err:duplicateMaskChannel", "err:coverageOutOfRange",
            "err:invalidResidentTiles", "id:err:unknownScenario",
        )
        assertEquals(emptyList<String>(), expectedTokens.filter { it !in tokens })
    }

    // endregion

    // region Cross-platform anti-drift checks (reading Swift, decision 1506 and Python audit directly)

    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private fun plain(text: String): String = text.replace(Regex("""(?<=\d)_(?=\d)"""), "")

    private fun constantName(swiftName: String): String =
        swiftName.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()

    @Test
    fun everyIosTestIsHere() {
        val iosTests = all(
            """func test(\w+)\(\)""",
            repository("Tests/GamePresentationTests/Map3DVertexPageMaskBudgetTests.swift"),
        ).map { it[0].replaceFirstChar(Char::lowercase) }
        val kotlinTests = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(23, iosTests.size)
        assertEquals(emptyList<String>(), iosTests.filter { it !in kotlinTests })
    }

    @Test
    fun theConstantsAndTablesMatchIosSource() {
        // 1. All 20 static lets match Kotlin const vals.
        val swiftLets = all("""(?m)^    static let (\w+) = ([\d_]+)$""", specSwift)
            .associate { constantName(it[0]) to plain(it[1]).toLong() }
        val kotlinConsts = Registry::class.java.declaredFields
            .filter { it.type.isPrimitive && "$" !in it.name }
            .associate { it.name to (it.get(null) as Number).toLong() }
        assertEquals(20, swiftLets.size)
        assertEquals(swiftLets, kotlinConsts)

        // 2. Constants table (id, value, source, note).
        val swiftConstants = all(
            """(?m)^        constant\("(\w+)", ([\d_]+), \.(\w+), "([^"]*)"\),$""",
            specSwift,
        ).map { listOf(it[0], plain(it[1]), it[2], it[3]) }
        assertEquals(
            swiftConstants,
            Registry.constants.map { listOf(it.id, it.value.toString(), it.source.rawValue, it.note) },
        )

        // 3. Vertex layouts table.
        val swiftLayouts = all(
            """(?m)^        layout\(\.(\w+), position: (\d+), normal: (\d+), color: (\d+), uv: (\d+), \.(\w+)\),$""",
            specSwift,
        ).map { it.toList() }
        assertEquals(
            swiftLayouts,
            Registry.vertexLayouts.map {
                listOf(it.id.rawValue, "${it.positionBytes}", "${it.normalBytes}", "${it.colorBytes}", "${it.uvBytes}", it.source.rawValue)
            },
        )

        // 4. Device tiers table.
        val swiftTiers = all(
            """(?m)^        tier\(\.(\w+), "([^"]+)", ram: (\d+), softMiB: (\d+), hardMiB: (\d+), \.(\w+)\),$""",
            specSwift,
        ).map { it.toList() }
        assertEquals(
            swiftTiers,
            Registry.deviceTiers.map {
                listOf(it.id.rawValue, it.name, "${it.minimumRAMGiB}", "${it.softLimitMiB}", "${it.hardLimitMiB}", it.source.rawValue)
            },
        )

        // 5. Scenarios table.
        val swiftScenarios = all(
            """(?m)^        scenario\("([\w-]+)", "([^"]+)", \.(\w+), tiles: ([\d_]+), quads: ([\d_]+), loose: ([\d_]+), uv: (true|false), draw: \.(\w+), edge: (\d+), mip: (true|false), channels: \[(.*?)\]\),$""",
            specSwift,
        ).map { row ->
            val ch = all("""cover\(\.(\w+), ([\d_]+)\)""", row[10]).map { "${it[0]}=${plain(it[1])}" }
            listOf(
                row[0], row[1], row[2], plain(row[3]), plain(row[4]), plain(row[5]),
                row[6], row[7], row[8], row[9], ch.joinToString(","),
            )
        }
        assertEquals(
            swiftScenarios,
            Registry.scenarios.map { s ->
                listOf(
                    s.id, s.name, s.region.rawValue, "${s.residentTiles}", "${s.building.quadCount}",
                    "${s.building.looseTriangleCount}", "${s.building.includesUV}", s.building.drawMode.rawValue,
                    "${s.mask.edgeTexels}", "${s.mask.mipmapped}",
                    s.mask.channels.joinToString(",") { "${it.channel.rawValue}=${it.coveredTexels}" },
                )
            },
        )

        // 6. All 16 reference cases.
        val swiftVertexCases = all(
            """(?m)^        vertexCase\("([\w-]+)", quads: ([\d_]+), loose: ([\d_]+), uv: (true|false), draw: \.(\w+), expected: "([^"]*)"\),$""",
            specSwift,
        ).map { listOf(it[0], plain(it[1]), plain(it[2]), it[3], it[4], it[5]) }
        assertEquals(
            swiftVertexCases,
            Registry.vertexCases.map { c ->
                listOf(c.id, "${c.load.quadCount}", "${c.load.looseTriangleCount}", "${c.load.includesUV}", c.load.drawMode.rawValue, c.expected)
            },
        )

        val swiftMaskCases = all(
            """(?m)^        maskCase\("([\w-]+)", edge: (\d+), mip: (true|false), channels: \[(.*?)\], expected: "([^"]*)"\),$""",
            specSwift,
        ).map { row ->
            val ch = all("""cover\(\.(\w+), ([\d_]+)\)""", row[3]).map { "${it[0]}=${plain(it[1])}" }
            listOf(row[0], row[1], row[2], ch.joinToString(","), row[4])
        }
        assertEquals(
            swiftMaskCases,
            Registry.maskCases.map { c ->
                listOf(
                    c.id, "${c.request.edgeTexels}", "${c.request.mipmapped}",
                    c.request.channels.joinToString(",") { "${it.channel.rawValue}=${it.coveredTexels}" },
                    c.expected,
                )
            },
        )

        val swiftBudgetCases = all(
            """(?m)^        budgetCase\("([\w-]+)", scenario: "([\w-]+)", tier: \.(\w+), expected: "([^"]*)"\),$""",
            specSwift,
        ).map { it.toList() }
        assertEquals(
            swiftBudgetCases,
            Registry.budgetCases.map { c -> listOf(c.id, c.scenarioID, c.tier.rawValue, c.expected) },
        )
    }

    @Test
    fun everySwiftEnumStructAndFunctionMatchesKotlin() {
        val combined = "$specSwift\n$engineSwift"

        // All 12 String-backed CaseIterable enums in order.
        val swiftEnums = all("""(?s)(?m)^enum (\w+): String,[^{]*\{(.*?)^\}""", combined)
            .associate { (name, body) -> name to all("""(?m)^    case (\w+)$""", body).map { it[0] } }
        assertEquals(12, swiftEnums.size)
        for ((name, cases) in swiftEnums) {
            val entries = Class.forName("${javaClass.packageName}.$name").enumConstants!!.map { it as Enum<*> }
            assertEquals(name, cases, entries.map { it.javaClass.getMethod("getRawValue").invoke(it) })
        }

        // All 12 error cases of Map3DVertexPageMaskBudgetError.
        val swiftErrorCases = all(
            """(?m)^    case (\w+)""",
            engineSwift.substringAfter("\nenum Map3DVertexPageMaskBudgetError:").substringBefore("\n}\n"),
        ).map { it[0] }.toSet()
        val kotlinErrorCases = Failure::class.java.declaredClasses
            .map { it.simpleName.replaceFirstChar(Char::lowercase) }
            .map { if (it == "sRGBMaskRejected") it else it }
            .toSet()
        assertEquals(12, swiftErrorCases.size)
        assertEquals(swiftErrorCases.map { it.lowercase() }.toSet(), kotlinErrorCases.map { it.lowercase() }.toSet())

        // All 18 structs and their stored properties in order (plus computed properties as getters).
        val swiftStructs = all("""(?s)(?m)^struct (\w+):[^{]*\{(.*?)^\}""", combined)
        assertEquals(18, swiftStructs.size)
        for ((name, body) in swiftStructs) {
            val clazz = Class.forName("${javaClass.packageName}.$name")
            val stored = all("""(?m)^    (?:let|var) (\w+): [^{\n]+$""", body).map { it[0] }
            val kotlinFields = clazz.declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(name, stored, kotlinFields)
            val computed = all("""(?m)^    var (\w+): [^{\n]+\{""", body).map { it[0] }
            val kotlinGetters = clazz.declaredMethods.map { it.name }.toSet()
            for (prop in computed) {
                val getter = "get" + prop.replaceFirstChar(Char::uppercase)
                assertTrue("$name missing getter $getter", getter in kotlinGetters)
            }
        }

        // All static functions on Map3DVertexPageMaskBudgetEngine exist in Kotlin.
        val engineBody = engineSwift.substringAfter("\nenum Map3DVertexPageMaskBudgetEngine {").substringBefore("\n// MARK: - The page packer")
        val swiftFuncs = all("""(?m)^    static func (\w+)\(""", engineBody).map { it[0] }.toSet()
        val kotlinFuncs = Engine::class.java.declaredMethods
            .filter { Modifier.isPublic(it.modifiers) && "$" !in it.name }
            .map { it.name }
            .toSet()
        assertEquals(emptyList<String>(), swiftFuncs.filter { it !in kotlinFuncs })
    }

    /**
     * Exact FNV-1a-64 lock of iOS's two Swift files (without comments and whitespace).
     * When this fails, iOS changed a constant, branch or formula: port the change
     * to Kotlin, re-run decision 2060's standalone Swift verifier for
     * [SWIFT_ANSWERS_SEED_2060] and [SWIFT_ANSWERS_SEED_20602060], then update
     * these hashes.
     */
    @Test
    fun swiftSpecAndEngineHashesMatchPortedRevision() {
        fun stripped(text: String) = text.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertEquals("Map3DVertexPageMaskBudgetSpec.swift changed", IOS_SPEC_HASH, fnv1a64(stripped(specSwift)))
        assertEquals("Map3DVertexPageMaskBudgetEngine.swift changed", IOS_ENGINE_HASH, fnv1a64(stripped(engineSwift)))
    }

    @Test
    fun decision1506AndAuditScriptAgreeWithKotlin() {
        val doc = repository("docs/decisions/1506.md")

        // Constants table in decision 1506.
        val docConstants = all("""(?m)^\| `(\w+)` \| ([\d_,]+) \| (exactMath|metalSpec|gameDefault) \|""", doc)
            .map { listOf(it[0], plain(it[1]).replace(",", ""), it[2]) }
        assertEquals(
            docConstants,
            Registry.constants.map { listOf(it.id, "${it.value}", it.source.rawValue) },
        )

        // Device tiers table in decision 1506.
        val docTiers = all("""(?m)^\| `(ram\w+)` \| (\d+)\+? GB \| (\d+) MiB \| (\d+) MiB \| (\w+) \|""", doc)
            .map { it.toList() }
        assertEquals(
            docTiers,
            Registry.deviceTiers.map { listOf(it.id.rawValue, "${it.minimumRAMGiB}", "${it.softLimitMiB}", "${it.hardLimitMiB}", it.source.rawValue) },
        )

        // Page-length comparison table in decision 1506.
        val docPageLengths = all("""(?m)^\| 頁長 (\d+) \| (\d+) \|""", doc).map { it[0].toLong() to it[1].toLong() }
        val xinyi = Registry.scenario("taipei-xinyi-highrise")!!.building
        val computedPageLengths = listOf(
            Registry.COMPARISON_PAGE_CAPACITY_SMALL,
            Registry.PAGE_VERTEX_CAPACITY,
            Registry.COMPARISON_PAGE_CAPACITY_LARGE,
        ).map { cap -> cap to Engine.packedPageCount(xinyi.quadCount, xinyi.looseTriangleCount, cap) }
        assertEquals(docPageLengths, computedPageLengths)

        // Audit script pinned constants and vertex layouts.
        val audit = repository("tools/map3d-preview/vertex_page_mask_budget_audit.py")
        val auditPinned = all("""(?m)^    "(\w+)": \(([\d_]+), "(\w+)"\),$""", audit)
            .map { listOf(it[0], plain(it[1]), it[2]) }
        assertEquals(
            auditPinned,
            Registry.constants.map { listOf(it.id, "${it.value}", it.source.rawValue) },
        )
        val auditLayouts = all("""(?m)^    "(\w+)": \((\d+), (\d+), (\d+), (\d+)\),$""", audit).map { it.toList() }
        assertEquals(
            auditLayouts,
            Registry.vertexLayouts.map { listOf(it.id.rawValue, "${it.positionBytes}", "${it.normalBytes}", "${it.colorBytes}", "${it.uvBytes}") },
        )
    }

    @Test
    fun specAndEngineArePureIntegerKotlin() {
        val floatTypes = Regex("""\b(Double|Float)\b""")
        for (fileName in listOf("Map3DVertexPageMaskBudgetSpec.kt", "Map3DVertexPageMaskBudgetEngine.kt")) {
            val source = StringsAndWiringTestSources.source(fileName)
            val imports = all("""(?m)^import ([\w.]+)""", source).map { it[0] }
            val forbiddenImports = imports.filterNot {
                it.startsWith("kotlin.math.") || it.startsWith("io.github.a91453.railwaygame.Map3D")
            }
            assertEquals(fileName, emptyList<String>(), forbiddenImports)
            val codeOnly = source
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex(""""(?:\\.|[^"\\])*""""), "\"\"")
                .replace(Regex("""//[^\n]*"""), "")
            assertFalse("$fileName must stay pure integer", floatTypes.containsMatchIn(codeOnly))
        }
    }

    // endregion

    private fun fnv1a64(text: String): String {
        var digest = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) digest = (digest xor byte.toUByte().toULong()) * 0x100_0000_01B3uL
        return digest.toString(16)
    }

    private companion object {
        const val IOS_SPEC_HASH = "b31e72d7f065d85a"
        const val IOS_ENGINE_HASH = "d3c8cae9b408dbb0"

        val SWIFT_ANSWERS_SEED_2060 = mapOf(
            "building" to "95ced0e154f0d31e",
            "mask" to "c4cac4adecacdb48",
            "gate" to "4d7fdd2fa6d3b051",
            "packer" to "a0730d79aaf9ee5f",
        )
        val SWIFT_ANSWERS_SEED_20602060 = mapOf(
            "building" to "a0e6793a2f6d1ceb",
            "mask" to "1dcbc2ec43e121d9",
            "gate" to "c9466acc88bf1650",
            "packer" to "13ddee9306f6576",
        )
    }
}
