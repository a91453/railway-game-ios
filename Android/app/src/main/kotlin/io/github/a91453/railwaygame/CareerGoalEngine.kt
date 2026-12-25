package io.github.a91453.railwaygame

/*
 * Decision 2143 (iOS decision 1072): the career goal, an optional long-term
 * ambition chosen when a new game begins. A 1:1 port of GameCore's
 * `Economy/CareerGoal.swift`.
 *
 * Unlike a scenario it has no deadline and cannot be failed: reaching it
 * records the day and brings one celebration and credits moment, after which
 * the player keeps playing as before.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as a
 * new state, from a snapshot of the world ([CareerGoalWorld]). GameCore stays
 * the one authority of a game's career goal, and nothing in the app reads
 * this yet. Swift's `Int` is 64 bits wide, so counts are `Long`. Change iOS
 * first: the tests read the Swift source.
 */

/** What a career goal asks for, under the name iOS writes it with. */
internal enum class CareerGoalKind(override val rawValue: String) : MultiRegionRawValue {
    POPULATION("population"),
    EQUITY("equity"),
    FULL_MUSEUM("fullMuseum"),
    ALL_LINES_PROFITABLE("allLinesProfitable"),
    ACQUIRE_ALL_REAL_LINES("acquireAllRealLines"),
}

/** A long-term operating ambition a player may choose for a new game: no deadline and no failure. */
internal sealed interface CareerGoal : MultiRegionEncodable {
    val kind: CareerGoalKind

    /** Total residents on the map's land reach at least [count]. */
    data class Population(val count: Long) : CareerGoal {
        override val kind: CareerGoalKind get() = CareerGoalKind.POPULATION
    }

    /** The company's net worth (the balance sheet's equity) reaches at least [amount]. */
    data class Equity(val amount: Money) : CareerGoal {
        override val kind: CareerGoalKind get() = CareerGoalKind.EQUITY
    }

    /** The railway museum has all its counted exhibit places filled. */
    data object FullMuseum : CareerGoal {
        override val kind: CareerGoalKind get() = CareerGoalKind.FULL_MUSEUM
    }

    /**
     * At least [minimumLines] operating passenger lines are running and every
     * one of them made a profit on the settled day.
     */
    data class AllLinesProfitable(val minimumLines: Long) : CareerGoal {
        override val kind: CareerGoalKind get() = CareerGoalKind.ALL_LINES_PROFITABLE
    }

    /** Every real railway line for sale on the map has been bought, and at least one was. */
    data object AcquireAllRealLines : CareerGoal {
        override val kind: CareerGoalKind get() = CareerGoalKind.ACQUIRE_ALL_REAL_LINES
    }

    /** Whether its target is in range (iOS `isValid`). */
    val isValid: Boolean
        get() = when (this) {
            is Population -> count in 1..CareerGoalEngine.MAXIMUM_ACCRUED
            is Equity -> amount.amount in 1..CareerGoalEngine.MAXIMUM_ACCRUED
            FullMuseum -> true
            is AllLinesProfitable -> minimumLines in 1..MAXIMUM_PROFITABLE_LINE_COUNT
            AcquireAllRealLines -> true
        }

    /** As iOS's `encode(to:)`: the kind, and the one figure it has. */
    override fun toJson(): JsonValue = when (this) {
        is Population -> MultiRegionJson.obj("kind" to kind.toJson(), "count" to MultiRegionJson.number(count))
        is Equity -> MultiRegionJson.obj("kind" to kind.toJson(), "amount" to amount.toJson())
        is AllLinesProfitable -> MultiRegionJson.obj("kind" to kind.toJson(), "minimumLines" to MultiRegionJson.number(minimumLines))
        FullMuseum, AcquireAllRealLines -> MultiRegionJson.obj("kind" to kind.toJson())
    }

    companion object {
        /** The default population milestone: 1,000,000 residents. */
        const val DEFAULT_POPULATION_TARGET = 1_000_000L

        /** The default equity milestone: NT$3,000,000,000, in cents. */
        val DEFAULT_EQUITY_TARGET = Money(300_000_000_000L)

        /** The default least number of operating passenger lines for [AllLinesProfitable]. */
        const val DEFAULT_PROFITABLE_LINE_COUNT = 3L

        /** The most [AllLinesProfitable.minimumLines] may be. */
        const val MAXIMUM_PROFITABLE_LINE_COUNT = 100L

        /** As iOS's `init(from:)`: throws [MultiRegionDecodingException] for what is missing or of another type. */
        fun fromJson(json: JsonValue): CareerGoal = MultiRegionJsonObject(json).let {
            when (it.enum<CareerGoalKind>("kind")) {
                CareerGoalKind.POPULATION -> Population(it.long("count"))
                CareerGoalKind.EQUITY -> Equity(Money.fromJson(it.value("amount")))
                CareerGoalKind.FULL_MUSEUM -> FullMuseum
                CareerGoalKind.ALL_LINES_PROFITABLE -> AllLinesProfitable(it.long("minimumLines"))
                CareerGoalKind.ACQUIRE_ALL_REAL_LINES -> AcquireAllRealLines
            }
        }
    }
}

/** The career goal chosen for a game, and whether its one-time moment has been reached and shown. */
internal data class CareerGoalState(
    val goal: CareerGoal,
    /** The game day [goal] was first reached on, or `null` while it is not. Once reached, it stays reached. */
    val achievedDay: Long? = null,
    /** Whether the player has dismissed the celebration and credits, so they are not shown again. */
    val creditsShown: Boolean = false,
) : MultiRegionEncodable {
    val isAchieved: Boolean get() = achievedDay != null

    /** As iOS's `encode(to:)`: the day only once reached, and the credits only once shown. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "goal" to goal.toJson(),
        "achievedDay" to achievedDay?.let(MultiRegionJson::number),
        "creditsShown" to JsonValue.Bool(true).takeIf { creditsShown },
    )

    companion object {
        fun fromJson(json: JsonValue): CareerGoalState = MultiRegionJsonObject(json).let {
            CareerGoalState(
                goal = CareerGoal.fromJson(it.value("goal")),
                achievedDay = it.optional("achievedDay")?.let(MultiRegionJson::asLong),
                creditsShown = it.optional("creditsShown") != null && it.bool("creditsShown"),
            )
        }
    }
}

/** A line as the career goal sees it. */
internal data class CareerGoalLine(
    val id: Long,
    val isFreight: Boolean = false,
    /** The trains running it, by ID: a line with none is not operating. */
    val assignedTrains: List<Long> = emptyList(),
)

/** What the career goal reads of the world, taken from GameCore at one moment. */
internal data class CareerGoalWorld(
    val now: GameTime,
    /** `GameWorld.totalResidents()`. */
    val totalResidents: Long = 0L,
    /** `GameWorld.balanceSheet().equity`. */
    val equity: Money = Money.ZERO,
    /** How many trains the railway museum shows, or `null` without a museum. */
    val museumExhibits: Int? = null,
    /** In GameCore's order. */
    val lines: List<CareerGoalLine> = emptyList(),
    /** The line accounts, or `null` while they are off. */
    val lineAccounts: LineAccounts? = null,
    /** Whether the company has bought a real railway line (not a bus route). */
    val acquiredRailway: Boolean = false,
) {
    /** The clock's day. */
    val today: Long get() = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_DAY)
}

/** How many operating passenger lines there are, and how many of them made a profit on a day. */
internal data class CareerGoalLineSummary(val profitable: Int, val operating: Int)

/** What setting a career goal came to: the new state, or why nothing changed (GameCore's `GameError`). */
internal sealed interface CareerGoalOutcome {
    data class Done(val state: CareerGoalState?) : CareerGoalOutcome

    /** The goal's target is out of range (`invalidScenario`). */
    data object InvalidScenario : CareerGoalOutcome
}

/** The commands, the questions, the midnight's judgement and the check. Every function leaves what it is given as it was. */
internal object CareerGoalEngine {
    /** The most a count or a sum of money holds (`GameWorld.maximumAccrued`). */
    const val MAXIMUM_ACCRUED = 1L shl 50

    /** The museum's exhibit places that count (`Tourism.exhibitsCounted`). */
    const val EXHIBITS_COUNTED = 12

    // region Commands

    /** Sets or clears the game's career goal. Replacing one starts it over. Free. */
    fun setGoal(goal: CareerGoal?): CareerGoalOutcome {
        if (goal == null) return CareerGoalOutcome.Done(null)
        if (!goal.isValid) return CareerGoalOutcome.InvalidScenario
        return CareerGoalOutcome.Done(CareerGoalState(goal))
    }

    /** Marks the reached goal's celebration and credits as shown; nothing changes before it is reached. */
    fun markCreditsShown(state: CareerGoalState?): CareerGoalState? {
        if (state == null || state.achievedDay == null || state.creditsShown) return state
        return state.copy(creditsShown = true)
    }

    /**
     * Judges [CareerGoal.AcquireAllRealLines] with the real lines still for
     * sale on the map, which the presentation layer counts. Once reached,
     * nothing changes.
     */
    fun judgeRealLines(state: CareerGoalState?, world: CareerGoalWorld, remainingAcquirableRealLines: Long): CareerGoalState? {
        if (state == null || state.achievedDay != null || state.goal != CareerGoal.AcquireAllRealLines) return state
        if (!isMet(state.goal, world, remainingAcquirableRealLines = remainingAcquirableRealLines)) return state
        return state.copy(achievedDay = world.today)
    }

    // endregion

    // region Questions

    /**
     * The operating passenger lines and how many of them made a profit on
     * [day], by default the last settled day, yesterday. Freight lines take no
     * fares in the line accounts and are left out.
     */
    fun profitableOperatingLineSummary(world: CareerGoalWorld, day: Long? = null): CareerGoalLineSummary {
        val evaluatedDay = day ?: Math.subtractExact(world.today, 1L)
        val operatingLines = world.lines.filter { !it.isFreight && it.assignedTrains.isNotEmpty() }
        val book = world.lineAccounts ?: return CareerGoalLineSummary(0, operatingLines.size)
        val profitable = operatingLines.count { line ->
            val record = book.records(line.id)?.days?.firstOrNull { it.day == evaluatedDay }
            record != null && record.tally.profit > Money.ZERO
        }
        return CareerGoalLineSummary(profitable, operatingLines.size)
    }

    /**
     * Whether [goal] is met on [endingWith] (or now and yesterday while it is
     * `null`). [CareerGoal.AcquireAllRealLines] needs
     * [remainingAcquirableRealLines] from the real-world catalog and is not
     * met without it.
     */
    fun isMet(
        goal: CareerGoal,
        world: CareerGoalWorld,
        endingWith: Long? = null,
        remainingAcquirableRealLines: Long? = null,
    ): Boolean = when (goal) {
        is CareerGoal.Population -> world.totalResidents >= goal.count
        is CareerGoal.Equity -> world.equity >= goal.amount
        CareerGoal.FullMuseum -> (world.museumExhibits ?: 0) >= EXHIBITS_COUNTED
        is CareerGoal.AllLinesProfitable -> {
            val summary = profitableOperatingLineSummary(world, endingWith)
            summary.operating >= goal.minimumLines && summary.profitable == summary.operating
        }
        CareerGoal.AcquireAllRealLines -> remainingAcquirableRealLines == 0L && world.acquiredRailway
    }

    // endregion

    // region The midnight

    /** Judges the career goal at the midnight that ended [day]. Once reached, nothing changes. */
    fun judgeMidnight(state: CareerGoalState?, world: CareerGoalWorld, day: Long): CareerGoalState? {
        if (state == null || state.achievedDay != null) return state
        if (!isMet(state.goal, world, endingWith = day)) return state
        return state.copy(achievedDay = day)
    }

    // endregion

    // region Validation

    /** Why [state] breaks a rule at [now], or `null` (iOS `careerGoalProblem`). For tests and debugging: never shown to players. */
    fun problem(state: CareerGoalState?, now: GameTime): String? {
        if (state == null) return null
        val today = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_DAY)
        if (!state.goal.isValid) return "The career goal's target is out of range."
        val achievedDay = state.achievedDay
        if (achievedDay != null) {
            if (achievedDay !in 0..today) return "An achieved career goal must record a day on or before today."
        } else if (state.creditsShown) {
            return "Career goal credits cannot be marked shown before the goal is achieved."
        }
        return null
    }

    // endregion
}
