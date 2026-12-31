package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.atanh
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2357: the tallest landmarks seen past the built land, to 12 km, as
 * iOS's `Map3DSkylineBeacons` (which see): the same [catalog], the same air and
 * the same choice of what is drawn, held to the same numbers by
 * `Map3DSkylineBeaconsEngineTest`; change both together.
 *
 * The haze is worked out for each pixel, as iOS's shader does, by
 * `map3d_vertex_air.filamat` (decision 2371), which knows a landmark by its
 * vertices' alpha ([MARK]). Where that package cannot be read, each landmark
 * dissolves whole instead, by [haze], through the numbers made for the edge
 * of the land ([edge]).
 */
internal object Map3DSkylineBeaconsEngine {
    // region The landmarks

    /** How high over its floor a landmark must reach, in metres. */
    const val LEAST_HEIGHT = 120f

    /** The most of them, and of their triangles, in one frame past the built land. */
    const val MOST_ON_A_MAP = 18
    const val MOST_TRIANGLES = 16_000

    /** Before a landmark's name, its far model's in a regional pack (`AndroidScene3DRegionalPacks.skylinePrefix`). */
    const val MESH_PREFIX = "skyline-"

    /**
     * One landmark: its mesh's name in the packs, its map's folder, its middle, its top
     * over its floor, and its floor over the map's datum (metres), for where no land is built.
     */
    data class Beacon(val id: String, val map: String, val latitude: Double, val longitude: Double, val height: Float, val floor: Float)

    val catalog: List<Beacon> = listOf(
        Beacon("taipei101", "taiwan", 25.033946307135494, 121.56455513294843, height = 508f, floor = 9f),
        Beacon("kaohsiung85SkyTower", "taiwan", 22.611616109117193, 120.3001601108381, height = 378f, floor = 2f),
        Beacon("shinKongLifeTower", "taiwan", 25.04598631427511, 121.51531117744537, height = 244.15f, floor = 4f),
        Beacon("tw-landmark-chung-tai-chan-monastery", "taiwan", 24.00931769, 120.94442356, height = 137.16f, floor = 482f),
        Beacon("tw-landmark-heping-power-plant", "taiwan", 24.30619654, 121.7658898, height = 250f, floor = 10f),
        Beacon("tw-landmark-taichung-diamond-tower", "taiwan", 24.16128813895535, 120.63614550493072, height = 225f, floor = 74.3f),
        Beacon("international-commerce-centre", "hongkong", 22.303338, 114.1602056, height = 463.17f, floor = 29f),
        Beacon("hk-landmark-central-plaza", "hongkong", 22.2801147, 114.1735806, height = 374.5f, floor = 5f),
        Beacon("cheung-kong-center", "hongkong", 22.279541, 114.1605384, height = 284.94f, floor = 15.3f),
        Beacon("hsbc-main-building", "hongkong", 22.2802842, 114.1595382, height = 185.09f, floor = 10.1f),
        Beacon("hk-landmark-two-ifc", "hongkong", 22.2852974845, 114.1592803037, height = 415.55f, floor = 4.3f),
        Beacon("hk-landmark-the-center", "hongkong", 22.284675523607383, 114.15471804141286, height = 343.7f, floor = 6.6f),
        Beacon("hk-landmark-bank-of-china-tower", "hongkong", 22.2792528079, 114.1615687373, height = 364.12f, floor = 11.7f),
        Beacon("hk-landmark-nina-tower", "hongkong", 22.3683971475, 114.1127543035, height = 320.4f, floor = 5f),
        Beacon("fukuoka-tower", "fukuoka", 33.5933009, 130.351582, height = 234f, floor = 4.7f),
        Beacon("yamaguchi-kaikyo-yume-tower", "fukuoka", 33.9498014, 130.9297391, height = 153f, floor = 3f),
        Beacon("kansai-kyoto-tower", "kansai", 34.9875208, 135.7593251, height = 131f, floor = 28f),
        Beacon("kansai-abeno-harukas", "kansai", 34.6457438, 135.5144182, height = 300f, floor = 15.9f),
        Beacon("kansai-umeda-sky", "kansai", 34.705295, 135.4901388, height = 173f, floor = 0f),
        Beacon("jp-landmark-rinku-gate-tower", "kansai", 34.4112745, 135.2998453, height = 256.1f, floor = 4f),
        Beacon("jp-landmark-tokyo-skytree", "tokyo", 35.7100822, 139.8107342, height = 634f, floor = 0f),
        Beacon("jp-landmark-tokyo-tower", "tokyo", 35.65858846, 139.74546589, height = 330.9f, floor = 0f),
    )

    private val byId = catalog.associateBy { it.id }

    /** The one called [id], or `null` when it is not one of the layer's. */
    fun beacon(id: String): Beacon? = byId[id]

    // endregion
    // region How clearly one shows

    /** To this far from the eye the air takes nothing away, and how much farther leaves 1/e of it (metres). */
    const val CLEAR_TO = 1_500f
    const val AIR_SCALE = 7_250f

    /** Between these it fades out whole. */
    const val FADES_FROM = 11_000f
    const val FARTHEST = 12_000f

    /** Up to the first it is in the haze as all round it is, from the second on in the layer's own air. */
    const val OWN_AIR_FROM = 1_000f
    const val OWN_AIR_WHOLE = 2_500f

    /** Past this none is looked at, whatever the weather. */
    const val LOOKS_TO = 12_500f

    /** How steeply down a ray may look before the ground's haze has all of it. */
    const val MIST_SLOPE = 0.03f

    /** iOS's `Map3DWeather.rain` and `snow`: how near each brings the fog's end by day. */
    const val RAIN_FOG_FAR = 0.76f
    const val SNOW_FOG_FAR = 0.84f

    /**
     * Where the fog ends as a share of a clear day's (iOS `Map3DLighting.fogScale`): [share] of a day of
     * rain, or of snow where [isSnow]; a little under half as much at night ([daylight] 0).
     */
    fun fogFar(share: Float, isSnow: Boolean, daylight: Float): Float {
        val strength = share.coerceIn(0f, 1f) * (0.45f + 0.55f * daylight.coerceIn(0f, 1f))
        return 1f + ((if (isSnow) SNOW_FOG_FAR else RAIN_FOG_FAR) - 1f) * strength
    }

    /** How far one sees in the day's weather, as a share of a clear day's. */
    fun visibility(fogFar: Float): Float {
        if (!fogFar.isFinite()) return 1f
        val share = min(max(fogFar, 0.1f), 1f)
        return share * share
    }

    /** How much of a landmark [distance] metres from the eye the air leaves (1 whole, 0 none). */
    fun clarity(distance: Float, visibility: Float = 1f): Float {
        if (!distance.isFinite() || !visibility.isFinite() || visibility <= 0f) return 0f
        val seen = max(distance, 0f) / visibility
        return exp(-max(seen - CLEAR_TO, 0f) / AIR_SCALE) * (1f - smoothstep(FADES_FROM, FARTHEST, seen))
    }

    /** How much of that a ray of slope [rayY] keeps over the ground's haze. */
    fun overMist(rayY: Float): Float = if (!rayY.isFinite()) 0f else 1f - smoothstep(0f, MIST_SLOPE, -rayY)

    /** The fog on a point of a landmark (0–1): [land], what anything else there has, or the air's alone where that is less. */
    fun fog(land: Float, distance: Float, rayY: Float, visibility: Float = 1f): Float =
        inAir(land, distance, clarity(distance, visibility) * overMist(rayY))

    /** Whether any of a landmark [height] metres tall on [floor] may show from an eye [eyeHeight] up and [away] off. */
    fun shows(away: Float, eyeHeight: Float, floor: Float, height: Float, visibility: Float = 1f): Boolean {
        if (!away.isFinite() || !eyeHeight.isFinite() || !floor.isFinite() || !height.isFinite() || away > LOOKS_TO) return false
        val up = floor + height - eyeHeight
        val distance = max(sqrt(away * away + up * up), 1f)
        return clarity(distance, visibility) * overMist(up / distance) > 0.002f
    }

    // endregion
    // region Where one stands

    private const val EARTH_RADIUS = 6_378_137.0

    /** Metres east ([x]) and south ([z], as a scene's z grows). */
    data class Offset(val x: Double, val z: Double)

    /** How far a place is from another on a map whose scale is the first's. */
    fun offset(fromLatitude: Double, fromLongitude: Double, toLatitude: Double, toLongitude: Double): Offset {
        fun radians(degrees: Double) = degrees * PI / 180
        fun mercator(latitude: Double) = atanh(sin(radians(latitude.coerceIn(-85.0, 85.0))))
        val scale = EARTH_RADIUS * cos(radians(fromLatitude.coerceIn(-85.0, 85.0)))
        return Offset(radians(toLongitude - fromLongitude) * scale, (mercator(fromLatitude) - mercator(toLatitude)) * scale)
    }

    /** The compass bearing of an [offset], degrees from north, 0 up to 360; 0 for no way at all. */
    fun bearing(x: Double, z: Double): Double {
        if (!x.isFinite() || !z.isFinite() || (x == 0.0 && z == 0.0)) return 0.0
        val degrees = atan2(x, -z) * 180 / PI
        return if (degrees < 0) degrees + 360 else degrees
    }

    // endregion
    // region Which are drawn

    /** One standing in the scene, its middle at ([x], [z]). */
    data class Placed(
        val id: String, val x: Double, val z: Double, val floor: Float, val height: Float, val triangles: Int,
        /** Decision 2371: its walls' ([wallColour]), from which the mountains behind it stand off. */
        val colour: Map3DHorizonTriple = GREY,
    )

    /**
     * Which of [placed] are drawn past the built land, as places in it, the nearest first: those the camera may see
     * ([isInView]) and the weather lets show from the eye, that the land does not hold already ([isDrawn]), within
     * [MOST_ON_A_MAP] and [MOST_TRIANGLES].
     */
    fun drawn(
        placed: List<Placed>,
        eyeX: Double,
        eyeY: Double,
        eyeZ: Double,
        visibility: Float,
        isInView: (Placed) -> Boolean,
        isDrawn: (Placed) -> Boolean,
    ): List<Int> {
        if (placed.isEmpty() || !(visibility > 0f)) return emptyList()
        val near = placed.withIndex().mapNotNull { (index, one) ->
            val x = (one.x - eyeX).toFloat()
            val z = (one.z - eyeZ).toFloat()
            val away = sqrt(x * x + z * z)
            if (shows(away, eyeY.toFloat(), one.floor, one.height, visibility) && isInView(one) && !isDrawn(one)) index to away else null
        }.sortedWith(compareBy({ it.second }, { it.first }))
        var left = MOST_TRIANGLES
        return near.take(MOST_ON_A_MAP).mapNotNull { (index, _) ->
            val triangles = placed[index].triangles
            if (triangles > left) null else index.also { left -= triangles }
        }
    }

    /** Whether one may be before a camera looking ([lookX], [lookZ]) along the ground: only what is well behind is not. */
    fun isAhead(x: Double, z: Double, eyeX: Double, eyeZ: Double, lookX: Double, lookZ: Double): Boolean =
        (x - eyeX) * lookX + (z - eyeZ) * lookZ >= -BEHIND * sqrt(lookX * lookX + lookZ * lookZ)

    /** Wider than half of any landmark of the layer, metres. */
    private const val BEHIND = 200.0

    // endregion
    // region Android's own: a landmark's haze, whole

    /** What else fades the land there: the numbers the camera gives the material and Filament this frame. */
    data class Land(
        val middleX: Double, val middleZ: Double,
        /** [Map3DEdgeFade.reach]; 0 while there is no land. */
        val reach: Float,
        /** `horizonFade`'s x, y and z. */
        val horizonFrom: Float, val horizonTo: Float, val pitchBoost: Float,
        val fogMaxOpacity: Float,
    )

    /** How much of a point ([away] metres along the ground, [distance] from the eye, [up] over it) the land's own fades take. */
    fun landFog(land: Land, x: Double, z: Double, away: Float, distance: Float, up: Float, eyeY: Float): Float {
        val slope = up / max(distance, 1f)
        val horizon = smoothstep(land.horizonFrom, max(land.horizonTo, land.horizonFrom + 1f), away) *
            max(1f - smoothstep(0.06f, 0.30f, abs(slope)), land.pitchBoost.coerceIn(0f, 1f))
        val fromMiddle = max(abs(x - land.middleX), abs(z - land.middleZ)).toFloat()
        val edge = Map3DEdgeFade.amount(fromMiddle, land.reach, distance, slope)
        return 1f - (1f - horizon) * (1f - edge) * (1f - viewFog(eyeY, up, distance, land.fogMaxOpacity))
    }

    /**
     * Filament's fog (1.82.0, surface_fog.fs) on a point [up] metres over an eye [eyeY] metres up and
     * [distance] from it, thinner with height; the most it takes is [most]. `map3d_vertex.mat`'s `viewFog`.
     */
    fun viewFog(eyeY: Float, up: Float, distance: Float, most: Float): Float {
        val contract = Map3DShaderContract
        val fall = contract.FOG_HEIGHT_FALLOFF * up
        val atEye = -contract.FOG_HEIGHT_FALLOFF * (eyeY - contract.FOG_HEIGHT)
        var thick = contract.FOG_DENSITY * exp(atEye)
        // Decision 2371: thicker below the eye than at it, as the land's own; it was held level there.
        if (abs(fall) > 0.00125f) thick = (thick - contract.FOG_DENSITY * exp(atEye - fall)) / fall
        return min(1f - exp(-thick * max(distance - contract.FOG_DISTANCE, 0f)), most)
    }

    /**
     * How much of a landmark is the sky's (0–1), all of it alike: [fog] at the middle of its height, with
     * the share of its height the ground's haze leaves ([overMist]) in place of each point's own.
     */
    fun haze(one: Placed, land: Land, eyeX: Double, eyeY: Double, eyeZ: Double, visibility: Float): Float {
        val x = (one.x - eyeX).toFloat()
        val z = (one.z - eyeZ).toFloat()
        val away = sqrt(x * x + z * z)
        val up = one.floor + one.height / 2 - eyeY.toFloat()
        val distance = max(sqrt(away * away + up * up), 1f)
        var clear = 0f
        for (slice in 0 until SLICES) {
            clear += overMist((one.floor + one.height * (slice + 0.5f) / SLICES - eyeY.toFloat()) / distance)
        }
        return inAir(landFog(land, one.x, one.z, away, distance, up, eyeY.toFloat()), distance, clarity(distance, visibility) * clear / SLICES)
    }

    private const val SLICES = 16

    private fun inAir(land: Float, distance: Float, clear: Float): Float =
        land - max(land - (1f - clear), 0f) * smoothstep(OWN_AIR_FROM, OWN_AIR_WHOLE, distance)

    /** The material's `edgeFade`: the middle of a square ([x], [z]) and its [reach]; 0 for no fade. */
    data class Edge(val x: Float, val z: Float, val reach: Float)

    /**
     * The `edgeFade` that dissolves all of what stands at ([x], [z]) by [amount] into the sky's own colour, at any
     * hour: a square whose middle is so far off, that one landmark is all at one place in its fading fifth.
     */
    fun edge(amount: Float, x: Double, z: Double): Edge {
        val wanted = if (amount.isFinite()) amount.coerceIn(0f, 1f) else 1f
        if (wanted < 0.004f) return Edge(x.toFloat(), z.toFloat(), 0f)
        // Toward the origin, so no number grows past what a phone's 16 bits hold.
        val middle = if (x > 0) x - EDGE_AWAY else x + EDGE_AWAY
        // Where smoothstep is [wanted].
        val along = 0.5f - sin(asin(1f - 2f * wanted) / 3f)
        return Edge(middle.toFloat(), z.toFloat(), (EDGE_AWAY / (Map3DEdgeFade.START_SHARE + (1f - Map3DEdgeFade.START_SHARE) * along)).toFloat())
    }

    private const val EDGE_AWAY = 32_768.0

    // endregion
    // region A landmark's mesh

    /** The alpha of a landmark's vertices (254 of 255), as iOS's `Map3DSkylineBeacons.mark`: the shader's own air is for them. */
    const val MARK = 254

    /** Marks the vertices [run] of [mesh] draws, before it is uploaded. */
    fun mark(mesh: PackedMesh3D, run: Run = Run(0, mesh.indexCount)) {
        for (at in run.offset until run.offset + run.count) {
            val vertex = mesh.indices.getInt(at * Int.SIZE_BYTES)
            mesh.vertices.put(vertex * Scene3DAsset.VERTEX_STRIDE_BYTES + Scene3DAsset.VERTEX_ALPHA_AT, MARK.toByte())
        }
    }

    private val GREY = Map3DHorizonTriple(0.5, 0.5, 0.5)

    /** The colour of the walls [run] of [mesh] draws, 0–1; seen from the side, a face counts as large as it is upright. */
    fun wallColour(mesh: PackedMesh3D, run: Run = Run(0, mesh.indexCount)): Map3DHorizonTriple {
        fun base(at: Int) = mesh.indices.getInt(at * Int.SIZE_BYTES) * Scene3DAsset.VERTEX_STRIDE_BYTES
        fun place(base: Int, axis: Int) = mesh.vertices.getFloat(base + axis * Float.SIZE_BYTES).toDouble()
        val sum = DoubleArray(3)
        var whole = 0.0
        for (first in run.offset until run.offset + run.count - 2 step 3) {
            val a = base(first)
            val b = base(first + 1)
            val c = base(first + 2)
            fun u(axis: Int) = place(b, axis) - place(a, axis)
            fun v(axis: Int) = place(c, axis) - place(a, axis)
            val east = u(1) * v(2) - u(2) * v(1)
            val south = u(0) * v(1) - u(1) * v(0)
            val size = sqrt(east * east + south * south)
            if (!size.isFinite()) continue
            for (channel in 0..2) sum[channel] += (mesh.vertices.get(a + 20 + channel).toInt() and 0xFF) / 255.0 * size
            whole += size
        }
        return if (whole > 0) Map3DHorizonTriple(sum[0] / whole, sum[1] / whole, sum[2] / whole) else GREY
    }

    // endregion
    // region The bundled Taipei pack

    /** [count] indices from [offset] on. */
    data class Run(val offset: Int, val count: Int)

    /** One of the layer's in the bundled mesh: where its triangles are, and its box. */
    class BundledPart(val beacon: Beacon, val run: Run, val low: FloatArray, val high: FloatArray) {
        val placed get() = Placed(beacon.id, (low[0] + high[0]) / 2.0, (low[2] + high[2]) / 2.0, high[1] - beacon.height, beacon.height, run.count / 3)
    }

    /** The bundled landmarks' one mesh taken apart: the layer's, and the runs of all the rest. */
    class Bundled(val parts: List<BundledPart>, val rest: List<Run>)

    /**
     * Takes [mesh] apart by each vertex's landmark number (`meta` byte 1, 17 times its place in
     * [BUNDLED_TAIPEI_LANDMARKS]). Read before the mesh is uploaded.
     */
    fun bundled(mesh: PackedMesh3D): Bundled {
        val names = BUNDLED_TAIPEI_LANDMARKS.toList()
        fun numberOf(vertex: Int) = (mesh.vertices.get(vertex * Scene3DAsset.VERTEX_STRIDE_BYTES + 33).toInt() and 0xFF) / 17
        val parts = ArrayList<BundledPart>()
        val rest = ArrayList<Run>()
        var from = 0
        while (from < mesh.indexCount) {
            val number = numberOf(mesh.indices.getInt(from * Int.SIZE_BYTES))
            val low = FloatArray(3) { Float.POSITIVE_INFINITY }
            val high = FloatArray(3) { Float.NEGATIVE_INFINITY }
            var to = from
            while (to < mesh.indexCount) {
                val vertex = mesh.indices.getInt(to * Int.SIZE_BYTES)
                if (numberOf(vertex) != number) break
                for (axis in 0..2) {
                    val at = mesh.vertices.getFloat(vertex * Scene3DAsset.VERTEX_STRIDE_BYTES + axis * Float.SIZE_BYTES)
                    low[axis] = min(low[axis], at)
                    high[axis] = max(high[axis], at)
                }
                to++
            }
            val beacon = names.getOrNull(number)?.let(::beacon)
            val last = rest.lastOrNull()
            when {
                beacon != null -> parts += BundledPart(beacon, Run(from, to - from), low, high)
                last != null && last.offset + last.count == from -> rest[rest.lastIndex] = Run(last.offset, to - last.offset)
                else -> rest += Run(from, to - from)
            }
            from = to
        }
        return Bundled(parts, rest)
    }

    // endregion

    private fun smoothstep(lo: Float, hi: Float, x: Float): Float {
        val t = ((x - lo) / (hi - lo)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }
}
