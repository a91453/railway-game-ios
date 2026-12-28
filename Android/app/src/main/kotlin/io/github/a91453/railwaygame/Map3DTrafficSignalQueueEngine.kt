package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2345: how the 3D map's traffic stands at a red light and goes at the
 * green, by what kind of vehicle each one is, and Taiwan's scooter box (機慢車停等區)
 * ahead of the cars: iOS's `Map3DTrafficSignalQueue`, operation by operation.
 * Change both, and the golden table the two tests share.
 *
 * Distances are metres along the lane the way its traffic goes, times are
 * seconds. Rules alone, in 64 bits as on iOS; nothing of Android or Filament.
 * Decision 2351: [Map3DStreetStopsEngine] drives the streets by them.
 */
internal object Map3DTrafficSignalQueueEngine {
    // region The kinds of vehicle

    /**
     * How a vehicle stands in a queue and leaves it: how far from the tail of the
     * one ahead it stops, how long after it it pulls away, how long after the
     * green when it is first, and half its length when its own is not given.
     */
    enum class QueueClass(
        val swiftName: String,
        val stoppingGap: Double,
        val reactionDelay: Double,
        val firstStartDelay: Double,
        val defaultHalfLength: Double,
    ) {
        SCOOTER("scooter", 0.8, 0.3, 0.6, 0.9),
        CAR("car", 2.0, 0.8, 1.0, 2.2),
        HEAVY("heavy", 3.0, 1.2, 1.4, 5.2),
    }

    private val ON_FOOT = setOf("walking", "standing", "commuterWalking", "commuterStanding")
    private val SCOOTERS = setOf("scooter", "scooterPair", "stepScooter", "stepScooterPair", "electricScooter", "deliveryScooter")
    private val HEAVY = setOf("bus", "lowFloorBus", "coachBus", "midiBus", "doubleDecker", "minibus", "garbageTruck", "recyclingTruck")

    /** The class of iOS's `Map3DStreetModel` [swiftName], drawn here or not; `null` for a figure on foot. */
    fun queueClass(swiftName: String): QueueClass? = when (swiftName) {
        in ON_FOOT -> null
        in SCOOTERS -> QueueClass.SCOOTER
        in HEAVY -> QueueClass.HEAVY
        else -> QueueClass.CAR
    }

    /** A street model's class: every one here is a vehicle. */
    fun queueClass(model: StreetModel): QueueClass = queueClass(model.swiftName) ?: QueueClass.CAR

    /** From this long a special vehicle is a lorry; a shorter one (an ambulance, a delivery van) stands and goes as a car. */
    const val HEAVY_LENGTH = 6.0

    /** The class of a special vehicle (a lorry, an ambulance…) by its length. */
    fun queueClass(length: Double): QueueClass = if (length >= HEAVY_LENGTH) QueueClass.HEAVY else QueueClass.CAR

    fun queueClass(kind: SpecialKind): QueueClass = queueClass(kind.length.toDouble())

    /** Braking and pulling away, metres a second squared, as decision 596's. */
    const val BRAKING = Map3DStreetStopsEngine.BRAKING
    const val PULLING = Map3DStreetStopsEngine.PULLING

    // endregion

    // region Flow

    /** The mean time between one vehicle's start and the next's in a queue of [classes], one entry a vehicle (of cars, when empty). */
    fun averageReactionDelay(classes: List<QueueClass>): Double = mean(classes) { it.reactionDelay }

    private inline fun mean(classes: List<QueueClass>, value: (QueueClass) -> Double): Double {
        if (classes.isEmpty()) return value(QueueClass.CAR)
        var sum = 0.0
        for (one in classes) sum += value(one)
        return sum / classes.size.toDouble()
    }

    /**
     * The shortest time between vehicles entering a lane with signals at [speed],
     * for traffic mixed as [classes]: few enough that the shorter green clears what
     * a cycle brings, so the queue does not grow: by each class's own length, gap
     * and reaction, and less the time the first one takes to get going.
     */
    fun effectiveHeadway(speed: Double, classes: List<QueueClass>): Double {
        val going = max(speed, 1.0)
        val green = Map3DStreetStopsEngine.Window.driving(Map3DStreetStopsEngine.SignalRoad.CROSS, 0).seconds.toDouble()
        var first = if (classes.isEmpty()) QueueClass.CAR.firstStartDelay else 0.0
        for (one in classes) first = max(first, one.firstStartDelay)
        val usable = max(green - first - going / PULLING / 2, 1.0)
        val room = mean(classes) { 2 * it.defaultHalfLength + it.stoppingGap }
        return Map3DStreetStopsEngine.CYCLE.toDouble() / usable * (averageReactionDelay(classes) + room / going) * 1.1
    }

    // endregion

    // region Amber

    /**
     * Whether a vehicle at [speed], its front [distanceToStopLine] before the line
     * as the light turns amber, goes on: it is over the line, or cannot stop before it.
     */
    fun shouldProceedOnYellow(speed: Double, distanceToStopLine: Double, braking: Double = BRAKING): Boolean =
        distanceToStopLine <= 0 || speed * speed / (2 * braking) > distanceToStopLine

    // endregion

    // region The junction

    /** The clear stretch between the crossing and the first line before it. */
    const val CROSSWALK_GAP = Map3DRoadMarkingsEngine.STOP_GAP

    /** The scooter box: how deep, how wide a scooter's place in it is, and how many rows. */
    const val SCOOTER_BOX_DEPTH = Map3DRoadMarkingsEngine.SCOOTER_BOX_DEPTH
    const val SCOOTER_COLUMN_WIDTH = 0.9
    const val SCOOTER_ROWS = 2

    /** How long after the box's last scooter the first vehicle behind it goes. */
    const val AFTER_SCOOTER_BOX_DELAY = 1.0

    /**
     * Whether a signal's approach along a road of [kind] has a scooter box: Taiwan's alone, on a street of 60 km/h or
     * less. Decision 2351: the paint ([Map3DRoadMarkingsEngine]) and the queue both ask here.
     */
    fun hasScooterBox(kind: RoadKind, isRamp: Boolean, region: StreetRegion): Boolean =
        region == StreetRegion.TAIWAN && !isRamp && when (kind) {
            RoadKind.PRIMARY, RoadKind.SECONDARY, RoadKind.TERTIARY, RoadKind.MINOR -> true
            RoadKind.SERVICE, RoadKind.TRUNK, RoadKind.MOTORWAY -> false
        }

    /** The same by the road beds' names for them. */
    fun hasScooterBox(kind: Map3DRoadBedEngine.RoadKind, isRamp: Boolean, region: Map3DRoadBedEngine.StreetRegion): Boolean =
        hasScooterBox(RoadKind.valueOf(kind.name), isRamp, StreetRegion.valueOf(region.name))

    /** The light a signal shows, in the order of iOS's `Map3DSignalTiming.Light`. */
    enum class Light { RED, AMBER, GREEN, RED_AMBER }

    /**
     * One lane coming to a junction, and what its signal shows.
     *
     * [hasSignal]: without signals nobody is held, as if the light were green.
     * [crosswalkStart]: where the crossing begins, on the side the traffic comes from.
     * [speed]: what the traffic drives at once it is going. [elapsed]: how long the
     * light has shown [light]. [limits]: the most this lane may draw at `1×`, the
     * device's or what other lanes have left of it.
     */
    data class Junction(
        val region: StreetRegion,
        val kind: RoadKind,
        val isRamp: Boolean = false,
        val hasSignal: Boolean = true,
        val laneWidth: Double,
        val crosswalkStart: Double,
        val crosswalkWidth: Double = Map3DRoadMarkingsEngine.CROSSWALK_DEPTH,
        val speed: Double,
        val light: Light,
        val elapsed: Double = 0.0,
        val density: Map3DTrafficDensity = Map3DTrafficDensity.NORMAL,
        val limits: Map3DStreetLimits = Map3DStreetLimits.from(Map3DStreetDetail.FULL),
        val gameSpeed: GameSpeed = GameSpeed.X1,
    ) {
        val crosswalkEnd: Double get() = crosswalkStart + crosswalkWidth

        val hasScooterBox: Boolean get() = hasSignal && hasScooterBox(kind, isRamp, region)

        val scooterBoxDepth: Double get() = if (hasScooterBox) SCOOTER_BOX_DEPTH else 0.0

        /** How many scooters stand side by side in the box. */
        val scooterColumns: Int
            get() = if (laneWidth.isFinite()) max(1, floor(laneWidth / SCOOTER_COLUMN_WIDTH).toInt()) else 1

        val scooterCapacity: Int get() = if (hasScooterBox) scooterColumns * SCOOTER_ROWS else 0

        /** The first line before the crossing: the box's front, or the cars' stop line where there is no box. */
        val frontLine: Double get() = crosswalkStart - CROSSWALK_GAP

        /** Where the cars stop. */
        val carStopLine: Double get() = frontLine - scooterBoxDepth

        /** The most that is drawn: no traffic of the street's own at [Map3DTrafficDensity.NONE], and from `60×` half the vehicles but as many buses. */
        val shownLimits: Map3DStreetLimits
            get() = if (density == Map3DTrafficDensity.NONE) Map3DStreetLimits(0, 0, 0) else limits.scaledForSpeed(gameSpeed)
    }

    // endregion

    // region The queue

    /** Where a vehicle's middle was and how fast it came as the light changed to what it shows. */
    data class Coming(val position: Double, val speed: Double)

    /** A vehicle of the lane, the lane's given from the front back; [coming] is `null` for one that already stood in the queue. */
    data class Vehicle(
        val queueClass: QueueClass,
        val halfLength: Double = queueClass.defaultHalfLength,
        val isBus: Boolean = false,
        val coming: Coming? = null,
    )

    enum class State(val swiftName: String) {
        /** Standing in the queue or the scooter box. */
        WAITING("waiting"),

        /** Pulled away at the green. */
        LAUNCHED("launched"),

        /** Never stopped: past the line, or unable to stop before it. */
        PROCEEDING("proceeding"),
    }

    /**
     * Where a vehicle is. [index]: which of the vehicles given it is. [column]: its
     * place across the scooter box, 0 at the kerb, `null` outside it.
     * [lateralOffset]: how far from the lane's middle, positive toward the kerb (the
     * right in Taiwan: times [StreetRegion.trafficSide]). [positionAlongLane]: its
     * middle. [distanceToStopLine]: from its front to the line it stops at, negative
     * once over it. [launchDelaySeconds]: how long after the green it pulls away, 0
     * for one that never stopped.
     */
    data class Placement(
        val index: Int,
        val queueClass: QueueClass,
        val halfLength: Double,
        val isBus: Boolean,
        val column: Int?,
        val lateralOffset: Double,
        val positionAlongLane: Double,
        val distanceToStopLine: Double,
        val launchDelaySeconds: Double,
        val state: State,
    ) {
        val isInScooterBox: Boolean get() = column != null
        internal val tail: Double get() = positionAlongLane - halfLength
    }

    /**
     * Which of [fleet] are drawn within the junction's limits: its buses first, so
     * that fast-forward takes none of them, then the others from the front.
     */
    fun shown(fleet: List<Vehicle>, junction: Junction): List<Int> {
        val limits = junction.shownLimits
        var buses = max(min(min(limits.buses, limits.vehicles), fleet.count { it.isBus }), 0)
        var others = max(limits.vehicles - buses, 0)
        return fleet.indices.filter { if (fleet[it].isBus) --buses >= 0 else --others >= 0 }
    }

    /**
     * Where each of [fleet] (from the front back) that is drawn is, in the order
     * given. One that stops is where it comes to rest; slowing into it is
     * [Map3DStreetStopsEngine]'s. Whoever comes after one that stops stops too, a
     * scooter in the box while it has room.
     */
    fun solve(fleet: List<Vehicle>, junction: Junction): List<Placement> {
        val front = junction.frontLine
        val carLine = junction.carStopLine
        val columns = junction.scooterColumns
        val capacity = junction.scooterCapacity
        val light = if (junction.hasSignal) junction.light else Light.GREEN

        class Going(val index: Int, val line: Double, val coming: Coming)
        val going = mutableListOf<Going>()
        val boxed = mutableListOf<Int>()
        val file = mutableListOf<Int>()
        for (index in shown(fleet, junction)) {
            val vehicle = fleet[index]
            val fits = vehicle.queueClass == QueueClass.SCOOTER && boxed.size < capacity
            val line = if (fits) front else carLine
            val coming = vehicle.coming
            if (boxed.isEmpty() && file.isEmpty() && coming != null &&
                goesOn(coming.speed, line - (coming.position + vehicle.halfLength), light)
            ) {
                going += Going(index, line, coming)
            } else if (fits) {
                boxed += index
            } else {
                file += index
            }
        }

        val placed = mutableListOf<Placement>()
        // The tail nobody behind may come closer to than their gap.
        var tail = Double.POSITIVE_INFINITY
        fun place(index: Int, column: Int?, lateral: Double, behind: Double, target: Double, line: Double, delay: Double, state: State): Placement {
            val vehicle = fleet[index]
            val position = min(target, behind - vehicle.halfLength - vehicle.queueClass.stoppingGap)
            return Placement(
                index, vehicle.queueClass, vehicle.halfLength, vehicle.isBus, column, lateral, position,
                distanceToStopLine = line - (position + vehicle.halfLength), launchDelaySeconds = delay, state = state,
            )
        }

        // Whether one that goes `delay` after the green has gone, and how far.
        fun hasLaunched(delay: Double): Boolean = light == Light.GREEN && junction.elapsed >= delay
        fun state(delay: Double): State = if (hasLaunched(delay)) State.LAUNCHED else State.WAITING
        fun distance(delay: Double): Double = if (hasLaunched(delay)) travelled(junction.elapsed - delay, junction.speed) else 0.0

        for (one in going) {
            val target = one.coming.position + one.coming.speed * junction.elapsed
            val at = place(one.index, null, 0.0, tail, target, one.line, 0.0, State.PROCEEDING)
            placed += at
            tail = at.tail
        }

        // The box, row by row from the front, each row from the kerb. Where each
        // stands (`stand`, its tail) and where it is are kept apart: the queue
        // behind forms from the first.
        val pitch = junction.laneWidth / columns.toDouble()
        val scooter = QueueClass.SCOOTER
        val stand = DoubleArray(columns) { Double.POSITIVE_INFINITY }
        val now = DoubleArray(columns) { tail }
        var lastLaunch: Double? = null
        for ((order, index) in boxed.withIndex()) {
            val column = order % columns
            val row = order / columns
            val half = fleet[index].halfLength
            val spot = min(front - half, stand[column] - half - scooter.stoppingGap)
            val delay = scooter.firstStartDelay + row.toDouble() * scooter.reactionDelay
            val lateral = ((columns - 1).toDouble() / 2 - column.toDouble()) * pitch
            val at = place(index, column, lateral, now[column], spot + distance(delay), front, delay, state(delay))
            placed += at
            stand[column] = spot - half
            now[column] = at.tail
            lastLaunch = delay
        }

        // The lane's queue, one behind another: behind the cars' line, and behind
        // every scooter of the box.
        var standing = Double.POSITIVE_INFINITY
        var delay = 0.0
        for (column in 0 until columns) {
            standing = min(standing, stand[column])
            tail = min(tail, now[column])
        }
        for ((order, index) in file.withIndex()) {
            val queueClass = fleet[index].queueClass
            val half = fleet[index].halfLength
            val spot = min(carLine - half, standing - half - queueClass.stoppingGap)
            if (order > 0) {
                delay += queueClass.reactionDelay
            } else {
                delay = lastLaunch?.let { it + AFTER_SCOOTER_BOX_DELAY } ?: queueClass.firstStartDelay
            }
            val at = place(index, null, 0.0, tail, spot + distance(delay), carLine, delay, state(delay))
            placed += at
            standing = spot - half
            tail = at.tail
        }
        return placed.sortedBy { it.index }
    }

    /** Whether one that comes at [speed], its front [distance] before its line, goes on past [light] when nobody ahead has stopped. */
    private fun goesOn(speed: Double, distance: Double, light: Light): Boolean = when (light) {
        Light.GREEN -> true
        Light.AMBER -> shouldProceedOnYellow(speed, distance)
        Light.RED, Light.RED_AMBER -> distance <= 0
    }

    /** How far a vehicle is [time] after pulling away, up to [speed]. */
    fun travelled(time: Double, speed: Double): Double {
        val top = max(speed, 0.5)
        val reach = top / PULLING
        if (!(time > 0)) return 0.0
        return if (time < reach) PULLING * time * time / 2 else top * (time - reach / 2)
    }

    // endregion

    // region What always holds

    enum class Invariant {
        /** Nobody is closer to the one ahead than their gap. */
        SPACING,

        /** Nobody waits on the crossing. */
        CROSSWALK,

        /** The box holds scooters alone, no more than it has room for; the rest wait behind the cars' line. */
        SCOOTER_BOX,

        /** No more vehicles, or buses, than are to be drawn. */
        LIMITS,
    }

    /** A rule broken, and by which vehicle (−1 for all of them together). */
    data class Violation(val invariant: Invariant, val index: Int)

    /** Rounding allowed in a distance, metres. */
    const val TOLERANCE = 0.05

    /** Which of the four rules [placements] break, however they were made: none, when all is well. For tests and debugging. */
    fun validateInvariants(placements: List<Placement>, junction: Junction): List<Violation> {
        val broken = mutableListOf<Violation>()

        // The lane's queue is behind each column of the box in turn.
        val inBox = placements.filter { it.isInScooterBox }
        for (column in (inBox.mapNotNull { it.column }.toSet() + 0).sorted()) {
            val line = placements.filter { it.column == null || it.column == column }.sortedByDescending { it.positionAlongLane }
            for ((ahead, behind) in line.zipWithNext()) {
                val least = ahead.halfLength + behind.halfLength + behind.queueClass.stoppingGap - TOLERANCE
                if (!(ahead.positionAlongLane - behind.positionAlongLane >= least)) broken += Violation(Invariant.SPACING, behind.index)
            }
        }

        val waiting = placements.filter { it.state == State.WAITING }
        for (one in waiting) {
            if (one.positionAlongLane + one.halfLength > junction.crosswalkStart && one.tail < junction.crosswalkEnd) {
                broken += Violation(Invariant.CROSSWALK, one.index)
            }
        }

        val capacity = junction.scooterCapacity
        if (inBox.size > capacity) broken += Violation(Invariant.SCOOTER_BOX, -1)
        for (one in inBox) if (one.queueClass != QueueClass.SCOOTER) broken += Violation(Invariant.SCOOTER_BOX, one.index)
        for (one in waiting) {
            if (one.isInScooterBox) continue
            val hasRoom = one.queueClass == QueueClass.SCOOTER && inBox.size < capacity
            if (hasRoom || one.positionAlongLane + one.halfLength > junction.carStopLine + TOLERANCE) {
                broken += Violation(Invariant.SCOOTER_BOX, one.index)
            }
        }

        val limits = junction.shownLimits
        if (placements.size > limits.vehicles || placements.count { it.isBus } > limits.buses) broken += Violation(Invariant.LIMITS, -1)
        return broken
    }

    // endregion
}
