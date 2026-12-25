package io.github.a91453.railwaygame

/*
 * Decision 2191 (Android 1:1 port of Phase 4.7 Stage W1, ARCHITECTURE
 * decision 33): `Sources/GameCore/Railway/RunningCurve.swift`, rule for rule:
 * how far a train has run, a given time after leaving a stop, on a run that
 * must cover a given distance in a given time.
 *
 * Integers at stated scales, as in GameCore: distance in world units (1/64 m),
 * time in milliseconds, rates in thousandths of a km/h per second, top speed
 * in km/h, and the coasting ratio over 1000 * 2^14. Square roots are integer
 * square roots and every other quantity is an exact floor.
 *
 * `TrainPerformance`, its presets, validity and JSON, which the same Swift file
 * holds, are decision 2178's [TrainPerformance]. Decision 2180 carries the part
 * of this solver `ServiceRun` needs ([ServiceRunRunningCurve]); the tests hold
 * the two to the same answers.
 *
 * GameCore stays the only authority for a running game. Where Swift traps on
 * overflow this throws [ArithmeticException], and where it stops on a
 * precondition [IllegalArgumentException]. Change iOS first: the tests lock
 * the Swift source.
 */

/** The running curve of a train between two stops (`RunningCurve.swift`). */
internal object RunningCurveEngine {
    /** The longest run a curve is built for, in world units (`RunningCurve.maximumLength`). */
    const val MAXIMUM_LENGTH: Long = 1L shl 40

    /** The longest time a curve is built for, in milliseconds (`RunningCurve.maximumDuration`). */
    const val MAXIMUM_DURATION: Long = 1L shl 32

    /** The largest rate (thousandths of a km/h per second) and top speed (km/h) accepted (`RunningCurve.maximumRate`). */
    const val MAXIMUM_RATE: Long = 1L shl 20

    /** The most whole seconds in [MAXIMUM_DURATION] (`RunningCurve.maximumSeconds`). */
    const val MAXIMUM_SECONDS: Long = MAXIMUM_DURATION / 1_000L

    /**
     * 1 / a in ms² per world unit is this divided by the acceleration in
     * thousandths of a km/h per second (`RunningCurve.inverseAcceleration`).
     */
    const val INVERSE_ACCELERATION: Long = 56_250_000L

    /** The coasting ratio's denominator: thousandths, halved fourteen times (`RunningCurve.ratioDenominator`). */
    const val RATIO_DENOMINATOR: Long = 1_000L shl 14

    /**
     * The run of a train between two stops (`RunningCurve`, Stage W1): it
     * covers [length] in [duration], accelerating, cruising, coasting when its
     * performance has a coast, and braking to a stand at the end.
     *
     * Speeds are world units per millisecond * 2^32; times are milliseconds *
     * 2^16; distances but [length] are world units * 2^16. Built by [curve].
     */
    data class RunningCurve(
        /** World units. */
        val length: Long,
        /** Milliseconds. */
        val duration: Long,
        val acceleration: Long,
        val braking: Long,
        val coastDeceleration: Long,
        val cruiseSpeed: ULong,
        val brakingSpeed: ULong,
        val accelerationTime: Long,
        val cruiseTime: Long,
        val coastTime: Long,
        val brakingTime: Long,
        val accelerationDistance: Long,
        val cruiseDistance: Long,
        val coastDistance: Long,
    ) {
        /**
         * How far the train has run [time] milliseconds after leaving, in
         * world units, rounded down: 0 up to the start and [length] from
         * [duration] on (`RunningCurve.distance(at:)`).
         */
        fun distance(time: Long): Long {
            if (time <= 0L) return 0L
            if (time >= duration) return length
            val moment = time shl 16
            val cruiseEnd = Math.addExact(accelerationTime, cruiseTime)
            val coastEnd = Math.addExact(cruiseEnd, coastTime)
            val value = if (moment < accelerationTime) {
                // ½·a·t² = a·t² ÷ 112,500,000, straight from the whole time.
                WideInteger.product(time, time).multiplied(acceleration)
                    .dividedRoundingDown(2L * INVERSE_ACCELERATION).long shl 16
            } else if (moment < cruiseEnd) {
                Math.addExact(accelerationDistance, run(cruiseSpeed, moment - accelerationTime))
            } else if (moment < coastEnd) {
                val elapsed = moment - cruiseEnd
                val covered = Math.addExact(Math.addExact(accelerationDistance, cruiseDistance), run(cruiseSpeed, elapsed))
                Math.subtractExact(covered, slowing(coastDeceleration, elapsed))
            } else {
                val elapsed = moment - coastEnd
                val before = Math.addExact(Math.addExact(accelerationDistance, cruiseDistance), coastDistance)
                Math.subtractExact(Math.addExact(before, run(brakingSpeed, elapsed)), slowing(braking, elapsed))
            }
            return minOf(maxOf(value shr 16, 0L), length)
        }

        /**
         * How many milliseconds after leaving the train has run [distance]
         * world units, rounded down: 0 up to the start and [duration] from
         * [length] on (`RunningCurve.time(atDistance:)`).
         */
        fun timeAtDistance(distance: Long): Long {
            if (distance <= 0L) return 0L
            if (distance >= length) return duration
            val point = distance shl 16
            val cruiseEnd = Math.addExact(accelerationDistance, cruiseDistance)
            val coastEnd = Math.addExact(cruiseEnd, coastDistance)
            val value = if (point < accelerationDistance) {
                // √(2d/a) = √(d × 112,500,000 ÷ a), taken × 2^16.
                WideInteger.of(
                    WideInteger.product(distance, 2L * INVERSE_ACCELERATION).shiftedLeft(32)
                        .dividedRoundingDown(acceleration).squareRoot(),
                ).long
            } else if (point < cruiseEnd) {
                Math.addExact(
                    accelerationTime,
                    WideInteger.of(point - accelerationDistance).shiftedLeft(32).dividedRoundingDown(cruiseSpeed).long,
                )
            } else if (point < coastEnd) {
                val rest = point - cruiseEnd
                Math.addExact(
                    Math.addExact(accelerationTime, cruiseTime),
                    remainingSlowdown(cruiseSpeed, coastDeceleration, rest) ?: coastTime,
                )
            } else {
                val rest = maxOf(0L, point - coastEnd)
                Math.addExact(
                    Math.addExact(Math.addExact(accelerationTime, cruiseTime), coastTime),
                    remainingSlowdown(brakingSpeed, braking, rest) ?: brakingTime,
                )
            }
            return minOf(maxOf(value shr 16, 0L), duration)
        }

        /** v·τ × 2^16 world units for a speed × 2^32 and a time × 2^16. */
        private fun run(speed: ULong, elapsed: Long): Long =
            WideInteger.product(speed, unsigned(elapsed)).shiftedRight(32).long

        /** ½·r·τ² × 2^16 world units for a rate in thousandths of a km/h per second and a time × 2^16. */
        private fun slowing(rate: Long, elapsed: Long): Long =
            WideInteger.product(elapsed, elapsed).multiplied(rate)
                .dividedRoundingDown(2L * INVERSE_ACCELERATION).shiftedRight(16).long

        /**
         * (v − √(v² − 2r·d)) ÷ r × 2^16 ms: the time to cover [rest] (world
         * units × 2^16) while slowing from [speed] at [rate], or `null` where
         * the discriminant is not positive.
         */
        private fun remainingSlowdown(speed: ULong, rate: Long, rest: Long): Long? {
            val squared = WideInteger.product(speed, speed)
            val lost = WideInteger.product(rate, rest).shiftedLeft(49).dividedRoundingDown(INVERSE_ACCELERATION)
            if (lost >= squared) return null
            val root = (squared - lost).squareRoot()
            return WideInteger.product(speed - root, INVERSE_ACCELERATION.toULong()).dividedRoundingDown(rate)
                .shiftedRight(16).long
        }
    }

    /**
     * The curve for a run of [length] world units in [duration] milliseconds,
     * or `null` where none can be built or a value is out of range
     * (`RunningCurve.init(length:duration:acceleration:braking:topSpeed:coast:)`).
     *
     * Without a coast, or with one whose deceleration is not below the
     * braking, the train cruises until it brakes. With one, it first tries the
     * coast's speed ratio; if that passes the top speed, it bisects the ratio
     * fourteen times between it and 1 and keeps the last ratio that fits.
     */
    fun curve(
        length: Long,
        duration: Long,
        acceleration: Long,
        braking: Long,
        topSpeed: Long,
        coast: TrainPerformance.Coast? = null,
    ): RunningCurve? {
        if (length !in 1L..MAXIMUM_LENGTH || duration !in 1L..MAXIMUM_DURATION || acceleration !in 1L..MAXIMUM_RATE ||
            braking !in 1L..MAXIMUM_RATE || topSpeed !in 1L..MAXIMUM_RATE
        ) {
            return null
        }
        val full = RATIO_DENOMINATOR
        var deceleration = 0L
        var startRatio = full
        if (coast != null && coast.deceleration in 1L..MAXIMUM_RATE && coast.deceleration < braking && coast.speedRatio in 0L..<1_000L) {
            deceleration = coast.deceleration
            startRatio = coast.speedRatio shl 14
        }
        fun solve(ratio: Long): RunningCurve? = solve(length, duration, acceleration, braking, deceleration, ratio, topSpeed)
        var curve = solve(full) ?: return null
        if (startRatio < full) {
            val deep = solve(startRatio)
            if (deep != null) {
                curve = deep
            } else {
                var low = startRatio
                var high = full
                repeat(14) {
                    val middle = (low + high) / 2L
                    val candidate = solve(middle)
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

    /**
     * The curve [performance] gives a run: with its acceleration and braking;
     * failing that, with its alternative braking; failing that, with both
     * alternatives (`RunningCurve.init(length:duration:performance:)`).
     */
    fun curve(length: Long, duration: Long, performance: TrainPerformance): RunningCurve? {
        curve(length, duration, performance.acceleration, performance.braking, performance.topSpeed, performance.coast)
            ?.let { return it }
        val braking = performance.alternativeBraking ?: return null
        curve(length, duration, performance.acceleration, braking, performance.topSpeed, performance.coast)
            ?.let { return it }
        val acceleration = performance.alternativeAcceleration ?: return null
        return curve(length, duration, acceleration, braking, performance.topSpeed, performance.coast)
    }

    /**
     * The least whole second in which [performance] builds a curve for a run
     * of [length] world units, or `null` if it builds none in up to
     * [MAXIMUM_SECONDS] (`RunningCurve.leastSeconds(length:performance:)`).
     */
    fun leastSeconds(length: Long, performance: TrainPerformance): Long? {
        fun builds(seconds: Long): Boolean = curve(length, seconds * 1_000L, performance) != null
        if (!builds(MAXIMUM_SECONDS)) return null
        var low = 1L
        var high = MAXIMUM_SECONDS
        while (low < high) {
            val middle = (low + high) / 2L
            if (builds(middle)) high = middle else low = middle + 1L
        }
        return low
    }

    /**
     * `RunningCurve.solve`: the curve at the speed ratio [ratio] over
     * [RATIO_DENOMINATOR] (the whole denominator is no coast), or `null` when
     * there is none or it is faster than [topSpeed].
     *
     * With a the acceleration, b the braking, c the coasting deceleration and
     * ρ the ratio, D = 1/(2a) + (1 − ρ)²/(2c) + ρ(2 − ρ)/(2b) is kept × 2^24,
     * and the cruise speed is 2L ÷ (T + √(T² − 4DL)).
     */
    private fun solve(
        length: Long,
        duration: Long,
        acceleration: Long,
        braking: Long,
        coastDeceleration: Long,
        ratio: Long,
        topSpeed: Long,
    ): RunningCurve? {
        val full = RATIO_DENOMINATOR
        val coasting = ratio < full
        // 1/(2a) × 2^24 = 28,125,000 × 2^24 ÷ a.
        val half = (INVERSE_ACCELERATION / 2L).toULong() shl 24
        val fullSquared = (full * full).toULong()
        var d = WideInteger.of(half).dividedRoundingDown(acceleration)
        d += WideInteger.product(half, (ratio * (2L * full - ratio)).toULong())
            .dividedRoundingDown(fullSquared).dividedRoundingDown(braking)
        if (coasting) {
            d += WideInteger.product(half, ((full - ratio) * (full - ratio)).toULong())
                .dividedRoundingDown(fullSquared).dividedRoundingDown(coastDeceleration)
        }
        val squaredDuration = WideInteger.product(duration, duration).shiftedLeft(24)
        val product = WideInteger.product(d.long, length).multiplied(4uL)
        if (product > squaredDuration) return null
        val root = (squaredDuration - product).squareRoot()
        val denominator = (duration.toULong() shl 12) + root
        val speed = WideInteger.of((2L * length).toULong()).shiftedLeft(44).dividedRoundingDown(denominator)
        // vc > 0, and vc ≤ vmax with vmax = v km/h = 4v ÷ 225 world units per ms.
        if (speed <= WideInteger.ZERO || speed.multiplied(225uL) > WideInteger.product((4L * topSpeed).toULong(), 1uL shl 32)) return null
        val cruiseSpeed = speed.low
        val brakingSpeed = WideInteger.product(cruiseSpeed, ratio.toULong()).dividedRoundingDown(full).low
        fun time(changed: ULong, rate: Long): WideInteger =
            WideInteger.product(changed, INVERSE_ACCELERATION.toULong()).dividedRoundingDown(rate).shiftedRight(16)
        val accelerationTime = time(cruiseSpeed, acceleration)
        val coastTime = if (coasting) time(cruiseSpeed - brakingSpeed, coastDeceleration) else WideInteger.ZERO
        val brakingTime = time(brakingSpeed, braking)
        val whole = WideInteger.of(duration).shiftedLeft(16)
        val moving = accelerationTime + coastTime + brakingTime
        if (moving > whole) return null
        val cruiseTime = (whole - moving).long
        fun distance(squaredSpeeds: WideInteger, rate: Long): Long =
            squaredSpeeds.multiplied((INVERSE_ACCELERATION / 2L).toULong()).dividedRoundingDown(rate).shiftedRight(48).long
        val cruiseSquared = WideInteger.product(cruiseSpeed, cruiseSpeed)
        return RunningCurve(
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
            accelerationDistance = distance(cruiseSquared, acceleration),
            cruiseDistance = WideInteger.product(cruiseSpeed, cruiseTime.toULong()).shiftedRight(32).long,
            coastDistance = if (coasting) {
                distance(cruiseSquared - WideInteger.product(brakingSpeed, brakingSpeed), coastDeceleration)
            } else {
                0L
            },
        )
    }

    /** `UInt64(value)`, which stops on a negative value. */
    private fun unsigned(value: Long): ULong {
        require(value >= 0L) { "a time elapsed is not negative" }
        return value.toULong()
    }
}
