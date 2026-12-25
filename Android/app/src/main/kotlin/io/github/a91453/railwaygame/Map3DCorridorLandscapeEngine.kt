package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sign
import kotlin.math.sqrt
import kotlin.math.truncate

/*
 * Decision 2052: the Android copy of iOS's decision 1493 engine
 * (Sources/GamePresentation/Map3DCorridorLandscapeEngine.swift): a field outline
 * quantized to a low-polygon parcel, its tone in the month's patchwork, a chunk's
 * bytes and triangles and the mode they allow, the clearances that keep fields,
 * trees and piers off the line and out of the river's channel, and the checker
 * the whole specification has to pass. The same answers from the same inputs.
 *
 * Integers throughout but for a parcel's inset, whose doubles are worked out in
 * Swift's order and rounded back to centimetres as Swift rounds. Where Swift's
 * Int would overflow and stop the app, a Long wraps round; a map's centimetres
 * are far from it.
 */

/** A point on the ground, in centimetres (x east, z north). */
internal data class Map3DCorridorPoint(val x: Long, val z: Long)

/**
 * A field parcel kept for drawing: its outline (counter-clockwise, at most the
 * rules' corners), the outline inset by the bund, and its seed.
 */
internal data class Map3DCorridorParcel(
    val seed: ULong,
    val outline: List<Map3DCorridorPoint>,
    val inset: List<Map3DCorridorPoint>,
    val insetCentimetres: Long,
    val areaSquareMetres: Long,
)

/** What became of a field outline; [parcel] is `null` unless it was kept. */
internal sealed interface Map3DCorridorParcelOutcome {
    val parcel: Map3DCorridorParcel? get() = null

    data class Kept(override val parcel: Map3DCorridorParcel) : Map3DCorridorParcelOutcome

    /** Smaller than the rules' least area: noise. */
    data class TooSmall(val areaSquareMetres: Long) : Map3DCorridorParcelOutcome

    /** Fewer than three distinct corners, or no area. */
    data object Degenerate : Map3DCorridorParcelOutcome

    /** Too thin for its bund: the inset turned inside out. */
    data object CollapsedByInset : Map3DCorridorParcelOutcome
}

/** A chunk's estimated bytes and triangles, and how it may be drawn. */
internal data class Map3DCorridorChunkEstimate(
    val parcelCount: Long,
    val vertexCount: Long,
    val encodedBytes: Long,
    val nearTriangles: Long,
    val farTriangles: Long,
    val mode: Map3DCorridorChunkMode,
)

/** What stands beside the line. */
internal sealed interface Map3DCorridorPlanting {
    /** A field parcel; the distance given is its nearest edge's. */
    data object Parcel : Map3DCorridorPlanting

    /** A tree; the distance given is its trunk's. */
    data class Tree(
        val kind: Map3DCorridorTreeKind,
        val heightCentimetres: Long,
        val crownRadiusCentimetres: Long,
    ) : Map3DCorridorPlanting
}

/** Whether something may stand where it was asked to. */
internal enum class Map3DCorridorClearanceVerdict(val rawValue: String) {
    ALLOWED("allowed"),

    /** Within the setback of a line on the ground. */
    TOO_CLOSE_TO_LINE("tooCloseToLine"),

    /** A tree tall enough to grow into the deck's underside. */
    WOULD_PIERCE_DECK("wouldPierceDeck"),

    /** On a pier's footprint. */
    ON_PIER_FOOTPRINT("onPierFootprint"),
}

internal object Map3DCorridorLandscapeEngine {
    // Hashing

    /** SplitMix64's finaliser: the same on every platform. */
    fun mix(value: ULong): ULong {
        var z = value + 0x9E37_79B9_7F4A_7C15uL
        z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
        z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
        return z xor (z shr 31)
    }

    const val TONE_SALT = 0x746F_6E65uL
    const val INSET_SALT = 0x6275_6E64uL

    /** The seed of the [index]th parcel of chunk ([column], [row]). */
    fun parcelSeed(column: Long, row: Long, index: Long): ULong {
        val c = mix(column.toULong())
        val r = mix(row.toULong() xor 0x5265_6769_6F6EuL)
        return mix(c xor (r * 31uL) xor index.toULong())
    }

    // Seasonal tones

    /**
     * The tone of the parcel [seed] in [month] under [calendar]. The parcel's
     * draw depends on its seed alone, so a field planted early stays early
     * through the year, and only the month's weights move it.
     */
    fun tone(seed: ULong, month: Long, calendar: Map3DCorridorCropCalendar): Map3DCorridorParcelTone =
        tone((mix(seed xor TONE_SALT) % 100uL).toLong(), calendar.weights(month))

    /** The tone whose share of [weights] the [draw] (0..99) falls in. */
    fun tone(draw: Long, weights: List<Long>): Map3DCorridorParcelTone {
        var running = 0L
        for (index in weights.indices) {
            running += weights[index]
            if (draw < running) Map3DCorridorParcelTone.entries.getOrNull(index)?.let { return it }
        }
        // Only for a table whose weights do not reach 100 (the checker's).
        return Map3DCorridorParcelTone.entries.getOrNull(weights.indexOfLast { it > 0 }) ?: Map3DCorridorParcelTone.PLOUGHED_SOIL
    }

    /** How many of [seeds] take each tone (index 0..7) in [month]. */
    fun toneCounts(seeds: List<ULong>, month: Long, calendar: Map3DCorridorCropCalendar): List<Int> {
        val counts = IntArray(Map3DCorridorParcelTone.entries.size)
        for (seed in seeds) counts[tone(seed, month, calendar).ordinal] += 1
        return counts.toList()
    }

    // Parcels

    /** Twice the signed area of [points] (positive counter-clockwise), in cm². */
    fun doubledArea(points: List<Map3DCorridorPoint>): Long {
        if (points.size < 3) return 0
        var sum = 0L
        for (i in points.indices) {
            val a = points[i]
            val b = points[(i + 1) % points.size]
            sum += a.x * b.z - b.x * a.z
        }
        return sum
    }

    /** Twice the area of the triangle a corner makes with its neighbours. */
    private fun cornerWeight(points: List<Map3DCorridorPoint>, i: Int): Long {
        val n = points.size
        val p = points[(i + n - 1) % n]
        val v = points[i]
        val q = points[(i + 1) % n]
        return abs((v.x - p.x) * (q.z - v.z) - (v.z - p.z) * (q.x - v.x))
    }

    /** [points] with repeated corners (and a closing copy of the first) removed. */
    private fun distinctCorners(points: List<Map3DCorridorPoint>): List<Map3DCorridorPoint> {
        val result = ArrayList<Map3DCorridorPoint>(points.size)
        for (point in points) if (result.lastOrNull() != point) result.add(point)
        while (result.size > 1 && result[0] == result[result.size - 1]) result.removeAt(result.size - 1)
        return result
    }

    /**
     * Corners on a straight edge removed, then the corners that add the least
     * area (Visvalingam's rule; the first of equals) until at most
     * [maximumVertices] are left.
     */
    fun simplify(points: List<Map3DCorridorPoint>, maximumVertices: Long): List<Map3DCorridorPoint> {
        val result = points.toMutableList()
        while (result.size > 3) {
            val straight = result.indices.firstOrNull { cornerWeight(result, it) == 0L } ?: break
            result.removeAt(straight)
        }
        val cap = max(3L, maximumVertices)
        while (result.size > cap) {
            var best = 0
            var bestWeight = Long.MAX_VALUE
            for (i in result.indices) {
                val weight = cornerWeight(result, i)
                if (weight < bestWeight) {
                    best = i
                    bestWeight = weight
                }
            }
            result.removeAt(best)
        }
        return result
    }

    /** The parcel [seed]'s bund width, within the rules' range. */
    fun insetCentimetres(seed: ULong, rules: Map3DCorridorParcelRules): Long {
        val low = min(rules.minimumInsetCentimetres, rules.maximumInsetCentimetres)
        val high = max(rules.minimumInsetCentimetres, rules.maximumInsetCentimetres)
        return low + (mix(seed xor INSET_SALT) % (high - low + 1).toULong()).toLong()
    }

    /** Swift's `rounded()`: a half goes away from zero. Kotlin's `round` takes it to the even number. */
    private fun rounded(value: Double): Long {
        val whole = truncate(value)
        return (if (abs(value - whole) >= 0.5) whole + sign(value) else whole).toLong()
    }

    /**
     * The counter-clockwise [points] moved in by [distance], each corner along
     * its mitre (at most [miterLimit] times the distance); `null` when an edge
     * turns round or the parcel has no area left.
     */
    fun inset(points: List<Map3DCorridorPoint>, distance: Long, miterLimit: Long): List<Map3DCorridorPoint>? {
        val n = points.size
        if (n < 3 || distance < 0) return null
        val d = distance.toDouble()
        val limit = max(1L, miterLimit).toDouble() * d
        val moved = ArrayList<Map3DCorridorPoint>(n)
        for (i in 0 until n) {
            val p = points[(i + n - 1) % n]
            val v = points[i]
            val q = points[(i + 1) % n]
            val e1x = (v.x - p.x).toDouble()
            val e1z = (v.z - p.z).toDouble()
            val e2x = (q.x - v.x).toDouble()
            val e2z = (q.z - v.z).toDouble()
            val l1 = sqrt(e1x * e1x + e1z * e1z)
            val l2 = sqrt(e2x * e2x + e2z * e2z)
            if (!(l1 > 0 && l2 > 0)) return null
            val n1x = -e1z / l1
            val n1z = e1x / l1
            val n2x = -e2z / l2
            val n2z = e2x / l2
            val denominator = 1 + n1x * n2x + n1z * n2z
            if (!(denominator > 1e-6)) return null
            var offsetX = (n1x + n2x) * d / denominator
            var offsetZ = (n1z + n2z) * d / denominator
            val length = sqrt(offsetX * offsetX + offsetZ * offsetZ)
            if (length > limit) {
                offsetX = offsetX * limit / length
                offsetZ = offsetZ * limit / length
            }
            moved.add(Map3DCorridorPoint(v.x + rounded(offsetX), v.z + rounded(offsetZ)))
        }
        if (doubledArea(moved) <= 0) return null
        for (i in 0 until n) {
            val a = points[i]
            val b = points[(i + 1) % n]
            val c = moved[i]
            val e = moved[(i + 1) % n]
            if ((b.x - a.x) * (e.x - c.x) + (b.z - a.z) * (e.z - c.z) <= 0) return null
        }
        return moved
    }

    /**
     * The field outline [points] quantized under [rules]: noise dropped, turned
     * counter-clockwise, simplified to the rules' corners, and inset by the
     * seed's bund.
     */
    fun quantize(points: List<Map3DCorridorPoint>, seed: ULong, rules: Map3DCorridorParcelRules): Map3DCorridorParcelOutcome {
        var corners = distinctCorners(points)
        if (corners.size < 3) return Map3DCorridorParcelOutcome.Degenerate
        var doubled = doubledArea(corners)
        if (doubled == 0L) return Map3DCorridorParcelOutcome.Degenerate
        if (doubled < 0) {
            corners = corners.reversed()
            doubled = -doubled
        }
        val floor = 2 * rules.minimumAreaSquareMetres * 10_000
        if (doubled < floor) return Map3DCorridorParcelOutcome.TooSmall(doubled / 20_000)
        corners = simplify(corners, rules.maximumVertices)
        doubled = doubledArea(corners)
        if (doubled <= 0) return Map3DCorridorParcelOutcome.Degenerate
        if (doubled < floor) return Map3DCorridorParcelOutcome.TooSmall(doubled / 20_000)
        val bund = insetCentimetres(seed, rules)
        val inner = inset(corners, bund, rules.miterLimit) ?: return Map3DCorridorParcelOutcome.CollapsedByInset
        return Map3DCorridorParcelOutcome.Kept(Map3DCorridorParcel(seed, corners, inner, bund, doubled / 20_000))
    }

    // Chunk budget

    /**
     * A chunk of [parcelCount] parcels with [vertexCount] corners in all: bytes =
     * chunk header + parcels x parcel header + corners x 4 (two 16-bit numbers,
     * the first absolute, the rest differences); near triangles = each parcel's
     * cap (corners - 2) and its bund ring (2 x corners), so 3 x corners - 2 x
     * parcels; far triangles the caps alone, corners - 2 x parcels.
     */
    fun estimate(parcelCount: Long, vertexCount: Long, budget: Map3DCorridorChunkBudget): Map3DCorridorChunkEstimate {
        val parcels = max(0L, parcelCount)
        val vertices = max(3 * parcels, vertexCount)
        val bytes = budget.chunkHeaderBytes + parcels * budget.parcelHeaderBytes + vertices * budget.vertexBytes
        val near = 3 * vertices - 2 * parcels
        val far = vertices - 2 * parcels
        val mode = when {
            bytes > budget.byteBudget || near > budget.nearTriangleBudget -> Map3DCorridorChunkMode.DRAPE_ONLY
            far > budget.farTriangleBudget -> Map3DCorridorChunkMode.MESH_NEAR_DRAPE_FAR
            else -> Map3DCorridorChunkMode.MESH_PARCELS
        }
        return Map3DCorridorChunkEstimate(parcels, vertices, bytes, near, far, mode)
    }

    /** As [estimate] with every parcel at [averageVertices] corners (3..16). */
    fun estimateAverage(parcelCount: Long, averageVertices: Long, budget: Map3DCorridorChunkBudget): Map3DCorridorChunkEstimate {
        val corners = min(Map3DCorridorParcelRules.CEILING_VERTICES, max(3L, averageVertices))
        return estimate(parcelCount, max(0L, parcelCount) * corners, budget)
    }

    /** As [estimate] for [parcels]. */
    fun estimate(parcels: List<Map3DCorridorParcel>, budget: Map3DCorridorChunkBudget): Map3DCorridorChunkEstimate =
        estimate(parcels.size.toLong(), parcels.sumOf { it.outline.size.toLong() }, budget)

    // Clearances

    /**
     * Whether [planting] may stand [lateralCentimetres] from the centre line of a
     * line built as [form], under a deck whose underside is
     * [deckSoffitCentimetres] up, [pierDistanceCentimetres] from the nearest
     * pier's centre (`null`: no pier near).
     */
    fun verdict(
        planting: Map3DCorridorPlanting,
        lateralCentimetres: Long,
        form: Map3DCorridorTrackForm,
        clearance: Map3DCorridorClearance,
        deckSoffitCentimetres: Long = 0,
        pierDistanceCentimetres: Long? = null,
    ): Map3DCorridorClearanceVerdict {
        val lateral = abs(lateralCentimetres)
        return when (form) {
            Map3DCorridorTrackForm.TUNNEL -> Map3DCorridorClearanceVerdict.ALLOWED
            Map3DCorridorTrackForm.AT_GRADE, Map3DCorridorTrackForm.EMBANKMENT, Map3DCorridorTrackForm.CUTTING -> {
                val nearest = when (planting) {
                    Map3DCorridorPlanting.Parcel -> lateral
                    is Map3DCorridorPlanting.Tree -> lateral - max(0L, planting.crownRadiusCentimetres)
                }
                if (nearest >= clearance.atGradeSetbackCentimetres) {
                    Map3DCorridorClearanceVerdict.ALLOWED
                } else {
                    Map3DCorridorClearanceVerdict.TOO_CLOSE_TO_LINE
                }
            }
            Map3DCorridorTrackForm.VIADUCT, Map3DCorridorTrackForm.BRIDGE -> when {
                pierDistanceCentimetres != null && abs(pierDistanceCentimetres) < clearance.pierClearRadiusCentimetres ->
                    Map3DCorridorClearanceVerdict.ON_PIER_FOOTPRINT
                planting !is Map3DCorridorPlanting.Tree -> Map3DCorridorClearanceVerdict.ALLOWED
                lateral - max(0L, planting.crownRadiusCentimetres) >= clearance.viaductTallTreeSetbackCentimetres ->
                    Map3DCorridorClearanceVerdict.ALLOWED
                planting.heightCentimetres + clearance.underDeckHeadroomCentimetres <= deckSoffitCentimetres ->
                    Map3DCorridorClearanceVerdict.ALLOWED
                else -> Map3DCorridorClearanceVerdict.WOULD_PIERCE_DECK
            }
        }
    }

    /**
     * Whether a pier may stand [atCentimetres] from the left bank of [river]: off
     * the revetments' berms and out of the low-water channel.
     */
    fun pierAllowed(atCentimetres: Long, river: Map3DCorridorRiverSection, clearance: Map3DCorridorClearance): Boolean {
        if (atCentimetres < clearance.revetmentBermCentimetres) return false
        if (atCentimetres > river.widthCentimetres - clearance.revetmentBermCentimetres) return false
        val from = river.mainChannelFromCentimetres - clearance.channelMarginCentimetres
        val to = river.mainChannelToCentimetres + clearance.channelMarginCentimetres
        return atCentimetres < from || atCentimetres > to
    }

    /**
     * The piers of a bridge across [river] every [spacingCentimetres] from the
     * left berm, the first after the channel at its margin.
     */
    fun piers(river: Map3DCorridorRiverSection, spacingCentimetres: Long, clearance: Map3DCorridorClearance): List<Long> {
        if (spacingCentimetres <= 0) return emptyList()
        val last = river.widthCentimetres - clearance.revetmentBermCentimetres
        val afterChannel = river.mainChannelToCentimetres + clearance.channelMarginCentimetres + 1
        val result = ArrayList<Long>()
        var x = clearance.revetmentBermCentimetres
        while (x <= last) {
            if (pierAllowed(x, river, clearance)) {
                result.add(x)
                x += spacingCentimetres
            } else if (x < afterChannel) {
                x = afterChannel
            } else {
                break
            }
        }
        return result
    }

    /** The longest span between the banks and [piers]. */
    fun longestSpan(piers: List<Long>, river: Map3DCorridorRiverSection): Long {
        val stops = listOf(0L) + piers.sorted() + river.widthCentimetres
        return stops.zipWithNext { a, b -> b - a }.max()
    }
}

/** What is wrong with a specification, in Swift's words; empty for a good one. */
internal object Map3DCorridorLandscapeChecker {
    fun problems(spec: Map3DCorridorLandscapeSpec): List<String> = buildList {
        val p = spec.parcels
        val floorArea = Map3DCorridorParcelRules.FLOOR_AREA_SQUARE_METRES
        val ceiling = Map3DCorridorParcelRules.CEILING_VERTICES
        if (p.minimumAreaSquareMetres < floorArea) add("parcels: least area ${p.minimumAreaSquareMetres} m² under $floorArea")
        if (p.maximumVertices !in 3..ceiling) add("parcels: ${p.maximumVertices} corners outside 3...$ceiling")
        val range = Map3DCorridorParcelRules.INSET_RANGE_CENTIMETRES
        if (p.minimumInsetCentimetres > p.maximumInsetCentimetres || p.minimumInsetCentimetres !in range || p.maximumInsetCentimetres !in range) {
            add("parcels: inset ${p.minimumInsetCentimetres}...${p.maximumInsetCentimetres} cm outside ${range.first}...${range.last}")
        }
        if (p.miterLimit !in 1..4) add("parcels: mitre limit ${p.miterLimit} outside 1...4")

        val b = spec.budget
        if (b.chunkSideMetres <= 0 || b.chunkSideMetres * 10 > Short.MAX_VALUE) {
            add("budget: chunk side ${b.chunkSideMetres} m does not fit Int16 decimetres")
        }
        if (b.vertexBytes != 4L) add("budget: a corner is two Int16, not ${b.vertexBytes} bytes")
        if (b.farTriangleBudget <= 0 || b.nearTriangleBudget <= b.farTriangleBudget) {
            add("budget: near ${b.nearTriangleBudget} must exceed far ${b.farTriangleBudget} > 0")
        }
        if (b.byteBudget <= b.chunkHeaderBytes || b.parcelHeaderBytes <= 0) add("budget: bytes")

        val c = spec.clearance
        val floorViaduct = Map3DCorridorClearance.FLOOR_VIADUCT_TALL_TREE_SETBACK_CENTIMETRES
        val floorAtGrade = Map3DCorridorClearance.FLOOR_AT_GRADE_SETBACK_CENTIMETRES
        if (c.viaductTallTreeSetbackCentimetres < floorViaduct) {
            add("clearance: viaduct setback ${c.viaductTallTreeSetbackCentimetres} cm under $floorViaduct")
        }
        if (c.atGradeSetbackCentimetres < floorAtGrade) {
            add("clearance: at-grade setback ${c.atGradeSetbackCentimetres} cm under $floorAtGrade")
        }
        if (c.underDeckHeadroomCentimetres <= 0 || c.pierClearRadiusCentimetres <= 0 ||
            c.revetmentBermCentimetres <= 0 || c.channelMarginCentimetres < 0
        ) {
            add("clearance: headroom, pier radius and berm must be positive")
        }

        for (calendar in Map3DCorridorCropCalendar.entries) addAll(calendarProblems(calendar.rawValue, calendar.monthWeights))
        addAll(layerProblems())

        for (biome in Map3DCorridorBiome.entries) {
            val count = spec.biomes.count { it.biome == biome }
            if (count != 1) add("${biome.rawValue}: $count profiles")
        }
        for (profile in spec.biomes) addAll(profileProblems(profile))
    }

    /**
     * A calendar's problems: 12 months of 8 weights, each 0..100 and summing to
     * 100, at least two tones a month and none over 90, and every tone in some
     * month.
     */
    fun calendarProblems(name: String, table: List<List<Long>>): List<String> = buildList {
        if (table.size != 12) add("$name: ${table.size} months")
        val tones = Map3DCorridorParcelTone.entries.size
        val used = HashSet<Int>()
        for ((index, row) in table.withIndex()) {
            val month = "$name month ${index + 1}"
            if (row.size != tones) {
                add("$month: ${row.size} tones")
                continue
            }
            if (row.any { it !in 0..100 }) add("$month: a weight outside 0...100")
            if (row.sum() != 100L) add("$month: sums to ${row.sum()}")
            if (row.count { it > 0 } < 2) add("$month: one tone only")
            if (row.max() > 90) add("$month: one tone over 90")
            for (tone in row.indices) if (row[tone] > 0) used.add(tone)
        }
        if (table.size == 12 && used.size != tones) add("$name: tones ${(0 until tones).filter { it !in used }} never used")
    }

    /**
     * The flat layers lie in draw order, each at least the least gap above the one
     * before; the solid ones follow them.
     */
    fun layerProblems(layers: List<Map3DCorridorLayer> = Map3DCorridorLayer.entries): List<String> = buildList {
        val flat = layers.filter { it.isFlat }
        for ((a, b) in flat.zipWithNext()) {
            if (b.liftCentimetres - a.liftCentimetres < Map3DCorridorLayer.MINIMUM_FLAT_GAP_CENTIMETRES) {
                add("layers: ${b.caseName} not above ${a.caseName}")
            }
        }
        val lastFlat = flat.lastOrNull()
        val firstSolid = layers.firstOrNull { !it.isFlat }
        if (lastFlat != null && firstSolid != null && firstSolid < lastFlat) {
            add("layers: ${firstSolid.caseName} drawn before ${lastFlat.caseName}")
        }
    }

    fun profileProblems(profile: Map3DCorridorBiomeProfile): List<String> = buildList {
        val name = profile.biome.rawValue
        val cover = profile.cover
        if (cover.total != 100L) add("$name: cover sums to ${cover.total}")
        if (profile.trees.total != 100L) add("$name: trees sum to ${profile.trees.total}")
        val shares = listOf(cover.field, cover.orchard, cover.forest, cover.urban, cover.river) +
            Map3DCorridorTreeKind.entries.map { profile.trees.share(it) }
        if (shares.any { it < 0 }) add("$name: a negative share")
        if (profile.regions.isEmpty()) add("$name: no region")
        if (profile.biome.isTaiwan) {
            if (profile.regions.any { it != Map3DCorridorRegion.TAIWAN }) add("$name: a region outside Taiwan")
            if (profile.calendar != Map3DCorridorCropCalendar.TAIWAN_DOUBLE_RICE) add("$name: Taiwan grows two crops")
        } else {
            if (profile.regions.any { !it.isJapanRegion }) add("$name: a region outside Japan")
            if (profile.calendar != Map3DCorridorCropCalendar.JAPAN_SINGLE_RICE) add("$name: Japan grows one crop")
        }
        if (profile.terracedFieldPercent !in 0..100) add("$name: terraces outside 0...100")
        if (profile.pierSpacingCentimetres !in 500..6000) add("$name: pier spacing outside 5...60 m")
        if (profile.viaductPercent < 0 || profile.tunnelPercent < 0 || profile.viaductPercent + profile.tunnelPercent > 100) {
            add("$name: viaduct and tunnel over 100")
        }
        val barrier = profile.barrierHeightCentimetres
        val barrierFits = if (profile.noiseBarrier == Map3DCorridorNoiseBarrier.NO_BARRIER) barrier == 0L else barrier in 100..400
        if (!barrierFits) add("$name: barrier ${profile.noiseBarrier.rawValue} at $barrier cm")
        if (profile.riverSandbarPercent !in 0..100) add("$name: sandbar outside 0...100")
        if (profile.hillReliefMetres < 0 || profile.windbreakSpacingMetres < 0) add("$name: negative relief or windbreak")
        if (profile.orchardCrop == Map3DCorridorOrchardCrop.TEA && profile.trees.teaRow < 5) add("$name: tea orchards with no tea rows")
    }
}
