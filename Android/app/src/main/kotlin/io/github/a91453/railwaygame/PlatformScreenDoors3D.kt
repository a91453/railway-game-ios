package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Decision 2024: the platform screen doors and gates of the real lines the player
 * bought, as iOS's `Map3DScreenDoors` (decisions 847, 859, 1776, 1959) has them:
 * which platform has which ([doors]), where its openings are ([pieces]) and the
 * mesh of several platforms at once ([build]). Only how a platform looks: no rule
 * reads it and nothing is saved. The rules and the numbers are iOS's; change both
 * together (`PlatformScreenDoors3DTest` reads the Swift source).
 */
internal object PlatformScreenDoors3D {
    /** The doors along one platform's edge: metres above the platform, and whether they reach the ceiling. */
    data class Doors(val height: Float, val isFull: Boolean) {
        companion object {
            /** Full-height screen doors, 2.5 m with their header. */
            val FULL = Doors(2.5f, isFull = true)

            /** A gate the platform's air passes over. */
            fun gate(height: Float) = Doors(height, isFull = false)
        }
    }

    // Which line has which

    /** Taipei Metro's gates added at the older high-capacity stations. */
    val TAIPEI_GATE = Doors.gate(1.45f)

    /** A gate whose height the sources did not give. */
    val OTHER_GATE = Doors.gate(1.5f)

    /** Osaka Metro's, at every station. */
    val OSAKA_METRO_GATE = Doors.gate(1.3f)

    /** The Taiwan High Speed Rail's. */
    val HIGH_SPEED_GATE = Doors.gate(1.2f)

    /** The high-speed railway's stations with gates. A bought station is named in the game's language of the day. */
    val HIGH_SPEED_GATE_STATIONS = setOf("台北", "Taipei")

    /** The JR Osaka Loop Line's stations with gates, and how high, in all three languages. */
    val OSAKA_LOOP_GATES = mapOf(
        "大阪" to 1.3f, "Osaka" to 1.3f,
        "京橋" to 1.3f, "Kyobashi" to 1.3f,
        "鶴橋" to 1.3f, "Tsuruhashi" to 1.3f,
        "新今宮" to 1.3f, "Shin-Imamiya" to 1.3f,
        "西九條" to 1.1f, "西九条" to 1.1f, "Nishikujo" to 1.1f,
    )

    /** Taipei Metro's high-capacity stations built with screen doors, by line. */
    val TAIPEI_BUILT_WITH = mapOf(
        "R" to setOf("廣慈/奉天宮", "象山", "台北101/世貿", "信義安和", "大安", "大安森林公園", "東門"),
        "G" to setOf("北門", "中山", "松江南京", "南京復興", "台北小巨蛋", "南京三民", "松山"),
        "O_XINZHUANG" to setOf(
            "東門", "忠孝新生", "松江南京", "行天宮", "中山國小", "民權西路", "大橋頭", "台北橋", "菜寮", "三重",
            "先嗇宮", "頭前庄", "新莊", "輔大", "丹鳳", "迴龍",
        ),
        "O_LUZHOU" to setOf(
            "東門", "忠孝新生", "松江南京", "行天宮", "中山國小", "民權西路", "大橋頭", "三重國小", "三和國中", "徐匯中學",
            "三民高中", "蘆洲",
        ),
        "BL" to setOf("頂埔", "南港展覽館"),
    )

    /** The Tuen Ma Line's stations of the old West Rail. */
    val WEST_RAIL = setOf("屯門", "兆康", "天水圍", "朗屏", "元朗", "錦上路", "荃灣西", "美孚", "南昌", "柯士甸", "尖東")

    /**
     * The doors of the platform of a line bought as [realLine] (`trtc:BL`) at the
     * station called [station], whose track runs in a tunnel when [underground];
     * `null` for none.
     */
    fun doors(realLine: String, station: String, underground: Boolean): Doors? {
        val key = realLine.trimStart(':')
        val colon = key.indexOf(':')
        if (colon < 0 || colon == key.length - 1) return null
        val line = key.substring(colon + 1)
        return when (key.substring(0, colon)) {
            "trtc" -> when (line) {
                "BR", "Y" -> Doors.FULL
                "R_XBT", "G_XBT" -> TAIPEI_GATE
                else -> if (station in TAIPEI_BUILT_WITH[line].orEmpty()) Doors.FULL else TAIPEI_GATE
            }
            "hkmtr" -> if (underground) Doors.FULL else when (line) {
                "AEL", "TCL" -> if (station == "欣澳") Doors.gate(1.55f) else Doors.FULL
                "TKL", "TKL_LHP" -> Doors.FULL
                "DRL" -> Doors.gate(1.2f)
                "SIL" -> Doors.gate(1.7f)
                "TML" -> if (station in WEST_RAIL) Doors.FULL else Doors.gate(1.7f)
                "EAL", "EAL_LMC" -> if (station == "紅磡") Doors.FULL else Doors.gate(1.8f)
                else -> Doors.gate(1.55f)
            }
            "krtc" -> when {
                line != "KR" && line != "KO" -> null
                underground -> Doors.FULL
                station == "大寮" -> OTHER_GATE
                else -> null
            }
            "tymc", "tmrt" -> if (underground) Doors.FULL else OTHER_GATE
            "fksubway" -> OTHER_GATE
            "osakametro" -> OSAKA_METRO_GATE
            "thsr_sched" -> if (station in HIGH_SPEED_GATE_STATIONS) HIGH_SPEED_GATE else null
            // The Loop Line's own platforms only.
            "jrwest" -> if (line == "O") OSAKA_LOOP_GATES[station]?.let(Doors::gate) else null
            else -> null
        }
    }

    // Along the platform

    /** A train that calls at the platform: its cars, each how long (metres, centre to centre), and the doors a side of each. */
    data class Formation(val cars: Int, val carLength: Float, val doors: Int) {
        val length: Float get() = cars * carLength

        /** Has doors to open for, and no more than any real train could. */
        val isUsable: Boolean
            get() = cars > 0 && doors > 0 && cars.toLong() * doors <= MOST_DOORS && carLength.isFinite() && carLength > 0
    }

    /** Which way a calling train came in: [FORWARD] stands at the platform's end, [BACKWARD] at its start. */
    enum class Stand { FORWARD, BACKWARD }

    /** One piece along the platform, metres from its start: an opening ([isDoor]) or a fixed panel. */
    data class Piece(val from: Float, val to: Float, val isDoor: Boolean)

    /** iOS's `Map3DPlatformProps.metroDefault`: six of the catalogue's metro car A. */
    val METRO_DEFAULT = Formation(cars = 6, carLength = 22f, doors = 5)

    /** How wide an opening is, metres. */
    const val OPENING = 2.0f

    /** How far from the platform's edge the doors stand, metres. */
    const val SET_BACK = 0.3f

    /** The doors stop this far short of the platform's ends, metres. */
    const val END_GAP = 0.2f

    /** A formation with more doors a side than this is not believed. */
    const val MOST_DOORS = 512

    /**
     * The middles of the doors of the longest train that fits, standing where
     * [stands] says; in the middle when empty. No train known: [METRO_DEFAULT].
     */
    fun doorCentres(length: Float, formations: List<Formation>, stands: Set<Stand> = emptySet()): List<Float> {
        if (!length.isFinite()) return emptyList()
        val train = formations.filter { it.isUsable }.ifEmpty { listOf(METRO_DEFAULT) }
            .filter { it.length <= length }.maxByOrNull { it.length } ?: return emptyList()
        val starts = buildList {
            if (Stand.BACKWARD in stands) add(0f)
            if (Stand.FORWARD in stands) add(max(0f, length - train.length))
            if (isEmpty()) add((length - train.length) / 2)
        }
        val all = ArrayList<Float>()
        for (start in starts) for (car in 0 until train.cars) for (door in 0 until train.doors) {
            all += start + train.carLength * (car + (door + 0.5f) / train.doors)
        }
        all.sort()
        val centres = ArrayList<Float>()
        for (centre in all) if (centres.isEmpty() || centre - centres.last() >= 0.7f) centres += centre
        return centres
    }

    /**
     * The pieces along a platform [length] metres long, from its start: an opening
     * at each door of the calling train, fixed panels between them and on along the
     * rest of the platform. Empty when no train fits.
     */
    fun pieces(length: Float, formations: List<Formation>, stands: Set<Stand> = emptySet()): List<Piece> {
        val doors = doorCentres(length, formations, stands)
        val end = length - END_GAP
        if (doors.isEmpty() || !(end > END_GAP + OPENING)) return emptyList()
        val pieces = ArrayList<Piece>()
        var at = END_GAP
        for (centre in doors) {
            val from = max(END_GAP, centre - OPENING / 2)
            val to = min(end, centre + OPENING / 2)
            if (to <= at) continue
            val last = pieces.lastOrNull()
            if (last != null && last.isDoor && from < at + SLIVER) {
                // Two doors nearer than an opening's width share one wider opening.
                pieces[pieces.size - 1] = last.copy(to = to)
            } else {
                if (from > at + SLIVER) pieces += Piece(at, from, isDoor = false)
                pieces += Piece(max(at, from), to, isDoor = true)
            }
            at = to
        }
        if (end > at + SLIVER) pieces += Piece(at, end, isDoor = false)
        return pieces
    }

    /** Decision 2035: [pieces] cut to between [from] and [to]. An opening cut through is no opening: what is left of it is a panel. */
    fun within(pieces: List<Piece>, from: Float, to: Float): List<Piece> = pieces.mapNotNull { piece ->
        val start = max(piece.from, from)
        val end = min(piece.to, to)
        when {
            start == piece.from && end == piece.to -> piece
            end - start > SLIVER -> Piece(start, end, isDoor = false)
            else -> null
        }
    }

    // The mesh

    /** `Map3DPalette.glazing`, `tankStand` and `canopy`: the station kit's glass, steel and header. */
    const val GLASS = 0x9DB3C2
    const val STEEL = 0x6E747B
    const val CANOPY = 0x2F6DB5

    /** How deep the header over full-height doors is, and the rail along a gate's top, metres. */
    const val DOOR_HEADER = 0.25f
    const val GATE_RAIL = 0.08f

    /** The most triangles of one mesh, whatever is asked: its vertices are then two for each, 2.4 MB of them. */
    const val MOST_TRIANGLES = 32_768

    const val MESH_NAME = "platform_screen_doors"

    /** Bytes a vertex: `RGVertex3D`'s layout. */
    const val VERTEX_BYTES = 36

    /** `SURF_PLAIN` and `SURF_NIGHT_LIT` in `map3d_vertex.mat`: only the glass shows the lit platform after dark. */
    const val PLAIN = 0
    const val NIGHT_LIT = 3

    /**
     * One platform to stand doors on.
     *
     * [line] is a line along it, three numbers a point (scene x, y, z in metres).
     * Its edge runs [edge] metres to the right of that line (left when less than 0;
     * 0 when the line is the edge itself), its paving on the right of the edge when
     * [isOnRight], and [top] metres over the line. [openFraction] is how far the
     * leaves have slid: 0 closed, 1 open. Only what lies between [from] and [to]
     * metres along the platform is drawn ([within]).
     */
    class Platform(
        val line: FloatArray,
        val doors: Doors,
        val formations: List<Formation>,
        val stands: Set<Stand> = emptySet(),
        val edge: Float = 0f,
        val isOnRight: Boolean = edge >= 0f,
        val top: Float = 0f,
        val openFraction: Float = 0f,
        val from: Float = 0f,
        val to: Float = Float.POSITIVE_INFINITY,
    )

    /**
     * What [build] made: the mesh, `null` when there is nothing to draw, and how
     * many of the platforms it was given it dealt with; those after them did not fit.
     */
    class Batch(val mesh: PackedMesh3D?, val taken: Int)

    /**
     * The doors of [platforms] in one mesh of at most [maxTriangles], first come
     * first served: a platform is drawn whole or not at all, and the first that
     * does not fit ends the batch, so the nearest should come first. One that makes
     * no sense (a number that is not one, no length, no height) is passed over.
     * Off the main thread.
     */
    fun build(platforms: List<Platform>, maxTriangles: Int = MOST_TRIANGLES): Batch {
        val budget = min(maxTriangles, MOST_TRIANGLES)
        val mesh = Quads()
        var taken = 0
        for (platform in platforms) {
            val before = mesh.count
            add(mesh, platform)
            if (mesh.count * 2 > budget) {
                mesh.count = before
                break
            }
            taken += 1
        }
        return Batch(mesh.packed(), taken)
    }

    private fun add(mesh: Quads, platform: Platform) {
        val doors = platform.doors
        val band = if (doors.isFull) DOOR_HEADER else GATE_RAIL
        val glassTop = doors.height - band
        if (!(glassTop > 0f && doors.height <= HIGHEST) || !platform.edge.isFinite() || !platform.top.isFinite()) return
        val across = platform.edge + if (platform.isOnRight) SET_BACK else -SET_BACK
        val way = Way.of(platform.line, across, platform.top) ?: return
        val pieces = within(pieces(way.length, platform.formations, platform.stands), platform.from, platform.to)
        val open = if (platform.openFraction.isFinite()) platform.openFraction.coerceIn(0f, 1f) else 0f

        fun glass(a: Place, b: Place) {
            // The map draws a face from its front only, so the glass is two.
            mesh.wall(a, b, 0f, 0f, glassTop, facesRight = true, GLASS, NIGHT_LIT)
            mesh.wall(a, b, 0f, 0f, glassTop, facesRight = false, GLASS, NIGHT_LIT)
        }
        val half = if (doors.isFull) 0.1f else 0.04f
        fun band(a: Place, b: Place, startsRun: Boolean, endsRun: Boolean) {
            mesh.wall(a, b, -half, glassTop, doors.height, facesRight = false, shaded(CANOPY, 0.86f), PLAIN)
            mesh.wall(a, b, half, glassTop, doors.height, facesRight = true, shaded(CANOPY, 0.80f), PLAIN)
            mesh.quad(a.at(-half, doors.height), a.at(half, doors.height), b.at(half, doors.height), b.at(-half, doors.height), CANOPY, PLAIN)
            if (doors.isFull) {
                // Seen from a train under it.
                mesh.quad(a.at(half, glassTop), a.at(-half, glassTop), b.at(-half, glassTop), b.at(half, glassTop), shaded(CANOPY, 0.70f), PLAIN)
            }
            if (startsRun) {
                mesh.quad(a.at(-half, glassTop), a.at(half, glassTop), a.at(half, doors.height), a.at(-half, doors.height), shaded(CANOPY, 0.70f), PLAIN)
            }
            if (endsRun) {
                mesh.quad(b.at(half, glassTop), b.at(-half, glassTop), b.at(-half, doors.height), b.at(half, doors.height), shaded(CANOPY, 0.92f), PLAIN)
            }
        }

        for ((index, piece) in pieces.withIndex()) {
            val isFirst = index == 0
            val isLast = index == pieces.size - 1
            if (!piece.isDoor) {
                val places = way.along(piece.from, piece.to)
                for (at in 1 until places.size) {
                    glass(places[at - 1], places[at])
                    band(places[at - 1], places[at], isFirst && at == 1, isLast && at == places.size - 1)
                }
                continue
            }
            val a = way.at(piece.from)
            val b = way.at(piece.to)
            for (post in arrayOf(a, b)) mesh.post(post, doors.height, isCapped = !doors.isFull)
            if (open == 0f) {
                glass(a, b)
                band(a, b, isFirst, isLast)
                // The seam where the two leaves meet, a strip each side of the glass.
                val share = SEAM_HALF / (piece.to - piece.from)
                mesh.seam(a.towards(b, 0.5f - share), a.towards(b, 0.5f + share), glassTop)
                continue
            }
            // Each leaf slides behind the fixed panel beside it; what is left of it shows.
            val leaf = (1f - open) / 2
            val width = leaf * (piece.to - piece.from)
            val isShown = width > THINNEST_LEAF
            if (isShown) {
                val left = a.towards(b, leaf)
                val right = a.towards(b, 1f - leaf)
                glass(a, left)
                glass(right, b)
                val share = min(SEAM_HALF, width) / (piece.to - piece.from)
                mesh.seam(a.towards(b, leaf - share), left, glassTop)
                mesh.seam(right, a.towards(b, 1f - leaf + share), glassTop)
                if (!doors.isFull) {
                    // A gate's rail is the leaf's own: nothing is left across the way.
                    band(a, left, isFirst, endsRun = true)
                    band(right, b, startsRun = true, isLast)
                }
            }
            if (doors.isFull) band(a, b, isFirst, isLast)
        }
    }

    /** `Map3DColor.shaded` of 0xRRGGBB. */
    fun shaded(colour: Int, factor: Float): Int {
        val safe = if (factor.isNaN()) 0f else factor.coerceIn(0f, 1f)
        fun channel(shift: Int) = ((colour shr shift and 0xFF) * safe).roundToInt() shl shift
        return channel(16) or channel(8) or channel(0)
    }

    private const val SLIVER = 0.05f
    private const val SEAM_HALF = 0.025f
    private const val SEAM_OFF = 0.06f
    private const val THINNEST_LEAF = 0.01f
    private const val POST_LENGTH = 0.12f
    private const val POST_WIDTH = 0.18f

    /** No doors are higher than this, metres. */
    private const val HIGHEST = 6f

    /** Points of a line nearer than this are one; a line with more than [MOST_POINTS] is not a platform's. */
    private const val SAME_POINT = 0.05f
    private const val MOST_POINTS = 2_048

    /** A fixed panel is cut at a bend that leaves its straight by more than this, metres. */
    private const val OFF_STRAIGHT = 0.05f

    private class Point(val x: Float, val y: Float, val z: Float)

    /** A place at the foot of the doors, the level way along there and to its right. */
    private class Place(val x: Float, val y: Float, val z: Float, val alongX: Float, val alongZ: Float, val rightX: Float, val rightZ: Float) {
        fun at(right: Float, up: Float, along: Float = 0f) =
            Point(x + rightX * right + alongX * along, y + up, z + rightZ * right + alongZ * along)

        fun towards(other: Place, share: Float): Place {
            fun mix(a: Float, b: Float) = a + (b - a) * share
            return Place(
                mix(x, other.x), mix(y, other.y), mix(z, other.z), mix(alongX, other.alongX), mix(alongZ, other.alongZ),
                mix(rightX, other.rightX), mix(rightZ, other.rightZ),
            )
        }
    }

    /** iOS's `Map3DStreetLife.Path`, the doors [across] metres to its right and [top] over it. */
    private class Way(private val points: List<Point>, private val distances: FloatArray, private val across: Float, private val top: Float) {
        val length: Float get() = distances.last()

        /** The level way along each stretch, x then z; a stretch straight up has the way of the one before. */
        private val ways = FloatArray((points.size - 1) * 2).also { ways ->
            fun set(at: Int): Boolean {
                val x = points[at + 1].x - points[at].x
                val z = points[at + 1].z - points[at].z
                val size = size(x, 0f, z)
                if (!(size > 0f)) return false
                ways[at * 2] = x / size
                ways[at * 2 + 1] = z / size
                return true
            }
            // There is one: the line is a metre long on the level.
            val first = (0 until points.size - 1).first(::set)
            for (at in first + 1 until points.size - 1) if (!set(at)) {
                ways[at * 2] = ways[at * 2 - 2]
                ways[at * 2 + 1] = ways[at * 2 - 1]
            }
            for (at in 0 until first) {
                ways[at * 2] = ways[first * 2]
                ways[at * 2 + 1] = ways[first * 2 + 1]
            }
        }

        private fun place(x: Float, y: Float, z: Float, alongX: Float, alongZ: Float, rightX: Float, rightZ: Float) =
            Place(x + rightX * across, y + top, z + rightZ * across, alongX, alongZ, rightX, rightZ)

        fun at(distance: Float): Place {
            val d = distance.coerceIn(0f, length)
            var low = 0
            var high = distances.size - 1
            while (high - low > 1) {
                val middle = (low + high) / 2
                if (distances[middle] <= d) low = middle else high = middle
            }
            val a = points[low]
            val b = points[high]
            val span = distances[high] - distances[low]
            val t = if (span > 0f) (d - distances[low]) / span else 0f
            val alongX = ways[low * 2]
            val alongZ = ways[low * 2 + 1]
            return place(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t, alongX, alongZ, -alongZ, alongX)
        }

        /** The place at the line's own point [index], out along the middle of its bend. */
        private fun corner(index: Int): Place {
            val beforeX = ways[index * 2 - 2]
            val beforeZ = ways[index * 2 - 1]
            var alongX = beforeX + ways[index * 2]
            var alongZ = beforeZ + ways[index * 2 + 1]
            val size = sqrt(alongX * alongX + alongZ * alongZ)
            if (size > 1e-3f) {
                alongX /= size
                alongZ /= size
            } else {
                alongX = beforeX
                alongZ = beforeZ
            }
            // Far enough out to stay the same way off both sides, but no spike at a sharp one.
            val out = 1f / max(alongX * beforeX + alongZ * beforeZ, 0.5f)
            val point = points[index]
            return place(point.x, point.y, point.z, alongX, alongZ, -alongZ * out, alongX * out)
        }

        /** The places between which a panel from [from] to [to] runs straight. */
        fun along(from: Float, to: Float): List<Place> {
            val first = distances.indexOfFirst { it > from }
            val last = distances.indexOfLast { it < to }
            val places = arrayListOf(at(from))
            if (first in 1..last) cut(places.first(), at(to), first, min(last, points.size - 2), places)
            places += at(to)
            return places
        }

        private fun cut(a: Place, b: Place, first: Int, last: Int, into: MutableList<Place>) {
            var farthest = OFF_STRAIGHT
            var corner: Place? = null
            var index = 0
            for (at in first..last) {
                val place = corner(at)
                val off = offStraight(place, a, b)
                if (off > farthest) {
                    farthest = off
                    corner = place
                    index = at
                }
            }
            val bend = corner ?: return
            cut(a, bend, first, index - 1, into)
            into += bend
            cut(bend, b, index + 1, last, into)
        }

        private fun offStraight(p: Place, a: Place, b: Place): Float {
            val dx = b.x - a.x
            val dy = b.y - a.y
            val dz = b.z - a.z
            val square = dx * dx + dy * dy + dz * dz
            val t = if (square > 0f) (((p.x - a.x) * dx + (p.y - a.y) * dy + (p.z - a.z) * dz) / square).coerceIn(0f, 1f) else 0f
            return size(p.x - a.x - dx * t, p.y - a.y - dy * t, p.z - a.z - dz * t)
        }

        companion object {
            /** `null` for a line with fewer than two places, less than a metre long, or too far to reckon with. */
            fun of(line: FloatArray, across: Float, top: Float): Way? {
                if (line.size / 3 > MOST_POINTS) return null
                val kept = ArrayList<Point>()
                for (at in 0 until line.size / 3) {
                    val point = Point(line[at * 3], line[at * 3 + 1], line[at * 3 + 2])
                    if (!(point.x.isFinite() && point.y.isFinite() && point.z.isFinite())) continue
                    val last = kept.lastOrNull()
                    if (last == null || size(point.x - last.x, point.y - last.y, point.z - last.z) > SAME_POINT) kept += point
                }
                if (kept.size < 2) return null
                val distances = FloatArray(kept.size)
                for (at in 1 until kept.size) {
                    distances[at] = distances[at - 1] + size(kept[at].x - kept[at - 1].x, 0f, kept[at].z - kept[at - 1].z)
                }
                if (!distances.last().isFinite() || distances.last() < 1f) return null
                return Way(kept, distances, across, top)
            }
        }
    }

    private fun size(x: Float, y: Float, z: Float) = sqrt(x * x + y * y + z * z)

    /** Four-cornered faces in the 3D map's own vertices, taken back by lowering [count]. */
    private class Quads {
        var count = 0
        private var data = ByteBuffer.allocate(256 * QUAD_BYTES).order(ByteOrder.nativeOrder())

        /** A flat face, its corners counter-clockwise from the side it is seen from. */
        fun quad(a: Point, b: Point, c: Point, d: Point, colour: Int, surface: Int) {
            val ux = b.x - a.x
            val uy = b.y - a.y
            val uz = b.z - a.z
            val vx = d.x - a.x
            val vy = d.y - a.y
            val vz = d.z - a.z
            val nx = uy * vz - uz * vy
            val ny = uz * vx - ux * vz
            val nz = ux * vy - uy * vx
            val size = size(nx, ny, nz)
            if (!(size > 1e-7f) || !size.isFinite() || !(c.x + c.y + c.z).isFinite()) return
            if ((count + 1) * QUAD_BYTES > data.capacity()) {
                val grown = ByteBuffer.allocate(data.capacity() * 2).order(ByteOrder.nativeOrder())
                data.position(0).limit(count * QUAD_BYTES)
                data = grown.put(data)
            }
            data.clear().position(count * QUAD_BYTES)
            val tangent = tangent(nx / size, ny / size, nz / size)
            val packed = (colour shr 16 and 0xFF) or (colour and 0xFF00) or (colour and 0xFF shl 16) or (0xFF shl 24)
            for (corner in arrayOf(a, b, c, d)) {
                data.putFloat(corner.x).putFloat(corner.y).putFloat(corner.z)
                for (part in tangent) data.putShort(part)
                data.putInt(packed).putFloat(0f).putFloat(0f).putInt(surface)
            }
            count += 1
        }

        /** An upright face from [a] to [b], [across] metres to their right, seen from the right or the left. */
        fun wall(a: Place, b: Place, across: Float, low: Float, high: Float, facesRight: Boolean, colour: Int, surface: Int) {
            val from = if (facesRight) a else b
            val to = if (facesRight) b else a
            quad(from.at(across, low), to.at(across, low), to.at(across, high), from.at(across, high), colour, surface)
        }

        /** The edge of a leaf, a strip each side of the glass and clear of it. */
        fun seam(a: Place, b: Place, high: Float) {
            wall(a, b, -SEAM_OFF, 0f, high, facesRight = false, shaded(STEEL, 0.86f), PLAIN)
            wall(a, b, SEAM_OFF, 0f, high, facesRight = true, shaded(STEEL, 0.86f), PLAIN)
        }

        /** The steel frame beside an opening, shaded as `Map3DMesh.addBox` does. */
        fun post(place: Place, height: Float, isCapped: Boolean) {
            val along = POST_LENGTH / 2
            val right = POST_WIDTH / 2
            fun corner(index: Int, up: Float) = when (index) {
                0 -> place.at(-right, up, along)
                1 -> place.at(right, up, along)
                2 -> place.at(right, up, -along)
                else -> place.at(-right, up, -along)
            }
            if (isCapped) quad(corner(0, height), corner(3, height), corner(2, height), corner(1, height), STEEL, PLAIN)
            fun side(from: Int, to: Int, shade: Float) =
                quad(corner(from, 0f), corner(to, 0f), corner(to, height), corner(from, height), shaded(STEEL, shade), PLAIN)
            side(1, 0, 0.92f)
            side(2, 1, 0.80f)
            side(3, 2, 0.70f)
            side(0, 3, 0.86f)
        }

        fun packed(): PackedMesh3D? {
            if (count == 0) return null
            val vertices = ByteBuffer.allocateDirect(count * QUAD_BYTES).order(ByteOrder.nativeOrder())
            data.position(0).limit(count * QUAD_BYTES)
            vertices.put(data).flip()
            val indices = ByteBuffer.allocateDirect(count * 6 * Int.SIZE_BYTES).order(ByteOrder.nativeOrder())
            for (face in 0 until count) for (corner in FACE) indices.putInt(face * 4 + corner)
            indices.flip()
            val low = FloatArray(3) { Float.POSITIVE_INFINITY }
            val high = FloatArray(3) { Float.NEGATIVE_INFINITY }
            for (vertex in 0 until count * 4) for (axis in 0..2) {
                val place = vertices.getFloat(vertex * VERTEX_BYTES + axis * 4)
                low[axis] = min(low[axis], place)
                high[axis] = max(high[axis], place)
            }
            return PackedMesh3D(MESH_NAME, count * 4, count * 6, low[0], low[1], low[2], high[0], high[1], high[2], vertices, indices)
        }

        /** GameCoreC's `encodeTangentQuaternion` for a unit normal. */
        private fun tangent(x: Float, y: Float, z: Float): ShortArray {
            if (z <= -0.9999f) return shortArrayOf(Short.MAX_VALUE, 0, 0, 0)
            val scale = 1f / sqrt(2f * (1f + z))
            fun short(value: Float) = (value * 32_767f).roundToInt().coerceIn(-32_767, 32_767).toShort()
            return shortArrayOf(short(-y * scale), short(x * scale), 0, short((1f + z) * scale))
        }

        private companion object {
            const val QUAD_BYTES = 4 * VERTEX_BYTES
            val FACE = intArrayOf(0, 1, 2, 0, 2, 3)
        }
    }
}
