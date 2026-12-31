package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import kotlin.math.PI
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DPassengerWindowSeatEngine as Engine
import io.github.a91453.railwaygame.Map3DPassengerWindowSeatRegistry as Spec

/**
 * Decision 2064: Android verification and cross-platform drift lock for
 * [Map3DPassengerWindowSeatRegistry] and [Map3DPassengerWindowSeatEngine].
 *
 * Covers every rule and boundary of the iOS test suite, checks broken-registry
 * diagnostics, reads the two Swift files as text to lock all 57 constants,
 * trig tables, 11 enums, 18 structs, tables and 50 function hashes, and checks
 * 80,000 randomized + boundary answers against Swift 6.4.4's ground truth.
 */
class Map3DPassengerWindowSeatEngineTest {
    private fun poseInput(
        trainSeed: ULong = 2_064uL,
        stopSequenceIndex: Long = 0L,
        carCount: Long = 4L,
        layout: Map3DPassengerSeatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
        carLengthMm: Long = 20_000L,
        carWidthMm: Long = 2_900L,
        carGapMm: Long = 600L,
        loadPermille: Long = 500L,
        isReversed: Boolean = false,
        seatsAlignedToTravel: Boolean = true,
        leftWaterSharePermille: Long = 0L,
        rightWaterSharePermille: Long = 0L,
        sunElevationDecideg: Long? = null,
        sunRelativeBearingDecideg: Long? = null,
        selection: Map3DPassengerWindowSeatSelection = Map3DPassengerWindowSeatSelection(0L, 0L, Map3DWindowSide.LEFT),
        carSegments: List<Map3DCarSegmentMm> = emptyList(),
        fallbackTrainMiddleMm: Map3DPointMm = Map3DPointMm(0L, 0L, 0L),
        fallbackHeadingDecideg: Long = 0L,
        fallbackInTunnel: Boolean = false,
    ) = Map3DPassengerWindowSeatInput(
        trainSeed = trainSeed,
        stopSequenceIndex = stopSequenceIndex,
        carCount = carCount,
        layout = layout,
        carLengthMm = carLengthMm,
        carWidthMm = carWidthMm,
        carGapMm = carGapMm,
        loadPermille = loadPermille,
        isReversed = isReversed,
        seatsAlignedToTravel = seatsAlignedToTravel,
        leftWaterSharePermille = leftWaterSharePermille,
        rightWaterSharePermille = rightWaterSharePermille,
        sunElevationDecideg = sunElevationDecideg,
        sunRelativeBearingDecideg = sunRelativeBearingDecideg,
        selection = selection,
        carSegments = carSegments,
        fallbackTrainMiddleMm = fallbackTrainMiddleMm,
        fallbackHeadingDecideg = fallbackHeadingDecideg,
        fallbackInTunnel = fallbackInTunnel,
    )

    private fun numbered(prefix: String, count: Int) = (1..count).map { prefix + "$it".padStart(2, '0') }

    // Registry & geometry alignment

    @Test
    fun registryHoldsTogether() {
        assertEquals(emptyList<String>(), Spec.problems())
        assertEquals(57, Spec.CONSTANTS.size)
        assertEquals(12, Spec.SCENARIOS.size)
        assertEquals(16, Spec.CASES.size)
        assertEquals(numbered("V", 16), Spec.CASES.map { it.id })
        assertEquals(numbered("S", 12), Spec.SCENARIOS.map { it.id })
        assertEquals(Map3DSeatScenarioRegion.entries.toSet(), Spec.SCENARIOS.map { it.region }.toSet())
        assertEquals(Map3DSeatCaseFocus.entries.toSet(), Spec.SCENARIOS.map { it.focus }.toSet())
        assertEquals(Map3DPassengerSeatLayout.entries.toSet(), Spec.SCENARIOS.map { it.layout }.toSet())
        assertEquals(Spec.CASES.map { it.id }.toSet(), Spec.SCENARIOS.flatMap { it.caseIDs }.toSet())
    }

    @Test
    fun constantTableListsEveryValueWithItsProvenance() {
        val names = Spec.CONSTANTS.map { it.name }
        assertEquals(names.toSet().size, names.size)
        assertEquals(57, names.size)
        val exact = Spec.CONSTANTS.filter { it.provenance == Map3DSeatContractProvenance.EXACT_MATH }.map { it.name }.toSet()
        assertEquals(
            setOf(
                "minCarCount", "minCarGapMm", "defaultWindowEyeAcrossMm", "minVacantSeatsPerSide",
                "sunsetMinElevationDecideg", "backwardFacingBonusScore", "permilleScale", "mmPerMetre",
                "fixedUnitScale", "fullCircleDecideg", "halfCircleDecideg", "quarterCircleDecideg",
            ),
            exact,
        )
        assertEquals(Spec.CONSTANTS.size - exact.size, Spec.pendingConstants.size)
        assertTrue(Spec.pendingConstants.all { it.provenance == Map3DSeatContractProvenance.GAME_DEFAULT })
        assertEquals(Spec.DEFAULT_CAR_WIDTH_MM / 2L + Spec.WINDOW_BODY_CLEARANCE_MM, Spec.DEFAULT_WINDOW_EYE_ACROSS_MM)
        assertEquals(1_590L, Spec.DEFAULT_WINDOW_EYE_ACROSS_MM)
    }

    // Rule 1, three seat layouts & consist clamping

    @Test
    fun threeLayoutsDeriveExpectedRowFormatsAndSeatCodes() {
        val commuter = Engine.layoutProfile(
            Map3DSeatLayoutInput(Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL, 6L, 20_000L, 2_900L, 600L, false, false),
        )
        assertEquals(Map3DSeatRowFormat.LONGITUDINAL_BENCH, commuter.rowFormat)
        assertEquals(4L, commuter.baysPerSide)
        assertEquals(8L, commuter.seatsPerCar)
        assertEquals(48L, commuter.totalWindowSeats)
        assertEquals("L1", Engine.seatCode(commuter.rowFormat, 0L, Map3DWindowSide.LEFT))
        assertEquals("R4", Engine.seatCode(commuter.rowFormat, 3L, Map3DWindowSide.RIGHT))

        val regional = Engine.layoutProfile(
            Map3DSeatLayoutInput(Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE, 4L, 20_000L, 2_900L, 600L, false, false),
        )
        assertEquals(Map3DSeatRowFormat.TRANSVERSE2X2, regional.rowFormat)
        assertEquals(10L, regional.baysPerSide)
        assertEquals("1A", Engine.seatCode(regional.rowFormat, 0L, Map3DWindowSide.LEFT))
        assertEquals("10D", Engine.seatCode(regional.rowFormat, 9L, Map3DWindowSide.RIGHT))

        val express2x2 = Engine.layoutProfile(
            Map3DSeatLayoutInput(Map3DPassengerSeatLayout.EXPRESS_RESERVED, 12L, 20_000L, 3_199L, 600L, false, true),
        )
        assertEquals(Map3DSeatRowFormat.RESERVED2X2, express2x2.rowFormat)
        assertEquals(14L, express2x2.baysPerSide)
        assertEquals("14D", Engine.seatCode(express2x2.rowFormat, 13L, Map3DWindowSide.RIGHT))

        val express3x2 = Engine.layoutProfile(
            Map3DSeatLayoutInput(Map3DPassengerSeatLayout.EXPRESS_RESERVED, 16L, 25_000L, 3_200L, 600L, false, true),
        )
        assertEquals(Map3DSeatRowFormat.RESERVED3X2, express3x2.rowFormat)
        assertEquals(16L, express3x2.baysPerSide)
        assertEquals("16E", Engine.seatCode(express3x2.rowFormat, 15L, Map3DWindowSide.RIGHT))
        assertFalse(express3x2.wasInputClamped)
    }

    @Test
    fun invalidConsistIsSafelyClampedAndBaysStayInsideEndGuard() {
        val low = Engine.layoutProfile(
            Map3DSeatLayoutInput(Map3DPassengerSeatLayout.EXPRESS_RESERVED, -10L, -500L, 0L, -100L, false, true),
        )
        assertTrue(low.wasInputClamped)
        assertEquals(Spec.MIN_CAR_COUNT, low.clampedCarCount)
        assertEquals(Spec.MIN_CAR_LENGTH_MM, low.clampedCarLengthMm)
        assertEquals(Spec.MIN_CAR_WIDTH_MM, low.clampedCarWidthMm)
        assertEquals(Spec.MIN_CAR_GAP_MM, low.clampedCarGapMm)
        assertEquals(1_500L, Spec.END_CLEARANCE_GUARD_MM)
        assertEquals(2_500L, Engine.bayLocalLongitudinalMm(low.layout, low.clampedCarLengthMm, low.baysPerSide, 0L))
        val usableHalf = low.clampedCarLengthMm / 2L - Spec.END_CLEARANCE_GUARD_MM
        for (bay in 0L until low.baysPerSide) {
            val offset = Engine.bayLocalLongitudinalMm(low.layout, low.clampedCarLengthMm, low.baysPerSide, bay)
            val mirror = Engine.bayLocalLongitudinalMm(low.layout, low.clampedCarLengthMm, low.baysPerSide, low.baysPerSide - 1L - bay)
            assertTrue(abs(offset) <= usableHalf)
            assertEquals(-mirror, offset)
        }
        assertEquals(0L, Engine.bayLocalLongitudinalMm(Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL, 20_000L, 1L, 0L))

        val high = Engine.layoutProfile(
            Map3DSeatLayoutInput(Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL, 99L, 100_000L, 9_999L, 50_000L, false, false),
        )
        assertTrue(high.wasInputClamped)
        assertEquals(Spec.MAX_CAR_COUNT, high.clampedCarCount)
        assertEquals(Spec.MAX_CAR_LENGTH_MM, high.clampedCarLengthMm)
        assertEquals(Spec.MAX_CAR_WIDTH_MM, high.clampedCarWidthMm)
        assertEquals(Spec.MAX_CAR_GAP_MM, high.clampedCarGapMm)
    }

    // Rule 2, deterministic occupancy, 90% cap & guaranteed vacant seat per side

    @Test
    fun occupancyRespectsNinetyPercentCapAndPerSideVacancyFloorAcrossSeeds() {
        for (layout in Map3DPassengerSeatLayout.entries) {
            val length = if (layout == Map3DPassengerSeatLayout.EXPRESS_RESERVED) 25_000L else 20_000L
            val width = if (layout == Map3DPassengerSeatLayout.EXPRESS_RESERVED) 3_380L else 2_900L
            for (seed in 1uL..120uL) {
                val map = Engine.evaluateOccupancy(
                    Map3DSeatOccupancyInput(
                        trainSeed = seed * 1_000_003uL,
                        stopSequenceIndex = (seed % 7uL).toLong(),
                        layout = layout,
                        carCount = 8L,
                        carIndex = (seed % 8uL).toLong(),
                        carLengthMm = length,
                        carWidthMm = width,
                        loadPermille = 1_000L,
                        isReversed = seed % 2uL == 0uL,
                        seatsAlignedToTravel = true,
                    ),
                )
                assertEquals(Spec.MAX_OCCUPANCY_PERMILLE, map.effectiveLoadPermille)
                assertTrue(map.leftVacantCount >= Spec.MIN_VACANT_SEATS_PER_SIDE)
                assertTrue(map.rightVacantCount >= Spec.MIN_VACANT_SEATS_PER_SIDE)
                assertTrue(map.leftOccupiedCount * Spec.PERMILLE_SCALE <= map.baysPerSide * Spec.MAX_OCCUPANCY_PERMILLE)
                assertTrue(map.rightOccupiedCount * Spec.PERMILLE_SCALE <= map.baysPerSide * Spec.MAX_OCCUPANCY_PERMILLE)
                assertFalse(map.recommendedVacant.isOccupied)
            }
        }
        // Single-bay car always remains vacant (0 occupied, 1 vacant).
        assertEquals(listOf(false), Engine.sideOccupancyFlags(1uL, 0L, 0L, 1L, Map3DWindowSide.LEFT, 1_000L))
    }

    @Test
    fun occupancyIsMonotonicWithLoadAndStableWithinStop() {
        for (side in Map3DWindowSide.entries) {
            var prev = List(16) { false }
            for (load in 0L..1_000L step 25L) {
                val cur = Engine.sideOccupancyFlags(42_064uL, 3L, 2L, 16L, side, load)
                for (i in 0 until 16) {
                    if (prev[i]) assertTrue("occupied seat dropped when load increased to $load", cur[i])
                }
                prev = cur
            }
        }
        val s0 = Engine.sideOccupancyFlags(42_064uL, 3L, 2L, 14L, Map3DWindowSide.LEFT, 600L)
        val s1 = Engine.sideOccupancyFlags(42_064uL, 3L, 2L, 14L, Map3DWindowSide.LEFT, 600L)
        val nextStop = Engine.sideOccupancyFlags(42_064uL, 4L, 2L, 14L, Map3DWindowSide.LEFT, 600L)
        assertEquals(s0, s1)
        assertNotEquals(s0, nextStop)

        // Exact roll boundary: roll == effLoad stays vacant, roll + 1 becomes occupied.
        val h0 = Engine.seatOccupancyHash(42_064uL, 3L, 2L, 0L, Map3DWindowSide.LEFT)
        val exactRoll = (h0 % Spec.PERMILLE_SCALE.toULong()).toLong()
        assertTrue(exactRoll in 1L until Spec.MAX_OCCUPANCY_PERMILLE)
        assertFalse(Engine.sideOccupancyFlags(42_064uL, 3L, 2L, 14L, Map3DWindowSide.LEFT, exactRoll)[0])
        assertTrue(Engine.sideOccupancyFlags(42_064uL, 3L, 2L, 14L, Map3DWindowSide.LEFT, exactRoll + 1L)[0])
    }

    @Test
    fun effectiveLoadFromCountsHandlesZeroAndLongMaxWithoutOverflow() {
        assertEquals(0L, Engine.effectiveLoadPermille(onboardPassengers = -5L, ratedCapacity = 100L))
        assertEquals(0L, Engine.effectiveLoadPermille(onboardPassengers = 0L, ratedCapacity = 100L))
        assertEquals(900L, Engine.effectiveLoadPermille(onboardPassengers = 50L, ratedCapacity = 0L))
        assertEquals(450L, Engine.effectiveLoadPermille(onboardPassengers = 450L, ratedCapacity = 1_000L))
        assertEquals(900L, Engine.effectiveLoadPermille(onboardPassengers = 950L, ratedCapacity = 1_000L))
        assertEquals(900L, Engine.effectiveLoadPermille(onboardPassengers = Long.MAX_VALUE - 1L, ratedCapacity = Long.MAX_VALUE))
        assertEquals(499L, Engine.effectiveLoadPermille(onboardPassengers = Long.MAX_VALUE / 2L, ratedCapacity = Long.MAX_VALUE))
    }

    // Rule 3, scenic hints & seat facing

    @Test
    fun scenicOceanAndSunsetBoundaries() {
        val edgeOcean = Engine.evaluateScenicHints(Map3DScenicHintInput(600L, 399L, null, null, false))
        assertEquals(Map3DScenicWindowHint.OCEAN, edgeOcean.travelLeft)
        assertEquals(Map3DScenicWindowHint.NONE, edgeOcean.travelRight)

        val justBelowOcean = Engine.evaluateScenicHints(Map3DScenicHintInput(599L, 0L, null, null, false))
        assertEquals(Map3DScenicWindowHint.NONE, justBelowOcean.travelLeft)

        val bridgeBothWater = Engine.evaluateScenicHints(Map3DScenicHintInput(900L, 400L, null, null, false))
        assertEquals(Map3DScenicWindowHint.NONE, bridgeBothWater.travelLeft)

        val lowElev = Engine.evaluateScenicHints(Map3DScenicHintInput(0L, 0L, 0L, -450L, false))
        assertEquals(Map3DScenicWindowHint.SUNSET, lowElev.travelLeft)
        val highElev = Engine.evaluateScenicHints(Map3DScenicHintInput(0L, 0L, 180L, 1_350L, false))
        assertEquals(Map3DScenicWindowHint.SUNSET, highElev.travelRight)
        val tooHighElev = Engine.evaluateScenicHints(Map3DScenicHintInput(0L, 0L, 181L, 900L, false))
        assertEquals(Map3DScenicWindowHint.NONE, tooHighElev.travelRight)
        val belowHorizon = Engine.evaluateScenicHints(Map3DScenicHintInput(0L, 0L, -1L, 900L, false))
        assertEquals(Map3DScenicWindowHint.NONE, belowHorizon.travelRight)
        val aheadSun = Engine.evaluateScenicHints(Map3DScenicHintInput(0L, 0L, 100L, 449L, false))
        assertEquals(Map3DScenicWindowHint.NONE, aheadSun.travelRight)
        val behindSun = Engine.evaluateScenicHints(Map3DScenicHintInput(0L, 0L, 100L, -1_351L, false))
        assertEquals(Map3DScenicWindowHint.NONE, behindSun.travelLeft)

        val reversed = Engine.evaluateScenicHints(Map3DScenicHintInput(800L, 50L, 100L, -900L + 3_600L, true))
        assertEquals(Map3DScenicWindowHint.OCEAN_AND_SUNSET, reversed.travelLeft)
        assertEquals(Map3DScenicWindowHint.OCEAN_AND_SUNSET, reversed.carRight)
        assertEquals(Map3DScenicWindowHint.NONE, reversed.carLeft)
    }

    @Test
    fun seatFacingCoversAllThreeLayoutsAndReversal() {
        assertEquals(
            Map3DSeatFacing.SIDE_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL, 0L, isReversed = false, seatsAlignedToTravel = true),
        )
        assertEquals(
            Map3DSeatFacing.SIDE_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL, 1L, isReversed = true, seatsAlignedToTravel = false),
        )
        assertEquals(
            Map3DSeatFacing.FORWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE, 0L, isReversed = false, seatsAlignedToTravel = false),
        )
        assertEquals(
            Map3DSeatFacing.BACKWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE, 1L, isReversed = false, seatsAlignedToTravel = false),
        )
        assertEquals(
            Map3DSeatFacing.BACKWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE, 0L, isReversed = true, seatsAlignedToTravel = false),
        )
        assertEquals(
            Map3DSeatFacing.FORWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE, 1L, isReversed = true, seatsAlignedToTravel = false),
        )
        assertEquals(
            Map3DSeatFacing.FORWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE, 1L, isReversed = true, seatsAlignedToTravel = true),
        )
        assertEquals(
            Map3DSeatFacing.FORWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.EXPRESS_RESERVED, 4L, isReversed = true, seatsAlignedToTravel = true),
        )
        assertEquals(
            Map3DSeatFacing.BACKWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.EXPRESS_RESERVED, 4L, isReversed = true, seatsAlignedToTravel = false),
        )
        assertEquals(
            Map3DSeatFacing.FORWARD_FACING,
            Engine.seatFacing(Map3DPassengerSeatLayout.EXPRESS_RESERVED, 4L, isReversed = false, seatsAlignedToTravel = false),
        )
    }

    // Rule 4, pure-integer trig, curved carSegments & extreme defense

    @Test
    fun integerTrigRoundTripsAcrossEntireCircleAndHandlesExtremes() {
        for (heading in 0L until Spec.FULL_CIRCLE_DECIDEG) {
            val (sinH, cosH) = Engine.sinCosMillionths(heading)
            val recovered = Engine.atan2HeadingDecideg(dx = sinH, dz = -cosH)
            assertEquals("round-trip failed at heading $heading", heading, recovered)
        }
        assertEquals(500_000L, Engine.sinCosMillionths(300L).first)
        assertEquals(866_025L, Engine.sinCosMillionths(300L).second)
        assertEquals(577_350L, Spec.TAN_MILLIONTHS[30])
        assertEquals(300L, Engine.atan2HeadingDecideg(577_350L, -1_000_000L))
        assertEquals(0L, Engine.isqrt64(-10L))
        assertEquals(0L, Engine.isqrt64(0L))
        assertEquals(1L, Engine.isqrt64(1L))
        assertEquals(1L, Engine.isqrt64(3L))
        assertEquals(2L, Engine.isqrt64(4L))
        assertEquals(3_037_000_499L, Engine.isqrt64(Long.MAX_VALUE))
        assertEquals(1_792L, Engine.normalizeHeading(Long.MIN_VALUE))
        assertEquals(1_792L, Engine.normalizeSignedBearing(Long.MIN_VALUE))
        assertEquals(0L, Engine.atan2HeadingDecideg(0L, 0L))
        assertEquals(2_700L, Engine.atan2HeadingDecideg(Long.MIN_VALUE, 0L))
        assertEquals(900L, Engine.atan2HeadingDecideg(Long.MAX_VALUE, 0L))
        assertEquals(0L, Engine.atan2HeadingDecideg(0L, Long.MIN_VALUE))
        assertEquals(1_800L, Engine.atan2HeadingDecideg(0L, Long.MAX_VALUE))
    }

    @Test
    fun curvedSegmentTracksCarTangentAndRejectsInvalidSegments() {
        val segs = listOf(
            Map3DCarSegmentMm(0L, 0L, -10_000L, 0L, 0L, 10_000L, inTunnel = false),
            Map3DCarSegmentMm(20_000L, 0L, 0L, 0L, 0L, 0L, inTunnel = true),
        )
        val car1 = Engine.resolve(
            poseInput(
                carCount = 2L,
                selection = Map3DPassengerWindowSeatSelection(1L, 0L, Map3DWindowSide.RIGHT),
                carSegments = segs,
            ),
        )
        assertEquals(Map3DSeatPoseSource.CAR_SEGMENT, car1.pose.poseSource)
        assertTrue(car1.pose.inTunnel)
        assertEquals(900L, car1.pose.carHeadingDecideg)
        assertEquals(1_800L, car1.pose.lookHeadingDecideg)
        assertEquals(Map3DPointMm(16_825L, 2_000L, 1_590L), car1.pose.worldEyeMm)

        val params = Engine.windowPoseFloatParams(car1.pose)
        assertEquals(1.59, params.acrossMetres, 1e-6)
        assertEquals(2.0, params.heightMetres, 1e-6)
        assertEquals(2.0 * PI / 180.0, params.lookDownRadians, 1e-6)
        assertFalse(params.isLeftWindow)

        val overLongSegs = listOf(
            Map3DCarSegmentMm(150_000L, 0L, 0L, 0L, 0L, 0L, inTunnel = false),
        )
        val overLongFallback = Engine.resolve(
            poseInput(
                carCount = 1L,
                selection = Map3DPassengerWindowSeatSelection(0L, 0L, Map3DWindowSide.LEFT),
                carSegments = overLongSegs,
            ),
        )
        assertEquals(Map3DSeatPoseSource.TRAIN_MIDDLE_FALLBACK, overLongFallback.pose.poseSource)

        val extremeSegs = listOf(
            Map3DCarSegmentMm(Long.MAX_VALUE, 0L, 0L, Long.MIN_VALUE, 0L, 0L, inTunnel = false),
        )
        val fallback = Engine.resolve(
            poseInput(
                carCount = 1L,
                selection = Map3DPassengerWindowSeatSelection(-999L, 999L, Map3DWindowSide.LEFT),
                carSegments = extremeSegs,
                fallbackTrainMiddleMm = Map3DPointMm(Long.MAX_VALUE, Long.MIN_VALUE, 0L),
                fallbackHeadingDecideg = Long.MIN_VALUE,
                fallbackInTunnel = true,
            ),
        )
        assertEquals(Map3DSeatPoseSource.TRAIN_MIDDLE_FALLBACK, fallback.pose.poseSource)
        assertTrue(fallback.pose.wasSelectionClamped)
        assertTrue(fallback.pose.inTunnel)
        assertEquals(0L, fallback.pose.clampedSelection.carIndex)
        assertEquals(13L, fallback.pose.clampedSelection.bayIndex)
    }

    @Test
    fun floatingPointBoundarySanitizersDefendAgainstNaNAndInfinity() {
        assertEquals(2_000L, Engine.sanitizeMetresToMm(Double.NaN, 2_000L, 0L, 5_000L))
        assertEquals(2_000L, Engine.sanitizeMetresToMm(Double.POSITIVE_INFINITY, 2_000L, 0L, 5_000L))
        assertEquals(2_000L, Engine.sanitizeMetresToMm(Double.NEGATIVE_INFINITY, 2_000L, 0L, 5_000L))
        assertEquals(Long.MAX_VALUE, Engine.sanitizeMetresToMm(1e308, 0L, Long.MIN_VALUE, Long.MAX_VALUE))
        assertEquals(Long.MIN_VALUE, Engine.sanitizeMetresToMm(-1e308, 0L, Long.MIN_VALUE, Long.MAX_VALUE))
        assertEquals(1_501L, Engine.sanitizeMetresToMm(1.5005, 0L))
        assertEquals(-1_501L, Engine.sanitizeMetresToMm(-1.5005, 0L))

        assertEquals(900L, Engine.sanitizeDegreesToDecideg(Double.NaN, 900L))
        assertEquals(900L, Engine.sanitizeDegreesToDecideg(Double.POSITIVE_INFINITY, 900L))
        assertEquals(903L, Engine.sanitizeDegreesToDecideg(450.25, 0L))
        assertEquals(-901L, Engine.sanitizeDegreesToDecideg(-90.05, 0L))

        assertEquals(0L, Engine.sanitizeRatioToPermille(Double.NaN))
        assertEquals(0L, Engine.sanitizeRatioToPermille(Double.NEGATIVE_INFINITY))
        assertEquals(0L, Engine.sanitizeRatioToPermille(Double.POSITIVE_INFINITY))
        assertEquals(0L, Engine.sanitizeRatioToPermille(-0.2))
        assertEquals(1_000L, Engine.sanitizeRatioToPermille(1.8))
        assertEquals(1_000L, Engine.sanitizeRatioToPermille(1e308))
        assertEquals(0L, Engine.sanitizeRatioToPermille(-1e308))
        assertEquals(756L, Engine.sanitizeRatioToPermille(0.7555))

        assertNull(Engine.sanitizeSegment(Double.NaN, 0.0, -10.0, 0.0, 0.0, 10.0, false))
        assertNull(Engine.sanitizeSegment(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, false))
        assertEquals(
            Map3DCarSegmentMm(0L, 12_600L, -10_000L, 0L, 12_000L, 10_000L, true),
            Engine.sanitizeSegment(0.0, 12.6, -10.0, 0.0, 12.0, 10.0, true),
        )
    }

    @Test
    fun accessibilitySummariesAcrossThreeLocales() {
        val result = Engine.resolve(
            poseInput(
                carCount = 4L,
                layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
                loadPermille = 0L,
                leftWaterSharePermille = 850L,
                rightWaterSharePermille = 50L,
                sunElevationDecideg = 100L,
                sunRelativeBearingDecideg = -900L,
                selection = Map3DPassengerWindowSeatSelection(2L, 5L, Map3DWindowSide.LEFT),
            ),
        )
        val slot = result.carMap.seats[5 * 2]
        assertEquals("第 3 節・左窗・6A・順向・靠海夕陽・空位", Engine.accessibilitySummary(slot, Map3DSeatTextLocale.ZH_HANT))
        assertEquals("Car 3 · Left Window · 6A · Forward · Ocean & Sunset · Available", Engine.accessibilitySummary(slot, Map3DSeatTextLocale.EN))
        assertEquals("3号車・左窓・6A・進行方向・海と夕日・空席", Engine.accessibilitySummary(slot, Map3DSeatTextLocale.JA))
    }

    // Worked cases & decision lock

    @Test
    fun workedCasesMatchTheRegistryWordForWord() {
        assertEquals(emptyList<String>(), Engine.mismatches())
        assertEquals(Spec.CASES.map { it.expectedLine }, Engine.allLines())
        for (item in Spec.CASES) assertTrue(item.id, item.expectedLine.startsWith(item.id + " "))
    }

    @Test
    fun workedCasesMatchTheDecisionWordForWord() {
        val text = StringsAndWiringTestSources.repositoryFile("docs/decisions/2064.md").readText()
        assertTrue(text.startsWith("### 2064. "))
        var inside = false
        val lines = mutableListOf<String>()
        for (line in text.lines()) {
            if (line.startsWith("```")) {
                inside = !inside
            } else if (inside && Regex("V.. .+").matches(line)) {
                lines += line
            }
        }
        assertEquals(lines, Engine.allLines())
        for (constant in Spec.pendingConstants) {
            assertTrue("the decision does not list ${constant.name}", "`${constant.name}`" in text)
        }
    }

    @Test
    fun aBrokenRegistryIsReported() {
        fun case(index: Int, change: (Map3DPassengerWindowSeatCase) -> Map3DPassengerWindowSeatCase) =
            Spec.CASES.mapIndexed { i, item -> if (i == index) change(item) else item }
        fun scenario(index: Int, change: (Map3DSeatScenario) -> Map3DSeatScenario) =
            Spec.SCENARIOS.mapIndexed { i, item -> if (i == index) change(item) else item }

        val twice = Spec.CONSTANTS + Spec.CONSTANTS.first { it.name == "minCarCount" }
        assertEquals(listOf("constant minCarCount listed twice"), Spec.problems(constants = twice))
        assertEquals(listOf("sinMillionths table malformed"), Spec.problems(sinTable = Spec.SIN_MILLIONTHS.dropLast(1)))
        assertEquals(listOf("tanMillionths table malformed"), Spec.problems(tanTable = Spec.TAN_MILLIONTHS.dropLast(1)))
        assertEquals(
            listOf("11 scenarios, not 12", "V16 names unknown scenario S12"),
            Spec.problems(scenarios = Spec.SCENARIOS.dropLast(1)),
        )
        assertEquals(
            listOf("15 cases, not 16", "S12 lists V16, which is not its case"),
            Spec.problems(cases = Spec.CASES.dropLast(1)),
        )
        assertEquals(
            listOf("duplicate case id", "case 2 is V01, not V02", "V01 line does not start with its id", "S02 does not list V01", "S02 lists V02, which is not its case"),
            Spec.problems(cases = case(1) { it.copy(id = "V01") }),
        )
        assertEquals(
            listOf("a region has no scenario"),
            Spec.problems(
                scenarios = Spec.SCENARIOS.map {
                    if (it.region == Map3DSeatScenarioRegion.HONG_KONG) it.copy(region = Map3DSeatScenarioRegion.JAPAN) else it
                },
            ),
        )
        assertEquals(
            listOf("S01 does not list V01", "S01 has no case"),
            Spec.problems(scenarios = scenario(0) { it.copy(caseIDs = emptyList()) }),
        )
        val wrong = Spec.CASES[0].copy(expectedLine = "V01 something else")
        assertEquals(listOf("V01 something else / ${Spec.CASES[0].expectedLine}"), Engine.mismatches(listOf(wrong)))
    }

    // Cross-platform Swift text & structure drift lock

    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText().replace(Regex("//.*"), "")

    private val kotlinFiles = listOf("Map3DPassengerWindowSeatSpec.kt", "Map3DPassengerWindowSeatEngine.kt")
    private val spec = swift("Map3DPassengerWindowSeatSpec.swift")
    private val engine = swift("Map3DPassengerWindowSeatEngine.swift")

    private fun kotlinName(swift: String) = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    @Test
    fun everySwiftConstantAndTrigTableMatchesKotlin() {
        val constants = Regex("""public static let (\w+) = ([\d_]+)\n""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        assertEquals(57, constants.size)
        val kotlin = Spec::class.java.declaredFields.filter { it.type == Long::class.javaPrimitiveType }
            .associate { it.name to it.getLong(null) }
        assertEquals(constants.mapKeys { kotlinName(it.key) }, kotlin)
        assertEquals(constants, Spec.CONSTANTS.associate { it.name to it.value })

        fun swiftIntArray(name: String): List<Long> {
            val body = Regex("""public static let $name: \[Int] = \[(.*?)]""", RegexOption.DOT_MATCHES_ALL)
                .find(spec)!!.groupValues[1]
            return Regex("""[\d_]+""").findAll(body).map { it.value.replace("_", "").toLong() }.toList()
        }
        assertEquals(swiftIntArray("sinMillionths"), Spec.SIN_MILLIONTHS)
        assertEquals(swiftIntArray("tanMillionths"), Spec.TAN_MILLIONTHS)
    }

    private fun swiftLiteral(value: Any?): String = when (value) {
        null -> "nil"
        is String -> "\"$value\""
        is Long, is ULong, is Boolean -> "$value"
        is List<*> -> value.joinToString(", ", "[", "]") { swiftLiteral(it) }
        is Enum<*> -> "." + value.javaClass.getMethod("getRawValue").invoke(value)
        is Map3DPointMm -> swiftInit(value)
        is Map3DCarSegmentMm -> swiftInit(value)
        is Map3DPassengerWindowSeatSelection -> swiftInit(value)
        is Map3DSeatLayoutInput -> ".layout(${swiftInit(value)})"
        is Map3DSeatOccupancyInput -> ".occupancy(${swiftInit(value)})"
        is Map3DScenicHintInput -> ".scenic(${swiftInit(value)})"
        is Map3DPassengerWindowSeatInput -> ".pose(${swiftInit(value)})"
        else -> error("no Swift for $value")
    }

    private fun swiftInit(row: Any): String = row.javaClass.declaredFields
        .filter { !it.isSynthetic && !Modifier.isStatic(it.modifiers) }
        .joinToString(", ", ".init(", ")") { field ->
            field.isAccessible = true
            val raw = field.get(row)
            val typed = if (field.name == "trainSeed" && raw is Long) raw.toULong() else raw
            "${field.name}: ${swiftLiteral(typed)}"
        }

    @Test
    fun everySwiftTableIsTheSameRowByRow() {
        val kotlin = mapOf(
            "constants" to Spec.CONSTANTS.map { swiftInit(it).replace("value: ${it.value}", "value: ${it.name}") },
            "scenarios" to Spec.SCENARIOS.map(::swiftInit),
            "cases" to Spec.CASES.map(::swiftInit),
        )
        for ((name, rows) in kotlin) {
            val table = Regex("""static let $name: \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)!!.groupValues[1]
            val swiftRows = table.split(Regex("""(?m)^ {8}(?=\.init\()""")).drop(1).map { row ->
                row.trim().removeSuffix(",").replace(Regex("\\s+"), " ").replace("( ", "(").replace(" )", ")")
                    .replace("[ ", "[").replace(", ]", "]").replace(" ]", "]")
                    .replace(Regex("""(?<=\d)_(?=\d)"""), "")
            }
            assertEquals(name, swiftRows.joinToString("\n"), rows.joinToString("\n"))
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = listOf(
            Map3DPassengerSeatLayout.entries, Map3DWindowSide.entries, Map3DSeatRowFormat.entries,
            Map3DSeatFacing.entries, Map3DScenicWindowHint.entries, Map3DSeatPoseSource.entries,
            Map3DSeatContractProvenance.entries, Map3DSeatContractUnit.entries, Map3DSeatCaseFocus.entries,
            Map3DSeatScenarioRegion.entries, Map3DSeatTextLocale.entries,
        ).associate { entries -> entries.first().javaClass.simpleName to entries.map { swiftLiteral(it).drop(1) to it.name } }
        val declared = Regex("""public enum (\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL).findAll(spec + "\n" + engine)
            .associate { found ->
                found.groupValues[1] to Regex("""(?m)^ *case (.+)$""").findAll(found.groupValues[2])
                    .map { it.groupValues[1].trim() }.map { it to kotlinName(it) }.toList()
            }
        assertEquals(11, declared.size)
        assertEquals(declared, kotlin)
    }

    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val declared = Regex("""public struct (\w+)[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .findAll(spec + "\n" + engine).associate { found ->
                found.groupValues[1] to Regex("""public (?:let|var) (\w+): (.+)""").findAll(found.groupValues[2])
                    .map { "${it.groupValues[1]}: ${it.groupValues[2].trim()}" }.toList()
            }
        val sources = kotlinFiles.joinToString("\n") { StringsAndWiringTestSources.source(it) }
        val kotlin = Regex("""data class (\w+)\(\n(.*?)\n\)""", RegexOption.DOT_MATCHES_ALL).findAll(sources).associate { found ->
            found.groupValues[1] to Regex("""(?m)^ {4}val (\w+): (.+),$""").findAll(found.groupValues[2]).map {
                val type = it.groupValues[2]
                    .replace("ULong", "UInt64")
                    .replace("Long", "Int")
                    .replace("Boolean", "Bool")
                    .replace(Regex("""List<(\w+)>"""), "[$1]")
                "${it.groupValues[1]}: $type"
            }.toList()
        }
        assertEquals(18, declared.size)
        assertEquals(declared, kotlin)
    }

    private val swiftFunctions: List<Pair<String, String>> = listOf(
        "opposite" to "b7ff9f49e48bc433",
        "focus" to "da32747c9a7e1516",
        "endVestibuleMm" to "5d75d6f25274ff25",
        "bayPitchMm" to "687cc970b157c5cd",
        "minBaysPerSide" to "56a087894edb5d33",
        "maxBaysPerSide" to "e5c8a68caa1557ff",
        "pendingConstants" to "6e3873cd7e128aa",
        "problems" to "ef61bdc34359b8c4",
        "fnv1a64" to "c8b61ce376d2d570",
        "mixUInt64" to "7a52b14b552b4871",
        "seatOccupancyHash" to "fafd733cadf5a00d",
        "isqrt64" to "e040cd12a832ff9d",
        "normalizeHeading" to "23f5284064be4d67",
        "normalizeSignedBearing" to "bdf6137e1ab3a474",
        "sinQuarterMillionths" to "d2b770adb1a8f79a",
        "sinCosMillionths" to "6f9f6a1be455a129",
        "atanOctantDecideg" to "1a3cdc762706a231",
        "atan2HeadingDecideg" to "2ab3fd16e793cc56",
        "rowFormat" to "8a9f6c06648d06ef",
        "columnLabels" to "9b3f3536151f83e5",
        "seatCode" to "790dce7847514cf7",
        "baysPerSide" to "3b60580ea63ef0de",
        "bayLocalLongitudinalMm" to "d5c1edd604d73f04",
        "seatFacing" to "3dc94a8ee8a446c9",
        "layoutProfile" to "87939ec12ce1975",
        "clampLoadPermille" to "9c3fb7b724338ca1",
        "effectiveLoadPermille" to "739950ec3dead20f",
        "effectiveLoadPermille#2" to "dfdac11f8c47e65a",
        "sideOccupancyFlags" to "f5ddaf61f64f2505",
        "occupancyBitmask" to "5f5d650c3b7a1766",
        "singleSideScenicHint" to "5bcb35844fb29094",
        "evaluateScenicHints" to "83fee18d0d12b7ec",
        "recommendationScore" to "8a7febf6b800fd4b",
        "buildCarSeatMap" to "db08a3ea91753f2c",
        "evaluateOccupancy" to "5c5c0079683acaf9",
        "isCoordInRange" to "f0f5f6e84525317f",
        "clampWorldCoord" to "708e047e33b10f2",
        "isValidSegment" to "85c4a925e4826923",
        "nearestVacantOnSameSide" to "78742ef1a96c4b90",
        "resolve" to "55ebacb74c99304c",
        "accessibilitySummary" to "23116ce22b5fa325",
        "line" to "c0da6655cbcd8f33",
        "allLines" to "a307db15129c2958",
        "mismatches" to "8e4b89e4f7f4e487",
        "roundHalfAwayFromZero" to "f0d2356abd959045",
        "sanitizeMetresToMm" to "3f9b31909a59c72d",
        "sanitizeDegreesToDecideg" to "f94be1785f2c2877",
        "sanitizeRatioToPermille" to "3a6ac50fb4c169bb",
        "sanitizeSegment" to "b5659fca5e4d9838",
        "windowPoseFloatParams" to "7729c4c58e27e9b9",
    )

    @Test
    fun everySwiftFunctionIsTheOneThisWasPortedFrom() {
        val seen = mutableMapOf<String, Int>()
        val functions = Regex("""(?ms)^ {4}(?:public |private )?(?:static )?(?:func|var) (\w+)\b.*?\n {4}}$""")
            .findAll(spec + "\n" + engine).map { match ->
                val base = match.groupValues[1]
                val count = (seen[base] ?: 0) + 1
                seen[base] = count
                val key = if (count == 1) base else "$base#$count"
                key to Engine.fnv1a64(match.value.replace(Regex("\\s+"), "")).toString(16)
            }.toList()
        assertEquals(
            "iOS changed a rule: port it, then update this lock (decision 2064 §4)",
            swiftFunctions.joinToString("\n") { "${it.first} ${it.second}" },
            functions.joinToString("\n") { "${it.first} ${it.second}" },
        )
    }

    // 80,000 cross-platform Swift 6.4.4 ground-truth parity checks (20 batches x 1,000 per rule)

    private val swiftAnswers: Map<Map3DSeatCaseFocus, List<String>> = mapOf(
        Map3DSeatCaseFocus.SEAT_LAYOUT to listOf(
            "7560792da5ea95f0", "6ea856d6dcb1a911", "b40352aa1dcbfb80", "cfd630aca03e686f", "352d995c15ef8a1c",
            "c0d5c90e5fba1321", "e88c9db53486f980", "7f99c68f3c3dc513", "58b910812aca025d", "72a955d1934d3460",
            "e6efa2048198fecf", "563ddf13fe5b3903", "1a45636bd8ad6783", "a6e587b5b57ef566", "7fef2e14b26c0a86",
            "8c7a1c43286ffb58", "69b0b1e66526ce53", "c06d169ccbe86229", "ea022b1548eb7683", "a838c1a91ed123f4",
        ),
        Map3DSeatCaseFocus.OCCUPANCY to listOf(
            "22fa24538aa008bf", "c5cb4e3d8c7107fe", "877ca0c230d8ef0a", "69584cb86c9e6fcc", "d4dbb8efca0f9627",
            "23a9e4d6c93ccf55", "37a265a21d888aa4", "ba3443cc9df4d2b4", "b4591986873d014b", "5bb2e4f2a0eaf4c8",
            "ec0aa0d8d0fe3ad5", "e0f97e9091f7954a", "499e8fa9c9a7c562", "d84c6ffd96789b6f", "325cd9a34a39a347",
            "a92e8b9edc5f6a87", "27ddbf1e30fa0557", "3bef9d0af6c8b052", "a3be865f567522c1", "f0f6c0e8fe4100bf",
        ),
        Map3DSeatCaseFocus.SCENIC_HINT to listOf(
            "3626be2596966b85", "b2cfaa3b49311c71", "863f2a4b43df5430", "2d13226f7961212d", "6fb28f6e2028e174",
            "26a1563769965c19", "6ea7ad82bf75097f", "dbd47340fe17372d", "43ee6e68ada349ea", "f945bda9e65d81bc",
            "b5120376304cf238", "7af7eac7c7f9a449", "f7aa70c5c1d6c971", "391417dde5bdc4ed", "9b71f296508634b3",
            "2e6e5fde107d56fb", "88121cafc5d9a107", "63ade37ea5d9ac6b", "c47996efd91f7bcf", "b12591ccc8873c40",
        ),
        Map3DSeatCaseFocus.SEAT_POSE to listOf(
            "fdf5f269eb15e8f8", "ccd0636dce24ce8b", "7e70ed4c04b4b3d0", "9710e13a6738c229", "be667bb793d7269e",
            "c431fda66d7f8823", "cad591e16f80c4fe", "6eeb853d58813302", "2514586f4963109f", "938b30d0251c1394",
            "7e68d0168c3c2000", "2bf7536fb739ecea", "7c9eeebdfe56314f", "bffaddb3c2c2e50a", "86a2760c1378aec7",
            "813d4cc16ea47890", "fb818d72081fe9", "328cdc014b235950", "b9c9c89d1aae27ec", "2979a9f29d3db71b",
        ),
    )

    private class Random(private var state: ULong) {
        fun bits(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun next(bound: Long): Long = ((bits() shr 33) % bound.toULong()).toLong()
        fun pick(values: List<Long>): Long = values[next(values.size.toLong()).toInt()]
        fun layout(): Map3DPassengerSeatLayout = Map3DPassengerSeatLayout.entries[next(3L).toInt()]
        fun side(): Map3DWindowSide = Map3DWindowSide.entries[next(2L).toInt()]
    }

    private fun question(focus: Map3DSeatCaseFocus, r: Random): Map3DPassengerWindowSeatCaseInput = when (focus) {
        Map3DSeatCaseFocus.SEAT_LAYOUT -> {
            val layout = r.layout()
            val cars = if (r.next(3) == 0L) r.pick(listOf(-5, 0, 1, 2, 16, 17, 100)) else r.next(20) - 1
            val len = if (r.next(3) == 0L) r.pick(listOf(-1_000, 0, 7_999, 8_000, 12_000, 20_000, 25_000, 30_000, 30_001)) else 6_000 + r.next(28_000)
            val wid = if (r.next(3) == 0L) r.pick(listOf(0, 2_199, 2_200, 2_900, 3_199, 3_200, 3_201, 3_380, 3_600, 3_601)) else 2_000 + r.next(2_000)
            val gap = if (r.next(3) == 0L) r.pick(listOf(-500, -1, 0, 600, 2_000, 2_001)) else r.next(2_600) - 200
            Map3DSeatLayoutInput(layout, cars, len, wid, gap, isReversed = r.next(2) == 0L, seatsAlignedToTravel = r.next(2) == 0L)
        }
        Map3DSeatCaseFocus.OCCUPANCY -> {
            val seed = if (r.next(8) == 0L) listOf(0uL, 1uL, 2_064uL, ULong.MAX_VALUE)[r.next(4).toInt()] else r.bits()
            val stop = if (r.next(4) == 0L) r.pick(listOf(-3, -1, 0, 1, 2, 99)) else r.next(500)
            val layout = r.layout()
            val cars = if (r.next(4) == 0L) r.pick(listOf(0, 1, 4, 8, 16, 20)) else 1 + r.next(16)
            val carIdx = if (r.next(4) == 0L) r.pick(listOf(-2, -1, 0, cars - 1, cars, 25)) else r.next(maxOf(1L, cars))
            val len = r.pick(listOf(7_500, 8_000, 12_000, 16_000, 20_000, 25_000, 30_000))
            val wid = r.pick(listOf(2_200, 2_900, 3_199, 3_200, 3_380))
            val load = if (r.next(3) == 0L) r.pick(listOf(-50, 0, 1, 250, 500, 899, 900, 901, 999, 1_000, 1_500)) else r.next(1_001)
            Map3DSeatOccupancyInput(seed, stop, layout, cars, carIdx, len, wid, load, isReversed = r.next(2) == 0L, seatsAlignedToTravel = r.next(2) == 0L)
        }
        Map3DSeatCaseFocus.SCENIC_HINT -> {
            val lw = if (r.next(3) == 0L) r.pick(listOf(-10, 0, 398, 399, 400, 599, 600, 601, 800, 1_000, 1_200)) else r.next(1_050) - 20
            val rw = if (r.next(3) == 0L) r.pick(listOf(-10, 0, 398, 399, 400, 599, 600, 601, 800, 1_000, 1_200)) else r.next(1_050) - 20
            val elev = if (r.next(5) == 0L) null else if (r.next(2) == 0L) r.pick(listOf(-10, -1, 0, 1, 90, 179, 180, 181, 450)) else r.next(300) - 30
            val brg = if (r.next(6) == 0L) {
                null
            } else if (r.next(2) == 0L) {
                r.pick(listOf(-1_800, -1_351, -1_350, -1_349, -900, -451, -450, -449, 0, 449, 450, 451, 900, 1_349, 1_350, 1_351, 1_800, 3_600, -3_600))
            } else {
                r.next(12_000) - 6_000
            }
            Map3DScenicHintInput(lw, rw, elev, brg, isReversed = r.next(2) == 0L)
        }
        Map3DSeatCaseFocus.SEAT_POSE -> {
            val seed = r.bits()
            val stop = r.next(60) - 2
            val cars = if (r.next(5) == 0L) r.pick(listOf(0, 1, 2, 16, 18)) else 1 + r.next(8)
            val layout = r.layout()
            val len = r.pick(listOf(8_000, 15_000, 20_000, 25_000, 30_000))
            val wid = r.pick(listOf(2_200, 2_900, 3_200, 3_380))
            val gap = r.pick(listOf(0, 600, 1_200))
            val load = if (r.next(3) == 0L) r.pick(listOf(-5, 0, 500, 900, 1_000, 1_200)) else r.next(1_001)
            val isRev = r.next(2) == 0L
            val aligned = r.next(2) == 0L
            val lw = r.pick(listOf(0, 200, 600, 750, 900))
            val rw = r.pick(listOf(0, 200, 600, 750, 900))
            val elev = if (r.next(3) == 0L) null else r.pick(listOf(-5, 0, 90, 180, 250))
            val brg = if (r.next(3) == 0L) null else r.pick(listOf(-1_350, -900, -450, 0, 450, 900, 1_350, 1_800))
            val selCar = if (r.next(4) == 0L) r.pick(listOf(-3, 0, cars - 1, cars, 50)) else r.next(maxOf(1L, cars))
            val selBay = if (r.next(4) == 0L) r.pick(listOf(-2, 0, 7, 15, 25)) else r.next(18)
            val sel = Map3DPassengerWindowSeatSelection(selCar, selBay, r.side())
            val segMode = r.next(5)
            val segs = mutableListOf<Map3DCarSegmentMm>()
            if (segMode == 1L || segMode == 2L) {
                val segCount = if (segMode == 1L) minOf(maxOf(cars, 1L), 16L).toInt() else maxOf(1L, minOf(cars, 16L) / 2L).toInt()
                for (idx in 0 until segCount) {
                    val hdg = r.next(3_600)
                    val (sinH, cosH) = Engine.sinCosMillionths(hdg)
                    val bx = r.next(2_000_000) - 1_000_000 + idx.toLong() * 1_000L
                    val by = r.next(40_000) - 5_000
                    val bz = r.next(2_000_000) - 1_000_000 - idx.toLong() * 1_000L
                    val fx = bx + sinH * len / Spec.FIXED_UNIT_SCALE
                    val fy = by + r.next(2_001) - 1_000
                    val fz = bz - cosH * len / Spec.FIXED_UNIT_SCALE
                    segs.add(Map3DCarSegmentMm(fx, fy, fz, bx, by, bz, inTunnel = r.next(3) == 0L))
                }
            } else if (segMode == 3L) {
                val count = minOf(maxOf(cars, 1L), 16L).toInt()
                repeat(count) {
                    when (r.next(4)) {
                        0L -> segs.add(Map3DCarSegmentMm(10_000L, 0L, 10_000L, 10_000L, 0L, 10_000L, false))
                        1L -> segs.add(Map3DCarSegmentMm(0L, 5_000L, 0L, 0L, 0L, 0L, true))
                        2L -> segs.add(Map3DCarSegmentMm(200_000L, 0L, 0L, 0L, 0L, 0L, false))
                        else -> segs.add(Map3DCarSegmentMm(Spec.MAX_WORLD_COORD_MM + 10L, 0L, 0L, Spec.MAX_WORLD_COORD_MM - 10_000L, 0L, 0L, false))
                    }
                }
            }
            val fbX = if (r.next(8) == 0L) r.pick(listOf(-Spec.MAX_WORLD_COORD_MM - 50_000L, Spec.MAX_WORLD_COORD_MM + 50_000L)) else r.next(4_000_000) - 2_000_000
            val fbY = r.next(40_000) - 5_000
            val fbZ = if (r.next(8) == 0L) r.pick(listOf(-Spec.MAX_WORLD_COORD_MM - 50_000L, Spec.MAX_WORLD_COORD_MM + 50_000L)) else r.next(4_000_000) - 2_000_000
            val fbHdg = if (r.next(4) == 0L) r.pick(listOf(-7_200, -1, 0, 900, 1_800, 2_700, 3_599, 3_600, 7_200)) else r.next(10_000) - 5_000
            Map3DPassengerWindowSeatInput(
                trainSeed = seed, stopSequenceIndex = stop, carCount = cars, layout = layout,
                carLengthMm = len, carWidthMm = wid, carGapMm = gap, loadPermille = load,
                isReversed = isRev, seatsAlignedToTravel = aligned,
                leftWaterSharePermille = lw, rightWaterSharePermille = rw,
                sunElevationDecideg = elev, sunRelativeBearingDecideg = brg,
                selection = sel, carSegments = segs,
                fallbackTrainMiddleMm = Map3DPointMm(fbX, fbY, fbZ),
                fallbackHeadingDecideg = fbHdg, fallbackInTunnel = r.next(2) == 0L,
            )
        }
    }

    @Test
    fun answersEightyThousandRandomQuestionsAsSwiftDoes() {
        for (focus in Map3DSeatCaseFocus.entries) {
            val expectedBatches = swiftAnswers.getValue(focus)
            val random = Random(2064uL)
            for (batch in expectedBatches.indices) {
                val lines = buildString(120_000) {
                    repeat(1_000) { index ->
                        append(Engine.line(Map3DPassengerWindowSeatCase("Q$index", "", question(focus, random), ""))).append('\n')
                    }
                }
                assertEquals("${focus.rawValue} batch $batch", expectedBatches[batch], Engine.fnv1a64(lines).toString(16))
            }
        }
    }

    @Test
    fun bothFilesUsePureStdlibAndIntegerCore() {
        for (name in kotlinFiles) {
            val raw = StringsAndWiringTestSources.source(name)
            val stripped = raw.replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "").replace(Regex("\"[^\"]*\""), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(stripped).map { it.groupValues[1] }.toList()
            val allowed = listOf("kotlin.math.", "io.github.a91453.railwaygame.Map3DPassengerWindowSeat")
            assertTrue("$name imports $imports", imports.all { imp -> allowed.any(imp::startsWith) })
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(stripped))
        }
        val specCode = StringsAndWiringTestSources.source("Map3DPassengerWindowSeatSpec.kt")
            .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
            .replace(Regex("//.*"), "").replace(Regex("\"[^\"]*\""), "")
        assertFalse(
            "Spec must be pure integer",
            Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(specCode),
        )
        val engineCore = StringsAndWiringTestSources.source("Map3DPassengerWindowSeatEngine.kt")
            .substringAfter("internal object Map3DPassengerWindowSeatEngine")
            .substringBefore("// Floating-point boundary sanitizers")
            .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
            .replace(Regex("//.*"), "").replace(Regex("\"[^\"]*\""), "")
        assertFalse(
            "Engine integer core must contain no floating point",
            Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(engineCore),
        )
    }
}
