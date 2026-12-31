package io.github.a91453.railwaygame

/*
 * Decision 2182 (iOS decision 183): integration bridge over decision 2164's
 * complete 1:1 port of `Economy/Requests.swift` ([CityRequestsEngine],
 * [CityRequests], [CityRequest], [CityRequestKind], [CityRequestResult]).
 *
 * Rather than duplicating declarations already in `CityRequestsEngine.kt`,
 * this file connects [CityRequestsEngine] to the types completed in decisions
 * 2161, 2174 and 2182: [GameError] / [GameErrorOutcome], [CompanyAccounts] /
 * [LedgerEntry], [CityLand] and [OperationsEngine]. Pure values only; GameCore
 * remains the one authority for a world. Change iOS first: the tests read the
 * Swift source.
 */

/** A world slice combining city requests with [CompanyAccounts] and [CityLand]. */
internal data class RequestsWorld(
    val requests: CityRequests? = null,
    val economy: GameEconomy = GameEconomy(Money.ZERO),
    val accounts: CompanyAccounts = CompanyAccounts(),
    val clock: GameTime = GameTime.ZERO,
    val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
    val stations: List<CityRequestsStation> = emptyList(),
    val lines: List<CityRequestsLine> = emptyList(),
    val land: CityLand = CityLand(),
    val shortOfMaterials: List<Long>? = null,
    val sights: List<CityRequestsSight>? = null,
) {
    /** Projects into decision 2164's [CityRequestsWorld], reusing all rules without duplication. */
    fun toCityRequestsWorld(): CityRequestsWorld = CityRequestsWorld(
        requests = requests,
        economy = economy,
        clock = clock,
        bounds = bounds,
        stations = stations,
        lines = lines,
        land = land.cells.map { cell ->
            CityLandCell(
                row = Math.toIntExact(cell.row),
                column = Math.toIntExact(cell.column),
                use = LandEngine.cityUse(cell.use),
                residents = cell.residents,
                jobs = cell.jobs,
                coverage = cell.coverage,
            )
        },
        days = accounts.days.map { GameGoalDay(day = it.day, fareTrips = it.fareTrips) },
        shortOfMaterials = shortOfMaterials,
        sights = sights,
    )
}

/** The world after a midnight judgment, and the full [LedgerEntry] written (if a monthly subsidy was paid). */
internal data class RequestsMidnight(
    val world: RequestsWorld,
    val entry: LedgerEntry?,
)

/**
 * Facade bridging decision 2164's [CityRequestsEngine] with [GameErrorOutcome],
 * [CompanyAccounts], [LedgerEntry] and [OperationsEngine].
 */
internal object RequestsEngine {
    /** Maps decision 2164's [CityRequestsOutcome] to decision 2174's [GameErrorOutcome]. */
    fun toGameErrorOutcome(outcome: CityRequestsOutcome): GameErrorOutcome<CityRequestsWorld> = when (outcome) {
        is CityRequestsOutcome.Done -> GameErrorOutcome.Done(outcome.world)
        CityRequestsOutcome.NotEnabled -> GameErrorOutcome.Refused(GameError.CityRequestsNotEnabled)
        is CityRequestsOutcome.UnknownRequest -> GameErrorOutcome.Refused(GameError.UnknownCityRequest(outcome.id))
        is CityRequestsOutcome.LimitReached -> GameErrorOutcome.Refused(GameError.CityRequestLimitReached(outcome.limit))
    }

    /** Converts a [CityRequestsLedgerRow] into a full [LedgerEntry] (`monthlySubsidy` / `subsidy`). */
    fun toLedgerEntry(row: CityRequestsLedgerRow): LedgerEntry = LedgerEntry(
        kind = LedgerEntry.Kind.MONTHLY_SUBSIDY,
        time = row.time,
        amount = row.amount,
        breakdown = listOf(LedgerLine(item = LedgerItem.SUBSIDY, amount = row.amount)),
    )

    // region Commands

    /** Turns the city's requests on from [seed] (reading `bestDayTrips` from [CompanyAccounts.days]) or off with `null`. */
    fun setCityRequests(world: RequestsWorld, seed: UInt?): RequestsWorld {
        val next = CityRequestsEngine.setCityRequests(world.toCityRequestsWorld(), seed)
        return world.copy(requests = next.requests)
    }

    /** Takes on offer [id], returning [GameErrorOutcome] on refusal. */
    fun acceptRequest(world: RequestsWorld, id: Long): GameErrorOutcome<RequestsWorld> =
        when (val outcome = toGameErrorOutcome(CityRequestsEngine.acceptRequest(world.toCityRequestsWorld(), id))) {
            is GameErrorOutcome.Done -> GameErrorOutcome.Done(world.copy(requests = outcome.value.requests))
            is GameErrorOutcome.Refused -> outcome
        }

    /** Turns down offer [id] or gives up active request [id], returning [GameErrorOutcome] on refusal. */
    fun declineRequest(world: RequestsWorld, id: Long): GameErrorOutcome<RequestsWorld> =
        when (val outcome = toGameErrorOutcome(CityRequestsEngine.declineRequest(world.toCityRequestsWorld(), id))) {
            is GameErrorOutcome.Done -> GameErrorOutcome.Done(world.copy(requests = outcome.value.requests))
            is GameErrorOutcome.Refused -> outcome
        }

    // endregion

    // region Queries and counting

    fun cityRequest(world: RequestsWorld, id: Long): CityRequest? =
        CityRequestsEngine.cityRequest(world.toCityRequestsWorld(), id)

    fun location(world: RequestsWorld, request: CityRequest): CatalogPlanPoint? =
        CityRequestsEngine.location(world.toCityRequestsWorld(), request)?.let { CatalogPlanPoint(it.x, it.y) }

    fun isServedStation(world: RequestsWorld, id: Long): Boolean =
        CityRequestsEngine.isServedStation(world.toCityRequestsWorld(), id)

    fun measure(world: RequestsWorld, request: CityRequest): Long =
        CityRequestsEngine.measure(world.toCityRequestsWorld(), request)

    fun countRequestCall(world: RequestsWorld, station: Long): RequestsWorld =
        world.copy(requests = CityRequestsEngine.countRequestCall(world.toCityRequestsWorld(), station).requests)

    fun forgetEarlierRequestCalls(world: RequestsWorld, lastOpened: GameTime?): RequestsWorld =
        world.copy(requests = CityRequestsEngine.forgetEarlierRequestCalls(world.toCityRequestsWorld(), lastOpened).requests)

    fun countRequestMaterials(world: RequestsWorld, tons: Long, station: Long): RequestsWorld =
        world.copy(requests = CityRequestsEngine.countRequestMaterials(world.toCityRequestsWorld(), tons, station).requests)

    fun drawCityRequests(world: RequestsWorld, month: Long, day: Long): RequestsWorld =
        world.copy(requests = CityRequestsEngine.drawCityRequests(world.toCityRequestsWorld(), month, day).requests)

    fun largestUnservedSettlement(world: RequestsWorld, avoiding: List<CatalogPlanPoint>): CityRequestsSettlement? =
        CityRequestsEngine.largestUnservedSettlement(
            world.toCityRequestsWorld(),
            avoiding.map { CityPlanPoint(it.x, it.y) },
        )

    fun problem(world: RequestsWorld): String? =
        CityRequestsEngine.problem(world.toCityRequestsWorld())

    // endregion

    // region Midnight settlement integrated with CompanyAccounts

    /**
     * Judges the requests in hand at the end of day [endingWith], pays any owed
     * monthly subsidy on the first of the next month directly into
     * [RequestsWorld.accounts] and [RequestsWorld.economy] (matching
     * `GameWorld.write(_:day:)`), and draws the next month's offers.
     */
    fun judgeCityRequests(world: RequestsWorld, endingWith: Long, time: GameTime): RequestsMidnight {
        val midnight = CityRequestsEngine.judgeCityRequests(world.toCityRequestsWorld(), endingWith, time)
        val entry = midnight.row?.let(::toLedgerEntry)
        val nextAccounts = if (entry != null) world.accounts.recording(entry, day = endingWith) else world.accounts
        return RequestsMidnight(
            world = world.copy(
                requests = midnight.world.requests,
                economy = midnight.world.economy,
                accounts = nextAccounts,
            ),
            entry = entry,
        )
    }

    // endregion
}
