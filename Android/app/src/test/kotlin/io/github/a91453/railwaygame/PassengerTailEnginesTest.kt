package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2188: 1:1 Android ports of the last three large core `Passenger/`
 * engines in GameCore.
 *
 * - `Passenger/PassengerRoutes.swift` -> [PassengerRoutesEngine]
 * - `Passenger/PassengerDemand.swift` -> [PassengerDemandEngine]
 * - `Passenger/Tourism.swift` -> [TourismEngine]
 *
 * 1. All three Swift source files are SHA-256 locked (comments and whitespace
 *    stripped), and every constant, enum order and lookup table is verified
 *    directly against Swift source;
 * 2. Three Swift 6.4.4 golden sweeps (9,630 lines total) produced from
 *    unmodified `Sources/GameCore/` are matched line-for-line by count and
 *    SHA-256;
 * 3. Hand-worked unit tests cover every command, query, feeder rule, error
 *    branch, JSON codec, abandonment path and save-validation message.
 */
class PassengerTailEnginesTest {
    private class SplitMix64(private var state: Long) {
        fun next(): Long {
            state += -0x61c8864680b583ebL // 0x9e3779b97f4a7c15
            var z = state
            z = (z xor (z ushr 30)) * -0x40a7b892e31b1a47L // 0xbf58476d1ce4e5b9
            z = (z xor (z ushr 27)) * -0x6b2fb644ecceee15L // 0x94d049bb133111eb
            return z xor (z ushr 31)
        }

        fun nextInt(bound: Int): Int = java.lang.Long.remainderUnsigned(next(), bound.toLong()).toInt()
        fun nextLong(bound: Long): Long = java.lang.Long.remainderUnsigned(next(), bound)
        fun nextBool(): Boolean = (next() and 1L) == 1L
    }

    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun bare(source: String): String = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun <T> GameErrorOutcome<T>.done(): T = (this as GameErrorOutcome.Done<T>).value

    private fun GameErrorOutcome<*>.error(): GameError = (this as GameErrorOutcome.Refused).error

    private fun fmtRoute(r: PaxRoute): String {
        val legs = r.legs.joinToString(",") { l ->
            "${l.ride.line}:${l.ride.pattern?.toString() ?: "-"}:${l.ride.direction.rawValue}:${l.ride.from}->${l.ride.to}:${l.rideSeconds}"
        }
        return "[$legs|r=${r.rideMinutes},w=${r.waitMinutes},t=${r.transferMinutes}/${r.transferSeconds},wk=${r.walkMinutes}/${r.walkSeconds},tot=${r.totalMinutes},tr=${r.transfers}]"
    }

    // region 1. Source locks, constants, enums and lookup tables

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "Passenger/PassengerDemand.swift" to "6108507e11e77c1754c75a3de5673de4d09c2ac41a84156187aed3c9c3aef742",
            "Passenger/PassengerRoutes.swift" to "f4efd2f18faef32aa1647044d150e8548519d24e978c148d209be6e6c7655e1c",
            "Passenger/Tourism.swift" to "5f6f82096abde639c7109d28719b8e4d4c6505145fa223fba46067251ccf39af",
        )
        for ((path, expected) in locks) {
            assertEquals("$path changed: port the change to Kotlin, re-verify golden sweeps, then update this lock", expected, sha256(bare(swift(path))))
        }
    }

    @Test
    fun constantsEnumsAndTablesMatchSwift() {
        val routes = swift("Passenger/PassengerRoutes.swift")
        val demand = swift("Passenger/PassengerDemand.swift")
        val tourism = swift("Passenger/Tourism.swift")
        val stationSwift = swift("Railway/Station.swift")

        fun cases(block: String): List<String> =
            Regex("""^\s*case\s+(.+)$""", RegexOption.MULTILINE).findAll(block)
                .flatMap { match -> match.groupValues[1].split(",").map { it.trim() } }
                .filter { it.isNotEmpty() }
                .toList()

        // Enums
        assertEquals(
            cases(tourism.substringAfter("public enum AttractionKind: String").substringBefore("\n}\n")),
            AttractionKind.entries.map { it.rawValue },
        )
        assertEquals(9, AttractionKind.entries.size)
        assertEquals(
            cases(tourism.substringAfter("public enum AttractionStatus: String").substringBefore("\n}\n")),
            AttractionStatus.entries.map { it.rawValue },
        )
        assertEquals(
            cases(stationSwift.substringAfter("public enum StationOperationMode: String").substringBefore("public var allowsEntry")),
            PaxDemandStationOperationMode.entries.map { it.rawValue },
        )

        // PassengerRoutes constants
        assertTrue(routes.contains("public static let baseSeconds: Int64 = ${PaxRouteTransferRules.BASE_SECONDS}\n"))
        assertTrue(routes.contains("public static let overlapFactorTenths: Int64 = ${PaxRouteTransferRules.OVERLAP_FACTOR_TENTHS}\n"))
        assertTrue(routes.contains("public static let samePlatformFactorTenths: Int64 = ${PaxRouteTransferRules.SAME_PLATFORM_FACTOR_TENTHS}\n"))
        assertTrue(routes.contains("public static let passageFactorTenths: Int64 = ${PaxRouteTransferRules.PASSAGE_FACTOR_TENTHS}\n"))
        assertTrue(routes.contains("public static let virtualFactorTenths: Int64 = ${PaxRouteTransferRules.VIRTUAL_FACTOR_TENTHS}\n"))
        assertTrue(routes.contains("public static let overlapMaximumMetres: Int64 = ${PaxRouteTransferRules.OVERLAP_MAXIMUM_METRES}\n"))
        assertTrue(routes.contains("public static let samePlatformMaximumMetres: Int64 = ${PaxRouteTransferRules.SAME_PLATFORM_MAXIMUM_METRES}\n"))
        assertTrue(routes.contains("public static let passageMaximumMetres: Int64 = ${PaxRouteTransferRules.PASSAGE_MAXIMUM_METRES}\n"))
        assertTrue(routes.contains("public static let maximumWalkMetres: Int64 = ${PaxRouteTransferRules.MAXIMUM_WALK_METRES}\n"))
        assertTrue(routes.contains("public static let walkingMetresPerHour: Int64 = 5_000\n"))
        assertEquals(5_000L, PaxRouteTransferRules.WALKING_METRES_PER_HOUR)
        assertTrue(routes.contains("public static let minimumChangeSeconds: Int64 = ${PaxRouteTransferRules.MINIMUM_CHANGE_SECONDS}\n"))

        // PassengerDemand constants
        assertTrue(demand.contains("static let releaseUnit: Int64 = 3_600\n"))
        assertEquals(3_600L, PassengerDemandEngine.RELEASE_UNIT)
        assertTrue(demand.contains("""static let waitingForNoTrip = "${PassengerDemandEngine.WAITING_FOR_NO_TRIP}""""))

        // Tourism constants & tables
        assertTrue(tourism.contains("public static let maximumSouvenirLevel = ${TourismEngine.MAXIMUM_SOUVENIR_LEVEL}\n"))
        assertTrue(tourism.contains("public static let starsPerHotel = ${TourismEngine.STARS_PER_HOTEL}\n"))
        assertTrue(tourism.contains("public static let hotelsCounted = ${TourismEngine.HOTELS_COUNTED}\n"))
        assertTrue(tourism.contains("public static let starsPerSightseeingTrain = ${TourismEngine.STARS_PER_SIGHTSEEING_TRAIN}\n"))
        assertTrue(tourism.contains("public static let starsPerLuxuryTrain = ${TourismEngine.STARS_PER_LUXURY_TRAIN}\n"))
        assertTrue(tourism.contains("public static let starsPerRoundIslandTrain = ${TourismEngine.STARS_PER_ROUND_ISLAND_TRAIN}\n"))
        assertTrue(tourism.contains("public static let starsPerSteamTrain = ${TourismEngine.STARS_PER_STEAM_TRAIN}\n"))
        assertTrue(tourism.contains("public static let templeStars = ${TourismEngine.TEMPLE_STARS}\n"))
        assertTrue(tourism.contains("public static let nightMarketStars = ${TourismEngine.NIGHT_MARKET_STARS}\n"))
        assertTrue(tourism.contains("public static let museumStars = ${TourismEngine.MUSEUM_STARS}\n"))
        assertTrue(tourism.contains("public static let starsPerExhibit = ${TourismEngine.STARS_PER_EXHIBIT}\n"))
        assertTrue(tourism.contains("public static let exhibitsCounted = ${TourismEngine.EXHIBITS_COUNTED}\n"))
        assertTrue(tourism.contains("public static let hotelStayPermille: Int64 = ${TourismEngine.HOTEL_STAY_PERMILLE}\n"))
        assertTrue(tourism.contains("public static let starsPerSouvenirLevel = ${TourismEngine.STARS_PER_SOUVENIR_LEVEL}\n"))
        assertTrue(tourism.contains("public static let souvenirCost: Int64 = 90_000_000\n"))
        assertEquals(90_000_000L, TourismEngine.SOUVENIR_COST)
        assertTrue(tourism.contains("public static let spendPerLevel: Int64 = 1_200\n"))
        assertEquals(1_200L, TourismEngine.SPEND_PER_LEVEL)
        assertTrue(tourism.contains("public static let upkeepPerDay: Int64 = ${TourismEngine.UPKEEP_PER_DAY}\n"))
        assertTrue(tourism.contains("public static let captureRate: Int64 = ${TourismEngine.CAPTURE_RATE}\n"))
        assertTrue(tourism.contains("public static let outsideWeight: Int64 = 200_000\n"))
        assertEquals(200_000L, TourismEngine.OUTSIDE_WEIGHT)
        assertTrue(tourism.contains("public static let busiestSources = ${TourismEngine.BUSIEST_SOURCES}\n"))
        assertTrue(tourism.contains("public static let maximumAttractions = ${TourismEngine.MAXIMUM_ATTRACTIONS}\n"))
        assertTrue(tourism.contains("public static let templeNewMoonFactor: Int64 = 1_500\n"))
        assertEquals(1_500L, TourismEngine.TEMPLE_NEW_MOON_FACTOR)
        assertTrue(tourism.contains("public static let templeSpringFestivalFactor: Int64 = 1_250\n"))
        assertEquals(1_250L, TourismEngine.TEMPLE_SPRING_FESTIVAL_FACTOR)
        assertTrue(tourism.contains("public static let museumRainFactor: Int64 = 1_100\n"))
        assertEquals(1_100L, TourismEngine.MUSEUM_RAIN_FACTOR)
        assertTrue(tourism.contains("public static let harbourRainFactor: Int64 = ${TourismEngine.HARBOUR_RAIN_FACTOR}\n"))
        assertTrue(tourism.contains("public static let harbourThunderstormFactor: Int64 = ${TourismEngine.HARBOUR_THUNDERSTORM_FACTOR}\n"))

        fun parseLongList(decl: String): List<Long> = Regex("""[\d_]+""").findAll(
            tourism.substringAfter(decl).substringBefore("]"),
        ).map { it.value.replace("_", "").toLong() }.toList()

        assertEquals(parseLongList("static let potential: [Int64] = ["), TourismEngine.POTENTIAL)
        assertEquals(parseLongList("public static let nightMarketArrivals: [Int64] = ["), TourismEngine.NIGHT_MARKET_ARRIVALS)
        assertEquals(parseLongList("public static let nightMarketDepartures: [Int64] = ["), TourismEngine.NIGHT_MARKET_DEPARTURES)
        assertEquals(parseLongList("public static let museumArrivals: [Int64] = ["), TourismEngine.MUSEUM_ARRIVALS)
        assertEquals(parseLongList("public static let museumDepartures: [Int64] = ["), TourismEngine.MUSEUM_DEPARTURES)
        assertEquals(parseLongList("public static let templeArrivals: [Int64] = ["), TourismEngine.TEMPLE_ARRIVALS)
        assertEquals(parseLongList("public static let templeDepartures: [Int64] = ["), TourismEngine.TEMPLE_DEPARTURES)
        assertEquals(parseLongList("public static let landmarkArrivals: [Int64] = ["), TourismEngine.LANDMARK_ARRIVALS)
        assertEquals(parseLongList("public static let landmarkDepartures: [Int64] = ["), TourismEngine.LANDMARK_DEPARTURES)
        assertEquals(parseLongList("public static let harbourArrivals: [Int64] = ["), TourismEngine.HARBOUR_ARRIVALS)
        assertEquals(parseLongList("public static let harbourDepartures: [Int64] = ["), TourismEngine.HARBOUR_DEPARTURES)

        // Sight kinds & harbour names counts & exact names
        assertEquals(47, TourismEngine.SIGHT_KINDS_BY_NAME.size)
        assertEquals(11, TourismEngine.HARBOUR_NAMES.size)
        for (name in TourismEngine.SIGHT_KINDS_BY_NAME.keys) {
            assertTrue("Missing sight name $name in Tourism.swift", tourism.contains("\"$name\""))
        }
        for (name in TourismEngine.HARBOUR_NAMES) {
            assertTrue("Missing harbour name $name in Tourism.swift", tourism.contains("\"$name\""))
        }
        assertEquals(4, TourismEngine.ATTRACTION_NAMES.size)
        for ((_, list) in TourismEngine.ATTRACTION_NAMES) {
            assertEquals(16, list.size)
            for ((zh, en) in list) {
                assertTrue("Missing ($zh, $en)", tourism.contains("(\"$zh\", \"$en\")"))
            }
        }
    }

    // endregion

    // region 2. Swift 6.4.4 golden sweeps (9,630 lines across all 3 engines)

    @Test
    fun passengerRoutesGoldenSweepMatchesSwift() {
        val lines = ArrayList<String>(3_200)
        val rng = SplitMix64(0x2188_0001L)

        // 1. Transfer tier boundaries & walkSeconds
        val boundaryMetres = listOf(0L, 1L, 19L, 20L, 21L, 49L, 50L, 51L, 249L, 250L, 251L, 449L, 450L, 451L, 1_000L)
        for (m in boundaryMetres) {
            val u = m * PaxRouteTransferRules.UNITS_PER_METRE
            for (delta in listOf(-1L, 0L, 1L)) {
                val sq = maxOf(0L, u * u + delta)
                val tier = PaxRouteTransferRules.tierOf(sq)
                val sec = PaxRouteTransferRules.walkSeconds(sq)
                val pen = tier?.penaltySeconds ?: -1L
                lines.add("tier:$sq=${tier?.rawValue ?: "nil"}:$sec:$pen")
            }
        }
        repeat(2_000) {
            val dx = rng.nextLong(40_000L) - 20_000L
            val dy = rng.nextLong(40_000L) - 20_000L
            val linked = rng.nextBool()
            val walk = PaxRouteTransferRules.walk(
                from = CatalogPlanPoint(100_000L, 100_000L),
                to = CatalogPlanPoint(100_000L + dx, 100_000L + dy),
                station = 7L,
                linked = linked,
            )
            if (walk != null) {
                lines.add("walk:$dx,$dy,$linked=${walk.tier.rawValue}:${walk.seconds}")
            } else {
                lines.add("walk:$dx,$dy,$linked=nil")
            }
        }

        // 2. PassengerRideEdge.precedes & PassengerRouteNode.<
        repeat(1_000) {
            val a = PaxRouteRideEdge(rng.nextInt(5), rng.nextInt(5), rng.nextInt(5), if (rng.nextBool()) 1 else -1)
            val b = PaxRouteRideEdge(rng.nextInt(5), rng.nextInt(5), rng.nextInt(5), if (rng.nextBool()) 1 else -1)
            val na = PaxRouteNode(a.line, a.from, a.direction)
            val nb = PaxRouteNode(b.line, b.from, b.direction)
            lines.add("ord:${PaxRouteRideEdge.precedes(a, b)}:${PaxRouteRideEdge.precedes(b, a)}:${na < nb}:${nb < na}")
        }

        // 3. Two parallel corridors + express pattern + walking transfer + transfer link + closed station
        val pts = listOf(
            CatalogPlanPoint(100_000L, 100_000L), // 1
            CatalogPlanPoint(164_000L, 100_000L), // 2
            CatalogPlanPoint(228_000L, 100_000L), // 3 (closed)
            CatalogPlanPoint(292_000L, 100_000L), // 4
            CatalogPlanPoint(164_000L, 112_800L), // 5
            CatalogPlanPoint(228_000L, 112_800L), // 6
            CatalogPlanPoint(292_000L, 112_800L), // 7
            CatalogPlanPoint(356_000L, 112_800L), // 8
        )
        val stations = pts.mapIndexed { i, p ->
            PaxRouteStationInfo(id = (i + 1).toLong(), point = p, allowsService = i != 2, allowsEntry = i != 2)
        }
        val l1 = PaxRouteLineInfo(
            id = 1L,
            stops = listOf(1L, 2L, 3L, 4L),
            serviceCount = 2,
            serviceHeadway = { svc, lvl ->
                if (svc == 0) {
                    if (lvl == ServiceLevelKind.PEAK) 9L else 17L
                } else {
                    10L
                }
            },
            serviceJourney = { svc ->
                if (svc == 0) {
                    PaxRouteLineJourney(listOf(87L, 88L, 88L, 89L, 88L, 87L), roundTripMinutes = 17L, dwellSeconds = 60L)
                } else {
                    PaxRouteLineJourney(listOf(157L, 157L), roundTripMinutes = 10L, dwellSeconds = 60L)
                }
            },
            callsOfService = { svc -> if (svc == 0) listOf(0, 1, 2, 3) else listOf(0, 3) },
        )
        val l2 = PaxRouteLineInfo(
            id = 2L,
            stops = listOf(5L, 6L, 7L, 8L),
            serviceCount = 1,
            serviceHeadway = { _, lvl -> if (lvl == ServiceLevelKind.PEAK) 9L else 17L },
            serviceJourney = { PaxRouteLineJourney(listOf(87L, 88L, 88L, 89L, 88L, 87L), roundTripMinutes = 17L, dwellSeconds = 60L) },
        )
        val snapshot = PaxRouteWorldSnapshot(
            now = GameTime.ofMinutes(480L),
            serviceDay = PaxCrowdingDay.STANDARD,
            stations = stations,
            lines = listOf(l1, l2),
            serviceLevel = { _, time -> PaxCrowdingDay.STANDARD.level(TourismEngine.minuteOfDay(time)) },
            areLinkedForTransfer = { a, b -> (a == 4L && b == 8L) || (a == 8L && b == 4L) },
        )
        val graph = PassengerRoutesEngine.buildGraph(snapshot)
        val walkTotal = graph.walks.values.sumOf { it.size }
        lines.add("graph:paths=${graph.paths.size},walks=$walkTotal,closed=${graph.closed.sorted()},changes=${graph.platformChanges.size}")
        graph.paths.forEachIndexed { pi, p ->
            val s = p.searched
            lines.add("path[$pi]:l=${s.line},pat=${s.pattern?.toString() ?: "-"},dir=${s.direction.rawValue},st=${s.stations},rs=${s.runSeconds},hw=${s.headway},ring=${s.isRing},cap=${p.dailyCapacity},dw=${s.dwellSeconds}")
        }
        val sids = (1L..8L).toList()
        val sidSet = sids.toSet()
        for (s in sids) {
            val ws = graph.walks[s].orEmpty().joinToString(",") { "${it.to}:${it.seconds}:${it.tier.rawValue}" }
            lines.add("gwalk[$s]=$ws")
        }
        val searches = PaxRouteSearches(graph)
        for (from in sids) {
            for (to in sids) {
                val routes = PassengerRoutesEngine.passengerRoutes(sidSet, from, to, limit = 3, searches = searches)
                val choices = PassengerRoutesEngine.passengerRouteChoices(sidSet, from, to, searches = searches)
                val has = PassengerRoutesEngine.hasPassengerRouteChoice(sidSet, from, to, searches = searches)
                val alloc = PassengerRoutesEngine.passengerRouteAllocations(sidSet, from, to, count = 1_003L, graph = graph)
                val rStr = routes.joinToString(";", transform = ::fmtRoute)
                val cStr = choices.joinToString(",") { "${it.weight}@${it.route.totalMinutes}" }
                val aStr = alloc.joinToString(",") { "${it.count}@${it.route.totalMinutes}" }
                lines.add("od[$from->$to]:has=$has|r=$rStr|c=$cStr|a=$aStr")
                val shortest = PassengerRoutesEngine.shortest(graph, from, to, emptySet())
                if (shortest != null) {
                    val (firstRoute, firstEdges) = shortest
                    val banOne = firstEdges.firstOrNull()?.let { setOf(it) } ?: emptySet()
                    val alt = PassengerRoutesEngine.shortest(graph, from, to, banOne)
                    lines.add("short[$from->$to]:m=${firstRoute.totalMinutes},e=${firstEdges.size},alt=${alt?.first?.totalMinutes ?: -1L}")
                }
            }
        }
        for (bad in listOf(-1L, 0L, StationDemand.MAXIMUM_DAILY_TRIPS, StationDemand.MAXIMUM_DAILY_TRIPS + 1L)) {
            val a = PassengerRoutesEngine.passengerRouteAllocations(sidSet, 1L, 8L, count = bad, graph = graph)
            lines.add("allocBound[$bad]=${a.map { it.count }}")
        }

        // 4. Double ring plain & with runs
        val ringStations = (1L..6L).map { PaxRouteStationInfo(it, CatalogPlanPoint(it * 1_000L, 1_000L)) }
        val innerLap = PaxRouteLineJourney(listOf(12L, 16L, 20L, 12L, 16L, 20L), roundTripMinutes = 8L, dwellSeconds = 60L)
        val outerLap = PaxRouteLineJourney(listOf(20L, 16L, 12L, 20L, 16L, 12L), roundTripMinutes = 8L, dwellSeconds = 60L)
        val ringPlainLine = PaxRouteLineInfo(
            id = 1L,
            isRing = true,
            stops = listOf(1L, 2L, 3L, 4L, 5L, 6L),
            serviceHeadway = { _, lvl -> if (lvl == ServiceLevelKind.PEAK) 8L else null },
            serviceJourney = { innerLap },
            outerRingJourney = { outerLap },
        )
        val gRingPlain = PassengerRoutesEngine.buildGraph(
            PaxRouteWorldSnapshot(
                now = GameTime.ofMinutes(480L),
                serviceDay = PaxCrowdingDay.STANDARD,
                stations = ringStations,
                lines = listOf(ringPlainLine),
                serviceLevel = { _, time -> PaxCrowdingDay.STANDARD.level(TourismEngine.minuteOfDay(time)) },
            ),
        )
        lines.add("ringPlain:paths=${gRingPlain.paths.size}")
        gRingPlain.paths.forEachIndexed { pi, p ->
            val s = p.searched
            lines.add("rp[$pi]:dir=${s.direction.rawValue},st=${s.stations},rs=${s.runSeconds},hw=${s.headway},ring=${s.isRing},cap=${p.dailyCapacity}")
        }
        val ringRunsLine = PaxRouteLineInfo(
            id = 1L,
            isRing = true,
            hasRuns = true,
            stops = listOf(1L, 2L, 3L, 4L, 5L, 6L),
            assignedMaxCapacity = { 352L },
            anyTrainMaxCapacity = 352L,
            serviceHeadway = { _, _ -> 120L },
            serviceJourney = { innerLap },
            outerRingJourney = { outerLap },
            ringRunPaths = { way ->
                if (way == PaxRouteRingDirection.INNER) {
                    PaxRouteRingRunPaths(laps = listOf(0), arcs = emptyList())
                } else {
                    PaxRouteRingRunPaths(laps = emptyList(), arcs = listOf(PaxRouteRingArc(start = 3, legs = 3)))
                }
            },
        )
        val gRingRuns = PassengerRoutesEngine.buildGraph(
            PaxRouteWorldSnapshot(
                now = GameTime.ofMinutes(480L),
                serviceDay = PaxCrowdingDay.STANDARD,
                stations = ringStations,
                lines = listOf(ringRunsLine),
                serviceLevel = { _, time -> PaxCrowdingDay.STANDARD.level(TourismEngine.minuteOfDay(time)) },
            ),
        )
        lines.add("ringRuns:paths=${gRingRuns.paths.size}")
        gRingRuns.paths.forEachIndexed { pi, p ->
            val s = p.searched
            lines.add("rr[$pi]:dir=${s.direction.rawValue},st=${s.stations},rs=${s.runSeconds},hw=${s.headway},ring=${s.isRing},cap=${p.dailyCapacity}")
        }

        // 5. Linear line with runs skipping intermediate stops
        val linStations = (1L..4L).map { PaxRouteStationInfo(it, CatalogPlanPoint(100_000L + (it - 1L) * 64_000L, 100_000L)) }
        val linRunsLine = PaxRouteLineInfo(
            id = 1L,
            hasRuns = true,
            stops = listOf(1L, 2L, 3L, 4L),
            assignedMaxCapacity = { 352L },
            anyTrainMaxCapacity = 352L,
            serviceHeadway = { _, _ -> 1_440L },
            serviceJourney = { PaxRouteLineJourney(listOf(87L, 88L, 88L, 89L, 88L, 87L), roundTripMinutes = 17L, dwellSeconds = 60L) },
            runStretchCalls = { outbound -> if (outbound) listOf(listOf(0, 2, 3)) else listOf(listOf(0, 1, 3)) },
        )
        val gLinRuns = PassengerRoutesEngine.buildGraph(
            PaxRouteWorldSnapshot(
                now = GameTime.ofMinutes(480L),
                serviceDay = PaxCrowdingDay.STANDARD,
                stations = linStations,
                lines = listOf(linRunsLine),
                serviceLevel = { _, time -> PaxCrowdingDay.STANDARD.level(TourismEngine.minuteOfDay(time)) },
            ),
        )
        lines.add("linRuns:paths=${gLinRuns.paths.size}")
        gLinRuns.paths.forEachIndexed { pi, p ->
            val s = p.searched
            lines.add("lr[$pi]:dir=${s.direction.rawValue},st=${s.stations},rs=${s.runSeconds},hw=${s.headway},ring=${s.isRing},cap=${p.dailyCapacity}")
        }

        val body = lines.joinToString("\n") + "\n"
        assertEquals(3_186, lines.size)
        assertEquals("10ca6906d62500f703d1de17a28297b561e0c804e72f034c473ca87db0d3cba6", sha256(body))
    }

    @Test
    fun passengerDemandGoldenSweepMatchesSwift() {
        val lines = ArrayList<String>(1_300)
        val rng = SplitMix64(0x2188_0002L)

        // 1. apportion
        repeat(500) {
            val n = 1 + rng.nextInt(8)
            val total = rng.nextLong(50_000L)
            val weights = List(n) { rng.nextLong(10_000L) }
            val res = PassengerDemandEngine.apportion(total, weights)
            lines.add("app:$total:${weights.joinToString(",")}=${res.joinToString(",")}")
        }
        lines.add("app0:${PassengerDemandEngine.apportion(100L, listOf(0L, 0L, 0L))}")

        // 2. hourly across all 5x5 kinds, weekend, tidal, custom homeShare
        val kinds = SubsidiaryDemandKind.entries
        for (o in kinds) {
            for (d in kinds) {
                for (wk in listOf(false, true)) {
                    for (td in listOf(false, true)) {
                        val trips = rng.nextLong(20_000L)
                        val hsO = if (rng.nextBool()) rng.nextLong(1_001L) else null
                        val hsD = if (rng.nextBool()) rng.nextLong(1_001L) else null
                        val od = StationDemand(kind = o, dailyTrips = trips, homeShare = hsO)
                        val dd = StationDemand(kind = d, dailyTrips = trips, homeShare = hsD)
                        val h = PassengerDemandEngine.hourly(trips, od, dd, weekend = wk, tidal = td)
                        lines.add("hr:${o.rawValue},${d.rawValue},$wk,$td,${hsO ?: -1L},${hsD ?: -1L},$trips=${h.joinToString(",")}")
                    }
                }
            }
        }

        // 3. eventShare & eventHourly
        repeat(400) {
            val trips = rng.nextLong(100_000L)
            val boost = 1L + rng.nextLong(2_000L)
            lines.add("evS:$trips,$boost=${PassengerDemandEngine.eventShare(trips, boost)}")
        }
        val openOpts = listOf<Long?>(null, 120L, 450L, 1_110L, 1_140L)
        val closeOpts = listOf<Long?>(null, 600L, 1_290L, 1_320L, 1_350L)
        for (td in listOf(false, true)) {
            for (wk in listOf(false, true)) {
                openOpts.forEachIndexed { oi, op ->
                    closeOpts.forEachIndexed { ci, cl ->
                        val timed = HashMap<Long, DemandEvent>()
                        if (cl != null) {
                            timed[1L] = DemandEvent(
                                kind = DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 0L, end = 2L,
                                boost = 300L + ci * 150L, opens = 120L, closes = cl,
                            )
                        }
                        if (op != null) {
                            timed[2L] = DemandEvent(
                                kind = DemandEventKind.CROWD_SURGE, station = 2L, announced = 0L, start = 0L, end = 2L,
                                boost = 250L + oi * 200L, opens = op, closes = 1_350L,
                            )
                        }
                        val h = PassengerDemandEngine.eventHourly(
                            trips = 1_777L,
                            origin = 1L,
                            from = StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 5_000L),
                            destination = 2L,
                            to = StationDemand(SubsidiaryDemandKind.OFFICE, 5_000L),
                            weekend = wk,
                            tidal = td,
                            timed = timed,
                        )
                        lines.add("evH:$td,$wk,${op ?: -1L},${cl ?: -1L}=${h.joinToString(",")}")
                    }
                }
            }
        }

        // 4. Full lifecycle (direct & network, weekly & tidal, 1440-min release, 04:00 send home)
        val stations = listOf(
            PaxDemandStation(1L, CatalogPlanPoint(100_000L, 100_000L)),
            PaxDemandStation(2L, CatalogPlanPoint(164_000L, 100_000L)),
            PaxDemandStation(3L, CatalogPlanPoint(228_000L, 100_000L)),
            PaxDemandStation(4L, CatalogPlanPoint(292_000L, 100_000L)),
        )
        val routeLine = PaxRouteLineInfo(
            id = 1L,
            stops = listOf(1L, 2L, 3L, 4L),
            serviceCount = 2,
            serviceHeadway = { svc, lvl -> if (svc == 0) (if (lvl == ServiceLevelKind.PEAK) 9L else 17L) else 10L },
            serviceJourney = { svc ->
                if (svc == 0) {
                    PaxRouteLineJourney(listOf(87L, 88L, 88L, 89L, 88L, 87L), 17L, 60L)
                } else {
                    PaxRouteLineJourney(listOf(157L, 157L), 10L, 60L)
                }
            },
            callsOfService = { svc -> if (svc == 0) listOf(0, 1, 2, 3) else listOf(0, 3) },
        )
        val routeGraph = PassengerRoutesEngine.buildGraph(
            PaxRouteWorldSnapshot(
                now = GameTime.ofMinutes(420L),
                serviceDay = PaxCrowdingDay.STANDARD,
                stations = stations.map { PaxRouteStationInfo(it.id, it.point) },
                lines = listOf(routeLine),
                serviceLevel = { _, time -> PaxCrowdingDay.STANDARD.level(TourismEngine.minuteOfDay(time)) },
            ),
        )
        val demandLine = PaxDemandLine(
            id = 1L,
            stops = listOf(1L, 2L, 3L, 4L),
            serviceCount = 2,
            callsOfService = { svc -> if (svc == 0) listOf(0, 1, 2, 3) else listOf(0, 3) },
        )
        var baseWorld = PaxDemandWorld(
            now = GameTime.ofMinutes(420L),
            stations = stations,
            lines = listOf(demandLine),
            hooks = PaxDemandHooks(buildRouteGraph = { routeGraph }),
        )
        baseWorld = PassengerDemandEngine.setStationDemand(baseWorld, 1L, StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 3_000L)).done()
        baseWorld = PassengerDemandEngine.setStationDemand(baseWorld, 2L, StationDemand(SubsidiaryDemandKind.SHOPPING, 1_500L)).done()
        baseWorld = PassengerDemandEngine.setStationDemand(baseWorld, 3L, StationDemand(SubsidiaryDemandKind.OFFICE, 4_000L)).done()
        baseWorld = PassengerDemandEngine.setStationDemand(baseWorld, 4L, StationDemand(SubsidiaryDemandKind.SCENIC, 2_000L)).done()

        var w = baseWorld
        for (mode in listOf(PaxJourneyRoutingMode.DIRECT, PaxJourneyRoutingMode.NETWORK)) {
            w = PassengerDemandEngine.setPassengerRoutingMode(w, mode)
            for (wk in listOf(false, true)) {
                w = PassengerDemandEngine.setWeeklyDemand(w, wk)
                for (td in listOf(false, true)) {
                    w = PassengerDemandEngine.setTidalDemand(w, td)
                    val ctx = PassengerDemandEngine.dailyDemandContext(w)!!
                    for (o in 1L..4L) {
                        val details = PassengerDemandEngine.dailyDemandDetails(w, o, ctx)
                        val detStr = details.joinToString(",") {
                            "${it.destination}:${it.trips}/${it.tooExpensive}/${it.switched}/${it.byCoach}/${it.route?.totalMinutes ?: -1L}"
                        }
                        lines.add("dd:${mode.rawValue},$wk,$td,o=$o=$detStr")
                        for (d in 1L..4L) {
                            if (o == d) continue
                            val single = PassengerDemandEngine.dailyDemand(w, o, d, ctx) ?: -1L
                            val hourly = PassengerDemandEngine.hourlyDemand(w, single, o, d, ctx)
                            lines.add("dh:${mode.rawValue},$wk,$td,$o->$d=$single:${hourly.joinToString(",")}")
                        }
                    }
                    val plan = PassengerDemandEngine.makePassengerPlan(w)
                    if (plan != null) {
                        val fStr = plan.flows.joinToString(";") {
                            "${it.origin}->${it.destination}:${it.trip.line}/${it.trip.direction.rawValue}:c${it.choices.map { c -> c.weight }}"
                        }
                        lines.add("plan:${mode.rawValue},$wk,$td=$fStr|hsum=${plan.hourly.sum()}")
                    }
                }
            }
        }

        // 5. Full 1440-minute release conservation + 04:00 send home
        for ((mode, td) in listOf(
            PaxJourneyRoutingMode.DIRECT to false,
            PaxJourneyRoutingMode.NETWORK to false,
            PaxJourneyRoutingMode.NETWORK to true,
        )) {
            var rw = PassengerDemandEngine.setPassengerRoutingMode(baseWorld, mode)
            rw = PassengerDemandEngine.setWeeklyDemand(rw, false)
            rw = PassengerDemandEngine.setTidalDemand(rw, td)
            val (afterInit, initialRel) = PassengerDemandEngine.passengerRelease(rw)
            rw = afterInit
            var rel = checkNotNull(initialRel)
            for (m in 0..<1_440) {
                val (nextWorld, nextRel) = PassengerDemandEngine.releasePassengers(rw, GameTime.ofMinutes(420L + m), rel)
                rw = nextWorld
                rel = nextRel
            }
            rw = PassengerDemandEngine.keepRemainders(rw, rel)
            val stats = rw.passengers.joinToString("|") { p ->
                val rem = p.remainders.joinToString(",") { "${it.destination}=${it.value}" }
                "${p.station}:rel=${p.released},w=${p.waitingCount},ov=${p.overflowed},rem=$rem"
            }
            lines.add("rel1440:${mode.rawValue},$td=$stats|bal=${rw.passengerRouteBalances.size}")
            var home = PassengerDemandEngine.sendWaitingPassengersHome(rw, GameTime(4L * 3_600L - 60L))
            val before = home.passengers.sumOf { it.waitingCount }
            home = PassengerDemandEngine.sendWaitingPassengersHome(home, GameTime(4L * 3_600L))
            val after = home.passengers.sumOf { it.waitingCount }
            val ab = home.passengers.sumOf { it.abandoned }
            lines.add("home:${mode.rawValue},$td=before=$before,after=$after,ab=$ab")
        }

        val body = lines.joinToString("\n") + "\n"
        assertEquals(1_243, lines.size)
        assertEquals("74db1d19bbc64e9b100a847f8a5f56eeac5b9dd83068abde39de583cc341acec", sha256(body))
    }

    @Test
    fun tourismGoldenSweepMatchesSwift() {
        val lines = ArrayList<String>(5_250)
        val rng = SplitMix64(0x2188_0003L)

        for (s in 0L..600L) lines.add("pot:$s=${TourismEngine.potentialTourists(s)}")
        for (e in -5L..20L) lines.add("mus:$e=${TourismEngine.museumStars(e)}")

        val holidaySamples = listOf(null, HolidayKind.NEW_YEAR, HolidayKind.SPRING_FESTIVAL, HolidayKind.NATIONAL_DAY, HolidayKind.CHRISTMAS)
        val domSamples = listOf(1, 2, 14, 15, 16, 28, 31)
        val holRaw = mapOf(
            HolidayKind.NEW_YEAR to "newYear",
            HolidayKind.SPRING_FESTIVAL to "springFestival",
            HolidayKind.NATIONAL_DAY to "nationalDay",
            HolidayKind.CHRISTMAS to "christmas",
        )
        for (kind in AttractionKind.entries) {
            for (wd in 0..6) {
                for (hol in holidaySamples) {
                    for (dom in domSamples) {
                        val hStr = hol?.let { holRaw.getValue(it) } ?: "nil"
                        lines.add("df:${kind.rawValue},$wd,$hStr,$dom=${TourismEngine.dayFactor(kind, wd, hol, dom)}")
                    }
                }
            }
            for (m in 1..12) lines.add("sf:${kind.rawValue},$m=${TourismEngine.seasonFactor(kind, m)}")
            for (wx in VenueWeather.entries) lines.add("wf:${kind.rawValue},${wx.rawValue}=${TourismEngine.weatherFactor(kind, wx)}")
            lines.add("wfc:${kind.rawValue}=${TourismEngine.weatherFactor(kind, clear = true)}:${TourismEngine.weatherFactor(kind, clear = false)}")
        }

        repeat(2_000) {
            val stars = rng.nextInt(601).toLong()
            val d = rng.nextLong(3_500L)
            val s = 400L + rng.nextLong(1_300L)
            val wx = 200L + rng.nextLong(1_000L)
            val t = TourismEngine.tourists(stars, d, s, wx)
            val v = TourismEngine.visitors(stars, d, s, wx)
            val lvl = rng.nextInt(3).toLong()
            val rev = TourismEngine.shopRevenue(t, lvl).amount
            lines.add("tv:$stars,$d,$s,$wx,$lvl=$t:$v:$rev")
        }

        val windows = listOf(
            PaxCrowdingWindow.AllDay,
            PaxCrowdingWindow.Hours(360, 1_380),
            PaxCrowdingWindow.Hours(360, 660),
            PaxCrowdingWindow.Hours(840, 1_380),
            PaxCrowdingWindow.Hours(1_320, 1_560),
            PaxCrowdingWindow.Hours(1_260, 1_500),
        )
        val tisList = listOf(
            Triple(0, 0, 0),
            Triple(1, 0, 0),
            Triple(0, 1, 0),
            Triple(0, 0, 1),
            Triple(1, 1, 1),
        )
        for (d in listOf(-2L, -1L, 0L, 1L, 365L)) {
            lines.add("ca0:$d=${TourismEngine.countedAt(d).seconds}")
            windows.forEachIndexed { wi, win ->
                lines.add("caw:$d,$wi=${TourismEngine.countedAt(d, win).seconds}")
                tisList.forEachIndexed { ti, (pk, op, lo) ->
                    val setsTrains: (ServiceLevelKind) -> Boolean = { lvl ->
                        when (lvl) {
                            ServiceLevelKind.PEAK -> pk >= 1
                            ServiceLevelKind.OFF_PEAK -> op >= 1
                            ServiceLevelKind.LOW -> lo >= 1
                            ServiceLevelKind.CLOSED -> false
                        }
                    }
                    lines.add("cal:$d,$wi,$ti=${TourismEngine.countedAt(d, win, PaxCrowdingDay.STANDARD, setsTrains).seconds}")
                }
            }
        }

        // foundAttractions across 12 seeds & 3 world shapes
        val shapes = listOf(
            MapExpansion.TILE_LENGTH to MapExpansion.TILE_LENGTH,
            MapExpansion.TILE_LENGTH * 2L to MapExpansion.TILE_LENGTH * 2L,
            (MapExpansion.TILE_LENGTH + 500_000L) to (MapExpansion.TILE_LENGTH + 300_000L),
        )
        shapes.forEachIndexed { si, (bw, bh) ->
            val bounds = CatalogWorldBounds(width = bw, height = bh)
            val cells = ArrayList<LandBlockCell>()
            for (r in listOf(20L, 60L, 120L, 280L)) {
                for (c in listOf(30L, 90L, 180L, 300L)) {
                    if ((c + 1L) * LandBlocksEngine.CELL_LENGTH <= bw && (r + 1L) * LandBlocksEngine.CELL_LENGTH <= bh) {
                        cells.add(LandBlockCell(r, c, LandBlockUse.LEISURE, 0L, 100L))
                    }
                }
            }
            val terrain = LandBlockTerrain.of(
                water = listOf(LandBlockPosition(50L, 40L), LandBlockPosition(50L, 41L), LandBlockPosition(100L, 0L)),
                steep = listOf(LandBlockPosition(80L, 70L), LandBlockPosition(80L, 71L)),
            )
            for (seed in 1u..4u) {
                val res = TourismEngine.foundAttractions(
                    seed = seed * 1_009u + si.toUInt(),
                    bounds = bounds,
                    landCells = cells,
                    terrain = terrain,
                    current = null,
                    now = GameTime.ZERO,
                )
                val ts = checkNotNull(res.tourism)
                val summary = ts.attractions.joinToString(";") {
                    "${it.id}:${it.englishName}:${it.kind.rawValue}:${it.baseStars}@${it.point.x},${it.point.y}"
                }
                lines.add("found[$si,$seed]:n=${ts.attractions.size},next=${ts.nextID}|$summary")
            }
        }

        // Full tourism flows with Day Pass (NT$30), all 9 kinds, Ming-Ri train, closeTourismDay, settleTourism, migrations, JSON & validation
        val bounds = CatalogWorldBounds(2_000_000L, 2_000_000L)
        val tourStations = listOf(
            TourismStationInfo(1L, CatalogPlanPoint(10_000L, 100_000L), isOutsideConnection = true),
            TourismStationInfo(2L, CatalogPlanPoint(200_000L, 100_000L)),
            TourismStationInfo(3L, CatalogPlanPoint(400_000L, 100_000L)),
            TourismStationInfo(4L, CatalogPlanPoint(600_000L, 100_000L)),
        )
        val tourLine = TourismLineInfo(id = 1L, stops = listOf(1L, 2L, 3L, 4L), trains = listOf(1L))
        val mingRi = TourismTrainInfo(id = 1L, typeRow = 10, sightseeingStars = TourismEngine.STARS_PER_LUXURY_TRAIN)
        val attrs = AttractionKind.entries.mapIndexed { idx, kind ->
            val pt = if (idx % 2 == 0) CatalogPlanPoint(405_000L, 100_000L) else CatalogPlanPoint(605_000L, 100_000L)
            Attraction((idx + 1).toLong(), "景點${idx + 1}", "Sight ${idx + 1}", pt, kind, 250L + (idx % 3) * 75L)
        }
        val now100 = GameTime(100L * GameTime.SECONDS_PER_DAY + 12L * 3_600L)
        var tState = checkNotNull(TourismEngine.setTourism(null, attrs, now100).tourism)
        var balance = Money(10_000_000_000L)
        TourismEngine.investInSouvenirShop(tState, 1L, balance).done().let { tState = it.tourism; balance = it.balance }
        TourismEngine.investInSouvenirShop(tState, 1L, balance).done().let { tState = it.tourism; balance = it.balance }
        TourismEngine.investInSouvenirShop(tState, 2L, balance).done().let { tState = it.tourism; balance = it.balance }

        val tw = TourismWorld(
            bounds = bounds,
            now = now100,
            tourism = tState,
            balance = balance,
            economyMode = EconomyMode.MANAGEMENT,
            dayPassPrice = Money(3_000L),
            stations = tourStations,
            lines = listOf(tourLine),
            trains = listOf(mingRi),
            directReaches = { a, b -> a != b && a in 1L..4L && b in 1L..4L },
            // Default standard fare in management mode with no custom FareRules is NT$15 (1_500 cents);
            // passFare subtracts outsideFare when touching an outside connection (here standard fareBaseline = 1_500,
            // and tripFare = standardFare(1_500) + outsideFare(1_500) -> passFare = 1_500 for every pair!).
            passFare = { _, _ -> Money(1_500L) },
        )
        for (a in tState.attractions) {
            lines.add(
                "tattr[${a.id}]:st=${TourismEngine.stars(tw, a)},exp=${TourismEngine.touristsExpected(tw, a, 100L)}," +
                    "vis=${TourismEngine.visitorsExpected(tw, a, 100L)},stat=${TourismEngine.attractionStatus(tw, a.id).rawValue}",
            )
        }
        val flowRes = TourismEngine.touristFlows(tw, 100L) { from, to -> TourismEngine.reaches(tw, from, to, null) }
        for (from in flowRes.flows.pairs.keys.sorted()) {
            val row = flowRes.flows.pairs.getValue(from)
            for (to in row.keys.sorted()) {
                val p = row.getValue(to)
                val h = flowRes.flows.hourly(from, to)
                lines.add("tflow[$from->$to]:out=${p.outbound},back=${p.back},tot=${p.total},h=${h.joinToString(",")}")
            }
        }
        lines.add("tarr:${flowRes.arrivals.keys.sorted().joinToString(",") { "$it=${flowRes.arrivals.getValue(it)}" }}")
        val pass = flowRes.passes
        val visitsStr = pass.visits.keys.sorted().joinToString(",") { "$it=${pass.visits.getValue(it)}" }
        lines.add("tpass:sold=${pass.sold},sales=${pass.sales.amount},jf=${pass.journeyFares.amount},r=${pass.rides},rf=${pass.rideFares.amount},v=$visitsStr")

        val closed100 = TourismEngine.closeTourismDay(tw, 100L)
        val t100 = checkNotNull(closed100.tourism)
        lines.add("close100:yr=${t100.year}|${t100.attractions.joinToString(",") { "${it.id}:${it.yesterday}/${it.thisYear}/${it.lastYear}" }}")
        val settled100 = checkNotNull(TourismEngine.settleTourism(t100, GameTime(101L * GameTime.SECONDS_PER_DAY)))
        val brStr = settled100.breakdown.joinToString(",") { "${it.item.rawValue}=${it.amount.amount}" }
        lines.add("settle100:kind=${settled100.kind.rawValue},amt=${settled100.amount.amount},b=$brStr")

        val t400 = checkNotNull(TourismEngine.closeTourismDay(tw.copy(tourism = t100), 400L).tourism)
        lines.add("close400:yr=${t400.year}|${t400.attractions.take(3).joinToString(",") { "${it.id}:${it.yesterday}/${it.thisYear}/${it.lastYear}" }}")
        val t1500 = checkNotNull(TourismEngine.closeTourismDay(tw.copy(tourism = t400), 1_500L).tourism)
        lines.add("close1500:yr=${t1500.year}|${t1500.attractions.take(3).joinToString(",") { "${it.id}:${it.yesterday}/${it.thisYear}/${it.lastYear}" }}")

        var migrated = Tourism(
            attractions = listOf(
                Attraction(1L, "士林夜市", "Shilin Night Market", CatalogPlanPoint(10_000L, 10_000L), AttractionKind.TOWN, 400L),
                Attraction(2L, "台北101", "Taipei 101", CatalogPlanPoint(20_000L, 10_000L), AttractionKind.TOWN, 500L),
                Attraction(3L, "故宮", "National Palace Museum", CatalogPlanPoint(30_000L, 10_000L), AttractionKind.TOWN, 500L),
                Attraction(4L, "龍山寺", "Lungshan Temple", CatalogPlanPoint(40_000L, 10_000L), AttractionKind.TOWN, 450L),
                Attraction(5L, "淡水漁人碼頭", "Tamsui Fisherman's Wharf", CatalogPlanPoint(50_000L, 10_000L), AttractionKind.COAST, 400L),
                Attraction(6L, "老街", "Old Street", CatalogPlanPoint(60_000L, 10_000L), AttractionKind.TOWN, 300L),
            ),
            year = 0L,
            nextID = 7L,
        )
        migrated = checkNotNull(TourismEngine.reclassifyNightMarkets(migrated))
        migrated = checkNotNull(TourismEngine.reclassifySightKinds(migrated))
        migrated = checkNotNull(TourismEngine.reclassifyHarbours(migrated))
        lines.add("reclass:${migrated.attractions.joinToString(",") { "${it.englishName}=${it.kind.rawValue}" }}")

        val jsonText = MultiRegionJson.encode(t1500.toJson())
        val decoded = Tourism.fromJson(MultiRegionJson.parse(jsonText))
        lines.add("codable:eq=${decoded == t1500},len=${jsonText.length}")

        lines.add("prob0:${TourismEngine.tourismProblem(t1500, bounds) ?: "nil"}")
        lines.add("probEmpty:${TourismEngine.tourismProblem(t1500.copy(attractions = emptyList()), bounds) ?: "nil"}")
        lines.add("probNext:${TourismEngine.tourismProblem(t1500.copy(nextID = 5L), bounds) ?: "nil"}")
        lines.add("probName:${TourismEngine.tourismProblem(t1500.copy(attractions = listOf(t1500.attractions[0].copy(name = "")) + t1500.attractions.drop(1)), bounds) ?: "nil"}")
        lines.add("probOOB:${TourismEngine.tourismProblem(t1500.copy(attractions = listOf(Attraction(1L, "OOB", "OOB", CatalogPlanPoint(2_000_000L, 0L), AttractionKind.TOWN, 300L)) + t1500.attractions.drop(1)), bounds) ?: "nil"}")

        val body = lines.joinToString("\n") + "\n"
        assertEquals(5_201, lines.size)
        assertEquals("8638a7787bf00147f6728e44ad1fe3e22ee03e99c76813463667122bf11c5813", sha256(body))
    }

    // endregion

    // region 3. Hand-worked PassengerRoutesEngine tests

    @Test
    fun buildGraphTracksDesignatedPlatformsPlatformChangesFreightAndLineTime() {
        val platA = PlatTransferPlatform(station = 2L, edge = 1L, start = 0L, end = 100L)
        val platB = PlatTransferPlatform(station = 2L, edge = 2L, start = 0L, end = 100L)
        val otherLevel = PlatTransferChange(PlatTransferKind.OTHER_LEVEL, walkSeconds = 40L, climbSeconds = 30L)
        val stations = listOf(
            PaxRouteStationInfo(1L, CatalogPlanPoint(0L, 0L)),
            PaxRouteStationInfo(2L, CatalogPlanPoint(50_000L, 0L)),
            PaxRouteStationInfo(3L, CatalogPlanPoint(100_000L, 0L)),
        )
        val line1 = PaxRouteLineInfo(
            id = 1L,
            stops = listOf(1L, 2L),
            serviceHeadway = { _, _ -> 20L },
            serviceJourney = { PaxRouteLineJourney(listOf(120L, 120L), 20L) },
            designatedPlatform = { _, _, stop -> if (stop == 1) platA else null },
        )
        val line2 = PaxRouteLineInfo(
            id = 2L,
            stops = listOf(2L, 3L),
            serviceHeadway = { _, _ -> 10L },
            serviceJourney = { PaxRouteLineJourney(listOf(120L, 120L), 10L) },
            designatedPlatform = { _, _, stop -> if (stop == 0) platB else null },
        )
        val freight = PaxRouteLineInfo(
            id = 3L,
            isFreight = true,
            stops = listOf(1L, 3L),
            serviceHeadway = { _, _ -> 5L },
            serviceJourney = { PaxRouteLineJourney(listOf(60L, 60L), 5L) },
        )
        val world = PaxRouteWorldSnapshot(
            now = GameTime.ofMinutes(480L),
            serviceDay = PaxCrowdingDay.STANDARD,
            stations = stations,
            lines = listOf(line1, line2, freight),
            serviceLevel = { line, time ->
                if (line.id == 2L && time.seconds < 0L) null else PaxCrowdingDay.STANDARD.level(TourismEngine.minuteOfDay(time))
            },
            platformChange = { a, b -> if (a == platA && b == platB) otherLevel else null },
        )

        val graph = PassengerRoutesEngine.buildGraph(world)
        assertEquals(4, graph.paths.size) // freight excluded
        assertEquals(listOf(null, platA), graph.paths[0].searched.platforms)
        assertEquals(platA, PassengerRoutesEngine.platformAt(graph.paths[0], 1))
        assertEquals(otherLevel, graph.platformChanges[platA to platB])
        assertEquals(PlatTransferChange(PlatTransferKind.UNSPECIFIED), graph.platformChanges[platB to platA])
        assertEquals(1_150L, PassengerRoutesEngine.passengerRoutes(setOf(1L, 2L, 3L), 1L, 3L, graph = graph).single().transferSeconds)
        assertEquals(3, PassengerRoutesEngine.stopsAt(graph.paths).size)

        // Decision 2168: moving a designated platform or lengthening platformChange
        // drops the affected component's memoized choices while keeping unrelated parts.
        val platC = PlatTransferPlatform(station = 2L, edge = 3L, start = 0L, end = 100L)
        val island = PlatTransferChange(PlatTransferKind.ACROSS_PLATFORM)
        val farStations = stations + listOf(
            PaxRouteStationInfo(7L, CatalogPlanPoint(300_000L, 0L)),
            PaxRouteStationInfo(8L, CatalogPlanPoint(350_000L, 0L)),
        )
        val farLine = PaxRouteLineInfo(
            id = 4L,
            stops = listOf(7L, 8L),
            serviceHeadway = { _, _ -> 20L },
            serviceJourney = { PaxRouteLineJourney(listOf(120L, 120L), 20L) },
        )
        fun memoWorld(line2Plat: PlatTransferPlatform, change: PlatTransferChange) = world.copy(
            stations = farStations,
            lines = listOf(
                line1,
                line2.copy(serviceHeadway = { _, _ -> 20L }, designatedPlatform = { _, _, stop -> if (stop == 0) line2Plat else null }),
                farLine,
            ),
            platformChange = { a, b -> if (a == platA && b == line2Plat) change else null },
        )
        val gIsland = PassengerRoutesEngine.buildGraph(memoWorld(platB, island))
        val gMoved = PassengerRoutesEngine.buildGraph(memoWorld(platC, otherLevel))
        val gLonger = PassengerRoutesEngine.buildGraph(memoWorld(platB, otherLevel))
        val nearPair = PaxRouteCachePair(1L, 3L)
        val farPair = PaxRouteCachePair(7L, 8L)
        val allIds = setOf(1L, 2L, 3L, 7L, 8L)
        val memo = PaxRouteCacheMemo<PaxRouteChoice>().use(gIsland).with(
            mapOf(
                nearPair to PassengerRoutesEngine.passengerRouteChoices(allIds, 1L, 3L, gIsland),
                farPair to PassengerRoutesEngine.passengerRouteChoices(allIds, 7L, 8L, gIsland),
            ),
        )
        assertEquals(720L, memo[nearPair]!!.single().route.transferSeconds)
        for (changedGraph in listOf(gMoved, gLonger)) {
            val after = memo.use(changedGraph)
            assertNull(after[nearPair])
            assertFalse(after.hasChoices(1L))
            assertNotNull(after[farPair])
            assertEquals(1_150L, PassengerRoutesEngine.passengerRouteChoices(allIds, 1L, 3L, changedGraph).single().route.transferSeconds)
        }

        // When line1 headway is 10 min (wait 300 s), matches Swift's PassengerRouteMoves
        // waiting-state bypass: 300 s + 720 s < 1,150 s (same-line inbound hop resets `aboard`).
        val fastLine1Graph = PassengerRoutesEngine.buildGraph(
            world.copy(lines = listOf(line1.copy(serviceHeadway = { _, _ -> 10L }), line2)),
        )
        val bypassed = PassengerRoutesEngine.passengerRoutes(setOf(1L, 2L, 3L), 1L, 3L, graph = fastLine1Graph).single()
        assertEquals(720L, bypassed.transferSeconds)
        assertEquals(15L, bypassed.waitMinutes)

        // lineTime override can exclude line 2 selectively
        val selective = PassengerRoutesEngine.buildGraph(world, lineTime = { line ->
            if (line.id == 2L) GameTime(-60L) else GameTime.ofMinutes(480L)
        })
        assertEquals(2, selective.paths.size)

        // Invalid ride-edge ban is ignored cleanly; connects & walkingTransfer respect same/unknown/linked
        val ignoredBan = PassengerRoutesEngine.shortest(graph, 1L, 3L, setOf(PaxRouteRideEdge(99, 0, 1, 1), PaxRouteRideEdge(0, 0, 2, 1)))
        assertNotNull(ignoredBan)
        assertNull(PassengerRoutesEngine.walkingTransfer(world, 1L, 1L))
        assertNull(PassengerRoutesEngine.walkingTransfer(world, 1L, 99L))
        val pts = mapOf(1L to CatalogPlanPoint(0L, 0L), 2L to CatalogPlanPoint(100_000L, 0L))
        val leg1 = PaxJourneyLeg(1L, null, PaxJourneyDirection.OUTBOUND, 1L, 1L)
        val leg2 = PaxJourneyLeg(2L, null, PaxJourneyDirection.OUTBOUND, 2L, 3L)
        assertFalse(PassengerRoutesEngine.connects(pts, leg1, leg2))
        assertTrue(PassengerRoutesEngine.connects(pts, leg1, leg2) { a, b -> a == 1L && b == 2L })
    }

    // endregion

    // region 4. Hand-worked PassengerDemandEngine tests

    @Test
    fun setStationDemandErrorOrderAndScaledTripsAndCommands() {
        val stations = listOf(
            PaxDemandStation(1L, CatalogPlanPoint(0L, 0L)),
            PaxDemandStation(2L, CatalogPlanPoint(100_000L, 0L)),
        )
        val world = PaxDemandWorld(
            now = GameTime(5L * GameTime.SECONDS_PER_DAY + 3_600L), // Saturday (day 5 -> weekday 6)
            stations = stations,
            hasDemandEvents = true,
            hasDisruptions = true,
            hooks = PaxDemandHooks(
                holidayBoost = { 100L },
                transitDisruptionDemandBoost = { 120L },
                weatherDrop = { _, _ -> 100L },
                demandMultiplier = { st, _ -> if (st == 1L) 1_500L else 1_000L },
            ),
        )

        // Error priority: unknownStation -> invalidStationDemand -> stationDemandFromLand
        assertEquals(GameError.UnknownStation(99L), PassengerDemandEngine.setStationDemand(world, 99L, StationDemand(SubsidiaryDemandKind.OFFICE, -1L)).error())
        assertEquals(GameError.InvalidStationDemand, PassengerDemandEngine.setStationDemand(world, 1L, StationDemand(SubsidiaryDemandKind.OFFICE, -1L)).error())
        assertEquals(GameError.StationDemandFromLand, PassengerDemandEngine.setStationDemand(world.copy(drawsDemandFromLand = true), 1L, StationDemand(SubsidiaryDemandKind.OFFICE, 100L)).error())

        // Valid set, townGrowth removal, and clear removes empty record
        val withGrowth = world.copy(townGrowthStations = listOf(1L, 2L))
        val set = PassengerDemandEngine.setStationDemand(withGrowth, 1L, StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 1_000L)).done()
        assertEquals(listOf(2L), set.townGrowthStations)
        assertEquals(1_000L, PassengerDemandEngine.stationDemand(set, 1L)?.dailyTrips)
        val cleared = PassengerDemandEngine.setStationDemand(set, 1L, null).done()
        assertTrue(cleared.passengers.isEmpty())

        // scaledTrips: network = (1000 + 100 + 120) * (1000 - 100) / 1000 = 1220 * 900 / 1000 = 1098
        // (1000 * 1500 * 1098 + 500_000) / 1_000_000 = 1647
        assertEquals(1_647L, PassengerDemandEngine.scaledTrips(set, 1_000L, 1L))
        assertEquals(1_500_000L, PassengerDemandEngine.attraction(set, StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 1_000L), 1L))
        assertEquals(5L, PassengerDemandEngine.demandDay(set))
        assertFalse(PassengerDemandEngine.isDemandWeekend(set))
        val weekly = PassengerDemandEngine.setWeeklyDemand(set, true)
        assertTrue(PassengerDemandEngine.isDemandWeekend(weekly))
    }

    @Test
    fun editTrackAsOneAbandonmentMissingRunReindexAndAllPassengerProblems() {
        val stations = listOf(
            PaxDemandStation(1L, CatalogPlanPoint(0L, 0L), capacity = 100L),
            PaxDemandStation(2L, CatalogPlanPoint(100_000L, 0L), capacity = 100L),
            PaxDemandStation(3L, CatalogPlanPoint(200_000L, 0L), capacity = 100L),
        )
        val line1 = PaxDemandLine(
            id = 1L,
            stops = listOf(1L, 2L, 3L),
            serviceCount = 2,
            callsOfService = { svc -> if (svc == 0) listOf(0, 1, 2) else listOf(0, 2) },
        )
        val jTransfer = checkNotNull(
            PaxJourney.of(
                1L,
                listOf(
                    PaxJourneyLeg(1L, null, PaxJourneyDirection.OUTBOUND, 1L, 2L),
                    PaxJourneyLeg(1L, 0L, PaxJourneyDirection.OUTBOUND, 2L, 3L),
                ),
            ),
        ).next!!
        val rec1 = StationPassengers(1L).with(demand = StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 500L), released = 30L)
        val rec2 = StationPassengers(2L).enqueueTransfer(10L, jTransfer, GameTime(60L), GameTime(120L)).record
        val base = PaxDemandWorld(
            now = GameTime(600L),
            stations = stations,
            lines = listOf(line1),
            passengers = listOf(rec1, rec2),
            riders = listOf(PaxDemandTrainRiders(1L, listOf(PaxDemandRidingGroup(1L, 3L, 5L, jTransfer)))),
            passengerRoutingMode = PaxJourneyRoutingMode.NETWORK,
        )

        // Ledger sums waiting across transfer station & riding on trains
        val ledger1 = PassengerDemandEngine.passengerLedger(base, 1L)
        assertEquals(30L, ledger1.released)
        assertEquals(10L, ledger1.waiting)
        assertEquals(5L, ledger1.riding)

        // editTrackAsOne atomic rollback on error
        val rolledBack = PassengerDemandEngine.editTrackAsOne<Unit>(base) { _ ->
            GameErrorOutcome.Refused(GameError.UnknownStation(99L))
        }
        assertEquals(GameError.UnknownStation(99L), rolledBack.error())
        assertEquals(10L, PassengerDemandEngine.waitingPassengers(base, 2L).single().count)

        // reindexPassengerJourneys removes pattern 0 from waiting (at st2) and riders, credits origin st1,
        // and matches Swift's exact behavior (leaves empty st2 record)
        val reindexed = PassengerDemandEngine.reindexPassengerJourneys(base, line = 1L, removingPattern = 0L)
        assertEquals(10L, reindexed.passengers.first { it.station == 1L }.abandoned) // 10 waiting; rider is currently riding pattern 0 so keeps riding!
        assertTrue(reindexed.passengers.first { it.station == 2L }.isEmpty)
        assertEquals(1, reindexed.riders.size)

        // abandonPassengers at st2 removes empty st2 record and credits st1
        val ab2 = PassengerDemandEngine.abandonPassengers(base, waitingAt = 2L)
        assertEquals(1, ab2.passengers.size)
        assertEquals(10L, ab2.passengers.single().abandoned)

        // waitsForAMissingRun & sendAwayPassengersWaitingForNoTrip
        val runLine = PaxDemandLine(
            id = 1L,
            hasRuns = true,
            stops = listOf(1L, 2L, 3L),
            runsServe = { from, to -> from == 0 && to == 2 }, // skips stop 1
        )
        val directWaiting = StationPassengers(1L).release(7L, 2L, PassengerTrip(1L, PaxJourneyDirection.OUTBOUND), GameTime(60L))
        val runWorld = base.copy(lines = listOf(runLine), passengers = listOf(directWaiting), passengerRoutingMode = PaxJourneyRoutingMode.DIRECT)
        assertTrue(PassengerDemandEngine.waitsForAMissingRun(runWorld, directWaiting.waiting.single(), 1L))
        val cleaned = PassengerDemandEngine.sendAwayPassengersWaitingForNoTrip(runWorld)
        assertEquals(7L, cleaned.passengers.single().abandoned)
        assertTrue(cleaned.passengers.single().waiting.isEmpty())

        // linesNotYetRunning
        val today = PassengerDemandEngine.dayIndex(GameTime(10L * GameTime.SECONDS_PER_DAY + 600L))
        val unopenWorld = base.copy(
            lines = listOf(line1.copy(runDays = listOf(today, today))),
            acquisitions = listOf(PaxDemandAcquisition(line = 1L, day = today)),
        )
        assertEquals(setOf(1L), PassengerDemandEngine.linesNotYetRunning(unopenWorld, GameTime(10L * GameTime.SECONDS_PER_DAY + 600L)))

        // passengerProblem branches
        assertNull(PassengerDemandEngine.passengerProblem(base.copy(lines = listOf(line1.copy(callsOfService = { listOf(0, 1, 2) })))))
        assertEquals(
            "Passenger records must be listed once each, by ascending station.",
            PassengerDemandEngine.passengerProblem(base.copy(passengers = listOf(rec2, rec1))),
        )
        assertEquals(
            "Passengers wait at station 9, which does not exist.",
            PassengerDemandEngine.passengerProblem(base.copy(passengers = listOf(StationPassengers(9L)))),
        )
        assertEquals(
            "More passengers wait at station 1 than it holds.",
            PassengerDemandEngine.passengerProblem(base.copy(stations = listOf(stations[0].copy(capacity = 5L), stations[1], stations[2]), passengers = listOf(directWaiting))),
        )
        assertEquals(
            "Station 1 was full on a day still to come.",
            PassengerDemandEngine.passengerProblem(base.copy(passengers = listOf(rec1.with(lastFullDay = 5L)))),
        )
        assertEquals(
            "Passengers at station 2 ${PassengerDemandEngine.WAITING_FOR_NO_TRIP}",
            PassengerDemandEngine.passengerProblem(base.copy(lines = emptyList())),
        )
        assertEquals(
            "A transfer group at station 2 has no releasing origin.",
            PassengerDemandEngine.passengerProblem(base.copy(lines = listOf(line1.copy(callsOfService = { listOf(0, 1, 2) })), passengers = listOf(rec1.with(released = 0L), rec2))),
        )
        assertEquals(
            "Passengers at station 2 were released at or after the current minute.",
            PassengerDemandEngine.passengerProblem(base.copy(now = GameTime(60L), lines = listOf(line1.copy(callsOfService = { listOf(0, 1, 2) })))),
        )
        assertEquals(
            "Station 1 keeps a remainder for a station it cannot send passengers to.",
            PassengerDemandEngine.passengerProblem(base.copy(passengers = listOf(rec1.with(remainders = listOf(DemandRemainder(99L, 50L)))))),
        )
        val j13 = checkNotNull(PaxJourney.of(1L, listOf(PaxJourneyLeg(1L, null, PaxJourneyDirection.OUTBOUND, 1L, 3L))))
        val bal1 = PaxJourneyRouteBalance(1L, 3L, listOf(j13), listOf(100L), listOf(0L))
        val bal2 = PaxJourneyRouteBalance(1L, 2L, listOf(checkNotNull(PaxJourney.of(1L, listOf(PaxJourneyLeg(1L, null, PaxJourneyDirection.OUTBOUND, 1L, 2L))))), listOf(100L), listOf(0L))
        assertEquals(
            "Route balances must be listed once per OD pair, in order.",
            PassengerDemandEngine.passengerProblem(base.copy(passengers = listOf(rec1), passengerRouteBalances = listOf(bal1, bal2))),
        )
        assertEquals(
            "An OD route balance is invalid.",
            PassengerDemandEngine.passengerProblem(base.copy(passengers = listOf(rec1), passengerRouteBalances = listOf(bal1.copy(balances = listOf(1L))))),
        )
    }

    @Test
    fun dailyDemandContextCancellationAndOnlyDestinationParityAndExternalHooks() {
        val stations = listOf(
            PaxDemandStation(1L, CatalogPlanPoint(0L, 0L)),
            PaxDemandStation(2L, CatalogPlanPoint(100_000L, 0L)),
            PaxDemandStation(3L, CatalogPlanPoint(200_000L, 0L)),
        )
        val routeLine = PaxRouteLineInfo(
            id = 1L,
            stops = listOf(1L, 2L, 3L),
            serviceHeadway = { _, _ -> 10L },
            serviceJourney = { PaxRouteLineJourney(listOf(120L, 120L, 120L, 120L), 10L) },
        )
        val graph = PassengerRoutesEngine.buildGraph(
            PaxRouteWorldSnapshot(
                now = GameTime.ofMinutes(480L),
                serviceDay = PaxCrowdingDay.STANDARD,
                stations = stations.map { PaxRouteStationInfo(it.id, it.point) },
                lines = listOf(routeLine),
                serviceLevel = { _, _ -> ServiceLevelKind.PEAK },
            ),
        )
        val world = PaxDemandWorld(
            now = GameTime.ofMinutes(480L),
            stations = stations,
            lines = listOf(PaxDemandLine(1L, stops = listOf(1L, 2L, 3L), isHighSpeed = true)),
            passengers = listOf(
                StationPassengers(1L).with(demand = StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 2_000L, hinterland = 50_000L)),
                StationPassengers(2L).with(demand = StationDemand(SubsidiaryDemandKind.OFFICE, 1_000L)),
                StationPassengers(3L).with(demand = StationDemand(SubsidiaryDemandKind.SCENIC, 1_000L, hinterland = 30_000L)),
            ),
            passengerRoutingMode = PaxJourneyRoutingMode.NETWORK,
            hooks = PaxDemandHooks(
                buildRouteGraph = { graph },
                fareDemandFactor = { _, _ -> 900L },
                fareClassKeeps = { mapOf(1L to 800L) },
                intercityTrips = { _, _, dest, _, _ -> if (dest == 3L) 400L else 0L },
                modeShiftKept = { trips, _, _, _ -> trips * 900L / 1_000L },
                coachRivals = { mapOf(1L to mapOf(3L to PaxDemandCoachRival(cost = 40L))) },
                coachKept = { trips, _, _, _, fast, _ -> if (fast) trips * 950L / 1_000L else trips * 700L / 1_000L },
            ),
        )

        assertNull(PassengerDemandEngine.dailyDemandContext(world) { false })
        val ctx = checkNotNull(PassengerDemandEngine.dailyDemandContext(world))
        val all = PassengerDemandEngine.dailyDemandDetails(world, 1L, ctx)
        assertEquals(2, all.size)
        for (detail in all) {
            val one = PassengerDemandEngine.dailyDemandDetails(world, 1L, ctx, onlyDestination = detail.destination).single()
            assertEquals(detail, one)
            assertEquals(detail.trips, PassengerDemandEngine.dailyDemand(world, 1L, detail.destination, ctx))
        }
        val d3 = all.first { it.destination == 3L }
        assertTrue(d3.tooExpensive > 0L)
        assertTrue(d3.switched > 0L)
        assertTrue(d3.byCoach > 0L)
    }

    // endregion

    // region 5. Hand-worked TourismEngine tests

    @Test
    fun feederAccessPriorityHotelsCompanySightsMuseumExhibitsAndSources() {
        val cell = LandBlocksEngine.CELL_LENGTH
        val bounds = CatalogWorldBounds(width = 128L * cell, height = 32L * cell)
        val stA = TourismStationInfo(1L, TourismEngine.middleOfCell(LandBlockPosition(8L, 10L)), residents = 5_000L)
        val stB = TourismStationInfo(2L, TourismEngine.middleOfCell(LandBlockPosition(8L, 80L)), residents = 8_000L)
        val sightPt = TourismEngine.middleOfCell(LandBlockPosition(8L, 35L)) // > 800 m from both A and B

        val bus = TourismBusRoute(id = 10L, dailyDepartures = 20L, station = null, stops = listOf(LandBlockPosition(8L, 11L), LandBlockPosition(8L, 35L)))
        val ferry = TourismFerryRoute(id = 20L, hasHeadway = true, piers = listOf(LandBlockPosition(8L, 10L), LandBlockPosition(8L, 35L)))
        val cableway = TourismCableway(
            id = 30L,
            transfer = TourismCablewayTransfer(station = 1L, stop = 0),
            stops = listOf(TourismCablewayStop(LandBlockPosition(8L, 10L), true), TourismCablewayStop(LandBlockPosition(8L, 35L), true)),
            isOpen = { day -> day != 7L },
        )

        val sight = Attraction(1L, "山", "Hill", sightPt, AttractionKind.MOUNTAIN, 300L)
        val baseWorld = TourismWorld(
            bounds = bounds,
            now = GameTime(10L * GameTime.SECONDS_PER_DAY),
            tourism = Tourism(attractions = listOf(sight), year = 0L, nextID = 2L),
            stations = listOf(stA, stB),
            lines = listOf(TourismLineInfo(1L, stops = listOf(1L, 2L))),
            trains = listOf(
                TourismTrainInfo(1L, typeRow = 5, sightseeingStars = 0L),
                TourismTrainInfo(2L, typeRow = 2, sightseeingStars = 0L),
            ),
            placedBuildings = listOf(
                TourismBuildingInfo(101L, SubsidiaryBuildingKind.HOTEL, sightPt),
                TourismBuildingInfo(102L, SubsidiaryBuildingKind.HOTEL, sightPt),
                TourismBuildingInfo(103L, SubsidiaryBuildingKind.HOTEL, sightPt), // 3rd hotel does not add beyond 2
                TourismBuildingInfo(201L, SubsidiaryBuildingKind.TEMPLE, stA.point),
                TourismBuildingInfo(202L, SubsidiaryBuildingKind.TEMPLE, stA.point), // shares tourists with 201
                TourismBuildingInfo(203L, SubsidiaryBuildingKind.RAILWAY_MUSEUM, stB.point, exhibits = listOf(2)),
            ),
            busRoutes = listOf(bus),
            ferryRoutes = listOf(ferry),
            cableways = listOf(cableway),
            directReaches = { a, b -> a != b },
        )

        // Priority: cableway > ferry > bus; on day 7 cableway is closed -> falls back to ferry!
        assertEquals(TourismFeederAccess(1L, TourismFeeder.Cableway(30L)), TourismEngine.feederAccess(baseWorld, sightPt, day = 1L))
        assertEquals(TourismFeederAccess(1L, TourismFeeder.Ferry(20L)), TourismEngine.feederAccess(baseWorld, sightPt, day = 7L))
        assertEquals(
            TourismFeederAccess(1L, TourismFeeder.Bus(10L)),
            TourismEngine.feederAccess(baseWorld.copy(cableways = emptyList(), ferryRoutes = emptyList()), sightPt, day = 1L),
        )
        assertEquals(1L, TourismEngine.attractionStation(baseWorld, 1L))

        // Hotels cap at 2 (+50 stars); hotelGuests divides across all 3 hotels
        assertEquals(3L, TourismEngine.hotelsNear(baseWorld, sight))
        assertEquals(350L, TourismEngine.stars(baseWorld, sight))
        val expectedOnDay10 = TourismEngine.touristsExpected(baseWorld, sight, 10L)
        assertEquals(expectedOnDay10 * 80L / 1_000L / 3L, TourismEngine.hotelGuests(baseWorld, sight, 10L))

        // Company sights & museum exhibits
        val companySights = TourismEngine.companySights(baseWorld)
        assertEquals(3, companySights.size)
        assertEquals(2L, companySights.first { it.building == 201L }.sharing)
        assertEquals(165L, companySights.first { it.building == 203L }.sight.baseStars) // 150 + 15 * 1
        assertEquals(listOf(2, 5), TourismEngine.ownedTrainTypes(baseWorld))
        val collected = TourismEngine.collectMuseumExhibits(baseWorld)
        assertEquals(listOf(2, 5), collected.first { it.id == 203L }.exhibits)

        // Souvenir shop errors & custom ruleModifiers
        assertEquals(GameError.TourismNotEnabled, TourismEngine.investInSouvenirShop(null, 1L, Money(1_000_000_000L)).error())
        assertEquals(GameError.UnknownAttraction(99L), TourismEngine.investInSouvenirShop(baseWorld.tourism, 99L, Money(1_000_000_000L)).error())
        assertEquals(
            GameError.InsufficientFunds(Money(90_000_000L), Money(100L)),
            TourismEngine.investInSouvenirShop(baseWorld.tourism, 1L, Money(100L)).error(),
        )
        val lvl1 = TourismEngine.investInSouvenirShop(baseWorld.tourism, 1L, Money(500_000_000L)).done()
        val lvl2 = TourismEngine.investInSouvenirShop(lvl1.tourism, 1L, lvl1.balance).done()
        assertEquals(GameError.AttractionMaxedOut, TourismEngine.investInSouvenirShop(lvl2.tourism, 1L, lvl2.balance).error())

        // addAttractions & renameAttraction (decision 2176: renames every matching attraction)
        val (added, changed) = TourismEngine.addAttractions(baseWorld.tourism, listOf(sight.copy(name = "海", englishName = "Sea"), sight.copy(name = "海二", englishName = "Sea")))
        assertTrue(changed)
        assertEquals(3, added!!.attractions.size)
        assertEquals(2L, added.attractions[1].id)
        assertEquals(3L, added.attractions[2].id)
        val renamed = TourismEngine.renameAttraction(added, "Sea", "北海岸", "North Coast")!!
        assertEquals("Hill", renamed.attractions[0].englishName)
        assertEquals("North Coast", renamed.attractions[1].englishName)
        assertEquals("北海岸", renamed.attractions[1].name)
        assertEquals("North Coast", renamed.attractions[2].englishName)
        assertEquals("北海岸", renamed.attractions[2].name)

        // Typhoon status overrides station & source checks
        val typhoonWorld = baseWorld.copy(
            typhoonsOnDay = { listOf(TourismTyphoon(start = 10L, end = 12L, centre = sightPt, radius = 10_000L)) },
        )
        assertEquals(AttractionStatus.TYPHOON, TourismEngine.attractionStatus(typhoonWorld, 1L))
        assertEquals(0L, TourismEngine.touristsExpected(typhoonWorld, 1L, 10L))

        // touristSources skips unreachable top residential station so #6 gets picked, and adds airport weight
        val candidates = (1L..7L).map { id -> TourismCandidate(station = id, outside = id == 1L, residents = id * 1_000L) }
        val srcWorld = baseWorld.copy(hasAirports = true, airportTouristWeights = { mapOf(2L to 4_000L) })
        val sources = TourismEngine.touristSources(srcWorld, station = 7L, candidates = candidates) { origin -> origin != 6L }
        assertEquals(listOf(1L, 2L, 3L, 4L, 5L), sources.map { it.station })
        assertEquals(201_000L, sources.first { it.station == 1L }.weight) // 200_000 outside + 1_000 residents
        assertEquals(6_000L, sources.first { it.station == 2L }.weight) // 4_000 airport + 2_000 residents

        // Malformed JSON rejected
        assertThrows(MultiRegionDecodingException::class.java) {
            Attraction.fromJson(MultiRegionJson.parse("""{"id":1,"name":"A"}"""))
        }

        // Additional queries: statuses map, companySightStatus, sightVisitors, servingStationID, railwayMuseum, setTourism disposal
        val statuses = TourismEngine.attractionStatuses(baseWorld)
        assertEquals(mapOf(1L to AttractionStatus.OK), statuses)
        assertEquals(AttractionStatus.OK, TourismEngine.companySightStatus(baseWorld, 201L))
        assertEquals(AttractionStatus.NO_STATION, TourismEngine.companySightStatus(baseWorld, 999L))
        assertEquals(1L, TourismEngine.servingStationID(baseWorld, companySights.first { it.building == 201L }.sight))
        assertEquals(203L, TourismEngine.railwayMuseum(baseWorld)?.id)
        assertFalse(TourismEngine.hasSightseeingTrain(baseWorld, sight))
        assertTrue(TourismEngine.sightVisitors(baseWorld, baseWorld.placedBuildings.first { it.id == 201L }, 10L) > 0L)
        assertEquals(0L, TourismEngine.sightVisitors(baseWorld, baseWorld.placedBuildings.first { it.id == 201L }, 9L)) // day-1 reads building.visitors
        val disposed = TourismEngine.setTourism(lvl2.tourism, null, GameTime.ZERO)
        assertNull(disposed.tourism)
        assertEquals(listOf(1L), disposed.disposedShopOwners)
        assertTrue(disposed.invalidatesPassengerPlan)

        // currentTouristFlows early cancellation & direct/network paths
        assertTrue(TourismEngine.currentTouristFlows(baseWorld) { false }.isEmpty)
        assertFalse(TourismEngine.currentTouristFlows(baseWorld).isEmpty)
    }

    @Test
    fun passengerDemandIsServedRingRunsMemoAndPlanBridging() {
        val stations = listOf(
            PaxDemandStation(1L, CatalogPlanPoint(0L, 0L)),
            PaxDemandStation(2L, CatalogPlanPoint(10_000L, 0L)),
            PaxDemandStation(3L, CatalogPlanPoint(20_000L, 0L)),
        )
        val ringLine = PaxDemandLine(
            id = 10L,
            isRing = true,
            stops = listOf(1L, 2L, 3L),
            window = PaxCrowdingWindow.Hours(360, 1_320),
            serviceHeadway = { _, lvl -> if (lvl == ServiceLevelKind.PEAK) 10L else null },
        )
        val ringRunsLine = PaxDemandLine(
            id = 11L,
            isRing = true,
            hasRuns = true,
            stops = listOf(1L, 2L, 3L),
            runsServeRing = { from, to, way -> from == 0 && to == 2 && way == PaxRouteRingDirection.INNER },
        )
        val freightLine = PaxDemandLine(id = 12L, isFreight = true, stops = listOf(1L, 2L))
        val world = PaxDemandWorld(stations = stations, lines = listOf(ringLine, ringRunsLine, freightLine))

        val memo = PaxDemandDispatchMemo()
        val ringLeg = PaxJourneyLeg(10L, null, PaxJourneyDirection.OUTBOUND, 1L, 3L)
        assertTrue(PassengerDemandEngine.isServed(world, ringLeg, memo))
        assertTrue(memo.scheduledServices[PaxDemandScheduledService(10L, null)] == true)
        assertTrue(PassengerDemandEngine.isServed(world, PaxJourneyLeg(11L, null, PaxJourneyDirection.OUTBOUND, 1L, 3L)))
        assertFalse(PassengerDemandEngine.isServed(world, PaxJourneyLeg(11L, null, PaxJourneyDirection.INBOUND, 1L, 3L)))
        val freightLeg = PaxJourneyLeg(12L, null, PaxJourneyDirection.OUTBOUND, 1L, 2L)
        assertFalse(PassengerDemandEngine.isServed(world, freightLeg, onFreightLines = false))
        assertTrue(PassengerDemandEngine.isServed(world, freightLeg, onFreightLines = true))

        // PassengerPlan bridges cleanly to PassengerLegFlowsEngine
        val j = checkNotNull(PaxJourney.of(1L, listOf(ringLeg)))
        val plan = PaxDemandPlan(
            flows = listOf(PaxDemandPlanFlow(1L, 0, 3L, PassengerTrip(10L, PaxJourneyDirection.OUTBOUND), listOf(PaxDemandPlanChoice(j, 100L)))),
            hourly = List(24) { if (it == 8) 42L else 0L },
        )
        val legFlows = PassengerLegFlowsEngine.plannedPassengerLegFlows(PaxLegFlowKept.Plan(plan.toLegFlowPlan()))!!
        assertEquals(1, legFlows.size)
        assertEquals(42L, legFlows.single().hourly[8])
    }

    // endregion
}
