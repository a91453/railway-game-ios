package io.github.a91453.railwaygame

/*
 * Decision 2140 (iOS decisions 734, 736 and 1107): the annual taxes, a 1:1
 * port of GameCore's `Economy/AnnualTaxes.swift`. As a year closes, its profit
 * is charged the income tax and what the company holds the house and the land
 * tax; they are owed until the last midnight of the next year's fifth month
 * (the land tax: the eleventh). The stations pay an upkeep each day by the
 * length of their platforms.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as a
 * new [AnnualTaxesState] and the rows to book. GameCore stays the one authority
 * for a company's taxes, and nothing in the app reads this yet. Amounts are
 * [Money] in cents; a sum past a `Long` throws where it traps in Swift. Change
 * iOS first: the tests read the Swift source.
 */

// region Ledger rows (also the day passes', DayPassEngine.kt)

/** The kinds of ledger row decision 2140's rules write (iOS `LedgerEntry.Kind`, those cases only). */
internal enum class SettlementLedgerKind(override val rawValue: String) : MultiRegionRawValue {
    ANNUAL_INCOME_TAX("annualIncomeTax"),
    ANNUAL_HOUSE_TAX("annualHouseTax"),
    ANNUAL_LAND_TAX("annualLandTax"),
    DAILY_STATION_UPKEEP("dailyStationUpkeep"),
    DAILY_DAY_PASS("dailyDayPass"),
}

/** The items of their breakdowns (iOS `LedgerItem`, those cases only). */
internal enum class SettlementLedgerItem(override val rawValue: String) : MultiRegionRawValue {
    INCOME_TAX("incomeTax"),
    HOUSE_TAX("houseTax"),

    /** The land tax's. */
    PROPERTY_TAX("propertyTax"),
    STATION_UPKEEP("stationUpkeep"),
    DAY_PASS_SALES("dayPassSales"),
    DAY_PASS_FARES("dayPassFares"),
}

/** One line of a row's breakdown (iOS `LedgerLine`): above 0 for money in, below for money out. */
internal data class SettlementLedgerLine(val item: SettlementLedgerItem, val amount: Money) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj("item" to item.toJson(), "amount" to amount.toJson())
}

/** A row for the company's books (iOS `LedgerEntry`, without the crowding only hourly rows have). */
internal data class SettlementLedgerRow(
    val kind: SettlementLedgerKind,
    /** The last minute of the day settled. */
    val time: GameTime,
    /** What the row moves the balance by, which may take it below zero. */
    val amount: Money,
    val breakdown: List<SettlementLedgerLine>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to kind.toJson(),
        "time" to MultiRegionJson.number(time.seconds),
        "amount" to amount.toJson(),
        "breakdown" to MultiRegionJson.array(breakdown),
    )
}

// endregion

/** The part of a world the annual taxes read and move. */
internal data class AnnualTaxesState(
    /** Whether the income tax is settled once a year (iOS `GameWorld.annualTaxes`). */
    val annualTaxes: Boolean = false,
    /** The taxes charged and not yet paid (iOS `CompanyAccounts`). */
    val incomeTaxPayable: Money = Money.ZERO,
    val houseTaxPayable: Money = Money.ZERO,
    val landTaxPayable: Money = Money.ZERO,
) {
    /** The members a save's world has for these: `annualTaxes` only when on. */
    fun worldMembers(): JsonValue.Object =
        MultiRegionJson.obj("annualTaxes" to JsonValue.Bool(true).takeIf { annualTaxes })

    /** The members a save's accounts have for these: a tax only when some is owed. */
    fun accountsMembers(): JsonValue.Object = MultiRegionJson.obj(
        "incomeTaxPayable" to owedJson(incomeTaxPayable),
        "houseTaxPayable" to owedJson(houseTaxPayable),
        "landTaxPayable" to owedJson(landTaxPayable),
    )

    private fun owedJson(tax: Money): JsonValue? = if (tax == Money.ZERO) null else tax.toJson()

    companion object {
        /**
         * Reads a save's world. One without `annualTaxes` (before save version
         * 99) pays each day's tax, and accounts without a tax owe none of it
         * (the house and land taxes: before version 100). Whether what is owed
         * is within bounds is [AnnualTaxesEngine.problem]'s to say.
         */
        fun fromJson(world: JsonValue): AnnualTaxesState {
            val members = MultiRegionJsonObject(world)
            // As in Swift, accounts of `null` are refused, not taken for missing ones.
            val accounts = if ("accounts" in members.keys) MultiRegionJsonObject(members.value("accounts")) else null
            fun owed(key: String): Money = accounts?.optional(key)?.let(Money::fromJson) ?: Money.ZERO
            return AnnualTaxesState(
                annualTaxes = members.optional("annualTaxes") != null && members.bool("annualTaxes"),
                incomeTaxPayable = owed("incomeTaxPayable"),
                houseTaxPayable = owed("houseTaxPayable"),
                landTaxPayable = owed("landTaxPayable"),
            )
        }
    }
}

/** What the house and land taxes are on: what the company holds now. */
internal data class AnnualTaxesHoldings(
    /** The stations' book value. */
    val stations: Money = Money.ZERO,
    /** The company's buildings' book value, the land under them included. */
    val buildings: Money = Money.ZERO,
    /** The book value of the map's tiles bought. */
    val land: Money = Money.ZERO,
    /** What the land under each of the company's buildings cost. */
    val buildingLandCosts: List<Money> = emptyList(),
)

/** The house and land taxes a year is charged. */
internal data class AnnualPropertyTaxes(val house: Money, val land: Money)

/** The taxes after a midnight, and the rows it wrote, in order. */
internal data class AnnualTaxesPayment(val state: AnnualTaxesState, val rows: List<SettlementLedgerRow>)

/** The rules of the annual taxes. */
internal object AnnualTaxesEngine {
    /** The share of a year's profit before tax paid as income tax, in per cent. */
    const val ANNUAL_INCOME_TAX_PERCENT: Long = 20L

    /** A year's profit before tax up to this is not taxed: NT$120,000. */
    val ANNUAL_INCOME_TAX_THRESHOLD = Money(12_000_000L)

    /** The tax is never more than this share of what is above the threshold, in per cent. */
    const val ANNUAL_INCOME_TAX_CAP_PERCENT: Long = 50L

    /** The month whose last midnight pays the income and house taxes the year before was charged. */
    const val INCOME_TAX_DUE_MONTH: Int = 5

    /** The house tax, in per cent of the houses' book value. */
    const val HOUSE_TAX_PERCENT: Long = 3L

    /** The land tax, in per cent of what the land cost. */
    const val LAND_TAX_PERCENT: Long = 1L

    /** The month whose last midnight pays the land tax the year before was charged. */
    const val LAND_TAX_DUE_MONTH: Int = 11

    /** A station's upkeep a day for each metre of its platforms: NT$3. */
    val PLATFORM_UPKEEP_PER_METRE = Money(300L)

    /** World units in a metre (iOS `WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE: Long = 64L

    /** The most a save may owe of a tax (iOS `GameWorld.maximumAccrued`): 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** The day whose midnight pays the income tax (and the house tax) in game year [year]. */
    fun incomeTaxDueDay(year: Long): Long = lastDay(INCOME_TAX_DUE_MONTH, year)

    /** The day whose midnight pays the land tax in game year [year]. */
    fun landTaxDueDay(year: Long): Long = lastDay(LAND_TAX_DUE_MONTH, year)

    private fun lastDay(month: Int, year: Long): Long =
        GameHolidayCalendar.day(year, month, GameHolidayCalendar.daysInMonth(month, year))

    /** Turns the annual taxes on or off. Tax already owed stays owed and is paid when due. */
    fun setAnnualTaxes(state: AnnualTaxesState, enabled: Boolean): AnnualTaxesState = state.copy(annualTaxes = enabled)

    // region The rates

    /**
     * The income tax on a year's [profit] before tax: nothing up to the
     * threshold; above it 20 % of the whole, but at most half of what is above
     * the threshold; whole dollars, rounded down.
     */
    fun annualIncomeTax(profit: Money): Money {
        if (profit <= ANNUAL_INCOME_TAX_THRESHOLD) return Money.ZERO
        val dollars = profit.amount / 100L
        val above = dollars - ANNUAL_INCOME_TAX_THRESHOLD.amount / 100L
        val full = Math.multiplyExact(dollars, ANNUAL_INCOME_TAX_PERCENT) / 100L
        val capped = Math.multiplyExact(above, ANNUAL_INCOME_TAX_CAP_PERCENT) / 100L
        return Money(Math.multiplyExact(minOf(full, capped), 100L))
    }

    /** The house tax on houses worth [base], in whole dollars rounded down; nothing on nothing or less. */
    fun annualHouseTax(base: Money): Money = percent(HOUSE_TAX_PERCENT, base)

    /** The land tax on land that cost [base], in whole dollars rounded down; nothing on nothing or less. */
    fun annualLandTax(base: Money): Money = percent(LAND_TAX_PERCENT, base)

    /** The cents are dropped before the share is taken, as in Swift. */
    private fun percent(percent: Long, base: Money): Money {
        if (base <= Money.ZERO) return Money.ZERO
        return Money(Math.multiplyExact(base.amount / 100L, percent) / 100L * 100L)
    }

    // endregion

    // region What they are on

    /** What the house tax is on: the stations and the buildings, less what the land under the buildings cost. */
    fun houseTaxBase(holdings: AnnualTaxesHoldings): Money =
        holdings.stations + maxOf(Money.ZERO, holdings.buildings - landUnderBuildings(holdings))

    /** What the land tax is on: what the land under the buildings cost and the tiles bought. */
    fun landTaxBase(holdings: AnnualTaxesHoldings): Money = landUnderBuildings(holdings) + holdings.land

    private fun landUnderBuildings(holdings: AnnualTaxesHoldings): Money =
        holdings.buildingLandCosts.fold(Money.ZERO) { sum, cost -> sum + cost }

    /**
     * The stations' upkeep a day for platforms of [platformLengths] world
     * units: the lengths are added up, then rounded up to a whole dollar once;
     * nothing without the annual taxes.
     */
    fun dailyStationUpkeep(state: AnnualTaxesState, platformLengths: List<Long>, modifiers: WorldRuleModifiers): Money {
        if (!state.annualTaxes) return Money.ZERO
        val length = platformLengths.fold(0L, Math::addExact)
        val perMetre = PLATFORM_UPKEEP_PER_METRE.amount / 100L
        val dollars = (Math.addExact(Math.multiplyExact(length, perMetre), UNITS_PER_METRE) - 1L) / UNITS_PER_METRE
        return modifiers.maintenanceCost(Money(Math.multiplyExact(dollars, 100L)))
    }

    /** The house and land taxes this year would be charged if it closed now: zero without the annual taxes. */
    fun estimatedPropertyTaxes(
        state: AnnualTaxesState,
        holdings: AnnualTaxesHoldings,
        modifiers: WorldRuleModifiers,
    ): AnnualPropertyTaxes {
        if (!state.annualTaxes) return AnnualPropertyTaxes(Money.ZERO, Money.ZERO)
        return AnnualPropertyTaxes(
            house = modifiers.otherCost(annualHouseTax(houseTaxBase(holdings))),
            land = modifiers.otherCost(annualLandTax(landTaxBase(holdings))),
        )
    }

    /** The income tax this year would be charged if it closed now, at [profitBeforeTax] so far: zero without the annual taxes. */
    fun estimatedIncomeTax(state: AnnualTaxesState, profitBeforeTax: Money, modifiers: WorldRuleModifiers): Money =
        if (state.annualTaxes) modifiers.otherCost(annualIncomeTax(profitBeforeTax)) else Money.ZERO

    // endregion

    // region Settlement

    /**
     * Pays the taxes owed that fall due as day [day], which just ended at
     * [time], closes: the income tax, then the house tax, on
     * [incomeTaxDueDay]; the land tax on [landTaxDueDay]. What is owed is paid
     * with the annual taxes off too, and whatever the world's modifiers are.
     */
    fun payTaxesDue(state: AnnualTaxesState, day: Long, time: GameTime): AnnualTaxesPayment {
        val year = GameHolidayCalendar.yearOfDay(day)
        var left = state
        val rows = mutableListOf<SettlementLedgerRow>()
        if (day == incomeTaxDueDay(year)) {
            if (state.incomeTaxPayable > Money.ZERO) {
                left = left.copy(incomeTaxPayable = Money.ZERO)
                rows += charge(
                    SettlementLedgerKind.ANNUAL_INCOME_TAX, SettlementLedgerItem.INCOME_TAX, state.incomeTaxPayable, time,
                )
            }
            if (state.houseTaxPayable > Money.ZERO) {
                left = left.copy(houseTaxPayable = Money.ZERO)
                rows += charge(SettlementLedgerKind.ANNUAL_HOUSE_TAX, SettlementLedgerItem.HOUSE_TAX, state.houseTaxPayable, time)
            }
        }
        if (day == landTaxDueDay(year) && state.landTaxPayable > Money.ZERO) {
            left = left.copy(landTaxPayable = Money.ZERO)
            rows += charge(SettlementLedgerKind.ANNUAL_LAND_TAX, SettlementLedgerItem.PROPERTY_TAX, state.landTaxPayable, time)
        }
        return AnnualTaxesPayment(left, rows)
    }

    /** The row of a day's upkeep of the platforms, or `null` when there is none to pay. */
    fun settleStationUpkeep(
        state: AnnualTaxesState,
        platformLengths: List<Long>,
        modifiers: WorldRuleModifiers,
        time: GameTime,
    ): SettlementLedgerRow? {
        val upkeep = dailyStationUpkeep(state, platformLengths, modifiers)
        if (upkeep <= Money.ZERO) return null
        return charge(SettlementLedgerKind.DAILY_STATION_UPKEEP, SettlementLedgerItem.STATION_UPKEEP, upkeep, time)
    }

    private fun charge(kind: SettlementLedgerKind, item: SettlementLedgerItem, cost: Money, time: GameTime): SettlementLedgerRow {
        val amount = Money.ZERO - cost
        return SettlementLedgerRow(kind, time, amount, listOf(SettlementLedgerLine(item, amount)))
    }

    // endregion

    /** Why a save's taxes owed break a rule, or `null` (iOS `GameWorld.accountsProblem`). */
    fun problem(state: AnnualTaxesState): String? {
        val owed = listOf(state.incomeTaxPayable, state.houseTaxPayable, state.landTaxPayable)
        return if (owed.all { it.amount in 0L..MAXIMUM_ACCRUED }) null else "The taxes owed are out of range."
    }
}
