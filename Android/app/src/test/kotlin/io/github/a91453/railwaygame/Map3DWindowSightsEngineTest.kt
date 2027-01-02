package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import java.util.Locale
import kotlin.math.cos
import kotlin.math.sin
import io.github.a91453.railwaygame.Map3DWindowSightsEngine as Sights

/**
 * Decision 2583: [Map3DWindowSightsEngine] against Swift's `Map3DWindowSights`:
 * the same rules, the same lines for the same way, and a lock on the file.
 */
class Map3DWindowSightsEngineTest {
    /** The rules ported here, as Swift has them. When this changes: port the change, then its lock. */
    @Test
    fun theSwiftFileIsTheOnePorted() {
        val text = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DWindowSights.swift").readText()
        val sha = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }
        assertEquals("Map3DWindowSights.swift changed: port the change, then its lock", SWIFT_SHA, sha)
    }

    private fun landmark(id: String, x: Double, y: Double, height: Double = 100.0, isLead: Boolean = false) =
        Sights.Landmark(id, RailPassportText("Tower $id", "塔 $id", "塔 $id"), x, y, height, isLead)

    /** A straight way of [count] places 200 m apart from (0, 0), south when [dy] is 1. */
    private fun way(dx: Double = 0.0, dy: Double = 1.0, count: Int = 21, tunnel: IntRange = IntRange.EMPTY, turnedFrom: Int = Int.MAX_VALUE) =
        (0 until count).map {
            val along = it * 200.0
            Sights.Spot(along, dx * along, dy * along, dx, dy, it in tunnel, it >= turnedFrom)
        }

    private fun sights(landmark: Sights.Landmark, way: List<Sights.Spot>, inCity: Boolean = false) =
        Sights.sights(listOf(landmark), way, endsOpen = false, inCity = { inCity }, passAt = { it / 20 })

    @Test
    fun theSideTurnsWithTheWayItRuns() {
        assertEquals(Map3DWindowSide.LEFT, sights(landmark("a", 250.0, 2_050.0), way()).single().side)
        assertEquals(Map3DWindowSide.RIGHT, sights(landmark("a", 250.0, -2_050.0), way(dy = -1.0)).single().side)
        assertTrue("past the turn", sights(landmark("a", 250.0, 3_000.0), way(turnedFrom = 10)).isEmpty())
    }

    @Test
    fun whatIsWorthTelling() {
        assertTrue("in a tunnel", sights(landmark("a", 250.0, 2_050.0), way(tunnel = 0..20)).isEmpty())
        assertTrue("a station", sights(landmark("hakata-station", 50.0, 2_000.0), way()).isEmpty())
        assertEquals(1, sights(landmark("a", 300.0, 2_050.0, height = 5.0), way()).size)
        assertEquals(0, sights(landmark("a", 310.0, 2_050.0, height = 29.0), way()).size)
        assertEquals(1, sights(landmark("a", 1_500.0, 2_050.0, height = 5.0, isLead = true), way()).size)
        assertEquals(0, sights(landmark("a", 1_510.0, 2_050.0), way()).size)
        assertEquals(0, sights(landmark("a", 610.0, 2_050.0), way(), inCity = true).size)
    }

    private fun moment(now: Double, tenths: Long = 1, train: Long = 1, turns: Int = 0, inTunnel: Boolean = false) =
        Sights.Moment(Sights.Trip(train, 0, turns), now, tenths, inTunnel)

    private fun sight(id: String, passAt: Double) =
        Sights.Sight(id, RailPassportText("Turtle Island", "龜山島", "亀山島"), Map3DWindowSide.LEFT, passAt * 20, 200.0, passAt)

    @Test
    fun theLineAtEachSpeed() {
        val guide = Sights.Guide()
        val ahead = listOf(sight("a", 1_000.0))
        assertNull(guide.line(moment(800.0), ahead))
        assertEquals("左側，約 2 分鐘後：龜山島", guide.line(moment(880.0), ahead)?.text(DisplayLanguage.TRADITIONAL_CHINESE))
        assertEquals("Left, in about 2 min: Turtle Island", guide.line(moment(880.0), ahead)?.text(DisplayLanguage.ENGLISH))
        assertEquals("左側、約2分後：亀山島", guide.line(moment(880.0), ahead)?.text(DisplayLanguage.JAPANESE))
        assertEquals("左側，快到了：龜山島", guide.line(moment(880.0, tenths = 10), ahead)?.text(DisplayLanguage.TRADITIONAL_CHINESE))
        assertNull(guide.line(moment(880.0, tenths = 60), ahead))
        assertEquals("左側：龜山島", guide.line(moment(1_010.0), ahead)?.text(DisplayLanguage.TRADITIONAL_CHINESE))
        assertNull(guide.line(moment(1_021.0), emptyList()))
    }

    @Test
    fun onceATripAndThreeMinutesApart() {
        val guide = Sights.Guide()
        val ahead = listOf(sight("a", 1_000.0), sight("b", 1_060.0), sight("c", 1_150.0))
        assertEquals("a", guide.line(moment(900.0), ahead)?.id)
        assertNull(guide.line(moment(1_030.0), ahead))
        assertEquals("c", guide.line(moment(1_080.0), ahead)?.id)
        assertNull("told already", guide.line(moment(1_900.0), listOf(sight("a", 2_000.0))))
        assertNotNull("turned back", guide.line(moment(1_900.0, turns = 1), listOf(sight("a", 2_000.0))))
    }

    @Test
    fun nothingInATunnelNorSwitchedOff() {
        val guide = Sights.Guide()
        val ahead = listOf(sight("a", 1_000.0))
        assertNull(guide.line(moment(880.0), ahead, isEnabled = false))
        assertNull(guide.line(moment(880.0, inTunnel = true), ahead))
        assertNotNull(guide.line(moment(890.0), ahead))
        assertFalse(Sights.Guide.isReadable(600))
    }

    /** The same way, landmarks and hour as `Map3DWindowSightsTests.testTheLinesOfTheAndroidTwin`. */
    @Test
    fun theLinesAreSwifts() {
        var x = 0.0
        var y = 0.0
        val spots = (0 until 40).map {
            val dx = sin(it * 0.1)
            val dy = cos(it * 0.1)
            Sights.Spot(it * 200.0, x, y, dx, dy, it in 12..15, it >= 36).also {
                x += dx * 200
                y += dy * 200
            }
        }
        val landmarks = (0 until 40).map {
            landmark("t$it", (it * 7_919 % 6_001) - 1_500.0, (it * 104_729 % 5_003) - 2_500.0, (it * 13 % 60).toDouble(), it % 5 == 0)
        }
        val found = Sights.sights(landmarks, spots, endsOpen = true, inCity = { it.along > 4_000 }, passAt = { it / 20 })
        val lines = found.map { "${it.id} ${it.side.rawValue} " + "%.1f %.1f %.2f".format(Locale.ROOT, it.along, it.away, it.passAt) }.toMutableList()
        val guide = Sights.Guide()
        var before: String? = null
        for (now in 0 until 420 step 5) {
            val tenths = listOf(1L, 1L, 10L, 1L, 60L)[now / 50 % 5]
            val line = guide.line(moment(now.toDouble(), tenths), found.filter { it.passAt >= now })?.text(DisplayLanguage.ENGLISH)
            if (line != before) lines += "$now ${line ?: "-"}"
            before = line
        }
        assertEquals(TWIN_LINES, lines)
    }

    private companion object {
        const val SWIFT_SHA = "4758b4ab5a06a75dd95e20fd97837082b94a7b7787ed886f19017d797a5793fe"
        val TWIN_LINES = listOf(
            "t22 right 158.0 1311.0 7.90",
            "t7 right 165.0 76.0 8.25",
            "t35 right 683.7 487.2 34.19",
            "t4 right 1160.3 116.8 58.02",
            "t20 left 1253.1 643.9 62.65",
            "t32 right 1442.6 741.3 72.13",
            "t36 left 1497.3 1397.5 74.86",
            "t17 left 2200.0 98.5 110.00",
            "t30 right 3262.9 390.6 163.14",
            "t5 left 3495.5 1259.8 174.77",
            "t2 left 3634.6 232.0 181.73",
            "t15 right 4200.0 710.1 210.00",
            "t18 left 4504.8 270.6 225.24",
            "t34 right 5275.9 4.3 263.80",
            "t6 right 5993.2 47.5 299.66",
            "0 Right: Tower t22",
            "30 -",
            "180 Left: Tower t2",
            "200 -",
        )
    }
}
