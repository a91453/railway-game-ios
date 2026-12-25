package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2137: [GovernmentContractsEngine] against GameCore's
 * `Economy/GovernmentContracts.swift`. The contract tests of
 * `EconomyDepthTests.swift` with the same numbers, the committed golden
 * scenario and save read as they are, the constants read from the Swift
 * sources, and digests of the answers the Swift rules themselves gave.
 */
class GovernmentContractsEngineTest {
    // region A small world: Low (1) and High (2), 1,250 m apart, line Hill (1) between them

    private val low = 1L
    private val high = 2L
    private val hill = 1L
    private val day = GovernmentContracts.SECONDS_PER_DAY
    private val ruralReward = Money(900_000_000)
    private val lowReward = Money(1_500_000_000)
    private val electric = GovernmentContractsPerformance(1456, 4320, 130)
    private val standard = GovernmentContractsPerformance(1500, 2500, 110)

    private fun train(id: Long, code: String? = null, performance: GovernmentContractsPerformance = standard) =
        GovernmentContractsTrain(id, code, performance)

    /** Line Hill losing [loss] cents on each of days [days]. */
    private fun line(days: LongRange = 0L..400L, loss: Long = 16_133_000, trains: List<Long> = listOf(1)) = GovernmentContractsLine(
        id = hill,
        stops = listOf(low, high),
        trains = trains,
        days = days.map { GovernmentContractsLineDay(it, Money(-loss)) },
    )

    private fun world(
        today: Long = 0,
        lines: List<GovernmentContractsLine> = listOf(line()),
        trains: List<GovernmentContractsTrain> = listOf(train(1)),
        residents: Pair<Long, Long> = 0L to 0L,
        airports: List<GovernmentContractsAirport> = emptyList(),
        assets: List<GovernmentContractsAsset> = emptyList(),
    ) = GovernmentContractsWorld(
        now = today * day,
        lines = lines,
        trains = trains,
        stations = listOf(
            GovernmentContractsStation(low, 20_000, 100_000, residents = residents.first),
            GovernmentContractsStation(high, 100_000, 100_000, residents = residents.second),
        ),
        airports = airports,
        assets = assets,
    )

    private fun airport(yearly: Long = 10_000_000, id: Long = 1) =
        GovernmentContractsAirport(id, 100_000, 106_400, dailyPassengers = 1_000, destinationsYearlyPassengers = listOf(yearly))

    private fun state(multiplier: Long = 1, startedDay: Long = 0, seed: UInt = 7u) =
        GovernmentContractsState(seed = seed, regionMultiplier = multiplier, startedDay = startedDay)

    /** With a contract in hand, taken on day [taken]. */
    private fun GovernmentContractsState.hand(
        kind: GovernmentContractKind,
        reward: Money = ruralReward,
        taken: Long = 0,
        change: (GovernmentContract) -> GovernmentContract = { it },
    ): GovernmentContractsState {
        val isLink = kind == GovernmentContractKind.AIRPORT_LINK
        val contract = GovernmentContract(
            nextID, kind, line = if (isLink) null else hill, airport = if (isLink) 1 else null,
            reward = reward, offeredDay = taken, acceptedAt = taken * day,
        )
        return copy(active = active + change(contract), nextID = nextID + 1)
    }

    /** With the only contract in hand changed. */
    private fun GovernmentContractsState.with(change: (GovernmentContract) -> GovernmentContract) = copy(active = listOf(change(active.single())))

    private fun done(outcome: GovernmentContractsOutcome): GovernmentContractsState = (outcome as GovernmentContractsOutcome.Done).state

    private fun runs(count: Long): (GovernmentContract) -> GovernmentContract = { it.copy(runsToday = count) }

    private val clean: (GovernmentContract) -> GovernmentContract = { it.copy(otherToday = true) }

    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    // endregion

    // region The rules' numbers

    @Test
    fun theConstantsAreTheSwiftOnes() {
        val source = swift("Sources/GameCore/Economy/GovernmentContracts.swift")
        fun constant(name: String, text: String = source): Long {
            val match = Regex("""static let $name(?:: \w+)? = ([0-9_]+)(?: << ([0-9]+))?\n""").find(text)
            assertNotNull("$name was not found", match)
            val (value, shift) = match!!.destructured
            return value.replace("_", "").toLong() shl (shift.toIntOrNull() ?: 0)
        }
        val numbers = mapOf(
            "capacity" to GovernmentContracts.CAPACITY.toLong(),
            "keptResults" to GovernmentContracts.KEPT_RESULTS.toLong(),
            "cooldownDays" to GovernmentContracts.COOLDOWN_DAYS,
            "ruralLossDays" to GovernmentContracts.RURAL_LOSS_DAYS,
            "ruralRuns" to GovernmentContracts.RURAL_RUNS,
            "ruralShortDays" to GovernmentContracts.RURAL_SHORT_DAYS,
            "ruralLossPercent" to GovernmentContracts.RURAL_LOSS_PERCENT,
            "ruralDailyLimit" to GovernmentContracts.RURAL_DAILY_LIMIT.amount,
            "ruralLimit" to GovernmentContracts.RURAL_LIMIT.amount,
            "linkDepartures" to GovernmentContracts.LINK_DEPARTURES,
            "linkResidents" to GovernmentContracts.LINK_RESIDENTS,
            "linkBase" to GovernmentContracts.LINK_BASE.amount,
            "linkCentsPerPassenger" to GovernmentContracts.LINK_CENTS_PER_PASSENGER,
            "linkLimit" to GovernmentContracts.LINK_LIMIT.amount,
            "lowEmissionTrains" to GovernmentContracts.LOW_EMISSION_TRAINS.toLong(),
            "lowEmissionPercent" to GovernmentContracts.LOW_EMISSION_PERCENT,
            "lowEmissionFloor" to GovernmentContracts.LOW_EMISSION_FLOOR.amount,
            "lowEmissionLimit" to GovernmentContracts.LOW_EMISSION_LIMIT.amount,
        )
        for ((name, value) in numbers) assertEquals(name, constant(name), value)
        val declared = Regex("""public static let (\w+)""").findAll(source).map { it.groupValues[1] }.toSet()
        assertEquals("every constant is ported", declared, numbers.keys + "ruralPeople")
        assertTrue(source.contains("public static let ruralPeople = CityRequests.settlementPeople\n"))
        assertEquals(constant("settlementPeople", swift("Sources/GameCore/Economy/Requests.swift")), GovernmentContracts.RURAL_PEOPLE)
        val operations = swift("Sources/GameCore/Economy/Operations.swift")
        assertEquals(constant("maximumHourly", operations), GovernmentContracts.MAXIMUM_COUNT)
        assertEquals(constant("maximumAccrued", operations), GovernmentContracts.MAXIMUM_ACCRUED)
        assertEquals(constant("catchmentRadius", swift("Sources/GameCore/City/Land.swift")), GovernmentContracts.CATCHMENT_RADIUS)
    }

    @Test
    fun theKindsAndTheirDaysAreTheSwiftOnes() {
        val source = swift("Sources/GameCore/Economy/GovernmentContracts.swift")
        val kinds = source.substringAfter("enum GovernmentContractKind").substringBefore("}")
        assertEquals(
            Regex("""case (\w+)""").findAll(kinds).map { it.groupValues[1] }.toList(),
            GovernmentContractKind.entries.map { it.rawValue },
        )
        fun table(function: String): Map<String, Long?> =
            Regex("""case \.(\w+): (\w+)""").findAll(source.substringAfter("static func $function(of kind").substringBefore("\n    }"))
                .associate { it.groupValues[1] to it.groupValues[2].toLongOrNull() }
        assertEquals(table("days"), GovernmentContractKind.entries.associate { it.rawValue to GovernmentContracts.days(it) })
        assertEquals(table("daysInARow"), GovernmentContractKind.entries.associate { it.rawValue to GovernmentContracts.daysInARow(it) })
    }

    @Test
    fun theRuralSubsidyIsLimitedByTheDayAndInAll() {
        fun subsidy(dollars: Long, earned: Long = 0, multiplier: Long = 1) =
            GovernmentContracts.ruralSubsidy(Money(dollars * 100), Money(earned * 100), multiplier)
        assertEquals("10,000.5, half up", Money(1_000_100), subsidy(20_001))
        assertEquals("a day in the black earns nothing", Money.ZERO, subsidy(-5_000))
        assertEquals(Money.ZERO, subsidy(0))
        assertEquals("at most NT$50,000 a day", Money(5_000_000), subsidy(120_000))
        assertEquals(Money(6_000_000), subsidy(120_000, multiplier = 2))
        assertEquals("NT$10,000 left of NT$9 million", Money(1_000_000), subsidy(120_000, earned = 8_990_000))
        assertEquals(Money.ZERO, subsidy(120_000, earned = 9_000_000))
        assertEquals("never taken back", Money.ZERO, subsidy(120_000, earned = 9_500_000))
    }

    @Test
    fun aLinkPaysByTheAirportsYear() {
        fun reward(passengers: Long, multiplier: Long = 1) = GovernmentContracts.linkReward(passengers, multiplier)
        assertEquals("NT$3 million", Money(300_000_000), reward(0))
        assertEquals("and NT$0.2 for each", Money(500_000_000), reward(10_000_000))
        assertEquals("0.6, half up", Money(500_000_100), reward(10_000_003))
        assertEquals("at most NT$15 million", Money(1_500_000_000), reward(60_000_000))
        assertEquals(Money(6_000_000_000), reward(Long.MAX_VALUE, multiplier = 4))
    }

    @Test
    fun theNewTrainsPriceIsPaidInPart() {
        fun reward(dollars: Long, multiplier: Long = 1) = GovernmentContracts.lowEmissionReward(Money(dollars * 100), multiplier)
        assertEquals("at least NT$1 million", Money(100_000_000), reward(0))
        assertEquals("30 %", Money(300_000_000), reward(10_000_000))
        assertEquals("at most NT$15 million", Money(1_500_000_000), reward(100_000_000))
        assertEquals(Money(900_000_000), reward(10_000_000, multiplier = 3))
    }

    @Test
    fun dollarsAreRoundedHalfUpAndSumsStopAtTheMost() {
        assertEquals(listOf(-100L, 0L, 0L, 100L, 100L), listOf(-51L, -50L, 49L, 50L, 149L).map { GovernmentContracts.wholeDollars(it).amount })
        assertEquals(listOf(-100L, 0L, 0L, 100L), listOf(-3L, -1L, 0L, 1L).map { GovernmentContracts.roundedDollars(it, 2).amount })
        val most = Money((1L shl 50) / 100 * 100)
        assertEquals(most, GovernmentContracts.accrued(most, Money(100)))
        assertEquals(Money(300), GovernmentContracts.accrued(Money(100), Money(200)))
        assertThrows(ArithmeticException::class.java) { GovernmentContracts.ruralSubsidy(Money(Long.MAX_VALUE), Money.ZERO, 1) }
        assertThrows(ArithmeticException::class.java) { GovernmentContracts.accrued(Money(Long.MAX_VALUE), Money(1)) }
    }

    @Test
    fun anAirportsYearIsItsDestinationsOrItsAverageDay() {
        assertEquals(10_000_000L, airport().yearlyAirPassengers)
        assertEquals(30L, airport().copy(destinationsYearlyPassengers = listOf(10, 20)).yearlyAirPassengers)
        assertEquals("none named: 1,000 a day", 365_000L, airport().copy(destinationsYearlyPassengers = emptyList()).yearlyAirPassengers)
        assertEquals("named with none", 365_000L, airport(yearly = 0).yearlyAirPassengers)
        val huge = airport(yearly = Long.MAX_VALUE)
        assertEquals(1L shl 40, huge.yearlyAirPassengers)
        assertEquals((1L shl 40) * 365, huge.copy(dailyPassengers = Long.MAX_VALUE, destinationsYearlyPassengers = emptyList()).yearlyAirPassengers)
    }

    /**
     * The same inputs through the Swift rules themselves (their source
     * compiled as it is with Swift 6.4.4, decision 2137) gave these digests.
     */
    @Test
    fun twentyThousandAnswersAreTheSwiftOnes() {
        val random = GovernmentContractsTestRandom(2137uL)
        val link = GovernmentContractsTestDigest()
        val rural = GovernmentContractsTestDigest()
        val low = GovernmentContractsTestDigest()
        val draws = GovernmentContractsTestDigest()
        for (i in 0 until 20_000) {
            val multiplier = 1L + i % 4
            link.add("${GovernmentContracts.linkReward((random.next() shr (1 + i % 45)).toLong(), multiplier).amount}")
            val size = (random.next() shr (10 + i % 40)).toLong()
            val earned = Money((random.next() % 9_000_001uL).toLong() * 100)
            rural.add("${GovernmentContracts.ruralSubsidy(Money(if (i % 5 == 0) -size else size), earned, multiplier).amount}")
            low.add("${GovernmentContracts.lowEmissionReward(Money((random.next() shr (10 + i % 40)).toLong()), multiplier).amount}")
        }
        for (i in 0 until 20_000) {
            val seed = random.next().toUInt()
            val month = i % 1_200L
            val kinds = GovernmentContractsEngine.drawOrder(seed, month)
            val picks = kinds.map { GovernmentContractsDraw(seed).index("contracts.$month.${it.rawValue}", i % 50 + 1) }
            draws.add(kinds.joinToString(",") { it.rawValue } + " " + picks.joinToString(","))
        }
        assertEquals("link", 0xa474967949013568uL, link.value)
        assertEquals("rural", 0xc03144c58d3761cduL, rural.value)
        assertEquals("low", 0x95f2825fadf2e2f2uL, low.value)
        assertEquals("draws", 0x4d49d9bbdf236781uL, draws.value)
    }

    @Test
    fun theHashIsTheSwiftOne() {
        val key = "contracts.1.order.ruralBranch"
        assertEquals(2_645_783_032u, GovernmentContractsDraw(7u).hash(key))
        assertEquals(4_170_741_222u, GovernmentContractsDraw(1u).hash(key))
        assertEquals("a seed is written without a sign", 346_619_172u, GovernmentContractsDraw(UInt.MAX_VALUE).hash(key))
    }

    // endregion

    // region Which trains burn fuel

    @Test
    fun whichTrainsBurnFuel() {
        val diesel = setOf("R100CK", "R200CK", "BLUE", "ALISHAN", "DR3100", "DR1000")
        val types = Regex("""TrainType\(listed: "(\w+)"\)""").findAll(swift("Sources/GameCore/Railway/TrainType.swift")).map { it.groupValues[1] }.toList()
        assertTrue(types.containsAll(diesel + "STEAM" + "SUMMER" + "EMU800"))
        for (code in types) {
            // A type decides alone, however the train runs.
            for (performance in listOf(standard, GovernmentContractsPerformance.DIESEL_RAILCAR, GovernmentContractsPerformance.STEAM)) {
                assertEquals(code, code in diesel, train(1, code, performance).isDiesel)
                assertEquals(code, code in diesel || code == "STEAM" || code == "SUMMER", train(1, code, performance).burnsFuel)
            }
        }
        for (performance in GovernmentContractsPerformance.DIESEL) assertTrue(train(1, performance = performance).run { isDiesel && burnsFuel })
        for (performance in listOf(standard, electric)) assertFalse(train(1, performance = performance).run { isDiesel || burnsFuel })
        for (performance in listOf(GovernmentContractsPerformance.STEAM, GovernmentContractsPerformance.MIDSUMMER_FORMOSA)) {
            assertFalse(train(1, performance = performance).isDiesel)
            assertTrue("a line that turns to steam is no cleaner", train(1, performance = performance).burnsFuel)
        }
        val coasting = GovernmentContractsPerformance.DIESEL_RAILCAR.copy(coast = GovernmentContractsPerformance.Coast(450, 450))
        assertFalse("another way of running", train(1, performance = coasting).isDiesel)
    }

    @Test
    fun theFuelListsAreTheSwiftOnes() {
        val contracts = swift("Sources/GameCore/Economy/GovernmentContracts.swift")
        val names = Regex("""static let (\w+) = TrainType\(listed: "(\w+)"\)""").findAll(swift("Sources/GameCore/Railway/TrainType.swift"))
            .associate { it.groupValues[1] to it.groupValues[2] }
        fun list(suffix: String) = Regex("""return \[([^]]+)]\.contains\($suffix\)""").find(contracts)!!.groupValues[1].split(", ").map { it.removePrefix(".") }
        assertEquals(list("type").map(names::getValue).toSet(), GovernmentContractsTrain.DIESEL_CODES)
        assertEquals(setOf("steam", "midsummerFormosa").map(names::getValue).toSet(), GovernmentContractsTrain.STEAM_CODES)
        assertTrue(contracts.contains("return type == .steam || type == .midsummerFormosa }"))
        assertTrue(contracts.contains("return performance == .steam || performance == .midsummerFormosa\n"))

        val curves = swift("Sources/GameCore/Railway/RunningCurve.swift")
        fun performance(name: String): GovernmentContractsPerformance {
            val found = Regex("""static let $name = TrainPerformance\(acceleration: (\d+), braking: (\d+), topSpeed: (\d+)\)\n""").find(curves)
            assertNotNull("$name was not found", found)
            val (acceleration, braking, topSpeed) = found!!.destructured
            return GovernmentContractsPerformance(acceleration.toLong(), braking.toLong(), topSpeed.toLong())
        }
        assertEquals(list("performance").map(::performance).toSet(), GovernmentContractsPerformance.DIESEL)
        assertEquals(performance("steam"), GovernmentContractsPerformance.STEAM)
        assertEquals(performance("midsummerFormosa"), GovernmentContractsPerformance.MIDSUMMER_FORMOSA)
    }

    // endregion

    // region Taking and giving up

    @Test
    fun contractsAreTakenTurnedDownAndGivenUp() {
        val now = day + 60
        assertEquals(GovernmentContractsOutcome.NotEnabled, GovernmentContractsEngine.accept(null, 1, now))
        assertEquals(GovernmentContractsOutcome.NotEnabled, GovernmentContractsEngine.decline(null, 1, now))
        val offer = GovernmentContract(1, GovernmentContractKind.RURAL_BRANCH, line = hill, reward = ruralReward, offeredDay = 1)
        val offered = state().copy(offer = offer, nextID = 2)
        assertEquals(GovernmentContractsOutcome.Unknown(2), GovernmentContractsEngine.accept(offered, 2, now))
        assertEquals(GovernmentContractsOutcome.Unknown(2), GovernmentContractsEngine.decline(offered, 2, now))
        assertEquals("nothing on offer", GovernmentContractsOutcome.Unknown(1), GovernmentContractsEngine.accept(state(), 1, now))

        val full = offered.hand(GovernmentContractKind.LOW_EMISSION).hand(GovernmentContractKind.AIRPORT_LINK)
        assertEquals(GovernmentContractsOutcome.LimitReached(2), GovernmentContractsEngine.accept(full, 1, now))
        assertEquals("an unknown one is unknown first", GovernmentContractsOutcome.Unknown(9), GovernmentContractsEngine.accept(full, 9, now))

        assertEquals("turned down: no result", offered.copy(offer = null), done(GovernmentContractsEngine.decline(offered, 1, now)))

        val taken = done(GovernmentContractsEngine.accept(offered, 1, now))
        assertNull(taken.offer)
        assertEquals(listOf(offer.copy(acceptedAt = now)), taken.active)
        assertEquals(1L, taken.active.single().acceptedDay)
        assertEquals(181L, taken.active.single().deadline)
        assertNull(offer.deadline)

        val earning = taken.with { it.copy(earned = Money(500), runsToday = 3) }.copy(owed = Money(500))
        val given = done(GovernmentContractsEngine.decline(earning, 1, 3 * day))
        assertEquals(emptyList<GovernmentContract>(), given.active)
        assertEquals("as it stood", listOf(GovernmentContractResult(earning.active.single(), false, 3)), given.results)
        assertEquals("what it earned stays owed", Money(500), given.owed)
        assertEquals("the state given is left as it was", offer, offered.offer)
    }

    @Test
    fun contractsInHandAreKeptByNumber() {
        val second = state().copy(nextID = 5).hand(GovernmentContractKind.LOW_EMISSION)
        val offered = second.copy(offer = GovernmentContract(2, GovernmentContractKind.AIRPORT_LINK, airport = 1, reward = ruralReward, offeredDay = 0))
        assertEquals(listOf(2L, 5L), done(GovernmentContractsEngine.accept(offered, 2, 0)).active.map { it.id })
    }

    @Test
    fun aDayBeforeTheFirstIsRoundedDown() {
        val contract = GovernmentContract(1, GovernmentContractKind.LOW_EMISSION, line = 1, reward = lowReward, offeredDay = -1, acceptedAt = -1)
        assertEquals(-1L, contract.acceptedDay)
        assertEquals(119L, contract.deadline)
    }

    @Test
    fun onlyTheLastTwentyResultsAreKept() {
        var state = state()
        val contract = GovernmentContract(1, GovernmentContractKind.LOW_EMISSION, line = 1, reward = lowReward, offeredDay = 0, acceptedAt = 0)
        for (id in 1L..23L) state = state.recorded(contract.copy(id = id), succeeded = true, day = id)
        assertEquals((4L..23L).toList(), state.results.map { it.contract.id })
    }

    // endregion

    // region Counting

    @Test
    fun aRunIsOneWay() {
        val state = state().hand(GovernmentContractKind.RURAL_BRANCH)
        val world = world()
        fun counts(timetable: List<Long>, line: GovernmentContractsLine = line()) = timetable.indices.map {
            GovernmentContractsEngine.countDeparture(state, world, train(1), timetable, it, line).active.single().runsToday
        }
        assertEquals("out, and back from the far end", listOf(1L, 1L, 0L), counts(listOf(1, 2, 1)))
        assertEquals(listOf(1L, 0L, 1L, 0L, 0L), counts(listOf(1, 3, 2, 3, 1)))
        assertEquals("round a ring once", listOf(1L, 0L, 0L), counts(listOf(1, 2, 1), line().copy(isRing = true)))
        assertEquals("a run of the line's own timetable", listOf(1L, 0L, 0L), counts(listOf(1, 2, 1), line().copy(hasRuns = true)))
        assertEquals("one way only", listOf(1L, 0L), counts(listOf(1, 2)))
        assertEquals("another line's train", listOf(0L, 0L, 0L), counts(listOf(1, 2, 1), line().copy(id = 9)))
        val most = state.with(runs(1L shl 40))
        assertEquals(most, GovernmentContractsEngine.countDeparture(most, world, train(1), listOf(1, 2, 1), 0, line()))
    }

    @Test
    fun aLowEmissionLineNotesWhatRan() {
        val state = state().hand(GovernmentContractKind.LOW_EMISSION)
        fun left(train: GovernmentContractsTrain) =
            GovernmentContractsEngine.countDeparture(state, world(), train, listOf(1, 2, 1), 1, line()).active.single().run { dieselToday to otherToday }
        assertEquals(true to false, left(train(1, "DR1000")))
        assertEquals("steam is no cleaner", true to false, left(train(1, "STEAM")))
        assertEquals(false to true, left(train(1, "EMU800")))
    }

    @Test
    fun trainsAreCountedWithinReachOfAnAirport() {
        val world = world(airports = listOf(airport()))
        var state = state()
        repeat(3) { state = GovernmentContractsEngine.countDeparture(state, world, train(1), listOf(low, high, low), 1, line()) }
        state = GovernmentContractsEngine.countDeparture(state, world, train(1), listOf(low, high, low), 0, line())
        assertEquals("Low is 1,250 m away", mapOf(high to 3L), state.airportDepartures)
        // 800 m exactly is in reach, a unit more is not.
        fun counted(x: Long) = GovernmentContractsEngine.countDeparture(
            state(), world.copy(airports = listOf(GovernmentContractsAirport(1, x, 100_000, 0))), train(1), listOf(high, low), 0, line(),
        ).airportDepartures.isNotEmpty()
        assertTrue(counted(151_200))
        assertFalse(counted(151_201))
        assertEquals(state(), GovernmentContractsEngine.countDeparture(state(), world, train(1), listOf(9, low), 0, line()))
        val most = state().copy(airportDepartures = mapOf(high to (1L shl 40)))
        assertEquals(most, GovernmentContractsEngine.countDeparture(most, world, train(1), listOf(high, low), 0, line()))
    }

    @Test
    fun aRemovedStationIsForgotten() {
        val state = state().copy(airportDepartures = mapOf(low to 3L, high to 4L))
        assertEquals(mapOf(high to 4L), GovernmentContractsEngine.forgetAirportDepartures(state, low).airportDepartures)
        assertEquals(state, GovernmentContractsEngine.forgetAirportDepartures(state, 9))
    }

    // endregion

    // region The rural branch

    @Test
    fun aRuralBranchIsMadeGoodByHalfFromTheDayAfter() {
        val taken = state(multiplier = 2).hand(GovernmentContractKind.RURAL_BRANCH, reward = Money(1_800_000_000), taken = 31).with(runs(20))
        val first = GovernmentContractsEngine.judge(taken, world(), 31)
        assertEquals("the day it was taken does not count, nor its runs", taken.with(runs(0)), first)
        val second = GovernmentContractsEngine.judge(first.with(runs(16)), world(), 32)
        assertEquals("NT$161,330, half", Money(8_066_500), second.owed)
        assertEquals(first.active.single().copy(progress = 1, earned = Money(8_066_500)), second.active.single())
        val black = GovernmentContractsEngine.judge(second.with(runs(16)), world(lines = listOf(line(loss = -100))), 33)
        assertEquals("a day in the black counts and earns nothing", second.with { it.copy(progress = 2) }, black)
        val unknown = GovernmentContractsEngine.judge(second.with(runs(16)), world(lines = listOf(line(days = 0L..32L))), 33)
        assertEquals("so does a day without a record", black, unknown)
    }

    @Test
    fun aContractTakenLaterIsLeftAlone() {
        val state = state().hand(GovernmentContractKind.RURAL_BRANCH, taken = 5).with(runs(4))
        assertEquals("a day before it was taken", state, GovernmentContractsEngine.judge(state, world(), 4))
    }

    @Test
    fun threeShortDaysEndARuralBranch() {
        var state = GovernmentContractsEngine.judge(state().hand(GovernmentContractKind.RURAL_BRANCH).with(runs(16)), world(), 1)
        val earned = state.owed
        assertEquals("NT$161,330 lost: at most NT$50,000", Money(5_000_000), earned)
        state = GovernmentContractsEngine.judge(state.with(runs(15)), world(), 2)
        state = GovernmentContractsEngine.judge(state, world(), 3)
        assertEquals(2L, state.active.single().shortDays)
        val mended = GovernmentContractsEngine.judge(state.with(runs(16)), world(), 4)
        assertEquals("a full day starts it again", 0L, mended.active.single().shortDays)
        state = GovernmentContractsEngine.judge(state, world(), 4)
        assertEquals(emptyList<GovernmentContract>(), state.active)
        assertEquals(listOf(false to 4L), state.results.map { it.succeeded to it.day })
        assertEquals(3L, state.results.single().contract.shortDays)
        assertEquals("nothing is taken back", earned, state.owed)
        // Losing all along, it could be asked for again but for the rest.
        assertNull(GovernmentContractsEngine.draw(state, world(), month = 1, day = 33).offer)
        assertEquals(GovernmentContractKind.RURAL_BRANCH, GovernmentContractsEngine.draw(state, world(), month = 1, day = 34).offer?.kind)
    }

    @Test
    fun aRuralBranchRunsToItsLastDay() {
        val state = state().hand(GovernmentContractKind.RURAL_BRANCH).with(runs(16))
        assertEquals(emptyList<GovernmentContractResult>(), GovernmentContractsEngine.judge(state, world(), 179).results)
        val last = GovernmentContractsEngine.judge(state, world(), 180)
        assertEquals(listOf(true), last.results.map { it.succeeded })
        assertEquals("its last day pays too", Money(5_000_000), last.owed)
        val shortLast = GovernmentContractsEngine.judge(state.with(runs(0)), world(), 180)
        assertEquals("a short last day is still its last", listOf(true), shortLast.results.map { it.succeeded })
        val third = GovernmentContractsEngine.judge(state.with { it.copy(runsToday = 0, shortDays = 2) }, world(), 180)
        assertEquals("the third short day fails it even then", listOf(false), third.results.map { it.succeeded })
        for (gone in listOf(emptyList(), listOf(line().copy(isFreight = true)))) {
            assertEquals(listOf(false), GovernmentContractsEngine.judge(state, world(lines = gone), 1).results.map { it.succeeded })
        }
    }

    @Test
    fun onlyALosingRuralBranchIsAsked() {
        fun asked(line: GovernmentContractsLine = line(), residents: Pair<Long, Long> = 0L to 0L, state: GovernmentContractsState = state(), on: Long = 8) =
            GovernmentContractsEngine.draw(state, world(lines = listOf(line), residents = residents), month = 0, day = on).offer
        assertEquals(GovernmentContract(1, GovernmentContractKind.RURAL_BRANCH, line = hill, reward = ruralReward, offeredDay = 8), asked())
        assertNull("six days", asked(line(days = 2L..8L)))
        assertNotNull("seven, today left out", asked(line(days = 1L..8L)))
        assertNull(asked(residents = 3_000L to 3_000L))
        assertNotNull("one end of two is half", asked(residents = 3_000L to 0L))
        assertNotNull(asked(residents = 2_999L to 2_999L))
        assertNull("in the black", asked(line(loss = -1)))
        assertNull("nothing lost", asked(line(loss = 0)))
        val rich = line().run { copy(days = days.map { if (it.day == 7L) it.copy(profit = Money(10_000_000_000)) else it }) }
        assertNull("one good day is enough", asked(rich))
        assertNull("no trains", asked(line(trains = emptyList())))
        assertNotNull("a pattern's train", asked(line(trains = emptyList()).copy(patterns = listOf(GovernmentContractsPattern(listOf(0, 1), listOf(1))))))
        assertNull(asked(line().copy(isFreight = true)))
        assertNull("under contract", asked(state = state().hand(GovernmentContractKind.RURAL_BRANCH)))
        assertNotNull("a stop counts once", asked(line().copy(stops = listOf(low, high, high)), residents = 0L to 3_000L))
        assertNull("a station the world has not got is not thinly peopled", asked(line().copy(stops = listOf(8, 9))))
    }

    @Test
    fun jobsCountAsPeople() {
        val world = world()
        fun offer(jobs: Long) = GovernmentContractsEngine.draw(
            state(), world.copy(stations = world.stations.map { it.copy(residents = 1_000, jobs = jobs) }), month = 0, day = 8,
        ).offer
        assertNotNull(offer(1_999))
        assertNull(offer(2_000))
    }

    // endregion

    // region The airport link

    private val linkWorld get() = world(residents = 20_000L to 0L, airports = listOf(airport()))

    private fun linkState(progress: Long = 0, trains: Long = 36) = state()
        .hand(GovernmentContractKind.AIRPORT_LINK, reward = Money(500_000_000)) { it.copy(progress = progress) }
        .copy(airportDepartures = mapOf(high to trains))

    @Test
    fun sevenDaysOfALinkPay() {
        var state = linkState()
        state = GovernmentContractsEngine.judge(state, linkWorld, 1)
        assertEquals(1L, state.active.single().progress)
        assertEquals(setOf(1L), state.servedAirports)
        assertEquals(emptyMap<Long, Long>(), state.airportDepartures)
        val trains = mapOf(high to 36L)
        val fewer = GovernmentContractsEngine.judge(
            state.copy(airportDepartures = trains), world(residents = 19_999L to 0L, airports = listOf(airport())), 2,
        )
        assertEquals("a day without the homes at the other end starts it again", 0L, fewer.active.single().progress)
        for (day in 3L..8L) state = GovernmentContractsEngine.judge(state.copy(airportDepartures = trains), linkWorld, day)
        assertEquals(emptyList<GovernmentContract>(), state.active)
        assertEquals(listOf(true to 8L), state.results.map { it.succeeded to it.day })
        assertEquals(7L, state.results.single().contract.progress)
        assertEquals(Money(500_000_000), state.results.single().contract.earned)
        assertEquals(Money(500_000_000), state.owed)
    }

    @Test
    fun aLinkNeedsTrainsStraightToTheHomes() {
        fun progress(state: GovernmentContractsState = linkState(), world: GovernmentContractsWorld = linkWorld) =
            GovernmentContractsEngine.judge(state, world, 1).active.single().progress
        assertEquals(1L, progress())
        assertEquals("35 trains", 0L, progress(linkState(trains = 35)))
        assertEquals("the homes at the airport's own station", 0L, progress(world = world(residents = 0L to 90_000L, airports = listOf(airport()))))
        fun with(line: GovernmentContractsLine) = linkWorld.copy(lines = listOf(line))
        assertEquals("no trains", 0L, progress(world = with(line(trains = emptyList()))))
        assertEquals("freight", 0L, progress(world = with(line().copy(isFreight = true))))
        val short = line(trains = emptyList()).copy(stops = listOf(low, 3, high))
        assertEquals("a pattern that passes Low", 0L, progress(world = with(short.copy(patterns = listOf(GovernmentContractsPattern(listOf(1, 2), listOf(1)))))))
        assertEquals("one that calls there", 1L, progress(world = with(short.copy(patterns = listOf(GovernmentContractsPattern(listOf(0, 2), listOf(1)))))))
        val far = linkState().copy(airportDepartures = mapOf(low to 99L))
        assertEquals("trains from a station out of reach", 0L, progress(far))
        assertEquals(emptySet<Long>(), GovernmentContractsEngine.judge(far, linkWorld, 1).servedAirports)
    }

    @Test
    fun aLinkLapsesOnItsLastDayAndWithItsAirport() {
        assertEquals(listOf(false), GovernmentContractsEngine.judge(linkState(progress = 5), linkWorld, 150).results.map { it.succeeded })
        assertEquals("met on its last day", listOf(true), GovernmentContractsEngine.judge(linkState(progress = 6), linkWorld, 150).results.map { it.succeeded })
        val gone = GovernmentContractsEngine.judge(linkState(progress = 6), linkWorld.copy(airports = emptyList()), 1)
        assertEquals(listOf(false), gone.results.map { it.succeeded })
        assertEquals(Money.ZERO, gone.owed)
    }

    @Test
    fun anUnservedAirportIsAskedForOnce() {
        // No records: a line that is no rural branch, for only the airport to be left.
        val world = world(lines = listOf(line(days = LongRange.EMPTY)), airports = listOf(airport()))
        val state = state(startedDay = 1)
        assertNull("not before a whole day has been counted", GovernmentContractsEngine.draw(state, world, month = 0, day = 2).offer)
        val offered = GovernmentContractsEngine.draw(state, world, month = 0, day = 3)
        assertEquals(
            GovernmentContract(1, GovernmentContractKind.AIRPORT_LINK, airport = 1, reward = Money(500_000_000), offeredDay = 3), offered.offer,
        )
        assertEquals(setOf(1L), offered.offeredAirports)
        assertEquals(2L, offered.nextID)
        val declined = done(GovernmentContractsEngine.decline(offered, 1, 3 * day))
        assertNull(GovernmentContractsEngine.draw(declined, world, month = 1, day = 31).offer)
        val served = state.copy(servedAirports = setOf(1))
        assertNull("one served is not asked for at all", GovernmentContractsEngine.draw(served, world, month = 1, day = 31).offer)
        val two = world.copy(airports = listOf(airport(), airport(id = 2)))
        assertEquals(2L, GovernmentContractsEngine.draw(served, two, month = 1, day = 31).offer?.airport)
    }

    // endregion

    // region Low emission

    private fun fleet(vararg codes: String?): List<GovernmentContractsTrain> = codes.mapIndexed { index, code -> train(index + 1L, code) }

    @Test
    fun aLineWithADieselAmongTwoTrainsIsAsked() {
        val quiet = line(days = LongRange.EMPTY, trains = listOf(1, 2))
        fun offer(trains: List<GovernmentContractsTrain>, line: GovernmentContractsLine = quiet, state: GovernmentContractsState = state()) =
            GovernmentContractsEngine.draw(state, world(lines = listOf(line), trains = trains), month = 0, day = 1).offer
        assertEquals(
            GovernmentContract(1, GovernmentContractKind.LOW_EMISSION, line = hill, reward = lowReward, offeredDay = 1), offer(fleet("DR1000", null)),
        )
        assertNull("one train", offer(fleet("DR1000", null), quiet.copy(trains = listOf(1))))
        assertNull("no diesel", offer(fleet("EMU800", null)))
        assertNull("steam is not asked", offer(fleet("STEAM", null)))
        assertNull("a real line bought: nobody knows whether it has wires", offer(fleet("DR1000", null), quiet.copy(isAcquired = true)))
        assertNull(offer(fleet("DR1000", null), quiet.copy(runsOnMountainTrack = true)))
        assertNull(offer(fleet("DR1000", null), quiet.copy(isFreight = true)))
        assertNull("under contract", offer(fleet("DR1000", null), state = state().hand(GovernmentContractKind.LOW_EMISSION)))
        assertEquals(Money(4_500_000_000), offer(fleet("DR1000", null), state = state(multiplier = 3))?.reward)
    }

    @Test
    fun thirtyDaysWithoutDieselPay() {
        val taken = 5L
        fun asset(kind: GovernmentContractsAssetKind, owner: Long, at: Long, cost: Long) = GovernmentContractsAsset(kind, owner, at, Money(cost))
        val world = world(
            lines = listOf(line(trains = listOf(1, 2))),
            trains = fleet("EMU800", "DR1000", "EMU800"),
            assets = listOf(
                asset(GovernmentContractsAssetKind.TRAIN, 1, taken * day, 500_000_000),
                asset(GovernmentContractsAssetKind.CARS, 1, taken * day + 1, 700_000_000),
                asset(GovernmentContractsAssetKind.CARS, 1, taken * day - 1, 10_000_000_000), // before it was taken
                asset(GovernmentContractsAssetKind.TRAIN, 2, taken * day, 20_000_000_000), // a diesel
                asset(GovernmentContractsAssetKind.TRAIN, 3, taken * day, 30_000_000_000), // on no line
                asset(GovernmentContractsAssetKind.OTHER, 1, taken * day, 40_000_000_000), // a station of the same number
            ),
        )
        val state = state(multiplier = 2).hand(GovernmentContractKind.LOW_EMISSION, reward = Money(3_000_000_000), taken = taken)
        fun judged(day: Long, change: (GovernmentContract) -> GovernmentContract) = GovernmentContractsEngine.judge(state.with(change), world, day)
        assertEquals(13L, judged(6) { it.copy(progress = 12, otherToday = true) }.active.single().progress)
        assertEquals("the diesel ran", 0L, judged(6) { it.copy(progress = 12, dieselToday = true, otherToday = true) }.active.single().progress)
        assertEquals("nothing ran", 0L, judged(6) { it.copy(progress = 12) }.active.single().progress)
        val met = judged(40) { it.copy(progress = 29, otherToday = true) }
        assertEquals(listOf(true to 40L), met.results.map { it.succeeded to it.day })
        assertEquals("30 % of NT$12 million, twice", Money(720_000_000), met.owed)
        assertEquals(met.owed, met.results.single().contract.earned)
        assertFalse("the day is cleared", met.results.single().contract.otherToday)
        val bought = GovernmentContractsEngine.judge(state.with { it.copy(progress = 29, otherToday = true) }, world.copy(assets = emptyList()), 40)
        assertEquals("nothing bought: the least", Money(200_000_000), bought.owed)
    }

    @Test
    fun lowEmissionLapses() {
        val world = world(lines = listOf(line(days = LongRange.EMPTY, trains = listOf(1, 2))), trains = fleet(null, "DR1000"))
        val state = state().hand(GovernmentContractKind.LOW_EMISSION, reward = lowReward).with { it.copy(dieselToday = true) }
        val lapsed = GovernmentContractsEngine.judge(state, world, 120)
        assertEquals(listOf(false to 120L), lapsed.results.map { it.succeeded to it.day })
        assertEquals(Money.ZERO, lapsed.owed)
        assertNull(GovernmentContractsEngine.draw(lapsed, world, month = 5, day = 149).offer)
        assertEquals(GovernmentContractKind.LOW_EMISSION, GovernmentContractsEngine.draw(lapsed, world, month = 5, day = 150).offer?.kind)
        val other = lapsed.copy(results = lapsed.results.map { it.copy(contract = it.contract.copy(line = 9)) })
        assertNull("whichever line failed", GovernmentContractsEngine.draw(other, world, month = 5, day = 149).offer)
        val met = lapsed.copy(results = lapsed.results.map { it.copy(succeeded = true) })
        assertNotNull("one met does not rest", GovernmentContractsEngine.draw(met, world, month = 5, day = 121).offer)
        assertEquals(listOf(false), GovernmentContractsEngine.judge(state.with(clean), world.copy(lines = emptyList()), 1).results.map { it.succeeded })
    }

    // endregion

    // region The month's draw and the midnight

    @Test
    fun aMonthOffersOneContractBySeed() {
        val world = world(
            lines = listOf(line(trains = listOf(1, 2))), trains = fleet(null, "DR1000"), airports = listOf(airport()),
        )
        val kinds = (1u..30u).map { seed ->
            val drawn = GovernmentContractsEngine.draw(state(startedDay = 1, seed = seed), world, month = 1, day = 9)
            assertEquals(2L, drawn.nextID)
            assertEquals("all three hold, so the first of the order", GovernmentContractsEngine.drawOrder(seed, 1).first(), drawn.offer?.kind)
            assertEquals("the same for the same", drawn, GovernmentContractsEngine.draw(state(startedDay = 1, seed = seed), world, month = 1, day = 9))
            drawn.offer!!.kind
        }
        assertEquals(GovernmentContractKind.entries.toSet(), kinds.toSet())
    }

    @Test
    fun theLineIsPickedByTheHash() {
        val lines = (1L..5L).map { line().copy(id = it) }
        for (seed in 1u..40u) {
            val offer = GovernmentContractsEngine.draw(state(seed = seed), world(lines = lines), month = 3, day = 90).offer
            val expected = GovernmentContractsDraw(seed).hash("contracts.3.ruralBranch") % 5u
            assertEquals(lines[expected.toInt()].id, offer?.line)
        }
    }

    @Test
    fun anOfferLeftIsReplaced() {
        val left = GovernmentContractsEngine.draw(state(), world(), month = 0, day = 8)
        val next = GovernmentContractsEngine.draw(left, world(), month = 1, day = 31)
        assertEquals(2L to 31L, next.offer?.run { id to offeredDay })
        val none = GovernmentContractsEngine.draw(next, world(lines = emptyList()), month = 2, day = 59)
        assertNull("or goes, and no number is used", none.offer)
        assertEquals(3L, none.nextID)
    }

    @Test
    fun aMonthIsPaidOnTheFirstOfTheNext() {
        val state = state().copy(owed = Money(700), paid = Money(300))
        val quiet = GovernmentContractsEngine.settleMidnight(state, world(), 29)
        assertEquals("30 to 31 January", GovernmentContractsSettlement(state, Money.ZERO), quiet)
        val settled = GovernmentContractsEngine.settleMidnight(state, world(), 30)
        assertEquals(Money(700), settled.payment)
        assertEquals(Money.ZERO to Money(1_000), settled.state.owed to settled.state.paid)
        assertEquals(31L, settled.state.offer?.offeredDay)
        assertEquals("nothing owed, nothing paid", Money.ZERO, GovernmentContractsEngine.settleMidnight(state(), world(), 30).payment)
        // The second year's months go on from the first's: 1 January is month 12.
        val newYear = GovernmentContractsEngine.settleMidnight(state(), world(), 364).state
        assertEquals(GovernmentContractsEngine.draw(state(), world(), month = 12, day = 365), newYear)
    }

    /** `GoldenScenarios/economy-depth.json`, its contracts played from the line's own records in it. */
    @Test
    fun theGoldenScenarioHolds() {
        val golden = MultiRegionJson.parse(swift("GoldenScenarios/economy-depth.json")) as JsonValue.Object
        fun observed(type: String): List<JsonValue.Object> = golden.objects("steps")!!
            .filter { it.obj("observe")?.string("type") == type }.map { it.obj("expect")!! }
        val expected = observed("economyDepth").drop(1).map { it.obj("economyDepth")!! }
        val recorded = observed("lineAccounts").single().objects("lineDays")!!.associate { record ->
            val costs = listOf("operatingCost", "maintenanceCost", "energyCost", "staffCost").sumOf { record.long(it)!! }
            record.long("day")!! to Money(record.long("fareRevenue")!! - costs)
        }
        assertTrue(recorded.keys.containsAll((23L..32L).toSet()))
        // The scenario stops telling the line's days at 32: it goes on losing as much.
        val days = (23L..58L).map { GovernmentContractsLineDay(it, recorded[it] ?: recorded.getValue(32)) }
        val world = world(lines = listOf(line().copy(days = days))).run {
            copy(stations = stations.map { if (it.id == low) it.copy(jobs = 2_400) else it })
        }
        val line = world.lines.single()
        val timetable = listOf(low, high, low)
        fun leave(state: GovernmentContractsState, count: Int) = (0 until count).fold(state) { kept, run ->
            GovernmentContractsEngine.countDeparture(kept, world, world.trains.single(), timetable, run % 2, line)
        }

        var state = state(multiplier = 2, startedDay = 23)
        assertEquals(expected[0], summary(state))
        for (day in 23L..30L) state = GovernmentContractsEngine.settleMidnight(state, world, day).state
        assertEquals("1 February's offer", expected[1], summary(state))
        val taken = 31 * day + 60
        assertEquals(GovernmentContractsOutcome.Unknown(9), GovernmentContractsEngine.accept(state, 9, taken))
        assertEquals(GovernmentContractsOutcome.Unknown(9), GovernmentContractsEngine.decline(state, 9, taken))
        state = done(GovernmentContractsEngine.accept(state, 1, taken))
        state = leave(GovernmentContractsEngine.settleMidnight(leave(state, 360), world, 31).state, 1)
        assertEquals("the day it was taken does not count", expected[2], summary(state))
        state = leave(GovernmentContractsEngine.settleMidnight(leave(state, 359), world, 32).state, 1)
        assertEquals("day 32 does", expected[3], summary(state))
        assertNull(GovernmentContractsEngine.problem(state, 33 * day + 60))
        state = done(GovernmentContractsEngine.decline(state, 1, 33 * day + 60))
        assertEquals("given up", expected[4], summary(state))
        val payments = (33L..58L).map { day ->
            GovernmentContractsEngine.settleMidnight(state, world, day).also { state = it.state }.payment
        }
        assertEquals("paid once, on 1 March", List(25) { Money.ZERO } + Money(8_066_500), payments)
        assertEquals("and resting still", expected[5], summary(state))
        assertEquals(expected.size, 6)
    }

    /** What a golden scenario observes of the contracts, money in cents. */
    private fun summary(state: GovernmentContractsState): JsonValue {
        fun number(value: Long): JsonValue = JsonValue.Number(value)
        fun contract(contract: GovernmentContract) = MultiRegionJson.obj(
            "id" to number(contract.id),
            "kind" to contract.kind.toJson(),
            "line" to contract.line?.let(::number),
            "airport" to contract.airport?.let(::number),
            "reward" to contract.reward.toJson(),
            "offeredDay" to number(contract.offeredDay),
            "acceptedDay" to contract.acceptedDay?.let(::number),
            "progress" to number(contract.progress),
            "shortDays" to number(contract.shortDays),
            "earned" to contract.earned.toJson(),
            "runsToday" to number(contract.runsToday),
        )
        return MultiRegionJson.obj(
            "regionMultiplier" to number(state.regionMultiplier),
            "startedDay" to number(state.startedDay),
            "owed" to state.owed.toJson(),
            "paid" to state.paid.toJson(),
            "punctualityPaid" to number(0),
            "offer" to state.offer?.let(::contract),
            "active" to JsonValue.Array(state.active.map(::contract)),
            "results" to JsonValue.Array(
                state.results.map {
                    MultiRegionJson.obj(
                        "id" to number(it.contract.id),
                        "kind" to it.contract.kind.toJson(),
                        "succeeded" to JsonValue.Bool(it.succeeded),
                        "day" to number(it.day),
                        "earned" to it.contract.earned.toJson(),
                    )
                },
            ),
        )
    }

    // endregion

    // region Saves

    /** The contracts of `SaveFixtures/v131-economy-depth.json`, as GameCore wrote them. */
    @Test
    fun theVersion131SavesContractsAreReadAndWrittenAlike() {
        val save = MultiRegionJson.parse(swift("SaveFixtures/v131-economy-depth.json")) as JsonValue.Object
        val depth = save.obj("world")!!.obj("economyDepth")!!
        val active = depth.objects("active")!!.map(GovernmentContract::fromJson)
        val results = depth.objects("results")!!.map(GovernmentContractResult::fromJson)
        assertEquals(
            listOf(
                GovernmentContract(
                    2, GovernmentContractKind.RURAL_BRANCH, line = 2, reward = Money(1_800_000_000), offeredDay = 2, acceptedAt = 172_800,
                    progress = 1, earned = Money(3_064_300), runsToday = 31,
                ),
            ),
            active,
        )
        assertEquals(listOf(false to 1L), results.map { it.succeeded to it.day })
        assertEquals(depth.members.getValue("active"), MultiRegionJson.array(active))
        assertEquals(depth.members.getValue("results"), MultiRegionJson.array(results))
        val state = state(multiplier = 2, startedDay = 3).copy(active = active, results = results, nextID = depth.long("nextID")!!)
        assertNull(GovernmentContractsEngine.problem(state, 4 * day + 90 * 60))
    }

    @Test
    fun whatHoldsNothingIsLeftOutOfAContract() {
        val offer = GovernmentContract(3, GovernmentContractKind.AIRPORT_LINK, airport = 4, reward = Money(500_000_000), offeredDay = 31)
        assertEquals("""{"airport":4,"id":3,"kind":"airportLink","offeredDay":31,"reward":500000000}""", MultiRegionJson.encode(offer))
        val full = offer.copy(
            kind = GovernmentContractKind.LOW_EMISSION, line = 9_000_000_000, airport = null, acceptedAt = 0, progress = 1, shortDays = 2,
            earned = Money(100), runsToday = 3, dieselToday = true, otherToday = true,
        )
        for (contract in listOf(offer, full)) {
            assertEquals(contract, GovernmentContract.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(contract))))
        }
        for (bad in listOf(
            """{"id":3,"kind":"airportLink","offeredDay":31}""",
            """{"id":3,"kind":"tram","offeredDay":31,"reward":100}""",
            """{"id":3,"kind":"airportLink","offeredDay":31,"reward":100,"otherToday":1}""",
            """{"id":3,"kind":"airportLink","offeredDay":31,"reward":100,"progress":"1"}""",
        )) {
            assertThrows(bad, MultiRegionDecodingException::class.java) { GovernmentContract.fromJson(MultiRegionJson.parse(bad)) }
        }
    }

    /** Each way the contracts kept could say what no world does is refused, with GameCore's own words. */
    @Test
    fun damagedContractsAreRefused() {
        val source = swift("Sources/GameCore/Economy/GovernmentContracts.swift")
        val now = 2 * day
        val good = state().hand(GovernmentContractKind.RURAL_BRANCH, taken = 1)
        assertNull(GovernmentContractsEngine.problem(good, now))
        val seen = mutableSetOf<String>()
        fun refuses(name: String, state: GovernmentContractsState, reason: String) {
            val problem = GovernmentContractsEngine.problem(state, now)
            assertNotNull(name, problem)
            assertTrue("$name: $problem", problem!!.contains(reason))
            seen += problem
        }
        fun contract(change: (GovernmentContract) -> GovernmentContract) = good.with(change)
        val one = good.active.single()
        refuses("three in hand", good.copy(active = (1L..3L).map { one.copy(id = it) }, nextID = 4), "at most two")
        refuses("21 results", good.copy(results = List(21) { GovernmentContractResult(one.copy(id = it + 2L), false, 1) }, nextID = 99), "twenty")
        refuses("an ID not handed out", good.copy(nextID = 1), "numbered once")
        refuses("an ID twice", good.copy(results = listOf(GovernmentContractResult(one, true, 1))), "numbered once")
        refuses("ID 0", contract { it.copy(id = 0) }, "numbered once")
        refuses("out of order", good.copy(active = listOf(one.copy(id = 2), one), nextID = 3), "numbered once")
        refuses("an offer already taken", good.copy(offer = one.copy(id = 2), nextID = 3), "not taken yet")
        refuses("in hand and not taken", contract { it.copy(acceptedAt = null) }, "not taken yet")
        refuses("no line", contract { it.copy(line = null) }, "nothing else")
        refuses("a line and an airport", contract { it.copy(airport = 1) }, "nothing else")
        refuses("a link with a line", contract { it.copy(kind = GovernmentContractKind.AIRPORT_LINK) }, "nothing else")
        refuses("taken before it was offered", contract { it.copy(acceptedAt = 0) }, "out of range")
        refuses("taken in a time to come", contract { it.copy(acceptedAt = now + 1) }, "out of range")
        refuses("offered tomorrow", contract { it.copy(offeredDay = 3) }, "out of range")
        refuses("no reward", contract { it.copy(reward = Money.ZERO) }, "out of range")
        refuses("too much reward", contract { it.copy(reward = Money(900_000_100)) }, "out of range")
        refuses("a reward in cents", contract { it.copy(reward = Money(150)) }, "out of range")
        refuses("earned more than its reward", contract { it.copy(earned = Money(900_000_100)) }, "out of range")
        refuses("earned in cents", contract { it.copy(earned = Money(50)) }, "out of range")
        refuses("progress less than nothing", contract { it.copy(progress = -1) }, "out of range")
        refuses("more days than it runs", contract { it.copy(progress = 181) }, "out of range")
        refuses("four short days", contract { it.copy(shortDays = 4) }, "out of range")
        refuses("runs less than nothing", contract { it.copy(runsToday = -1) }, "out of range")
        refuses("ended tomorrow", good.copy(results = listOf(GovernmentContractResult(one.copy(id = 2), true, 3)), nextID = 3), "ended by today")
        val rules = Regex("""return "([^"]+)"""").findAll(source.substringAfter("func contractsProblem")).map { it.groupValues[1] }.toSet()
        assertEquals("every rule was tried, in GameCore's words", rules, seen)
        assertNull("twice the reward, where prices are twice", GovernmentContractsEngine.problem(
            contract { it.copy(reward = Money(1_800_000_000)) }.copy(regionMultiplier = 2), now,
        ))
        assertNotEquals("the good one is left as it was", good, contract { it.copy(id = 0) })
    }

    // endregion
}

/** SplitMix64: the same inputs here and for the Swift rules. */
private class GovernmentContractsTestRandom(private var state: ULong) {
    fun next(): ULong {
        state += 0x9E37_79B9_7F4A_7C15uL
        var z = state
        z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
        z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
        return z xor (z shr 31)
    }
}

/** 64-bit FNV-1a over lines, each with its newline. */
private class GovernmentContractsTestDigest {
    var value = 0xcbf2_9ce4_8422_2325uL
        private set

    fun add(line: String) {
        for (byte in "$line\n".encodeToByteArray()) value = (value xor byte.toUByte().toULong()) * 0x0000_0100_0000_01b3uL
    }
}
