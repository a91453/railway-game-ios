package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveChallengeUIState.Sheet
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import io.github.a91453.railwaygame.RunChallengeSession.End
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.coroutines.CoroutineContext

/**
 * Decision 2440: how the controller leads from one screen of a trip challenge to the next, by the cases of
 * `ManualDriveChallengeUIStateTests`, and the driving bugs found on the way.
 *
 * The game is train 1 of the island line, on its way to the third of its five stops. As it goes on, the
 * save is told again with the train running to a later stop or standing at one: the same piece of track
 * each time, which is all the controller asks of it.
 */
class ManualDriveChallengeControllerTest {
    private class Store(var text: String? = null) : ManualDriveChallengeStore {
        override fun read(): String? = text
        override fun write(text: String) {
            this.text = text
        }
    }

    private val whole = MiniJson.parseObject(StringsAndWiringTestSources.repositoryFile("SaveFixtures/v107-full-end-south-island.json").readBytes())!!
    private val now = whole.obj("world")!!.obj("clock")!!.long("now")!!

    private fun JsonValue.Object.with(key: String, value: JsonValue) = JsonValue.Object(members + (key to value))

    /** The save with train 1 running to [stop], or standing at it, [later] seconds on. */
    private fun save(stop: Int, stands: Boolean = false, later: Long = 0): ByteArray {
        val world = whole.obj("world")!!
        val trains = world.objects("trains")!!.map { train ->
            if (train.long("id") != 1L) return@map train
            // Its timetable is over once it stands at the last stop.
            if (stands && stop == 4) return@map JsonValue.Object(train.members - setOf("execution", "times"))
            val times = train.obj("times")!!
            val run = times.obj("run")!!
            val phase = JsonValue.Text(if (stands) "waiting" else "travelling")
            val execution = train.with("execution", JsonValue.Object(mapOf("phase" to phase, "stop" to JsonValue.Number(stop.toLong()))))
            // One that stands has arrived: no run, and no way left to go.
            if (stands) {
                val arrived = JsonValue.Object(mapOf("arrival" to JsonValue.Number(now + later)))
                return@map JsonValue.Object(execution.members - "movement").with("times", arrived)
            }
            execution.with(
                "times",
                times.with("run", run.with("start", JsonValue.Number(run.long("start")!! + later)))
                    .with("departure", JsonValue.Number((times.long("departure") ?: run.long("start")!!) + later)),
            )
        }
        val clock = world.obj("clock")!!.with("now", JsonValue.Number(now + later))
        val changed = world.with("clock", clock).with("trains", JsonValue.Array(trains))
        return MultiRegionJson.encode(whole.with("world", changed)).encodeToByteArray()
    }

    private val store = Store()
    private val clock = ManualDriveTestClock()

    /** Stations are told by number: a stop's is ten more than its place in the timetable. */
    private fun game(first: Int = 2) = ManualDriveTestGame(save(first), 1).apply { tell(next = first + 10) }

    private fun ManualDriveTestGame.runsTo(stop: Int) {
        val later = (stop - 1) * 200L
        save = save(stop, later = later)
        tell(seconds = now + later, next = stop + 10)
    }

    private fun ManualDriveTestGame.standsAt(stop: Int) {
        val later = (stop - 1) * 200L + 100
        save = save(stop, stands = true, later = later)
        tell(seconds = now + later, state = 0, waits = true, at = stop + 10)
    }

    private fun controllerOf(game: ManualDriveTestGame, dispatcher: CoroutineContext = Dispatchers.Unconfined) =
        ManualDriveController(game, CoroutineScope(dispatcher), store)

    private val ManualDriveController.phase: Reading.Phase? get() = state.value?.reading?.phase

    private fun ManualDriveController.pass(times: Int = 3, seconds: Double = 0.02) = repeat(times) { clock.pass(this, seconds) }

    /** Opens the list, picks the followed train's trip and starts it. */
    private fun ManualDriveController.startTrip(length: ManualDriveChallengeLength = ManualDriveChallengeLength.WHOLE) {
        openChallenges()
        setChallengeLength(length)
        startChallenge(challenge.value!!.offers.first(), assists = true)
        pass()
        assertEquals(Reading.Phase.DRIVING, phase)
    }

    /** Drives to the stop, the trip's figures all the way and never the result of one stop. */
    private fun ManualDriveController.driveToTheNextStop() = clock.driveToTheStop(this) {
        if (challengeHud.value != null) assertFalse("no result between two stops", phase == Reading.Phase.OVER)
    }

    // The whole of it

    @Test fun aWholeTripRunsFromStopToStopByItself_andEndsWithItsCard() {
        val game = game()
        val drive = controllerOf(game)
        drive.openChallenges()
        assertEquals("the game waits while a trip is chosen", Speed.PAUSED, game.speed.value)
        assertNull(drive.state.value)
        val list = drive.challenge.value!!
        assertEquals(Sheet.TRIPS, list.sheet)
        assertFalse(list.isReading)
        drive.setChallengeLength(ManualDriveChallengeLength.WHOLE)
        val offer = drive.challenge.value!!.offers.first()
        assertEquals("利東 → 金鐘", offer.routeText)
        drive.startChallenge(offer, assists = true)
        assertEquals(Speed.X1, game.speed.value)
        assertTrue(drive.challenge.value!!.isRunning)
        assertNull(drive.challenge.value!!.sheet)
        assertEquals("already followed", emptyList<Long>(), game.asked)
        drive.pass()
        assertEquals("1/3", drive.challengeHud.value!!.numberText)
        assertEquals("黃竹坑", drive.challengeHud.value!!.station)
        assertTrue(drive.challengeHud.value!!.isDriving)

        // Neither the list again nor another start while it is on.
        drive.openChallenges()
        drive.startChallenge(offer, assists = false)
        drive.goOn()
        drive.driveAgain()
        assertTrue(drive.challenge.value!!.isRunning && drive.state.value!!.assists)

        drive.driveToTheNextStop()
        var hud = drive.challengeHud.value!!
        assertEquals("2/3", hud.numberText)
        assertEquals("海洋公園", hud.station)
        assertFalse(hud.isDriving)
        assertTrue("${hud.lastText(AdvisorLanguage.ENGLISH)}", hud.lastText(AdvisorLanguage.ENGLISH)!!.startsWith("黃竹坑 "))
        assertEquals(Reading.Phase.WAITING, drive.phase)
        assertNotNull("it stands where the player stopped it", drive.followed.value)
        // The timetable's own train is still on its way to the stop just made: not taken over again.
        game.later(next = 12)
        drive.pass()
        assertEquals(Reading.Phase.WAITING, drive.phase)
        assertEquals("Waiting to leave", drive.challengeHud.value!!.timeText(AdvisorLanguage.ENGLISH))
        // It stands there, and leaves by its timetable: 87702.
        game.standsAt(2)
        game.tell(seconds = 87_690, state = 0, waits = true, at = 12)
        drive.pass()
        assertEquals("Leaves in 0:12", drive.challengeHud.value!!.timeText(AdvisorLanguage.ENGLISH))
        for (stop in 3..4) {
            game.runsTo(stop)
            drive.pass()
            hud = drive.challengeHud.value!!
            assertEquals("$stop", stop - 1, hud.number)
            assertTrue("$stop", hud.isDriving)
            drive.driveToTheNextStop()
        }
        assertNull(drive.challengeHud.value)
        assertEquals("the train is looked at first", Reading.Phase.OVER, drive.phase)
        val card = drive.challenge.value!!.card!!
        assertNull(drive.challenge.value!!.sheet)
        assertEquals(Speed.X1, game.speed.value)
        assertEquals(listOf("黃竹坑", "海洋公園", "金鐘"), card.rows.map { it.station })
        assertEquals(End.COMPLETED, card.end)
        assertEquals("利東 → 金鐘", card.route)
        assertTrue(card.isBest)
        assertEquals("each stop is settled as any other run, once", 3, game.counted.size)
        assertEquals(3, drive.state.value!!.shift.legCount)
        val best = ManualDriveChallengeRecords.read(store.text)[offer.trip]
        assertEquals(ManualDriveChallengeRecords.Best(card.grade!!, card.score), best)

        drive.showChallengeCard()
        assertEquals(Sheet.CARD, drive.challenge.value!!.sheet)
        assertEquals(Speed.PAUSED, game.speed.value)
        // The train ends here: from the card the handle goes back.
        drive.leaveChallengeCard()
        assertNull(drive.challenge.value)
        assertNull(drive.state.value)
        assertEquals(Speed.X1, game.speed.value)
    }

    @Test fun fromTheCardThePlayerDrivesOnFreely() {
        val game = game(first = 1)
        val drive = controllerOf(game)
        drive.startTrip(ManualDriveChallengeLength.SHORT)
        assertEquals("1/3", drive.challengeHud.value!!.numberText)
        drive.driveToTheNextStop()
        for (stop in 2..3) {
            game.runsTo(stop)
            drive.pass()
            drive.driveToTheNextStop()
        }
        // The end button at the last stop brings the card up at once.
        assertNull(drive.challenge.value!!.sheet)
        drive.leave()
        assertEquals(Sheet.CARD, drive.challenge.value!!.sheet)
        assertEquals(Reading.Phase.OVER, drive.phase)
        drive.leave()
        assertEquals("pressed again, nothing more", Sheet.CARD, drive.challenge.value!!.sheet)
        drive.leaveChallengeCard()
        assertNull(drive.challenge.value)
        assertEquals("for the train to leave", Reading.Phase.WAITING, drive.phase)
        assertEquals(Speed.X1, game.speed.value)
        game.runsTo(4)
        drive.pass()
        clock.driveToTheStop(drive)
        assertEquals("one stop at a time again", Reading.Phase.OVER, drive.phase)
        assertNull(drive.challenge.value)
        assertEquals(4, drive.state.value!!.shift.legCount)
    }

    @Test fun aStopTheTimetablesTrainWentOnFromIsMissed_andTheTripGoesOn() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        drive.driveToTheNextStop()
        game.runsTo(4)
        drive.pass()
        val hud = drive.challengeHud.value!!
        assertEquals("3/3", hud.numberText)
        assertTrue(hud.isDriving)
        drive.driveToTheNextStop()
        val card = drive.challenge.value!!.card!!
        assertEquals(listOf(false, true, false), card.rows.map { it.stop.isMissed })
        assertEquals(DrivenRun.Grade.C, card.grade)
        assertEquals("only what was driven is settled", 2, game.counted.size)
    }

    @Test fun aTrainAtTheEndOfItsTimetableEndsTheTrip() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        drive.driveToTheNextStop()
        game.standsAt(4)
        drive.pass()
        val card = drive.challenge.value!!.card!!
        assertEquals(End.COMPLETED, card.end)
        assertEquals(listOf(false, true, true), card.rows.map { it.stop.isMissed })
        assertEquals("nothing left to look at", Sheet.CARD, drive.challenge.value!!.sheet)
    }

    /** Decision 2511: cut short at the stop just made, as the world's train may be; what the run told of it holds no more. */
    @Test fun aServiceOverAtTheVeryStopDrivenToEndsTheTripToo() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        drive.driveToTheNextStop()
        game.save = save(4, stands = true, later = 300)
        repeat(3) {
            game.tell(seconds = now + 300 + it, state = 0, waits = true, at = 12)
            drive.pass()
        }
        assertEquals(End.COMPLETED, drive.challenge.value!!.card?.end)
    }

    /** When it leaves is told with the run, over midnight as at any time: the world's clock counts on. */
    @Test fun theDepartureCountedDownToIsTheRunsOwn() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        val before = game.saves
        drive.driveToTheNextStop()
        game.save = save(2, stands = true, later = 100)
        game.tell(seconds = 87_690, state = 0, waits = true, at = 12)
        drive.pass()
        assertEquals("Leaves in 0:12", drive.challengeHud.value!!.timeText(AdvisorLanguage.ENGLISH))
        game.tell(seconds = 87_720, state = 0, waits = true, at = 12)
        drive.pass()
        assertEquals("held past it", "Waiting to leave", drive.challengeHud.value!!.timeText(AdvisorLanguage.ENGLISH))
        assertEquals("the save is not read for it", before, game.saves)
    }

    // Giving up

    @Test fun givingUpAsksFirst_andLeavesTheTrainWithThePlayer() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        drive.driveToTheNextStop()
        game.runsTo(3)
        drive.pass()
        drive.setNotch(Notch.FULL_POWER)
        drive.pass(times = 100, seconds = 0.1)
        drive.leave()
        assertTrue(drive.challenge.value!!.asksToGiveUp)
        assertEquals(Speed.PAUSED, game.speed.value)
        drive.leave()
        drive.keepChallenge()
        assertTrue(drive.challenge.value!!.isRunning)
        assertFalse(drive.challenge.value!!.asksToGiveUp)
        assertEquals("asked twice it still runs on", Speed.X1, game.speed.value)

        drive.leave()
        val speed = drive.state.value!!.reading.speed
        drive.giveUpChallenge()
        drive.giveUpChallenge()
        val card = drive.challenge.value!!.card!!
        assertEquals(End.ABANDONED, card.end)
        assertNull(card.grade)
        assertFalse(card.isBest)
        assertNull("no best without a grade", store.text)
        assertEquals(1, card.rows.size)
        assertEquals(Sheet.CARD, drive.challenge.value!!.sheet)
        drive.leaveChallengeCard()
        assertEquals(Reading.Phase.DRIVING, drive.phase)
        assertEquals(speed, drive.state.value!!.reading.speed)
        assertEquals(Speed.X1, game.speed.value)
        // And now the button gives the handle back.
        drive.leave()
        assertNull(drive.state.value)
    }

    @Test fun givenUpBeforeTheFirstStopThereIsNoCard() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        drive.leave()
        drive.giveUpChallenge()
        assertNull(drive.challenge.value)
        assertNull(drive.challengeHud.value)
        assertEquals(Reading.Phase.DRIVING, drive.phase)
        assertEquals(Speed.X1, game.speed.value)
    }

    // What is left behind

    @Test fun closingTheListLeavesNothingBehind_andAPauseOfThePlayersOwnStays() {
        val game = game()
        val drive = controllerOf(game)
        drive.openChallenges()
        drive.closeChallenges()
        assertNull(drive.challenge.value)
        assertEquals("as fast as it ran", Speed.X10, game.speed.value)
        game.setSpeed(Speed.PAUSED)
        drive.openChallenges()
        drive.closeChallenges()
        assertEquals(Speed.PAUSED, game.speed.value)
        game.setSpeed(Speed.X1)
        drive.openChallenges()
        drive.end()
        assertNull(drive.challenge.value)
        assertEquals(Speed.X1, game.speed.value)
    }

    @Test fun aTrainTakenBackShowsTheStopsMade_andOneLeftDoesNot() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        drive.driveToTheNextStop()
        game.followedTrain.value = null
        drive.pass()
        assertNull(drive.state.value)
        assertNull(drive.challengeHud.value)
        assertEquals(End.HANDED_BACK, drive.challenge.value!!.card!!.end)
        assertEquals(1, drive.challenge.value!!.card!!.rows.size)
        assertEquals(Sheet.CARD, drive.challenge.value!!.sheet)
        assertEquals(Speed.PAUSED, game.speed.value)
        // With no train there is no next trip: the empty list says so, and closing it lets the game run on.
        drive.repeatChallenge(assists = true)
        assertEquals(Sheet.TRIPS, drive.challenge.value!!.sheet)
        assertEquals(emptyList<ManualDriveChallengeOffer>(), drive.challenge.value!!.offers)
        drive.closeChallenges()
        assertNull(drive.challenge.value)
        assertEquals(Speed.X1, game.speed.value)

        val other = game()
        val left = controllerOf(other)
        left.startTrip()
        left.driveToTheNextStop()
        left.end()
        assertNull(left.state.value)
        assertNull(left.challenge.value)
        assertNull(left.challengeHud.value)
    }

    @Test fun anotherTrainsTripGoesOverToIt_andOneThatNeverComesIsLeft() {
        fun started(): Pair<ManualDriveTestGame, ManualDriveController> {
            val game = game()
            // The player follows train 3; the trip is train 1's.
            game.tell(id = 3)
            val drive = controllerOf(game)
            drive.openChallenges()
            drive.setChallengeLength(ManualDriveChallengeLength.WHOLE)
            drive.startChallenge(drive.challenge.value!!.offers.first { it.train == 1L }, assists = true)
            drive.pass()
            assertEquals(listOf(1L), game.asked)
            assertEquals(Reading.Phase.WAITING, drive.phase)
            return game to drive
        }
        val (game, drive) = started()
        drive.goingOver(1)
        assertNotNull("its own train is no other", drive.state.value)
        game.tell(id = 1, next = 12)
        drive.pass()
        assertEquals(Reading.Phase.DRIVING, drive.phase)
        val (_, never) = started()
        never.pass(times = 40, seconds = 0.2)
        assertNull(never.state.value)
        assertNull(never.challenge.value)
    }

    @Test fun drivenAgainItIsTheTrainsNextTrip_startedOnce() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        drive.driveToTheNextStop()
        game.standsAt(4)
        drive.pass()
        assertNotNull(drive.challenge.value!!.card)
        // Its next trip, the same way again.
        game.save = save(2)
        game.tell(seconds = now, next = 12)
        val before = game.saves
        drive.repeatChallenge(assists = false)
        drive.repeatChallenge(assists = true)
        assertEquals("the trips read once, and nothing for the run begun", before + 1, game.saves)
        drive.pass()
        assertTrue(drive.challenge.value!!.isRunning)
        assertEquals("1/3", drive.challengeHud.value!!.numberText)
        assertFalse(drive.state.value!!.assists)
        assertEquals(Speed.X1, game.speed.value)
    }

    @Test fun aSaveThatDoesNotReadOffersNothing_andAnswersLate() {
        val game = game()
        game.silent = 1
        val drive = controllerOf(game)
        drive.openChallenges()
        assertEquals(emptyList<ManualDriveChallengeOffer>(), drive.challenge.value!!.offers)
        assertFalse("it says there is none, not that it still looks", drive.challenge.value!!.isReading)
        drive.closeChallenges()
        // Closed before the answer: nothing opens again.
        val queue = Queue()
        val slow = controllerOf(game, queue)
        slow.openChallenges()
        assertTrue(slow.challenge.value!!.isReading)
        slow.closeChallenges()
        queue.run()
        assertNull(slow.challenge.value)
    }

    // Bugs found in the driving (decision 2440's table)

    /** The screen's queue: what is launched waits for its turn. */
    private class Queue : CoroutineDispatcher() {
        private val waiting = ArrayDeque<Runnable>()

        override fun dispatch(context: CoroutineContext, block: Runnable) {
            waiting += block
        }

        fun run() {
            while (waiting.isNotEmpty()) waiting.removeFirst().run()
        }
    }

    @Test fun aRunIsCountedThoughThePlayerLeavesInTheSameMoment() {
        val game = game()
        val queue = Queue()
        val drive = controllerOf(game, queue)
        drive.start(assists = true)
        repeat(3) {
            drive.pass()
            queue.run()
        }
        assertEquals(Reading.Phase.DRIVING, drive.phase)
        clock.driveToTheStop(drive)
        drive.end()
        queue.run()
        assertEquals(1, game.counted.size)
        assertNull(drive.state.value)
    }

    @Test fun oneReadingWithNoAnswerDoesNotEndTheShift_butNoneAtAllDoes() {
        val game = game()
        game.silent = 1
        val drive = controllerOf(game)
        drive.start(assists = true)
        drive.pass()
        assertEquals(Reading.Phase.WAITING, drive.phase)
        game.runsTo(2)
        drive.pass()
        assertEquals(Reading.Phase.DRIVING, drive.phase)

        val deaf = game()
        deaf.silent = 99
        val never = controllerOf(deaf)
        never.start(assists = true)
        repeat(5) {
            never.pass()
            deaf.later(next = 12)
        }
        assertNull(never.state.value)
        assertEquals("asked three times", 3, deaf.looks)
    }

    @Test fun goingOverToAnotherTrainGivesTheHandleBackAtOnce() {
        val game = game()
        val drive = controllerOf(game)
        drive.start(assists = true)
        drive.pass()
        drive.goingOver(1)
        assertEquals(Reading.Phase.DRIVING, drive.phase)
        drive.goingOver(3)
        assertNull("before any frame is drawn", drive.state.value)
        drive.startTrip()
        drive.goingOver(null)
        assertNull(drive.state.value)
        assertNull(drive.challenge.value)
    }

    @Test fun aLongAbsenceCountsForAMomentAlone_andNothingIsLost() {
        val game = game()
        val drive = controllerOf(game)
        drive.startTrip()
        val before = drive.challengeHud.value!!
        drive.pass(times = 1, seconds = 3_600.0)
        val after = drive.challengeHud.value!!
        assertEquals(before.number, after.number)
        assertTrue(before.remainingTenths!! - after.remainingTenths!! < 100)
    }

    // The app

    private val overlay = StringsAndWiringTestSources.source("ui/components/ManualDriveOverlay.kt")
    private val sheets = StringsAndWiringTestSources.source("ui/components/ManualDriveChallengeOverlay.kt")
    private val screen = StringsAndWiringTestSources.source("GameScreen.kt")

    @Test fun theAppOpensTheScreens_andItsEndButtonAsksFirst() {
        for (text in listOf("controller::leave", "ManualDriveChallengeFigures(", "ManualDriveChallengeEntry(", "ManualDriveChallengeArrival(", "openChallenges")) {
            assertTrue(text, overlay.contains(text))
        }
        assertTrue(screen.contains("ManualDriveChallengeSheets("))
        assertTrue("the list and the card outlive the drive under them", screen.indexOf("ManualDriveChallengeSheets(") > screen.indexOf("if (isDriving) ManualDriveOverlay("))
        assertTrue(screen.contains("manualDrive.goingOver("))
        assertTrue(StringsAndWiringTestSources.source("AppPreferences.kt").contains("ManualDriveChallengeRecords.KEY"))
    }

    @Test fun whatIsPressedIsLargeEnough_andTheColoursAreTheThemes() {
        for (word in listOf(".clickable", ".pointerInput(", "Color(0x1", "Color.White", "Color.Black", "TextAlign.Left", "TextAlign.Right")) {
            assertFalse(word, sheets.contains(word))
        }
        for (tag in listOf("Open", "Figures", "Arrival", "Report")) assertTrue(tag, sheets.contains("\"manualDriveChallenge$tag\""))
    }
}
