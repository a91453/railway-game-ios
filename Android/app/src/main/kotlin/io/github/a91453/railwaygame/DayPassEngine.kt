package io.github.a91453.railwaygame

/*
 * Decision 2140 (iOS decisions 324, 551 and 1800): the day pass, a 1:1 port of
 * GameCore's `Economy/DayPass.swift`, with the count of a day's buyers that
 * fills its `DayPassDay` (the end of `touristFlows` in
 * `Passenger/Tourism.swift`). Only the sights' tourists buy a pass, by what the
 * rides it covers are worth; every ride is charged as it is boarded, and at
 * midnight the day's passes are settled as one row: their sales in, the fares
 * they covered out.
 *
 * Pure values: how many tourists there are, which stations can be ridden
 * between and what a trip pays are GameCore's to say, and are given here.
 * GameCore stays the one authority for a company's fares, and nothing in the
 * app reads this yet. Stations and sights are named by their raw IDs. A sum
 * past a `Long` throws where it traps in Swift. Change iOS first: the tests
 * read the Swift source.
 */

/** One step of a fare by distance (iOS `FareBand`), in metres; the last has no end. */
internal data class DayPassFareBand(val fromMeters: Long, val toMeters: Long?, val fare: Money)

/** The fare rules a first price is worked out from (iOS `FareRules`, the part the day pass reads). */
internal sealed interface DayPassFareRules {
    /** The fare of a trip whose straight-line distance is `√squaredDistance` world units. */
    fun fare(squaredDistance: Long): Money

    data class Flat(val fare: Money) : DayPassFareRules {
        override fun fare(squaredDistance: Long): Money = fare
    }

    data class Distance(val bands: List<DayPassFareBand>) : DayPassFareRules {
        override fun fare(squaredDistance: Long): Money {
            for (band in bands) {
                val to = band.toMeters ?: return band.fare
                val limit = Math.multiplyExact(to, AnnualTaxesEngine.UNITS_PER_METRE)
                if (squaredDistance < Math.multiplyExact(limit, limit)) return band.fare
            }
            return bands.lastOrNull()?.fare ?: Money.ZERO
        }
    }

    companion object {
        /** What a fare of 0 or less is charged as: NT$15 (iOS `FareRules.standardMinimum`). */
        val STANDARD_MINIMUM = Money(1_500L)

        fun charged(fare: Money): Money = if (fare > Money.ZERO) fare else STANDARD_MINIMUM
    }
}

/**
 * A day of passes: how many sold and for what, the fares of the rides they
 * covered, and how many holders each station saw. No save holds one: it is
 * worked out from the day's tourists.
 */
internal data class DayPassDay(
    val sold: Long = 0L,
    val sales: Money = Money.ZERO,
    /** The fares of the buyers' trips to their sights and back, which they would have paid without a pass. */
    val journeyFares: Money = Money.ZERO,
    /** The extra rides between sights and their fares, ridden only on a pass. */
    val rides: Long = 0L,
    val rideFares: Money = Money.ZERO,
    /** Pass holders by the station they visited: their sight's, and the next sight's. */
    val visits: Map<Long, Long> = emptyMap(),
) {
    /** What the passes brought against selling none. */
    val net: Money get() = sales - journeyFares
}

/** A sight and the station that serves it. */
internal data class DayPassSight(val id: Long, val station: Long)

/** Tourists who ride from [source] to a sight, and [back] when they can. */
internal data class DayPassTourists(val source: Long, val count: Long, val back: Boolean)

/** A day's tourists of one sight served by [station], by where they set out. */
internal data class DayPassSightVisitors(val station: Long, val tourists: List<DayPassTourists>)

/** What setting the pass's price did. */
internal sealed interface DayPassPriceChange {
    /** The pass is sold at [price] from now on, or no more with `null`. The passengers' plan is to be worked out again. */
    data class Set(val price: Money?) : DayPassPriceChange

    /** The price is outside NT$1 to the highest fare, or not whole dollars (iOS `GameError.invalidFareRules`); nothing changed. */
    data object InvalidFareRules : DayPassPriceChange
}

/** The day-pass rules. */
internal object DayPassEngine {
    /** The share of a sight's tourists who buy at half what the rides are worth or less, in thousandths. */
    const val FULL_UPTAKE: Long = 500L

    /** The suggested price, in fares for the network's shortest trips. */
    const val SUGGESTED_FARES: Long = 3L

    /** The share of pass holders near the company's park or store who go in, and near its hotel who stay, in thousandths. */
    const val PARK_CAPTURE: Long = 100L
    const val STORE_CAPTURE: Long = 60L
    const val HOTEL_STAY: Long = 40L

    /** The highest fare a rule, or price a pass, may have (iOS `FareRules.maximumFare`). */
    val MAXIMUM_FARE = Money(3_000_000_000L)

    /** The lowest price of a pass: NT$1. */
    private val LOWEST_PRICE = Money(100L)

    // region The price

    /**
     * The share of tourists who buy a pass at [price] when its rides are worth
     * [value], in thousandths: [FULL_UPTAKE] up to half the value, falling in a
     * line to none at the value.
     */
    fun uptake(price: Money, value: Money): Long {
        if (value <= Money.ZERO || price >= value) return 0L
        val below = (value - price).amount
        return minOf(FULL_UPTAKE, Math.multiplyExact(FULL_UPTAKE * 2L, below) / value.amount)
    }

    /** A first price to offer under [rules]: three times the fare of the shortest trip, as charged. */
    fun suggestedPrice(rules: DayPassFareRules): Money =
        Money(Math.multiplyExact(SUGGESTED_FARES, DayPassFareRules.charged(rules.fare(squaredDistance = 0L)).amount))

    /** Sells a day pass at [price] from now on, or stops selling it with `null`. */
    fun setDayPass(price: Money?): DayPassPriceChange =
        if (price == null || isPrice(price)) DayPassPriceChange.Set(price) else DayPassPriceChange.InvalidFareRules

    /** Why a save's price breaks a rule, or `null` (iOS `GameWorld.accountsProblem`). */
    fun priceProblem(price: Money?): String? =
        if (price == null || isPrice(price)) null else "The day pass's price is out of range."

    private fun isPrice(price: Money): Boolean = price in LOWEST_PRICE..MAXIMUM_FARE && price.amount % 100L == 0L

    /** The member a save's accounts have for the pass: none while none is sold. */
    fun accountsMembers(price: Money?): JsonValue.Object = MultiRegionJson.obj("dayPass" to price?.toJson())

    /**
     * The price in a save's [accounts], `null` when it sells none (every save
     * before version 68), times [scale]: 3 for a save from before version 76,
     * whose amounts were dollars at 3 to 1 (iOS `Money.decodingScale`).
     */
    fun priceFromAccounts(accounts: JsonValue, scale: Long = 1L): Money? {
        val price = MultiRegionJsonObject(accounts).optional("dayPass")?.let(Money::fromJson) ?: return null
        return try {
            Money(Math.multiplyExact(price.amount, scale))
        } catch (_: ArithmeticException) {
            throw MultiRegionDecodingException("The amount is too large to convert.")
        }
    }

    // endregion

    // region A day's passes

    /**
     * The passes of a day: none unless the company is managed, has tourism and
     * sells one. [count] answers what they sold at the price, before the
     * world's modifiers ([count] of this object, on the day's network).
     */
    fun dayPassDay(
        managed: Boolean,
        price: Money?,
        hasTourism: Boolean,
        modifiers: WorldRuleModifiers,
        count: (Money) -> DayPassDay,
    ): DayPassDay {
        if (!managed || price == null || !hasTourism) return DayPassDay()
        val passes = count(price)
        return passes.copy(
            sales = modifiers.revenue(passes.sales),
            journeyFares = modifiers.revenue(passes.journeyFares),
            rideFares = modifiers.revenue(passes.rideFares),
        )
    }

    /**
     * Who of the [visitors] buys a pass at [price], and the rides it adds: each
     * sight's are rounded down by where they set out, and the day's amounts to
     * whole dollars once at the end.
     *
     * [visitors] are those of the map's own sights that a station serves on
     * foot; [sights] every sight with a station, in the map's order.
     */
    fun count(
        price: Money,
        visitors: List<DayPassSightVisitors>,
        sights: List<DayPassSight>,
        squaredDistance: (Long, Long) -> Long?,
        reaches: (Long, Long) -> Boolean,
        passFare: (Long, Long) -> Money,
    ): DayPassDay {
        var sold = 0L
        var journeyFares = 0L
        var rides = 0L
        var rideFares = 0L
        val visits = mutableMapOf<Long, Long>()
        fun visit(station: Long, holders: Long) {
            visits[station] = Math.addExact(visits[station] ?: 0L, holders)
        }
        for ((station, tourists) in visitors) {
            val next = nextSight(station, sights, squaredDistance, reaches)
            val ride = if (next == null) Money.ZERO else passFare(station, next.station) + passFare(next.station, station)
            for (tourist in tourists) {
                val journey = passFare(tourist.source, station) +
                    if (tourist.back) passFare(station, tourist.source) else Money.ZERO
                val buyers = Math.multiplyExact(tourist.count, uptake(price, value = journey + ride)) / 1_000L
                if (buyers <= 0L) continue
                sold = Math.addExact(sold, buyers)
                journeyFares = Math.addExact(journeyFares, Math.multiplyExact(buyers, journey.amount))
                visit(station, buyers)
                if (next != null) {
                    visit(next.station, buyers)
                    rides = Math.addExact(rides, Math.multiplyExact(2L, buyers))
                    rideFares = Math.addExact(rideFares, Math.multiplyExact(buyers, ride.amount))
                }
            }
        }
        return DayPassDay(
            sold = sold,
            sales = wholeDollars(Math.multiplyExact(sold, price.amount)),
            journeyFares = wholeDollars(journeyFares),
            rides = rides,
            rideFares = wholeDollars(rideFares),
            visits = visits,
        )
    }

    /**
     * What a ride pays on the company's own network: [tripFare] without the
     * outside connection's [outsideFare] when either end is one; 0 when there
     * is no fare.
     */
    fun passFare(tripFare: Money?, isOriginOutside: Boolean, isDestinationOutside: Boolean, outsideFare: Money): Money = when {
        tripFare == null -> Money.ZERO
        isOriginOutside || isDestinationOutside -> tripFare - outsideFare
        else -> tripFare
    }

    /**
     * The other sight a pass holder at the sight served by [station] rides on
     * to: the nearest by straight line whose station is another and can be
     * ridden to and back, the lower station first on a tie.
     */
    fun nextSight(
        station: Long,
        sights: List<DayPassSight>,
        squaredDistance: (Long, Long) -> Long?,
        reaches: (Long, Long) -> Boolean,
    ): DayPassSight? {
        var best: DayPassSight? = null
        var nearest = 0L
        for (sight in sights) {
            if (sight.station == station) continue
            val distance = squaredDistance(station, sight.station) ?: continue
            val known = best
            if (known != null && (nearest < distance || (nearest == distance && known.station <= sight.station))) continue
            if (!reaches(station, sight.station) || !reaches(sight.station, station)) continue
            best = sight
            nearest = distance
        }
        return best
    }

    // endregion

    /**
     * The row of a day's [passes], settled at [time]: their sales in, the fares
     * of the rides they covered out. `null` when the company is not managed,
     * sells none, or none sold.
     */
    fun settle(managed: Boolean, price: Money?, passes: DayPassDay, time: GameTime): SettlementLedgerRow? {
        if (!managed || price == null) return null
        val covered = passes.journeyFares + passes.rideFares
        if (passes.sales <= Money.ZERO && covered <= Money.ZERO) return null
        return SettlementLedgerRow(
            kind = SettlementLedgerKind.DAILY_DAY_PASS,
            time = time,
            amount = passes.sales - covered,
            breakdown = listOf(
                SettlementLedgerLine(SettlementLedgerItem.DAY_PASS_SALES, passes.sales),
                SettlementLedgerLine(SettlementLedgerItem.DAY_PASS_FARES, Money.ZERO - covered),
            ),
        )
    }

    /** [cents] rounded half up to whole dollars, in cents (iOS `GameWorld.wholeDollars`); express cargo rounds so too. */
    fun wholeDollars(cents: Long): Money =
        Money(Math.multiplyExact(GameTime.floorDivide(Math.addExact(cents, 50L), 100L), 100L))
}
