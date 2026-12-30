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
    /** Decision 2387: whether its train's real signs show every colour (white letters), amber otherwise. */
    val isFullColour: Boolean = false,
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

    // Decision 2387: a side sign's place, iOS's constants of the same names.
    private const val BOX_DARKEST = 0.25f
    private const val BOX_CONTRAST = 0.20f
    private val BOX_WIDTHS = 0.30f..1.40f
    private val BOX_HEIGHTS = 0.08f..0.32f
    private const val BOX_ASPECT = 1.8f
    const val BOX_REACH = 3.0f
    private const val BOX_OVER = 0.45f
    private const val WALL_DEPTH = 0.25f
    private const val MAX_PROTRUDE = 0.019f
    private const val BOX_INSET_WIDTH = 0.04f
    private const val BOX_INSET_HEIGHT = 0.025f
    val SIDE_WIDTHS = 0.36f..1.20f
    val SIDE_HEIGHTS = 0.12f..0.24f
    private val OVER_SIZES = listOf(0.90f to 0.18f, 0.75f to 0.18f, 0.90f to 0.15f, 0.75f to 0.15f, 0.60f to 0.15f, 0.55f to 0.12f)
    private const val OVER_WINDOWS = 0.04f
    private const val DOOR_REACH = 2.5f
    private const val DOOR_STEP = 0.25f
    const val CLEARANCE = 0.03f
    private val PILLAR_WIDTHS = 0.45f..0.90f
    private const val FROM_WINDOW = 0.005f
    private const val UPRIGHT = 0.94f
    private const val DOWN_TILT = -0.017f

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

    /**
     * Decision 2387: the train sets with no sign on their front (iOS's `Map3DTrainBoardAnchors.noFront`, `hauled`
     * and the Finnish InterCity's locomotive end): the high-speed trains, the streamlined and sightseeing
     * expresses, the Disneyland Resort line's, and what a locomotive hauls.
     */
    val NO_FRONT = setOf(
        "highSpeed", "n700s", "n700a", "n700st", "series700", "shinkansen500", "kyushuN700", "kyushu800", "n700sKamome",
        "emu3000", "taroko", "puyuma", "EMU100",
        "jrWest271", "jrWest281", "nankai50000", "nankai12000", "kintetsu80000", "kyushu885", "kyushu883", "kyushu787", "kyushu783",
        "meitetsu2000", "kyushuAsoboy", "kyushuYufuinNoMori", "kyushuTamatebako", "kyushuKawasemiYamasemi",
        "mtrDisneylandLine",
        "E200CK", "E500CK", "R100CK", "R200CK", "BLUE", "MINGRI", "STAR", "SUMMER", "STEAM", "ALISHAN", "alishanEvi", "pushPull",
        "pushPullE1000", "finlandNight", "finlandNightSr3", "finlandIntercity", "finlandIntercitySr3",
    )

    /** Decision 2387: the train sets whose real signs are full-colour LEDs (iOS's `Map3DTrainBoardAnchors.fullColour`). */
    val FULL_COLOUR = setOf(
        "emu3000", "emu900", "highSpeed", "jrWest225", "jrWest323", "jrWest271", "shinkansen500", "n700a", "n700s", "kyushuN700",
        "n700sKamome", "kyushu305", "fukuokaAirportLine", "kyotoSubway20", "hankyu1000", "keihan13000", "keihan3000", "hanshin5700",
        "kintetsu80000", "kitaOsaka9000", "nankai50000",
    )

    /** The APK's own trains, by the set iOS draws them as. */
    private val APK_SETS = mapOf("emu3000" to "emu3000", "tymetro_1000" to "taoyuanAirport1000", "tymetro_2000" to "taoyuanAirport2000")

    /** Whether the train the mesh [name] is of (`set-<key>-<role>`, or the APK's own) has a sign on its front. */
    fun hasFront(name: String): Boolean =
        setKey(name) !in NO_FRONT

    /** Whether the signs of the train the mesh [name] is of show every colour; amber otherwise (decision 2387). */
    fun isFullColour(name: String): Boolean =
        setKey(name) in FULL_COLOUR

    /** Whether a vertex of the mesh [name] is a lamp's, by its surface and its colour (iOS's `Map3DTrainLights.isLamp`). */
    fun isLamp(name: String, surface: Int, colour: Int): Boolean =
        surface == Map3DShaderContract.SURF_GLOWING || (colour in LENS_COLOURS && setKey(name) !in OWN_LAMPS)

    /** How light a vertex colour (red in its lowest byte) is, 0 black to 1 white: iOS's `Map3DTrainBoardAnchors.light`. */
    fun light(colour: Int): Float =
        (0.299f * (colour and 0xFF).toFloat() + 0.587f * (colour shr 8 and 0xFF).toFloat() + 0.114f * (colour shr 16 and 0xFF).toFloat()) / 255

    /** The train set a mesh `set-<key>-<role>` is of, near or far, or the APK's own mesh's; `null` for another. */
    private fun setKey(name: String): String? =
        if (name.startsWith("set-")) name.substringAfter("set-").substringBeforeLast('-').removeSuffix("Far") else APK_SETS[name.substringBeforeLast('_')]

    /** The signs of the car [mesh]; [isCab] for one with a front. None where no clear place was found. */
    fun of(mesh: PackedMesh3D, isCab: Boolean, doors: List<Door> = DOORS[mesh.name].orEmpty()): List<TrainBoardSign> {
        val faces = faces(mesh)
        val isFullColour = isFullColour(mesh.name)
        return listOfNotNull(
            if (isCab && hasFront(mesh.name)) front(faces, mesh.maxX) else null,
            side(faces, mesh, 1, doors),
            side(faces, mesh, -1, doors),
        ).map { if (isFullColour) it.copy(isFullColour = true) else it }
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
        /** How light its colour is, 0 black to 1 white. */
        val light: Float,
    ) {
        val leastX = min(a.x, min(b.x, c.x))
        val mostX = max(a.x, max(b.x, c.x))
        val leastY = min(a.y, min(b.y, c.y))
        val mostY = max(a.y, max(b.y, c.y))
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
            val colour = vertices.getInt(own + 20)
            faces += Face(a, b, c, if (across.dot(facing) < 0) across * -1f else across, isWindow(own), colour in glass, isLamp(mesh.name, surface(own), colour), light(colour))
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

    /** Whether a sign about [middle] would lie over one of [lamps], or nearer one than [margin], looked at straight on. */
    private fun covers(lamps: List<Face>, middle: Point, right: Point, up: Point, width: Float, height: Float = FRONT_HEIGHT, margin: Float = FROM_LAMP): Boolean {
        val across = width / 2 + margin
        val rise = height / 2 + margin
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

    /**
     * Decision 2387: the sign on the wall [out] (1 the left, -1 the right), by a passenger door near the car's middle:
     * in the dark panel the model has for it, else on the wall over the windows, else between a door and the nearest
     * window. Never over a passenger window or a door; `null` with no doors known, no window or no clear place.
     * iOS's `side(of:_:doors:)` step by step.
     */
    private fun side(faces: List<Face>, mesh: PackedMesh3D, out: Int, doors: List<Door>): TrainBoardSign? {
        val here = doors.filter { it.side == 0 || it.side == out }.map { Span(it.from, it.to) }
        val own = doors.filter { !it.isCrew && (it.side == 0 || it.side == out) }.map { Span(it.from, it.to) }
        if (own.isEmpty() || !(mesh.minX < mesh.maxX)) return null
        val onSide = faces.filter { it.weight.y * out > 0.5f * it.weight.length && (it.a.y + it.b.y + it.c.y) / 3 * out > 0 }
        val panes = onSide.filter { face -> face.isWindow && here.none { (face.a.x + face.b.x + face.c.x) / 3 in it } }
        val sideY = panes.maxOfOrNull { (it.a.y + it.b.y + it.c.y) / 3 * out } ?: return null
        val wall = onSide.filter { (it.a.y + it.b.y + it.c.y) / 3 * out >= sideY - WALL_DEPTH }
        val side = Wall(out.toFloat(), faces, wall, panes, here, own, Span(mesh.minX, mesh.maxX))
        return side.inBox() ?: side.overWindows() ?: side.besideWindows()
    }

    /** The passenger windows of the wall [out] of [mesh] that are not a door's, each by its corners in iOS's axes (decision 2387). */
    fun passengerWindows(mesh: PackedMesh3D, out: Int, doors: List<Door> = DOORS[mesh.name].orEmpty()): List<List<Point>> {
        val here = doors.filter { it.side == 0 || it.side == out }
        return faces(mesh).filter { face ->
            face.isWindow && face.weight.y * out > 0.5f * face.weight.length && (face.a.y + face.b.y + face.c.y) / 3 * out > 0 &&
                here.none { (face.a.x + face.b.x + face.c.x) / 3 in it.from..it.to }
        }.map { listOf(it.a, it.b, it.c) }
    }

    /** A reach along the car, [from] to [to]: iOS's `ClosedRange<Float>`. */
    private data class Span(val from: Float, val to: Float) {
        operator fun contains(x: Float) = x >= from && x <= to
        fun overlaps(o: Span) = from <= o.to && o.from <= to
    }

    private class Window(val x: Span, val top: Float)

    /** One side of a car, as its sign is looked for: iOS's `Map3DTrainBoardAnchors.Wall`. */
    private class Wall(
        val out: Float,
        val all: List<Face>,
        val wall: List<Face>,
        val panes: List<Face>,
        /** Its doors on this side, and the passengers' of them. */
        val doors: List<Span>,
        val own: List<Span>,
        val length: Span,
    ) {
        /** The windows' reach along the car, those that meet run together, each with its top. */
        val windows: List<Window>

        /** The passenger doors, the nearest the car's middle first. */
        val byMiddle: List<Span>

        /** The wall a sign beside or over the windows lies on: nearly upright, not a window or of a window's colour. */
        val flat: List<Face> = wall.filter { !it.isWindow && !it.isGlass && it.weight.y * out > 0.9f * it.weight.length }

        /** How far out and up the car's own vertices reach on this side. */
        val mostOut: Float = all.maxOfOrNull { if (out > 0) it.mostY else -it.leastY } ?: 0f
        val mostZ: Float = all.maxOfOrNull { it.mostZ } ?: 0f

        init {
            val merged = ArrayList<Window>()
            for (pane in panes.sortedWith(compareBy<Face>({ it.leastX }, { it.mostX }))) {
                val last = merged.lastOrNull()
                if (last != null && pane.leastX <= last.x.to + 0.01f) {
                    merged[merged.size - 1] = Window(Span(last.x.from, max(last.x.to, pane.mostX)), max(last.top, pane.mostZ))
                } else {
                    merged += Window(Span(pane.leastX, pane.mostX), pane.mostZ)
                }
            }
            windows = merged
            val middle = (length.from + length.to) / 2
            byMiddle = own.sortedWith(compareBy<Span>({ abs((it.from + it.to) / 2 - middle) }, { it.from }))
        }

        fun fromDoor(reach: Span): Float = own.minOfOrNull { maxOf(0f, it.from - reach.to, reach.from - it.to) } ?: Float.POSITIVE_INFINITY

        /** The top of the windows by [reach]: the highest of those within half a metre of it, or else the nearest's. */
        fun top(reach: Span): Float? {
            fun gap(window: Window) = maxOf(0f, window.x.from - reach.to, reach.from - window.x.to)
            windows.filter { gap(it) <= 0.5f }.maxOfOrNull { it.top }?.let { return it }
            return windows.minByOrNull { gap(it) }?.top
        }

        /** Which way along from [door] to look first: to the side of it with more room. */
        fun ways(door: Span): List<Float> {
            val after = own.filter { it.from > door.to }.minOfOrNull { it.from } ?: length.to
            val before = own.filter { it.to < door.from }.maxOfOrNull { it.to } ?: length.from
            return if (after - door.to >= door.from - before) listOf(1f, -1f) else listOf(-1f, 1f)
        }

        /** The lightness of the wall's paint at [x], [z]: of the outermost of it there that is not glass. */
        fun light(x: Float, z: Float): Float? {
            var bestOut = 0f
            var best: Float? = null
            for (face in wall) {
                if (face.isWindow || face.isGlass || face.leastX > x || x > face.mostX || face.leastZ > z || z > face.mostZ) continue
                val a = face.a
                val b = face.b
                val c = face.c
                val turn = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
                if (!(abs(turn) > 1e-9f)) continue
                val u = ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / turn
                val v = ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / turn
                if (!(u >= -1e-4f && v >= -1e-4f && u + v <= 1 + 1e-4f)) continue
                val y = (a.y + (b.y - a.y) * u + (c.y - a.y) * v) * out
                if (best == null || y > bestOut) {
                    bestOut = y
                    best = face.light
                }
            }
            return best
        }

        /** A sign [width] by [height] about [x], [z] on the mean plane of [on] there: on the car, clear of every door and window, on a flat wall. */
        fun placed(x: Float, z: Float, width: Float, height: Float, on: List<Face>): TrainBoardSign? {
            val reach = Span(x - width / 2, x + width / 2)
            val inside = CLEARANCE - 1e-3f
            if (reach.from < length.from || reach.to > length.to) return null
            if (doors.any { it.from - inside < reach.to && reach.from < it.to + inside }) return null
            val plane = plane(on, z - height / 2, z + height / 2) ?: return null
            val normal = Point(0f, plane.normal.y, plane.normal.z).normalized ?: return null
            if (normal.y * out < UPRIGHT || normal.z < DOWN_TILT) return null
            val right = Point(-out, 0f, 0f)
            val up = normal.cross(right)
            val middle = Point(x, plane.middle.y - (z - plane.middle.z) * normal.z / normal.y, z)
            val near = all.filter { it.mostX >= reach.from - 0.5f && it.leastX <= reach.to + 0.5f }
            val skin = skin(near, middle, right, up, normal, width, height) ?: return null
            if (skin.most > DEEPEST || skin.most - skin.usual > UNEVEN || covers(panes, middle, right, up, width, height, FROM_WINDOW)) return null
            val centre = middle + normal * (skin.most + STAND_OFF)
            val across = right * (width / 2)
            val rise = up * (height / 2)
            val corners = listOf(centre - across + rise, centre + across + rise, centre + across - rise, centre - across - rise)
            if (corners.any { it.y * out > mostOut + MAX_PROTRUDE || it.z > mostZ + MAX_PROTRUDE || it.z <= 1.2f }) return null
            val place = if (out > 0) TrainBoardSign.Place.LEFT else TrainBoardSign.Place.RIGHT
            return sign(place, centre, right, up, normal, width, height, skin.most)
        }

        private class Box(val x: Float, val z: Float, val width: Float, val height: Float, val faces: List<Face>)

        /** In the dark panel the car's model has on this side for its sign: small, wide, dark, at the windows' top or over them, by a door. */
        fun inBox(): TrainBoardSign? {
            val dark = wall.filter { !it.isWindow && !it.isGlass && !it.isLamp && it.light <= BOX_DARKEST && it.weight.y * out > 0.7f * it.weight.length }
                .sortedWith(compareBy<Face>({ it.leastX }, { it.leastZ }, { it.mostX }, { it.mostZ }))
            if (dark.isEmpty()) return null
            // Those that touch, run together.
            val parent = IntArray(dark.size) { it }
            fun root(index: Int): Int {
                var at = index
                while (parent[at] != at) at = parent[at]
                return at
            }
            for (i in dark.indices) {
                var j = i + 1
                while (j < dark.size && dark[j].leastX <= dark[i].mostX + 0.01f) {
                    if (dark[j].leastZ <= dark[i].mostZ + 0.01f && dark[i].leastZ <= dark[j].mostZ + 0.01f &&
                        abs(dark[i].leastY + dark[i].mostY - dark[j].leastY - dark[j].mostY) < 0.1f
                    ) {
                        val p = root(i)
                        val q = root(j)
                        if (p != q) parent[max(p, q)] = min(p, q)
                    }
                    j += 1
                }
            }
            val groups = ArrayList<ArrayList<Face>>()
            val group = HashMap<Int, Int>()
            for (index in dark.indices) {
                val top = root(index)
                val known = group[top]
                if (known != null) {
                    groups[known] += dark[index]
                } else {
                    group[top] = groups.size
                    groups += arrayListOf(dark[index])
                }
            }
            val boxes = ArrayList<Box>()
            for (faces in groups) {
                val left = faces.minOf { it.leastX }
                val right = faces.maxOf { it.mostX }
                val low = faces.minOf { it.leastZ }
                val high = faces.maxOf { it.mostZ }
                val width = right - left
                val height = high - low
                val x = (left + right) / 2
                val z = (low + high) / 2
                if (width !in BOX_WIDTHS || height !in BOX_HEIGHTS || width < BOX_ASPECT * height) continue
                if (faces.fold(0f) { sum, face -> sum + abs(face.weight.y) / 2 } < 0.7f * width * height) continue
                val top = top(Span(left, right)) ?: continue
                if (low < top - 0.05f || low > top + BOX_OVER || fromDoor(Span(x, x)) > BOX_REACH) continue
                if (doors.any { it.overlaps(Span(left, right)) }) continue
                if (panes.any { it.leastX < right && it.mostX > left && it.leastZ < high && it.mostZ > low }) continue
                // Darker than the wall round it.
                val ring = listOf(
                    left - 0.08f to z, right + 0.08f to z, x to low - 0.08f, x to high + 0.08f, left + width / 4 to high + 0.08f,
                    right - width / 4 to high + 0.08f, left + width / 4 to low - 0.08f, right - width / 4 to low - 0.08f,
                )
                val round = ring.mapNotNull { light(it.first, it.second) }.sorted()
                val own = faces.fold(0f) { sum, face -> sum + face.light } / faces.size
                if (round.size < 3 || round[round.size / 2] - own < BOX_CONTRAST) continue
                boxes += Box(x, z, width, height, faces)
            }
            val middle = (length.from + length.to) / 2
            for (box in boxes.sortedWith(compareBy<Box>({ abs(it.x - middle) }, { fromDoor(Span(it.x, it.x)) }, { it.x }))) {
                val width = min(max(box.width - BOX_INSET_WIDTH, SIDE_WIDTHS.start), SIDE_WIDTHS.endInclusive)
                val height = min(max(box.height - BOX_INSET_HEIGHT, SIDE_HEIGHTS.start), SIDE_HEIGHTS.endInclusive)
                placed(box.x, box.z, width, height, box.faces)?.let { return it }
            }
            return null
        }

        /** On the wall over the windows: by one of the two passenger doors nearest the car's middle, the largest size that fits first. */
        fun overWindows(): TrainBoardSign? {
            for ((width, height) in OVER_SIZES) for (door in byMiddle.take(2)) for (way in ways(door)) {
                for (step in 0..(DOOR_REACH / DOOR_STEP).roundToInt()) {
                    val gap = FROM_DOOR + DOOR_STEP * step
                    val x = if (way > 0) door.to + gap + width / 2 else door.from - gap - width / 2
                    val reach = Span(x - width / 2, x + width / 2)
                    val top = top(reach) ?: return null
                    val on = flat.filter { it.mostX >= reach.from && it.leastX <= reach.to }
                    placed(x, top + OVER_WINDOWS + height / 2, width, height, on)?.let { return it }
                }
            }
            return null
        }

        /** Between a passenger door and the nearest window along, at the windows' height, [CLEARANCE] off each. */
        fun besideWindows(): TrainBoardSign? {
            for (door in byMiddle.take(2)) for (way in ways(door)) {
                val from: Float
                val to: Float
                if (way > 0) {
                    val ends = windows.filter { it.x.to > door.to }.map { max(it.x.from, door.to) } + doors.map { it.from }.filter { it > door.to } + length.to
                    from = door.to + CLEARANCE
                    to = ends.min() - CLEARANCE
                } else {
                    val ends = windows.filter { it.x.from < door.from }.map { min(it.x.to, door.from) } + doors.map { it.to }.filter { it < door.from } + length.from
                    from = ends.max() + CLEARANCE
                    to = door.from - CLEARANCE
                }
                val width = min(PILLAR_WIDTHS.endInclusive, to - from)
                if (width < PILLAR_WIDTHS.start) continue
                val top = top(Span(from, to)) ?: continue
                val x = if (way > 0) from + width / 2 else to - width / 2
                val reach = Span(x - width / 2, x + width / 2)
                val on = flat.filter { it.mostX >= reach.from && it.leastX <= reach.to }
                placed(x, top - UNDER_TOP, width, SIDE_HEIGHT, on)?.let { return it }
            }
            return null
        }
    }

    private fun sign(place: TrainBoardSign.Place, centre: Point, right: Point, up: Point, normal: Point, width: Float, height: Float, most: Float): TrainBoardSign {
        fun drawn(p: Point) = Point(p.x, p.z, -p.y)
        return TrainBoardSign(place, drawn(centre), drawn(right), drawn(up), drawn(normal), width, height, max(0f, most) + STAND_OFF)
    }

    // endregion
}
