package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CorridorDemandEstimate.Access
import io.github.a91453.railwaygame.MultiRegionDemandODEngine as Engine
import io.github.a91453.railwaygame.MultiRegionDemandODSpec as Spec
import java.lang.reflect.Modifier
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2119: `MultiRegionDemandODSpec.kt` and `MultiRegionDemandODEngine.kt`
 * against iOS decision 1489.
 *
 * The first part is every test of iOS's `MultiRegionDemandODTests.swift` under
 * its own name. The rest pins the boundaries, compares every table, type and
 * field with the Swift sources, and re-reckons [swiftDigests], which the Swift
 * sources themselves printed (`docs/decisions/2119.md` has the program).
 */
class MultiRegionDemandODEngineTest {
    private class PinnedSchedule(val dayKind: DemandDayKind, val daily: Long, val hourly: List<Long>)

    private class PinnedShare(val rail: Long, val air: Long, val transfers: Long, val bps: Long)

    private val regions = Spec.corridorRegions
    private val shinkansenPortals = listOf("portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east")

    private fun corridor(origin: RegionID, destination: RegionID): CorridorODPair = checkNotNull(Spec.corridor(origin, destination))

    private fun estimate(
        pair: CorridorODPair,
        transfers: Long = 0L,
        unlocked: RegionUnlockMask = RegionUnlockMask.FIVE_CORRIDOR_REGIONS,
        day: DemandDayKind = DemandDayKind.WEEKDAY_BUSINESS,
    ): CorridorDemandEstimate = Engine.estimateDailyDemand(pair, pair.baselineShinkansenMinutes, transfers, unlocked, day)

    private fun curve(vararg knots: Pair<Long, Long>, contested: Long = 180L): RailAirShareCurve? = RailAirShareCurve.create(
        knots.map { (minutes, bps) -> RailAirShareCurve.Knot(minutes, bps) }, contested, 15L, 20L, 1_000L,
    )

    private fun <T : MultiRegionEncodable> roundTrip(value: T, decode: (JsonValue) -> T) = assertRoundTrip(value, decode)

    // region Corridors (iOS's tests)

    @Test
    fun twentyDirectedCorridorsJoinEveryPairOfTheFiveRegionsOnce() {
        val corridors = Spec.corridors
        assertEquals(20, corridors.size)
        assertEquals(listOf(RegionID.FUKUOKA, RegionID.JP_SANYO, RegionID.JP_KANSAI, RegionID.JP_NAGOYA, RegionID.JP_TOKYO), regions)
        for (origin in regions) {
            for (destination in regions) {
                if (origin != destination) {
                    assertEquals("$origin→$destination", 1, corridors.count { it.origin == origin && it.destination == destination })
                }
            }
        }
        assertFalse("no region to itself", corridors.any { it.origin == it.destination })
        assertFalse(
            "Hokuriku is not a corridor end yet",
            corridors.any { it.origin == RegionID.JP_HOKURIKU || it.destination == RegionID.JP_HOKURIKU },
        )
        for (pair in corridors) {
            val back = corridor(pair.destination, pair.origin)
            assertEquals(pair.baseDailyPassengers, back.baseDailyPassengers)
            assertEquals(pair.baselineShinkansenMinutes, back.baselineShinkansenMinutes)
            assertEquals(pair.baselineAirDoorToDoorMinutes, back.baselineAirDoorToDoorMinutes)
            assertEquals(pair.portalPath.reversed(), back.portalPath)
            assertEquals(pair.regionPath.reversed(), back.regionPath)
        }
    }

    @Test
    fun travellersKeepTheRealCorridorsRelativeSize() {
        val ranked = listOf(
            corridor(RegionID.JP_TOKYO, RegionID.JP_KANSAI), corridor(RegionID.JP_TOKYO, RegionID.JP_NAGOYA),
            corridor(RegionID.JP_KANSAI, RegionID.JP_SANYO), corridor(RegionID.JP_KANSAI, RegionID.FUKUOKA),
            corridor(RegionID.JP_TOKYO, RegionID.JP_SANYO), corridor(RegionID.JP_TOKYO, RegionID.FUKUOKA),
        ).map { it.baseDailyPassengers }
        assertEquals(listOf(60_000L, 45_000L, 30_000L, 16_000L, 14_000L, 12_000L), ranked)
        assertTrue(ranked.zipWithNext().all { (more, fewer) -> more > fewer })
    }

    @Test
    fun baselineMinutesAreTheFastestThroughNozomi() {
        assertEquals(95L, corridor(RegionID.JP_TOKYO, RegionID.JP_NAGOYA).baselineShinkansenMinutes)
        assertEquals(150L, corridor(RegionID.JP_TOKYO, RegionID.JP_KANSAI).baselineShinkansenMinutes)
        assertEquals(238L, corridor(RegionID.JP_TOKYO, RegionID.JP_SANYO).baselineShinkansenMinutes)
        assertEquals(295L, corridor(RegionID.JP_TOKYO, RegionID.FUKUOKA).baselineShinkansenMinutes)
        assertEquals(145L, corridor(RegionID.JP_KANSAI, RegionID.FUKUOKA).baselineShinkansenMinutes)
    }

    @Test
    fun portalPathsRunUnbrokenThroughTheCatalog() {
        for (pair in Spec.corridors) {
            val walked = mutableListOf(pair.origin)
            for (id in pair.portalPath) {
                val portal = checkNotNull(BorderPortalCatalog.portal(id, BorderPortalCatalog.japan)) { id }
                assertTrue("$id is a Tokaido or Sanyo portal", id in shinkansenPortals)
                walked += checkNotNull(portal.regionAcross(walked.last())) { "$id touches ${walked.last()}" }
            }
            assertEquals(pair.destination, walked.last())
            assertEquals(walked, pair.regionPath)
            assertEquals("no region twice", walked.size, walked.toSet().size)
            assertEquals(pair.portalPath.size - 1L, pair.transfersWithoutThroughService)
            assertEquals(walked.drop(1).dropLast(1), pair.intermediateRegions)
        }
        val tokyoKansai = corridor(RegionID.JP_TOKYO, RegionID.JP_KANSAI)
        assertEquals(listOf("portal-tokaido-east", "portal-tokaido-central"), tokyoKansai.portalPath)
        assertEquals("a change at Nagoya without a through train", listOf(RegionID.JP_NAGOYA), tokyoKansai.intermediateRegions)
        val tokyoFukuoka = corridor(RegionID.JP_TOKYO, RegionID.FUKUOKA)
        assertEquals(shinkansenPortals.reversed(), tokyoFukuoka.portalPath)
        assertEquals(listOf(RegionID.JP_NAGOYA, RegionID.JP_KANSAI, RegionID.JP_SANYO), tokyoFukuoka.intermediateRegions)
        assertEquals(3L, tokyoFukuoka.transfersWithoutThroughService)
    }

    @Test
    fun theTablesValidate() {
        assertEquals(emptyList<String>(), Engine.validateAllProfiles())
    }

    @Test
    fun theValidatorFindsWhatIsWrong() {
        val missing = Engine.validateAllProfiles(corridors = Spec.corridors.dropLast(1))
        assertTrue("$missing", "there are 19 corridors, not 20" in missing)
        assertTrue("$missing", "fukuoka→jp-sanyo is missing" in missing)
        assertTrue("$missing", "jp-sanyo→fukuoka has no way back" in missing)

        val doubled = Engine.validateAllProfiles(corridors = Spec.corridors + corridor(RegionID.JP_TOKYO, RegionID.JP_KANSAI))
        assertTrue("$doubled", "jp-tokyo→jp-kansai is listed twice" in doubled)

        val golden = Spec.profile(DemandDayKind.GOLDEN_WEEK_PEAK).weightsBps
        val flatWeekday = checkNotNull(HourlyWeightProfile.create(DemandDayKind.WEEKDAY_BUSINESS, 10_000L, golden))
        val wrong = Engine.validateAllProfiles(profiles = listOf(flatWeekday, Spec.profile(DemandDayKind.WEEKEND_LEISURE)))
        assertTrue("$wrong", "weekdayBusiness's evening peak is out of place" in wrong)
        assertTrue("$wrong", "goldenWeekPeak has 0 profiles, not 1" in wrong)

        val gentle = checkNotNull(curve(60L to 9_500L, 180L to 8_500L, 420L to 1_500L))
        val noWall = Engine.validateAllProfiles(curve = gentle)
        assertTrue("$noWall", "the curve's share at 240 minutes is not 5500" in noWall)

        val straight = checkNotNull(curve(60L to 9_500L, 420L to 1_500L))
        val missingElbow = Engine.validateAllProfiles(curve = straight)
        assertTrue("$missingElbow", "the curve's share at 180 minutes is not 8500" in missingElbow)
    }

    // endregion

    // region The four-hour wall (iOS's tests)

    @Test
    fun theCurveKeepsItsBands() {
        val curve = RailAirShareCurve.STANDARD
        assertEquals(9_500L, curve.ceilingBps)
        assertEquals(1_500L, curve.floorBps)
        for (minutes in 0L..180L) assertTrue("$minutes minutes", curve.timeShareBps(minutes) in 8_500L..9_500L)
        for (minutes in 181L..240L) {
            assertEquals("the wall at $minutes minutes", 8_500L - (minutes - 180L) * 50L, curve.timeShareBps(minutes))
        }
        for (minutes in 241L..1_000L) assertTrue("$minutes minutes", curve.timeShareBps(minutes) in 1_500L..<5_500L)
        assertEquals(1_500L, curve.timeShareBps(420L))
        assertEquals("never zero", 1_500L, curve.timeShareBps(Spec.MAXIMUM_MINUTES))
        assertEquals(9_500L, curve.timeShareBps(-30L))
    }

    @Test
    fun theShareNeverRisesWithTimeOrChanges() {
        for (air in listOf(0L, 60L, 120L, 150L, 180L, 210L, 240L, 300L, 400L, 600L)) {
            for (transfers in 0L..2L) {
                var previous = Long.MAX_VALUE
                for (rail in 60L..400L) {
                    val share = Engine.railModeShareBps(rail, air, transfers)
                    val what = "$rail min, air $air, $transfers changes: $share"
                    assertTrue(what, share in 1_500L..9_500L)
                    assertTrue(what, share <= previous)
                    if (transfers > 0L) assertTrue(what, share <= Engine.railModeShareBps(rail, air, transfers - 1L))
                    if (rail <= 180L && transfers == 0L) assertTrue(what, share in 8_500L..9_500L)
                    previous = share
                }
            }
        }
    }

    @Test
    fun aSlowerAirlineNeverLowersTheShare() {
        for (rail in 60L..400L step 5L) {
            for (transfers in 0L..2L) {
                var previous = 0L
                for (air in 0L..600L step 5L) {
                    val share = Engine.railModeShareBps(rail, air, transfers)
                    assertTrue("$rail min, air $air, $transfers changes", share >= previous)
                    previous = share
                }
            }
        }
    }

    @Test
    fun outOfRangeArgumentsAreClamped() {
        assertEquals(9_500L, Engine.railModeShareBps(railMinutes = -100L, airMinutes = 200L, transferCount = -3L))
        assertEquals(1_500L, Engine.railModeShareBps(Long.MAX_VALUE, Long.MAX_VALUE, Long.MAX_VALUE))
        assertEquals(9_500L, Engine.railModeShareBps(Long.MIN_VALUE, Long.MIN_VALUE, Long.MIN_VALUE))
        assertEquals(100L + Spec.MAXIMUM_TRANSFERS * 15L, Engine.effectiveRailMinutes(railMinutes = 100L, transferCount = 50L))
    }

    private val pinnedShares = listOf(
        PinnedShare(rail = 95L, air = 360L, transfers = 0L, bps = 9_209L),
        PinnedShare(rail = 150L, air = 160L, transfers = 0L, bps = 8_750L),
        PinnedShare(rail = 150L, air = 160L, transfers = 1L, bps = 8_625L),
        PinnedShare(rail = 195L, air = 210L, transfers = 0L, bps = 8_050L),
        PinnedShare(rail = 238L, air = 235L, transfers = 0L, bps = 5_540L),
        PinnedShare(rail = 238L, air = 235L, transfers = 2L, bps = 3_440L),
        PinnedShare(rail = 295L, air = 175L, transfers = 0L, bps = 1_750L),
        PinnedShare(rail = 295L, air = 175L, transfers = 3L, bps = 1_500L),
        PinnedShare(rail = 200L, air = 165L, transfers = 2L, bps = 5_000L),
        PinnedShare(rail = 400L, air = 400L, transfers = 0L, bps = 1_667L),
        PinnedShare(rail = 60L, air = 400L, transfers = 2L, bps = 9_250L),
    )

    @Test
    fun pinnedShares() {
        for (pin in pinnedShares) {
            assertEquals(
                "${pin.rail} min, air ${pin.air}, ${pin.transfers} changes",
                pin.bps, Engine.railModeShareBps(pin.rail, pin.air, pin.transfers),
            )
        }
    }

    // endregion

    // region Through trains and open regions (iOS's tests)

    @Test
    fun aThroughTrainNeverCarriesFewer() {
        for (pair in Spec.corridors) {
            for (day in DemandDayKind.entries) {
                val through = estimate(pair, day = day)
                val changing = estimate(pair, transfers = pair.transfersWithoutThroughService, day = day)
                assertTrue("${pair.origin}→${pair.destination}", through.railPassengers >= changing.railPassengers)
                assertTrue(through.railShareBps >= changing.railShareBps)
                assertEquals(0L, through.throughServiceGainBps)
                assertEquals(through.railShareBps - changing.railShareBps, changing.throughServiceGainBps)
                assertEquals(pair.baselineShinkansenMinutes + 15L * pair.transfersWithoutThroughService, changing.effectiveRailMinutes)
            }
        }
    }

    @Test
    fun throughTrainsPayMostAtTheFourHourWall() {
        val tokyoSanyo = estimate(corridor(RegionID.JP_TOKYO, RegionID.JP_SANYO), transfers = 2L)
        assertEquals(3_440L, tokyoSanyo.railShareBps)
        assertEquals("changing at Nagoya and Shin-Osaka pushes Hiroshima past the wall", 2_100L, tokyoSanyo.throughServiceGainBps)
        val tokyoKansai = estimate(corridor(RegionID.JP_TOKYO, RegionID.JP_KANSAI), transfers = 1L)
        assertEquals("under three hours a change costs little", 125L, tokyoKansai.throughServiceGainBps)
        val tokyoFukuoka = estimate(corridor(RegionID.JP_TOKYO, RegionID.FUKUOKA), transfers = 3L)
        assertEquals("held at the floor", 1_500L, tokyoFukuoka.railShareBps)
        assertEquals(250L, tokyoFukuoka.throughServiceGainBps)
    }

    @Test
    fun lockedRegionsDiscountOrSilenceTheCorridor() {
        val pair = corridor(RegionID.JP_TOKYO, RegionID.JP_KANSAI)
        val full = estimate(pair)
        assertEquals(Access.FULL_OD, full.access)
        assertEquals(60_000L, full.totalTravellers)
        assertEquals(8_750L, full.railShareBps)
        assertEquals(52_500L, full.railPassengers)

        val dormant = estimate(pair, unlocked = RegionUnlockMask.NOTHING_UNLOCKED)
        assertEquals(Access.DORMANT, dormant.access)
        assertEquals(0L, dormant.railPassengers)
        assertEquals("the travellers are still there, by air", 60_000L, dormant.totalTravellers)

        val ends = listOf(RegionID.JP_TOKYO, RegionID.JP_KANSAI)
        for (open in listOf(ends.take(1), ends.drop(1), ends)) {
            val edge = estimate(pair, unlocked = RegionUnlockMask(open))
            assertEquals("$open", Access.EXTERNAL_BOUNDARY, edge.access)
            assertEquals(52_500L * 3_000L / 10_000L, edge.railPassengers)
        }
        assertEquals(Access.FULL_OD, estimate(pair, unlocked = RegionUnlockMask(ends).unlocking(RegionID.JP_NAGOYA)).access)
        assertEquals(
            "a region between alone is not an end",
            Access.DORMANT, estimate(pair, unlocked = RegionUnlockMask(listOf(RegionID.JP_NAGOYA))).access,
        )

        for (other in Spec.corridors) {
            val none = estimate(other, unlocked = RegionUnlockMask.NOTHING_UNLOCKED).railPassengers
            val edge = estimate(other, unlocked = RegionUnlockMask(listOf(other.origin))).railPassengers
            val all = estimate(other).railPassengers
            assertEquals(0L, none)
            assertTrue("${other.origin}→${other.destination}", edge <= all)
            assertTrue(all > 0L)
        }
    }

    @Test
    fun theKindOfDayScalesTheTravellers() {
        val pair = corridor(RegionID.JP_TOKYO, RegionID.JP_KANSAI)
        assertEquals(55_200L, estimate(pair, day = DemandDayKind.WEEKEND_LEISURE).totalTravellers)
        assertEquals(48_300L, estimate(pair, day = DemandDayKind.WEEKEND_LEISURE).railPassengers)
        assertEquals(84_000L, estimate(pair, day = DemandDayKind.GOLDEN_WEEK_PEAK).totalTravellers)
        assertEquals(73_500L, estimate(pair, day = DemandDayKind.GOLDEN_WEEK_PEAK).railPassengers)
        assertEquals(DemandDayKind.entries.toList(), Spec.hourlyProfiles.map { it.dayKind })
        assertEquals(listOf(10_000L, 9_200L, 14_000L), Spec.hourlyProfiles.map { it.dayMultiplierPerTenThousand })
    }

    // endregion

    // region The hours of a day (iOS's tests)

    @Test
    fun everyProfileMakesTenThousandWithNoOneAtNight() {
        for (kind in DemandDayKind.entries) {
            val weights = Spec.profile(kind).weightsBps
            assertEquals("$kind", 24, weights.size)
            assertEquals("$kind", 10_000L, weights.sum())
            assertEquals("$kind: no Shinkansen 00:00–05:59", List(6) { 0L }, weights.take(6))
            assertTrue("$kind: someone travels in every service hour", weights.drop(6).all { it > 0L })
        }
        val weekday = Spec.profile(DemandDayKind.WEEKDAY_BUSINESS).weightsBps
        assertEquals("business out at 07–09", weekday[8], weekday.subList(6, 12).max())
        assertEquals("business home at 17–20", weekday[18], weekday.subList(12, 24).max())
        val weekend = Spec.profile(DemandDayKind.WEEKEND_LEISURE).weightsBps
        assertEquals("leisure out at 08–11", weekend[9], weekend.subList(6, 12).max())
        assertEquals("leisure back at 16–19", weekend[17], weekend.subList(12, 24).max())
    }

    @Test
    fun theLargestRemainderKeepsEveryTraveller() {
        val days = listOf(
            0L, 1L, 2L, 3L, 5L, 7L, 11L, 13L, 17L, 19L, 23L, 97L, 101L, 997L, 7_919L, 104_729L, 123_457L, 1_299_709L, 15_485_863L,
            999_999_937L, Spec.MAXIMUM_DAILY_PASSENGERS,
        )
        for (kind in DemandDayKind.entries) {
            val weights = Spec.profile(kind).weightsBps
            for (daily in days) {
                val schedule = checkNotNull(Engine.distributeHourly(daily, kind))
                assertEquals(kind, schedule.dayKind)
                assertEquals(daily, schedule.dailyPassengers)
                assertEquals(24, schedule.hourlyPassengers.size)
                assertEquals("$kind, $daily: every traveller once", daily, schedule.hourlyPassengers.sum())
                assertEquals("$kind, $daily: no one at night", List(6) { 0L }, schedule.hourlyPassengers.take(6))
                schedule.hourlyPassengers.forEachIndexed { hour, passengers ->
                    val exact = daily * weights[hour]
                    val lower = exact / 10_000L
                    val upper = lower + if (exact % 10_000L == 0L) 0L else 1L
                    assertTrue("$kind, $daily, hour $hour: $passengers", passengers in lower..upper)
                }
            }
        }
    }

    @Test
    fun aDayOutOfRangeHasNoSchedule() {
        assertNull(Engine.distributeHourly(-1L, DemandDayKind.WEEKDAY_BUSINESS))
        assertNull(Engine.distributeHourly(Spec.MAXIMUM_DAILY_PASSENGERS + 1L, DemandDayKind.WEEKDAY_BUSINESS))
        assertNull(Engine.distributeHourly(Long.MAX_VALUE, DemandDayKind.GOLDEN_WEEK_PEAK))
    }

    private fun night(vararg service: Long): List<Long> = List(6) { 0L } + service.toList()

    private val pinnedSchedules = listOf(
        PinnedSchedule(DemandDayKind.WEEKDAY_BUSINESS, 1L, night(0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)),
        PinnedSchedule(DemandDayKind.WEEKDAY_BUSINESS, 7L, night(0, 1, 1, 1, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 0, 0, 0, 0)),
        PinnedSchedule(
            DemandDayKind.WEEKDAY_BUSINESS, 997L, night(35, 89, 94, 80, 55, 45, 40, 40, 45, 50, 60, 80, 84, 75, 50, 35, 25, 15),
        ),
        PinnedSchedule(
            DemandDayKind.WEEKDAY_BUSINESS, 123_457L,
            night(
                4_321, 11_111, 11_728, 9_877, 6_790, 5_556, 4_938, 4_938, 5_556, 6_173, 7_407, 9_877, 10_494, 9_259, 6_173, 4_321, 3_086, 1_852,
            ),
        ),
        PinnedSchedule(DemandDayKind.WEEKEND_LEISURE, 7L, night(0, 0, 1, 1, 1, 1, 0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0)),
        PinnedSchedule(
            DemandDayKind.WEEKEND_LEISURE, 997L, night(20, 45, 80, 94, 89, 80, 55, 45, 45, 55, 75, 84, 80, 65, 40, 25, 15, 5),
        ),
        PinnedSchedule(
            DemandDayKind.WEEKEND_LEISURE, 123_457L,
            night(
                2_469, 5_556, 9_877, 11_728, 11_111, 9_877, 6_790, 5_556, 5_556, 6_790, 9_259, 10_494, 9_876, 8_025, 4_938, 3_086, 1_852, 617,
            ),
        ),
        PinnedSchedule(DemandDayKind.GOLDEN_WEEK_PEAK, 7L, night(0, 1, 1, 1, 1, 1, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0)),
        PinnedSchedule(
            DemandDayKind.GOLDEN_WEEK_PEAK, 997L, night(40, 70, 79, 79, 74, 70, 65, 65, 65, 65, 70, 70, 65, 50, 35, 20, 10, 5),
        ),
        PinnedSchedule(
            DemandDayKind.GOLDEN_WEEK_PEAK, 123_457L,
            night(
                4_938, 8_642, 9_876, 9_876, 9_259, 8_642, 8_025, 8_025, 8_025, 8_025, 8_642, 8_642, 8_025, 6_173, 4_321, 2_469, 1_235, 617,
            ),
        ),
    )

    @Test
    fun pinnedSchedules() {
        for (pin in pinnedSchedules) {
            assertEquals("${pin.dayKind}, ${pin.daily}", pin.hourly, Engine.distributeHourly(pin.daily, pin.dayKind)?.hourlyPassengers)
        }
    }

    // endregion

    // region Portals, determinism and coding (iOS's tests)

    @Test
    fun portalTrafficAddsUpTheFourShinkansenPortals() {
        val estimates = Spec.corridors.map { estimate(it) }
        val summaries = Engine.portalTrafficSummary(estimates)
        assertEquals("the catalog's order; Hokuriku is crossed by no corridor", shinkansenPortals, summaries.map { it.portalID })
        for (summary in summaries) {
            val portal = checkNotNull(BorderPortalCatalog.portal(summary.portalID))
            assertEquals(portal.fromRegion, summary.fromRegion)
            assertEquals(portal.toRegion, summary.toRegion)
            val (east, west) = estimates.filter { summary.portalID in it.portalPath }
                .partition { regions.indexOf(it.origin) < regions.indexOf(it.destination) }
            assertEquals(summary.portalID, east.sumOf { it.railPassengers }, summary.eastboundPassengers)
            assertEquals(summary.portalID, west.sumOf { it.railPassengers }, summary.westboundPassengers)
            assertEquals("${summary.portalID}: symmetric", summary.eastboundPassengers, summary.westboundPassengers)
            assertEquals(summary.eastboundPassengers + summary.westboundPassengers, summary.totalPassengers)
        }
        assertEquals(listOf(37_318L, 62_946L, 100_103L, 103_796L), summaries.map { it.eastboundPassengers })

        val empty = Engine.portalTrafficSummary(emptyList())
        assertEquals(shinkansenPortals, empty.map { it.portalID })
        assertTrue(empty.all { it.totalPassengers == 0L })

        val oneWay = Engine.portalTrafficSummary(listOf(estimate(corridor(RegionID.FUKUOKA, RegionID.JP_TOKYO))))
        assertEquals(List(4) { 2_100L }, oneWay.map { it.eastboundPassengers })
        assertEquals(List(4) { 0L }, oneWay.map { it.westboundPassengers })
    }

    @Test
    fun theSameArgumentsGiveTheSameAnswer() {
        fun run(): String {
            val estimates = DemandDayKind.entries.flatMap { day ->
                Spec.corridors.flatMap { pair -> (0L..2L).map { estimate(pair, transfers = it, day = day) } }
            }
            val schedules = estimates.mapNotNull { Engine.distributeHourly(it.railPassengers, it.dayKind) }
            assertEquals(estimates.size, schedules.size)
            return MultiRegionJson.encode(estimates) + MultiRegionJson.encode(schedules) +
                MultiRegionJson.encode(Engine.portalTrafficSummary(estimates))
        }
        assertEquals(run(), run())
    }

    @Test
    fun everyValueReadsBackWhatItWrote() {
        roundTrip(corridor(RegionID.JP_TOKYO, RegionID.FUKUOKA), CorridorODPair::fromJson)
        roundTrip(RailAirShareCurve.STANDARD, RailAirShareCurve::fromJson)
        for (profile in Spec.hourlyProfiles) roundTrip(profile, HourlyWeightProfile::fromJson)
        roundTrip(checkNotNull(Engine.distributeHourly(123_457L, DemandDayKind.WEEKEND_LEISURE)), HourlyDemandSchedule::fromJson)
        roundTrip(RegionUnlockMask.FIVE_CORRIDOR_REGIONS, RegionUnlockMask::fromJson)
        roundTrip(RegionUnlockMask.NOTHING_UNLOCKED, RegionUnlockMask::fromJson)
        roundTrip(
            estimate(
                corridor(RegionID.JP_SANYO, RegionID.JP_TOKYO), transfers = 2L,
                unlocked = RegionUnlockMask(listOf(RegionID.JP_SANYO)), day = DemandDayKind.GOLDEN_WEEK_PEAK,
            ),
            CorridorDemandEstimate::fromJson,
        )
        for (summary in Engine.portalTrafficSummary(Spec.corridors.map { estimate(it) })) roundTrip(summary, PortalTrafficSummary::fromJson)
        for (portal in BorderPortalCatalog.japan) roundTrip(portal, BorderPortalSpec::fromJson)
        assertEquals(
            DemandDayKind.entries.toList(),
            MultiRegionJson.list(MultiRegionJson.parse("""["weekdayBusiness","weekendLeisure","goldenWeekPeak"]""")) {
                MultiRegionJson.asEnum<DemandDayKind>(it)
            },
        )
    }

    private fun refuses(text: String, decode: (JsonValue) -> MultiRegionEncodable) {
        val json = MultiRegionJson.parse(text)
        assertThrows(text, MultiRegionDecodingException::class.java) { error("read as ${decode(json)}") }
    }

    @Test
    fun decodingRefusesWhatIsOutOfShape() {
        fun corridorJson(to: String, base: Long, path: String) =
            """{"origin":"jp-tokyo","destination":"$to","baseDailyPassengers":$base,"baselineShinkansenMinutes":95,""" +
                """"baselineAirDoorToDoorMinutes":360,"portalPath":[$path]}"""
        val east = "\"portal-tokaido-east\""
        assertNotNull(CorridorODPair.fromJson(MultiRegionJson.parse(corridorJson("jp-nagoya", 1L, east))))
        refuses(corridorJson("jp-tokyo", 1L, east), CorridorODPair::fromJson)
        refuses(corridorJson("jp-kansai", 1L, "\"portal-tokaido-central\",$east"), CorridorODPair::fromJson)
        refuses(corridorJson("jp-nagoya", 0L, east), CorridorODPair::fromJson)
        refuses(corridorJson("jp-osaka", 1L, east), CorridorODPair::fromJson)
        refuses(corridorJson("jp-nagoya", 1L, "7"), CorridorODPair::fromJson)

        fun weights(hours: List<Long>) =
            """{"dayKind":"weekdayBusiness","dayMultiplierPerTenThousand":10000,"weightsBps":${hours.joinToString(",", "[", "]")}}"""
        refuses(weights(listOf(1L) + List(5) { 0L } + 9_999L + List(17) { 0L }), HourlyWeightProfile::fromJson)
        refuses(weights(List(6) { 0L } + List(17) { 500L }), HourlyWeightProfile::fromJson)

        fun hours(daily: Long, hours: List<Long>) =
            """{"dayKind":"weekendLeisure","dailyPassengers":$daily,"hourlyPassengers":${hours.joinToString(",", "[", "]")}}"""
        val morning = List(6) { 0L } + 10L + List(17) { 0L }
        assertNotNull(HourlyDemandSchedule.fromJson(MultiRegionJson.parse(hours(10L, morning))))
        refuses(hours(11L, morning), HourlyDemandSchedule::fromJson)
        refuses(hours(10L, listOf(10L) + List(23) { 0L }), HourlyDemandSchedule::fromJson)

        assertEquals(
            RegionUnlockMask(listOf(RegionID.FUKUOKA, RegionID.JP_TOKYO)),
            RegionUnlockMask.fromJson(MultiRegionJson.parse("""{"regions":["jp-tokyo","fukuoka"]}""")),
        )
        refuses("""{"regions":["jp-tokyo","jp-tokyo"]}""", RegionUnlockMask::fromJson)
        refuses("""{}""", RegionUnlockMask::fromJson)

        fun curveJson(knots: String) = """{"knots":[$knots],"contestedFromMinutes":180,"transferPenaltyMinutes":15,""" +
            """"airAdjustmentBpsPerMinute":20,"airAdjustmentCapBps":1000}"""
        refuses(curveJson("""{"minutes":60,"bps":5000},{"minutes":180,"bps":6000}"""), RailAirShareCurve::fromJson)
        refuses(curveJson("""{"minutes":60,"bps":9500},{"minutes":420,"bps":0}"""), RailAirShareCurve::fromJson)

        fun estimateJson(access: String, rail: Long) =
            """{"origin":"jp-tokyo","destination":"jp-kansai","dayKind":"weekdayBusiness","access":"$access","actualRailMinutes":150,""" +
                """"transferCount":0,"effectiveRailMinutes":150,"railShareBps":8750,"throughServiceGainBps":0,"totalTravellers":100,""" +
                """"railPassengers":$rail,"portalPath":["portal-tokaido-east","portal-tokaido-central"]}"""
        assertNotNull(CorridorDemandEstimate.fromJson(MultiRegionJson.parse(estimateJson("fullOD", 100L))))
        refuses(estimateJson("fullOD", 101L), CorridorDemandEstimate::fromJson)
        refuses(estimateJson("dormant", 1L), CorridorDemandEstimate::fromJson)

        refuses(
            """{"portalID":"portal-kanmon","fromRegion":"fukuoka","toRegion":"jp-sanyo","eastboundPassengers":-1,"westboundPassengers":0}""",
            PortalTrafficSummary::fromJson,
        )
        assertThrows(MultiRegionDecodingException::class.java) { MultiRegionJson.parse("{\"regions\":[1.5]}") }
    }

    // endregion

    // region Boundaries

    @Test
    fun theAirlineCompetesOnlyPastThreeHoursAndWithinItsCap() {
        for (air in listOf(0L, 180L, 10_000L)) assertEquals("air $air", 8_500L, Engine.railModeShareBps(180L, air, 0L))
        assertEquals("8,450 at 181 minutes, up to the share at three hours", 8_500L, Engine.railModeShareBps(181L, 600L, 0L))
        assertEquals("165 minutes and one change reach three hours exactly", 8_500L, Engine.railModeShareBps(165L, 0L, 1L))
        assertEquals("one more minute is contested", 7_450L, Engine.railModeShareBps(166L, 0L, 1L))
        // 5,500 at four hours; 20 a minute, at most 1,000: the cap is met 50 minutes away.
        assertEquals(5_500L, Engine.railModeShareBps(240L, 240L, 0L))
        assertEquals(6_480L, Engine.railModeShareBps(240L, 289L, 0L))
        assertEquals(6_500L, Engine.railModeShareBps(240L, 290L, 0L))
        assertEquals(6_500L, Engine.railModeShareBps(240L, 291L, 0L))
        assertEquals(4_520L, Engine.railModeShareBps(240L, 191L, 0L))
        assertEquals(4_500L, Engine.railModeShareBps(240L, 190L, 0L))
        assertEquals(4_500L, Engine.railModeShareBps(240L, 189L, 0L))
        assertEquals("the floor", 1_500L, Engine.railModeShareBps(420L, 0L, 0L))
        assertEquals("the floor may rise", 2_500L, Engine.railModeShareBps(420L, 600L, 0L))
        val knots = listOf(60L to 9_500L, 180L to 8_500L, 240L to 5_500L, 300L to 2_500L, 420L to 1_500L)
        for ((minutes, bps) in knots) assertEquals("$minutes minutes", bps, RailAirShareCurve.STANDARD.timeShareBps(minutes))
        assertEquals("1000 × 1 / 120 = 8, rounded down", 9_492L, RailAirShareCurve.STANDARD.timeShareBps(61L))
    }

    @Test
    fun everyKindOfDayPeaksWhereItShould() {
        fun peak(kind: DemandDayKind, hours: IntRange): Int = hours.maxBy { Spec.profile(kind).weightsBps[it] }
        assertEquals(8, peak(DemandDayKind.WEEKDAY_BUSINESS, 6..11))
        assertEquals(18, peak(DemandDayKind.WEEKDAY_BUSINESS, 12..23))
        assertEquals(9, peak(DemandDayKind.WEEKEND_LEISURE, 6..11))
        assertEquals(17, peak(DemandDayKind.WEEKEND_LEISURE, 12..23))
        assertEquals(8, peak(DemandDayKind.GOLDEN_WEEK_PEAK, 6..11))
        assertEquals(16, peak(DemandDayKind.GOLDEN_WEEK_PEAK, 12..23))
        val golden = Spec.profile(DemandDayKind.GOLDEN_WEEK_PEAK).weightsBps
        assertTrue("Golden Week is busy all day", golden.subList(7, 19).all { it >= 650L })

        val oneMore = Spec.profile(DemandDayKind.WEEKDAY_BUSINESS)
        val quietHoliday = checkNotNull(HourlyWeightProfile.create(DemandDayKind.GOLDEN_WEEK_PEAK, 10_000L, golden))
        val problems = Engine.validateAllProfiles(profiles = listOf(oneMore, Spec.profile(DemandDayKind.WEEKEND_LEISURE), quietHoliday))
        assertEquals(listOf("Golden Week is no busier than a working day"), problems)
    }

    @Test
    fun corridorsAreRefusedOnePartAtATime() {
        fun make(
            origin: RegionID = RegionID.JP_TOKYO,
            destination: RegionID = RegionID.JP_NAGOYA,
            base: Long = 1L,
            rail: Long = 1L,
            air: Long = 1L,
            path: List<String> = listOf("portal-tokaido-east"),
            portals: List<BorderPortalSpec> = BorderPortalCatalog.all,
        ) = CorridorODPair.create(origin, destination, base, rail, air, path, portals)
        assertNotNull(make())
        assertNotNull(make(base = 100_000_000L, rail = 10_000L, air = 10_000L))
        assertNull(make(base = 0L))
        assertNull(make(base = 100_000_001L))
        assertNull(make(rail = 0L))
        assertNull(make(rail = 10_001L))
        assertNull(make(air = 0L))
        assertNull(make(air = 10_001L))
        assertNull(make(path = emptyList()))
        assertNull("a portal twice", make(destination = RegionID.JP_TOKYO, path = listOf("portal-tokaido-east", "portal-tokaido-east")))
        assertNull("not in the catalog", make(path = listOf("portal-nowhere")))
        assertNull("leads elsewhere", make(destination = RegionID.JP_KANSAI))
        assertNull("does not touch Tokyo", make(path = listOf("portal-kanmon")))
        assertNull("no portals", make(portals = emptyList()))
        // A second line between Nagoya and Tokyo: out by one and back by the other comes back to a region.
        val twin = checkNotNull(
            BorderPortalSpec.create(
                "portal-twin", RegionID.JP_NAGOYA, RegionID.JP_TOKYO, BorderPortalCatalog.japan[3].position, 0L, listOf("s"), null, 1L,
            ),
        )
        val loop = listOf("portal-tokaido-east", "portal-twin", "portal-tokaido-central")
        assertNull(make(path = loop, portals = BorderPortalCatalog.all + twin))
    }

    @Test
    fun curvesProfilesAndSchedulesAreRefusedAtTheirEdges() {
        val knots = listOf(RailAirShareCurve.Knot(0L, 10_000L), RailAirShareCurve.Knot(10_000L, 1L))
        assertNotNull(RailAirShareCurve.create(knots, 10_000L, 240L, 1_000L, 10_000L))
        assertNotNull(RailAirShareCurve.create(knots, 0L, 0L, 0L, 0L))
        assertNull(RailAirShareCurve.create(knots, 10_001L, 0L, 0L, 0L))
        assertNull(RailAirShareCurve.create(knots, 0L, 241L, 0L, 0L))
        assertNull(RailAirShareCurve.create(knots, 0L, -1L, 0L, 0L))
        assertNull(RailAirShareCurve.create(knots, 0L, 0L, 1_001L, 0L))
        assertNull(RailAirShareCurve.create(knots, 0L, 0L, 0L, 10_001L))
        assertNull("one knot", curve(180L to 9_500L))
        assertNull("minutes not rising", curve(180L to 9_500L, 180L to 9_000L))
        assertNotNull("an even share is allowed", curve(60L to 9_000L, 180L to 9_000L))
        assertNull("starts past the contested minutes", curve(181L to 9_000L, 200L to 8_000L))
        assertNull("above a whole", curve(60L to 10_001L, 180L to 9_000L))
        assertNull("before zero", curve(-1L to 9_500L, 180L to 9_000L))

        val weights = Spec.weekdayBusinessWeights
        val day = DemandDayKind.WEEKDAY_BUSINESS
        assertNotNull(HourlyWeightProfile.create(day, 1L, weights))
        assertNotNull(HourlyWeightProfile.create(day, 30_000L, weights))
        assertNull(HourlyWeightProfile.create(day, 0L, weights))
        assertNull(HourlyWeightProfile.create(day, 30_001L, weights))
        assertNull("9,999", HourlyWeightProfile.create(day, 1L, weights.dropLast(1) + 149L))
        assertNull("an hour below zero", HourlyWeightProfile.create(day, 1L, List(6) { 0L } + listOf(-1L, 10_001L) + List(16) { 0L }))
        assertNull("25 hours", HourlyWeightProfile.create(day, 1L, weights + 0L))

        val empty = List(24) { 0L }
        assertNotNull(HourlyDemandSchedule.create(day, 0L, empty))
        assertNull(HourlyDemandSchedule.create(day, -1L, empty))
        assertNull(HourlyDemandSchedule.create(day, Spec.MAXIMUM_DAILY_PASSENGERS + 1L, empty))
        assertNull(HourlyDemandSchedule.create(day, 5L, List(6) { 0L } + listOf(6L, -1L) + List(16) { 0L }))
    }

    @Test
    fun aValueDoesNotChangeWithTheListItWasMadeFrom() {
        val path = mutableListOf("portal-tokaido-east")
        val pair = checkNotNull(CorridorODPair.create(RegionID.JP_TOKYO, RegionID.JP_NAGOYA, 1L, 1L, 1L, path))
        path += "portal-kanmon"
        assertEquals(listOf("portal-tokaido-east"), pair.portalPath)
        val open = mutableListOf(RegionID.JP_TOKYO, RegionID.FUKUOKA, RegionID.JP_TOKYO)
        val mask = RegionUnlockMask(open)
        open.clear()
        assertEquals("each once, in the order of the regions", listOf(RegionID.FUKUOKA, RegionID.JP_TOKYO), mask.regions)
    }

    @Test
    fun estimatesAndSummariesAreRefusedAtTheirEdges() {
        fun make(
            destination: RegionID = RegionID.JP_NAGOYA, access: Access = Access.FULL_OD, rail: Long = 95L, transfers: Long = 0L,
            effective: Long = 95L, share: Long = 9_000L, gain: Long = 1_000L, total: Long = 10L, byRail: Long = 10L,
            path: List<String> = listOf("p"),
        ) = CorridorDemandEstimate.create(
            RegionID.JP_TOKYO, destination, DemandDayKind.WEEKDAY_BUSINESS, access, rail, transfers, effective, share, gain, total, byRail, path,
        )
        assertNotNull(make())
        assertNull(make(destination = RegionID.JP_TOKYO))
        assertNull(make(rail = -1L))
        assertNull(make(rail = 10_001L, effective = 10_001L))
        assertNull(make(transfers = 10L))
        assertNull(make(effective = 94L))
        assertNull(make(share = 10_001L, gain = 0L))
        assertNull("shares past a whole", make(gain = 1_001L))
        assertNull(make(gain = -1L))
        assertNull(make(total = Spec.MAXIMUM_DAILY_PASSENGERS + 1L))
        assertNull(make(byRail = 11L))
        assertNull(make(access = Access.DORMANT))
        assertNotNull(make(access = Access.DORMANT, byRail = 0L))
        assertNull(make(path = emptyList()))
        assertNull(make(path = listOf("p", "p")))

        fun summary(id: String = "p", to: RegionID = RegionID.JP_SANYO, east: Long = 0L, west: Long = 0L) =
            PortalTrafficSummary.create(id, RegionID.FUKUOKA, to, east, west)
        assertNull(summary(id = ""))
        assertNull(summary(to = RegionID.FUKUOKA))
        assertNull(summary(west = -1L))
        assertEquals("held at the end of a Long", Long.MAX_VALUE, summary(east = Long.MAX_VALUE, west = 1L)?.totalPassengers)
        assertEquals(Long.MIN_VALUE, Engine.saturatingAdd(Long.MIN_VALUE, -1L))
        assertEquals(-1L, Engine.saturatingAdd(Long.MAX_VALUE, Long.MIN_VALUE))
    }

    @Test
    fun anEstimateOffTheMapIsLeftOut() {
        val lost = checkNotNull(
            CorridorDemandEstimate.create(
                RegionID.JP_TOKYO, RegionID.JP_NAGOYA, DemandDayKind.WEEKDAY_BUSINESS, Access.FULL_OD, 1L, 0L, 1L, 1L, 0L, 10L, 10L,
                listOf("portal-hokuriku-south"),
            ),
        )
        val summaries = Engine.portalTrafficSummary(listOf(lost))
        assertEquals("its portal is listed", shinkansenPortals + "portal-hokuriku-south", summaries.map { it.portalID })
        assertTrue("no one goes through it", summaries.all { it.totalPassengers == 0L })
    }

    @Test
    fun portalsAreRefusedOnePartAtATimeAndAnswerBothWays() {
        val place = checkNotNull(GeoAnchor.create(900_000_000L, -1_800_000_000L))
        assertNull(GeoAnchor.create(900_000_001L, 0L))
        assertNull(GeoAnchor.create(-900_000_001L, 0L))
        assertNull("180° east is 180° west", GeoAnchor.create(0L, 1_800_000_000L))
        assertNull(GeoAnchor.create(0L, -1_800_000_001L))
        fun make(
            id: String = "p", to: RegionID = RegionID.JP_SANYO, heading: Long = 0L, systems: List<String> = listOf("s"),
            tunnel: String? = null, kmh: Long = 1L,
        ) = BorderPortalSpec.create(id, RegionID.FUKUOKA, to, place, heading, systems, tunnel, kmh)
        assertNotNull(make(heading = 359L, tunnel = "t", kmh = 2_000L))
        assertNull(make(id = ""))
        assertNull(make(to = RegionID.FUKUOKA))
        assertNull(make(heading = 360L))
        assertNull(make(heading = -1L))
        assertNull(make(systems = emptyList()))
        assertNull(make(systems = listOf("s", "")))
        assertNull(make(systems = listOf("s", "s")))
        assertNull(make(tunnel = ""))
        assertNull(make(kmh = 0L))
        assertNull(make(kmh = 2_001L))

        val kanmon = BorderPortalCatalog.japan.first()
        assertEquals(29L, kanmon.headingLeaving(RegionID.FUKUOKA))
        assertEquals(209L, kanmon.headingLeaving(RegionID.JP_SANYO))
        assertNull(kanmon.headingLeaving(RegionID.JP_TOKYO))
        assertNull(kanmon.regionAcross(RegionID.JP_TOKYO))
        assertTrue(kanmon.connects(RegionID.JP_SANYO, RegionID.FUKUOKA))
        assertEquals(listOf(RegionID.JP_NAGOYA, RegionID.JP_SANYO, RegionID.JP_HOKURIKU), BorderPortalCatalog.neighbours(RegionID.JP_KANSAI))
        assertEquals(emptyList<RegionID>(), BorderPortalCatalog.neighbours(RegionID.TAIWAN))
        assertEquals(3, BorderPortalCatalog.portalsTouching(RegionID.JP_KANSAI).size)
        assertEquals(listOf(kanmon), BorderPortalCatalog.portalsBetween(RegionID.JP_SANYO, RegionID.FUKUOKA))
    }

    // endregion

    // region The same answers as the Swift sources gave

    /** Printed by the Swift sources themselves (`docs/decisions/2119.md` §3). */
    private val swiftDigests = mapOf(
        "shares" to "5ec84cdee3ab352c",
        "estimates" to "6a1236e5d47c46a9",
        "hours" to "9ea00795c9536003",
        "portals" to "5d713c11c518691f",
        "curves" to "de29d3405736db96",
        "corridors" to "71b90fe459c0da7a",
        "validator" to "3a1851f7e26be7bc",
        "odJson" to "4c75b2ad22103e7f",
    )

    private fun check(name: String, seed: Long, body: (MultiRegionDice, MultiRegionDigest) -> Unit) =
        assertEquals(name, swiftDigests.getValue(name), multiRegionDigest(seed, body))

    private fun mask(bits: Int) = RegionUnlockMask(regions.filterIndexed { index, _ -> bits shr index and 1 == 1 })

    @Test
    fun sharesAreTheOnesSwiftReckons() = check("shares", 0L) { _, digest ->
        for (rail in 0L..440L) {
            for (air in 0L..600L step 20L) {
                for (transfers in 0L..10L) digest.add("${Engine.railModeShareBps(rail, air, transfers)}")
            }
        }
    }

    @Test
    fun estimatesAreTheOnesSwiftReckons() = check("estimates", 0L) { _, digest ->
        for (pair in Spec.corridors) {
            for (day in DemandDayKind.entries) {
                for (transfers in 0L..3L) {
                    for (bits in 0..<32) {
                        digest.add(
                            Engine.estimateDailyDemand(pair, pair.baselineShinkansenMinutes + transfers * 7L, transfers, mask(bits), day),
                        )
                    }
                }
            }
        }
    }

    @Test
    fun hoursAreTheOnesSwiftReckons() = check("hours", 1_489L) { dice, digest ->
        repeat(1_000) {
            val daily = dice.next(1L shl 30) * (1L + dice.next(1_800L)) shr dice.int(40)
            for (day in DemandDayKind.entries) digest.add(Engine.distributeHourly(daily, day))
        }
    }

    @Test
    fun portalTrafficIsTheOneSwiftReckons() = check("portals", 0L) { _, digest ->
        for (day in DemandDayKind.entries) {
            for (bits in 0..<32) {
                val estimates = Spec.corridors.map {
                    Engine.estimateDailyDemand(it, it.baselineShinkansenMinutes, it.transfersWithoutThroughService, mask(bits), day)
                }
                digest.add(MultiRegionJson.encode(Engine.portalTrafficSummary(estimates)))
            }
        }
    }

    @Test
    fun anyCurveReadsAsSwiftReadsIt() = check("curves", 1_490L) { dice, digest ->
        repeat(4_000) {
            var minutes = dice.next(50L)
            var bps = 10_040L - dice.next(400L)
            val knots = List(1 + dice.int(5)) {
                RailAirShareCurve.Knot(minutes, bps).also {
                    minutes += dice.next(120L)
                    bps -= dice.next(2_600L)
                }
            }
            val contested = dice.next(200L)
            val penalty = dice.next(245L)
            val rate = dice.next(1_005L)
            val cap = dice.next(10_100L)
            val curve = RailAirShareCurve.create(knots, contested, penalty, rate, cap)
            digest.add(curve)
            if (curve != null) {
                digest.add(Engine.validateAllProfiles(curve = curve).joinToString("|"))
                repeat(5) {
                    val rail = dice.next(600L)
                    val air = dice.next(700L)
                    digest.add("${Engine.railModeShareBps(rail, air, dice.next(11L), curve)}")
                }
            }
        }
    }

    @Test
    fun anyCorridorIsMadeOrRefusedAsInSwift() = check("corridors", 1_491L) { dice, digest ->
        val portalIDs = BorderPortalCatalog.japan.map { it.id } + "portal-nowhere"
        repeat(6_000) {
            val pair = Spec.corridors[dice.int(20)]
            val origin = if (dice.int(6) == 0) RegionID.entries[dice.int(9)] else pair.origin
            val destination = if (dice.int(6) == 0) RegionID.entries[dice.int(9)] else pair.destination
            val path = if (dice.int(5) == 0) List(dice.int(5)) { portalIDs[dice.int(6)] } else pair.portalPath
            val base = dice.next(110_000_000L)
            val rail = dice.next(10_500L)
            val made = CorridorODPair.create(origin, destination, base, rail, dice.next(10_500L), path)
            digest.add(made?.let { MultiRegionJson.encode(it) + MultiRegionJson.encode(it.regionPath) + it.transfersWithoutThroughService } ?: "nil")
        }
    }

    @Test
    fun theValidatorSaysWhatSwiftSays() = check("validator", 0L) { _, digest ->
        fun add(corridors: List<CorridorODPair>) = digest.add(Engine.validateAllProfiles(corridors = corridors).joinToString("|"))
        Spec.corridors.forEachIndexed { index, pair ->
            add(Spec.corridors.filterIndexed { place, _ -> place != index })
            add(Spec.corridors + pair)
            for (change in 0..2) {
                val changed = checkNotNull(
                    CorridorODPair.create(
                        pair.origin, pair.destination,
                        if (change == 0) 15_000L else pair.baseDailyPassengers,
                        if (change == 1) 99L else pair.baselineShinkansenMinutes,
                        if (change == 2) 99L else pair.baselineAirDoorToDoorMinutes,
                        pair.portalPath,
                    ),
                )
                add(Spec.corridors.mapIndexed { place, kept -> if (place == index) changed else kept })
            }
        }
        val hokuriku = CorridorODPair.create(RegionID.JP_KANSAI, RegionID.JP_HOKURIKU, 1L, 1L, 1L, listOf("portal-hokuriku-south"))
        add(listOf(checkNotNull(hokuriku)))
        for (portal in BorderPortalCatalog.japan) digest.add(Engine.validateAllProfiles(portals = listOf(portal)).joinToString("|"))
        for (picks in (0..<64).map { listOf(it / 16, it / 4 % 4, it % 4) }) {
            val profiles = DemandDayKind.entries.zip(picks).mapNotNull { (kind, table) ->
                if (table == 3) null else HourlyWeightProfile.create(kind, 10_000L + table, Spec.hourlyProfiles[table].weightsBps)
            }
            digest.add(Engine.validateAllProfiles(profiles = profiles).joinToString("|"))
        }
    }

    @Test
    fun theTablesAreTheSameJsonAsSwifts() = check("odJson", 0L) { _, digest ->
        digest.add(MultiRegionJson.encode(BorderPortalCatalog.japan))
        digest.add(MultiRegionJson.encode(Spec.corridors))
        digest.add(RailAirShareCurve.STANDARD)
        digest.add(MultiRegionJson.encode(Spec.hourlyProfiles))
        digest.add(RegionUnlockMask.FIVE_CORRIDOR_REGIONS)
        for (west in listOf(0L, 1L, 5L, Long.MAX_VALUE)) {
            val summary = checkNotNull(PortalTrafficSummary.create("p", RegionID.FUKUOKA, RegionID.JP_SANYO, Long.MAX_VALUE - 1L, west))
            digest.add(MultiRegionJson.encode(summary) + summary.totalPassengers)
        }
    }

    // endregion

    // region Drift from the Swift sources

    private val spec = MultiRegionSwift.code("Sources/GameCore/World/MultiRegionDemandODSpec.swift")
    private val engine = MultiRegionSwift.code("Sources/GameCore/World/MultiRegionDemandODEngine.swift")
    private val contracts = MultiRegionSwift.code("Sources/GameCore/World/MultiRegionContracts.swift")

    @Test
    fun everySwiftTestIsHere() {
        MultiRegionSwift.assertSameTests("Tests/GameCoreTests/MultiRegionDemandODTests.swift", javaClass)
    }

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val swift = Regex("""static let (\w+)(?:: Int64)? = ([\d_]+)\n""").findAll(MultiRegionSwift.body(spec, "enum MultiRegionDemandODSpec"))
            .associate { MultiRegionSwift.constantName(it.groupValues[1]) to MultiRegionSwift.number(it.groupValues[2]) }
        assertEquals(9, swift.size)
        assertEquals(swift, MultiRegionSwift.constants(Spec::class.java))
        val maximumSpeed = Regex("""static let maximumSpeed: Int64 = ([\d_]+)""")
            .find(MultiRegionSwift.code("Sources/GameCore/Railway/LimitedRunningCurve.swift"))
        assertEquals(BorderPortalSpec.MAXIMUM_SPEED_KMH, MultiRegionSwift.number(checkNotNull(maximumSpeed).groupValues[1]))
    }

    @Test
    fun everySwiftTableIsHereRowByRow() {
        val pairs = Regex("""corridorPair\(\.(\w+), \.(\w+), base: ([\d_]+), rail: ([\d_]+), air: ([\d_]+), \[([^\]]*)\]\)""").findAll(spec).toList()
        assertEquals(10, pairs.size)
        val rows = pairs.flatMap {
            val (a, b, base, rail, air, path) = it.destructured
            val portals = MultiRegionSwift.strings(path)
            val numbers = listOf(base, rail, air).map(MultiRegionSwift::number)
            listOf(
                listOf(MultiRegionSwift.region(a), MultiRegionSwift.region(b), numbers, portals),
                listOf(MultiRegionSwift.region(b), MultiRegionSwift.region(a), numbers, portals.reversed()),
            )
        }
        assertEquals(
            rows,
            Spec.corridors.map {
                val numbers = listOf(it.baseDailyPassengers, it.baselineShinkansenMinutes, it.baselineAirDoorToDoorMinutes)
                listOf(it.origin, it.destination, numbers, it.portalPath)
            },
        )

        val weights = Regex("""static let (\w+)Weights: \[Int\] = \[(.*?)\]""", RegexOption.DOT_MATCHES_ALL).findAll(spec)
            .associate { found -> found.groupValues[1] to Regex("""\d+""").findAll(found.groupValues[2]).map { it.value.toLong() }.toList() }
        val profiles = Regex("""hourlyProfile\(\.(\w+), multiplier: ([\d_]+), (\w+)Weights\)""").findAll(spec)
            .map { Triple(it.groupValues[1], MultiRegionSwift.number(it.groupValues[2]), weights.getValue(it.groupValues[3])) }.toList()
        assertEquals(profiles, Spec.hourlyProfiles.map { Triple(it.dayKind.rawValue, it.dayMultiplierPerTenThousand, it.weightsBps) })

        val curve = checkNotNull(Regex("""static let standard: RailAirShareCurve = \{(.*?)\}\(\)""", RegexOption.DOT_MATCHES_ALL).find(spec)).value
        val knots = Regex("""Knot\(minutes: ([\d_]+), bps: ([\d_]+)\)""").findAll(curve)
            .map { RailAirShareCurve.Knot(MultiRegionSwift.number(it.groupValues[1]), MultiRegionSwift.number(it.groupValues[2])) }.toList()
        fun part(name: String) = MultiRegionSwift.number(checkNotNull(Regex("""$name: ([\d_]+)""").find(curve)).groupValues[1])
        assertEquals(
            RailAirShareCurve.create(
                knots, part("contestedFromMinutes"), part("transferPenaltyMinutes"), part("airAdjustmentBpsPerMinute"), part("airAdjustmentCapBps"),
            ),
            RailAirShareCurve.STANDARD,
        )

        val portals = Regex(
            """portal\("([\w-]+)", \.(\w+), \.(\w+), ([\d_]+), ([\d_]+), heading: (\d+),\s*\["(\w+)"\], tunnel: (nil|"[\w-]+"), kmh: (\d+)\)""",
        ).findAll(contracts).map {
            val (id, from, to, latitude, longitude, heading, system, tunnel, kmh) = it.destructured
            BorderPortalSpec.create(
                id, MultiRegionSwift.region(from), MultiRegionSwift.region(to),
                checkNotNull(GeoAnchor.create(MultiRegionSwift.number(latitude), MultiRegionSwift.number(longitude))),
                heading.toLong(), listOf(system), tunnel.trim('"').takeIf { name -> name != "nil" }, kmh.toLong(),
            )
        }.toList()
        assertEquals(5, portals.size)
        assertEquals(portals, BorderPortalCatalog.japan)
    }

    @Test
    fun everySwiftTypeIsHereWithItsFieldsAndCases() {
        val types = mapOf<String, Class<*>>(
            "CorridorODPair" to CorridorODPair::class.java,
            "RailAirShareCurve" to RailAirShareCurve::class.java,
            "Knot" to RailAirShareCurve.Knot::class.java,
            "HourlyWeightProfile" to HourlyWeightProfile::class.java,
            "HourlyDemandSchedule" to HourlyDemandSchedule::class.java,
            "RegionUnlockMask" to RegionUnlockMask::class.java,
            "CorridorDemandEstimate" to CorridorDemandEstimate::class.java,
            "PortalTrafficSummary" to PortalTrafficSummary::class.java,
        )
        MultiRegionSwift.assertSameStructs(spec, types)
        MultiRegionSwift.assertSameFields(contracts, "BorderPortalSpec", BorderPortalSpec::class.java)
        MultiRegionSwift.assertSameFields(MultiRegionSwift.code("Sources/GameCore/World/GeoAnchor.swift"), "GeoAnchor", GeoAnchor::class.java)
        assertEquals(
            setOf("DemandDayKind", "Access", "MultiRegionDemandODSpec"),
            Regex("""public enum (\w+)""").findAll(spec).map { it.groupValues[1] }.toSet(),
        )
        MultiRegionSwift.assertSameCases(spec, "DemandDayKind", DemandDayKind.entries)
        MultiRegionSwift.assertSameCases(spec, "Access", Access.entries)
        MultiRegionSwift.assertSameCases(contracts, "RegionID", RegionID.entries)
        val body = MultiRegionSwift.body(contracts, "enum RegionID")
        fun saidTrue(property: String): Set<String> {
            val rule = checkNotNull(Regex("""var $property: Bool \{.*?case ([^:]*): (\w+)\s*case ([^:]*): (\w+)""", RegexOption.DOT_MATCHES_ALL).find(body))
            val (first, firstAnswer, second, _) = rule.destructured
            return Regex("""\.(\w+)""").findAll(if (firstAnswer == "true") first else second).map { it.groupValues[1] }.toSet()
        }
        assertEquals(saidTrue("isJapanRegion").map(MultiRegionSwift::region).toSet(), RegionID.entries.filter { it.isJapanRegion }.toSet())
        assertEquals(saidTrue("isOpenForGameplay").map(MultiRegionSwift::region).toSet(), RegionID.entries.filter { it.isOpenForGameplay }.toSet())
    }

    /** The regions another contract of the app already names (decision 2094) are the same ones. */
    @Test
    fun theRegionsAgreeWithTheCorridorAudioContract() {
        assertEquals(
            JapanCorridorRegionID.entries.map { Triple(it.rawValue, it.isJapanRegion, it.isOpenForGameplay) },
            RegionID.entries.map { Triple(it.rawValue, it.isJapanRegion, it.isOpenForGameplay) },
        )
        assertEquals(
            JapanCorridorBorderPortalCatalog.japan.map { listOf(it.id, it.fromRegion.rawValue, it.toRegion.rawValue, it.headingDegrees.toLong(), it.systemIDs, it.tunnelSectionID, it.handoverSpeedLimitKmh) },
            BorderPortalCatalog.japan.map { listOf(it.id, it.fromRegion.rawValue, it.toRegion.rawValue, it.headingDegrees, it.systemIDs, it.tunnelSectionID, it.handoverSpeedLimitKmh) },
        )
    }

    @Test
    fun theFilesUseWholeNumbersOnly() {
        for (name in listOf("MultiRegionDemandODSpec", "MultiRegionDemandODEngine")) {
            MultiRegionSwift.assertWholeNumbers("$name.kt", StringsAndWiringTestSources.source("$name.kt"))
            MultiRegionSwift.assertWholeNumbers("$name.swift", MultiRegionSwift.text("Sources/GameCore/World/$name.swift"))
        }
        for (bad in listOf("val a: Double = b", "x.toFloat()", "a * 1.5", "a * 2f", "a * 1e3", "Math.round(a)", "kotlin.math.floor(a)")) {
            assertTrue(bad, MultiRegionSwift.fractions(bad).isNotEmpty())
        }
        for (good in listOf("1..10_000", "0L..<24L", "a.b", "// 1.5 Double", "\"1.5\"", "0x2f", "7L / 2L")) {
            assertEquals(good, emptyList<String>(), MultiRegionSwift.fractions(good))
        }
    }

    /**
     * SHA-256 of the Swift code without comments and white space. When one
     * goes red: bring the iOS change over, print the digests again
     * (`docs/decisions/2119.md` §3), and only then change the lock.
     */
    @Test
    fun theSwiftSourcesAreTheOnesPorted() {
        val tests = MultiRegionSwift.code("Tests/GameCoreTests/MultiRegionDemandODTests.swift")
        val regionsAndPortals = contracts.substringBefore("public enum ServicePeriod")
        assertTrue("extension BorderPortalSpec: Codable" in regionsAndPortals && "enum BorderPortalCatalog" in regionsAndPortals)
        val anchor = MultiRegionSwift.body(MultiRegionSwift.code("Sources/GameCore/World/GeoAnchor.swift"), "struct GeoAnchor")
        assertEquals(
            mapOf(
                "spec" to "b7b005b58027b5056a6f748f9484652af765897ee5712644383ca087fac7885c",
                "engine" to "1cf8307fbe4b17fa0fbe3f5b6f0f0f3d1400697210e1cd50334f33c73a439d84",
                "tests" to "0b0e68e4aba2fc35ea028ef9f14d77315ebc3321c8494428f7ac9f1aec6211d1",
                "regionsAndPortals" to "61510eedf63b4ce0d844293b23871523f121fe2e42f95f5aea5d4b5be8da9874",
                "anchor" to "72a29f08235f815e797ff80d944e81b7218c88af5c34d5abd9983ed51b5280b8",
            ),
            mapOf("spec" to spec, "engine" to engine, "tests" to tests, "regionsAndPortals" to regionsAndPortals, "anchor" to anchor)
                .mapValues { MultiRegionSwift.lock(it.value) },
        )
    }

    // endregion
}

/** FNV-1a (64 bits) of lines, as the Swift program of decision 2119 adds them up. */
internal class MultiRegionDigest {
    private var hash = 0xCBF2_9CE4_8422_2325uL

    val hex: String get() = hash.toString(16).padStart(16, '0')

    fun add(line: String) {
        for (byte in (line + "\n").encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
    }

    fun add(value: MultiRegionEncodable?) = add(value?.let(MultiRegionJson::encode) ?: "nil")
}

/** The same rolls on every device: a linear congruential sequence, no randomness. */
internal class MultiRegionDice(private var state: ULong) {
    fun next(bound: Long): Long {
        state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
        return ((state shr 33) % bound.toULong()).toLong()
    }

    fun int(bound: Int): Int = next(bound.toLong()).toInt()

    /** 0 to [Long.MAX_VALUE], small ones as likely as large. */
    fun big(): Long {
        val high = next(1L shl 31)
        val low = next(1L shl 31)
        val bit = next(2L)
        return ((high shl 32) or (low shl 1) or bit) shr int(63)
    }
}

internal fun multiRegionDigest(seed: Long, body: (MultiRegionDice, MultiRegionDigest) -> Unit): String =
    MultiRegionDigest().also { body(MultiRegionDice(seed.toULong()), it) }.hex

internal fun <T : MultiRegionEncodable> assertRoundTrip(value: T, decode: (JsonValue) -> T) {
    val text = MultiRegionJson.encode(value)
    val read = decode(MultiRegionJson.parse(text))
    assertEquals(value, read)
    assertEquals("the same text again", text, MultiRegionJson.encode(read))
}

/** Reads the Swift sources the two contracts of decision 2119 are ported from. */
internal object MultiRegionSwift {
    private val comments = Regex("""//[^\n]*|/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL)
    private val strings = Regex(""""(?:\\.|[^"\\\n])*"""")
    private val fractionTypes = Regex(
        """\b(?:Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal|BigDecimal|NSNumber|NSDecimalNumber|DoubleArray|FloatArray)\b""" +
            """|\bto(?:Double|Float|BigDecimal)\b|\bkotlin\.math\b|\bMath\.(?:round|floor|ceil|rint|pow|sqrt)\b""",
    )
    private val fractionLiterals = Regex("""(?<![\w.])\d[\d_]*(?:\.\d[\d_]*(?:[eE][+-]?\d+)?[fF]?|[eE][+-]?\d+[fF]?|[fF])\b""")

    fun text(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    fun code(path: String): String = text(path).replace(comments, "")

    fun number(text: String): Long = text.replace("_", "").toLong()

    fun strings(list: String): List<String> = Regex(""""([^"]*)"""").findAll(list).map { it.groupValues[1] }.toList()

    /** `maximumDistanceTenthsKm` → `MAXIMUM_DISTANCE_TENTHS_KM`; also what a Swift case is called here. */
    fun constantName(swift: String): String = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    fun region(swift: String): RegionID = RegionID.valueOf(constantName(swift))

    /** What is between the braces of `declaration`, ending at the brace of its own indentation. */
    fun body(code: String, declaration: String): String {
        val found = Regex("""(?m)^( *)(?:public |private )?${Regex.escape(declaration)}\b[^{\n]*\{\n""").findAll(code).toList()
        assertEquals("$declaration once", 1, found.size)
        val rest = code.substring(found.single().range.last + 1)
        return rest.substring(0, rest.indexOf("\n${found.single().groupValues[1]}}") + 1)
    }

    private fun fields(type: Class<*>): List<String> =
        type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.map { it.name }

    fun assertSameFields(code: String, name: String, type: Class<*>) {
        val body = body(code, "struct $name")
        val indent = checkNotNull(Regex("""(?m)^ +(?=public let )""").findAll(body).minByOrNull { it.value.length }).value
        assertEquals(name, Regex("""(?m)^${indent}public let (\w+):""").findAll(body).map { it.groupValues[1] }.toList(), fields(type))
    }

    fun assertSameStructs(code: String, types: Map<String, Class<*>>) {
        assertEquals(Regex("""public struct (\w+)""").findAll(code).map { it.groupValues[1] }.toSet(), types.keys)
        for ((name, type) in types) assertSameFields(code, name, type)
    }

    fun assertSameCases(code: String, name: String, entries: List<MultiRegionRawValue>) {
        val swift = Regex("""(?m)^\s+case (\w+)(?: = "([^"]*)")?$""").findAll(body(code, "enum $name"))
            .map { constantName(it.groupValues[1]) to it.groupValues[2].ifEmpty { it.groupValues[1] } }.toList()
        assertEquals(name, swift, entries.map { (it as Enum<*>).name to it.rawValue })
    }

    /** Every constant of a Kotlin object by its name; lists and values are left out. */
    fun constants(type: Class<*>): Map<String, Long> =
        type.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && (it.type == Long::class.java || it.type == Int::class.java) && !it.name.startsWith("$") }
            .associate { it.name to (it.apply { isAccessible = true }.get(null) as Number).toLong() }

    fun assertSameTests(path: String, type: Class<*>) {
        val swift = Regex("""func test(\w+)\(\)""").findAll(code(path)).map { it.groupValues[1].replaceFirstChar(Char::lowercase) }.toSet()
        assertTrue("the Swift tests are read", swift.size >= 20)
        val here = type.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals("iOS tests missing here", emptySet<String>(), swift - here)
    }

    /** The fractions in a source, outside its comments and strings. */
    fun fractions(source: String): List<String> {
        val code = source.replace(comments, " ").replace(strings, "\"\"")
        return (fractionTypes.findAll(code) + fractionLiterals.findAll(code)).map { it.value }.toList()
    }

    fun assertWholeNumbers(name: String, source: String) = assertEquals(name, emptyList<String>(), fractions(source))

    fun lock(code: String): String =
        MessageDigest.getInstance("SHA-256").digest(code.replace(Regex("""\s+"""), "").encodeToByteArray())
            .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }
}
