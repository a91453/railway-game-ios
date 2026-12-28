package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Coming
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Invariant
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Junction
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Light
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Placement
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.QueueClass
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.State
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Vehicle
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Violation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Decision 2345: the queue at a signal and Taiwan's scooter box, the same tests
 * as iOS's `Map3DTrafficSignalQueueTests` and the same golden table, which
 * iOS's code gave.
 */
class Map3DTrafficSignalQueueEngineTest {
    private val queue = Map3DTrafficSignalQueueEngine

    private fun junction(
        region: StreetRegion = StreetRegion.TAIWAN, kind: RoadKind = RoadKind.PRIMARY, width: Double = 3.2,
        light: Light = Light.RED, elapsed: Double = 0.0,
    ) = Junction(region, kind, laneWidth = width, crosswalkStart = 100.0, speed = 11.0, light = light, elapsed = elapsed)

    private val car = Vehicle(QueueClass.CAR)

    private fun scooters(count: Int) = List(count) { Vehicle(QueueClass.SCOOTER) }

    private fun assertDelays(expected: List<Double>, placed: List<Placement>, within: Double = 1e-9) {
        assertEquals(expected.size, placed.size)
        for ((delay, one) in expected.zip(placed)) assertEquals("${one.index}", delay, one.launchDelaySeconds, within)
    }

    // region The classes

    @Test
    fun eachClassStandsAndGoesAsItsKind() {
        fun check(kind: QueueClass, vararg values: Double) =
            assertEquals(values.toList(), listOf(kind.stoppingGap, kind.reactionDelay, kind.firstStartDelay, kind.defaultHalfLength))
        check(QueueClass.SCOOTER, 0.8, 0.3, 0.6, 0.9)
        check(QueueClass.CAR, 2.0, 0.8, 1.0, 2.2)
        check(QueueClass.HEAVY, 3.0, 1.2, 1.4, 5.2)
        assertEquals(listOf(3.0, 2.2), listOf(Map3DTrafficSignalQueueEngine.BRAKING, Map3DTrafficSignalQueueEngine.PULLING))
        assertEquals(6.04, Vehicle(QueueClass.HEAVY, halfLength = 6.04).halfLength, 0.0)
    }

    @Test
    fun everyStreetModelHasItsClass() {
        val heavy = setOf("bus", "lowFloorBus", "coachBus", "midiBus", "doubleDecker", "minibus", "garbageTruck", "recyclingTruck")
        for (model in StreetModel.entries) {
            val expected = if (model.swiftName in heavy) QueueClass.HEAVY else if (model.isScooter) QueueClass.SCOOTER else QueueClass.CAR
            assertEquals(model.swiftName, expected, queue.queueClass(model))
        }
        // iOS's that are not drawn here.
        for (name in listOf("garbageTruck", "recyclingTruck")) assertEquals(name, QueueClass.HEAVY, queue.queueClass(name))
        for (name in listOf("walking", "standing", "commuterWalking", "commuterStanding")) assertNull(name, queue.queueClass(name))
        val lorries = setOf(SpecialKind.FIRE_TRUCK, SpecialKind.BOX_TRUCK, SpecialKind.SEMI_FLATBED, SpecialKind.TOW_TRUCK, SpecialKind.DUMP_TRUCK)
        for (kind in lorries + listOf(SpecialKind.AMBULANCE, SpecialKind.LOGISTICS_VAN, SpecialKind.SEDAN_FAR, SpecialKind.COMPACT_FAR)) {
            assertEquals(kind.meshKey, if (kind in lorries) QueueClass.HEAVY else QueueClass.CAR, queue.queueClass(kind))
        }
    }

    // endregion

    // region Flow

    @Test
    fun theMeanReactionIsTheMixs() {
        assertEquals(3.1 / 4, queue.averageReactionDelay(listOf(QueueClass.SCOOTER, QueueClass.CAR, QueueClass.HEAVY, QueueClass.CAR)), 1e-12)
        assertEquals(0.8, queue.averageReactionDelay(emptyList()), 0.0)
    }

    /** What a cycle brings at the headway is over the line before the shorter green ends, so nobody is left for the next. */
    @Test
    fun aGreenClearsWhatACycleBrings() {
        val (scooter, car, heavy) = QueueClass.entries
        val mixes = listOf(listOf(scooter), listOf(car), listOf(heavy), listOf(scooter, car), listOf(scooter, scooter, car, heavy), listOf(heavy, car, car))
        for (region in listOf(StreetRegion.TAIWAN, StreetRegion.HONG_KONG)) for (speed in listOf(4.5, 8.0, 11.0, 15.0)) for (mix in mixes) {
            val count = (70 / queue.effectiveHeadway(speed, mix)).toInt()
            assertTrue(count > 0)
            val at = junction(region, light = Light.GREEN, elapsed = 28.0).copy(speed = speed)
            val placed = queue.solve(List(count) { Vehicle(mix[it % mix.size]) }, at)
            assertEquals(count, placed.size)
            for (one in placed) assertTrue("$region $speed $mix ${one.index}", one.distanceToStopLine < 0)
        }
    }

    // endregion

    // region Amber

    @Test
    fun aVehicleThatCannotStopGoesOnAtAmber() {
        // 12 m/s needs 24 m.
        assertFalse(queue.shouldProceedOnYellow(12.0, 24.0))
        assertFalse(queue.shouldProceedOnYellow(12.0, 24.001))
        assertTrue(queue.shouldProceedOnYellow(12.0, 23.999))
        assertFalse(queue.shouldProceedOnYellow(0.0, 0.001))
        assertTrue(queue.shouldProceedOnYellow(0.0, 0.0))
        assertTrue(queue.shouldProceedOnYellow(0.0, -1.0))
        assertFalse(queue.shouldProceedOnYellow(12.0, 13.0, braking = 6.0))
    }

    @Test
    fun nobodyPassesOneThatStoppedAtAmber() {
        // The cars' line is at 94. The first is 6 m from it, the second could
        // stop; the third could not, but the second is in its way.
        val fleet = listOf(6.0 to 12.0, 30.0 to 12.0, 40.0 to 20.0).map { (away, speed) -> car.copy(coming = Coming(94 - away - 2.2, speed)) }
        val placed = queue.solve(fleet, junction(light = Light.AMBER, elapsed = 1.0))
        assertEquals(listOf(State.PROCEEDING, State.WAITING, State.WAITING), placed.map { it.state })
        assertEquals(94 - 6 - 2.2 + 12, placed[0].positionAlongLane, 1e-9)
        // Over the line at red it goes on too; short of it, it stops.
        val red = queue.solve(listOf(car.copy(coming = Coming(92.0, 5.0)), car.copy(coming = Coming(80.0, 12.0))), junction(elapsed = 1.0))
        assertEquals(listOf(State.PROCEEDING, State.WAITING), red.map { it.state })
    }

    // endregion

    // region Taipei

    /** Four scooters, three cars and a bus, whichever order they came in. */
    @Test
    fun taipeisWaveOfStarts() {
        val rest = listOf(car, car, car, Vehicle(QueueClass.HEAVY, isBus = true))
        val lined = queue.solve(scooters(4) + rest, junction())
        assertDelays(listOf(0.6, 0.6, 0.6, 0.9, 1.9, 2.7, 3.5, 4.7), lined, within = 0.01)
        assertEquals(List(8) { it < 4 }, lined.map { it.isInScooterBox })
        // The box's front is 2 m from the crossing, the cars' line 4 m behind
        // it; the second row's tail is 4.4 m back and the first car keeps 2 m.
        val places = listOf(97.1, 97.1, 97.1, 94.5, 89.4, 83.0, 76.6, 66.2)
        for ((one, place) in lined.zip(places)) assertEquals("${one.index}", place, one.positionAlongLane, 1e-9)
        // From the kerb: 3.2 m between three.
        for ((one, side) in lined.zip(listOf(3.2 / 3, 0.0, -3.2 / 3, 3.2 / 3, 0.0))) assertEquals(side, one.lateralOffset, 1e-9)

        val filtered = queue.solve(rest + scooters(4), junction())
        assertEquals(89.4, filtered[0].positionAlongLane, 1e-9)
        assertDelays(listOf(1.9, 2.7, 3.5, 4.7, 0.6, 0.6, 0.6, 0.9), filtered, within = 0.01)
    }

    @Test
    fun withoutScootersTheFirstGoesByItsOwnClass() {
        assertDelays(listOf(1.0, 1.8), queue.solve(listOf(car, car), junction()))
        assertDelays(listOf(1.4), queue.solve(listOf(Vehicle(QueueClass.HEAVY)), junction()))
        // Its front at the cars' line, 6 m from the crossing.
        assertEquals(0.0, queue.solve(listOf(car), junction())[0].distanceToStopLine, 1e-9)
        assertEquals(94.0, junction().carStopLine, 0.0)
        // One row of scooters leaves the car its gap already.
        assertEquals(94 - 2.2, queue.solve(scooters(3) + car, junction())[3].positionAlongLane, 1e-9)
    }

    @Test
    fun theGreenLetsThemGoInTurn() {
        val placed = queue.solve(scooters(4) + car, junction(light = Light.GREEN, elapsed = 1.6))
        assertEquals(List(4) { State.LAUNCHED } + State.WAITING, placed.map { it.state })
        assertEquals(97.1 + 1.1, placed[0].positionAlongLane, 1e-9)
        assertEquals(89.4, placed[4].positionAlongLane, 1e-9)
        // Up to its speed: 5 s to reach 11 m/s, then on at that.
        assertEquals(27.5, queue.travelled(5.0, 11.0), 1e-9)
        assertEquals(49.5, queue.travelled(7.0, 11.0), 1e-9)
        assertEquals(0.0, queue.travelled(-1.0, 11.0), 0.0)
    }

    // endregion

    // region The scooter box

    @Test
    fun aFullBoxSendsTheRestToTheQueue() {
        assertEquals(6, junction().scooterCapacity)
        for ((width, capacity) in listOf(0.5 to 2, 0.9 to 2, 2.7 to 6, 3.5 to 6, 3.6 to 8, 4.5 to 10)) {
            assertEquals("$width", capacity, junction(width = width).scooterCapacity)
        }
        val placed = queue.solve(listOf(car) + scooters(8), junction())
        assertEquals(listOf(1, 2, 3, 4, 5, 6), placed.filter { it.isInScooterBox }.map { it.index })
        // Behind the car that was there first, a scooter's gap and wait.
        assertEquals(89.4 - 2.2 - 0.9 - 0.8, placed[7].positionAlongLane, 1e-9)
        assertEquals(1.9 + 0.3, placed[7].launchDelaySeconds, 1e-9)
        assertEquals(1.9 + 0.6, placed[8].launchDelaySeconds, 1e-9)
    }

    @Test
    fun onlyTaiwansStreetsHaveABox() {
        for (region in StreetRegion.entries - StreetRegion.TAIWAN) {
            for (kind in RoadKind.entries) assertEquals(0, junction(region, kind).scooterCapacity)
            val placed = queue.solve(scooters(2) + car, junction(region))
            assertFalse(placed.any { it.isInScooterBox })
            assertEquals(98.0, junction(region).carStopLine, 0.0)
            assertEquals(0.0, placed[0].distanceToStopLine, 1e-9)
            assertDelays(listOf(0.6, 0.9, 1.7), placed)
        }
        val boxed = setOf(RoadKind.PRIMARY, RoadKind.SECONDARY, RoadKind.TERTIARY, RoadKind.MINOR)
        for (kind in RoadKind.entries) assertEquals("$kind", if (kind in boxed) 4.0 else 0.0, junction(kind = kind).scooterBoxDepth, 0.0)
        assertEquals(0, junction().copy(isRamp = true).scooterCapacity)
        val bare = junction(elapsed = 5.0).copy(hasSignal = false)
        assertEquals(0, bare.scooterCapacity)
        assertEquals("nobody is held without signals", State.LAUNCHED, queue.solve(listOf(car), bare)[0].state)
    }

    // endregion

    // region The four rules

    /** Four densities, three details, four places, two speeds. */
    @Test
    fun theRulesHoldAcrossTheMatrix() {
        val (scooter, car, heavy) = QueueClass.entries
        val places = listOf(
            StreetRegion.TAIWAN to listOf(scooter, car, scooter, scooter, car, heavy, scooter, car),
            StreetRegion.HONG_KONG to listOf(car, heavy, car, scooter),
            StreetRegion.JAPAN to listOf(car, car, heavy, car, scooter),
            StreetRegion.FINLAND to listOf(car, car, car, heavy),
        )
        val lights = listOf(
            Light.RED to 20.0, Light.RED_AMBER to 1.0, Light.GREEN to 0.0, Light.GREEN to 2.5, Light.GREEN to 25.0, Light.AMBER to 1.0,
        )
        var combinations = 0
        for (density in Map3DTrafficDensity.entries) for (detail in Map3DStreetDetail.entries) for ((region, mix) in places) {
            for (speed in listOf(GameSpeed.X1, GameSpeed.X60)) {
                combinations += 1
                val fleet = List((80 * density.multiplier).roundToInt()) { Vehicle(mix[it % mix.size], isBus = mix[it % mix.size] == heavy) }
                for ((light, elapsed) in lights) {
                    val at = junction(region, RoadKind.SECONDARY, 3.5, light, elapsed)
                        .copy(density = density, limits = Map3DStreetLimits.from(detail), gameSpeed = speed)
                    val placed = queue.solve(fleet, at)
                    val name = "$density $detail $region $speed $light $elapsed"
                    assertEquals(name, emptyList<Violation>(), queue.validateInvariants(placed, at))
                    val most = if (density == Map3DTrafficDensity.NONE) 0 else if (speed == GameSpeed.X60) detail.vehicles / 2 else detail.vehicles
                    assertEquals(name, min(fleet.size, most), placed.size)
                    // Fast-forward takes none of the buses.
                    val none = density == Map3DTrafficDensity.NONE || detail == Map3DStreetDetail.OFF
                    assertEquals(name, if (none) 0 else min(fleet.count { it.isBus }, Map3DStreetDetail.MOST_BUSES), placed.count { it.isBus })
                    assertTrue(name, placed.all { abs(it.lateralOffset) <= at.laneWidth / 2 })
                }
            }
        }
        assertEquals(96, combinations)
    }

    @Test
    fun theCheckFindsEachRuleBroken() {
        fun placement(index: Int, kind: QueueClass, position: Double, column: Int? = null, bus: Boolean = false) =
            Placement(index, kind, kind.defaultHalfLength, bus, column, 0.0, position, 0.0, 0.0, State.WAITING)
        fun check(expected: List<Violation>, at: Junction, vararg placements: Placement) =
            assertEquals(expected, queue.validateInvariants(placements.toList(), at))
        val at = junction()
        val (scooter, car, heavy) = QueueClass.entries
        // 6.4 m apart is a car's place; 5 cm less is let go, more is not.
        check(emptyList(), at, placement(0, car, 90.0), placement(1, car, 83.64))
        check(listOf(Violation(Invariant.SPACING, 1)), at, placement(0, car, 90.0), placement(1, car, 83.7))
        // A car at its line, over the tail of the box's second row.
        check(listOf(Violation(Invariant.SPACING, 1)), at, placement(0, scooter, 94.5, column = 0), placement(1, car, 91.8))
        check(
            listOf(Violation(Invariant.CROSSWALK, 0), Violation(Invariant.SCOOTER_BOX, 0)),
            junction(StreetRegion.JAPAN), placement(0, car, 101.0),
        )
        check(listOf(Violation(Invariant.SCOOTER_BOX, 0)), at, placement(0, car, 95.0, column = 0))
        // The box has room.
        check(listOf(Violation(Invariant.SCOOTER_BOX, 0)), at, placement(0, scooter, 80.0))
        check(listOf(Violation(Invariant.SCOOTER_BOX, -1)), at, *Array(7) { placement(it, scooter, 97.0, column = it) })
        check(listOf(Violation(Invariant.LIMITS, -1)), at.copy(density = Map3DTrafficDensity.NONE), placement(0, car, 80.0))
        check(
            listOf(Violation(Invariant.LIMITS, -1)),
            at.copy(limits = Map3DStreetLimits(people = 0, vehicles = 5, buses = 0)), placement(0, heavy, 80.0, bus = true),
        )
    }

    // endregion

    // region The golden table

    /** Scenario [seed] of the golden table: the same draws as on iOS. */
    private fun scenario(seed: Int): Pair<Junction, List<Vehicle>> {
        var state = seed.toUInt() * 2_654_435_761u + 2_345u
        fun draw(count: Int): Int {
            state = state * 1_103_515_245u + 12_345u
            return ((state shr 16) % count.toUInt()).toInt()
        }
        val region = listOf(StreetRegion.TAIWAN, StreetRegion.HONG_KONG, StreetRegion.JAPAN, StreetRegion.FINLAND)[seed % 4]
        // Every eighth is a Taiwanese street full of scooters.
        val crowd = seed % 8 == 4
        val kind = listOf(RoadKind.PRIMARY, RoadKind.SECONDARY, RoadKind.TERTIARY, RoadKind.MINOR, RoadKind.TRUNK, RoadKind.MOTORWAY)[draw(if (crowd) 4 else 6)]
        val width = listOf(2.5, 3.0, 3.2, 3.5, 4.5)[draw(5)]
        val light = listOf(Light.AMBER, Light.RED, Light.GREEN, Light.RED_AMBER)[seed / 4 % 4]
        val start = 100 + draw(500).toDouble() / 10
        val elapsed = draw(60).toDouble() / 10
        val speed = 8 + draw(70).toDouble() / 10
        var front = start + 1
        val (scooter, car, heavy) = QueueClass.entries
        val fleet = List(6 + draw(9)) {
            val queueClass = listOf(scooter, scooter, scooter, if (crowd) scooter else car, car, if (crowd) scooter else heavy)[draw(6)]
            val half = queueClass.defaultHalfLength + draw(5).toDouble() / 10
            // At amber they all still come, else one in four.
            val comes = light == Light.AMBER || draw(4) == 0
            val pace = 5 + draw(100).toDouble() / 10
            val coming = if (comes) Coming(front - half, pace) else null
            front -= 2 * half + 3 + draw(80).toDouble() / 10
            Vehicle(queueClass, half, isBus = queueClass == heavy, coming = coming)
        }
        return Junction(region, kind, laneWidth = width, crosswalkStart = start, speed = speed, light = light, elapsed = elapsed) to fleet
    }

    @Test
    fun theGoldenTableIsAsOnIos() {
        val lines = GOLDEN.trimIndent().trim().lines()
        assertEquals(32, lines.size)
        var full = 0
        var stopped = 0
        var wentOn = 0
        for ((seed, line) in lines.withIndex()) {
            val fields = line.split("|")
            val (at, fleet) = scenario(seed)
            val placed = queue.solve(fleet, at)
            assertEquals("$seed", fields[0])
            assertEquals("$seed", emptyList<Violation>(), queue.validateInvariants(placed, at))
            assertEquals("$seed", fields.size - 1, placed.size)
            for ((one, field) in placed.zip(fields.drop(1))) {
                val (column, lateral, position, delay, state) = field.split(" ")
                val name = "$seed ${one.index}"
                assertEquals(name, column, one.column?.toString() ?: "-")
                assertEquals(name, lateral.toDouble(), one.lateralOffset, 1e-9)
                assertEquals(name, position.toDouble(), one.positionAlongLane, 1e-9)
                assertEquals(name, delay.toDouble(), one.launchDelaySeconds, 1e-9)
                assertEquals(name, state, one.state.swiftName)
            }
            if (at.hasScooterBox && placed.any { it.queueClass == QueueClass.SCOOTER && !it.isInScooterBox && it.state == State.WAITING }) full += 1
            if (at.light == Light.AMBER) {
                stopped += placed.count { it.state == State.WAITING }
                wentOn += placed.count { it.state == State.PROCEEDING }
            }
        }
        // What the table is for: a full box, and both ways at amber.
        assertTrue("$full", full >= 2)
        assertTrue("$stopped", stopped >= 8)
        assertTrue("$wentOn", wentOn >= 8)
    }

    /** iOS's test holds this very table: one cannot change without the other. */
    @Test
    fun theGoldenTableIsIossOwn() {
        val swift = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationStandaloneTests/Map3DTrafficSignalQueueTests.swift").readText()
        val table = swift.substringAfter("static let golden = \"\"\"").substringBefore("\"\"\"")
        assertEquals(table.trimIndent().trim(), GOLDEN.trimIndent().trim())
    }

    private companion object {
        const val GOLDEN = """
            0|- 0.0 150.68 0.0 proceeding|- 0.0 141.57 0.0 proceeding|- 0.0 122.63000000000001 0.0 proceeding|- 0.0 110.89999999999999 1.6 waiting|0 1.0666666666666667 116.60000000000001 0.6 waiting|- 0.0 103.89999999999999 2.4000000000000004 waiting|- 0.0 93.0 3.6000000000000005 waiting|- 0.0 79.5 4.800000000000001 waiting|1 0.0 116.60000000000001 0.6 waiting|2 -1.0666666666666667 116.5 0.6 waiting|- 0.0 70.1 5.6000000000000005 waiting
            1|- 0.0 195.4 0.0 proceeding|- 0.0 192.6 0.0 proceeding|- 0.0 143.6 0.6 waiting|- 0.0 140.29999999999998 0.8999999999999999 waiting|- 0.0 137.39999999999998 1.2 waiting|- 0.0 134.49999999999997 1.5 waiting|- 0.0 131.39999999999998 1.8 waiting|- 0.0 128.19999999999996 2.1 waiting
            2|- 0.0 128.61999999999998 0.0 proceeding|- 0.0 109.53999999999999 0.0 proceeding|- 0.0 102.03999999999999 0.6 waiting|- 0.0 96.63999999999999 1.4 waiting|- 0.0 92.53999999999999 1.7 waiting|- 0.0 89.54 2.0 waiting|- 0.0 79.94000000000001 3.2 waiting|- 0.0 69.94000000000001 4.0 waiting|- 0.0 62.84000000000002 4.8 waiting|- 0.0 55.640000000000015 5.6 waiting|- 0.0 51.04000000000001 5.8999999999999995 waiting|- 0.0 45.54000000000001 6.699999999999999 waiting|- 0.0 38.94000000000002 7.499999999999999 waiting
            3|- 0.0 128.3 0.0 proceeding|- 0.0 121.50000000000001 0.0 proceeding|- 0.0 117.00000000000003 0.0 proceeding|- 0.0 100.60000000000001 1.0 waiting|- 0.0 96.60000000000001 1.3 waiting|- 0.0 87.3 2.5 waiting|- 0.0 79.8 2.8 waiting|- 0.0 70.1 4.0 waiting|- 0.0 60.09999999999999 4.8 waiting|- 0.0 55.79999999999999 5.1 waiting|- 0.0 52.89999999999999 5.3999999999999995 waiting|- 0.0 49.599999999999994 5.699999999999999 waiting
            4|- 0.0 164.6 0.0 proceeding|0 1.0666666666666667 132.79999999999998 0.6 waiting|1 0.0 132.39999999999998 0.6 waiting|2 -1.0666666666666667 132.5 0.6 waiting|0 1.0666666666666667 130.19999999999996 0.8999999999999999 waiting|1 0.0 129.09999999999997 0.8999999999999999 waiting|2 -1.0666666666666667 129.2 0.8999999999999999 waiting|- 0.0 125.99999999999997 1.9 waiting|- 0.0 122.99999999999999 2.1999999999999997 waiting
            5|- 0.0 108.30000000000001 1.0 waiting|- 0.0 101.30000000000001 1.8 waiting|- 0.0 90.7 3.0 waiting|- 0.0 81.3 3.8 waiting|- 0.0 77.39999999999999 4.1 waiting|- 0.0 74.69999999999999 4.3999999999999995 waiting|- 0.0 71.6 4.699999999999999 waiting|- 0.0 61.7 5.8999999999999995 waiting|- 0.0 54.2 6.199999999999999 waiting|- 0.0 51.1 6.499999999999999 waiting|- 0.0 45.699999999999996 7.299999999999999 waiting|- 0.0 35.099999999999994 8.499999999999998 waiting|- 0.0 25.199999999999996 9.299999999999999 waiting|- 0.0 14.099999999999994 10.499999999999998 waiting
            6|- 0.0 140.79999999999998 0.6 waiting|- 0.0 135.39999999999998 1.4 waiting|- 0.0 131.09999999999997 1.7 waiting|- 0.0 125.59999999999997 2.5 waiting|- 0.0 121.09999999999997 2.8 waiting|- 0.0 118.19999999999996 3.0999999999999996 waiting|- 0.0 108.89999999999995 4.3 waiting|- 0.0 101.39999999999995 4.6 waiting|- 0.0 98.29999999999995 4.8999999999999995 waiting|- 0.0 88.89999999999995 6.1 waiting|- 0.0 79.09999999999994 6.8999999999999995 waiting
            7|- 0.0 117.80000000000001 0.6 waiting|- 0.0 112.10000000000002 1.4 waiting|- 0.0 107.60000000000004 1.7 waiting|- 0.0 102.30000000000004 2.5 waiting|- 0.0 91.70000000000003 3.7 waiting|- 0.0 81.90000000000002 4.5 waiting|- 0.0 75.10000000000001 5.3 waiting
            8|- 0.0 99.98400000000001 0.6 launched|- 0.0 88.80000000000001 1.7999999999999998 launched|- 0.0 79.00000000000001 2.5999999999999996 waiting|- 0.0 74.70000000000002 2.8999999999999995 waiting|- 0.0 69.40000000000002 3.6999999999999993 waiting|- 0.0 65.40000000000002 3.999999999999999 waiting
            9|- 0.0 124.316 1.4 launched|- 0.0 116.059 1.7 launched|- 0.0 108.77500000000002 2.5 launched|- 0.0 101.40000000000002 3.3 waiting|- 0.0 97.20000000000002 3.5999999999999996 waiting|- 0.0 94.30000000000001 3.8999999999999995 waiting|- 0.0 84.80000000000001 5.1 waiting|- 0.0 71.20000000000002 6.3 waiting|- 0.0 61.30000000000002 7.1 waiting|- 0.0 56.90000000000002 7.3999999999999995 waiting|- 0.0 51.60000000000002 8.2 waiting
            10|- 0.0 165.67000000000002 0.0 proceeding|- 0.0 135.01100000000002 0.6 launched|- 0.0 113.63100000000001 1.7999999999999998 launched|- 0.0 98.071 2.5999999999999996 launched|- 0.0 91.82400000000001 2.8999999999999995 launched|- 0.0 82.00000000000001 3.6999999999999993 launched|- 0.0 72.58400000000002 4.499999999999999 launched|- 0.0 60.40000000000002 5.699999999999999 launched
            11|- 0.0 162.0 0.0 proceeding|- 0.0 142.85 0.0 proceeding|- 0.0 137.971 0.6 launched|- 0.0 129.93099999999998 1.4 launched|- 0.0 117.69999999999999 2.5999999999999996 waiting|- 0.0 110.1 2.8999999999999995 waiting|- 0.0 106.7 3.1999999999999993 waiting|- 0.0 103.50000000000001 3.499999999999999 waiting|- 0.0 100.40000000000002 3.799999999999999 waiting|- 0.0 94.60000000000002 4.599999999999999 waiting|- 0.0 83.60000000000002 5.799999999999999 waiting|- 0.0 70.00000000000001 6.999999999999999 waiting|- 0.0 63.000000000000014 7.299999999999999 waiting
            12|0 1.0666666666666667 114.6 0.6 waiting|1 0.0 114.7 0.6 waiting|2 -1.0666666666666667 114.7 0.6 waiting|0 1.0666666666666667 111.3 0.8999999999999999 waiting|1 0.0 111.60000000000001 0.8999999999999999 waiting|2 -1.0666666666666667 111.70000000000002 0.8999999999999999 waiting|- 0.0 107.9 1.9 waiting|- 0.0 104.60000000000001 2.1999999999999997 waiting|- 0.0 101.50000000000001 2.4999999999999996 waiting|- 0.0 98.40000000000002 2.7999999999999994 waiting
            13|- 0.0 142.1 0.6 waiting|- 0.0 132.6 1.7999999999999998 waiting|- 0.0 122.5 2.5999999999999996 waiting|- 0.0 118.3 2.8999999999999995 waiting|- 0.0 115.6 3.1999999999999993 waiting|- 0.0 106.39999999999999 4.3999999999999995 waiting|- 0.0 96.6 5.199999999999999 waiting|- 0.0 89.5 5.999999999999999 waiting
            14|- 0.0 122.8 0.6 waiting|- 0.0 113.6 1.7999999999999998 waiting|- 0.0 103.8 2.5999999999999996 waiting|- 0.0 96.8 3.3999999999999995 waiting|- 0.0 92.6 3.6999999999999993 waiting|- 0.0 87.1 4.499999999999999 waiting|- 0.0 82.6 4.799999999999999 waiting|- 0.0 72.8 5.999999999999999 waiting|- 0.0 65.4 6.299999999999999 waiting|- 0.0 55.900000000000006 7.499999999999999 waiting|- 0.0 46.2 8.299999999999999 waiting|- 0.0 39.8 9.1 waiting|- 0.0 35.699999999999996 9.4 waiting|- 0.0 30.39999999999999 10.200000000000001 waiting
            15|- 0.0 98.5 1.0 waiting|- 0.0 94.2 1.3 waiting|- 0.0 89.0 2.1 waiting|- 0.0 82.2 2.9000000000000004 waiting|- 0.0 71.00000000000001 4.1000000000000005 waiting|- 0.0 63.70000000000002 4.4 waiting|- 0.0 60.80000000000002 4.7 waiting|- 0.0 57.90000000000002 5.0 waiting|- 0.0 55.200000000000024 5.3 waiting|- 0.0 49.800000000000026 6.1 waiting
            16|- 0.0 160.51 0.0 proceeding|- 0.0 157.90999999999997 0.0 proceeding|- 0.0 148.50999999999996 0.0 proceeding|- 0.0 134.40999999999997 0.0 proceeding|- 0.0 118.99999999999999 1.4 waiting|- 0.0 105.19999999999999 2.5999999999999996 waiting|- 0.0 95.0 3.3999999999999995 waiting
            17|- 0.0 125.85 0.0 proceeding|- 0.0 118.55 0.0 proceeding|- 0.0 106.6 1.0 waiting|- 0.0 102.39999999999999 1.3 waiting|- 0.0 99.39999999999999 1.6 waiting|- 0.0 96.3 1.9000000000000001 waiting|- 0.0 93.5 2.2 waiting|- 0.0 84.0 3.4000000000000004 waiting|- 0.0 69.9 4.6000000000000005 waiting|- 0.0 59.900000000000006 5.4 waiting|- 0.0 52.800000000000004 6.2 waiting|- 0.0 42.0 7.4 waiting
            18|- 0.0 189.35999999999999 0.0 proceeding|- 0.0 164.45 0.0 proceeding|- 0.0 130.79999999999998 1.4 waiting|- 0.0 123.39999999999998 1.7 waiting|- 0.0 113.89999999999998 2.9 waiting|- 0.0 106.79999999999998 3.1999999999999997 waiting|- 0.0 101.49999999999999 4.0 waiting|- 0.0 97.19999999999999 4.3 waiting|- 0.0 93.99999999999999 4.6 waiting|- 0.0 90.79999999999998 4.8999999999999995 waiting|- 0.0 85.09999999999998 5.699999999999999 waiting
            19|- 0.0 121.42 0.0 proceeding|- 0.0 113.28 0.0 proceeding|- 0.0 106.68 0.0 proceeding|- 0.0 103.48000000000002 0.6 waiting|- 0.0 97.68000000000002 1.4 waiting|- 0.0 93.48000000000002 1.7 waiting|- 0.0 90.58000000000001 2.0 waiting
            20|- 0.0 133.99999999999997 1.9 waiting|- 0.0 126.79999999999998 2.7 waiting|- 0.0 119.89999999999999 3.5 waiting|0 1.0666666666666667 143.0 0.6 waiting|1 0.0 142.89999999999998 0.6 waiting|- 0.0 113.39999999999999 4.3 waiting|2 -1.0666666666666667 143.29999999999998 0.6 waiting|0 1.0666666666666667 139.8 0.8999999999999999 waiting|1 0.0 139.69999999999996 0.8999999999999999 waiting|2 -1.0666666666666667 140.29999999999995 0.8999999999999999 waiting|- 0.0 109.3 4.6 waiting|- 0.0 106.30000000000001 4.8999999999999995 waiting|- 0.0 100.60000000000002 5.699999999999999 waiting
            21|- 0.0 124.1 0.6 waiting|- 0.0 114.99999999999999 1.7999999999999998 waiting|- 0.0 107.89999999999999 2.0999999999999996 waiting|- 0.0 105.1 2.3999999999999995 waiting|- 0.0 99.6 3.1999999999999993 waiting|- 0.0 94.9 3.499999999999999 waiting|- 0.0 91.60000000000001 3.799999999999999 waiting|- 0.0 88.4 4.099999999999999 waiting|- 0.0 78.8 5.299999999999999 waiting
            22|- 0.0 96.8 1.4 waiting|- 0.0 82.99999999999999 2.5999999999999996 waiting|- 0.0 75.59999999999998 2.8999999999999995 waiting|- 0.0 72.59999999999998 3.1999999999999993 waiting|- 0.0 69.69999999999999 3.499999999999999 waiting|- 0.0 66.8 3.799999999999999 waiting|- 0.0 57.3 4.999999999999999 waiting|- 0.0 47.199999999999996 5.799999999999999 waiting
            23|- 0.0 130.4 1.0 waiting|- 0.0 125.90000000000002 1.3 waiting|- 0.0 120.20000000000003 2.1 waiting|- 0.0 115.60000000000004 2.4 waiting|- 0.0 112.50000000000004 2.6999999999999997 waiting|- 0.0 109.30000000000005 2.9999999999999996 waiting|- 0.0 103.60000000000005 3.8 waiting|- 0.0 97.00000000000004 4.6 waiting|- 0.0 93.10000000000004 4.8999999999999995 waiting|- 0.0 90.40000000000003 5.199999999999999 waiting|- 0.0 81.20000000000003 6.3999999999999995 waiting|- 0.0 71.40000000000003 7.199999999999999 waiting|- 0.0 64.60000000000004 7.999999999999999 waiting
            24|- 0.0 132.476 0.6 launched|- 0.0 126.43900000000002 0.8999999999999999 launched|- 0.0 114.07500000000002 1.7 launched|- 0.0 107.964 2.0 launched|- 0.0 92.0 3.2 launched|- 0.0 79.58399999999999 4.0 launched|- 0.0 74.591 4.3 launched|- 0.0 68.41099999999999 5.1 launched|- 0.0 64.49999999999999 5.3999999999999995 waiting|- 0.0 61.89999999999999 5.699999999999999 waiting
            25|- 0.0 144.06 0.0 proceeding|- 0.0 137.26 1.0 waiting|- 0.0 130.65999999999997 1.8 waiting|- 0.0 126.45999999999997 2.1 waiting|- 0.0 121.15999999999997 2.9000000000000004 waiting|- 0.0 114.75999999999996 3.7 waiting
            26|- 0.0 140.46 0.0 proceeding|- 0.0 121.124 1.0 launched|- 0.0 115.471 1.3 launched|- 0.0 111.21600000000001 1.6 launched|- 0.0 107.059 1.9000000000000001 launched|- 0.0 103.2 2.2 launched|- 0.0 92.80000000000001 3.4000000000000004 waiting|- 0.0 85.70000000000002 3.7 waiting|- 0.0 80.00000000000003 4.5 waiting|- 0.0 73.20000000000003 5.3 waiting|- 0.0 66.40000000000003 6.1 waiting|- 0.0 55.60000000000003 7.3 waiting
            27|- 0.0 93.6 1.4 waiting|- 0.0 83.6 2.2 waiting|- 0.0 79.0 2.5 waiting|- 0.0 76.1 2.8 waiting|- 0.0 73.19999999999999 3.0999999999999996 waiting|- 0.0 63.69999999999999 4.3 waiting|- 0.0 56.699999999999996 4.6 waiting|- 0.0 51.4 5.3999999999999995 waiting|- 0.0 44.6 6.199999999999999 waiting|- 0.0 40.10000000000001 6.499999999999999 waiting
            28|- 0.0 116.0 1.9 waiting|0 1.0 125.29999999999998 0.6 waiting|1 0.0 124.89999999999999 0.6 waiting|2 -1.0 125.1 0.6 waiting|0 1.0 122.59999999999998 0.8999999999999999 waiting|1 0.0 121.5 0.8999999999999999 waiting|2 -1.0 121.9 0.8999999999999999 waiting
            29|- 0.0 106.0 0.6 waiting|- 0.0 103.10000000000001 0.8999999999999999 waiting|- 0.0 97.80000000000001 1.7 waiting|- 0.0 93.50000000000001 2.0 waiting|- 0.0 87.90000000000002 2.8 waiting|- 0.0 83.70000000000003 3.0999999999999996 waiting|- 0.0 78.00000000000004 3.8999999999999995 waiting|- 0.0 70.80000000000005 4.699999999999999 waiting|- 0.0 59.80000000000006 5.8999999999999995 waiting|- 0.0 46.000000000000064 7.1 waiting|- 0.0 38.600000000000065 7.3999999999999995 waiting|- 0.0 33.100000000000065 8.2 waiting
            30|- 0.0 128.7 1.4 waiting|- 0.0 121.1 1.7 waiting|- 0.0 115.5 2.5 waiting|- 0.0 111.30000000000001 2.8 waiting|- 0.0 106.00000000000001 3.5999999999999996 waiting|- 0.0 95.20000000000002 4.8 waiting|- 0.0 87.50000000000003 5.1 waiting|- 0.0 84.10000000000004 5.3999999999999995 waiting|- 0.0 74.50000000000004 6.6 waiting
            31|- 0.0 114.1 0.6 waiting|- 0.0 111.1 0.8999999999999999 waiting|- 0.0 101.39999999999999 2.0999999999999996 waiting|- 0.0 93.99999999999999 2.3999999999999995 waiting|- 0.0 90.79999999999998 2.6999999999999993 waiting|- 0.0 85.19999999999997 3.499999999999999 waiting|- 0.0 80.89999999999998 3.799999999999999 waiting|- 0.0 77.69999999999999 4.099999999999999 waiting|- 0.0 72.1 4.899999999999999 waiting|- 0.0 68.0 5.199999999999998 waiting|- 0.0 62.5 5.999999999999998 waiting|- 0.0 57.900000000000006 6.299999999999998 waiting|- 0.0 54.500000000000014 6.599999999999998 waiting|- 0.0 51.10000000000002 6.899999999999998 waiting
        """
    }

    // endregion
}
