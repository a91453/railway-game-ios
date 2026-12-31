package io.github.a91453.railwaygame

/*
 * Decision 2200 (iOS decisions 180, 225, 499 and 1800): what a train costs by
 * its type and cars, to buy, to run, to refit and to sell. A 1:1 port of
 * GameCore's `Railway/RollingStock.swift`.
 *
 * Pure values, whole cents only: what Swift reads of a `GameWorld` is a
 * [RollingStockEngine.World] here, and a change of it a new one. GameCore stays
 * the one authority for a running game, and nothing in the app reads this yet.
 * Where Swift traps on overflow this throws an [ArithmeticException]. Change
 * iOS first: the tests lock the Swift source.
 *
 * Not declared again: a type's prices are [TrainTypeCatalog]'s
 * [RollingStockPricing], the books' records [AssetRecord], the money rules
 * [WorldRuleModifiers].
 */

/** The rules of `RollingStock.swift`. */
internal object RollingStockEngine {
    /** The standard car, for a train without a type: A's prices and weight. */
    val STANDARD: RollingStockPricing =
        RollingStockPricing.fromDollars(firstDollars = 450_000L, carDollars = 120_000L, operatingPermille = 1_000L)

    /** A train sold brings back this share of what is left of its cost on the books. */
    const val SALE_PERCENT: Long = 70L

    /** The maintenance in [STANDARD_DAILY_DOLLARS]: 24 an hour. */
    const val STANDARD_DAILY_MAINTENANCE: Long = 24L * 24L

    /** A standard train's fixed cost a day, in New Taiwan dollars: staff 1,440, energy 1,080 and maintenance. */
    const val STANDARD_DAILY_DOLLARS: Long = 1_440L + 1_080L + STANDARD_DAILY_MAINTENANCE

    // region Functions of a type and a car count

    /** The prices of [type], or the standard car's for a train without one. */
    fun pricing(type: TrainType?): RollingStockPricing = type?.pricing ?: STANDARD

    /** A new train of [type] with [cars] cars, at the type's prices. */
    fun price(type: TrainType?, cars: Long): Money {
        val pricing = pricing(type)
        return withCars(pricing.firstCar, pricing.eachCar, cars)
    }

    /**
     * What changing a train to a type whose whole train costs [price] costs
     * when the old one is worth [tradeIn] on the sale rule: the same as selling
     * the old and buying the new, at least nothing.
     */
    fun refitFee(price: Money, tradeIn: Money): Money = maxOf(Money.ZERO, price - tradeIn)

    /** What selling a train brings in: [SALE_PERCENT] of [bookValue], rounded down. */
    fun salePrice(bookValue: Money): Money =
        Money(Math.multiplyExact(maxOf(0L, bookValue.amount), SALE_PERCENT) / 100L)

    /** How many standard trains' running costs a train of [cars] cars of [type] weighs, in thousandths. */
    fun weight(type: TrainType?, cars: Long): Long =
        Math.multiplyExact(pricing(type).operatingPermille, maxOf(1L, cars))

    private fun withCars(first: Money, each: Money, cars: Long): Money =
        first + Money(Math.multiplyExact(each.amount, maxOf(0L, Math.subtractExact(cars, 1L))))

    // endregion

    // region In a world

    /** A train as these rules see it (`Train`). */
    data class Train(
        val id: Long,
        /** `null` for a train without a type. */
        val type: TrainType? = null,
        val cars: Long = 1L,
        /** Whether it stands or runs on the track (`position != nil`). */
        val isOnTrack: Boolean = false,
        /** Whether it is running a service (`execution != nil`). */
        val isInService: Boolean = false,
    )

    /** The part of a `GameWorld` these rules read. */
    data class World(
        /** Whether trains are priced and weighed by type and cars, and sold back. */
        val rollingStockEconomics: Boolean = false,
        val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        /** The one price of a train without [rollingStockEconomics] (`economy.costs.train`), and of each car more. */
        val trainCost: Money = Money.ZERO,
        val carCost: Money = Money.ZERO,
        val trains: List<Train> = emptyList(),
        /** The trains assigned to a line, to its own service or a pattern (`assignedLine(of:)`). */
        val trainsOnLines: Set<Long> = emptySet(),
        /** Whether the company is managed, so that it keeps books (`accounts.mode == .management`). */
        val isManaged: Boolean = true,
        val assets: List<AssetRecord> = emptyList(),
    ) {
        fun train(id: Long): Train? = trains.firstOrNull { it.id == id }
    }

    /**
     * What a train of [type] with [cars] cars on a line costs a day before it
     * runs: [STANDARD_DAILY_DOLLARS] by its weight, rounded to a dollar; one
     * standard train's without [World.rollingStockEconomics]. The maintenance
     * in it is at the world's modifiers.
     */
    fun dailyRunningCost(world: World, type: TrainType?, cars: Long): Money {
        val weight = if (world.rollingStockEconomics) weight(type, cars) else 1_000L
        fun dollars(standard: Long): Money =
            Money(Math.multiplyExact(Math.addExact(Math.multiplyExact(standard, weight), 500L) / 1_000L, 100L))
        val whole = dollars(STANDARD_DAILY_DOLLARS)
        val upkeep = dollars(STANDARD_DAILY_MAINTENANCE)
        return world.ruleModifiers.otherCost(whole - upkeep) + world.ruleModifiers.maintenanceCost(upkeep)
    }

    /** What buying a train of [type] with [cars] cars costs now, at the world's modifiers. */
    fun purchaseCost(world: World, type: TrainType?, cars: Long): Money = world.ruleModifiers.constructionCost(
        if (world.rollingStockEconomics) price(type, cars) else withCars(world.trainCost, world.carCost, cars),
    )

    /** [world] with rolling-stock economics on or off. It changes no train, only what is paid from now on. */
    fun setRollingStockEconomics(world: World, enabled: Boolean): World = world.copy(rollingStockEconomics = enabled)

    /** Whether train [id] can be sold now: off the track, on no line and running no service. */
    fun canSellTrain(world: World, id: Long): Boolean {
        val train = world.train(id) ?: return false
        return !train.isOnTrack && !train.isInService && id !in world.trainsOnLines
    }

    /**
     * What selling train [id] would bring in now: [SALE_PERCENT] of the books
     * of the train and of its cars, each rounded down; nothing for a train that
     * does not exist, and in free play.
     */
    fun trainSaleQuote(world: World, id: Long): Money {
        if (world.train(id) == null || !world.isManaged) return Money.ZERO
        return salePrice(bookValue(world, BuildingSaleAssetKind.TRAIN, id)) + salePrice(bookValue(world, BuildingSaleAssetKind.CARS, id))
    }

    /** What is left on the books of everything of [kind] that is [owner]'s. */
    fun bookValue(world: World, kind: BuildingSaleAssetKind, owner: Long): Money =
        world.assets.fold(Money.ZERO) { sum, asset -> if (asset.kind == kind && asset.owner == owner) sum + asset.bookValue else sum }

    /**
     * What changing train [id] to [type] would cost now: the new type's price
     * for the cars it has, less what selling it would bring, at least nothing.
     * Nothing without [World.rollingStockEconomics], for the type it already
     * is, and for a train that does not exist.
     */
    fun refitCost(world: World, id: Long, type: TrainType?): Money {
        val train = world.train(id)
        if (!world.rollingStockEconomics || train == null || train.type == type) return Money.ZERO
        return refitFee(purchaseCost(world, type, train.cars), trainSaleQuote(world, id))
    }

    // endregion
}
