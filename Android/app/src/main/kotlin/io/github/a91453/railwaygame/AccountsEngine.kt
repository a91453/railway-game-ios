package io.github.a91453.railwaygame

/*
 * Decision 2182 (iOS decisions 36, 67, 86, 94, 130, 131, 155, 173, 174, 183,
 * 209, 222, 324, 325, 400, 499, 574, 585, 693, 715, 734, 736, 758, 993, 1107
 * and 1151): the company's accounts, hourly accrual, ledger rows, daily totals,
 * finance periods and income/cash-flow statements. A 1:1 port of GameCore's
 * `Economy/Accounts.swift`.
 *
 * Reuses existing types without duplicating declarations: [Money],
 * [MoneyEngine], [GameTime], [GameCalendar], [AssetRecord],
 * [BuildingSaleCapitalDay], [AnnualStatement], [AssetsFinanceSummary],
 * [AssetsDayAccount], [AssetsEngine], [HighSpeedFare], [TermLoan],
 * [EconomyMode] and [FareRules].
 *
 * Pure values and whole cents only. GameCore remains the one authority for a
 * world; nothing in the app reads this yet. Where Swift traps on overflow, this
 * throws [ArithmeticException]. Change iOS first: the tests read the Swift
 * source.
 */

/** What the current hour has earned and run, until it is settled (iOS `HourlyAccrual`). */
internal data class HourlyAccrual(
    /** Fares charged this hour. */
    val fareRevenue: Money = Money.ZERO,
    /** Passengers who paid a fare. */
    val fareTrips: Long = 0L,
    /** Times a line's train left a stop for the next. */
    val departures: Long = 0L,
    /** How far those trains ran to their next stops, in world units (1/64 m). */
    val trainDistance: Long = 0L,
    /** Passengers on board as those trains left, and the seats they had. */
    val passengers: Long = 0L,
    val seats: Long = 0L,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "fareRevenue" to fareRevenue.toJson(),
        "fareTrips" to MultiRegionJson.number(fareTrips),
        "departures" to MultiRegionJson.number(departures),
        "trainDistance" to MultiRegionJson.number(trainDistance),
        "passengers" to MultiRegionJson.number(passengers),
        "seats" to MultiRegionJson.number(seats),
    )

    companion object {
        val EMPTY = HourlyAccrual()

        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): HourlyAccrual {
            val members = MultiRegionJsonObject(json)
            return HourlyAccrual(
                fareRevenue = MoneyEngine.required(members, "fareRevenue", scale),
                fareTrips = members.long("fareTrips"),
                departures = members.long("departures"),
                trainDistance = members.long("trainDistance"),
                passengers = members.long("passengers"),
                seats = members.long("seats"),
            )
        }
    }
}

/** What a ledger amount is for (iOS `LedgerItem`), in Swift's order. */
internal enum class LedgerItem(override val rawValue: String) : MultiRegionRawValue {
    FARE_REVENUE("fareRevenue"),
    OPERATING_COST("operatingCost"),
    MAINTENANCE_COST("maintenanceCost"),
    ROUTE_ENERGY("routeEnergy"),
    TRAIN_ENERGY("trainEnergy"),
    STATION_STAFF("stationStaff"),
    TRAIN_STAFF("trainStaff"),
    LOAN_INTEREST("loanInterest"),
    PROPERTY_RENT("propertyRent"),
    PROPERTY_UPKEEP("propertyUpkeep"),
    PROPERTY_TAX("propertyTax"),
    PROPERTY_DEMOLITION("propertyDemolition"),
    INCOME_TAX("incomeTax"),
    FREIGHT_REVENUE("freightRevenue"),
    SUBSIDIARY_SALES("subsidiarySales"),
    SUBSIDIARY_COST("subsidiaryCost"),
    TOURISM_REVENUE("tourismRevenue"),
    TOURISM_UPKEEP("tourismUpkeep"),
    SUBSIDY("subsidy"),
    DEPOT_UPKEEP("depotUpkeep"),
    STATION_COMMERCE_REVENUE("stationCommerceRevenue"),
    STATION_COMMERCE_UPKEEP("stationCommerceUpkeep"),
    DAY_PASS_SALES("dayPassSales"),
    DAY_PASS_FARES("dayPassFares"),
    BUS_FARES("busFares"),
    BUS_RUNNING("busRunning"),
    CABLEWAY_FARES("cablewayFares"),
    CABLEWAY_RUNNING("cablewayRunning"),
    FERRY_FARES("ferryFares"),
    FERRY_RUNNING("ferryRunning"),
    AIR_FARES("airFares"),
    AIR_RUNNING("airRunning"),
    LANDING_FEES("landingFees"),
    DRIVING_BONUS("drivingBonus"),
    HOUSE_TAX("houseTax"),
    STATION_UPKEEP("stationUpkeep"),
    LINE_FEE("lineFee"),
    EXPORT_REVENUE("exportRevenue"),
    STORAGE_RENT("storageRent"),
    UNDERGROUND_MALL_REVENUE("undergroundMallRevenue"),
    UNDERGROUND_MALL_UPKEEP("undergroundMallUpkeep"),
    VERTICAL_LINK_UPKEEP("verticalLinkUpkeep"),
}

/** One line of a ledger row's breakdown (iOS `LedgerLine`): positive for money in, negative for money out. */
internal data class LedgerLine(
    val item: LedgerItem,
    val amount: Money,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "item" to item.toJson(),
        "amount" to amount.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): LedgerLine {
            val members = MultiRegionJsonObject(json)
            return LedgerLine(
                item = members.enum("item"),
                amount = MoneyEngine.required(members, "amount", scale),
            )
        }
    }
}

/** How crowded the network was when an hour was settled (iOS `CrowdingMetrics`). */
internal data class CrowdingMetrics(
    /** Stations with more than [CROWDED_WAITING] waiting. */
    val crowdedStations: Long,
    /** Trains carrying at least their rated capacity. */
    val fullTrains: Long,
    /** The most waiting at any station. */
    val maxWaiting: Long,
    /** The highest load of any train against its rated capacity, in thousandths rounded half up. */
    val maxLoad: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "crowdedStations" to MultiRegionJson.number(crowdedStations),
        "fullTrains" to MultiRegionJson.number(fullTrains),
        "maxWaiting" to MultiRegionJson.number(maxWaiting),
        "maxLoad" to MultiRegionJson.number(maxLoad),
    )

    companion object {
        const val CROWDED_WAITING: Long = 1_500L

        fun fromJson(json: JsonValue): CrowdingMetrics {
            val members = MultiRegionJsonObject(json)
            return CrowdingMetrics(
                crowdedStations = members.long("crowdedStations"),
                fullTrains = members.long("fullTrains"),
                maxWaiting = members.long("maxWaiting"),
                maxLoad = members.long("maxLoad"),
            )
        }
    }
}

/** A ledger row (iOS `LedgerEntry`). */
internal data class LedgerEntry(
    val kind: Kind,
    /** When it was written: the minute an hour was settled, or the last minute of the day settled. */
    val time: GameTime,
    /** The row's total, positive for money in. */
    val amount: Money,
    val breakdown: List<LedgerLine>,
    /** The hour's crowding, for an hourly row. */
    val crowding: CrowdingMetrics? = null,
) : MultiRegionEncodable {
    /** The kinds of ledger row (iOS `LedgerEntry.Kind`), in Swift's order. */
    enum class Kind(override val rawValue: String) : MultiRegionRawValue {
        HOURLY_NET("hourlyNet"),
        DAILY_ENERGY("dailyEnergy"),
        DAILY_STAFF("dailyStaff"),
        DAILY_INTEREST("dailyInterest"),
        DAILY_PROPERTY("dailyProperty"),
        BUILDING_DEMOLITION("buildingDemolition"),
        DAILY_TAX("dailyTax"),
        HOURLY_FREIGHT("hourlyFreight"),
        DAILY_SUBSIDIARY("dailySubsidiary"),
        DAILY_TOURISM("dailyTourism"),
        MONTHLY_SUBSIDY("monthlySubsidy"),
        DAILY_DEPOT("dailyDepot"),
        DAILY_STATION_COMMERCE("dailyStationCommerce"),
        DAILY_DAY_PASS("dailyDayPass"),
        DAILY_BUSES("dailyBuses"),
        DAILY_BUS_SUBSIDY("dailyBusSubsidy"),
        DAILY_CABLEWAYS("dailyCableways"),
        DAILY_FERRIES("dailyFerries"),
        DAILY_AIR_ROUTES("dailyAirRoutes"),
        DRIVEN_RUN("drivenRun"),
        ANNUAL_INCOME_TAX("annualIncomeTax"),
        ANNUAL_HOUSE_TAX("annualHouseTax"),
        ANNUAL_LAND_TAX("annualLandTax"),
        DAILY_STATION_UPKEEP("dailyStationUpkeep"),
        DAILY_LINE_FEE("dailyLineFee"),
        HOURLY_EXPORT("hourlyExport"),
        DAILY_STORAGE("dailyStorage"),
        DAILY_UNDERGROUND("dailyUnderground"),
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to kind.toJson(),
        "time" to time.toJson(),
        "amount" to amount.toJson(),
        "breakdown" to MultiRegionJson.array(breakdown),
        "crowding" to crowding?.toJson(),
    )

    companion object {
        /** Reads a row; an explicit `null` for `"crowding"` is rejected, matching Swift's `contains`. */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): LedgerEntry {
            val members = MultiRegionJsonObject(json)
            return LedgerEntry(
                kind = members.enum("kind"),
                time = GameTime.fromJson(members.value("time")),
                amount = MoneyEngine.required(members, "amount", scale),
                breakdown = members.list("breakdown") { LedgerLine.fromJson(it, scale) },
                crowding = if ("crowding" in members.keys) CrowdingMetrics.fromJson(members.value("crowding")) else null,
            )
        }
    }
}

/** One day's totals by item, all non-negative (iOS `DayAccount`): what the finance report adds up. */
internal data class DayAccount(
    /** The day's index: second / 86400 (minute / 1440), rounded down. */
    val day: Long,
    val fareRevenue: Money = Money.ZERO,
    val operatingCost: Money = Money.ZERO,
    val maintenanceCost: Money = Money.ZERO,
    val energyCost: Money = Money.ZERO,
    val staffCost: Money = Money.ZERO,
    /** Interest paid on the loan: not a running cost, so not in [totalCost]. */
    val interestCost: Money = Money.ZERO,
    /** Passengers who paid a fare that day. */
    val fareTrips: Long = 0L,
    /** The company's buildings' rent and other non-rail revenue, and their costs: not in [totalCost]. */
    val propertyRevenue: Money = Money.ZERO,
    val propertyCost: Money = Money.ZERO,
    /** The tax on the day's profit: not in [totalCost]. */
    val taxCost: Money = Money.ZERO,
    /** Freight delivered that day. */
    val freightRevenue: Money = Money.ZERO,
    /** Of [freightRevenue], what cargo sold for outside; of [maintenanceCost], the rent of building materials stored. */
    val exportRevenue: Money = Money.ZERO,
    val storageRent: Money = Money.ZERO,
) : MultiRegionEncodable {
    val totalCost: Money get() = operatingCost + maintenanceCost + energyCost + staffCost

    /** Returns this day with [entry]'s breakdown added. */
    fun adding(entry: LedgerEntry): DayAccount {
        var fare = fareRevenue
        var operating = operatingCost
        var maintenance = maintenanceCost
        var energy = energyCost
        var staff = staffCost
        var interest = interestCost
        var propRev = propertyRevenue
        var propCost = propertyCost
        var tax = taxCost
        var freight = freightRevenue
        var exportRev = exportRevenue
        var storage = storageRent
        for (line in entry.breakdown) {
            val cost = Money(Math.negateExact(line.amount.amount))
            when (line.item) {
                LedgerItem.FARE_REVENUE -> fare += line.amount
                LedgerItem.OPERATING_COST -> operating += cost
                LedgerItem.MAINTENANCE_COST, LedgerItem.DEPOT_UPKEEP, LedgerItem.STATION_UPKEEP, LedgerItem.LINE_FEE,
                LedgerItem.VERTICAL_LINK_UPKEEP ->
                    maintenance += cost
                LedgerItem.ROUTE_ENERGY, LedgerItem.TRAIN_ENERGY -> energy += cost
                LedgerItem.STATION_STAFF, LedgerItem.TRAIN_STAFF -> staff += cost
                LedgerItem.LOAN_INTEREST -> interest += cost
                LedgerItem.PROPERTY_RENT, LedgerItem.TOURISM_REVENUE, LedgerItem.STATION_COMMERCE_REVENUE,
                LedgerItem.UNDERGROUND_MALL_REVENUE,
                LedgerItem.SUBSIDIARY_SALES, LedgerItem.SUBSIDY, LedgerItem.DAY_PASS_SALES, LedgerItem.BUS_FARES,
                LedgerItem.CABLEWAY_FARES, LedgerItem.FERRY_FARES, LedgerItem.AIR_FARES, LedgerItem.DRIVING_BONUS ->
                    propRev += line.amount
                LedgerItem.PROPERTY_UPKEEP, LedgerItem.TOURISM_UPKEEP, LedgerItem.STATION_COMMERCE_UPKEEP,
                LedgerItem.UNDERGROUND_MALL_UPKEEP,
                LedgerItem.PROPERTY_TAX, LedgerItem.HOUSE_TAX, LedgerItem.PROPERTY_DEMOLITION, LedgerItem.SUBSIDIARY_COST,
                LedgerItem.DAY_PASS_FARES, LedgerItem.BUS_RUNNING, LedgerItem.CABLEWAY_RUNNING, LedgerItem.FERRY_RUNNING,
                LedgerItem.AIR_RUNNING, LedgerItem.LANDING_FEES ->
                    propCost += cost
                LedgerItem.INCOME_TAX -> tax += cost
                LedgerItem.FREIGHT_REVENUE -> freight += line.amount
                LedgerItem.EXPORT_REVENUE -> {
                    freight += line.amount
                    exportRev += line.amount
                }
                LedgerItem.STORAGE_RENT -> {
                    maintenance += cost
                    storage += cost
                }
            }
        }
        return copy(
            fareRevenue = fare,
            operatingCost = operating,
            maintenanceCost = maintenance,
            energyCost = energy,
            staffCost = staff,
            interestCost = interest,
            propertyRevenue = propRev,
            propertyCost = propCost,
            taxCost = tax,
            freightRevenue = freight,
            exportRevenue = exportRev,
            storageRent = storage,
        )
    }

    /** Converts to decision 2164's [AssetsDayAccount] for interop with [AssetsEngine]. */
    fun toAssetsDayAccount(): AssetsDayAccount = AssetsDayAccount(
        day = day,
        fareRevenue = fareRevenue,
        operatingCost = operatingCost,
        maintenanceCost = maintenanceCost,
        energyCost = energyCost,
        staffCost = staffCost,
        interestCost = interestCost,
        propertyRevenue = propertyRevenue,
        propertyCost = propertyCost,
        taxCost = taxCost,
        freightRevenue = freightRevenue,
        exportRevenue = exportRevenue,
        storageRent = storageRent,
    )

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "day" to MultiRegionJson.number(day),
        "fareRevenue" to fareRevenue.toJson(),
        "operatingCost" to operatingCost.toJson(),
        "maintenanceCost" to maintenanceCost.toJson(),
        "energyCost" to energyCost.toJson(),
        "staffCost" to staffCost.toJson(),
        "interestCost" to MoneyEngine.unlessZero(interestCost),
        "fareTrips" to if (fareTrips != 0L) MultiRegionJson.number(fareTrips) else null,
        "propertyRevenue" to MoneyEngine.unlessZero(propertyRevenue),
        "propertyCost" to MoneyEngine.unlessZero(propertyCost),
        "taxCost" to MoneyEngine.unlessZero(taxCost),
        "freightRevenue" to MoneyEngine.unlessZero(freightRevenue),
        "exportRevenue" to MoneyEngine.unlessZero(exportRevenue),
        "storageRent" to MoneyEngine.unlessZero(storageRent),
    )

    companion object {
        /**
         * Reads a day: `"interestCost"` and `"fareTrips"` reject explicit
         * `null` (Swift's `contains`), while the later fields accept `null` as
         * zero (Swift's `decodeIfPresent`).
         */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): DayAccount {
            val members = MultiRegionJsonObject(json)
            return DayAccount(
                day = members.long("day"),
                fareRevenue = MoneyEngine.required(members, "fareRevenue", scale),
                operatingCost = MoneyEngine.required(members, "operatingCost", scale),
                maintenanceCost = MoneyEngine.required(members, "maintenanceCost", scale),
                energyCost = MoneyEngine.required(members, "energyCost", scale),
                staffCost = MoneyEngine.required(members, "staffCost", scale),
                interestCost = MoneyEngine.ifContained(members, "interestCost", scale),
                fareTrips = if ("fareTrips" in members.keys) members.long("fareTrips") else 0L,
                propertyRevenue = MoneyEngine.ifPresent(members, "propertyRevenue", scale),
                propertyCost = MoneyEngine.ifPresent(members, "propertyCost", scale),
                taxCost = MoneyEngine.ifPresent(members, "taxCost", scale),
                freightRevenue = MoneyEngine.ifPresent(members, "freightRevenue", scale),
                exportRevenue = MoneyEngine.ifPresent(members, "exportRevenue", scale),
                storageRent = MoneyEngine.ifPresent(members, "storageRent", scale),
            )
        }
    }
}

/** A finance report's period (iOS `FinancePeriod`). */
internal enum class FinancePeriod(override val rawValue: String) : MultiRegionRawValue {
    DAY("day"),
    WEEK("week"),
    MONTH("month"),
    YEAR("year"),
    ;

    /** The index of the period day [ofDay] is in: day, week (day / 7 floored), calendar month, or calendar year. */
    fun index(ofDay: Long): Long = when (this) {
        DAY -> ofDay
        WEEK -> CompanyAccounts.floorDivide(ofDay, 7L)
        MONTH -> GameCalendar.monthIndex(ofDay = ofDay)
        YEAR -> GameCalendar.year(ofDay = ofDay)
    }

    /** The first day of the period [index] counts as [ofIndex]. */
    fun firstDay(ofIndex: Long): Long = when (this) {
        DAY -> ofIndex
        WEEK -> Math.multiplyExact(7L, ofIndex)
        MONTH -> GameCalendar.firstDayOfMonthIndex(ofIndex)
        YEAR -> GameCalendar.firstDay(ofYear = ofIndex)
    }

    /** Days in the period counted as [inIndex]: 1, 7, 28 to 31, 365 or 366. */
    fun days(inIndex: Long): Long =
        Math.subtractExact(firstDay(ofIndex = Math.addExact(inIndex, 1L)), firstDay(ofIndex = inIndex))
}

/** A period's income statement and cash flows (iOS `FinanceSummary`). */
internal data class FinanceSummary(
    /** The period's index ([FinancePeriod.index]). */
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
    /** The company's buildings' rent and other non-rail revenue/cost, paid in cash. */
    val propertyRevenue: Money = Money.ZERO,
    val propertyCost: Money = Money.ZERO,
    /** What the company's buildings sold for, and the book value they left the books at. */
    val saleProceeds: Money = Money.ZERO,
    val saleBookValue: Money = Money.ZERO,
    /** The tax on each day's profit, paid in cash. */
    val taxCost: Money = Money.ZERO,
    /** The freight delivered. */
    val freightRevenue: Money = Money.ZERO,
    /** Of [freightRevenue], what cargo sold for outside; of [maintenanceCost], the rent of building materials stored. */
    val exportRevenue: Money = Money.ZERO,
    val storageRent: Money = Money.ZERO,
) : MultiRegionEncodable {
    /** The railway's running costs. */
    val totalCost: Money get() = operatingCost + maintenanceCost + energyCost + staffCost

    /** Revenue less every running cost: the railway's and the company's buildings'. */
    val operatingProfit: Money get() = fareRevenue + freightRevenue - totalCost + propertyRevenue - propertyCost

    /** The gain realized on the company's buildings sold, or the loss when negative. */
    val realizedGain: Money get() = saleProceeds - saleBookValue

    /** Operating profit less interest, depreciation and write-offs, plus realized gain: what daily tax is on. */
    val profitBeforeTax: Money get() = operatingProfit - interestCost - depreciationCost - writeOffCost + realizedGain

    /** Profit before tax less tax. */
    val netProfit: Money get() = profitBeforeTax - taxCost

    /** Cash the running of the network brought in: operating profit less interest and tax. */
    val operatingCashFlow: Money get() = operatingProfit - interestCost - taxCost

    /** Cash received for buildings sold less cash spent on new assets. */
    val investingCashFlow: Money get() = saleProceeds - capitalSpending

    /** Cash borrowed less repaid. */
    val financingCashFlow: Money get() = loanBorrowed - loanRepaid

    /** Total change in cash over the period. */
    val netCashFlow: Money get() = operatingCashFlow + investingCashFlow + financingCashFlow

    /** Converts to decision 2164's [AssetsFinanceSummary] for interop with [AssetsEngine]. */
    fun toAssetsFinanceSummary(): AssetsFinanceSummary = AssetsFinanceSummary(
        index = index,
        fareRevenue = fareRevenue,
        operatingCost = operatingCost,
        maintenanceCost = maintenanceCost,
        energyCost = energyCost,
        staffCost = staffCost,
        interestCost = interestCost,
        depreciationCost = depreciationCost,
        writeOffCost = writeOffCost,
        capitalSpending = capitalSpending,
        loanBorrowed = loanBorrowed,
        loanRepaid = loanRepaid,
        propertyRevenue = propertyRevenue,
        propertyCost = propertyCost,
        saleProceeds = saleProceeds,
        saleBookValue = saleBookValue,
        taxCost = taxCost,
        freightRevenue = freightRevenue,
        exportRevenue = exportRevenue,
        storageRent = storageRent,
    )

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
        fun fromAssetsFinanceSummary(summary: AssetsFinanceSummary): FinanceSummary = FinanceSummary(
            index = summary.index,
            fareRevenue = summary.fareRevenue,
            operatingCost = summary.operatingCost,
            maintenanceCost = summary.maintenanceCost,
            energyCost = summary.energyCost,
            staffCost = summary.staffCost,
            interestCost = summary.interestCost,
            depreciationCost = summary.depreciationCost,
            writeOffCost = summary.writeOffCost,
            capitalSpending = summary.capitalSpending,
            loanBorrowed = summary.loanBorrowed,
            loanRepaid = summary.loanRepaid,
            propertyRevenue = summary.propertyRevenue,
            propertyCost = summary.propertyCost,
            saleProceeds = summary.saleProceeds,
            saleBookValue = summary.saleBookValue,
            taxCost = summary.taxCost,
            freightRevenue = summary.freightRevenue,
            exportRevenue = summary.exportRevenue,
            storageRent = summary.storageRent,
        )

        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): FinanceSummary =
            fromAssetsFinanceSummary(AssetsFinanceSummary.fromJson(json, scale))
    }
}

/** The statements of a period and of the one before it (returned by [CompanyAccounts.report]). */
internal data class FinanceReport(
    val current: FinanceSummary,
    val previous: FinanceSummary,
)

/** The hours a line's trains stood in its depot on a day (iOS `DepotHours`, decision 209), in thousandths of a standard train per hour. */
internal data class DepotHours(
    val line: Long,
    val weightHours: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "line" to MultiRegionJson.number(line),
        "weightHours" to MultiRegionJson.number(weightHours),
    )

    companion object {
        fun fromJson(json: JsonValue): DepotHours {
            val members = MultiRegionJsonObject(json)
            return DepotHours(line = members.long("line"), weightHours = members.long("weightHours"))
        }
    }
}

/** The company's accounts (iOS `CompanyAccounts`): economy mode, fare rules, hourly pending bucket, ledger, days, loans, assets and taxes. */
internal data class CompanyAccounts(
    val mode: EconomyMode = EconomyMode.FREE,
    /** The fare rules the player set, or `null` if never. */
    val fareRules: FareRules? = null,
    /** The fare baseline demand compares fares against. */
    val fareBaseline: Money = FareRules.DEMAND_BASELINE,
    /** The price of the day pass on sale, or `null` while none is sold. */
    val dayPass: Money? = null,
    val pending: HourlyAccrual = HourlyAccrual.EMPTY,
    /** When the accrual in [pending] began; `null` while the company was never managed. */
    val openedAt: GameTime? = null,
    /** The latest ledger rows, in the order written: at most [KEPT_ENTRIES]. */
    val entries: List<LedgerEntry> = emptyList(),
    /** The latest days with any ledger row, by ascending day: at most [KEPT_DAYS]. */
    val days: List<DayAccount> = emptyList(),
    /** What the company owes the bank on the revolving loan. */
    val loan: Money = Money.ZERO,
    /** The term loans not yet paid, in the order signed. */
    val termLoans: List<TermLoan> = emptyList(),
    /** The ID the next term loan gets. */
    val nextTermLoanID: Long = 1L,
    /** What the company bought and still has, at what it paid, in the order bought. */
    val assets: List<AssetRecord> = emptyList(),
    /** The latest days with any capital movement, by ascending day. */
    val capitalDays: List<BuildingSaleCapitalDay> = emptyList(),
    /** The closed years, by ascending year. */
    val years: List<AnnualStatement> = emptyList(),
    /** The day's weighted hours trains of each line stood in its depot, in line ID order. */
    val depotHours: List<DepotHours> = emptyList(),
    /** The real high-speed fare table, by ascending station pair. */
    val highSpeedFares: List<HighSpeedFare> = emptyList(),
    /** Annual taxes charged to closed years and not yet paid. */
    val incomeTaxPayable: Money = Money.ZERO,
    val houseTaxPayable: Money = Money.ZERO,
    val landTaxPayable: Money = Money.ZERO,
) : MultiRegionEncodable {
    /**
     * Whether there is nothing in the accounts (iOS `CompanyAccounts.isPristine`).
     * Mirrors Swift's exact 18-field check (which does not inspect [depotHours]).
     */
    val isPristine: Boolean
        get() = mode == EconomyMode.FREE && fareRules == null && fareBaseline == FareRules.DEMAND_BASELINE &&
            dayPass == null && pending == HourlyAccrual.EMPTY && openedAt == null && entries.isEmpty() &&
            days.isEmpty() && loan == Money.ZERO && assets.isEmpty() && capitalDays.isEmpty() && years.isEmpty() &&
            highSpeedFares.isEmpty() && termLoans.isEmpty() && nextTermLoanID == 1L &&
            incomeTaxPayable == Money.ZERO && houseTaxPayable == Money.ZERO && landTaxPayable == Money.ZERO

    /** The rules trips pay by. */
    val effectiveFareRules: FareRules get() = fareRules ?: FareRules.STANDARD

    /** The fare table's fare between [a] and [b], either way, or `null` if the table has no such pair. */
    fun highSpeedFare(between: Long, and: Long): Money? {
        val key = HighSpeedFare.Key.of(between, and)
        var low = 0
        var high = highSpeedFares.size
        while (low < high) {
            val middle = (low + high) ushr 1
            val cmp = highSpeedFares[middle].key.compareTo(key)
            if (cmp == 0) return highSpeedFares[middle].fare
            if (cmp < 0) low = middle + 1 else high = middle
        }
        return null
    }

    /** Writes [entry], keeping the latest [KEPT_ENTRIES] rows and [KEPT_DAYS] days. */
    fun recording(entry: LedgerEntry, day: Long): CompanyAccounts {
        val nextEntries = (entries + entry).takeLast(KEPT_ENTRIES)
        val updatedDays = days.toMutableList()
        val known = updatedDays.indexOfFirst { it.day == day }
        val index = if (known >= 0) {
            known
        } else {
            val insertAt = updatedDays.indexOfFirst { it.day > day }.let { if (it >= 0) it else updatedDays.size }
            updatedDays.add(insertAt, DayAccount(day = day))
            insertAt
        }
        updatedDays[index] = updatedDays[index].adding(entry)
        val cutoff = Math.subtractExact(day, KEPT_DAYS.toLong())
        return copy(
            entries = nextEntries,
            days = updatedDays.filter { it.day > cutoff },
        )
    }

    /** Adds [trips] fare-paying passengers to day [day], stopping at [OperationsEngine.MAXIMUM_ACCRUED]. */
    fun addingTrips(trips: Long, day: Long): CompanyAccounts {
        if (trips <= 0L) return this
        val index = days.indexOfFirst { it.day == day }
        if (index < 0) return this
        val updatedDays = days.toMutableList()
        val current = updatedDays[index]
        updatedDays[index] = current.copy(fareTrips = minOf(Math.addExact(current.fareTrips, trips), OperationsEngine.MAXIMUM_ACCRUED))
        return copy(days = updatedDays)
    }

    /** The statements of the period [period] containing day [day] and of the one before it. */
    fun report(period: FinancePeriod, day: Long): FinanceReport {
        val current = period.index(ofDay = day)
        fun summary(index: Long): FinanceSummary {
            val first = period.firstDay(ofIndex = index)
            val end = period.firstDay(ofIndex = Math.addExact(index, 1L))
            val inPeriod = days.filter { it.day in first until end }
            fun total(value: (DayAccount) -> Money): Money = inPeriod.fold(Money.ZERO) { sum, item -> sum + value(item) }
            val capital = capitalDays.filter { it.day in first until end }
            fun capitalTotal(value: (BuildingSaleCapitalDay) -> Money): Money =
                capital.fold(Money.ZERO) { sum, item -> sum + value(item) }
            return FinanceSummary(
                index = index,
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
        return FinanceReport(current = summary(current), previous = summary(Math.subtractExact(current, 1L)))
    }

    /** Converts the asset-accounting fields into decision 2164's [AssetsAccounts]. */
    fun toAssetsAccounts(): AssetsAccounts = AssetsAccounts(
        managed = mode == EconomyMode.MANAGEMENT,
        assets = assets,
        capitalDays = capitalDays,
        years = years,
        days = days.map { it.toAssetsDayAccount() },
        loan = loan,
        termLoansPrincipal = Money(termLoans.fold(0L) { sum, item -> Math.addExact(sum, item.principal) }),
        incomeTaxPayable = incomeTaxPayable,
        houseTaxPayable = houseTaxPayable,
        landTaxPayable = landTaxPayable,
    )

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "mode" to mode.toJson(),
        "fareRules" to fareRules?.toJson(),
        "fareBaseline" to if (fareBaseline != FareRules.DEMAND_BASELINE) fareBaseline.toJson() else null,
        "dayPass" to dayPass?.toJson(),
        "pending" to pending.toJson(),
        "openedAt" to openedAt?.toJson(),
        "entries" to MultiRegionJson.array(entries),
        "days" to MultiRegionJson.array(days),
        "loan" to MoneyEngine.unlessZero(loan),
        "assets" to if (assets.isEmpty()) null else MultiRegionJson.array(assets),
        "capitalDays" to if (capitalDays.isEmpty()) null else MultiRegionJson.array(capitalDays),
        "years" to if (years.isEmpty()) null else MultiRegionJson.array(years),
        "depotHours" to if (depotHours.isEmpty()) null else MultiRegionJson.array(depotHours),
        "highSpeedFares" to if (highSpeedFares.isEmpty()) null else MultiRegionJson.array(highSpeedFares),
        "termLoans" to if (termLoans.isEmpty()) null else MultiRegionJson.array(termLoans),
        "nextTermLoanID" to if (nextTermLoanID != 1L) MultiRegionJson.number(nextTermLoanID) else null,
        "incomeTaxPayable" to MoneyEngine.unlessZero(incomeTaxPayable),
        "houseTaxPayable" to MoneyEngine.unlessZero(houseTaxPayable),
        "landTaxPayable" to MoneyEngine.unlessZero(landTaxPayable),
    )

    companion object {
        /** Loans are taken and repaid NT$300,000 at a time (iOS decision 499). */
        val LOAN_STEP = Money(30_000_000L)

        /** The most the company may owe: NT$15,000,000. */
        val MAXIMUM_LOAN = Money(1_500_000_000L)

        /** The yearly interest, in hundredths of a percent: 5 %, over a banker's year of [INTEREST_YEAR_DAYS] days. */
        const val INTEREST_BASIS_POINTS: Long = 500L
        const val INTEREST_YEAR_DAYS: Long = 360L

        /** Daily profit before tax that is not taxed (NT$300,000), and tax rate on the excess (50 %). */
        val TAX_FREE_PROFIT = Money(30_000_000L)
        const val TAX_PERCENT: Long = 50L

        /** Latest ledger rows kept. */
        const val KEPT_ENTRIES: Int = 50

        /** Two leap calendar years of daily totals kept. */
        const val KEPT_DAYS: Int = 732

        /** Exact Swift `CompanyAccounts.floorDivide(_:_:)` semantics. */
        fun floorDivide(value: Long, divisor: Long): Long {
            if (divisor == 0L) throw ArithmeticException("/ by zero")
            if (value == Long.MIN_VALUE && divisor == -1L) throw ArithmeticException("long overflow")
            val quotient = value / divisor
            return if (value % divisor < 0L) Math.subtractExact(quotient, 1L) else quotient
        }

        private fun highSpeedFareFromJson(json: JsonValue, scale: Long): HighSpeedFare {
            val members = MultiRegionJsonObject(json)
            return HighSpeedFare(
                from = members.long("from"),
                to = members.long("to"),
                fare = MoneyEngine.required(members, "fare", scale),
            )
        }

        private fun termLoanFromJson(json: JsonValue, scale: Long): TermLoan {
            val members = MultiRegionJsonObject(json)
            return TermLoan(
                id = members.long("id"),
                principal = MoneyEngine.required(members, "principal", scale).amount,
                interest = MoneyEngine.required(members, "interest", scale).amount,
                rate = members.long("rate"),
                years = members.long("years"),
                borrowedDay = members.long("borrowedDay"),
            )
        }

        /**
         * Reads the accounts at [scale] (see [MoneyEngine]). Preserves Swift's
         * exact `contains` (rejecting explicit `null`) vs `decodeIfPresent`
         * (accepting `null`) distinction for every field, and validates
         * `depotHours` and `highSpeedFares` on decode.
         */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): CompanyAccounts {
            val members = MultiRegionJsonObject(json)
            val mode: EconomyMode = members.enum("mode")
            val fareRules = if ("fareRules" in members.keys) FareRules.fromJson(members.value("fareRules"), scale) else null
            val fareBaseline =
                if ("fareBaseline" in members.keys) MoneyEngine.required(members, "fareBaseline", scale) else FareRules.DEMAND_BASELINE
            val dayPass = members.optional("dayPass")?.let { MoneyEngine.fromJson(it, scale) }
            val pending = HourlyAccrual.fromJson(members.value("pending"), scale)
            val openedAt = if ("openedAt" in members.keys) GameTime.fromJson(members.value("openedAt")) else null
            val entries = members.list("entries") { LedgerEntry.fromJson(it, scale) }
            val days = members.list("days") { DayAccount.fromJson(it, scale) }
            val loan = MoneyEngine.ifContained(members, "loan", scale)
            val assets = if ("assets" in members.keys) {
                members.list("assets") { AssetRecord.fromJson(it, scale) }
            } else {
                emptyList()
            }
            val capitalDays = if ("capitalDays" in members.keys) {
                members.list("capitalDays") { AssetsEngine.capitalDayFromJson(it, scale) }
            } else {
                emptyList()
            }
            val years = if ("years" in members.keys) {
                members.list("years") { AnnualStatement.fromJson(it, scale) }
            } else {
                emptyList()
            }
            val depotHours = members.optional("depotHours")
                ?.let { MultiRegionJson.list(it, DepotHours::fromJson) }
                .orEmpty()
            val depotHoursValid = depotHours.zipWithNext().all { (a, b) -> a.line < b.line } &&
                depotHours.all { it.weightHours > 0L && it.weightHours <= OperationsEngine.MAXIMUM_HOURLY }
            if (!depotHoursValid) {
                throw MultiRegionDecodingException("Depot hours are positive and capped, once a line, in line order.")
            }
            val highSpeedFares = members.optional("highSpeedFares")
                ?.let { MultiRegionJson.list(it) { item -> highSpeedFareFromJson(item, scale) } }
                .orEmpty()
            if (!HighSpeedFare.isTable(highSpeedFares)) {
                throw MultiRegionDecodingException(
                    "High-speed fares are once a pair of two stations, in pair order, from 0.01 to the highest fare.",
                )
            }
            val termLoans = members.optional("termLoans")
                ?.let { MultiRegionJson.list(it) { item -> termLoanFromJson(item, scale) } }
                .orEmpty()
            val nextTermLoanID = members.optional("nextTermLoanID")?.let(MultiRegionJson::asLong) ?: 1L
            val incomeTaxPayable = MoneyEngine.ifPresent(members, "incomeTaxPayable", scale)
            val houseTaxPayable = MoneyEngine.ifPresent(members, "houseTaxPayable", scale)
            val landTaxPayable = MoneyEngine.ifPresent(members, "landTaxPayable", scale)
            return CompanyAccounts(
                mode = mode,
                fareRules = fareRules,
                fareBaseline = fareBaseline,
                dayPass = dayPass,
                pending = pending,
                openedAt = openedAt,
                entries = entries,
                days = days,
                loan = loan,
                termLoans = termLoans,
                nextTermLoanID = nextTermLoanID,
                assets = assets,
                capitalDays = capitalDays,
                years = years,
                depotHours = depotHours,
                highSpeedFares = highSpeedFares,
                incomeTaxPayable = incomeTaxPayable,
                houseTaxPayable = houseTaxPayable,
                landTaxPayable = landTaxPayable,
            )
        }
    }
}
