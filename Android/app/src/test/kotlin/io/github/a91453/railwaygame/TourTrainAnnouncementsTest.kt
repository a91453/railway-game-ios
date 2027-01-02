package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2584: the sightseeing trains' welcomes ([TourTrainAnnouncements]),
 * held to iOS's `TourTrainAnnouncements.swift`, and when Android shows one
 * ([TourTrainGreetingTracker]).
 */
class TourTrainAnnouncementsTest {
    private val swift by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/TourTrainAnnouncements.swift").readText()
    }
    private val string = """"((?:[^"\\]|\\.)*)""""

    // region Held to the Swift source

    @Test
    fun theTrainsAndTheirWelcomesMatchTheSwiftSource() {
        val cases = Regex("""(?m)^ {4}case (\w+)$""").findAll(swift).map { it.groupValues[1] }.toList()
        assertEquals(cases, TourTrain.entries.map { it.rawValue })
        val greetings = Regex("""case \.(\w+):\s*GarageTrainStories\.Trilingual\(\s*$string,\s*$string,\s*$string\s*\)""").findAll(swift)
            .associate { it.groupValues[1] to SeasonalTourismText(it.groupValues[2], it.groupValues[3], it.groupValues[4]) }
        assertEquals(TourTrain.entries.associate { it.rawValue to it.greeting }, greetings)
        val sets = Regex("""(?m)^ {8}"(\w+)": \.(\w+),$""").findAll(swift).associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(sets, TourTrain.BY_SET_KEY.mapValues { it.value.rawValue })
    }

    @Test
    fun theListedRunsAndNumbersMatchTheSwiftSource() {
        val runs = Regex("""Departure\(\.(\w+), $string, $string, ([\d_]+)\)""").findAll(swift).map { run ->
            val (tour, from, next, second) = run.destructured
            TourTrainAnnouncements.Departure(TourTrain.entries.first { it.rawValue == tour }, from, next, second.replace("_", "").toLong())
        }.toList()
        assertEquals(6, runs.size)
        assertEquals(runs, TourTrainAnnouncements.DEPARTURES)
        assertTrue("captionSeconds: Double = ${TourTrainAnnouncements.CAPTION_SECONDS}\n" in swift)
        assertTrue("departureToleranceSeconds: Int64 = ${TourTrainAnnouncements.DEPARTURE_TOLERANCE_SECONDS}\n" in swift)
        assertTrue("second >= 57_600 || second < 14_400" in swift)
        assertTrue(TourTrainAnnouncements.isNight(57_600) && TourTrainAnnouncements.isNight(14_399))
        assertFalse(TourTrainAnnouncements.isNight(57_599) || TourTrainAnnouncements.isNight(14_400))
    }

    // endregion
    // region On the followed train

    private val stations = listOf(
        StationPlace("熊本", 130.68, 32.78, isDepot = false, index = 0),
        StationPlace("新水前寺", 130.73, 32.79, isDepot = false, index = 1),
        StationPlace("阿蘇", 131.08, 32.93, isDepot = false, index = 2),
    )

    private fun follow(at: Int, next: Int, waiting: Boolean, id: Long = 7, late: Long = 0, deadheading: Boolean = false) = TrainFollowState(
        trainId = id, sceneX = 0.0, sceneY = 0.0, sceneZ = 0.0, yawRadians = 0.0, bearingDegrees = 0.0, speedKmh = 20.0,
        state = (if (waiting) 0 else 1) or (if (deadheading) 2 else 0), lineIndex = 0, currentStationIndex = at, nextStationIndex = next,
        nextArrivalSeconds = -1, latenessSeconds = late, cars = 4, carPitchMetres = 20.0, isWaitingAtStation = waiting,
    )

    private fun TourTrainGreetingTracker.look(
        followed: TrainFollowState?,
        now: Long,
        speed: Speed = Speed.X1,
        driving: Boolean = false,
        worn: String? = null,
        ends: Set<Int>? = null,
    ) = observe(followed, now, speed, driving, stations, worn, ends)

    /** Leaves station [at] at game second [now]. */
    private fun TourTrainGreetingTracker.leave(
        at: Int, next: Int, now: Long, speed: Speed = Speed.X1, driving: Boolean = false, worn: String? = null, ends: Set<Int>? = null,
        late: Long = 0, deadheading: Boolean = false,
    ): TourTrainGreeting? {
        look(follow(at, next, waiting = true, late = late), now - 1, speed, driving, worn, ends)
        return look(follow(at, next, waiting = false, late = late, deadheading = deadheading), now, speed, driving, worn, ends)
    }

    @Test
    fun theListedRunIsWelcomedOnceAsItLeavesItsFirstStation() {
        val tracker = TourTrainGreetingTracker()
        val shown = tracker.leave(0, 1, 5 * 86_400 + 35_830)
        assertEquals(TourTrain.ASO_BOY, shown?.tour)
        assertEquals("it stays", shown, tracker.look(follow(0, 1, waiting = false), 5 * 86_400 + 35_833))
        tracker.clear()
        assertNull("its time is over", tracker.look(follow(0, 1, waiting = false), 5 * 86_400 + 35_840))
        assertNull("the next station has none", tracker.leave(1, 2, 5 * 86_400 + 36_300))
        // Left the platform twice: not welcomed twice. The next day's run is.
        assertNull(tracker.leave(0, 1, 5 * 86_400 + 35_900))
        assertEquals(TourTrain.ASO_BOY, tracker.leave(0, 1, 6 * 86_400 + 35_820)?.tour)
    }

    @Test
    fun aLateRunIsKnownByItsListedTime_andAnotherRunIsNot() {
        assertNotNull(TourTrainGreetingTracker().leave(0, 1, 35_820 + 1_200, late = 1_200))
        assertNull(TourTrainGreetingTracker().leave(0, 1, 48_960))
    }

    @Test
    fun aLineDressedAsASightseeingTrainIsWelcomedFromItsEnds() {
        val ends = TourTrainGreetingTracker.lineEnds(listOf(0, 1, 2), isRing = false)
        assertEquals(setOf(0, 2), ends)
        assertEquals(setOf(0), TourTrainGreetingTracker.lineEnds(listOf(0, 1, 2), isRing = true))
        assertNull(TourTrainGreetingTracker.lineEnds(null, isRing = false))
        assertEquals(TourTrain.BLUE_TRAIN, TourTrainGreetingTracker().leave(0, 1, 50_000, worn = "BLUE", ends = ends)?.tour)
        assertEquals(TourTrain.SHAN_LAN, TourTrainGreetingTracker().leave(2, 1, 50_000, worn = "SHANLAN", ends = ends)?.tour)
        assertNull("not from the middle", TourTrainGreetingTracker().leave(1, 2, 50_000, worn = "BLUE", ends = ends))
        assertNull("the ends are not known", TourTrainGreetingTracker().leave(0, 1, 50_000, worn = "BLUE"))
        assertNull("the look decides before the run", TourTrainGreetingTracker().leave(0, 1, 35_820, worn = "emu800", ends = ends))
    }

    @Test
    fun tenTimesSpeed_pause_driving_andAnEmptyTrainShowNone() {
        for (speed in Speed.entries.filter { it != Speed.X1 }) assertNull(speed.name, TourTrainGreetingTracker().leave(0, 1, 35_820, speed = speed))
        assertNull(TourTrainGreetingTracker().leave(0, 1, 35_820, driving = true))
        assertNull(TourTrainGreetingTracker().leave(0, 1, 35_820, deadheading = true))
        for (gone in listOf<(TourTrainGreetingTracker) -> TourTrainGreeting?>(
            { it.look(null, 35_822) },
            { it.look(follow(0, 1, waiting = false, id = 8), 35_822) },
            { it.look(follow(0, 1, waiting = false), 35_822, speed = Speed.X10) },
            { it.look(follow(0, 1, waiting = false), 35_822, speed = Speed.PAUSED) },
            { it.look(follow(1, 2, waiting = true), 35_822) },
        )) {
            val tracker = TourTrainGreetingTracker()
            assertNotNull(tracker.leave(0, 1, 35_820))
            assertNull(gone(tracker))
        }
    }

    /** What is heard stays as it was: the announcer knows nothing of the welcomes. */
    @Test
    fun theRecordedAnnouncementsAreNotTouched() {
        for (file in listOf("CabAnnouncerEngine.kt", "CabAnnouncerRuntimeBridge.kt")) {
            assertFalse(file, "TourTrain" in StringsAndWiringTestSources.source(file))
        }
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue("LocalTourTrainGreeting provides tourTrainGreeting," in screen)
        assertTrue("TourTrainGreetingText(followedTrainId)" in screen)
    }

    // endregion
}
