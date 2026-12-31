package io.github.a91453.railwaygame

/*
 * Decision 2131 (Android 1:1 port of iOS decision 118 and follow-ups,
 * `Sources/GamePresentation/StationMasterAdvice.swift`): the station master,
 * one character who says in a single sentence the one thing most worth doing
 * now, evaluated purely from a world snapshot with nothing stored.
 *
 * Reuses [AdvisorLanguage], [AdvisorText], [HolidayKind], and
 * [GameHolidayCalendar]. Japanese strings match iOS `Translations/Japanese_*.swift`
 * verbatim (falling back to English when iOS's table has no entry, mirroring
 * `DisplayLanguage.text`). Not wired into an Android screen yet.
 */

/** A 2D map coordinate in world units (mirrors iOS `PlanPoint`). */
data class StationMasterPlanPoint(val x: Long, val y: Long)

/** The eight compass points (mirrors iOS `UnservedCluster.Compass`). */
enum class StationMasterCompass(val rawValue: Int) {
    EAST(0),
    NORTHEAST(1),
    NORTH(2),
    NORTHWEST(3),
    WEST(4),
    SOUTHWEST(5),
    SOUTH(6),
    SOUTHEAST(7),
    ;

    fun title(language: AdvisorLanguage): String = when (this) {
        EAST -> language.pick("east", "東", "東")
        NORTHEAST -> language.pick("northeast", "東北", "北東")
        NORTH -> language.pick("north", "北", "北")
        NORTHWEST -> language.pick("northwest", "西北", "北西")
        WEST -> language.pick("west", "西", "西")
        SOUTHWEST -> language.pick("southwest", "西南", "南西")
        SOUTH -> language.pick("south", "南", "南")
        SOUTHEAST -> language.pick("southeast", "東南", "南東")
    }

    companion object {
        /** The point of the compass towards `(dx, dy)`, y up (5/12 and 12/5 tangent cutoffs). */
        fun fromDelta(dx: Long, dy: Long): StationMasterCompass {
            val ax = magnitude(dx)
            val ay = magnitude(dy)
            val axis = when {
                ay * 12uL < ax * 5uL -> 0
                ax * 12uL < ay * 5uL -> 2
                else -> 1
            }
            return when {
                axis == 0 && dx >= 0 -> EAST
                axis == 0 -> WEST
                axis == 2 && dy >= 0 -> NORTH
                axis == 2 -> SOUTH
                dx >= 0 && dy >= 0 -> NORTHEAST
                dx < 0 && dy >= 0 -> NORTHWEST
                dx < 0 -> SOUTHWEST
                else -> SOUTHEAST
            }
        }

        private fun magnitude(value: Long): ULong =
            if (value >= 0) value.toULong() else (-(value + 1)).toULong() + 1uL
    }
}

/** Where the nearest town without a station lies (mirrors iOS `StationMasterAdvice.ExtensionHint`). */
data class StationMasterExtensionHint(
    val compass: StationMasterCompass,
    val tenthsOfKm: Long,
    val target: StationMasterPlanPoint,
) {
    fun text(language: AdvisorLanguage): String {
        val km = "${tenthsOfKm / 10}.${tenthsOfKm % 10}"
        return language.pick(
            "the nearest populated area with no station is $km km ${compass.title(language)}",
            "最近、還沒有車站的人口熱區在${compass.title(language)}方 $km 公里",
            "駅のない最寄りの人口集中地は${compass.title(language)}へ$km km",
        )
    }
}

/** Why a line loses money (mirrors iOS `LineLossReason.Kind`). */
enum class StationMasterLineLossKind(val rawValue: String) {
    TOO_MANY_TRAINS("tooManyTrains"),
    LONG_HEADWAY("longHeadway"),
    EMPTY_RUNS("emptyRuns"),
    LOW_LOAD("lowLoad"),
    ;

    fun title(language: AdvisorLanguage): String = when (this) {
        TOO_MANY_TRAINS -> language.pick("Too many trains", "車太多", "列車が多すぎる")
        LONG_HEADWAY -> language.pick("Trains too far apart", "班距太長", "運転間隔が長すぎる")
        EMPTY_RUNS -> language.pick("Too much empty running", "空車回送太多", "回送が多すぎる")
        LOW_LOAD -> language.pick("Trains run nearly empty", "載客率低", "列車がほぼ空")
    }
}

/** Scenario completion rating (mirrors iOS `ScenarioRating`). */
enum class StationMasterScenarioRating(val rawValue: String) {
    GOLD("gold"),
    SILVER("silver"),
    BRONZE("bronze"),
    ;

    fun displayName(language: AdvisorLanguage): String = when (this) {
        GOLD -> language.pick("Gold", "金牌", "金")
        SILVER -> language.pick("Silver", "銀牌", "銀")
        BRONZE -> language.pick("Bronze", "銅牌", "銅")
    }
}

/** A named festival of Taiwan (mirrors iOS `FestivalKind`). */
enum class StationMasterFestivalKind(val rawValue: String, val startHour: Int, val endHour: Int) {
    MAZU_PROCESSION("mazuProcession", 0, 24),
    LANTERN_FESTIVAL("lanternFestival", 17, 23),
    NEW_YEARS_EVE("newYearsEve", 20, 24),
    MID_AUTUMN("midAutumn", 17, 23),
    ;

    fun title(language: AdvisorLanguage): String = when (this) {
        MAZU_PROCESSION -> language.pick("Dajia Mazu Pilgrimage", "大甲媽祖遶境", "大甲媽祖巡礼")
        LANTERN_FESTIVAL -> language.pick("Lantern Festival", "元宵燈會", "元宵節ランタン祭り")
        NEW_YEARS_EVE -> language.pick("New Year's Eve countdown", "跨年晚會", "年越しカウントダウン")
        MID_AUTUMN -> language.pick("Mid-Autumn moon viewing", "中秋賞月烤肉", "中秋の月見")
    }

    /** When in the day the crowd comes; empty for all-day festivals. */
    fun hoursText(language: AdvisorLanguage): String {
        if (startHour == 0 && endHour == 24) return ""
        val end = if (endHour == 24) "24:00" else "$endHour:00"
        return language.pick(
            " It draws crowds from $startHour:00 to $end.",
            "人潮多在 $startHour:00 到 $end。",
            "$startHour:00〜${end}に人出が多くなります。",
        )
    }
}

/** What brings a station demand event (mirrors iOS `DemandEventKind`). */
enum class StationMasterDemandEventKind(val rawValue: String) {
    EXHIBITION("exhibition"),
    CROWD_SURGE("crowdSurge"),
    FESTIVAL("festival"),
    ;

    fun title(language: AdvisorLanguage): String = when (this) {
        EXHIBITION -> language.pick("Exhibition", "大型展覽", "展示会")
        CROWD_SURGE -> language.pick("Crowd surge", "大量人潮事件", "大規模イベント")
        FESTIVAL -> language.pick("Festival", "節慶活動", "祭り")
    }
}

/** Whether tourists can reach a sight (mirrors iOS `AttractionStatus`). */
enum class StationMasterAttractionStatus(val rawValue: String) {
    OK("ok"),
    NO_STATION("noStation"),
    NO_SOURCE("noSource"),
    TYPHOON("typhoon"),
}

/** Where a tap on the advice bubble takes the player (mirrors iOS `StationMasterAdvice.Destination`). */
sealed class StationMasterDestination {
    data class Zoning(val station: Long) : StationMasterDestination()
    data class Line(val line: Long) : StationMasterDestination()
    data class Place(val point: StationMasterPlanPoint) : StationMasterDestination()
    data class Station(val station: Long) : StationMasterDestination()

    fun actionName(language: AdvisorLanguage): String = when (this) {
        is Zoning -> language.pick("Open zoning here", "到這裡劃分區", "ここの用途地域を開く")
        is Line -> language.pick("Open this line", "打開這條路線", "この路線を開く")
        is Place, is Station -> language.pick("Show on the map", "在地圖上看", "地図で見る")
    }
}

/** A single day's operating account fields (mirrors iOS `DayAccount`). */
data class StationMasterDayAccount(
    val day: Long,
    val fareRevenueCents: Long = 0,
    val freightRevenueCents: Long = 0,
    val propertyRevenueCents: Long = 0,
    val totalCostCents: Long = 0,
    val propertyCostCents: Long = 0,
)

/** Map alert kinds inspected by the station master. */
enum class StationMasterAlertKind {
    FULL,
    CROWDED,
    LINE_WITHOUT_TRAINS,
}

data class StationMasterAlert(
    val kind: StationMasterAlertKind,
    val station: Long? = null,
    val line: Long? = null,
)

data class StationMasterLineLossLeader(
    val line: Long,
    val name: String,
    val reason: StationMasterLineLossKind,
    val timetable: Boolean = false,
)

data class StationMasterStation(
    val id: Long,
    val name: String,
    val point: StationMasterPlanPoint,
    val location: StationMasterPlanPoint = point,
    val isClosed: Boolean = false,
)

data class StationMasterTrain(
    val id: Long,
    val isSteam: Boolean = false,
    val cars: Int = 4,
)

data class StationMasterLine(
    val id: Long,
    val name: String,
    val stops: List<Long> = emptyList(),
    val isFreight: Boolean = false,
    val assignedTrains: List<Long> = emptyList(),
)

data class StationMasterTyphoon(
    val start: Long,
    val dropPermille: Long,
    val coveredStationIds: Set<Long>,
)

data class StationMasterDemandEvent(
    val kind: StationMasterDemandEventKind,
    val station: Long,
    val announced: Long,
    val start: Long,
    val end: Long,
    val boostPermille: Long,
    val festival: StationMasterFestivalKind? = null,
    val opensMinute: Long? = null,
    val closesMinute: Long? = null,
)

data class StationMasterHolidayReview(
    val kind: HolidayKind,
    val riders: Long,
    val percent: Long,
)

data class StationMasterFuelSpell(
    val start: Long,
    val end: Long,
    val index: Long,
)

data class StationMasterTownGrowthPlace(
    val station: Long,
    val lastServicePermille: Long,
    val lastGrowthTenths: Long,
)

data class StationMasterLandCell(
    val row: Int,
    val column: Int,
    val hasZone: Boolean = false,
    val zoneHasUse: Boolean = false,
    val hasLandOccupant: Boolean = false,
    val hasBuilding: Boolean = false,
    val isWater: Boolean = false,
    val isSteep: Boolean = false,
    val ownsGround: Boolean = true,
)

data class StationMasterCityOffer(
    val id: Long,
    val rewardCents: Long,
    val target: StationMasterPlanPoint? = null,
)

data class StationMasterCityRequests(
    val activeCount: Int,
    val capacity: Int,
    val offers: List<StationMasterCityOffer>,
)

data class StationMasterAttraction(
    val id: Long,
    val englishName: String,
    val chineseName: String,
    val point: StationMasterPlanPoint,
    val starsHundredths: Int,
    val hasServingStation: Boolean,
)

data class StationMasterScenarioState(
    val id: String,
    val allowsSteam: Boolean = false,
    val day: Long? = null,
    val completedDay: Long? = null,
    val completedRating: StationMasterScenarioRating? = null,
    val failed: Boolean = false,
    /** Pairs of `(englishTitle, traditionalChineseTitle)` for each goal, indexed by goal index. */
    val achievedDays: List<Long?> = emptyList(),
    val goalTitles: List<Pair<String, String>> = emptyList(),
)

/** Pure Kotlin snapshot of the live world state inspected by [StationMasterAdviceEngine]. */
data class StationMasterWorldSnapshot(
    val today: Long,
    val isManagementMode: Boolean = true,
    val balanceCents: Long = 0,
    val showsInTheRed: Boolean = false,
    val annualTaxes: Boolean = false,
    val incomeTaxPayableCents: Long = 0,
    val houseTaxPayableCents: Long = 0,
    val landTaxPayableCents: Long = 0,
    val edgeCount: Int = 0,
    val stations: List<StationMasterStation> = emptyList(),
    val lines: List<StationMasterLine> = emptyList(),
    val trains: List<StationMasterTrain> = emptyList(),
    val days: List<StationMasterDayAccount> = emptyList(),
    val alerts: List<StationMasterAlert> = emptyList(),
    val typhoons: List<StationMasterTyphoon> = emptyList(),
    val demandEvents: List<StationMasterDemandEvent> = emptyList(),
    val upcomingHolidays: List<HolidayRun> = emptyList(),
    val holidayReview: StationMasterHolidayReview? = null,
    val fuelSpell: StationMasterFuelSpell? = null,
    val landDemand: Boolean = false,
    val townGrowthPlaces: List<StationMasterTownGrowthPlace> = emptyList(),
    val freightLastShortStationIds: List<Long> = emptyList(),
    val landRows: Int = 0,
    val landColumns: Int = 0,
    val landCells: Map<Pair<Int, Int>, StationMasterLandCell> = emptyMap(),
    val cityRequests: StationMasterCityRequests? = null,
    val attractions: List<StationMasterAttraction>? = null,
    val outsideConnections: Boolean = true,
    val scenario: StationMasterScenarioState? = null,
    val extensionHint: StationMasterExtensionHint? = null,
)

/** What the station master advises, most pressing first (mirrors iOS `StationMasterAdvice`). */
sealed class StationMasterAdvice {
    data object InDebt : StationMasterAdvice()
    data class InDebtShortLine(val hint: StationMasterExtensionHint?) : StationMasterAdvice()
    data class FirstLineLosing(val lossCents: Long, val hint: StationMasterExtensionHint?) : StationMasterAdvice()
    data class StationFull(val stationId: Long, val name: String) : StationMasterAdvice()
    data class LineWithoutTrains(val lineId: Long, val name: String) : StationMasterAdvice()
    data class NoPlaceToPass(val lineId: Long, val name: String) : StationMasterAdvice()
    data class LineLosing(
        val lineId: Long,
        val name: String,
        val reason: StationMasterLineLossKind,
        val timetable: Boolean = false,
    ) : StationMasterAdvice()

    data class StationCrowded(val stationId: Long, val name: String) : StationMasterAdvice()
    data object BuildTrack : StationMasterAdvice()
    data object BuildStation : StationMasterAdvice()
    data object BuildSecondStation : StationMasterAdvice()
    data object CreateLine : StationMasterAdvice()
    data class Underserved(val stationId: Long, val name: String, val percent: Long) : StationMasterAdvice()
    data class TownGrew(val stationId: Long, val name: String, val tenths: Long) : StationMasterAdvice()
    data class ZoneNearStation(val stationId: Long, val name: String, val cells: Int) : StationMasterAdvice()
    data class HolidayComing(val kind: HolidayKind, val days: Long, val percent: Long) : StationMasterAdvice()
    data class HolidayOver(val kind: HolidayKind, val riders: Long, val percent: Long) : StationMasterAdvice()
    data class MaterialsShort(val stationId: Long, val name: String) : StationMasterAdvice()
    data class ScenarioWelcome(val scenario: String) : StationMasterAdvice()
    data class GoalMet(val scenario: String, val goal: Int, val titles: List<String>) : StationMasterAdvice()
    data class ScenarioCompleted(val rating: StationMasterScenarioRating) : StationMasterAdvice()
    data class ShortSteamTrains(val lineId: Long, val name: String) : StationMasterAdvice()
    data class FestivalComing(val days: Long, val stations: List<String>, val percent: Long) : StationMasterAdvice()
    data class NamedFestivalComing(
        val festival: StationMasterFestivalKind,
        val days: Long,
        val stations: List<String>,
        val percent: Long,
    ) : StationMasterAdvice()

    data class CrowdSurgeComing(
        val stationId: Long,
        val name: String,
        val days: Long,
        val percent: Long,
        val opens: Long,
        val closes: Long,
    ) : StationMasterAdvice()

    data class TyphoonComing(val days: Long, val stations: Int, val percent: Long) : StationMasterAdvice()
    data class FuelSpell(val percent: Long, val days: Long) : StationMasterAdvice()
    data class SightUnreachable(
        val attraction: Long,
        val english: String,
        val chinese: String,
        val stars: Int,
        val status: StationMasterAttractionStatus,
        val edge: Boolean,
    ) : StationMasterAdvice()

    data class TouristsComing(val kind: HolidayKind, val days: Long, val times: Long) : StationMasterAdvice()
    data class NewCityRequests(
        val month: Long,
        val count: Int,
        val rewardCents: Long,
        val target: StationMasterPlanPoint?,
    ) : StationMasterAdvice()

    data class ModeShift(val stationId: Long) : StationMasterAdvice()
    data class TaxDue(
        val year: Long,
        val month: Long,
        val days: Long,
        val amountCents: Long,
        val enough: Boolean,
    ) : StationMasterAdvice()

    val cameraTarget: StationMasterPlanPoint?
        get() = when (this) {
            is InDebtShortLine -> hint?.target
            is FirstLineLosing -> hint?.target
            is NewCityRequests -> target
            else -> null
        }

    val line: Long?
        get() = when (this) {
            is LineLosing -> lineId
            is NoPlaceToPass -> lineId
            else -> null
        }

    val station: Long?
        get() = when (this) {
            is StationFull -> stationId
            is StationCrowded -> stationId
            is Underserved -> stationId
            is TownGrew -> stationId
            is MaterialsShort -> stationId
            is ModeShift -> stationId
            is ZoneNearStation -> stationId
            is CrowdSurgeComing -> stationId
            else -> null
        }

    val destination: StationMasterDestination?
        get() {
            if (this is ZoneNearStation) return StationMasterDestination.Zoning(stationId)
            line?.let { return StationMasterDestination.Line(it) }
            cameraTarget?.let { return StationMasterDestination.Place(it) }
            station?.let { return StationMasterDestination.Station(it) }
            return null
        }

    val isWorry: Boolean
        get() = when (this) {
            InDebt,
            is InDebtShortLine,
            is FirstLineLosing,
            is StationFull,
            is LineWithoutTrains,
            is NoPlaceToPass,
            is LineLosing,
            is StationCrowded,
            is Underserved,
            is MaterialsShort,
            is ShortSteamTrains,
            is TyphoonComing,
            is SightUnreachable,
            -> true

            is TaxDue -> !enough

            BuildTrack,
            BuildStation,
            BuildSecondStation,
            CreateLine,
            is TownGrew,
            is ZoneNearStation,
            is HolidayComing,
            is HolidayOver,
            is ScenarioWelcome,
            is GoalMet,
            is ScenarioCompleted,
            is FestivalComing,
            is NamedFestivalComing,
            is CrowdSurgeComing,
            is FuelSpell,
            is TouristsComing,
            is NewCityRequests,
            is ModeShift,
            -> false
        }

    val isCheer: Boolean
        get() = when (this) {
            is TownGrew, is GoalMet, is ScenarioCompleted -> true
            else -> false
        }

    fun text(language: AdvisorLanguage): String = StationMasterAdviceEngine.text(this, language)
}

/** Deterministic rules and trilingual formatter for [StationMasterAdvice]. */
object StationMasterAdviceEngine {
    // Core thresholds matching iOS Swift constants
    const val SHORT_LINE_STATIONS = 3
    const val FIRST_LINE_DAYS: Long = 30
    const val SHORT_STEAM_CARS = 8
    const val WELCOME_DAYS: Long = 3
    const val TAX_REMINDER_DAYS: Long = 30
    const val UNITS_PER_METRE: Long = 64
    const val ZONING_REACH: Long = 400 * UNITS_PER_METRE
    const val ZONING_CELLS = 4
    const val LAND_CELL_LENGTH: Long = 4_096
    const val SIGHT_NEAR_RADIUS: Long = 5_000 * UNITS_PER_METRE
    const val UPGRADE_SERVICE_PERMILLE: Long = 800
    const val FREIGHT_TONS_PER_CAR: Long = 40
    const val INCOME_TAX_DUE_MONTH = 5
    const val LAND_TAX_DUE_MONTH = 11

    // Scenario IDs & targets matching iOS challenges
    const val LIU_MINGCHUAN_ID = "history.liuMingchuan"
    const val LIU_MINGCHUAN_DEADLINE_YEARS: Long = 6
    const val PINGXI_ID = "history.pingxi"
    const val PINGXI_RIDERS_TARGET: Long = 80_000
    const val PINGXI_PROFIT_TARGET_CENTS: Long = 600_000_000
    const val JIJI_ID = "branch.jiji"
    const val JIJI_RIDERS_TARGET: Long = 20_000
    const val JIJI_PROFIT_TARGET_CENTS: Long = 900_000_000
    const val NEIWAN_ID = "branch.neiwan"
    const val NEIWAN_RIDERS_TARGET: Long = 50_000
    const val NEIWAN_PROFIT_TARGET_CENTS: Long = 10_000_000_000

    /**
     * Evaluates the single most pressing advice for [world], or `null` when all runs well.
     * Lazy callbacks mirror iOS `init?(world:worstLosingLine:withoutPlaceToPass:)`.
     */
    fun advise(
        world: StationMasterWorldSnapshot,
        worstLosingLine: () -> StationMasterLineLossLeader? = { null },
        withoutPlaceToPass: () -> StationMasterLine? = { null },
    ): StationMasterAdvice? {
        shortSteamTrains(world)?.let { return it }
        firstLineLosing(world)?.let { return it }
        debt(world)?.let { return it }
        typhoon(world)?.let { return it }
        val urgentTax = taxDue(world)
        if (urgentTax is StationMasterAdvice.TaxDue && !urgentTax.enough) return urgentTax

        val stationNames = world.stations.associateBy { it.id }
        val lineNames = world.lines.associateBy { it.id }

        val full = world.alerts.firstOrNull { it.kind == StationMasterAlertKind.FULL && it.station != null }
        if (full?.station != null) {
            return StationMasterAdvice.StationFull(full.station, stationNames[full.station]?.name ?: "")
        }
        val noTrain = world.alerts.firstOrNull { it.kind == StationMasterAlertKind.LINE_WITHOUT_TRAINS && it.line != null }
        if (noTrain?.line != null) {
            return StationMasterAdvice.LineWithoutTrains(noTrain.line, lineNames[noTrain.line]?.name ?: "")
        }
        withoutPlaceToPass()?.let { return StationMasterAdvice.NoPlaceToPass(it.id, it.name) }
        worstLosingLine()?.let {
            return StationMasterAdvice.LineLosing(it.line, it.name, it.reason, it.timetable)
        }
        val crowded = world.alerts.firstOrNull { it.kind == StationMasterAlertKind.CROWDED && it.station != null }
        if (crowded?.station != null) {
            return StationMasterAdvice.StationCrowded(crowded.station, stationNames[crowded.station]?.name ?: "")
        }

        scenarioEvent(world)?.let { return it }
        if (world.edgeCount == 0 && world.stations.isEmpty()) {
            return welcome(world) ?: StationMasterAdvice.BuildTrack
        }
        if (world.stations.isEmpty()) return StationMasterAdvice.BuildStation
        if (world.stations.size == 1) return StationMasterAdvice.BuildSecondStation
        if (world.lines.isEmpty()) return StationMasterAdvice.CreateLine

        val w = welcome(world)
        if (w != null && (world.scenario?.day ?: Long.MAX_VALUE) <= WELCOME_DAYS) return w
        taxDue(world)?.let { return it }
        newCityRequests(world)?.let { return it }
        touristsComing(world)?.let { return it }
        holiday(world)?.let { return it }
        festival(world)?.let { return it }
        crowdSurge(world)?.let { return it }
        growth(world)?.let { return it }
        sightUnreachable(world)?.let { return it }
        return null
    }

    /** Operating profit on [day] (negative when it lost money). */
    fun operatingResultCents(day: StationMasterDayAccount): Long =
        day.fareRevenueCents + day.freightRevenueCents + day.propertyRevenueCents - day.totalCostCents - day.propertyCostCents

    /** Whether the company lost money on [day]. */
    fun lostMoney(day: StationMasterDayAccount): Boolean = operatingResultCents(day) < 0

    fun isShortRailway(world: StationMasterWorldSnapshot): Boolean =
        world.lines.isNotEmpty() && world.stations.size <= SHORT_LINE_STATIONS

    /** Decision 153: first passenger line with a steam train shorter than [SHORT_STEAM_CARS] while losing or in the red. */
    fun shortSteamTrains(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        if (!world.isManagementMode || world.scenario?.allowsSteam != true) return null
        val yesterday = world.today - 1
        val day = world.days.firstOrNull { it.day == yesterday }
        val losing = world.showsInTheRed || (day != null && lostMoney(day))
        if (!losing) return null
        val trainsById = world.trains.associateBy { it.id }
        for (line in world.lines) {
            if (line.isFreight) continue
            val hasShort = line.assignedTrains.any { id ->
                val train = trainsById[id]
                train != null && train.isSteam && train.cars < SHORT_STEAM_CARS
            }
            if (hasShort) return StationMasterAdvice.ShortSteamTrains(line.id, line.name)
        }
        return null
    }

    /** Decision 739: next annual tax owed falling due within [TAX_REMINDER_DAYS] days. */
    fun taxDue(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        if (!world.annualTaxes || !world.isManagementMode) return null
        val today = world.today
        val year = GameHolidayCalendar.yearOfDay(today)
        val dues = listOf(
            Triple(lastDayOfMonth(INCOME_TAX_DUE_MONTH, year), INCOME_TAX_DUE_MONTH.toLong(), world.incomeTaxPayableCents + world.houseTaxPayableCents),
            Triple(lastDayOfMonth(LAND_TAX_DUE_MONTH, year), LAND_TAX_DUE_MONTH.toLong(), world.landTaxPayableCents),
        )
        for ((dueDay, month, amount) in dues) {
            if (amount <= 0) continue
            val days = dueDay - today + 1
            if (days !in 1..TAX_REMINDER_DAYS) continue
            return StationMasterAdvice.TaxDue(
                year = year + 1,
                month = month,
                days = days,
                amountCents = amount,
                enough = world.balanceCents >= amount,
            )
        }
        return null
    }

    /** Managed company cash below zero: on a short railway, suggest extending. */
    fun debt(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        if (!world.isManagementMode || !world.showsInTheRed) return null
        return if (isShortRailway(world)) StationMasterAdvice.InDebtShortLine(world.extensionHint) else StationMasterAdvice.InDebt
    }

    /** Decision 387: first station full, else first station crowded. */
    fun crowding(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val stationNames = world.stations.associateBy { it.id }
        val full = world.alerts.firstOrNull { it.kind == StationMasterAlertKind.FULL && it.station != null }
        if (full?.station != null) {
            return StationMasterAdvice.StationFull(full.station, stationNames[full.station]?.name ?: "")
        }
        val crowded = world.alerts.firstOrNull { it.kind == StationMasterAlertKind.CROWDED && it.station != null }
        if (crowded?.station != null) {
            return StationMasterAdvice.StationCrowded(crowded.station, stationNames[crowded.station]?.name ?: "")
        }
        return null
    }

    private fun firstLineLosing(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        if (!world.isManagementMode || world.scenario != null || !isShortRailway(world)) return null
        if (world.lines.none { !it.isFreight && it.assignedTrains.isNotEmpty() }) return null
        val today = world.today
        if (today > FIRST_LINE_DAYS) return null
        val day = world.days.firstOrNull { it.day == today - 1 } ?: return null
        val result = operatingResultCents(day)
        if (result >= 0) return null
        return StationMasterAdvice.FirstLineLosing(lossCents = -result, hint = world.extensionHint)
    }

    private fun typhoon(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val today = world.today
        val served = LinkedHashSet<Long>()
        for (line in world.lines) {
            if (!line.isFreight) served.addAll(line.stops)
        }
        for (t in world.typhoons) {
            val hit = world.stations.count { !it.isClosed && it.id in served && it.id in t.coveredStationIds }
            if (hit > 0) {
                return StationMasterAdvice.TyphoonComing(
                    days = maxOf(0L, t.start - today),
                    stations = hit,
                    percent = t.dropPermille / 10,
                )
            }
        }
        return null
    }

    private fun scenarioEvent(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val state = world.scenario ?: return null
        val yesterday = world.today - 1
        if (state.completedDay != null && state.completedRating != null) {
            return if (state.completedDay == yesterday) StationMasterAdvice.ScenarioCompleted(state.completedRating) else null
        }
        val goalIndex = state.achievedDays.indexOfFirst { it == yesterday }
        if (goalIndex < 0) return null
        val pair = state.goalTitles.getOrNull(goalIndex)
        val titles = if (pair != null) listOf(pair.first, pair.second) else listOf("", "")
        return StationMasterAdvice.GoalMet(state.id, goalIndex, titles)
    }

    fun welcome(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val state = world.scenario ?: return null
        if (state.completedDay != null || state.failed) return null
        val supported = state.id == LIU_MINGCHUAN_ID || state.id == PINGXI_ID || state.id == JIJI_ID || state.id == NEIWAN_ID
        return if (supported) StationMasterAdvice.ScenarioWelcome(state.id) else null
    }

    fun festival(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val today = world.today
        val coming = world.demandEvents.filter {
            it.kind == StationMasterDemandEventKind.FESTIVAL && it.start > today && it.announced <= today
        }
        val first = coming.minByOrNull { it.start } ?: return null
        val same = coming.filter { it.start == first.start }
        val stationById = world.stations.associateBy { it.id }
        val names = same.mapNotNull { stationById[it.station]?.name }
        val named = first.festival
        return if (named != null) {
            StationMasterAdvice.NamedFestivalComing(named, first.start - today, names, first.boostPermille / 10)
        } else {
            StationMasterAdvice.FestivalComing(first.start - today, names, first.boostPermille / 10)
        }
    }

    fun crowdSurge(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val today = world.today
        val stationById = world.stations.associateBy { it.id }
        val surges = world.demandEvents.filter {
            it.kind == StationMasterDemandEventKind.CROWD_SURGE &&
                it.opensMinute != null &&
                it.closesMinute != null &&
                it.announced <= today &&
                today < it.end &&
                it.station in stationById
        }
        val first = surges.minWithOrNull(compareBy<StationMasterDemandEvent>({ it.start }, { it.station })) ?: return null
        val opens = first.opensMinute ?: return null
        val closes = first.closesMinute ?: return null
        val station = stationById[first.station] ?: return null
        return StationMasterAdvice.CrowdSurgeComing(
            stationId = first.station,
            name = station.name,
            days = maxOf(0L, first.start - today),
            percent = (first.boostPermille + 5) / 10,
            opens = opens,
            closes = closes,
        )
    }

    private fun touristsComing(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val sights = world.attractions ?: return null
        if (world.lines.isEmpty() || world.today <= 0) return null
        val today = world.today
        val coming = world.upcomingHolidays.firstOrNull { it.start >= today && it.start <= today + 3 } ?: return null
        if (sights.none { it.hasServingStation }) return null
        return StationMasterAdvice.TouristsComing(
            kind = coming.holiday.kind,
            days = maxOf(0L, coming.start - today),
            times = 2,
        )
    }

    private fun newCityRequests(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val requests = world.cityRequests ?: return null
        if (!world.isManagementMode || requests.activeCount >= requests.capacity) return null
        val best = requests.offers.maxWithOrNull(compareBy<StationMasterCityOffer>({ it.rewardCents }, { -it.id })) ?: return null
        val date = GameHolidayCalendar.dateOfDay(world.today)
        if (date.day > 3) return null
        val monthIndex = 12 * date.year + (date.month - 1)
        return StationMasterAdvice.NewCityRequests(monthIndex, requests.offers.size, best.rewardCents, best.target)
    }

    private fun sightUnreachable(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val sights = world.attractions ?: return null
        if (world.lines.isEmpty()) return null
        val nearSquared = SIGHT_NEAR_RADIUS * SIGHT_NEAR_RADIUS
        val candidates = sights.filter { sight ->
            world.stations.any { station ->
                val dx = station.point.x - sight.point.x
                val dy = station.point.y - sight.point.y
                dx * dx + dy * dy <= nearSquared
            }
        }
        val sorted = candidates.sortedWith(compareByDescending<StationMasterAttraction> { it.starsHundredths }.thenBy { it.id })
        val first = sorted.firstOrNull { !it.hasServingStation } ?: return null
        return StationMasterAdvice.SightUnreachable(
            attraction = first.id,
            english = first.englishName,
            chinese = first.chineseName,
            stars = first.starsHundredths,
            status = StationMasterAttractionStatus.NO_STATION,
            edge = world.outsideConnections,
        )
    }

    private fun holiday(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        val today = world.today
        val coming = world.upcomingHolidays.firstOrNull { it.start > today && it.start <= today + 3 }
        if (coming != null) {
            return StationMasterAdvice.HolidayComing(
                kind = coming.holiday.kind,
                days = coming.start - today,
                percent = (coming.boost + 5) / 10,
            )
        }
        world.holidayReview?.let {
            return StationMasterAdvice.HolidayOver(it.kind, it.riders, it.percent)
        }
        val spell = world.fuelSpell
        if (world.isManagementMode && spell != null && spell.start == today) {
            return StationMasterAdvice.FuelSpell(
                percent = (spell.index - 1_000) / 10,
                days = spell.end - spell.start,
            )
        }
        return null
    }

    private fun growth(world: StationMasterWorldSnapshot): StationMasterAdvice? {
        if (!world.landDemand) return null
        val stationById = world.stations.associateBy { it.id }
        val open = world.townGrowthPlaces.filter { place ->
            stationById[place.station]?.let { !it.isClosed } == true
        }
        val shortService = open.firstOrNull { it.lastServicePermille > 0 && it.lastServicePermille < UPGRADE_SERVICE_PERMILLE }
        if (shortService != null) {
            return StationMasterAdvice.Underserved(
                stationId = shortService.station,
                name = stationById[shortService.station]?.name ?: "",
                percent = shortService.lastServicePermille / 10,
            )
        }
        val openIds = open.mapTo(HashSet()) { it.station }
        val shortMaterials = world.freightLastShortStationIds.firstOrNull { it in openIds }
        if (shortMaterials != null) {
            return StationMasterAdvice.MaterialsShort(
                stationId = shortMaterials,
                name = stationById[shortMaterials]?.name ?: "",
            )
        }
        val grown = open.filter { it.lastGrowthTenths > 0 }
            .maxWithOrNull(compareBy<StationMasterTownGrowthPlace>({ it.lastGrowthTenths }, { -it.station }))
        if (grown != null) {
            val station = stationById[grown.station]
            if (station != null) {
                val cells = emptyCellsToZone(station.location, world)
                if (cells != null) {
                    return StationMasterAdvice.ZoneNearStation(grown.station, station.name, cells)
                }
            }
            return StationMasterAdvice.TownGrew(grown.station, station?.name ?: "", grown.lastGrowthTenths)
        }
        return null
    }

    /**
     * Decision 509: empty cells within [ZONING_REACH] of [point] when there are at
     * least [ZONING_CELLS] of them and none inside the circle are zoned for a use.
     */
    fun emptyCellsToZone(point: StationMasterPlanPoint, world: StationMasterWorldSnapshot): Int? {
        val rows = world.landRows
        val columns = world.landColumns
        if (rows <= 0 || columns <= 0) return null
        val reach = ZONING_REACH
        val reachSquared = reach * reach
        val cell = LAND_CELL_LENGTH
        val minRow = maxOf(0, ((point.y - reach) / cell).toInt())
        val maxRow = minOf(rows - 1, (maxOf(0L, point.y + reach) / cell).toInt())
        val minCol = maxOf(0, ((point.x - reach) / cell).toInt())
        val maxCol = minOf(columns - 1, (maxOf(0L, point.x + reach) / cell).toInt())
        if (minRow > maxRow || minCol > maxCol) return null

        var empty = 0
        for (row in minRow..maxRow) {
            for (col in minCol..maxCol) {
                val midX = col.toLong() * cell + cell / 2
                val midY = row.toLong() * cell + cell / 2
                val dx = midX - point.x
                val dy = midY - point.y
                if (dx * dx + dy * dy > reachSquared) continue
                val info = world.landCells[row to col]
                if (info != null && info.hasZone) {
                    if (info.zoneHasUse) return null
                    continue
                }
                val emptyOk = info == null || (
                    !info.hasLandOccupant &&
                        !info.hasBuilding &&
                        !info.isWater &&
                        !info.isSteep &&
                        info.ownsGround
                    )
                if (emptyOk) empty += 1
            }
        }
        return if (empty >= ZONING_CELLS) empty else null
    }

    /** `stars` hundredths of a star as `"3.5★"` or `"3.25★"` (mirrors `StationMasterAdvice.starsText`). */
    fun starsText(stars: Int): String {
        val whole = stars / 100
        val rest = stars % 100
        if (rest == 0) return "$whole★"
        if (rest % 10 == 0) return "$whole.${rest / 10}★"
        return "$whole.${if (rest < 10) "0" else ""}$rest★"
    }

    /** Minute of the day as `"hh:mm"`, wrapping past midnight (mirrors `clockText(minuteOfDay:)`). */
    fun clockText(minuteOfDay: Int): String {
        val wrapped = ((minuteOfDay % 1_440) + 1_440) % 1_440
        val hours = wrapped / 60
        val minutes = wrapped % 60
        return "${if (hours < 10) "0" else ""}$hours:${if (minutes < 10) "0" else ""}$minutes"
    }

    fun allWellText(language: AdvisorLanguage): String =
        language.pick("All running well. Keep it up!", "一切順利，繼續保持！", "すべて順調です。この調子で！")

    fun lineLosingText(
        name: String,
        reason: StationMasterLineLossKind,
        timetable: Boolean = false,
        language: AdvisorLanguage,
    ): String {
        val why = reason.title(language)
        if (timetable && reason != StationMasterLineLossKind.EMPTY_RUNS) {
            return language.pick(
                "$name loses money, mostly: ${why.lowercase()}. It runs its real timetable, every train it has. Tap to open it.",
                "「$name」虧錢，主要是$why：它照真實時刻表開，每一班都要用到車。點一下打開路線。",
                "${name}は赤字です。主な原因：${why}。実際のダイヤどおり、全車両を使って運行しています。タップで開きます。",
            )
        }
        val tryEn = when (reason) {
            StationMasterLineLossKind.TOO_MANY_TRAINS -> "try taking one off"
            StationMasterLineLossKind.LONG_HEADWAY -> "try running more trains"
            StationMasterLineLossKind.EMPTY_RUNS -> "try stopping trains at the line's ends"
            StationMasterLineLossKind.LOW_LOAD -> "try running trains less often"
        }
        val tryZh = when (reason) {
            StationMasterLineLossKind.TOO_MANY_TRAINS -> "撤下一列試試"
            StationMasterLineLossKind.LONG_HEADWAY -> "加開列車試試"
            StationMasterLineLossKind.EMPTY_RUNS -> "讓列車停在路線兩端試試"
            StationMasterLineLossKind.LOW_LOAD -> "拉長班距試試"
        }
        val tryJa = when (reason) {
            StationMasterLineLossKind.TOO_MANY_TRAINS -> "1本減らしてみる"
            StationMasterLineLossKind.LONG_HEADWAY -> "増発してみる"
            StationMasterLineLossKind.EMPTY_RUNS -> "路線の両端で列車を止めてみる"
            StationMasterLineLossKind.LOW_LOAD -> "運転間隔を広げてみる"
        }
        val tryEnCap = tryEn.replaceFirstChar { it.uppercaseChar() }
        return language.pick(
            "$name loses money, mostly: ${why.lowercase()}. $tryEnCap. Tap to open it.",
            "「$name」虧錢，主要是$why：$tryZh。點一下打開路線。",
            "${name}は赤字です。主な原因：${why}。${tryJa}。タップで開きます。",
        )
    }

    fun crowdSurgeText(
        name: String,
        days: Long,
        percent: Long,
        opens: Long,
        closes: Long,
        language: AdvisorLanguage,
    ): String {
        val title = StationMasterDemandEventKind.CROWD_SURGE.title(language)
        val leave = clockText(closes.toInt())
        val hours = "${clockText(opens.toInt())}–$leave"
        return if (days > 0) {
            val plural = if (days == 1L) "" else "s"
            language.pick(
                "$title at $name in $days day$plural, $hours: $percent% more passengers, crowds leave around $leave. Add trains before it.",
                "$days 天後${name}有$title $hours，旅客會多 $percent%，散場人潮約 $leave。先加開列車吧。",
                "${days}日後、${name}で$title（$hours）：乗客が$percent%増え、${leave}ごろに人が帰ります。前もって増発しましょう。",
            )
        } else {
            language.pick(
                "$title at $name today, $hours: crowds leave around $leave. Run more trains then.",
                "今天${name}有$title $hours，散場人潮約 $leave，那時多開幾班吧。",
                "今日${name}で$title（$hours）：${leave}ごろに人が帰ります。その時間に増発しましょう。",
            )
        }
    }

    fun text(advice: StationMasterAdvice, language: AdvisorLanguage): String = when (advice) {
        StationMasterAdvice.InDebt -> language.pick(
            "We're in the red. Raise fares, cut a train, or borrow from the bank.",
            "現金是負的。調高票價、減少列車，或向銀行借款吧。",
            "赤字です。運賃を上げるか、列車を減らすか、銀行から借り入れましょう。",
        )

        is StationMasterAdvice.InDebtShortLine -> {
            val hintEn = advice.hint?.let { ": " + it.text(AdvisorLanguage.ENGLISH) } ?: ""
            val hintZh = advice.hint?.let { "：" + it.text(AdvisorLanguage.TRADITIONAL_CHINESE) } ?: ""
            val hintJa = advice.hint?.let { ": " + it.text(AdvisorLanguage.JAPANESE) } ?: ""
            language.pick(
                "We're in the red, and a short line can't pay for itself. Extend it to a bigger town$hintEn instead of raising fares.",
                "現金是負的，這條線太短，光漲價也救不了。把線延伸到更大的城鎮吧$hintZh。",
                "赤字ですが、短い路線では採算が取れません。運賃を上げるより、もっと大きな町へ延伸しましょう$hintJa。",
            )
        }

        is StationMasterAdvice.FirstLineLosing -> {
            val loss = AdvisorText.moneyText(advice.lossCents)
            val hintEn = advice.hint?.let { ": " + it.text(AdvisorLanguage.ENGLISH) } ?: ""
            val hintZh = advice.hint?.let { "，" + it.text(AdvisorLanguage.TRADITIONAL_CHINESE) } ?: ""
            val hintJa = advice.hint?.let { ": " + it.text(AdvisorLanguage.JAPANESE) } ?: ""
            val tapEn = if (advice.hint == null) "" else " Tap to look."
            val tapZh = if (advice.hint == null) "" else "點一下看位置。"
            val tapJa = if (advice.hint == null) "" else " Tap to look."
            language.pick(
                "This line lost $loss yesterday: the stations are too close and too few ride. Extend it to the next town$hintEn.$tapEn",
                "這條線昨天虧了 $loss：站太近、坐的人太少。把線延伸到下一個城鎮$hintZh。$tapZh",
                "この路線は昨日${loss}の赤字でした：駅が近すぎ、利用者が少なすぎます。次の町へ延伸しましょう$hintJa。$tapJa",
            )
        }

        is StationMasterAdvice.StationFull -> language.pick(
            "${advice.name} is full: passengers are giving up. Send more trains.",
            "「${advice.name}」站滿了，旅客開始放棄。加開列車吧。",
            "${advice.name}は満員で、乗客があきらめています。増発しましょう。",
        )

        is StationMasterAdvice.LineWithoutTrains -> language.pick(
            "${advice.name} has no trains yet. Open Lines and give it one.",
            "「${advice.name}」還沒有列車。打開「路線」幫它配車。",
            "${advice.name}にはまだ列車がありません。「路線」を開いて割り当てましょう。",
        )

        is StationMasterAdvice.NoPlaceToPass -> language.pick(
            "${advice.name}'s trains have no place to pass on its single track. Tap to add a passing loop.",
            "「${advice.name}」的列車在單線上沒有地方交會。點一下加待避線。",
            "${advice.name}の列車は単線上で行き違う場所がありません。タップで待避線を追加。",
        )

        is StationMasterAdvice.LineLosing -> lineLosingText(advice.name, advice.reason, advice.timetable, language)

        is StationMasterAdvice.StationCrowded -> language.pick(
            "${advice.name} is getting crowded. A train more would help.",
            "「${advice.name}」站越來越擠了，多一列車會好一些。",
            "${advice.name}が混んできました。1本増やすとよいでしょう。",
        )

        StationMasterAdvice.BuildTrack -> language.pick(
            "Welcome! Tap Build, the hammer, and lay some track to begin.",
            "歡迎！點鐵鎚「建設」，鋪一段軌道吧。",
            "ようこそ！ハンマーの「建設」をタップして、線路を敷いてみましょう。",
        )

        StationMasterAdvice.BuildStation -> language.pick(
            "Good track. Now add a platform on it for a station.",
            "軌道不錯。接著在軌道上加月台，蓋一座車站。",
            "いい線路です。次はホームを追加して駅を作りましょう。",
        )

        StationMasterAdvice.BuildSecondStation -> language.pick(
            "One station. A line needs a second one along the track.",
            "有一座車站了。路線要兩座，沿著軌道再蓋一座。",
            "駅が1つできました。路線には線路沿いにもう1駅必要です。",
        )

        StationMasterAdvice.CreateLine -> language.pick(
            "Stations ready. Open Lines and join them into a line.",
            "車站都好了。打開「路線」，把它們連成一條路線。",
            "駅の準備ができました。「路線」を開いて駅を路線で結びましょう。",
        )

        is StationMasterAdvice.Underserved -> language.pick(
            "Only ${advice.percent}% of ${advice.name}'s passengers got a train yesterday. At 80% the town round it grows taller: run more trains.",
            "昨天「${advice.name}」只有 ${advice.percent}% 的旅客搭上車。到 80% 附近的城市才會長高，加開列車吧。",
            "昨日、${advice.name}の乗客のうち列車に乗れたのは${advice.percent}%だけでした。80%になると周辺の町が高層化します：増発しましょう。",
        )

        is StationMasterAdvice.ZoneNearStation -> language.pick(
            "The town round ${advice.name} is growing, with empty land beside it. Tap here to zone it and choose what the town builds there.",
            "「${advice.name}」附近的城市正在成長，旁邊還有空地。點這裡劃分區，決定城市在那裡蓋什麼。",
            "${advice.name}周辺の町が成長中で、隣に空き地があります。ここをタップして用途地域を指定し、町が建てるものを選びましょう。",
        )

        is StationMasterAdvice.TownGrew -> language.pick(
            "The town round ${advice.name} grew ${advice.tenths / 10}.${advice.tenths % 10}% yesterday. Good service keeps it growing, fastest within 250 m of the station.",
            "「${advice.name}」附近的城市昨天成長了 ${advice.tenths / 10}.${advice.tenths % 10}%。服務好，城市就會繼續長大，車站 250 公尺內長得最快。",
            "${advice.name}周辺の町は昨日${advice.tenths / 10}.${advice.tenths % 10}%成長しました。良い運行が成長を支え、駅から250 m以内が最も速く伸びます。",
        )

        is StationMasterAdvice.HolidayComing -> {
            val plural = if (advice.days == 1L) "" else "s"
            val title = advice.kind.title(language)
            language.pick(
                "$title starts in ${advice.days} day$plural: about ${advice.percent}% more passengers on every line. Add trains or cars before it.",
                "${advice.days} 天後是$title，各線旅客約多 ${advice.percent}%。先加開列車或加掛車廂吧。",
                "${advice.days}日後に${title}が始まります：全路線で乗客が約${advice.percent}%増えます。前もって増発・増結しましょう。",
            )
        }

        is StationMasterAdvice.MaterialsShort -> language.pick(
            "The town round ${advice.name} ran short of building materials last night and grew slowly. Have a freight yard send materials, and give ${advice.name} a yard too (in the station panel's Freight section). Then make a line between them a freight line in Lines: any train carries freight, $FREIGHT_TONS_PER_CAR t a car.",
            "「${advice.name}」附近昨晚缺建材，城市長得慢。讓一座貨運場出建材，「${advice.name}」也蓋一座（在車站面板的「貨運」）。再到「路線」把連接兩站的路線設成貨運路線：不需要特別的貨車，任何列車每節載 $FREIGHT_TONS_PER_CAR 噸。",
            "${advice.name}周辺の町は昨夜建設資材が不足し、成長が遅れました。貨物ヤードから資材を送り、${advice.name}にもヤードを作りましょう（駅パネルの「貨物」）。それから「路線」で両駅を結ぶ路線を貨物線にします：どの列車も1両${FREIGHT_TONS_PER_CAR} t運べます。",
        )

        is StationMasterAdvice.ScenarioWelcome -> scenarioWelcomeText(advice.scenario, language)

        is StationMasterAdvice.GoalMet -> goalMetText(advice.scenario, advice.goal, advice.titles, language)

        is StationMasterAdvice.ScenarioCompleted -> {
            val rating = advice.rating.displayName(language)
            language.pick(
                "Challenge complete: $rating! The line runs on: keep it going.",
                "挑戰完成：$rating！路線照樣營運，繼續加油。",
                "チャレンジ達成：$rating！路線は運行を続けます。引き続きがんばりましょう。",
            )
        }

        is StationMasterAdvice.ShortSteamTrains -> language.pick(
            "${advice.name}'s steam trains carry only 50 a car, and short ones lose money. Take a train off the track and give it $SHORT_STEAM_CARS cars or more.",
            "「${advice.name}」的蒸汽列車每節只坐 50 人，車廂太少會虧錢。把列車收回，加掛到 $SHORT_STEAM_CARS 節以上吧。",
            "${advice.name}の蒸気列車は1両50人しか乗れず、短い編成では赤字です。列車を線路から下ろし、${SHORT_STEAM_CARS}両以上にしましょう。",
        )

        is StationMasterAdvice.FestivalComing -> {
            val plural = if (advice.days == 1L) "" else "s"
            val enStations = advice.stations.joinToString(" and ")
            val zhStations = advice.stations.joinToString("、")
            language.pick(
                "The Sky Lantern Festival starts in ${advice.days} day$plural: ${advice.percent}% more passengers at $enStations. Add trains before it.",
                "${advice.days} 天後是天燈節，${zhStations}的旅客會多 ${advice.percent}%。先加開列車吧。",
                "天燈祭りまであと${advice.days}日：${enStations}で乗客が${advice.percent}%増えます。前もって増発しましょう。",
            )
        }

        is StationMasterAdvice.NamedFestivalComing -> {
            val plural = if (advice.days == 1L) "" else "s"
            val title = advice.festival.title(language)
            val hours = advice.festival.hoursText(language)
            val enStations = advice.stations.joinToString(" and ")
            val zhStations = advice.stations.joinToString("、")
            language.pick(
                "$title starts in ${advice.days} day$plural: ${advice.percent}% more passengers at $enStations.$hours Add trains before it.",
                "${advice.days} 天後是$title，${zhStations}的旅客會多 ${advice.percent}%。${hours}先加開列車吧。",
                "${advice.days}日後に${title}が始まります：${enStations}で乗客が${advice.percent}%増えます。${hours}前もって増発しましょう。",
            )
        }

        is StationMasterAdvice.CrowdSurgeComing ->
            crowdSurgeText(advice.name, advice.days, advice.percent, advice.opens, advice.closes, language)

        is StationMasterAdvice.HolidayOver -> {
            val title = advice.kind.title(language)
            val riders = AdvisorText.grouped(advice.riders)
            if (advice.percent >= 0) {
                language.pick(
                    "$title is over: $riders riders a day, ${advice.percent}% more than before it.",
                    "${title}結束了：每天 $riders 人次，比連假前多 ${advice.percent}%。",
                    "${title}が終わりました：1日${riders}人、開始前より${advice.percent}%増です。",
                )
            } else {
                val fewer = -advice.percent
                language.pick(
                    "$title is over: $riders riders a day, $fewer% fewer than before it. Were the trains full?",
                    "${title}結束了：每天 $riders 人次，比連假前少 $fewer%。是不是車太擠了？",
                    "${title}が終わりました：1日${riders}人、開始前より${fewer}%減です。列車が満員でしたか？",
                )
            }
        }

        is StationMasterAdvice.TyphoonComing -> {
            val countEn = if (advice.stations == 1) "one" else "${advice.stations}"
            if (advice.days > 0) {
                val plural = if (advice.days == 1L) "" else "s"
                language.pick(
                    "A typhoon comes in ${advice.days} day$plural, over $countEn of our stations: about ${advice.percent}% fewer passengers there. Run fewer trains, or close those stations for it.",
                    "颱風 ${advice.days} 天後來襲，影響 ${advice.stations} 個車站，那裡的旅客會少約 ${advice.percent}%。可以減少班次，或先把車站封站。",
                    "${advice.days}日後に台風が来て、当社の${countEn}駅を通過します：そこでの乗客は約${advice.percent}%減ります。減便するか、その駅を閉鎖しましょう。",
                )
            } else {
                language.pick(
                    "A typhoon is blowing over $countEn of our stations: about ${advice.percent}% fewer passengers there today.",
                    "颱風正在影響 ${advice.stations} 個車站，今天那裡的旅客少約 ${advice.percent}%。",
                    "台風が当社の${countEn}駅を通過中です：今日はそこでの乗客が約${advice.percent}%減ります。",
                )
            }
        }

        is StationMasterAdvice.SightUnreachable -> {
            val stars = starsText(advice.stars)
            if (advice.status == StationMasterAttractionStatus.NO_STATION) {
                language.pick(
                    "${advice.english} $stars has no station to reach it. Put a station within 800 m and run a line to it.",
                    "${advice.chinese} $stars 沒有車站可到。在 800 公尺內蓋車站，再開一條線過去吧。",
                    "${advice.english} ${stars}には行ける駅がありません。800 m以内に駅を作り、路線を通しましょう。",
                )
            } else {
                val edgeEn = if (advice.edge) ", or to the map's edge." else "."
                val edgeZh = if (advice.edge) "，或地圖邊緣吧。" else "吧。"
                val edgeJa = if (advice.edge) "、または地図の端へ。" else "。"
                language.pick(
                    "${advice.english} $stars has no route from where tourists come. Join its station to one where people live$edgeEn",
                    "${advice.chinese} $stars 沒有客源路線。把它的車站接到有人住的車站$edgeZh",
                    "${advice.english} ${stars}には観光客の出発地からの経路がありません。その駅を住宅地の駅と結びましょう$edgeJa",
                )
            }
        }

        is StationMasterAdvice.TouristsComing -> {
            val title = advice.kind.title(language)
            if (advice.days > 0) {
                val plural = if (advice.days == 1L) "" else "s"
                language.pick(
                    "$title starts in ${advice.days} day$plural: about ×${advice.times} tourists at the sights. Add trains before it.",
                    "${advice.days} 天後是$title，景點的觀光客約 ×${advice.times}。先加開列車吧。",
                    "${advice.days}日後に${title}が始まります：観光地の観光客が約×${advice.times}になります。前もって増発しましょう。",
                )
            } else {
                language.pick(
                    "$title has begun: about ×${advice.times} tourists at the sights today.",
                    "${title}到了，今天景點的觀光客約 ×${advice.times}。",
                    "${title}が始まりました：今日の観光地の観光客は約×${advice.times}です。",
                )
            }
        }

        is StationMasterAdvice.NewCityRequests -> {
            val plural = if (advice.count == 1) "" else "s"
            val reward = AdvisorText.moneyText(advice.rewardCents)
            language.pick(
                "The city has ${advice.count} new request$plural for us, paying up to $reward. See Goals.",
                "城市提出 ${advice.count} 件新委託，最高補助 $reward。到「目標」看看吧。",
                "都市から新しい依頼が${advice.count}件届きました（最高$reward）。「目標」を確認しましょう。",
            )
        }

        is StationMasterAdvice.ModeShift -> language.pick(
            "Some riders find a scooter quicker. More trains will win them back.",
            "有些客人覺得騎車比較快。加開班次就能把他們拉回來。",
            "スクーターの方が速いと感じる乗客もいます。増発すれば取り戻せます。",
        )

        is StationMasterAdvice.TaxDue -> {
            val amount = AdvisorText.moneyText(advice.amountCents)
            val plural = if (advice.days == 1L) "" else "s"
            if (advice.enough) {
                language.pick(
                    "$amount of tax is due at the end of month ${advice.month}, in ${advice.days} day$plural. We have the cash; keep it until then.",
                    "${advice.month} 月底要繳稅 $amount（還有 ${advice.days} 天）。現金夠，先留著別花掉。",
                    "${advice.month}月末に税金${amount}の支払いがあります（あと${advice.days}日）。現金はあるので、それまで取っておきましょう。",
                )
            } else {
                language.pick(
                    "$amount of tax is due at the end of month ${advice.month}, in ${advice.days} day$plural, and we haven't the cash. Build less until then, or borrow.",
                    "${advice.month} 月底要繳稅 $amount（還有 ${advice.days} 天），現金不夠。這段時間少蓋一點，或先向銀行借款。",
                    "${advice.month}月末に税金${amount}の支払いがあります（あと${advice.days}日）が、現金が足りません。それまで建設を控えるか、借り入れましょう。",
                )
            }
        }

        is StationMasterAdvice.FuelSpell -> {
            if (advice.percent >= 0) {
                language.pick(
                    "Fuel and power cost ${advice.percent}% more for ${advice.days} days. A train or two fewer saves on energy.",
                    "油電價格上漲 ${advice.percent}%，持續 ${advice.days} 天。少開一兩列車可以省能源費。",
                    "燃料・電力費が${advice.days}日間${advice.percent}%上がります。1〜2本減らせばエネルギー費を節約できます。",
                )
            } else {
                val cheaper = -advice.percent
                language.pick(
                    "Fuel and power cost $cheaper% less for ${advice.days} days.",
                    "油電價格下跌 $cheaper%，持續 ${advice.days} 天。",
                    "燃料・電力費が${advice.days}日間${cheaper}%下がります。",
                )
            }
        }
    }

    private fun scenarioWelcomeText(scenario: String, language: AdvisorLanguage): String = when (scenario) {
        LIU_MINGCHUAN_ID -> language.pick(
            "1887: the governor wants Taiwan's first railway. Lay it from Keelung's harbour through Shiqiuling to Twatutia, then over the Tamsui to Hsinchu, within $LIU_MINGCHUAN_DEADLINE_YEARS years. Steam trains carry only 50 a car, so make them long. Tap Build, then Network, to begin!",
            "1887 年，巡撫要修台灣第一條鐵路：從基隆港穿過獅球嶺到大稻埕，再跨過淡水河鋪到新竹，$LIU_MINGCHUAN_DEADLINE_YEARS 年內完成。蒸汽列車每節只坐 50 人，列車要夠長。點「建設」再選「路網」開始吧！",
            "1887年、巡撫が台湾初の鉄道を望んでいます。基隆港から獅球嶺を抜けて大稲埕へ、さらに淡水河を越えて新竹まで、${LIU_MINGCHUAN_DEADLINE_YEARS}年以内に敷いてください。蒸気列車は1両50人しか乗れないので、長編成にしましょう。「建設」→「路線網」をタップして始めましょう！",
        )

        JIJI_ID -> {
            val riders = AdvisorText.grouped(JIJI_RIDERS_TARGET)
            val profit = AdvisorText.moneyText(JIJI_PROFIT_TARGET_CENTS)
            val en = "The Jiji Line is ours to lay again: from Ershui up the valley to Checheng. Reach Jiji, then Shuili, then Checheng, carry $riders riders a day and make a year's net profit of $profit. Turn on Trace real in Network to follow the old line. The first months are lean: a long line is dear to run until the towns along it grow, so start with one short train."
            language.pick(
                en,
                "集集線交給我們重新鋪：從二水沿著山谷到車埕。先到集集、再到水里、最後到車埕，每日運量達到 $riders 人次、一年淨利 $profit。在「路網」打開「沿真實鐵路」就能沿著舊線鋪。頭幾個月最辛苦：沿線城鎮長大之前，長路線的營運很花錢，先用一列短短的列車撐過去。",
                en,
            )
        }

        NEIWAN_ID -> {
            val riders = AdvisorText.grouped(NEIWAN_RIDERS_TARGET)
            val profit = AdvisorText.moneyText(NEIWAN_PROFIT_TARGET_CENTS)
            val en = "The Neiwan Line is ours to lay again: from Hsinchu through Zhudong into the hills to Neiwan. Reach Zhuzhong, then Zhudong, then Neiwan, carry $riders riders a day and make a year's net profit of $profit. Turn on Trace real in Network to follow the old line."
            language.pick(
                en,
                "內灣線交給我們重新鋪：從新竹經過竹東，一路進山到內灣。先到竹中、再到竹東、最後到內灣，每日運量達到 $riders 人次、一年淨利 $profit。在「路網」打開「沿真實鐵路」就能沿著舊線鋪。",
                en,
            )
        }

        else -> {
            val riders = AdvisorText.grouped(PINGXI_RIDERS_TARGET)
            val profit = AdvisorText.moneyText(PINGXI_PROFIT_TARGET_CENTS)
            language.pick(
                "The Pingxi Line is ours now, built for coal and losing money. Reach $riders riders a day and a year's net profit of $profit. The Sky Lantern Festival brings crowds to Shifen and Pingxi: get trains ready for it!",
                "平溪線交給我們了：這條為運煤而建的支線一直在虧錢。目標是每日運量 $riders 人次、一年淨利 $profit。天燈節會有大批人潮湧進十分和平溪，先把列車準備好！",
                "平渓線は私たちの路線になりました。石炭輸送のために造られ、赤字が続いています。1日の利用者${riders}人、年間純利益${profit}を達成しましょう。天灯祭りには十分と平渓に人が押し寄せます。列車を備えておきましょう！",
            )
        }
    }

    private fun goalMetText(scenario: String, goal: Int, titles: List<String>, language: AdvisorLanguage): String = when {
        scenario == LIU_MINGCHUAN_ID && goal in 0..3 -> when (goal) {
            0 -> language.pick(
                "Through Shiqiuling! Trains from Keelung reach Badu.",
                "獅球嶺打通了！基隆的列車開得到八堵了。",
                "獅球嶺を突破！基隆からの列車が八堵まで届きます。",
            )
            1 -> language.pick(
                "Keelung to Twatutia is open, as in 1891!",
                "基隆到大稻埕通車了，就像 1891 年！",
                "基隆〜大稲埕が開通、1891年と同じです！",
            )
            2 -> language.pick(
                "Over the Tamsui! The way to Taoyuan is open.",
                "跨過淡水河了！往桃仔園的路通了。",
                "淡水河を越えました！桃園への道が開けました。",
            )
            else -> language.pick(
                "On to Hsinchu! This is as far as the Qing railway reached, as in 1893.",
                "通車到新竹了！清代的鐵路就鋪到這裡，就像 1893 年。",
                "新竹まで開通！清代の鉄道はここまででした。1893年と同じです。",
            )
        }

        scenario == JIJI_ID && goal in 0..2 -> when (goal) {
            0 -> language.pick(
                "Trains from Ershui reach Jiji and its wooden station!",
                "二水的列車開到集集了，木造車站迎接遊客！",
                "Trains from Ershui reach Jiji and its wooden station!",
            )
            1 -> language.pick(
                "On to Shuili, the gateway to the hills!",
                "延伸到水里了，山城的門戶打開了！",
                "On to Shuili, the gateway to the hills!",
            )
            else -> language.pick(
                "Checheng! The whole Jiji Line runs again, Ershui to the timber village.",
                "到車埕了！整條集集線又通了，從二水一路到木業聚落。",
                "Checheng! The whole Jiji Line runs again, Ershui to the timber village.",
            )
        }

        scenario == NEIWAN_ID && goal in 0..2 -> when (goal) {
            0 -> language.pick(
                "Trains from Hsinchu reach Zhuzhong!",
                "新竹的列車開到竹中了！",
                "Trains from Hsinchu reach Zhuzhong!",
            )
            1 -> language.pick(
                "On to Zhudong, the biggest town on the line!",
                "延伸到竹東了，沿線最大的鎮熱鬧起來了！",
                "On to Zhudong, the biggest town on the line!",
            )
            else -> language.pick(
                "Neiwan! The whole Neiwan Line runs again, Hsinchu to the old street in the hills.",
                "到內灣了！整條內灣線又通了，從新竹一路到山裡的老街。",
                "Neiwan! The whole Neiwan Line runs again, Hsinchu to the old street in the hills.",
            )
        }

        else -> language.pick(
            "Goal met: ${titles.firstOrNull() ?: ""}!",
            "目標達成：${titles.lastOrNull() ?: ""}！",
            "目標達成：${titles.firstOrNull() ?: ""}！",
        )
    }

    private fun isLeapGameYear(year: Long): Boolean {
        val real = GameHolidayCalendar.FIRST_REAL_YEAR + year
        return (real % 4 == 0L && real % 100 != 0L) || real % 400 == 0L
    }

    private fun daysInMonth(month: Int, year: Long): Int = when (month) {
        2 -> if (isLeapGameYear(year)) 29 else 28
        4, 6, 9, 11 -> 30
        else -> 31
    }

    private fun lastDayOfMonth(month: Int, year: Long): Long =
        GameHolidayCalendar.day(year, month, daysInMonth(month, year))
}
