package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1748: the first five minutes' coach cards, their order, gates and storage. */
class FirstFiveMinCoachTest {

    private val freshRealMap = CoachContext(isRealMap = true, is3DActive = true)

    @Test
    fun fiveSteps_inTheLaunchOrder_withStableIds() {
        assertEquals(
            listOf(
                CoachStep.BUY_FIRST_LINE, CoachStep.SET_HEADWAY, CoachStep.FOLLOW_IN_3D,
                CoachStep.CAMERA_3D_GESTURES, CoachStep.CHECK_FINANCE,
            ),
            CoachStep.ORDER,
        )
        assertEquals(5, CoachStep.COUNT)
        assertEquals((1..5).toList(), CoachStep.ORDER.map { it.number })
        assertEquals(
            listOf("buy_first_line", "set_headway", "follow_in_3d", "camera_3d_gestures", "check_finance"),
            CoachStep.ORDER.map { it.id },
        )
        for (step in CoachStep.ORDER) {
            assertEquals(step, CoachStep.fromId(step.id))
            assertFalse(step.id.contains(','))
        }
        assertNull(CoachStep.fromId("nope"))
    }

    @Test
    fun firstCard_asksToBuyALine_onlyOnARealMapWithNoLines() {
        assertEquals(CoachStep.BUY_FIRST_LINE, FirstFiveMinCoach.current(emptySet(), freshRealMap))
        assertFalse(FirstFiveMinCoach.isEligible(CoachStep.BUY_FIRST_LINE, freshRealMap.copy(isRealMap = false)))
        assertFalse(FirstFiveMinCoach.isEligible(CoachStep.BUY_FIRST_LINE, freshRealMap.copy(ownedLines = 1)))
    }

    @Test
    fun aMapWithNoRealLinesAndNoLines_isNotStuck_atStepsThatDoNotApply() {
        // Decision 2559: nothing to buy, no line to set, no train to follow; the camera and the books are there.
        var context = CoachContext(isRealMap = false, ownedLines = 0, activeTrains = 0, is3DActive = true, gameDay = 1)
        var done = FirstFiveMinCoach.complete(emptySet(), context)
        assertEquals(CoachStep.CAMERA_3D_GESTURES, FirstFiveMinCoach.current(done, context))

        done = FirstFiveMinCoach.dismiss(done, CoachStep.CAMERA_3D_GESTURES)
        assertNull("day 1: nothing applies yet", FirstFiveMinCoach.current(done, context))
        context = context.copy(gameDay = 2)
        assertEquals(CoachStep.CHECK_FINANCE, FirstFiveMinCoach.current(done, context))

        // In 2D on the first day nothing applies, and nothing is shown.
        assertNull(FirstFiveMinCoach.current(emptySet(), CoachContext()))
    }

    @Test
    fun aStepPassedBy_isNotDone_andComesBackBeforeLaterOnes_onceItApplies() {
        val blank = CoachContext(isRealMap = false, is3DActive = true, gameDay = 3)
        var done = FirstFiveMinCoach.dismiss(emptySet(), CoachStep.CAMERA_3D_GESTURES)
        assertEquals(CoachStep.CHECK_FINANCE, FirstFiveMinCoach.current(done, blank))
        assertEquals(setOf(CoachStep.CAMERA_3D_GESTURES), done)

        // A line of the player's own: how often it runs comes before the books.
        val withLine = blank.copy(ownedLines = 1)
        done = FirstFiveMinCoach.complete(done, withLine)
        assertEquals(CoachStep.SET_HEADWAY, FirstFiveMinCoach.current(done, withLine))
        // The next game, on a real map: its first line is still to be bought.
        assertEquals(CoachStep.BUY_FIRST_LINE, FirstFiveMinCoach.current(setOf(CoachStep.CAMERA_3D_GESTURES), freshRealMap.copy(gameDay = 3)))
    }

    @Test
    fun whateverTheGameIsLike_aStepThatAppliesIsShown_andTheEarliestOfThem() {
        for (real in listOf(false, true)) for (lines in 0..1) for (trains in 0..1) for (in3D in listOf(false, true)) for (day in 1..2) {
            val context = CoachContext(real, lines, trains, in3D, day)
            for (mask in 0 until (1 shl CoachStep.COUNT)) {
                val done = CoachStep.ORDER.filter { mask and (1 shl it.ordinal) != 0 }.toSet()
                val open = CoachStep.ORDER.filter { it !in done && FirstFiveMinCoach.isEligible(it, context) }
                assertEquals("$context $done", open.minByOrNull { it.number }, FirstFiveMinCoach.current(done, context))
            }
        }
    }

    @Test
    fun steps_walkInOrder_asTheGameMovesOn() {
        var done = emptySet<CoachStep>()
        var context = freshRealMap
        assertEquals(CoachStep.BUY_FIRST_LINE, FirstFiveMinCoach.current(done, context))

        context = context.copy(ownedLines = 1)
        done = FirstFiveMinCoach.complete(done, context)
        assertEquals(setOf(CoachStep.BUY_FIRST_LINE), done)
        assertEquals(CoachStep.SET_HEADWAY, FirstFiveMinCoach.current(done, context))

        context = context.copy(lineOpened = true)
        done = FirstFiveMinCoach.complete(done, context)
        context = context.copy(lineOpened = false)
        // No train yet: in 2D nothing else applies; in 3D the camera does (decision 2559).
        assertNull(FirstFiveMinCoach.current(done, context.copy(is3DActive = false)))
        assertEquals(CoachStep.CAMERA_3D_GESTURES, FirstFiveMinCoach.current(done, context))

        context = context.copy(activeTrains = 1)
        assertEquals(CoachStep.FOLLOW_IN_3D, FirstFiveMinCoach.current(done, context))

        context = context.copy(followingTrain = true)
        done = FirstFiveMinCoach.complete(done, context)
        assertEquals(CoachStep.CAMERA_3D_GESTURES, FirstFiveMinCoach.current(done, context))

        // The gesture hint stays however long the 3D map is used, until dismissed.
        repeat(3) { done = FirstFiveMinCoach.complete(done, context.copy(gameDay = 5)) }
        assertEquals(CoachStep.CAMERA_3D_GESTURES, FirstFiveMinCoach.current(done, context.copy(gameDay = 5)))
        done = FirstFiveMinCoach.dismiss(done, CoachStep.CAMERA_3D_GESTURES)

        assertNull("day 1", FirstFiveMinCoach.current(done, context.copy(gameDay = 1)))
        context = context.copy(gameDay = 2)
        assertEquals(CoachStep.CHECK_FINANCE, FirstFiveMinCoach.current(done, context))

        done = FirstFiveMinCoach.complete(done, context.copy(financeOpen = true))
        assertTrue(FirstFiveMinCoach.isFinished(done))
        assertNull(FirstFiveMinCoach.current(done, context))
    }

    @Test
    fun gestureHint_waitsForThe3DMap_andIsNeverDoneByItself() {
        val done = setOf(CoachStep.BUY_FIRST_LINE, CoachStep.SET_HEADWAY, CoachStep.FOLLOW_IN_3D)
        val in2D = CoachContext(is3DActive = false, followingTrain = true, financeOpen = true, gameDay = 1)
        assertNull(FirstFiveMinCoach.current(done, in2D))
        assertFalse(CoachStep.CAMERA_3D_GESTURES in FirstFiveMinCoach.complete(done, in2D))
        assertEquals(CoachStep.CAMERA_3D_GESTURES, FirstFiveMinCoach.current(done, in2D.copy(is3DActive = true)))
    }

    @Test
    fun doingAStepEarly_marksItDone_soItIsNeverShownLater() {
        // A player who opens Finance and follows a train before buying a line.
        val context = freshRealMap.copy(financeOpen = true, followingTrain = true)
        val done = FirstFiveMinCoach.complete(emptySet(), context)
        assertEquals(setOf(CoachStep.FOLLOW_IN_3D, CoachStep.CHECK_FINANCE), done)
        assertEquals(CoachStep.BUY_FIRST_LINE, FirstFiveMinCoach.current(done, context))
        // An old save with lines skips the first card at once.
        val withLines = FirstFiveMinCoach.complete(emptySet(), freshRealMap.copy(ownedLines = 4))
        assertTrue(CoachStep.BUY_FIRST_LINE in withLines)
    }

    @Test
    fun complete_returnsTheSameSet_whenNothingIsNew() {
        val done = setOf(CoachStep.BUY_FIRST_LINE)
        assertSame(done, FirstFiveMinCoach.complete(done, freshRealMap.copy(ownedLines = 2)))
    }

    @Test
    fun dismiss_endsOnlyThatStep_andIsIdempotent() {
        val once = FirstFiveMinCoach.dismiss(emptySet(), CoachStep.BUY_FIRST_LINE)
        assertEquals(setOf(CoachStep.BUY_FIRST_LINE), once)
        assertEquals(once, FirstFiveMinCoach.dismiss(once, CoachStep.BUY_FIRST_LINE))
        // Dismissed though still eligible: the card does not come back, and the next that applies is shown.
        assertNull(FirstFiveMinCoach.current(once, freshRealMap.copy(is3DActive = false)))
        assertEquals(CoachStep.CAMERA_3D_GESTURES, FirstFiveMinCoach.current(once, freshRealMap))
        assertFalse(FirstFiveMinCoach.isFinished(once))
    }

    @Test
    fun storage_roundTrips_inTheCoachOrder() {
        assertEquals("", FirstFiveMinCoach.serialize(emptySet()))
        val some = setOf(CoachStep.CHECK_FINANCE, CoachStep.BUY_FIRST_LINE)
        assertEquals("buy_first_line,check_finance", FirstFiveMinCoach.serialize(some))
        assertEquals(some, FirstFiveMinCoach.parse(FirstFiveMinCoach.serialize(some)))
        val all = CoachStep.ORDER.toSet()
        assertEquals(all, FirstFiveMinCoach.parse(FirstFiveMinCoach.serialize(all)))
        for (step in CoachStep.ORDER) {
            assertEquals(setOf(step), FirstFiveMinCoach.parse(FirstFiveMinCoach.serialize(setOf(step))))
        }
    }

    @Test
    fun parse_ignoresNothingBlankUnknownAndRepeats() {
        assertEquals(emptySet<CoachStep>(), FirstFiveMinCoach.parse(null))
        assertEquals(emptySet<CoachStep>(), FirstFiveMinCoach.parse(""))
        assertEquals(emptySet<CoachStep>(), FirstFiveMinCoach.parse("  , ,"))
        assertEquals(
            setOf(CoachStep.SET_HEADWAY, CoachStep.FOLLOW_IN_3D),
            FirstFiveMinCoach.parse(" SET_HEADWAY ,unknown,follow_in_3d,,set_headway"),
        )
    }

    // ---- decision 2575: a hint never asks for what the player cannot do

    private fun money(cash: Long, loan: Long = 0L, unlimited: Boolean = false) = WorldEconomySummary(
        balanceCents = cash, unlimitedFunds = unlimited, managementMode = true, loanCents = loan,
        todayRevenueCents = 0L, todayCostCents = 0L, yesterdayRevenueCents = 0L, yesterdayCostCents = 0L,
        ridersInTransit = 0L, waitingTotal = 0L, todayFareTrips = 0L, yesterdayFareTrips = 0L,
        lineCount = 0, passengerStationCount = 0, depotCount = 0, trainCount = 0,
    )

    private fun line(cost: Long, owned: Boolean = false, affordable: Boolean = false) = BuyableLineSummary(
        key = "k$cost", code = "", defaultName = "", colorRgb = 0, stationCount = 2, trackLengthMetres = 1L, costCents = cost,
        isOwned = owned, isAffordable = affordable, isElevated = false, isLightRail = false, isUnderground = false,
        initialTrains = 1, carsPerTrain = 1, defaultHeadwayMinutes = 10,
    )

    @Test fun aLineIsInReach_onCashOrWhatTheBankStillLends() {
        fun can(economy: WorldEconomySummary?, vararg lines: BuyableLineSummary) = FirstFiveMinCoach.canBuyALine(economy, lines.toList(), 1_000L)
        assertTrue("not read yet", can(null, line(5_000L)))
        assertTrue("no list yet", can(money(0L)))
        assertTrue(can(money(0L, unlimited = true), line(5_000L)))
        assertTrue(can(money(500L), line(1_500L)))
        assertFalse(can(money(500L), line(1_501L)))
        assertFalse("the loan is used up", can(money(500L, loan = 1_000L), line(501L)))
        assertTrue("the cheapest counts", can(money(500L, loan = 1_000L), line(9_000L), line(400L, affordable = true)))
        assertFalse("one already owned is not for sale", can(money(500L, loan = 1_000L), line(400L, owned = true, affordable = true), line(9_000L)))
    }

    @Test fun withNoLineInReach_theCoachPointsToTheFinances_andComesBack() {
        val broke = CoachContext(isRealMap = true, canBuyALine = false)
        assertEquals(CoachStep.CHECK_FINANCE, FirstFiveMinCoach.current(emptySet(), broke))
        assertEquals("nothing is marked done", emptySet<CoachStep>(), FirstFiveMinCoach.complete(emptySet(), broke))
        assertEquals(CoachStep.BUY_FIRST_LINE, FirstFiveMinCoach.current(setOf(CoachStep.CHECK_FINANCE), broke.copy(canBuyALine = true)))
        assertNull("with a line running it is the day that counts", FirstFiveMinCoach.current(
            setOf(CoachStep.SET_HEADWAY), CoachContext(isRealMap = true, ownedLines = 1, canBuyALine = false),
        ))
    }

    /** No card holds the game or another card: each can be closed, whatever the state, and then the next may come. */
    @Test fun noStepEverBlocks() {
        for (real in listOf(false, true)) for (lines in 0..1) for (trains in 0..1) for (is3D in listOf(false, true)) for (day in 1..2) for (can in listOf(false, true)) {
            val context = CoachContext(isRealMap = real, ownedLines = lines, activeTrains = trains, is3DActive = is3D, gameDay = day, canBuyALine = can)
            var done = emptySet<CoachStep>()
            var shown = 0
            while (true) {
                val step = FirstFiveMinCoach.current(done, context) ?: break
                done = FirstFiveMinCoach.dismiss(done, step)
                assertTrue(++shown <= CoachStep.COUNT)
            }
        }
    }
}
