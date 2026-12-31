package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveController.Doors
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.hypot

/** Decision 2405: a run taken over out of a real save, driven, brought to a stand and counted. The saves are only read. */
class ManualDriveControllerTest {
    private fun fixture(name: String) = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readBytes()

    private val island = "v107-full-end-south-island"
    @Test fun aTimetableIsReadOutOfASave_orNotAtAll() {
        val train = ManualDriveTimetable.trainOf(fixture(island), 1)!!
        assertEquals(listOf(true, false), listOf(2, 4).map { ManualDriveTimetable.goesOnFrom(train, it) })
        assertTrue(ManualDriveTimetable.leaves(train, 2, 0)!! > 87_600)
        assertNull("no such stop", ManualDriveTimetable.leaves(train, 99, 0))
        assertNull(ManualDriveTimetable.trainOf(fixture(island), 99_999))
        for (save in listOf("", "{}", "not a save", "{\"world\":{\"trains\":[]}}")) assertNull(ManualDriveTimetable.trainOf(save.encodeToByteArray(), 1))
    }

    // Driving

    private val clock = ManualDriveTestClock()

    private fun ManualDriveController.pass(seconds: Double) = clock.pass(this, seconds)

    private fun ManualDriveController.driveToTheStop() = clock.driveToTheStop(this)

    private fun Game(save: String, train: Long) = ManualDriveTestGame(fixture(save), train)

    private fun controllerOf(game: ManualDriveTestGame) = ManualDriveController(game, CoroutineScope(Dispatchers.Unconfined))

    private val ManualDriveController.reading: Reading get() = requireNotNull(state.value).reading

    /** Taken over: the first steps read the save and take the handle. */
    private fun ManualDriveController.takeHandle(game: ManualDriveTestGame) {
        start(assists = true)
        repeat(3) { pass(0.02) }
        assertEquals(Reading.Phase.DRIVING, reading.phase)
        assertEquals("told by GameCore at the first look", 1, game.core.takeOvers)
        assertEquals("the save is not read for it", 0, game.saves)
    }

    @Test fun aRunIsDrivenToItsStop_countedOnce_andGoesOn() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        assertTrue(drive.canDrive(game.followedTrain.value))
        assertFalse("no timetable", drive.canDrive(game.followedTrain.value!!.copy(canDriveByHand = false)))
        assertFalse(drive.canDrive(null))
        assertNull(drive.state.value)
        drive.takeHandle(game)
        assertEquals("the game runs at 1×", Speed.X1, game.speed.value)
        assertEquals("黃竹坑", drive.state.value!!.stop)
        assertNull("the world's own train goes on without it", drive.state.value!!.waitedFor)
        game.core.answer = ManualDriveSamples.bytes("settled")
        game.counting = CompletableDeferred()
        drive.driveToTheStop()

        val result = requireNotNull(drive.reading.result)
        assertEquals("$result", Outcome.STOPPED, result.outcome)
        assertTrue("$result", abs(result.offset) < 25)
        val counting = drive.state.value!!
        assertTrue(counting.isSettling && !counting.canContinue && counting.hasMoreStops)
        assertEquals(Doors.CLOSED, counting.doors)
        drive.goOn()
        assertEquals("not before it is counted", Reading.Phase.OVER, drive.reading.phase)
        game.counting!!.complete(Unit)
        repeat(5) { drive.pass(0.1) }
        assertEquals(1, game.counted.size)
        assertEquals(1L, game.counted.single().train)
        assertEquals(1, drive.state.value!!.shift.legCount)
        assertTrue(drive.state.value!!.canContinue)
        assertEquals(ManualDriveSettleAnswer.parse(game.core.answer), ManualDriveSettleAnswer.Settled(drive.state.value!!.settlement!!))

        // On to the next: it stands where the player stopped while the game's own train is still on its way there.
        val stood = drive.followed.value!!
        drive.goOn()
        repeat(5) { drive.pass(0.1) }
        assertEquals(Reading.Phase.WAITING, drive.reading.phase)
        assertEquals(1, drive.state.value!!.shift.legCount)
        assertEquals(Doors.NONE, drive.state.value!!.doors)
        assertEquals(stood.sceneX, drive.followed.value!!.sceneX, 1e-9)
        assertEquals(stood.sceneZ, drive.followed.value!!.sceneZ, 1e-9)
    }

    @Test fun theMapIsShownTheTrainWhereThePlayerHasIt_andTheOthersAsTheyAre() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        assertSame("nothing driven: the game's own", game.frame.value, drive.frames.value)
        drive.takeHandle(game)
        drive.setNotch(Notch.FULL_POWER)
        repeat(100) { drive.pass(0.1) }
        // As the map is told of the game's next tick.
        drive.setDoors(true)
        val before = drive.reading
        assertTrue("$before", before.speed > 0)
        assertEquals("on its way no door opens", Doors.NONE, drive.state.value!!.doors)
        drive.driveToTheStop()
        val frame = drive.frames.value!!
        assertNotSame(game.frame.value, frame)
        val base = GameCoreNative.TRAIN_3D_STRIDE
        val shown = drive.followed.value!!
        assertTrue("it has gone somewhere", hypot(shown.sceneX, shown.sceneZ) > 300)
        assertEquals(shown.sceneX, frame.trains3d[base + 1].toDouble(), 0.01)
        assertEquals(shown.sceneZ, frame.trains3d[base + 3].toDouble(), 0.01)
        assertEquals(game.frame.value!!.trains3d.take(base), frame.trains3d.take(base))
        assertEquals("the game's own frame is left alone", 0f, game.frame.value!!.trains3d[base + 1], 0f)
        assertEquals(0.0, shown.speedKmh, 0.0)
        // Doors shut it is still on its way, open it stands at the stop.
        assertTrue(shown.isTravelling)
        drive.setDoors(true)
        assertFalse(drive.followed.value!!.isTravelling)
        assertEquals(0, drive.frames.value!!.trains3d[base + 5].toInt() and 1)
        drive.end()
        assertNull(drive.state.value)
        assertSame(game.frame.value, drive.frames.value)
        assertSame(game.followedTrain.value, drive.followed.value)
    }

    @Test fun theHandleIsGivenBack_whenItIsNoLongerThatTrain() {
        val changes = listOf<(ManualDriveTestGame) -> Unit>({ it.followedTrain.value = null }, { it.tell(id = 3) }, { it.tell(line = 2) })
        for (change in changes) {
            val game = Game(island, 1)
            val drive = controllerOf(game)
            drive.takeHandle(game)
            change(game)
            drive.pass(0.1)
            assertNull(drive.state.value)
        }
    }

    @Test fun pausedNothingMoves_andNoFasterThanOneToOne() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        drive.setPaused(true)
        assertTrue(drive.state.value!!.isPaused)
        val before = drive.reading
        repeat(20) { drive.pass(0.1) }
        assertEquals(before, drive.reading)
        drive.setPaused(false)
        game.speed.value = Speed.X60
        drive.pass(0.1)
        assertEquals(Speed.X1, game.speed.value)
        // The app was away for a minute: the train has not run on meanwhile.
        val metres = drive.reading.remainingTenths!!
        drive.pass(60.0)
        assertTrue(metres - drive.reading.remainingTenths!! < 100)
    }

    @Test fun aStepOfTheHandleNeverGoesIntoTheEmergencyBrake() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        repeat(12) { drive.moveNotch(towardsPower = false) }
        assertEquals(Notch.FULL_BRAKE, drive.reading.notch)
        drive.setNotch(Notch.EMERGENCY)
        assertEquals(Notch.EMERGENCY, drive.reading.notch)
        drive.moveNotch(towardsPower = false)
        assertEquals(Notch.EMERGENCY, drive.reading.notch)
        drive.moveNotch(towardsPower = true)
        assertEquals(Notch.FULL_BRAKE, drive.reading.notch)
    }

    @Test fun standingAtAStop_itIsWaitedFor() {
        val game = Game(island, 1)
        game.tell(state = 0, waits = true)
        val drive = controllerOf(game)
        drive.start(assists = false)
        repeat(20) { drive.pass(0.1) }
        assertEquals(Reading.WAITING, drive.reading)
        assertEquals("nothing is read for it, nor taken over", 0, game.saves + game.core.takeOvers)
        drive.moveNotch(towardsPower = true)
        assertEquals(Notch.NEUTRAL, drive.reading.notch)
        game.tell()
        repeat(3) { drive.pass(0.1) }
        assertEquals(Reading.Phase.DRIVING, drive.reading.phase)
        assertFalse(drive.state.value!!.assists)
        drive.setAssist(true)
        assertTrue(drive.state.value!!.assists)
    }

    @Test fun aRunTheGameRefuses_keepsItsMarks() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        drive.setNotch(Notch.FULL_BRAKE)
        // Stood still far from the stop until it is out of time.
        repeat(8_000) { if (drive.reading.phase == Reading.Phase.DRIVING) drive.pass(0.25) }
        assertEquals(Outcome.TIMED_OUT, drive.reading.result?.outcome)
        val state = drive.state.value!!
        assertFalse(state.isSettling || state.canContinue)
        assertNull(state.settlement)
        assertEquals(Doors.NONE, state.doors)
        assertEquals(1, state.shift.legCount)
        drive.driveAgain()
        assertEquals("a new shift", 0, drive.state.value!!.shift.legCount)
        assertNotEquals(Reading.Phase.OVER, drive.reading.phase)
    }

    // Decision 2455: what GameCore is asked, and when

    /** The signal is asked for every game second, a clear one too; no answer is not a clear way. */
    @Test fun theSignalAheadIsGameCores() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        val clear = drive.reading
        assertNull(clear.protection)
        drive.pass(0.1)
        assertEquals("the same second", 0, game.core.signals)
        game.core.clearEnd = 30.0
        fun protectedAfter(steps: Int): Boolean {
            repeat(steps) { drive.pass(0.1) }
            return drive.reading.protection?.cause == ManualDriveEngine.Protection.Cause.SIGNAL
        }
        game.later(by = 1)
        assertTrue("held short of it", protectedAfter(30))
        assertEquals(1, game.core.signals)
        game.silent = 1
        game.core.clearEnd = null
        game.later(by = 1)
        assertTrue("no answer in time leaves the signal at stop", protectedAfter(3))
        game.later(by = 1)
        assertFalse("clear to the stop", protectedAfter(3))
        assertEquals(2, game.core.signals)
        assertEquals("the save is not read for it", 0, game.saves)
    }

    /** The list of trips looks at every train of the line; the run driven keeps its own signal. */
    @Test fun lookingForTripsDoesNotLoseTheRunDriven() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        val before = drive.reading
        drive.openChallenges()
        drive.closeChallenges()
        assertTrue("the trains were looked at", game.core.takeOvers > 1)
        assertEquals(before, drive.reading)
        game.core.clearEnd = 30.0
        game.later(by = 1)
        repeat(30) { drive.pass(0.1) }
        assertEquals(ManualDriveEngine.Protection.Cause.SIGNAL, drive.reading.protection?.cause)
    }

    @Test fun whileItIsWaitedFor_theWorldsTrainIsTold() {
        val game = Game(island, 1)
        // Too near its stop for GameCore to hand it over.
        game.core.changes = { "" }
        val drive = controllerOf(game)
        drive.start(assists = true)
        drive.pass(0.1)
        val state = drive.state.value!!
        assertEquals(Reading.Phase.WAITING, state.reading.phase)
        assertEquals("黃竹坑" to 29L, state.waitedFor!!.placeName to state.waitedFor.speedKmh)
        assertNull(state.stop)
        val looks = game.looks
        repeat(20) { drive.pass(0.1) }
        assertEquals("once a game second", looks, game.looks)
        game.core.changes = { it }
        game.later(by = 1)
        drive.pass(0.1)
        assertEquals(Reading.Phase.DRIVING, drive.reading.phase)
        assertNull(drive.state.value!!.waitedFor)
    }

    @Test fun theWeatherIsTheRunsOwn() {
        val game = Game(island, 1)
        game.core.changes = { it.replace("\"rail\":\"dry\"", "\"rail\":\"snow\"") }
        val drive = controllerOf(game)
        drive.start(assists = false)
        drive.pass(0.1)
        assertEquals(ManualDriveEngine.Rail.SNOW, drive.state.value!!.rail)
        drive.driveToTheStop()
        assertEquals(Outcome.STOPPED, drive.reading.result?.outcome)
    }

    /** Early at its stop, the world's train still on its way: it is not put back to where that is. */
    @Test fun goingOn_theTrainStandsWhereItWasStopped() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.start(assists = true)
        assertEquals(Reading.Phase.DRIVING, drive.reading.phase)
        drive.driveToTheStop()
        assertTrue(drive.state.value!!.canContinue)
        // Going on, the player's train stays where they stopped it, though the game's own is still on its way.
        val stood = drive.followed.value!!.sceneX
        drive.goOn()
        repeat(3) {
            game.later(by = 1)
            drive.pass(0.1)
            assertEquals(Reading.Phase.WAITING, drive.reading.phase)
            assertEquals(stood, drive.followed.value!!.sceneX, 1e-9)
            assertNull("the game's own is not told as the player's", drive.state.value!!.waitedFor)
        }
        assertEquals("the run driven is not asked for again", 1, game.core.takeOvers)
        assertEquals("nor the save read at all", 0, game.saves)
    }

    // Decision 2511: whether the train goes on from its stop is told with the run

    /** The world's train as it stands with its service over, or as it runs on [timetable]'s last leg. */
    private fun saveWith(change: (Map<String, JsonValue>) -> Map<String, JsonValue>): ByteArray {
        val whole = MiniJson.parseObject(fixture(island))!!
        val world = whole.obj("world")!!
        val trains = world.objects("trains")!!.map { if (it.long("id") == 1L) JsonValue.Object(change(it.members)) else it }
        val changed = JsonValue.Object(world.members + ("trains" to JsonValue.Array(trains)))
        return MultiRegionJson.encode(JsonValue.Object(whole.members + ("world" to changed))).encodeToByteArray()
    }

    private val lastLeg = saveWith { train ->
        train + ("execution" to JsonValue.Object(mapOf("phase" to JsonValue.Text("travelling"), "stop" to JsonValue.Number(4))))
    }
    private val serviceOver = saveWith { it - setOf("execution", "times") }

    @Test fun whereItsServiceEnds_noNextStopIsOffered_andNoSaveRead() {
        val game = ManualDriveTestGame(lastLeg, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        assertFalse(drive.state.value!!.hasMoreStops)
        game.core.answer = ManualDriveSamples.bytes("settled")
        drive.driveToTheStop()
        val state = drive.state.value!!
        assertEquals(Outcome.STOPPED, state.reading.result?.outcome)
        assertFalse(state.canContinue || state.isSettling)
        drive.goOn()
        drive.driveAgain()
        assertEquals("neither goes anywhere", Reading.Phase.OVER, drive.reading.phase)
        assertEquals(0, game.saves)
    }

    /** Late, or on a timetable changed after the take-over: what was told of the stop then holds no more. */
    @Test fun aTrainWhoseServiceIsOverMeanwhile_isNotWaitedForForEver() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        drive.driveToTheStop()
        assertTrue(drive.state.value!!.hasMoreStops)
        drive.goOn()
        assertEquals(Reading.Phase.WAITING, drive.reading.phase)
        game.save = serviceOver
        repeat(2) {
            game.later(state = 0, waits = true, at = 9, by = 1)
            drive.pass(0.1)
        }
        assertNull("given back", drive.state.value)
        assertEquals(0, game.saves)
    }

    /** One without a service that was never driven is waited for, as before: its line may send it out. */
    @Test fun aTrainNotSentOutYet_isWaitedFor() {
        val game = ManualDriveTestGame(serviceOver, 1)
        game.tell(state = 0, waits = true)
        val drive = controllerOf(game)
        drive.start(assists = true)
        repeat(5) {
            game.later(state = 0, waits = true, by = 1)
            drive.pass(0.1)
        }
        assertEquals(Reading.Phase.WAITING, drive.reading.phase)
    }

    /** JSON without the two members: the next stop is offered, and the train looked at says when there is none. */
    @Test fun aRunThatDoesNotTell_isDrivenAllTheSame() {
        val game = ManualDriveTestGame(lastLeg, 1)
        game.core.changes = { it.replace(Regex("\"(hasMoreStops|nextDepartureSecond)\":\\w+,"), "") }
        val drive = controllerOf(game)
        drive.takeHandle(game)
        assertTrue(drive.state.value!!.hasMoreStops)
        drive.driveToTheStop()
        drive.goOn()
        assertEquals(Reading.Phase.WAITING, drive.reading.phase)
        game.save = serviceOver
        repeat(2) {
            game.later(state = 0, waits = true, by = 1)
            drive.pass(0.1)
        }
        assertNull(drive.state.value)
        assertEquals(0, game.saves)
    }

    /** The train is taken off the track, or its timetable away, while it is waited for: `rg_can_manual_drive` says no. */
    @Test fun aTrainThatCanNoLongerBeDriven_isGivenBack() {
        val game = Game(island, 1)
        game.tell(state = 0, waits = true)
        val drive = controllerOf(game)
        drive.start(assists = true)
        drive.pass(0.1)
        assertEquals(Reading.Phase.WAITING, drive.reading.phase)
        game.save = "{\"world\":{\"trains\":[]}}".encodeToByteArray()
        game.later(state = 0, waits = true, by = 1)
        drive.pass(0.1)
        assertNull(drive.state.value)
        assertEquals("nothing driven, nothing counted", 0, game.counted.size)
    }

    /** Left half way, over to another train or back to the flat map: the run ends, and the world is told nothing. */
    @Test fun leftHalfWay_nothingIsCounted() {
        val ways = listOf<(ManualDriveController) -> Unit>({ it.end() }, { it.leave() }, { it.goingOver(3) }, { it.goingOver(null) })
        for (way in ways) {
            val game = Game(island, 1)
            val drive = controllerOf(game)
            drive.takeHandle(game)
            drive.setNotch(Notch.FULL_POWER)
            repeat(50) { drive.pass(0.1) }
            way(drive)
            repeat(5) { drive.pass(0.1) }
            assertNull(drive.state.value)
            assertEquals(0, game.counted.size)
        }
    }

    @Test fun aRefusedRunIsNotToldAgain() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        drive.takeHandle(game)
        drive.driveToTheStop()
        repeat(10) {
            game.later(by = 30)
            drive.pass(0.1)
        }
        assertEquals(1, game.counted.size)
        assertNull(drive.state.value!!.settlement)
        assertFalse(drive.state.value!!.isSettling)
    }
}
