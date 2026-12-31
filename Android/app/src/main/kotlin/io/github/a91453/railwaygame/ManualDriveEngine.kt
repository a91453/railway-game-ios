package io.github.a91453.railwaygame

/*
 * Decision 2201 (Android 1:1 port of ARCHITECTURE decisions 686, 690, 693, 704,
 * 710, 1180, 1234, 1401 and 1964): pure manual-driving physics, traction and
 * braking curves, wheel slip/slide adhesion, ATS-P protection curves, timetable
 * allowance, lever/handle mapping, HUD reading and settlement text from
 * `Sources/GamePresentation/ManualDrive.swift` (together with the four
 * stop-assist/prediction helpers in `ManualDriveStop.swift` and the distance /
 * lateness formatters in `Map3DDriverHUD.swift` that `ManualDrive.swift` calls
 * directly).
 *
 * All new types are nested inside [ManualDriveEngine]. Reuses [TrainPerformance],
 * [TrainType], [TrainFamily], [DrivenRun], [DrivenRunSettlement], [Money],
 * [WorldCoordinate], [GameTime], [AdvisorLanguage] and [AdvisorText].
 *
 * Floating-point operations are strictly IEEE 754 +, -, *, / and sqrt in
 * Swift's evaluation order, with Swift-exact min/max and half-away-from-zero
 * rounding so results match Swift 6.4.4 bit-for-bit across JVM/JDK 17+.
 * GameCore remains the sole authority for a running game; change iOS first.
 */

/** Pure manual-driving rule engine (`ManualDrive.swift`). */
internal object ManualDriveEngine {
    // region Canonical constants

    /** Brake step 5 is the braking the timetable runs by (`ManualDrive.timetableBrakeStep`). */
    const val TIMETABLE_BRAKE_STEP: Int = 5

    /** Default rolling deceleration in km/h/s when a train has no coast (`ManualDrive.rollingKMHPerSecond`). */
    const val ROLLING_KMH_PER_SECOND: Double = 0.1

    /** Normal jerk rate in m/s³ (`ManualDrive.jerk`). */
    const val JERK: Double = 1.0

    /** Emergency brake jerk rate in m/s³ (`ManualDrive.emergencyJerk`). */
    const val EMERGENCY_JERK: Double = 3.0

    /** Length of every physics step in seconds; what a frame leaves of one is kept (`ManualDrive.stepSeconds`, decision 2383). */
    const val STEP_SECONDS: Double = 0.02

    /** Rounding under which frames still add up to a whole step, in seconds (`ManualDrive.stepSlack`). */
    const val STEP_SLACK: Double = 1e-9

    /** Overspeed grace tolerance in m/s: 3 km/h (`ManualDrive.overspeedTolerance`). */
    const val OVERSPEED_TOLERANCE: Double = 3.0 / 3.6

    /** Stopping window short of stopping point in metres (`ManualDrive.stopWindowMetres`). */
    const val STOP_WINDOW_METRES: Double = 50.0

    /** Overrun threshold past stopping point in metres (`ManualDrive.overrunMetres`). */
    const val OVERRUN_METRES: Double = 50.0

    /** Timeout lateness threshold in seconds (`ManualDrive.lateSeconds`). */
    const val LATE_SECONDS: Double = 180.0

    const val POSITION_MARKS: Int = 50
    const val TIME_MARKS: Int = 30
    const val HANDLING_MARKS: Int = 20

    const val EXACT_METRES: Double = 0.5
    const val SHORT_METRES: Double = 25.0
    const val PAST_METRES: Double = 12.5

    const val EXACT_SECONDS: Double = 5.0
    const val OFF_SECONDS: Double = 60.0

    const val OVERSPEED_MARKS_PER_SECOND: Double = 2.0
    const val EMERGENCY_MARKS: Int = 10

    const val STOP_AHEAD_SHARE: Double = 1.5
    const val STOP_AHEAD_METRES: Double = 200.0

    const val BASIC_ROLLING_SHARE: Double = 0.4
    const val BASIC_ROLLING_MOST: Double = 0.012
    const val GRAVITY: Double = 9.81
    const val GRADE_SHARE: Double = 0.3
    const val GRADE_STEP_METRES: Double = 25.0
    const val BRAKE_LAG_SECONDS: Double = 0.22
    const val FULL_SERVICE_JERK: Double = 2.0
    const val BRAKE_SETTLED: Double = 1e-4

    /** Minimum deceleration (m/s²) to report a predicted stopping point (`ManualDrive.leastSlowing`). */
    const val LEAST_SLOWING: Double = 0.001

    // endregion

    // region Swift-exact numeric helpers

    internal fun swiftMin(x: Double, y: Double): Double = if (y < x) y else x

    internal fun swiftMax(x: Double, y: Double): Double = if (y >= x) y else x

    internal fun swiftRounded(value: Double): Double {
        if (!value.isFinite()) return value
        val size = Math.abs(value)
        val whole = Math.floor(size)
        return Math.copySign(if (size - whole >= 0.5) whole + 1.0 else whole, value)
    }

    internal fun swiftExactLong(value: Double): Long {
        require(value >= -9.223372036854775808E18 && value < 9.223372036854775808E18) {
            "$value does not fit a 64-bit integer"
        }
        return value.toLong()
    }

    internal fun swiftExactInt(value: Double): Int {
        val truncated = if (value >= 0.0) Math.floor(value) else Math.ceil(value)
        require(truncated >= Int.MIN_VALUE.toDouble() && truncated <= Int.MAX_VALUE.toDouble()) {
            "$value does not fit a 32-bit integer"
        }
        return truncated.toInt()
    }

    internal fun swiftRoundedToInt(value: Double): Int = swiftExactInt(swiftRounded(value))

    internal fun swiftRoundedDownToInt(value: Double): Int = swiftExactInt(Math.floor(value))

    internal fun swiftRoundedUpToInt(value: Double): Int = swiftExactInt(Math.ceil(value))

    // endregion

    // region Core types

    /** One-handle master controller position (`ManualDrive.Notch`): P5..P1, N, B1..B7, EB. */
    class Notch(rawStep: Int) : Comparable<Notch> {
        val step: Int = minOf(maxOf(rawStep, -BRAKE_STEPS - 1), POWER_STEPS)

        override fun compareTo(other: Notch): Int = step.compareTo(other.step)

        val isEmergency: Boolean get() = this == EMERGENCY

        /** One step towards full power. */
        val raised: Notch get() = Notch(step + 1)

        /** One step towards the emergency brake. */
        val lowered: Notch get() = Notch(step - 1)

        /** "P3", "N", "B4", "EB". */
        val mark: String
            get() = when {
                isEmergency -> "EB"
                step > 0 -> "P$step"
                step < 0 -> "B${-step}"
                else -> "N"
            }

        /** VoiceOver label in [language]. */
        fun label(language: AdvisorLanguage): String = when {
            isEmergency -> language.pick("Emergency brake", "緊急煞車", "非常ブレーキ")
            step > 0 -> language.pick("Power $step", "加速 $step 段", "力行$step")
            step < 0 -> language.pick("Brake ${-step}", "煞車 ${-step} 段", "ブレーキ${-step}")
            else -> language.pick("Neutral", "空檔", "ニュートラル")
        }

        override fun equals(other: Any?): Boolean = other is Notch && step == other.step

        override fun hashCode(): Int = step

        override fun toString(): String = "Notch($mark)"

        companion object {
            const val POWER_STEPS: Int = 5
            const val BRAKE_STEPS: Int = 7
            val NEUTRAL: Notch = Notch(0)
            val FULL_POWER: Notch = Notch(POWER_STEPS)
            val FULL_BRAKE: Notch = Notch(-BRAKE_STEPS)
            val EMERGENCY: Notch = Notch(-BRAKE_STEPS - 1)

            /** Every position, emergency first. */
            val ALL: List<Notch> = (EMERGENCY.step..FULL_POWER.step).map(::Notch)
        }
    }

    /** Decision 1401: dimensionless traction and brake curves (`ManualDrive.TractionCurve`). */
    data class TractionCurve(
        val template: Template,
        val powerShare: Double,
        val fadeShare: Double,
        val emergencyRatio: Double,
        val lowSpeedBrake: Double,
    ) {
        enum class Template {
            HIGH_SPEED,
            INTERCITY,
            JAPANESE,
            METRO,
            TRAM,
            DIESEL,
            STEAM,
            ;

            companion object {
                const val HIGH_SPEED_KMH: Long = 200L
                const val METRO_KMH: Long = 90L
                const val METRO_ACCELERATION: Long = 3_000L

                val RAILWAY_TYPES: Map<String, Template> = mapOf(
                    "STEAM" to STEAM,
                    "SUMMER" to STEAM,
                    "R100CK" to DIESEL,
                    "R200CK" to DIESEL,
                    "BLUE" to DIESEL,
                    "DR3100" to DIESEL,
                    "DR1000" to DIESEL,
                    "ALISHAN" to DIESEL,
                    "EMU3000" to INTERCITY,
                    "EMU100" to INTERCITY,
                    "EMU800" to INTERCITY,
                    "TAROKO" to INTERCITY,
                    "PUYUMA" to INTERCITY,
                    "PUSHPULL" to INTERCITY,
                    "E200CK" to INTERCITY,
                    "E500CK" to INTERCITY,
                    "MINGRI" to INTERCITY,
                    "STAR" to INTERCITY,
                    "HAIFENG" to INTERCITY,
                    "SHANLAN" to INTERCITY,
                    "KEIKYU1000" to JAPANESE,
                    "JREAST20" to JAPANESE,
                )

                fun of(type: TrainType?, performance: TrainPerformance): Template {
                    if (type == null) return of(performance)
                    return when (type.spec.family) {
                        TrainFamily.HIGH_SPEED -> HIGH_SPEED
                        TrainFamily.METRO -> METRO
                        TrainFamily.SPECIAL -> if (performance.topSpeed >= HIGH_SPEED_KMH) HIGH_SPEED else METRO
                        TrainFamily.RAILWAY -> RAILWAY_TYPES[type.rawValue] ?: of(performance)
                    }
                }

                fun of(performance: TrainPerformance): Template = when {
                    performance == TrainPerformance.HIGH_SPEED -> HIGH_SPEED
                    performance == TrainPerformance.METRO || performance == TrainPerformance.METRO_C381 -> METRO
                    performance == TrainPerformance.STEAM || performance == TrainPerformance.MIDSUMMER_FORMOSA -> STEAM
                    performance == TrainPerformance.DIESEL_EXPRESS ||
                        performance == TrainPerformance.DIESEL_RAILCAR ||
                        performance == TrainPerformance.R100_CHU_KUANG ||
                        performance == TrainPerformance.R200_CHU_KUANG ||
                        performance == TrainPerformance.FOREST_RAILWAY -> DIESEL
                    performance == TrainPerformance.KEIKYU_NEW1000 -> JAPANESE
                    performance.topSpeed >= HIGH_SPEED_KMH -> HIGH_SPEED
                    performance.topSpeed <= METRO_KMH && performance.acceleration >= METRO_ACCELERATION -> METRO
                    else -> INTERCITY
                }
            }
        }

        /** Share of standstill acceleration gained at [speed] on level track without resistance. */
        fun fullShare(speed: Double, topSpeed: Double): Double {
            val knee = topSpeed * powerShare
            val fade = topSpeed * fadeShare
            if (!speed.isFinite() || !(speed > knee) || !(knee > 0.0)) return 1.0
            if (!(speed > fade)) return knee / speed
            return knee * fade / (speed * speed)
        }

        /** Share of standstill acceleration for power [step] (1..5) at [speed] without resistance. */
        fun stepShare(step: Int, speed: Double, topSpeed: Double): Double {
            val clamped = minOf(maxOf(step, 0), Notch.POWER_STEPS)
            return swiftMin(clamped.toDouble() / Notch.POWER_STEPS.toDouble(), fullShare(speed, topSpeed))
        }

        /** Full-service brake multiplier at [speed] (m/s) relative to timetable braking. */
        fun brakeFactor(speed: Double): Double {
            if (lowSpeedBrake == 1.0 || !speed.isFinite()) return lowSpeedBrake
            val kmh = speed * 3.6
            val share = swiftMin(swiftMax((kmh - LOW_BRAKE_KMH) / (HIGH_BRAKE_KMH - LOW_BRAKE_KMH), 0.0), 1.0)
            return lowSpeedBrake + (1.0 - lowSpeedBrake) * share
        }

        companion object {
            const val LOW_BRAKE_KMH: Double = 70.0
            const val HIGH_BRAKE_KMH: Double = 300.0

            fun of(template: Template): TractionCurve = when (template) {
                Template.HIGH_SPEED -> TractionCurve(template, 0.47, 0.85, 1.33, 1.8)
                Template.INTERCITY -> TractionCurve(template, 0.30, 0.90, 1.20, 1.0)
                Template.JAPANESE -> TractionCurve(template, 0.30, 0.90, 1.21, 1.0)
                Template.METRO -> TractionCurve(template, 0.45, 1.00, 1.35, 1.0)
                Template.TRAM -> TractionCurve(template, 0.50, 1.00, 1.25, 1.0)
                Template.DIESEL -> TractionCurve(template, 0.30, 0.90, 1.20, 1.0)
                Template.STEAM -> TractionCurve(template, 0.25, 0.85, 1.20, 1.0)
            }
        }
    }

    /** Physical driving parameters of the train (`ManualDrive.Train`). */
    data class Train(
        val acceleration: Double,
        val braking: Double,
        val topSpeed: Double,
        val rolling: Double,
        val traction: TractionCurve = TractionCurve.of(TractionCurve.Template.INTERCITY),
    ) {
        val kneeSpeed: Double get() = topSpeed * traction.powerShare

        val fadeSpeed: Double get() = topSpeed * traction.fadeShare

        val basicRolling: Double get() = swiftMin(swiftMax(rolling, 0.0) * BASIC_ROLLING_SHARE, BASIC_ROLLING_MOST)

        val drag: Double get() = if (topSpeed > 0.0) swiftMax(0.0, rolling - basicRolling) / (topSpeed * topSpeed) else 0.0

        fun resistance(speed: Double): Double = basicRolling + drag * speed * speed

        fun pull(speed: Double): Double = acceleration(speed) + resistance(speed)

        fun acceleration(speed: Double): Double = acceleration * traction.fullShare(speed, topSpeed)

        fun pull(share: Double, speed: Double): Double {
            val s = swiftMin(swiftMax(share, 0.0), 1.0)
            return swiftMin(s * (acceleration + resistance(speed)), pull(speed))
        }

        fun serviceBraking(speed: Double): Double =
            braking * Notch.BRAKE_STEPS.toDouble() / TIMETABLE_BRAKE_STEP.toDouble() * traction.brakeFactor(speed)

        fun braking(step: Int, speed: Double): Double {
            val clamped = minOf(maxOf(step, 0), Notch.BRAKE_STEPS)
            return serviceBraking(speed) * clamped.toDouble() / Notch.BRAKE_STEPS.toDouble()
        }

        fun emergencyBraking(speed: Double): Double = serviceBraking(speed) * traction.emergencyRatio

        val emergencyShare: Double
            get() = Notch.BRAKE_STEPS.toDouble() / TIMETABLE_BRAKE_STEP.toDouble() * traction.emergencyRatio

        companion object {
            fun of(performance: TrainPerformance, type: TrainType? = null): Train = Train(
                acceleration = performance.acceleration.toDouble() / 3_600.0,
                braking = performance.braking.toDouble() / 3_600.0,
                topSpeed = performance.topSpeed.toDouble() / 3.6,
                rolling = performance.coast?.let { it.deceleration.toDouble() / 3_600.0 } ?: (ROLLING_KMH_PER_SECOND / 3.6),
                traction = TractionCurve.of(TractionCurve.Template.of(type, performance)),
            )
        }
    }

    /** Speed limit along the course (`ManualDrive.Limit`). */
    data class Limit(
        val start: Double,
        val end: Double,
        val speed: Double,
    )

    /** Rail adhesion condition (`ManualDrive.Rail`). */
    enum class Rail {
        DRY,
        WET,
        STORM,
        SNOW,
        ;

        val pullShare: Double?
            get() = when (this) {
                DRY -> null
                WET -> 0.85
                STORM -> 0.7
                SNOW -> 0.62
            }

        val brakeShare: Double?
            get() = when (this) {
                DRY -> null
                WET -> 1.25
                STORM -> 1.05
                SNOW -> 0.85
            }
    }

    /** Driving course to the next stop (`ManualDrive.Course`). */
    data class Course(
        val stop: Double,
        val limits: List<Limit> = emptyList(),
        val scheduled: Double,
        val grades: List<Double> = emptyList(),
        val rail: Rail = Rail.DRY,
    ) {
        fun grade(distance: Double): Double {
            val first = grades.firstOrNull() ?: return 0.0
            val last = grades.last()
            if (!distance.isFinite()) return 0.0
            val place = distance / GRADE_STEP_METRES
            if (!(place > 0.0)) return first
            if (!(place < (grades.size - 1).toDouble())) return last
            val index = swiftExactInt(place)
            val share = place - index.toDouble()
            return grades[index] + (grades[index + 1] - grades[index]) * share
        }

        internal fun steepestFall(start: Double, end: Double): Double {
            if (grades.isEmpty() || !start.isFinite() || !end.isFinite() || !(end >= start)) return 0.0
            val last = (grades.size - 1).toDouble()
            val first = swiftRoundedDownToInt(swiftMin(swiftMax(start / GRADE_STEP_METRES, 0.0), last))
            val finalIndex = swiftRoundedUpToInt(swiftMin(swiftMax(end / GRADE_STEP_METRES, 0.0), last))
            var minGrade = grades[first]
            for (i in (first + 1)..finalIndex) {
                val g = grades[i]
                if (g < minGrade) minGrade = g
            }
            return swiftMin(0.0, minGrade)
        }
    }

    /** Run outcome (`ManualDrive.Outcome`). */
    enum class Outcome {
        STOPPED,
        PASSED,
        TIMED_OUT,
    }

    /** Marks of a finished run (`ManualDrive.Result`). */
    data class Result(
        val outcome: Outcome,
        val offset: Double,
        val lateness: Double,
        val overspeedSeconds: Double,
        val usedEmergency: Boolean,
        val assisted: Boolean = false,
        val protected: Boolean = false,
        val position: Int,
        val time: Int,
        val handling: Int,
    ) {
        val total: Int get() = position + time + handling

        val grade: DrivenRun.Grade
            get() = DrivenRun.Marks(position.toLong(), time.toLong(), handling.toLong()).grade

        fun run(trainId: Long): DrivenRun =
            buildRun(trainId, outcome, offset, lateness, overspeedSeconds, usedEmergency, assisted)

        fun text(language: AdvisorLanguage, settled: DrivenRunSettlement?): ResultText {
            val base = text(language)
            val line = settled?.let { settlementText(it, stopped = outcome == Outcome.STOPPED, language = language) }
                ?: return base
            return ResultText(title = base.title, lines = base.lines + line, total = base.total, grade = base.grade)
        }

        fun text(language: AdvisorLanguage): ResultText = when (outcome) {
            Outcome.PASSED -> ResultText(
                title = language.pick("Ran past the stop", "過站了", "オーバーラン"),
                lines = emptyList(),
                total = null,
                grade = null,
            )
            Outcome.TIMED_OUT -> ResultText(
                title = language.pick("Did not reach the stop in time", "沒有及時到站", "停止位置に間に合わず"),
                lines = emptyList(),
                total = null,
                grade = null,
            )
            Outcome.STOPPED -> {
                val tenths = swiftRoundedToInt(Math.abs(offset) * 10.0)
                val metres = metresText(tenths)
                val place = when {
                    Math.abs(offset) <= EXACT_METRES ->
                        language.pick("Stopped on the mark", "停在停車點上", "停止位置ぴったり")
                    offset < 0.0 ->
                        language.pick("Stopped $metres short", "差 $metres 沒到停車點", "${metres}手前で停止")
                    else ->
                        language.pick("Stopped $metres past the mark", "超過停車點 $metres", "停止位置を${metres}超えて停止")
                }
                val lines = mutableListOf(
                    place,
                    hudLatenessText(swiftExactLong(swiftRounded(lateness)), language),
                )
                if (overspeedSeconds >= 0.5) {
                    val seconds = maxOf(swiftRoundedToInt(overspeedSeconds), 1)
                    lines += language.pick(
                        "Over the limit for $seconds s",
                        "超速 $seconds 秒",
                        "${seconds}秒間速度超過",
                    )
                }
                if (usedEmergency) {
                    lines += language.pick("Used the emergency brake", "用了緊急煞車", "非常ブレーキを使用")
                }
                if (assisted) {
                    lines += StopAssist.usedText(language)
                }
                if (protected) {
                    lines += ATSP.usedText(language)
                }
                ResultText(
                    title = language.pick("Arrived", "到站", "到着"),
                    lines = lines,
                    total = total,
                    grade = grade.rawValue,
                )
            }
        }

        companion object {
            private fun whole(value: Double): Long {
                val limit = DrivenRun.LONGEST.toDouble()
                val clamped = swiftMin(swiftMax(swiftRounded(value), -limit), limit)
                return swiftExactLong(clamped)
            }

            internal fun buildRun(
                trainId: Long,
                outcome: Outcome,
                offset: Double,
                lateness: Double,
                overspeedSeconds: Double,
                usedEmergency: Boolean,
                assisted: Boolean = false,
            ): DrivenRun {
                val kind = when (outcome) {
                    Outcome.STOPPED -> DrivenRun.Outcome.STOPPED
                    Outcome.PASSED -> DrivenRun.Outcome.PASSED
                    Outcome.TIMED_OUT -> DrivenRun.Outcome.TIMED_OUT
                }
                return DrivenRun(
                    train = trainId,
                    outcome = kind,
                    offset = whole(offset * WorldCoordinate.UNITS_PER_METRE.toDouble()),
                    lateness = whole(lateness * 1_000.0),
                    overspeed = maxOf(0L, whole(overspeedSeconds * 1_000.0)),
                    usedEmergency = usedEmergency,
                    assisted = assisted,
                )
            }

            fun create(
                outcome: Outcome,
                offset: Double,
                lateness: Double,
                overspeedSeconds: Double,
                usedEmergency: Boolean,
                assisted: Boolean = false,
                protected: Boolean = false,
            ): Result {
                val marks = buildRun(
                    trainId = 1L,
                    outcome = outcome,
                    offset = offset,
                    lateness = lateness,
                    overspeedSeconds = overspeedSeconds,
                    usedEmergency = usedEmergency,
                ).marks
                return Result(
                    outcome = outcome,
                    offset = offset,
                    lateness = lateness,
                    overspeedSeconds = overspeedSeconds,
                    usedEmergency = usedEmergency,
                    assisted = assisted,
                    protected = protected,
                    position = marks.position.toInt(),
                    time = marks.time.toInt(),
                    handling = marks.handling.toInt(),
                )
            }
        }
    }

    /** Wheel spin or slide state (`ManualDrive.Slip`). */
    data class Slip(
        val kind: Kind,
        val seconds: Double = 0.0,
    ) {
        enum class Kind {
            SPIN,
            SLIDE,
        }

        val share: Double
            get() {
                if (seconds < DUMP_SECONDS) return DUMP_SHARE
                val back = swiftMin((seconds - DUMP_SECONDS) / RECOVER_SECONDS, 1.0)
                return DUMP_SHARE + (HOLD_SHARE - DUMP_SHARE) * back
            }

        val isOver: Boolean get() = seconds >= DUMP_SECONDS + RECOVER_SECONDS + HOLD_SECONDS

        companion object {
            const val DUMP_SECONDS: Double = 0.5
            const val RECOVER_SECONDS: Double = 0.7
            const val HOLD_SECONDS: Double = 1.3
            const val DUMP_SHARE: Double = 0.5
            const val HOLD_SHARE: Double = 0.9
        }
    }

    /** Decision 1234: ATS-P speed protection constants (`ManualDrive.ATSP`). */
    object ATSP {
        const val PATTERN_SHARE: Double = 0.9
        val BRAKE_SHARE: Double get() = Notch.BRAKE_STEPS.toDouble() / TIMETABLE_BRAKE_STEP.toDouble()
        const val RESPONSE_SECONDS: Double = 0.8
        const val ALLOWANCE: Double = 5.0 / 3.6
        const val WARN_MARGIN: Double = 5.0 / 3.6
        const val WARN_SHARE: Double = 0.06
        const val RELEASE_MARGIN: Double = 2.0 / 3.6
        const val LIMIT_MARGIN: Double = 10.0
        const val SIGNAL_MARGIN: Double = 25.0
        const val BUFFER_METRES: Double = 12.0
        const val BUFFER_MARGIN: Double = 6.0

        fun usedText(language: AdvisorLanguage): String =
            language.pick("ATS-P braked", "ATS-P 介入煞車", "ATS-Pが作動")
    }

    /** Stopping-assist parameters used by `ManualDrive.step` / `Result.text` (`ManualDrive.StopAssist`). */
    object StopAssist {
        const val TAKES_SHARE: Double = 0.6
        const val TAKES_AT_MOST_SHARE: Double = 1.0
        val MOST_SHARE: Double get() = Notch.BRAKE_STEPS.toDouble() / TIMETABLE_BRAKE_STEP.toDouble()
        const val ROLLS_SHARE: Double = 0.3
        const val LEAD_SECONDS: Double = 0.25
        const val SHOW_METRES: Double = STOP_AHEAD_METRES
        const val PAST_METRES: Double = ManualDriveEngine.PAST_METRES

        fun usedText(language: AdvisorLanguage): String =
            language.pick("Stopping assist helped", "用了輔助停車", "停車アシスト使用")
    }

    /** Active ATS-P state (`ManualDrive.Protection`). */
    data class Protection(
        val cause: Cause,
        val pattern: Double,
        val isBraking: Boolean,
    ) {
        enum class Cause {
            LIMIT,
            SIGNAL,
            STOP,
        }
    }

    /** Returned by `Drive.pattern()`. */
    data class PatternTarget(
        val speed: Double,
        val cause: Protection.Cause,
    )

    /** Running-sound drive state (`GameWorld.TrainDrive`). */
    enum class TrainDrive {
        POWERING,
        HOLDING,
        COASTING,
        BRAKING,
    }

    /** Driving HUD reading in whole figures (`ManualDrive.Reading`). */
    data class Reading(
        val phase: Phase,
        val notch: Notch,
        val speed: Int,
        val limit: Int?,
        val isOverspeed: Boolean,
        val remainingTenths: Int?,
        val lateness: Int,
        val stopAhead: Boolean,
        val isAssisting: Boolean,
        val isTooFastForAssist: Boolean,
        val predictedTenths: Int?,
        val slip: Slip.Kind?,
        val protection: Caution?,
        val result: Result?,
    ) {
        enum class Phase {
            WAITING,
            DRIVING,
            OVER,
        }

        data class Caution(
            val cause: Protection.Cause,
            val kmh: Int,
            val isBraking: Boolean,
        )

        fun stopAheadText(language: AdvisorLanguage): String? {
            if (!stopAhead) return null
            val distance = distanceText(language) ?: return null
            return language.pick("Stop ahead $distance", "前方停車 $distance", "停止位置まで$distance")
        }

        fun distanceText(language: AdvisorLanguage): String? {
            val tenths = remainingTenths ?: return null
            if (tenths < 0) {
                val past = metresText(-tenths)
                return language.pick("$past past", "超過 $past", "${past}超過")
            }
            return if (tenths < 100) metresText(tenths) else hudDistanceText((tenths / 10).toLong())
        }

        fun latenessText(language: AdvisorLanguage): String =
            hudLatenessText(lateness.toLong(), language)

        fun label(language: AdvisorLanguage, stop: String? = null): String {
            var text = "$speed km/h" + language.pick(", ", "，", "、") + notch.label(language)
            if (limit != null) {
                text += language.pick(", limit $limit km/h", "，限速 $limit km/h", "、制限$limit km/h")
            }
            if (stop != null) {
                text += language.pick(", next stop $stop", "，下一站 $stop", "、次は$stop")
            }
            val distance = distanceText(language)
            if (distance != null) {
                text += if (stopAhead) {
                    language.pick(", stop ahead in $distance", "，前方停車 $distance", "、停止位置まで$distance")
                } else {
                    language.pick(", stop in $distance", "，停車點 $distance", "、停止まで$distance")
                }
            }
            if (phase == Phase.DRIVING) {
                text += language.pick(", ", "，", "、") + latenessText(language)
            }
            return text
        }

        companion object {
            val WAITING: Reading = Reading(
                phase = Phase.WAITING,
                notch = Notch.NEUTRAL,
                speed = 0,
                limit = null,
                isOverspeed = false,
                remainingTenths = null,
                lateness = 0,
                stopAhead = false,
                isAssisting = false,
                isTooFastForAssist = false,
                predictedTenths = null,
                slip = null,
                protection = null,
                result = null,
            )
        }
    }

    /** Run result card words (`ManualDrive.ResultText`). */
    data class ResultText(
        val title: String,
        val lines: List<String>,
        val total: Int?,
        val grade: String?,
    )

    // endregion

    // region Simulation state (`ManualDrive`)

    /** Mutable manual-drive simulation state (`ManualDrive`). */
    class Drive(
        val train: Train,
        val course: Course,
        speed: Double = 0.0,
        assists: Boolean = false,
        protects: Boolean = false,
        distance: Double = 0.0,
    ) {
        var notch: Notch = Notch.NEUTRAL
            private set
        var distance: Double = distance
            private set
        var speed: Double = swiftMin(swiftMax(speed, 0.0), train.topSpeed)
            private set
        var applied: Double = 0.0
            private set
        var net: Double = 0.0
            private set
        var elapsed: Double = 0.0
            private set

        /** Time told and not yet a whole step (decision 2383). */
        private var untold: Double = 0.0
        var overspeedSeconds: Double = 0.0
            private set
        var usedEmergency: Boolean = false
            private set
        var result: Result? = null
            private set
        var assists: Boolean = assists
            private set
        var isAssisting: Boolean = false
            private set
        var assisted: Boolean = false
            private set
        var slip: Slip? = null
            private set
        var slips: Int = 0
            private set
        var protects: Boolean = protects
            private set
        var protection: Protection? = null
            private set
        var isProtecting: Boolean = false
            private set
        var protected: Boolean = false
            private set
        var signal: Double? = null
            private set
        var allowance: Double = 0.0
            private set

        val isOver: Boolean get() = result != null
        val speedKMH: Double get() = speed * 3.6

        /** Time told and not yet driven, under a step: a screen draws the train that much further on (decision 2383). */
        val pendingSeconds: Double get() = if (isOver) 0.0 else swiftMax(0.0, untold)
        val remaining: Double get() = course.stop - distance
        val lateness: Double get() = elapsed - course.scheduled - allowance

        fun set(notch: Notch) {
            if (isOver) return
            this.notch = notch
        }

        fun setAssist(on: Boolean) {
            if (isOver) return
            assists = on
        }

        fun setProtection(on: Boolean) {
            if (isOver) return
            protects = on
            if (!on) {
                protection = null
                isProtecting = false
            }
        }

        fun setSignal(metres: Double?) {
            if (isOver) return
            signal = if (metres != null && metres.isFinite()) metres else null
        }

        fun limit(distance: Double): Double {
            var acc = train.topSpeed
            for (lim in course.limits) {
                if (lim.start <= distance && distance < lim.end) {
                    acc = swiftMin(acc, lim.speed)
                }
            }
            return acc
        }

        val limitHere: Double?
            get() {
                val lim = limit(distance)
                return if (lim < train.topSpeed) lim else null
            }

        val isOverspeed: Boolean get() = speed > limit(distance) + OVERSPEED_TOLERANCE

        /** Whether the brake is due, by the braking the rail and the steepest fall leave (decisions 704 and 2383). */
        val isStopAhead: Boolean
            get() {
                if (isOver || !(speed > 0.0) || !(remaining > 0.0)) return false
                val braking = steadyBraking(1.0) + slopeOf(course.steepestFall(distance, course.stop))
                val room = if (braking > 0.0) speed * speed / (2.0 * braking) else 0.0
                return remaining <= swiftMax(room * STOP_AHEAD_SHARE, STOP_AHEAD_METRES)
            }

        val slope: Double get() = slopeOf(course.grade(distance))

        internal fun slopeOf(grade: Double): Double =
            swiftMin(swiftMax(GRAVITY * grade, -train.braking * GRADE_SHARE), train.acceleration * GRADE_SHARE)

        internal fun asked(atSpeed: Double): Double {
            if (notch.isEmergency) return -train.emergencyBraking(atSpeed)
            if (notch.step > 0) {
                val full = train.acceleration * notch.step.toDouble() / Notch.POWER_STEPS.toDouble()
                if (!(atSpeed >= train.topSpeed)) return full
                val start = train.acceleration + train.resistance(atSpeed)
                if (!(start > 0.0)) return 0.0
                return swiftMin(full, swiftMax(0.0, train.acceleration * (train.resistance(atSpeed) + slope) / start))
            }
            if (notch.step < 0) return -train.braking(-notch.step, atSpeed)
            return 0.0
        }

        val drive: TrainDrive?
            get() {
                if (!(speed > 0.0)) return null
                if (isProtecting) return TrainDrive.BRAKING
                if (notch.step > 0) return if (applied > 0.0 && speed < train.topSpeed) TrainDrive.POWERING else TrainDrive.HOLDING
                return if (notch.step < 0 || isAssisting) TrainDrive.BRAKING else TrainDrive.COASTING
            }

        /** Runs on for [seconds] (at most 5) in whole steps of [STEP_SECONDS]; what is left of one is kept (decision 2383). [eachStep] is told after every one. */
        fun advance(seconds: Double, eachStep: (Drive) -> Unit = {}) {
            if (isOver || !(seconds > 0.0)) return
            untold += swiftMin(seconds, 5.0)
            while (!isOver && untold >= STEP_SECONDS - STEP_SLACK) {
                untold -= STEP_SECONDS
                step(STEP_SECONDS)
                eachStep(this)
            }
            if (isOver) untold = 0.0
        }

        private fun step(dt: Double) {
            protect()
            val assist = assistAsked()
            isAssisting = assist != null
            if (isAssisting) assisted = true
            var asked = assist ?: asked(speed)
            if (isProtecting) asked = swiftMin(asked, -protectionBraking)
            follow(asked, dt)
            var gain = gripped(dt) - train.resistance(speed) - slope
            if (speed == 0.0 && gain < 0.0) gain = 0.0
            val next = swiftMin(swiftMax(speed + gain * dt, 0.0), train.topSpeed)
            net = (next - speed) / dt
            distance += (speed + next) / 2.0 * dt
            speed = next
            elapsed += dt
            if (isOverspeed) overspeedSeconds += dt
            if (notch.isEmergency && speed > 0.0) usedEmergency = true
            allowance += dt * signalCost
            val past = protects && distance > course.stop
            if (distance > course.stop + OVERRUN_METRES) {
                finish(Outcome.PASSED)
            } else if (
                speed == 0.0 &&
                (notch.step < 0 || isAssisting || past) &&
                !isShortOfSignal &&
                distance > 0.0 &&
                distance >= course.stop - STOP_WINDOW_METRES
            ) {
                finish(Outcome.STOPPED)
            } else if (lateness > LATE_SECONDS) {
                finish(Outcome.TIMED_OUT)
            }
        }

        private fun follow(asked: Double, dt: Double) {
            if (applied > 0.0 || asked > 0.0) {
                val reach = (if (notch.isEmergency || isProtecting) EMERGENCY_JERK else JERK) * dt
                val target = if (applied > 0.0 && asked < 0.0) 0.0 else asked
                applied += swiftMin(swiftMax(target - applied, -reach), reach)
                return
            }
            val jerk = when {
                notch.isEmergency -> EMERGENCY_JERK
                notch == Notch.FULL_BRAKE || isProtecting -> FULL_SERVICE_JERK
                else -> JERK
            }
            val move = (asked - applied) * dt / (BRAKE_LAG_SECONDS + dt)
            applied += swiftMin(swiftMax(move, -jerk * dt), jerk * dt)
            if (Math.abs(asked - applied) <= BRAKE_SETTLED) applied = asked
        }

        private fun gripped(dt: Double): Double {
            val pulls = applied > 0.0
            val effort = if (pulls) {
                if (train.acceleration > 0.0) train.pull(applied / train.acceleration, speed) else 0.0
            } else {
                -applied
            }
            val sign = if (pulls) 1.0 else -1.0
            val grip = grip(pulling = pulls)
            if (!(effort > 0.0) || grip == null) {
                slip = null
                return sign * effort
            }
            val currentSlip = slip
            val wantedKind = if (pulls) Slip.Kind.SPIN else Slip.Kind.SLIDE
            if (currentSlip != null && currentSlip.kind == wantedKind) {
                val slipping = Slip(kind = currentSlip.kind, seconds = currentSlip.seconds + dt)
                val gripsAgain = slipping.seconds >= Slip.DUMP_SECONDS && effort <= grip * Slip.HOLD_SHARE
                if (!slipping.isOver && !gripsAgain) {
                    slip = slipping
                    return sign * swiftMin(effort, grip * slipping.share)
                }
            }
            slip = null
            if (!(effort > grip) || !(pulls || speed > 0.0)) return sign * effort
            slip = Slip(kind = wantedKind)
            slips += 1
            return sign * swiftMin(effort, grip * Slip.DUMP_SHARE)
        }

        internal fun grip(pulling: Boolean): Double? = if (pulling) {
            course.rail.pullShare?.let { it * (train.acceleration + train.resistance(speed)) }
        } else {
            course.rail.brakeShare?.let { it * train.braking * train.traction.brakeFactor(speed) }
        }

        internal val protectionBraking: Double
            get() {
                val full = train.braking * ATSP.BRAKE_SHARE
                return course.rail.brakeShare?.let { swiftMin(full, it * train.braking * Slip.HOLD_SHARE) } ?: full
            }

        private fun curve(toPoint: Double, target: Double, margin: Double): Double {
            val level = protectionBraking * ATSP.PATTERN_SHARE
            if (!(level > 0.0)) return target
            val free = speed * ATSP.RESPONSE_SECONDS
            val reach = distance + speed * speed / level + free
            val braking = level + slopeOf(course.steepestFall(distance, swiftMin(toPoint, reach)))
            return Math.sqrt(target * target + 2.0 * braking * swiftMax(0.0, toPoint - distance - margin - free))
        }

        private val signalCurve: Double?
            get() = signal?.let { curve(toPoint = it, target = 0.0, margin = ATSP.SIGNAL_MARGIN) }

        internal fun pattern(): PatternTarget? {
            if (!(train.braking > 0.0)) return null
            var lowestSpeed = curve(toPoint = course.stop + ATSP.BUFFER_METRES, target = 0.0, margin = ATSP.BUFFER_MARGIN)
            var lowestCause = Protection.Cause.STOP
            val sigAllowed = signalCurve
            if (sigAllowed != null && sigAllowed <= lowestSpeed) {
                lowestSpeed = sigAllowed
                lowestCause = Protection.Cause.SIGNAL
            }
            for (lim in course.limits) {
                if (!(lim.end > distance && lim.speed < train.topSpeed)) continue
                val target = lim.speed + ATSP.ALLOWANCE
                val allowed = if (lim.start <= distance) target else curve(toPoint = lim.start, target = target, margin = ATSP.LIMIT_MARGIN)
                if (allowed < lowestSpeed) {
                    lowestSpeed = allowed
                    lowestCause = Protection.Cause.LIMIT
                }
            }
            return PatternTarget(speed = lowestSpeed, cause = lowestCause)
        }

        private val signalCost: Double
            get() {
                val lim = limit(distance)
                val allowed = signalCurve
                if (!protects || !(lim > 0.0) || allowed == null || !(allowed < lim)) return 0.0
                return swiftMin(swiftMax(1.0 - speed / lim, 0.0), 1.0)
            }

        internal val isShortOfSignal: Boolean
            get() = protects && (signal?.let { distance <= it && it < course.stop } ?: false)

        private fun protect() {
            val allowed = if (protects && !isOver) pattern() else null
            if (allowed == null) {
                protection = null
                isProtecting = false
                return
            }
            if (isProtecting) {
                val holds = speed == 0.0 && allowed.speed <= (if (allowed.cause == Protection.Cause.STOP) ATSP.RELEASE_MARGIN else 0.0)
                if (!holds && speed <= swiftMax(allowed.speed - ATSP.RELEASE_MARGIN, 0.0)) {
                    isProtecting = false
                }
            } else if (speed > allowed.speed || (allowed.speed <= 0.0 && notch.step > 0)) {
                isProtecting = true
                protected = true
            }
            val near = speed > allowed.speed - swiftMin(ATSP.WARN_MARGIN, allowed.speed * ATSP.WARN_SHARE)
            val atSignal = allowed.cause == Protection.Cause.SIGNAL && allowed.speed < ATSP.WARN_MARGIN
            val warns = atSignal || (near && speed > 0.0)
            protection = if (isProtecting || warns) {
                Protection(cause = allowed.cause, pattern = allowed.speed, isBraking = isProtecting)
            } else {
                null
            }
        }

        // StopAssist helpers from ManualDriveStop.swift invoked directly by ManualDrive.swift
        internal fun assistAsked(): Double? {
            if (!assists || isOver || notch.step > 0 || notch.isEmergency || !(speed > 0.0) || !(train.braking > 0.0)) {
                return null
            }
            val most = steadyBraking(StopAssist.MOST_SHARE)
            val needed = assistNeeded()
            if (isAssisting) {
                if (needed == null) return -most
                return if (needed >= train.braking * StopAssist.ROLLS_SHARE) -swiftMin(needed, most) else 0.0
            }
            if (
                needed == null ||
                !(remaining > 0.0) ||
                !(remaining <= StopAssist.SHOW_METRES) ||
                !(needed >= train.braking * StopAssist.TAKES_SHARE) ||
                !(needed <= steadyBraking(StopAssist.TAKES_AT_MOST_SHARE))
            ) {
                return null
            }
            return -needed
        }

        private fun assistNeeded(): Double? {
            val room = remaining - speed * StopAssist.LEAD_SECONDS
            return if (room > 0.0) speed * speed / (2.0 * room) - train.resistance(speed) - slope else null
        }

        private fun steadyBraking(share: Double): Double {
            val brake = train.braking * share
            return grip(pulling = false)?.let { swiftMin(brake, it * Slip.HOLD_SHARE) } ?: brake
        }

        internal val isTooFastForAssist: Boolean
            get() {
                if (
                    !assists || isAssisting || isOver || notch.isEmergency || !(speed > 0.0) || !(train.braking > 0.0) ||
                    !(remaining > 0.0) || !(remaining <= StopAssist.SHOW_METRES)
                ) {
                    return false
                }
                val needed = assistNeeded() ?: return true
                return needed > steadyBraking(StopAssist.TAKES_AT_MOST_SHARE)
            }

        val predictedStopOffsetMetres: Double?
            get() {
                if (
                    isOver || !(speed > 0.0) || !(net < -LEAST_SLOWING) ||
                    !(remaining <= StopAssist.SHOW_METRES) || !(remaining >= -StopAssist.PAST_METRES)
                ) {
                    return null
                }
                val stands = distance + speed * speed / (2.0 * -net)
                return swiftMin(swiftMax(stands - course.stop, -StopAssist.SHOW_METRES), StopAssist.PAST_METRES)
            }

        val reading: Reading
            get() {
                val tenths = swiftRoundedToInt(remaining * 10.0)
                return Reading(
                    phase = if (isOver) Reading.Phase.OVER else Reading.Phase.DRIVING,
                    notch = notch,
                    speed = swiftRoundedToInt(speedKMH),
                    limit = limitHere?.let { swiftRoundedToInt(it * 3.6) },
                    isOverspeed = isOverspeed,
                    remainingTenths = if (Math.abs(tenths) < 100) tenths else swiftRoundedToInt(remaining) * 10,
                    lateness = maxOf(0, swiftRoundedDownToInt(lateness)),
                    stopAhead = isStopAhead,
                    isAssisting = isAssisting,
                    isTooFastForAssist = isTooFastForAssist,
                    predictedTenths = predictedStopOffsetMetres?.let {
                        val predTenths = swiftRoundedToInt(it * 10.0)
                        if (Math.abs(predTenths) < 100) predTenths else swiftRoundedToInt(it) * 10
                    },
                    slip = if (isOver) null else slip?.kind,
                    protection = if (isOver) {
                        null
                    } else {
                        protection?.let {
                            Reading.Caution(
                                cause = it.cause,
                                kmh = swiftRoundedDownToInt(it.pattern * 3.6),
                                isBraking = it.isBraking,
                            )
                        }
                    },
                    result = result,
                )
            }

        private fun finish(outcome: Outcome) {
            result = Result.create(
                outcome = outcome,
                offset = distance - course.stop,
                lateness = lateness,
                overspeedSeconds = overspeedSeconds,
                usedEmergency = usedEmergency,
                assisted = assisted,
                protected = protected,
            )
        }
    }

    // endregion

    // region Timetable allowance

    /** Decision 1234: timetable allowance for traction curve, grades and wet rail (`ManualDrive.allowance`). */
    fun allowance(train: Train, course: Course, speeds: List<Double>): Double {
        val drive = Drive(train = train, course = course)
        val pullGrip = course.rail.pullShare?.let {
            Math.floor(it * Notch.POWER_STEPS.toDouble()) / Notch.POWER_STEPS.toDouble()
        }
        val brakeGrip = course.rail.brakeShare?.let {
            Math.floor(it * TIMETABLE_BRAKE_STEP.toDouble()) / TIMETABLE_BRAKE_STEP.toDouble() * train.braking
        }
        var allowance = 0.0
        var index = 0
        var metres = 0.0
        while (index + 1 < speeds.size) {
            val gains = speeds[index + 1] > speeds[index]
            var end = index
            while (end + 1 < speeds.size && speeds[end + 1] != speeds[end] && (speeds[end + 1] > speeds[end]) == gains) {
                end += 1
            }
            if (!(end > index)) {
                metres += speeds[index]
                index += 1
                continue
            }
            val fastest = swiftMax(speeds[index], speeds[end])
            for (second in index until end) {
                val speed = (speeds[second] + speeds[second + 1]) / 2.0
                val change = Math.abs(speeds[second + 1] - speeds[second])
                metres += speeds[second]
                val resistance = train.resistance(speed)
                val slope = drive.slopeOf(course.grade(metres))
                val own: Double
                if (gains) {
                    val pull = train.pull(speed)
                    val capped = pullGrip?.let { it * (train.acceleration + resistance) } ?: pull
                    own = swiftMin(pull, capped) - resistance - slope
                } else {
                    own = swiftMin(train.braking, brakeGrip ?: train.braking) + resistance + slope
                    if (!(own < change)) continue
                }
                if (!(own > 0.0) || !(fastest > 0.0)) continue
                allowance += (change / own - 1.0) * (1.0 - speed / fastest)
            }
            index = end
        }
        return swiftMax(0.0, allowance)
    }

    // endregion

    // region Lever, sound cues and panel text

    /** Street region for lever direction convention (`Map3DStreetRegion`). */
    enum class StreetRegion {
        TAIWAN,
        HONG_KONG,
        FINLAND,
        JAPAN,
    }

    /** Direction the handle moves for power (`ManualDrive.LeverDirection`, decision 1964). */
    enum class LeverDirection {
        PULL_FOR_POWER,
        PUSH_FOR_POWER,
    }

    /** Device preference for handle direction (`ManualDrive.LeverDirectionMode`, decision 1964). */
    enum class LeverDirectionMode(val rawValue: String) {
        REGIONAL("regional"),
        PULL_FOR_POWER("pullForPower"),
        PUSH_FOR_POWER("pushForPower"),
        ;

        fun resolved(region: StreetRegion): LeverDirection = when (this) {
            PULL_FOR_POWER -> LeverDirection.PULL_FOR_POWER
            PUSH_FOR_POWER -> LeverDirection.PUSH_FOR_POWER
            REGIONAL -> when (region) {
                StreetRegion.TAIWAN, StreetRegion.JAPAN, StreetRegion.HONG_KONG -> LeverDirection.PULL_FOR_POWER
                StreetRegion.FINLAND -> LeverDirection.PUSH_FOR_POWER
            }
        }

        fun title(language: AdvisorLanguage): String = when (this) {
            REGIONAL -> language.pick("Local convention", "依當地慣例", "各地域の方式")
            PULL_FOR_POWER -> language.pick("Always pull down for power", "一律下拉加速", "常に下げて力行")
            PUSH_FOR_POWER -> language.pick("Always push up for power", "一律上推加速", "常に上げて力行")
        }

        companion object {
            const val KEY: String = "manualDrive.leverDirection"

            fun settingTitle(language: AdvisorLanguage): String =
                language.pick("Lever Direction", "主控桿方向", "マスコンの操作方向")

            fun settingFooter(language: AdvisorLanguage): String = language.pick(
                "For driving a train by hand. Local convention: in Taiwan, Japan and Hong Kong, pull down for power and push up to brake; in Finland, push up for power and pull down to brake.",
                "手動駕駛時使用。依當地慣例：台灣、日本、香港下拉加速、上推煞車；芬蘭上推加速、下拉煞車。",
                "列車を手動運転するときの設定です。各地域の方式：台湾・日本・香港では下げて力行、上げてブレーキ。フィンランドでは上げて力行、下げてブレーキ。",
            )
        }
    }

    /** Handle geometry and drag snapping (`ManualDrive.Lever`, decisions 704, 1234, 1964). */
    object Lever {
        const val NEUTRAL_CATCH: Double = 0.35

        fun fraction(notch: Notch, direction: LeverDirection): Double {
            val fromPower = (Notch.FULL_POWER.step - notch.step).toDouble() / (Notch.ALL.size - 1).toDouble()
            return if (direction == LeverDirection.PUSH_FOR_POWER) fromPower else 1.0 - fromPower
        }

        fun ticks(direction: LeverDirection): List<Notch> {
            val brakeFirst = Notch.ALL.filter { !it.isEmergency }.sortedBy { it.step }
            return if (direction == LeverDirection.PULL_FOR_POWER) brakeFirst else brakeFirst.reversed()
        }

        fun tick(notch: Notch, direction: LeverDirection): Int {
            val list = ticks(direction)
            val index = list.indexOf(if (notch.isEmergency) Notch.FULL_BRAKE else notch)
            return if (index >= 0) index else 0
        }

        fun notch(start: Notch, dragged: Double, direction: LeverDirection): Notch {
            if (!dragged.isFinite()) return start
            val down = swiftMax(-100.0, swiftMin(100.0, dragged * (Notch.ALL.size - 1).toDouble()))
            val moved = if (direction == LeverDirection.PUSH_FOR_POWER) down else -down
            val nearest = Notch(start.step - swiftRoundedToInt(moved))
            if (nearest.step * start.step >= 0) return nearest
            val beyond = Math.abs(moved) - Math.abs(start.step).toDouble()
            return if (beyond < 0.5 + NEUTRAL_CATCH) Notch.NEUTRAL else nearest
        }

        data class Drag(
            val x: Double,
            val y: Double,
            val notch: Notch,
        ) {
            companion object {
                fun began(x: Double, y: Double, notch: Notch, held: Drag?): Drag =
                    if (held != null && held.x == x && held.y == y) held else Drag(x = x, y = y, notch = notch)
            }
        }

        enum class Detent {
            STEP,
            HEAVY,
        }

        fun detent(from: Notch, to: Notch): Detent? {
            if (from == to) return null
            return if (to.isEmergency || to == Notch.NEUTRAL || from.step * to.step < 0) Detent.HEAVY else Detent.STEP
        }
    }

    /** Sound cues emitted when moving the master controller (`ManualDrive.notchCues`). */
    enum class NotchSoundCue {
        NOTCH_CLICK,
        AIR_BRAKE,
        BRAKE_RELEASE,
    }

    fun notchCues(from: Notch, to: Notch): List<NotchSoundCue> {
        if (from == to) return emptyList()
        val cues = mutableListOf(NotchSoundCue.NOTCH_CLICK)
        if (to.step < 0 && to.step < from.step) {
            cues += NotchSoundCue.AIR_BRAKE
        } else if (from.step < 0 && to.step > from.step) {
            cues += NotchSoundCue.BRAKE_RELEASE
        }
        return cues
    }

    fun metresText(tenths: Int): String = "${tenths / 10}.${tenths % 10} m"

    /** `Map3DDriverHUD.distanceText`. */
    fun hudDistanceText(metres: Long): String {
        val m = maxOf(0L, metres)
        if (m < 1_000L) return "${(m + 5L) / 10L * 10L} m"
        val tenths = (m + 50L) / 100L
        return "${tenths / 10L}.${tenths % 10L} km"
    }

    /** `Map3DDriverHUD.latenessText`. */
    fun hudLatenessText(seconds: Long, language: AdvisorLanguage): String {
        if (seconds == 0L) return language.pick("On time", "準點", "定刻")
        val amount: ULong = if (seconds < 0L) (-(seconds + 1L)).toULong() + 1uL else seconds.toULong()
        val minutes: ULong = amount / GameTime.SECONDS_PER_MINUTE.toULong()
        if (seconds > 0L) {
            return if (minutes > 0uL) {
                language.pick("$minutes min late", "晚 $minutes 分", "${minutes}分遅れ")
            } else {
                language.pick("$amount s late", "晚 $amount 秒", "${amount}秒遅れ")
            }
        }
        return if (minutes > 0uL) {
            language.pick("$minutes min early", "早 $minutes 分", "${minutes}分早着")
        } else {
            language.pick("$amount s early", "早 $amount 秒", "${amount}秒早着")
        }
    }

    fun leverText(language: AdvisorLanguage): String =
        language.pick("Handle", "把手", "ハンドル")

    fun leverHint(direction: LeverDirection, language: AdvisorLanguage): String = when (direction) {
        LeverDirection.PULL_FOR_POWER -> language.pick(
            "Drag down for power and up for the brake, or tap above or below the handle for one step.",
            "下拉加速，上推煞車；點把手的上方或下方一次動一格。",
            "下にドラッグで力行、上でブレーキ。ハンドルの上下をタップすると1段ずつ動きます。",
        )
        LeverDirection.PUSH_FOR_POWER -> language.pick(
            "Drag up for power and down for the brake, or tap above or below the handle for one step.",
            "上推加速，下拉煞車；點把手的上方或下方一次動一格。",
            "上にドラッグで力行、下でブレーキ。ハンドルの上下をタップすると1段ずつ動きます。",
        )
    }

    fun emergencyText(language: AdvisorLanguage): String = Notch.EMERGENCY.label(language)

    fun startText(language: AdvisorLanguage): String = language.pick("Drive", "駕駛", "運転")

    fun startHint(language: AdvisorLanguage): String =
        language.pick("Drive this train to its next stop yourself.", "自己把這班車開到下一站。", "この列車を次の停車駅まで自分で運転します。")

    fun waitingText(language: AdvisorLanguage): String =
        language.pick("You drive when it leaves the stop.", "離站後由你駕駛。", "発車後はあなたが運転します。")

    fun powerText(language: AdvisorLanguage): String = language.pick("Power", "加速", "力行")

    fun brakeText(language: AdvisorLanguage): String = language.pick("Brake", "煞車", "ブレーキ")

    fun endText(language: AdvisorLanguage): String = language.pick("Stop driving", "結束駕駛", "運転を終える")

    fun doneText(language: AdvisorLanguage): String = language.pick("Back to the train", "回到列車", "列車に戻る")

    fun nextLabel(language: AdvisorLanguage): String = language.pick("Next", "下一站", "次へ")

    fun stopLabel(language: AdvisorLanguage): String = language.pick("Stop in", "停車點", "停止まで")

    fun settlementText(
        settled: DrivenRunSettlement,
        stopped: Boolean,
        language: AdvisorLanguage,
        moneyFormatter: (Money) -> String = { AdvisorText.moneyText(it.amount) },
    ): String? {
        if (!stopped) return null
        val unaided = settled.record.arrivals - settled.record.assisted
        val best = if (settled.isBest && unaided > 1L) language.pick(" · new best", " · 新紀錄", " · 新記録") else ""
        if (settled.bonus > Money.ZERO) {
            val riders = AdvisorText.grouped(settled.riders)
            val money = moneyFormatter(settled.bonus)
            val capped = if (settled.isCapped) {
                language.pick(" · more without the assist", " · 不用輔助賺更多", " · 補助なしならもっと稼げます")
            } else {
                ""
            }
            return language.pick(
                "Earned the company $money · $riders aboard",
                "替公司多賺 $money · 車上 $riders 人",
                "会社に${money}の収益 · 乗客${riders}人",
            ) + best + capped
        }
        if (settled.keepsAccounts) {
            return language.pick(
                "Earned the company nothing: score over ${DrivenRun.BONUS_FLOOR} to earn",
                "沒有替公司多賺：超過 ${DrivenRun.BONUS_FLOOR} 分才有",
                "会社への収益なし：${DrivenRun.BONUS_FLOOR}点を超えると獲得",
            )
        }
        val runs = AdvisorText.grouped(settled.record.runs)
        if (unaided <= 0L) {
            return language.pick("Run $runs by hand", "手動駕駛第 $runs 趟", "手動運転 ${runs}回目")
        }
        return language.pick(
            "Run $runs by hand · best ${settled.record.best} points",
            "手動駕駛第 $runs 趟 · 最佳 ${settled.record.best} 分",
            "手動運転 ${runs}回目 · ベスト${settled.record.best}点",
        )
    }

    fun marksText(total: Int, language: AdvisorLanguage): String =
        language.pick("$total points", "$total 分", "${total}点")

    // endregion
}
