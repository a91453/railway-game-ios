package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2187: 1:1 Android ports of the freight and of what passengers meet
 * besides the trains, completing `Freight/` (2/2).
 *
 * - `Freight/Freight.swift` -> [FreightEngine] (on decision 2140's [ExpressCargoYard] and its kin)
 * - `Passenger/Airport.swift` -> [AirportEngine]
 * - `Passenger/Boarding.swift` -> [BoardingEngine]
 * - `Passenger/Coach.swift` -> [CoachEngine]
 * - `Passenger/Weather.swift` -> [WeatherEngine]
 *
 * 1. All five Swift files are SHA-256 locked (comments and whitespace
 *    stripped), and the constants, enums and tables are read out of them;
 * 2. cases worked by hand, the ones of iOS's own tests among them;
 * 3. five sweeps over random worlds whose lines an unmodified
 *    `Sources/GameCore/` (Swift 6.4.4) wrote, matched by count and SHA-256.
 */
class FreightAndPassengerAuxEnginesTest {
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun bare(source: String): String = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun refused(message: String, block: () -> Unit) {
        assertEquals(message, assertThrows(MultiRegionDecodingException::class.java) { block() }.message)
    }

    private fun traps(block: () -> Unit) {
        assertThrows(ArithmeticException::class.java) { block() }
    }

    // region 1. Source locks, constants, enums and tables

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "Freight/Freight.swift" to "43b352f0a682b639a01aefa1d1fcc5b8ec669a8ec7c217b28596b268cdf5ece0",
            "Passenger/Airport.swift" to "3d7f2aee6bba81c2c1b493269c63811bd13a7e96cd9b944d1a6f81ce0b51c1bf",
            "Passenger/Boarding.swift" to "5f5f4ad083fb76448483a44071cfc9be2162356f8cc17c429c5058f47317a31f",
            "Passenger/Coach.swift" to "9fb0e28cfd772684282561702ae2b1a215f66260b798bf88ac8dec4ed355eb3c",
            "Passenger/Weather.swift" to "b333c1262618b8e190987b3c3c2faf662b028392dec228af5a59d365aaedfd64",
        )
        for ((path, expected) in locks) {
            assertEquals("$path changed: carry the change over to Kotlin, then update this lock", expected, sha256(bare(swift(path))))
        }
    }

    /** The whole number a `static let` of [source] is written as. */
    private fun constant(source: String, name: String): Long =
        Regex("""static let $name(?:: \w+)? = ([\d_]+)\n""").find(source)!!.groupValues[1].replace("_", "").toLong()

    private fun numbers(text: String): List<Long> = Regex("""\d[\d_]*""").findAll(text).map { it.value.replace("_", "").toLong() }.toList()

    private fun cases(block: String): List<String> = Regex("""case (\w+)\n""").findAll(block).map { it.groupValues[1] }.toList()

    @Test
    fun constantsMatchSwift() {
        fun check(path: String, vararg values: Pair<String, Number>) {
            val source = swift(path)
            for ((name, value) in values) assertEquals("$path $name", constant(source, name), value.toLong())
        }
        check(
            "Freight/Freight.swift",
            "tonsPerCar" to FreightEngine.TONS_PER_CAR,
            "facilityCost" to FreightEngine.FACILITY_COST.amount,
            "stockLimit" to FreightEngine.STOCK_LIMIT,
            "milliTonsPerJobDay" to FreightEngine.MILLI_TONS_PER_JOB_DAY,
            "portTonsPerDay" to FreightEngine.PORT_TONS_PER_DAY,
            "centsPerTonKilometre" to FreightEngine.CENTS_PER_TON_KILOMETRE,
            "materialsLimit" to FreightEngine.MATERIALS_LIMIT,
            "localMaterialsPerDay" to FreightEngine.LOCAL_MATERIALS_PER_DAY,
            "importedMaterialsPerDay" to FreightEngine.IMPORTED_MATERIALS_PER_DAY,
            "floorPerTon" to FreightEngine.FLOOR_PER_TON,
            "shortGrowthDivisor" to FreightEngine.SHORT_GROWTH_DIVISOR,
            "ampleMaterialsThreshold" to FreightEngine.AMPLE_MATERIALS_THRESHOLD,
            "ampleGrowthBonusPercent" to FreightEngine.AMPLE_GROWTH_BONUS_PERCENT,
            "exportPricePerTon" to FreightEngine.EXPORT_PRICE_PER_TON.amount,
            "exportTonsPerDay" to FreightEngine.EXPORT_TONS_PER_DAY,
            "storageRentPerTonDay" to FreightEngine.STORAGE_RENT_PER_TON_DAY.amount,
            "accrualUnit" to FreightEngine.ACCRUAL_UNIT,
        )
        val freight = swift("Freight/Freight.swift")
        assertTrue(freight.contains("static let catchmentRadius: Int64 = 2 * Land.catchmentRadius"))
        assertEquals(2L * CityLand.CATCHMENT_RADIUS, FreightEngine.CATCHMENT_RADIUS)
        assertTrue(freight.contains("static let storageFreeTons: Int64 = materialsLimit * 6 / 10"))
        assertEquals(3_000L, FreightEngine.STORAGE_FREE_TONS)
        assertTrue(freight.contains("static let maximumTons: Int64 = 1 << 40"))
        assertEquals(1L shl 40, FreightEngine.MAXIMUM_TONS)
        assertTrue(freight.contains("materials(forFloors: BuildingDensity.d1.floors)"))
        assertEquals(FreightEngine.materials(CityBuildingDensity.D1.floors), FreightEngine.NEW_CELL_MATERIALS)

        check(
            "Passenger/Airport.swift",
            "maximumAirports" to AirportEngine.MAXIMUM_AIRPORTS,
            "maximumDestinations" to AirportEngine.MAXIMUM_DESTINATIONS,
            "maximumRunwayMetres" to AirportEngine.MAXIMUM_RUNWAY_METRES,
            "ridersPerThousand" to AirportEngine.RIDERS_PER_THOUSAND,
            "residentsPerRider" to AirportEngine.RESIDENTS_PER_RIDER,
            "busiestStations" to AirportEngine.BUSIEST_STATIONS,
            "railBonus" to AirportEngine.RAIL_BONUS,
        )
        check("Passenger/Tourism.swift", "outsideWeight" to AirportEngine.OUTSIDE_WEIGHT)
        val shape = swift("Passenger/Airport.swift").substringAfter("static let flightShape: [Int64] = [").substringBefore("]")
        assertEquals(numbers(shape), AirportEngine.FLIGHT_SHAPE)

        check(
            "Passenger/Coach.swift",
            "maximumStops" to CoachEngine.MAXIMUM_STOPS,
            "maximumLinks" to CoachEngine.MAXIMUM_LINKS,
            "passengersPerCoach" to CoachEngine.PASSENGERS_PER_COACH,
            "ridersPerThousand" to CoachEngine.RIDERS_PER_THOUSAND,
            "cap" to CoachEngine.CAP,
            "moneyPerMinute" to CoachEngine.MONEY_PER_MINUTE,
            "longestWait" to CoachEngine.LONGEST_WAIT,
            "noneAt" to CoachEngine.NONE_AT,
            "allAt" to CoachEngine.ALL_AT,
        )
        val coach = swift("Passenger/Coach.swift")
        assertTrue(coach.contains("static let serviceMinutes: Int64 = 16 * 60"))
        assertEquals(960L, CoachEngine.SERVICE_MINUTES)
        assertTrue(coach.contains("static let residentsPerRider: Int64 = AirportRules.residentsPerRider"))
        assertTrue(coach.contains("static let busiestStations = AirportRules.busiestStations"))
        assertEquals(AirportEngine.RESIDENTS_PER_RIDER, CoachEngine.RESIDENTS_PER_RIDER)
        assertEquals(AirportEngine.BUSIEST_STATIONS, CoachEngine.BUSIEST_STATIONS)

        check(
            "Passenger/Boarding.swift",
            "ratedCapacityPerCar" to BoardingEngine.RATED_CAPACITY_PER_CAR,
            "capacityPerCar" to BoardingEngine.CAPACITY_PER_CAR,
        )
        check("Passenger/PassengerRoutes.swift", "minimumChangeSeconds" to BoardingEngine.MINIMUM_CHANGE_SECONDS)

        check(
            "Passenger/Weather.swift",
            "calmDays" to WeatherEngine.CALM_DAYS,
            "fuelCalmDays" to WeatherEngine.FUEL_CALM_DAYS,
            "typhoonSlots" to WeatherEngine.TYPHOON_SLOTS,
            "metresPerDegree" to WeatherEngine.METRES_PER_DEGREE,
        )
        assertTrue(swift("Passenger/Weather.swift").contains("static let typhoonSeason: ClosedRange<Int64> = 180...299"))
        assertEquals(180L..299L, WeatherEngine.TYPHOON_SEASON)
    }

    @Test
    fun enumsAndWeatherTablesMatchSwift() {
        val freight = swift("Freight/Freight.swift")
        assertEquals(cases(freight.substringAfter("enum CargoKind").substringBefore("static func")), ExpressCargoKind.entries.map { it.rawValue })

        val weather = swift("Passenger/Weather.swift")
        assertEquals(
            cases(weather.substringAfter("public enum Weather").substringBefore("var drop")),
            WeatherEngine.Weather.entries.map { it.rawValue },
        )
        for (kind in WeatherEngine.Weather.entries) assertTrue(weather.contains("case .${kind.rawValue}: ${kind.drop}\n"))

        fun months(text: String): List<WeatherEngine.MonthChance> =
            Regex("""\((\d+), (\d+)\)""").findAll(text).map { WeatherEngine.MonthChance(it.groupValues[1].toLong(), it.groupValues[2].toLong()) }.toList()
        assertEquals(months(weather.substringAfter("static let monthlyRain").substringBefore("\n    ]\n")), WeatherEngine.MONTHLY_RAIN)

        val countries = weather.substringAfter("static let countryRain").substringBefore("\n    ]\n")
        val rain = Regex(""""(\w\w)": \[(.*?)\n {8}]""", RegexOption.DOT_MATCHES_ALL).findAll(countries)
            .associate { it.groupValues[1] to months(it.groupValues[2]) }
        assertEquals(setOf("HK", "JP", "FI"), rain.keys)
        assertEquals(rain, WeatherEngine.COUNTRY_RAIN)

        val listed = weather.substringAfter("static let weatherStations").substringBefore("\n    ]\n")
        val station = Regex(
            """WeatherStation\(name: "(.+?)", latitude: ([\d_]+), longitude: ([\d_]+), months: \[(.*?)]\)""", RegexOption.DOT_MATCHES_ALL,
        )
        val stations = Regex(""""(\w\w)": \[(.*?)\n {8}]""", RegexOption.DOT_MATCHES_ALL).findAll(listed).associate { country ->
            country.groupValues[1] to station.findAll(country.groupValues[2]).map {
                val (name, latitude, longitude, months) = it.destructured
                WeatherEngine.WeatherStation(name, numbers(latitude).single(), numbers(longitude).single(), months(months))
            }.toList()
        }
        assertEquals(mapOf("TW" to 19, "JP" to 4), stations.mapValues { it.value.size })
        assertEquals(stations, WeatherEngine.WEATHER_STATIONS)
        assertTrue((rain.values + stations.values.flatten().map { it.months }).all { it.size == 12 })

        val reached = weather.substringAfter("static let typhoonCountries: Set<String> = [").substringBefore("]")
        assertEquals(Regex(""""(\w+)"""").findAll(reached).map { it.groupValues[1] }.toSet(), WeatherEngine.TYPHOON_COUNTRIES)
    }

    /** The words a save is refused with, and a world found wrong with, are Swift's own. */
    @Test
    fun problemsAreWordedAsSwiftWordsThem() {
        val sources = mapOf(
            // Decision 2140 reads the yards and the loads.
            "Freight/Freight.swift" to listOf("FreightEngine", "ExpressCargoEngine"),
            "Passenger/Boarding.swift" to listOf("BoardingEngine"),
            "Passenger/Coach.swift" to listOf("CoachEngine"),
            "Passenger/Airport.swift" to listOf("AirportEngine"),
        )
        fun words(source: String): Set<String> = Regex(""""([A-Z][^"\n]*\.)"""").findAll(source.replace(Regex("""\n\s*///?.*"""), ""))
            .map { it.groupValues[1].replace(Regex("""\\\([^)]*\)|\$\{[^}]*}|\$[A-Za-z_]+"""), "#") }.toSet()
        for ((path, engines) in sources) {
            val kotlin = engines.joinToString("\n") {
                StringsAndWiringTestSources.repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$it.kt").readText()
            }.replace(Regex(""""\s*\+\s*""""), "")
            val expected = words(swift(path))
            assertTrue(path, expected.size >= 5)
            assertEquals("$path: worded otherwise", emptySet<String>(), expected - words(kotlin))
        }
    }

    // endregion

    // region 2. Cases worked by hand

    @Test
    fun freightPaysByTheTonAndTheKilometre() {
        val kilometre = 1_000L * WorldCoordinate.UNITS_PER_METRE
        // 40 t over 10 km: 400 t-km at NT$15.
        assertEquals(600_000L, FreightEngine.fare(40L, 10L * kilometre).amount)
        // 40 t over 64 m: 3,840 cents, to the nearest dollar.
        assertEquals(3_800L, FreightEngine.fare(40L, 4_096L).amount)
        assertEquals(100L, FreightEngine.fare(1L, 4_096L).amount)
        assertEquals(0L, FreightEngine.fare(1L, 1_024L).amount)
        traps { FreightEngine.fare(Long.MAX_VALUE, 2L) }
        // Nothing for the 3,000 t kept free, NT$10 a ton past them.
        assertEquals(0L, FreightEngine.storageRent(3_000L).amount)
        assertEquals(1_000L, FreightEngine.storageRent(3_001L).amount)
        // A quarter more, and always one more at least.
        assertEquals(listOf(0L, 0L, 2L, 5L, 125L), listOf(-4L, 0L, 1L, 4L, 100L).map(FreightEngine::ampleGrowthRate))
    }

    private val m = WorldCoordinate.UNITS_PER_METRE

    /** Two yards 10 km apart, a freight line between them and its one-car train at the first, loaded with [group]. */
    private fun haul(group: ExpressCargoGroup, outside: Boolean = false, climb: Long = 0L): FreightEngine.World = FreightEngine.World(
        freight = FreightEngine.State(
            facilities = listOf(ExpressCargoYard(1L), ExpressCargoYard(2L, stock = 60L)),
            loads = listOf(ExpressCargoTrainLoad(1L, listOf(group))),
            produced = group.tons + 60L,
            buildingMaterials = true,
        ),
        now = GameTime(10L * 3_600L),
        accounts = CompanyAccounts(EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO),
        stations = listOf(
            FreightEngine.Station(1L, CatalogPlanPoint(0L, 0L)),
            FreightEngine.Station(2L, CatalogPlanPoint(10_000L * m, 0L), isOutsideConnection = outside),
        ),
        lines = listOf(FreightEngine.Line(1L, isFreight = true, trains = listOf(1L))),
        trains = listOf(FreightEngine.Train(1L, cars = 1L, calls = listOf(1L, 2L, 1L))),
        climbPermille = { _, _ -> climb },
    )

    @Test
    fun aTrainLetsOffWhatItBroughtAndTakesOnWhatWaits() {
        val (world, moved) = FreightEngine.exchangeCargo(haul(ExpressCargoGroup(1L, tons = 30L)), 0, 1)
        val freight = world.freight!!
        // 30 t off, 40 t on: the larger sets how long it takes.
        assertEquals(40L, moved)
        assertEquals(listOf(ExpressCargoTrainLoad(1L, listOf(ExpressCargoGroup(2L, tons = 40L)))), freight.loads)
        assertEquals(20L, freight.facilities[1].stock)
        // 300 t-km at NT$15.
        assertEquals(450_000L, freight.pendingRevenue.amount)
        assertEquals(30L, freight.delivered)
        assertTrue(freight.isConserved)
        // A climb of a tenth is a tenth further; the last stop takes nothing on.
        val climbed = FreightEngine.exchangeCargo(haul(ExpressCargoGroup(1L, tons = 30L), climb = 100L), 0, 1).world
        assertEquals(495_000L, climbed.freight!!.pendingRevenue.amount)
        assertEquals(0L, FreightEngine.exchangeCargo(haul(ExpressCargoGroup(1L, tons = 30L)), 0, 2).moved)
        // A train of no freight line exchanges no cargo at all, one running empty none.
        val base = haul(ExpressCargoGroup(1L, tons = 30L))
        assertNull(FreightEngine.exchangeCargo(base.copy(lines = base.lines.map { it.copy(isFreight = false) }), 0, 1).moved)
        assertEquals(0L, FreightEngine.exchangeCargo(base.copy(trains = base.trains.map { it.copy(isDeadheading = true) }), 0, 1).moved)
    }

    @Test
    fun anOutsideConnectionBuysUpToTheDaysTonsAndTheRestOfTheMaterialsStay() {
        val brought = haul(ExpressCargoGroup(1L, ExpressCargoKind.MATERIALS, tons = 30L), outside = true)
        val nearlyDone = brought.copy(freight = brought.freight!!.copy(exportedToday = FreightEngine.EXPORT_TONS_PER_DAY - 10L))
        val freight = FreightEngine.exchangeCargo(nearlyDone, 0, 1).world.freight!!
        // Ten tons sold at NT$120, the other twenty stored.
        assertEquals(120_000L, freight.pendingExport.amount)
        assertEquals(10L, freight.exported)
        assertEquals(FreightEngine.EXPORT_TONS_PER_DAY, freight.exportedToday)
        assertEquals(listOf(FreightEngine.StationMaterials(2L, tons = 20L, byTrain = 20L)), freight.materials)
        assertEquals(30L, freight.delivered)
        // The hour pays the fares and the sales, and midnight opens a new day.
        val hour = FreightEngine.exchangeCargo(nearlyDone, 0, 1).world
        val midnight = FreightEngine.tick(hour, GameTime(86_400L))
        assertEquals(listOf(LedgerEntry.Kind.HOURLY_FREIGHT, LedgerEntry.Kind.HOURLY_EXPORT), midnight.accounts.entries.map { it.kind })
        assertEquals(450_000L + 120_000L, midnight.economy.balance.amount)
        assertEquals(0L, midnight.freight!!.exportedToday)
        assertEquals(0L, midnight.freight.pendingRevenue.amount)
    }

    @Test
    fun materialsByTrainPushOutThoseByRoadAndAreUsedFirst() {
        val full = FreightEngine.State(buildingMaterials = true).storeMaterials(FreightEngine.MATERIALS_LIMIT + 7L, 3L)
        assertEquals(FreightEngine.MATERIALS_LIMIT, full.kept)
        assertEquals(7L, full.state.materialsLost)
        val pushed = full.state.storeMaterials(400L, 3L, byTrain = true)
        assertEquals(400L, pushed.kept)
        assertEquals(listOf(FreightEngine.StationMaterials(3L, FreightEngine.MATERIALS_LIMIT, 400L)), pushed.state.materials)
        assertEquals(407L, pushed.state.materialsLost)
        assertEquals(listOf(FreightEngine.StationMaterials(3L, 4_500L, 0L)), pushed.state.useMaterials(500L, 3L).materials)
        assertEquals(emptyList<FreightEngine.StationMaterials>(), pushed.state.useMaterials(5_000L, 3L).materials)
        // A total stops at the most a save holds.
        val counted = FreightEngine.State(lost = FreightEngine.MAXIMUM_TONS - 1L).count(5L, FreightEngine.Total.LOST)
        assertEquals(FreightEngine.MAXIMUM_TONS, counted.lost)
    }

    /** The place riders share out from is station 2 and home, station 1, has [residents]. */
    private fun network(residents: Long, trips: Long? = 10_000L) = AirportEngine.RiderNetwork(
        candidates = listOf(AirportEngine.Candidate(1L, false, residents), AirportEngine.Candidate(2L, false, 0L)),
        servingStation = { 2L },
        dailyTrips = { trips },
        reaches = { _, _ -> true },
    )

    /** iOS's own case (`AirportTests`): 150 flights and 16,000 passengers a day, home 10,000 trips and nobody living there yet. */
    @Test
    fun anAirportSendsRidersAndDrawsFlights() {
        val airport = AirportEngine.Airport(1L, "機場", "Airport", CatalogPlanPoint(500L, 500L), 16_000L, 150L)
        val world = AirportEngine.setAirports(AirportEngine.World(), listOf(airport, airport.copy(dailyFlights = 0L))).world
        assertEquals(listOf(airport), world.airports)
        // Monday.
        val monday = (0L..6L).first { StationDemandEngine.weekday(it) == 1 }
        val day = AirportEngine.days(world, network(0L), monday).single()
        assertEquals(1_140L, day.ridersAtMost)
        assertEquals(166L, day.ridersTo)
        assertEquals(166L, day.ridersFrom)
        assertEquals(142L * 1_029L / 1_000L, day.flights)
        assertEquals(15_200L * 1_029L / 1_000L, day.passengers)
        assertEquals(day.flights, day.landings.sum() + day.takeOffs.sum())
        val counted = AirportEngine.closeDay(world, network(0L), monday, hasAirRoutes = false)!!.world.airports.single()
        assertEquals(listOf(332L, 146L, 15_640L), listOf(counted.yesterdayRiders, counted.yesterdayFlights, counted.yesterdayPassengers))
        // A city big enough sends all who want the train, and draws a fifth more flights.
        val busy = AirportEngine.days(world, network(1_000_000L), monday).single()
        assertEquals(1_140L, busy.ridersTo)
        assertEquals(142L * 1_200L / 1_000L, busy.flights)
        // The day before the first is not counted, nor a map without airports, but for the air routes.
        assertNull(AirportEngine.closeDay(world, network(0L), -1L, hasAirRoutes = true))
        assertNull(AirportEngine.closeDay(AirportEngine.World(), network(0L), monday, hasAirRoutes = false))
        assertEquals(emptyList<AirportEngine.Day>(), AirportEngine.closeDay(AirportEngine.World(), network(0L), monday, hasAirRoutes = true)!!.days)
        traps { AirportEngine.countDay(world, network(0L), airport.copy(dailyPassengers = Long.MAX_VALUE), monday) }
        // Swift stops here too: a destination may weigh 2^50, which 40,000 passengers cannot be shared by.
        fun bound(yearly: Long) = airport.copy(
            dailyPassengers = 40_000L, destinations = List(2) { AirportEngine.Destination("B$it", "B$it", it == 1, yearly, 1L) },
        )
        assertEquals(2, AirportEngine.countDay(world, network(0L), bound(1L shl 45), monday).day.departures.size)
        assertNull(AirportEngine.problem(AirportEngine.World(airports = listOf(bound(1L shl 50)))))
        traps { AirportEngine.countDay(world, network(0L), bound(1L shl 50), monday) }
    }

    @Test
    fun aRunwayTakesTheAircraftItIsLongEnoughFor() {
        val airport = AirportEngine.Airport(1L, "A", "A", CatalogPlanPoint(0L, 0L), 1L, 1L)
        assertTrue(airport.takes(2_500L))
        assertTrue(airport.copy(longestRunwayMetres = 1_800L).takes(1_800L))
        assertFalse(airport.copy(longestRunwayMetres = 1_799L).takes(1_800L))
        assertThrows(IllegalArgumentException::class.java) { AirportEngine.flightsByHour(10L, 9L, 8L) }
    }

    /** iOS's own cases (`CoachTests`). */
    @Test
    fun coachesTakeTripsAndBringRiders() {
        assertEquals(listOf(30L, 30L, 5L), listOf(0L, 4L, 96L).map(CoachEngine::waitMinutes))
        assertEquals(listOf(0L, 62L, 125L, 250L, 250L), listOf(70L, 85L, 100L, 130L, 500L).map { CoachEngine.share(it, 100L) })
        val link = CoachEngine.Link(2L, dailyCoaches = 96L, minutes = 20L, fare = 50L)
        assertEquals(35L, link.cost)
        val hours = List(24) { if (it in 6..21) 1L else 0L }
        val foot = CoachEngine.Stop(1L, "腳", CatalogPlanPoint(10L, 10L), 96L, 6_000L, hours, listOf(link, link.copy(to = 1L), link.copy(to = 3L)))
        val off = foot.copy(point = CatalogPlanPoint(-1L, 0L), links = emptyList())
        val far = foot.copy(name = "遠", links = listOf(link.copy(to = 1L)))
        // The second is off the map: the third is the second now, and the links go with them.
        val world = CoachEngine.setStops(CoachEngine.World(), listOf(foot, off, far)).world
        assertEquals(listOf(1L, 2L), world.stops.map { it.id })
        assertEquals(listOf(listOf(link)), listOf(world.stops[0].links))
        val monday = (0L..6L).first { StationDemandEngine.weekday(it) == 1 }
        val flows = CivicRiderFlows()
        val day = CoachEngine.addFlows(world.copy(stops = world.stops.take(1)), network(0L), monday, flows).single()
        assertEquals(listOf(96L, 6_000L, 166L, 166L), listOf(day.coaches, day.passengers, day.ridersTo, day.ridersFrom))
        assertEquals(166L, flows.hours(1L, 2L).sum())
        assertEquals(0L, flows.hours(1L, 2L).filterIndexed { hour, _ -> hour !in 6..21 }.sum())
        // What the coaches took is counted only while passengers are routed.
        assertEquals(12L, CoachEngine.tripsTaken(world, PaxJourneyRoutingMode.NETWORK, listOf(5L, 7L)))
        assertEquals(0L, CoachEngine.tripsTaken(world, PaxJourneyRoutingMode.DIRECT, listOf(5L, 7L)))
        assertTrue(CoachEngine.ridesHighSpeed(listOf(1L, 3L), setOf(3L)))
        assertFalse(CoachEngine.ridesHighSpeed(listOf(1L, 2L), setOf(3L)))
    }

    /** What is as near, as heavy or as dear goes to the lower station, or to the coach found first. */
    @Test
    fun tiesGoWhereSwiftSendsThem() {
        val half = CityLand.CELL_LENGTH / 2L
        val row = 40L * CityLand.CELL_LENGTH + half
        val yards = listOf(38L, 42L).mapIndexed { at, column ->
            FreightEngine.Station(at + 1L, CatalogPlanPoint(column * CityLand.CELL_LENGTH + half, row))
        }
        val factory = LandBlockCell(row = 40L, column = 40L, use = LandBlockUse.INDUSTRIAL, residents = 0L, jobs = 100L)
        val city = FreightEngine.World(freight = FreightEngine.State(), stations = yards, land = CityLand(listOf(factory)))
        assertEquals(
            listOf(100L * FreightEngine.MILLI_TONS_PER_JOB_DAY, 0L),
            yards.map { FreightEngine.dailyMilliTons(city, it, yards) },
        )

        // Fourteen stations as big as each other: the twelve lowest share the riders.
        val even = AirportEngine.RiderNetwork(
            candidates = (1L..14L).reversed().map { AirportEngine.Candidate(it, false, 600L) },
            servingStation = { 99L },
            dailyTrips = { 0L },
            reaches = { _, _ -> true },
        )
        assertEquals((1L..12L).map { AirportEngine.Share(it, 10L) }, AirportEngine.shareRiders(even, 99L, 1_000L).to)

        val quick = CoachEngine.Link(2L, dailyCoaches = 96L, minutes = 20L, fare = 50L)
        val slow = quick.copy(minutes = 25L, fare = 25L)
        assertEquals(quick.cost, slow.cost)
        fun stop(id: Long, link: CoachEngine.Link) =
            CoachEngine.Stop(id, "S$id", CatalogPlanPoint(id, 0L), 96L, 6_000L, List(24) { 1L }, listOf(link))
        // The first and the third stop stand at one station, the second at another.
        val stops = listOf(stop(1L, quick), stop(2L, quick.copy(to = 1L)), stop(3L, slow))
        val served = network(0L).copy(servingStation = { if (it.x == 2L) 2L else 1L })
        assertEquals(quick, CoachEngine.rivals(CoachEngine.World(stops = stops), served)[1L]!![2L])
    }

    /** A company that keeps no accounts drops the hour's income; one whose accounts open only now keeps it for the next hour. */
    @Test
    fun theHoursIncomeWaitsForTheAccountsOrIsDropped() {
        val hour = GameTime(3_600L)
        val earned = FreightEngine.World(freight = FreightEngine.State(pendingRevenue = Money(700L), pendingExport = Money(900L)))
        fun left(accounts: CompanyAccounts): List<Long> {
            val after = FreightEngine.tick(earned.copy(accounts = accounts), hour)
            assertEquals(0L, after.economy.balance.amount)
            assertEquals(emptyList<LedgerEntry>(), after.accounts.entries)
            return listOf(after.freight!!.pendingRevenue.amount, after.freight.pendingExport.amount)
        }
        assertEquals(listOf(0L, 0L), left(CompanyAccounts()))
        assertEquals(listOf(700L, 900L), left(CompanyAccounts(EconomyMode.MANAGEMENT, openedAt = hour)))
    }

    /** Swift's strings are equal when they read the same, however their accents are written; so is a kept name. */
    @Test
    fun namesAreMatchedAsSwiftMatchesThem() {
        val composed = AirportEngine.Airport(1L, "Caf\u00e9", "x", CatalogPlanPoint(5L, 5L), 10L, 10L, yesterdayRiders = 7L)
        val world = AirportEngine.World(airports = listOf(composed))
        val change = AirportEngine.setAirports(world, listOf(composed.copy(name = "Cafe\u0301", yesterdayRiders = 0L)))
        assertFalse(change.invalidatesPassengerPlan)
        assertEquals(world, change.world)
        val moved = AirportEngine.setAirports(world, listOf(composed.copy(point = CatalogPlanPoint(6L, 5L))))
        assertTrue(moved.invalidatesPassengerPlan)
        assertEquals(0L, moved.world.airports.single().yesterdayRiders)
    }

    @Test
    fun savesOfAirportsAndCoachStopsAreRefusedAsOnIos() {
        fun airport(text: String) = AirportEngine.Airport.fromJson(MultiRegionJson.parse(text))
        val least = """"id":1,"name":"A","englishName":"B","x":3,"y":4,"dailyPassengers":5,"dailyFlights":6"""
        assertEquals(AirportEngine.Airport(1L, "A", "B", CatalogPlanPoint(3L, 4L), 5L, 6L), airport("{$least}"))
        assertEquals("""{"dailyFlights":6,"dailyPassengers":5,"englishName":"B","id":1,"name":"A","x":3,"y":4}""", json(airport("{$least}")))
        val place = airport("""{$least,"destinations":[{"passengers":9}],"runway":null}""").destinations.single()
        assertEquals(AirportEngine.Destination("", "", false, 9L, 0L), place)
        assertTrue(place.isRest)
        for (bad in listOf("""{"id":1}""", """{$least,"firstHour":"6"}""", """{$least,"destinations":[{}]}""")) assertNull(reads { airport(bad) })

        fun stop(links: String) = CoachEngine.Stop.fromJson(
            MultiRegionJson.parse(""""id":1,"name":"A","x":3,"y":4,"dailyCoaches":5,"dailyPassengers":6,"hours":[1],"links":$links""".let { "{$it}" }),
        )
        assertEquals(listOf(CoachEngine.Link(2L, 9L, 8L, 7L)), stop("[2,9,8,7]").links)
        assertEquals(emptyList<CoachEngine.Link>(), stop("null").links)
        refused("A coach stop's links are four numbers each.") { stop("[2,9,8]") }
    }

    @Test
    fun savesOfRidersAreRefusedAsOnIos() {
        fun riders(groups: String) = BoardingEngine.TrainRiders.fromJson(MultiRegionJson.parse("""{"train":4,"groups":[$groups]}"""))
        fun group(origin: Int, destination: Int, count: Int) = """{"origin":$origin,"destination":$destination,"count":$count}"""
        assertEquals(3L, riders("${group(1, 2, 1)},${group(1, 3, 2)}").count)
        refused("A train without riders is not saved.") { riders("") }
        refused("A riding group has 1 to a full train's passengers.") { riders(group(1, 2, 0)) }
        assertEquals(5_632L, riders(group(1, 2, 5_632)).count)
        refused("A riding group has 1 to a full train's passengers.") { riders(group(1, 2, 5_633)) }
        refused("A riding group rides to another station.") { riders(group(2, 2, 1)) }
        refused("Riding groups must be ordered by origin and destination, without duplicate journeys.") {
            riders("${group(1, 3, 1)},${group(1, 2, 1)}")
        }
        fun planned(line: Int) = """{"origin":1,"destination":2,"count":1,"journey":{"origin":1,"destination":2,"current":0,"legs":[""" +
            """{"line":$line,"direction":"outbound","from":1,"to":2}]}}"""
        assertEquals(2L, riders("${planned(1)},${planned(2)}").count)
        refused("A train must not repeat a riding journey.") { riders("${planned(1)},${planned(2)},${planned(1)}") }
        refused("A riding group's current journey leg must match its train destination.") {
            riders(planned(1).replaceFirst("\"destination\":2", "\"destination\":3"))
        }
    }

    /** A line of three stations and its one-car train at the first, with 300 waiting for the second and 100 for the third. */
    private fun platform(): BoardingEngine.World {
        val out = PassengerTrip(1L, PaxJourneyDirection.OUTBOUND)
        return BoardingEngine.World(
            passengers = listOf(
                StationPassengers(1L).with(demand = StationDemand(SubsidiaryDemandKind.OFFICE, 900L))
                    .release(300L, 2L, out, GameTime.ZERO).release(100L, 3L, out, GameTime.ZERO),
            ),
            trains = listOf(
                BoardingEngine.Train(
                    7L, listOf(1L, 2L, 3L, 2L, 1L).mapIndexed { at, station -> BoardingEngine.Call(station, at == 2) },
                    ServiceDwellExecution.WaitingAtStop(0), ratedCapacity = 320L, capacity = 352L,
                ),
            ),
            lines = listOf(BoardingEngine.Line(1L, listOf(1L, 2L, 3L), trains = listOf(7L))),
            stations = (1L..3L).map { BoardingEngine.Station(it) },
            operations = OperationsWorld(
                accounts = CompanyAccounts(EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO),
                stations = (1L..3L).map { OperationsStation(it, CatalogPlanPoint(it * 1_000L * m, 0L)) },
                economyDepth = EconomyDepth(seed = 1u, regionMultiplier = 1_000L, startedDay = 0L),
            ),
            hasCityRequests = true,
        )
    }

    @Test
    fun theFarthestBoardFirstAndTheRestAreRefused() {
        val boarded = BoardingEngine.exchangePassengers(platform(), 0, 0)
        assertEquals(352L, boarded.moved)
        assertEquals(
            listOf(BoardingEngine.RidingGroup(1L, 2L, 252L), BoardingEngine.RidingGroup(1L, 3L, 100L)),
            BoardingEngine.riders(boarded.world, 7L),
        )
        assertEquals(48L, boarded.world.passengers.single().waitingCount)
        assertEquals(
            listOf(BoardingEngine.Event.TripCredit(7L, Money.ZERO, 352L), BoardingEngine.Event.FeederRiders(352L, 1L)),
            boarded.events,
        )
        assertEquals(352L, boarded.world.operations.accounts.pending.fareTrips)
        assertNull(BoardingEngine.riderProblem(boarded.world))

        val left = BoardingEngine.serve(boarded.world, 7L, 0, distance = 64_000L)
        assertEquals(48L, left.world.passengers.single().refused)
        assertEquals(1L, left.world.operations.accounts.pending.departures)
        assertEquals(listOf(BoardingEngine.Event.RequestCall(1L), BoardingEngine.Event.ContractDeparture(7L, 0, 1L)), left.events)

        // At the second those for it get off, and the third is where the direction ends.
        val second = BoardingEngine.exchangePassengers(left.world, 0, 1)
        assertEquals(252L, second.moved)
        assertEquals(252L, second.world.passengers.single().arrived)
        assertEquals(listOf(BoardingEngine.Event.FeederRiders(252L, 2L)), second.events)
        assertEquals(2, BoardingEngine.directionEnd(second.world, second.world.trains[0], 1))
        assertEquals(3..4, BoardingEngine.callsAhead(second.world, second.world.trains[0], 2))
        val closed = second.world.copy(stations = second.world.stations.map { it.copy(allowsService = it.id != 3L) })
        assertEquals(100L, BoardingEngine.exchangePassengers(closed, 0, 2).world.passengers.single().abandoned)
    }

    @Test
    fun ridersLeaveATrainThatCarriesCargo() {
        val boarded = BoardingEngine.exchangePassengers(platform(), 0, 0).world
        val outcome = BoardingEngine.exchangePassengers(boarded, 0, 1, cargo = 40L)
        assertEquals(40L, outcome.moved)
        assertEquals(emptyList<BoardingEngine.TrainRiders>(), outcome.world.riders)
        assertEquals(352L, outcome.world.passengers.single().abandoned)
        assertEquals(emptyList<BoardingEngine.Event>(), outcome.events)
    }

    /** Those who change wait for the next train once the change or the walk has passed, and leave when there is no next train. */
    @Test
    fun aChangeWaitsForTheWalkAndAnOverlongOneIsLost() {
        val first = PaxJourneyLeg(1L, null, PaxJourneyDirection.OUTBOUND, 1L, 2L)
        fun changing(next: PaxJourneyLeg, now: Long = 1_000L, edit: (BoardingEngine.World) -> BoardingEngine.World = { it }): StationPassengers? {
            val base = platform()
            val journey = PaxJourney.of(1L, listOf(first, next))!!
            val world = base.copy(
                passengers = listOf(StationPassengers(1L).with(released = 5L)),
                riders = listOf(BoardingEngine.TrainRiders(7L, emptyList()).adding(5L, 1L, 2L, journey)),
                lines = base.lines + BoardingEngine.Line(2L, listOf(2L, 3L, 4L)),
                stations = base.stations + BoardingEngine.Station(4L),
                operations = base.operations.copy(clock = GameTime(now)),
                platformChangeSeconds = { _, _ -> 200L },
                walkSeconds = { from, to -> if (from == 2L && to == 3L) 90L else null },
            )
            return BoardingEngine.exchangePassengers(edit(world), 0, 1).world.let { after ->
                assertEquals(if (after.passengers.size == 1) 5L else 0L, after.passengers[0].abandoned)
                after.passengers.getOrNull(1)
            }
        }
        val here = PaxJourneyLeg(2L, null, PaxJourneyDirection.OUTBOUND, 2L, 4L)
        assertEquals(1_200L, changing(here)!!.waiting.single().readyAt!!.seconds)
        // Another train of the same line at the same station needs no time; a short walk takes the least change.
        assertEquals(1_000L, changing(here.copy(line = 1L, pattern = 0L, to = 3L))!!.waiting.single().readyAt!!.seconds)
        val walked = changing(here.copy(from = 3L))!!
        assertEquals(3L to 1_120L, walked.station to walked.waiting.single().readyAt!!.seconds)
        assertNull(changing(here.copy(from = 4L, to = 3L)))
        assertNull(changing(here) { it.copy(isServed = { false }) })
        assertNull(changing(here) { world -> world.copy(lines = world.lines.map { it.copy(isFreight = it.id == 2L) }) })
        // A change past the end of time is a trip given up, as in Swift, not a trap.
        assertNull(changing(here, now = Long.MAX_VALUE - 100L))
    }

    @Test
    fun aWorldWithoutDisruptionsHasClearWeatherAndAWarmMapItsOwn() {
        val calm = WeatherEngine.World()
        assertEquals(WeatherEngine.Weather.CLEAR, WeatherEngine.weather(calm, 500L))
        assertEquals(0L, WeatherEngine.weatherDrop(calm, 500L))
        assertEquals(1_000L, WeatherEngine.weatherMultiplier(calm))
        assertEquals(emptyList<WeatherEngine.Typhoon>(), WeatherEngine.typhoons(calm, 500L))
        // The cosine of the equator, of 60 degrees (Bhaskara's is exact there) and of the poles.
        assertEquals(listOf(1_000L, 500L, 0L), listOf(0L, 600_000_000L, 900_000_000L).map(WeatherEngine::cosineThousandths))
        // Seven tenths left of a trip whose worse end a typhoon blows over, rounded half up.
        assertEquals(4L, WeatherEngine.typhoonTrips(5L, 1L, 2L, mapOf(1L to 900L, 2L to 700L)))
        assertEquals(5L, WeatherEngine.typhoonTrips(5L, 3L, 4L, mapOf(1L to 900L)))
        val storm = WeatherEngine.Typhoon(1L, 3L, 5L, CatalogPlanPoint(0L, 0L), 5L, 800L)
        assertEquals(listOf(false, true, true, false), (2L..5L).map(storm::isActive))
        assertTrue(storm.covers(CatalogPlanPoint(3L, 4L)))
        assertFalse(storm.covers(CatalogPlanPoint(4L, 4L)))
        traps { storm.covers(CatalogPlanPoint(Long.MAX_VALUE, 0L)) }
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps

    private class SplitMix64(private var state: ULong) {
        fun next(): ULong {
            state += 0x9e3779b97f4a7c15uL
            var z = state
            z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
            z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
            return z xor (z shr 31)
        }

        fun int(bound: Long): Long = (next() % bound.toULong()).toLong()

        fun oneIn(n: Long): Boolean = int(n) == 0L

        fun <T> pick(list: List<T>): T = list[int(list.size.toLong()).toInt()]
    }

    private class Digest {
        private val md = MessageDigest.getInstance("SHA-256")
        private var count = 0

        fun add(line: String) {
            count += 1
            md.update(line.encodeToByteArray())
            md.update(10)
        }

        val result: String get() = "$count " + md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun json(value: MultiRegionEncodable?): String = value?.let(MultiRegionJson::encode) ?: "null"

    private fun json(values: List<MultiRegionEncodable>): String = MultiRegionJson.encode(values)

    private fun <T> reads(decode: () -> T): T? = try {
        decode()
    } catch (_: MultiRegionDecodingException) {
        null
    }

    private fun refusal(error: GameError): String = when (error) {
        is GameError.UnknownStation -> "unknownStation(${error.station})"
        is GameError.InsufficientFunds -> "insufficientFunds(${error.required.amount},${error.available.amount})"
        GameError.FreightNotEnabled -> "freightNotEnabled"
        is GameError.FreightFacilityExists -> "freightFacilityExists"
        is GameError.NoFreightFacility -> "noFreightFacility"
        GameError.BuildingMaterialsNotEnabled -> "buildingMaterialsNotEnabled"
        else -> "other"
    }

    private fun Map<Long, Long>.text(): String = toSortedMap().entries.joinToString(",") { "${it.key}:${it.value}" }

    /** iOS `isOutsideConnectionSite(_:)` on a map all of whose ground is the company's. */
    private fun isByTheEdge(point: CatalogPlanPoint, bounds: CatalogWorldBounds): Boolean =
        point.x < 64_000L || point.y < 64_000L || bounds.width - point.x <= 64_000L || bounds.height - point.y <= 64_000L

    private val free = WorldRuleConstructionCosts(Money.ZERO, Money.ZERO, Money.ZERO)

    private fun level(isLight: Boolean) = if (isLight) HolidayDisruptionLevel.LIGHT else HolidayDisruptionLevel.STANDARD

    private fun WeatherEngine.FuelSpell?.text(): String = this?.run { "$start/$end/$index" } ?: "-"

    private fun WeatherEngine.RoadCongestionSpell?.text(): String = this?.run { "$announced/$start/$end/$railBoost/$busCostBump" } ?: "-"

    private fun WeatherEngine.CarFreeDaySpell?.text(): String =
        this?.run { "$announced/$start/$end/$demandBoost/$subsidyBonusPercent" } ?: "-"

    private fun WeatherEngine.Typhoon.text(): String = "$announced/$start/$end/${centre.x}/${centre.y}/$radius/$drop"

    @Test
    fun weatherSweepMatchesSwift() {
        val digest = Digest()
        val r = SplitMix64(2187_05uL)
        repeat(3_000) {
            val country = r.pick(listOf("TW", "HK", "JP", "FI", "KR", "VN", "CN", "TW", "JP"))
            val level = level(r.oneIn(2))
            val seed = if (r.oneIn(12)) null else r.int(4_294_967_296L).toUInt()
            val width = 4_096L * (1L + r.int(400))
            val height = 4_096L * (1L + r.int(400))
            val bounds = CatalogWorldBounds(width, height)
            val hasDisruptions = !r.oneIn(15)
            val d = HolidayDisruptions.create(level, country, seed)!!
            var world = WeatherEngine.World(disruptions = d.takeIf { hasDisruptions }, bounds = bounds)
            if (!r.oneIn(4)) {
                val isJapan = country == "JP"
                val latitude = (if (isJapan) 325_000_000L else 218_000_000L) + r.int(40_000_000)
                val longitude = (if (isJapan) 1_295_000_000L else 1_194_000_000L) + r.int(25_000_000)
                world = world.copy(geoAnchor = GeoAnchor.create(latitude, longitude))
                if (r.oneIn(4)) world = world.copy(geoAnchorBounds = CatalogWorldBounds(width / 2 + 1, height / 3 + 1))
            }
            val stations = List(1 + r.int(4).toInt()) { WeatherEngine.Station(it + 1L, CatalogPlanPoint(r.int(width), r.int(height))) }
            var day = when (r.int(6)) {
                0L -> r.int(60) - 10L
                1L -> r.int(40) * 365L + 180L + r.int(120)
                2L -> r.int(3_000_000)
                else -> 180L + r.int(130)
            }
            val part = r.int(4)
            val ahead = r.int(30)
            if (part < 2L) WeatherEngine.typhoonsOfYear(d, ahead, bounds).firstOrNull()?.let { day = it.start + part }
            world = world.copy(stations = stations, now = GameTime(maxOf(0L, day) * 86_400L + r.int(86_400)))
            world = WeatherEngine.setTransitDisruptions(world, r.oneIn(2)).world
            val year = GameCalendar.year(maxOf(0L, day))
            digest.add(
                "d $country ${level.rawValue} ${json(d)} ${WeatherEngine.weather(d, day).rawValue} ${WeatherEngine.fuelSpell(d, day).text()} " +
                    "${WeatherEngine.roadCongestion(d, day).text()} ${WeatherEngine.carFreeDay(d, day).text()} " +
                    WeatherEngine.typhoonsOfYear(d, year, bounds).joinToString(";") { it.text() },
            )
            val at = stations[0].point
            val anchor = WeatherEngine.weatherAnchorPoint(world)
            digest.add(
                "w ${WeatherEngine.weather(world, day).rawValue} ${WeatherEngine.weather(world, day, at).rawValue} " +
                    "${WeatherEngine.hasRegionalWeather(world)} ${WeatherEngine.weatherStation(world, at)?.name ?: "-"} ${anchor.x},${anchor.y} " +
                    "${WeatherEngine.roadCongestion(world, day).text()} ${WeatherEngine.carFreeDay(world, day).text()} " +
                    "${WeatherEngine.transitDisruptionDemandBoost(world, day)} ${WeatherEngine.fuelSpell(world, day).text()}",
            )
            val multipliers = WeatherEngine.typhoonMultipliers(world)
            val trips = r.int(100_000)
            val ids = stations.map { it.id } + 99L
            val typhoons = WeatherEngine.typhoons(world, day)
            digest.add(
                "t ${typhoons.joinToString(";") { it.text() }} ${WeatherEngine.weatherDrop(world, day)} " +
                    ids.joinToString(",") { "${WeatherEngine.weatherDrop(world, day, it)}/${WeatherEngine.typhoonMultiplier(world, it)}" } +
                    " ${WeatherEngine.weatherMultiplier(world)} ${multipliers.text()} " +
                    ids.joinToString(",") { "${WeatherEngine.typhoonTrips(trips, ids[0], it, multipliers)}" } +
                    " " + typhoons.joinToString(",") { "${it.isActive(day)}${it.covers(at)}" },
            )
            digest.add("c ${WeatherEngine.cosineThousandths(r.int(1_800_000_001) - 900_000_000L)}")
        }
        assertEquals("12000 3fbec8190ca5f0c0becfdfe9559f36e1fda1c327a8f73741d6cc2f3cc705792e", digest.result)
    }

    private fun freightText(world: FreightEngine.World, op: Long, result: String): String {
        val entries = world.accounts.entries
        val requests = world.cityRequests?.active?.joinToString(",") { "${it.progress}" } ?: "-"
        return "o $op $result ${json(world.freight)} ${world.economy.balance.amount} ${entries.size} ${json(entries.lastOrNull())} " +
            "${json(world.accounts.days)} ${json(world.accounts.capitalDays)} ${json(world.accounts.assets)} $requests ${FreightEngine.problem(world) ?: "-"}"
    }

    @Test
    fun freightSweepMatchesSwift() {
        val digest = Digest()
        val r = SplitMix64(2187_01uL)
        repeat(600) {
            val tons = r.int(20_001)
            val distance = r.int(if (r.oneIn(2)) 4_000L else 40_000_000L)
            val byTrain = r.int(4_001)
            val floors = r.int(500) - 3L
            val rate = r.int(4_000) - 5L
            digest.add(
                "n ${FreightEngine.fare(tons, distance).amount} ${FreightEngine.storageRent(byTrain).amount} ${FreightEngine.materials(floors)} " +
                    "${FreightEngine.ampleGrowthRate(rate)} ${FreightEngine.freightCapacity(tons % 17L)}",
            )
        }
        for (density in CityBuildingDensity.entries) digest.add("m ${FreightEngine.materialsToRaise(density)}")
        repeat(600) {
            val bounds = CatalogWorldBounds(262_144L, 262_144L)
            val start = r.int(400) * 3_600L + if (r.oneIn(3)) r.int(3_600) else 0L
            val balance = if (r.oneIn(3)) r.int(30_000_000) else 1_000_000_000L
            val count = 2L + r.int(4)
            val points = List(count.toInt()) { CatalogPlanPoint(it * 42_000L + r.int(40_000), r.int(262_144)) }
            val hasOutside = !r.oneIn(4)
            val cells = List(r.int(40).toInt()) { column ->
                val row = r.int(64)
                val use = r.pick(listOf(LandBlockUse.INDUSTRIAL, LandBlockUse.INDUSTRIAL, LandBlockUse.RESIDENTIAL, LandBlockUse.OFFICE))
                LandBlockCell(row, column.toLong(), use, residents = 0L, jobs = 1L + r.int(2_000))
            }.sortedWith(compareBy({ it.row }, { it.column }))
            var accounts = CompanyAccounts()
            if (!r.oneIn(4)) accounts = CompanyAccounts(EconomyMode.MANAGEMENT, openedAt = if (r.oneIn(6)) null else GameTime(start))
            val isUnlimited = r.oneIn(5)
            val revenue = 500L + r.int(2_000)
            val costs = 500L + r.int(1_000)
            val noCosts = r.oneIn(8)
            val modifiers = if (r.oneIn(2)) WorldRuleModifiers(noCosts, false, revenue, costs, costs) else WorldRuleModifiers.STANDARD
            // Each line's own train and then its pattern's.
            val lines = (1L..2L).map { FreightEngine.Line(it, it == 1L || !r.oneIn(4), listOf(it, it + 2L)) }.toMutableList()
            val trains = (1L..5L).map { id ->
                val cars = 1L + r.int(16)
                val calls = List(2 + r.int(4).toInt()) { 1L + r.int(count) }
                FreightEngine.Train(id, cars, calls, isDeadheading = r.oneIn(9))
            }
            val requests = if (!r.oneIn(2)) null else CityRequests(
                seed = 7u,
                active = (1L..3L).map {
                    val kind = if (it == 3L) CityRequestKind.STATION_RIDERS else CityRequestKind.MATERIALS
                    CityRequest(it, kind, station = it % 2L + 1L, baseline = 0L, target = 900L, reward = Money.ZERO, days = 30L, offeredDay = 0L)
                },
            )
            var world = FreightEngine.World(
                now = GameTime(start),
                economy = GameEconomy(Money(balance), free, isUnlimited),
                accounts = accounts,
                ruleModifiers = modifiers,
                stations = points.mapIndexed { at, point -> FreightEngine.Station(at + 1L, point, hasOutside && isByTheEdge(point, bounds)) },
                lines = lines,
                trains = trains,
                land = CityLand(cells),
                cityRequests = requests,
            )
            digest.add("w ${world.stations.joinToString(",") { "${it.isOutsideConnection}" }} ${FreightEngine.problem(world) ?: "-"}")
            if (!r.oneIn(12)) {
                var state = FreightEngine.enableFreight(world).freight!!
                for (id in 1L..count) {
                    if (r.oneIn(4)) continue
                    val stock = r.int(1_500)
                    val yard = ExpressCargoYard(id, stock, isExpress = r.oneIn(4))
                    state = state.copy(produced = state.produced + stock, facilities = state.facilities + yard)
                }
                world = world.copy(freight = state)
                if (r.oneIn(2)) world = FreightEngine.setBuildingMaterials(world, true)
            }
            repeat(30) {
                val op = r.int(22)
                val id = 1L + r.int(count + 1L)
                var result = "ok"
                fun apply(outcome: GameErrorOutcome<FreightEngine.World>) = when (outcome) {
                    is GameErrorOutcome.Done -> world = outcome.value
                    is GameErrorOutcome.Refused -> result = refusal(outcome.error)
                }
                val state = world.freight
                when (op) {
                    0L, 1L, 2L -> apply(FreightEngine.buildFreightFacility(world, id))
                    3L -> if (r.oneIn(3)) apply(FreightEngine.removeFreightFacility(world, id))
                    4L -> apply(FreightEngine.setFreightProduct(world, id, if (r.oneIn(2)) ExpressCargoKind.GOODS else ExpressCargoKind.MATERIALS))
                    5L -> world = FreightEngine.setBuildingMaterials(world, !r.oneIn(3))
                    6L -> {
                        val at = state?.facilityIndex(id)
                        if (state != null && at != null && state.facilities[at].product == ExpressCargoKind.GOODS) {
                            val yards = state.facilities.toMutableList()
                            yards[at] = yards[at].copy(isExpress = !yards[at].isExpress)
                            world = world.copy(freight = state.copy(facilities = yards))
                        }
                    }
                    7L, 8L, 9L, 10L, 11L -> {
                        val index = r.int(5).toInt()
                        val exchange = FreightEngine.exchangeCargo(world, index, r.int(trains[index].calls.size.toLong()).toInt())
                        world = exchange.world
                        result = exchange.moved?.toString() ?: "nil"
                    }
                    12L, 13L, 14L, 15L, 16L -> {
                        val now = world.now.seconds
                        val next = when (r.int(4)) {
                            0L -> now + r.int(5_000)
                            1L -> (now / 86_400L + 1L) * 86_400L
                            else -> (now / 3_600L + 1L + r.int(4)) * 3_600L
                        }
                        world = FreightEngine.tick(world.copy(now = GameTime(next)), GameTime(next))
                    }
                    17L -> world = FreightEngine.loseCargo(world, 1L + r.int(6))
                    18L -> if (r.oneIn(2)) world = FreightEngine.forgetFreight(world, id)
                    19L -> {
                        val amount = r.int(5_000)
                        val isByTrain = r.oneIn(2)
                        if (state?.buildingMaterials == true) {
                            val stored = state.storeMaterials(amount, id, isByTrain)
                            val total = if (isByTrain) FreightEngine.Total.MATERIALS_RECEIVED else FreightEngine.Total.MATERIALS_SUPPLIED
                            world = world.copy(freight = stored.state.count(amount, total))
                            result = "${stored.kept}"
                        }
                    }
                    20L -> {
                        val part = r.int(1_001)
                        if (state != null) {
                            var used = state.useMaterials(state.materialsTons(id) * part / 1_000L, id)
                            if (used.buildingMaterials) {
                                used = used.copy(lastShort = if (part % 2L == 0L) listOf(1L, id).filter { it > 1L || part % 4L == 0L }.distinct() else emptyList())
                            }
                            world = world.copy(freight = used)
                        }
                    }
                    else -> {
                        val at = r.int(2).toInt()
                        val line = lines[at]
                        lines[at] = if (r.oneIn(4)) {
                            line.copy(isFreight = !line.isFreight)
                        } else {
                            line.copy(trains = listOf(at + 1L) + if (r.oneIn(2)) emptyList() else listOf(at + 3L))
                        }
                        world = world.copy(lines = lines.toList())
                    }
                }
                digest.add(freightText(world, op, result))
            }
            digest.add(
                "q " + (1L..count + 1L).joinToString(" ") { id ->
                    "${FreightEngine.isShortOfMaterials(world, id)}/${FreightEngine.materialsStock(world, id)}/${FreightEngine.hasAmpleMaterials(world, id)}/" +
                        "${FreightEngine.materialsByTrain(world, id)}/${FreightEngine.materialsGrowthBonusPercent(world, id)}/" +
                        "${FreightEngine.materialsSuppliedPerDay(world, id)}/${FreightEngine.sellsCargoOutside(world, id)}/" +
                        "${FreightEngine.storageRentPerDay(world, id).amount}/${FreightEngine.freightSupply(world, id)}/" +
                        "${FreightEngine.freightFacility(world, id)?.stock ?: -1L}"
                } + " " + (1L..6L).joinToString(" ") { "${FreightEngine.cargoOnBoard(world, it)}/${FreightEngine.isFreightTrain(world, it)}" } +
                    " ${FreightEngine.exportTonsLeftToday(world)}",
            )
            val state = world.freight ?: return@repeat
            for (wrong in 0..15) {
                fun firstLoad(change: (List<ExpressCargoGroup>) -> List<ExpressCargoGroup>): FreightEngine.State =
                    state.copy(loads = state.loads.mapIndexed { at, load -> if (at == 0) load.copy(groups = change(load.groups)) else load })
                val bad = when (wrong) {
                    0 -> state
                    1 -> state.copy(produced = state.produced + 1L)
                    2 -> state.copy(pendingRevenue = Money(state.pendingRevenue.amount + 1L))
                    3 -> state.copy(exported = state.delivered + 1L)
                    4 -> state.copy(exportedToday = FreightEngine.EXPORT_TONS_PER_DAY + 1L)
                    5 -> state.copy(facilities = state.facilities.reversed())
                    6 -> state.copy(loads = state.loads.reversed())
                    7 -> if (state.loads.isEmpty()) {
                        state
                    } else {
                        firstLoad { groups -> groups.mapIndexed { at, group -> if (at == 0) group.copy(tons = group.tons + 641L) else group } }
                            .copy(produced = state.produced + 641L)
                    }
                    8 -> state.copy(buildingMaterials = false)
                    9 -> state.copy(lastShort = listOf(2L, 1L))
                    10 -> state.copy(materials = state.materials.reversed())
                    11 -> state.copy(lost = -1L)
                    12 -> state.copy(produced = FreightEngine.MAXIMUM_TONS)
                    13 -> state.copy(produced = FreightEngine.MAXIMUM_TONS + 1L)
                    14 -> firstLoad { it.reversed() }
                    else -> state.copy(pendingExport = Money(-100L))
                }
                val back = reads { FreightEngine.State.fromJson(MultiRegionJson.parse(json(bad))) }
                digest.add("j $wrong ${back?.let { "${it == bad}" } ?: "refused"}")
            }
        }
        assertEquals("29148 a2c7c7d77af5bcfd9171124d325f882b8f32374460ffe2232e29bca9a1009b2f", digest.result)
    }

    /** What the airports and the coach stops ask of a railway, as a `GameWorld` answers it. */
    private class Railway(r: SplitMix64, val bounds: CatalogWorldBounds) {
        val count: Long = 3L + r.int(12)
        val hasOutside: Boolean = !r.oneIn(4)
        val points: List<CatalogPlanPoint> = List(count.toInt()) { CatalogPlanPoint(r.int(bounds.width), r.int(bounds.height)) }

        /** Closed, and closed to those setting out. */
        val closed = HashSet<Long>()
        val shut = HashSet<Long>()
        val demand = HashMap<Long, Long>()
        val called = HashSet<Long>()
        val lines = ArrayList<List<Long>>()

        init {
            for (id in 1L..count) {
                if (!r.oneIn(8)) continue
                shut += id
                if (r.oneIn(2)) closed += id
            }
            for (id in 1L..count) if (!r.oneIn(6)) demand[id] = if (r.oneIn(5)) 0L else r.int(90_000)
            repeat(3) {
                val first = 1L + r.int(count)
                val stops = arrayListOf(first)
                for (id in 1L..count) if (id != first && !r.oneIn(3)) stops += id
                if (stops.size < 2) stops += first % count + 1L
                val isFreight = r.oneIn(6)
                val hasTrains = !r.oneIn(6)
                if (!isFreight) {
                    lines += stops
                    if (hasTrains) called += stops
                }
            }
        }

        fun serving(point: CatalogPlanPoint): Long? {
            fun squared(id: Long): Long {
                val at = points[(id - 1L).toInt()]
                return (at.x - point.x) * (at.x - point.x) + (at.y - point.y) * (at.y - point.y)
            }
            val near = CityLand.CATCHMENT_RADIUS * CityLand.CATCHMENT_RADIUS
            return (1L..count).filter { it !in closed && it in demand && it in called && squared(it) <= near }.minWithOrNull(compareBy({ squared(it) }, { it }))
        }

        /** The network as it is; or with the riders [among] these stations and a made-up [reaches]. */
        fun network(among: List<AirportEngine.Candidate>? = null, reaches: ((Long, Long) -> Boolean)? = null) = AirportEngine.RiderNetwork(
            candidates = among ?: (1L..count).filter { it !in shut && it in demand }.map {
                AirportEngine.Candidate(it, hasOutside && isEdge(points[(it - 1L).toInt()]), 0L)
            },
            servingStation = ::serving,
            dailyTrips = { demand[it] },
            reaches = reaches ?: { from, to -> from != to && lines.any { from in it && to in it } },
        )

        private fun isEdge(point: CatalogPlanPoint): Boolean =
            point.x < 64_000L || point.y < 64_000L || bounds.width - point.x <= 64_000L || bounds.height - point.y <= 64_000L
    }

    /** The holidays and typhoons of a world, and the day it is. */
    private fun calendar(r: SplitMix64, bounds: CatalogWorldBounds): Pair<HolidayDisruptions?, Long> {
        val country = r.pick(listOf("TW", "HK", "JP", "KR"))
        val seed = if (r.oneIn(5)) null else r.int(4_294_967_296L).toUInt()
        val disruptions = if (r.oneIn(6)) null else HolidayDisruptions.create(level(r.oneIn(2)), country, seed)
        val ahead = r.int(20)
        val part = r.int(3)
        var day = if (r.oneIn(2)) ahead * 365L + 180L + r.int(120) else r.int(9_000)
        if (part > 0L && disruptions != null) WeatherEngine.typhoonsOfYear(disruptions, ahead, bounds).firstOrNull()?.let { day = it.start }
        // The second of the day it is.
        r.int(86_400)
        return disruptions to day
    }

    private val placeNames = listOf("桃園", "松山", "Orly", "Cafe\u0301", "Caf\u00e9", "A/B \"Q\"", "")

    private fun amount(r: SplitMix64, most: Long): Long = when (r.int(14)) {
        0L -> 0L
        1L -> (1L shl 50) + r.int(2)
        2L -> 1L + r.int(3)
        else -> r.int(most)
    }

    private fun candidates(r: SplitMix64, count: Long): List<AirportEngine.Candidate> {
        val isCityless = r.oneIn(4)
        return (1L..count + 2L).mapNotNull { id ->
            if (r.oneIn(5)) return@mapNotNull null
            val isOutside = r.oneIn(4)
            AirportEngine.Candidate(id, isOutside, if (isCityless || r.oneIn(5)) 0L else r.int(120_000))
        }
    }

    private fun List<AirportEngine.Share>.text(): String = joinToString(",") { "${it.station}:${it.riders}" }

    private fun CivicRiderFlows.text(): String = all().joinToString(";") { (from, to, hours) -> "$from>$to=${hours.joinToString(",")}" }

    private fun AirportEngine.Day.text(): String =
        "${airport.id} ${station ?: -1L} $isClosed $flights $passengers $ridersFrom $ridersTo $ridersAtMost $riders ${landings.joinToString(",")} " +
            "${takeOffs.joinToString(",")} $domesticPassengers $internationalPassengers " +
            departures.joinToString(";") { "${json(it.destination)}${it.flights}/${it.passengers}" }

    @Test
    fun airportSweepMatchesSwift() {
        val digest = Digest()
        val r = SplitMix64(2187_02uL)
        for (weekday in 0..6) digest.add("d ${AirportEngine.dayFactor(weekday, false)} ${AirportEngine.dayFactor(weekday, true)}")
        for (first in 0L..23L) {
            for (last in first + 1L..24L) {
                val flights = r.int(if (r.oneIn(3)) 12L else 3_000L)
                digest.add(
                    "h " + listOf(
                        AirportEngine.flightsByHour(flights, first, last),
                        AirportEngine.landedShape(first, last),
                        AirportEngine.leavingShape(first, last),
                        AirportEngine.landedShape(first, last, domestic = true),
                        AirportEngine.leavingShape(first, last, domestic = true),
                    ).joinToString(" ") { it.joinToString(",") },
                )
            }
        }
        repeat(900) {
            val bounds = CatalogWorldBounds(200_000L + r.int(200_000), 200_000L)
            val railway = Railway(r, bounds)
            val (disruptions, day) = calendar(r, bounds)
            val given = List(if (r.oneIn(12)) 20 else r.int(5).toInt()) {
                val places = List(if (r.oneIn(10)) 27 else r.int(6).toInt()) {
                    val name = r.pick(placeNames)
                    val english = if (r.oneIn(6)) r.pick(placeNames) else name
                    val isHome = r.oneIn(2)
                    AirportEngine.Destination(name, english, isHome, amount(r, 4_000_000), amount(r, 30_000))
                }
                val name = r.pick(placeNames)
                val passengers = amount(r, 200_000)
                val flights = amount(r, 900)
                val point = CatalogPlanPoint(r.int(bounds.width + 9_000L), r.int(bounds.height + 9_000L))
                val isWhole = r.oneIn(2)
                val first = if (isWhole) 0L else r.int(26) - 1L
                val last = if (isWhole) 24L else r.int(27)
                val runway = if (r.oneIn(2)) null else r.int(6_600)
                AirportEngine.Airport(1L, name, name, point, passengers, flights, first, last, places, runway)
            }
            fun AirportEngine.World.text() = "${json(airports)} ${AirportEngine.problem(this) ?: "-"}"
            var world = AirportEngine.setAirports(AirportEngine.World(bounds, disruptions = disruptions), given).world
            digest.add("s ${world.text()}")
            val small = 1L shl 40
            world = AirportEngine.setAirports(
                world,
                given.filter { airport ->
                    airport.dailyPassengers < small && airport.dailyFlights < small &&
                        airport.destinations.all { it.yearlyPassengers < small && it.yearlyFlights < small }
                },
            ).world
            val network = railway.network()
            digest.add(
                "k ${json(world.airports)} ${world.airports.joinToString(",") { "${it.domesticShare}" }} " +
                    "${AirportEngine.touristWeights(world, network).text()} ${AirportEngine.stations(world, network).joinToString(",") { "${it ?: -1L}" }}",
            )
            val salt = r.int(1_000)
            val among = candidates(r, railway.count)
            val reaches = { from: Long, to: Long -> (from * 7L + to * 3L + salt) % 4L != 0L }
            for (airport in world.airports) {
                val counted = AirportEngine.countDay(world, railway.network(among, reaches), airport, day)
                digest.add("a ${counted.day.text()} ${counted.shares.from.text()} ${counted.shares.to.text()}")
            }
            val flows = CivicRiderFlows()
            AirportEngine.addFlows(world, railway.network(null, reaches), day, flows)
            digest.add("f ${flows.text()}")
            digest.add("t ${AirportEngine.days(world, network, day).joinToString("|") { it.text() }}")
            val asked = 1L + r.int(railway.count)
            digest.add("i ${AirportEngine.daysAt(world, network, day, asked).joinToString(",") { "${it.airport.id}" }}")
            world = AirportEngine.closeDay(world, network, day, hasAirRoutes = false)?.world ?: world
            digest.add("c ${world.text()}")
            world = AirportEngine.setAirports(world, world.airports.reversed()).world
            val back = MultiRegionJson.list(MultiRegionJson.parse(json(world.airports)), AirportEngine.Airport::fromJson)
            digest.add("r ${json(world.airports)} ${back == world.airports}")
            val first = world.airports.firstOrNull() ?: return@repeat
            val rest = world.airports.drop(1)
            world = when (r.int(8)) {
                0L -> world.copy(airports = listOf(first.copy(yesterdayRiders = -1L)) + rest)
                1L -> world.copy(airports = listOf(first.copy(yesterdayFlights = (1L shl 50) + 1L)) + rest)
                2L -> world.copy(airports = rest)
                3L -> world.copy(airports = List(17) { first })
                else -> world
            }
            digest.add("p ${AirportEngine.problem(world) ?: "-"}")
        }
        assertEquals("7896 9dcd5d0efc6fe7df93df51d750a3cecc4c21d23503682496bbd7bf73699ff5b7", digest.result)
    }

    private fun CoachEngine.Day.text(): String = "${stop.id} ${station ?: -1L} $isClosed $coaches $passengers $ridersFrom $ridersTo $riders"

    @Test
    fun coachSweepMatchesSwift() {
        val digest = Digest()
        val r = SplitMix64(2187_04uL)
        for (weekday in 0..6) digest.add("d ${CoachEngine.dayFactor(weekday, false)} ${CoachEngine.dayFactor(weekday, true)}")
        for (coaches in 0L..<200L) digest.add("w ${CoachEngine.waitMinutes(coaches)} ${CoachEngine.waitMinutes(coaches * 1_000_003L)}")
        repeat(2_000) { digest.add("r ${CoachEngine.share(r.int(900), r.int(600))}") }
        repeat(900) {
            val bounds = CatalogWorldBounds(200_000L + r.int(200_000), 200_000L)
            val railway = Railway(r, bounds)
            val (disruptions, day) = calendar(r, bounds)
            val size = if (r.oneIn(40)) 140L else r.int(9)
            val given = List(size.toInt()) {
                val links = List(if (r.oneIn(10)) 22 else r.int(5).toInt()) {
                    CoachEngine.Link(r.int(size + 3L), amount(r, 90), amount(r, 300), amount(r, 600))
                }
                val name = r.pick(placeNames)
                val coaches = amount(r, 700)
                val passengers = amount(r, 20_000)
                val point = CatalogPlanPoint(r.int(bounds.width + 9_000L), r.int(bounds.height + 9_000L))
                val isEmpty = r.oneIn(12)
                val hours = MutableList(if (r.oneIn(12)) 23 else 24) { if (isEmpty) 0L else r.int(9) }
                if (r.oneIn(20)) hours[3] = -1L
                CoachEngine.Stop(1L, name, point, coaches, passengers, hours, links)
            }
            fun CoachEngine.World.text() = "${json(stops)} ${CoachEngine.problem(this) ?: "-"}"
            var world = CoachEngine.setStops(CoachEngine.World(bounds, disruptions = disruptions), given).world
            digest.add("s ${world.text()}")
            world = CoachEngine.setStops(world, given.filter { it.dailyCoaches < 1L shl 40 && it.dailyPassengers < 1L shl 40 }).world
            val network = railway.network()
            val serving = CoachEngine.stations(world, network)
            digest.add(
                "k ${json(world.stops)} ${serving.joinToString(",") { "${it ?: -1L}" }} true ${CoachEngine.pairCount(world, network)} " +
                    "${CoachEngine.tripsTaken(world, PaxJourneyRoutingMode.DIRECT, listOf(5L))}",
            )
            digest.add(
                "v " + CoachEngine.rivals(world, network).toSortedMap().entries.joinToString(";") { (origin, row) ->
                    row.toSortedMap().entries.joinToString(";") { (to, link) ->
                        "$origin>$to=${link.to}/${link.dailyCoaches}/${link.minutes}/${link.fare}/${link.cost}"
                    }
                },
            )
            val fares = OperationsWorld(
                stations = railway.points.mapIndexed { at, point ->
                    OperationsStation(at + 1L, point, railway.hasOutside && isByTheEdge(point, bounds))
                },
            )
            repeat(3) {
                val from = 1L + r.int(railway.count + 1L)
                val to = 1L + r.int(railway.count)
                val trips = r.int(5_000) - 5L
                val minutes = r.int(400)
                val isFast = r.oneIn(3)
                val coaches = 1L + r.int(90)
                val ride = 1L + r.int(300)
                val fare = r.int(600)
                val rival = if (r.oneIn(5)) null else CoachEngine.Link(2L, coaches, ride, fare)
                digest.add("e ${CoachEngine.kept(trips, minutes, OperationsEngine.tripFare(fares, from, to, highSpeed = isFast), rival)}")
            }
            val salt = r.int(1_000)
            val among = candidates(r, railway.count)
            val reaches = { from: Long, to: Long -> (from * 7L + to * 3L + salt) % 4L != 0L }
            for (stop in world.stops.take(12)) {
                val counted = CoachEngine.countDay(world, railway.network(among, reaches), stop, day)
                digest.add("a ${counted.day.text()} ${counted.shares.from.text()} ${counted.shares.to.text()}")
            }
            val flows = CivicRiderFlows()
            CoachEngine.addFlows(world, railway.network(null, reaches), day, flows)
            digest.add("f ${flows.text()}")
            digest.add("t ${CoachEngine.days(world, network, day).joinToString("|") { it.text() }}")
            val asked = 1L + r.int(railway.count)
            digest.add(
                "i ${CoachEngine.daysAt(world, network, day, asked).joinToString(",") { "${it.stop.id}" }} " +
                    CoachEngine.stopsAt(world, network, asked).joinToString(",") { "${it.id}" },
            )
            world = CoachEngine.closeDay(world, network, day)
            digest.add("c ${world.text()}")
            world = CoachEngine.setStops(world, world.stops.reversed()).world
            val back = MultiRegionJson.list(MultiRegionJson.parse(json(world.stops)), CoachEngine.Stop::fromJson)
            digest.add("r ${json(world.stops)} ${back == world.stops}")
            val first = world.stops.firstOrNull() ?: return@repeat
            val rest = world.stops.drop(1)
            world = when (r.int(8)) {
                0L -> world.copy(stops = listOf(first.copy(yesterdayRiders = -1L)) + rest)
                1L -> world.copy(stops = listOf(first.copy(yesterdayPassengers = (1L shl 50) + 1L)) + rest)
                2L -> world.copy(stops = rest)
                3L -> world.copy(stops = List(129) { first })
                4L -> world.copy(stops = world.stops.dropLast(1))
                else -> world
            }
            digest.add("p ${CoachEngine.problem(world) ?: "-"}")
        }
        assertEquals("14657 28c53be91d4d716ebedf811bf5493e16b8484fbea3aa57cd6ea4fdf06aa0f767", digest.result)
    }

    /** Whether [leg] can still be ridden, as iOS's `isServed(_:)` answers for lines on no track: [scheduled] says which services run. */
    private fun rides(world: BoardingEngine.World, leg: PaxJourneyLeg, scheduled: Map<Pair<Long, Long?>, Boolean>, ringRuns: Set<Long>): Boolean {
        val line = world.line(leg.line) ?: return false
        if (world.station(leg.from)?.allowsService != true || world.station(leg.to)?.allowsService != true) return false
        if (line.isFreight || scheduled[leg.line to leg.pattern] != true) return false
        val outbound = leg.direction == PaxJourneyDirection.OUTBOUND
        if (line.hasRuns) {
            val from = line.stops.indexOf(leg.from)
            val to = line.stops.indexOf(leg.to)
            if (leg.pattern != null || from < 0 || to < 0 || from == to) return false
            // One run, from the first stop to the last: on a ring, the inner way.
            return outbound && from < to && (!line.isRing || leg.line in ringRuns)
        }
        if (line.isRing) return false
        val calls = if (leg.pattern == null) line.stops else listOf(line.stops.first(), line.stops.last())
        val ordered = if (outbound) calls else calls.reversed()
        return ordered.indices.any { ordered[it] == leg.from && leg.to in ordered.drop(it + 1) }
    }

    @Test
    fun boardingSweepMatchesSwift() {
        val digest = Digest()
        val r = SplitMix64(2187_03uL)
        repeat(900) {
            val start = r.int(2_000) * 60L
            val count = 4L + r.int(3)
            var x = 70_000L
            val points = List(count.toInt()) {
                x += 9_000L + r.int(30_000)
                CatalogPlanPoint(x, 100_000L + r.int(5_000))
            }
            val stations = points.indices.map { BoardingEngine.Station(it + 1L, allowsService = !r.oneIn(14)) }
            var operations = OperationsWorld(
                clock = GameTime(start),
                stations = points.mapIndexed { at, point -> OperationsStation(at + 1L, point) },
            )
            if (!r.oneIn(4)) operations = operations.copy(accounts = CompanyAccounts(EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO))
            if (!r.oneIn(4)) operations = operations.copy(lineAccounts = LineAccounts())
            val isFlexible = r.oneIn(2)
            val hasRequests = r.oneIn(3)
            val trains = ArrayList<BoardingEngine.Train>()
            val lines = (1L..3L).map { id ->
                val kind = r.int(4)
                val order = (1L..count).toMutableList()
                for (i in order.size - 1 downTo 1) {
                    val j = r.int(i + 1L).toInt()
                    val moved = order[i]
                    order[i] = order[j]
                    order[j] = moved
                }
                val stops = order.take((3L + r.int(count - 2L)).toInt()).toMutableList()
                if (kind == 0L && r.oneIn(5)) stops += stops[1]
                val isRing = kind == 1L || (kind == 2L && r.oneIn(2))
                val isFreight = r.oneIn(12)
                val isFast = r.oneIn(4)
                val hasPattern = kind != 2L && r.oneIn(2)
                val own = ArrayList<Long>()
                val patterned = ArrayList<Long>()
                for (t in 1L..2L) {
                    val train = (id - 1L) * 2L + t
                    val cars = 1L + r.int(2)
                    val limit = r.pick(listOf(1_000L, 1_100L, 1_100L, 137L))
                    val fareClass = r.pick(listOf(1_000L, 1_000L, 1_300L, 850L))
                    val isDeadheading = r.oneIn(12)
                    if (t == 1L && hasPattern) patterned += train else if (!r.oneIn(15)) own += train
                    var calls: List<Long>
                    when (kind) {
                        1L -> {
                            calls = if (r.oneIn(2)) stops + stops[0] else listOf(stops[0]) + stops.reversed()
                            if (r.oneIn(6)) calls = calls.drop(1) + calls[1]
                        }
                        2L -> {
                            val from = r.int(stops.size.toLong()).toInt()
                            calls = if (isRing) {
                                (0..stops.size).map { stops[(from + if (r.oneIn(40)) 0 else it) % stops.size] }
                            } else if (r.oneIn(2)) {
                                stops.toList()
                            } else {
                                stops.reversed()
                            }
                        }
                        else -> {
                            calls = stops + stops.dropLast(1).reversed()
                            if (r.oneIn(6)) calls = calls.reversed().drop(r.int(3).toInt())
                            if (r.oneIn(6)) calls = calls.dropLast(r.int(3).toInt())
                        }
                    }
                    val at = r.int(calls.size.toLong()).toInt()
                    val running = r.int(16)
                    trains += BoardingEngine.Train(
                        id = train,
                        timetable = calls.mapIndexed { index, call -> BoardingEngine.Call(call, index == calls.size / 2 && kind != 1L) },
                        execution = when {
                            running == 0L -> null
                            running < 9L -> ServiceDwellExecution.WaitingAtStop(at)
                            else -> ServiceDwellExecution.TravellingToStop(at)
                        },
                        ratedCapacity = cars * BoardingEngine.RATED_CAPACITY_PER_CAR,
                        capacity = (cars * BoardingEngine.RATED_CAPACITY_PER_CAR * limit + 500L) / 1_000L,
                        isDeadheading = isDeadheading,
                        fareClass = fareClass,
                    )
                }
                BoardingEngine.Line(
                    id, stops, own, if (hasPattern) listOf(patterned) else emptyList(), isRing, isFreight, hasRuns = kind == 2L,
                    isHighSpeed = isFast && !isFreight,
                )
            }.toMutableList()
            if (r.oneIn(4)) lines[0] = lines[0].copy(isStateTrack = true)
            // What reads the events: the ferries, the trip log and a rural contract.
            val feeders = 1L + r.int(4_000)
            val hasDepth = r.oneIn(3)
            if (hasDepth) operations = operations.copy(economyDepth = EconomyDepth(seed = 1u, regionMultiplier = 1_000L, startedDay = 0L))
            val passengers = points.indices.map {
                val record = StationPassengers(it + 1L)
                if (r.oneIn(3)) record.with(demand = StationDemand(SubsidiaryDemandKind.SHOPPING, 5_000L)) else record
            }
            val scheduled = HashMap<Pair<Long, Long?>, Boolean>()
            for (line in lines) {
                for (pattern in listOf<Long?>(null) + line.patterns.indices.map { it.toLong() }) scheduled[line.id to pattern] = !r.oneIn(10)
            }
            val ringRuns = lines.filter { it.isRing && it.hasRuns }.map { it.id }.toSet()
            val changes = HashMap<Pair<PaxJourneyLeg, PaxJourneyLeg>, Long>()
            var world = BoardingEngine.World(
                passengers = passengers, trains = trains, lines = lines.toList(), stations = stations, operations = operations,
                flexDispatch = isFlexible, hasCityRequests = hasRequests,
                platformChangeSeconds = { ridden, next -> changes.getValue(ridden to next) },
                walkSeconds = { from, to ->
                    val squared = OperationsEngine.squaredDistance(operations, from, to)
                    val farthest = 450L * WorldCoordinate.UNITS_PER_METRE
                    if (from == to || squared == null || squared >= farthest * farthest) null else PlatTransferTier.walkSeconds(squared)
                },
            )
            fun asked() = world.copy(isServed = { rides(world, it, scheduled, ringRuns) })

            fun leg(from: Long, isFirst: Boolean): PaxJourneyLeg? {
                val line = r.pick(world.lines)
                if (!isFirst && line.isRing && line.hasRuns) return null
                val pattern = if (line.patterns.isEmpty() || r.oneIn(2)) null else 0L
                val calls = if (pattern == null) line.stops else listOf(line.stops.first(), line.stops.last())
                val here = calls.indexOf(from)
                if (here < 0) return null
                val there = r.int(calls.size.toLong()).toInt()
                if (calls[there] == from) return null
                val isFlipped = r.oneIn(15)
                val way = if ((here < there) != isFlipped) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND
                return PaxJourneyLeg(line.id, pattern, way, from, calls[there])
            }

            fun journey(from: Long): PaxJourney? {
                val legs = arrayListOf(leg(from, isFirst = true) ?: return null)
                repeat(r.int(3).toInt()) {
                    val at = if (r.oneIn(3)) 1L + r.int(count) else legs.last().to
                    leg(at, isFirst = false)?.let { legs += it }
                }
                for (pair in legs.zipWithNext()) {
                    val walk = r.int(400)
                    changes.putIfAbsent(pair, if (walk < 100L) 60L else maxOf(120L, walk + 7L))
                }
                return PaxJourney.of(from, legs)
            }

            fun update(station: Long, change: (StationPassengers) -> StationPassengers) {
                world = world.copy(passengers = world.passengers.map { if (it.station == station) change(it) else it })
            }
            for (train in trains) {
                if (!r.oneIn(3)) continue
                var riders = BoardingEngine.TrainRiders(train.id, emptyList())
                repeat(1 + r.int(3).toInt()) {
                    val origin = 1L + r.int(count)
                    val planned = journey(origin)
                    val to = r.pick(train.timetable).station
                    val number = 1L + r.int(40)
                    if (planned == null && origin == to) return@repeat
                    riders = riders.adding(number, origin, planned?.leg?.to ?: to, planned)
                    update(origin) { it.with(released = it.released + number) }
                }
                if (riders.groups.isNotEmpty()) world = world.copy(riders = world.riders + riders)
            }

            fun arrivals() {
                repeat(6 + r.int(14).toInt()) {
                    val from = 1L + r.int(count)
                    val number = if (r.oneIn(8)) 1L + r.int(3_900) else 1L + r.int(90)
                    val planned = journey(from)
                    val now = world.operations.clock
                    if (world.passengers.none { it.station == from }) return@repeat
                    if (planned != null) {
                        if (r.oneIn(8)) {
                            val ready = GameTime(now.seconds + r.int(400))
                            update(from) { record ->
                                val (admitted, kept) = record.with(released = record.released + number).enqueueTransfer(number, planned, now, ready)
                                admitted.with(abandoned = admitted.abandoned + number - kept)
                            }
                        } else {
                            update(from) { it.release(number, planned, now) }
                        }
                    } else {
                        val line = r.pick(world.lines)
                        val to = r.pick(line.stops)
                        val way = if (r.oneIn(2)) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND
                        if (to != from) update(from) { it.release(number, to, PassengerTrip(line.id, way), now) }
                    }
                }
            }
            arrivals()
            // What boarding tells others, counted as they count it.
            val deadhead = longArrayOf(0L, 0L, 0L)
            var requests = CityRequestsWorld(
                requests = CityRequests(
                    seed = 1u,
                    active = listOf(
                        CityRequest(
                            1L, CityRequestKind.NEW_STATION, CityPlanPoint(points[1].x, points[1].y),
                            baseline = 0L, target = 9L, reward = Money.ZERO, days = 9L, offeredDay = 0L,
                        ),
                    ),
                ),
                stations = points.mapIndexed { at, point -> CityRequestsStation(at + 1L, CityPlanPoint(point.x, point.y)) },
            )
            val fares = LongArray(trains.size)
            val boardings = LongArray(trains.size)
            var ferried = 0L
            var runsToday = 0L
            fun take(outcome: BoardingEngine.Outcome): Long {
                val demand = world.passengers.firstOrNull { it.station == 2L }?.demand?.dailyTrips
                world = outcome.world
                for (event in outcome.events) {
                    when (event) {
                        is BoardingEngine.Event.Deadhead -> {
                            val line = world.lines.indexOfFirst { event.train in it.trains || it.patterns.any { trains -> event.train in trains } }
                            deadhead[line] += event.distance
                        }
                        is BoardingEngine.Event.RequestCall -> requests = CityRequestsEngine.countRequestCall(requests, event.station)
                        is BoardingEngine.Event.FeederRiders -> {
                            val isManaged = operations.accounts.mode == EconomyMode.MANAGEMENT
                            if (event.station == 2L && demand != null && isManaged) ferried += event.count * minOf(demand, feeders) * 1_000L / demand
                        }
                        is BoardingEngine.Event.TripCredit -> if (operations.lineAccounts != null) {
                            fares[event.train.toInt() - 1] += event.fare.amount
                            boardings[event.train.toInt() - 1] += event.boarded
                        }
                        is BoardingEngine.Event.ContractDeparture -> {
                            val line = world.lines[event.line.toInt() - 1]
                            val calls = trains[event.train.toInt() - 1].timetable.size
                            val turnsHere = !line.isRing && !line.hasRuns && calls > 2 && event.stop == (calls - 1) / 2
                            if (event.line == 2L && (event.stop == 0 || turnsHere)) runsToday += 1L
                        }
                    }
                }
                return outcome.moved
            }

            fun state(): String {
                val calls = if (hasRequests) requests.requests!!.active[0].callsToday.text() else "-"
                return "${json(world.passengers)} ${json(world.riders)} ${json(world.operations.accounts.pending)} ${json(world.operations.lineAccounts)} " +
                    "${deadhead.joinToString(",")} ${trains.indices.joinToString(",") { "${fares[it]}/${boardings[it]}" }} $ferried " +
                    "${if (hasDepth) runsToday else -1L} $calls ${BoardingEngine.riderProblem(world) ?: "-"}"
            }
            digest.add("b ${state()}")
            repeat(12) {
                val op = r.int(14)
                val index = r.int(6).toInt()
                val train = trains[index]
                val stop = r.int(train.timetable.size.toLong()).toInt()
                var result = "-"
                when (op) {
                    in 0L..5L -> {
                        // Freight is off here: no train moves cargo.
                        result = "${take(BoardingEngine.exchangePassengers(asked(), index, stop))}"
                    }
                    6L, 7L, 8L -> {
                        val distance = if (r.oneIn(6)) null else 1L + r.int(900_000)
                        take(BoardingEngine.serve(asked(), train.id, stop, distance))
                    }
                    9L -> world = BoardingEngine.abandonRiders(world, train.id)
                    10L -> {
                        val at = r.int(3).toInt()
                        val line = world.lines[at]
                        val edited = if (r.oneIn(2)) line.copy(stops = line.stops.reversed()) else line.copy(isRing = !line.isRing)
                        world = world.copy(lines = world.lines.mapIndexed { i, old -> if (i == at) edited else old })
                        world = BoardingEngine.abandonStrandedRiders(world)
                    }
                    11L -> {
                        val ahead = if (stop < train.timetable.size - 1) BoardingEngine.callsAhead(world, train, stop).let { "${it.first}...${it.last}" } else "-"
                        result = "$ahead ${BoardingEngine.directionEnd(world, train, stop)} ${BoardingEngine.riderCount(world, train.id)} " +
                            "${BoardingEngine.riders(world, train.id).size}"
                    }
                    12L -> {
                        val now = GameTime(world.operations.clock.seconds + 60L * (1L + r.int(6)))
                        world = world.copy(operations = world.operations.copy(clock = now))
                        arrivals()
                    }
                    else -> result = "${take(BoardingEngine.boardPassengers(asked(), train, stop))}"
                }
                digest.add("o $op $result ${state()}")
            }
            for (wrong in 0..8) {
                val riders = world.riders.firstOrNull() ?: break
                val first = riders.groups[0]
                fun firstGroup(group: BoardingEngine.RidingGroup) = riders.copy(groups = listOf(group) + riders.groups.drop(1))
                val changed = when (wrong) {
                    0 -> riders
                    1 -> riders.copy(groups = emptyList())
                    2 -> riders.copy(groups = riders.groups + first)
                    3 -> firstGroup(first.copy(count = 0L))
                    4 -> firstGroup(first.copy(count = 5_633L))
                    5 -> firstGroup(first.copy(destination = first.origin, count = 1L))
                    6 -> firstGroup(first.copy(origin = 77L, count = 1L))
                    7 -> riders.copy(groups = riders.groups.reversed())
                    else -> firstGroup(first.copy(count = 5_632L))
                }
                val bad = listOf(changed) + world.riders.drop(1)
                val back = reads { MultiRegionJson.list(MultiRegionJson.parse(json(bad)), BoardingEngine.TrainRiders::fromJson) }
                digest.add("j $wrong ${back?.let { "${it == bad}" } ?: "refused"} ${BoardingEngine.riderProblem(world.copy(riders = bad)) ?: "-"}")
            }
            digest.add("z ${BoardingEngine.riderProblem(world.copy(riders = world.riders.reversed())) ?: "-"}")
        }
        assertEquals("19116 468cfce09e6224ee28904c1550211536d5fafc2c51dba3bd505564ccd50b3be8", digest.result)
    }

    // endregion
}
