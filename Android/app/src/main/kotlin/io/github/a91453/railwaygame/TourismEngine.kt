package io.github.a91453.railwaygame

/*
 * Decision 2188 (iOS decisions 174, 250, 286, 324, 361, 499, 533, 551, 586,
 * 587, 589, 601, 684, 695, 769, 772, 773, 774, 880, 894, 1004, 1107, 1236,
 * 1250, 2065 and 2176): sights, tourist demand, souvenir shops, feeder access
 * (cableway, ferry, bus), company sights (temple, night market, railway
 * museum), day-pass attraction chaining, midnight counting, settlement and
 * JSON encoding/decoding. A 1:1 port of GameCore's `Passenger/Tourism.swift`.
 *
 * Reuses [CatalogPlanPoint], [CatalogWorldBounds], [LandBlockPosition],
 * [LandBlockCell], [LandBlockUse], [LandBlockTerrain], [LandBlocksEngine],
 * [MapExpansion], [SubsidiaryRules], [SubsidiaryBuildingKind], [VenueWeather],
 * [HolidayKind], [GameHolidayCalendar], [StationDemandEngine],
 * [CivicRidersEngine], [DayPassDay], [DayPassSight], [DayPassEngine],
 * [PaxRouteCacheGraph], [PaxRouteCacheMemo], [PaxRouteCachePair],
 * [PaxRouteSearches], [PaxRouteChoice], [PassengerRoutesEngine],
 * [PaxJourneyRoutingMode], [PaxCrowdingWindow], [PaxCrowdingDay],
 * [ServiceLevelKind], [EconomyMode], [WorldRuleModifiers], [LedgerEntry],
 * [LedgerLine], [LedgerItem], [GameError], [GameErrorOutcome], [GameTime],
 * [Money], [SeedDraw] and [MultiRegionJson].
 *
 * Pure values, whole numbers only: what Swift mutates on `GameWorld`, this
 * takes as immutable values and returns as new values. GameCore stays the one
 * authority for a world's tourism, and nothing in the app reads this yet.
 * Where Swift traps on integer overflow this throws [ArithmeticException].
 * Change iOS first: the tests read the Swift source directly.
 */

/**
 * What kind of place an attraction is, which sets its season and hours
 * (iOS `AttractionKind`). Order matches Swift `allCases`: the first four are
 * drawn for open spots in [TourismEngine.foundAttractions].
 */
internal enum class AttractionKind(override val rawValue: String) : MultiRegionRawValue {
    COAST("coast"),
    MOUNTAIN("mountain"),
    HOT_SPRING("hotSpring"),
    TOWN("town"),
    NIGHT_MARKET("nightMarket"),
    LANDMARK("landmark"),
    MUSEUM("museum"),
    TEMPLE("temple"),
    HARBOUR("harbour"),
    ;

    companion object {
        fun fromJson(json: JsonValue): AttractionKind = MultiRegionJson.asEnum(json)
    }
}

/** A place tourists go to (iOS `Attraction`). */
internal data class Attraction(
    /** Raw value of `AttractionID`; negative for company sights. */
    val id: Long,
    val name: String,
    val englishName: String,
    val point: CatalogPlanPoint,
    val kind: AttractionKind,
    /** The rating before any shop, in hundredths of a star, 100 to 500. */
    val baseStars: Long,
    /** The souvenir shop's level, 0 to [TourismEngine.MAXIMUM_SOUVENIR_LEVEL]. */
    val souvenir: Long = 0L,
    /** Tourists of the day that last ended. */
    val yesterday: Long = 0L,
    /** Tourists of the year so far. */
    val thisYear: Long = 0L,
    /** Tourists of the year before. */
    val lastYear: Long = 0L,
) : MultiRegionEncodable {
    /** This attraction with a souvenir shop of [level], to ask what it would do. */
    fun withSouvenir(level: Long): Attraction = copy(souvenir = level)

    /** The rating now, in hundredths of a star (at most 500). */
    val stars: Long
        get() = minOf(500L, Math.addExact(baseStars, Math.multiplyExact(TourismEngine.STARS_PER_SOUVENIR_LEVEL, souvenir)))

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "name" to MultiRegionJson.text(name),
        "englishName" to MultiRegionJson.text(englishName),
        "x" to MultiRegionJson.number(point.x),
        "y" to MultiRegionJson.number(point.y),
        "kind" to kind.toJson(),
        "baseStars" to MultiRegionJson.number(baseStars),
        "souvenir" to souvenir.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "yesterday" to yesterday.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "thisYear" to thisYear.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "lastYear" to lastYear.takeIf { it != 0L }?.let(MultiRegionJson::number),
    )

    companion object {
        fun fromJson(json: JsonValue): Attraction {
            val members = MultiRegionJsonObject(json)
            return Attraction(
                id = members.long("id"),
                name = members.text("name"),
                englishName = members.text("englishName"),
                point = CatalogPlanPoint(x = members.long("x"), y = members.long("y")),
                kind = members.enum("kind"),
                baseStars = members.long("baseStars"),
                souvenir = members.optional("souvenir")?.let(MultiRegionJson::asLong) ?: 0L,
                yesterday = members.optional("yesterday")?.let(MultiRegionJson::asLong) ?: 0L,
                thisYear = members.optional("thisYear")?.let(MultiRegionJson::asLong) ?: 0L,
                lastYear = members.optional("lastYear")?.let(MultiRegionJson::asLong) ?: 0L,
            )
        }
    }
}

/** Why an attraction draws no tourists today, or [OK] (iOS `AttractionStatus`). */
internal enum class AttractionStatus(override val rawValue: String) : MultiRegionRawValue {
    OK("ok"),
    NO_STATION("noStation"),
    NO_SOURCE("noSource"),
    TYPHOON("typhoon"),
}

/** The world's attractions (iOS `Tourism`, decision 174). */
internal data class Tourism(
    val attractions: List<Attraction> = emptyList(),
    /** Calendar year the counters are for (`GameCalendar.year(ofDay:)`). */
    val year: Long = 0L,
    val nextID: Long = 1L,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "attractions" to MultiRegionJson.array(attractions),
        "year" to year.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "nextID" to MultiRegionJson.number(nextID),
    )

    companion object {
        fun fromJson(json: JsonValue): Tourism {
            val members = MultiRegionJsonObject(json)
            return Tourism(
                attractions = members.list("attractions", Attraction::fromJson),
                year = members.optional("year")?.let(MultiRegionJson::asLong) ?: 0L,
                nextID = members.long("nextID"),
            )
        }
    }
}

/** What takes tourists on from a railway station to a sight no station serves on foot (iOS `FeederAccess.Feeder`). */
internal sealed interface TourismFeeder {
    data class Cableway(val id: Long) : TourismFeeder
    data class Bus(val id: Long) : TourismFeeder
    data class Ferry(val id: Long) : TourismFeeder
}

/** How tourists reach a sight no station serves on foot (iOS `FeederAccess`). */
internal data class TourismFeederAccess(
    val station: Long,
    val feeder: TourismFeeder,
)

/**
 * The tourists' trips between stations, for one day: by origin and then
 * destination, outbound and back, plus pre-apportioned hourly flows (iOS `TouristFlows`).
 */
internal data class TouristFlows(
    val pairs: Map<Long, Map<Long, Pair>> = emptyMap(),
    val feederRides: Map<TourismFeeder, Long> = emptyMap(),
) {
    /** One origin–destination pair's outbound, return, and pre-apportioned hourly flows (iOS `TouristFlows.Pair`). */
    data class Pair(
        val outbound: Long = 0L,
        val back: Long = 0L,
        /** Pre-apportioned 24-hour trips (schools, hospitals, venues, timed sight kinds); empty for none. */
        val hours: List<Long> = emptyList(),
    ) {
        val total: Long
            get() = Math.addExact(Math.addExact(outbound, back), hours.fold(0L, Math::addExact))
    }

    val isEmpty: Boolean get() = pairs.isEmpty()

    fun trips(from: Long, to: Long): Long = pairs[from]?.get(to)?.total ?: 0L

    /** The pair's trips in each hour: outbound by scenic arrival, return by scenic departure, plus [Pair.hours]. */
    fun hourly(from: Long, to: Long): List<Long> {
        val pair = pairs[from]?.get(to) ?: return List(24) { 0L }
        val out = CivicRidersEngine.apportion(pair.outbound, weights(arrival = true))
        val back = CivicRidersEngine.apportion(pair.back, weights(arrival = false))
        val tourists = List(24) { h -> Math.addExact(out[h], back[h]) }
        return if (pair.hours.isEmpty()) tourists else List(24) { h -> Math.addExact(tourists[h], pair.hours[h]) }
    }

    fun adding(outbound: Long, back: Long, from: Long, to: Long): TouristFlows {
        val row = pairs[from].orEmpty().toMutableMap()
        val existing = row[to] ?: Pair()
        row[to] = existing.copy(
            outbound = Math.addExact(existing.outbound, outbound),
            back = Math.addExact(existing.back, back),
        )
        val updated = pairs.toMutableMap()
        updated[from] = row
        return copy(pairs = updated)
    }

    fun adding(hours: List<Long>, from: Long, to: Long): TouristFlows {
        val row = pairs[from].orEmpty().toMutableMap()
        val existing = row[to] ?: Pair()
        val mergedHours = if (existing.hours.isEmpty()) {
            hours.toList()
        } else {
            existing.hours.zip(hours) { a, b -> Math.addExact(a, b) }
        }
        row[to] = existing.copy(hours = mergedHours)
        val updated = pairs.toMutableMap()
        updated[from] = row
        return copy(pairs = updated)
    }

    fun addingFeederRides(feeder: TourismFeeder, rides: Long): TouristFlows {
        val updated = feederRides.toMutableMap()
        updated[feeder] = Math.addExact(updated[feeder] ?: 0L, rides)
        return copy(feederRides = updated)
    }

    companion object {
        private val ARRIVAL_WEIGHTS: List<Long> = (0..<24).map { h ->
            Math.multiplyExact(StationDemandEngine.DAY_SHAPE[h], StationDemandEngine.SCENIC_ARRIVALS[h])
        }
        private val DEPARTURE_WEIGHTS: List<Long> = (0..<24).map { h ->
            Math.multiplyExact(StationDemandEngine.DAY_SHAPE[h], StationDemandEngine.SCENIC_DEPARTURES[h])
        }

        internal fun weights(arrival: Boolean): List<Long> = if (arrival) ARRIVAL_WEIGHTS else DEPARTURE_WEIGHTS
    }
}

/** A station a sightseeing train calls at and the most stars any sightseeing train calling there adds. */
internal data class TourismSightseeingStop(
    val point: CatalogPlanPoint,
    val stars: Long,
)

/** One company building acting as a sight (temple, night market, or railway museum). */
internal data class TourismCompanySight(
    val building: Long,
    val sight: Attraction,
    val sharing: Long,
)

/** A station tourists may set out from, with outside flag and catchment residents. */
internal data class TourismCandidate(
    val station: Long,
    val outside: Boolean,
    val residents: Long,
)

/** One chosen source station and its total tourist weight. */
internal data class TourismSource(
    val station: Long,
    val weight: Long,
)

/** One pattern of a passenger line as read for sightseeing train calls. */
internal data class TourismPatternInfo(
    val trains: List<Long> = emptyList(),
    val calls: List<Int> = emptyList(),
)

/** One line as read by [TourismEngine]. */
internal data class TourismLineInfo(
    val id: Long,
    val isFreight: Boolean = false,
    val stops: List<Long>,
    val trains: List<Long> = emptyList(),
    val patterns: List<TourismPatternInfo> = emptyList(),
    val window: PaxCrowdingWindow = PaxCrowdingWindow.AllDay,
    val hasTrainsCalling: (station: Long) -> Boolean = { station -> station in stops },
    val setsTrains: (ServiceLevelKind) -> Boolean = { true },
    val routeLineInfo: PaxRouteLineInfo? = null,
)

/** One train as read for sightseeing stars and railway museum exhibits. */
internal data class TourismTrainInfo(
    val id: Long,
    /** Row index in the train-type catalog (iOS `TrainType.row`), or `null` for standard car. */
    val typeRow: Int? = null,
    /** Sightseeing stars added by this train's type (iOS `TrainType.sightseeingStars`). */
    val sightseeingStars: Long = 0L,
)

/** One company-placed building as read by [TourismEngine]. */
internal data class TourismBuildingInfo(
    val id: Long,
    val kind: SubsidiaryBuildingKind,
    val centre: CatalogPlanPoint,
    val visitors: Long = 0L,
    /** Sorted catalog row indices of train types collected as exhibits (railway museum). */
    val exhibits: List<Int> = emptyList(),
)

/** One ferry route as read by [TourismEngine.ferryAccess]. */
internal data class TourismFerryRoute(
    val id: Long,
    val hasHeadway: Boolean,
    val piers: List<LandBlockPosition>,
    val isOpenWithDepartures: (day: Long) -> Boolean = { true },
)

/** One stop of a cableway. */
internal data class TourismCablewayStop(
    val cell: LandBlockPosition,
    val boards: Boolean = true,
)

/** The station and stop index where a cableway meets the railway. */
internal data class TourismCablewayTransfer(
    val station: Long,
    val stop: Int,
)

/** One cableway as read by [TourismEngine.cablewayAccess]. */
internal data class TourismCableway(
    val id: Long,
    val transfer: TourismCablewayTransfer?,
    val stops: List<TourismCablewayStop>,
    val isOpen: (day: Long) -> Boolean = { true },
)

/** One bus route as read by [TourismEngine.busAccess] and [TourismEngine.busTouristTransfer]. */
internal data class TourismBusRoute(
    val id: Long,
    val dailyDepartures: Long,
    /** Feeder's own station, or `null` for a city bus route. */
    val station: Long?,
    val stops: List<LandBlockPosition>,
)

/** Station and stop index where a bus route meets the railway (iOS `BusTransfer`). */
internal data class TourismBusTransfer(
    val station: Long,
    val stop: Int,
)

/** One station as read by [TourismEngine]. */
internal data class TourismStationInfo(
    val id: Long,
    val point: CatalogPlanPoint,
    val allowsService: Boolean = true,
    val allowsEntry: Boolean = true,
    val hasDemand: Boolean = true,
    val isOutsideConnection: Boolean = false,
    val residents: Long = 0L,
)

/** Active typhoon geometry as read by [TourismEngine]. */
internal data class TourismTyphoon(
    val start: Long,
    val end: Long,
    val centre: CatalogPlanPoint,
    val radius: Long,
) {
    fun isActive(day: Long): Boolean = start <= day && day < end

    fun covers(point: CatalogPlanPoint): Boolean {
        val dx = Math.subtractExact(point.x, centre.x)
        val dy = Math.subtractExact(point.y, centre.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)) <= Math.multiplyExact(radius, radius)
    }
}

/** Shared cache across multiple [TourismEngine.attractionStatus] queries on the same day (iOS `AttractionStatusAsked`). */
internal class TourismStatusAsked(val day: Long) {
    var graphResolved: Boolean = false
    var graph: PaxRouteCacheGraph? = null
    var candidates: List<TourismCandidate>? = null
    val reaches: MutableMap<Pair<Long, Long>, Boolean> = HashMap()
}

/** Result of [TourismEngine.setTourism]: updated tourism, disposed souvenir shop attraction IDs, and whether passenger plan resets. */
internal data class TourismSetResult(
    val tourism: Tourism?,
    val disposedShopOwners: List<Long>,
    val invalidatesPassengerPlan: Boolean,
)

/** Result of [TourismEngine.investInSouvenirShop]. */
internal data class TourismSouvenirInvestment(
    val tourism: Tourism,
    val balance: Money,
    val recordedOwner: Long,
    val recordedCost: Money,
)

/** Result of [TourismEngine.touristFlows]. */
internal data class TourismFlowsResult(
    val flows: TouristFlows,
    val arrivals: Map<Long, Long>,
    val passes: DayPassDay,
)

/** Result of [TourismEngine.closeTourismDay]. */
internal data class TourismCloseDayResult(
    val tourism: Tourism?,
    val placedBuildings: List<TourismBuildingInfo>,
    val feederRides: Map<TourismFeeder, Long>,
    val arrivals: Map<Long, Long>,
)

/** Pure-value snapshot of world state read by [TourismEngine]. */
internal data class TourismWorld(
    val bounds: CatalogWorldBounds,
    val now: GameTime = GameTime.ZERO,
    val tourism: Tourism? = null,
    val balance: Money = Money.ZERO,
    val economyMode: EconomyMode = EconomyMode.FREE,
    val dayPassPrice: Money? = null,
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val routingMode: PaxJourneyRoutingMode = PaxJourneyRoutingMode.DIRECT,
    val serviceDay: PaxCrowdingDay = PaxCrowdingDay.STANDARD,
    val stations: List<TourismStationInfo> = emptyList(),
    val lines: List<TourismLineInfo> = emptyList(),
    val trains: List<TourismTrainInfo> = emptyList(),
    val placedBuildings: List<TourismBuildingInfo> = emptyList(),
    val ferryRoutes: List<TourismFerryRoute> = emptyList(),
    val cableways: List<TourismCableway> = emptyList(),
    val busRoutes: List<TourismBusRoute> = emptyList(),
    val landCells: List<LandBlockCell> = emptyList(),
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    val hasAirports: Boolean = false,
    val hasCoachStops: Boolean = false,
    val airportTouristWeights: () -> Map<Long, Long> = { emptyMap() },
    val holidayKind: (day: Long) -> HolidayKind? = { null },
    val weatherAt: (day: Long, point: CatalogPlanPoint) -> VenueWeather = { _, _ -> VenueWeather.CLEAR },
    val typhoonsOnDay: (day: Long) -> List<TourismTyphoon> = { emptyList() },
    val directReaches: (from: Long, to: Long) -> Boolean = { _, _ -> false },
    val passFare: (from: Long, to: Long) -> Money = { _, _ -> Money.ZERO },
    val buildCountingGraph: ((day: Long) -> PaxRouteCacheGraph)? = null,
    val buildCurrentGraph: (() -> PaxRouteCacheGraph)? = null,
    val addExtraFlows: (day: Long, flows: TouristFlows, reaches: (Long, Long) -> Boolean) -> TouristFlows = { _, f, _ -> f },
)

/**
 * Pure-value rules of `Sources/GameCore/Passenger/Tourism.swift`.
 */
internal object TourismEngine {
    const val MAXIMUM_SOUVENIR_LEVEL: Long = 2L
    const val STARS_PER_HOTEL: Long = 25L
    const val HOTELS_COUNTED: Long = 2L
    const val STARS_PER_SIGHTSEEING_TRAIN: Long = 50L
    const val STARS_PER_LUXURY_TRAIN: Long = 100L
    const val STARS_PER_ROUND_ISLAND_TRAIN: Long = 75L
    const val STARS_PER_STEAM_TRAIN: Long = 125L
    const val TEMPLE_STARS: Long = 200L
    const val NIGHT_MARKET_STARS: Long = 250L
    const val MUSEUM_STARS: Long = 150L
    const val STARS_PER_EXHIBIT: Long = 15L
    const val EXHIBITS_COUNTED: Long = 12L
    const val HOTEL_STAY_PERMILLE: Long = 80L
    const val STARS_PER_SOUVENIR_LEVEL: Long = 25L
    const val SOUVENIR_COST: Long = 90_000_000L
    const val SPEND_PER_LEVEL: Long = 1_200L
    const val UPKEEP_PER_DAY: Long = 50L
    const val REACH: Long = 51_200L
    const val CAPTURE_RATE: Long = 200L
    const val OUTSIDE_WEIGHT: Long = 200_000L
    const val BUSIEST_SOURCES: Int = 5
    const val MAXIMUM_ATTRACTIONS: Int = 256
    const val BUS_STOP_REACH: Long = 400L * LandBlocksEngine.UNITS_PER_METRE
    const val MAXIMUM_ACCRUED: Long = 1L shl 50
    const val TEMPLE_NEW_MOON_FACTOR: Long = 1_500L
    const val TEMPLE_SPRING_FESTIVAL_FACTOR: Long = 1_250L
    const val MUSEUM_RAIN_FACTOR: Long = 1_100L
    const val HARBOUR_RAIN_FACTOR: Long = 600L
    const val HARBOUR_THUNDERSTORM_FACTOR: Long = 300L

    private const val MINUTES_PER_DAY: Long = 1_440L

    val POTENTIAL: List<Long> = listOf(300L, 800L, 2_000L, 4_500L, 9_000L)

    val NIGHT_MARKET_ARRIVALS: List<Long> = listOf(
        107, 107, 107, 107, 107, 107, 107, 107, 107, 107, 107, 107,
        107, 112, 148, 342, 1030, 2559, 4512, 5462, 4512, 2559, 1030, 342,
    )
    val NIGHT_MARKET_DEPARTURES: List<Long> = listOf(
        128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128,
        128, 128, 128, 129, 131, 165, 411, 1433, 3747, 6155, 6155, 3747,
    )
    val MUSEUM_ARRIVALS: List<Long> = listOf(
        51, 51, 51, 51, 53, 70, 157, 478, 1310, 2775, 4379, 5101,
        4379, 2775, 1310, 478, 157, 70, 53, 51, 51, 51, 51, 51,
    )
    val MUSEUM_DEPARTURES: List<Long> = listOf(
        69, 69, 69, 69, 69, 69, 69, 69, 69, 69, 69, 86,
        252, 1148, 3594, 6439, 6439, 3594, 1148, 252, 86, 69, 69, 69,
    )
    val TEMPLE_ARRIVALS: List<Long> = listOf(
        113, 113, 114, 126, 210, 573, 1510, 2833, 3510, 2833, 1510, 573,
        210, 129, 140, 262, 678, 1487, 2255, 2255, 1487, 678, 262, 138,
    )
    val TEMPLE_DEPARTURES: List<Long> = listOf(
        114, 114, 114, 114, 118, 151, 337, 963, 2180, 3336, 3336, 2180,
        963, 338, 152, 126, 179, 421, 1047, 1932, 2385, 1932, 1047, 421,
    )
    val LANDMARK_ARRIVALS: List<Long> = listOf(
        53, 55, 59, 71, 96, 147, 243, 404, 651, 990, 1406, 1854,
        2262, 2550, 2654, 2550, 2262, 1854, 1406, 990, 651, 404, 243, 147,
    )
    val LANDMARK_DEPARTURES: List<Long> = listOf(
        61, 61, 61, 61, 61, 62, 63, 68, 82, 117, 196, 354,
        632, 1056, 1613, 2227, 2765, 3083, 3083, 2765, 2227, 1613, 1056, 632,
    )
    val HARBOUR_ARRIVALS: List<Long> = listOf(
        113, 113, 113, 113, 113, 113, 117, 145, 299, 819, 1830, 2794,
        2822, 2016, 1525, 2016, 2822, 2794, 1830, 819, 299, 145, 117, 113,
    )
    val HARBOUR_DEPARTURES: List<Long> = listOf(
        113, 113, 113, 113, 113, 113, 113, 114, 117, 145, 299, 819,
        1831, 2793, 2803, 1912, 1203, 1464, 2412, 2948, 2381, 1277, 496, 194,
    )

    const val BLANK_NIGHT_MARKET_NAME: String = "Night Market"
    const val BLANK_HARBOUR_NAME: String = "Fishing Harbour"

    val BLANK_SIGHT_KINDS: Map<String, AttractionKind> = mapOf(
        "Mazu Temple" to AttractionKind.TEMPLE,
        "Confucius Temple" to AttractionKind.TEMPLE,
        "Museum" to AttractionKind.MUSEUM,
        "Old Town Gate" to AttractionKind.LANDMARK,
    )

    val SIGHT_KINDS_BY_NAME: Map<String, AttractionKind> = buildMap {
        putAll(BLANK_SIGHT_KINDS)
        val landmarks = listOf(
            "85 Sky Tower", "Anping Old Fort", "Baguashan Buddha", "Changhua Roundhouse", "Chiang Kai-shek Memorial Hall",
            "Chihkan Tower", "Cihu", "Danjiang Bridge", "Fort San Domingo", "Hengchun Old Town", "Luce Memorial Chapel",
            "National Taichung Theater", "Old Iron Bridge of Dashu", "Sun Yat-sen Memorial Hall", "Taipei 101",
            "Taoyuan Martyrs' Shrine", "Taozhu Yinyuan", "Wanjin Basilica", "Weiwuying", "Xiluo Bridge",
        )
        val museums = listOf(
            "921 Earthquake Museum", "Chimei Museum", "Juming Museum", "Lanyang Museum", "Miaoli Railway Museum",
            "National Museum of Taiwan History", "National Palace Museum", "Shanshang Water Museum",
            "Southern Branch of the Palace Museum", "Yuanli Rush Weaving Museum",
        )
        val temples = listOf(
            "Beigang Chaotian Temple", "Chung Tai Chan Monastery", "Dajia Jenn Lann Temple", "Donglong Temple", "Fo Guang Shan",
            "Hsinchu City God Temple", "Lungshan Temple", "Madou Daitian Temple", "Nankunshen Daitian Temple", "Qingxiu Temple",
            "Tainan Confucius Temple", "Xingang Fengtian Temple", "Zhulinshan Guanyin Temple",
        )
        for (name in landmarks) put(name, AttractionKind.LANDMARK)
        for (name in museums) put(name, AttractionKind.MUSEUM)
        for (name in temples) put(name, AttractionKind.TEMPLE)
    }

    val HARBOUR_NAMES: Set<String> = setOf(
        "Dongshi Fisherman's Wharf", "Keziliao Fishing Port", "Nanfang'ao", "Nanliao Fishing Port", "Tamsui Fisherman's Wharf",
        "Wanggong Fishing Port", "Wuqi Fishing Port", "Yong'an Fishing Port", "Zhengbin Fishing Port", "Zhuwei Fishing Port",
        BLANK_HARBOUR_NAME,
    )

    val ATTRACTION_NAMES: Map<AttractionKind, List<Pair<String, String>>> = mapOf(
        AttractionKind.COAST to listOf(
            "海岬燈塔" to "Cape Lighthouse", "白沙灣" to "White Sand Bay", "礁岩海岸" to "Reef Coast", "漁港碼頭" to "Fishing Harbour",
            "夕陽海堤" to "Sunset Seawall", "貝殼沙灘" to "Shell Beach", "海蝕洞" to "Sea Caves", "紅樹林" to "Mangrove Shore",
            "觀浪步道" to "Wave-watching Trail", "濕地鳥園" to "Wetland Bird Park", "藍色海灣" to "Blue Bay", "防風林海岸" to "Windbreak Coast",
            "岬角草原" to "Headland Meadow", "鹽田" to "Salt Pans", "潮間帶" to "Tidal Flats", "沙丘" to "Sand Dunes",
        ),
        AttractionKind.MOUNTAIN to listOf(
            "雲海山頂" to "Sea-of-Clouds Peak", "森林步道" to "Forest Trail", "高山湖" to "Alpine Lake", "瀑布谷" to "Waterfall Valley",
            "茶園山坡" to "Tea Hills", "神木林" to "Giant Tree Grove", "吊橋峽谷" to "Suspension Bridge Gorge", "楓紅山谷" to "Maple Valley",
            "觀日峰" to "Sunrise Peak", "竹林小徑" to "Bamboo Path", "櫻花林道" to "Cherry Blossom Road", "螢火蟲谷" to "Firefly Valley",
            "水庫湖畔" to "Reservoir Shore", "石壁步道" to "Cliff Trail", "高山牧場" to "Highland Ranch", "星空草原" to "Starlit Meadow",
        ),
        AttractionKind.HOT_SPRING to listOf(
            "溫泉鄉" to "Hot Spring Village", "湯谷溫泉" to "Hot Valley Spa", "碧潭溫泉" to "Green Pool Spa", "冷泉公園" to "Cold Spring Park",
            "泥漿溫泉" to "Mud Spring", "溪畔湯屋" to "Riverside Baths", "硫磺谷" to "Sulphur Valley", "地熱谷" to "Thermal Valley",
            "山中湯宿" to "Mountain Spa Inn", "竹林溫泉" to "Bamboo Grove Spa", "碳酸泉" to "Soda Spring", "雲霧溫泉" to "Misty Spa",
            "櫻花溫泉" to "Blossom Spa", "足湯廣場" to "Foot Bath Square", "野溪溫泉" to "Wild Creek Spring", "溫泉老街" to "Spa Street",
        ),
        AttractionKind.TOWN to listOf(
            "老街" to "Old Street", "古城門" to "Old Town Gate", "市集廣場" to "Market Square", "夜市" to "Night Market",
            "媽祖廟" to "Mazu Temple", "糖廠" to "Sugar Mill", "舊車站" to "Old Station", "眷村" to "Military Village",
            "紅磚古厝" to "Red Brick Mansion", "文創園區" to "Creative Park", "藝術村" to "Art Village", "主題樂園" to "Theme Park",
            "博物館" to "Museum", "觀光工廠" to "Factory Tour", "燈會廣場" to "Lantern Square", "孔廟" to "Confucius Temple",
        ),
    )

    // region Pure rating, schedule and factor formulas

    /** Noon on game day [day] (iOS `Tourism.countedAt(day:)`). */
    fun countedAt(day: Long): GameTime =
        GameTime(Math.addExact(Math.multiplyExact(day, GameTime.SECONDS_PER_DAY), GameTime.SECONDS_PER_DAY / 2L))

    /** Noon when [window] runs then; otherwise the middle of its hours (iOS `Tourism.countedAt(day:window:)`). */
    fun countedAt(day: Long, window: PaxCrowdingWindow): GameTime {
        val noon = countedAt(day)
        if (window !is PaxCrowdingWindow.Hours || window.contains(minuteOfDay(noon))) return noon
        val middle = ((window.open.toLong() + window.close.toLong()) / 2L) % MINUTES_PER_DAY
        return GameTime(
            Math.addExact(
                Math.multiplyExact(day, GameTime.SECONDS_PER_DAY),
                Math.multiplyExact(middle, GameTime.SECONDS_PER_MINUTE),
            ),
        )
    }

    /**
     * When on game day [day] a line with [window] is read for its tourists
     * (iOS `Tourism.countedAt(day:line:serviceDay:)`).
     */
    fun countedAt(
        day: Long,
        window: PaxCrowdingWindow,
        serviceDay: PaxCrowdingDay,
        setsTrains: (ServiceLevelKind) -> Boolean,
    ): GameTime {
        val preferred = countedAt(day, window)
        fun runs(minute: Int): Boolean = window.contains(minute) && setsTrains(serviceDay.level(minute))
        if (runs(minuteOfDay(preferred))) return preferred
        val starts = ArrayList<Int>(serviceDay.bands.size + 1)
        for (band in serviceDay.bands) starts.add(band.start)
        if (window is PaxCrowdingWindow.Hours) starts.add(window.open)
        val minute = starts.sorted().firstOrNull(::runs) ?: return preferred
        return GameTime(
            Math.addExact(
                Math.multiplyExact(day, GameTime.SECONDS_PER_DAY),
                Math.multiplyExact(minute.toLong(), GameTime.SECONDS_PER_MINUTE),
            ),
        )
    }

    /** Rating of a railway museum with [exhibits] exhibits, before hotels or trains (iOS `Tourism.museumStars(exhibits:)`). */
    fun museumStars(exhibits: Long): Long =
        Math.addExact(MUSEUM_STARS, Math.multiplyExact(STARS_PER_EXHIBIT, maxOf(0L, minOf(EXHIBITS_COUNTED, exhibits))))

    /** Arrival and departure hourly curves for [kind], or `null` for scenic-curve kinds (iOS `Tourism.hours(of:)`). */
    fun hours(kind: AttractionKind): Pair<List<Long>, List<Long>>? = when (kind) {
        AttractionKind.NIGHT_MARKET -> NIGHT_MARKET_ARRIVALS to NIGHT_MARKET_DEPARTURES
        AttractionKind.MUSEUM -> MUSEUM_ARRIVALS to MUSEUM_DEPARTURES
        AttractionKind.TEMPLE -> TEMPLE_ARRIVALS to TEMPLE_DEPARTURES
        AttractionKind.LANDMARK -> LANDMARK_ARRIVALS to LANDMARK_DEPARTURES
        AttractionKind.HARBOUR -> HARBOUR_ARRIVALS to HARBOUR_DEPARTURES
        AttractionKind.COAST, AttractionKind.MOUNTAIN, AttractionKind.HOT_SPRING, AttractionKind.TOWN -> null
    }

    /** Potential tourists a day at [stars] hundredths of a star (iOS `Tourism.potentialTourists(stars:)`). */
    fun potentialTourists(stars: Long): Long {
        val clamped = maxOf(100L, minOf(500L, stars))
        val low = (clamped / 100L - 1L).toInt()
        if (low >= 4) return POTENTIAL[4]
        val into = clamped - 100L * (low + 1L)
        return Math.addExact(POTENTIAL[low], Math.multiplyExact(POTENTIAL[low + 1] - POTENTIAL[low], into) / 100L)
    }

    /** Base day factor in thousandths: holiday, Saturday, Sunday or weekday (iOS `Tourism.dayFactor(weekday:holiday:)`). */
    fun dayFactor(weekday: Int, holiday: Boolean): Long {
        if (holiday) return 2_000L
        return when (weekday) {
            6 -> 1_600L
            0 -> 1_300L
            else -> 600L
        }
    }

    /** Day factor of a sight of [kind] in thousandths (iOS `Tourism.dayFactor(_:weekday:holiday:dayOfMonth:)`). */
    fun dayFactor(kind: AttractionKind, weekday: Int, holiday: HolidayKind?, dayOfMonth: Int): Long {
        val base = dayFactor(weekday = weekday, holiday = holiday != null)
        return when (kind) {
            AttractionKind.MUSEUM -> if (weekday == 1 && holiday == null) 0L else base
            AttractionKind.TEMPLE -> {
                var factor = base
                if (dayOfMonth == 1 || dayOfMonth == 15) factor = Math.multiplyExact(factor, TEMPLE_NEW_MOON_FACTOR) / 1_000L
                if (holiday == HolidayKind.SPRING_FESTIVAL) factor = Math.multiplyExact(factor, TEMPLE_SPRING_FESTIVAL_FACTOR) / 1_000L
                factor
            }
            AttractionKind.COAST, AttractionKind.MOUNTAIN, AttractionKind.HOT_SPRING,
            AttractionKind.TOWN, AttractionKind.NIGHT_MARKET, AttractionKind.LANDMARK, AttractionKind.HARBOUR,
            -> base
        }
    }

    /** Weather factor of [kind] for clear vs rain (iOS `Tourism.weatherFactor(_:clear:)`). */
    fun weatherFactor(kind: AttractionKind, clear: Boolean): Long =
        weatherFactor(kind, if (clear) VenueWeather.CLEAR else VenueWeather.RAIN)

    /** Weather factor of [kind] in thousandths (iOS `Tourism.weatherFactor(_:weather:)`). */
    fun weatherFactor(kind: AttractionKind, weather: VenueWeather): Long = when {
        weather == VenueWeather.CLEAR -> 1_000L
        kind == AttractionKind.MUSEUM -> MUSEUM_RAIN_FACTOR
        weather == VenueWeather.RAIN && kind == AttractionKind.HARBOUR -> HARBOUR_RAIN_FACTOR
        weather == VenueWeather.THUNDERSTORM && kind == AttractionKind.HARBOUR -> HARBOUR_THUNDERSTORM_FACTOR
        else -> 700L
    }

    /** Season factor of [kind] in [month] (1 to 12), in thousandths (iOS `Tourism.seasonFactor(_:month:)`). */
    fun seasonFactor(kind: AttractionKind, month: Int): Long {
        when (kind) {
            AttractionKind.COAST -> {
                if (month in 6..8) return 1_500L
                if (month == 12 || month <= 2) return 500L
            }
            AttractionKind.MOUNTAIN -> {
                if (month == 10 || month == 11) return 1_300L
                if (month == 1 || month == 2) return 1_200L
                if (month == 7 || month == 8) return 800L
            }
            AttractionKind.HOT_SPRING -> {
                if (month >= 11 || month <= 2) return 1_400L
                if (month in 6..8) return 700L
            }
            AttractionKind.LANDMARK -> {
                if (month == 7 || month == 8) return 1_200L
                if (month == 1 || month == 2) return 1_100L
            }
            AttractionKind.MUSEUM -> {
                if (month == 7 || month == 8) return 1_200L
            }
            AttractionKind.HARBOUR -> {
                if (month == 12 || month == 1) return 900L
            }
            AttractionKind.TEMPLE -> {
                if (month == 4) return 1_300L
            }
            AttractionKind.TOWN, AttractionKind.NIGHT_MARKET -> Unit
        }
        return 1_000L
    }

    /** Tourists who set out by railway for an attraction of [stars] (iOS `Tourism.tourists(stars:day:season:weather:)`). */
    fun tourists(stars: Long, day: Long, season: Long, weather: Long): Long {
        val scale = 1_000_000_000_000L
        val prod = Math.multiplyExact(
            Math.multiplyExact(Math.multiplyExact(Math.multiplyExact(potentialTourists(stars), day), season), weather),
            CAPTURE_RATE,
        )
        return Math.addExact(prod, scale / 2L) / scale
    }

    /** Total visitors however they come, before [CAPTURE_RATE] (iOS `Tourism.visitors(stars:day:season:weather:)`). */
    fun visitors(stars: Long, day: Long, season: Long, weather: Long): Long {
        val scale = 1_000_000_000L
        val prod = Math.multiplyExact(
            Math.multiplyExact(Math.multiplyExact(potentialTourists(stars), day), season),
            weather,
        )
        return Math.addExact(prod, scale / 2L) / scale
    }

    /** What the day's [tourists] spend at a souvenir shop of [level] (iOS `Tourism.shopRevenue(tourists:level:)`). */
    fun shopRevenue(tourists: Long, level: Long): Money =
        Money(Math.multiplyExact(Math.multiplyExact(tourists, SPEND_PER_LEVEL), level))

    /** The negative sight ID for company building [buildingId] (iOS `GameWorld.companySightID(of:)`). */
    fun companySightID(buildingId: Long): Long = Math.negateExact(buildingId)

    // endregion

    // region Commands

    /**
     * Turns tourism on with [attractions], or off with `null`/empty
     * (iOS `GameWorld.setTourism(_:)`).
     */
    fun setTourism(current: Tourism?, attractions: List<Attraction>?, now: GameTime): TourismSetResult {
        val disposed = current?.attractions.orEmpty().filter { it.souvenir > 0L }.map { it.id }
        if (attractions == null || attractions.isEmpty()) {
            return TourismSetResult(
                tourism = null,
                disposedShopOwners = disposed,
                invalidatesPassengerPlan = current != null,
            )
        }
        val list = attractions.take(MAXIMUM_ATTRACTIONS).mapIndexed { offset, source ->
            Attraction(
                id = (offset + 1).toLong(),
                name = source.name,
                englishName = source.englishName,
                point = source.point,
                kind = source.kind,
                baseStars = maxOf(100L, minOf(500L, source.baseStars)),
            )
        }
        val day = dayIndex(now)
        return TourismSetResult(
            tourism = Tourism(attractions = list, year = GameHolidayCalendar.yearOfDay(day), nextID = (list.size + 1).toLong()),
            disposedShopOwners = disposed,
            invalidatesPassengerPlan = true,
        )
    }

    /**
     * Appends [attractions] after those tourism already holds, numbered from
     * `nextID`, capped at [MAXIMUM_ATTRACTIONS] (iOS `GameWorld.addAttractions(_:)`).
     */
    fun addAttractions(current: Tourism?, attractions: List<Attraction>): Pair<Tourism?, Boolean> {
        if (current == null || attractions.isEmpty()) return current to false
        val room = maxOf(0, MAXIMUM_ATTRACTIONS - current.attractions.size)
        if (room <= 0) return current to false
        val updated = current.attractions.toMutableList()
        var nextId = current.nextID
        for (source in attractions.take(room)) {
            updated.add(
                Attraction(
                    id = nextId,
                    name = source.name,
                    englishName = source.englishName,
                    point = source.point,
                    kind = source.kind,
                    baseStars = maxOf(100L, minOf(500L, source.baseStars)),
                ),
            )
            nextId = Math.addExact(nextId, 1L)
        }
        return current.copy(attractions = updated, nextID = nextId) to true
    }

    /** Renames every attraction whose English name equals [former] (iOS `GameWorld.renameAttraction`). */
    fun renameAttraction(current: Tourism?, former: String, name: String, englishName: String): Tourism? {
        if (current == null) return null
        var changed = false
        val updated = current.attractions.map { attraction ->
            if (attraction.englishName == former) {
                changed = true
                attraction.copy(name = name, englishName = englishName)
            } else {
                attraction
            }
        }
        return if (changed) current.copy(attractions = updated) else current
    }

    private enum class FoundPlace { LEISURE, WATER, STEEP, OPEN }

    private data class FoundCandidate(val point: CatalogPlanPoint, val place: FoundPlace)

    private data class FoundSpot(val point: CatalogPlanPoint, val place: FoundPlace, val key: String, val index: Int)

    /**
     * Generates deterministic blank-map attractions from [seed] across tiles
     * (iOS `GameWorld.foundAttractions(seed:)`).
     */
    fun foundAttractions(
        seed: UInt,
        bounds: CatalogWorldBounds,
        landCells: List<LandBlockCell>,
        terrain: LandBlockTerrain,
        current: Tourism?,
        now: GameTime,
    ): TourismSetResult {
        val draw = SeedDraw(seed)
        val tile = MapExpansion.TILE_LENGTH
        val columns = (bounds.width + tile - 1L) / tile
        val rows = (bounds.height + tile - 1L) / tile
        val middleRow = bounds.height / 2L / tile
        val middleCol = bounds.width / 2L / tile

        val candidates = ArrayList<FoundCandidate>()
        for (cell in landCells) {
            if (cell.use == LandBlockUse.LEISURE) {
                candidates.add(FoundCandidate(cellCentre(cell.row, cell.column), FoundPlace.LEISURE))
            }
        }
        for (run in terrain.steep) {
            var col = run.column
            while (col < run.end) {
                candidates.add(FoundCandidate(cellCentre(run.row, col), FoundPlace.STEEP))
                col += 1L
            }
        }
        for (run in terrain.water) {
            val beside = run.column - 1L
            if (beside >= 0L && !terrain.isWater(run.row, beside)) {
                candidates.add(FoundCandidate(cellCentre(run.row, beside), FoundPlace.WATER))
            }
        }

        val margin = 600L * LandBlocksEngine.UNITS_PER_METRE
        val spacing = 3_000L * LandBlocksEngine.UNITS_PER_METRE
        val spacingSquared = spacing * spacing
        val chosen = ArrayList<FoundSpot>()
        fun far(point: CatalogPlanPoint): Boolean = chosen.all { other ->
            val dx = Math.subtractExact(other.point.x, point.x)
            val dy = Math.subtractExact(other.point.y, point.y)
            Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)) >= spacingSquared
        }

        val tiles = ArrayList<Pair<Long, Long>>()
        tiles.add(middleRow to middleCol)
        for (row in 0L..<rows) {
            for (column in 0L..<columns) {
                if (row != middleRow || column != middleCol) tiles.add(row to column)
            }
        }

        for ((row, column) in tiles) {
            val key = if (row == middleRow && column == middleCol) "tourism." else "tourism.$row.$column."
            val west = column * tile
            val north = row * tile
            val east = minOf(west + tile, bounds.width)
            val south = minOf(north + tile, bounds.height)
            val inside = candidates.filter {
                it.point.x >= west && it.point.x < west + tile && it.point.y >= north && it.point.y < north + tile
            }
            var wanted = draw.roll("${key}count", 3L..5L).toInt()
            if (columns * rows > 1L) {
                val area = (east - west) * (south - north)
                val tileArea = tile * tile
                wanted = ((wanted.toLong() * area + tileArea / 2L) / tileArea).toInt()
            }
            var found = 0
            var attempt = 0
            while (found < wanted && attempt < 200 && chosen.size < MAXIMUM_ATTRACTIONS) {
                val point: CatalogPlanPoint
                val place: FoundPlace
                if (inside.isNotEmpty() && attempt < 100) {
                    val pick = inside[draw.roll("${key}pick.$attempt", 0L..(inside.size - 1).toLong()).toInt()]
                    point = pick.point
                    place = pick.place
                } else {
                    val x = draw.roll("${key}x.$attempt", (west + margin)..maxOf(west + margin, east - margin))
                    val y = draw.roll("${key}y.$attempt", (north + margin)..maxOf(north + margin, south - margin))
                    point = CatalogPlanPoint(x = x, y = y)
                    place = FoundPlace.OPEN
                }
                attempt += 1
                if (point.x < 0L || point.y < 0L || point.x >= bounds.width || point.y >= bounds.height || !far(point)) continue
                chosen.add(FoundSpot(point = point, place = place, key = key, index = found))
                found += 1
            }
        }

        val allKinds = AttractionKind.entries
        val list = ArrayList<Attraction>(chosen.size)
        val used = HashSet<String>()
        chosen.forEachIndexed { number, spot ->
            val kind = when (spot.place) {
                FoundPlace.WATER -> AttractionKind.COAST
                FoundPlace.STEEP -> AttractionKind.MOUNTAIN
                FoundPlace.LEISURE -> if (draw.roll("${spot.key}kind.${spot.index}", 0L..1L) == 0L) {
                    AttractionKind.HOT_SPRING
                } else {
                    AttractionKind.TOWN
                }
                FoundPlace.OPEN -> allKinds[draw.roll("${spot.key}kind.${spot.index}", 0L..3L).toInt()]
            }
            val names = ATTRACTION_NAMES.getValue(kind)
            val drawn = draw.roll("${spot.key}name.${spot.index}", 0L..(names.size - 1).toLong()).toInt()
            var selected = names[drawn]
            for (offset in names.indices) {
                val candidate = names[(drawn + offset) % names.size]
                if (candidate.first !in used) {
                    selected = candidate
                    break
                }
            }
            used.add(selected.first)
            val namedKind = when {
                selected.second == BLANK_NIGHT_MARKET_NAME -> AttractionKind.NIGHT_MARKET
                selected.second == BLANK_HARBOUR_NAME -> AttractionKind.HARBOUR
                else -> BLANK_SIGHT_KINDS[selected.second] ?: kind
            }
            val baseStars = draw.roll("${spot.key}stars.${spot.index}", 2L..4L) * 100L
            list.add(
                Attraction(
                    id = (number + 1).toLong(),
                    name = selected.first,
                    englishName = selected.second,
                    point = spot.point,
                    kind = namedKind,
                    baseStars = baseStars,
                ),
            )
        }
        return setTourism(current, list, now)
    }

    /**
     * Builds the next level of attraction [id]'s souvenir shop
     * (iOS `GameWorld.investInSouvenirShop(of:)`).
     */
    fun investInSouvenirShop(
        tourism: Tourism?,
        id: Long,
        balance: Money,
        ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        noCosts: Boolean = false,
    ): GameErrorOutcome<TourismSouvenirInvestment> {
        if (tourism == null) return GameErrorOutcome.Refused(GameError.TourismNotEnabled)
        val index = tourism.attractions.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownAttraction(id))
        if (tourism.attractions[index].souvenir >= MAXIMUM_SOUVENIR_LEVEL) {
            return GameErrorOutcome.Refused(GameError.AttractionMaxedOut)
        }
        val price = ruleModifiers.constructionCost(Money(SOUVENIR_COST))
        val afterSpend = if (noCosts) {
            balance
        } else {
            if (balance < price) {
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(required = price, available = balance))
            }
            balance - price
        }
        val updated = tourism.attractions.toMutableList()
        updated[index] = updated[index].copy(souvenir = Math.addExact(updated[index].souvenir, 1L))
        return GameErrorOutcome.Done(
            TourismSouvenirInvestment(
                tourism = tourism.copy(attractions = updated),
                balance = afterSpend,
                recordedOwner = id,
                recordedCost = price,
            ),
        )
    }

    /** Migration helper: reclassifies towns whose English name ends in `"Night Market"` (decision 769). */
    fun reclassifyNightMarkets(tourism: Tourism?): Tourism? {
        if (tourism == null) return null
        val updated = tourism.attractions.map { attraction ->
            if (attraction.kind == AttractionKind.TOWN && attraction.englishName.endsWith("Night Market")) {
                attraction.copy(kind = AttractionKind.NIGHT_MARKET)
            } else {
                attraction
            }
        }
        return tourism.copy(attractions = updated)
    }

    /** Migration helper: reclassifies towns in [SIGHT_KINDS_BY_NAME] (decision 772). */
    fun reclassifySightKinds(tourism: Tourism?): Tourism? {
        if (tourism == null) return null
        val updated = tourism.attractions.map { attraction ->
            if (attraction.kind == AttractionKind.TOWN) {
                val kind = SIGHT_KINDS_BY_NAME[attraction.englishName]
                if (kind != null) attraction.copy(kind = kind) else attraction
            } else {
                attraction
            }
        }
        return tourism.copy(attractions = updated)
    }

    /** Migration helper: reclassifies coasts in [HARBOUR_NAMES] as harbours (decision 773). */
    fun reclassifyHarbours(tourism: Tourism?): Tourism? {
        if (tourism == null) return null
        val updated = tourism.attractions.map { attraction ->
            if (attraction.kind == AttractionKind.COAST && attraction.englishName in HARBOUR_NAMES) {
                attraction.copy(kind = AttractionKind.HARBOUR)
            } else {
                attraction
            }
        }
        return tourism.copy(attractions = updated)
    }

    // endregion

    // region Station, feeder, hotel, sightseeing and company sight queries

    fun attraction(world: TourismWorld, id: Long): Attraction? =
        world.tourism?.attractions?.firstOrNull { it.id == id }

    fun attractionStation(world: TourismWorld, id: Long): Long? {
        val sight = attraction(world, id) ?: return null
        return servingStation(world, sight.point) ?: feederAccess(world, sight.point, day = null)?.station
    }

    fun servingStation(world: TourismWorld, point: CatalogPlanPoint): Long? {
        val limit = REACH * REACH
        var bestId: Long? = null
        var bestSquared = 0L
        for (station in world.stations) {
            val squared = squaredDistance(station.point, point)
            if (squared > limit || !takesTourists(world, station.id)) continue
            if (bestId == null || squared < bestSquared || (squared == bestSquared && station.id < bestId)) {
                bestId = station.id
                bestSquared = squared
            }
        }
        return bestId
    }

    fun takesTourists(world: TourismWorld, stationId: Long): Boolean {
        val station = world.stations.firstOrNull { it.id == stationId } ?: return false
        return station.allowsService && station.hasDemand &&
            world.lines.any { !it.isFreight && it.hasTrainsCalling(stationId) }
    }

    fun touristStation(world: TourismWorld, point: CatalogPlanPoint, day: Long): Long? =
        servingStation(world, point) ?: feederAccess(world, point, day = day)?.station

    fun feederAccess(world: TourismWorld, point: CatalogPlanPoint, day: Long?): TourismFeederAccess? =
        cablewayAccess(world, point, day) ?: ferryAccess(world, point, day) ?: busAccess(world, point)

    fun ferryAccess(world: TourismWorld, point: CatalogPlanPoint, day: Long?): TourismFeederAccess? {
        if (world.ferryRoutes.isEmpty()) return null
        val limit = REACH * REACH
        var bestSquared = 0L
        var bestRoute = 0L
        var bestPier = 0
        var bestStation: Long? = null
        for (route in world.ferryRoutes) {
            if (!route.hasHeadway) continue
            if (day != null && !route.isOpenWithDepartures(day)) continue
            val near = ArrayList<Pair<Long, Int>>()
            route.piers.forEachIndexed { index, cell ->
                val squared = squaredDistance(middleOfCell(cell), point)
                if (squared <= limit) near.add(squared to index)
            }
            if (near.isEmpty()) continue
            var meetsSquared = 0L
            var meetsStation: Long? = null
            var meetsPier = 0
            route.piers.forEachIndexed { index, cell ->
                val middle = middleOfCell(cell)
                for (station in world.stations) {
                    val squared = squaredDistance(middle, station.point)
                    if (squared > limit || !takesTourists(world, station.id)) continue
                    if (meetsStation == null ||
                        compareTriple(squared, station.id, index, meetsSquared, meetsStation, meetsPier) < 0
                    ) {
                        meetsSquared = squared
                        meetsStation = station.id
                        meetsPier = index
                    }
                }
            }
            val foundStation = meetsStation ?: continue
            for ((squared, pier) in near) {
                if (pier == meetsPier) continue
                if (bestStation == null ||
                    compareTriple(squared, route.id, pier, bestSquared, bestRoute, bestPier) < 0
                ) {
                    bestSquared = squared
                    bestRoute = route.id
                    bestPier = pier
                    bestStation = foundStation
                }
            }
        }
        return bestStation?.let { TourismFeederAccess(station = it, feeder = TourismFeeder.Ferry(bestRoute)) }
    }

    fun cablewayAccess(world: TourismWorld, point: CatalogPlanPoint, day: Long?): TourismFeederAccess? {
        if (world.cableways.isEmpty()) return null
        val limit = REACH * REACH
        var bestSquared = 0L
        var bestCableway = 0L
        var bestStop = 0
        var bestStation: Long? = null
        for (cableway in world.cableways) {
            val transfer = cableway.transfer ?: continue
            if (!takesTourists(world, transfer.station)) continue
            if (day != null && !cableway.isOpen(day)) continue
            cableway.stops.forEachIndexed { index, stop ->
                if (!stop.boards || index == transfer.stop) return@forEachIndexed
                val squared = squaredDistance(middleOfCell(stop.cell), point)
                if (squared > limit) return@forEachIndexed
                if (bestStation == null ||
                    compareTriple(squared, cableway.id, index, bestSquared, bestCableway, bestStop) < 0
                ) {
                    bestSquared = squared
                    bestCableway = cableway.id
                    bestStop = index
                    bestStation = transfer.station
                }
            }
        }
        return bestStation?.let { TourismFeederAccess(station = it, feeder = TourismFeeder.Cableway(bestCableway)) }
    }

    fun busAccess(world: TourismWorld, point: CatalogPlanPoint): TourismFeederAccess? {
        if (world.busRoutes.isEmpty()) return null
        val limit = REACH * REACH
        var bestSquared = 0L
        var bestRoute = 0L
        var bestStop = 0
        var bestStation: Long? = null
        for (route in world.busRoutes) {
            if (route.dailyDepartures <= 0L) continue
            val near = ArrayList<Pair<Long, Int>>()
            route.stops.forEachIndexed { index, cell ->
                val squared = squaredDistance(middleOfCell(cell), point)
                if (squared <= limit) near.add(squared to index)
            }
            if (near.isEmpty()) continue
            val meets: TourismBusTransfer = if (route.station != null) {
                if (!takesTourists(world, route.station)) continue
                TourismBusTransfer(station = route.station, stop = route.stops.size)
            } else {
                busTouristTransfer(world, route) ?: continue
            }
            for ((squared, stop) in near) {
                if (stop == meets.stop) continue
                if (bestStation == null ||
                    compareTriple(squared, route.id, stop, bestSquared, bestRoute, bestStop) < 0
                ) {
                    bestSquared = squared
                    bestRoute = route.id
                    bestStop = stop
                    bestStation = meets.station
                }
            }
        }
        return bestStation?.let { TourismFeederAccess(station = it, feeder = TourismFeeder.Bus(bestRoute)) }
    }

    fun busTouristTransfer(world: TourismWorld, route: TourismBusRoute): TourismBusTransfer? {
        val reach = BUS_STOP_REACH * BUS_STOP_REACH
        var bestSquared = 0L
        var bestStation: Long? = null
        var bestStop = 0
        val landStations = world.stations.filter { it.allowsService }
        route.stops.forEachIndexed { stop, cell ->
            val middle = middleOfCell(cell)
            for (station in landStations) {
                val squared = squaredDistance(middle, station.point)
                if (squared > reach) continue
                val better = bestStation == null ||
                    compareTriple(squared, station.id, stop, bestSquared, bestStation, bestStop) < 0
                if (better && takesTourists(world, station.id)) {
                    bestSquared = squared
                    bestStation = station.id
                    bestStop = stop
                }
            }
        }
        return bestStation?.let { TourismBusTransfer(station = it, stop = bestStop) }
    }

    fun hotelsNear(world: TourismWorld, attraction: Attraction): Long {
        val reachSquared = SubsidiaryRules.REACH * SubsidiaryRules.REACH
        var count = 0L
        for (building in world.placedBuildings) {
            if (building.kind != SubsidiaryBuildingKind.HOTEL) continue
            if (squaredDistance(building.centre, attraction.point) <= reachSquared) count += 1L
        }
        return count
    }

    fun stars(world: TourismWorld, attraction: Attraction): Long =
        stars(world, attraction, sightseeingStops(world))

    fun stars(world: TourismWorld, attraction: Attraction, sightseeingStops: List<TourismSightseeingStop>): Long {
        val train = sightseeingStars(attraction, sightseeingStops)
        val hotels = Math.multiplyExact(STARS_PER_HOTEL, minOf(HOTELS_COUNTED, hotelsNear(world, attraction)))
        return minOf(500L, Math.addExact(Math.addExact(attraction.stars, hotels), train))
    }

    fun hasSightseeingTrain(world: TourismWorld, attraction: Attraction): Boolean =
        sightseeingTrainStars(world, attraction) > 0L

    fun sightseeingTrainStars(world: TourismWorld, attraction: Attraction): Long =
        sightseeingStars(attraction, sightseeingStops(world))

    fun sightseeingStops(world: TourismWorld): List<TourismSightseeingStop> {
        val starsOfTrain = HashMap<Long, Long>()
        for (train in world.trains) {
            if (train.sightseeingStars > 0L) starsOfTrain[train.id] = train.sightseeingStars
        }
        if (starsOfTrain.isEmpty()) return emptyList()
        fun most(trainIds: List<Long>): Long = trainIds.fold(0L) { acc, id -> maxOf(acc, starsOfTrain[id] ?: 0L) }
        val called = HashMap<Long, Long>()
        fun call(station: Long, stars: Long) {
            called[station] = maxOf(called[station] ?: 0L, stars)
        }
        for (line in world.lines) {
            if (line.isFreight) continue
            val lineStars = most(line.trains)
            if (lineStars > 0L) {
                for (station in line.stops) call(station, lineStars)
            }
            for (pattern in line.patterns) {
                val patStars = most(pattern.trains)
                if (patStars <= 0L) continue
                for (index in pattern.calls) {
                    if (index in line.stops.indices) call(line.stops[index], patStars)
                }
            }
        }
        return world.stations.mapNotNull { station ->
            val s = called[station.id] ?: return@mapNotNull null
            if (!station.allowsService) return@mapNotNull null
            TourismSightseeingStop(point = station.point, stars = s)
        }
    }

    fun sightseeingStars(attraction: Attraction, stops: List<TourismSightseeingStop>): Long {
        val reachSquared = REACH * REACH
        var most = 0L
        for (stop in stops) {
            if (squaredDistance(stop.point, attraction.point) <= reachSquared) {
                most = maxOf(most, stop.stars)
            }
        }
        return most
    }

    fun companySights(world: TourismWorld): List<TourismCompanySight> {
        if (world.tourism == null) return emptyList()
        val sights = world.placedBuildings.filter { it.kind.isSight }
        val reachSquared = REACH * REACH
        return sights.map { building ->
            val sharing = sights.count { other ->
                other.kind == building.kind && squaredDistance(other.centre, building.centre) <= reachSquared
            }.toLong()
            val name: String
            val englishName: String
            val baseStars: Long
            when (building.kind) {
                SubsidiaryBuildingKind.TEMPLE -> {
                    name = "廟"
                    englishName = "Temple"
                    baseStars = TEMPLE_STARS
                }
                SubsidiaryBuildingKind.RAILWAY_MUSEUM -> {
                    name = "鐵道博物館"
                    englishName = "Railway museum"
                    baseStars = museumStars(building.exhibits.size.toLong())
                }
                else -> {
                    name = "夜市"
                    englishName = "Night market"
                    baseStars = NIGHT_MARKET_STARS
                }
            }
            val sight = Attraction(
                id = companySightID(building.id),
                name = name,
                englishName = englishName,
                point = building.centre,
                kind = if (building.kind == SubsidiaryBuildingKind.NIGHT_MARKET) AttractionKind.NIGHT_MARKET else AttractionKind.TOWN,
                baseStars = baseStars,
            )
            TourismCompanySight(building = building.id, sight = sight, sharing = maxOf(1L, sharing))
        }
    }

    fun railwayMuseum(world: TourismWorld): TourismBuildingInfo? =
        world.placedBuildings.firstOrNull { it.kind == SubsidiaryBuildingKind.RAILWAY_MUSEUM }

    fun ownedTrainTypes(world: TourismWorld): List<Int> =
        world.trains.mapNotNull { it.typeRow }.toSet().sorted()

    fun collectMuseumExhibits(world: TourismWorld): List<TourismBuildingInfo> {
        val index = world.placedBuildings.indexOfFirst { it.kind == SubsidiaryBuildingKind.RAILWAY_MUSEUM }
        if (index < 0) return world.placedBuildings
        val owned = ownedTrainTypes(world)
        val existing = world.placedBuildings[index].exhibits
        if (owned.all { it in existing }) return world.placedBuildings
        val updated = world.placedBuildings.toMutableList()
        updated[index] = updated[index].copy(exhibits = (existing + owned).toSet().sorted())
        return updated
    }

    fun companySightStatus(world: TourismWorld, buildingId: Long): AttractionStatus {
        val sight = companySight(world, buildingId) ?: return AttractionStatus.NO_STATION
        return attractionStatus(world, sight, TourismStatusAsked(dayIndex(world.now)))
    }

    fun servingStationID(world: TourismWorld, sight: Attraction): Long? =
        servingStation(world, sight.point)

    fun companySight(world: TourismWorld, buildingId: Long): Attraction? =
        companySights(world).firstOrNull { it.building == buildingId }?.sight

    fun sightVisitors(world: TourismWorld, building: TourismBuildingInfo, day: Long): Long {
        if (!building.kind.isSight || world.tourism == null) return 0L
        if (day == dayIndex(world.now) - 1L) return building.visitors
        val entry = companySights(world).firstOrNull { it.building == building.id } ?: return 0L
        if (touristStation(world, building.centre, day) == null) return 0L
        return touristsExpected(world, entry.sight, day) / entry.sharing
    }

    fun hotelGuests(world: TourismWorld, attraction: Attraction, day: Long): Long {
        val touristsCount = if (day == dayIndex(world.now) - 1L) {
            attraction.yesterday
        } else {
            if (touristStation(world, attraction.point, day) == null) 0L else touristsExpected(world, attraction, day)
        }
        return Math.multiplyExact(touristsCount, HOTEL_STAY_PERMILLE) / 1_000L / maxOf(1L, hotelsNear(world, attraction))
    }

    fun touristsExpected(world: TourismWorld, id: Long, day: Long): Long {
        val sight = attraction(world, id) ?: return 0L
        return touristsExpected(world, sight, day)
    }

    fun touristsExpected(world: TourismWorld, attraction: Attraction, day: Long): Long {
        val factors = dayFactors(world, attraction, day) ?: return 0L
        return tourists(stars = stars(world, attraction), day = factors.first, season = factors.second, weather = factors.third)
    }

    fun visitorsExpected(world: TourismWorld, attraction: Attraction, day: Long): Long {
        val factors = dayFactors(world, attraction, day) ?: return 0L
        return visitors(stars = stars(world, attraction), day = factors.first, season = factors.second, weather = factors.third)
    }

    private fun dayFactors(world: TourismWorld, attraction: Attraction, day: Long): Triple<Long, Long, Long>? {
        val blowing = world.typhoonsOnDay(day).any { it.isActive(day) && it.covers(attraction.point) }
        if (blowing) return null
        val date = GameHolidayCalendar.dateOfDay(day)
        val dayFactor = dayFactor(
            kind = attraction.kind,
            weekday = StationDemandEngine.weekday(day),
            holiday = world.holidayKind(day),
            dayOfMonth = date.day,
        )
        val weather = weatherFactor(attraction.kind, world.weatherAt(day, attraction.point))
        return Triple(dayFactor, seasonFactor(attraction.kind, date.month), weather)
    }

    fun attractionStatus(world: TourismWorld, id: Long): AttractionStatus {
        val sight = attraction(world, id) ?: return AttractionStatus.NO_STATION
        return attractionStatus(world, sight, TourismStatusAsked(dayIndex(world.now)))
    }

    fun attractionStatuses(world: TourismWorld): Map<Long, AttractionStatus> {
        val asked = TourismStatusAsked(dayIndex(world.now))
        val statuses = LinkedHashMap<Long, AttractionStatus>()
        for (sight in world.tourism?.attractions.orEmpty()) {
            statuses[sight.id] = attractionStatus(world, sight, asked)
        }
        return statuses
    }

    fun attractionStatus(world: TourismWorld, attraction: Attraction, asked: TourismStatusAsked): AttractionStatus {
        val day = asked.day
        if (world.typhoonsOnDay(day).any { it.isActive(day) && it.covers(attraction.point) }) {
            return AttractionStatus.TYPHOON
        }
        val station = touristStation(world, attraction.point, day) ?: return AttractionStatus.NO_STATION
        if (!asked.graphResolved) {
            asked.graph = if (world.routingMode == PaxJourneyRoutingMode.NETWORK) {
                world.buildCountingGraph?.invoke(day)
            } else {
                null
            }
            asked.graphResolved = true
        }
        val graph = asked.graph
        if (asked.candidates == null) asked.candidates = touristCandidates(world)
        val candidates = asked.candidates.orEmpty()
        val sources = touristSources(world, station, candidates) { origin ->
            val pair = origin to station
            asked.reaches[pair] ?: reaches(world, origin, station, graph).also { asked.reaches[pair] = it }
        }
        return if (sources.isEmpty()) AttractionStatus.NO_SOURCE else AttractionStatus.OK
    }

    fun reaches(world: TourismWorld, origin: Long, destination: Long, graph: PaxRouteCacheGraph?): Boolean {
        if (graph != null) {
            val stationIds = world.stations.mapTo(HashSet()) { it.id }
            return PassengerRoutesEngine.passengerRouteChoices(stationIds, origin, destination, graph).isNotEmpty()
        }
        return world.directReaches(origin, destination)
    }

    fun touristCandidates(world: TourismWorld): List<TourismCandidate> =
        world.stations.mapNotNull { candidate ->
            if (!candidate.allowsEntry || !candidate.hasDemand) return@mapNotNull null
            TourismCandidate(station = candidate.id, outside = candidate.isOutsideConnection, residents = candidate.residents)
        }

    fun touristSources(
        world: TourismWorld,
        station: Long,
        candidates: List<TourismCandidate>,
        reaches: (Long) -> Boolean,
    ): List<TourismSource> {
        val weights = HashMap<Long, Long>()
        val answered = HashMap<Long, Boolean>()
        fun rides(source: Long): Boolean = answered[source] ?: reaches(source).also { answered[source] = it }
        val residential = ArrayList<Pair<Long, Long>>()
        for (candidate in candidates) {
            if (candidate.station == station) continue
            if (candidate.outside && rides(candidate.station)) {
                weights[candidate.station] = Math.addExact(weights[candidate.station] ?: 0L, OUTSIDE_WEIGHT)
            }
            if (candidate.residents > 0L) residential.add(candidate.station to candidate.residents)
        }
        if (world.hasAirports) {
            val landing = world.airportTouristWeights()
            for (id in landing.keys.sorted()) {
                if (id != station && rides(id)) {
                    weights[id] = Math.addExact(weights[id] ?: 0L, landing.getValue(id))
                }
            }
        }
        residential.sortWith { a, b ->
            if (a.second != b.second) b.second.compareTo(a.second) else a.first.compareTo(b.first)
        }
        var picked = 0
        for ((id, residents) in residential) {
            if (picked >= BUSIEST_SOURCES) break
            if (rides(id)) {
                weights[id] = Math.addExact(weights[id] ?: 0L, residents)
                picked += 1
            }
        }
        return weights.keys.sorted().map { TourismSource(station = it, weight = weights.getValue(it)) }
    }

    // endregion

    // region Tourist flows, midnight close, settlement and validation

    private data class VisitedSight(val station: Long, val tourists: List<DayPassTourists>)

    fun touristFlows(
        world: TourismWorld,
        day: Long,
        reaches: (Long, Long) -> Boolean,
    ): TourismFlowsResult {
        var flows = TouristFlows()
        val arrivals = LinkedHashMap<Long, Long>()
        val tourism = world.tourism ?: return TourismFlowsResult(flows, arrivals, DayPassDay())
        val candidates = touristCandidates(world)
        val sourcesOf = HashMap<Long, List<TourismSource>>()
        val visited = ArrayList<VisitedSight>()
        val rated = tourism.attractions.map { it to 1L } + companySights(world).map { it.sight to it.sharing }

        for ((attraction, sharing) in rated) {
            val expected = touristsExpected(world, attraction, day) / sharing
            if (expected <= 0L) continue
            val served = servingStation(world, attraction.point)
            val feeder = if (served == null) feederAccess(world, attraction.point, day) else null
            val station = served ?: feeder?.station ?: continue
            val sources = sourcesOf.getOrPut(station) {
                touristSources(world, station, candidates) { origin -> reaches(origin, station) }
            }
            if (sources.isEmpty()) continue
            val shares = CivicRidersEngine.apportion(expected, sources.map { it.weight })
            val tourists = ArrayList<DayPassTourists>()
            val kindHours = hours(attraction.kind)
            for ((source, share) in sources.zip(shares)) {
                if (share <= 0L) continue
                flows = if (kindHours != null) {
                    flows.adding(hours = CivicRidersEngine.apportion(share, kindHours.first), from = source.station, to = station)
                } else {
                    flows.adding(outbound = share, back = 0L, from = source.station, to = station)
                }
                val back = reaches(station, source.station)
                if (back) {
                    flows = if (kindHours != null) {
                        flows.adding(hours = CivicRidersEngine.apportion(share, kindHours.second), from = station, to = source.station)
                    } else {
                        flows.adding(outbound = 0L, back = share, from = station, to = source.station)
                    }
                }
                tourists.add(DayPassTourists(source = source.station, count = share, back = back))
                if (feeder != null) {
                    flows = flows.addingFeederRides(feeder.feeder, if (back) Math.multiplyExact(2L, share) else share)
                }
            }
            arrivals[attraction.id] = shares.fold(0L, Math::addExact)
            if (attraction.id <= 0L || feeder != null) continue
            visited.add(VisitedSight(station = station, tourists = tourists))
        }

        val price = world.dayPassPrice
        if (world.economyMode != EconomyMode.MANAGEMENT || price == null) {
            return TourismFlowsResult(flows, arrivals, DayPassDay())
        }

        val stationPoints = world.stations.associate { it.id to it.point }
        val sights = tourism.attractions.mapNotNull { sight ->
            servingStation(world, sight.point)?.let { st -> DayPassSight(id = sight.id, station = st) }
        }
        var sold = 0L
        var journeyFares = 0L
        var rides = 0L
        var rideFares = 0L
        val visits = LinkedHashMap<Long, Long>()

        for (entry in visited) {
            val station = entry.station
            val next = DayPassEngine.nextSight(
                station = station,
                sights = sights,
                squaredDistance = { a, b ->
                    val pa = stationPoints[a]
                    val pb = stationPoints[b]
                    if (pa != null && pb != null) squaredDistance(pa, pb) else null
                },
                reaches = reaches,
            )
            val ride = if (next == null) Money.ZERO else world.passFare(station, next.station) + world.passFare(next.station, station)
            for (tourist in entry.tourists) {
                val journey = world.passFare(tourist.source, station) +
                    if (tourist.back) world.passFare(station, tourist.source) else Money.ZERO
                val buyers = Math.multiplyExact(tourist.count, DayPassEngine.uptake(price, journey + ride)) / 1_000L
                if (buyers <= 0L) continue
                sold = Math.addExact(sold, buyers)
                journeyFares = Math.addExact(journeyFares, Math.multiplyExact(buyers, journey.amount))
                visits[station] = Math.addExact(visits[station] ?: 0L, buyers)
                if (next != null) {
                    flows = flows.adding(outbound = buyers, back = 0L, from = station, to = next.station)
                    flows = flows.adding(outbound = 0L, back = buyers, from = next.station, to = station)
                    arrivals[next.id] = Math.addExact(arrivals[next.id] ?: 0L, buyers)
                    visits[next.station] = Math.addExact(visits[next.station] ?: 0L, buyers)
                    rides = Math.addExact(rides, Math.multiplyExact(2L, buyers))
                    rideFares = Math.addExact(rideFares, Math.multiplyExact(buyers, ride.amount))
                }
            }
        }
        val passes = DayPassDay(
            sold = sold,
            sales = DayPassEngine.wholeDollars(Math.multiplyExact(sold, price.amount)),
            journeyFares = DayPassEngine.wholeDollars(journeyFares),
            rides = rides,
            rideFares = DayPassEngine.wholeDollars(rideFares),
            visits = visits,
        )
        return TourismFlowsResult(flows, arrivals, passes)
    }

    fun hasPassengerExtraFlows(world: TourismWorld): Boolean =
        world.tourism != null ||
            world.placedBuildings.any { it.kind == SubsidiaryBuildingKind.SCHOOL || it.kind == SubsidiaryBuildingKind.HOSPITAL || it.kind.isVenue } ||
            world.hasAirports ||
            world.hasCoachStops

    fun currentTouristFlows(
        world: TourismWorld,
        sharedGraph: PaxRouteCacheGraph? = null,
        precomputedMemo: PaxRouteCacheMemo<PaxRouteChoice>? = null,
        shouldContinue: () -> Boolean = { true },
    ): TouristFlows {
        var stopped = false
        fun keepsGoing(): Boolean {
            if (stopped) return false
            if (!shouldContinue()) {
                stopped = true
                return false
            }
            return true
        }
        if (!hasPassengerExtraFlows(world) || !keepsGoing()) return TouristFlows()
        val graph = sharedGraph ?: if (world.routingMode == PaxJourneyRoutingMode.NETWORK) {
            world.buildCurrentGraph?.invoke()
        } else {
            null
        }
        val day = dayIndex(world.now)
        if (graph == null) {
            return passengerExtraFlows(world, day) { from, to ->
                if (!keepsGoing()) return@passengerExtraFlows false
                reaches(world, from, to, graph = null)
            }
        }
        val stationIds = world.stations.mapTo(HashSet()) { it.id }
        val searches = PaxRouteSearches(graph)
        val reached = HashMap<PaxRouteCachePair, Boolean>()
        return passengerExtraFlows(world, day) { from, to ->
            if (!keepsGoing()) return@passengerExtraFlows false
            val pair = PaxRouteCachePair(origin = from, destination = to)
            reached[pair]?.let { return@passengerExtraFlows it }
            val cached = precomputedMemo?.get(pair)
            val answer = if (cached != null) {
                cached.isNotEmpty()
            } else {
                PassengerRoutesEngine.hasPassengerRouteChoice(stationIds, from, to, searches)
            }
            reached[pair] = answer
            answer
        }
    }

    fun passengerExtraFlows(
        world: TourismWorld,
        day: Long,
        reaches: (Long, Long) -> Boolean,
    ): TouristFlows {
        val base = if (world.tourism == null) TouristFlows() else touristFlows(world, day, reaches).flows
        return world.addExtraFlows(day, base, reaches)
    }

    /** Counts the tourists of [day], rolls yearly counters, updates sight buildings, and collects museum exhibits. */
    fun closeTourismDay(world: TourismWorld, day: Long): TourismCloseDayResult {
        val tourism = world.tourism
        if (tourism == null || day < 0L) {
            return TourismCloseDayResult(tourism, world.placedBuildings, emptyMap(), emptyMap())
        }
        val graph = if (world.routingMode == PaxJourneyRoutingMode.NETWORK) {
            world.buildCountingGraph?.invoke(day)
        } else {
            null
        }
        val counted = touristFlows(world, day) { from, to -> reaches(world, from, to, graph) }
        val arrived = counted.arrivals
        val year = GameHolidayCalendar.yearOfDay(day)
        val rolledYear = if (year > tourism.year) year else tourism.year
        val rolledAttractions = tourism.attractions.map { sight ->
            val lastYear = if (year > tourism.year) {
                if (year == tourism.year + 1L) sight.thisYear else 0L
            } else {
                sight.lastYear
            }
            val baseThisYear = if (year > tourism.year) 0L else sight.thisYear
            val count = arrived[sight.id] ?: 0L
            sight.copy(
                yesterday = count,
                thisYear = Math.addExact(baseThisYear, count),
                lastYear = lastYear,
            )
        }
        val updatedTourism = tourism.copy(attractions = rolledAttractions, year = rolledYear)
        val updatedBuildingsWithVisitors = world.placedBuildings.map { building ->
            if (building.kind.isSight) {
                building.copy(visitors = arrived[companySightID(building.id)] ?: 0L)
            } else {
                building
            }
        }
        val finalBuildings = collectMuseumExhibits(world.copy(tourism = updatedTourism, placedBuildings = updatedBuildingsWithVisitors))
        return TourismCloseDayResult(
            tourism = updatedTourism,
            placedBuildings = finalBuildings,
            feederRides = counted.flows.feederRides,
            arrivals = arrived,
        )
    }

    /** Settles day [day]'s souvenir shop revenue and upkeep into one [LedgerEntry], or `null` when both are zero. */
    fun settleTourism(
        tourism: Tourism?,
        time: GameTime,
        ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    ): LedgerEntry? {
        if (tourism == null) return null
        var revenue = Money.ZERO
        var upkeep = Money.ZERO
        for (attraction in tourism.attractions) {
            if (attraction.souvenir <= 0L) continue
            revenue += ruleModifiers.revenue(shopRevenue(tourists = attraction.yesterday, level = attraction.souvenir))
            val cost = Math.multiplyExact(SOUVENIR_COST, attraction.souvenir)
            upkeep += ruleModifiers.maintenanceCost(
                Money(Math.addExact(Math.multiplyExact(cost, UPKEEP_PER_DAY), 50_000L) / 100_000L),
            )
        }
        if (revenue <= Money.ZERO && upkeep <= Money.ZERO) return null
        return LedgerEntry(
            kind = LedgerEntry.Kind.DAILY_TOURISM,
            time = time,
            amount = revenue - upkeep,
            breakdown = listOf(
                LedgerLine(item = LedgerItem.TOURISM_REVENUE, amount = revenue),
                LedgerLine(item = LedgerItem.TOURISM_UPKEEP, amount = Money.ZERO - upkeep),
            ),
        )
    }

    /** Validates [tourism] against [bounds] (iOS `GameWorld.tourismProblem()`). */
    fun tourismProblem(tourism: Tourism?, bounds: CatalogWorldBounds): String? {
        if (tourism == null) return null
        if (tourism.attractions.isEmpty() || tourism.attractions.size > MAXIMUM_ATTRACTIONS) {
            return "A world with tourism has one to $MAXIMUM_ATTRACTIONS attractions."
        }
        val ordered = tourism.attractions.zipWithNext().all { (a, b) -> a.id < b.id } &&
            tourism.attractions.all { it.id >= 1L && it.id < tourism.nextID }
        if (!ordered) {
            return "Attractions are listed once each, by ascending ID, below the next ID."
        }
        for (attraction in tourism.attractions) {
            val validFields = attraction.baseStars in 100L..500L &&
                attraction.souvenir in 0L..MAXIMUM_SOUVENIR_LEVEL &&
                attraction.yesterday in 0L..MAXIMUM_ACCRUED &&
                attraction.thisYear in 0L..MAXIMUM_ACCRUED &&
                attraction.lastYear in 0L..MAXIMUM_ACCRUED &&
                attraction.name.isNotEmpty()
            if (!validFields) {
                return "An attraction's rating, shop or counts are out of range."
            }
            if (attraction.point.x < 0L || attraction.point.y < 0L ||
                attraction.point.x >= bounds.width || attraction.point.y >= bounds.height
            ) {
                return "An attraction lies outside the world."
            }
        }
        return null
    }

    // endregion

    // region Helpers

    internal fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    internal fun minuteOfDay(time: GameTime): Int {
        val minute = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_MINUTE)
        val mod = minute % MINUTES_PER_DAY
        return (if (mod < 0L) mod + MINUTES_PER_DAY else mod).toInt()
    }

    private fun cellCentre(row: Long, column: Long): CatalogPlanPoint = CatalogPlanPoint(
        x = Math.addExact(Math.multiplyExact(column, LandBlocksEngine.CELL_LENGTH), LandBlocksEngine.CELL_LENGTH / 2L),
        y = Math.addExact(Math.multiplyExact(row, LandBlocksEngine.CELL_LENGTH), LandBlocksEngine.CELL_LENGTH / 2L),
    )

    internal fun middleOfCell(cell: LandBlockPosition): CatalogPlanPoint = cellCentre(cell.row, cell.column)

    private fun squaredDistance(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    private fun compareTriple(a1: Long, a2: Long, a3: Int, b1: Long, b2: Long, b3: Int): Int {
        if (a1 != b1) return a1.compareTo(b1)
        if (a2 != b2) return a2.compareTo(b2)
        return a3.compareTo(b3)
    }

    // endregion
}
