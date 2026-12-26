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
 * Decision 2163: 1:1 Android pure-rule ports of five files in GameCore's
 * `Passenger/`:
 *
 * - `AirRoute.swift` -> [AirRouteEngine]
 * - `BusRoute.swift` -> [BusRouteEngine]
 * - `Cableway.swift` -> [CablewayEngine]
 * - `Ferry.swift` -> [FerryEngine]
 * - `FareClassDemand.swift` -> [FareClassDemandEngine]
 *
 * 1. Source SHA-256 locks (comments and whitespace stripped) + direct constant
 *    and enum order verification against the Swift sources;
 * 2. Static determinism / JDK 17 / hygiene checks on all five engine files;
 * 3. Hand-worked boundary, error-order, overflow, JSON and probe regressions;
 * 4. Five Swift 6.4.4 golden sweeps (8,881 lines total) produced by running the
 *    complete unmodified `Sources/GameCore/` with identical `SplitMix64` seeds.
 */
class MultimodalAndFareClassEnginesTest {
    private class SweepRng(seed: Long) {
        private var state = seed.toULong()

        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun int(bound: Long): Long = (next() % bound.toULong()).toLong()

        fun below(bound: Int): Int = int(bound.toLong()).toInt()

        fun range(low: Long, high: Long): Long = low + int(high - low + 1L)

        fun oneIn(bound: Long): Boolean = int(bound) == 0L

        fun <T> pick(list: List<T>): T = list[below(list.size)]
    }

    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Passenger/$name").readText()

    private fun bare(source: String): String = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun sha256Lines(lines: List<String>): String = sha256(lines.joinToString("\n") + "\n")

    private fun <T> GameErrorOutcome<T>.done(): T = (this as GameErrorOutcome.Done<T>).value

    private fun GameErrorOutcome<*>.error(): GameError = (this as GameErrorOutcome.Refused).error

    private fun errTag(error: GameError): String = when (error) {
        GameError.IdsExhausted -> "idsExhausted"
        GameError.InvalidAirRoute -> "invalidAirRoute"
        is GameError.RunwayTooShort -> "runwayTooShort:${error.airport}:${error.size.raw}"
        GameError.AirRouteAlreadyBought -> "airRouteAlreadyBought"
        is GameError.UnknownAirRoute -> "unknownAirRoute:${error.route}"
        is GameError.InsufficientFunds -> "insufficientFunds:${error.required.amount}:${error.available.amount}"
        GameError.RoadsNotEnabled -> "roadsNotEnabled"
        is GameError.UnknownStation -> "unknownStation:${error.station}"
        GameError.InvalidBusRoute -> "invalidBusRoute"
        GameError.BusStopOffRoad -> "busStopOffRoad"
        is GameError.BusStopsNotConnected -> "busStopsNotConnected:${error.leg}"
        is GameError.UnknownBusRoute -> "unknownBusRoute:${error.route}"
        GameError.LineAlreadyAcquired -> "lineAlreadyAcquired"
        GameError.InvalidAcquisition -> "invalidAcquisition"
        GameError.InvalidCableway -> "invalidCableway"
        is GameError.UnknownCableway -> "unknownCableway:${error.cableway}"
        GameError.InvalidFerryRoute -> "invalidFerryRoute"
        is GameError.PierNotBesideWater -> "pierNotBesideWater:${error.row}:${error.column}"
        is GameError.UnknownFerryRoute -> "unknownFerryRoute:${error.route}"
        else -> "other:$error"
    }

    private fun capitalSummary(accounts: CompanyAccounts): String =
        accounts.capitalDays.joinToString(",") { "${it.day}:${it.capitalSpending.amount}" }

    private fun ledgerSummary(accounts: CompanyAccounts): String =
        accounts.entries.joinToString(";") { e ->
            val lines = e.breakdown.joinToString(",") { "${it.item.rawValue}=${it.amount.amount}" }
            "${e.kind.rawValue}@${e.time.seconds}=${e.amount.amount}[$lines]"
        }

    private fun makeEconomy(balance: Money, unlimited: Boolean): GameEconomy = GameEconomy(
        balance = balance,
        costs = WorldRuleConstructionCosts(track = Money.ZERO, station = Money.ZERO, train = Money.ZERO),
        unlimitedFunds = unlimited,
    )

    private fun computeStationDemands(
        bounds: CatalogWorldBounds,
        land: CityLand,
        landDemand: Boolean,
        accountsMode: EconomyMode,
        stations: List<BusRouteEngine.StationSnapshot>,
        feederShares: Map<Long, LandDemShare>,
    ): List<BusRouteEngine.PassengerDemandSnapshot> {
        val demWorld = LandDemWorld(
            bounds = bounds,
            land = land,
            stations = stations.map { LandDemStation(id = it.id, point = it.location, isClosed = it.isClosed) },
            landDemand = landDemand,
            isManaged = accountsMode == EconomyMode.MANAGEMENT,
        )
        val refreshed = LandDemandEngine.refresh(demWorld) { LandDemFeeders(shares = feederShares) }.world
        val byStation = refreshed.passengers.associate { it.station to it.demand?.dailyTrips }
        return stations.map { st ->
            BusRouteEngine.PassengerDemandSnapshot(
                station = st.id,
                dailyTrips = byStation[st.id] ?: 500L,
            )
        }
    }

    // region 1. Swift source SHA-256 locks, constants, enums and static guards

    @Test
    fun swiftSourcesAreLockedToPortedRevision() {
        val locks = mapOf(
            "AirRoute.swift" to "0a037237a3289b38cfee7a689b227cb2d8c7a49e0c44ce77926901d06c88b4b3",
            "BusRoute.swift" to "ec9105cc2ccb7331a3860b6fd5dbebdd296b81c954adefe0a8b6653edb86f614",
            "Cableway.swift" to "4e0b51c4c769c9541373049fe0490da1b43429381ccf81e7b51e301a1018fdc5",
            "Ferry.swift" to "cd422e70ee7fd9f4dbe33193ef35a87786478104e8477a7502ff3ebdf540f424",
            "FareClassDemand.swift" to "a0346b59d8d0124a37368bf1c1e3203869eb1c1defb19c93f12a04c443b6763a",
        )
        for ((file, expected) in locks) {
            assertEquals(
                "$file changed: update the Android port first, then refresh this lock",
                expected,
                sha256(bare(swift(file))),
            )
        }
    }

    @Test
    fun constantsAndEnumsMatchSwiftSources() {
        val air = swift("AirRoute.swift")
        assertTrue(air.contains("maximumRoutes = 32"))
        assertTrue(air.contains("maximumMetres: Int64 = 5_000_000"))
        assertTrue(air.contains("maximumDepartures: Int64 = 200"))
        assertTrue(air.contains("maximumAircraft = 60"))
        assertTrue(air.contains("turnaroundMinutes: Int64 = 45"))
        assertTrue(air.contains("groundMinutes: Int64 = 30"))
        assertTrue(air.contains("baseFare = Money(120_000)"))
        assertTrue(air.contains("fareCentsPerKilometre: Int64 = 600"))
        assertTrue(air.contains("valueDaysOfFare: Int64 = 65"))
        assertTrue(air.contains("keptDays = 30"))
        assertEquals(32, AirRouteEngine.MAXIMUM_ROUTES)
        assertEquals(5_000_000L, AirRouteEngine.MAXIMUM_METRES)
        assertEquals(200L, AirRouteEngine.MAXIMUM_DEPARTURES)
        assertEquals(60, AirRouteEngine.MAXIMUM_AIRCRAFT)
        assertEquals(45L, AirRouteEngine.TURNAROUND_MINUTES)
        assertEquals(30L, AirRouteEngine.GROUND_MINUTES)
        assertEquals(Money(120_000L), AirRouteEngine.BASE_FARE)
        assertEquals(600L, AirRouteEngine.FARE_CENTS_PER_KILOMETRE)
        assertEquals(65L, AirRouteEngine.VALUE_DAYS_OF_FARE)
        assertEquals(30, AirRouteEngine.KEPT_DAYS)
        assertEquals(
            listOf("commuter", "regional", "narrowBody", "wideBody"),
            AirRouteEngine.AircraftSize.entries.map { it.rawValue },
        )
        assertEquals(
            listOf("reduced", "real", "extra"),
            AirRouteEngine.AirRouteFrequency.entries.map { it.rawValue },
        )

        val bus = swift("BusRoute.swift")
        assertTrue(bus.contains("longestHeadway: Int64 = 720"))
        assertTrue(bus.contains("maximumRuns = 480"))
        assertTrue(bus.contains("stopReach: Int64 = 400 * WorldCoordinate.unitsPerMetre"))
        assertTrue(bus.contains("metresPerHour: Int64 = 18_000"))
        assertTrue(bus.contains("layoverMinutes: Int64 = 10"))
        assertTrue(bus.contains("stopPrice = Money(3_000_000)"))
        assertTrue(bus.contains("busPrice = Money(15_000_000)"))
        assertTrue(bus.contains("fare = Money(1_500)"))
        assertTrue(bus.contains("costPerKilometre = Money(6_000)"))
        assertTrue(bus.contains("capacity: Int64 = 70"))
        assertTrue(bus.contains("maximumStops = 64"))
        assertTrue(bus.contains("maximumBuses = 99"))
        assertTrue(bus.contains("maximumLegMetres: Int64 = 200_000"))
        assertTrue(bus.contains("ruralDemandThreshold: Int64 = 300"))
        assertTrue(bus.contains("searchLimit = 65_536"))
        assertEquals(720L, BusRouteEngine.LONGEST_HEADWAY)
        assertEquals(480, BusRouteEngine.MAXIMUM_RUNS)
        assertEquals(25_600L, BusRouteEngine.STOP_REACH)
        assertEquals(18_000L, BusRouteEngine.METRES_PER_HOUR)
        assertEquals(10L, BusRouteEngine.LAYOVER_MINUTES)
        assertEquals(Money(3_000_000L), BusRouteEngine.STOP_PRICE)
        assertEquals(Money(15_000_000L), BusRouteEngine.BUS_PRICE)
        assertEquals(Money(1_500L), BusRouteEngine.FARE)
        assertEquals(Money(6_000L), BusRouteEngine.COST_PER_KILOMETRE)
        assertEquals(70L, BusRouteEngine.CAPACITY)
        assertEquals(64, BusRouteEngine.MAXIMUM_STOPS)
        assertEquals(99, BusRouteEngine.MAXIMUM_BUSES)
        assertEquals(200_000L, BusRouteEngine.MAXIMUM_LEG_METRES)
        assertEquals(300L, BusRouteEngine.RURAL_DEMAND_THRESHOLD)
        assertEquals(65_536, BusRouteEngine.SEARCH_LIMIT)
        assertEquals(
            listOf("minibus", "standard", "electric", "articulated", "coach"),
            BusRouteEngine.BusVehicleKind.entries.map { it.rawValue },
        )

        val cw = swift("Cableway.swift")
        assertTrue(cw.contains("maximumStops = 8"))
        assertTrue(cw.contains("namedTransferReach: Int64 = 500 * WorldCoordinate.unitsPerMetre"))
        assertTrue(cw.contains("maximumLegMetres: Int64 = 5_000"))
        assertTrue(cw.contains("metresPerSecond: Int64 = 5"))
        assertTrue(cw.contains("stopPassSeconds: Int64 = 60"))
        assertTrue(cw.contains("cabinIntervalSeconds: Int64 = 12"))
        assertTrue(cw.contains("cabinSeats: Int64 = 8"))
        assertTrue(cw.contains("waitMinutes: Int64 = 1"))
        assertTrue(cw.contains("fare = Money(18_000)"))
        assertTrue(cw.contains("stationPrice = Money(60_000_000)"))
        assertTrue(cw.contains("angleStationPrice = Money(20_000_000)"))
        assertTrue(cw.contains("pricePerMetre = Money(150_000)"))
        assertTrue(cw.contains("dailyCostPerMetre = Money(500)"))
        assertTrue(cw.contains("sightseerReach: Int64 = 2_000 * WorldCoordinate.unitsPerMetre"))
        assertTrue(cw.contains("sightseerShare: Int64 = 100"))
        assertTrue(cw.contains("sightseerFullMetres: Int64 = 1_500"))
        assertEquals(8, CablewayEngine.MAXIMUM_STOPS)
        assertEquals(32_000L, CablewayEngine.NAMED_TRANSFER_REACH)
        assertEquals(5_000L, CablewayEngine.MAXIMUM_LEG_METRES)
        assertEquals(5L, CablewayEngine.METRES_PER_SECOND)
        assertEquals(60L, CablewayEngine.STOP_PASS_SECONDS)
        assertEquals(12L, CablewayEngine.CABIN_INTERVAL_SECONDS)
        assertEquals(8L, CablewayEngine.CABIN_SEATS)
        assertEquals(1L, CablewayEngine.WAIT_MINUTES)
        assertEquals(Money(18_000L), CablewayEngine.FARE)
        assertEquals(Money(60_000_000L), CablewayEngine.STATION_PRICE)
        assertEquals(Money(20_000_000L), CablewayEngine.ANGLE_STATION_PRICE)
        assertEquals(Money(150_000L), CablewayEngine.PRICE_PER_METRE)
        assertEquals(Money(500L), CablewayEngine.DAILY_COST_PER_METRE)
        assertEquals(128_000L, CablewayEngine.SIGHTSEER_REACH)
        assertEquals(100L, CablewayEngine.SIGHTSEER_SHARE)
        assertEquals(1_500L, CablewayEngine.SIGHTSEER_FULL_METRES)
        assertEquals(2_400L, CablewayEngine.HOURLY_CAPACITY)
        assertEquals(listOf("aerial", "funicular"), CablewayEngine.Kind.entries.map { it.rawValue })

        val ferry = swift("Ferry.swift")
        assertTrue(ferry.contains("maximumPiers = 8"))
        assertTrue(ferry.contains("maximumBoats = 20"))
        assertTrue(ferry.contains("maximumLegMetres: Int64 = 30_000"))
        assertTrue(ferry.contains("metresPerHour: Int64 = 12_000"))
        assertTrue(ferry.contains("dockMinutes: Int64 = 2"))
        assertTrue(ferry.contains("pierPrice = Money(30_000_000)"))
        assertTrue(ferry.contains("boatPrice = Money(100_000_000)"))
        assertTrue(ferry.contains("fare = Money(4_000)"))
        assertTrue(ferry.contains("costPerKilometre = Money(30_000)"))
        assertTrue(ferry.contains("capacity: Int64 = 99"))
        assertTrue(ferry.contains("firstDeparture: Int64 = 7 * 60"))
        assertEquals(8, FerryEngine.MAXIMUM_PIERS)
        assertEquals(20, FerryEngine.MAXIMUM_BOATS)
        assertEquals(30_000L, FerryEngine.MAXIMUM_LEG_METRES)
        assertEquals(12_000L, FerryEngine.METRES_PER_HOUR)
        assertEquals(2L, FerryEngine.DOCK_MINUTES)
        assertEquals(Money(30_000_000L), FerryEngine.PIER_PRICE)
        assertEquals(Money(100_000_000L), FerryEngine.BOAT_PRICE)
        assertEquals(Money(4_000L), FerryEngine.FARE)
        assertEquals(Money(30_000L), FerryEngine.COST_PER_KILOMETRE)
        assertEquals(99L, FerryEngine.CAPACITY)
        assertEquals(420L, FerryEngine.FIRST_DEPARTURE)
        assertEquals(1_000L, FareClassDemandEngine.STANDARD_FARE_CLASS)
    }

    @Test
    fun newEnginesAreDeterministicPureIntegerAndSingleTopLevelObject() {
        val files = listOf(
            "AirRouteEngine.kt" to "AirRouteEngine",
            "BusRouteEngine.kt" to "BusRouteEngine",
            "CablewayEngine.kt" to "CablewayEngine",
            "FerryEngine.kt" to "FerryEngine",
            "FareClassDemandEngine.kt" to "FareClassDemandEngine",
        )
        val forbidden = listOf(
            "BreakIterator",
            "java.time",
            "Locale",
            "Double",
            "Float",
            "Random",
            "currentTimeMillis",
            "nanoTime",
            ".removeFirst(",
            ".removeLast(",
        )
        val topLevelDecl = Regex("""^(?:(?:public|internal|private|sealed|data|enum|value)\s+)*(?:class|interface|object|typealias|fun|val|var)\s+(\w+)""")
        for ((file, expectedObject) in files) {
            val src = StringsAndWiringTestSources.source(file)
            for (token in forbidden) {
                assertFalse("$file must not reference $token", src.contains(token))
            }
            val topLevels = src.lines().mapNotNull { topLevelDecl.find(it)?.groupValues?.get(1) }
            assertEquals("$file must declare only one top-level object", listOf(expectedObject), topLevels)
        }
    }

    // endregion

    // region 2. Hand-worked regressions and edge cases

    @Test
    fun airRouteHandWorkedOfferBuyRunwayAndOldSaveScale() {
        val tpe = AirportEngine.Airport(
            id = 1L,
            name = "機場",
            englishName = "Airport",
            point = CatalogPlanPoint(31_000L, 26_768L),
            dailyPassengers = 16_000L,
            dailyFlights = 150L,
            firstHour = 0L,
            lastHour = 24L,
            destinations = listOf(
                AirportEngine.Destination("香港", "Hong Kong", isDomestic = false, yearlyPassengers = 3_000_000L, yearlyFlights = 21_900L),
                AirportEngine.Destination("離島", "Island", isDomestic = true, yearlyPassengers = 1_000_000L, yearlyFlights = 7_300L),
            ),
            longestRunwayMetres = 2_400L,
        )
        val island = AirportEngine.Airport(
            id = 2L,
            name = "離島",
            englishName = "Island",
            point = CatalogPlanPoint(95_000L, 26_768L),
            dailyPassengers = 3_000L,
            dailyFlights = 40L,
            firstHour = 7L,
            lastHour = 21L,
            destinations = listOf(
                AirportEngine.Destination("機場", "Airport", isDomestic = true, yearlyPassengers = 1_000_000L, yearlyFlights = 7_300L),
            ),
            longestRunwayMetres = 1_123L,
        )
        val world = AirRouteEngine.World(
            bounds = CatalogWorldBounds(131_072L, 65_536L),
            airports = listOf(tpe, island),
            economy = makeEconomy(Money(1_000_000_000_000L), unlimited = false),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
        )
        val offer = AirRouteEngine.airRouteOffer(
            world, airport = 1L, destination = "香港", metres = 810_000L, size = AirRouteEngine.AircraftSize.NARROW_BODY,
        ).done()
        assertEquals(30L, offer.route.realDepartures)
        assertEquals(89L, offer.route.flightMinutes)
        assertEquals(6L, offer.route.aircraft)
        assertEquals(Money(36_000_000_000L), offer.aircraftPrice)
        assertEquals(8_219L, offer.dailyPassengers)
        assertEquals(Money(323_746_410_000L), offer.value)
        assertEquals(Money(359_746_410_000L), offer.price)
        assertEquals(Money(606_000L), offer.route.fare)
        assertEquals(11_160L, offer.route.dailySeats)

        // Runway tie-break picks shorter end (island 1,123 m < tpe 2,400 m)
        val shortErr = AirRouteEngine.airRouteOffer(
            world, airport = 1L, destination = "離島", farAirport = 2L, size = AirRouteEngine.AircraftSize.WIDE_BODY,
        ).error()
        assertEquals(GameError.RunwayTooShort(airport = 2L, size = ApronAircraftSize.WIDE_BODY), shortErr)

        // idsExhausted checked first
        assertEquals(
            GameError.IdsExhausted,
            AirRouteEngine.airRouteOffer(world.copy(nextAirRouteID = Long.MAX_VALUE), 99L, "X", size = AirRouteEngine.AircraftSize.COMMUTER).error(),
        )

        // Old save decoding scale = 3
        val bought = AirRouteEngine.buyAirRoute(
            world, airport = 1L, destination = "香港", metres = 810_000L, size = AirRouteEngine.AircraftSize.NARROW_BODY,
        ).done()
        val encoded = MultiRegionJson.encode(bought.route)
        val scaled = AirRouteEngine.AirRoute.fromJson(encoded, scale = 3L)
        assertEquals(Money(bought.route.value.amount * 3L), scaled.value)
        assertNull(AirRouteEngine.airRoutesProblem(bought.world))

        // setAirRouteSize checks runwayTooShort BEFORE invalidAirRoute (aircraft cap)
        val maxed = bought.world.copy(
            airRoutes = listOf(bought.route.copy(realDepartures = 200L, metres = 5_000_000L)),
        )
        assertEquals(
            GameError.RunwayTooShort(airport = 1L, size = ApronAircraftSize.WIDE_BODY),
            AirRouteEngine.setAirRouteSize(maxed, bought.route.id, AirRouteEngine.AircraftSize.WIDE_BODY).error(),
        )
    }

    @Test
    fun busRouteHandWorkedHeadwaySubsidySatisfactionAndErrorOrder() {
        val stop = LandBlockPosition(8L, 26L)
        var route = BusRouteEngine.BusRoute(
            id = 1L, station = 1L, stops = listOf(stop), legMetres = listOf(1_344L),
            service = BusRouteEngine.BusService.Every(10L), buses = 2L,
        )
        assertEquals(19L, route.roundTripMinutes)
        assertEquals(10L, route.headway)
        route = route.copy(buses = 1L)
        assertEquals(19L, route.headway)
        route = route.copy(buses = 0L)
        assertNull(route.headway)
        route = route.copy(buses = 3L, service = BusRouteEngine.BusService.Runs(listOf(360L, 380L, 425L)))
        assertEquals(33L, route.headway)
        assertEquals(4L, route.rideMinutes(fromStop = 0))
        assertEquals(7L, BusRouteEngine.walkMinutes(25_600L))

        // Electric vs standard fuel sensitivity + subsidy caps
        val elec = route.copy(
            service = BusRouteEngine.BusService.Every(15L),
            vehicle = BusRouteEngine.BusVehicleKind.ELECTRIC,
            feederTrips = 100L,
        )
        assertEquals(
            Money((elec.dailyCost.amount * 1_030L + 500L) / 1_000L),
            elec.adjustedDailyCost(fuelIndex = 1_200L, roadCongestionBump = 0L),
        )
        // Rural feeder (70%) + electric (+10%) = 80% cap, or 90% cap with carFree extraCoveragePercent
        assertEquals(Money(80_000L), elec.dailySubsidy(fares = Money.ZERO, cost = Money(100_000L)))
        assertEquals(Money(90_000L), elec.dailySubsidy(fares = Money.ZERO, cost = Money(100_000L), extraCoveragePercent = 25L))

        // Probe 1 regression: createBusRoute checks buses/service validity BEFORE allocateID (idsExhausted)
        val w = BusRouteEngine.World(
            bounds = CatalogWorldBounds(48L * CityLand.CELL_LENGTH, 16L * CityLand.CELL_LENGTH),
            roads = RoadGrid(cells = setOf(LandBlockPosition(0L, 0L), LandBlockPosition(0L, 1L))),
            nextBusRouteID = Long.MAX_VALUE,
        )
        assertEquals(
            GameError.InvalidBusRoute,
            BusRouteEngine.createBusRoute(
                w,
                station = null,
                stops = listOf(LandBlockPosition(0L, 0L), LandBlockPosition(0L, 1L)),
                service = BusRouteEngine.BusService.Every(10L),
                buses = -1L,
            ).error(),
        )

        // BusService JSON refuses multiple keys or zero keys
        assertThrows(MultiRegionDecodingException::class.java) {
            BusRouteEngine.BusService.fromJson("""{"every":10,"runs":[60]}""")
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            BusRouteEngine.BusService.fromJson("""{}""")
        }
    }

    @Test
    fun cablewayHandWorkedMaokongFunicularAndCrossModeFeederRides() {
        val stops = (0 until 6).map { CablewayEngine.CablewayStop(LandBlockPosition(0L, it.toLong()), boards = it % 2 == 0 || it == 5) }
        val maokong = CablewayEngine.Cableway(id = 1L, stops = stops, legMetres = listOf(700L, 700L, 900L, 900L, 833L))
        assertEquals(4_033L, maokong.metres)
        assertEquals(1_047L, maokong.rideSeconds(0, 5))
        assertEquals(17L, maokong.rideMinutes(0, 5))
        assertEquals(57_600L, CablewayEngine.dailyCapacity(1L))
        assertEquals(62_400L, CablewayEngine.dailyCapacity(5L))
        assertEquals(Money(4L * 60_000_000L + 2L * 20_000_000L + 4_033L * 150_000L), CablewayEngine.price(stops, 4_033L))

        // Funicular (Peak Tram): 15.5 h * 1575 = 24,412.5 -> truncated to 24,412 * 2 = 48,824
        val peakTram = CablewayEngine.Cableway(
            id = 2L,
            kind = CablewayEngine.Kind.FUNICULAR,
            stops = listOf(CablewayEngine.CablewayStop(LandBlockPosition(0L, 0L)), CablewayEngine.CablewayStop(LandBlockPosition(0L, 1L))),
            legMetres = listOf(1_365L),
        )
        assertEquals(48_824L, peakTram.dailyCapacity(0L))
        assertFalse(CablewayEngine.Kind.FUNICULAR.restsOnMonday)
        assertFalse(CablewayEngine.Kind.FUNICULAR.stopsInThunderstorms)

        // countFeederRides updates all three modes in management mode and no-ops in free mode
        val bus = BusRouteEngine.BusRoute(
            id = 3L, station = 1L, stops = listOf(LandBlockPosition(0L, 0L)), legMetres = listOf(500L),
            service = BusRouteEngine.BusService.Every(10L), buses = 1L,
        )
        val ferry = FerryEngine.FerryRoute(
            id = 4L, piers = listOf(LandBlockPosition(0L, 0L), LandBlockPosition(0L, 2L)), legMetres = listOf(1_000L),
            service = BusRouteEngine.BusService.Every(15L), boats = 1L,
        )
        val rides = mapOf(
            CablewayEngine.Feeder.Cableway(1L) to 120L,
            CablewayEngine.Feeder.Bus(3L) to 85L,
            CablewayEngine.Feeder.Ferry(4L) to 60L,
        )
        val managed = CablewayEngine.countFeederRides(EconomyMode.MANAGEMENT, listOf(maokong), listOf(bus), listOf(ferry), rides)
        assertEquals(120L, managed.cableways[0].ridersToday)
        assertEquals(85L, managed.busRoutes[0].ridersToday)
        assertEquals(60L, managed.ferryRoutes[0].ridersToday)
        val free = CablewayEngine.countFeederRides(EconomyMode.FREE, listOf(maokong), listOf(bus), listOf(ferry), rides)
        assertEquals(0L, free.cableways[0].ridersToday)
        assertEquals(0L, free.busRoutes[0].ridersToday)
        assertEquals(0L, free.ferryRoutes[0].ridersToday)
    }

    @Test
    fun ferryHandWorkedTamsuiBaliScheduleHeadwayAndPierRules() {
        val piers = listOf(LandBlockPosition(6L, 6L), LandBlockPosition(6L, 26L))
        var tamsui = FerryEngine.FerryRoute(
            id = 1L, piers = piers, legMetres = listOf(1_400L),
            service = BusRouteEngine.BusService.Every(15L), boats = 1L,
        )
        assertEquals(7L, tamsui.rideMinutes(0, 1))
        assertEquals(18L, tamsui.roundTripMinutes)
        assertEquals(18L, tamsui.headway)
        assertEquals(40L, tamsui.dailyDepartures(1L))
        tamsui = tamsui.copy(boats = 2L)
        assertEquals(15L, tamsui.headway)
        assertEquals(48L, tamsui.dailyDepartures(1L))
        assertEquals(52L, tamsui.dailyDepartures(5L))
        assertEquals(48L * 2L * 99L, tamsui.dailyCapacity(1L))
        assertEquals(Money(48L * 2_800L * 30L), tamsui.dailyCost(1L))

        // Distinct from BusRoute: FerryRoute.headway applies minutesApart BEFORE max(_, fewest)
        val schedFerry = FerryEngine.FerryRoute(
            id = 2L, piers = piers, legMetres = listOf(1_400L),
            service = BusRouteEngine.BusService.Schedule(peak = 5L, offPeak = 20L, low = null), boats = 2L,
        )
        // roundTrip=18, boats=2 -> fewest=9; service.minutesApart=(5+20+1)/2=13; max(13,9)=13
        assertEquals(13L, schedFerry.headway)

        // Diagonal-only water does not qualify as a pier cell
        val w = FerryEngine.World(
            bounds = CatalogWorldBounds(16L * CityLand.CELL_LENGTH, 16L * CityLand.CELL_LENGTH),
            terrain = TerrainEngine.create(water = listOf(LandBlockPosition(5L, 5L))),
        )
        assertTrue(FerryEngine.isPierCell(w, 5L, 4L))
        assertTrue(FerryEngine.isPierCell(w, 4L, 5L))
        assertFalse(FerryEngine.isPierCell(w, 5L, 5L))
        assertFalse(FerryEngine.isPierCell(w, 4L, 4L))
    }

    @Test
    fun fareClassDemandReferencePointsAndWorldKeeps() {
        assertEquals(1_000L, FareClassDemandEngine.fareClassKeep(1_000L))
        assertEquals(921L, FareClassDemandEngine.fareClassKeep(1_200L))
        assertEquals(725L, FareClassDemandEngine.fareClassKeep(1_550L))
        assertEquals(587L, FareClassDemandEngine.fareClassKeep(1_800L))
        assertEquals(487L, FareClassDemandEngine.fareClassKeep(2_000L))
        assertEquals(288L, FareClassDemandEngine.fareClassKeep(2_500L))
        assertEquals(1_000L, FareClassDemandEngine.meanFareClass(emptyList()))
        assertEquals(1_275L, FareClassDemandEngine.meanFareClass(listOf(1_000L, 1_550L)))
        assertEquals(1_367L, FareClassDemandEngine.meanFareClass(listOf(1_000L, 1_550L, 1_550L)))

        val world = FareClassDemandEngine.World(
            accountsMode = EconomyMode.MANAGEMENT,
            lines = listOf(
                FareClassDemandEngine.LineSnapshot.of(1L, trains = listOf(1L), patternTrains = listOf(listOf(2L))),
                FareClassDemandEngine.LineSnapshot.of(2L, trains = listOf(3L)),
            ),
            trains = listOf(
                FareClassDemandEngine.TrainSnapshot(1L, 1_000L),
                FareClassDemandEngine.TrainSnapshot(2L, 2_000L),
                FareClassDemandEngine.TrainSnapshot(3L, 1_000L),
            ),
        )
        assertEquals(1_500L, FareClassDemandEngine.fareClass(world, 1L))
        assertEquals(1_000L, FareClassDemandEngine.fareClass(world, 99L))
        val keeps = FareClassDemandEngine.fareClassKeeps(world)
        assertEquals(mapOf(1L to 754L), keeps)
        assertEquals(75L, FareClassDemandEngine.fareClassKept(100L, 1L, keeps))
        assertEquals(100L, FareClassDemandEngine.fareClassKept(100L, 2L, keeps))
        assertEquals(0L, FareClassDemandEngine.fareClassKept(0L, 1L, keeps))
        assertEquals(emptyMap<Long, Long>(), FareClassDemandEngine.fareClassKeeps(world.copy(accountsMode = EconomyMode.FREE)))
    }

    @Test
    fun swiftEdgeCasesAndBugProbesArePreservedOneToOne() {
        val cell = CityLand.CELL_LENGTH
        val bounds = CatalogWorldBounds(48L * cell, 16L * cell)

        // Decision 2205: a 400 km bus route with 1 bus has 0 departures a day, so it claims no land; with 2 it has 1 and does
        val busWorld = BusRouteEngine.World(
            bounds = bounds,
            land = CityLand.of(listOf(LandBlockCell(8L, 24L, LandBlockUse.RESIDENTIAL, 1_000L, 0L))),
            landDemand = true,
            roads = RoadGrid(
                cells = setOf(LandBlockPosition(8L, 4L), LandBlockPosition(8L, 20L), LandBlockPosition(8L, 24L)),
                readBlocks = setOf(LandBlock(0L, 0L), LandBlock(0L, 1L)),
            ),
            stations = listOf(BusRouteEngine.StationSnapshot(1L, BusRouteEngine.middle(LandBlockPosition(8L, 4L)))),
            economy = makeEconomy(Money(1_000_000_000L), unlimited = false),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
        )
        val busCreated = BusRouteEngine.createBusRoute(
            busWorld,
            station = 1L,
            stops = listOf(LandBlockPosition(8L, 24L), LandBlockPosition(8L, 20L)),
            legMetres = listOf(200_000L, 200_000L),
            service = BusRouteEngine.BusService.Every(10L),
            buses = 1L,
        ).done()
        assertEquals(2_677L, busCreated.route.headway)
        assertEquals(0L, busCreated.route.dailyDepartures)
        assertEquals(0L, busCreated.route.dailyCapacity)
        assertEquals(0L, busCreated.route.feederTrips)
        val twoBuses = BusRouteEngine.setBusCount(busCreated.world, busCreated.route.id, 2L).done().world
        assertEquals(1L, BusRouteEngine.busRoute(twoBuses, busCreated.route.id)!!.dailyDepartures)
        assertEquals(200L, BusRouteEngine.busRoute(twoBuses, busCreated.route.id)!!.feederTrips)

        // Decision 2205: a 120 km ferry route with 1 boat has 0 departures on any day, so it claims no land; with 2 it has 1 and does
        val ferryWorld = FerryEngine.World(
            bounds = bounds,
            land = CityLand.of(listOf(LandBlockCell(6L, 24L, LandBlockUse.RESIDENTIAL, 1_000L, 0L))),
            landDemand = true,
            terrain = TerrainEngine.create(water = (0L until 48L).map { LandBlockPosition(5L, it) }),
            stations = listOf(BusRouteEngine.StationSnapshot(1L, BusRouteEngine.middle(LandBlockPosition(6L, 4L)))),
            economy = makeEconomy(Money(1_000_000_000L), unlimited = false),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
        )
        val piers = listOf(
            LandBlockPosition(6L, 4L),
            LandBlockPosition(6L, 10L),
            LandBlockPosition(6L, 16L),
            LandBlockPosition(6L, 20L),
            LandBlockPosition(6L, 24L),
        )
        val ferryCreated = FerryEngine.createFerryRoute(
            ferryWorld,
            piers = piers,
            legMetres = listOf(30_000L, 30_000L, 30_000L, 30_000L),
            service = BusRouteEngine.BusService.Every(15L),
            boats = 1L,
        ).done()
        assertEquals(1_216L, ferryCreated.route.headway)
        assertEquals(0L, ferryCreated.route.dailyDepartures(1L))
        assertEquals(0L, ferryCreated.route.dailyDepartures(5L))
        assertFalse(ferryCreated.route.sails)
        assertEquals(0L, ferryCreated.route.feederTrips)
        assertTrue(FerryEngine.refreshFerryFeeders(ferryCreated.world).takenCells.isEmpty())
        val twoBoats = FerryEngine.setFerryBoats(ferryCreated.world, ferryCreated.route.id, 2L).done().world
        assertTrue(FerryEngine.ferryRoute(twoBoats, ferryCreated.route.id)!!.sails)
        assertEquals(200L, FerryEngine.ferryRoute(twoBoats, ferryCreated.route.id)!!.feederTrips)

        // Probe 4: Cableway JSON accepts meetsNear outside namedTransferReach; cablewaysProblem returns null
        val cwJson = """{"id":1,"stops":[{"row":0,"column":0},{"row":0,"column":1}],"legMetres":[100],"meetsNear":{"x":500000,"y":500000}}"""
        val cw = CablewayEngine.Cableway.fromJson(cwJson)
        assertTrue(cw.isValid)
        assertNull(CablewayEngine.cablewaysProblem(CablewayEngine.World(bounds = bounds, cableways = listOf(cw), nextCablewayID = 2L)))

        // Probe 5: Two air routes with same (airport, farAirport) under different destination names are both allowed
        val airWorld = AirRouteEngine.World(
            bounds = bounds,
            airports = listOf(
                AirportEngine.Airport(
                    id = 1L, name = "A", englishName = "A", point = CatalogPlanPoint(10_000L, 10_000L),
                    dailyPassengers = 10_000L, dailyFlights = 100L,
                    destinations = listOf(
                        AirportEngine.Destination("D1", "D1", true, 100_000L, 730L),
                        AirportEngine.Destination("D2", "D2", true, 100_000L, 730L),
                    ),
                ),
                AirportEngine.Airport(
                    id = 2L, name = "B", englishName = "B", point = CatalogPlanPoint(90_000L, 10_000L),
                    dailyPassengers = 10_000L, dailyFlights = 100L,
                ),
            ),
            economy = makeEconomy(Money(1_000_000_000_000L), unlimited = false),
        )
        val b1 = AirRouteEngine.buyAirRoute(airWorld, 1L, "D1", farAirport = 2L, size = AirRouteEngine.AircraftSize.COMMUTER).done()
        val b2 = AirRouteEngine.buyAirRoute(b1.world, 1L, "D2", farAirport = 2L, size = AirRouteEngine.AircraftSize.COMMUTER).done()
        assertEquals(listOf(1L, 2L), b2.world.airRoutes.map { it.id })
        assertNull(AirRouteEngine.airRoutesProblem(b2.world))
    }

    @Test
    fun stopEditsRemovalsFeedersValidationMessagesAndOverflowTraps() {
        val cell = CityLand.CELL_LENGTH
        val bounds = CatalogWorldBounds(40L * cell, 16L * cell)
        val roads = RoadGrid(cells = (2L..20L).mapTo(HashSet()) { LandBlockPosition(4L, it) })
        val st1 = BusRouteEngine.StationSnapshot(1L, BusRouteEngine.middle(LandBlockPosition(4L, 2L)))
        val st2 = BusRouteEngine.StationSnapshot(2L, BusRouteEngine.middle(LandBlockPosition(4L, 35L)))
        val land = CityLand.of(listOf(LandBlockCell(4L, 16L, LandBlockUse.RESIDENTIAL, 400L, 0L)))
        var bw = BusRouteEngine.World(
            bounds = bounds, land = land, landDemand = true, roads = roads, stations = listOf(st1, st2),
            economy = makeEconomy(Money(500_000_000L), unlimited = false),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
        )
        val createdBus = BusRouteEngine.createBusRoute(
            bw, station = 1L, stops = listOf(LandBlockPosition(4L, 16L)),
            service = BusRouteEngine.BusService.Every(10L), buses = 2L,
        ).done()
        bw = createdBus.world
        assertEquals(1, BusRouteEngine.busFeeders(bw, 1L).size)
        // setBusRouteStops adds a stop and charges STOP_PRICE once
        val balBeforeStops = bw.economy.balance
        bw = BusRouteEngine.setBusRouteStops(bw, createdBus.route.id, listOf(LandBlockPosition(4L, 16L), LandBlockPosition(4L, 10L))).done().world
        assertEquals(balBeforeStops - BusRouteEngine.STOP_PRICE, bw.economy.balance)
        // recordBusAcquisition + removeBusRoute clears the acquisition too
        bw = BusRouteEngine.recordBusAcquisition(bw, createdBus.route.id, "Real 1", 10L).done()
        assertEquals(1, bw.acquisitions.size)
        bw = BusRouteEngine.removeBusRoute(bw, createdBus.route.id).done().world
        assertTrue(bw.busRoutes.isEmpty())
        assertTrue(bw.acquisitions.isEmpty())

        // removeCableway & cablewayFeeders
        var cw = CablewayEngine.World(
            bounds = bounds, land = land, landDemand = true, stations = listOf(st1, st2),
            economy = makeEconomy(Money(2_000_000_000L), unlimited = false),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
        )
        val createdCw = CablewayEngine.createCableway(
            cw,
            stops = listOf(CablewayEngine.CablewayStop(LandBlockPosition(4L, 3L)), CablewayEngine.CablewayStop(LandBlockPosition(4L, 16L))),
        ).done()
        cw = createdCw.world
        assertEquals(1, CablewayEngine.cablewayFeeders(cw, 1L).size)
        cw = CablewayEngine.removeCableway(cw, createdCw.cableway.id).done().world
        assertTrue(cw.cableways.isEmpty())
        assertEquals(GameError.UnknownCableway(99L), CablewayEngine.removeCableway(cw, 99L).error())

        // removeFerryRoute & ferryFeeders
        val water = (0L until 40L).map { LandBlockPosition(3L, it) }
        var fw = FerryEngine.World(
            bounds = bounds, land = land, landDemand = true, terrain = TerrainEngine.create(water = water), stations = listOf(st1, st2),
            economy = makeEconomy(Money(2_000_000_000L), unlimited = false),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
        )
        val createdFerry = FerryEngine.createFerryRoute(
            fw,
            piers = listOf(LandBlockPosition(4L, 3L), LandBlockPosition(4L, 16L)),
            service = BusRouteEngine.BusService.Every(15L),
            boats = 2L,
        ).done()
        fw = createdFerry.world
        assertEquals(1, FerryEngine.ferryFeeders(fw, 1L).size)
        fw = FerryEngine.removeFerryRoute(fw, createdFerry.route.id).done().world
        assertTrue(fw.ferryRoutes.isEmpty())
        assertEquals(GameError.UnknownFerryRoute(99L), FerryEngine.removeFerryRoute(fw, 99L).error())

        // Problem messages across all 4 route engines
        assertEquals("The next air route's number is 1 or more.", AirRouteEngine.airRoutesProblem(AirRouteEngine.World(nextAirRouteID = 0L)))
        assertEquals("The next bus route's number is 1 or more.", BusRouteEngine.busRoutesProblem(BusRouteEngine.World(nextBusRouteID = 0L)))
        assertEquals(
            "Bus routes run only on a world's roads.",
            BusRouteEngine.busRoutesProblem(
                BusRouteEngine.World(
                    bounds = bounds,
                    roads = null,
                    busRoutes = listOf(createdBus.route),
                    nextBusRouteID = 2L,
                ),
            ),
        )
        assertEquals("The next cableway's number is 1 or more.", CablewayEngine.cablewaysProblem(CablewayEngine.World(nextCablewayID = 0L)))
        assertEquals("The next ferry route's number is 1 or more.", FerryEngine.ferryRoutesProblem(FerryEngine.World(nextFerryRouteID = 0L)))

        // JSON decoding corruptions and old-save scale = 3
        assertThrows(MultiRegionDecodingException::class.java) {
            BusRouteEngine.BusRoute.fromJson("""{"id":1,"stops":[{"row":0,"column":0}],"legMetres":[],"service":{"every":10},"buses":1}""")
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            CablewayEngine.Cableway.fromJson("""{"id":1,"stops":[{"row":0,"column":0,"angle":true},{"row":0,"column":1}],"legMetres":[100]}""")
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            FerryEngine.FerryRoute.fromJson("""{"id":1,"piers":[{"row":0,"column":0},{"row":0,"column":0}],"legMetres":[100],"service":{"every":15},"boats":1}""")
        }
        val busWithDay = createdBus.route.copy(days = listOf(BusRouteEngine.BusDay(1L, 10L, Money(15_000L), Money(50_000L), Money(10_000L), 80L)))
        val scaledBus = BusRouteEngine.BusRoute.fromJson(MultiRegionJson.encode(busWithDay), scale = 3L)
        assertEquals(Money(45_000L), scaledBus.days[0].fares)
        assertEquals(Money(30_000L), scaledBus.days[0].subsidy)
        val cwWithDay = createdCw.cableway.copy(days = listOf(CablewayEngine.CablewayDay(1L, 10L, Money(180_000L), Money(50_000L), false)))
        val scaledCw = CablewayEngine.Cableway.fromJson(MultiRegionJson.encode(cwWithDay), scale = 3L)
        assertEquals(Money(540_000L), scaledCw.days[0].fares)
        val ferryWithDay = createdFerry.route.copy(days = listOf(FerryEngine.FerryDay(1L, 10L, Money(40_000L), Money(20_000L), false)))
        val scaledFerry = FerryEngine.FerryRoute.fromJson(MultiRegionJson.encode(ferryWithDay), scale = 3L)
        assertEquals(Money(120_000L), scaledFerry.days[0].fares)

        // Arithmetic overflow traps match Swift
        assertThrows(ArithmeticException::class.java) { AirRouteEngine.fare(Long.MAX_VALUE) }
        assertThrows(ArithmeticException::class.java) { FareClassDemandEngine.meanFareClass(listOf(Long.MAX_VALUE, Long.MAX_VALUE)) }
        assertThrows(ArithmeticException::class.java) { BusRouteEngine.walkMinutes(Long.MAX_VALUE) }
        assertThrows(ArithmeticException::class.java) { CablewayEngine.price(emptyList(), Long.MAX_VALUE) }
        assertThrows(ArithmeticException::class.java) { FerryEngine.price(1, Long.MAX_VALUE) }
        assertNotNull(BusRouteEngine.BusService.Schedule(10L, 20L, null).toJson())
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps (unmodified Sources/GameCore/)

    @Test
    fun airRouteGoldenSweepMatchesSwift644() {
        val out = ArrayList<String>(4_000)
        val rng = SweepRng(0x2163_0001L)

        val sizes = AirRouteEngine.AircraftSize.entries
        val freqs = AirRouteEngine.AirRouteFrequency.entries
        val metreSamples = listOf(1L, 100L, 499L, 500L, 999L, 1_000L, 140_000L, 810_000L, 3_200_000L, 5_000_000L)
        val realSamples = listOf(1L, 2L, 3L, 10L, 30L, 199L, 200L)
        val minuteSamples = listOf(60L, 480L, 720L, 1_080L, 1_440L)

        for (s in sizes) {
            out += "SIZE:${s.rawValue}:${s.seats}:${s.kilometresPerHour}:${s.price.amount}:${s.dailyUpkeep.amount}:${s.costPerKilometre.amount}:${s.minimumRunwayMetres}:${s.landingFee.amount}"
        }
        for (m in metreSamples) {
            out += "FARE:$m=${AirRouteEngine.fare(m).amount}"
        }
        for (s in sizes) {
            for (f in freqs) {
                for (m in metreSamples) {
                    for (r in realSamples) {
                        val dep = f.departures(r)
                        val fm = AirRouteEngine.flightMinutes(m, s)
                        val rt = AirRouteEngine.AirRoute(
                            id = 1L, airport = 1L, destination = "D", farAirport = null,
                            metres = m, realDepartures = r, frequency = f, size = s, aircraft = 1L, day = 0L, value = Money.ZERO,
                        )
                        val needs = minuteSamples.joinToString(",") { "${AirRouteEngine.aircraftNeeded(dep, m, s, it)}" }
                        out += "FORM:${s.rawValue}:${f.rawValue}:$m:$r=$dep:${f.passengerShare}:$fm:${rt.dailySeats}:${rt.flightCost.amount}:[$needs]"
                    }
                }
            }
        }

        val bounds = CatalogWorldBounds(262_144L, 131_072L)
        val runwayPool: List<Long?> = listOf(null, 992L, 1_199L, 1_200L, 1_799L, 1_800L, 2_499L, 2_500L, 3_600L)
        val emptyNet = AirportEngine.RiderNetwork(
            candidates = emptyList(),
            servingStation = { null },
            dailyTrips = { null },
            reaches = { _, _ -> false },
        )
        for (wIdx in 0 until 180) {
            val bal = if (rng.oneIn(5)) Money(rng.range(0L, 50_000_000_000L)) else Money(2_000_000_000_000L)
            val unlimited = rng.oneIn(10)
            val nowDay = rng.range(0L, 200L)
            val mode = if (rng.oneIn(8)) EconomyMode.FREE else EconomyMode.MANAGEMENT
            val mods = WorldRuleModifiers(
                noCosts = rng.oneIn(10),
                revenueMultiplierPermille = rng.pick(listOf(250L, 750L, 1_000L, 1_500L, 3_000L)),
                constructionCostMultiplierPermille = rng.pick(listOf(0L, 500L, 1_000L, 1_750L, 3_000L)),
            )
            val disruptions = if (!rng.oneIn(4)) {
                HolidayDisruptions.create(
                    level = if (rng.oneIn(2)) HolidayDisruptionLevel.STANDARD else HolidayDisruptionLevel.LIGHT,
                    country = "TW",
                    seed = rng.next().toUInt(),
                )
            } else {
                null
            }
            val h1a = rng.range(0L, 8L)
            val h1b = rng.range(16L, 24L)
            val h2a = rng.range(5L, 9L)
            val h2b = rng.range(18L, 23L)
            val r1 = rng.pick(runwayPool)
            val r2 = rng.pick(runwayPool)
            val dests1 = listOf(
                AirportEngine.Destination("香港", "Hong Kong", false, rng.range(100_000L, 4_000_000L), rng.range(365L, 25_000L)),
                AirportEngine.Destination("離島", "Island", true, rng.range(50_000L, 1_200_000L), rng.range(365L, 10_000L)),
                AirportEngine.Destination("", "", false, 500_000L, 2_000L),
            )
            val dests2 = listOf(
                AirportEngine.Destination("本島", "Main", true, rng.range(50_000L, 1_200_000L), rng.range(365L, 10_000L)),
            )
            val airports = AirportEngine.setAirports(
                AirportEngine.World(bounds = bounds, disruptions = disruptions),
                listOf(
                    AirportEngine.Airport(1L, "甲", "A", CatalogPlanPoint(32_000L, 64_000L), 16_000L, 160L, h1a, h1b, dests1, r1),
                    AirportEngine.Airport(2L, "乙", "B", CatalogPlanPoint(220_000L, 64_000L), 4_000L, 50L, h2a, h2b, dests2, r2),
                ),
            ).world.airports
            var world = AirRouteEngine.World(
                bounds = bounds,
                now = GameTime(nowDay * 86_400L),
                airports = airports,
                economy = makeEconomy(bal, unlimited),
                accounts = CompanyAccounts(mode = mode),
                ruleModifiers = mods,
                disruptions = disruptions,
            )

            for (op in 0 until 6) {
                val fromId = if (rng.oneIn(10)) 9L else if (rng.oneIn(3)) 2L else 1L
                val destName: String
                val farId: Long?
                val givenM: Long?
                if (fromId == 2L) {
                    destName = "本島"
                    farId = if (rng.oneIn(4)) null else 1L
                    givenM = if (rng.oneIn(3)) null else rng.range(0L, 6_000_000L)
                } else {
                    when (rng.below(4)) {
                        0 -> {
                            destName = "香港"
                            farId = null
                            givenM = if (rng.oneIn(6)) null else rng.pick(listOf(0L, 1L, 810_000L, 5_000_000L, 5_000_001L))
                        }
                        1 -> {
                            destName = "離島"
                            farId = if (rng.oneIn(6)) 1L else 2L
                            givenM = if (rng.oneIn(2)) null else rng.range(1L, 500_000L)
                        }
                        2 -> {
                            destName = ""
                            farId = null
                            givenM = 100_000L
                        }
                        else -> {
                            destName = "不存在"
                            farId = null
                            givenM = 100_000L
                        }
                    }
                }
                val sz = rng.pick(sizes)
                val fr = rng.pick(freqs)
                when (val offered = AirRouteEngine.airRouteOffer(world, fromId, destName, farId, givenM, sz, fr)) {
                    is GameErrorOutcome.Done -> {
                        val o = offered.value
                        out += "W${wIdx}O${op}OFFER:${o.route.id}:${o.route.metres}:${o.route.realDepartures}:${o.route.aircraft}:${o.aircraftPrice.amount}:${o.value.amount}:${o.price.amount}:${o.dailyPassengers}"
                    }
                    is GameErrorOutcome.Refused -> out += "W${wIdx}O${op}OFFER_ERR:${errTag(offered.error)}"
                }
                when (val bought = AirRouteEngine.buyAirRoute(world, fromId, destName, farId, givenM, sz, fr)) {
                    is GameErrorOutcome.Done -> {
                        world = bought.value.world
                        val rt = bought.value.route
                        val mins = AirRouteEngine.airRouteDepartureMinutes(world, rt.id).joinToString(",")
                        val shortR = AirRouteEngine.airRouteShortRunway(world, rt, AirRouteEngine.AircraftSize.WIDE_BODY)?.toString() ?: "nil"
                        out += "W${wIdx}O${op}BUY:${rt.id}:bal=${world.economy.balance.amount}:cap=${capitalSummary(world.accounts)}:mins=[$mins]:wideShort=$shortR"
                    }
                    is GameErrorOutcome.Refused -> out += "W${wIdx}O${op}BUY_ERR:${errTag(bought.error)}"
                }
            }

            for (route in world.airRoutes.toList()) {
                val newFreq = rng.pick(freqs)
                when (val res = AirRouteEngine.setAirRouteFrequency(world, route.id, newFreq)) {
                    is GameErrorOutcome.Done -> {
                        world = res.value
                        val cur = AirRouteEngine.airRoute(world, route.id)!!
                        out += "W${wIdx}FREQ:${route.id}->${newFreq.rawValue}:ac=${cur.aircraft}:bal=${world.economy.balance.amount}"
                    }
                    is GameErrorOutcome.Refused -> out += "W${wIdx}FREQ_ERR:${route.id}:${errTag(res.error)}"
                }
                val newSize = rng.pick(sizes)
                when (val res = AirRouteEngine.setAirRouteSize(world, route.id, newSize)) {
                    is GameErrorOutcome.Done -> {
                        world = res.value
                        val cur = AirRouteEngine.airRoute(world, route.id)!!
                        out += "W${wIdx}SIZE:${route.id}->${newSize.rawValue}:ac=${cur.aircraft}:bal=${world.economy.balance.amount}"
                    }
                    is GameErrorOutcome.Refused -> out += "W${wIdx}SIZE_ERR:${route.id}:${errTag(res.error)}"
                }
            }

            val startDay = if (rng.oneIn(2)) 185L else 20L
            val apWorld = AirportEngine.World(bounds = bounds, airports = world.airports, disruptions = world.disruptions)
            for (d in startDay until (startDay + 32L)) {
                val aDays = world.airports.map { AirportEngine.countDay(apWorld, emptyNet, it, d).day }
                world = AirRouteEngine.settleAirRoutes(world, day = d, airportDays = aDays, time = GameTime((d + 1L) * 86_400L - 60L))
            }
            for (route in world.airRoutes) {
                val last = route.days.lastOrNull()?.let { "${it.day}:${it.passengers}:${it.fares.amount}:${it.running.amount}:${it.landingFees.amount}:${it.closed}" } ?: "none"
                val json = MultiRegionJson.encode(route)
                assertEquals(route, AirRouteEngine.AirRoute.fromJson(json))
                out += "W${wIdx}END:${route.id}:days=${route.days.size}:last=$last:json=$json"
            }
            out += "W${wIdx}PROB:${AirRouteEngine.airRoutesProblem(world) ?: "ok"}:bal=${world.economy.balance.amount}:ledger=${ledgerSummary(world.accounts)}"
            val first = world.airRoutes.firstOrNull()
            if (first != null && rng.oneIn(2)) {
                world = AirRouteEngine.sellAirRoute(world, first.id).done()
                out += "W${wIdx}SELL:${first.id}:left=${world.airRoutes.size}"
            }
        }

        val badAirJsons = listOf(
            """{"id":0,"airport":1,"destination":"A","metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":0}""",
            """{"id":1,"airport":17,"destination":"A","metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":0}""",
            """{"id":1,"airport":1,"destination":"","metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":0}""",
            """{"id":1,"airport":1,"destination":"A","farAirport":1,"metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":0}""",
            """{"id":1,"airport":1,"destination":"A","metres":5000001,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":0}""",
            """{"id":1,"airport":1,"destination":"A","metres":1000,"realDepartures":201,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":0}""",
            """{"id":1,"airport":1,"destination":"A","metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":61,"day":0,"value":0}""",
            """{"id":1,"airport":1,"destination":"A","metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":-1,"value":0}""",
            """{"id":1,"airport":1,"destination":"A","metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":-1}""",
            """{"id":1,"airport":1,"destination":"A","metres":1000,"realDepartures":1,"frequency":"real","size":"commuter","aircraft":1,"day":0,"value":0,"days":[{"day":2,"passengers":0,"fares":0,"running":0,"landingFees":0,"closed":false},{"day":2,"passengers":0,"fares":0,"running":0,"landingFees":0,"closed":false}]}""",
        )
        badAirJsons.forEachIndexed { i, j ->
            val ok = try {
                AirRouteEngine.AirRoute.fromJson(j)
                true
            } catch (_: MultiRegionDecodingException) {
                false
            }
            out += "BAD_AIR_$i=$ok"
        }

        assertEquals(3_723, out.size)
        assertEquals("95205a6a7f401a9631a78c8a9dd108fbfaad46b0831872d414004ecde0b4be41", sha256Lines(out))
    }

    @Test
    fun busRouteGoldenSweepMatchesSwift644() {
        val out = ArrayList<String>(2_000)
        val rng = SweepRng(0x2163_0002L)

        val vehicles = BusRouteEngine.BusVehicleKind.entries
        for (v in vehicles) {
            out += "VEH:${v.rawValue}:${v.capacity}:${v.seats}:${v.metresPerHour}:${v.price.amount}:${v.costPerKilometre.amount}"
        }
        val services = listOf(
            BusRouteEngine.BusService.Every(1L),
            BusRouteEngine.BusService.Every(10L),
            BusRouteEngine.BusService.Every(15L),
            BusRouteEngine.BusService.Every(60L),
            BusRouteEngine.BusService.Every(720L),
            BusRouteEngine.BusService.Runs(listOf(360L)),
            BusRouteEngine.BusService.Runs(listOf(360L, 380L, 425L)),
            BusRouteEngine.BusService.Runs(listOf(0L, 720L, 1_439L)),
            BusRouteEngine.BusService.Schedule(5L, 15L, 30L),
            BusRouteEngine.BusService.Schedule(8L, 20L, null),
            BusRouteEngine.BusService.Schedule(10L, 11L, 60L),
        )
        for (s in services) {
            val tP = s.targetMinutes(ServiceLineEngine.ServiceLevel.PEAK)?.toString() ?: "nil"
            val tO = s.targetMinutes(ServiceLineEngine.ServiceLevel.OFF_PEAK)?.toString() ?: "nil"
            val tL = s.targetMinutes(ServiceLineEngine.ServiceLevel.LOW)?.toString() ?: "nil"
            out += "SVC:${MultiRegionJson.encode(s)}=${s.isValid}:${s.minutesApart}:$tP:$tO:$tL"
        }
        for (u in listOf(0L, 1L, 1_919L, 1_920L, 3_840L, 4_096L, 8_192L, 25_600L, 100_000L)) {
            out += "WALK:$u=${BusRouteEngine.walkMinutes(u)}"
        }
        for (score in -10..120 step 5) {
            out += "SATMULT:$score=${BusRouteEngine.satisfactionMultiplier(score)}"
        }

        for (i in 0 until 400) {
            val v = rng.pick(vehicles)
            val svc = rng.pick(services)
            val isCity = rng.oneIn(2)
            val stopCount = if (isCity) rng.range(2L, 5L).toInt() else rng.range(1L, 4L).toInt()
            val stops = (0 until stopCount).map { LandBlockPosition(2L, it.toLong()) }
            val legCount = stopCount - (if (isCity) 1 else 0)
            val legs = (0 until legCount).map { rng.pick(listOf(0L, 64L, 640L, 1_344L, 5_000L, 25_000L, 200_000L)) }
            val buses = rng.pick(listOf(0L, 1L, 2L, 5L, 20L, 99L))
            val ft = rng.pick(listOf(0L, 50L, 299L, 300L, 1_000L))
            val lt = rng.pick(listOf(0L, 50L, 250L, 500L))
            val transfer = if (isCity && rng.oneIn(2)) BusRouteEngine.BusTransfer(2L, 0L) else null
            val r = BusRouteEngine.BusRoute(
                id = 1L, station = if (isCity) null else 1L, stops = stops, legMetres = legs,
                service = svc, buses = buses, vehicle = v, feederTrips = ft, localTrips = lt, transfer = transfer,
            )
            val hw = r.headway?.toString() ?: "nil"
            val hP = r.headway(ServiceLineEngine.ServiceLevel.PEAK)?.toString() ?: "nil"
            val hO = r.headway(ServiceLineEngine.ServiceLevel.OFF_PEAK)?.toString() ?: "nil"
            val hL = r.headway(ServiceLineEngine.ServiceLevel.LOW)?.toString() ?: "nil"
            val fuel = rng.pick(listOf(600L, 880L, 1_000L, 1_250L, 1_500L))
            val cong = rng.pick(listOf(0L, 50L, 100L, 200L))
            val adjCost = r.adjustedDailyCost(fuel, cong)
            val fares = Money(rng.range(0L, 500_000L))
            val extra = rng.pick(listOf(0L, 10L, 25L))
            val sub = r.dailySubsidy(fares, adjCost, extra)
            val dem = if (rng.oneIn(3)) null else rng.pick(listOf(0L, 100L, 1_000L, 10_000L, 500_000L))
            val sat = r.satisfactionScore(dem)
            val ride = r.rideMinutes(0, legCount)
            out += "BR:${v.rawValue}:$buses:${r.metres}:${r.roundTripMinutes}:$hw:$hP:$hO:$hL:${r.dailyDepartures}:${r.dailyCost.amount}:${r.dailyCapacity}:${adjCost.amount}:${sub.amount}:$sat:$ride"
        }

        val cell = CityLand.CELL_LENGTH
        val bounds = CatalogWorldBounds(48L * cell, 16L * cell)
        val uses = LandBlockUse.entries
        for (wIdx in 0 until 100) {
            val bal = if (rng.oneIn(5)) Money(rng.range(0L, 80_000_000L)) else Money(2_000_000_000L)
            val unlimited = rng.oneIn(10)
            val nowDay = rng.range(0L, 100L)
            val s2Depot = rng.oneIn(2)
            val s2Closed = !s2Depot && rng.oneIn(2)
            val stations = listOf(
                BusRouteEngine.StationSnapshot(1L, BusRouteEngine.middle(LandBlockPosition(8L, 4L))),
                BusRouteEngine.StationSnapshot(2L, BusRouteEngine.middle(LandBlockPosition(8L, 20L)), isClosed = s2Closed, isDepot = s2Depot),
                BusRouteEngine.StationSnapshot(3L, BusRouteEngine.middle(LandBlockPosition(8L, 40L))),
            )
            val mode = if (rng.oneIn(8)) EconomyMode.FREE else EconomyMode.MANAGEMENT
            val mods = WorldRuleModifiers(
                noCosts = rng.oneIn(10),
                revenueMultiplierPermille = rng.pick(listOf(500L, 1_000L, 1_500L)),
                constructionCostMultiplierPermille = rng.pick(listOf(0L, 500L, 1_000L, 2_000L)),
            )
            val disruptions = if (!rng.oneIn(3)) {
                HolidayDisruptions.create(
                    level = if (rng.oneIn(2)) HolidayDisruptionLevel.STANDARD else HolidayDisruptionLevel.LIGHT,
                    country = "TW",
                    seed = rng.next().toUInt(),
                )
            } else {
                null
            }
            val transitDisruptions = rng.oneIn(2)
            val busSubsidies = rng.oneIn(2)
            val busSatFeedback = rng.oneIn(2)
            val msKind = rng.below(3)
            val modeShift = when (msKind) {
                1 -> ModeShift.SIMPLE
                2 -> ModeShift.realistic(rng.pick(listOf(200L, 500L, 720L)))
                else -> null
            }

            val landCells = ArrayList<LandBlockCell>()
            for (row in 6L..10L) {
                for (col in 2L..44L step 2L) {
                    if (rng.oneIn(3)) continue
                    val u = rng.pick(uses)
                    val res = if (u == LandBlockUse.PARK) 0L else rng.range(10L, 300L)
                    val jobs = if (u == LandBlockUse.PARK) 0L else rng.range(0L, 300L)
                    landCells += LandBlockCell(row, col, u, res, jobs)
                }
            }
            val land = CityLand.of(landCells)
            val landDemand = !rng.oneIn(10)

            val roads: RoadGrid? = if (!rng.oneIn(12)) {
                val roadCells = LinkedHashSet<LandBlockPosition>()
                for (col in 2L..44L) if (col != 32L) roadCells += LandBlockPosition(8L, col)
                if (!rng.oneIn(3)) {
                    for (col in 31L..33L) roadCells += LandBlockPosition(7L, col)
                }
                RoadGrid(
                    cells = roadCells,
                    readBlocks = setOf(LandBlock(0L, 0L), LandBlock(0L, 1L), LandBlock(0L, 2L)),
                )
            } else {
                null
            }

            var world = BusRouteEngine.World(
                bounds = bounds,
                now = GameTime(nowDay * 86_400L),
                land = land,
                landDemand = landDemand,
                roads = roads,
                stations = stations,
                economy = makeEconomy(bal, unlimited),
                accounts = CompanyAccounts(mode = mode),
                ruleModifiers = mods,
                modeShift = modeShift,
                disruptions = disruptions,
                transitDisruptions = transitDisruptions,
                busSubsidies = busSubsidies,
                busSatisfactionFeedback = busSatFeedback,
            )

            val rm1 = BusRouteEngine.busRoadMetres(world.roads, LandBlockPosition(8L, 4L), LandBlockPosition(8L, 40L))?.toString() ?: "nil"
            val rm2 = BusRouteEngine.busRoadMetres(world.roads, LandBlockPosition(8L, 4L), LandBlockPosition(0L, 0L))?.toString() ?: "nil"
            out += "BW${wIdx}ROAD:$rm1:$rm2"

            val specs = listOf(
                Triple<Long?, List<LandBlockPosition>, List<Long>?>(
                    1L,
                    listOf(LandBlockPosition(8L, 24L), LandBlockPosition(8L, 18L)),
                    null,
                ),
                Triple(
                    null,
                    listOf(LandBlockPosition(8L, 20L), LandBlockPosition(8L, 30L), LandBlockPosition(8L, 38L)),
                    if (rng.oneIn(2)) null else listOf(800L, 2_500L),
                ),
                Triple(
                    2L,
                    listOf(LandBlockPosition(8L, 28L)),
                    if (rng.oneIn(2)) null else listOf(1_200L),
                ),
            )
            var lastAddedShares: Map<Long, LandDemShare> = emptyMap()
            specs.forEachIndexed { idx, spec ->
                val svc = rng.pick(services)
                val b = rng.pick(listOf(0L, 1L, 3L, 10L))
                val v = rng.pick(vehicles)
                when (val res = BusRouteEngine.createBusRoute(world, spec.first, spec.second, spec.third, svc, b, v)) {
                    is GameErrorOutcome.Done -> {
                        world = res.value.world
                        lastAddedShares = res.value.addedShares
                        val r = res.value.route
                        val tr = r.transfer?.let { "${it.station}@${it.stop}" } ?: "nil"
                        out += "BW${wIdx}CR$idx:${r.id}:m=${r.metres}:ft=${r.feederTrips}:fm=${r.feederMinutes}:lt=${r.localTrips}:lm=${r.localMinutes}:tr=$tr"
                    }
                    is GameErrorOutcome.Refused -> out += "BW${wIdx}CR${idx}_ERR:${errTag(res.error)}"
                }
            }

            val first = world.busRoutes.firstOrNull()
            if (first != null) {
                when (val res = BusRouteEngine.setBusCount(world, first.id, rng.pick(listOf(0L, 2L, 6L, 100L)))) {
                    is GameErrorOutcome.Done -> {
                        world = res.value.world
                        if (res.value.invalidatesPassengerPlan) lastAddedShares = res.value.addedShares
                        out += "BW${wIdx}CNT:${BusRouteEngine.busRoute(world, first.id)!!.buses}:bal=${world.economy.balance.amount}"
                    }
                    is GameErrorOutcome.Refused -> out += "BW${wIdx}CNT_ERR:${errTag(res.error)}"
                }
                when (val res = BusRouteEngine.setBusVehicle(world, first.id, rng.pick(vehicles))) {
                    is GameErrorOutcome.Done -> {
                        world = res.value.world
                        if (res.value.invalidatesPassengerPlan) lastAddedShares = res.value.addedShares
                        out += "BW${wIdx}VEH:${BusRouteEngine.busRoute(world, first.id)!!.vehicle.rawValue}:bal=${world.economy.balance.amount}"
                    }
                    is GameErrorOutcome.Refused -> out += "BW${wIdx}VEH_ERR:${errTag(res.error)}"
                }
                when (val res = BusRouteEngine.setBusRuns(world, first.id, rng.pick(services))) {
                    is GameErrorOutcome.Done -> {
                        world = res.value.world
                        if (res.value.invalidatesPassengerPlan) lastAddedShares = res.value.addedShares
                        out += "BW${wIdx}RUNS:${BusRouteEngine.busRoute(world, first.id)!!.dailyDepartures}"
                    }
                    is GameErrorOutcome.Refused -> out += "BW${wIdx}RUNS_ERR:${errTag(res.error)}"
                }
                when (val res = BusRouteEngine.recordBusAcquisition(world, first.id, "R$wIdx", rng.pick(listOf(0L, 10L, 500L, 2_000_001L)))) {
                    is GameErrorOutcome.Done -> {
                        world = res.value
                        out += "BW${wIdx}ACQ:ok:${world.acquisitions.size}:bal=${world.economy.balance.amount}"
                    }
                    is GameErrorOutcome.Refused -> out += "BW${wIdx}ACQ_ERR:${errTag(res.error)}"
                }
            }

            val excluded = (0 until minOf(5, world.land.cells.size)).filter { it % 2 == 0 }.toSet()
            val refreshed = BusRouteEngine.refreshBusFeeders(world, excluded = excluded)
            world = refreshed.world
            val addedStr = refreshed.addedShares.keys.sorted().joinToString(",") { "$it=${refreshed.addedShares.getValue(it).people}" }
            out += "BW${wIdx}REF:[$addedStr]"

            // Match GameWorld's passenger demands (which were last updated by busRoutesChanged via lastAddedShares)
            world = world.copy(
                passengers = computeStationDemands(bounds, land, landDemand, mode, stations, lastAddedShares),
            )
            repeat(5) {
                world = BusRouteEngine.countBusRiders(world, rng.range(1L, 200L), rng.range(1L, 3L))
            }
            val startDay = 45L
            for (d in startDay until (startDay + 32L)) {
                if (d % 3L == 0L) {
                    world = BusRouteEngine.countBusRiders(world, rng.range(10L, 400L), 1L)
                    world = BusRouteEngine.countBusRiders(world, rng.range(10L, 400L), 2L)
                }
                world = BusRouteEngine.settleBuses(world, day = d, time = GameTime((d + 1L) * 86_400L - 60L))
            }
            for (route in world.busRoutes) {
                val json = MultiRegionJson.encode(route)
                assertEquals(route, BusRouteEngine.BusRoute.fromJson(json))
                val last = route.days.lastOrNull()?.let {
                    "${it.day}:${it.riders}:${it.fares.amount}:${it.cost.amount}:${it.subsidy.amount}:${it.satisfaction?.toString() ?: "nil"}"
                } ?: "none"
                out += "BW${wIdx}END:${route.id}:days=${route.days.size}:th=${route.riderThousandths}:last=$last:json=$json"
            }
            out += "BW${wIdx}PROB:${BusRouteEngine.busRoutesProblem(world) ?: "ok"}:bal=${world.economy.balance.amount}:ledger=${ledgerSummary(world.accounts)}"
        }

        assertEquals(1_663, out.size)
        assertEquals("65f460fa1df19836f4b5608bafdb3025b66d1e673acae26d72dba6571a7269ba", sha256Lines(out))
    }

    @Test
    fun cablewayGoldenSweepMatchesSwift644() {
        val out = ArrayList<String>(2_000)
        val rng = SweepRng(0x2163_0003L)

        for (kind in listOf(CablewayEngine.Kind.AERIAL, CablewayEngine.Kind.FUNICULAR)) {
            for (day in 0L until 7L) {
                val stops = listOf(
                    CablewayEngine.CablewayStop(LandBlockPosition(0L, 0L), boards = true),
                    CablewayEngine.CablewayStop(LandBlockPosition(0L, 5L), boards = false),
                    CablewayEngine.CablewayStop(LandBlockPosition(0L, 10L), boards = true),
                )
                val cw = CablewayEngine.Cableway(id = 1L, kind = kind, stops = stops, legMetres = listOf(700L, 1_200L))
                out += "CWK:${kind.rawValue}:d$day:mps=${kind.metresPerSecond}:ss=${kind.stopSeconds}:hc=${kind.hourlyCapacity}:op=${kind.opens(day)}:cl=${kind.closes(day)}:mon=${kind.restsOnMonday}:th=${kind.stopsInThunderstorms}:cap=${cw.dailyCapacity(day)}:oh=${CablewayEngine.operatingHours(day)}:sc=${CablewayEngine.dailyCapacity(day)}:pm=${cw.sightseerPermille}:cost=${cw.dailyCost.amount}:pr=${CablewayEngine.price(stops, cw.metres).amount}:rs=${cw.rideSeconds(0, 2)}:rm=${cw.rideMinutes(0, 2)}"
            }
        }
        for (m in listOf(1L, 15L, 149L, 150L, 750L, 1_499L, 1_500L, 4_033L)) {
            val cw = CablewayEngine.Cableway(
                id = 1L,
                stops = listOf(CablewayEngine.CablewayStop(LandBlockPosition(0L, 0L)), CablewayEngine.CablewayStop(LandBlockPosition(0L, 1L))),
                legMetres = listOf(m),
            )
            out += "CWPM:$m=${cw.sightseerPermille}"
        }

        val cell = CityLand.CELL_LENGTH
        val bounds = CatalogWorldBounds(48L * cell, 16L * cell)
        val uses = LandBlockUse.entries
        for (wIdx in 0 until 100) {
            val bal = if (rng.oneIn(5)) Money(rng.range(0L, 300_000_000L)) else Money(5_000_000_000L)
            val unlimited = rng.oneIn(10)
            val nowDay = rng.range(0L, 100L)
            val s2Depot = rng.oneIn(3)
            val stations = listOf(
                BusRouteEngine.StationSnapshot(1L, BusRouteEngine.middle(LandBlockPosition(8L, 4L))),
                BusRouteEngine.StationSnapshot(2L, BusRouteEngine.middle(LandBlockPosition(8L, 11L)), isDepot = s2Depot),
                BusRouteEngine.StationSnapshot(3L, BusRouteEngine.middle(LandBlockPosition(8L, 40L))),
            )
            val mode = if (rng.oneIn(8)) EconomyMode.FREE else EconomyMode.MANAGEMENT
            val mods = WorldRuleModifiers(
                noCosts = rng.oneIn(10),
                revenueMultiplierPermille = rng.pick(listOf(500L, 1_000L, 2_000L)),
                constructionCostMultiplierPermille = rng.pick(listOf(0L, 500L, 1_000L, 2_000L)),
            )
            val disruptions = if (!rng.oneIn(4)) {
                HolidayDisruptions.create(
                    level = if (rng.oneIn(2)) HolidayDisruptionLevel.STANDARD else HolidayDisruptionLevel.LIGHT,
                    country = "TW",
                    seed = rng.next().toUInt(),
                )
            } else {
                null
            }
            val geoAnchor = if (rng.oneIn(2)) GeoAnchor.create(250_330_000L, 1_215_170_000L) else null
            val modeShift = if (rng.oneIn(2)) ModeShift.SIMPLE else null

            val landCells = ArrayList<LandBlockCell>()
            for (row in 6L..10L) {
                for (col in 2L..44L step 2L) {
                    if (rng.oneIn(3)) continue
                    val u = rng.pick(uses)
                    val res = if (u == LandBlockUse.PARK) 0L else rng.range(20L, 250L)
                    val jobs = if (u == LandBlockUse.PARK) 0L else rng.range(0L, 250L)
                    landCells += LandBlockCell(row, col, u, res, jobs)
                }
            }
            val land = CityLand.of(landCells)
            val landDemand = !rng.oneIn(10)

            val attractions = listOf(
                Attraction(1L, "Lake", "Lake", BusRouteEngine.middle(LandBlockPosition(8L, 26L)), AttractionKind.MOUNTAIN, 400L),
                Attraction(2L, "Spring", "Spring", BusRouteEngine.middle(LandBlockPosition(8L, 36L)), AttractionKind.HOT_SPRING, 350L),
                Attraction(3L, "Far", "Far", CatalogPlanPoint(47L * cell, 15L * cell), AttractionKind.COAST, 300L),
            )
            val tourism = TourismEngine.setTourism(
                current = null,
                attractions = attractions,
                now = GameTime(nowDay * 86_400L),
            ).tourism

            var world = CablewayEngine.World(
                bounds = bounds,
                now = GameTime(nowDay * 86_400L),
                land = land,
                landDemand = landDemand,
                stations = stations,
                economy = makeEconomy(bal, unlimited),
                accounts = CompanyAccounts(mode = mode),
                ruleModifiers = mods,
                modeShift = modeShift,
                disruptions = disruptions,
                geoAnchor = geoAnchor,
                tourism = tourism,
            )

            var lastAddedShares: Map<Long, LandDemShare> = emptyMap()
            val stops1 = listOf(
                CablewayEngine.CablewayStop(LandBlockPosition(8L, 5L), boards = true),
                CablewayEngine.CablewayStop(LandBlockPosition(4L, 15L), boards = false),
                CablewayEngine.CablewayStop(LandBlockPosition(8L, 25L), boards = true),
            )
            val nearPt = if (rng.oneIn(2)) BusRouteEngine.middle(LandBlockPosition(8L, 11L)) else null
            val given1 = if (rng.oneIn(2)) null else listOf(800L, 900L)
            when (val res = CablewayEngine.createCableway(world, stops1, given1, nearPt, CablewayEngine.Kind.AERIAL)) {
                is GameErrorOutcome.Done -> {
                    world = res.value.world
                    lastAddedShares = res.value.addedShares
                    val c1 = res.value.cableway
                    val tr = c1.transfer?.let { "${it.station}@${it.stop}" } ?: "nil"
                    out += "CW${wIdx}C1:${c1.id}:m=${c1.metres}:ft=${c1.feederTrips}:fm=${c1.feederMinutes}:lt=${c1.localTrips}:lm=${c1.localMinutes}:tr=$tr"
                }
                is GameErrorOutcome.Refused -> out += "CW${wIdx}C1_ERR:${errTag(res.error)}"
            }

            val stops2 = listOf(
                CablewayEngine.CablewayStop(LandBlockPosition(8L, 28L), boards = true),
                CablewayEngine.CablewayStop(LandBlockPosition(8L, 37L), boards = true),
            )
            val given2 = if (rng.oneIn(2)) null else listOf(1_400L)
            when (val res = CablewayEngine.createCableway(world, stops2, given2, null, CablewayEngine.Kind.FUNICULAR)) {
                is GameErrorOutcome.Done -> {
                    world = res.value.world
                    lastAddedShares = res.value.addedShares
                    val c2 = res.value.cableway
                    val tr = c2.transfer?.let { "${it.station}@${it.stop}" } ?: "nil"
                    out += "CW${wIdx}C2:${c2.id}:m=${c2.metres}:ft=${c2.feederTrips}:lt=${c2.localTrips}:tr=$tr"
                }
                is GameErrorOutcome.Refused -> out += "CW${wIdx}C2_ERR:${errTag(res.error)}"
            }

            world = world.copy(
                passengers = computeStationDemands(bounds, land, landDemand, mode, stations, lastAddedShares),
            )
            world = CablewayEngine.countCablewayRiders(world, rng.range(10L, 300L), 1L)
            val firstCw = world.cableways.firstOrNull()
            if (firstCw != null) {
                val counted = CablewayEngine.countFeederRides(
                    accountsMode = world.accounts.mode,
                    cableways = world.cableways,
                    busRoutes = emptyList(),
                    ferryRoutes = emptyList(),
                    rides = mapOf(CablewayEngine.Feeder.Cableway(firstCw.id) to 75L),
                )
                world = world.copy(cableways = counted.cableways)
            }

            val weatherWorld = world.weatherWorld()
            val tourismWorld = TourismWorld(
                bounds = bounds,
                now = world.now,
                tourism = world.tourism,
                economyMode = world.accounts.mode,
                ruleModifiers = world.ruleModifiers,
                holidayKind = { d -> HolidaysEngine.holiday(world.disruptions, d)?.holiday?.kind },
                weatherAt = { d, pt ->
                    when (WeatherEngine.weather(weatherWorld, d, pt)) {
                        WeatherEngine.Weather.CLEAR -> VenueWeather.CLEAR
                        WeatherEngine.Weather.RAIN -> VenueWeather.RAIN
                        WeatherEngine.Weather.THUNDERSTORM -> VenueWeather.THUNDERSTORM
                    }
                },
                typhoonsOnDay = { d ->
                    WeatherEngine.typhoons(world.disruptions, bounds, d).map {
                        TourismTyphoon(start = it.start, end = it.end, centre = it.centre, radius = it.radius)
                    }
                },
            )
            val visitorsFn: (Attraction, Long) -> Long = { attr, day -> TourismEngine.visitorsExpected(tourismWorld, attr, day) }

            val startDay = 180L
            for (d in startDay until (startDay + 32L)) {
                if (d < startDay + 7L) {
                    for (cw in world.cableways) {
                        val op = CablewayEngine.cablewayIsOpen(world, cw.id, d)
                        val wx = CablewayEngine.weatherAtCableway(world, d, cw.id).rawValue
                        val sr = CablewayEngine.cablewaySightseerRides(world, cw.id, d, visitorsFn)
                        out += "CW${wIdx}D${d}_${cw.id}:$op:$wx:$sr"
                    }
                }
                world = CablewayEngine.countCablewaySightseers(world, d, visitorsFn)
                world = CablewayEngine.settleCableways(world, day = d, time = GameTime((d + 1L) * 86_400L - 60L))
            }
            for (cw in world.cableways) {
                val json = MultiRegionJson.encode(cw)
                assertEquals(cw, CablewayEngine.Cableway.fromJson(json))
                val last = cw.days.lastOrNull()?.let { "${it.day}:${it.riders}:${it.fares.amount}:${it.cost.amount}:${it.closed}" } ?: "none"
                val sights = CablewayEngine.sightsOfCableway(world, cw.id).joinToString(",") { "${it.id}" }
                out += "CW${wIdx}END:${cw.id}:sights=[$sights]:days=${cw.days.size}:last=$last:json=$json"
            }
            out += "CW${wIdx}PROB:${CablewayEngine.cablewaysProblem(world) ?: "ok"}:bal=${world.economy.balance.amount}:ledger=${ledgerSummary(world.accounts)}"
        }

        assertEquals(1_778, out.size)
        assertEquals("d4e5d9f22da547bd6e96b1ca3acf09e5a62d0f49621dbc4dca0358f02e6336c3", sha256Lines(out))
    }

    @Test
    fun ferryGoldenSweepMatchesSwift644() {
        val out = ArrayList<String>(1_200)
        val rng = SweepRng(0x2163_0004L)

        val services = listOf(
            BusRouteEngine.BusService.Every(10L),
            BusRouteEngine.BusService.Every(15L),
            BusRouteEngine.BusService.Every(60L),
            BusRouteEngine.BusService.Runs(listOf(420L)),
            BusRouteEngine.BusService.Runs(listOf(420L, 450L, 500L, 600L)),
            BusRouteEngine.BusService.Schedule(10L, 20L, null),
            BusRouteEngine.BusService.Schedule(12L, 15L, 60L),
        )
        for (i in 0 until 250) {
            val n = rng.range(2L, 6L).toInt()
            val piers = (0 until n).map { LandBlockPosition(6L, it.toLong() * 4L) }
            val legs = (0 until n - 1).map { rng.pick(listOf(1L, 700L, 1_400L, 5_000L, 30_000L)) }
            val svc = rng.pick(services)
            val boats = rng.pick(listOf(0L, 1L, 2L, 5L, 20L))
            val r = FerryEngine.FerryRoute(id = 1L, piers = piers, legMetres = legs, service = svc, boats = boats)
            val day = rng.range(0L, 6L)
            val hw = r.headway?.toString() ?: "nil"
            out += "FR:$n:$boats:d$day:${r.metres}:${FerryEngine.operatingMinutes(day)}:${r.roundTripMinutes}:$hw:${r.dailyDepartures(day)}:${r.dailyCost(day).amount}:${r.dailyCapacity(day)}:${FerryEngine.price(n, boats).amount}:${r.rideMinutes(0, n - 1)}"
        }

        val cell = CityLand.CELL_LENGTH
        val bounds = CatalogWorldBounds(48L * cell, 16L * cell)
        val uses = LandBlockUse.entries
        val water = (4L..5L).flatMap { row -> (0L until 48L).map { LandBlockPosition(row, it) } }
        val terrain = TerrainEngine.create(water = water)

        for (wIdx in 0 until 100) {
            val bal = if (rng.oneIn(5)) Money(rng.range(0L, 300_000_000L)) else Money(5_000_000_000L)
            val unlimited = rng.oneIn(10)
            val nowDay = rng.range(0L, 100L)
            val s2Depot = rng.oneIn(3)
            val stations = listOf(
                BusRouteEngine.StationSnapshot(1L, BusRouteEngine.middle(LandBlockPosition(7L, 5L))),
                BusRouteEngine.StationSnapshot(2L, BusRouteEngine.middle(LandBlockPosition(7L, 38L)), isDepot = s2Depot),
            )
            val mode = if (rng.oneIn(8)) EconomyMode.FREE else EconomyMode.MANAGEMENT
            val mods = WorldRuleModifiers(
                noCosts = rng.oneIn(10),
                revenueMultiplierPermille = rng.pick(listOf(500L, 1_000L, 2_000L)),
                constructionCostMultiplierPermille = rng.pick(listOf(0L, 500L, 1_000L, 2_000L)),
            )
            val disruptions = if (!rng.oneIn(4)) {
                HolidayDisruptions.create(
                    level = if (rng.oneIn(2)) HolidayDisruptionLevel.STANDARD else HolidayDisruptionLevel.LIGHT,
                    country = "TW",
                    seed = rng.next().toUInt(),
                )
            } else {
                null
            }
            val modeShift = if (rng.oneIn(2)) ModeShift.SIMPLE else null

            val landCells = ArrayList<LandBlockCell>()
            for (row in listOf(2L, 3L, 6L, 7L, 8L)) {
                for (col in 2L..44L step 2L) {
                    if (rng.oneIn(3)) continue
                    val u = rng.pick(uses)
                    val res = if (u == LandBlockUse.PARK) 0L else rng.range(20L, 250L)
                    val jobs = if (u == LandBlockUse.PARK) 0L else rng.range(0L, 250L)
                    landCells += LandBlockCell(row, col, u, res, jobs)
                }
            }
            val land = CityLand.of(landCells)
            val landDemand = !rng.oneIn(10)

            var world = FerryEngine.World(
                bounds = bounds,
                now = GameTime(nowDay * 86_400L),
                land = land,
                landDemand = landDemand,
                terrain = terrain,
                stations = stations,
                economy = makeEconomy(bal, unlimited),
                accounts = CompanyAccounts(mode = mode),
                ruleModifiers = mods,
                modeShift = modeShift,
                disruptions = disruptions,
            )

            val pChecks = listOf(3L to 6L, 4L to 6L, 6L to 6L, 7L to 6L, -1L to 0L, 16L to 0L)
                .joinToString(",") { "${FerryEngine.isPierCell(world, it.first, it.second)}" }
            out += "FW${wIdx}PIER:[$pChecks]"

            val pSpecs = listOf(
                listOf(LandBlockPosition(6L, 6L), LandBlockPosition(3L, 22L), LandBlockPosition(6L, 37L)) to
                    (if (rng.oneIn(2)) null else listOf(1_400L, 1_600L)),
                listOf(LandBlockPosition(3L, 10L), LandBlockPosition(if (rng.oneIn(4)) 8L else 6L, 28L)) to null,
            )
            var lastAddedShares: Map<Long, LandDemShare> = emptyMap()
            pSpecs.forEachIndexed { idx, (piers, given) ->
                val svc = rng.pick(services)
                val boats = rng.pick(listOf(0L, 1L, 2L, 4L))
                when (val res = FerryEngine.createFerryRoute(world, piers, given, svc, boats)) {
                    is GameErrorOutcome.Done -> {
                        world = res.value.world
                        lastAddedShares = res.value.addedShares
                        val r = res.value.route
                        val tr = r.transfer?.let { "${it.station}@${it.stop}" } ?: "nil"
                        out += "FW${wIdx}CR$idx:${r.id}:m=${r.metres}:ft=${r.feederTrips}:fm=${r.feederMinutes}:lt=${r.localTrips}:lm=${r.localMinutes}:tr=$tr"
                    }
                    is GameErrorOutcome.Refused -> out += "FW${wIdx}CR${idx}_ERR:${errTag(res.error)}"
                }
            }
            val first = world.ferryRoutes.firstOrNull()
            if (first != null) {
                when (val res = FerryEngine.setFerryBoats(world, first.id, rng.pick(listOf(0L, 1L, 3L, 21L)))) {
                    is GameErrorOutcome.Done -> {
                        world = res.value.world
                        if (res.value.invalidatesPassengerPlan) lastAddedShares = res.value.addedShares
                        out += "FW${wIdx}BOATS:${FerryEngine.ferryRoute(world, first.id)!!.boats}:bal=${world.economy.balance.amount}"
                    }
                    is GameErrorOutcome.Refused -> out += "FW${wIdx}BOATS_ERR:${errTag(res.error)}"
                }
                when (val res = FerryEngine.setFerryRuns(world, first.id, rng.pick(services))) {
                    is GameErrorOutcome.Done -> {
                        world = res.value.world
                        if (res.value.invalidatesPassengerPlan) lastAddedShares = res.value.addedShares
                        out += "FW${wIdx}RUNS:${FerryEngine.ferryRoute(world, first.id)!!.dailyDepartures(1L)}"
                    }
                    is GameErrorOutcome.Refused -> out += "FW${wIdx}RUNS_ERR:${errTag(res.error)}"
                }
            }

            val excluded = (0 until minOf(4, world.land.cells.size)).filter { it % 2 == 1 }.toSet()
            val refreshed = FerryEngine.refreshFerryFeeders(world, excluded = excluded)
            world = refreshed.world
            val shStr = refreshed.addedShares.keys.sorted().joinToString(",") { "$it=${refreshed.addedShares.getValue(it).people}" }
            out += "FW${wIdx}REF:[$shStr]:taken=${refreshed.takenCells.size}"

            world = world.copy(
                passengers = computeStationDemands(bounds, land, landDemand, mode, stations, lastAddedShares),
            )
            val startDay = 180L
            for (d in startDay until (startDay + 32L)) {
                if (d % 4L == 0L) world = FerryEngine.countFerryRiders(world, rng.range(10L, 300L), 1L)
                world = FerryEngine.settleFerries(world, day = d, time = GameTime((d + 1L) * 86_400L - 60L))
            }
            for (route in world.ferryRoutes) {
                val json = MultiRegionJson.encode(route)
                assertEquals(route, FerryEngine.FerryRoute.fromJson(json))
                val last = route.days.lastOrNull()?.let { "${it.day}:${it.riders}:${it.fares.amount}:${it.cost.amount}:${it.closed}" } ?: "none"
                out += "FW${wIdx}END:${route.id}:days=${route.days.size}:last=$last:json=$json"
            }
            out += "FW${wIdx}PROB:${FerryEngine.ferryRoutesProblem(world) ?: "ok"}:bal=${world.economy.balance.amount}:ledger=${ledgerSummary(world.accounts)}"
        }

        assertEquals(1_098, out.size)
        assertEquals("f7c7cb83e8c2fcdc15c0abfcb3ea3181918f8fe022ddc3521c686f25b4f27ef4", sha256Lines(out))
    }

    @Test
    fun fareClassDemandGoldenSweepMatchesSwift644() {
        val out = ArrayList<String>(700)
        val rng = SweepRng(0x2163_0005L)

        for (fc in listOf(-500L, -1L, 0L, 1L, 50L, 500L, 999L, 1_000L, 1_001L, 1_025L, 1_200L, 1_550L, 1_800L, 2_000L, 2_500L, 4_700L, 5_000L, 10_000L)) {
            out += "FCK:$fc=${FareClassDemandEngine.fareClassKeep(fc)}"
        }
        for (fc in 0L..5_000L step 25L) {
            out += "FCKS:$fc=${FareClassDemandEngine.fareClassKeep(fc)}"
        }

        val classPool = listOf(800L, 1_000L, 1_200L, 1_550L, 1_800L, 2_000L, 2_500L)
        // Mirrors Swift typePool = [nil, .emu800, E200CK, .emu3000, .haiFeng, STAR, .mingRi]
        val typeFarePool = listOf(1_000L, 1_000L, 1_200L, 1_550L, 1_800L, 2_000L, 2_500L)
        for (wIdx in 0 until 200) {
            val cnt = rng.below(7)
            val cls = List(cnt) { rng.pick(classPool) }
            out += "MEAN$wIdx:${FareClassDemandEngine.meanFareClass(cls)}"

            val mode = if (rng.oneIn(5)) EconomyMode.FREE else EconomyMode.MANAGEMENT
            val tCount = rng.below(6)
            val trains = (1L..tCount.toLong()).map { tid ->
                FareClassDemandEngine.TrainSnapshot(id = tid, fareClass = rng.pick(typeFarePool))
            }
            val ownByLine = Array(3) { ArrayList<Long>() }
            val patByLine = Array(3) { ArrayList<Long>() }
            for (tr in trains) {
                val pick = rng.below(7)
                if (pick < 3) ownByLine[pick].add(tr.id)
                else if (pick < 6) patByLine[pick - 3].add(tr.id)
            }
            val lines = (0 until 3).map { idx ->
                FareClassDemandEngine.LineSnapshot.of(
                    id = idx + 1L,
                    trains = ownByLine[idx],
                    patternTrains = listOf(patByLine[idx]),
                )
            }
            val world = FareClassDemandEngine.World(accountsMode = mode, lines = lines, trains = trains)
            val keeps = FareClassDemandEngine.fareClassKeeps(world)
            val fcs = (1L..4L).joinToString(",") { "${FareClassDemandEngine.fareClass(world, it)}" }
            val ks = keeps.keys.sorted().joinToString(",") { "$it=${keeps.getValue(it)}" }
            val keptSamples = listOf(-5L, 0L, 1L, 7L, 100L, 999L, 100_000L).joinToString(",") { t ->
                "${FareClassDemandEngine.fareClassKept(t, 1L, keeps)}"
            }
            out += "FCW$wIdx:fcs=[$fcs]:keeps=[$ks]:kept=[$keptSamples]"
        }

        assertEquals(619, out.size)
        assertEquals("750289ab2f1ac1957249c60676b7078cb7cc61133a01cf3dfd9fa4d7c8657664", sha256Lines(out))
    }

    // endregion
}
