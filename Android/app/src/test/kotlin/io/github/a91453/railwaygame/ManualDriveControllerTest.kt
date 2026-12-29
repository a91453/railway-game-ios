package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveController.Doors
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.Point3D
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
    private val night = "v107-night-terminal-berths"
    private val curves = "v58-curve-speed-limits"

    private fun nowOf(name: String) = MiniJson.parseObject(fixture(name))!!.obj("world")!!.obj("clock")!!.long("now")!!

    /** Read as if GameCore drew the train's head at the scene's own origin. */
    private fun legOf(name: String, train: Long): ManualDriveLeg = requireNotNull(ManualDriveReading.of(fixture(name), train, 0.0, 0.0)?.leg) { "$name $train" }

    // The track

    @Test fun theTrackIsTheOneTheMapDrawsTheTrainOn() {
        for ((name, id) in listOf(island to 1L, night to 5L, curves to 1L)) {
            val leg = legOf(name, id)
            val world = MiniJson.parseObject(fixture(name))!!.obj("world")!!
            val network = RailwayNetworkEngine.RailwayNetwork.fromJson(world.members.getValue("network"))
            val path = QuadVehiclePoseEngine.worldPath(leg.train, QuadVehiclePoseEngine.World(network, listOf(leg.train)), 60_000, 5_000)!!
            for (metres in listOf(-50, 0, 25, 100, 300, 600)) {
                val here = leg.track.at(leg.track.origin + metres * ManualDriveTrack.UNITS)
                val there = if (metres < 0) along(path.behind, -metres * ManualDriveTrack.UNITS) else along(path.ahead, metres * ManualDriveTrack.UNITS)
                assertTrue("$name $id at $metres m: $here, $there", hypot(here.x - there.x, here.y - there.y) < 2 && abs(here.z - there.z) < 2)
            }
            // The scene is found back from where the train was drawn.
            val head = leg.track.at(leg.track.origin)
            assertEquals(0.0, leg.scene.x(head), 1e-6)
            assertEquals(0.0, leg.scene.z(head), 1e-6)
            assertEquals(leg.track.origin, leg.track.nearest(head.x, head.y)!!, 1.0)
            assertNull("far off", leg.track.nearest(head.x + 1e9, head.y))
        }
    }

    /** The place [distance] along [points], walked piece by piece. */
    private fun along(points: List<Point3D>, distance: Double): Point3D {
        var left = distance
        for ((a, b) in points.zipWithNext()) {
            val length = a.horizontalDistance(b)
            if (left <= length) return Point3D(a.x + (b.x - a.x) * left / length, a.y + (b.y - a.y) * left / length, a.z + (b.z - a.z) * left / length)
            left -= length
        }
        error("the path is shorter than $distance")
    }

    // Taking over

    @Test fun aRunIsTakenOverWhereTheTimetableHasIt_withItsLimits() {
        val now = nowOf(curves)
        val leg = legOf(curves, 1)
        val taken = leg.takeOver(now, assists = true, protects = true) as ManualDriveLeg.TakeOver.Taken
        val run = MiniJson.parseObject(fixture(curves))!!.obj("world")!!.objects("trains")!!.first { it.long("id") == 1L }.obj("times")!!.obj("run")!!
        val covered = run.long("length")!! / ManualDriveTrack.UNITS - taken.drive.course.stop
        assertTrue("$covered m in ${now - run.long("start")!!} s", covered in 20.0..400.0)
        assertEquals(1, taken.drive.course.limits.size)
        assertTrue(taken.drive.speed > 0)
        assertTrue(taken.drive.course.scheduled >= run.long("start")!! + run.long("seconds")!! - now)
        // A little later it is farther on, and near the stop it is not taken over any more.
        val later = leg.takeOver(now + 5, assists = true, protects = true) as ManualDriveLeg.TakeOver.Taken
        assertTrue(later.origin > taken.origin && later.drive.course.stop < taken.drive.course.stop)
        assertSame(ManualDriveLeg.TakeOver.TooNear, leg.takeOver(run.long("start")!! + run.long("seconds")!!, assists = true, protects = true))
    }

    @Test fun whatIsNoTrainWithATimetable_isNotRead() {
        assertNull(ManualDriveReading.of(fixture(island), 99_999, 0.0, 0.0))
        assertNull(ManualDriveReading.of("{}".encodeToByteArray(), 1, 0.0, 0.0))
        assertNull(ManualDriveReading.of("not a save".encodeToByteArray(), 1, 0.0, 0.0))
    }

    @Test fun theRailIsAsSlipperyAsTheWeather() {
        val rain = WeatherEngine.Weather.RAIN
        assertEquals(ManualDriveEngine.Rail.DRY, ManualDriveReading.rail(WeatherEngine.Weather.CLEAR, isSnowy = true))
        assertEquals(ManualDriveEngine.Rail.WET, ManualDriveReading.rail(rain, isSnowy = false))
        assertEquals(ManualDriveEngine.Rail.SNOW, ManualDriveReading.rail(rain, isSnowy = true))
        assertEquals("a typhoon", ManualDriveEngine.Rail.STORM, ManualDriveReading.rail(null, isSnowy = false))
    }

    // Driving

    /** A game standing at one save: its train is drawn at the scene's origin, and time passes as it is told to. */
    private inner class Game(private val save: String, private val train: Long) : ManualDrivePort {
        private var seconds = nowOf(save)
        override val frame = MutableStateFlow<WorldFrame?>(null)
        override val followedTrain = MutableStateFlow<TrainFollowState?>(null)
        override val speed = MutableStateFlow(Speed.X10)
        var counted = ArrayList<DrivenRun>()
        var answer: DrivenRunSettlement? = null
        var counting: CompletableDeferred<Unit>? = null
        var snapshots = 0

        init {
            tell()
        }

        fun tell(seconds: Long = this.seconds, state: Int = 1, next: Int = 7, waits: Boolean = false, id: Long = train, line: Int = 0) {
            this.seconds = seconds
            val row = FloatArray(GameCoreNative.TRAIN_3D_STRIDE * 2)
            row[0] = 4_000f
            row[GameCoreNative.TRAIN_3D_STRIDE] = id.toFloat()
            row[GameCoreNative.TRAIN_3D_STRIDE + 5] = state.toFloat()
            frame.value = WorldFrame(seconds, 0.0, FloatArray(0), 1, 2, DoubleArray(0), 2, row, 0, 0)
            followedTrain.value = TrainFollowState(id, 0.0, 0.0, 0.0, 0.0, 90.0, 40.0, state, line, -1, next, seconds + 60, 0, 3, 20.0, waits)
        }

        override fun setSpeed(speed: Speed) {
            this.speed.value = speed
        }

        override suspend fun snapshot(trainId: Long): ManualDriveSnapshot {
            snapshots += 1
            return ManualDriveSnapshot(fixture(save), 0.0, 0.0)
        }

        override suspend fun settle(run: DrivenRun): DrivenRunSettlement? {
            counting?.await()
            counted += run
            return answer
        }

        override suspend fun <T> away(work: () -> T): T = work()
    }

    private var clock = 1_000_000_000L

    private fun ManualDriveController.pass(seconds: Double) {
        clock += (seconds * 1e9).toLong()
        step(clock)
    }

    private fun controllerOf(game: Game) = ManualDriveController(game, CoroutineScope(Dispatchers.Unconfined))

    private val ManualDriveController.reading: Reading get() = requireNotNull(state.value).reading

    /** Taken over: the first steps read the save and take the handle. */
    private fun ManualDriveController.takeHandle(game: Game) {
        start(assists = true)
        repeat(3) { pass(0.02) }
        assertEquals(Reading.Phase.DRIVING, reading.phase)
        assertEquals(1, game.snapshots)
    }

    /** Drives to the stop, by the figures the player reads. */
    private fun ManualDriveController.driveToTheStop() {
        var steps = 0
        while (reading.phase == Reading.Phase.DRIVING) {
            val metres = (reading.remainingTenths ?: 0) / 10.0
            val speed = reading.speed / 3.6
            val limit = reading.limit ?: 90
            setNotch(
                when {
                    // The assist brings it in from where it can.
                    speed > 0.5 && speed * speed / (2 * 0.55) > metres -> Notch(-4)
                    reading.protection != null || reading.speed > limit - 4 -> Notch(-1)
                    reading.speed < limit - 12 -> Notch.FULL_POWER
                    else -> Notch.NEUTRAL
                },
            )
            pass(0.1)
            steps += 1
            assertTrue("no end to it: $reading", steps < 20_000)
        }
    }

    @Test fun aRunIsDrivenToItsStop_countedOnce_andGoesOn() {
        val game = Game(island, 1)
        val drive = controllerOf(game)
        assertTrue(drive.canDrive(game.followedTrain.value))
        assertFalse("no timetable", drive.canDrive(game.followedTrain.value!!.copy(latenessSeconds = -1)))
        assertFalse(drive.canDrive(null))
        assertNull(drive.state.value)
        drive.takeHandle(game)
        assertEquals("the game runs at 1×", Speed.X1, game.speed.value)
        assertEquals(7, drive.state.value!!.stationIndex)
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
        assertEquals(1, drive.state.value!!.shift.stops)
        assertTrue(drive.state.value!!.canContinue)

        // On to the next: it stands where the player stopped while the game's own train is still on its way there.
        val stood = drive.followed.value!!
        drive.goOn()
        repeat(5) { drive.pass(0.1) }
        assertEquals(Reading.Phase.WAITING, drive.reading.phase)
        assertEquals(1, drive.state.value!!.shift.stops)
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
        val changes = listOf<(Game) -> Unit>({ it.followedTrain.value = null }, { it.tell(id = 3) }, { it.tell(line = 2) })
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
        assertEquals("nothing is read for it", 0, game.snapshots)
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
        assertEquals(1, state.shift.stops)
        drive.driveAgain()
        assertEquals("a new shift", 0, drive.state.value!!.shift.stops)
        assertNotEquals(Reading.Phase.OVER, drive.reading.phase)
    }

    // The cars

    @Test fun everyCarStandsAlongTheTrack_itsPitchBehindTheOneAhead() {
        val leg = legOf(island, 1)
        val head = leg.track.origin + 200 * ManualDriveTrack.UNITS
        val pitch = leg.train.carPitch / ManualDriveTrack.UNITS
        val car = CarPose3DV1(
            trainId = 1, carIndex = 0, carRoleRaw = 0, tunnelVisibilityRaw = TunnelVisibility.VISIBLE.rawValue, modelClass = 0, flags = 0,
            frontX = 0f, frontY = 0f, frontZ = 0f, backX = 0f, backY = 0f, backZ = 0f,
        )
        val cars = leg.stand(List(3) { car.copy(carIndex = it) }, head)
        for ((ahead, behind) in cars.zipWithNext()) {
            val gap = hypot((ahead.backX - behind.frontX).toDouble(), (ahead.backZ - behind.frontZ).toDouble())
            assertEquals("the gap between two cars", 0.6, gap, 0.05)
        }
        for (each in cars) {
            assertEquals(pitch - 0.6, hypot((each.frontX - each.backX).toDouble(), (each.frontZ - each.backZ).toDouble()), 0.2)
        }
    }

    // Counting it

    @Test fun theGameCountsTheRun_andTheWorldItCameFromIsLeftAlone() {
        val world = requireNotNull(RealLineHandover.open(fixture("v131-economy-depth"))).world
        val before = GameWorldCodableEngine.encodeToJson(world)
        val run = DrivenRun(train = 1, outcome = DrivenRun.Outcome.STOPPED, offset = 0, lateness = 0, overspeed = 0, usedEmergency = false, assisted = false)
        val (after, settlement) = ManualDriveSettlement.settle(world, run)
        assertEquals(before, GameWorldCodableEngine.encodeToJson(world))
        assertEquals((world.driving?.runs ?: 0) + 1, after.driving!!.runs)
        assertEquals(settlement.record, after.driving)
        assertEquals(settlement.bonus, after.economy.balance - world.economy.balance)
        // What it writes is a save the game takes back.
        val saved = GameWorldCodableEngine.encodeToJson(after)
        assertEquals(saved, GameWorldCodableEngine.encodeToJson(GameWorldCodableEngine.decode(saved)))
        val refused = runCatching { ManualDriveSettlement.settle(world, run.copy(train = 99_999)) }.exceptionOrNull()
        assertTrue("$refused", refused is RealLineHandover.Refused)
    }
}
