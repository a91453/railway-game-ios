package io.github.a91453.railwaygame

/*
 * Decision 2143 (iOS decisions 46, 200 and 499): the player's finances and
 * the prices of what can be built or bought. A 1:1 port of GameCore's
 * `Economy/GameEconomy.swift`.
 *
 * Prices are never negative: spending a negative amount is a programming
 * error, and reading one is refused. With unlimited funds nothing is charged,
 * so nothing is refused for want of money, and the balance stays as it was.
 *
 * The four prices are decision 2134's [WorldRuleConstructionCosts] (iOS
 * `ConstructionCosts`), not declared again; what iOS adds to them, the
 * standard prices, the pricing length and their JSON, is
 * [GameEconConstructionCosts]. Pure values: GameCore stays the one authority
 * of a game's money, and nothing in the app reads this yet. Where Swift
 * traps, this throws ([ArithmeticException] for overflow,
 * [IllegalArgumentException] for a negative amount). Change iOS first: the
 * tests read the Swift source.
 */

/** What iOS's `ConstructionCosts` adds to the four prices of [WorldRuleConstructionCosts]. */
internal object GameEconConstructionCosts {
    /**
     * The length of track [WorldRuleConstructionCosts.track] is the price of,
     * each part of one counting whole: 1024 units, 16 m.
     */
    const val TRACK_PRICING_LENGTH = 1_024L

    /** GameCore's prices for its own new worlds and tests, in New Taiwan dollars (cents). */
    val STANDARD = WorldRuleConstructionCosts(track = Money(3_000L), station = Money(150_000L), train = Money(600_000L))

    /** As iOS's `encode(to:)`: `"car"` only when cars cost something, so a world whose cars are free saves as before. */
    fun toJson(costs: WorldRuleConstructionCosts): JsonValue = MultiRegionJson.obj(
        "track" to costs.track.toJson(),
        "station" to costs.station.toJson(),
        "train" to costs.train.toJson(),
        "car" to costs.car.takeIf { it != Money.ZERO }?.toJson(),
    )

    /**
     * As iOS's `init(from:)`: a negative price is refused, for a save holding
     * one would load and then trap at the next purchase. Without `"car"`,
     * cars cost nothing; a `"car"` that is there must be a price.
     */
    fun fromJson(json: JsonValue): WorldRuleConstructionCosts = MultiRegionJsonObject(json).let {
        fun price(key: String): Money {
            val price = Money.fromJson(it.value(key))
            if (price < Money.ZERO) throw MultiRegionDecodingException("Construction costs must not be negative.")
            return price
        }
        val car = if ("car" in it.keys) price("car") else Money.ZERO
        WorldRuleConstructionCosts(track = price("track"), station = price("station"), train = price("train"), car = car)
    }
}

/** What spending came to: the new finances, or why nothing changed (GameCore's `GameError`). */
internal sealed interface GameEconSpendOutcome {
    data class Done(val economy: GameEconomy) : GameEconSpendOutcome

    /** The balance is lower than what was asked (`insufficientFunds(required:available:)`). */
    data class InsufficientFunds(val required: Money, val available: Money) : GameEconSpendOutcome
}

/** The player's finances. */
internal data class GameEconomy(
    val balance: Money,
    val costs: WorldRuleConstructionCosts = GameEconConstructionCosts.STANDARD,
    /**
     * Unlimited funds (iOS decision 200): nothing is charged and the balance
     * stays as it was; the accounts still record what was earned and spent.
     * Off in every world before it.
     */
    val unlimitedFunds: Boolean = false,
) : MultiRegionEncodable {
    /** Whether the balance covers [amount]. Nothing can always be paid, in the red too; with [unlimitedFunds] anything can. */
    fun canAfford(amount: Money): Boolean = unlimitedFunds || amount <= Money.ZERO || amount <= balance

    /** Takes [amount] off the balance; with [unlimitedFunds] it is not taken. */
    fun spend(amount: Money): GameEconSpendOutcome {
        require(amount >= Money.ZERO) { "spend(_:) requires a non-negative amount" }
        if (!canAfford(amount)) return GameEconSpendOutcome.InsufficientFunds(required = amount, available = balance)
        if (unlimitedFunds) return GameEconSpendOutcome.Done(this)
        return GameEconSpendOutcome.Done(copy(balance = balance - amount))
    }

    /** Adds [amount]; with [unlimitedFunds] the balance stays as it was. */
    fun earn(amount: Money): GameEconomy {
        require(amount >= Money.ZERO) { "earn(_:) requires a non-negative amount" }
        if (unlimitedFunds) return this
        return copy(balance = balance + amount)
    }

    /** With the balance a pricing copy of the world has ([PRICING_BALANCE]). */
    fun fundedForPricing(): GameEconomy = copy(balance = PRICING_BALANCE)

    /**
     * Moves the balance by a settlement's [amount], either way; it may go
     * below zero. With [unlimitedFunds] the balance stays as it was.
     */
    fun settled(amount: Money): GameEconomy {
        if (unlimitedFunds) return this
        return copy(balance = balance + amount)
    }

    /** As iOS's `encode(to:)`: `"unlimitedFunds"` only when it is on, so every other world saves as before. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "balance" to balance.toJson(),
        "costs" to GameEconConstructionCosts.toJson(costs),
        "unlimitedFunds" to JsonValue.Bool(true).takeIf { unlimitedFunds },
    )

    companion object {
        /** What a pricing copy of the world holds (`GameWorld.pricingBalance`): more than anything costs. */
        val PRICING_BALANCE = Money(1L shl 60)

        /** As iOS's `init(from:)`: a save without `"unlimitedFunds"` pays for what it builds. */
        fun fromJson(json: JsonValue): GameEconomy = MultiRegionJsonObject(json).let {
            GameEconomy(
                balance = Money.fromJson(it.value("balance")),
                costs = GameEconConstructionCosts.fromJson(it.value("costs")),
                unlimitedFunds = it.optional("unlimitedFunds") != null && it.bool("unlimitedFunds"),
            )
        }
    }
}
