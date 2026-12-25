package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RollingStockFamily.METRO
import io.github.a91453.railwaygame.RollingStockFamily.RAILWAY
import io.github.a91453.railwaygame.RollingStockFamily.SPECIAL
import io.github.a91453.railwaygame.RollingStockOffer.ADDED
import io.github.a91453.railwaygame.RollingStockOffer.ERA_ONLY
import io.github.a91453.railwaygame.RollingStockOffer.REFERENCE_EXTRA
import io.github.a91453.railwaygame.RollingStockOffer.REFERENCE_MAIN

/*
 * Decision 2126: the Android copy of iOS's `RollingStockCatalog.swift`
 * (decisions 224, 374, 915, 955 and 1956): the train types as a showroom,
 * grouped by family, ordered and stepped through, with a whole train's
 * figures.
 *
 * The types' own figures ([RollingStockType]) are GameCore's
 * `TrainTypeCatalog` and their names iOS's `TrainType.names`, row for row.
 * What depends on the game being played (which types are offered, prices,
 * running costs, what the company can pay, a line's track) is asked of
 * [RollingStockWorld]: GameCore decides it, and no price is kept here.
 * `CatalogsAndRealLineDemoSpecTest` holds it all to the Swift.
 */

// MARK: - What the types are described by

/** A family of types: the showroom's tabs (iOS `TrainFamily`). */
internal enum class RollingStockFamily {
    METRO, RAILWAY, HIGH_SPEED, SPECIAL;

    fun title(language: AdvisorLanguage): String = when (this) {
        METRO -> language.pick("Metro", "捷運", "地下鉄")
        RAILWAY -> language.pick("Railway", "鐵路", "鉄道")
        HIGH_SPEED -> language.pick("High speed", "高鐵", "高速鉄道")
        SPECIAL -> language.pick("Special", "特殊", "特殊")
    }
}

/** Where a type is offered (iOS `TrainTypeOffer`); [ERA_ONLY] only by an era that names it. */
internal enum class RollingStockOffer { REFERENCE_MAIN, REFERENCE_EXTRA, ADDED, ERA_ONLY }

/** What a line's track is built as (iOS `TrackSystem`): ordinary rails or one of three guideways. */
internal enum class RollingStockTrackSystem { CONVENTIONAL, STRADDLE, MAGLEV, SUSPENDED }

/** A kind of track (iOS `TrackKind`): its system, and mountain track apart from other ordinary track. */
internal enum class RollingStockTrackKind(val system: RollingStockTrackSystem) {
    CONVENTIONAL(RollingStockTrackSystem.CONVENTIONAL),
    MOUNTAIN(RollingStockTrackSystem.CONVENTIONAL),
    STRADDLE(RollingStockTrackSystem.STRADDLE),
    MAGLEV(RollingStockTrackSystem.MAGLEV),
    SUSPENDED(RollingStockTrackSystem.SUSPENDED),
}

/** How far apart rails are (iOS `RailGauge`), narrowest first. */
internal enum class RollingStockRailGauge(val millimetres: Int) {
    FOREST(762), CAPE(1_067), STANDARD(1_435), BROAD(1_524)
}

/** How big a train clearances take (iOS `LoadingGauge`), the smaller first. */
internal enum class RollingStockLoadingGauge { CONVENTIONAL, SHINKANSEN }

/** The gauge of ordinary track (iOS `TrackGauge`): its rail gauges, never none, and its loading gauge. */
internal data class RollingStockTrackGauge(
    val rails: Set<RollingStockRailGauge>,
    val loading: RollingStockLoadingGauge = RollingStockLoadingGauge.CONVENTIONAL,
) {
    init {
        require(rails.isNotEmpty()) { "A track has at least one rail gauge." }
    }

    /** Its rail gauges in millimetres joined by `+`, then `s` for the Shinkansen's loading gauge: `1435s`. */
    val code: String
        get() = rails.sorted().joinToString("+") { it.millimetres.toString() } +
            if (loading == RollingStockLoadingGauge.SHINKANSEN) "s" else ""

    companion object {
        val CAPE = RollingStockTrackGauge(setOf(RollingStockRailGauge.CAPE))
        val STANDARD = RollingStockTrackGauge(setOf(RollingStockRailGauge.STANDARD))
        val SHINKANSEN = RollingStockTrackGauge(setOf(RollingStockRailGauge.STANDARD), RollingStockLoadingGauge.SHINKANSEN)
        val FOREST = RollingStockTrackGauge(setOf(RollingStockRailGauge.FOREST))
        val BROAD = RollingStockTrackGauge(setOf(RollingStockRailGauge.BROAD))

        /** The gauge of the real line [name] (`"thsr_sched"`, `"kintetsu:F"`); `null` for a system the game does not know. */
        fun ofRealLine(name: String): RollingStockTrackGauge? {
            val parts = name.split(":", limit = 2).filter { it.isNotEmpty() }
            val line = parts.getOrNull(1)
            return when (parts.firstOrNull()) {
                "tra", "tra_sched", "jrkyushu" -> CAPE
                "thsr", "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen", "hokurikushinkansen" -> SHINKANSEN
                "jrwest", "nankai", "jreast" -> CAPE
                "afr", "afr_sched" -> FOREST
                "trtc", "mrt", "tmrt", "krtc", "tymc", "ntdlrt", "ntalrt", "sanying", "hkmtr", "kumamotocity", "nagasakitram",
                "kagoshimatram", "osakametro", "hankyu", "hanshin", "keihan", "kyotosubway",
                -> STANDARD
                "kintetsu" -> if (line in setOf("F", "N", "O", "P")) CAPE else STANDARD
                "vr" -> BROAD
                "fksubway" -> if (line == "N") STANDARD else CAPE
                else -> null
            }
        }
    }
}

/** A real train's wheels and body (iOS `TrainGauge`). */
internal data class RollingStockTrainGauge(
    val rail: RollingStockRailGauge,
    val loading: RollingStockLoadingGauge = RollingStockLoadingGauge.CONVENTIONAL,
) {
    /** Whether one of [gauge]'s rail gauges is the train's and its clearances take a train this big. */
    fun runsOn(gauge: RollingStockTrackGauge): Boolean = rail in gauge.rails && loading <= gauge.loading

    companion object {
        val CAPE = RollingStockTrainGauge(RollingStockRailGauge.CAPE)
        val STANDARD = RollingStockTrainGauge(RollingStockRailGauge.STANDARD)
        val SHINKANSEN = RollingStockTrainGauge(RollingStockRailGauge.STANDARD, RollingStockLoadingGauge.SHINKANSEN)
        val FOREST = RollingStockTrainGauge(RollingStockRailGauge.FOREST)
    }
}

/**
 * How a train runs (iOS `TrainPerformance`): acceleration and braking in
 * thousandths of a km/h a second, top speed in km/h, the values tried when no
 * curve can be built with those, and how it coasts.
 */
internal data class RollingStockPerformance(
    val acceleration: Long,
    val braking: Long,
    val topSpeed: Long,
    val alternativeAcceleration: Long? = null,
    val alternativeBraking: Long? = null,
    val coast: Coast? = null,
) {
    /** [deceleration] in thousandths of a km/h a second, down to [speedRatio] thousandths of the cruise speed. */
    data class Coast(val deceleration: Long, val speedRatio: Long)

    companion object {
        /** A train with no performance of its own. */
        val STANDARD = RollingStockPerformance(1_500, 2_500, 110)
        val HIGH_SPEED = RollingStockPerformance(1_400, 1_500, 300, 2_000, 2_700, Coast(450, 450))
        val DIESEL_RAILCAR = RollingStockPerformance(1_500, 2_448, 110)
        val FOREST_RAILWAY = RollingStockPerformance(700, 1_100, 45)
        val TILTING_TAROKO = RollingStockPerformance(1_880, 3_600, 135)
        val TILTING_PUYUMA = RollingStockPerformance(1_840, 3_600, 135)
        val PUSH_PULL = RollingStockPerformance(1_600, 2_800, 130)
        val EMU3000 = RollingStockPerformance(2_520, 3_600, 135)
        val DIESEL_EXPRESS = RollingStockPerformance(500, 3_000, 110)
        val STEAM = RollingStockPerformance(400, 1_200, 40)
        val METRO_C381 = RollingStockPerformance(3_600, 3_600, 80)
        val KEIKYU_NEW1000 = RollingStockPerformance(3_500, 4_000, 120)
        val EMU800 = RollingStockPerformance(1_456, 4_320, 130)
        val EMU100 = RollingStockPerformance(670, 2_500, 120)
        val HAI_FENG = RollingStockPerformance(2_880, 2_840, 110)
        val E200_CHU_KUANG = RollingStockPerformance(1_256, 2_600, 110)
        val E500_CHU_KUANG = RollingStockPerformance(1_657, 2_600, 120)
        val R100_CHU_KUANG = RollingStockPerformance(583, 2_600, 100)
        val R200_CHU_KUANG = RollingStockPerformance(920, 2_600, 110)
        val MING_RI = RollingStockPerformance(2_481, 2_600, 110)
        val FORMOSA_STAR = RollingStockPerformance(2_182, 2_600, 110)
        val MIDSUMMER_FORMOSA = RollingStockPerformance(502, 2_600, 100)
    }
}

// MARK: - The types

/**
 * The built-in train types (iOS `TrainType`, GameCore's
 * `TrainTypeCatalog.builtIn`), in the menus' order. [code] is what saves
 * store: a row is never removed and a code never changes.
 */
internal enum class RollingStockType(
    private val english: String,
    private val chinese: String,
    private val japanese: String,
    val code: String,
    val family: RollingStockFamily,
    val offer: RollingStockOffer,
    /** Passengers a car is rated for. */
    val capacityPerCar: Long,
    /** Doors on a car's platform side. */
    val doorsPerCar: Long,
    /** How far apart its cars stand, centre to centre, in tenths of a metre. */
    val carDecimetres: Int,
    /** How it runs, when the type has its own way; otherwise [RollingStockPerformance.STANDARD]. */
    val performance: RollingStockPerformance? = null,
    val trackSystem: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
    /** The wheels and body of the real train it is; `null` for a type of no real model and the guideway trains. */
    val gauge: RollingStockTrainGauge? = null,
    /** Whether it may run on mountain track. */
    val climbsMountains: Boolean = false,
    /** What its riders pay, in thousandths of the fare. */
    val fareClass: Long = 1_000,
    /** How many it takes at most, in thousandths of what it is rated for. */
    val loadLimit: Long = 1_100,
    /** What it adds to a sight it calls near, in hundredths of a star. */
    val sightseeingStars: Int = 0,
) {
    A(
        "Large metro", "大型捷運", "大型地下鉄",
        "A", METRO, REFERENCE_MAIN, capacityPerCar = 310, doorsPerCar = 5, carDecimetres = 220,
    ),
    B(
        "Medium metro", "中型捷運", "中型地下鉄",
        "B", METRO, REFERENCE_MAIN, capacityPerCar = 260, doorsPerCar = 4, carDecimetres = 195,
    ),
    C(
        "Light metro", "輕型捷運", "小型地下鉄",
        "C", METRO, REFERENCE_MAIN, capacityPerCar = 200, doorsPerCar = 4, carDecimetres = 190,
    ),
    L(
        "Linear-motor metro", "線性馬達捷運", "リニア地下鉄",
        "L", METRO, REFERENCE_EXTRA, capacityPerCar = 243, doorsPerCar = 3, carDecimetres = 165,
    ),
    D(
        "Multi-door metro", "多門捷運", "多扉地下鉄",
        "D", METRO, REFERENCE_EXTRA, capacityPerCar = 230, doorsPerCar = 5, carDecimetres = 200,
    ),
    APM(
        "Automated shuttle", "自動接駁列車", "自動運転シャトル",
        "APM", METRO, REFERENCE_EXTRA, capacityPerCar = 138, doorsPerCar = 2, carDecimetres = 125,
    ),
    MAGLEV(
        "Maglev train", "磁浮列車", "リニアモーターカー",
        "MAGLEV", SPECIAL, REFERENCE_EXTRA, capacityPerCar = 240, doorsPerCar = 3, carDecimetres = 150,
        trackSystem = RollingStockTrackSystem.MAGLEV,
    ),
    SKY_RAIL(
        "Light monorail", "輕型單軌", "小型モノレール",
        "SKYRAIL", SPECIAL, REFERENCE_EXTRA, capacityPerCar = 140, doorsPerCar = 2, carDecimetres = 120,
        trackSystem = RollingStockTrackSystem.SUSPENDED,
    ),
    MONORAIL(
        "Monorail train", "單軌列車", "モノレール",
        "MONORAIL", SPECIAL, REFERENCE_EXTRA, capacityPerCar = 224, doorsPerCar = 2, carDecimetres = 150,
        trackSystem = RollingStockTrackSystem.STRADDLE,
    ),
    STEAM(
        "Steam train", "蒸汽列車", "蒸気列車",
        "STEAM", RAILWAY, ERA_ONLY, capacityPerCar = 50, doorsPerCar = 2, carDecimetres = 80,
        performance = RollingStockPerformance.STEAM, gauge = RollingStockTrainGauge.CAPE,
    ),
    HIGH_SPEED(
        "High-speed set", "高鐵列車", "高速鉄道車両",
        "HSR", RollingStockFamily.HIGH_SPEED, ADDED, capacityPerCar = 80, doorsPerCar = 2, carDecimetres = 250,
        performance = RollingStockPerformance.HIGH_SPEED, gauge = RollingStockTrainGauge.SHINKANSEN, loadLimit = 1_000,
    ),
    EMU3000(
        "New Tze-Chiang", "新自強號", "新自強号",
        "EMU3000", RAILWAY, ADDED, capacityPerCar = 45, doorsPerCar = 2, carDecimetres = 203,
        performance = RollingStockPerformance.EMU3000, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_550, loadLimit = 1_000,
    ),
    EMU100(
        "EMU100 Tze-Chiang", "EMU100 自強號", "EMU100 自強号",
        "EMU100", RAILWAY, ADDED, capacityPerCar = 45, doorsPerCar = 1, carDecimetres = 201,
        performance = RollingStockPerformance.EMU100, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_550,
    ),
    E200_CHU_KUANG(
        "Chu-Kuang, E200 locomotive", "莒光號（E200 電力機車）", "莒光号（E200電気機関車）",
        "E200CK", RAILWAY, ADDED, capacityPerCar = 50, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.E200_CHU_KUANG, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_200,
    ),
    E500_CHU_KUANG(
        "Chu-Kuang, E500 locomotive", "莒光號（E500 電力機車）", "莒光号（E500電気機関車）",
        "E500CK", RAILWAY, ADDED, capacityPerCar = 50, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.E500_CHU_KUANG, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_200,
    ),
    R100_CHU_KUANG(
        "Chu-Kuang, R100 diesel", "莒光號（R100 柴電機車）", "莒光号（R100ディーゼル機関車）",
        "R100CK", RAILWAY, ADDED, capacityPerCar = 50, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.R100_CHU_KUANG, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_200,
    ),
    R200_CHU_KUANG(
        "Chu-Kuang, R200 diesel", "莒光號（R200 柴電機車）", "莒光号（R200ディーゼル機関車）",
        "R200CK", RAILWAY, ADDED, capacityPerCar = 50, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.R200_CHU_KUANG, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_200,
    ),
    HAI_FENG(
        "Hai-Feng sightseeing train", "海風號", "海風号",
        "HAIFENG", RAILWAY, ADDED, capacityPerCar = 44, doorsPerCar = 3, carDecimetres = 203,
        performance = RollingStockPerformance.HAI_FENG, gauge = RollingStockTrainGauge.CAPE,
        fareClass = 1_800, loadLimit = 1_000, sightseeingStars = 50,
    ),
    BLUE_TRAIN(
        "Blue Train sightseeing train", "藍皮解憂號", "藍皮解憂号",
        "BLUE", RAILWAY, ADDED, capacityPerCar = 50, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.R100_CHU_KUANG, gauge = RollingStockTrainGauge.CAPE,
        fareClass = 1_800, loadLimit = 1_000, sightseeingStars = 50,
    ),
    SHAN_LAN(
        "Shan-Lan sightseeing train", "山嵐號", "山嵐号",
        "SHANLAN", RAILWAY, ADDED, capacityPerCar = 44, doorsPerCar = 3, carDecimetres = 203,
        performance = RollingStockPerformance.HAI_FENG, gauge = RollingStockTrainGauge.CAPE,
        fareClass = 1_800, loadLimit = 1_000, sightseeingStars = 50,
    ),
    MING_RI(
        "Ming-Ri sightseeing train", "鳴日號", "鳴日号",
        "MINGRI", RAILWAY, ADDED, capacityPerCar = 26, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.MING_RI, gauge = RollingStockTrainGauge.CAPE,
        fareClass = 2_500, loadLimit = 1_000, sightseeingStars = 100,
    ),
    FORMOSA_STAR(
        "Formosa Star sightseeing train", "環島之星", "環島之星",
        "STAR", RAILWAY, ADDED, capacityPerCar = 29, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.FORMOSA_STAR, gauge = RollingStockTrainGauge.CAPE,
        fareClass = 2_000, loadLimit = 1_000, sightseeingStars = 75,
    ),
    MIDSUMMER_FORMOSA(
        "Midsummer Formosa steam train", "仲夏寶島號", "仲夏宝島号",
        "SUMMER", RAILWAY, ADDED, capacityPerCar = 50, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.MIDSUMMER_FORMOSA, gauge = RollingStockTrainGauge.CAPE,
        fareClass = 2_000, loadLimit = 1_000, sightseeingStars = 125,
    ),
    ALISHAN(
        "Alishan Forest Railway mountain train", "阿里山林鐵登山列車", "阿里山森林鉄道の登山列車",
        "ALISHAN", RAILWAY, ADDED, capacityPerCar = 40, doorsPerCar = 2, carDecimetres = 130,
        performance = RollingStockPerformance.FOREST_RAILWAY, gauge = RollingStockTrainGauge.FOREST,
        climbsMountains = true, fareClass = 2_000, loadLimit = 1_000,
    ),
    TAROKO(
        "TEMU1000 Taroko", "TEMU1000 太魯閣號", "TEMU1000 太魯閣号",
        "TAROKO", RAILWAY, ADDED, capacityPerCar = 47, doorsPerCar = 1, carDecimetres = 210,
        performance = RollingStockPerformance.TILTING_TAROKO, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_550, loadLimit = 1_000,
    ),
    PUYUMA(
        "TEMU2000 Puyuma", "TEMU2000 普悠瑪號", "TEMU2000 普悠瑪号",
        "PUYUMA", RAILWAY, ADDED, capacityPerCar = 47, doorsPerCar = 1, carDecimetres = 207,
        performance = RollingStockPerformance.TILTING_PUYUMA, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_550, loadLimit = 1_000,
    ),
    EMU800(
        "EMU800 local", "EMU800 區間車", "EMU800 区間車",
        "EMU800", RAILWAY, ADDED, capacityPerCar = 150, doorsPerCar = 3, carDecimetres = 203,
        performance = RollingStockPerformance.EMU800, gauge = RollingStockTrainGauge.CAPE, loadLimit = 1_500,
    ),
    PUSH_PULL(
        "Push-pull Tze-Chiang", "推拉式自強號", "プッシュプル自強号",
        "PUSHPULL", RAILWAY, ADDED, capacityPerCar = 52, doorsPerCar = 2, carDecimetres = 203,
        performance = RollingStockPerformance.PUSH_PULL, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_550,
    ),
    DR3100(
        "DR3100 diesel Tze-Chiang", "DR3100 柴聯自強號", "DR3100 気動車自強号",
        "DR3100", RAILWAY, ADDED, capacityPerCar = 52, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.DIESEL_EXPRESS, gauge = RollingStockTrainGauge.CAPE, fareClass = 1_550,
    ),
    DR1000(
        "DR1000 railcar", "DR1000 柴油客車", "DR1000形気動車",
        "DR1000", RAILWAY, ADDED, capacityPerCar = 120, doorsPerCar = 2, carDecimetres = 200,
        performance = RollingStockPerformance.DIESEL_RAILCAR, gauge = RollingStockTrainGauge.CAPE, loadLimit = 1_500,
    ),
    C381(
        "Taipei Metro C381", "台北捷運 C381", "台北MRT C381",
        "C381", METRO, ADDED, capacityPerCar = 310, doorsPerCar = 4, carDecimetres = 220,
        performance = RollingStockPerformance.METRO_C381, gauge = RollingStockTrainGauge.STANDARD,
    ),
    KEIKYU_NEW1000(
        "Keikyu New 1000", "京急新1000形", "京急新1000形",
        "KEIKYU1000", RAILWAY, ADDED, capacityPerCar = 128, doorsPerCar = 3, carDecimetres = 180,
        performance = RollingStockPerformance.KEIKYU_NEW1000, gauge = RollingStockTrainGauge.STANDARD, loadLimit = 1_500,
    ),
    JR_EAST_COMMUTER(
        "JR East commuter train", "JR 東日本通勤電車", "JR東日本 通勤形電車",
        "JREAST20", RAILWAY, ERA_ONLY, capacityPerCar = 157, doorsPerCar = 4, carDecimetres = 200,
        gauge = RollingStockTrainGauge.CAPE, loadLimit = 1_500,
    ),
    ;

    fun title(language: AdvisorLanguage): String = language.pick(english, chinese, japanese)

    val isSightseeing: Boolean get() = sightseeingStars > 0

    /** The top speed it runs at, km/h. */
    val topSpeed: Long get() = (performance ?: RollingStockPerformance.STANDARD).topSpeed

    companion object {
        /** The type of [code], or `null`. */
        fun ofCode(code: String): RollingStockType? = entries.firstOrNull { it.code == code }

        /** The types no longer sold (decision 539); a train already of one keeps it. */
        val withdrawnFromSale: Set<RollingStockType> = setOf(R200_CHU_KUANG)

        /** What a world without an era offers: every type but the eras' own and those no longer sold. */
        val offeredWithoutEra: List<RollingStockType> = entries.filter { it.offer != ERA_ONLY && it !in withdrawnFromSale }
    }
}

// MARK: - What the catalog asks of the game

/** The kinds and gauges of track a line runs on (iOS `LineTrack`): neither for a line with no way through. */
internal data class RollingStockLineTrack(
    val kinds: Set<RollingStockTrackKind>,
    val gauges: Set<RollingStockTrackGauge>,
) {
    /**
     * Whether every kind of track carries a train of [type] (`null`, the
     * standard car) and its wheels fit every gauge. This lists choices;
     * GameCore still decides whether a train may go on the line.
     */
    fun carries(type: RollingStockType?): Boolean = kinds.all { runs(type, it) } && gauges.all { runs(type, it) }

    companion object {
        /** The rail gauges a train of no real model runs on. */
        val anyModelRails: Set<RollingStockRailGauge> =
            setOf(RollingStockRailGauge.CAPE, RollingStockRailGauge.STANDARD, RollingStockRailGauge.BROAD)

        fun runs(type: RollingStockType?, kind: RollingStockTrackKind): Boolean =
            (type?.trackSystem ?: RollingStockTrackSystem.CONVENTIONAL) == kind.system &&
                (kind != RollingStockTrackKind.MOUNTAIN || type?.climbsMountains == true)

        fun runs(type: RollingStockType?, gauge: RollingStockTrackGauge): Boolean =
            type?.gauge?.runsOn(gauge) ?: gauge.rails.any { it in anyModelRails }
    }
}

/** What the trains of a real line the company bought are drawn as (iOS `RealLineStock`). */
internal data class RollingStockLineStock(
    /** The 3D map's key of the set. */
    val key: String,
    /** The types the line's trains are; with none, the line has no stock of its own to show. */
    val types: Set<RollingStockType>,
    /** What the set is called; `null` for one without a name. */
    val name: ((AdvisorLanguage) -> String)? = null,
)

/** The game as the catalog reads it. Amounts are in cents, as GameCore's. */
internal interface RollingStockWorld {
    /** The types a train may be given, in the menus' order. */
    val offeredTypes: List<RollingStockType>

    /** The lesson that opens [type], while it is shut; `null` when it can be chosen. */
    fun lessonUnlocking(type: RollingStockType): Int?

    /** What a new train of [type] with [cars] cars costs now. */
    fun purchaseCost(type: RollingStockType, cars: Int): Long

    /** What each car added to a train of [type] costs. */
    fun carPrice(type: RollingStockType): Long

    /** The fixed running cost a day of a train of [type] with [cars] cars on a line. */
    fun dailyRunningCost(type: RollingStockType, cars: Int): Long

    fun canAfford(amount: Long): Boolean

    fun lineTrack(line: Long): RollingStockLineTrack

    /** The stock of [line] when it is a real line the company bought that has a set of its own; `null` otherwise. */
    fun lineStock(line: Long): RollingStockLineStock?
}

/** One type's figures at a world's prices (iOS `TrainTypeCard`), amounts in cents. */
internal data class RollingStockCard(
    val type: RollingStockType,
    val capacityPerCar: Long,
    val firstCarPrice: Long,
    val carPrice: Long,
    /** A one-car train's fixed running cost a day on a line. */
    val dailyCost: Long,
    /** km/h. */
    val topSpeed: Long,
) {
    companion object {
        fun of(type: RollingStockType, world: RollingStockWorld) = RollingStockCard(
            type, type.capacityPerCar, world.purchaseCost(type, 1), world.carPrice(type), world.dailyRunningCost(type, 1), type.topSpeed,
        )
    }
}

// MARK: - The catalog

/** The types a company can buy, as the showroom shows them. Made by [of]. */
internal data class RollingStockCatalog(
    val entries: List<Entry>,
    /** The line trains are chosen for, when they are: only the types its track carries are listed. */
    val line: Long?,
    /** Whether types were left out because [line]'s track does not carry them. */
    val leavesOutForTrack: Boolean,
    /** Whether the standard car runs on [line]'s track (always, with no line). */
    val carriesStandardCar: Boolean,
) {
    /** One type. */
    data class Entry(
        val type: RollingStockType,
        val family: RollingStockFamily,
        val card: RollingStockCard,
        val doorsPerCar: Long,
        /** The lesson that opens it, while it is shut; `null` when it can be chosen. */
        val opensInLesson: Int?,
        /** The line's own stock, when the catalog is for a real line the company bought and the type is its trains'. */
        val stock: RollingStockLineStock? = null,
    ) {
        /** Whether it can be chosen now. */
        val isOpen: Boolean get() = opensInLesson == null

        /** The key its picture is drawn by: the line's own stock's, or the type's code. */
        val portraitKey: String get() = stock?.key ?: type.code

        /** Its name: the type's, and the line's own stock after it when that has a name. */
        fun title(language: AdvisorLanguage): String {
            val name = type.title(language)
            val own = stock?.name?.invoke(language) ?: return name
            // The Japanese keeps the English brackets, as iOS shows it.
            return language.pick("$name ($own)", "$name（$own）", "$name ($own)")
        }
    }

    /** What is said over the list while types are left out for the line's track; `null` when none is. */
    fun trackNote(language: AdvisorLanguage): String? = if (!leavesOutForTrack) {
        null
    } else {
        language.pick(
            "Only the types this line's track carries are listed.",
            "只列這條線的軌道跑得了的車種。",
            "この路線の線路を走れる車種だけを表示しています。",
        )
    }

    /** What the list says when it shows no type: that none runs on the line's track, or that none can be paid for now. */
    fun emptyListText(language: AdvisorLanguage): String = if (entries.isEmpty() && leavesOutForTrack) {
        language.pick(
            "No train type runs on this line's track.", "沒有車種跑得了這條線的軌道。", "この路線の線路を走れる車種がありません。",
        )
    } else {
        language.pick("No train type the company can pay for now.", "目前沒有買得起的車種。", "今買える車種がありません。")
    }

    /** The first type that can be chosen, the showroom's first one shown. */
    val firstOpen: RollingStockType? get() = (entries.firstOrNull { it.isOpen } ?: entries.firstOrNull())?.type

    /** The families that have a type to show. */
    val families: List<RollingStockFamily>
        get() = RollingStockFamily.entries.filter { family -> entries.any { it.family == family } }

    fun entries(family: RollingStockFamily): List<Entry> = entries.filter { it.family == family }

    /** The type after [type] in its family, round to the first; `null` when it is the only one. */
    fun next(type: RollingStockType): RollingStockType? = step(entries(type.family), type, 1)

    /** The type before [type] in its family, round to the last. */
    fun previous(type: RollingStockType): RollingStockType? = step(entries(type.family), type, -1)

    /** How the full-screen catalog's list is ordered (decision 915). */
    enum class Order(val rawValue: String) {
        /** Family by family, in the menu's order. */
        FAMILY("family"),

        /** The whole train's price, cheapest first. */
        PRICE("price"),

        /** What a car carries, most first. */
        CAPACITY("capacity"),

        /** Top speed, fastest first. */
        SPEED("speed"),

        /** What the train costs an hour on a line, cheapest first. */
        HOURLY_COST("hourlyCost"),
        ;

        fun title(language: AdvisorLanguage): String = when (this) {
            FAMILY -> language.pick("Family", "類別", "系列")
            PRICE -> language.pick("Price", "價格", "価格")
            CAPACITY -> language.pick("Riders a car", "每節人數", "1両の定員")
            SPEED -> language.pick("Top speed", "最高速度", "最高速度")
            HOURLY_COST -> language.pick("Cost an hour", "每小時成本", "1時間の費用")
        }
    }

    /**
     * The types of [family] (every family when `null`) in [order] for trains
     * of [cars] cars, ties kept in the menu's order; with [affordableOnly],
     * only those whose whole train the company can pay for now.
     */
    fun listed(family: RollingStockFamily?, order: Order, cars: Int, affordableOnly: Boolean, world: RollingStockWorld): List<Entry> {
        val trains = entries.filter { family == null || it.family == family }.map { it to train(it.type, cars, world) }
        val kept = trains.filter { (_, train) -> !affordableOnly || world.canAfford(train.price) }
        // `sortedBy` is stable, so ties stay as they were.
        return kept.sortedBy { (entry, train) ->
            when (order) {
                Order.FAMILY -> 0L
                Order.PRICE -> train.price
                Order.CAPACITY -> -entry.card.capacityPerCar
                Order.SPEED -> -entry.card.topSpeed
                Order.HOURLY_COST -> train.hourly
            }
        }.map { it.first }
    }

    /** What a whole train carries, costs, costs a day and costs an hour on a line; amounts in cents. */
    data class TrainFigures(val riders: Long, val price: Long, val daily: Long, val hourly: Long)

    companion object {
        /** The fewest and the most cars a train has (iOS `Train.minimumCars`, `Train.maximumCars`). */
        const val MINIMUM_CARS = 1
        const val MAXIMUM_CARS = 16

        /** The types offered in [world], family by family in the menu's order; for [line], only those its track carries. */
        fun of(world: RollingStockWorld, line: Long? = null): RollingStockCatalog {
            val all = world.offeredTypes
            val track = line?.let(world::lineTrack)
            val offered = if (track == null) all else all.filter(track::carries)
            val stock = line?.let(world::lineStock)?.takeIf { it.types.isNotEmpty() }
            return RollingStockCatalog(
                entries = RollingStockFamily.entries.flatMap { family ->
                    offered.filter { it.family == family }.map { type ->
                        Entry(
                            type, family, RollingStockCard.of(type, world), type.doorsPerCar, world.lessonUnlocking(type),
                            stock?.takeIf { type in it.types },
                        )
                    }
                },
                line = line,
                leavesOutForTrack = offered.size < all.size,
                carriesStandardCar = track?.carries(null) ?: true,
            )
        }

        /**
         * The type [offset] places after [type] in [list], round to the other
         * end: the detail's arrows. `null` when it is not there or alone.
         */
        fun step(list: List<Entry>, type: RollingStockType, offset: Int): RollingStockType? {
            val index = list.indexOfFirst { it.type == type }
            if (index < 0 || list.size <= 1) return null
            return list[(index + offset + list.size) % list.size].type
        }

        /** A train of [type] with [cars] cars, brought within what a train may have. */
        fun train(type: RollingStockType, cars: Int, world: RollingStockWorld): TrainFigures {
            val count = cars.coerceIn(MINIMUM_CARS, MAXIMUM_CARS)
            val daily = world.dailyRunningCost(type, count)
            return TrainFigures(type.capacityPerCar * count, world.purchaseCost(type, count), daily, hourlyCost(daily))
        }

        /** A day's cost of [daily] cents over 24 hours, to the nearest dollar, half up (decision 301). */
        fun hourlyCost(daily: Long): Long = (maxOf(0, daily) + 1_200) / 2_400 * 100

        /**
         * How many of a type's figures stand side by side with the text
         * [textScale] times the standard size (decision 1956): four, then two,
         * then one at the largest accessibility sizes.
         */
        fun figureColumns(textScale: Double): Int = when {
            !textScale.isFinite() || textScale < 1.1 -> 4
            textScale < 2.2 -> 2
            else -> 1
        }

        /**
         * How many windows are drawn along a car [width] long and [height]
         * tall: as many as fit at 0.7 of its height each, 1 to 100. One for a
         * car with no size yet.
         */
        fun sideWindows(width: Double, height: Double): Int {
            if (!width.isFinite() || !height.isFinite() || width <= 0 || height <= 0) return 1
            val fits = width / (height * 0.7)
            if (!fits.isFinite()) return 1
            return maxOf(1, minOf(fits, 100.0).toInt())
        }
    }
}
