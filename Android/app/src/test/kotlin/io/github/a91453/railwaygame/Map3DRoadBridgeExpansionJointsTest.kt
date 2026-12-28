package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.sqrt
import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed
import io.github.a91453.railwaygame.Map3DRoadBridgeBuilderEngine as Bridge

/** Decision 2362: the raised roads' expansion joints against `Map3DRoadExpansionJoints.swift` (decision 2336). */
class Map3DRoadBridgeExpansionJointsTest {
    private val spacing = Bed.ElevatedLook.ROAD_BRIDGE.pierSpacing.toDouble()

    private fun joints(roads: List<Bed.Road>) = ElevatedRoadScenes.builder(roads).expansionJoints(roads)

    private fun viaduct(kind: Bed.RoadKind, link: Boolean = false, from: Double = 12.0, to: Double = 1_012.0, bounds: Bed.Bounds = ElevatedRoadScenes.BOUNDS) =
        ElevatedRoadScenes.road(listOf(from to 512.0, to to 512.0), 1, kind, link, bounds = bounds)

    private val streets = (60..960 step 100).map {
        ElevatedRoadScenes.road(listOf(it.toDouble() to 20.0, it.toDouble() to 1_004.0), kind = Bed.RoadKind.MINOR)
    }

    @Test
    fun swiftSourceIsTheOnePorted() {
        assertEquals(
            "Map3DRoadExpansionJoints.swift changed: port the change, then these",
            "0c97d6793d48258ccba2cfab3559e125c38df517ccd88ee0fd3423b817a69a4a" to "aec93ff3a571deb4c79dd873af85eea99d3df697a5270a6137d74ac56b1c4c9a",
            ElevatedRoadScenes.hashes("Map3DRoadExpansionJoints.swift"),
        )
        val source = ElevatedRoadScenes.swift("Map3DRoadExpansionJoints.swift")
        assertEquals(ElevatedRoadScenes.constant(source, "endSpans"), Bridge.JOINT_END_SPANS, 0.0)
        assertEquals(ElevatedRoadScenes.constant(source, "width").toFloat(), Bridge.JOINT_WIDTH, 0f)
        assertEquals(0.286f, Bridge.JOINT_LIFT, 1e-6f)
        assertEquals(Bed.Color.shaded(Bed.Color.rgb(0x8A9099u), 0.8f), Bridge.JOINT_COLOUR)
        // Where the decks are laid and the joints asked for.
        val laid = ElevatedRoadScenes.swift("Map3DRoadBridgePiers.swift").replace(Regex("\\s+"), "")
        for (part in listOf(
            "Map3DRoadExpansionJoints.stations(from:samples[clearStart].travelled,to:samples[clearEnd].travelled,spacing:spacing,spans:Map3DRoadExpansionJoints.spans(of:road.kind,isRamp:road.isRamp))",
            "forjointinjointswherejoint>=c.travelled&&joint<d.travelled{",
            "clear:raised.onBridge&&raised.rise>=look.girderDepth+0.5",
        )) {
            assertTrue(part, laid.contains(part))
        }
    }

    @Test
    fun aJointEveryThreeOrFourSpans() {
        assertEquals(38.0, spacing, 0.0)
        for (kind in Bed.RoadKind.entries) {
            assertEquals("$kind", if (kind == Bed.RoadKind.MOTORWAY || kind == Bed.RoadKind.TRUNK) 4 else 3, Bridge.jointSpans(kind, isRamp = false))
            assertEquals("$kind ramp", 3, Bridge.jointSpans(kind, isRamp = true))
        }
        for (spans in 3..4) {
            for (start in 0..80 step 7) {
                for (length in 0..1_500 step 13) {
                    val end = (start + length).toDouble()
                    val stations = Bridge.jointStations(start.toDouble(), end, spacing, spans)
                    if (length < spans * 38) {
                        assertTrue("$length m is less than one unit", stations.isEmpty())
                        continue
                    }
                    for ((a, b) in stations.zipWithNext()) assertEquals(spans * 38.0, b - a, 1e-6)
                    for (station in stations) {
                        assertTrue("clear of the abutments", station >= start + 57 - 1e-6 && station <= end - 57 + 1e-6)
                        assertEquals("over a pier", Math.rint(station / 38 - 0.5), station / 38 - 0.5, 1e-6)
                    }
                    stations.lastOrNull()?.let { assertTrue("none missing at the far end", it + spans * 38 > end - 57) }
                    if (length >= spans * 38 + 38) assertTrue(stations.isNotEmpty())
                }
            }
        }
    }

    /** The values iOS's `testAJointEveryThreeOrFourSpans` holds the Swift rule to. */
    @Test
    fun stationsAreSwifts() {
        fun check(expected: List<Double>, found: List<Double>) {
            assertEquals(expected.size, found.size)
            for ((a, b) in expected.zip(found)) assertEquals(a, b, 1e-4)
        }
        val source = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationTests/Map3DRoadExpansionJointsTests.swift").readText()
        val pinned = Regex("""Joints\.stations\(from: (\d+), to: (\d+), spacing: (\d+), spans: (\d+)\), \[([\d, ]*)]""").findAll(source).toList()
        assertEquals(3, pinned.size)
        for (match in pinned) {
            val (from, to, apart, spans, wanted) = match.destructured
            check(
                wanted.split(",").filter { it.isNotBlank() }.map { it.trim().toDouble() },
                Bridge.jointStations(from.toDouble(), to.toDouble(), apart.toDouble(), spans.toInt()),
            )
        }
        // The shortest with one: a unit of three spans, its only pier clear of both ends.
        check(listOf(57.0), Bridge.jointStations(0.0, 114.0, 38.0, 3))
        check(emptyList(), Bridge.jointStations(0.0, 113.99, 38.0, 3))
        check(listOf(57.0), Bridge.jointStations(0.0, 152.0, 38.0, 4))
        check(emptyList(), Bridge.jointStations(0.0, 151.99, 38.0, 4))
        check(emptyList(), Bridge.jointStations(0.0, 600.0, 38.0, 0))
        check(emptyList(), Bridge.jointStations(600.0, 0.0, 38.0, 3))
        check(emptyList(), Bridge.jointStations(Double.NaN, 600.0, 38.0, 3))
    }

    @Test
    fun theyLieAcrossTheLanesOnTheDeck() {
        for ((kind, apart) in listOf(Bed.RoadKind.MOTORWAY to 152.0, Bed.RoadKind.TRUNK to 152.0, Bed.RoadKind.PRIMARY to 114.0)) {
            val roads = listOf(viaduct(kind)) + streets
            val builder = ElevatedRoadScenes.builder(roads)
            val found = builder.expansionJoints(roads)
            assertTrue("$kind", found.size >= if (kind == Bed.RoadKind.PRIMARY) 6 else 4)
            for ((a, b) in found.zipWithNext()) assertEquals(apart, b.station - a.station, 1e-6)
            for (joint in found) {
                assertEquals(0, joint.road)
                assertEquals(12 + joint.station, joint.at.x, 1e-9)
                assertTrue(joint.at.x > 12 + 57 - 0.01 && joint.at.x < 1_012 - 57 + 0.01)
                val xs = joint.corners.map { it.x }
                val zs = joint.corners.map { it.z }
                assertEquals(0.4f, xs.max() - xs.min(), 1e-3f)
                assertEquals(kind.width(ramp = false), zs.max() - zs.min(), 1e-3f)
                val rise = builder.roadRise(joint.at, Bed.Dir(1.0, 0.0), onDeck = true, requestedLevel = 1).rise
                for (corner in joint.corners) {
                    // 11 mm and more over the road, 6 over its lines.
                    val over = corner.y - (20f + rise)
                    assertTrue(over - kind.lift() > 0.0109f)
                    assertEquals(0.006f, over - Map3DRealGroundEngine.CENTRE_LINE_LIFT, 1e-3f)
                }
                // Its two triangles are seen from above.
                for (at in Bridge.JOINT_TRIANGLES.indices step 3) {
                    val (a, b, c) = (0..2).map { joint.corners[Bridge.JOINT_TRIANGLES[at + it]] }
                    assertTrue(checkNotNull((b - a).cross(c - a).normalized).y > 0.99f)
                }
            }
        }
    }

    @Test
    fun aRampHasThemEveryThreeSpans() {
        val found = joints(listOf(viaduct(Bed.RoadKind.MOTORWAY, link = true)) + streets)
        assertTrue(found.size >= 6)
        for ((a, b) in found.zipWithNext()) assertEquals(114.0, b.station - a.station, 1e-6)
        val zs = found[0].corners.map { it.z }
        assertEquals("a ramp's own lanes", Bed.RoadKind.MOTORWAY.width(ramp = true), zs.max() - zs.min(), 1e-3f)
    }

    @Test
    fun whereThereAreNone() {
        assertTrue(joints(emptyList()).isEmpty())
        assertTrue(joints(streets).isEmpty())
        assertTrue("one point", joints(listOf(ElevatedRoadScenes.road(listOf(500.0 to 512.0), 1)) + streets).isEmpty())
        assertTrue("two at one place", joints(listOf(viaduct(Bed.RoadKind.TRUNK, from = 500.0, to = 500.0)) + streets).isEmpty())
        assertTrue("on the ground", joints(listOf(viaduct(Bed.RoadKind.TRUNK).copy(bridgeLevel = 0)) + streets).isEmpty())
        assertTrue("shorter than a unit", joints(listOf(viaduct(Bed.RoadKind.TRUNK, from = 400.0, to = 510.0)) + streets).isEmpty())
        val roads = listOf(viaduct(Bed.RoadKind.TRUNK)) + streets
        assertTrue("carried by cables", ElevatedRoadScenes.builder(roads, cables = { _, _ -> true }).expansionJoints(roads).isEmpty())
        val arch = Bridge.ArchBridgeInput(half = 1f, top = 1f, middle = Bed.Vec3.ZERO, pointAt = { Bed.Vec3.ZERO }, covers = { _, _ -> true })
        assertTrue("a landmark's own", ElevatedRoadScenes.builder(roads, arches = listOf(arch)).expansionJoints(roads).isEmpty())
    }

    @Test
    fun onABendAJointIsSquareToTheRoad() {
        val bent = ElevatedRoadScenes.road(listOf(100.0 to 100.0, 500.0 to 300.0, 900.0 to 900.0), 1, Bed.RoadKind.SECONDARY)
        val found = joints(listOf(bent) + streets)
        assertTrue(found.size > 3)
        for (joint in found) {
            val across = joint.corners[1] - joint.corners[0]
            val along = joint.corners[2] - joint.corners[1]
            assertEquals(0f, across.x * along.x + across.z * along.z, 0.01f)
            assertEquals(8f, sqrt(across.x * across.x + across.z * across.z), 0.01f)
        }
    }

    @Test
    fun eachIsLaidInOneTileAndTheTilesTogetherLayAll() {
        val roads = listOf(viaduct(Bed.RoadKind.PRIMARY)) + streets
        val builder = ElevatedRoadScenes.builder(roads)
        val whole = builder.expansionJoints(roads)
        val parts = listOf(0.0 to 400.0, 400.0 to 1_024.0).flatMap { (from, to) ->
            builder.expansionJoints(listOf(viaduct(Bed.RoadKind.PRIMARY, bounds = Bed.Bounds(from, 0.0, to, 1_024.0)))).also { assertTrue(it.isNotEmpty()) }
        }
        assertEquals(whole, parts)
    }

    @Test
    fun noneUnderAnotherDecksEdge() {
        // Two decks along each other, the upper's edge 6 m over the lower: only what is 0.3–4.8 m over cuts a road back.
        val roads = listOf(viaduct(Bed.RoadKind.TRUNK)) + streets
        val builder = ElevatedRoadScenes.builder(roads)
        val east = Bed.Dir(1.0, 0.0)
        val at = Bed.Point(512.0, 512.0)
        assertEquals(5.5 to 5.5, builder.uncovered(at, 9f, east, 5.5))
        // Asked for as a road 2 m under this deck's own height: all of it is out of sight.
        assertEquals(0.0 to 0.0, builder.uncovered(at, 7f, east, 5.5))
        // And 12 m to its south, 5.5 m each side: its left edge is under this one's (8.5 m from its middle).
        val (left, right) = builder.uncovered(Bed.Point(512.0, 524.0), 7f, east, 5.5)
        assertEquals(5.5, right, 0.0)
        assertTrue("$left", abs(left - 3.5) < 0.1)
    }
}
