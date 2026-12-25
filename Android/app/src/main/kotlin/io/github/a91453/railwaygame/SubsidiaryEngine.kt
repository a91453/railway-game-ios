package io.github.a91453.railwaygame

/*
 * Decision 2145 (iOS decisions 173, 174, 324, 361, 684, 1104 and 1107): the
 * company's subsidiary businesses, which trade instead of letting their floors.
 * Each midnight one takes in what the passengers of the stations round it
 * spend, pays its goods and its staff, and books the day on its own account. A
 * 1:1 port of GameCore's `City/Subsidiary.swift`.
 *
 * Pure values, whole numbers only: what Swift does to a `GameWorld` in place,
 * [SubsidiaryEngine] answers as new values. GameCore stays the one authority
 * for a world's books, and nothing in the app reads this yet. Where Swift traps
 * on overflow this throws an [ArithmeticException]. Change iOS first: the tests
 * read the Swift sources.
 */

/** What the company can build (iOS `PlacedBuildingKind`), in its order. */
internal enum class SubsidiaryBuildingKind(override val rawValue: String) : MultiRegionRawValue {
    HOUSE("house"),
    SHOP("shop"),
    OFFICE("office"),
    WHARF("wharf"),
    MARINA("marina"),
    DEPARTMENT_STORE("departmentStore"),
    HOTEL("hotel"),
    AMUSEMENT_PARK("amusementPark"),
    PARK("park"),
    TEMPLE("temple"),
    SCHOOL("school"),
    HOSPITAL("hospital"),
    NIGHT_MARKET("nightMarket"),
    RAILWAY_MUSEUM("railwayMuseum"),
    MORNING_MARKET("morningMarket"),
    OFFICE_TOWER("officeTower"),
    LEISURE_FARM("leisureFarm"),
    THEATRE("theatre"),
    SPORTS_ARENA("sportsArena"),
    ;

    /** Whether its customers are the tourists it draws. */
    val isSight: Boolean get() = this == TEMPLE || this == NIGHT_MARKET || this == RAILWAY_MUSEUM

    /** Whether its customers are the riders it brings at its own hours. */
    val isVenue: Boolean
        get() = when (this) {
            MORNING_MARKET, OFFICE_TOWER, LEISURE_FARM, THEATRE, SPORTS_ARENA -> true
            else -> false
        }

    /** Whether it trades rather than lets. */
    val isSubsidiary: Boolean
        get() = this == DEPARTMENT_STORE || this == HOTEL || this == AMUSEMENT_PARK || isSight || isVenue
}

/** The rules of a subsidiary's trade (iOS `SubsidiaryRules`, and what it reads of `VenueRules`, `DayPass` and `Tourism`). */
internal object SubsidiaryRules {
    /** How far a station's passengers come from: 800 m, in world units. */
    const val REACH: Long = 51_200L

    /**
     * What a department store takes of the trips of the stations in reach, in
     * thousandths; a shopping station's trips count one and a half times.
     */
    const val DEPARTMENT_STORE_CAPTURE: Long = 40L
    const val DEPARTMENT_STORE_SHOPPING_TENTHS: Long = 15L

    /**
     * What a hotel takes, in thousandths, of the trips that start outside the
     * city, and of the trips of a scenic station.
     */
    const val HOTEL_INTERCITY_CAPTURE: Long = 6L
    const val HOTEL_SCENIC_CAPTURE: Long = 10L

    /** The intercity trips a day of a station with a hinterland, in thousandths of it. */
    const val HINTERLAND_TRIPS_PERMILLE: Long = 5L

    /**
     * What an amusement park takes, in thousandths, of all the trips of the
     * stations in reach, and of the trips of the other stations on the lines
     * that call at them.
     */
    const val PARK_CAPTURE: Long = 30L
    const val PARK_LINE_CAPTURE: Long = 5L

    /** What each takes of the day pass's holders at a station in reach, in thousandths (iOS `DayPass`). */
    const val PASS_PARK_CAPTURE: Long = 100L
    const val PASS_STORE_CAPTURE: Long = 60L
    const val PASS_HOTEL_STAY: Long = 40L

    /** What a sight's visitor spends, in cents. */
    const val TEMPLE_SPEND: Long = 9_000L
    const val NIGHT_MARKET_SPEND: Long = 9_000L
    const val MUSEUM_SPEND: Long = 15_000L

    /** A sight's goods and running costs, in hundredths of what it takes. */
    const val TEMPLE_VARIABLE_COST_PERCENT: Long = 40L
    const val NIGHT_MARKET_VARIABLE_COST_PERCENT: Long = 60L
    const val MUSEUM_VARIABLE_COST_PERCENT: Long = 50L

    /** What keeping one exhibit costs a museum a day, in cents. */
    const val MUSEUM_EXHIBIT_UPKEEP: Long = 100_000L

    /** The most exhibits that count (iOS `Tourism.exhibitsCounted`). */
    const val EXHIBITS_COUNTED: Int = 12

    /** The staff, each day, in ten-thousandths of what the building cost, rounded up. */
    const val STAFF_BASIS_POINTS: Long = 4L

    /** What a sale brings at least, as a multiple of the profit of the last twelve months. */
    const val SALE_PROFIT_MULTIPLE: Long = 6L

    /** Calendar months kept. */
    const val MONTHS_KEPT: Int = 12

    /** The most any amount of the books may be (iOS `StationDemandLimits.maximumAccrued`). */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** What a customer spends, in cents; nothing at a building that lets. */
    fun spend(kind: SubsidiaryBuildingKind): Long = when (kind) {
        SubsidiaryBuildingKind.DEPARTMENT_STORE -> 5_400L
        SubsidiaryBuildingKind.HOTEL -> 25_500L
        SubsidiaryBuildingKind.AMUSEMENT_PARK -> 10_500L
        SubsidiaryBuildingKind.TEMPLE -> TEMPLE_SPEND
        SubsidiaryBuildingKind.NIGHT_MARKET -> NIGHT_MARKET_SPEND
        SubsidiaryBuildingKind.RAILWAY_MUSEUM -> MUSEUM_SPEND
        SubsidiaryBuildingKind.MORNING_MARKET -> 1_500L
        SubsidiaryBuildingKind.OFFICE_TOWER -> 2_500L
        SubsidiaryBuildingKind.LEISURE_FARM, SubsidiaryBuildingKind.THEATRE -> 10_000L
        SubsidiaryBuildingKind.SPORTS_ARENA -> 6_000L
        else -> 0L
    }

    /** The goods and running costs, in hundredths of what is taken; 55 for any kind without its own, as in Swift. */
    fun variableCostPercent(kind: SubsidiaryBuildingKind): Long = when (kind) {
        SubsidiaryBuildingKind.DEPARTMENT_STORE -> 65L
        SubsidiaryBuildingKind.TEMPLE -> TEMPLE_VARIABLE_COST_PERCENT
        SubsidiaryBuildingKind.NIGHT_MARKET -> NIGHT_MARKET_VARIABLE_COST_PERCENT
        SubsidiaryBuildingKind.RAILWAY_MUSEUM -> MUSEUM_VARIABLE_COST_PERCENT
        SubsidiaryBuildingKind.MORNING_MARKET -> 30L
        SubsidiaryBuildingKind.OFFICE_TOWER -> 40L
        SubsidiaryBuildingKind.LEISURE_FARM, SubsidiaryBuildingKind.SPORTS_ARENA -> 80L
        SubsidiaryBuildingKind.THEATRE -> 90L
        else -> 55L
    }
}

/** One month's trade. */
internal data class SubsidiaryMonth(val sales: Money = Money.ZERO, val cost: Money = Money.ZERO) : MultiRegionEncodable {
    val profit: Money get() = sales - cost

    override fun toJson(): JsonValue = MultiRegionJson.obj("sales" to sales.toJson(), "cost" to cost.toJson())

    companion object {
        fun fromJson(json: JsonValue): SubsidiaryMonth {
            val members = MultiRegionJsonObject(json)
            return SubsidiaryMonth(
                sales = Money.fromJson(members.value("sales")),
                cost = Money.fromJson(members.value("cost")),
            )
        }
    }
}

/**
 * A subsidiary's books: the month in progress, the months closed before it (at
 * most twelve, the newest last) and the totals since it opened.
 */
internal data class SubsidiaryBooks(
    /** The month in progress, as [monthIndex] counts it. */
    val month: Long = 0L,
    val thisMonth: SubsidiaryMonth = SubsidiaryMonth(),
    val closed: List<SubsidiaryMonth> = emptyList(),
    val totalSales: Money = Money.ZERO,
    val totalCost: Money = Money.ZERO,
) : MultiRegionEncodable {
    /** Last month's trade (nothing before one has closed). */
    val lastMonth: SubsidiaryMonth get() = closed.lastOrNull() ?: SubsidiaryMonth()

    /** Profit since it opened. */
    val totalProfit: Money get() = totalSales - totalCost

    /** The profit of the last twelve months, this one included. */
    val trailingProfit: Money
        get() = closed.takeLast(SubsidiaryRules.MONTHS_KEPT - 1).fold(thisMonth.profit) { sum, month -> sum + month.profit }

    /** Whether it has traded at all. */
    val hasTraded: Boolean get() = totalSales != Money.ZERO || totalCost != Money.ZERO

    /**
     * With a day's trade on day [day] booked, closing the months it has passed.
     * A month later than the calendar's (a save of the 30-day months) runs on
     * until the calendar reaches it.
     */
    fun record(sales: Money, cost: Money, day: Long): SubsidiaryBooks {
        val today = monthIndex(maxOf(0L, day))
        var months = closed
        var current = thisMonth
        val passed = hasTraded && today > month
        if (passed) {
            // The month in progress closes, then any month with no trade.
            val silent = minOf(today - month - 1L, SubsidiaryRules.MONTHS_KEPT.toLong()).toInt()
            months = (closed + current + List(silent) { SubsidiaryMonth() }).takeLast(SubsidiaryRules.MONTHS_KEPT)
            current = SubsidiaryMonth()
        }
        return SubsidiaryBooks(
            month = if (passed || !hasTraded) today else month,
            thisMonth = SubsidiaryMonth(sales = current.sales + sales, cost = current.cost + cost),
            closed = months,
            totalSales = totalSales + sales,
            totalCost = totalCost + cost,
        )
    }

    /** Whether a save may hold these books for a building of [kind]: a kind that lets has none. */
    fun isValid(kind: SubsidiaryBuildingKind): Boolean {
        val amounts = listOf(thisMonth.sales, thisMonth.cost, totalSales, totalCost) + closed.flatMap { listOf(it.sales, it.cost) }
        return month >= 0L && closed.size <= SubsidiaryRules.MONTHS_KEPT &&
            amounts.all { it.amount in 0L..SubsidiaryRules.MAXIMUM_ACCRUED } &&
            (kind.isSubsidiary || this == SubsidiaryBooks())
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "month" to MultiRegionJson.number(month),
        "thisMonth" to thisMonth.toJson(),
        "closed" to MultiRegionJson.array(closed),
        "totalSales" to totalSales.toJson(),
        "totalCost" to totalCost.toJson(),
    )

    companion object {
        /** Reads the books, every member required; [isValid] is asked apart, as in Swift. */
        fun fromJson(json: JsonValue): SubsidiaryBooks {
            val members = MultiRegionJsonObject(json)
            return SubsidiaryBooks(
                month = members.long("month"),
                thisMonth = SubsidiaryMonth.fromJson(members.value("thisMonth")),
                closed = members.list("closed", SubsidiaryMonth::fromJson),
                totalSales = Money.fromJson(members.value("totalSales")),
                totalCost = Money.fromJson(members.value("totalCost")),
            )
        }

        /** The month game day [day] is in, counted from January of game year 0 (iOS `GameCalendar.monthIndex(ofDay:)`). */
        fun monthIndex(day: Long): Long {
            // Swift traps where the day's count from year 0 passes a Long.
            Math.addExact(day, GameHolidayCalendar.daysFromCivil(GameHolidayCalendar.FIRST_REAL_YEAR, 1L, 1L) + 719_468L)
            val date = GameHolidayCalendar.dateOfDay(day)
            return 12L * date.year + (date.month - 1)
        }
    }
}

/** What one subsidiary took on a day. */
internal data class SubsidiaryDay(val customers: Long, val sales: Money, val cost: Money)

/** What a station's trips are for (iOS `StationDemandKind`). */
internal enum class SubsidiaryDemandKind(override val rawValue: String) : MultiRegionRawValue {
    RESIDENTIAL("residential"),
    OFFICE("office"),
    SHOPPING("shopping"),
    SCENIC("scenic"),
    CIVIC("civic"),
}

/** A station's demand on the day asked. */
internal data class SubsidiaryDemand(
    val kind: SubsidiaryDemandKind,
    /** The day's trips, with its weekday, events, holiday and weather already counted (iOS `scaledTrips`). */
    val trips: Long,
    /** The people of a high-speed station's hinterland; 0 for any other. */
    val hinterland: Long = 0L,
)

/** A station, as a subsidiary's trade sees it on the day asked. */
internal data class SubsidiaryStation(
    val id: Long,
    val point: CatalogPlanPoint,
    /** `null` for a station that neither starts nor draws trips. */
    val demand: SubsidiaryDemand?,
    /** Whether it takes passengers: not when it is closed (iOS `allowsService(at:)`). */
    val takesPassengers: Boolean = true,
    val isOutsideConnection: Boolean = false,
    /** The day pass's holders visiting it that day (iOS `DayPassDay.visits`). */
    val passHolders: Long = 0L,
)

/** A line, as a subsidiary's trade sees it. */
internal data class SubsidiaryLine(
    val stops: List<Long>,
    /** The stations one of its trains calls at (iOS `ServiceLine.hasTrainsCalling(at:)`). */
    val calledAt: Set<Long> = stops.toSet(),
    val isFreight: Boolean = false,
)

/** A sight, as a hotel near it sees it: its tourists that day who stay the night in each hotel (iOS `hotelGuests(of:onDay:)`). */
internal data class SubsidiarySight(val point: CatalogPlanPoint, val hotelGuests: Long)

/** One of the company's buildings (iOS `PlacedBuilding`). */
internal data class SubsidiaryBuilding(
    val id: Long,
    val kind: SubsidiaryBuildingKind,
    val centre: CatalogPlanPoint,
    /** What was paid for it, the building and the land together. */
    val cost: Money = Money.ZERO,
    /** A railway museum's exhibits. */
    val exhibits: Int = 0,
    /** A sight's tourists or a venue's riders on the day asked (iOS `sightVisitors`, `venueCustomers`). */
    val visitors: Long = 0L,
    val books: SubsidiaryBooks = SubsidiaryBooks(),
)

/** The part of a world [SubsidiaryEngine] reads, its counts those of the day asked. */
internal data class SubsidiaryWorld(
    /** Whether the company keeps accounts (iOS `accounts.mode == .management`). */
    val managed: Boolean = true,
    val stations: List<SubsidiaryStation> = emptyList(),
    val lines: List<SubsidiaryLine> = emptyList(),
    val buildings: List<SubsidiaryBuilding> = emptyList(),
    /** Every sight of a world with tourism; none without. */
    val sights: List<SubsidiarySight> = emptyList(),
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
)

/** A line of the day's ledger row, by the name iOS's `LedgerItem` saves. */
internal enum class SubsidiaryLedgerItem(override val rawValue: String) : MultiRegionRawValue {
    SALES("subsidiarySales"),
    COST("subsidiaryCost"),
}

/** The ledger row of a day's trade (iOS `LedgerEntry` of kind `dailySubsidiary`): the balance moves by [amount]. */
internal data class SubsidiaryLedgerRow(
    val day: Long,
    val time: GameTime,
    val amount: Money,
    /** The sales, in, and the costs, out (negative). */
    val breakdown: List<Pair<SubsidiaryLedgerItem, Money>>,
)

/** What a midnight leaves: every building with its books, and the row to write, if any. */
internal data class SubsidiarySettlement(val buildings: List<SubsidiaryBuilding>, val row: SubsidiaryLedgerRow?)

/** What `Subsidiary.swift` adds to `GameWorld`, on values. */
internal object SubsidiaryEngine {
    private const val REACH_SQUARED: Long = SubsidiaryRules.REACH * SubsidiaryRules.REACH

    // region Queries

    /**
     * The customers [building] would have on [world]'s day, shared with the
     * subsidiaries of its kind within reach of it.
     */
    fun customers(world: SubsidiaryWorld, building: SubsidiaryBuilding): Long =
        if (building.kind.isSubsidiary) customers(world, building, servedStations(world)) else 0L

    /**
     * What [building] takes and spends on [world]'s day: its customers at their
     * spend, less the goods and running costs and the day's staff. Nothing for
     * a building that lets.
     */
    fun day(world: SubsidiaryWorld, building: SubsidiaryBuilding): SubsidiaryDay {
        if (!building.kind.isSubsidiary) return SubsidiaryDay(0L, Money.ZERO, Money.ZERO)
        return day(building, customers(world, building), world.ruleModifiers)
    }

    // endregion

    /**
     * Settles day [day] of every subsidiary at [time]: its books, and one
     * ledger row of the sales taken and the costs paid. Nothing in free play,
     * and no row for a day that took and cost nothing.
     */
    fun settle(world: SubsidiaryWorld, day: Long, time: GameTime): SubsidiarySettlement {
        if (!world.managed) return SubsidiarySettlement(world.buildings, null)
        val served = servedStations(world)
        var sales = Money.ZERO
        var cost = Money.ZERO
        val buildings = world.buildings.map { building ->
            if (!building.kind.isSubsidiary) return@map building
            val result = day(building, customers(world, building, served), world.ruleModifiers)
            sales += result.sales
            cost += result.cost
            building.copy(books = building.books.record(result.sales, result.cost, day))
        }
        if (sales <= Money.ZERO && cost <= Money.ZERO) return SubsidiarySettlement(buildings, null)
        val breakdown = listOf(SubsidiaryLedgerItem.SALES to sales, SubsidiaryLedgerItem.COST to Money.ZERO - cost)
        return SubsidiarySettlement(buildings, SubsidiaryLedgerRow(day, time, sales - cost, breakdown))
    }

    /** Stations a passenger train calls at that take passengers. */
    private fun servedStations(world: SubsidiaryWorld): Set<Long> {
        val called = world.lines.filterNot { it.isFreight }.flatMapTo(HashSet()) { it.calledAt }
        return world.stations.filter { it.takesPassengers && it.id in called }.mapTo(HashSet()) { it.id }
    }

    private fun customers(world: SubsidiaryWorld, building: SubsidiaryBuilding, served: Set<Long>): Long {
        // A sight's customers are its own tourists, a venue's the riders it brings.
        if (building.kind.isSight || building.kind.isVenue) return building.visitors
        // Numerators are in (trips × thousandths of capture × tenths ×
        // thousandths of weight), over 10,000,000.
        var numerator = 0L
        fun take(people: Long, capture: Long, tenths: Long, weight: Long) {
            val share = Math.multiplyExact(Math.multiplyExact(Math.multiplyExact(people, capture), tenths), weight)
            numerator = Math.addExact(numerator, share)
        }
        var best = 0L
        val inReach = HashSet<Long>()
        for (station in world.stations) {
            if (station.id !in served) continue
            val weight = weight(station, building)
            if (weight <= 0L) continue
            inReach.add(station.id)
            val demand = station.demand ?: continue
            best = maxOf(best, weight)
            when (building.kind) {
                SubsidiaryBuildingKind.DEPARTMENT_STORE -> {
                    val shopping = demand.kind == SubsidiaryDemandKind.SHOPPING
                    val tenths = if (shopping) SubsidiaryRules.DEPARTMENT_STORE_SHOPPING_TENTHS else 10L
                    take(demand.trips, SubsidiaryRules.DEPARTMENT_STORE_CAPTURE, tenths, weight)
                    take(station.passHolders, SubsidiaryRules.PASS_STORE_CAPTURE, 10L, weight)
                }
                SubsidiaryBuildingKind.HOTEL -> {
                    if (station.isOutsideConnection || demand.hinterland > 0L) {
                        val hinterland = Math.multiplyExact(demand.hinterland, SubsidiaryRules.HINTERLAND_TRIPS_PERMILLE) / 1_000L
                        val intercity = Math.addExact(demand.trips, hinterland)
                        take(intercity, SubsidiaryRules.HOTEL_INTERCITY_CAPTURE, 10L, weight)
                    }
                    if (demand.kind == SubsidiaryDemandKind.SCENIC) {
                        take(demand.trips, SubsidiaryRules.HOTEL_SCENIC_CAPTURE, 10L, weight)
                    }
                    take(station.passHolders, SubsidiaryRules.PASS_HOTEL_STAY, 10L, weight)
                }
                SubsidiaryBuildingKind.AMUSEMENT_PARK -> {
                    take(demand.trips, SubsidiaryRules.PARK_CAPTURE, 10L, weight)
                    take(station.passHolders, SubsidiaryRules.PASS_PARK_CAPTURE, 10L, weight)
                }
                else -> Unit
            }
        }
        if (building.kind == SubsidiaryBuildingKind.AMUSEMENT_PARK && best > 0L) {
            // The other stations on the lines that call at the stations in reach.
            val along = HashSet<Long>()
            for (line in world.lines) {
                if (line.isFreight) continue
                val calls = line.stops.filter { it in served && it in line.calledAt }
                if (calls.any { it in inReach }) along.addAll(calls)
            }
            for (station in world.stations) {
                if (station.id !in along || station.id in inReach) continue
                take(station.demand?.trips ?: continue, SubsidiaryRules.PARK_LINE_CAPTURE, 10L, best)
            }
        }
        val rivals = world.buildings.count { it.kind == building.kind && distanceSquared(it.centre, building.centre) <= REACH_SQUARED }
        var guests = 0L
        if (building.kind == SubsidiaryBuildingKind.HOTEL) {
            // The tourists of the sights near it who stay the night.
            for (sight in world.sights) {
                if (distanceSquared(sight.point, building.centre) <= REACH_SQUARED) guests = Math.addExact(guests, sight.hotelGuests)
            }
        }
        return Math.addExact(numerator / 10_000_000L / maxOf(1, rivals), guests)
    }

    /** What a station's trips count for at [building], in thousandths: 1000 beside it, falling with the squared distance to 0 at the reach. */
    private fun weight(station: SubsidiaryStation, building: SubsidiaryBuilding): Long {
        val squared = distanceSquared(station.point, building.centre)
        return if (squared > REACH_SQUARED) 0L else 1_000L - 1_000L * squared / REACH_SQUARED
    }

    private fun distanceSquared(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    private fun day(building: SubsidiaryBuilding, customers: Long, rules: WorldRuleModifiers): SubsidiaryDay {
        val sales = Math.multiplyExact(customers, SubsidiaryRules.spend(building.kind))
        val variable = Math.multiplyExact(sales, SubsidiaryRules.variableCostPercent(building.kind)) / 100L
        val staff = Math.addExact(Math.multiplyExact(building.cost.amount, SubsidiaryRules.STAFF_BASIS_POINTS), 9_999L) / 10_000L
        // A museum keeps its exhibits whether anyone comes.
        val keeping = minOf(building.exhibits, SubsidiaryRules.EXHIBITS_COUNTED) * SubsidiaryRules.MUSEUM_EXHIBIT_UPKEEP
        return SubsidiaryDay(
            customers = customers,
            sales = rules.revenue(Money(sales)),
            cost = rules.otherCost(Money(Math.addExact(Math.addExact(variable, staff), keeping))),
        )
    }
}
