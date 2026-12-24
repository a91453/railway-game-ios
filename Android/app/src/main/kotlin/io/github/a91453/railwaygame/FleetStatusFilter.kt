package io.github.a91453.railwaygame

/**
 * Decision 1962 (iOS decision 1952, `FleetStatusFilter`): the fleet's quick
 * filters and how many trains each shows. Worked out from what the screen
 * already has: the trains on the track ([WorldFrame.trains3d]), what GameCore
 * says of each one's service ([TrainServiceDirectory]), the stations' places
 * and how many trains the company owns. Pure Kotlin: no Android, no GameCore
 * call, and nothing here is kept as a second state of the world.
 */

/** Which trains the train list shows. */
enum class FleetStatusFilter {
    /** Every train. */
    ALL,

    /** On its service, between stations or standing at one. */
    RUNNING,

    /** On its service, a minute or more late. */
    DELAYED,

    /** Without a service in a depot, or off the track. */
    DEPOT,
}

/** What is known of one train on the track. */
data class FleetTrainStatus(val inService: Boolean, val lateMinutes: Int, val inDepot: Boolean) {
    fun matches(filter: FleetStatusFilter): Boolean = when (filter) {
        FleetStatusFilter.ALL -> true
        FleetStatusFilter.RUNNING -> inService
        FleetStatusFilter.DELAYED -> lateMinutes > 0
        FleetStatusFilter.DEPOT -> inDepot
    }
}

/**
 * How many trains each filter shows. A late train is running too, and one
 * waiting at a platform for its next service is in neither [running] nor
 * [depot], so the parts need not add up to [all].
 */
data class FleetStatusCounts(val all: Int, val running: Int, val delayed: Int, val depot: Int) {
    operator fun get(filter: FleetStatusFilter): Int = when (filter) {
        FleetStatusFilter.ALL -> all
        FleetStatusFilter.RUNNING -> running
        FleetStatusFilter.DELAYED -> delayed
        FleetStatusFilter.DEPOT -> depot
    }
}

object FleetStatusMath {
    /** [TrainServiceDirectory]'s answer for a train without a service. */
    const val NO_SERVICE = -1

    /** The whole minutes in GameCore's lateness [seconds] (less than one is on time, as on iOS); [NO_SERVICE] below 0. */
    fun lateMinutes(seconds: Double): Int = when {
        !seconds.isFinite() || seconds < 0.0 -> NO_SERVICE
        else -> (seconds / 60.0).toInt()
    }

    /**
     * One train on the track. [service] is what [TrainServiceDirectory] has
     * of it, `null` until it was asked: a train on its way is in service
     * all the same, and one standing still is not guessed at.
     */
    fun statusOf(moving: Boolean, service: Int?, atDepot: () -> Boolean): FleetTrainStatus = FleetTrainStatus(
        inService = moving || (service != null && service >= 0),
        lateMinutes = service?.coerceAtLeast(0) ?: 0,
        inDepot = !moving && service == NO_SERVICE && atDepot(),
    )

    /**
     * Whether the station nearest to ([x], [z]), in scene metres, is a depot.
     * A train without a service stands at a station; the C interface does
     * not say which.
     */
    fun nearestStationIsDepot(x: Float, z: Float, stations: List<StationPlace>): Boolean {
        var best = Float.POSITIVE_INFINITY
        var depot = false
        for (station in stations) {
            val dx = station.sceneX - x
            val dz = station.sceneZ - z
            val distance = dx * dx + dz * dz
            if (distance < best) {
                best = distance
                depot = station.isDepot
            }
        }
        return depot
    }

    /** The status of each of the first [count] rows of [trains3d], in their order. */
    fun read(
        trains3d: FloatArray,
        count: Int,
        services: Map<Long, Int>,
        stations: List<StationPlace>,
    ): List<FleetTrainStatus> = List(FleetOverviewMath.rowCount(trains3d, count)) { row ->
        val at = row * GameCoreNative.TRAIN_3D_STRIDE
        statusOf(
            moving = (FleetOverviewMath.stateAt(trains3d, row) and 1) != 0,
            service = services[trainIdAt(trains3d, row)],
            atDepot = { nearestStationIsDepot(trains3d[at + 1], trains3d[at + 3], stations) },
        )
    }

    /** The trains owned but not on the track; 0 while [ownedTrains] is not known. */
    fun offTrack(ownedTrains: Int?, onTrack: Int): Int = ((ownedTrains ?: onTrack) - onTrack).coerceAtLeast(0)

    /** The whole fleet's counts, whatever line the list is narrowed to. */
    fun counts(statuses: List<FleetTrainStatus>, offTrack: Int): FleetStatusCounts = FleetStatusCounts(
        all = statuses.size + offTrack,
        running = statuses.count { it.inService },
        delayed = statuses.count { it.lateMinutes > 0 },
        depot = statuses.count { it.inDepot } + offTrack,
    )

    /** [rows] (of the line filter), in their order, kept where [filter] shows them. */
    fun filterRows(rows: IntArray, statuses: List<FleetTrainStatus>, filter: FleetStatusFilter): IntArray =
        if (filter == FleetStatusFilter.ALL) {
            rows
        } else {
            rows.filter { statuses.getOrNull(it)?.matches(filter) == true }.toIntArray()
        }

    /**
     * How many trains off the track the list tells of under its rows. They
     * have no row of their own (the C interface names none of them), and no
     * line is known for them, so only the list of every line does.
     */
    fun offTrackShown(offTrack: Int, filter: FleetStatusFilter, lineFilter: Int?): Int =
        if (lineFilter == null && (filter == FleetStatusFilter.ALL || filter == FleetStatusFilter.DEPOT)) offTrack else 0
}

/**
 * Each train on the track's service, asked of GameCore by the train's number
 * [perPass] trains at a time, in turn: whole minutes late, or
 * [FleetStatusMath.NO_SERVICE]. One thread uses it (the GameCore thread),
 * and only while a screen reads the answers.
 */
internal class TrainServiceDirectory(private val perPass: Int = 64) {
    private val serviceOf = HashMap<Long, Int>()
    private var from = 0

    /** Nothing known any more. `true` when something was forgotten. */
    fun clear(): Boolean {
        from = 0
        if (serviceOf.isEmpty()) return false
        serviceOf.clear()
        return true
    }

    /**
     * One pass over the first [count] trains of [trains3d]. [serviceOfTrain]
     * is the answer for a train's number, `null` when it is not on the track.
     * `true` when what is known changed.
     */
    fun update(trains3d: FloatArray, count: Int, serviceOfTrain: (Long) -> Int?): Boolean {
        val rows = FleetOverviewMath.rowCount(trains3d, count)
        val onTrack = HashSet<Long>(rows * 2)
        for (row in 0 until rows) onTrack.add(trainIdAt(trains3d, row))
        var changed = serviceOf.keys.retainAll(onTrack)
        if (rows == 0) return changed
        val first = from % rows
        val asked = minOf(perPass, rows)
        for (step in 0 until asked) {
            val id = trainIdAt(trains3d, (first + step) % rows)
            val answer = serviceOfTrain(id)
            val before = if (answer == null) serviceOf.remove(id) else serviceOf.put(id, answer)
            if (before != answer) changed = true
        }
        from = (first + asked) % rows
        return changed
    }

    /** What is known now, for another thread to read. */
    fun snapshot(): Map<Long, Int> = HashMap(serviceOf)
}
