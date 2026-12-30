package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DrivenRun.Grade
import io.github.a91453.railwaygame.ManualDriveEngine.Course
import io.github.a91453.railwaygame.ManualDriveEngine.Drive
import io.github.a91453.railwaygame.ManualDriveEngine.Limit
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Rail
import io.github.a91453.railwaygame.RunChallengeScorecard.Limit as Cap
import io.github.a91453.railwaygame.RunChallengeSession.Call
import io.github.a91453.railwaygame.RunChallengeSession.End
import io.github.a91453.railwaygame.RunChallengeSession.Phase
import io.github.a91453.railwaygame.RunChallengeStop.Accuracy
import io.github.a91453.railwaygame.RunChallengeStop.Punctuality
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.ceil
import kotlin.math.max

/** Decision 2440: a whole trip driven by hand and what it came to, by the cases of `ManualDriveRunChallengeTests`. */
class ManualDriveRunChallengeEngineTest {
    private val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)

    private fun calls(count: Int) = (1..count).map { Call(StationID(it.toLong()), it) }

    private fun trip(count: Int) = requireNotNull(RunChallengeSession.of(7, calls(count)))

    private fun leg(metres: Double, scheduled: Double = 1_000.0, limits: List<Limit> = emptyList(), rail: Rail = Rail.DRY, protects: Boolean = true) =
        Drive(train, Course(stop = metres, limits = limits, scheduled = scheduled, rail = rail), assists = false, protects = protects)

    /** What a careful driver does now: power to just under the limit, the timetable's brake when it is due, then as much brake as stops the head on the point. */
    private fun careful(drive: Drive): Notch {
        val braking = drive.train.braking
        val due = drive.speed * drive.speed / (2 * braking * 0.8) + drive.speed * 1.5
        if (drive.notch.step >= 0 && drive.remaining > due) {
            return if (drive.speed < drive.limit(drive.distance) - 1) Notch.FULL_POWER else Notch.NEUTRAL
        }
        if (drive.speed <= 0.15) return drive.notch
        val wanted = drive.speed * drive.speed / (2 * max(drive.remaining, 0.05))
        return Notch(-ceil(wanted / braking * ManualDriveEngine.TIMETABLE_BRAKE_STEP).toInt().coerceIn(1, 6))
    }

    /** Drives the run to its end by [handle], a step at a time, and gives back where the handle was moved. */
    private fun RunChallengeSession.run(handle: (Drive) -> Notch = ::careful): List<Pair<Int, Notch>> {
        val moved = ArrayList<Pair<Int, Notch>>()
        repeat(200_000) {
            val drive = drive
            if (phase != Phase.DRIVING || drive == null) return moved
            val notch = handle(drive)
            if (notch != drive.notch) {
                drive.set(notch)
                moved += steps to notch
            }
            advance(ManualDriveEngine.STEP_SECONDS)
        }
        error("The run did not end")
    }

    /** How long the careful driver takes over [metres]. */
    private fun carefulSeconds(metres: Double): Double = trip(1).let {
        it.depart(leg(metres))
        it.run()
        it.drive!!.elapsed
    }

    @Test fun theSwiftSourceIsTheOnePorted() =
        assertSwiftSource("Sources/GamePresentation/ManualDriveRunChallenge.swift", "dc36408cd636adc99e41094dbe403b59249948e6114412f36eb4f838c080fced")

    // The grade

    @Test fun aTripDrivenWellAtEveryStopIsAnS() {
        val trip = trip(3)
        for ((index, metres) in listOf(1_500.0, 2_400.0, 1_800.0).withIndex()) {
            assertEquals(Phase.WAITING, trip.phase)
            assertEquals(trip.calls[index], trip.next)
            assertNull("no grade before the end", trip.scorecard.grade)
            assertTrue(trip.depart(leg(metres, scheduled = carefulSeconds(metres) + 2)))
            assertEquals(index + 1, trip.reading.number)
            trip.run()
        }
        assertEquals(Phase.OVER, trip.phase)
        assertEquals(End.COMPLETED, trip.end)
        assertNull(trip.next)
        val card = trip.scorecard
        assertEquals(trip.calls, card.stops.map { it.call })
        assertEquals(List(3) { Accuracy.PERFECT }, card.stops.map { it.accuracy })
        assertEquals(List(3) { Punctuality.ON_TIME }, card.stops.map { it.punctuality })
        assertEquals(List(3) { -2 }, card.stops.map { it.latenessSeconds })
        assertEquals(List(3) { 100 }, card.stops.map { it.score })
        assertEquals(0, card.protections + card.overspeeds + card.slips + card.harshStops)
        assertEquals(3, card.perfectStops)
        assertEquals(3, card.onTimeStops)
        assertEquals(emptyList<Cap>(), card.limits)
        assertEquals(Grade.S, card.grade)
        assertFalse("nothing after the last call", trip.depart(leg(1_000.0)))
    }

    @Test fun speedingIntoAtsPCostsMarksAndTheS() {
        val trip = trip(1)
        trip.depart(leg(2_000.0, limits = listOf(Limit(0.0, 1_200.0, 45 / 3.6))))
        // Full power whatever the limit, then a careful stop.
        trip.run { if (it.distance < 1_200) Notch.FULL_POWER else careful(it) }
        val stop = trip.stops.single()
        assertTrue(stop.events.protections > 0)
        assertTrue(stop.events.overspeeds > 0)
        assertEquals("ATS-P's brake is not the player's", 0, stop.events.hardBrakes)
        assertTrue(stop.deduction >= stop.events.protections * RunChallengeStop.PROTECTION_COST)
        assertEquals(max(0L, stop.marks.total - stop.deduction).toInt(), stop.score)
        assertTrue("the seconds over the limit are in the world's marks", stop.marks.handling < DrivenRun.HANDLING_MARKS)
        assertEquals(listOf(Cap.PROTECTION), trip.scorecard.limits)
        // One time is enough to lose the S, over any number of good stops.
        val many = RunChallengeScorecard(7, 100, List(99) { row(result()) } + stop, End.COMPLETED)
        assertTrue(many.score >= 95)
        assertEquals(Grade.A, many.grade)
    }

    @Test fun runningPastAStopMissesItAndTheTripGoesOn() {
        val trip = trip(2)
        trip.depart(leg(1_000.0, protects = false))
        trip.run { Notch.FULL_POWER }
        val missed = trip.stops.single()
        assertEquals(DrivenRun.Outcome.PASSED, missed.run?.outcome)
        assertEquals(Accuracy.MISSED, missed.accuracy)
        assertEquals(Punctuality.MISSED, missed.punctuality)
        assertNull(missed.offsetCentimetres)
        assertNull(missed.latenessSeconds)
        assertEquals(0, missed.score)
        assertEquals("the next stop can still be driven to", Phase.WAITING, trip.phase)
        assertTrue(trip.depart(leg(1_500.0, scheduled = carefulSeconds(1_500.0))))
        trip.run()
        val card = trip.scorecard
        assertEquals(100, card.stops.last().score)
        assertEquals(50, card.score)
        assertEquals(1, card.missedStops)
        assertEquals(listOf(Cap.MISSED_STOP, Cap.UNPROTECTED), card.limits)
        assertEquals(Grade.C, card.grade)
        val many = RunChallengeScorecard(7, 100, List(99) { row(result()) } + missed, End.COMPLETED)
        assertEquals(99, many.score)
        assertEquals("however good the rest", Grade.C, many.grade)
    }

    @Test fun onAWetRailAHardHandIsCountedAndAGentleOneIsNot() {
        fun drive(rail: Rail, hard: Boolean): RunChallengeStop {
            val trip = trip(1)
            trip.depart(leg(1_500.0, rail = rail))
            trip.run { drive ->
                // Power and brake within what snow leaves of the grip.
                val braking = drive.train.braking * 0.5
                when {
                    hard -> if (drive.remaining > 500) Notch.FULL_POWER else if (drive.remaining > 420) Notch.FULL_BRAKE else careful(drive)
                    drive.notch.step >= 0 && drive.remaining > drive.speed * drive.speed / (2 * braking) + drive.speed * 2 -> Notch(3)
                    drive.speed > 0.15 ->
                        Notch(-ceil(drive.speed * drive.speed / (2 * max(drive.remaining, 0.05)) / drive.train.braking * 5).toInt().coerceIn(1, 4))
                    else -> drive.notch
                }
            }
            return trip.stops.single()
        }
        val dry = drive(Rail.DRY, hard = true)
        assertEquals(0, dry.events.spins + dry.events.slides)
        assertEquals(1, dry.events.hardBrakes)
        val snow = drive(Rail.SNOW, hard = true)
        assertTrue(snow.events.spins > 0)
        assertTrue(snow.events.slides > 0)
        assertTrue(snow.deduction >= (snow.events.spins + snow.events.slides) * RunChallengeStop.SLIP_COST)
        val gentle = drive(Rail.SNOW, hard = false)
        assertEquals(DrivenRun.Outcome.STOPPED, gentle.run?.outcome)
        assertEquals(0, gentle.deduction)
    }

    @Test fun aHardBrakeIsCountedEachTimeItComesOn_andTheEmergencyBrakeApart() {
        val trip = trip(1)
        trip.depart(Drive(train, Course(stop = 8_000.0, scheduled = 1_000.0), speed = 25.0, protects = true))
        fun hold(notch: Notch, seconds: Double) {
            trip.drive!!.set(notch)
            trip.advance(seconds)
        }
        hold(Notch(-6), 3.0)
        assertEquals("step 6 is not a hard brake", 0, trip.events.harshStops)
        hold(Notch.FULL_BRAKE, 3.0)
        assertEquals(1, trip.events.hardBrakes)
        hold(Notch(-6), 1.0)
        hold(Notch.FULL_BRAKE, 1.0)
        assertEquals("not eased between", 1, trip.events.hardBrakes)
        hold(Notch.FULL_POWER, 4.0)
        hold(Notch.FULL_BRAKE, 2.0)
        assertEquals(2, trip.events.hardBrakes)
        hold(Notch.FULL_POWER, 4.0)
        hold(Notch.EMERGENCY, 1.0)
        hold(Notch.FULL_BRAKE, 0.5)
        assertEquals(1, trip.events.emergencies)
        assertEquals("easing off the emergency brake is no brake of its own", 2, trip.events.hardBrakes)
        assertEquals(3, trip.events.harshStops)
        assertEquals(0, trip.events.protections)
    }

    // One stop's row

    private fun result(
        offset: Long = 0, lateness: Long = 0, overspeed: Long = 0, emergency: Boolean = false, assisted: Boolean = false,
        outcome: DrivenRun.Outcome = DrivenRun.Outcome.STOPPED,
    ) = DrivenRun(7, outcome, offset, lateness, overspeed, emergency, assisted)

    private fun row(run: DrivenRun) = RunChallengeStop(calls(1)[0], run, RunChallengeEvents())

    @Test fun aRowSaysHowNearAndHowLate() {
        // 64 world units a metre.
        val offsets = listOf(
            Triple(0L, Accuracy.PERFECT, 0), Triple(32L, Accuracy.PERFECT, 50), Triple(-32L, Accuracy.PERFECT, -50), Triple(33L, Accuracy.GOOD, 52),
            Triple(128L, Accuracy.GOOD, 200), Triple(-128L, Accuracy.GOOD, -200), Triple(129L, Accuracy.OVERRUN, 202), Triple(-129L, Accuracy.UNDERRUN, -202),
        )
        for ((offset, accuracy, centimetres) in offsets) {
            assertEquals("$offset", accuracy, row(result(offset = offset)).accuracy)
            assertEquals("$offset", centimetres, row(result(offset = offset)).offsetCentimetres)
        }
        val times = listOf(
            Triple(5_000L, Punctuality.ON_TIME, 5), Triple(-5_000L, Punctuality.ON_TIME, -5), Triple(5_001L, Punctuality.LATE, 5),
            Triple(-5_600L, Punctuality.EARLY, -6), Triple(90_000L, Punctuality.LATE, 90),
        )
        for ((lateness, punctuality, seconds) in times) {
            assertEquals("$lateness", punctuality, row(result(lateness = lateness)).punctuality)
            assertEquals("$lateness", seconds, row(result(lateness = lateness)).latenessSeconds)
        }
        val run = result(offset = 700, lateness = 20_000, overspeed = 3_000, emergency = true)
        assertEquals("the world's own marks", run.marks, row(run).marks)
        assertEquals(run.marks.total.toInt(), row(run).score)
        assertEquals(100, row(result()).score)
        assertEquals("no more than it is paid as", DrivenRun.ASSISTED_BONUS_MARKS.toInt(), row(result(assisted = true)).score)
        assertEquals(Accuracy.MISSED, row(result(outcome = DrivenRun.Outcome.TIMED_OUT)).accuracy)
    }

    @Test fun theGradeFollowsTheWorldsBands_andIsNeverUnderCForATripDrivenToItsEnd() {
        // The time alone takes up to 30 marks, the position 50.
        fun grade(lateness: Long, end: End? = End.COMPLETED) =
            RunChallengeScorecard(7, 1, listOf(row(result(offset = if (lateness > 60_000) 800 else 0, lateness = lateness))), end).grade
        assertEquals(Grade.S, grade(0))
        assertEquals(Grade.A, grade(25_000))
        assertEquals(Grade.B, grade(60_000))
        assertEquals(Grade.C, grade(61_000))
        for (end in listOf(null, End.ABANDONED, End.HANDED_BACK)) assertNull("$end", grade(0, end))
    }

    // The edges

    @Test fun aTripCallsSomewhere() {
        assertNull(RunChallengeSession.of(7, emptyList()))
        val trip = trip(1)
        assertEquals(1, trip.reading.count)
        assertEquals(0, trip.scorecard.score)
        trip.advance(5.0)
        assertEquals("nothing to drive yet", 0, trip.steps)
        assertTrue(trip.depart(leg(1_200.0, scheduled = carefulSeconds(1_200.0))))
        assertFalse("one run at a time", trip.depart(leg(1_200.0)))
        trip.advance(Double.NaN)
        trip.advance(-1.0)
        assertEquals(0, trip.steps)
        trip.run()
        assertEquals(End.COMPLETED, trip.end)
        assertEquals(Grade.S, trip.scorecard.grade)
        assertEquals(1, trip.reading.number)
        assertEquals(trip.stops.last(), trip.reading.last)
    }

    @Test fun givenUpItKeepsTheStopsMade_andNothingMoreHappens() {
        for (how in listOf(End.ABANDONED, End.HANDED_BACK)) {
            val trip = trip(3)
            trip.depart(leg(1_200.0))
            trip.run()
            trip.depart(leg(1_200.0))
            trip.drive!!.set(Notch.FULL_POWER)
            trip.advance(4.0)
            if (how == End.ABANDONED) trip.abandon() else trip.handBack()
            assertEquals(Phase.OVER, trip.phase)
            assertEquals(how, trip.end)
            assertNull(trip.drive)
            assertNull(trip.next)
            assertEquals("the run given up is not marked", 1, trip.stops.size)
            assertNull(trip.scorecard.grade)
            val after = trip.scorecard to trip.steps
            trip.advance(5.0)
            trip.abandon()
            trip.handBack()
            assertFalse(trip.depart(leg(1_200.0)))
            assertFalse(trip.catchUp(still))
            assertEquals(after, trip.scorecard to trip.steps)
        }
    }

    @Test fun theSameHandleGivesTheSameTrip_whateverTheFrames() {
        val legs = listOf(
            { leg(1_500.0, scheduled = 100.0, limits = listOf(Limit(300.0, 900.0, 60 / 3.6)), rail = Rail.STORM) },
            { leg(2_200.0, scheduled = 140.0) },
        )
        val first = trip(2)
        val moves = legs.map { leg ->
            first.depart(leg())
            first.run { if (it.distance < 700) Notch.FULL_POWER else careful(it) }
        }
        assertTrue("something to repeat", first.scorecard.slips + first.scorecard.protections > 0)
        for (frame in listOf(ManualDriveEngine.STEP_SECONDS, 1.0 / 60, 1.0 / 120, 0.0071)) {
            val again = trip(2)
            for ((leg, made) in legs.zip(moves)) {
                again.depart(leg())
                val left = ArrayDeque(made)
                while (again.phase == Phase.DRIVING) {
                    if (left.firstOrNull()?.first == again.steps) again.drive!!.set(left.removeFirst().second)
                    again.advance(frame)
                }
                assertTrue(left.isEmpty())
            }
            assertEquals("$frame", first.stops, again.stops)
            assertEquals(first.scorecard, again.scorecard)
            assertEquals(first.steps, again.steps)
        }
    }

    // In a world

    /** Train 1 of the island line: on its way to its third stop of five. */
    private val still: Train by lazy {
        val world = MiniJson.parseObject(StringsAndWiringTestSources.repositoryFile("SaveFixtures/v107-full-end-south-island.json").readBytes())!!.obj("world")!!
        Train.fromJson(world.objects("trains")!!.first { it.long("id") == 1L })
    }

    private fun Train.to(stop: Int, cycle: Long = 0) = copy(execution = ServiceDwellExecution.TravellingToStop(stop, cycle))
    private fun Train.at(stop: Int, cycle: Long = 0) = copy(execution = ServiceDwellExecution.WaitingAtStop(stop, cycle))
    private fun RunChallengeSession?.stopsCalledAt() = this?.calls?.map { it.stop }

    @Test fun aRealTripRunsFromTheNextCallToWhereItTurnsRound() {
        assertEquals(listOf(2, 3, 4), RunChallengeSession.of(still, takesOver = true).stopsCalledAt())
        assertEquals("too near its stop to be taken over", listOf(3, 4), RunChallengeSession.of(still, takesOver = false).stopsCalledAt())
        assertEquals(listOf(1, 2, 3, 4), RunChallengeSession.of(still.at(0), takesOver = false).stopsCalledAt())
        assertEquals(still.timetable.drop(2).map { it.station }, RunChallengeSession.of(still, takesOver = true)!!.calls.map { it.station })
        assertEquals(2, RunChallengeSession.of(still, takesOver = true, most = 2)!!.calls.size)
        val turning = still.copy(timetable = still.timetable.mapIndexed { index, stop -> if (index == 3) stop.copy(reverses = true) else stop })
        assertEquals(listOf(2, 3), RunChallengeSession.of(turning, takesOver = true).stopsCalledAt())
        assertEquals("it has turned round already", listOf(4), RunChallengeSession.of(turning.at(3), takesOver = false).stopsCalledAt())
        // Round and round: back where it began, in the next cycle.
        val loop = still.copy(timetablePeriod = 3_600, timetable = still.timetable.map { it.copy(reverses = false) })
        val round = RunChallengeSession.of(loop, takesOver = true)!!
        assertEquals(listOf(2 to 0L, 3 to 0L, 4 to 0L, 0 to 1L, 1 to 1L), round.calls.map { it.stop to it.cycle })
    }

    @Test fun aTrainWithNoCallLeftHasNoTrip() {
        assertNull(RunChallengeSession.of(still, takesOver = true, most = 0))
        assertNull(RunChallengeSession.of(still.copy(execution = null), takesOver = true))
        assertNull(RunChallengeSession.of(still.copy(position = null), takesOver = true))
        assertNull(RunChallengeSession.of(still.at(4), takesOver = false))
    }

    @Test fun callsTheTimetablesTrainWentOnFromAreMissed() {
        val trip = RunChallengeSession.of(still, takesOver = true)!!
        assertTrue(trip.catchUp(still))
        assertTrue("standing at the stop it left, it has still to come", trip.stops.isEmpty())
        assertTrue(trip.catchUp(still.to(3)))
        assertEquals(listOf(Accuracy.MISSED), trip.stops.map { it.accuracy })
        assertNull(trip.stops.single().run)
        assertEquals(3, trip.next?.stop)
        trip.depart(leg(1_200.0))
        assertFalse("not while one is driven", trip.catchUp(still.to(4)))
        trip.run()
        assertEquals(listOf(true, false), trip.stops.map { it.isMissed })
        assertFalse("standing at the stop driven to", trip.catchUp(still.at(3)))
        assertEquals(2, trip.stops.size)
        assertEquals(End.COMPLETED, trip.also { it.catchUp(still.at(4)) }.end)
    }

    @Test fun aTrainOnAnotherTripHasMissedAllOfThisOne() {
        val gone = listOf(
            still.copy(execution = null),
            still.to(2).copy(timetable = still.timetable.map { it.copy(arrival = GameTime(it.arrival.seconds + 7_200)) }),
            still.at(2, cycle = 1),
        )
        for (train in gone) {
            val trip = RunChallengeSession.of(still, takesOver = true)!!
            assertFalse(trip.catchUp(train))
            assertEquals(End.COMPLETED, trip.end)
            assertEquals(3, trip.scorecard.missedStops)
            assertEquals(Grade.C, trip.scorecard.grade)
        }
    }

    @Test fun aTrainThatIsGoneIsHandedBack() {
        for (train in listOf(null, still.copy(position = null))) {
            val trip = RunChallengeSession.of(still, takesOver = true)!!
            assertFalse(trip.catchUp(train))
            assertEquals(End.HANDED_BACK, trip.end)
            assertEquals(0, trip.stops.size)
        }
        val trip = RunChallengeSession.of(still, takesOver = true)!!
        trip.catchUp(still.copy(execution = null), hasLine = false)
        assertEquals("no timetable and no line", End.HANDED_BACK, trip.end)
        assertNotNull(trip.reading.last ?: trip.reading.end)
    }
}
