package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2180: Android 1:1 ports of 10 `Sources/GameCore/Railway/` operational
 * and scheduling pure-rule modules:
 *
 * - `Railway/TrainPosition.swift` -> [TrainPosition]
 * - `Railway/RealisticOperation.swift` -> [RealisticOperationEngine]
 * - `Railway/TimetableExecution.swift` -> [TimetableExecution], [TimetableExecutionEngine]
 * - `Railway/RailwaySnapshot.swift` -> [TrackAlignment], [RailwaySnapshot], [RailwaySnapshotEngine]
 * - `Railway/ServiceRun.swift` -> [ServiceRun], [ServiceRunCurve], [ServiceRunEngine]
 * - `Railway/StationExpansion.swift` -> [StationExpansion], [StationExpansionEngine]
 * - `Railway/PlatformList.swift` -> [PlatformListEngine]
 * - `Railway/LineDrivenParts.swift` -> [LineDrivenParts], [LineDrivenPartsEngine]
 * - `Railway/TrainRoute.swift` -> [TrainRoute], [TrainRouteEngine]
 * - `Railway/RouteReservation.swift` -> [TrackStretch], [RouteWait], [RouteReservationEngine]
 *
 * 1. All 10 Swift sources are SHA-256 locked (comments and whitespace stripped),
 *    and constants are read directly from the Swift sources.
 * 2. Five seeded Swift 6.4.4 golden sweeps run against unmodified `GameCore`
 *    are reproduced line-for-line (exact line counts and SHA-256).
 * 3. Dedicated hand-worked unit tests cover every boundary, refusal precedence,
 *    JSON wire format, overflow/saturation rule, and operational branch.
 */
class RailwayOpsEnginesTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun encodeJson(value: MultiRegionEncodable): String =
        MultiRegionJson.encode(value).replace("\\/", "/")

    private class SplitMix64(private var state: ULong) {
        fun nextULong(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun nextInt(bound: Int): Int = (nextULong() % bound.toULong()).toInt()
        fun nextLong(bound: Long): Long = (nextULong() % bound.toULong()).toLong()
        fun nextBool(): Boolean = (nextULong() and 1uL) == 1uL
    }

    private fun decodeOutcome(block: () -> Any?): String = try {
        val decoded = block()
        if (decoded === Unit) "OK" else "OK"
    } catch (_: Exception) {
        "ERR"
    }

    // region 1. Swift source locks and constants

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "TrainPosition.swift" to "65bbde65d2264509dd367247daa38de35b23fe105326f3a4581eeb87dd8f093d",
            "RealisticOperation.swift" to "83973d4d1cb06dad9e6f920198115daf3ad6fdb35f919d2bc1f415d07063b3fe",
            "TimetableExecution.swift" to "627c99b7452e59811eaced63f32e8ab6ba3b6ae3c37aee187ef95f44097c5a77",
            "RailwaySnapshot.swift" to "83f4ef63a16c06b5889605b8e31953b2609ffb5670510d6261a1362c20de264c",
            "ServiceRun.swift" to "9da9079f5136fbc763753355c6dc38d233fa3bd67251b063eb251981efffff0d",
            "StationExpansion.swift" to "20a0cadcacb894e11bf6c43bd8ef6bfbf62407d7a5ba9c40e1d5e965e9d778f2",
            "PlatformList.swift" to "2d7e40d08cec3cb51bd88cf575ec758300fd6416df198ad93b5b59d8b0233b6a",
            "LineDrivenParts.swift" to "9dcb19bce061e7119da469ea57e6f1f9696e4ef2d2f929e9a5a974cf48e23dc0",
            "TrainRoute.swift" to "dc618da09276cb12b9ca330e0cdf4e689503f6c962fd543b95b018fdac28f7fc",
            "RouteReservation.swift" to "7bacf15d69a4d9cc6da6d604d4d4871e44fe3aa8d1e7f59fc13e68c0b39866b1",
        )
        for ((file, expected) in locks) {
            val bare = swift("Railway/$file").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$file changed: update Kotlin port first, then refresh lock", expected, sha256(bare))
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(Regex("""static let $name(?:: Int64)? = ([\d_]+)""").find(swift(file))) { "$name in $file" }
            return match.groupValues[1].replace("_", "").toLong()
        }
        assertEquals(intConst("Railway/RealisticOperation.swift", "highSpeedDwellSeconds"), RealisticOperationEngine.HIGH_SPEED_DWELL_SECONDS)
        assertEquals(intConst("Railway/RealisticOperation.swift", "recoveryMarginPercent"), RealisticOperationEngine.RECOVERY_MARGIN_PERCENT)
        assertEquals(intConst("Railway/ServiceLine.swift", "dwellMinutes"), RealisticOperationEngine.DWELL_MINUTES)
        assertEquals(intConst("Railway/ServiceLine.swift", "maximumDwellSeconds"), RealisticOperationEngine.MAXIMUM_DWELL_SECONDS)
        assertEquals(intConst("Railway/ServiceLine.swift", "terminalDwellMinutes"), RealisticOperationEngine.TERMINAL_DWELL_MINUTES)
        assertEquals(intConst("Railway/StationExpansion.swift", "fullDaysWindow"), StationExpansion.FULL_DAYS_WINDOW)
        assertEquals(intConst("Railway/StationExpansion.swift", "fullDaysNeeded"), StationExpansion.FULL_DAYS_NEEDED)
        assertEquals(intConst("Passenger/StationPassengers.swift", "capacity"), StationExpansion.BASE_STATION_CAPACITY)
        assertEquals(intConst("Passenger/StationPassengers.swift", "fullDaysKept"), StationExpansion.FULL_DAYS_KEPT)
        assertEquals(intConst("Railway/LimitedRunningCurve.swift", "maximumSpeed"), ServiceRunLimitedCurve.MAXIMUM_SPEED)
        assertEquals(intConst("Railway/LimitedRunningCurve.swift", "approachSpeedPercent"), ServiceRunCurve.APPROACH_SPEED_PERCENT)
        assertEquals(intConst("Railway/LimitedRunningCurve.swift", "approachShare"), ServiceRunCurve.APPROACH_SHARE)
        assertEquals(intConst("Railway/LimitedRunningCurve.swift", "approachMinimumTopSpeed"), ServiceRunCurve.APPROACH_MINIMUM_TOP_SPEED)
    }

    // endregion

    // region 2. Swift 6.4.4 Golden Sweeps (unmodified GameCore)

    @Test
    fun swiftGoldenSweep1TrainPositionTimetableExecutionServiceRun() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2180_01uL)

        // 1a. TrainPosition
        val testEdges = listOf(-5L, -1L, 0L, 1L, 2L, 100L, 999_999L)
        val testOffsets = listOf(-10L, -1L, 0L, 1L, 64L, 1_000_000L, Long.MAX_VALUE)
        for (e in testEdges) {
            for (o in testOffsets) {
                for (dir in listOf(InterlockingDirection.FORWARD, InterlockingDirection.BACKWARD)) {
                    val pos = TrainPosition.OnEdge(InterlockingTraversal(e, dir), o)
                    val encoded = encodeJson(pos)
                    val decoded = decodeOutcome { TrainPosition.fromJson(encoded) }
                    lines += "TP|$e|${dir.rawValue}|$o|wf=${pos.isWellFormed}|enc=$encoded|dec=$decoded"
                }
            }
        }
        val badPositions = listOf(
            "{}",
            """{"other":1}""",
            """{"atNode":{"x":1,"y":2}}""",
            """{"onLink":{"a":1}}""",
            """{"onEdge":{"edge":1,"direction":"forward","offset":0},"atNode":1}""",
            """{"onEdge":{"edge":1,"direction":"forward","offset":0},"extra":42}""",
            """{"onEdge":{"edge":0,"direction":"forward","offset":0}}""",
            """{"onEdge":{"edge":1,"direction":"forward","offset":-1}}""",
            """{"onEdge":{"edge":1,"direction":"sideways","offset":0}}""",
            """{"onEdge":null}""",
        )
        for (raw in badPositions) {
            lines += "TP_RAW|$raw|${decodeOutcome { TrainPosition.fromJson(raw) }}"
        }

        // 1b. TimetableExecution
        for (i in 0 until 2_000) {
            val stopCount = 1 + rng.nextInt(5)
            var t = rng.nextLong(500L)
            val stops = mutableListOf<TimetableExecStop>()
            for (s in 0 until stopCount) {
                val arr = t + rng.nextLong(200L)
                val dep = arr + rng.nextLong(120L)
                stops += TimetableExecStop(station = (s + 1).toLong(), arrival = GameTime(arr), departure = GameTime(dep))
                t = dep
            }
            val span = stops.last().departure.seconds - stops.first().arrival.seconds
            val period: Long? = if (rng.nextBool()) maxOf(1L, span) + rng.nextLong(600L) else null
            val phaseTravelling = rng.nextBool()
            val stopIdx = rng.nextInt(stopCount + 2) - 1
            val cycle: Long = when (rng.nextInt(6)) {
                0 -> -1L
                1 -> 0L
                2 -> 1L
                3 -> 2L
                4 -> if (period != null) TimetableExecutionEngine.lastCycle(stops, period) else 3L
                else -> if (period != null) {
                    val last = TimetableExecutionEngine.lastCycle(stops, period)
                    if (last < Long.MAX_VALUE) last + 1L else last
                } else {
                    10L
                }
            }
            val exec: TimetableExecution = if (phaseTravelling) {
                TimetableExecution.TravellingToStop(stopIdx, cycle)
            } else {
                TimetableExecution.WaitingAtStop(stopIdx, cycle)
            }
            val offset = rng.nextLong(2_000L)
            val pos: TrainPosition? = if (rng.nextInt(8) == 0) {
                null
            } else {
                TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), offset)
            }
            val hasEdges = rng.nextBool()
            val edges = if (hasEdges) listOf(2L, 3L) else emptyList()
            val cursor = if (hasEdges) rng.nextInt(3) else 0
            val end: Long? = when (rng.nextInt(3)) {
                0 -> null
                1 -> offset
                else -> offset + 10L
            }
            val movement = TimetableExecMovement(rate = 100L, cursor = cursor, edges = edges, end = end)
            val fits = exec.fits(stops, period, pos, movement)
            val enc = encodeJson(exec)
            val dec = decodeOutcome { TimetableExecution.fromJson(enc) }
            lines += "TE|$i|$fits|$enc|$dec"
        }
        val badExecs = listOf(
            """{"phase":"waiting","stop":-1}""",
            """{"phase":"waiting","stop":0,"cycle":-1}""",
            """{"phase":"waiting","stop":0,"cycle":null}""",
            """{"phase":"paused","stop":0}""",
            """{"phase":"travelling","stop":1,"cycle":0}""",
            """{"phase":"travelling","stop":1,"cycle":5}""",
        )
        for (raw in badExecs) {
            lines += "TE_RAW|$raw|${decodeOutcome { TimetableExecution.fromJson(raw) }}"
        }

        // 1c. ServiceRun across all 27 Swift presets
        val presets = listOf(
            RollingStockPerformance.STANDARD,
            RollingStockPerformance.HIGH_SPEED,
            RollingStockPerformance.DIESEL_RAILCAR,
            RollingStockPerformance.FOREST_RAILWAY,
            RollingStockPerformance(1_300, 2_400, 100), // ordinary
            RollingStockPerformance.TILTING_TAROKO,
            RollingStockPerformance.TILTING_PUYUMA,
            RollingStockPerformance.PUSH_PULL,
            RollingStockPerformance.EMU3000,
            RollingStockPerformance.DIESEL_EXPRESS,
            RollingStockPerformance(1_800, 2_900, 130), // express
            RollingStockPerformance(1_500, 2_600, 120), // semiExpress
            RollingStockPerformance(2_500, 3_000, 120), // local
            RollingStockPerformance(3_960, 4_680, 80), // metro
            RollingStockPerformance.STEAM,
            RollingStockPerformance.METRO_C381,
            RollingStockPerformance.KEIKYU_NEW1000,
            RollingStockPerformance.EMU800,
            RollingStockPerformance.EMU100,
            RollingStockPerformance.HAI_FENG,
            RollingStockPerformance.E200_CHU_KUANG,
            RollingStockPerformance.E500_CHU_KUANG,
            RollingStockPerformance.R100_CHU_KUANG,
            RollingStockPerformance.R200_CHU_KUANG,
            RollingStockPerformance.MING_RI,
            RollingStockPerformance.FORMOSA_STAR,
            RollingStockPerformance.MIDSUMMER_FORMOSA,
        )
        for (i in 0 until 500) {
            val perf = presets[rng.nextInt(presets.size)]
            val length = if (i % 3 == 0) 1_000_000L + rng.nextLong(9_000_000L) else 100L + rng.nextLong(400_000L)
            val limits = mutableListOf<TrackSpeedLimit>()
            repeat(rng.nextInt(4)) {
                val s = rng.nextLong(maxOf(1L, length - 1L))
                val e = s + 1L + rng.nextLong(maxOf(1L, length - s))
                val spd = (15 + rng.nextInt(320)).toLong()
                limits += TrackSpeedLimit(start = s, end = minOf(e, length), speed = spd)
            }
            val least = ServiceRunCurve.leastSeconds(length, perf, limits)
            val startSec = if (i % 25 == 0) Long.MAX_VALUE - 50L else rng.nextLong(100_000L)
            val seconds = if (least != null) {
                minOf(
                    ServiceRunRunningCurve.MAXIMUM_SECONDS,
                    least + if (i % 5 == 0) 0L else rng.nextLong(maxOf(1L, least / 2L + 10L)),
                )
            } else {
                1L + rng.nextLong(500L)
            }
            val run = ServiceRun(start = GameTime(startSec), length = length, seconds = seconds, limits = limits)
            val delay = rng.nextInt(200).toLong() - 50L
            val delayed = run.delayed(delay)
            val solved = run.solving(perf)
            val eqSolved = (run == solved)
            val curve = solved.curve(perf)
            val samples = mutableListOf<String>()
            if (curve != null) {
                val points = listOf(
                    -10L, 0L, 1L, seconds / 4L, seconds / 2L, (seconds * 3L) / 4L,
                    maxOf(0L, seconds - 1L), seconds, seconds + 50L,
                )
                for (dt in points) {
                    val t1 = ServiceRunEngine.saturatingPlus(run.start, dt)
                    val t2 = ServiceRunEngine.saturatingPlus(run.start, dt + 7L)
                    samples += "${solved.distance(curve, t1, t2)}"
                }
                samples += "t=${curve.time(length / 2L)}"
                if (curve is ServiceRunCurve.Limited) {
                    samples += "spd=${curve.curve.speed((seconds / 2L) * 1_000L)}"
                }
            }
            val enc = encodeJson(run)
            val dec = decodeOutcome { ServiceRun.fromJson(enc) }
            lines += "SR|$i|least=${least ?: "nil"}|end=${run.end.seconds}|del=${delayed.start.seconds}|eq=$eqSolved|hasC=${curve != null}|s=${samples.joinToString(",")}|dec=$dec"
        }
        val badRuns = listOf(
            """{"start":0,"length":0,"seconds":10}""",
            """{"start":0,"length":100,"seconds":0}""",
            """{"start":0,"length":100,"seconds":${ServiceRunRunningCurve.MAXIMUM_SECONDS + 1L}}""",
            """{"start":0,"length":100,"seconds":10,"limits":null}""",
            """{"start":0,"length":100,"seconds":10,"limits":[{"start":-1,"end":10,"speed":50}]}""",
            """{"start":0,"length":100,"seconds":10,"limits":[{"start":10,"end":10,"speed":50}]}""",
            """{"start":0,"length":100,"seconds":10,"limits":[{"start":10,"end":101,"speed":50}]}""",
            """{"start":0,"length":100,"seconds":10,"limits":[{"start":10,"end":50,"speed":0}]}""",
            """{"start":0,"length":100,"seconds":10,"limits":[{"start":10,"end":50,"speed":40}]}""",
        )
        for (raw in badRuns) {
            lines += "SR_RAW|$raw|${decodeOutcome { ServiceRun.fromJson(raw) }}"
        }

        val text = lines.joinToString("\n") + "\n"
        assertEquals(2_623, lines.size)
        assertEquals("c7d47daa0fbbd4c5979f1003a6d43ba980063b8a64bd0ba3366af29661aa800c", sha256(text))
    }

    @Test
    fun swiftGoldenSweep2RealisticOperation() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2180_02uL)
        val presets = listOf(
            RollingStockPerformance.STANDARD,
            RollingStockPerformance.HIGH_SPEED,
            RollingStockPerformance.EMU3000,
            RollingStockPerformance(3_960, 4_680, 80), // metro
            RollingStockPerformance.STEAM,
            RollingStockPerformance(2_500, 3_000, 120), // local
            RollingStockPerformance(1_400, 1_500, 260, 2_000, 2_700, RollingStockPerformance.Coast(450, 450)),
        )
        val dwells = listOf<Long?>(null, 36L, 60L, 90L, 110L, 120L, 200L, 600L)
        var world = RealisticOpWorld()

        for (realistic in listOf(false, true)) {
            world = RealisticOperationEngine.setRealisticOperation(world, realistic)
            world = RealisticOperationEngine.setRealisticOperation(world, realistic)
            for ((pi, perf) in presets.withIndex()) {
                val usual = RealisticOperationEngine.usualRates(perf)
                for (freight in listOf(false, true)) {
                    for (dwell in dwells) {
                        val line = RealisticOpLine(performance = perf, dwellSeconds = dwell, isFreight = freight)
                        val d = RealisticOperationEngine.dwellSeconds(world, line)
                        val td = RealisticOperationEngine.terminalDwellSeconds(world, line)
                        lines += "RO_D|$realistic|$pi|$freight|${dwell ?: "nil"}|hs=${line.isHighSpeed}|u=${usual.alternativeAcceleration == null && usual.alternativeBraking == null}|d=$d|td=$td"
                    }
                }
            }
        }

        for (i in 0 until 600) {
            val realistic = rng.nextBool()
            world = RealisticOperationEngine.setRealisticOperation(world, realistic)
            val perf = presets[rng.nextInt(presets.size)]
            val line = RealisticOpLine(performance = perf)
            val length = if (i % 20 == 0) 1_000_000_000L + rng.nextLong(500_000_000L) else 100L + rng.nextLong(5_000_000L)
            val limits = mutableListOf<TrackSpeedLimit>()
            repeat(rng.nextInt(3)) {
                val s = rng.nextLong(maxOf(1L, length - 1L))
                val e = minOf(length, s + 1L + rng.nextLong(maxOf(1L, length - s)))
                limits += TrackSpeedLimit(start = s, end = e, speed = (20 + rng.nextInt(280)).toLong())
            }
            val planned = RealisticOperationEngine.plannedSeconds(world, length, line, limits)
            lines += "RO_P|$i|$realistic|${planned ?: "nil"}"
        }

        val clockSamples = listOf(-100L, -1L, 0L, 50L, 1_000L, 100_000L, Long.MAX_VALUE - 5L)
        val arrSamples = listOf(0L, 50L, 1_000L, 5_000L, Long.MAX_VALUE - 10L, Long.MAX_VALUE)
        for (now in clockSamples) {
            world = world.copy(now = GameTime(now))
            for (arr in arrSamples) {
                val train = RealisticOpTrain(
                    timetable = listOf(RealisticOpStop(station = 1L, arrival = GameTime(arr), departure = GameTime(arr))),
                )
                val left = RealisticOperationEngine.secondsToScheduledArrival(world, train, stop = 0, cycle = 0L)
                lines += "RO_S|now=$now|arr=$arr|left=$left"
            }
        }
        for (i in 0 until 200) {
            val now = rng.nextLong(50_000L)
            world = world.copy(now = GameTime(now))
            val arr = rng.nextLong(5_000L)
            val period = 100L + rng.nextLong(5_000L)
            val cycle = rng.nextLong(15L)
            val train = RealisticOpTrain(
                timetable = listOf(RealisticOpStop(station = 1L, arrival = GameTime(arr), departure = GameTime(arr + 30L))),
                timetablePeriod = period,
            )
            val left = RealisticOperationEngine.secondsToScheduledArrival(world, train, stop = 0, cycle = cycle)
            lines += "RO_SC|$i|$left"
        }

        val text = lines.joinToString("\n") + "\n"
        assertEquals(1_066, lines.size)
        assertEquals("9eb0cfc5af1a352cac3b0b757b2c6696fb9e965b0dacd3c28833c4837b55207e", sha256(text))
    }

    @Test
    fun swiftGoldenSweep3StationExpansion() {
        fun formatRefusal(refusal: StationExpRefusal): String = when (refusal) {
            is StationExpRefusal.UnknownStation -> "unknownStation(GameCore.StationID(rawValue: ${refusal.id}))"
            is StationExpRefusal.StationIsDepot -> "stationIsDepot(GameCore.StationID(rawValue: ${refusal.id}))"
            is StationExpRefusal.StationIsSignal -> "stationIsSignal(GameCore.StationID(rawValue: ${refusal.id}))"
            StationExpRefusal.StationExpansionMaxedOut -> "stationExpansionMaxedOut"
            is StationExpRefusal.StationTooQuietToExpand -> "stationTooQuietToExpand(needed: ${refusal.needed})"
            StationExpRefusal.StationNotFullToExpand -> "stationNotFullToExpand"
            is StationExpRefusal.InsufficientFunds ->
                "insufficientFunds(required: GameCore.Money(amount: ${refusal.required.amount}), available: GameCore.Money(amount: ${refusal.available.amount}))"
        }

        val lines = mutableListOf<String>()
        val rng = SplitMix64(2180_03uL)

        for (exp in StationExpansion.entries) {
            val enc = encodeJson(exp)
            lines += "SE_ENUM|${exp.rawValue}|next=${exp.next?.rawValue ?: -1}|cap=${exp.capacity}|price=${exp.price.amount}|thr=${exp.threshold}|enc=$enc|dec=${decodeOutcome { StationExpansion.fromJson(enc) }}"
        }
        for (raw in listOf("0", "1", "2", "3", "-1", "\"concourse\"", "null")) {
            lines += "SE_RAW|$raw|${decodeOutcome { StationExpansion.fromJson(raw) }}"
        }

        // Decision 2194: a signal station has no next expansion, and expanding it is refused with stationIsSignal
        val signalWorld = StationExpWorld(
            stations = listOf(StationExpStation(id = 1L, isSignal = true)),
            economy = GameEconomy(Money(100_000_000_000L)),
        )
        val signalNext = StationExpansionEngine.nextStationExpansion(signalWorld, 1L)
        val signalOutcome = StationExpansionEngine.expandStation(signalWorld, 1L) { _, _ -> 0L }
        val signalErr = formatRefusal((signalOutcome as StationExpResult.Refused).reason)
        lines += "SE_BUG1|${signalNext?.rawValue ?: -1}|$signalErr"

        for (i in 0 until 400) {
            val day = rng.nextLong(20L)
            val secInDay = rng.nextLong(86_400L)
            val balance = Money(rng.nextLong(15_000_000_000L))
            val unlimited = rng.nextInt(10) == 0
            val noCosts = rng.nextInt(10) == 0
            val costMult = listOf(500L, 1_000L, 1_500L, 2_000L)[rng.nextInt(4)]
            val managed = rng.nextInt(4) != 0
            val modifiers = WorldRuleModifiers(noCosts = noCosts, constructionCostMultiplierPermille = costMult)
            val clock = GameTime(day * 86_400L + secInDay)
            // Mirror building 3 stations on `day` before expandStation
            var economy = GameEconomy(balance = balance, unlimitedFunds = unlimited)
            var accounts = AssetsAccounts(managed = managed)
            val stationPrice = modifiers.constructionCost(GameEconConstructionCosts.STANDARD.station)
            for (sid in 1L..3L) {
                economy = (economy.spend(stationPrice) as GameEconSpendOutcome.Done).economy
                accounts = AssetsEngine.acquireAsset(
                    AssetsWorld(clock = clock, economy = economy, accounts = accounts),
                    kind = BuildingSaleAssetKind.STATION,
                    owner = sid,
                    cost = stationPrice,
                ).accounts
            }

            val initExp = when (rng.nextInt(3)) {
                1 -> StationExpansion.CONCOURSE
                2 -> StationExpansion.HALL
                else -> null
            }
            val dailyTrips = rng.nextLong(70_000L)
            val hasFull = rng.nextInt(5) != 0
            val passengers = if (hasFull) {
                val offset = rng.nextLong(6L) - 1L
                val lastDay = day - offset
                val mask = rng.nextInt(256).toLong()
                listOf(StationExpPassengers(station = 1L, lastFullDay = lastDay, fullDays = mask))
            } else {
                listOf(StationExpPassengers(station = 1L))
            }
            val world = StationExpWorld(
                clock = clock,
                stations = listOf(
                    StationExpStation(id = 1L, expansion = initExp),
                    StationExpStation(id = 2L, isDepot = true),
                    StationExpStation(id = 3L, isSignal = true),
                ),
                passengers = passengers,
                economy = economy,
                ruleModifiers = modifiers,
                accounts = accounts,
            )
            val commercePeople: (Long, Long) -> Long = { sid, _ ->
                if (sid == 1L) minOf(2L * dailyTrips, StationCommerceEngine.MAXIMUM_PEOPLE) else 0L
            }

            val cap1 = StationExpansionEngine.stationCapacity(world, 1L)
            val capUnknown = StationExpansionEngine.stationCapacity(world, 999L)
            val expCaps = StationExpansionEngine.expandedStationCapacities(world)
                .entries.sortedBy { it.key }.joinToString(",") { "${it.key}:${it.value}" }
            val ppl = StationExpansionEngine.stationExpansionPeople(world, 1L, commercePeople)
            val fdays = StationExpansionEngine.stationFullDays(world, 1L)
            val fullLately = StationExpansionEngine.stationWasFullLately(world, 1L)
            val next1 = StationExpansionEngine.nextStationExpansion(world, 1L)?.rawValue ?: 0
            val next2 = StationExpansionEngine.nextStationExpansion(world, 2L)?.rawValue ?: 0
            val next3 = StationExpansionEngine.nextStationExpansion(world, 3L)?.rawValue ?: 0

            val target = when (rng.nextInt(10)) {
                0 -> 99L
                1 -> 2L
                2 -> 3L
                else -> 1L
            }
            val outcome = when (val result = StationExpansionEngine.expandStation(world, target, commercePeople)) {
                is StationExpResult.Done -> {
                    val w2 = result.value
                    val newExp = w2.station(target)?.expansion?.rawValue ?: 0
                    val bal = w2.economy.balance.amount
                    val expAssets = w2.accounts.assets.filter { it.kind == BuildingSaleAssetKind.STATION_EXPANSION }
                    val assetCost = expAssets.lastOrNull()?.cost?.amount ?: -1L
                    val capSpend = w2.accounts.capitalDays.firstOrNull { it.day == day }?.capitalSpending?.amount ?: 0L
                    "OK:$newExp:$bal:${expAssets.size}:$assetCost:$capSpend"
                }

                is StationExpResult.Refused -> "ERR:${formatRefusal(result.reason)}"
            }
            lines += "SE|$i|c=$cap1,$capUnknown|ec=$expCaps|p=$ppl|fd=$fdays,$fullLately|nx=$next1,$next2,$next3|$outcome"
        }

        val text = lines.joinToString("\n") + "\n"
        assertEquals(410, lines.size)
        assertEquals("86041b30d6e4830cbdd9c77bb7d9efd22b70ddd5f1dcc6820a4cbc62d12d9ab8", sha256(text))
    }

    @Test
    fun swiftGoldenSweep4RailwaySnapshotAndTrainRoute() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2180_04uL)

        // Helper matching TrackNode.attach opposite-direction joining (within 1 in 16)
        fun buildSnapNetwork(
            rawNodes: List<Pair<Long, WorldCoordinate>>,
            rawEdges: List<RailwaySnapEdge>,
            platforms: List<EmptyRunPlatPlatform>,
        ): RailwaySnapNetwork {
            val posById = rawNodes.toMap()
            val endsByNode = rawNodes.associate { (id, _) -> id to mutableListOf<Pair<Long, WorldCoordPlanVector>>() }
            for (e in rawEdges) {
                val geom = requireNotNull(TrackGeometry.of(posById.getValue(e.from), posById.getValue(e.to), e.curve, e.profile))
                endsByNode.getValue(e.from) += e.id to geom.startDirection
                endsByNode.getValue(e.to) += e.id to geom.endDirection
            }
            val nodes = rawNodes.map { (id, pos) ->
                val list = endsByNode.getValue(id).sortedBy { it.first }
                val nodeEnds = list.map { (eid, dir) ->
                    val exits = list.filter { (otherId, otherDir) ->
                        if (otherId == eid) return@filter false
                        val dot = dir.dot(otherDir)
                        if (dot >= 0L) return@filter false
                        val cross = dir.cross(otherDir)
                        // |cross| <= |dot| / 16 (or opposite within 1 in 16)
                        Math.abs(cross) * 16L <= Math.abs(dot)
                    }.map { it.first }
                    InterlockingNodeEnd(eid, exits)
                }
                RailwaySnapNode(id, pos, nodeEnds)
            }
            return RailwaySnapNetwork(nodes = nodes, edges = rawEdges, platforms = platforms.sorted())
        }

        // 4a. RailwaySnapshot across 25 varied networks matching Sweep2180
        for (i in 0 until 25) {
            val z0 = when {
                i % 3 == 0 -> 0L
                i % 3 == 1 -> -640L
                else -> 640L
            }
            val z1 = if (i % 2 == 0) 0L else -640L
            val z2 = z1
            val rawNodes = mutableListOf(
                1L to WorldCoordinate(0L, 0L, z0),
                2L to WorldCoordinate(64_000L, 0L, z1),
                3L to WorldCoordinate(128_000L, 0L, z2),
                4L to WorldCoordinate(192_000L, if (i % 4 == 0) 12_800L else 0L, z2),
            )
            val s1 = if (z0 < 0L && z1 <= 0L) {
                TrackProfileStructure.TUNNEL
            } else if (z0 > 0L && z1 >= 0L) {
                TrackProfileStructure.ELEVATED
            } else {
                TrackProfileStructure.AUTOMATIC
            }
            val s2 = if (z1 < 0L) TrackProfileStructure.TUNNEL else TrackProfileStructure.SURFACE
            val s3 = if (z2 < 0L) {
                TrackProfileStructure.TUNNEL
            } else if (i % 5 == 0) {
                TrackProfileStructure.BRIDGE
            } else {
                TrackProfileStructure.AUTOMATIC
            }
            val c3: TrackClearanceCurve = if (i % 4 == 0) {
                TrackClearanceCurve.Cubic(CatalogPlanPoint(150_000L, 0L), CatalogPlanPoint(170_000L, 12_800L))
            } else {
                TrackClearanceCurve.Straight
            }
            val p1 = if (z0 != z1) TrackProfile(4_000L, 4_000L) else TrackProfile.UNIFORM

            val g1 = requireNotNull(TrackGeometry.of(rawNodes[0].second, rawNodes[1].second, TrackClearanceCurve.Straight, p1))
            val g2 = requireNotNull(TrackGeometry.of(rawNodes[1].second, rawNodes[2].second))
            val g3 = requireNotNull(TrackGeometry.of(rawNodes[2].second, rawNodes[3].second, c3))
            // On flat unmapped ground, automatic sections for s1 (z0=0, z1 in {0,-640}) are surface/cutting (non-tunnel)
            // and for s3 (z2=0) all surface.
            val rawEdges = mutableListOf(
                RailwaySnapEdge(1L, 1L, 2L, TrackClearanceCurve.Straight, g1.length, p1, s1),
                RailwaySnapEdge(2L, 2L, 3L, TrackClearanceCurve.Straight, g2.length, TrackProfile.UNIFORM, s2),
                RailwaySnapEdge(3L, 3L, 4L, c3, g3.length, TrackProfile.UNIFORM, s3),
            )
            val platforms = mutableListOf(
                EmptyRunPlatPlatform(1L, 2L, 10_000L, 30_000L),
                EmptyRunPlatPlatform(1L, 2L, 35_000L, 55_000L),
            )
            if (i % 5 == 1) {
                val n5a = WorldCoordinate(256_000L, 100_000L, 640L)
                val n5b = WorldCoordinate(384_000L, 100_000L, -1_024L)
                val n5c = WorldCoordinate(192_000L, 100_000L, 640L)
                rawNodes += 5L to n5a
                rawNodes += 6L to n5b
                rawNodes += 7L to n5c
                val g4 = requireNotNull(TrackGeometry.of(n5a, n5b))
                val g5 = requireNotNull(TrackGeometry.of(n5a, n5c))
                // e4 descends from z=640 (viaduct) to z=-1024 (tunnel): first section viaduct, last section tunnel
                rawEdges += RailwaySnapEdge(
                    id = 4L, from = 5L, to = 6L, length = g4.length, structure = TrackProfileStructure.AUTOMATIC,
                    sections = listOf(
                        RailwaySnapSection(TrackProfileSectionKind.VIADUCT, 10),
                        RailwaySnapSection(TrackProfileSectionKind.SURFACE, 90),
                        RailwaySnapSection(TrackProfileSectionKind.TUNNEL, 25),
                    ),
                )
                // e5 is level at z=640 (all viaduct)
                rawEdges += RailwaySnapEdge(
                    id = 5L, from = 5L, to = 7L, length = g5.length, structure = TrackProfileStructure.AUTOMATIC,
                    sections = listOf(RailwaySnapSection(TrackProfileSectionKind.VIADUCT, 63)),
                )
                platforms += EmptyRunPlatPlatform(1L, 5L, 4_000L, 14_000L)
            }

            val network = buildSnapNetwork(rawNodes, rawEdges, platforms)
            val cars1 = 1 + rng.nextInt(5)
            val cars2 = 1 + rng.nextInt(6)
            val len1 = (cars1 - 1).toLong() * 1_024L
            val len2 = (cars2 - 1).toLong() * 1_024L
            val dir1 = if (rng.nextBool()) InterlockingDirection.FORWARD else InterlockingDirection.BACKWARD
            val off1 = if (dir1 == InterlockingDirection.FORWARD) 28_000L else 52_000L
            val off2 = 1_500L
            val trail2 = if (len2 > off2) listOf(2L) else emptyList()
            val trains = listOf(
                RailwaySnapTrain(1L, TrainPosition.OnEdge(InterlockingTraversal(2L, dir1), off1), emptyList(), len1),
                RailwaySnapTrain(2L, TrainPosition.OnEdge(InterlockingTraversal(3L, InterlockingDirection.FORWARD), off2), trail2, len2),
                RailwaySnapTrain(3L, null, emptyList(), 0L),
            )
            val quadBindings = if (i % 2 == 0) {
                listOf(
                    RailwaySnapQuadBinding(
                        id = 1L,
                        realLine = "demo",
                        arrangement = "directionalExpressOuter",
                        trackCount = 4,
                        members = listOf(
                            RailwaySnapQuadMember(edge = 2L, slot = 0, rangeStart = 0L, rangeEnd = g2.length, corridorStart = 0L, corridorEnd = g2.length),
                        ),
                        stationFaces = listOf(RailwaySnapQuadFace(station = 1L, faceId = "1", edge = 2L)),
                    ),
                )
            } else {
                emptyList()
            }
            val world = RailwaySnapWorld(network = network, trains = trains, quadTrackBindings = quadBindings)
            val snap = RailwaySnapshotEngine.railwaySnapshot(world)
            val nodeStr = snap.nodes.joinToString(";") { "${it.id}:${it.position.x},${it.position.y},${it.position.z}:${it.isTunnelPortal}" }
            val edgeStr = snap.edges.joinToString(";") { a ->
                val segs = a.segments.joinToString(",") { "${it.kind.rawValue}:${it.start}-${it.end}" }
                "${a.edge.id}|${a.geometry.length}|${a.steepestGrade.rise}/${a.steepestGrade.run}|$segs"
            }
            val platStr = snap.platforms.joinToString(";") { p ->
                val pts = p.points.joinToString("/") { "${it.x},${it.y},${it.z}" }
                "${p.platform.edge}:${p.platform.start}-${p.platform.end}|h=${p.height}|st=${p.structure.rawValue}|pts=$pts"
            }
            val trainStr = snap.trains.joinToString(";") { tr ->
                val h = tr.head
                val b = tr.body.joinToString("/") { "${it.x},${it.y},${it.z}" }
                "${tr.id}|${h.position.x},${h.position.y},${h.position.z}|${h.direction.dx},${h.direction.dy}|${h.grade.rise}/${h.grade.run}|b=$b"
            }
            val whole1 = RailwaySnapshotEngine.trackPlatformsAlongWholeTrain(world, 1L).joinToString(",") { "${it.edge}:${it.start}-${it.end}" }
            val whole2 = RailwaySnapshotEngine.trackPlatformsAlongWholeTrain(world, 2L).joinToString(",") { "${it.edge}:${it.start}-${it.end}" }
            val whole3 = RailwaySnapshotEngine.trackPlatformsAlongWholeTrain(world, 3L).size
            val portalCheck = listOf(1L, 2L, 3L, 4L).joinToString(",") { "${RailwaySnapshotEngine.isTunnelPortal(world, it)}" }
            val qtb = snap.quadTrackBindings.joinToString(",") { "${it.id}:${it.arrangement}:${it.members.size}:${it.stationFaces.size}" }
            lines += "SNAP|$i|N=[$nodeStr]|E=[$edgeStr]|P=[$platStr]|T=[$trainStr]|W=[$whole1|$whole2|$whole3]|PT=[$portalCheck]|Q=[$qtb]"
        }

        // 4b. TrainRoute.shortest on 300 seeded directed graphs
        for (i in 0 until 300) {
            val n = 4 + rng.nextInt(12)
            val adj = Array(n) { mutableListOf<Pair<Int, Long>>() }
            for (u in 0 until n) {
                repeat(rng.nextInt(5)) {
                    val v = rng.nextInt(n)
                    val w = if (u == 0 && rng.nextInt(4) == 0) 0L else (1 + rng.nextInt(8)).toLong()
                    adj[u] += v to w
                }
            }
            val dests = HashSet<Int>()
            repeat(1 + rng.nextInt(3)) { dests += rng.nextInt(n) }
            val route = TrainRoute.shortest(start = 0, isDestination = { it in dests }, next = { adj[it] })
            lines += "TR_G|$i|${route?.joinToString(",") ?: "nil"}"
        }

        // 4c. TrainRouteEngine.route on branching network with closed/closing edges
        val rn0 = WorldCoordinate(0L, 100_000L, 0L)
        val rn1 = WorldCoordinate(20_000L, 100_000L, 0L)
        val rn2a = WorldCoordinate(40_000L, 90_000L, 0L)
        val rn2b = WorldCoordinate(40_000L, 110_000L, 0L)
        val rn3 = WorldCoordinate(60_000L, 100_000L, 0L)
        val rn4 = WorldCoordinate(80_000L, 100_000L, 0L)
        val l1 = requireNotNull(TrackGeometry.of(rn0, rn1)).length
        val l2a = requireNotNull(TrackGeometry.of(rn1, rn2a, TrackClearanceCurve.Cubic(CatalogPlanPoint(27_000L, 100_000L), CatalogPlanPoint(33_000L, 90_000L)))).length
        val l2b = requireNotNull(TrackGeometry.of(rn1, rn2b, TrackClearanceCurve.Cubic(CatalogPlanPoint(27_000L, 100_000L), CatalogPlanPoint(33_000L, 110_000L)))).length
        val l3a = requireNotNull(TrackGeometry.of(rn2a, rn3, TrackClearanceCurve.Cubic(CatalogPlanPoint(47_000L, 90_000L), CatalogPlanPoint(53_000L, 100_000L)))).length
        val l3b = requireNotNull(TrackGeometry.of(rn2b, rn3, TrackClearanceCurve.Cubic(CatalogPlanPoint(47_000L, 110_000L), CatalogPlanPoint(53_000L, 100_000L)))).length
        val l4 = requireNotNull(TrackGeometry.of(rn3, rn4)).length
        val baseTrack = InterlockingNetwork(
            nodes = listOf(
                InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                InterlockingNode(2L, listOf(InterlockingNodeEnd(1L, listOf(2L, 3L)), InterlockingNodeEnd(2L, listOf(1L)), InterlockingNodeEnd(3L, listOf(1L)))),
                InterlockingNode(3L, listOf(InterlockingNodeEnd(2L, listOf(4L)), InterlockingNodeEnd(4L, listOf(2L)))),
                InterlockingNode(4L, listOf(InterlockingNodeEnd(3L, listOf(5L)), InterlockingNodeEnd(5L, listOf(3L)))),
                InterlockingNode(5L, listOf(InterlockingNodeEnd(4L, listOf(6L)), InterlockingNodeEnd(5L, listOf(6L)), InterlockingNodeEnd(6L, listOf(4L, 5L)))),
                InterlockingNode(6L, listOf(InterlockingNodeEnd(6L, emptyList()))),
            ),
            edges = listOf(
                InterlockingEdge(1L, 1L, 2L, l1),
                InterlockingEdge(2L, 2L, 3L, l2a),
                InterlockingEdge(3L, 2L, 4L, l2b),
                InterlockingEdge(4L, 3L, 5L, l3a),
                InterlockingEdge(5L, 4L, 5L, l3b),
                InterlockingEdge(6L, 5L, 6L, l4),
            ),
        )
        val allEdges = listOf(1L, 2L, 3L, 4L, 5L, 6L)
        val allNodes = listOf(1L, 2L, 3L, 4L, 5L, 6L, 99L)
        for (mode in 0 until 4) {
            val closed = when (mode) {
                1 -> setOf(2L)
                else -> emptySet()
            }
            val closing = when (mode) {
                2 -> setOf(2L, 4L)
                3 -> setOf(1L, 2L)
                else -> emptySet()
            }
            val net = TrainRouteNetwork(track = baseTrack, closedEdges = closed, closingEdges = closing)
            for (e in allEdges) {
                for (dir in listOf(InterlockingDirection.FORWARD, InterlockingDirection.BACKWARD)) {
                    for (dst in allNodes) {
                        val pos = TrainPosition.OnEdge(InterlockingTraversal(e, dir), 500L)
                        val res = TrainRouteEngine.route(net, pos, dst)
                        val s = res?.joinToString(",") { "${it.edge}:${it.direction.rawValue}" } ?: "nil"
                        lines += "TR_W|$mode|$e|${dir.rawValue}|$dst|$s"
                    }
                }
            }
        }

        val text = lines.joinToString("\n") + "\n"
        assertEquals(661, lines.size)
        assertEquals("82a902867806fbc6ea519e0bbf895a17f354ab745d8cc2f48fd9a10e2e35937b", sha256(text))
    }

    @Test
    fun swiftGoldenSweep5PlatformListLineDrivenPartsRouteReservation() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2180_05uL)

        // 5a. PlatformList: mostTrainsAtOnce (200 seeded scenarios)
        for (i in 0 until 200) {
            val usePattern = rng.nextInt(4) == 0
            val sharedPeriod: Long? = if (rng.nextBool()) (300 + rng.nextInt(600)).toLong() else null
            val mixedPeriods = rng.nextInt(5) == 0
            val trainCount = 1 + rng.nextInt(6)
            val trains = mutableListOf<PlatformListTrain>()
            val trainIds = mutableListOf<Long>()
            for (ti in 0 until trainCount) {
                val tid = (ti + 1).toLong()
                trainIds += tid
                val active = rng.nextInt(6) != 0
                if (active) {
                    val t0 = rng.nextInt(500).toLong()
                    val d0 = t0 + rng.nextInt(80).toLong()
                    val a1 = d0 + 60L + rng.nextInt(100).toLong()
                    val d1 = a1 + rng.nextInt(60).toLong()
                    val a2 = d1 + 60L + rng.nextInt(100).toLong()
                    val d2 = a2 + rng.nextInt(80).toLong()
                    val roundTrip = rng.nextBool()
                    val stops = listOf(
                        EmptyRunPlatScheduledStop(1L, GameTime(t0), GameTime(d0)),
                        EmptyRunPlatScheduledStop(2L, GameTime(a1), GameTime(d1)),
                        EmptyRunPlatScheduledStop(if (roundTrip) 1L else 3L, GameTime(a2), GameTime(d2)),
                    )
                    val span = stops.last().departure.seconds - stops.first().arrival.seconds
                    val p: Long? = if (mixedPeriods && ti == 0) {
                        null
                    } else if (sharedPeriod != null) {
                        maxOf(sharedPeriod, span)
                    } else {
                        null
                    }
                    trains += PlatformListTrain(
                        id = tid,
                        position = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 5_000L),
                        timetable = stops,
                        timetablePeriod = p,
                        execution = TimetableExecution.WaitingAtStop(0, 0L),
                    )
                } else {
                    trains += PlatformListTrain(id = tid)
                }
            }
            val line = PlatformListLine(
                id = 1L,
                trains = if (usePattern) emptyList() else trainIds,
                patterns = listOf(PlatformListPattern(trains = if (usePattern) trainIds else emptyList())),
            )
            val emptyNet = EmptyRunPlatNetwork(InterlockingNetwork(emptyList(), emptyList()))
            val world = PlatformListWorld(network = emptyNet, trains = trains, lines = listOf(line))
            val pat = if (usePattern) 0 else null
            val mA = PlatformListEngine.mostTrainsAtOnce(world, 1L, 1L, pat)
            val mB = PlatformListEngine.mostTrainsAtOnce(world, 2L, 1L, pat)
            val mC = PlatformListEngine.mostTrainsAtOnce(world, 3L, 1L, pat)
            val mBad = PlatformListEngine.mostTrainsAtOnce(world, 1L, 1L, 5)
            lines += "PL_M|$i|$mA,$mB,$mC,$mBad"
        }

        // 5b. PlatformList: the mirrored platform (Decision 2194) + listedDepartures
        run {
            val net = EmptyRunPlatNetwork(
                track = InterlockingNetwork(
                    nodes = listOf(
                        InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                        InterlockingNode(2L, listOf(InterlockingNodeEnd(1L, listOf(2L)), InterlockingNodeEnd(2L, listOf(1L)))),
                        InterlockingNode(3L, listOf(InterlockingNodeEnd(2L, listOf(3L)), InterlockingNodeEnd(3L, listOf(2L)))),
                        InterlockingNode(4L, listOf(InterlockingNodeEnd(3L, emptyList()))),
                    ),
                    edges = listOf(
                        InterlockingEdge(1L, 1L, 2L, 20_000L),
                        InterlockingEdge(2L, 2L, 3L, 20_000L),
                        InterlockingEdge(3L, 3L, 4L, 20_000L),
                    ),
                ),
                platforms = listOf(
                    EmptyRunPlatPlatform(1L, 1L, 2_000L, 10_000L),
                    EmptyRunPlatPlatform(2L, 2L, 2_000L, 6_000L),
                    EmptyRunPlatPlatform(2L, 2L, 14_000L, 18_000L),
                    EmptyRunPlatPlatform(2L, 3L, 2_000L, 6_000L),
                ),
            )
            val pB = EmptyRunPlatPlatform(2L, 2L, 14_000L, 18_000L)
            val pC = EmptyRunPlatPlatform(2L, 3L, 2_000L, 6_000L)
            val pref = EmptyRunPlatRoutePreference(from = 0, to = 1, platform = pB, alternates = listOf(pC))
            val tt = listOf(
                EmptyRunPlatScheduledStop(1L, GameTime(0), GameTime(10)),
                EmptyRunPlatScheduledStop(2L, GameTime(100), GameTime(120)),
                EmptyRunPlatScheduledStop(1L, GameTime(200), GameTime(200)),
            )
            val ops = object : PlatformListOps {
                override fun routePreference(train: PlatformListTrain, from: Int, to: Int) =
                    if (from == 0 && to == 1) pref else null

                override fun preferredPath(start: TrainPosition, preference: EmptyRunPlatRoutePreference, length: Long): EmptyRunPlatPath? {
                    val p = preference.platform
                    return when (p.edge) {
                        2L -> EmptyRunPlatPath(listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)), p.end, 10_000L + p.end)
                        3L -> EmptyRunPlatPath(
                            listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD), InterlockingTraversal(3L, InterlockingDirection.FORWARD)),
                            p.end, 30_000L + p.end,
                        )
                        else -> null
                    }
                }

                override fun pathToBerths(start: TrainPosition, station: Long, length: Long, eligible: Set<EmptyRunPlatBerth>, keepingLeft: Boolean) = null
                override fun rerouted(candidate: PlatformListTrain, path: EmptyRunPlatPath, stop: Int, cycle: Long) =
                    candidate.copy(movement = TimetableExecMovement(edges = path.traversals.map { it.edge }, end = path.end))
            }
            val trainStart = PlatformListTrain(
                id = 1L,
                position = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 10_000L),
                timetable = tt,
            )
            val worldOff = PlatformListWorld(network = net, trains = listOf(trainStart), isTrafficControlEnabled = true, keepLeft = false)
            val listedOff = PlatformListEngine.listedDepartures(worldOff, trainStart, 1, 0L, ops)?.size ?: -1
            val listedOn = PlatformListEngine.listedDepartures(worldOff.copy(keepLeft = true), trainStart, 1, 0L, ops)?.size ?: -1

            val trainTrav = trainStart.copy(
                execution = TimetableExecution.TravellingToStop(1, 0L),
                movement = TimetableExecMovement(rate = 100L, cursor = 0, edges = listOf(2L), end = 6_000L),
            )
            val mirrored = PlatformListEngine.offListPlatform(worldOff.copy(trains = listOf(trainTrav)), 1L, ops)
            val trainWait = trainStart.copy(
                position = TrainPosition.OnEdge(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 6_000L),
                movement = TimetableExecMovement(rate = 100L, cursor = 0, edges = emptyList(), end = 6_000L),
                execution = TimetableExecution.WaitingAtStop(1, 0L),
            )
            val waitingOff = PlatformListEngine.offListPlatform(worldOff.copy(trains = listOf(trainWait)), 1L, ops)
            lines += "PL_BUG2|${mirrored == null}|${waitingOff?.platform?.start ?: -1L}-${waitingOff?.platform?.end ?: -1L}|listed=$listedOff,$listedOn"
        }

        // 5c. LineDrivenParts across tc x realistic x 4 lines (Whole, Broken, RingBroken, TurnStub)
        run {
            val stubLen = requireNotNull(
                TrackGeometry.of(
                    WorldCoordinate(20_000L, 0L, 0L),
                    WorldCoordinate(10_000L, 15_000L, 0L),
                    TrackClearanceCurve.Cubic(CatalogPlanPoint(17_000L, 0L), CatalogPlanPoint(13_000L, 15_000L)),
                ),
            ).length
            // Network: ea(1: 1->2), eb(2: 2->3), ec(3: 3->4), ed(4: 5->6), ee(5: 6->7), ebStub(6: 2->8 leaving backward from node 2)
            // At node 2: ea(1) arrives forward (+x), eb(2) leaves forward (+x) -> joins ea(1).
            // ebStub(6) leaves node 2 along (-3000, 0) i.e. -x, so it joins eb(2) (arriving backward from node 3!), NOT ea(1)!
            val net = EmptyRunPlatNetwork(
                track = InterlockingNetwork(
                    nodes = listOf(
                        InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                        InterlockingNode(
                            2L,
                            listOf(
                                InterlockingNodeEnd(1L, listOf(2L)),
                                InterlockingNodeEnd(2L, listOf(1L, 6L)),
                                InterlockingNodeEnd(6L, listOf(2L)),
                            ),
                        ),
                        InterlockingNode(3L, listOf(InterlockingNodeEnd(2L, listOf(3L)), InterlockingNodeEnd(3L, listOf(2L)))),
                        InterlockingNode(4L, listOf(InterlockingNodeEnd(3L, emptyList()))),
                        InterlockingNode(5L, listOf(InterlockingNodeEnd(4L, emptyList()))),
                        InterlockingNode(6L, listOf(InterlockingNodeEnd(4L, listOf(5L)), InterlockingNodeEnd(5L, listOf(4L)))),
                        InterlockingNode(7L, listOf(InterlockingNodeEnd(5L, emptyList()))),
                        InterlockingNode(8L, listOf(InterlockingNodeEnd(6L, emptyList()))),
                    ),
                    edges = listOf(
                        InterlockingEdge(1L, 1L, 2L, 20_000L),
                        InterlockingEdge(2L, 2L, 3L, 20_000L),
                        InterlockingEdge(3L, 3L, 4L, 20_000L),
                        InterlockingEdge(4L, 5L, 6L, 20_000L),
                        InterlockingEdge(5L, 6L, 7L, 20_000L),
                        InterlockingEdge(6L, 2L, 8L, stubLen),
                    ),
                ),
                platforms = listOf(
                    EmptyRunPlatPlatform(1L, 1L, 2_000L, 10_000L),
                    EmptyRunPlatPlatform(2L, 2L, 2_000L, 10_000L),
                    EmptyRunPlatPlatform(3L, 3L, 2_000L, 10_000L),
                    EmptyRunPlatPlatform(4L, 4L, 2_000L, 10_000L),
                    EmptyRunPlatPlatform(5L, 5L, 2_000L, 10_000L),
                    EmptyRunPlatPlatform(7L, 6L, 2_000L, 10_000L),
                ),
            )
            // Shortest berth path helper using TrainRoute.shortest
            fun shortestPathToStation(start: TrainPosition, stationId: Long): EmptyRunPlatPath? {
                val onEdge = start as TrainPosition.OnEdge
                val berths = net.berths(stationId, 0L)
                if (berths.isEmpty()) return null
                // Search states: (traversal, stoppedOffset?) where stoppedOffset != null means destination reached
                data class State(val traversal: InterlockingTraversal, val stopAt: Long?)
                val routeNet = TrainRouteNetwork(net.track)
                val initial = State(onEdge.traversal, null)
                val result = TrainRoute.shortest(
                    start = initial,
                    isDestination = { it.stopAt != null },
                    next = { st ->
                        if (st.stopAt != null) return@shortest emptyList()
                        val list = mutableListOf<Pair<State, Long>>()
                        val isStart = st == initial
                        val baseOffset = if (isStart) onEdge.offset else 0L
                        val edgeLen = net.edge(st.traversal.edge)!!.length
                        for (b in berths) {
                            if (b.traversal == st.traversal && b.offset >= baseOffset) {
                                list += State(b.traversal, b.offset) to (b.offset - baseOffset)
                            }
                        }
                        val toEnd = edgeLen - baseOffset
                        for (tr in routeNet.transitions(st.traversal)) {
                            list += State(tr, null) to toEnd
                        }
                        list
                    },
                ) ?: return null
                var totalDist = 0L
                val traversals = mutableListOf<InterlockingTraversal>()
                var cur = onEdge.traversal
                var curOff = onEdge.offset
                for (st in result) {
                    if (st.stopAt != null) {
                        totalDist += st.stopAt - curOff
                        val lastLen = net.edge(st.traversal.edge)!!.length
                        val end = if (st.stopAt == lastLen) null else st.stopAt
                        return EmptyRunPlatPath(traversals, end, totalDist)
                    } else {
                        totalDist += net.edge(cur.edge)!!.length - curOff
                        traversals += st.traversal
                        cur = st.traversal
                        curOff = 0L
                    }
                }
                return null
            }

            fun makeOps(world: LineDrivenWorld): LineDrivenOps = object : LineDrivenOps {
                private val rWorld = RealisticOpWorld(realisticOperation = world.realisticOperation)

                override fun linePath(
                    line: LineDrivenLine,
                    from: Int,
                    to: Int,
                    start: TrainPosition,
                    length: Long,
                    routes: List<EmptyRunPlatRoutePreference>,
                ): EmptyRunPlatPath? = shortestPathToStation(start, line.stops[to])

                private fun driveAll(
                    line: LineDrivenLine,
                    calls: List<Int>,
                    start: EmptyRunPlatPlacement,
                ): Triple<List<LineDrivenLeg>, List<Int>, EmptyRunPlatPlacement>? {
                    val legs = mutableListOf<LineDrivenLeg>()
                    val tbs = mutableListOf<Int>()
                    var place = start
                    val rLine = line.asRealisticOpLine()
                    for (k in 0 until calls.size - 1) {
                        val f = calls[k]
                        val t = calls[k + 1]
                        var curPlace = place
                        var p = shortestPathToStation(TrainPosition.OnEdge(curPlace.position.traversal, curPlace.position.offset), line.stops[t])
                        var turned = false
                        if (p == null && world.isTrafficControlEnabled && legs.isNotEmpty()) {
                            val rev = net.turnedRound(curPlace)
                            val rp = shortestPathToStation(TrainPosition.OnEdge(rev.position.traversal, rev.position.offset), line.stops[t])
                            if (rp != null) {
                                curPlace = rev
                                p = rp
                                turned = true
                            }
                        }
                        if (p == null) return null
                        val sec = if (p.distance > 0L) {
                            RealisticOperationEngine.plannedSeconds(rWorld, p.distance, rLine) ?: return null
                        } else {
                            0L
                        }
                        if (turned) tbs += legs.size
                        legs += LineDrivenLeg(f, t, p, sec)
                        place = net.placementAfter(curPlace, p)
                    }
                    return Triple(legs, tbs, place)
                }

                override fun roundTrip(
                    line: LineDrivenLine,
                    calling: List<Int>,
                    routes: List<EmptyRunPlatRoutePreference>,
                ): LineDrivenJourney? {
                    val rLine = line.asRealisticOpLine()
                    val dwell = RealisticOperationEngine.dwellSeconds(rWorld, rLine)
                    val termDwell = RealisticOperationEngine.terminalDwellSeconds(rWorld, rLine)
                    var best: LineDrivenJourney? = null
                    for (b in net.berths(line.stops[calling[0]], 0L)) {
                        val start = EmptyRunPlatPlacement(EmptyRunPlatPosition(b.traversal, b.offset), emptyList(), 0L)
                        val out = driveAll(line, calling, start) ?: continue
                        val back = driveAll(line, calling.asReversed(), net.turnedRound(out.third)) ?: continue
                        val allLegs = out.first + back.first
                        val allTbs = out.second + back.second.map { it + out.first.size }
                        val runSec = allLegs.sumOf { it.seconds }
                        val midStops = (calling.size - 2).toLong() * 2L
                        val rtSec = runSec + midStops * dwell + 2L * termDwell
                        val cand = LineDrivenJourney(
                            start = TrainPosition.OnEdge(b.traversal, b.offset),
                            legs = allLegs,
                            roundTripSeconds = rtSec,
                            isRing = false,
                            intermediateTurnbacks = allTbs,
                            dwellSeconds = dwell,
                            terminalDwellSeconds = termDwell,
                        )
                        if (best == null || cand.roundTripSeconds < best.roundTripSeconds) best = cand
                    }
                    return best
                }

                override fun journey(line: LineDrivenLine, service: Int): LineDrivenJourney? {
                    if (line.isRing) return null // ring in this test is always broken
                    return roundTrip(line, line.calls(service), emptyList())
                }
            }

            val testLines = listOf(
                "Whole" to LineDrivenLine(1L, listOf(1L, 2L, 3L)),
                "Broken" to LineDrivenLine(2L, listOf(1L, 2L, 3L, 4L, 5L, 6L)),
                "RingBroken" to LineDrivenLine(3L, listOf(1L, 2L, 3L, 4L), isRing = true),
                "TurnStub" to LineDrivenLine(4L, listOf(1L, 2L, 7L)),
            )
            for (tc in listOf(false, true)) {
                for (ro in listOf(false, true)) {
                    val world = LineDrivenWorld(
                        network = net,
                        lines = testLines.map { it.second },
                        isTrafficControlEnabled = tc,
                        realisticOperation = ro,
                    )
                    val ops = makeOps(world)
                    for ((name, l) in testLines) {
                        val res = LineDrivenPartsEngine.drivenParts(world, l, 0, ops)
                        val jStr = res.parts.journeys.joinToString(";") { j ->
                            val legs = j.legs.joinToString(",") { "${it.from}->${it.to}:${it.path.distance}:${it.seconds}" }
                            "ring=${j.isRing}|rt=${j.roundTripSeconds}|dw=${j.dwellSeconds}|tb=${j.intermediateTurnbacks}|[$legs]"
                        }
                        val bStr = res.parts.broken.joinToString(",") { "${it.from}->${it.to}:${it in res.arrivals}" }
                        lines += "LDP|tc=$tc|ro=$ro|$name|J=[$jStr]|B=[$bStr]"
                    }
                }
            }
        }

        // 5d. RouteReservation: single-track deadlock matching Sweep2180 (bs = false, true)
        run {
            val rrNet = ApproachLockingNetwork(
                nodes = listOf(
                    ApproachLockingNode(1L, listOf(ApproachLockingNodeEnd(1L, emptyList()))),
                    ApproachLockingNode(2L, listOf(ApproachLockingNodeEnd(1L, listOf(2L)), ApproachLockingNodeEnd(2L, listOf(1L)))),
                    ApproachLockingNode(3L, listOf(ApproachLockingNodeEnd(2L, listOf(3L)), ApproachLockingNodeEnd(3L, listOf(2L)))),
                    ApproachLockingNode(4L, listOf(ApproachLockingNodeEnd(3L, emptyList()))),
                ),
                edges = listOf(
                    ApproachLockingEdge(1L, 1L, 2L, 20_000L, listOf(12_000L, 20_000L)),
                    ApproachLockingEdge(2L, 2L, 3L, 20_000L),
                    ApproachLockingEdge(3L, 3L, 4L, 20_000L, listOf(0L, 8_000L)),
                ),
            )
            // Train 1 at node 2 (e1 end, offset 20_000), wants e2 (20 spans) + e3[0..8_000] (9 spans) + nodes 2,3 = 31 resources
            // Train 2 at node 3 (e3 backward offset 20_000 = chainage 0), wants e2 (20 spans) + e1[12_000..20_000] (9 spans) + nodes 2,3 = 31 resources
            val t1 = RouteResTrain(1L, TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 20_000L))
            val t2 = RouteResTrain(2L, TrainPosition.OnEdge(InterlockingTraversal(3L, InterlockingDirection.BACKWARD), 20_000L))
            val cov1 = ApproachLockingCover(
                nodes = setOf(2L, 3L),
                windows = mapOf(2L to listOf(0L..20_000L), 3L to listOf(0L..8_000L)),
                network = rrNet,
            )
            val cov2 = ApproachLockingCover(
                nodes = setOf(2L, 3L),
                windows = mapOf(2L to listOf(0L..20_000L), 1L to listOf(12_000L..20_000L)),
                network = rrNet,
            )
            val held1: Set<ApproachLockingResource> = setOf(ApproachLockingResource.Node(2L))
            val held2: Set<ApproachLockingResource> = setOf(ApproachLockingResource.Node(3L))
            val ops = object : RouteResOps<Unit, Unit, Unit> {
                override fun held(train: RouteResTrain) = if (train.id == 1L) held1 else held2
                override fun claim(train: RouteResTrain): RouteResClaim? = null
                override fun spacingDeadlock() = emptyMap<Long, Long>()
                override fun deadlock() = mapOf(1L to 2L, 2L to 1L)
                override fun trafficPlan() = Unit
                override fun currentTrafficWaitOther(train: RouteResTrain, plan: Unit): Long? = null
                override fun authority(train: RouteResTrain): RouteResAuthority<Unit>? = null
                override fun approachLimit(train: RouteResTrain, holding: Long, envelopes: Unit): Long? = null
                override fun followingCover(train: RouteResTrain, envelopes: Unit) = if (train.id == 1L) cov1 else cov2
                override fun trackHolders() = Unit
                override fun holder(cover: ApproachLockingCover, exceptTrainId: Long, holders: Unit): Long? {
                    val otherId = if (exceptTrainId == 1L) 2L else 1L
                    val otherHeld = if (otherId == 1L) held1 else held2
                    return if (otherHeld.any { it in cover }) otherId else null
                }

                override fun departureRequest(train: RouteResTrain, plan: Unit) = train
                override fun takingDeparture(departing: RouteResTrain) = RouteResTaken.Held(if (departing.id == 1L) 2L else 1L)
                override fun turnOwed(granted: RouteResTrain): Long? = null
                override fun isFollowing(granted: RouteResTrain) = false
                override fun envelopeCover(departing: RouteResTrain) = if (departing.id == 1L) cov1 else cov2
                override fun hasListedDepartures(departing: RouteResTrain) = false
            }
            for (bs in listOf(false, true)) {
                val w = RouteResWorld(rrNet, listOf(t1, t2), isTrafficControlEnabled = true, blockSections = bs)
                val waits = RouteReservationEngine.routeWaits(w, ops)
                val wStr = waits.joinToString(";") { "${it.train}->${it.holder}:c=${it.contested.size}:d=${it.isDeadlocked}" }
                val h1 = RouteReservationEngine.heldResources(w, 1L, ops).size
                val h2 = RouteReservationEngine.heldResources(w, 2L, ops).size
                val r1 = RouteReservationEngine.reservedResources(w, 1L).size
                val r2 = RouteReservationEngine.reservedResources(w, 2L).size
                val hold1 = RouteReservationEngine.trainHoldingRoute(w, 1L, ops) ?: -1L
                val hold2 = RouteReservationEngine.trainHoldingRoute(w, 2L, ops) ?: -1L
                val c1 = RouteReservationEngine.contestedResources(w, 1L, ops).size
                val c2 = RouteReservationEngine.contestedResources(w, 2L, ops).size
                val cCov1 = RouteReservationEngine.awaitedRouteCover(w, t1, Unit, ops)?.resources?.size ?: -1
                val cCov2 = RouteReservationEngine.awaitedRouteCover(w, t2, Unit, ops)?.resources?.size ?: -1
                lines += "RR|bs=$bs|t=36000|h=$h1,$h2|r=$r1,$r2|hold=$hold1,$hold2|c=$c1,$c2|cov=$cCov1,$cCov2|waits=[$wStr]"
            }
        }

        val text = lines.joinToString("\n") + "\n"
        assertEquals(219, lines.size)
        assertEquals("afec6c8a096d0aa47a88388845d6c43b42dfbea871a03a154cd16a52df7c99c9", sha256(text))
    }

    // endregion

    // region 3. Hand-worked edge-case & branch unit tests

    @Test
    fun trainPositionRejectsLegacyGridAndMalformedJson() {
        val valid = TrainPosition.OnEdge(InterlockingTraversal(7L, InterlockingDirection.BACKWARD), 128L)
        assertTrue(valid.isWellFormed)
        assertEquals("""{"onEdge":{"direction":"backward","edge":7,"offset":128}}""", encodeJson(valid))
        assertEquals(valid, TrainPosition.fromJson(encodeJson(valid)))
        // Unknown extra keys are ignored by Swift CodingKeys
        assertEquals(
            valid,
            TrainPosition.fromJson("""{"onEdge":{"direction":"backward","edge":7,"offset":128},"unknown":99}"""),
        )
        // Legacy grid keys are refused with Stage F3c message
        val atNodeErr = assertThrows(MultiRegionDecodingException::class.java) {
            TrainPosition.fromJson("""{"atNode":{"x":0,"y":0}}""")
        }
        assertTrue(atNodeErr.message!!.contains("Stage F3c"))
        val onLinkErr = assertThrows(MultiRegionDecodingException::class.java) {
            TrainPosition.fromJson("""{"onLink":true}""")
        }
        assertTrue(onLinkErr.message!!.contains("Stage F3c"))
        // Two known keys refused
        assertThrows(MultiRegionDecodingException::class.java) {
            TrainPosition.fromJson("""{"onEdge":{"edge":1,"direction":"forward","offset":0},"onLink":1}""")
        }
        // Edge < 1 and offset < 0 refused
        assertFalse(TrainPosition.OnEdge(InterlockingTraversal(0L, InterlockingDirection.FORWARD), 0L).isWellFormed)
        assertFalse(TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), -1L).isWellFormed)
        assertThrows(MultiRegionDecodingException::class.java) {
            TrainPosition.fromJson("""{"onEdge":{"edge":0,"direction":"forward","offset":0}}""")
        }
    }

    @Test
    fun timetableExecutionJsonAndFitsBoundaries() {
        val stops = listOf(
            TimetableExecStop(1L, GameTime(10), GameTime(20)),
            TimetableExecStop(2L, GameTime(100), GameTime(120)),
        )
        val pos = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 500L)
        val endedMove = TimetableExecMovement(edges = emptyList(), end = 500L)
        val midMove = TimetableExecMovement(edges = emptyList(), end = 600L)
        val multiEdgeMove = TimetableExecMovement(edges = listOf(2L), cursor = 0, end = 500L)

        assertTrue(TimetableExecution.WaitingAtStop(0, 0L).fits(stops, null, pos, endedMove))
        assertFalse(TimetableExecution.WaitingAtStop(0, 0L).fits(stops, null, pos, midMove))
        assertFalse(TimetableExecution.WaitingAtStop(0, 0L).fits(stops, null, pos, multiEdgeMove))
        // Travelling to stop 0 cycle 0 never fits; stop 0 cycle 1 fits when repeating
        assertFalse(TimetableExecution.TravellingToStop(0, 0L).fits(stops, 200L, pos, multiEdgeMove))
        assertTrue(TimetableExecution.TravellingToStop(0, 1L).fits(stops, 200L, pos, multiEdgeMove))
        assertFalse(TimetableExecution.TravellingToStop(0, 1L).fits(stops, null, pos, multiEdgeMove))
        // Cycle omitted in JSON when 0
        assertEquals("""{"phase":"waiting","stop":1}""", encodeJson(TimetableExecution.WaitingAtStop(1, 0L)))
        assertEquals("""{"cycle":3,"phase":"travelling","stop":0}""", encodeJson(TimetableExecution.TravellingToStop(0, 3L)))
        // Explicit null cycle rejected
        assertThrows(MultiRegionDecodingException::class.java) {
            TimetableExecution.fromJson("""{"phase":"waiting","stop":0,"cycle":null}""")
        }
    }

    @Test
    fun serviceRunCachingEqualitySaturationAndLimits() {
        val run = ServiceRun(
            start = GameTime(100L),
            length = 2_000_000L,
            seconds = 800L,
            limits = listOf(TrackSpeedLimit(200_000L, 400_000L, 80L)),
        )
        assertFalse(run.hasSolvedCurve)
        val solved = run.solving(RollingStockPerformance.HIGH_SPEED)
        assertTrue(solved.hasSolvedCurve)
        // Equality and hashCode ignore transient solved curve
        assertEquals(run, solved)
        assertEquals(run.hashCode(), solved.hashCode())
        // Delayed preserves solved cache and saturates at Long.MAX_VALUE
        val delayed = solved.delayed(4L)
        assertTrue(delayed.hasSolvedCurve)
        assertEquals(GameTime(104L), delayed.start)
        assertEquals(GameTime(904L), delayed.end)
        val nearMax = ServiceRun(GameTime(Long.MAX_VALUE - 5L), length = 1_000L, seconds = 100L)
        assertEquals(GameTime(Long.MAX_VALUE), nearMax.end)
        assertEquals(GameTime(Long.MAX_VALUE), nearMax.delayed(10L).start)
        // Distance across overflowed elapsed time returns length
        val curve = requireNotNull(solved.curve(RollingStockPerformance.HIGH_SPEED))
        assertEquals(0L, solved.distance(curve, GameTime(0L), GameTime(100L)))
        assertEquals(run.length, solved.distance(curve, GameTime(100L), GameTime(Long.MAX_VALUE)))
        // Decision 1061 approach kicks in for long high-speed run with spare time
        val plainLong = ServiceRun(GameTime(0L), length = 2_000_000L, seconds = 600L)
        val c = requireNotNull(plainLong.curve(RollingStockPerformance.HIGH_SPEED))
        assertTrue("expected approach-limited curve for 31 km HSR run with spare time", c is ServiceRunCurve.Limited)
    }

    @Test
    fun realisticOperationCacheClearAndNegativeClockEdgeCase() {
        val w0 = RealisticOpWorld(realisticOperation = false, now = GameTime(-100L))
        // No-op does not bump cache versions
        val wSame = RealisticOperationEngine.setRealisticOperation(w0, false)
        assertEquals(0, wSame.passengerPlanVersion)
        assertEquals(0, wSame.passengerRouteMemoVersion)
        assertEquals(0, wSame.routeMemoVersion)
        // Toggle bumps all three cache versions
        val wOn = RealisticOperationEngine.setRealisticOperation(w0, true)
        assertTrue(wOn.realisticOperation)
        assertEquals(1, wOn.passengerPlanVersion)
        assertEquals(1, wOn.passengerRouteMemoVersion)
        assertEquals(1, wOn.routeMemoVersion)
        // Dwell & terminal dwell rules
        val hsr = RealisticOpLine(performance = RollingStockPerformance.HIGH_SPEED)
        val hsrFreight = RealisticOpLine(performance = RollingStockPerformance.HIGH_SPEED, isFreight = true)
        val hsrCustom = RealisticOpLine(performance = RollingStockPerformance.HIGH_SPEED, dwellSeconds = 180L)
        assertEquals(60L, RealisticOperationEngine.dwellSeconds(w0, hsr))
        assertEquals(110L, RealisticOperationEngine.dwellSeconds(wOn, hsr))
        assertEquals(60L, RealisticOperationEngine.dwellSeconds(wOn, hsrFreight))
        assertEquals(180L, RealisticOperationEngine.dwellSeconds(w0, hsrCustom))
        assertEquals(120L, RealisticOperationEngine.terminalDwellSeconds(wOn, hsr))
        assertEquals(180L, RealisticOperationEngine.terminalDwellSeconds(wOn, hsrCustom))
        // Swift quirk #3: negative clock + Int64.max arrival overflows subtraction -> returns 1
        val train = RealisticOpTrain(listOf(RealisticOpStop(1L, GameTime(Long.MAX_VALUE), GameTime(Long.MAX_VALUE))))
        assertEquals(1L, RealisticOperationEngine.secondsToScheduledArrival(w0, train, 0, 0L))
    }

    /** Decision 2194: a train's platform is the one whose far end, the way it runs, its path ends at. */
    @Test
    fun aMirroredPlatformOfTheListIsNotTheTrainsOwn() {
        val low = EmptyRunPlatPlatform(2L, 2L, 2_000L, 6_000L)
        val high = EmptyRunPlatPlatform(2L, 2L, 14_000L, 18_000L)
        val other = EmptyRunPlatPlatform(2L, 3L, 2_000L, 6_000L)
        val net = EmptyRunPlatNetwork(
            track = InterlockingNetwork(
                nodes = listOf(
                    InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                    InterlockingNode(2L, listOf(InterlockingNodeEnd(1L, listOf(2L)), InterlockingNodeEnd(2L, listOf(1L)))),
                    InterlockingNode(3L, listOf(InterlockingNodeEnd(2L, listOf(3L)), InterlockingNodeEnd(3L, listOf(2L)))),
                    InterlockingNode(4L, listOf(InterlockingNodeEnd(3L, emptyList()))),
                ),
                edges = listOf(
                    InterlockingEdge(1L, 1L, 2L, 20_000L),
                    InterlockingEdge(2L, 2L, 3L, 20_000L),
                    InterlockingEdge(3L, 3L, 4L, 20_000L),
                ),
            ),
            platforms = listOf(low, high, other),
        )
        val ops = object : PlatformListOps {
            override fun routePreference(train: PlatformListTrain, from: Int, to: Int) =
                EmptyRunPlatRoutePreference(from = 0, to = 1, platform = high, alternates = listOf(other))

            override fun preferredPath(start: TrainPosition, preference: EmptyRunPlatRoutePreference, length: Long): EmptyRunPlatPath? = null
            override fun pathToBerths(start: TrainPosition, station: Long, length: Long, eligible: Set<EmptyRunPlatBerth>, keepingLeft: Boolean) = null
            override fun rerouted(candidate: PlatformListTrain, path: EmptyRunPlatPath, stop: Int, cycle: Long) = candidate
        }

        fun offList(from: InterlockingTraversal, edges: List<Long>, end: Long): EmptyRunPlatPlatform? {
            val train = PlatformListTrain(
                id = 1L,
                position = TrainPosition.OnEdge(from, 10_000L),
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1L, GameTime(0), GameTime(10)),
                    EmptyRunPlatScheduledStop(2L, GameTime(100), GameTime(120)),
                    EmptyRunPlatScheduledStop(1L, GameTime(200), GameTime(200)),
                ),
                execution = TimetableExecution.TravellingToStop(1, 0L),
                movement = TimetableExecMovement(rate = 100L, cursor = 0, edges = edges, end = end),
            )
            val world = PlatformListWorld(network = net, trains = listOf(train), isTrafficControlEnabled = true, keepLeft = false)
            return PlatformListEngine.offListPlatform(world, 1L, ops)?.platform
        }

        val eastward = InterlockingTraversal(1L, InterlockingDirection.FORWARD)
        assertEquals("eastward to the low platform", low, offList(eastward, listOf(2L), 6_000L))
        assertNull("eastward to the listed one", offList(eastward, listOf(2L), 18_000L))
        val westward = InterlockingTraversal(3L, InterlockingDirection.BACKWARD)
        assertEquals("westward to the low platform", low, offList(westward, listOf(2L), 18_000L))
        assertNull("westward to the listed one", offList(westward, listOf(2L), 6_000L))
        val onTheEdge = InterlockingTraversal(2L, InterlockingDirection.BACKWARD)
        assertEquals("on its last edge", low, offList(onTheEdge, emptyList(), 18_000L))
        assertNull("a path that does not go on from the train", offList(eastward, listOf(3L), 6_000L))
    }

    @Test
    fun stationExpansionRefusalOrderAndSignalStation() {
        val base = StationExpWorld(
            clock = GameTime(5L * 86_400L),
            stations = listOf(
                StationExpStation(1L),
                StationExpStation(2L, isDepot = true),
                StationExpStation(3L, isSignal = true),
                StationExpStation(4L, expansion = StationExpansion.HALL),
            ),
            passengers = listOf(StationExpPassengers(1L, lastFullDay = 5L, fullDays = 0b0000_1111L)),
            economy = GameEconomy(Money(1_000_000_000L)),
        )
        // Decision 2194: a signal station has no next expansion, as expandStation refuses it
        assertNull(StationExpansionEngine.nextStationExpansion(base, 3L))
        assertEquals(
            StationExpResult.Refused(StationExpRefusal.StationIsSignal(3L)),
            StationExpansionEngine.expandStation(base, 3L) { _, _ -> 200_000L },
        )
        assertNull(StationExpansionEngine.nextStationExpansion(base, 2L))
        assertEquals(
            StationExpResult.Refused(StationExpRefusal.StationIsDepot(2L)),
            StationExpansionEngine.expandStation(base, 2L) { _, _ -> 200_000L },
        )
        assertEquals(
            StationExpResult.Refused(StationExpRefusal.UnknownStation(99L)),
            StationExpansionEngine.expandStation(base, 99L) { _, _ -> 200_000L },
        )
        assertEquals(
            StationExpResult.Refused(StationExpRefusal.StationExpansionMaxedOut),
            StationExpansionEngine.expandStation(base, 4L) { _, _ -> 200_000L },
        )
        assertEquals(
            StationExpResult.Refused(StationExpRefusal.StationTooQuietToExpand(50_000L)),
            StationExpansionEngine.expandStation(base, 1L) { _, _ -> 49_999L },
        )
        assertEquals(
            StationExpResult.Refused(StationExpRefusal.InsufficientFunds(Money(3_000_000_000L), Money(1_000_000_000L))),
            StationExpansionEngine.expandStation(base, 1L) { _, _ -> 50_000L },
        )
    }

    @Test
    fun platformListKeepLeftAlternatesAndOwnDeparturesFallback() {
        val net = EmptyRunPlatNetwork(
            track = InterlockingNetwork(
                nodes = listOf(
                    InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                    InterlockingNode(2L, listOf(InterlockingNodeEnd(1L, listOf(2L)), InterlockingNodeEnd(2L, listOf(1L)))),
                    InterlockingNode(3L, listOf(InterlockingNodeEnd(2L, emptyList()))),
                ),
                edges = listOf(
                    InterlockingEdge(1L, 1L, 2L, 10_000L),
                    InterlockingEdge(2L, 2L, 3L, 10_000L),
                ),
            ),
            platforms = listOf(
                EmptyRunPlatPlatform(2L, 2L, 1_000L, 4_000L),
                EmptyRunPlatPlatform(2L, 2L, 5_000L, 9_000L),
            ),
        )
        val p1 = EmptyRunPlatPlatform(2L, 2L, 1_000L, 4_000L)
        val p2 = EmptyRunPlatPlatform(2L, 2L, 5_000L, 9_000L)
        val explicitWalkPref = EmptyRunPlatRoutePreference(
            from = 0,
            to = 1,
            tracks = listOf(InterlockingTraversal(1L, InterlockingDirection.FORWARD), InterlockingTraversal(2L, InterlockingDirection.FORWARD)),
            platform = p1,
            alternates = listOf(p2),
        )
        val train = PlatformListTrain(
            id = 1L,
            length = 2_000L,
            position = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 5_000L),
            timetable = listOf(
                EmptyRunPlatScheduledStop(1L, GameTime(0), GameTime(10)),
                EmptyRunPlatScheduledStop(2L, GameTime(60), GameTime(70)),
            ),
            execution = TimetableExecution.TravellingToStop(1, 0L),
        )
        var usedKeepLeftBerths = false
        val fallbackTrain = train.copy(id = 99L)
        val ops = object : PlatformListOps {
            override fun routePreference(train: PlatformListTrain, from: Int, to: Int) = explicitWalkPref
            override fun preferredPath(start: TrainPosition, preference: EmptyRunPlatRoutePreference, length: Long): EmptyRunPlatPath? = null
            override fun pathToBerths(
                start: TrainPosition,
                station: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>,
                keepingLeft: Boolean,
            ): EmptyRunPlatPath? {
                if (keepingLeft && eligible.any { it.offset == 9_000L }) {
                    usedKeepLeftBerths = true
                    return EmptyRunPlatPath(listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)), 9_000L, 14_000L)
                }
                return null
            }

            override fun rerouted(candidate: PlatformListTrain, path: EmptyRunPlatPath, stop: Int, cycle: Long) =
                candidate.copy(movement = TimetableExecMovement(edges = path.traversals.map { it.edge }, end = path.end))

            override fun ownDepartures(candidate: PlatformListTrain, stop: Int, cycle: Long) = listOf(fallbackTrain)
        }
        val worldKeepLeft = PlatformListWorld(net, listOf(train), isTrafficControlEnabled = true, keepLeft = true)
        val res = PlatformListEngine.listedDepartures(worldKeepLeft, train, ops)
        assertTrue(usedKeepLeftBerths)
        assertEquals(1, res?.size)
        assertEquals(9_000L, res?.first()?.movement?.end)

        // With keepLeft = false and preferredPath returning null -> empty listed -> falls back to ownDepartures (decision 1286)
        val fallback = PlatformListEngine.listedDepartures(worldKeepLeft.copy(keepLeft = false), train, ops)
        assertEquals(listOf(fallbackTrain), fallback)
        // With traffic control off -> null
        assertNull(PlatformListEngine.listedDepartures(worldKeepLeft.copy(isTrafficControlEnabled = false), train, ops))
    }

    @Test
    fun lineDrivenPartsBrokenReturnAndOneWayOverflowAccumulator() {
        val net = EmptyRunPlatNetwork(
            track = InterlockingNetwork(
                nodes = listOf(
                    InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                    InterlockingNode(2L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                ),
                edges = listOf(InterlockingEdge(1L, 1L, 2L, 10_000L)),
            ),
            platforms = listOf(
                EmptyRunPlatPlatform(1L, 1L, 1_000L, 3_000L),
                EmptyRunPlatPlatform(2L, 1L, 6_000L, 8_000L),
            ),
        )
        val line = LineDrivenLine(id = 1L, stops = listOf(1L, 2L))
        val world = LineDrivenWorld(network = net, lines = listOf(line))
        // Forward 0 -> 1 succeeds, return 1 -> 0 fails -> emits oneWay(out) and records broken return leg 1 -> 0!
        val ops = object : LineDrivenOps {
            override fun journey(line: LineDrivenLine, service: Int): LineDrivenJourney? = null
            override fun roundTrip(line: LineDrivenLine, calling: List<Int>, routes: List<EmptyRunPlatRoutePreference>): LineDrivenJourney? = null
            override fun linePath(
                line: LineDrivenLine,
                from: Int,
                to: Int,
                start: TrainPosition,
                length: Long,
                routes: List<EmptyRunPlatRoutePreference>,
            ): EmptyRunPlatPath? = if (from == 0 && to == 1) {
                EmptyRunPlatPath(emptyList(), end = 8_000L, distance = 5_000L)
            } else {
                null
            }
        }
        val res = LineDrivenPartsEngine.drivenParts(world, line, 0, ops)
        assertEquals(1, res.parts.journeys.size)
        assertTrue(res.parts.journeys[0].isRing)
        assertEquals(listOf(LineDrivenParts.Leg(from = 1, to = 0)), res.parts.broken)
        assertNotNull(res.arrivals[LineDrivenParts.Leg(from = 1, to = 0)])
        assertNull(LineDrivenPartsEngine.lineDrivenParts(world, 999L, null, ops))
        assertNull(LineDrivenPartsEngine.lineDrivenParts(world, 1L, 0, ops))
    }

    @Test
    fun routeReservationAllAwaitedBranchesFoulingAndClaims() {
        val span1 = ApproachLockingResource.Span(1L, 0L, 1_024L)
        val span2 = ApproachLockingResource.Span(2L, 0L, 1_024L)
        val node1 = ApproachLockingResource.Node(1L)
        val net = ApproachLockingNetwork(
            nodes = listOf(
                ApproachLockingNode(1L, listOf(ApproachLockingNodeEnd(1L, emptyList()))),
                ApproachLockingNode(2L, listOf(ApproachLockingNodeEnd(1L, emptyList()))),
                ApproachLockingNode(3L, listOf(ApproachLockingNodeEnd(2L, emptyList()))),
                ApproachLockingNode(4L, listOf(ApproachLockingNodeEnd(2L, emptyList()))),
            ),
            edges = listOf(
                ApproachLockingEdge(1L, 1L, 2L, 1_024L),
                ApproachLockingEdge(2L, 3L, 4L, 1_024L),
            ),
            foulingSpans = mapOf(span1 to setOf(span2), span2 to setOf(span1)),
        )
        val cover1 = ApproachLockingCover(nodes = emptySet(), windows = mapOf(1L to listOf(0L..1_024L)), network = net)
        val t1 = RouteResTrain(1L, TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L), listOf(node1))
        val t2 = RouteResTrain(2L, TrainPosition.OnEdge(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 0L))

        // Traffic control off -> spacingDeadlock sorted by train ID
        val offWorld = RouteResWorld(net, listOf(t1, t2), isTrafficControlEnabled = false, blockSections = false)
        val baseOps = object : RouteResOps<Unit, String, Unit> {
            override fun held(train: RouteResTrain) = if (train.id == 2L) setOf<ApproachLockingResource>(span2) else emptySet()
            override fun claim(train: RouteResTrain) = if (train.id == 2L) RouteResClaim(setOf(node1), setOf(span1)) else null
            override fun spacingDeadlock() = mapOf(2L to 1L, 1L to 2L)
            override fun deadlock() = emptyMap<Long, Long>()
            override fun trafficPlan() = Unit
            override fun currentTrafficWaitOther(train: RouteResTrain, plan: Unit): Long? = null
            override fun authority(train: RouteResTrain): RouteResAuthority<String>? = null
            override fun approachLimit(train: RouteResTrain, holding: Long, envelopes: String): Long? = null
            override fun followingCover(train: RouteResTrain, envelopes: String) = cover1
            override fun trackHolders() = Unit
            override fun holder(cover: ApproachLockingCover, exceptTrainId: Long, holders: Unit): Long? = null
            override fun departureRequest(train: RouteResTrain, plan: Unit): RouteResTrain? = null
            override fun takingDeparture(departing: RouteResTrain): RouteResTaken<RouteResTrain> = RouteResTaken.Held(2L)
            override fun turnOwed(granted: RouteResTrain): Long? = null
            override fun isFollowing(granted: RouteResTrain) = false
            override fun envelopeCover(departing: RouteResTrain) = cover1
            override fun hasListedDepartures(departing: RouteResTrain) = false
        }
        val offWaits = RouteReservationEngine.routeWaits(offWorld, baseOps)
        assertEquals(
            listOf(
                RouteWait(1L, 2L, emptyList(), true),
                RouteWait(2L, 1L, emptyList(), true),
            ),
            offWaits,
        )
        assertEquals(listOf(node1), RouteReservationEngine.reservedResources(offWorld, 1L))
        assertEquals(emptyList<ApproachLockingResource>(), RouteReservationEngine.reservedResources(offWorld, 99L))

        // Fouling + claim contested check: span1 fouls span2 (held by t2) AND is in t2's waiting claim
        val onWorld = offWorld.copy(isTrafficControlEnabled = true, blockSections = true)
        assertTrue(RouteReservationEngine.fouls(net, span1, setOf(span2)))
        assertEquals(
            listOf(span1),
            RouteReservationEngine.contested(onWorld, RouteResAwaited(2L, setOf(span1)), 1L, baseOps),
        )

        // Branch: holdsItsApproach suppresses wait when held >= approachLimit
        val approachHeldOps = object : RouteResOps<Unit, String, Unit> by baseOps {
            override fun authority(train: RouteResTrain) = RouteResAuthority(held = 5_000L, envelopes = "env")
            override fun approachLimit(train: RouteResTrain, holding: Long, envelopes: String) = 5_000L
            override fun holder(cover: ApproachLockingCover, exceptTrainId: Long, holders: Unit) = 2L
        }
        assertTrue(RouteReservationEngine.holdsItsApproach(onWorld, t1, approachHeldOps))
        assertNull(RouteReservationEngine.awaitedRoute(onWorld, 1L, approachHeldOps))
        assertNull(RouteReservationEngine.awaitedRouteCover(onWorld, t1, Unit, approachHeldOps))

        // Branch: listedDepartures != nil && taken == Held(2) with free default envelope -> (2, nil) and awaitedRouteCover == nil
        val listedOnlyOps = object : RouteResOps<Unit, String, Unit> by baseOps {
            override fun departureRequest(train: RouteResTrain, plan: Unit) = train
            override fun takingDeparture(departing: RouteResTrain) = RouteResTaken.Held(2L)
            override fun hasListedDepartures(departing: RouteResTrain) = true
        }
        assertEquals(RouteResAwaited(2L, null), RouteReservationEngine.awaitedRoute(onWorld, 1L, listedOnlyOps))
        assertNull(RouteReservationEngine.awaitedRouteCover(onWorld, t1, Unit, listedOnlyOps))

        // Branch: granted departure with turnOwed -> (2, nil)
        val turnOwedOps = object : RouteResOps<Unit, String, Unit> by baseOps {
            override fun departureRequest(train: RouteResTrain, plan: Unit) = train
            override fun takingDeparture(departing: RouteResTrain) = RouteResTaken.Granted(departing)
            override fun turnOwed(granted: RouteResTrain) = 2L
        }
        assertEquals(RouteResAwaited(2L, null), RouteReservationEngine.awaitedRoute(onWorld, 1L, turnOwedOps))
        assertNull(RouteReservationEngine.awaitedRouteCover(onWorld, t1, Unit, turnOwedOps))

        // Branch: scheduled traffic wait -> (2, nil)
        val scheduledOps = object : RouteResOps<Unit, String, Unit> by baseOps {
            override fun currentTrafficWaitOther(train: RouteResTrain, plan: Unit) = 2L
        }
        assertEquals(RouteResAwaited(2L, null), RouteReservationEngine.awaitedRoute(onWorld, 1L, scheduledOps))
        assertNull(RouteReservationEngine.awaitedRouteCover(onWorld, t1, Unit, scheduledOps))

        // TrackStretch value check
        val s = TrackStretch(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L, 512L)
        assertNotEquals(s, s.copy(to = 1_024L))
    }

    @Test
    fun trainRouteShortestTieBreakingAndStartIsDestination() {
        // Two equal-length paths: 0 -> 1 -> 3 (cost 2+2=4) and 0 -> 2 -> 3 (cost 1+3=4).
        // `next(0)` lists (1, 2) BEFORE (2, 1): step-by-step tie-break MUST pick [1, 3]!
        val graph = mapOf(
            0 to listOf(1 to 2L, 2 to 1L),
            1 to listOf(3 to 2L),
            2 to listOf(3 to 3L),
            3 to emptyList(),
        )
        assertEquals(listOf(1, 3), TrainRoute.shortest(0, { it == 3 }, { graph[it].orEmpty() }))
        // Start is already destination -> empty list
        assertEquals(emptyList<Int>(), TrainRoute.shortest(0, { it == 0 }, { graph[it].orEmpty() }))
        // Unreachable -> null
        assertNull(TrainRoute.shortest(0, { it == 99 }, { graph[it].orEmpty() }))
    }

    @Test
    fun trainRouteClosureRulesAndInvalidStarts() {
        val track = InterlockingNetwork(
            nodes = listOf(
                InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))),
                InterlockingNode(2L, listOf(InterlockingNodeEnd(1L, listOf(2L)), InterlockingNodeEnd(2L, listOf(1L)))),
                InterlockingNode(3L, listOf(InterlockingNodeEnd(2L, listOf(3L)), InterlockingNodeEnd(3L, listOf(2L)))),
                InterlockingNode(4L, listOf(InterlockingNodeEnd(3L, emptyList()))),
            ),
            edges = listOf(
                InterlockingEdge(1L, 1L, 2L, 1_000L),
                InterlockingEdge(2L, 2L, 3L, 1_000L),
                InterlockingEdge(3L, 3L, 4L, 1_000L),
            ),
        )
        val pos1 = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 500L)
        // Edge 2 closing: open start on edge 1 cannot enter edge 2
        val closingOnly = TrainRouteNetwork(track, closingEdges = setOf(2L))
        assertNull(TrainRouteEngine.route(closingOnly, pos1, 4L))
        // Both edge 1 and edge 2 closing: leaving closing edge 1 CAN enter closing edge 2 -> reaches 4
        val bothClosing = TrainRouteNetwork(track, closingEdges = setOf(1L, 2L))
        assertEquals(
            listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD), InterlockingTraversal(3L, InterlockingDirection.FORWARD)),
            TrainRouteEngine.route(bothClosing, pos1, 4L),
        )
        // Edge 2 closed even when edge 1 is closing: NEVER enters closed edge 2
        val closedMid = TrainRouteNetwork(track, closedEdges = setOf(2L), closingEdges = setOf(1L))
        assertNull(TrainRouteEngine.route(closedMid, pos1, 4L))
        // Off-track offset or unknown node -> null
        assertNull(TrainRouteEngine.route(TrainRouteNetwork(track), TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 1_001L), 2L))
        assertNull(TrainRouteEngine.route(TrainRouteNetwork(track), TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), -1L), 2L))
        assertNull(TrainRouteEngine.route(TrainRouteNetwork(track), pos1, 99L))
    }

    @Test
    fun railwaySnapshotPortalsBodyPathAndWholeTrainPlatformBoundaries() {
        val n1 = RailwaySnapNode(1L, WorldCoordinate(0L, 0L, 0L), listOf(InterlockingNodeEnd(1L, emptyList())))
        val n2 = RailwaySnapNode(2L, WorldCoordinate(20_000L, 0L, 0L), listOf(InterlockingNodeEnd(1L, listOf(2L)), InterlockingNodeEnd(2L, listOf(1L))))
        val n3 = RailwaySnapNode(3L, WorldCoordinate(40_000L, 0L, 0L), listOf(InterlockingNodeEnd(2L, emptyList())))
        val e1 = RailwaySnapEdge(
            id = 1L, from = 1L, to = 2L, length = 20_000L, structure = TrackProfileStructure.AUTOMATIC,
            sections = listOf(RailwaySnapSection(TrackProfileSectionKind.SURFACE, 10), RailwaySnapSection(TrackProfileSectionKind.TUNNEL, 10)),
        )
        val e2 = RailwaySnapEdge(id = 2L, from = 2L, to = 3L, length = 20_000L, structure = TrackProfileStructure.BRIDGE)
        val plat = EmptyRunPlatPlatform(1L, 2L, 5_000L, 15_000L)
        val net = RailwaySnapNetwork(listOf(n1, n2, n3), listOf(e1, e2), listOf(plat))
        val tInside = RailwaySnapTrain(1L, TrainPosition.OnEdge(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 12_000L), emptyList(), 4_000L)
        val tOverhang = RailwaySnapTrain(2L, TrainPosition.OnEdge(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 12_000L), emptyList(), 8_000L)
        val tWithTrail = RailwaySnapTrain(3L, TrainPosition.OnEdge(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 12_000L), listOf(1L), 4_000L)
        val tOneCar = RailwaySnapTrain(4L, TrainPosition.OnEdge(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 10_000L), emptyList(), 0L)
        val world = RailwaySnapWorld(net, listOf(tInside, tOverhang, tWithTrail, tOneCar))

        // Node 2 joins e1 (tunnel at node 2) and e2 (bridge at node 2) -> tunnel portal!
        assertFalse(RailwaySnapshotEngine.isTunnelPortal(world, 1L))
        assertTrue(RailwaySnapshotEngine.isTunnelPortal(world, 2L))
        assertFalse(RailwaySnapshotEngine.isTunnelPortal(world, 3L))
        assertFalse(RailwaySnapshotEngine.isTunnelPortal(world, 99L))
        assertNull(RailwaySnapshotEngine.trackAlignment(world, 99L))
        assertEquals(listOf(plat), RailwaySnapshotEngine.trackPlatformsAlongWholeTrain(world, 1L))
        assertEquals(emptyList<EmptyRunPlatPlatform>(), RailwaySnapshotEngine.trackPlatformsAlongWholeTrain(world, 2L))
        assertEquals(emptyList<EmptyRunPlatPlatform>(), RailwaySnapshotEngine.trackPlatformsAlongWholeTrain(world, 3L))
        assertEquals(listOf(WorldCoordinate(30_000L, 0L, 0L)), RailwaySnapshotEngine.bodyPath(world, 4L))
        assertEquals(emptyList<WorldCoordinate>(), RailwaySnapshotEngine.bodyPath(world, 99L))
    }

    @Test
    fun stationExpansionFullDayWindowAndEnumBoundaries() {
        assertTrue(StationExpansion.CONCOURSE < StationExpansion.HALL)
        assertNull(StationExpansion.HALL.next)
        assertEquals(StationExpansion.CONCOURSE, StationExpansion.fromJson("1"))
        assertEquals(StationExpansion.HALL, StationExpansion.fromJson("2"))
        assertThrows(MultiRegionDecodingException::class.java) { StationExpansion.fromJson("0") }
        assertThrows(MultiRegionDecodingException::class.java) { StationExpansion.fromJson("3") }
        // Bit 0..6 are inside the 7-day window; bit 7 (day - 7) is outside!
        val pax = StationExpPassengers(station = 1L, lastFullDay = 10L, fullDays = 0b1000_0000L)
        assertEquals(0L, pax.fullDayCount(endingOn = 10L, window = StationExpansion.FULL_DAYS_WINDOW))
        val paxAll7 = StationExpPassengers(station = 1L, lastFullDay = 10L, fullDays = 0b0111_1111L)
        assertEquals(7L, paxAll7.fullDayCount(endingOn = 10L, window = StationExpansion.FULL_DAYS_WINDOW))
        // Future lastFullDay > endingOn -> 0
        assertEquals(0L, paxAll7.fullDayCount(endingOn = 9L, window = StationExpansion.FULL_DAYS_WINDOW))
        // Day 0 -> stationExpansionPeople always returns 0 without calling commercePeople
        val day0World = StationExpWorld(clock = GameTime(86_399L))
        assertEquals(0L, StationExpansionEngine.stationExpansionPeople(day0World, 1L) { _, _ -> 999_999L })
    }

    @Test
    fun platformListMostTrainsAtOnceEdgeCases() {
        val emptyNet = EmptyRunPlatNetwork(InterlockingNetwork(emptyList(), emptyList()))
        // Zero-dwell simultaneous arrivals count as 2 (due to max(end, start + 1))
        val t1 = PlatformListTrain(
            id = 1L,
            timetable = listOf(EmptyRunPlatScheduledStop(1L, GameTime(100), GameTime(100))),
            execution = TimetableExecution.WaitingAtStop(0),
        )
        val t2 = PlatformListTrain(
            id = 2L,
            timetable = listOf(EmptyRunPlatScheduledStop(1L, GameTime(100), GameTime(100))),
            execution = TimetableExecution.WaitingAtStop(0),
        )
        // Departure at exact second another arrives -> ends (-1) sort before starts (+1), so peak is 1
        val t3 = PlatformListTrain(
            id = 3L,
            timetable = listOf(EmptyRunPlatScheduledStop(2L, GameTime(100), GameTime(160))),
            execution = TimetableExecution.WaitingAtStop(0),
        )
        val t4 = PlatformListTrain(
            id = 4L,
            timetable = listOf(EmptyRunPlatScheduledStop(2L, GameTime(160), GameTime(220))),
            execution = TimetableExecution.WaitingAtStop(0),
        )
        // Int64.max start wraps `start + 1` to Long.MIN_VALUE -> span (MAX, MAX) -> count 0
        val tMax = PlatformListTrain(
            id = 5L,
            timetable = listOf(EmptyRunPlatScheduledStop(3L, GameTime(Long.MAX_VALUE), GameTime(Long.MAX_VALUE))),
            execution = TimetableExecution.WaitingAtStop(0),
        )
        val line = PlatformListLine(id = 1L, trains = listOf(1L, 2L, 3L, 4L, 5L))
        val world = PlatformListWorld(emptyNet, listOf(t1, t2, t3, t4, tMax), listOf(line))
        assertEquals(2, PlatformListEngine.mostTrainsAtOnce(world, 1L, 1L))
        assertEquals(1, PlatformListEngine.mostTrainsAtOnce(world, 2L, 1L))
        assertEquals(0, PlatformListEngine.mostTrainsAtOnce(world, 3L, 1L))
        assertEquals(0, PlatformListEngine.mostTrainsAtOnce(world, 1L, 999L))
    }

    @Test
    fun serviceRunPerformanceValidityAndCurveHelpers() {
        assertTrue(ServiceRunEngine.isPerformanceValid(RollingStockPerformance.STANDARD))
        assertTrue(ServiceRunEngine.isPerformanceValid(RollingStockPerformance.HIGH_SPEED))
        assertTrue(ServiceRunEngine.isPerformanceHighSpeed(RollingStockPerformance.HIGH_SPEED))
        assertTrue(ServiceRunEngine.isPerformanceHighSpeed(RollingStockPerformance.HIGH_SPEED.copy(topSpeed = 250L)))
        assertFalse(ServiceRunEngine.isPerformanceHighSpeed(RollingStockPerformance.STANDARD))
        assertFalse(ServiceRunEngine.isPerformanceValid(RollingStockPerformance(0L, 1_000L, 100L)))
        assertFalse(
            ServiceRunEngine.isPerformanceValid(
                RollingStockPerformance(1_000L, 1_000L, 100L, coast = RollingStockPerformance.Coast(1_000L, 500L)),
            ),
        )
        assertTrue(ServiceRunCurve.fits(10_000L, 60_000L, RollingStockPerformance.STANDARD))
        assertFalse(ServiceRunCurve.fits(100_000L, 1_000L, RollingStockPerformance.STANDARD))
        // LineDrivenJourney.roundTripMinutes rounding up
        val pos = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L)
        assertEquals(0L, LineDrivenJourney(pos, emptyList(), 0L).roundTripMinutes)
        assertEquals(1L, LineDrivenJourney(pos, emptyList(), 60L).roundTripMinutes)
        assertEquals(2L, LineDrivenJourney(pos, emptyList(), 61L).roundTripMinutes)
    }

    // endregion
}
