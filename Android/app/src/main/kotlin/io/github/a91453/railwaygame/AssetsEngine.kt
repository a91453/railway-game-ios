package io.github.a91453.railwaygame

/*
 * Decisions 2164 and 2172 (iOS decisions 36, 85, 94, 130, 160, 174, 222, 315, 506, 691,
 * 715, 734, 736 and 1107): the company's fixed assets, their depreciation, the
 * balance sheet and the closing of a year. A 1:1 port of GameCore's
 * `Economy/Assets.swift`: everything bought keeps what was paid for it,
 * written down straight-line over its life, and every calendar year closes
 * into a statement with the balance sheet at its end. Whole cents only.
 *
 * Pure values: what Swift reads and moves on a `GameWorld`, this takes as an
 * [AssetsWorld] and answers as a new one. GameCore stays the one authority for
 * a company's books, and nothing in the app reads this yet. Where Swift traps,
 * this throws. Change iOS first: the tests read the Swift source.
 *
 * Not declared again: the kinds of record ([BuildingSaleAssetKind]) and a
 * day's capital movements ([BuildingSaleCapitalDay]) are decision 2142's, the
 * exact share is [WorldRuleModifiers.share], the annual taxes are
 * [AnnualTaxesEngine]'s. `Accounts.swift` has no port of its own, so the year's
 * income statement a closing needs is here as [AssetsFinanceSummary], added up
 * from [AssetsDayAccount]s.
 */

/** What a fixed asset is, for the balance sheet (iOS `AssetClass`). */
internal enum class AssetClass(override val rawValue: String) : MultiRegionRawValue {
    /** Track and its structures. */
    TRACK("track"),
    STATIONS("stations"),

    /** Trains and the cars added to them. */
    ROLLING_STOCK("rollingStock"),

    /** The company's buildings, with the right to use the land under them. */
    BUILDINGS("buildings"),

    /** The tiles of the map bought. */
    LAND("land"),
    ;

    /**
     * The days an asset of the class is written down over, to nothing: track
     * and stations 20 book years, trains and cars 10, buildings 30. Land is
     * not written down at all: 0.
     */
    val lifeDays: Long
        get() = when (this) {
            TRACK, STATIONS -> 20L * BOOK_YEAR_DAYS
            ROLLING_STOCK -> 10L * BOOK_YEAR_DAYS
            BUILDINGS -> 30L * BOOK_YEAR_DAYS
            LAND -> 0L
        }

    companion object {
        /** The days of a book year an asset's life is counted in, whatever the calendar's year has. */
        const val BOOK_YEAR_DAYS: Long = 360L
    }
}

/** Which class of the balance sheet a kind of record is in (iOS `AssetRecord.Kind.assetClass`). */
internal val BuildingSaleAssetKind.assetClass: AssetClass
    get() = when (this) {
        BuildingSaleAssetKind.TRACK, BuildingSaleAssetKind.ACQUIRED_LINE -> AssetClass.TRACK
        BuildingSaleAssetKind.STATION, BuildingSaleAssetKind.STATION_EXPANSION, BuildingSaleAssetKind.VERTICAL_LINK -> AssetClass.STATIONS
        BuildingSaleAssetKind.TRAIN, BuildingSaleAssetKind.CARS -> AssetClass.ROLLING_STOCK
        BuildingSaleAssetKind.BUILDING -> AssetClass.BUILDINGS
        BuildingSaleAssetKind.MAP_TILE -> AssetClass.LAND
        BuildingSaleAssetKind.SOUVENIR_SHOP, BuildingSaleAssetKind.STATION_COMMERCE, BuildingSaleAssetKind.UNDERGROUND_MALL ->
            AssetClass.BUILDINGS
    }

/** A record written down for one more day, and the day's charge. */
internal data class AssetWriteDown(val record: AssetRecord, val charge: Money)

/** One thing the company bought, at the price it paid (iOS `AssetRecord`). */
internal data class AssetRecord(
    val kind: BuildingSaleAssetKind,
    /** The edge's number, the station's or the train's ID, or what else its kind names. */
    val owner: Long,
    /** How many cars a record of cars holds; 0 for the others. */
    val cars: Long = 0L,
    /** When it was bought. */
    val acquired: GameTime,
    /** What was paid for it (its part, after a split edge or cars taken off). */
    val cost: Money,
    /** How much of [cost] has been written down. */
    val depreciation: Money = Money.ZERO,
    /**
     * The days it has been written down for: only managed days count. For a
     * track edge lengthened since, how old the whole of it is on average
     * ([extended]).
     */
    val days: Long = 0L,
) : MultiRegionEncodable {
    /** What is left of the cost on the books. */
    val bookValue: Money get() = cost - depreciation

    /**
     * Written down for one more day: straight-line, so that after `d` days of
     * a life of `L` the total is `cost × d ÷ L` rounded down, and all of it at
     * the end. A part of a split edge can be a cent ahead of its own schedule;
     * it is then charged nothing until the schedule catches up.
     */
    fun depreciateOneDay(): AssetWriteDown {
        val life = kind.assetClass.lifeDays
        if (days >= life) return AssetWriteDown(this, Money.ZERO)
        val aged = copy(days = days + 1L)
        val due = WorldRuleModifiers.share(cost, numerator = aged.days, denominator = life)
        if (due <= depreciation) return AssetWriteDown(aged, Money.ZERO)
        return AssetWriteDown(aged.copy(depreciation = due), due - depreciation)
    }

    /**
     * With [amount], spent today on lengthening it, added to the cost
     * (decision 2172). The days become the average age of the whole, weighted
     * by cost: as many as a straight-line life would have taken to write down
     * what has been written down. So nothing is charged for the days before
     * the new part was there, and each day from now on is charged what the old
     * part and the new part come to.
     */
    fun extended(amount: Money): AssetRecord {
        if (amount <= Money.ZERO) return this
        val whole = cost + amount
        val age = WorldRuleModifiers.share(Money(kind.assetClass.lifeDays), numerator = depreciation.amount, denominator = whole.amount)
        return copy(cost = whole, days = age.amount)
    }

    /** `"cars"` only for a record of cars. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to kind.toJson(),
        "owner" to MultiRegionJson.number(owner),
        "cars" to if (cars != 0L) MultiRegionJson.number(cars) else null,
        "acquired" to acquired.toJson(),
        "cost" to cost.toJson(),
        "depreciation" to depreciation.toJson(),
        "days" to MultiRegionJson.number(days),
    )

    companion object {
        /** Reads a record; that it names something that exists and is within bounds is [AssetsEngine.problem]'s to say. */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): AssetRecord {
            val members = MultiRegionJsonObject(json)
            return AssetRecord(
                kind = members.enum("kind"),
                owner = members.long("owner"),
                cars = if ("cars" in members.keys) members.long("cars") else 0L,
                acquired = GameTime.fromJson(members.value("acquired")),
                cost = MoneyEngine.required(members, "cost", scale),
                depreciation = MoneyEngine.required(members, "depreciation", scale),
                days = members.long("days"),
            )
        }
    }
}

/** What the company's assets of one class cost and how far they are written down (iOS `AssetClassBalance`). */
internal data class AssetClassBalance(val cost: Money, val depreciation: Money) : MultiRegionEncodable {
    val bookValue: Money get() = cost - depreciation

    override fun toJson(): JsonValue = MultiRegionJson.obj("cost" to cost.toJson(), "depreciation" to depreciation.toJson())

    companion object {
        val ZERO = AssetClassBalance(cost = Money.ZERO, depreciation = Money.ZERO)

        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): AssetClassBalance {
            val members = MultiRegionJsonObject(json)
            return AssetClassBalance(
                cost = MoneyEngine.required(members, "cost", scale),
                depreciation = MoneyEngine.required(members, "depreciation", scale),
            )
        }
    }
}

/**
 * The company's balance sheet (iOS `BalanceSheet`): its cash, its fixed assets
 * at book value, what it owes, and what is left, its equity.
 * `totalAssets == loan + termLoans + taxPayable + equity` always.
 */
internal data class BalanceSheet(
    /** The balance, which may be below zero. */
    val cash: Money,
    val track: AssetClassBalance,
    val stations: AssetClassBalance,
    val rollingStock: AssetClassBalance,
    val buildings: AssetClassBalance = AssetClassBalance.ZERO,
    val land: AssetClassBalance = AssetClassBalance.ZERO,
    val loan: Money,
    /** The principal of the term loans not yet paid. */
    val termLoans: Money = Money.ZERO,
    /** The annual taxes charged and not yet paid. */
    val taxPayable: Money = Money.ZERO,
) : MultiRegionEncodable {
    operator fun get(assetClass: AssetClass): AssetClassBalance = when (assetClass) {
        AssetClass.TRACK -> track
        AssetClass.STATIONS -> stations
        AssetClass.ROLLING_STOCK -> rollingStock
        AssetClass.BUILDINGS -> buildings
        AssetClass.LAND -> land
    }

    /** The fixed assets at book value. */
    val fixedAssets: Money
        get() = track.bookValue + stations.bookValue + rollingStock.bookValue + buildings.bookValue + land.bookValue

    val totalAssets: Money get() = cash + fixedAssets

    /** What the company is worth: its assets less what it owes. */
    val equity: Money get() = totalAssets - loan - termLoans - taxPayable

    /** The company's buildings, land, term loans and tax only when there are any. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "cash" to cash.toJson(),
        "track" to track.toJson(),
        "stations" to stations.toJson(),
        "rollingStock" to rollingStock.toJson(),
        "buildings" to if (buildings != AssetClassBalance.ZERO) buildings.toJson() else null,
        "land" to if (land != AssetClassBalance.ZERO) land.toJson() else null,
        "loan" to loan.toJson(),
        "termLoans" to MoneyEngine.unlessZero(termLoans),
        "taxPayable" to MoneyEngine.unlessZero(taxPayable),
    )

    companion object {
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): BalanceSheet {
            val members = MultiRegionJsonObject(json)
            fun balance(key: String) = AssetClassBalance.fromJson(members.value(key), scale)
            fun balanceIfPresent(key: String) =
                members.optional(key)?.let { AssetClassBalance.fromJson(it, scale) } ?: AssetClassBalance.ZERO
            return BalanceSheet(
                cash = MoneyEngine.required(members, "cash", scale),
                track = balance("track"),
                stations = balance("stations"),
                rollingStock = balance("rollingStock"),
                buildings = balanceIfPresent("buildings"),
                land = balanceIfPresent("land"),
                loan = MoneyEngine.required(members, "loan", scale),
                termLoans = MoneyEngine.ifPresent(members, "termLoans", scale),
                taxPayable = MoneyEngine.ifPresent(members, "taxPayable", scale),
            )
        }
    }
}

// region The income statement a closing keeps (from `Economy/Accounts.swift`)

/** One day's totals by item, all of them the closing of a year adds up (iOS `DayAccount`, without its passengers). */
internal data class AssetsDayAccount(
    val day: Long,
    val fareRevenue: Money = Money.ZERO,
    val operatingCost: Money = Money.ZERO,
    val maintenanceCost: Money = Money.ZERO,
    val energyCost: Money = Money.ZERO,
    val staffCost: Money = Money.ZERO,
    val interestCost: Money = Money.ZERO,
    val propertyRevenue: Money = Money.ZERO,
    val propertyCost: Money = Money.ZERO,
    val taxCost: Money = Money.ZERO,
    val freightRevenue: Money = Money.ZERO,
    val exportRevenue: Money = Money.ZERO,
    val storageRent: Money = Money.ZERO,
)

/** A period's income statement (iOS `FinanceSummary`). */
internal data class AssetsFinanceSummary(
    /** The period's index: here always a calendar year. */
    val index: Long,
    val fareRevenue: Money = Money.ZERO,
    val operatingCost: Money = Money.ZERO,
    val maintenanceCost: Money = Money.ZERO,
    val energyCost: Money = Money.ZERO,
    val staffCost: Money = Money.ZERO,
    /** Interest paid on the loan. */
    val interestCost: Money = Money.ZERO,
    /** Assets written down and written off: costs that pay no cash. */
    val depreciationCost: Money = Money.ZERO,
    val writeOffCost: Money = Money.ZERO,
    /** Cash paid for new assets, borrowed and repaid: no profit or loss. */
    val capitalSpending: Money = Money.ZERO,
    val loanBorrowed: Money = Money.ZERO,
    val loanRepaid: Money = Money.ZERO,
    /** The company's buildings' rent, and their upkeep and tax. */
    val propertyRevenue: Money = Money.ZERO,
    val propertyCost: Money = Money.ZERO,
    /** What the company's buildings sold for, and the book value they left the books at. */
    val saleProceeds: Money = Money.ZERO,
    val saleBookValue: Money = Money.ZERO,
    /** The tax on profit, paid in cash. */
    val taxCost: Money = Money.ZERO,
    val freightRevenue: Money = Money.ZERO,
    /** Of [freightRevenue], what cargo sold for outside; of [maintenanceCost], the rent of materials stored. */
    val exportRevenue: Money = Money.ZERO,
    val storageRent: Money = Money.ZERO,
) : MultiRegionEncodable {
    /** The railway's running costs. */
    val totalCost: Money get() = operatingCost + maintenanceCost + energyCost + staffCost

    /** Revenue less every running cost: the railway's and the company's buildings'. */
    val operatingProfit: Money get() = fareRevenue + freightRevenue - totalCost + propertyRevenue - propertyCost

    /** The gain realized on the company's buildings sold, or the loss when negative. */
    val realizedGain: Money get() = saleProceeds - saleBookValue

    /** The operating profit less the interest and the assets written down and off, with the gain on buildings sold. */
    val profitBeforeTax: Money get() = operatingProfit - interestCost - depreciationCost - writeOffCost + realizedGain

    val netProfit: Money get() = profitBeforeTax - taxCost

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "index" to MultiRegionJson.number(index),
        "fareRevenue" to fareRevenue.toJson(),
        "operatingCost" to operatingCost.toJson(),
        "maintenanceCost" to maintenanceCost.toJson(),
        "energyCost" to energyCost.toJson(),
        "staffCost" to staffCost.toJson(),
        "interestCost" to interestCost.toJson(),
        "depreciationCost" to depreciationCost.toJson(),
        "writeOffCost" to writeOffCost.toJson(),
        "capitalSpending" to capitalSpending.toJson(),
        "loanBorrowed" to loanBorrowed.toJson(),
        "loanRepaid" to loanRepaid.toJson(),
        "propertyRevenue" to MoneyEngine.unlessZero(propertyRevenue),
        "propertyCost" to MoneyEngine.unlessZero(propertyCost),
        "saleProceeds" to MoneyEngine.unlessZero(saleProceeds),
        "saleBookValue" to MoneyEngine.unlessZero(saleBookValue),
        "taxCost" to MoneyEngine.unlessZero(taxCost),
        "freightRevenue" to MoneyEngine.unlessZero(freightRevenue),
        "exportRevenue" to MoneyEngine.unlessZero(exportRevenue),
        "storageRent" to MoneyEngine.unlessZero(storageRent),
    )

    companion object {
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): AssetsFinanceSummary {
            val members = MultiRegionJsonObject(json)
            fun required(key: String) = MoneyEngine.required(members, key, scale)
            fun ifPresent(key: String) = MoneyEngine.ifPresent(members, key, scale)
            return AssetsFinanceSummary(
                index = members.long("index"),
                fareRevenue = required("fareRevenue"),
                operatingCost = required("operatingCost"),
                maintenanceCost = required("maintenanceCost"),
                energyCost = required("energyCost"),
                staffCost = required("staffCost"),
                interestCost = required("interestCost"),
                depreciationCost = required("depreciationCost"),
                writeOffCost = required("writeOffCost"),
                capitalSpending = required("capitalSpending"),
                loanBorrowed = required("loanBorrowed"),
                loanRepaid = required("loanRepaid"),
                propertyRevenue = ifPresent("propertyRevenue"),
                propertyCost = ifPresent("propertyCost"),
                saleProceeds = ifPresent("saleProceeds"),
                saleBookValue = ifPresent("saleBookValue"),
                taxCost = ifPresent("taxCost"),
                freightRevenue = ifPresent("freightRevenue"),
                exportRevenue = ifPresent("exportRevenue"),
                storageRent = ifPresent("storageRent"),
            )
        }
    }
}

// endregion

/** A closed year (iOS `AnnualStatement`): its income statement, cash flows and the balance sheet at its end. */
internal data class AnnualStatement(
    /** The year's index: its calendar year. */
    val year: Long,
    val income: AssetsFinanceSummary,
    val closing: BalanceSheet,
    /** The income tax the year was charged as it closed, with the annual taxes on; `null` without them. */
    val incomeTaxAssessed: Money? = null,
) : MultiRegionEncodable {
    /**
     * What the year made after its own income tax: with the annual taxes the
     * profit before tax less the tax the year was charged (the tax it paid in
     * cash was the year before's); without, the net profit.
     */
    val afterTaxProfit: Money get() = incomeTaxAssessed?.let { income.profitBeforeTax - it } ?: income.netProfit

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "year" to MultiRegionJson.number(year),
        "income" to income.toJson(),
        "closing" to closing.toJson(),
        "incomeTaxAssessed" to incomeTaxAssessed?.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): AnnualStatement {
            val members = MultiRegionJsonObject(json)
            return AnnualStatement(
                year = members.long("year"),
                income = AssetsFinanceSummary.fromJson(members.value("income"), scale),
                closing = BalanceSheet.fromJson(members.value("closing"), scale),
                incomeTaxAssessed = members.optional("incomeTaxAssessed")?.let { MoneyEngine.fromJson(it, scale) },
            )
        }
    }
}

/** The part of a company's accounts its assets are in (iOS `CompanyAccounts`). */
internal data class AssetsAccounts(
    /** iOS `mode == .management`: free play keeps no accounts. */
    val managed: Boolean = true,
    /** What the company bought and still has, in the order bought. */
    val assets: List<AssetRecord> = emptyList(),
    /** The latest days with any capital movement, by ascending day. */
    val capitalDays: List<BuildingSaleCapitalDay> = emptyList(),
    /** The closed years, by ascending year. */
    val years: List<AnnualStatement> = emptyList(),
    /** The latest days with any ledger row, by ascending day. */
    val days: List<AssetsDayAccount> = emptyList(),
    val loan: Money = Money.ZERO,
    /** iOS `termLoansPrincipal`. */
    val termLoansPrincipal: Money = Money.ZERO,
    /** The annual taxes charged and not yet paid. */
    val incomeTaxPayable: Money = Money.ZERO,
    val houseTaxPayable: Money = Money.ZERO,
    val landTaxPayable: Money = Money.ZERO,
) {
    /** What the asset records cost together. */
    val totalAssetCost: Long get() = assets.fold(0L) { sum, record -> Math.addExact(sum, record.cost.amount) }

    /** The asset records' totals of [assetClass]. */
    fun assetBalance(assetClass: AssetClass): AssetClassBalance {
        var cost = Money.ZERO
        var depreciation = Money.ZERO
        for (record in assets) {
            if (record.kind.assetClass != assetClass) continue
            cost += record.cost
            depreciation += record.depreciation
        }
        return AssetClassBalance(cost = cost, depreciation = depreciation)
    }

    /** The closed years' profits after tax, added up to and with year [through]: of the years kept. */
    fun retainedEarnings(through: Long): Money =
        years.filter { it.year <= through }.fold(Money.ZERO) { sum, statement -> sum + statement.afterTaxProfit }

    /**
     * With [change] made to day [day]'s capital movements, each total stopping
     * at the most a save holds, and only the latest days kept.
     */
    fun bookCapital(day: Long, change: (BuildingSaleCapitalDay) -> BuildingSaleCapitalDay): AssetsAccounts {
        val moved = capitalDays.toMutableList()
        val known = moved.indexOfFirst { it.day == day }
        val index = if (known >= 0) {
            known
        } else {
            val later = moved.indexOfFirst { it.day > day }
            (if (later >= 0) later else moved.size).also { moved.add(it, BuildingSaleCapitalDay(day)) }
        }
        val limit = Money(AssetsEngine.MAXIMUM_ACCRUED)
        val changed = change(moved[index])
        moved[index] = changed.copy(
            depreciation = minOf(changed.depreciation, limit),
            writeOff = minOf(changed.writeOff, limit),
            capitalSpending = minOf(changed.capitalSpending, limit),
            borrowed = minOf(changed.borrowed, limit),
            repaid = minOf(changed.repaid, limit),
            saleProceeds = minOf(changed.saleProceeds, limit),
            saleBookValue = minOf(changed.saleBookValue, limit),
        )
        val oldest = Math.subtractExact(day, AssetsEngine.KEPT_CAPITAL_DAYS.toLong())
        return copy(capitalDays = moved.filter { it.day > oldest })
    }

    /** The income statement of calendar year [year] (iOS `report(.year, day:).current`). */
    fun yearIncome(year: Long): AssetsFinanceSummary {
        val span = GameCalendar.firstDay(ofYear = year) until GameCalendar.firstDay(ofYear = year + 1L)
        val inYear = days.filter { it.day in span }
        val capital = capitalDays.filter { it.day in span }
        fun total(value: (AssetsDayAccount) -> Money): Money = inYear.fold(Money.ZERO) { sum, day -> sum + value(day) }
        fun capitalTotal(value: (BuildingSaleCapitalDay) -> Money): Money =
            capital.fold(Money.ZERO) { sum, day -> sum + value(day) }
        return AssetsFinanceSummary(
            index = year,
            fareRevenue = total { it.fareRevenue },
            operatingCost = total { it.operatingCost },
            maintenanceCost = total { it.maintenanceCost },
            energyCost = total { it.energyCost },
            staffCost = total { it.staffCost },
            interestCost = total { it.interestCost },
            depreciationCost = capitalTotal { it.depreciation },
            writeOffCost = capitalTotal { it.writeOff },
            capitalSpending = capitalTotal { it.capitalSpending },
            loanBorrowed = capitalTotal { it.borrowed },
            loanRepaid = capitalTotal { it.repaid },
            propertyRevenue = total { it.propertyRevenue },
            propertyCost = total { it.propertyCost },
            saleProceeds = capitalTotal { it.saleProceeds },
            saleBookValue = capitalTotal { it.saleBookValue },
            taxCost = total { it.taxCost },
            freightRevenue = total { it.freightRevenue },
            exportRevenue = total { it.exportRevenue },
            storageRent = total { it.storageRent },
        )
    }
}

/** A station as its records see it: its ID, the level of its shops and its steps of expansion (`null` for none). */
internal data class AssetsStation(
    val id: Long,
    val commerceLevel: Int? = null,
    val expansionSteps: Int? = null,
    /** Its stairs, escalators and lifts; `null` with nothing under the station (decision 1854). */
    val verticalLinks: Int? = null,
)

/** A train as its records see it: its ID and its cars. */
internal data class AssetsTrain(val id: Long, val cars: Long)

/** A building of the company's: its ID and what the land under it cost. */
internal data class AssetsPlacedBuilding(val id: Long, val landCost: Money = Money.ZERO)

/** An attraction: its ID and the level of its souvenir shop, 0 for none. */
internal data class AssetsAttraction(val id: Long, val souvenir: Int)

/** The slice of a world the company's assets read and move. */
internal data class AssetsWorld(
    val economy: GameEconomy = GameEconomy(Money.ZERO),
    val accounts: AssetsAccounts = AssetsAccounts(),
    val clock: GameTime = GameTime.ZERO,
    val annualTaxes: Boolean = false,
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    /** The track edges' numbers. */
    val edges: List<Long> = emptyList(),
    val stations: List<AssetsStation> = emptyList(),
    val trains: List<AssetsTrain> = emptyList(),
    val placedBuildings: List<AssetsPlacedBuilding> = emptyList(),
    /** `null` without tourism. */
    val attractions: List<AssetsAttraction>? = null,
    val lines: List<Long> = emptyList(),
    /** How many tiles a row of the map has. */
    val mapTileColumns: Long = 1L,
    /** The tiles the company owns, each its row and column, or `null` in a world not split into tiles. */
    val ownedTiles: Set<Pair<Long, Long>>? = null,
    /** The underground malls' numbers (decision 1854). */
    val undergroundMalls: List<Long> = emptyList(),
) {
    /** iOS `GameWorld.dayIndex(of:)`, now. */
    val today: Long get() = GameTime.floorDivide(clock.seconds, GameTime.SECONDS_PER_DAY)
}

/** The rules of `Assets.swift`'s `GameWorld` extension, on values. */
internal object AssetsEngine {
    /** iOS `GameWorld.maximumAccrued`: 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** iOS `GameWorld.maximumBalance`: 2^62. */
    const val MAXIMUM_BALANCE: Long = 1L shl 62

    /** Two years of capital days, as of ledger days (iOS `CompanyAccounts.keptCapitalDays`). */
    const val KEPT_CAPITAL_DAYS: Int = 732

    /** The closed years kept (iOS `CompanyAccounts.keptYears`). */
    const val KEPT_YEARS: Int = 50

    /** The most the asset records may have cost together: small enough that the balance sheet's sums never overflow. */
    const val MAXIMUM_ASSET_COST: Long = MAXIMUM_ACCRUED

    /** The most the company may owe the bank (iOS `CompanyAccounts.maximumLoan`). */
    val MAXIMUM_LOAN = Money(1_500_000_000L)

    /** iOS `Train.minimumCars` and `Train.maximumCars`. */
    const val MINIMUM_CARS: Long = 1L
    const val MAXIMUM_CARS: Long = 16L

    // region Queries

    /** The balance sheet now. */
    fun balanceSheet(world: AssetsWorld): BalanceSheet {
        val accounts = world.accounts
        return BalanceSheet(
            cash = world.economy.balance,
            track = accounts.assetBalance(AssetClass.TRACK),
            stations = accounts.assetBalance(AssetClass.STATIONS),
            rollingStock = accounts.assetBalance(AssetClass.ROLLING_STOCK),
            buildings = accounts.assetBalance(AssetClass.BUILDINGS),
            land = accounts.assetBalance(AssetClass.LAND),
            loan = accounts.loan,
            termLoans = accounts.termLoansPrincipal,
            taxPayable = accounts.incomeTaxPayable + accounts.houseTaxPayable + accounts.landTaxPayable,
        )
    }

    /** How many track edges, stations and trains have no asset record, so are on the balance sheet at nothing. */
    fun unrecordedAssetCount(world: AssetsWorld): Int {
        fun owners(kind: BuildingSaleAssetKind): Set<Long> =
            world.accounts.assets.filter { it.kind == kind }.mapTo(HashSet()) { it.owner }
        val track = owners(BuildingSaleAssetKind.TRACK)
        val stations = owners(BuildingSaleAssetKind.STATION)
        val trains = owners(BuildingSaleAssetKind.TRAIN)
        return world.edges.count { it !in track } + world.stations.count { it.id !in stations } +
            world.trains.count { it.id !in trains }
    }

    // endregion

    // region Recording

    private fun AssetsWorld.booked(change: (BuildingSaleCapitalDay) -> BuildingSaleCapitalDay): AssetsWorld =
        copy(accounts = accounts.bookCapital(today, change))

    /** What of [cost] the records still have room for. */
    private fun AssetsWorld.roomFor(cost: Money): Money {
        val room = Math.subtractExact(MAXIMUM_ASSET_COST, accounts.totalAssetCost)
        return Money(maxOf(0L, minOf(cost.amount, room)))
    }

    /**
     * Records an asset a managed company bought now for [cost], and the cash
     * paid for it; free play keeps no accounts. The records' total stops at
     * [MAXIMUM_ASSET_COST].
     */
    fun acquireAsset(world: AssetsWorld, kind: BuildingSaleAssetKind, owner: Long, cars: Long = 0L, cost: Money): AssetsWorld {
        if (!world.accounts.managed) return world
        val record = AssetRecord(kind = kind, owner = owner, cars = cars, acquired = world.clock, cost = world.roomFor(cost))
        val recorded = world.copy(accounts = world.accounts.copy(assets = world.accounts.assets + record))
        if (cost <= Money.ZERO) return recorded
        return recorded.booked { it.copy(capitalSpending = it.capitalSpending + cost) }
    }

    /**
     * Track edge [edge], lengthened where it lies, cost [cost] more: its record
     * is worth as much more, and as much younger ([AssetRecord.extended]), and
     * the cash is capital spending. An edge with no record gets one for the new
     * part.
     */
    fun extendTrackAsset(world: AssetsWorld, edge: Long, cost: Money): AssetsWorld {
        if (!world.accounts.managed || cost <= Money.ZERO) return world
        val assets = world.accounts.assets
        val index = assets.indexOfFirst { it.kind == BuildingSaleAssetKind.TRACK && it.owner == edge }
        if (index < 0) return acquireAsset(world, BuildingSaleAssetKind.TRACK, owner = edge, cost = cost)
        val longer = assets[index].extended(world.roomFor(cost))
        return world.copy(accounts = world.accounts.copy(assets = assets.with(index, longer)))
            .booked { it.copy(capitalSpending = it.capitalSpending + cost) }
    }

    private fun List<AssetRecord>.with(index: Int, record: AssetRecord): List<AssetRecord> =
        toMutableList().also { it[index] = record }

    /** The world without the records of [kind] and [owner], and the book value they left at. */
    private fun removed(world: AssetsWorld, kind: BuildingSaleAssetKind, owner: Long): Pair<AssetsWorld, Money> {
        val (gone, kept) = world.accounts.assets.partition { it.kind == kind && it.owner == owner }
        return world.copy(accounts = world.accounts.copy(assets = kept)) to
            gone.fold(Money.ZERO) { sum, record -> sum + record.bookValue }
    }

    /** Removes the record of the track edge or station gone, writing off its book value for a managed company. */
    fun disposeAsset(world: AssetsWorld, kind: BuildingSaleAssetKind, owner: Long): AssetsWorld {
        val (left, lost) = removed(world, kind, owner)
        return writeOff(left, lost)
    }

    /**
     * Removes the record of the company's building sold and receives [price]
     * for it: a managed company books the cash and the book value the record
     * leaves at; free play keeps no accounts and is paid nothing.
     */
    fun sellAsset(world: AssetsWorld, kind: BuildingSaleAssetKind, owner: Long, price: Money): AssetsWorld {
        val (left, sold) = removed(world, kind, owner)
        if (!left.accounts.managed) return left
        return left.copy(economy = left.economy.earn(price)).booked {
            it.copy(saleProceeds = it.saleProceeds + price, saleBookValue = it.saleBookValue + sold)
        }
    }

    /**
     * Splits the record of edge [edge] between its parts [first] and [second],
     * each an edge's number and its length: each keeps its share of the cost
     * and of the depreciation, rounded down for the first, the rest to the
     * second, and the days and purchase time of the whole.
     */
    fun splitTrackAsset(world: AssetsWorld, edge: Long, first: Pair<Long, Long>, second: Pair<Long, Long>): AssetsWorld {
        val assets = world.accounts.assets
        val index = assets.indexOfFirst { it.kind == BuildingSaleAssetKind.TRACK && it.owner == edge }
        if (index < 0) return world
        val whole = assets[index]
        val total = Math.addExact(first.second, second.second)
        val cost = WorldRuleModifiers.share(whole.cost, numerator = first.second, denominator = total)
        val depreciation = WorldRuleModifiers.share(whole.depreciation, numerator = first.second, denominator = total)
        val parts = listOf(
            whole.copy(owner = first.first, cars = 0L, cost = cost, depreciation = depreciation),
            whole.copy(owner = second.first, cars = 0L, cost = whole.cost - cost, depreciation = whole.depreciation - depreciation),
        )
        val split = assets.subList(0, index) + parts + assets.subList(index + 1, assets.size)
        return world.copy(accounts = world.accounts.copy(assets = split))
    }

    /**
     * Takes [count] cars off train [train]'s records, the latest bought first,
     * writing off their share of each record's book value.
     */
    fun removeCarAssets(world: AssetsWorld, train: Long, count: Long): AssetsWorld {
        val assets = world.accounts.assets.toMutableList()
        var left = count
        var lost = Money.ZERO
        for (index in assets.indices.reversed()) {
            if (left <= 0L) break
            val record = assets[index]
            if (record.kind != BuildingSaleAssetKind.CARS || record.owner != train) continue
            val taken = minOf(left, record.cars)
            left -= taken
            val cost = WorldRuleModifiers.share(record.cost, numerator = taken, denominator = record.cars)
            val depreciation = WorldRuleModifiers.share(record.depreciation, numerator = taken, denominator = record.cars)
            lost = lost + cost - depreciation
            assets[index] = record.copy(
                cars = record.cars - taken, cost = record.cost - cost, depreciation = record.depreciation - depreciation,
            )
        }
        assets.removeAll { it.kind == BuildingSaleAssetKind.CARS && it.cars == 0L }
        return writeOff(world.copy(accounts = world.accounts.copy(assets = assets)), lost)
    }

    private fun writeOff(world: AssetsWorld, amount: Money): AssetsWorld {
        if (!world.accounts.managed || amount <= Money.ZERO) return world
        return world.booked { it.copy(writeOff = it.writeOff + amount) }
    }

    /** Books cash borrowed or repaid for a managed company. */
    fun bookLoan(world: AssetsWorld, borrowed: Money = Money.ZERO, repaid: Money = Money.ZERO): AssetsWorld {
        if (!world.accounts.managed) return world
        return world.booked { it.copy(borrowed = it.borrowed + borrowed, repaid = it.repaid + repaid) }
    }

    // endregion

    // region Settlement

    /** Writes every asset down for day [day], which just ended. */
    fun depreciateAssets(world: AssetsWorld, day: Long): AssetsWorld {
        var charge = Money.ZERO
        val assets = world.accounts.assets.map { record ->
            val down = record.depreciateOneDay()
            charge += down.charge
            down.record
        }
        val accounts = world.accounts.copy(assets = assets)
        if (charge <= Money.ZERO) return world.copy(accounts = accounts)
        return world.copy(accounts = accounts.bookCapital(day) { it.copy(depreciation = it.depreciation + charge) })
    }

    /** What the house and land taxes are on now. */
    fun taxHoldings(world: AssetsWorld): AnnualTaxesHoldings = AnnualTaxesHoldings(
        stations = world.accounts.assetBalance(AssetClass.STATIONS).bookValue,
        buildings = world.accounts.assetBalance(AssetClass.BUILDINGS).bookValue,
        land = world.accounts.assetBalance(AssetClass.LAND).bookValue,
        buildingLandCosts = world.placedBuildings.map { it.landCost },
    )

    /**
     * Closes the year that ended with day [endingWith], when it was a year's
     * last and is not closed yet: its income statement and the balance sheet
     * now, keeping the latest [KEPT_YEARS].
     *
     * With the annual taxes the year is charged its income tax, and the house
     * and land taxes on what the company holds, first: the closing balance
     * sheet owes them.
     */
    fun closeYear(world: AssetsWorld, endingWith: Long): AssetsWorld {
        val year = GameCalendar.year(ofDay = endingWith)
        val last = world.accounts.years.lastOrNull()
        if (GameCalendar.year(ofDay = Math.addExact(endingWith, 1L)) <= year || (last != null && last.year >= year)) return world
        val income = world.accounts.yearIncome(year)
        var closed = world
        var assessed: Money? = null
        if (world.annualTaxes) {
            val limit = Money(MAXIMUM_ACCRUED)
            val tax = world.ruleModifiers.otherCost(AnnualTaxesEngine.annualIncomeTax(income.profitBeforeTax))
            val property = AnnualTaxesEngine.estimatedPropertyTaxes(
                AnnualTaxesState(annualTaxes = true), taxHoldings(world), world.ruleModifiers,
            )
            assessed = tax
            closed = world.copy(
                accounts = world.accounts.copy(
                    incomeTaxPayable = minOf(world.accounts.incomeTaxPayable + tax, limit),
                    houseTaxPayable = minOf(world.accounts.houseTaxPayable + property.house, limit),
                    landTaxPayable = minOf(world.accounts.landTaxPayable + property.land, limit),
                ),
            )
        }
        val statement = AnnualStatement(year = year, income = income, closing = balanceSheet(closed), incomeTaxAssessed = assessed)
        return closed.copy(accounts = closed.accounts.copy(years = (closed.accounts.years + statement).takeLast(KEPT_YEARS)))
    }

    // endregion

    // region Validation

    private fun exists(world: AssetsWorld, record: AssetRecord): Boolean = when (record.kind) {
        BuildingSaleAssetKind.TRACK -> record.owner in world.edges
        BuildingSaleAssetKind.STATION -> world.stations.any { it.id == record.owner }
        BuildingSaleAssetKind.TRAIN, BuildingSaleAssetKind.CARS -> world.trains.any { it.id == record.owner }
        BuildingSaleAssetKind.BUILDING -> world.placedBuildings.any { it.id == record.owner }
        BuildingSaleAssetKind.SOUVENIR_SHOP -> world.attractions.orEmpty().any { it.id == record.owner && it.souvenir > 0 }
        BuildingSaleAssetKind.STATION_COMMERCE -> world.stations.firstOrNull { it.id == record.owner }?.commerceLevel != null
        BuildingSaleAssetKind.STATION_EXPANSION -> world.stations.firstOrNull { it.id == record.owner }?.expansionSteps != null
        BuildingSaleAssetKind.ACQUIRED_LINE -> record.owner in world.lines
        BuildingSaleAssetKind.UNDERGROUND_MALL -> record.owner in world.undergroundMalls
        BuildingSaleAssetKind.VERTICAL_LINK -> world.stations.firstOrNull { it.id == record.owner }?.verticalLinks != null
        BuildingSaleAssetKind.MAP_TILE -> world.ownedTiles != null && record.owner >= 0L &&
            (record.owner / world.mapTileColumns to record.owner % world.mapTileColumns) in world.ownedTiles
    }

    /** Why the asset records, capital days or closed years break a rule, or `null` (iOS `assetsProblem()`). */
    fun problem(world: AssetsWorld): String? {
        val accounts = world.accounts
        val owners = HashSet<Pair<BuildingSaleAssetKind, Long>>()
        val carsByTrain = HashMap<Long, Long>()
        // The records so far of what may have one a level or a step.
        val counted = HashMap<Pair<BuildingSaleAssetKind, Long>, Int>()
        fun another(record: AssetRecord): Int = counted.merge(record.kind to record.owner, 1, Int::plus) ?: 1
        var total = 0L
        for (record in accounts.assets) {
            if (!exists(world, record)) return "An asset record names a ${record.kind.rawValue} that does not exist."
            when (record.kind) {
                BuildingSaleAssetKind.CARS -> {
                    if (record.cars !in 1L..MAXIMUM_CARS) return "A record of cars must hold one to a train's most."
                    carsByTrain.merge(record.owner, record.cars, Math::addExact)
                }
                BuildingSaleAssetKind.SOUVENIR_SHOP -> {
                    val level = world.attractions.orEmpty().firstOrNull { it.id == record.owner }?.souvenir ?: 0
                    if (another(record) > level || record.cars != 0L) return "A souvenir shop has at most one asset record a level."
                }
                BuildingSaleAssetKind.STATION_COMMERCE -> {
                    val level = world.stations.firstOrNull { it.id == record.owner }?.commerceLevel ?: 0
                    if (another(record) > level || record.cars != 0L) return "A station's shops have at most one asset record a level."
                }
                BuildingSaleAssetKind.STATION_EXPANSION -> {
                    val steps = world.stations.firstOrNull { it.id == record.owner }?.expansionSteps ?: 0
                    if (another(record) > steps || record.cars != 0L) return "A station has at most one asset record an expansion."
                }
                BuildingSaleAssetKind.VERTICAL_LINK -> {
                    val links = world.stations.firstOrNull { it.id == record.owner }?.verticalLinks ?: 0
                    if (another(record) > links || record.cars != 0L) return "A station has at most one asset record a link."
                }
                else -> if (record.cars != 0L || !owners.add(record.kind to record.owner)) {
                    return "Each track edge, station and train has at most one asset record."
                }
            }
            if (record.acquired > world.clock || record.days !in 0L..record.kind.assetClass.lifeDays ||
                record.cost < Money.ZERO || record.depreciation < Money.ZERO || record.depreciation > record.cost
            ) {
                return "An asset record's cost, depreciation, days or purchase time is out of range."
            }
            // Both are 0 or more here; a sum past a `Long` is below 0.
            total += record.cost.amount
            if (total !in 0L..MAXIMUM_ASSET_COST) return "The asset records cost more than they may."
        }
        for ((owner, cars) in carsByTrain) {
            val train = world.trains.firstOrNull { it.id == owner }
            if (train == null || cars > train.cars - MINIMUM_CARS) return "A train's records hold more cars than it has."
        }
        val today = world.today
        val days = accounts.capitalDays
        if (days.size > KEPT_CAPITAL_DAYS || days.zipWithNext().any { (a, b) -> a.day >= b.day } ||
            days.isNotEmpty() && days.last().day > today || !days.all(::isWithinBounds)
        ) {
            return "Capital days must be listed once each, by ascending day, none after today, and within bounds."
        }
        val years = accounts.years
        // A save of the 360-day years may have closed the calendar year it is in, or later ones.
        val latest = maxOf(GameCalendar.year(ofDay = today), GameTime.floorDivide(today, AssetClass.BOOK_YEAR_DAYS) - 1L)
        if (years.size > KEPT_YEARS || years.zipWithNext().any { (a, b) -> a.year >= b.year } ||
            years.isNotEmpty() && years.last().year > latest || !years.all(::isWithinBounds)
        ) {
            return "Closed years must be listed once each, by ascending year, each before this one, and within bounds."
        }
        return null
    }

    private fun Money.isAccrued(): Boolean = amount in 0L..MAXIMUM_ACCRUED

    private fun isWithinBounds(day: BuildingSaleCapitalDay): Boolean = listOf(
        day.depreciation, day.writeOff, day.capitalSpending, day.borrowed, day.repaid, day.saleProceeds, day.saleBookValue,
    ).all { it.isAccrued() }

    private fun isWithinBounds(statement: AnnualStatement): Boolean {
        val income = statement.income
        val closing = statement.closing
        val flows = listOf(
            income.fareRevenue, income.operatingCost, income.maintenanceCost, income.energyCost, income.staffCost,
            income.interestCost, income.depreciationCost, income.writeOffCost, income.capitalSpending, income.loanBorrowed,
            income.loanRepaid, income.propertyRevenue, income.propertyCost, income.saleProceeds, income.saleBookValue,
            income.taxCost, income.freightRevenue, income.exportRevenue, income.storageRent,
        )
        return income.index == statement.year &&
            flows.all { it.isAccrued() } &&
            AssetClass.entries.map { closing[it] }.all {
                it.cost.amount in 0L..MAXIMUM_ASSET_COST && it.depreciation >= Money.ZERO && it.depreciation <= it.cost
            } &&
            closing.cash.amount in -MAXIMUM_BALANCE..MAXIMUM_BALANCE &&
            closing.loan >= Money.ZERO && closing.loan <= MAXIMUM_LOAN &&
            closing.termLoans.isAccrued() && closing.taxPayable.isAccrued() &&
            (statement.incomeTaxAssessed?.isAccrued() ?: true)
    }

    // endregion

    /** Reads a day's capital movements, times [scale] (see [MoneyEngine]); an amount of 0 is not written. */
    fun capitalDayFromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): BuildingSaleCapitalDay {
        val members = MultiRegionJsonObject(json)
        fun amount(key: String) = MoneyEngine.ifContained(members, key, scale)
        return BuildingSaleCapitalDay(
            day = members.long("day"),
            depreciation = amount("depreciation"),
            writeOff = amount("writeOff"),
            capitalSpending = amount("capitalSpending"),
            borrowed = amount("borrowed"),
            repaid = amount("repaid"),
            saleProceeds = amount("saleProceeds"),
            saleBookValue = amount("saleBookValue"),
        )
    }
}
