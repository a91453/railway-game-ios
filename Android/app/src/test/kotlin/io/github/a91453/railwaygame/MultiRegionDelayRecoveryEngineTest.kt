package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.DelayDispatchBorderPortalCatalog as BorderPortalCatalog
import io.github.a91453.railwaygame.DelayDispatchGameTime as GameTime
import io.github.a91453.railwaygame.DelayDispatchJsonCodec as Codec
import io.github.a91453.railwaygame.DelayDispatchRegionID as RegionID
import io.github.a91453.railwaygame.MultiRegionDelayRecoveryEngine as Engine
import io.github.a91453.railwaygame.ScheduledTrainLeg.Call as TrainCall

/**
 * Decision 2123: Android 1:1 parity test suite for iOS decision 1488
 * (`Tests/GameCoreTests/MultiRegionDelayRecoveryTests.swift`), plus:
 * - all 20 boundary cases and the 180-scenario invariant grid from
 *   `tools/japan-corridor/delay_recovery_audit.py` pinned by FNV-1a 64 digest;
 * - GameCore support type parity (`GameTime`, `GeoAnchor`, `RegionID`,
 *   `BorderPortalSpec`, `BorderPortalCatalog`);
 * - cross-platform zero-drift reflection & Swift source parsing checks;
 * - zero-float / zero-import audit on both Kotlin source files;
 * - FNV-1a 64-bit source hash locks on both original Swift files.
 */
class MultiRegionDelayRecoveryEngineTest {
    // region The five-region line (identical fixture to MultiRegionDelayRecoveryTests.swift)

    private fun station(
        id: String,
        region: RegionID,
        capability: StationPassingCapability,
        portal: String? = null,
    ): CorridorDispatchStation = CorridorDispatchStation(
        id = id,
        regionID = region,
        passingCapability = capability,
        minimumDwellSeconds = 30L,
        portalToNextID = portal,
    )

    private val loop = StationPassingCapability.SideSiding(passingTracks = 2)
    private val noLoop = StationPassingCapability.None

    /**
     * Tokyo to Hakata through the five regions and the four portals between
     * them: Atami, Shin-Kobe, Okayama and Hiroshima have no passing loop,
     * Hamamatsu, Maibara, Himeji and Fukuyama have one.
     */
    private fun stations(): List<CorridorDispatchStation> = listOf(
        station("tokyo", RegionID.JP_TOKYO, noLoop),
        station("atami", RegionID.JP_TOKYO, noLoop, portal = "portal-tokaido-east"),
        station("hamamatsu", RegionID.JP_NAGOYA, loop),
        station("nagoya", RegionID.JP_NAGOYA, noLoop, portal = "portal-tokaido-central"),
        station("maibara", RegionID.JP_KANSAI, loop),
        station("shin-kobe", RegionID.JP_KANSAI, noLoop, portal = "portal-sanyo-kansai"),
        station("himeji", RegionID.JP_SANYO, loop),
        station("okayama", RegionID.JP_SANYO, noLoop),
        station("fukuyama", RegionID.JP_SANYO, loop),
        station("hiroshima", RegionID.JP_SANYO, noLoop, portal = "portal-kanmon"),
        station("hakata", RegionID.FUKUOKA, noLoop),
    )

    private fun stop(station: String, arrival: Long, departure: Long, allow: Long): TrainCall =
        TrainCall(
            stationID = station,
            arrivalSeconds = arrival,
            departureSeconds = departure,
            stops = true,
            recoveryAllowanceSeconds = allow,
        )

    private fun pass(station: String, time: Long, allow: Long): TrainCall =
        TrainCall(
            stationID = station,
            arrivalSeconds = time,
            departureSeconds = time,
            stops = false,
            recoveryAllowanceSeconds = allow,
        )

    /**
     * From 06:00: a Kodama calling everywhere, waiting at Hamamatsu for
     * Nozomi 1 and Hikari 501 and at Himeji for Nozomi 3 (planned overtakes),
     * the Nozomi and the Hikari calling at Nagoya, Shin-Kobe, Okayama and
     * Hiroshima.
     */
    private fun trains(): List<ScheduledTrainLeg> = listOf(
        ScheduledTrainLeg(
            trainID = "kodama-701",
            tier = DispatchPriorityTier.SHINKANSEN_LOCAL,
            calls = listOf(
                stop("tokyo", 21600L, 21600L, allow = 60L),
                stop("atami", 24300L, 24360L, allow = 60L),
                stop("hamamatsu", 26760L, 27480L, allow = 60L),
                stop("nagoya", 28980L, 29040L, allow = 60L),
                stop("maibara", 30540L, 30600L, allow = 60L),
                stop("shin-kobe", 32400L, 32460L, allow = 60L),
                stop("himeji", 33660L, 34200L, allow = 60L),
                stop("okayama", 35400L, 35460L, allow = 60L),
                stop("fukuyama", 36660L, 36720L, allow = 60L),
                stop("hiroshima", 38220L, 38280L, allow = 60L),
                stop("hakata", 41880L, 41880L, allow = 0L),
            ),
            turnaround = TurnaroundPolicy.shinkansenTerminal(
                scheduledTurnaroundSeconds = 1200L,
                returnTrainID = "kodama-702",
            ),
        ),
        ScheduledTrainLeg(
            trainID = "nozomi-1",
            tier = DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS,
            calls = listOf(
                stop("tokyo", 22500L, 22500L, allow = 30L),
                pass("atami", 24900L, allow = 30L),
                pass("hamamatsu", 27000L, allow = 30L),
                stop("nagoya", 28200L, 28260L, allow = 30L),
                pass("maibara", 29460L, allow = 30L),
                stop("shin-kobe", 30960L, 31020L, allow = 30L),
                pass("himeji", 31920L, allow = 30L),
                stop("okayama", 32820L, 32880L, allow = 30L),
                pass("fukuyama", 33780L, allow = 30L),
                stop("hiroshima", 34980L, 35040L, allow = 30L),
                stop("hakata", 38040L, 38040L, allow = 0L),
            ),
            turnaround = TurnaroundPolicy.shinkansenTerminal(
                scheduledTurnaroundSeconds = 900L,
                returnTrainID = "nozomi-2",
            ),
        ),
        ScheduledTrainLeg(
            trainID = "hikari-501",
            tier = DispatchPriorityTier.SHINKANSEN_EXPRESS,
            calls = listOf(
                stop("tokyo", 22800L, 22800L, allow = 30L),
                pass("atami", 25200L, allow = 30L),
                pass("hamamatsu", 27300L, allow = 30L),
                stop("nagoya", 28500L, 28560L, allow = 30L),
                pass("maibara", 29760L, allow = 30L),
                stop("shin-kobe", 31260L, 31320L, allow = 30L),
                pass("himeji", 32220L, allow = 30L),
                stop("okayama", 33120L, 33180L, allow = 30L),
                pass("fukuyama", 34080L, allow = 30L),
                stop("hiroshima", 35280L, 35340L, allow = 30L),
                stop("hakata", 38340L, 38340L, allow = 0L),
            ),
        ),
        ScheduledTrainLeg(
            trainID = "nozomi-3",
            tier = DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS,
            calls = listOf(
                stop("tokyo", 24600L, 24600L, allow = 30L),
                pass("atami", 27000L, allow = 30L),
                pass("hamamatsu", 29100L, allow = 30L),
                stop("nagoya", 30300L, 30360L, allow = 30L),
                pass("maibara", 31560L, allow = 30L),
                stop("shin-kobe", 33060L, 33120L, allow = 30L),
                pass("himeji", 34020L, allow = 30L),
                stop("okayama", 34920L, 34980L, allow = 30L),
                pass("fukuyama", 35880L, allow = 30L),
                stop("hiroshima", 37080L, 37140L, allow = 30L),
                stop("hakata", 40140L, 40140L, allow = 0L),
            ),
        ),
    )

    private fun cascade(
        delays: List<DelayInjection>,
        corridorStations: List<CorridorDispatchStation> = stations(),
        corridorTrains: List<ScheduledTrainLeg> = trains(),
    ): DelayCascadeReport = Engine.simulateCorridorCascade(
        stations = corridorStations,
        trains = corridorTrains,
        initialDelays = delays,
        minHeadwaySeconds = DelayDispatchDefaults.SHINKANSEN_STANDARD_HEADWAY_SECONDS,
        overtakeClearanceSeconds = DelayDispatchDefaults.OVERTAKE_CLEARANCE_SECONDS,
    )

    /** Scenario A: the Kodama leaves Tokyo ten minutes late. */
    private val kodamaLateAtTokyo = listOf(
        DelayInjection(trainID = "kodama-701", stationID = "tokyo", extraSeconds = 600L),
    )

    /** Scenario D: the Kodama stands thirty minutes at Shin-Kobe. */
    private val kodamaHeldAtShinKobe = listOf(
        DelayInjection(trainID = "kodama-701", stationID = "shin-kobe", extraSeconds = 1800L),
    )

    /** Scenario E: the Kodama stands fifteen minutes at Maibara. */
    private val kodamaHeldAtMaibara = listOf(
        DelayInjection(trainID = "kodama-701", stationID = "maibara", extraSeconds = 900L),
    )

    // endregion

    // region Part 1: Priority and headway (1:1 from MultiRegionDelayRecoveryTests.swift)

    @Test
    fun testTheSevenTiersAreStrictlyOrdered() {
        assertEquals(
            listOf(
                DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS,
                DispatchPriorityTier.SHINKANSEN_EXPRESS,
                DispatchPriorityTier.SHINKANSEN_LOCAL,
                DispatchPriorityTier.CONVENTIONAL_LIMITED_EXPRESS,
                DispatchPriorityTier.CONVENTIONAL_RAPID,
                DispatchPriorityTier.CONVENTIONAL_LOCAL,
                DispatchPriorityTier.DEADHEAD,
            ),
            DispatchPriorityTier.entries,
        )
        assertEquals((1..7).toList(), DispatchPriorityTier.entries.map { it.rank })
        for (a in DispatchPriorityTier.entries) {
            assertFalse("no tier passes its own", a.outranks(a))
            assertFalse(a.yieldsTo(a))
            for (b in DispatchPriorityTier.entries) {
                if (a == b) continue
                assertEquals(a.rank < b.rank, a.outranks(b))
                assertNotEquals("exactly one of two tiers goes first", a.outranks(b), b.outranks(a))
                assertEquals("the lesser gives way", a.outranks(b), b.yieldsTo(a))
            }
        }
        assertEquals(
            DispatchPriorityTier.entries.reversed(),
            DispatchPriorityTier.entries.sortedWith(DispatchPriorityTier.PRECEDENCE_COMPARATOR),
        )
        assertTrue(DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS.outranks(DispatchPriorityTier.SHINKANSEN_LOCAL))
        assertFalse(DispatchPriorityTier.DEADHEAD.outranks(DispatchPriorityTier.CONVENTIONAL_LOCAL))
    }

    @Test
    fun testTheDefaultsAreTheStandardValues() {
        assertEquals(180L, DelayDispatchDefaults.SHINKANSEN_STANDARD_HEADWAY_SECONDS)
        assertEquals(150L, DelayDispatchDefaults.SHINKANSEN_PEAK_HEADWAY_SECONDS)
        assertEquals(120L, DelayDispatchDefaults.METROPOLITAN_TRUNK_HEADWAY_SECONDS)
        assertEquals(60L, DelayDispatchDefaults.OVERTAKE_CLEARANCE_SECONDS)
        assertEquals(720L, DelayDispatchDefaults.SHINKANSEN_MINIMUM_TURNAROUND_SECONDS)
        assertEquals(180L, DelayDispatchDefaults.METRO_MINIMUM_TURNAROUND_SECONDS)
        assertEquals(720L, TurnaroundPolicy.shinkansenTerminal(scheduledTurnaroundSeconds = 900L).minTurnaroundSeconds)
        assertEquals(180L, TurnaroundPolicy.metroTerminal(scheduledTurnaroundSeconds = 300L).minTurnaroundSeconds)
        assertEquals(GameTime(seconds = 21600L), trains()[0].calls[0].scheduledDeparture)
        assertEquals("06:00", 360L, trains()[0].calls[0].scheduledDeparture.minute)
    }

    @Test
    fun testNoTwoTrainsAreCloserThanTheHeadway() {
        val corridorStations = stations()
        for (delays in listOf(emptyList(), kodamaLateAtTokyo, kodamaHeldAtShinKobe, kodamaHeldAtMaibara)) {
            val report = cascade(delays)
            for (st in corridorStations) {
                val records = report.trains.mapNotNull { outcome ->
                    outcome.stations.firstOrNull { record -> record.stationID == st.id }
                }
                for (times in listOf(
                    records.mapNotNull { it.departureSeconds }.sorted(),
                    records.mapNotNull { it.arrivalSeconds }.sorted(),
                )) {
                    for (i in 0 until times.size - 1) {
                        val earlier = times[i]
                        val later = times[i + 1]
                        assertTrue("${st.id}: $earlier then $later", later - earlier >= 180L)
                    }
                }
            }
            for (overtake in report.overtakes) {
                val heldRun = checkNotNull(report.outcome(overtake.heldTrainID))
                val held = checkNotNull(heldRun.stations.firstOrNull { it.stationID == overtake.stationID })
                val left = checkNotNull(held.departureSeconds)
                assertTrue(
                    "the clearance at ${overtake.stationID}",
                    left - overtake.overtakingDepartureSeconds >= 60L,
                )
            }
        }
    }

    // endregion

    // region Part 1: Overtakes (1:1 from MultiRegionDelayRecoveryTests.swift)

    private data class OvertakeRow(
        val aheadReady: Long,
        val behindReady: Long,
        val aheadRun: Long,
        val behindRun: Long,
        val clearance: Long,
        val headway: Long,
        val held: Long,
        val extra: Long,
        val saved: Long,
    )

    private val overtakeRows = listOf(
        OvertakeRow(1000L, 1100L, 600L, 300L, 60L, 180L, 1160L, 280L, 380L),
        OvertakeRow(1000L, 1100L, 600L, 300L, 300L, 180L, 1400L, 400L, 380L),
        OvertakeRow(1000L, 1100L, 600L, 300L, 60L, 150L, 1160L, 250L, 350L),
        OvertakeRow(27480L, 27000L, 1500L, 1200L, 60L, 180L, 27480L, 0L, 960L),
        OvertakeRow(1000L, 1050L, 900L, 600L, 60L, 120L, 1110L, 170L, 370L),
    )

    private fun kodama(ready: Long, run: Long): DispatchTrainState = DispatchTrainState(
        trainID = "slow",
        tier = DispatchPriorityTier.SHINKANSEN_LOCAL,
        readySeconds = ready,
        scheduledDepartureSeconds = ready,
        canWaitHere = true,
        minimumRunSecondsToNext = run,
        scheduledArrivalAtNextSeconds = ready + run,
    )

    private fun nozomi(ready: Long, run: Long): DispatchTrainState = DispatchTrainState(
        trainID = "fast",
        tier = DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS,
        readySeconds = ready,
        scheduledDepartureSeconds = ready,
        canWaitHere = false,
        minimumRunSecondsToNext = run,
        scheduledArrivalAtNextSeconds = ready + run,
    )

    @Test
    fun testTheOvertakeTable() {
        val hamamatsu = stations()[2]
        for (row in overtakeRows) {
            val decision = checkNotNull(
                Engine.evaluateOvertake(
                    ahead = kodama(ready = row.aheadReady, run = row.aheadRun),
                    behind = nozomi(ready = row.behindReady, run = row.behindRun),
                    station = hamamatsu,
                    clearanceSeconds = row.clearance,
                    minHeadwaySeconds = row.headway,
                ),
            )
            assertEquals(row.held, decision.heldEarliestDepartureSeconds)
            assertEquals(row.extra, decision.heldExtraDelaySeconds)
            assertEquals(row.saved, decision.overtakingSavedSeconds)
            assertEquals(row.behindReady, decision.overtakingDepartureSeconds)
            assertEquals(row.behindReady + row.behindRun, decision.overtakingArrivalAtNextSeconds)
            assertEquals(row.behindReady < row.aheadReady, decision.wasPlanned)
        }
    }

    @Test
    fun testNozomiPassesKodamaAtHamamatsuAndFukuyama() {
        val corridorStations = stations()
        for (st in listOf(corridorStations[2], corridorStations[8])) {
            assertEquals(StationPassingCapability.SideSiding(passingTracks = 2), st.passingCapability)
            val decision = checkNotNull(
                Engine.evaluateOvertake(
                    ahead = kodama(ready = 1000L, run = 600L),
                    behind = nozomi(ready = 1100L, run = 300L),
                    station = st,
                    clearanceSeconds = 60L,
                ),
            )
            assertEquals(
                OvertakeDecision(
                    stationID = st.id,
                    heldTrainID = "slow",
                    heldTier = DispatchPriorityTier.SHINKANSEN_LOCAL,
                    overtakingTrainID = "fast",
                    overtakingTier = DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS,
                    overtakingDepartureSeconds = 1100L,
                    overtakingArrivalAtNextSeconds = 1400L,
                    heldEarliestDepartureSeconds = 1160L,
                    heldExtraDelaySeconds = 280L,
                    overtakingSavedSeconds = 380L,
                    wasPlanned = false,
                ),
                decision,
            )
        }
    }

    @Test
    fun testNoOvertakeWhereThereIsNoPassingLoop() {
        val corridorStations = stations()
        val noLoops = corridorStations.filter { !it.passingCapability.allowsOvertake }
        assertEquals(
            listOf("tokyo", "atami", "nagoya", "shin-kobe", "okayama", "hiroshima", "hakata"),
            noLoops.map { it.id },
        )
        for (id in listOf("atami", "shin-kobe", "okayama", "hiroshima")) {
            val st = corridorStations.firstOrNull { it.id == id }
            assertNotNull("$id is on the line", st)
            assertEquals(0, st!!.passingCapability.passingTracks)
            assertNull(
                "$id has no loop",
                Engine.evaluateOvertake(
                    ahead = kodama(ready = 1000L, run = 600L),
                    behind = nozomi(ready = 1100L, run = 300L),
                    station = st,
                    clearanceSeconds = 60L,
                ),
            )
        }
    }

    @Test
    fun testNoOvertakeOfTheSameOrAHigherTierOrOfAPassingTrain() {
        val hamamatsu = stations()[2]
        val hikariAhead = kodama(ready = 1000L, run = 600L).copy(tier = DispatchPriorityTier.SHINKANSEN_EXPRESS)
        val hikariBehind = nozomi(ready = 1100L, run = 300L).copy(tier = DispatchPriorityTier.SHINKANSEN_EXPRESS)
        assertNull(
            "same tier",
            Engine.evaluateOvertake(ahead = hikariAhead, behind = hikariBehind, station = hamamatsu, clearanceSeconds = 60L),
        )

        val nozomiAhead = nozomi(ready = 1000L, run = 600L).copy(canWaitHere = true)
        assertNull(
            "lower tier",
            Engine.evaluateOvertake(
                ahead = nozomiAhead,
                behind = kodama(ready = 1100L, run = 300L),
                station = hamamatsu,
                clearanceSeconds = 60L,
            ),
        )

        val passing = kodama(ready = 1000L, run = 600L).copy(canWaitHere = false)
        assertNull(
            "not calling",
            Engine.evaluateOvertake(
                ahead = passing,
                behind = nozomi(ready = 1100L, run = 300L),
                station = hamamatsu,
                clearanceSeconds = 60L,
            ),
        )

        assertNull(
            "too far behind to catch up",
            Engine.evaluateOvertake(
                ahead = kodama(ready = 1000L, run = 600L),
                behind = nozomi(ready = 2000L, run = 300L),
                station = hamamatsu,
                clearanceSeconds = 60L,
            ),
        )
    }

    @Test
    fun testAStationWithoutALoopMakesTheFasterTrainFollow() {
        // The Kodama stands at Shin-Kobe (no loop) while Nozomi 3 comes up
        // behind it: the Nozomi follows it out at the headway and passes it
        // only at Himeji, the next loop.
        val report = cascade(kodamaHeldAtShinKobe)
        assertFalse(report.overtakes.any { it.stationID == "shin-kobe" })
        val loops = stations().filter { it.passingCapability.allowsOvertake }.map { it.id }.toSet()
        assertTrue(report.overtakes.all { it.stationID in loops })

        val nozomi = checkNotNull(report.outcome("nozomi-3"))
        val atShinKobe = checkNotNull(nozomi.stations.firstOrNull { it.stationID == "shin-kobe" })
        assertEquals(0L, atShinKobe.arrivalDelaySeconds)
        assertEquals("out at the headway behind the Kodama, 1800 late", 1320L, atShinKobe.departureDelaySeconds)
        assertEquals(1560L, nozomi.maximumDelaySeconds)
        assertEquals(1380L, nozomi.terminalDelaySeconds)

        val atHimeji = checkNotNull(report.overtakes.lastOrNull())
        assertEquals("himeji", atHimeji.stationID)
        assertEquals("nozomi-3", atHimeji.overtakingTrainID)
        assertEquals(35580L, atHimeji.overtakingDepartureSeconds)
        assertEquals(35640L, atHimeji.heldEarliestDepartureSeconds)
        assertEquals(330L, atHimeji.heldExtraDelaySeconds)
        assertEquals(300L, atHimeji.overtakingSavedSeconds)

        val kodama = checkNotNull(report.outcome("kodama-701"))
        assertEquals(1800L, kodama.maximumDelaySeconds)
        assertEquals(1230L, kodama.terminalDelaySeconds)
        assertNull("still late at Hakata", kodama.recoveryStationID)
        assertEquals(
            TurnaroundRecovery(
                arrivalDelaySeconds = 1230L,
                slackSeconds = 480L,
                absorbedSeconds = 480L,
                propagatedReturnDelaySeconds = 750L,
                returnTrainID = "kodama-702",
            ),
            kodama.turnaround,
        )
        assertEquals(
            DelayCascadeReport.Summary(
                maximumDelaySeconds = 1800L,
                affectedTrainCount = 2,
                unrecoveredTrainCount = 2,
                totalTerminalDelaySeconds = 2610L,
                totalAbsorbedSeconds = 480L,
                totalPropagatedReturnDelaySeconds = 750L,
                crossRegionSpilloverSeconds = 5865L,
                unplannedOvertakeCount = 0,
            ),
            report.summary,
        )
    }

    @Test
    fun testTheDispatcherHoldsTheKodamaAtMaibaraWhenItRunsLate() {
        // Nozomi 3 is timetabled to pass the Kodama at Himeji; fifteen
        // minutes late, the Kodama is passed one loop earlier, at Maibara.
        val report = cascade(kodamaHeldAtMaibara)
        val unplanned = report.overtakes.filter { !it.wasPlanned }
        assertEquals(
            listOf(
                OvertakeDecision(
                    stationID = "maibara",
                    heldTrainID = "kodama-701",
                    heldTier = DispatchPriorityTier.SHINKANSEN_LOCAL,
                    overtakingTrainID = "nozomi-3",
                    overtakingTier = DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS,
                    overtakingDepartureSeconds = 31560L,
                    overtakingArrivalAtNextSeconds = 33060L,
                    heldEarliestDepartureSeconds = 31620L,
                    heldExtraDelaySeconds = 240L,
                    overtakingSavedSeconds = 360L,
                    wasPlanned = false,
                ),
            ),
            unplanned,
        )
        assertFalse("no longer needed at Himeji", report.overtakes.any { it.stationID == "himeji" })
        assertEquals("the Nozomi keeps its time", 0L, report.outcome("nozomi-3")?.maximumDelaySeconds)
        assertEquals(1140L, report.outcome("kodama-701")?.maximumDelaySeconds)
        assertEquals(150L, report.outcome("kodama-701")?.turnaround?.absorbedSeconds)
        assertEquals(1, report.summary.unplannedOvertakeCount)
    }

    // endregion

    // region Part 1: Turnarounds (1:1 from MultiRegionDelayRecoveryTests.swift)

    private data class TurnaroundRow(
        val arrival: Long,
        val scheduled: Long,
        val minimum: Long,
        val absorbed: Long,
        val propagated: Long,
    )

    private val turnaroundRows = listOf(
        TurnaroundRow(0L, 900L, 720L, 0L, 0L),
        TurnaroundRow(120L, 900L, 720L, 120L, 0L),
        TurnaroundRow(180L, 900L, 720L, 180L, 0L),
        TurnaroundRow(600L, 900L, 720L, 180L, 420L),
        TurnaroundRow(-90L, 900L, 720L, 0L, 0L),
        TurnaroundRow(300L, 600L, 720L, 0L, 300L),
        TurnaroundRow(240L, 300L, 180L, 120L, 120L),
        TurnaroundRow(3600L, 1200L, 720L, 480L, 3120L),
    )

    @Test
    fun testTheTurnaroundTable() {
        for (row in turnaroundRows) {
            val recovery = Engine.computeTurnaroundRecovery(
                arrivalDelaySeconds = row.arrival,
                policy = TurnaroundPolicy(
                    scheduledTurnaroundSeconds = row.scheduled,
                    minTurnaroundSeconds = row.minimum,
                ),
            )
            assertEquals("${row.arrival} into ${row.scheduled}", row.absorbed, recovery.absorbedSeconds)
            assertEquals("${row.arrival} into ${row.scheduled}", row.propagated, recovery.propagatedReturnDelaySeconds)
            assertEquals(maxOf(0L, row.arrival), recovery.absorbedSeconds + recovery.propagatedReturnDelaySeconds)
            assertTrue(recovery.propagatedReturnDelaySeconds >= 0L)
            assertTrue(recovery.absorbedSeconds >= 0L)
        }
    }

    @Test
    fun testTheTurnaroundSwallowsAllSomeOrNoneOfTheDelay() {
        val policy = TurnaroundPolicy.shinkansenTerminal(scheduledTurnaroundSeconds = 1200L, returnTrainID = "kodama-702")
        assertEquals(480L, policy.slackSeconds)
        assertEquals(
            "all of it",
            TurnaroundRecovery(
                arrivalDelaySeconds = 300L,
                slackSeconds = 480L,
                absorbedSeconds = 300L,
                propagatedReturnDelaySeconds = 0L,
                returnTrainID = "kodama-702",
            ),
            Engine.computeTurnaroundRecovery(arrivalDelaySeconds = 300L, policy = policy),
        )
        assertEquals(
            "exactly the slack",
            0L,
            Engine.computeTurnaroundRecovery(arrivalDelaySeconds = 480L, policy = policy).propagatedReturnDelaySeconds,
        )
        assertEquals(
            "one second over",
            1L,
            Engine.computeTurnaroundRecovery(arrivalDelaySeconds = 481L, policy = policy).propagatedReturnDelaySeconds,
        )
        assertEquals(
            "none of it: no slack",
            TurnaroundRecovery(
                arrivalDelaySeconds = 900L,
                slackSeconds = 0L,
                absorbedSeconds = 0L,
                propagatedReturnDelaySeconds = 900L,
                returnTrainID = null,
            ),
            Engine.computeTurnaroundRecovery(
                arrivalDelaySeconds = 900L,
                policy = TurnaroundPolicy.metroTerminal(scheduledTurnaroundSeconds = 180L),
            ),
        )
    }

    // endregion

    // region Part 1: The five regions (1:1 from MultiRegionDelayRecoveryTests.swift)

    private data class CascadeRow(
        val train: String,
        val worst: Long,
        val terminal: Long,
        val recovery: String?,
    )

    private val cascadeRows = listOf(
        CascadeRow(train = "kodama-701", worst = 600L, terminal = 0L, recovery = "shin-kobe"),
        CascadeRow(train = "nozomi-1", worst = 390L, terminal = 30L, recovery = null),
        CascadeRow(train = "hikari-501", worst = 270L, terminal = 0L, recovery = "fukuyama"),
        CascadeRow(train = "nozomi-3", worst = 0L, terminal = 0L, recovery = null),
    )

    private val expectedSummaryA = DelayCascadeReport.Summary(
        maximumDelaySeconds = 600L,
        affectedTrainCount = 3,
        unrecoveredTrainCount = 1,
        totalTerminalDelaySeconds = 30L,
        totalAbsorbedSeconds = 30L,
        totalPropagatedReturnDelaySeconds = 0L,
        crossRegionSpilloverSeconds = 1935L,
        unplannedOvertakeCount = 0,
    )

    @Test
    fun testOneDelayFromTokyoToHakataThroughFourPortals() {
        val report = cascade(kodamaLateAtTokyo)
        assertEquals(listOf("kodama-701", "nozomi-1", "hikari-501", "nozomi-3"), report.trains.map { it.trainID })
        for (row in cascadeRows) {
            val outcome = checkNotNull(report.outcome(row.train))
            assertEquals(row.train, row.worst, outcome.maximumDelaySeconds)
            assertEquals(row.train, row.terminal, outcome.terminalDelaySeconds)
            assertEquals(row.train, row.recovery, outcome.recoveryStationID)
        }
        assertEquals(expectedSummaryA, report.summary)

        val kodama = checkNotNull(report.outcome("kodama-701"))
        assertEquals(
            listOf(600L, 510L, 270L, 180L, 90L, 0L, 0L, 0L, 0L, 0L, 0L),
            kodama.stations.map { it.delaySeconds },
        )
        assertEquals(32460L, kodama.recoveredAtSeconds)
        assertEquals(
            listOf(
                RegionID.JP_TOKYO,
                RegionID.JP_TOKYO,
                RegionID.JP_NAGOYA,
                RegionID.JP_NAGOYA,
                RegionID.JP_KANSAI,
                RegionID.JP_KANSAI,
                RegionID.JP_SANYO,
                RegionID.JP_SANYO,
                RegionID.JP_SANYO,
                RegionID.JP_SANYO,
                RegionID.FUKUOKA,
            ),
            kodama.stations.map { it.regionID },
        )

        val nozomi = checkNotNull(report.outcome("nozomi-1"))
        assertEquals("behind the Kodama into Atami", 120L, nozomi.stations[1].arrivalDelaySeconds)
        assertEquals("behind it into Hamamatsu, then past it", 390L, nozomi.stations[2].departureDelaySeconds)
        assertEquals(30L, nozomi.turnaround?.absorbedSeconds)
        assertEquals(0L, nozomi.turnaround?.propagatedReturnDelaySeconds)
        assertEquals("nozomi-2", nozomi.turnaround?.returnTrainID)
        assertEquals(34080L, report.outcome("hikari-501")?.recoveredAtSeconds)

        assertEquals(listOf("hamamatsu", "hamamatsu", "himeji"), report.overtakes.map { it.stationID })
        assertEquals(listOf("nozomi-1", "hikari-501", "nozomi-3"), report.overtakes.map { it.overtakingTrainID })
        assertEquals(listOf(90L, 180L, 0L), report.overtakes.map { it.heldExtraDelaySeconds })
        assertTrue(report.overtakes.all { it.wasPlanned })
    }

    @Test
    fun testPortalSnapshotsFollowTheCatalog() {
        val report = cascade(kodamaLateAtTokyo)
        val order = listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon")
        assertEquals("four trains through four portals", 16, report.portalSnapshots.size)
        assertEquals(order.flatMap { id -> List(4) { id } }, report.portalSnapshots.map { it.portalID })
        for (snapshot in report.portalSnapshots) {
            val portal = checkNotNull(BorderPortalCatalog.portal(id = snapshot.portalID))
            assertTrue(snapshot.portalID, portal.connects(snapshot.fromRegion, snapshot.toRegion))
            assertEquals(snapshot.crossingTimeSeconds - snapshot.scheduledCrossingTimeSeconds, snapshot.delaySeconds)
            assertTrue(snapshot.delaySeconds >= 0L)
        }
        for (portalID in order) {
            val times = report.portalSnapshots.filter { it.portalID == portalID }.map { it.crossingTimeSeconds }
            assertEquals(portalID, times.sorted(), times)
        }
        val east = report.portalSnapshots.filter { it.portalID == "portal-tokaido-east" }
        assertEquals(listOf("kodama-701", "nozomi-1", "hikari-501", "nozomi-3"), east.map { it.trainID })
        assertEquals(listOf(480L, 270L, 150L, 0L), east.map { it.delaySeconds })
        assertEquals(RegionID.JP_TOKYO, east.firstOrNull()?.fromRegion)
        assertEquals(RegionID.JP_NAGOYA, east.firstOrNull()?.toRegion)
        assertEquals(
            listOf(45L, 0L, 0L, 0L),
            report.portalSnapshots.filter { it.portalID == "portal-kanmon" }.map { it.delaySeconds },
        )
        assertEquals(report.summary.crossRegionSpilloverSeconds, report.portalSnapshots.sumOf { it.delaySeconds })
    }

    // endregion

    // region Part 1: No delay, determinism, order independence (1:1 from MultiRegionDelayRecoveryTests.swift)

    @Test
    fun testNoDelayGivesNoDelay() {
        val report = cascade(emptyList())
        assertEquals(
            DelayCascadeReport.Summary(
                maximumDelaySeconds = 0L,
                affectedTrainCount = 0,
                unrecoveredTrainCount = 0,
                totalTerminalDelaySeconds = 0L,
                totalAbsorbedSeconds = 0L,
                totalPropagatedReturnDelaySeconds = 0L,
                crossRegionSpilloverSeconds = 0L,
                unplannedOvertakeCount = 0,
            ),
            report.summary,
        )
        for (outcome in report.trains) {
            assertTrue(
                outcome.trainID,
                outcome.stations.all { it.arrivalDelaySeconds == 0L && it.departureDelaySeconds == 0L },
            )
            assertNull(outcome.recoveryStationID)
            assertFalse(outcome.wasDelayed)
        }
        assertEquals("only the planned ones", listOf("hamamatsu", "hamamatsu", "himeji"), report.overtakes.map { it.stationID })
        assertTrue(report.overtakes.all { it.wasPlanned && it.heldExtraDelaySeconds == 0L })
        assertNull(Engine.validateInputs(stations = stations(), trains = trains(), initialDelays = emptyList()))
    }

    @Test
    fun testTheSameInputsGiveTheSameReportInAnyOrder() {
        val delays = kodamaLateAtTokyo + DelayInjection(trainID = "nozomi-1", stationID = "nagoya", extraSeconds = 300L)
        val allTrains = trains()
        val first = cascade(delays)
        assertEquals("twice", first, cascade(delays))
        assertEquals("trains and delays reversed", first, cascade(delays.reversed(), corridorTrains = allTrains.reversed()))
        assertEquals(
            "shuffled",
            first,
            cascade(delays, corridorTrains = listOf(allTrains[2], allTrains[0], allTrains[3], allTrains[1])),
        )
        assertEquals(630L, first.summary.maximumDelaySeconds)
        assertEquals(150L, first.summary.totalPropagatedReturnDelaySeconds)
    }

    // endregion

    // region Part 1: Refused inputs (1:1 from MultiRegionDelayRecoveryTests.swift)

    private fun refusal(
        corridorStations: List<CorridorDispatchStation> = stations(),
        corridorTrains: List<ScheduledTrainLeg> = trains(),
        delays: List<DelayInjection> = emptyList(),
        headway: Long = 180L,
        clearance: Long = 60L,
    ): DelayDispatchInputError? {
        val found = Engine.validateInputs(
            stations = corridorStations,
            trains = corridorTrains,
            initialDelays = delays,
            minHeadwaySeconds = headway,
            overtakeClearanceSeconds = clearance,
        )
        try {
            Engine.simulateCorridorCascade(
                stations = corridorStations,
                trains = corridorTrains,
                initialDelays = delays,
                minHeadwaySeconds = headway,
                overtakeClearanceSeconds = clearance,
            )
            fail("Expected DelayDispatchInputError ($found)")
        } catch (error: DelayDispatchInputError) {
            assertEquals("the run throws what validation finds", found, error)
        }
        return found
    }

    @Test
    fun testBadSettingsAndStationsAreRefused() {
        assertEquals(DelayDispatchInputError.HeadwayOutOfRange(0L), refusal(headway = 0L))
        assertEquals(DelayDispatchInputError.HeadwayOutOfRange(-180L), refusal(headway = -180L))
        assertEquals(DelayDispatchInputError.HeadwayOutOfRange(3601L), refusal(headway = 3601L))
        assertEquals(DelayDispatchInputError.ClearanceOutOfRange(-1L), refusal(clearance = -1L))
        assertEquals(DelayDispatchInputError.CorridorTooShort, refusal(corridorStations = listOf(stations()[0])))
        assertEquals(
            DelayDispatchInputError.DuplicateStationID("tokyo"),
            refusal(corridorStations = stations() + stations()[0]),
        )

        var badStations = stations().toMutableList()
        badStations[2] = badStations[2].copy(passingCapability = StationPassingCapability.SideSiding(passingTracks = 0))
        assertEquals(DelayDispatchInputError.StationOutOfShape(stationID = "hamamatsu"), refusal(corridorStations = badStations))

        badStations = stations().toMutableList()
        badStations[3] = badStations[3].copy(minimumDwellSeconds = -1L)
        assertEquals(DelayDispatchInputError.StationOutOfShape(stationID = "nagoya"), refusal(corridorStations = badStations))

        badStations = stations().toMutableList()
        badStations[1] = badStations[1].copy(portalToNextID = null)
        assertEquals(DelayDispatchInputError.RegionChangeWithoutPortal(stationID = "atami"), refusal(corridorStations = badStations))

        badStations[1] = badStations[1].copy(portalToNextID = "portal-nowhere")
        assertEquals(
            DelayDispatchInputError.UnknownPortal(stationID = "atami", portalID = "portal-nowhere"),
            refusal(corridorStations = badStations),
        )

        badStations[1] = badStations[1].copy(portalToNextID = "portal-kanmon")
        assertEquals(
            DelayDispatchInputError.PortalDoesNotJoin(stationID = "atami", portalID = "portal-kanmon"),
            refusal(corridorStations = badStations),
        )

        badStations = stations().toMutableList()
        badStations[0] = badStations[0].copy(portalToNextID = "portal-tokaido-east")
        assertEquals(
            "Tokyo to Atami stays in one region",
            DelayDispatchInputError.PortalDoesNotJoin(stationID = "tokyo", portalID = "portal-tokaido-east"),
            refusal(corridorStations = badStations),
        )

        badStations = stations().toMutableList()
        badStations[10] = badStations[10].copy(portalToNextID = "portal-kanmon")
        assertEquals(DelayDispatchInputError.PortalPastLastStation(stationID = "hakata"), refusal(corridorStations = badStations))
    }

    @Test
    fun testBadTrainsAndDelaysAreRefused() {
        assertEquals(
            DelayDispatchInputError.DuplicateTrainID("kodama-701"),
            refusal(corridorTrains = trains() + trains()[0]),
        )

        var badTrains = trains().toMutableList()
        badTrains[0] = badTrains[0].copy(calls = listOf(badTrains[0].calls[0]))
        assertEquals(DelayDispatchInputError.TrainOutOfShape(trainID = "kodama-701"), refusal(corridorTrains = badTrains))

        badTrains = trains().toMutableList()
        badTrains[0] = badTrains[0].copy(
            calls = badTrains[0].calls.mapIndexed { idx, call -> if (idx == 1) call.copy(stationID = "kyoto") else call },
        )
        assertEquals(
            DelayDispatchInputError.UnknownStation(trainID = "kodama-701", stationID = "kyoto"),
            refusal(corridorTrains = badTrains),
        )

        badTrains = trains().toMutableList()
        badTrains[0] = badTrains[0].copy(calls = badTrains[0].calls.filterIndexed { idx, _ -> idx != 1 })
        assertEquals(
            DelayDispatchInputError.CallsNotInCorridorOrder(trainID = "kodama-701"),
            refusal(corridorTrains = badTrains),
        )

        badTrains = trains().toMutableList()
        badTrains[0] = badTrains[0].copy(
            calls = badTrains[0].calls.mapIndexed { idx, call -> if (idx == 1) call.copy(departureSeconds = 24200L) else call },
        )
        assertEquals(
            DelayDispatchInputError.TimesOutOfOrder(trainID = "kodama-701", stationID = "atami"),
            refusal(corridorTrains = badTrains),
        )

        badTrains = trains().toMutableList()
        badTrains[1] = badTrains[1].copy(
            calls = badTrains[1].calls.mapIndexed { idx, call -> if (idx == 1) call.copy(departureSeconds = 24960L) else call },
        )
        assertEquals(
            "a pass with a stop's times",
            DelayDispatchInputError.TimesOutOfOrder(trainID = "nozomi-1", stationID = "atami"),
            refusal(corridorTrains = badTrains),
        )

        badTrains = trains().toMutableList()
        badTrains[0] = badTrains[0].copy(
            calls = badTrains[0].calls.mapIndexed { idx, call -> if (idx == 0) call.copy(recoveryAllowanceSeconds = 2700L) else call },
        )
        assertEquals(
            "recovery time as long as the run",
            DelayDispatchInputError.TimesOutOfOrder(trainID = "kodama-701", stationID = "tokyo"),
            refusal(corridorTrains = badTrains),
        )

        badTrains = trains().toMutableList()
        badTrains[0] = badTrains[0].copy(
            turnaround = TurnaroundPolicy(scheduledTurnaroundSeconds = 600L, minTurnaroundSeconds = 720L),
        )
        assertEquals(
            "a turnaround shorter than its minimum",
            DelayDispatchInputError.TrainOutOfShape(trainID = "kodama-701"),
            refusal(corridorTrains = badTrains),
        )

        assertEquals(
            DelayDispatchInputError.UnknownInjectionTrain(trainID = "sakura-541"),
            refusal(delays = listOf(DelayInjection(trainID = "sakura-541", stationID = "tokyo", extraSeconds = 60L))),
        )
        assertEquals(
            DelayDispatchInputError.InjectionOffRoute(trainID = "kodama-701", stationID = "hakata"),
            refusal(delays = listOf(DelayInjection(trainID = "kodama-701", stationID = "hakata", extraSeconds = 60L))),
        )
        assertEquals(
            DelayDispatchInputError.InjectionOutOfRange(trainID = "kodama-701", stationID = "tokyo"),
            refusal(delays = listOf(DelayInjection(trainID = "kodama-701", stationID = "tokyo", extraSeconds = 0L))),
        )
        assertEquals(
            DelayDispatchInputError.InjectionOutOfRange(trainID = "kodama-701", stationID = "tokyo"),
            refusal(delays = listOf(DelayInjection(trainID = "kodama-701", stationID = "tokyo", extraSeconds = 86401L))),
        )
        assertEquals(
            DelayDispatchInputError.DuplicateInjection(trainID = "kodama-701", stationID = "tokyo"),
            refusal(delays = kodamaLateAtTokyo + kodamaLateAtTokyo),
        )
    }

    @Test
    fun testATimetableThatCannotRunOnTimeIsRefused() {
        // Without Hamamatsu's loop Nozomi 1 cannot pass the Kodama there as
        // timetabled: it follows it, and passes it at Maibara instead,
        // holding it there.
        val badStations = stations().toMutableList()
        badStations[2] = badStations[2].copy(passingCapability = StationPassingCapability.None)
        assertEquals(
            DelayDispatchInputError.TimetableNotRunnable(trainID = "kodama-701", stationID = "maibara"),
            refusal(corridorStations = badStations),
        )
        assertEquals(
            DelayDispatchInputError.TimetableNotRunnable(trainID = "kodama-701", stationID = "hamamatsu"),
            refusal(headway = 600L),
        )
    }

    // endregion

    // region Part 1: Codable / JSON round-trip (1:1 from MultiRegionDelayRecoveryTests.swift)

    private fun <T> roundTrip(value: T, encode: (T) -> String, decode: (String) -> T) {
        val data = encode(value)
        val decoded = decode(data)
        assertEquals(value, decoded)
        assertEquals("the same bytes again", data, encode(decoded))
    }

    @Test
    fun testEverythingReadsBackWhatItWrote() {
        roundTrip(stations(), Codec::encodeStations, Codec::decodeStations)
        roundTrip(trains(), Codec::encodeTrains, Codec::decodeTrains)
        roundTrip(kodamaHeldAtShinKobe, Codec::encodeDelays, Codec::decodeDelays)
        roundTrip(DispatchPriorityTier.entries, Codec::encodePriorityTiers, Codec::decodePriorityTiers)
        roundTrip(cascade(kodamaLateAtTokyo), Codec::encodeReport, Codec::decodeReport)
        roundTrip(cascade(kodamaHeldAtShinKobe), Codec::encodeReport, Codec::decodeReport)
        roundTrip(
            Engine.computeTurnaroundRecovery(
                arrivalDelaySeconds = 600L,
                policy = TurnaroundPolicy.shinkansenTerminal(scheduledTurnaroundSeconds = 900L),
            ),
            Codec::encodeTurnaroundRecovery,
            Codec::decodeTurnaroundRecovery,
        )
    }

    @Test
    fun testAPassingLoopIsCodedByItsKind() {
        assertEquals("""{"kind":"none"}""", Codec.encodePassingCapability(StationPassingCapability.None))
        assertEquals(
            """{"kind":"sideSiding","passingTracks":2}""",
            Codec.encodePassingCapability(StationPassingCapability.SideSiding(passingTracks = 2)),
        )
        assertEquals(
            """"shinkansenSuperExpress"""",
            Codec.encodePriorityTier(DispatchPriorityTier.SHINKANSEN_SUPER_EXPRESS),
        )
        for (bad in listOf(
            """{"kind":"sideSiding","passingTracks":0}""",
            """{"kind":"sideSiding","passingTracks":17}""",
            """{"kind":"sideSiding"}""",
            """{"kind":"loop"}""",
        )) {
            try {
                Codec.decodePassingCapability(bad)
                fail("Should reject invalid passing capability JSON: $bad")
            } catch (_: IllegalArgumentException) {
                // expected
            }
        }
        try {
            Codec.decodePriorityTier(""""bullet"""")
            fail("Should reject unknown priority tier")
        } catch (_: IllegalArgumentException) {
            // expected
        }
    }

    // endregion

    // region Part 2: Python delay_recovery_audit.py boundary cases & 180-scenario grid lock

    @Test
    fun testPythonAuditTwentyBoundaryCasesAnd180ScenarioGridDigestMatch() {
        val corridorStations = stations()
        val corridorTrains = trains()

        // Case 17 of delay_recovery_audit.py: no recovery time and no stop to shorten -> still late at Hakata.
        val stiffStations = corridorStations.map { it.copy(minimumDwellSeconds = 3600L) }
        val stiffKodama = corridorTrains[0].copy(
            calls = corridorTrains[0].calls.map { it.copy(recoveryAllowanceSeconds = 0L) },
        )
        val stuck = Engine.simulateCorridorCascade(
            stations = stiffStations,
            trains = listOf(stiffKodama),
            initialDelays = kodamaLateAtTokyo,
            minHeadwaySeconds = 180L,
            overtakeClearanceSeconds = 60L,
        )
        assertEquals(600L, stuck.trains[0].terminalDelaySeconds)
        assertNull(stuck.trains[0].recoveryStationID)

        // Full 180-scenario invariant sweep from delay_recovery_audit.py --selftest:
        // 2 trains x 10 non-terminal stations x 9 delay magnitudes.
        val nonTerminalStations = corridorStations.dropLast(1).map { it.id }
        val loopIDs = corridorStations.filter { it.passingCapability.allowsOvertake }.map { it.id }.toSet()
        val lines = ArrayList<String>(180)
        for (trainID in listOf("kodama-701", "nozomi-1")) {
            for (stationID in nonTerminalStations) {
                for (delay in listOf(0L, 1L, 59L, 60L, 179L, 180L, 600L, 1800L, 7200L)) {
                    val delays = if (delay > 0L) listOf(DelayInjection(trainID, stationID, delay)) else emptyList()
                    val first = cascade(delays, corridorStations, corridorTrains)
                    val second = cascade(delays, corridorStations, corridorTrains)
                    val reversed = cascade(delays.reversed(), corridorStations, corridorTrains.reversed())
                    assertEquals("$trainID@$stationID+$delay deterministic", first, second)
                    assertEquals("$trainID@$stationID+$delay order-independent", first, reversed)
                    assertTrue(
                        "$trainID@$stationID+$delay overtakes only at loops",
                        first.overtakes.all { it.stationID in loopIDs },
                    )
                    for (outcome in first.trains) {
                        for (record in outcome.stations) {
                            assertTrue(record.arrivalDelaySeconds >= 0L)
                            assertTrue(record.departureDelaySeconds >= 0L)
                        }
                        outcome.turnaround?.let { t ->
                            assertTrue(t.absorbedSeconds >= 0L)
                            assertTrue(t.propagatedReturnDelaySeconds >= 0L)
                        }
                    }
                    for (snap in first.portalSnapshots) {
                        assertTrue(snap.delaySeconds >= 0L)
                    }
                    if (delay == 0L) {
                        assertEquals(0L, first.summary.totalTerminalDelaySeconds)
                    }

                    val s = first.summary
                    val tPart = first.trains.joinToString(";") { o ->
                        "${o.trainID}:${o.maximumDelaySeconds}:${o.terminalDelaySeconds}:${o.recoveryStationID ?: "-"}:${o.recoveredAtSeconds ?: "-"}"
                    }
                    val oPart = first.overtakes.joinToString(";") { o ->
                        "${o.stationID}:${o.heldTrainID}>${o.overtakingTrainID}@${o.overtakingDepartureSeconds}/${o.overtakingArrivalAtNextSeconds}/${o.heldEarliestDepartureSeconds}/${o.heldExtraDelaySeconds}/${o.overtakingSavedSeconds}/${if (o.wasPlanned) "P" else "U"}"
                    }
                    val pPart = first.portalSnapshots.joinToString(";") { p ->
                        "${p.portalID}:${p.trainID}@${p.crossingTimeSeconds}+${p.delaySeconds}"
                    }
                    val sPart = "${s.maximumDelaySeconds},${s.affectedTrainCount},${s.unrecoveredTrainCount}," +
                        "${s.totalTerminalDelaySeconds},${s.totalAbsorbedSeconds},${s.totalPropagatedReturnDelaySeconds}," +
                        "${s.crossRegionSpilloverSeconds},${s.unplannedOvertakeCount}"
                    lines.add("$trainID@$stationID+$delay|$sPart|$tPart|$oPart|$pPart")
                }
            }
        }
        assertEquals(180, lines.size)
        assertEquals(
            "180-scenario grid must match tools/japan-corridor/delay_recovery_audit.py line for line",
            PYTHON_AUDIT_180_GRID_DIGEST,
            fnv1a64(lines.joinToString("\n")),
        )
    }

    // endregion

    // region Part 3: GameCore support types & section headway override edge cases

    @Test
    fun testGameTimeGeoAnchorAndBorderPortalEquivalentsMatchGameCore() {
        // DelayDispatchGameTime floor division & overflow bounds
        assertEquals(0L, GameTime.ZERO.seconds)
        assertEquals(60L, GameTime.SECONDS_PER_MINUTE)
        assertEquals(3600L, GameTime.SECONDS_PER_HOUR)
        assertEquals(86400L, GameTime.SECONDS_PER_DAY)
        assertEquals(GameTime(3600L), GameTime.fromMinutes(60L))
        assertEquals(-1L, GameTime(-1L).minute)
        assertEquals(59L, GameTime(-1L).secondOfMinute)
        assertFalse(GameTime(-1L).isWholeMinute)
        assertEquals(-1L, GameTime(-60L).minute)
        assertEquals(0L, GameTime(-60L).secondOfMinute)
        assertTrue(GameTime(-60L).isWholeMinute)
        assertTrue(GameTime(10L) < GameTime(20L))
        try {
            GameTime.fromMinutes(Long.MAX_VALUE / 60L + 1L)
            fail("Expected overflow guard in fromMinutes")
        } catch (_: IllegalArgumentException) {
            // expected
        }

        // DelayDispatchGeoAnchor range guards
        assertNotNull(DelayDispatchGeoAnchor.create(900_000_000L, -1_800_000_000L))
        assertNotNull(DelayDispatchGeoAnchor.create(-900_000_000L, 1_799_999_999L))
        assertNull(DelayDispatchGeoAnchor.create(900_000_001L, 0L))
        assertNull(DelayDispatchGeoAnchor.create(0L, 1_800_000_000L))

        // DelayDispatchBorderPortalSpec & catalog queries
        val kanmon = checkNotNull(BorderPortalCatalog.portal("portal-kanmon"))
        assertTrue(kanmon.connects(RegionID.FUKUOKA, RegionID.JP_SANYO))
        assertTrue(kanmon.connects(RegionID.JP_SANYO, RegionID.FUKUOKA))
        assertFalse(kanmon.connects(RegionID.JP_TOKYO, RegionID.JP_SANYO))
        assertEquals(RegionID.JP_SANYO, kanmon.regionAcross(RegionID.FUKUOKA))
        assertEquals(RegionID.FUKUOKA, kanmon.regionAcross(RegionID.JP_SANYO))
        assertNull(kanmon.regionAcross(RegionID.JP_TOKYO))
        assertEquals(29, kanmon.headingLeaving(RegionID.FUKUOKA))
        assertEquals(209, kanmon.headingLeaving(RegionID.JP_SANYO))
        assertNull(kanmon.headingLeaving(RegionID.JP_TOKYO))
        assertEquals(listOf("portal-sanyo-kansai", "portal-tokaido-central", "portal-hokuriku-south"), BorderPortalCatalog.portalsTouching(RegionID.JP_KANSAI).map { it.id })
        assertEquals(listOf("portal-tokaido-east"), BorderPortalCatalog.portalsBetween(RegionID.JP_TOKYO, RegionID.JP_NAGOYA).map { it.id })
        assertEquals(
            listOf(RegionID.JP_NAGOYA, RegionID.JP_SANYO, RegionID.JP_HOKURIKU),
            BorderPortalCatalog.neighboursOf(RegionID.JP_KANSAI),
        )

        val anchor = checkNotNull(DelayDispatchGeoAnchor.create(350_000_000L, 1_350_000_000L))
        assertNull(DelayDispatchBorderPortalSpec.create("", RegionID.JP_TOKYO, RegionID.JP_NAGOYA, anchor, 90, listOf("s"), null, 285L))
        assertNull(DelayDispatchBorderPortalSpec.create("p", RegionID.JP_TOKYO, RegionID.JP_TOKYO, anchor, 90, listOf("s"), null, 285L))
        assertNull(DelayDispatchBorderPortalSpec.create("p", RegionID.JP_TOKYO, RegionID.JP_NAGOYA, anchor, 360, listOf("s"), null, 285L))
        assertNull(DelayDispatchBorderPortalSpec.create("p", RegionID.JP_TOKYO, RegionID.JP_NAGOYA, anchor, 90, emptyList(), null, 285L))
        assertNull(DelayDispatchBorderPortalSpec.create("p", RegionID.JP_TOKYO, RegionID.JP_NAGOYA, anchor, 90, listOf("s", "s"), null, 285L))
        assertNull(DelayDispatchBorderPortalSpec.create("p", RegionID.JP_TOKYO, RegionID.JP_NAGOYA, anchor, 90, listOf("s"), "", 285L))
        assertNull(DelayDispatchBorderPortalSpec.create("p", RegionID.JP_TOKYO, RegionID.JP_NAGOYA, anchor, 90, listOf("s"), null, 0L))
        assertNull(DelayDispatchBorderPortalSpec.create("p", RegionID.JP_TOKYO, RegionID.JP_NAGOYA, anchor, 90, listOf("s"), null, 2001L))

        // Section-specific headway override longer than line headway
        val tighterTokyoStations = stations().mapIndexed { idx, st ->
            if (idx == 0) st.copy(sectionHeadwaySeconds = 600L) else st
        }
        assertEquals(
            DelayDispatchInputError.TimetableNotRunnable(trainID = "kodama-701", stationID = "hamamatsu"),
            Engine.validateInputs(
                stations = tighterTokyoStations,
                trains = trains(),
                initialDelays = emptyList(),
            ),
        )
        val tighterOkayamaStations = stations().mapIndexed { idx, st ->
            if (idx == 7) st.copy(sectionHeadwaySeconds = 400L) else st
        }
        assertEquals(
            DelayDispatchInputError.TimetableNotRunnable(trainID = "hikari-501", stationID = "okayama"),
            Engine.validateInputs(
                stations = tighterOkayamaStations,
                trains = trains(),
                initialDelays = emptyList(),
            ),
        )
    }

    // endregion

    // region Part 4: Cross-platform zero-drift, zero-float audit, and Swift FNV-1a source hash locks

    private val specSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/World/MultiRegionDelayDispatchSpec.swift").readText()
    }
    private val engineSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/World/MultiRegionDelayRecoveryEngine.swift").readText()
    }
    private val testsSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Tests/GameCoreTests/MultiRegionDelayRecoveryTests.swift").readText()
    }
    private val contractsSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/World/MultiRegionContracts.swift").readText()
    }
    private val gameClockSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Time/GameClock.swift").readText()
    }
    private val geoAnchorSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/World/GeoAnchor.swift").readText()
    }
    private val runningCurveSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/LimitedRunningCurve.swift").readText()
    }
    private val pythonAudit: String by lazy {
        StringsAndWiringTestSources.repositoryFile("tools/japan-corridor/delay_recovery_audit.py").readText()
    }

    @Test
    fun testEverySwiftTestIsPortedByExactName() {
        val swiftTests = Regex("""func (test\w+)\(\)""")
            .findAll(stripCommentsKeepNewlines(testsSwift))
            .map { it.groupValues[1] }
            .toSet()
        assertEquals(20, swiftTests.size)
        val here = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()
        assertEquals("Missing ported iOS tests", emptySet<String>(), swiftTests - here)
    }

    @Test
    fun testSwiftEnumsConstantsStructsErrorsAndPortalsMatchSource() {
        val specCode = stripCommentsKeepNewlines(specSwift)
        val engineCode = stripCommentsKeepNewlines(engineSwift)
        val contractsCode = stripCommentsKeepNewlines(contractsSwift)

        // 1. DispatchPriorityTier 7 cases, order, raw values, ranks 1..7
        val tierBlock = Regex("""(?ms)^public enum DispatchPriorityTier: String[^{]*\{(.*?)^}""").find(specCode)!!.groupValues[1]
        val swiftTiers = Regex("""(?m)^ {4}case (\w+)$""").findAll(tierBlock).map { it.groupValues[1] }.toList()
        assertEquals(swiftTiers, DispatchPriorityTier.entries.map { it.rawValue })
        for ((idx, tier) in DispatchPriorityTier.entries.withIndex()) {
            assertTrue("rank for ${tier.rawValue}", Regex("""case \.${tier.rawValue}: ${idx + 1}\b""").containsMatchIn(tierBlock))
        }

        // Python audit TIERS & DEFAULTS match Kotlin
        val pyTiersBlock = Regex("""(?ms)^TIERS = \[(.*?)^]""").find(pythonAudit)!!.groupValues[1]
        val pyTiers = Regex(""""(\w+)"""").findAll(pyTiersBlock).map { it.groupValues[1] }.toList()
        assertEquals(pyTiers, DispatchPriorityTier.entries.map { it.rawValue })

        // 2. DelayDispatchDefaults all 8 constants
        val defaultsMap = mapOf(
            "shinkansenStandardHeadwaySeconds" to DelayDispatchDefaults.SHINKANSEN_STANDARD_HEADWAY_SECONDS,
            "shinkansenPeakHeadwaySeconds" to DelayDispatchDefaults.SHINKANSEN_PEAK_HEADWAY_SECONDS,
            "metropolitanTrunkHeadwaySeconds" to DelayDispatchDefaults.METROPOLITAN_TRUNK_HEADWAY_SECONDS,
            "overtakeClearanceSeconds" to DelayDispatchDefaults.OVERTAKE_CLEARANCE_SECONDS,
            "shinkansenMinimumTurnaroundSeconds" to DelayDispatchDefaults.SHINKANSEN_MINIMUM_TURNAROUND_SECONDS,
            "metroMinimumTurnaroundSeconds" to DelayDispatchDefaults.METRO_MINIMUM_TURNAROUND_SECONDS,
        )
        for ((name, value) in defaultsMap) {
            assertTrue(name, Regex("""public static let $name: Int64 = $value\b""").containsMatchIn(specCode))
            assertTrue("py $name", Regex(""""$name": $value\b""").containsMatchIn(pythonAudit))
        }
        assertTrue(Regex("""public static let maximumIntervalSeconds: Int64 = GameTime\.secondsPerHour\b""").containsMatchIn(specCode))
        assertTrue(Regex("""public static let maximumTimetableSeconds: Int64 = 7 \* GameTime\.secondsPerDay\b""").containsMatchIn(specCode))
        assertTrue(Regex("""public static let maximumPassingTracks = ${StationPassingCapability.MAXIMUM_PASSING_TRACKS}\b""").containsMatchIn(specCode))

        // 3. GameTime, GeoAnchor, LimitedRunningCurve constants
        assertTrue(Regex("""public static let secondsPerMinute: Int64 = ${GameTime.SECONDS_PER_MINUTE}\b""").containsMatchIn(gameClockSwift))
        assertTrue(Regex("""public static let maximumLatitude: Int64 = 900_000_000\b""").containsMatchIn(geoAnchorSwift))
        assertTrue(Regex("""public static let longitudeLimit: Int64 = 1_800_000_000\b""").containsMatchIn(geoAnchorSwift))
        assertTrue(Regex("""public static let maximumSpeed: Int64 = ${DelayDispatchBorderPortalSpec.MAXIMUM_HANDOVER_SPEED_KMH}\b""").containsMatchIn(runningCurveSwift))

        // 4. RegionID & BorderPortalCatalog.japan vs MultiRegionContracts.swift
        val regionBlock = Regex("""(?ms)^public enum RegionID: String[^{]*\{(.*?)^}""").find(contractsCode)!!.groupValues[1]
        val swiftRegions = Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""").findAll(regionBlock)
            .map { it.groupValues[1] to it.groupValues[2].ifEmpty { it.groupValues[1] } }
            .toList()
        assertEquals(swiftRegions.map { it.second }, RegionID.entries.map { it.rawValue })
        val regionBySwiftCase = swiftRegions.associate { (caseName, raw) -> caseName to checkNotNull(RegionID.fromRawValue(raw)) }

        val portalRegex = Regex(
            """(?s)portal\("([^"]+)", \.(\w+), \.(\w+), ([\d_]+), ([\d_]+), heading: (\d+),\s*\[([^\]]*)], tunnel: (nil|"[^"]+"), kmh: (\d+)\)""",
        )
        val swiftPortals = portalRegex.findAll(contractsCode).map { m ->
            val (id, fromCase, toCase, lat, lon, heading, sysRaw, tunnelRaw, kmh) = m.destructured
            val pos = checkNotNull(DelayDispatchGeoAnchor.create(lat.replace("_", "").toLong(), lon.replace("_", "").toLong()))
            val systems = Regex(""""([^"]+)"""").findAll(sysRaw).map { it.groupValues[1] }.toList()
            val tunnel = if (tunnelRaw == "nil") null else tunnelRaw.removeSurrounding("\"")
            checkNotNull(
                DelayDispatchBorderPortalSpec.create(
                    id = id,
                    fromRegion = regionBySwiftCase.getValue(fromCase),
                    toRegion = regionBySwiftCase.getValue(toCase),
                    position = pos,
                    headingDegrees = heading.toInt(),
                    systemIDs = systems,
                    tunnelSectionID = tunnel,
                    handoverSpeedLimitKmh = kmh.toLong(),
                ),
            )
        }.toList()
        assertEquals(5, swiftPortals.size)
        assertEquals(swiftPortals, BorderPortalCatalog.japan)

        // 5. DelayDispatchInputError all 19 cases in exact order
        val errBlock = Regex("""(?ms)^public enum DelayDispatchInputError:[^{]*\{(.*?)^}""").find(specCode)!!.groupValues[1]
        val swiftErrors = Regex("""(?m)^ {4}case (\w+)""").findAll(errBlock).map { it.groupValues[1] }.toList()
        assertEquals(19, swiftErrors.size)
        val kotlinErrors = DelayDispatchInputError::class.java.declaredClasses
            .filter { DelayDispatchInputError::class.java.isAssignableFrom(it) }
            .map { it.simpleName.replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(swiftErrors.toSet(), kotlinErrors)

        // 6. Struct stored fields in exact Swift order
        fun kotlinFields(clazz: Class<*>): List<String> = clazz.declaredFields
            .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
            .map { it.name }

        val topLevelStructs = listOf(
            CorridorDispatchStation::class.java,
            TurnaroundPolicy::class.java,
            ScheduledTrainLeg::class.java,
            DelayInjection::class.java,
            DispatchTrainState::class.java,
            SectionClearance::class.java,
            OvertakeDecision::class.java,
            TurnaroundRecovery::class.java,
            PortalDelaySnapshot::class.java,
            DelayCascadeReport::class.java,
        )
        for (clazz in topLevelStructs) {
            val block = Regex("""(?ms)^public struct ${clazz.simpleName}:[^{]*\{(.*?)^}""").find(specCode)!!.groupValues[1]
            val swiftFields = Regex("""(?m)^ {4}public var (\w+): [^{\n]+$""").findAll(block).map { it.groupValues[1] }.toList()
            assertEquals(clazz.simpleName, swiftFields, kotlinFields(clazz))
        }
        val nestedStructs = listOf(
            Triple(ScheduledTrainLeg::class.java, "Call", ScheduledTrainLeg.Call::class.java),
            Triple(DelayCascadeReport::class.java, "StationRecord", DelayCascadeReport.StationRecord::class.java),
            Triple(DelayCascadeReport::class.java, "TrainOutcome", DelayCascadeReport.TrainOutcome::class.java),
            Triple(DelayCascadeReport::class.java, "Summary", DelayCascadeReport.Summary::class.java),
        )
        for ((parent, nestedName, clazz) in nestedStructs) {
            val parentBlock = Regex("""(?ms)^public struct ${parent.simpleName}:[^{]*\{(.*?)^}""").find(specCode)!!.groupValues[1]
            val nestedBlock = Regex("""(?ms)^ {4}public struct $nestedName:[^{]*\{(.*?)^ {4}}""").find(parentBlock)!!.groupValues[1]
            val swiftFields = Regex("""(?m)^ {8}public var (\w+): [^{\n]+$""").findAll(nestedBlock).map { it.groupValues[1] }.toList()
            assertEquals("${parent.simpleName}.$nestedName", swiftFields, kotlinFields(clazz))
        }

        // 7. Public Engine API functions match Swift
        val swiftEngineFuncs = Regex("""(?m)^ {4}public static func (\w+)\(""").findAll(engineCode).map { it.groupValues[1] }.toSet()
        assertEquals(
            setOf("computeTurnaroundRecovery", "evaluateOvertake", "validateInputs", "simulateCorridorCascade"),
            swiftEngineFuncs,
        )
        val kotlinEngineFuncs = Engine::class.java.declaredMethods
            .filter { Modifier.isPublic(it.modifiers) && "$" !in it.name && !it.name.endsWith("\$default") }
            .map { it.name.substringBefore("-") }
            .toSet()
        assertTrue("Missing engine functions: ${swiftEngineFuncs - kotlinEngineFuncs}", kotlinEngineFuncs.containsAll(swiftEngineFuncs))
    }

    @Test
    fun testKotlinSourcesAreZeroFloatAndZeroImportPureKotlin() {
        for (fileName in listOf("MultiRegionDelayDispatchSpec.kt", "MultiRegionDelayRecoveryEngine.kt")) {
            val source = StringsAndWiringTestSources.source(fileName)
            val violations = findFloatOrPlatformViolations(source)
            assertEquals("$fileName must be zero-float, zero-import pure Kotlin", emptyList<String>(), violations)
        }
        // Self-test: verify planted float / decimal / import violations are caught.
        assertTrue(findFloatOrPlatformViolations("val x: Double = 1").isNotEmpty())
        assertTrue(findFloatOrPlatformViolations("val x: Float = 1").isNotEmpty())
        assertTrue(findFloatOrPlatformViolations("val x = 1.5").isNotEmpty())
        assertTrue(findFloatOrPlatformViolations("import java.util.Date\nval x = 1").isNotEmpty())
        assertTrue(findFloatOrPlatformViolations("val x = org.json.JSONObject()").isNotEmpty())
        assertTrue(findFloatOrPlatformViolations("// Double 1.5 import java.util.Date\nval x = 1L").isEmpty())
    }

    @Test
    fun testSwiftOriginalFilesFnv1aHashLocksMatch() {
        assertEquals(
            "Sources/GameCore/World/MultiRegionDelayDispatchSpec.swift changed: port to Kotlin first, then update this lock",
            SWIFT_SPEC_FNV1A64,
            fnv1a64(stripSwiftCommentsAndSpace(specSwift)),
        )
        assertEquals(
            "Sources/GameCore/World/MultiRegionDelayRecoveryEngine.swift changed: port to Kotlin first, then update this lock",
            SWIFT_ENGINE_FNV1A64,
            fnv1a64(stripSwiftCommentsAndSpace(engineSwift)),
        )
    }

    // endregion

    // region Audit & hash helpers

    private fun findFloatOrPlatformViolations(source: String): List<String> {
        val code = stripCommentsKeepNewlines(source)
        val codeWithoutStrings = code.replace(Regex(""""(?:\\.|[^"\\])*""""), "\"\"")
        val problems = ArrayList<String>()
        for (word in listOf("Double", "Float", "CGFloat", "TimeInterval", "Float32", "Float64", "BigDecimal")) {
            if (Regex("""\b$word\b""").containsMatchIn(codeWithoutStrings)) {
                problems.add("forbidden floating-point type $word")
            }
        }
        if (Regex("""(?<![\w.])\d[\d_]*\.\d+(?![\w.])""").containsMatchIn(codeWithoutStrings)) {
            problems.add("forbidden decimal literal")
        }
        if (Regex("""(?m)^\s*import\s+""").containsMatchIn(codeWithoutStrings)) {
            problems.add("forbidden import statement")
        }
        if (Regex("""\b(android|androidx|java|javax|org\.json)\.""").containsMatchIn(codeWithoutStrings)) {
            problems.add("forbidden platform or org.json reference")
        }
        return problems
    }

    private fun stripCommentsKeepNewlines(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        val n = source.length
        while (i < n) {
            val c = source[i]
            when {
                c == '"' -> {
                    out.append(c)
                    i += 1
                    while (i < n) {
                        val ch = source[i]
                        out.append(ch)
                        if (ch == '\\' && i + 1 < n) {
                            out.append(source[i + 1])
                            i += 2
                        } else if (ch == '"') {
                            i += 1
                            break
                        } else {
                            i += 1
                        }
                    }
                }
                c == '/' && i + 1 < n && source[i + 1] == '/' -> {
                    i += 2
                    while (i < n && source[i] != '\n') i += 1
                }
                c == '/' && i + 1 < n && source[i + 1] == '*' -> {
                    i += 2
                    var depth = 1
                    while (i < n && depth > 0) {
                        if (source[i] == '/' && i + 1 < n && source[i + 1] == '*') {
                            depth += 1
                            i += 2
                        } else if (source[i] == '*' && i + 1 < n && source[i + 1] == '/') {
                            depth -= 1
                            i += 2
                        } else {
                            if (source[i] == '\n') out.append('\n')
                            i += 1
                        }
                    }
                }
                else -> {
                    out.append(c)
                    i += 1
                }
            }
        }
        return out.toString()
    }

    private fun stripSwiftCommentsAndSpace(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        val n = source.length
        while (i < n) {
            val c = source[i]
            when {
                c == '"' -> {
                    out.append(c)
                    i += 1
                    while (i < n) {
                        val ch = source[i]
                        out.append(ch)
                        if (ch == '\\' && i + 1 < n) {
                            out.append(source[i + 1])
                            i += 2
                        } else if (ch == '"') {
                            i += 1
                            break
                        } else {
                            i += 1
                        }
                    }
                }
                c == '/' && i + 1 < n && source[i + 1] == '/' -> {
                    i += 2
                    while (i < n && source[i] != '\n') i += 1
                }
                c == '/' && i + 1 < n && source[i + 1] == '*' -> {
                    i += 2
                    var depth = 1
                    while (i < n && depth > 0) {
                        if (source[i] == '/' && i + 1 < n && source[i + 1] == '*') {
                            depth += 1
                            i += 2
                        } else if (source[i] == '*' && i + 1 < n && source[i + 1] == '/') {
                            depth -= 1
                            i += 2
                        } else {
                            i += 1
                        }
                    }
                }
                c.isWhitespace() -> i += 1
                else -> {
                    out.append(c)
                    i += 1
                }
            }
        }
        return out.toString()
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    private companion object {
        const val SWIFT_SPEC_FNV1A64 = "b7e9361e4c94af4a"
        const val SWIFT_ENGINE_FNV1A64 = "4bf7c05a2f379c2a"
        const val PYTHON_AUDIT_180_GRID_DIGEST = "0d548fda27cc8001"
    }

    // endregion
}
