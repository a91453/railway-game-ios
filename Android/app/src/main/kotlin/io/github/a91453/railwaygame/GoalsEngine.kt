package io.github.a91453.railwaygame

/*
 * Decision 2156 (iOS decisions 85, 86, 90, 153, 576, 1107): goals and
 * scenarios. A 1:1 port of GameCore's `Economy/Goals.swift`: what a scenario
 * asks for, whether each goal is met, the rating by the days it took, losing
 * by the deadline or by too many midnights in the red, the rules a scenario
 * must keep, and its JSON (every key, default and refusal as Swift's
 * `Codable` has them).
 *
 * Pure values, whole numbers only: what Swift reads and mutates on
 * `GameWorld`, this takes as a [GameGoalWorld] snapshot and returns new
 * values. GameCore remains the one authority; nothing in the app reads this
 * yet. Change iOS first: the tests read the Swift sources.
 */

/** One thing a scenario asks for (iOS `Goal`). */
internal sealed interface GameGoal : MultiRegionEncodable {
    /** Every point has a station a line calls at within [radius], all of them one network. */
    data class Connect(val points: List<CityPlanPoint>, val radius: Long) : GameGoal {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "kind" to JsonValue.Text("connect"),
            "points" to MultiRegionJson.array(points),
            "radius" to MultiRegionJson.number(radius),
        )
    }

    /** At least this many passengers paid a fare in the day that ended. */
    data class DailyRiders(val count: Long) : GameGoal {
        override fun toJson(): JsonValue = counted("dailyRiders", count)
    }

    /** At least this many people live on the map's land. */
    data class Population(val count: Long) : GameGoal {
        override fun toJson(): JsonValue = counted("population", count)
    }

    /** At least this many of the city's buildings are D4. */
    data class TallBuildings(val count: Long) : GameGoal {
        override fun toJson(): JsonValue = counted("tallBuildings", count)
    }

    /** A closed year made at least this net profit (since the scenario began). */
    data class AnnualNetProfit(val amount: Money) : GameGoal {
        override fun toJson(): JsonValue = MultiRegionJson.obj("kind" to JsonValue.Text("annualNetProfit"), "amount" to amount.toJson())
    }

    /** The company is worth at least this much. */
    data class Equity(val amount: Money) : GameGoal {
        override fun toJson(): JsonValue = MultiRegionJson.obj("kind" to JsonValue.Text("equity"), "amount" to amount.toJson())
    }

    companion object {
        private fun counted(kind: String, count: Long): JsonValue =
            MultiRegionJson.obj("kind" to JsonValue.Text(kind), "count" to MultiRegionJson.number(count))

        /** `{"kind": "connect", "points": [...], "radius": r}`, or a kind with its `"count"` or `"amount"`. */
        fun fromJson(json: JsonValue): GameGoal {
            val members = MultiRegionJsonObject(json)
            return when (val kind = members.text("kind")) {
                "connect" -> Connect(points = members.list("points", GoalsEngine::planPointFromJson), radius = members.long("radius"))
                "dailyRiders" -> DailyRiders(members.long("count"))
                "population" -> Population(members.long("count"))
                "tallBuildings" -> TallBuildings(members.long("count"))
                "annualNetProfit" -> AnnualNetProfit(Money.fromJson(members.value("amount")))
                "equity" -> Equity(Money.fromJson(members.value("amount")))
                else -> throw MultiRegionDecodingException("\"$kind\" is not a goal.")
            }
        }
    }
}

/** How well a scenario was completed (iOS `ScenarioRating`). */
internal enum class GameGoalScenarioRating(override val rawValue: String) : MultiRegionRawValue {
    GOLD("gold"),
    SILVER("silver"),
    BRONZE("bronze"),
}

/** Why a scenario was lost (iOS `ScenarioFailure`). */
internal enum class GameGoalScenarioFailure(override val rawValue: String) : MultiRegionRawValue {
    /** Its last day passed before every goal was met. */
    DEADLINE("deadline"),

    /** The balance was below zero at too many midnights in a row. */
    INSOLVENCY("insolvency"),
}

/** How a scenario ended (iOS `ScenarioOutcome`). The game goes on either way. */
internal sealed interface GameGoalScenarioOutcome : MultiRegionEncodable {
    val day: Long

    data class Completed(override val day: Long, val rating: GameGoalScenarioRating) : GameGoalScenarioOutcome {
        override fun toJson(): JsonValue = MultiRegionJson.obj("day" to MultiRegionJson.number(day), "rating" to rating.toJson())
    }

    data class Failed(override val day: Long, val reason: GameGoalScenarioFailure) : GameGoalScenarioOutcome {
        override fun toJson(): JsonValue = MultiRegionJson.obj("day" to MultiRegionJson.number(day), "failure" to reason.toJson())
    }

    companion object {
        /** `{"day": d, "rating": "gold"}` or `{"day": d, "failure": "deadline"}`; never both. */
        fun fromJson(json: JsonValue): GameGoalScenarioOutcome {
            val members = MultiRegionJsonObject(json)
            val day = members.long("day")
            val rating = members.optional("rating")
            if (rating != null) {
                if ("failure" in members.keys) throw MultiRegionDecodingException("An outcome is a rating or a failure, not both.")
                return Completed(day, MultiRegionJson.asEnum(rating))
            }
            return Failed(day, members.enum("failure"))
        }
    }
}

/**
 * A festival a scenario holds every year (iOS `ScenarioEvent`, decision 90):
 * [station]'s demand raised by [boost] thousandths for [days] days from day
 * [dayOfYear] of each year, announced [notice] days before; or the named
 * festival's date it [follows] (decision 576).
 */
internal data class GameGoalScenarioEvent(
    val station: Long,
    val dayOfYear: Long,
    val days: Long,
    val boost: Long,
    val notice: Long,
    val follows: FestivalKind? = null,
) : MultiRegionEncodable {
    val isValid: Boolean
        get() = dayOfYear in 0L until GoalsEngine.COMMON_YEAR_DAYS && days in 1L..30L && boost in 1L..2_000L && notice in 0L..30L

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "dayOfYear" to MultiRegionJson.number(dayOfYear),
        "days" to MultiRegionJson.number(days),
        "boost" to MultiRegionJson.number(boost),
        "notice" to MultiRegionJson.number(notice),
        "follows" to follows?.let { JsonValue.Text(it.rawValue) },
    )

    companion object {
        fun fromJson(json: JsonValue): GameGoalScenarioEvent {
            val members = MultiRegionJsonObject(json)
            return GameGoalScenarioEvent(
                station = members.long("station"),
                dayOfYear = members.long("dayOfYear"),
                days = members.long("days"),
                boost = members.long("boost"),
                notice = members.long("notice"),
                follows = members.optional("follows")?.let { value ->
                    val name = MultiRegionJson.asText(value)
                    FestivalKind.entries.firstOrNull { it.rawValue == name }
                        ?: throw MultiRegionDecodingException("\"$name\" is not a FestivalKind.")
                },
            )
        }
    }
}

/**
 * A scenario's rules (iOS `Scenario`, decision 86): its goals, the days by
 * which meeting them earns gold, silver and bronze (the last its deadline),
 * how many midnights in the red lose it, its era's train types and its
 * festivals.
 */
internal data class GameGoalScenario(
    val id: String,
    val goals: List<GameGoal>,
    val goldDays: Long,
    val silverDays: Long,
    val deadlineDays: Long,
    /** `null`: the balance may stay below zero. */
    val insolvencyDays: Long? = null,
    /** The train types the player may give a train, or `null` for all of them (decision 153). */
    val trainTypes: List<RollingStockType>? = null,
    val events: List<GameGoalScenarioEvent> = emptyList(),
) : MultiRegionEncodable {
    /** Whether the scenario could be played in [bounds]. */
    fun isValid(bounds: CatalogWorldBounds): Boolean {
        val days = insolvencyDays
        val types = trainTypes
        if (goals.size !in 1..MAXIMUM_GOALS || id.isEmpty() || GoalsEngine.characterCount(id) > 64 ||
            goldDays < 1L || goldDays > silverDays || silverDays > deadlineDays || deadlineDays > MAXIMUM_DAYS ||
            (days != null && days !in 1L..MAXIMUM_DAYS) ||
            (types != null && (types.isEmpty() || types.toSet().size != types.size)) ||
            events.size > MAXIMUM_GOALS || !events.all { it.isValid }
        ) {
            return false
        }
        return goals.all { goal ->
            when (goal) {
                is GameGoal.Connect ->
                    goal.points.size in 2..MAXIMUM_POINTS &&
                        goal.points.all { it.x in 0L until bounds.width && it.y in 0L until bounds.height } &&
                        goal.radius in 1L..CatalogWorldBounds.MAXIMUM_SIDE
                is GameGoal.DailyRiders -> goal.count in 1L..GoalsEngine.MAXIMUM_ACCRUED
                is GameGoal.Population -> goal.count in 1L..GoalsEngine.MAXIMUM_ACCRUED
                is GameGoal.TallBuildings -> goal.count >= 1L && goal.count <= (1L shl 20)
                is GameGoal.AnnualNetProfit -> goal.amount.amount in 1L..GoalsEngine.MAXIMUM_ACCRUED
                is GameGoal.Equity -> goal.amount.amount in 1L..GoalsEngine.MAXIMUM_ACCRUED
            }
        }
    }

    /** The rating for completing on [elapsed] days after the start, or `null` after the deadline. */
    fun rating(afterDays: Long): GameGoalScenarioRating? = when {
        afterDays <= goldDays -> GameGoalScenarioRating.GOLD
        afterDays <= silverDays -> GameGoalScenarioRating.SILVER
        afterDays <= deadlineDays -> GameGoalScenarioRating.BRONZE
        else -> null
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to JsonValue.Text(id),
        "goals" to MultiRegionJson.array(goals),
        "goldDays" to MultiRegionJson.number(goldDays),
        "silverDays" to MultiRegionJson.number(silverDays),
        "deadlineDays" to MultiRegionJson.number(deadlineDays),
        "insolvencyDays" to insolvencyDays?.let(MultiRegionJson::number),
        "trainTypes" to trainTypes?.let { types -> MultiRegionJson.texts(types.map { it.code }) },
        "events" to if (events.isEmpty()) null else MultiRegionJson.array(events),
    )

    companion object {
        /** The most goals a scenario has, and points a connection goal names. */
        const val MAXIMUM_GOALS: Int = 16
        const val MAXIMUM_POINTS: Int = 16

        /** The longest a scenario may run: 50 calendar years from day 0 (decision 1107). */
        val MAXIMUM_DAYS: Long = GoalsEngine.firstDay(ofYear = 50L)

        /** Decodes the rules; that they are valid is checked separately, as the `GameWorld` decoder does. */
        fun fromJson(json: JsonValue): GameGoalScenario {
            val members = MultiRegionJsonObject(json)
            return GameGoalScenario(
                id = members.text("id"),
                goals = members.list("goals", GameGoal::fromJson),
                goldDays = members.long("goldDays"),
                silverDays = members.long("silverDays"),
                deadlineDays = members.long("deadlineDays"),
                insolvencyDays = members.optional("insolvencyDays")?.let(MultiRegionJson::asLong),
                trainTypes = members.optional("trainTypes")?.let { value ->
                    MultiRegionJson.list(value) { item ->
                        val code = MultiRegionJson.asText(item)
                        RollingStockType.entries.firstOrNull { it.code == code }
                            ?: throw MultiRegionDecodingException("\"$code\" is not a train type.")
                    }
                },
                events = members.optional("events")?.let { MultiRegionJson.list(it, GameGoalScenarioEvent::fromJson) } ?: emptyList(),
            )
        }
    }
}

/**
 * A scenario being played (iOS `ScenarioState`): its rules, the day it
 * started, the day each goal was first met, the midnights in a row in the
 * red, and how it ended.
 */
internal data class GameGoalScenarioState(
    val scenario: GameGoalScenario,
    /** The day it started: its days count from the end of this one. */
    val startDay: Long,
    /** The day each goal was first met, in the scenario's order; a goal met stays met. */
    val achieved: List<Long?> = List(scenario.goals.size) { null },
    val insolventDays: Long = 0L,
    val outcome: GameGoalScenarioOutcome? = null,
) : MultiRegionEncodable {
    /** Days since the start, counting day [day] itself as the first. */
    fun elapsedDays(through: Long): Long = through - startDay + 1L

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "scenario" to scenario.toJson(),
        "startDay" to MultiRegionJson.number(startDay),
        "achieved" to JsonValue.Array(achieved.map { day -> day?.let(MultiRegionJson::number) ?: JsonValue.Null }),
        "insolventDays" to if (insolventDays != 0L) MultiRegionJson.number(insolventDays) else null,
        "outcome" to outcome?.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue): GameGoalScenarioState {
            val members = MultiRegionJsonObject(json)
            return GameGoalScenarioState(
                scenario = GameGoalScenario.fromJson(members.value("scenario")),
                startDay = members.long("startDay"),
                achieved = members.list("achieved") { item -> if (item == JsonValue.Null) null else MultiRegionJson.asLong(item) },
                insolventDays = if ("insolventDays" in members.keys) members.long("insolventDays") else 0L,
                outcome = members.optional("outcome")?.let(GameGoalScenarioOutcome::fromJson),
            )
        }
    }
}

/** A station as the goals see it: its ID and point. */
internal data class GameGoalStation(val id: Long, val point: CityPlanPoint)

/** One of the day accounts the goals read: its day and the passengers who paid a fare. */
internal data class GameGoalDay(val day: Long, val fareTrips: Long)

/** One of the closed years the goals read: its year and net profit. */
internal data class GameGoalYear(val year: Long, val netProfit: Money)

/** The slice of a world the goals read and move. */
internal data class GameGoalWorld(
    /** iOS `accounts.mode == .management`. */
    val managed: Boolean = true,
    val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
    val clock: GameTime = GameTime.ZERO,
    val balance: Money = Money.ZERO,
    /** The stations, in the world's order. */
    val stations: List<GameGoalStation> = emptyList(),
    /** Each line's stops, in the world's order. */
    val lines: List<List<Long>> = emptyList(),
    /** Each transfer group's stations, in the world's order (decision 81). */
    val transferGroups: List<List<Long>> = emptyList(),
    val days: List<GameGoalDay> = emptyList(),
    val years: List<GameGoalYear> = emptyList(),
    val land: List<CityLandCell> = emptyList(),
    val buildings: BuildingSaleCityBuildings = BuildingSaleCityBuildings(),
    /** iOS `balanceSheet().equity`. */
    val equity: Money = Money.ZERO,
    val scenario: GameGoalScenarioState? = null,
) {
    /** iOS `GameWorld.dayIndex(of:)`. */
    fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)
}

/** Why a scenario cannot be started (iOS `GameError.invalidScenario`). */
internal sealed interface GameGoalStartResult {
    data class Started(val world: GameGoalWorld) : GameGoalStartResult

    data object InvalidScenario : GameGoalStartResult
}

/** The rules of `Goals.swift`'s `GameWorld` extension, on values. */
internal object GoalsEngine {
    /** iOS `GameCalendar.commonYearDays`. */
    const val COMMON_YEAR_DAYS: Long = 365L

    /** iOS `GameWorld.maximumAccrued`: 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** iOS `WorldCoordinate.limit`: 2^29. */
    const val COORDINATE_LIMIT: Long = 1L shl 29

    /** iOS `GameCalendar.firstDay(ofYear:)`. */
    fun firstDay(ofYear: Long): Long = GameHolidayCalendar.day(ofYear, 1, 1)

    /**
     * Swift's `String.count`: UAX #29 extended grapheme clusters.
     * Implemented deterministically without `java.text.BreakIterator` so
     * emoji modifiers (e.g. skin-tone sequences) count identically on JDK 17,
     * JDK 21 and Android runtimes.
     */
    fun characterCount(text: String): Int {
        if (text.isEmpty()) return 0
        val cps = IntArray(text.codePointCount(0, text.length))
        var n = 0
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            cps[n++] = cp
            i += Character.charCount(cp)
        }
        var clusters = 1
        var riRun = if (isRegionalIndicator(cps[0])) 1 else 0
        var inExtPictChain = isExtendedPictographic(cps[0])
        for (idx in 1 until n) {
            val prev = cps[idx - 1]
            val cur = cps[idx]
            val noBreak = when {
                prev == 0x0D && cur == 0x0A -> true // GB3: CR x LF
                isControlOrCrLf(prev) || isControlOrCrLf(cur) -> false // GB4/GB5
                isHangulNoBreak(prev, cur) -> true // GB6/GB7/GB8
                isExtendOrSpacingMark(cur) || cur == 0x200D -> true // GB9/GB9a
                isPrepend(prev) -> true // GB9b
                prev == 0x200D && inExtPictChain && isExtendedPictographic(cur) -> true // GB11
                isRegionalIndicator(prev) && isRegionalIndicator(cur) && (riRun % 2 == 1) -> true // GB12/GB13
                else -> false
            }
            if (!noBreak) clusters += 1
            riRun = if (isRegionalIndicator(cur)) {
                if (noBreak) riRun + 1 else 1
            } else {
                0
            }
            inExtPictChain = when {
                isExtendedPictographic(cur) -> true
                inExtPictChain && (isExtendOrSpacingMark(cur) || cur == 0x200D) -> true
                else -> false
            }
        }
        return clusters
    }

    private fun isControlOrCrLf(cp: Int): Boolean {
        if (cp == 0x0A || cp == 0x0D) return true
        if (cp == 0x200C || cp == 0x200D) return false
        val t = Character.getType(cp)
        return t == Character.CONTROL.toInt() || t == Character.LINE_SEPARATOR.toInt() ||
            t == Character.PARAGRAPH_SEPARATOR.toInt() ||
            (t == Character.FORMAT.toInt() && !isPrepend(cp) && cp !in 0xE0020..0xE007F)
    }

    private fun isExtendOrSpacingMark(cp: Int): Boolean {
        if (cp in 0x1F3FB..0x1F3FF || cp in 0xE0020..0xE007F || cp == 0x200C) return true
        val t = Character.getType(cp)
        return t == Character.NON_SPACING_MARK.toInt() ||
            t == Character.ENCLOSING_MARK.toInt() ||
            t == Character.COMBINING_SPACING_MARK.toInt()
    }

    private fun isRegionalIndicator(cp: Int): Boolean = cp in 0x1F1E6..0x1F1FF

    private fun isPrepend(cp: Int): Boolean =
        cp in 0x0600..0x0605 || cp == 0x06DD || cp == 0x070F || cp == 0x08E2 ||
            cp == 0x110BD || cp == 0x110CD

    private fun isExtendedPictographic(cp: Int): Boolean =
        cp in 0x1F000..0x1FAFF || cp in 0x2600..0x27BF || cp in 0x2300..0x23FF ||
            cp == 0x00A9 || cp == 0x00AE || cp in 0x203C..0x3299

    private fun isHangulNoBreak(prev: Int, cur: Int): Boolean {
        val pL = prev in 0x1100..0x115F || prev in 0xA960..0xA97C
        val pV = prev in 0x1160..0x11A7 || prev in 0xD7B0..0xD7C6
        val pT = prev in 0x11A8..0x11FF || prev in 0xD7CB..0xD7FB
        val pS = prev in 0xAC00..0xD7A3
        val pLV = pS && (prev - 0xAC00) % 28 == 0
        val pLVT = pS && !pLV
        val cL = cur in 0x1100..0x115F || cur in 0xA960..0xA97C
        val cV = cur in 0x1160..0x11A7 || cur in 0xD7B0..0xD7C6
        val cT = cur in 0x11A8..0x11FF || cur in 0xD7CB..0xD7FB
        val cS = cur in 0xAC00..0xD7A3
        return (pL && (cL || cV || cS)) || ((pLV || pV) && (cV || cT)) || ((pLVT || pT) && cT)
    }

    /** iOS `PlanPoint`'s decoder: `{"x", "y"}`, a component beyond the limit refused rather than clamped. */
    fun planPointFromJson(json: JsonValue): CityPlanPoint {
        val point = CityPlanPoint.fromJson(json)
        if (point.x !in -COORDINATE_LIMIT..COORDINATE_LIMIT || point.y !in -COORDINATE_LIMIT..COORDINATE_LIMIT) {
            throw MultiRegionDecodingException("A coordinate is beyond the world's limit.")
        }
        return point
    }

    // region Commands

    /**
     * Starts [scenario] now; one already being played is replaced. Refused
     * in free play, for rules that break [GameGoalScenario.isValid], or a
     * festival at a station that does not exist (decision 90).
     */
    fun startScenario(world: GameGoalWorld, scenario: GameGoalScenario): GameGoalStartResult {
        val stationIDs = world.stations.map { it.id }.toSet()
        if (!world.managed || !scenario.isValid(world.bounds) || !scenario.events.all { it.station in stationIDs }) {
            return GameGoalStartResult.InvalidScenario
        }
        return GameGoalStartResult.Started(
            world.copy(scenario = GameGoalScenarioState(scenario = scenario, startDay = world.dayIndex(world.clock))),
        )
    }

    // endregion

    // region Queries

    /** Whether [goal] is met now: what tonight's judgement would find. */
    fun isMet(world: GameGoalWorld, goal: GameGoal): Boolean = when (goal) {
        is GameGoal.Connect -> connectedStations(world, goal.points, goal.radius) != null
        is GameGoal.DailyRiders -> lastDayTrips(world) >= goal.count
        is GameGoal.Population -> totalResidents(world) >= goal.count
        is GameGoal.TallBuildings -> tallBuildingCount(world).toLong() >= goal.count
        is GameGoal.AnnualNetProfit -> goalYears(world).any { it.netProfit >= goal.amount }
        is GameGoal.Equity -> world.equity >= goal.amount
    }

    /** The closed years a profit goal reads: those closed since the scenario began; all of them without one. */
    fun goalYears(world: GameGoalWorld): List<GameGoalYear> {
        val start = world.scenario?.startDay ?: 0L
        return world.years.filter { firstDay(ofYear = it.year + 1L) > start }
    }

    /** The scenario's day now, 1 on the day it started, or `null` without one. */
    fun scenarioDay(world: GameGoalWorld): Long? = world.scenario?.elapsedDays(through = world.dayIndex(world.clock))

    /** The passengers who paid a fare in the last day that ended. */
    fun lastDayTrips(world: GameGoalWorld): Long {
        val yesterday = world.dayIndex(world.clock) - 1L
        return world.days.firstOrNull { it.day == yesterday }?.fareTrips ?: 0L
    }

    /** Everyone living on the map's land. */
    fun totalResidents(world: GameGoalWorld): Long = world.land.fold(0L) { sum, cell -> Math.addExact(sum, cell.residents) }

    /** The city's buildings of density D4. */
    fun tallBuildingCount(world: GameGoalWorld): Int = world.buildings.all.count { it.density == BuildingSaleBuildingDensity.D4 }

    /**
     * For each of [points], a station within [radius] that a line calls at,
     * all of them one network, or `null` when there are none such. Each point
     * takes the lowest numbered such station of the network serving them all.
     */
    fun connectedStations(world: GameGoalWorld, points: List<CityPlanPoint>, radius: Long): List<Long>? {
        // Union-find over the stations lines call at.
        val parent = HashMap<Long, Long>()
        fun root(start: Long): Long {
            var id = start
            while (true) {
                val up = parent[id] ?: break
                if (up == id) break
                id = up
            }
            return id
        }
        fun join(a: Long, b: Long) {
            val ra = root(a)
            val rb = root(b)
            if (ra != rb) parent[maxOf(ra, rb)] = minOf(ra, rb)
        }
        for (stops in world.lines) {
            for (stop in stops) if (parent[stop] == null) parent[stop] = stop
            for (stop in stops.drop(1)) join(stops[0], stop)
        }
        for (group in world.transferGroups) {
            val served = group.filter { parent[it] != null }
            for (station in served.drop(1)) join(served[0], station)
        }
        val squared = Math.multiplyExact(radius, radius)
        fun near(point: CityPlanPoint): List<Long> = world.stations.filter { station ->
            if (parent[station.id] == null) {
                false
            } else {
                val dx = Math.subtractExact(station.point.x, point.x)
                val dy = Math.subtractExact(station.point.y, point.y)
                Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)) <= squared
            }
        }.map { it.id }.sorted()
        val candidates = points.map(::near)
        val networks = candidates.flatMap { list -> list.map(::root) }.toSet().sorted()
        for (network in networks) {
            val chosen = candidates.mapNotNull { list -> list.firstOrNull { root(it) == network } }
            if (chosen.size == points.size) return chosen
        }
        return null
    }

    // endregion

    // region Judgement

    /**
     * Judges the scenario at the midnight that ended day [day]: each goal not
     * yet met that is met now is met on [day]; then all of them met completes
     * it, rated by the days it took, while a deadline passed or too many
     * midnights in the red lose it. Once it has ended nothing changes.
     */
    fun judgeScenario(world: GameGoalWorld, endingWith: Long): GameGoalWorld {
        val day = endingWith
        // A scenario started on the stroke of a midnight not yet settled begins with the next day.
        val current = world.scenario ?: return world
        if (current.outcome != null || day < current.startDay) return world
        val achieved = current.achieved.toMutableList()
        for (index in achieved.indices) {
            if (achieved[index] == null && isMet(world, current.scenario.goals[index], day)) achieved[index] = day
        }
        val elapsed = current.elapsedDays(through = day)
        val insolventDays = if (world.balance < Money.ZERO) current.insolventDays + 1L else 0L
        val rating = current.scenario.rating(afterDays = elapsed)
        val limit = current.scenario.insolvencyDays
        val outcome = when {
            achieved.all { it != null } && rating != null -> GameGoalScenarioOutcome.Completed(day, rating)
            limit != null && insolventDays >= limit -> GameGoalScenarioOutcome.Failed(day, GameGoalScenarioFailure.INSOLVENCY)
            elapsed >= current.scenario.deadlineDays -> GameGoalScenarioOutcome.Failed(day, GameGoalScenarioFailure.DEADLINE)
            else -> null
        }
        return world.copy(scenario = current.copy(achieved = achieved, insolventDays = insolventDays, outcome = outcome))
    }

    /** Whether [goal] is met at the midnight that ended [day]: riders are read from that day itself. */
    private fun isMet(world: GameGoalWorld, goal: GameGoal, day: Long): Boolean {
        if (goal is GameGoal.DailyRiders) {
            return (world.days.firstOrNull { it.day == day }?.fareTrips ?: 0L) >= goal.count
        }
        return isMet(world, goal)
    }

    // endregion

    // region Validation

    /** Why the scenario breaks a decision 86 rule, or `null`. */
    fun scenarioProblem(world: GameGoalWorld): String? {
        val state = world.scenario ?: return null
        val today = world.dayIndex(world.clock)
        if (!state.scenario.isValid(world.bounds) || state.achieved.size != state.scenario.goals.size ||
            state.startDay !in 0L..today ||
            !state.achieved.all { day -> day == null || day in state.startDay until today } ||
            state.insolventDays !in 0L..GameGoalScenario.MAXIMUM_DAYS
        ) {
            return "The scenario's rules, start, goals met or days in the red are out of range."
        }
        return when (val outcome = state.outcome) {
            null -> null
            is GameGoalScenarioOutcome.Completed ->
                if (!state.achieved.all { it != null && it <= outcome.day } || outcome.day !in state.achieved ||
                    state.scenario.rating(afterDays = state.elapsedDays(through = outcome.day)) != outcome.rating
                ) {
                    "A completed scenario must have met every goal by its day, rated by the days it took."
                } else {
                    null
                }
            is GameGoalScenarioOutcome.Failed ->
                if (outcome.day !in state.startDay until today) "A lost scenario must end on a day it was played." else null
        }
    }

    // endregion
}
