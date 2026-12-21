package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AirRotationAdvisory.AirportOperatingWindow
import io.github.a91453.railwaygame.AirRotationAdvisory.Phase
import io.github.a91453.railwaygame.AirRotationAdvisory.RotationIssue
import io.github.a91453.railwaygame.AirRotationAdvisory.RotationLeg
import io.github.a91453.railwaygame.AirRotationAdvisory.ServiceLevel
import io.github.a91453.railwaygame.AirRotationAdvisory.TurnaroundProfile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1732: iOS `AirRotationAdvisoryTests` (decision 1407), case for
 * case: the turnaround each size needs, how a late arrival carries to the
 * next legs, and whether each take-off and landing keeps its airport's hours.
 */
class AirRotationAdvisoryTest {
    private val advisory = AirRotationAdvisory
    private val narrow = ApronAircraftSize.NARROW_BODY

    private fun window(key: String): AirportOperatingWindow {
        val window = AirportOperatingWindow.of(key)
        assertTrue(key, window != null)
        return window!!
    }

    // Turnaround profiles

    @Test
    fun everySizeHasAProfileWhoseShortestTurnFitsTheScheduledOne() {
        for (size in ApronAircraftSize.entries) {
            val profile = TurnaroundProfile.of(size)
            assertEquals(size, profile.size)
            assertTrue("$size", profile.minimumMinutes > 0)
            assertTrue("$size", profile.minimumMinutes <= profile.minimumFullServiceMinutes)
            assertTrue("$size", profile.minimumFullServiceMinutes <= profile.scheduledMinutes)
            assertEquals(profile.minimumMinutes, profile.minimumMinutes(ServiceLevel.QUICK))
            assertEquals(profile.minimumFullServiceMinutes, profile.minimumMinutes(ServiceLevel.FULL))
        }
        val table = ApronAircraftSize.entries.map { size ->
            val p = TurnaroundProfile.of(size)
            listOf(p.minimumMinutes, p.minimumFullServiceMinutes, p.scheduledMinutes, p.slackMinutes(), p.slackMinutes(ServiceLevel.FULL))
        }
        assertEquals(
            listOf(listOf(15L, 15L, 20L, 5L, 5L), listOf(20L, 20L, 30L, 10L, 10L), listOf(25L, 38L, 45L, 20L, 7L), listOf(34L, 62L, 90L, 56L, 28L)),
            table,
        )
    }

    @Test
    fun theNarrowBodysScheduledTurnIsGameCoresTurnaround() {
        assertEquals(AirRotationAdvisory.GAME_CORE_TURNAROUND_MINUTES, TurnaroundProfile.of(narrow).scheduledMinutes)
        // The ground minutes are part of each flight, not slack.
        assertEquals(30L, AirRotationAdvisory.GAME_CORE_GROUND_MINUTES)
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Passenger/AirRoute.swift").readText()
        assertTrue(swift.contains("static let turnaroundMinutes: Int64 = ${AirRotationAdvisory.GAME_CORE_TURNAROUND_MINUTES}"))
        assertTrue(swift.contains("static let groundMinutes: Int64 = ${AirRotationAdvisory.GAME_CORE_GROUND_MINUTES}"))
    }

    // Delay carried and absorbed

    @Test
    fun oneTurnAbsorbsUpToItsSlack() {
        assertEquals(0L, advisory.propagatedDelay(15, 45, 25))
        assertEquals(0L, advisory.propagatedDelay(20, 45, 25))
        assertEquals(15L, advisory.propagatedDelay(35, 45, 25))
        assertEquals(0L, advisory.propagatedDelay(-10, 45, 25))
        // A turn shorter than the shortest makes its shortfall late.
        assertEquals(5L, advisory.propagatedDelay(0, 20, 25))
    }

    /** Songshan, Penghu and back to Penghu, 45-minute turns of a narrow-body (shortest 25, slack 20). */
    private val threeLegs = listOf(
        RotationLeg("tsa", "mzg", 480, 530),
        RotationLeg("mzg", "tsa", 575, 625),
        RotationLeg("tsa", "mzg", 670, 720),
    )

    @Test
    fun threeLegsCarryThirtyFiveMinutesAsFifteenThenNone() {
        val result = advisory.evaluateRotation(threeLegs, narrow, initialDelayMinutes = 35)
        assertEquals(listOf(35L, 15L, 0L), result.legs.map { it.departureDelayMinutes })
        assertEquals(listOf(35L, 15L, 0L), result.legs.map { it.arrivalDelayMinutes })
        assertEquals(listOf(0L, 45L, 45L), result.legs.map { it.scheduledTurnMinutes })
        assertEquals(listOf(0L, 20L, 15L), result.legs.map { it.absorbedMinutes })
        assertEquals(35L, result.totalAbsorbedMinutes)
        assertEquals(0L, result.finalArrivalDelayMinutes)
        assertEquals(listOf(515L, 590L, 670L), result.legs.map { it.actualDepartureMinute })
        assertEquals(emptyList<RotationIssue>(), result.issues)
        assertTrue(result.isFeasible)
    }

    @Test
    fun fifteenMinutesLateIsAbsorbedByTheFirstTurn() {
        val result = advisory.evaluateRotation(threeLegs, narrow, initialDelayMinutes = 15)
        assertEquals(listOf(15L, 0L, 0L), result.legs.map { it.departureDelayMinutes })
        assertEquals(15L, result.totalAbsorbedMinutes)
    }

    @Test
    fun aLegsOwnDelayAddsToItsArrival() {
        val legs = threeLegs.toMutableList()
        legs[1] = RotationLeg("mzg", "tsa", 575, 625, addedDelayMinutes = 30)
        val result = advisory.evaluateRotation(legs, narrow)
        assertEquals(listOf(0L, 0L, 10L), result.legs.map { it.departureDelayMinutes })
        assertEquals(listOf(0L, 30L, 10L), result.legs.map { it.arrivalDelayMinutes })
    }

    @Test
    fun aFullServiceTurnLeavesLessSlack() {
        val result = advisory.evaluateRotation(threeLegs, narrow, ServiceLevel.FULL, initialDelayMinutes = 20)
        assertEquals(listOf(20L, 13L, 6L), result.legs.map { it.departureDelayMinutes })
        assertEquals(listOf(0L, 38L, 38L), result.legs.map { it.minimumTurnMinutes })
    }

    @Test
    fun wideBodyAndCommuterSlack() {
        val wide = listOf(RotationLeg("hkg", "tpe", 600, 700), RotationLeg("tpe", "hkg", 790, 890))
        assertEquals(
            listOf(60L, 4L),
            advisory.evaluateRotation(wide, ApronAircraftSize.WIDE_BODY, initialDelayMinutes = 60).legs.map { it.departureDelayMinutes },
        )
        assertEquals(
            listOf(60L, 32L),
            advisory.evaluateRotation(wide, ApronAircraftSize.WIDE_BODY, ServiceLevel.FULL, 60).legs.map { it.departureDelayMinutes },
        )
        val commuter = listOf(RotationLeg("ttt", "kyd", 480, 510), RotationLeg("kyd", "ttt", 530, 560))
        val result = advisory.evaluateRotation(commuter, ApronAircraftSize.COMMUTER, initialDelayMinutes = 12)
        assertEquals(listOf(12L, 7L), result.legs.map { it.departureDelayMinutes })
        assertEquals(emptyList<RotationIssue>(), result.issues)
    }

    // Turns that cannot be flown

    @Test
    fun aTurnShorterThanTheShortestCannotBeFlown() {
        val legs = listOf(RotationLeg("tsa", "mzg", 480, 530), RotationLeg("mzg", "tsa", 550, 600))
        val result = advisory.evaluateRotation(legs, narrow)
        assertEquals(listOf<RotationIssue>(RotationIssue.InfeasibleTurnaround(1, 20, 25)), result.issues)
        assertEquals(listOf(0L, 5L), result.legs.map { it.departureDelayMinutes })
        assertFalse(result.isFeasible)
    }

    @Test
    fun aTurnOfJustTheShortestHasNoBuffer() {
        val legs = listOf(RotationLeg("tsa", "mzg", 480, 530), RotationLeg("mzg", "tsa", 555, 605))
        val result = advisory.evaluateRotation(legs, narrow, initialDelayMinutes = 12)
        assertEquals(listOf<RotationIssue>(RotationIssue.NoBuffer(1)), result.issues)
        assertEquals(listOf(12L, 12L), result.legs.map { it.departureDelayMinutes })
        assertTrue(result.isFeasible)
    }

    @Test
    fun aLegThatDoesNotLeaveWhereTheLastLandedIsDisconnected() {
        val legs = listOf(RotationLeg("tsa", "mzg", 480, 530), RotationLeg("khh", "mzg", 600, 650))
        val result = advisory.evaluateRotation(legs, narrow)
        assertEquals(listOf<RotationIssue>(RotationIssue.DisconnectedAirport(1, "mzg", "khh")), result.issues)
        assertFalse(result.isFeasible)
    }

    @Test
    fun unknownAirportsAndBackwardTimesAreReported() {
        val result = advisory.evaluateRotation(listOf(RotationLeg("tsa", "nrt", 600, 590)), narrow)
        assertEquals(listOf(RotationIssue.InvalidTimes(0), RotationIssue.UnknownAirport(0, "nrt")), result.issues)
        assertFalse(result.isFeasible)
        assertEquals(emptyList<RotationIssue>(), advisory.evaluateRotation(emptyList(), ApronAircraftSize.REGIONAL).issues)
    }

    // Airport hours

    @Test
    fun aLateLandingAfterSongshansCurfewBreachesIt() {
        val leg = RotationLeg("rmq", "tsa", 1_300, 1_350)
        val result = advisory.evaluateRotation(listOf(leg), narrow, initialDelayMinutes = 40)
        assertEquals(listOf<RotationIssue>(RotationIssue.CurfewBreach(0, "tsa", Phase.ARRIVAL, 1_390, 10, 410)), result.issues)
        assertFalse(result.isFeasible)
    }

    @Test
    fun aLateLandingPastMidnightBreachesKaohsiungsCurfew() {
        val leg = RotationLeg("hkg", "khh", 1_300, 1_420)
        val late = advisory.evaluateRotation(listOf(leg), narrow, initialDelayMinutes = 35)
        assertEquals(1_455L, late.legs[0].actualArrivalMinute)
        assertEquals(listOf<RotationIssue>(RotationIssue.CurfewBreach(0, "khh", Phase.ARRIVAL, 15, 15, 375)), late.issues)
        // On time it lands twenty minutes before the curfew: too thin.
        val onTime = advisory.evaluateRotation(listOf(leg), narrow)
        assertEquals(listOf<RotationIssue>(RotationIssue.ThinCurfewMargin(0, "khh", 20)), onTime.issues)
        assertTrue(onTime.isFeasible)
    }

    @Test
    fun kaohsiungOpensAtHalfPastSixOnTheSecondDay() {
        val early = RotationLeg("khh", "hkg", 1_800, 1_900)
        assertEquals(
            listOf<RotationIssue>(RotationIssue.CurfewBreach(0, "khh", Phase.DEPARTURE, 360, 360, 30)),
            advisory.evaluateRotation(listOf(early), narrow).issues,
        )
        val open = RotationLeg("khh", "hkg", 1_830, 1_930)
        assertEquals(emptyList<RotationIssue>(), advisory.evaluateRotation(listOf(open), narrow).issues)
    }

    @Test
    fun hongKongsNightIsQuietButOpen() {
        val leg = RotationLeg("khh", "hkg", 1_350, 1_450)
        val result = advisory.evaluateRotation(listOf(leg), narrow)
        assertEquals(listOf<RotationIssue>(RotationIssue.QuietHours(0, "hkg", Phase.ARRIVAL, 10)), result.issues)
        assertTrue(result.isFeasible)
    }

    @Test
    fun theWindowsBoundsAreAllowed() {
        val songshan = window("tsa")
        assertTrue(songshan.allows(360))
        assertTrue(songshan.allows(1_380))
        assertFalse(songshan.allows(1_381))
        assertFalse(songshan.allows(359))
        val kaohsiung = window("khh")
        assertTrue(kaohsiung.allows(1_440))
        assertTrue(kaohsiung.allows(2_880))
        assertFalse(kaohsiung.allows(1_441))
        assertTrue(window("hkg").allows(-1))
    }

    // The catalogue

    @Test
    fun everyCatalogueAirportHasItsHours() {
        val places = AirportOperatingWindow.CATALOG_HOURS
        assertEquals(places.map { it.first }, AirportOperatingWindow.all.map { it.key })
        for ((w, place) in AirportOperatingWindow.all.zip(places)) {
            val (key, first, last) = place
            assertEquals(key, first, w.catalogFirstHour)
            assertEquals(key, last, w.catalogLastHour)
            assertTrue(key, w.openMinute >= first.toLong() * 60)
            assertTrue(key, w.closeMinute <= last.toLong() * 60)
            assertTrue(key, w.openMinute < w.closeMinute)
            if (AirportOperatingWindow.REFINED_MINUTES[key] == null) {
                assertEquals(key, first.toLong() * 60, w.openMinute)
                assertEquals(key, last.toLong() * 60, w.closeMinute)
            }
            assertEquals(w, AirportOperatingWindow.of(key))
        }
        val keys = places.map { it.first }.toSet()
        assertTrue(keys.containsAll(AirportOperatingWindow.REFINED_MINUTES.keys))
        assertTrue(keys.containsAll(AirportOperatingWindow.QUIET_MINUTES.keys))
        assertEquals(listOf("tpe1", "tpe2", "hkg", "kkj", "kix"), AirportOperatingWindow.all.filter { it.isAllDay }.map { it.key })
        assertEquals(listOf("hkg"), AirportOperatingWindow.all.filter { it.quietHours != null }.map { it.key })
        assertTrue(AirportOperatingWindow.all.filter { it.quietHours != null }.all { it.isAllDay })
    }

    @Test
    fun catalogueHoursMatchTheIosCatalogue() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/AirportCatalog.swift").readText()
        val found = Regex("""Place\(key: "([a-z0-9]+)".*?firstHour: (\d+), lastHour: (\d+)""", RegexOption.DOT_MATCHES_ALL)
            .findAll(swift)
            .map { Triple(it.groupValues[1], it.groupValues[2].toInt(), it.groupValues[3].toInt()) }
            .toList()
        assertEquals(29, found.size)
        assertEquals(found, AirportOperatingWindow.CATALOG_HOURS)
    }

    @Test
    fun kaohsiungsCurfewEndsAtHalfPastSixAndTaoyuanAnswersForBothTerminals() {
        val kaohsiung = window("khh")
        assertEquals(6, kaohsiung.catalogFirstHour)
        assertEquals(390L, kaohsiung.openMinute)
        assertEquals(1_440L, kaohsiung.closeMinute)
        assertEquals(AirportOperatingWindow.of("tpe1"), AirportOperatingWindow.of("tpe"))
        assertNull(AirportOperatingWindow.of("nrt"))
    }

    @Test
    fun clockWrapsBothWays() {
        assertEquals(0L, AirRotationAdvisory.clock(0))
        assertEquals(1_439L, AirRotationAdvisory.clock(-1))
        assertEquals(15L, AirRotationAdvisory.clock(1_455))
        assertEquals(0L, AirRotationAdvisory.clock(2_880))
    }
}
