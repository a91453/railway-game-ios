package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Decision 2219 (Android 1:1 port of `Sources/GamePresentation/Map3DRoadBed.swift`,
 * Decisions 865 / 1182 / 1430): unified roadbed longitudinal profiles, building-guarded
 * uphill/downhill retaining walls, cut corridors, and shared Map3D road geometry primitives.
 *
 * Pure deterministic JVM 17 rules only — no Android/UI dependencies, no `HashMap`/`HashSet`.
 * Preserves Swift behavior 1:1, including documented Swift edge cases.
 * Decision 2447: and Swift's step that brings roads onto landmark bridge decks (decision 2237,
 * `bringRoadsToDecks`) with its end wall. Where the decks end ([BridgeDeckEnd], Swift's
 * `bridgeDeckEnds()`) comes from whoever lays the landmarks.
 */
internal object Map3DRoadBedEngine {
    // region Map3DRoadBed constants (locked against Map3DRoadBed.swift)

    const val STEP: Double = 2.0
    const val SLACK: Float = 0.15f
    const val RAMP: Float = 0.15f
    const val TALLEST: Float = 9f
    const val STREET_RAMP: Float = 0.03f
    const val MERGED: Float = 1f
    const val JOIN: Double = 1.5
    const val PASSES: Int = 3
    const val REACH: Double = 250.0
    const val WALL: Float = 0.5f
    const val CUT_WALL: Float = 0.12f
    const val TOLERANCE: Float = 0.05f
    const val WALL_FOOT: Float = 0.3f
    const val WALL_THICKNESS: Float = 0.30f
    const val COPING: Float = 0.08f
    const val RAIL_DROP: Float = 2f
    const val RAIL_HEIGHT: Float = 1f
    const val SMOOTH_RADIUS: Double = 36.0
    const val SMOOTH_SIGMA: Double = 16.0
    const val SURVEY_RADIUS: Double = 32.0
    const val SURVEY_SIGMA: Double = 14.0
    const val JUNCTION_MIN_REACH: Double = 18.0
    const val JUNCTION_MAX_REACH: Double = 65.0
    const val MAX_SURVEY_CUT: Float = 10f
    const val MAX_SURVEY_FILL: Float = 8f
    const val PARALLEL_SYNC_LIMIT: Float = 2.5f
    const val DROP_FOOT: Float = 0.03f

    /** Decision 2237: how far under a landmark bridge's deck the road that comes onto it ends, metres. */
    const val UNDER_DECK: Float = 0.03f
    const val DROP_COPING: Float = 0.15f
    const val SETBACK: Double = 0.20
    const val TIGHT: Double = 0.6
    const val CELL: Double = 32.0

    // Builder / Scene shared constants
    const val METRE: Double = 64.0
    const val LAND_CELL_LENGTH: Double = 4096.0
    const val SIDEWALK_LIFT: Float = 0.26f
    const val BED_DROP: Float = 0.35f
    const val CHUNK_SIZE: Float = 512f
    const val STREET_LEVELS_MOST: Float = 6f

    // endregion

    // region Shared geometry, colour, mesh and scene types

    data class ChunkKey(val column: Int, val row: Int) : Comparable<ChunkKey> {
        override fun compareTo(other: ChunkKey): Int {
            val r = row.compareTo(other.row)
            return if (r != 0) r else column.compareTo(other.column)
        }
    }

    /** Exact 2D scene-metre point (matches Swift `Map3DBaseMap.Point`). */
    class Point(val x: Double, val z: Double) {
        override fun equals(other: Any?): Boolean =
            other is Point && x == other.x && z == other.z

        override fun hashCode(): Int {
            val nx = if (x == 0.0) 0.0 else x
            val nz = if (z == 0.0) 0.0 else z
            var h = nx.toBits().hashCode()
            h = 31 * h + nz.toBits().hashCode()
            return h
        }

        override fun toString(): String = "Point(x=$x, z=$z)"
    }

    data class Dir(val x: Double, val z: Double)

    data class Bounds(val minX: Double, val minZ: Double, val maxX: Double, val maxZ: Double)

    data class WorldRegion(val minX: Double, val minY: Double, val maxX: Double, val maxY: Double)

    enum class RoadKind(val rawValue: Int) {
        SERVICE(0),
        MINOR(1),
        TERTIARY(2),
        SECONDARY(3),
        PRIMARY(4),
        TRUNK(5),
        MOTORWAY(6);

        fun width(ramp: Boolean): Float {
            val w = when (this) {
                MOTORWAY -> 13f
                TRUNK -> 11f
                PRIMARY -> 9f
                SECONDARY -> 8f
                TERTIARY -> 7f
                MINOR -> 5f
                SERVICE -> 3.5f
            }
            return if (ramp) SwiftMath.min(w, 7f) else w
        }

        fun sidewalk(): Float = when (this) {
            TRUNK, PRIMARY, SECONDARY -> 3f
            TERTIARY -> 2f
            MOTORWAY, MINOR, SERVICE -> 0f
        }

        fun lift(): Float = when (this) {
            SERVICE, MINOR -> 0.265f
            TERTIARY, SECONDARY, PRIMARY -> 0.270f
            TRUNK, MOTORWAY -> 0.275f
        }

        fun roadColor(): UInt = when (this) {
            MOTORWAY, TRUNK -> Color.rgb(0x9595A0u)
            PRIMARY, SECONDARY -> Color.rgb(0x9B9AA5u)
            TERTIARY -> Color.rgb(0xA09FAAu)
            MINOR, SERVICE -> Color.rgb(0xA8A7B2u)
        }
    }

    enum class StreetRegion {
        TAIWAN,
        HONG_KONG,
        FINLAND,
        JAPAN;

        val keepsLeft: Boolean get() = this == HONG_KONG || this == JAPAN
        val trafficSide: Float get() = if (keepsLeft) -1f else 1f
        val hasScooterBoxes: Boolean get() = this == TAIWAN
        val hasRedKerbs: Boolean get() = this == TAIWAN
        val hasPaintedWalkways: Boolean get() = this == TAIWAN
        val hasYellowCentreLines: Boolean get() = this == TAIWAN
        val animatesPedestrianSignals: Boolean get() = this == TAIWAN
        val hasRedAmber: Boolean get() = this == HONG_KONG || this == FINLAND
        val hasKerbLines: Boolean get() = this == TAIWAN || this == HONG_KONG
        val hasScooters: Boolean get() = this == TAIWAN || this == HONG_KONG
        val hasYellowTaxis: Boolean get() = this == TAIWAN
        val hasTaiwanPostBoxes: Boolean get() = this == TAIWAN
        val hasPublicBicycles: Boolean get() = this == TAIWAN
        val standsSignalsAtKerb: Boolean get() = this == HONG_KONG || this == FINLAND
        val hasCountdownBoxes: Boolean get() = animatesPedestrianSignals
        val signalsRoundabouts: Boolean get() = this == TAIWAN
        val hasUtilityPoles: Boolean get() = this != FINLAND
        val hasVendingMachines: Boolean get() = this != FINLAND
        val hasFinnishFurniture: Boolean get() = this == FINLAND
        val hasJapaneseSignals: Boolean get() = this == JAPAN
        val hasJapaneseFurniture: Boolean get() = this == JAPAN
        val paintsGiveWayLines: Boolean get() = this == FINLAND
        val hasRailwayCrossings: Boolean get() = this != HONG_KONG
        val hasStreetNameSigns: Boolean get() = this == FINLAND
        val stopRackShare: Float
            get() = when (this) {
                TAIWAN, JAPAN -> 0.35f
                FINLAND -> 0.2f
                HONG_KONG -> 0.1f
            }

        /** Exact port of `Map3DStreetRegion.laneWidth(_:)` (decision 2313): how wide a lane of a road of [kind] is, metres. */
        fun laneWidth(kind: RoadKind): Float = when (kind) {
            RoadKind.MOTORWAY, RoadKind.TRUNK -> when (this) {
                TAIWAN, JAPAN -> 3.50f
                HONG_KONG -> 3.65f
                FINLAND -> 3.75f
            }
            RoadKind.PRIMARY, RoadKind.SECONDARY -> when (this) {
                TAIWAN, JAPAN -> 3.25f
                HONG_KONG -> 3.40f
                FINLAND -> 3.50f
            }
            RoadKind.TERTIARY, RoadKind.MINOR -> when (this) {
                TAIWAN, JAPAN -> 3.00f
                HONG_KONG -> 3.40f
                FINLAND -> 3.25f
            }
            RoadKind.SERVICE -> if (this == TAIWAN) 2.80f else 2.75f
        }
    }

    data class Road(
        val kind: RoadKind,
        val isRamp: Boolean,
        val points: List<Point>,
        val bounds: Bounds,
        val bridgeLevel: Int = 0,
        val oneway: Boolean = false,
        val name: String? = null,
    )

    data class GroundRoad(val kind: RoadKind, val points: List<Point>, val isRamp: Boolean)

    data class BridgeInput(
        val kind: RoadKind,
        val level: Int,
        val points: List<Point>,
        val isRamp: Boolean = false,
        val wet: List<Point> = emptyList(),
    )

    data class BaseMapInput(
        val roads: List<Road> = emptyList(),
        val groundRoads: List<GroundRoad> = emptyList(),
        val bridges: List<BridgeInput> = emptyList(),
        /** Where a road goes into a tunnel (`Map3DBaseMap.tunnelEnds`' points). */
        val tunnelEnds: List<Point> = emptyList(),
    )

    data class WorldPoint2D(val x: Double, val y: Double)

    data class BuildingFootprint(val rings: List<List<WorldPoint2D>>)

    /** Exact 3D point/vector in scene metres (`Map3DPoint`). */
    class Vec3(val x: Float, val y: Float, val z: Float) {
        operator fun plus(b: Vec3): Vec3 = Vec3(x + b.x, y + b.y, z + b.z)
        operator fun minus(b: Vec3): Vec3 = Vec3(x - b.x, y - b.y, z - b.z)
        operator fun times(s: Float): Vec3 = Vec3(x * s, y * s, z * s)
        operator fun unaryMinus(): Vec3 = Vec3(-x, -y, -z)

        fun dot(b: Vec3): Float = x * b.x + y * b.y + z * b.z

        fun cross(b: Vec3): Vec3 = Vec3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)

        val length: Float get() = sqrt(dot(this))

        val normalized: Vec3?
            get() {
                val size = length
                return if (size > 0f && size.isFinite()) this * (1f / size) else null
            }

        override fun equals(other: Any?): Boolean =
            other is Vec3 && x == other.x && y == other.y && z == other.z

        override fun hashCode(): Int {
            val nx = if (x == 0f) 0f else x
            val ny = if (y == 0f) 0f else y
            val nz = if (z == 0f) 0f else z
            var h = nx.toBits()
            h = 31 * h + ny.toBits()
            h = 31 * h + nz.toBits()
            return h
        }

        override fun toString(): String = "Vec3($x, $y, $z)"

        companion object {
            val ZERO = Vec3(0f, 0f, 0f)
            val UP = Vec3(0f, 1f, 0f)
        }
    }

    object Color {
        fun rgb(hex: UInt): UInt {
            val red = (hex shr 16) and 0xFFu
            val green = (hex shr 8) and 0xFFu
            val blue = hex and 0xFFu
            return red or (green shl 8) or (blue shl 16) or (0xFFu shl 24)
        }

        fun shaded(color: UInt, factor: Float): UInt {
            val clamped = SwiftMath.min(SwiftMath.max(factor, 0f), 1f)
            fun channel(shift: Int): UInt {
                val value = ((color shr shift) and 0xFFu).toFloat() * clamped
                return SwiftMath.roundHalfAwayFloat(value).toInt().toUInt() shl shift
            }
            return channel(0) or channel(8) or channel(16) or (color and 0xFF00_0000u)
        }

        /** Matches `Map3DLook.pale(_:strength:)` with `Map3DLook.city` (floor 0.45, share 0.52, sat 0.80). */
        fun paleCity(color: UInt): UInt {
            val r = (color and 0xFFu).toDouble() / 255.0
            val g = ((color shr 8) and 0xFFu).toDouble() / 255.0
            val b = ((color shr 16) and 0xFFu).toDouble() / 255.0
            val high = SwiftMath.max(SwiftMath.max(r, g), b)
            val low = SwiftMath.min(SwiftMath.min(r, g), b)
            val l = (high + low) / 2.0
            var h = 0.0
            var s = 0.0
            if (high != low) {
                val range = high - low
                s = if (l <= 0.5) range / (high + low) else range / (2.0 - high - low)
                val rc = (high - r) / range
                val gc = (high - g) / range
                val bc = (high - b) / range
                h = when {
                    r == high -> bc - gc
                    g == high -> 2.0 + rc - bc
                    else -> 4.0 + gc - rc
                }
                h = (h / 6.0) % 1.0
                if (h < 0.0) h += 1.0
            }
            val lightness = 0.45 + 0.52 * l
            val saturation = SwiftMath.min(s, 1.0) * 0.80
            fun channel(m1: Double, m2: Double, rawHue: Double): Double {
                var hue = rawHue % 1.0
                if (hue < 0.0) hue += 1.0
                if (hue < 1.0 / 6.0) return m1 + (m2 - m1) * hue * 6.0
                if (hue < 0.5) return m2
                if (hue < 2.0 / 3.0) return m1 + (m2 - m1) * (2.0 / 3.0 - hue) * 6.0
                return m1
            }
            val m2 = if (lightness <= 0.5) lightness * (1.0 + saturation) else lightness + saturation - lightness * saturation
            val m1 = 2.0 * lightness - m2
            val rgb = if (saturation == 0.0) {
                doubleArrayOf(lightness, lightness, lightness)
            } else {
                doubleArrayOf(channel(m1, m2, h + 1.0 / 3.0), channel(m1, m2, h), channel(m1, m2, h - 1.0 / 3.0))
            }
            val b0 = SwiftMath.roundHalfAwayDouble(SwiftMath.min(SwiftMath.max(rgb[0], 0.0), 1.0) * 255.0).toInt().toUInt()
            val b1 = SwiftMath.roundHalfAwayDouble(SwiftMath.min(SwiftMath.max(rgb[1], 0.0), 1.0) * 255.0).toInt().toUInt()
            val b2 = SwiftMath.roundHalfAwayDouble(SwiftMath.min(SwiftMath.max(rgb[2], 0.0), 1.0) * 255.0).toInt().toUInt()
            return b0 or (b1 shl 8) or (b2 shl 16) or (color and 0xFF00_0000u)
        }

        val PAVED: UInt = rgb(0xE4E3DFu)
        val CITY_ROOF: UInt = rgb(0xBABDC8u)
        val CONCRETE: UInt = rgb(0xCFCBC2u)
        val BRIDGE: UInt = rgb(0x8E9CA8u)
        val RAIL: UInt = rgb(0x6E7379u)
        val STEEL: UInt = rgb(0x8A9099u)
        val CANOPY: UInt = rgb(0x2F6DB5u)
        val SIDEWALK: UInt = rgb(0xF7F7F4u)
        val CENTRE_LINE: UInt = rgb(0xFFC86Bu)
        val BARRIER_RED: UInt = rgb(0xD9473Fu)
        val PAINT: UInt = rgb(0xEEEEE8u)
        val WALKWAY_GREEN: UInt = rgb(0x4E9E3Eu)
    }

    object Surface {
        const val CONCRETE: Int = 3
        const val CROSSWALK: Int = 22
        const val LANE_ARROWS: Int = 23

        const val VERTEX_PLAIN: Float = -1f
        const val VERTEX_ROAD: Float = -11f
        const val VERTEX_ROAD_MARKING: Float = -21f
        const val DETAIL_STEP: Int = 64
    }

    sealed interface PaintFit {
        data class Tile(val width: Float, val height: Float) : PaintFit
        data class Bays(val bay: Float, val floors: Int) : PaintFit
    }

    data class Paint(val surface: Int, val fit: PaintFit, val detail: Int? = null) {
        val layer: Float
            get() = (surface + (detail?.let { (it + 1) * Surface.DETAIL_STEP } ?: 0)).toFloat()

        fun coordinates(corners: List<Vec3>, normal: Vec3): List<Pair<Float, Float>> {
            if (abs(normal.y) > 0.7f) {
                val (width, height) = when (fit) {
                    is PaintFit.Tile -> fit.width to fit.height
                    is PaintFit.Bays -> fit.bay to fit.bay
                }
                return corners.map { (it.x / width) to (it.z / height) }
            }
            val right = Vec3.UP.cross(normal).normalized ?: Vec3(1f, 0f, 0f)
            val across = corners.map { it.dot(right) }
            val low = SwiftMath.leastFloat(across) ?: 0f
            val bottom = SwiftMath.leastFloat(corners.map { it.y }) ?: 0f
            return when (fit) {
                is PaintFit.Tile -> across.zip(corners) { a, c ->
                    ((a - low) / fit.width) to ((c.y - bottom) / fit.height)
                }
                is PaintFit.Bays -> {
                    val wide = (SwiftMath.greatestFloat(across) ?: 0f) - low
                    val high = (SwiftMath.greatestFloat(corners.map { it.y }) ?: 0f) - bottom
                    val count = SwiftMath.max(1f, SwiftMath.roundHalfAwayFloat(wide / fit.bay))
                    across.zip(corners) { a, c ->
                        val u = if (wide > 0f) (a - low) / wide * count else 0f
                        val v = if (high > 0f) (c.y - bottom) / high * fit.floors.toFloat() else 0f
                        u to v
                    }
                }
            }
        }

        companion object {
            fun tile(surface: Int, size: Float): Paint = Paint(surface, PaintFit.Tile(size, size))
            val CONCRETE_TILE: Paint = tile(Surface.CONCRETE, 6f)
        }
    }

    data class Vertex(
        val x: Float,
        val y: Float,
        val z: Float,
        val nx: Float,
        val ny: Float,
        val nz: Float,
        val color: UInt,
        val u: Float = 0f,
        val v: Float = 0f,
        val layer: Float = Surface.VERTEX_PLAIN,
    ) {
        val position: Vec3 get() = Vec3(x, y, z)
    }

    class Mesh {
        val vertices = mutableListOf<Vertex>()
        val indices = mutableListOf<UInt>()

        fun appendTriangle(v0: Vertex, v1: Vertex, v2: Vertex) {
            val base = vertices.size.toUInt()
            vertices.add(v0)
            vertices.add(v1)
            vertices.add(v2)
            indices.add(base)
            indices.add(base + 1u)
            indices.add(base + 2u)
        }

        fun addQuad(a: Vec3, b: Vec3, c: Vec3, d: Vec3, color: UInt, paint: Paint? = null) {
            val corners = listOf(a, b, c, d)
            val n = normal(corners) ?: return
            addQuadInternal(corners, n, color, paint?.layer, paint?.coordinates(corners, n))
        }

        private fun addQuadInternal(
            corners: List<Vec3>,
            normal: Vec3,
            color: UInt,
            layer: Float?,
            texture: List<Pair<Float, Float>>?,
        ) {
            val base = vertices.size.toUInt()
            val resolvedLayer = layer ?: Surface.VERTEX_PLAIN
            for (index in corners.indices) {
                val corner = corners[index]
                val uv = texture?.get(index) ?: (0f to 0f)
                vertices.add(
                    Vertex(
                        x = corner.x, y = corner.y, z = corner.z,
                        nx = normal.x, ny = normal.y, nz = normal.z,
                        color = color, u = uv.first, v = uv.second, layer = resolvedLayer,
                    ),
                )
            }
            indices.add(base)
            indices.add(base + 1u)
            indices.add(base + 2u)
            indices.add(base)
            indices.add(base + 2u)
            indices.add(base + 3u)
        }

        fun addBox(
            base: Vec3,
            forward: Vec3 = Vec3(0f, 0f, -1f),
            length: Float,
            width: Float,
            height: Float,
            top: UInt,
            side: UInt,
            topPaint: Paint? = null,
            frontPaint: Paint? = null,
            flankPaint: Paint? = null,
            capped: Boolean = true,
            shaded: Boolean = true,
        ) {
            if (!(length > 0f && width > 0f && height > 0f)) return
            val along = Vec3(forward.x, 0f, forward.z).normalized ?: return
            val across = Vec3(-along.z, 0f, along.x)
            val f = along * (length / 2f)
            val r = across * (width / 2f)
            val h = Vec3(0f, height, 0f)
            val corners = listOf(base + f - r, base + f + r, base - f + r, base - f - r)
            val up = corners.map { it + h }
            if (capped) addQuad(up[0], up[3], up[2], up[1], color = top, paint = topPaint)
            val sides = listOf(
                Triple(1, 0, 0.92f),
                Triple(2, 1, 0.80f),
                Triple(3, 2, 0.70f),
                Triple(0, 3, 0.86f),
            )
            for ((index, spec) in sides.withIndex()) {
                val (from, to, shade) = spec
                addQuad(
                    corners[from], corners[to], up[to], up[from],
                    color = if (shaded) Color.shaded(side, shade) else side,
                    paint = if (index % 2 == 0) frontPaint else flankPaint,
                )
            }
        }

        fun addRibbon(
            along: List<Vec3>,
            width: Float,
            offset: Float = 0f,
            lift: Float = 0f,
            depth: Float = 0f,
            top: UInt,
            side: UInt? = null,
            topPaint: Paint? = null,
            sidePaint: Paint? = null,
        ) {
            if (along.size <= 1) return
            val across = acrossDirections(along)
            val half = width / 2f
            val left = along.indices.map { along[it] + across[it] * (offset - half) + Vec3(0f, lift, 0f) }
            val right = along.indices.map { along[it] + across[it] * (offset + half) + Vec3(0f, lift, 0f) }
            val travelled = FloatArray(along.size)
            for (index in 1 until along.size) {
                val step = along[index] - along[index - 1]
                travelled[index] = travelled[index - 1] + Vec3(step.x, 0f, step.z).length
            }
            fun repeats(paint: Paint): Pair<Float, Float> = when (val fit = paint.fit) {
                is PaintFit.Tile -> fit.width to fit.height
                is PaintFit.Bays -> fit.bay to fit.bay
            }
            val topLayer = topPaint?.layer
            val sideLayer = sidePaint?.layer
            for (index in 0 until along.size - 1) {
                val corners = listOf(left[index], right[index], right[index + 1], left[index + 1])
                val topNormal = normal(corners)
                if (topNormal != null) {
                    val texture = topPaint?.let { paint ->
                        val (w, h) = repeats(paint)
                        val low = 0.5f - half / w
                        val high = 0.5f + half / w
                        val start = travelled[index] / h
                        val end = travelled[index + 1] / h
                        listOf(low to start, high to start, high to end, low to end)
                    }
                    addQuadInternal(corners, topNormal, top, topLayer, texture)
                }
                if (depth > 0f && side != null) {
                    var rightTexture: List<Pair<Float, Float>>? = null
                    var leftTexture: List<Pair<Float, Float>>? = null
                    if (sidePaint != null) {
                        val (w, h) = repeats(sidePaint)
                        val start = travelled[index] / w
                        val end = travelled[index + 1] / w
                        val up = depth / h
                        rightTexture = listOf(end to up, start to up, start to 0f, end to 0f)
                        leftTexture = listOf(start to up, end to up, end to 0f, start to 0f)
                    }
                    val rightSide = listOf(
                        corners[2], corners[1],
                        corners[1] + Vec3(0f, -depth, 0f), corners[2] + Vec3(0f, -depth, 0f),
                    )
                    val leftSide = listOf(
                        corners[0], corners[3],
                        corners[3] + Vec3(0f, -depth, 0f), corners[0] + Vec3(0f, -depth, 0f),
                    )
                    normal(rightSide)?.let { addQuadInternal(rightSide, it, Color.shaded(side, 0.82f), sideLayer, rightTexture) }
                    normal(leftSide)?.let { addQuadInternal(leftSide, it, Color.shaded(side, 0.72f), sideLayer, leftTexture) }
                }
            }
        }

        companion object {
            fun normal(corners: List<Vec3>): Vec3? =
                (corners[1] - corners[0]).cross(corners[3] - corners[0]).normalized
                    ?: (corners[2] - corners[1]).cross(corners[0] - corners[1]).normalized

            fun acrossDirections(line: List<Vec3>): List<Vec3> {
                fun level(a: Vec3, b: Vec3): Vec3? = Vec3(b.x - a.x, 0f, b.z - a.z).normalized
                val pieces = ArrayList<Vec3?>(maxOf(0, line.size - 1))
                for (index in 0 until line.size - 1) pieces.add(level(line[index], line[index + 1]))
                var fallback = pieces.firstOrNull { it != null } ?: Vec3(0f, 0f, -1f)
                return line.indices.map { index ->
                    val before = if (index > 0) pieces[index - 1] else null
                    val after = if (index < pieces.size) pieces[index] else null
                    val direction = ((before ?: after ?: fallback) + (after ?: before ?: fallback)).normalized ?: fallback
                    fallback = direction
                    Vec3(-direction.z, 0f, direction.x)
                }
            }
        }
    }

    data class ElevatedLook(
        val girderDepth: Float,
        val parapet: Float,
        val pierSpacing: Float,
        val column: Float,
        val capHeight: Float,
        val capShare: Float,
        val capAlong: Float,
        val colour: UInt,
        val paint: Paint,
    ) {
        companion object {
            val ROAD_BRIDGE = ElevatedLook(
                girderDepth = 1.6f,
                parapet = 1f,
                pierSpacing = 38f,
                column = 2f,
                capHeight = 1.1f,
                capShare = 0.85f,
                capAlong = 1.6f,
                colour = Color.CONCRETE,
                paint = Paint.CONCRETE_TILE,
            )
        }
    }

    /** Matches `Map3DTrenches` for cut corridor storage and containment queries. */
    class Trenches private constructor(
        val runs: List<List<Section>>,
        val portalEnds: List<Pair<Boolean, Boolean>>,
        val bores: List<List<Section>>,
        val pieces: List<TrenchPiece>,
        val cells: Map<ChunkKey, List<Int>>,
        /** Decision 2348: each piece's floor along it ([pieces]' is the middle of its two ends). */
        val floors: List<Floor>,
        /** Decision 2348: which of the [pieces] are the [bores]'. */
        val borePieces: IntRange,
    ) {
        data class Section(
            val rail: Vec3,
            val across: Vec3,
            val floorMinus: Float,
            val floorPlus: Float,
            val rimMinus: Float,
            val rimPlus: Float,
        ) {
            val floorHeight: Float get() = rail.y - BED_DROP - FLOOR_DROP
            fun edge(side: Float, reach: Float): Vec3 = rail + across * (side * reach)
        }

        data class TrenchPiece(val ring: List<Point>, val floor: Float, val along: Vec3)

        /** Decision 2348: a piece's floor, from the height at one end of it to that at the other; level where the two are the same place. */
        data class Floor(val from: Vec3, val to: Vec3) {
            fun height(x: Float, z: Float): Float {
                val way = to - from
                val length = way.x * way.x + way.z * way.z
                if (!(length > 0f)) return from.y
                return from.y + way.y * SwiftMath.min(SwiftMath.max(((x - from.x) * way.x + (z - from.z) * way.z) / length, 0f), 1f)
            }
        }

        val isEmpty: Boolean get() = pieces.isEmpty()

        fun piecesInBox(minX: Double, minZ: Double, maxX: Double, maxZ: Double): List<Int> {
            if (cells.isEmpty()) return emptyList()
            val low = trackCoverKey(minX.toFloat(), minZ.toFloat())
            val high = trackCoverKey(maxX.toFloat(), maxZ.toFloat())
            val found = LinkedHashSet<Int>()
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    cells[ChunkKey(column, row)]?.let(found::addAll)
                }
            }
            return found.sorted()
        }

        fun piece(at: Point): Int? =
            piecesInBox(at.x, at.z, at.x, at.z)
                .filter { holds(pieces[it].ring, at) }
                .minWithOrNull { a, b ->
                    val fa = pieces[a].floor
                    val fb = pieces[b].floor
                    if (fa < fb) -1 else if (fa > fb) 1 else 0
                }

        companion object {
            const val FLOOR_REACH: Float = 2.9f
            const val FLOOR_DROP: Float = 0.3f
            const val BRIDGE_DEPTH: Float = 6.5f
            const val CLEARANCE: Float = 0.45f
            const val TRACK_COVER_CELL: Float = 32f

            val EMPTY = Trenches(emptyList(), emptyList(), emptyList(), emptyList(), emptyMap(), emptyList(), IntRange.EMPTY)

            fun trackCoverKey(x: Float, z: Float): ChunkKey =
                ChunkKey(
                    column = SwiftMath.floorFloatToInt(x / TRACK_COVER_CELL),
                    row = SwiftMath.floorFloatToInt(z / TRACK_COVER_CELL),
                )

            fun fromRuns(
                runs: List<List<Section>>,
                portalEnds: List<Pair<Boolean, Boolean>>,
                bores: List<List<Section>> = emptyList(),
            ): Trenches {
                val builtPieces = mutableListOf<TrenchPiece>()
                val builtFloors = mutableListOf<Floor>()
                var firstBore: Int? = null
                for ((number, run) in (runs + bores).withIndex()) {
                    if (number == runs.size) firstBore = builtPieces.size
                    for (i in 0 until run.size - 1) {
                        val a = run[i]
                        val b = run[i + 1]
                        val corners = listOf(
                            a.edge(-1f, a.rimMinus),
                            b.edge(-1f, b.rimMinus),
                            b.edge(1f, b.rimPlus),
                            a.edge(1f, a.rimPlus),
                        )
                        val ring = hull(corners.map { Point(it.x.toDouble(), it.z.toDouble()) })
                        val along = Vec3(b.rail.x - a.rail.x, 0f, b.rail.z - a.rail.z).normalized
                        if (ring.size >= 3 && along != null) {
                            builtPieces.add(TrenchPiece(ring, (a.floorHeight + b.floorHeight) / 2f, along))
                            builtFloors.add(Floor(Vec3(a.rail.x, a.floorHeight, a.rail.z), Vec3(b.rail.x, b.floorHeight, b.rail.z)))
                        }
                    }
                }
                val borePieces = (firstBore ?: builtPieces.size) until builtPieces.size
                val ends = LinkedHashMap<ChunkKey, MutableList<Pair<Section, Vec3>>>()
                for (run in runs) {
                    if (run.size < 2) continue
                    for ((end, next) in listOf(run[0] to run[1], run[run.size - 1] to run[run.size - 2])) {
                        val along = Vec3(end.rail.x - next.rail.x, 0f, end.rail.z - next.rail.z).normalized ?: continue
                        val key = ChunkKey(
                            column = SwiftMath.roundHalfAwayFloat(end.rail.x * 10f).toInt(),
                            row = SwiftMath.roundHalfAwayFloat(end.rail.z * 10f).toInt(),
                        )
                        for ((otherSection, _) in ends[key].orEmpty()) {
                            val corners = listOf(
                                end.edge(-1f, end.rimMinus),
                                end.edge(1f, end.rimPlus),
                                otherSection.edge(-1f, otherSection.rimMinus),
                                otherSection.edge(1f, otherSection.rimPlus),
                            )
                            val ring = hull(corners.map { Point(it.x.toDouble(), it.z.toDouble()) })
                            if (ring.size >= 3) {
                                builtPieces.add(TrenchPiece(ring, (end.floorHeight + otherSection.floorHeight) / 2f, along))
                                val low = Vec3(end.rail.x, SwiftMath.min(end.floorHeight, otherSection.floorHeight), end.rail.z)
                                builtFloors.add(Floor(low, low))
                            }
                        }
                        ends.getOrPut(key) { mutableListOf() }.add(end to along)
                    }
                }
                return Trenches(runs, portalEnds, bores, builtPieces, cellsOf(builtPieces), builtFloors, borePieces)
            }

            /**
             * Exact port of `Map3DTrenches.init(cutouts:lowFloors:)` (decisions 1241 and 2348): openings
             * punched out of the ground; [lowFloors], the lowest thing drawn in each, where that is not its floor.
             */
            fun fromCutouts(cutouts: List<TrenchPiece>, lowFloors: List<Float>? = null): Trenches {
                val builtPieces = mutableListOf<TrenchPiece>()
                val builtFloors = mutableListOf<Floor>()
                for ((at, cutout) in cutouts.withIndex()) {
                    val ring = hull(cutout.ring)
                    if (ring.size < 3) continue
                    builtPieces.add(TrenchPiece(ring, cutout.floor, cutout.along))
                    val level = Vec3(0f, lowFloors?.get(at) ?: cutout.floor, 0f)
                    builtFloors.add(Floor(level, level))
                }
                return Trenches(emptyList(), emptyList(), emptyList(), builtPieces, cellsOf(builtPieces), builtFloors, IntRange.EMPTY)
            }

            /** The pieces by the [TRACK_COVER_CELL] squares their boxes touch. */
            private fun cellsOf(pieces: List<TrenchPiece>): Map<ChunkKey, List<Int>> {
                val builtCells = LinkedHashMap<ChunkKey, MutableList<Int>>()
                for ((index, piece) in pieces.withIndex()) {
                    var minX = Double.POSITIVE_INFINITY
                    var maxX = Double.NEGATIVE_INFINITY
                    var minZ = Double.POSITIVE_INFINITY
                    var maxZ = Double.NEGATIVE_INFINITY
                    for (p in piece.ring) {
                        minX = SwiftMath.min(minX, p.x)
                        maxX = SwiftMath.max(maxX, p.x)
                        minZ = SwiftMath.min(minZ, p.z)
                        maxZ = SwiftMath.max(maxZ, p.z)
                    }
                    val low = trackCoverKey(minX.toFloat(), minZ.toFloat())
                    val high = trackCoverKey(maxX.toFloat(), maxZ.toFloat())
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            builtCells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(index)
                        }
                    }
                }
                return builtCells
            }

            fun holds(ring: List<Point>, p: Point): Boolean {
                for (i in ring.indices) {
                    val a = ring[i]
                    val b = ring[(i + 1) % ring.size]
                    if ((b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x) < -1e-9) return false
                }
                return true
            }

            fun hull(points: List<Point>): List<Point> {
                val sorted = points.sortedWith { a, b ->
                    if (a.x != b.x) {
                        if (a.x < b.x) -1 else 1
                    } else if (a.z < b.z) {
                        -1
                    } else if (a.z > b.z) {
                        1
                    } else {
                        0
                    }
                }
                if (sorted.size < 3) return sorted
                fun turn(o: Point, a: Point, b: Point): Double =
                    (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x)
                val lower = mutableListOf<Point>()
                val upper = mutableListOf<Point>()
                for (p in sorted) {
                    while (lower.size >= 2 && turn(lower[lower.size - 2], lower[lower.size - 1], p) <= 1e-9) {
                        lower.removeAt(lower.size - 1)
                    }
                    lower.add(p)
                }
                for (p in sorted.asReversed()) {
                    while (upper.size >= 2 && turn(upper[upper.size - 2], upper[upper.size - 1], p) <= 1e-9) {
                        upper.removeAt(upper.size - 1)
                    }
                    upper.add(p)
                }
                return lower.dropLast(1) + upper.dropLast(1)
            }
        }
    }

    data class TrackPiece(
        val a: Vec3,
        val b: Vec3,
        val groundA: Float,
        val groundB: Float,
        val opensBefore: Boolean = false,
        val opensAfter: Boolean = false,
        val isTunnel: Boolean = false,
        val isViaduct: Boolean = false,
        val girderDepth: Float = 1.8f,
        val isEmbedded: Boolean = false,
    ) {
        val underViaduct: Float get() = girderDepth + 4.6f
    }

    data class TrackCover(
        val pieces: List<TrackPiece> = emptyList(),
        val cells: Map<ChunkKey, List<Int>> = emptyMap(),
        val trenches: Trenches = Trenches.EMPTY,
    ) {
        val isEmpty: Boolean get() = pieces.isEmpty() && trenches.isEmpty

        companion object {
            fun fromPieces(pieces: List<TrackPiece>, trenches: Trenches = Trenches.EMPTY): TrackCover {
                val cells = LinkedHashMap<ChunkKey, MutableList<Int>>()
                val pad = 1.5f
                for ((index, piece) in pieces.withIndex()) {
                    val low = Trenches.trackCoverKey(
                        SwiftMath.min(piece.a.x, piece.b.x) - pad,
                        SwiftMath.min(piece.a.z, piece.b.z) - pad,
                    )
                    val high = Trenches.trackCoverKey(
                        SwiftMath.max(piece.a.x, piece.b.x) + pad,
                        SwiftMath.max(piece.a.z, piece.b.z) + pad,
                    )
                    for (row in low.row..high.row) {
                        for (col in low.column..high.column) {
                            cells.getOrPut(ChunkKey(col, row)) { mutableListOf() }.add(index)
                        }
                    }
                }
                return TrackCover(pieces, cells, trenches)
            }
        }
    }

    data class FixedLevel(val height: Float, val isGround: Boolean)
    data class SurveyedLevel(val level: Float, val weight: Float)
    data class RoadGradeProfile(val height: Float, val inCut: Boolean)
    data class RoadRiseResult(val rise: Float, val onBridge: Boolean)

    /** Swift-exact numeric & geometric helpers shared across the three road engines. */
    object SwiftMath {
        fun min(x: Double, y: Double): Double = if (y < x) y else x
        fun min(x: Float, y: Float): Float = if (y < x) y else x
        fun max(x: Double, y: Double): Double = if (y >= x) y else x
        fun max(x: Float, y: Float): Float = if (y >= x) y else x

        fun leastFloat(values: List<Float>): Float? {
            if (values.isEmpty()) return null
            var result = values[0]
            for (v in values) if (v < result) result = v
            return result
        }

        fun greatestFloat(values: List<Float>): Float? {
            if (values.isEmpty()) return null
            var result = values[0]
            for (v in values) if (v > result) result = v
            return result
        }

        fun floorInt(v: Double): Int = StrictMath.floor(v).toInt()
        fun floorFloatToInt(v: Float): Int = StrictMath.floor(v.toDouble()).toInt()
        fun ceilInt(v: Double): Int = StrictMath.ceil(v).toInt()
        fun ceilFloatToInt(v: Float): Int = StrictMath.ceil(v.toDouble()).toInt()

        /** Matches Swift `Double.rounded()` (half away from zero). */
        fun roundHalfAwayDouble(value: Double): Double {
            val size = abs(value)
            val whole = StrictMath.floor(size)
            val rounded = if (size - whole >= 0.5) whole + 1.0 else whole
            return StrictMath.copySign(rounded, value)
        }

        /** Matches Swift `Float.rounded()` (half away from zero). */
        fun roundHalfAwayFloat(value: Float): Float {
            val size = abs(value)
            val whole = StrictMath.floor(size.toDouble()).toFloat()
            val rounded = if (size - whole >= 0.5f) whole + 1f else whole
            return StrictMath.copySign(rounded, value)
        }

        fun roundHalfAwayLong(value: Double): Long = roundHalfAwayDouble(value).toLong()

        fun hypot(a: Double, b: Double): Double = StrictMath.hypot(a, b)

        fun exp(x: Double): Double = StrictMath.exp(x)

        fun sin(x: Double): Double = StrictMath.sin(x)

        fun cos(x: Double): Double = StrictMath.cos(x)

        fun atan2(y: Double, x: Double): Double = StrictMath.atan2(y, x)

        data class Nearest(val point: Point, val distance: Double)

        /** Exact port of `Map3DRoadBridges.nearest(_:_:_:)`. */
        fun nearest(p: Point, a: Point, b: Point): Nearest {
            val dx = b.x - a.x
            val dz = b.z - a.z
            val squared = dx * dx + dz * dz
            val t = if (squared > 0.0) min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / squared, 0.0), 1.0) else 0.0
            val on = Point(a.x + dx * t, a.z + dz * t)
            return Nearest(on, sqrt((p.x - on.x) * (p.x - on.x) + (p.z - on.z) * (p.z - on.z)))
        }

        /** Exact port of `Map3DRoadBridges.crossing(_:_:_:_:)`. */
        fun crossing(a: Point, b: Point, c: Point, d: Point): Double? {
            val rx = b.x - a.x
            val rz = b.z - a.z
            val sx = d.x - c.x
            val sz = d.z - c.z
            val denominator = rx * sz - rz * sx
            if (!(abs(denominator) > 1e-9)) return null
            val t = ((c.x - a.x) * sz - (c.z - a.z) * sx) / denominator
            val u = ((c.x - a.x) * rz - (c.z - a.z) * rx) / denominator
            return if (t >= 0.0 && t <= 1.0 && u >= 0.0 && u <= 1.0) t else null
        }

        /** Exact port of `Map3DRoadMarkings.inside(_:_:)`. */
        fun inside(p: Point, bounds: Bounds): Boolean =
            p.x >= bounds.minX && p.x < bounds.maxX && p.z >= bounds.minZ && p.z < bounds.maxZ

        /** Exact port of `map3DRandom(_:_:salt:)` from `Map3DGeometry.swift`. */
        fun map3DRandom(x: Int, y: Int, salt: Int = 0): Float {
            var h = (x * 374_761_393) xor (y * 668_265_263) xor ((salt + 1) * 1_274_126_177)
            h = (h xor (h ushr 13)) * 1_274_126_177
            val mixed = (h xor (h ushr 16)).toUInt()
            return (mixed.toDouble() / 4_294_967_296.0).toFloat()
        }

        /** Exact port of `Map3DScene.Builder.splits(from:to:diagonals:)`. */
        fun splits(
            a: Point,
            b: Point,
            originX: Double,
            originY: Double,
            diagonals: Boolean = true,
        ): List<Double> {
            val cuts = mutableListOf(0.0, 1.0)
            val cell = LAND_CELL_LENGTH / METRE
            val ax = (originX / METRE) + a.x
            val az = (originY / METRE) + a.z
            val bx = (originX / METRE) + b.x
            val bz = (originY / METRE) + b.z
            fun crossings(from: Double, to: Double) {
                if (from == to) return
                val low = StrictMath.ceil(min(from, to) / cell)
                val high = StrictMath.floor(max(from, to) / cell)
                if (low > high) return
                var line = low
                while (line <= high) {
                    cuts.add((line * cell - from) / (to - from))
                    line += 1.0
                }
            }
            crossings(ax, bx)
            crossings(az, bz)
            if (diagonals) crossings(ax - az, bx - bz)
            val filtered = cuts.filter { it >= 0.0 && it <= 1.0 }.sorted()
            val kept = mutableListOf<Double>()
            for (cut in filtered) {
                if (kept.isEmpty() || cut - kept[kept.size - 1] > 1e-9) kept.add(cut)
            }
            return kept
        }
    }

    // endregion

    // region Map3DRoadBed data structures & static methods

    data class Piece(
        val onBridge: Boolean,
        val half: Double,
        val lanes: Double,
        val lift: Float,
        val points: List<Point>,
        val distances: List<Double>,
        var along: List<Double> = emptyList(),
        var levels: List<Float> = emptyList(),
        var bent: List<Boolean> = emptyList(),
        var kind: RoadKind = RoadKind.MINOR,
        var isRamp: Boolean = false,
    ) {
        val priority: Int get() = kind.rawValue * 2 + if (isRamp) 0 else 1

        fun point(at: Double): Point {
            var low = 1
            var high = points.size - 1
            while (low < high) {
                val middle = (low + high) / 2
                if (distances[middle] < at) low = middle + 1 else high = middle
            }
            val a = points[low - 1]
            val b = points[low]
            val span = distances[low] - distances[low - 1]
            val share = if (span > 0.0) SwiftMath.min(SwiftMath.max((at - distances[low - 1]) / span, 0.0), 1.0) else 0.0
            return Point(a.x + (b.x - a.x) * share, a.z + (b.z - a.z) * share)
        }
    }

    data class ClampResult(val blocked: Boolean, val minus: Double, val plus: Double, val tight: Boolean = false)

    class BuildingGuard {
        data class Entry(
            val minX: Double,
            val minZ: Double,
            val maxX: Double,
            val maxZ: Double,
            val ring: List<Point>,
        )

        val entries = mutableListOf<Entry>()
        val cells = LinkedHashMap<ChunkKey, MutableList<Int>>()

        val isEmpty: Boolean get() = entries.isEmpty()

        fun copy(): BuildingGuard {
            val out = BuildingGuard()
            out.entries.addAll(entries)
            for ((k, v) in cells) out.cells[k] = v.toMutableList()
            return out
        }

        fun add(buildings: List<BuildingFootprint>, originX: Double, originY: Double, metre: Double = METRE) {
            for (b in buildings) {
                val first = b.rings.firstOrNull() ?: continue
                if (first.size < 3) continue
                val ring = first.map { Point((it.x - originX) / metre, (it.y - originY) / metre) }
                add(ring)
            }
        }

        fun add(ring: List<Point>) {
            if (ring.size < 3) return
            var minX = Double.POSITIVE_INFINITY
            var minZ = Double.POSITIVE_INFINITY
            var maxX = Double.NEGATIVE_INFINITY
            var maxZ = Double.NEGATIVE_INFINITY
            for (p in ring) {
                minX = SwiftMath.min(minX, p.x)
                minZ = SwiftMath.min(minZ, p.z)
                maxX = SwiftMath.max(maxX, p.x)
                maxZ = SwiftMath.max(maxZ, p.z)
            }
            val idx = entries.size
            entries.add(Entry(minX, minZ, maxX, maxZ, ring))
            val pad = 2.0
            val lo = key(minX - pad, minZ - pad)
            val hi = key(maxX + pad, maxZ + pad)
            if (hi.column - lo.column >= 100 || hi.row - lo.row >= 100) return
            for (row in lo.row..hi.row) {
                for (col in lo.column..hi.column) {
                    cells.getOrPut(ChunkKey(col, row)) { mutableListOf() }.add(idx)
                }
            }
        }

        fun contains(p: Point, margin: Double = 0.2): Boolean {
            if (entries.isEmpty()) return false
            val lo = key(p.x - margin, p.z - margin)
            val hi = key(p.x + margin, p.z + margin)
            for (row in lo.row..hi.row) {
                for (col in lo.column..hi.column) {
                    for (idx in cells[ChunkKey(col, row)].orEmpty()) {
                        val e = entries[idx]
                        if (p.x < e.minX - margin || p.x > e.maxX + margin || p.z < e.minZ - margin || p.z > e.maxZ + margin) continue
                        if (pointInPolygon(p, e.ring)) return true
                        for (i in e.ring.indices) {
                            val a = e.ring[i]
                            val b = e.ring[(i + 1) % e.ring.size]
                            if (SwiftMath.nearest(p, a, b).distance <= margin) return true
                        }
                    }
                }
            }
            return false
        }

        fun blocksWall(start: Vec3, end: Vec3, halfWidth: Float): Boolean {
            if (isEmpty) return false
            val a = Point(start.x.toDouble(), start.z.toDouble())
            val b = Point(end.x.toDouble(), end.z.toDouble())
            val margin = halfWidth.toDouble() + 0.20
            val x0 = SwiftMath.min(a.x, b.x) - margin
            val x1 = SwiftMath.max(a.x, b.x) + margin
            val z0 = SwiftMath.min(a.z, b.z) - margin
            val z1 = SwiftMath.max(a.z, b.z) + margin
            val lo = key(x0, z0)
            val hi = key(x1, z1)
            for (row in lo.row..hi.row) {
                for (column in lo.column..hi.column) {
                    for (idx in cells[ChunkKey(column, row)].orEmpty()) {
                        val e = entries[idx]
                        if (e.maxX < x0 || e.minX > x1 || e.maxZ < z0 || e.minZ > z1) continue
                        if (pointInPolygon(a, e.ring)) return true
                        var c = e.ring[e.ring.size - 1]
                        for (d in e.ring) {
                            if (SwiftMath.crossing(a, b, c, d) != null ||
                                SwiftMath.nearest(d, a, b).distance < margin ||
                                SwiftMath.nearest(a, c, d).distance < margin ||
                                SwiftMath.nearest(b, c, d).distance < margin
                            ) {
                                return true
                            }
                            c = d
                        }
                    }
                }
            }
            return false
        }

        /**
         * Decision 2378: a corner or side that all but reaches the middle line narrows its own side to
         * [SETBACK]; only a middle line inside a building, or no room left, blocks the cut. `tight`
         * tells of one, beside which the road's slope still keeps its height.
         */
        fun clampReaches(
            at: Point,
            along: Dir,
            half: Double,
            minusReach: Double,
            plusReach: Double,
        ): ClampResult {
            if (entries.isEmpty()) return ClampResult(false, minusReach, plusReach)
            val acrossX = -along.z
            val acrossZ = along.x
            val pad = half + 1.5
            val lo = key(at.x - pad, at.z - pad)
            val hi = key(at.x + pad, at.z + pad)
            var minReach = minusReach
            var maxReach = plusReach
            var isTight = false
            val seen = LinkedHashSet<Int>()
            for (row in lo.row..hi.row) {
                for (col in lo.column..hi.column) {
                    for (idx in cells[ChunkKey(col, row)].orEmpty()) {
                        if (!seen.add(idx)) continue
                        val e = entries[idx]
                        if (e.maxX < at.x - pad || e.minX > at.x + pad || e.maxZ < at.z - pad || e.minZ > at.z + pad) continue
                        if (pointInPolygon(at, e.ring)) return ClampResult(true, 0.0, 0.0, true)
                        for (v in e.ring) {
                            val dx = v.x - at.x
                            val dz = v.z - at.z
                            val al = dx * along.x + dz * along.z
                            if (abs(al) > 2.2) continue
                            val u = dx * acrossX + dz * acrossZ
                            if (abs(u) <= TIGHT) {
                                isTight = true
                                if (u < 0.0) minReach = SwiftMath.min(minReach, SETBACK) else maxReach = SwiftMath.min(maxReach, SETBACK)
                            } else if (u < 0.0 && -u <= half + 0.35) {
                                minReach = SwiftMath.min(minReach, (-u) - SETBACK)
                            } else if (u > 0.0 && u <= half + 0.35) {
                                maxReach = SwiftMath.min(maxReach, u - SETBACK)
                            }
                        }
                        for (i in e.ring.indices) {
                            val va = e.ring[i]
                            val vb = e.ring[(i + 1) % e.ring.size]
                            val near = SwiftMath.nearest(at, va, vb)
                            if (!(near.distance <= half + 0.35)) continue
                            val u = (near.point.x - at.x) * acrossX + (near.point.z - at.z) * acrossZ
                            if (near.distance <= TIGHT) {
                                isTight = true
                                if (u < 0.0) minReach = SwiftMath.min(minReach, SETBACK) else maxReach = SwiftMath.min(maxReach, SETBACK)
                            } else if (u < -TIGHT) {
                                minReach = SwiftMath.min(minReach, (-u) - SETBACK)
                            } else if (u > TIGHT) {
                                maxReach = SwiftMath.min(maxReach, u - SETBACK)
                            }
                        }
                    }
                }
            }
            if (minReach + maxReach < 0.4) return ClampResult(true, 0.0, 0.0, isTight)
            return ClampResult(false, minReach, maxReach, isTight)
        }

        private fun pointInPolygon(p: Point, ring: List<Point>): Boolean {
            var inside = false
            var j = ring.size - 1
            for (i in ring.indices) {
                val a = ring[i]
                val b = ring[j]
                if ((a.z > p.z) != (b.z > p.z) &&
                    p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x
                ) {
                    inside = !inside
                }
                j = i
            }
            return inside
        }
    }

    data class Found(val piece: Int, val index: Int, val travelled: Double, val level: Float)

    data class LaneHit(val inside: Double, val out: Point)

    data class Top(
        val height: Float,
        val on: Point,
        val way: Dir,
        val lane: LaneHit?,
        val past: Boolean,
    )

    data class CellRef(val piece: Int, val index: Int)

    /**
     * Exact port of `Map3DScene.Builder.BridgeDeckEnd` (decision 2237): an end of a landmark bridge's deck:
     * its corner there, its height over the sea, the level way [out] off the bridge, a metre long, and how far
     * either side of [point] the deck reaches across that way ([left] negative), metres.
     */
    data class BridgeDeckEnd(val point: Point, val level: Float, val out: Dir, val left: Double, val right: Double) {
        /** Whether a road that ends at [p] and leaves it along [away] comes onto the deck here. */
        fun takes(p: Point, away: Dir): Boolean {
            val dx = p.x - point.x
            val dz = p.z - point.z
            val across = dz * out.x - dx * out.z
            return abs(dx * out.x + dz * out.z) <= REACH && across >= left && across <= right &&
                away.x * out.x + away.z * out.z > 0.5
        }

        companion object {
            /** How far along the deck from its end a road may stop short of it or run onto it, metres. */
            const val REACH: Double = 6.0
        }
    }

    /**
     * Exact port of `Map3DRoadReach` (decision 2237): how far along the roads each point of a road is from
     * [at] metres along road [from], over the roads joined to it by [links], by ways of at most [limit] metres.
     */
    class RoadReach(from: Int, at: Double, limit: Double, links: Map<Int, List<Link>>) {
        /** Where one road meets another: how far along each, metres. */
        data class Link(val at: Double, val road: Int, val there: Double)

        data class Arrival(val at: Double, val travelled: Double)

        private data class Way(val road: Int, val at: Double, val travelled: Double)

        /** By road, how far along it the ways reach it and how far they have come by then. */
        val arrivals: Map<Int, List<Arrival>>

        init {
            val found = LinkedHashMap<Int, MutableList<Arrival>>()
            val open = mutableListOf(Way(from, at, 0.0))
            while (open.isNotEmpty()) {
                var next = 0
                for (index in 1 until open.size) if (open[index].travelled < open[next].travelled) next = index
                val way = open.removeAt(next)
                val known = distance(found[way.road], way.at)
                if (known != null && known <= way.travelled + 0.01) continue
                found.getOrPut(way.road) { mutableListOf() }.add(Arrival(way.at, way.travelled))
                for (link in links[way.road].orEmpty()) {
                    val travelled = way.travelled + abs(link.at - way.at)
                    if (travelled < limit) open.add(Way(link.road, link.there, travelled))
                }
            }
            arrivals = found
        }

        /** How far the shortest way to [at] metres along road [on] is; `null` where none goes. */
        fun distance(on: Int, at: Double): Double? = distance(arrivals[on], at)

        private fun distance(arrivals: List<Arrival>?, at: Double): Double? = arrivals?.minOfOrNull { it.travelled + abs(at - it.at) }
    }

    class RoadBed(
        val pieces: MutableList<Piece> = mutableListOf(),
        val cells: MutableMap<ChunkKey, MutableList<CellRef>> = LinkedHashMap(),
        var cuts: Trenches = Trenches.EMPTY,
        var buildingGuard: BuildingGuard = BuildingGuard(),
        /** Decision 2237: where a road comes onto a landmark bridge's deck. */
        val deckEnds: MutableList<Point> = mutableListOf(),
    ) {
        val isEmpty: Boolean get() = pieces.isEmpty()

        fun level(at: Point, along: Dir?, onDeck: Boolean, beyond: Double = 0.5): Float? =
            found(at, along, onDeck, beyond)?.level

        fun found(at: Point, along: Dir?, onDeck: Boolean, beyond: Double = 0.5): Found? {
            var bestDist = 0.0
            var best: Found? = null
            for (ref in cells[key(at.x, at.z)].orEmpty()) {
                val piece = pieces[ref.piece]
                if (piece.onBridge != onDeck) continue
                val a = piece.points[ref.index - 1]
                val b = piece.points[ref.index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 0.01)) continue
                if (along != null && abs(dx * along.x + dz * along.z) / length < 0.9) continue
                val near = SwiftMath.nearest(at, a, b)
                if (!(near.distance <= piece.half + beyond)) continue
                if (best != null && !(near.distance < bestDist)) continue
                val travelled = piece.distances[ref.index - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
                bestDist = near.distance
                best = Found(ref.piece, ref.index, travelled, level(piece.along, piece.levels, travelled))
            }
            return best
        }

        /**
         * Decision 2378: the lowest other road's bed within [JOIN] of [edge], a road's edge at [bed],
         * that lies more than [PARALLEL_SYNC_LIMIT] under it.
         */
        fun lowerBed(edge: Point, bed: Float): Float? {
            var lowest: Float? = null
            for (ref in cells[key(edge.x, edge.z)].orEmpty()) {
                val piece = pieces[ref.piece]
                if (piece.onBridge) continue
                val a = piece.points[ref.index - 1]
                val b = piece.points[ref.index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 0.01)) continue
                val near = SwiftMath.nearest(edge, a, b)
                if (!(near.distance <= piece.half + JOIN)) continue
                val travelled = piece.distances[ref.index - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
                val there = level(piece.along, piece.levels, travelled)
                if (bed - there > PARALLEL_SYNC_LIMIT) lowest = SwiftMath.min(lowest ?: there, there)
            }
            return lowest
        }

        fun tops(at: Point, onDeck: Boolean): List<Top> {
            val result = mutableListOf<Top>()
            for (ref in cells[key(at.x, at.z)].orEmpty()) {
                val piece = pieces[ref.piece]
                if (piece.onBridge != onDeck) continue
                val a = piece.points[ref.index - 1]
                val b = piece.points[ref.index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 0.01)) continue
                val near = SwiftMath.nearest(at, a, b)
                if (!(near.distance <= piece.half)) continue
                val travelled = piece.distances[ref.index - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
                val inLanes = near.distance <= piece.lanes
                val height = level(piece.along, piece.levels, travelled) + if (inLanes) piece.lift else SIDEWALK_LIFT
                val out = if (near.distance > 0.01) {
                    Point((at.x - near.point.x) / near.distance, (at.z - near.point.z) / near.distance)
                } else {
                    Point(dz / length, -dx / length)
                }
                val share = ((at.x - a.x) * dx + (at.z - a.z) * dz) / (length * length)
                var past = false
                if (share < 0.0 || share > 1.0) {
                    val joint = if (share < 0.0) ref.index - 1 else ref.index
                    if (joint == 0 || joint == piece.points.size - 1) {
                        past = true
                    } else {
                        val c = piece.points[joint]
                        val d = piece.points[if (share < 0.0) joint - 1 else joint + 1]
                        if (!((at.x - c.x) * (d.x - c.x) + (at.z - c.z) * (d.z - c.z) < 0.0)) continue
                    }
                }
                result.add(
                    Top(
                        height = height,
                        on = near.point,
                        way = Dir(dx / length, dz / length),
                        lane = if (inLanes) LaneHit(piece.lanes - near.distance, out) else null,
                        past = past,
                    ),
                )
            }
            return result
        }

        fun bends(at: Point, along: Dir, onDeck: Boolean, turning: Boolean): List<Point> {
            val hit = found(at, along, onDeck) ?: return emptyList()
            val piece = pieces[hit.piece]
            var low = 0
            var high = piece.along.size
            while (low < high) {
                val middle = (low + high) / 2
                if (piece.along[middle] < hit.travelled - STEP / 2.0) low = middle + 1 else high = middle
            }
            val result = mutableListOf<Point>()
            while (low < piece.along.size && piece.along[low] < hit.travelled + STEP / 2.0) {
                if (!turning || piece.bent[low]) result.add(piece.point(piece.along[low]))
                low += 1
            }
            return result
        }
    }

    fun key(x: Double, z: Double): ChunkKey =
        ChunkKey(SwiftMath.floorInt(x / CELL), SwiftMath.floorInt(z / CELL))

    fun half(kind: RoadKind, ramp: Boolean): Double =
        kind.width(ramp).toDouble() / 2.0 + if (ramp) 0.0 else kind.sidewalk().toDouble()

    fun taper(over: Float): Float =
        when {
            over <= 0f -> 0f
            over <= MERGED -> over
            else -> SwiftMath.max(0f, 2f * MERGED - over)
        }

    fun transitionGrade(kind: RoadKind, ramp: Boolean): Double = when (kind) {
        RoadKind.MOTORWAY -> if (ramp) 0.06 else 0.05
        RoadKind.TRUNK -> 0.06
        RoadKind.PRIMARY, RoadKind.SECONDARY -> 0.07
        RoadKind.TERTIARY -> 0.085
        RoadKind.MINOR, RoadKind.SERVICE -> 0.105
    }

    /** Decision 2255: the steepest a road is drawn off a bridge. */
    fun steepest(kind: RoadKind): Double = when (kind) {
        RoadKind.MOTORWAY -> 0.045
        RoadKind.TRUNK -> 0.05
        RoadKind.PRIMARY, RoadKind.SECONDARY -> 0.06
        RoadKind.TERTIARY -> 0.08
        RoadKind.MINOR, RoadKind.SERVICE -> 0.09
    }

    fun level(along: List<Double>, levels: List<Float>, at: Double): Float {
        if (levels.isEmpty()) return 0f
        if (levels.size <= 1) return levels[0]
        if (at <= along[0]) return levels[0]
        if (at >= along[along.size - 1]) return levels[levels.size - 1]
        var low = 1
        var high = along.size - 1
        while (low < high) {
            val middle = (low + high) / 2
            if (along[middle] < at) low = middle + 1 else high = middle
        }
        val span = along[low] - along[low - 1]
        val share = if (span > 0.0) ((at - along[low - 1]) / span).toFloat() else 0f
        return levels[low - 1] + (levels[low] - levels[low - 1]) * share
    }

    fun bends(along: List<Double>, levels: List<Float>, fixed: List<Boolean>): List<Int> {
        if (along.size <= 2) return along.indices.toList()
        val kept = mutableListOf(0)
        var from = 0
        for (to in 1 until along.size) {
            if (!(fixed[to] || to == along.size - 1)) continue
            val inner = mutableListOf<Int>()
            val spans = mutableListOf(from to to)
            while (spans.isNotEmpty()) {
                val (first, last) = spans.removeAt(spans.size - 1)
                if (last - first <= 1) continue
                val span = along[last] - along[first]
                var worst = TOLERANCE
                var at: Int? = null
                for (index in (first + 1) until last) {
                    val share = if (span > 0.0) ((along[index] - along[first]) / span).toFloat() else 0f
                    val off = abs(levels[index] - (levels[first] + (levels[last] - levels[first]) * share))
                    if (off > worst) {
                        worst = off
                        at = index
                    }
                }
                val bend = at ?: continue
                inner.add(bend)
                spans.add(first to bend)
                spans.add(bend to last)
            }
            inner.sort()
            kept.addAll(inner)
            kept.add(to)
            from = to
        }
        return kept
    }

    // endregion

    // region Builder algorithms (roadBed, appendOwnRoadBeds, bedCuts, addRoadBedWalls)

    /** Scene callbacks and mutable state mirroring `Map3DScene.Builder` for roadbed operations. */
    class Builder(
        val originX: Double = 0.0,
        val originY: Double = 0.0,
        val region: WorldRegion = WorldRegion(0.0, 0.0, 65_536.0, 65_536.0),
        val streetsRegion: StreetRegion = StreetRegion.TAIWAN,
        val drawnGround: (Float, Float) -> Float = { _, _ -> 0f },
        val bankGround: (Float, Float) -> Float = drawnGround,
        val surveyedStreetLevel: ((Double, Double) -> SurveyedLevel?)? = null,
        val hasFixedLevels: Boolean = false,
        val fixedLevel: (Point) -> FixedLevel? = { null },
        val hasRoadGrade: Boolean = false,
        val roadGradeProfile: (Point, Dir?, Boolean) -> RoadGradeProfile? = { _, _, _ -> null },
        val trackCover: TrackCover = TrackCover(),
        val bridgesTrench: (Point, Dir) -> Boolean = { _, _ -> false },
        val roadRise: (Point, Dir?, Boolean) -> RoadRiseResult = { _, _, _ -> RoadRiseResult(0f, false) },
        var roadBed: RoadBed = RoadBed(),
        val meshes: MutableMap<ChunkKey, Mesh> = LinkedHashMap(),
        /** Decision 2237: the ends of the landmark bridges' decks whose approaches may reach the region. */
        val bridgeDeckEnds: () -> List<BridgeDeckEnd> = { emptyList() },
    ) {
        fun prepareRoadCutBuildings(buildings: List<BuildingFootprint>) {
            roadBed.buildingGuard.add(buildings, originX, originY, METRE)
        }

        fun bedLevelNoLevels(at: Point, along: Dir, half: Double, onBridge: Boolean = false): Float {
            val left = Point(at.x + along.z * half, at.z - along.x * half)
            val right = Point(at.x - along.z * half, at.z + along.x * half)
            var highest = Float.NEGATIVE_INFINITY
            for (t in SwiftMath.splits(left, right, originX, originY)) {
                val x = (left.x + (right.x - left.x) * t).toFloat()
                val z = (left.z + (right.z - left.z) * t).toFloat()
                highest = SwiftMath.max(highest, if (onBridge) drawnGround(x, z) else bankGround(x, z))
            }
            val own = if (onBridge) drawnGround(at.x.toFloat(), at.z.toFloat()) else bankGround(at.x.toFloat(), at.z.toFloat())
            return SwiftMath.max(own, highest - SLACK)
        }

        fun bedLevel(at: Point, along: Dir, half: Double, onBridge: Boolean = false): Float {
            val bed = bedLevelNoLevels(at, along, half, onBridge)
            if (onBridge) return bed
            val surveyed = surveyedStreetLevel?.invoke(at.x, at.z) ?: return bed
            if (!(surveyed.level > bed)) return bed
            return bed + surveyed.weight * SwiftMath.min(surveyed.level - bed, STREET_LEVELS_MOST)
        }

        fun buildRoadBed(map: BaseMapInput): RoadBed {
            val result = RoadBed(buildingGuard = roadBed.buildingGuard.copy())
            val low = Point((region.minX - originX) / METRE - REACH, (region.minY - originY) / METRE - REACH)
            val high = Point((region.maxX - originX) / METRE + REACH, (region.maxY - originY) / METRE + REACH)
            fun near(points: List<Point>): Boolean {
                var minX = Double.POSITIVE_INFINITY
                var minZ = Double.POSITIVE_INFINITY
                var maxX = Double.NEGATIVE_INFINITY
                var maxZ = Double.NEGATIVE_INFINITY
                for (p in points) {
                    minX = SwiftMath.min(minX, p.x)
                    minZ = SwiftMath.min(minZ, p.z)
                    maxX = SwiftMath.max(maxX, p.x)
                    maxZ = SwiftMath.max(maxZ, p.z)
                }
                return maxX >= low.x && minX <= high.x && maxZ >= low.z && minZ <= high.z
            }

            class LineSpec(
                val kind: RoadKind,
                val isRamp: Boolean,
                val half: Double,
                val lanes: Double,
                val lift: Float,
                val onBridge: Boolean,
                val points: List<Point>,
            )

            val lines = mutableListOf<LineSpec>()
            for (r in map.groundRoads) {
                if (near(r.points)) {
                    lines.add(
                        LineSpec(
                            r.kind, r.isRamp, half(r.kind, r.isRamp),
                            (r.kind.width(r.isRamp) / 2f).toDouble(), r.kind.lift(), false, r.points,
                        ),
                    )
                }
            }
            for (b in map.bridges) {
                if (near(b.points)) {
                    lines.add(
                        LineSpec(
                            b.kind, b.isRamp, half(b.kind, b.isRamp),
                            (b.kind.width(b.isRamp) / 2f).toDouble(), b.kind.lift(), true, b.points,
                        ),
                    )
                }
            }
            for (line in lines) {
                if (line.points.size < 2) continue
                val distances = ArrayList<Double>(line.points.size)
                distances.add(0.0)
                for (i in 0 until line.points.size - 1) {
                    val a = line.points[i]
                    val b = line.points[i + 1]
                    distances.add(distances[distances.size - 1] + sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)))
                }
                if (!(distances[distances.size - 1] > 0.01)) continue
                result.pieces.add(
                    Piece(
                        onBridge = line.onBridge,
                        half = line.half,
                        lanes = line.lanes,
                        lift = line.lift,
                        points = line.points,
                        distances = distances,
                        kind = line.kind,
                        isRamp = line.isRamp,
                    ),
                )
            }
            if (result.pieces.isEmpty()) return result

            // 1. Sample every piece and build initial target elevations.
            val places = ArrayList<MutableList<Point>>(result.pieces.size)
            val ways = ArrayList<MutableList<Dir>>(result.pieces.size)
            val alongs = ArrayList<MutableList<Double>>(result.pieces.size)
            val raw = ArrayList<MutableList<Float>>(result.pieces.size)
            val fixes = ArrayList<MutableList<Boolean>>(result.pieces.size)
            val surveyHits = ArrayList<MutableList<Boolean>>(result.pieces.size)
            val east = originX / METRE
            val south = originY / METRE

            for (piece in result.pieces) {
                val place = mutableListOf<Point>()
                val way = mutableListOf<Dir>()
                val along = mutableListOf<Double>()
                val levels = mutableListOf<Float>()
                val fixed = mutableListOf<Boolean>()
                val hitSurvey = mutableListOf<Boolean>()

                fun targetElevation(p: Point, dir: Dir): Pair<Float, Boolean> {
                    val terrainRaw = bedLevelNoLevels(p, dir, piece.half, piece.onBridge)
                    if (piece.onBridge || piece.kind == RoadKind.MOTORWAY) return terrainRaw to false
                    val found = surveyedStreetLevel?.invoke(p.x, p.z) ?: return terrainRaw to false
                    if (!(found.weight > 0f)) return terrainRaw to false
                    val center = bankGround(p.x.toFloat(), p.z.toFloat())
                    val clamped = SwiftMath.min(SwiftMath.max(found.level, center - MAX_SURVEY_CUT), center + MAX_SURVEY_FILL)
                    val blended = terrainRaw * (1f - found.weight) + clamped * found.weight
                    return blended to true
                }

                for (index in 1 until piece.points.size) {
                    val a = piece.points[index - 1]
                    val b = piece.points[index]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = sqrt(dx * dx + dz * dz)
                    if (!(length > 0.01)) continue
                    val direction = Dir(dx / length, dz / length)
                    val first = targetElevation(a, direction)
                    if (along.isNotEmpty() && abs(along[along.size - 1] - piece.distances[index - 1]) < 1e-9) {
                        if (!first.second) {
                            levels[levels.size - 1] = SwiftMath.max(levels[levels.size - 1], first.first)
                        }
                        hitSurvey[hitSurvey.size - 1] = hitSurvey[hitSurvey.size - 1] || first.second
                    } else {
                        place.add(a)
                        way.add(direction)
                        along.add(piece.distances[index - 1])
                        levels.add(first.first)
                        fixed.add(true)
                        hitSurvey.add(first.second)
                    }
                    val splitList = SwiftMath.splits(a, b, originX, originY)
                    val innerSplits = if (splitList.size > 2) splitList.subList(1, splitList.size - 1) else emptyList()
                    val splitSet = LinkedHashSet(innerSplits)
                    val between = mutableListOf<Pair<Double, Boolean>>()
                    for (sp in splitSet) between.add((sp * length) to false)
                    val start = (east + a.x) * direction.x + (south + a.z) * direction.z
                    var number = SwiftMath.floorInt(start / STEP) + 1
                    while (number.toDouble() * STEP < start + length - 0.01) {
                        val travelled = number.toDouble() * STEP - start
                        if (travelled > 0.01 && between.none { abs(it.first - travelled) < 0.01 }) {
                            between.add(travelled to false)
                        }
                        number += 1
                    }
                    between.sortWith { u, v -> if (u.first < v.first) -1 else if (u.first > v.first) 1 else 0 }
                    for (sample in between) {
                        val p = Point(a.x + direction.x * sample.first, a.z + direction.z * sample.first)
                        val target = targetElevation(p, direction)
                        place.add(p)
                        way.add(direction)
                        along.add(piece.distances[index - 1] + sample.first)
                        levels.add(target.first)
                        fixed.add(sample.second)
                        hitSurvey.add(target.second)
                    }
                    val endTarget = targetElevation(b, direction)
                    place.add(b)
                    way.add(direction)
                    along.add(piece.distances[index])
                    levels.add(endTarget.first)
                    fixed.add(true)
                    hitSurvey.add(endTarget.second)
                }
                places.add(place)
                ways.add(way)
                alongs.add(along)
                raw.add(levels)
                fixes.add(fixed)
                surveyHits.add(hitSurvey)
            }

            // 2. Discover degree-2 collinear continuations across tile seams / road splits for smooth LOESS.
            data class EndpointInfo(val piece: Int, val atStart: Boolean, val point: Point, val away: Dir)
            val endBuckets = LinkedHashMap<ChunkKey, MutableList<EndpointInfo>>()
            fun endKey(p: Point): ChunkKey = ChunkKey(SwiftMath.floorInt(p.x / 2.0), SwiftMath.floorInt(p.z / 2.0))
            for (r in result.pieces.indices) {
                if (result.pieces[r].onBridge || places[r].isEmpty()) continue
                val p0 = places[r][0]
                val w0 = ways[r][0]
                val pe = places[r][places[r].size - 1]
                val we = ways[r][ways[r].size - 1]
                val sInfo = EndpointInfo(r, true, p0, w0)
                val eInfo = EndpointInfo(r, false, pe, Dir(-we.x, -we.z))
                endBuckets.getOrPut(endKey(p0)) { mutableListOf() }.add(sInfo)
                endBuckets.getOrPut(endKey(pe)) { mutableListOf() }.add(eInfo)
            }
            fun nearEndpoints(p: Point): List<EndpointInfo> {
                val k = endKey(p)
                val out = mutableListOf<EndpointInfo>()
                for (dr in -1..1) {
                    for (dc in -1..1) {
                        for (item in endBuckets[ChunkKey(k.column + dc, k.row + dr)].orEmpty()) {
                            if (SwiftMath.hypot(item.point.x - p.x, item.point.z - p.z) <= 0.8) out.add(item)
                        }
                    }
                }
                return out
            }

            data class ChainLink(val piece: Int, val reverse: Boolean)
            val chainPrev = arrayOfNulls<ChainLink>(result.pieces.size)
            val chainNext = arrayOfNulls<ChainLink>(result.pieces.size)
            for (r in result.pieces.indices) {
                if (result.pieces[r].onBridge || result.pieces[r].kind == RoadKind.MOTORWAY || places[r].isEmpty()) continue
                for (atStart in listOf(true, false)) {
                    val p = if (atStart) places[r][0] else places[r][places[r].size - 1]
                    val wLast = ways[r][ways[r].size - 1]
                    val myAway = if (atStart) ways[r][0] else Dir(-wLast.x, -wLast.z)
                    val hits = nearEndpoints(p).filter { it.piece != r || it.atStart != atStart }
                    if (hits.size != 1) continue
                    val other = hits[0]
                    val op = result.pieces[other.piece]
                    val rp = result.pieces[r]
                    if (op.onBridge || op.kind == RoadKind.MOTORWAY || abs(op.priority - rp.priority) > 2) continue
                    val dot = (-myAway.x) * other.away.x + (-myAway.z) * other.away.z
                    if (!(dot > 0.7)) continue
                    val backHits = nearEndpoints(other.point).filter { it.piece != other.piece || it.atStart != other.atStart }
                    if (backHits.size != 1) continue
                    if (atStart) {
                        chainPrev[r] = ChainLink(other.piece, other.atStart)
                    } else {
                        chainNext[r] = ChainLink(other.piece, !other.atStart)
                    }
                }
            }

            /**
             * Piece `r`'s heights along it, with those of the roads it carries on into for `radius` metres
             * past each end, and where its own begin among them.
             */
            fun extended(r: Int, radius: Double): Triple<List<Double>, List<Float>, Int> {
                val myLength = alongs[r][alongs[r].size - 1]
                val extS = mutableListOf<Double>()
                val extY = mutableListOf<Float>()
                val visited = LinkedHashSet<Int>()
                visited.add(r)

                val backNodes = mutableListOf<Pair<Double, Float>>()
                var curLink = chainPrev[r]
                var backOffset = 0.0
                while (curLink != null && backOffset < radius && !visited.contains(curLink.piece) && alongs[curLink.piece].isNotEmpty()) {
                    visited.add(curLink.piece)
                    val lp = curLink.piece
                    val lLen = alongs[lp][alongs[lp].size - 1]
                    if (!curLink.reverse) {
                        var idx = alongs[lp].size - 2
                        while (idx >= 0) {
                            val d = backOffset + (lLen - alongs[lp][idx])
                            if (d > radius) break
                            backNodes.add((-d) to raw[lp][idx])
                            idx -= 1
                        }
                        curLink = chainPrev[lp]
                    } else {
                        for (idx in 1 until alongs[lp].size) {
                            val d = backOffset + alongs[lp][idx]
                            if (d > radius) break
                            backNodes.add((-d) to raw[lp][idx])
                        }
                        curLink = chainNext[lp]
                    }
                    backOffset += lLen
                }
                for (i in backNodes.size - 1 downTo 0) {
                    extS.add(backNodes[i].first)
                    extY.add(backNodes[i].second)
                }
                val myStartIdx = extS.size
                for (idx in alongs[r].indices) {
                    extS.add(alongs[r][idx])
                    extY.add(raw[r][idx])
                }

                curLink = chainNext[r]
                var fwdOffset = myLength
                val visitedFwd = LinkedHashSet<Int>()
                visitedFwd.add(r)
                while (curLink != null && (fwdOffset - myLength) < radius && !visitedFwd.contains(curLink.piece) && alongs[curLink.piece].isNotEmpty()) {
                    visitedFwd.add(curLink.piece)
                    val lp = curLink.piece
                    val lLen = alongs[lp][alongs[lp].size - 1]
                    if (!curLink.reverse) {
                        for (idx in 1 until alongs[lp].size) {
                            val d = alongs[lp][idx]
                            if (fwdOffset + d - myLength > radius) break
                            extS.add(fwdOffset + d)
                            extY.add(raw[lp][idx])
                        }
                        curLink = chainNext[lp]
                    } else {
                        var idx = alongs[lp].size - 2
                        while (idx >= 0) {
                            val d = lLen - alongs[lp][idx]
                            if (fwdOffset + d - myLength > radius) break
                            extS.add(fwdOffset + d)
                            extY.add(raw[lp][idx])
                            idx -= 1
                        }
                        curLink = chainPrev[lp]
                    }
                    fwdOffset += lLen
                }
                return Triple(extS, extY, myStartIdx)
            }

            // Decision 2255: the elevation data's lone peaks and pits are no road's, across a road's pieces.
            val filtered = result.pieces.indices.map { r ->
                if (result.pieces[r].onBridge || result.pieces[r].kind == RoadKind.MOTORWAY || alongs[r].size < 2) {
                    raw[r]
                } else {
                    val (along, levels, own) = extended(r, Map3DRoadSlopeEngine.SPIKE_WIDTH * 2)
                    Map3DRoadSlopeEngine.withoutSpikes(levels, along).subList(own, own + raw[r].size).toMutableList()
                }
            }
            for (r in filtered.indices) raw[r] = filtered[r]

            // 3. Longitudinal LOESS (weighted local linear fit) across each road & collinear continuations.
            val smoothed = ArrayList<MutableList<Float>>(raw.size)
            for (row in raw) smoothed.add(row.toMutableList())

            for (r in result.pieces.indices) {
                if (result.pieces[r].onBridge || result.pieces[r].kind == RoadKind.MOTORWAY || alongs[r].size < 2) continue
                val isSurvey = surveyHits[r].contains(true)
                val radius = if (isSurvey) SURVEY_RADIUS else SMOOTH_RADIUS
                val sigma = if (isSurvey) SURVEY_SIGMA else SMOOTH_SIGMA
                val inv2s2 = -0.5 / (sigma * sigma)
                val (extS, extY, myStartIdx) = extended(r, radius)

                var lo = 0
                var hi = 0
                for (idx in alongs[r].indices) {
                    val s0 = extS[myStartIdx + idx]
                    while (lo < extS.size && extS[lo] < s0 - radius) lo += 1
                    while (hi < extS.size && extS[hi] <= s0 + radius) hi += 1
                    var sumW = 0.0
                    var sumS = 0.0
                    var sumY = 0.0
                    var minY = Float.POSITIVE_INFINITY
                    var maxY = Float.NEGATIVE_INFINITY
                    for (j in lo until hi) {
                        val ds = extS[j] - s0
                        val w = SwiftMath.exp(ds * ds * inv2s2)
                        sumW += w
                        sumS += w * extS[j]
                        sumY += w * extY[j].toDouble()
                        minY = SwiftMath.min(minY, extY[j])
                        maxY = SwiftMath.max(maxY, extY[j])
                    }
                    if (sumW > 0.0) {
                        val sBar = sumS / sumW
                        val yBar = sumY / sumW
                        var varS = 0.0
                        var covSY = 0.0
                        for (j in lo until hi) {
                            val ds = extS[j] - s0
                            val w = SwiftMath.exp(ds * ds * inv2s2)
                            val dsBar = extS[j] - sBar
                            varS += w * dsBar * dsBar
                            covSY += w * dsBar * (extY[j].toDouble() - yBar)
                        }
                        val yEst = if (varS > 1.0) yBar + (covSY / varS) * (s0 - sBar) else yBar
                        val lowerBound = if (isSurvey) minY - 0.35f else SwiftMath.max(minY - 0.35f, raw[r][idx] - 0.70f)
                        val upperBound = if (isSurvey) maxY + 0.35f else SwiftMath.min(maxY + 0.35f, raw[r][idx] + 0.12f)
                        val clamped = SwiftMath.min(SwiftMath.max(yEst.toFloat(), lowerBound), upperBound)
                        smoothed[r][idx] = clamped
                    }
                }
            }

            // Preserve exact non-water fixed site levels (airfield runways, etc.).
            if (hasFixedLevels) {
                for (r in result.pieces.indices) {
                    if (result.pieces[r].onBridge || result.pieces[r].kind == RoadKind.MOTORWAY) continue
                    for (i in places[r].indices) {
                        val fixed = fixedLevel(places[r][i])
                        if (fixed != null && fixed.isGround) {
                            smoothed[r][i] = fixed.height
                            fixes[r][i] = true
                        }
                    }
                }
            }

            // 4. Register spatial index on smoothed segments for junction discovery & queries.
            val segCells = LinkedHashMap<ChunkKey, MutableList<Pair<Int, Int>>>()
            fun segKey(x: Double, z: Double): ChunkKey = ChunkKey(SwiftMath.floorInt(x / 16.0), SwiftMath.floorInt(z / 16.0))
            for (r in result.pieces.indices) {
                if (result.pieces[r].onBridge) continue
                val pts = result.pieces[r].points
                for (sIdx in 1 until pts.size) {
                    val a = pts[sIdx - 1]
                    val b = pts[sIdx]
                    val pad = result.pieces[r].half + 12.0
                    val kLo = segKey(SwiftMath.min(a.x, b.x) - pad, SwiftMath.min(a.z, b.z) - pad)
                    val kHi = segKey(SwiftMath.max(a.x, b.x) + pad, SwiftMath.max(a.z, b.z) + pad)
                    if (kHi.column - kLo.column >= 100 || kHi.row - kLo.row >= 100) continue
                    for (row in kLo.row..kHi.row) {
                        for (col in kLo.column..kHi.column) {
                            segCells.getOrPut(ChunkKey(col, row)) { mutableListOf() }.add(r to sIdx)
                        }
                    }
                }
            }

            fun effectiveElevation(pieceIdx: Int, distance: Double, point: Point, dir: Dir): Float {
                val bed = level(alongs[pieceIdx], smoothed[pieceIdx], distance)
                if (result.pieces[pieceIdx].kind == RoadKind.MOTORWAY && hasRoadGrade) {
                    val graded = roadGradeProfile(point, dir, false)
                    if (graded != null) return graded.height
                }
                return bed
            }

            fun nearestSampleIndex(pieceIdx: Int, targetS: Double): Int {
                val arr = alongs[pieceIdx]
                var lo = 0
                var hi = arr.size - 1
                while (lo < hi) {
                    val mid = (lo + hi) / 2
                    if (arr[mid] < targetS) lo = mid + 1 else hi = mid
                }
                if (lo > 0 && abs(arr[lo - 1] - targetS) < abs(arr[lo] - targetS)) return lo - 1
                return lo
            }

            data class JuncMember(val piece: Int, val s: Double, val isEndpoint: Boolean)
            class JunctionNode(val members: MutableList<JuncMember> = mutableListOf(), var anchor: Float? = null)
            val junctions = mutableListOf<JunctionNode>()
            val endpointUsed = LinkedHashSet<Int>()

            // 4a. Endpoint-to-endpoint clusters & T-junctions
            for (r in result.pieces.indices) {
                if (result.pieces[r].onBridge || places[r].isEmpty()) continue
                for (isStart in listOf(true, false)) {
                    val keyId = r * 2 + if (isStart) 0 else 1
                    if (endpointUsed.contains(keyId)) continue
                    val pt = if (isStart) places[r][0] else places[r][places[r].size - 1]
                    val sMe = if (isStart) 0.0 else alongs[r][alongs[r].size - 1]
                    val node = JunctionNode(mutableListOf(JuncMember(r, sMe, true)))
                    endpointUsed.add(keyId)
                    for (ep in nearEndpoints(pt)) {
                        val eid = ep.piece * 2 + if (ep.atStart) 0 else 1
                        if (endpointUsed.add(eid)) {
                            val sOther = if (ep.atStart) 0.0 else alongs[ep.piece][alongs[ep.piece].size - 1]
                            node.members.add(JuncMember(ep.piece, sOther, true))
                        }
                    }
                    val seenPieces = LinkedHashSet<Int>()
                    for (m in node.members) seenPieces.add(m.piece)
                    for ((other, seg) in segCells[segKey(pt.x, pt.z)].orEmpty()) {
                        if (seenPieces.contains(other)) continue
                        val pts = result.pieces[other].points
                        val a = pts[seg - 1]
                        val b = pts[seg]
                        val near = SwiftMath.nearest(pt, a, b)
                        if (!(near.distance <= 0.8)) continue
                        val dx = b.x - a.x
                        val dz = b.z - a.z
                        val len = sqrt(dx * dx + dz * dz)
                        if (!(len > 0.01)) continue
                        val travelled = result.pieces[other].distances[seg - 1] +
                            ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / len
                        seenPieces.add(other)
                        node.members.add(JuncMember(other, travelled, false))
                    }
                    if (node.members.size == 2 && node.members[0].isEndpoint && node.members[1].isEndpoint) {
                        val p0 = node.members[0].piece
                        val p1 = node.members[1].piece
                        if (chainPrev[p0]?.piece == p1 || chainNext[p0]?.piece == p1) {
                            val i0 = nearestSampleIndex(p0, node.members[0].s)
                            val i1 = nearestSampleIndex(p1, node.members[1].s)
                            val h0 = smoothed[p0][i0]
                            val h1 = smoothed[p1][i1]
                            if (result.pieces[p0].priority == result.pieces[p1].priority) {
                                if (abs(h0 - h1) > 0.002f) {
                                    val avg = (h0 + h1) * 0.5f
                                    smoothed[p0][i0] = avg
                                    smoothed[p1][i1] = avg
                                }
                                continue
                            }
                        }
                    }
                    if (node.members.size >= 2) junctions.add(node)
                }
            }

            // 4b. At-grade mid-segment crossings (without shared endpoints)
            val crossedPairs = LinkedHashSet<Long>()
            for (r in result.pieces.indices) {
                if (result.pieces[r].onBridge) continue
                val ptsA = result.pieces[r].points
                for (sA in 1 until ptsA.size) {
                    val a1 = ptsA[sA - 1]
                    val a2 = ptsA[sA]
                    val adx = a2.x - a1.x
                    val adz = a2.z - a1.z
                    val aLen = SwiftMath.hypot(adx, adz)
                    if (!(aLen > 0.01)) continue
                    val aDir = Dir(adx / aLen, adz / aLen)
                    val kLo = segKey(SwiftMath.min(a1.x, a2.x) - 2.0, SwiftMath.min(a1.z, a2.z) - 2.0)
                    val kHi = segKey(SwiftMath.max(a1.x, a2.x) + 2.0, SwiftMath.max(a1.z, a2.z) + 2.0)
                    if (kHi.column - kLo.column >= 100 || kHi.row - kLo.row >= 100) continue
                    val candidateSegs = mutableListOf<Pair<Int, Int>>()
                    val seenSegKeys = LinkedHashSet<Long>()
                    for (row in kLo.row..kHi.row) {
                        for (col in kLo.column..kHi.column) {
                            for (item in segCells[ChunkKey(col, row)].orEmpty()) {
                                if (item.first <= r) continue
                                val sk = (item.first.toLong() shl 32) or (item.second.toLong() and 0xFFFF_FFFFL)
                                if (seenSegKeys.add(sk)) candidateSegs.add(item)
                            }
                        }
                    }
                    for ((other, sB) in candidateSegs) {
                        val pairKey = (r.toLong() shl 32) or (other.toLong() and 0xFFFF_FFFFL)
                        if (crossedPairs.contains(pairKey)) continue
                        val isMotA = result.pieces[r].kind == RoadKind.MOTORWAY
                        val isMotB = result.pieces[other].kind == RoadKind.MOTORWAY
                        if (isMotA != isMotB) continue
                        val ptsB = result.pieces[other].points
                        val b1 = ptsB[sB - 1]
                        val b2 = ptsB[sB]
                        val share = SwiftMath.crossing(a1, a2, b1, b2) ?: continue
                        val pCross = Point(a1.x + adx * share, a1.z + adz * share)
                        val nearEndA = SwiftMath.min(
                            SwiftMath.hypot(pCross.x - places[r][0].x, pCross.z - places[r][0].z),
                            SwiftMath.hypot(pCross.x - places[r][places[r].size - 1].x, pCross.z - places[r][places[r].size - 1].z),
                        )
                        val nearEndB = SwiftMath.min(
                            SwiftMath.hypot(pCross.x - places[other][0].x, pCross.z - places[other][0].z),
                            SwiftMath.hypot(pCross.x - places[other][places[other].size - 1].x, pCross.z - places[other][places[other].size - 1].z),
                        )
                        if (nearEndA < 1.5 || nearEndB < 1.5) continue
                        val bdx = b2.x - b1.x
                        val bdz = b2.z - b1.z
                        val bLen = SwiftMath.hypot(bdx, bdz)
                        if (!(bLen > 0.01)) continue
                        val sDistA = result.pieces[r].distances[sA - 1] + aLen * share
                        val sDistB = result.pieces[other].distances[sB - 1] +
                            ((pCross.x - b1.x) * bdx + (pCross.z - b1.z) * bdz) / bLen
                        val hA = effectiveElevation(r, sDistA, pCross, aDir)
                        val hB = effectiveElevation(other, sDistB, pCross, Dir(bdx / bLen, bdz / bLen))
                        if (!(abs(hA - hB) <= 4.0f)) continue
                        crossedPairs.add(pairKey)
                        junctions.add(
                            JunctionNode(
                                mutableListOf(
                                    JuncMember(r, sDistA, false),
                                    JuncMember(other, sDistB, false),
                                ),
                            ),
                        )
                    }
                }
            }

            val railTargets = Array(result.pieces.size) { LinkedHashMap<Int, Float>() }

            data class AnchorSpec(val s: Double, val target: Float, val plateau: Double)
            class AnchorSpan(
                val s: Double,
                var sLo: Double,
                var sHi: Double,
                val target: Float,
                var deltaLo: Float,
                var deltaHi: Float,
                var reachLo: Double,
                var reachHi: Double,
            )

            fun applyAnchors(r: Int, anchors: List<AnchorSpec>) {
                if (anchors.isEmpty() || result.pieces[r].kind == RoadKind.MOTORWAY) return
                val orig = smoothed[r].toList()
                val sorted = anchors.sortedWith { u, v -> if (u.s < v.s) -1 else if (u.s > v.s) 1 else 0 }
                val merged = mutableListOf<AnchorSpan>()
                val tGrade = if (railTargets[r].isEmpty()) {
                    transitionGrade(result.pieces[r].kind, result.pieces[r].isRamp)
                } else {
                    STREET_RAMP.toDouble()
                }
                for (anc in sorted) {
                    var loS = anc.s - anc.plateau
                    val hiS = anc.s + anc.plateau
                    val centerIdx = nearestSampleIndex(r, anc.s)
                    fixes[r][centerIdx] = true
                    if (merged.isNotEmpty() && loS <= merged[merged.size - 1].sHi + 0.5) {
                        val last = merged[merged.size - 1]
                        if (abs(anc.target - last.target) <= 0.02f) {
                            val sLo = SwiftMath.min(last.sLo, loS)
                            val sHi = SwiftMath.max(last.sHi, hiS)
                            val ndLo = anc.target - level(alongs[r], orig, sLo)
                            val ndHi = anc.target - level(alongs[r], orig, sHi)
                            val nrLo = SwiftMath.min(JUNCTION_MAX_REACH, SwiftMath.max(JUNCTION_MIN_REACH, abs(ndLo.toDouble()) / tGrade))
                            val nrHi = SwiftMath.min(JUNCTION_MAX_REACH, SwiftMath.max(JUNCTION_MIN_REACH, abs(ndHi.toDouble()) / tGrade))
                            merged[merged.size - 1] = AnchorSpan(
                                s = (last.s + anc.s) * 0.5,
                                sLo = sLo,
                                sHi = sHi,
                                target = anc.target,
                                deltaLo = ndLo,
                                deltaHi = ndHi,
                                reachLo = SwiftMath.max(last.reachLo, nrLo),
                                reachHi = SwiftMath.max(last.reachHi, nrHi),
                            )
                            for (idx in alongs[r].indices) {
                                if (alongs[r][idx] >= sLo - 0.1 && alongs[r][idx] <= sHi + 0.1) fixes[r][idx] = true
                            }
                            continue
                        } else {
                            val mid = (last.s + anc.s) * 0.5
                            val clippedLastHi = SwiftMath.min(last.sHi, mid - 0.15)
                            last.sHi = SwiftMath.max(last.s, clippedLastHi)
                            val lastOrigHi = level(alongs[r], orig, last.sHi)
                            last.deltaHi = last.target - lastOrigHi
                            loS = SwiftMath.min(anc.s, SwiftMath.max(loS, mid + 0.15))
                        }
                    }
                    for (idx in alongs[r].indices) {
                        if (alongs[r][idx] >= loS - 0.1 && alongs[r][idx] <= hiS + 0.1) fixes[r][idx] = true
                    }
                    val origLo = level(alongs[r], orig, loS)
                    val origHi = level(alongs[r], orig, hiS)
                    val dLo = anc.target - origLo
                    val dHi = anc.target - origHi
                    val rLo = SwiftMath.min(JUNCTION_MAX_REACH, SwiftMath.max(JUNCTION_MIN_REACH, abs(dLo.toDouble()) / tGrade))
                    val rHi = SwiftMath.min(JUNCTION_MAX_REACH, SwiftMath.max(JUNCTION_MIN_REACH, abs(dHi.toDouble()) / tGrade))
                    merged.add(AnchorSpan(anc.s, loS, hiS, anc.target, dLo, dHi, rLo, rHi))
                }
                fun smoothstepDown(u: Double): Float {
                    val t = SwiftMath.min(SwiftMath.max(u, 0.0), 1.0)
                    return (1.0 - t * t * (3.0 - 2.0 * t)).toFloat()
                }
                for (i in alongs[r].indices) {
                    val pinned = railTargets[r][i]
                    if (pinned != null) {
                        smoothed[r][i] = pinned
                        fixes[r][i] = true
                        continue
                    }
                    val s = alongs[r][i]
                    val span = merged.firstOrNull { s >= it.sLo - 0.05 && s <= it.sHi + 0.05 }
                    if (span != null) {
                        smoothed[r][i] = span.target
                        fixes[r][i] = true
                        continue
                    }
                    val d: Float = if (s < merged[0].sLo) {
                        merged[0].deltaLo * smoothstepDown((merged[0].sLo - s) / merged[0].reachLo)
                    } else if (s > merged[merged.size - 1].sHi) {
                        val last = merged[merged.size - 1]
                        last.deltaHi * smoothstepDown((s - last.sHi) / last.reachHi)
                    } else {
                        var hi = 1
                        while (hi < merged.size - 1 && merged[hi].sLo < s) hi += 1
                        val a = merged[hi - 1]
                        val b = merged[hi]
                        val gap = b.sLo - a.sHi
                        if (gap <= a.reachHi + b.reachLo) {
                            val t = if (gap > 0.0) (s - a.sHi) / gap else 0.0
                            val wB = (t * t * (3.0 - 2.0 * t)).toFloat()
                            a.deltaHi * (1f - wB) + b.deltaLo * wB
                        } else {
                            a.deltaHi * smoothstepDown((s - a.sHi) / a.reachHi) +
                                b.deltaLo * smoothstepDown((b.sLo - s) / b.reachLo)
                        }
                    }
                    smoothed[r][i] = orig[i] + d
                }
            }

            // 4c. Tier 100: Surface level crossings
            val railPinned = Array(result.pieces.size) { LinkedHashSet<Int>() }
            val allSurfaceTracks = trackCover.pieces.filter { !it.isTunnel && !it.isViaduct && !it.isEmbedded }
            if (allSurfaceTracks.isNotEmpty()) {
                /**
                 * Decision 2611: the surface track in the squares the road from `a` to `b` may touch, in
                 * the pieces' order: what crosses it there, without asking the whole network's track.
                 */
                fun surfaceTracks(a: Point, b: Point): List<TrackPiece> {
                    val low = Trenches.trackCoverKey(SwiftMath.min(a.x, b.x).toFloat(), SwiftMath.min(a.z, b.z).toFloat())
                    val high = Trenches.trackCoverKey(SwiftMath.max(a.x, b.x).toFloat(), SwiftMath.max(a.z, b.z).toFloat())
                    // (A road so long that its squares are more than the track.)
                    if ((high.column - low.column + 1).toLong() * (high.row - low.row + 1) > allSurfaceTracks.size) return allSurfaceTracks
                    val found = mutableListOf<Int>()
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) trackCover.cells[ChunkKey(column, row)]?.let { found.addAll(it) }
                    }
                    if (found.isEmpty()) return emptyList()
                    found.sort()
                    val tracks = mutableListOf<TrackPiece>()
                    var last = -1
                    for (number in found) {
                        if (number == last) continue
                        last = number
                        val piece = trackCover.pieces[number]
                        if (!piece.isTunnel && !piece.isViaduct && !piece.isEmbedded) tracks.add(piece)
                    }
                    return tracks
                }
                for (r in result.pieces.indices) {
                    if (result.pieces[r].onBridge || result.pieces[r].kind == RoadKind.MOTORWAY) continue
                    val pts = result.pieces[r].points
                    val anchors = mutableListOf<AnchorSpec>()
                    for (seg in 1 until pts.size) {
                        val a = pts[seg - 1]
                        val b = pts[seg]
                        val dx = b.x - a.x
                        val dz = b.z - a.z
                        val len = SwiftMath.hypot(dx, dz)
                        if (!(len > 0.01)) continue
                        val way = Dir(dx / len, dz / len)
                        for (piece in surfaceTracks(a, b)) {
                            val ta = Point(piece.a.x.toDouble(), piece.a.z.toDouble())
                            val tb = Point(piece.b.x.toDouble(), piece.b.z.toDouble())
                            val share = SwiftMath.crossing(a, b, ta, tb) ?: continue
                            val p = Point(a.x + dx * share, a.z + dz * share)
                            if (bridgesTrench(p, way)) continue
                            val tDx = tb.x - ta.x
                            val tDz = tb.z - ta.z
                            val tLen2 = tDx * tDx + tDz * tDz
                            val tt = if (tLen2 > 0.0) {
                                SwiftMath.min(SwiftMath.max(((p.x - ta.x) * tDx + (p.z - ta.z) * tDz) / tLen2, 0.0), 1.0).toFloat()
                            } else {
                                0f
                            }
                            val trackGround = piece.groundA + (piece.groundB - piece.groundA) * tt
                            val sCross = result.pieces[r].distances[seg - 1] + len * share
                            val cur = level(alongs[r], smoothed[r], sCross)
                            if (abs(trackGround - cur) <= 1.5f) {
                                anchors.add(AnchorSpec(sCross, trackGround, 4.0))
                                for (i in alongs[r].indices) {
                                    if (abs(alongs[r][i] - sCross) <= 4.0 && !railPinned[r].contains(i)) {
                                        railPinned[r].add(i)
                                        railTargets[r][i] = trackGround
                                    }
                                }
                            }
                        }
                    }
                    if (anchors.isNotEmpty()) applyAnchors(r, anchors)
                }
            }

            // Decision 2237: the roads that end on a landmark bridge brought to its deck.
            val deckAnchors = java.util.TreeMap<Int, MutableList<AnchorSpec>>()

            /**
             * Raises (or lowers) each road that ends on a landmark bridge to its deck, and with it every road
             * joined to it, by less the further along them, at no more than its grade.
             */
            fun bringRoadsToDecks() {
                val decks = bridgeDeckEnds()
                if (decks.isEmpty()) return
                for (r in result.pieces.indices) {
                    if (result.pieces[r].onBridge || result.pieces[r].kind == RoadKind.MOTORWAY || places[r].size < 2) continue
                    for (isStart in listOf(true, false)) {
                        val end = if (isStart) 0 else places[r].size - 1
                        val way = ways[r][end]
                        val sign = if (isStart) 1.0 else -1.0
                        val deck = decks.firstOrNull { it.takes(places[r][end], Dir(way.x * sign, way.z * sign)) } ?: continue
                        deckAnchors.getOrPut(r) { mutableListOf() }.add(AnchorSpec(alongs[r][end], deck.level - UNDER_DECK - result.pieces[r].lift, 0.0))
                        result.deckEnds.add(places[r][end])
                    }
                }
                if (deckAnchors.isEmpty()) return
                val links = LinkedHashMap<Int, MutableList<RoadReach.Link>>()
                fun link(a: Int, atA: Double, b: Int, atB: Double) {
                    links.getOrPut(a) { mutableListOf() }.add(RoadReach.Link(atA, b, atB))
                    links.getOrPut(b) { mutableListOf() }.add(RoadReach.Link(atB, a, atA))
                }
                for (junction in junctions) {
                    val first = junction.members.firstOrNull() ?: continue
                    for (member in junction.members.drop(1)) link(first.piece, first.s, member.piece, member.s)
                }
                for (r in chainNext.indices) {
                    val next = chainNext[r] ?: continue
                    val end = alongs[r].lastOrNull() ?: continue
                    val there = alongs[next.piece].lastOrNull() ?: continue
                    link(r, end, next.piece, if (next.reverse) there else 0.0)
                }
                for (r in chainPrev.indices) {
                    val previous = chainPrev[r] ?: continue
                    val there = alongs[previous.piece].lastOrNull() ?: continue
                    link(r, 0.0, previous.piece, if (previous.reverse) 0.0 else there)
                }
                val starts = deckAnchors.flatMap { (r, anchors) -> anchors.map { r to it } }
                val reached = starts.map { (r, anchor) -> RoadReach(r, anchor.s, REACH, links) }
                // Two carriageways onto one deck bring each other along: a few rounds settle them.
                repeat(4) {
                    for ((start, reach) in starts.zip(reached)) {
                        val (from, anchor) = start
                        val delta = anchor.target - smoothed[from][nearestSampleIndex(from, anchor.s)]
                        if (!(abs(delta) > 0.01f)) continue
                        val grade = transitionGrade(result.pieces[from].kind, result.pieces[from].isRamp)
                        val length = SwiftMath.min(REACH, SwiftMath.max(JUNCTION_MIN_REACH, 1.5 * abs(delta.toDouble()) / grade))
                        for (r in reach.arrivals.keys.sorted()) {
                            if (result.pieces[r].kind == RoadKind.MOTORWAY) continue
                            for (i in alongs[r].indices) {
                                if (railPinned[r].contains(i)) continue
                                val travelled = reach.distance(r, alongs[r][i]) ?: continue
                                if (!(travelled < length)) continue
                                val u = travelled / length
                                smoothed[r][i] += delta * (1.0 - u * u * (3.0 - 2.0 * u)).toFloat()
                            }
                        }
                    }
                }
            }
            bringRoadsToDecks()

            // 4d. Resolve road junctions strictly from Tier 100 then highest road class down to lowest.
            fun railNear(r: Int, s: Double): Float? {
                if (railTargets[r].isEmpty()) return null
                var bestDist = 6.0
                var bestIdx = Int.MAX_VALUE
                var bestY: Float? = null
                for ((idx, y) in railTargets[r]) {
                    val d = abs(alongs[r][idx] - s)
                    if (d < bestDist || (d == bestDist && idx < bestIdx)) {
                        bestDist = d
                        bestIdx = idx
                        bestY = y
                    }
                }
                return bestY
            }

            fun effectivePriority(r: Int, s: Double): Int =
                if (railNear(r, s) != null) 100 else result.pieces[r].priority

            val pieceAnchors = Array(result.pieces.size) { deckAnchors[it].orEmpty().toMutableList() }
            val ranks = listOf(100) + (13 downTo 0).toList()
            for (rank in ranks) {
                // Parallel carriageways sync
                for (r in result.pieces.indices) {
                    if (result.pieces[r].onBridge || result.pieces[r].kind == RoadKind.MOTORWAY) continue
                    if (!(rank < 100 && result.pieces[r].priority == rank)) continue
                    val piece = result.pieces[r]
                    val parAnchors = mutableListOf<Pair<Double, Float>>()
                    for (i in places[r].indices) {
                        if (railPinned[r].contains(i)) continue
                        val p = places[r][i]
                        val myWay = ways[r][i]
                        var bestPrio = -1
                        var bestTarget = 0f
                        var hasBest = false
                        for ((other, seg) in segCells[segKey(p.x, p.z)].orEmpty()) {
                            if (other == r) continue
                            if (chainPrev[r]?.piece == other || chainNext[r]?.piece == other) continue
                            val op = result.pieces[other]
                            val opt = op.points
                            val a = opt[seg - 1]
                            val b = opt[seg]
                            val dx = b.x - a.x
                            val dz = b.z - a.z
                            val len = SwiftMath.hypot(dx, dz)
                            if (!(len > 0.01)) continue
                            val share = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (len * len)
                            if (share < 0.0 || share > 1.0) continue
                            val ow = Dir(dx / len, dz / len)
                            if (abs(ow.x * myWay.x + ow.z * myWay.z) < 0.85) continue
                            val near = SwiftMath.nearest(p, a, b)
                            val limit = piece.half + op.half + JOIN
                            if (!(near.distance <= limit)) continue
                            val oTravel = op.distances[seg - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / len
                            val oRank = effectivePriority(other, oTravel)
                            if (oRank < rank) continue
                            val oh = effectiveElevation(other, oTravel, near.point, ow)
                            val myH = smoothed[r][i]
                            if (oRank > rank) {
                                val targetH = if (oRank == 100) oh + op.lift - piece.lift else oh
                                if (!(abs(targetH - myH) <= PARALLEL_SYNC_LIMIT)) continue
                                if (!hasBest || oRank > bestPrio) {
                                    hasBest = true
                                    bestPrio = oRank
                                    bestTarget = targetH
                                }
                                continue
                            }
                            val gain = taper(oh - myH)
                            if (!(gain > 0f)) continue
                            val candidate = myH + gain
                            if (!hasBest || oRank > bestPrio || (oRank == bestPrio && candidate > bestTarget)) {
                                hasBest = true
                                bestPrio = oRank
                                bestTarget = candidate
                            }
                        }
                        if (hasBest) parAnchors.add(alongs[r][i] to bestTarget)
                    }
                    if (parAnchors.isNotEmpty()) {
                        for ((ancS, ancTarget) in parAnchors) {
                            val idx = nearestSampleIndex(r, ancS)
                            smoothed[r][idx] = ancTarget
                        }
                    }
                }

                // Junction clusters touched by tier `rank`
                for (jIdx in junctions.indices) {
                    val members = junctions[jIdx].members
                    val hasRank = members.any { effectivePriority(it.piece, it.s) == rank }
                    if (!hasRank) continue
                    var maxMemberRank = rank
                    var firstRank = true
                    for (m in members) {
                        val pr = effectivePriority(m.piece, m.s)
                        if (firstRank || pr > maxMemberRank) {
                            maxMemberRank = pr
                            firstRank = false
                        }
                    }
                    if (rank == 100 && maxMemberRank < 100) continue
                    fun junctionDrivers(): List<JuncMember> {
                        val topMembers = members.filter { effectivePriority(it.piece, it.s) == maxMemberRank }
                        val pool = if (maxMemberRank == 100) {
                            val pinned = topMembers.filter { railPinned[it.piece].contains(nearestSampleIndex(it.piece, it.s)) }
                            val base = pinned.ifEmpty { topMembers }
                            val maxPrio = base.maxOfOrNull { result.pieces[it.piece].priority } ?: 0
                            base.filter { result.pieces[it.piece].priority == maxPrio }
                        } else {
                            topMembers
                        }
                        val through = pool.filter { !it.isEndpoint }
                        return through.ifEmpty { pool }
                    }
                    val settled = junctions[jIdx].anchor
                    val h: Float = if (settled != null) {
                        settled
                    } else {
                        val drivers = junctionDrivers()
                        var sum = 0f
                        for (m in drivers) {
                            val p = result.pieces[m.piece].point(m.s)
                            val idx = nearestSampleIndex(m.piece, m.s)
                            sum += effectiveElevation(m.piece, m.s, p, ways[m.piece][idx])
                        }
                        val computed = sum / drivers.size.toFloat()
                        junctions[jIdx].anchor = computed
                        computed
                    }
                    if (rank >= 100) continue
                    var maxParentHalf = 0.0
                    var hasParentHalf = false
                    for (m in members) {
                        if (effectivePriority(m.piece, m.s) >= rank) {
                            val mh = result.pieces[m.piece].half
                            if (!hasParentHalf || mh > maxParentHalf) {
                                maxParentHalf = mh
                                hasParentHalf = true
                            }
                        }
                    }
                    val collinearOnly = members.size == 2 && members[0].isEndpoint && members[1].isEndpoint &&
                        (chainPrev[members[0].piece]?.piece == members[1].piece || chainNext[members[0].piece]?.piece == members[1].piece)
                    val isCrossroad = members.size == 2 && !members[0].isEndpoint && !members[1].isEndpoint
                    val railDriverLift = if (maxMemberRank == 100) {
                        val drivers = junctionDrivers()
                        var sumLift = 0f
                        for (d in drivers) sumLift += result.pieces[d.piece].lift
                        sumLift / maxOf(1, drivers.size).toFloat()
                    } else {
                        0f
                    }
                    for (m in members) {
                        if (effectivePriority(m.piece, m.s) != rank) continue
                        if (railNear(m.piece, m.s) != null) continue
                        var otherHalf = maxParentHalf
                        var hasOther = false
                        var parentHalf = maxParentHalf
                        var hasParent = false
                        for (o in members) {
                            if (o.piece == m.piece) continue
                            val oh = result.pieces[o.piece].half
                            if (!hasOther || oh > otherHalf) {
                                otherHalf = oh
                                hasOther = true
                            }
                            if (effectivePriority(o.piece, o.s) >= rank) {
                                if (!hasParent || oh > parentHalf) {
                                    parentHalf = oh
                                    hasParent = true
                                }
                            }
                        }
                        val plateau = if (isCrossroad) {
                            SwiftMath.min(4.0, otherHalf)
                        } else if (m.isEndpoint && !collinearOnly) {
                            parentHalf
                        } else {
                            0.0
                        }
                        val targetBed = if (maxMemberRank == 100 && !m.isEndpoint) {
                            h + railDriverLift - result.pieces[m.piece].lift
                        } else {
                            h
                        }
                        pieceAnchors[m.piece].add(AnchorSpec(m.s, targetBed, plateau))
                    }
                }

                for (r in result.pieces.indices) {
                    if (result.pieces[r].onBridge || result.pieces[r].priority != rank) continue
                    if (pieceAnchors[r].isNotEmpty()) {
                        val combined = mutableListOf<AnchorSpec>()
                        for ((k, v) in railTargets[r]) {
                            combined.add(AnchorSpec(alongs[r][k], v, 0.0))
                        }
                        combined.addAll(pieceAnchors[r])
                        applyAnchors(r, combined)
                    }
                }
            }

            // 4e. Decision 2255: hold each road to its class's grade, the higher classes first.
            // Beside each sample, the road running along with it (as in 4d).
            fun beside(r: Int, i: Int): List<Pair<Int, Double>> {
                val p = places[r][i]
                val way = ways[r][i]
                val found = mutableListOf<Pair<Int, Double>>()
                for ((other, seg) in segCells[segKey(p.x, p.z)].orEmpty()) {
                    if (other == r || chainPrev[r]?.piece == other || chainNext[r]?.piece == other) continue
                    val op = result.pieces[other]
                    val a = op.points[seg - 1]
                    val b = op.points[seg]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val len = SwiftMath.hypot(dx, dz)
                    if (!(len > 0.01)) continue
                    val share = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (len * len)
                    if (!(share >= 0.0 && share <= 1.0) || !(abs(dx * way.x + dz * way.z) >= 0.85 * len)) continue
                    if (!(SwiftMath.hypot(a.x + dx * share - p.x, a.z + dz * share - p.z) <= result.pieces[r].half + op.half + JOIN)) continue
                    found.add(other to (op.distances[seg - 1] + len * share))
                }
                return found
            }
            class RoadMeeting(val own: Double, val other: Int, val there: Double)
            val roadMeetings = Array(result.pieces.size) { mutableListOf<RoadMeeting>() }
            for (junction in junctions) {
                for (m in junction.members) {
                    for (o in junction.members) if (o.piece != m.piece) roadMeetings[m.piece].add(RoadMeeting(m.s, o.piece, o.s))
                }
            }
            for ((chained, atStart) in listOf(chainPrev to true, chainNext to false)) {
                for ((r, link) in chained.withIndex()) {
                    if (link == null || alongs[r].isEmpty() || alongs[link.piece].isEmpty()) continue
                    val end = alongs[r][alongs[r].size - 1]
                    val there = alongs[link.piece][alongs[link.piece].size - 1]
                    roadMeetings[r].add(RoadMeeting(if (atStart) 0.0 else end, link.piece, if (link.reverse == atStart) 0.0 else there))
                }
            }
            val levelPieces = result.pieces.indices.filter { !result.pieces[it].onBridge && places[it].size >= 2 }
            val firstNode = IntArray(result.pieces.size) { -1 }
            var nodeCount = 0
            for (r in levelPieces) {
                firstNode[r] = nodeCount
                nodeCount += places[r].size
            }
            val slope = Map3DRoadSlopeEngine.Slope()
            // The two samples of piece `r` either side of `s`, and how far between them it is.
            fun between(r: Int, s: Double): Triple<Int, Int, Float> {
                val along = alongs[r]
                val near = nearestSampleIndex(r, s)
                val low = minOf(maxOf(if (along[near] > s) near - 1 else near, 0), along.size - 2)
                val share = (s - along[low]) / SwiftMath.max(along[low + 1] - along[low], 1e-6)
                return Triple(firstNode[r] + low, firstNode[r] + low + 1, SwiftMath.min(SwiftMath.max(share, 0.0), 1.0).toFloat())
            }
            // A road keeps its height where a bridge begins: the bridge's own slope hangs on it.
            val abutments = Array(result.pieces.size) { LinkedHashSet<Int>() }
            for (bridge in result.pieces) {
                if (!bridge.onBridge) continue
                for (p in listOf(bridge.points[0], bridge.points[bridge.points.size - 1])) {
                    for ((r, seg) in segCells[segKey(p.x, p.z)].orEmpty()) {
                        if (firstNode[r] < 0) continue
                        val a = result.pieces[r].points[seg - 1]
                        val near = SwiftMath.nearest(p, a, result.pieces[r].points[seg])
                        if (!(near.distance <= 0.8)) continue
                        val i = between(r, result.pieces[r].distances[seg - 1] + SwiftMath.hypot(near.point.x - a.x, near.point.z - a.z))
                        if (i.third < 1f) abutments[r].add(i.first - firstNode[r])
                        if (i.third > 0f) abutments[r].add(i.second - firstNode[r])
                    }
                }
            }
            for (r in levelPieces) {
                val piece = result.pieces[r]
                val own = firstNode[r]
                val along = alongs[r]
                val stays = piece.kind == RoadKind.MOTORWAY
                val grade = steepest(piece.kind)
                val plateaus = pieceAnchors[r].filter { it.plateau > 0.0 }
                val hasPavement = piece.kind.sidewalk() > 0f && !piece.isRamp
                val mouths = listOf(0, along.size - 1).filter { i ->
                    map.tunnelEnds.any { SwiftMath.hypot(it.x - places[r][i].x, it.z - places[r][i].z) <= 0.8 }
                }.map { along[it] }
                for (i in along.indices) {
                    val p = places[r][i]
                    val h = smoothed[r][i]
                    var lowest = h
                    var highest = h
                    val held = stays || railPinned[r].contains(i) || abutments[r].contains(i) ||
                        (hasFixedLevels && fixedLevel(p)?.isGround == true) ||
                        deckAnchors[r].orEmpty().any { abs(it.s - along[i]) < 0.01 }
                    if (!held) {
                        val ground = drawnGround(p.x.toFloat(), p.z.toFloat())
                        val base = if (surveyHits[r][i]) SwiftMath.min(ground, h) else ground
                        highest = SwiftMath.max(h, base + Map3DRoadSlopeEngine.TALLEST_FILL)
                        // Neither under the water's edge nor through a building.
                        val bank = bankGround(p.x.toFloat(), p.z.toFloat()) - ground > 0.3f
                        val beside = result.buildingGuard.clampReaches(p, ways[r][i], piece.half, piece.half, piece.half)
                        if (!bank && !beside.blocked && !beside.tight) {
                            lowest = SwiftMath.min(ground - Map3DRoadSlopeEngine.DEEPEST_CUT, h - Map3DRoadSlopeEngine.SURVEYED_CUT)
                        }
                    }
                    slope.nodes.add(Map3DRoadSlopeEngine.Node(originX / METRE + p.x, originY / METRE + p.z, h, lowest, highest, piece.priority))
                    if (i == 0 || stays) continue
                    val length = along[i] - along[i - 1]
                    val middle = (along[i] + along[i - 1]) / 2.0
                    var climb = grade * length
                    if (plateaus.any { abs(it.s - middle) <= it.plateau }) {
                        climb = 0.0
                    } else if (hasPavement && plateaus.any { abs(it.s - middle) <= it.plateau + Map3DRoadSlopeEngine.CORNER_REACH }) {
                        climb *= Map3DRoadSlopeEngine.CORNER_SHARE
                    }
                    for (mouth in mouths) {
                        val out = (abs(middle - mouth) - Map3DRoadSlopeEngine.TUNNEL_LEVEL) / Map3DRoadSlopeEngine.TUNNEL_EASE
                        climb *= SwiftMath.min(SwiftMath.max(out, 0.0), 1.0)
                    }
                    slope.links.add(Map3DRoadSlopeEngine.Link(own + i - 1, own + i, climb.toFloat(), length.toFloat()))
                }
                if (stays) continue
                for (meeting in roadMeetings[r]) {
                    val other = meeting.other
                    if (firstNode[other] < 0) continue
                    val i = nearestSampleIndex(r, meeting.own)
                    if (result.pieces[other].priority == piece.priority) {
                        if (other <= r) continue
                        val j = nearestSampleIndex(other, meeting.there)
                        slope.links.add(Map3DRoadSlopeEngine.Link(own + i, firstNode[other] + j, 0f, 0f))
                    } else if (result.pieces[other].priority > piece.priority) {
                        val there = between(other, meeting.there)
                        slope.meetings.add(Map3DRoadSlopeEngine.Meeting(own + i, there.first, there.second, there.third))
                    }
                }
                for (i in along.indices) {
                    for ((other, s) in beside(r, i)) {
                        if (firstNode[other] < 0) continue
                        if (!(abs(level(alongs[other], smoothed[other], s) - smoothed[r][i]) <= MERGED)) continue
                        if (result.pieces[other].priority == piece.priority) {
                            val j = nearestSampleIndex(other, s)
                            slope.links.add(Map3DRoadSlopeEngine.Link(own + i, firstNode[other] + j, abs(smoothed[other][j] - smoothed[r][i]), 0f))
                        } else if (result.pieces[other].priority > piece.priority) {
                            val there = between(other, s)
                            slope.meetings.add(Map3DRoadSlopeEngine.Meeting(own + i, there.first, there.second, there.third))
                        }
                    }
                }
            }
            val levelledRoads = slope.levelled()
            for (r in levelPieces) {
                if (result.pieces[r].kind == RoadKind.MOTORWAY) continue
                for (i in smoothed[r].indices) smoothed[r][i] = levelledRoads[firstNode[r] + i]
            }

            // 5. Align bridge ends cleanly with adjoining ground road elevations
            for (r in result.pieces.indices) {
                if (!result.pieces[r].onBridge || places[r].isEmpty()) continue
                for (isStart in listOf(true, false)) {
                    val pt = if (isStart) places[r][0] else places[r][places[r].size - 1]
                    val dg = drawnGround(pt.x.toFloat(), pt.z.toFloat())
                    val bg = bankGround(pt.x.toFloat(), pt.z.toFloat())
                    val matches = mutableListOf<Float>()
                    for ((other, seg) in segCells[segKey(pt.x, pt.z)].orEmpty()) {
                        if (result.pieces[other].onBridge) continue
                        val pts = result.pieces[other].points
                        val a = pts[seg - 1]
                        val b = pts[seg]
                        val near = SwiftMath.nearest(pt, a, b)
                        if (!(near.distance <= 0.8)) continue
                        val dx = b.x - a.x
                        val dz = b.z - a.z
                        val len = SwiftMath.hypot(dx, dz)
                        if (!(len > 0.01)) continue
                        val travel = result.pieces[other].distances[seg - 1] +
                            ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / len
                        matches.add(effectiveElevation(other, travel, near.point, Dir(dx / len, dz / len)))
                    }
                    if (matches.isEmpty()) continue
                    var sumMatch = 0f
                    for (m in matches) sumMatch += m
                    val target = sumMatch / matches.size.toFloat()
                    if (bg - dg > 0.3f && abs(target - bg) <= 0.35f) continue
                    val endIdx = if (isStart) 0 else smoothed[r].size - 1
                    val delta = target - smoothed[r][endIdx]
                    if (abs(delta) > 0.02f) {
                        val sEnd = alongs[r][endIdx]
                        val reach = SwiftMath.min(32.0, SwiftMath.max(24.0, abs(delta.toDouble()) / 0.05))
                        for (i in alongs[r].indices) {
                            val dist = abs(alongs[r][i] - sEnd)
                            if (dist < reach) {
                                val u = dist / reach
                                val w = (1.0 - u * u * (3.0 - 2.0 * u)).toFloat()
                                smoothed[r][i] += delta * w
                            }
                        }
                        fixes[r][endIdx] = true
                    }
                }
            }

            // 6. Simplify with Douglas-Peucker bends & build road cut trenches.
            val cutRuns = mutableListOf<List<Trenches.Section>>()
            val floorOffset = BED_DROP + Trenches.FLOOR_DROP
            for (r in result.pieces.indices) {
                val levelArr = smoothed[r]
                val alongArr = alongs[r]
                val kept = bends(alongArr, levelArr, fixes[r])
                val keptSet = LinkedHashSet(kept)
                result.pieces[r].along = kept.map { alongArr[it] }
                result.pieces[r].levels = kept.map { levelArr[it] }
                result.pieces[r].bent = kept.indices.map { i ->
                    if (i == 0 || i + 1 >= kept.size) {
                        true
                    } else {
                        val a = alongArr[kept[i - 1]]
                        val b = alongArr[kept[i]]
                        val c = alongArr[kept[i + 1]]
                        val share = if (c > a) ((b - a) / (c - a)).toFloat() else 0f
                        val bend = levelArr[kept[i - 1]] + (levelArr[kept[i + 1]] - levelArr[kept[i - 1]]) * share
                        abs(levelArr[kept[i]] - bend) > 0.01f
                    }
                }

                val piece = result.pieces[r]
                if (!piece.onBridge && piece.kind != RoadKind.MOTORWAY && kept.size >= 2) {
                    val hasSidewalk = piece.kind.sidewalk() > 0f && !piece.isRamp
                    val edgeLift = if (hasSidewalk) SIDEWALK_LIFT else piece.lift
                    val widthF = piece.half.toFloat()
                    val cutOffsets = doubleArrayOf(-piece.half, -piece.lanes, 0.0, piece.lanes, piece.half)
                    val cutLimits = floatArrayOf(edgeLift + 0.05f, piece.lift + 0.02f, piece.lift + 0.02f, piece.lift + 0.02f, edgeLift + 0.05f)

                    // Whether the road is cut there; how far to each side beside its buildings, and
                    // how far the ground asks for.
                    data class CutSpan(
                        val cut: Boolean,
                        val minus: Float,
                        val plus: Float,
                        val wantedMinus: Float = minus,
                        val wantedPlus: Float = plus,
                    )
                    fun cutSpan(idx: Int): CutSpan {
                        val p = places[r][idx]
                        val w = ways[r][idx]
                        val h = levelArr[idx]
                        val acrossX = -w.z
                        val acrossZ = w.x
                        val gaps = FloatArray(5)
                        var anyCut = false
                        for (k in 0 until 5) {
                            val u = cutOffsets[k]
                            val qx = p.x + acrossX * u
                            val qz = p.z + acrossZ * u
                            val gap = drawnGround(qx.toFloat(), qz.toFloat()) - (h + cutLimits[k])
                            if (gap > 0f) anyCut = true
                            gaps[k] = gap
                        }
                        if (!anyCut) return CutSpan(false, -widthF, -widthF)
                        var minU = Double.POSITIVE_INFINITY
                        var maxU = Double.NEGATIVE_INFINITY
                        var firstCut = -1
                        var lastCut = -1
                        for (k in 0 until 5) {
                            if (gaps[k] > 0f) {
                                minU = SwiftMath.min(minU, cutOffsets[k])
                                maxU = SwiftMath.max(maxU, cutOffsets[k])
                                if (firstCut == -1) firstCut = k
                                lastCut = k
                            }
                        }
                        if (firstCut > 0) {
                            val g0 = gaps[firstCut - 1]
                            val g1 = gaps[firstCut]
                            val u0 = cutOffsets[firstCut - 1]
                            val u1 = cutOffsets[firstCut]
                            val t = if (g1 > g0) (g1 / (g1 - g0)).toDouble() else 1.0
                            minU = SwiftMath.max(-piece.half, u1 - SwiftMath.min(SwiftMath.max(t, 0.0), 1.0) * (u1 - u0) - 0.25)
                        }
                        if (lastCut in 0..3) {
                            val g0 = gaps[lastCut]
                            val g1 = gaps[lastCut + 1]
                            val u0 = cutOffsets[lastCut]
                            val u1 = cutOffsets[lastCut + 1]
                            val t = if (g0 > g1) (g0 / (g0 - g1)).toDouble() else 1.0
                            maxU = SwiftMath.min(piece.half, u0 + SwiftMath.min(SwiftMath.max(t, 0.0), 1.0) * (u1 - u0) + 0.25)
                        }
                        if (maxU - minU < 0.4) {
                            val mid = SwiftMath.min(SwiftMath.max((minU + maxU) * 0.5, -piece.half + 0.2), piece.half - 0.2)
                            minU = SwiftMath.max(-piece.half, mid - 0.2)
                            maxU = SwiftMath.min(piece.half, mid + 0.2)
                        }
                        val guarded = result.buildingGuard.clampReaches(p, w, piece.half, -minU, maxU)
                        if (guarded.blocked) return CutSpan(false, -widthF, -widthF)
                        return CutSpan(true, guarded.minus.toFloat(), guarded.plus.toFloat(), (-minU).toFloat(), maxU.toFloat())
                    }

                    val cutInfo = places[r].indices.map(::cutSpan)
                    var runStart = 0
                    while (runStart < places[r].size - 1) {
                        if (!(cutInfo[runStart].cut || cutInfo[runStart + 1].cut)) {
                            runStart += 1
                            continue
                        }
                        var runEnd = runStart + 1
                        while (runEnd + 1 < places[r].size && (cutInfo[runEnd].cut || cutInfo[runEnd + 1].cut)) {
                            runEnd += 1
                        }
                        val useDense = !result.buildingGuard.isEmpty
                        val indices = mutableListOf<Int>()
                        if (useDense) {
                            var cur = runStart
                            while (cur <= runEnd) {
                                if (keptSet.contains(cur) || cur == runStart || cur == runEnd ||
                                    (cutInfo[cur].cut && cur > runStart &&
                                        (cutInfo[cur].minus != cutInfo[cur - 1].minus || cutInfo[cur].plus != cutInfo[cur - 1].plus))
                                ) {
                                    indices.add(cur)
                                } else if (indices.isNotEmpty() && cur - indices[indices.size - 1] >= 4) {
                                    indices.add(cur)
                                }
                                cur += 1
                            }
                        } else {
                            for (k in kept) if (k in runStart..runEnd) indices.add(k)
                            if (indices.isEmpty() || indices[0] != runStart) indices.add(0, runStart)
                            if (indices[indices.size - 1] != runEnd) indices.add(runEnd)
                        }
                        // Decision 2378: the room its buildings leave at each sample, blocked inside one.
                        val room = if (!useDense) {
                            emptyList()
                        } else {
                            (runStart..runEnd).map { k ->
                                result.buildingGuard.clampReaches(places[r][k], ways[r][k], piece.half, piece.half, piece.half)
                            }
                        }
                        var currentRun = mutableListOf<Trenches.Section>()
                        for (pos in indices.indices) {
                            val idx = indices[pos]
                            val p = places[r][idx]
                            val w = ways[r][idx]
                            val h = levelArr[idx]
                            val across = Vec3((-w.z).toFloat(), 0f, w.x.toFloat())
                            val winLo = if (pos > 0) indices[pos - 1] else idx
                            val winHi = if (pos + 1 < indices.size) indices[pos + 1] else idx
                            // As wide as the ground asks for anywhere up to the sections beside, and no
                            // wider than the buildings there leave.
                            var bestMinus = -widthF
                            var bestPlus = -widthF
                            for (k in winLo..winHi) {
                                if (cutInfo[k].cut) {
                                    bestMinus = SwiftMath.max(bestMinus, cutInfo[k].wantedMinus)
                                    bestPlus = SwiftMath.max(bestPlus, cutInfo[k].wantedPlus)
                                }
                            }
                            if (useDense) {
                                for (k in winLo..winHi) {
                                    val left = room[k - runStart]
                                    if (left.blocked) continue
                                    bestMinus = SwiftMath.min(bestMinus, left.minus.toFloat())
                                    bestPlus = SwiftMath.min(bestPlus, left.plus.toFloat())
                                }
                            }
                            if (bestMinus + bestPlus <= 0.2f) {
                                if (useDense) {
                                    if (currentRun.size >= 2) cutRuns.add(currentRun)
                                    currentRun = mutableListOf()
                                    continue
                                }
                                bestMinus = widthF
                                bestPlus = widthF
                            }
                            currentRun.add(
                                Trenches.Section(
                                    rail = Vec3(p.x.toFloat(), h + floorOffset, p.z.toFloat()),
                                    across = across,
                                    floorMinus = bestMinus,
                                    floorPlus = bestPlus,
                                    rimMinus = bestMinus,
                                    rimPlus = bestPlus,
                                ),
                            )
                        }
                        if (currentRun.size >= 2) cutRuns.add(currentRun)
                        runStart = runEnd + 1
                    }
                }

                // Register spatial hash
                for (index in 1 until piece.points.size) {
                    val a = piece.points[index - 1]
                    val b = piece.points[index]
                    val pad = piece.half + 4.0
                    val lo = key(SwiftMath.min(a.x, b.x) - pad, SwiftMath.min(a.z, b.z) - pad)
                    val hi = key(SwiftMath.max(a.x, b.x) + pad, SwiftMath.max(a.z, b.z) + pad)
                    if (hi.column - lo.column >= 100 || hi.row - lo.row >= 100) continue
                    for (row in lo.row..hi.row) {
                        for (column in lo.column..hi.column) {
                            result.cells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(CellRef(r, index))
                        }
                    }
                }
            }
            if (cutRuns.isNotEmpty()) {
                result.cuts = Trenches.fromRuns(emptyList(), emptyList(), cutRuns)
            }
            return result
        }

        /**
         * Exact 1:1 port of `Map3DScene.Builder.appendOwnRoadBeds(_:)`.
         * Preserves Swift's `pieceIdx = startIndex + offset; if pieceIdx == roadBed.pieces.count`
         * check even when an earlier road in `roads` is skipped.
         */
        fun appendOwnRoadBeds(roads: List<Road>) {
            val startIndex = roadBed.pieces.size
            for ((offset, road) in roads.withIndex()) {
                if (road.points.size < 2 || road.bridgeLevel != 0) continue
                val h = half(road.kind, road.isRamp)
                val lanes = (road.kind.width(road.isRamp) / 2f).toDouble()
                val lift = road.kind.lift()
                val distances = ArrayList<Double>(road.points.size)
                distances.add(0.0)
                for (i in 0 until road.points.size - 1) {
                    val a = road.points[i]
                    val b = road.points[i + 1]
                    distances.add(distances[distances.size - 1] + SwiftMath.hypot(b.x - a.x, b.z - a.z))
                }
                val total = distances[distances.size - 1]
                if (!(total > 0.01)) continue
                val along = mutableListOf<Double>()
                val levels = mutableListOf<Float>()
                val fixed = mutableListOf<Boolean>()
                for (idx in 1 until road.points.size) {
                    val a = road.points[idx - 1]
                    val b = road.points[idx]
                    val len = SwiftMath.hypot(b.x - a.x, b.z - a.z)
                    if (!(len > 0.01)) continue
                    val dir = Dir((b.x - a.x) / len, (b.z - a.z) / len)
                    if (along.isEmpty()) {
                        along.add(distances[idx - 1])
                        val bed = roadBed.level(a, null, onDeck = false, beyond = 2.0)
                            ?: bedLevelNoLevels(a, dir, h, onBridge = false)
                        levels.add(bed)
                        fixed.add(true)
                    }
                    var s = STEP
                    while (s < len - 0.1) {
                        val p = Point(a.x + dir.x * s, a.z + dir.z * s)
                        along.add(distances[idx - 1] + s)
                        levels.add(bedLevelNoLevels(p, dir, h, onBridge = false))
                        fixed.add(false)
                        s += STEP
                    }
                    along.add(distances[idx])
                    val endBed = if (idx == road.points.size - 1) {
                        roadBed.level(b, null, onDeck = false, beyond = 2.0)
                            ?: bedLevelNoLevels(b, dir, h, onBridge = false)
                    } else {
                        bedLevelNoLevels(b, dir, h, onBridge = false)
                    }
                    levels.add(endBed)
                    fixed.add(true)
                }
                val kept = bends(along, levels, fixed)
                val pieceIdx = startIndex + offset
                val piece = Piece(
                    onBridge = false,
                    half = h,
                    lanes = lanes,
                    lift = lift,
                    points = road.points,
                    distances = distances,
                    along = kept.map { along[it] },
                    levels = kept.map { levels[it] },
                    bent = List(kept.size) { true },
                    kind = road.kind,
                    isRamp = road.isRamp,
                )
                if (pieceIdx == roadBed.pieces.size) {
                    roadBed.pieces.add(piece)
                    val realIdx = roadBed.pieces.size - 1
                    for (index in 1 until piece.points.size) {
                        val a = piece.points[index - 1]
                        val b = piece.points[index]
                        val lo = key(SwiftMath.min(a.x, b.x) - h - 4.0, SwiftMath.min(a.z, b.z) - h - 4.0)
                        val hi = key(SwiftMath.max(a.x, b.x) + h + 4.0, SwiftMath.max(a.z, b.z) + h + 4.0)
                        if (hi.column - lo.column >= 100 || hi.row - lo.row >= 100) continue
                        for (row in lo.row..hi.row) {
                            for (col in lo.column..hi.column) {
                                roadBed.cells.getOrPut(ChunkKey(col, row)) { mutableListOf() }.add(CellRef(realIdx, index))
                            }
                        }
                    }
                }
            }
        }

        fun bedCuts(first: Point, last: Point, along: Dir, onDeck: Boolean, turning: Boolean = false): List<Double> {
            if (roadBed.isEmpty) return emptyList()
            val start = (originX / METRE + first.x) * along.x + (originY / METRE + first.z) * along.z
            val end = start + (last.x - first.x) * along.x + (last.z - first.z) * along.z
            if (!(end - start > 1e-9)) return emptyList()
            val found = mutableListOf<Double>()
            var number = SwiftMath.floorInt(start / STEP)
            while (number.toDouble() * STEP < end + STEP) {
                val travelled = number.toDouble() * STEP - start
                for (bend in roadBed.bends(
                    Point(first.x + along.x * travelled, first.z + along.z * travelled),
                    along, onDeck, turning,
                )) {
                    val at = ((bend.x - first.x) * along.x + (bend.z - first.z) * along.z) / (end - start)
                    if (at > 1e-6 && at < 1.0 - 1e-6) found.add(at)
                }
                number += 1
            }
            found.sort()
            val cuts = mutableListOf<Double>()
            for (cut in found) {
                if (cuts.isEmpty() || cut - cuts[cuts.size - 1] > 1e-9) cuts.add(cut)
            }
            return cuts
        }

        private fun meshAt(scene: Vec3, build: (Mesh) -> Unit) {
            val k = ChunkKey(
                SwiftMath.floorFloatToInt(scene.x / CHUNK_SIZE),
                SwiftMath.floorFloatToInt(scene.z / CHUNK_SIZE),
            )
            build(meshes.getOrPut(k) { Mesh() })
        }

        fun addRoadBedWalls(roads: List<Road>, look: ElevatedLook = ElevatedLook.ROAD_BRIDGE) {
            if (roadBed.isEmpty) return
            val east = originX / METRE
            val south = originY / METRE
            val cutColour = if (streetsRegion == StreetRegion.HONG_KONG) Color.PAVED else look.colour
            val buildings = roadBed.buildingGuard

            data class Edge(
                val top: Vec3,
                val outward: Vec3,
                val ground: Float,
                val over: Float,
                val under: Float,
                val low: Boolean,
                val rise: Float,
                /** How far down its fill wall goes, and that wall's coping. */
                val foot: Float,
                val coping: Float,
            ) {
                val drop: Float get() = if (low) over + rise else 0f
            }

            fun needsFill(edge: Edge?): Boolean = edge != null && edge.low && edge.over >= WALL
            fun needsCut(edge: Edge?): Boolean = edge != null && edge.low && edge.under > CUT_WALL
            fun needsRail(edge: Edge?): Boolean = (edge?.drop ?: 0f) >= RAIL_DROP

            fun layWall(first: RoadWallSection, last: RoadWallSection, reversed: Boolean, colour: UInt) {
                val middle = (first.top + last.top) * 0.5f
                meshAt(middle) { mesh ->
                    addRoadWall(
                        mesh,
                        if (reversed) last else first,
                        if (reversed) first else last,
                        colour,
                        look.paint,
                        buildings,
                    )
                }
            }

            fun layFill(first: Edge, firstFoot: Float, last: Edge, lastFoot: Float, side: Int) {
                fun section(edge: Edge, foot: Float): RoadWallSection = RoadWallSection(
                    top = edge.top,
                    foot = SwiftMath.min(foot, edge.top.y - 0.01f),
                    back = -edge.outward * WALL_THICKNESS,
                    drop = edge.drop,
                    coping = edge.coping,
                )
                layWall(section(first, firstFoot), section(last, lastFoot), reversed = side == 0, colour = look.colour)
            }

            fun layCut(first: Edge, firstTop: Float, last: Edge, lastTop: Float, side: Int) {
                fun section(edge: Edge, crest: Float): RoadWallSection {
                    val foot = edge.top.y - 0.15f
                    return RoadWallSection(
                        top = Vec3(edge.top.x, SwiftMath.max(crest, foot + 0.01f), edge.top.z),
                        foot = foot,
                        back = edge.outward * WALL_THICKNESS,
                        drop = 0f,
                    )
                }
                layWall(section(first, firstTop), section(last, lastTop), reversed = side == 1, colour = cutColour)
            }

            for (road in roads) {
                if (road.points.size < 2 || road.bridgeLevel != 0) continue
                if (road.kind == RoadKind.MOTORWAY && streetsRegion == StreetRegion.TAIWAN) continue
                val h = half(road.kind, road.isRamp)
                val lift = (if (road.kind.sidewalk() > 0f && !road.isRamp) SIDEWALK_LIFT else road.kind.lift()) - 0.02f
                val allowsCutWall = road.kind != RoadKind.MOTORWAY
                val roadWays = ArrayList<Dir?>(road.points.size - 1)
                for (i in 0 until road.points.size - 1) {
                    val a = road.points[i]
                    val b = road.points[i + 1]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val len = sqrt(dx * dx + dz * dz)
                    roadWays.add(if (len > 0.01) Dir(dx / len, dz / len) else null)
                }
                fun corner(before: Dir, after: Dir, side: Double): Dir? {
                    val fX = before.z * side
                    val fZ = -before.x * side
                    val sX = after.z * side
                    val sZ = -after.x * side
                    if (!(fX * after.x + fZ * after.z < -1e-9)) return null
                    val cosHalf = sqrt((1.0 + before.x * after.x + before.z * after.z) / 2.0)
                    if (!(cosHalf >= 0.866)) return null
                    val x = fX + sX
                    val z = fZ + sZ
                    val len = sqrt(x * x + z * z)
                    return Dir(x / len / cosHalf, z / len / cosHalf)
                }
                fun outside(before: Dir, after: Dir, side: Double): Boolean =
                    before.z * side * after.x - before.x * side * after.z < -1e-9

                data class Station(val number: Int?, val travelled: Double, var bend: Boolean)
                var ended: Array<Edge?>? = null
                for (index in 1 until road.points.size) {
                    val a = road.points[index - 1]
                    val b = road.points[index]
                    val along = roadWays[index - 1]
                    if (along == null) {
                        ended = null
                        continue
                    }
                    val length = sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z))
                    val stations = mutableListOf<Station>()
                    val start = (east + a.x) * along.x + (south + a.z) * along.z
                    var number = SwiftMath.floorInt(start / STEP) + 1
                    while (number.toDouble() * STEP < start + length - 0.01) {
                        val travelled = number.toDouble() * STEP - start
                        if (travelled > 0.01) stations.add(Station(number, travelled, false))
                        number += 1
                    }
                    for (cut in bedCuts(a, b, along, onDeck = false, turning = true)) {
                        val travelled = cut * length
                        if (!(travelled > 0.01 && travelled < length - 0.01)) continue
                        val same = stations.indexOfFirst { abs(it.travelled - travelled) < 0.01 }
                        if (same >= 0) {
                            stations[same].bend = true
                        } else {
                            stations.add(Station(null, travelled, true))
                        }
                    }
                    stations.sortWith { u, v -> if (u.travelled < v.travelled) -1 else if (u.travelled > v.travelled) 1 else 0 }
                    stations.add(0, Station(null, 0.0, true))
                    stations.add(Station(null, length, true))
                    val before = if (index >= 2) roadWays[index - 2] else null
                    val after = if (index < roadWays.size) roadWays[index] else null
                    val edges = ArrayList<Array<Edge?>>(stations.size)
                    for (station in stations) {
                        val p = Point(a.x + along.x * station.travelled, a.z + along.z * station.travelled)
                        val bed = roadBed.level(p, along, onDeck = false)
                        if (bed == null) {
                            edges.add(arrayOf(null, null))
                            continue
                        }
                        val raised = roadRise(p, along, false)
                        val top = bed + lift + raised.rise
                        val pair = arrayOfNulls<Edge>(2)
                        for ((sideIdx, sign) in listOf(1.0, -1.0).withIndex()) {
                            var out = Dir(along.z * sign, -along.x * sign)
                            if (station.travelled == 0.0 && before != null) {
                                corner(before, along, sign)?.let { out = it }
                            }
                            if (station.travelled == length && after != null) {
                                corner(along, after, sign)?.let { out = it }
                            }
                            val edgePt = Point(p.x + out.x * h, p.z + out.z * h)
                            val probe = Point(p.x + out.x * (h + 0.6), p.z + out.z * (h + 0.6))
                            val ground = drawnGround(edgePt.x.toFloat(), edgePt.z.toFloat())
                            val otherBed = roadBed.level(probe, null, onDeck = false, beyond = 0.0)
                            val beside = SwiftMath.max(ground, otherBed ?: ground)
                            val inBldg = buildings.contains(edgePt, margin = 0.25) || buildings.contains(probe, margin = 0.25)
                            val cutDepth = if (allowsCutWall && otherBed == null && !inBldg) ground - (top + 0.02f) else 0f
                            // Decision 2378: over a lower road, whose cutting took the ground away down to
                            // its bed (ground still standing over this road is its own cut's).
                            var lower = roadBed.lowerBed(edgePt, bed)
                            if (lower != null && ground > top && roadBed.cuts.piece(edgePt) == null && roadBed.cuts.piece(probe) == null) {
                                lower = null
                            }
                            pair[sideIdx] = Edge(
                                top = Vec3(edgePt.x.toFloat(), top, edgePt.z.toFloat()),
                                outward = Vec3(out.x.toFloat(), 0f, out.z.toFloat()),
                                ground = ground,
                                over = if (lower != null) bed - lower else bed + lift - beside,
                                under = if (lower == null) cutDepth else 0f,
                                low = raised.rise < look.parapet && !raised.onBridge,
                                rise = raised.rise,
                                foot = SwiftMath.min(ground - WALL_FOOT, if (lower != null) lower - DROP_FOOT else Float.POSITIVE_INFINITY),
                                coping = if (lower == null) COPING else DROP_COPING,
                            )
                        }
                        edges.add(pair)
                    }
                    if (ended != null && before != null && SwiftMath.inside(a, road.bounds)) {
                        for ((side, sign) in listOf(1.0, -1.0).withIndex()) {
                            if (!outside(before, along, sign) || corner(before, along, sign) != null) continue
                            val first = ended[side] ?: continue
                            val last = edges[0][side] ?: continue
                            if (needsFill(first) || needsFill(last)) {
                                layFill(first, first.foot, last, last.foot, side)
                            } else if (needsCut(first) || needsCut(last)) {
                                layCut(first, first.ground + 0.08f, last, last.ground + 0.08f, side)
                            }
                        }
                    }
                    ended = edges[edges.size - 1]
                    // Decision 2237: the end of a filled road under a landmark bridge's deck closed too:
                    // the bridge's abutment is narrower than the road and its pavements.
                    for ((place, sign) in listOf(0 to -1f, stations.size - 1 to 1f)) {
                        val end = if (place == 0) a else b
                        if (!(if (place == 0) index == 1 else index == road.points.size - 1) || !SwiftMath.inside(end, road.bounds)) continue
                        if (roadBed.deckEnds.none { abs(it.x - end.x) < 0.01 && abs(it.z - end.z) < 0.01 }) continue
                        val one = edges[place][0] ?: continue
                        val other = edges[place][1] ?: continue
                        if (!needsFill(one) && !needsFill(other)) continue
                        val back = Vec3(along.x.toFloat(), 0f, along.z.toFloat()) * (-sign * WALL_THICKNESS)
                        fun section(edge: Edge): RoadWallSection {
                            val top = edge.top - Vec3.UP * WALL_FOOT
                            return RoadWallSection(top = top, foot = SwiftMath.min(edge.foot, top.y - 0.01f), back = back, drop = 0f)
                        }
                        layWall(section(other), section(one), reversed = sign < 0f, colour = look.colour)
                    }
                    for (side in 0 until 2) {
                        fun kept(place: Int): Boolean {
                            val station = stations[place]
                            val here = edges[place][side]
                            if (station.bend || here == null) return true
                            if (station.number != null && station.number % 32 == 0) return true
                            val prev = edges[place - 1][side]
                            val next = edges[place + 1][side]
                            if (needsFill(here) != needsFill(prev) || needsFill(here) != needsFill(next)) return true
                            if (needsRail(here) != needsRail(prev) || needsRail(here) != needsRail(next)) return true
                            if (needsCut(here) != needsCut(prev) || needsCut(here) != needsCut(next)) return true
                            if ((needsCut(here) || needsCut(prev) || needsCut(next)) && prev != null && next != null) {
                                val span = stations[place + 1].travelled - stations[place - 1].travelled
                                val share = if (span > 0.0) ((station.travelled - stations[place - 1].travelled) / span).toFloat() else 0f
                                if (abs(here.ground - (prev.ground + (next.ground - prev.ground) * share)) > 0.05f) return true
                            }
                            if (prev == null || next == null) return true
                            if (!(SwiftMath.max(SwiftMath.max(abs(here.rise), abs(prev.rise)), abs(next.rise)) > 0.001f)) return false
                            val span = stations[place + 1].travelled - stations[place - 1].travelled
                            val share = if (span > 0.0) ((station.travelled - stations[place - 1].travelled) / span).toFloat() else 0f
                            return abs(here.top.y - (prev.top.y + (next.top.y - prev.top.y) * share)) > 0.01f
                        }
                        val keptPlaces = stations.indices.filter(::kept)
                        for (k in 0 until keptPlaces.size - 1) {
                            val from = keptPlaces[k]
                            val to = keptPlaces[k + 1]
                            val first = edges[from][side] ?: continue
                            val last = edges[to][side] ?: continue
                            val midDist = (stations[from].travelled + stations[to].travelled) / 2.0
                            if (!SwiftMath.inside(Point(a.x + along.x * midDist, a.z + along.z * midDist), road.bounds)) continue
                            if (needsFill(first) || needsFill(last)) {
                                var firstFoot = first.foot
                                var lastFoot = last.foot
                                val span = stations[to].travelled - stations[from].travelled
                                var proud = 0f
                                for (place in (from + 1) until to) {
                                    val between = edges[place][side] ?: continue
                                    val share = if (span > 0.0) ((stations[place].travelled - stations[from].travelled) / span).toFloat() else 0f
                                    proud = SwiftMath.max(proud, firstFoot + (lastFoot - firstFoot) * share - between.foot)
                                }
                                firstFoot -= proud
                                lastFoot -= proud
                                layFill(first, firstFoot, last, lastFoot, side)
                            } else if (needsCut(first) || needsCut(last)) {
                                var firstCrest = first.ground + 0.08f
                                var lastCrest = last.ground + 0.08f
                                val span = stations[to].travelled - stations[from].travelled
                                var dip = 0f
                                for (place in (from + 1) until to) {
                                    val between = edges[place][side] ?: continue
                                    val share = if (span > 0.0) ((stations[place].travelled - stations[from].travelled) / span).toFloat() else 0f
                                    dip = SwiftMath.max(dip, (between.ground + 0.08f) - (firstCrest + (lastCrest - firstCrest) * share))
                                }
                                firstCrest += dip
                                lastCrest += dip
                                layCut(first, firstCrest, last, lastCrest, side)
                            }
                        }
                    }
                }
            }
        }
    }

    private data class RoadWallSection(
        val top: Vec3,
        val foot: Float,
        val back: Vec3,
        val drop: Float,
        val coping: Float = COPING,
    ) {
        val bottom: Vec3 get() = Vec3(top.x, foot, top.z)
        val cap: Vec3 get() = top + Vec3.UP * coping
        val centre: Vec3 get() = top + back * 0.5f
    }

    private fun addRoadWall(
        mesh: Mesh,
        a: RoadWallSection,
        b: RoadWallSection,
        colour: UInt,
        paint: Paint,
        buildings: BuildingGuard,
    ) {
        val span = Vec3(b.top.x - a.top.x, 0f, b.top.z - a.top.z).length
        if (!(span > 0f)) return
        if (!buildings.isEmpty && buildings.blocksWall(a.centre, b.centre, SwiftMath.max(a.back.length, b.back.length) * 0.5f)) {
            if (!(span > STEP.toFloat())) return
            val mid = RoadWallSection(
                top = (a.top + b.top) * 0.5f,
                foot = (a.foot + b.foot) * 0.5f,
                back = (a.back + b.back) * 0.5f,
                drop = (a.drop + b.drop) * 0.5f,
                coping = (a.coping + b.coping) * 0.5f,
            )
            addRoadWall(mesh, a, mid, colour, paint, buildings)
            addRoadWall(mesh, mid, b, colour, paint, buildings)
            return
        }
        val shade = Color.shaded(colour, 0.88f)
        val lowA = a.bottom
        val lowB = b.bottom
        val highA = a.cap
        val highB = b.cap
        mesh.addQuad(lowA, lowB, b.top, a.top, color = colour, paint = paint)
        mesh.addQuad(lowB + b.back, lowA + a.back, a.top + a.back, b.top + b.back, color = shade, paint = paint)
        mesh.addQuad(lowA, lowA + a.back, lowB + b.back, lowB, color = shade, paint = paint)
        mesh.addQuad(lowA, highA, highA + a.back, lowA + a.back, color = shade, paint = paint)
        mesh.addQuad(lowB, lowB + b.back, highB + b.back, highB, color = shade, paint = paint)
        mesh.addQuad(a.top, b.top, highB, highA, color = Color.BRIDGE, paint = paint)
        mesh.addQuad(b.top + b.back, a.top + a.back, highA + a.back, highB + b.back, color = Color.BRIDGE, paint = paint)
        mesh.addQuad(highA, highB, highB + b.back, highA + a.back, color = Color.CITY_ROOF, paint = paint)

        val limit = RAIL_DROP
        if (!(SwiftMath.max(a.drop, b.drop) >= limit)) return
        var first = highA + a.back * 0.25f
        var last = highB + b.back * 0.25f
        if (SwiftMath.min(a.drop, b.drop) < limit) {
            val crossing = first + (last - first) * ((limit - a.drop) / (b.drop - a.drop))
            if (a.drop < limit) first = crossing else last = crossing
        }
        addRoadWallRail(mesh, first, last)
    }

    private fun addRoadWallRail(mesh: Mesh, a: Vec3, b: Vec3) {
        val run = Vec3(b.x - a.x, 0f, b.z - a.z)
        val along = run.normalized ?: return
        val height = RAIL_HEIGHT
        val width = 0.08f
        val colour = Color.RAIL
        mesh.addRibbon(along = listOf(a, b), width = width, lift = height, depth = width, top = colour, side = colour)
        val count = maxOf(1, SwiftMath.ceilFloatToInt(run.length / 6f))
        val up = Vec3.UP * (height - width)
        val half = SwiftMath.min(width, run.length) * 0.5f
        val across = along.cross(Vec3.UP)
        for (i in 0 until count) {
            val base = a + (b - a) * ((i.toFloat() + 0.5f) / count.toFloat())
            for (axis in listOf(along, across)) {
                val left = base - axis * half
                val right = base + axis * half
                mesh.addQuad(left, right, right + up, left + up, color = colour)
            }
        }
    }

    // endregion
}
