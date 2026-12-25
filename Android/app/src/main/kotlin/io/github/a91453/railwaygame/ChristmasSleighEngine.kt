package io.github.a91453.railwaygame

import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Decision 1973: when Santa's sleigh flies over the 3D map at Christmas, and
 * where it is at each moment. The numbers are iOS's `SantaFlight` (decisions
 * 831 and 1954): the show from 18:00 on 24 December to the end of 25 December
 * by the device's own clock, a pass every six minutes; a quieter pass every
 * twenty on the other days of the winter event, 1 December to 6 January
 * (decision 2102), flying home to Rovaniemi. Here a pass
 * comes in from Rovaniemi's way, flies once round the place the camera looked
 * at when it began, and goes on the way it came.
 *
 * Plain Kotlin with no state, no random number and nothing saved: the same
 * moment, place and ground give the same sleigh. It is a picture only; no rule
 * of the game reads it. With Reduce Motion, or the "Festive decorations"
 * switched off, there is none at all, as on iOS.
 */
internal object ChristmasSleighEngine {
    // region When

    /** The season's first day in December and its last in January: iOS's `WinterEvent`. */
    const val FIRST_DAY = 1
    const val LAST_DAY = 6

    /** The show begins at this hour on 24 December and goes on to the end of the 25th. */
    const val SHOW_HOUR = 18

    /** A pass begins every this many seconds: of the show, and on other days counted from the device's midnight. */
    const val SHOW_EVERY = 360L
    const val QUIET_EVERY = 1_200L

    /** Out of season the clock is looked at again after this long at most, so a changed date is noticed. */
    const val LOOK_AGAIN_MILLIS = 1_800_000L

    enum class Season { OFF, QUIET, SHOW }

    /** Which pass it is (0 the first), how many seconds into it, and whether it is the show's. */
    data class Moment(val pass: Int, val seconds: Double, val isShow: Boolean)

    /** What [epochMillis] is by the calendar of [zone]. */
    fun season(epochMillis: Long, zone: ZoneId): Season {
        val local = Instant.ofEpochMilli(epochMillis).atZone(zone)
        val day = local.dayOfMonth
        return when (local.monthValue) {
            12 -> when {
                day == 25 || (day == 24 && local.hour >= SHOW_HOUR) -> Season.SHOW
                day >= FIRST_DAY -> Season.QUIET
                else -> Season.OFF
            }
            1 -> if (day <= LAST_DAY) Season.QUIET else Season.OFF
            else -> Season.OFF
        }
    }

    /**
     * Where the flying stands at [epochMillis]; `null` out of season, with
     * [reduceMotion], and with [switchedOn] false (the settings' "Festive
     * decorations", on by default as in iOS's `SantaFlight.moment`).
     */
    fun moment(epochMillis: Long, zone: ZoneId, reduceMotion: Boolean, switchedOn: Boolean = true): Moment? {
        if (reduceMotion || !switchedOn) return null
        val season = season(epochMillis, zone)
        if (season == Season.OFF) return null
        val isShow = season == Season.SHOW
        val every = if (isShow) SHOW_EVERY else QUIET_EVERY
        val since = max(0L, epochMillis - start(epochMillis, zone, isShow))
        val pass = since / (every * 1_000L)
        return Moment(pass.toInt(), (since - pass * every * 1_000L) / 1_000.0, isShow)
    }

    /** How long until the clock is worth looking at again: the next pass, the show's start, or [LOOK_AGAIN_MILLIS]. Never less than 1 ms. */
    fun millisUntilNextLook(epochMillis: Long, zone: ZoneId): Long {
        val now = Instant.ofEpochMilli(epochMillis).atZone(zone)
        val nextMidnight = now.toLocalDate().plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli() - epochMillis
        var wait = min(LOOK_AGAIN_MILLIS, nextMidnight)
        val moment = moment(epochMillis, zone, reduceMotion = false)
        if (moment != null) {
            val every = if (moment.isShow) SHOW_EVERY else QUIET_EVERY
            wait = min(wait, every * 1_000L - (moment.seconds * 1_000.0).toLong())
            if (!moment.isShow && now.monthValue == 12 && now.dayOfMonth == 24) {
                wait = min(wait, showStart(now.toLocalDate(), zone) - epochMillis)
            }
        }
        return max(1L, wait)
    }

    private fun showStart(eve: LocalDate, zone: ZoneId): Long =
        LocalDateTime.of(eve, LocalTime.of(SHOW_HOUR, 0)).atZone(zone).toInstant().toEpochMilli()

    private fun start(epochMillis: Long, zone: ZoneId, isShow: Boolean): Long {
        val today = Instant.ofEpochMilli(epochMillis).atZone(zone).toLocalDate()
        return if (isShow) showStart(today.withDayOfMonth(24), zone)
        else today.atStartOfDay(zone).truncatedTo(ChronoUnit.SECONDS).toInstant().toEpochMilli()
    }

    // endregion
    // region Where

    /** iOS's numbers: m/s; metres over the ground of the place flown round, and at the least over any ground under the way. */
    const val SPEED = 40.0
    const val CRUISE = 110.0
    const val CLEARANCE = 55.0

    /** How far before and past the round it is flown straight, metres (iOS `reach`). */
    const val REACH = 3_600.0

    /** The round's radius, and over how far it leans into it and out of it, metres. */
    const val RADIUS = 700.0
    const val EASE = 400.0

    /** The most it may bank, degrees (iOS `SantaSleighDrone`). The round's own is 13.1°. */
    const val MOST_BANK = 14.0

    /** Rovaniemi Airport's runway, its north-east end (OpenStreetMap; iOS `SantaFlight.runway`). */
    const val HOME_LATITUDE = 66.575540
    const val HOME_LONGITUDE = 25.850844

    /** How long the round is: once about, with the eased turns at its two ends. */
    const val ROUND = 2 * PI * RADIUS + EASE

    /** How far a pass flies, metres, and for how long, seconds: shorter than [SHOW_EVERY]. */
    const val LENGTH = 2 * REACH + ROUND
    const val SECONDS = LENGTH / SPEED

    private const val GRAVITY = 9.80665
    private const val STEP = 5.0
    private const val GROUND_STEP = 200.0

    /** Where the sleigh is and how it lies: scene metres (x east, y up, z south), radians, [bank] to its right. */
    data class Pose(val x: Double, val y: Double, val z: Double, val bearing: Double, val bank: Double) {
        /** Column-major for Filament, of a model whose x is ahead, y up and z to the right. */
        fun matrix(into: FloatArray) {
            val aheadX = sin(bearing)
            val aheadZ = -cos(bearing)
            val rightX = -aheadZ
            val rightZ = aheadX
            val level = cos(bank)
            val tip = sin(bank)
            into[0] = aheadX.toFloat(); into[1] = 0f; into[2] = aheadZ.toFloat(); into[3] = 0f
            into[4] = (rightX * tip).toFloat(); into[5] = level.toFloat(); into[6] = (rightZ * tip).toFloat(); into[7] = 0f
            into[8] = (rightX * level).toFloat(); into[9] = (-tip).toFloat(); into[10] = (rightZ * level).toFloat(); into[11] = 0f
            into[12] = x.toFloat(); into[13] = y.toFloat(); into[14] = z.toFloat(); into[15] = 1f
        }
    }

    /** One pass's way. Made once as it begins; asking where the sleigh is then adds nothing up. */
    class Track internal constructor(
        private val centreX: Double,
        private val centreZ: Double,
        /** The way it comes in and goes out, radians clockwise from north. */
        val bearing: Double,
        /** 1 round to the right, -1 to the left. */
        private val side: Int,
        ground: (Double, Double) -> Double,
        base: Double,
    ) {
        // The round from (0, 0), a point every STEP metres.
        private val xs = DoubleArray((ROUND / STEP).toInt() + 2)
        private val zs = DoubleArray(xs.size)
        private val offsetX: Double
        private val offsetZ: Double

        /** The height flown at, the same all the way. */
        val height: Double

        init {
            for (index in 1 until xs.size) {
                val heading = headingAt((index - 0.5) * STEP)
                xs[index] = xs[index - 1] + STEP * sin(heading)
                zs[index] = zs[index - 1] - STEP * cos(heading)
            }
            // The middle of the round, from where the whole turn begins, set on the place looked at.
            val from = (EASE / STEP).toInt()
            val heading = headingAt(EASE)
            offsetX = centreX - (xs[from] + side * RADIUS * cos(heading))
            offsetZ = centreZ - (zs[from] + side * RADIUS * sin(heading))

            var highest = base
            var along = 0.0
            while (along <= LENGTH) {
                val under = ground(xAt(along), zAt(along))
                if (under.isFinite()) highest = max(highest, under)
                along += GROUND_STEP
            }
            height = max(base + CRUISE, highest + CLEARANCE)
        }

        /** The sleigh [seconds] into the pass; `null` before it starts, once it has gone, and for no number. */
        fun pose(seconds: Double): Pose? {
            if (!(seconds >= 0.0) || seconds > SECONDS) return null
            val along = seconds * SPEED
            val turn = side * shareAt(along - REACH) / RADIUS
            return Pose(xAt(along), height, zAt(along), headingAt(along - REACH), atan(SPEED * SPEED * turn / GRAVITY))
        }

        private fun headingAt(round: Double): Double = bearing + side * turnedAt(round)

        private fun xAt(along: Double): Double = offsetX + placeAt(along - REACH, xs, sin(bearing))
        private fun zAt(along: Double): Double = offsetZ + placeAt(along - REACH, zs, -cos(bearing))

        private fun placeAt(round: Double, points: DoubleArray, ahead: Double): Double {
            if (round <= 0.0) return round * ahead
            val at = min(round, ROUND) / STEP
            val index = min(at.toInt(), points.size - 2)
            val place = points[index] + (points[index + 1] - points[index]) * (at - index)
            return place + max(round - ROUND, 0.0) * ahead
        }
    }

    /** How much of the round's turn it is in, [round] metres into it: eased in and out by a smoothstep. */
    private fun shareAt(round: Double): Double {
        val t = (min(round, ROUND - round) / EASE).coerceIn(0.0, 1.0)
        return t * t * (3 - 2 * t)
    }

    /** How far it has turned by then, radians: [shareAt] added up, a whole turn at the round's end. */
    private fun turnedAt(round: Double): Double {
        fun eased(metres: Double): Double {
            val t = (metres / EASE).coerceIn(0.0, 1.0)
            return EASE * (t * t * t - t * t * t * t / 2) / RADIUS
        }
        val at = round.coerceIn(0.0, ROUND)
        return eased(at) + (at.coerceIn(EASE, ROUND - EASE) - EASE) / RADIUS + eased(EASE) - eased(min(ROUND - at, EASE))
    }

    /**
     * The way of [moment]'s pass round ([x], [z]) on a map whose anchor is at
     * [latitude], [longitude]: in the show from Rovaniemi's way, else towards
     * it. [ground] is the height at a scene point, NaN where it is not known;
     * [fallbackGround] stands in for it at the place itself. `null` for a blank
     * map (0, 0) or a number that is none.
     */
    fun track(
        moment: Moment, x: Double, z: Double, latitude: Double, longitude: Double,
        fallbackGround: Double, ground: (Double, Double) -> Double,
    ): Track? {
        if (!x.isFinite() || !z.isFinite() || !latitude.isFinite() || !longitude.isFinite()) return null
        if (latitude == 0.0 && longitude == 0.0) return null
        val home = bearing(latitude, longitude, HOME_LATITUDE, HOME_LONGITUDE)
        val here = ground(x, z)
        val base = if (here.isFinite()) here else if (fallbackGround.isFinite()) fallbackGround else 0.0
        return Track(x, z, if (moment.isShow) home + PI else home, if (moment.pass % 2 == 0) 1 else -1, ground, base)
    }

    /** The great circle's first bearing from one place to another, radians clockwise from north (iOS `initialBearing`). */
    fun bearing(fromLatitude: Double, fromLongitude: Double, toLatitude: Double, toLongitude: Double): Double {
        val from = Math.toRadians(fromLatitude)
        val to = Math.toRadians(toLatitude)
        val east = Math.toRadians(toLongitude - fromLongitude)
        return atan2(sin(east) * cos(to), cos(from) * sin(to) - sin(from) * cos(to) * cos(east))
    }

    // endregion
}

/**
 * Decision 2021: how far into its pass the sleigh is, by the game's pause and
 * speed instead of the device's clock alone. [ChristmasSleighEngine.moment]
 * still says when a pass begins; from there each frame steps this on.
 *
 * A value: [step] gives the next one and reads no clock, so the same frames
 * give the same flight. [elapsedSeconds] is always a number from 0 to
 * [ChristmasSleighEngine.SECONDS] and never goes back while it flies.
 */
internal class SleighFlightClock private constructor(
    /** Seconds into the pass, as [ChristmasSleighEngine.Track.pose] takes them. */
    val elapsedSeconds: Double,
    /** Whether there is a sleigh to draw: also while paused, not once the pass is over or the decorations are off. */
    val isFlying: Boolean,
    /** The frame the next one is measured from; `null` before the first and while the game stands still. */
    private val lastFrameNanos: Long?,
) {
    /**
     * The clock at the frame of [frameTimeNanos] (the choreographer's time).
     * [clockSpeedMultiplier] is the game's: 1 for 1×, 10 for 10×.
     *
     * The first frame, and the first after a pause however long, only sets what
     * the next is measured from. A pass that is over stays over: the next one
     * is a new [start].
     */
    fun step(
        frameTimeNanos: Long, isPaused: Boolean, clockSpeedMultiplier: Double, festiveDecorationsEnabled: Boolean,
    ): SleighFlightClock {
        if (!festiveDecorationsEnabled) return GROUNDED
        if (!isFlying) return this
        val rate = flightRate(clockSpeedMultiplier)
        if (isPaused || rate == 0.0) {
            return if (lastFrameNanos == null) this else SleighFlightClock(elapsedSeconds, true, null)
        }
        val next = elapsedSeconds + frameSeconds(lastFrameNanos, frameTimeNanos) * rate
        if (next >= ChristmasSleighEngine.SECONDS) return SleighFlightClock(ChristmasSleighEngine.SECONDS, false, null)
        return SleighFlightClock(next, true, frameTimeNanos)
    }

    /** Where the sleigh is on [track]; `null` when there is none to draw. */
    fun pose(track: ChristmasSleighEngine.Track): ChristmasSleighEngine.Pose? =
        if (isFlying) track.pose(elapsedSeconds) else null

    companion object {
        /** The fastest it flies, however fast the game runs (iOS decision 2016): 100 m/s, or the city below could not keep up. */
        const val MAX_SLEIGH_SPEED_MULTIPLIER = 2.5

        /** The most one frame may add, before the speed: a stall is not made up for in one leap. */
        const val MAX_FRAME_DT_SECONDS = 0.25

        /** No sleigh. */
        val GROUNDED = SleighFlightClock(0.0, false, null)

        /** A pass begun [seconds] into it (a [ChristmasSleighEngine.Moment]'s); [GROUNDED] when that is outside the pass or no number. */
        fun start(seconds: Double = 0.0): SleighFlightClock =
            if (seconds >= 0.0 && seconds < ChristmasSleighEngine.SECONDS) SleighFlightClock(seconds, true, null) else GROUNDED

        /** How many times its own speed the sleigh flies: the game's up to [MAX_SLEIGH_SPEED_MULTIPLIER]; 0 for none, less, and no finite number. */
        fun flightRate(clockSpeedMultiplier: Double): Double =
            if (clockSpeedMultiplier.isFinite() && clockSpeedMultiplier > 0.0) min(clockSpeedMultiplier, MAX_SLEIGH_SPEED_MULTIPLIER) else 0.0

        private fun frameSeconds(last: Long?, now: Long): Double {
            if (last == null || now <= last) return 0.0
            val gap = now - last
            // Less than nothing only when the two are too far apart for a Long.
            return if (gap < 0) MAX_FRAME_DT_SECONDS else min(gap / 1e9, MAX_FRAME_DT_SECONDS)
        }
    }
}
