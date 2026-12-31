package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DrivenRun.Grade
import io.github.a91453.railwaygame.ManualDriveChallengeHud.Zone
import io.github.a91453.railwaygame.ManualDriveChallengeRecords.Best
import io.github.a91453.railwaygame.ManualDriveEngine.Course
import io.github.a91453.railwaygame.ManualDriveEngine.Drive
import io.github.a91453.railwaygame.ManualDriveEngine.Limit
import io.github.a91453.railwaygame.RunChallengeSession.Call
import io.github.a91453.railwaygame.RunChallengeSession.End
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2440: the trips on offer, the figures on the way and the card at the end, by the cases of `ManualDriveChallengeUIStateTests`. */
class ManualDriveChallengeUIStateEngineTest {
    private val english = AdvisorLanguage.ENGLISH
    private val chinese = AdvisorLanguage.TRADITIONAL_CHINESE
    private val japanese = AdvisorLanguage.JAPANESE

    private fun fixture(name: String) = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readBytes()
    private val island = "v107-full-end-south-island"

    private fun offers(name: String, followed: Long, records: ManualDriveChallengeRecords = ManualDriveChallengeRecords()) =
        runBlocking { ManualDriveChallengeOffers.read(fixture(name), followed, records) { true } }

    @Test fun theSwiftSourcesAreTheOnesPorted() {
        assertSwiftSource("Sources/GamePresentation/ManualDriveChallengeUIState.swift", "42b330e8965ffb09f8ca1c76b4bab2c7851ba6c1166c24df2bcff4b116dac196")
        assertSwiftSource("RailwayGameApp/Views/Map3D/ManualDriveChallengeViews.swift", "313aa5d1206d20100309e15b796ec0cef7412668cb71a71cc2edf5b541750f81")
    }

    // The trips on offer

    @Test fun theFollowedTrainsTripIsOfferedToWhereItEnds() {
        val trips = offers(island, 1)
        val own = trips.getValue(ManualDriveChallengeLength.WHOLE).first()
        assertTrue(own.isFollowed && own.isUnderWay)
        assertEquals("利東", own.origin)
        assertEquals(listOf("黃竹坑", "海洋公園", "金鐘"), own.stops)
        assertEquals("利東 → 金鐘", own.routeText)
        assertTrue("${own.metres} m along the track", own.metres in 5_000..8_000)
        assertEquals("the timetable's 88042, from 87600", 442L, own.seconds)
        assertEquals("About 7 min", own.durationText(english))
        assertEquals("行駛中，開始後立刻接手", own.startText(chinese))
        assertEquals("停 3 站", own.stopsText(chinese))
        assertEquals("終点に00:27着、各駅の誤差は5秒以内", own.targetText(japanese))
        assertEquals("Not driven yet", own.bestText(english))
        assertNull(own.start.leavesAt)
        assertEquals(3, trips.getValue(ManualDriveChallengeLength.SHORT).first().stops.size)
    }

    @Test fun theLinesOtherTrainsComeAfterIt_eachTripOnce() {
        val trips = offers(island, 1).getValue(ManualDriveChallengeLength.WHOLE)
        assertEquals(1, trips.count { it.isFollowed })
        assertTrue(trips.first().isFollowed)
        assertEquals("no trip twice", trips.size, trips.map { it.trip }.toSet().size)
        assertTrue(trips.size <= 1 + ManualDriveChallengeOffer.MOST_OTHERS)
        val others = trips.drop(1)
        assertTrue("$others", others.isNotEmpty())
        assertEquals("the ones standing at a stop first", others.sortedBy { it.isUnderWay }, others)
        val standing = others.first()
        assertFalse(standing.isUnderWay)
        assertNotNull(standing.start.leavesAt)
        assertEquals("At 海怡半島, waiting to leave", standing.startText(english))
        for (trip in trips) assertTrue("two calls or more", trip.stops.size >= 2 && trip.start.calls.size == trip.stops.size)
    }

    /** A run GameCore does not let be taken over begins at the call after; only running trains are asked about, each once. */
    @Test fun aRunThatCannotBeTakenOverIsNoStop() {
        val asked = ArrayList<Long>()
        val trips = runBlocking {
            ManualDriveChallengeOffers.read(fixture(island), 1, ManualDriveChallengeRecords()) {
                asked += it
                false
            }
        }
        val own = trips.getValue(ManualDriveChallengeLength.WHOLE).first()
        assertFalse(own.isUnderWay)
        assertEquals(listOf("海洋公園", "金鐘"), own.stops)
        assertNull("it stands nowhere", own.start.leavesAt)
        assertEquals(asked.toSet().size, asked.size)
        for (train in asked) assertTrue(ManualDriveTimetable.trainOf(fixture(island), train)!!.execution is ServiceDwellExecution.TravellingToStop)
    }

    @Test fun eachLengthIsItsOwnTrip() {
        val trips = offers("v107-night-terminal-berths", 7)
        val (short, medium, whole) = ManualDriveChallengeLength.entries.map { trips.getValue(it).first { trip -> trip.isFollowed } }
        assertEquals(listOf("領航站", "高鐵桃園站", "桃園體育園區站"), short.stops)
        assertEquals(short.stops + listOf("興南站", "環北站", "老街溪站"), medium.stops)
        assertTrue("each length has its own best", short.trip != medium.trip)
        assertEquals("six stops are all it has left: the same trip", medium.trip, whole.trip)
        assertEquals(listOf("3 stops", "6 stops", "Whole trip"), ManualDriveChallengeLength.entries.map { it.text(english) })
        assertEquals(listOf("3駅", "6駅", "全区間"), ManualDriveChallengeLength.entries.map { it.text(japanese) })
    }

    /** A leg too short to be taken over would be missed whatever the player did, so no trip runs over one: this ring's stations are 32 m apart. */
    @Test fun aTripWithLegsTooShortToTakeOverIsNotOffered() {
        for ((_, trips) in offers("v80-ring-runs", 1)) assertEquals(emptyList<ManualDriveChallengeOffer>(), trips)
    }

    /** What is left out of the save read is not missed: every world that opens whole opens so, and has the same trips. */
    @Test fun theTripsReadFromAPartOfTheSaveAreThoseOfTheWhole() {
        var worlds = 0
        var found = 0
        for (file in requireNotNull(StringsAndWiringTestSources.repositoryFile("SaveFixtures").listFiles()).filter { it.extension == "json" }.sorted()) {
            val save = file.readBytes()
            // The oldest saves need GameCore's own migrations first: a running game writes none.
            val world = runCatching { GameWorldCodableEngine.decode(MiniJson.parseObject(save)!!.obj("world")!!) }.getOrNull() ?: continue
            worlds += 1
            val part = ManualDriveChallengeOffers.partOf(save)
            assertEquals(file.name, world.trains, part.trains)
            assertEquals(file.name, world.network, part.network)
            for (train in world.trains.filter { it.execution != null }.map { it.id.rawValue }.take(3)) {
                // Some can be taken over and some cannot, the same ones for both.
                val takesOver: suspend (Long) -> Boolean = { it % 3 != 0L }
                val whole = ManualDriveChallengeOffers(world, takesOver)
                val read = runBlocking { ManualDriveChallengeOffers.read(save, train, ManualDriveChallengeRecords(), takesOver) }
                assertEquals(file.name, ManualDriveChallengeLength.entries.toSet(), read.keys)
                for ((length, trips) in read) {
                    assertEquals("${file.name} $train $length", runBlocking { whole.of(train, length, ManualDriveChallengeRecords()) }, trips)
                    found += trips.size
                }
            }
        }
        assertTrue("$worlds worlds, $found trips", worlds > 60 && found > 20)
    }

    @Test fun whatDoesNotReadOffersNothing() {
        for (save in listOf("", "{}", "not a save", "{\"world\":{}}", "{\"world\":{\"trains\":3}}")) {
            assertTrue(save, runBlocking { ManualDriveChallengeOffers.read(save.encodeToByteArray(), 1, ManualDriveChallengeRecords()) { true } }.values.flatten().isEmpty())
        }
        assertTrue(offers(island, 99_999).values.flatten().isEmpty())
    }

    // The best results

    @Test fun onlyABetterResultIsKept() {
        var records = ManualDriveChallengeRecords()
        fun note(grade: Grade, score: Int): Boolean = records.noting(Best(grade, score), "a")?.also { records = it } != null
        assertTrue(note(Grade.B, 80))
        assertFalse(note(Grade.B, 80))
        assertFalse("the grade counts first", note(Grade.C, 99))
        assertTrue(note(Grade.B, 81))
        assertTrue(note(Grade.A, 70))
        assertTrue(note(Grade.S, 95))
        assertNull(records["b"])
        assertEquals("""{"a":{"grade":"S","score":95}}""", records.write())
        assertEquals(records, ManualDriveChallengeRecords.read(records.write()))
        for (text in listOf(null, "", "no", "[]", """{"a":3}""", """{"a":{"grade":"X","score":1}}""", """{"a":{"grade":"S"}}""")) {
            assertEquals("what cannot be read is nothing kept: $text", ManualDriveChallengeRecords(), ManualDriveChallengeRecords.read(text))
        }
    }

    @Test fun theBestOfATripIsOnTheList() {
        val trip = offers(island, 1).getValue(ManualDriveChallengeLength.WHOLE).first().trip
        assertTrue(trip, trip.endsWith("|南港島綫|黃竹坑|金鐘|3"))
        val kept = offers(island, 1, ManualDriveChallengeRecords().noting(Best(Grade.A, 88), trip)!!).getValue(ManualDriveChallengeLength.WHOLE).first()
        assertEquals("Best A, 88 points", kept.bestText(english))
        assertEquals("最佳 A，88 分", kept.bestText(chinese))
    }

    // The figures on the way

    private fun hud(metres: Double, speed: Double = 0.0, scheduled: Double = 60.0, limits: List<Limit> = emptyList()): ManualDriveChallengeHud {
        val trip = requireNotNull(RunChallengeSession.of(7, listOf(Call(StationID(1), 1))))
        val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)
        assertTrue(trip.depart(Drive(train, Course(stop = 2_000.0, limits = limits, scheduled = scheduled), speed = speed, distance = 2_000 - metres)))
        return ManualDriveChallengeHud.of(trip, listOf("S1"), null)
    }

    @Test fun theDistanceAndTheZoneAtTheStoppingPoint() {
        val rows = listOf(
            Triple(1_243.0, "1,240 m", Zone.AWAY), Triple(640.4, "640 m", Zone.AWAY), Triple(9.96, "10 m", Zone.AWAY), Triple(8.44, "8.4 m", Zone.AWAY),
            Triple(5.2, "5.2 m", Zone.AWAY), Triple(4.9, "4.9 m", Zone.NEAR), Triple(0.6, "0.6 m", Zone.NEAR), Triple(0.4, "0.4 m", Zone.EXACT),
            Triple(-0.4, "0.4 m past", Zone.EXACT), Triple(-1.2, "1.2 m past", Zone.NEAR), Triple(-6.0, "6.0 m past", Zone.AWAY),
        )
        for ((metres, text, zone) in rows) {
            val hud = hud(metres)
            assertEquals("$metres", text, hud.distanceText(english))
            assertEquals("$metres", zone, hud.zone)
        }
        assertEquals("停準區 ±5 m", hud(3.0).zoneText(chinese))
        assertEquals("On the mark", hud(0.0).zoneText(english))
        assertNull(hud(30.0).zoneText(english))
    }

    @Test fun theCountdownTurnsIntoHowLateItIs() {
        assertEquals("Due in 1:05", hud(900.0, scheduled = 65.0).timeText(english))
        assertEquals("On time", hud(900.0, scheduled = 0.0).timeText(english))
        assertEquals("On time", hud(900.0, scheduled = -5.0).timeText(english))
        assertFalse(hud(900.0, scheduled = -5.0).isLate)
        assertEquals("晚 1:12", hud(900.0, scheduled = -72.0).timeText(chinese))
        assertTrue(hud(900.0, scheduled = -6.0).isLate)
        val limited = hud(900.0, speed = 25.0, limits = listOf(Limit(0.0, 2_000.0, 60 / 3.6)))
        assertEquals("Limit 60", limited.limitText(english))
        assertTrue(limited.isOverspeed)
    }

    @Test fun whileItWaitsItSaysWhenTheTrainLeaves_andHowTheLastStopWent() {
        val trip = requireNotNull(RunChallengeSession.of(7, listOf(Call(StationID(1), 1), Call(StationID(2), 2))))
        val waiting = ManualDriveChallengeHud.of(trip, listOf("S1", "S2"), leavesIn = 25)
        assertEquals("1/2", waiting.numberText)
        assertEquals("S1", waiting.station)
        assertEquals("Leaves in 0:25", waiting.timeText(english))
        assertFalse(waiting.isLate)
        for (none in listOf<Long?>(null, 0, -30)) assertEquals("等候發車", ManualDriveChallengeHud.of(trip, listOf("S1", "S2"), none).timeText(chinese))
        assertNull(waiting.lastText(english))
        assertNull(waiting.distanceText(english))
        // The stop missed, the next one is waited for; a name not known is left out, not blank.
        val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)
        trip.depart(Drive(train, Course(stop = 400.0, scheduled = 30.0), speed = 25.0))
        repeat(12) { trip.advance(5.0) }
        val next = ManualDriveChallengeHud.of(trip, listOf("S1", "S2"), null)
        assertEquals("2/2", next.numberText)
        assertEquals("S1 沒停到 · 0 分", next.lastText(chinese))
        assertEquals("Stop 2 of 2: S2, S1 Missed · 0 points, Waiting to leave", next.label(english))
        assertNull(ManualDriveChallengeHud.of(trip, emptyList(), null).lastText(english))
        assertEquals("Waiting to leave", ManualDriveChallengeHud.of(trip, emptyList(), null).label(english))
    }

    // The card

    private fun result(
        offset: Long = 0, lateness: Long = 0, overspeed: Long = 0, emergency: Boolean = false, assisted: Boolean = false,
        outcome: DrivenRun.Outcome = DrivenRun.Outcome.STOPPED,
    ) = DrivenRun(7, outcome, offset, lateness, overspeed, emergency, assisted)

    private fun stop(run: DrivenRun, number: Int = 1, events: RunChallengeEvents = RunChallengeEvents()) =
        RunChallengeStop(Call(StationID(number.toLong()), number), run, events)

    private fun card(vararg stops: RunChallengeStop, planned: Int = stops.size, end: End = End.COMPLETED) = ManualDriveChallengeCard.of(
        RunChallengeScorecard(7, planned, stops.toList(), end), ManualDriveChallengeUIState.Trip("k", null, "A → B", listOf("A", "B")), end, isBest = false,
    )

    @Test fun theLossesOfAStopAddUpToWhatItLost() {
        val runs = listOf(
            result(), result(overspeed = 3_000), result(emergency = true), result(overspeed = 4_000, emergency = true),
            result(overspeed = 60_000, emergency = true), result(offset = 320, lateness = 30_000, overspeed = 1_000),
        )
        for (run in runs) {
            val row = ManualDriveChallengeCard.Row(stop(run), "A")
            assertEquals("$run", (DrivenRun.HANDLING_MARKS - run.marks.handling).toInt(), row.overspeedLoss + row.brakeLoss)
            assertTrue(row.brakeLoss >= 0)
        }
        val card = card(stop(result(overspeed = 3_000)), stop(result(emergency = true), 2), stop(result(outcome = DrivenRun.Outcome.PASSED), 3))
        assertEquals(6, card.loss(ManualDriveChallengeCard.Loss.OVERSPEED))
        assertEquals(10, card.loss(ManualDriveChallengeCard.Loss.BRAKE))
        assertEquals("Over the limit −6", card.rows[0].lossText(english))
        assertEquals("急煞 −10", card.rows[1].lossText(chinese))
        assertNull("a stop missed has no marks to take off", card.rows[2].lossText(english))
        assertEquals("Missed · 0 points", card.rows[2].resultText(english))
        assertEquals("a call with no name has none", "", card.rows[2].station)
        val counted = ManualDriveChallengeCard.Row(stop(result(), events = RunChallengeEvents(protections = 2, spins = 1, slides = 2, hardBrakes = 1)), "A")
        assertEquals("急ブレーキ −3 · ATS-Pが作動 −10 · 空転・滑走 −6", counted.lossText(japanese))
        assertEquals(100 - counted.brakeLoss - counted.protectionLoss - counted.slipLoss, counted.stop.score)
    }

    @Test fun theCardSaysHowNearHowPunctualAndWhyNoBetter() {
        val card = card(stop(result(offset = -20)), stop(result(offset = 64, lateness = 4_000), 2), stop(result(lateness = 12_000, assisted = true), 3))
        assertEquals("0.31 m short", card.rows[0].placeText(english))
        assertEquals("1.00 m past · On time · ${card.rows[1].stop.score} points", card.rows[1].resultText(english))
        assertEquals("晚 12 秒", card.rows[2].timeText(chinese))
        assertEquals("On time at 2 of 3 stops (66%)", card.punctualityText(english))
        assertEquals("平均差 0.44 m", card.accuracyText(chinese))
        assertEquals(listOf("A stop made with the stopping assist earns 75 points at most."), card.notes(english))
        assertEquals("運轉成績單", card.title(chinese))
        val givenUp = card(stop(result()), planned = 4, end = End.ABANDONED)
        assertEquals(listOf("開了 1/4 站，沒有評級。"), givenUp.notes(chinese))
        assertEquals("Challenge Given Up", givenUp.title(english))
        assertNull(card(stop(result(outcome = DrivenRun.Outcome.TIMED_OUT))).accuracyText(english))
        assertEquals(listOf("A stop was missed: no better than C."), card(stop(result(outcome = DrivenRun.Outcome.TIMED_OUT))).notes(english))
    }

    // From one screen to the next

    @Test fun oneSheetAtATime() {
        val choosing = ManualDriveChallengeUIState(ManualDriveChallengeUIState.Stage.Choosing(offers(island, 1)))
        assertEquals(ManualDriveChallengeUIState.Sheet.TRIPS, choosing.sheet)
        assertFalse(choosing.isRunning)
        assertNotEquals(emptyList<ManualDriveChallengeOffer>(), choosing.offers)
        val running = choosing.copy(stage = ManualDriveChallengeUIState.Stage.Running)
        assertTrue(running.isRunning)
        assertNull(running.sheet)
        assertEquals(emptyList<ManualDriveChallengeOffer>(), running.offers)
        val finished = choosing.copy(stage = ManualDriveChallengeUIState.Stage.Finished(card(stop(result()))))
        assertNull("the train is looked at first", finished.sheet)
        assertEquals(ManualDriveChallengeUIState.Sheet.CARD, finished.copy(showsCard = true).sheet)
    }

    /** The words are the iOS views' own: every English one is there, and Japanese has its line in the app's table. */
    @Test fun theWordsAreThoseOfTheIOSScreens() {
        val views = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/Map3D/ManualDriveChallengeViews.swift").readText() +
            StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/ManualDriveChallengeUIState.swift").readText()
        val table = requireNotNull(StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles())
            .filter { it.name.startsWith("Japanese_") }.flatMap { it.readLines() }.toSet()
        val words = ManualDriveChallengeWords
        val said = listOf<(AdvisorLanguage) -> String>(
            words::cancel, words::length, words::briefing, words::train, words::start, words::stops, words::distance, words::goal, words::best,
            words::startChallenge, words::seeReport, words::wholeTrip, words::stopByStop, words::isBest, words::leaveCard, words::again, words::againHint,
            words::giveUpTitle, words::giveUpText, words::keep, words::giveUp,
            ManualDriveChallengeUIState::title, ManualDriveChallengeUIState::hint, ManualDriveChallengeUIState::emptyTitle, ManualDriveChallengeUIState::emptyText,
        )
        for (word in said) {
            assertTrue(word(english), views.contains("\"${word(english)}\""))
            assertTrue(word(chinese), views.contains("\"${word(chinese)}\""))
            assertTrue("${word(english)}: ${word(japanese)}", "${word(english)}\t${word(japanese)}" in table)
        }
    }
}
