package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Drive
import kotlin.math.abs

/*
 * Decision 2440: a whole trip driven by hand, stop after stop, and what it came to: a 1:1 port of
 * `ManualDriveRunChallenge.swift` (decision 1885). Each stop is marked by the world's own rules
 * ([DrivenRun.marks]); this counts what they do not (ATS-P stepping in, wheels that spin or slide,
 * hard braking) and gives the trip one grade. Change iOS first (tests lock the Swift source).
 *
 * It only ever reads the world, and says nothing in words. Android reads the world out of a save and
 * away from the screen's thread, so what `RunChallengeSession.takeOver(in:)` does in one go there is
 * two here: [RunChallengeSession.catchUp] with the train as a save has it, then
 * [RunChallengeSession.depart] with the run taken over ([ManualDriveTakeOver.start]).
 */

/**
 * One trip driven by hand: the calls it is to make, and the run now being driven to the next of them.
 * The same handle moved at the same [steps] gives the same trip, however the time between was cut
 * into frames.
 */
internal class RunChallengeSession private constructor(
    val train: Long,
    val calls: List<Call>,
    /** When the timetable read for [calls] begins: a train that has another by now is on another trip. */
    private val begins: Long?,
) {
    /** A call of the trip, as the train's timetable counts it: its entry in it, and the cycle of that. */
    data class Call(val station: StationID, val stop: Int, val cycle: Long = 0L)

    enum class Phase {
        /** Between two runs: the next starts when the timetable's train leaves. */
        WAITING, DRIVING, OVER
    }

    /** How the trip ended. */
    enum class End {
        /** Every call was driven to, or missed. */
        COMPLETED,

        /** The player gave it up. */
        ABANDONED,

        /** The timetable took the train back. */
        HANDED_BACK,
    }

    private val made = ArrayList<RunChallengeStop>()

    /** The calls behind the train, in the order of [calls]. */
    val stops: List<RunChallengeStop> get() = made

    /** The run to the next call; the last one, ended, while the next is waited for. */
    var drive: Drive? = null
        private set
    var end: End? = null
        private set

    /** What has happened on the run being driven. */
    var events = RunChallengeEvents()
        private set

    /** The steps of [ManualDriveEngine.STEP_SECONDS] driven so far. */
    var steps = 0
        private set

    val phase: Phase
        get() = if (end != null) Phase.OVER else if (drive?.isOver == false) Phase.DRIVING else Phase.WAITING

    /** The call being driven to, or waited to leave for. */
    val next: Call? get() = if (end == null) calls[made.size] else null

    /** Starts [run] to [next]; `false` unless one is waited for. */
    fun depart(run: Drive): Boolean {
        if (phase != Phase.WAITING || run.isOver) return false
        drive = run
        events = RunChallengeEvents().also { it.look(run) }
        return true
    }

    /**
     * Whether the world's train is on its way to [next] now, [found] being the train as the world has
     * it and [hasLine] whether a line runs it. One no longer there to drive is handed back
     * (`GameWorld.canManualDrive(_:)`). Calls it has been to meanwhile are missed, and all that are left
     * once it has gone on to another trip.
     */
    fun catchUp(found: Train?, hasLine: Boolean = true): Boolean {
        if (phase != Phase.WAITING) return false
        if (found?.position == null || (found.execution == null && !hasLine)) {
            handBack()
            return false
        }
        val execution = found.execution
        // The first call the train has still to reach.
        val reached = if (execution != null && (begins == null || found.timetable.firstOrNull()?.arrival?.seconds == begins)) {
            calls.indexOfFirst {
                if (it.cycle != execution.cycle) it.cycle > execution.cycle
                else if (execution is ServiceDwellExecution.WaitingAtStop) it.stop > execution.stop
                else it.stop >= execution.stop
            }.let { if (it < 0) calls.size else it }
        } else {
            calls.size
        }
        while (made.size < reached && end == null) record(RunChallengeStop.missed(calls[made.size]))
        val next = next ?: return false
        return execution == ServiceDwellExecution.TravellingToStop(next.stop, next.cycle)
    }

    /** Drives on for [seconds], in the run's whole steps, counting what each began. */
    fun advance(seconds: Double) {
        val drive = drive ?: return
        if (phase != Phase.DRIVING) return
        drive.advance(seconds) {
            events.look(it)
            steps += 1
        }
        val result = drive.result ?: return
        record(RunChallengeStop(calls[made.size], result.run(train), events.copy()))
    }

    private fun record(stop: RunChallengeStop) {
        made += stop
        if (made.size == calls.size) end = End.COMPLETED
    }

    /** The player gives the trip up. The run being driven is not marked; the stops already made stay on the card, with no grade. */
    fun abandon() = finish(End.ABANDONED)

    /** The timetable takes the train back, as [abandon]. */
    fun handBack() = finish(End.HANDED_BACK)

    private fun finish(how: End) {
        if (end != null) return
        end = how
        drive = null
    }

    /** The trip so far, or what it came to. */
    val scorecard: RunChallengeScorecard get() = RunChallengeScorecard(train, calls.size, made.toList(), end)

    /** What a panel shows of the trip beside the run's own figures: it changes only when one of them does. */
    data class Reading(
        val phase: Phase,
        val end: End?,
        /** The call driven to, counted from 1, of [count]; the last one once the trip is over. */
        val number: Int,
        val count: Int,
        val next: StationID?,
        /** The average of the stops made. */
        val score: Int,
        val events: RunChallengeEvents,
        val last: RunChallengeStop?,
    )

    val reading: Reading
        get() = Reading(phase, end, minOf(made.size + 1, calls.size), calls.size, next?.station, scorecard.score, events.copy(), made.lastOrNull())

    companion object {
        /** `null` for a trip that calls nowhere. [begins]: when the timetable [calls] were read from does. */
        fun of(train: Long, calls: List<Call>, begins: Long? = null): RunChallengeSession? =
            if (calls.isEmpty()) null else RunChallengeSession(train, calls.toList(), begins)

        /**
         * The rest of the trip [train] is on: from its next call ([takesOver]: whether the run to it can
         * still be taken over; else from the one after) to where it turns round, its timetable ends, or it
         * is back where it began; no more than [most] calls. `null` for a train with no call left to drive to.
         */
        fun of(train: Train, takesOver: Boolean, most: Int = Int.MAX_VALUE): RunChallengeSession? {
            val execution = train.execution ?: return null
            if (most <= 0 || train.position == null) return null
            val timetable = train.timetable
            var stop = execution.stop
            var cycle = execution.cycle
            fun call() = Call(timetable[stop].station, stop, cycle)
            val calls = ArrayList<Call>()
            if (execution is ServiceDwellExecution.TravellingToStop && takesOver) calls += call()
            while (calls.size < minOf(most, timetable.size)) {
                if (calls.isNotEmpty() && timetable[stop].reverses) break
                if (stop + 1 < timetable.size) {
                    stop += 1
                } else if (train.timetablePeriod != null) {
                    stop = 0
                    cycle = Math.addExact(cycle, 1L)
                } else {
                    break
                }
                calls += call()
            }
            return of(train.id.rawValue, calls, timetable.firstOrNull()?.arrival?.seconds)
        }
    }
}

/** What happened on one run, counted as it was driven: each time something began, not how long it went on (`RunChallengeEvents`). */
internal data class RunChallengeEvents(
    /** ATS-P took the brake. */
    var protections: Int = 0,
    /** The train went over a limit. */
    var overspeeds: Int = 0,
    /** The wheels spun under power, and slid under the brake. */
    var spins: Int = 0,
    var slides: Int = 0,
    /**
     * The player braked the moving train as hard as the full service brake ([HARD_SHARE]), and with
     * the emergency brake. What ATS-P and the stopping assist brake is not the player's.
     */
    var hardBrakes: Int = 0,
    var emergencies: Int = 0,
    /** Some of the run was driven with ATS-P off. */
    var isUnprotected: Boolean = false,
    private var isProtecting: Boolean = false,
    private var isOverspeed: Boolean = false,
    private var isHard: Boolean = false,
    private var isEmergency: Boolean = false,
    private var slips: Int = 0,
) {
    /** Every time the player braked hard, the emergency brake with it. */
    val harshStops: Int get() = hardBrakes + emergencies

    /** Counts what has begun since the last look; to be asked after every step of the run. */
    fun look(drive: Drive) {
        if (drive.isProtecting && !isProtecting) protections += 1
        isProtecting = drive.isProtecting
        if (drive.isOverspeed && !isOverspeed) overspeeds += 1
        isOverspeed = drive.isOverspeed
        if (drive.slips > slips) {
            if (drive.slip?.kind == ManualDriveEngine.Slip.Kind.SPIN) spins += 1 else slides += 1
        }
        slips = drive.slips
        if (!drive.protects) isUnprotected = true

        val emergency = drive.notch.isEmergency && drive.speed > 0
        if (emergency && !isEmergency) emergencies += 1
        isEmergency = emergency
        val service = drive.train.serviceBraking(drive.speed)
        val share = if (drive.speed > 0 && service > 0) -drive.applied / service else 0.0
        if (drive.isProtecting || drive.isAssisting || emergency) {
            // Not to be counted as it eases off, either.
            isHard = true
        } else if (share >= HARD_SHARE) {
            if (!isHard) hardBrakes += 1
            isHard = true
        } else if (share <= EASED_SHARE + 1e-6) {
            isHard = false
        }
    }

    companion object {
        /** A brake is hard from this share of the full service brake, above brake step 6, and over once it is back to step 5. */
        const val HARD_SHARE: Double = 0.9
        const val EASED_SHARE: Double = ManualDriveEngine.TIMETABLE_BRAKE_STEP.toDouble() / ManualDriveEngine.Notch.BRAKE_STEPS
    }
}

/** One call of a trip driven by hand, as it was made (`RunChallengeStop`). */
internal data class RunChallengeStop(
    val call: RunChallengeSession.Call,
    /** The run as the world settles it; `null` for a call the timetable's train made before the player could take it over. */
    val run: DrivenRun?,
    val events: RunChallengeEvents,
) {
    /** Where the train stood. */
    enum class Accuracy {
        /** Within half a metre of the point, and within two. */
        PERFECT, GOOD,

        /** Farther short of it, and farther past it. */
        UNDERRUN, OVERRUN,

        /** It did not stop there. */
        MISSED,
    }

    /** When it stood there: on time is within 5 s of the timetable. */
    enum class Punctuality { ON_TIME, EARLY, LATE, MISSED }

    val isMissed: Boolean get() = run?.outcome != DrivenRun.Outcome.STOPPED

    val accuracy: Accuracy
        get() {
            val run = run
            return when {
                run == null || isMissed -> Accuracy.MISSED
                abs(run.offset) <= DrivenRun.EXACT_OFFSET -> Accuracy.PERFECT
                abs(run.offset) <= GOOD_OFFSET -> Accuracy.GOOD
                run.offset < 0 -> Accuracy.UNDERRUN
                else -> Accuracy.OVERRUN
            }
        }

    val punctuality: Punctuality
        get() {
            val run = run
            return when {
                run == null || isMissed -> Punctuality.MISSED
                abs(run.lateness) <= DrivenRun.EXACT_LATENESS -> Punctuality.ON_TIME
                run.lateness < 0 -> Punctuality.EARLY
                else -> Punctuality.LATE
            }
        }

    /** Whole centimetres past the point (negative: short of it), and whole seconds after the timetable (negative: early); `null` for a call missed. */
    val offsetCentimetres: Int? get() = if (isMissed) null else run?.let { rounded(it.offset * 100, WorldCoordinate.UNITS_PER_METRE) }
    val latenessSeconds: Int? get() = if (isMissed) null else run?.let { rounded(it.lateness, 1_000) }

    /** The world's marks for it. */
    val marks: DrivenRun.Marks get() = run?.marks ?: DrivenRun.Marks(0, 0, 0)

    /** What the trip takes off them. */
    val deduction: Int
        get() = events.protections * PROTECTION_COST + (events.spins + events.slides) * SLIP_COST + events.hardBrakes * HARD_BRAKE_COST

    /** 0 to 100: the marks less the [deduction]; for a stop the stopping assist helped with no more than it is paid as. */
    val score: Int
        get() {
            val score = maxOf(0L, marks.total - deduction)
            return (if (run?.assisted == true) minOf(score, DrivenRun.ASSISTED_BONUS_MARKS) else score).toInt()
        }

    companion object {
        /** World units. */
        const val GOOD_OFFSET: Long = 2 * WorldCoordinate.UNITS_PER_METRE

        /** What each costs. A second over a limit and the emergency brake are already in the world's marks. */
        const val PROTECTION_COST: Int = 5
        const val SLIP_COST: Int = 2
        const val HARD_BRAKE_COST: Int = 3

        fun missed(call: RunChallengeSession.Call) = RunChallengeStop(call, null, RunChallengeEvents())

        /** `value / unit`, a half away from 0. */
        private fun rounded(value: Long, unit: Long): Int {
            val whole = (abs(value) + unit / 2) / unit
            return (if (value < 0) -whole else whole).toInt()
        }
    }
}

/** What a trip driven by hand came to, stop by stop (`RunChallengeScorecard`). */
internal data class RunChallengeScorecard(
    val train: Long,
    /** How many calls the trip was to make. */
    val planned: Int,
    val stops: List<RunChallengeStop>,
    /** `null` while the trip is on. */
    val end: RunChallengeSession.End?,
) {
    /** What keeps a trip from a better grade, whatever its score. */
    enum class Limit {
        /** A call was missed: no better than C. */
        MISSED_STOP,

        /** ATS-P took the brake: no better than A. */
        PROTECTION,

        /** ATS-P was off for some of it: no better than A. */
        UNPROTECTED,
    }

    /** The average of the stops' scores, rounded down; 0 before the first. */
    val score: Int get() = if (stops.isEmpty()) 0 else stops.sumOf { it.score } / stops.size

    /**
     * S, A, B or C by the world's bands and the [limits]: a trip driven to its end is at least a C.
     * `null` until then, and for one given up.
     */
    val grade: DrivenRun.Grade?
        get() {
            if (end != RunChallengeSession.End.COMPLETED || stops.isEmpty()) return null
            val band = DrivenRun.Marks(score.toLong(), 0, 0).grade
            val limits = limits
            if (band == DrivenRun.Grade.D || Limit.MISSED_STOP in limits) return DrivenRun.Grade.C
            return if (band == DrivenRun.Grade.S && limits.isNotEmpty()) DrivenRun.Grade.A else band
        }

    val limits: List<Limit>
        get() = Limit.entries.filter { limit ->
            when (limit) {
                Limit.MISSED_STOP -> missedStops > 0
                Limit.PROTECTION -> protections > 0
                Limit.UNPROTECTED -> stops.any { it.events.isUnprotected }
            }
        }

    val perfectStops: Int get() = stops.count { it.accuracy == RunChallengeStop.Accuracy.PERFECT }
    val onTimeStops: Int get() = stops.count { it.punctuality == RunChallengeStop.Punctuality.ON_TIME }
    val missedStops: Int get() = stops.count { it.isMissed }
    val protections: Int get() = stops.sumOf { it.events.protections }
    val overspeeds: Int get() = stops.sumOf { it.events.overspeeds }
    val slips: Int get() = stops.sumOf { it.events.spins + it.events.slides }
    val harshStops: Int get() = stops.sumOf { it.events.harshStops }
}
