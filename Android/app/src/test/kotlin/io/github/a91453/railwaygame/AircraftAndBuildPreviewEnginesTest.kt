package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.Map3DAircraftEngine.Drawn
import io.github.a91453.railwaygame.Map3DAircraftEngine.FlightID
import io.github.a91453.railwaygame.Map3DAircraftEngine.Kind
import io.github.a91453.railwaygame.Map3DAircraftEngine.Kinematics
import io.github.a91453.railwaygame.Map3DAircraftEngine.Laid
import io.github.a91453.railwaygame.Map3DAircraftEngine.Leg
import io.github.a91453.railwaygame.Map3DAircraftEngine.Phase
import io.github.a91453.railwaygame.Map3DAircraftEngine.Route
import io.github.a91453.railwaygame.Map3DAircraftEngine.Taxi
import io.github.a91453.railwaygame.Map3DAircraftEngine.Traffic
import io.github.a91453.railwaygame.Map3DAircraftEngine.Vehicle
import io.github.a91453.railwaygame.Map3DBuildPreviewEngine.CatchmentStyle
import io.github.a91453.railwaygame.Map3DBuildPreviewEngine.Mesh
import io.github.a91453.railwaygame.Map3DBuildPreviewEngine.RibbonStyle
import io.github.a91453.railwaygame.Map3DBuildPreviewEngine.StationLayout
import io.github.a91453.railwaygame.Map3DBuildPreviewEngine.Target
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Card
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Ground
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Vertex
import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Space
import io.github.a91453.railwaygame.Map3DFollowEngine.Viewport
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DAircraftEngine as Aircraft
import io.github.a91453.railwaygame.Map3DBuildPreviewEngine as Preview

/**
 * Decision 2218: [Map3DAircraftEngine] and [Map3DBuildPreviewEngine] against
 * `Map3DAircraft.swift` (with `Map3DAirRouteFlights.swift` and
 * `AirportTaxiConflictResolver.swift`) and `Map3DBuildPreview.swift`.
 *
 * Each golden sweep's lines were written by the unmodified Swift sources (Swift
 * 6.4.4) from the same numbers this test makes, every `Float` and `Double` by
 * its bits, and are held here by their count and SHA-256. To see which line
 * moved, run with the environment's `GOLDEN_2218_OUT` naming a folder: each
 * sweep's lines are written there. Decision 2454: "built" was written the same
 * way after that change; "worlds" is its lines of before without those.
 */
class AircraftAndBuildPreviewEnginesTest {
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

        fun d(low: Double, high: Double): Double = low + (high - low) * ((next() shr 40).toDouble() / 16_777_216.0)

        fun b(): Boolean = next() shr 63 == 1uL
    }

    /** Whether [h] writes a number to a thousandth, or to one from ten on, in place of its bits. */
    private var isCoarse = false

    private fun coarse(x: Double): String = when {
        !x.isFinite() -> "odd"
        abs(x) < 10.0 -> "${DisplayTextEngine.swiftRoundedToLong(x * 1_000.0)}"
        else -> "${DisplayTextEngine.swiftRoundedToLong(x)}m"
    }

    private fun h(x: Float?): String = if (x == null) "nil" else if (isCoarse) coarse(x.toDouble()) else x.toRawBits().toUInt().toString(16)

    private fun h(x: Double?): String = if (x == null) "nil" else if (isCoarse) coarse(x) else x.toRawBits().toULong().toString(16)

    private fun h(p: Point?): String = if (p == null) "nil" else "${h(p.x)},${h(p.y)},${h(p.z)}"

    private fun h(x: Int?): String = x?.toString() ?: "nil"

    private fun h(r: Aircraft.Interval): String = "${h(r.lower)}..${h(r.upper)}"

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
        System.getenv("GOLDEN_2218_OUT")?.let { File(it, "$name.txt").writeText(all.joinToString("\n")) }
        assertEquals("$name's lines", count, lines.size)
        assertEquals("$name moved from Swift's", sha, sha256(lines.joinToString("\n")))
    }

    /** A level direction made without a sine, so both sides start from the same bits. */
    private fun direction(a: Float): Point {
        val t = a / 3.2f
        val x = if (t < 0f) -(1f - abs(1f + 2f * t)) else 1f - abs(1f - 2f * t)
        return checkNotNull(Point(x, 0f, 1f - 2f * abs(t)).normalized)
    }

    private fun id(f: FlightID?): String {
        if (f == null) return "nil"
        val l = f.leg
        if (l != null) return "leg ${l.route} ${l.departure} ${l.outbound} ${l.airport} ${f.landing}"
        return "${f.field} ${f.hours} ${f.landing} ${f.index} ${h(f.santa)}"
    }

    private fun drawn(d: Drawn?): String = if (d == null) {
        "nil"
    } else {
        "${h(d.ground)} ${h(d.height)} ${h(d.forward)} ${h(d.pitch)} ${d.kind.rawValue} ${d.livery} ${d.flying} ${h(d.stand)} ${d.bridged} " +
            "${id(d.flight)} ${d.phase?.rawValue ?: "nil"} ${h(d.gearDeployment)} ${h(d.bank)}"
    }

    // endregion

    // region Locks and guards

    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name.swift").readText()

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "Map3DAircraft" to listOf(
                "9521e2c3e5105571bad1c2fe76e6ef2bc1ef0c8569669c09c6fb2bed53590dfe",
                "3262b21f8df821008ce984f489ab0ac0aee26c5b6b130df43063d347ba1e41d2",
            ),
            "Map3DBuildPreview" to listOf(
                "2558e16c06f112397113ff9264b8c3f2a90a8b0ba180242b6f30ec850d116ad8",
                "2abc2cc09c6124b33e38d089103ee4390f3e9fe7a1b47c0eb18bf10dfb9220ba",
            ),
            "Map3DAirRouteFlights" to listOf(
                "f7327c28e03329e519d4d78de3a9fd4d7d3e657ae44cb6c508a013320673e243",
                "9968517e19b9d613254a419b69bc752d73a18955ed4999f7ad36434e8e049f2d",
            ),
            "AirportTaxiConflictResolver" to listOf(
                "75135d4d0baeac5d9c71135bce1e0763d149c630f4aa555f5720855f17ae438f",
                "074e488d3633b5264fbded4cf63f605d895529fa96247f4dcd328847f99a15ff",
            ),
        )
        for ((name, sha) in locks) {
            assertEquals("$name.swift changed: port the change, then its lock", sha[0], sha256(swift(name)))
            val code = swift(name).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$name.swift's code changed: port the change, then its lock", sha[1], sha256(code))
        }
    }

    /** Every `static let` of a plain number in Swift's file is held here, and none is left out. */
    private fun assertConstants(name: String, expected: Map<String, Number>) {
        val found = Regex("""static let (\w+)(?:: \w+)? = ([\d_.]+)\n""").findAll(swift(name))
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toDouble() }
        assertEquals(name, found.keys, expected.keys)
        for ((constant, value) in expected) {
            // A Float's own digits, not the Double it widens to.
            assertEquals("$name.$constant", checkNotNull(found[constant]), value.toString().toDouble(), 0.0)
        }
    }

    @Test
    fun constantsMatchSwift() {
        assertConstants(
            "Map3DAircraft",
            mapOf(
                "vehicleReach" to Aircraft.VEHICLE_REACH,
                "nearReach" to Aircraft.NEAR_REACH,
                "farReach" to Aircraft.FAR_REACH,
                "shadowReach" to Aircraft.SHADOW_REACH,
                "mostNear" to Aircraft.MOST_NEAR,
                "mostFar" to Aircraft.MOST_FAR,
                "seenFrom" to Aircraft.SEEN_FROM,
                "braking" to Aircraft.BRAKING,
                "thrust" to Aircraft.THRUST,
                "taxiSpeed" to Aircraft.TAXI_SPEED,
                "turnaround" to Aircraft.TURNAROUND,
                "pushSpeed" to Aircraft.PUSH_SPEED,
                "pushPause" to Aircraft.PUSH_PAUSE,
                "wingtipClearance" to Aircraft.WINGTIP_CLEARANCE,
                "flareDistance" to Kinematics.FLARE_DISTANCE,
                "approachPitch" to Kinematics.APPROACH_PITCH,
                "touchdownPitch" to Kinematics.TOUCHDOWN_PITCH,
                "derotationDuration" to Kinematics.DEROTATION_DURATION,
                "rotationDuration" to Kinematics.ROTATION_DURATION,
                "liftOffPitch" to Kinematics.LIFT_OFF_PITCH,
                "initialClimbPitch" to Kinematics.INITIAL_CLIMB_PITCH,
                "steadyClimbPitch" to Kinematics.STEADY_CLIMB_PITCH,
                "initialClimbPitchDuration" to Kinematics.INITIAL_CLIMB_PITCH_DURATION,
                "gearRetractStart" to Kinematics.GEAR_RETRACT_START,
                "gearRetractDuration" to Kinematics.GEAR_RETRACT_DURATION,
                "liftOffBlendDistance" to Kinematics.LIFT_OFF_BLEND_DISTANCE,
                "climbAccelDuration" to Kinematics.CLIMB_ACCEL_DURATION,
                "climbSpeedBoost" to Kinematics.CLIMB_SPEED_BOOST,
                "heightStep" to Aircraft.Runway.HEIGHT_STEP,
                "groundStep" to Aircraft.Field.GROUND_STEP,
                "mostHours" to Aircraft.MOST_HOURS,
                "hoursKept" to Aircraft.HOURS_KEPT,
            ),
        )
        assertConstants(
            "Map3DAirRouteFlights",
            mapOf(
                "companyLivery" to Aircraft.COMPANY_LIVERY,
                "cruiseHeight" to Aircraft.CRUISE_HEIGHT,
                "taxiMinutes" to Aircraft.TAXI_MINUTES,
                "straightOut" to Aircraft.STRAIGHT_OUT,
                "turnRadius" to Aircraft.TURN_RADIUS,
            ),
        )
        assertConstants(
            "Map3DBuildPreview",
            mapOf(
                "catchmentSegments" to Preview.CATCHMENT_SEGMENTS,
                "singleTrackWidth" to Preview.SINGLE_TRACK_WIDTH,
                "doubleTrackWidth" to Preview.DOUBLE_TRACK_WIDTH,
                "sleeperSpacingMetres" to Preview.SLEEPER_SPACING_METRES,
                "pierSpacingMetres" to Preview.PIER_SPACING_METRES,
                "pendingStep" to Preview.PENDING_STEP,
                "pendingFarStep" to Preview.PENDING_FAR_STEP,
                "pendingNear" to Preview.PENDING_NEAR,
                "pendingMost" to Preview.PENDING_MOST,
                "maxTotalVisible" to Preview.MAX_TOTAL_VISIBLE,
                "maxRailVisible" to Preview.MAX_RAIL_VISIBLE,
                "maxBusVisible" to Preview.MAX_BUS_VISIBLE,
                "maxFerryVisible" to Preview.MAX_FERRY_VISIBLE,
                "maxCablewayVisible" to Preview.MAX_CABLEWAY_VISIBLE,
                "minSeparationPoints" to Preview.MIN_SEPARATION_POINTS,
                "railMinDistance" to Preview.RAIL_MIN_DISTANCE,
                "railNamedMaxDistance" to Preview.RAIL_NAMED_MAX_DISTANCE,
                "railMaxDistance" to Preview.RAIL_MAX_DISTANCE,
                "busNamedMaxDistance" to Preview.BUS_NAMED_MAX_DISTANCE,
                "busMaxDistance" to Preview.BUS_MAX_DISTANCE,
                "ferryNamedMaxDistance" to Preview.FERRY_NAMED_MAX_DISTANCE,
                "ferryMaxDistance" to Preview.FERRY_MAX_DISTANCE,
                "cablewayNamedMaxDistance" to Preview.CABLEWAY_NAMED_MAX_DISTANCE,
                "cablewayMaxDistance" to Preview.CABLEWAY_MAX_DISTANCE,
            ),
        )
        assertTrue("if days.count > ${Aircraft.MOST_DAYS} {" in swift("Map3DAircraft"))
    }

    @Test
    fun enginesAreOneObjectEachAndUseNoDriftingApi() {
        val drifting = Regex(
            """\b(HashMap|HashSet|hashMapOf|hashSetOf|UUID|LocalDate|LocalDateTime|Instant|BreakIterator|SimpleDateFormat|Collator|Random)\b|""" +
                """java\.time|java\.util\.Locale|String\.format|kotlin\.random|System\.|\.format\(""",
        )
        val topLevel = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:\w+\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        // Math's own sines may differ between devices; StrictMath's do not.
        val inexact = Regex(
            """(?<!Strict)\bMath\.(sin|cos|tan|atan|atan2|asin|acos|exp|log|pow|tanh|hypot)\b|""" +
                """kotlin\.math\.(\*|sin|cos|tan|atan|atan2|asin|acos|exp|ln|log|pow|hypot)""",
        )
        for (name in listOf("Map3DAircraftEngine", "Map3DBuildPreviewEngine")) {
            val code = StringsAndWiringTestSources.source("$name.kt")
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            assertNull(name, drifting.find(code)?.value)
            assertNull(name, inexact.find(code)?.value)
            assertEquals(listOf(name), topLevel.findAll(code).map { it.groupValues[1] }.toList())
            assertTrue(name, "\ninternal object $name {" in code)
        }
    }

    // endregion

    // region The aircraft against Swift

    @Test
    fun goldenNumbers() {
        val out = ArrayList<String>()
        val r = Mix(1uL)
        out += "${h(Aircraft.GLIDE)} ${h(Aircraft.CLIMB)} ${Aircraft.COMPANY_LIVERY} ${h(Aircraft.CRUISE_HEIGHT)} " +
            Aircraft.LIVERIES.joinToString(" ") { it.toString(16) }
        for (k in Kind.entries) {
            val s = k.dimensions
            val f = k.figures
            out += "${Aircraft.name(k)} ${Aircraft.name(k, far = true)} ${h(s.length)} ${h(s.wingspan)} ${h(s.height)} " +
                "${h(f.approach)} ${h(f.liftOff)} ${h(f.runway)} ${k.isJet} ${k.smaller?.rawValue ?: "nil"}"
            out += Aircraft.PLAN.getValue(k).joinToString(";") { "${h(it.from)} ${h(it.to)} ${h(it.half)}" }
        }
        for (v in Vehicle.entries) out += Aircraft.name(v)
        val values = arrayListOf(0.0, -0.0, -1.0, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, 300.0, 4.5, 240.0, 3.5, 4.0, 5.0, 6.0, 11.0, 1.0)
        repeat(600) { values += r.d(-20.0, 40.0) }
        repeat(200) { values += r.d(-100.0, 8_000.0) }
        for ((n, x) in values.withIndex()) {
            val y = values[(n * 7 + 3) % values.size]
            val c = Kinematics.climbPosition(x, y)
            out += listOf(
                Kinematics.flareProgress(x / 10.0),
                Kinematics.landingApproachHeight(x * 9.0),
                Kinematics.landingApproachPitch(x * 9.0),
                Kinematics.landingDerotationPitch(x),
                Kinematics.takeOffRotationPitch(x, y),
                c.distance,
                c.height,
                Kinematics.climbPitch(x),
            ).joinToString(" ") { if (it.isNaN()) "nan" else h(it) } +
                " ${h(Kinematics.gearDeployment(Phase.CLIMB, x))} ${h(Kinematics.gearDeployment(Phase.entries[n % 9], x))}"
        }
        for (p in Phase.entries) out += "${p.rawValue} ${p.landingLights}"
        repeat(500) {
            val x = r.next().toInt()
            val y = r.next().toInt()
            val s = r.next().toInt()
            out += "${h(Aircraft.random(x, y, s))} ${h(Aircraft.random(x % 100, y % 100))}"
        }
        repeat(800) {
            val wide = if (r.i(3) == 0) 0f else r.f(0f, 0.5f)
            val propeller = r.f(0f, 1f)
            val share = r.f(0f, 1f)
            val runway = r.f(500f, 3_500f)
            val room = if (r.i(3) == 0) Float.POSITIVE_INFINITY else r.f(10f, 80f)
            out += Aircraft.kind(wide, propeller, share, runway, room).rawValue
        }
        for (n in 0 until 2_000) {
            val day = n * 13L
            out += "${Aircraft.landsNorthEast(day)} ${Aircraft.floorDivide(day - 900L, 7L)} ${Aircraft.floorModulo(day - 900L, 7L)}"
        }
        for (n in 0 until 700) {
            val lift = Point(r.f(-900f, 900f), r.f(0f, 30f), r.f(-900f, 900f))
            val way = direction(r.f(-3.2f, 3.2f))
            val toward = if (r.i(9) == 0) null else direction(r.f(-3.2f, 3.2f))
            val c = Aircraft.climbed(r.d(0.0, if (n % 3 == 0) 3_000.0 else 16_000.0), lift, way, toward)
            out += "${h(c.point)} ${h(c.forward)}"
        }
        assertGolden("numbers", out, 4_841, "2521178b03930d08e10ce17896cd6d5a9c9829418bfa85235be8fdd87cef0adb")
    }

    private val grid = Aircraft.GroundGrid(409_600.0, 409_600.0, 0, 0, 200, 200, heights(200, 200)) { _, _ -> error("past the grid") }

    private fun heights(rows: Int, columns: Int): List<Float> =
        List(rows * columns) { ((it / columns * 7 + it % columns * 13) % 17).toFloat() * 0.5f }

    private fun makeField(r: Mix, n: Int): Aircraft.Field {
        val a = Point(r.f(-500f, 500f), r.f(0f, 20f), r.f(-300f, 300f))
        val way = direction(r.f(-3.2f, 3.2f))
        val side = Point(way.z, 0f, -way.x)
        val long = r.f(900f, 3_800f)
        val runways = ArrayList<Aircraft.Runway>()
        fun add(a: Point, b: Point) {
            val heights = ArrayList<Float>()
            if (r.b()) repeat(3 + r.i(60)) { heights += r.f(0f, 12f) }
            runways += Aircraft.Runway(a, b, Point(b.x - a.x, 0f, b.z - a.z).length, heights)
        }
        val far = a + way * long
        add(a, Point(far.x, a.y + r.f(-6f, 6f), far.z))
        if (r.i(3) == 0) {
            val c = a - side * r.f(200f, 500f)
            val e = c + way * (long * r.f(0.4f, 0.95f))
            add(c, Point(e.x, c.y + r.f(-6f, 6f), e.z))
        }
        val away = r.f(130f, 220f)
        val lines = ArrayList<List<Point>>()
        if (r.i(4) != 0) {
            val main = ArrayList<Point>()
            var s = r.f(20f, 90f)
            while (s < long) {
                val p = a + way * s + side * (away + r.f(-9f, 9f))
                main += p
                if (r.i(3) == 0) lines += listOf(a + way * (s + r.f(-12f, 12f)), a + way * s + side * (away * r.f(0.3f, 0.7f)), p)
                s += r.f(60f, 420f)
            }
            lines += main
            if (r.b()) lines += listOf(a + way * (long * 0.2f), a + way * (long * 0.21f) + side * 1f, a + way * (long * 0.4f))
        }
        val stands = ArrayList<Aircraft.Stand>()
        repeat(2 + r.i(34)) {
            val nose = a + way * r.f(long * 0.1f, long * 0.9f) + side * (away + r.f(-30f, 260f)) + Point(0f, r.f(-3f, 3f), 0f)
            stands += Aircraft.Stand(nose, if (r.b()) side else direction(r.f(-3.2f, 3.2f)), 0f, r.i(3) == 0)
        }
        val buildings = ArrayList<List<Point>>()
        repeat(r.i(5)) {
            val c = a + way * r.f(0f, long) + side * (away + r.f(40f, 220f))
            buildings += List(3 + r.i(4)) { c + Point(r.f(-60f, 60f), 0f, r.f(-60f, 60f)) }
        }
        val wide = if (r.i(3) == 0) 0f else r.f(0f, 0.5f)
        val propeller = r.f(0f, 0.6f)
        val seed = n * 7_919 + 17
        val given = Aircraft.giveRoom(stands, seed, wide, propeller, runways[0].length, buildings)
        val airports = when (r.i(6)) {
            0 -> emptyList()
            1 -> listOf(0, 1)
            2 -> listOf(1)
            else -> listOf(0)
        }
        val field = Aircraft.Field(seed, airports, given, runways, wide, propeller)
        field.layTaxiways(lines)
        if (r.b()) field.ground = grid
        return field
    }

    private fun makeTraffic(r: Mix, day: Long): Traffic {
        fun counts(): List<List<Int>> = List(2) { List(24) { if (r.i(3) == 0) 0 else r.i(26) } }
        val landings = counts()
        val takeOffs = counts()
        val routes = List(r.i(5)) { n ->
            val airport = r.i(2)
            val kind = listOf(Kind.COMMUTER_19, Kind.REGIONAL_70, Kind.NARROW_JET, Kind.WIDE_JET)[r.i(4)]
            val far = if (r.i(3) == 0) null else 1 - airport
            val minutes = List(1 + r.i(20)) { r.i(1_440).toLong() }.distinct().sorted()
            val flight = 40L + r.i(700)
            val grounded = r.i(9) == 0
            Route(n + 1L, airport, far, kind, minutes, flight, grounded, r.d(-9e6, 9e6), r.d(-9e6, 9e6), r.d(-9e6, 9e6), r.d(-9e6, 9e6))
        }
        return Traffic(day, landings, takeOffs, routes)
    }

    private fun fieldText(f: Aircraft.Field): List<String> = listOf(
        "${f.seed} ${f.airports} ${f.runways.size} ${f.nodes.size} ${f.links.size} ${f.rotation.joinToString(" ")}",
        f.stands.joinToString(";") { "${h(it.room)} ${h(it.node)}" },
        f.nodes.joinToString(";") { h(it) },
    ) + f.links.map { "${it.runway} ${it.node} ${h(it.along)} ${it.next.joinToString(" ")}" }

    private fun scheduleText(s: Taxi.Schedule, r: Mix): List<String> {
        val out = ArrayList<String>()
        for (m in s.movements) {
            out += "${id(m.flight.id)} ${h(m.flight.startSecond)} ${h(m.flight.slack)} " +
                m.holds.joinToString(";") { "${h(it.point)} ${h(it.interval)} ${h(it.pathSecond)}" }
            repeat(4) {
                val t = m.flight.startSecond + r.d(-40.0, 700.0)
                out += "${h(m.visualSecond(t))} ${h(m.ground(t))}"
            }
        }
        for (c in s.conflicts) {
            out += "${c.kind.rawValue} ${id(c.priority)} / ${id(c.yielding)} ${h(c.from)} ${h(c.to)} ${h(c.reserved)} ${h(c.requested)} ${h(c.resolved)}"
        }
        for (d in s.diagnostics) out += "${id(d.flight)} ${d.reason.rawValue} ${h(d.requiredDelay)} ${h(d.availableSlack)}"
        return out
    }

    private class Airfields(val fields: List<String>, val poses: List<String>, val taxi: List<String>, val laid: List<String>)

    @Test
    fun goldenAirfields() {
        val exact = airfields()
        assertGolden("fields", exact.fields, 1_135, "b71c985b82eaaf3fcaf846334e4d851af7a17778d196f0ceabc7d43084eb9a0b")
        assertGolden("poses", exact.poses, 57_664, "dbfa198282c7ab85dce580092137a3eb5002745c3b15a85f71736ab0317adeea")
        assertGolden("taxi", exact.taxi, 5_124, "2c03452f18c76e975e74b6c2b12919d007af0f16505d93c64ea61a9e8c57a3cf")
        val apart = APART_LAID.split(" ").map { it.toInt() }.toSet()
        assertGolden("laid", exact.laid.filterIndexed { n, _ -> n !in apart }, 20_678, "6712d4cbf145377b51b3aa7e4ba0710b99b9ce35f9dedc7b902e1a19c86a3dda", exact.laid)
        isCoarse = true
        assertGolden("laid-coarse", airfields().laid, 20_691, "d61debd195a3533f5c1ed287c2068b404d8b199cd828f254bad818a9962b5cdc")
    }

    private fun airfields(): Airfields {
        val out = ArrayList<String>()
        val posed = ArrayList<String>()
        val taxi = ArrayList<String>()
        val laidOut = ArrayList<String>()
        val r = Mix(2uL)
        val fields = ArrayList<Aircraft.Field>()
        for (n in 0 until 90) {
            val f = makeField(r, n)
            fields += f
            out += fieldText(f)
            repeat(4) {
                val p = Point(r.f(-900f, 3_000f), 0f, r.f(-900f, 900f))
                out += "${h(Aircraft.away(f.runways, p))} ${h(f.runways[0].height(r.f(-90f, 4_000f)))} ${h(f.onGround(p))}"
            }
            val day = r.i(900).toLong()
            val traffic = makeTraffic(r, day)
            val hour = r.i(24)
            val origin = Aircraft.Origin(r.d(-1e6, 1e6), r.d(-1e6, 1e6))
            val plans = ArrayList<Aircraft.Planned>()
            for (at in listOf(hour, (hour + 1) % 24)) {
                for (flight in Aircraft.flights(f, day, at, traffic, origin)) {
                    posed += "${h(flight.time)} ${flight.landing} ${flight.runway} ${flight.kind.rawValue} ${flight.livery} " +
                        "${h(flight.stand)} ${id(flight.id)} ${h(flight.target)}"
                    val p = Aircraft.plan(flight, f, Aircraft.landsNorthEast(day))
                    if (p == null) {
                        posed += "nil"
                        continue
                    }
                    plans += p
                    posed += "${h(p.forward)} ${p.turned} ${h(p.aim)} ${h(p.stop)} ${h(p.slowed)} ${h(p.start)} ${h(p.roll)} ${h(p.rolled)} " +
                        "${h(p.total)} ${h(p.taxi)} ${h(p.push)} ${h(p.stand)} ${h(p.parked)} ${h(p.node)} ${p.path.joinToString(";") { h(it) }}"
                    val times = arrayListOf(0.0, p.stop, p.roll, -25.0, -25.0 - p.taxi, -25.0 - p.taxi - 40.0, -25.0 - p.taxi - 40.0 - p.push)
                    repeat(4) { times += r.d(-120.0, 200.0) }
                    repeat(4) { times += r.d(-3_900.0, 3_900.0) }
                    for (t in times) posed += drawn(Aircraft.pose(p, flight.time + t))
                }
            }
            taxi += scheduleText(Taxi.resolve(plans.mapNotNull(Taxi.Flight::of)), r)
        }
        for (n in 0 until 120) {
            val flights = List(2 + r.i(9)) { k ->
                var at = Point(r.i(7).toFloat() * 100f, 0f, r.i(7).toFloat() * 100f)
                val path = arrayListOf(at)
                repeat(1 + r.i(9)) {
                    at += LATTICE[r.i(7)]
                    path += if (n % 3 == 0) at + Point(r.f(-3f, 3f), 0f, r.f(-3f, 3f)) else at
                }
                val start = 50_000.0 + r.d(0.0, 300.0)
                val slack = if (r.i(12) == 0) Double.NaN else r.d(0.0, if (n % 2 == 0) 60.0 else 400.0)
                val kind = Kind.entries[r.i(6)]
                val from = if (r.b()) path[0] + Point(r.f(-40f, 40f), 0f, 45f) else null
                val who = if (r.i(4) == 0) {
                    FlightID.ofLeg(Leg(k + 1L, 5L, r.b(), 0), r.b())
                } else {
                    FlightID(n, 13L, r.b(), k)
                }
                Taxi.Flight(who, kind, if (r.i(3) == 0) 50_100.0 else start + 90.0, path, start, slack, from)
            }
            taxi += scheduleText(Taxi.resolve(flights), r)
        }
        val pack = pack()
        for (n in 0 until 30) {
            val laid = Laid(fields.subList(n * 3, n * 3 + 3), sceneOrigin = Aircraft.Origin(r.d(-1e6, 1e6), r.d(-1e6, 1e6)))
            val day = 1L + r.i(400)
            val traffic = makeTraffic(r, day)
            for (k in 0 until 3) {
                val second = (day * 86_400L).toDouble() + r.d(0.0, 86_400.0)
                val still = r.i(5) == 0
                val none = r.i(6) == 0
                val list = laid.aircraft(second, if (none) null else traffic, still)
                laidOut += "${list.size} ${laid.keptHours} ${laid.resolvedTaxiBatches} ${laid.keptTaxiSchedules}"
                for (d in list) laidOut += drawn(d)
                for (d in list) {
                    val flight = d.flight ?: continue
                    val t = second + r.d(-600.0, 600.0)
                    laidOut += "${h(laid.airport(flight))} ${drawn(laid.aircraft(flight, t, traffic))}"
                }
                val frame = Aircraft.Frame()
                val eye = Point(r.f(-600f, 2_500f), r.f(20f, 900f), r.f(-900f, 900f))
                val follows = if (list.isEmpty()) null else list[r.i(list.size)].flight
                laid.add(frame, pack, second, traffic, eye, r.f(0.5f, 1.5f), still, if (k == 0) null else follows, lit = false)
                val shadows = frame.shadows
                laidOut += "${frame.instances.size} ${shadows.vertices.size} ${shadows.indices.size} ${fnv(shadows.indices.joinToString(" "))}"
                for (i in frame.instances) laidOut += "${i.model} ${i.transform.joinToString(" ") { h(it) }} ${h(i.red)} ${h(i.green)} ${h(i.blue)}"
                for (v in shadows.vertices) laidOut += "${h(v.position)} ${h(v.normal)} ${v.color.toString(16)}"
            }
        }
        repeat(200) {
            val p = Point(r.f(-9f, 9f), 3f, r.f(-9f, 9f))
            val way = direction(r.f(-3.2f, 3.2f))
            val x = Aircraft.axes(Drawn(p, r.f(0f, 90f), way, r.f(-0.3f, 0.3f), Kind.NARROW_JET, r.i(20), true, bank = r.f(-0.5f, 0.5f)))
            laidOut += "${h(x.origin)} ${h(x.x)} ${h(x.y)} ${h(x.z)}"
        }
        return Airfields(out, posed, taxi, laidOut)
    }

    // endregion

    // region Saved worlds against Swift

    private fun saved(name: String): GameWorldEngine.GameWorld {
        val text = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readText()
        return GameWorldCodableEngine.decode(MultiRegionJsonObject(MultiRegionJson.parse(text)).value("world"), madeBeforeSpacing = false)
    }

    /** The days Swift counts for the two airports of `v103-air-routes`: only their hours are read here. */
    private fun airportDays(world: GameWorldEngine.GameWorld): List<AirportEngine.Day> = listOf(
        listOf(1L, 1, 1, 1, 1, 1, 3, 5, 5, 4, 4, 3, 3, 4, 4, 4, 4, 4, 4, 3, 3, 3, 3, 2),
        listOf(0L, 0, 0, 0, 0, 0, 0, 2, 2, 2, 1, 1, 1, 1, 2, 2, 1, 1, 1, 1, 1, 0, 0, 0),
    ).mapIndexed { n, hours -> airportDay(world.airports[n], hours) }

    private fun airportDay(airport: AirportEngine.Airport, hours: List<Long>, closed: Boolean = false) =
        AirportEngine.Day(airport, null, closed, 0L, 0L, 0L, 0L, 0L, hours, hours, 0L, emptyList())

    @Test
    fun goldenRealWorlds() {
        val out = ArrayList<String>()
        val r = Mix(3uL)
        val routes = saved("v103-air-routes")
        val t = Traffic.of(routes, airportDays(routes)) { null }
        out += "${t.day} ${t.landings} ${t.takeOffs}"
        for (q in t.routes) {
            out += "${q.id} ${q.airport} ${h(q.far)} ${q.kind.rawValue} ${q.minutes} ${q.flightMinutes} ${q.grounded} " +
                "${h(q.farX)} ${h(q.farY)} ${h(q.homeX)} ${h(q.homeY)}"
            for (airport in 0 until 3) {
                for (s in listOf(0.0, 30_000.0, 86_000.0, 90_000.5)) {
                    out += q.legs(airport, s, s + 7_200.0)
                        .joinToString(";") { "${it.leg.departure} ${it.leg.outbound} ${it.leg.airport} ${it.landing} ${h(it.time)}" }
                }
            }
        }
        val w = saved("v107-full-end-tung-chung")
        val frame = checkNotNull(Map3DBuildingInspectionEngine.frame(w))
        val kept = Aircraft.GroundGrid(650_000.0, 1_700_000.0, 0, 0, 710, 978, heights(710, 978)) { _, _ -> error("past the grid") }
        repeat(3) {
            val airfields = List(4) { n ->
                val x = if (n == 3) -90_000.0 else 680_101.0 + r.d(-120_000.0, 120_000.0)
                val y = 1_728_703.0 + r.d(-120_000.0, 120_000.0)
                val middle = frame.coordinate(x, y)
                val latitude = (middle.latitude * 1e7).toLong().toDouble()
                val longitude = (middle.longitude * 1e7).toLong().toDouble()
                fun near(across: Double): Coordinate {
                    val a = r.d(-across, across).toLong().toDouble()
                    val b = r.d(-across, across).toLong().toDouble()
                    return Coordinate((latitude + a) / 1e7, (longitude + b) / 1e7)
                }
                val runways = List(1 + r.i(3)) { listOf(near(150_000.0), near(150_000.0)) }
                val taxiways = List(5) { List(4) { near(100_000.0) } }
                val stands = List(20) { Aircraft.ParkingStand(near(80_000.0), if (r.b()) r.d(-20.0, 380.0) else null) }
                val bridges = List(6) { near(80_000.0) } + stands[7].nose
                val at = near(10.0)
                for (q in listOf(at) + runways.flatten() + taxiways.flatten() + stands.map { it.nose } + bridges) {
                    out += "${h(q.latitude)} ${h(q.longitude)}"
                }
                Aircraft.Airfield(at, runways, taxiways, stands, bridges)
            }
            val laid = Laid.of(w, kept, airfields)
            val e = checkNotNull(laid.edges)
            out += "${laid.fields.size} ${h(e.fromX)} ${h(e.toX)} ${h(e.fromZ)} ${h(e.toZ)}"
            for (f in laid.fields) {
                out += fieldText(f)
                out += "${h(f.wide)} ${h(f.propeller)} " +
                    f.runways.joinToString(";") { "${h(it.a)} ${h(it.b)} ${h(it.length)} ${it.heights.joinToString(",") { y -> h(y) }}" }
                out += f.stands.joinToString(";") { "${h(it.nose)} ${h(it.forward)} ${it.bridged}" }
                val g = f.ground
                out += if (g == null) "nil" else "${g.firstRow} ${g.firstColumn} ${g.rows} ${g.columns} ${fnv(g.heights.joinToString(" ") { h(it) })}"
            }
        }
        out += "${Laid.of(saved("v90-airports"), grid, emptyList()).fields.size}"
        assertGolden("real", out, 744, "43ae06916354f28200c33b47d31069eb4cc20b5a4e247294bd70aa6fe37402b5")
    }

    // endregion

    // region The build preview against Swift

    private val ramp = Ground { x, z -> 5f + x * 0.015625f - z * 0.0078125f + (if (x > z) 3f else 0f) }

    private fun mesh(m: Mesh): String {
        fun t(v: List<Vertex>): String = "${v.size} ${fnv(v.joinToString("\n") { "${h(it.position)} ${h(it.normal)} ${it.color.toString(16)}" })}"
        return "${t(m.visibleTriangles)} ${t(m.occludedTriangles)} ${t(m.visibleLines)} ${t(m.occludedLines)}"
    }

    /** A mesh with circles in it: every vertex to a thousandth, or a metre from ten on. */
    private fun round(m: Mesh): String {
        isCoarse = true
        return mesh(m).also { isCoarse = false }
    }

    /** [m] by its bits, without the vertices as many as in its [first] part and its [last] ones: the circles. */
    private fun rest(m: Mesh, first: Mesh = Mesh.EMPTY, last: List<Mesh> = emptyList()): String {
        fun cut(of: (Mesh) -> List<Vertex>): List<Vertex> = of(m).drop(of(first).size).dropLast(last.sumOf { of(it).size })
        return mesh(Mesh(cut { it.visibleTriangles }, cut { it.occludedTriangles }, cut { it.visibleLines }, cut { it.occludedLines }))
    }

    @Test
    fun goldenGhosts() {
        val out = ArrayList<String>()
        val r = Mix(4uL)
        ghosts(r, out)
        assertGolden("ghosts", out, 870, "1d7951ae6d182ebb573bc91fedb9ef1d0a5f63f69575ebbca4642e608852349f")
        out.clear()
        worlds(r, out)
        assertGolden("worlds", out, 1_322, "192b4e1dc2a1b322be581c4af7748de913ac54f4363582d877749e72509c9197")
        out.clear()
        built(out)
        assertGolden("built", out, 168, "521cd0d09703b664e94f4df9460f959d33edba454c358caa7ea7b843917cb068")
        out.clear()
        marks(r, out)
        assertGolden("marks", out, 400, "a074cc9a531617b74bb04a3bf324d92cea856de981885249529ed9dc26f580eb")
    }

    private fun ghosts(r: Mix, out: MutableList<String>) {
        for (n in 0 until 120) {
            val s = Space(r.i(90_000).toDouble(), r.i(90_000).toDouble())
            val at = CatalogPlanPoint(r.i(200_000).toLong(), r.i(200_000).toLong())
            val style = CatchmentStyle.entries[n % 3]
            if (n % 4 == 0) out += round(Preview.catchmentRing(at, s, ramp, style))
            val radius = if (n % 17 == 0) Float.NaN else r.f(0f, 1_500f)
            out += round(Preview.catchmentRing(at, s, ramp, style, radius, 9 + r.i(90)))
            val beacon = WorldCoordinate(r.i(200_000).toLong(), r.i(200_000).toLong(), r.i(4_000) - 1_000L)
            val mark = Preview.trackBeacon(beacon, s, ramp, n % 2 == 0)
            val guide = Preview.pendingGuide(beacon, WorldCoordinate(at.x, at.y, 64L), s, ramp)
            out += listOf(round(mark), round(guide), rest(guide, last = listOf(mark, mark)))
            fun line(count: Int): List<WorldCoordinate> {
                var p = beacon
                return List(count) {
                    p = WorldCoordinate(p.x + (r.i(9_000) - 2_000), p.y + (r.i(5_000) - 2_000), p.z + (r.i(900) - 400))
                    p
                }
            }
            var draft = Preview.TrackDraft(
                points = line(r.i(9)),
                cost = if (r.i(3) == 0) null else Money(5L),
                problem = if (r.i(3) == 0) "no" else null,
            )
            draft = draft.copy(tracedDouble = listOf(null, true, false)[r.i(3)])
            draft = draft.copy(crossovers = List(r.i(3)) { line(r.i(5)) })
            draft = draft.copy(unbuilt = line(r.i(5)))
            val track = Preview.trackPreview(draft, s, ramp, r.b())
            out += listOf(round(track), rest(track, last = listOf(mark, mark)))
            val points = List(r.i(12)) { Point(r.f(-300f, 300f), r.f(-30f, 60f), r.f(-300f, 300f)) }
            out += mesh(
                Preview.ribbon(
                    points + points.takeLast(1),
                    r.f(1f, 12f),
                    r.b(),
                    ramp,
                    r.b(),
                    r.b(),
                    if (r.b()) RibbonStyle.GHOST else RibbonStyle.JUST_BUILT,
                ),
            )
        }
    }

    private fun card(c: Card): String =
        "${c.id}|${c.title}|${c.category.rawValue}|${c.categoryLabel}|${c.floors}|${c.floorsEstimated}|${h(c.heightMetres)}|${c.metricsText}|" +
            "${c.subtitle ?: "nil"}|${c.demolitionNotice ?: "nil"}|${c.isDemolitionPreview}|${h(c.anchor)}|${c.wireframe.segments.size}|" +
            "${c.busRouteID ?: "nil"}|${c.linkedStationID?.rawValue ?: "nil"}|" +
            fnv((c.wireframe.visibleVertices + c.wireframe.occludedVertices).joinToString("\n") { "${h(it.position)} ${it.color.toString(16)}" })

    private fun worlds(r: Mix, out: MutableList<String>) {
        for ((name, origin) in SAVED) {
            val w = saved(name)
            val (x, y) = origin
            val s = Space(x.toDouble(), y.toDouble())
            out += "$name ${w.network.edges.size} ${w.network.platforms.size} ${w.placedBuildings.size}"
            w.network.platforms.take(12).forEachIndexed { n, p ->
                for (l in StationLayout.entries) {
                    val stretch = Preview.Stretch(p.edge, p.start, p.end)
                    val site = CatalogPlanPoint(x + 900L, y + 70L)
                    val ghost = Preview.stationPlacement(stretch, site, w, s, ramp, n % 2 == 0, l)
                    out += listOf(round(ghost), rest(ghost, first = Preview.catchmentRing(site, s, ramp, CatchmentStyle.PLACEMENT_VALID)))
                }
            }
            for ((n, kind) in CityPlacedBuildingKind.entries.withIndex()) {
                val cleared = List(n % 4) { k -> LandBlockPosition(n * 3L + k, k * 5L + n) } +
                    w.buildings.all.take(n % 5).flatMap { it.cells }.map { LandBlockPosition(it.row, it.column) } +
                    w.land.cells.take(n % 6).map { LandBlockPosition(it.row, it.column) }
                val centre = CatalogPlanPoint(x + r.i(90_000), y + r.i(90_000))
                val whole = Preview.buildingPlacement(Preview.BuildingDraft(kind, centre, r.i(3) == 0, cleared), w, s, ramp)
                val lifts = kind == CityPlacedBuildingKind.PARK || kind == CityPlacedBuildingKind.SCHOOL || kind == CityPlacedBuildingKind.HOSPITAL
                val ring = if (lifts) Preview.catchmentRing(centre, s, ramp, CatchmentStyle.PLACEMENT_VALID) else Mesh.EMPTY
                out += listOf(round(whole), rest(whole, first = ring))
            }
            for (language in LANGUAGES) {
                for (a in Preview.anchors(w, s, ramp, language = language)) {
                    out += "${a.id} ${a.label} ${a.lineID?.rawValue ?: "nil"} ${a.target.priority} ${h(a.position)}"
                }
                for (record in w.ferryRoutes) {
                    val q = FerryEngine.FerryRoute.fromJson(record.raw)
                    for (p in q.piers) out += card(Preview.inspectFerryPier(q, BusRouteEditorEngine.middle(p), w, s, ramp, language))
                }
                for (record in w.cableways) {
                    val q = CablewayEngine.Cableway.fromJson(record.raw)
                    for (p in q.stops) out += card(Preview.inspectCablewayStop(q, BusRouteEditorEngine.middle(p.cell), w, s, ramp, language))
                }
            }
        }
    }

    /** Decision 2454: what was just built, from where the save's track is and from 6 km east of it, all of it and the nearest 400 triangles. */
    private fun built(out: MutableList<String>) {
        val empty = saved("v90-airports")
        val other = saved("v46-subsidiary")
        for ((name, origin) in SAVED) {
            val w = saved(name)
            val (x, y) = origin
            val s = Space(x.toDouble(), y.toDouble())
            for (before in listOf(empty, other, w)) {
                for (east in listOf(0L, 384_000L)) {
                    for (most in listOf(Preview.PENDING_MOST, 400)) {
                        out += mesh(Preview.pendingBuilt(w, before, CatalogPlanPoint(x + east, y), s, ramp, most))
                    }
                }
            }
        }
    }

    private fun marks(r: Mix, out: MutableList<String>) {
        for (n in 0 until 400) {
            val target = Point(r.f(-900f, 900f), r.f(0f, 40f), r.f(-900f, 900f))
            val distance = r.f(60f, 5_000f)
            val heading = r.f(-4f, 4f)
            var c = Camera.of(target, distance, heading, PORTS[if (r.i(8) == 0) 3 else r.i(3)])
            if (r.b()) c = c.copy(pitch = r.f(0f, 1.4f))
            val anchors = List(r.i(70)) { k ->
                val at = CatalogPlanPoint(k.toLong(), 0L)
                val t = when (r.i(4)) {
                    0 -> Target.RailStation(StationID(k.toLong()))
                    1 -> Target.BusStop(k.toLong(), at)
                    2 -> Target.FerryPier(k.toLong(), at)
                    else -> Target.CablewayStop(k.toLong(), at)
                }
                val spread = r.f(50f, 1_800f)
                Preview.Anchor("a$k", t, "", null, target + Point(r.f(-spread, spread), r.f(0f, 30f), r.f(-spread, spread)))
            }
            out += Preview.layout(anchors, c, totalLimit = if (n % 5 == 0) r.i(6) else 16)
                .joinToString(";") { "${it.anchor.id} ${h(it.x)} ${h(it.y)} ${it.named}" }
        }
    }

    // endregion

    // region The aircraft's edges

    /** A runway of [length] metres to the east, with stands 200 m south of it. */
    private fun smallField(length: Float = 1_000f, stands: Int = 3, airports: List<Int> = listOf(0)): Aircraft.Field = Aircraft.Field(
        seed = 17,
        airports = airports,
        stands = List(stands) { Aircraft.Stand(Point(300f + it * 100f, 0f, 200f), Point(0f, 0f, 1f), 40f) },
        runways = listOf(Aircraft.Runway(Point.ZERO, Point(length, 0f, 0f), length)),
        wide = 0f,
        propeller = 0f,
    )

    private fun traffic(landings: Int, takeOffs: Int, routes: List<Route> = emptyList(), day: Long = 0L): Traffic =
        Traffic(day, listOf(List(24) { landings }), listOf(List(24) { takeOffs }), routes)

    private fun route(far: Int? = null, minutes: List<Long> = listOf(600L), grounded: Boolean = false): Route =
        Route(7L, 0, far, Kind.NARROW_JET, minutes, 60L, grounded, 1e6, 0.0, 0.0, 0.0)

    @Test
    fun theFlareTheRotationAndTheGearHaveTheirEdges() {
        assertEquals(0.0, Kinematics.landingApproachHeight(0.0), 0.0)
        assertEquals(0.0, Kinematics.landingApproachHeight(-1.0), 0.0)
        assertEquals(300.0 * Aircraft.GLIDE, Kinematics.landingApproachHeight(300.0), 1e-9)
        assertEquals(Kinematics.TOUCHDOWN_PITCH, Kinematics.landingApproachPitch(0.0), 1e-12)
        assertEquals(Kinematics.APPROACH_PITCH, Kinematics.landingApproachPitch(300.0), 1e-12)
        assertEquals(0.0, Kinematics.landingDerotationPitch(4.5), 1e-12)
        assertEquals(Kinematics.LIFT_OFF_PITCH, Kinematics.takeOffRotationPitch(30.0, 30.0), 1e-12)
        assertEquals(0.0, Kinematics.takeOffRotationPitch(26.5, 30.0), 1e-12)
        assertEquals(1f, Kinematics.gearDeployment(Phase.CLIMB, 5.0), 0f)
        assertEquals(0.5f, Kinematics.gearDeployment(Phase.CLIMB, 8.0), 0f)
        assertEquals(0f, Kinematics.gearDeployment(Phase.CLIMB, 11.0), 0f)
        assertEquals(1f, Kinematics.gearDeployment(Phase.APPROACH, 99.0), 0f)
        val off = Kinematics.climbPosition(0.0, 75.0)
        assertEquals(0.0, off.distance, 0.0)
        assertEquals(0.0, off.height, 0.0)
    }

    @Test
    fun modelsAreNearThenFarThenVehiclesWithTheLiveryClear() {
        val other = 0xFF33_2211u
        val studies = object : Aircraft.Studies {
            private fun model(name: String) = Aircraft.Model(
                name,
                listOf(Aircraft.STUDY_PAINT, other).map { Aircraft.ModelVertex(Point.ZERO, Point(0f, 1f, 0f), it) },
                Point.ZERO,
                Point.ZERO,
            )

            override fun aircraft(kind: Kind, far: Boolean) = model("made")

            override fun vehicle(vehicle: Vehicle) = model("made")
        }
        val drawn = Aircraft.drawn(studies)
        assertEquals(16, drawn.size)
        assertEquals(listOf("aircraft-commuter19-single", "aircraft-commuter19-single-far"), listOf(drawn[0].name, drawn[6].name))
        assertEquals("airfield-tug-single", drawn[12].name)
        // A clear colour takes the aircraft's own; the vehicles keep theirs.
        assertEquals(listOf(0x00C0_8B5Fu, other), drawn[0].vertices.map { it.color })
        assertEquals(listOf(Aircraft.STUDY_PAINT, other), drawn[12].vertices.map { it.color })
    }

    @Test
    fun aRouteFliesBothWaysAndNotWhenGroundedOrElsewhere() {
        val both = route(far = 1, minutes = listOf(1_430L))
        // Leaves at 23:50: its roll is at midnight, and it lands at 00:40 the next day.
        assertEquals(listOf(false), both.legs(0, 86_400.0, 90_000.0).filter { it.leg.outbound }.map { it.landing })
        assertEquals(listOf(true, true), both.legs(0, 88_000.0, 90_000.0).map { it.landing } + both.legs(1, 88_000.0, 90_000.0).map { it.landing })
        assertEquals(emptyList<Any>(), both.legs(2, 0.0, 1e6))
        assertEquals(emptyList<Any>(), both.copy(grounded = true).legs(0, 0.0, 1e6))
        // The end is not in, the start is.
        val roll = both.runwaySecond(Leg(7L, 1_430L, true, 0), landing = false)
        assertEquals(0, both.legs(0, roll - 60.0, roll).size)
        assertEquals(1, both.legs(0, roll, roll + 1.0).size)
    }

    @Test
    fun aTakeOffKeepsClearOfTheLandingsOnItsRunway() {
        val field = smallField()
        field.layTaxiways(emptyList())
        val flights = Aircraft.flights(field, 3L, 9, traffic(20, 20))
        assertEquals(40, flights.size)
        val landings = flights.filter { it.landing }
        for (leaving in flights.filter { !it.landing }) assertTrue(landings.all { abs(it.time - leaving.time) >= 75.0 })
        assertEquals(emptyList<Any>(), Aircraft.flights(field, 3L, 9, traffic(0, 0)))
        assertEquals(emptyList<Any>(), Aircraft.flights(field, 3L, 24, traffic(9, 9)))
        assertEquals(emptyList<Any>(), Aircraft.flights(smallField(airports = listOf(5)), 3L, 9, traffic(9, 9)))
        // A route's flights come out of the airport's own count.
        val with = Aircraft.flights(field, 0L, 10, traffic(2, 2, listOf(route(minutes = listOf(600L)))))
        assertEquals(4, with.size)
        assertEquals(listOf(Aircraft.COMPANY_LIVERY), with.filter { it.id.leg != null && !it.landing }.map { it.livery })
        assertNotNull(with.first { it.id.leg != null && !it.landing }.target)
        assertNull(with.first { it.id.leg == null }.target)
    }

    @Test
    fun aSmallFieldJoinsItsStandsToTheRunway() {
        val field = smallField()
        field.layTaxiways(emptyList())
        assertEquals(3, field.links.size)
        assertEquals(setOf(0, 1, 2), field.rotation.toSet())
        assertTrue(field.stands.all { it.node != null })
        // Too far, or all too narrow: no way, and no turn round.
        val far = smallField().also { field -> field.stands = field.stands.map { it.copy(nose = it.nose + Point(0f, 0f, 400f)) } }
        far.layTaxiways(emptyList())
        assertEquals(0, far.links.size + far.rotation.size)
        val narrow = smallField().also { field -> field.stands = field.stands.map { it.copy(room = 16f) } }
        narrow.layTaxiways(emptyList())
        assertEquals(0, narrow.links.size + narrow.rotation.size)
        assertTrue(Aircraft.Field.coprime(3, 8) && !Aircraft.Field.coprime(4, 8) && Aircraft.Field.coprime(1, 1))
    }

    @Test
    fun aFieldKeepsWhatItWorkedOut() {
        val field = smallField()
        field.layTaxiways(emptyList())
        val laid = Laid(listOf(field))
        val traffic = traffic(6, 6)
        val first = laid.aircraft(36_000.0, traffic)
        assertSame(first, laid.aircraft(36_000.0, traffic))
        laid.aircraft(36_010.0, traffic)
        assertEquals(listOf(5, 1, 1), listOf(laid.keptHours, laid.resolvedTaxiBatches, laid.keptTaxiSchedules))
        // The next hour adds one hour's flights and one batch.
        laid.aircraft(39_600.0, traffic)
        assertEquals(listOf(6, 2, 2), listOf(laid.keptHours, laid.resolvedTaxiBatches, laid.keptTaxiSchedules))
        // Over the limit, the hours far from the one asked for go.
        val busy = Laid(listOf(field))
        for (hour in 0 until 260) busy.aircraft(hour * 3_600.0, traffic)
        assertTrue(busy.keptHours in 5..Aircraft.MOST_HOURS + 1 && busy.keptTaxiSchedules <= Aircraft.MOST_HOURS + 1)
        // Reduce Motion: only those standing, and no batch.
        val still = Laid(listOf(field))
        assertTrue(still.aircraft(36_000.0, traffic, still = true).none { it.flying })
        assertEquals(0, still.resolvedTaxiBatches)
        assertNull(still.aircraft(FlightID(17, 10L, true, 0), 36_300.0, traffic, still = true))
        assertNull(still.aircraft(FlightID(17, 10L, true, 0), 36_300.0, null))
        assertNull(still.aircraft(FlightID(18, 10L, true, 0), 36_300.0, traffic))
        assertNull(still.aircraft(FlightID.ofLeg(Leg(9L, 0L, true, 0), true), 36_300.0, traffic))
        val landing = Aircraft.flights(field, 0L, 10, traffic).first { it.landing }
        assertEquals(Phase.LANDING_ROLL, laid.aircraft(landing.id, landing.time, traffic)?.phase)
        assertNull(laid.aircraft(landing.id, landing.time + 5_400.0, traffic))
        assertEquals(0, laid.airport(landing.id))
        assertNull(laid.airport(FlightID.ofSanta(1)))
        assertEquals(4, laid.airport(FlightID.ofLeg(Leg(1L, 0L, true, 4), true)))
        assertTrue(Laid(emptyList()).isEmpty)
    }

    @Test
    fun aFrameDrawsWholeCloseUpFarFromFartherAndLampsOfTheMoving() {
        val field = smallField()
        field.layTaxiways(emptyList())
        val laid = Laid(listOf(field))
        val traffic = traffic(6, 6)
        val landing = Aircraft.flights(field, 0L, 10, traffic).first { it.landing }
        fun frame(eye: Point, following: FlightID? = null, lit: Boolean = true, pack: Aircraft.ModelPack = pack()): Aircraft.Frame {
            val frame = Aircraft.Frame()
            laid.add(frame, pack, landing.time, traffic, eye, following = following, blink = 0.5, lit = lit) { aircraft, blink ->
                assertTrue(aircraft.flying && blink == 0.5)
                listOf(Aircraft.Spot(aircraft.ground, 1f, 1f, 1f, 1f, 1f))
            }
            return frame
        }
        val near = frame(Point(500f, 50f, 100f))
        assertTrue(near.instances.any { it.model < 6 } && near.lamps.isNotEmpty())
        assertTrue(near.shadows.vertices.isNotEmpty() && near.shadows.vertices.size % 16 == 0)
        assertEquals(0, frame(Point(500f, 50f, 100f), lit = false).lamps.size)
        val far = frame(Point(500f, 50f, 2_800f))
        assertTrue(far.instances.isNotEmpty() && far.instances.all { it.model in 6 until 12 })
        assertEquals(0, far.shadows.vertices.size + far.lamps.size)
        // The one followed is whole from any distance, the others are gone.
        val followed = frame(Point(500f, 50f, 9_000f), following = landing.id)
        assertEquals(1, followed.instances.size)
        assertTrue(followed.instances[0].model < 6)
        // A pack without one of the aircraft draws none.
        assertEquals(0, frame(Point(500f, 50f, 100f), pack = pack(without = "aircraft-wideJet-single-far")).instances.size)
        assertThrows(IllegalArgumentException::class.java) { Aircraft.Shadows().add(List(3) { Point.ZERO }, List(4) { Point.ZERO }, 0.3f) }
    }

    /** The near models, then the far ones, then the vehicles, in the order they are made. */
    private fun pack(without: String? = null): Aircraft.ModelPack {
        val names = listOf(false, true).flatMap { far -> Kind.entries.map { Aircraft.name(it, far) } } + Vehicle.entries.map { Aircraft.name(it) }
        return Aircraft.ModelPack { name -> names.indexOf(name).takeIf { it >= 0 && name != without } }
    }

    @Test
    fun theGroundIsReadFromTheKeptCornersThenAsTheSceneSettlesIt() {
        val ground = Aircraft.GroundGrid(0.0, 0.0, 1, 1, 2, 2, listOf(1f, 3f, 5f, 11f)) { row, column -> 100f * row + column }
        assertEquals(1f, ground.keptHeight(64f, 64f)!!, 0f)
        // Either side of the cell's diagonal.
        assertEquals(1f + 0.75f * 2f + 0.25f * 8f, ground.keptHeight(112f, 80f)!!, 0f)
        assertEquals(1f + 0.25f * 6f + 0.75f * 4f, ground.keptHeight(80f, 112f)!!, 0f)
        assertNull(ground.keptHeight(63f, 64f))
        assertNull(ground.keptHeight(128f, 64f))
        assertEquals(1f, ground.height(0f, 0f) + 1f, 0f)
        assertEquals(3f, ground.height(128f, 64f), 0f)
        assertThrows(IllegalArgumentException::class.java) { Aircraft.GroundGrid(0.0, 0.0, 0, 0, 2, 2, listOf(1f)) { _, _ -> 0f } }
        // A field too wide to keep, or with nothing in it, keeps none.
        assertNull(Laid.ground(smallField(length = 2_000_000f), ground))
        val empty = Aircraft.Field(1, emptyList(), emptyList(), emptyList(), 0f, 0f)
        assertNull(Laid.ground(empty, ground))
        val kept = checkNotNull(Laid.ground(smallField(), ground))
        assertEquals(listOf(-2, -2), listOf(kept.firstRow, kept.firstColumn))
        assertEquals(ground.settled.corner(-2, -2), kept.corner(-2, -2)!!, 0f)
        assertEquals(11f, kept.corner(2, 2)!!, 0f)
    }

    @Test
    fun anAirfieldNeedsAMapARunwayAndRoomClearOfTheBuildings() {
        val world = saved("v107-full-end-tung-chung")
        val frame = checkNotNull(Map3DBuildingInspectionEngine.frame(world))
        val flat = Aircraft.GroundGrid(650_000.0, 1_700_000.0, 0, 0, 1, 1, listOf(4f)) { _, _ -> 4f }
        fun at(east: Double, south: Double): Coordinate = frame.coordinate(680_101.0 + east * 64.0, 1_728_703.0 + south * 64.0)
        val stands = listOf(Aircraft.ParkingStand(at(0.0, 200.0), null), Aircraft.ParkingStand(at(120.0, 200.0), 90.0))
        val airfield = Aircraft.Airfield(at(0.0, 0.0), listOf(listOf(at(-900.0, 0.0), at(900.0, 0.0))), stands = stands, bridges = listOf(at(5.0, 200.0)))
        val field = Laid.of(world, flat, listOf(airfield)).fields.single()
        assertEquals(listOf(0), field.airports)
        assertEquals(1_800f, field.runways[0].length, 1f)
        assertTrue(field.runways[0].heights.all { it == 4f })
        assertEquals(listOf(true, false), field.stands.map { it.bridged })
        assertTrue(field.stands.all { it.room > 0f })
        // Away from the runway where the map gives no way, and by it where it does.
        assertEquals(1f, field.stands[0].forward.z, 1e-3f)
        assertEquals(1f, field.stands[1].forward.x, 1e-6f)
        // A building over the stands leaves them empty; one of two corners does not count.
        val asked = ArrayList<RealTrainMotionEngine.WorldRegion>()
        fun over(corners: Int) = Map3DBuildingInspectionEngine.Footprint(
            listOf(
                listOf(-100.0 to 50.0, 300.0 to 50.0, 300.0 to 300.0, -100.0 to 300.0).take(corners)
                    .map { (x, y) -> CatalogWorldVector(680_101.0 + x * 64.0, 1_728_703.0 + y * 64.0) },
            ),
            0,
            1,
        )
        val covered = Laid.of(world, flat, listOf(airfield)) { region ->
            asked += region
            listOf(over(4))
        }
        assertTrue(covered.fields.single().stands.all { it.room == 0f })
        assertEquals((120.0 + 200.0) * 64.0, asked.single().maxX - asked.single().minX, 64.0)
        assertTrue(Laid.of(world, flat, listOf(airfield)) { listOf(over(2)) }.fields.single().stands.all { it.room > 0f })
        // No runway of 300 m on the map, or no real place: nothing.
        val short = airfield.copy(runways = listOf(listOf(at(0.0, 0.0), at(299.0, 0.0)), emptyList(), listOf(at(0.0, 0.0), at(-90_000.0, 0.0))))
        assertTrue(Laid.of(world, flat, listOf(short)).isEmpty)
        val unplaced = Laid.of(saved("v90-airports"), flat, listOf(airfield))
        assertTrue(unplaced.isEmpty && unplaced.edges == null)
    }

    @Test
    fun trafficReadsTheRoutesAndTheirFarEnds() {
        val world = saved("v103-air-routes")
        val days = airportDays(world)
        val real = saved("v103-air-routes").apply { geoAnchor = saved("v107-full-end-tung-chung").geoAnchor }
        val asked = ArrayList<String>()
        val place = checkNotNull(Map3DBuildingInspectionEngine.frame(real)).coordinate(-5e6, 7e6)
        val traffic = Traffic.of(real, days) { destination -> place.also { asked += destination } }
        // Only a destination off the map is looked up.
        assertEquals(1, asked.size)
        assertEquals(-5e6, traffic.routes[0].farX, 1e-3)
        assertEquals(7e6, traffic.routes[0].farY, 1e-3)
        assertEquals(1, traffic.routes[1].far)
        // An unknown one, or no real place, stays at home.
        for (home in listOf(Traffic.of(real, days) { null }, Traffic.of(world, days) { place }).map { it.routes[0] }) {
            assertEquals(home.homeX to home.homeY, home.farX to home.farY)
        }
        // A typhoon at either end keeps it on the ground.
        val shut = listOf(days[0], airportDay(world.airports[1], days[1].landings, closed = true))
        assertEquals(listOf(false, true), Traffic.of(world, shut) { null }.routes.map { it.grounded })
        assertEquals(traffic.routes[1], traffic.route(traffic.routes[1].id))
        assertNull(traffic.route(99L))
        // The keys hold still, change with the routes, and are 0 for none.
        assertEquals(traffic.routesKey, Traffic.of(real, days) { place }.routesKey)
        assertFalse(traffic.routesKey == Traffic.of(real, days) { null }.routesKey)
        assertEquals(0L, traffic.copy(routes = emptyList()).routesKey)
        assertEquals(Traffic.routesAsked(world), Traffic.routesAsked(real))
        assertFalse(Traffic.routesAsked(world) == 0L || Traffic.routesAsked(world) == Traffic.routesAsked(saved("v103-air-routes").apply { airRoutes.removeAt(1) }))
        assertEquals(0L, Traffic.routesAsked(saved("v90-airports")))
    }

    @Test
    fun oneAircraftWaitsForAnotherWhereTheirWaysCross() {
        fun flight(index: Int, start: Double, path: List<Point>, slack: Double) =
            Taxi.Flight(FlightID(1, 0L, true, index), Kind.NARROW_JET, start, path, start, slack)
        val east = listOf(Point(0f, 0f, 0f), Point(200f, 0f, 0f), Point(400f, 0f, 0f))
        val south = listOf(Point(200f, 0f, -200f), Point(200f, 0f, 0f), Point(200f, 0f, 200f))
        val waits = Taxi.resolve(listOf(flight(1, 1.0, south, 600.0), flight(0, 0.0, east, 600.0)))
        assertEquals(listOf(0, 1), waits.movements.map { it.flight.id.index })
        assertEquals(Taxi.ConflictKind.CROSSING, waits.conflicts.first().kind)
        val hold = waits.movements[1].holds.single()
        assertTrue(hold.interval.upper > hold.interval.lower && waits.diagnostics.isEmpty())
        assertEquals(hold.pathSecond, waits.movements[1].visualSecond(hold.interval.lower), 0.0)
        assertEquals(hold.interval.lower - 1.0, waits.movements[1].visualSecond(hold.interval.lower - 1.0), 0.0)
        assertTrue(waits.conflicts.all { it.resolved.lower >= it.reserved.upper })
        // No spare seconds: it goes on as planned, and says so.
        val late = Taxi.resolve(listOf(flight(0, 0.0, east, 0.0), flight(1, 1.0, south, 0.0)))
        assertEquals(Taxi.Reason.INSUFFICIENT_SLACK, late.diagnostics.single().reason)
        assertTrue(late.movements.all { it.holds.isEmpty() })
        assertEquals(0, Taxi.resolve(emptyList()).movements.size)
        assertEquals(0.0, flight(0, 0.0, east, Double.NaN).slack, 0.0)
        assertEquals(0.0, flight(0, 0.0, east, -5.0).slack, 0.0)
        assertNull(waits.movements[0].ground(-1.0))
        val interval = Aircraft.Interval(1.0, 2.0)
        assertTrue(1.0 in interval && 2.0 !in interval)
        assertFalse(interval.overlaps(Aircraft.Interval(2.0, 3.0)) || interval.overlaps(Aircraft.Interval(1.5, 1.5)))
        assertThrows(IllegalArgumentException::class.java) { Aircraft.Interval(2.0, 1.0) }
    }

    @Test
    fun aWaitNeverEndsAnInstantEarly() {
        val r = Mix(5uL)
        val who = FlightID(1, 0L, true, 0)
        val step = Math.ulp(40_000.0)
        var short = 0
        repeat(2_000) {
            // Half a step of the later one's apart, so that the sum is a tie.
            val asked = (r.i(1 shl 30) * 2 + 1) * step / 2.0
            val free = 40_000.0 + r.i(1 shl 30) * step
            val requested = Aircraft.Interval(asked, asked + 9.0)
            val conflict = Taxi.Conflict(
                Taxi.ConflictKind.CROSSING, who, who.copy(index = 1), Point.ZERO, Point.ZERO, Aircraft.Interval(asked, free), requested, requested, 0.0,
            )
            assertTrue(asked + conflict.releaseDelay >= free)
            // The plain difference falls short at times.
            if (asked + (free - asked) < free) short += 1
        }
        assertTrue(short > 0)
    }

    // endregion

    // region The build preview's edges

    private val space = Space(0.0, 0.0)
    private val level = Ground { _, _ -> 0f }

    @Test
    fun aRingNeedsARadiusAndTwelveSegments() {
        val centre = CatalogPlanPoint(0L, 0L)
        fun ring(radius: Float, segments: Int) = Preview.catchmentRing(centre, space, level, CatchmentStyle.PLACEMENT_VALID, radius, segments)
        for (radius in listOf(Float.NaN, Float.POSITIVE_INFINITY, 1f, 0f, -5f)) assertTrue(ring(radius, 64).isEmpty)
        assertTrue(ring(300f, 11).isEmpty)
        val least = ring(300f, 12)
        // A triangle and two quads a segment; the rim, and every other piece of the inner ring.
        assertEquals(12 * 15, least.visibleTriangles.size)
        assertEquals(12 * 2 + 6 * 2, least.visibleLines.size)
        assertEquals(least.visibleTriangles.size, least.occludedTriangles.size)
        val colours = CatchmentStyle.entries.map { Preview.catchmentRing(centre, space, level, it).visibleTriangles.first().color }
        assertEquals(3, colours.distinct().size)
        assertEquals(0x2EA8_E028u, colours[0])
    }

    @Test
    fun aTrackGhostNeedsTwoPointsAndTurnsRedWhenRefused() {
        val points = listOf(WorldCoordinate(0L, 0L, 0L), WorldCoordinate(6_400L, 0L, 0L))
        val good = Preview.TrackDraft(points, cost = Money(1L))
        assertTrue(Preview.trackPreview(good.copy(points = points.take(1)), space, level).isEmpty)
        assertTrue(Preview.ribbon(emptyList(), 4f, true, level, drawsPiers = true).isEmpty)
        fun colour(draft: Preview.TrackDraft) = Preview.trackPreview(draft, space, level).visibleTriangles.first().color and 0xFF_FFFFu
        assertEquals(0xA8E62Cu, colour(good))
        assertEquals(0x3D4DFFu, colour(good.copy(problem = "no")))
        assertEquals(0x3D4DFFu, colour(good.copy(cost = null)))
        fun width(draft: Preview.TrackDraft, isDouble: Boolean) =
            Preview.trackPreview(draft, space, level, isDouble).visibleTriangles.take(6).let { v -> v.maxOf { it.position.z } - v.minOf { it.position.z } }
        assertEquals(Preview.SINGLE_TRACK_WIDTH, width(good, false), 1e-5f)
        assertEquals(Preview.DOUBLE_TRACK_WIDTH, width(good, true), 1e-5f)
        // What a traced stretch says goes before the switch.
        assertEquals(Preview.SINGLE_TRACK_WIDTH, width(good.copy(tracedDouble = false), true), 1e-5f)
        // 100 m level: two sides and ten sleepers. High up, a pier every 28 m from 14 on.
        val at = listOf(Point(0f, 0f, 0f), Point(100f, 0f, 0f))
        assertEquals(2 * 2 + 10 * 2, Preview.ribbon(at, 4f, true, level, drawsPiers = true).visibleLines.size)
        val high = at.map { it + Point(0f, 20f, 0f) }
        assertEquals(2 * 2 + 4 * 2, Preview.ribbon(high, 4f, true, level, drawsPiers = true, drawsSleepers = false).visibleLines.size)
        assertEquals(2 * 2, Preview.ribbon(high, 4f, true, level, drawsPiers = false, drawsSleepers = false).visibleLines.size)
    }

    @Test
    fun aStationOnNoTrackShowsItsRingOnly() {
        val world = saved("v54-depot")
        val site = CatalogPlanPoint(5_120L, 2_048L)
        val ring = Preview.catchmentRing(site, space, level, CatchmentStyle.PLACEMENT_VALID)
        assertEquals(ring, Preview.stationPlacement(Preview.Stretch(TrackEdgeID(9_999L), 0L, 640L), site, world, space, level))
        val platform = world.network.platforms.first()
        val stretch = Preview.Stretch(platform.edge, platform.start, platform.end)
        val sizes = StationLayout.entries.map { Preview.stationPlacement(stretch, site, world, space, level, layout = it).visibleTriangles.size }
        // As many slabs as the layout has platforms and tracks.
        val slab = sizes[0] - ring.visibleTriangles.size
        assertEquals(listOf(1, 3, 3, 3, 5).map { ring.visibleTriangles.size + it * slab }, sizes)
        assertTrue(Preview.pendingBuilt(world, world, site, space, level).isEmpty)
    }

    @Test
    fun aRefusedParkHasARedRing() {
        val world = saved("v118-venues")
        val centre = CatalogPlanPoint(64_000L, 64_000L)
        fun first(kind: CityPlacedBuildingKind, refused: Boolean) =
            Preview.buildingPlacement(Preview.BuildingDraft(kind, centre, refused), world, space, level).visibleTriangles
        assertEquals(0x3D4DFFu, first(CityPlacedBuildingKind.PARK, true)[0].color and 0xFF_FFFFu)
        assertEquals(0xFFD14Fu, first(CityPlacedBuildingKind.PARK, false)[0].color and 0xFF_FFFFu)
        // A house has no ring: a bottom, a top and four walls.
        assertEquals(36, first(CityPlacedBuildingKind.HOUSE, false).size)
        // Before footprints a city building is one size everywhere.
        val old = Preview.cityBuilding(world.apply { cityFootprints = false }, LandBlockPosition(2L, 3L))
        assertEquals(CompanyBldgRules.CITY_BUILDING_SIDE, old[1].x - old[0].x)
        assertEquals(old[0].x + old[1].x, 2L * 3L * LandBlocksEngine.CELL_LENGTH + LandBlocksEngine.CELL_LENGTH)
    }

    @Test
    fun aFunicularHasItsOwnWords() {
        val world = saved("v83-cableway")
        val cableway = CablewayEngine.Cableway.fromJson(world.cableways.first().raw).copy(kind = CablewayEngine.Kind.FUNICULAR, transfer = null)
        fun card(language: DisplayLanguage) = Preview.inspectCablewayStop(cableway, CatalogPlanPoint(0L, 0L), world, space, level, language)
        assertEquals(listOf("Funicular 1", "纜索鐵路 1", "ケーブルカー1"), LANGUAGES.map { card(it).title })
        assertEquals(listOf("Funicular · 2 stations", "登山纜車 · 2 座車站", "ケーブルカー · 2駅"), LANGUAGES.map { card(it).metricsText })
        assertNull(card(DisplayLanguage.ENGLISH).subtitle)
        assertNull(card(DisplayLanguage.ENGLISH).linkedStationID)
        assertEquals(7L, Preview.averageMinutes(BusRouteEngine.BusService.Schedule(7L, 12L, 30L)))
    }

    @Test
    fun aRealBusStopHasItsRealNameOnARealMapOnly() {
        val world = saved("v73-bus-route")
        val buses = object : Map3DBuildingInspectionEngine.RealBuses {
            override fun nearestStopName(point: CatalogPlanPoint, metres: Double): String? = "Pier Road".takeIf { metres == 80.0 }

            override fun routeStops(point: CatalogPlanPoint, metres: Double) = emptyList<Map3DBuildingInspectionEngine.RealRouteStop>()
        }
        fun labels(world: GameWorldEngine.GameWorld) =
            Preview.anchors(world, space, level, realBuses = buses, language = DisplayLanguage.ENGLISH).filter { it.target is Target.BusStop }.map { it.label }
        assertTrue(labels(world).isNotEmpty() && labels(world).all { it.contains(" #") })
        val real = saved("v73-bus-route").apply { geoAnchor = saved("v107-full-end-tung-chung").geoAnchor }
        assertTrue(labels(real).all { it == "Pier Road" })
        // By the road, where the roads know every stop.
        val moved = Preview.anchors(
            world,
            space,
            level,
            busRoads = { saved, station -> List(saved.size + if (station == null) 0 else 1) { CatalogPlanPoint(6_400L, 0L) } },
            language = DisplayLanguage.ENGLISH,
        ).filter { it.target is Target.BusStop }
        assertTrue(moved.isNotEmpty() && moved.all { it.position == Point(100f, 8f, 0f) })
    }

    @Test
    fun pinsKeepApartAndToTheirNumbers() {
        val camera = Camera.of(Point.ZERO, 1_000f, 0f, Viewport(1_024f, 768f)).copy(pitch = 1.2f)
        fun pin(id: String, target: Target, x: Float, z: Float) = Preview.Anchor(id, target, "", null, Point(x, 0f, z))
        val at = CatalogPlanPoint(0L, 0L)
        val rail = List(12) { pin("r$it", Target.RailStation(StationID(it.toLong())), (it % 4 - 2) * 90f, (it / 4 - 1) * 90f) }
        val ferry = pin("f", Target.FerryPier(1L, at), rail[0].position.x, rail[0].position.z)
        val placed = Preview.layout(rail + ferry, camera)
        assertEquals(Preview.MAX_RAIL_VISIBLE, placed.count { it.anchor.target is Target.RailStation })
        for ((n, a) in placed.withIndex()) {
            for (b in placed.drop(n + 1)) assertTrue((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) >= 26f * 26f)
        }
        // On one spot the station goes before the pier.
        assertEquals(listOf("r0"), Preview.layout(listOf(ferry, rail[0]), camera).map { it.id })
        assertEquals(3, Preview.layout(rail, camera, totalLimit = 3).size)
        assertEquals(0, Preview.layout(rail, camera, totalLimit = 0).size)
        assertEquals(0, Preview.layout(emptyList(), camera).size)
        assertEquals(0, Preview.layout(rail, camera.copy(viewport = Viewport(0f, 768f))).size)
        // Close by the trains' stations are read off the map; a bus stop shows up to 1,800 m, named up to 650.
        assertEquals(0, Preview.layout(rail, camera.copy(distance = 300f)).size)
        val bus = listOf(pin("b", Target.BusStop(1L, at), 0f, 0f))
        assertEquals(listOf(true), Preview.layout(bus, camera.copy(distance = 640f)).map { it.named })
        assertEquals(listOf(false), Preview.layout(bus, camera.copy(distance = 1_790f)).map { it.named })
        assertEquals(0, Preview.layout(bus, camera.copy(distance = 1_810f)).size)
        // The bars over the map keep theirs.
        assertEquals(0, Preview.layout(bus, camera, clearTop = 700f).size)
    }

    // endregion

    private companion object {
        val LANGUAGES = listOf(DisplayLanguage.ENGLISH, DisplayLanguage.TRADITIONAL_CHINESE, DisplayLanguage.JAPANESE)
        val PORTS = listOf(Viewport(390f, 844f), Viewport(844f, 390f), Viewport(1_024f, 768f), Viewport(0f, 0f))

        /**
         * The lines of an aircraft's axes where Apple's `sinf` or `cosf` is one step
         * off the nearest `Float`, which `StrictMath` gives.
         */
        const val APART_LAID = "7821 20491 20501 20503 20516 20517 20559 20583 20594 20611 20630 20643 20650"

        /** The steps of the made-up taxi ways, on a lattice so that they meet. */
        val LATTICE = listOf(
            Point(100f, 0f, 0f), Point(-100f, 0f, 0f), Point(0f, 0f, 100f), Point(0f, 0f, -100f),
            Point(200f, 0f, 0f), Point(100f, 0f, 100f), Point(0f, 0f, 50f),
        )

        val SAVED: List<Pair<String, Pair<Long, Long>>> = listOf(
            "v5-demo-siding-90-minutes" to (524_288L to 524_288L),
            "v21-placed-buildings" to (4_096L to 4_096L),
            "v33-city-footprints" to (4_096L to 4_096L),
            "v35-real-coverage" to (4_096L to 4_096L),
            "v46-subsidiary" to (4_096L to 2_048L),
            "v53-realistic-operation" to (20_480L to 2_048L),
            "v54-depot" to (5_120L to 2_048L),
            "v73-bus-route" to (40_000L to 20_000L),
            "v75-city-bus-roads" to (40_000L to 20_000L),
            "v77-mountain-track" to (4_096L to 2_048L),
            "v83-cableway" to (40_000L to 20_000L),
            "v85-ferry" to (40_000L to 20_000L),
            "v118-venues" to (4_096L to 4_096L),
            "v107-full-end-tung-chung" to (650_000L to 1_700_000L),
        )
    }
}
