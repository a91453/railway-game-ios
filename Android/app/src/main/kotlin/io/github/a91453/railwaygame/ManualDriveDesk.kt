package io.github.a91453.railwaygame

/** What GameCore says of a train the player waits to drive, all of one tick. */
internal class ManualDriveLook(
    /** Whether it is on the track and runs to a timetable: one that no longer does is given back. */
    val canDrive: Boolean,
    /** The run to its next stop, when it was asked for and can be taken over. */
    val run: ManualDriveTakeOver?,
    val hud: DriverHudFacts?,
)

/** Where the way kept clear for a run ends, metres from its take-over; `null` when it is clear to the stop. */
internal data class ManualDriveSignal(val clearEnd: Double?)

/**
 * Decision 2455: the runs driven by hand as the game asks GameCore for them, on the thread that keeps
 * the world. GameCore remembers the track of the run taken over last, and that alone, with the world in
 * memory: the look at another train for the list of trips, or a world put in this one's place, loses it.
 * So the desk keeps which run that is, and takes it over again when it is no longer the one driven.
 */
internal class ManualDriveDesk(private val core: ManualDriveCore = ManualDriveBridge) {
    /** [asked] is the run GameCore remembers in [world], for the one driven: the two are [offset] metres apart. */
    private class Held(val world: Long, val driven: ManualDriveTakeOver, val asked: ManualDriveTakeOver, val offset: Double)

    private var held: Held? = null

    fun canDrive(world: Long, trainId: Long): Boolean = core.canDrive(world, trainId)

    /** [wantsRun]: `false` while it stands at a stop, when there is none to take over. */
    fun look(world: Long, trainId: Long, assists: Boolean, wantsRun: Boolean): ManualDriveLook {
        if (!core.canDrive(world, trainId)) return ManualDriveLook(canDrive = false, run = null, hud = null)
        val run = if (wantsRun) core.takeOver(world, trainId, assists, protects = true) else null
        if (run != null) held = Held(world, run, run, 0.0)
        return ManualDriveLook(canDrive = true, run = run, hud = core.hud(world, trainId))
    }

    fun signal(world: Long, run: ManualDriveTakeOver): ManualDriveSignal {
        val known = held?.takeIf { it.driven === run && it.world == world } ?: again(world, run) ?: return ManualDriveSignal(null)
        return ManualDriveSignal(core.clearEnd(world, known.asked)?.plus(known.offset))
    }

    /** The same run from where the world's train is by now. It ends at the same stop, which tells how far apart the two begin. */
    private fun again(world: Long, run: ManualDriveTakeOver): Held? {
        val asked = core.takeOver(world, run.trainId, run.assists, run.protects) ?: return null
        held = Held(world, asked, asked, 0.0)
        if (asked.stop != run.stop || asked.cycle != run.cycle) return null
        return Held(world, run, asked, run.stopMetres - asked.stopMetres).also { held = it }
    }

    /** Once for each run; a refusal is the last word. */
    fun settle(world: Long, run: DrivenRun): ManualDriveSettleAnswer? = core.settle(world, run)
}

/**
 * A train's timetable out of a save, for a trip of several stops: which of its calls the world's train has been to
 * meanwhile. Whether and when the train leaves the stop driven to comes with the run ([ManualDriveTakeOver.hasMoreStops]).
 */
internal object ManualDriveTimetable {
    private val SAVED_TRAINS = JsonOutline.of("world" to JsonOutline.of("trains" to JsonOutline.WHOLE))

    fun trainOf(save: ByteArray, trainId: Long): Train? = try {
        (SAVED_TRAINS.read(save) as? JsonValue.Object)?.obj("world")?.objects("trains")?.firstOrNull { it.long("id") == trainId }?.let { Train.fromJson(it) }
    } catch (_: MultiRegionDecodingException) {
        null
    } catch (_: ArithmeticException) {
        null
    }

    /** Whether [train] leaves again after its stop number [stop]. */
    fun goesOnFrom(train: Train, stop: Int): Boolean = stop + 1 < train.timetable.size || train.timetablePeriod != null

    /** The game second [train] is to leave its stop number [stop] on trip [cycle]; `null` when its timetable has no such stop. */
    fun leaves(train: Train, stop: Int, cycle: Long): Long? =
        train.timetable.getOrNull(stop)?.let { it.departure.seconds + cycle * (train.timetablePeriod ?: 0L) }
}
