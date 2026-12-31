package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.SeasonalTourismStationKey.stationKey

/*
 * Decision 2131 (Android 1:1 port of iOS decision 1098,
 * `Sources/GamePresentation/ExplorationBounty.swift`, with decisions 1266, 1278,
 * 1855, and 2065): curated scenic rail exploration missions woven into the
 * Station Stamp Passport. Live progress is evaluated purely from snapshot state
 * with zero save-format or GameCore changes.
 *
 * Reuses [AdvisorLanguage] from `AdvisorText.kt` and [SeasonalTourismStationKey]
 * from `SeasonalTourismSpecialSpec.kt`. Decision 2507 keeps its progress and shows it
 * (`StationMissions.kt`).
 */

/** Overseas real-world maps and their railway system IDs (mirrors iOS `OverseasMap`). */
enum class ExplorationBountyOverseasMap(
    val rawValue: String,
    val primarySystem: String,
    val systems: List<String>,
) {
    HONG_KONG("hongKong", "hkmtr", listOf("hkmtr")),
    ROVANIEMI("rovaniemi", "vr", listOf("vr")),
    FUKUOKA(
        "fukuoka",
        "fksubway",
        listOf(
            "fksubway",
            "kyushushinkansen",
            "jrkyushu",
            "sanyoshinkansen",
            "kumamotocity",
            "nagasakitram",
            "kagoshimatram",
            "kitakyushumonorail",
        ),
    ),
    KANSAI(
        "kansai",
        "osakametro",
        listOf(
            "osakametro",
            "sanyoshinkansen",
            "tokaidoshinkansen",
            "jrwest",
            "hankyu",
            "hanshin",
            "kintetsu",
            "keihan",
            "nankai",
        ),
    ),

    /** Decision 1855: Tokyo has no open bounties while it is not open. */
    TOKYO("tokyo", "jreast", listOf("jreast")),
    ;

    companion object {
        /**
         * Decision 1266: stations of a system shared by two maps that lie on a map
         * other than the first holding it (`Sanyo Shinkansen` on Kansai's map).
         */
        val sectionStations: Map<ExplorationBountyOverseasMap, Map<String, List<String>>> = mapOf(
            KANSAI to mapOf(
                "sanyoshinkansen" to listOf("新大阪", "新神戶", "新神戸", "西明石", "姬路", "姫路"),
            ),
        )

        private val sectionStationKeys: Map<ExplorationBountyOverseasMap, Map<String, Set<String>>> =
            sectionStations.mapValues { (_, systemsMap) ->
                systemsMap.mapValues { (_, names) -> names.mapTo(linkedSetOf()) { stationKey(it) } }
            }

        /** First map whose systems list includes [systemId], or `null` for Taiwan's systems. */
        fun mapOfSystem(systemId: String): ExplorationBountyOverseasMap? =
            entries.firstOrNull { systemId in it.systems }

        /**
         * Decision 1266: map holding station [stationName] of system [systemId].
         * Disambiguates systems shared between two maps (such as `sanyoshinkansen`).
         */
        fun mapOfSystem(systemId: String, stationName: String): ExplorationBountyOverseasMap? {
            val holders = entries.filter { systemId in it.systems }
            if (holders.size <= 1) return holders.firstOrNull()
            val key = stationKey(stationName)
            return holders.firstOrNull { sectionStationKeys[it]?.get(systemId)?.contains(key) == true }
                ?: holders.firstOrNull()
        }
    }
}

/** Geographic scope of a curated scenic rail exploration mission. */
enum class ExplorationBountyRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    KYUSHU("kyushu"),

    /** Decision 1278: Japan's Kansai map, apart from Kyushu's. */
    KANSAI("kansai"),
    ROVANIEMI("rovaniemi"),
    UNIVERSAL("universal"),
    ;

    val id: String get() = rawValue

    /** SF Symbol representing this region in the passport. */
    val symbolName: String
        get() = when (this) {
            TAIWAN -> "tram.fill"
            HONG_KONG -> "ferry.fill"
            KYUSHU -> "sparkles"
            KANSAI -> "building.columns.fill"
            ROVANIEMI -> "snowflake"
            UNIVERSAL -> "map.fill"
        }

    /** Trilingual display name for this region. */
    fun title(language: AdvisorLanguage): String = when (this) {
        TAIWAN -> language.pick("Taiwan", "台灣鐵道", "台湾")
        HONG_KONG -> language.pick("Hong Kong", "香港鐵道", "香港")
        KYUSHU -> language.pick("Kyushu, Japan", "日本九州", "日本・九州")
        KANSAI -> language.pick("Kansai, Japan", "日本京阪神", "日本・京阪神")
        ROVANIEMI -> language.pick("Rovaniemi, Finland", "芬蘭羅瓦涅米", "フィンランド・ロヴァニエミ")
        UNIVERSAL -> language.pick("All Maps", "全路網探索", "全マップ共通")
    }

    companion object {
        /** Decision 1278: longitude dividing Kyushu/Yamaguchi and Kansai (`RailDiscoveryRegion.japanEastOfKyushu`). */
        const val JAPAN_EAST_OF_KYUSHU: Double = 133.75

        /** Canonical order of real-world regions when no specific region is active. */
        val realWorldRegions: List<ExplorationBountyRegion> = listOf(
            TAIWAN,
            HONG_KONG,
            KYUSHU,
            KANSAI,
            ROVANIEMI,
        )

        /**
         * Detects the region from a map anchor's ISO country code and longitude
         * (mirrors `RailDiscoveryRegion.detect(for:)`). Returns `null` for blank/custom
         * maps or countries outside the five curated regions.
         */
        fun detect(countryCode: String?, longitudeDegrees: Double): ExplorationBountyRegion? = when (countryCode) {
            "TW" -> TAIWAN
            "JP" -> if (longitudeDegrees >= JAPAN_EAST_OF_KYUSHU) KANSAI else KYUSHU
            "HK" -> HONG_KONG
            "FI" -> ROVANIEMI
            else -> null
        }

        /** Detects the active map's region from [world], or `null` when absent or blank/custom. */
        fun detect(world: ExplorationBountyWorldSnapshot?): ExplorationBountyRegion? {
            if (world == null) return null
            return detect(world.countryCode, world.longitudeDegrees)
        }

        /**
         * Infers the player's primary region from collected station stamps when no
         * active world is open (for example, on the start screen). Ties preserve
         * [realWorldRegions] canonical order (earlier wins).
         */
        fun inferFromStamps(stamps: List<ExplorationBountyStamp>): ExplorationBountyRegion? {
            if (stamps.isEmpty()) return null
            val counts = HashMap<ExplorationBountyRegion, Int>()
            for (stamp in stamps) {
                val overseas = ExplorationBountyOverseasMap.mapOfSystem(stamp.system, stamp.chinese)
                val region = if (overseas != null) {
                    when (overseas) {
                        ExplorationBountyOverseasMap.HONG_KONG -> HONG_KONG
                        ExplorationBountyOverseasMap.FUKUOKA -> KYUSHU
                        ExplorationBountyOverseasMap.KANSAI -> KANSAI
                        ExplorationBountyOverseasMap.ROVANIEMI -> ROVANIEMI
                        ExplorationBountyOverseasMap.TOKYO -> continue
                    }
                } else {
                    TAIWAN
                }
                counts[region] = (counts[region] ?: 0) + 1
            }
            var best: ExplorationBountyRegion? = null
            var bestCount = 0
            for (region in realWorldRegions) {
                val count = counts[region] ?: 0
                if (count > bestCount) {
                    best = region
                    bestCount = count
                }
            }
            return best
        }
    }
}

/** A collected station stamp record (read-only mirror of iOS `StationStamp`). */
data class ExplorationBountyStamp(
    val key: String,
    val chinese: String,
    val english: String? = null,
    val system: String,
)

/** A station in the live world snapshot (read-only mirror of iOS `Station` + yesterday's flow). */
data class ExplorationBountyStation(
    val id: Long,
    val name: String,
    val isDepot: Boolean = false,
    val isClosed: Boolean = false,
    val boardedYesterday: Long = 0,
    val alightedYesterday: Long = 0,
)

/** A line in the live world snapshot (read-only mirror of iOS `ServiceLine`). */
data class ExplorationBountyLine(
    val id: Long,
    val stops: List<Long>,
    val isFreight: Boolean = false,
    val hasAssignedTrains: Boolean = false,
    val hasRuns: Boolean = false,
)

/** Pure Kotlin snapshot of the live world fields inspected by [ExplorationBounty]. */
data class ExplorationBountyWorldSnapshot(
    val countryCode: String? = null,
    val longitudeDegrees: Double = 0.0,
    val stations: List<ExplorationBountyStation> = emptyList(),
    val lines: List<ExplorationBountyLine> = emptyList(),
)

/** A curated real-world station target counted toward a scenic rail mission. */
data class ExplorationStop(
    val nameZH: String,
    val nameEN: String,
    val nameJA: String,
    /**
     * Chinese name of the station on the map when shown under another label
     * (decision 2065); becomes [key] and the first alias source.
     */
    val stationName: String? = null,
    val extraAliases: List<String> = emptyList(),
) {
    /** Canonical normalized station key matching iOS `RealRailways.stationKey(_:)`. */
    val key: String = stationKey(stationName ?: nameZH)

    /** Pre-normalized lookup keys across canonical name, English, Japanese, and extras. */
    val aliases: List<String> = buildList {
        val sources = listOf(stationName ?: nameZH, nameEN, nameJA) + extraAliases
        for (raw in sources) {
            val normalized = stationKey(raw)
            if (normalized.isNotEmpty() && normalized !in this) {
                add(normalized)
            }
        }
    }

    fun name(language: AdvisorLanguage): String = language.pick(nameEN, nameZH, nameJA)

    /** Whether any normalized station/stamp key in [normalizedKeys] matches this stop. */
    fun matches(normalizedKeys: Set<String>): Boolean = aliases.any { it in normalizedKeys }
}

/** Completion rule evaluated deterministically from world snapshot and stamps. */
sealed class ExplorationBountyRequirement {
    abstract val targetCount: Int

    /** Serve (on a passenger line / with ridership) or stamp at least [target] of [stops]. */
    data class Stations(val stops: List<ExplorationStop>, val target: Int) : ExplorationBountyRequirement() {
        override val targetCount: Int get() = target
    }

    /** Operate at least [targetLines] passenger lines calling at [minStops]+ active stops with trains or timetable runs. */
    data class BranchLineStops(val minStops: Int, val targetLines: Int) : ExplorationBountyRequirement() {
        override val targetCount: Int get() = targetLines
    }

    /** Operate at least [target] passenger lines with trains assigned or timetable runs. */
    data class ActivePassengerLines(val target: Int) : ExplorationBountyRequirement() {
        override val targetCount: Int get() = target
    }

    /** Connect at least [target] interchange stations served by [minLines]+ passenger lines. */
    data class InterchangeHubs(val minLines: Int, val target: Int) : ExplorationBountyRequirement() {
        override val targetCount: Int get() = target
    }

    /** Serve at least [target] active passenger stations across lines. */
    data class ServedStations(val target: Int) : ExplorationBountyRequirement() {
        override val targetCount: Int get() = target
    }

    /** Collect at least [target] unique station stamps across any real-world maps. */
    data class CollectedStamps(val target: Int) : ExplorationBountyRequirement() {
        override val targetCount: Int get() = target
    }
}

/** A single curated scenic rail exploration mission. */
data class ExplorationBountyMission(
    val id: String,
    val region: ExplorationBountyRegion,
    val symbolName: String,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
    val descriptionZH: String,
    val descriptionEN: String,
    val descriptionJA: String,
    val requirement: ExplorationBountyRequirement,
) {
    val targetCount: Int get() = requirement.targetCount

    fun title(language: AdvisorLanguage): String = language.pick(titleEN, titleZH, titleJA)

    fun description(language: AdvisorLanguage): String = language.pick(descriptionEN, descriptionZH, descriptionJA)
}

/** Live evaluated progress of an [ExplorationBountyMission]. */
data class ExplorationBountyProgress(
    val mission: ExplorationBountyMission,
    val completedCount: Int,
    val targetCount: Int,
    /** Canonical keys of curated stops already reached (empty for non-station missions). */
    val matchedStopKeys: List<String>,
    /** Curated stops not yet reached, in catalog order (empty for non-station missions). */
    val remainingStops: List<ExplorationStop>,
) {
    val id: String get() = mission.id

    /** Progress clamped to `0..targetCount` for display counters. */
    val clampedCount: Int get() = completedCount.coerceAtLeast(0).coerceAtMost(targetCount.coerceAtLeast(0))

    /** Completion fraction in `0.0..1.0`. */
    val fraction: Double
        get() {
            if (targetCount <= 0) return 1.0
            return (completedCount.toDouble() / targetCount.toDouble()).coerceIn(0.0, 1.0)
        }

    /** Whether the mission target has been reached. */
    val isCompleted: Boolean get() = completedCount >= targetCount

    /** Compact `completed/target` counter string. */
    val counterText: String get() = "$clampedCount/$targetCount"

    /** Actionable trilingual next-step hint tailored to remaining progress. */
    fun nextHint(language: AdvisorLanguage): String {
        if (isCompleted) {
            return language.pick(
                "Exploration mission complete!",
                "已完成這趟巡線探索！",
                "この巡線ミッションを達成しました！",
            )
        }
        val remaining = maxOf(1, targetCount - completedCount)
        return when (val req = mission.requirement) {
            is ExplorationBountyRequirement.Stations -> {
                val suggestions = remainingStops.take(2).map { it.name(language) }
                if (suggestions.isNotEmpty()) {
                    language.pick(
                        "Next stops to serve or stamp: ${suggestions.joinToString(", ")}",
                        "下一站建議：${suggestions.joinToString("、")}（開通載客路線或收集紀念章即可計入）",
                        "次の目標駅：${suggestions.joinToString("・")}（旅客路線で結ぶかスタンプ獲得で達成）",
                    )
                } else {
                    language.pick(
                        "Serve or stamp $remaining more featured station(s).",
                        "還差 $remaining 座指定車站，開通客運或收集紀念章即可計入。",
                        "あと $remaining 駅を旅客路線で結ぶかスタンプを集めよう。",
                    )
                }
            }

            is ExplorationBountyRequirement.BranchLineStops -> language.pick(
                "Operate $remaining more passenger line(s) with ${req.minStops}+ stops and assigned trains.",
                "營運 $remaining 條停靠 ${req.minStops} 站以上並已配車的客運路線。",
                "${req.minStops} 駅以上に停車し列車を配置した旅客路線をあと $remaining 路線運行しよう。",
            )

            is ExplorationBountyRequirement.ActivePassengerLines -> language.pick(
                "Run $remaining more active passenger line(s) with trains assigned.",
                "再開通 $remaining 條配置列車營運中的客運路線。",
                "列車を運行する旅客路線をあと $remaining 路線増やそう。",
            )

            is ExplorationBountyRequirement.InterchangeHubs -> language.pick(
                "Link $remaining more interchange station(s) served by ${req.minLines}+ passenger lines.",
                "再串聯 $remaining 座由 ${req.minLines} 條以上客運線交會的轉乘站。",
                "${req.minLines} 路線以上が交わる乗換駅をあと $remaining 駅つくろう。",
            )

            is ExplorationBountyRequirement.ServedStations -> language.pick(
                "Connect $remaining more active passenger station(s) to your lines.",
                "讓客運路線再服務 $remaining 座營運中車站。",
                "旅客路線であと $remaining 駅を新たに結ぼう。",
            )

            is ExplorationBountyRequirement.CollectedStamps -> language.pick(
                "Carry passengers on real-world maps to collect $remaining more station stamp(s).",
                "在實景地圖載客停靠真實車站，再收集 $remaining 枚紀念章。",
                "実在の地図で旅客を運び、あと $remaining 枚の駅スタンプを集めよう。",
            )
        }
    }
}

/** Featured vs. other-region partition of evaluated exploration progress. */
data class ExplorationBountyPartition(
    val featured: List<ExplorationBountyProgress>,
    val otherRegions: List<ExplorationBountyProgress>,
)

/** Curated catalog and deterministic evaluator for scenic rail exploration missions. */
object ExplorationBounty {
    /** Mirrors iOS `RealRailways.Station.shown(_:)`: replaces the first `_` split with ` (...)`. */
    fun shownStationName(english: String): String {
        val cut = english.indexOf('_')
        if (cut < 0) return english
        return "${english.substring(0, cut)} (${english.substring(cut + 1).replace('_', ' ')})"
    }

    private class Snapshot(
        world: ExplorationBountyWorldSnapshot?,
        stamps: List<ExplorationBountyStamp>,
    ) {
        val visitedStationKeys: Set<String>
        val activePassengerLineCount: Int
        val servedPassengerStationCount: Int
        val passengerLinesByStopCount: List<Int>
        val lineCountPerStation: Map<Long, Int>
        val collectedStampCount: Int

        init {
            val keys = LinkedHashSet<String>()
            val uniqueStampKeys = LinkedHashSet<String>()
            for (stamp in stamps) {
                uniqueStampKeys.add(stamp.key)
                val k1 = stationKey(stamp.key)
                if (k1.isNotEmpty()) keys.add(k1)
                val k2 = stationKey(stamp.chinese)
                if (k2.isNotEmpty()) keys.add(k2)
                val english = stamp.english
                if (english != null) {
                    val k3 = stationKey(english)
                    if (k3.isNotEmpty()) keys.add(k3)
                    val k4 = stationKey(shownStationName(english))
                    if (k4.isNotEmpty()) keys.add(k4)
                }
            }
            collectedStampCount = uniqueStampKeys.size

            if (world == null) {
                visitedStationKeys = keys
                activePassengerLineCount = 0
                servedPassengerStationCount = 0
                passengerLinesByStopCount = emptyList()
                lineCountPerStation = emptyMap()
            } else {
                val activeStationsById = world.stations
                    .filter { !it.isDepot && !it.isClosed }
                    .associateBy { it.id }

                val servedStationIds = LinkedHashSet<Long>()
                val linesAtStation = HashMap<Long, Int>()
                var activeLines = 0
                val activeLineStopCounts = ArrayList<Int>()

                for (line in world.lines) {
                    if (line.isFreight) continue
                    val uniqueActiveStops = line.stops.toSet().filter { it in activeStationsById }
                    if (uniqueActiveStops.size < 2) continue
                    for (stopId in uniqueActiveStops) {
                        servedStationIds.add(stopId)
                        linesAtStation[stopId] = (linesAtStation[stopId] ?: 0) + 1
                    }
                    if (line.hasAssignedTrains || line.hasRuns) {
                        activeLines += 1
                        activeLineStopCounts.add(uniqueActiveStops.size)
                    }
                }

                for (station in activeStationsById.values) {
                    if (station.boardedYesterday > 0 || station.alightedYesterday > 0) {
                        servedStationIds.add(station.id)
                    }
                }

                for (stationId in servedStationIds) {
                    val station = activeStationsById[stationId] ?: continue
                    val key = stationKey(station.name)
                    if (key.isNotEmpty()) keys.add(key)
                }

                visitedStationKeys = keys
                activePassengerLineCount = activeLines
                servedPassengerStationCount = servedStationIds.size
                passengerLinesByStopCount = activeLineStopCounts
                lineCountPerStation = linesAtStation
            }
        }
    }

    /**
     * All curated scenic rail exploration missions across Taiwan, Hong Kong,
     * Kyushu, Kansai, Rovaniemi, and universal network milestones.
     */
    val catalog: List<ExplorationBountyMission> = listOf(
        // Taiwan
        ExplorationBountyMission(
            id = "tw-pingxi-branch",
            region = ExplorationBountyRegion.TAIWAN,
            symbolName = "mountain.2.fill",
            titleZH = "平溪支線山谷巡禮",
            titleEN = "Pingxi Valley Branch Tour",
            titleJA = "平渓線・渓谷の支線めぐり",
            descriptionZH = "深入基隆河谷煤礦支線，走訪瑞芳、猴硐、十分、平溪與菁桐五座經典山谷小站中的任四站。",
            descriptionEN = "Trace the Keelung River valley branch by serving or stamping 4 of 5 stations from Ruifang to Jingtong.",
            descriptionJA = "基隆河渓谷を走る平渓線で、瑞芳・猴硐・十分・平渓・菁桐の5駅のうち4駅を結ぶかスタンプを集めよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "瑞芳", nameEN = "Ruifang", nameJA = "瑞芳"),
                    ExplorationStop(nameZH = "猴硐", nameEN = "Houtong", nameJA = "猴硐"),
                    ExplorationStop(nameZH = "十分", nameEN = "Shifen", nameJA = "十分"),
                    ExplorationStop(nameZH = "平溪", nameEN = "Pingxi", nameJA = "平渓"),
                    ExplorationStop(nameZH = "菁桐", nameEN = "Jingtong", nameJA = "菁桐"),
                ),
                target = 4,
            ),
        ),
        ExplorationBountyMission(
            id = "tw-mountain-branches",
            region = ExplorationBountyRegion.TAIWAN,
            symbolName = "leaf.fill",
            titleZH = "集集與內灣山城小站",
            titleEN = "Jiji & Neiwan Hilltop Gems",
            titleJA = "集集線・内湾線の山あいの小駅",
            descriptionZH = "串聯南投集集線與新竹內灣線的山城風情，造訪二水、集集、車埕、竹中、合興與內灣中的任四站。",
            descriptionEN = "Explore Taiwan's timber and valley branches by serving or stamping 4 of 6 stations across Jiji and Neiwan.",
            descriptionJA = "集集線と内湾線の名駅をめぐり、二水・集集・車埕・竹中・合興・内湾の6駅から4駅を訪れよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "二水", nameEN = "Ershui", nameJA = "二水"),
                    ExplorationStop(nameZH = "集集", nameEN = "Jiji", nameJA = "集集"),
                    ExplorationStop(nameZH = "車埕", nameEN = "Checheng", nameJA = "車埕"),
                    ExplorationStop(nameZH = "竹中", nameEN = "Zhuzhong", nameJA = "竹中"),
                    ExplorationStop(nameZH = "合興", nameEN = "Hexing", nameJA = "合興"),
                    ExplorationStop(nameZH = "內灣", nameEN = "Neiwan", nameJA = "内湾"),
                ),
                target = 4,
            ),
        ),
        ExplorationBountyMission(
            id = "tw-east-rift-coast",
            region = ExplorationBountyRegion.TAIWAN,
            symbolName = "water.waves",
            titleZH = "花東海岸與縱谷巡線",
            titleEN = "East Rift Valley & Pacific Line",
            titleJA = "花東縦谷と太平洋沿岸ルート",
            descriptionZH = "沿著太平洋岸與花東縱谷一路南行，於宜蘭、花蓮、玉里、池上、臺東與枋寮六站中達成任四站。",
            descriptionEN = "Follow Taiwan's eastern coast and rift valley by serving or stamping 4 of 6 stops from Yilan to Fangliao.",
            descriptionJA = "太平洋岸から花東縦谷へ南下し、宜蘭・花蓮・玉里・池上・台東・枋寮の6駅のうち4駅を達成しよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "宜蘭", nameEN = "Yilan", nameJA = "宜蘭"),
                    ExplorationStop(nameZH = "花蓮", nameEN = "Hualien", nameJA = "花蓮"),
                    ExplorationStop(nameZH = "玉里", nameEN = "Yuli", nameJA = "玉里"),
                    ExplorationStop(nameZH = "池上", nameEN = "Chishang", nameJA = "池上"),
                    ExplorationStop(nameZH = "臺東", nameEN = "Taitung", nameJA = "台東"),
                    ExplorationStop(nameZH = "枋寮", nameEN = "Fangliao", nameJA = "枋寮"),
                ),
                target = 4,
            ),
        ),
        ExplorationBountyMission(
            id = "tw-round-island-hubs",
            region = ExplorationBountyRegion.TAIWAN,
            symbolName = "arrow.triangle.2.circlepath",
            titleZH = "環島縱貫起訖巡禮",
            titleEN = "Round-Island Mainline Terminals",
            titleJA = "台湾縦貫・主要ターミナル巡礼",
            descriptionZH = "橫跨北中南縱貫鐵道重要樞紐，走訪基隆、臺北、彰化、嘉義、高雄與屏東六大名站中的任四站。",
            descriptionEN = "Span Taiwan's historic western mainline by serving or stamping 4 of 6 landmark terminals from Keelung to Pingtung.",
            descriptionJA = "基隆・台北・彰化・嘉義・高雄・屏東の6大主要駅のうち4駅を旅客路線で結ぶかスタンプを集めよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "基隆", nameEN = "Keelung", nameJA = "基隆"),
                    ExplorationStop(
                        nameZH = "臺北",
                        nameEN = "Taipei",
                        nameJA = "台北",
                        extraAliases = listOf("台北車站", "Taipei Main Station"),
                    ),
                    ExplorationStop(nameZH = "彰化", nameEN = "Changhua", nameJA = "彰化"),
                    ExplorationStop(nameZH = "嘉義", nameEN = "Chiayi", nameJA = "嘉義"),
                    ExplorationStop(nameZH = "高雄", nameEN = "Kaohsiung", nameJA = "高雄"),
                    ExplorationStop(nameZH = "屏東", nameEN = "Pingtung", nameJA = "屏東"),
                ),
                target = 4,
            ),
        ),

        // Hong Kong
        ExplorationBountyMission(
            id = "hk-harbour-airport-branch",
            region = ExplorationBountyRegion.HONG_KONG,
            symbolName = "airplane.departure",
            titleZH = "渡海機場與竹篙灣支線探索",
            titleEN = "Harbour, Airport & Resort Branch",
            titleJA = "維多利亜港・空港＆リゾート支線",
            descriptionZH = "橫越維港與大嶼山跨海走廊，於香港、九龍、青衣、機場、欣澳與竹篙灣主題樂園六站中達成任四站。",
            descriptionEN = "Cross Victoria Harbour out to Lantau by serving or stamping 4 of 6 stations from Hong Kong to Penny's Bay Theme Park.",
            descriptionJA = "ビクトリアハーバーからランタオ島へ渡り、香港・九龍・青衣・空港・欣澳・竹篙湾テーマパークの6駅から4駅を達成しよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "香港", nameEN = "Hong Kong", nameJA = "香港"),
                    ExplorationStop(nameZH = "九龍", nameEN = "Kowloon", nameJA = "九龍"),
                    ExplorationStop(nameZH = "青衣", nameEN = "Tsing Yi", nameJA = "青衣"),
                    ExplorationStop(
                        nameZH = "機場",
                        nameEN = "Airport",
                        nameJA = "空港",
                        extraAliases = listOf("香港國際機場"),
                    ),
                    ExplorationStop(nameZH = "欣澳", nameEN = "Sunny Bay", nameJA = "欣澳"),
                    // Decision 2065: shown by its bay; matched by the map's station and stamps.
                    ExplorationStop(
                        nameZH = "竹篙灣主題樂園",
                        nameEN = "Penny's Bay Theme Park",
                        nameJA = "竹篙湾テーマパーク",
                        stationName = "迪士尼",
                        extraAliases = listOf("Disneyland Resort", "ディズニーリゾート"),
                    ),
                ),
                target = 4,
            ),
        ),
        ExplorationBountyMission(
            id = "hk-island-tuenma-corridor",
            region = ExplorationBountyRegion.HONG_KONG,
            symbolName = "ferry.fill",
            titleZH = "港島南岸與屯馬山海巡線",
            titleEN = "South Island & Tuen Ma Corridor",
            titleJA = "南港島線＆屯馬線の山海ルート",
            descriptionZH = "串起港島南區高架海景與新界屯馬大動脈，走訪金鐘、海洋公園、海怡半島、紅磡、沙田與屯門中的任四站。",
            descriptionEN = "Pair the South Island coastal viaduct with the New Territories spine across 4 of 6 stops from Admiralty to Tuen Mun.",
            descriptionJA = "南港島線の海辺高架と新界の幹線を巡り、金鐘・海洋公園・海怡半島・紅磡・沙田・屯門から4駅を訪れよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "金鐘", nameEN = "Admiralty", nameJA = "金鐘"),
                    ExplorationStop(nameZH = "海洋公園", nameEN = "Ocean Park", nameJA = "オーシャンパーク"),
                    ExplorationStop(nameZH = "海怡半島", nameEN = "South Horizons", nameJA = "海怡半島"),
                    ExplorationStop(nameZH = "紅磡", nameEN = "Hung Hom", nameJA = "紅磡"),
                    ExplorationStop(nameZH = "沙田", nameEN = "Sha Tin", nameJA = "沙田"),
                    ExplorationStop(nameZH = "屯門", nameEN = "Tuen Mun", nameJA = "屯門"),
                ),
                target = 4,
            ),
        ),

        // Japan Kyushu
        ExplorationBountyMission(
            id = "jp-kyushu-onsen-shinkansen",
            region = ExplorationBountyRegion.KYUSHU,
            symbolName = "sparkles",
            titleZH = "九州名站與西九州溫泉支線",
            titleEN = "Kyushu Hubs & Onsen Shinkansen",
            titleJA = "九州の名駅と西九州温泉ルート",
            descriptionZH = "從博多與小倉轉乘西九州溫泉走廊，造訪博多、小倉、佐賀、武雄溫泉、嬉野溫泉與長崎六站中的任四站。",
            descriptionEN = "Ride from Hakata and Kokura into the hot-spring corridor by serving or stamping 4 of 6 stations to Nagasaki.",
            descriptionJA = "博多・小倉から佐賀・武雄温泉・嬉野温泉・長崎へと続く西九州温泉ルート6駅のうち4駅を達成しよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "博多", nameEN = "Hakata", nameJA = "博多"),
                    ExplorationStop(nameZH = "小倉", nameEN = "Kokura", nameJA = "小倉"),
                    ExplorationStop(nameZH = "佐賀", nameEN = "Saga", nameJA = "佐賀"),
                    ExplorationStop(nameZH = "武雄溫泉", nameEN = "Takeo-Onsen", nameJA = "武雄温泉"),
                    ExplorationStop(nameZH = "嬉野溫泉", nameEN = "Ureshino-Onsen", nameJA = "嬉野温泉"),
                    ExplorationStop(nameZH = "長崎", nameEN = "Nagasaki", nameJA = "長崎"),
                ),
                target = 4,
            ),
        ),
        ExplorationBountyMission(
            id = "jp-fukuoka-kumamoto-tram",
            region = ExplorationBountyRegion.KYUSHU,
            symbolName = "tram.circle.fill",
            titleZH = "福岡都會與熊本城下市電巡禮",
            titleEN = "Fukuoka Metro & Kumamoto Castle Tram",
            titleJA = "福岡都市圏と熊本城下・市電めぐり",
            descriptionZH = "串聯福岡地下鐵與熊本路面電車城下街景，走訪天神、福岡機場、大濠公園、熊本、熊本城・市役所前與水前寺公園中的任四站。",
            descriptionEN = "Link Fukuoka's subway with Kumamoto's castle-town trams across 4 of 6 stops from Tenjin to Suizenji Park.",
            descriptionJA = "福岡市地下鉄と熊本市電を巡り、天神・福岡空港・大濠公園・熊本・熊本城・市役所前・水前寺公園から4駅を達成しよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "天神", nameEN = "Tenjin", nameJA = "天神"),
                    ExplorationStop(nameZH = "福岡機場", nameEN = "Fukuoka Airport", nameJA = "福岡空港"),
                    ExplorationStop(nameZH = "大濠公園", nameEN = "Ohorikoen", nameJA = "大濠公園"),
                    ExplorationStop(nameZH = "熊本", nameEN = "Kumamoto", nameJA = "熊本"),
                    ExplorationStop(nameZH = "熊本城・市役所前", nameEN = "Kumamoto Castle / City Hall", nameJA = "熊本城・市役所前"),
                    ExplorationStop(nameZH = "水前寺公園", nameEN = "Suizenji Park", nameJA = "水前寺公園"),
                ),
                target = 4,
            ),
        ),

        // Japan Kansai (decision 1278)
        ExplorationBountyMission(
            id = "jp-kansai-three-cities",
            region = ExplorationBountyRegion.KANSAI,
            symbolName = "building.columns.fill",
            titleZH = "京阪神三都巡禮",
            titleEN = "Kyoto, Osaka & Kobe",
            titleJA = "京阪神・三都めぐり",
            descriptionZH = "沿 JR 京都・神戶線串起三座城市，走訪京都、高槻、新大阪、大阪、三之宮與神戶六站中的任四站。",
            descriptionEN = "Link the three cities along JR's Kyoto and Kobe Lines by serving or stamping 4 of 6 stations from Kyoto to Kobe.",
            descriptionJA = "JR京都・神戸線で三都を結び、京都・高槻・新大阪・大阪・三ノ宮・神戸の6駅から4駅を達成しよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "京都", nameEN = "Kyoto", nameJA = "京都"),
                    ExplorationStop(nameZH = "高槻", nameEN = "Takatsuki", nameJA = "高槻"),
                    ExplorationStop(nameZH = "新大阪", nameEN = "Shin-Osaka", nameJA = "新大阪"),
                    ExplorationStop(nameZH = "大阪", nameEN = "Osaka", nameJA = "大阪"),
                    ExplorationStop(nameZH = "三之宮", nameEN = "Sannomiya", nameJA = "三ノ宮"),
                    ExplorationStop(nameZH = "神戶", nameEN = "Kobe", nameJA = "神戸"),
                ),
                target = 4,
            ),
        ),
        ExplorationBountyMission(
            id = "jp-kansai-midosuji-hankyu",
            region = ExplorationBountyRegion.KANSAI,
            symbolName = "tram.circle.fill",
            titleZH = "御堂筋線與阪急京都線",
            titleEN = "Midosuji Line & Hankyu to Kyoto",
            titleJA = "御堂筋線と阪急京都線",
            descriptionZH = "從難波沿御堂筋線北上梅田，再搭阪急到京都，走訪難波、梅田、大阪梅田、十三、桂與京都河原町六站中的任四站。",
            descriptionEN = "Ride the Midosuji Line north to Umeda, then Hankyu to Kyoto: 4 of 6 stations from Namba to Kyoto-kawaramachi.",
            descriptionJA = "御堂筋線で梅田へ、阪急で京都へ。なんば・梅田・大阪梅田・十三・桂・京都河原町の6駅から4駅を達成しよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "難波", nameEN = "Namba", nameJA = "なんば", extraAliases = listOf("難波")),
                    ExplorationStop(nameZH = "梅田", nameEN = "Umeda", nameJA = "梅田"),
                    ExplorationStop(nameZH = "大阪梅田", nameEN = "Osaka-umeda", nameJA = "大阪梅田"),
                    ExplorationStop(nameZH = "十三", nameEN = "Juso", nameJA = "十三"),
                    ExplorationStop(nameZH = "桂", nameEN = "Katsura", nameJA = "桂"),
                    ExplorationStop(nameZH = "京都河原町", nameEN = "Kyoto-kawaramachi", nameJA = "京都河原町"),
                ),
                target = 4,
            ),
        ),

        // Finland Rovaniemi
        ExplorationBountyMission(
            id = "fi-arctic-snowline",
            region = ExplorationBountyRegion.ROVANIEMI,
            symbolName = "snowflake",
            titleZH = "北極圈雪國鐵道巡禮",
            titleEN = "Arctic Circle Snowline Journey",
            titleJA = "北極圏・雪国の鉄道めぐり",
            descriptionZH = "奔馳在拉普蘭銀白針葉林與極光鐵道，於羅瓦涅米、穆羅拉、米西與凱米耶爾維四座極圈車站中達成任三站。",
            descriptionEN = "Cross Lapland's snowy forest tracks by serving or stamping 3 of 4 stations across Rovaniemi, Muurola, Misi, and Kemijärvi.",
            descriptionJA = "ラップランドの白銀の鉄路を走り、ロヴァニエミ・ムーロラ・ミシ・ケミヤルヴィの4駅から3駅を達成しよう。",
            requirement = ExplorationBountyRequirement.Stations(
                stops = listOf(
                    ExplorationStop(nameZH = "羅瓦涅米", nameEN = "Rovaniemi", nameJA = "ロヴァニエミ"),
                    ExplorationStop(nameZH = "穆羅拉", nameEN = "Muurola", nameJA = "ムーロラ"),
                    ExplorationStop(nameZH = "米西", nameEN = "Misi", nameJA = "ミシ"),
                    ExplorationStop(
                        nameZH = "凱米耶爾維",
                        nameEN = "Kemijärvi",
                        nameJA = "ケミヤルヴィ",
                        extraAliases = listOf("Kemijarvi"),
                    ),
                ),
                target = 3,
            ),
        ),

        // Universal (all maps including blank/custom)
        ExplorationBountyMission(
            id = "uni-branch-dispatch",
            region = ExplorationBountyRegion.UNIVERSAL,
            symbolName = "point.topleft.down.to.point.bottomright.curvepath",
            titleZH = "支線列車啟航",
            titleEN = "Scenic Branch Dispatch",
            titleJA = "ローカル支線の運行開始",
            descriptionZH = "在任意地圖營運至少 1 條停靠 3 座以上車站並配置列車的客運路線。",
            descriptionEN = "Operate at least 1 passenger line calling at 3 or more stops with trains assigned on any map.",
            descriptionJA = "どのマップでもOK。3駅以上に停車し列車を配置した旅客路線を1路線以上運行しよう。",
            requirement = ExplorationBountyRequirement.BranchLineStops(minStops = 3, targetLines = 1),
        ),
        ExplorationBountyMission(
            id = "uni-interchange-hub",
            region = ExplorationBountyRegion.UNIVERSAL,
            symbolName = "arrow.triangle.branch",
            titleZH = "多線轉乘樞紐",
            titleEN = "Multi-Line Interchange",
            titleJA = "複数路線が交わる乗換駅",
            descriptionZH = "讓任意一座車站同時由 2 條以上客運路線停靠，打造方便旅人轉乘的樞紐。",
            descriptionEN = "Connect at least 1 interchange station served by 2 or more passenger lines.",
            descriptionJA = "2路線以上の旅客路線が乗り入れる乗換駅を1駅以上つくろう。",
            requirement = ExplorationBountyRequirement.InterchangeHubs(minLines = 2, target = 1),
        ),
        ExplorationBountyMission(
            id = "uni-multi-line-network",
            region = ExplorationBountyRegion.UNIVERSAL,
            symbolName = "tram.fill.tunnel",
            titleZH = "三線齊發路網",
            titleEN = "Three-Line Rail Network",
            titleJA = "3路線ネットワーク構築",
            descriptionZH = "同時營運 3 條配置列車的客運路線，讓城市與郊區班次相互銜接。",
            descriptionEN = "Run 3 active passenger lines with trains assigned across your network.",
            descriptionJA = "列車を配置した旅客路線を同時に3路線運行しよう。",
            requirement = ExplorationBountyRequirement.ActivePassengerLines(target = 3),
        ),
        ExplorationBountyMission(
            id = "uni-network-stations",
            region = ExplorationBountyRegion.UNIVERSAL,
            symbolName = "mappin.and.ellipse",
            titleZH = "串聯沿線八站",
            titleEN = "Eight-Station Corridor",
            titleJA = "沿線8駅ネットワーク",
            descriptionZH = "在當前路網中以客運路線服務至少 8 座營運中的車站，展開跨區旅運。",
            descriptionEN = "Serve at least 8 active passenger stations across your current rail network.",
            descriptionJA = "現在の路線網で8駅以上の旅客駅に列車を停車させよう。",
            requirement = ExplorationBountyRequirement.ServedStations(target = 8),
        ),
        ExplorationBountyMission(
            id = "uni-passport-voyager",
            region = ExplorationBountyRegion.UNIVERSAL,
            symbolName = "seal.fill",
            titleZH = "紀念章巡禮旅人",
            titleEN = "Stamp Passport Voyager",
            titleJA = "駅スタンプ巡礼トラベラー",
            descriptionZH = "在各張實景地圖累積收集 8 枚車站紀念章，留下屬於你的鐵道足跡。",
            descriptionEN = "Collect 8 unique station stamps across real-world maps in your Station Stamp Passport.",
            descriptionJA = "実在の地図で駅スタンプを合計8枚集めて、旅の記録を残そう。",
            requirement = ExplorationBountyRequirement.CollectedStamps(target = 8),
        ),
    )

    /**
     * Region display priority for [world] and [stamps]:
     * - On a real-world map: active region first, then [ExplorationBountyRegion.UNIVERSAL], then others.
     * - On a blank/custom map (`world != null`, no real-world anchor): [ExplorationBountyRegion.UNIVERSAL] first, then real-world regions.
     * - Without an active world: inferred region from [stamps] + [ExplorationBountyRegion.UNIVERSAL] + remaining regions.
     */
    fun prioritizedRegions(
        world: ExplorationBountyWorldSnapshot?,
        stamps: List<ExplorationBountyStamp> = emptyList(),
    ): List<ExplorationBountyRegion> {
        val active = ExplorationBountyRegion.detect(world)
        if (active != null) {
            val others = ExplorationBountyRegion.realWorldRegions.filter { it != active }
            return listOf(active, ExplorationBountyRegion.UNIVERSAL) + others
        }
        if (world != null) {
            return listOf(ExplorationBountyRegion.UNIVERSAL) + ExplorationBountyRegion.realWorldRegions
        }
        val inferred = ExplorationBountyRegion.inferFromStamps(stamps)
        if (inferred != null) {
            val others = ExplorationBountyRegion.realWorldRegions.filter { it != inferred }
            return listOf(inferred, ExplorationBountyRegion.UNIVERSAL) + others
        }
        return ExplorationBountyRegion.realWorldRegions + ExplorationBountyRegion.UNIVERSAL
    }

    /** All catalog missions ordered by [prioritizedRegions]. */
    fun orderedMissions(
        world: ExplorationBountyWorldSnapshot?,
        stamps: List<ExplorationBountyStamp> = emptyList(),
    ): List<ExplorationBountyMission> {
        val regionOrder = prioritizedRegions(world, stamps)
        return regionOrder.flatMap { region -> catalog.filter { it.region == region } }
    }

    /** Evaluates every mission in prioritized region order from live [world] and [stamps]. */
    fun evaluate(
        world: ExplorationBountyWorldSnapshot?,
        stamps: List<ExplorationBountyStamp> = emptyList(),
    ): List<ExplorationBountyProgress> {
        val snapshot = Snapshot(world, stamps)
        return orderedMissions(world, stamps).map { evaluate(it, snapshot) }
    }

    /** Evaluates a single [mission] from live [world] and [stamps]. */
    fun evaluate(
        mission: ExplorationBountyMission,
        world: ExplorationBountyWorldSnapshot?,
        stamps: List<ExplorationBountyStamp> = emptyList(),
    ): ExplorationBountyProgress = evaluate(mission, Snapshot(world, stamps))

    /**
     * Splits evaluated progress into featured (current region + universal, or
     * universal-only on blank maps) and other-region missions for compact display.
     */
    fun partition(
        progress: List<ExplorationBountyProgress>,
        world: ExplorationBountyWorldSnapshot?,
        stamps: List<ExplorationBountyStamp> = emptyList(),
    ): ExplorationBountyPartition {
        val active = ExplorationBountyRegion.detect(world)
        val featuredRegions: Set<ExplorationBountyRegion> = when {
            active != null -> setOf(active, ExplorationBountyRegion.UNIVERSAL)
            world != null -> setOf(ExplorationBountyRegion.UNIVERSAL)
            else -> {
                val inferred = ExplorationBountyRegion.inferFromStamps(stamps)
                if (inferred != null) {
                    setOf(inferred, ExplorationBountyRegion.UNIVERSAL)
                } else {
                    setOf(ExplorationBountyRegion.TAIWAN, ExplorationBountyRegion.UNIVERSAL)
                }
            }
        }
        val featured = progress.filter { it.mission.region in featuredRegions }
        val other = progress.filter { it.mission.region !in featuredRegions }
        return ExplorationBountyPartition(featured = featured, otherRegions = other)
    }

    private fun evaluate(
        mission: ExplorationBountyMission,
        snapshot: Snapshot,
    ): ExplorationBountyProgress = when (val req = mission.requirement) {
        is ExplorationBountyRequirement.Stations -> {
            val matched = ArrayList<String>()
            val remaining = ArrayList<ExplorationStop>()
            for (stop in req.stops) {
                if (stop.matches(snapshot.visitedStationKeys)) {
                    matched.add(stop.key)
                } else {
                    remaining.add(stop)
                }
            }
            ExplorationBountyProgress(
                mission = mission,
                completedCount = matched.size,
                targetCount = req.target,
                matchedStopKeys = matched,
                remainingStops = remaining,
            )
        }

        is ExplorationBountyRequirement.BranchLineStops -> ExplorationBountyProgress(
            mission = mission,
            completedCount = snapshot.passengerLinesByStopCount.count { it >= req.minStops },
            targetCount = req.targetLines,
            matchedStopKeys = emptyList(),
            remainingStops = emptyList(),
        )

        is ExplorationBountyRequirement.ActivePassengerLines -> ExplorationBountyProgress(
            mission = mission,
            completedCount = snapshot.activePassengerLineCount,
            targetCount = req.target,
            matchedStopKeys = emptyList(),
            remainingStops = emptyList(),
        )

        is ExplorationBountyRequirement.InterchangeHubs -> ExplorationBountyProgress(
            mission = mission,
            completedCount = snapshot.lineCountPerStation.values.count { it >= req.minLines },
            targetCount = req.target,
            matchedStopKeys = emptyList(),
            remainingStops = emptyList(),
        )

        is ExplorationBountyRequirement.ServedStations -> ExplorationBountyProgress(
            mission = mission,
            completedCount = snapshot.servedPassengerStationCount,
            targetCount = req.target,
            matchedStopKeys = emptyList(),
            remainingStops = emptyList(),
        )

        is ExplorationBountyRequirement.CollectedStamps -> ExplorationBountyProgress(
            mission = mission,
            completedCount = snapshot.collectedStampCount,
            targetCount = req.target,
            matchedStopKeys = emptyList(),
            remainingStops = emptyList(),
        )
    }

    // Trilingual UI copy

    fun sectionTitle(language: AdvisorLanguage): String =
        language.pick("Exploration Missions", "巡線探索任務", "巡線探索ミッション")

    fun summary(completed: Int, total: Int, language: AdvisorLanguage): String =
        "${sectionTitle(language)} $completed/$total"

    fun otherRegionsToggle(expanded: Boolean, count: Int, language: AdvisorLanguage): String =
        if (expanded) {
            language.pick("Hide other regions", "收合其他區域任務", "他地域のミッションを閉じる")
        } else {
            language.pick("Show other regions ($count)", "查看其他區域任務（$count 項）", "他地域のミッションを表示（$count 件）")
        }

    fun completedLabel(language: AdvisorLanguage): String =
        language.pick("Done", "已完成", "達成")
}
