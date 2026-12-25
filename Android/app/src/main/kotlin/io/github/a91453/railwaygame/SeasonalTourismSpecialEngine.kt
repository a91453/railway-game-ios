package io.github.a91453.railwaygame

/*
 * Decision 2096: iOS decision 1591's seasonal specials board
 * (`SeasonalTourismSpecialEngine.swift`), ported one to one. From the month
 * and the stations the player has opened it says which specials run now,
 * which start next month, whether the network can run each one or which
 * stations it still lacks, how many extra sightseers to expect and how many
 * extra sets to add. Whole numbers only; every input is clamped so no product
 * overflows a `Long`. iOS reads the month and the stations from `GameWorld`;
 * Android, which has no Kotlin `GameWorld`, is handed them.
 */

/** One station as the board reads it (iOS `GameWorld.stations`' name, `isDepot` and `operationMode == .closed`). */
data class SeasonalTourismStationSnapshot(val name: String, val isDepot: Boolean, val isClosed: Boolean)

object SeasonalTourismSpecialEngine {
    /** Where a special stands in the month asked about. */
    enum class Phase(val rawValue: Int) {
        /** It runs this month. */
        IN_SEASON(0),

        /** It does not run this month but does next month. */
        NEXT_MONTH(1),

        /** Neither. */
        OFF_SEASON(2),
        ;

        val title: SeasonalTourismText
            get() = when (this) {
                IN_SEASON -> SeasonalTourismText("In season", "當季進行中", "開催中")
                NEXT_MONTH -> SeasonalTourismText("Next month", "下月預告", "来月予告")
                OFF_SEASON -> SeasonalTourismText("Off season", "非當季", "シーズン外")
            }

        fun title(language: AdvisorLanguage): String = title.text(language)
    }

    /** One special as the board shows it. */
    data class Status(
        val spec: SeasonalTourismSpecialSpec,
        val phase: Phase,
        /** Its stations the player has opened, in running order. */
        val openedStations: List<SeasonalTourismStop>,
        /** Its stations the player has not, in running order. */
        val missingStations: List<SeasonalTourismStop>,
        /** The share of its stations opened, in basis points. */
        val coverageBasisPoints: Int,
        /** Whether enough of its stations are open for it to run. */
        val isEligible: Boolean,
        /** The extra sightseers a day in season (or, a month ahead, when it starts); 0 off season. */
        val expectedExtraVisitors: Int,
        /** The extra sets to add, at most the suggested extra runs; 0 when it cannot run or is off season. */
        val recommendedConsists: Int,
    ) {
        val id: String get() = spec.id

        /** How many more stations it needs before it can run. */
        val stationsStillNeeded: Int get() = maxOf(0, spec.requiredStationCount - openedStations.size)

        /** "Ready to run" or the stations it still needs, for the board. */
        fun readinessText(language: AdvisorLanguage): String {
            if (isEligible) return SeasonalTourismText("Ready to run", "已滿足行駛條件", "運行条件クリア").text(language)
            val separator = language.pick(", ", "、", "・")
            val names = missingStations.joinToString(separator) { it.name(language) }
            val count = stationsStillNeeded
            return SeasonalTourismText(
                "Open $count more of: $names",
                "尚缺 $count 站：$names",
                "あと $count 駅を開業：$names",
            ).text(language)
        }

        /** The forecast line: extra sightseers and extra sets. */
        fun forecastText(language: AdvisorLanguage): String {
            val visitors = expectedExtraVisitors
            val sets = recommendedConsists
            return SeasonalTourismText(
                "+$visitors sightseers a day · $sets extra trains",
                "每日觀光客 +$visitors 人・建議加開 $sets 列",
                "観光客 1日 +$visitors 人・増発 $sets 本",
            ).text(language)
        }

        /** "Weekends" for a special that runs only on weekends and holidays, otherwise "Daily". */
        fun daysText(language: AdvisorLanguage): String =
            if (spec.weekendsOnly) {
                SeasonalTourismText("Weekends", "週末行駛", "土休日運行").text(language)
            } else {
                SeasonalTourismText("Daily", "每日行駛", "毎日運行").text(language)
            }
    }

    // region Month

    /** `month` brought into 1 to 12 (13 is 1, 0 is 12). */
    fun normalizedMonth(month: Int): Int = ((month - 1) % 12 + 12) % 12 + 1

    /** The month after `month`, 1 to 12. */
    fun monthAfter(month: Int): Int = normalizedMonth(normalizedMonth(month) + 1)

    /** Where `spec` stands in `month`. */
    fun phase(spec: SeasonalTourismSpecialSpec, inMonth: Int): Phase {
        val month = normalizedMonth(inMonth)
        if (spec.runs(month)) return Phase.IN_SEASON
        if (spec.runs(monthAfter(month))) return Phase.NEXT_MONTH
        return Phase.OFF_SEASON
    }

    // endregion

    // region Stations

    /** The names of the open passenger stations: not a depot, not closed. */
    fun openedStationNames(stations: List<SeasonalTourismStationSnapshot>): List<String> =
        stations.filter { !it.isDepot && !it.isClosed }.map { it.name }

    /** `names` as the keys stations are matched by (臺 read as 台, no spaces, lower case). */
    fun stationKeys(names: Iterable<String>): Set<String> {
        val keys = LinkedHashSet<String>()
        for (name in names) {
            val key = SeasonalTourismStationKey.stationKey(name)
            if (key.isNotEmpty()) keys.add(key)
        }
        return keys
    }

    // endregion

    // region Arithmetic

    /**
     * The extra sightseers a day: base × (peak − 1×) × coverage, rounded
     * down. The peak is clamped to 1× to 3×, the base to 0 to 1,000,000 and
     * the coverage to 0 to 10,000, so the product stays far inside `Long`.
     */
    fun expectedExtraVisitors(baseDailyVisitors: Int, peakDemandBasisPoints: Int, coverageBasisPoints: Int): Int {
        val scale = SeasonalTourismSpecialSpec.BASIS_POINT_SCALE.toLong()
        val base = baseDailyVisitors.coerceIn(0, 1_000_000).toLong()
        val peak = peakDemandBasisPoints.coerceIn(
            SeasonalTourismSpecialSpec.BASIS_POINT_SCALE,
            SeasonalTourismSpecialSpec.MAXIMUM_PEAK_BASIS_POINTS,
        ).toLong()
        val coverage = coverageBasisPoints.coerceIn(0, SeasonalTourismSpecialSpec.BASIS_POINT_SCALE).toLong()
        return (base * (peak - scale) * coverage / (scale * scale)).toInt()
    }

    /** The extra sets for `extraVisitors`: their seats rounded up to whole sets, at most `cap`. */
    fun recommendedConsists(extraVisitors: Int, seatsPerConsist: Int, cap: Int): Int {
        if (extraVisitors <= 0 || seatsPerConsist <= 0 || cap <= 0) return 0
        val sets = (extraVisitors - 1) / seatsPerConsist + 1
        return minOf(sets, cap)
    }

    /** The share of `opened` among `total`, in basis points. */
    fun coverageBasisPoints(opened: Int, total: Int): Int {
        if (total <= 0) return 0
        val clamped = opened.coerceIn(0, total)
        // Swift's `*` stops the program on overflow; `multiplyExact` throws instead.
        return Math.multiplyExact(clamped, SeasonalTourismSpecialSpec.BASIS_POINT_SCALE) / total
    }

    // endregion

    // region Board

    /** `spec` in `month` for a player whose open stations have `stationKeys`. */
    fun status(spec: SeasonalTourismSpecialSpec, inMonth: Int, stationKeys: Set<String>): Status {
        val phase = phase(spec, inMonth)
        val opened = ArrayList<SeasonalTourismStop>()
        val missing = ArrayList<SeasonalTourismStop>()
        for (stop in spec.stations) {
            if (stop.matches(stationKeys)) opened.add(stop) else missing.add(stop)
        }
        val coverage = coverageBasisPoints(opened.size, spec.stations.size)
        val eligible = opened.size >= spec.requiredStationCount
        val visitors = if (phase == Phase.OFF_SEASON) {
            0
        } else {
            expectedExtraVisitors(spec.baseDailyVisitors, spec.peakDemandBasisPoints, coverage)
        }
        val consists = if (eligible) recommendedConsists(visitors, spec.seatsPerConsist, spec.suggestedExtraRuns) else 0
        return Status(spec, phase, opened, missing, coverage, eligible, visitors, consists)
    }

    /** Every contract of `catalog` (of `region`, when given) in `month`, off season too, in catalog order. */
    fun statuses(
        inMonth: Int,
        openedStationNames: List<String>,
        region: SeasonalTourismRegion? = null,
        catalog: List<SeasonalTourismSpecialSpec> = SeasonalTourismSpecialSpec.catalog,
    ): List<Status> {
        val keys = stationKeys(openedStationNames)
        return catalog.filter { region == null || it.region == region }.map { status(it, inMonth, keys) }
    }

    /**
     * The board: the specials running in `month` and those starting the
     * month after, running ones first, then those that can run, then the
     * catalog's order.
     */
    fun board(
        inMonth: Int,
        openedStationNames: List<String>,
        region: SeasonalTourismRegion? = null,
        catalog: List<SeasonalTourismSpecialSpec> = SeasonalTourismSpecialSpec.catalog,
    ): List<Status> =
        statuses(inMonth, openedStationNames, region, catalog)
            .withIndex()
            .filter { it.value.phase != Phase.OFF_SEASON }
            .sortedWith(
                compareBy<IndexedValue<Status>> { it.value.phase.rawValue }
                    .thenBy { if (it.value.isEligible) 0 else 1 }
                    .thenBy { it.index },
            )
            .map { it.value }

    /**
     * The board for a game whose month is `month` and whose stations are
     * `stations` (iOS `board(for: world, region:)`; a separate name, as both
     * would erase to the same JVM signature).
     */
    fun boardFor(
        month: Int,
        stations: List<SeasonalTourismStationSnapshot>,
        region: SeasonalTourismRegion? = null,
    ): List<Status> = board(inMonth = month, openedStationNames = openedStationNames(stations), region = region)

    // endregion
}
