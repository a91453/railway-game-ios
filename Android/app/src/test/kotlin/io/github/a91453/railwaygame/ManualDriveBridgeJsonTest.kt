package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.QuadVehiclePoseEngine.Point3D
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/**
 * Decision 2451: the JSON of `Sources/GameCoreC/ManualDriveBridge.swift` read into Kotlin. The samples under
 * `manual-drive/` are what GameCore says of two committed saves; `ManualDriveBridgeTests` (Swift) holds them to it
 * byte for byte, so a field renamed on either side fails one of the two.
 */
class ManualDriveBridgeJsonTest {
    private val curves = ManualDriveSamples.CURVES
    private val island = ManualDriveSamples.ISLAND

    private fun sample(name: String): ByteArray = ManualDriveSamples.bytes(name)

    private fun worldOf(name: String) = MiniJson.parseObject(StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readBytes())!!.obj("world")!!

    private fun runOf(name: String): ManualDriveTakeOver = ManualDriveSamples.run(name)

    /** [sample] with [from], which it must have, changed to [to]. */
    private fun changed(sample: String, from: String, to: String): ByteArray {
        val text = sample(sample).decodeToString()
        assertTrue("$sample has no $from", from in text)
        return text.replaceFirst(from, to).encodeToByteArray()
    }

    // Taking over

    /**
     * GameCore's reading beside the save it was made of: the track is the one the map draws the train on
     * ([QuadVehiclePoseEngine], which reads the network by itself), and the rest is the timetable's.
     */
    @Test fun aRunToldByGameCore_isTheSavesOwn() {
        for (name in listOf(curves, island)) {
            val told = runOf(name)
            val world = worldOf(name)
            val train = Train.fromJson(world.objects("trains")!!.first { it.long("id") == 1L })
            val network = RailwayNetworkEngine.RailwayNetwork.fromJson(world.members.getValue("network"))
            val path = QuadVehiclePoseEngine.worldPath(train, QuadVehiclePoseEngine.World(network, listOf(train)), 60_000, 5_000)!!
            for (metres in listOf(-50, -20, 0, 25, 100, 300, 600)) {
                val here = told.track.at(told.track.origin + metres * ManualDriveTrack.UNITS)
                val there = if (metres < 0) along(path.behind, -metres * ManualDriveTrack.UNITS) else along(path.ahead, metres * ManualDriveTrack.UNITS)
                assertTrue("$name at $metres m: $here, $there", hypot(here.x - there.x, here.y - there.y) < 2 && abs(here.z - there.z) < 2)
            }
            assertEquals(told.distances.last() * ManualDriveTrack.UNITS, told.track.length, 1e-3)
            assertEquals(train.cars, told.cars)
            assertEquals(train.carPitch / ManualDriveTrack.UNITS, told.carPitchMetres, 0.0)
            assertEquals(train.length / ManualDriveTrack.UNITS, told.lengthMetres, 0.0)
            assertEquals(train.type, told.trainType)
            assertEquals(ServiceDwellExecution.TravellingToStop(told.stop, told.cycle), train.execution)
            assertEquals(train.times!!.departure!!.seconds, told.departureSecond)
            assertEquals(ManualDriveTimetable.goesOnFrom(train, told.stop), told.hasMoreStops)
            assertEquals(ManualDriveTimetable.leaves(train, told.stop, told.cycle), told.nextDepartureSecond)

            // The run's own figures, from where the train is on it.
            val run = train.times.run!!
            assertEquals(world.obj("clock")!!.long("now"), told.atSecond)
            assertEquals(run.start.seconds + run.seconds - told.atSecond, told.scheduledSeconds)
            val covered = run.length / ManualDriveTrack.UNITS - told.stopMetres
            assertTrue("$name: $covered m", covered in 20.0..400.0)
            val ahead = run.limits.filter { it.end / ManualDriveTrack.UNITS > covered + 1 }
            assertEquals(ahead.map { it.speed }, told.limits.map { Math.round(it.speed * 3.6) })
            // The stop is measured on the plan, the limits along the rails: up to 5 m apart, as GameCore allows, and by as much for each.
            val apart = ahead.zip(told.limits).map { (saved, limit) -> saved.start / ManualDriveTrack.UNITS - covered - limit.start }
            for (each in apart) {
                assertEquals("$name: a limit", 0.0, each, 5.0)
                assertEquals("$name: a limit", apart.first(), each, 1e-5)
            }

            // The climb under the whole train, as the heights have it; and a run that can be driven.
            val body = maxOf(told.lengthMetres, 1.0) * ManualDriveTrack.UNITS
            told.grades.forEachIndexed { index, grade ->
                val head = minOf(told.track.origin + index * ManualDriveEngine.GRADE_STEP_METRES * ManualDriveTrack.UNITS, told.track.length)
                assertEquals("$name: grade $index", (told.track.at(head).z - told.track.at(head - body).z) / body, grade, 2e-3)
            }
            val drive = (told.start() as ManualDriveTakeOver.Start.Taken).drive
            assertTrue(drive.assists && drive.protects)
            assertEquals(told.speed, drive.speed, 1e-9)
            assertTrue("the timetable's arrival is put back, never on", drive.course.scheduled >= told.scheduledSeconds)
        }
    }

    /** The place [distance] along [points], walked piece by piece. */
    private fun along(points: List<Point3D>, distance: Double): Point3D {
        var left = distance
        for ((a, b) in points.zipWithNext()) {
            val length = a.horizontalDistance(b)
            if (left <= length) return Point3D(a.x + (b.x - a.x) * left / length, a.y + (b.y - a.y) * left / length, a.z + (b.z - a.z) * left / length)
            left -= length
        }
        error("the path is shorter than $distance")
    }

    /** The world's y goes south, as the scene's z does: neither is turned over. */
    @Test fun southIsTheScenesZ_andTheYawGoesWithIt() {
        val run = runOf(island)
        for (metres in listOf(0, 200, 700, 1_300)) {
            val at = run.track.origin + metres * ManualDriveTrack.UNITS
            val a = run.track.at(at)
            val b = run.track.at(at + 1)
            val yaw = run.track.yaw(at)
            assertEquals((b.y - a.y) / ManualDriveTrack.UNITS, run.scene.z(b) - run.scene.z(a), 1e-6)
            assertEquals((b.x - a.x) / ManualDriveTrack.UNITS, run.scene.x(b) - run.scene.x(a), 1e-6)
            assertTrue("$metres m", (b.x - a.x) * cos(yaw) + (b.y - a.y) * sin(yaw) > 0)
        }
    }

    // The cars

    private val car = CarPose3DV1(
        trainId = 1, carIndex = 0, carRoleRaw = 0, tunnelVisibilityRaw = TunnelVisibility.VISIBLE.rawValue, modelClass = 0, flags = 0,
        frontX = 0f, frontY = 0f, frontZ = 0f, backX = 0f, backY = 0f, backZ = 0f,
    )

    @Test fun everyCarStandsAlongTheTrack_itsPitchBehindTheOneAhead() {
        val run = runOf(island)
        val cars = run.stand(List(3) { car.copy(carIndex = it) }, run.track.origin + 200 * ManualDriveTrack.UNITS)
        for ((ahead, behind) in cars.zipWithNext()) {
            val gap = hypot((ahead.backX - behind.frontX).toDouble(), (ahead.backZ - behind.frontZ).toDouble())
            assertEquals("the gap between two cars", 0.6, gap, 0.05)
        }
        for (each in cars) assertEquals(run.carPitchMetres - 0.6, hypot((each.frontX - each.backX).toDouble(), (each.frontZ - each.backZ).toDouble()), 0.2)
    }

    /** `tunnelsBehind`: the head is out, the last cars are not. GameCore's `tunnels` alone would show them inside the hill. */
    @Test fun theTailStillInTheTunnelIsNotShown() {
        val text = sample("take-over-$island").decodeToString()
        fun shown(behind: String, ahead: String = "[]", headMetres: Double = 0.0): List<Int> {
            val json = text.replace(Regex("\"tunnelsBehind\":\\[\\[[^]]*]]"), "\"tunnelsBehind\":$behind").replace("\"tunnels\":[]", "\"tunnels\":$ahead")
            val run = requireNotNull(ManualDriveTakeOver.parse(json.encodeToByteArray()))
            return run.stand(List(4) { car.copy(carIndex = it) }, run.track.origin + headMetres * ManualDriveTrack.UNITS).map { it.tunnelVisibilityRaw }
        }
        val (visible, partial, hidden) = listOf(TunnelVisibility.VISIBLE, TunnelVisibility.PARTIAL, TunnelVisibility.HIDDEN).map { it.rawValue }
        // Cars of 19.5 m, the first half a car ahead of the head: the second reaches from -10 to -29 m.
        assertEquals(listOf(visible, partial, hidden, hidden), shown("[[-69500000,-20000000]]"))
        assertEquals("20 m on, the second is out and the third on its way", listOf(visible, visible, partial, hidden), shown("[[-69500000,-20000000]]", headMetres = 20.0))
        assertEquals("a tunnel round the head is one, not two", listOf(hidden, hidden, hidden, hidden), shown("[[-69500000,0]]", "[[0,40000000]]"))
        assertEquals("the sample's own, 59 m back", listOf(visible, visible, visible, partial), shown("[[-69500000,-59218750]]"))
    }

    @Test fun aRunToldByGameCore_isDrivenToItsStop() {
        val run = runOf(curves)
        val drive = (run.start() as ManualDriveTakeOver.Start.Taken).drive
        assertEquals("the curve's limit, in m/s", 75 / 3.6, drive.course.limits.single().speed, 1e-9)
        var steps = 0
        while (!drive.isOver) {
            val braked = drive.speed * drive.speed / (2 * 0.55) > drive.remaining
            val most = drive.limitHere ?: 25.0
            drive.set(
                when {
                    drive.speed > 0.5 && braked -> ManualDriveEngine.Notch(-4)
                    drive.speed > most - 1 -> ManualDriveEngine.Notch(-1)
                    drive.speed < most - 3 -> ManualDriveEngine.Notch.FULL_POWER
                    else -> ManualDriveEngine.Notch.NEUTRAL
                },
            )
            drive.advance(0.1)
            steps += 1
            assertTrue("no end to it at ${drive.distance}", steps < 20_000)
        }
        assertEquals(ManualDriveEngine.Outcome.STOPPED, drive.result!!.outcome)
    }

    /** What the driving rules, not GameCore, say: too fast to be stopped by hand from here. */
    @Test fun aTrainTooFastForItsWay_isNotTakenOver() {
        val speed = Regex("\"speedMicrometresPerSecond\":\\d+").find(sample("take-over-$curves").decodeToString())!!.value
        val fast = requireNotNull(ManualDriveTakeOver.parse(changed("take-over-$curves", speed, "\"speedMicrometresPerSecond\":300000000")))
        val stop = Regex("\"stopMicrometres\":\\d+").find(sample("take-over-$curves").decodeToString())!!.value
        val near = requireNotNull(
            ManualDriveTakeOver.parse(
                changed("take-over-$curves", stop, "\"stopMicrometres\":1000000").decodeToString()
                    .replace(speed, "\"speedMicrometresPerSecond\":20000000").encodeToByteArray(),
            ),
        )
        assertEquals(ManualDriveTakeOver.Start.TooFast, near.start())
        assertEquals("never over the train's own top speed", fast.train.topSpeed, ManualDriveEngine.Drive(fast.train, fast.course(), fast.speed).speed, 0.0)
    }

    @Test fun whatIsNoRun_isNull_neverAThrow() {
        val name = "take-over-$curves"
        assertNull(ManualDriveTakeOver.parse(null))
        for (text in listOf("", "{}", "[]", "null", "{\"schema\":1}", sample(name).decodeToString().dropLast(20))) {
            assertNull(text.take(20), ManualDriveTakeOver.parse(text.encodeToByteArray()))
            assertNull(ManualDriveSettleAnswer.parse(text.encodeToByteArray()))
            assertNull(DriverHudFacts.parse(text.encodeToByteArray()))
        }
        assertNull("another schema", ManualDriveTakeOver.parse(changed(name, "\"schema\":1", "\"schema\":2")))
        assertNull("no such rail", ManualDriveTakeOver.parse(changed(name, "\"rail\":\"", "\"rail\":\"icy ")))
        assertNull("another step", ManualDriveTakeOver.parse(changed(name, "\"gradeStepMicrometres\":25000000", "\"gradeStepMicrometres\":20000000")))
        assertNull("a point short of a number", ManualDriveTakeOver.parse(changed(name, "\"points\":[", "\"points\":[0,")))
        assertNull("no points", ManualDriveTakeOver.parse(sample(name).decodeToString().replace(Regex("\"points\":\\[[^]]*]"), "\"points\":[]").encodeToByteArray()))
        val twice = sample(name).decodeToString().replace(Regex("\"distanceMicrometres\":\\[0,\\d+"), "\"distanceMicrometres\":[0,0")
        assertNull("two points at one place have no way between them", ManualDriveTakeOver.parse(twice.encodeToByteArray()))
        assertNull("a number too large", ManualDriveTakeOver.parse(changed(name, "\"cars\":", "\"cars\":99999999999")))
        assertNull("a fraction", ManualDriveTakeOver.parse(changed(name, "\"trainId\":1", "\"trainId\":1.5")))
    }

    /** Decision 2511: where the service ends there is no departure; JSON from before the decision says neither, and is a run all the same. */
    @Test fun whetherItGoesOn_isToldOrNot() {
        val told = runOf(island)
        assertEquals(true to 87_702L, told.hasMoreStops to told.nextDepartureSecond)
        val (goesOn, leaves) = "\"hasMoreStops\":true," to "\"nextDepartureSecond\":87702,"
        fun parsed(vararg changes: Pair<String, String>) = ManualDriveTakeOver.parse(
            changes.fold(sample("take-over-$island").decodeToString()) { text, (from, to) ->
                assertTrue(from, from in text)
                text.replace(from, to)
            }.encodeToByteArray(),
        )
        val ends = parsed(goesOn to "\"hasMoreStops\":false,", leaves to "\"nextDepartureSecond\":null,")!!
        assertEquals(false to null, ends.hasMoreStops to ends.nextDepartureSecond)
        val old = parsed(goesOn to "", leaves to "")!!
        assertEquals(null to null, old.hasMoreStops to old.nextDepartureSecond)
        assertEquals(told.stopMetres, old.stopMetres, 0.0)
        assertTrue(old.start() is ManualDriveTakeOver.Start.Taken)
        assertNull("not a yes or no", parsed(goesOn to "\"hasMoreStops\":1,"))
        for (wrong in listOf("\"soon\"", "1.5", "NaN", "1e400", "[]")) assertNull(wrong, parsed(leaves to "\"nextDepartureSecond\":$wrong,"))
    }

    // Settling

    @Test fun aSettledRun_andARefusedOne() {
        val settled = (ManualDriveSettleAnswer.parse(sample("settled")) as ManualDriveSettleAnswer.Settled).settlement
        // What ManualDriveBridgeTests tells of: 10 units long of the mark, 2 s late, with the assist.
        val run = DrivenRun(train = 1, outcome = DrivenRun.Outcome.STOPPED, offset = 10, lateness = 2_000, overspeed = 0, usedEmergency = false, assisted = true)
        assertEquals("the marks are the ones Kotlin gives", run.marks, settled.marks)
        assertTrue(settled.record.runs >= 1 && settled.record.arrivals in 1..settled.record.runs)
        assertEquals("the best is of runs without the assist", 85L, settled.record.best)
        assertTrue(settled.record.assisted >= 1)
        assertEquals(ManualDriveSettleAnswer.Refused(ManualDriveSettleAnswer.Reason.INVALID_DRIVEN_RUN), ManualDriveSettleAnswer.parse(sample("refused")))
        assertNull("no such reason", ManualDriveSettleAnswer.parse(changed("refused", "invalidDrivenRun", "tired")))
    }

    // The driving display

    @Test fun theDisplaysFigures() {
        val hud = requireNotNull(DriverHudFacts.parse(sample("hud-$curves")))
        assertEquals(1L, hud.trainId)
        assertEquals(DriverHudFacts.Place.NEXT, hud.place)
        assertNotNull(hud.stationName)
        assertTrue(requireNotNull(hud.metresToNext) > 300)
        // As the run beside it has them.
        val run = runOf(curves)
        assertEquals(run.speed * 3.6, hud.speedKmh.toDouble(), 1.0)
        assertEquals(run.lineId, hud.lineId)
        assertEquals(75L, hud.limitHereKmh ?: hud.limitAhead?.speedKmh)

        val far = requireNotNull(DriverHudFacts.parse(sample("hud-$island")))
        assertEquals(DriverHudFacts.Place.NEXT, far.place)
        val asked = "\"prompt\":{\"kind\":\"approaching\",\"metres\":250}"
        val bare = sample("hud-$curves").decodeToString().replace(Regex(",?\"prompt\":(null|\\{[^}]*})"), "")
        val prompted = DriverHudFacts.parse(bare.replaceFirst("{", "{$asked,").encodeToByteArray())
        assertEquals(DriverHudFacts.Prompt.Approaching(250), prompted?.prompt)
        val arrived = DriverHudFacts.parse(bare.replaceFirst("{", "{\"prompt\":{\"kind\":\"arrived\",\"latenessSeconds\":-3},").encodeToByteArray())
        assertEquals(DriverHudFacts.Prompt.Arrived(-3), arrived?.prompt)
        assertNull(DriverHudFacts.parse(bare.replaceFirst("{", "{\"prompt\":{\"kind\":\"lost\"},").encodeToByteArray()))
    }

    // The way through

    /** What the JVM cannot run: each C function is asked through the header by the JNI. */
    @Test fun theFiveFunctionsAreWired() {
        val jni = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/GameCoreJNI.c").readText()
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/ManualDriveBridge.swift").readText()
        for (name in listOf("rg_can_manual_drive", "rg_manual_drive_take_over", "rg_manual_drive_clear_end", "rg_settle_driven_run", "rg_driver_hud")) {
            assertEquals(name, 1, Regex("@c\\($name\\)").findAll(swift).count())
            assertTrue(name, "$name(" in header && "$name(" in jni)
        }
        assertTrue("#define RG_DRIVEN_RUN_SETTLEMENT_CAPACITY 1024" in header)
        assertTrue("drivenRunSettlementCapacity: Int32 = 1_024" in swift)
    }
}
