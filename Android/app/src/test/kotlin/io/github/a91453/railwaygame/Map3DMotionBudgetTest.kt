package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2108: Android unit and cross-platform zero-drift tests for
 * [Map3DMotionBudget], [Map3DStreetLimits], [Map3DLoadStep], [Map3DLoadLevel],
 * [Map3DLoadGovernor], and [Map3DQuality], ported 1:1 from iOS
 * `Tests/GamePresentationTests/Map3DMotionBudgetTests.swift` plus direct Swift
 * source parity & FNV-1a hash-lock verification.
 */
class Map3DMotionBudgetTest {
    private val swiftBudget: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DMotionBudget.swift").readText()
    }

    private val heavy = Map3DLoadGovernor.Sample(framesPerSecond = 38.0, aim = 60.0, gpuMilliseconds = 8.0, drawingStreets = true)
    private val middling = Map3DLoadGovernor.Sample(framesPerSecond = 52.0, aim = 60.0, gpuMilliseconds = 8.0, drawingStreets = true)
    private val light = Map3DLoadGovernor.Sample(framesPerSecond = 60.0, aim = 60.0, gpuMilliseconds = 5.0, drawingStreets = true)
    private val cpuBound = Map3DLoadGovernor.Sample(framesPerSecond = 38.0, aim = 60.0, cpuMilliseconds = 14.0, gpuMilliseconds = 6.0, drawingStreets = true)
    private val gpuBound = Map3DLoadGovernor.Sample(framesPerSecond = 38.0, aim = 60.0, cpuMilliseconds = 5.0, gpuMilliseconds = 14.0, drawingStreets = true)
    private val bothBound = Map3DLoadGovernor.Sample(framesPerSecond = 38.0, aim = 60.0, cpuMilliseconds = 14.0, gpuMilliseconds = 14.0, drawingStreets = true)

    private fun levelText(governor: Map3DLoadGovernor): String {
        val level = governor.level
        return "${level.tier.swiftName} ${level.streets.rawValue} ${level.drawing.rawValue}"
    }

    // MARK: - The budget

    @Test
    fun eachTierStartsWithItsOwnAndAStrongerOneDrawsMore() {
        assertNull(Map3DDeviceTier.forGPUFamily(4))
        assertEquals(
            "the A12-A14 and the M1",
            listOf(Map3DDeviceTier.LOWER, Map3DDeviceTier.LOWER, Map3DDeviceTier.LOWER),
            (5..7).map { Map3DDeviceTier.forGPUFamily(it) },
        )
        assertEquals("the A15-A16 and the M2", Map3DDeviceTier.STANDARD, Map3DDeviceTier.forGPUFamily(8))
        assertEquals("the A17 Pro, the M3 and on", Map3DDeviceTier.HIGHER, Map3DDeviceTier.forGPUFamily(9))
        assertEquals(Map3DDeviceTier.HIGHER, Map3DDeviceTier.forGPUFamily(10))

        // Decision 460: M-series promotion.
        assertTrue(Map3DDeviceTier.isMSeries("Apple M1"))
        assertTrue(Map3DDeviceTier.isMSeries("Apple M2 GPU"))
        assertFalse(Map3DDeviceTier.isMSeries("Apple M"))
        assertFalse(Map3DDeviceTier.isMSeries("Apple Max"))
        assertFalse(Map3DDeviceTier.isMSeries("Apple A17 Pro"))
        assertEquals(Map3DDeviceTier.STANDARD, Map3DDeviceTier.forGPU(7, "Apple M1"))
        assertEquals(Map3DDeviceTier.HIGHER, Map3DDeviceTier.forGPU(8, "Apple M2"))
        assertEquals(Map3DDeviceTier.HIGHER, Map3DDeviceTier.forGPU(9, "Apple M3"))
        assertEquals(Map3DDeviceTier.LOWER, Map3DDeviceTier.forGPU(7, "Apple A14"))
        assertNull(Map3DDeviceTier.forGPU(4, "Apple M1"))

        // Decision 1208: decorative people and vehicles trimmed across tiers while buses stay untouched (10 / 30 / 45).
        assertEquals(Map3DStreetLimits(people = 300, vehicles = 90, buses = 10), Map3DDeviceTier.LOWER.streetLimits)
        assertEquals(Map3DStreetLimits.from(Map3DStreetDetail.FULL), Map3DDeviceTier.STANDARD.streetLimits)
        assertEquals(Map3DStreetLimits(people = 700, vehicles = 180, buses = 30), Map3DDeviceTier.STANDARD.streetLimits)
        assertEquals(Map3DStreetLimits(people = 1_000, vehicles = 280, buses = 45), Map3DDeviceTier.HIGHER.streetLimits)
        assertEquals(Map3DStreetLimits(people = 0, vehicles = 0, buses = 0), Map3DStreetLimits.from(Map3DStreetDetail.OFF))

        val higher = Map3DDeviceTier.HIGHER.streetLimits
        val standard = Map3DDeviceTier.STANDARD.streetLimits
        assertTrue(higher.people > standard.people)
        assertTrue(higher.vehicles > standard.vehicles)
        assertTrue(higher.buses > standard.buses)
        assertTrue(Map3DDeviceTier.LOWER.triangles < Map3DDeviceTier.STANDARD.triangles)
        assertTrue(Map3DDeviceTier.STANDARD.triangles < Map3DDeviceTier.HIGHER.triangles)
    }

    @Test
    fun withFewTrainsTheStreetsDrawAll() {
        for (tier in Map3DDeviceTier.entries) {
            assertEquals("$tier", tier.streetLimits, Map3DMotionBudget(tier = tier).limits())
            assertEquals("$tier", tier.streetLimits, Map3DMotionBudget(tier = tier, trainTriangles = 30_000).limits())
        }
        assertEquals(
            Map3DStreetLimits(people = 0, vehicles = 3, buses = 3),
            Map3DMotionBudget(tier = null).limits(routeBuses = 3),
        )
    }

    @Test
    fun aStrongerDeviceKeepsItsStreetsWithMoreLines() {
        val standard = Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, trainTriangles = 500_000).limits(routeBuses = 10)
        val higher = Map3DMotionBudget(tier = Map3DDeviceTier.HIGHER, trainTriangles = 500_000).limits(routeBuses = 10)
        assertTrue(standard.vehicles < 10 + Map3DStreetDetail.FULL.vehicles)
        assertEquals(Map3DStreetLimits(people = 1_000, vehicles = 290, buses = 45), higher)
    }

    @Test
    fun moreTrainsLeaveTheStreetsFewerVehiclesFirstThenFewerPeople() {
        var last = Map3DStreetLimits.from(Map3DStreetDetail.FULL)
        var vehiclesFellBeforePeople = false
        for (trains in 0..800_000 step 20_000) {
            val limits = Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, trainTriangles = trains).limits()
            assertTrue("$trains vehicles", limits.vehicles <= last.vehicles)
            assertTrue("$trains people", limits.people <= last.people)
            assertTrue("$trains buses", limits.buses <= last.buses)
            if (limits.vehicles < Map3DStreetDetail.FULL.vehicles && limits.people == Map3DStreetDetail.FULL.people) {
                vehiclesFellBeforePeople = true
            }
            last = limits
        }
        assertTrue(vehiclesFellBeforePeople)
        assertEquals(Map3DStreetLimits(people = 70, vehicles = 18, buses = 3), last)
    }

    @Test
    fun thePlayersBusesAreNeverCutAndShareTheStreetsBuses() {
        val roomy = Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD).limits(routeBuses = 10)
        assertEquals(10 + Map3DStreetDetail.FULL.vehicles, roomy.vehicles)
        assertEquals(Map3DStreetDetail.MOST_BUSES, roomy.buses)

        val crowded = Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, trainTriangles = 2_000_000).limits(routeBuses = 40)
        assertEquals(40, crowded.buses)
        assertEquals(40 + 18, crowded.vehicles)

        val one = Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, trainTriangles = 470_000)
        assertTrue(one.limits(routeBuses = 20).vehicles - 20 < one.limits().vehicles)
    }

    @Test
    fun aStepDownTakesAShareOfTheStreetsAndControlsPedestrianSignals() {
        val budget = Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, step = Map3DLoadStep.FEWER_ON_STREETS)
        assertEquals(Map3DStreetLimits(people = 350, vehicles = 90, buses = 15), budget.limits())
        assertEquals(
            Map3DStreetLimits(people = 140, vehicles = 36, buses = 6),
            Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, step = Map3DLoadStep.FEWER_PIXELS).limits(),
        )
        assertEquals(
            7 + 5,
            Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, step = Map3DLoadStep.FEWEST_ON_STREETS).limits(routeBuses = 7).buses,
        )
        assertEquals(
            Map3DStreetLimits(people = 150, vehicles = 45, buses = 5),
            Map3DMotionBudget(tier = Map3DDeviceTier.LOWER, step = Map3DLoadStep.FEWER_ON_STREETS).limits(),
        )
        assertEquals(
            Map3DStreetLimits(people = 0, vehicles = 6, buses = 6),
            Map3DMotionBudget(tier = Map3DDeviceTier.LOWER, step = Map3DLoadStep.FEWEST_ON_STREETS).limits(routeBuses = 6),
        )
        // Half-away-from-zero rounding parity with Swift Float.rounded(): 45 * 0.5f = 22.5f -> 23.
        assertEquals(
            Map3DStreetLimits(people = 500, vehicles = 140, buses = 23),
            Map3DMotionBudget(tier = Map3DDeviceTier.HIGHER, step = Map3DLoadStep.FEWER_ON_STREETS).limits(),
        )
        // Decision 445: pedestrian signals draw as long as street people do, and signalTriangles count against budget.
        assertFalse(Map3DMotionBudget(tier = null).drawsPedestrianSignals)
        assertTrue(Map3DMotionBudget(tier = Map3DDeviceTier.LOWER, step = Map3DLoadStep.FEWER_ON_STREETS).drawsPedestrianSignals)
        assertFalse(Map3DMotionBudget(tier = Map3DDeviceTier.LOWER, step = Map3DLoadStep.FEWEST_ON_STREETS).drawsPedestrianSignals)
        assertTrue(Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, step = Map3DLoadStep.FEWER_PIXELS).drawsPedestrianSignals)
        assertTrue(
            Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD, signalTriangles = 520_000).limits().vehicles <
                Map3DMotionBudget(tier = Map3DDeviceTier.STANDARD).limits().vehicles,
        )
    }

    @Test
    fun highSpeedHalvesDecorativeStreetsAndKeepsBusesIntact() {
        val normalSpeeds = listOf(GameSpeed.PAUSED, GameSpeed.X1, GameSpeed.X10)
        val highSpeeds = listOf(GameSpeed.X60, GameSpeed.NORMAL, GameSpeed.DOUBLE, GameSpeed.FAST)
        assertEquals("every speed covered", GameSpeed.entries.toSet(), (normalSpeeds + highSpeeds).toSet())

        for (speed in normalSpeeds) {
            assertFalse("$speed", Map3DStreetLimits.trimsStreets(speed))
            for (tier in Map3DDeviceTier.entries) {
                assertEquals("$tier $speed", tier.streetLimits, tier.streetLimits.scaledForSpeed(speed))
                assertEquals("$tier $speed", tier.streetLimits, Map3DMotionBudget(tier = tier, simulationSpeed = speed).limits())
            }
        }

        val expectedHigh = mapOf(
            Map3DDeviceTier.LOWER to Map3DStreetLimits(people = 150, vehicles = 45, buses = 10),
            Map3DDeviceTier.STANDARD to Map3DStreetLimits(people = 350, vehicles = 90, buses = 30),
            Map3DDeviceTier.HIGHER to Map3DStreetLimits(people = 500, vehicles = 140, buses = 45),
        )
        for (speed in highSpeeds) {
            assertTrue("$speed", Map3DStreetLimits.trimsStreets(speed))
            for (tier in Map3DDeviceTier.entries) {
                val expected = expectedHigh.getValue(tier)
                assertEquals("$tier $speed", expected, tier.streetLimits.scaledForSpeed(speed))
                assertEquals("$tier $speed", expected, Map3DMotionBudget(tier = tier, simulationSpeed = speed).limits())
                val withBuses = Map3DMotionBudget(tier = tier, simulationSpeed = speed).limits(routeBuses = 10)
                assertEquals("$tier $speed", expected.people, withBuses.people)
                assertEquals("$tier $speed", 10 + expected.vehicles, withBuses.vehicles)
                assertEquals("$tier $speed", maxOf(expected.buses, 10), withBuses.buses)
            }
            val crowded = Map3DMotionBudget(
                tier = Map3DDeviceTier.STANDARD,
                trainTriangles = 2_000_000,
                simulationSpeed = speed,
            ).limits(routeBuses = 40)
            assertEquals("$speed", 40, crowded.buses)
            assertEquals("$speed", 40 + 9, crowded.vehicles)
            assertEquals("$speed", 35, crowded.people)
            assertEquals(
                "$speed",
                Map3DStreetLimits(people = 0, vehicles = 3, buses = 3),
                Map3DMotionBudget(tier = null, simulationSpeed = speed).limits(routeBuses = 3),
            )
        }

        val budget = Map3DMotionBudget(tier = Map3DDeviceTier.HIGHER, simulationSpeed = GameSpeed.FAST)
        assertEquals(Map3DStreetLimits(people = 500, vehicles = 140, buses = 45), budget.limits())
        for (restored in normalSpeeds) {
            budget.simulationSpeed = restored
            assertEquals("restored at $restored", Map3DDeviceTier.HIGHER.streetLimits, budget.limits())
        }

        // Session Speed bridge parity.
        assertEquals(GameSpeed.PAUSED, GameSpeed.fromSessionSpeed(Speed.PAUSED))
        assertEquals(GameSpeed.X1, GameSpeed.fromSessionSpeed(Speed.X1))
        assertEquals(GameSpeed.X10, GameSpeed.fromSessionSpeed(Speed.X10))
        assertEquals(GameSpeed.X60, GameSpeed.fromSessionSpeed(Speed.X60))
        assertEquals(GameSpeed.NORMAL, GameSpeed.fromSessionSpeed(Speed.X600))
    }

    @Test
    fun frameTrianglesSumsModelsBoxesAndShadows() {
        val packCounts = intArrayOf(120, 450, 800)
        assertEquals(
            2 * 450 + 24 + 12,
            Map3DMotionBudget.frameTriangles(packCounts, intArrayOf(1, 1, 99), boxTriangles = 24, shadowTriangles = 12),
        )
        assertEquals(
            24 + 12,
            Map3DMotionBudget.frameTriangles(null, intArrayOf(1, 1), boxTriangles = 24, shadowTriangles = 12),
        )
    }

    // MARK: - Far models & reach

    @Test
    fun steppedDownTheFarModelsAndBoxesComeNearerAndStrongerDeviceKeepsThemFarther() {
        assertEquals(Map3DModelReach.STANDARD, Map3DLoadStep.FEWEST_ON_STREETS.reach(Map3DDeviceTier.STANDARD))
        assertEquals(Map3DModelReach.STANDARD, Map3DLoadStep.FEWEST_ON_STREETS.reach(null))
        assertEquals(Map3DModelReach(farModel = 0.5f, box = 0.8f), Map3DLoadStep.NEARER_FAR_MODELS.reach(Map3DDeviceTier.STANDARD))
        assertEquals(Map3DModelReach(farModel = 0.5f, box = 0.8f), Map3DLoadStep.FEWER_PIXELS.reach(Map3DDeviceTier.HIGHER))
        assertEquals(Map3DModelReach(farModel = 1.5f, box = 1.25f), Map3DLoadStep.FULL.reach(Map3DDeviceTier.HIGHER))
        assertEquals(Map3DModelReach(farModel = 1.5f, box = 1.25f), Map3DLoadStep.FEWER_ON_STREETS.reach(Map3DDeviceTier.HIGHER))

        assertFalse(Map3DLoadStep.NEARER_FAR_MODELS.fewerPixels)
        assertTrue(Map3DLoadStep.FEWER_PIXELS.fewerPixels)
        assertEquals(Map3DLoadStep.FEWER_ON_STREETS, Map3DLoadStep.FULL.lowered)
        assertEquals(Map3DLoadStep.FEWER_PIXELS, Map3DLoadStep.FEWER_PIXELS.lowered)
        assertEquals(Map3DLoadStep.FULL, Map3DLoadStep.FULL.raised)
        assertEquals(Map3DLoadStep.NEARER_FAR_MODELS, Map3DLoadStep.FEWER_PIXELS.raised)
    }

    // MARK: - Stepping down and up

    @Test
    fun whatIsHeavyAndWhatIsLight() {
        assertTrue(heavy.isHeavy)
        assertFalse(heavy.isLight)
        assertFalse(middling.isHeavy)
        assertFalse(middling.isLight)
        assertTrue(light.isLight)
        assertTrue(Map3DLoadGovernor.Sample(60.0, 60.0, gpuMilliseconds = 11.0, drawingStreets = true).isHeavy)
        assertFalse(Map3DLoadGovernor.Sample(60.0, 60.0, gpuMilliseconds = 8.0, drawingStreets = true).isLight)
        assertTrue(Map3DLoadGovernor.Sample(21.0, 30.0, gpuMilliseconds = 8.0, drawingStreets = true).isHeavy)
        assertTrue(Map3DLoadGovernor.Sample(30.0, 30.0, gpuMilliseconds = 12.0, drawingStreets = true).isLight)
        assertFalse(Map3DLoadGovernor.Sample(0.0, 0.0, gpuMilliseconds = 20.0, drawingStreets = true).isHeavy)
        assertFalse(Map3DLoadGovernor.Sample(60.0, 0.0, gpuMilliseconds = 0.0, drawingStreets = true).isLight)
    }

    @Test
    fun theLadderGoesThroughTheLowerTiersStreetsToEachTiersFullAndSummarySaysBothBudgets() {
        assertEquals(
            listOf("lower fewestOnStreets", "lower fewerOnStreets", "lower full", "standard full", "higher full"),
            Map3DLoadLevel.ALL.map { "${it.tier.swiftName} ${it.streets.rawValue}" },
        )
        assertEquals(listOf(2, 3, 4), Map3DDeviceTier.entries.map { Map3DLoadLevel.top(it) })
        assertEquals(
            Map3DModelReach(farModel = 1.5f, box = 1.25f),
            Map3DLoadLevel(Map3DDeviceTier.HIGHER, Map3DLoadStep.FULL).reach,
        )
        assertEquals(
            Map3DModelReach(farModel = 0.5f, box = 0.8f),
            Map3DLoadLevel(Map3DDeviceTier.HIGHER, Map3DLoadStep.FULL, Map3DLoadStep.NEARER_FAR_MODELS).reach,
        )
        assertEquals(
            "standard full · moving 600000 + scene 1600000 triangles",
            Map3DLoadLevel(Map3DDeviceTier.STANDARD, Map3DLoadStep.FULL).summary,
        )
        assertEquals(
            "lower fewestOnStreets fewerPixels · moving 250000 + scene 1000000 triangles",
            Map3DLoadLevel(Map3DDeviceTier.LOWER, Map3DLoadStep.FEWEST_ON_STREETS, Map3DLoadStep.FEWER_PIXELS).summary,
        )
        for (level in Map3DLoadLevel.ALL) {
            val scene = Map3DSceneBudget.triangles(level.tier)
            assertTrue(level.summary, level.summary.endsWith("· moving ${level.tier.triangles} + scene $scene triangles"))
            assertTrue("the still scene is the larger part of a frame", scene > level.tier.triangles)
            assertEquals("${level.debugLine(lowPower = false)} triangles", level.summary)
            assertTrue(level.debugLine(lowPower = true).endsWith(" · low power"))
        }
    }

    @Test
    fun whatIsBehindTheCPUOrTheGPU() {
        assertTrue(cpuBound.isCPUOver)
        assertFalse(cpuBound.isGPUOver)
        assertFalse(cpuBound.sparesTheGPUFirst)
        assertTrue(gpuBound.sparesTheGPUFirst)
        assertFalse("both: the order", bothBound.sparesTheGPUFirst)
        assertFalse(heavy.sparesTheGPUFirst)
        assertFalse(Map3DLoadGovernor.Sample(38.0, 60.0, gpuMilliseconds = 0.0, drawingStreets = true).isGPUOver)
        assertFalse(Map3DLoadGovernor.Sample(20.0, 30.0, cpuMilliseconds = 14.0, gpuMilliseconds = 6.0, drawingStreets = true).isCPUOver)
    }

    @Test
    fun itStepsDownInOrderAfterThreeHeavyHalfSeconds() {
        for (sample in listOf(heavy, cpuBound, bothBound)) {
            val governor = Map3DLoadGovernor()
            val levels = mutableListOf<String>()
            repeat(30) {
                if (governor.record(sample)) levels += levelText(governor)
            }
            assertEquals(
                "$sample",
                listOf(
                    "standard full full",
                    "lower full full",
                    "lower fewerOnStreets full",
                    "lower fewestOnStreets full",
                    "lower fewestOnStreets nearerFarModels",
                    "lower fewestOnStreets fewerPixels",
                ),
                levels,
            )
        }
        val other = Map3DLoadGovernor()
        for (sample in listOf(heavy, heavy, middling, heavy, heavy)) {
            assertFalse(other.record(sample))
        }
        assertEquals(4, other.rung)
    }

    @Test
    fun itTakesNoSampleWhileTheSceneHasNoChunks() {
        assertFalse(Map3DLoadGovernor.shouldSample(chunks = 0))
        assertFalse(Map3DLoadGovernor.shouldSample(chunks = 0, framePacingThrottled = true))
        assertFalse(Map3DLoadGovernor.shouldSample(chunks = 12, framePacingThrottled = true))
        assertTrue(Map3DLoadGovernor.shouldSample(chunks = 1))
        assertTrue(Map3DLoadGovernor.shouldSample(chunks = 576, framePacingThrottled = false))

        val sky = Map3DLoadGovernor.Sample(framesPerSecond = 20.0, aim = 60.0, gpuMilliseconds = 1.0, drawingStreets = false)
        val loading = Map3DLoadGovernor()
        repeat(60) { assertFalse(loading.record(sky, chunks = 0)) }
        assertEquals("no sample taken, no streak kept", Map3DLoadGovernor(), loading)

        val drawn = Map3DLoadGovernor()
        assertFalse(drawn.record(sky, chunks = 40))
        assertFalse(drawn.record(sky, chunks = 40))
        assertTrue(drawn.record(sky, chunks = 40))
        assertNotEquals("stepped down", Map3DLoadGovernor().level, drawn.level)

        val paced = Map3DLoadGovernor()
        repeat(10) { assertFalse(paced.record(heavy, chunks = 40, framePacingThrottled = true)) }
        assertEquals(Map3DLoadGovernor(), paced)
    }

    @Test
    fun theGPUBehindAloneSparesTheGPUBeforeTheStreets() {
        val governor = Map3DLoadGovernor(top = 3)
        val levels = mutableListOf<String>()
        repeat(30) {
            if (governor.record(gpuBound)) levels += levelText(governor)
        }
        assertEquals(
            listOf(
                "standard full nearerFarModels",
                "standard full fewerPixels",
                "lower full fewerPixels",
                "lower fewerOnStreets fewerPixels",
                "lower fewestOnStreets fewerPixels",
            ),
            levels,
        )

        val back = Map3DLoadGovernor(top = 3)
        repeat(6) { back.record(gpuBound) }
        assertEquals("standard full fewerPixels", levelText(back))
        repeat(20) { back.record(light) }
        assertEquals("standard full nearerFarModels", levelText(back))
        repeat(20) { back.record(light) }
        assertEquals("standard full full", levelText(back))
    }

    @Test
    fun withNothingOnTheStreetsItSparesTheGPUFirst() {
        val governor = Map3DLoadGovernor(top = 3)
        val away = cpuBound.copy(drawingStreets = false)
        repeat(3) { governor.record(away) }
        assertEquals("standard full nearerFarModels", levelText(governor))
    }

    @Test
    fun aLookThatKeepsItsPixelsStopsAtTheTrains() {
        val governor = Map3DLoadGovernor()
        governor.deepest = Map3DLoadGovernor.deepest(lowersWhenOver = false)
        repeat(60) { governor.record(heavy) }
        assertEquals("lower fewestOnStreets nearerFarModels", levelText(governor))

        val lowered = Map3DLoadGovernor()
        repeat(60) { lowered.record(gpuBound) }
        assertEquals(Map3DLoadStep.FEWER_PIXELS, lowered.level.drawing)
        lowered.deepest = Map3DLoadGovernor.deepest(lowersWhenOver = false)
        assertEquals(Map3DLoadStep.NEARER_FAR_MODELS, lowered.level.drawing)
    }

    @Test
    fun onAutomaticItStartsLowAndClimbsToItsOwnTier() {
        val cases = listOf(
            Triple(Map3DDeviceTier.LOWER, "lower fewestOnStreets full", 2),
            Triple(Map3DDeviceTier.STANDARD, "lower full full", 1),
            Triple(Map3DDeviceTier.HIGHER, "standard full full", 1),
        )
        for ((device, start, climbed) in cases) {
            val governor = Map3DLoadGovernor(
                top = Map3DLoadLevel.top(device),
                start = Map3DLoadGovernor.start(Map3DQuality.AUTOMATIC, device),
            )
            assertEquals("$device", start, levelText(governor))
            var steps = 0
            repeat(1_000) { if (governor.record(light)) steps++ }
            assertEquals("$device", climbed, steps)
            assertEquals("no higher than its own tier", Map3DLoadLevel.top(device), governor.rung)
        }
        // Decision 460: low-RAM device starts one rung lower still when no remembered rung exists.
        assertEquals(1, Map3DLoadGovernor.start(Map3DQuality.AUTOMATIC, Map3DDeviceTier.STANDARD, memory = DeviceMemoryTier.LOW_RAM_4GB))
        assertEquals(2, Map3DLoadGovernor.start(Map3DQuality.AUTOMATIC, Map3DDeviceTier.HIGHER, memory = DeviceMemoryTier.LOW_RAM_4GB))
        assertEquals(0, Map3DLoadGovernor.start(Map3DQuality.AUTOMATIC, Map3DDeviceTier.LOWER, memory = DeviceMemoryTier.LOW_RAM_4GB))
    }

    @Test
    fun batterySaverAndHighQualityStartAtTheirTop() {
        for (device in Map3DDeviceTier.entries) {
            assertEquals(2, Map3DLoadGovernor.start(Map3DQuality.SAVING, device))
            assertEquals(2, Map3DLoadGovernor.start(Map3DQuality.OFF, device))
            assertEquals(4, Map3DLoadGovernor.start(Map3DQuality.HIGH, device))
        }
        assertEquals(0, Map3DLoadGovernor.start(Map3DQuality.AUTOMATIC, device = null))
    }

    @Test
    fun theDeviceRemembersWhereItGotToForTheLookAndTheSystem() {
        val kept = Map3DLoadGovernor.remembering(3, Map3DQuality.AUTOMATIC, "26.1")
        assertEquals(3, Map3DLoadGovernor.remembered(kept, Map3DQuality.AUTOMATIC, "26.1"))
        assertEquals(3, Map3DLoadGovernor.start(Map3DQuality.AUTOMATIC, Map3DDeviceTier.STANDARD, remembered = 3))
        assertEquals(2, Map3DLoadGovernor.start(Map3DQuality.AUTOMATIC, Map3DDeviceTier.LOWER, remembered = 3))
        assertNull(Map3DLoadGovernor.remembered(kept, Map3DQuality.HIGH, "26.1"))
        assertNull(Map3DLoadGovernor.remembered(kept, Map3DQuality.AUTOMATIC, "26.2"))
        assertNull(Map3DLoadGovernor.remembered(null, Map3DQuality.AUTOMATIC, "26.1"))
        assertNull(Map3DLoadGovernor.remembered("automatic|26.1|9", Map3DQuality.AUTOMATIC, "26.1"))
        assertNull(Map3DLoadGovernor.remembered("rubbish", Map3DQuality.AUTOMATIC, "26.1"))
        assertEquals(4, Map3DLoadGovernor.start(Map3DQuality.HIGH, Map3DDeviceTier.STANDARD, remembered = 1))
        assertEquals(
            "automatic, standard full · moving 600000 + scene 1600000 triangles",
            Map3DLoadGovernor.report(kept),
        )
        assertNull(Map3DLoadGovernor.report(null))
    }

    @Test
    fun itStepsBackUpAfterTenLightSecondsAndNotBetween() {
        val governor = Map3DLoadGovernor()
        repeat(3) { governor.record(heavy) }
        assertEquals(3, governor.rung)
        repeat(19) { assertFalse(governor.record(light)) }
        governor.record(middling)
        repeat(19) { assertFalse(governor.record(light)) }
        assertEquals(3, governor.rung)
        assertTrue(governor.record(light))
        assertEquals(4, governor.rung)
        repeat(100) { assertFalse(governor.record(light)) }
    }

    @Test
    fun aStepUpTakenBackSoonWaitsTwiceAsLongNextTime() {
        val governor = Map3DLoadGovernor()
        fun down() { repeat(3) { governor.record(heavy) } }
        fun lightUntilUp(): Int {
            var windows = 0
            while (governor.rung < governor.top && windows < 1_000) {
                governor.record(light)
                windows++
            }
            return windows
        }
        down()
        assertEquals(20, lightUntilUp())
        down()
        assertEquals(40, lightUntilUp())
        down()
        assertEquals(80, lightUntilUp())
        down()
        assertEquals(160, lightUntilUp())
        down()
        assertEquals("at most 2 minutes", 240, lightUntilUp())
        repeat(Map3DLoadGovernor.RELAPSE_WINDOWS) { governor.record(middling) }
        down()
        assertEquals(240, lightUntilUp())
    }

    // MARK: - Quality & Thermal / Memory relief

    @Test
    fun theLookPicksTheTierAndEachLookSaysInALineWhatItGives() {
        for (device in Map3DDeviceTier.entries) {
            assertEquals(device, Map3DQuality.AUTOMATIC.tier(device))
            assertEquals(Map3DDeviceTier.LOWER, Map3DQuality.SAVING.tier(device))
            assertEquals(Map3DDeviceTier.LOWER, Map3DQuality.OFF.tier(device))
            assertEquals(Map3DDeviceTier.HIGHER, Map3DQuality.HIGH.tier(device))
        }
        for (quality in Map3DQuality.entries) {
            assertNull("$quality", quality.tier(null))
        }

        assertEquals("每秒 30 格、陰影與街景較少，比較不燙、比較省電。", Map3DQuality.SAVING.explanation(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("依手機的能力調整，順的時候畫得多、卡的時候少一點。", Map3DQuality.AUTOMATIC.explanation(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("畫面最豐富，手機可能發燙、耗電。", Map3DQuality.HIGH.explanation(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals(
            listOf("自動", "省電", "高畫質", "關"),
            Map3DQuality.entries.map { it.name(AdvisorLanguage.TRADITIONAL_CHINESE) },
        )

        val forbidden = listOf("triangle", "LOD", "antialias", "tier", "GPU", "三角形", "反鋸齒", "預算")
        for (quality in Map3DQuality.entries) {
            for (language in AdvisorLanguage.entries) {
                val line = quality.explanation(language)
                assertTrue("$quality $language: length ${line.length}", line.length <= 110)
                for (word in forbidden) {
                    assertFalse("$quality $language: $word", line.contains(word, ignoreCase = true))
                }
            }
        }

        // Plan & samplesPerPixel & DrawScale checks.
        assertEquals(Map3DQuality.Plan(60, fewerPixels = false, lowersWhenOver = true), Map3DQuality.AUTOMATIC.plan(false, Map3DQuality.Heat.NOMINAL))
        assertEquals(Map3DQuality.Plan(30, fewerPixels = true, lowersWhenOver = true), Map3DQuality.AUTOMATIC.plan(true, Map3DQuality.Heat.NOMINAL))
        assertEquals(Map3DQuality.Plan(30, fewerPixels = true, lowersWhenOver = true), Map3DQuality.AUTOMATIC.plan(false, Map3DQuality.Heat.SERIOUS))
        assertEquals(Map3DQuality.Plan(60, fewerPixels = false, lowersWhenOver = false), Map3DQuality.HIGH.plan(false, Map3DQuality.Heat.SERIOUS))
        assertEquals(Map3DQuality.Plan(60, fewerPixels = true, lowersWhenOver = true), Map3DQuality.HIGH.plan(true, Map3DQuality.Heat.CRITICAL))
        assertEquals(4, Map3DQuality.AUTOMATIC.samplesPerPixel(Map3DDeviceTier.HIGHER))
        assertEquals(2, Map3DQuality.AUTOMATIC.samplesPerPixel(Map3DDeviceTier.STANDARD))
        assertEquals(1, Map3DQuality.SAVING.samplesPerPixel(Map3DDeviceTier.HIGHER))
        assertEquals(4, Map3DQuality.supportedSamples(2) { it != 2 })
        assertEquals(Map3DQuality.Heat.CRITICAL, Map3DQuality.Heat.fromThermalLevel(ThermalLevel.CRITICAL))
        assertEquals(2.0, Map3DDrawScale.scale(display = 3.0, lowered = true, points = 0.0), 1e-9)
        assertEquals(3.0, Map3DDrawScale.scale(display = 3.0, lowered = false, points = 0.0), 1e-9)
        assertTrue(Map3DDrawScale.scale(display = 2.0, lowered = true, points = 1_024.0 * 1_366.0) < 1.2)
    }

    @Test
    fun highQualityStepsDownOnlyForMemoryAndHeat() {
        val governor = Map3DLoadGovernor(start = Map3DLoadGovernor.start(Map3DQuality.HIGH, Map3DDeviceTier.STANDARD))
        governor.deepest = Map3DLoadGovernor.deepest(lowersWhenOver = false)
        governor.stepsDownForLoad = false
        repeat(30) { assertFalse(governor.record(heavy)) }
        assertEquals(4, governor.rung)

        governor.relieve()
        assertEquals("lower full full", levelText(governor))
        assertEquals(2 * Map3DLoadGovernor.FIRST_RAISE_WINDOWS, governor.raiseWindows)
        governor.relieve()
        governor.relieve()
        assertEquals("lower fewestOnStreets nearerFarModels", levelText(governor))

        repeat(8 * Map3DLoadGovernor.FIRST_RAISE_WINDOWS) { governor.record(light) }
        assertEquals("lower fewestOnStreets full", levelText(governor))

        val hot = Map3DLoadGovernor()
        hot.highest = Map3DLoadGovernor.highest(Map3DQuality.Heat.CRITICAL)
        assertEquals("lower fewestOnStreets full", levelText(hot))
        repeat(1_000) { hot.record(light) }
        assertEquals(0, hot.rung)
        hot.highest = Map3DLoadGovernor.highest(Map3DQuality.Heat.SERIOUS)
        repeat(1_000) { hot.record(light) }
        assertEquals(4, hot.rung)
    }

    // MARK: - Cross-Platform Zero-Drift Checks Against Swift Originals

    @Test
    fun constantsEnumsAndTranslationsMatchSwiftOriginals() {
        // Map3DMotionBudget.swift constants & tables.
        assertTrue("public static let highSpeedThreshold: GameSpeed = .x60" in swiftBudget)
        assertTrue("case .lower: 250_000" in swiftBudget)
        assertTrue("case .standard: 600_000" in swiftBudget)
        assertTrue("case .higher: 1_000_000" in swiftBudget)
        assertTrue("buses: 10)" in swiftBudget)
        assertTrue("Map3DStreetLimits(people: 1_000, vehicles: 280, buses: 45)" in swiftBudget)
        assertTrue("public static let personTriangles = 70" in swiftBudget)
        assertTrue("public static let vehicleTriangles = 300" in swiftBudget)
        assertTrue("public static let busTriangles = 2_300" in swiftBudget)
        assertTrue("public static let leastShare: Float = 0.1" in swiftBudget)
        assertTrue("public static let heavyWindows = 3" in swiftBudget)
        assertTrue("public static let firstRaiseWindows = 20" in swiftBudget)
        assertTrue("public static let mostRaiseWindows = 240" in swiftBudget)
        assertTrue("public static let relapseWindows = 30" in swiftBudget)

        assertEquals(70, Map3DMotionBudget.PERSON_TRIANGLES)
        assertEquals(300, Map3DMotionBudget.VEHICLE_TRIANGLES)
        assertEquals(2_300, Map3DMotionBudget.BUS_TRIANGLES)
        assertEquals(0.1f, Map3DMotionBudget.LEAST_SHARE, 0f)
        assertEquals(3, Map3DLoadGovernor.HEAVY_WINDOWS)
        assertEquals(20, Map3DLoadGovernor.FIRST_RAISE_WINDOWS)
        assertEquals(240, Map3DLoadGovernor.MOST_RAISE_WINDOWS)
        assertEquals(30, Map3DLoadGovernor.RELAPSE_WINDOWS)

        // Enum cases in order.
        val loadStepsSwift = Regex("""case\s+full,\s*fewerOnStreets,\s*fewestOnStreets,\s*nearerFarModels,\s*fewerPixels""")
        assertTrue(loadStepsSwift.containsMatchIn(swiftBudget))
        assertEquals(
            listOf("full", "fewerOnStreets", "fewestOnStreets", "nearerFarModels", "fewerPixels"),
            Map3DLoadStep.entries.map { it.rawValue },
        )
        assertTrue("case lower, standard, higher" in swiftBudget)
        assertEquals(listOf("lower", "standard", "higher"), Map3DDeviceTier.entries.map { it.swiftName })

        // Collaborator Swift sources: GameClock, Map3DStreetLife, Map3DDrawScale, Map3DSceneBudget, Map3DQuality.
        val clockSwift = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Time/GameClock.swift").readText()
        for (speed in GameSpeed.entries) {
            assertTrue("case ${speed.rawValue}" in clockSwift)
            assertTrue("case .${speed.rawValue}: ${speed.tenthsPerTick}" in clockSwift)
        }

        val streetSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DStreetLife.swift").readText()
        assertTrue("public static let mostBuses = 30" in streetSwift)
        assertTrue("case .reduced: 300" in streetSwift)
        assertTrue("case .full: 700" in streetSwift)
        assertTrue("case .reduced: 90" in streetSwift)
        assertTrue("case .full: 180" in streetSwift)

        val drawScaleSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DDrawScale.swift").readText()
        assertTrue("public static let lowered: Double = 2" in drawScaleSwift)
        assertTrue("public static let budget = 0.6" in drawScaleSwift)
        assertTrue("public static let mostLoweredPixels: Double = 1_700_000" in drawScaleSwift)

        val sceneBudgetSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DSceneBudget.swift").readText()
        assertTrue("case .higher?: 2_400_000" in sceneBudgetSwift)
        assertTrue("case .standard?: 1_600_000" in sceneBudgetSwift)
        assertTrue("case .lower?, nil: 1_000_000" in sceneBudgetSwift)

        val qualitySwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DQuality.swift").readText()
        assertTrue("public static let key = \"map3D.quality\"" in qualitySwift)
        assertTrue("public static let lowestFamilyFor3D = 7" in qualitySwift)
        val japaneseFiles = listOf("Japanese_A_C.swift", "Japanese_D_K.swift", "Japanese_L_O.swift", "Japanese_P_S.swift", "Japanese_T_Z.swift", "Japanese_Other.swift")
            .joinToString("\n") {
                StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/$it").readText()
            }
        for (quality in Map3DQuality.entries) {
            assertTrue("\"${quality.name(AdvisorLanguage.ENGLISH)}\"" in qualitySwift)
            assertTrue("\"${quality.name(AdvisorLanguage.TRADITIONAL_CHINESE)}\"" in qualitySwift)
            assertTrue("${quality.name(AdvisorLanguage.ENGLISH)}\t${quality.name(AdvisorLanguage.JAPANESE)}" in japaneseFiles)
            assertTrue("\"${quality.explanation(AdvisorLanguage.ENGLISH)}\"" in qualitySwift)
            assertTrue("\"${quality.explanation(AdvisorLanguage.TRADITIONAL_CHINESE)}\"" in qualitySwift)
            assertTrue("${quality.explanation(AdvisorLanguage.ENGLISH)}\t${quality.explanation(AdvisorLanguage.JAPANESE)}" in japaneseFiles)
        }

        // Pure Kotlin check.
        val ktSource = StringsAndWiringTestSources.source("Map3DMotionBudget.kt")
        assertFalse(Regex("""(?m)^import (android|androidx|com\.google)\.""").containsMatchIn(ktSource))
    }

    @Test
    fun swiftMotionBudgetSourceHashLockMatchesPortedContract() {
        assertEquals(
            "Map3DMotionBudget.swift changed on iOS — port the diff to Kotlin before updating this hash lock.",
            IOS_SWIFT_HASH,
            fnv1a64(stripSwiftCommentsAndWhitespace(swiftBudget)),
        )
    }

    private fun stripSwiftCommentsAndWhitespace(text: String): String {
        val out = StringBuilder(text.length)
        var i = 0
        val n = text.length
        var inStr = false
        while (i < n) {
            val c = text[i]
            if (inStr) {
                out.append(c)
                if (c == '\\' && i + 1 < n) {
                    out.append(text[i + 1])
                    i += 2
                    continue
                }
                if (c == '"') inStr = false
                i++
                continue
            }
            if (c == '/' && i + 1 < n && text[i + 1] == '/') {
                while (i < n && text[i] != '\n') i++
                continue
            }
            if (c == '/' && i + 1 < n && text[i + 1] == '*') {
                var depth = 1
                i += 2
                while (i < n && depth > 0) {
                    if (text[i] == '/' && i + 1 < n && text[i + 1] == '*') {
                        depth++
                        i += 2
                    } else if (text[i] == '*' && i + 1 < n && text[i + 1] == '/') {
                        depth--
                        i += 2
                    } else {
                        i++
                    }
                }
                continue
            }
            if (c == '"') {
                inStr = true
                out.append(c)
                i++
                continue
            }
            if (!c.isWhitespace()) out.append(c)
            i++
        }
        return out.toString()
    }

    private fun fnv1a64(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        }
        return digest.toString(16).padStart(16, '0')
    }

    private companion object {
        const val IOS_SWIFT_HASH = "eb373c4c79fd42f6"
    }
}
