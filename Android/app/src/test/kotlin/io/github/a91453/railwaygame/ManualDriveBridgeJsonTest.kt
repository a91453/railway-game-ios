package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/**
 * Decision 2451: the JSON of `Sources/GameCoreC/ManualDriveBridge.swift` read into Kotlin. The samples under
 * `manual-drive/` are what GameCore says of two committed saves; `ManualDriveBridgeTests` (Swift) holds them to it
 * byte for byte, so a field renamed on either side fails one of the two.
 */
class ManualDriveBridgeJsonTest {
    private val curves = "v58-curve-speed-limits"
    private val island = "v107-full-end-south-island"

    private fun sample(name: String): ByteArray = requireNotNull(javaClass.getResourceAsStream("/manual-drive/$name.json")) { name }.use { it.readBytes() }

    private fun save(name: String): ByteArray = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readBytes()

    private fun runOf(name: String): ManualDriveTakeOver = requireNotNull(ManualDriveTakeOver.parse(sample("take-over-$name"))) { name }

    /** [sample] with [from], which it must have, changed to [to]. */
    private fun changed(sample: String, from: String, to: String): ByteArray {
        val text = sample(sample).decodeToString()
        assertTrue("$sample has no $from", from in text)
        return text.replaceFirst(from, to).encodeToByteArray()
    }

    // Taking over

    /** GameCore's own reading beside the one Android makes of the same save (decision 2405). */
    @Test fun aRunToldByGameCore_isTheOneReadOutOfTheSave() {
        for (name in listOf(curves, island)) {
            val told = runOf(name)
            val leg = requireNotNull(ManualDriveReading.of(save(name), 1, 0.0, 0.0)?.leg)
            val mine = told.takeOver() as ManualDriveLeg.TakeOver.Taken
            val read = leg.takeOver(told.atSecond, assists = true, protects = true) as ManualDriveLeg.TakeOver.Taken
            assertEquals(1L, told.trainId)
            assertEquals(told.departureSecond, leg.departure)
            assertTrue(told.assists && told.protects && mine.drive.assists && mine.drive.protects)
            assertEquals(read.drive.train, mine.drive.train)
            assertEquals("$name: stop", read.drive.course.stop, mine.drive.course.stop, 1e-5)
            assertEquals("$name: scheduled", read.drive.course.scheduled, mine.drive.course.scheduled, 1e-3)
            assertEquals(read.drive.speed, mine.drive.speed, 1e-5)
            assertEquals(read.drive.course.rail, mine.drive.course.rail)
            assertEquals(read.drive.course.limits, mine.drive.course.limits)
            assertEquals("$name: grades", read.drive.course.grades.size, mine.drive.course.grades.size)
            for ((a, b) in read.drive.course.grades.zip(mine.drive.course.grades)) assertEquals("$name: grade", a, b, 1e-9)
            assertEquals(read.drive.signal ?: -1.0, mine.drive.signal ?: -1.0, 1e-5)

            // The same track, point for point, with the head at the same place on it.
            assertEquals(read.origin, mine.origin, 1e-3)
            assertEquals(leg.track.length, told.track.length, 1e-6)
            assertEquals(told.distances.last() * ManualDriveTrack.UNITS, told.track.length, 1e-3)
            for (metres in -60..700 step 20) {
                val a = leg.track.at(read.origin + metres * ManualDriveTrack.UNITS)
                val b = told.track.at(mine.origin + metres * ManualDriveTrack.UNITS)
                assertTrue("$name at $metres m: $a, $b", abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01 && abs(a.z - b.z) < 0.01)
                assertEquals(leg.track.isInTunnel(read.origin + metres * 64.0), told.track.isInTunnel(mine.origin + metres * 64.0))
            }
            assertEquals(leg.train.cars, told.cars)
            assertEquals(leg.train.carPitch / ManualDriveTrack.UNITS, told.carPitchMetres, 0.0)
            assertEquals(leg.train.length / ManualDriveTrack.UNITS, told.lengthMetres, 0.0)
            assertEquals(leg.train.type, told.trainType)
        }
    }

    @Test fun aRunToldByGameCore_isDrivenToItsStop() {
        val run = runOf(curves)
        val drive = (run.takeOver() as ManualDriveLeg.TakeOver.Taken).drive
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
        assertEquals(ManualDriveLeg.TakeOver.TooFast, near.takeOver())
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
        assertNull("a number too large", ManualDriveTakeOver.parse(changed(name, "\"cars\":", "\"cars\":99999999999")))
        assertNull("a fraction", ManualDriveTakeOver.parse(changed(name, "\"trainId\":1", "\"trainId\":1.5")))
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
