package io.github.a91453.railwaygame

import android.media.AudioManager
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/** Decision 1972: what a followed train sounds like, against iOS decision 1968's numbers, and that it falls silent. */
class SpeedAcousticEngineTest {
    private val engine = SpeedAcousticEngine
    private val commuter = TrainAcoustics(TrainAcousticClass.COMMUTER)
    private val metro = TrainAcoustics(TrainAcousticClass.COMMUTER, isMetro = true)
    private val express = TrainAcoustics(TrainAcousticClass.LIMITED_EXPRESS)
    private val highSpeed = TrainAcoustics(TrainAcousticClass.HIGH_SPEED)
    private val tram = TrainAcoustics(TrainAcousticClass.MOUNTAIN_TRAM)
    private val diesel = TrainAcoustics(TrainAcousticClass.COMBUSTION)
    private val notNumbers = listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)

    private fun line(name: String, code: String = "", isHighSpeed: Boolean = false, isFreight: Boolean = false): LineSummary =
        bridgeLine(0, 1, highSpeed = isHighSpeed, name = name).copy(code = code, isFreight = isFreight)

    // region The five classes

    @Test
    fun aLinesNameAndKind_giveItsTrainsClass() {
        val cases = mapOf(
            line("南港－左營", isHighSpeed = true) to TrainAcousticClass.HIGH_SPEED,
            line("東海道新幹線") to TrainAcousticClass.HIGH_SPEED,
            line("Limited Express Azusa") to TrainAcousticClass.LIMITED_EXPRESS,
            line("普悠瑪") to TrainAcousticClass.LIMITED_EXPRESS,
            line("区間 山手") to TrainAcousticClass.COMMUTER,
            line("板南線 捷運") to TrainAcousticClass.COMMUTER,
            line("阿里山林業鐵路") to TrainAcousticClass.MOUNTAIN_TRAM,
            line("Danhai LRT") to TrainAcousticClass.MOUNTAIN_TRAM,
            line("路面電車 1") to TrainAcousticClass.MOUNTAIN_TRAM,
            line("集集線 柴聯") to TrainAcousticClass.COMBUSTION,
            line("Steam special") to TrainAcousticClass.COMBUSTION,
            line("貨物", isFreight = true) to TrainAcousticClass.COMBUSTION,
        )
        for ((line, kind) in cases) assertEquals(line.name, kind, TrainAcoustics.of(line, 4).kind)
        assertTrue(TrainAcoustics.of(line("板南線 捷運"), 4).isMetro)
        assertFalse(TrainAcoustics.of(line("区間 山手"), 4).isMetro)
        // Nothing known: by its length.
        assertEquals(TrainAcousticClass.COMMUTER, TrainAcoustics.of(null, 4).kind)
        assertEquals(TrainAcousticClass.LIMITED_EXPRESS, TrainAcoustics.of(null, 12).kind)
        assertEquals(5, TrainAcousticClass.entries.size)
    }

    @Test
    fun eachClassSingsItsOwnWay_andOneWithoutMotorsNotAtAll() {
        for (kmh in 0..320) assertEquals(TractionModulation.SILENT, engine.traction(diesel, kmh.toDouble(), TrainDrive.POWERING))
        for (train in listOf(commuter, metro, express, highSpeed, tram)) {
            assertEquals(0.0, engine.traction(train, 0.0, TrainDrive.POWERING).gain, 0.0)
            assertEquals(0.0, engine.traction(train, 60.0, TrainDrive.COASTING).gain, 0.0)
            val starting = engine.traction(train, 20.0, TrainDrive.POWERING)
            assertTrue(starting.gain > 0.8)
            assertTrue("$train fades with speed", engine.traction(train, 300.0, TrainDrive.POWERING).gain < starting.gain * 0.7)
            assertTrue("$train brakes lower", engine.traction(train, 20.0, TrainDrive.BRAKING).pitch < starting.pitch)
        }
        // The commuter's five gears: the pitch falls back at each change, the metro's never does.
        fun falls(train: TrainAcoustics) = (2..43).count {
            engine.traction(train, it + 1.0, TrainDrive.POWERING).pitch < engine.traction(train, it.toDouble(), TrainDrive.POWERING).pitch
        }
        assertEquals(4, falls(commuter))
        assertEquals(0, falls(metro))
    }

    @Test
    fun theVoice_takesTheTonesNearestTheSpeed_andGetsLouderWithIt() {
        fun voice(train: TrainAcoustics, kmh: Int, drive: TrainDrive = TrainDrive.POWERING) = MotorVoice.of(RunningAcoustics(kmh, train, drive = drive))
        assertNull(voice(commuter, 0))
        assertNull(voice(diesel, 60))
        assertNull(voice(commuter, 60, TrainDrive.COASTING))
        assertEquals(20, voice(commuter, 21)!!.tones.kmh)
        assertEquals("a high-speed train's motors turn slower", 30, voice(highSpeed, 75)!!.tones.kmh)
        assertTrue(MotorTones.BRAKE.contains(voice(commuter, 30, TrainDrive.BRAKING)!!.tones))
        assertTrue(voice(commuter, 30, TrainDrive.HOLDING)!!.gain < voice(commuter, 30)!!.gain * 0.4)
        for (train in listOf(commuter, metro, express, highSpeed, tram)) for (kmh in 1..360) {
            val voice = voice(train, kmh)!!
            assertTrue(voice.gain in 0.0..1.0 && voice.rate in 0.4..2.3)
        }
        for (set in MotorTones.POWER + MotorTones.BRAKE) assertTrue(set.hertz.size <= MotorTones.MOST)
    }

    @Test
    fun theTones_areTheToolsOwn() {
        val tool = StringsAndWiringTestSources.repositoryFile("tools/audio/make_game_audio.py").readText().substringAfter("MOTOR_TONES")
        val numbers = Regex("""-?\d+(\.\d+)?""").findAll(tool.take(6_000)).map { it.value.toDouble() }.toSet()
        for (set in MotorTones.POWER + MotorTones.BRAKE) for (hertz in set.hertz) assertTrue("$hertz Hz", hertz in numbers)
    }

    // endregion
    // region The blast

    @Test
    fun aBlast_isStruckInSixHundredths_andGoneAfterSixTenths_withNoStep() {
        for (outside in listOf(-1.0, 0.0, 0.6, 0.7) + notNumbers) assertEquals(0.0, engine.passingBlastEnvelope(outside, 1.0), 0.0)
        assertEquals(1.0, engine.passingBlastEnvelope(0.06, 1.0), 1e-9)
        assertTrue(engine.passingBlastEnvelope(0.3, 1.0) in 0.05..0.4)
        var last = 0.0
        for (step in 1..6_100) {
            val level = engine.passingBlastEnvelope(step / 10_000.0, 1.0)
            assertTrue(abs(level - last) < 0.004)
            if (step > 601) assertTrue(level <= last)
            last = level
        }
        for (wrong in notNumbers) assertEquals(0.0, engine.passingBlastEnvelope(0.06, wrong), 0.0)
        assertEquals(1.0, engine.passingBlastEnvelope(0.06, 9.0), 1e-9)
    }

    @Test
    fun aBlast_isHarderTheFaster_theNearer_andInATunnel_andFallsInPitch() {
        assertEquals(1.0, PassingBlast(165.0, 4.0).intensity, 1e-9)
        assertEquals(0.15, PassingBlast(12.0, 4.0).intensity, 1e-9)
        assertTrue(PassingBlast(60.0, 4.0).intensity > PassingBlast(60.0, 8.0).intensity)
        assertTrue(PassingBlast(60.0, 4.0, inTunnel = true).intensity > PassingBlast(60.0, 4.0).intensity)
        assertTrue(PassingBlast(160.0, 4.0).pitchFall < PassingBlast(40.0, 4.0).pitchFall)
        assertTrue(PassingBlast(40.0, 4.0).pitchFall < 1)
        for (wrong in notNumbers) {
            assertTrue(PassingBlast(wrong, wrong).intensity in 0.15..1.0)
            assertTrue(PassingBlast(wrong, wrong).pitch.isFinite() && PassingBlast(wrong, wrong).pitchFall.isFinite())
        }
    }

    private fun me(speed: Double = 30.0, x: Double = 0.0) = PassingTrain(1, x, 10.0, 0.0, 0.0, speed)
    private fun other(x: Double, id: Long = 2, z: Double = 4.0, yaw: Double = PI) = PassingTrain(id, x, 10.0, z, yaw)

    /** Trains met by one running at [speed] (they at 30 m/s) from 200 m apart, ten ticks a second, [clock] game seconds in one. */
    private fun meetings(speed: Double = 30.0, clock: Double = 1.0, ids: List<Long> = listOf(2), z: Double = 4.0, yaw: Double = PI): List<Double> {
        val detector = TrainPassingDetector()
        return (0..200).mapNotNull { tick ->
            val game = tick / 10.0 * clock
            val others = ids.map { other(200.0 + 40 * (it - 2) + cos(yaw) * 30 * game, it, z, yaw) }
            detector.step(me(speed, speed * game), others, game, tick / 10.0)?.let { tick / 10.0 }
        }
    }

    @Test
    fun aCrossing_blowsOnce_justBeforeTheNosesMeet() {
        val heard = meetings()
        assertEquals(1, heard.size)
        assertTrue("$heard", heard[0] in 2.9..3.4)
        assertEquals("even when one step jumps past it", 1, meetings(clock = 20.0).size)
    }

    @Test
    fun noBlast_forATrainThatStands_oneFarBeside_orOneGoingTheSameWay() {
        assertEquals(emptyList<Double>(), meetings(speed = 0.0))
        assertEquals(emptyList<Double>(), meetings(z = 20.0))
        assertEquals(emptyList<Double>(), meetings(yaw = 0.0))
    }

    @Test
    fun trainsMetTogether_areOneBlast_andTwoAreNeverNearerThanOneLasts() {
        val heard = meetings(ids = (2L..12L).toList())
        assertTrue(heard.size >= 3)
        for ((a, b) in heard.zipWithNext()) assertTrue("$a $b", b - a >= SpeedAcousticEngine.BLAST_SECONDS - 1e-9)
        assertEquals(1, meetings(ids = listOf(2, 2, 2)).size)
        val detector = TrainPassingDetector()
        assertNull(detector.step(null, listOf(other(10.0)), 0.0, 0.0))
        assertNull(detector.step(me(), listOf(other(Double.NaN)), 0.1, 0.1))
        assertNull(detector.step(me(), listOf(other(10.0)), Double.NaN, 0.2))
    }

    // endregion
    // region The joints

    private fun beats(distances: Iterable<Double>, kmh: Double = 80.0, kind: RailJointKind = RailJointKind.JOINTED_25M): List<Pair<Int, Double>> {
        val out = ArrayList<Pair<Int, Double>>()
        val cadence = RailJointCadence()
        for (distance in distances) cadence.advance(distance, kmh, kind) { beat, metres, strength, brightness ->
            assertTrue(strength in 0.0..1.0 && brightness in 0.0..1.0)
            out += beat to metres
        }
        return out
    }

    @Test
    fun aRail_isFourBeats_lockedToTheGround_whateverTheFrames() {
        val even = beats((0..100_000).map { it / 100.0 })
        assertEquals(40 * 4, even.size)
        assertEquals(listOf(0, 1, 2, 3), even.take(4).map { it.first })
        assertEquals(2.1, even[1].second - even[0].second, 1e-9)
        assertEquals(13.8, even[2].second - even[0].second, 1e-9)
        for (at in 4 until even.size) assertEquals(25.0, even[at].second - even[at - 4].second, 1e-6)
        // Sixty frames a second, ten, or a stutter: the very same beats.
        assertEquals(even, beats(generateSequence(0.0) { it + 0.37 }.takeWhile { it < 1_000 }.toList() + 1_000.0))
        assertEquals(even, beats(generateSequence(0.0) { it + 7.9 }.takeWhile { it < 1_000 }.toList() + 1_000.0))
    }

    @Test
    fun noBeat_atAStand_onWeldedRail_backwards_orAcrossAJump() {
        assertEquals(0, beats(List(1_000) { 50.0 }).size)
        assertEquals(0, beats((0..1_000).map { it.toDouble() }, kind = RailJointKind.WELDED).size)
        assertEquals(0, beats((1_000 downTo 0).map { it.toDouble() }).size)
        assertEquals(0, beats(listOf(0.0, 5_000.0)).size)
        assertEquals(0, beats(listOf(0.0, 100.0), kmh = Double.NaN).size)
        assertEquals(0, beats(listOf(0.0, 100.0), kmh = -20.0).size)
        assertEquals(0, beats(listOf(Double.NaN, 1.0, Double.POSITIVE_INFINITY)).size)
    }

    @Test
    fun onlyOrdinaryTrainsOnTheGround_runOnJointedRail() {
        fun joints(train: TrainAcoustics, section: TrackSection) = RunningAcoustics(80, train, section).joints
        for (train in listOf(commuter, express, tram, diesel)) assertEquals(RailJointKind.JOINTED_25M, joints(train, TrackSection.GROUND))
        for (train in listOf(highSpeed, metro)) assertEquals(RailJointKind.WELDED, joints(train, TrackSection.GROUND))
        for (section in TrackSection.entries - TrackSection.GROUND) assertEquals(RailJointKind.WELDED, joints(commuter, section))
        assertEquals(1.0, RailJointCadence.strengthAt(110.0), 1e-9)
        assertEquals(0.0, RailJointCadence.strengthAt(0.0), 0.0)
        assertTrue(RailJointCadence.brightnessAt(100.0) > RailJointCadence.brightnessAt(20.0))
    }

    private class Blow(val beat: Int, val metres: Double, val strength: Double, val brightness: Double)

    private fun RailJointCadence.blows(distance: Double, kmh: Double, kind: RailJointKind = RailJointKind.WELDED): List<Blow> {
        val out = ArrayList<Blow>()
        advance(distance, kmh, kind) { beat, metres, strength, brightness -> out += Blow(beat, metres, strength, brightness) }
        return out
    }

    @Test
    fun aTurnout_isOneDullBlow_onWeldedRailToo() {
        val cadence = RailJointCadence()
        cadence.blows(0.0, 45.0)
        cadence.markGap()
        // Twenty seconds at 45 km/h, sixty frames a second.
        val heard = (1..20 * 60).flatMap { cadence.blows(it * 12.5 / 60, 45.0) }
        assertEquals(listOf(-1), heard.map { it.beat })
        assertEquals(0.445, heard[0].strength, 1e-3)
        assertEquals(0.15, heard[0].brightness, 0.0)

        // On jointed rail it comes first, and the rail's own four beats are all there.
        val jointed = RailJointCadence()
        jointed.blows(0.0, 45.0, RailJointKind.JOINTED_25M)
        jointed.markGap()
        assertEquals(listOf(-1, 0, 1, 2, 3), jointed.blows(25.0, 45.0, RailJointKind.JOINTED_25M).map { it.beat })
        assertEquals(listOf(0, 1, 2, 3), jointed.blows(50.0, 45.0, RailJointKind.JOINTED_25M).map { it.beat })
    }

    @Test
    fun aTurnout_waitsForAStandingTrain_andIsForgottenAcrossAJump() {
        val cadence = RailJointCadence()
        cadence.blows(0.0, 0.0)
        cadence.markGap()
        repeat(100) { assertEquals(0, cadence.blows(0.0, 0.0).size) }
        assertEquals("no ground covered", 0, cadence.blows(0.0, 45.0).size)
        assertEquals("the first step off", listOf(-1), cadence.blows(0.1, 5.0).map { it.beat })
        assertEquals(0, cadence.blows(10.0, 45.0).size)

        cadence.markGap()
        assertEquals("200 m is still run", listOf(-1), cadence.blows(210.0, 45.0).map { it.beat })
        cadence.markGap()
        assertEquals("moved, not run", 0, cadence.blows(410.5, 45.0).size)
        assertEquals("nor made up for", 0, (1..100).sumOf { cadence.blows(410.5 + it, 45.0).size })
    }

    @Test
    fun aTurnoutIsHeard_from10Kmh_andNotTwiceIn1200Milliseconds() {
        val gate = TurnoutCrossingGate()
        assertFalse("the first look", gate.step(1, 7, 45.0, 10.0))
        assertFalse("none crossed", gate.step(1, 7, 45.0, 10.1))
        assertFalse("9 km/h", gate.step(1, 8, 9.0, 10.2))
        assertFalse("not made up for", gate.step(1, 8, 45.0, 10.3))
        assertTrue("10 km/h", gate.step(1, 9, 10.0, 10.4))
        assertFalse("1.1 s later", gate.step(1, 10, 45.0, 11.5))
        assertFalse("not made up for", gate.step(1, 10, 45.0, 11.7))
        assertTrue(gate.step(1, 11, 45.0, 20.0))
        assertTrue("1.2 s later", gate.step(1, 12, 45.0, 21.2))
        assertTrue("two at once are one", gate.step(1, 14, 45.0, 30.0))
        assertFalse(gate.step(1, 14, 45.0, 40.0))
        for (wrong in notNumbers) assertFalse("$wrong", gate.step(1, 15, 45.0, wrong))
        assertFalse(gate.step(1, 16, Double.NaN, 50.0))
        assertFalse("a game loaded", gate.step(1, 3, 45.0, 51.0))
        assertTrue(gate.step(1, 4, 45.0, 52.0))
    }

    @Test
    fun anotherTrainFollowed_isNotHeardAtFirst() {
        val gate = TurnoutCrossingGate()
        gate.step(1, 0, 45.0, 0.0)
        assertTrue(gate.step(1, 1, 45.0, 1.0))
        assertFalse("another train", gate.step(2, 30, 45.0, 10.0))
        assertTrue(gate.step(2, 31, 45.0, 10.1))
        assertFalse("back again", gate.step(1, 5, 45.0, 10.2))
        assertFalse("the other's was just heard", gate.step(1, 6, 45.0, 10.3))
        assertTrue(gate.step(1, 7, 45.0, 20.0))
        assertFalse("none", gate.step(null, 6, 45.0, 21.0))
        assertFalse("and again", gate.step(1, 7, 45.0, 22.0))
        assertTrue(gate.step(1, 8, 45.0, 22.1))
    }

    // endregion
    // region Wind, tunnels and bridges

    @Test
    fun theWind_growsWithTheSquareOfTheSpeed_andTheCabKeepsItOut() {
        val open = TrackAcousticSurface.BALLAST_OPEN
        for (kmh in listOf(-300.0, 0.0, 60.0) + notNumbers) assertEquals(0.0, engine.windGain(kmh, open, false), 0.0)
        val quarter = engine.windGain(120.0, open, false)
        assertEquals("twice the speed over 60 is four times the wind", 4 * quarter, engine.windGain(180.0, open, false), 1e-9)
        assertEquals(engine.windGain(300.0, open, false), engine.windGain(900.0, open, false), 0.0)
        assertTrue(engine.windGain(200.0, TrackAcousticSurface.LONG_TUNNEL, false) > engine.windGain(200.0, open, false))
        // On a clear day the cab is a cab, not the open air; and rain is heard as much less in it.
        for (hazard in listOf(0.0, 0.4, 1.0)) {
            assertEquals(0.6, engine.windGain(150.0, open, true, hazard) / engine.windGain(150.0, open, false, hazard), 1e-9)
        }
        assertTrue(engine.windGain(150.0, open, true, 1.0) > engine.windGain(150.0, open, true, 0.0))
        val tunnel = TrackAcousticSurface.LONG_TUNNEL
        assertEquals("no rain in a tunnel", engine.windGain(150.0, tunnel, false), engine.windGain(150.0, tunnel, false, 1.0), 0.0)
    }

    @Test
    fun onlyATunnelRings_onlyASteelBridgeBooms_andNeitherStandingStill() {
        for (surface in TrackAcousticSurface.entries) for (inCab in listOf(false, true)) {
            val still = engine.structure(surface, 0.0, inCab)
            assertEquals(0.0, still.tunnelResonance + still.bridgeBoom, 0.0)
            var last = still
            for (kmh in 1..360) {
                val now = engine.structure(surface, kmh.toDouble(), inCab)
                assertTrue(now.tunnelResonance >= last.tunnelResonance && now.bridgeBoom >= last.bridgeBoom)
                assertTrue(now.tunnelResonance <= 1 && now.bridgeBoom <= 1)
                last = now
            }
            assertEquals(!surface.isOpenAir, last.tunnelResonance > 0)
            assertEquals(surface == TrackAcousticSurface.STEEL_BRIDGE, last.bridgeBoom > 0)
            for (wrong in notNumbers + -50.0) assertEquals(0.0, engine.structure(surface, wrong, inCab).bridgeBoom, 0.0)
        }
        fun lowPass(section: TrackSection, inCab: Boolean) =
            RunningAcoustics(100, commuter, section, inCab = inCab).let { engine.structure(it.surface, 100.0, inCab).lowPassHz }
        assertTrue(lowPass(TrackSection.TUNNEL, false) < lowPass(TrackSection.GROUND, false))
        for (section in TrackSection.entries) assertTrue(lowPass(section, true) < lowPass(section, false))
    }

    @Test
    fun aTunnelsPulse_isForFastTrains_goingIn_andSofterComingOut() {
        assertEquals(0.0, engine.tunnelPulse(TrackAcousticSurface.LONG_TUNNEL, 120.0), 0.0)
        assertEquals(1.0, engine.tunnelPulse(TrackAcousticSurface.LONG_TUNNEL, 300.0), 0.0)
        assertEquals(0.7, engine.tunnelPulse(TrackAcousticSurface.LONG_TUNNEL, 300.0, inCab = true), 1e-9)
        assertEquals(0.0, engine.tunnelPulse(TrackAcousticSurface.METRO_TUNNEL, 200.0), 0.0)
        for (wrong in notNumbers) assertEquals(0.0, engine.tunnelPulse(TrackAcousticSurface.LONG_TUNNEL, wrong), 0.0)

        val tracker = RideSoundTracker()
        val pulses = (0..60).map { tick ->
            val section = if (tick in 20..39) TrackSection.TUNNEL else TrackSection.GROUND
            tracker.step(me(300 / 3.6), highSpeed, section, emptyList(), false, 1, tick / 10.0, tick / 10.0)!!.portal
        }
        assertEquals(mapOf(20 to 1.0, 40 to 0.6), pulses.withIndex().filter { it.value > 0 }.associate { it.index to it.value })
    }

    @Test
    fun theNoseGoesThroughAPortal_beforeTheCarDoes() {
        val tracker = RideSoundTracker()
        val seen = listOf(
            TunnelVisibility.VISIBLE to false, TunnelVisibility.PARTIAL to true, TunnelVisibility.PARTIAL to true,
            TunnelVisibility.HIDDEN to true, TunnelVisibility.PARTIAL to false, TunnelVisibility.VISIBLE to false, null to false,
        )
        for ((car, isIn) in seen) assertEquals("$car", isIn, tracker.isNoseInTunnel(car))
    }

    // endregion
    // region The ride

    @Test
    fun theDrive_isReadFromASpeedToldOnceASecond() {
        val tracker = RideSoundTracker()
        fun drive(at: Int, speed: Double) =
            tracker.step(me(speed), commuter, TrackSection.GROUND, emptyList(), false, 1, at / 10.0, at / 10.0)!!.running!!.drive
        var speed = 10.0
        val drives = (0..200).map { tick ->
            if (tick % 10 == 0) speed += when (tick) { in 1..50 -> 0.8; in 51..100 -> 0.0; in 101..150 -> -0.05; else -> if (tick > 150) -0.9 else 0.0 }
            drive(tick, speed)
        }
        assertEquals(setOf(TrainDrive.POWERING), drives.subList(12, 50).toSet())
        assertEquals(TrainDrive.HOLDING, drives[95])
        assertEquals(setOf(TrainDrive.COASTING), drives.subList(125, 150).toSet())
        assertEquals(setOf(TrainDrive.BRAKING), drives.subList(170, 200).toSet())
    }

    @Test
    fun paused_tooFast_orWithNoTrain_thereIsNoSound() {
        val tracker = RideSoundTracker()
        fun sound(clock: Int, me: PassingTrain? = me()) = tracker.step(me, commuter, TrackSection.GROUND, emptyList(), false, clock, 1.0, 1.0)
        assertNotNull(sound(1))
        assertNotNull(sound(60))
        assertNull(sound(0))
        assertNull(sound(600))
        assertNull(sound(1, null))
        for (wrong in notNumbers + -5.0) assertEquals(0, sound(1, me(wrong))!!.running!!.speedKmh.coerceAtMost(0))
        assertEquals(0, sound(1, me(-5.0))!!.running!!.speedKmh)
    }

    /** Decision 1984: whether train [id], which has crossed [crossed] turnouts by [now], is heard running over one. */
    private fun RideSoundTracker.gap(crossed: Int, now: Double, kmh: Double = 45.0, id: Long = 1, clock: Int = 1): Boolean? =
        step(
            PassingTrain(id, 0.0, 10.0, 0.0, 0.0, kmh / 3.6), metro, TrackSection.GROUND, emptyList(), false, clock, now, now,
            turnoutsCrossed = crossed,
        )?.turnoutGap

    @Test
    fun aTurnoutTheTrainRunsOver_isHeardOnce_from10Kmh_andTheFirstLookOnlyCounts() {
        val tracker = RideSoundTracker()
        assertEquals("the first look", false, tracker.gap(7, 10.0))
        assertEquals("none crossed", false, tracker.gap(7, 10.1))
        assertEquals(true, tracker.gap(8, 10.2))
        assertEquals("only once", false, tracker.gap(8, 10.3))
        assertEquals("9 km/h", false, tracker.gap(9, 20.0, kmh = 9.0))
        assertEquals("not made up for", false, tracker.gap(9, 20.1))
        assertEquals("10 km/h", true, tracker.gap(10, 20.2, kmh = 10.0))
        // A caller that tells no count hears none.
        assertFalse(tracker.step(me(), metro, TrackSection.GROUND, emptyList(), false, 1, 30.0, 30.0)!!.turnoutGap)
    }

    @Test
    fun twoTurnouts_within1200Milliseconds_areHeardAsOne() {
        val tracker = RideSoundTracker()
        tracker.gap(0, 9.9)
        assertEquals(true, tracker.gap(1, 10.0))
        assertEquals("1.1 s later", false, tracker.gap(2, 11.1))
        assertEquals("not made up for", false, tracker.gap(2, 11.3))
        assertEquals("the rest runs from the last one heard", true, tracker.gap(3, 11.4))
        assertEquals("1.2 s later", true, tracker.gap(4, 12.6))
    }

    @Test
    fun turnoutsCrossedUnheard_areNotMadeUpFor() {
        val unheard = mapOf<String, RideSoundTracker.(Double) -> Unit>(
            "paused" to { now -> assertNull(gap(5, now, clock = 0)) },
            "past 60 times" to { now -> assertNull(gap(5, now, clock = 120)) },
            "backwards" to { now -> assertNull(gap(5, now, clock = -1)) },
            "no train" to { now ->
                assertNull(step(null, metro, TrackSection.GROUND, emptyList(), false, 1, now, now, turnoutsCrossed = 5))
            },
            "the map closed" to { reset() },
        )
        for ((why, happens) in unheard) {
            val tracker = RideSoundTracker()
            tracker.gap(3, 10.0)
            assertEquals(why, true, tracker.gap(4, 10.1))
            tracker.happens(20.0)
            assertEquals("$why, then heard again", false, tracker.gap(6, 30.0))
            assertEquals(why, false, tracker.gap(6, 30.1))
            assertEquals("$why, and the next one", true, tracker.gap(7, 30.2))
        }
    }

    @Test
    fun theRestBetweenTwoTurnouts_runsOnWhicheverTrainIsFollowed() {
        val tracker = RideSoundTracker()
        tracker.gap(0, 9.9)
        assertEquals(true, tracker.gap(1, 10.0))
        assertEquals("another train", false, tracker.gap(30, 10.4, id = 2))
        assertEquals("0.5 s after the other's", false, tracker.gap(31, 10.5, id = 2))
        assertEquals("not made up for", false, tracker.gap(31, 11.3, id = 2))
        assertEquals("1.4 s after it", true, tracker.gap(32, 11.4, id = 2))

        // Nor does letting go of the train, or a pause, cut it short.
        tracker.reset()
        assertNull(tracker.gap(32, 11.5, id = 2, clock = 0))
        assertEquals(false, tracker.gap(32, 11.6, id = 2))
        assertEquals("0.3 s", false, tracker.gap(33, 11.7, id = 2))
        assertEquals("1.2 s", true, tracker.gap(34, 12.6, id = 2))
    }

    // endregion
    // region The samples

    private fun heard(synth: SpeedAcousticSynth, seconds: Double = 1.0): FloatArray =
        FloatArray((48_000 * seconds).toInt()).also(synth::render)

    private fun loudness(samples: FloatArray) = sqrt(samples.sumOf { it.toDouble() * it } / samples.size)

    private fun settled(running: RunningAcoustics, volume: Double = 0.35) =
        SpeedAcousticSynth(48_000).apply { mix = SpeedAcousticMix.of(running, volume) }.also { heard(it, 3.0) }

    @Test
    fun aStandingTrain_andOneNotAsked_areExactlySilent() {
        assertTrue(heard(SpeedAcousticSynth(48_000)).all { it == 0f })
        val standing = settled(RunningAcoustics(0, commuter), 1.0)
        assertTrue(loudness(heard(standing)) < 1e-4)
    }

    @Test
    fun whateverGoesIn_noSampleIsPastTheCeiling_orNotANumber() {
        val wild = notNumbers + listOf(-1e9, 1e9, 500.0)
        val synth = SpeedAcousticSynth(-1)
        for (value in wild) {
            synth.mix = SpeedAcousticMix(
                value, RailJointKind.JOINTED_25M, value, value, value, value, MotorVoice(MotorTones.POWER[5], value, value), 1.0,
            )
            synth.strikeBlast(PassingBlast(value, value))
            synth.strikePortal(1.0)
            assertTrue(heard(synth, 0.7).all { it.isFinite() && abs(it) <= SpeedAcousticEngine.CEILING })
        }
        for (value in wild) assertTrue(abs(engine.softLimit(value)) <= SpeedAcousticEngine.CEILING)
        assertEquals(0.4, engine.softLimit(0.4), 0.0)
    }

    @Test
    fun speedMakesItLouder_aBlastLouderStill_andTheVolumeTurnsItOff() {
        val slow = loudness(heard(settled(RunningAcoustics(80, highSpeed, TrackSection.VIADUCT))))
        val fast = settled(RunningAcoustics(300, highSpeed, TrackSection.VIADUCT))
        val steady = loudness(heard(fast))
        assertTrue("$slow $steady", steady > slow * 1.5)
        assertTrue("under the music", steady < 0.2)
        fast.strikeBlast(PassingBlast(165.0, 4.0))
        assertTrue(loudness(heard(fast, 0.3)) > steady * 1.3)
        fast.mix = SpeedAcousticMix.SILENT
        assertTrue(loudness(heard(fast, 1.5).copyOfRange(24_000, 72_000)) < 1e-4)
        assertTrue(fast.isSilent)
        assertTrue(heard(fast).all { it == 0f })
    }

    @Test
    fun aTurnout_soundsOnce_lowAndUnderTheCeiling() {
        fun synth() = SpeedAcousticSynth(48_000).apply {
            // The joints alone: no wind, no motors.
            mix = SpeedAcousticMix(speedKmh = 45.0, joints = RailJointKind.WELDED, volume = 1.0)
        }.also { heard(it, 3.0) }
        assertTrue("welded rail", heard(synth()).all { it == 0f })
        val struck = synth().apply { strikeGap() }
        val blow = heard(struck, 0.2)
        assertTrue(loudness(blow) > 0.01)
        assertTrue(blow.all { abs(it) <= SpeedAcousticEngine.CEILING })
        fun power(hertz: Double): Double {
            var a = 0.0
            var b = 0.0
            for ((at, sample) in blow.withIndex()) {
                a += sample * cos(2 * PI * hertz * at / 48_000)
                b += sample * sin(2 * PI * hertz * at / 48_000)
            }
            return a * a + b * b
        }
        assertTrue("the thud, hardly the ring", power(180.0) > 20 * power(640.0))
        heard(struck, 1.0)
        assertTrue("only once", loudness(heard(struck, 5.0)) < 1e-6)

        // With everything else at its loudest it is still held under the ceiling.
        val loudest = settled(RunningAcoustics(320, highSpeed, TrackSection.TUNNEL, TrainDrive.POWERING), 1.0)
        loudest.strikeBlast(PassingBlast(165.0, 4.0, inTunnel = true))
        loudest.strikePortal(1.0)
        repeat(20) {
            loudest.strikeGap()
            assertTrue(heard(loudest, 0.05).all { it.isFinite() && abs(it) <= SpeedAcousticEngine.CEILING })
        }
    }

    @Test
    fun theMotors_areHeardAtTheirOwnPitch() {
        // 30 km/h powering sounds a real train's 740 Hz, times the class's own pitch.
        val running = RunningAcoustics(30, commuter, TrackSection.VIADUCT, TrainDrive.POWERING)
        val samples = heard(settled(running, 1.0))
        fun power(hertz: Double): Double {
            var a = 0.0
            var b = 0.0
            for ((at, sample) in samples.withIndex()) {
                a += sample * cos(2 * PI * hertz * at / 48_000)
                b += sample * sin(2 * PI * hertz * at / 48_000)
            }
            return a * a + b * b
        }
        val tone = 740 * MotorVoice.of(running)!!.rate
        val strongest = (-6..6).maxOf { power(tone + it) }
        assertTrue(strongest > 100 * power(tone * 1.31))
    }

    // endregion
    // region The thread and the switch

    private class Sink(private val onWrite: () -> Unit = {}) : TrainSoundSink {
        override val sampleRate = 8_000
        val chunks = LinkedBlockingQueue<ShortArray>()
        @Volatile var closes = 0
        override fun write(samples: ShortArray) {
            onWrite()
            chunks.put(samples.copyOf())
            Thread.sleep(1)
        }
        override fun close() {
            closes += 1
        }
    }

    private val loud = SpeedAcousticMix.of(RunningAcoustics(200, highSpeed, TrackSection.TUNNEL), 1.0)

    private fun threads() = Thread.getAllStackTraces().keys.count { it.name == TrainSoundVoice.THREAD_NAME && it.isAlive }

    private fun waitFor(what: String, isSo: () -> Boolean) {
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!isSo()) {
            assertTrue(what, System.nanoTime() < until)
            Thread.sleep(2)
        }
    }

    @Test
    fun silenced_theSoundStopsAtOnce_itsThreadEnds_andItMayPlayAgain() {
        val sinks = LinkedBlockingQueue<Sink>()
        val voice = TrainSoundVoice(open = { Sink().also(sinks::put) })
        voice.play(SpeedAcousticMix.SILENT)
        assertEquals("nothing to play starts nothing", 0, threads())
        repeat(3) {
            voice.play(loud)
            voice.play(loud)
            val sink = sinks.poll(10, TimeUnit.SECONDS)!!
            waitFor("it sounds") { sink.chunks.any { chunk -> chunk.any { it.toInt() != 0 } } }
            voice.silence()
            waitFor("it closes") { sink.closes == 1 }
            val written = sink.chunks.size
            Thread.sleep(20)
            assertEquals("not a sample after it", written, sink.chunks.size)
            waitFor("no thread is left") { threads() == 0 }
        }
        voice.play(loud)
        voice.release()
        waitFor("released") { threads() == 0 }
        voice.play(loud)
        assertEquals(0, threads())
    }

    @Test
    fun fadedOut_itsThreadEndsByItself_andSoItDoesWhenTheGameStopsTelling() {
        val sink = Sink()
        val voice = TrainSoundVoice(open = { sink })
        voice.play(loud)
        waitFor("it sounds") { sink.chunks.size > 5 }
        voice.play(SpeedAcousticMix.SILENT)
        waitFor("faded") { threads() == 0 && sink.closes == 1 }

        val clock = java.util.concurrent.atomic.AtomicLong()
        val left = Sink()
        val hung = TrainSoundVoice(open = { left }, nanoTime = clock::get)
        hung.play(loud)
        waitFor("it sounds") { left.chunks.size > 5 }
        clock.set(3_000_000_000)
        waitFor("left alone it ends") { threads() == 0 && left.closes == 1 }
    }

    @Test
    fun aDeviceThatCannotPlay_isTriedThreeTimesMore_untilTheNextSilence() {
        val opened = AtomicInteger()
        val failures = AtomicInteger()
        val voice = TrainSoundVoice(
            open = {
                opened.incrementAndGet()
                Sink { throw java.io.IOException("no") }
            },
            failed = { failures.incrementAndGet() },
            firstWaitMillis = 1,
        )
        voice.play(loud)
        waitFor("it fails") { failures.get() == 1 && threads() == 0 }
        repeat(20) { voice.play(loud) }
        Thread.sleep(20)
        assertEquals(4, opened.get())
        voice.silence()
        voice.play(loud)
        waitFor("tried again") { failures.get() == 2 }
        assertEquals(8, opened.get())
    }

    @Test
    fun aTurnout_reachesTheThread_andSoundsOnce() {
        val sink = Sink()
        val voice = TrainSoundVoice(open = { sink })
        voice.strikeGap()
        assertEquals("nothing plays, nothing starts", 0, threads())
        // The joints alone, on welded rail: not a sound but the turnout's.
        val rolling = SpeedAcousticMix(speedKmh = 45.0, joints = RailJointKind.WELDED, volume = 1.0)
        fun isQuiet(chunk: ShortArray) = chunk.all { it.toInt() == 0 }
        fun next(count: Int) = List(count) {
            voice.play(rolling)
            sink.chunks.poll(10, TimeUnit.SECONDS)!!
        }
        try {
            assertTrue("welded rail", next(50).all(::isQuiet))
            repeat(2) {
                sink.chunks.clear()
                voice.strikeGap()
                val written = sink.chunks.size
                val heard = next(written + 200)
                val struck = heard.indexOfFirst { !isQuiet(it) }
                assertTrue("in the next chunk: $struck of $written", struck in 0..written + 2)
                assertTrue("a thud", heard.maxOf { chunk -> chunk.maxOf { abs(it.toInt()) } } > 300)
                assertTrue("and only one", heard.drop(struck + 60).all(::isQuiet))
            }
        } finally {
            voice.release()
        }
        waitFor("released") { threads() == 0 }
    }

    private class Train : TrainSoundOutput {
        var mix: SpeedAcousticMix? = null
        var blasts = 0
        var portals = 0
        var gaps = 0
        var releases = 0
        val volume: Double get() = mix?.volume ?: 0.0
        override fun play(mix: SpeedAcousticMix) {
            this.mix = mix
        }
        override fun strikeBlast(blast: PassingBlast) {
            blasts += 1
        }
        override fun strikePortal(strength: Double) {
            portals += 1
        }
        override fun strikeGap() {
            gaps += 1
        }
        override fun silence() {
            mix = null
        }
        override fun release() {
            mix = null
            releases += 1
        }
    }

    private val train = Train()
    private val saved = ArrayList<MusicSettings>()
    private val requests = mutableListOf<FocusUse>()
    private lateinit var focusChanged: (Int) -> Unit
    private val riding = RideSound(RunningAcoustics(100, commuter))

    private fun audio(music: MusicSettings = MusicSettings()) = AudioEngine(
        music, {},
        object : MusicOutput {
            override fun play() = Unit
            override fun pause() = Unit
            override fun setGain(gain: Float) = Unit
            override fun release() = Unit
        },
        saveTrainSounds = saved::add,
        trainOutput = train,
    ) { changed ->
        focusChanged = changed
        object : MusicFocusSource {
            override fun request(use: FocusUse): MusicFocus = MusicFocus.HELD.also { requests += use }
            override fun abandon() = Unit
        }
    }

    @Test
    fun theTrainIsHeard_onlyInFront_switchedOn_andFollowed() {
        val audio = audio()
        audio.ride(riding)
        assertNull("not in front", train.mix)
        audio.setInFront(true)
        assertEquals(0.35, train.volume, 1e-6)
        audio.setInFront(false)
        assertNull("in the background", train.mix)
        audio.ride(riding.copy(blast = PassingBlast(60.0, 4.0), portal = 1.0))
        assertEquals("nothing strikes unheard", 0, train.blasts + train.portals)
        audio.setInFront(true)
        audio.ride(riding.copy(blast = PassingBlast(60.0, 4.0), portal = 1.0))
        assertEquals(2, train.blasts + train.portals)
        audio.ride(null)
        assertEquals("it fades", 0.0, train.volume, 0.0)
        assertNotNull(train.mix)

        audio.ride(riding)
        audio.setTrainVolume(0.5f)
        assertEquals(0.175, train.volume, 1e-6)
        audio.setTrainSoundsOn(false)
        assertNull(train.mix)
        audio.setTrainSoundsOn(true)
        audio.setTrainVolume(0f)
        assertNull(train.mix)
        assertEquals(listOf(0.5f, 0.5f, 0.5f, 0f), saved.map { it.volume })
        audio.setTrainVolume(1f)
        audio.release()
        audio.ride(riding)
        assertNull(train.mix)
        assertEquals(1, train.releases)
    }

    @Test
    fun aCallOrAnotherApp_silencesTheTrain_andSomethingShortTurnsItDown() {
        val audio = audio()
        audio.setInFront(true)
        audio.ride(riding)
        focusChanged(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)
        assertEquals(0.105, train.volume, 1e-6)
        focusChanged(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
        assertNull(train.mix)
        focusChanged(AudioManager.AUDIOFOCUS_GAIN)
        assertEquals(0.35, train.volume, 1e-6)
        focusChanged(AudioManager.AUDIOFOCUS_LOSS)
        assertNull(train.mix)
        audio.ride(riding.copy(blast = PassingBlast(60.0, 4.0)))
        assertEquals(0, train.blasts)
        assertNull(train.mix)
    }

    @Test
    fun aTurnout_isToldToTheVoice_onlyWhileTheTrainIsHeard() {
        val audio = audio()
        val crossing = riding.copy(turnoutGap = true)
        audio.ride(crossing)
        assertEquals("not in front", 0, train.gaps)
        audio.setInFront(true)
        audio.ride(crossing)
        assertEquals(1, train.gaps)
        audio.ride(riding)
        audio.ride(null)
        assertEquals("none crossed", 1, train.gaps)
        audio.setInFront(false)
        audio.ride(crossing)
        audio.setInFront(true)
        audio.setTrainSoundsOn(false)
        audio.ride(crossing)
        audio.setTrainSoundsOn(true)
        audio.setTrainVolume(0f)
        audio.ride(crossing)
        audio.setTrainVolume(1f)
        focusChanged(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
        audio.ride(crossing)
        focusChanged(AudioManager.AUDIOFOCUS_GAIN)
        audio.ride(riding)
        assertEquals("in the background, switched off, at no volume, in a call: never, nor later", 1, train.gaps)
        audio.ride(crossing)
        assertEquals(2, train.gaps)
        audio.release()
        audio.ride(crossing)
        assertEquals("released", 2, train.gaps)
    }

    @Test
    fun withTheMusicOff_theTrainIsHeard_andThePlayersOwnMusicIsNotStopped() {
        val audio = audio(MusicSettings(on = false))
        audio.setInFront(true)
        audio.ride(riding)
        assertEquals(0.35, train.volume, 1e-6)
        assertEquals("their music goes on, more quietly (decision 2615)", listOf(FocusUse.EFFECTS), requests)
    }

    @Test
    fun theMapTellsTheSound_andStopsWhenItStopsDrawing() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.substringAfter("    fun pause() {").substringBefore("\n    }\n").contains("silenceRide()"))
        assertTrue(map.substringAfter("private fun silenceRide() {").substringBefore("\n    }\n").contains("onRideSound(null)"))
        assertTrue(map.substringAfter("fun updateFrame(").substringBefore("\n    }\n").contains("stepRideSound(frame)"))
        // Decision 1984: the turnouts it crossed, and none owed once it is not heard.
        val step = map.substringAfter("private fun stepRideSound(").substringBefore("\n    }\n")
        assertTrue(step.substringAfter("rideSound.step(").contains("turnoutsCrossed = state.turnoutsCrossed,"))
        assertTrue(step.substringBefore("rideSound.step(").contains("silenceRide()"))
        assertTrue(map.substringAfter("private fun silenceRide() {").substringBefore("\n    }\n").contains("rideSound.reset()"))
        assertTrue(map.substringAfter("    fun destroy() {").substringBefore("\n    }\n").contains("pause()"))
        assertTrue(StringsAndWiringTestSources.source("GameScreen.kt").contains("onRideSound = { sound -> audio?.ride(sound) }"))
        for (file in listOf("SpeedAcousticEngine.kt", "TrainSoundVoice.kt", "SpeedSense3D.kt", "RailTracks3D.kt")) {
            assertFalse(file, StringsAndWiringTestSources.source(file).contains(Regex("""^import (android|androidx|com\.google)\.""", RegexOption.MULTILINE)))
        }
    }

    // endregion
}
