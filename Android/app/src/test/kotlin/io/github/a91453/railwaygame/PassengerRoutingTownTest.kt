package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2157: the six engines of passenger routing and town growth against
 * GameCore's `PassengerJourney`, `PassengerRouteCache`, `PlatformTransfer`,
 * `StationDemand`, `TownGrowth` and `TransferGroup.swift`: the files locked as
 * they were ported, cases one can follow, save fixtures, and long seeded runs
 * whose answers GameCore itself wrote, compiled as it is.
 */
class PassengerRoutingTownTest {
    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun swift(path: String): String = repository("Sources/GameCore/$path")

    /** FNV-1a, 64 bits, over UTF-8. */
    private class Fingerprint {
        private var value = 14_695_981_039_346_656_037uL
        var lines = 0
            private set

        fun add(text: String): Fingerprint {
            for (byte in text.encodeToByteArray()) value = (value xor byte.toUByte().toULong()) * 1_099_511_628_211uL
            return this
        }

        fun line(text: Any?) {
            add("$text\n")
            lines += 1
        }

        val hex: String get() = value.toString(16).padStart(16, '0')
    }

    /** SplitMix64, as the Swift program that wrote the answers draws. */
    private class Draws(seed: Long) {
        private var state = seed.toULong()

        fun next(count: Long): Long {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % count.toULong()).toLong()
        }

        fun index(count: Int): Int = next(count.toLong()).toInt()

        fun one(among: Long): Boolean = next(among) == 0L

        fun <T> of(vararg values: T): T = values[index(values.size)]
    }

    /** The answers of [run] on draws from [seed] must be the [lines] lines GameCore wrote, as a whole. */
    private fun assertAnswers(seed: Long, lines: Int, hash: String, run: Fingerprint.(Draws) -> Unit) {
        val answers = Fingerprint().apply { run(Draws(seed)) }
        assertEquals(lines, answers.lines)
        assertEquals("the answers are not GameCore's", hash, answers.hex)
    }

    private fun json(value: MultiRegionEncodable?): String = value?.let(MultiRegionJson::encode) ?: "none"

    private fun <T> joined(values: List<T>, separator: String = ",") = values.joinToString(separator)

    // region The Swift sources

    private fun codeHash(source: String): String =
        Fingerprint().add(source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")).hex

    @Test
    fun theSwiftFilesAreThoseThatWerePorted() {
        val locks = mapOf(
            "PassengerJourney" to "42aa6fb354fb7ca0",
            "PassengerRouteCache" to "549383a9d86304b2",
            "PlatformTransfer" to "a6d9f5d416d0208c",
            "StationDemand" to "540a6f377cceeef9",
            "TownGrowth" to "4137d057cd97a7bb",
            "TransferGroup" to "97371c2b17f5d0c2",
        )
        for ((file, lock) in locks) {
            assertEquals("$file.swift changed: port the change, work the answers out again, then set this lock", lock, codeHash(swift("Passenger/$file.swift")))
        }
    }

    /** What the six files read of others, ported with them. */
    @Test
    fun thePartsOfOtherFilesAreThoseThatWerePorted() {
        val locks = listOf(
            Triple("Passenger/PassengerRoutes.swift", "struct PassengerRouteMemo:" to "\n}\n", "a1347f9f1ee70ab0"),
            Triple("Passenger/PassengerRoutes.swift", "public enum PassengerTransferTier:" to "\n}\n", "d7c659bdcd100646"),
            Triple("Passenger/StationPassengers.swift", "public enum LineDirection:" to "\n}\n", "99c5e767b19fe659"),
            Triple("Time/GameClock.swift", "func basicSteps(forTicks" to "\n    }\n", "7f57a177c9180b77"),
            Triple("Railway/ServiceLine.swift", "func ringCalls(_ direction: RingDirection, from" to "\n    }\n", "d104da233acb4523"),
            Triple("Railway/ServiceLine.swift", "func service(_ pattern: Int?)" to "\n    }\n", "a5c67642f2a3efe0"),
            Triple("Railway/ServiceLine.swift", "func calls(ofService service: Int)" to "\n    }\n", "af016fd5b59419ef"),
            Triple("Railway/LineRoutePreference.swift", "func preference(from: Int, to: Int, lane: RunLane? = nil)" to "\n    }\n", "ae5cd7c83ca1b54c"),
        )
        for ((path, ends, lock) in locks) {
            val source = swift(path)
            assertTrue("$path has no ${ends.first}", ends.first in source)
            assertEquals("${ends.first} of $path changed", lock, codeHash(source.substringAfter(ends.first).substringBefore(ends.second)))
        }
    }

    @Test
    fun constantsAndNamesOfOtherFilesAreThoseOfTheSwiftSources() {
        fun constant(path: String, name: String): Long =
            Regex("""static let $name(?:: Int64)? = ([\d_]+)""").find(swift(path))!!.groupValues[1].replace("_", "").toLong()
        val routes = "Passenger/PassengerRoutes.swift"
        assertEquals(constant(routes, "baseSeconds"), PlatTransferRules.BASE_SECONDS)
        assertEquals(constant(routes, "walkingMetresPerHour"), PlatTransferRules.WALKING_METRES_PER_HOUR)
        assertEquals(constant(routes, "minimumChangeSeconds"), PlatTransferRules.MINIMUM_CHANGE_SECONDS)
        assertEquals(constant(routes, "generations"), PaxRouteCacheMemo.GENERATIONS)
        assertEquals(constant("Geometry/WorldCoordinate.swift", "unitsPerMetre"), PlatTransferRules.UNITS_PER_METRE)
        val factors = listOf("overlap", "samePlatform", "passage", "virtual").map { constant(routes, "${it}FactorTenths") }
        assertEquals(factors.map { it * PlatTransferRules.BASE_SECONDS / 10L }, PlatTransferTier.entries.map { it.penaltySeconds })
        assertEquals(
            Regex("""case \.(\w+): ([\d_]+)""").findAll(swift("Time/GameClock.swift").substringAfter("var tenthsPerTick").substringBefore("\n    }"))
                .map { it.groupValues[2].replace("_", "").toLong() }.toList(),
            TENTHS_PER_TICK,
        )
        val kinds = swift("Passenger/StationDemand.swift").substringAfter("enum StationDemandKind").substringBefore("public var")
        assertEquals(Regex("""(?m)^    case (\w+)""").findAll(kinds).map { it.groupValues[1] }.toList(), SubsidiaryDemandKind.entries.map { it.rawValue })
    }

    // endregion

    // region Journeys

    private fun leg(line: Long, from: Long, to: Long, pattern: Long? = null) = PaxJourneyLeg(line, pattern, PaxJourneyDirection.OUTBOUND, from, to)

    @Test
    fun aJourneyGoesLegByLeg() {
        val journey = PaxJourney.of(1L, listOf(leg(1L, 1L, 2L), leg(2L, 2L, 3L)))!!
        assertEquals(3L, journey.destination)
        assertEquals(leg(2L, 2L, 3L), journey.next!!.leg)
        assertNull("the last leg", journey.next!!.next)
        assertNull("no legs", PaxJourney.of(1L, emptyList()))
        assertNull("back where it began", PaxJourney.of(1L, listOf(leg(1L, 1L, 2L), leg(1L, 2L, 1L))))
        assertNull("another origin", PaxJourney.of(2L, journey.legs))
        val far = List(33) { leg(1L, it + 1L, it + 2L) }
        assertNull(PaxJourney.of(1L, far))
        assertNotNull(PaxJourney.of(1L, far.dropLast(1)))
    }

    @Test
    fun aRemovedPatternTakesOnlyTheJourneysThatStillNeedIt() {
        val journey = PaxJourney.of(1L, listOf(leg(1L, 1L, 2L, pattern = 1L), leg(1L, 2L, 3L, pattern = 2L)))!!
        assertNull("waiting for it", journey.reindexed(line = 1L, pattern = 1L, riding = false))
        assertEquals("riding it out", listOf(1L, 1L), journey.reindexed(line = 1L, pattern = 1L, riding = true)!!.legs.map { it.pattern })
        assertNull("ahead", journey.reindexed(line = 1L, pattern = 2L, riding = true))
        assertEquals("history stays", listOf(1L, 1L), journey.next!!.reindexed(line = 1L, pattern = 0L, riding = false)!!.legs.map { it.pattern })
        assertEquals("another line's", journey, journey.reindexed(line = 2L, pattern = 0L, riding = false))
    }

    @Test
    fun journeysAreGameCores() = assertAnswers(21_571L, 8_080, "b7922905a5aff155") { d ->
        repeat(4_000) {
            val count = if (d.one(12L)) 30 + d.index(5) else d.index(5)
            var at = 1L + d.next(5L)
            val start = at
            val legs = List(count) {
                val line = 1L + d.next(3L)
                var pattern = d.of(null, null, 0L, 1L, 2L, 3L)
                if (d.one(200L)) pattern = d.of(-1L, Long.MAX_VALUE, Long.MAX_VALUE - 1L)
                val direction = if (d.one(2L)) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND
                var to = 1L + d.next(5L)
                if (to == at && !d.one(60L)) to = to % 5L + 1L
                PaxJourneyLeg(line, pattern, direction, at, to).also { at = if (d.one(30L)) 6L else to }
            }
            val origin = if (d.one(20L)) 1L + d.next(6L) else start
            val journey = PaxJourney.of(origin, legs)
            line(json(journey))
            val steps = d.index(4)
            val on = 1L + d.next(3L)
            val removed = d.next(4L)
            val riding = d.one(2L)
            var current = journey ?: return@repeat
            repeat(steps) { current.next?.let { next -> current = next } ?: line("last") }
            line("${json(current.leg)}|${json(current.reindexed(on, removed, riding))}|${json(current.reversingDirections(on))}")
        }
    }

    @Test
    fun aBatchIsSharedOutAsMinuteStepsAre() {
        val balance = PaxJourneyRouteBalance(1L, 2L, emptyList(), weights = listOf(5L, 3L, 3L), balances = listOf(0L, 0L, 0L))
        val batch = balance.allocate(100L)
        var stepped = balance
        val shares = LongArray(3)
        repeat(100) {
            val one = stepped.allocate(1L)
            one.shares.forEachIndexed { choice, share -> shares[choice] += share }
            stepped = one.balance
        }
        assertEquals(batch, PaxJourneyAllocation(shares.toList(), stepped))
        assertEquals("ties go to the earlier route", listOf(1L, 0L), balance.copy(weights = listOf(1L, 1L), balances = listOf(0L, 0L)).allocate(1L).shares)
        assertThrows(IllegalArgumentException::class.java) { balance.allocate(-1L) }
    }

    @Test
    fun routeBalancesAreGameCores() = assertAnswers(21_573L, 2_430, "b41a1eefe1bb2af0") { d ->
        repeat(800) {
            val n = 1 + d.index(4)
            val most = if (d.one(3L)) 3L else 10_000L
            val weights = List(n) { 1L + d.next(most) }
            val sum = weights.sum()
            val balances = if (d.one(2L)) weights.map { 0L } else weights.map { d.next(2L * sum + 1L) - sum }
            var balance = PaxJourneyRouteBalance(1L, 2L, emptyList(), weights, balances)
            repeat(1 + d.index(5)) {
                val split = balance.allocate(if (d.one(10L)) d.next(3_000L) else d.next(60L))
                balance = split.balance
                line("${joined(split.shares)}|${joined(balance.balances)}")
            }
        }
    }

    // endregion

    // region Reading and writing

    private val wrong = arrayOf("-", "null", "\"x\"", "true", "[]", "{}")

    private fun Draws.pick(usual: Array<String>, vararg odd: String): String = if (one(14L)) of(*odd) else of(*usual)

    private fun members(vararg fields: Pair<String, String>) =
        fields.filter { it.second != "-" }.joinToString(",", "{", "}") { "\"${it.first}\":${it.second}" }

    private fun legText(d: Draws, from: Long, to: Long): String = members(
        "line" to d.pick(arrayOf("1", "2", "${Long.MAX_VALUE}"), *wrong),
        "pattern" to d.pick(arrayOf("-", "null", "0", "2", "9223372036854775806"), "9223372036854775807", "-1", "\"x\"", "9223372036854775808"),
        "direction" to d.pick(arrayOf("\"outbound\"", "\"inbound\""), "\"up\"", *wrong),
        "from" to d.pick(arrayOf("$from"), "0", *wrong),
        "to" to d.pick(arrayOf("$to"), "$from", *wrong),
    )

    private fun journeyText(d: Draws): String {
        val count = if (d.one(10L)) 0 else if (d.one(40L)) 32 + d.index(2) else 1 + d.index(3)
        val legs = List(count) { legText(d, it + 1L, it + 2L) }
        val origin = d.pick(arrayOf("1"), "2", "0", *wrong)
        val destination = d.pick(arrayOf("${count + 1}"), "1", *wrong)
        val current = d.pick(arrayOf("0", "${maxOf(0, count - 1)}"), "$count", "-1", *wrong)
        val list = if (d.one(40L)) d.of(*wrong) else "[${joined(legs)}]"
        return members("origin" to origin, "destination" to destination, "legs" to list, "current" to current)
    }

    private fun read(text: String, decode: (JsonValue) -> MultiRegionEncodable): String = try {
        json(decode(MultiRegionJson.parse(text)))
    } catch (_: MultiRegionDecodingException) {
        "refused"
    }

    @Test
    fun savedValuesReadAndWriteAsGameCores() = assertAnswers(21_572L, 15_003, "22f1d297c1d62e37") { d ->
        fun number(vararg usual: String) = d.pick(arrayOf(*usual), "-7", "${Long.MAX_VALUE}", *wrong)
        repeat(2_500) {
            line(read(legText(d, 1L, 2L), PaxJourneyLeg::fromJson))
            line(read(journeyText(d), PaxJourney::fromJson))
            val parts = List(1 + d.index(3)) { Triple(journeyText(d), 1L + d.next(100L), d.next(100L) - 50L) }
            val balance = members(
                "origin" to number("1"), "destination" to number("2"), "journeys" to "[${joined(parts.map { it.first })}]",
                "weights" to "[${joined(parts.map { it.second })}]", "balances" to "[${joined(parts.map { it.third })}]",
            )
            line(read(balance, PaxJourneyRouteBalance::fromJson))
            val demand = members(
                "kind" to d.pick(arrayOf("\"residential\"", "\"office\"", "\"shopping\"", "\"scenic\"", "\"civic\""), "\"home\"", *wrong),
                "dailyTrips" to d.pick(arrayOf("0", "1000", "1000000"), "1000001", "-1", *wrong),
                "hinterland" to d.pick(arrayOf("-", "0", "100000000", "null"), "100000001", "-1", "\"x\""),
                "homeShare" to d.pick(arrayOf("-", "0", "1000", "null", "400"), "1001", "-1", "\"x\""),
            )
            line(read(demand, StationDemand::fromJson))
            val places = List(d.index(3)) {
                members(
                    "station" to number("${it + 1}"), "base" to number("10", "0"), "counted" to number("5"), "lastGrowth" to number("15", "-2"),
                    "lastService" to number("-", "0", "900"), "lastReached" to number("-", "0", "5"),
                )
            }
            line(read(members("places" to if (d.one(20L)) d.of(*wrong) else "[${joined(places)}]"), TownGrowth::fromJson))
            val id = number("1", "12")
            line(read(members("id" to id, "stations" to if (d.one(20L)) d.of(*wrong) else "[${number("1").replace("-", "")}]"), TransferGroup::fromJson))
        }
        for (mode in listOf("direct", "network", "both")) line(read("\"$mode\"") { MultiRegionJson.asEnum<PaxJourneyRoutingMode>(it) })
    }

    @Test
    fun aJourneyMustEndAtItsDestination() {
        val journey = PaxJourney.of(1L, listOf(leg(1L, 1L, 2L), leg(2L, 2L, 3L)))!!
        val saved = json(journey)
        assertEquals(journey, PaxJourney.fromJson(MultiRegionJson.parse(saved)))
        assertEquals("refused", read(saved.replace("\"destination\":3", "\"destination\":4"), PaxJourney::fromJson))
        assertEquals("refused", read(saved.replace("\"origin\":1", "\"origin\":4"), PaxJourney::fromJson))
    }

    private fun savedWorld(name: String) =
        MultiRegionJsonObject(MultiRegionJsonObject(MultiRegionJson.parse(repository("SaveFixtures/$name.json"))).value("world"))

    @Test
    fun saveFixturesReadAndWriteAsTheyWere() {
        fun same(saved: JsonValue, decode: (JsonValue) -> MultiRegionEncodable) = assertEquals(MultiRegionJson.encode(saved), json(decode(saved)))
        val counts = IntArray(4)
        for (name in listOf("v11-network-transfer", "v15-transfer-group", "v29-building-sale", "v41-duplicate-route-journeys", "v67-tidal-demand", "v70-mode-shift")) {
            val world = savedWorld(name)
            val stations = world.list("stations") { MultiRegionJsonObject(it).long("id") }.toSet()
            for (balance in world.optional("passengerRouteBalances")?.let { json -> MultiRegionJson.list(json) { it } }.orEmpty()) {
                same(balance, PaxJourneyRouteBalance::fromJson)
                counts[0] += 1
            }
            for (record in world.list("passengers", ::MultiRegionJsonObject)) {
                record.optional("demand")?.let { same(it, StationDemand::fromJson) }?.also { counts[1] += 1 }
                for (group in record.optional("waiting")?.let { MultiRegionJson.list(it, ::MultiRegionJsonObject) }.orEmpty()) {
                    group.optional("journey")?.let { same(it, PaxJourney::fromJson) }?.also { counts[2] += 1 }
                }
            }
            world.optional("townGrowth")?.let {
                same(it, TownGrowth::fromJson)
                assertNull(TownGrowthEngine.problem(TownGrowth.fromJson(it), stations))
                counts[3] += 1
            }
            world.optional("transferGroups")?.let { saved ->
                val groups = MultiRegionJson.list(saved, TransferGroup::fromJson)
                assertEquals(MultiRegionJson.encode(saved), MultiRegionJson.encode(groups))
                assertNull(TransferGroupEngine.problem(TransferGroupWorld(stations, groups, world.long("nextTransferGroupID"))))
            }
        }
        assertTrue("read ${counts.toList()}", counts.all { it > 0 })
    }

    // endregion

    // region Demand

    @Test
    fun tidalDemandFollowsTheHomeShare() {
        val home = StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 1_000L)
        assertEquals(StationDemandEngine.MORNING_PEAK, home.departureShape(tidal = false))
        assertEquals(StationDemandEngine.TIDAL_MORNING, home.departureShape(tidal = true))
        assertEquals(StationDemandEngine.TIDAL_EVENING, home.arrivalShape(tidal = true))
        assertEquals(StationDemandEngine.TIDAL_EVENING, home.copy(homeShare = 0L).departureShape(tidal = true))
        val shops = StationDemand(SubsidiaryDemandKind.SHOPPING, 1_000L)
        assertEquals("shops keep their hours", shops.departureShape(tidal = false), shops.departureShape(tidal = true))
        assertEquals("a game starts on a Monday", listOf(1, 6, 0, 1), listOf(0L, 5L, 6L, 7L).map(StationDemandEngine::weekday))
        assertEquals(840L, home.trips(6L))
    }

    @Test
    fun demandIsGameCores() = assertAnswers(21_574L, 9_015, "72aba3306fb2016e") { d ->
        val kinds = SubsidiaryDemandKind.entries
        with(StationDemandEngine) {
            for (shape in listOf(DAY_SHAPE, WEEKEND_SHAPE, TIDAL_DAY_SHAPE, TIDAL_WEEKEND_SHAPE, WEEKDAY_FACTORS)) line(joined(shape))
            for (kind in kinds) for (shape in listOf(departureShape(kind), arrivalShape(kind))) line(joined(shape))
        }
        repeat(3_000) {
            val kind = kinds[d.index(5)]
            val trips = d.next(1_000_001L)
            val home = if (d.one(2L)) null else d.next(1_001L)
            val day = d.next(4_000L) - 2_000L
            val demand = StationDemand(kind, trips, d.next(100_000_001L), home)
            line("${StationDemandEngine.weekday(day)} ${StationDemandEngine.isWeekend(day)} ${demand.trips(day)} ${demand.isValid} ${demand.tidalHomeShare ?: "none"}")
            val tidal = !d.one(4L)
            line("${joined(demand.departureShape(tidal))}|${joined(demand.arrivalShape(tidal))}")
            val odd = StationDemand(kind, d.next(1_000_004L) - 1L, if (d.one(2L)) 0L else d.next(5L) + 99_999_998L, if (d.one(2L)) null else d.next(1_100L) - 50L)
            val few = StationDemand(kind, d.of(-1L, 0L, 1_000_000L, 1_000_001L), d.of(-1L, 0L), d.of(null, -1L, 0L, 1_000L, 1_001L))
            line("${odd.isValid} ${few.isValid} ${json(odd)}")
        }
    }

    // endregion

    // region Town growth

    /** `TownGrowthTests.testTheRate`. */
    @Test
    fun theRateOfGrowth() {
        assertEquals("more than the trips is whole", 10L, TownGrowth.growth(Long.MAX_VALUE / 2L, 1_000L, 0L))
        assertEquals("nothing overflows", 10L, TownGrowth.growth(Long.MAX_VALUE, Long.MAX_VALUE, 0L))
        assertEquals(-2L, TownGrowth.growth(0L, 1_000L, 3L))
        assertEquals(6L, TownGrowth.growth(500L, 1_000L, 1L))
        assertEquals("at most 1 % and five stations", 15L, TownGrowth.growth(2_000L, 1_000L, 9L))
    }

    @Test
    fun midnightsGrowAServedTown() {
        val demand = StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 1_000L, homeShare = 700L)
        val start = TownGrowthEngine.setTownGrowth(TownGrowthWorld(passengers = listOf(TownGrowthRecord(1L, demand, 5L))), true)
        val seen = TownGrowthEngine.growTowns(start, emptyMap())!!
        assertEquals("the first midnight only takes note", TownGrowthPlace(1L, base = 1_000L, counted = 5L), TownGrowthEngine.place(seen.world, 1L))
        assertFalse(seen.forgetsPlan)
        val served = seen.world.copy(passengers = seen.world.passengers.map { it.copy(arrived = 1_005L) })
        val grown = TownGrowthEngine.growTowns(served, TownGrowthEngine.reachedStations(listOf(1L, 2L, 1L)))!!
        assertTrue(grown.forgetsPlan)
        assertEquals("1 % and two stations, without a home share", StationDemand(demand.kind, 1_012L), grown.world.passengers.single().demand)
        assertEquals(12L, TownGrowthEngine.place(grown.world, 1L)!!.lastGrowth)

        val short = served.copy(lastShort = listOf(1L))
        assertNull("the land grows instead", TownGrowthEngine.growTowns(short.copy(landDemand = true), emptyMap()))
        val free = TownGrowthEngine.growTowns(short.copy(isManaged = false), emptyMap())!!.world
        assertEquals("free play stays as set", served.copy(isManaged = false, lastShort = emptyList()), free)
        assertSame("already on", short, TownGrowthEngine.setTownGrowth(short, true))
        assertEquals(served.copy(growth = null, lastShort = emptyList()), TownGrowthEngine.setTownGrowth(short, false))
    }

    @Test
    fun townGrowthIsGameCores() = assertAnswers(21_575L, 12_000, "06e312c15724a06d") { d ->
        fun show(world: TownGrowthWorld) =
            "${json(world.growth)}|${joined(world.passengers.map { json(it.demand) }, " ")}|${world.lastShort?.let { joined(it) } ?: "none"}"
        repeat(1_500) {
            val places = ArrayList<TownGrowthPlace>()
            val records = List(6) { i ->
                val kind = SubsidiaryDemandKind.entries[d.index(5)]
                val trips = if (d.one(8L)) 0L else if (d.one(6L)) 1L + d.next(5L) else if (d.one(6L)) 1_000_000L - d.next(20_000L) else 1L + d.next(50_000L)
                val hinterland = if (d.one(4L)) d.next(1_000L) else 0L
                val home = if (d.one(4L)) d.next(1_001L) else null
                val arrived = d.next(100_000L)
                val demand = if (d.one(5L)) null else StationDemand(kind, trips, hinterland, home)
                if (d.one(2L)) {
                    val base = if (d.one(3L)) 1L + d.next(60_000L) else maxOf(1L, trips - d.next(trips / 2L + 1L))
                    places += TownGrowthPlace(i + 1L, base, arrived - d.next(arrived + 1L), d.next(30L) - 10L, d.next(1_001L), d.next(6L))
                }
                TownGrowthRecord(i + 1L, demand, arrived)
            }
            val managed = !d.one(8L)
            val growth = if (d.one(8L)) null else TownGrowth(places)
            val short = if (d.one(3L)) (if (d.one(2L)) listOf(1L, 3L) else emptyList()) else null
            var world = TownGrowthWorld(growth, records, managed, landDemand = false, lastShort = short)
            repeat(4) {
                val reached = HashMap<Long, Long>()
                val passengers = world.passengers.map { record ->
                    if (d.one(2L)) reached[record.station] = d.next(8L)
                    if (d.one(3L)) record else record.copy(arrived = record.arrived + d.next(2L * (record.demand?.dailyTrips ?: 0L) + 2L))
                }
                val midnight = TownGrowthEngine.growTowns(world.copy(passengers = passengers), reached)!!
                world = midnight.world
                line("${midnight.forgetsPlan} ${show(world)}")
            }
            line(json(TownGrowthEngine.place(world, 1L + d.next(7L))))
            line(show(TownGrowthEngine.setTownGrowth(world, d.one(2L))))
            val broken = places.map { place ->
                if (!d.one(6L)) return@map place
                when (d.index(5)) {
                    0 -> place.copy(counted = -1L)
                    1 -> place.copy(lastGrowth = d.next(3_000L) - 1_500L)
                    2 -> place.copy(lastService = d.next(1_300L) - 100L)
                    3 -> place.copy(lastReached = d.next(9L) - 1L)
                    else -> TownGrowthPlace(1L + d.next(8L), d.of(0L, 1L, 1_000_000L, 1_000_001L), 0L)
                }
            }
            line(TownGrowthEngine.problem(TownGrowth(broken), (1L..6L).toSet()) ?: "none")
            val served = d.next(3_000L) - 500L
            val trips = d.next(3_000L) - 500L
            val reached = d.next(12L) - 3L
            line("${TownGrowth.growth(served, trips, reached)} ${TownGrowth.serviceShare(served, trips)} ${TownGrowth.reachedCount(reached)}")
        }
    }

    // endregion

    // region Transfer groups

    @Test
    fun theLargerGroupKeepsItsNumber() {
        var world = TransferGroupWorld((1L..9L).toSet())
        fun link(a: Long, b: Long): Long = (TransferGroupEngine.link(world, a, b) as TransferGroupResult.Changed).also { world = it.world }.group
        assertEquals(1L, link(2L, 1L))
        assertEquals(2L, link(3L, 4L))
        assertEquals("5 joins", 2L, link(5L, 3L))
        assertEquals("three against two", 2L, link(1L, 4L))
        assertEquals(listOf(TransferGroup(2L, listOf(1L, 2L, 3L, 4L, 5L))), world.groups)
        assertEquals(TransferGroupResult.Unchanged(2L), TransferGroupEngine.link(world, 1L, 5L))
        assertTrue(TransferGroupEngine.areLinked(world, 1L, 5L))
        assertFalse("not with itself", TransferGroupEngine.areLinked(world, 1L, 1L))
        assertEquals("a dropped number is not handed out again", 3L, link(6L, 7L))
        val left = TransferGroupEngine.unlink(world, 6L) as TransferGroupResult.Changed
        assertEquals("one station is no group", world.groups.dropLast(1), left.world.groups)
        assertEquals(TransferGroupResult.Unchanged(null), TransferGroupEngine.unlink(world, 9L))
        assertEquals(TransferGroupResult.Refused(TransferGroupRefusal.UnknownStation(10L)), TransferGroupEngine.link(world, 10L, 10L))
    }

    @Test
    fun transferGroupsAreGameCores() = assertAnswers(21_576L, 10_400, "ab76faf65655ae09") { d ->
        fun why(refusal: TransferGroupRefusal) = when (refusal) {
            is TransferGroupRefusal.UnknownStation -> "unknown ${refusal.station}"
            TransferGroupRefusal.InvalidTransferGroup -> "same"
            TransferGroupRefusal.IDsExhausted -> "exhausted"
        }
        val stations = (1L..10L).toSet()
        repeat(400) {
            var world = TransferGroupWorld(stations, nextID = if (d.one(10L)) Long.MAX_VALUE - 2L else 1L)
            repeat(25) {
                val op = d.index(6)
                val a = 1L + d.next(11L)
                val b = 1L + d.next(11L)
                var changed = false
                val shown = if (op < 5) {
                    when (val result = if (op < 3) TransferGroupEngine.link(world, a, b) else TransferGroupEngine.unlink(world, a)) {
                        is TransferGroupResult.Refused -> why(result.reason)
                        is TransferGroupResult.Unchanged -> if (op < 3) "g${result.group}" else "ok"
                        is TransferGroupResult.Changed -> {
                            world = result.world
                            changed = true
                            if (op < 3) "g${result.group}" else "ok"
                        }
                    }
                } else {
                    "${json(TransferGroupEngine.group(world, a))} ${TransferGroupEngine.areLinked(world, a, b)}"
                }
                line("$shown|${MultiRegionJson.encode(world.groups)}|${world.nextID}|$changed|${TransferGroupEngine.problem(world) ?: "none"}")
            }
            var id = if (d.one(8L)) 0L else 1L + d.next(2L)
            var station = 0L
            val groups = List(d.index(4)) {
                val members = List(if (d.one(8L)) 1 else 2 + d.index(2)) {
                    station += if (d.one(12L)) 0L else 1L
                    station
                }
                if (d.one(12L)) station -= 1L
                TransferGroup(id, members).also { id += if (d.one(12L)) 0L else 1L }
            }
            val next = id + if (d.one(10L)) -1L else d.next(2L)
            line(TransferGroupEngine.problem(TransferGroupWorld(stations, groups, next)) ?: "none")
        }
    }

    // endregion

    // region Changing platforms

    @Test
    fun theCostsOfAChangeAreGameCores() = assertAnswers(21_577L, 3_804, "b41760c65f0111bf") { d ->
        for (tier in PlatTransferTier.entries) line("${tier.rawValue} ${tier.penaltySeconds}")
        for (kind in PlatTransferKind.entries) {
            repeat(200) {
                val change = PlatTransferChange(kind, d.next(200L), d.next(200L))
                line("${kind.rawValue} ${change.penaltySeconds} ${change.minimumSeconds}")
            }
        }
        repeat(3_000) {
            val units = d.next(if (d.one(2L)) 3_000L else 30_000_000L)
            line(PlatTransferTier.walkSeconds(units * units + if (d.one(3L)) 0L else d.next(2L * units + 1L)))
        }
    }

    private fun track(edges: List<Pair<TrackClearancePoint, TrackClearancePoint>>) = TrackClearanceNetwork(
        nodes = edges.flatMapIndexed { index, (from, to) -> listOf(TrackClearanceNode(2L * index + 1L, from), TrackClearanceNode(2L * index + 2L, to)) },
        edges = edges.indices.map { TrackClearanceEdge(it + 1L, from = 2L * it + 1L, to = 2L * it + 2L) },
    )

    /** `PlatformTransferTests`: A; B 11 m from it; C 5 m the other way; a viaduct V 20 m away and 8 m up; and one 6 m from A. */
    private fun scene(between: Boolean): TrackClearanceNetwork =
        track((listOf(0L to 0L, 704L to 0L, -320L to 0L, -1_280L to 512L) + if (between) listOf(384L to 0L) else emptyList()).map { (y, z) ->
            TrackClearancePoint(40_960L, 80_000L + y, z) to TrackClearancePoint(61_440L, 80_000L + y, z)
        })

    private val stands = (1L..4L).map { PlatTransferPlatform(1L, it, 2_048L, 12_288L) } + PlatTransferPlatform(2L, 1L, 13_000L, 15_000L)

    @Test
    fun theKindOfEachChange() {
        val (a, b, c, v) = stands
        val network = scene(between = false)
        fun change(from: PlatTransferPlatform, to: PlatTransferPlatform) = PlatformTransferEngine.change(network, from, to)
        val across = PlatTransferChange(PlatTransferKind.ACROSS_PLATFORM)
        assertEquals(across, change(a, a))
        assertEquals(across, change(a, b))
        assertEquals(across, change(b, a))
        assertEquals(720L to 60L, across.penaltySeconds to across.minimumSeconds)
        assertEquals("no platform fits in 5 m", PlatTransferChange(PlatTransferKind.SAME_LEVEL, walkSeconds = 4L), change(a, c))
        val up = change(a, v)!!
        assertEquals(PlatTransferChange(PlatTransferKind.OTHER_LEVEL, walkSeconds = 15L, climbSeconds = 60L), up)
        assertEquals(1_155L to 120L, up.penaltySeconds to up.minimumSeconds)
        val asked = ArrayList<Long>()
        val saving = PlatTransferClimbSaving { _, heightA, _, heightB, steps -> 25L.also { asked += listOf(heightA, heightB, steps) } }
        assertEquals("decision 1854: escalators save some of the climb", up.copy(climbSeconds = 35L), PlatformTransferEngine.change(network, a, v, saving))
        assertEquals("the two steps between the platforms' heights", 2L, asked[2])
        assertEquals("nothing to climb, nothing to ask", across, PlatformTransferEngine.change(network, a, b, saving))
        assertEquals(3, asked.size)
        assertNull("another station", change(a, stands[4]))
        assertNull("no such track", change(a, a.copy(edge = 9L)))
        assertEquals("a track between", PlatTransferKind.SAME_LEVEL, PlatformTransferEngine.change(scene(between = true), a, b)!!.kind)
    }

    /** Where GameCore draws the line: a track between counts up to 3 m above or below, and two tracks are side by side within 20°. */
    @Test
    fun anIslandsLimits() {
        fun kind(rise: Long, y: Long, between: Long?): PlatTransferKind {
            fun level(from: Long, to: Long, z: Long) = TrackClearancePoint(40_960L, 80_000L + from, z) to TrackClearancePoint(61_440L, 80_000L + to, z)
            val network = track(listOfNotNull(level(0L, 0L, 0L), level(y, y + rise, 0L), between?.let { level(384L, 384L, it) }))
            val first = PlatTransferPlatform(1L, 1L, 0L, 2_000L)
            return PlatformTransferEngine.change(network, first, first.copy(edge = 2L))!!.kind
        }
        assertEquals(PlatTransferKind.SAME_LEVEL, kind(rise = 0L, y = 704L, between = 192L))
        assertEquals(PlatTransferKind.ACROSS_PLATFORM, kind(rise = 0L, y = 704L, between = 193L))
        assertEquals(PlatTransferKind.ACROSS_PLATFORM, kind(rise = 7_500L, y = 300L, between = null))
        assertEquals(PlatTransferKind.SAME_LEVEL, kind(rise = 7_562L, y = 300L, between = null))
        assertEquals(PlatTransferKind.SAME_LEVEL, kind(rise = 8_000L, y = 300L, between = null))
    }

    @Test
    fun aLineStandsAtThePlatformItNames() {
        val (a, b, c) = stands
        val west = PlatTransferLine(1L, listOf(3L, 1L), listOf(PlatTransferPreference(0, 1, a)))
        val east = PlatTransferLine(2L, listOf(1L, 4L), listOf(PlatTransferPreference(1, 0, b)))
        val world = PlatTransferWorld(scene(between = false), listOf(west, east))
        assertEquals("arriving, and turning back from there", listOf(a, a, b, b), PlatformTransferEngine.platformCalls(world, 1L).map { it.platform })
        val memo = PlatTransferMemo()
        repeat(2) { assertEquals(PlatTransferKind.ACROSS_PLATFORM, memo.change(world, leg(1L, 3L, 1L), leg(2L, 1L, 4L)).kind) }
        val list = west.copy(preferences = listOf(PlatTransferPreference(0, 1, a, alternates = listOf(c))))
        val free = PlatTransferWorld(world.network, listOf(list, east))
        assertEquals("a list names none", PlatTransferChange.UNKNOWN, PlatformTransferEngine.change(free, leg(1L, 3L, 1L), leg(2L, 1L, 4L)))
    }

    private fun show(change: PlatTransferChange?): String =
        change?.run { "${kind.rawValue} $walkSeconds $climbSeconds $penaltySeconds $minimumSeconds" } ?: "none"

    /** A thousand stations of two to six tracks each; [BUILT] says which of them GameCore let be built. */
    @Test
    fun changesBetweenPlatformsAreGameCores() = assertAnswers(21_578L, 16_086, "4d20cbbd8c88afb9") { d ->
        val ways = arrayOf(longArrayOf(1L, 0L, 1L), longArrayOf(0L, 1L, 1L), longArrayOf(3L, 4L, 5L), longArrayOf(-12L, 5L, 13L), longArrayOf(8L, -15L, 17L), longArrayOf(-1L, 0L, 1L))
        val offsets = arrayOf(0L, 420L, 500L, 519L, 520L, 530L, 600L, 900L, 1_100L, 1_400L, 1_500L, 1_501L, 1_700L, 2_500L, -450L, -530L, -1_000L)
        val heights = arrayOf(0L, 0L, 0L, 0L, 0L, 192L, 255L, 256L, 257L, 512L, 600L, 1_100L, -512L)
        var asked = 0
        repeat(1_000) {
            val (wx, wy, wl) = d.of(*ways)
            val bulge = if (d.one(2L)) 0L else d.next(1_600L) - 800L
            val level = d.of(*heights)
            val nodes = ArrayList<TrackClearanceNode>()
            val edges = ArrayList<TrackClearanceEdge>()
            val platforms = ArrayList<PlatTransferPlatform>()
            repeat(2 + d.index(5)) {
                val across = d.of(*offsets) * 64L / 100L
                val start = d.next(3_000L) - 1_500L
                val long = 5_000L + d.next(16_000L)
                val skew = if (d.one(3L)) d.next(9_000L) - 4_500L else 0L
                val z0 = if (d.one(3L)) d.of(*heights) else level
                val z1 = if (d.one(8L)) z0 + d.next(200L) - 100L else z0
                fun at(along: Long, side: Long) = CatalogPlanPoint(500_000L + (wx * along - wy * side) / wl, 500_000L + (wy * along + wx * side) / wl)
                val first = at(start, across)
                val last = at(start + long, across + skew)
                var ends = listOf(TrackClearancePoint(first.x, first.y, z0), TrackClearancePoint(last.x, last.y, z1))
                var controls = listOf(at(start + long / 3L, across + bulge), at(start + 2L * long / 3L, across + skew + bulge))
                if (d.one(3L)) {
                    ends = ends.reversed()
                    controls = controls.reversed()
                }
                val curved = bulge != 0L && !d.one(6L)
                val built = BUILT[asked / 4].digitToInt(16) shr (3 - asked % 4) and 1 == 1
                asked += 1
                if (!built) return@repeat
                val id = edges.size + 1L
                nodes += TrackClearanceNode(2L * id - 1L, ends[0])
                nodes += TrackClearanceNode(2L * id, ends[1])
                val curve = if (curved) TrackClearanceCurve.Cubic(controls[0], controls[1]) else TrackClearanceCurve.Straight
                edges += TrackClearanceEdge(id, 2L * id - 1L, 2L * id, curve)
                val length = TrackClearanceGeometry.of(ends[0], ends[1], curve)!!.length
                repeat(1 + d.index(2)) {
                    val from = d.next(length / 2L)
                    val end = if (d.one(40L)) length + 1L else from + 1L + d.next(length - from)
                    platforms += PlatTransferPlatform(if (d.one(20L)) 2L else 1L, id, from, end)
                }
            }
            val network = TrackClearanceNetwork(nodes, edges)
            for (a in platforms) for (b in platforms) line(show(PlatformTransferEngine.change(network, a, b)))
        }
    }

    @Test
    fun thePlatformsLinesNameAreGameCores() = assertAnswers(21_579L, 19_500, "494a26b10d40bb7a") { d ->
        val network = scene(between = false)
        fun show(platform: PlatTransferPlatform?) = platform?.let { "${it.station}/${it.edge - 1L}" } ?: "-"
        fun preferences(calls: List<Int>) = List(d.index(9)) {
            val i = d.index(calls.size)
            val j = (i + 1) % calls.size
            val flip = d.one(2L)
            val platform = stands[d.index(5)]
            val alternates = if (d.one(12L)) listOf(stands[d.index(5)]) else emptyList()
            val lane = if (d.one(8L)) (if (d.one(2L)) PlatTransferLane.LOCAL else PlatTransferLane.EXPRESS) else null
            PlatTransferPreference(calls[if (flip) j else i], calls[if (flip) i else j], platform, alternates, lane)
        }
        repeat(1_500) {
            val lines = (1L..3L).map { number ->
                val stops = List(2 + d.index(4)) { 1L + d.next(if (d.one(2L)) 2L else 5L) }
                val isRing = d.one(3L)
                val isFreight = d.one(6L)
                val own = preferences(stops.indices.toList())
                val patterns = if (isRing) emptyList() else List(d.index(3)) {
                    val picked = stops.indices.filter { !d.one(3L) }.let { if (it.size < 2) listOf(0, stops.size - 1) else it }
                    PlatTransferPattern(picked, preferences(picked))
                }
                PlatTransferLine(2L * number, stops, own, patterns, isRing, isFreight)
            }
            val world = PlatTransferWorld(network, lines)
            for (station in 1L..5L) {
                line(PlatformTransferEngine.platformCalls(world, station).joinToString(" ") {
                    "${it.line}:${it.pattern ?: "none"}:${it.direction.rawValue}:${show(it.platform)}"
                })
            }
            val memo = PlatTransferMemo()
            fun ridden(from: Long, to: Long): PaxJourneyLeg {
                val line = if (d.one(20L)) 9L else 2L * (1L + d.next(3L))
                val pattern = d.of(null, null, 0L, 1L, 5L, -1L)
                return PaxJourneyLeg(line, pattern, if (d.one(2L)) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND, from, to)
            }
            repeat(8) {
                val at = 1L + d.next(2L)
                val onward = if (d.one(5L)) 3L - at else at
                val arriving = ridden(3L + d.next(3L), at)
                val departing = ridden(onward, 3L + d.next(3L))
                val stand = PlatformTransferEngine.designatedPlatform(world, arriving, arriving.to)
                val next = PlatformTransferEngine.designatedPlatform(world, departing, departing.from)
                line("${show(stand)} ${show(next)} ${show(memo.change(world, arriving, departing))}")
            }
        }
    }

    // endregion

    // region Routes worked out ahead

    private fun show(path: PaxRouteCacheSearchedPath) = with(path) {
        "$line:${pattern ?: "none"}:${direction.rawValue}:${joined(stations)}:${joined(runSeconds)}:$headway:$isRing:$dwellSeconds:" +
            joined(platforms.map { it?.let { one -> "${one.station}/${one.edge}" } ?: "-" })
    }

    private fun show(changes: Map<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange>): String =
        joined(changes.entries.sortedBy { it.key.first.station }.map { (pair, change) ->
            "${pair.first.station}/${pair.first.edge}>${pair.second.edge}/${change.kind.rawValue}/${change.walkSeconds}/${change.climbSeconds}"
        }, " ")

    private fun shown(walks: Map<Long, List<PaxRouteCacheWalk>>) =
        walks.keys.sorted().joinToString(" ") { from -> "$from>${walks.getValue(from).joinToString(",") { "${it.to}/${it.seconds}/${it.tier.rawValue}" }}" }

    @Test
    fun theMemoIsGameCores() = assertAnswers(215_710L, 22_800, "ec84f30858960acf") { d ->
        val metres = listOf(10L, 30L, 100L, 300L, 900L)
        val tiers = listOf(PlatTransferTier.OVERLAP, PlatTransferTier.SAME_PLATFORM, PlatTransferTier.PASSAGE, PlatTransferTier.VIRTUAL, PlatTransferTier.VIRTUAL)
        fun platform(station: Long, edge: Long) = PlatTransferPlatform(station, edge, 0L, 5L)
        fun change() = PlatTransferChange(PlatTransferKind.entries[d.index(4)], walkSeconds = d.next(20L), climbSeconds = 30L * d.next(3L))
        fun path(): PaxRouteCachePath {
            val stations = mutableListOf(1L + d.next(9L))
            repeat(1 + d.index(3)) { stations += 1L + (stations.last() + d.next(3L)) % 9L }
            val line = 1L + d.next(4L)
            val pattern = if (d.one(4L)) 0L else null
            val runs = stations.drop(1).map { 60L * (1L + d.next(3L)) }
            val platforms = if (d.one(2L)) stations.map { if (d.one(2L)) null else platform(it, 1L + d.next(2L)) } else emptyList()
            val direction = if (d.one(2L)) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND
            val headway = 1L + d.next(3L)
            val isRing = d.one(6L)
            val capacity = d.next(3L)
            val dwell = if (d.one(4L)) 30L else 60L
            return PaxRouteCachePath(PaxRouteCacheSearchedPath(line, pattern, direction, stations, runs, headway, isRing, dwell, platforms), capacity)
        }
        repeat(400) {
            val pool = ArrayList<PaxRouteCacheGraph>()
            for (k in 0..<7) {
                if (k > 0 && !d.one(4L)) {
                    val old = pool[d.index(k)]
                    val paths = old.paths.toMutableList()
                    var changes = old.platformChanges
                    val i = d.index(paths.size)
                    when (d.index(5)) {
                        0 -> paths += path()
                        1 -> if (paths.size > 1) paths.removeAt(i)
                        2 -> paths[i] = paths[i].copy(dailyCapacity = paths[i].dailyCapacity + 1L)
                        3 -> paths[i] = with(paths[i]) { copy(searched = searched.copy(platforms = listOf(platform(searched.stations[0], 3L)))) }
                        else -> {
                            val station = 1L + d.next(9L)
                            changes = changes + ((platform(station, 1L) to platform(station, 2L)) to change())
                        }
                    }
                    pool += old.copy(paths = paths, platformChanges = changes)
                } else {
                    val paths = List(1 + d.index(4)) { path() }
                    val walks = HashMap<Long, List<PaxRouteCacheWalk>>()
                    for (station in 1L..9L) if (d.one(6L)) {
                        walks[station] = List(1 + d.index(2)) {
                            val to = 1L + d.next(9L)
                            val far = d.index(5)
                            PaxRouteCacheWalk(to, PlatTransferTier.walkSeconds(metres[far] * 64L * metres[far] * 64L), tiers[far])
                        }
                    }
                    val closed = (1L..9L).filter { d.one(12L) }.toSet()
                    val changes = HashMap<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange>()
                    for (station in 1L..9L) if (d.one(3L)) changes[platform(station, 1L) to platform(station, 2L)] = change()
                    pool += PaxRouteCacheGraph(paths, walks, closed, changes)
                }
            }
            for (graph in pool) {
                val (parts, partOf) = PaxRouteCacheMemo.components(graph)
                val shown = parts.joinToString(";") {
                    "${joined(it.paths.map(::show), " ")}|${shown(it.walks)}|${joined(it.closed.sorted())}|${show(it.platformChanges)}"
                }
                line("$shown#${partOf.keys.sorted().joinToString(",") { "$it=${partOf[it]}" }}")
            }
            val memos = MutableList(2) { PaxRouteCacheMemo<Long>() }
            for (step in 0L..<50L) {
                val m = d.index(2)
                val op = d.index(7)
                val pair = PaxRouteCachePair(1L + d.next(9L), 1L + d.next(9L))
                memos[m] = when {
                    op < 2 -> memos[m].use(pool[d.index(7)])
                    op < 6 -> memos[m].with(mapOf(pair to listOf(step)))
                    else -> memos[m].absorb(memos[1 - m])
                }
                val asked = d.next(9L) + 1L
                val held = (1L..9L).flatMap { from -> (1L..9L).mapNotNull { to -> memos[m][PaxRouteCachePair(from, to)]?.let { "$from-$to:${joined(it)}" } } }
                line("${memos[m].count} ${memos[m].hasChoices(asked)} ${joined(held, " ")}")
            }
        }
    }

    /** Decision 2168: a platform moved, or a change grown longer, is worked out again where it is, and nowhere else. */
    @Test
    fun aPlatformMovedDropsTheChoicesOfItsOwnPartOnly() {
        fun platform(station: Long, edge: Long) = PlatTransferPlatform(station, edge, 0L, 5L)
        fun path(line: Long, stations: List<Long>, platforms: List<PlatTransferPlatform?> = emptyList()) = PaxRouteCachePath(
            PaxRouteCacheSearchedPath(line, null, PaxJourneyDirection.OUTBOUND, stations, listOf(60L), 5L, isRing = false, platforms = platforms),
        )
        val island = PlatTransferChange(PlatTransferKind.ACROSS_PLATFORM)
        val footbridge = PlatTransferChange(PlatTransferKind.SAME_LEVEL, walkSeconds = 4L)
        val (a, b, c) = listOf(1L, 2L, 3L).map { platform(2L, it) }
        fun graph(at: PlatTransferPlatform, change: PlatTransferChange) = PaxRouteCacheGraph(
            listOf(path(1L, listOf(1L, 2L), listOf(null, a)), path(2L, listOf(2L, 3L), listOf(at, null)), path(3L, listOf(7L, 8L))),
            platformChanges = mapOf((a to at) to change),
        )
        val near = PaxRouteCachePair(1L, 3L)
        val far = PaxRouteCachePair(7L, 8L)
        val memo = PaxRouteCacheMemo<Long>().use(graph(b, island)).with(mapOf(near to listOf(12L), far to listOf(5L)))
        for ((case, moved) in mapOf("another platform" to graph(c, footbridge), "the island gone" to graph(b, footbridge))) {
            val after = memo.use(moved)
            assertNull(case, after[near])
            assertFalse(case, after.hasChoices(1L))
            assertEquals("$case, elsewhere", listOf(5L), after[far])
            assertEquals("$case, and back", listOf(12L), after.use(graph(b, island))[near])
        }
    }

    /** GameCore's own route graphs of a small world, by the levels its four lines run at. */
    private class SavedWorld(text: String) : PaxRouteCacheSource<Long> {
        private val times = text.substringBefore("\n\n").lines().map { it.substringBefore(' ').toLong() to it.substringAfter(' ').toList() }
        private val graphs = text.substringAfter("\n\n").lines().associate { it.substringBefore(' ').toList() to graph(it.substringAfter(' ')) }

        override fun serviceLevels(time: GameTime): List<Char?> =
            times.last { it.first <= Math.floorMod(time.seconds, GameTime.SECONDS_PER_DAY) / 60L }.second.map { level -> level.takeIf { it != '-' } }

        override fun graph(time: GameTime): PaxRouteCacheGraph = graphs.getValue(serviceLevels(time).map { it ?: '-' })

        override fun choices(graph: PaxRouteCacheGraph, origin: Long, destination: Long): List<Long> = listOf(1L)

        private fun graph(text: String): PaxRouteCacheGraph {
            fun numbers(list: String) = list.split(',').map(String::toLong)
            val paths = text.substringBefore('|').split(' ').filter { it.isNotEmpty() }.map {
                val parts = it.split(':')
                val direction = PaxJourneyDirection.entries.first { way -> way.rawValue == parts[2] }
                val searched = PaxRouteCacheSearchedPath(
                    parts[0].toLong(), parts[1].toLongOrNull(), direction, numbers(parts[3]), numbers(parts[4]), parts[5].toLong(), parts[6].toBoolean(), parts[7].toLong(),
                )
                PaxRouteCachePath(searched, parts[8].toLong())
            }
            val walks = text.substringAfter('|').split(' ').filter { it.isNotEmpty() }.associate { from ->
                from.substringBefore('>').toLong() to from.substringAfter('>').split(',').map {
                    val (to, seconds, tier) = it.split('/')
                    PaxRouteCacheWalk(to.toLong(), seconds.toLong(), PlatTransferTier.entries.first { one -> one.rawValue == tier })
                }
            }
            return PaxRouteCacheGraph(paths, walks)
        }
    }

    @Test
    fun theRoutesToWorkOutAheadAreGameCores() = assertAnswers(215_711L, 5_913, "6a6306fa79f9855d") { d ->
        val source = SavedWorld(WORLD)
        val day = GameTime.SECONDS_PER_DAY
        repeat(400) {
            var stations = (1L..9L).map { PaxRouteCacheStation(it, hasDemand = true) }
            var memo = PaxRouteCacheMemo<Long>()
            repeat(6) {
                val now = if (d.one(30L)) Long.MAX_VALUE - d.next(5_000L)
                else if (d.one(3L)) day * d.next(3L) + 60L * (320L + d.next(150L)) + d.next(60L) else d.next(300_000L)
                val clock = PaxRouteCacheClock(GameTime(now), TENTHS_PER_TICK[d.index(7)], pendingTenths = d.next(10L))
                val ticks = if (d.one(4L)) d.next(8_000L) else if (d.one(40L)) Long.MAX_VALUE - d.next(50L) else d.next(12L)
                val seconds = clock.seconds(ticks)
                line(seconds ?: "none")
                if (now > 1_000_000L || (seconds ?: 0L) > 1_000_000L) return@repeat
                stations = stations.map { if (d.one(10L)) it.copy(hasDemand = !it.hasDemand) else it }
                if (d.one(5L)) {
                    val turned = 1L + d.next(9L)
                    stations = stations.map { if (it.station == turned) it.copy(allowsEntry = !it.allowsEntry) else it }
                }
                val mode = if (d.one(25L)) PaxJourneyRoutingMode.DIRECT else PaxJourneyRoutingMode.NETWORK
                val world = PaxRouteCacheWorld(mode, clock, stations, isPlanCurrent = d.index(5) > 2, memo)
                val work = PassengerRouteCacheEngine.routesToWorkOut(world, source, ticks)
                if (work == null) {
                    line("none")
                    return@repeat
                }
                line("${work.time.seconds} ${joined(work.origins)} ${work.graph == source.graph(work.time)}")
                val some = work.origins.take(1 + d.index(work.origins.size))
                val cache = PassengerRouteCacheEngine.workOut(work, stations, source, if (d.one(3L)) null else some)
                val after = PassengerRouteCacheEngine.take(world, cache)
                memo = after.memo
                line("${cache.pairs} ${PassengerRouteCacheEngine.cache(after).pairs}")
            }
        }
    }

    @Test
    fun routesWorkedOutAheadAreNotWorkedOutAgain() {
        val source = SavedWorld(WORLD)
        val stations = listOf(3L, 1L, 2L).map { PaxRouteCacheStation(it, hasDemand = true) }
        val early = PaxRouteCacheClock(GameTime(359L * 60L), tenthsPerTick = 600L)
        val world = PaxRouteCacheWorld<Long>(PaxJourneyRoutingMode.NETWORK, early, stations, isPlanCurrent = true)
        assertNull("one tick stops short of 06:00", PassengerRouteCacheEngine.routesToWorkOut(world, source, ticks = 1L))
        val work = PassengerRouteCacheEngine.routesToWorkOut(world, source, ticks = 2L)!!
        assertEquals(PaxRouteCacheWork(GameTime(360L * 60L), listOf(1L, 2L, 3L), source.graph(GameTime.ZERO)), work)
        val ready = PassengerRouteCacheEngine.take(world, PassengerRouteCacheEngine.workOut(work, stations, source))
        assertEquals(9, PassengerRouteCacheEngine.cache(ready).pairs)
        assertNull(PassengerRouteCacheEngine.routesToWorkOut(ready, source, ticks = 2L))
        assertNull("by line only", PassengerRouteCacheEngine.routesToWorkOut(world.copy(routingMode = PaxJourneyRoutingMode.DIRECT), source, ticks = 2L))
    }

    // endregion

    private companion object {
        /** iOS `GameSpeed.tenthsPerTick`, paused first. */
        val TENTHS_PER_TICK = listOf(0L, 1L, 10L, 60L, 600L, 1_200L, 6_000L)

        /** Which of the drawn tracks GameCore built, four to a hexadecimal digit. */
        val BUILT = """
            a77e5de736699be96eedaee2fbfb31ff4d3dbf37af3657f96556773770dc236798d2a5d957e514fee24dc461df9613b8e9a7754973d7363f7a197727
            0d86cf97d26fcb1f3ca34962bf5e99aa566b5979cfe21dfee4ff6f5c5af714c2dbe1fc37f6fcbbbdad7c5e7ee39a3de712f5f5dcd63feec3e3daa32c
            debd3b0f73d2f88fe3a5eb5aaabdc75df39eceec6cfeeefde9e8db9d55ca39515ade778d64b698e59ebe574fcee5ccafaa9d53fac3aa7af767f5b539
            caf76f3df7dc518579bdebcefbbf8c5ff9dc10736e5ff1b7129d356e7dae9c6b90e333cf9ccc79a75fd5ea321dfa9d8ea7d4ee913fb9e6dcf3ea61f3
            cb78b7d5bedf3cd74367ce9ed5c663dad2482f4bf6e9b267d4379ffcac8dd37b77891efcfe3d35b677194f53b27e3717efdf4ffda3f56efc7bb4eeba
            4593a9feb3dd7377cce39beb6fb7d6b5ade55c6fff3bf7478d5dfd5e5a8feef0bb114dbfad6f32ec8e2dbafad1bffa7e5acfbb793b30c334f3b3eefb
            5fef78fcaa6ebeb60b9e6ffdd4eb9ecff6db9f7ec7fbc763ba2bfbabf32fbddeb9d4a3e938c623639ad278dadd917bf7cab73b3b42f7569a3dbd613a
            d27e5eb5fdb6cddb54bfff322aff71ed7d6bf7ae3b9d57b7367e53e6f27fe30d229f9862ef3bfd771e3ff5c93b8d564dea9399fd33a2e769f737f56b
            2dce51ded9682f65afcde77edefecff3975f0c8
        """.filterNot(Char::isWhitespace)

        /** The minutes of the day the four lines' levels change at, and the route graph GameCore makes of each. */
        val WORLD = """
            0 -l--
            60 ----
            330 -l--
            360 ll-l
            420 pppp
            600 oooo
            960 pppp
            1200 oooo
            1260 llll
            1320 ll-l
            1400 ll--

            ---- |
            -l-- 2:none:outbound:3,4:70:7:false:60:447744 2:none:inbound:4,3:73:7:false:60:447744|
            ll-- 1:none:outbound:1,2,3:70,70:11:false:60:272448 1:none:inbound:3,2,1:73,70:11:false:60:272448 2:none:outbound:3,4:70:7:false:60:447744 2:none:inbound:4,3:73:7:false:60:447744|
            ll-l 1:none:outbound:1,2,3:70,70:11:false:60:272448 1:none:inbound:3,2,1:73,70:11:false:60:272448 2:none:outbound:3,4:70:7:false:60:447744 2:none:inbound:4,3:73:7:false:60:447744 4:none:outbound:7,8:78:7:false:60:407616 4:none:inbound:8,7:81:7:false:60:407616|
            llll 1:none:outbound:1,2,3:70,70:11:false:60:272448 1:none:inbound:3,2,1:73,70:11:false:60:272448 2:none:outbound:3,4:70:7:false:60:447744 2:none:inbound:4,3:73:7:false:60:447744 3:none:outbound:5,6:78:7:false:60:365376 3:none:inbound:6,5:81:7:false:60:365376 4:none:outbound:7,8:78:7:false:60:407616 4:none:inbound:8,7:81:7:false:60:407616|3>5/216/virtual 4>6/244/virtual 5>3/216/virtual 6>4/244/virtual
            oooo 1:none:outbound:1,2,3:70,70:11:false:60:272448 1:none:inbound:3,2,1:73,70:11:false:60:272448 2:none:outbound:3,4:70:7:false:60:447744 2:none:inbound:4,3:73:7:false:60:447744 3:none:outbound:5,6:78:7:false:60:365376 3:none:inbound:6,5:81:7:false:60:365376 4:none:outbound:7,8:78:7:false:60:407616 4:none:inbound:8,7:81:7:false:60:407616|3>5/216/virtual 4>6/244/virtual 5>3/216/virtual 6>4/244/virtual
            pppp 1:none:outbound:1,2,3:70,70:6:false:60:272448 1:none:inbound:3,2,1:73,70:6:false:60:272448 2:none:outbound:3,4:70:4:false:60:447744 2:none:inbound:4,3:73:4:false:60:447744 3:none:outbound:5,6:78:4:false:60:365376 3:none:inbound:6,5:81:4:false:60:365376 4:none:outbound:7,8:78:4:false:60:407616 4:none:inbound:8,7:81:4:false:60:407616|3>5/216/virtual 4>6/244/virtual 5>3/216/virtual 6>4/244/virtual
        """.trimIndent()
    }
}
