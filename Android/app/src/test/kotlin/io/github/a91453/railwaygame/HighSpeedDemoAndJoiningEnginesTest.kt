package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.HighSpeedDemoEngine.Cubic
import io.github.a91453.railwaygame.HighSpeedDemoEngine.Span
import io.github.a91453.railwaygame.HighSpeedDemoEngine.TrackPlan
import io.github.a91453.railwaygame.HighSpeedDemoEngine.WorldPath
import io.github.a91453.railwaygame.HighSpeedDemoEngine.WorldVector
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference
import io.github.a91453.railwaygame.RealLineJoiningEngine.CorridorCuts
import io.github.a91453.railwaygame.RealLineJoiningEngine.CorridorJunction
import io.github.a91453.railwaygame.RealLineJoiningEngine.DrawnLine
import io.github.a91453.railwaygame.RealLineJoiningEngine.Joining
import io.github.a91453.railwaygame.RealLineJoiningEngine.LineRuns
import io.github.a91453.railwaygame.RealLineJoiningEngine.NodeAt
import io.github.a91453.railwaygame.RealLineJoiningEngine.OnTrack
import io.github.a91453.railwaygame.RealLineJoiningEngine.OwnEnd
import io.github.a91453.railwaygame.RealLineJoiningEngine.Piece
import io.github.a91453.railwaygame.RealLineJoiningEngine.SharedCorridor
import io.github.a91453.railwaygame.RealLineJoiningEngine.SharedCorridorSpec
import io.github.a91453.railwaygame.RealLineJoiningEngine.TrackSamples
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2204: 1:1 Android ports of two files in GamePresentation:
 *
 * - `HighSpeedDemo.swift` -> [HighSpeedDemoEngine]
 * - `RealLineJoining.swift` -> [RealLineJoiningEngine]
 *
 * 1. Source SHA-256 locks (as committed, and with comments and whitespace out);
 * 2. JDK 17, determinism and single-top-level-object checks on both engines;
 * 3. Hand-worked regressions, those of `RealLineJoiningTests.swift` among them;
 * 4. Seven Swift 6.4.4 golden sweeps: the unmodified Swift sources ran the same
 *    seeded questions, and the Yilan Line's demo laid from the app's own railway data and
 *    built edge by edge, its worlds compared by their saves' SHA-256. The High Speed Rail's demo buys its line
 *    (decision 2354): [AndroidRealLineSourceTest].
 */
class HighSpeedDemoAndJoiningEnginesTest {
    private class Rng(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun below(n: Int): Int = (next() % n.toULong()).toInt()

        /** Between [low] and [high], in sixteenths of 1. */
        fun real(low: Int, high: Int): Double = (low * 16 + below((high - low) * 16 + 1)).toDouble() / 16

        fun one(among: Int): Boolean = below(among) == 0
    }

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun swift(name: String): String = repository("Sources/GamePresentation/$name")

    private fun bare(source: String): String = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun golden(name: String, lines: List<String>, count: Int, hash: String) {
        assertEquals("$name: lines", count, lines.size)
        assertEquals("$name: SHA-256", hash, sha256(lines.joinToString("\n") + "\n"))
    }

    private fun <T> GameErrorOutcome<T>.done(): T = (this as GameErrorOutcome.Done).value

    private fun <T> GameErrorOutcome<T>.orNull(): T? = (this as? GameErrorOutcome.Done)?.value

    // region How the sweeps write what they find

    private fun bits(x: Double): String = java.lang.Long.toUnsignedString((x + 0.0).toRawBits(), 16)

    private fun bits(v: WorldVector): String = "${bits(v.x)}:${bits(v.y)}"

    private fun r(x: Double): String = roundedHalfAway(x).toLong().toString()

    private fun p(c: WorldCoordinate): String = "${c.x}:${c.y}:${c.z}"

    private fun p(c: CatalogPlanPoint): String = "${c.x}:${c.y}"

    private fun w(v: WorldVector): String = "${r(v.x * 1_000_000)}:${r(v.y * 1_000_000)}"

    private fun c(curve: TrackClearanceCurve): String = when (curve) {
        TrackClearanceCurve.Straight -> "S"
        is TrackClearanceCurve.Cubic -> "${p(curve.control1)}>${p(curve.control2)}"
    }

    /** As Swift prints an array of strings. */
    private fun quoted(list: List<String>): String = list.joinToString(", ", "[", "]") { "\"$it\"" }

    private fun plan(t: TrackPlan): String {
        val nodes = t.nodes.indices.joinToString(",") { "${r(t.distances[it])}@${p(t.nodes[it].point)}^${t.heights[it]}" }
        return "$nodes|${t.curves.joinToString(",") { c(it) }}|${t.lengths.joinToString(",")}|${t.structure.rawValue}"
    }

    private fun num(ids: List<TrackEdgeID>): String = ids.map { it.number }.toString()

    private fun range(x: Span): String = "${r(x.lower)}...${r(x.upper)}"

    private fun berth(x: TrackPlatform): String = "${x.station}/${x.edge.number}/${x.start}/${x.end}"

    private fun on(x: OnTrack): String = "${p(x.at)}~${w(x.way)}~${x.cuts}"

    private fun piece(x: Piece): String {
        fun node(at: NodeAt?) = at?.let { "${it.piece}.${it.node}" } ?: "-"
        return "${x.nodes.joinToString(",") { p(it) }} ${node(x.start)} ${node(x.end)} ${x.curves.joinToString(",") { c(it) }} " +
            "${quoted(x.distances.map(::r))} ${x.structure.rawValue} ${x.together} ${x.ground.joinToString(",") { p(it) }} " +
            "${x.crossings.orEmpty()} ${quoted(x.structures.orEmpty().map { it.rawValue })} ${x.mountain ?: "-"} ${x.startsOnTrack ?: "-"}"
    }

    private fun junction(x: CorridorJunction): String {
        fun via(v: List<CorridorJunction.Via>) = v.joinToString(",") { "${p(it.at)}~${w(it.way)}" }
        return "${x.nearIsFirst} ${x.height} ${via(x.over)} ${on(x.onFar)} ${via(x.under)} ${on(x.onNear)}"
    }

    private fun route(x: LineRoutePreference): String {
        val tracks = x.tracks.map { "${it.edge.number}${if (it.direction == TrackEdgeDirection.FORWARD) "f" else "b"}" }
        return "${x.from}>${x.to} ${quoted(tracks)} ${berth(x.platform)} ${quoted(x.alternates.map(::berth))} ${x.lane?.rawValue ?: "-"}"
    }

    // endregion

    // region Sources and hygiene

    @Test
    fun `the two Swift sources are those that were ported`() {
        val locks = mapOf(
            "HighSpeedDemo.swift" to ("afb27c79de92bc4fc898582df821307c37a6d98e411b60de00023e50ad1f7da9" to "63ac3e72ae10d06abaa30fb2515e4627af12d587c940eae7fc5f8d20c67e2e56"),
            "RealLineJoining.swift" to ("c863851d2a971e5821e5edf621f5be7cb8fba59e12907ac1df2cffe2ac6fed47" to "e234af6663a3818afdf609e36bcc6166015e0482a7065e93415ae4633e31d975"),
        )
        for ((file, lock) in locks) {
            assertEquals("$file changed: compare it with its Kotlin engine again", lock.first, sha256(swift(file)))
            assertEquals("$file (code only)", lock.second, sha256(bare(swift(file))))
        }
        // The files both read that are ported beside them, without their comments.
        assertEquals("HighSpeedTimetable.swift", "b61d4142cb82c7538980afb3af7c09b05fd88118a732b43142894bcd9f5600a0", sha256(bare(swift("HighSpeedTimetable.swift"))))
        assertEquals("HighSpeedStationTracks.swift", "34952985968f6c26a02d30f298fba0c37e496fbe447a5ffaab9ebb92f4abb20a", sha256(bare(swift("HighSpeedStationTracks.swift"))))
        assertEquals("RealLineSharedCorridor.swift", "70ca15be7b77dc15c34d3da4f7db575c6ca209f85039a4b070b6798afbbe095c", sha256(bare(swift("RealLineSharedCorridor.swift"))))
    }

    @Test
    fun `the engines keep to JDK 17 and one top level object each`() {
        val banned = listOf(
            "BreakIterator", "java.time", "java.text", "Locale", "String.format", ".format(", "Random", "currentTimeMillis", "nanoTime",
            "removeFirst()", "removeLast()", "getFirst()", "getLast()", "import android",
        )
        for (name in listOf("HighSpeedDemoEngine", "RealLineJoiningEngine")) {
            val source = repository("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$name.kt")
            for (word in banned) assertFalse("$name: $word", source.contains(word))
            val top = source.lines().filter { Regex("^(internal |private |public )?(data |sealed |enum |value )?(class|object|interface|fun|val|var|typealias)\\b.*").matches(it) }
            assertEquals(listOf("internal object $name {"), top)
        }
    }

    @Test
    fun `the constants are Swift's`() {
        val demo = swift("HighSpeedDemo.swift")
        for (line in listOf(
            "static let opensAt: Int64 = 7 * 60", "static let landAt: Int64 = 5 * 60 + 30", "static let spareSidings = ${HighSpeedDemoEngine.SPARE_SIDINGS}",
            "static let stationNames = [${HighSpeedDemoEngine.STATION_NAMES.joinToString(", ") { "\"$it\"" }}]",
        )) assertTrue(line, demo.contains(line))
        val joining = swift("RealLineJoining.swift")
        for (line in listOf(
            "(cosine: ${RealLineJoiningEngine.CROSSING_COSINE}, sine: ${RealLineJoiningEngine.CROSSING_SINE}, halfTangent: ${RealLineJoiningEngine.CROSSING_HALF_TANGENT})",
            "strides: ${RealLineJoiningEngine.FLYOVER_STRIDES}, grade: ${RealLineJoiningEngine.FLYOVER_GRADE}, steepest: ${RealLineJoiningEngine.FLYOVER_STEEPEST}",
            "static let corridorTries = ${RealLineJoiningEngine.CORRIDOR_TRIES}",
        )) assertTrue(line, joining.contains(line))
        assertEquals(420L, HighSpeedDemoEngine.OPENS_AT)
        assertEquals(330L, HighSpeedDemoEngine.LAND_AT)
        assertEquals(1_920.0, RealLineJoiningEngine.JOIN_LEAD, 0.0)
        assertEquals(Span(448.0, 3_840.0), RealLineJoiningEngine.CORRIDOR_APART)
    }

    // endregion

    // region Golden sweeps

    private fun smooth(rng: Rng, count: Int, step: Int, turn: Int): List<WorldVector> {
        var at = WorldVector(rng.real(100_000, 200_000), rng.real(100_000, 200_000))
        var way = WorldVector(rng.real(-100, 100), rng.real(1, 100)).unit
        val points = arrayListOf(at)
        repeat(count - 1) {
            way = (way + way.normal * (rng.real(-turn, turn) / 100)).unit
            at += way * rng.real(step / 2, step)
            points += at
        }
        return points
    }

    /** Swift's `stride(from: 0, through:by:)`. */
    private fun strides(through: Double, by: Double): List<Double> = generateSequence(0) { it + 1 }.map { it * by }.takeWhile { it <= through }.toList()

    @Test
    fun `golden sweep of the plan's geometry and the tracks laid along it`() {
        val rng = Rng(0x2204_0001uL)
        val out = ArrayList<String>()
        for (east in listOf(true, false)) for (islands in 0..3) for (k in 1..8) out += "off ${bits(HighSpeedDemoEngine.endTrackOffset(k, east, islands))}"
        for (tracks in 1..12) HighSpeedDemoEngine.endTrackSides(tracks).let { out += "sides ${it.east} ${it.west}" }
        for (index in 0 until 400) {
            val n = 2 + rng.below(9)
            val points = ArrayList<WorldVector>()
            repeat(n) {
                val last = points.lastOrNull()
                points += if (last != null && rng.one(6)) last else WorldVector(rng.real(0, 60_000), rng.real(0, 60_000))
            }
            points += WorldVector(61_000.0, rng.real(0, 60_000))
            val path = WorldPath(points)
            out += "path $index ${path.points.size} ${bits(path.length)}"
            val near = WorldPath.Near(path, 5_000.0)
            repeat(5) {
                val at = rng.real(-1_000, path.length.toInt() + 1_000)
                out += "at ${bits(path.point(at))} ${bits(path.tangent(at))}"
                val q = WorldVector(rng.real(-2_000, 64_000), rng.real(-2_000, 64_000))
                val found = path.nearest(q)
                out += "near ${bits(found.along)} ${bits(found.away)} ${near.nearest(q)?.let { "${bits(it.along)} ${bits(it.away)}" } ?: "-"} ${bits(path.project(q))}"
                val zone = HighSpeedDemoEngine.platformZone(path, q, 512L * (1 + rng.below(12)))
                out += "zone ${bits(zone.lower)} ${bits(zone.upper)}"
                val low = rng.real(0, path.length.toInt())
                val high = low + rng.real(0, 20_000)
                out += "cut ${path.points(low, high).joinToString(" ") { bits(it) }}"
            }
        }
        for (index in 0 until 240) {
            val path = WorldPath(smooth(rng, 6 + rng.below(30), 9_000, 45))
            val platform = rng.real(4_000, path.length.toInt() - 4_000)
            val zone = Span(platform - 2_000, platform + 2_000)
            val made = TrackPlan.along(
                path, listOf(0.0, zone.lower - 640, zone.upper + 640, path.length), listOf(zone),
                structure = if (rng.one(2)) TrackProfileStructure.SURFACE else TrackProfileStructure.ELEVATED,
                tolerance = rng.real(64, 640), longestEdge = rng.real(20_000, 200_000), heightFit = 128.0,
            )
            out += "plan $index ${plan(made)}"
            var last = 0.0
            val offsets = made.nodes.map {
                if (rng.one(3)) last = rng.real(-700, 700)
                last
            }
            val some = made.nodes.indices.filter { it == 0 || it == made.nodes.size - 1 || !rng.one(5) }
            out += "beside ${plan(TrackPlan.beside(made, some, some.map { offsets[it] }, following = index % 8 == 0))}"
        }
        repeat(16) {
            val a = WorldVector(rng.real(0, 1_000), rng.real(0, 1_000))
            val b = a + WorldVector(rng.real(20_000, 60_000), rng.real(-9_000, 9_000))
            val u = WorldVector(10.0, rng.real(-9, 9)).unit
            val v = WorldVector(10.0, rng.real(-9, 9)).unit
            val handle = (b - a).length / 3
            val offset = rng.real(200, 900)
            val main = Cubic(a, a + u * handle, b - v * handle, b)
            val found = TrackPlan.fittedHandles(main, a + u.normal * offset, u, b + v.normal * offset, v, offset, handle * rng.real(1, 1) + rng.real(-900, 900))
            out += "fit ${bits(found.first)} ${bits(found.second)} ${bits(TrackPlan.point(main, 0.375))}"
        }
        golden("geometry", out, 8_972, "c740105a45cae8c782b2c85e4295735a39631c13286212efd8146931b2f8169d")
    }

    /** The app's own copy of Taiwan's lines and stations, a demo's day, and what its stations are called. */
    private fun railways(schedule: String): HighSpeedDemoEngine.DemoRailways {
        fun file(name: String): Map<*, *> = StyleJson.parse(repository("RailwayGameApp/Resources/RealRailways/$name")) as Map<*, *>
        fun features(name: String): List<Map<*, *>> = (file(name)["features"] as List<*>).map { it as Map<*, *> }
        fun coordinate(pair: Any?): RealLineDemoRailways.Coordinate {
            val (longitude, latitude) = (pair as List<*>).map { (it as StyleJsonNumber).text.toDouble() }
            return RealLineDemoRailways.Coordinate(latitude, longitude)
        }
        fun coordinates(feature: Map<*, *>) = (feature["geometry"] as Map<*, *>)["coordinates"] as List<*>
        val names = file("station_names.json")["systems"] as Map<*, *>
        return HighSpeedDemoEngine.DemoRailways(
            RealLineDemoRailways(
                features("track_lines.geojson").mapIndexed { index, line ->
                    RealLineDemoRailways.Line(index, (line["properties"] as Map<*, *>)["name"] as String, coordinates(line).map(::coordinate))
                },
                features("track_stations.geojson").map { station ->
                    val properties = station["properties"] as Map<*, *>
                    RealLineDemoRailways.Station("${properties["sys"]}|${properties["name"]}", coordinate(coordinates(station)))
                },
            ),
            HighSpeedDemoEngine.DailySchedule(
                (file("$schedule-schedule.json")["trains"] as List<*>).map { train ->
                    train as Map<*, *>
                    HighSpeedDemoEngine.DailySchedule.Train(
                        (train["stops"] as List<*>).map { stop ->
                            stop as Map<*, *>
                            HighSpeedDemoEngine.DailySchedule.Stop(
                                stop["name"] as String, (stop["arrSec"] as StyleJsonNumber).text.toLong(), (stop["depSec"] as StyleJsonNumber).text.toLong(),
                                stop["stop"] as Boolean? ?: true,
                            )
                        },
                        train["carName"] as String?,
                    )
                },
            ),
        ) { station, language ->
            val (system, name) = station.id.split("|")
            val english = ((names[system] as Map<*, *>?)?.get(name) as Map<*, *>?)?.get("en") as String?
            when {
                language != AdvisorLanguage.ENGLISH || english == null -> name
                "_" in english -> "${english.substringBefore("_")} (${english.substringAfter("_").replace("_", " ")})"
                else -> english
            }
        }
    }

    private fun json(world: GameWorld): String = GameWorldCodableEngine.encode(world).replace("\\/", "/")

    private fun demo(schedule: String, spec: RealLineDemoSpec, languages: List<AdvisorLanguage>): List<String> {
        val out = ArrayList<String>()
        val railways = railways(schedule)
        val layout = (HighSpeedDemoEngine.layout(railways, spec) as HighSpeedDemoEngine.Outcome.Done).value
        for (line in layout.timetable.lines) {
            out += "line ${line.english} ${line.chinese} ${line.stops} ${line.positioning} ${line.sets}"
            out += line.runs.map { run -> "run ${run.from}>${run.to} ${run.times.joinToString(",") { "${it.arrival}/${it.departure}" }} ${run.days} ${run.passes}" }
            out += line.overnight.map { "set ${it.station} ${it.southbound} ${it.leaving}" }
        }
        for ((stop, zone) in layout.stops.zip(layout.platforms)) out += "stop ${stop.station.id} ${p(stop.point.plan)} ${range(zone)}"
        out += "junctions ${r(layout.junctions.north)} ${r(layout.junctions.south)}"
        out += "plan ${plan(layout.plan)}"
        out += "up ${plan(layout.up)}"
        for ((key, loop) in layout.loops.toSortedMap()) out += "loop $key ${plan(loop.down)} / ${plan(loop.up)}"
        for ((key, loop) in layout.outerLoops.toSortedMap()) out += "outer $key ${plan(loop.down)} / ${plan(loop.up)}"
        for ((key, pieces) in layout.crossovers.toSortedMap()) out += pieces.map { "cross $key ${plan(it)}" }
        for ((key, reach) in layout.turnbackReach.toSortedMap()) out += "reach $key ${range(reach)}"
        out += layout.endTracks.north.map { "north ${plan(it)}" } + layout.endTracks.south.map { "south ${plan(it)}" }
        for (depot in layout.depots) {
            out += "depot ${depot.real.english} ${r(depot.entry)} ${r(depot.deadEnd)} ${depot.serving} ${depot.southward} ${range(depot.platform)} " +
                (depot.lead?.let(::plan) ?: "-")
            out += depot.east.map { "east ${plan(it)}" } + depot.west.map { "west ${plan(it)}" }
        }
        out += layout.depotCrossovers.map { "over ${plan(it)}" }
        out += "ground ${layout.ground.size} sets ${layout.sets} cars ${layout.setCars}"
        val cost = layout.cost(HighSpeedDemoEngine.NEW_GAME_COSTS)
        val other = WorldRuleConstructionCosts(track = Money(300L), station = Money(5_000L), train = Money(70_000L), car = Money(900L))
        out += "cost ${cost.amount} ${layout.cost(over = { error("Flat: no world is asked for") }).amount} ${layout.cost(other).amount}"
        for (language in languages) {
            val world = GameWorld(HighSpeedDemoEngine.frame.bounds, GameEconomy(Money(cost.amount * 40), HighSpeedDemoEngine.NEW_GAME_COSTS))
            val built = layout.build(world, language, railways.stationName).done()
            fun track(x: HighSpeedDemoEngine.Track) = "${x.nodes.map { it.number }}${num(x.edges)}"
            out += "down ${track(built.down)}"
            out += "up ${track(built.up)}"
            out += (built.loops + built.outerLoops).map { "loops ${track(it.down)} ${track(it.up)}" }
            out += "crossovers ${num(built.crossovers)}"
            out += built.depots.map { yard ->
                "yard ${yard.station.rawValue} ${quoted(yard.berths.map(::berth))} ${yard.southward} ${yard.serving} ${quoted(yard.lines.orEmpty().map { it.toString() })}"
            }
            out += (built.sidings + built.ends).map { "side ${track(it)}" }
            out += "world ${world.network.edges.size} ${world.stations.size} ${world.trains.size} ${world.economy.balance.amount} ${sha256(json(world))}"
        }
        return out
    }

    @Test
    fun `golden sweep of the Yilan Line's demo as laid and built`() {
        golden("yilan", demo("tra-yilan", RealLineDemos.yilan, listOf(AdvisorLanguage.ENGLISH, AdvisorLanguage.TRADITIONAL_CHINESE)), 419, "182ea23c9c9cc6a339c11aaeb338e58a0267993321d2ba81dcdc12191145f490")
    }

    private data class At(val point: WorldVector, val way: WorldVector, val z: Long)

    private class Laid(val nodes: List<TrackNodeID>, val edges: List<TrackEdgeID>)

    private fun world(): GameWorld =
        GameWorld(CatalogWorldBounds(4_194_304L, 4_194_304L), GameEconomy(Money(1_000_000_000_000L), HighSpeedDemoEngine.NEW_GAME_COSTS))

    private fun lay(world: GameWorld, points: List<At>, from: TrackNodeID? = null): Laid {
        val nodes = ArrayList<TrackNodeID>()
        val edges = ArrayList<TrackEdgeID>()
        for ((index, at) in points.withIndex()) {
            if (index == 0 && from != null) {
                nodes += from
                continue
            }
            val node = GameWorldOperationsEngine.buildTrackNode(world, at.point.coordinate(at.z)).orNull() ?: return Laid(nodes, edges)
            nodes += node
            if (index == 0) continue
            val before = points[index - 1]
            val reach = (at.point - before.point).length / 3
            val curve = TrackClearanceCurve.Cubic((before.point + before.way * reach).plan, (at.point - at.way * reach).plan)
            edges += GameWorldOperationsEngine.buildTrackEdge(world, nodes[index - 1], node, curve).orNull() ?: return Laid(nodes, edges)
        }
        return Laid(nodes, edges)
    }

    private fun way(rng: Rng, count: Int, step: Int, turn: Int, slope: Int): List<At> {
        val points = smooth(rng, count, step, turn).map { it + WorldVector(1_500_000.0, 1_500_000.0) }
        var z = 0L
        return points.indices.map { index ->
            val before = points[max(0, index - 1)]
            val after = points[min(points.size - 1, index + 1)]
            if (index > 0) z += rng.below(2 * slope + 1) - slope
            At(points[index], (after - before).unit, z)
        }
    }

    private fun beside(way: List<At>, offset: Double): List<At> = way.map { At(it.point + it.way.normal * offset, it.way, it.z) }

    @Test
    fun `golden sweep of the track joined, crossed and left`() {
        val rng = Rng(0x2204_0003uL)
        val out = ArrayList<String>()
        fun say(key: String, text: String?) {
            out += "$key ${text ?: "nil"}"
        }
        for (index in 0 until 40) {
            val world = world()
            val long = index % 2 == 0
            val centre = way(rng, if (long) 24 else 5 + rng.below(5), if (long) 16_000 else 9_000, if (long) 5 else 20, if (long) 60 else 200)
            val near = lay(world, beside(centre, -160.0))
            val far = lay(world, beside(centre, if (rng.one(6)) 900.0 else 160.0))
            val track = (near.edges + far.edges).toSet()
            out += "world $index ${num(near.edges)} ${num(far.edges)}"
            for (id in track.sorted()) world.network.geometry(id)?.let { say("ground", RealLineJoiningEngine.groundCover(it).joinToString(" ") { at -> p(at) }) }
            val samples = TrackSamples(track, world)
            val cuts = CorridorCuts(world)
            val line = WorldPath(centre.map { it.point })
            repeat(24) {
                val along = rng.real(0, line.length.toInt())
                val at = line.point(along)
                val tangent = line.tangent(along)
                val heading = if (rng.one(2)) tangent else tangent.reversed
                val q = at + tangent.normal * rng.real(-420, 420)
                say("on", RealLineJoiningEngine.onTrack(q, track, world)?.let { "${p(it.at)} ${w(it.way)} ${it.edge.number}" })
                say("under", RealLineJoiningEngine.edgeUnder(q.coordinate(0L), world)?.let { "${it.edge.number} ${it.distance}" })
                val exact = RealLineJoiningEngine.onTrack(at - tangent.normal * 160.0, track, world)
                if (exact != null) say("exact", RealLineJoiningEngine.edgeUnder(exact.at, world)?.let { "${it.edge.number} ${it.distance}" })
                val lane = at + tangent.normal * rng.real(500, 4_200) * (if (rng.one(2)) 1.0 else -1.0)
                say("abreast", samples.abreast(lane, heading, 4_800.0).joinToString(" ") { "${on(it.on)} ${r(it.side)}" })
                say("pair", samples.pair(lane, heading)?.let { "${on(it.near)} ${on(it.far)} ${r(it.side)} ${r(it.apart)}" })
                val skew = (tangent * rng.real(0, 3) + tangent.normal).unit
                val path = WorldPath(listOf(at - skew * 1_600.0, at - skew * rng.real(100, 1_000), at + skew * 1_600.0))
                for (id in track.sorted()) RealLineJoiningEngine.flatCrossing(path, id, world)?.let { say("flat", "${id.number} ${r(it.along)} ${p(it.at)}") }
                if (exact != null) {
                    val across = RealLineJoiningEngine.onTrack(line.point(along + rng.real(-900, 900)) + tangent.normal * 160.0, track, world)
                    val shift = if (rng.one(5)) 80L else 0L
                    if (across != null) say("cut", "${cuts.mayBeCut(exact.at.copy(x = exact.at.x + shift), across.at)}")
                }
            }
            // Flying junctions.
            if (long) {
                for (step in 0 until 12) {
                    val along = rng.real(0, line.length.toInt())
                    val tangent = line.tangent(along)
                    val side = if (rng.one(2)) 1.0 else -1.0
                    val heading = if (rng.one(2)) tangent else tangent.reversed
                    val first = line.point(along) + tangent.normal * side * rng.real(400, 3_600)
                    val second = first - heading.normal * (if (rng.one(2)) 320.0 else -320.0)
                    val found = RealLineJoiningEngine.corridorJunction(first, second, heading, samples)
                    say("junction", found?.let(::junction))
                    if (found == null) continue
                    say("cuts", "${cuts.mayBeCut(found.onNear.at, found.onFar.at)}")
                    val like = Piece(emptyList(), null, null, emptyList(), emptyList(), TrackProfileStructure.ELEVATED, true, emptyList())
                    val made = RealLineJoiningEngine.corridorPieces(
                        found, OwnEnd((first - heading * 3_200.0).coordinate(found.height), heading, NodeAt(0, 4)),
                        OwnEnd((second - heading * 3_200.0).coordinate(found.height), heading, NodeAt(1, 5)), like,
                    )
                    say("pieces", made?.joinToString(" / ") { piece(it) })
                }
            }
            // A street the two share: off it to one side.
            val a = near.nodes.firstOrNull()?.let { world.network.node(it) }?.position
            val b = far.nodes.firstOrNull()?.let { world.network.node(it) }?.position
            if (near.nodes.size <= 2 || far.nodes.size != near.nodes.size || a == null || b == null) continue
            for (left in listOf(true, false)) {
                val along = WorldPath(beside(centre, if (left) -160.0 else 160.0).map { it.point })
                val turned = rng.real(13_000, 17_000)
                val bend = along.tangent(turned)
                val side = if (left) -1.0 else 1.0
                val traced = WorldPath(
                    strides(turned, 320.0).map { along.point(it) } +
                        (1..8).map { k -> along.point(turned) + bend * (k.toDouble() * 900) + bend.normal * (side * (k * k).toDouble() * 160) },
                )
                val split = RealLineJoiningEngine.throughSplit(
                    traced, if (left) a else b, if (left) b else a, track, listOf(WorldVector(5.0, 5.0)), world,
                )
                say(
                    "split",
                    split?.let {
                        "${p(it.first.at)} ${w(it.first.way)} ${p(it.second.at)} ${w(it.second.way)} ${num(it.crossed.sorted())} " +
                            it.path.points.joinToString(",") { at -> p(at.plan) }
                    },
                )
                if (split == null) continue
                val start = split.second.at
                val s1 = traced.nearest(WorldVector(start.plan)).along
                val nodes = (0 until 4).map { k ->
                    val at = s1 + 640 + k.toDouble() * 3_200
                    val t = traced.tangent(at)
                    traced.point(at) + t.normal * (side * (300 + k.toDouble() * 900)) to (t + t.normal * (side * 0.25)).unit
                }
                val curves = nodes.zipWithNext().mapTo(ArrayList<TrackClearanceCurve>()) { (m, n) ->
                    val reach = (n.first - m.first).length / 3
                    TrackClearanceCurve.Cubic((m.first + m.second * reach).plan, (n.first - n.second * reach).plan)
                }
                if (rng.one(3)) curves[0] = TrackClearanceCurve.Straight
                val second = Piece(
                    nodes = nodes.mapIndexed { k, at -> at.first.coordinate(start.z + k * 40L) }, start = null, end = NodeAt(0, 7), curves = curves,
                    distances = listOf(0.0, 3_200.0, 6_400.0, 9_600.0), structure = TrackProfileStructure.SURFACE, together = true, ground = listOf(CatalogPlanPoint(1L, 2L)),
                    structures = if (left) listOf(TrackProfileStructure.SURFACE, TrackProfileStructure.ELEVATED, TrackProfileStructure.TUNNEL) else null,
                    mountain = if (left) true else null,
                )
                val made = RealLineJoiningEngine.crossingFromAcross(second, split.second, split.crossed, world)
                say("across", made?.let { "${it.kept} ${piece(it.piece)} ${piece(it.piece.with(start = NodeAt(3, 1), end = null))}" })
            }
        }
        golden("tracks", out, 6_327, "dabb0695f7057c805fed084451a0c2d60db71c285bdd50df24878f1d0a545712")
    }

    @Test
    fun `golden sweep of the stations and lines joined`() {
        golden(
            "stations", stationsJoined(0x2204_0004uL, listOf("sanyoshinkansen:SY", "hanshin:HS", "hanshin:HSN", "hkmtr:TCL", "tokaidoshinkansen:TK", "thsr_sched:THSR")),
            3_112, "b6ab376a5e442fdd3b3fa5c112d037a204df2f918c03d7f9f2ed10c75e7274ba",
        )
        // Decision 2386: the two an airport line leaves, whose trains turn back on the loops.
        golden(
            "stations of the airport lines", stationsJoined(0x2386_0001uL, listOf("jrwest:R", "nankai:NK")),
            3_118, "05a6fc39676ffc49ca72eef4b07be96e801b48f9a8b2a98cad89338a5c3f76f2",
        )
    }

    private fun stationsJoined(seed: ULong, hosts: List<String>): List<String> {
        val rng = Rng(seed)
        val out = ArrayList<String>()
        fun say(key: String, text: String?) {
            out += "$key ${text ?: "nil"}"
        }
        fun berths(list: List<TrackPlatform>) = list.joinToString(" ") { berth(it) }
        fun routes(outcome: GameErrorOutcome<List<LineRoutePreference>>): String? = when (outcome) {
            is GameErrorOutcome.Done -> outcome.value.joinToString(" ; ") { route(it) }
            is GameErrorOutcome.Refused -> null.also { assertEquals(GameError.InvalidTrackGeometry, outcome.error) }
        }
        val ways = listOf(WorldVector(1.0, 0.0), WorldVector(0.0, 1.0), WorldVector(0.6, 0.8), WorldVector(0.8, -0.6), WorldVector(-0.6, 0.8))
        val depotNames = listOf("Torikai Depot", "博多綜合車輛所", "Zuoying Depot", "Somewhere")
        for (index in 0 until 90) {
            val world = world()
            fun platform(id: StationID, at: WorldVector) {
                val found = RealLineJoiningEngine.edgeUnder(at.coordinate(0L), world) ?: return
                GameWorldOperationsEngine.addTrackPlatform(world, id, found.edge, 2_000L, 9_000L)
            }
            fun station(name: String, at: WorldVector): StationID = GameWorldOperationsEngine.buildStation(world, name, at.plan).done().id
            val hostName = hosts[index % hosts.size]
            val h = ways[rng.below(ways.size)]
            val n = h.normal
            val origin = WorldVector(2_000_000.0, 2_000_000.0)
            fun at(along: Double, side: Double) = origin + h * along + n * side
            val tracks = 2 + rng.below(4)
            val gap = listOf(320.0, 640.0, 704.0)[rng.below(3)]
            val past = if (rng.one(4)) 0.0 else rng.real(6_000, 40_000)
            val track = ArrayList<List<TrackEdgeID>>()
            val heads = ArrayList<WorldCoordinate>()
            for (k in 0 until tracks) {
                val side = k * gap
                val mine = if (k < 2) past else if (rng.one(3)) past else 0.0
                val stops = (if (mine > 0) listOf(-6_000 - mine) else emptyList()) +
                    if (k > 1) listOf(-6_000.0, 6_000.0) else listOf(-6_000.0, 6_000.0, 94_000.0, 106_000.0, 194_000.0, 206_000.0)
                val laid = lay(world, stops.map { At(at(it, side), h, 0L) })
                var edges = laid.edges
                // The tracks beside the first two run together with the second.
                val last = laid.nodes.lastOrNull()
                if (k > 1 && last != null) {
                    val main = RealLineJoiningEngine.edgeUnder(at(30_000.0, gap).coordinate(0L), world)
                    val join = main?.let { GameWorldOperationsEngine.splitTrackEdge(world, it.edge, it.distance).orNull() }
                    val curve = TrackClearanceCurve.Cubic(at(14_000.0, side).plan, at(22_000.0, gap).plan)
                    join?.let { GameWorldOperationsEngine.buildTrackEdge(world, last, it, curve).orNull() }?.let { edges = edges + it }
                }
                track += edges
                laid.nodes.firstOrNull()?.let { world.network.node(it) }?.let { heads += it.position }
            }
            val hostEdges = world.network.edges.mapTo(HashSet()) { it.id }
            val ids = listOf("博多", "新大阪", "左營").mapIndexed { k, name ->
                val along = k * 100_000.0
                val id = station(name, at(along, if (k == 0) rng.real(-9_000, 9_000) else 0.0))
                for (t in 0 until (if (k == 0) tracks else 2)) platform(id, at(along, t * gap))
                id
            }
            val guestEdges = ArrayList<TrackEdgeID>()
            for (t in 0 until 2) {
                if (heads.size <= t) continue
                val node = world.network.nodes.firstOrNull { it.position == heads[t] }?.id ?: continue
                val start = -(if (heads[0] == at(-6_000 - past, 0.0).coordinate(0L)) 6_000 + past else 6_000.0)
                val laid = lay(world, listOf(start, start - 40_000, start - 52_000, start - 90_000, start - 102_000).map { At(at(it, t * gap), h.reversed, 0L) }, node)
                if (!rng.one(6)) guestEdges += laid.edges
            }
            val own = guestEdges.toSet()
            val guestIDs = listOf(46_000.0, 96_000.0).mapIndexed { k, along ->
                val start = 6_000 + past
                val id = station(listOf("青衣", "欣澳")[k], at(-start - along, 0.0))
                for (t in 0 until 2) platform(id, at(-start - along, t * gap))
                id
            }
            val depot = station(depotNames[rng.below(4)], at(50_000.0, 9_000.0))
            world.keepLeft = rng.one(2)
            val hostLine = GameWorldOperationsEngine.createLine(world, "Host", if (rng.one(2)) ids else ids.reversed()).done().id
            val guestStops = listOf(ids[0]) + guestIDs
            val guestLine = GameWorldOperationsEngine.createLine(world, "Guest", guestStops.reversed()).done().id
            val hostStops = GameWorldEngine.line(world, hostLine)!!.stops
            val asRoutes = ArrayList<LineRoutePreference>()
            for (a in 0 until 2) {
                for ((from, to) in listOf(a to a + 1, a + 1 to a)) {
                    val all = world.network.platformsOf(hostStops[to])
                    if (all.isEmpty() || rng.one(7)) continue
                    val first = all[rng.below(min(2, all.size))]
                    asRoutes += LineRoutePreference(from, to, platform = first, alternates = if (rng.one(5)) all.filter { it != first }.take(1) else emptyList())
                }
            }
            val set = GameWorldOperationsEngine.setLineRoutePreferences(world, hostLine, asRoutes) is GameErrorOutcome.Done
            out += "host $index $hostName $tracks ${track.map { num(it) }} ${quoted(heads.map { p(it) })} ${num(guestEdges)} $set"
            world.acquisitions = arrayListOf(
                LineAcquisitionEngine.LineAcquisition.railway(hostName, hostLine.rawValue, 0L, Money(1L), track = if (rng.one(9)) null else hostEdges.sorted()),
            )
            if (own.isNotEmpty()) {
                val name = if (rng.one(2)) "hkmtr:AEL" else "kyushushinkansen:KS"
                world.acquisitions += LineAcquisitionEngine.LineAcquisition.railway(name, guestLine.rawValue, 0L, Money(1L), track = own.sorted())
            }
            GameWorldEngine.line(world, hostLine)!!.depots = listOf(depot)

            for (k in 0 until 3) {
                val q = at(rng.real(-8_000, 8_000) + k * 100_000.0, rng.real(-4_000, 30_000))
                val next = at((if (rng.one(2)) 1.0 else -1.0) * rng.real(50_000, 90_000) + k * 100_000.0, rng.real(-60_000, 60_000))
                say(
                    "leave",
                    RealLineJoiningEngine.leavingNode(q, next, world)?.let {
                        "${it.station.rawValue} ${p(it.node)} ${w(it.way)} ${p(it.across.node)} ${w(it.across.way)} ${it.across.onward.number} ${it.onward.number}"
                    },
                )
            }
            // The host's own ends are free only before the guest is laid.
            val alone = world.deepCopy()
            for (edge in guestEdges.reversed()) GameWorldOperationsEngine.removeTrackEdge(alone, edge)
            for ((k, on) in listOf(null, hostEdges, track[0].toSet()).withIndex()) {
                for ((free, there) in listOf(false to world, true to alone)) {
                    val found = RealLineJoiningEngine.continuingNode(at(rng.real(-3_000, 3_000), 0.0), at(-90_000.0, rng.real(-20_000, 20_000)), there, on)
                    say("on $k $free", found?.let { "${it.station.rawValue} ${p(it.node)} ${w(it.way)} ${it.inbound?.let { at -> p(at) } ?: "-"}" })
                }
            }
            for (id in ids) say("ends", berths(RealLineJoiningEngine.platformsAtJoinedEnd(id, hostLine, world)))
            for ((k, head) in heads.withIndex()) say("walk", RealLineJoiningEngine.leavingWalk(head, hostName, guestIDs[0], 2, 1, world)?.let { "$k ${route(it)}" })
            for (keeping in listOf(true, false)) {
                val first = Joining(hostName, 0, heads[0], if (rng.one(2) && heads.size > 1) heads[1] else null)
                say("routes0", routes(RealLineJoiningEngine.routesOnTrack(first, guestStops, world, keeping)))
                for (stop in 1..2) {
                    val stations = (if (stop == 2) listOf(ids[2], ids[1], ids[0]) else listOf(ids[1], ids[0])) + guestIDs
                    fun end(t: Int) = at(-6_000.0, t * gap).coordinate(0L)
                    val joins = Joining(hostName, stop, end(0), if (rng.one(3)) null else end(if (rng.one(6)) 9 else 1))
                    say("routes", routes(RealLineJoiningEngine.routesOnTrack(joins, stations, world, keeping)))
                }
            }
            say("turnbacks", berths(RealLineJoiningEngine.amagasakiTurnbacks(world, ids[0])))
            say("running", RealLineJoiningEngine.lineRunning(hostLine, world)?.let { "${it.id.rawValue}" })
            say("runningGuest", RealLineJoiningEngine.lineRunning(guestLine, world)?.let { "${it.id.rawValue}" })
            val guest = GameWorldEngine.line(world, guestLine)!!
            val line = GameWorldEngine.line(world, hostLine)!!
            for (first in listOf(emptyList(), listOf("青衣"), listOf("博多", "欣澳"))) say("passes", "${RealLineJoiningEngine.passes(guest, own, hostEdges, world, first)}")
            say("passesHost", "${RealLineJoiningEngine.passes(line, hostEdges, own, world)}")
            for (name in listOf("新大阪", "博多", "左營")) {
                say("stabling", RealLineJoiningEngine.depotsStabling(name, hostLine, world).joinToString(",") { "${it.rawValue}" })
            }
            // Kept to its own platforms, by lane.
            val asked = ArrayList<LineRoutePreference>()
            repeat(6) {
                val to = rng.below(4)
                val all = world.network.platformsOf(ids[if (to < 3) to else 0])
                if (all.isNotEmpty()) {
                    asked += LineRoutePreference(
                        (to + 1) % 3, to, platform = all[rng.below(all.size)], alternates = if (rng.one(5)) listOf(all[0]) else emptyList(),
                        lane = listOf(null, LineRunsEngine.RunLane.LOCAL, LineRunsEngine.RunLane.EXPRESS)[rng.below(3)],
                    )
                }
            }
            say("kept", RealLineJoiningEngine.keptToOwnPlatforms(asked, ids, world.network).joinToString(" ; ") { route(it) })
            val turning = line.copy(runs = List(8) { LineRunsEngine.LineRun(rng.below(4), rng.below(4), listOf(LineRunsEngine.LineRunTime(0L, 0L))) })
            say("turning", "${ids.map { RealLineJoiningEngine.runsTurning(it, turning) }}")
        }
        return out
    }

    private fun solution(s: SharedCorridor.Solution): String {
        fun place(x: SharedCorridor.Place?) = x?.let { "${r(it.lineAlong)} ${r(it.hostAlong)} ${p(it.point.plan)} ${w(it.way)} ${r(it.gap)}" } ?: "-"
        fun issue(x: SharedCorridor.Issue) = when (x) {
            is SharedCorridor.Issue.UnknownStation -> "unknown ${x.name}"
            is SharedCorridor.Issue.TracesNeverMeet -> "never ${x.after} ${x.before}"
            SharedCorridor.Issue.Backwards -> "backwards"
            is SharedCorridor.Issue.Apart -> "apart ${r(x.lineAlong)} ${r(x.by)}"
            is SharedCorridor.Issue.CallOutside -> "outside ${x.name}"
        }
        return "${place(s.merge)} | ${place(s.diverge)} | ${r(s.from)} ${r(s.to)} ${quoted(s.sharedStops)} ${r(s.widest)} ${quoted(s.issues.map(::issue))}"
    }

    @Test
    fun `golden sweep of the stretches two lines share`() {
        val rng = Rng(0x2204_0005uL)
        val out = ArrayList<String>()
        fun say(key: String, text: String?) {
            out += "$key ${text ?: "nil"}"
        }
        // Decisions 2416 and 2612: Haruka on the Hanwa Line's track and the JR Kyoto Line's, declared after the sweep was taken.
        val swept = SharedCorridorSpec.DECLARED.filterNot { it.line == "jrwest:HRK" && it.host in setOf("jrwest:A", "jrwest:R") }
        assertEquals(listOf("jrwest:A", "jrwest:R"), (SharedCorridorSpec.DECLARED - swept).map { it.host })
        for (spec in swept) {
            val overtaking = spec.overtaking.map { "${it.station} ${it.through} ${it.stopping}" }
            say("spec", "${spec.line} ${spec.host} ${spec.tracks} ${quoted(spec.calls)} ${quoted(spec.junctionStops)} ${quoted(overtaking)}")
        }
        for (line in listOf("hkmtr:AEL", "nagasakitram:5", "jrwest:HRK", "x:Y")) say("one", swept.singleOrNull { it.line == line }?.host)
        repeat(300) {
            val host = WorldPath(smooth(rng, 20, 9_000, 12))
            val a = rng.real(10_000, 40_000)
            val b = a + rng.real(20_000, 70_000)
            val off = rng.real(-1_200, 1_200)
            val points = strides(min(host.length, b + 30_000), 2_000.0).map { d ->
                val far = maxOf(0.0, a - d, d - b)
                host.point(d) + host.tangent(d).normal * (off + far * 0.5)
            }
            val line = WorldPath(if (rng.one(8)) points.reversed() else points)
            val bounds = listOf(0.0, a, a + (b - a) * 0.4, a + (b - a) * 0.6, b, min(host.length, b + 30_000))
            val lineStops = listOf("A", "B", "C", "D", "E").mapIndexed { k, name ->
                name to host.point(rng.real(bounds[k].toInt(), max(bounds[k] + 1, bounds[k + 1]).toInt())) + WorldVector(rng.real(-600, 600), 0.0)
            }
            val hostStops = listOf("C", "F", "G", "H").map { it to host.point(rng.real(0, host.length.toInt())) }
            fun any(names: List<String>) = if (rng.one(12)) listOf("C", "F", "G", "Z")[rng.below(4)] else names[rng.below(names.size)]
            fun kind(low: List<String>, high: List<String>): SharedCorridorSpec.Junction = when (rng.below(6)) {
                0 -> SharedCorridorSpec.Junction.LineStart
                1 -> SharedCorridorSpec.Junction.LineEnd
                2 -> SharedCorridorSpec.Junction.Past(any(low))
                3 -> SharedCorridorSpec.Junction.Before(any(high))
                else -> SharedCorridorSpec.Junction.TracesMeet(any(low), any(high))
            }
            val merge = kind(listOf("A", "B"), listOf("B", "C"))
            val diverge = kind(listOf("C", "D"), listOf("D", "E"))
            val spec = SharedCorridorSpec("x:L", "x:H", merge, diverge, calls = if (rng.one(3)) listOf("C", "G") else emptyList())
            say("solve", solution(SharedCorridor.solve(spec, DrawnLine(line, lineStops), DrawnLine(host, hostStops), rng.real(1_000, 4_000), rng.real(0, 3_000))))
        }
        // The Airport Express laid onto the Tung Chung Line's track, Haruka onto the Kansai Airport Line's.
        for (index in 0 until 24) {
            val world = world()
            world.blockSections = index != 3
            val centre = way(rng, 70, 12_000, 3, 30)
            val near = lay(world, beside(centre, -160.0))
            val far = lay(world, beside(centre, 160.0))
            val host = WorldPath(centre.map { it.point })
            val parts = rng.real(host.length.toInt() - 120_000, host.length.toInt() - 60_000)
            val side = if (rng.one(2)) 1.0 else -1.0
            val off = side * rng.real(900, 1_500)
            val ends = index % 4 == 1
            val path = WorldPath(
                strides(host.length - 2_000, 1_600.0).map { d ->
                    host.point(d) + host.tangent(d).normal * (off + side * (if (ends) 0.0 else max(0.0, d - parts) * 0.4))
                },
            )
            val id = if (ends) "jrwest:HRK" else "hkmtr:AEL"
            val hostID = if (ends) "jrwest:S" else "hkmtr:TCL"
            val stops = if (ends) listOf("天王寺", "日根野", "關西機場") else listOf("香港", "九龍", "青衣", "欣澳", "機場")
            val hostStops = if (ends) listOf("日根野", "臨空城", "關西機場") else listOf("香港", "青衣", "欣澳", "東涌")
            val first = rng.real(30_000, 60_000)
            val along = if (ends) listOf(4_000.0, first, path.length - 4_000) else listOf(4_000.0, first / 2, first, parts - 40_000, path.length - 4_000)
            val hostAlong = if (ends) listOf(first, parts, host.length - 9_000) else listOf(4_000.0, first, parts - 40_000, host.length - 1_000)
            val stations = listOf("a" to 9_000L, "b" to 90_000L).map { (name, x) -> GameWorldOperationsEngine.buildStation(world, name, CatalogPlanPoint(x, 9_000L)).done().id }
            val hostLine = GameWorldOperationsEngine.createLine(world, "Host", stations).done().id
            if (index != 5) {
                world.acquisitions = arrayListOf(
                    LineAcquisitionEngine.LineAcquisition.railway(hostID, hostLine.rawValue, 0L, Money(1L), track = (near.edges + far.edges).sorted()),
                )
            }
            val drawn = mapOf(
                id to DrawnLine(path, stops.zip(along.map { path.point(it) })), hostID to DrawnLine(host, hostStops.zip(hostAlong.map { host.point(it) })),
            )
            val spans = along.mapIndexed { k, d ->
                if (k == 3) Span(path.length - 9_000, path.length - 8_000) else Span(max(0.0, d - 3_000), min(path.length, d + 3_000))
            }
            val busy = if (rng.one(5)) listOf(Span(first + 60_000, first + 61_000)) else listOf(Span(100.0, 200.0), Span(path.length - 5_000, path.length - 4_500))
            // What iOS's `RealBranchLine` says of the two.
            val line = RealLineJoiningEngine.CorridorLine(id, isDoubleTrack = true, keepsRight = false, platformLength = if (ends) 7_168L else 3_072L, stops = stops)
            val made = RealLineJoiningEngine.corridorPlans(
                line, path, spans, busy, second = Span(2_000.0, path.length - 2_000), ramp = 6_400.0, world = world, hostKeepsRight = { false },
                drawn = drawn::get, sharesCorridors = index != 7,
            ).singleOrNull()
            out += "asked $id ${line.isDoubleTrack} ${line.keepsRight} ${line.platformLength} ${near.edges.size} ${far.edges.size}"
            say(
                if (ends) "planEnds" else "plan",
                made?.let { "${it.chain.single().line} ${r(it.from)} ${r(it.to)} ${junction(it.merge)} / ${it.diverge?.let(::junction) ?: "-"}" },
            )
        }
        // Overnight on its own track, and more tracks at a shared end.
        fun table(counts: Map<String, Int>) = counts.toSortedMap().entries.joinToString(" ") { "${it.key}=${it.value}" }
        repeat(200) {
            val stops = listOf("A", "B", "C", "D", "E", "F").take(1 + rng.below(6))
            val overnight = HashMap<String, Int>()
            val tracks = HashMap<String, Int>()
            for (name in stops) {
                if (rng.one(2)) overnight[name] = 1 + rng.below(5)
                if (rng.one(2)) tracks[name] = 1 + rng.below(4)
            }
            val full = LineRuns(listOf("A", "F"), overnight)
            say("standing", table(RealLineJoiningEngine.overnightOnOwnTrack(full, if (rng.one(9)) emptyList() else stops, tracks, elsewhere = rng.below(5))))
        }
        val sides = mapOf("紅樹林" to 6, "崁頂" to 3, "X" to 6)
        say("sides", "${sides.values.toList()}")
        for (index in 0 until 120) {
            val ends = listOf(listOf("紅樹林", "崁頂"), listOf("崁頂", "紅樹林"), listOf("紅樹林", "X"), listOf("X", "X"))[rng.below(4)]
            val overnight = HashMap<String, Int>()
            val tracks = HashMap<String, Int>()
            val theirs = HashMap<String, Int>()
            for (name in ends.toSortedSet()) {
                if (!rng.one(3)) overnight[name] = rng.below(5)
                if (!rng.one(3)) tracks[name] = 1 + rng.below(6)
                if (!rng.one(3)) theirs[name] = rng.below(6)
            }
            val joined = RealLineJoiningEngine.joinedTracks("ntdlrt:V", LineRuns(ends, overnight, tracks), green(sides, LineRuns(listOf("紅樹林", "Q"), theirs).takeIf { index % 10 != 0 }))
            say("joined", table(joined.tracks))
        }
        // Decision 2305 declared Nankai's Airport Line and JR's on each other's track: two lines more, the rest as it was.
        golden("corridors", out.filterNot { it.startsWith("spec ") && "nankai:NKA" in it }, 677, "0e3587aa5b78ef26f40ee36c67e69c8d3344511e8321f0aef1f0be75cf6d9e46")
        golden("corridors with the bridge", out, 679, "9f75ec442ed963b0009d0610ef4ce124ddcee0b7c823342e451d915b06b28b0c")
    }

    /**
     * Decision 2305: the turnouts onto a track between a line's two, the heights it is held under the track passing over
     * it, the other platform of its own at a stop that names one, and the way along the stretch the two share.
     */
    @Test
    fun `golden sweep of the bridge two companies share`() {
        val rng = Rng(0x2305_0001uL)
        val out = ArrayList<String>()
        for (index in 0 until 40) {
            val world = world()
            val centre = way(rng, 24, 16_000, if (index % 2 == 0) 3 else 1, if (index % 2 == 0) 40 else 0)
            val near = lay(world, beside(centre, -160.0)).edges
            val far = lay(world, beside(centre, 160.0)).edges
            out += "world $index ${near.size} ${far.size}"
            val samples = TrackSamples((near + far).toSet(), world)
            val line = WorldPath(centre.map { it.point })
            repeat(24) {
                val along = rng.real(0, line.length.toInt())
                val at = line.point(along)
                val tangent = line.tangent(along)
                val heading = if (rng.one(2)) tangent else tangent.reversed
                val side = if (rng.one(2)) 1.0 else -1.0
                val first = at + tangent.normal * (side * rng.real(420, 860))
                val second = at - tangent.normal * (side * rng.real(420, 860))
                val secondWay = (heading + heading.normal * (rng.real(-4, 4) / 100)).unit
                val made = RealLineJoiningEngine.corridorTurnouts(first, second, heading, secondWay, samples, isOnlyAtNodes = rng.one(2))
                out += "turnout " + (made?.let { "${it.nearIsFirst} ${it.height} ${it.over.size} ${on(it.onFar)} ${it.under.size} ${on(it.onNear)}" } ?: "nil")
            }
            val off = rng.real(-700, 700)
            val start = rng.real(0, (line.length / 2).toInt())
            val under = RealLineJoiningEngine.corridorUnder(samples, WorldPath(beside(centre, off).map { it.point }), start)
            out += "under ${under.size} " + under.joinToString(",") { "${r(it.range.lower)} ${r(it.low)} ${r(it.high)}" }
            // A line at three stations, one platform named: another of its own there, none where only the other's is.
            val stops = listOf(2, 8, 14)
            val stations = stops.map { GameWorldOperationsEngine.buildStation(world, "S$it", centre[it].point.plan).done().id }
            for ((stop, k) in stops.withIndex()) for (track in listOf(near, far)) {
                if (!rng.one(5) && k < track.size) GameWorldOperationsEngine.addTrackPlatform(world, stations[stop], track[k], 1_000L, 4_000L)
            }
            val track = (near + far).filter { !rng.one(3) }.toSet()
            val asked = ArrayList<LineRoutePreference>()
            repeat(4) {
                val to = rng.below(3)
                val all = world.network.platformsOf(stations[to])
                if (all.isNotEmpty()) asked += LineRoutePreference((to + 1) % 3, to, platform = all[rng.below(all.size)])
            }
            val kept = RealLineJoiningEngine.keptToOwnPlatforms(asked, stations, world.network, track)
            out += "kept " + kept.joinToString(" ; ") { "${it.from}>${it.to} ${it.platform.edge.number} ${it.alternates.map { x -> x.edge.number }}" }
        }
        // The lane of the stretch the two lines share, over a way a little off the other's.
        val nankai = OverseasMapsEngine.lanes("nankai:NKA").first { it.shared != null }
        val lane = RealLineAcquisitionGeometry.Lane(nankai.beside, nankai.offset, nankai.turnCosine, nankai.sharesIslands, nankai.shared)
        for (index in 0 until 48) {
            val points = (0..50).map { CatalogWorldVector(it * 20_000.0, it * it * 16.0) }
            val a = rng.real(-3_000, 3_000)
            val b = rng.real(-2_000, 2_000)
            val way = points.mapIndexed { k, q -> CatalogWorldVector(q.x, q.y + (a + b * k / 50)) }
            val from = rng.real(150_000, 250_000)
            val to = rng.real(600_000, 900_000)
            val side = if (index % 2 == 0) 1.0 else -1.0
            val islands = listOf(
                RealLineAcquisitionGeometry.Island(from, side * 704), RealLineAcquisitionGeometry.Island(to, side * rng.real(300, 1_600)),
            )
            val moved = RealLineAcquisitionGeometry.keptInLane(
                RealLineAcquisitionGeometry.Path(way), RealLineAcquisitionGeometry.Path(points), lane, side * 1_600, islands, 5_120.0,
                if (index % 6 == 5) null else from..to,
            ).points
            out += "lane ${moved.size} " + moved.indices.step(16).joinToString(" ") { "${r(moved[it].x)}:${r(moved[it].y)}" }
        }
        golden("bridge", out, 1_128, "5c6dafac2f972c4c14831be17d555e3e7aecc19a15329ebaad35f1ccde1615f6")
    }

    /** The Green Mountain Line, whose Hongshulin the Blue Coast Line's trains run on to. */
    private fun green(sides: Map<String, Int>, theirs: LineRuns?, first: Boolean = true) = object : RealLineJoiningEngine.LineEnds {
        override fun isLaidFirst(line: String) = first

        override fun leaving(line: String) = listOf("ntdlrt:VB")

        override fun runs(other: String, line: String) = theirs

        override fun sideTracks(line: String, name: String, isFirst: Boolean) = sides.getValue(name)
    }

    // endregion

    // region Hand-worked regressions

    private val metre = 64L

    /** A straight track along the plan's x from ([x], [y]), so many [metres] long. */
    private fun straight(world: GameWorld, x: Long, y: Long, metres: Long): TrackEdgeID {
        val a = GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(x, y)).done()
        val b = GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(x + metres * metre, y)).done()
        return GameWorldOperationsEngine.buildTrackEdge(world, a, b).done()
    }

    /** `testCorridorCutsScreenBeforePricingAndIsolateEachTrial`. */
    @Test
    fun `corridor cuts look before they price, and no trial sees another`() {
        val world = world()
        fun point(metres: Long, y: Long = 0L) = WorldCoordinate(4_096 + metres * metre, 4_096 + y * metre)
        val edge = straight(world, 4_096L, 4_096L, 240L)
        var copies = 0
        val cuts = CorridorCuts(world) {
            copies += 1
            RealLineJoiningEngine.pricingCopy(it)
        }
        assertTrue(cuts.mayBeCut(point(0L), point(240L)))
        assertFalse(cuts.mayBeCut(point(60L, 2L), point(120L)))
        assertFalse(cuts.mayBeCut(point(1L), point(120L)))
        assertFalse(cuts.mayBeCut(point(0L), point(239L)))
        assertEquals(0, copies)
        assertTrue("the first cut supplies the second node", cuts.mayBeCut(point(60L, 1L), point(60L)))
        assertTrue(cuts.mayBeCut(point(0L), point(60L)))
        val byItself = CorridorCuts(world)
        for (direction in listOf(1L, -1L)) {
            for (step in 0 until RealLineJoiningEngine.CORRIDOR_TRIES) {
                val x = 120 + direction * step
                val near = point(x, if (step == 0) 1L else 0L)
                val far = point(x + direction * (if (step % 2 == 0) 1L else 40L))
                assertEquals("$direction $step", step % 2 != 0, cuts.mayBeCut(near, far))
                assertEquals("$direction $step", step % 2 != 0, byItself.mayBeCut(near, far))
            }
        }
        assertEquals(1, copies)
        assertEquals(listOf(edge), world.network.edges.map { it.id })
    }

    /** `testCorridorSamplesKeepTheFirstTieAndTheMinimumCutDistance`. */
    @Test
    fun `corridor samples keep the first tie and the least cut distance`() {
        val world = world()
        val edge = straight(world, 4_096L, 4_096L, 120L)
        val samples = TrackSamples(setOf(edge), world)
        fun sample(distance: Long) = samples.abreast(WorldVector((4_096 + distance).toDouble(), 4_096.0), WorldVector(1.0, 0.0), metre.toDouble()).first().on
        val minimum = GameWorldEngine.MINIMUM_SPLIT_PIECE
        assertFalse(sample(minimum - metre / 8).cuts)
        val tied = sample(minimum + metre / 16)
        assertEquals("halfway between fine samples, keep the earlier one", 4_096 + minimum, tied.at.x)
        assertTrue(tied.cuts)
    }

    /** `testOnTrackBreaksExactDistanceTiesDeterministicallyByTrackEdgeID`. */
    @Test
    fun `the lowest edge ID wins an exact tie, whatever the set's order`() {
        val world = world()
        val lowerA = straight(world, 4_096L, 4_096L, 120L)
        val higherA = straight(world, 4_096L, 4_096L + 5 * metre, 120L)
        val lowerB = straight(world, 4_096L, 12_288L + 5 * metre, 120L)
        val higherB = straight(world, 4_096L, 12_288L, 120L)
        for (extra in 0 until 16) {
            val padding = List(extra) { TrackEdgeID(1_000L + it) }
            for ((y, pair) in listOf(4_096.0 to listOf(lowerA, higherA), 12_288.0 to listOf(lowerB, higherB))) {
                val middle = WorldVector(4_096.0 + 60 * metre, y + 160)
                for (order in listOf(pair + padding, (pair.reversed() + padding).reversed())) {
                    assertEquals(pair[0], RealLineJoiningEngine.onTrack(middle, LinkedHashSet(order), world)?.edge)
                }
            }
        }
    }

    @Test
    fun `joined tracks are left alone for a line laid after another`() {
        val runs = LineRuns(listOf("紅樹林", "崁頂"), mapOf("紅樹林" to 4), mapOf("紅樹林" to 6))
        val sides = mapOf("紅樹林" to 6, "崁頂" to 6)
        val theirs = LineRuns(listOf("紅樹林", "Q"), mapOf("紅樹林" to 3))
        assertEquals(runs, RealLineJoiningEngine.joinedTracks("ntdlrt:V", runs, green(sides, theirs, first = false)))
        assertEquals(mapOf("紅樹林" to 7), RealLineJoiningEngine.joinedTracks("ntdlrt:V", runs, green(sides, theirs)).tracks)
        val none = LineRuns(emptyList())
        assertEquals(none, RealLineJoiningEngine.joinedTracks("ntdlrt:V", none, green(sides, theirs)))
    }

    @Test
    fun `a corridor is not laid onto a four track host`() {
        assertEquals(listOf("hkmtr:TCL"), RealLineJoiningEngine.corridorSpecs("hkmtr:AEL").map { it.host })
        assertEquals(emptyList<SharedCorridorSpec>(), RealLineJoiningEngine.corridorSpecs("hkmtr:AEL") { it == "hkmtr:TCL" })
        // Decision 2612: but one said to run on its fast pair is.
        assertEquals(listOf("jrwest:A", "jrwest:R", "jrwest:S"), RealLineJoiningEngine.corridorSpecs("jrwest:HRK") { it == "jrwest:A" }.map { it.host })
    }

    /** `testTheJunctionsOntoTheOuterTwoOfFourTracks`, the same rows. */
    @Test
    fun `the junctions onto the outer two of four tracks`() {
        val world = GameWorld(CatalogWorldBounds(524_288L, 524_288L), GameEconomy(Money(1_000_000_000L), HighSpeedDemoEngine.NEW_GAME_COSTS))
        fun centre(i: Int): At {
            val x = i.toDouble()
            return At(WorldVector(50_000 + 9_600 * x, 50_000 + 60 * x * x), WorldVector(9_600.0, 120 * x).unit, 0L)
        }
        fun track(vararg nodes: Int, offset: (Int) -> Double) =
            lay(world, nodes.map { i -> centre(i).let { At(it.point + it.way.normal * (offset(i) * metre), it.way, it.z) } }).edges
        fun isStation(i: Int) = i in 9..11
        val edges = track(0, 3, 7, 9, 11, 14, 18, 24) { if (isStation(it)) 11.0 else 5.0 } + track(0, 5, 10, 15, 24) { 0.0 } +
            track(0, 6, 12, 24) { -5.0 } + track(0, 4, 8, 9, 11, 13, 17, 24) { if (isStation(it)) -16.0 else -10.0 }
        assertEquals(21, edges.size)
        val samples = TrackSamples(edges.toSet(), world, isOuterPair = true)
        val rows = ArrayList<String>()
        for ((i, onward) in listOf(1 to true, 3 to true, 10 to true, 22 to false, 14 to false)) for (side in listOf(-26.0, 26.0)) {
            val on = centre(i)
            val first = on.point + on.way.normal * (side * metre)
            val second = first - on.way.normal * (5.0 * metre)
            for (atNodes in listOf(true, false)) {
                val found = RealLineJoiningEngine.corridorJunction(first, second, if (onward) on.way else on.way.reversed, samples, atNodes = atNodes)
                rows += "$i ${side.toInt()} $atNodes " + (
                    found?.let {
                        "${it.nearIsFirst} ${it.height} near ${p(it.onNear.at)} after ${it.under.size} ${it.under.lastOrNull()?.let { via -> p(via.at) } ?: "-"} " +
                            "far ${p(it.onFar.at)} after ${it.over.size} ${it.over.lastOrNull()?.let { via -> p(via.at) } ?: "-"}"
                    } ?: "-"
                )
            }
        }
        assertEquals(
            """
            1 -26 true -
            1 -26 false true 0 near 93160:50572:0 after 7 91041:50135:0 far 129060:54653:0 after 14 123938:54313:0
            1 26 true -
            1 26 false false 0 near 93148:51532:0 after 7 90995:51736:0 far 129304:53390:0 after 14 124194:52619:0
            3 -26 true true 0 near 126864:53203:0 after 11 124762:52675:0 far 155504:57957:0 after 16 150375:57591:0
            3 -26 false true 0 near 112336:51887:0 after 7 110225:51399:0 far 148073:56971:0 after 14 142910:56651:0
            3 26 true false 0 near 117172:53259:0 after 8 115010:53394:0 far 155739:56246:0 after 16 150741:55252:0
            3 26 false false 0 near 112292:52847:0 after 7 110130:52996:0 far 148394:55271:0 after 14 143308:54314:0
            10 -26 true -
            10 -26 false true 0 near 176751:59810:0 after 7 174692:59149:0 far 212747:67571:0 after 14 207663:66836:0
            10 26 true false 0 near 184345:62075:0 after 9 182175:62029:0 far 213333:66714:0 after 14 208069:65288:0
            10 26 false -
            22 -26 true true 0 near 213333:66714:0 after 11 215502:66851:0 far 184345:62075:0 after 16 189336:63290:0
            22 -26 false true 0 near 228828:70163:0 after 7 230984:70339:0 far 193306:63695:0 after 14 198266:64964:0
            22 26 true false 0 near 222730:69752:0 after 8 224758:70539:0 far 174903:59508:0 after 19 179985:60026:0
            22 26 false false 0 near 228591:71093:0 after 7 230601:71893:0 far 193455:62747:0 after 14 198547:63389:0
            14 -26 true -
            14 -26 false true 0 near 151386:55660:0 after 7 153548:55625:0 far 110236:52683:0 after 14 115291:53418:0
            14 26 true -
            14 26 false false 0 near 151105:57365:0 after 7 153182:57964:0 far 110200:51718:0 after 14 115346:51816:0
            """.trimIndent(),
            rows.joinToString("\n"),
        )
        // So many metres past a station, where the two ways are still together.
        fun drawn(y: Double, vararg stops: Pair<String, Double>) =
            DrawnLine(WorldPath(listOf(WorldVector(0.0, y), WorldVector(400_000.0, y))), stops.map { it.first to WorldVector(it.second, y) })
        val spec = SharedCorridorSpec("x:L", "x:H", SharedCorridorSpec.Junction.Past("A"), SharedCorridorSpec.Junction.Beyond("C", 1_700.0))
        val solved = SharedCorridor.solve(
            spec, drawn(0.0, "A" to 10_000.0, "B" to 390_000.0), drawn(640.0, "A" to 10_000.0, "C" to 200_000.0), reach = 1_600.0, clear = 8_000.0,
        )
        assertEquals(emptyList<SharedCorridor.Issue>(), solved.issues)
        assertEquals(18_000.0, solved.from, 0.0)
        assertEquals(200_000.0 + 1_700 * 64, solved.to, 0.0)
        assertEquals(listOf("A", "C"), spec.junctionStops)
    }

    @Test
    fun `a layout names what is missing`() {
        val day = HighSpeedDemoEngine.DailySchedule(emptyList())
        val empty = HighSpeedDemoEngine.DemoRailways(RealLineDemoRailways(emptyList(), emptyList()), day)
        fun failure(of: HighSpeedDemoEngine.Outcome<HighSpeedDemoEngine.Layout>) = (of as HighSpeedDemoEngine.Outcome.Failed).failure
        assertEquals(HighSpeedDemoEngine.Failure.NO_HIGH_SPEED_RAIL, failure(HighSpeedDemoEngine.layout(empty, RealLineDemos.yilan)))
        val untimed = HighSpeedDemoEngine.DemoRailways(railways("tra-yilan").railways, null)
        assertEquals(HighSpeedDemoEngine.Failure.NO_TIMETABLE, failure(HighSpeedDemoEngine.layout(untimed, RealLineDemos.yilan)))
    }

    /** A made-up country: ground 5 m up, a bridge and a tunnel, and a rise of its own. */
    private class Country(val rises: Boolean = true) : HighSpeedDemoEngine.Surroundings {
        val asked = ArrayList<List<HighSpeedDemoEngine.RiseLevel>>()
        var blocks = 0
        var allowed: (Double) -> Boolean = { true }

        override fun ground(blocks: List<LandBlock>, frame: CatalogWorldFrame): List<GroundBlock> {
            this.blocks = blocks.size
            return blocks.reversed().map { GroundBlock.of(it, List(GroundBlock.SIDE * GroundBlock.SIDE) { 5.toShort() })!! }
        }

        override fun stretches(path: WorldPath, frame: CatalogWorldFrame, system: String) = listOf(
            HighSpeedDemoEngine.Carried(Span(10_000.0, 40_000.0), HighSpeedDemoEngine.CarriedKind.BRIDGE),
            HighSpeedDemoEngine.Carried(Span(60_000.0, 90_000.0), HighSpeedDemoEngine.CarriedKind.TUNNEL),
        )

        override fun rise(
            path: WorldPath, ground: (WorldVector) -> Double, levels: List<HighSpeedDemoEngine.RiseLevel>, carried: List<HighSpeedDemoEngine.Carried>,
        ): HighSpeedDemoEngine.TrackRise? {
            asked += levels
            return if (rises) Slope(allowed) else null
        }
    }

    private class Slope(val allowed: (Double) -> Boolean) : HighSpeedDemoEngine.TrackRise {
        override fun fits(from: Double, to: Double, within: Double) = to - from <= 20_000

        override fun node(at: Double) = roundedHalfAway(at / 4).toLong()

        override fun allowsNode(at: Double) = allowed(at)

        override fun allowsDeepNode(at: Double) = false
    }

    @Test
    fun `track over the ground takes the rise's heights and cuts`() {
        val frame = HighSpeedDemoEngine.frame
        val path = WorldPath(listOf(WorldVector(1_000_000.0, 1_000_000.0), WorldVector(1_100_000.0, 1_000_000.0)))
        fun laid(country: Country): TrackPlan = TrackPlan.along(
            path, listOf(0.0, path.length), emptyList(),
            HighSpeedDemoEngine.rise(path, listOf(Span(20_000.0, 24_000.0), Span(48_000.0, 52_000.0), Span(70_000.0, 74_000.0)), "x", country, frame).rise,
            tolerance = 640.0, longestEdge = 256_000.0, heightFit = 128.0,
        )
        val country = Country()
        val plan = laid(country)
        assertTrue(country.blocks > 0)
        // 8 m either way of a viaduct's height (18 m over the ground), of the ground, and of a tunnel's depth (21 m under it).
        assertEquals(listOf(960.0 to 1_984.0, -192.0 to 832.0, -1_536.0 to -512.0), country.asked.single().map { it.low to it.high })
        val ground = HighSpeedDemoEngine.rise(path, emptyList(), "x", country, frame).ground.map { it.block }
        assertEquals(country.blocks, ground.size)
        assertEquals(ground.sorted(), ground)
        assertEquals(plan.distances.map { roundedHalfAway(it / 4).toLong() }, plan.heights)
        // Halved until each edge fits: 100,000 to 12,500.
        assertEquals(List(9) { it * 12_500.0 }, plan.distances)
        // The middle not allowed: the nearest place either way, the earlier first, every 16 m.
        val moved = laid(Country().apply { allowed = { it !in 48_000.0..52_000.0 } })
        assertEquals(47_952.0, moved.distances.first { it > 40_000 }, 0.0)
        // None allowed at all, and the rise too great for a deep node: one edge, as it is.
        assertEquals(listOf(0.0, 100_000.0), laid(Country().apply { allowed = { false } }).distances)
        // No rise: flat, with no ground read in.
        val flat = HighSpeedDemoEngine.rise(path, emptyList(), "x", Country(rises = false), frame)
        assertNull(flat.rise)
        assertEquals(emptyList<GroundBlock>(), flat.ground)
    }

    /** What a new game gives the demo, and what was asked of it. */
    private class Host : HighSpeedDemoEngine.DemoHost {
        val calls = ArrayList<String>()

        override fun newGame(cost: Money, eventSeed: UInt): GameWorld {
            calls += "new $eventSeed"
            return GameWorld(HighSpeedDemoEngine.frame.bounds, GameEconomy(Money(cost.amount + 900_000_000L), HighSpeedDemoEngine.NEW_GAME_COSTS)).also {
                it.doorCrowding = true
                it.rollingStockEconomics = true
                it.flexDispatch = true
                it.keepLeft = true
                it.realisticOperation = true
                it.blockSections = true
                it.curveSpeedLimits = true
                it.realCarLengths = true
                it.tidalDemand = true
            }
        }

        override fun advance(world: GameWorld, ticks: Int): GameErrorOutcome<Unit> {
            calls += "advance $ticks ${world.clock.speed.rawValue}"
            return GameErrorOutcome.Done(Unit)
        }

        override fun readLand(world: GameWorld) {
            calls += "land"
        }
    }

    @Test
    fun `the demo opens at its hour with the later rules off`() {
        val host = Host()
        val world = (HighSpeedDemoEngine.make(railways("tra-yilan"), AdvisorLanguage.ENGLISH, host, RealLineDemos.yilan, 7u) as HighSpeedDemoEngine.Outcome.Done).value
        val spec = RealLineDemos.yilan
        assertEquals(listOf("new 7", "advance ${spec.landAt / 10} fast", "land", "advance ${(spec.opensAt - spec.landAt) / 10} fast"), host.calls)
        assertEquals(GameSpeed.NORMAL, world.clock.speed)
        assertEquals(spec.keepLeft, world.keepLeft)
        assertEquals(
            List(8) { false },
            listOf(
                world.doorCrowding, world.rollingStockEconomics, world.flexDispatch, world.realisticOperation, world.blockSections, world.curveSpeedLimits,
                world.realCarLengths, world.tidalDemand,
            ),
        )
        assertTrue(world.realTransfers)
        assertNull(world.cityRequests)
        assertNotNull(world.lines.firstOrNull())
        // Paid for to the cent: what is left is what a new game starts with.
        assertEquals(900_000_000L, world.economy.balance.amount)
    }

    // endregion
}
