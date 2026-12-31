package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What [ManualDriveController] asks of the running game. */
internal interface ManualDrivePort {
    val frame: StateFlow<WorldFrame?>
    val followedTrain: StateFlow<TrainFollowState?>
    val speed: StateFlow<Speed>
    fun setSpeed(speed: Speed)

    /** Goes over to train [trainId]: it is the one [followedTrain] tells of a moment later. */
    fun follow(trainId: Long)

    /** Train [trainId] as GameCore has it now; `null` when there is no answer in time. */
    suspend fun look(trainId: Long, assists: Boolean, wantsRun: Boolean): ManualDriveLook?

    /** Where the way kept clear for [run] ends now; `null` when there is no answer in time, which is not a clear way. */
    suspend fun signal(run: ManualDriveTakeOver): ManualDriveSignal?

    /** Counts [run] in the game, once; `null` when there is no answer. */
    suspend fun settle(run: DrivenRun): ManualDriveSettleAnswer?

    /** The game as it is now, for its timetables; `null` when there is no answer in time. */
    suspend fun save(): ByteArray?

    /** Runs [work] away from the screen's thread. */
    suspend fun <T> away(work: suspend () -> T): T
}

/** Where the trip challenge's best results are kept: on the device, never in a save. */
internal interface ManualDriveChallengeStore {
    fun read(): String?
    fun write(text: String)
}

/**
 * Decision 2405: the followed train driven by hand on Android (`ManualDriveSession.swift`): waiting
 * for it to leave its stop, driving it to the next, and its marks there. The world's own train runs
 * on by its timetable and is not touched; the 3D map is shown [frames] and [followed], the world's
 * own with this one train stood where the player has driven it.
 *
 * Decision 2440: and several stops in a row for one grade, as iOS's `GameSession` leads through it
 * (`ManualDriveChallengeUIState.swift`): [challenge] is the screen it is on, [challengeHud] the figures
 * on the way.
 *
 * Everything here runs on the screen's thread. [step] is told every drawn frame, [scope] is the
 * screen's.
 */
internal class ManualDriveController(
    private val port: ManualDrivePort,
    private val scope: CoroutineScope,
    private val store: ManualDriveChallengeStore? = null,
) {
    /** The doors at a stop the player stopped at. */
    enum class Doors { NONE, CLOSED, OPEN }

    /** What the driving screen shows; a new one only when a figure of it changes. */
    data class State(
        val reading: Reading,
        /** The line driven, by its index; -1 for none. */
        val lineIndex: Int,
        /** The stop driven to, kept from the take-over: the world's train goes on to the one after. `null` for one with no name. */
        val stop: String?,
        /** The world's train while it is waited for; `null` once the player drives, and while theirs stands ahead of it. */
        val waitedFor: DriverHudFacts?,
        /** What the weather leaves of the rail's grip on this run. */
        val rail: ManualDriveEngine.Rail,
        val shift: DriveShiftSummary,
        val settlement: DrivenRunSettlement?,
        /** The run has ended and the game is still counting it. */
        val isSettling: Boolean,
        val canContinue: Boolean,
        /** Whether the train leaves again after the stop driven to. */
        val hasMoreStops: Boolean,
        val doors: Doors,
        val assists: Boolean,
        val isPaused: Boolean,
        /** Decision 2503: the driver's sides the doors open on at the stop it nears or stands at; none where the map has no platform to tell by. */
        val doorSides: TrainDoorSides = TrainDoorSides.NONE,
    )

    private class Driving(val run: ManualDriveTakeOver, val drive: ManualDriveEngine.Drive) {
        /** Driven in whole steps, and drawn between them (decision 2383). */
        val head: Double get() = run.track.origin + (drive.distance + drive.speed * drive.pendingSeconds) * ManualDriveTrack.UNITS
    }

    /** Which run of the world's train it is on, as the screen can tell: another next station, or a stop between, is another. */
    private data class Sign(val lineIndex: Int, val nextStation: Int)

    /** What GameCore was asked of the train, and at which game second. */
    private data class Look(val second: Long, val sign: Sign, val wantsRun: Boolean)

    /** [lineIndex]: `null` until the game follows the train. */
    private class Run(val trainId: Long, var lineIndex: Int?, var assists: Boolean) {
        var shift = DriveShiftSummary()

        /** The trip this run is a leg of; `null` for a stop at a time. */
        var challenge: RunChallengeSession? = null

        /** On a trip: the station the world's train was last seen standing at, and the game second it is to leave there. */
        var stoodAt: Int? = null
        var leavesAt: Long? = null

        /** How long the game has been asked to follow the train, seconds, and how often it did not say what the train is doing. */
        var awaited = 0.0
        var unanswered = 0
        var driving: Driving? = null

        /** Where an early arrival stands until the world's train leaves too. */
        var held: Driving? = null

        /** The world's train as last looked at, while it is waited for. */
        var hud: DriverHudFacts? = null

        /** The run that is not to be taken over: the one driven last, still on. */
        var passed: Sign? = null

        /** Whether the train leaves again after its stop; `null` until its timetable is read. */
        var hasMoreStops: Boolean? = null

        /** The departure of the run driven last. */
        var driven: Long? = null
        var stop: String? = null
        var settlement: DrivenRunSettlement? = null
        var isSettling = false
        var isSettled = false
        var doors = Doors.NONE

        /** The game seconds the timetable was last read at, and the signal ahead. */
        var readAt: Long? = null
        var signalAt = 0L
        var looked: Look? = null

        /** Looks at the train and the signal; and the timetable, which is let go on when the run ends. */
        var job: Job? = null
        var reading: Job? = null

        fun cancel() {
            job?.cancel()
            reading?.cancel()
        }
    }

    /** Where [doorSides] are asked for; the same place is worked out once. */
    private data class DoorPlace(val run: ManualDriveTakeOver?, val head: Double, val cars: List<ManualDriveDoorSides.Car>?)

    private var platforms: List<PlatformGuideGeometry> = emptyList()
    private var doorPlace: DoorPlace? = null
    private var doorSides = TrainDoorSides.NONE

    private var run: Run? = null
    private var stepped: Long? = null
    private val _state = MutableStateFlow<State?>(null)

    /** `null` while nothing is driven. */
    val state: StateFlow<State?> = _state
    private val _frames = MutableStateFlow(port.frame.value)
    val frames: StateFlow<WorldFrame?> = _frames
    private val _followed = MutableStateFlow(port.followedTrain.value)
    val followed: StateFlow<TrainFollowState?> = _followed

    private val _challenge = MutableStateFlow<ManualDriveChallengeUIState?>(null)

    /** `null` while there is no trip challenge. */
    val challenge: StateFlow<ManualDriveChallengeUIState?> = _challenge
    private val _challengeHud = MutableStateFlow<ManualDriveChallengeHud?>(null)
    val challengeHud: StateFlow<ManualDriveChallengeHud?> = _challengeHud
    private var offersJob: Job? = null

    /** Whether the followed train can be driven by hand, as GameCore says. */
    fun canDrive(followed: TrainFollowState?): Boolean = followed?.canDriveByHand == true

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

    /** Gives the handle back: the map shows the world's own train again. A trip challenge goes with it. */
    fun end() {
        dropChallenge()
        letGo()
    }

    /** The player goes over to train [trainId]: another one's handle is given back. */
    fun goingOver(trainId: Long?) {
        if (run != null && run?.trainId != trainId) end()
    }

    private fun letGo() {
        run?.cancel()
        run = null
        stepped = null
        _state.value = null
        _frames.value = port.frame.value
        _followed.value = port.followedTrain.value
    }

    /** On to the next stop with the same settings; the doors shut first. */
    fun goOn() {
        if (_state.value?.canContinue == true && _challenge.value == null) driveOn()
    }

    private fun driveOn() {
        val before = run ?: return
        before.cancel()
        begin(before.next().apply { shift = before.shift })
    }

    /** This train's next run, the player's train standing where it is until then. */
    private fun Run.next(): Run = Run(trainId, lineIndex, assists).also {
        it.driven = driven
        it.passed = passed
        it.hasMoreStops = hasMoreStops
        it.held = driving
    }

    /** A new shift, from this train's next departure. */
    fun driveAgain() {
        val before = run ?: return
        if (before.driving?.drive?.isOver != true || before.isSettling || before.hasMoreStops == false || _challenge.value != null) return
        before.cancel()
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

    /** Decision 2503: the platforms on the land the 3D map now draws ([ManualDriveDoorSides.guides]). */
    fun setPlatforms(guides: List<PlatformGuideGeometry>) {
        if (guides == platforms) return
        platforms = guides
        doorPlace = null
        doorSides = TrainDoorSides.NONE
        publish()
    }

    /**
     * Decision 2503, as `GameSession.readManualDriveDoorSides`: at the stopping point near it, where the player stopped,
     * and where the world's train stands before its run; none on the way, and for a run that ended without stopping.
     */
    private fun doorSides(run: Run): TrainDoorSides {
        val driving = run.driving
        val place = when {
            driving == null -> run.held?.let { DoorPlace(it.run, it.head, null) } ?: standing(run)
            !driving.drive.isOver ->
                if (driving.drive.remaining > ManualDriveDoorSides.APPROACH_METRES) null
                else DoorPlace(driving.run, driving.run.track.origin + driving.run.stopMetres * ManualDriveTrack.UNITS, null)
            driving.drive.result?.outcome == Outcome.STOPPED -> DoorPlace(driving.run, driving.head, null)
            else -> null
        }
        if (place == doorPlace) return doorSides
        doorPlace = place
        doorSides = if (place == null || platforms.isEmpty()) TrainDoorSides.NONE
        else ManualDriveDoorSides.sides(place.cars ?: place.run?.carsAt(place.head).orEmpty(), platforms)
        return doorSides
    }

    /** The world's own train at its stop; `null` while it runs, and before its cars are told. */
    private fun standing(run: Run): DoorPlace? {
        if (port.followedTrain.value?.let { it.trainId == run.trainId && !isRunning(it) } != true) return null
        return port.frame.value?.carPoses?.posesFor(run.trainId)?.let { DoorPlace(null, 0.0, it.map(ManualDriveDoorSides.Car::of)) }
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
        val passed = if (nanos == null) 0.0 else stepped?.let { ((nanos - it) / 1e9).coerceIn(0.0, LONGEST_STEP) } ?: 0.0
        if (nanos != null) stepped = nanos
        if (run.lineIndex == null) {
            if (followed?.trainId != run.trainId) {
                // The game goes over to the trip's train.
                run.awaited += passed
                return if (run.awaited > FOLLOW_SECONDS) handBack() else publish()
            }
            join(run, followed)
        }
        // Gone from the track, another line's, or no longer the one followed: the handle goes back.
        if (followed == null || followed.trainId != run.trainId || followed.lineIndex != run.lineIndex) return handBack()
        if (port.speed.value.tenthsPerTick > Speed.X1.tenthsPerTick) port.setSpeed(Speed.X1)
        val driving = run.driving
        if (driving == null) {
            waitFor(run, followed)
        } else if (port.speed.value != Speed.PAUSED && !driving.drive.isOver) {
            readSignal(run, driving)
            run.challenge?.advance(passed) ?: driving.drive.advance(passed)
            driving.drive.result?.let { arrived(run, driving, it) }
        }
        if (this.run === run) publish()
    }

    private fun join(run: Run, followed: TrainFollowState) {
        run.lineIndex = followed.lineIndex
        if (!isRunning(followed) && run.leavesAt != null) run.stoodAt = followed.currentStationIndex
    }

    private fun isRunning(followed: TrainFollowState): Boolean = followed.isTravelling && !followed.isWaitingAtStation

    private fun waitFor(run: Run, followed: TrainFollowState) {
        // Nothing goes on under a trip's card.
        if (_challenge.value?.card != null) return
        val now = port.frame.value?.seconds ?: return
        val isRunning = isRunning(followed)
        if (!isRunning) {
            // Standing at a stop: whatever it runs next is new.
            run.held = null
            run.passed = null
            if (run.challenge != null) {
                // Another stop than the one driven to last: one was missed, or the trip is over.
                if (run.stoodAt != followed.currentStationIndex) readTimetable(run, followed.currentStationIndex, now)
            } else if (run.hasMoreStops == false) {
                return end()
            } else if (run.hasMoreStops == null && run.driven != null) {
                readTimetable(run, followed.currentStationIndex, now)
            }
        }
        val sign = Sign(followed.lineIndex, followed.nextStationIndex)
        if (sign != run.passed) run.held = null
        // Once a game second, and at once when it leaves its stop.
        val look = Look(now, sign, wantsRun = isRunning && sign != run.passed)
        if (look == run.looked || run.job?.isActive == true) return
        run.looked = look
        look(run, sign, look.wantsRun)
    }

    /** Once a game second: how the train does, and its run as soon as it can be taken over. */
    private fun look(run: Run, sign: Sign, wantsRun: Boolean) {
        run.job = scope.launch {
            val look = port.look(run.trainId, run.assists, wantsRun)
            if (!isWaiting(run)) return@launch
            // No answer is asked for again a little later, and in the end the handle goes back.
            run.unanswered = if (look == null) run.unanswered + 1 else 0
            if (look == null) return@launch if (run.unanswered >= MOST_UNANSWERED) handBack() else Unit
            run.hud = look.hud
            val trip = run.challenge
            if (!look.canDrive) return@launch if (trip != null) takenBack(run, trip) else end()
            // Standing, too near its stop, or with no departure to tell the run by: looked at again.
            val found = look.run ?: return@launch
            val departure = found.departureSecond ?: return@launch
            val driven = run.driven
            if (driven != null && departure <= driven) {
                // The run driven last, still on: the next is waited for.
                run.passed = sign
                return@launch
            }
            if (trip != null && !isNext(run, trip, found, look.hud, sign)) return@launch
            val start = port.away(found::start)
            if (!isWaiting(run)) return@launch
            if (start is ManualDriveTakeOver.Start.Taken) take(run, found, start.drive, departure, sign, look.hud)
        }
    }

    /** Whether [run] is still the one waited with, and nothing covers it: an answer may come late. */
    private fun isWaiting(run: Run): Boolean = this.run === run && run.driving == null && _challenge.value?.card == null

    private fun take(run: Run, found: ManualDriveTakeOver, drive: ManualDriveEngine.Drive, departure: Long, sign: Sign, hud: DriverHudFacts?) {
        // The player may have changed it since it was asked.
        if (drive.assists != run.assists) drive.setAssist(run.assists)
        run.held = null
        run.hud = null
        run.challenge?.depart(drive)
        run.driving = Driving(found, drive)
        run.driven = departure
        run.passed = sign
        run.stop = hud?.takeIf { it.place == DriverHudFacts.Place.NEXT }?.stationName?.takeIf(String::isNotBlank)
        run.signalAt = found.atSecond
        // Where the world's train stands next, and when it is to leave again.
        run.stoodAt = sign.nextStation
        run.leavesAt = null
        run.hasMoreStops = null
        run.reading?.cancel()
        run.reading = scope.launch {
            val train = readTrain(run) ?: return@launch
            if (this@ManualDriveController.run !== run) return@launch
            run.hasMoreStops = ManualDriveTimetable.goesOnFrom(train, found.stop)
            run.leavesAt = ManualDriveTimetable.leaves(train, found.stop, found.cycle)
            publish()
        }
        relayNow()
        publish()
    }

    /**
     * Whether [found] is the run to [trip]'s next call. When GameCore's stop, trip and station are not that call's,
     * the timetable tells which calls the world's train has been to meanwhile.
     */
    private suspend fun isNext(run: Run, trip: RunChallengeSession, found: ManualDriveTakeOver, hud: DriverHudFacts?, sign: Sign): Boolean {
        fun isIt() = trip.next?.let { it.stop == found.stop && it.cycle == found.cycle && (hud?.stationId ?: it.station.rawValue) == it.station.rawValue } == true
        if (isIt()) return true
        val save = port.save() ?: return false
        val train = port.away { ManualDriveTimetable.trainOf(save, run.trainId) }
        if (!isWaiting(run) || run.challenge !== trip) return false
        val isOnItsWay = trip.catchUp(train, hasLine = (run.lineIndex ?: -1) >= 0)
        // Reading took a while: the run is looked at again, as it is by now.
        if (trip.end != null) finishChallenge(run, trip) else if (isOnItsWay) run.looked = null else run.passed = sign
        return false
    }

    private suspend fun readTrain(run: Run): Train? {
        val save = port.save() ?: return null
        return port.away { ManualDriveTimetable.trainOf(save, run.trainId) }
    }

    /** The world's train stands at station [stationIndex]: whether and when it leaves, and which calls of a trip it has missed. */
    private fun readTimetable(run: Run, stationIndex: Int, now: Long) {
        val last = run.readAt
        if (run.reading?.isActive == true || (last != null && now - last in 0 until READ_SECONDS)) return
        run.readAt = now
        run.leavesAt = null
        run.reading = scope.launch {
            // No answer is asked for again a little later.
            val save = port.save() ?: return@launch
            val train = port.away { ManualDriveTimetable.trainOf(save, run.trainId) }
            if (!isWaiting(run)) return@launch
            val stands = train?.execution
            run.stoodAt = stationIndex
            run.leavesAt = stands?.let { ManualDriveTimetable.leaves(train, it.stop, it.cycle) }
            run.hasMoreStops = stands != null && ManualDriveTimetable.goesOnFrom(train, stands.stop)
            val trip = run.challenge ?: return@launch publish()
            trip.catchUp(train, hasLine = (run.lineIndex ?: -1) >= 0)
            if (trip.end != null) finishChallenge(run, trip) else publish()
        }
    }

    /** The world's train runs to no stop any more: its calls left are missed, or it is no longer there to drive. */
    private suspend fun takenBack(run: Run, trip: RunChallengeSession) {
        val train = readTrain(run)
        if (this.run !== run || run.challenge !== trip) return
        trip.catchUp(train, hasLine = (run.lineIndex ?: -1) >= 0)
        if (trip.end == RunChallengeSession.End.COMPLETED) finishChallenge(run, trip) else handBack()
    }

    /** Where the way kept clear ends, asked again once the game has gone on a second (`ManualDriveRun.signalRead`). */
    private fun readSignal(run: Run, driving: Driving) {
        val now = port.frame.value?.seconds ?: return
        if (now == run.signalAt || run.job?.isActive == true) return
        run.signalAt = now
        run.job = scope.launch {
            // No answer leaves the signal as it was: only GameCore says that the way is clear.
            val signal = port.signal(driving.run) ?: return@launch
            if (this@ManualDriveController.run === run && run.driving === driving) driving.drive.setSignal(signal.clearEnd)
        }
    }

    private fun arrived(run: Run, driving: Driving, result: ManualDriveEngine.Result) {
        if (run.isSettled) return
        run.isSettled = true
        run.isSettling = true
        if (result.outcome == Outcome.STOPPED) run.doors = Doors.CLOSED
        val driven = result.run(run.trainId)
        run.shift = run.shift.recording(driven, DriveShiftSummaryEngine.LegKey(run.trainId, run.shift.legCount + 1, run.driven ?: 0L))
        run.job?.cancel()
        val trip = run.challenge
        if (trip != null) {
            // On to the next stop by itself; after the last, the card.
            if (trip.end == null) begin(run.next().apply { goesOnFrom(run, trip) }) else finishChallenge(run, trip)
        }
        // Told once, and whatever the player does next: a run the game refuses keeps its marks and earns nothing.
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            val settlement = (port.settle(driven) as? ManualDriveSettleAnswer.Settled)?.settlement
            if (this@ManualDriveController.run !== run) return@launch
            run.settlement = settlement
            run.isSettling = false
            publish()
        }
        relayNow()
    }

    private fun Run.goesOnFrom(before: Run, trip: RunChallengeSession) {
        shift = before.shift
        challenge = trip
        stoodAt = before.stoodAt
        leavesAt = before.leavesAt
    }

    // The trip challenge

    /** Opens the list of trips, the game waiting meanwhile. Nothing while there is a challenge already. */
    fun openChallenges() {
        val followed = port.followedTrain.value ?: return
        if (_challenge.value != null || !canDrive(followed)) return
        val state = ManualDriveChallengeUIState(ManualDriveChallengeUIState.Stage.Choosing(emptyMap()), pausedFrom = pauseForChallenge(), isReading = true)
        _challenge.value = state
        readOffers(followed.trainId) { offers ->
            _challenge.value = _challenge.value?.copy(stage = ManualDriveChallengeUIState.Stage.Choosing(offers), isReading = false)
        }
    }

    private fun readOffers(trainId: Long, then: (Map<ManualDriveChallengeLength, List<ManualDriveChallengeOffer>>) -> Unit) {
        offersJob?.cancel()
        offersJob = scope.launch {
            val save = port.save()
            val records = ManualDriveChallengeRecords.read(store?.read())
            then(save?.let { port.away { ManualDriveChallengeOffers.read(it, trainId, records, ::takesOver) } }.orEmpty())
        }
    }

    /** Whether train [trainId]'s run could be taken over by hand now. */
    private suspend fun takesOver(trainId: Long): Boolean =
        port.look(trainId, assists = false, wantsRun = true)?.run?.start() is ManualDriveTakeOver.Start.Taken

    fun setChallengeLength(length: ManualDriveChallengeLength) {
        val state = _challenge.value ?: return
        if (state.stage is ManualDriveChallengeUIState.Stage.Choosing) _challenge.value = state.copy(length = length)
    }

    /** Closes the list with nothing chosen. */
    fun closeChallenges() {
        if (_challenge.value?.stage is ManualDriveChallengeUIState.Stage.Choosing) dropChallenge()
    }

    /** Starts [offer]'s trip, going over to its train. */
    fun startChallenge(offer: ManualDriveChallengeOffer, assists: Boolean) {
        val state = _challenge.value ?: return
        if (state.stage is ManualDriveChallengeUIState.Stage.Choosing) startChallenge(offer, state.length, assists)
    }

    private fun startChallenge(offer: ManualDriveChallengeOffer, length: ManualDriveChallengeLength, assists: Boolean) {
        val trip = RunChallengeSession.of(offer.train, offer.start.calls, offer.start.begins) ?: return
        letGo()
        if (port.followedTrain.value?.trainId != offer.train) port.follow(offer.train)
        _challenge.value = ManualDriveChallengeUIState(
            ManualDriveChallengeUIState.Stage.Running, length,
            trip = ManualDriveChallengeUIState.Trip(offer.trip, offer.line, offer.routeText, offer.stops),
        )
        begin(
            Run(offer.train, lineIndex = null, assists).apply {
                challenge = trip
                leavesAt = offer.start.leavesAt
            },
        )
    }

    /** The same train's next trip, as long as the one just driven; the list of trips when it has none. */
    fun repeatChallenge(assists: Boolean) {
        val state = _challenge.value ?: return
        if (state.card == null || state.isReading) return
        _challenge.value = state.copy(isReading = true)
        val show: (Map<ManualDriveChallengeLength, List<ManualDriveChallengeOffer>>) -> Unit = { offers ->
            val own = offers[state.length]?.firstOrNull { it.isFollowed }
            if (own != null) {
                startChallenge(own, state.length, assists)
            } else {
                _challenge.value = ManualDriveChallengeUIState(
                    ManualDriveChallengeUIState.Stage.Choosing(offers), state.length, pausedFrom = _challenge.value?.pausedFrom,
                )
            }
        }
        // A train taken off the track has no trip.
        val followed = port.followedTrain.value ?: return show(emptyMap())
        readOffers(followed.trainId, show)
    }

    /** The heading's button and the back key: gives the handle back, or, on a trip, asks first, and at its end brings the card up at once. */
    fun leave() {
        val state = _challenge.value
        when {
            state?.card != null -> showChallengeCard()
            state?.isRunning == true -> _challenge.value = state.copy(asksToGiveUp = true, pausedFrom = pauseForChallenge() ?: state.pausedFrom)
            else -> end()
        }
    }

    fun keepChallenge() {
        val state = _challenge.value ?: return
        if (!state.asksToGiveUp) return
        _challenge.value = state.copy(asksToGiveUp = false, pausedFrom = null)
        goOnAfter(state)
        publish()
    }

    /** The trip is given up; the train stays in the player's hands. The stops already made are shown. */
    fun giveUpChallenge() {
        val run = run ?: return
        val trip = run.challenge ?: return
        if (_challenge.value?.isRunning != true) return
        trip.abandon()
        finishChallenge(run, trip)
    }

    fun showChallengeCard() {
        val state = _challenge.value ?: return
        if (state.card == null || state.showsCard) return
        _challenge.value = state.copy(showsCard = true, pausedFrom = pauseForChallenge() ?: state.pausedFrom)
        publish()
    }

    /** From the card back to driving freely: on to the next stop, or on from where the trip was given up; the handle goes back when there is nowhere to go on to. */
    fun leaveChallengeCard() {
        if (_challenge.value?.card == null) return
        dropChallenge()
        val run = run ?: return
        val result = run.driving?.drive?.result ?: return publish()
        if (result.outcome == Outcome.STOPPED && run.hasMoreStops != false) driveOn() else end()
    }

    /** The timetable takes the train back: with stops made, their card. */
    private fun handBack() {
        val state = _challenge.value
        val trip = run?.challenge
        if (state?.card != null) {
            letGo()
            return showChallengeCard()
        }
        if (state?.isRunning != true || trip == null || trip.stops.isEmpty()) return end()
        trip.handBack()
        letGo()
        _challengeHud.value = null
        _challenge.value = finished(trip, state).copy(showsCard = true, pausedFrom = pauseForChallenge() ?: state.pausedFrom)
    }

    private fun finishChallenge(run: Run, trip: RunChallengeSession) {
        val state = _challenge.value ?: return
        if (!state.isRunning) return
        // Nothing driven, nothing to show.
        if (trip.stops.isEmpty()) {
            dropChallenge()
            return if (trip.end == RunChallengeSession.End.HANDED_BACK) end() else publish()
        }
        run.challenge = null
        _challengeHud.value = null
        _challenge.value = finished(trip, state)
        // Standing at the last stop, the train is looked at first.
        if (run.driving?.drive?.isOver != true) showChallengeCard()
        publish()
    }

    private fun finished(trip: RunChallengeSession, state: ManualDriveChallengeUIState): ManualDriveChallengeUIState {
        val scorecard = trip.scorecard
        val about = state.trip ?: ManualDriveChallengeUIState.Trip("", null, "", emptyList())
        val better = scorecard.grade?.let {
            ManualDriveChallengeRecords.read(store?.read()).noting(ManualDriveChallengeRecords.Best(it, scorecard.score), about.key)
        }
        if (better != null) store?.write(better.write())
        val card = ManualDriveChallengeCard.of(scorecard, about, trip.end ?: RunChallengeSession.End.HANDED_BACK, isBest = better != null)
        return state.copy(stage = ManualDriveChallengeUIState.Stage.Finished(card), asksToGiveUp = false, isReading = false)
    }

    /** Puts the challenge away; the drive itself goes on. */
    private fun dropChallenge() {
        val state = _challenge.value ?: return
        offersJob?.cancel()
        _challenge.value = null
        _challengeHud.value = null
        run?.challenge = null
        goOnAfter(state)
    }

    /** Pauses a running game for a sheet, and gives the speed it ran at; `null` when it stood already. */
    private fun pauseForChallenge(): Speed? {
        val speed = port.speed.value
        if (speed == Speed.PAUSED) return null
        port.setSpeed(Speed.PAUSED)
        return speed
    }

    private fun goOnAfter(state: ManualDriveChallengeUIState) {
        val speed = state.pausedFrom ?: return
        if (port.speed.value == Speed.PAUSED) port.setSpeed(speed)
    }

    private fun publishChallenge(run: Run) {
        val trip = run.challenge ?: return
        val state = _challenge.value ?: return
        val stands = run.driving == null && port.followedTrain.value?.let { it.trainId == run.trainId && !isRunning(it) } == true
        val now = port.frame.value?.seconds
        val leavesIn = run.leavesAt?.takeIf { stands && now != null }?.let { it - (now ?: 0L) }
        _challengeHud.value = ManualDriveChallengeHud.of(trip, state.trip?.stations.orEmpty(), leavesIn)
    }

    private fun publish() {
        val run = run ?: return
        publishChallenge(run)
        val driving = run.driving
        val result = driving?.drive?.result
        val hasMoreStops = run.hasMoreStops != false
        _state.value = State(
            reading = driving?.drive?.reading ?: Reading.WAITING,
            lineIndex = run.lineIndex ?: -1,
            stop = run.stop,
            waitedFor = run.hud.takeIf { driving == null && run.held == null },
            rail = driving?.run?.rail ?: ManualDriveEngine.Rail.DRY,
            shift = run.shift,
            settlement = run.settlement,
            isSettling = run.isSettling,
            canContinue = result?.outcome == Outcome.STOPPED && !run.isSettling && hasMoreStops,
            hasMoreStops = hasMoreStops,
            doors = run.doors,
            assists = run.assists,
            isPaused = port.speed.value == Speed.PAUSED,
            doorSides = doorSides(run),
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
        val leg = driving.run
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
        val head = driving.head.coerceIn(0.0, driving.run.track.length)
        val place = driving.run.track.at(head)
        val yaw = driving.run.track.yaw(head)
        return followed.copy(
            sceneX = driving.run.scene.x(place), sceneY = driving.run.scene.y(place), sceneZ = driving.run.scene.z(place),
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

        /** The game seconds between two readings of the timetable: each writes the whole game out. */
        const val READ_SECONDS = 2L

        /** The longest the game takes to go over to another train, seconds, and how often it may leave a reading unanswered. */
        const val FOLLOW_SECONDS = 5.0
        const val MOST_UNANSWERED = 3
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
internal class SessionManualDrivePort(private val session: GameSession, private val onFollow: (Long) -> Unit) : ManualDrivePort {
    override val frame: StateFlow<WorldFrame?> get() = session.frame
    override val followedTrain: StateFlow<TrainFollowState?> get() = session.followedTrain
    override val speed: StateFlow<Speed> get() = session.speed
    override fun setSpeed(speed: Speed) = session.setSpeed(speed)
    override fun follow(trainId: Long) = onFollow(trainId)
    override suspend fun look(trainId: Long, assists: Boolean, wantsRun: Boolean): ManualDriveLook? =
        session.lookAtDrivenTrain(trainId, assists, wantsRun)
    override suspend fun signal(run: ManualDriveTakeOver): ManualDriveSignal? = session.signalAhead(run)
    override suspend fun settle(run: DrivenRun): ManualDriveSettleAnswer? = session.settleDrivenRun(run)
    override suspend fun save(): ByteArray? = session.saveForTimetables()
    override suspend fun <T> away(work: suspend () -> T): T = withContext(Dispatchers.Default) { work() }
}
