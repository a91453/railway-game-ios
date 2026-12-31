package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrackCantEngine.CantProfile
import io.github.a91453.railwaygame.Map3DTrackCantEngine.CrossSection
import io.github.a91453.railwaygame.Map3DTrackCantEngine.Layout
import io.github.a91453.railwaygame.Map3DTrackCantEngine.Point
import io.github.a91453.railwaygame.Map3DTrackCantEngine.ZeroZone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import io.github.a91453.railwaygame.Map3DTrackCantEngine as Cant

/**
 * Decision 2344: the cant of curved track. `Map3DTrackCantTests.swift` asks the iPhone's engine the
 * same, with the same table and fingerprints; a separate Python version of the formulas gave their
 * values.
 */
class Map3DTrackCantEngineTest {
    private val profiles: Map<String, CantProfile> = linkedMapOf(
        "tra" to CantProfile.tra,
        "thsr" to CantProfile.thsr,
        "metro" to CantProfile.metro,
        "japanConventional" to CantProfile.japanConventional,
        "shinkansen" to CantProfile.shinkansen,
        "finlandVR" to CantProfile.finlandVR,
    )

    /** System, signed radius (m), line speed (km/h), cant (mm), roll (rad). */
    private val golden = """
        tra 2500 130 55 0.049126901379339644
        tra -600 110 105 -0.09388787510751648
        tra 300 130 105 0.09388787510751648
        tra -1000 90 70 -0.06254076179649139
        tra 4000 60 0 0
        thsr 2500 300 180 0.12028988239478806
        thsr -6250 300 170 -0.11357736376130269
        thsr 9000 300 115 0.07674197095531347
        thsr -10001 300 0 0
        metro 300 80 150 0.1001674211615598
        metro -200 35 70 -0.0466836215593276
        metro 800 80 90 0.06003605844527842
        metro -1500 100 75 -0.050020856805770016
        japanConventional 400 95 105 0.09388787510751648
        japanConventional -1200 130 105 -0.09388787510751648
        japanConventional 5000 130 25 0.022323282581543057
        japanStandardGauge 800 110 105 0.07005729308805025
        shinkansen 2500 270 160 0.10686998097078523
        shinkansen -4000 320 160 -0.10686998097078523
        shinkansen 8000 320 150 0.1001674211615598
        finlandVR 6000 160 50 0.031255088499495154
        finlandVR 200 80 105 0.06567219540330649
        finlandVR -260 120 147 -0.09200474649497764
        finlandVR -1500 200 150 -0.09388787510751648
        finlandVR 60 40 0 0
    """.trimIndent()

    /** FNV-1a over the bits of [values], low byte first. */
    private fun fingerprint(values: List<Double>): String {
        var hash = 0xcbf29ce484222325uL
        for (value in values) {
            val bits = value.toRawBits().toULong()
            for (shift in 0 until 64 step 8) hash = (hash xor ((bits shr shift) and 0xffuL)) * 0x100000001b3uL
        }
        return hash.toString(16)
    }

    private fun steps(from: Double, through: Double, by: Double): List<Double> =
        (0..((through - from) / by + 1e-9).toInt()).map { from + it * by }

    /**
     * 400 m of straight going east, then [radius] metres' curve through [turn] radians (left when
     * positive), then, for an S, as much the other way: a point every 2 m or so.
     */
    private fun track(radius: Double, turn: Double, back: Boolean = false): List<Point> {
        val points = (0..200).mapTo(ArrayList()) { Point(it * 2.0, 0.0) }
        var x = 400.0
        var y = 0.0
        var heading = 0.0
        for (hand in if (back) listOf(turn, -turn) else listOf(turn)) {
            val pieces = (radius * abs(hand) / 2).toInt()
            val bend = hand / pieces
            val chord = 2 * radius * sin(abs(bend) / 2)
            repeat(pieces) {
                x += chord * cos(heading + bend / 2)
                y -= chord * sin(heading + bend / 2) // y runs south
                heading += bend
                points.add(Point(x, y))
            }
        }
        return points
    }

    /**
     * Asserts that nowhere does the cant change by more than 1 in n, read every 0.7 m so as to fall
     * between stations as well as on them.
     */
    private fun assertGentle(layout: Layout, message: String) {
        val end = layout.stations.last().distance
        var last = layout.signedCantMm(0.0)
        for (i in 1..(end / 0.7).toInt()) {
            val next = layout.signedCantMm(i * 0.7)
            assertTrue("$message at ${i * 0.7} m", abs(next - last) / 700 <= 1 / layout.profile.rampFactor + 1e-12)
            last = next
        }
    }

    // region The systems

    @Test
    fun theSystemsAreTheDecisionsTable() {
        fun row(p: CantProfile) =
            listOf(p.gaugeMm, p.railCentreMm, p.maxCantMm, p.deficiencyMm, p.rampFactor, p.minCantMm).map { it.toInt() }
        assertEquals(listOf(1_067, 1_120, 105, 60, 400, 20), row(CantProfile.tra))
        assertEquals(listOf(1_435, 1_500, 180, 65, 450, 20), row(CantProfile.thsr))
        assertEquals(listOf(1_435, 1_500, 150, 25, 400, 20), row(CantProfile.metro))
        assertEquals(CantProfile.metro, CantProfile.mtr)
        assertEquals(listOf(1_067, 1_120, 105, 60, 400, 20), row(CantProfile.japanConventional))
        assertEquals(listOf(1_435, 1_500, 105, 60, 400, 20), row(CantProfile.japanStandardGauge))
        assertEquals(listOf(1_435, 1_500, 160, 90, 450, 20), row(CantProfile.shinkansen))
        assertEquals(listOf(1_524, 1_600, 150, 105, 400, 20), row(CantProfile.finlandVR))
        for ((name, profile) in profiles) assertEquals(name, name == "finlandVR", profile.tightRadiusCap)
    }

    // endregion

    // region The numbers both platforms share

    @Test
    fun theGoldenTable() {
        val named = profiles + ("japanStandardGauge" to CantProfile.japanStandardGauge)
        val rows = golden.lines().map { it.split(" ") }
        assertEquals(25, rows.size)
        assertEquals(named.keys, rows.map { it[0] }.toSet())
        for (row in rows) {
            val profile = named.getValue(row[0])
            val radius = row[1].toDouble()
            val cant = Cant.designCantMm(radius, row[2].toDouble(), profile)
            assertEquals("$row", row[3].toDouble(), cant, 1e-9)
            val roll = Cant.rollRadians(if (radius < 0) -cant else cant, profile)
            assertEquals("$row", row[4].toDouble(), roll, 1e-9)
        }
        assertEquals(6.89, Cant.rollRadians(180.0, CantProfile.thsr) * 180 / PI, 0.005)
    }

    @Test
    fun theGoldenTableAndFingerprintsAreTheSameTextAsSwifts() {
        val swift = StringsAndWiringTestSources
            .repositoryFile("Tests/GamePresentationStandaloneTests/Map3DTrackCantTests.swift").readText()
        val table = swift.substringAfter("golden = \"\"\"\n").substringBefore("\n    \"\"\"")
        assertEquals(golden, table.trimIndent())
        assertTrue(swift.contains("\"$CANTS\""))
        assertTrue(swift.contains("\"$LAYOUT\""))
    }

    @Test
    fun cantsAreTheSameBitsOnBothPlatforms() {
        val cants = ArrayList<Double>()
        for (profile in profiles.values) {
            for (radius in 40 until 10_040 step 37) {
                for (speed in 20 until 321 step 20) cants.add(Cant.designCantMm(radius + 0.25, speed.toDouble(), profile))
            }
        }
        assertEquals(26_016, cants.size)
        assertEquals(CANTS, fingerprint(cants))
    }

    @Test
    fun aLayoutIsTheSameBitsOnBothPlatforms() {
        // An S curve of exact points: left, then right.
        val points = (0..60).map {
            val k = it - 30.0
            Point(it * 20.0, k * k * k / 64)
        }
        val layout = Cant.layout(points, 110.0, CantProfile.tra, listOf(ZeroZone(300.0, 480.0), ZeroZone(1_030.0, 1_000.0)))
        assertEquals(318, layout.stations.size)
        assertEquals(LAYOUT, fingerprint(layout.stations.flatMap { listOf(it.distance, it.designCantMm, it.cantMm) }))
        assertGentle(layout, "S of exact points")
    }

    // endregion

    // region Radius

    @Test
    fun radiusIsPositiveToTheLeftWithSouthDown() {
        // Going east and bending north, which is y falling, is to the left.
        val left = Cant.signedRadius(Point(0.0, 0.0), Point(300.0, -100.0), Point(400.0, -400.0))!!
        assertTrue(left > 0)
        val right = Cant.signedRadius(Point(0.0, 0.0), Point(300.0, 100.0), Point(400.0, 400.0))!!
        assertEquals(-left, right, 0.0)
        // A quarter of a circle of 500 m about (0, −500).
        val quarter = Cant.signedRadius(Point(0.0, 0.0), Point(300.0, -100.0), Point(500.0, -500.0))!!
        assertEquals(500.0, quarter, 1e-9)
        // The other way along it bends right.
        val back = Cant.signedRadius(Point(500.0, -500.0), Point(300.0, -100.0), Point(0.0, 0.0))!!
        assertEquals(-500.0, back, 1e-9)
    }

    @Test
    fun straightsAndVeryGentleCurvesHaveNoRadius() {
        val a = Point(0.0, 0.0)
        val c = Point(100.0, 0.0)
        assertNull(Cant.signedRadius(a, Point(50.0, 0.0), c))
        assertNull(Cant.signedRadius(a, a, c))
        assertNull(Cant.signedRadius(a, Point(50.0, 3.0), a))
        assertNull(Cant.signedRadius(a, Point(Double.NaN, 0.0), c))
        assertNull(Cant.signedRadius(a, Point(50.0, 1e-9), c))
        // About 12,500 m, and about 8,333 m.
        assertNull(Cant.signedRadius(a, Point(50.0, 0.1), c))
        assertNotNull(Cant.signedRadius(a, Point(50.0, 0.15), c))
    }

    @Test
    fun straightTrackIsLevel() {
        for ((name, profile) in profiles) {
            for (radius in listOf(null, 0.0, 10_000.5, -12_000.0, Double.POSITIVE_INFINITY, Double.NaN)) {
                assertEquals(name, 0.0, Cant.designCantMm(radius, 300.0, profile), 0.0)
            }
            for (speed in listOf(0.0, -80.0, Double.NaN, Double.POSITIVE_INFINITY)) {
                assertEquals(name, 0.0, Cant.designCantMm(500.0, speed, profile), 0.0)
            }
            val layout = Cant.layout(listOf(Point(0.0, 0.0), Point(700.0, 900.0)), 300.0, profile)
            assertFalse(layout.stations.isEmpty())
            assertTrue(name, layout.stations.all { it.cantMm == 0.0 })
        }
        assertTrue(Cant.layout(listOf(Point(5.0, 5.0), Point(5.0, 5.0)), 80.0, CantProfile.tra).stations.isEmpty())
        assertEquals(0.0, Cant.layout(emptyList(), 80.0, CantProfile.tra).signedCantMm(10.0), 0.0)
    }

    // endregion

    // region Cant and roll

    @Test
    fun everyCantIsAStepWithinTheSystemsLimits() {
        for ((name, profile) in profiles) {
            for (radius in steps(10.0, 10_000.0, 13.0)) {
                for (speed in steps(15.0, 320.0, 15.0)) {
                    val at = "$name $radius $speed"
                    val cant = Cant.designCantMm(radius, speed, profile)
                    assertEquals(at, cant, Cant.designCantMm(-radius, speed, profile), 0.0)
                    assertTrue(at, cant <= profile.maxCantMm)
                    assertTrue(at, cant == 0.0 || cant >= profile.minCantMm)
                    if (profile.tightRadiusCap && radius < 320) {
                        assertTrue(at, cant <= max(0.0, (radius - 50) * 0.7))
                    } else {
                        assertEquals(at, 0.0, cant % 5, 0.0)
                    }
                }
            }
        }
    }

    @Test
    fun leftAndRightLeanAlikeAndNeverPastEightDegrees() {
        val limit = 8 * PI / 180
        for ((name, profile) in profiles) {
            for (exaggeration in listOf(0.5, 1.0, 1.5, 3.0, 100.0)) {
                for (cant in steps(5.0, 2_000.0, 5.0)) {
                    val left = Cant.pose(cant, profile, exaggeration)
                    val right = Cant.pose(-cant, profile, exaggeration)
                    assertTrue(name, left.rollRadians > 0 && left.rollRadians <= limit)
                    assertEquals(-left.rollRadians, right.rollRadians, 0.0)
                    assertEquals(-left.lateralOffset, right.lateralOffset, 0.0)
                    assertEquals(CrossSection(-left.up.lateral, left.up.height), right.up)
                    assertEquals(left.outerRailLiftMetres, right.outerRailLiftMetres, 0.0)
                }
            }
            // The systems' own cants need no limit.
            assertTrue(name, Cant.rollRadians(profile.maxCantMm, profile) < limit)
        }
        for (exaggeration in listOf(0.0, -1.0, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertEquals(0.0, Cant.rollRadians(100.0, CantProfile.tra, exaggeration), 0.0)
        }
    }

    @Test
    fun theInnerRailStaysAndTheOuterRisesByTheCant() {
        for ((name, profile) in profiles) {
            val half = profile.railCentreMm / 2_000
            for (cant in steps(20.0, profile.maxCantMm, 5.0)) {
                for (hand in listOf(1.0, -1.0)) {
                    val pose = Cant.pose(hand * cant, profile)
                    // On a left-hand curve the inner rail is the left one.
                    val inner = pose.placing(CrossSection(-hand * half, 0.0))
                    val outer = pose.placing(CrossSection(hand * half, 0.0))
                    val centre = pose.placing(CrossSection(0.0, 0.0))
                    assertEquals(name, -hand * half, inner.lateral, 1e-12)
                    assertEquals(name, 0.0, inner.height, 1e-12)
                    assertEquals(name, cant / 1_000, outer.height, 1e-12)
                    assertEquals(name, cant / 1_000, pose.outerRailLiftMetres, 1e-12)
                    assertEquals(name, pose.lateralOffset, centre.lateral, 1e-12)
                    assertEquals(name, pose.centreLiftMetres, centre.height, 1e-12)
                    assertEquals(name, cant / 2_000, pose.centreLiftMetres, 1e-12)
                    // The roof goes towards the inside of the curve.
                    assertTrue(name, pose.up.lateral * hand < 0)
                    assertEquals(name, 1.0, pose.up.lateral * pose.up.lateral + pose.up.height * pose.up.height, 1e-12)
                }
            }
        }
    }

    @Test
    fun aCarsUndersideStaysAboveBothRails() {
        // A Shinkansen's half-width, 0.3 m above the rails, at the limit.
        for ((name, profile) in profiles) {
            val half = profile.railCentreMm / 2_000
            for (hand in listOf(1.0, -1.0)) {
                val pose = Cant.pose(hand * profile.maxCantMm, profile, exaggeration = 3.0)
                assertEquals(name, Cant.MAX_ROLL_RADIANS, abs(pose.rollRadians), 0.0)
                val a = pose.placing(CrossSection(-half, 0.0))
                val b = pose.placing(CrossSection(half, 0.0))
                for (lateral in steps(-1.69, 1.69, 0.13)) {
                    val under = pose.placing(CrossSection(lateral, 0.3))
                    assertTrue(name, under.height > 0)
                    // Its distance from the line through the rail heads.
                    val off = ((b.lateral - a.lateral) * (under.height - a.height) -
                        (b.height - a.height) * (under.lateral - a.lateral)) / (2 * half)
                    assertEquals(name, 0.3, off, 1e-12)
                }
            }
        }
    }

    // endregion

    // region Along a track

    @Test
    fun aCurveReachesItsCantAndTheStraightStaysLevel() {
        for ((name, profile) in profiles) {
            for (hand in listOf(1.0, -1.0)) {
                val layout = Cant.layout(track(600.0, hand * 1.2), 90.0, profile)
                val due = Cant.designCantMm(600.0, 90.0, profile)
                assertTrue(due > 0)
                assertEquals(name, hand * due, layout.signedCantMm(760.0), 5.0)
                for (distance in steps(0.0, 350.0, 5.0)) assertEquals(name, 0.0, layout.signedCantMm(distance), 0.0)
                for (station in layout.stations) {
                    assertTrue(name, station.cantMm * hand >= 0)
                    assertTrue(name, abs(station.cantMm) <= abs(station.designCantMm))
                }
                assertGentle(layout, name)
            }
        }
    }

    @Test
    fun platformsAndTurnoutsAreLevelAndTheRampsBesideThemAreGentle() {
        // A platform, a turnout shorter than a step, a crossing at one place, one written end first,
        // and one past the track's end.
        val points = track(500.0, 2.8)
        val end = Cant.Path(points).length
        val zones = listOf(
            ZeroZone(520.0, 741.3),
            ZeroZone(902.1, 903.4),
            ZeroZone(1_101.7, 1_101.7),
            ZeroZone(1_333.0, 1_301.0),
            ZeroZone(end + 10, end + 200),
        )
        for ((name, profile) in profiles) {
            val layout = Cant.layout(points, 100.0, profile, zones)
            for (zone in zones.dropLast(1)) {
                for (k in 0..100) {
                    val distance = if (k == 100) zone.end else zone.start + (zone.end - zone.start) * k / 100
                    assertEquals("$name at $distance", 0.0, layout.signedCantMm(distance), 0.0)
                    assertEquals(name, 0.0, layout.pose(distance).rollRadians, 0.0)
                }
                // One in n from the zone's end, no more.
                assertEquals(name, 5_000 / profile.rampFactor, layout.signedCantMm(zone.end + 5), 1e-9)
            }
            assertTrue(name, layout.signedCantMm(end) <= 10_000 / profile.rampFactor + 1e-9)
            // Between them the curve still gets what it is due, L = n × C on.
            val due = Cant.designCantMm(500.0, 100.0, profile)
            assertEquals(name, due / 2, layout.signedCantMm(741.3 + profile.rampFactor * due / 1_000 / 2), 1.5)
            assertGentle(layout, name)
        }
        // All of it a platform.
        val level = Cant.layout(points, 100.0, CantProfile.tra, listOf(ZeroZone(-50.0, 9_999.0)))
        assertTrue(level.stations.all { it.cantMm == 0.0 && it.designCantMm >= 0 })
    }

    @Test
    fun anSCurvePassesThroughLevelAsGently() {
        // The hand changes at 760 m, between the stations at 756 and 763, and neither reads past it:
        // two ramps meet there with nothing straight between, and together are no steeper than one.
        for ((name, profile) in profiles) {
            val layout = Cant.layout(track(400.0, 0.9, back = true), 80.0, profile, sample = 3.0, step = 7.0)
            assertTrue(name, layout.stations.zipWithNext().any { (a, b) -> a.designCantMm * b.designCantMm < 0 })
            assertTrue(name, layout.signedCantMm(580.0) > 40)
            assertTrue(name, layout.signedCantMm(940.0) < -40)
            assertGentle(layout, name)
        }
    }

    // endregion

    private companion object {
        /** The bits of every cant in [cantsAreTheSameBitsOnBothPlatforms]. */
        const val CANTS = "18953c614ad6f1aa"

        /** The bits of every station in [aLayoutIsTheSameBitsOnBothPlatforms]. */
        const val LAYOUT = "e10d078b674eeb03"
    }
}
