package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What a save told of the followed train, and where GameCore drew it at that moment. */
internal class ManualDriveSnapshot(val save: ByteArray, val sceneX: Double, val sceneZ: Double)

/** What [ManualDriveController] asks of the running game. */
internal interface ManualDrivePort {
    val frame: StateFlow<WorldFrame?>
    val followedTrain: StateFlow<TrainFollowState?>
    val speed: StateFlow<Speed>
    fun setSpeed(speed: Speed)

    /** The game as it is now, for a look at train [trainId]; `null` when there is none. */
    suspend fun snapshot(trainId: Long): ManualDriveSnapshot?

    /** Counts [run] in the game; `null` when the game does not take it. */
    suspend fun settle(run: DrivenRun): DrivenRunSettlement?

    /** Runs [work] away from the screen's thread. */
    suspend fun <T> away(work: () -> T): T
}

/**
 * Decision 2405: the followed train driven by hand on Android (`ManualDriveSession.swift`): waiting
 * for it to leave its stop, driving it to the next, and its marks there. The world's own train runs
 * on by its timetable and is not touched; the 3D map is shown [frames] and [followed], the world's
 * own with this one train stood where the player has driven it.
 *
 * Everything here runs on the screen's thread. [step] is told every drawn frame, [scope] is the
 * screen's.
 */
internal class ManualDriveController(private val port: ManualDrivePort, private val scope: CoroutineScope) {
    /** The doors at a stop the player stopped at. */
    enum class Doors { NONE, CLOSED, OPEN }

    /** What the driving screen shows; a new one only when a figure of it changes. */
    data class State(
        val reading: Reading,
        /** The line driven, by its index, and the station driven to; -1 for none. */
        val lineIndex: Int,
        val stationIndex: Int,
        val shift: ManualDriveShift,
        val settlement: DrivenRunSettlement?,
        /** The run has ended and the game is still counting it. */
        val isSettling: Boolean,
        val canContinue: Boolean,
        /** Whether the train leaves again after the stop driven to. */
        val hasMoreStops: Boolean,
        val doors: Doors,
        val assists: Boolean,
        val isPaused: Boolean,
    )

    private class Driving(val leg: ManualDriveLeg, val drive: ManualDriveEngine.Drive, val origin: Double) {
        /** Driven in whole steps, and drawn between them (decision 2383). */
        val head: Double get() = origin + (drive.distance + drive.speed * drive.pendingSeconds) * ManualDriveTrack.UNITS
    }

    /** Which run of the world's train it is on, as the screen can tell: another next station, or a stop between, is another. */
    private data class Sign(val lineIndex: Int, val nextStation: Int)

    private class Run(val trainId: Long, val lineIndex: Int, var assists: Boolean) {
        var shift = ManualDriveShift()
        var driving: Driving? = null

        /** Where an early arrival stands until the world's train leaves too. */
        var held: Driving? = null

        /** Read and not yet taken over. */
        var leg: ManualDriveLeg? = null

        /** The run read last, or found too near its stop: not read again. */
        var read: Sign? = null
        var hasMoreStops = true

        /** The departure of the run driven last. */
        var driven: Long? = null
        var stationIndex = -1
        var settlement: DrivenRunSettlement? = null
        var isSettling = false
        var isSettled = false
        var doors = Doors.NONE

        /** The game seconds the world was last read at, a take-over last tried, and the signal ahead last looked at. */
        var readAt: Long? = null
        var triedAt: Long? = null
        var signalAt = 0L
        var job: Job? = null
    }

    private var run: Run? = null
    private var stepped: Long? = null
    private val _state = MutableStateFlow<State?>(null)

    /** `null` while nothing is driven. */
    val state: StateFlow<State?> = _state
    private val _frames = MutableStateFlow(port.frame.value)
    val frames: StateFlow<WorldFrame?> = _frames
    private val _followed = MutableStateFlow(port.followedTrain.value)
    val followed: StateFlow<TrainFollowState?> = _followed

    /** Whether the followed train runs to a timetable, so that there is a stop to drive to. */
    fun canDrive(followed: TrainFollowState?): Boolean =
        followed != null && followed.latenessSeconds >= 0

    /** Passes the world's frames on to the map, until it is cancelled. */
    suspend fun relayFrames(): Nothing = port.frame.collect { frame -> _frames.value = frame?.let(::placed) }

    suspend fun relayFollowed(): Nothing = port.followedTrain.collect { followed -> _followed.value = followed?.let(::placed) }

    /** Takes the followed train's handle: from now, or from when it leaves its stop. The game runs at 1× for it. */
    fun start(assists: Boolean) {
        val followed = port.followedTrain.value ?: return
        if (run != null || !canDrive(followed)) return
        begin(Run(followed.trainId, followed.lineIndex, assists))
    }

    private fun begin(next: Run) {
        run = next
        stepped = null
        if (port.speed.value != Speed.X1) port.setSpeed(Speed.X1)
        step(null)
    }

    /** Gives the handle back: the map shows the world's own train again. */
    fun end() {
        run?.job?.cancel()
        run = null
        stepped = null
        _state.value = null
        _frames.value = port.frame.value
        _followed.value = port.followedTrain.value
    }

    /** On to the next stop with the same settings; the doors shut first. */
    fun goOn() {
        val before = run ?: return
        if (_state.value?.canContinue != true) return
        before.job?.cancel()
        begin(before.next().apply { shift = before.shift })
    }

    /** This train's next run, the player's train standing where it is until then. */
    private fun Run.next(): Run = Run(trainId, lineIndex, assists).also {
        it.driven = driven
        it.read = read
        it.hasMoreStops = hasMoreStops
        it.held = driving
    }

    /** A new shift, from this train's next departure. */
    fun driveAgain() {
        val before = run ?: return
        if (before.driving?.drive?.isOver != true || before.isSettling || !before.hasMoreStops) return
        before.job?.cancel()
        begin(before.next())
    }

    fun setNotch(notch: Notch) {
        run?.driving?.drive?.set(notch) ?: return
        publish()
    }

    fun moveNotch(towardsPower: Boolean) {
        val notch = run?.driving?.drive?.notch ?: return
        // A step never goes into the emergency brake: that has its own key.
        if (!towardsPower && notch <= Notch.FULL_BRAKE) return
        setNotch(if (towardsPower) notch.raised else notch.lowered)
    }

    fun setAssist(on: Boolean) {
        val run = run ?: return
        run.assists = on
        run.driving?.drive?.setAssist(on)
        publish()
    }

    fun setPaused(paused: Boolean) {
        if (run == null) return
        port.setSpeed(if (paused) Speed.PAUSED else Speed.X1)
        publish()
    }

    /** Opens or shuts the doors, at a stop the train was brought to a stand at and nowhere else. */
    fun setDoors(open: Boolean) {
        val run = run ?: return
        if (run.doors == Doors.NONE) return
        run.doors = if (open) Doors.OPEN else Doors.CLOSED
        publish()
        relayNow()
    }

    /** Steps the run to [nanos] on the screen's clock; `null` for no time passing. */
    fun step(nanos: Long?) {
        val run = run ?: return
        val followed = port.followedTrain.value
        // Gone from the track, another line's, or no longer the one followed: the handle goes back.
        if (followed == null || followed.trainId != run.trainId || followed.lineIndex != run.lineIndex) return end()
        if (port.speed.value.tenthsPerTick > Speed.X1.tenthsPerTick) port.setSpeed(Speed.X1)
        val passed = if (nanos == null) 0.0 else stepped?.let { ((nanos - it) / 1e9).coerceIn(0.0, LONGEST_STEP) } ?: 0.0
        if (nanos != null) stepped = nanos
        val driving = run.driving
        if (driving == null) {
            waitFor(run, followed)
        } else if (port.speed.value != Speed.PAUSED && !driving.drive.isOver) {
            readSignal(run, driving)
            driving.drive.advance(passed)
            driving.drive.result?.let { arrived(run, driving, it) }
        }
        if (this.run === run) publish()
    }

    private fun waitFor(run: Run, followed: TrainFollowState) {
        val now = port.frame.value?.seconds ?: return
        val isRunning = followed.isTravelling && !followed.isWaitingAtStation
        if (!isRunning) {
            // Standing at a stop: whatever it runs next is new.
            run.held = null
            run.leg = null
            run.read = null
            if (!run.hasMoreStops) end()
            return
        }
        val sign = Sign(followed.lineIndex, followed.nextStationIndex)
        if (sign != run.read) {
            run.held = null
            run.leg = null
            val last = run.readAt
            if (last == null || now - last !in 0 until READ_SECONDS) read(run, sign, now)
            return
        }
        val leg = run.leg ?: return
        if (now == run.triedAt) return
        run.triedAt = now
        if (!isWhere(leg, followed, now)) {
            // Held at a signal, or sent another way, since it was read.
            run.leg = null
            run.read = null
            return
        }
        when (val taken = leg.takeOver(now, assists = run.assists, protects = true)) {
            is ManualDriveLeg.TakeOver.Taken -> {
                run.leg = null
                run.held = null
                run.driving = Driving(leg, taken.drive, taken.origin)
                run.driven = leg.departure
                run.stationIndex = followed.nextStationIndex
                run.signalAt = now
                relayNow()
            }
            ManualDriveLeg.TakeOver.TooNear -> run.leg = null
            ManualDriveLeg.TakeOver.TooFast -> Unit
        }
    }

    /** Whether the world's train is on the leg's track about where its timetable has it at [now]. */
    private fun isWhere(leg: ManualDriveLeg, followed: TrainFollowState, now: Long): Boolean {
        val x = followed.sceneX * ManualDriveTrack.UNITS + leg.scene.originX
        val y = followed.sceneZ * ManualDriveTrack.UNITS + leg.scene.originY
        val along = leg.track.nearest(x, y) ?: return false
        // The frame and the followed train may be a second of the game apart.
        val reach = (ManualDriveTrack.ON_TRACK_METRES + followed.speedKmh / 3.6 * 1.5) * ManualDriveTrack.UNITS
        return along in leg.along(now) - reach..leg.along(now) + reach
    }

    private fun read(run: Run, sign: Sign, now: Long) {
        if (run.job?.isActive == true) return
        run.readAt = now
        run.job = scope.launch {
            val shot = port.snapshot(run.trainId)
            val reading = shot?.let { port.away { ManualDriveReading.of(it.save, run.trainId, it.sceneX, it.sceneZ) } }
            if (this@ManualDriveController.run !== run) return@launch
            if (reading == null) return@launch end()
            run.hasMoreStops = reading.hasMoreStops
            val leg = reading.leg ?: return@launch
            run.read = sign
            run.triedAt = null
            // The run driven last, still on: the next is waited for.
            if (leg.departure != run.driven) run.leg = leg
        }
    }

    /** A signal ahead at danger is looked at again every few seconds, until the way is clear to the stop. */
    private fun readSignal(run: Run, driving: Driving) {
        val now = port.frame.value?.seconds ?: return
        if (driving.drive.signal == null || now - run.signalAt < SIGNAL_SECONDS || run.job?.isActive == true) return
        run.signalAt = now
        run.job = scope.launch {
            val shot = port.snapshot(run.trainId) ?: return@launch
            val end = port.away { ManualDriveReading.trainOf(shot.save, run.trainId)?.let(driving.leg::clearEnd) }
            if (this@ManualDriveController.run !== run || run.driving !== driving) return@launch
            driving.drive.setSignal(end?.let { it - (driving.origin - driving.leg.track.origin) / ManualDriveTrack.UNITS })
        }
    }

    private fun arrived(run: Run, driving: Driving, result: ManualDriveEngine.Result) {
        if (run.isSettled) return
        run.isSettled = true
        run.isSettling = true
        if (result.outcome == Outcome.STOPPED) run.doors = Doors.CLOSED
        val driven = result.run(run.trainId)
        run.shift = run.shift.recording(driven, driving.leg.departure)
        run.job?.cancel()
        // Told once: a run the game refuses keeps its marks and earns nothing.
        run.job = scope.launch {
            val settlement = port.settle(driven)
            if (this@ManualDriveController.run !== run) return@launch
            run.settlement = settlement
            run.isSettling = false
            publish()
        }
        relayNow()
    }

    private fun publish() {
        val run = run ?: return
        val result = run.driving?.drive?.result
        _state.value = State(
            reading = run.driving?.drive?.reading ?: Reading.WAITING,
            lineIndex = run.lineIndex,
            stationIndex = run.stationIndex,
            shift = run.shift,
            settlement = run.settlement,
            isSettling = run.isSettling,
            canContinue = result?.outcome == Outcome.STOPPED && !run.isSettling && run.hasMoreStops,
            hasMoreStops = run.hasMoreStops,
            doors = run.doors,
            assists = run.assists,
            isPaused = port.speed.value == Speed.PAUSED,
        )
    }

    private fun relayNow() {
        _frames.value = port.frame.value?.let(::placed)
        _followed.value = port.followedTrain.value?.let(::placed)
    }

    /** [frame] with the driven train stood where the player has it; [frame] itself while none is. */
    private fun placed(frame: WorldFrame): WorldFrame {
        val run = run ?: return frame
        val driving = run.driving ?: run.held ?: return frame
        val row = trainIndexOf(frame.trains3d, frame.train3dCount, run.trainId)
        if (row < 0) return frame
        val leg = driving.leg
        val head = driving.head.coerceIn(0.0, leg.track.length)
        val place = leg.track.at(head)
        val base = row * GameCoreNative.TRAIN_3D_STRIDE
        val trains = frame.trains3d.copyOf()
        trains[base + 1] = leg.scene.x(place).toFloat()
        trains[base + 2] = leg.scene.y(place).toFloat()
        trains[base + 3] = leg.scene.z(place).toFloat()
        trains[base + 4] = leg.track.yaw(head).toFloat()
        trains[base + 5] = stateBits(trains[base + 5].toInt()).toFloat()
        return frame.with(trains, frame.carPoses?.let { poses ->
            poses.posesFor(run.trainId)?.let { poses.replacing(run.trainId, leg.stand(it, head)) } ?: poses
        })
    }

    private fun placed(followed: TrainFollowState): TrainFollowState {
        val run = run ?: return followed
        val driving = run.driving ?: run.held ?: return followed
        if (followed.trainId != run.trainId) return followed
        val head = driving.head.coerceIn(0.0, driving.leg.track.length)
        val place = driving.leg.track.at(head)
        val yaw = driving.leg.track.yaw(head)
        return followed.copy(
            sceneX = driving.leg.scene.x(place), sceneY = driving.leg.scene.y(place), sceneZ = driving.leg.scene.z(place),
            yawRadians = yaw, bearingDegrees = (Math.toDegrees(yaw) + 450.0) % 360.0,
            speedKmh = if (driving.drive.isOver) 0.0 else driving.drive.speedKMH,
            state = stateBits(followed.state),
        )
    }

    /** Bit 1, on its way: clear only with the doors open at a stop. */
    private fun stateBits(state: Int): Int = if (run?.doors == Doors.OPEN) state and 1.inv() else state or 1

    private companion object {
        /** The longest a drawn frame counts for, seconds. */
        const val LONGEST_STEP = 0.25

        /** The game seconds between two looks at a signal ahead: each writes the whole game out. */
        const val SIGNAL_SECONDS = 3L

        /** And between two readings of the train waited for. */
        const val READ_SECONDS = 2L
    }
}

/** The same moment with other trains on the 3D map. */
internal fun WorldFrame.with(trains3d: FloatArray, carPoses: CarPoseFrame?): WorldFrame = WorldFrame(
    seconds = seconds,
    timeOfDaySeconds = timeOfDaySeconds,
    lighting3d = lighting3d,
    tenthsPerTick = tenthsPerTick,
    trainCount = trainCount,
    trains = trains,
    train3dCount = train3dCount,
    trains3d = trains3d,
    advanceNanos = advanceNanos,
    readNanos = readNanos,
    carPoses = carPoses,
    rains = rains,
)

/** The running game, for [ManualDriveController]. */
internal class SessionManualDrivePort(private val session: GameSession) : ManualDrivePort {
    override val frame: StateFlow<WorldFrame?> get() = session.frame
    override val followedTrain: StateFlow<TrainFollowState?> get() = session.followedTrain
    override val speed: StateFlow<Speed> get() = session.speed
    override fun setSpeed(speed: Speed) = session.setSpeed(speed)
    override suspend fun snapshot(trainId: Long): ManualDriveSnapshot? = session.manualDriveSnapshot(trainId)
    override suspend fun settle(run: DrivenRun): DrivenRunSettlement? = session.settleDrivenRun(run)
    override suspend fun <T> away(work: () -> T): T = withContext(Dispatchers.Default) { work() }
}

/** Decision 2405: counts a run driven by hand in the world GameCore holds (`GameWorld.settleDrivenRun(_:)`). */
internal object ManualDriveSettlement {
    /** The world with [run] settled in it, or a [RealLineHandover.Refused]. */
    fun settle(world: GameWorldEngine.GameWorld, run: DrivenRun): Pair<GameWorldEngine.GameWorld, DrivenRunSettlement> {
        val id = TrainID(run.train)
        val train = GameWorldEngine.train(world, id)?.let {
            DrivenRunTrain(
                isPlaced = it.position != null, runsService = it.execution != null,
                hasLine = GameWorldEngine.assignedLine(world, id) != null,
                riders = world.riders.firstOrNull { riders -> riders.train == run.train }?.count ?: 0,
            )
        }
        val keepsAccounts = world.accounts.mode == EconomyMode.MANAGEMENT
        val outcome = DrivenRunEngine.settle(run, train, world.driving, world.clock.now, keepsAccounts)
        if (outcome !is DrivenRunOutcome.Settled) throw RealLineHandover.Refused()
        val after = world.deepCopy()
        after.driving = outcome.settlement.record
        outcome.row?.let { row ->
            val entry = LedgerEntry(
                kind = LedgerEntry.Kind.DRIVEN_RUN, time = row.time, amount = row.amount,
                breakdown = listOf(LedgerLine(LedgerItem.DRIVING_BONUS, row.amount)),
            )
            after.economy = after.economy.settled(row.amount)
            after.accounts = after.accounts.recording(entry, row.day)
        }
        return after to outcome.settlement
    }
}
