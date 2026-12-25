package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2151: high-speed rail, the switch to the road, crowding, patience
 * and the real network's transfers against what GameCore's own five files
 * answered, unmodified, when the same cases ran through them on 2026-12-25
 * (Swift 6.4.4).
 *
 * The readable cases hold Swift's answers as they are. The random ones make
 * the same case from the same seed on both sides (Swift's in a real
 * `GameWorld` where the rule reads one), write every answer down line by line,
 * and compare the FNV-1a of the whole text with that of Swift's.
 */
class PassengerDynamicsTest {
    // MARK: Readable cases, Swift's answers

    @Test
    fun theHighSpeedFareAndShareTurnWhereSwiftsDo() {
        // Units, share in thousandths, fare in cents.
        val swift = listOf(
            Triple(639_999L, 0L, 1_300L), Triple(640_000L, 0L, 1_400L), Triple(644_479L, 0L, 1_400L),
            Triple(644_480L, 1L, 1_400L), Triple(5_119_999L, 999L, 10_800L), Triple(5_120_000L, 1_000L, 10_800L),
        )
        for ((units, share, fare) in swift) {
            assertEquals("$units", share, HighSpeedEngine.share(units * units))
            assertEquals("$units", Money(fare), HighSpeedEngine.fare(units * units))
        }
        // `HighSpeedTests.swift`: Taipei to Zuoying along the track, and the most two hinterlands make.
        assertEquals(Money(45_900), HighSpeedEngine.fare(21_762_368L * 21_762_368L))
        val most = HighSpeedEngine.MAXIMUM_HINTERLAND
        assertEquals(24_000_000L, HighSpeedEngine.pairTrips(most, most))
        assertEquals(2_267L, HighSpeedEngine.pairTrips(1_234_567, 765_432))
        assertThrows(IllegalArgumentException::class.java) { HighSpeedEngine.pairTrips(most + 1, 1) }
        assertThrows(IllegalArgumentException::class.java) { HighSpeedEngine.pairTrips(1, -1) }
    }

    @Test
    fun openHighSpeedStationsShareThePeopleRoundThem() {
        // Stations 1, 2, 4 and 5 are on the high-speed line, 3 only on the slow one; 5 reaches nobody.
        val lines = listOf(HighSpeedLine(1, false, listOf(3, 1)), HighSpeedLine(2, true, listOf(1, 2, 4, 5)))
        fun hinterlands(open: List<Long>, asked: List<Long>, people: Map<Long, Long>) =
            HighSpeedEngine.hinterlands(lines, open) { stations, radius ->
                assertEquals(asked, stations)
                assertEquals(512_000L, radius)
                people
            }
        assertEquals(
            mapOf(1L to 100_000_000L, 2L to 2_018_754L, 4L to 15_976L),
            hinterlands(listOf(1, 2, 3, 4, 5), listOf(1, 2, 4, 5), mapOf(1L to 113_195_702L, 2L to 2_018_754L, 4L to 15_976L)),
        )
        assertEquals(
            "4 is closed",
            mapOf(1L to 100_000_000L, 2L to 2_034_730L),
            hinterlands(listOf(1, 2, 3, 5), listOf(1, 2, 5), mapOf(1L to 113_195_702L, 2L to 2_034_730L)),
        )
        val never: (List<Long>, Long) -> Map<Long, Long> = { _, _ -> error("Swift does not share the land out") }
        assertEquals(emptyMap<Long, Long>(), HighSpeedEngine.hinterlands(lines.take(1), listOf(1, 3), never))
        assertEquals(emptyMap<Long, Long>(), HighSpeedEngine.hinterlands(lines, listOf(3), never))
    }

    @Test
    fun aPairTwoKilometresApartMaySwitchAndOneTwentyApartIsALongTrip() {
        val swift = listOf(
            Triple(127_999L, 0L, false), Triple(128_000L, 499L, false), Triple(128_031L, 499L, false),
            Triple(128_032L, 499L, false), Triple(1_279_999L, 0L, false), Triple(1_280_000L, 0L, true),
        )
        val shift = ModeShift.realistic(cap = 1_000)
        for ((apart, share, long) in swift) {
            val squared = apart * apart
            assertEquals("$apart", share, ModeShiftEngine.share(shift, squared, minutes = 9))
            val network = PaxPatienceNetwork { _, _ -> squared }
            assertEquals("$apart", long, PassengerPatienceEngine.isLongTrip(PaxPatienceGroup(1, 2, GameTime.ZERO, 1), 1, network))
        }
        // Rounded, the straight line is 2,115 m and the scooter takes 10 minutes; cut, 2,114 m and 9.
        assertEquals(375L, ModeShiftEngine.share(shift, 18_313_532_353, minutes = 9))
        assertEquals(40L, PassengerPatienceEngine.minutes(longTrip = false))
        assertEquals(90L, PassengerPatienceEngine.minutes(longTrip = true))
    }

    /** One line each: the pair as Swift's demand gives it, `>`, the loss Swift made of it. */
    @Test
    fun theLossesSayWhoSwitchedAndWhy() {
        val realistic = ModeShift.realistic()
        for (table in listOf(SWIFT_LOSSES_DIRECT, SWIFT_LOSSES_NETWORK)) {
            val pairs = mutableListOf<ModeShiftPair>()
            val swift = mutableListOf<String>()
            for (line in table.trimIndent().lines()) {
                if (line.startsWith("total")) {
                    val totals = ModeShiftEngine.totals(realistic, pairs)
                    assertEquals(line, "total ${totals.switched} ${totals.riding}")
                    assertEquals(ModeShiftTotals(0, 0), ModeShiftEngine.totals(null, pairs))
                    val losses = checkNotNull(ModeShiftEngine.losses(realistic) { pairs })
                    assertEquals(swift, losses.map(::text))
                    pairs.clear()
                    swift.clear()
                } else {
                    val (given, loss) = line.split(" > ")
                    pairs += pair(given.split(" "))
                    swift += loss.trim()
                }
            }
            assertTrue(pairs.isEmpty())
        }
    }

    private fun pair(given: List<String>): ModeShiftPair {
        val route = if (given[5] == "-") {
            null
        } else {
            ModeShiftRoute(given[5].toLong(), given[6].toLong(), given[7].toLong(), given[8].split(",").map { it.toLong() })
        }
        return ModeShiftPair(
            destination = given[0].toLong(), trips = given[1].toLong(), tooExpensive = given[2].toLong(),
            switched = given[3].toLong(), squaredDistance = given[4].toLong(), route = route,
        )
    }

    private fun text(loss: ModeShiftLoss): String =
        "${loss.destination} ${loss.switched} ${loss.tooExpensive} ${flag(loss.waitsLongest)}${flag(loss.byCar)}${flag(loss.isNear)} ${loss.lines.joinToString(",")}".trim()

    @Test
    fun theLossesStopWhenAskedTo() {
        val shift = ModeShift.SIMPLE
        val never: (() -> Boolean) -> List<ModeShiftPair>? = { error("Swift does not work the pairs out") }
        assertNull(ModeShiftEngine.losses(shift, { false }, never))
        assertNull("even without a rule", ModeShiftEngine.losses(null, { false }, never))
        assertEquals(emptyList<ModeShiftLoss>(), ModeShiftEngine.losses(null, { true }, never))
        var asked = 0
        val stopped = ModeShiftEngine.losses(shift, { ++asked < 2 }) { goOn -> if (goOn()) emptyList() else null }
        assertNull("on the way", stopped)
    }

    @Test
    fun aRuleIsChosenOnceAndNeverWithACapPastTheWhole() {
        val realistic = checkNotNull(ModeShift.realistic())
        assertEquals(ModeShiftChange.Changed(realistic), ModeShiftEngine.set(ModeShift.SIMPLE, realistic))
        assertEquals(ModeShiftChange.Changed(null), ModeShiftEngine.set(ModeShift.SIMPLE, null))
        assertEquals(ModeShiftChange.Unchanged, ModeShiftEngine.set(ModeShift.SIMPLE, ModeShift(ModeShiftRule.SIMPLE, 200)))
        assertEquals(ModeShiftChange.Unchanged, ModeShiftEngine.set(null, null))
        for (cap in listOf(-1L, 1_001L)) {
            assertEquals(ModeShiftChange.Invalid, ModeShiftEngine.set(null, ModeShift(ModeShiftRule.SIMPLE, cap)))
            assertNull(ModeShift.realistic(cap))
        }
    }

    // MARK: JSON

    @Test
    fun theJsonIsSwiftsBothWays() {
        fun reads(text: String, decode: (JsonValue) -> Any): Boolean {
            val json = MultiRegionJson.parse(text)
            return try {
                decode(json) is MultiRegionEncodable
            } catch (_: MultiRegionDecodingException) {
                false
            }
        }
        val raw = HighSpeedFare.fromJson(MultiRegionJson.parse("""{"fare":70000,"from":5,"to":2}"""))
        assertEquals("read as written", HighSpeedFare(5, 2, Money(70_000)), raw)
        assertFalse(HighSpeedFare.isTable(listOf(raw)))
        val fares = listOf(
            """{"from":1,"to":2}""", """{"from":1,"to":null,"fare":3}""", """{"from":"1","to":2,"fare":3}""", """{"from":1,"to":2,"fare":3,"x":1}""",
        )
        assertEquals(listOf(false, false, false, true), fares.map { reads(it, HighSpeedFare::fromJson) })

        assertEquals("""{"cap":200,"rule":"simple"}""", MultiRegionJson.encode(ModeShift.SIMPLE))
        assertEquals("""{"cap":720,"rule":"realistic"}""", MultiRegionJson.encode(checkNotNull(ModeShift.realistic())))
        val shifts = listOf(
            """{"rule":"simple","cap":0}""", """{"rule":"realistic","cap":1000}""", """{"rule":"simple","cap":1001}""", """{"rule":"simple","cap":-1}""",
            """{"rule":"other","cap":1}""", """{"rule":"simple"}""", """{"cap":1}""", """{"rule":"simple","cap":null}""",
        )
        assertEquals(listOf(true, true, false, false, false, false, false, false), shifts.map { reads(it, ModeShift::fromJson) })
    }

    @Test
    fun theSaveFixturesRoundTrip() {
        fun member(fixture: String, vararg path: String): JsonValue {
            val text = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$fixture.json").readText()
            return path.fold(MultiRegionJson.parse(text)) { json, key -> MultiRegionJsonObject(json).value(key) }
        }
        val shift = member("v70-mode-shift", "world", "modeShift")
        assertEquals(ModeShift(ModeShiftRule.REALISTIC, 548), ModeShift.fromJson(shift))
        assertEquals(shift, ModeShift.fromJson(shift).toJson())

        val table = member("v69-high-speed-fares", "world", "accounts", "highSpeedFares")
        val fares = MultiRegionJson.list(table, HighSpeedFare::fromJson)
        assertTrue(fares.size > 1 && HighSpeedFare.isTable(fares))
        assertEquals(table, MultiRegionJson.array(fares))
    }

    // MARK: The same random cases on both sides

    /** SplitMix64, as Swift's tests use it. */
    private class Generator(seed: Long) {
        private var state = seed.toULong()

        fun below(bound: Long): Long {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % bound.toULong()).toLong()
        }
    }

    private fun fnv(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        return hash.toString(16).padStart(16, '0')
    }

    /** [counts] says first what kind of case differs, and that the cases cover both answers. */
    private fun assertSwifts(digest: String, counts: List<Int>, found: List<String>, foundCounts: List<Int>) {
        assertEquals(counts, foundCounts)
        assertEquals(digest, fnv(found.joinToString("") { it + "\n" }))
    }

    private fun flag(value: Boolean) = if (value) "1" else "0"

    private fun squared(a: CatalogPlanPoint, b: CatalogPlanPoint): Long = (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)

    @Test
    fun theArithmeticIsSwifts() {
        val r = Generator(2_151)
        var partial = 0
        val lines = List(4_000) { k ->
            val squared = if (k % 50 == 0) -r.below(1_000) else r.below(1L shl (12 + k % 36))
            val a = r.below(if (k % 2 == 0) 100_000_001 else 3_000_000)
            val b = r.below(if (k % 3 == 0) 100_000_001 else 3_000_000)
            val share = HighSpeedEngine.share(squared)
            if (share in 1L..999L) partial += 1
            "${HighSpeedEngine.fare(squared).amount} $share ${HighSpeedEngine.pairTrips(a, b)}"
        }
        assertSwifts("28ef941e8e01d2c5", listOf(628), lines, listOf(partial))

        var switched = 0
        var invalid = 0
        val shifts = List(4_000) { k ->
            val metres = r.below(if (k % 2 == 0) 12_000 else 400_000)
            val rail = r.below(if (k % 5 == 0) 900 else 60)
            val road = r.below(60)
            val cap = r.below(1_201) - 100
            val trips = r.below(if (k % 7 == 0) 10 else 1_000_000) - 3
            val shift = ModeShift.realistic(cap)
            if (shift == null) invalid += 1
            val both = ModeShiftEngine.vehicleMinutes(metres)
            val raw = ModeShift(ModeShiftRule.REALISTIC, cap).share(rail, road)
            val simple = ModeShift.SIMPLE.share(rail, road)
            if (simple > 0) switched += 1
            "${both.scooter} ${both.car} ${ModeShiftEngine.roadMinutes(metres)} ${shift?.cap ?: "-"} $raw $simple ${ModeShiftEngine.lost(trips, raw)}"
        }
        assertSwifts("2dd6d1ff008294a7", listOf(2_390, 657), shifts, listOf(switched, invalid))

        crowdingIsSwifts(r)
        routesAreSwifts(r)
    }

    private fun crowdingIsSwifts(r: Generator) {
        val levels = listOf(ServiceLevelKind.PEAK, ServiceLevelKind.OFF_PEAK, ServiceLevelKind.LOW)
        var decayed = 0
        var trainless = 0
        val lines = List(1_500) { k ->
            val trips = r.below(1_000_000) - 5
            val minutes = r.below(if (k % 3 == 0) 40 else 400)
            val seconds = r.below(4_000)
            val load = r.below(2_600) - 100
            val kept = PassengerCrowdingEngine.decayed(trips, minutes)
            if (kept != trips) decayed += 1
            val open = r.below(1_440).toInt()
            val length = (1 + r.below(1_800L - open)).toInt()
            val window = if (k % 5 == 0) PaxCrowdingWindow.AllDay else PaxCrowdingWindow.Hours(open, open + length)
            val bands = mutableListOf(PaxCrowdingDay.Band(0, levels[r.below(3).toInt()]))
            repeat(r.below(6).toInt()) {
                val start = bands.last().start + 1 + r.below(300).toInt()
                val level = levels[r.below(3).toInt()]
                if (start < 1_440) bands += PaxCrowdingDay.Band(start, level)
            }
            val day = if (k % 4 == 0) PaxCrowdingDay.STANDARD else PaxCrowdingDay(bands)
            val headways = List(3) { (r.below(70) - 5).takeIf { it != -5L } }
            val capacity = r.below(4_000)
            val daily = PassengerCrowdingEngine.dailyCapacity(window, day, capacity) { headways[levels.indexOf(it)] }
            if (daily == 0L) trainless += 1
            "$kept ${PassengerCrowdingEngine.crowdingSeconds(seconds, load)} $daily"
        }
        assertSwifts("94823865991e687c", listOf(1_053, 93), lines, listOf(decayed, trainless))
    }

    private fun routesAreSwifts(r: Generator) {
        var off = 0
        var crowded = 0
        val lines = List(1_500) {
            val paths = List((1 + r.below(5)).toInt()) {
                val line = 1 + r.below(2)
                val pattern = r.below(3).toInt()
                val outbound = r.below(2) == 0L
                val calls = (2 + r.below(6)).toInt()
                val stations = List(calls) { 1 + r.below(5) }
                val run = List(calls - 1) { r.below(1_500) }
                val capacity = if (r.below(6) == 0L) 0L else r.below(30_000)
                PaxCrowdingPath(line, if (pattern == 0) null else pattern - 1, outbound, stations, run, capacity)
            }
            val routes = List((1 + r.below(3)).toInt()) {
                val legs = List((1 + r.below(2)).toInt()) {
                    val path = paths[r.below(paths.size.toLong()).toInt()]
                    val count = path.stations.size.toLong()
                    val from = r.below(count - 1).toInt()
                    val any = r.below(8) == 0L
                    val to = if (any) r.below(count).toInt() else from + 1 + r.below(count - 1 - from).toInt()
                    PaxCrowdingLeg(path.line, path.pattern, path.outbound, path.stations[from], path.stations[to])
                }
                PaxCrowdingRoute(legs, totalMinutes = r.below(120))
            }
            val used = mutableMapOf<PaxCrowdingSegment, Long>()
            paths.forEachIndexed { p, path ->
                for (s in path.runSeconds.indices) {
                    val load = r.below(60_000)
                    if (load % 4 != 0L) used[PaxCrowdingSegment(p, s)] = load
                }
            }
            val weights = PassengerCrowdingEngine.crowdedWeights(routes, used, paths)
            routes.zip(weights).joinToString(" ") { (route, weight) ->
                val segments = PassengerCrowdingEngine.segments(route, paths)
                if (segments == null) off += 1
                if (weight != maxOf(1L, 10_000 / maxOf(1L, route.totalMinutes))) crowded += 1
                "$weight=" + (segments?.joinToString(",") { "${it.path}.${it.stop}" } ?: "-")
            }
        }
        assertSwifts("8bbc9163b29a111a", listOf(134, 2_341), lines, listOf(off, crowded))
    }

    @Test
    fun whoRidesAHighSpeedLineOrTheStatesTrackIsSwifts() {
        val r = Generator(168)
        var fast = 0
        var state = 0
        val texts = List(300) {
            val purchases = mutableListOf<HighSpeedPurchase>()
            val lines = List((1 + r.below(4)).toInt()) { l ->
                val first = r.below(6)
                val step = 1 + r.below(5)
                val high = r.below(3) == 0L
                val bought = r.below(3)
                if (bought > 0) purchases += HighSpeedPurchase(l + 1L, stateTrack = bought == 2L)
                HighSpeedLine(l + 1L, high, listOf(1 + first, 1 + (first + step) % 6))
            }
            purchases += HighSpeedPurchase(line = null, stateTrack = false)
            val rides = List(4) {
                val line = 1 + r.below(5)
                val legs = List(r.below(3).toInt()) { 1 + r.below(5) }
                val ride = HighSpeedRide(line, legs.ifEmpty { null })
                val a = HighSpeedEngine.ridesHighSpeed(lines, ride)
                val b = HighSpeedEngine.ridesStateTrack(purchases, ride)
                if (a) fast += 1
                if (b) state += 1
                " " + flag(a) + flag(b)
            }
            HighSpeedEngine.highSpeedStations(lines).sorted().joinToString(",") + " " +
                (1L..7L).joinToString("") { flag(HighSpeedEngine.isHighSpeedStation(lines, it)) } + " " +
                (1L..5L).joinToString("") { flag(HighSpeedEngine.isHighSpeedLine(lines, it)) } + rides.joinToString("")
        }
        assertSwifts("c6163b99ccc07c53", listOf(231, 250), texts, listOf(fast, state))
    }

    @Test
    fun theIntercityTripsAreSwifts() {
        val r = Generator(499)
        var some = 0
        val lines = List(1_200) { k ->
            val day = k % 60
            val span = if (k % 2 == 0) 8_000_000L else 900_000L
            val x = r.below(span)
            val y = r.below(span)
            val weekly = r.below(2) == 0L
            val events = r.below(3) == 0L
            val disrupted = r.below(3) == 0L
            val boost = 1 + r.below(2_000)
            val typhoons = (1L..2L).associateWith { r.below(2_000) }.filterValues { it < 1_000 }
            val people = List(2) { if (r.below(20) == 0L) 0L else r.below(if (k % 3 == 0) 100_000_001 else 4_000_000) }
            val destination = when (r.below(20)) {
                0L -> 1L
                1L -> 9L
                else -> 2L
            }
            val apart = squared(CatalogPlanPoint(1_000, 1_000), CatalogPlanPoint(x, y))
            val trips = HighSpeedEngine.intercityTrips(
                origin = 1, originHinterland = people[0], destination = destination, destinationHinterland = people[1],
                squaredDistance = if (destination == 9L) null else if (destination == 1L) 0L else apart,
                today = HighSpeedDemandDay(
                    weeklyDay = if (weekly) day.toLong() else null,
                    localMultiplier = if (events) 1_000 + boost else 1_000,
                    networkMultiplier = if (disrupted) SWIFT_NETWORK_MULTIPLIERS[day] else 1_000,
                    typhoons = typhoons,
                ),
            )
            if (trips > 0) some += 1
            "$trips"
        }
        assertSwifts("bdcdf2a08cec03a7", listOf(797), lines, listOf(some))
    }

    @Test
    fun theFareTablesAreSwifts() {
        val r = Generator(325)
        var valid = 0
        val lines = List(2_000) {
            var fares = List(r.below(4).toInt()) {
                val a = 1 + r.below(5)
                val b = 1 + r.below(5)
                val amount = when (r.below(12)) {
                    0L -> 0L
                    1L -> 3_000_000_001L
                    2L -> 3_000_000_000L
                    else -> 1 + r.below(200_000)
                }
                HighSpeedFare.between(a, b, Money(amount))
            }
            if (r.below(4) > 0) fares = fares.sortedBy { it.key }
            val ok = HighSpeedFare.isTable(fares)
            if (ok) valid += 1
            MultiRegionJson.encode(fares) + flag(ok)
        }
        assertSwifts("1d6f2f2da423a13b", listOf(1_128), lines, listOf(valid))
    }

    @Test
    fun whoSwitchesInAWorldWithFeedersIsSwifts() {
        val r = Generator(332)
        var lost = 0
        var fed = 0
        val lines = List(1_500) { k ->
            val span = if (k % 2 == 0) 3_000_000L else 200_000L
            val b = CatalogPlanPoint(r.below(span), r.below(span))
            val rule = r.below(5)
            val cap = r.below(1_001)
            val shift = if (rule == 0L) null else if (rule < 3) ModeShift.SIMPLE else ModeShift.realistic(cap)
            val daily = if (r.below(6) == 0L) 0L else r.below(20_000)
            val dailyTrips = daily.takeIf { r.below(8) > 0 }
            val routes = List(r.below(4).toInt()) { ModeShiftFeeder(trips = r.below(12_000), minutes = r.below(60)) }
            // Swift's `busFeeders(of:)` leaves out a route nobody rides.
            val feeders = routes.filter { it.trips > 0 }
            val trips = r.below(30_000) - 5
            val minutes = r.below(200)
            val access = r.below(30)
            val apart = if (r.below(30) == 0L) null else squared(CatalogPlanPoint(10, 10), b)
            val kept = ModeShiftEngine.kept(shift, trips, apart, minutes, feeders, dailyTrips)
            if (kept != trips) {
                lost += 1
                if (feeders.isNotEmpty()) fed += 1
            }
            "${ModeShiftEngine.share(shift, apart, minutes)} ${ModeShiftEngine.share(shift, apart, minutes, access)} $kept"
        }
        assertSwifts("528b65f7d07ddbdc", listOf(783, 606), lines, listOf(lost, fed))
    }

    @Test
    fun whoGivesUpWaitingIsSwifts() {
        val r = Generator(731)
        var longTrips = 0
        var changed = 0
        var dropped = 0
        val lines = List(600) { k ->
            val points = (1L..5L).associateWith {
                val edge = r.below(4) == 0L
                val x = if (edge) r.below(60_000) else 100_000 + r.below(3_000_000)
                CatalogPlanPoint(x, 100_000 + r.below(1_500_000))
            }
            val outside = r.below(2) == 0L
            val network = PaxPatienceNetwork(
                outsideConnections = if (outside) points.filterValues { it.x < 64_000 }.keys else emptySet(),
                highSpeedLines = (1L..3L).filter { r.below(5) == 0L }.toSet(),
                squaredDistance = { from, to -> points[from]?.let { a -> points[to]?.let { b -> squared(a, b) } } },
            )
            val now = GameTime(60 * (100 + r.below(60)))
            val records = (1L..5L).mapNotNull { station -> if (r.below(5) > 0) patienceRecord(r, station) else null }
            val before = records.joinToString("/") { record ->
                record.waiting.joinToString("") { group ->
                    val long = PassengerPatienceEngine.isLongTrip(group, record.station, network)
                    if (long) longTrips += 1
                    flag(long)
                }
            }
            val after = PassengerPatienceEngine.sendImpatientAway(records, now, enabled = k % 20 != 0, network)
            if (after != records) changed += 1
            dropped += records.size - after.size
            before + after.joinToString("") { record ->
                " ${record.station}:${record.gaveUp}:" + record.waiting.joinToString(",") { "${it.since.seconds}x${it.count}" }
            }
        }
        assertSwifts("cdc090acda9b9de7", listOf(3_641, 482, 301), lines, listOf(longTrips, changed, dropped))
    }

    private fun patienceRecord(r: Generator, station: Long): PaxPatienceStation {
        var minute = r.below(120)
        val waiting = List(r.below(6).toInt()) {
            val line = 1 + r.below(4)
            val count = 1 + r.below(50)
            val to = station % 5 + 1
            val legs = r.below(3).toInt()
            val last = if (r.below(12) == 0L) 9L else 1 + r.below(5)
            val origin = 1 + r.below(5)
            val wait = if (r.below(3) == 0L) r.below(60) else 0L
            val since = GameTime(minute * 60)
            val group = if (legs == 0 || last == origin) {
                PaxPatienceGroup(line, to, since, count)
            } else {
                val lines = List(legs) { 1 + r.below(4) }
                // It gets off the first leg at a station between, 6, unless that is its last.
                PaxPatienceGroup(
                    lines[0], if (legs == 1) last else 6L, since, count,
                    journey = PaxPatienceJourney(origin, last, lines), readyAt = GameTime((minute + wait) * 60),
                )
            }
            minute += 1 + r.below(30)
            group
        }
        return PaxPatienceStation(
            station, waiting,
            released = if (r.below(3) == 0L) 5_000 else 0,
            refused = if (r.below(6) == 0L) 3 else 0,
            gaveUp = r.below(100),
            hasDemand = r.below(6) == 0L,
            hasRemainders = r.below(6) == 0L,
        )
    }

    @Test
    fun theTransfersAreSwifts() {
        val r = Generator(298)
        var refusals = 0
        var changes = 0
        val lines = List(400) {
            var network = TransferDemNetwork(
                stations = List(5) {
                    val kind = r.below(6)
                    // Swift closes a signal station.
                    TransferDemStation(it + 1L, isDepot = kind == 1L, isSignal = kind == 2L, isClosed = kind == 2L || kind == 3L)
                },
            )
            List(8) {
                val change = if (r.below(4) == 0L) {
                    TransferDemandEngine.setRealTransfers(network, enabled = r.below(3) > 0)
                } else {
                    val points = mutableMapOf<Long, Long>()
                    repeat(r.below(4).toInt()) {
                        val id = if (r.below(15) == 0L) 9L else 1 + r.below(5)
                        points[id] = when (r.below(15)) {
                            0L -> 101L
                            1L -> -1L
                            2L -> 100L
                            3L, 4L -> 0L
                            else -> r.below(20)
                        }
                    }
                    TransferDemandEngine.setTransfers(network, points)
                }
                val answer = when (change) {
                    TransferDemChange.Unchanged -> "="
                    is TransferDemChange.Changed -> "+".also {
                        changes += 1
                        network = change.network
                    }
                    is TransferDemChange.UnknownStation -> "?${change.station}".also { refusals += 1 }
                    TransferDemChange.InvalidStationDemand -> "!".also { refusals += 1 }
                }
                val among = TransferDemandEngine.transferTrips(network.realTransfers, network.stations.filterNot { it.isClosed })
                answer + network.stations.joinToString(",") { "${it.transferPoints}" } + ";" +
                    (1L..6L).joinToString(",") { "${TransferDemandEngine.transferTrips(network, it)}" } + ";" +
                    among.toSortedMap().entries.joinToString(",") { "${it.key}:${it.value}" }
            }.joinToString(" ")
        }
        assertSwifts("036fdfb9ab0df3d7", listOf(1_596, 665), lines, listOf(refusals, changes))
    }

    // MARK: Swift's source

    /** A Swift file without comments or whitespace. */
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText().replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    /**
     * Locks the Swift the engines are carried over from, without comments or
     * whitespace: when one changes, carry the change over, run the cases above
     * through the new Swift, then update this.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        val locks = mapOf(
            "HighSpeed.swift" to "34a5eb5067f7ff63",
            "ModeShift.swift" to "a9d6c6251a8d099d",
            "PassengerCrowding.swift" to "fabf6c056719846a",
            "PassengerPatience.swift" to "d9fcfe661a9e9817",
            "TransferDemand.swift" to "a0f548fbba65598e",
        )
        val now = locks.mapValues { (file, _) -> fnv(swift("Passenger/$file")) }
        assertEquals("Swift changed: carry it over, then update this lock", locks, now)
    }

    @Test
    fun theConstantsAreSwifts() {
        fun constant(file: String, name: String): Long {
            val value = checkNotNull(Regex("""staticlet$name(?::Int64|:Money)?=([\d_]+)(\*WorldCoordinate\.unitsPerMetre)?(?![\d_*])""").find(swift(file))) {
                "$name in $file"
            }
            return value.groupValues[1].replace("_", "").toLong() * if (value.groupValues[2].isEmpty()) 1L else 64L
        }
        assertEquals(64L, constant("Geometry/WorldCoordinate.swift", "unitsPerMetre"))
        val highSpeed = "Passenger/HighSpeed.swift"
        assertEquals(constant(highSpeed, "centsPerKilometre"), HighSpeedEngine.CENTS_PER_KILOMETRE)
        assertEquals(constant(highSpeed, "hinterlandRadius"), HighSpeedEngine.HINTERLAND_RADIUS)
        assertEquals(constant(highSpeed, "nearDistance"), HighSpeedEngine.NEAR_DISTANCE)
        assertEquals(constant(highSpeed, "fullDistance"), HighSpeedEngine.FULL_DISTANCE)
        assertEquals(constant(highSpeed, "tripsPerMillionSquared"), HighSpeedEngine.TRIPS_PER_MILLION_SQUARED)
        assertEquals(constant("Passenger/StationDemand.swift", "maximumHinterland"), HighSpeedEngine.MAXIMUM_HINTERLAND)
        assertEquals(constant("Economy/Fares.swift", "maximumFare"), HighSpeedFare.MAXIMUM_FARE.amount)
        val shift = "Passenger/ModeShift.swift"
        assertEquals(constant(shift, "simpleCap"), ModeShift.SIMPLE_CAP)
        assertEquals(constant(shift, "nationalShare"), ModeShift.NATIONAL_SHARE)
        assertEquals(constant(shift, "accessMinutes"), ModeShiftEngine.ACCESS_MINUTES)
        assertEquals(constant(shift, "detourTenths"), ModeShiftEngine.DETOUR_TENTHS)
        assertEquals(constant(shift, "scooterMetresPerHour"), ModeShiftEngine.SCOOTER_METRES_PER_HOUR)
        assertEquals(constant(shift, "scooterExtraMinutes"), ModeShiftEngine.SCOOTER_EXTRA_MINUTES)
        assertEquals(constant(shift, "carMetresPerHour"), ModeShiftEngine.CAR_METRES_PER_HOUR)
        assertEquals(constant(shift, "carExtraMinutes"), ModeShiftEngine.CAR_EXTRA_MINUTES)
        assertEquals(constant("Passenger/DistanceDemand.swift", "fullDistance"), ModeShiftEngine.FULL_DISTANCE)
        val crowding = "Passenger/PassengerCrowding.swift"
        assertEquals(constant(crowding, "fullDemandMinutes"), PassengerCrowdingEngine.FULL_DEMAND_MINUTES)
        assertEquals(constant(crowding, "bprCoefficientHundredths"), PassengerCrowdingEngine.BPR_COEFFICIENT_HUNDREDTHS)
        assertEquals(constant(crowding, "maximumLoad"), PassengerCrowdingEngine.MAXIMUM_LOAD)
        assertEquals(constant("Passenger/Boarding.swift", "capacityPerCar"), PassengerCrowdingEngine.CAPACITY_PER_CAR)
        assertEquals(2_112L, PassengerCrowdingEngine.DEFAULT_TRAIN_CAPACITY)
        val patience = "Passenger/PassengerPatience.swift"
        assertEquals(constant(patience, "ordinaryMinutes"), PassengerPatienceEngine.ORDINARY_MINUTES)
        assertEquals(constant(patience, "longMinutes"), PassengerPatienceEngine.LONG_MINUTES)
        assertEquals(constant(patience, "longDistance"), PassengerPatienceEngine.LONG_DISTANCE)
        val transfers = "Passenger/TransferDemand.swift"
        assertEquals(constant(transfers, "tripsPerPoint"), TransferDemandEngine.TRIPS_PER_POINT)
        assertEquals(constant(transfers, "maximumPoints"), TransferDemandEngine.MAXIMUM_POINTS)
    }

    /** The few rules of other files the engines carry a piece of. */
    @Test
    fun theRulesBorrowedFromOtherFilesAreSwifts() {
        val borrowed = listOf(
            "Passenger/StationDemand.swift" to "weekdayFactors: [Int64] = [840, 1_040, 1_020, 1_020, 1_040, 1_120, 920]",
            "Passenger/StationDemand.swift" to "Int(((day + 1) % 7 + 7) % 7)",
            "Passenger/StationDemand.swift" to "(trips * Self.weekdayFactors[Self.weekday(ofDay: day)] + 500) / 1_000",
            "Passenger/PassengerDemand.swift" to "return (trips * local * network + 500_000) / 1_000_000",
            "Passenger/Weather.swift" to "let left = min(multipliers[origin] ?? 1_000, multipliers[destination] ?? 1_000) " +
                "return left == 1_000 ? trips : (trips * left + 500) / 1_000",
            "Passenger/StationPassengers.swift" to
                "demand == nil && released == 0 && remainders.isEmpty && waiting.isEmpty && refused == 0",
            "Railway/ServiceLine.swift" to "let counted = minute < open ? minute + 1440 : minute return open <= counted && counted < close",
            "Railway/ServiceLine.swift" to "Band(start: 0, level: .low), Band(start: 420, level: .peak), Band(start: 600, level: .offPeak), " +
                "Band(start: 960, level: .peak), Band(start: 1200, level: .offPeak), Band(start: 1260, level: .low),",
            "City/LandDemand.swift" to "stations.filter { \$0.operationMode != .closed }",
        )
        for ((file, code) in borrowed) assertTrue("$file: $code", code.replace(" ", "") in swift(file))
    }

    private companion object {
        /** Taiwan's holidays and the weather of seed 7, days 0 to 59, in thousandths. */
        val SWIFT_NETWORK_MULTIPLIERS: List<Long> = List(60) { 1_000L }.toMutableList().also { days ->
            days[0] = 1_050
            for (day in listOf(33, 36, 40, 43, 53)) days[day] = 900
            for (day in listOf(45, 47, 49, 51)) days[day] = 1_200
            for (day in listOf(46, 48, 50)) days[day] = 1_080
            days[58] = 945
        }

        /** Six stations 0, 1.5, 4, 7, 25 and 61 km along a track, from the first and from the fourth. */
        const val SWIFT_LOSSES_DIRECT = """
            2 666 2132 0 9216000000 - > 2 0 2132 101
            3 714 2286 0 65536000000 - > 3 0 2286 100
            4 762 2440 0 200704000000 - > 4 0 2440 100
            total 0 2142
            1 445 1426 0 200704000000 - > 1 0 1426 100
            2 480 1536 0 123904000000 - > 2 0 1536 100
            3 515 1647 0 36864000000 - > 3 0 1647 100
            5 584 1869 0 1327104000000 - > 5 0 1869 110
            6 618 1980 0 11943936000000 - > 6 0 1980 110
            total 0 2642
        """

        /** The same in a game with network routing. */
        const val SWIFT_LOSSES_NETWORK = """
            2 374 1199 0 9216000000 2 10 0 1 > 2 0 1199 101 1
            3 251 1285 150 65536000000 5 10 0 1 > 3 150 1285 100 1
            4 384 1372 44 200704000000 9 10 0 1 > 4 44 1372 100 1
            5 138 1458 52 2560000000000 20 40 12 1,2 > 5 52 1458 110 1,2
            6 155 1545 0 15241216000000 41 40 12 1,2 > 6 0 1545 110 1,2
            total 246 1302
            1 400 1426 45 200704000000 9 10 0 1 > 1 45 1426 100 1
            2 400 1536 80 123904000000 6 10 0 1 > 2 80 1536 100 1
            3 290 1647 225 36864000000 3 10 0 1 > 3 225 1647 100 1
            5 398 1869 29 1327104000000 11 30 0 2 > 5 29 1869 110 2
            6 294 1980 0 11943936000000 33 30 0 2 > 6 0 1980 010 2
            total 379 1782
        """
    }
}
