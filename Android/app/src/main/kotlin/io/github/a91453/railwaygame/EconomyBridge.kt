package io.github.a91453.railwaygame

/*
 * Decision 2475: the company's books, and setting fares, borrowing, repaying and selling a day pass, through
 * `Sources/GameCoreC/EconomyWriteBridge.swift`. GameCore decides and charges; this reads what it says into the types
 * already here ([LoanQuoteGuard]'s snapshots, [FinanceSummary], [LedgerEntry], [FareRules]) and hands back the terms the
 * player was shown. Every amount is whole cents. Whatever does not read as it should is `null`, never an exception.
 */

/** The members [read] asks for, or `null` when the bytes are not that JSON. */
private fun <T> reading(json: ByteArray?, read: (MultiRegionJsonObject) -> T): T? = try {
    MiniJson.parseObject(json)?.let(::MultiRegionJsonObject)?.takeIf { it.long("schema") == 1L }?.let(read)
} catch (_: MultiRegionDecodingException) {
    null
}

private fun MultiRegionJsonObject.obj(key: String) = MultiRegionJsonObject(value(key))

private fun MultiRegionJsonObject.money(key: String) = Money(long(key))

private fun MultiRegionJsonObject.optionalLong(key: String): Long? = optional(key)?.let(MultiRegionJson::asLong)

private fun MultiRegionJsonObject.credit() = obj("termLoanCredit").let {
    TermLoanCredit(it.long("limit"), it.long("outstanding"), it.int("freeSlots"), it.long("maximumPrincipal"))
}

private fun MultiRegionJsonObject.blocked(): TermLoanBlocked? = when (val why = optional("termLoanBlocked")?.let(MultiRegionJson::asText)) {
    null -> null
    "freePlay" -> TermLoanBlocked.FREE_PLAY
    "full" -> TermLoanBlocked.FULL
    "noCredit" -> TermLoanBlocked.NO_CREDIT
    else -> throw MultiRegionDecodingException("\"$why\" is no reason.")
}

/** The company's books (`rg_world_economy_detail_json`). */
internal data class EconomyDetail(
    val day: Long,
    val clockSeconds: Long,
    val cash: Money,
    val unlimitedFunds: Boolean,
    val mode: EconomyMode,
    val loan: Loan,
    val credit: TermLoanCredit,
    val blocked: TermLoanBlocked?,
    /** The soonest due first. */
    val contracts: List<Contract>,
    /** What trips pay, whether or not the player ever [faresAreSet]. */
    val fares: FareRules,
    val faresAreSet: Boolean,
    /** The fare the city's passengers think fair. */
    val fareBaseline: Money,
    val dayPass: DayPassOffer,
    /** Charged since the last hour was settled: in none of the [reports] yet. */
    val pendingFareRevenue: Money,
    val pendingFareTrips: Long,
    val reports: Map<FinancePeriod, FinanceReport>,
    /** The latest rows kept, in the order written. */
    val ledger: List<LedgerEntry>,
    /** Decision 2518: which of the session's worlds this was read from, as [StationDetail.worldEpoch]; what is pressed on it is for that world. GameCore does not say it; [FinanceWriteDesk] does. */
    val worldEpoch: Long = 0L,
) {
    /** The loan borrowed and repaid at will. */
    data class Loan(
        val owed: Money,
        /** What is borrowed or repaid is whole steps of this. */
        val step: Money,
        val maximum: Money,
        /** A year's interest, in hundredths of a percent, over [yearDays] days. */
        val rateBasisPoints: Long,
        val yearDays: Long,
        /** What is owed costs this every midnight. */
        val dailyInterest: Money,
        /** The next step and the interest it adds a day; `null` when it cannot be borrowed. */
        val next: LoanStepPreview?,
    )

    /** A term loan and what paying it back today costs. */
    data class Contract(val loan: TermLoan, val dueDay: Long, val repayment: TermLoanRepaymentQuote, val shortfall: Money)

    data class DayPassOffer(
        /** `null` while none is sold. */
        val price: Money?,
        /** The price to offer first. */
        val suggestedPrice: Money,
        /** Whether anyone would buy one: a managed company with sights. */
        val isAvailable: Boolean,
        /** Its visits are left out. */
        val today: DayPassDay,
    )

    /** The next step of the loan as shown to the player, for [EconomyCore.borrow]. */
    val loanStepQuote: LoanStepQuoteSnapshot? get() = LoanQuoteGuard.loanStepQuoteSnapshot(day, loan.next, loan.owed.amount)

    /** What [LoanQuoteGuard] reads of the term loans. */
    val termLoanBoard: TermLoanBoardSnapshot
        get() = TermLoanBoardSnapshot(
            contracts = contracts.map {
                TermLoanContract(it.loan.id, it.loan.principal, it.repayment.elapsedDays, it.repayment.interest, it.repayment.total, it.shortfall.amount)
            },
            credit = credit,
            blocked = blocked,
        )

    companion object {
        fun parse(json: ByteArray?): EconomyDetail? = reading(json) { it.read() }

        private fun MultiRegionJsonObject.read(): EconomyDetail {
            val loan = obj("loan")
            val fares = obj("fares")
            val pass = obj("dayPass")
            val pending = obj("pending")
            val reports = obj("reports")
            return EconomyDetail(
                day = long("day"),
                clockSeconds = long("second"),
                cash = money("cash"),
                unlimitedFunds = bool("unlimitedFunds"),
                mode = enum("mode"),
                loan = Loan(
                    owed = loan.money("owed"), step = loan.money("step"), maximum = loan.money("maximum"),
                    rateBasisPoints = loan.long("rateBasisPoints"), yearDays = loan.long("yearDays"), dailyInterest = loan.money("dailyInterest"),
                    next = loan.optional("next")?.let(::MultiRegionJsonObject)?.let { LoanStepPreview(it.long("amount"), it.long("dailyInterest")) },
                ),
                credit = credit(),
                blocked = blocked(),
                contracts = list("termLoans") {
                    val contract = MultiRegionJsonObject(it)
                    val signed = TermLoan.fromJson(contract.value("loan"))
                    Contract(
                        loan = signed,
                        dueDay = contract.long("dueDay"),
                        repayment = TermLoanRepaymentQuote(
                            loan = signed, elapsedDays = contract.long("elapsedDays"), accruedInterest = contract.long("accruedInterest"),
                            penalty = contract.long("penalty"), interest = contract.long("repaymentInterest"),
                        ),
                        shortfall = contract.money("shortfall"),
                    )
                },
                fares = FareRules.fromJson(fares.value("rules")),
                faresAreSet = fares.bool("isSet"),
                fareBaseline = fares.money("baseline"),
                dayPass = DayPassOffer(
                    price = pass.optionalLong("price")?.let(::Money),
                    suggestedPrice = pass.money("suggestedPrice"),
                    isAvailable = pass.bool("isAvailable"),
                    today = DayPassDay(
                        sold = pass.long("sold"), sales = pass.money("sales"), journeyFares = pass.money("journeyFares"),
                        rides = pass.long("rides"), rideFares = pass.money("rideFares"),
                    ),
                ),
                pendingFareRevenue = pending.money("fareRevenue"),
                pendingFareTrips = pending.long("fareTrips"),
                reports = FinancePeriod.entries.associateWith { period ->
                    val report = reports.obj(period.rawValue)
                    FinanceReport(FinanceSummary.fromJson(report.value("current")), FinanceSummary.fromJson(report.value("previous")))
                },
                ledger = list("ledger") { LedgerEntry.fromJson(it) },
            )
        }
    }
}

/** What a term loan of [principal] would be if signed now, for each term offered (`rg_world_term_loan_quotes_json`). */
internal data class TermLoanOffers(
    val day: Long,
    val unlimitedFunds: Boolean,
    val principal: Long,
    val credit: TermLoanCredit,
    val blocked: TermLoanBlocked?,
    /** The number the contract would get: with it, a second tap signs no second one. */
    val contractId: Long,
    /** The shortest term first; none for an amount the bank does not lend. */
    val quotes: List<TermLoanQuote>,
) {
    /** The quote for [years] as shown to the player, for [EconomyCore.takeTermLoan]. */
    fun snapshot(years: Long): TermLoanQuoteSnapshot? = quotes.firstOrNull { it.years == years }?.let { TermLoanQuoteSnapshot(day, it, credit) }

    companion object {
        fun parse(json: ByteArray?): TermLoanOffers? = reading(json) { it.read() }

        private fun MultiRegionJsonObject.read(): TermLoanOffers {
            val principal = long("principal")
            return TermLoanOffers(
                day = long("day"),
                unlimitedFunds = bool("unlimitedFunds"),
                principal = principal,
                credit = credit(),
                blocked = blocked(),
                contractId = long("nextTermLoanId"),
                quotes = list("quotes") {
                    val quote = MultiRegionJsonObject(it)
                    TermLoanQuote(principal, quote.long("years"), quote.long("rate"), quote.long("interest"), quote.long("dueDay"))
                },
            )
        }
    }
}

/** What became of a command; the world changed only on [DONE]. */
internal enum class EconomyAnswer(val status: Int) {
    DONE(GameCoreNative.STATUS_OK),
    INSUFFICIENT_FUNDS(GameCoreNative.STATUS_INSUFFICIENT_FUNDS),

    /** No such term loan is owed any more. */
    GONE(GameCoreNative.STATUS_INVALID_TARGET),

    /** The terms shown are no longer so: read them again, and [LoanQuoteGuard] says what changed. */
    STALE_QUOTE(GameCoreNative.STATUS_STALE_QUOTE),

    /** Not a fare, price, amount or term GameCore takes, or more than the bank lends now. */
    INVALID_AMOUNT(GameCoreNative.STATUS_INVALID_AMOUNT),
    NEEDS_MANAGEMENT(GameCoreNative.STATUS_NEEDS_MANAGEMENT),
    NEEDS_LIMITED_FUNDS(GameCoreNative.STATUS_NEEDS_LIMITED_FUNDS),
    FAILED(GameCoreNative.STATUS_FAILED),
    ;

    companion object {
        fun of(status: Int): EconomyAnswer = entries.firstOrNull { it.status == status } ?: FAILED
    }
}

/** What GameCore is asked of the company's money, on a world's handle and only on the thread that keeps the world. */
internal interface EconomyCore {
    fun detail(world: Long): EconomyDetail?

    /** [principal] in cents, whole [LoanQuoteGuard.LOAN_STEP]s. */
    fun termLoanOffers(world: Long, principal: Long): TermLoanOffers?

    fun setFares(world: Long, rules: FareRules): EconomyAnswer

    /** Sells a day pass at [price], or stops with `null`. */
    fun setDayPass(world: Long, price: Money?): EconomyAnswer

    fun borrow(world: Long, shown: LoanStepQuoteSnapshot): EconomyAnswer

    /** Repays [amount] of the loan, of which the player was shown [shownOwed] owed. */
    fun repay(world: Long, amount: Money, shownOwed: Money): EconomyAnswer

    /** Signs [shown] as contract [contractId] ([TermLoanOffers.contractId]). */
    fun takeTermLoan(world: Long, shown: TermLoanQuoteSnapshot, contractId: Long): EconomyAnswer

    fun repayTermLoan(world: Long, shown: TermLoanRepaymentSnapshot): EconomyAnswer
}

/** The nine functions themselves. */
internal object EconomyBridge : EconomyCore {
    override fun detail(world: Long): EconomyDetail? = EconomyDetail.parse(GameCoreNative.economyDetailJson(world))

    override fun termLoanOffers(world: Long, principal: Long): TermLoanOffers? = TermLoanOffers.parse(GameCoreNative.termLoanQuotesJson(world, principal))

    override fun setFares(world: Long, rules: FareRules): EconomyAnswer = EconomyAnswer.of(
        when (rules) {
            is FareRules.Flat -> GameCoreNative.setFlatFare(world, rules.fare.amount)
            is FareRules.Distance -> GameCoreNative.setDistanceFares(world, packed(rules.bands))
        },
    )

    /** The steps as `rg_world_set_distance_fares` takes them. */
    fun packed(bands: List<FareBand>): LongArray =
        bands.flatMap { listOf(it.fromMeters, it.toMeters ?: GameCoreNative.FARE_BAND_OPEN_END, it.fare.amount) }.toLongArray()

    override fun setDayPass(world: Long, price: Money?): EconomyAnswer =
        EconomyAnswer.of(GameCoreNative.setDayPass(world, onSale = price != null, price = price?.amount ?: 0L))

    override fun borrow(world: Long, shown: LoanStepQuoteSnapshot): EconomyAnswer =
        EconomyAnswer.of(GameCoreNative.borrowLoan(world, shown.amount, shown.currentLoan, shown.dailyInterest))

    override fun repay(world: Long, amount: Money, shownOwed: Money): EconomyAnswer =
        EconomyAnswer.of(GameCoreNative.repayLoan(world, amount.amount, shownOwed.amount))

    override fun takeTermLoan(world: Long, shown: TermLoanQuoteSnapshot, contractId: Long): EconomyAnswer =
        EconomyAnswer.of(GameCoreNative.takeTermLoan(world, shown.principal, shown.years, contractId, shown.rate, shown.interest, shown.dueDay))

    override fun repayTermLoan(world: Long, shown: TermLoanRepaymentSnapshot): EconomyAnswer =
        EconomyAnswer.of(GameCoreNative.repayTermLoan(world, shown.loanId, shown.elapsedDays, shown.interest))
}
