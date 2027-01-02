package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.PlatformScreenDoors3D.Doors
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Formation
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Stand
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.hypot

// Decision 2035: which platforms of a world have screen doors, as iOS's
// `Map3DScreenDoors.Plan` works it out. GameCore's C interface tells neither the
// real line a platform is on nor where its track runs, so both are read from the
// world as it saves itself ([GameCoreNative.saveWorld]). Nothing is written back.

/** A place in the 3D scene, metres: x east, y up, z south. */
internal data class ScenePoint(val x: Float, val y: Float, val z: Float)

/** A line the build catalog sells: its [key] (`trtc:BR`), and the name and code a line built from it has. */
internal data class CatalogLineName(val key: String, val name: String, val code: String)

/** One platform on the track. [line] is the middle of its track at the rails' height, the way its edge runs, in equal steps. */
internal data class ScreenDoorPlatform(
    val station: Long,
    val edge: Long,
    val stationX: Float,
    val stationZ: Float,
    val line: List<ScenePoint>,
    /** `null` for one without, here because the platform across from it has some. */
    val doors: Doors?,
    val formations: List<Formation>,
    val stands: Set<Stand>,
)

/** The platforms of every station that has doors somewhere, in the world's own order. */
internal data class ScreenDoorPlan(val platforms: List<ScreenDoorPlatform>) {
    companion object {
        val EMPTY = ScreenDoorPlan(emptyList())

        /** `WorldCoordinate.unitsPerMetre`. */
        const val UNITS_PER_METRE = 64f

        /** `Scene3DBuilder.railLift`: how far over the track's own height GameCoreC draws the rails. */
        const val RAIL_LIFT = 0.85f

        /** `Train.carLength`, a train's when its save leaves it out, in world units. */
        const val CAR_PITCH = 1_024L

        /** `ConstructionCosts.trackPricingLength`: what an edge's sections are counted in. */
        const val SECTION_UNITS = 1_024L

        /** `TrainTypeCatalog`'s doors a side of each car, by the code a save has. */
        val DOORS_PER_CAR = mapOf(
            "A" to 5, "B" to 4, "C" to 4, "L" to 3, "D" to 5, "APM" to 2, "MAGLEV" to 3, "SKYRAIL" to 2, "MONORAIL" to 2,
            "STEAM" to 2, "HSR" to 2, "EMU3000" to 2, "EMU100" to 1, "E200CK" to 2, "E500CK" to 2, "R100CK" to 2, "R200CK" to 2,
            "HAIFENG" to 3, "BLUE" to 2, "SHANLAN" to 3, "MINGRI" to 2, "STAR" to 2, "SUMMER" to 2, "ALISHAN" to 2, "TAROKO" to 1,
            "PUYUMA" to 1, "EMU800" to 3, "PUSHPULL" to 2, "DR3100" to 2, "DR1000" to 2, "C381" to 4, "KEIKYU1000" to 3, "JREAST20" to 4,
        )

        /**
         * The plan of the world [save] holds. A line is known by the purchase it
         * was bought with; one built from [catalog] has none, and is known by its
         * name and code. A save that cannot be read has no doors.
         * [stationPlaces], `GameCoreNative.stationsScenePos`, says where the
         * open world's first station stands in its scene (decision 2606): at
         * the origin when the world was opened with it, and kilometres away
         * from it when it has been built since.
         */
        fun of(save: ByteArray?, catalog: List<CatalogLineName>, stationPlaces: FloatArray? = null): ScreenDoorPlan {
            val world = (save?.let(SAVED::read) as? JsonValue.Object)?.obj("world") ?: return EMPTY
            return Reader(world, catalog, stationPlaces).plan()
        }

        /** What of a save is read. The rest, most of it, is passed over. */
        private val SAVED = JsonOutline.of(
            "world" to JsonOutline.of(
                "keepLeft" to JsonOutline.WHOLE,
                "acquisitions" to JsonOutline.of(
                    "kind" to JsonOutline.WHOLE, "realLine" to JsonOutline.WHOLE, "line" to JsonOutline.WHOLE, "track" to JsonOutline.WHOLE,
                ),
                "lines" to JsonOutline.of(
                    "id" to JsonOutline.WHOLE, "name" to JsonOutline.WHOLE, "code" to JsonOutline.WHOLE, "stops" to JsonOutline.WHOLE,
                    "trains" to JsonOutline.WHOLE, "ring" to JsonOutline.WHOLE, "keepsRight" to JsonOutline.WHOLE,
                ),
                "stations" to JsonOutline.of(
                    "id" to JsonOutline.WHOLE, "name" to JsonOutline.WHOLE, "point" to JsonOutline.WHOLE,
                    "depot" to JsonOutline.WHOLE, "signal" to JsonOutline.WHOLE,
                ),
                "trains" to JsonOutline.of(
                    "id" to JsonOutline.WHOLE, "type" to JsonOutline.WHOLE, "cars" to JsonOutline.WHOLE, "carPitch" to JsonOutline.WHOLE,
                ),
                "network" to JsonOutline.of(
                    "platforms" to JsonOutline.WHOLE,
                    "nodes" to JsonOutline.of("id" to JsonOutline.WHOLE, "x" to JsonOutline.WHOLE, "y" to JsonOutline.WHOLE, "z" to JsonOutline.WHOLE),
                    "edges" to JsonOutline.of(
                        "id" to JsonOutline.WHOLE, "from" to JsonOutline.WHOLE, "to" to JsonOutline.WHOLE, "curve" to JsonOutline.WHOLE,
                        "structure" to JsonOutline.WHOLE, "sections" to JsonOutline.WHOLE,
                    ),
                ),
            ),
        )
    }

    private class Reader(private val world: JsonValue.Object, catalog: List<CatalogLineName>, stationPlaces: FloatArray?) {
        private class Line(val real: String, val stops: List<Long>, val trains: List<Long>, val isRing: Boolean, val keepsRight: Boolean)
        private class Station(val name: String, val x: Long, val y: Long, val hasPlatforms: Boolean)
        private class Node(val x: Double, val y: Double, val z: Double)

        private val keepLeft = world.bool("keepLeft") == true
        private val stations = LinkedHashMap<Long, Station>()

        /** The real line whose purchase laid each edge. */
        private val laidBy = HashMap<Long, String>()

        /** The company's lines that are a real one's, bought or built from the catalog. */
        private val lines: List<Line>

        init {
            for (station in objects("stations")) {
                val point = station.obj("point") ?: continue
                stations[station.long("id") ?: continue] = Station(
                    station.string("name").orEmpty(), point.long("x") ?: continue, point.long("y") ?: continue,
                    // A depot's berths and a signal station's tracks are saved as platforms too.
                    hasPlatforms = station.bool("depot") != true && station.bool("signal") != true,
                )
            }
            val boughtAs = HashMap<Long, String>()
            for (bought in objects("acquisitions")) {
                if ((bought.string("kind") ?: "railway") != "railway") continue
                val real = bought.string("realLine") ?: continue
                bought.long("line")?.let { boughtAs[it] = real }
                for (edge in longs(bought, "track")) laidBy.putIfAbsent(edge, real)
            }
            val soldAs = catalog.associate { (it.name to it.code) to it.key }
            lines = objects("lines").mapNotNull { line ->
                val id = line.long("id") ?: return@mapNotNull null
                val real = boughtAs[id] ?: soldAs[line.string("name").orEmpty() to line.string("code").orEmpty()] ?: return@mapNotNull null
                Line(real, longs(line, "stops"), longs(line, "trains"), line.bool("ring") == true, line.bool("keepsRight") == true)
            }
        }

        private fun objects(key: String): List<JsonValue.Object> = objects(world, key)
        private fun objects(of: JsonValue.Object?, key: String) = of?.array(key).orEmpty().filterIsInstance<JsonValue.Object>()
        private fun longs(of: JsonValue.Object, key: String): List<Long> = of.array(key).orEmpty().mapNotNull { (it as? JsonValue.Number)?.value }

        /** One platform as its track runs, before it is known which way the trains stand. */
        private class Laid(val station: Long, val edge: Long, val isUnderground: Boolean, val line: List<ScenePoint>) {
            val middle: ScenePoint = line[line.size / 2]
            private val alongX: Float
            private val alongZ: Float

            init {
                val x = line.last().x - line.first().x
                val z = line.last().z - line.first().z
                val size = hypot(x, z).coerceAtLeast(1e-3f)
                alongX = x / size
                alongZ = z / size
            }

            /** How far to the right of this one [other] runs beside it, metres; `null` when it does not. */
            fun aside(other: Laid): Float? {
                if (abs(other.middle.y - middle.y) > SAME_LEVEL) return null
                if (abs(alongX * other.alongX + alongZ * other.alongZ) < ALONGSIDE) return null
                val aside = (other.middle.z - middle.z) * alongX - (other.middle.x - middle.x) * alongZ
                return aside.takeIf { abs(it) < REACH }
            }
        }

        fun plan(): ScreenDoorPlan {
            if (lines.isEmpty() || stations.isEmpty()) return EMPTY
            val callingAt = HashMap<Long, MutableList<Line>>()
            for (line in lines) for (stop in line.stops.distinct()) callingAt.getOrPut(stop, ::ArrayList) += line
            fun realLine(edge: Long, station: Long): String? = laidBy[edge] ?: callingAt[station]?.minOf { it.real }

            val network = world.obj("network")
            val onEdges = objects(network, "platforms")
                .filter { platform -> realLine(platform.long("edge") ?: 0L, platform.long("station") ?: 0L) != null }
            if (onEdges.isEmpty()) return EMPTY
            val wanted = onEdges.mapNotNullTo(HashSet()) { it.long("edge") }
            val edges = objects(network, "edges").filter { it.long("id") in wanted }.associateBy { it.long("id") }
            val ends = edges.values.flatMapTo(HashSet()) { listOf(it.long("from"), it.long("to")) }
            val nodes = objects(network, "nodes").filter { it.long("id") in ends }.associate { node ->
                node.long("id") to Node((node.long("x") ?: 0L).toDouble(), (node.long("y") ?: 0L).toDouble(), (node.long("z") ?: 0L).toDouble())
            }

            val laid = onEdges.mapNotNull { lay(it, edges, nodes) }
            val doors = laid.map { platform ->
                val real = realLine(platform.edge, platform.station) ?: return@map null
                PlatformScreenDoors3D.doors(real, stations.getValue(platform.station).name, platform.isUnderground)
            }
            val withDoors = laid.indices.filter { doors[it] != null }.mapTo(HashSet()) { laid[it].station }
            if (withDoors.isEmpty()) return EMPTY
            val formations = formations()
            val across = laid.groupBy { it.station }
            return ScreenDoorPlan(
                laid.indices.filter { laid[it].station in withDoors }.map { index ->
                    val platform = laid[index]
                    val station = stations.getValue(platform.station)
                    val real = realLine(platform.edge, platform.station)
                    ScreenDoorPlatform(
                        station = platform.station,
                        edge = platform.edge,
                        stationX = sceneX(station.x.toDouble()),
                        stationZ = sceneZ(station.y.toDouble()),
                        line = platform.line,
                        doors = doors[index],
                        formations = formations[real].orEmpty(),
                        stands = stands(platform, across.getValue(platform.station), real, callingAt[platform.station].orEmpty()),
                    )
                },
            )
        }

        /** The scene's origin (`WorldBox.sceneOrigin`), told from where the world's first station stands in it. */
        private val originX = (stations.values.firstOrNull()?.x ?: 0L) - (stationPlaces?.getOrNull(0) ?: 0f).toDouble() * UNITS_PER_METRE
        private val originY = (stations.values.firstOrNull()?.y ?: 0L) - (stationPlaces?.getOrNull(2) ?: 0f).toDouble() * UNITS_PER_METRE
        private fun sceneX(x: Double): Float = ((x - originX) / UNITS_PER_METRE).toFloat()
        private fun sceneZ(y: Double): Float = ((y - originY) / UNITS_PER_METRE).toFloat()

        private fun lay(platform: JsonValue.Object, edges: Map<Long?, JsonValue.Object>, nodes: Map<Long?, Node>): Laid? {
            val station = platform.long("station")?.takeIf { stations[it]?.hasPlatforms == true } ?: return null
            val edge = edges[platform.long("edge")] ?: return null
            val from = nodes[edge.long("from")] ?: return null
            val to = nodes[edge.long("to")] ?: return null
            val start = platform.long("start") ?: return null
            val end = platform.long("end") ?: return null
            val line = trackLine(from, to, edge.obj("curve")?.obj("cubic"), start.toDouble(), end.toDouble())
            if (line.size < 2) return null
            return Laid(station, edge.long("id") ?: return null, isTunnel(edge, start), line)
        }

        /** What carries the platform is what carries its start (`GameWorld.railwaySnapshot`). */
        private fun isTunnel(edge: JsonValue.Object, start: Long): Boolean {
            var end = 0L
            for (section in objects(edge, "sections")) {
                end += (section.long("lengths") ?: 0L) * SECTION_UNITS
                if (start < end) return section.string("kind") == "tunnel"
            }
            return edge.string("structure") == "tunnel"
        }

        /** An edge between [start] and [end] units along it: `TrackGeometry`'s straight line or cubic curve, a point every few metres. */
        private fun trackLine(from: Node, to: Node, cubic: JsonValue.Object?, start: Double, end: Double): List<ScenePoint> {
            val control1 = cubic?.obj("control1")
            val control2 = cubic?.obj("control2")
            val c1x = control1?.long("x")?.toDouble()
            val c1y = control1?.long("y")?.toDouble()
            val c2x = control2?.long("x")?.toDouble()
            val c2y = control2?.long("y")?.toDouble()
            val xs: DoubleArray
            val ys: DoubleArray
            if (c1x == null || c1y == null || c2x == null || c2y == null) {
                xs = doubleArrayOf(from.x, to.x)
                ys = doubleArrayOf(from.y, to.y)
            } else {
                val around = hypot(c1x - from.x, c1y - from.y) + hypot(c2x - c1x, c2y - c1y) + hypot(to.x - c2x, to.y - c2y)
                val pieces = (around / SAMPLE_UNITS).toInt().coerceIn(8, 1_024)
                fun at(piece: Int, a: Double, b: Double, c: Double, d: Double): Double {
                    val t = piece.toDouble() / pieces
                    val s = 1 - t
                    return s * s * s * a + 3 * s * s * t * b + 3 * s * t * t * c + t * t * t * d
                }
                xs = DoubleArray(pieces + 1) { at(it, from.x, c1x, c2x, to.x) }
                ys = DoubleArray(pieces + 1) { at(it, from.y, c1y, c2y, to.y) }
            }
            val along = DoubleArray(xs.size)
            for (at in 1 until xs.size) along[at] = along[at - 1] + hypot(xs[at] - xs[at - 1], ys[at] - ys[at - 1])
            val length = along.last()
            val first = start.coerceIn(0.0, length)
            val last = end.coerceIn(0.0, length)
            if (!(last - first >= UNITS_PER_METRE)) return emptyList()
            fun point(distance: Double): ScenePoint {
                var piece = along.indexOfFirst { it >= distance }.coerceAtLeast(1)
                while (piece < along.size - 1 && along[piece] <= along[piece - 1]) piece += 1
                val span = along[piece] - along[piece - 1]
                val share = if (span > 0) (distance - along[piece - 1]) / span else 0.0
                val height = (from.z + (to.z - from.z) * distance / length) / UNITS_PER_METRE + RAIL_LIFT
                return ScenePoint(
                    sceneX(xs[piece - 1] + (xs[piece] - xs[piece - 1]) * share), height.toFloat(),
                    sceneZ(ys[piece - 1] + (ys[piece] - ys[piece - 1]) * share),
                )
            }
            // An even number of equal steps, so the point in the middle of the list is the platform's middle.
            val steps = 2 * ceil((last - first) / (2 * SAMPLE_UNITS)).toInt().coerceIn(1, 1_000)
            return (0..steps).map { point(first + (last - first) * it / steps) }
        }

        /** The trains each real line runs, one of each kind. */
        private fun formations(): Map<String, List<Formation>> {
            val realOf = HashMap<Long, String>()
            for (line in lines) for (train in line.trains) realOf[train] = line.real
            val found = HashMap<String, LinkedHashSet<Formation>>()
            for (train in objects("trains")) {
                val real = realOf[train.long("id")] ?: continue
                val doors = DOORS_PER_CAR[train.string("type")] ?: continue
                val pitch = (train.long("carPitch") ?: CAR_PITCH) / UNITS_PER_METRE
                found.getOrPut(real, ::LinkedHashSet) += Formation(train.int("cars") ?: 1, pitch, doors)
            }
            return found.mapValues { it.value.toList() }
        }

        /**
         * Which end of [platform] the trains stand at. iOS follows each line's
         * journeys, which the save does not hold; the same answer comes from which
         * of a station's two tracks this is and the side its line runs on. At a
         * line's ends, and where that does not tell, both.
         */
        private fun stands(platform: Laid, station: List<Laid>, real: String?, calling: List<Line>): Set<Stand> {
            if (calling.isEmpty()) return emptySet()
            if (calling.any { !it.isRing && (it.stops.first() == platform.station || it.stops.last() == platform.station) }) return BOTH
            val line = calling.firstOrNull { it.real == real } ?: calling.first()
            val runsRight = if (line.keepsRight) true else if (keepLeft) false else return BOTH
            val beside = station.filter { it !== platform }.mapNotNull(platform::aside)
            val isOnRight = (beside.singleOrNull() ?: return BOTH) < 0
            return setOf(if (isOnRight == runsRight) Stand.FORWARD else Stand.BACKWARD)
        }

        private companion object {
            val BOTH = setOf(Stand.FORWARD, Stand.BACKWARD)

            /** A curve is cut into pieces about this long: 4 m. */
            const val SAMPLE_UNITS = 256.0

            /** iOS's `Map3DXRay.sameLevel` and `alongside`, and how far an island may reach. */
            const val SAME_LEVEL = 2f
            const val ALONGSIDE = 0.9f
            const val REACH = 15f
        }
    }
}

/**
 * Which members of a JSON document to keep. A save is megabytes, most of it
 * timetables and logs: what is not kept is passed over without being made.
 * An array's outline is that of each of its items.
 */
internal class JsonOutline private constructor(private val members: Map<String, JsonOutline>?) {
    /** [json] with only what this keeps, or `null` when it is not JSON as far as it was looked at. */
    fun read(json: ByteArray): JsonValue? = try {
        Scanner(json).value(this)
    } catch (_: IndexOutOfBoundsException) {
        null
    } catch (_: IllegalStateException) {
        null
    }

    private class Scanner(private val json: ByteArray) {
        private var at = 0

        private fun space() {
            while (json[at] <= ' '.code) at += 1
        }

        private fun take(byte: Char) {
            space()
            check(json[at] == byte.code.toByte())
            at += 1
        }

        /** Whether another item comes, or [close] ended them. */
        private fun goesOn(close: Char): Boolean {
            space()
            val byte = json[at++].toInt().toChar()
            check(byte == ',' || byte == close)
            return byte == ','
        }

        private fun isEmpty(close: Char): Boolean {
            space()
            if (json[at] != close.code.toByte()) return false
            at += 1
            return true
        }

        fun value(outline: JsonOutline): JsonValue {
            space()
            val start = at
            if (outline.members == null) {
                pass()
                return checkNotNull(MiniJson.parse(String(json, start, at - start, Charsets.UTF_8)))
            }
            return when (json[at].toInt().toChar()) {
                '{' -> {
                    at += 1
                    val kept = LinkedHashMap<String, JsonValue>()
                    if (!isEmpty('}')) do {
                        space()
                        val from = at + 1
                        string()
                        val name = String(json, from, at - 1 - from, Charsets.UTF_8)
                        take(':')
                        val inner = outline.members[name]
                        if (inner == null) pass() else kept[name] = value(inner)
                    } while (goesOn('}'))
                    JsonValue.Object(kept)
                }
                '[' -> {
                    at += 1
                    val items = ArrayList<JsonValue>()
                    if (!isEmpty(']')) do items += value(outline) while (goesOn(']'))
                    JsonValue.Array(items)
                }
                else -> {
                    pass()
                    JsonValue.Null
                }
            }
        }

        private fun string() {
            check(json[at] == '"'.code.toByte())
            at += 1
            while (json[at] != '"'.code.toByte()) at += if (json[at] == '\\'.code.toByte()) 2 else 1
            at += 1
        }

        /** Goes past one value, whatever is in it. */
        private fun pass() {
            space()
            var depth = 0
            do {
                when (json[at].toInt().toChar()) {
                    '"' -> string()
                    '{', '[' -> { depth += 1; at += 1 }
                    '}', ']' -> { depth -= 1; at += 1 }
                    ',', ':' -> { check(depth > 0); at += 1 }
                    else -> if (json[at] <= ' '.code) at += 1 else word()
                }
            } while (depth > 0)
        }

        private fun word() {
            while (at < json.size && json[at] > ' '.code && json[at].toInt().toChar() !in "\"{}[],:") at += 1
        }
    }

    companion object {
        val WHOLE = JsonOutline(null)
        fun of(vararg members: Pair<String, JsonOutline>) = JsonOutline(members.toMap())
    }
}
