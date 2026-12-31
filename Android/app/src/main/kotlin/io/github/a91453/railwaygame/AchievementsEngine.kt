package io.github.a91453.railwaygame

/*
 * Decision 2480: Android 1.0 permanent achievements engine (1:1 aligned with
 * iOS `Sources/GamePresentation/Achievements.swift` and
 * `Sources/GamePresentation/GameCenterMapping.swift` — all 41 achievements,
 * 850 total points, same IDs, order, thresholds, eligibility rules, and
 * monotonic unlock semantics).
 *
 * Pure Kotlin: zero `android.*` or `androidx.*` imports so every rule runs on
 * the JVM in milliseconds. Nothing here modifies GameCore or save formats.
 */

/** Logical grouping for the 41 achievements in the Goals & Achievements panel. */
internal enum class AchievementCategory {
    RIDERSHIP,
    NETWORK,
    COMPANY_CITY,
    CHALLENGES,
    TOURISM,
    ENTERPRISE_FINANCE,
}

/**
 * Whether an achievement is currently evaluated live from Android's exposed
 * `WorldEconomySummary` / `LineSummary` / `MiniMapLineStops` snapshot, or
 * reserved for future C ABI exposure while preserving its full iOS rule and
 * persistent unlock record.
 */
internal enum class AchievementEvaluationSource {
    LIVE_ANDROID,
    PENDING_C_ABI,
}

/** How progress towards a threshold is formatted. */
internal enum class AchievementProgressKind {
    COUNT,
    LENGTH_METRES,
    MONEY_CENTS,
    STARS_HUNDREDTHS,
    FLAG,
}

/** Why a game does not count achievements (iOS `GameMenuLayout.achievementsNote` & `GameLauncher.checkAchievements`). */
internal enum class AchievementIneligibilityReason {
    UNLIMITED_FUNDS,
    EASED_RULES,
    WHOLE_TAIWAN,
    WHOLE_MAP_OPEN,
    DEMO_GAME,
    TUTORIAL_OR_LESSON,
}

/** Clamped progress reading towards a counted achievement. */
internal data class AchievementProgress(
    val current: Long,
    val target: Long,
    val kind: AchievementProgressKind,
) {
    val fraction: Float
        get() = if (target <= 0L) 0f else (current.coerceIn(0L, target).toDouble() / target.toDouble()).toFloat().coerceIn(0f, 1f)

    /** Formats progress as iOS `Achievement.progressText(of:)` does (ASCII digits, no locale). */
    fun formatText(): String {
        val safeCurrent = current.coerceIn(0L, target.coerceAtLeast(0L))
        val safeTarget = target.coerceAtLeast(0L)
        return when (kind) {
            AchievementProgressKind.MONEY_CENTS ->
                "${AdvisorText.moneyText(safeCurrent)} / ${AdvisorText.moneyText(safeTarget)}"
            AchievementProgressKind.STARS_HUNDREDTHS ->
                "${formatStars(safeCurrent)} / ${formatStars(safeTarget)} ★"
            AchievementProgressKind.LENGTH_METRES ->
                "${formatKilometres(safeCurrent)} / ${formatKilometres(safeTarget)} km"
            AchievementProgressKind.COUNT, AchievementProgressKind.FLAG ->
                "${AdvisorText.grouped(safeCurrent)} / ${AdvisorText.grouped(safeTarget)}"
        }
    }

    companion object {
        private fun formatKilometres(metres: Long): String {
            val safe = metres.coerceAtLeast(0L)
            val tenths = safe / 100L
            return "${AdvisorText.grouped(tenths / 10L)}.${tenths % 10L}"
        }

        private fun formatStars(hundredths: Long): String {
            val safe = hundredths.coerceAtLeast(0L)
            return "${safe / 100L}.${(safe % 100L) / 10L}"
        }
    }
}

/**
 * Snapshot of world metrics checked against all 41 achievements (1:1 mirror of
 * iOS `AchievementFacts` + `CompanyFigures` + eligibility flags).
 */
internal data class AchievementFacts(
    val bestDayRiders: Long = 0L,
    val trackMetres: Long = 0L,
    val stations: Int = 0,
    val hasDeliveredFreight: Boolean = false,
    val companyBuildings: Int = 0,
    val tilesBought: Int = 0,
    val towerByAStation: Boolean = false,
    val typhoonSeasonOverDebtFree: Boolean = false,
    val hasRingLine: Boolean = false,
    val hasEarlyLine: Boolean = false,
    val hasOvernightLine: Boolean = false,
    val hasHighSpeedTrain: Boolean = false,
    val mostLinesAtAStation: Int = 0,
    val longestLineMetres: Long = 0L,
    val mostStopsOnALine: Int = 0,
    val trains: Int = 0,
    val completedGold: Boolean = false,
    val completedScenario: String? = null,
    val hasTourism: Boolean = false,
    val touristsYesterday: Long = 0L,
    val touristsInAYear: Long = 0L,
    val bestSouvenirShop: Int = 0,
    val bestStars: Int = 0,
    val subsidiaries: Int = 0,
    val subsidiaryKinds: Int = 0,
    val bestSubsidiaryProfitCents: Long = 0L,
    val hasRollingStockEconomics: Boolean = false,
    val trainTypes: Int = 0,
    val longestTrainCars: Int = 0,
    val rollingStockCostCents: Long = 0L,
    val zonedCellsBuilt: Int = 0,
    val yearEndAllA: Boolean = false,
    val profitGrowthYears: Int = 0,
    val unlimitedFunds: Boolean = false,
    val easedRules: Boolean = false,
    val wholeTaiwan: Boolean = false,
    val wholeMapOpen: Boolean = false,
    val isDemo: Boolean = false,
    val isTutorialOrLesson: Boolean = false,
) {
    companion object {
        /**
         * Builds facts strictly from Android's live `GoalsPanelProps` streams.
         * Metrics not yet exposed via C ABI remain at safe zero/false defaults
         * so Android never fabricates false unlocks.
         */
        fun fromAndroidLive(
            economy: WorldEconomySummary,
            lines: List<LineSummary>,
            stops: Map<Long, MiniMapLineStops>,
            easedRules: Boolean = false,
            wholeTaiwan: Boolean = false,
            wholeMapOpen: Boolean = false,
            isDemo: Boolean = false,
            isTutorialOrLesson: Boolean = false,
        ): AchievementFacts {
            val passengerLines = lines.filter { !it.isFreight }
            val linesAtStation = HashMap<Int, Int>()
            var maxStops = 0
            var ringRunning = false
            var highSpeedRunning = false
            for (line in passengerLines) {
                val stopCount = line.stopCount.coerceAtLeast(0)
                if (stopCount > maxStops) maxStops = stopCount
                val running = line.assignedTrains > 0 || line.activeTrains > 0
                if (running) {
                    if (line.isRing) ringRunning = true
                    if (line.isHighSpeed) highSpeedRunning = true
                }
                stops[line.id]?.stationIndices.orEmpty().toSet().forEach { stationIndex ->
                    linesAtStation.merge(stationIndex, 1, Int::plus)
                }
            }
            val freightDelivered = lines.any { line ->
                line.isFreight && (line.todayRevenueCents > 0L || line.yesterdayRevenueCents > 0L)
            }
            val bestDay = maxOf(
                economy.todayFareTrips.coerceAtLeast(0L),
                economy.yesterdayFareTrips.coerceAtLeast(0L),
            )
            return AchievementFacts(
                bestDayRiders = bestDay,
                stations = economy.passengerStationCount.coerceAtLeast(0),
                hasDeliveredFreight = freightDelivered,
                hasRingLine = ringRunning,
                hasHighSpeedTrain = highSpeedRunning,
                mostLinesAtAStation = linesAtStation.values.maxOrNull() ?: 0,
                mostStopsOnALine = maxStops,
                trains = economy.trainCount.coerceAtLeast(0),
                unlimitedFunds = economy.unlimitedFunds,
                easedRules = easedRules,
                wholeTaiwan = wholeTaiwan,
                wholeMapOpen = wholeMapOpen,
                isDemo = isDemo,
                isTutorialOrLesson = isTutorialOrLesson,
            )
        }
    }
}

/** Definition of one permanent achievement, 1:1 with iOS `Achievement`. */
internal data class AchievementDefinition(
    val id: String,
    val category: AchievementCategory,
    val points: Int,
    val progressKind: AchievementProgressKind,
    val target: Long?,
    val evaluationSource: AchievementEvaluationSource,
    val needsTourism: Boolean = false,
    val needsRollingStockEconomics: Boolean = false,
    private val valueReader: ((AchievementFacts) -> Long)? = null,
    private val flagPredicate: ((AchievementFacts) -> Boolean)? = null,
) {
    /** Whether a game with [facts] lists/evaluates this mark (iOS `Achievement.isListed(for:)`). */
    fun isListed(facts: AchievementFacts?): Boolean {
        if (facts == null) return true
        return (facts.hasTourism || !needsTourism) && (facts.hasRollingStockEconomics || !needsRollingStockEconomics)
    }

    /** Whether [facts] satisfy this achievement's own condition (independent of game eligibility). */
    fun isConditionMet(facts: AchievementFacts): Boolean {
        if (!isListed(facts)) return false
        val reader = valueReader
        val need = target
        return when {
            reader != null && need != null -> reader(facts) >= need
            flagPredicate != null -> flagPredicate.invoke(facts)
            else -> false
        }
    }

    /** Progress reading for counted marks, or `null` for flag marks (iOS `Achievement.progress(of:)`). */
    fun progressOf(facts: AchievementFacts): AchievementProgress? {
        val reader = valueReader ?: return null
        val need = target ?: return null
        if (need <= 0L) return null
        val raw = reader(facts).coerceIn(0L, need)
        return AchievementProgress(current = raw, target = need, kind = progressKind)
    }
}

/** Aggregate progress for one [AchievementCategory]. */
internal data class AchievementCategorySummary(
    val category: AchievementCategory,
    val unlockedCount: Int,
    val totalCount: Int,
    val earnedPoints: Int,
    val totalPoints: Int,
) {
    val fraction: Float
        get() = if (totalCount <= 0) 0f else (unlockedCount.toFloat() / totalCount.toFloat()).coerceIn(0f, 1f)
}

/** Result of summarizing or evaluating all 41 achievements against current facts and records. */
internal data class AchievementsEvaluation(
    val unlockedCount: Int,
    val totalCount: Int,
    val earnedPoints: Int,
    val totalPoints: Int,
    val categorySummaries: List<AchievementCategorySummary>,
    val newlyUnlocked: List<AchievementDefinition>,
    val mergedUnlocked: Map<String, Long>,
    val ineligibilityReason: AchievementIneligibilityReason?,
) {
    val fraction: Float
        get() = if (totalCount <= 0) 0f else (unlockedCount.toFloat() / totalCount.toFloat()).coerceIn(0f, 1f)
}

/** All 41 achievements, eligibility checks, percent math, and evaluation diffing. */
internal object AchievementsEngine {
    /** iOS `Achievement.businessProfit`: NT$ 3,000,000 in cents. */
    const val BUSINESS_PROFIT_CENTS: Long = 300_000_000L

    /** iOS `Achievement.fleetInvestment`: NT$ 15,000,000 in cents. */
    const val FLEET_INVESTMENT_CENTS: Long = 1_500_000_000L

    /** iOS `Tourism.maximumSouvenirLevel`. */
    const val MAXIMUM_SOUVENIR_LEVEL: Long = 2L

    /** iOS `GameCenterMapping.points` total across all 41 achievements. */
    const val TOTAL_POINTS: Int = 850

    /** iOS `Achievement.all.count`. */
    const val TOTAL_COUNT: Int = 41

    private fun count(
        id: String,
        category: AchievementCategory,
        points: Int,
        need: Long,
        kind: AchievementProgressKind = AchievementProgressKind.COUNT,
        source: AchievementEvaluationSource = AchievementEvaluationSource.PENDING_C_ABI,
        needsTourism: Boolean = false,
        needsRollingStockEconomics: Boolean = false,
        reader: (AchievementFacts) -> Long,
    ): AchievementDefinition = AchievementDefinition(
        id = id,
        category = category,
        points = points,
        progressKind = kind,
        target = need,
        evaluationSource = source,
        needsTourism = needsTourism,
        needsRollingStockEconomics = needsRollingStockEconomics,
        valueReader = reader,
    )

    private fun flag(
        id: String,
        category: AchievementCategory,
        points: Int,
        source: AchievementEvaluationSource = AchievementEvaluationSource.PENDING_C_ABI,
        predicate: (AchievementFacts) -> Boolean,
    ): AchievementDefinition = AchievementDefinition(
        id = id,
        category = category,
        points = points,
        progressKind = AchievementProgressKind.FLAG,
        target = null,
        evaluationSource = source,
        flagPredicate = predicate,
    )

    /** All 41 achievements in the exact canonical order of iOS `Achievement.all`. */
    val all: List<AchievementDefinition> = listOf(
        // Ridership (5)
        count("firstFare", AchievementCategory.RIDERSHIP, 5, 1L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.bestDayRiders },
        count("riders1k", AchievementCategory.RIDERSHIP, 10, 1_000L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.bestDayRiders },
        count("riders10k", AchievementCategory.RIDERSHIP, 20, 10_000L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.bestDayRiders },
        count("riders100k", AchievementCategory.RIDERSHIP, 40, 100_000L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.bestDayRiders },
        count("riders1m", AchievementCategory.RIDERSHIP, 80, 1_000_000L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.bestDayRiders },
        // Track & Network (15)
        count("track10", AchievementCategory.NETWORK, 5, 10_000L, AchievementProgressKind.LENGTH_METRES) { it.trackMetres },
        count("track50", AchievementCategory.NETWORK, 15, 50_000L, AchievementProgressKind.LENGTH_METRES) { it.trackMetres },
        count("track200", AchievementCategory.NETWORK, 30, 200_000L, AchievementProgressKind.LENGTH_METRES) { it.trackMetres },
        count("track1000", AchievementCategory.NETWORK, 80, 1_000_000L, AchievementProgressKind.LENGTH_METRES) { it.trackMetres },
        count("longLine", AchievementCategory.NETWORK, 25, 50_000L, AchievementProgressKind.LENGTH_METRES) { it.longestLineMetres },
        count("stoppingLine", AchievementCategory.NETWORK, 15, 20L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.mostStopsOnALine.toLong() },
        flag("earlyBird", AchievementCategory.NETWORK, 10) { it.hasEarlyLine },
        flag("nightOwl", AchievementCategory.NETWORK, 10) { it.hasOvernightLine },
        flag("ringLine", AchievementCategory.NETWORK, 15, source = AchievementEvaluationSource.LIVE_ANDROID) { it.hasRingLine },
        count("hub", AchievementCategory.NETWORK, 15, 3L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.mostLinesAtAStation.toLong() },
        flag("highSpeed", AchievementCategory.NETWORK, 15, source = AchievementEvaluationSource.LIVE_ANDROID) { it.hasHighSpeedTrain },
        count("fleet20", AchievementCategory.NETWORK, 15, 20L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.trains.toLong() },
        count("stations25", AchievementCategory.NETWORK, 10, 25L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.stations.toLong() },
        count("stations50", AchievementCategory.NETWORK, 20, 50L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.stations.toLong() },
        count("stations100", AchievementCategory.NETWORK, 40, 100L, source = AchievementEvaluationSource.LIVE_ANDROID) { it.stations.toLong() },
        // Company & City (6)
        count("firstBuilding", AchievementCategory.COMPANY_CITY, 10, 1L) { it.companyBuildings.toLong() },
        flag("firstFreight", AchievementCategory.COMPANY_CITY, 10, source = AchievementEvaluationSource.LIVE_ANDROID) { it.hasDeliveredFreight },
        count("cityPlanner", AchievementCategory.COMPANY_CITY, 10, 10L) { it.zonedCellsBuilt.toLong() },
        count("firstTile", AchievementCategory.COMPANY_CITY, 10, 1L) { it.tilesBought.toLong() },
        flag("tower", AchievementCategory.COMPANY_CITY, 15) { it.towerByAStation },
        flag("typhoonSeason", AchievementCategory.COMPANY_CITY, 15) { it.typhoonSeasonOverDebtFree },
        // Challenges & Historical Scenarios (3)
        flag("challengeGold", AchievementCategory.CHALLENGES, 40) { it.completedGold },
        flag("pingxi", AchievementCategory.CHALLENGES, 30) { it.completedScenario == "history.pingxi" },
        flag("liuMingchuan", AchievementCategory.CHALLENGES, 30) { it.completedScenario == "history.liuMingchuan" },
        // Tourism (4)
        count("firstTourists", AchievementCategory.TOURISM, 10, 1L, needsTourism = true) { it.touristsYesterday },
        count("tourists100k", AchievementCategory.TOURISM, 25, 100_000L, needsTourism = true) { it.touristsInAYear },
        count("souvenirShop", AchievementCategory.TOURISM, 15, MAXIMUM_SOUVENIR_LEVEL, needsTourism = true) { it.bestSouvenirShop.toLong() },
        count("fiveStars", AchievementCategory.TOURISM, 25, 500L, AchievementProgressKind.STARS_HUNDREDTHS, needsTourism = true) { it.bestStars.toLong() },
        // Enterprise, Fleet Economics & Finance (8)
        count("firstSubsidiary", AchievementCategory.ENTERPRISE_FINANCE, 10, 1L) { it.subsidiaries.toLong() },
        count("allBusinesses", AchievementCategory.ENTERPRISE_FINANCE, 25, 3L) { it.subsidiaryKinds.toLong() },
        count("businessProfit", AchievementCategory.ENTERPRISE_FINANCE, 25, BUSINESS_PROFIT_CENTS, AchievementProgressKind.MONEY_CENTS) { it.bestSubsidiaryProfitCents },
        count("mixedFleet", AchievementCategory.ENTERPRISE_FINANCE, 10, 3L, needsRollingStockEconomics = true) { it.trainTypes.toLong() },
        count("longTrain", AchievementCategory.ENTERPRISE_FINANCE, 10, 10L, needsRollingStockEconomics = true) { it.longestTrainCars.toLong() },
        count("fleetInvestment", AchievementCategory.ENTERPRISE_FINANCE, 10, FLEET_INVESTMENT_CENTS, AchievementProgressKind.MONEY_CENTS, needsRollingStockEconomics = true) { it.rollingStockCostCents },
        flag("yearEndAllA", AchievementCategory.ENTERPRISE_FINANCE, 20) { it.yearEndAllA },
        count("profitGrowth3", AchievementCategory.ENTERPRISE_FINANCE, 20, 3L) { it.profitGrowthYears.toLong() },
    )

    private val byId: Map<String, AchievementDefinition> = all.associateBy { it.id }

    fun named(id: String): AchievementDefinition? = byId[id]

    /**
     * Why [facts] cannot unlock achievements, in iOS `GameMenuLayout.achievementsNote`
     * priority order, or `null` when standard achievement tracking is active.
     */
    fun ineligibilityReason(facts: AchievementFacts?): AchievementIneligibilityReason? {
        if (facts == null) return null
        return when {
            facts.unlimitedFunds -> AchievementIneligibilityReason.UNLIMITED_FUNDS
            facts.easedRules -> AchievementIneligibilityReason.EASED_RULES
            facts.wholeTaiwan -> AchievementIneligibilityReason.WHOLE_TAIWAN
            facts.wholeMapOpen -> AchievementIneligibilityReason.WHOLE_MAP_OPEN
            facts.isDemo -> AchievementIneligibilityReason.DEMO_GAME
            facts.isTutorialOrLesson -> AchievementIneligibilityReason.TUTORIAL_OR_LESSON
            else -> null
        }
    }

    /**
     * Whole percent towards [definition]: 100 once unlocked, else rounded down
     * and capped at 99 (1:1 with iOS `GameCenterMapping.percent`, overflow-safe).
     */
    fun percent(definition: AchievementDefinition, isUnlocked: Boolean, facts: AchievementFacts?): Int {
        if (isUnlocked) return 100
        if (facts == null || !definition.isListed(facts)) return 0
        val progress = definition.progressOf(facts) ?: return 0
        if (progress.target <= 0L) return 0
        val pct = ((progress.current.coerceIn(0L, progress.target).toDouble() / progress.target.toDouble()) * 100.0).toInt()
        return pct.coerceIn(0, 99)
    }

    /**
     * Evaluates [facts] against [existingUnlocked] (map of achievement ID to
     * unlock epoch seconds) and returns newly unlocked items plus complete
     * summary metrics. Never removes any existing unlock (including unknown IDs).
     */
    fun evaluate(
        facts: AchievementFacts?,
        existingUnlocked: Map<String, Long>,
        nowEpochSeconds: Long,
        allowedIds: Set<String>? = null,
    ): AchievementsEvaluation {
        val reason = ineligibilityReason(facts)
        val safeTimestamp = nowEpochSeconds.coerceAtLeast(0L)
        val newlyUnlocked = if (facts != null && reason == null) {
            all.filter { def ->
                def.id !in existingUnlocked &&
                    (allowedIds == null || def.id in allowedIds) &&
                    def.isConditionMet(facts)
            }
        } else {
            emptyList()
        }
        val merged = LinkedHashMap<String, Long>(existingUnlocked.size + newlyUnlocked.size)
        for ((id, ts) in existingUnlocked) {
            merged[id] = ts.coerceAtLeast(0L)
        }
        for (def in newlyUnlocked) {
            merged[def.id] = safeTimestamp
        }
        return summarize(merged, newlyUnlocked, reason)
    }

    /** Summarizes [unlocked] without unlocking anything new. */
    fun summarize(
        unlocked: Map<String, Long>,
        newlyUnlocked: List<AchievementDefinition> = emptyList(),
        ineligibilityReason: AchievementIneligibilityReason? = null,
    ): AchievementsEvaluation {
        var unlockedCount = 0
        var earnedPoints = 0
        val summaries = AchievementCategory.entries.map { category ->
            val inCategory = all.filter { it.category == category }
            var catUnlocked = 0
            var catPoints = 0
            var catTotalPoints = 0
            for (def in inCategory) {
                catTotalPoints += def.points
                if (def.id in unlocked) {
                    catUnlocked += 1
                    catPoints += def.points
                }
            }
            unlockedCount += catUnlocked
            earnedPoints += catPoints
            AchievementCategorySummary(
                category = category,
                unlockedCount = catUnlocked,
                totalCount = inCategory.size,
                earnedPoints = catPoints,
                totalPoints = catTotalPoints,
            )
        }
        return AchievementsEvaluation(
            unlockedCount = unlockedCount,
            totalCount = all.size,
            earnedPoints = earnedPoints,
            totalPoints = TOTAL_POINTS,
            categorySummaries = summaries,
            newlyUnlocked = newlyUnlocked,
            mergedUnlocked = unlocked,
            ineligibilityReason = ineligibilityReason,
        )
    }
}
