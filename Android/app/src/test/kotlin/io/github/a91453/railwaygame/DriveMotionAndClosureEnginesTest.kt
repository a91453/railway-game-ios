package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.ATSP
import io.github.a91453.railwaygame.ManualDriveEngine.Course
import io.github.a91453.railwaygame.ManualDriveEngine.Drive
import io.github.a91453.railwaygame.ManualDriveEngine.Lever
import io.github.a91453.railwaygame.ManualDriveEngine.LeverDirection
import io.github.a91453.railwaygame.ManualDriveEngine.LeverDirectionMode
import io.github.a91453.railwaygame.ManualDriveEngine.Limit
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.NotchSoundCue
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Protection
import io.github.a91453.railwaygame.ManualDriveEngine.Rail
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import io.github.a91453.railwaygame.ManualDriveEngine.Slip
import io.github.a91453.railwaygame.ManualDriveEngine.StopAssist
import io.github.a91453.railwaygame.ManualDriveEngine.StreetRegion
import io.github.a91453.railwaygame.ManualDriveEngine.TractionCurve
import io.github.a91453.railwaygame.ManualDriveEngine.TrainDrive
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.DailySchedule
import io.github.a91453.railwaygame.RealTrainMotionEngine.LineTimetable
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationLine
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationStation
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationSystem
import io.github.a91453.railwaygame.RealTrainMotionEngine.RailwayOperations
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealLineShape
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealRunProfile
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealServiceDay
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealStationRef
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealStationService
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainClock
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainPerformance
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainRun
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import io.github.a91453.railwaygame.RealTrainMotionEngine.SystemTimetable
import io.github.a91453.railwaygame.RealTrainMotionEngine.TimetableTrip
import io.github.a91453.railwaygame.RealTrainMotionEngine.WeekTimetable
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import io.github.a91453.railwaygame.TrackClosureImpactEngine.Impact
import io.github.a91453.railwaygame.TrackClosureImpactEngine.Journey
import io.github.a91453.railwaygame.TrackClosureImpactEngine.JourneyLeg
import io.github.a91453.railwaygame.TrackClosureImpactEngine.LineBoardings
import io.github.a91453.railwaygame.TrackClosureImpactEngine.LineStatus
import io.github.a91453.railwaygame.TrackClosureImpactEngine.LineStretch
import io.github.a91453.railwaygame.TrackClosureImpactEngine.RoutingOracle
import io.github.a91453.railwaygame.TrackClosureImpactEngine.ServiceLineInfo
import io.github.a91453.railwaygame.TrackClosureImpactEngine.Severity
import io.github.a91453.railwaygame.TrackClosureImpactEngine.StationInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.security.MessageDigest
import java.util.Base64
import java.util.zip.GZIPInputStream

/**
 * Decision 2201: Android 1:1 port parity tests for `GamePresentation` driving,
 * real-train motion, and track-closure impact pure rule engines:
 *
 * 1. `Sources/GamePresentation/ManualDrive.swift` -> [ManualDriveEngine]
 * 2. `Sources/GamePresentation/RealTrainMotion.swift` -> [RealTrainMotionEngine]
 * 3. `Sources/GamePresentation/TrackClosureImpact.swift` -> [TrackClosureImpactEngine]
 *
 * Locks the three Swift source files (stripped SHA-256), their numeric constants,
 * single-top-level-object isolation and JDK 17 determinism, and verifies four
 * Swift 6.4.4 golden sweeps (bit-exact IEEE-754 for all non-trig paths and 1e-9
 * quantized for spherical/Mercator trig paths).
 */
class DriveMotionAndClosureEnginesTest {
    // region Helpers

    private fun swift(file: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$file").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
            .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

    private fun golden(lines: List<String>, count: Int, hash: String) {
        assertEquals("line count", count, lines.size)
        assertEquals("Swift 6.4.4 SHA-256", hash, sha256(lines.joinToString("\n")))
    }

    private class Rng(private var state: ULong) {
        fun u64(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun int(bound: Int): Int = (u64() % bound.toULong()).toInt()

        fun double(low: Double, high: Double): Double =
            low + (high - low) * ((u64() shr 11).toDouble() / 9007199254740992.0)
    }

    private fun h(v: Double): String = if (v.isNaN()) "nan" else v.toRawBits().toULong().toString(16)

    private fun q9(v: Double): String {
        if (!v.isFinite()) return if (v.isNaN()) "nan" else if (v > 0) "inf" else "-inf"
        val scaled = ManualDriveEngine.swiftRounded(v * 1_000_000_000.0)
        return ManualDriveEngine.swiftExactLong(scaled).toString()
    }

    private fun tf(v: Boolean): String = if (v) "T" else "F"

    private val allLanguages = listOf(
        AdvisorLanguage.ENGLISH,
        AdvisorLanguage.TRADITIONAL_CHINESE,
        AdvisorLanguage.JAPANESE,
    )

    private fun swiftLangName(lang: AdvisorLanguage): String = when (lang) {
        AdvisorLanguage.ENGLISH -> "english"
        AdvisorLanguage.TRADITIONAL_CHINESE -> "traditionalChinese"
        AdvisorLanguage.JAPANESE -> "japanese"
    }

    private fun swiftTemplateName(t: TractionCurve.Template): String = when (t) {
        TractionCurve.Template.HIGH_SPEED -> "highSpeed"
        TractionCurve.Template.INTERCITY -> "intercity"
        TractionCurve.Template.JAPANESE -> "japanese"
        TractionCurve.Template.METRO -> "metro"
        TractionCurve.Template.TRAM -> "tram"
        TractionCurve.Template.DIESEL -> "diesel"
        TractionCurve.Template.STEAM -> "steam"
    }

    private fun swiftDirectionName(d: LeverDirection): String = when (d) {
        LeverDirection.PULL_FOR_POWER -> "pullForPower"
        LeverDirection.PUSH_FOR_POWER -> "pushForPower"
    }

    private fun swiftDetentName(d: Lever.Detent): String = when (d) {
        Lever.Detent.STEP -> "step"
        Lever.Detent.HEAVY -> "heavy"
    }

    private fun swiftCueName(c: NotchSoundCue): String = when (c) {
        NotchSoundCue.NOTCH_CLICK -> "notchClick"
        NotchSoundCue.AIR_BRAKE -> "airBrake"
        NotchSoundCue.BRAKE_RELEASE -> "brakeRelease"
    }

    private fun swiftDriveName(d: TrainDrive): String = when (d) {
        TrainDrive.POWERING -> "powering"
        TrainDrive.HOLDING -> "holding"
        TrainDrive.COASTING -> "coasting"
        TrainDrive.BRAKING -> "braking"
    }

    private fun swiftPhaseName(p: Reading.Phase): String = when (p) {
        Reading.Phase.WAITING -> "waiting"
        Reading.Phase.DRIVING -> "driving"
        Reading.Phase.OVER -> "over"
    }

    private fun swiftSlipName(k: Slip.Kind): String = when (k) {
        Slip.Kind.SPIN -> "spin"
        Slip.Kind.SLIDE -> "slide"
    }

    private fun swiftCauseName(c: Protection.Cause): String = when (c) {
        Protection.Cause.LIMIT -> "limit"
        Protection.Cause.SIGNAL -> "signal"
        Protection.Cause.STOP -> "stop"
    }

    private fun swiftOutcomeName(o: Outcome): String = when (o) {
        Outcome.STOPPED -> "stopped"
        Outcome.PASSED -> "passed"
        Outcome.TIMED_OUT -> "timedOut"
    }

    // endregion

    // region 1. Source locks, constant locks, and JDK 17 / isolation guard

    @Test
    fun swiftSourcesMatchPortedLocks() {
        val locks = mapOf(
            "ManualDrive.swift" to "3da16caacf91a5a18d4f6d51e091764c49ebe47272d05dc688302ac735d8f25d",
            "RealTrainMotion.swift" to "9236adaae8ec55a6e6351438f190264657d1d2ef8bdd99131db3ce6858afa1aa",
            "TrackClosureImpact.swift" to "d22de8c97f09c90b08d088c994ce0055687429dcdab1b0e85ca6de7bddc35112",
        )
        for ((file, expected) in locks) {
            val bare = swift(file).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$file changed: update Kotlin port first, then refresh lock", expected, sha256(bare))
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        val mdSource = swift("ManualDrive.swift")
        val rtmSource = swift("RealTrainMotion.swift")
        fun swiftDouble(src: String, name: String): Double {
            val match = Regex("""static let $name(?:\s*:\s*Double)?\s*=\s*([\d._eE+-]+(?:\s*/\s*[\d._]+)?)""").find(src)
            assertNotNull("missing Swift constant $name", match)
            val expr = match!!.groupValues[1].replace("_", "")
            return if ('/' in expr) {
                val (a, b) = expr.split('/').map { it.trim().toDouble() }
                a / b
            } else {
                expr.toDouble()
            }
        }

        fun swiftInt(src: String, name: String): Int {
            val match = Regex("""static let $name(?:\s*:\s*Int\d*)?\s*=\s*([\d_]+)""").find(src)
            assertNotNull("missing Swift int constant $name", match)
            return match!!.groupValues[1].replace("_", "").toInt()
        }

        // ManualDrive constants
        assertEquals(swiftInt(mdSource, "powerSteps"), Notch.POWER_STEPS)
        assertEquals(swiftInt(mdSource, "brakeSteps"), Notch.BRAKE_STEPS)
        assertEquals(swiftInt(mdSource, "timetableBrakeStep"), ManualDriveEngine.TIMETABLE_BRAKE_STEP)
        assertEquals(swiftDouble(mdSource, "rollingKMHPerSecond"), ManualDriveEngine.ROLLING_KMH_PER_SECOND, 0.0)
        assertEquals(swiftDouble(mdSource, "jerk"), ManualDriveEngine.JERK, 0.0)
        assertEquals(swiftDouble(mdSource, "emergencyJerk"), ManualDriveEngine.EMERGENCY_JERK, 0.0)
        assertEquals(swiftDouble(mdSource, "stepSeconds"), ManualDriveEngine.STEP_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "stepSlack"), ManualDriveEngine.STEP_SLACK, 0.0)
        assertEquals(swiftDouble(mdSource, "overspeedTolerance"), ManualDriveEngine.OVERSPEED_TOLERANCE, 0.0)
        assertEquals(swiftDouble(mdSource, "stopWindowMetres"), ManualDriveEngine.STOP_WINDOW_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "overrunMetres"), ManualDriveEngine.OVERRUN_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "lateSeconds"), ManualDriveEngine.LATE_SECONDS, 0.0)
        assertEquals(swiftInt(mdSource, "positionMarks"), ManualDriveEngine.POSITION_MARKS)
        assertEquals(swiftInt(mdSource, "timeMarks"), ManualDriveEngine.TIME_MARKS)
        assertEquals(swiftInt(mdSource, "handlingMarks"), ManualDriveEngine.HANDLING_MARKS)
        assertEquals(swiftDouble(mdSource, "exactMetres"), ManualDriveEngine.EXACT_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "shortMetres"), ManualDriveEngine.SHORT_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "pastMetres"), ManualDriveEngine.PAST_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "exactSeconds"), ManualDriveEngine.EXACT_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "offSeconds"), ManualDriveEngine.OFF_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "overspeedMarksPerSecond"), ManualDriveEngine.OVERSPEED_MARKS_PER_SECOND, 0.0)
        assertEquals(swiftInt(mdSource, "emergencyMarks"), ManualDriveEngine.EMERGENCY_MARKS)
        assertEquals(swiftDouble(mdSource, "stopAheadShare"), ManualDriveEngine.STOP_AHEAD_SHARE, 0.0)
        assertEquals(swiftDouble(mdSource, "stopAheadMetres"), ManualDriveEngine.STOP_AHEAD_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "basicRollingShare"), ManualDriveEngine.BASIC_ROLLING_SHARE, 0.0)
        assertEquals(swiftDouble(mdSource, "basicRollingMost"), ManualDriveEngine.BASIC_ROLLING_MOST, 0.0)
        assertEquals(swiftDouble(mdSource, "gravity"), ManualDriveEngine.GRAVITY, 0.0)
        assertEquals(swiftDouble(mdSource, "gradeShare"), ManualDriveEngine.GRADE_SHARE, 0.0)
        assertEquals(swiftDouble(mdSource, "gradeStepMetres"), ManualDriveEngine.GRADE_STEP_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "brakeLagSeconds"), ManualDriveEngine.BRAKE_LAG_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "fullServiceJerk"), ManualDriveEngine.FULL_SERVICE_JERK, 0.0)
        assertEquals(swiftDouble(mdSource, "brakeSettled"), ManualDriveEngine.BRAKE_SETTLED, 0.0)
        assertEquals(swiftDouble(mdSource, "dumpSeconds"), Slip.DUMP_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "recoverSeconds"), Slip.RECOVER_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "holdSeconds"), Slip.HOLD_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "dumpShare"), Slip.DUMP_SHARE, 0.0)
        assertEquals(swiftDouble(mdSource, "holdShare"), Slip.HOLD_SHARE, 0.0)
        assertEquals(swiftDouble(mdSource, "lowBrakeKMH"), TractionCurve.LOW_BRAKE_KMH, 0.0)
        assertEquals(swiftDouble(mdSource, "highBrakeKMH"), TractionCurve.HIGH_BRAKE_KMH, 0.0)
        assertEquals(swiftInt(mdSource, "highSpeedKMH").toLong(), TractionCurve.Template.HIGH_SPEED_KMH)
        assertEquals(swiftInt(mdSource, "metroKMH").toLong(), TractionCurve.Template.METRO_KMH)
        assertEquals(swiftInt(mdSource, "metroAcceleration").toLong(), TractionCurve.Template.METRO_ACCELERATION)
        assertEquals(swiftDouble(mdSource, "patternShare"), ATSP.PATTERN_SHARE, 0.0)
        assertEquals(swiftDouble(mdSource, "responseSeconds"), ATSP.RESPONSE_SECONDS, 0.0)
        assertEquals(swiftDouble(mdSource, "allowance"), ATSP.ALLOWANCE, 0.0)
        assertEquals(swiftDouble(mdSource, "warnMargin"), ATSP.WARN_MARGIN, 0.0)
        assertEquals(swiftDouble(mdSource, "warnShare"), ATSP.WARN_SHARE, 0.0)
        assertEquals(swiftDouble(mdSource, "releaseMargin"), ATSP.RELEASE_MARGIN, 0.0)
        assertEquals(swiftDouble(mdSource, "limitMargin"), ATSP.LIMIT_MARGIN, 0.0)
        assertEquals(swiftDouble(mdSource, "signalMargin"), ATSP.SIGNAL_MARGIN, 0.0)
        assertEquals(swiftDouble(mdSource, "bufferMetres"), ATSP.BUFFER_METRES, 0.0)
        assertEquals(swiftDouble(mdSource, "bufferMargin"), ATSP.BUFFER_MARGIN, 0.0)
        assertEquals(swiftDouble(mdSource, "neutralCatch"), Lever.NEUTRAL_CATCH, 0.0)

        // The stopping assist and the predicted stand (ManualDriveStop.swift)
        val stopSource = swift("ManualDriveStop.swift")
        assertEquals(swiftDouble(stopSource, "takesShare"), StopAssist.TAKES_SHARE, 0.0)
        assertEquals(swiftDouble(stopSource, "takesAtMostShare"), StopAssist.TAKES_AT_MOST_SHARE, 0.0)
        assertEquals(swiftDouble(stopSource, "rollsShare"), StopAssist.ROLLS_SHARE, 0.0)
        assertEquals(swiftDouble(stopSource, "leadSeconds"), StopAssist.LEAD_SECONDS, 0.0)
        assertEquals(swiftDouble(stopSource, "leastSlowing"), ManualDriveEngine.LEAST_SLOWING, 0.0)

        // RealTrainMotion constants
        assertEquals(swiftInt(rtmSource, "dwellSeconds"), RealTrainMotionEngine.DWELL_SECONDS)
        assertEquals(swiftInt(rtmSource, "mostDrawn"), RealTrainMotionEngine.MOST_DRAWN)
        assertEquals(swiftDouble(rtmSource, "shownFromReferenceSize"), RealTrainMotionEngine.SHOWN_FROM_REFERENCE_SIZE, 0.0)
        assertEquals(swiftInt(rtmSource, "realTrainsPerWay"), RealTrainMotionEngine.REAL_TRAINS_PER_WAY)
        assertEquals(swiftInt(rtmSource, "realServiceLinesShown"), RealTrainMotionEngine.REAL_SERVICE_LINES_SHOWN)
    }

    @Test
    fun enginesKeepSingleTopLevelObjectAndJdk17SafeApis() {
        val forbidden = Regex("""BreakIterator|java\.time|Locale|\.format\(|Math\.clamp|\.removeFirst\(|\.removeLast\(""")
        val declaration = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:(?:data|sealed|enum|value|abstract)\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        for (engine in listOf("ManualDriveEngine", "RealTrainMotionEngine", "TrackClosureImpactEngine")) {
            val source = StringsAndWiringTestSources.source("$engine.kt")
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            assertNull("$engine contains forbidden API: ${forbidden.find(source)?.value}", forbidden.find(source))
            assertEquals(
                "$engine must declare only one top-level object",
                listOf(engine),
                declaration.findAll(source).map { it.groupValues[1] }.toList(),
            )
        }
    }

    // endregion

    // region 2. Swift 6.4.4 Golden Sweep 1: ManualDrive (735 lines, raw IEEE-754 bits)

    @Test
    fun swiftSweep1ManualDriveBitExact() {
        val lines = ArrayList<String>()
        val rng = Rng(2201_01uL)

        // 1.1 TractionCurve templates, fullShare, stepShare, brakeFactor
        val templates = TractionCurve.Template.entries
        for ((ti, tmpl) in templates.withIndex()) {
            val curve = TractionCurve.of(tmpl)
            lines += "TC|$ti|${h(curve.powerShare)}|${h(curve.fadeShare)}|${h(curve.emergencyRatio)}|${h(curve.lowSpeedBrake)}"
            val speeds = listOf(-5.0, 0.0, 5.0, 19.44, 19.45, 25.0, 40.0, 60.0, 83.33, 90.0, Double.NaN, Double.POSITIVE_INFINITY)
            for (s in speeds) {
                lines += "TCF|$ti|${h(s)}|${h(curve.fullShare(s, 83.33333333333333))}|${h(curve.brakeFactor(s))}"
            }
            for (step in -1..6) {
                lines += "TCS|$ti|$step|${h(curve.stepShare(step, 50.0, 83.33333333333333))}"
            }
        }

        // 1.2 Template(type:performance:) across all TrainTypes and TrainPerformance presets
        val perfPresets = listOf(
            "standard" to TrainPerformance.STANDARD,
            "highSpeed" to TrainPerformance.HIGH_SPEED,
            "metro" to TrainPerformance.METRO,
            "metroC381" to TrainPerformance.METRO_C381,
            "steam" to TrainPerformance.STEAM,
            "midsummerFormosa" to TrainPerformance.MIDSUMMER_FORMOSA,
            "dieselExpress" to TrainPerformance.DIESEL_EXPRESS,
            "dieselRailcar" to TrainPerformance.DIESEL_RAILCAR,
            "r100" to TrainPerformance.R100_CHU_KUANG,
            "r200" to TrainPerformance.R200_CHU_KUANG,
            "forest" to TrainPerformance.FOREST_RAILWAY,
            "keikyu" to TrainPerformance.KEIKYU_NEW1000,
            "emu3000" to TrainPerformance.EMU3000,
            "customFast" to TrainPerformance(acceleration = 1_200L, braking = 2_000L, topSpeed = 200L),
            "customMetro" to TrainPerformance(acceleration = 3_000L, braking = 3_500L, topSpeed = 90L),
            "customSlow" to TrainPerformance(acceleration = 2_999L, braking = 3_500L, topSpeed = 90L),
        )
        for ((name, perf) in perfPresets) {
            val tNil = TractionCurve.Template.of(null, perf)
            val train = ManualDriveEngine.Train.of(perf, null)
            lines += "PERF|$name|${swiftTemplateName(tNil)}|${h(train.acceleration)}|${h(train.braking)}|${h(train.topSpeed)}|${h(train.rolling)}|${h(train.kneeSpeed)}|${h(train.fadeSpeed)}|${h(train.basicRolling)}|${h(train.drag)}|${h(train.emergencyShare)}"
            for (s in listOf(0.0, 10.0, 30.0, 80.0)) {
                lines += "TRN|$name|${h(s)}|${h(train.resistance(s))}|${h(train.pull(s))}|${h(train.acceleration(s))}|${h(train.pull(0.6, s))}|${h(train.serviceBraking(s))}|${h(train.braking(5, s))}|${h(train.emergencyBraking(s))}"
            }
        }
        for (type in TrainType.allCases) {
            val perf = type.performance ?: TrainPerformance.STANDARD
            val tmpl = TractionCurve.Template.of(type, perf)
            val train = ManualDriveEngine.Train.of(perf, type)
            lines += "TYPE|${type.rawValue}|${swiftTemplateName(tmpl)}|${h(train.emergencyShare)}|${h(train.traction.powerShare)}"
        }

        // 1.3 Lever, LeverDirectionMode, Notch, notchCues, panel words
        for (n in Notch.ALL) {
            val labels = allLanguages.joinToString("/") { n.label(it) }
            lines += "NOTCH|${n.step}|${n.mark}|${n.raised.step}|${n.lowered.step}|${tf(n.isEmergency)}|$labels"
        }
        for (mode in LeverDirectionMode.entries) {
            val regions = listOf(StreetRegion.TAIWAN, StreetRegion.HONG_KONG, StreetRegion.FINLAND, StreetRegion.JAPAN)
            val resolved = regions.joinToString(",") { swiftDirectionName(mode.resolved(it)) }
            val titles = allLanguages.joinToString("/") { mode.title(it) }
            lines += "LMODE|${mode.rawValue}|$resolved|$titles"
        }
        for (dir in LeverDirection.entries) {
            val dirName = swiftDirectionName(dir)
            val ticks = Lever.ticks(dir).joinToString(",") { it.mark }
            val hints = allLanguages.joinToString("/") { ManualDriveEngine.leverHint(dir, it) }
            lines += "LDIR|$dirName|$ticks|$hints"
            for (n in Notch.ALL) {
                val frac = Lever.fraction(n, dir)
                val tick = Lever.tick(n, dir)
                lines += "LFRAC|$dirName|${n.step}|${h(frac)}|$tick"
            }
            val drags = listOf(-1.5, -0.5, -0.2, -0.07, -0.05, 0.0, 0.05, 0.07, 0.12, 0.25, 0.5, 1.5, Double.NaN)
            for (start in listOf(Notch(2), Notch.NEUTRAL, Notch(-2), Notch.FULL_POWER, Notch.EMERGENCY)) {
                for (d in drags) {
                    val res = Lever.notch(start, d, dir)
                    lines += "LDRAG|$dirName|${start.step}|${h(d)}|${res.step}"
                }
            }
        }
        for (a in Notch.ALL) {
            for (b in listOf(Notch.EMERGENCY, Notch.FULL_BRAKE, Notch(-2), Notch.NEUTRAL, Notch(2), Notch.FULL_POWER)) {
                val det = Lever.detent(a, b)?.let(::swiftDetentName) ?: "nil"
                val cues = ManualDriveEngine.notchCues(a, b).joinToString(",") { swiftCueName(it) }
                lines += "NCUE|${a.step}|${b.step}|$det|$cues"
            }
        }
        val drag0 = Lever.Drag.began(10.0, 20.0, Notch.NEUTRAL, null)
        val drag1 = Lever.Drag.began(10.0, 20.0, Notch.FULL_POWER, drag0)
        val drag2 = Lever.Drag.began(11.0, 20.0, Notch.FULL_POWER, drag0)
        lines += "DRAG|${drag0.notch.step}|${drag1.notch.step}|${drag2.notch.step}"

        for (lang in allLanguages) {
            lines += "TXT|${swiftLangName(lang)}|" + listOf(
                LeverDirectionMode.settingTitle(lang),
                LeverDirectionMode.settingFooter(lang),
                ManualDriveEngine.leverText(lang),
                ManualDriveEngine.emergencyText(lang),
                ManualDriveEngine.startText(lang),
                ManualDriveEngine.startHint(lang),
                ManualDriveEngine.waitingText(lang),
                ManualDriveEngine.powerText(lang),
                ManualDriveEngine.brakeText(lang),
                ManualDriveEngine.endText(lang),
                ManualDriveEngine.doneText(lang),
                ManualDriveEngine.nextLabel(lang),
                ManualDriveEngine.stopLabel(lang),
                ManualDriveEngine.marksText(92, lang),
                ATSP.usedText(lang),
                StopAssist.usedText(lang),
                Reading.WAITING.label(lang, stop = "Taipei"),
            ).joinToString("|")
        }

        // 1.4 Allowance sweep across rails, grades, and trains
        val rails = listOf(Rail.DRY, Rail.WET, Rail.STORM, Rail.SNOW)
        val gradeProfiles = listOf(
            emptyList(),
            listOf(0.0, 0.02, 0.03, 0.01, -0.02, -0.035, 0.0),
            listOf(-0.025, -0.025, -0.025, 0.015, 0.015),
        )
        for ((pi, entry) in perfPresets.take(6).withIndex()) {
            val train = ManualDriveEngine.Train.of(entry.second)
            for ((ri, rail) in rails.withIndex()) {
                for ((gi, grades) in gradeProfiles.withIndex()) {
                    val course = Course(stop = 2_000.0, limits = emptyList(), scheduled = 120.0, grades = grades, rail = rail)
                    val speeds = ArrayList<Double>(80)
                    for (sec in 0 until 80) {
                        val s = when {
                            sec < 25 -> ManualDriveEngine.swiftMin(train.topSpeed, train.acceleration * sec.toDouble())
                            sec < 55 -> train.topSpeed
                            else -> ManualDriveEngine.swiftMax(0.0, train.topSpeed - train.braking * (sec - 55).toDouble())
                        }
                        speeds += s
                    }
                    val allow = ManualDriveEngine.allowance(train, course, speeds)
                    lines += "ALLOW|$pi|$ri|$gi|${h(allow)}|${h(course.grade(-5.0))}|${h(course.grade(37.5))}|${h(course.grade(999.0))}|${h(course.steepestFall(20.0, 140.0))}"
                }
            }
        }

        // 1.5 Full driving physics simulations
        fun logDrive(tag: String, d: Drive) {
            val r = d.reading
            val prot = r.protection?.let { "${swiftCauseName(it.cause)}:${it.kmh}:${tf(it.isBraking)}" } ?: "nil"
            val slipStr = r.slip?.let(::swiftSlipName) ?: "nil"
            val drv = d.drive?.let(::swiftDriveName) ?: "nil"
            val pred = r.predictedTenths?.toString() ?: "nil"
            val rem = r.remainingTenths?.toString() ?: "nil"
            val lim = r.limit?.toString() ?: "nil"
            lines += "SIM|$tag|${h(d.distance)}|${h(d.speed)}|${h(d.applied)}|${h(d.net)}|${h(d.elapsed)}|${h(d.overspeedSeconds)}|${h(d.allowance)}|${tf(d.usedEmergency)}|${tf(d.isAssisting)}|${tf(d.assisted)}|${tf(d.isProtecting)}|${tf(d.protected)}|${d.slips}|$drv|${swiftPhaseName(r.phase)}|${r.speed}|$lim|${tf(r.isOverspeed)}|$rem|${r.lateness}|${tf(r.stopAhead)}|${tf(r.isTooFastForAssist)}|$pred|$slipStr|$prot"
            val res = d.result ?: return
            val run = res.run(7L)
            lines += "RES|$tag|${swiftOutcomeName(res.outcome)}|${h(res.offset)}|${h(res.lateness)}|${res.position}|${res.time}|${res.handling}|${res.total}|${res.grade.rawValue}|${run.offset}|${run.lateness}|${run.overspeed}|${tf(run.usedEmergency)}|${tf(run.assisted)}"
            for (lang in allLanguages) {
                val txt = res.text(lang)
                lines += "RESTXT|$tag|${swiftLangName(lang)}|${txt.title}|${txt.lines.joinToString(";")}|${txt.total?.toString() ?: "nil"}|${txt.grade ?: "nil"}"
            }
        }

        // Scenario A: 3-leg consecutive chain with settlement
        var record: DrivingRecord? = null
        for (legIdx in 0 until 3) {
            val stopDist = 900.0 + legIdx.toDouble() * 350.0
            val course = Course(
                stop = stopDist,
                limits = listOf(Limit(200.0, 450.0, 60.0 / 3.6)),
                scheduled = 75.0 + legIdx.toDouble() * 20.0,
                grades = listOf(0.0, 0.01, -0.015, 0.005, 0.0),
                rail = if (legIdx == 2) Rail.WET else Rail.DRY,
            )
            val train = ManualDriveEngine.Train.of(if (legIdx == 1) TrainPerformance.EMU3000 else TrainPerformance.STANDARD)
            val d = Drive(train = train, course = course, assists = legIdx == 1, protects = legIdx == 2)
            d.set(Notch.FULL_POWER)
            var tick = 0
            while (!d.isOver && tick < 9_000) {
                val lim = d.limitHere
                if (lim != null && d.speed > lim - 1.0) {
                    d.set(Notch.NEUTRAL)
                } else if (d.remaining < 260.0 && d.speed > 2.0) {
                    val needed = d.speed * d.speed / (2.0 * ManualDriveEngine.swiftMax(d.remaining, 1.0))
                    val step = ManualDriveEngine.swiftRoundedUpToInt(needed / train.braking * 5.0)
                    d.set(Notch(-minOf(maxOf(step, 1), 7)))
                } else if (d.remaining < 260.0 && d.speed <= 2.0 && d.remaining > 1.0) {
                    d.set(Notch(-1))
                } else if (d.notch == Notch.NEUTRAL && d.limitHere == null && d.remaining >= 260.0) {
                    d.set(Notch.FULL_POWER)
                }
                d.advance(0.05)
                tick += 1
                if (tick == 400 || tick == 1200) logDrive("A${legIdx}_$tick", d)
            }
            logDrive("A${legIdx}_end", d)
            val res = d.result
            if (res != null) {
                val run = res.run(7L)
                val riders = (120 + legIdx * 45).toLong()
                val now = GameTime((1_000 + legIdx * 300).toLong())
                val keepsAccounts = legIdx != 0
                val outcome = DrivenRunEngine.settle(
                    run = run,
                    train = DrivenRunTrain(isPlaced = true, runsService = true, hasLine = true, riders = riders),
                    driving = record,
                    now = now,
                    keepsAccounts = keepsAccounts,
                ) as DrivenRunOutcome.Settled
                record = outcome.settlement.record
                for (lang in allLanguages) {
                    val st = res.text(lang, outcome.settlement)
                    lines += "SETTLE|$legIdx|${swiftLangName(lang)}|${st.lines.joinToString(";")}"
                }
            }
        }

        // Scenario B: Snow rail wheelspin + wheelslide + emergency brake + overspeed
        run {
            val train = ManualDriveEngine.Train.of(TrainPerformance.HIGH_SPEED, TrainType.HIGH_SPEED)
            val course = Course(
                stop = 1_500.0,
                limits = listOf(Limit(100.0, 600.0, 50.0 / 3.6)),
                scheduled = 60.0,
                grades = listOf(-0.03, -0.02, -0.02, 0.01, 0.02),
                rail = Rail.SNOW,
            )
            val d = Drive(train = train, course = course, speed = 15.0)
            d.set(Notch.FULL_POWER)
            for (i in 0 until 80) {
                d.advance(0.1)
                if (i == 5 || i == 15 || i == 30 || i == 79) logDrive("B_spin_$i", d)
            }
            d.set(Notch.FULL_BRAKE)
            for (i in 0 until 60) {
                d.advance(0.1)
                if (i == 3 || i == 15 || i == 59) logDrive("B_slide_$i", d)
            }
            d.set(Notch.EMERGENCY)
            for (i in 0 until 40) {
                d.advance(0.1)
                if (d.isOver) break
            }
            logDrive("B_end", d)
        }

        // Scenario C: ATS-P signal at danger, allowance, clear, buffer stop
        run {
            val train = ManualDriveEngine.Train.of(TrainPerformance.METRO, TrainType.B)
            val course = Course(
                stop = 600.0,
                limits = listOf(Limit(200.0, 400.0, 45.0 / 3.6)),
                scheduled = 50.0,
                grades = listOf(0.0, -0.02, -0.02, 0.0),
                rail = Rail.STORM,
            )
            val d = Drive(train = train, course = course, speed = 18.0, assists = false, protects = true)
            d.setSignal(350.0)
            d.set(Notch.FULL_POWER)
            for (i in 0 until 180) {
                d.advance(0.25)
                if (i == 10 || i == 40 || i == 100) logDrive("C_sig_$i", d)
            }
            d.setSignal(null)
            d.set(Notch.FULL_POWER)
            for (i in 0 until 300) {
                d.advance(0.25)
                if (i == 30 || i == 80) logDrive("C_clr_$i", d)
                if (d.isOver) break
            }
            logDrive("C_end", d)
        }

        // Scenario D: Overrun (.passed) and Timeout (.timedOut)
        run {
            val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)
            val course = Course(stop = 200.0, limits = emptyList(), scheduled = 30.0)
            val dPass = Drive(train = train, course = course, speed = 25.0)
            dPass.set(Notch.FULL_POWER)
            repeat(100) {
                dPass.advance(0.2)
                if (dPass.isOver) return@repeat
            }
            logDrive("D_pass", dPass)

            val dTime = Drive(train = train, course = course, speed = 0.0)
            dTime.set(Notch.NEUTRAL)
            repeat(60) {
                dTime.advance(5.0)
                if (dTime.isOver) return@repeat
            }
            logDrive("D_time", dTime)
        }

        // Scenario E: 20 seeded random runs
        for (runIdx in 0 until 20) {
            val perf = perfPresets[rng.int(perfPresets.size)].second
            val train = ManualDriveEngine.Train.of(perf)
            val rail = rails[rng.int(rails.size)]
            val grades = List(12) { rng.double(-0.04, 0.04) }
            val limits = listOf(Limit(rng.double(50.0, 200.0), rng.double(250.0, 500.0), rng.double(10.0, 28.0)))
            val course = Course(
                stop = rng.double(400.0, 1200.0),
                limits = limits,
                scheduled = rng.double(40.0, 120.0),
                grades = grades,
                rail = rail,
            )
            val d = Drive(
                train = train,
                course = course,
                speed = rng.double(0.0, train.topSpeed * 0.6),
                assists = rng.int(2) == 1,
                protects = rng.int(2) == 1,
            )
            if (rng.int(3) == 0) d.setSignal(rng.double(150.0, course.stop - 50.0))
            for (step in 0 until 40) {
                if (step % 5 == 0) d.set(Notch(rng.int(14) - 8))
                if (step == 20) d.setSignal(null)
                d.advance(rng.double(0.01, 0.6))
                if (d.isOver) break
            }
            logDrive("E_$runIdx", d)
            val r = d.reading
            for (lang in allLanguages) {
                lines += "E_HUD|$runIdx|${swiftLangName(lang)}|${r.stopAheadText(lang) ?: "nil"}|${r.distanceText(lang) ?: "nil"}|${r.latenessText(lang)}|${r.label(lang, stop = "Alpha")}"
            }
        }

        golden(lines, 735, "1a151a0fe95844e75fa3c0c734bd2c3da830804dd0a0a14d821364062ffd076c")
    }

    // endregion

    // region 3. Swift 6.4.4 Golden Sweeps 2A & 2B: RealTrainMotion

    @Test
    fun swiftSweep2ARealTrainMotionNonTrigBitExact() {
        val lines = ArrayList<String>()
        val rng = Rng(2201_02uL)

        // 2A.1 RealRunProfile
        val perfs = listOf(
            "metro" to RealTrainPerformance.METRO,
            "hsr" to RealTrainPerformance.HIGH_SPEED,
            "local" to RealTrainPerformance.LOCAL,
            "customCoast" to RealTrainPerformance(2.0, 2.5, 160.0, RealTrainPerformance.Coast(0.3, 0.5), null),
            "badCoast" to RealTrainPerformance(2.0, 1.0, 160.0, RealTrainPerformance.Coast(1.5, 0.5), RealTrainPerformance.Spare(3.0, 4.0)),
        )
        for ((pi, entry) in perfs.withIndex()) {
            val (name, p) = entry
            for (k in 0 until 60) {
                val km = if (k == 0) 0.0 else if (k == 1) 0.05 else rng.double(0.1, 45.0)
                val sec = if (k == 0) 10.0 else if (k == 2) 0.0 else rng.double(5.0, 900.0)
                val prof = RealRunProfile.make(km, sec, p)
                if (prof != null) {
                    val ts = listOf(-1.0, 0.0, sec * 0.1, sec * 0.35, sec * 0.5, sec * 0.72, sec * 0.9, sec, sec + 5.0)
                    val progs = ts.joinToString(",") { h(prof.progress(it)) }
                    lines += "PROF|$pi|$name|$k|${h(prof.acceleration)}|${h(prof.braking)}|${h(prof.coasting)}|${h(prof.cruise)}|${h(prof.brakeFrom)}|${h(prof.accelerating)}|${h(prof.running)}|${h(prof.coastSeconds)}|$progs"
                } else {
                    lines += "PROF|$pi|$name|$k|nil"
                }
            }
        }

        // 2A.2 RealTrainRun way & place
        val linearRun = checkNotNull(
            RealTrainRun.of(
                stops = listOf(
                    RealTrainRun.Stop(0.0, 28_800, 28_820),
                    RealTrainRun.Stop(3.2, 29_000, 29_030),
                    RealTrainRun.Stop(12.5, 29_450, 29_480),
                ),
                performance = RealTrainPerformance.HIGH_SPEED,
            ),
        )
        for (sec in listOf(28_799.0, 28_800.0, 28_810.0, 28_820.0, 28_860.5, 28_950.0, 29_000.0, 29_015.0, 29_200.25, 29_450.0, 29_480.0, 29_481.0)) {
            val p = linearRun.place(sec, null)
            lines += "LIN|${h(sec)}|${p?.let { "${h(it.km)},${h(it.towardKm)}" } ?: "nil"}"
        }
        val ringRun = checkNotNull(
            RealTrainRun.of(
                stops = listOf(
                    RealTrainRun.Stop(9.0, 0, 20),
                    RealTrainRun.Stop(1.0, 200, 220),
                    RealTrainRun.Stop(5.0, 450, 470),
                ),
                performance = RealTrainPerformance.METRO,
            ),
        )
        for (sec in listOf(-1.0, 0.0, 10.0, 50.0, 110.0, 199.5, 210.0, 335.0, 460.0, 471.0)) {
            val p = ringRun.place(sec, 10.0)
            lines += "RNG|${h(sec)}|${p?.let { "${h(it.km)},${h(it.towardKm)}" } ?: "nil"}"
        }
        for ((a, b, r) in listOf(Triple(1.0, 9.0, 10.0), Triple(9.0, 1.0, 10.0), Triple(0.0, 5.0, 10.0), Triple(5.0, 0.0, 10.0), Triple(2.5, 7.5, 10.0))) {
            lines += "WAY|${h(a)}|${h(b)}|${h(r)}|${h(RealTrainRun.way(a, b, r))}"
        }

        // 2A.3 RealTrainTraffic across sets, daily, week, headway
        val ops = buildSweep2AOperations()
        val traffic = RealTrainTraffic.create(ops) { true }
        val wed = RealServiceDay(3, false)
        val tue = RealServiceDay(2, false)
        val hol = RealServiceDay(4, true)
        val sun = RealServiceDay(0, false)
        val queries = listOf(
            listOf("am", wed, tue, 29_100.0),
            listOf("midnight", wed, tue, 600.0),
            listOf("hol", hol, wed, 30_900.0),
            listOf("offpeak", sun, RealServiceDay(6, false), 40_000.0),
            listOf("night", wed, tue, 10_000.0),
        )
        for (line in traffic.lines) {
            for (q in queries) {
                val tag = q[0] as String
                val day = q[1] as RealServiceDay
                val prev = q[2] as RealServiceDay
                val sec = q[3] as Double
                val ps = traffic.places(line, sec, day, prev)
                val pStr = ps.joinToString(";") {
                    val tName = traffic.trainName(line, it.key) ?: "-"
                    val exp = tf(RealTrainTraffic.isExpress(it.key))
                    val mod = RealTrainTraffic.traModel(it.key) ?: "-"
                    val kmStr = if (line.ringKm != null) "${q9(it.km)}:${q9(it.towardKm)}" else "${h(it.km)}:${h(it.towardKm)}"
                    "${it.key}:$kmStr:$tName:$exp:$mod"
                }
                lines += "PL|${line.system}|${line.line.id}|$tag|$pStr"
            }
        }

        // 2A.4 RealRailwayOperations.service & formatting
        val svcQueries = listOf(
            listOf("臺北車站", "mrt", 29_100, wed, tue),
            listOf("台北火車站", "mrt", 400, wed, tue),
            listOf("高鐵台北站", "thsr_sched", 29_000, wed, tue),
            listOf("高鐵台北站", "thsr_sched", 50, wed, tue),
            listOf("台鐵基隆火車站", "tra_sched", 28_500, wed, tue),
            listOf("臺北", "tra_sched", 500, wed, tue),
            listOf("瑞芳", "tra_sched", 29_000, wed, tue),
            listOf("A", "mrt", 29_000, wed, tue),
            listOf("A", "mrt", 10_000, wed, tue),
        )
        for (q in svcQueries) {
            val station = q[0] as String
            val sys = q[1] as String
            val after = q[2] as Int
            val d = q[3] as RealServiceDay
            val prev = q[4] as RealServiceDay
            val svcs = ops.service(station, sys, after, d, prev)
            val sStr = svcs.joinToString(";") { svc ->
                when (svc) {
                    is RealStationService.Next -> "N:" + svc.trains.joinToString(",") {
                        "${it.system}|${it.line}|${it.lineName}|${it.destination}|${it.second}"
                    }
                    is RealStationService.Headway -> "H:${svc.system}|${svc.line}|${svc.lineName}|${svc.seconds}"
                }
            }
            lines += "SVC|$station|$sys|$after|$sStr"
        }
        for (name in listOf("縱貫線北段（基隆–竹南）", "環狀線(測試)", "（全括號）", "板南線", "臺北火車站", "高鐵台中站", "台鐵高雄車站", "  Taipei Main Station  ", "台北站車站")) {
            lines += "STR|$name|${RealTrainMotionEngine.shortName(name)}|${RealTrainMotionEngine.transferStationName(name)}|${RealTrainMotionEngine.stationKey(name)}"
        }
        for (s in listOf(-60, 0, 59, 60, 29_520, 86_399, 86_400, 90_060)) {
            lines += "CLK|$s|${RealTrainMotionEngine.realClockText(s)}"
        }

        // 2A.4b realServiceText across EN, ZH-Hant, JA
        val matched = listOf(
            RealStationRef("台北車站", "mrt"),
            RealStationRef("台北", "thsr_sched"),
            RealStationRef("臺北", "tra_sched"),
        )
        val enNames = mapOf(
            "mrt|頂埔" to "Dingpu",
            "mrt|南港展覽館" to "Nangang",
            "thsr_sched|左營" to "Zuoying",
            "tra_sched|桃園" to "Taoyuan",
        )
        for (lang in allLanguages) {
            val txt = RealTrainMotionEngine.realServiceText(
                operations = ops,
                matchedStations = matched,
                nowSeconds = 3L * 86_400L + 29_100L,
                isHolidayOnDay = { false },
                language = lang,
                destinationName = { chinese, siteSys ->
                    if (lang == AdvisorLanguage.TRADITIONAL_CHINESE) chinese else enNames["$siteSys|$chinese"] ?: chinese
                },
            )
            lines += "SVCTXT|${swiftLangName(lang)}|${txt.joinToString(" || ")}"
        }

        // 2A.5 RealTrainClock
        var prevClock: RealTrainClock? = null
        val clockInputs = listOf(
            28_800L to 100.0,
            28_801L to 100.1,
            28_802L to 100.12,
            28_805L to 103.12,
            28_810L to 115.0,
            86_399L to 116.0,
            86_405L to 117.0,
            259_200L to 118.0,
        )
        for ((idx, entry) in clockInputs.withIndex()) {
            val (nowSec, t) = entry
            val clk = RealTrainClock.create(nowSec, isHolidayOnDay = { it == 0L }, previous = prevClock, time = t)
            prevClock = clk
            val samples = listOf(t - 0.1, t, t + 0.05, t + 0.5, t + 2.0, t + 10.0)
                .joinToString(",") { h(clk.second(it, glides = true)) }
            lines += "RCLK|$idx|${clk.day}|${clk.today.weekday}|${tf(clk.today.isHoliday)}|${clk.dayBefore.weekday}|${h(clk.from)}|${h(clk.to)}|${h(clk.duration)}|${tf(clk.isMoving)}|${h(clk.pace(true))}|${h(clk.pace(false))}|${h(clk.second(t + 0.05, false))}|$samples"
        }

        golden(lines, 389, "ecf6bc56b64b5ae8d93c9dd79d601eab2f4bbb0802627764307640018023cd2a")
    }

    @Test
    fun swiftSweep2BRealTrainMotionSphericalMercatorParity() {
        val lines = ArrayList<String>()
        val coords = listOf(
            Coordinate(25.0479308, 121.5170046),
            Coordinate(25.0530000, 121.6070000),
            Coordinate(24.9890000, 121.3130000),
            Coordinate(22.6870000, 120.3070000),
        )
        val shape = checkNotNull(RealLineShape.of(coords))
        lines += "SHP|${q9(shape.lengthKm)}|" + shape.cumulativeKm.joinToString(",") { q9(it) }
        for (km in listOf(-2.0, 0.0, 1.5, 5.0, shape.lengthKm / 2.0, shape.lengthKm, shape.lengthKm + 10.0)) {
            val c = shape.coordinate(km)
            lines += "SHPC|${q9(km)}|${q9(c.latitude)}|${q9(c.longitude)}"
        }

        val anchor = checkNotNull(GeoAnchor.create(250_479_308L, 1_215_170_046L))
        val bounds = CatalogWorldBounds.STANDARD
        val frame = WorldFrame.of(anchor, bounds)
        val visible = WorldRegion.ofBounds(bounds)
        val ops = RailwayOperations(
            systems = mapOf(
                "trtc" to OperationSystem(
                    id = "trtc",
                    name = "TRTC",
                    lines = listOf(
                        OperationLine(
                            id = "L1",
                            name = "測試線",
                            color = "#0070BD",
                            stations = listOf(
                                OperationStation("西", 25.0479308, 121.4800000, 0.0),
                                OperationStation("中", 25.0479308, 121.5170046, 3.7),
                                OperationStation("東", 25.0479308, 121.5600000, 8.0),
                            ),
                            segmentRunSec = listOf(300, 360),
                            shape = listOf(
                                Coordinate(25.0479308, 121.4800000),
                                Coordinate(25.0479308, 121.5170046),
                                Coordinate(25.0479308, 121.5600000),
                            ),
                        ),
                        OperationLine(
                            id = "FAR",
                            name = "遠線",
                            color = "#FF0000",
                            peakHeadwaySec = 600,
                            stations = listOf(
                                OperationStation("南", 22.60, 120.30, 0.0),
                                OperationStation("南2", 22.65, 120.30, 5.5),
                            ),
                        ),
                    ),
                ),
            ),
            timetables = mapOf(
                "trtc" to SystemTimetable(
                    system = "trtc",
                    lines = mapOf(
                        "L1" to LineTimetable(
                            days = List(7) { "W" },
                            sets = mapOf(
                                "W" to listOf(
                                    TimetableTrip(listOf(TimetableTrip.Call(0, 28_800), TimetableTrip.Call(1, 29_130), TimetableTrip.Call(2, 29_520))),
                                    TimetableTrip(listOf(TimetableTrip.Call(2, 28_800), TimetableTrip.Call(1, 29_190), TimetableTrip.Call(0, 29_520))),
                                ),
                            ),
                        ),
                    ),
                ),
            ),
        )
        val traffic = RealTrainTraffic.create(ops, frame, bounds, bought = emptySet(), marginMetres = 2_000.0)
        val trafficBought = RealTrainTraffic.create(ops, frame, bounds, bought = setOf("trtc:L1"), marginMetres = 2_000.0)
        lines += "TRAF|${traffic.lines.joinToString(",") { it.line.id }}|${trafficBought.lines.size}"
        val day = RealServiceDay(3)
        for (sec in listOf(28_800.0, 28_950.0, 29_110.0, 29_350.0, 29_520.0)) {
            val dots = traffic.trains(sec, day, day, frame, visible)
            val dStr = dots.joinToString(";") {
                "${it.id}:${q9(it.x)}:${q9(it.y)}:${q9(it.headingX)}:${q9(it.headingY)}:${it.color.red},${it.color.green},${it.color.blue}"
            }
            lines += "DOTS|${q9(sec)}|$dStr"
        }

        golden(lines, 14, "5dd3868a6b17e9e4db7a1017d837c6b01e443afa35bab0c272f84862f4b7fc19")
    }

    private fun buildSweep2AOperations(): RailwayOperations = RailwayOperations(
        systems = mapOf(
            "trtc" to OperationSystem(
                id = "trtc",
                name = "TRTC",
                lines = listOf(
                    OperationLine(
                        id = "BL",
                        name = "板南線（頂埔–南港展覽館）",
                        color = "#0070BD",
                        stations = listOf(
                            OperationStation("頂埔", 24.960, 121.420, 0.0),
                            OperationStation("臺北車站", 25.047, 121.517, 12.0),
                            OperationStation("南港展覽館", 25.055, 121.617, 22.0),
                        ),
                        segmentRunSec = listOf(900, 720),
                        shape = listOf(Coordinate(24.8, 121.0), Coordinate(25.4, 121.8)),
                    ),
                    OperationLine(
                        id = "RING",
                        name = "環狀線(測試)",
                        color = "#FFDB00",
                        peakHeadwaySec = 300,
                        offpeakHeadwaySec = 600,
                        stations = listOf(
                            OperationStation("A", 25.00, 121.50, 0.0, 20),
                            OperationStation("B", 25.02, 121.50, 2.0, null),
                            OperationStation("C", 25.02, 121.52, 4.5, 30),
                        ),
                        segmentRunSec = listOf(180, null, 240),
                        isLoop = true,
                    ),
                ),
            ),
            "thsr" to OperationSystem(
                id = "thsr",
                name = "THSR",
                lines = listOf(
                    OperationLine(
                        id = "HSR",
                        name = "台灣高鐵",
                        stations = listOf(
                            OperationStation("南港", 25.053, 121.607, 0.0),
                            OperationStation("台北", 25.047, 121.517, 9.2),
                            OperationStation("左營", 22.687, 120.307, 345.0),
                        ),
                        shape = listOf(Coordinate(25.5, 121.6), Coordinate(21.5, 120.2)),
                    ),
                ),
            ),
            "tra" to OperationSystem(
                id = "tra",
                name = "TRA",
                lines = listOf(
                    OperationLine(
                        id = "WL",
                        name = "縱貫線北段（基隆–竹南）",
                        peakHeadwaySec = 600,
                        offpeakHeadwaySec = 900,
                        stations = listOf(
                            OperationStation("基隆", 25.131, 121.738, 0.0),
                            OperationStation("臺北", 25.047, 121.517, 28.3),
                            OperationStation("桃園", 24.989, 121.313, 57.1),
                        ),
                        shape = listOf(Coordinate(25.3, 121.8), Coordinate(24.5, 121.0)),
                    ),
                    OperationLine(
                        id = "PX",
                        name = "平溪線",
                        peakHeadwaySec = 1_800,
                        offpeakHeadwaySec = 3_600,
                        stations = listOf(
                            OperationStation("瑞芳", 25.108, 121.806, 0.0),
                            OperationStation("菁桐", 25.023, 121.723, 15.0),
                        ),
                        shape = listOf(Coordinate(25.2, 121.9), Coordinate(24.9, 121.6)),
                    ),
                ),
            ),
        ),
        timetables = mapOf(
            "trtc" to SystemTimetable(
                system = "trtc",
                lines = mapOf(
                    "BL" to LineTimetable(
                        days = listOf("S", "W", "W", "W", "W", "W", "S"),
                        holiday = "H",
                        sets = mapOf(
                            "W" to listOf(
                                TimetableTrip(
                                    calls = listOf(TimetableTrip.Call(0, 28_800), TimetableTrip.Call(1, 29_760), TimetableTrip.Call(2, 30_540)),
                                    kind = '1',
                                    name = "IC 1",
                                ),
                                TimetableTrip(
                                    calls = listOf(TimetableTrip.Call(2, 86_100), TimetableTrip.Call(1, 87_000), TimetableTrip.Call(0, 88_000)),
                                    kind = '2',
                                    name = "PYO 265",
                                ),
                            ),
                            "S" to listOf(
                                TimetableTrip(listOf(TimetableTrip.Call(0, 29_000), TimetableTrip.Call(1, 30_000), TimetableTrip.Call(2, 30_800))),
                            ),
                            "H" to listOf(
                                TimetableTrip(listOf(TimetableTrip.Call(0, 30_000), TimetableTrip.Call(2, 31_800))),
                            ),
                        ),
                    ),
                ),
            ),
        ),
        schedules = mapOf(
            "thsr" to DailySchedule(
                system = "thsr",
                trains = listOf(
                    DailySchedule.Train(
                        number = "0101",
                        stops = listOf(
                            DailySchedule.Stop("南港", Coordinate(25.053, 121.607), 28_800, 28_800, true),
                            DailySchedule.Stop("台北", Coordinate(25.047, 121.517), 29_280, 29_400, true),
                            DailySchedule.Stop("左營", Coordinate(22.687, 120.307), 35_400, 35_400, true),
                        ),
                    ),
                    DailySchedule.Train(
                        number = "0999",
                        stops = listOf(
                            DailySchedule.Stop("南港", Coordinate(25.053, 121.607), 85_800, 85_800, true),
                            DailySchedule.Stop("台北", Coordinate(25.047, 121.517), 86_280, 86_500, true),
                            DailySchedule.Stop("左營", Coordinate(22.687, 120.307), 92_400, 92_400, true),
                        ),
                    ),
                ),
            ),
        ),
        weekSchedules = mapOf(
            "tra" to WeekTimetable(
                days = listOf("2026-10-18", "2026-10-19", "2026-10-20", "2026-10-21", "2026-10-22", "2026-10-23", "2026-10-24"),
                holiday = "2026-10-10",
                trains = listOf(
                    WeekTimetable.Train(
                        number = "123",
                        kind = "自強",
                        model = "自強(3000障)",
                        dayBits = 255,
                        stops = listOf(
                            WeekTimetable.Stop("基隆", 28_800, 28_800, true),
                            WeekTimetable.Stop("臺北", 30_000, 30_000, false),
                            WeekTimetable.Stop("桃園", 31_400, 31_460, true),
                            WeekTimetable.Stop("新竹", 32_660, 32_660, true),
                        ),
                    ),
                    WeekTimetable.Train(
                        number = "2551",
                        kind = "區間車",
                        model = "EMU800",
                        dayBits = 190,
                        stops = listOf(
                            WeekTimetable.Stop("基隆", 85_800, 85_800, true),
                            WeekTimetable.Stop("臺北", 87_300, 87_420, true),
                            WeekTimetable.Stop("桃園", 89_020, 89_020, true),
                        ),
                    ),
                ),
            ),
        ),
    )

    // endregion

    // region 4. Swift 6.4.4 Golden Sweep 3: TrackClosureImpact (14 real GameWorld scenarios)

    @Test
    fun swiftSweep3TrackClosureImpactMatchesRealGameWorlds() {
        val bytes = Base64.getDecoder().decode(SWIFT_CLOSURE_SCENARIOS_GZ_B64)
        val jsonText = GZIPInputStream(ByteArrayInputStream(bytes)).bufferedReader(Charsets.UTF_8).use { it.readText() }
        val root = (MultiRegionJson.parse(jsonText) as JsonValue.Array).items
        assertEquals(14, root.size)

        fun parseJourney(value: JsonValue): Journey {
            val obj = MultiRegionJsonObject(value)
            val startEdge = TrackEdgeID.edge(obj.long("startEdge").toInt())
            val legs = (obj.value("legs") as JsonValue.Array).items.map { legVal ->
                val l = MultiRegionJsonObject(legVal)
                JourneyLeg(
                    from = l.int("from"),
                    to = l.int("to"),
                    distanceUnits = l.long("distance"),
                    traversalEdges = l.longs("edges").map { TrackEdgeID.edge(it.toInt()) },
                )
            }
            return Journey(startEdge = startEdge, legs = legs)
        }

        val lines = ArrayList<String>()
        for (item in root) {
            val sc = MultiRegionJsonObject(item)
            val name = sc.text("name")
            val queryEdges = sc.longs("queryEdges").map { TrackEdgeID.edge(it.toInt()) }
            val existingEdges = sc.longs("existingEdges").mapTo(HashSet()) { TrackEdgeID.edge(it.toInt()) }
            val closedEdges = sc.longs("closedEdges").mapTo(HashSet()) { TrackEdgeID.edge(it.toInt()) }
            val closingEdges = sc.longs("closingEdges").mapTo(HashSet()) { TrackEdgeID.edge(it.toInt()) }
            val stations = (sc.value("stations") as JsonValue.Array).items.map { stVal ->
                val s = MultiRegionJsonObject(stVal)
                StationInfo(
                    id = StationID(s.long("id")),
                    name = s.text("name"),
                    point = CatalogPlanPoint(s.long("x"), s.long("y")),
                    dailyTrips = s.long("dailyTrips"),
                    waitingPassengers = s.long("waiting"),
                )
            }
            val serviceLines = (sc.value("lines") as JsonValue.Array).items.map { lVal ->
                val l = MultiRegionJsonObject(lVal)
                ServiceLineInfo(
                    id = l.long("id"),
                    name = l.text("name"),
                    stops = l.longs("stops").map(::StationID),
                    isFreight = l.bool("isFreight"),
                    isRing = l.bool("isRing"),
                    patternCount = l.int("patternCount"),
                )
            }
            val transferGroups = (sc.value("transferGroups") as JsonValue.Array).items.map { tgVal ->
                val tg = MultiRegionJsonObject(tgVal)
                TransferGroup(id = tg.long("id"), stations = tg.longs("stations"))
            }
            val keepsPlan = sc.bool("keepsPassengerPlan")
            val plannedFlows = sc.optional("plannedFlows")?.let { arrVal ->
                (arrVal as JsonValue.Array).items.map { fVal ->
                    val f = MultiRegionJsonObject(fVal)
                    PaxLegFlow(
                        line = f.long("line"),
                        direction = if (f.int("dir") == 1) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND,
                        from = f.long("from"),
                        to = f.long("to"),
                        hourly = f.longs("hourly"),
                    )
                }
            }
            val boardings = (sc.value("boardings") as JsonValue.Array).items.associate { bVal ->
                val b = MultiRegionJsonObject(bVal)
                b.long("line") to LineBoardings(
                    yesterday = b.optional("yesterday")?.let(MultiRegionJson::asLong),
                    lastDay = b.optional("lastDay")?.let(MultiRegionJson::asLong),
                )
            }
            val openStretches = (sc.value("openStretches") as JsonValue.Array).items.map { sVal ->
                val s = MultiRegionJsonObject(sVal)
                LineStretch(line = s.long("line"), edge = TrackEdgeID.edge(s.long("edge").toInt()))
            }
            val openPartsObj = (sc.value("openPartsByLinePattern") as JsonValue.Object).members
            val openParts = openPartsObj.mapValues { (_, v) -> (v as JsonValue.Array).items.map(::parseJourney) }
            val closedJourneyObj = (sc.value("closedJourneyByLine") as JsonValue.Object).members
            val closedJourneys = closedJourneyObj.mapValues { (_, v) -> parseJourney(v) }
            val closedPartsObj = (sc.value("closedPartsByLine") as JsonValue.Object).members
            val closedParts = closedPartsObj.mapValues { (_, v) -> (v as JsonValue.Array).items.map(::parseJourney) }

            val oracle = object : RoutingOracle {
                override fun openLineStretches(reopenedEdges: Set<TrackEdgeID>): List<LineStretch> = openStretches
                override fun openLineDrivenParts(lineId: Long, pattern: Int?, reopenedEdges: Set<TrackEdgeID>): List<Journey> {
                    val key = if (pattern == null) "$lineId:base" else "$lineId:p$pattern"
                    return openParts[key].orEmpty()
                }
                override fun closedLineJourney(lineId: Long, newlyClosedEdges: Set<TrackEdgeID>): Journey? =
                    closedJourneys["$lineId"]
                override fun closedLineDrivenParts(lineId: Long, newlyClosedEdges: Set<TrackEdgeID>): List<Journey> =
                    closedParts["$lineId"].orEmpty()
            }

            val world = TrackClosureImpactEngine.World(
                existingEdges = existingEdges,
                closedEdges = closedEdges,
                closingEdges = closingEdges,
                lines = serviceLines,
                stations = stations,
                transferGroups = transferGroups,
                keepsPassengerPlan = keepsPlan,
                plannedPassengerLegFlows = plannedFlows,
                lineBoardings = boardings,
                routing = oracle,
            )
            val impact = TrackClosureImpactEngine.analyze(queryEdges, world)

            val affStr = impact.affectedLines.joinToString(";") { al ->
                val st = when (val s = al.status) {
                    is LineStatus.ReroutedOnOwnTrack -> "R:${s.extraDistanceMetres}"
                    is LineStatus.Detoured -> "D:${s.detourLines.joinToString(",")}:${s.extraHops}:${s.extraDistanceMetres}"
                    LineStatus.Stranded -> "S"
                }
                val brk = al.brokenStopPairs.joinToString(",") { "${it.from.rawValue}-${it.to.rawValue}:${it.fromName}-${it.toName}" }
                "${al.id}|${al.name}|${tf(al.isFreight)}|$st|$brk"
            }
            val crossStr = impact.crossLineImpacts.joinToString(";") {
                "${it.id}|${it.name}|${it.interchangeStations.joinToString(",") { st -> st.rawValue.toString() }}|${tf(it.isStranded)}"
            }
            lines += "IMP|$name|${impact.edges.joinToString(",") { it.number.toString() }}|${impact.severity.rawValue}|${impact.strandedLines.joinToString(",")}|${tf(impact.detourAvailable)}|${impact.suggestedDetourLines.joinToString(",")}|${impact.suggestedDetourLineNames.joinToString(",")}|${impact.detourHopDelta}|${impact.detourDistanceDeltaMetres}|${impact.estimatedDailyPassengers}|${impact.impactedStationPairs}|$affStr|$crossStr"
            for (lang in allLanguages) {
                lines += "IMPTXT|$name|${swiftLangName(lang)}|${impact.severity.badgeText(lang)}|${impact.headline(lang)}|${impact.detourAdvice(lang) ?: "nil"}|${impact.crossLineSummary(lang) ?: "nil"}|${impact.metricsSummary(lang) ?: "nil"}|${impact.summary(lang)}"
            }
        }

        golden(lines, 56, "5d46b29b0161f49986149a7bfde60f86b17aaa44bab75538f27eaa3d2bb3cbc1")
    }

    // endregion

    // region 5. Additional behavioral, boundary & edge-case unit tests

    @Test
    fun manualDriveFrameRateIndependenceAndAssistStop() {
        val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)
        val course = Course(stop = 280.0, scheduled = 40.0)
        val coarse = Drive(train = train, course = course, speed = 15.0, assists = true)
        val fine = Drive(train = train, course = course, speed = 15.0, assists = true)
        coarse.set(Notch.NEUTRAL)
        fine.set(Notch.NEUTRAL)
        repeat(180) {
            coarse.advance(0.2)
            repeat(10) { fine.advance(0.02) }
        }
        assertEquals(coarse.distance, fine.distance, 1e-9)
        assertEquals(coarse.speed, fine.speed, 1e-9)
        assertEquals(coarse.assisted, fine.assisted)
        assertTrue("assist should engage within 200 m", coarse.assisted)
        assertEquals(Outcome.STOPPED, coarse.result?.outcome)
    }

    /** A run made up from [seed] (`ManualDriveStopPlaceTests.run`). */
    private fun seededRun(seed: ULong): Drive {
        val rng = Rng(seed)
        val performances = listOf(
            TrainPerformance.STANDARD, TrainPerformance.METRO, TrainPerformance.EMU3000, TrainPerformance.HIGH_SPEED, TrainPerformance.STEAM,
        )
        val train = ManualDriveEngine.Train.of(performances[rng.int(5)])
        val rail = Rail.entries[rng.int(4)]
        val grades = List(12) { rng.double(-0.03, 0.03) }
        val start = rng.double(50.0, 300.0)
        val end = rng.double(350.0, 600.0)
        val limit = rng.double(8.0, 20.0)
        val stop = rng.double(700.0, 1_500.0)
        val scheduled = rng.double(60.0, 160.0)
        val speed = rng.double(0.0, train.topSpeed * 0.5)
        val assists = rng.int(2) == 1
        val protects = rng.int(2) == 1
        val course = Course(stop = stop, limits = listOf(Limit(start, end, limit)), scheduled = scheduled, grades = grades, rail = rail)
        return Drive(train = train, course = course, speed = speed, assists = assists, protects = protects)
    }

    /** The handle of a driver who looks once a second (`ManualDriveStopPlaceTests.look`). */
    private fun look(d: Drive): Notch {
        val braking = d.train.braking
        if (d.remaining > d.speed * d.speed / (2.0 * braking * 0.5) + d.speed * 2.5) {
            return if (d.speed < d.limit(d.distance) - 2.0) Notch.FULL_POWER else Notch.NEUTRAL
        }
        val needed = d.speed * d.speed / (2.0 * ManualDriveEngine.swiftMax(d.remaining - d.speed * 0.5, 0.5))
        return Notch(-minOf(maxOf(ManualDriveEngine.swiftRoundedUpToInt(needed / braking * 5.0), 1), 7))
    }

    /** A second cut into frames: 120, 60, 30, 20 and 15 a second, one that stalls, and one of no steady rate. */
    private fun secondOfFrames(kind: Int, rng: Rng): List<Double> = when (kind) {
        5 -> listOf(0.25, 0.5, 0.25)
        6 -> (listOf(0.0) + List(9) { rng.double(0.0, 1.0) }.sorted() + 1.0).zipWithNext { a, b -> b - a }
        else -> listOf(120, 60, 30, 20, 15)[kind].let { rate -> List(rate) { 1.0 / rate } }
    }

    /** Decision 2383: the table of stands is the Swift test's own, so the two platforms stop at the same place, bit for bit. */
    @Test
    fun manualDriveStandsAtTheSamePlaceAtAnyFrameRateAndAsSwift() {
        val source = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationTests/ManualDriveStopPlaceTests.swift").readText()
        val table = source.substringAfter("private static let stands = \"\"\"\n").substringBefore("\n    \"\"\"").lines().map { it.trim() }
        assertEquals(16, table.size)
        val lines = (1..16).map { seed ->
            val ended = (0 until 7).map { kind ->
                val d = seededRun(seed.toULong())
                val rng = Rng(seed.toULong())
                var seconds = 0
                while (!d.isOver && seconds < 600) {
                    d.set(look(d))
                    for (frame in secondOfFrames(kind, rng)) d.advance(frame)
                    seconds += 1
                }
                val result = checkNotNull(d.result) { "seed $seed, frames $kind" }
                "$seed|${swiftOutcomeName(result.outcome)}|${h(result.offset)}|${h(result.lateness)}|${d.slips}|${result.total}"
            }
            assertEquals("seed $seed", 1, ended.toSet().size)
            ended.first()
        }
        assertEquals(table, lines)
    }

    @Test
    fun manualDriveKeepsWhatAFrameLeavesOfAStep() {
        val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)
        // A frame of 0.2 s left a scrap of a step, and the predicted stand went.
        for (frame in listOf(0.1, 0.2, 0.25, 0.3, 0.5, 5.0)) {
            val d = Drive(train = train, course = Course(stop = 180.0, scheduled = 60.0), speed = 14.0)
            d.set(Notch(-2))
            repeat(100) { d.advance(ManualDriveEngine.STEP_SECONDS) }
            d.advance(frame)
            assertTrue("$frame: ${d.net}", d.net < -0.1)
            assertNotNull("$frame", d.predictedStopOffsetMetres)
        }
        val d = Drive(train = train, course = Course(stop = 1_000.0, scheduled = 60.0), speed = 10.0)
        d.advance(0.015)
        assertEquals(0.0, d.distance, 0.0)
        assertEquals(0.015, d.pendingSeconds, 1e-12)
        d.advance(0.015)
        assertEquals(0.02, d.elapsed, 0.0)
        assertEquals(0.01, d.pendingSeconds, 1e-12)
        for (seconds in listOf(0.0, -1.0, Double.NEGATIVE_INFINITY, Double.NaN)) d.advance(seconds)
        assertEquals(0.02, d.elapsed, 0.0)
        assertEquals(0.01, d.pendingSeconds, 1e-12)
        d.advance(Double.POSITIVE_INFINITY)
        assertEquals(5.02, d.elapsed, 1e-9)
    }

    @Test
    fun manualDriveStopAheadShowsWhileTheRailsBrakeStillStopsShortOfThePoint() {
        for (performance in listOf(TrainPerformance.STANDARD, TrainPerformance.METRO, TrainPerformance.HIGH_SPEED)) {
            val train = ManualDriveEngine.Train.of(performance)
            for (rail in Rail.entries) {
                for (grade in listOf(0.02, 0.0, -0.02, -0.035)) {
                    val course = Course(stop = 30_000.0, scheduled = 1e5, grades = listOf(grade, grade), rail = rail)
                    val d = Drive(train = train, course = course, speed = train.topSpeed, distance = 5_000.0)
                    d.set(Notch.FULL_POWER)
                    while (!d.isStopAhead && !d.isOver && d.speed > 0.0) d.advance(0.1)
                    d.set(Notch(if (rail == Rail.SNOW) -4 else -5))
                    while (d.speed > 0.0 && !d.isOver) d.advance(0.1)
                    assertTrue("${performance.topSpeed} km/h, $rail, $grade: ${d.remaining}", d.remaining > 0.0)
                }
            }
        }
    }

    @Test
    fun manualDriveStandsAtItsStopWithASignalBehindIt() {
        val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)
        fun outcome(signal: Double): Outcome? {
            val d = Drive(train = train, course = Course(stop = 1_000.0, scheduled = 60.0), protects = true, distance = 999.8)
            d.setSignal(signal)
            d.set(Notch(-3))
            d.advance(1.0)
            return d.result?.outcome
        }
        assertEquals(Outcome.STOPPED, outcome(990.0))
        assertNull("at the head it still holds", outcome(999.8))
        assertNull(outcome(999.9))
        assertEquals(Outcome.STOPPED, outcome(1_000.0))
    }

    @Test
    fun manualDriveTooFastForAssistAndAtspProtectionToggle() {
        val train = ManualDriveEngine.Train.of(TrainPerformance.STANDARD)
        val course = Course(stop = 100.0, scheduled = 20.0)
        val d = Drive(train = train, course = course, speed = 25.0, assists = true, protects = true)
        assertTrue(d.reading.isTooFastForAssist)
        d.advance(0.1)
        assertTrue(d.isProtecting)
        d.setProtection(false)
        assertFalse(d.isProtecting)
        assertNull(d.protection)
        assertTrue("historical protected flag stays true", d.protected)
    }

    @Test
    fun manualDriveSettlementNoAccountsAndUncappedVsCapped() {
        val rec1 = DrivingRecord(runs = 1, arrivals = 1, best = 0, earned = Money.ZERO, last = 100, assisted = 1)
        val s1 = DrivenRunSettlement(
            marks = DrivenRun.Marks(45, 28, 20),
            riders = 80,
            bonus = Money.ZERO,
            keepsAccounts = false,
            isBest = false,
            isCapped = false,
            record = rec1,
        )
        assertEquals("Run 1 by hand", ManualDriveEngine.settlementText(s1, stopped = true, language = AdvisorLanguage.ENGLISH))
        assertEquals("手動駕駛第 1 趟", ManualDriveEngine.settlementText(s1, stopped = true, language = AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("手動運転 1回目", ManualDriveEngine.settlementText(s1, stopped = true, language = AdvisorLanguage.JAPANESE))
        assertNull(ManualDriveEngine.settlementText(s1, stopped = false, language = AdvisorLanguage.ENGLISH))

        val rec2 = DrivingRecord(runs = 3, arrivals = 3, best = 96, earned = Money(120_000), last = 200, assisted = 0)
        val s2 = DrivenRunSettlement(
            marks = DrivenRun.Marks(50, 30, 16),
            riders = 1_234,
            bonus = Money(95_000),
            keepsAccounts = true,
            isBest = true,
            isCapped = false,
            record = rec2,
        )
        assertEquals(
            "Earned the company NT$ 950 · 1,234 aboard · new best",
            ManualDriveEngine.settlementText(s2, stopped = true, language = AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "替公司多賺 NT$ 950 · 車上 1,234 人 · 新紀錄",
            ManualDriveEngine.settlementText(s2, stopped = true, language = AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "会社にNT$ 950の収益 · 乗客1,234人 · 新記録",
            ManualDriveEngine.settlementText(s2, stopped = true, language = AdvisorLanguage.JAPANESE),
        )
    }

    @Test
    fun realTrainMotionEdgesAndQuirksMatchSwift() {
        assertNull(RealLineShape.of(emptyList()))
        assertNull(RealLineShape.of(listOf(Coordinate(25.0, 121.5))))
        assertNull(RealTrainRun.of(listOf(RealTrainRun.Stop(0.0, 0, 10))))
        assertTrue(RealTrainTraffic.isShown(0.6))
        assertFalse(RealTrainTraffic.isShown(0.5999))
        assertEquals(200, RealTrainMotionEngine.MOST_DRAWN)
        assertEquals(0.6, RealTrainMotionEngine.LOOK.sizeShare, 0.0)

        // Swift quirk parity: Runs.name(ofKey:) falls back to Int(key) when keys does not contain key
        val r0 = checkNotNull(RealTrainRun.of(listOf(RealTrainRun.Stop(0.0, 100, 100), RealTrainRun.Stop(5.0, 200, 200))))
        val runs = RealTrainTraffic.Runs.keyedNamed(listOf(Triple("E0", r0, "PYO 265")))
        assertEquals("PYO 265", runs.name("E0"))
        assertEquals("PYO 265", runs.name("0"))

        // Swift quirk parity: headwayRun terminal station dwells at both start [0,25] and end [T, T+25]
        val hLine = OperationLine(
            id = "H",
            name = "H",
            peakHeadwaySec = 600,
            stations = listOf(OperationStation("A", 25.0, 121.5, 0.0), OperationStation("B", 25.0, 121.6, 10.0)),
            segmentRunSec = listOf(300),
        )
        val round = checkNotNull(RealTrainTraffic.headwayRun(hLine, "trtc", listOf(0.0, 10.0), null))
        assertEquals(3, round.stops.size)
        assertEquals(25, round.stops[0].departure - round.stops[0].arrival)
        assertEquals(25, round.stops[2].departure - round.stops[2].arrival)

        // Headway realServiceText formatting and 4-line cap
        val ops = buildSweep2AOperations()
        val headwayText = RealTrainMotionEngine.realServiceText(
            operations = ops,
            matchedStations = listOf(RealStationRef("A", "mrt")),
            nowSeconds = 3L * 86_400L + 29_000L,
            isHolidayOnDay = { false },
            language = AdvisorLanguage.TRADITIONAL_CHINESE,
        )
        assertEquals(listOf("環狀線：約每 5 分一班"), headwayText)
    }

    @Test
    fun trackClosureImpactPriority2Priority4AndSelfLoopText() {
        val e1 = TrackEdgeID.edge(1)
        val e12 = TrackEdgeID.edge(12)
        val e2 = TrackEdgeID.edge(2)
        val e3 = TrackEdgeID.edge(3)
        val s1 = StationID(1)
        val s2 = StationID(2)
        val s3 = StationID(3)
        val ringLine = ServiceLineInfo(id = 1L, name = "Loop", stops = listOf(s1, s2, s3), isRing = true)
        val stations = listOf(
            StationInfo(s1, "S1", CatalogPlanPoint(0, 0), dailyTrips = 0L, waitingPassengers = 42L),
            StationInfo(s2, "S2", CatalogPlanPoint(64_000, 0), dailyTrips = 0L, waitingPassengers = 18L),
            StationInfo(s3, "S3", CatalogPlanPoint(32_000, 64_000), dailyTrips = 0L, waitingPassengers = 15L),
        )
        val openJourney = Journey(
            startEdge = e1,
            legs = listOf(
                JourneyLeg(0, 1, 64_000L, listOf(e12, e2)),
                JourneyLeg(1, 2, 64_000L, listOf(e3)),
                JourneyLeg(2, 0, 64_000L, listOf(e1)),
            ),
        )
        val surviving = Journey(
            startEdge = e2,
            legs = listOf(
                JourneyLeg(1, 2, 64_000L, listOf(e3)),
                JourneyLeg(2, 0, 64_000L, listOf(e1)),
            ),
        )
        val oracle = object : RoutingOracle {
            override fun openLineStretches(reopenedEdges: Set<TrackEdgeID>) =
                listOf(LineStretch(1L, e1), LineStretch(1L, e12), LineStretch(1L, e2), LineStretch(1L, e3))
            override fun openLineDrivenParts(lineId: Long, pattern: Int?, reopenedEdges: Set<TrackEdgeID>) =
                if (pattern == null) listOf(openJourney) else emptyList()
            override fun closedLineJourney(lineId: Long, newlyClosedEdges: Set<TrackEdgeID>): Journey? = null
            override fun closedLineDrivenParts(lineId: Long, newlyClosedEdges: Set<TrackEdgeID>) = listOf(surviving)
        }

        // Priority 2: recorded line boardings (closing e12 breaks only leg 0->1; ring stays 1 component -> 1/3 share = 1,000)
        val worldP2 = TrackClosureImpactEngine.World(
            existingEdges = setOf(e1, e12, e2, e3),
            lines = listOf(ringLine),
            stations = stations,
            lineBoardings = mapOf(1L to LineBoardings(yesterday = 3_000L)),
            routing = oracle,
        )
        val impactP2 = TrackClosureImpactEngine.analyze(e12, worldP2)
        assertEquals(Severity.MODERATE, impactP2.severity)
        assertTrue(impactP2.detourAvailable)
        assertTrue(impactP2.suggestedDetourLines.isEmpty())
        assertEquals(1_000L, impactP2.estimatedDailyPassengers)
        assertEquals("Loop interrupted; passengers can loop the other way.", impactP2.headline(AdvisorLanguage.ENGLISH))
        assertEquals("Loop 區間受阻，旅客可改搭反方向環線繞行。", impactP2.headline(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("Loopが不通になりますが、逆回りの環状ルートで迂回できます。", impactP2.headline(AdvisorLanguage.JAPANESE))
        assertEquals("Alternate loop detour (+1 stop, +1 km).", impactP2.detourAdvice(AdvisorLanguage.ENGLISH))
        assertEquals("改搭另一方向繞行（多 1 站、+1 公里）。", impactP2.detourAdvice(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("別方向の迂回ルート（+1駅・+1 km）", impactP2.detourAdvice(AdvisorLanguage.JAPANESE))

        // Priority 4: waiting passengers fallback when plan, boardings, and dailyTrips are all 0
        val worldP4 = worldP2.copy(lineBoardings = emptyMap())
        val impactP4 = TrackClosureImpactEngine.analyze(e12, worldP4)
        assertEquals(75L, impactP4.estimatedDailyPassengers)

        // Priority 1 ring wrap-around quirk parity: closing e1 touches wrap-around leg (2->0), marking even (0->1) flow as crossing
        val wrapFlow = PaxLegFlow(line = 1L, direction = PaxJourneyDirection.OUTBOUND, from = 1L, to = 2L, hourly = List(24) { 10L })
        val worldRingWrap = worldP4.copy(keepsPassengerPlan = true, plannedPassengerLegFlows = listOf(wrapFlow))
        val impactWrap = TrackClosureImpactEngine.analyze(e1, worldRingWrap)
        assertEquals(240L, impactWrap.estimatedDailyPassengers)

        // Severity ordering & clear impact
        assertTrue(Severity.LOW < Severity.MODERATE)
        assertTrue(Severity.MODERATE < Severity.HIGH)
        val clear = Impact.clear(emptyList())
        assertNull(clear.detourAdvice(AdvisorLanguage.ENGLISH))
        assertNull(clear.crossLineSummary(AdvisorLanguage.ENGLISH))
        assertNull(clear.metricsSummary(AdvisorLanguage.ENGLISH))
    }

    // endregion

    companion object {
        /**
         * Gzipped + Base64-encoded JSON of 14 real Swift 6.4.4 `GameWorld` closure
         * scenarios exported directly from unmodified `Sources/GameCore/` +
         * `Sources/GamePresentation/TrackClosureImpact.swift`.
         */
        private val SWIFT_CLOSURE_SCENARIOS_GZ_B64: String = listOf(
            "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",
        ).joinToString("")
    }
}
