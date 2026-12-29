package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrainBoardLOD.Point
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Decision 2376: a lit destination sign on a car, in the drawn model's own metres
 * (`AndroidScene3DPack`'s axes): x ahead, y up from the rail, z to the car's right.
 */
internal data class TrainBoardSign(
    val place: Place,
    /** The middle of its lit face. */
    val centre: Point,
    /** To the right of someone reading it, up along it, and out of it: [right] × [up] = [normal], each 1 long. */
    val right: Point,
    val up: Point,
    val normal: Point,
    val width: Float,
    val height: Float,
    /** How far its face stands off the mean plane of the glass, metres: a curved windscreen is this far behind it at the ends. */
    val depth: Float,
) {
    enum class Place { FRONT, LEFT, RIGHT }

    /** Top left, top right, bottom right, bottom left, as read. */
    val corners: List<Point>
        get() {
            val across = right * (width / 2)
            val rise = up * (height / 2)
            return listOf(centre - across + rise, centre + across + rise, centre + across - rise, centre - across - rise)
        }

    /**
     * Writes into [out] where something drawn about its own middle in its own plane goes on the car
     * (column-major 4 × 4), a unit of its x, y and z [x], [y] and [z] metres, [off] metres out of the sign's face.
     */
    fun write(out: FloatArray, x: Float, y: Float, z: Float = 1f, off: Float = 0f) {
        put(out, 0, right * x, 0f)
        put(out, 4, up * y, 0f)
        put(out, 8, normal * z, 0f)
        put(out, 12, centre + normal * off, 1f)
    }

    private fun put(out: FloatArray, at: Int, v: Point, w: Float) {
        out[at] = v.x
        out[at + 1] = v.y
        out[at + 2] = v.z
        out[at + 3] = w
    }
}

private operator fun Point.plus(o: Point) = Point(x + o.x, y + o.y, z + o.z)
private operator fun Point.minus(o: Point) = Point(x - o.x, y - o.y, z - o.z)
private operator fun Point.times(s: Float) = Point(x * s, y * s, z * s)
private fun Point.dot(o: Point) = x * o.x + y * o.y + z * o.z
private fun Point.cross(o: Point) = Point(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
private val Point.length get() = sqrt(dot(this))
private val Point.normalized: Point? get() = length.let { if (it > 1e-9f) this * (1 / it) else null }

/**
 * Decision 2376: where a car's signs sit, measured on the very mesh Android draws: across the top of
 * its windscreen, lying back as the glass does, and by a door at the top of the side windows. iOS's
 * `Map3DTrainBoardAnchors.swift` (decisions 2368 and 2375) step by step; change both together.
 *
 * It works in iOS's axes (x ahead, y left, z up) and turns the signs into the mesh's at the end.
 * Some tens of thousands of triangles are looked at: not on the main thread.
 */
internal object TrainBoardAnchors {
    private const val STRIP = 0.30f
    const val FRONT_WIDTH = 1.40f
    const val FRONT_HEIGHT = 0.22f
    private const val FRONT_SHARE = 0.70f
    const val SIDE_WIDTH = 0.90f
    const val SIDE_HEIGHT = 0.18f
    private const val FROM_DOOR = 0.30f
    private const val UNDER_TOP = 0.15f

    /** How far a sign's face is off what is behind it, metres. */
    const val STAND_OFF = 0.006f
    private const val CAB = 3.5f
    private const val UNEVEN = 0.08f
    private const val LOWEST = 0.65f
    private const val NARROWEST = 0.60f
    private const val ROOMY = 0.80f
    const val DEEPEST = 0.25f

    /** How far a front sign keeps from each lamp, in its own plane, metres (decision 2375). */
    const val FROM_LAMP = 0.03f

    /** A lamp's lens where it is drawn unlit, as the vertices have it (red lowest): iOS's `Map3DTrainLights.lensColours`. */
    val LENS_COLOURS: Set<Int> = listOf(0xFFF4D6, 0xB8B09A, 0xE0392C, 0x86221A, 0xFFE2A6)
        .map { (it shr 16 and 0xFF) or (it and 0xFF00) or (it and 0xFF shl 16) or (0xFF shl 24) }.toSet()

    /** The train sets that paint something else in a lens's colour (iOS's `Map3DTrainLights.ownLampSets`). */
    private val OWN_LAMPS = setOf("fukuokaKaizukaLine", "hanshin1000", "BLUE")

    /** Doors along a car ([from] to [to], x ahead); [side] 1 for its left wall, -1 its right, 0 both. */
    class Door(val from: Float, val to: Float, val isCrew: Boolean = false, val side: Int = 0)

    private val airportDoors = listOf(Door(-6.99f, -5.41f), Door(-0.79f, 0.79f), Door(5.41f, 6.99f))
    private val airportCabDoors = airportDoors + Door(7.79f, 8.47f, isCrew = true)

    /**
     * The doors of the trains in the APK, iOS's `Map3DTrainDoorTable.swift`. A downloaded
     * region's trains come without theirs, so theirs have a front sign alone.
     */
    val DOORS: Map<String, List<Door>> = mapOf(
        "tymetro_2000_cab" to airportCabDoors, "tymetro_2000_mid" to airportDoors,
        "tymetro_1000_cab" to airportCabDoors, "tymetro_1000_mid" to airportDoors,
        "emu3000_cab" to listOf(Door(-8.95f, -8.05f), Door(4.85f, 5.75f)),
        "emu3000_mid" to listOf(Door(-8.45f, -7.55f), Door(7.55f, 8.45f)),
    )

    /** The train sets with no sign on their front: the 700T, and what a locomotive hauls (iOS's `Map3DTrainBoardAnchors.rules`). */
    val NO_FRONT = setOf(
        "highSpeed", "E200CK", "E500CK", "R100CK", "R200CK", "BLUE", "MINGRI", "STAR", "SUMMER", "STEAM", "ALISHAN", "pushPull",
        "pushPullE1000", "finlandNight", "finlandNightSr3", "finlandIntercity", "finlandIntercitySr3",
    )

    /** Whether the train the mesh [name] is of (`set-<key>-<role>`, the APK's own otherwise) has a sign on its front. */
    fun hasFront(name: String): Boolean =
        setKey(name) !in NO_FRONT

    /** Whether a vertex of the mesh [name] is a lamp's, by its surface and its colour (iOS's `Map3DTrainLights.isLamp`). */
    fun isLamp(name: String, surface: Int, colour: Int): Boolean =
        surface == Map3DShaderContract.SURF_GLOWING || (colour in LENS_COLOURS && setKey(name) !in OWN_LAMPS)

    /** The train set a mesh `set-<key>-<role>` is of, near or far; `null` for the APK's own. */
    private fun setKey(name: String): String? =
        if (name.startsWith("set-")) name.substringAfter("set-").substringBeforeLast('-').removeSuffix("Far") else null

    /** The signs of the car [mesh]; [isCab] for one with a front. None where no clear place was found. */
    fun of(mesh: PackedMesh3D, isCab: Boolean, doors: List<Door> = DOORS[mesh.name].orEmpty()): List<TrainBoardSign> {
        val faces = faces(mesh)
        return listOfNotNull(
            if (isCab && hasFront(mesh.name)) front(faces, mesh.maxX) else null,
            side(faces, mesh, 1, doors),
            side(faces, mesh, -1, doors),
        )
    }

    // region Measuring, in iOS's axes

    private class Face(
        val a: Point, val b: Point, val c: Point,
        /** Twice its area long, the way it faces. */
        val weight: Point,
        val isWindow: Boolean,
        /** A window, or of a window's colour. */
        val isGlass: Boolean,
        val isLamp: Boolean,
    ) {
        val leastX = min(a.x, min(b.x, c.x))
        val mostX = max(a.x, max(b.x, c.x))
        val leastZ = min(a.z, min(b.z, c.z))
        val mostZ = max(a.z, max(b.z, c.z))
    }

    private fun faces(mesh: PackedMesh3D): List<Face> {
        val vertices = mesh.vertices.slice().order(ByteOrder.nativeOrder())
        val indices = mesh.indices.slice().order(ByteOrder.nativeOrder())
        val stride = Scene3DAsset.VERTEX_STRIDE_BYTES
        fun at(corner: Int) = indices.getInt(corner * 4) * stride
        fun point(at: Int) = Point(vertices.getFloat(at), -vertices.getFloat(at + 8), vertices.getFloat(at + 4))
        fun normal(at: Int): Point {
            val x = vertices.getShort(at + 12) / 32_767f
            val y = vertices.getShort(at + 14) / 32_767f
            val w = vertices.getShort(at + 18) / 32_767f
            // GameCoreC's `encodeTangentQuaternion` undone: the model's (x, y, z), then iOS's axes.
            return Point(2 * w * y, -(1 - 2 * (x * x + y * y)), -2 * w * x)
        }
        fun surface(at: Int) = vertices.get(at + 32).toInt() and 0xFF
        fun isWindow(at: Int) = surface(at).let { it == Map3DShaderContract.SURF_TRAIN_GLASS || it == Map3DShaderContract.SURF_TRAIN_GLASS_LIT }
        val glass = HashSet<Int>()
        for (corner in 0 until mesh.indexCount) at(corner).let { if (isWindow(it)) glass += vertices.getInt(it + 20) }
        val faces = ArrayList<Face>(mesh.indexCount / 3)
        for (first in 0..mesh.indexCount - 3 step 3) {
            val own = at(first)
            val a = point(own)
            val b = point(at(first + 1))
            val c = point(at(first + 2))
            val across = (b - a).cross(c - a)
            if (!(across.length > 1e-7f)) continue
            val facing = normal(own) + normal(at(first + 1)) + normal(at(first + 2))
            faces += Face(a, b, c, if (across.dot(facing) < 0) across * -1f else across, isWindow(own), vertices.getInt(own + 20) in glass, isLamp(mesh.name, surface(own), vertices.getInt(own + 20)))
        }
        return faces
    }

    /** The part of a polygon where [inside] is 0 or more. */
    private inline fun clipped(corners: List<Point>, inside: (Point) -> Float): List<Point> {
        val kept = ArrayList<Point>(corners.size + 1)
        for ((index, a) in corners.withIndex()) {
            val b = corners[(index + 1) % corners.size]
            val here = inside(a)
            val there = inside(b)
            if (here >= 0) kept += a
            if ((here >= 0) != (there >= 0)) kept += a + (b - a) * (here / (here - there))
        }
        return kept
    }

    private class Plane(val middle: Point, val normal: Point, val across: Float)

    /** The mean plane of [faces] between two heights, weighed by area, and their reach across; `null` with next to none there. */
    private fun plane(faces: List<Face>, low: Float, high: Float): Plane? {
        var area = 0f
        var middle = Point(0f, 0f, 0f)
        var normal = Point(0f, 0f, 0f)
        var least = Float.POSITIVE_INFINITY
        var most = Float.NEGATIVE_INFINITY
        for (face in faces) {
            val part = clipped(clipped(listOf(face.a, face.b, face.c)) { it.z - low }) { high - it.z }
            if (part.size < 3) continue
            for (index in 1 until part.size - 1) {
                val size = (part[index] - part[0]).cross(part[index + 1] - part[0]).length / 2
                area += size
                middle += (part[0] + part[index] + part[index + 1]) * (size / 3)
                normal += face.weight * (size / face.weight.length)
            }
            least = min(least, part.minOf { it.y })
            most = max(most, part.maxOf { it.y })
        }
        val facing = normal.normalized
        return if (area > 1e-4f && facing != null) Plane(middle * (1 / area), facing, most - least) else null
    }

    /** How far the car stands out of the plane through a sign's middle: [most] anywhere behind the sign, [usual] in the middle of 45 places. */
    private class Skin(val most: Float, val usual: Float)

    private fun skin(faces: List<Face>, middle: Point, right: Point, up: Point, normal: Point, width: Float, height: Float): Skin? {
        val near = ArrayList<List<Point>>()
        for (face in faces) {
            // Each corner by the sign's own axes: along, up, out.
            val own = listOf(face.a, face.b, face.c).map { corner -> (corner - middle).let { Point(it.dot(right), it.dot(up), it.dot(normal)) } }
            if (own.any { it.x <= width / 2 } && own.any { it.x >= -width / 2 } && own.any { it.y <= height / 2 } && own.any { it.y >= -height / 2 } &&
                own.any { it.z > -0.5f } && own.any { it.z < 1 }
            ) near += own
        }
        val found = ArrayList<Float>(45)
        for (row in 0 until 5) for (column in 0 until 9) {
            val x = width * (column / 8f - 0.5f)
            val y = height * (row / 4f - 0.5f)
            var out = Float.NEGATIVE_INFINITY
            for ((a, b, c) in near) {
                val turn = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
                if (!(abs(turn) > 1e-9f)) continue
                val u = ((x - a.x) * (c.y - a.y) - (c.x - a.x) * (y - a.y)) / turn
                val v = ((b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y)) / turn
                if (u >= -1e-4f && v >= -1e-4f && u + v <= 1 + 1e-4f) out = max(out, a.z + (b.z - a.z) * u + (c.z - a.z) * v)
            }
            if (out > -0.5f) found += out
        }
        if (found.size < 30) return null
        found.sort()
        var most = found.last()
        for (corners in near) {
            if (corners.none { it.z > most }) continue
            val part = clipped(clipped(clipped(clipped(corners) { width / 2 - it.x }) { it.x + width / 2 }) { height / 2 - it.y }) { it.y + height / 2 }
            for (corner in part) most = max(most, corner.z)
        }
        return Skin(most, found[found.size / 2])
    }

    /** Whether a front sign about [middle] would lie over one of [lamps], or nearer one than [FROM_LAMP]. */
    private fun covers(lamps: List<Face>, middle: Point, right: Point, up: Point, width: Float): Boolean {
        val across = width / 2 + FROM_LAMP
        val rise = FRONT_HEIGHT / 2 + FROM_LAMP
        return lamps.any { lamp ->
            val own = listOf(lamp.a, lamp.b, lamp.c).map { corner -> (corner - middle).let { Point(it.dot(right), it.dot(up), 0f) } }
            clipped(clipped(clipped(clipped(own) { across - it.x }) { it.x + across }) { rise - it.y }) { it.y + rise }.size >= 3
        }
    }

    private class Strip(val middle: Point, val normal: Point, val width: Float)

    /** The sign over the windscreen of a car whose nose is [nose] ahead: along its top, lower where that is too narrow or not clear. */
    private fun front(faces: List<Face>, nose: Float): TrainBoardSign? {
        val screen = faces.filter { it.isGlass && it.mostX >= nose - CAB && it.weight.x > 0.25f * it.weight.length }
        if (screen.isEmpty()) return null
        val top = screen.maxOf { it.mostZ }
        val low = screen.minOf { it.leastZ }
        val strips = (0..(LOWEST / 0.05f).roundToInt()).mapNotNull { step ->
            val high = top - 0.05f * step
            if (step != 0 && high - STRIP < low) return@mapNotNull null
            val plane = plane(screen, high - STRIP, high) ?: return@mapNotNull null
            val normal = Point(plane.normal.x, 0f, plane.normal.z).normalized ?: return@mapNotNull null
            Strip(Point(plane.middle.x, 0f, plane.middle.z), normal, min(FRONT_WIDTH, FRONT_SHARE * plane.across))
        }
        val ahead = faces.filter { it.mostX > nose - CAB - 2.5f }
        val lamps = ahead.filter { it.isLamp && it.weight.x > 0 }
        val right = Point(0f, 1f, 0f)
        for (share in floatArrayOf(1f, 0.75f, 0.5f)) for (strip in strips) {
            val width = strip.width * share
            if (width < (if (share == 1f) ROOMY else NARROWEST)) continue
            val up = strip.normal.cross(right)
            val skin = skin(ahead, strip.middle, right, up, strip.normal, width, FRONT_HEIGHT) ?: continue
            if (skin.most - skin.usual > UNEVEN || skin.most > DEEPEST || covers(lamps, strip.middle, right, up, width)) continue
            val centre = strip.middle + strip.normal * (skin.most + STAND_OFF)
            if (centre.x + abs(up.x) * FRONT_HEIGHT / 2 > nose + 0.02f) continue
            return sign(TrainBoardSign.Place.FRONT, centre, right, up, strip.normal, width, FRONT_HEIGHT, skin.most)
        }
        return null
    }

    /** The sign on the wall [out] (1 the left, -1 the right), by the door nearest the car's middle; `null` with no doors known, no window or no room. */
    private fun side(faces: List<Face>, mesh: PackedMesh3D, out: Int, doors: List<Door>): TrainBoardSign? {
        val here = doors.filter { it.side == 0 || it.side == out }
        val own = here.filter { !it.isCrew }.sortedBy { it.from }
        val nearest = own.indices.minByOrNull { abs(own[it].from + own[it].to) } ?: return null
        val door = own[nearest]
        val behind = if (nearest > 0) own[nearest - 1].to else mesh.minX
        val ahead = if (nearest + 1 < own.size) own[nearest + 1].from else mesh.maxX
        if (max(ahead - door.to, door.from - behind) < FROM_DOOR + SIDE_WIDTH) return null
        val x = if (ahead - door.to >= door.from - behind) door.to + FROM_DOOR + SIDE_WIDTH / 2 else door.from - FROM_DOOR - SIDE_WIDTH / 2
        fun away(face: Face) = max(face.leastX - x, x - face.mostX) - SIDE_WIDTH / 2
        val panes = faces.filter { face ->
            val middle = (face.a.x + face.b.x + face.c.x) / 3
            face.isWindow && face.weight.y * out > 0.5f * face.weight.length && here.none { middle in it.from..it.to }
        }
        // The nearest windows: a cab's side glass further along reaches another height.
        val nearestAway = max(0f, panes.minOfOrNull(::away) ?: return null)
        val windows = panes.filter { away(it) <= nearestAway + 0.5f }
        val z = windows.maxOf { it.mostZ } - UNDER_TOP
        val plane = plane(windows, z - SIDE_HEIGHT / 2, z + SIDE_HEIGHT / 2) ?: return null
        val normal = Point(0f, plane.normal.y, plane.normal.z).normalized ?: return null
        val right = Point(-out.toFloat(), 0f, 0f)
        val up = normal.cross(right)
        val middle = Point(x, plane.middle.y - (z - plane.middle.z) * normal.z / normal.y, z)
        val skin = skin(faces, middle, right, up, normal, SIDE_WIDTH, SIDE_HEIGHT) ?: return null
        if (skin.most > DEEPEST) return null
        val place = if (out == 1) TrainBoardSign.Place.LEFT else TrainBoardSign.Place.RIGHT
        return sign(place, middle + normal * (skin.most + STAND_OFF), right, up, normal, SIDE_WIDTH, SIDE_HEIGHT, skin.most)
    }

    private fun sign(place: TrainBoardSign.Place, centre: Point, right: Point, up: Point, normal: Point, width: Float, height: Float, most: Float): TrainBoardSign {
        fun drawn(p: Point) = Point(p.x, p.z, -p.y)
        return TrainBoardSign(place, drawn(centre), drawn(right), drawn(up), drawn(normal), width, height, max(0f, most) + STAND_OFF)
    }

    // endregion
}
