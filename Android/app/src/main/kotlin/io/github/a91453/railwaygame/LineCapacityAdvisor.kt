package io.github.a91453.railwaygame

import java.math.BigInteger

/**
 * Decision 1732, a port of iOS `LineCapacityAdvisor` (decision 1315): an
 * even-interval plan for a line's own service after rescheduling. Rates are
 * whole departures per hour **in each direction**. Pure Kotlin, 64-bit
 * integers as Swift's `Int64`.
 *
 * iOS reads the line from `GameWorld` (`lineCapacityAdvice`); here the
 * caller gives a [LineCapacitySnapshot] of what GameCore says of it, and
 * [LineCapacityAdvisor.advise] does the rest the same way.
 */
class LineCapacityAdvisor private constructor(
    /** Round trip on an ordinary line, one lap on a ring. */
    val cycleSeconds: Long,
    val isRing: Boolean,
    /** Both counts include both directions on a ring. */
    val assignedTrainsets: Int,
    val maximumTrainsets: Int,
    val bottleneck: Bottleneck,
    /**
     * Optional vehicle-class comparison only. A ring's reference is per lap
     * in one direction. Neither number restricts the line's service.
     */
    val vehicleReferenceTPH: Long?,
) {
    data class Frequency(
        /** No headway until at least one train (one pair on a ring) can run. */
        val headwayMinutes: Long?,
    ) {
        val tph: Long
            get() = headwayMinutes?.let { SECONDS_PER_HOUR / SECONDS_PER_MINUTE / it } ?: 0
    }

    sealed interface Bottleneck {
        data object MinimumHeadway : Bottleneck

        /**
         * Inclusive stop indices. Occupancy covers both ways through the
         * whole block between opportunities to meet, once per round trip.
         */
        data class SharedSingleTrack(val stops: IntRange, val occupancySeconds: Long) : Bottleneck

        /**
         * The paired limit binds. Only the inner lap is public, so the
         * exact extent of the overlap with the outer lap is unknown.
         */
        data object SharedRing : Bottleneck
    }

    /**
     * Fastest even service with the maximum fleet. Rounding the cycle
     * across a whole number of trains can widen the corridor's minimum gap.
     */
    val lineLimit: Frequency

    /** Fastest even service with the assigned fleet, then one more trainset. */
    val current: Frequency
    val addingOne: Frequency

    init {
        // LineJourney and ServiceLine round up to dispatch minutes. An
        // ordinary train covers both ways, a ring needs a pair (decision 49).
        val minutes = 1 + (cycleSeconds - 1) / SECONDS_PER_MINUTE
        fun frequency(count: Int): Frequency {
            val eachWay = (if (isRing) count / 2 else count).toLong()
            if (eachWay <= 0) return Frequency(null)
            val gap = 1 + (minutes - 1) / eachWay
            return Frequency(maxOf(MINIMUM_HEADWAY_MINUTES, gap))
        }
        val usable = minOf(assignedTrainsets, maximumTrainsets)
        lineLimit = frequency(maximumTrainsets)
        current = frequency(usable)
        addingOne = frequency(if (usable < maximumTrainsets) usable + 1 else usable)
    }

    /**
     * Minimum separation imposed by the track, before fitting a fleet.
     * GameCore exposes only the paired fleet limit for a constrained ring.
     */
    val corridorLimit: Frequency?
        get() = when (val b = bottleneck) {
            Bottleneck.MinimumHeadway -> Frequency(MINIMUM_HEADWAY_MINUTES)
            is Bottleneck.SharedSingleTrack -> {
                val gap = 1 + (b.occupancySeconds - 1) / SECONDS_PER_MINUTE
                Frequency(maxOf(MINIMUM_HEADWAY_MINUTES, gap))
            }
            Bottleneck.SharedRing -> null
        }

    val referenceFleetCeiling: Long?
        get() = vehicleReferenceTPH?.let { fleetCeiling(it, cycleSeconds) }

    val marginalTPH: Long get() = addingOne.tph - current.tph

    val headwayReductionMinutes: Long?
        get() {
            val before = current.headwayMinutes ?: return null
            val after = addingOne.headwayMinutes ?: return null
            return before - after
        }

    /** Advisory estimate for a schedule change, never a dispatch deadline. */
    val estimatedTransitionSeconds: Long get() = minOf(cycleSeconds, 5_400)

    override fun equals(other: Any?): Boolean =
        other is LineCapacityAdvisor && cycleSeconds == other.cycleSeconds && isRing == other.isRing &&
            assignedTrainsets == other.assignedTrainsets && maximumTrainsets == other.maximumTrainsets &&
            bottleneck == other.bottleneck && vehicleReferenceTPH == other.vehicleReferenceTPH

    override fun hashCode(): Int =
        listOf(cycleSeconds, isRing, assignedTrainsets, maximumTrainsets, bottleneck, vehicleReferenceTPH).hashCode()

    override fun toString(): String =
        "LineCapacityAdvisor(cycleSeconds=$cycleSeconds, isRing=$isRing, assigned=$assignedTrainsets, " +
            "maximum=$maximumTrainsets, bottleneck=$bottleneck, reference=$vehicleReferenceTPH)"

    companion object {
        /** GameCore `GameTime.secondsPerHour`, `secondsPerMinute`. */
        const val SECONDS_PER_HOUR: Long = 3_600
        const val SECONDS_PER_MINUTE: Long = 60

        /** GameCore `ServiceLine.minimumHeadwayMinutes`. */
        const val MINIMUM_HEADWAY_MINUTES: Long = 2

        /** Decision 62: a passing endpoint's clearance, seconds. */
        const val PASSING_CLEARANCE_SECONDS: Long = 30

        private val HOUR: BigInteger = BigInteger.valueOf(SECONDS_PER_HOUR)
        private val LONG_MAX: BigInteger = BigInteger.valueOf(Long.MAX_VALUE)

        /**
         * floor(tph × cycleSeconds / 3600). Keeps the full product even when
         * only the quotient fits (Swift's `multipliedFullWidth`): `null` for
         * a negative rate, a cycle of 0 or less, or a quotient past [Long.MAX_VALUE].
         */
        fun fleetCeiling(tph: Long, cycleSeconds: Long): Long? {
            if (tph < 0 || cycleSeconds <= 0) return null
            val product = BigInteger.valueOf(tph).multiply(BigInteger.valueOf(cycleSeconds))
            // Swift traps unless the 128-bit product's high word is below an hour.
            if (product.shiftRight(64) >= HOUR) return null
            val quotient = product.divide(HOUR)
            return if (quotient > LONG_MAX) null else quotient.toLong()
        }

        /** iOS's failable initializer: `null` for a cycle of 0 or less or a negative count. */
        fun of(
            cycleSeconds: Long,
            isRing: Boolean,
            assignedTrainsets: Int,
            maximumTrainsets: Int,
            bottleneck: Bottleneck,
            vehicleReferenceTPH: Long?,
        ): LineCapacityAdvisor? {
            if (cycleSeconds <= 0 || assignedTrainsets < 0 || maximumTrainsets < 0) return null
            return LineCapacityAdvisor(
                cycleSeconds, isRing, assignedTrainsets, maximumTrainsets, bottleneck,
                vehicleReferenceTPH?.takeIf { it >= 0 },
            )
        }

        /**
         * iOS `GameWorld.lineCapacityAdvice`: capacity with all assigned
         * main-service trains available, independent of today's target or
         * service level. `null` for no line ([snapshot] `null`), a line with
         * a fixed timetable (no regular interval to respace), or no journey
         * or maximum fleet ([LineCapacitySnapshot.maximumTrainsets] `null`).
         */
        fun advise(snapshot: LineCapacitySnapshot?, vehicleReferenceTPH: Long? = null): LineCapacityAdvisor? {
            val line = snapshot ?: return null
            if (line.hasRuns) return null
            val maximum = line.maximumTrainsets ?: return null
            return of(
                line.roundTripSeconds, line.isRing, line.assignedTrainsets, maximum,
                bottleneck(line, maximum), vehicleReferenceTPH,
            )
        }

        /**
         * GameCore decides the hard limit, including opposing laps and the
         * closing segment. Locate the limiting block only to explain that cap.
         */
        internal fun bottleneck(line: LineCapacitySnapshot, maximum: Int): Bottleneck {
            val unrestricted = maxOf(1L, line.roundTripMinutes / MINIMUM_HEADWAY_MINUTES)
            val eachWay = if (line.isRing) maximum / 2 else maximum
            if (!line.trafficControlEnabled || eachWay.toLong() >= unrestricted) return Bottleneck.MinimumHeadway
            if (line.isRing) return Bottleneck.SharedRing

            val tracks = line.trackCounts
            val legs = line.legSeconds
            val passing = line.canMeetAtStop
            fun stopSeconds(index: Int): Long {
                if (passing.getOrElse(index) { false }) return PASSING_CLEARANCE_SECONDS
                return if (index == 0 || index == tracks.size) line.terminalDwellSeconds else 2 * line.dwellSeconds
            }

            // Main-service legs are in stop order out and reverse order back.
            // A non-passing intermediate stop belongs to its block just once.
            var tightest: Bottleneck = Bottleneck.MinimumHeadway
            var longest = 0L
            var start = 0
            var seconds = 0L
            for (i in tracks.indices) {
                if (tracks[i] != 1) continue
                if (i == 0 || tracks[i - 1] != 1 || passing.getOrElse(i) { false }) {
                    start = i
                    seconds = stopSeconds(i)
                }
                seconds += legs[i] + legs[legs.size - 1 - i]
                seconds += stopSeconds(i + 1)
                // Strict comparison keeps the first block in stop order on ties.
                val endsHere = i + 1 == tracks.size || tracks[i + 1] != 1 || passing.getOrElse(i + 1) { false }
                if (endsHere && seconds > longest) {
                    longest = seconds
                    tightest = Bottleneck.SharedSingleTrack(start..(i + 1), seconds)
                }
            }
            return tightest
        }
    }
}

/**
 * What GameCore says of one line for [LineCapacityAdvisor.advise]: the
 * values iOS reads from `GameWorld` (`ServiceLine`, `lineJourney`,
 * `lineMaximumTrains`, `lineTrackCounts`, `isTrafficControlEnabled`), and,
 * per stop, whether two trains can meet there (decision 62: two distinct
 * platform edges that fit the longest rostered train and each reach both
 * neighbours), which iOS works out by path search and the caller does here.
 */
data class LineCapacitySnapshot(
    /** A fixed timetable (`ServiceLine.hasRuns`). */
    val hasRuns: Boolean,
    val isRing: Boolean,
    /** Main-service trains assigned (`line.trains.count`). */
    val assignedTrainsets: Int,
    /** `lineMaximumTrains`; `null` when GameCore has none. */
    val maximumTrainsets: Int?,
    /** `LineJourney.roundTripSeconds`. */
    val roundTripSeconds: Long,
    /** `LineJourney.legs`' seconds: out in stop order, then back. */
    val legSeconds: List<Long>,
    val dwellSeconds: Long,
    val terminalDwellSeconds: Long,
    val trafficControlEnabled: Boolean,
    /** `lineTrackCounts`: tracks between each stop and the next; empty when unknown. */
    val trackCounts: List<Int>,
    /** Per stop, whether two trains can meet there. */
    val canMeetAtStop: List<Boolean>,
) {
    /** `LineJourney.roundTripMinutes`: whole minutes, rounded up. */
    val roundTripMinutes: Long
        get() = roundTripSeconds / LineCapacityAdvisor.SECONDS_PER_MINUTE +
            if (roundTripSeconds % LineCapacityAdvisor.SECONDS_PER_MINUTE == 0L) 0 else 1
}
