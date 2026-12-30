package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.HighSpeedDemoEngine.WorldPath
import io.github.a91453.railwaygame.HighSpeedDemoEngine.WorldVector
import kotlin.math.max
import kotlin.math.min
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2386: where Kansai's airport lines leave the main line's track
 * ([RealLineJoiningEngine.partingSplit]) and which platforms a line calls at on
 * another's ([RealLineJoiningEngine.routesOnHosts]), asked of the same worlds,
 * made from the same seeds, as iOS's `RealLineAirportPartingTests`: both hold
 * the answers to one hash.
 */
class RealLineAirportPartingTest {
    /** SplitMix64, as iOS's. */
    private class Rng(private var state: ULong) {
        fun below(n: Int): Int {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % n.toULong()).toInt()
        }
    }

    /** FNV-1a over the rows, a line each. */
    private fun hash(rows: List<String>): ULong {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in rows.joinToString("") { it + "\n" }.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100_0000_01B3uL
        return hash
    }

    private fun <T> GameErrorOutcome<T>.done(): T = (this as GameErrorOutcome.Done).value

    private fun say(at: WorldCoordinate): String = "${at.x}:${at.y}:${at.z}"

    private fun r(x: Double): String = roundedHalfAway(x).toLong().toString()

    private fun world(): GameWorld =
        GameWorld(CatalogWorldBounds(4_194_304L, 4_194_304L), GameEconomy(Money(1_000_000_000_000L), HighSpeedDemoEngine.NEW_GAME_COSTS))

    private class Point(val at: WorldVector, val way: WorldVector, val z: Long)

    private class Laid(val nodes: List<TrackNodeID>, val edges: List<TrackEdgeID>)

    private class Street(
        val world: GameWorld,
        val traced: WorldPath,
        val near: WorldCoordinate,
        val across: WorldCoordinate,
        var track: Set<TrackEdgeID>,
        /** How far along the drawing the two part. */
        val parts: Double,
    )

    /** Cuts its track where it passes [point], as a purchase's turnout or diamond did that was taken back (iOS `Street.cut(at:)`). */
    private fun cut(street: Street, point: WorldVector) {
        val found = RealLineJoiningEngine.onTrack(point, street.track, street.world) ?: return
        val geometry = requireNotNull(street.world.network.geometry(found.edge))
        val there = (0L..geometry.length step 32L).first { geometry.location(it).position == found.at }
        val node = GameWorldOperationsEngine.splitTrackEdge(street.world, found.edge, there).done()
        street.track = street.track - found.edge + requireNotNull(street.world.network.node(node)).ends.map { it.edge }
    }

    /** As iOS's `street(_:_:)`, drawing for drawing. */
    private fun street(index: Int, rng: Rng): Street {
        val world = world()
        val way = WorldVector(1.0, (rng.below(401) - 200).toDouble() / 1_000).unit
        val away = if (rng.below(2) == 0) 1.0 else -1.0
        val straight = 3 + rng.below(6)
        val bend = (8 + rng.below(56)).toDouble() * 16
        val step = 100 * METRE
        val base = WorldVector(1_500_000.0, 1_500_000.0)
        var z = 2_000L
        val points = (0 until straight + 7).map { k ->
            val past = max(0, k - straight).toDouble()
            val point = Point(
                base + way * (k.toDouble() * step) + way.normal * (away * bend * past * past),
                (way * step + way.normal * (away * 2 * bend * past)).unit, z,
            )
            z += (rng.below(161) - 80).toLong()
            point
        }
        fun edge(from: TrackNodeID, to: TrackNodeID, a: WorldVector, b: WorldVector): TrackEdgeID =
            GameWorldOperationsEngine.buildTrackEdge(world, from, to, TrackClearanceCurve.Cubic(a.plan, b.plan), structure = TrackProfileStructure.AUTOMATIC).done()
        fun lay(offset: Double): Laid {
            val beside = points.map { Point(it.at + it.way.normal * offset, it.way, it.z) }
            val nodes = ArrayList<TrackNodeID>()
            val edges = ArrayList<TrackEdgeID>()
            for ((k, point) in beside.withIndex()) {
                nodes += GameWorldOperationsEngine.buildTrackNode(world, point.at.coordinate(point.z)).done()
                if (k == 0) continue
                val before = beside[k - 1]
                val reach = (point.at - before.at).length / 3
                edges += edge(nodes[k - 1], nodes[k], before.at + before.way * reach, point.at - point.way * reach)
            }
            return Laid(nodes, edges)
        }
        val near = lay(-away * 2.5 * METRE)
        val far = lay(away * 2.5 * METRE)
        val track = (near.edges + far.edges).toMutableSet()
        if (index % 3 == 0) {
            val from = points[1].at - points[1].way.normal * (away * 2.5 * METRE)
            val to = points[2].at + points[2].way.normal * (away * 2.5 * METRE)
            track += edge(near.nodes[1], far.nodes[2], from + way * (step / 3), to - way * (step / 3))
        }
        val start = base - way.normal * (away * 2.5 * METRE)
        val traced = WorldPath((0..440).map { start + way * (it.toDouble() * 5 * METRE) })
        fun position(node: TrackNodeID) = requireNotNull(world.network.node(node)).position
        return Street(world, traced, position(near.nodes[0]), position(far.nodes[0]), track, straight.toDouble() * step)
    }

    @Test
    fun `the airport lines leave where the drawings part`() {
        val rng = Rng(0x2386_0001uL)
        val rows = ArrayList<String>()
        var found = 0
        var foundAgain = 0
        for (index in 0 until 48) {
            val street = street(index, rng)
            fun ask() = RealLineJoiningEngine.partingSplit(
                street.traced, street.near, street.across, street.track, listOf(WorldVector(5.0, 5.0)), street.world,
            )
            val split = ask()
            if (split == null) {
                rows += "$index nil"
                continue
            }
            found += 1
            val (along, z) = requireNotNull(split.crossing)
            rows += "$index ${say(split.first.at)} ${say(split.second.at)} ${split.crossed.sorted().map { it.number }} " +
                "${r(along)} $z ${split.path.points.size} ${r(split.path.length)}"
            // Bought again, its turnouts and its diamond left as plain nodes: at the same ones, or not where it only
            // just crossed no flatter than a diamond may be laid.
            for (point in listOf(WorldVector(split.first.at.plan), WorldVector(split.second.at.plan), split.path.point(along))) cut(street, point)
            val again = ask()
            if (again == null) {
                rows += "$index again nil"
                continue
            }
            foundAgain += 1
            rows += "$index again ${say(again.first.at)} ${say(again.second.at)} ${again.crossed.sorted().map { it.number }} " +
                r(requireNotNull(again.crossing).first)
        }
        assertEquals(rows.joinToString("\n"), PARTINGS, listOf(found, foundAgain))
        assertEquals(rows.joinToString("\n"), PARTING_HASH, hash(rows))
    }

    @Test
    fun `a stop on another line's platforms takes its ways`() {
        val rng = Rng(0x2386_0002uL)
        val rows = ArrayList<String>()
        for (index in 0 until 60) {
            val world = world()
            val stops = ArrayList<StationID>()
            val platforms = ArrayList<List<TrackPlatform>>()
            for (k in 0 until 6) {
                val x = 1_000_000L + k * 40_000L + rng.below(20_001)
                val y = 1_000_000L + rng.below(60_001)
                stops += GameWorldOperationsEngine.buildStation(world, "S$k", CatalogPlanPoint(x, y)).done().id
                platforms += (0 until 3).map { TrackPlatform(station = stops[k].rawValue, edge = TrackEdgeID((10 * k + it + 1).toLong()), start = 64L, end = 6_464L) }
            }
            val hosts = (0 until 1 + rng.below(2)).map { h ->
                val from = rng.below(3)
                val calls = stops.subList(from, min(6, from + 3 + rng.below(3))).toList()
                val order = if (rng.below(2) == 0) calls else calls.reversed()
                val line = GameWorldOperationsEngine.createLine(world, "H$h", order).done()
                val legs = ArrayList<LineRoutePreferenceEngine.LineRoutePreference>()
                for (to in order.indices) {
                    val here = platforms[stops.indexOf(order[to])]
                    for ((side, by) in listOf(-1, 1).withIndex()) {
                        if (to + by !in order.indices || rng.below(8) == 0) continue
                        legs += LineRoutePreferenceEngine.LineRoutePreference(
                            to + by, to, platform = here[side], alternates = if (rng.below(2) == 0) listOf(here[2]) else emptyList(),
                        )
                    }
                }
                line.copy(routePreferences = legs)
            }
            val mine = if (rng.below(2) == 0) stops.toList() else stops.reversed()
            val runs = (0 until 4).map {
                val from = rng.below(6)
                val to = (from + 1 + rng.below(5)) % 6
                val passes = (min(from, to) + 1 until max(from, to)).filter { rng.below(3) == 0 }
                LineRunsEngine.LineRun(from = from, to = to, times = emptyList(), passes = passes)
            }
            for (to in 1 until 5) {
                val routes = RealLineJoiningEngine.routesOnHosts(hosts, to, mine, runs, world)
                rows += "$index $to " + routes.joinToString(" ") { route ->
                    "${route.from}>${route.to} ${route.platform.edge.number} ${route.alternates.map { it.edge.number }}"
                }
                if (routes.isEmpty()) continue
                assertTrue("$index", routes.any { it.from == to - 1 } && routes.any { it.from == to + 1 })
            }
        }
        assertEquals(rows.joinToString("\n"), ROUTE_HASH, hash(rows))
    }

    private companion object {
        const val METRE = 64.0
        val PARTINGS = listOf(43, 38)
        const val PARTING_HASH = 17_784_261_870_809_295_151uL
        const val ROUTE_HASH = 13_669_054_209_567_791_864uL
    }
}
