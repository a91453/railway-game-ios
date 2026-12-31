package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2134 (iOS decision 1800): a world's money rule modifiers, a 1:1
 * port of GameCore's `Economy/WorldRuleModifiers.swift`.
 *
 * Pure values, whole numbers only. GameCore stays the one authority for a
 * world's rules: nothing here changes a world, and nothing in the app reads it
 * yet. Change iOS first: the tests read the Swift source.
 */

/**
 * How a world's rules differ from the standard ones. Every value is kept
 * within its range, whatever it is made with (in Swift, whatever it is set to;
 * here a change is a [copy], which goes through the same clamps).
 *
 * The figures are `Long` because Swift's `Int` is 64 bits wide.
 */
internal class WorldRuleModifiers(
    /**
     * Nothing is charged: building, buying, demolishing, running, upkeep and
     * new taxes cost nothing. What is owed already is still paid.
     */
    val noCosts: Boolean = false,
    /** Trains are never retired for their age. No rule of the game reads it yet. */
    val noVehicleRetirement: Boolean = false,
    revenueMultiplierPermille: Long = 1_000L,
    constructionCostMultiplierPermille: Long = 1_000L,
    maintenanceCostMultiplierPermille: Long = 1_000L,
    misbuildRefundWindowSeconds: Long = 0L,
    misbuildRefundPermille: Long = 750L,
) : MultiRegionEncodable {
    /** What customers pay, in thousandths: fares of every kind, freight, rents and shops. */
    val revenueMultiplierPermille: Long = revenueMultiplierPermille.coerceIn(REVENUE_RANGE)

    /** What building and buying cost, in thousandths. */
    val constructionCostMultiplierPermille: Long = constructionCostMultiplierPermille.coerceIn(COST_RANGE)

    /** What upkeep costs, in thousandths. */
    val maintenanceCostMultiplierPermille: Long = maintenanceCostMultiplierPermille.coerceIn(COST_RANGE)

    /**
     * How many game seconds after it was paid for a track edge, a station or a
     * company building may still be demolished for a part of its price; 0, never.
     */
    val misbuildRefundWindowSeconds: Long = misbuildRefundWindowSeconds.coerceIn(REFUND_WINDOW_RANGE)

    /** The part of the price given back then, in thousandths. */
    val misbuildRefundPermille: Long = misbuildRefundPermille.coerceIn(REFUND_RANGE)

    /** These rules with some values changed, each brought into its range. */
    fun copy(
        noCosts: Boolean = this.noCosts,
        noVehicleRetirement: Boolean = this.noVehicleRetirement,
        revenueMultiplierPermille: Long = this.revenueMultiplierPermille,
        constructionCostMultiplierPermille: Long = this.constructionCostMultiplierPermille,
        maintenanceCostMultiplierPermille: Long = this.maintenanceCostMultiplierPermille,
        misbuildRefundWindowSeconds: Long = this.misbuildRefundWindowSeconds,
        misbuildRefundPermille: Long = this.misbuildRefundPermille,
    ): WorldRuleModifiers = WorldRuleModifiers(
        noCosts = noCosts,
        noVehicleRetirement = noVehicleRetirement,
        revenueMultiplierPermille = revenueMultiplierPermille,
        constructionCostMultiplierPermille = constructionCostMultiplierPermille,
        maintenanceCostMultiplierPermille = maintenanceCostMultiplierPermille,
        misbuildRefundWindowSeconds = misbuildRefundWindowSeconds,
        misbuildRefundPermille = misbuildRefundPermille,
    )

    // region Amounts

    /** What [amount] for building or buying something comes to. */
    fun constructionCost(amount: Money): Money =
        if (noCosts) Money.ZERO else scaled(amount, constructionCostMultiplierPermille)

    /** What [amount] of upkeep comes to. */
    fun maintenanceCost(amount: Money): Money =
        if (noCosts) Money.ZERO else scaled(amount, maintenanceCostMultiplierPermille)

    /** What [amount] of any other charge (running, energy, staff, fees, taxes) comes to: itself, or nothing with [noCosts]. */
    fun otherCost(amount: Money): Money = if (noCosts) Money.ZERO else amount

    /** What [amount] taken from customers comes to. */
    fun revenue(amount: Money): Money = scaled(amount, revenueMultiplierPermille)

    /**
     * What demolishing something [paid] for within the window gives back:
     * `paid × misbuildRefundPermille ÷ 1000`, rounded down.
     */
    fun misbuildRefund(paid: Money): Money {
        if (paid <= Money.ZERO) return Money.ZERO
        return share(paid, numerator = misbuildRefundPermille, denominator = 1_000L)
    }

    /** What the world charges for [costs] (iOS `GameWorld.chargedCosts`). */
    fun chargedCosts(costs: WorldRuleConstructionCosts): WorldRuleConstructionCosts = WorldRuleConstructionCosts(
        track = constructionCost(costs.track),
        station = constructionCost(costs.station),
        train = constructionCost(costs.train),
        car = constructionCost(costs.car),
    )

    // endregion

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "noCosts" to JsonValue.Bool(noCosts),
        "noVehicleRetirement" to JsonValue.Bool(noVehicleRetirement),
        "revenueMultiplierPermille" to MultiRegionJson.number(revenueMultiplierPermille),
        "constructionCostMultiplierPermille" to MultiRegionJson.number(constructionCostMultiplierPermille),
        "maintenanceCostMultiplierPermille" to MultiRegionJson.number(maintenanceCostMultiplierPermille),
        "misbuildRefundWindowSeconds" to MultiRegionJson.number(misbuildRefundWindowSeconds),
        "misbuildRefundPermille" to MultiRegionJson.number(misbuildRefundPermille),
    )

    private val values: List<Any>
        get() = listOf(
            noCosts, noVehicleRetirement, revenueMultiplierPermille, constructionCostMultiplierPermille,
            maintenanceCostMultiplierPermille, misbuildRefundWindowSeconds, misbuildRefundPermille,
        )

    override fun equals(other: Any?): Boolean = other is WorldRuleModifiers && values == other.values

    override fun hashCode(): Int = values.hashCode()

    override fun toString(): String = "WorldRuleModifiers${MultiRegionJson.encode(this)}"

    companion object {
        val REVENUE_RANGE: LongRange = 250L..3_000L
        val COST_RANGE: LongRange = 0L..3_000L

        /** At most a game day, so the payments remembered stay few. */
        val REFUND_WINDOW_RANGE: LongRange = 0L..86_400L
        val REFUND_RANGE: LongRange = 0L..1_000L

        /** The rules as they are without modifiers: every world's until set. */
        val STANDARD = WorldRuleModifiers()

        /** Build freely: nothing costs anything. */
        val SANDBOX = WorldRuleModifiers(noCosts = true, noVehicleRetirement = true, misbuildRefundWindowSeconds = 60L)

        /** The standard rules, with three quarters back for what is taken down within a game minute. */
        val FORGIVING_BUILDER = WorldRuleModifiers(misbuildRefundWindowSeconds = 60L, misbuildRefundPermille = 750L)

        /**
         * `amount × permille ÷ 1000`, rounded half up, stopping at the most a
         * [Money] holds; [amount] itself at 1000 and for nothing or less.
         */
        fun scaled(amount: Money, permille: Long): Money {
            if (permille == 1_000L || amount <= Money.ZERO) return amount
            // The whole and the rest apart: the rest's product is below 2^22.
            val rest = (amount.amount % 1_000L * permille + 500L) / 1_000L
            return try {
                Money(Math.addExact(Math.multiplyExact(amount.amount / 1_000L, permille), rest))
            } catch (_: ArithmeticException) {
                Money(Long.MAX_VALUE)
            }
        }

        /**
         * `amount × numerator ÷ denominator`, rounded down, exactly: for
         * `0 <= numerator <= denominator` and a non-negative amount (iOS
         * `AssetRecord.share(of:numerator:denominator:)`, whose product is 128
         * bits wide). Throws where Swift traps.
         */
        fun share(amount: Money, numerator: Long, denominator: Long): Money = Money(
            BigInteger.valueOf(amount.amount)
                .multiply(BigInteger.valueOf(numerator))
                .divide(BigInteger.valueOf(denominator))
                .longValueExact(),
        )

        /**
         * Reads each value on its own: one missing or of another type is the
         * standard one, and one out of range is brought into it. Anything but
         * an object is refused.
         */
        fun fromJson(json: JsonValue): WorldRuleModifiers {
            val members = MultiRegionJsonObject(json)
            fun flag(key: String, standard: Boolean): Boolean = (members.optional(key) as? JsonValue.Bool)?.value ?: standard
            fun number(key: String, standard: Long): Long = (members.optional(key) as? JsonValue.Number)?.value ?: standard
            return WorldRuleModifiers(
                noCosts = flag("noCosts", STANDARD.noCosts),
                noVehicleRetirement = flag("noVehicleRetirement", STANDARD.noVehicleRetirement),
                revenueMultiplierPermille = number("revenueMultiplierPermille", STANDARD.revenueMultiplierPermille),
                constructionCostMultiplierPermille =
                number("constructionCostMultiplierPermille", STANDARD.constructionCostMultiplierPermille),
                maintenanceCostMultiplierPermille =
                number("maintenanceCostMultiplierPermille", STANDARD.maintenanceCostMultiplierPermille),
                misbuildRefundWindowSeconds = number("misbuildRefundWindowSeconds", STANDARD.misbuildRefundWindowSeconds),
                misbuildRefundPermille = number("misbuildRefundPermille", STANDARD.misbuildRefundPermille),
            )
        }
    }
}

/** What building and buying cost (iOS `ConstructionCosts`): the four prices the modifiers scale together. */
internal data class WorldRuleConstructionCosts(
    val track: Money,
    val station: Money,
    val train: Money,
    val car: Money = Money.ZERO,
)
