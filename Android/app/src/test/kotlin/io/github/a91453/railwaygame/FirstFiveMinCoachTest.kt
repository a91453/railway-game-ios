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
        assertNull(FirstFiveMinCoach.current(emptySet(), freshRealMap.copy(isRealMap = false)))
        assertFalse(FirstFiveMinCoach.isEligible(CoachStep.BUY_FIRST_LINE, freshRealMap.copy(ownedLines = 1)))
    }

    @Test
    fun aLaterStep_neverJumpsAheadOfOneStillWaiting() {
        // A train runs and the day has turned, but the first card's moment has not come (not a real map).
        val context = CoachContext(isRealMap = false, activeTrains = 3, is3DActive = true, gameDay = 4)
        assertNull(FirstFiveMinCoach.current(emptySet(), context))
        // Headway waits for a line, even with the later gates open.
        val headwayWaits = CoachContext(ownedLines = 0, activeTrains = 2, is3DActive = true, gameDay = 3)
        assertNull(FirstFiveMinCoach.current(setOf(CoachStep.BUY_FIRST_LINE), headwayWaits))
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
        assertNull("no train yet", FirstFiveMinCoach.current(done, context))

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
        val in2D = CoachContext(is3DActive = false, followingTrain = true, financeOpen = true, gameDay = 9)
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
        // Dismissed though still eligible: the card does not come back.
        assertNull(FirstFiveMinCoach.current(once, freshRealMap))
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
}
