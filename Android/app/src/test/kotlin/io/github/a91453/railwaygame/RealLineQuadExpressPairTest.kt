package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest

/** Decision 2549: the pair of fast tracks of iOS's `RealLineQuadExpressPair.swift`. */
class RealLineQuadExpressPairTest {
    private val spec = QuadTrackSpec.KYOTO_KOBE
    private val source = generateSequence(File("").absoluteFile) { it.parentFile }
        .map { it.resolve("Sources/GamePresentation/RealLineQuadExpressPair.swift") }.first { it.isFile }.readText()

    @Test fun swiftSource() {
        val sha = MessageDigest.getInstance("SHA-256").digest(source.encodeToByteArray()).joinToString("") { "%02x".format(it) }
        assertEquals("ef22822eafed56adea648d1154660a2b334b5d93312659ec49e9dbbd98c471fb", sha)
    }

    @Test fun theStationsAreIOSs() {
        val list = source.substringAfter("stations: [").substringBefore("        ],")
        val swift = Regex("""(closed|open|peak|island)\("([^"]+)"\)""").findAll(list).map { it.groupValues[2] to it.groupValues[1] }.toList()
        assertEquals(31, swift.size)
        assertEquals(swift, spec.stations.map { station ->
            station.name to swift.first { it.first == station.name }.second.also { form ->
                assertEquals(station.name, form == "island", station.form == QuadTrackSpec.Form.LOCAL_ISLAND)
                assertEquals(station.name, form == "open" || form == "peak", station.express)
            }
        })
        assertEquals(swift.filter { it.second == "island" }.map { it.first }, spec.localIslands)
        assertEquals(-16 * METRE..11 * METRE, spec.stations.first { it.name == "高槻" }.extent)
        assertEquals(-16 * METRE..5 * METRE, spec.stations.first { it.name == "桂川" }.extent)
    }

    @Test fun onlyTheWholeLineHasThem() {
        val stops = listOf("京都") + spec.stations.map { it.name } + "神戶"
        assertTrue(spec.laysExpressPair(stops))
        assertFalse(spec.laysExpressPair(stops.drop(1)))
        assertFalse(spec.laysExpressPair(stops - "高槻"))
        assertNull(QuadTrackSpec.declared("jrwest:O"))
    }

    @Test fun theyStandOutsideTheStoppingTracks() {
        val stops = listOf("京都") + spec.stations.map { it.name } + "神戶"
        val spans = stops.indices.map { (it * 2_000 + 1_000) * METRE..(it * 2_000 + 1_300) * METRE }
        fun pair(last: Double = -11 * METRE) = QuadExpressPair.of(
            spec, stops, spans, spans.first().endInclusive + 60 * METRE, spans.last().start - 60 * METRE,
            QuadExpressPair.Arrival(spans.first().endInclusive, 6 * METRE), QuadExpressPair.Arrival(spans.last().start, last), 30 * METRE, 100 * METRE,
        )
        val pair = requireNotNull(pair(-12 * METRE))
        fun out(name: String, up: Boolean) = pair.out(up, spans[stops.indexOf(name)].start + 1) / METRE
        for (up in listOf(true, false)) {
            assertEquals(11.0, out("高槻", up), 1e-9)
            assertEquals(5.0, out("桂川", up), 1e-9)
            assertEquals(5.0, pair.out(up, spans[5].start - 500 * METRE) / METRE, 1e-9)
        }
        assertEquals(6.0, pair.out(false, spans.first().start) / METRE, 1e-9)
        assertEquals(7.0, pair.out(true, spans.last().endInclusive) / METRE, 1e-9)
        assertEquals(listOf("高槻", "茨木", "新大阪", "大阪", "尼崎", "西宮", "蘆屋", "六甲道", "三之宮"), pair.platformStops.map { stops[it] })
        // A node half a metre off, or nearer, is the same one.
        val nodes = (pair.forced.distinct().sorted()).map { it + 1e-9 }
        assertNotNull(pair.beside(nodes, true))
        assertNull(pair.beside(nodes.map { it + METRE }, true))
        // No room for the last fast track outside the second.
        assertNull(pair(-10 * METRE))
    }

    /** Off the Shinkansen's piers: iOS's place, as far aside at its middle, and back on the drawing past its ends. */
    @Test fun aStretchStandsAside() {
        val numbers = Regex("""QuadAside\(latitude: ([\d.]+), longitude: ([\d.]+), half: ([\d.]+), ease: ([\d.]+), offset: ([\d.]+)\)""")
            .findAll(source.substringAfter("static let declared: [String: [QuadAside]]").substringBefore("\n    ]")).map { m -> m.groupValues.drop(1).map { it.toDouble() } }.toList()
        assertEquals(setOf("jrwest:A"), QuadAside.DECLARED.keys)
        assertEquals(numbers, QuadAside.DECLARED.getValue("jrwest:A").map { listOf(it.latitude, it.longitude, it.half, it.ease, it.offset) })
        fun at(x: Double, y: Double) = CatalogWorldVector(x * METRE, y * METRE)
        val way = RealLineAcquisitionGeometry.Path(listOf(0.0, 400.0, 900.0, 2_000.0, 3_000.0).map { at(it, 0.0) })
        val moved = QuadAside(0.0, 0.0, 120.0, 250.0, 5.5).moved(way, at(1_500.0, 0.0))
        for ((x, off) in listOf(0.0 to 0.0, 1_100.0 to 0.0, 1_255.0 to 2.75, 1_385.0 to 5.5, 1_500.0 to 5.5, 1_615.0 to 5.5, 1_745.0 to 2.75, 1_900.0 to 0.0, 3_000.0 to 0.0)) {
            assertEquals("at $x m", 0.0, moved.nearest(at(x, off)).away / METRE, 0.05)
        }
        assertEquals(way.points.first(), moved.points.first())
        assertEquals(way.points.last(), moved.points.last())
    }

    /** A Haruka bought while its lane was nearer stands where the fast tracks go. */
    @Test fun aLineInTheWayLeavesTwoTracks() {
        val world = GameWorld(CatalogWorldBounds(1L shl 22, 1L shl 22), GameEconomy(Money(100_000_000_000)))
        val nodes = (0..3).map { i ->
            (GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(100_000L + i * 20_000, 200_000, 0)) as GameErrorOutcome.Done).value
        }
        val edges = nodes.zipWithNext().map { (a, b) ->
            (GameWorldOperationsEngine.buildTrackEdge(world, a, b, TrackClearanceCurve.Straight) as GameErrorOutcome.Done).value
        }
        fun way(metres: Double) = RealLineAcquisitionGeometry.Path(listOf(0.0, 300_000.0).map { CatalogWorldVector(it, 200_000 + metres * METRE) })
        assertFalse(RealLineAcquisitionPlanning.isHemmedIn(spec, world) { way(15.0) })
        for ((id, metres, expected) in listOf(
            Triple("jrwest:HRK", 15.0, true), Triple("jrwest:HRK", 21.0, false), Triple("jrwest:HRK", 50.0, false), Triple("hankyu:HK", 15.0, false),
        )) {
            world.acquisitions = mutableListOf(LineAcquisitionEngine.LineAcquisition(LineAcquisitionEngine.Kind.RAILWAY, id, 1, null, 0, Money.ZERO, edges))
            assertEquals("$id $metres", expected, RealLineAcquisitionPlanning.isHemmedIn(spec, world) { way(metres) })
        }
    }
}
