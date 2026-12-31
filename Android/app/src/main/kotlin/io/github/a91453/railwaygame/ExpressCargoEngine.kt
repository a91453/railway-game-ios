package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2140 (iOS decision 1802): express cargo, a 1:1 port of GameCore's
 * `Freight/ExpressCargo.swift`, and the values of `Freight/Freight.swift` it
 * reads and writes. A yard that sends goods may send them as express: fewer
 * tons that pay three times as much when they arrive as soon as promised, less
 * the longer they take, and never less than goods. The time runs only on board,
 * from the end of the hour the cargo was loaded in.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as a new
 * [ExpressCargoFreight]. GameCore stays the one authority for freight, and
 * nothing in the app reads this yet. Stations and trains are named by their raw
 * IDs; distances are world units (1/64 m). A sum past a `Long` throws where it
 * traps in Swift. Change iOS first: the tests read the Swift source.
 */

/** What a yard sends (iOS `CargoKind`). Express is goods, not a kind of its own. */
internal enum class ExpressCargoKind(override val rawValue: String) : MultiRegionRawValue {
    GOODS("goods"),
    MATERIALS("materials"),
}

/** Cargo of one origin, kind and, for express, hour on a train (iOS `CargoGroup`). */
internal data class ExpressCargoGroup(
    /** The station it was loaded at. */
    val origin: Long,
    val kind: ExpressCargoKind = ExpressCargoKind.GOODS,
    /** The game hour express goods were loaded in; `null` for ordinary cargo. */
    val loadedHour: Long? = null,
    val tons: Long,
) : MultiRegionEncodable {
    /** Goods write no `kind`, and only express a `loadedHour`. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "origin" to MultiRegionJson.number(origin),
        "kind" to kind.takeIf { it != ExpressCargoKind.GOODS }?.toJson(),
        "loadedHour" to loadedHour?.let(MultiRegionJson::number),
        "tons" to MultiRegionJson.number(tons),
    )

    companion object {
        /** The hours whose seconds fit a `Long`, the end of the hour included. */
        private val HOURS = Long.MIN_VALUE / GameTime.SECONDS_PER_HOUR..Long.MAX_VALUE / GameTime.SECONDS_PER_HOUR - 1L

        fun fromJson(json: JsonValue): ExpressCargoGroup {
            val members = MultiRegionJsonObject(json)
            val kind = members.optional("kind")?.let { MultiRegionJson.asEnum<ExpressCargoKind>(it) } ?: ExpressCargoKind.GOODS
            val loadedHour = members.optional("loadedHour")?.let(MultiRegionJson::asLong)
            if (loadedHour != null && (kind != ExpressCargoKind.GOODS || loadedHour !in HOURS)) {
                throw MultiRegionDecodingException("Only goods are express, loaded in a game hour.")
            }
            return ExpressCargoGroup(members.long("origin"), kind, loadedHour, members.long("tons"))
        }
    }
}

/** A freight yard: what it holds and sends (iOS `StationFreight`). */
internal data class ExpressCargoYard(
    val station: Long,
    /** Tons waiting, 0 to [STOCK_LIMIT]. */
    val stock: Long = 0L,
    /** What is made but not yet a whole ton: 0 up to (not including) [ACCRUAL_UNIT]. */
    val accrual: Long = 0L,
    val product: ExpressCargoKind = ExpressCargoKind.GOODS,
    /** Whether it sends its goods as express; never with building materials. */
    val isExpress: Boolean = false,
) : MultiRegionEncodable {
    /** Only what differs from a new yard is written; express under the key `express`. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "stock" to MultiRegionJson.number(stock).takeIf { stock != 0L },
        "accrual" to MultiRegionJson.number(accrual).takeIf { accrual != 0L },
        "product" to product.takeIf { it != ExpressCargoKind.GOODS }?.toJson(),
        "express" to JsonValue.Bool(true).takeIf { isExpress },
    )

    companion object {
        /** The most tons a yard holds (iOS `Freight.stockLimit`). */
        const val STOCK_LIMIT: Long = 2_000L

        /** Thousandths of a ton over 24 hours (iOS `Freight.accrualUnit`). */
        const val ACCRUAL_UNIT: Long = 24_000L

        fun fromJson(json: JsonValue): ExpressCargoYard {
            val members = MultiRegionJsonObject(json)
            val yard = ExpressCargoYard(
                station = members.long("station"),
                stock = members.optional("stock")?.let(MultiRegionJson::asLong) ?: 0L,
                accrual = members.optional("accrual")?.let(MultiRegionJson::asLong) ?: 0L,
                product = members.optional("product")?.let { MultiRegionJson.asEnum<ExpressCargoKind>(it) } ?: ExpressCargoKind.GOODS,
                isExpress = members.optional("express") != null && members.bool("express"),
            )
            if (yard.isExpress && yard.product != ExpressCargoKind.GOODS) {
                throw MultiRegionDecodingException("Only a yard that sends goods sends them as express.")
            }
            if (yard.stock !in 0L..STOCK_LIMIT || yard.accrual !in 0L..<ACCRUAL_UNIT) {
                throw MultiRegionDecodingException("A freight facility holds 0 to $STOCK_LIMIT tons.")
            }
            return yard
        }
    }
}

/** The cargo on one train (iOS `TrainCargo`). */
internal data class ExpressCargoTrainLoad(val train: Long, val groups: List<ExpressCargoGroup>) : MultiRegionEncodable {
    val tons: Long get() = groups.fold(0L) { sum, group -> Math.addExact(sum, group.tons) }

    override fun toJson(): JsonValue =
        MultiRegionJson.obj("train" to MultiRegionJson.number(train), "groups" to MultiRegionJson.array(groups))

    companion object {
        fun fromJson(json: JsonValue): ExpressCargoTrainLoad {
            val members = MultiRegionJsonObject(json)
            return ExpressCargoTrainLoad(members.long("train"), members.list("groups", ExpressCargoGroup::fromJson))
        }
    }
}

/** The part of a world's freight express cargo reads and moves (iOS `FreightState`). It is not a whole save's. */
internal data class ExpressCargoFreight(
    /** By ascending station. */
    val facilities: List<ExpressCargoYard> = emptyList(),
    /** By ascending train; only trains with cargo. */
    val loads: List<ExpressCargoTrainLoad> = emptyList(),
    /** Tons lost in all. */
    val lost: Long = 0L,
)

/** What setting a yard to express, or back, did. */
internal sealed interface ExpressCargoChange {
    data class Set(val freight: ExpressCargoFreight) : ExpressCargoChange

    /** The world has no freight, or the deeper economy is off. */
    data object FreightNotEnabled : ExpressCargoChange

    data class NoFreightFacility(val station: Long) : ExpressCargoChange
}

/** The rules of express cargo. */
internal object ExpressCargoEngine {
    /** What a yard makes of express, in percent of what it makes of goods. */
    const val SUPPLY_PERCENT: Long = 40L

    /** How many times goods' price a ton pays for a kilometre when it is on time. */
    const val PRICE_FACTOR: Long = 3L

    /** The seconds promised for any distance, and the kilometres an hour promised beyond them. */
    const val PROMISED_BASE: Long = 1_800L
    const val PROMISED_SPEED: Long = 40L

    /** The thousandths of the full price paid at each twentieth of the time promised, from 0 to 3 times it. */
    val TIME_TABLE: List<Long> = listOf(
        1000, 1000, 1000, 1000, 1000, 1000, 1000, 999, 999, 999,
        998, 998, 997, 996, 995, 993, 990, 987, 982, 976,
        968, 958, 945, 927, 906, 879, 846, 807, 764, 717,
        667, 617, 570, 527, 488, 455, 428, 407, 389, 376,
        366, 358, 352, 347, 344, 341, 339, 338, 337, 336,
        336, 335, 335, 335, 334, 334, 334, 334, 334, 334,
        334,
    )

    /** The thousandths of the time promised between two rows. */
    const val TABLE_STEP: Long = 50L

    /** What a ton of goods pays for a kilometre, in cents (iOS `Freight.centsPerTonKilometre`). */
    const val CENTS_PER_TON_KILOMETRE: Long = 1_500L

    /** The most tons any total may hold (iOS `Freight.maximumTons`): 2^40. */
    const val MAXIMUM_TONS: Long = 1L shl 40

    private const val UNITS_PER_METRE: Long = AnnualTaxesEngine.UNITS_PER_METRE

    // region The price by time

    /** The seconds promised for [distance] world units. */
    fun promisedSeconds(distance: Long): Long = Math.addExact(
        PROMISED_BASE,
        Math.multiplyExact(distance, GameTime.SECONDS_PER_HOUR) / (PROMISED_SPEED * 1_000L * UNITS_PER_METRE),
    )

    /**
     * The thousandths of the full price paid after [ratio] thousandths of the
     * time promised, between the rows in proportion, rounded down.
     */
    fun timePermille(ratio: Long): Long {
        val within = maxOf(0L, ratio)
        val row = within / TABLE_STEP
        if (row + 1L >= TIME_TABLE.size) return TIME_TABLE.last()
        val part = within % TABLE_STEP
        return (TIME_TABLE[row.toInt()] * (TABLE_STEP - part) + TIME_TABLE[row.toInt() + 1] * part) / TABLE_STEP
    }

    /** The thousandths of the full price paid for [distance] world units in [seconds] on board. */
    fun timePermille(seconds: Long, distance: Long): Long {
        val promised = promisedSeconds(distance)
        // From three times the time promised on the price is the last row's.
        val counted = minOf(maxOf(0L, seconds), Math.multiplyExact(3L, promised))
        return timePermille(Math.multiplyExact(counted, 1_000L) / promised)
    }

    /**
     * What [tons] tons pay for [distance] world units in [seconds] on board, in
     * whole dollars, half up. The product with the rate is 128 bits wide in
     * Swift, so it is exact here too.
     */
    fun fare(tons: Long, distance: Long, seconds: Long): Money {
        val rate = CENTS_PER_TON_KILOMETRE * PRICE_FACTOR * timePermille(seconds, distance)
        val cents = BigInteger.valueOf(Math.multiplyExact(tons, distance))
            .multiply(BigInteger.valueOf(rate))
            .divide(BigInteger.valueOf(UNITS_PER_METRE * 1_000L * 1_000L))
            .longValueExact()
        return DayPassEngine.wholeDollars(cents)
    }

    /** The seconds cargo loaded in hour [loadedHour] has been on board at [now], from that hour's end. */
    fun secondsOnBoard(loadedHour: Long, now: GameTime): Long = maxOf(
        0L,
        Math.subtractExact(now.seconds, Math.multiplyExact(Math.addExact(loadedHour, 1L), GameTime.SECONDS_PER_HOUR)),
    )

    // endregion

    // region Yards and loads

    /** Whether a yard sends express or a train carries some. */
    fun hasExpress(freight: ExpressCargoFreight): Boolean =
        freight.facilities.any { it.isExpress } || freight.loads.any(::carriesExpress)

    private fun carriesExpress(load: ExpressCargoTrainLoad): Boolean = load.groups.any { it.loadedHour != null }

    /**
     * Every yard sends ordinary goods, and express on board is goods from now
     * on: a train's groups of one origin and kind become one, where the first
     * was. No ton is lost.
     */
    fun dropExpress(freight: ExpressCargoFreight): ExpressCargoFreight = freight.copy(
        facilities = freight.facilities.map { it.copy(isExpress = false) },
        loads = freight.loads.map { load ->
            if (!carriesExpress(load)) return@map load
            val merged = LinkedHashMap<Pair<Long, ExpressCargoKind>, Long>()
            for (group in load.groups) {
                val key = group.origin to group.kind
                merged[key] = Math.addExact(merged[key] ?: 0L, group.tons)
            }
            load.copy(groups = merged.map { (key, tons) -> ExpressCargoGroup(key.first, key.second, tons = tons) })
        },
    )

    /** Whether [station]'s yard sends express cargo; not without a yard or without freight (`null`). */
    fun sendsExpress(freight: ExpressCargoFreight?, station: Long): Boolean =
        freight?.facilities?.firstOrNull { it.station == station }?.isExpress ?: false

    /**
     * Sets whether [station]'s yard sends its goods as express. A yard that
     * starts to keeps [SUPPLY_PERCENT] of the tons waiting, rounded down, and
     * loses the rest, and sends goods from then on; one that stops sends what
     * waits as goods. One that is so already is left as it is. Refused, checked
     * in this order: no freight ([freight] is `null`) or no deeper economy,
     * then no yard there.
     */
    fun setFreightExpress(freight: ExpressCargoFreight?, economyDepth: Boolean, station: Long, enabled: Boolean): ExpressCargoChange {
        if (freight == null || !economyDepth) return ExpressCargoChange.FreightNotEnabled
        val index = freight.facilities.indexOfFirst { it.station == station }
        if (index < 0) return ExpressCargoChange.NoFreightFacility(station)
        val yard = freight.facilities[index]
        if (yard.isExpress == enabled) return ExpressCargoChange.Set(freight)
        val kept = if (enabled) Math.multiplyExact(yard.stock, SUPPLY_PERCENT) / 100L else yard.stock
        val changed = yard.copy(
            stock = kept,
            product = if (enabled) ExpressCargoKind.GOODS else yard.product,
            isExpress = enabled,
        )
        return ExpressCargoChange.Set(
            freight.copy(
                facilities = freight.facilities.toMutableList().also { it[index] = changed },
                // The total stops at the most a save holds, as in Swift, where only what is lost is counted.
                lost = if (enabled) minOf(Math.addExact(freight.lost, yard.stock - kept), MAXIMUM_TONS) else freight.lost,
            ),
        )
    }

    // endregion
}
