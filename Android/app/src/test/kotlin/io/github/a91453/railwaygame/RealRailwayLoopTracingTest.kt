package io.github.a91453.railwaygame

import java.io.File
import kotlin.math.abs
import kotlin.math.min
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2540: a line drawn closed on itself is followed across the point where its drawing
 * begins and ends, the shorter way round (`RealRailwayLoopTracingTests` on iOS).
 */
class RealRailwayLoopTracingTest {
    private val resources = generateSequence(File("").absoluteFile) { it.parentFile }
        .first { it.resolve("Sources/GamePresentation").isDirectory }.resolve("RailwayGameApp/Resources")
    private val metre = RealLineAcquisitionEngine.METRE

    private fun neighboursAreAsFarAsTheLineBetweenThem(folder: String, system: String, network: String, count: Int) {
        val taiwan = { name: String -> resources.resolve("RealRailways/$name").readBytes() }
        val data = RealRailwayData.read(folder == "RealRailways", { resources.resolve("$folder/$it").readBytes() }, taiwan)
        val own = requireNotNull(data.stops["$system|$network"])
        val names = requireNotNull(data.metroRuns("$system:$network", null)).stops
        assertEquals(count, names.size)
        val first = own.getValue(names[0])
        val bounds = CatalogWorldBounds(4_194_304, 4_194_304)
        val frame = CatalogWorldFrame(requireNotNull(CatalogGeoAnchor.ofDegrees(first.latitude, first.longitude)), bounds)
        val drawn = RealLineAcquisitionGeometry.Path(
            data.lines.single { it.key == "$system|$network" }.points.map { frame.worldPosition(it.latitude, it.longitude) },
        )
        val traces = RealRailwayTracesEngine(data, frame, bounds)
        val points = names.map { name -> own.getValue(name).let { frame.worldPosition(it.latitude, it.longitude) } }
        // The one line both stand on: the ring's own, by its length round.
        val ring = traces.snaps(points[names.size / 3], 50 * metre, system).map { it.line }.first { line ->
            points.all { traces.snaps(it, 50 * metre, only = line).isNotEmpty() }
        }
        val places = points.map { traces.snaps(it, 50 * metre, only = ring).single() }
        for (i in names.indices) for ((a, b) in listOf(i to (i + 1) % count, (i + 1) % count to i)) {
            val apart = abs(places[a].along - places[b].along)
            val way = RealLineAcquisitionGeometry.Path(requireNotNull(traces.path(places[a], places[b]))).length
            assertEquals("${names[a]} → ${names[b]}", min(apart, drawn.length - apart) / metre, way / metre, 1.0)
            assertTrue("${names[a]} → ${names[b]}: ${way / metre} m", way < 3_000 * metre)
        }
    }

    @Test fun theKaohsiungLightRailIsFollowedAcrossItsJoin() = neighboursAreAsFarAsTheLineBetweenThem("RealRailways", "krtc", "C", 38)

    @Test fun theOsakaLoopLineIsFollowedAcrossItsJoin() = neighboursAreAsFarAsTheLineBetweenThem("MapPacks/kansai", "jrwest", "O", 19)
}
