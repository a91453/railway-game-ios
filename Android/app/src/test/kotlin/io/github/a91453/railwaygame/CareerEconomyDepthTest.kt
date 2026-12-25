package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2143: [CareerGoalEngine], [EconomyDepthEngine] and [GameEconomy]
 * against GameCore's `Economy/CareerGoal.swift`, `Economy/EconomyDepth.swift`
 * and `Economy/GameEconomy.swift`.
 *
 * The constants and JSON keys are read from the Swift sources, and the code of
 * the three files is locked (comments and white space aside), so a change to
 * them turns this red until the port follows. The long run in
 * [everyLineIsTheLineSwiftWrote] is what the three Swift files themselves
 * printed for the same rules, numbers, JSON and commands: compiled as they
 * are, with Swift 6.4.4, beside a stand-in for the parts of `GameWorld` they
 * read, and the same seeded draws. Its count and SHA-256 are below.
 */
class CareerEconomyDepthTest {
    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val careerSource: String by lazy { repository("Sources/GameCore/Economy/CareerGoal.swift") }
    private val depthSource: String by lazy { repository("Sources/GameCore/Economy/EconomyDepth.swift") }
    private val economySource: String by lazy { repository("Sources/GameCore/Economy/GameEconomy.swift") }

    /** The SHA-256 of Swift code without its comments and white space. */
    private fun codeLock(code: String): String =
        MessageDigest.getInstance("SHA-256").digest(code.replace(Regex("//.*"), "").replace(Regex("\\s+"), "").encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    /** The count of [lines] and the SHA-256 of them all, each ended by a new line. */
    private fun digest(lines: List<String>): String {
        val hash = MessageDigest.getInstance("SHA-256")
        for (line in lines) hash.update((line + "\n").encodeToByteArray())
        return "${lines.size} " + hash.digest().joinToString("") { "%02x".format(it) }
    }

    private fun json(value: MultiRegionEncodable?): String = value?.let(MultiRegionJson::encode) ?: "nil"

    private fun <T : MultiRegionEncodable> decoded(text: String, decode: (JsonValue) -> T): String =
        try {
            json(decode(MultiRegionJson.parse(text)))
        } catch (_: MultiRegionDecodingException) {
            "error"
        }

    private fun <T> decodedOrNull(text: String, decode: (JsonValue) -> T): T? =
        try {
            decode(MultiRegionJson.parse(text))
        } catch (_: MultiRegionDecodingException) {
            null
        }

    private fun day(day: Long, second: Long = 0L) = GameTime(day * GameTime.SECONDS_PER_DAY + second)

    // region The Swift sources

    @Test
    fun theSwiftCodeIsTheCodeThisPortFollows() {
        assertEquals(
            mapOf(
                "CareerGoal.swift" to "7d08544997ab12a271f3f263e7f04ccc1e0f4d64fd1c308f468e4f6120f6d0ee",
                "EconomyDepth.swift" to "085375e1a17109f7463a1bbab6fd8413e199edc3f2d3a89f17c7f073528361f1",
                "GameEconomy.swift" to "df15e13e622d46be763098092345438bb29a641aa091f3e89419be24b37c800d",
            ),
            mapOf(
                "CareerGoal.swift" to codeLock(careerSource),
                "EconomyDepth.swift" to codeLock(depthSource),
                "GameEconomy.swift" to codeLock(economySource),
            ),
        )
    }

    @Test
    fun constantsAreThoseOfTheSwiftSources() {
        for (line in listOf(
            "public static let defaultPopulationTarget: Int64 = 1_000_000\n",
            "public static let defaultEquityTarget = Money(300_000_000_000)\n",
            "public static let defaultProfitableLineCount = 3\n",
            "public static let maximumProfitableLineCount = 100\n",
            "(1...GameWorld.maximumAccrued).contains(count)",
            "(1...GameWorld.maximumAccrued).contains(amount.amount)",
            "(1...Self.maximumProfitableLineCount).contains(minimumLines)",
            "return (railwayMuseum?.exhibits.count ?? 0) >= Tourism.exhibitsCounted",
            "let evaluatedDay = day ?? (dayIndex(of: clock.now) - 1)",
        )) assertTrue(line, careerSource.contains(line))
        assertEquals(1_000_000L, CareerGoal.DEFAULT_POPULATION_TARGET)
        assertEquals(Money(300_000_000_000L), CareerGoal.DEFAULT_EQUITY_TARGET)
        assertEquals(3L, CareerGoal.DEFAULT_PROFITABLE_LINE_COUNT)
        assertEquals(100L, CareerGoal.MAXIMUM_PROFITABLE_LINE_COUNT)

        for (line in listOf(
            "public static let climbFactor: Int64 = 10\n",
            "public static let maximumClimbPermille: Int64 = 500\n",
            "public static let punctualityTrips: Int64 = 20\n",
            "public static let punctualityBonuses: [(punctuality: Int64, share: Int64)] = [(990, 50), (950, 30)]\n",
            "public static let maximumPunctualityBonus: Money = 10_000_000\n",
            "public static let regionMultipliers: ClosedRange<Int64> = 1...4\n",
            "return min(maximumClimbPermille, climbFactor * climb * 1_000 / distance)",
            "distance + distance * climbPermille / 1_000",
            "let punctuality = (trips - late) * 1_000 / trips",
            "GameWorld.roundedDollars(fares.amount * share, over: 100 * 1_000)",
            "Money(min(total.amount + amount.amount, maximumAccrued / 100 * 100))",
        )) assertTrue(line, depthSource.contains(line))
        assertEquals(10L, EconomyDepthRules.CLIMB_FACTOR)
        assertEquals(500L, EconomyDepthRules.MAXIMUM_CLIMB_PERMILLE)
        assertEquals(20L, EconomyDepthRules.PUNCTUALITY_TRIPS)
        assertEquals(listOf(EconDepthPunctualityStep(990L, 50L), EconDepthPunctualityStep(950L, 30L)), EconomyDepthRules.PUNCTUALITY_BONUSES)
        assertEquals(Money(10_000_000L), EconomyDepthRules.MAXIMUM_PUNCTUALITY_BONUS)
        assertEquals(1L..4L, EconomyDepthRules.REGION_MULTIPLIERS)

        for (line in listOf(
            "public static let trackPricingLength: Int64 = 1_024\n",
            "public static let standard = ConstructionCosts(track: 3_000, station: 150_000, train: 600_000)\n",
            "unlimitedFunds || amount <= .zero || amount <= balance",
            "balance = GameWorld.pricingBalance",
        )) assertTrue(line, economySource.contains(line))
        assertEquals(1_024L, GameEconConstructionCosts.TRACK_PRICING_LENGTH)
        assertEquals(WorldRuleConstructionCosts(Money(3_000L), Money(150_000L), Money(600_000L)), GameEconConstructionCosts.STANDARD)

        val operations = repository("Sources/GameCore/Economy/Operations.swift")
        assertTrue(operations.contains("static let maximumAccrued: Int64 = 1 << 50\n"))
        assertTrue(operations.contains("static let maximumHourly: Int64 = 1 << 40\n"))
        assertTrue(operations.contains("public static let pricingBalance = Money(1 << 60)\n"))
        assertTrue(operations.contains("Money(CompanyAccounts.floorDivide(2 * numerator + denominator, 2 * denominator) * 100)"))
        assertTrue(repository("Sources/GameCore/Passenger/Tourism.swift").contains("public static let exhibitsCounted = 12\n"))
        assertEquals(1L shl 50, CareerGoalEngine.MAXIMUM_ACCRUED)
        assertEquals(12, CareerGoalEngine.EXHIBITS_COUNTED)
        assertEquals(Money(1L shl 60), GameEconomy.PRICING_BALANCE)
        assertEquals(1L shl 50, GovernmentContracts.MAXIMUM_ACCRUED)
        assertEquals(1L shl 40, GovernmentContracts.MAXIMUM_COUNT)
    }

    @Test
    fun jsonKeysAreThoseOfTheSwiftSources() {
        fun keys(source: String, after: String): Set<String> {
            val named = source.substringAfter(after).substringBefore("}")
            return Regex("""case ([\w, ]+)""").findAll(named).flatMap { it.groupValues[1].split(", ") }.map { it.trim() }.toSet()
        }
        fun members(value: MultiRegionEncodable): Set<String> = (value.toJson() as JsonValue.Object).members.keys

        val goals = listOf(
            CareerGoal.Population(1L), CareerGoal.Equity(Money(1L)), CareerGoal.FullMuseum,
            CareerGoal.AllLinesProfitable(1L), CareerGoal.AcquireAllRealLines,
        )
        assertEquals(keys(careerSource, "extension CareerGoal: Codable {"), goals.flatMap(::members).toSet())
        assertEquals(keys(careerSource, "private enum Kind: String, Codable {"), CareerGoalKind.entries.map { it.rawValue }.toSet())
        assertEquals(
            keys(careerSource, "extension CareerGoalState: Codable {"),
            members(CareerGoalState(CareerGoal.FullMuseum, achievedDay = 1L, creditsShown = true)),
        )

        val contract = GovernmentContract(id = 1L, kind = GovernmentContractKind.AIRPORT_LINK, airport = 1L, reward = Money(100L), offeredDay = 0L)
        val full = EconomyDepth(
            seed = 1u, regionMultiplier = 1L, startedDay = 0L, offer = contract, active = listOf(contract),
            results = listOf(GovernmentContractResult(contract, true, 0L)), owed = Money(100L), paid = Money(100L),
            punctualityPaid = Money(100L), airportDepartures = mapOf(1L to 1L), servedAirports = setOf(1L), offeredAirports = setOf(1L),
        )
        assertEquals(keys(depthSource, "extension EconomyDepth: Codable {"), members(full))
        assertEquals(setOf("nextID", "regionMultiplier", "seed", "startedDay"), members(EconomyDepth(1u, 1L, 0L)))

        assertEquals(
            keys(economySource, "extension ConstructionCosts {"),
            (GameEconConstructionCosts.toJson(WorldRuleConstructionCosts(Money(1L), Money(1L), Money(1L), Money(1L))) as JsonValue.Object).members.keys,
        )
        assertEquals(keys(economySource, "extension GameEconomy: Codable {"), members(GameEconomy(Money(1L), unlimitedFunds = true)))
    }

    // endregion

    // region Rules on values

    @Test
    fun theClimbIsCappedAndNeverTakesAway() {
        assertEquals(0L, EconomyDepthRules.climbPermille(-1L, 100L))
        assertEquals(0L, EconomyDepthRules.climbPermille(5L, 0L))
        assertEquals(10L, EconomyDepthRules.climbPermille(1L, 1_000L))
        assertEquals(499L, EconomyDepthRules.climbPermille(4_999L, 100_160L))
        assertEquals(500L, EconomyDepthRules.climbPermille(50L, 1_000L))
        assertEquals("beyond the cap nothing is multiplied", 500L, EconomyDepthRules.climbPermille(Long.MAX_VALUE, Long.MAX_VALUE))
        assertThrows("where Swift traps", ArithmeticException::class.java) {
            EconomyDepthRules.climbPermille(1L shl 60, Long.MAX_VALUE)
        }
        assertEquals(1_500L, EconomyDepthRules.billedDistance(1_000L, 500L))
        assertEquals(1_000L, EconomyDepthRules.billedDistance(1_000L, 0L))
        assertEquals(1L, EconomyDepthRules.billedDistance(1L, 999L))
    }

    @Test
    fun punctualityPaysAShareOfTheFaresUpToALimit() {
        val fares = Money(2_000_000L)
        assertEquals("too few trips", Money.ZERO, EconomyDepthRules.punctualityBonus(fares, 19L, 0L, 1L))
        assertEquals("5% at 99%", Money(100_000L), EconomyDepthRules.punctualityBonus(fares, 100L, 1L, 1L))
        assertEquals("3% at 95%", Money(60_000L), EconomyDepthRules.punctualityBonus(fares, 100L, 5L, 1L))
        assertEquals("nothing below 95%", Money.ZERO, EconomyDepthRules.punctualityBonus(fares, 100L, 6L, 1L))
        assertEquals("no fares", Money.ZERO, EconomyDepthRules.punctualityBonus(Money.ZERO, 100L, 0L, 1L))
        assertEquals("the limit", Money(10_000_000L), EconomyDepthRules.punctualityBonus(Money(1L shl 45), 100L, 0L, 1L))
        assertEquals("the region's limit", Money(40_000_000L), EconomyDepthRules.punctualityBonus(Money(1L shl 45), 100L, 0L, 4L))
        assertEquals("half up to whole dollars", Money(100L), EconomyDepthRules.punctualityBonus(Money(1_000L), 20L, 0L, 1L))
        assertEquals(Money.ZERO, EconomyDepthRules.punctualityBonus(Money(999L), 20L, 0L, 1L))
    }

    @Test
    fun aCareerGoalIsReachedOnceAndStaysReached() {
        val line = CareerGoalLine(1L, assignedTrains = listOf(7L))
        fun book(profit: Long, onDay: Long) = LineAccounts(
            lines = listOf(LineRecords(1L, listOf(LineDay(onDay, LineTally(fareRevenue = Money(maxOf(profit, 0L)), operatingCost = Money(maxOf(-profit, 0L))))))),
        )
        val world = CareerGoalWorld(now = day(10L, 5L), lines = listOf(line), lineAccounts = book(100L, 9L))
        val goal = CareerGoal.AllLinesProfitable(1L)
        val state = (CareerGoalEngine.setGoal(goal) as CareerGoalOutcome.Done).state
        assertEquals(CareerGoalLineSummary(1, 1), CareerGoalEngine.profitableOperatingLineSummary(world))
        assertSame("not reached yet: credits wait", state, CareerGoalEngine.markCreditsShown(state))
        val reached = CareerGoalEngine.judgeMidnight(state, world, 9L)
        assertEquals(CareerGoalState(goal, achievedDay = 9L), reached)
        val losing = world.copy(lineAccounts = book(-100L, 9L))
        assertEquals("reached stays reached", reached, CareerGoalEngine.judgeMidnight(reached, losing, 10L))
        assertNull(CareerGoalEngine.judgeMidnight(state, losing, 9L)!!.achievedDay)
        assertEquals("a freight line does not count", CareerGoalLineSummary(0, 0),
            CareerGoalEngine.profitableOperatingLineSummary(world.copy(lines = listOf(line.copy(isFreight = true)))))
        assertEquals("without the accounts none is profitable", CareerGoalLineSummary(0, 1),
            CareerGoalEngine.profitableOperatingLineSummary(world.copy(lineAccounts = null)))
        val shown = CareerGoalEngine.markCreditsShown(reached)!!
        assertTrue(shown.creditsShown)
        assertSame(shown, CareerGoalEngine.markCreditsShown(shown))
        assertEquals(CareerGoalOutcome.InvalidScenario, CareerGoalEngine.setGoal(CareerGoal.Population(0L)))
        assertEquals(CareerGoalOutcome.Done(null), CareerGoalEngine.setGoal(null))
    }

    @Test
    fun allRealLinesAreJudgedOnlyWithTheCatalogsCount() {
        val state = CareerGoalState(CareerGoal.AcquireAllRealLines)
        val world = CareerGoalWorld(now = day(4L, 100L), acquiredRailway = true)
        assertEquals(state, CareerGoalEngine.judgeMidnight(state, world, 3L))
        assertEquals(state, CareerGoalEngine.judgeRealLines(state, world, 1L))
        assertEquals(state, CareerGoalEngine.judgeRealLines(state, world.copy(acquiredRailway = false), 0L))
        assertEquals(CareerGoalState(CareerGoal.AcquireAllRealLines, achievedDay = 4L), CareerGoalEngine.judgeRealLines(state, world, 0L))
        val other = CareerGoalState(CareerGoal.FullMuseum)
        assertSame("only that goal", other, CareerGoalEngine.judgeRealLines(other, world.copy(museumExhibits = 12), 0L))
    }

    @Test
    fun theSwitchClampsTheMultiplierAndKeepsAWorldThatHasItOn() {
        val on = EconomyDepthEngine.setEnabled(null, true, day(3L, 7L), seed = 9u, regionMultiplier = 99L)
        assertEquals(EconDepthSwitch(EconomyDepth(9u, 4L, 3L), dropsExpress = false), on)
        assertSame(on.state, EconomyDepthEngine.setEnabled(on.state, true, day(5L), seed = 1u).state)
        assertEquals(EconDepthSwitch(null, dropsExpress = true), EconomyDepthEngine.setEnabled(on.state, false, day(5L)))
        assertEquals(EconDepthSwitch(null, dropsExpress = false), EconomyDepthEngine.setEnabled(null, false, day(5L)))
        assertEquals(1L, EconomyDepthEngine.setEnabled(null, true, day(0L), regionMultiplier = -3L).state!!.regionMultiplier)
    }

    @Test
    fun theExtrasAreNothingWhileBothAreAsInANewWorld() {
        assertNull(EconDepthWorldExtras.make(null, WorldRuleModifiers.STANDARD))
        val depth = EconomyDepth(1u, 1L, 0L)
        val extras = EconDepthWorldExtras.make(depth, WorldRuleModifiers.STANDARD)
        assertNotNull(extras)
        assertEquals(extras, EconDepthWorldExtras.make(depth.copy(), WorldRuleModifiers.STANDARD))
        assertEquals(extras.hashCode(), EconDepthWorldExtras.make(depth.copy(), WorldRuleModifiers.STANDARD).hashCode())
        assertFalse(extras == EconDepthWorldExtras.make(depth.copy(seed = 2u), WorldRuleModifiers.STANDARD))
    }

    @Test
    fun theMidnightPaysPunctualityThenTheMonthsContracts() {
        val accounts = LineAccounts(
            lines = listOf(
                LineRecords(1L, listOf(LineDay(30L, LineTally(fareRevenue = Money(2_000_000L), trips = 100L, lateTrips = 1L)))),
                LineRecords(2L, listOf(LineDay(30L, LineTally(fareRevenue = Money(2_000_000L), trips = 100L, lateTrips = 0L)))),
            ),
        )
        val lines = listOf(EconDepthLine(1L), EconDepthLine(2L, isFreight = true))
        val depth = EconomyDepth(1u, 2L, 0L, owed = Money(5_000L), airportDepartures = mapOf(3L to 4L))
        val world = GovernmentContractsWorld(now = day(30L, 100L).seconds)
        // Day 30 ends January: February begins, so what the contracts earned is paid.
        val settled = EconomyDepthEngine.settle(depth, lines, accounts, world, 30L)
        assertEquals(listOf(Money(100_000L), Money(5_000L)), settled.subsidies)
        assertEquals(
            depth.copy(owed = Money.ZERO, paid = Money(5_000L), punctualityPaid = Money(100_000L), airportDepartures = emptyMap()),
            settled.state,
        )
        val midMonth = EconomyDepthEngine.settle(depth, lines, accounts, world, 29L)
        assertEquals("no record of day 29", emptyList<Money>(), midMonth.subsidies)
        assertEquals(Money(5_000L), midMonth.state!!.owed)
        assertEquals(EconDepthSettlement(null, emptyList()), EconomyDepthEngine.settle(null, lines, accounts, world, 30L))
        assertEquals(depth, depth.withContracts(depth.contracts))
    }

    @Test
    fun spendingRefusesWhatTheBalanceDoesNotCover() {
        val economy = GameEconomy(Money(1_000L))
        assertEquals(GameEconSpendOutcome.Done(GameEconomy(Money(400L))), economy.spend(Money(600L)))
        assertEquals(GameEconSpendOutcome.InsufficientFunds(Money(1_001L), Money(1_000L)), economy.spend(Money(1_001L)))
        val red = GameEconomy(Money(-5L))
        assertEquals("nothing is always paid", GameEconSpendOutcome.Done(red), red.spend(Money.ZERO))
        val unlimited = economy.copy(unlimitedFunds = true)
        assertEquals(GameEconSpendOutcome.Done(unlimited), unlimited.spend(Money(1L shl 50)))
        assertSame(unlimited, unlimited.earn(Money(5L)))
        assertSame(unlimited, unlimited.settled(Money(-5L)))
        assertEquals(Money(-200L), economy.settled(Money(-1_200L)).balance)
        assertEquals(GameEconomy.PRICING_BALANCE, economy.fundedForPricing().balance)
        assertThrows(IllegalArgumentException::class.java) { economy.spend(Money(-1L)) }
        assertThrows(IllegalArgumentException::class.java) { economy.earn(Money(-1L)) }
        assertThrows(ArithmeticException::class.java) { GameEconomy(Money(Long.MAX_VALUE)).earn(Money(1L)) }
    }

    // endregion

    // region What the Swift files themselves print

    /** The seeded draws the Swift harness made: a 64-bit LCG, the high bits taken. */
    private class Draws(private var state: Long) {
        fun next(n: Long): Long {
            state = state * 6_364_136_223_846_793_005L + 1_442_695_040_888_963_407L
            return (state ushr 33) % n
        }
    }

    private class Freight(var hasExpress: Boolean, var loadedHour: Long?, var drops: Int = 0)

    @Test
    fun everyLineIsTheLineSwiftWrote() {
        val lines = swiftLines()
        assertEquals("climb 1 2000 5", lines.first { it.startsWith("climb 1 2000 ") })
        assertEquals("punctual 20000000000 100 1 1 10000000", lines.first { it.startsWith("punctual 20000000000 100 1 1 ") })
        assertEquals("accrued 1125899906842600 100 1125899906842600", lines.first { it.startsWith("accrued 1125899906842600 100 ") })
        assertEquals(
            """decodeGoal {"kind":"population"} -> error""",
            lines.first { it.startsWith("""decodeGoal {"kind":"population"}""") },
        )
        assertEquals("18490 e3247bea2244a2c60784682cbc90b9103464edf04a9d9bd2515b9cbac688fcfe", digest(lines))
    }

    private fun swiftLines(): List<String> {
        val out = mutableListOf<String>()
        fun emit(line: String) {
            out += line
        }

        // 1. The rules

        val climbs = listOf(-5L, 0L, 1L, 2L, 7L, 49L, 50L, 51L, 99L, 100L, 101L, 999L, 1_000L, 64_000L, 1L shl 40, 1L shl 49)
        val distances = listOf(-1L, 0L, 1L, 10L, 100L, 1_000L, 1_999L, 2_000L, 2_001L, 20_000L, 64_000L, 1L shl 41, 1L shl 50, Long.MAX_VALUE)
        for (c in climbs) for (d in distances) emit("climb $c $d ${EconomyDepthRules.climbPermille(c, d)}")

        val billedDistances = listOf(0L, 1L, 7L, 999L, 1_000L, 1_001L, 64_000L, 123_457L, 1L shl 40)
        val permilles = listOf(0L, 1L, 7L, 333L, 499L, 500L)
        for (d in billedDistances) for (p in permilles) emit("billed $d $p ${EconomyDepthRules.billedDistance(d, p)}")

        val fares = listOf(
            -100L, 0L, 1L, 49L, 50L, 99L, 100L, 12_345L, 2_000_000L, 199_999_999L, 200_000_000L, 200_000_010L,
            20_000_000_000L, 20_000_000_010L, 1L shl 45,
        )
        val tripCounts = listOf(0L, 19L, 20L, 21L, 100L, 1_000L)
        val lates = listOf(0L, 1L, 2L, 5L, 10L, 11L, 50L, 1_000L)
        for (f in fares) for (t in tripCounts) for (l in lates) for (r in listOf(1L, 2L, 4L)) {
            emit("punctual $f $t $l $r ${EconomyDepthRules.punctualityBonus(Money(f), t, l, r).amount}")
        }

        val max = 1L shl 50
        val totals = listOf(0L, 100L, 12_300L, max - 200L, max / 100 * 100 - 100L, max / 100 * 100)
        val amounts = listOf(0L, 100L, 5_000L, 1L shl 40, 1L shl 50)
        for (t in totals) for (a in amounts) emit("accrued $t $a ${EconomyDepthEngine.accrued(Money(t), Money(a)).amount}")

        // 2. Career goals, fixed

        val goals = listOf(
            CareerGoal.Population(0L), CareerGoal.Population(1L), CareerGoal.Population(1_000_000L), CareerGoal.Population(max),
            CareerGoal.Population(max + 1), CareerGoal.Population(-1L),
            CareerGoal.Equity(Money(0L)), CareerGoal.Equity(Money(1L)), CareerGoal.Equity(CareerGoal.DEFAULT_EQUITY_TARGET),
            CareerGoal.Equity(Money(max)), CareerGoal.Equity(Money(max + 1)), CareerGoal.Equity(Money(-5L)),
            CareerGoal.FullMuseum,
            CareerGoal.AllLinesProfitable(0L), CareerGoal.AllLinesProfitable(1L), CareerGoal.AllLinesProfitable(3L),
            CareerGoal.AllLinesProfitable(100L), CareerGoal.AllLinesProfitable(101L), CareerGoal.AllLinesProfitable(-1L),
            CareerGoal.AcquireAllRealLines,
        )
        for (goal in goals) {
            emit("goal ${json(goal)} ${goal.isValid}")
            val before = CareerGoalState(CareerGoal.FullMuseum, achievedDay = 0L, creditsShown = true)
            when (val outcome = CareerGoalEngine.setGoal(goal)) {
                is CareerGoalOutcome.Done -> emit("set ${json(outcome.state)}")
                CareerGoalOutcome.InvalidScenario -> emit("set invalid ${json(before)}")
            }
        }
        emit("cleared ${json((CareerGoalEngine.setGoal(null) as CareerGoalOutcome.Done).state)}")

        run {
            val now = day(10L, 5L)
            val crafted = listOf(
                CareerGoalState(CareerGoal.FullMuseum),
                CareerGoalState(CareerGoal.FullMuseum, achievedDay = 10L),
                CareerGoalState(CareerGoal.FullMuseum, achievedDay = 11L),
                CareerGoalState(CareerGoal.FullMuseum, achievedDay = 0L),
                CareerGoalState(CareerGoal.FullMuseum, achievedDay = -1L),
                CareerGoalState(CareerGoal.FullMuseum, creditsShown = true),
                CareerGoalState(CareerGoal.AcquireAllRealLines, achievedDay = 4L, creditsShown = true),
                CareerGoalState(CareerGoal.Population(0L)),
                CareerGoalState(CareerGoal.Equity(Money(-1L)), achievedDay = 11L),
                CareerGoalState(CareerGoal.AllLinesProfitable(101L), achievedDay = 3L),
            )
            for (s in crafted) {
                emit("problem ${json(s)} ${CareerGoalEngine.problem(s, now) ?: "nil"}")
                emit("mark ${json(CareerGoalEngine.markCreditsShown(s))}")
            }
            emit("mark nil ${json(CareerGoalEngine.markCreditsShown(null))} ${CareerGoalEngine.problem(null, now) ?: "nil"}")
        }

        val goalDecodes = listOf(
            """{"kind":"population","count":42}""",
            """{"kind":"population"}""",
            """{"kind":"equity","amount":300000000000}""",
            """{"kind":"equity","amount":-7}""",
            """{"kind":"fullMuseum"}""",
            """{"kind":"fullMuseum","count":3}""",
            """{"kind":"allLinesProfitable","minimumLines":3}""",
            """{"kind":"allLinesProfitable","minimumLines":"3"}""",
            """{"kind":"acquireAllRealLines"}""",
            """{"kind":"museum"}""",
            """{"count":3}""",
            """{"kind":"population","count":null}""",
            """{"kind":3}""",
            """[1]""",
        )
        for (text in goalDecodes) emit("decodeGoal $text -> ${decoded(text, CareerGoal::fromJson)}")
        val stateDecodes = listOf(
            """{"goal":{"kind":"fullMuseum"}}""",
            """{"goal":{"kind":"fullMuseum"},"achievedDay":5}""",
            """{"goal":{"kind":"fullMuseum"},"achievedDay":null,"creditsShown":null}""",
            """{"goal":{"kind":"fullMuseum"},"achievedDay":5,"creditsShown":true}""",
            """{"goal":{"kind":"fullMuseum"},"creditsShown":false}""",
            """{"goal":{"kind":"fullMuseum"},"creditsShown":true}""",
            """{"goal":{"kind":"fullMuseum"},"creditsShown":"yes"}""",
            """{"achievedDay":5}""",
            """{"goal":{"kind":"population","count":9},"achievedDay":"5"}""",
            """{"goal":{"kind":"population","count":9},"achievedDay":-4}""",
            """{"goal":null}""",
        )
        for (text in stateDecodes) emit("decodeState $text -> ${decoded(text, CareerGoalState::fromJson)}")

        // 3. Career goals in play

        val rng = Draws(2_143L)
        val pool: List<CareerGoal?> = listOf(
            CareerGoal.Population(1_000_000L), CareerGoal.Population(500_000L), CareerGoal.Equity(CareerGoal.DEFAULT_EQUITY_TARGET),
            CareerGoal.Equity(Money(1L)), CareerGoal.FullMuseum, CareerGoal.AllLinesProfitable(1L), CareerGoal.AllLinesProfitable(3L),
            CareerGoal.AcquireAllRealLines, CareerGoal.Population(0L), CareerGoal.AllLinesProfitable(101L), null,
        )
        val metGoals = pool.filterNotNull()
        for (scenario in 0 until 300) {
            var now = GameTime((rng.next(30L) + 3L) * 86_400L + rng.next(86_400L))
            var residents = rng.next(2_000_000L)
            var equity = Money(rng.next(600_000_000_000L) - 100_000_000_000L)
            var museum: Int? = if (rng.next(3L) == 0L) null else rng.next(15L).toInt()
            val lineCount = rng.next(6L)
            val start = GameTime.floorDivide(now.seconds, 86_400L)
            val careerLines = mutableListOf<CareerGoalLine>()
            val books = mutableListOf<LineRecords>()
            for (i in 0 until lineCount) {
                val id = i + 1
                val isFreight = rng.next(5L) == 0L
                val trains = rng.next(3L)
                careerLines += CareerGoalLine(id, isFreight, (0 until trains).toList())
                if (rng.next(5L) == 0L) continue
                val days = mutableListOf<LineDay>()
                for (d in (start - 3)..(start - 1)) {
                    if (rng.next(4L) == 0L) continue
                    val fare = rng.next(10_000L) * 100
                    val cost = rng.next(10_000L) * 100
                    days += LineDay(d, LineTally(fareRevenue = Money(fare), operatingCost = Money(cost)))
                }
                books += LineRecords(id, days)
            }
            val accounts = if (rng.next(4L) == 0L) null else LineAccounts(lines = books)
            val acquiredRailway = rng.next(3L) == 2L
            var state: CareerGoalState? = null
            fun world() = CareerGoalWorld(now, residents, equity, museum, careerLines, accounts, acquiredRailway)
            emit("scenario $scenario")
            repeat(10) {
                val today = GameTime.floorDivide(now.seconds, 86_400L)
                when (rng.next(6L)) {
                    0L -> {
                        val goal = pool[rng.next(pool.size.toLong()).toInt()]
                        when (val outcome = CareerGoalEngine.setGoal(goal)) {
                            is CareerGoalOutcome.Done -> {
                                state = outcome.state
                                emit("set ok")
                            }
                            CareerGoalOutcome.InvalidScenario -> emit("set invalid")
                        }
                    }
                    1L -> {
                        state = CareerGoalEngine.markCreditsShown(state)
                        emit("mark")
                    }
                    2L -> {
                        val remaining = rng.next(3L)
                        state = CareerGoalEngine.judgeRealLines(state, world(), remaining)
                        emit("judgeReal $remaining")
                    }
                    3L -> {
                        val d = today - rng.next(3L)
                        state = CareerGoalEngine.judgeMidnight(state, world(), d)
                        emit("judge $d")
                    }
                    4L -> {
                        now = GameTime(now.seconds + rng.next(2 * 86_400L))
                        emit("advance ${now.seconds}")
                    }
                    else -> {
                        residents += rng.next(500_000L)
                        equity += Money(rng.next(200_000_000_000L))
                        museum = museum?.let { it + 1 }
                        emit("grow $residents ${equity.amount} ${museum ?: -1}")
                    }
                }
                val w = world()
                val s = CareerGoalEngine.profitableOperatingLineSummary(w)
                val s2 = CareerGoalEngine.profitableOperatingLineSummary(w, today - 2)
                val met = metGoals.joinToString(",") { goal ->
                    listOf(null, 0L, 1L).joinToString("") { if (CareerGoalEngine.isMet(goal, w, remainingAcquirableRealLines = it)) "1" else "0" } +
                        (if (CareerGoalEngine.isMet(goal, w, endingWith = today - 2)) "1" else "0")
                }
                emit("  ${json(state)} ${CareerGoalEngine.problem(state, now) ?: "nil"} ${s.profitable}/${s.operating} ${s2.profitable}/${s2.operating} $met")
            }
        }

        // 4. The deeper economy in play

        val tripChoices = listOf(0L, 19L, 20L, 25L, 50L, 100L, 200L, 1_000L)
        for (scenario in 0 until 300) {
            var now = GameTime((25L + rng.next(10L)) * 86_400L + rng.next(86_400L))
            val stationCount = rng.next(5L) + 1
            val stations = mutableListOf<EconDepthStation>()
            for (i in 0 until stationCount) {
                val heights = mutableListOf<Long?>()
                val platformCount = rng.next(3L)
                repeat(platformCount.toInt()) { heights += if (rng.next(4L) == 0L) null else rng.next(5_000L) }
                val x = rng.next(200_000L) - 100_000L
                val y = rng.next(200_000L) - 100_000L
                stations += EconDepthStation(i + 1, x, y, heights)
            }
            val stationIDs = stations.map { it.id }.toSet()
            val lineCount = rng.next(4L) + 1
            val start = GameTime.floorDivide(now.seconds, 86_400L)
            val depthLines = mutableListOf<EconDepthLine>()
            val books = mutableListOf<LineRecords>()
            for (i in 0 until lineCount) {
                val id = i + 1
                depthLines += EconDepthLine(id, isFreight = rng.next(4L) == 0L)
                val days = mutableListOf<LineDay>()
                for (d in (start - 2)..(start + 12)) {
                    if (rng.next(3L) == 0L) continue
                    val fare = if (rng.next(4L) == 0L) 0L else rng.next(5_000_000L) * 100
                    val trips = tripChoices[rng.next(8L).toInt()]
                    val late = if (rng.next(4L) == 0L) 0L else rng.next(minOf(trips, 20L) + 1)
                    days += LineDay(d, LineTally(fareRevenue = Money(fare), trips = trips, lateTrips = late))
                }
                books += LineRecords(id, days)
            }
            val accounts = if (rng.next(5L) == 0L) null else LineAccounts(lines = books)
            var freight: Freight? = null
            if (rng.next(2L) == 0L) {
                val express = rng.next(2L) == 0L
                val loaded = if (rng.next(3L) == 0L) null else GameTime.floorDivide(now.seconds, 3_600L) + rng.next(3L) - 1
                freight = Freight(express, loaded)
            }
            var depth: EconomyDepth? = null
            emit("depth $scenario")
            repeat(14) {
                val today = GameTime.floorDivide(now.seconds, 86_400L)
                when (rng.next(7L)) {
                    0L -> {
                        val enabled = rng.next(3L) != 0L
                        val seed = rng.next(1_000L)
                        val multiplier = rng.next(7L) - 1
                        val switched = EconomyDepthEngine.setEnabled(depth, enabled, now, seed.toUInt(), multiplier)
                        depth = switched.state
                        if (switched.dropsExpress) {
                            freight?.let {
                                it.hasExpress = false
                                it.loadedHour = null
                                it.drops += 1
                            }
                        }
                        emit("switch $enabled $seed $multiplier drops=${freight?.drops ?: -1}")
                    }
                    1L -> {
                        val a = rng.next(stationCount + 1) + 1
                        val b = rng.next(stationCount + 1) + 1
                        val height = EconomyDepthEngine.platformRailHeight(stations.firstOrNull { it.id == a })
                        emit("climb $a $b ${EconomyDepthEngine.climbPermille(depth, stations, a, b)} ${height ?: "nil"}")
                    }
                    2L -> {
                        val id = rng.next(lineCount + 1) + 1
                        val d = today - rng.next(3L)
                        val bonus = EconomyDepthEngine.punctualityBonus(depth, depthLines.firstOrNull { it.id == id }, accounts, d)
                        emit("bonus $id $d ${bonus.amount}")
                    }
                    3L -> {
                        depth?.let { kept ->
                            val owed = Money(if (rng.next(4L) == 0L) -100L else rng.next(1_000L) * 100)
                            val station = rng.next(stationCount + 1) + 1
                            depth = kept.copy(owed = owed, airportDepartures = kept.airportDepartures + (station to rng.next(3L)))
                        }
                        emit("seed")
                    }
                    4L -> {
                        val time = now.seconds
                        val settled = EconomyDepthEngine.settle(depth, depthLines, accounts, GovernmentContractsWorld(now = time), today)
                        depth = settled.state
                        now = GameTime((today + 1) * 86_400L + rng.next(3_600L))
                        emit("settle $today ${settled.subsidies.joinToString(",") { "$today:$time:${it.amount}" }}")
                    }
                    5L -> {
                        depth?.let { kept ->
                            depth = when (rng.next(4L)) {
                                0L -> kept.copy(paid = Money(if (rng.next(3L) == 0L) 150L else 1L shl 50))
                                1L -> kept.copy(punctualityPaid = Money(if (rng.next(3L) == 0L) -100L else (1L shl 50) / 100 * 100))
                                else -> kept.copy(servedAirports = kept.servedAirports + rng.next(5L))
                            }
                        }
                        emit("tweak")
                    }
                    else -> {
                        now = GameTime(now.seconds + rng.next(30_000L))
                        emit("advance ${now.seconds}")
                    }
                }
                val problem = EconomyDepthEngine.problem(
                    depth, now, stationIDs,
                    hasExpress = freight?.hasExpress == true,
                    expressLoadedHours = freight?.let { listOf(it.loadedHour) }.orEmpty(),
                )
                emit("  ${json(depth)} ${depth != null} ${problem ?: "nil"}")
            }
        }

        // 5. The deeper economy, fixed

        val depthDecodes = listOf(
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":4,"owed":500,"paid":1200,"punctualityPaid":300,"airportDepartures":[[5,40],[2,3]],"servedAirports":[3,1,3],"offeredAirports":[2]}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1,"airportDepartures":[[2,40]]}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1,"airportDepartures":[[2,0]]}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1,"airportDepartures":[[5,40,1]]}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1,"airportDepartures":[[5,40],[5,2]]}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1,"airportDepartures":[[5]]}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1,"airportDepartures":[[5,null]]}""",
            """{"seed":-1,"regionMultiplier":2,"startedDay":3,"nextID":1}""",
            """{"seed":4294967296,"regionMultiplier":2,"startedDay":3,"nextID":1}""",
            """{"seed":4294967295,"regionMultiplier":2,"startedDay":3,"nextID":1}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3}""",
            """{"regionMultiplier":2,"startedDay":3,"nextID":1}""",
            """{"seed":7,"regionMultiplier":2,"startedDay":3,"nextID":1,"owed":null,"active":null,"airportDepartures":null,"servedAirports":null}""",
            """{"seed":7,"regionMultiplier":9,"startedDay":3,"nextID":0}""",
            """{"seed":7,"regionMultiplier":0,"startedDay":3,"nextID":1}""",
            """{"seed":7,"regionMultiplier":4,"startedDay":6,"nextID":1}""",
            """{"seed":7,"regionMultiplier":4,"startedDay":5,"nextID":1,"owed":150}""",
            """{"seed":7,"regionMultiplier":4,"startedDay":5,"nextID":1,"paid":-100}""",
            """{"seed":7,"regionMultiplier":4,"startedDay":5,"nextID":1,"punctualityPaid":1125899906842700}""",
            """{"seed":7,"regionMultiplier":4,"startedDay":5,"nextID":1,"airportDepartures":[[2,1099511627777]]}""",
            """{"seed":7,"regionMultiplier":4,"startedDay":5,"nextID":1,"airportDepartures":[[2,1099511627776]]}""",
        )
        for (text in depthDecodes) {
            emit("decodeDepth $text -> ${decoded(text, EconomyDepth::fromJson)}")
            val depth = decodedOrNull(text, EconomyDepth::fromJson) ?: continue
            for (loaded in listOf(null, 122L, 123L)) {
                val problem = EconomyDepthEngine.problem(depth, day(5L, 7_200L), setOf(2L), hasExpress = true, expressLoadedHours = listOf(loaded))
                emit("  problem ${problem ?: "nil"}")
            }
        }
        for (express in listOf(false, true)) {
            emit("noDepth $express ${EconomyDepthEngine.problem(null, GameTime.ZERO, emptySet(), hasExpress = express) ?: "nil"}")
        }
        run {
            emit("noFreight ${EconomyDepthEngine.problem(null, GameTime.ZERO, emptySet()) ?: "nil"}")
            val now = day(3L)
            val on = EconomyDepthEngine.setEnabled(null, true, now, 99u, 3L).state
            emit("on ${json(on)}")
            val again = EconomyDepthEngine.setEnabled(on, true, now, 5u, 1L).state
            emit("again ${json(again)}")
            val off = EconomyDepthEngine.setEnabled(again, false, now).state
            emit("off ${json(off)} ${EconDepthWorldExtras.make(off, WorldRuleModifiers.STANDARD) == null}")
            emit("offAgain ${json(EconomyDepthEngine.setEnabled(off, false, now).state)}")
        }

        // 6. The player's finances

        for (balance in listOf(-500L, 0L, 100L, 1_000L)) {
            for (unlimited in listOf(false, true)) {
                val e = GameEconomy(Money(balance), unlimitedFunds = unlimited)
                for (amount in listOf(-1L, 0L, 1L, 100L, 1_000L, 1_001L)) {
                    emit("afford $balance $unlimited $amount ${e.canAfford(Money(amount))}")
                }
            }
        }
        var economy = GameEconomy(
            Money(5_000L),
            WorldRuleConstructionCosts(Money(3_000L), Money(150_000L), Money(600_000L), Money(rng.next(2L) * 20_000L)),
        )
        emit("economy ${json(economy)}")
        repeat(400) {
            when (rng.next(6L)) {
                0L, 1L -> {
                    val amount = Money(rng.next(3_000L))
                    when (val outcome = economy.spend(amount)) {
                        is GameEconSpendOutcome.Done -> {
                            economy = outcome.economy
                            emit("spend ${amount.amount} ok")
                        }
                        is GameEconSpendOutcome.InsufficientFunds -> emit("spend insufficient ${outcome.required.amount} ${outcome.available.amount}")
                    }
                }
                2L -> {
                    val amount = Money(rng.next(2_000L))
                    economy = economy.earn(amount)
                    emit("earn ${amount.amount}")
                }
                3L -> {
                    val amount = Money(rng.next(4_000L) - 2_000L)
                    economy = economy.settled(amount)
                    emit("settle ${amount.amount}")
                }
                4L -> {
                    economy = economy.copy(unlimitedFunds = !economy.unlimitedFunds)
                    emit("unlimited ${economy.unlimitedFunds}")
                }
                else -> if (rng.next(10L) == 0L) {
                    economy = economy.fundedForPricing()
                    emit("fund")
                } else {
                    emit("noop")
                }
            }
            emit("  ${json(economy)}")
        }
        emit("standard ${MultiRegionJson.encode(GameEconConstructionCosts.toJson(GameEconConstructionCosts.STANDARD))} ${GameEconConstructionCosts.TRACK_PRICING_LENGTH}")
        emit("withCar ${MultiRegionJson.encode(GameEconConstructionCosts.toJson(WorldRuleConstructionCosts(Money(1L), Money(2L), Money(3L), Money(4L))))}")
        val economyDecodes = listOf(
            """{"balance":100,"costs":{"track":3000,"station":150000,"train":600000}}""",
            """{"balance":-100,"costs":{"track":3000,"station":150000,"train":600000,"car":0},"unlimitedFunds":false}""",
            """{"balance":100,"costs":{"track":3000,"station":150000,"train":600000,"car":5000},"unlimitedFunds":true}""",
            """{"balance":100,"costs":{"track":-1,"station":150000,"train":600000}}""",
            """{"balance":100,"costs":{"track":1,"station":-150000,"train":600000}}""",
            """{"balance":100,"costs":{"track":1,"station":150000,"train":-1}}""",
            """{"balance":100,"costs":{"track":1,"station":150000,"train":600000,"car":-1}}""",
            """{"balance":100,"costs":{"track":1,"station":150000,"train":600000,"car":null}}""",
            """{"balance":100,"costs":{"track":1,"station":150000}}""",
            """{"balance":100,"costs":{"track":1,"station":1,"train":1},"unlimitedFunds":null}""",
            """{"costs":{"track":1,"station":1,"train":1}}""",
            """{"balance":100}""",
            """{"balance":100,"costs":{"track":0,"station":0,"train":0,"car":0},"unlimitedFunds":"yes"}""",
        )
        for (text in economyDecodes) emit("decodeEconomy $text -> ${decoded(text, GameEconomy::fromJson)}")
        return out
    }

    // endregion
}
