package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.Follow
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Pose
import io.github.a91453.railwaygame.Map3DFollowEngine.Space
import io.github.a91453.railwaygame.Map3DFollowEngine.View
import io.github.a91453.railwaygame.Map3DFollowEngine.Viewport
import io.github.a91453.railwaygame.Map3DFollowEngine.WindowSide
import io.github.a91453.railwaygame.Map3DStreamingEngine.Grid
import io.github.a91453.railwaygame.Map3DStreamingEngine.Key
import io.github.a91453.railwaygame.Map3DStreamingEngine.MemoryPressure
import io.github.a91453.railwaygame.Map3DStreamingEngine.Vec2
import io.github.a91453.railwaygame.Map3DStreamingEngine.Window
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine as Inspection
import io.github.a91453.railwaygame.Map3DFollowEngine as Rules
import io.github.a91453.railwaygame.Map3DStreamingEngine as Streaming

/**
 * Decision 2213: [Map3DFollowEngine], [Map3DStreamingEngine] and
 * [Map3DBuildingInspectionEngine] against `Map3DFollow.swift`,
 * `Map3DStreaming.swift` and `Map3DBuildingInspection.swift`.
 *
 * Each golden sweep's lines were written by the unmodified Swift sources (Swift
 * 6.4.4) from the same numbers this test makes, every `Float` by its bits, and
 * are held here by their count and SHA-256. To see which line moved, run with
 * the environment's `GOLDEN_2213_OUT` naming a folder: each sweep's lines are
 * written there.
 *
 * Apple's `tanf`, `atanf`, `atan2f`, `tanhf` and `powf` are at times one step off
 * the nearest `Float`, which `StrictMath` gives. The lines of the three sweeps
 * where that shows are named ([APART_MATH], [APART_FOLLOW], [APART_FLIGHT]) and
 * left out of the exact lock; all lines, those too, are held by a second one to
 * a thousandth (a metre from ten metres on).
 *
 * Decision 2421's lines (`math`, `follow`, `cant`) were written by the Swift
 * sources on Linux with those functions rounded to the nearest `Float`: every
 * line then is this engine's to the bit, the named ones too.
 */
class FollowStreamingInspectionEnginesTest {
    // region What the sweeps are made of

    /** SplitMix64, and the numbers the Swift generator draws from it in the same order. */
    private class Mix(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun i(bound: Int): Int = (next() % bound.toULong()).toInt()

        fun f(low: Float, high: Float): Float = low + (high - low) * ((next() shr 40).toDouble() / 16_777_216.0).toFloat()

        fun b(): Boolean = next() shr 63 == 1uL
    }

    /** Whether [h] writes a number to a thousandth, or to one from ten on, in place of its bits. */
    private var isCoarse = false

    private fun h(x: Float?): String = when {
        x == null -> "nil"
        !isCoarse -> x.toRawBits().toUInt().toString(16)
        !x.isFinite() -> "odd"
        abs(x) < 10f -> "${DisplayTextEngine.swiftRoundedToLong(x.toDouble() * 1_000.0)}"
        else -> "${DisplayTextEngine.swiftRoundedToLong(x.toDouble())}m"
    }

    private fun h(x: Double?): String = x?.toRawBits()?.toULong()?.toString(16) ?: "nil"

    private fun h(p: Point?): String = if (p == null) "nil" else "${h(p.x)},${h(p.y)},${h(p.z)}"

    private fun h(c: Camera): String =
        "${h(c.target)}|${h(c.distance)}|${h(c.heading)}|${h(c.pitch)}|${h(c.lens)}|${h(c.roll)}|${h(c.skyReach)}"

    private fun h(r: WorldRegion?): String = if (r == null) "nil" else "${h(r.minX)},${h(r.minY)},${h(r.maxX)},${h(r.maxY)}"

    private fun fnv(text: String): String {
        var x = 0xcbf2_9ce4_8422_2325uL
        for (b in text.encodeToByteArray()) x = (x xor b.toUByte().toULong()) * 0x100_0000_01b3uL
        return x.toString(16)
    }

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") {
            (it.toInt() and 0xFF).toString(16).padStart(2, '0')
        }

    private fun assertGolden(name: String, lines: List<String>, count: Int, sha: String, all: List<String> = lines) {
        System.getenv("GOLDEN_2213_OUT")?.let { File(it, "$name.txt").writeText(all.joinToString("\n")) }
        assertEquals("$name's lines", count, lines.size)
        assertEquals("$name moved from Swift's", sha, sha256(lines.joinToString("\n")))
    }

    /** The same, with the [block]s of lines [apart] out of the exact lock, and every line in the [coarse] one. */
    private fun assertGolden(name: String, sweep: () -> List<String>, count: Int, exact: String, coarse: String, apart: String, block: Int) {
        val blocks = apart.split(" ").map { it.toInt() }.toSet()
        val lines = sweep()
        assertGolden(name, lines.filterIndexed { i, _ -> i / block !in blocks }, count, exact, lines)
        isCoarse = true
        assertGolden("$name-coarse", sweep(), lines.size, coarse)
    }

    private val languages = listOf(DisplayLanguage.ENGLISH, DisplayLanguage.TRADITIONAL_CHINESE, DisplayLanguage.JAPANESE)
    private val ports = listOf(Viewport(390f, 844f), Viewport(844f, 390f), Viewport(1_024f, 768f), Viewport(0f, 0f))

    private fun point(r: Mix, s: Float): Point {
        val x = r.f(-s, s)
        val y = r.f(0f, 90f)
        return Point(x, y, r.f(-s, s))
    }

    /** A level direction made without a sine, so both sides start from the same bits. */
    private fun direction(a: Float): Point {
        val t = a / 3.2f
        val x = if (t < 0f) -(1f - abs(1f + 2f * t)) else 1f - abs(1f - 2f * t)
        return checkNotNull(Point(x, 0f, 1f - 2f * abs(t)).normalized)
    }

    private fun pose(r: Mix): Pose {
        val a = r.f(-3.2f, 3.2f)
        val slope = r.f(-0.05f, 0.05f)
        val nose = point(r, 3_000f)
        val rail = nose + Point(0f, slope, 0f)
        var p = Pose(forward = direction(a), nose = nose, rail = rail)
        if (r.b()) {
            val middle = rail - p.forward * r.f(5f, 200f)
            p = p.copy(middle = middle, length = r.f(5f, 400f))
        }
        if (r.b()) p = p.copy(ground = nose.y + r.f(-5f, 8f))
        p = p.copy(inTunnel = r.i(4) == 0)
        if (r.i(4) == 0) p = p.copy(eyeHeight = r.f(1f, 5f))
        if (r.i(4) == 0) p = p.copy(bodyHeight = r.f(2f, 12f))
        if (r.i(4) == 0) {
            val across = r.f(1f, 4f)
            val height = r.f(1f, 5f)
            val down = r.f(0f, 0.2f)
            p = p.copy(window = Pose.Window(across, height, down, r.f(-9f, 9f)))
        }
        if (r.i(4) == 0) p = p.copy(cabLookDown = r.f(0f, 0.3f))
        p = p.copy(speed = if (r.i(5) == 0) 0f else r.f(0f, 95f))
        if (r.b()) p = p.copy(curvature = r.f(-0.01f, 0.01f))
        p = p.copy(tightFollow = r.i(5) == 0)
        if (r.i(4) == 0) p = p.copy(lookDown = r.f(0f, 0.5f))
        if (r.i(4) == 0) p = p.copy(skyReach = r.f(0f, 9_000f))
        if (r.b()) p = p.copy(maxSpeed = r.f(10f, 90f))
        if (r.i(8) == 0) {
            val offset = point(r, 60f)
            val heading = r.f(-3f, 3f)
            val down = r.f(-0.2f, 0.6f)
            val lens = r.f(0.4f, 1.4f)
            p = p.copy(rig = Pose.Rig(nose, offset, heading, down, lens, r.b()))
        }
        return p
    }

    private fun camera(r: Mix): Camera {
        val target = point(r, 3_000f)
        val distance = r.f(30f, 13_000f)
        val heading = r.f(-4f, 4f)
        var c = Camera.of(target, distance, heading, ports[r.i(3)])
        if (r.b()) c = c.copy(pitch = r.f(0f, 1.6f))
        if (r.b()) c = c.copy(lens = r.f(0.3f, 1.6f))
        if (r.b()) c = c.copy(roll = r.f(-0.04f, 0.04f))
        if (r.b()) c = c.copy(skyReach = r.f(0f, 5_000f))
        if (r.i(4) == 0) c = c.copy(lean = r.f(0f, 1.5f))
        return c
    }

    private val viewOrder = listOf(View.BACK, View.ABOVE_BACK, View.CAB, View.WINDOW, View.SIDE, View.STATION)

    private fun follow(r: Mix): Follow {
        val v = viewOrder[r.i(6)]
        var f = when (r.i(8)) {
            0 -> Follow.bus(Rules.BusID(3L, 1), v)
            1 -> Follow.realTrain(Rules.RealTrainID("s", "l", "p"), v)
            2 -> Follow.cabin(Rules.CabinID(1L, 2), v)
            3 -> Follow.ferry(Rules.FerryBoatID(1L, 2), v)
            4 -> Follow.aircraft(Rules.FlightID(1, 2L, landing = true, index = 0), v, r.f(5f, 90f))
            else -> Follow.train(TrainID(7L), v)
        }
        if (r.b()) f = f.with(windowSide = WindowSide.RIGHT)
        f = f.with(lowCab = r.b())
        if (r.b()) {
            val eye = point(r, 3_000f)
            f = f.with(lookout = Rules.Lookout(StationID(2L), eye, r.b()))
        }
        if (r.b()) f = f.zoomed(r.f(0.2f, 4f))
        if (r.i(4) == 0) f = f.with(lookScale = r.f(0.3f, 3f))
        return f
    }

    // endregion

    // region Locks and guards

    private val sources = listOf(
        "Map3DFollow" to "6a94e92a5116cec96f2656b07247d1d93a8f03a96a919fb950238a67a35cc85b",
        "Map3DStreaming" to "6c0713173d4b9676fc626982bdc2d18fb92a73857356a1dedb38e0145e56c795",
        "Map3DBuildingInspection" to "6824718a7176932526122080f43ec7160e157336221f7ce847fdaa63322171d2",
    )

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val bare = mapOf(
            "Map3DFollow" to "66b7406b2c3c555444dd8f87ba8a968b569f3dd3d950c9a24bfb1a0f2bad24e3",
            "Map3DStreaming" to "7ea944742b401f3df305890ad11e3b1e5d9c1e82e920e8792c6ac6c5f0757283",
            "Map3DBuildingInspection" to "9fc55c8963078e36cb4d936846b6a1ddd1c3931b13bf0ad9c8a68ec85d9ff1df",
            "Map3DBuildingWireframe" to "86a763b966b3fb9a3673f0637b962873d10a7b0ae923540876209c782fcca347",
        )
        for ((name, sha) in sources) {
            assertEquals("$name.swift changed: port the change, then its lock", sha, sha256(swift(name)))
        }
        for ((name, sha) in bare) {
            val code = swift(name).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$name.swift's code changed: port the change, then its lock", sha, sha256(code))
        }
    }

    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name.swift").readText()

    @Test
    fun streamingConstantsMatchSwift() {
        val text = swift("Map3DStreaming")
        fun constant(name: String): Double {
            val found = checkNotNull(Regex("""static let $name(?:: \w+)? = ([\d_.]+)\n""").find(text)) { name }
            return found.groupValues[1].replace("_", "").toDouble()
        }
        val expected = mapOf(
            "around" to Streaming.AROUND.toDouble(),
            "aheadWidth" to Streaming.AHEAD_WIDTH.toDouble(),
            "slack" to Streaming.SLACK.toDouble(),
            "still" to Streaming.STILL.toDouble(),
            "blockSide" to Streaming.BLOCK_SIDE.toDouble(),
            "apron" to Streaming.APRON,
            "stationRadius" to Streaming.STATION_RADIUS.toDouble(),
            "stationReady" to Streaming.STATION_READY.toDouble(),
            "relief" to Streaming.RELIEF.toDouble(),
            "fastest" to Streaming.FASTEST.toDouble(),
            "interval" to Streaming.INTERVAL,
            "builders" to Streaming.BUILDERS.toDouble(),
            "emergencyBuilders" to Streaming.EMERGENCY_BUILDERS.toDouble(),
            "hurry" to Streaming.HURRY.toDouble(),
            "emergencyDistance" to Streaming.EMERGENCY_DISTANCE.toDouble(),
            "urgentBlockSide" to Streaming.URGENT_BLOCK_SIDE.toDouble(),
            "emergencyCoarseDistance" to Streaming.EMERGENCY_COARSE_DISTANCE.toDouble(),
            "urgentSpeed" to Streaming.URGENT_SPEED.toDouble(),
            "rearKeepOnMemoryShed" to Streaming.REAR_KEEP_ON_MEMORY_SHED.toDouble(),
            "smoothing" to Streaming.Motion.SMOOTHING,
            "jump" to Streaming.Motion.JUMP.toDouble(),
        )
        for ((name, value) in expected) assertEquals(name, constant(name), value, 0.0)
        val scene = swift("Map3DScene")
        assertTrue("static let chunkSize: Float = 512" in scene && "static let detailRadius: Float = 2_000" in scene)
        assertTrue("static let reach: Double = 6_000" in scene)
        assertEquals(6_000f, Streaming.AHEAD, 0f)
        assertEquals(1_000uL shl 20, MemoryPressure.DEFAULT_WARNING)
        assertEquals(500uL shl 20, MemoryPressure.DEFAULT_CRITICAL)
        assertEquals(400uL shl 20, MemoryPressure.LEAST_WARNING)
        assertEquals(250uL shl 20, MemoryPressure.LEAST_CRITICAL)
    }

    @Test
    fun enginesAreOneObjectEachAndUseNoDriftingApi() {
        val drifting = Regex("""\b(BreakIterator|SimpleDateFormat|Collator)\b|java\.time|java\.util\.Locale|String\.format|kotlin\.random""")
        val topLevel = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:\w+\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        // Math's own sines may differ between devices; StrictMath's do not.
        val inexact = Regex("""(?<!Strict)\bMath\.(sin|cos|tan|atan|atan2|asin|exp|log|pow|tanh|hypot)\b|kotlin\.math\.(sin|cos|tan|atan|exp|ln|log|pow|hypot)""")
        for (name in listOf("Map3DFollowEngine", "Map3DStreamingEngine", "Map3DBuildingInspectionEngine")) {
            val code = StringsAndWiringTestSources.source("$name.kt")
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            assertNull(name, drifting.find(code)?.value)
            assertNull(name, inexact.find(code)?.value)
            assertEquals(listOf(name), topLevel.findAll(code).map { it.groupValues[1] }.toList())
        }
    }

    // endregion

    // region Golden sweeps

    @Test
    fun goldenFollowNumbersAndText() {
        assertGolden("math", ::followNumbersAndText, 1_449, "e60d10dcad3769596a602ba91f9bce78c53be98f1ef39e4e75854611d69f9861", "350931edf7e4e1b18b44cce5b2ffa719c36c109494a859b4d9604343e5a40479", APART_MATH, 1)
    }

    private fun followNumbersAndText(): List<String> {
        val out = ArrayList<String>()
        out += listOf(
            Rules.METRES_PER_POINT, Rules.HEADING_SHARE_A_FRAME, Rules.CAB_LOOK_DOWN, Rules.CAB_LENS, Rules.CAB_EYE_HEIGHT,
            Rules.CAB_LEAD, Rules.LOW_CAB_EYE_HEIGHT, Rules.WINDOW_EYE_HEIGHT, Rules.WINDOW_EYE_ACROSS, Rules.WINDOW_LOOK_DOWN,
            Rules.SIDE_ACROSS, Rules.SIDE_BACK, Rules.SIDE_UP, Rules.SIDE_TRAIN_LENGTH, Rules.WATCH_LENS, Rules.SIDE_AWAY,
            Rules.SIDE_BEARING, Rules.STATION_EYE_HEIGHT, Rules.STATION_EYE_ACROSS,
        ).joinToString(",") { h(it) }
        out += listOf(
            Rules.SPEED_FEEL_START, Rules.SPEED_FEEL_FULL, Rules.SPEED_FEEL_BEHIND, Rules.SPEED_FEEL_SIDE, Rules.LEAD_MIN_SPEED,
            Rules.LEAD_FULL_SPEED, Rules.MAX_LEAD_DISTANCE, Rules.LEAD_VIEWPORT_SHARE, Rules.LEAD_CURVE_START, Rules.LEAD_CURVE_END,
            Rules.MAX_CURVE_LEAN, Rules.CURVE_LEAN_MIN_SPEED, Rules.CURVE_LEAN_FULL_SPEED, Rules.CURVE_LEAN_REFERENCE_ACCEL,
            Rules.CURVE_LEAN_TIME_CONSTANT, Rules.FOLLOW_LENS, Rules.AHEAD_SHARE, Rules.MOST_AHEAD_TILT, Rules.CORRIDOR_HALF_WIDTH,
            Rules.CORRIDOR_ROOF_CLEARANCE, Rules.CORRIDOR_TOP, Rules.CORRIDOR_AIM_AHEAD, Rules.ENCLOSURE_APPROACH,
            Rules.ENCLOSURE_LEAD_SECONDS, Rules.ENCLOSURE_HOLD, Rules.ENCLOSURE_RELEASE, Rules.ENCLOSURE_RELEASE_SECONDS,
            Rules.ENCLOSURE_ACROSS, Rules.ENCLOSURE_SPREAD, Rules.ENCLOSURE_RISE, Rules.ENCLOSURE_SECONDS,
        ).joinToString(",") { h(it) }
        out += viewOrder.joinToString(",") { h(it.tilt) }
        val r = Mix(1uL)
        for (v in viewOrder) {
            out += "${v.rawValue} ${Rules.cabinView(v).rawValue} ${Rules.ferryView(v).rawValue} " +
                "${Rules.aircraftView(v).rawValue} ${Rules.clearsNearTrees(v)}"
        }
        fun names(views: List<View>): String = views.joinToString(", ", "[", "]") { "\"${it.rawValue}\"" }
        out += "${names(Rules.REAL_TRAIN_VIEWS)} ${names(Rules.CABIN_VIEWS)} ${names(Rules.FERRY_VIEWS)} " +
            "${names(Rules.AIRCRAFT_VIEWS)} ${Rules.clearsNearTrees(null)} ${WindowSide.STORAGE_KEY}"
        for (l in languages) {
            for (v in viewOrder) out += "${v.text(l)}|${v.hint(l)}|${v.ferryText(l)}|${v.ferryHint(l)}"
            for (w in WindowSide.entries) out += "${w.rawValue} ${w.other.rawValue} ${w.text(l)}|${w.hint(l)}|${w.switchText(l)}"
            out += Rules.stationTooFarText(l)
        }
        for (x in listOf(null, 0.0, 11_999.0, 12_000.0, 12_000.5, Double.NaN)) out += "${Rules.stationViewIsOffered(x)}"
        for (x in listOf(-5L, 0L, 31L, 32L, 7_680L, 1_000_000L)) out += "${Rules.stationLingerMetres(x)}"
        val odd = listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, -0f, 0f, 1e-30f, -3f)
        for (k in 0 until 1_500) {
            fun v(low: Float, high: Float): Float {
                val x = r.f(low, high)
                return if (k < 200 && r.i(5) == 0) odd[r.i(7)] else x
            }
            val a = v(0f, 100f)
            val b = v(-4f, 4f)
            val c = v(50f, 2_000f)
            val d = v(0f, 1.6f)
            val e = v(-0.02f, 0.02f)
            val g = v(0.5f, 3f)
            val p = ports[r.i(4)]
            val elapsed = v(-0.05f, 0.4f).toDouble()
            val fastest = v(5f, 95f)
            val y = r.b()
            val m = r.b()
            out += listOf(
                Rules.speedFeel(a, g), Rules.widened(d, g), Rules.leadingHeadroom(a, b, c, d, p), Rules.targetCurveLean(e, a),
                Rules.smoothedCurveLean(b / 100f, e, elapsed, m, k % 9 == 0), Rules.headingShare(elapsed), Rules.distance(c),
                Rules.aircraftScale(a), Rules.sideScale(c, p), Rules.cabLens(a, if (y) fastest else null, p, k % 11 == 0),
                Camera.tilt(c), Camera.turnFromNorth(b * 3f),
            ).joinToString(",") { if (it.isNaN()) "nan" else h(it) }
        }
        return out
    }

    @Test
    fun goldenFollowingCamera() {
        assertGolden("follow", ::followingCamera, 3_666, "b61de2c7cf3ee879ff2e6371030e558762236912ef58eba4e1d87b3d83f072f3", "808b1b258a0cb24691ac8ceb58e6fb59d068f93597e8d69676d4c3220d8e6e16", APART_FOLLOW, 6)
    }

    private fun followingCamera(): List<String> {
        val out = ArrayList<String>()
        val r = Mix(2uL)
        repeat(700) {
            val f = follow(r)
            var c = camera(r)
            var p = pose(r)
            out += "${f.view.rawValue} ${f.guardsTunnels} ${f.standsLow} ${f.isOnRails} ${f.wantsMarkerPosts(false)} ${h(f.scale)}"
            for (s in 0 until 4) {
                val elapsed = r.f(0f, 0.1f).toDouble()
                val once = s == 0 && r.b()
                val reduce = r.i(6) == 0
                val lensSpeed = if (r.i(3) == 0) r.f(0f, 95f) else null
                c = f.camera(p, c, elapsed, once, reduce, lensSpeed)
                val g = f.guarded(c, p, r.f(-0.2f, 1.3f))
                out += "${h(c)} ${h(c.eye)} ${h(g)} ${h(Rules.corridorPoint(c.eye, p))}"
                val run = p.forward * p.speed * elapsed.toFloat()
                p = p.copy(nose = p.nose + run, rail = p.rail + run)
            }
            out += c.viewProjection.columns.joinToString(",") { h(it) }
        }
        return out
    }

    /** Decision 2421: half the track's lean in the cab and out of the windows. */
    @Test
    fun goldenCantViews() {
        assertGolden("cant", cantViews(), 1_200, "d643141350be815117e0e9d7f6866488cf3465e25f78be3726f7fb714e1adfea")
    }

    private fun cantViews(): List<String> {
        val out = ArrayList<String>()
        val r = Mix(2_421uL)
        val profiles = listOf(
            Map3DTrackCantEngine.CantProfile.tra, Map3DTrackCantEngine.CantProfile.thsr, Map3DTrackCantEngine.CantProfile.metro,
        )
        for (k in 0 until 600) {
            val cant = r.f(-180f, 180f).toDouble()
            val profile = profiles[r.i(3)]
            val lean = if (r.i(6) == 0) null else Map3DTrackCantEngine.pose(cant, profile)
            val still = k % 7 == 0
            out += "${h(Rules.cabLean(r.f(-0.035f, 0.035f), lean))} ${h(Rules.cantLookDown(lean, r.b(), still))}"
            var p = pose(r)
            p = p.copy(cars = listOf(Pose.Car(p.nose, p.nose - p.forward * 20f, lean = lean)))
            val f = Follow.train(TrainID(7L), if (k % 2 == 0) View.CAB else View.WINDOW)
                .with(windowSide = if (r.b()) WindowSide.RIGHT else WindowSide.LEFT)
            val from = camera(r)
            val elapsed = r.f(0f, 0.1f).toDouble()
            out += h(f.camera(p, from, elapsed, r.b(), still, null))
        }
        return out
    }

    /** Decision 2349: `Map3DTrackCantWiringTests.testTheWindowSeatRidesWithTheLean`: the eye stays as far outside a leaning car's side. */
    @Test
    fun theWindowSeatRidesWithTheLean() {
        val way = Point(1f, 0f, 0f)
        assertEquals(Point(0f, 2f, -1.6f), Pose.Car.place(1.6f, Point(0f, 0f, -1f), 2f, way, null))
        for (cant in listOf(105.0, -105.0)) {
            val lean = Map3DTrackCantEngine.pose(cant, Map3DTrackCantEngine.CantProfile.tra)
            for (side in listOf(-1.0, 1.0)) {
                val eye = Pose.Car.place(1.6f, Point(0f, 0f, side.toFloat()), 2f, way, lean)
                val wall = lean.placing(Map3DTrackCantEngine.CrossSection(side * 1.46, 2.0))
                assertEquals(0.14, kotlin.math.hypot(eye.z - wall.lateral, eye.y - wall.height), 1e-5)
                assertTrue("outside it", eye.z * side > wall.lateral * side)
            }
        }
    }

    /**
     * Decision 2258: the window view from a seat, the same eighteen as
     * `Map3DWindowSeatRideTests.testTheSeatsOfTheAndroidTwin`: a train on a
     * falling curve, a locomotive at its front, its third car in a cutting and
     * its last in a tunnel. The numbers are Swift's, to a thousandth.
     */
    @Test
    fun theWindowSeatsAreSwifts() {
        val points = listOf(
            Point(0f, 5f, 0f), Point(-19.8f, 5.2f, 2.6f), Point(-38.9f, 5.4f, 8.1f), Point(-56.7f, 5.6f, 17f), Point(-72.6f, 5.8f, 29f),
        )
        val grounds = listOf(null, null, 9f, 20f)
        val cars = (0 until 4).map { Pose.Car(points[it], points[it + 1], grounds[it], inTunnel = it == 3) }
        val bare = Pose(
            forward = Point(1f, 0f, 0f), nose = points[0], rail = points[0], middle = Point(-60f, 5f, -290f), length = 160f, speed = 20f,
        )
        val from = Camera.of(Point(0f, 0f, 0f), 500f, 0f, Viewport(390f, 844f))
        val seats = listOf(
            Map3DPassengerWindowSeatSelection(0L, 0L, Map3DWindowSide.LEFT),
            Map3DPassengerWindowSeatSelection(2L, 3L, Map3DWindowSide.RIGHT),
            Map3DPassengerWindowSeatSelection(9L, 99L, Map3DWindowSide.LEFT),
        )
        val follow = Follow.train(TrainID(7L), View.WINDOW)
        val asBefore = follow.camera(bare, from, 0.1)
        val seen = mutableListOf<List<Float>>()
        for (layout in Map3DPassengerSeatLayout.entries) {
            for (reversed in listOf(false, true)) {
                val consist = Rules.SeatConsist(layout, 4L, 20_000L, 2_900L, reversed, locomotivesAhead = 1L)
                val pose = bare.copy(cars = cars, seats = consist)
                assertEquals("no seat picked", asBefore, follow.camera(pose, from, 0.1))
                for (seat in seats) {
                    val riding = follow.with(windowSeat = seat)
                    assertEquals("no cars drawn", asBefore, riding.camera(bare, from, 0.1))
                    val camera = riding.camera(pose, from, 0.1)
                    seen += listOf(camera.target.x, camera.target.y, camera.target.z, camera.heading)
                }
            }
        }
        val swift = """
            -40.617 5.146 -55.460 -0.280
            -25.639 8.906 70.288 2.678
            -106.519 5.666 -22.517 -0.647
            -32.359 5.666 75.746 2.495
            -40.617 5.146 -55.460 -0.280
            -6.552 5.146 62.840 2.861
            -39.897 5.138 -55.668 -0.280
            -18.260 8.906 66.599 2.678
            -107.118 5.674 -22.065 -0.647
            -32.957 5.674 76.197 2.495
            -48.545 5.229 -53.177 -0.280
            -5.831 5.138 62.632 2.861
            -39.825 5.137 -55.688 -0.280
            -16.986 8.906 65.962 2.678
            -107.178 5.675 -22.020 -0.647
            -33.017 5.675 76.243 2.495
            -49.914 5.243 -52.783 -0.280
            -5.759 5.137 62.611 2.861
        """.trimIndent().lines().map { line -> line.split(" ").map { it.toFloat() } }
        assertEquals(swift.size, seen.size)
        swift.zip(seen).forEachIndexed { line, (wanted, got) ->
            for (index in wanted.indices) assertEquals("seat $line", wanted[index], got[index], 0.002f)
        }
    }

    @Test
    fun goldenFlight() {
        assertGolden("flight", ::flight, 1_798, "87261f74f08e5249b0c7c57965a85e6ccde05fe862c0122f21681e2685a98d47", "1357231cdae68d10e0291968732b03675f67002577df54752ea244750d57d0f2", APART_FLIGHT, 1)
    }

    private fun flight(): List<String> {
        val out = ArrayList<String>()
        val r = Mix(3uL)
        for (k in 0 until 900) {
            var a = camera(r)
            var b = camera(r)
            if (k % 3 == 0) b = b.copy(target = a.target + point(r, 400f) * 0.5f)
            if (k % 7 == 0) {
                a = a.copy(distance = 300f)
                b = b.copy(distance = 300f)
            }
            val flight = Rules.Flight(a, 10.0, if (k % 10 == 0) 0.0 else Rules.CAMERA_FLIGHT_SECONDS)
            val now = 10.0 + r.f(-0.1f, 1.4f).toDouble()
            out += "${h(flight.progress(now))} ${flight.isOver(now)} ${h(flight.camera(b, now))} ${h(Rules.dip(a, b))} ${h(Rules.staged(a, b))}"
            val at = r.f(-0.2f, 1.2f)
            val (turn, tilt) = Rules.stages(at, r.f(-0.2f, 1.2f))
            out += "${h(turn)} ${h(tilt)}"
        }
        return out
    }

    @Test
    fun goldenTunnelGuard() {
        val out = ArrayList<String>()
        val r = Mix(4uL)
        var share: Float? = null
        repeat(1_500) {
            var p = pose(r)
            p = p.copy(inTunnel = r.i(12) == 0)
            val openings = List(r.i(4)) {
                val along = r.f(-70f, 160f)
                val x = r.f(-12f, 12f)
                val y = r.f(-10f, 10f)
                p.rail + p.forward * along + Point(x, y, r.f(-12f, 12f))
            }
            val e = Rules.enclosure(p, openings)
            share = Rules.enclosure(share, e, r.f(-0.01f, 0.15f).toDouble())
            out += "${h(e)} ${h(share)} ${h(Rules.corridorPoint(p.rail + point(r, 40f), p))}"
        }
        assertGolden("tunnel", out, 1_500, "385bfd6e9bfcce4e04422b372c1a8db2485955a56d08abbde2e306e5c5eaf2c1")
    }

    private fun k(key: Key): String = "${key.column}:${key.row}"

    private fun ks(keys: Iterable<Key>): String = keys.joinToString(" ") { k(it) }

    private fun velocity(r: Mix): Vec2 {
        val speed = listOf(0f, 1.5f, 20f, 90f, 300f, 830f, 1_100f)[r.i(7)]
        val d = direction(r.f(-3.2f, 3.2f))
        return Vec2(d.x * speed, d.z * speed)
    }

    private fun grid(r: Mix): Grid {
        val x = r.i(2_000_000).toDouble()
        val y = r.i(2_000_000).toDouble()
        val width = (600_000 + r.i(3_000_000)).toDouble()
        return Grid(x, y, WorldRegion(0.0, 0.0, width, width * 0.75))
    }

    private fun key(r: Mix, span: Int, less: Int): Key {
        val column = r.i(span) - less
        return Key(column, r.i(span) - less)
    }

    @Test
    fun goldenStreamingGrid() {
        val out = ArrayList<String>()
        val r = Mix(5uL)
        for (i in 0 until 220) {
            val g = grid(r)
            val t = point(r, 6_000f)
            val v = velocity(r)
            val c = camera(r).copy(target = t)
            val near = key(r, 30, 15)
            val ground = g.ground
            out += "${k(g.key(t))} ${h(g.region(near))} ${g.isOnMap(near)} ${h(Streaming.distance(near, t))} ${h(Streaming.sight(c))} " +
                "${g.isSeen(near, c, 100f)} ${h(ground.minX)},${h(ground.maxX)},${h(ground.minZ)},${h(ground.maxZ)}"
            out += ks(g.area(t, r.f(100f, 2_500f)))
            out += ks(g.seen(c, if (i % 2 == 0) 0f else Streaming.SLACK))
            val w = g.wanted(t, v)
            out += ks(w)
            out += h(g.region(w))
            out += w.take(6).joinToString(",") { h(g.wantedIn(it, t, v)) }
            val middle = g.key(t)
            val built = HashSet<Key>()
            repeat(250) {
                val o = key(r, 30, 15)
                built.add(Key(middle.column + o.column, middle.row + o.row))
            }
            val plan = g.plan(t, v, built, w.take(3).toSet(), listOf(point(r, 9_000f)))
            out += ks(plan.build)
            out += ks(plan.drop)
            out += ks(Streaming.block(plan.build))
            val fill = w.filter { r.b() }.toSet()
            out += ks(Streaming.block(plan.build, fill))
            for (rescue in listOf(true, false)) {
                val s = Streaming.urgentBlockShape(v, rescue)
                out += "${s.columns}x${s.rows} ${ks(Streaming.block(plan.build, fill, s.columns, s.rows))}"
            }
            val way = Streaming.way(t, v)
            out += "${h(way)} ${h(Streaming.distanceToWay(near, t, way))} ${Streaming.isOnTheWay(near, t, v)} " +
                "${Streaming.isBehind(near, t, Vec2(0.6f, 0.8f))}"
            val region = WorldRegion(
                g.originX - 300_000.0, g.originY - 200_000.0, g.originX + r.i(400_000).toDouble(), g.originY + 200_000.0,
            )
            out += ks(g.keysWithin(region).sorted())
        }
        assertGolden("grid", out, 3_080, "6e4578fc4b820ec0029f8f9b3b328376352700c9028578ed75cfe557caf62d9a")
    }

    private fun state(w: Window): String {
        fun s(keys: Set<Key>): String = ks(keys.sorted())
        return "S${s(w.scene)} G${s(w.gone)} B${s(w.built)} T${s(w.stale)} C${s(w.coarse)} L${s(w.leftBehind)} F${ks(w.building)} " +
            "${w.isUrgent} ${w.buildingCoarseOnly} ${h(w.buildingAround)} ${h(w.buildingAhead)} " +
            "${h(w.motion.velocity.x)},${h(w.motion.velocity.y)}"
    }

    @Test
    fun goldenStreamingWindow() {
        val out = ArrayList<String>()
        val r = Mix(6uL)
        for (run in 0 until 36) {
            val g = grid(r)
            val q = (150_000 + r.i(200_000)).toDouble()
            val region = WorldRegion(g.originX - q, g.originY - q, g.originX + q, g.originY + q)
            val kept = HashSet<Key>()
            val coarse = HashSet<Key>()
            val fresh = HashSet<Key>()
            val keptCoarse = HashSet<Key>()
            repeat(40) {
                kept.add(key(r, 40, 20))
                coarse.add(key(r, 20, 10))
                fresh.add(key(r, 40, 20))
                keptCoarse.add(key(r, 40, 20))
            }
            val w = Window(
                g, region, 4, if (run % 2 == 0) kept else emptySet(), coarse, if (run % 3 == 0) fresh else emptySet(), keptCoarse,
            )
            out += state(w)
            var t = point(r, 1_500f)
            var v = velocity(r)
            var now = 0.0
            val going = ArrayList<Pair<List<Key>, Boolean>>()
            val usesCamera = run % 3 != 1
            val base = camera(r)
            for (step in 0 until 70) {
                val dt = r.f(0.05f, 0.5f).toDouble()
                now += dt
                if (r.i(25) == 0) v = velocity(r)
                if (r.i(40) == 0) t = point(r, 5_000f)
                t = Point(t.x + v.x * dt.toFloat(), t.y, t.z + v.y * dt.toFloat())
                val view = base.copy(
                    target = t,
                    distance = listOf(200f, 900f, 3_500f, 9_000f)[(step / 18) % 4],
                    heading = base.heading + step.toFloat() * 0.05f,
                )
                val memory = if (run % 4 == 3) MemoryPressure.entries[(step / 9) % 3] else MemoryPressure.NORMAL
                val stops = if (r.i(4) == 0) listOf(point(r, 7_000f)) else emptyList()
                val priority = if (r.i(9) == 0) {
                    val at = g.key(t)
                    val o = key(r, 12, 6)
                    setOf(Key(at.column + o.column, at.row + o.row))
                } else {
                    emptySet()
                }
                val ahead = if (r.i(3) == 0) Vec2(v.x * 0.5f, v.y) else null
                val room = r.i(3) != 0
                val sight = r.f(0f, 9_000f)
                val d = w.step(t, now, stops, ahead, sight, if (usesCamera) view else null, room, priority, memory)
                if (d.build.isNotEmpty()) going += d.build to w.buildingCoarseOnly
                var note = ""
                if (going.isNotEmpty() && r.i(3) != 0) {
                    val x = going.removeAt(r.i(going.size))
                    when (r.i(8)) {
                        0 -> {
                            w.abandon(x.first, 4, x.second)
                            note = "a"
                        }
                        1 -> {
                            note = "f${w.finished(x.first, 3)}"
                            going += x
                        }
                        2 -> note = "g${w.finished(x.first, 4)}"
                        else -> note = "h${w.finished(x.first, 4, x.second)}"
                    }
                }
                if (r.i(20) == 0) {
                    val radius = r.f(0f, 6_000f)
                    val seeing = if (r.b()) view else null
                    note += "s" + ks(w.shed(t, radius, seeing, ahead, r.i(3) == 0))
                }
                if (r.i(30) == 0) w.letGo(w.built.sorted().take(5))
                out += "$run.$step ${ks(d.drop)}/${ks(d.build)} $note ${w.isBuilt(t)} ${w.isBuiltInFull(t)} ${fnv(state(w))}"
            }
        }
        assertGolden("window", out, 2_556, "dc3553e71e1de422ea2a2e469a546f17fc3184672ddfe71689f9df0e69e57bef")
    }

    @Test
    fun goldenMemoryPressure() {
        val out = ArrayList<String>()
        val r = Mix(7uL)
        for (i in 0 until 400) {
            val limit = if (i % 5 == 0) null else if (i % 5 == 1) 0uL else r.i(12_000).toULong() shl 20
            val available = if (i % 13 == 0) 0uL else r.i(1_400).toULong() shl 20
            val warned = if (i % 3 == 0) r.i(20).toDouble() else null
            val (warning, critical) = MemoryPressure.thresholds(limit)
            val level = MemoryPressure.of(available, 15.0, warned, MemoryPressure.entries[r.i(3)], limit)
            out += "$warning $critical ${level.name.lowercase()}"
        }
        val built = mutableListOf(1, 2, 3, 4, 5)
        val order = ArrayList<Int>()
        val made = Streaming.handOver(built) {
            order += it
            if (it % 2 == 0) null else it * 10
        }
        out += "$built $made $order"
        assertGolden("memory", out, 401, "9eb751658179f09aaef25e696f5e431112e24e880c53de4bbf30b11dc7bee5e8")
    }

    private fun mesh(m: Inspection.Mesh): String {
        val style = if (m.style == Inspection.Style.SELECTION) "selection" else "demolitionPreview"
        val lines = m.segments.joinToString(";") { "${h(it.start)}>${h(it.end)}${it.kind.name.lowercase()}" } +
            m.visibleVertices.joinToString(";") { "${h(it.position)}${it.color}" } +
            m.occludedVertices.joinToString(";") { "${h(it.position)}${it.color}" }
        return "${m.segments.size} $style ${fnv(lines)}"
    }

    private fun card(c: Inspection.Card?): String = if (c == null) {
        "nil"
    } else {
        "${c.id}|${c.title}|${c.category.rawValue}|${c.categoryLabel}|${c.floors}|${c.floorsEstimated}|${h(c.heightMetres)}|" +
            "${c.metricsText}|${c.subtitle ?: "-"}|${c.demolitionNotice ?: "-"}|${c.isDemolitionPreview}|${h(c.anchor)}|" +
            "${c.busRouteID ?: -1}|${c.linkedStationID?.rawValue ?: -1}|${mesh(c.wireframe)}"
    }

    private val slope = Inspection.Ground { x, z -> x / 64f + z / 128f + 12f }
    private val space = Space(100_003.0, 50_001.0)

    @Test
    fun goldenCards() {
        val out = ArrayList<String>()
        val r = Mix(8uL)
        val kinds = CityPlacedBuildingKind.entries
        for (l in languages) {
            for (c in Inspection.Category.entries) out += "${c.rawValue} ${c.label(l)} ${c.defaultTitle(l)} ${c.symbolName}"
            for ((floors, estimated, metres) in listOf(
                Triple(1, true, 3f), Triple(0, false, Float.NaN), Triple(12, true, 44.5f), Triple(3, false, 9.4f),
                Triple(101, false, 508.2f), Triple(-4, true, Float.POSITIVE_INFINITY),
            )) out += Inspection.formatMetrics(floors, estimated, metres, l)
            for ((i, kind) in kinds.withIndex()) {
                val x = 90_000L + r.i(90_000)
                val b = PlacedBldg(
                    id = i + 1L,
                    kind = kind,
                    centre = CatalogPlanPoint(x, 40_000L + r.i(90_000)),
                    residents = listOf(0L, 1L, 1_234L)[i % 3],
                    jobs = listOf(0L, 7L, 0L, 5_210L)[i % 4],
                )
                out += card(Inspection.inspectPlacedBuilding(b, space, slope, l))
                val cost = if (i % 2 == 0) Money(i * 12_345L) else null
                out += card(Inspection.inspectPlacedBuilding(b, space, slope, l, cost, true))
            }
            for (n in 0 until 7) {
                val cleared = List(n) {
                    PlacedBldg(it + 1L, kinds[(it * 5 + n) % 19], CatalogPlanPoint(100_000L + it * 3_000L, 60_000L + it * 911L))
                }
                for (cost in listOf(null, Money(0L), Money(1_234_567L))) {
                    out += card(Inspection.demolitionPreview(cleared, cost, space, slope, l))
                }
            }
            for (i in 0 until 60) {
                val n = r.i(9)
                val centre = point(r, 2_000f)
                val ring = MutableList(n) { centre + point(r, 30f) }
                if (i % 4 == 0 && ring.isNotEmpty()) ring += ring.first()
                if (i % 9 == 0) ring += Point(Float.NaN, 0f, 1f)
                val height = if (i % 11 == 0) Float.NaN else r.f(-2f, 200f)
                val storeys = if (r.i(3) == 0) null else r.i(5)
                val category = Inspection.Category.entries[r.i(10)]
                val name = if (r.i(4) == 0) "台北車站" else null
                val finite = ring.filter { it.x.isFinite() }
                out += card(Inspection.inspectRealBuilding(finite, centre.y, height, storeys, category, name, "b$i", l))
                val inflation = if (i % 3 == 0) 0f else r.f(0f, 2f)
                val bottom = r.f(-1f, 1f)
                val style = Inspection.Style.DEMOLITION_PREVIEW
                out += "${ring.size}" + mesh(Inspection.buildWireframe(ring, 1f, 9f, style, inflation, bottom, r.f(-1f, 1f)))
                out += List(8) {
                    val q = centre + point(r, 35f)
                    if (Inspection.pointInPolygon(q.x, q.z, ring)) "1" else "0"
                }.joinToString("")
            }
        }
        for (u in CityBuildingUse.entries) out += "${u.rawValue} ${Inspection.category(u).rawValue}"
        for (u in -1..15) out += "${Inspection.footprintCategory(u, 0).rawValue} ${Inspection.footprintCategory(u, 3).rawValue}"
        for (u in 399..456) out += Inspection.tileCategory(u).rawValue
        for (kind in Inspection.LandmarkKind.entries) out += "${kind.name.lowercase()} ${kind.floors} ${h(kind.heightMetres)}"
        for (x in listOf(0f, -1f, Float.NaN, Float.POSITIVE_INFINITY, 0.5f, 4.8f, 8f, 11.2f, 508f)) {
            out += "${Inspection.estimateFloors(x)} ${Inspection.estimateFloors(20f, x)}"
        }
        for (x in listOf(-1, 0, 1, 7, 101)) out += "${h(Inspection.estimateHeight(x))} ${h(Inspection.estimateHeight(x, -2f))}"
        val flatWorld = checkNotNull(saved("v63-spacing-allowances", 0))
        for (l in languages) {
            for (n in listOf(1, 2)) {
                val stops = listOf(LandBlockPosition(6L, 6L), LandBlockPosition(6L, 8L))
                val service = BusRouteEngine.BusService.Every(10L)
                val route = BusRouteEngine.BusRoute(id = 1L, stops = stops, legMetres = listOf(128L), service = service, buses = n.toLong())
                out += card(Inspection.inspectPlayerBusStop(route, BusRouteEditorEngine.middle(stops[0]), flatWorld, space, slope, null, l))
                out += l.pick(if (n == 1) "1 stop" else "$n stops", "共 $n 個站牌", if (n == 1) "1 stop" else "${n}駅")
            }
        }
        for (i in 0 until 200) {
            val c = camera(r)
            val anchors = List(r.i(50)) {
                Inspection.StopAnchor("a$it", 1L, CatalogPlanPoint(0L, 0L), "l", null, c.target + point(r, 700f))
            }
            out += Inspection.layoutStops(anchors, c, limit = if (i % 3 == 0) 5 else 18)
                .joinToString(";") { "${it.id} ${h(it.x)} ${h(it.y)} ${it.named}" }
        }
        assertGolden("cards", out, 1_080, "bee0446bf6a58dfa1825c85050bcca92421239a555f85cc72300608832559634")
    }

    /** A made-up map's built scene as these rules read it: level ground at the sea, no tunnel, no pole. */
    private class LevelScene(override val space: Space) : Inspection.Scene, Rules.TrackScene {
        override val ground = Inspection.Ground { _, _ -> 0f }

        override fun isInTunnel(point: Point): Boolean = false
    }

    private fun hasRun(name: String): Boolean =
        "\"execution\"" in StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readText()

    private fun saved(name: String, shift: Int): GameWorldEngine.GameWorld? {
        val text = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readText()
        val clock = checkNotNull(Regex("\"now\" : (\\d+)").find(text))
        val now = maxOf(0L, clock.groupValues[1].toLong() + shift)
        val changed = text.replaceRange(clock.range, "\"now\" : $now")
        val world = MultiRegionJsonObject(MultiRegionJson.parse(changed)).value("world")
        return try {
            GameWorldCodableEngine.decode(world, madeBeforeSpacing = false)
        } catch (_: Exception) {
            null
        }
    }

    @Test
    fun goldenSavedWorlds() {
        val out = ArrayList<String>()
        for ((name, origin) in savedScenes) {
            val scene = LevelScene(origin)
            var hasScene = false
            // Other hours only where a train runs.
            for (shift in if (hasRun(name)) listOf(0, -240, -120, 60, 180, 420, 900) else listOf(0)) {
                val w = saved(name, shift)
                if (w == null) {
                    out += "$name $shift rejected"
                    continue
                }
                if (!hasScene) out += "$name origin ${origin.originX} ${origin.originY}"
                hasScene = true
                for (t in w.trains) {
                    val stop = Rules.lookoutStop(w, t.id)?.let { "${it.station.rawValue} ${it.left}" } ?: "nil"
                    val lookout = Rules.lookout(w, t.id, scene)?.let { "${it.station.rawValue} ${it.left} ${h(it.eye)}" } ?: "nil"
                    out += "$name $shift ${t.id.rawValue} $stop ${Rules.stopAhead(w, t.id)?.rawValue ?: -1} " +
                        "${h(Rules.metresToLookoutStop(w, t.id))} ${h(Rules.metresToStopAhead(w, t.id))} $lookout"
                    if (shift == 0) {
                        for (s in w.stations) out += h(Rules.lookout(w, t.id, s.id, scene = scene)?.eye)
                    }
                }
                if (shift == 0) inspectAll(w, scene, out)
            }
        }
        assertGolden("world", out, 787, "204c72181d04feca10df20c7fb661a207e379eae0a387aa4a872c8d2262a1270")
    }

    private fun inspectAll(w: GameWorldEngine.GameWorld, scene: LevelScene, out: MutableList<String>) {
        val routes = w.busRoutes.map { BusRouteEngine.BusRoute.fromJson(it.raw) }
        for (l in languages) {
            for (s in w.stations) out += card(Inspection.inspectStation(s.id, w, scene.space, slope, l))
            for (route in routes) {
                for (p in Inspection.stopPoints(route, w)) {
                    out += card(Inspection.inspectPlayerBusStop(route, p, w, scene.space, slope, null, l))
                }
            }
            for (a in Inspection.stopAnchors(w, scene.space, slope, language = l)) {
                out += "${a.id} ${a.routeID} ${a.stopPoint.x} ${a.stopPoint.y} ${a.label} ${a.lineID?.rawValue ?: -1} ${h(a.position)}"
            }
        }
        val r = Mix(9uL)
        val points = w.placedBuildings.map { it.centre } + w.stations.map { it.location } +
            w.buildings.all.take(30).map { BusRouteEditorEngine.middle(LandBlockPosition(it.cells[0].row, it.cells[0].column)) } +
            routes.flatMap { Inspection.stopPoints(it, w) }
        for (p in points) {
            val x = (p.x + r.i(3_000) - 1_500L).coerceAtLeast(0L).coerceAtMost(w.bounds.width - 1L)
            val y = (p.y + r.i(3_000) - 1_500L).coerceAtLeast(0L).coerceAtMost(w.bounds.height - 1L)
            for (at in listOf(p, CatalogPlanPoint(x, y))) {
                val hit = Inspection.Hit(scene.space.point(WorldCoordinate(at.x, at.y)), at)
                out += card(Inspection.inspect(hit, w, scene, language = languages[r.i(3)]))
            }
        }
    }

    /** The saves the last sweep reads, and where the scene Swift built in the middle of each has its origin. */
    private val savedScenes = listOf(
        "v5-demo-siding-90-minutes" to Space(524_288.0, 524_288.0),
        "v9-scheduled-clearance" to Space(18_432.0, 6_144.0),
        "v44-door-crowding" to Space(4_096.0, 2_048.0),
        "v45-flex-dispatch" to Space(4_096.0, 2_048.0),
        "v53-realistic-operation" to Space(20_480.0, 2_048.0),
        "v54-depot" to Space(5_120.0, 2_048.0),
        "v56-block-sections" to Space(302_048.0, 2_048.0),
        "v57-station-commerce" to Space(4_096.0, 2_048.0),
        "v63-spacing-allowances" to Space(7_168.0, 2_048.0),
        "v65-dispatch-pattern" to Space(4_096.0, 2_048.0),
        "v78-station-expansion" to Space(10_240.0, 2_560.0),
        "v80-ring-runs" to Space(5_120.0, 4_096.0),
        "v86-passing-runs" to Space(435_200.0, 8_192.0),
        "v94-closed-track" to Space(18_432.0, 6_144.0),
        "v95-closing-track" to Space(18_432.0, 6_144.0),
        "v46-subsidiary" to Space(16_384.0, 16_384.0),
        "v71-park-temple" to Space(65_536.0, 32_768.0),
        "v73-bus-route" to Space(131_072.0, 32_768.0),
        "v74-school-hospital-night-market" to Space(65_536.0, 32_768.0),
        "v76-nt-dollar" to Space(262_144.0, 32_768.0),
        "v87-railway-museum" to Space(65_536.0, 32_768.0),
    )

    /** What Swift read round each tap: the numbers of [REAL_PLACES], a line each. */
    private class RealPlace(
        val hit: CatalogPlanPoint,
        val landmark: Inspection.NearLandmark?,
        val buildings: MutableList<Inspection.Footprint> = ArrayList(),
    )

    private fun double(bits: String): Double = Double.fromBits(bits.toULong(16).toLong())

    private fun float(bits: String): Float = Float.fromBits(bits.toUInt(16).toInt())

    private fun scenePoint(bits: String): Point = bits.split(",").let { (x, y, z) -> Point(float(x), float(y), float(z)) }

    private fun realPlace(x: String, y: String, landmark: String): RealPlace {
        val at = CatalogPlanPoint(x.toLong(), y.toLong())
        if (landmark == "-") return RealPlace(at, null)
        val f = landmark.split(";")
        val name = Inspection.PlaceName(f[0], f[1].replace("_", " ").ifEmpty { null })
        val kind = Inspection.LandmarkKind.valueOf(f[2].uppercase())
        return RealPlace(at, Inspection.NearLandmark(name, kind, Coordinate(double(f[3]), double(f[4])), double(f[5]), double(f[6])))
    }

    /** A scene with the footprints and poles given, on level ground. */
    private class GivenScene(
        override val space: Space,
        private val buildings: List<Inspection.Footprint>? = null,
        override val chunks: List<Inspection.Chunk> = emptyList(),
    ) : Inspection.Scene {
        override val ground = Inspection.Ground { _, _ -> 0f }

        override fun footprints(region: WorldRegion): List<Inspection.Footprint>? = buildings
    }

    @Test
    fun goldenRealPlaces() {
        val out = ArrayList<String>()
        val w = GameWorldEngine.GameWorld(
            bounds = CatalogWorldBounds(64L * LandBlocksEngine.CELL_LENGTH, 64L * LandBlocksEngine.CELL_LENGTH),
            economy = GameEconomy(balance = Money(200_000_000L)),
        )
        w.geoAnchor = checkNotNull(GeoAnchor.create(250_478_000L, 1_215_170_000L))
        val middle = BusRouteEditorEngine.middle(LandBlockPosition(32L, 32L))
        GameWorldOperationsEngine.buildStation(w, "Taipei Main", middle)
        val rows = REAL_PLACES.trimIndent().lines().map { it.split(" ") }
        val origin = rows.first { it[0] == "O" }.let { Space(it[1].toDouble(), it[2].toDouble()) }

        val places = ArrayList<RealPlace>()
        for (row in rows) {
            if (row[0] == "H") places += realPlace(row[1], row[2], row[3])
            if (row[0] != "B") continue
            val at = places.last().hit
            val ring = row.drop(3).map { corner ->
                val (dx, dy) = corner.split(",").map { it.toLong() }
                CatalogWorldVector((at.x + dx).toDouble(), (at.y + dy).toDouble())
            }
            places.last().buildings += Inspection.Footprint(listOf(ring), row[1].toInt(), row[2].toInt())
        }
        for ((i, place) in places.withIndex()) {
            val hit = Inspection.Hit(origin.point(WorldCoordinate(place.hit.x, place.hit.y)), place.hit)
            val landmarks = Inspection.Landmarks { _, _ -> listOfNotNull(place.landmark) }
            for (scene in listOf(GivenScene(origin, place.buildings), GivenScene(origin))) {
                out += card(Inspection.inspect(hit, w, scene, landmarks, language = languages[i % 3]))
            }
        }

        for ((n, row) in rows.withIndex()) {
            if (row[0] != "P") continue
            val stops = rows.drop(n + 1).takeWhile { it[0] == "S" }.map {
                val (stop, route, x, y, metres) = it[1].split(";")
                Inspection.RealRouteStop(stop, route, CatalogPlanPoint(x.toLong(), y.toLong()), double(metres))
            }
            val buses = object : Inspection.RealBuses {
                override fun nearestStopName(point: CatalogPlanPoint, metres: Double): String? = row[3].takeIf { it != "-" }

                override fun routeStops(point: CatalogPlanPoint, metres: Double): List<Inspection.RealRouteStop> = stops
            }
            val plan = CatalogPlanPoint(row[1].toLong(), row[2].toLong())
            val hit = Inspection.Hit(origin.point(WorldCoordinate(plan.x, plan.y)), plan)
            for (l in languages) out += card(Inspection.inspectBusStop(hit, w, GivenScene(origin), null, buses, l))
        }

        val street = checkNotNull(saved("v76-nt-dollar", 0))
        street.busRoutes.clear()
        val streetSpace = savedScenes.first { it.first == "v76-nt-dollar" }.second
        val poles = rows.filter { it[0] == "C" }.map {
            val transform = FloatArray(16)
            for (k in 0 until 3) transform[12 + k] = float(it[3 + k])
            Inspection.Chunk(scenePoint(it[1]), scenePoint(it[2]), listOf(Inspection.Prop("prop-busStop", transform)))
        }
        for (pole in poles) {
            for ((dx, dz) in listOf(3f to -4f, 9f to 9f, 12f to 9f)) {
                val t = pole.props[0].transform
                val at = Point(t[12] + dx, 0f, t[14] + dz)
                val plan = CatalogPlanPoint(
                    (streetSpace.originX + at.x.toDouble() * 64.0).toLong(), (streetSpace.originY + at.z.toDouble() * 64.0).toLong(),
                )
                val scene = GivenScene(streetSpace, chunks = poles)
                for (l in languages) out += card(Inspection.inspectBusStop(Inspection.Hit(at, plan), street, scene, language = l))
            }
        }
        assertGolden("real", out, 81, "03e4f1d616bb3197a919ab0f52b8862f49cdd287b424ddfec33231a18d726dc7")
    }

    // endregion

    // region What the sweeps do not say outright

    @Test
    fun aWindowsCopyGoesItsOwnWay() {
        val map = WorldRegion(-1e7, -1e7, 1e7, 1e7)
        val one = Window(Grid(0.0, 0.0, map), WorldRegion(-100_000.0, -100_000.0, 100_000.0, 100_000.0))
        val first = one.step(Point.ZERO, 0.0)
        assertTrue(first.build.isNotEmpty())
        val two = one.copy()
        assertTrue(two.finished(first.build, 0))
        assertEquals(first.build, one.building)
        assertTrue(two.building.isEmpty())
        assertTrue(first.build.all { it in two.built && it !in one.built })
        assertTrue(one.finished(first.build, 0))
        assertEquals(two.built, one.built)
        assertFalse("done once", one.finished(first.build, 0))
    }

    @Test
    fun atMostTwoFullBlocksAreBuiltAtOnce() {
        // Swift's emergency limit equals its usual one: no third block.
        val map = WorldRegion(-1e8, -1e8, 1e8, 1e8)
        val w = Window(Grid(0.0, 0.0, map), WorldRegion(0.0, 0.0, 0.0, 0.0))
        var most = 0
        for (i in 0 until 60) {
            w.step(Point(i * 25f, 0f, 0f), i * 0.3)
            most = maxOf(most, w.building.size)
            assertTrue(w.building.size <= 2 * Streaming.BLOCK_SIDE * Streaming.BLOCK_SIDE)
        }
        assertTrue(most > 0)
        assertEquals(Streaming.BUILDERS, Streaming.EMERGENCY_BUILDERS)
    }

    @Test
    fun whereSwiftStopsTheProgramThisThrows() {
        val grid = Grid(0.0, 0.0, WorldRegion(0.0, 0.0, 1e6, 1e6))
        assertThrows(IllegalArgumentException::class.java) { grid.key(Point(Float.NaN, 0f, 0f)) }
        assertThrows(IllegalArgumentException::class.java) { Inspection.estimateFloors(Float.MAX_VALUE, 1f) }
        assertThrows(ArithmeticException::class.java) { Rules.stationLingerMetres(Long.MAX_VALUE) }
    }

    @Test
    fun namesReadAsInSwift() {
        val name = Inspection.PlaceName("台北", "Taipei", "")
        assertEquals(listOf("Taipei", "台北", "Taipei"), languages.map { name.name(it) })
        assertEquals(listOf("甲", "甲", "コウ"), languages.map { Inspection.PlaceName("甲", null, "コウ").name(it) })
        assertNull(Inspection.demolitionPreview(emptyList(), null, space, slope, DisplayLanguage.ENGLISH))
        assertNotNull(Follow.train(TrainID(1L)).train)
        assertNull(Follow.train(TrainID(1L)).bus)
    }

    private companion object {
        /** The lines of the number sweep, the runs of six lines of the following one and the lines of the flight one set apart. */
        const val APART_MATH =
            "117 134 198 216 236 242 255 257 274 282 291 313 323 360 372 373 376 378 413 421 445 472 483 503 510 518 " +
            "536 550 601 615 621 627 631 654 657 716 726 741 753 771 774 778 780 783 819 827 846 852 864 891 896 897 " +
            "919 929 936 989 994 1003 1006 1013 1026 1028 1044 1065 1074 1076 1079 1084 1095 1117 1121 1158 1174 1181 " +
            "1214 1254 1262 1265 1275 1284 1302 1307 1313 1317 1326 1329 1353 1355 1363 1369 1371 1378 1387 1397 1436 " +
            "1449 1457 1506 1526 1535"
        const val APART_FOLLOW =
            "19 21 27 30 41 45 67 68 81 83 85 99 102 119 121 133 137 153 156 162 164 169 171 192 197 203 238 246 247 " +
            "249 254 265 270 271 277 279 282 288 323 334 336 339 351 352 356 358 374 380 385 387 401 410 420 426 444 " +
            "457 459 460 475 482 495 500 502 518 528 531 537 543 554 566 569 570 571 575 579 581 590 606 610 611 614 " +
            "628 639 641 645 656 658 689 698"
        const val APART_FLIGHT =
            "948 1452"

        /**
         * Round Taipei Main Station, as the app's own files have it: `O` the scene's
         * origin; `H` a tap, with the nearest landmark within 42 m; `B` each real
         * building by it (use, storeys, corners from the tap); `P` a tap by made-up
         * bus stops, with the nearest's name, and `S` each route there; `C` a chunk
         * of a saved map with a bus stop's pole.
         */
        val REAL_PLACES = """
            O 133120.0 133120.0 133120.0 133120.0
            H 122743 136815 東森廣場K區地下街;;mall;40390c0d6f544bb2;405e60feef5ec80c;40c9000000000000;4031da04d1b06c54
            B 9 5 1504,-822 742,-1013 638,-614 1382,-407
            B 0 5 -539,407 -626,736 -297,823 -210,494
            B 12 4 447,338 188,1290 1140,1550 1400,580
            H 135969 119578 京站時尚廣場;QSquare;mall;40390ca03c4b09ea;405e611de69ad42c;40c22a0000000000;40406433b44d0b42
            B 3 18 -4088,-1797 -4780,-2005 -4936,-1417 -5732,3171 1764,4470 1798,4296 1902,4331 2699,-326 483,-811 -2010,-1278
            H 111827 135999 站前地下街;Station_Front_Metro_Mall;mall;40390c10b630a915;405e60e631f8a090;40c3880000000000;400fee3f7d1ba574
            B 9 5 1461,-733 -755,-1339 -876,-906 1340,-300
            H 149747 99723 中山地下街;Zhongshan_Metro_Mall;mall;40390d5f99c38b05;405e6149f94855da;40d5ae0000000000;40393cc49301d33b
            B 11 5 -865,1109 -571,139 -969,1 -1263,988
            B 11 4 -1004,-155 -710,-68 -346,-1003 -692,-1107
            B 11 5 -710,-68 -311,88 35,-968 -346,-1003
            B 11 4 -311,105 87,243 416,-865 35,-968
            B 10 4 2095,-432 416,-865 87,243 2078,797
            B 11 3 104,1369 347,416 -571,139 -865,1109
            B 11 1 1524,1784 1801,832 347,416 104,1369
            H 138278 171368 臺灣大學醫學院附設醫院;National_Taiwan_University_Hospital;hospital;40390ac322291fb4;405e61280f12c27a;41035c4000000000;4028eb561bc2dd61
            B 12 2 -95,513 -216,513 -216,634 -95,634
            B 12 2 -372,444 -493,444 -493,565 -372,582
            B 7 2 -8942,-2984 -8872,-3261 -9392,-3400 -9530,-2863 -9409,-2828 -9530,-2378 -9652,-2396 -9773,-1911 -9253,-1772 -9184,-2015 -4700,-855 -61,357 -61,392 216,461 164,686 441,755 441,721 684,825 822,322 684,288 805,-180 909,-145 1030,-612 563,-734 511,-526 -3575,-1582 -3558,-1703 -4856,-2049 -4891,-1928
            H 157291 101777 新光三越;Shin_Kong_Mitsukoshi;mall;40390d4c985f06f7;405e6159ddc1e796;40a7700000000000;4019aeed6191efd5
            B 3 10 2220,-2832 -1311,-3611 -1502,371 506,786 541,596 1008,682 1078,405 1562,509
            H 149334 97810 Miki;;mall;40390d6f544bb1af;405e614b1ee24357;40bc200000000000;40432e69ac4b1420
            B 0 12 673,-891 -1006,-1323 -1353,27 309,460
            B 3 12 673,-891 413,269 1002,408 967,546 2525,910 2577,-440
            H 131336 116297 -
            B 11 20 597,-3156 303,-3243 -407,-386 770,-92 874,-490 1238,-369 1567,-1702 1861,-1633 1826,-1477 2709,-1252 3090,-2758 1359,-3191 1393,-3364 770,-3520 666,-3104
            H 105916 133651 -
            H 107063 104740 -
            B 11 11 -181,-1380 -544,-1363 -527,-1294 -700,-1294 -648,-601 -354,-636 -354,-532 -129,-549 -129,-671 45,-671 -7,-1329 -181,-1311
            B 11 5 -492,1338 -198,1268 -458,264 -752,351
            B 11 5 -786,1424 -492,1338 -752,351 -1046,420
            B 11 5 -336,108 27,1563 512,1441 148,-13
            H 106062 138756 -
            B 3 5 -1984,-1638 -4010,-1621 -4010,-1517 -4165,-1517 -4252,-1447 -4252,-1067 -4148,-980 -4010,-980 -3992,-201 232,-236 215,-1759 -1898,-1742
            B 3 11 -3196,1617 -3196,1928 232,1928 232,59 -3196,59 -3196,249 -3352,249 -3352,630 -3196,630 -3196,1184 -3369,1184 -3369,1617
            H 131473 161723 -
            B 7 1 -648,-2601 -734,-2618 -1392,-91 -1029,13 -994,-143 -890,-125 -821,-437 -908,-454 -648,-1476 -579,-1459 -302,-2515
            B 9 1 -821,-437 -544,-1459 -648,-1476 -908,-454
            B 7 4 4026,-731 3213,-939 3178,-783 3369,-731 3299,-454 -544,-1459 -890,-125 2849,861 2988,359 3438,480 3472,394 3715,446
            B 9 1 -994,-143 -1046,100 -925,134 -977,290 -509,411 -561,619 -440,654 -336,290 -752,186 -682,-56
            B 7 4 -561,619 -1029,515 -1046,602 -1115,584 -1236,1086 -1185,1086 -1254,1398 -1323,1381 -1462,1952 -319,2246 -111,1467 5325,2887 5359,2800 6104,2991 6069,3077 8372,3683 8112,4635 9099,4895 9497,3389 9289,3320 9324,3198
            H 148875 156098 -
            B 9 1 -651,12 959,444 993,306 -617,-127
            B 3 7 699,4236 -686,3872 -409,2816 -253,2851 -236,2764 -166,2782 -63,2418 -132,2401 -114,2279 -253,2228 24,1171 5373,2574 5339,2695 5685,2799 5910,1951 1184,704 1270,427 976,341 907,635 214,462 249,323 -755,64 -928,669 -859,687 -1188,1916 -1309,1881 -1344,1985 -1811,1864 -1950,2366 -1482,2487 -1517,2608 -1378,2643 -1707,3872 -1759,3855 -1932,4461 -911,4738 -894,4651 2188,5465 2101,5828 5616,6746 5668,6573 5616,6556 5824,5777 5633,5725 5668,5603
            H 158014 160759 -
            B 3 5 -3714,25 -3835,475 -3333,596 -3385,804 -2900,942 -2848,735 -1169,1219 -1013,579 -840,631 -805,475 -684,510 -528,-27 -667,-62 -615,-218 -788,-269 -615,-910 -2294,-1308 -2242,-1516 -2744,-1637 -2796,-1447 -3298,-1585 -3402,-1152 -3523,-1170 -3592,-945 -3748,-979 -3939,-269 -3783,-235 -3835,-10
            B 0 5 -684,-443 -563,-443 -494,-581 -563,-581 -494,-1014 -563,-1083
            B 3 7 528,42 147,1427 1324,1756 1705,371
            H 109256 139378 -
            B 3 37 1401,-1533 656,-1723 621,527 1158,527 1158,164 1626,164 1626,545 2197,545 2231,-1308
            B 0 4 -261,-148 -244,-546 -1612,-546 -1612,-165
            B 0 4 -261,216 -261,-148 -1612,-165 -1629,198
            H 113675 148418 -
            B 0 2 -318,1061 115,1061 132,-220 -335,-237 -335,-134 -560,-134 -577,784
            B 13 3 1604,-1155 877,-1155 877,-601 548,-618 600,-584 600,-410 859,-393 859,-237 1587,-237
            B 3 8 132,-220 115,1061 1102,1078 1119,-151 1050,-151 1067,-203
            H 120102 146003 -
            B 3 51 -980,-4245 -997,-4037 -1240,-4037 -1188,741 1392,706 1340,-4072 1115,-4072 1098,-4228 1011,-4349 509,-4384 509,-4505 388,-4505 388,-4643 59,-4730 -253,-4626 -253,-4505 -391,-4505 -391,-4366 -720,-4366
            H 107928 121841 -
            B 13 3 -14999,-5099 -16349,-5445 -16557,-4528 -14826,-4043 -11744,-3022 -9303,-1862 -10758,3141 -2967,3245 132,3713 6052,5253 7299,5496 11454,5427 12146,2743 -2846,-858 -5789,-1948 -10810,-4026 -12420,-4511
            H 117688 136021 -
            H 152221 136411 -
            B 2 4 798,1659 -1054,5953 -691,6057 -708,6109 -189,6247 -171,6195 227,6299 1214,2525 1162,2525 1283,2075 1127,2023 1525,534 1473,534 1456,603 1266,551
            H 129375 103466 -
            B 0 23 -697,-2219 -1233,-106 879,430 1069,-314 65,-557 273,-1388 1277,-1145 1416,-1682
            P 138944 132608 臺北車站(忠孝)
            S 臺北車站(忠孝);262;138882;132782;400716e9751babc0
            S 臺北車站(忠孝);307;139140;132782;4010617723fa4ec4
            S 臺北車站(忠孝);202;138882;132782;400716e9751babc0
            S 臺北車站(忠孝);205;139140;132782;4010617723fa4ec4
            S 臺北車站(忠孝);212;138882;132782;400716e9751babc0
            S 臺北車站(忠孝);262;139140;132782;4010617723fa4ec4
            P 107840 132928 站前廣場
            S 站前廣場;紅30;107513;133138;401849fdf1037416
            P 94720 127360 無名
            S 無名;;94734;126726;4023d13c877c65af
            P 158720 107520 -
            C c4c00000,be75c290,c4000000 c4800000,4129eb85,0 c4af319a 3e851eb8 c214a2ff
            C 0,be75c290,c0200000 44019000,4129eb85,44000000 4287e666 3e851eb8 4247c109
            C 447ea000,be75c290,c0200000 44c00000,4137f999,44000000 4490ce66 3e851eb8 4102fd5a
        """
    }
}
