package io.github.a91453.railwaygame

/*
 * Decision 2192 (Android port of decisions 315, 400, 499, 528, 828, 993, 1270
 * and 1800): real railway line and bus route acquisitions, state-track access
 * and kilometre fares, monthly line fees, track left on removal and split
 * propagation, and strict save JSON coding — a 1:1 port of
 * `Sources/GameCore/Railway/LineAcquisition.swift`.
 *
 * Pure values, whole numbers only: all world mutations take an immutable
 * [WorldSnapshot] and return a new snapshot or [GameError]. All new types are
 * nested inside [LineAcquisitionEngine] to guarantee zero top-level symbol
 * collisions. GameCore remains the sole authority for a running game; change
 * iOS first (tests lock the Swift source).
 */

/** Real-line and bus-route acquisition rules (`LineAcquisition.swift`). */
internal object LineAcquisitionEngine {
    /** Decision 993: the largest monthly fee a line bought may pay (NT$100,000,000,000 in cents). */
    val MAXIMUM_MONTHLY_FEE: Money = Money(10_000_000_000_000L)

    /** The most riders a day a bought line is paid for (decision 400). */
    const val MAXIMUM_DAILY_RIDERS: Long = 2_000_000L

    /** What a bought branch line costs for each daily rider: NT$30,000 in cents (decisions 315 and 499). */
    val VALUE_PER_DAILY_RIDER: Money = Money(3_000_000L)

    /** The longest real line name kept. */
    const val MAXIMUM_NAME_LENGTH: Int = 64

    /** Bought before 04:00 runs that day's timetable; from 04:00 on runs the next day's. */
    const val SAME_DAY_CUTOFF: Long = 4L * 3_600L

    /** Decision 828: state-track access share in thousandths (1%). */
    const val STATE_TRACK_ACCESS_PERMILLE: Long = 10L

    /** Decision 828: state-track kilometre fare in cents (NT$5/km). */
    const val STATE_TRACK_CENTS_PER_KILOMETRE: Long = 500L

    /** What was bought (`LineAcquisition.Kind`). */
    enum class Kind(override val rawValue: String) : MultiRegionRawValue {
        RAILWAY("railway"),
        BUS("bus"),
        ;

        companion object {
            fun fromJson(json: JsonValue): Kind = MultiRegionJson.asEnum(json)
        }
    }

    /** Kind of railway bought, setting its cost per daily rider (`LineAcquisition.Tier`, decision 400). */
    enum class Tier(override val rawValue: String) : MultiRegionRawValue {
        BRANCH("branch"),
        LIGHT_RAIL("lightRail"),
        METRO("metro"),
        ;

        val valuePerDailyRider: Money
            get() = when (this) {
                BRANCH -> VALUE_PER_DAILY_RIDER
                LIGHT_RAIL -> Money(21_000L)
                METRO -> Money(30_000L)
            }

        companion object {
            fun fromJson(json: JsonValue): Tier = MultiRegionJson.asEnum(json)
        }
    }

    /**
     * Decision 828: the kilometre fare of a trip [squaredDistance] (world units
     * squared) riding a line on the state's track, in whole dollars rounded
     * half up (`LineAcquisition.stateTrackFare(squaredDistance:)`).
     */
    fun stateTrackFare(squaredDistance: Long): Money {
        val units = FixedPoint.squareRoot(maxOf(0L, squaredDistance))
        // units / 64,000 kilometres * 500 / 100 dollars.
        val dollars = Math.addExact(Math.multiplyExact(units, STATE_TRACK_CENTS_PER_KILOMETRE), 3_200_000L) / 6_400_000L
        return Money(Math.multiplyExact(dollars, 100L))
    }

    /** What a line of [tier] carrying [riders] a day costs (`LineAcquisition.value(ofDailyRiders:tier:)`). */
    fun value(dailyRiders: Long, tier: Tier = Tier.BRANCH): Money =
        Money(Math.multiplyExact(dailyRiders, tier.valuePerDailyRider.amount))

    /**
     * The first day whose runs a line bought at [time] runs: same day before
     * [SAME_DAY_CUTOFF], next day from [SAME_DAY_CUTOFF] on
     * (`LineAcquisition.firstServiceDay(at:)`).
     */
    fun firstServiceDay(at: GameTime): Long {
        val day = GameTime.floorDivide(at.seconds, GameTime.SECONDS_PER_DAY)
        val secondOfDay = Math.subtractExact(at.seconds, Math.multiplyExact(day, GameTime.SECONDS_PER_DAY))
        return if (secondOfDay < SAME_DAY_CUTOFF) day else Math.addExact(day, 1L)
    }

    /** A real line or bus route bought by the company (`LineAcquisition`). */
    @ConsistentCopyVisibility
    data class LineAcquisition internal constructor(
        val kind: Kind,
        val realLine: String,
        val line: Long?,
        val busRoute: Long?,
        val day: Long,
        val value: Money,
        val track: List<TrackEdgeID>? = null,
        val stateTrack: Boolean = false,
        val monthlyFee: Money = Money.ZERO,
        val firstServiceDay: Long? = null,
    ) : MultiRegionEncodable {
        /** Decision 1270: the first day whose runs the line runs (`LineAcquisition.opens`). */
        val opens: Long get() = firstServiceDay ?: day

        /** Decision 993: one thirtieth of [monthlyFee] in whole dollars, rounded half up (`LineAcquisition.dailyFee`). */
        val dailyFee: Money
            get() = Money(
                Math.multiplyExact(
                    Math.addExact(Math.multiplyExact(monthlyFee.amount / 100L, 2L), 30L) / 60L,
                    100L,
                ),
            )

        /** Returns this purchase with its track updated by [change] (`LineAcquisition.splitting(track:)`). */
        fun splitting(change: (List<TrackEdgeID>) -> List<TrackEdgeID>): LineAcquisition =
            copy(track = track?.let(change))

        /** Whether the purchase record is internally well formed (`LineAcquisition.isValid`). */
        val isValid: Boolean
            get() = realLine.isNotEmpty() &&
                GoalsEngine.characterCount(realLine) <= MAXIMUM_NAME_LENGTH &&
                day >= 0L &&
                value >= Money.ZERO &&
                ((kind == Kind.RAILWAY) == (line != null)) &&
                ((kind == Kind.BUS) == (busRoute != null)) &&
                (kind == Kind.RAILWAY || (track == null && !stateTrack && monthlyFee == Money.ZERO && firstServiceDay == null)) &&
                (firstServiceDay == null || firstServiceDay > day) &&
                monthlyFee >= Money.ZERO &&
                monthlyFee <= MAXIMUM_MONTHLY_FEE &&
                monthlyFee.amount % 100L == 0L &&
                (track == null || (track.isNotEmpty() && track.toSet().size == track.size))

        /**
         * Encodes with Swift's exact omissions: `"kind"` only when not railway,
         * `"stateTrack"` only when true, `"monthlyFee"` only when > 0, and
         * optional fields only when non-null (`LineAcquisition.encode(to:)`).
         */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "kind" to if (kind != Kind.RAILWAY) kind.toJson() else null,
            "realLine" to MultiRegionJson.text(realLine),
            "line" to line?.let(MultiRegionJson::number),
            "busRoute" to busRoute?.let(MultiRegionJson::number),
            "day" to MultiRegionJson.number(day),
            "value" to value.toJson(),
            "track" to track?.let { edges -> MultiRegionJson.numbers(edges.mapNotNull { it.networkNumber }) },
            "stateTrack" to if (stateTrack) JsonValue.Bool(true) else null,
            "monthlyFee" to if (monthlyFee > Money.ZERO) monthlyFee.toJson() else null,
            "firstServiceDay" to firstServiceDay?.let(MultiRegionJson::number),
        )

        companion object {
            /**
             * Constructs a railway acquisition (`LineAcquisition.init(realLine:line:...)`),
             * normalizing [firstServiceDay] to `null` unless strictly after [day].
             */
            fun railway(
                realLine: String,
                line: Long,
                day: Long,
                value: Money,
                track: List<TrackEdgeID>? = null,
                stateTrack: Boolean = false,
                monthlyFee: Money = Money.ZERO,
                firstServiceDay: Long? = null,
            ): LineAcquisition = LineAcquisition(
                kind = Kind.RAILWAY,
                realLine = realLine,
                line = line,
                busRoute = null,
                day = day,
                value = value,
                track = track,
                stateTrack = stateTrack,
                monthlyFee = monthlyFee,
                firstServiceDay = firstServiceDay?.takeIf { it > day },
            )

            /** Constructs a bus route acquisition (`LineAcquisition.init(realLine:busRoute:...)`). */
            fun bus(
                realLine: String,
                busRoute: Long,
                day: Long,
                value: Money,
            ): LineAcquisition = LineAcquisition(
                kind = Kind.BUS,
                realLine = realLine,
                line = null,
                busRoute = busRoute,
                day = day,
                value = value,
                track = null,
                stateTrack = false,
                monthlyFee = Money.ZERO,
                firstServiceDay = null,
            )

            /** Decodes a purchase with Swift's exact `decodeIfPresent` rules (`LineAcquisition.init(from:)`). */
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): LineAcquisition {
                val container = MultiRegionJsonObject(json)
                val kind = container.optional("kind")?.let { MultiRegionJson.asEnum<Kind>(it) } ?: Kind.RAILWAY
                val realLine = container.text("realLine")
                val line = if (kind == Kind.RAILWAY) container.long("line") else null
                val busRoute = if (kind == Kind.BUS) container.long("busRoute") else null
                val day = container.long("day")
                val value = MoneyEngine.required(container, "value", scale)
                val track = container.optional("track")?.let { arr ->
                    MultiRegionJson.list(arr, MultiRegionJson::asLong).map(TrackEdgeID::edge)
                }
                val stateTrack = container.optional("stateTrack")?.let { v ->
                    (v as? JsonValue.Bool ?: throw MultiRegionDecodingException("\"stateTrack\" is not true or false.")).value
                } ?: false
                val monthlyFee = MoneyEngine.ifPresent(container, "monthlyFee", scale)
                val firstServiceDay = container.optional("firstServiceDay")?.let(MultiRegionJson::asLong)
                val parsed = LineAcquisition(
                    kind = kind,
                    realLine = realLine,
                    line = line,
                    busRoute = busRoute,
                    day = day,
                    value = value,
                    track = track,
                    stateTrack = stateTrack,
                    monthlyFee = monthlyFee,
                    firstServiceDay = firstServiceDay,
                )
                if (!parsed.isValid) {
                    throw MultiRegionDecodingException("A line bought has a name, a day and a value of at least 0.")
                }
                return parsed
            }

            fun fromJson(text: String, scale: Long = MoneyEngine.DECODING_SCALE): LineAcquisition =
                fromJson(MultiRegionJson.parse(text), scale)
        }
    }

    /** Decision 528: track a bought real line laid and left behind when removed (`LeftTrack`). */
    data class LeftTrack(
        val realLine: String,
        val edges: List<TrackEdgeID>,
    ) : MultiRegionEncodable {
        val isValid: Boolean
            get() = realLine.isNotEmpty() &&
                GoalsEngine.characterCount(realLine) <= MAXIMUM_NAME_LENGTH &&
                edges.isNotEmpty() &&
                edges.toSet().size == edges.size

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "realLine" to MultiRegionJson.text(realLine),
            "edges" to MultiRegionJson.numbers(edges.mapNotNull { it.networkNumber }),
        )

        companion object {
            fun fromJson(json: JsonValue): LeftTrack {
                val container = MultiRegionJsonObject(json)
                val left = LeftTrack(
                    realLine = container.text("realLine"),
                    edges = container.longs("edges").map(TrackEdgeID::edge),
                )
                if (!left.isValid) {
                    throw MultiRegionDecodingException("Track left has a line's name and its edges, each once.")
                }
                return left
            }

            fun fromJson(text: String): LeftTrack = fromJson(MultiRegionJson.parse(text))
        }
    }

    /** What [LineAcquisitionEngine] reads and updates of a line (`ServiceLine`). */
    data class LineSnapshot(
        val id: Long,
        val runCount: Int,
        val runDays: List<Long?> = List(runCount) { null },
    )

    /** What [layStateTrack] reads of a placed company building (`PlacedBuilding`). */
    data class PlacedBuildingSnapshot(
        val id: Long,
        val demolitionCost: Money,
        val misbuildRefund: Money? = null,
    )

    /** World snapshot read and transformed by [LineAcquisitionEngine] (`GameWorld`). */
    data class WorldSnapshot(
        val now: GameTime = GameTime.ZERO,
        val economy: GameEconomy = GameEconomy(Money.ZERO),
        val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        val accounts: CompanyAccounts = CompanyAccounts(),
        val lineAccounts: LineAccounts? = null,
        val lines: List<LineSnapshot> = emptyList(),
        val lineIDsHandedOut: Long = 1L,
        val nextBusRouteID: Long = 1L,
        val standingEdges: Set<TrackEdgeID> = emptySet(),
        val nextEdgeNumber: Long = 1L,
        val placedBuildings: List<PlacedBuildingSnapshot> = emptyList(),
        val acquisitions: List<LineAcquisition> = emptyList(),
        val leftTrack: List<LeftTrack> = emptyList(),
    )

    /** Outcome of [recordLineAcquisition]. */
    sealed interface RecordResult {
        data class Ok(val world: WorldSnapshot) : RecordResult
        data class Failed(val error: GameError) : RecordResult
    }

    /** Outcome of [layStateTrack]: even when [error] is non-null, [world] keeps what [body] built (and deferred cleanup ran). */
    data class LayStateTrackResult(
        val world: WorldSnapshot,
        val error: GameError? = null,
    )

    /** Outcome of the `body` callback passed to [layStateTrack]. */
    sealed interface BodyOutcome {
        data class Ok(val world: WorldSnapshot) : BodyOutcome
        data class Failed(val world: WorldSnapshot, val error: GameError) : BodyOutcome
    }

    /**
     * Records that line [lineId] is real line [realLine], bought
     * (`GameWorld.recordLineAcquisition(line:realLine:dailyRiders:tier:track:stateTrack:monthlyFee:)`).
     */
    fun recordLineAcquisition(
        world: WorldSnapshot,
        lineId: Long,
        realLine: String,
        dailyRiders: Long,
        tier: Tier = Tier.BRANCH,
        track: List<TrackEdgeID>? = null,
        stateTrack: Boolean = false,
        monthlyFee: Money = Money.ZERO,
    ): RecordResult {
        val index = world.lines.indexOfFirst { it.id == lineId }
        if (index < 0) return RecordResult.Failed(GameError.UnknownLine(lineId))
        if (world.acquisitions.any { it.realLine == realLine || it.line == lineId }) {
            return RecordResult.Failed(GameError.LineAlreadyAcquired)
        }
        val line = world.lines[index]
        val trackValid = track == null || (
            track.isNotEmpty() &&
                track.toSet().size == track.size &&
                track.all { it in world.standingEdges }
            )
        if (realLine.isEmpty() ||
            GoalsEngine.characterCount(realLine) > MAXIMUM_NAME_LENGTH ||
            dailyRiders !in 0L..MAXIMUM_DAILY_RIDERS ||
            monthlyFee < Money.ZERO ||
            monthlyFee > MAXIMUM_MONTHLY_FEE ||
            monthlyFee.amount % 100L != 0L ||
            line.runCount == 0 ||
            !line.runDays.all { it == null } ||
            !trackValid
        ) {
            return RecordResult.Failed(GameError.InvalidAcquisition)
        }
        val cost = world.ruleModifiers.constructionCost(value(dailyRiders, tier))
        val spentEconomy = when (val spent = world.economy.spend(cost)) {
            is GameEconSpendOutcome.Done -> spent.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return RecordResult.Failed(GameError.InsufficientFunds(required = spent.required, available = spent.available))
        }
        val firstDay = firstServiceDay(at = world.now)
        val lastDayDone = Math.subtractExact(firstDay, 1L)
        val newRunDays = List(line.runCount) { if (lastDayDone >= 0L) lastDayDone else null }
        val updatedLines = world.lines.mapIndexed { i, item ->
            if (i == index) item.copy(runDays = newRunDays) else item
        }
        val purchase = LineAcquisition.railway(
            realLine = realLine,
            line = lineId,
            day = dayIndex(world.now),
            value = cost,
            track = track,
            stateTrack = stateTrack,
            monthlyFee = monthlyFee,
            firstServiceDay = firstDay,
        )
        val updatedAccounts = acquireAsset(
            accounts = world.accounts,
            now = world.now,
            kind = BuildingSaleAssetKind.ACQUIRED_LINE,
            owner = lineId,
            cost = cost,
        )
        val updatedLeftTrack = world.leftTrack.mapNotNull { left ->
            val standing = left.edges.filter { it in world.standingEdges }
            if (left.realLine == realLine || standing.isEmpty()) null else LeftTrack(left.realLine, standing)
        }
        return RecordResult.Ok(
            world.copy(
                economy = spentEconomy,
                accounts = updatedAccounts,
                lines = updatedLines,
                acquisitions = world.acquisitions + purchase,
                leftTrack = updatedLeftTrack,
            ),
        )
    }

    /**
     * Decision 828: runs [body] laying track of a state-track line at the
     * state's cost, removing newly laid track asset records and capital
     * spending on exit while settling cleared company buildings' net fees
     * (`GameWorld.layStateTrack(_:)`).
     */
    fun layStateTrack(
        world: WorldSnapshot,
        body: (WorldSnapshot) -> BodyOutcome,
    ): LayStateTrackResult {
        val unlimited = world.economy.unlimitedFunds
        val firstEdge = world.nextEdgeNumber
        val clearing = world.placedBuildings.map { building ->
            building.id to ((building.misbuildRefund ?: Money.ZERO) - building.demolitionCost)
        }
        val prepared = world.copy(economy = world.economy.copy(unlimitedFunds = true))
        val (afterBody, error) = when (val outcome = body(prepared)) {
            is BodyOutcome.Ok -> outcome.world to null
            is BodyOutcome.Failed -> outcome.world to outcome.error
        }
        var laid = Money.ZERO
        val keptAssets = ArrayList<AssetRecord>(afterBody.accounts.assets.size)
        for (record in afterBody.accounts.assets) {
            if (record.kind == BuildingSaleAssetKind.TRACK && record.owner >= firstEdge) {
                laid += record.cost
            } else {
                keptAssets += record
            }
        }
        var accounts = afterBody.accounts.copy(assets = keptAssets)
        if (laid > Money.ZERO) {
            accounts = bookCapital(accounts, dayIndex(afterBody.now)) { day ->
                day.copy(capitalSpending = day.capitalSpending - laid)
            }
        }
        val left = afterBody.placedBuildings.mapTo(HashSet()) { it.id }
        var net = Money.ZERO
        for ((id, delta) in clearing) {
            if (id !in left) net += delta
        }
        val restoredEconomy = afterBody.economy.copy(unlimitedFunds = unlimited).settled(net)
        return LayStateTrackResult(
            world = afterBody.copy(economy = restoredEconomy, accounts = accounts),
            error = error,
        )
    }

    /**
     * Decision 993: settles daily line fees for all bought lines with a
     * positive monthly fee (`GameWorld.settleLineFees(day:time:)`).
     */
    fun settleLineFees(world: WorldSnapshot, day: Long, time: GameTime): WorldSnapshot {
        var total = Money.ZERO
        var lineAccounts = world.lineAccounts
        for (bought in world.acquisitions) {
            if (bought.monthlyFee <= Money.ZERO) continue
            val id = bought.line ?: continue
            if (world.lines.none { it.id == id }) continue
            val fee = world.ruleModifiers.otherCost(bought.dailyFee)
            if (fee <= Money.ZERO) continue
            total += fee
            if (lineAccounts != null) {
                lineAccounts = lineAccounts.update(id) { records ->
                    records.record(LineTally(maintenanceCost = fee), day = day)
                }
            }
        }
        if (total <= Money.ZERO) {
            return world.copy(lineAccounts = lineAccounts)
        }
        val negative = Money.ZERO - total
        val entry = LedgerEntry(
            kind = LedgerEntry.Kind.DAILY_LINE_FEE,
            time = time,
            amount = negative,
            breakdown = listOf(LedgerLine(item = LedgerItem.LINE_FEE, amount = negative)),
        )
        return world.copy(
            economy = world.economy.settled(entry.amount),
            accounts = world.accounts.recording(entry, day = day),
            lineAccounts = lineAccounts,
        )
    }

    /** Whether line [lineId] was bought on the state's track (`GameWorld.runsOnStateTrack(_:)`, decision 828). */
    fun runsOnStateTrack(world: WorldSnapshot, lineId: Long): Boolean =
        world.acquisitions.any { it.stateTrack && it.line == lineId }

    /**
     * Decision 528: drops the purchase line [lineId] runs and records its still-
     * standing track as [LeftTrack] (`GameWorld.forgetAcquisition(ofLine:)`).
     */
    fun forgetAcquisition(world: WorldSnapshot, lineId: Long): WorldSnapshot {
        val index = world.acquisitions.indexOfFirst { it.line == lineId }
        if (index < 0) return world
        val bought = world.acquisitions[index]
        val nextAcquisitions = world.acquisitions.toMutableList().apply { removeAt(index) }
        val standing = bought.track.orEmpty().filter { it in world.standingEdges }
        val nextLeft = world.leftTrack.filterTo(ArrayList()) { it.realLine != bought.realLine }
        if (standing.isNotEmpty()) {
            nextLeft += LeftTrack(realLine = bought.realLine, edges = standing)
        }
        return world.copy(acquisitions = nextAcquisitions, leftTrack = nextLeft)
    }

    /**
     * Decision 528: replaces split edge [id] with [first] and [second] in both
     * `acquisitions` and `leftTrack` (`GameWorld.splitAcquiredTrack(_:into:_:)`).
     */
    fun splitAcquiredTrack(
        world: WorldSnapshot,
        id: TrackEdgeID,
        first: TrackEdgeID,
        second: TrackEdgeID,
    ): WorldSnapshot {
        fun split(edges: List<TrackEdgeID>): List<TrackEdgeID> =
            edges.flatMap { if (it == id) listOf(first, second) else listOf(it) }
        val nextAcquisitions = world.acquisitions.map { bought ->
            if (bought.track?.contains(id) == true) bought.splitting(::split) else bought
        }
        val nextLeft = world.leftTrack.map { left ->
            if (id in left.edges) LeftTrack(left.realLine, split(left.edges)) else left
        }
        return world.copy(acquisitions = nextAcquisitions, leftTrack = nextLeft)
    }

    /** Decision 528: standing track left behind by [realLine] (`GameWorld.trackLeft(by:)`). */
    fun trackLeft(world: WorldSnapshot, realLine: String): List<TrackEdgeID> =
        world.leftTrack.firstOrNull { it.realLine == realLine }?.edges.orEmpty().filter { it in world.standingEdges }

    /** The purchase of [realLine], or `null` if not bought (`GameWorld.acquisition(of:)`). */
    fun acquisition(world: WorldSnapshot, realLine: String): LineAcquisition? =
        world.acquisitions.firstOrNull { it.realLine == realLine }

    /**
     * Save/world invariant check for acquisitions and left track
     * (`GameWorld.acquisitionsProblem()`).
     */
    fun acquisitionsProblem(world: WorldSnapshot): String? {
        val allWellFormed = world.acquisitions.all {
            it.isValid &&
                (it.line == null || it.line in 1L until world.lineIDsHandedOut) &&
                (it.busRoute == null || it.busRoute in 1L until world.nextBusRouteID)
        }
        val uniqueNames = world.acquisitions.mapTo(HashSet()) { it.realLine }.size == world.acquisitions.size
        val uniqueLines = world.acquisitions.mapNotNullTo(HashSet()) { it.line }.size ==
            world.acquisitions.count { it.kind == Kind.RAILWAY }
        val uniqueBusRoutes = world.acquisitions.mapNotNullTo(HashSet()) { it.busRoute }.size ==
            world.acquisitions.count { it.kind == Kind.BUS }
        if (!allWellFormed || !uniqueNames || !uniqueLines || !uniqueBusRoutes) {
            return "Each line or bus route bought is well formed, a number handed out, and bought once."
        }
        val edgesHandedOut = world.nextEdgeNumber
        fun handedOut(edges: List<TrackEdgeID>): Boolean =
            edges.all { (it.networkNumber ?: 0L) in 1L until edgesHandedOut }
        val acquiredNames = world.acquisitions.mapTo(HashSet()) { it.realLine }
        val leftValid = world.leftTrack.all { left ->
            left.isValid && handedOut(left.edges) && left.realLine !in acquiredNames
        }
        val uniqueLeftNames = world.leftTrack.mapTo(HashSet()) { it.realLine }.size == world.leftTrack.size
        if (!world.acquisitions.all { handedOut(it.track.orEmpty()) } || !leftValid || !uniqueLeftNames) {
            return "Each track left or laid by a purchase is edges handed out, of a line not bought now, once."
        }
        return null
    }

    private fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    private fun acquireAsset(
        accounts: CompanyAccounts,
        now: GameTime,
        kind: BuildingSaleAssetKind,
        owner: Long,
        cost: Money,
    ): CompanyAccounts {
        if (accounts.mode != EconomyMode.MANAGEMENT) return accounts
        val totalAssetCost = accounts.assets.fold(0L) { sum, record -> Math.addExact(sum, record.cost.amount) }
        val room = Math.subtractExact(AssetsEngine.MAXIMUM_ASSET_COST, totalAssetCost)
        val recorded = Money(maxOf(0L, minOf(cost.amount, room)))
        val record = AssetRecord(kind = kind, owner = owner, cars = 0L, acquired = now, cost = recorded)
        var updated = accounts.copy(assets = accounts.assets + record)
        if (cost > Money.ZERO) {
            updated = bookCapital(updated, dayIndex(now)) { day ->
                day.copy(capitalSpending = day.capitalSpending + cost)
            }
        }
        return updated
    }

    private fun bookCapital(
        accounts: CompanyAccounts,
        day: Long,
        change: (BuildingSaleCapitalDay) -> BuildingSaleCapitalDay,
    ): CompanyAccounts {
        val next = accounts.capitalDays.toMutableList()
        val existing = next.indexOfFirst { it.day == day }
        if (existing >= 0) {
            next[existing] = change(next[existing])
        } else {
            val insertAt = next.indexOfFirst { it.day > day }.let { if (it >= 0) it else next.size }
            next.add(insertAt, change(BuildingSaleCapitalDay(day = day)))
        }
        val cutoff = Math.subtractExact(day, CompanyAccounts.KEPT_DAYS.toLong())
        return accounts.copy(capitalDays = next.filter { it.day > cutoff })
    }
}
