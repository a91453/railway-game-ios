package io.github.a91453.railwaygame

/*
 * Decision 2142 (iOS decisions 222, 499, 1153, 1800): station commerce, three
 * levels of shops inside a station (convenience store, arcade, mall) earning
 * each midnight from the people passing through. A 1:1 port of GameCore's
 * `City/StationCommerce.swift`.
 *
 * Pure values, whole numbers only: what Swift mutates on `GameWorld`, this
 * takes as a [StationCommerceWorld] snapshot and returns new state and bookings.
 * GameCore remains the one authority for a world's state; nothing in the app
 * reads this yet. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift sources.
 */

/**
 * A level of a station's shops (iOS `StationCommerceLevel`, decision 222).
 * Serialized as its integer raw value (1, 2 or 3), matching Swift's `Int` enum.
 */
internal enum class StationCommerceLevel(val rawValue: Int) : MultiRegionEncodable {
    CONVENIENCE_STORE(1),
    ARCADE(2),
    MALL(3),
    ;

    /** The level after this one, or `null` for the top. */
    val next: StationCommerceLevel? get() = fromRawValue(rawValue + 1)

    /** What building this level costs on top of the levels below, in cents. */
    val price: Money
        get() = when (this) {
            CONVENIENCE_STORE -> Money(105_000_000L)
            ARCADE -> Money(945_000_000L)
            MALL -> Money(3_750_000_000L)
        }

    /** What a person through the station brings in, in cents (NT$, decision 499). */
    val centsPerPerson: Long
        get() = when (this) {
            CONVENIENCE_STORE -> 75L
            ARCADE -> 90L
            MALL -> 135L
        }

    /** People a day at which the shops take half their asymptotic maximum. */
    val halfPeople: Long
        get() = when (this) {
            CONVENIENCE_STORE -> 3_000L
            ARCADE -> 20_000L
            MALL -> 90_000L
        }

    /** The upkeep a day, in cents. */
    val upkeep: Money
        get() = when (this) {
            CONVENIENCE_STORE -> Money(18_000L)
            ARCADE -> Money(90_000L)
            MALL -> Money(450_000L)
        }

    /** What [people] through the station bring in a day, in whole dollars (as cents). */
    fun takings(people: Long): Money {
        val clamped = maxOf(0L, minOf(people, StationCommerceDay.MAXIMUM_PEOPLE))
        return Money(Math.multiplyExact(centsPerPerson, customers(clamped)) / 100L * 100L)
    }

    /** Of [people] through the station, how many buy something there. */
    fun customers(people: Long): Long {
        val clamped = maxOf(0L, minOf(people, StationCommerceDay.MAXIMUM_PEOPLE))
        return Math.multiplyExact(clamped, halfPeople) / Math.addExact(clamped, halfPeople)
    }

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue.toLong())

    companion object {
        fun fromRawValue(rawValue: Int): StationCommerceLevel? = entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(json: JsonValue): StationCommerceLevel {
            val raw = MultiRegionJson.asLong(json)
            if (raw !in Int.MIN_VALUE..Int.MAX_VALUE) {
                throw MultiRegionDecodingException("StationCommerceLevel $raw is out of range.")
            }
            return fromRawValue(raw.toInt())
                ?: throw MultiRegionDecodingException("$raw is not a StationCommerceLevel.")
        }
    }
}

/** A day of a station's shops (iOS `StationCommerceDay`, decision 222). */
internal data class StationCommerceDay(
    /** The people through the station: got on and off, a change counted once. */
    val people: Long,
    val takings: Money,
    val upkeep: Money,
) {
    val net: Money get() = takings - upkeep

    companion object {
        /** Most people a day the shops count: twice `GameWorld.maximumHourly` (2^41). */
        const val MAXIMUM_PEOPLE: Long = 2L * LineAccountsEngine.MAXIMUM_HOURLY

        val ZERO = StationCommerceDay(people = 0L, takings = Money.ZERO, upkeep = Money.ZERO)
    }
}

/** Whether a station is open or closed to passengers (subset of iOS `StationOperationMode`). */
internal enum class StationCommerceOperationMode(override val rawValue: String) : MultiRegionRawValue {
    NORMAL("normal"),
    CLOSED("closed"),
}

/** Station demand snapshot used when line accounts are off (iOS `StationDemand`). */
internal data class StationCommerceStationDemand(
    val dailyTrips: Long,
) {
    /** Station trips on [day], scaled by weekday factors rounded half up (iOS `StationDemand.trips(onDay:)`). */
    fun trips(onDay: Long): Long {
        val factor = StationCommerceEngine.WEEKDAY_FACTORS[StationCommerceEngine.weekday(onDay)]
        return Math.addExact(Math.multiplyExact(dailyTrips, factor), 500L) / 1_000L
    }
}

/** Station snapshot for [StationCommerceEngine]. */
internal data class StationCommerceStation(
    val id: Long,
    val isDepot: Boolean = false,
    val isSignal: Boolean = false,
    val operationMode: StationCommerceOperationMode = StationCommerceOperationMode.NORMAL,
    val commerce: StationCommerceLevel? = null,
    val demand: StationCommerceStationDemand? = null,
)

/** One asset record for a station commerce level (30-year building life). */
internal data class StationCommerceAssetRecord(
    val owner: Long,
    val acquired: GameTime,
    val cost: Money,
    val depreciation: Money = Money.ZERO,
    val days: Long = 0L,
) {
    val bookValue: Money get() = cost - depreciation
}

/** Ledger breakdown item for daily station commerce settlement. */
internal enum class StationCommerceLedgerItem(override val rawValue: String) : MultiRegionRawValue {
    STATION_COMMERCE_REVENUE("stationCommerceRevenue"),
    STATION_COMMERCE_UPKEEP("stationCommerceUpkeep"),
}

/** One breakdown line in a daily station commerce ledger entry. */
internal data class StationCommerceLedgerLine(
    val item: StationCommerceLedgerItem,
    val amount: Money,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "item" to item.toJson(),
        "amount" to amount.toJson(),
    )
}

/** The single daily ledger entry written by `settleStationCommerce` (iOS `LedgerEntry`). */
internal data class StationCommerceLedgerEntry(
    val day: Long,
    val time: GameTime,
    val amount: Money,
    val breakdown: List<StationCommerceLedgerLine>,
) : MultiRegionEncodable {
    val kind: String get() = KIND

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to MultiRegionJson.text(KIND),
        "day" to MultiRegionJson.number(day),
        "time" to MultiRegionJson.number(time.seconds),
        "amount" to amount.toJson(),
        "breakdown" to MultiRegionJson.array(breakdown),
    )

    companion object {
        const val KIND: String = "dailyStationCommerce"
    }
}

/** The slice of a world that [StationCommerceEngine] reads and updates. */
internal data class StationCommerceWorld(
    val managed: Boolean = true,
    val unlimitedFunds: Boolean = false,
    val clock: GameTime = GameTime.ZERO,
    val balance: Money = Money.ZERO,
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val weeklyDemand: Boolean = false,
    val lineAccounts: LineAccounts? = null,
    val stations: List<StationCommerceStation> = emptyList(),
    val commerceAssets: List<StationCommerceAssetRecord> = emptyList(),
    /** Sum of `cost.amount` of all non-commerce assets, for the `maximumAssetCost` cap. */
    val otherAssetCost: Long = 0L,
) {
    fun station(id: Long): StationCommerceStation? = stations.firstOrNull { it.id == id }

    val totalAssetCost: Long
        get() = commerceAssets.fold(otherAssetCost) { sum, record -> Math.addExact(sum, record.cost.amount) }
}

/** Why a station commerce command is refused (iOS `GameError`). */
internal sealed interface StationCommerceRefusal {
    data class UnknownStation(val id: Long) : StationCommerceRefusal

    data class StationIsDepot(val id: Long) : StationCommerceRefusal

    data class StationIsSignal(val id: Long) : StationCommerceRefusal

    data class NoStationCommerce(val id: Long) : StationCommerceRefusal

    data object StationCommerceMaxedOut : StationCommerceRefusal

    data class InsufficientFunds(val required: Money, val available: Money) : StationCommerceRefusal
}

/** Result of a station commerce command. */
internal sealed interface StationCommerceResult<out T> {
    data class Done<out T>(val value: T) : StationCommerceResult<T>

    data class Refused(val reason: StationCommerceRefusal) : StationCommerceResult<Nothing>
}

/** Capital-day movement booked by acquiring or disposing station commerce assets. */
internal data class StationCommerceCapitalBooking(
    val day: Long,
    val capitalSpending: Money = Money.ZERO,
    val writeOff: Money = Money.ZERO,
)

/** Updated world and optional capital booking after a build, upgrade or demolish command. */
internal data class StationCommerceChange(
    val world: StationCommerceWorld,
    val capitalBooking: StationCommerceCapitalBooking? = null,
)

/** Updated world and optional daily ledger entry after midnight settlement. */
internal data class StationCommerceSettlement(
    val world: StationCommerceWorld,
    val entry: StationCommerceLedgerEntry?,
)

/** Pure-value rules for station commerce (iOS `StationCommerce.swift`). */
internal object StationCommerceEngine {
    /** Maximum people counted per day (2^41). */
    const val MAXIMUM_PEOPLE: Long = StationCommerceDay.MAXIMUM_PEOPLE

    /** Maximum total recorded asset cost (iOS `CompanyAccounts.maximumAssetCost`, 2^50). */
    const val MAXIMUM_ASSET_COST: Long = MisbuildRefundLedger.MAXIMUM_ASSET_COST

    /** Depreciation life of station commerce assets in days: 30 book years of 360 days. */
    const val ASSET_LIFE_DAYS: Long = 30L * 360L

    /** Weekday factors in thousandths, Sunday first (iOS `StationDemand.weekdayFactors`). */
    val WEEKDAY_FACTORS: List<Long> = listOf(840L, 1_040L, 1_020L, 1_020L, 1_040L, 1_120L, 920L)

    /** Weekday of game day [day], 0 for Sunday to 6 for Saturday (day 0 is Monday). */
    fun weekday(day: Long): Int = ((Math.addExact(day, 1L) % 7L + 7L) % 7L).toInt()

    /**
     * Exact trip-scaling formula from `PassengerDemand.swift` (`scaledTrips`),
     * usable as a [scaleTrips] helper when line accounts are off.
     */
    fun scaledTrips(
        trips: Long,
        holidayBoost: Long = 0L,
        transitDisruptionBoost: Long = 0L,
        weatherDrop: Long = 0L,
        localEventMultiplier: Long = 1_000L,
        hasDisruptionsOrEvents: Boolean = true,
    ): Long {
        if (!hasDisruptionsOrEvents) return trips
        val network = Math.multiplyExact(
            Math.addExact(Math.addExact(1_000L, holidayBoost), transitDisruptionBoost),
            Math.subtractExact(1_000L, weatherDrop),
        ) / 1_000L
        return Math.addExact(
            Math.multiplyExact(Math.multiplyExact(trips, localEventMultiplier), network),
            500_000L,
        ) / 1_000_000L
    }

    /**
     * The people through station [id] on [onDay] that the shops count
     * (decision 222): from line accounts when enabled (boarded + alighted -
     * transferred), else twice the station's scaled daily trips capped at
     * [MAXIMUM_PEOPLE]. None at a closed or unknown station.
     */
    fun stationCommercePeople(
        world: StationCommerceWorld,
        id: Long,
        onDay: Long,
        scaleTrips: (trips: Long, stationId: Long, day: Long) -> Long = { trips, _, _ -> trips },
    ): Long {
        val station = world.station(id) ?: return 0L
        if (station.operationMode == StationCommerceOperationMode.CLOSED) return 0L
        val accounts = world.lineAccounts
        if (accounts != null) {
            return LineAccountsEngine.stationFlow(accounts, id, onDay)?.people ?: 0L
        }
        val demand = station.demand ?: return 0L
        val base = if (world.weeklyDemand) demand.trips(onDay) else demand.dailyTrips
        val trips = scaleTrips(base, id, onDay)
        return minOf(Math.multiplyExact(2L, maxOf(0L, trips)), StationCommerceDay.MAXIMUM_PEOPLE)
    }

    /**
     * What station [id]'s shops at [level] (its own by default) take and spend
     * on [onDay]; zero if neither [level] nor the station's own commerce is set.
     */
    fun stationCommerceDay(
        world: StationCommerceWorld,
        id: Long,
        level: StationCommerceLevel? = null,
        onDay: Long,
        scaleTrips: (trips: Long, stationId: Long, day: Long) -> Long = { trips, _, _ -> trips },
    ): StationCommerceDay {
        val effectiveLevel = level ?: world.station(id)?.commerce ?: return StationCommerceDay.ZERO
        val people = stationCommercePeople(world, id, onDay, scaleTrips)
        return StationCommerceDay(
            people = people,
            takings = world.ruleModifiers.revenue(effectiveLevel.takings(people)),
            upkeep = world.ruleModifiers.maintenanceCost(effectiveLevel.upkeep),
        )
    }

    /**
     * Builds a convenience store in station [id] (decision 222), checking
     * unknown station, depot, signal (decision 1153), existing commerce and
     * funds in that exact Swift order.
     */
    fun buildStationCommerce(world: StationCommerceWorld, id: Long): StationCommerceResult<StationCommerceChange> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return StationCommerceResult.Refused(StationCommerceRefusal.UnknownStation(id))
        val station = world.stations[index]
        if (station.isDepot) return StationCommerceResult.Refused(StationCommerceRefusal.StationIsDepot(id))
        if (station.isSignal) return StationCommerceResult.Refused(StationCommerceRefusal.StationIsSignal(id))
        if (station.commerce != null) return StationCommerceResult.Refused(StationCommerceRefusal.StationCommerceMaxedOut)
        return raiseStationCommerce(world, index, StationCommerceLevel.CONVENIENCE_STORE)
    }

    /**
     * Upgrades station [id]'s shops by one level (decision 222), checking
     * unknown station, missing commerce, top level and funds in exact Swift order.
     */
    fun upgradeStationCommerce(world: StationCommerceWorld, id: Long): StationCommerceResult<StationCommerceChange> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return StationCommerceResult.Refused(StationCommerceRefusal.UnknownStation(id))
        val level = world.stations[index].commerce
            ?: return StationCommerceResult.Refused(StationCommerceRefusal.NoStationCommerce(id))
        val next = level.next
            ?: return StationCommerceResult.Refused(StationCommerceRefusal.StationCommerceMaxedOut)
        return raiseStationCommerce(world, index, next)
    }

    /**
     * Demolishes station [id]'s shops (decision 222): nothing is refunded,
     * every `stationCommerce` asset record for [id] is removed and its book
     * value is written off (in management mode when positive).
     */
    fun demolishStationCommerce(world: StationCommerceWorld, id: Long): StationCommerceResult<StationCommerceChange> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return StationCommerceResult.Refused(StationCommerceRefusal.UnknownStation(id))
        if (world.stations[index].commerce == null) {
            return StationCommerceResult.Refused(StationCommerceRefusal.NoStationCommerce(id))
        }
        val updatedStations = world.stations.toMutableList().also { it[index] = it[index].copy(commerce = null) }
        var lost = Money.ZERO
        val keptAssets = mutableListOf<StationCommerceAssetRecord>()
        for (record in world.commerceAssets) {
            if (record.owner == id) {
                lost += record.bookValue
            } else {
                keptAssets.add(record)
            }
        }
        val day = GameTime.floorDivide(world.clock.seconds, GameTime.SECONDS_PER_DAY)
        val booking = if (world.managed && lost > Money.ZERO) {
            StationCommerceCapitalBooking(day = day, writeOff = lost)
        } else {
            null
        }
        return StationCommerceResult.Done(
            StationCommerceChange(
                world = world.copy(stations = updatedStations, commerceAssets = keptAssets),
                capitalBooking = booking,
            ),
        )
    }

    /**
     * Settles [day]'s takings and upkeep of every station's shops as one ledger
     * row at [time] (decision 222). Writes nothing when both totals are zero.
     */
    fun settleStationCommerce(
        world: StationCommerceWorld,
        day: Long,
        time: GameTime,
        scaleTrips: (trips: Long, stationId: Long, day: Long) -> Long = { trips, _, _ -> trips },
    ): StationCommerceSettlement {
        var takings = Money.ZERO
        var upkeep = Money.ZERO
        for (station in world.stations) {
            if (station.commerce == null) continue
            val result = stationCommerceDay(world, id = station.id, onDay = day, scaleTrips = scaleTrips)
            takings += result.takings
            upkeep += result.upkeep
        }
        if (takings <= Money.ZERO && upkeep <= Money.ZERO) {
            return StationCommerceSettlement(world = world, entry = null)
        }
        val net = takings - upkeep
        val entry = StationCommerceLedgerEntry(
            day = day,
            time = time,
            amount = net,
            breakdown = listOf(
                StationCommerceLedgerLine(StationCommerceLedgerItem.STATION_COMMERCE_REVENUE, takings),
                StationCommerceLedgerLine(StationCommerceLedgerItem.STATION_COMMERCE_UPKEEP, Money.ZERO - upkeep),
            ),
        )
        val nextBalance = if (world.unlimitedFunds) world.balance else world.balance + net
        return StationCommerceSettlement(world = world.copy(balance = nextBalance), entry = entry)
    }

    /** Whether a station's commerce state is valid (a depot or signal cannot hold shops). */
    fun isValidStationCommerce(station: StationCommerceStation): Boolean =
        station.commerce == null || (!station.isDepot && !station.isSignal)

    private fun raiseStationCommerce(
        world: StationCommerceWorld,
        index: Int,
        level: StationCommerceLevel,
    ): StationCommerceResult<StationCommerceChange> {
        val price = world.ruleModifiers.constructionCost(level.price)
        require(price >= Money.ZERO) { "spend(_:) requires a non-negative amount" }
        val canAfford = world.unlimitedFunds || price <= Money.ZERO || price <= world.balance
        if (!canAfford) {
            return StationCommerceResult.Refused(
                StationCommerceRefusal.InsufficientFunds(required = price, available = world.balance),
            )
        }
        val nextBalance = if (world.unlimitedFunds) world.balance else world.balance - price
        val stationId = world.stations[index].id
        val updatedStations = world.stations.toMutableList().also { it[index] = it[index].copy(commerce = level) }
        val day = GameTime.floorDivide(world.clock.seconds, GameTime.SECONDS_PER_DAY)
        var nextAssets = world.commerceAssets
        var booking: StationCommerceCapitalBooking? = null
        if (world.managed) {
            val room = Math.subtractExact(MAXIMUM_ASSET_COST, world.totalAssetCost)
            val recorded = Money(maxOf(0L, minOf(price.amount, room)))
            nextAssets = nextAssets + StationCommerceAssetRecord(
                owner = stationId,
                acquired = world.clock,
                cost = recorded,
            )
            if (price > Money.ZERO) {
                booking = StationCommerceCapitalBooking(day = day, capitalSpending = price)
            }
        }
        return StationCommerceResult.Done(
            StationCommerceChange(
                world = world.copy(
                    balance = nextBalance,
                    stations = updatedStations,
                    commerceAssets = nextAssets,
                ),
                capitalBooking = booking,
            ),
        )
    }
}
