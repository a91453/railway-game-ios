package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2180 (Android port of decisions 33, 40, 217, 228 and 1061): a
 * service train's run between calls (`Sources/GameCore/Railway/ServiceRun.swift`)
 * together with the exact integer running curves (`RunningCurve`,
 * `LimitedRunningCurve`, `RunCurve`) that `ServiceRun` and `RealisticOperation`
 * evaluate.
 *
 * Pure values, exact 64-bit and 128-bit integer arithmetic (`WideInteger`,
 * `FixedPoint`, `CurveSpeedLimitEngine.merged`), zero floating point. GameCore
 * stays the sole authority for a running game. Change iOS first: the tests lock
 * the Swift source.
 */

/** Exact integer running curve without intermediate speed limits (`RunningCurve`). */
internal class ServiceRunRunningCurve private constructor(
    /** World units. */
    val length: Long,
    /** Milliseconds. */
    val duration: Long,
    private val acceleration: Long,
    private val braking: Long,
    private val coastDeceleration: Long,
    private val cruiseSpeed: ULong,
    private val brakingSpeed: ULong,
    private val accelerationTime: Long,
    private val cruiseTime: Long,
    private val coastTime: Long,
    private val brakingTime: Long,
    private val accelerationDistance: Long,
    private val cruiseDistance: Long,
    private val coastDistance: Long,
) {
    /** How far the train has run [time] milliseconds after leaving, in world units (rounded down). */
    fun distance(at: Long): Long {
        if (at <= 0L) return 0L
        if (at >= duration) return length
        val moment = at shl 16
        val accPlusCruise = Math.addExact(accelerationTime, cruiseTime)
        val accCruiseCoast = Math.addExact(accPlusCruise, coastTime)
        val value: Long = when {
            moment < accelerationTime -> {
                WideInteger.product(at, at).multiplied(acceleration)
                    .dividedRoundingDown(2L * INVERSE_ACCELERATION).long shl 16
            }

            moment < accPlusCruise -> {
                Math.addExact(accelerationDistance, run(cruiseSpeed, moment - accelerationTime))
            }

            moment < accCruiseCoast -> {
                val elapsed = moment - accPlusCruise
                Math.subtractExact(
                    Math.addExact(Math.addExact(accelerationDistance, cruiseDistance), run(cruiseSpeed, elapsed)),
                    slowing(coastDeceleration, elapsed),
                )
            }

            else -> {
                val elapsed = moment - accCruiseCoast
                Math.subtractExact(
                    Math.addExact(
                        Math.addExact(Math.addExact(accelerationDistance, cruiseDistance), coastDistance),
                        run(brakingSpeed, elapsed),
                    ),
                    slowing(braking, elapsed),
                )
            }
        }
        return minOf(maxOf(value shr 16, 0L), length)
    }

    /** How many milliseconds after leaving the train has run [distance] world units (rounded down). */
    fun time(atDistance: Long): Long {
        if (atDistance <= 0L) return 0L
        if (atDistance >= length) return duration
        val point = atDistance shl 16
        val accPlusCruiseDist = Math.addExact(accelerationDistance, cruiseDistance)
        val accCruiseCoastDist = Math.addExact(accPlusCruiseDist, coastDistance)
        val value: Long = when {
            point < accelerationDistance -> {
                WideInteger.product(atDistance, 2L * INVERSE_ACCELERATION).shiftedLeft(32)
                    .dividedRoundingDown(acceleration).squareRoot().toLong()
            }

            point < accPlusCruiseDist -> {
                Math.addExact(
                    accelerationTime,
                    WideInteger.of(point - accelerationDistance).shiftedLeft(32)
                        .dividedRoundingDown(cruiseSpeed).long,
                )
            }

            point < accCruiseCoastDist -> {
                val rest = point - accPlusCruiseDist
                Math.addExact(
                    Math.addExact(accelerationTime, cruiseTime),
                    remainingSlowdown(cruiseSpeed, coastDeceleration, rest) ?: coastTime,
                )
            }

            else -> {
                val rest = maxOf(0L, point - accCruiseCoastDist)
                Math.addExact(
                    Math.addExact(Math.addExact(accelerationTime, cruiseTime), coastTime),
                    remainingSlowdown(brakingSpeed, braking, rest) ?: brakingTime,
                )
            }
        }
        return minOf(maxOf(value shr 16, 0L), duration)
    }

    private fun run(speed: ULong, elapsed: Long): Long =
        WideInteger.product(speed, elapsed.toULong()).shiftedRight(32).long

    private fun slowing(rate: Long, elapsed: Long): Long =
        WideInteger.product(elapsed, elapsed).multiplied(rate)
            .dividedRoundingDown(2L * INVERSE_ACCELERATION).shiftedRight(16).long

    private fun remainingSlowdown(speed: ULong, rate: Long, rest: Long): Long? {
        val squared = WideInteger.product(speed, speed)
        val lost = WideInteger.product(rate, rest).shiftedLeft(49).dividedRoundingDown(INVERSE_ACCELERATION)
        if (lost >= squared) return null
        val root = (squared - lost).squareRoot()
        return WideInteger.product(speed - root, INVERSE_ACCELERATION.toULong()).dividedRoundingDown(rate)
            .shiftedRight(16).long
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ServiceRunRunningCurve) return false
        return length == other.length &&
            duration == other.duration &&
            acceleration == other.acceleration &&
            braking == other.braking &&
            coastDeceleration == other.coastDeceleration &&
            cruiseSpeed == other.cruiseSpeed &&
            brakingSpeed == other.brakingSpeed &&
            accelerationTime == other.accelerationTime &&
            cruiseTime == other.cruiseTime &&
            coastTime == other.coastTime &&
            brakingTime == other.brakingTime &&
            accelerationDistance == other.accelerationDistance &&
            cruiseDistance == other.cruiseDistance &&
            coastDistance == other.coastDistance
    }

    override fun hashCode(): Int {
        var result = length.hashCode()
        result = 31 * result + duration.hashCode()
        result = 31 * result + acceleration.hashCode()
        result = 31 * result + braking.hashCode()
        result = 31 * result + coastDeceleration.hashCode()
        result = 31 * result + cruiseSpeed.hashCode()
        result = 31 * result + brakingSpeed.hashCode()
        result = 31 * result + accelerationTime.hashCode()
        result = 31 * result + cruiseTime.hashCode()
        result = 31 * result + coastTime.hashCode()
        result = 31 * result + brakingTime.hashCode()
        result = 31 * result + accelerationDistance.hashCode()
        result = 31 * result + cruiseDistance.hashCode()
        result = 31 * result + coastDistance.hashCode()
        return result
    }

    companion object {
        const val MAXIMUM_LENGTH: Long = 1L shl 40
        const val MAXIMUM_DURATION: Long = 1L shl 32
        const val MAXIMUM_RATE: Long = 1L shl 20
        const val MAXIMUM_SECONDS: Long = MAXIMUM_DURATION / 1_000L
        const val INVERSE_ACCELERATION: Long = 56_250_000L
        const val RATIO_DENOMINATOR: Long = 1_000L shl 14

        fun of(
            length: Long,
            duration: Long,
            acceleration: Long,
            braking: Long,
            topSpeed: Long,
            coast: RollingStockPerformance.Coast? = null,
        ): ServiceRunRunningCurve? {
            if (length !in 1L..MAXIMUM_LENGTH ||
                duration !in 1L..MAXIMUM_DURATION ||
                acceleration !in 1L..MAXIMUM_RATE ||
                braking !in 1L..MAXIMUM_RATE ||
                topSpeed !in 1L..MAXIMUM_RATE
            ) {
                return null
            }
            val full = RATIO_DENOMINATOR
            var deceleration = 0L
            var startRatio = full
            if (coast != null &&
                coast.deceleration in 1L..MAXIMUM_RATE &&
                coast.deceleration < braking &&
                coast.speedRatio in 0L..<1_000L
            ) {
                deceleration = coast.deceleration
                startRatio = coast.speedRatio shl 14
            }
            fun solveAt(ratio: Long): ServiceRunRunningCurve? = solve(
                length = length,
                duration = duration,
                acceleration = acceleration,
                braking = braking,
                coastDeceleration = deceleration,
                ratio = ratio,
                topSpeed = topSpeed,
            )
            var curve = solveAt(full) ?: return null
            if (startRatio < full) {
                val deep = solveAt(startRatio)
                if (deep != null) {
                    curve = deep
                } else {
                    var low = startRatio
                    var high = full
                    repeat(14) {
                        val middle = (low + high) / 2L
                        val candidate = solveAt(middle)
                        if (candidate != null) {
                            high = middle
                            curve = candidate
                        } else {
                            low = middle
                        }
                    }
                }
            }
            return curve
        }

        fun of(length: Long, duration: Long, performance: RollingStockPerformance): ServiceRunRunningCurve? {
            of(length, duration, performance.acceleration, performance.braking, performance.topSpeed, performance.coast)
                ?.let { return it }
            val altBraking = performance.alternativeBraking
            if (altBraking != null) {
                of(length, duration, performance.acceleration, altBraking, performance.topSpeed, performance.coast)
                    ?.let { return it }
                val altAcc = performance.alternativeAcceleration
                if (altAcc != null) {
                    of(length, duration, altAcc, altBraking, performance.topSpeed, performance.coast)
                        ?.let { return it }
                }
            }
            return null
        }

        fun leastSeconds(length: Long, performance: RollingStockPerformance): Long? {
            fun builds(seconds: Long): Boolean = of(length, seconds * 1_000L, performance) != null
            if (!builds(MAXIMUM_SECONDS)) return null
            var low = 1L
            var high = MAXIMUM_SECONDS
            while (low < high) {
                val middle = (low + high) / 2L
                if (builds(middle)) {
                    high = middle
                } else {
                    low = middle + 1L
                }
            }
            return low
        }

        private fun solve(
            length: Long,
            duration: Long,
            acceleration: Long,
            braking: Long,
            coastDeceleration: Long,
            ratio: Long,
            topSpeed: Long,
        ): ServiceRunRunningCurve? {
            val full = RATIO_DENOMINATOR
            val coasting = ratio < full
            val half = (INVERSE_ACCELERATION / 2L).toULong() shl 24
            val fullSquared = (full * full).toULong()
            var d = WideInteger.of(half).dividedRoundingDown(acceleration)
            d += WideInteger.product(half, (ratio * (2L * full - ratio)).toULong())
                .dividedRoundingDown(fullSquared).dividedRoundingDown(braking)
            if (coasting) {
                val diff = full - ratio
                d += WideInteger.product(half, (diff * diff).toULong())
                    .dividedRoundingDown(fullSquared).dividedRoundingDown(coastDeceleration)
            }
            val squaredDuration = WideInteger.product(duration, duration).shiftedLeft(24)
            val product = WideInteger.product(d.long, length).multiplied(4uL)
            if (product > squaredDuration) return null
            val root = (squaredDuration - product).squareRoot()
            val denominator = (duration.toULong() shl 12) + root
            val speed = WideInteger.of((2L * length).toULong()).shiftedLeft(44).dividedRoundingDown(denominator)
            if (speed <= WideInteger.ZERO ||
                speed.multiplied(225uL) > WideInteger.product((4L * topSpeed).toULong(), 1uL shl 32)
            ) {
                return null
            }
            val cruiseSpeed = speed.low
            val brakingSpeed = WideInteger.product(cruiseSpeed, ratio.toULong()).dividedRoundingDown(full).low
            fun time(s: ULong, rate: Long): WideInteger =
                WideInteger.product(s, INVERSE_ACCELERATION.toULong()).dividedRoundingDown(rate).shiftedRight(16)
            val accelerationTime = time(cruiseSpeed, acceleration)
            val coastTime = if (coasting) time(cruiseSpeed - brakingSpeed, coastDeceleration) else WideInteger.ZERO
            val brakingTime = time(brakingSpeed, braking)
            val whole = WideInteger.of(duration).shiftedLeft(16)
            val moving = accelerationTime + coastTime + brakingTime
            if (moving > whole) return null
            val cruiseTime = (whole - moving).long
            fun dist(squaredSpeeds: WideInteger, rate: Long): Long =
                squaredSpeeds.multiplied((INVERSE_ACCELERATION / 2L).toULong()).dividedRoundingDown(rate)
                    .shiftedRight(48).long
            val cruiseSquared = WideInteger.product(cruiseSpeed, cruiseSpeed)
            val accelerationDistance = dist(cruiseSquared, acceleration)
            val cruiseDistance = WideInteger.product(cruiseSpeed, cruiseTime.toULong()).shiftedRight(32).long
            val coastDistance = if (coasting) {
                dist(cruiseSquared - WideInteger.product(brakingSpeed, brakingSpeed), coastDeceleration)
            } else {
                0L
            }
            return ServiceRunRunningCurve(
                length = length,
                duration = duration,
                acceleration = acceleration,
                braking = braking,
                coastDeceleration = if (coasting) coastDeceleration else 0L,
                cruiseSpeed = cruiseSpeed,
                brakingSpeed = brakingSpeed,
                accelerationTime = accelerationTime.long,
                cruiseTime = cruiseTime,
                coastTime = coastTime.long,
                brakingTime = brakingTime.long,
                accelerationDistance = accelerationDistance,
                cruiseDistance = cruiseDistance,
                coastDistance = coastDistance,
            )
        }
    }
}

/** Exact integer running curve under speed limits (`LimitedRunningCurve`, decision 217). */
internal data class ServiceRunLimitedCurve(
    /** World units. */
    val length: Long,
    /** Milliseconds. */
    val duration: Long,
    val phases: List<Phase>,
) {
    /** One stretch of the run at a constant rate. */
    data class Phase(
        val start: Long,
        val time: Long,
        val distance: Long,
        val elapsed: Long,
        val speed: Long,
        val rate: Long,
    )

    internal data class Zone(val start: Long, val end: Long, val limit: Long?)

    private fun phaseIndexAt(value: Long, key: (Phase) -> Long): Int {
        var low = 0
        var high = phases.size - 1
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (key(phases[middle]) <= value) {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return low
    }

    /** How far the train has run [at] milliseconds after leaving, in world units (rounded down). */
    fun distance(at: Long): Long {
        if (at <= 0L || phases.isEmpty()) return 0L
        if (at >= duration) return length
        val moment = at shl 16
        val phase = phases[phaseIndexAt(moment) { it.time }]
        val elapsed = minOf(moment - phase.time, phase.elapsed)
        val run = WideInteger.product(phase.speed, elapsed).shiftedRight(20).long
        val change = WideInteger.product(elapsed, elapsed).multiplied(abs(phase.rate))
            .dividedRoundingDown(2L * INVERSE_RATE).shiftedRight(16).long
        val covered = if (phase.rate >= 0L) run + change else maxOf(0L, run - change)
        return minOf(length, (phase.start + minOf(phase.distance, covered)) shr 16)
    }

    /** How many milliseconds after leaving the train has run [atDistance] world units (rounded down). */
    fun time(atDistance: Long): Long {
        if (atDistance <= 0L || phases.isEmpty()) return 0L
        if (atDistance >= length) {
            val total = phases.fold(0L) { acc, phase -> Math.addExact(acc, phase.elapsed) }
            return minOf(duration, total shr 16)
        }
        val point = atDistance shl 16
        val phase = phases[phaseIndexAt(point) { it.start }]
        val along = minOf(point - phase.start, phase.distance)
        val elapsed: Long = if (phase.rate == 0L) {
            if (phase.speed > 0L) WideInteger.product(along, 1L shl 20).dividedRoundingDown(phase.speed).long else 0L
        } else {
            val squared = phase.speed * phase.speed
            val change = gain(along, abs(phase.rate))
            val speed = FixedPoint.squareRoot(if (phase.rate > 0L) squared + change else maxOf(0L, squared - change))
            WideInteger.product(abs(speed - phase.speed), INVERSE_RATE)
                .dividedRoundingDown(abs(phase.rate) * 16L).long
        }
        return minOf(duration, (phase.time + minOf(elapsed, phase.elapsed)) shr 16)
    }

    /** The train's speed [at] milliseconds after leaving, in km/h, rounded down. */
    fun speed(at: Long): Long {
        if (at <= 0L || phases.isEmpty()) return 0L
        val moment = at shl 16
        val index = phaseIndexAt(moment) { it.time }
        val phase = phases[index]
        val elapsed = moment - phase.time
        if (elapsed > phase.elapsed && index >= phases.size - 1) return 0L
        val change = WideInteger.product(abs(phase.rate), minOf(elapsed, phase.elapsed)).shiftedLeft(4)
            .dividedRoundingDown(INVERSE_RATE).long
        val speed = if (phase.rate >= 0L) phase.speed + change else maxOf(0L, phase.speed - change)
        return speed * 225L / (4L shl 20)
    }

    companion object {
        const val MAXIMUM_SPEED: Long = 2_000L
        const val INVERSE_RATE: Long = 56_250_000L

        fun speed(kmh: Long): Long = kmh * (4L shl 20) / 225L

        fun of(
            length: Long,
            duration: Long,
            acceleration: Long,
            braking: Long,
            topSpeed: Long,
            limits: List<TrackSpeedLimit>,
        ): ServiceRunLimitedCurve? {
            if (length !in 1L..ServiceRunRunningCurve.MAXIMUM_LENGTH ||
                duration !in 1L..ServiceRunRunningCurve.MAXIMUM_DURATION ||
                acceleration !in 1L..ServiceRunRunningCurve.MAXIMUM_RATE ||
                braking !in 1L..ServiceRunRunningCurve.MAXIMUM_RATE ||
                topSpeed < 1L
            ) {
                return null
            }
            val zones = zones(length, limits)
            val top = speed(minOf(topSpeed, MAXIMUM_SPEED))
            val whole = duration shl 16
            fun totalTime(cap: Long): Long =
                phases(zones, cap, acceleration, braking).fold(0L) { acc, phase -> Math.addExact(acc, phase.elapsed) }
            if (top < 1L || totalTime(top) > whole) return null
            var low = minOf(top, maxOf(1L, (length shl 20) / duration))
            var high = top
            while (high - low > maxOf(1L, low shr 12)) {
                val middle = (low + high) / 2L
                if (totalTime(middle) <= whole) {
                    high = middle
                } else {
                    low = middle + 1L
                }
            }
            return ServiceRunLimitedCurve(
                length = length,
                duration = duration,
                phases = phases(zones, high, acceleration, braking),
            )
        }

        fun of(
            length: Long,
            duration: Long,
            performance: RollingStockPerformance,
            limits: List<TrackSpeedLimit>,
        ): ServiceRunLimitedCurve? {
            for ((acceleration, braking) in rates(performance)) {
                of(length, duration, acceleration, braking, performance.topSpeed, limits)?.let { return it }
            }
            return null
        }

        fun rates(performance: RollingStockPerformance): List<Pair<Long, Long>> {
            val result = mutableListOf(performance.acceleration to performance.braking)
            val altBraking = performance.alternativeBraking
            if (altBraking != null) {
                result += performance.acceleration to altBraking
                val altAcc = performance.alternativeAcceleration
                if (altAcc != null) {
                    result += altAcc to altBraking
                }
            }
            return result
        }

        fun leastSeconds(
            length: Long,
            performance: RollingStockPerformance,
            limits: List<TrackSpeedLimit>,
        ): Long? {
            val fastest = fastest(length, performance, limits) ?: return null
            val step = 1_000L shl 16
            val least = (fastest + step - 1L) / step
            if (least > ServiceRunRunningCurve.MAXIMUM_SECONDS) return null
            return maxOf(1L, least)
        }

        fun fastest(
            length: Long,
            performance: RollingStockPerformance,
            limits: List<TrackSpeedLimit>,
        ): Long? {
            if (length !in 1L..ServiceRunRunningCurve.MAXIMUM_LENGTH || performance.topSpeed < 1L) return null
            val zones = zones(length, limits)
            val top = speed(minOf(performance.topSpeed, MAXIMUM_SPEED))
            if (top < 1L) return null
            var best: Long? = null
            for ((acceleration, braking) in rates(performance)) {
                if (acceleration !in 1L..ServiceRunRunningCurve.MAXIMUM_RATE ||
                    braking !in 1L..ServiceRunRunningCurve.MAXIMUM_RATE
                ) {
                    continue
                }
                val total = phases(zones, top, acceleration, braking).fold(0L) { acc, phase -> Math.addExact(acc, phase.elapsed) }
                if (best == null || total < best) best = total
            }
            return best
        }

        internal fun zones(length: Long, limits: List<TrackSpeedLimit>): List<Zone> {
            val result = mutableListOf<Zone>()
            var reached = 0L
            for (limit in CurveSpeedLimitEngine.merged(limits, within = length)) {
                if (limit.start > reached) {
                    result += Zone(reached shl 16, limit.start shl 16, null)
                }
                result += Zone(limit.start shl 16, limit.end shl 16, speed(minOf(limit.speed, MAXIMUM_SPEED)))
                reached = limit.end
            }
            if (reached < length) {
                result += Zone(reached shl 16, length shl 16, null)
            }
            return result
        }

        internal fun gain(distance: Long, rate: Long): Long {
            val value = WideInteger.product(distance, rate).shiftedLeft(25).dividedRoundingDown(INVERSE_RATE)
            val cap = WideInteger.of(1L shl 62)
            return if (value < cap) value.long else 1L shl 62
        }

        internal fun reach(squares: Long, rate: Long): Long =
            WideInteger.product(squares, INVERSE_RATE).dividedRoundingDown(rate).shiftedRight(25).long

        internal fun phases(zones: List<Zone>, cap: Long, acceleration: Long, braking: Long): List<Phase> {
            val count = zones.size
            val caps = LongArray(count) { k -> minOf(cap, zones[k].limit ?: cap) }
            val forward = LongArray(count + 1)
            val backward = LongArray(count + 1)
            for (k in 0 until count) {
                val squared = caps[k] * caps[k]
                val reached = if (k == 0) 0L else minOf(forward[k], squared)
                forward[k] = reached
                forward[k + 1] = minOf(squared, reached + gain(zones[k].end - zones[k].start, acceleration))
            }
            for (k in count - 1 downTo 0) {
                val squared = caps[k] * caps[k]
                val left = if (k == count - 1) 0L else minOf(backward[k + 1], squared)
                backward[k + 1] = left
                backward[k] = minOf(squared, left + gain(zones[k].end - zones[k].start, braking))
            }
            val result = mutableListOf<Phase>()
            var time = 0L
            fun add(start: Long, end: Long, first: Long, last: Long, rate: Long) {
                if (end <= start) return
                val v0 = FixedPoint.squareRoot(first)
                val v1 = FixedPoint.squareRoot(last)
                val elapsed = if (rate == 0L) {
                    if (v0 > 0L) WideInteger.product(end - start, 1L shl 20).dividedRoundingDown(v0).long else 0L
                } else {
                    WideInteger.product(abs(v1 - v0), INVERSE_RATE).dividedRoundingDown(abs(rate) * 16L).long
                }
                result += Phase(start = start, time = time, distance = end - start, elapsed = elapsed, speed = v0, rate = rate)
                time += elapsed
            }
            for (k in 0 until count) {
                val start = zones[k].start
                val end = zones[k].end
                val length = end - start
                val squared = caps[k] * caps[k]
                val entry = minOf(forward[k], backward[k])
                val exit = minOf(forward[k + 1], backward[k + 1])
                val rising = reach(squared - entry, acceleration)
                val falling = reach(squared - exit, braking)
                if (rising + falling <= length) {
                    add(start, start + rising, entry, squared, acceleration)
                    add(start + rising, end - falling, squared, squared, 0L)
                    add(end - falling, end, squared, exit, -braking)
                } else {
                    val up = gain(length, braking) + exit - entry
                    val meet = if (up <= 0L) {
                        0L
                    } else {
                        minOf(
                            length,
                            WideInteger.product(up, length)
                                .dividedRoundingDown(gain(length, acceleration) + gain(length, braking)).long,
                        )
                    }
                    val peak = minOf(squared, maxOf(entry + gain(meet, acceleration), exit))
                    add(start, start + meet, entry, peak, acceleration)
                    add(start + meet, end, peak, exit, -braking)
                }
            }
            return result
        }
    }
}

/** The curve a service's run follows (`RunCurve`, decisions 217 and 1061). */
internal sealed interface ServiceRunCurve {
    val length: Long
    val duration: Long

    fun distance(at: Long): Long
    fun time(atDistance: Long): Long

    data class Plain(val curve: ServiceRunRunningCurve) : ServiceRunCurve {
        override val length: Long get() = curve.length
        override val duration: Long get() = curve.duration
        override fun distance(at: Long): Long = curve.distance(at)
        override fun time(atDistance: Long): Long = curve.time(atDistance)
    }

    data class Limited(val curve: ServiceRunLimitedCurve) : ServiceRunCurve {
        override val length: Long get() = curve.length
        override val duration: Long get() = curve.duration
        override fun distance(at: Long): Long = curve.distance(at)
        override fun time(atDistance: Long): Long = curve.time(atDistance)
    }

    companion object {
        const val APPROACH_SPEED_PERCENT: Long = 45L
        const val APPROACH_SHARE: Long = 4L
        const val APPROACH_MINIMUM_LENGTH: Long = 15_000L * WorldCoordinate.UNITS_PER_METRE
        const val APPROACH_MINIMUM_TOP_SPEED: Long = 120L

        fun of(
            length: Long,
            duration: Long,
            performance: RollingStockPerformance,
            limits: List<TrackSpeedLimit> = emptyList(),
        ): ServiceRunCurve? {
            val binding = binding(limits, performance)
            val approach = approach(length, duration, performance, binding)
            if (approach != null) {
                ServiceRunLimitedCurve.of(length, duration, performance, binding + approach)?.let { return Limited(it) }
            }
            return if (binding.isEmpty()) {
                ServiceRunRunningCurve.of(length, duration, performance)?.let { Plain(it) }
            } else {
                ServiceRunLimitedCurve.of(length, duration, performance, binding)?.let { Limited(it) }
            }
        }

        fun leastSeconds(
            length: Long,
            performance: RollingStockPerformance,
            limits: List<TrackSpeedLimit> = emptyList(),
        ): Long? {
            val binding = binding(limits, performance)
            return if (binding.isEmpty()) {
                ServiceRunRunningCurve.leastSeconds(length, performance)
            } else {
                ServiceRunLimitedCurve.leastSeconds(length, performance, binding)
            }
        }

        fun fits(
            length: Long,
            duration: Long,
            performance: RollingStockPerformance,
            limits: List<TrackSpeedLimit> = emptyList(),
        ): Boolean {
            val binding = binding(limits, performance)
            if (binding.isEmpty()) return ServiceRunRunningCurve.of(length, duration, performance) != null
            val fastest = ServiceRunLimitedCurve.fastest(length, performance, binding) ?: return false
            return fastest <= (duration shl 16)
        }

        internal fun approach(
            length: Long,
            duration: Long,
            performance: RollingStockPerformance,
            limits: List<TrackSpeedLimit>,
        ): TrackSpeedLimit? {
            val kmh = performance.topSpeed * APPROACH_SPEED_PERCENT / 100L
            val longest = length / APPROACH_SHARE
            if (performance.topSpeed < APPROACH_MINIMUM_TOP_SPEED ||
                length < APPROACH_MINIMUM_LENGTH ||
                length !in 1L..ServiceRunRunningCurve.MAXIMUM_LENGTH ||
                duration !in 1L..ServiceRunRunningCurve.MAXIMUM_DURATION ||
                performance.acceleration !in 1L..ServiceRunRunningCurve.MAXIMUM_RATE ||
                performance.braking !in 1L..ServiceRunRunningCurve.MAXIMUM_RATE ||
                kmh < 1L || longest < 1L
            ) {
                return null
            }
            val top = ServiceRunLimitedCurve.speed(minOf(performance.topSpeed, ServiceRunLimitedCurve.MAXIMUM_SPEED))
            val slow = ServiceRunLimitedCurve.speed(minOf(kmh, ServiceRunLimitedCurve.MAXIMUM_SPEED))
            if (slow < 1L || slow >= top) return null
            val whole = duration shl 16
            fun totalTime(activeLimits: List<TrackSpeedLimit>, cap: Long): Long =
                ServiceRunLimitedCurve.phases(
                    ServiceRunLimitedCurve.zones(length, activeLimits),
                    cap,
                    performance.acceleration,
                    performance.braking,
                ).fold(0L) { acc, phase -> Math.addExact(acc, phase.elapsed) }
            fun stretch(distance: Long): TrackSpeedLimit =
                TrackSpeedLimit(start = length - distance, end = length, speed = kmh)
            if (totalTime(limits, top) + (1_000L shl 16) > whole || totalTime(limits, slow) <= whole) return null
            if (totalTime(limits + stretch(longest), top) <= whole) return stretch(longest)
            var low = 0L
            var high = longest
            while (high - low > maxOf(1L, longest shr 12)) {
                val middle = (low + high) / 2L
                if (totalTime(limits + stretch(middle), top) <= whole) {
                    low = middle
                } else {
                    high = middle
                }
            }
            return if (low >= 1L) stretch(low) else null
        }

        internal fun binding(
            limits: List<TrackSpeedLimit>,
            performance: RollingStockPerformance,
        ): List<TrackSpeedLimit> = limits.filter { it.speed < performance.topSpeed }
    }
}

/**
 * The run of a service's train from the call it left to the next (`ServiceRun`,
 * Stage W2c, decisions 40, 217, 228 and 1061).
 *
 * The cached solved curve is transient: it is never saved to JSON and is
 * ignored by [equals] and [hashCode].
 */
internal class ServiceRun private constructor(
    val start: GameTime,
    val length: Long,
    val seconds: Long,
    val limits: List<TrackSpeedLimit>,
    private val solved: Solved?,
) : MultiRegionEncodable {
    private data class Solved(
        val curve: ServiceRunCurve,
        val performance: RollingStockPerformance,
    )

    constructor(
        start: GameTime,
        length: Long,
        seconds: Long,
        limits: List<TrackSpeedLimit> = emptyList(),
    ) : this(start, length, seconds, limits, null)

    /** Whether [solved] currently holds a precomputed curve (for inspection in tests). */
    internal val hasSolvedCurve: Boolean get() = solved != null

    /** This run with its curve for [performance] worked out and kept (`ServiceRun.solving(for:)`). */
    fun solving(forPerformance: RollingStockPerformance): ServiceRun {
        if (solved?.performance == forPerformance) return this
        val computed = curve(forPerformance) ?: return this
        return ServiceRun(start, length, seconds, limits, Solved(computed, forPerformance))
    }

    /** This run set off [by] seconds later, keeping its cached curve (`ServiceRun.delayed(by:)`). */
    fun delayed(by: Long): ServiceRun =
        ServiceRun(ServiceRunEngine.saturatingPlus(start, by), length, seconds, limits, solved)

    /** When the run is over (`ServiceRun.end`). */
    val end: GameTime
        get() = ServiceRunEngine.saturatingPlus(start, seconds)

    /** The curve [forPerformance] builds for the run, or `null` if it builds none (`ServiceRun.curve(for:)`). */
    fun curve(forPerformance: RollingStockPerformance): ServiceRunCurve? {
        if (solved != null && solved.performance == forPerformance) return solved.curve
        return ServiceRunCurve.of(length, Math.multiplyExact(seconds, 1_000L), forPerformance, limits)
    }

    /**
     * World units [curve] takes the train from [from] to [to] (`from <= to`):
     * how far it has come by [to] less how far by [from] (`ServiceRun.distance(on:from:to:)`).
     */
    fun distance(on: ServiceRunCurve, from: GameTime, to: GameTime): Long =
        Math.subtractExact(covered(on, to), covered(on, from))

    private fun covered(on: ServiceRunCurve, by: GameTime): Long {
        if (by <= start) return 0L
        val elapsed = by.seconds - start.seconds
        val overflow = ((by.seconds xor start.seconds) and (by.seconds xor elapsed)) < 0L
        return if (overflow || elapsed >= seconds) length else on.distance(Math.multiplyExact(elapsed, 1_000L))
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ServiceRun) return false
        return start == other.start && length == other.length && seconds == other.seconds && limits == other.limits
    }

    override fun hashCode(): Int {
        var result = start.hashCode()
        result = 31 * result + length.hashCode()
        result = 31 * result + seconds.hashCode()
        result = 31 * result + limits.hashCode()
        return result
    }

    override fun toString(): String =
        "ServiceRun(start=$start, length=$length, seconds=$seconds, limits=$limits)"

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "start" to MultiRegionJson.number(start.seconds),
        "length" to MultiRegionJson.number(length),
        "seconds" to MultiRegionJson.number(seconds),
        "limits" to if (limits.isNotEmpty()) MultiRegionJson.array(limits) else null,
    )

    companion object {
        /** Decodes `{"start", "length", "seconds", "limits"?}` with Swift's validation rules. */
        fun fromJson(json: JsonValue): ServiceRun {
            val container = MultiRegionJsonObject(json)
            val start = GameTime(container.long("start"))
            val length = container.long("length")
            val seconds = container.long("seconds")
            if (length < 1L) {
                throw MultiRegionDecodingException("A run's length must be at least 1.")
            }
            if (seconds !in 1L..ServiceRunRunningCurve.MAXIMUM_SECONDS) {
                throw MultiRegionDecodingException("A run takes 1 to ${ServiceRunRunningCurve.MAXIMUM_SECONDS} seconds.")
            }
            val limits = if ("limits" in container.keys) {
                container.list("limits", TrackSpeedLimit::fromJson)
            } else {
                emptyList()
            }
            if (!limits.all { it.start in 0L..<it.end && it.end <= length && it.speed >= 1L }) {
                throw MultiRegionDecodingException(
                    "A run's speed limits must lie within it, each over some way, at 1 km/h or more.",
                )
            }
            return ServiceRun(start = start, length = length, seconds = seconds, limits = limits)
        }

        fun fromJson(text: String): ServiceRun = fromJson(MultiRegionJson.parse(text))
    }
}

/** Shared helpers for [ServiceRun] and [RealisticOperationEngine]. */
internal object ServiceRunEngine {
    /** `time` plus `seconds`, saturating at `Long.MIN_VALUE` / `Long.MAX_VALUE` (`GameWorld.saturating(_:plus:)`). */
    fun saturatingPlus(time: GameTime, seconds: Long): GameTime {
        val sum = time.seconds + seconds
        val overflow = ((time.seconds xor sum) and (seconds xor sum)) < 0L
        return GameTime(if (overflow) (if (seconds < 0L) Long.MIN_VALUE else Long.MAX_VALUE) else sum)
    }

    /** Whether [performance] is valid (`TrainPerformance.isValid`). */
    fun isPerformanceValid(performance: RollingStockPerformance): Boolean {
        val range = 1L..ServiceRunRunningCurve.MAXIMUM_RATE
        if (performance.acceleration !in range ||
            performance.braking !in range ||
            performance.topSpeed !in range ||
            (performance.alternativeAcceleration != null && performance.alternativeAcceleration !in range) ||
            (performance.alternativeBraking != null && performance.alternativeBraking !in range)
        ) {
            return false
        }
        val coast = performance.coast ?: return true
        return coast.deceleration in range &&
            coast.deceleration < performance.braking &&
            coast.speedRatio in 0L..<1_000L
    }

    /** Whether [performance] accelerates, brakes and coasts as `PERF_HSR` (`TrainPerformance.isHighSpeed`). */
    fun isPerformanceHighSpeed(performance: RollingStockPerformance): Boolean =
        performance.copy(topSpeed = RollingStockPerformance.HIGH_SPEED.topSpeed) == RollingStockPerformance.HIGH_SPEED
}
