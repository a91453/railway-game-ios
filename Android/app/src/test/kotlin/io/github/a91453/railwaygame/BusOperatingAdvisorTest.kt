package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ClearanceCheck.Outcome
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1732: iOS `BusOperatingAdvisorTests` (decision 1409), case for case. */
class BusOperatingAdvisorTest {
    private fun profile(kind: BusVehicleKind) = BusOperatingProfile.profile(BusOperatingVehicle.Existing(kind))
    private fun planned(kind: PlannedDoubleDeckerKind) = BusOperatingProfile.profile(BusOperatingVehicle.Planned(kind))

    // Profiles

    @Test
    fun everyExistingKindReadsGameCore() {
        for (kind in BusVehicleKind.entries) {
            val subject = profile(kind)
            assertEquals(BusOperatingVehicle.Existing(kind), subject.vehicle)
            assertEquals("$kind", kind.seats, subject.seats)
            assertEquals("$kind", kind.capacity, subject.capacity)
            assertTrue("$kind", subject.standing >= 0)
            assertEquals("$kind", kind.costPerKilometreCents, subject.costPerKilometre.total)
            assertTrue("$kind ${subject.heightCentimetres}", subject.heightCentimetres in 280L..360L)
        }
    }

    @Test
    fun busKindsMatchGameCoreSource() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Passenger/BusRoute.swift").readText()
        val body = swift.substring(swift.indexOf("public enum BusVehicleKind"))
        fun valuesOf(property: String): Map<String, Long> {
            val start = body.indexOf("public var $property:")
            assertTrue(property, start >= 0)
            val block = body.substring(start, body.indexOf("\n    }", start))
            return Regex("""case \.(\w+): (?:Money\()?([0-9_]+)""").findAll(block)
                .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        }
        val capacity = valuesOf("capacity")
        val seats = valuesOf("seats")
        val speed = valuesOf("metresPerHour")
        val price = valuesOf("price")
        val cost = valuesOf("costPerKilometre")
        assertEquals(BusVehicleKind.entries.map { it.raw }, capacity.keys.toList())
        for (kind in BusVehicleKind.entries) {
            assertEquals(kind.raw, capacity[kind.raw], kind.capacity)
            assertEquals(kind.raw, seats[kind.raw], kind.seats)
            assertEquals(kind.raw, speed[kind.raw], kind.metresPerHour)
            assertEquals(kind.raw, price[kind.raw], kind.priceCents)
            assertEquals(kind.raw, cost[kind.raw], kind.costPerKilometreCents)
        }
    }

    @Test
    fun allListsEveryVehicleOnce() {
        val all = BusOperatingProfile.all
        assertEquals(BusVehicleKind.entries.size + PlannedDoubleDeckerKind.entries.size, all.size)
        assertEquals(8, all.size)
        assertEquals(all.size, all.map { it.vehicle }.toSet().size)
        assertEquals(BusOperatingVehicle.allCases, all.map { it.vehicle })
    }

    @Test
    fun plannedDoubleDeckers() {
        val diesel = planned(PlannedDoubleDeckerKind.DOUBLE_DECKER)
        assertEquals(440L, diesel.heightCentimetres)
        assertEquals(85L, diesel.seats)
        assertEquals(130L, diesel.capacity)
        assertEquals(7_800L, diesel.costPerKilometre.total)
        assertEquals(1_300L, diesel.costCoefficientPerMille)
        assertEquals(1_100L, diesel.dwellFactorPerMille)

        val electric = planned(PlannedDoubleDeckerKind.DOUBLE_DECKER_ELECTRIC)
        assertEquals(430L, electric.heightCentimetres)
        assertEquals(82L, electric.seats)
        assertEquals(120L, electric.capacity)
        assertEquals(6_150L, electric.costPerKilometre.total)
        assertEquals(1_025L, electric.costCoefficientPerMille)
        assertTrue(electric.energy.isElectric)
        assertTrue("the battery takes places", electric.capacity < diesel.capacity)

        val openTop = planned(PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING)
        assertEquals(400L, openTop.heightCentimetres)
        assertEquals(56L, openTop.seats)
        assertEquals(0L, openTop.standing)
        assertEquals(1_800L, openTop.dwellFactorPerMille)

        for (kind in PlannedDoubleDeckerKind.entries) {
            val subject = planned(kind)
            assertTrue("$kind", subject.capacity > BusVehicleKind.COACH.capacity)
            assertTrue("$kind", subject.capacity < BusVehicleKind.ARTICULATED.capacity)
            assertTrue("$kind", subject.heightCentimetres > profile(BusVehicleKind.COACH).heightCentimetres)
            assertTrue("$kind", subject.depreciationInRunningCost)
        }
    }

    @Test
    fun electricRunningCostLeavesOutThePurchase() {
        val electric = profile(BusVehicleKind.ELECTRIC)
        assertFalse(electric.depreciationInRunningCost)
        assertEquals(0L, electric.costPerKilometre.depreciation)
        assertEquals(750L, electric.costCoefficientPerMille)
        assertTrue(BusVehicleKind.ELECTRIC.priceCents > BusVehicleKind.STANDARD.priceCents)
        for (kind in BusVehicleKind.entries) {
            if (kind != BusVehicleKind.ELECTRIC) assertTrue("$kind", profile(kind).depreciationInRunningCost)
        }
    }

    @Test
    fun costCoefficients() {
        assertEquals(600L, profile(BusVehicleKind.MINIBUS).costCoefficientPerMille)
        assertEquals(1_000L, profile(BusVehicleKind.STANDARD).costCoefficientPerMille)
        assertEquals(1_600L, profile(BusVehicleKind.ARTICULATED).costCoefficientPerMille)
        assertEquals(1_200L, profile(BusVehicleKind.COACH).costCoefficientPerMille)
        // One driver however big the bus.
        assertEquals(
            profile(BusVehicleKind.STANDARD).costPerKilometre.driver,
            planned(PlannedDoubleDeckerKind.DOUBLE_DECKER).costPerKilometre.driver,
        )
    }

    // Clearance

    @Test
    fun doubleDeckerAgainstEachRegion() {
        val doubleDecker = planned(PlannedDoubleDeckerKind.DOUBLE_DECKER)
        val expected = mapOf(
            BusClearanceRegion.HONG_KONG to Outcome.CLEAR,
            BusClearanceRegion.TAIWAN_DOUBLE_DECKER to Outcome.CLEAR,
            BusClearanceRegion.TAIWAN_OPEN_TOP_OR_EXPRESSWAY to Outcome.EXCEEDS_STATUTORY_LIMIT,
            BusClearanceRegion.JAPAN_GENERAL_ROAD to Outcome.EXCEEDS_STATUTORY_LIMIT,
            BusClearanceRegion.JAPAN_DESIGNATED_ROAD to Outcome.EXCEEDS_STATUTORY_LIMIT,
        )
        assertEquals(BusClearanceRegion.entries.toSet(), expected.keys)
        for ((region, outcome) in expected) {
            val check = ClearanceCheck(doubleDecker, region)
            assertEquals("$region", outcome, check.outcome)
            assertEquals("$region", outcome == Outcome.CLEAR, check.isPermitted)
        }
        assertEquals(20L, ClearanceCheck(doubleDecker, BusClearanceRegion.HONG_KONG).marginCentimetres)
        assertEquals(0L, ClearanceCheck(doubleDecker, BusClearanceRegion.TAIWAN_DOUBLE_DECKER).marginCentimetres)
        assertEquals(-40L, ClearanceCheck(doubleDecker, BusClearanceRegion.TAIWAN_OPEN_TOP_OR_EXPRESSWAY).marginCentimetres)
        assertEquals(-60L, ClearanceCheck(doubleDecker, BusClearanceRegion.JAPAN_GENERAL_ROAD).marginCentimetres)
        assertEquals(-30L, ClearanceCheck(doubleDecker, BusClearanceRegion.JAPAN_DESIGNATED_ROAD).marginCentimetres)
    }

    @Test
    fun statutoryLimits() {
        assertEquals(460L, BusClearanceRegion.HONG_KONG.statutoryLimitCentimetres)
        assertEquals(440L, BusClearanceRegion.TAIWAN_DOUBLE_DECKER.statutoryLimitCentimetres)
        assertEquals(400L, BusClearanceRegion.TAIWAN_OPEN_TOP_OR_EXPRESSWAY.statutoryLimitCentimetres)
        assertEquals(380L, BusClearanceRegion.JAPAN_GENERAL_ROAD.statutoryLimitCentimetres)
        assertEquals(410L, BusClearanceRegion.JAPAN_DESIGNATED_ROAD.statutoryLimitCentimetres)
    }

    @Test
    fun bridgeOf420Centimetres() {
        val doubleDecker = ClearanceCheck(
            planned(PlannedDoubleDeckerKind.DOUBLE_DECKER), BusClearanceRegion.TAIWAN_DOUBLE_DECKER, 420,
        )
        assertEquals(Outcome.EXCEEDS_STRUCTURE_CLEARANCE, doubleDecker.outcome)
        assertEquals(-20L, doubleDecker.structureMarginCentimetres)
        assertFalse(doubleDecker.isPermitted)

        val openTop = ClearanceCheck(
            planned(PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING), BusClearanceRegion.TAIWAN_OPEN_TOP_OR_EXPRESSWAY, 420,
        )
        assertEquals(Outcome.CLEAR, openTop.outcome)
        assertEquals(20L, openTop.structureMarginCentimetres)
        assertEquals(0L, openTop.marginCentimetres)
        assertTrue(openTop.isPermitted)

        val tight = ClearanceCheck(
            planned(PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING), BusClearanceRegion.TAIWAN_OPEN_TOP_OR_EXPRESSWAY, 419,
        )
        assertEquals(Outcome.TIGHT_MARGIN, tight.outcome)
        assertTrue(tight.isPermitted)
    }

    @Test
    fun statutoryLimitComesBeforeTheStructure() {
        val check = ClearanceCheck(440L, BusClearanceRegion.JAPAN_GENERAL_ROAD, 400L)
        assertEquals(Outcome.EXCEEDS_STATUTORY_LIMIT, check.outcome)
        assertEquals(-60L, check.marginCentimetres)
        assertNull(ClearanceCheck(328L, BusClearanceRegion.JAPAN_GENERAL_ROAD).structureMarginCentimetres)
    }

    @Test
    fun everySingleDeckerPassesJapansGeneralRoad() {
        for (kind in BusVehicleKind.entries) {
            assertEquals("$kind", Outcome.CLEAR, ClearanceCheck(profile(kind), BusClearanceRegion.JAPAN_GENERAL_ROAD).outcome)
        }
    }

    // Dwell

    @Test
    fun dwellExamples() {
        val standard = BusOperatingAdvisor.dwell(profile(BusVehicleKind.STANDARD), 10, 5, 30)
        assertFalse(standard.crowded)
        assertEquals(4_000L, standard.doorMilliseconds)
        assertEquals(41_250L, standard.passengerMilliseconds)
        assertEquals(45_250L, standard.totalMilliseconds)
        assertEquals(46L, standard.totalSeconds)

        val crowded = BusOperatingAdvisor.dwell(profile(BusVehicleKind.STANDARD), 10, 5, 40)
        assertTrue(crowded.crowded)
        assertEquals(52_750L, crowded.totalMilliseconds)

        assertEquals(49_375L, BusOperatingAdvisor.dwell(planned(PlannedDoubleDeckerKind.DOUBLE_DECKER), 10, 5, 30).totalMilliseconds)
        assertEquals(78_250L, BusOperatingAdvisor.dwell(planned(PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING), 10, 5, 30).totalMilliseconds)
        assertEquals(40_094L, BusOperatingAdvisor.dwell(profile(BusVehicleKind.ARTICULATED), 10, 5, 30).totalMilliseconds)
    }

    @Test
    fun crowdingThreshold() {
        // 140% of a standard bus's 26 seats is 36.4 riders.
        assertFalse(BusOperatingAdvisor.dwell(profile(BusVehicleKind.STANDARD), 1, 0, 36).crowded)
        assertTrue(BusOperatingAdvisor.dwell(profile(BusVehicleKind.STANDARD), 1, 0, 37).crowded)
        // Nobody stands on the open-top bus, so it is never crowded.
        assertFalse(BusOperatingAdvisor.dwell(planned(PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING), 1, 0, 1_000).crowded)
    }

    @Test
    fun dwellRisesWithRidersCrowdingAndFactor() {
        for (profile in BusOperatingProfile.all) {
            var last = -1L
            for (riders in 0L..profile.capacity) {
                val time = BusOperatingAdvisor.dwell(profile, riders, 0, 0).totalMilliseconds
                assertTrue("${profile.vehicle} $riders", time > last)
                last = time
            }
            val calm = BusOperatingAdvisor.dwell(profile, 10, 10, 0)
            val full = BusOperatingAdvisor.dwell(profile, 10, 10, profile.capacity)
            assertTrue("${profile.vehicle}", full.totalMilliseconds >= calm.totalMilliseconds)
            if (full.crowded) assertTrue("${profile.vehicle}", full.totalMilliseconds > calm.totalMilliseconds)
        }
        val order = listOf(
            profile(BusVehicleKind.ARTICULATED), profile(BusVehicleKind.STANDARD),
            planned(PlannedDoubleDeckerKind.DOUBLE_DECKER), profile(BusVehicleKind.MINIBUS),
            profile(BusVehicleKind.COACH), planned(PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING),
        )
        val times = order.map { BusOperatingAdvisor.dwell(it, 20, 20, 0).totalMilliseconds }
        assertEquals(times.sorted(), times)
        assertEquals(times.size, times.toSet().size)
    }

    @Test
    fun dwellHoldsCountsWithinCapacity() {
        val openTop = planned(PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING)
        val huge = BusOperatingAdvisor.dwell(openTop, Long.MAX_VALUE, Long.MAX_VALUE, Long.MAX_VALUE)
        val full = BusOperatingAdvisor.dwell(openTop, 56, 56, 56)
        assertEquals(full, huge)
        assertEquals(558_400L, full.totalMilliseconds)
        val none = BusOperatingAdvisor.dwell(profile(BusVehicleKind.STANDARD), -5, Long.MIN_VALUE, -1)
        assertEquals(4_000L, none.totalMilliseconds)
    }

    // Daily cost

    @Test
    fun dailyEstimateMatchesGameCoresSum() {
        val estimate = BusOperatingAdvisor.dailyEstimate(profile(BusVehicleKind.STANDARD), 12_345, 37, 4)
        assertEquals(913_530L, estimate.fleetMetres)
        assertEquals(228_382L, estimate.metresPerBus)
        assertEquals((37L * 2 * 12_345 * BusVehicleKind.STANDARD.costPerKilometreCents + 500) / 1_000, estimate.total)
        assertEquals(5_481_180L, estimate.total)
        assertEquals(1_096_236L, estimate.energy)
        assertEquals(730_824L, estimate.maintenance)
        assertEquals(639_471L, estimate.depreciation)
        assertEquals(3_014_649L, estimate.driver)
        assertEquals(411_089L, estimate.energyUse)
    }

    @Test
    fun dailyEstimateRoundsIntoTheDriver() {
        val estimate = BusOperatingAdvisor.dailyEstimate(planned(PlannedDoubleDeckerKind.DOUBLE_DECKER_ELECTRIC), 1_237, 3, 2)
        assertEquals(7_422L, estimate.fleetMetres)
        assertEquals(3_711L, estimate.metresPerBus)
        assertEquals(45_645L, estimate.total)
        assertEquals(7_422L, estimate.energy)
        assertEquals(4_453L, estimate.maintenance)
        assertEquals(9_277L, estimate.depreciation)
        assertEquals(24_493L, estimate.driver)
        assertEquals(10_020L, estimate.energyUse)
    }

    @Test
    fun dailyPartsAlwaysAddUp() {
        for (profile in BusOperatingProfile.all) {
            for (metres in listOf(0L, 1L, 7L, 999L, 1_237L, 12_345L, 48_001L)) {
                for (departures in listOf(0L, 1L, 3L, 37L, 120L)) {
                    val e = BusOperatingAdvisor.dailyEstimate(profile, metres, departures, 3)
                    assertEquals("${profile.vehicle} $metres $departures", e.total, e.energy + e.maintenance + e.driver + e.depreciation)
                    assertTrue(e.driver >= 0)
                    assertEquals((departures * 2 * metres * profile.costPerKilometre.total + 500) / 1_000, e.total)
                }
            }
        }
        val empty = BusOperatingAdvisor.dailyEstimate(profile(BusVehicleKind.STANDARD), -10, 5, 0)
        assertEquals(0L, empty.total)
        assertEquals(0L, empty.metresPerBus)
    }
}
