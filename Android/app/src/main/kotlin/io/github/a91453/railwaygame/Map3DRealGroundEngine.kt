package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DStationsEngine.ChunkKey
import kotlin.math.abs

/*
 * Decision 2221 (Android 1:1 pure-rule port of
 * `Sources/GamePresentation/Map3DRealGround.swift`, 1,548 lines, Swift 6.4.4):
 *
 * - `BaseMapState`, `TakenGround`, `lift(cover/road)`, `sidewalk`, `hasCentreLine`,
 *   `addBaseMap`, `roadPieces`, `roomBesideRoads`, `addRoads`
 * - Grid & polygon clipping (`gridLine`, `gridCell`, `addArea`, `clipRingsZ`,
 *   `clipRingsX`, `clipRingsDiagonal`, `clipZ`, `clipX`, `clipDiagonal`,
 *   `isConvexQuad`, `clipRings`, `clip`, `area`) with embedded Earcut 2.2.4
 * - Road & waterway strips (`addStrip`, `uncovered`, `addStripJoin`, `merged`,
 *   `raisedCuts`, `bends`, `splits`, `take`, `clipSegment`)
 * - Street furniture (`PropRule`, `propRules`, `Carriageways`, `carriageways`,
 *   `addLampPools`, `addLampLens`, `addLampPool`, `addStreetProps`, `junctions`, `junctionKey`,
 *   `removeProps`, `removePropsOnLandmarks`)
 * - Water & land cover point-in-polygon queries (`isOverWater`, `isInside`).
 *
 * Contains a port of Mapbox earcut 2.2.4 (`Earcut.swift`, ISC License):
 *
 *   ISC License
 *
 *   Copyright (c) 2016, Mapbox
 *
 *   Permission to use, copy, modify, and/or distribute this software for any purpose
 *   with or without fee is hereby granted, provided that the above copyright notice
 *   and this permission notice appear in all copies.
 *
 *   THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
 *   REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND
 *   FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
 *   INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS
 *   OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
 *   TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR OTHER DEALINGS IN
 *   THE SOFTWARE.
 *
 * Single top-level `internal object`; all new types are nested inside. Uses
 * JDK 17 deterministic APIs (`StrictMath`, `LinkedHashMap`, `LinkedHashSet`).
 * Change Swift first: `Map3DStationsGroundTrainsEnginesTest` locks the Swift
 * source and checks cross-language Swift 6.4.4 golden parity.
 */
internal object Map3DRealGroundEngine {
    // region Constants

    const val PI_FLOAT: Float = 3.1415925f
    const val METRE: Double = 64.0
    const val CELL_LENGTH: Double = 4_096.0
    const val CHUNK_SIZE: Float = 512f
    const val SHADOW_LIFT: Float = 0.4f

    /** River/lake island cover & lift (`islandCover`, `islandLift`, decision 822). */
    val ISLAND_COVER: Cover = Cover.GRASS
    const val ISLAND_LIFT: Float = 0.0175f

    /** Decision 2259: how far under water areas a river's line lies, metres. */
    const val WATERWAY_SINK: Float = 0.008f

    /** Cover lift step (`lift(of: Cover)` = `0.035 * (rawValue + 1)`). */
    const val COVER_LIFT_STEP: Float = 0.035f

    /** Sidewalk & centre line lifts (decisions 241, 1299). */
    const val SIDEWALK_LIFT: Float = 0.26f
    const val CENTRE_LINE_LIFT: Float = 0.280f

    /** Road carriageway lifts (decision 1299). */
    const val ROAD_LIFT_MINOR: Float = 0.265f
    const val ROAD_LIFT_ARTERIAL: Float = 0.270f
    const val ROAD_LIFT_HIGHWAY: Float = 0.275f

    /** Half a city lot's side (`lotReach`, decision 345). */
    const val LOT_REACH: Float = 20f

    /** Maximum rise over ground where street furniture is placed (`propRise`, decision 391). */
    const val PROP_RISE: Float = 0.3f

    /** Minimum lot square side beside roads in metres (`smallestLot`, decision 345). */
    const val SMALLEST_LOT: Int = 16

    /** Cosine of 1° least bend for joining strip segments (`joinedBend`). */
    const val JOINED_BEND: Double = 0.999_847_695_156_391_3

    /** Cosine of 20° least bend for mitre vs bevel (`mitredBend`). */
    const val MITRED_BEND: Double = 0.939_692_620_785_908_4

    /** MapLibre default line-miter-limit (`mitreLimit`). */
    const val MITRE_LIMIT: Double = 2.0

    /** Sampling step along raised roads in metres (`raisedStep`, decision 391). */
    const val RAISED_STEP: Double = 4.0

    /** Rise leap threshold and binary-search precision (decision 1764). */
    const val LEAP_RISE: Float = 1f
    const val LEAP_FOUND: Double = 0.002

    /** Multi-scale bend search steps (`bendScales`, decision 391). */
    val BEND_SCALES: List<Int> = listOf(1, 4, 16)

    /** Divided road median & reach constants (`Carriageways`, decision 846). */
    const val CARRIAGEWAY_MEDIAN: Double = 1.0
    const val CARRIAGEWAY_FARTHEST: Double = 30.0

    /** Lamp pool constants (`doubleLampReach`, `lampPoolRadius`, `lampPoolStrength`, `Map3DProp.lampReach`). */
    const val LAMP_REACH: Float = 2.25f
    const val DOUBLE_LAMP_REACH: Float = 2.25f
    const val JAPAN_POLE_LAMP_REACH: Float = 0.6f
    const val LAMP_POOL_RADIUS: Float = 9f
    const val LAMP_POOL_STRENGTH: Float = 0.55f

    /** How long a stretch of one light is, as a power of two of half metres: 128 m (`Map3DStreetRegion.lampStretchBits`). */
    const val LAMP_STRETCH_BITS: Int = 8

    /** Far detail sizing constants (`Map3DFarDetail`). */
    const val FAR_DETAIL_SIDEWALKS: Float = 10f
    const val FAR_DETAIL_CENTRE_LINES: Float = 6f
    const val FAR_DETAIL_ROAD_MARKINGS: Float = 4f
    const val FAR_DETAIL_BRIDGE_STRUCTURE: Float = 12f

    /** Lane line width (`Map3DRoadMarkings.laneLineWidth`). */
    const val LANE_LINE_WIDTH: Double = 0.10

    /** Palette colours referenced by `Map3DRealGround.swift` (ABGR layout of `Map3DColor.rgb`). */
    val COLOR_WATER: UInt = rgb(0x86D3E3u)
    val COLOR_PARK: UInt = rgb(0xC8DFC0u)
    val COLOR_FARM: UInt = rgb(0xE2EBCFu)
    val COLOR_GRASS: UInt = rgb(0xE2EBCFu)
    val COLOR_SAND: UInt = rgb(0xF2E2BDu)
    val COLOR_WETLAND: UInt = rgb(0xD7E4EAu)
    val COLOR_WOOD: UInt = rgb(0xB6DDCAu)
    val COLOR_ROAD_HIGHWAY: UInt = rgb(0x9595A0u)
    val COLOR_ROAD_ARTERIAL: UInt = rgb(0x9B9AA5u)
    val COLOR_ROAD_TERTIARY: UInt = rgb(0xA09FAAu)
    val COLOR_ROAD_MINOR: UInt = rgb(0xA8A7B2u)
    val COLOR_SIDEWALK: UInt = rgb(0xF7F7F4u)
    val COLOR_CENTRE_LINE: UInt = rgb(0xFFC86Bu)
    val COLOR_PAINT: UInt = rgb(0xFFFFFFu)
    val COLOR_LAMP_LIGHT: UInt = rgb(0xFFE3B0u)

    /** `Map3DLook.colour(Map3DProp.lampLight)`: the warm white's lit head. */
    val COLOR_LAMP_WARM_HEAD: UInt = rgb(0xFFC86Bu)
    val COLOR_LAMP_COOL_WHITE: UInt = rgb(0xD9EDFFu)
    val COLOR_LAMP_SODIUM_POOL: UInt = rgb(0xFFB62Bu)
    val COLOR_LAMP_SODIUM_HEAD: UInt = rgb(0xFFA01Au)
    val COLOR_NATURE_NEUTRAL_TINT: UInt = rgb(0x6F9B6Cu)

    /** Street tree greens after `Map3DLook.colour` (`Map3DProp.greens`). */
    val PROP_GREENS: List<UInt> = listOf(0x5FAD48u, 0x4E9E3Eu, 0x6FBA52u, 0x58A240u, 0x7CC058u).map {
        lookColour(rgb(it))
    }

    /** Ten unit directions around a circle (`Map3DProp.poolRing`). */
    val POOL_RING: List<Point> = List(10) { index ->
        val angle = index.toFloat() * 2f * PI_FLOAT / 10f
        Point(cosf(angle), 0f, sinf(angle))
    }

    // endregion

    // region Swift-exact numeric & colour helpers

    internal fun rgb(hex: UInt): UInt {
        val red = (hex shr 16) and 0xFFu
        val green = (hex shr 8) and 0xFFu
        val blue = hex and 0xFFu
        return red or (green shl 8) or (blue shl 16) or (0xFFu shl 24)
    }

    internal fun sinf(x: Float): Float = StrictMath.sin(x.toDouble()).toFloat()

    internal fun cosf(x: Float): Float = StrictMath.cos(x.toDouble()).toFloat()

    internal fun swiftMin(x: Float, y: Float): Float = if (y < x) y else x

    internal fun swiftMax(x: Float, y: Float): Float = if (y >= x) y else x

    internal fun swiftMin(x: Double, y: Double): Double = if (y < x) y else x

    internal fun swiftMax(x: Double, y: Double): Double = if (y >= x) y else x

    internal fun swiftFloorInt(value: Double): Int = StrictMath.floor(value).toInt()

    internal fun swiftCeilDouble(value: Double): Double = StrictMath.ceil(value)

    internal fun swiftFloorDouble(value: Double): Double = StrictMath.floor(value)

    internal fun swiftRoundedDouble(value: Double): Double {
        if (!value.isFinite()) return value
        val size = abs(value)
        val whole = StrictMath.floor(size)
        val rounded = if (size - whole >= 0.5) whole + 1.0 else whole
        return if (value < 0.0) -rounded else rounded
    }

    internal fun swiftRoundedLong(value: Double): Long = swiftRoundedDouble(value).toLong()

    /** Exact port of `map3DRandom(_:_:salt:)` (`Map3DGeometry.swift`). */
    fun map3DRandom(x: Int, y: Int, salt: Int = 0): Float {
        var h = (x * 374_761_393) xor (y * 668_265_263) xor ((salt + 1) * 1_274_126_177)
        h = (h xor (h ushr 13)) * 1_274_126_177
        val mixed = (h xor (h ushr 16)).toUInt()
        return (mixed.toDouble() / 4_294_967_296.0).toFloat()
    }

    /** Exact port of `Map3DScene.Builder.pick(_:_:)` (`Map3DSceneCity.swift`). */
    fun <T> pick(choices: List<T>, share: Float): T =
        choices[minOf(choices.size - 1, maxOf(0, (share * choices.size.toFloat()).toInt()))]

    /** Exact port of `Map3DScene.Builder.fan(_:)` (`Map3DTrench.swift`). */
    fun fan(count: Int): List<Int> {
        if (count < 3) return emptyList()
        val out = ArrayList<Int>((count - 2) * 3)
        for (i in 1 until count - 1) {
            out.add(0)
            out.add(i)
            out.add(i + 1)
        }
        return out
    }

    /** Exact port of `Map3DLook.colour` (for `PROP_GREENS`). */
    internal fun lookColour(color: UInt): UInt {
        val opaque = color or 0xFF00_0000u
        if (opaque == rgb(0x5FAD48u)) return (rgb(0x8DC27Au) and 0x00FF_FFFFu) or (color and 0xFF00_0000u)
        val r = (color and 0xFFu).toDouble() / 255.0
        val g = ((color shr 8) and 0xFFu).toDouble() / 255.0
        val b = ((color shr 16) and 0xFFu).toDouble() / 255.0
        val high = swiftMax(swiftMax(r, g), b)
        val low = swiftMin(swiftMin(r, g), b)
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
        val saturation = swiftMin(s, 1.0) * 0.80
        fun channel(m1: Double, m2: Double, hueIn: Double): Double {
            var hue = hueIn % 1.0
            if (hue < 0.0) hue += 1.0
            if (hue < 1.0 / 6.0) return m1 + (m2 - m1) * hue * 6.0
            if (hue < 0.5) return m2
            if (hue < 2.0 / 3.0) return m1 + (m2 - m1) * (2.0 / 3.0 - hue) * 6.0
            return m1
        }
        val m2 = if (lightness <= 0.5) lightness * (1.0 + saturation) else lightness + saturation - lightness * saturation
        val m1 = 2.0 * lightness - m2
        val rr = if (saturation == 0.0) lightness else channel(m1, m2, h + 1.0 / 3.0)
        val gg = if (saturation == 0.0) lightness else channel(m1, m2, h)
        val bb = if (saturation == 0.0) lightness else channel(m1, m2, h - 1.0 / 3.0)
        val br = swiftRoundedLong(swiftMin(swiftMax(rr, 0.0), 1.0) * 255.0).toUInt()
        val bg = swiftRoundedLong(swiftMin(swiftMax(gg, 0.0), 1.0) * 255.0).toUInt()
        val bl = swiftRoundedLong(swiftMin(swiftMax(bb, 0.0), 1.0) * 255.0).toUInt()
        return br or (bg shl 8) or (bl shl 16) or (color and 0xFF00_0000u)
    }

    // endregion

    // region Base map data models & pure classification rules

    enum class Cover(val rawValue: Int) {
        FARMLAND(0),
        GRASS(1),
        SAND(2),
        WETLAND(3),
        WOOD(4),
        PARK(5),
        WATER(6),
    }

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
            return if (ramp) swiftMin(w, 7f) else w
        }
    }

    enum class WaterwayKind(val rawValue: Int) {
        STREAM(0),
        CANAL(1),
        RIVER(2);

        val width: Float
            get() = when (this) {
                RIVER -> 14f
                CANAL -> 9f
                STREAM -> 2.5f
            }
    }

    enum class StreetRegion {
        TAIWAN,
        HONG_KONG,
        FINLAND,
        JAPAN;

        val keepsLeft: Boolean get() = this == HONG_KONG || this == JAPAN
        val trafficSide: Float get() = if (keepsLeft) -1f else 1f
        val hasYellowCentreLines: Boolean get() = this == TAIWAN
        val hasUtilityPoles: Boolean get() = this != FINLAND
        val hasFinnishFurniture: Boolean get() = this == FINLAND
        val hasJapaneseFurniture: Boolean get() = this == JAPAN
        val sidewalk: UInt get() = COLOR_SIDEWALK

        /** Exact port of `Map3DStreetRegion.mainLampLight` (decision 2313). */
        val mainLampLight: LampLight get() = if (this == JAPAN) LampLight.COOL_LED else LampLight.WARM_LED

        /** Exact port of `Map3DStreetRegion.sodiumShare(_:)`: the share of its stretches of road still lit by sodium lamps. */
        fun sodiumShare(kind: RoadKind): Float = when (this) {
            TAIWAN, HONG_KONG -> 0.10f
            JAPAN -> if (kind == RoadKind.MOTORWAY || kind == RoadKind.TRUNK) 0.10f else 0.04f
            FINLAND -> 0f
        }

        /** Exact port of `Map3DStreetRegion.lampLight(_:at:)`: [x] and [z] in half metres of the map. */
        fun lampLight(kind: RoadKind, x: Int, z: Int): LampLight {
            val draw = map3DRandom(x shr LAMP_STRETCH_BITS, z shr LAMP_STRETCH_BITS, salt = 2_313 + kind.rawValue)
            return if (draw < sodiumShare(kind)) LampLight.SODIUM else mainLampLight
        }
    }

    /** Exact port of `Map3DLampLight` (decision 2313): the light a street light gives. */
    enum class LampLight(val kelvin: Int, val colour: UInt, val head: UInt) {
        WARM_LED(3_000, COLOR_LAMP_LIGHT, COLOR_LAMP_WARM_HEAD),
        COOL_LED(4_500, COLOR_LAMP_COOL_WHITE, COLOR_LAMP_COOL_WHITE),
        SODIUM(2_100, COLOR_LAMP_SODIUM_POOL, COLOR_LAMP_SODIUM_HEAD);

        companion object {
            /** The light of a street light placed with a [head] as its tint; any other tint's, the warm white. */
            fun of(instance: PropInstance): LampLight = entries.firstOrNull { light ->
                fun channel(shift: Int): Float = ((light.head shr shift) and 0xFFu).toFloat() / 255f
                instance.stripeR == channel(0) && instance.stripeG == channel(8) && instance.stripeB == channel(16)
            } ?: WARM_LED
        }
    }

    /** Exact port of `Map3DLampLens` (decision 2313): the lit underside of a street light's model, in the model's space. */
    data class LampLens(val minX: Float, val minY: Float, val maxX: Float, val maxY: Float, val height: Float) {
        /** The face as [instance] stands, its corners in the scene. */
        fun corners(instance: PropInstance): List<Point> {
            val t = instance.transform
            fun corner(x: Float, y: Float): Point = Point(
                t[0] * x + t[4] * y + t[8] * height + t[12],
                t[1] * x + t[5] * y + t[9] * height + t[13],
                t[2] * x + t[6] * y + t[10] * height + t[14],
            )
            return listOf(corner(minX, minY), corner(maxX, minY), corner(maxX, maxY), corner(minX, maxY))
        }

        companion object {
            const val BELOW: Float = 0.03f
            const val WIDER: Float = 0.04f

            /** The lens of a model whose glowing vertices stand at [lit]; none for a model with no light. */
            fun of(lit: List<Point>): LampLens? {
                if (lit.isEmpty()) return null
                return LampLens(
                    minX = lit.minOf { it.x } - WIDER,
                    minY = lit.minOf { it.y } - WIDER,
                    maxX = lit.maxOf { it.x } + WIDER,
                    maxY = lit.maxOf { it.y } + WIDER,
                    height = lit.minOf { it.z } - BELOW,
                )
            }
        }
    }

    enum class PropKind { TREE, LAMP, POLE }

    enum class JapanPoleKind { POLE, POLE_TRANSFORMER, POLE_TRANSFORMERS, POLE_PLAIN, POLE_LAMP }

    enum class NatureTreeSpecies { SAKURA, ICHO, BROADLEAF, SPRUCE, CYPRESS, PALM }

    data class Bounds(val minX: Double, val minZ: Double, val maxX: Double, val maxZ: Double)

    data class Point2D(val x: Double, val z: Double)

    data class Area(
        val cover: Cover,
        val rings: List<List<Point2D>>,
        val bounds: Bounds,
        val isSea: Boolean = false,
        val isLake: Boolean = false,
        val isDock: Boolean = false,
        val isReserve: Boolean = false,
    )

    data class Road(
        val kind: RoadKind,
        val isRamp: Boolean,
        val points: List<Point2D>,
        val bounds: Bounds,
        val bridgeLevel: Int = 0,
        val oneway: Boolean = false,
        val name: String? = null,
    )

    data class Waterway(
        val kind: WaterwayKind,
        val points: List<Point2D>,
        val bounds: Bounds,
    )

    data class TunnelEnd(
        val kind: RoadKind,
        val isRamp: Boolean,
        val oneway: Boolean,
        val point: Point2D,
        val inward: List<Point2D>,
    )

    data class BaseMap(
        val areas: List<Area> = emptyList(),
        val roads: List<Road> = emptyList(),
        val waterways: List<Waterway> = emptyList(),
        val tunnelEnds: List<TunnelEnd> = emptyList(),
    )

    data class TakenGround(
        val whole: MutableSet<ChunkKey> = LinkedHashSet(),
        val byRoads: MutableSet<ChunkKey> = LinkedHashSet(),
    )

    data class RoadPiece(val a: Point, val b: Point, val half: Float)

    data class RoomResult(val x: Double, val y: Double, val side: Int)

    data class RoadRise(val rise: Float, val onBridge: Boolean)

    data class UncoveredResult(val left: Double, val right: Double)

    data class PropRule(
        val prop: PropKind,
        val spacing: Double,
        val bothSides: Boolean,
        val offset: (Double) -> Double,
    )

    data class PropInstance(
        val model: Int,
        val transform: FloatArray,
        val stripeR: Float,
        val stripeG: Float,
        val stripeB: Float,
    ) {
        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is PropInstance) return false
            return model == other.model && transform.contentEquals(other.transform) &&
                stripeR == other.stripeR && stripeG == other.stripeG && stripeB == other.stripeB
        }

        override fun hashCode(): Int {
            var r = model
            r = 31 * r + transform.contentHashCode()
            r = 31 * r + stripeR.hashCode()
            r = 31 * r + stripeG.hashCode()
            r = 31 * r + stripeB.hashCode()
            return r
        }

        companion object {
            /** Exact port of `Map3DInstance.prop(_:at:forward:scale:tint:)`. */
            fun prop(index: Int, foot: Point, forward: Point, scale: Float, tint: UInt): PropInstance {
                val along = Point(forward.x, 0f, forward.z).normalized ?: Point(1f, 0f, 0f)
                val left = Point(along.z, 0f, -along.x)
                val up = along.cross(left)
                val x = along * scale
                val y = left * scale
                val z = up * scale
                fun ch(shift: Int): Float = ((tint shr shift) and 0xFFu).toFloat() / 255f
                return PropInstance(
                    model = index,
                    transform = floatArrayOf(
                        x.x, x.y, x.z, 0f,
                        y.x, y.y, y.z, 0f,
                        z.x, z.y, z.z, 0f,
                        foot.x, foot.y, foot.z, 1f,
                    ),
                    stripeR = ch(0),
                    stripeG = ch(8),
                    stripeB = ch(16),
                )
            }
        }
    }

    /** Exact port of `Map3DScene.Builder.lift(of: Cover)`. */
    fun lift(cover: Cover): Float = COVER_LIFT_STEP * (cover.rawValue + 1).toFloat()

    /** Exact port of `Map3DScene.Builder.lift(of: RoadKind)`. */
    fun lift(road: RoadKind): Float = when (road) {
        RoadKind.SERVICE, RoadKind.MINOR -> ROAD_LIFT_MINOR
        RoadKind.TERTIARY, RoadKind.SECONDARY, RoadKind.PRIMARY -> ROAD_LIFT_ARTERIAL
        RoadKind.TRUNK, RoadKind.MOTORWAY -> ROAD_LIFT_HIGHWAY
    }

    /** Exact port of `Map3DScene.Builder.sidewalk(of:)`. */
    fun sidewalk(road: RoadKind): Float = when (road) {
        RoadKind.TRUNK, RoadKind.PRIMARY, RoadKind.SECONDARY -> 3f
        RoadKind.TERTIARY -> 2f
        RoadKind.MOTORWAY, RoadKind.MINOR, RoadKind.SERVICE -> 0f
    }

    /** Exact port of `Map3DScene.Builder.hasCentreLine(_:)`. */
    fun hasCentreLine(road: Road): Boolean =
        !road.isRamp && (road.kind == RoadKind.TRUNK || road.kind == RoadKind.PRIMARY ||
            road.kind == RoadKind.SECONDARY || road.kind == RoadKind.TERTIARY)

    /** Exact port of `Map3DPalette.cover(_:)`. */
    fun coverColor(cover: Cover): UInt = when (cover) {
        Cover.FARMLAND -> COLOR_FARM
        Cover.GRASS -> COLOR_GRASS
        Cover.SAND -> COLOR_SAND
        Cover.WETLAND -> COLOR_WETLAND
        Cover.WOOD -> COLOR_WOOD
        Cover.PARK -> COLOR_PARK
        Cover.WATER -> COLOR_WATER
    }

    /** Exact port of `Map3DPalette.road(_:)`. */
    fun roadColor(kind: RoadKind): UInt = when (kind) {
        RoadKind.MOTORWAY, RoadKind.TRUNK -> COLOR_ROAD_HIGHWAY
        RoadKind.PRIMARY, RoadKind.SECONDARY -> COLOR_ROAD_ARTERIAL
        RoadKind.TERTIARY -> COLOR_ROAD_TERTIARY
        RoadKind.MINOR, RoadKind.SERVICE -> COLOR_ROAD_MINOR
    }

    /** Exact port of `Map3DFarDetail.size(of:)`. */
    fun farDetailSize(kind: RoadKind): Float = when (kind) {
        RoadKind.SERVICE -> 10f
        RoadKind.MINOR -> 20f
        RoadKind.TERTIARY -> 40f
        RoadKind.SECONDARY -> 80f
        RoadKind.PRIMARY, RoadKind.TRUNK, RoadKind.MOTORWAY -> Float.POSITIVE_INFINITY
    }

    /** Exact port of `Map3DScene.Builder.propRules(_:)`. */
    fun propRules(kind: RoadKind): List<PropRule> {
        val sw = sidewalk(kind).toDouble()
        return when (kind) {
            RoadKind.TRUNK, RoadKind.PRIMARY, RoadKind.SECONDARY -> listOf(
                PropRule(PropKind.TREE, spacing = 14.0, bothSides = true) { it / 2.0 + sw * 0.6 },
                PropRule(PropKind.LAMP, spacing = 36.0, bothSides = false) { it / 2.0 + 0.5 },
            )
            RoadKind.TERTIARY -> listOf(
                PropRule(PropKind.LAMP, spacing = 36.0, bothSides = false) { it / 2.0 + 0.5 },
            )
            RoadKind.MINOR -> listOf(
                PropRule(PropKind.POLE, spacing = 38.0, bothSides = false) { it / 2.0 + 0.6 },
            )
            RoadKind.MOTORWAY, RoadKind.SERVICE -> emptyList()
        }
    }

    /** Exact port of `Map3DJapanStreet.pole(_:)`. */
    fun japanPole(random: Float): JapanPoleKind {
        var left = (random * 20f).toInt()
        val entries = arrayOf(
            JapanPoleKind.POLE to 6,
            JapanPoleKind.POLE_TRANSFORMER to 4,
            JapanPoleKind.POLE_TRANSFORMERS to 3,
            JapanPoleKind.POLE_PLAIN to 2,
            JapanPoleKind.POLE_LAMP to 5,
        )
        for ((unit, share) in entries) {
            if (left < share) return unit
            left -= share
        }
        return JapanPoleKind.POLE_LAMP
    }

    /** `Map3DBiomeTrees.streetSpecies(region:latitude:elevation:snow:random:)` (decision 2429), the region's lowland unless told where. */
    fun streetTreeSpecies(
        region: StreetRegion,
        snow: Boolean,
        random: Float,
        latitude: Double = Map3DBiomeTreesEngine.defaultLatitude(region),
        elevation: Float = 0f,
    ): NatureTreeSpecies? = Map3DBiomeTreesEngine.streetSpecies(region, latitude, elevation, snow, random)

    /** Exact port of `Map3DNatureTrees.treeScale(_:sized:times:else:)` (decision 2000). */
    fun treeScale(share: Float, sized: Boolean, times: Float = 1f, otherwise: Float): Float {
        if (!sized) return otherwise
        var rest = swiftMin(swiftMax(share, 0f), 1f)
        val classes = arrayOf(
            Triple(0.12f, 0.50f, 0.62f),
            Triple(0.63f, 0.85f, 1.05f),
            Triple(0.25f, 1.25f, 1.42f),
        )
        for ((weight, low, high) in classes) {
            if (rest < weight) return (low + (high - low) * (rest / weight)) * times
            rest -= weight
        }
        return 1.42f * times
    }

    // endregion

    // region Earcut 2.2.4 polygon triangulation (`Earcut.swift`)

    internal object Earcut {
        private class Node(
            val i: Int,
            val x: Double,
            val y: Double,
            var prev: Int = 0,
            var next: Int = 0,
            var steiner: Boolean = false,
        )

        fun triangulate(rings: List<List<Point2D>>): List<Int> {
            val cutter = Cutter()
            for (ring in rings) {
                for (p in ring) cutter.points.add(p)
            }
            val outer = rings.firstOrNull()
            if (outer == null || outer.size < 3) return emptyList()
            var start = 0
            val holes = ArrayList<IntRange>()
            for (ring in rings) {
                if (start > 0) holes.add(start until (start + ring.size))
                start += ring.size
            }
            cutter.run(0 until outer.size, holes)
            return cutter.triangles
        }

        private class Cutter {
            val points = ArrayList<Point2D>()
            val nodes = ArrayList<Node>()
            val triangles = ArrayList<Int>()

            fun run(outer: IntRange, holes: List<IntRange>) {
                var outerNode = linkedList(outer, clockwise = true) ?: return
                if (nodes[outerNode].next == nodes[outerNode].prev) return
                if (holes.isNotEmpty()) outerNode = eliminateHoles(holes, outerNode)
                earcutLinked(outerNode, pass = 0)
            }

            private fun linkedList(range: IntRange, clockwise: Boolean): Int? {
                var last: Int? = null
                if (clockwise == (signedArea(range) > 0.0)) {
                    for (i in range) last = insertNode(i, last)
                } else {
                    for (i in range.reversed()) last = insertNode(i, last)
                }
                if (last != null && equals(last, nodes[last].next)) {
                    removeNode(last)
                    last = nodes[last].next
                }
                return last
            }

            private fun insertNode(i: Int, last: Int?): Int {
                val p = nodes.size
                nodes.add(Node(i, points[i].x, points[i].z))
                if (last != null) {
                    nodes[p].next = nodes[last].next
                    nodes[p].prev = last
                    nodes[nodes[last].next].prev = p
                    nodes[last].next = p
                } else {
                    nodes[p].prev = p
                    nodes[p].next = p
                }
                return p
            }

            private fun removeNode(p: Int) {
                nodes[nodes[p].next].prev = nodes[p].prev
                nodes[nodes[p].prev].next = nodes[p].next
            }

            private fun signedArea(range: IntRange): Double {
                if (range.isEmpty()) return 0.0
                var sum = 0.0
                var j = range.last
                for (i in range) {
                    sum += (points[j].x - points[i].x) * (points[i].z + points[j].z)
                    j = i
                }
                return sum
            }

            private fun filterPoints(start: Int, endIn: Int? = null): Int {
                var end = endIn ?: start
                var p = start
                var again: Boolean
                do {
                    again = false
                    if (!nodes[p].steiner && (equals(p, nodes[p].next) || area(nodes[p].prev, p, nodes[p].next) == 0.0)) {
                        removeNode(p)
                        p = nodes[p].prev
                        end = p
                        if (p == nodes[p].next) break
                        again = true
                    } else {
                        p = nodes[p].next
                    }
                } while (again || p != end)
                return end
            }

            private fun earcutLinked(start: Int, pass: Int) {
                var ear = start
                var stop = start
                while (nodes[ear].prev != nodes[ear].next) {
                    val prev = nodes[ear].prev
                    val next = nodes[ear].next
                    if (isEar(ear)) {
                        triangles.add(nodes[prev].i)
                        triangles.add(nodes[ear].i)
                        triangles.add(nodes[next].i)
                        removeNode(ear)
                        ear = nodes[next].next
                        stop = nodes[next].next
                        continue
                    }
                    ear = next
                    if (ear == stop) {
                        when (pass) {
                            0 -> earcutLinked(filterPoints(ear), pass = 1)
                            1 -> earcutLinked(cureLocalIntersections(filterPoints(ear)), pass = 2)
                            else -> splitEarcut(ear)
                        }
                        break
                    }
                }
            }

            private fun isEar(ear: Int): Boolean {
                val a = nodes[ear].prev
                val b = ear
                val c = nodes[ear].next
                if (area(a, b, c) >= 0.0) return false
                val ax = nodes[a].x
                val ay = nodes[a].y
                val bx = nodes[b].x
                val by = nodes[b].y
                val cx = nodes[c].x
                val cy = nodes[c].y
                val x0 = swiftMin(swiftMin(ax, bx), cx)
                val y0 = swiftMin(swiftMin(ay, by), cy)
                val x1 = swiftMax(swiftMax(ax, bx), cx)
                val y1 = swiftMax(swiftMax(ay, by), cy)
                var p = nodes[c].next
                while (p != a) {
                    val node = nodes[p]
                    if (node.x >= x0 && node.x <= x1 && node.y >= y0 && node.y <= y1 &&
                        pointInTriangle(ax, ay, bx, by, cx, cy, node.x, node.y) &&
                        area(node.prev, p, node.next) >= 0.0
                    ) {
                        return false
                    }
                    p = node.next
                }
                return true
            }

            private fun cureLocalIntersections(begin: Int): Int {
                var start = begin
                var p = begin
                do {
                    val a = nodes[p].prev
                    val b = nodes[nodes[p].next].next
                    if (!equals(a, b) && intersects(a, p, nodes[p].next, b) && locallyInside(a, b) && locallyInside(b, a)) {
                        triangles.add(nodes[a].i)
                        triangles.add(nodes[p].i)
                        triangles.add(nodes[b].i)
                        removeNode(p)
                        removeNode(nodes[p].next)
                        p = b
                        start = b
                    }
                    p = nodes[p].next
                } while (p != start)
                return filterPoints(p)
            }

            private fun splitEarcut(start: Int) {
                var a = start
                do {
                    var b = nodes[nodes[a].next].next
                    while (b != nodes[a].prev) {
                        if (nodes[a].i != nodes[b].i && isValidDiagonal(a, b)) {
                            var c = splitPolygon(a, b)
                            a = filterPoints(a, nodes[a].next)
                            c = filterPoints(c, nodes[c].next)
                            earcutLinked(a, pass = 0)
                            earcutLinked(c, pass = 0)
                            return
                        }
                        b = nodes[b].next
                    }
                    a = nodes[a].next
                } while (a != start)
            }

            private fun eliminateHoles(holes: List<IntRange>, outerNode: Int): Int {
                val queue = ArrayList<Int>(holes.size)
                for (hole in holes) {
                    val list = linkedList(hole, clockwise = false) ?: continue
                    if (list == nodes[list].next) nodes[list].steiner = true
                    queue.add(leftmost(list))
                }
                queue.sortWith(compareBy { nodes[it].x })
                var outer = outerNode
                for (hole in queue) outer = eliminateHole(hole, outer)
                return outer
            }

            private fun eliminateHole(hole: Int, outerNode: Int): Int {
                val bridge = findHoleBridge(hole, outerNode) ?: return outerNode
                val reverse = splitPolygon(bridge, hole)
                filterPoints(reverse, nodes[reverse].next)
                return filterPoints(bridge, nodes[bridge].next)
            }

            private fun findHoleBridge(hole: Int, outerNode: Int): Int? {
                var p = outerNode
                val hx = nodes[hole].x
                val hy = nodes[hole].y
                var qx = Double.NEGATIVE_INFINITY
                var m: Int? = null
                do {
                    val next = nodes[p].next
                    if (hy <= nodes[p].y && hy >= nodes[next].y && nodes[next].y != nodes[p].y) {
                        val x = nodes[p].x + (hy - nodes[p].y) * (nodes[next].x - nodes[p].x) / (nodes[next].y - nodes[p].y)
                        if (x <= hx && x > qx) {
                            qx = x
                            m = if (nodes[p].x < nodes[next].x) p else next
                            if (x == hx) return m
                        }
                    }
                    p = next
                } while (p != outerNode)
                var bridge = m ?: return null
                val stop = bridge
                val mx = nodes[bridge].x
                val my = nodes[bridge].y
                var tanMin = Double.POSITIVE_INFINITY
                p = bridge
                do {
                    val node = nodes[p]
                    if (hx >= node.x && node.x >= mx && hx != node.x &&
                        pointInTriangle(if (hy < my) hx else qx, hy, mx, my, if (hy < my) qx else hx, hy, node.x, node.y)
                    ) {
                        val tan = abs(hy - node.y) / (hx - node.x)
                        if (locallyInside(p, hole) &&
                            (tan < tanMin || (tan == tanMin && (node.x > nodes[bridge].x ||
                                (node.x == nodes[bridge].x && sectorContainsSector(bridge, p)))))
                        ) {
                            bridge = p
                            tanMin = tan
                        }
                    }
                    p = node.next
                } while (p != stop)
                return bridge
            }

            private fun sectorContainsSector(m: Int, p: Int): Boolean =
                area(nodes[m].prev, m, nodes[p].prev) < 0.0 && area(nodes[p].next, m, nodes[m].next) < 0.0

            private fun leftmost(start: Int): Int {
                var p = start
                var left = start
                do {
                    if (nodes[p].x < nodes[left].x || (nodes[p].x == nodes[left].x && nodes[p].y < nodes[left].y)) left = p
                    p = nodes[p].next
                } while (p != start)
                return left
            }

            private fun pointInTriangle(
                ax: Double,
                ay: Double,
                bx: Double,
                by: Double,
                cx: Double,
                cy: Double,
                px: Double,
                py: Double,
            ): Boolean =
                (cx - px) * (ay - py) >= (ax - px) * (cy - py) &&
                    (ax - px) * (by - py) >= (bx - px) * (ay - py) &&
                    (bx - px) * (cy - py) >= (cx - px) * (by - py)

            private fun isValidDiagonal(a: Int, b: Int): Boolean {
                val an = nodes[a]
                val bn = nodes[b]
                return nodes[an.next].i != bn.i && nodes[an.prev].i != bn.i && !intersectsPolygon(a, b) &&
                    ((locallyInside(a, b) && locallyInside(b, a) && middleInside(a, b) &&
                        (area(an.prev, a, bn.prev) != 0.0 || area(a, bn.prev, b) != 0.0)) ||
                        (equals(a, b) && area(an.prev, a, an.next) > 0.0 && area(bn.prev, b, bn.next) > 0.0))
            }

            private fun area(p: Int, q: Int, r: Int): Double =
                (nodes[q].y - nodes[p].y) * (nodes[r].x - nodes[q].x) - (nodes[q].x - nodes[p].x) * (nodes[r].y - nodes[q].y)

            private fun equals(a: Int, b: Int): Boolean = nodes[a].x == nodes[b].x && nodes[a].y == nodes[b].y

            private fun intersects(p1: Int, q1: Int, p2: Int, q2: Int): Boolean {
                fun sign(value: Double): Int = if (value > 0.0) 1 else if (value < 0.0) -1 else 0
                val o1 = sign(area(p1, q1, p2))
                val o2 = sign(area(p1, q1, q2))
                val o3 = sign(area(p2, q2, p1))
                val o4 = sign(area(p2, q2, q1))
                if (o1 != o2 && o3 != o4) return true
                if (o1 == 0 && onSegment(p1, p2, q1)) return true
                if (o2 == 0 && onSegment(p1, q2, q1)) return true
                if (o3 == 0 && onSegment(p2, p1, q2)) return true
                if (o4 == 0 && onSegment(p2, q1, q2)) return true
                return false
            }

            private fun onSegment(p: Int, q: Int, r: Int): Boolean =
                nodes[q].x <= swiftMax(nodes[p].x, nodes[r].x) && nodes[q].x >= swiftMin(nodes[p].x, nodes[r].x) &&
                    nodes[q].y <= swiftMax(nodes[p].y, nodes[r].y) && nodes[q].y >= swiftMin(nodes[p].y, nodes[r].y)

            private fun intersectsPolygon(a: Int, b: Int): Boolean {
                var p = a
                do {
                    val next = nodes[p].next
                    if (nodes[p].i != nodes[a].i && nodes[next].i != nodes[a].i &&
                        nodes[p].i != nodes[b].i && nodes[next].i != nodes[b].i &&
                        intersects(p, next, a, b)
                    ) {
                        return true
                    }
                    p = next
                } while (p != a)
                return false
            }

            private fun locallyInside(a: Int, b: Int): Boolean {
                val node = nodes[a]
                return if (area(node.prev, a, node.next) < 0.0) {
                    area(a, b, node.next) >= 0.0 && area(a, node.prev, b) >= 0.0
                } else {
                    area(a, b, node.prev) < 0.0 || area(a, node.next, b) < 0.0
                }
            }

            private fun middleInside(a: Int, b: Int): Boolean {
                var p = a
                var inside = false
                val px = (nodes[a].x + nodes[b].x) / 2.0
                val py = (nodes[a].y + nodes[b].y) / 2.0
                do {
                    val node = nodes[p]
                    val next = nodes[node.next]
                    if ((node.y > py) != (next.y > py) && next.y != node.y &&
                        px < (next.x - node.x) * (py - node.y) / (next.y - node.y) + node.x
                    ) {
                        inside = !inside
                    }
                    p = node.next
                } while (p != a)
                return inside
            }

            private fun splitPolygon(a: Int, b: Int): Int {
                val a2 = nodes.size
                nodes.add(Node(nodes[a].i, nodes[a].x, nodes[a].y))
                val b2 = nodes.size
                nodes.add(Node(nodes[b].i, nodes[b].x, nodes[b].y))
                val an = nodes[a].next
                val bp = nodes[b].prev
                nodes[a].next = b
                nodes[b].prev = a
                nodes[a2].next = an
                nodes[an].prev = a2
                nodes[b2].next = a2
                nodes[a2].prev = b2
                nodes[bp].next = b2
                nodes[b2].prev = bp
                return b2
            }
        }
    }

    // endregion

    // region Pure polygon clipping, segment clipping, bend detection & carriageways

    fun clipRingsZ(rings: List<List<Point2D>>, minZ: Double, maxZ: Double): List<List<Point2D>> {
        val result = ArrayList<List<Point2D>>(rings.size)
        for (index in rings.indices) {
            val clipped = clipZ(rings[index], minZ, maxZ)
            if (clipped.size < 3 || abs(area(clipped)) < 0.01) {
                if (index == 0) return emptyList()
                continue
            }
            result.add(clipped)
        }
        return result
    }

    fun clipRingsX(rings: List<List<Point2D>>, minX: Double, maxX: Double): List<List<Point2D>> {
        val result = ArrayList<List<Point2D>>(rings.size)
        for (index in rings.indices) {
            val clipped = clipX(rings[index], minX, maxX)
            if (clipped.size < 3 || abs(area(clipped)) < 0.01) {
                if (index == 0) return emptyList()
                continue
            }
            result.add(clipped)
        }
        return result
    }

    fun clipRingsDiagonal(rings: List<List<Point2D>>, westX: Double, northZ: Double, side: Double): List<List<Point2D>> {
        val result = ArrayList<List<Point2D>>(rings.size)
        for (index in rings.indices) {
            val clipped = clipDiagonal(rings[index], westX, northZ, side)
            if (clipped.size < 3 || abs(area(clipped)) < 0.01) {
                if (index == 0) return emptyList()
                continue
            }
            result.add(clipped)
        }
        return result
    }

    fun clipZ(ring: List<Point2D>, minZ: Double, maxZ: Double): List<Point2D> {
        if (ring.isEmpty()) return emptyList()
        var rMin = Double.POSITIVE_INFINITY
        var rMax = Double.NEGATIVE_INFINITY
        for (p in ring) {
            if (p.z < rMin) rMin = p.z
            if (p.z > rMax) rMax = p.z
        }
        if (rMax <= minZ || rMin >= maxZ) return emptyList()
        if (rMin >= minZ && rMax <= maxZ) return ring
        var cur = ring
        if (rMin < minZ) {
            var prev = cur.lastOrNull() ?: return emptyList()
            val out = ArrayList<Point2D>(cur.size + 4)
            var prevSide = prev.z - minZ
            for (p in cur) {
                val s = p.z - minZ
                if ((s >= 0.0) != (prevSide >= 0.0)) {
                    val t = prevSide / (prevSide - s)
                    out.add(Point2D(prev.x + (p.x - prev.x) * t, minZ))
                }
                if (s >= 0.0) out.add(p)
                prev = p
                prevSide = s
            }
            cur = out
            if (cur.size < 3) return emptyList()
        }
        if (rMax > maxZ) {
            var prev = cur.lastOrNull() ?: return emptyList()
            val out = ArrayList<Point2D>(cur.size + 4)
            var prevSide = maxZ - prev.z
            for (p in cur) {
                val s = maxZ - p.z
                if ((s >= 0.0) != (prevSide >= 0.0)) {
                    val t = prevSide / (prevSide - s)
                    out.add(Point2D(prev.x + (p.x - prev.x) * t, maxZ))
                }
                if (s >= 0.0) out.add(p)
                prev = p
                prevSide = s
            }
            cur = out
        }
        return cur
    }

    fun clipX(ring: List<Point2D>, minX: Double, maxX: Double): List<Point2D> {
        if (ring.isEmpty()) return emptyList()
        var rMin = Double.POSITIVE_INFINITY
        var rMax = Double.NEGATIVE_INFINITY
        for (p in ring) {
            if (p.x < rMin) rMin = p.x
            if (p.x > rMax) rMax = p.x
        }
        if (rMax <= minX || rMin >= maxX) return emptyList()
        if (rMin >= minX && rMax <= maxX) return ring
        var cur = ring
        if (rMin < minX) {
            var prev = cur.lastOrNull() ?: return emptyList()
            val out = ArrayList<Point2D>(cur.size + 4)
            var prevSide = prev.x - minX
            for (p in cur) {
                val s = p.x - minX
                if ((s >= 0.0) != (prevSide >= 0.0)) {
                    val t = prevSide / (prevSide - s)
                    out.add(Point2D(minX, prev.z + (p.z - prev.z) * t))
                }
                if (s >= 0.0) out.add(p)
                prev = p
                prevSide = s
            }
            cur = out
            if (cur.size < 3) return emptyList()
        }
        if (rMax > maxX) {
            var prev = cur.lastOrNull() ?: return emptyList()
            val out = ArrayList<Point2D>(cur.size + 4)
            var prevSide = maxX - prev.x
            for (p in cur) {
                val s = maxX - p.x
                if ((s >= 0.0) != (prevSide >= 0.0)) {
                    val t = prevSide / (prevSide - s)
                    out.add(Point2D(maxX, prev.z + (p.z - prev.z) * t))
                }
                if (s >= 0.0) out.add(p)
                prev = p
                prevSide = s
            }
            cur = out
        }
        return cur
    }

    fun clipDiagonal(ring: List<Point2D>, westX: Double, northZ: Double, side: Double): List<Point2D> {
        var prev = ring.lastOrNull() ?: return emptyList()
        var allIn = true
        var allOut = true
        for (p in ring) {
            val s = side * ((p.z - northZ) - (p.x - westX))
            if (s < 0.0) allIn = false else allOut = false
            if (!allIn && !allOut) break
        }
        if (allIn) return ring
        if (allOut) return emptyList()
        val out = ArrayList<Point2D>(ring.size + 4)
        var prevSide = side * ((prev.z - northZ) - (prev.x - westX))
        for (p in ring) {
            val s = side * ((p.z - northZ) - (p.x - westX))
            if ((s >= 0.0) != (prevSide >= 0.0)) {
                val t = prevSide / (prevSide - s)
                out.add(Point2D(prev.x + (p.x - prev.x) * t, prev.z + (p.z - prev.z) * t))
            }
            if (s >= 0.0) out.add(p)
            prev = p
            prevSide = s
        }
        return out
    }

    fun isConvexQuad(q: List<Point2D>): Boolean {
        val p0 = q[0]
        val p1 = q[1]
        val p2 = q[2]
        val p3 = q[3]
        val c0 = (p1.x - p0.x) * (p2.z - p1.z) - (p1.z - p0.z) * (p2.x - p1.x)
        val c1 = (p2.x - p1.x) * (p3.z - p2.z) - (p2.z - p1.z) * (p3.x - p2.x)
        val c2 = (p3.x - p2.x) * (p0.z - p3.z) - (p3.z - p2.z) * (p0.x - p3.x)
        val c3 = (p0.x - p3.x) * (p1.z - p0.z) - (p0.z - p3.z) * (p1.x - p0.x)
        val pos = c0 > -1e-9 && c1 > -1e-9 && c2 > -1e-9 && c3 > -1e-9
        val neg = c0 < 1e-9 && c1 < 1e-9 && c2 < 1e-9 && c3 < 1e-9
        return pos || neg
    }

    fun clipRings(rings: List<List<Point2D>>, keeps: List<(Point2D) -> Double>): List<List<Point2D>> {
        val result = ArrayList<List<Point2D>>()
        for (index in rings.indices) {
            var clipped = rings[index]
            for (keep in keeps) {
                clipped = clip(clipped, keep)
                if (clipped.size < 3) break
            }
            if (clipped.size < 3 || abs(area(clipped)) < 0.01) {
                if (index == 0) return emptyList()
                continue
            }
            result.add(clipped)
        }
        return result
    }

    fun clip(ring: List<Point2D>, keep: (Point2D) -> Double): List<Point2D> {
        var previous = ring.lastOrNull() ?: return emptyList()
        val out = ArrayList<Point2D>(ring.size + 4)
        var previousSide = keep(previous)
        for (point in ring) {
            val side = keep(point)
            if ((side >= 0.0) != (previousSide >= 0.0)) {
                val t = previousSide / (previousSide - side)
                out.add(Point2D(previous.x + (point.x - previous.x) * t, previous.z + (point.z - previous.z) * t))
            }
            if (side >= 0.0) out.add(point)
            previous = point
            previousSide = side
        }
        return out
    }

    fun area(ring: List<Point2D>): Double {
        var previous = ring.lastOrNull() ?: return 0.0
        var sum = 0.0
        for (point in ring) {
            sum += previous.x * point.z - point.x * previous.z
            previous = point
        }
        return sum / 2.0
    }

    /** Exact port of `Map3DScene.Builder.clipSegment(_:_:to:)` (Liang-Barsky). */
    fun clipSegment(a: Point2D, b: Point2D, bounds: Bounds): Pair<Point2D, Point2D>? {
        var t0 = 0.0
        var t1 = 1.0
        val dx = b.x - a.x
        val dz = b.z - a.z
        val ps = doubleArrayOf(-dx, dx, -dz, dz)
        val qs = doubleArrayOf(a.x - bounds.minX, bounds.maxX - a.x, a.z - bounds.minZ, bounds.maxZ - a.z)
        for (i in 0 until 4) {
            val p = ps[i]
            val q = qs[i]
            if (p == 0.0) {
                if (q < 0.0) return null
                continue
            }
            val r = q / p
            if (p < 0.0) {
                if (r > t1) return null
                t0 = swiftMax(t0, r)
            } else {
                if (r < t0) return null
                t1 = swiftMin(t1, r)
            }
        }
        if (!(t0 < t1)) return null
        return Point2D(a.x + dx * t0, a.z + dz * t0) to Point2D(a.x + dx * t1, a.z + dz * t1)
    }

    /** Exact port of `Map3DScene.Builder.bends(_:)`. */
    fun bends(heights: List<Float>): Boolean =
        abs(heights[1] - (heights[0] + heights[2]) / 2f) > 0.01f

    /** Exact port of `Map3DScene.Builder.junctionKey(_:_:)`. */
    fun junctionKey(column: Int, row: Int): Long =
        (column.toLong() shl 32) xor (row.toLong() and 0xFFFF_FFFFL)

    /** Exact port of `Map3DScene.Builder.junctions(of:)`. */
    fun junctions(roads: List<Road>): Map<Long, List<Point2D>> {
        data class Entry(val point: Point2D, var count: Int)
        val counts = LinkedHashMap<Long, Entry>()
        for (road in roads) {
            val seen = LinkedHashSet<Long>()
            for (point in road.points) {
                val key = (swiftRoundedLong(point.x * 2.0) shl 32) xor (swiftRoundedLong(point.z * 2.0) and 0xFFFF_FFFFL)
                if (!seen.add(key)) continue
                val existing = counts[key]
                if (existing == null) {
                    counts[key] = Entry(point, 1)
                } else {
                    existing.count += 1
                }
            }
        }
        val squares = LinkedHashMap<Long, MutableList<Point2D>>()
        for (entry in counts.values) {
            if (entry.count >= 2) {
                val cellKey = junctionKey(swiftFloorInt(entry.point.x / 32.0), swiftFloorInt(entry.point.z / 32.0))
                squares.getOrPut(cellKey) { ArrayList() }.add(entry.point)
            }
        }
        return squares
    }

    /** Exact port of `Map3DScene.Builder.Carriageways`. */
    class Carriageways {
        data class Piece(val a: Point2D, val b: Point2D, val along: Point2D, val half: Double)

        val pieces: MutableMap<Long, MutableList<Piece>> = LinkedHashMap()

        fun gap(from: Point2D, along: Point2D, toward: Point2D, half: Double): Double? {
            var best: Double? = null
            val end = Point2D(from.x + toward.x * CARRIAGEWAY_FARTHEST, from.z + toward.z * CARRIAGEWAY_FARTHEST)
            val seen = LinkedHashSet<Long>()
            val steps = (CARRIAGEWAY_FARTHEST / 16.0).toInt()
            for (step in 0..steps) {
                val t = step.toDouble() * 16.0 / CARRIAGEWAY_FARTHEST
                val x = from.x + (end.x - from.x) * t
                val z = from.z + (end.z - from.z) * t
                for (dz in -1..1) {
                    for (dx in -1..1) {
                        val key = cell(x + dx.toDouble() * 32.0, z + dz.toDouble() * 32.0)
                        if (!seen.add(key)) continue
                        for (piece in pieces[key].orEmpty()) {
                            if (piece.along.x * along.x + piece.along.z * along.z >= -0.95) continue
                            val ex = piece.b.x - piece.a.x
                            val ez = piece.b.z - piece.a.z
                            val denominator = toward.x * ez - toward.z * ex
                            if (abs(denominator) <= 1e-9) continue
                            val wx = piece.a.x - from.x
                            val wz = piece.a.z - from.z
                            val distance = (wx * ez - wz * ex) / denominator
                            val share = (wx * toward.z - wz * toward.x) / denominator
                            if (share < 0.0 || share > 1.0 || distance < half + piece.half + CARRIAGEWAY_MEDIAN || distance > CARRIAGEWAY_FARTHEST) {
                                continue
                            }
                            best = if (best == null) distance else swiftMin(best, distance)
                        }
                    }
                }
            }
            return best
        }

        companion object {
            fun cell(x: Double, z: Double): Long =
                junctionKey(swiftFloorInt(x / 32.0), swiftFloorInt(z / 32.0))
        }
    }

    /** Exact port of `Map3DScene.Builder.carriageways(_:)`. */
    fun carriageways(roads: List<Road>): Carriageways {
        val ways = Carriageways()
        for (road in roads) {
            if (!road.oneway || road.isRamp || propRules(road.kind).none { it.prop == PropKind.LAMP }) continue
            for (i in 0 until road.points.size - 1) {
                val a = road.points[i]
                val b = road.points[i + 1]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = StrictMath.sqrt(dx * dx + dz * dz)
                if (length <= 0.01) continue
                val cells = ArrayList<Long>()
                val steps = (length / 16.0).toInt() + 1
                for (step in 0..steps) {
                    val t = swiftMin(1.0, step.toDouble() * 16.0 / length)
                    val cell = Carriageways.cell(a.x + dx * t, a.z + dz * t)
                    if (cell !in cells) cells.add(cell)
                }
                val piece = Carriageways.Piece(a, b, Point2D(dx / length, dz / length), road.kind.width(ramp = false).toDouble() / 2.0)
                for (cell in cells) {
                    ways.pieces.getOrPut(cell) { ArrayList() }.add(piece)
                }
            }
        }
        return ways
    }

    // endregion

    // region BaseMapState, Builder & scene hooks

    data class FlatMeshEmit(
        val key: ChunkKey,
        val sizing: Float?,
        val points: List<Point>,
        val triangles: List<Int>,
        val color: UInt,
        val water: Boolean,
        val roadMarking: Boolean,
        val hasNormals: Boolean,
    )

    data class PoolEmit(
        val key: ChunkKey,
        val size: Float,
        val centre: Point,
        val ring: List<Point>,
        val colour: UInt,
        val strength: Float,
    )

    /** The lit face under a street light's head (`addLampLens`): seen from below, glowing in [colour]. */
    data class LensEmit(val key: ChunkKey, val corners: List<Point>, val colour: UInt)

    data class RoadBedTop(val height: Float, val on: Point2D, val wayX: Double, val wayZ: Double)

    data class PropFreePlan(val holds: (Point) -> Boolean)

    class BaseMapState {
        val waterCells: MutableMap<ChunkKey, MutableList<List<List<Point2D>>>> = LinkedHashMap()
        val lakeCells: MutableMap<ChunkKey, MutableList<List<List<Point2D>>>> = LinkedHashMap()
        val lakeCoverage: MutableMap<ChunkKey, Double> = LinkedHashMap()
        val dockCells: MutableMap<ChunkKey, MutableList<List<List<Point2D>>>> = LinkedHashMap()
        val woodCells: MutableMap<ChunkKey, MutableList<List<List<Point2D>>>> = LinkedHashMap()
        val grassCells: MutableMap<ChunkKey, MutableList<List<List<Point2D>>>> = LinkedHashMap()
        /** Decision 2428: parks (excluding nature reserves) kept clear of procedural buildings. */
        val parkCells: MutableMap<ChunkKey, MutableList<List<List<Point2D>>>> = LinkedHashMap()
        val groundRoadLines: MutableList<Pair<List<Point>, RoadKind>> = ArrayList()
        val roadLines: MutableList<Pair<List<Point>, Float>> = ArrayList()
        val roadKinds: MutableList<Pair<RoadKind, Boolean>> = ArrayList()
        val roadDecks: MutableList<Boolean> = ArrayList()
    }

    interface GroundHooks {
        val roadBedIsEmpty: Boolean get() = true
        val roadBridgesIsEmpty: Boolean get() = true
        val roadGradeIsEmpty: Boolean get() = true
        val propModels: Map<PropKind, Int> get() = mapOf(PropKind.TREE to 1, PropKind.LAMP to 2, PropKind.POLE to 3)
        val finlandLampModel: Int? get() = null
        val finlandDoubleLampModel: Int? get() = null
        val japanPoleModels: Map<JapanPoleKind, Int> get() = emptyMap()
        val natureTreeModels: Map<NatureTreeSpecies, Int> get() = emptyMap()

        /** `Map3DLampLens.street` and `.japanesePole`, from the lamp models' glowing vertices ([LampLens.of]). */
        val streetLampLens: LampLens? get() = null
        val japanPoleLampLens: LampLens? get() = null
        val standsByTheTrack: Set<Int> get() = emptySet()
        val propFreePlans: List<PropFreePlan> get() = emptyList()

        fun drawnGround(x: Float, z: Float): Float = 0f

        /** `Map3DScene.Builder.sceneLatitude(atZ:)` (decision 2429); `null` on a blank map, for the region's usual latitude. */
        fun latitudeAtZ(z: Float): Double? = null
        fun groundNormal(x: Float, z: Float): Point = Point(0f, 1f, 0f)
        fun roadBedLevel(at: Point2D, alongX: Double, alongZ: Double, onDeck: Boolean): Float? = null
        fun roadBedTops(at: Point2D, onDeck: Boolean): List<RoadBedTop> = emptyList()
        fun bedCuts(from: Point2D, to: Point2D, alongX: Double, alongZ: Double, onDeck: Boolean): List<Double> = emptyList()
        fun nearRaisedRoad(from: Point2D, to: Point2D): Boolean = false
        fun roadRise(at: Point2D, alongX: Double, alongZ: Double, onDeck: Boolean, level: Int? = null): RoadRise = RoadRise(0f, false)
        fun bridgesTrench(from: Point2D, to: Point2D): Boolean = false
        fun underHigherDeck(at: Point2D, alongX: Double, alongZ: Double, rise: Float): Boolean = false
        fun outsideTrenches(
            points: List<Point>,
            triangles: List<Int>,
            lift: Float,
            roadCuts: Boolean = true,
            roadBedCuts: Boolean = true,
            level: Boolean = false,
        ): Pair<List<Point>, List<Int>> = points to triangles

        fun furnitureFoot(at: Point2D, onDeck: Boolean): Point? =
            Point(at.x.toFloat(), drawnGround(at.x.toFloat(), at.z.toFloat()), at.z.toFloat())

        fun centreLinePieces(roads: List<Road>, number: Int): List<List<Point2D>> = listOf(roads[number].points)

        /** A one-way road's lane lines: `Map3DRoadMarkingsEngine.laneLines` with the road's region and kind (decision 2313). */
        fun laneLineDashes(roads: List<Road>, number: Int): List<List<Point2D>> = emptyList()
        fun prepareRoadBedAndBridges(map: BaseMap) {}
        fun onRoadBridges(roads: List<Road>) {}
        fun onRoadBedWalls(roads: List<Road>) {}
        fun onRoadTunnels(tunnelEnds: List<TunnelEnd>, areas: List<Area>) {}
        fun onRoadMarkings(roads: List<Road>) {}
        fun onStreetStops(roads: List<Road>) {}
        fun onStreetNameSigns(roads: List<Road>) {}
        fun onStreetLife(road: Road) {}
    }

    /** Stateful builder matching `Map3DScene.Builder`'s `Map3DRealGround.swift` methods 1:1. */
    class Builder(
        val originX: Double = 0.0,
        val originY: Double = 0.0,
        val streets: StreetRegion = StreetRegion.TAIWAN,
        val snow: Boolean = false,
        val hooks: GroundHooks = object : GroundHooks {},
    ) {
        val state: BaseMapState = BaseMapState()
        val meshes: MutableList<FlatMeshEmit> = ArrayList()
        val props: MutableMap<ChunkKey, MutableList<PropInstance>> = LinkedHashMap()
        val pools: MutableList<PoolEmit> = ArrayList()
        val lenses: MutableList<LensEmit> = ArrayList()
        var sizing: Float? = null

        fun key(of: Point): ChunkKey = ChunkKey(
            column = swiftFloorInt((of.x / CHUNK_SIZE).toDouble()),
            row = swiftFloorInt((of.z / CHUNK_SIZE).toDouble()),
        )

        /** Mirrors `Map3DMesh.addFlat`: filters degenerate triangles and ensures upward (+Y) winding. */
        private fun emitFlat(
            key: ChunkKey,
            sizing: Float?,
            points: List<Point>,
            triangles: List<Int>,
            color: UInt,
            water: Boolean,
            roadMarking: Boolean,
            hasNormals: Boolean,
        ) {
            val kept = ArrayList<Int>(triangles.size)
            var idx = 0
            while (idx + 2 < triangles.size) {
                val i0 = triangles[idx]
                var i1 = triangles[idx + 1]
                var i2 = triangles[idx + 2]
                idx += 3
                val a = points[i0]
                val b = points[i1]
                val c = points[i2]
                val normal = (b - a).cross(c - a).normalized ?: continue
                if (normal.y < 0f) {
                    val tmp = i1
                    i1 = i2
                    i2 = tmp
                }
                kept.add(i0)
                kept.add(i1)
                kept.add(i2)
            }
            if (kept.isNotEmpty()) {
                meshes.add(
                    FlatMeshEmit(
                        key = key,
                        sizing = sizing,
                        points = points,
                        triangles = kept,
                        color = color,
                        water = water,
                        roadMarking = roadMarking,
                        hasNormals = hasNormals,
                    ),
                )
            }
        }

        /** Exact port of `Map3DScene.Builder.gridLine(_:origin:)`. */
        fun gridLine(index: Int, origin: Double): Double =
            (index.toDouble() * CELL_LENGTH - origin) / METRE

        /** Exact port of `Map3DScene.Builder.gridCell(_:origin:)`. */
        fun gridCell(value: Double, origin: Double): Int =
            swiftFloorInt((origin + value * METRE) / CELL_LENGTH)

        /** Exact port of `Map3DScene.Builder.addBaseMap(_:)`. */
        fun addBaseMap(map: BaseMap): TakenGround {
            val taken = TakenGround()
            hooks.prepareRoadBedAndBridges(map)
            for (area in map.areas) {
                if (area.cover == Cover.WATER && !area.isSea) {
                    for (i in 1 until area.rings.size) {
                        val island = area.rings[i]
                        if (island.size >= 3) {
                            addArea(Area(ISLAND_COVER, listOf(island), area.bounds), drawnLift = ISLAND_LIFT, taken = taken.whole)
                        }
                    }
                }
            }
            for (cover in Cover.entries) {
                for (area in map.areas) {
                    if (area.cover == cover) {
                        addArea(area, drawnLift = null, taken = taken.whole)
                    }
                }
            }
            for (waterway in map.waterways) {
                addStrip(
                    points = waterway.points,
                    bounds = waterway.bounds,
                    width = waterway.kind.width,
                    lift = lift(Cover.WATER) - WATERWAY_SINK,
                    color = COLOR_WATER,
                    water = true,
                    taken = taken.whole,
                )
            }
            addRoads(map.roads, taken = taken.byRoads)
            sizing = FAR_DETAIL_BRIDGE_STRUCTURE
            hooks.onRoadBridges(map.roads)
            hooks.onRoadBedWalls(map.roads)
            sizing = null
            hooks.onRoadTunnels(map.tunnelEnds, map.areas)
            taken.byRoads.removeAll(taken.whole)
            return taken
        }

        /** Exact port of `Map3DScene.Builder.roadPieces(near:)`. */
        fun roadPieces(near: Set<ChunkKey>): Map<ChunkKey, List<RoadPiece>> {
            val pieces = LinkedHashMap<ChunkKey, MutableList<RoadPiece>>()
            if (near.isEmpty()) return pieces
            for ((points, half) in state.roadLines) {
                for (i in 0 until points.size - 1) {
                    val a = points[i]
                    val b = points[i + 1]
                    val reach = half.toDouble() + 1.0
                    val west = gridCell(swiftMin(a.x.toDouble(), b.x.toDouble()) - reach, originX)
                    val east = gridCell(swiftMax(a.x.toDouble(), b.x.toDouble()) + reach, originX)
                    val north = gridCell(swiftMin(a.z.toDouble(), b.z.toDouble()) - reach, originY)
                    val south = gridCell(swiftMax(a.z.toDouble(), b.z.toDouble()) + reach, originY)
                    for (row in north..south) {
                        for (column in west..east) {
                            val cellKey = ChunkKey(column, row)
                            if (cellKey in near) {
                                pieces.getOrPut(cellKey) { ArrayList() }.add(RoadPiece(a, b, half))
                            }
                        }
                    }
                }
            }
            return pieces
        }

        /** Exact port of `Map3DScene.Builder.roomBesideRoads(column:row:side:in:)`. */
        fun roomBesideRoads(column: Int, row: Int, side: Int, pieces: List<RoadPiece>): RoomResult? {
            val size = (CELL_LENGTH / METRE).toInt()
            val west = gridLine(column, originX).toFloat()
            val north = gridLine(row, originY).toFloat()
            val clear = BooleanArray(size * size) { true }
            for (j in 0 until size) {
                for (i in 0 until size) {
                    if (i == 0 || j == 0 || i == size - 1 || j == size - 1) {
                        clear[j * size + i] = false
                    }
                }
            }
            for (piece in pieces) {
                val reach = piece.half + 0.5f + 0.71f
                val lowI = maxOf(0, swiftFloorInt((swiftMin(piece.a.x, piece.b.x) - reach - west).toDouble()))
                val highI = minOf(size - 1, swiftFloorInt((swiftMax(piece.a.x, piece.b.x) + reach - west).toDouble()))
                val lowJ = maxOf(0, swiftFloorInt((swiftMin(piece.a.z, piece.b.z) - reach - north).toDouble()))
                val highJ = minOf(size - 1, swiftFloorInt((swiftMax(piece.a.z, piece.b.z) + reach - north).toDouble()))
                if (lowI > highI || lowJ > highJ) continue
                val dx = piece.b.x - piece.a.x
                val dz = piece.b.z - piece.a.z
                val length2 = dx * dx + dz * dz
                val reach2 = reach * reach
                for (j in lowJ..highJ) {
                    for (i in lowI..highI) {
                        if (!clear[j * size + i]) continue
                        val px = west + i.toFloat() + 0.5f - piece.a.x
                        val pz = north + j.toFloat() + 0.5f - piece.a.z
                        val t = if (length2 > 0f) swiftMin(swiftMax((px * dx + pz * dz) / length2, 0f), 1f) else 0f
                        val ox = px - dx * t
                        val oz = pz - dz * t
                        if (ox * ox + oz * oz < reach2) clear[j * size + i] = false
                    }
                }
            }
            val biggest = IntArray(size * size)
            var most = 0
            for (j in 0 until size) {
                for (i in 0 until size) {
                    if (!clear[j * size + i]) continue
                    val n = if (i == 0 || j == 0) {
                        1
                    } else {
                        1 + minOf(biggest[j * size + i - 1], biggest[(j - 1) * size + i], biggest[(j - 1) * size + i - 1])
                    }
                    biggest[j * size + i] = n
                    if (n > most) most = n
                }
            }
            val wanted = minOf(most, side)
            if (wanted < SMALLEST_LOT) return null
            var bestI = -1
            var bestJ = -1
            var bestOff = Int.MAX_VALUE
            for (j in 0 until size) {
                for (i in 0 until size) {
                    if (biggest[j * size + i] < wanted) continue
                    val ox = 2 * i + 2 - wanted - size
                    val oz = 2 * j + 2 - wanted - size
                    val off = ox * ox + oz * oz
                    if (bestI < 0 || off < bestOff) {
                        bestI = i
                        bestJ = j
                        bestOff = off
                    }
                }
            }
            if (bestI < 0) return null
            val middleX = west.toDouble() + (bestI + 1).toDouble() - wanted.toDouble() / 2.0
            val middleZ = north.toDouble() + (bestJ + 1).toDouble() - wanted.toDouble() / 2.0
            return RoomResult(originX + middleX * METRE, originY + middleZ * METRE, wanted)
        }

        /** Exact port of `Map3DScene.Builder.addRoads(_:taking:)`. */
        fun addRoads(roads: List<Road>, taken: MutableSet<ChunkKey>) {
            for (road in roads) {
                val pts = road.points.map { Point(it.x.toFloat(), 0f, it.z.toFloat()) }
                state.roadLines.add(pts to (road.kind.width(ramp = road.isRamp) / 2f + sidewalk(road.kind)))
                state.roadKinds.add(road.kind to road.isRamp)
                state.roadDecks.add(road.bridgeLevel > 0)
                if (road.bridgeLevel == 0 && !road.isRamp && road.kind != RoadKind.MOTORWAY) {
                    state.groundRoadLines.add(pts to road.kind)
                }
            }
            sizing = FAR_DETAIL_SIDEWALKS
            for (road in roads) {
                if (sidewalk(road.kind) > 0f && !road.isRamp) {
                    addStrip(
                        points = road.points,
                        bounds = road.bounds,
                        width = road.kind.width(ramp = false) + 2f * sidewalk(road.kind),
                        lift = SIDEWALK_LIFT,
                        color = streets.sidewalk,
                        raised = true,
                        onDeck = road.bridgeLevel > 0,
                        deckLevel = road.bridgeLevel,
                        taken = taken,
                    )
                }
            }
            for (kind in RoadKind.entries) {
                val size = farDetailSize(kind)
                sizing = if (size.isFinite()) size else null
                for (road in roads) {
                    if (road.kind == kind) {
                        addStrip(
                            points = road.points,
                            bounds = road.bounds,
                            width = kind.width(ramp = road.isRamp),
                            lift = lift(kind),
                            color = roadColor(kind),
                            raised = true,
                            onDeck = road.bridgeLevel > 0,
                            deckLevel = road.bridgeLevel,
                            roadCuts = kind != RoadKind.MOTORWAY,
                            taken = taken,
                        )
                    }
                }
            }
            sizing = FAR_DETAIL_CENTRE_LINES
            val centreLine = if (streets.hasYellowCentreLines) COLOR_CENTRE_LINE else COLOR_PAINT
            for (number in roads.indices) {
                val road = roads[number]
                if (!hasCentreLine(road)) continue
                if (road.oneway) {
                    for (dash in hooks.laneLineDashes(roads, number)) {
                        addStrip(
                            points = dash,
                            bounds = road.bounds,
                            width = LANE_LINE_WIDTH.toFloat(),
                            lift = CENTRE_LINE_LIFT,
                            color = COLOR_PAINT,
                            roadMarking = true,
                            raised = true,
                            onDeck = road.bridgeLevel > 0,
                            deckLevel = road.bridgeLevel,
                            takesGround = false,
                            taken = taken,
                        )
                    }
                    continue
                }
                for (piece in hooks.centreLinePieces(roads, number)) {
                    addStrip(
                        points = piece,
                        bounds = road.bounds,
                        width = 0.3f,
                        lift = CENTRE_LINE_LIFT,
                        color = centreLine,
                        roadMarking = true,
                        raised = true,
                        onDeck = road.bridgeLevel > 0,
                        deckLevel = road.bridgeLevel,
                        takesGround = false,
                        taken = taken,
                    )
                }
            }
            sizing = FAR_DETAIL_ROAD_MARKINGS
            hooks.onRoadMarkings(roads)
            sizing = null
            addStreetProps(roads)
            hooks.onStreetStops(roads)
            hooks.onStreetNameSigns(roads)
            for (road in roads) {
                if (road.points.size >= 2) hooks.onStreetLife(road)
            }
        }

        /** Exact port of `Map3DScene.Builder.addArea(_:lift:taking:)`. */
        fun addArea(area: Area, drawnLift: Float? = null, taken: MutableSet<ChunkKey>) {
            val outer = area.rings.firstOrNull() ?: return
            if (outer.isEmpty()) return
            val bounds = area.bounds
            var outerMinX = outer[0].x
            var outerMaxX = outer[0].x
            var outerMinZ = outer[0].z
            var outerMaxZ = outer[0].z
            for (i in 1 until outer.size) {
                outerMinX = swiftMin(outerMinX, outer[i].x)
                outerMaxX = swiftMax(outerMaxX, outer[i].x)
                outerMinZ = swiftMin(outerMinZ, outer[i].z)
                outerMaxZ = swiftMax(outerMaxZ, outer[i].z)
            }
            val lowX = swiftMax(outerMinX, bounds.minX)
            val highX = swiftMin(outerMaxX, bounds.maxX)
            val lowZ = swiftMax(outerMinZ, bounds.minZ)
            val highZ = swiftMin(outerMaxZ, bounds.maxZ)
            if (!(lowX < highX && lowZ < highZ)) return

            val color = coverColor(area.cover)
            val liftVal = drawnLift ?: lift(area.cover)
            val cellArea = (CELL_LENGTH * CELL_LENGTH) / (METRE * METRE)
            val takes = area.cover == Cover.WATER || area.cover == Cover.PARK || area.cover == Cover.WOOD

            val corners = if (area.rings.size > 1) area.rings.flatten() else emptyList()
            val whole = if (area.rings.size > 1) Earcut.triangulate(area.rings) else emptyList()
            val byCell = LinkedHashMap<ChunkKey, MutableList<Int>>()
            var first = 0
            while (first < whole.size - 2) {
                val t0 = corners[whole[first]]
                val t1 = corners[whole[first + 1]]
                val t2 = corners[whole[first + 2]]
                val minX = swiftMin(swiftMin(t0.x, t1.x), t2.x)
                val maxX = swiftMax(swiftMax(t0.x, t1.x), t2.x)
                val minZ = swiftMin(swiftMin(t0.z, t1.z), t2.z)
                val maxZ = swiftMax(swiftMax(t0.z, t1.z), t2.z)
                if (maxX > lowX && minX < highX && maxZ > lowZ && minZ < highZ) {
                    val rowLo = gridCell(swiftMax(minZ, lowZ), originY)
                    val rowHi = gridCell(swiftMin(maxZ, highZ), originY)
                    val colLo = gridCell(swiftMax(minX, lowX), originX)
                    val colHi = gridCell(swiftMin(maxX, highX), originX)
                    for (row in rowLo..rowHi) {
                        for (column in colLo..colHi) {
                            byCell.getOrPut(ChunkKey(column, row)) { ArrayList() }.add(first)
                        }
                    }
                }
                first += 3
            }

            val rowStart = gridCell(lowZ, originY)
            val rowEnd = gridCell(highZ, originY)
            for (row in rowStart..rowEnd) {
                val top = swiftMax(gridLine(row, originY), bounds.minZ)
                val bottom = swiftMin(gridLine(row + 1, originY), bounds.maxZ)
                if (!(top < bottom)) continue
                val bandRings = clipRingsZ(area.rings, top, bottom)
                val bandOuter = bandRings.firstOrNull()
                if (bandOuter == null || bandOuter.isEmpty()) continue
                var bandMinX = Double.POSITIVE_INFINITY
                var bandMaxX = Double.NEGATIVE_INFINITY
                for (p in bandOuter) {
                    if (p.x < bandMinX) bandMinX = p.x
                    if (p.x > bandMaxX) bandMaxX = p.x
                }
                val colLowX = swiftMax(bandMinX, lowX)
                val colHighX = swiftMin(bandMaxX, highX)
                if (!(colLowX < colHighX)) continue
                val colStart = gridCell(colLowX, originX)
                val colEnd = gridCell(colHighX, originX)
                for (column in colStart..colEnd) {
                    val left = swiftMax(gridLine(column, originX), bounds.minX)
                    val right = swiftMin(gridLine(column + 1, originX), bounds.maxX)
                    if (!(left < right)) continue
                    val cellRings = clipRingsX(bandRings, left, right)
                    if (cellRings.firstOrNull().isNullOrEmpty()) continue
                    val westX = gridLine(column, originX)
                    val northZ = gridLine(row, originY)
                    var covered = 0.0
                    val chunkCell = ChunkKey(column, row)
                    val mine = byCell[chunkCell].orEmpty()
                    for (side in doubleArrayOf(1.0, -1.0)) {
                        val half = clipRingsDiagonal(cellRings, westX, northZ, side)
                        val outline = half.firstOrNull()
                        if (outline == null || outline.size < 3) continue
                        var points: MutableList<Point> = ArrayList()
                        var triangles: MutableList<Int> = ArrayList()
                        if (half.size == 1) {
                            val net = abs(area(outline))
                            if (net <= 0.5) continue
                            val tris: List<Int> = when {
                                outline.size == 3 -> listOf(0, 1, 2)
                                outline.size == 4 && isConvexQuad(outline) -> listOf(0, 1, 2, 0, 2, 3)
                                else -> Earcut.triangulate(listOf(outline))
                            }
                            if (tris.isEmpty()) continue
                            triangles = tris.toMutableList()
                            covered += net
                            for (p in outline) {
                                val x = p.x.toFloat()
                                val z = p.z.toFloat()
                                points.add(Point(x, hooks.drawnGround(x, z) + liftVal, z))
                            }
                        } else {
                            val pieces = ArrayList<List<Point2D>>()
                            var net = 0.0
                            for (triStart in mine) {
                                var piece = listOf(corners[whole[triStart]], corners[whole[triStart + 1]], corners[whole[triStart + 2]])
                                piece = clipZ(piece, top, bottom)
                                if (piece.size < 3) continue
                                piece = clipX(piece, left, right)
                                if (piece.size < 3) continue
                                piece = clipDiagonal(piece, westX, northZ, side)
                                if (piece.size < 3) continue
                                val size = abs(area(piece))
                                if (size <= 1e-4) continue
                                net += size
                                pieces.add(piece)
                            }
                            if (net <= 0.5) continue
                            covered += net
                            for (piece in pieces) {
                                val start = points.size
                                for (p in piece) {
                                    val x = p.x.toFloat()
                                    val z = p.z.toFloat()
                                    points.add(Point(x, hooks.drawnGround(x, z) + liftVal, z))
                                }
                                for (idx in 1 until piece.size - 1) {
                                    triangles.add(start)
                                    triangles.add(start + idx)
                                    triangles.add(start + idx + 1)
                                }
                            }
                        }
                        val cut = hooks.outsideTrenches(points, triangles, liftVal, roadCuts = true, roadBedCuts = area.cover != Cover.WATER)
                        points = cut.first.toMutableList()
                        triangles = cut.second.toMutableList()
                        if (triangles.isEmpty()) continue
                        val middle = Point(
                            ((westX + gridLine(column + 1, originX)) / 2.0).toFloat(),
                            0f,
                            ((northZ + gridLine(row + 1, originY)) / 2.0).toFloat(),
                        )
                        emitFlat(
                            key = key(middle),
                            sizing = sizing,
                            points = points,
                            triangles = triangles,
                            color = color,
                            water = area.cover == Cover.WATER,
                            roadMarking = false,
                            hasNormals = area.cover != Cover.WATER,
                        )
                    }
                    if (takes && covered > cellArea / 2.0) {
                        taken.add(chunkCell)
                    }
                    if (area.cover == Cover.WATER && covered > 0.0) {
                        state.waterCells.getOrPut(chunkCell) { ArrayList() }.add(cellRings)
                        if (area.isLake) {
                            state.lakeCells.getOrPut(chunkCell) { ArrayList() }.add(cellRings)
                            val prevCov = state.lakeCoverage[chunkCell] ?: 0.0
                            state.lakeCoverage[chunkCell] = swiftMin(cellArea, prevCov + covered)
                        } else if (area.isDock) {
                            state.dockCells.getOrPut(chunkCell) { ArrayList() }.add(cellRings)
                        }
                    }
                    if (area.cover == Cover.WOOD && covered > 0.0) {
                        state.woodCells.getOrPut(chunkCell) { ArrayList() }.add(cellRings)
                    }
                    if (area.cover == Cover.GRASS && covered > 0.0) {
                        state.grassCells.getOrPut(chunkCell) { ArrayList() }.add(cellRings)
                    }
                    if (area.cover == Cover.PARK && !area.isReserve && covered > 0.0) {
                        state.parkCells.getOrPut(chunkCell) { ArrayList() }.add(cellRings)
                    }
                }
            }
        }

        /** Exact port of `Map3DScene.Builder.addStrip(...)`. */
        fun addStrip(
            points: List<Point2D>,
            bounds: Bounds,
            width: Float,
            lift: Float,
            color: UInt,
            water: Boolean = false,
            roadMarking: Boolean = false,
            raised: Boolean = false,
            onDeck: Boolean = false,
            deckLevel: Int = 0,
            roadCuts: Boolean = true,
            takesGround: Boolean = true,
            taken: MutableSet<ChunkKey>,
        ) {
            if (points.size < 2) return
            val half = width.toDouble() / 2.0
            data class LaidSeg(
                val start: Point2D,
                val end: Point2D,
                val alongX: Double,
                val alongZ: Double,
                val length: Double,
                val fromFirst: Boolean,
                val toLast: Boolean,
            )
            fun same(a: Point2D, b: Point2D): Boolean = abs(a.x - b.x) < 1e-6 && abs(a.z - b.z) < 1e-6
            val laid = List(points.size - 1) { idx ->
                val clipped = clipSegment(points[idx], points[idx + 1], bounds) ?: return@List null
                val start = clipped.first
                val end = clipped.second
                val dx = end.x - start.x
                val dz = end.z - start.z
                val length = StrictMath.sqrt(dx * dx + dz * dz)
                if (length <= 0.01) return@List null
                LaidSeg(start, end, dx / length, dz / length, length, same(start, points[idx]), same(end, points[idx + 1]))
            }
            val joined = BooleanArray(points.size) { vertex ->
                if (vertex <= 0 || vertex >= points.size - 1) return@BooleanArray false
                val before = laid[vertex - 1] ?: return@BooleanArray false
                val after = laid[vertex] ?: return@BooleanArray false
                if (!before.toLast || !after.fromFirst) return@BooleanArray false
                before.alongX * after.alongX + before.alongZ * after.alongZ < JOINED_BEND
            }
            val bridged = BooleanArray(laid.size)
            for (index in 1 until points.size) {
                val segment = laid[index - 1] ?: continue
                val start = segment.start
                val end = segment.end
                val alongX = segment.alongX
                val alongZ = segment.alongZ
                val length = segment.length
                val back = if (joined[index - 1]) 0.0 else half
                val forth = if (joined[index]) 0.0 else half
                val first = Point2D(start.x - alongX * back, start.z - alongZ * back)
                val last = Point2D(end.x + alongX * forth, end.z + alongZ * forth)
                var cuts = splits(first, last)
                val bedded = raised && !hooks.roadBedIsEmpty
                if (bedded) {
                    val onBed = cuts.all { cut ->
                        hooks.roadBedLevel(
                            Point2D(first.x + (last.x - first.x) * cut, first.z + (last.z - first.z) * cut),
                            alongX,
                            alongZ,
                            onDeck,
                        ) != null
                    }
                    cuts = merged(if (onBed) listOf(0.0, 1.0) else cuts, hooks.bedCuts(first, last, alongX, alongZ, onDeck))
                }
                val lifted = raised && hooks.nearRaisedRoad(first, last)
                val queriedLevel: Int? = if (deckLevel > 0) deckLevel else null
                if (raised) {
                    cuts = merged(cuts, raisedCuts(first, last, points[index - 1], alongX, alongZ, onDeck, deckLevel))
                }
                val whole = length + back + forth
                fun nearEnd(pt: Point2D): Boolean =
                    raised && hooks.nearRaisedRoad(Point2D(pt.x - half, pt.z - half), Point2D(pt.x + half, pt.z + half))
                val capsFirst = index == 1 && segment.fromFirst && back > 0.0 && nearEnd(start)
                val capsLast = index == points.size - 1 && segment.toLast && forth > 0.0 && nearEnd(end)
                if (capsFirst) cuts = merged(cuts, listOf(back / whole))
                if (capsLast) cuts = merged(cuts, listOf(1.0 - forth / whole))
                data class Cap(val out: Float, val end: Float, val onBridge: Boolean)
                fun cap(pt: Point2D, outX: Double, outZ: Double): Cap {
                    val atEnd = hooks.roadRise(pt, alongX, alongZ, onDeck, queriedLevel)
                    val inward = swiftMin(half, length)
                    val behind = hooks.roadRise(Point2D(pt.x - outX * inward, pt.z - outZ * inward), alongX, alongZ, onDeck, queriedLevel).rise
                    val past = hooks.roadRise(Point2D(pt.x + outX * half, pt.z + outZ * half), alongX, alongZ, onDeck, queriedLevel).rise
                    val graded = atEnd.rise + (atEnd.rise - behind) * (half / inward).toFloat()
                    return Cap(swiftMin(graded, swiftMax(past, atEnd.rise)), atEnd.rise, atEnd.onBridge)
                }
                val firstCap = if (capsFirst) cap(start, -alongX, -alongZ) else null
                val lastCap = if (capsLast) cap(end, alongX, alongZ) else null
                fun rise(t: Double, p: Point2D): RoadRise {
                    if (firstCap != null && t * whole < back - 1e-9) {
                        val share = (t * whole / back).toFloat()
                        return RoadRise(firstCap.out + (firstCap.end - firstCap.out) * share, firstCap.onBridge)
                    }
                    if (lastCap != null && (1.0 - t) * whole < forth - 1e-9) {
                        val share = ((1.0 - t) * whole / forth).toFloat()
                        return RoadRise(lastCap.out + (lastCap.end - lastCap.out) * share, lastCap.onBridge)
                    }
                    return if (lifted) hooks.roadRise(p, alongX, alongZ, onDeck, queriedLevel) else RoadRise(0f, false)
                }
                val bridges = hooks.bridgesTrench(first, last)
                bridged[index - 1] = bridges
                for (step in 1 until cuts.size) {
                    val t0 = cuts[step - 1]
                    val t1 = cuts[step]
                    if (t1 - t0 <= 1e-6) continue
                    val a = Point2D(first.x + (last.x - first.x) * t0, first.z + (last.z - first.z) * t0)
                    val b = Point2D(first.x + (last.x - first.x) * t1, first.z + (last.z - first.z) * t1)
                    val riseA = rise(t0, a)
                    val riseB = rise(t1, b)
                    val leftX = alongZ
                    val leftZ = -alongX
                    val sideA = if (onDeck && lifted) uncovered(a, riseA.rise, alongX, alongZ, half) else UncoveredResult(half, half)
                    val sideB = if (onDeck && lifted) uncovered(b, riseB.rise, alongX, alongZ, half) else UncoveredResult(half, half)
                    if (sideA.left + sideA.right <= 0.05 && sideB.left + sideB.right <= 0.05) continue
                    val bedA = if (bedded) hooks.roadBedLevel(a, alongX, alongZ, onDeck) else null
                    val bedB = if (bedded) hooks.roadBedLevel(b, alongX, alongZ, onDeck) else null
                    fun cornerPoint(cx: Double, cz: Double, r: Float, bed: Float?): Point {
                        val fx = cx.toFloat()
                        val fz = cz.toFloat()
                        return Point(fx, (bed ?: hooks.drawnGround(fx, fz)) + lift + r, fz)
                    }
                    var corners = listOf(
                        cornerPoint(a.x + leftX * sideA.left, a.z + leftZ * sideA.left, riseA.rise, bedA),
                        cornerPoint(a.x - leftX * sideA.right, a.z - leftZ * sideA.right, riseA.rise, bedA),
                        cornerPoint(b.x - leftX * sideB.right, b.z - leftZ * sideB.right, riseB.rise, bedB),
                        cornerPoint(b.x + leftX * sideB.left, b.z + leftZ * sideB.left, riseB.rise, bedB),
                    )
                    var triangles = listOf(0, 1, 2, 0, 2, 3)
                    val middle = Point(((a.x + b.x) / 2.0).toFloat(), 0f, ((a.z + b.z) / 2.0).toFloat())
                    if (!bridges && !(riseA.onBridge && riseB.onBridge) && swiftMin(riseA.rise, riseB.rise) < 1f) {
                        val cut = hooks.outsideTrenches(corners, triangles, lift, roadCuts = roadCuts, roadBedCuts = false, level = bedA != null || bedB != null)
                        corners = cut.first
                        triangles = cut.second
                    }
                    emitFlat(
                        key = key(middle),
                        sizing = sizing,
                        points = corners,
                        triangles = triangles,
                        color = color,
                        water = water,
                        roadMarking = roadMarking,
                        hasNormals = false,
                    )
                    // Decision 2611: paint lies on a road that has taken its ground.
                    if (takesGround) take(a, b, half, taken)
                }
            }
            for (vertex in joined.indices) {
                if (!joined[vertex]) continue
                val before = laid[vertex - 1] ?: continue
                val after = laid[vertex] ?: continue
                addStripJoin(
                    joint = points[vertex],
                    beforeX = before.alongX,
                    beforeZ = before.alongZ,
                    afterX = after.alongX,
                    afterZ = after.alongZ,
                    half = half,
                    lift = lift,
                    color = color,
                    water = water,
                    roadMarking = roadMarking,
                    lifted = raised && hooks.nearRaisedRoad(points[vertex], points[vertex]),
                    onDeck = onDeck,
                    deckLevel = deckLevel,
                    bridges = bridged[vertex - 1] || bridged[vertex],
                    roadCuts = roadCuts,
                    bedded = raised && !hooks.roadBedIsEmpty,
                )
            }
        }

        /** Exact port of `Map3DScene.Builder.uncovered(_:rise:along:half:)`. */
        fun uncovered(p: Point2D, rise: Float, alongX: Double, alongZ: Double, half: Double): UncoveredResult {
            fun covered(offset: Double): Boolean =
                hooks.underHigherDeck(Point2D(p.x + alongZ * offset, p.z - alongX * offset), alongX, alongZ, rise)
            val left = covered(half)
            val right = covered(-half)
            if (!left && !right) return UncoveredResult(half, half)
            if (left && right) return if (covered(0.0)) UncoveredResult(0.0, 0.0) else UncoveredResult(half, half)
            val sign = if (left) 1.0 else -1.0
            var inside = -half
            var outside = half
            if (covered(-sign * half * 0.999)) return UncoveredResult(0.0, 0.0)
            for (iter in 0 until 7) {
                val middle = (inside + outside) / 2.0
                if (covered(sign * middle)) outside = middle else inside = middle
            }
            return if (left) UncoveredResult(inside, half) else UncoveredResult(half, inside)
        }

        /** Exact port of `Map3DScene.Builder.addStripJoin(...)`. */
        fun addStripJoin(
            joint: Point2D,
            beforeX: Double,
            beforeZ: Double,
            afterX: Double,
            afterZ: Double,
            half: Double,
            lift: Float,
            color: UInt,
            water: Boolean = false,
            roadMarking: Boolean = false,
            lifted: Boolean = false,
            onDeck: Boolean = false,
            deckLevel: Int = 0,
            bridges: Boolean = false,
            roadCuts: Boolean = true,
            bedded: Boolean = false,
        ) {
            val left1X = beforeZ
            val left1Z = -beforeX
            val left2X = afterZ
            val left2Z = -afterX
            val sign = if (left1X * afterX + left1Z * afterZ < 0.0) 1.0 else -1.0
            val n1X = left1X * sign
            val n1Z = left1Z * sign
            val n2X = left2X * sign
            val n2Z = left2Z * sign
            val o1 = Point2D(joint.x + n1X * half, joint.z + n1Z * half)
            val o2 = Point2D(joint.x + n2X * half, joint.z + n2Z * half)
            var outline = listOf(joint, o1, o2)
            val dot = beforeX * afterX + beforeZ * afterZ
            val cosHalf = StrictMath.sqrt((1.0 + dot) / 2.0)
            if (dot <= MITRED_BEND && cosHalf * MITRE_LIMIT >= 1.0) {
                val bx = n1X + n2X
                val bz = n1Z + n2Z
                val length = StrictMath.sqrt(bx * bx + bz * bz)
                val reach = half / cosHalf
                outline = listOf(joint, o1, Point2D(joint.x + bx / length * reach, joint.z + bz / length * reach), o2)
            }
            var rise1 = RoadRise(0f, false)
            var rise2 = rise1
            if (lifted) {
                val queriedLevel: Int? = if (deckLevel > 0) deckLevel else null
                rise1 = hooks.roadRise(joint, beforeX, beforeZ, onDeck, queriedLevel)
                rise2 = hooks.roadRise(joint, afterX, afterZ, onDeck, queriedLevel)
            }
            val dx = o2.x - o1.x
            val dz = o2.z - o1.z
            val span = dx * dx + dz * dz
            fun riseAt(p: Point2D): Float {
                if (span <= 1e-12 || abs(rise2.rise - rise1.rise) <= 1e-4f) return rise1.rise
                val share = swiftMin(swiftMax(((p.x - o1.x) * dx + (p.z - o1.z) * dz) / span, 0.0), 1.0)
                return rise1.rise + (rise2.rise - rise1.rise) * share.toFloat()
            }
            var minX = outline[0].x
            var maxX = outline[0].x
            var minZ = outline[0].z
            var maxZ = outline[0].z
            for (i in 1 until outline.size) {
                minX = swiftMin(minX, outline[i].x)
                maxX = swiftMax(maxX, outline[i].x)
                minZ = swiftMin(minZ, outline[i].z)
                maxZ = swiftMax(maxZ, outline[i].z)
            }
            var points: List<Point>
            var triangles: List<Int>
            val bed = if (bedded) hooks.roadBedLevel(joint, beforeX, beforeZ, onDeck) else null
            if (bed != null) {
                points = outline.map { Point(it.x.toFloat(), bed + lift + riseAt(it), it.z.toFloat()) }
                triangles = fan(outline.size)
            } else {
                val pts = ArrayList<Point>()
                val tris = ArrayList<Int>()
                for (row in gridCell(minZ, originY)..gridCell(maxZ, originY)) {
                    val top = gridLine(row, originY)
                    val bottom = gridLine(row + 1, originY)
                    for (column in gridCell(minX, originX)..gridCell(maxX, originX)) {
                        val westX = gridLine(column, originX)
                        val eastX = gridLine(column + 1, originX)
                        for (side in doubleArrayOf(1.0, -1.0)) {
                            var piece = outline
                            val keeps = listOf<(Point2D) -> Double>(
                                { it.z - top },
                                { bottom - it.z },
                                { it.x - westX },
                                { eastX - it.x },
                                { side * ((it.z - top) - (it.x - westX)) },
                            )
                            for (keep in keeps) {
                                piece = clip(piece, keep)
                                if (piece.size < 3) break
                            }
                            if (piece.size < 3 || abs(area(piece)) <= 1e-6) continue
                            val start = pts.size
                            for (p in piece) {
                                val fx = p.x.toFloat()
                                val fz = p.z.toFloat()
                                pts.add(Point(fx, hooks.drawnGround(fx, fz) + lift + riseAt(p), fz))
                            }
                            for (idx in 1 until piece.size - 1) {
                                tris.add(start)
                                tris.add(start + idx)
                                tris.add(start + idx + 1)
                            }
                        }
                    }
                }
                points = pts
                triangles = tris
            }
            if (triangles.isEmpty()) return
            if (!bridges && !(rise1.onBridge && rise2.onBridge) && swiftMin(rise1.rise, rise2.rise) < 1f) {
                val cut = hooks.outsideTrenches(points, triangles, lift, roadCuts = roadCuts, roadBedCuts = false, level = bed != null)
                points = cut.first
                triangles = cut.second
                if (triangles.isEmpty()) return
            }
            val roadSizing = sizing
            sizing = swiftMin(sizing ?: Float.POSITIVE_INFINITY, (2.0 * half).toFloat())
            emitFlat(
                key = key(Point(joint.x.toFloat(), 0f, joint.z.toFloat())),
                sizing = sizing,
                points = points,
                triangles = triangles,
                color = color,
                water = water,
                roadMarking = roadMarking,
                hasNormals = false,
            )
            sizing = roadSizing
        }

        /** Exact port of `Map3DScene.Builder.merged(_:_:)`. */
        fun merged(cuts: List<Double>, extra: List<Double>): List<Double> {
            if (extra.isEmpty()) return cuts
            val combined = ArrayList<Double>(cuts.size + extra.size)
            combined.addAll(cuts)
            combined.addAll(extra)
            combined.sort()
            val kept = ArrayList<Double>(combined.size)
            for (cut in combined) {
                if (kept.isEmpty() || cut - kept.last() > 1e-9) kept.add(cut)
            }
            return kept
        }

        /** Exact port of `Map3DScene.Builder.raisedCuts(from:to:anchor:along:onDeck:deckLevel:)`. */
        fun raisedCuts(
            first: Point2D,
            last: Point2D,
            anchor: Point2D,
            alongX: Double,
            alongZ: Double,
            onDeck: Boolean,
            deckLevel: Int = 0,
        ): List<Double> {
            if (hooks.roadBridgesIsEmpty && hooks.roadGradeIsEmpty) return emptyList()
            val queriedLevel: Int? = if (deckLevel > 0) deckLevel else null
            val step = RAISED_STEP
            val start = (first.x - anchor.x) * alongX + (first.z - anchor.z) * alongZ
            val end = (last.x - anchor.x) * alongX + (last.z - anchor.z) * alongZ
            if (end - start <= 1e-9) return emptyList()
            fun at(distance: Double): Point2D = Point2D(anchor.x + alongX * distance, anchor.z + alongZ * distance)
            val reach = BEND_SCALES.last().toDouble() * step
            if (!hooks.nearRaisedRoad(at(start - reach), at(end + reach))) return emptyList()
            val rises = LinkedHashMap<Int, Float>()
            fun rise(number: Int): Float {
                val known = rises[number]
                if (known != null) return known
                val found = hooks.roadRise(at(number.toDouble() * step), alongX, alongZ, onDeck, queriedLevel).rise
                rises[number] = found
                return found
            }
            val cuts = ArrayList<Double>()
            var number = swiftCeilDouble(start / step).toInt()
            while (number.toDouble() * step < end) {
                val current = number
                number += 1
                val distance = current.toDouble() * step
                if (distance <= start) continue
                val bent = BEND_SCALES.any { scale ->
                    current % scale == 0 && bends(listOf(rise(current - scale), rise(current), rise(current + scale)))
                }
                if (bent) cuts.add((distance - start) / (end - start))
                if (abs(rise(current) - rise(current - 1)) > LEAP_RISE) {
                    var low = distance - step
                    var high = distance
                    val below = rise(current - 1)
                    val above = rise(current)
                    while (high - low > LEAP_FOUND) {
                        val middle = (low + high) / 2.0
                        val found = hooks.roadRise(at(middle), alongX, alongZ, onDeck, queriedLevel).rise
                        if (abs(found - below) <= abs(found - above)) low = middle else high = middle
                    }
                    for (side in doubleArrayOf(low, high + LEAP_FOUND)) {
                        if (side > start && side < end) cuts.add((side - start) / (end - start))
                    }
                }
            }
            cuts.sort()
            return cuts
        }

        /** Exact port of `Map3DScene.Builder.splits(from:to:diagonals:)`. */
        fun splits(a: Point2D, b: Point2D, diagonals: Boolean = true): List<Double> {
            val cuts = ArrayList<Double>()
            cuts.add(0.0)
            cuts.add(1.0)
            val cell = CELL_LENGTH / METRE
            val ax = (originX / METRE) + a.x
            val az = (originY / METRE) + a.z
            val bx = (originX / METRE) + b.x
            val bz = (originY / METRE) + b.z
            fun crossings(from: Double, to: Double) {
                if (from == to) return
                val low = swiftCeilDouble(swiftMin(from, to) / cell)
                val high = swiftFloorDouble(swiftMax(from, to) / cell)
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
            val kept = ArrayList<Double>(filtered.size)
            for (cut in filtered) {
                if (kept.isEmpty() || cut - kept.last() > 1e-9) kept.add(cut)
            }
            return kept
        }

        /** Exact port of `Map3DScene.Builder.take(from:to:half:into:)`. */
        fun take(a: Point2D, b: Point2D, half: Double, taken: MutableSet<ChunkKey>) {
            val dx = b.x - a.x
            val dz = b.z - a.z
            val length = StrictMath.sqrt(dx * dx + dz * dz)
            val steps = maxOf(1, swiftCeilDouble(length / 4.0).toInt())
            val reach = LOT_REACH.toDouble() + half
            val cell = CELL_LENGTH / METRE
            for (step in 0..steps) {
                val t = step.toDouble() / steps.toDouble()
                val x = a.x + dx * t
                val z = a.z + dz * t
                val worldX = originX / METRE + x
                val worldZ = originY / METRE + z
                val column = swiftFloorInt(worldX / cell)
                val row = swiftFloorInt(worldZ / cell)
                for (dr in -1..1) {
                    for (dc in -1..1) {
                        val middleX = (column + dc + 0.5) * cell
                        val middleZ = (row + dr + 0.5) * cell
                        if (abs(worldX - middleX) < reach && abs(worldZ - middleZ) < reach) {
                            taken.add(ChunkKey(column + dc, row + dr))
                        }
                    }
                }
            }
        }

        /** Exact port of `Map3DScene.Builder.addLampPools()`. */
        fun addLampPools() {
            val lamps = LinkedHashSet<Int>()
            hooks.propModels[PropKind.LAMP]?.let { lamps.add(it) }
            hooks.finlandLampModel?.let { lamps.add(it) }
            val doubleModel = hooks.finlandDoubleLampModel
            val japanese = hooks.japanPoleModels[JapanPoleKind.POLE_LAMP]
            if (lamps.isEmpty() && doubleModel == null && japanese == null) return
            for (k in props.keys.sorted()) {
                for (instance in props[k].orEmpty()) {
                    if (instance.model in lamps) {
                        addLampPool(instance, LAMP_REACH)
                        addLampLens(instance, hooks.streetLampLens)
                    } else if (instance.model == japanese) {
                        addLampPool(instance, JAPAN_POLE_LAMP_REACH)
                        addLampLens(instance, hooks.japanPoleLampLens)
                    } else if (instance.model == doubleModel) {
                        addLampPool(instance, DOUBLE_LAMP_REACH)
                        addLampPool(instance, -DOUBLE_LAMP_REACH)
                    }
                }
            }
        }

        /** Exact port of `Map3DScene.Builder.addLampLens(_:_:)` (decision 2313): none for the warm white its model has. */
        private fun addLampLens(instance: PropInstance, lens: LampLens?) {
            val light = LampLight.of(instance)
            if (light == LampLight.WARM_LED || lens == null) return
            val t = instance.transform
            lenses.add(LensEmit(key(Point(t[12], t[13], t[14])), lens.corners(instance).asReversed(), light.head))
        }

        /** Exact port of `Map3DScene.Builder.addLampPool(_:reach:)`. */
        fun addLampPool(instance: PropInstance, reach: Float = LAMP_REACH) {
            val t = instance.transform
            val foot = Point(t[12], t[13], t[14])
            val left = Point(t[4], 0f, t[6]).normalized ?: return
            val under = foot + left * reach
            val ring = POOL_RING.map { under + it * LAMP_POOL_RADIUS }
            fun poolPoint(pt: Point): Point {
                val p = Point2D(pt.x.toDouble(), pt.z.toDouble())
                val tops = hooks.roadBedTops(p, onDeck = false)
                var bestHeight = Float.NEGATIVE_INFINITY
                var hasBest = false
                for (top in tops) {
                    val rise = hooks.roadRise(top.on, top.wayX, top.wayZ, onDeck = false).rise
                    if (rise < PROP_RISE) {
                        val total = top.height + rise
                        if (!hasBest || total > bestHeight) {
                            bestHeight = total
                            hasBest = true
                        }
                    }
                }
                if (hasBest) {
                    return Point(pt.x, bestHeight + SHADOW_LIFT, pt.z)
                }
                return Point(pt.x, hooks.drawnGround(pt.x, pt.z) + SHADOW_LIFT, pt.z)
            }
            val centre = poolPoint(under)
            val onGroundRing = ring.map(::poolPoint)
            pools.add(PoolEmit(key(foot), 4f * LAMP_POOL_RADIUS, centre, onGroundRing, LampLight.of(instance).colour, LAMP_POOL_STRENGTH))
        }

        /** Exact port of `Map3DScene.Builder.addStreetProps(_:)`. */
        fun addStreetProps(roads: List<Road>) {
            val junc = junctions(roads)
            fun nearJunction(x: Double, z: Double): Boolean {
                val column = swiftFloorInt(x / 32.0)
                val row = swiftFloorInt(z / 32.0)
                for (dr in -1..1) {
                    for (dc in -1..1) {
                        for (pt in junc[junctionKey(column + dc, row + dr)].orEmpty()) {
                            val dx = pt.x - x
                            val dz = pt.z - z
                            if (dx * dx + dz * dz < 81.0) return true
                        }
                    }
                }
                return false
            }
            val east = originX / METRE
            val south = originY / METRE
            val doubleLamp = hooks.finlandDoubleLampModel
            val ways = carriageways(roads)
            val divided = if (streets.hasFinnishFurniture && doubleLamp != null) doubleLamp to ways else null
            val inner = streets.trafficSide.toDouble()
            for (road in roads) {
                if (road.isRamp || road.points.size < 2) continue
                val rules = propRules(road.kind)
                if (rules.isEmpty()) continue
                val width = road.kind.width(ramp = false).toDouble()
                val start = road.points[0]
                val phase = map3DRandom(
                    swiftRoundedLong(start.x + east).toInt(),
                    swiftRoundedLong(start.z + south).toInt(),
                    salt = 70,
                ).toDouble()
                var travelled = 0.0
                for (index in 1 until road.points.size) {
                    val a = road.points[index - 1]
                    val b = road.points[index]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = StrictMath.sqrt(dx * dx + dz * dz)
                    if (length <= 0.01) {
                        travelled += length
                        continue
                    }
                    val alongX = dx / length
                    val alongZ = dz / length
                    val leftX = alongZ
                    val leftZ = -alongX
                    for (rule in rules) {
                        if (rule.prop == PropKind.POLE && !streets.hasUtilityPoles) continue
                        val first = phase * rule.spacing
                        var place = swiftCeilDouble((travelled - first) / rule.spacing) * rule.spacing + first
                        while (place < travelled + length) {
                            val currentPlace = place
                            place += rule.spacing
                            val t = currentPlace - travelled
                            val cx = a.x + alongX * t
                            val cz = a.z + alongZ * t
                            if (cx < road.bounds.minX || cx >= road.bounds.maxX || cz < road.bounds.minZ || cz >= road.bounds.maxZ) {
                                continue
                            }
                            val number = swiftRoundedLong(currentPlace / rule.spacing).toInt()
                            // Decision 2429: one species for a whole stretch of avenue, drawn at the middle of the
                            // road, or of the median, so both its sides draw the same.
                            var avenue = 0f
                            if (rule.prop == PropKind.TREE) {
                                var middleX = cx
                                var middleZ = cz
                                val gap = if (road.oneway) {
                                    ways.gap(Point2D(cx, cz), Point2D(alongX, alongZ), Point2D(leftX * inner, leftZ * inner), 0.0)
                                } else {
                                    null
                                }
                                if (gap != null) {
                                    middleX = cx + leftX * inner * gap / 2.0
                                    middleZ = cz + leftZ * inner * gap / 2.0
                                }
                                avenue = Map3DBiomeTreesEngine.streetAvenueRandom(
                                    middleX + east, middleZ + south, alongX, alongZ, road.kind.rawValue, road.name,
                                )
                            }
                            val sides = if (rule.bothSides) doubleArrayOf(1.0, -1.0) else doubleArrayOf(if (number % 2 == 0) 1.0 else -1.0)
                            for (side in sides) {
                                if (rule.prop == PropKind.LAMP && road.oneway && side == inner && divided != null) {
                                    val gap = divided.second.gap(
                                        Point2D(cx, cz),
                                        Point2D(alongX, alongZ),
                                        Point2D(leftX * side, leftZ * side),
                                        width / 2.0,
                                    )
                                    if (gap != null) {
                                        if (!(alongX > 0.0 || (alongX == 0.0 && alongZ > 0.0))) continue
                                        val x = cx + leftX * side * gap / 2.0
                                        val z = cz + leftZ * side * gap / 2.0
                                        val seedX = swiftRoundedLong((x + east) * 2.0).toInt()
                                        val seedZ = swiftRoundedLong((z + south) * 2.0).toInt()
                                        if (map3DRandom(seedX, seedZ, salt = 71) < 0.08f || nearJunction(x, z) ||
                                            hooks.roadRise(Point2D(cx, cz), alongX, alongZ, onDeck = road.bridgeLevel > 0).rise >= PROP_RISE
                                        ) {
                                            continue
                                        }
                                        val foot = hooks.furnitureFoot(Point2D(x, z), onDeck = road.bridgeLevel > 0) ?: continue
                                        props.getOrPut(key(foot)) { ArrayList() }.add(
                                            PropInstance.prop(
                                                divided.first,
                                                foot,
                                                Point(alongX.toFloat(), 0f, alongZ.toFloat()),
                                                1f,
                                                streets.lampLight(road.kind, seedX, seedZ).head,
                                            ),
                                        )
                                        continue
                                    }
                                }
                                val out = rule.offset(width) * side
                                val x = cx + leftX * out
                                val z = cz + leftZ * out
                                val seedX = swiftRoundedLong((x + east) * 2.0).toInt()
                                val seedZ = swiftRoundedLong((z + south) * 2.0).toInt()
                                val finnish = if (rule.prop == PropKind.LAMP && streets.hasFinnishFurniture) hooks.finlandLampModel else null
                                val japanese = if (rule.prop == PropKind.POLE && streets.hasJapaneseFurniture) {
                                    hooks.japanPoleModels[japanPole(map3DRandom(seedX, seedZ, salt = 74))]
                                } else {
                                    null
                                }
                                val threshold = if (rule.prop == PropKind.TREE) 0.18f else 0.08f
                                val model = finnish ?: japanese ?: hooks.propModels[rule.prop] ?: continue
                                if (map3DRandom(seedX, seedZ, salt = 71) < threshold || nearJunction(x, z)) continue
                                if (hooks.roadRise(Point2D(cx, cz), alongX, alongZ, onDeck = road.bridgeLevel > 0).rise >= PROP_RISE) continue
                                val foot = hooks.furnitureFoot(Point2D(x, z), onDeck = road.bridgeLevel > 0) ?: continue
                                val forward = if (side > 0.0) {
                                    Point((-alongX).toFloat(), 0f, (-alongZ).toFloat())
                                } else {
                                    Point(alongX.toFloat(), 0f, alongZ.toFloat())
                                }
                                var drawnModel = model
                                var scale = 1f
                                var tint = COLOR_PAINT
                                if (rule.prop == PropKind.LAMP || japanese != null) {
                                    tint = streets.lampLight(road.kind, seedX, seedZ).head
                                }
                                if (rule.prop == PropKind.TREE) {
                                    val sizeRandom = map3DRandom(seedX, seedZ, salt = 72)
                                    val sized = streets == StreetRegion.TAIWAN && !snow
                                    val latitude = hooks.latitudeAtZ(foot.z) ?: Map3DBiomeTreesEngine.defaultLatitude(streets)
                                    val species = streetTreeSpecies(streets, snow, avenue, latitude, foot.y)
                                    val speciesModel = if (species != null) hooks.natureTreeModels[species] else null
                                    if (speciesModel != null) {
                                        drawnModel = speciesModel
                                        scale = treeScale(sizeRandom, sized, otherwise = 0.85f + 0.30f * sizeRandom)
                                        tint = COLOR_NATURE_NEUTRAL_TINT
                                    } else {
                                        scale = treeScale(sizeRandom, sized, otherwise = 0.8f + 0.45f * sizeRandom)
                                        tint = pick(PROP_GREENS, map3DRandom(seedX, seedZ, salt = 73))
                                    }
                                }
                                props.getOrPut(key(foot)) { ArrayList() }.add(PropInstance.prop(drawnModel, foot, forward, scale, tint))
                            }
                        }
                    }
                    travelled += length
                }
            }
        }

        /** Exact port of `Map3DScene.Builder.removeProps(on:)`. */
        fun removeProps(cleared: Set<ChunkKey>) {
            if (cleared.isEmpty()) return
            for (k in props.keys.toList()) {
                val instances = props[k] ?: continue
                props[k] = instances.filterTo(ArrayList()) { instance ->
                    if (instance.model in hooks.standsByTheTrack) return@filterTo true
                    val x = instance.transform[12].toDouble()
                    val z = instance.transform[14].toDouble()
                    ChunkKey(gridCell(x, originX), gridCell(z, originY)) !in cleared
                }
            }
        }

        /** Exact port of `Map3DScene.Builder.removePropsOnLandmarks()`. */
        fun removePropsOnLandmarks() {
            val plans = hooks.propFreePlans
            if (plans.isEmpty()) return
            for (k in props.keys.toList()) {
                val instances = props[k] ?: continue
                props[k] = instances.filterTo(ArrayList()) { instance ->
                    val foot = Point(instance.transform[12], 0f, instance.transform[14])
                    plans.none { it.holds(foot) }
                }
            }
        }

        /** Exact port of `Map3DScene.Builder.isOverWater(_:)`. */
        fun isOverWater(p: Point): Boolean = isInside(p, state.waterCells)

        /** Exact port of `Map3DScene.Builder.isInside(_:_:)`. */
        fun isInside(p: Point, cells: Map<ChunkKey, List<List<List<Point2D>>>>): Boolean {
            val areas = cells[ChunkKey(gridCell(p.x.toDouble(), originX), gridCell(p.z.toDouble(), originY))] ?: return false
            val x = p.x.toDouble()
            val z = p.z.toDouble()
            for (rings in areas) {
                var inside = false
                for (ring in rings) {
                    if (ring.isEmpty()) continue
                    var j = ring.size - 1
                    for (i in ring.indices) {
                        val a = ring[i]
                        val b = ring[j]
                        if ((a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x) {
                            inside = !inside
                        }
                        j = i
                    }
                }
                if (inside) return true
            }
            return false
        }
    }

    // endregion
}
