package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of decision 207): realistic operation rules of
 * `Sources/GameCore/Railway/RealisticOperation.swift`, rule for rule, over
 * plain values.
 *
 * With realistic operation enabled:
 * 1. A leg is planned at the performance's usual rates (`usualRates`, without
 *    fallback acceleration/braking);
 * 2. Its planned time adds `RECOVERY_MARGIN_PERCENT` (4%) rounded up to a
 *    whole second, capped at `RunningCurve.maximumSeconds`;
 * 3. A line dwells its own `dwellSeconds`, or `HIGH_SPEED_DWELL_SECONDS`
 *    (110 s) on a high-speed line, or `DEFAULT_DWELL_SECONDS` (60 s) otherwise;
 * 4. A running train fits its curve to `secondsToScheduledArrival`, at least 1.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** What [RealisticOperationEngine] reads of a service line (`ServiceLine`). */
internal data class RealisticOpLine(
    val performance: RollingStockPerformance = RollingStockPerformance.STANDARD,
    val dwellSeconds: Long? = null,
    val isFreight: Boolean = false,
) {
    /** Whether the line is a high-speed passenger line (`ServiceLine.isHighSpeed`). */
    val isHighSpeed: Boolean
        get() = !isFreight && ServiceRunEngine.isPerformanceHighSpeed(performance)
}

/** One scheduled stop of a train (`ScheduledStop`). */
internal data class RealisticOpStop(
    val station: Long,
    val arrival: GameTime,
    val departure: GameTime,
    val reverses: Boolean = false,
)

/** What [RealisticOperationEngine] reads of a train (`Train`). */
internal data class RealisticOpTrain(
    val timetable: List<RealisticOpStop>,
    val timetablePeriod: Long? = null,
) {
    /** Scheduled arrival at [stop] in [cycle] (`Train.scheduledArrival(of:cycle:)`). */
    fun scheduledArrival(stop: Int, cycle: Long): GameTime {
        val arrival = timetable[stop].arrival
        if (cycle <= 0L || timetablePeriod == null) return arrival
        return GameTime(Math.addExact(arrival.seconds, Math.multiplyExact(cycle, timetablePeriod)))
    }
}

/** What [RealisticOperationEngine] reads and updates of a world (`GameWorld`). */
internal data class RealisticOpWorld(
    val realisticOperation: Boolean = false,
    val now: GameTime = GameTime.ZERO,
    /** Incremented when `setRealisticOperation` clears `passengerPlan`. */
    val passengerPlanVersion: Int = 0,
    /** Incremented when `setRealisticOperation` clears `passengerRouteMemo`. */
    val passengerRouteMemoVersion: Int = 0,
    /** Incremented when `setRealisticOperation` clears `routeMemo`. */
    val routeMemoVersion: Int = 0,
)

/** Realistic operation rules of decision 207 (`RealisticOperation.swift`). */
internal object RealisticOperationEngine {
    /** Minutes a line dwells at an intermediate stop by default (`ServiceLine.dwellMinutes`). */
    const val DWELL_MINUTES: Long = 1L

    /** Minutes a line dwells at either terminus by default (`ServiceLine.terminalDwellMinutes`). */
    const val TERMINAL_DWELL_MINUTES: Long = 2L

    /** Longest dwell a line may set (`ServiceLine.maximumDwellSeconds`). */
    const val MAXIMUM_DWELL_SECONDS: Long = 600L

    /** The dwells a line may set (`ServiceLine.dwellRange`). */
    val DWELL_RANGE: LongRange = ServiceDwellEngine.MINIMUM..MAXIMUM_DWELL_SECONDS

    /** Default intermediate dwell without realistic high-speed override (`GameWorld.defaultDwellSeconds`). */
    const val DEFAULT_DWELL_SECONDS: Long = DWELL_MINUTES * GameTime.SECONDS_PER_MINUTE

    /** High-speed line dwell with realistic operation and no line override (`GameWorld.highSpeedDwellSeconds`). */
    const val HIGH_SPEED_DWELL_SECONDS: Long = 110L

    /** Recovery margin percentage added to realistic legs, rounded up (`GameWorld.recoveryMarginPercent`). */
    const val RECOVERY_MARGIN_PERCENT: Long = 4L

    /** Maximum delay in seconds at final call still counted on time (`GameWorld.punctualSeconds`). */
    const val PUNCTUAL_SECONDS: Long = 5L * GameTime.SECONDS_PER_MINUTE

    /**
     * [performance] without its fallback acceleration and braking rates
     * (`TrainPerformance.usualRates`, decision 207).
     */
    fun usualRates(performance: RollingStockPerformance): RollingStockPerformance =
        RollingStockPerformance(
            acceleration = performance.acceleration,
            braking = performance.braking,
            topSpeed = performance.topSpeed,
            coast = performance.coast,
        )

    /**
     * Turns realistic operation on or off (`GameWorld.setRealisticOperation(_:)`),
     * clearing derived route/passenger caches only when the flag changes.
     */
    fun setRealisticOperation(world: RealisticOpWorld, enabled: Boolean): RealisticOpWorld {
        if (enabled == world.realisticOperation) return world
        return world.copy(
            realisticOperation = enabled,
            passengerPlanVersion = world.passengerPlanVersion + 1,
            passengerRouteMemoVersion = world.passengerRouteMemoVersion + 1,
            routeMemoVersion = world.routeMemoVersion + 1,
        )
    }

    /** Seconds [line]'s trains stay at an intermediate stop (`GameWorld.dwellSeconds(of:)`). */
    fun dwellSeconds(world: RealisticOpWorld, line: RealisticOpLine): Long {
        line.dwellSeconds?.let { return it }
        return if (world.realisticOperation && line.isHighSpeed) HIGH_SPEED_DWELL_SECONDS else DEFAULT_DWELL_SECONDS
    }

    /** Seconds [line]'s trains stay at either terminus (`GameWorld.terminalDwellSeconds(of:)`). */
    fun terminalDwellSeconds(world: RealisticOpWorld, line: RealisticOpLine): Long =
        maxOf(TERMINAL_DWELL_MINUTES * GameTime.SECONDS_PER_MINUTE, dwellSeconds(world, line))

    /**
     * Whole seconds [line] plans a leg of [length] world units to take under
     * [limits], or `null` when its performance builds no curve (`GameWorld.plannedSeconds(length:line:limits:)`).
     */
    fun plannedSeconds(
        world: RealisticOpWorld,
        length: Long,
        line: RealisticOpLine,
        limits: List<TrackSpeedLimit> = emptyList(),
    ): Long? {
        if (!world.realisticOperation) {
            return ServiceRunCurve.leastSeconds(length = length, performance = line.performance, limits = limits)
        }
        val least = ServiceRunCurve.leastSeconds(
            length = length,
            performance = usualRates(line.performance),
            limits = limits,
        ) ?: return null
        val margin = (least * RECOVERY_MARGIN_PERCENT + 99L) / 100L
        return minOf(least + margin, ServiceRunRunningCurve.MAXIMUM_SECONDS)
    }

    /**
     * Seconds [train] travelling to [stop] of [cycle] has left to its scheduled
     * arrival, at least 1 (`GameWorld.secondsToScheduledArrival(of:stop:cycle:)`).
     */
    fun secondsToScheduledArrival(
        world: RealisticOpWorld,
        train: RealisticOpTrain,
        stop: Int,
        cycle: Long,
    ): Long {
        val scheduled = train.scheduledArrival(stop, cycle).seconds
        val now = world.now.seconds
        val left = scheduled - now
        val overflow = ((scheduled xor now) and (scheduled xor left)) < 0L
        return if (overflow) 1L else maxOf(1L, left)
    }
}
