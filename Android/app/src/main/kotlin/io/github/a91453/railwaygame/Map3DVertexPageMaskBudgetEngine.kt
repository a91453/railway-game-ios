package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DVertexPageMaskBudgetRegistry as Registry

/*
 * Decision 2060: the Android copy of iOS's decision 1506 integer engine
 * (Sources/GamePresentation/Map3DVertexPageMaskBudgetEngine.swift): 512-vertex
 * building pages with a six-vertex recent window, 16- and 32-bit adaptive
 * indices, R8/RG8/RGBA8 mask textures with exact mip chains, and the device
 * VRAM budget gate.
 *
 * Pure integer arithmetic, no floating point, no renderer, no Android classes:
 * the same inputs give the same bytes, errors and 16 canonical lines as iOS
 * and `tools/map3d-preview/vertex_page_mask_budget_audit.py`. Where an integer
 * operation would overflow 64 bits and trap in Swift, this throws
 * `ArithmeticException` instead of silently wrapping.
 */

/**
 * Why a budget question has no answer. Nothing is clamped or truncated
 * silently: a count that does not fit is an error.
 */
internal sealed interface Map3DVertexPageMaskBudgetError {
    data class NegativeCount(val field: String, val value: Long) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "negativeCount(field: \"$field\", value: $value)"
    }

    /** A page must hold at least one quad, a whole number of quads, and fit page-local 16-bit indices. */
    data class InvalidPageCapacity(val capacity: Long) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "invalidPageCapacity($capacity)"
    }

    data class InvalidRecentWindow(val recentWindow: Long) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "invalidRecentWindow($recentWindow)"
    }

    /** The vertices of one draw do not fit the index width asked for. */
    data class IndexOverflow(val vertexCount: Long, val limit: Long) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "indexOverflow(vertexCount: $vertexCount, limit: $limit)"
    }

    data class InvalidMaskEdge(val edgeTexels: Long) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "invalidMaskEdge($edgeTexels)"
    }

    /** Masks are linear data; an sRGB texture would bend the coverage. */
    data object SRGBMaskRejected : Map3DVertexPageMaskBudgetError {
        override fun toString() = "sRGBMaskRejected"
    }

    /** Only the top-left origin, north up, is accepted. */
    data class OrientationRejected(val orientation: Map3DMaskOrientation) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "orientationRejected(${orientation.rawValue})"
    }

    data class DuplicateMaskChannel(val channel: Map3DMaskChannel) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "duplicateMaskChannel(${channel.rawValue})"
    }

    data class CoverageOutOfRange(
        val channel: Map3DMaskChannel,
        val covered: Long,
        val texels: Long,
    ) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "coverageOutOfRange(channel: ${channel.rawValue}, covered: $covered, texels: $texels)"
    }

    data class InvalidResidentTiles(val residentTiles: Long) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "invalidResidentTiles($residentTiles)"
    }

    data class UnknownScenario(val scenarioID: String) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "unknownScenario(\"$scenarioID\")"
    }

    data class UnknownTier(val tierID: Map3DDeviceMemoryTierID) : Map3DVertexPageMaskBudgetError {
        override fun toString() = "unknownTier(${tierID.rawValue})"
    }
}

/** What Swift throws as [Map3DVertexPageMaskBudgetError] itself. */
internal class Map3DVertexPageMaskBudgetException(
    val error: Map3DVertexPageMaskBudgetError,
) : Exception(error.toString())

// Results

/** A tile's buildings in bytes. */
internal data class Map3DBuildingMeshBudget(
    val vertexCount: Long,
    val indexCount: Long,
    val pageCount: Long,
    val indexWidth: Map3DIndexWidth,
    val drawCalls: Long,
    /** Corners the recent window resolved to a vertex already written. */
    val windowDedupSavedVertices: Long,
    val vertexBufferBytes: Long,
    val indexBufferBytes: Long,
    /** One vertex buffer and one index buffer per tile (none when empty). */
    val bufferAllocations: Long,
    /** Both buffers, each rounded up to the allocation alignment. */
    val alignedBytes: Long,
    /** The same topology as `legacyFloat32` vertices and 32-bit indices. */
    val legacyBytes: Long,
    val savedBytes: Long,
    /** `savedBytes` per thousand of `legacyBytes`, rounded down. */
    val savedPermille: Long,
)

/** A tile's mask texture in bytes. */
internal data class Map3DMaskTextureBudget(
    val format: Map3DMaskTextureFormat,
    val activeChannels: List<Map3DMaskChannel>,
    val emptyChannelsDropped: Long,
    /** Slots the format stores that no channel uses (three masks in RGBA8). */
    val wastedChannelSlots: Long,
    val mipLevels: Long,
    /** The exact sum of every level's texels times the bytes per texel. */
    val rawBytes: Long,
    /** The `4/3` rule of thumb, rounded down, for comparison only. */
    val approximateMipBytes: Long,
    val alignedBytes: Long,
    /** What dropping the empty channels saved against the format every declared channel would have needed. */
    val emptyChannelSavedBytes: Long,
)

internal enum class Map3DBudgetGateStatus(val rawValue: String) {
    WITHIN_BUDGET("withinBudget"),
    PRESSURE_WARNING("pressureWarning"),
    EXCEEDED("exceeded"),
}

/** The downgrades the gate tries, in this order, each at most once, until the total is within the soft limit. */
internal enum class Map3DBudgetDowngradeAction(val rawValue: String) {
    DROP_MASK_MIPMAPS("dropMaskMipmaps"),
    HALVE_MASK_RESOLUTION("halveMaskResolution"),
    SWITCH_TO_PER_PAGE_UINT16("switchToPerPageUInt16"),
    TRIM_RESIDENT_RING("trimResidentRing"),
}

internal data class Map3DBudgetGateResult(
    val scenarioID: String,
    val tier: Map3DDeviceMemoryTierID,
    val buildingBytesPerTile: Long,
    val maskBytesPerTile: Long,
    val totalBytes: Long,
    val status: Map3DBudgetGateStatus,
    val actions: List<Map3DBudgetDowngradeAction>,
    val projectedBytes: Long,
    val projectedStatus: Map3DBudgetGateStatus,
)

// The engine

/**
 * Decision 1506's arithmetic: integers only, the same answer on every
 * platform, every number read from [Map3DVertexPageMaskBudgetRegistry].
 */
internal object Map3DVertexPageMaskBudgetEngine {
    private fun refuse(error: Map3DVertexPageMaskBudgetError): Nothing =
        throw Map3DVertexPageMaskBudgetException(error)

    private fun add(a: Long, b: Long): Long = Math.addExact(a, b)
    private fun sub(a: Long, b: Long): Long = Math.subtractExact(a, b)
    private fun mul(a: Long, b: Long): Long = Math.multiplyExact(a, b)

    // Integer helpers

    /** `ceil(numerator / denominator)` for a numerator of zero or more and a positive denominator. */
    fun ceilDiv(numerator: Long, denominator: Long): Long =
        sub(add(numerator, denominator), 1L) / denominator

    /** `bytes` rounded up to a whole number of `alignment`; zero stays zero (no allocation). */
    fun alignUp(bytes: Long, alignment: Long = Registry.ALLOCATION_ALIGNMENT_BYTES): Long =
        if (bytes == 0L) 0L else mul(ceilDiv(bytes, alignment), alignment)

    // Pages and indices

    /** Pages for a vertex count when vertices can fill every slot. */
    fun pageCount(vertexCount: Long, pageCapacity: Long = Registry.PAGE_VERTEX_CAPACITY): Long =
        ceilDiv(vertexCount, pageCapacity)

    fun validatePageCapacity(capacity: Long) {
        val quadVertices = 4L
        if (capacity < quadVertices || capacity % quadVertices != 0L || capacity > Registry.UINT16_VERTEX_LIMIT) {
            refuse(Map3DVertexPageMaskBudgetError.InvalidPageCapacity(capacity))
        }
    }

    /**
     * Pages [Map3DVertexPagePacker] fills with [quads] independent quads
     * followed by [looseTriangles] triangles: a triangle never splits across
     * pages, so a page of loose triangles keeps `capacity / 3` of them.
     */
    fun packedPageCount(
        quads: Long,
        looseTriangles: Long,
        pageCapacity: Long = Registry.PAGE_VERTEX_CAPACITY,
    ): Long {
        validatePageCapacity(pageCapacity)
        if (quads < 0L) refuse(Map3DVertexPageMaskBudgetError.NegativeCount("quads", quads))
        if (looseTriangles < 0L) refuse(Map3DVertexPageMaskBudgetError.NegativeCount("looseTriangles", looseTriangles))
        val quadsPerPage = pageCapacity / 4L
        var pages = quads / quadsPerPage
        val rest = quads % quadsPerPage
        var used = 0L
        if (rest > 0L) {
            pages = add(pages, 1L)
            used = mul(4L, rest)
        }
        var triangles = looseTriangles
        if (triangles > 0L && used > 0L) {
            triangles = sub(triangles, min(sub(pageCapacity, used) / 3L, triangles))
        }
        if (triangles > 0L) {
            pages = add(pages, ceilDiv(triangles, pageCapacity / 3L))
        }
        return pages
    }

    /**
     * The index width a draw of [vertexCount] vertices needs. Per-page draws
     * are always 16-bit; a merged draw is 16-bit up to 65,535 vertices
     * (`0xFFFF` stays the restart value) and 32-bit beyond; a forced 16-bit
     * merged draw beyond that is an error, never a truncation.
     */
    fun indexWidth(vertexCount: Long, drawMode: Map3DBuildingDrawMode): Map3DIndexWidth {
        if (vertexCount < 0L) refuse(Map3DVertexPageMaskBudgetError.NegativeCount("vertexCount", vertexCount))
        return when (drawMode) {
            Map3DBuildingDrawMode.PER_PAGE_UINT16 -> Map3DIndexWidth.UINT16
            Map3DBuildingDrawMode.MERGED_ADAPTIVE, Map3DBuildingDrawMode.MERGED_FORCED_UINT16 -> {
                if (vertexCount > Registry.UINT32_VERTEX_LIMIT) {
                    refuse(Map3DVertexPageMaskBudgetError.IndexOverflow(vertexCount, Registry.UINT32_VERTEX_LIMIT))
                }
                if (vertexCount <= Registry.UINT16_VERTEX_LIMIT) return Map3DIndexWidth.UINT16
                if (drawMode != Map3DBuildingDrawMode.MERGED_ADAPTIVE) {
                    refuse(Map3DVertexPageMaskBudgetError.IndexOverflow(vertexCount, Registry.UINT16_VERTEX_LIMIT))
                }
                Map3DIndexWidth.UINT32
            }
        }
    }

    fun stride(id: Map3DVertexLayoutID, includesUV: Boolean): Long =
        Registry.layout(id)?.stride(includesUV) ?: 0L

    /** The bytes of a tile's buildings in the quantized layout, beside the float32 baseline. */
    fun evaluateBuilding(
        load: Map3DBuildingMeshLoad,
        pageCapacity: Long = Registry.PAGE_VERTEX_CAPACITY,
        alignment: Long = Registry.ALLOCATION_ALIGNMENT_BYTES,
    ): Map3DBuildingMeshBudget {
        val pages = packedPageCount(load.quadCount, load.looseTriangleCount, pageCapacity)
        val vertices = add(mul(4L, load.quadCount), mul(3L, load.looseTriangleCount))
        val indices = add(mul(6L, load.quadCount), mul(3L, load.looseTriangleCount))
        val width = indexWidth(vertices, load.drawMode)
        val draws = when (load.drawMode) {
            Map3DBuildingDrawMode.PER_PAGE_UINT16 -> pages
            Map3DBuildingDrawMode.MERGED_ADAPTIVE, Map3DBuildingDrawMode.MERGED_FORCED_UINT16 ->
                if (vertices > 0L) 1L else 0L
        }
        val vertexBytes = mul(vertices, stride(Map3DVertexLayoutID.PACKED_QUANTIZED8, load.includesUV))
        val indexBytes = mul(indices, width.bytes)
        val legacy = add(
            mul(vertices, stride(Map3DVertexLayoutID.LEGACY_FLOAT32, load.includesUV)),
            mul(indices, Map3DIndexWidth.UINT32.bytes),
        )
        val saved = sub(sub(legacy, vertexBytes), indexBytes)
        return Map3DBuildingMeshBudget(
            vertexCount = vertices,
            indexCount = indices,
            pageCount = pages,
            indexWidth = width,
            drawCalls = draws,
            windowDedupSavedVertices = mul(2L, load.quadCount),
            vertexBufferBytes = vertexBytes,
            indexBufferBytes = indexBytes,
            bufferAllocations = (if (vertexBytes > 0L) 1L else 0L) + (if (indexBytes > 0L) 1L else 0L),
            alignedBytes = add(alignUp(vertexBytes, alignment), alignUp(indexBytes, alignment)),
            legacyBytes = legacy,
            savedBytes = saved,
            savedPermille = if (legacy > 0L) mul(saved, 1000L) / legacy else 0L,
        )
    }

    // Masks

    /** The narrowest format holding [activeChannelCount] masks. */
    fun selectFormat(activeChannelCount: Long): Map3DMaskTextureFormat = when {
        activeChannelCount <= 0L -> Map3DMaskTextureFormat.NONE
        activeChannelCount == 1L -> Map3DMaskTextureFormat.R8_UNORM
        activeChannelCount == 2L -> Map3DMaskTextureFormat.RG8_UNORM
        else -> Map3DMaskTextureFormat.RGBA8_UNORM
    }

    /** Texels of a square texture and, when mipmapped, every level down to 1x1, added exactly. */
    fun mipTexelCount(edge: Long, mipmapped: Boolean): Long {
        var total = 0L
        var size = edge
        while (size > 0L) {
            total = add(total, mul(size, size))
            if (!mipmapped || size == 1L) break
            size /= 2L
        }
        return total
    }

    /** Levels of a power-of-two square texture. */
    fun mipLevelCount(edge: Long, mipmapped: Boolean): Long {
        if (edge <= 0L) return 0L
        return if (mipmapped) (Long.SIZE_BITS - edge.countLeadingZeroBits()).toLong() else 1L
    }

    fun evaluateMask(
        request: Map3DMaskTextureRequest,
        alignment: Long = Registry.ALLOCATION_ALIGNMENT_BYTES,
    ): Map3DMaskTextureBudget {
        if (request.edgeTexels !in Registry.maskEdges) {
            refuse(Map3DVertexPageMaskBudgetError.InvalidMaskEdge(request.edgeTexels))
        }
        if (request.colorSpace != Map3DMaskColorSpace.LINEAR) {
            refuse(Map3DVertexPageMaskBudgetError.SRGBMaskRejected)
        }
        if (request.orientation != Map3DMaskOrientation.NORTH_UP_TOP_LEFT_ORIGIN) {
            refuse(Map3DVertexPageMaskBudgetError.OrientationRejected(request.orientation))
        }
        val texelsPerLevel = mul(request.edgeTexels, request.edgeTexels)
        val seen = mutableListOf<Map3DMaskChannel>()
        for (coverage in request.channels) {
            if (coverage.channel in seen) {
                refuse(Map3DVertexPageMaskBudgetError.DuplicateMaskChannel(coverage.channel))
            }
            seen.add(coverage.channel)
            if (coverage.coveredTexels < 0L || coverage.coveredTexels > texelsPerLevel) {
                refuse(
                    Map3DVertexPageMaskBudgetError.CoverageOutOfRange(
                        channel = coverage.channel,
                        covered = coverage.coveredTexels,
                        texels = texelsPerLevel,
                    ),
                )
            }
        }
        val active = request.channels.filter { it.coveredTexels > 0L }.map { it.channel }
        val activeCount = active.size.toLong()
        val format = selectFormat(activeCount)
        val declared = selectFormat(request.channels.size.toLong())
        val texels = mipTexelCount(request.edgeTexels, request.mipmapped)
        val raw = mul(texels, format.bytesPerTexel)
        val aligned = alignUp(raw, alignment)
        val baseBytes = mul(texelsPerLevel, format.bytesPerTexel)
        return Map3DMaskTextureBudget(
            format = format,
            activeChannels = active,
            emptyChannelsDropped = request.channels.size.toLong() - activeCount,
            wastedChannelSlots = format.channelSlots - activeCount,
            mipLevels = if (format == Map3DMaskTextureFormat.NONE) 0L else mipLevelCount(request.edgeTexels, request.mipmapped),
            rawBytes = raw,
            approximateMipBytes = if (request.mipmapped) mul(baseBytes, 4L) / 3L else baseBytes,
            alignedBytes = aligned,
            emptyChannelSavedBytes = sub(alignUp(mul(texels, declared.bytesPerTexel), alignment), aligned),
        )
    }

    // The gate

    fun status(totalBytes: Long, tier: Map3DDeviceMemoryTier): Map3DBudgetGateStatus {
        if (totalBytes <= tier.softLimitBytes) return Map3DBudgetGateStatus.WITHIN_BUDGET
        if (totalBytes <= tier.hardLimitBytes) return Map3DBudgetGateStatus.PRESSURE_WARNING
        return Map3DBudgetGateStatus.EXCEEDED
    }

    private fun tileBytes(building: Map3DBuildingMeshLoad, mask: Map3DMaskTextureRequest): Pair<Long, Long> {
        val buildingBytes = evaluateBuilding(building).alignedBytes
        val maskBytes = evaluateMask(mask).alignedBytes
        return buildingBytes to maskBytes
    }

    /** The resident tiles' buildings and masks against a device tier, and the downgrades that bring them back under the soft limit. */
    fun evaluateGate(scenario: Map3DBudgetScenario, tier: Map3DDeviceMemoryTier): Map3DBudgetGateResult {
        if (scenario.residentTiles < 1L) {
            refuse(Map3DVertexPageMaskBudgetError.InvalidResidentTiles(scenario.residentTiles))
        }
        val (buildingPerTile, maskPerTile) = tileBytes(scenario.building, scenario.mask)
        val total = mul(scenario.residentTiles, add(buildingPerTile, maskPerTile))
        val initial = status(total, tier)
        var building = scenario.building
        var mask = scenario.mask
        var tiles = scenario.residentTiles
        var projected = total
        val actions = mutableListOf<Map3DBudgetDowngradeAction>()
        if (initial != Map3DBudgetGateStatus.WITHIN_BUDGET) {
            for (action in Map3DBudgetDowngradeAction.entries) {
                if (projected <= tier.softLimitBytes) break
                val maskBudget = evaluateMask(mask)
                when (action) {
                    Map3DBudgetDowngradeAction.DROP_MASK_MIPMAPS -> {
                        if (!mask.mipmapped || maskBudget.format == Map3DMaskTextureFormat.NONE) continue
                        mask = Map3DMaskTextureRequest(
                            edgeTexels = mask.edgeTexels,
                            mipmapped = false,
                            colorSpace = mask.colorSpace,
                            orientation = mask.orientation,
                            channels = mask.channels,
                        )
                    }
                    Map3DBudgetDowngradeAction.HALVE_MASK_RESOLUTION -> {
                        if (maskBudget.format == Map3DMaskTextureFormat.NONE || mask.edgeTexels <= Registry.MASK_MINIMUM_EDGE_AFTER_HALVING) {
                            continue
                        }
                        val channels = mask.channels.map {
                            Map3DMaskChannelCoverage(channel = it.channel, coveredTexels = ceilDiv(it.coveredTexels, 4L))
                        }
                        mask = Map3DMaskTextureRequest(
                            edgeTexels = mask.edgeTexels / 2L,
                            mipmapped = mask.mipmapped,
                            colorSpace = mask.colorSpace,
                            orientation = mask.orientation,
                            channels = channels,
                        )
                    }
                    Map3DBudgetDowngradeAction.SWITCH_TO_PER_PAGE_UINT16 -> {
                        if (building.drawMode != Map3DBuildingDrawMode.MERGED_ADAPTIVE ||
                            evaluateBuilding(building).indexWidth != Map3DIndexWidth.UINT32
                        ) {
                            continue
                        }
                        building = Map3DBuildingMeshLoad(
                            quadCount = building.quadCount,
                            looseTriangleCount = building.looseTriangleCount,
                            includesUV = building.includesUV,
                            drawMode = Map3DBuildingDrawMode.PER_PAGE_UINT16,
                        )
                    }
                    Map3DBudgetDowngradeAction.TRIM_RESIDENT_RING -> {
                        if (tiles <= 1L) continue
                        tiles = max(
                            1L,
                            mul(tiles, Registry.RESIDENT_RING_TRIM_NUMERATOR) / Registry.RESIDENT_RING_TRIM_DENOMINATOR,
                        )
                    }
                }
                actions.add(action)
                val (newBuildingBytes, newMaskBytes) = tileBytes(building, mask)
                projected = mul(tiles, add(newBuildingBytes, newMaskBytes))
            }
        }
        return Map3DBudgetGateResult(
            scenarioID = scenario.id,
            tier = tier.id,
            buildingBytesPerTile = buildingPerTile,
            maskBytesPerTile = maskPerTile,
            totalBytes = total,
            status = initial,
            actions = actions,
            projectedBytes = projected,
            projectedStatus = status(projected, tier),
        )
    }

    fun evaluateGate(scenarioID: String, tierID: Map3DDeviceMemoryTierID): Map3DBudgetGateResult {
        val scenario = Registry.scenario(scenarioID) ?: refuse(Map3DVertexPageMaskBudgetError.UnknownScenario(scenarioID))
        val tier = Registry.tier(tierID) ?: refuse(Map3DVertexPageMaskBudgetError.UnknownTier(tierID))
        return evaluateGate(scenario, tier)
    }

    // The 16 reference cases

    fun line(reference: Map3DVertexPageReferenceCase): String {
        val r = evaluateBuilding(reference.load)
        return "${reference.id} vertices=${r.vertexCount} pages=${r.pageCount} index=${r.indexWidth.rawValue} draws=${r.drawCalls} " +
            "vertexBytes=${r.vertexBufferBytes} indexBytes=${r.indexBufferBytes} alignedBytes=${r.alignedBytes} " +
            "legacyBytes=${r.legacyBytes} savedPermille=${r.savedPermille}"
    }

    fun line(reference: Map3DMaskReferenceCase): String {
        val r = evaluateMask(reference.request)
        return "${reference.id} format=${r.format.rawValue} mipLevels=${r.mipLevels} rawBytes=${r.rawBytes} " +
            "alignedBytes=${r.alignedBytes} emptyDropped=${r.emptyChannelsDropped} wastedSlots=${r.wastedChannelSlots} " +
            "savedBytes=${r.emptyChannelSavedBytes}"
    }

    fun line(reference: Map3DBudgetReferenceCase): String {
        val r = evaluateGate(reference.scenarioID, reference.tier)
        val actions = if (r.actions.isEmpty()) "none" else r.actions.joinToString(",") { it.rawValue }
        return "${reference.id} total=${r.totalBytes} status=${r.status.rawValue} actions=$actions " +
            "projected=${r.projectedBytes} projectedStatus=${r.projectedStatus.rawValue}"
    }

    /** The 16 canonical lines, vertex cases, then mask cases, then budget cases: what the decision's text block and the audit print. */
    fun referenceLines(): List<String> = buildList {
        for (reference in Registry.vertexCases) add(line(reference))
        for (reference in Registry.maskCases) add(line(reference))
        for (reference in Registry.budgetCases) add(line(reference))
    }

    /** The lines the registry expects, in the same order. */
    fun expectedReferenceLines(): List<String> =
        Registry.vertexCases.map { "${it.id} ${it.expected}" } +
            Registry.maskCases.map { "${it.id} ${it.expected}" } +
            Registry.budgetCases.map { "${it.id} ${it.expected}" }

    /** Every reference case whose recomputed line differs from its expected one; empty when all 16 agree. */
    fun referenceProblems(): List<String> = referenceProblems(
        vertexCases = Registry.vertexCases,
        maskCases = Registry.maskCases,
        budgetCases = Registry.budgetCases,
    )

    internal fun referenceProblems(
        vertexCases: List<Map3DVertexPageReferenceCase>,
        maskCases: List<Map3DMaskReferenceCase>,
        budgetCases: List<Map3DBudgetReferenceCase>,
    ): List<String> {
        val expected = vertexCases.map { "${it.id} ${it.expected}" } +
            maskCases.map { "${it.id} ${it.expected}" } +
            budgetCases.map { "${it.id} ${it.expected}" }
        return try {
            val actual = buildList {
                for (reference in vertexCases) add(line(reference))
                for (reference in maskCases) add(line(reference))
                for (reference in budgetCases) add(line(reference))
            }
            if (actual.size != expected.size) {
                listOf("${actual.size} lines, expected ${expected.size}")
            } else {
                actual.zip(expected).mapNotNull { (got, want) ->
                    if (got == want) null else "got $got, expected $want"
                }
            }
        } catch (e: Map3DVertexPageMaskBudgetException) {
            listOf(e.error.toString())
        }
    }
}

// The page packer

/** A vertex as the packer compares it: position in millimetres (the GPU keeps float32 metres), SNORM8 normal, RGBA8 colour and a material. */
internal data class Map3DPackedVertexKey(
    val xMillimetres: Int,
    val yMillimetres: Int,
    val zMillimetres: Int,
    val normalX: Byte,
    val normalY: Byte,
    val normalZ: Byte,
    val rgba: UInt,
    val material: UShort,
) {
    fun sharesPosition(other: Map3DPackedVertexKey): Boolean =
        xMillimetres == other.xMillimetres && yMillimetres == other.yMillimetres && zMillimetres == other.zMillimetres
}

internal data class Map3DPackedTriangle(
    val a: Map3DPackedVertexKey,
    val b: Map3DPackedVertexKey,
    val c: Map3DPackedVertexKey,
) {
    val corners: List<Map3DPackedVertexKey> get() = listOf(a, b, c)
}

/** One page: at most the page capacity of vertices, indices local to it. */
internal data class Map3DVertexPage(
    val vertices: List<Map3DPackedVertexKey>,
    val indices: List<UShort>,
)

internal data class Map3DVertexPackResult(
    val pages: List<Map3DVertexPage>,
    /** Corners resolved to a vertex already in the page by the window. */
    val windowHits: Long,
    /** Corners written again because the window held a vertex at the same position with another normal, colour or material: hard edges stay. */
    val hardEdgeRejections: Long,
    /** Corners the window held on the page before, written once into the new page so later corners on the seam reuse them. */
    val seamReemits: Long,
) {
    val vertexCount: Long get() = pages.sumOf { it.vertices.size.toLong() }
    val indexCount: Long get() = pages.sumOf { it.indices.size.toLong() }
}

/**
 * Packs triangles into pages, comparing each corner only with the last
 * [recentWindow] vertices written (constant work per corner). Only an exact
 * match of position, normal, colour and material is merged; a triangle never
 * splits across pages.
 */
internal data class Map3DVertexPagePacker(
    val pageCapacity: Long = Registry.PAGE_VERTEX_CAPACITY,
    val recentWindow: Long = Registry.RECENT_WINDOW,
) {
    init {
        Map3DVertexPageMaskBudgetEngine.validatePageCapacity(pageCapacity)
        if (recentWindow < 0L) {
            throw Map3DVertexPageMaskBudgetException(Map3DVertexPageMaskBudgetError.InvalidRecentWindow(recentWindow))
        }
    }

    private data class WindowEntry(
        val page: Int,
        val local: Int,
        val key: Map3DPackedVertexKey,
    )

    fun pack(triangles: List<Map3DPackedTriangle>): Map3DVertexPackResult {
        val pages = mutableListOf<Map3DVertexPage>()
        var currentVertices = mutableListOf<Map3DPackedVertexKey>()
        var currentIndices = mutableListOf<UShort>()
        var pageNumber = 0
        val window = ArrayDeque<WindowEntry>()
        var hits = 0L
        var hardEdges = 0L
        var seams = 0L

        fun find(key: Map3DPackedVertexKey, entries: List<WindowEntry>): Int? =
            entries.lastOrNull { it.page == pageNumber && it.key == key }?.local

        // The writes a triangle needs, found by running it on a copy of the
        // window: a vertex the window drops while the triangle is written is
        // written again, so counting the misses beforehand is not enough.
        fun writesNeeded(corners: List<Map3DPackedVertexKey>): Int {
            val entries = ArrayDeque(window)
            var writes = 0
            for (corner in corners) {
                if (find(corner, entries) == null) {
                    entries.addLast(WindowEntry(page = pageNumber, local = currentVertices.size + writes, key = corner))
                    writes += 1
                    if (entries.size.toLong() > recentWindow) entries.removeFirst()
                }
            }
            return writes
        }

        for (triangle in triangles) {
            val corners = triangle.corners
            if (currentVertices.size.toLong() + writesNeeded(corners).toLong() > pageCapacity) {
                pages.add(Map3DVertexPage(vertices = currentVertices, indices = currentIndices))
                currentVertices = mutableListOf()
                currentIndices = mutableListOf()
                pageNumber += 1
            }
            for (corner in corners) {
                val local = find(corner, window)
                if (local != null) {
                    hits += 1L
                    currentIndices.add(local.toUShort())
                    continue
                }
                if (window.any { it.key == corner }) {
                    seams += 1L
                } else if (window.any { it.key.sharesPosition(corner) }) {
                    hardEdges += 1L
                }
                val writtenLocal = currentVertices.size
                currentVertices.add(corner)
                currentIndices.add(writtenLocal.toUShort())
                window.addLast(WindowEntry(page = pageNumber, local = writtenLocal, key = corner))
                if (window.size.toLong() > recentWindow) window.removeFirst()
            }
        }
        if (currentIndices.isNotEmpty()) {
            pages.add(Map3DVertexPage(vertices = currentVertices, indices = currentIndices))
        }
        return Map3DVertexPackResult(
            pages = pages,
            windowHits = hits,
            hardEdgeRejections = hardEdges,
            seamReemits = seams,
        )
    }
}
