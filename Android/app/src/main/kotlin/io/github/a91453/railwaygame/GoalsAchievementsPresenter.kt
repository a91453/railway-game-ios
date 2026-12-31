package io.github.a91453.railwaygame

import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/*
 * Decision 2480: pure-Kotlin presentation layer wiring `CareerGoalEngine.kt`
 * and `AchievementsEngine.kt` into immutable UI view-models for
 * `GoalsPanel.kt` and `AchievementsSection.kt`.
 *
 * Zero `android.*` or `androidx.*` imports.
 */

/** Top-level tabs in the Goals panel. */
internal enum class GoalsPanelTab {
    OVERVIEW,
    CAREER,
    ACHIEVEMENTS,
}

/** Unlock status filter on the Achievements tab. */
internal enum class AchievementUnlockFilter {
    ALL,
    UNLOCKED,
    LOCKED,
}

/** Data fidelity for each of the 5 career milestones on Android. */
internal enum class CareerMilestoneDataSource {
    /** Evaluated directly via `CareerGoalEngine` from live Android state. */
    LIVE_ANDROID,

    /** Estimated conservatively from liquid cash minus loans (excludes fixed rail/property assets). */
    ESTIMATED_CASH_EQUITY,

    /** Definition & engine evaluation ready; metric awaits future C ABI bridge exposure. */
    PENDING_C_ABI,
}

/**
 * Optional extended world values for [GoalsAchievementsPresenter.buildCareerMilestones].
 * Defaults reflect what Android currently receives through `GoalsPanelProps`;
 * tests and future C ABI bridges can populate additional fields seamlessly.
 */
internal data class CareerMilestoneExtras(
    /** Day 1 by default so `CareerGoalEngine`'s default `yesterday` evaluates day 0. */
    val now: GameTime = GameTime(GameTime.SECONDS_PER_DAY),
    val totalResidents: Long? = null,
    val equityOverrideCents: Long? = null,
    val museumExhibits: Int? = null,
    val acquiredRailwayCount: Int? = null,
    val remainingAcquirableRealLines: Long? = null,
)

/** Immutable card state for one of the 5 career milestones. */
internal data class CareerMilestoneCardState(
    val kind: CareerGoalKind,
    val goal: CareerGoal,
    val isAchieved: Boolean,
    val current: Long,
    val target: Long,
    val fraction: Float,
    val dataSource: CareerMilestoneDataSource,
    val operatingPassengerLines: Int = 0,
    val profitablePassengerLines: Int = 0,
    val acquiredRealLines: Int = 0,
    val totalRealLines: Int? = null,
)

/** Complete state for the Career Milestones tab. */
internal data class CareerMilestonesSnapshot(
    val hasActiveWorld: Boolean,
    val isManagedCompany: Boolean,
    val unlimitedFunds: Boolean,
    val milestones: List<CareerMilestoneCardState>,
) {
    val achievedCount: Int get() = milestones.count { it.isAchieved }
    val totalCount: Int get() = milestones.size
    val overallFraction: Float
        get() = if (totalCount <= 0) 0f else (achievedCount.toFloat() / totalCount.toFloat()).coerceIn(0f, 1f)
}

/** Immutable row state for one achievement in the catalog list. */
internal data class AchievementRowState(
    val definition: AchievementDefinition,
    val isUnlocked: Boolean,
    val unlockedAtEpochSeconds: Long?,
    val unlockedDateText: String?,
    val progress: AchievementProgress?,
    val progressText: String?,
    val percent: Int,
)

/** Complete immutable state for the 41-achievement browser tab. */
internal data class AchievementsViewState(
    val unlockedCount: Int,
    val totalCount: Int,
    val earnedPoints: Int,
    val totalPoints: Int,
    val overallFraction: Float,
    val ineligibilityReason: AchievementIneligibilityReason?,
    val selectedCategory: AchievementCategory?,
    val unlockFilter: AchievementUnlockFilter,
    val categories: List<AchievementCategorySummary>,
    val items: List<AchievementRowState>,
)

internal object GoalsAchievementsPresenter {
    private val utcDateFormatter: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE.withZone(ZoneOffset.UTC)

    /** Formats an unlock epoch timestamp safely into `YYYY-MM-DD` (UTC), or `null` if negative/unrepresentable. */
    fun formatUnlockDate(epochSeconds: Long?): String? {
        if (epochSeconds == null || epochSeconds < 0L) return null
        return runCatching { utcDateFormatter.format(Instant.ofEpochSecond(epochSeconds)) }.getOrNull()
    }

    /** Overflow-safe subtraction clamped to `Long.MIN_VALUE..Long.MAX_VALUE`. */
    internal fun saturatingSubtract(a: Long, b: Long): Long {
        val diff = a - b
        // Overflow occurs iff operands have opposite signs and result sign differs from `a`.
        return if (((a xor b) and (a xor diff)) < 0L) {
            if (a < 0L) Long.MIN_VALUE else Long.MAX_VALUE
        } else {
            diff
        }
    }

    /**
     * Builds a [CareerGoalWorld] snapshot from Android's live `WorldEconomySummary`
     * and `List<LineSummary>`, then evaluates all 5 career milestones through
     * [CareerGoalEngine].
     */
    fun buildCareerMilestones(
        economy: WorldEconomySummary?,
        lines: List<LineSummary>,
        extras: CareerMilestoneExtras = CareerMilestoneExtras(),
    ): CareerMilestonesSnapshot {
        val today = GameTime.floorDivide(extras.now.seconds, GameTime.SECONDS_PER_DAY)
        val evaluatedDay = if (today == Long.MIN_VALUE) Long.MIN_VALUE else today - 1L

        val careerLines = lines.map { line ->
            CareerGoalLine(
                id = line.id,
                isFreight = line.isFreight,
                // CareerGoalEngine checks `assignedTrains.isNotEmpty()`; avoid allocating N boxed Longs.
                assignedTrains = if (line.assignedTrains > 0) listOf(1L) else emptyList(),
            )
        }
        val lineRecords = lines
            .filter { !it.isFreight }
            .sortedBy { it.id }
            .map { line ->
                val rev = line.yesterdayRevenueCents.coerceIn(0L, CareerGoalEngine.MAXIMUM_ACCRUED)
                val cost = line.yesterdayCostCents.coerceIn(0L, CareerGoalEngine.MAXIMUM_ACCRUED)
                val dayEntry = LineDay(
                    day = evaluatedDay,
                    tally = LineTally(
                        fareRevenue = Money(rev),
                        operatingCost = Money(cost),
                    ),
                )
                LineRecords(line = line.id, days = listOf(dayEntry))
            }
        val liquidNetCash = economy?.let {
            saturatingSubtract(it.balanceCents, it.loanCents.coerceAtLeast(0L))
        } ?: 0L
        val effectiveEquityCents = (extras.equityOverrideCents ?: liquidNetCash)
            .coerceIn(-CareerGoalEngine.MAXIMUM_ACCRUED, CareerGoalEngine.MAXIMUM_ACCRUED)

        val world = CareerGoalWorld(
            now = extras.now,
            totalResidents = (extras.totalResidents ?: 0L).coerceAtLeast(0L),
            equity = Money(effectiveEquityCents),
            museumExhibits = extras.museumExhibits?.coerceAtLeast(0),
            lines = careerLines,
            lineAccounts = LineAccounts(lines = lineRecords),
            acquiredRailway = (extras.acquiredRailwayCount ?: 0) > 0,
        )

        val lineSummary = CareerGoalEngine.profitableOperatingLineSummary(world, evaluatedDay)
        val defaultGoals: List<CareerGoal> = listOf(
            CareerGoal.Population(CareerGoal.DEFAULT_POPULATION_TARGET),
            CareerGoal.Equity(CareerGoal.DEFAULT_EQUITY_TARGET),
            CareerGoal.FullMuseum,
            CareerGoal.AllLinesProfitable(CareerGoal.DEFAULT_PROFITABLE_LINE_COUNT),
            CareerGoal.AcquireAllRealLines,
        )

        val cards = defaultGoals.map { goal ->
            when (goal) {
                is CareerGoal.Population -> {
                    val hasLive = extras.totalResidents != null
                    val current = world.totalResidents
                    val achieved = hasLive && CareerGoalEngine.isMet(goal, world, endingWith = evaluatedDay)
                    CareerMilestoneCardState(
                        kind = goal.kind,
                        goal = goal,
                        isAchieved = achieved,
                        current = current,
                        target = goal.count,
                        fraction = if (achieved) 1f else clampedFraction(current, goal.count),
                        dataSource = if (hasLive) CareerMilestoneDataSource.LIVE_ANDROID else CareerMilestoneDataSource.PENDING_C_ABI,
                    )
                }
                is CareerGoal.Equity -> {
                    val hasExact = extras.equityOverrideCents != null
                    val hasWorld = economy != null || hasExact
                    val current = if (hasWorld) world.equity.amount else 0L
                    val achieved = hasWorld && CareerGoalEngine.isMet(goal, world, endingWith = evaluatedDay)
                    CareerMilestoneCardState(
                        kind = goal.kind,
                        goal = goal,
                        isAchieved = achieved,
                        current = current,
                        target = goal.amount.amount,
                        fraction = if (achieved) 1f else clampedFraction(current, goal.amount.amount),
                        dataSource = when {
                            hasExact -> CareerMilestoneDataSource.LIVE_ANDROID
                            economy != null -> CareerMilestoneDataSource.ESTIMATED_CASH_EQUITY
                            else -> CareerMilestoneDataSource.PENDING_C_ABI
                        },
                    )
                }
                CareerGoal.FullMuseum -> {
                    val hasLive = extras.museumExhibits != null
                    val current = (world.museumExhibits ?: 0).toLong()
                    val target = CareerGoalEngine.EXHIBITS_COUNTED.toLong()
                    val achieved = hasLive && CareerGoalEngine.isMet(goal, world, endingWith = evaluatedDay)
                    CareerMilestoneCardState(
                        kind = goal.kind,
                        goal = goal,
                        isAchieved = achieved,
                        current = current,
                        target = target,
                        fraction = if (achieved) 1f else clampedFraction(current, target),
                        dataSource = if (hasLive) CareerMilestoneDataSource.LIVE_ANDROID else CareerMilestoneDataSource.PENDING_C_ABI,
                    )
                }
                is CareerGoal.AllLinesProfitable -> {
                    val denominator = maxOf(goal.minimumLines, lineSummary.operating.toLong())
                    val achieved = economy != null && CareerGoalEngine.isMet(goal, world, endingWith = evaluatedDay)
                    CareerMilestoneCardState(
                        kind = goal.kind,
                        goal = goal,
                        isAchieved = achieved,
                        current = lineSummary.profitable.toLong(),
                        target = denominator,
                        fraction = if (achieved) 1f else clampedFraction(lineSummary.profitable.toLong(), denominator),
                        dataSource = if (economy != null) CareerMilestoneDataSource.LIVE_ANDROID else CareerMilestoneDataSource.PENDING_C_ABI,
                        operatingPassengerLines = lineSummary.operating,
                        profitablePassengerLines = lineSummary.profitable,
                    )
                }
                CareerGoal.AcquireAllRealLines -> {
                    val remaining = extras.remainingAcquirableRealLines?.coerceAtLeast(0L)
                    val acquired = (extras.acquiredRailwayCount ?: 0).coerceAtLeast(0)
                    val hasLive = remaining != null && extras.acquiredRailwayCount != null
                    val total = if (hasLive) acquired + remaining.coerceAtMost(Int.MAX_VALUE.toLong()).toInt() else null
                    val achieved = hasLive && CareerGoalEngine.isMet(
                        goal,
                        world,
                        endingWith = evaluatedDay,
                        remainingAcquirableRealLines = remaining,
                    )
                    val target = (total ?: 1).coerceAtLeast(1).toLong()
                    CareerMilestoneCardState(
                        kind = goal.kind,
                        goal = goal,
                        isAchieved = achieved,
                        current = acquired.toLong(),
                        target = target,
                        fraction = when {
                            achieved -> 1f
                            total != null && total > 0 -> clampedFraction(acquired.toLong(), total.toLong())
                            else -> 0f
                        },
                        dataSource = if (hasLive) CareerMilestoneDataSource.LIVE_ANDROID else CareerMilestoneDataSource.PENDING_C_ABI,
                        acquiredRealLines = acquired,
                        totalRealLines = total,
                    )
                }
            }
        }

        return CareerMilestonesSnapshot(
            hasActiveWorld = economy != null,
            isManagedCompany = economy?.managementMode ?: false,
            unlimitedFunds = economy?.unlimitedFunds ?: false,
            milestones = cards,
        )
    }

    /**
     * Builds the filterable 41-achievement UI state for the Achievements tab.
     */
    fun buildAchievementsView(
        facts: AchievementFacts?,
        unlocked: Map<String, Long>,
        selectedCategory: AchievementCategory? = null,
        unlockFilter: AchievementUnlockFilter = AchievementUnlockFilter.ALL,
    ): AchievementsViewState {
        val reason = AchievementsEngine.ineligibilityReason(facts)
        val summary = AchievementsEngine.summarize(unlocked = unlocked, ineligibilityReason = reason)
        val filtered = AchievementsEngine.all
            .asSequence()
            .filter { def -> selectedCategory == null || def.category == selectedCategory }
            .map { def ->
                val unlockedAt = unlocked[def.id]
                val isUnlocked = unlockedAt != null
                val progress = if (!isUnlocked && facts != null) def.progressOf(facts) else null
                AchievementRowState(
                    definition = def,
                    isUnlocked = isUnlocked,
                    unlockedAtEpochSeconds = unlockedAt,
                    unlockedDateText = formatUnlockDate(unlockedAt),
                    progress = progress,
                    progressText = progress?.formatText(),
                    percent = AchievementsEngine.percent(def, isUnlocked, facts),
                )
            }
            .filter { row ->
                when (unlockFilter) {
                    AchievementUnlockFilter.ALL -> true
                    AchievementUnlockFilter.UNLOCKED -> row.isUnlocked
                    AchievementUnlockFilter.LOCKED -> !row.isUnlocked
                }
            }
            .toList()

        return AchievementsViewState(
            unlockedCount = summary.unlockedCount,
            totalCount = summary.totalCount,
            earnedPoints = summary.earnedPoints,
            totalPoints = summary.totalPoints,
            overallFraction = summary.fraction,
            ineligibilityReason = reason,
            selectedCategory = selectedCategory,
            unlockFilter = unlockFilter,
            categories = summary.categorySummaries,
            items = filtered,
        )
    }

    private fun clampedFraction(current: Long, target: Long): Float {
        if (target <= 0L || current <= 0L) return 0f
        return (current.toDouble() / target.toDouble()).toFloat().coerceIn(0f, 1f)
    }
}
