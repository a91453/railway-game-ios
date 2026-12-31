package io.github.a91453.railwaygame

/*
 * Decision 2164 (iOS decisions 12 and 86): the game's clock, a 1:1 port of
 * GameCore's `Time/GameClock.swift`. The time itself is decision 2119's
 * [GameTime] and the speeds decision 2108's [GameSpeed]; what they lacked of
 * the Swift file, minutes and their JSON, is here as extensions.
 *
 * The clock never reads the wall clock: the host turns real time into whole
 * ticks, and the same ticks at the same speeds always give the same game
 * time. Pure values: what Swift does to a clock in place, this answers as a
 * new one. GameCore's clock stays the one the game runs on; nothing in the
 * app reads this yet. Where Swift throws `GameError.clockOverflow` this gives
 * `null`, and where it traps this throws. Change iOS first: the tests read
 * the Swift source.
 */

// region Game time

/** The start of game minute [minutes]: `minutes × 60` seconds, which must fit in a `Long`. */
internal fun GameTime.Companion.ofMinutes(minutes: Long): GameTime = GameTime(Math.multiplyExact(minutes, SECONDS_PER_MINUTE))

/** Reads a time: a whole number of seconds. */
internal fun GameTime.Companion.fromJson(json: JsonValue): GameTime = GameTime(MultiRegionJson.asLong(json))

/** The time as a save has it: its seconds. */
internal fun GameTime.toJson(): JsonValue = MultiRegionJson.number(seconds)

/** The game minute this second falls in, rounded down (also before second 0): minute `m` runs from second `60m` to `60m + 59`. */
internal val GameTime.minute: Long get() = GameTime.floorDivide(seconds, GameTime.SECONDS_PER_MINUTE)

/** The second within its minute, `0..<60` (also before second 0). */
internal val GameTime.secondOfMinute: Long
    get() {
        // Not `seconds - 60 × minute`: near the lowest `Long` the product overflows.
        val remainder = seconds % GameTime.SECONDS_PER_MINUTE
        return if (remainder < 0L) remainder + GameTime.SECONDS_PER_MINUTE else remainder
    }

/** Whether this is the start of a game minute. */
internal val GameTime.isWholeMinute: Boolean get() = secondOfMinute == 0L

// endregion

/** The basic steps (one game second each) some ticks run, and the tenths of a second left over. */
internal data class GameClockSteps(val seconds: Long, val pendingTenths: Long)

/** Deterministic game time (iOS `GameClock`). */
@ConsistentCopyVisibility
internal data class GameClock private constructor(
    val now: GameTime,
    val speed: GameSpeed,
    /** The speed [resume] returns to. Never paused. */
    private val resumeSpeed: GameSpeed,
    /**
     * Tenths of a game second that ticks have run but that do not yet make a
     * whole second, `0..<10`. Only [GameSpeed.X1] runs part of a second a
     * tick; the other speeds leave this as it is, so it carries over a change
     * of speed and a pause.
     */
    val pendingTenths: Long,
) : MultiRegionEncodable {
    constructor(now: GameTime = GameTime.ZERO, speed: GameSpeed = GameSpeed.PAUSED) : this(
        now = now,
        speed = speed,
        resumeSpeed = if (speed == GameSpeed.PAUSED) GameSpeed.NORMAL else speed,
        pendingTenths = 0L,
    )

    val isPaused: Boolean get() = speed == GameSpeed.PAUSED

    /** The speed the clock runs at: its speed, or while paused the speed [resume] returns to. Never paused. */
    val runningSpeed: GameSpeed get() = if (isPaused) resumeSpeed else speed

    fun pause(): GameClock = copy(speed = GameSpeed.PAUSED)

    /** Resumes at the speed that was active before pausing ([GameSpeed.NORMAL] by default). */
    fun resume(): GameClock = copy(speed = resumeSpeed)

    fun setSpeed(newSpeed: GameSpeed): GameClock =
        copy(speed = newSpeed, resumeSpeed = if (newSpeed == GameSpeed.PAUSED) resumeSpeed else newSpeed)

    /**
     * The clock [ticks] ticks on at the current speed, or `null` if the time
     * would pass the largest second a clock can hold (iOS
     * `GameError.clockOverflow`). [ticks] is not negative.
     */
    fun advance(ticks: Long): GameClock? {
        val steps = basicSteps(ticks) ?: return null
        return advanceBasicSteps(steps.seconds).keep(steps.pendingTenths)
    }

    /**
     * The basic steps [forTicks] ticks run at the current speed, and the
     * tenths left over: [pendingTenths] and the speed's tenths for every
     * tick, in whole seconds, and the rest. None while paused, however many
     * ticks; one second every 10 ticks at [GameSpeed.X1], 60 a tick at
     * [GameSpeed.NORMAL].
     *
     * `null` only when the seconds would not fit, never because the tenths
     * would not (iOS `GameError.clockOverflow`), so a caller can check a
     * whole batch before anything is changed.
     */
    fun basicSteps(forTicks: Long): GameClockSteps? {
        require(forTicks >= 0L) { "advance(ticks:) requires a non-negative tick count" }
        // ticks × (10·whole + part) + pending tenths, with ticks = 10q + r:
        // 10·(ticks·whole + q·part) + (r·part + pending) tenths.
        val whole = speed.tenthsPerTick / 10L
        val part = speed.tenthsPerTick % 10L
        val q = forTicks / 10L
        val r = forTicks % 10L
        val tenths = r * part + pendingTenths
        return try {
            val seconds = Math.addExact(Math.multiplyExact(forTicks, whole), q * part + tenths / 10L)
            Math.addExact(now.seconds, seconds)
            GameClockSteps(seconds, tenths % 10L)
        } catch (_: ArithmeticException) {
            null
        }
    }

    /** With the tenths of a second [basicSteps] left over. */
    fun keep(pendingTenths: Long): GameClock = copy(pendingTenths = pendingTenths)

    /** With time moved on by [seconds] basic steps that [basicSteps] already checked. */
    fun advanceBasicSteps(seconds: Long): GameClock = copy(now = GameTime(Math.addExact(now.seconds, seconds)))

    /** `"pendingTenths"` only when some are pending. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "now" to now.toJson(),
        "speed" to MultiRegionJson.text(speed.rawValue),
        "resumeSpeed" to MultiRegionJson.text(resumeSpeed.rawValue),
        "pendingTenths" to if (pendingTenths > 0L) MultiRegionJson.number(pendingTenths) else null,
    )

    companion object {
        /**
         * Reads a clock, refusing a resume speed no command can store: it is
         * never paused, and a running clock's is its own speed. A clock with
         * no tenths pending has no `"pendingTenths"`; a null and a value
         * outside `0..<10` are refused.
         */
        fun fromJson(json: JsonValue): GameClock {
            val members = MultiRegionJsonObject(json)
            val clock = GameClock(
                now = GameTime.fromJson(members.value("now")),
                speed = speed(members.text("speed")),
                resumeSpeed = speed(members.text("resumeSpeed")),
                pendingTenths = if ("pendingTenths" in members.keys) members.long("pendingTenths") else 0L,
            )
            if (clock.resumeSpeed == GameSpeed.PAUSED || (!clock.isPaused && clock.speed != clock.resumeSpeed)) {
                throw MultiRegionDecodingException("A clock resumes to the speed it was running at, never to paused.")
            }
            if (clock.pendingTenths !in 0L until 10L) {
                throw MultiRegionDecodingException("A clock's pending tenths of a second are 0 to 9.")
            }
            return clock
        }

        private fun speed(name: String): GameSpeed = GameSpeed.entries.firstOrNull { it.rawValue == name }
            ?: throw MultiRegionDecodingException("\"$name\" is not a GameSpeed.")
    }
}
