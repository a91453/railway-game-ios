package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2191 (Android 1:1 port of ARCHITECTURE decisions 217 and 1061):
 * `Sources/GameCore/Railway/LimitedRunningCurve.swift`, rule for rule: running
 * curves under speed limits, and the curve a service's run follows.
 *
 * The speed allowed at a point is the least of the cap, the limit there, how
 * fast the train can have accelerated to, and how fast it can be and still
 * brake down to the next limit or to a stand. Within a stretch of one limit v²
 * follows three lines, so the phases are worked out exactly, without stepping.
 *
 * Scales, as in GameCore: distance in world units * 2^16; time in milliseconds
 * * 2^16; speed in world units per millisecond * 2^20 (v² is * 2^40); rates in
 * thousandths of a km/h per second.
 *
 * Decision 2180 carries the part of this `ServiceRun` needs
 * ([ServiceRunLimitedCurve], [ServiceRunCurve]); the tests hold the two to the
 * same answers. GameCore stays the only authority for a running game. Where
 * Swift traps on overflow this throws [ArithmeticException]. Change iOS first:
 * the tests lock the Swift source.
 */

/** Running curves under speed limits (`LimitedRunningCurve.swift`). */
internal object LimitedRunningCurveEngine {
    /** The highest speed a curve is built for, in km/h (`LimitedRunningCurve.maximumSpeed`). */
    const val MAXIMUM_SPEED: Long = 2_000L

    /** 1 / a in ms² per world unit is this divided by the rate (`LimitedRunningCurve.inverseRate`). */
    const val INVERSE_RATE: Long = 56_250_000L

    /** Decision 1061: the speed of the approach, in percent of the top speed (`RunCurve.approachSpeedPercent`). */
    const val APPROACH_SPEED_PERCENT: Long = 45L

    /** Decision 1061: the approach is at most one part in this many of the run (`RunCurve.approachShare`). */
    const val APPROACH_SHARE: Long = 4L

    /** Decision 1061: runs shorter than this (15 km) keep one cruise speed (`RunCurve.approachMinimumLength`). */
    const val APPROACH_MINIMUM_LENGTH: Long = 15_000L * WorldCoordinate.UNITS_PER_METRE

    /** Decision 1061: slower trains keep one cruise speed, km/h (`RunCurve.approachMinimumTopSpeed`). */
    const val APPROACH_MINIMUM_TOP_SPEED: Long = 120L

    /** A second in milliseconds * 2^16. */
    private const val SECOND: Long = 1_000L shl 16

    /** One stretch of the run at a constant rate (`LimitedRunningCurve.Phase`). */
    data class Phase(
        /** Distance where it begins (* 2^16). */
        val start: Long,
        /** Time when it begins (* 2^16). */
        val time: Long,
        /** How far it lasts (* 2^16). */
        val distance: Long,
        /** How long it lasts (* 2^16). */
        val elapsed: Long,
        /** Speed at its start (* 2^20). */
        val speed: Long,
        /** Thousandths of a km/h per second: positive accelerating, negative braking, 0 cruising. */
        val rate: Long,
    )

    /** A stretch of the run under one limit (* 2^16) with its speed (* 2^20), or `null` where there is none. */
    data class Zone(val start: Long, val end: Long, val limit: Long?)

    /**
     * The run of a train between two stops under speed limits
     * (`LimitedRunningCurve`, decision 217): it covers [length] in [duration]
     * or less, never faster than a limit where it applies. Built by [curve].
     */
    data class LimitedRunningCurve(
        /** World units. */
        val length: Long,
        /** Milliseconds. */
        val duration: Long,
        val phases: List<Phase>,
    ) {
        /** The index of the phase under way at [value] of [key]: the last that begins at or before it. */
        private inline fun phaseAt(value: Long, key: (Phase) -> Long): Int {
            var low = 0
            var high = phases.size - 1
            while (low < high) {
                val middle = (low + high + 1) / 2
                if (key(phases[middle]) <= value) low = middle else high = middle - 1
            }
            return low
        }

        /** How far the train has run [time] milliseconds after leaving, rounded down (`distance(at:)`). */
        fun distance(time: Long): Long {
            if (time <= 0L || phases.isEmpty()) return 0L
            if (time >= duration) return length
            val moment = time shl 16
            val phase = phases[phaseAt(moment) { it.time }]
            val elapsed = minOf(moment - phase.time, phase.elapsed)
            // v0·τ, and ½·r·τ² = r·τ² ÷ (112,500,000 × 2^16), in world units × 2^16.
            val run = WideInteger.product(phase.speed, elapsed).shiftedRight(20).long
            val change = WideInteger.product(elapsed, elapsed).multiplied(abs(phase.rate))
                .dividedRoundingDown(2L * INVERSE_RATE).shiftedRight(16).long
            val covered = if (phase.rate >= 0L) Math.addExact(run, change) else maxOf(0L, run - change)
            return minOf(length, Math.addExact(phase.start, minOf(phase.distance, covered)) shr 16)
        }

        /** How many milliseconds after leaving the train has run [distance], rounded down (`time(atDistance:)`). */
        fun timeAtDistance(distance: Long): Long {
            if (distance <= 0L || phases.isEmpty()) return 0L
            if (distance >= length) return minOf(duration, total(phases) shr 16)
            val point = distance shl 16
            val phase = phases[phaseAt(point) { it.start }]
            val along = minOf(point - phase.start, phase.distance)
            val elapsed = if (phase.rate == 0L) {
                if (phase.speed > 0L) WideInteger.product(along, 1L shl 20).dividedRoundingDown(phase.speed).long else 0L
            } else {
                val squared = Math.multiplyExact(phase.speed, phase.speed)
                val change = gain(along, abs(phase.rate))
                val speed = FixedPoint.squareRoot(if (phase.rate > 0L) Math.addExact(squared, change) else maxOf(0L, squared - change))
                WideInteger.product(abs(speed - phase.speed), INVERSE_RATE).dividedRoundingDown(abs(phase.rate) * 16L).long
            }
            return minOf(duration, Math.addExact(phase.time, minOf(elapsed, phase.elapsed)) shr 16)
        }

        /** The train's speed [time] milliseconds after leaving, in km/h, rounded down (`speed(at:)`). */
        fun speed(time: Long): Long {
            if (time <= 0L || phases.isEmpty()) return 0L
            val moment = time shl 16
            val index = phaseAt(moment) { it.time }
            val phase = phases[index]
            val elapsed = Math.subtractExact(moment, phase.time)
            if (elapsed > phase.elapsed && index >= phases.size - 1) return 0L
            val change = WideInteger.product(abs(phase.rate), minOf(elapsed, phase.elapsed)).shiftedLeft(4)
                .dividedRoundingDown(INVERSE_RATE).long
            val speed = if (phase.rate >= 0L) Math.addExact(phase.speed, change) else maxOf(0L, phase.speed - change)
            return Math.multiplyExact(speed, 225L) / (4L shl 20)
        }
    }

    // region Building a limited curve

    /** The speed [kmh] km/h in world units per millisecond * 2^20 (`LimitedRunningCurve.speed(kmh:)`). */
    fun speed(kmh: Long): Long = Math.multiplyExact(kmh, 4L shl 20) / 225L

    /**
     * The curve for a run of [length] world units in [duration] milliseconds
     * at [acceleration] and [braking], at most [topSpeed] km/h and under
     * [limits], or `null` when the run cannot be done in that time or a value
     * is out of range
     * (`LimitedRunningCurve.init(length:duration:acceleration:braking:topSpeed:limits:)`).
     */
    fun curve(
        length: Long,
        duration: Long,
        acceleration: Long,
        braking: Long,
        topSpeed: Long,
        limits: List<TrackSpeedLimit>,
    ): LimitedRunningCurve? {
        if (length !in 1L..RunningCurveEngine.MAXIMUM_LENGTH || duration !in 1L..RunningCurveEngine.MAXIMUM_DURATION ||
            acceleration !in 1L..RunningCurveEngine.MAXIMUM_RATE || braking !in 1L..RunningCurveEngine.MAXIMUM_RATE || topSpeed < 1L
        ) {
            return null
        }
        val zones = zones(length, limits)
        val top = speed(minOf(topSpeed, MAXIMUM_SPEED))
        val whole = duration shl 16
        fun time(cap: Long): Long = total(phases(zones, cap, acceleration, braking))
        if (top < 1L || time(top) > whole) return null
        // The least cap that keeps to the time, to within 1/4096 of itself; it
        // is at least the average speed.
        var low = minOf(top, maxOf(1L, (length shl 20) / duration))
        var high = top
        while (high - low > maxOf(1L, low shr 12)) {
            val middle = (low + high) / 2L
            if (time(middle) <= whole) high = middle else low = middle + 1L
        }
        return LimitedRunningCurve(length, duration, phases(zones, high, acceleration, braking))
    }

    /**
     * The curve for [performance]: its rates, then its alternative braking,
     * then both alternatives (`LimitedRunningCurve.init(length:duration:performance:limits:)`).
     */
    fun curve(length: Long, duration: Long, performance: TrainPerformance, limits: List<TrackSpeedLimit>): LimitedRunningCurve? {
        for ((acceleration, braking) in rates(performance)) {
            curve(length, duration, acceleration, braking, performance.topSpeed, limits)?.let { return it }
        }
        return null
    }

    /** The (acceleration, braking) pairs [curve] tries for [performance], in order (`LimitedRunningCurve.rates(of:)`). */
    fun rates(performance: TrainPerformance): List<Pair<Long, Long>> {
        val rates = mutableListOf(performance.acceleration to performance.braking)
        val braking = performance.alternativeBraking ?: return rates
        rates += performance.acceleration to braking
        performance.alternativeAcceleration?.let { rates += it to braking }
        return rates
    }

    /**
     * The least whole second in which [performance] builds a curve for a run
     * of [length] under [limits], or `null`
     * (`LimitedRunningCurve.leastSeconds(length:performance:limits:)`).
     */
    fun leastSeconds(length: Long, performance: TrainPerformance, limits: List<TrackSpeedLimit>): Long? {
        val fastest = fastest(length, performance, limits) ?: return null
        val least = Math.addExact(fastest, SECOND - 1L) / SECOND
        return if (least <= RunningCurveEngine.MAXIMUM_SECONDS) maxOf(1L, least) else null
    }

    /** The time of the fastest run (milliseconds * 2^16) with any pair of rates tried (`LimitedRunningCurve.fastest`). */
    fun fastest(length: Long, performance: TrainPerformance, limits: List<TrackSpeedLimit>): Long? {
        if (length !in 1L..RunningCurveEngine.MAXIMUM_LENGTH || performance.topSpeed < 1L) return null
        val zones = zones(length, limits)
        val top = speed(minOf(performance.topSpeed, MAXIMUM_SPEED))
        if (top < 1L) return null
        return rates(performance).mapNotNull { (acceleration, braking) ->
            if (acceleration !in 1L..RunningCurveEngine.MAXIMUM_RATE || braking !in 1L..RunningCurveEngine.MAXIMUM_RATE) {
                null
            } else {
                total(phases(zones, top, acceleration, braking))
            }
        }.minOrNull()
    }

    /** The run cut where a limit begins or ends, each piece with the lowest limit over it (`LimitedRunningCurve.zones`). */
    fun zones(length: Long, limits: List<TrackSpeedLimit>): List<Zone> {
        val zones = ArrayList<Zone>()
        var reached = 0L
        for (limit in CurveSpeedLimitEngine.merged(limits, within = length)) {
            if (limit.start > reached) zones += Zone(reached shl 16, limit.start shl 16, null)
            zones += Zone(limit.start shl 16, limit.end shl 16, speed(minOf(limit.speed, MAXIMUM_SPEED)))
            reached = limit.end
        }
        if (reached < length) zones += Zone(reached shl 16, length shl 16, null)
        return zones
    }

    /** v² gained over [distance] (* 2^16) at [rate], in (* 2^20)², saturating at 2^62 (`LimitedRunningCurve.gain`). */
    fun gain(distance: Long, rate: Long): Long {
        val value = WideInteger.product(distance, rate).shiftedLeft(25).dividedRoundingDown(INVERSE_RATE)
        return if (value < WideInteger.of(1L shl 62)) value.long else 1L shl 62
    }

    /** The distance (* 2^16) over which v² changes by [squares] at [rate] (`LimitedRunningCurve.reach`). */
    fun reach(squares: Long, rate: Long): Long =
        WideInteger.product(squares, INVERSE_RATE).dividedRoundingDown(rate).shiftedRight(25).long

    /** The phases of the run through [zones] with every speed capped at [cap] (`LimitedRunningCurve.phases`). */
    fun phases(zones: List<Zone>, cap: Long, acceleration: Long, braking: Long): List<Phase> {
        val caps = zones.map { minOf(cap, it.limit ?: cap) }
        val count = zones.size
        // v² allowed where each zone begins: accelerating from a stand at the
        // start (forward) and braking to a stand at the end (backward).
        val forward = LongArray(count + 1)
        val backward = LongArray(count + 1)
        for (k in 0 until count) {
            val squared = Math.multiplyExact(caps[k], caps[k])
            val reached = if (k == 0) 0L else minOf(forward[k], squared)
            forward[k] = reached
            forward[k + 1] = minOf(squared, Math.addExact(reached, gain(zones[k].end - zones[k].start, acceleration)))
        }
        for (k in count - 1 downTo 0) {
            val squared = Math.multiplyExact(caps[k], caps[k])
            val left = if (k == count - 1) 0L else minOf(backward[k + 1], squared)
            backward[k + 1] = left
            backward[k] = minOf(squared, Math.addExact(left, gain(zones[k].end - zones[k].start, braking)))
        }
        val phases = ArrayList<Phase>()
        var time = 0L
        fun add(start: Long, end: Long, first: Long, last: Long, rate: Long) {
            if (end <= start) return
            val v0 = FixedPoint.squareRoot(first)
            val v1 = FixedPoint.squareRoot(last)
            val elapsed = if (rate == 0L) {
                if (v0 > 0L) WideInteger.product(end - start, 1L shl 20).dividedRoundingDown(v0).long else 0L
            } else {
                // (v1 − v0) ÷ r ms × 2^16 = |v1 − v0| × 56,250,000 ÷ (rate × 16).
                WideInteger.product(abs(v1 - v0), INVERSE_RATE).dividedRoundingDown(abs(rate) * 16L).long
            }
            phases += Phase(start = start, time = time, distance = end - start, elapsed = elapsed, speed = v0, rate = rate)
            time = Math.addExact(time, elapsed)
        }
        for (k in 0 until count) {
            val start = zones[k].start
            val end = zones[k].end
            val length = end - start
            val squared = Math.multiplyExact(caps[k], caps[k])
            val entry = minOf(forward[k], backward[k])
            val exit = minOf(forward[k + 1], backward[k + 1])
            // v² rises from `entry` at the acceleration, holds at the cap, and
            // falls to `exit` at the braking; where the two slopes meet below
            // the cap, there is no cruise.
            val rising = reach(squared - entry, acceleration)
            val falling = reach(squared - exit, braking)
            if (Math.addExact(rising, falling) <= length) {
                add(start, start + rising, entry, squared, acceleration)
                add(start + rising, end - falling, squared, squared, 0L)
                add(end - falling, end, squared, exit, -braking)
            } else {
                // entry + 2a·x = exit + 2b·(L − x), worked out as the share of
                // L where the gains balance.
                val up = Math.subtractExact(Math.addExact(gain(length, braking), exit), entry)
                val meet = if (up <= 0L) {
                    0L
                } else {
                    val gains = Math.addExact(gain(length, acceleration), gain(length, braking))
                    minOf(length, WideInteger.product(up, length).dividedRoundingDown(gains).long)
                }
                val peak = minOf(squared, maxOf(Math.addExact(entry, gain(meet, acceleration)), exit))
                add(start, start + meet, entry, peak, acceleration)
                add(start + meet, end, peak, exit, -braking)
            }
        }
        return phases
    }

    /** The time [phases] take together (milliseconds * 2^16). */
    private fun total(phases: List<Phase>): Long {
        var sum = 0L
        for (phase in phases) sum = Math.addExact(sum, phase.elapsed)
        return sum
    }

    // endregion

    // region The curve a service's run follows

    /**
     * The curve a service's run follows (`RunCurve`, decision 217): a
     * [RunningCurveEngine.RunningCurve] where it meets no limit below its top
     * speed and a [LimitedRunningCurve] where it does.
     */
    sealed interface RunCurve {
        /** World units. */
        val length: Long

        /** Milliseconds. */
        val duration: Long

        /** How far the train has run [time] milliseconds after leaving. */
        fun distance(time: Long): Long

        /** How long after leaving the train has run [distance]. */
        fun timeAtDistance(distance: Long): Long

        /** `RunCurve.plain`. */
        data class Plain(val curve: RunningCurveEngine.RunningCurve) : RunCurve {
            override val length: Long get() = curve.length
            override val duration: Long get() = curve.duration
            override fun distance(time: Long): Long = curve.distance(time)
            override fun timeAtDistance(distance: Long): Long = curve.timeAtDistance(distance)
        }

        /** `RunCurve.limited`. */
        data class Limited(val curve: LimitedRunningCurve) : RunCurve {
            override val length: Long get() = curve.length
            override val duration: Long get() = curve.duration
            override fun distance(time: Long): Long = curve.distance(time)
            override fun timeAtDistance(distance: Long): Long = curve.timeAtDistance(distance)
        }
    }

    /**
     * The curve [performance] builds for a run of [length] world units in
     * [duration] milliseconds under [limits], or `null`
     * (`RunCurve.init(length:duration:performance:limits:)`).
     */
    fun runCurve(length: Long, duration: Long, performance: TrainPerformance, limits: List<TrackSpeedLimit>): RunCurve? {
        val binding = binding(limits, performance)
        val approach = approach(length, duration, performance, binding)
        if (approach != null) {
            curve(length, duration, performance, binding + approach)?.let { return RunCurve.Limited(it) }
        }
        if (binding.isEmpty()) return RunningCurveEngine.curve(length, duration, performance)?.let(RunCurve::Plain)
        return curve(length, duration, performance, binding)?.let(RunCurve::Limited)
    }

    /**
     * The least whole second in which [performance] builds a curve for a run
     * of [length] under [limits] (`RunCurve.leastSeconds(length:performance:limits:)`).
     */
    fun runLeastSeconds(length: Long, performance: TrainPerformance, limits: List<TrackSpeedLimit>): Long? {
        val binding = binding(limits, performance)
        return if (binding.isEmpty()) {
            RunningCurveEngine.leastSeconds(length, performance)
        } else {
            leastSeconds(length, performance, binding)
        }
    }

    /**
     * Whether [performance] builds a curve for a run of [length] in [duration]
     * milliseconds under [limits], without building it
     * (`RunCurve.fits(length:duration:performance:limits:)`).
     */
    fun fits(length: Long, duration: Long, performance: TrainPerformance, limits: List<TrackSpeedLimit>): Boolean {
        val binding = binding(limits, performance)
        if (binding.isEmpty()) return RunningCurveEngine.curve(length, duration, performance) != null
        val fastest = fastest(length, performance, binding) ?: return false
        return fastest <= duration shl 16
    }

    /**
     * Decision 1061: the last stretch of the run, at [APPROACH_SPEED_PERCENT]
     * of the top speed, a mainline or high-speed train with time to spare
     * comes up to its stop on, as a limit of the run; `null` when it has none
     * (`RunCurve.approach(length:duration:performance:limits:)`).
     */
    fun approach(length: Long, duration: Long, performance: TrainPerformance, limits: List<TrackSpeedLimit>): TrackSpeedLimit? {
        val kmh = Math.multiplyExact(performance.topSpeed, APPROACH_SPEED_PERCENT) / 100L
        val longest = length / APPROACH_SHARE
        if (performance.topSpeed < APPROACH_MINIMUM_TOP_SPEED || length < APPROACH_MINIMUM_LENGTH ||
            length !in 1L..RunningCurveEngine.MAXIMUM_LENGTH || duration !in 1L..RunningCurveEngine.MAXIMUM_DURATION ||
            performance.acceleration !in 1L..RunningCurveEngine.MAXIMUM_RATE ||
            performance.braking !in 1L..RunningCurveEngine.MAXIMUM_RATE ||
            kmh < 1L || longest < 1L
        ) {
            return null
        }
        val top = speed(minOf(performance.topSpeed, MAXIMUM_SPEED))
        val slow = speed(minOf(kmh, MAXIMUM_SPEED))
        if (slow < 1L || slow >= top) return null
        val whole = duration shl 16
        fun time(under: List<TrackSpeedLimit>, cap: Long): Long =
            total(phases(zones(length, under), cap, performance.acceleration, performance.braking))
        fun stretch(distance: Long): TrackSpeedLimit = TrackSpeedLimit(start = length - distance, end = length, speed = kmh)
        // A second to spare at the least, and not so many that the whole run
        // is slower than the approach.
        if (Math.addExact(time(limits, top), SECOND) > whole || time(limits, slow) <= whole) return null
        if (time(limits + stretch(longest), top) <= whole) return stretch(longest)
        // The longest stretch the run still keeps its time with, to within
        // 1/4096 of the longest allowed.
        var low = 0L
        var high = longest
        while (high - low > maxOf(1L, longest shr 12)) {
            val middle = (low + high) / 2L
            if (time(limits + stretch(middle), top) <= whole) low = middle else high = middle
        }
        return if (low >= 1L) stretch(low) else null
    }

    /** The limits below [performance]'s top speed (`RunCurve.binding(_:below:)`). */
    fun binding(limits: List<TrackSpeedLimit>, performance: TrainPerformance): List<TrackSpeedLimit> =
        limits.filter { it.speed < performance.topSpeed }

    // endregion
}
