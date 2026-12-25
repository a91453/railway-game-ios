package io.github.a91453.railwaygame

/*
 * Decision 2110: the Android 1:1 port of iOS decision 1391
 * (`Sources/GamePresentation/KansaiWave3RollingStockSpec.swift`,
 * KANSAI-WAVE3-ROLLING-STOCK-AND-DEPOT-SPEC): the stock, gauge, power supply
 * and depot of each Kansai Wave 3 line (decision 1369's
 * `tools/kansai-map/kansai_wave3_spec.json`), with the lines they run through
 * onto, before any of them goes on sale.
 *
 * Pure Kotlin, zero GameCore coupling: holds offline snapshots of GameCore's
 * `RailGauge` / `TrackGauge.ofRealLine`, `Map3DRealTrains.japanFormation`, and
 * `RealLineDepotSite.sites(of:)` for Kansai lines, all locked directly against
 * the Swift sources in `KansaiWave3RollingStockSpecTest`. Change iOS first.
 */

/** How far apart a track's rails are, in millimetres (GameCore `RailGauge`, decision 970). */
internal enum class KansaiRailGauge(val millimetres: Int) {
    /** The Alishan Forest Railway's 762 mm. */
    FOREST(762),

    /** The Taiwan Railway's and Japan's conventional lines' 1,067 mm. */
    CAPE(1_067),

    /** Standard gauge, 1,435 mm. */
    STANDARD(1_435),

    /** Finland's 1,524 mm. */
    BROAD(1_524),
    ;

    val rawValue: Int get() = millimetres
}

/** How big a train a track's clearances take (GameCore `LoadingGauge`). */
internal enum class KansaiLoadingGauge(val rawValue: String) {
    CONVENTIONAL("conventional"),
    SHINKANSEN("shinkansen"),
}

/**
 * Snapshot of GameCore's `TrackGauge` (`Sources/GameCore/Railway/TrackGauge.swift`,
 * decision 970) for offline real-line gauge validation.
 */
internal data class KansaiTrackGauge(
    val rails: Set<KansaiRailGauge>,
    val loading: KansaiLoadingGauge = KansaiLoadingGauge.CONVENTIONAL,
) {
    companion object {
        val CAPE = KansaiTrackGauge(setOf(KansaiRailGauge.CAPE))
        val STANDARD = KansaiTrackGauge(setOf(KansaiRailGauge.STANDARD))
        val SHINKANSEN = KansaiTrackGauge(setOf(KansaiRailGauge.STANDARD), KansaiLoadingGauge.SHINKANSEN)
        val FOREST = KansaiTrackGauge(setOf(KansaiRailGauge.FOREST))
        val BROAD = KansaiTrackGauge(setOf(KansaiRailGauge.BROAD))

        /**
         * The gauge a bought real line is laid at (`TrackGauge.ofRealLine(_:)`),
         * `null` for a system the game does not know.
         */
        fun ofRealLine(name: String): KansaiTrackGauge? {
            if (name.isEmpty()) return null
            val parts = name.split(":", limit = 2)
            return when (parts[0]) {
                "tra", "tra_sched", "jrkyushu" -> CAPE
                "thsr", "thsr_sched", "kyushushinkansen", "sanyoshinkansen",
                "tokaidoshinkansen", "hokurikushinkansen",
                -> SHINKANSEN
                "jrwest", "nankai", "jreast" -> CAPE
                "afr", "afr_sched" -> FOREST
                "trtc", "mrt", "tmrt", "krtc", "tymc", "ntdlrt", "ntalrt", "sanying",
                "hkmtr", "kumamotocity", "nagasakitram", "kagoshimatram",
                "osakametro", "hankyu", "hanshin", "keihan", "kyotosubway",
                -> STANDARD
                "kintetsu" -> if (parts.size > 1 && parts[1] in setOf("F", "N", "O", "P")) CAPE else STANDARD
                "vr" -> BROAD
                "fksubway" -> if (parts.size > 1 && parts[1] == "N") STANDARD else CAPE
                else -> null
            }
        }
    }
}

/** Snapshot of `Map3DRealTrains.Formation` for Kansai lines (`Map3DRealTrainsJapan.swift`). */
internal data class KansaiRealTrainFormation(
    val key: String,
    val cars: Int,
    val alternate: String? = null,
    val runs: Map<Int, String> = emptyMap(),
)

/**
 * Snapshot of `Map3DRealTrains.japanFormation(system:id:name:)` for Kansai
 * lines, verified against `Sources/GamePresentation/Map3DRealTrainsJapan.swift`
 * in `KansaiWave3RollingStockSpecTest`.
 */
internal object KansaiJapanFormationCatalog {
    private fun strideRuns(from: Int, toExclusive: Int, step: Int, key: String): Map<Int, String> {
        val map = LinkedHashMap<Int, String>()
        var run = from
        while (run < toExclusive) {
            map[run] = key
            run += step
        }
        return map
    }

    fun japanFormation(system: String, id: String, name: String): KansaiRealTrainFormation? {
        @Suppress("UNUSED_VARIABLE")
        val ignoredName = name
        return when (system) {
            "jrwest" -> when (id) {
                "A", "R", "S" -> KansaiRealTrainFormation(key = "jrWest223", cars = 8, alternate = "jrWest225")
                "O" -> KansaiRealTrainFormation(key = "jrWest323", cars = 8)
                "HRK" -> KansaiRealTrainFormation(key = "jrWest281", cars = 6, alternate = "jrWest271")
                "G", "H", "HZ" -> KansaiRealTrainFormation(key = "jrWest321", cars = 7, alternate = "jrWest207")
                else -> null
            }
            "hanshin" -> when (id) {
                "HS" -> KansaiRealTrainFormation(
                    key = "hanshin1000",
                    cars = 6,
                    alternate = "hanshin5700",
                    runs = strideRuns(2, 300, 4, "hanshin8000"),
                )
                "HSN" -> KansaiRealTrainFormation(
                    key = "hanshin1000",
                    cars = 6,
                    alternate = "kintetsu5820",
                    runs = strideRuns(2, 300, 4, "kintetsu9020"),
                )
                else -> null
            }
            "kintetsu" -> when (id) {
                "A" -> KansaiRealTrainFormation(
                    key = "kintetsu5820",
                    cars = 6,
                    alternate = "kintetsu9020",
                    runs = strideRuns(2, 300, 4, "kintetsu8A"),
                )
                else -> null
            }
            "keihan" -> when (id) {
                "KH" -> KansaiRealTrainFormation(
                    key = "keihan8000",
                    cars = 8,
                    alternate = "keihan13000",
                    runs = strideRuns(2, 500, 4, "keihan3000"),
                )
                "KHN" -> KansaiRealTrainFormation(key = "keihan3000", cars = 8, alternate = "keihan13000")
                else -> null
            }
            "nankai" -> when (id) {
                "NK" -> KansaiRealTrainFormation(key = "nankai8300", cars = 4, alternate = "nankai12000")
                "NKA" -> KansaiRealTrainFormation(key = "nankai50000", cars = 6)
                else -> null
            }
            "hankyu" -> when (id) {
                "HK" -> KansaiRealTrainFormation(key = "hankyu2300", cars = 8, alternate = "hankyu1300")
                "HKKB" -> KansaiRealTrainFormation(key = "hankyu1000", cars = 8, alternate = "hankyu8000")
                "HKTB" -> KansaiRealTrainFormation(key = "hankyu1000", cars = 8, alternate = "hankyu9000")
                else -> null
            }
            "osakametro" -> when (id) {
                "M" -> KansaiRealTrainFormation(key = "osakaMetro30000", cars = 10, alternate = "kitaOsaka9000")
                "C" -> KansaiRealTrainFormation(
                    key = "osakaMetro400",
                    cars = 6,
                    alternate = "osakaMetro20",
                    runs = strideRuns(2, 300, 4, "osakaMetro30000A"),
                )
                "K" -> KansaiRealTrainFormation(key = "osakaMetro66", cars = 8, alternate = "hankyu1300")
                "T" -> KansaiRealTrainFormation(key = "osakaMetro22", cars = 6)
                "Y" -> KansaiRealTrainFormation(key = "osakaMetro23", cars = 6)
                "S" -> KansaiRealTrainFormation(key = "osakaMetro25", cars = 4)
                else -> null
            }
            "kyotosubway" -> if (id == "K") KansaiRealTrainFormation(key = "kyotoSubway20", cars = 6) else null
            "kitaosaka" -> if (id == "NB") {
                KansaiRealTrainFormation(
                    key = "kitaOsaka9000",
                    cars = 10,
                    alternate = "osakaMetro30000",
                    runs = strideRuns(2, 300, 4, "kitaOsaka8000"),
                )
            } else {
                null
            }
            else -> null
        }
    }
}

/**
 * Snapshot of measured Kansai depot sites from `RealLineDepotSite.all`
 * (`Sources/GamePresentation/RealLineDepot.swift`), verified against Swift in
 * `KansaiWave3RollingStockSpecTest`.
 */
internal object KansaiMeasuredDepotSites {
    val BY_LINE: Map<String, List<String>> = linkedMapOf(
        "jrwest:O" to listOf("Morinomiya Depot"),
        "tokaidoshinkansen:TK" to listOf("Torikai Depot"),
        "sanyoshinkansen:SYK" to listOf("Shin-Osaka Sidings"),
        "jrwest:R" to listOf("Hineno Depot"),
        "hanshin:HS" to listOf("Amagasaki Depot", "Ishiyagawa Depot"),
        "kintetsu:A" to listOf("Saidaiji Depot"),
    )

    fun sites(ofLine: String): List<String> = BY_LINE[ofLine].orEmpty()
}

// Contract types (ported 1:1 from KansaiWave3RollingStockSpec.swift)

/** How a Kansai line takes its power. */
internal enum class KansaiPowerSupply(val rawValue: String) {
    /**
     * 750 V DC from a third rail: the Osaka Metro (all but the Sakaisuji Line)
     * and the Kita-Osaka Kyuko, which runs the Midosuji Line's trains.
     */
    DC750_THIRD_RAIL("dc750ThirdRail"),

    /**
     * 1,500 V DC from overhead wire: Hankyu, Hanshin, Kintetsu's Nara Line,
     * JR West's conventional lines and the Osaka Metro Sakaisuji Line, built
     * for Hankyu's trains.
     */
    DC1500_OVERHEAD("dc1500Overhead"),
}

/**
 * What a train needs of the track, and what a line gives it: the rails' gauge
 * ([KansaiRailGauge]) and the power supply.
 */
internal data class KansaiTraction(
    val gauge: KansaiRailGauge,
    val power: KansaiPowerSupply,
) {
    companion object {
        /** 1,435 mm, 750 V third rail: the Osaka Metro's and the Kita-Osaka Kyuko's. */
        val METRO_THIRD_RAIL = KansaiTraction(KansaiRailGauge.STANDARD, KansaiPowerSupply.DC750_THIRD_RAIL)

        /** 1,435 mm, 1,500 V overhead: Hankyu, Hanshin, Kintetsu, the Sakaisuji Line. */
        val STANDARD_OVERHEAD = KansaiTraction(KansaiRailGauge.STANDARD, KansaiPowerSupply.DC1500_OVERHEAD)

        /** 1,067 mm, 1,500 V overhead: JR West's conventional lines (and Nankai). */
        val CAPE_OVERHEAD = KansaiTraction(KansaiRailGauge.CAPE, KansaiPowerSupply.DC1500_OVERHEAD)
    }
}

/** Where a line stands against decision 1369's contract. */
internal enum class KansaiWave3Scope(val rawValue: String) {
    WAVE3A("3A"),
    WAVE3B("3B"),
    WAVE3C("3C"),

    /** The contract's two comparison lines (`"wave": "base"`), on sale already. */
    SPEC_BASE("base"),

    /**
     * On the Kansai map already (`tools/kansai-map/kansai_lines.json`), a
     * through-running partner of a Wave 3 line, not in the contract.
     */
    GAME_EXISTING("game"),

    /**
     * In neither file yet: a line the work order names, kept here so the
     * through-running it needs is checked before it is added.
     */
    OUTSIDE_SPEC("outside"),
}

/** One type of train a line runs. */
internal data class KansaiWave3Stock(
    /** The series as players and fans know it (`大阪地鐵 400 系`). */
    val name: String,
    val traction: KansaiTraction,
    /**
     * The game's 3D set drawing exactly this series (`Map3DTrainSet`'s key,
     * e.g. `osakaMetro30000`); `null` for a series still to be modelled.
     */
    val modelKey: String?,
) {
    val isPending: Boolean get() = modelKey == null
}

/**
 * A line's depot: one the game lays already (`RealLineDepotSite`, measured
 * from OpenStreetMap), or one nobody has measured yet. A pending one carries no
 * coordinates at all, only the real depot's name where it is known, so none can
 * be laid from a guess.
 */
internal sealed interface KansaiWave3Depot {
    /** `RealLineDepotSite.english` of the line's site. */
    data class Measured(val english: String) : KansaiWave3Depot

    /**
     * Still to be surveyed; the real depot's name, `null` where it is not yet
     * established which one stables the line's trains.
     */
    data class SurveyPending(val candidate: String?) : KansaiWave3Depot
}

/** A Kansai line's stock and depot. */
internal data class KansaiWave3StockLine(
    /** `system:lineID`, as `LineAcquisition.realLine` (`osakametro:T`). */
    val id: String,
    val chinese: String,
    val scope: KansaiWave3Scope,
    val traction: KansaiTraction,
    /** Cars of the line's standard formation. */
    val cars: Int,
    val fleet: List<KansaiWave3Stock>,
    /**
     * The existing set drawn for the line until its own series is modelled, of
     * the same gauge and supply; `null` when the fleet already has a model.
     */
    val standInKey: String?,
    val depot: KansaiWave3Depot,
) {
    val system: String get() = id.substringBefore(':', missingDelimiterValue = id)
    val network: String get() = id.substringAfter(':', missingDelimiterValue = "")
}

/** Two lines whose trains run through from one onto the other. */
internal data class KansaiWave3ThroughPair(
    val from: String,
    val to: String,
    /** The station where the two meet. */
    val at: String,
    /**
     * The contract's `shared` key holding both lines at [at]; `null` where the
     * contract does not cover both lines.
     */
    val sharedKey: String?,
    /**
     * Track between the two lines that belongs to neither (Hankyu's Senri Line
     * between the Sakaisuji Line and the Kyoto Main Line).
     */
    val via: String?,
)

internal object KansaiWave3RollingStockSpec {
    /**
     * The gauge and supply of every existing set a Kansai line may draw.
     * The Kyoto Municipal Subway's 20 series is here though no line below runs
     * it: it shares its name with the Osaka Metro Chuo Line's 20 series (third
     * rail), and is overhead-wired.
     */
    val modelTraction: Map<String, KansaiTraction> = linkedMapOf(
        "osakaMetro30000" to KansaiTraction.METRO_THIRD_RAIL,
        "osakaMetro400" to KansaiTraction.METRO_THIRD_RAIL,
        "osakaMetro30000A" to KansaiTraction.METRO_THIRD_RAIL,
        "osakaMetro20" to KansaiTraction.METRO_THIRD_RAIL,
        "kitaOsaka9000" to KansaiTraction.METRO_THIRD_RAIL,
        "kitaOsaka8000" to KansaiTraction.METRO_THIRD_RAIL,
        "osakaMetro22" to KansaiTraction.METRO_THIRD_RAIL,
        "osakaMetro23" to KansaiTraction.METRO_THIRD_RAIL,
        "osakaMetro25" to KansaiTraction.METRO_THIRD_RAIL,
        "osakaMetro66" to KansaiTraction.STANDARD_OVERHEAD,
        "hankyu2300" to KansaiTraction.STANDARD_OVERHEAD,
        "hankyu1000" to KansaiTraction.STANDARD_OVERHEAD,
        "hankyu8000" to KansaiTraction.STANDARD_OVERHEAD,
        "hankyu9000" to KansaiTraction.STANDARD_OVERHEAD,
        "hankyu1300" to KansaiTraction.STANDARD_OVERHEAD,
        "hanshin1000" to KansaiTraction.STANDARD_OVERHEAD,
        "hanshin5700" to KansaiTraction.STANDARD_OVERHEAD,
        "hanshin8000" to KansaiTraction.STANDARD_OVERHEAD,
        "kintetsu80000" to KansaiTraction.STANDARD_OVERHEAD,
        "kintetsu5820" to KansaiTraction.STANDARD_OVERHEAD,
        "kintetsu8A" to KansaiTraction.STANDARD_OVERHEAD,
        "kintetsu9020" to KansaiTraction.STANDARD_OVERHEAD,
        "keihan8000" to KansaiTraction.STANDARD_OVERHEAD,
        "keihan3000" to KansaiTraction.STANDARD_OVERHEAD,
        "keihan13000" to KansaiTraction.STANDARD_OVERHEAD,
        "kyotoSubway20" to KansaiTraction.STANDARD_OVERHEAD,
        "jrWest207" to KansaiTraction.CAPE_OVERHEAD,
        "jrWest223" to KansaiTraction.CAPE_OVERHEAD,
        "jrWest225" to KansaiTraction.CAPE_OVERHEAD,
        "jrWest321" to KansaiTraction.CAPE_OVERHEAD,
        "jrWest323" to KansaiTraction.CAPE_OVERHEAD,
        "jrWest271" to KansaiTraction.CAPE_OVERHEAD,
        "jrWest281" to KansaiTraction.CAPE_OVERHEAD,
        "nankai50000" to KansaiTraction.CAPE_OVERHEAD,
        "nankai12000" to KansaiTraction.CAPE_OVERHEAD,
    )

    private fun stock(name: String, traction: KansaiTraction, key: String? = null) =
        KansaiWave3Stock(name = name, traction = traction, modelKey = key)

    // The series, by the traction they need.
    private val metro30000 = stock("大阪地鐵 30000 系", KansaiTraction.METRO_THIRD_RAIL, "osakaMetro30000")
    private val kitakyu9000 = stock("北大阪急行 9000 形", KansaiTraction.METRO_THIRD_RAIL, "kitaOsaka9000")
    private val kitakyu8000 = stock("北大阪急行 8000 形", KansaiTraction.METRO_THIRD_RAIL, "kitaOsaka8000")
    private val hankyu2300 = stock("阪急 2300 系", KansaiTraction.STANDARD_OVERHEAD, "hankyu2300")
    private val hankyu1300 = stock("阪急 1300 系", KansaiTraction.STANDARD_OVERHEAD, "hankyu1300")
    private val hankyu1000 = stock("阪急 1000 系", KansaiTraction.STANDARD_OVERHEAD, "hankyu1000")
    private val hanshin1000 = stock("阪神 1000 系", KansaiTraction.STANDARD_OVERHEAD, "hanshin1000")
    private val kintetsu5820 = stock("近鐵 5820 系", KansaiTraction.STANDARD_OVERHEAD, "kintetsu5820")
    private val kintetsu9020 = stock("近鐵 9020 系", KansaiTraction.STANDARD_OVERHEAD, "kintetsu9020")
    private val jr207 = stock("JR 207 系", KansaiTraction.CAPE_OVERHEAD, "jrWest207")
    private val jr321 = stock("JR 321 系", KansaiTraction.CAPE_OVERHEAD, "jrWest321")

    /** Every line, the contract's Wave 3 first, in its order. */
    val lines: List<KansaiWave3StockLine> = listOf(
        // Wave 3A.
        KansaiWave3StockLine(
            id = "kitaosaka:NB",
            chinese = "北大阪急行",
            scope = KansaiWave3Scope.WAVE3A,
            traction = KansaiTraction.METRO_THIRD_RAIL,
            cars = 10,
            fleet = listOf(kitakyu9000, kitakyu8000, metro30000),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "桃山台車庫"),
        ),
        KansaiWave3StockLine(
            id = "hankyu:HKKB",
            chinese = "阪急神戶線",
            scope = KansaiWave3Scope.WAVE3A,
            traction = KansaiTraction.STANDARD_OVERHEAD,
            cars = 8,
            fleet = listOf(hankyu1000, stock("阪急 8000 系", KansaiTraction.STANDARD_OVERHEAD, "hankyu8000")),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "西宮車庫"),
        ),
        KansaiWave3StockLine(
            id = "hankyu:HKTB",
            chinese = "阪急寶塚線",
            scope = KansaiWave3Scope.WAVE3A,
            traction = KansaiTraction.STANDARD_OVERHEAD,
            cars = 8,
            fleet = listOf(hankyu1000, stock("阪急 9000 系", KansaiTraction.STANDARD_OVERHEAD, "hankyu9000")),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "平井車庫"),
        ),
        KansaiWave3StockLine(
            id = "osakametro:T",
            chinese = "谷町線",
            scope = KansaiWave3Scope.WAVE3A,
            traction = KansaiTraction.METRO_THIRD_RAIL,
            cars = 6,
            fleet = listOf(stock("大阪地鐵 22 系", KansaiTraction.METRO_THIRD_RAIL, "osakaMetro22"), metro30000),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "八尾車庫"),
        ),
        // Wave 3B.
        KansaiWave3StockLine(
            id = "osakametro:C",
            chinese = "中央線",
            scope = KansaiWave3Scope.WAVE3B,
            traction = KansaiTraction.METRO_THIRD_RAIL,
            cars = 6,
            fleet = listOf(
                stock("大阪地鐵 400 系", KansaiTraction.METRO_THIRD_RAIL, "osakaMetro400"),
                stock("大阪地鐵 30000A 系", KansaiTraction.METRO_THIRD_RAIL, "osakaMetro30000A"),
                stock("大阪地鐵 20 系", KansaiTraction.METRO_THIRD_RAIL, "osakaMetro20"),
            ),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "森之宮檢車場"),
        ),
        KansaiWave3StockLine(
            id = "jrwest:H",
            chinese = "JR 學研都市線",
            scope = KansaiWave3Scope.WAVE3B,
            traction = KansaiTraction.CAPE_OVERHEAD,
            cars = 7,
            fleet = listOf(jr321, jr207),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = null),
        ),
        KansaiWave3StockLine(
            id = "jrwest:HZ",
            chinese = "JR 東西線",
            scope = KansaiWave3Scope.WAVE3B,
            traction = KansaiTraction.CAPE_OVERHEAD,
            cars = 7,
            fleet = listOf(jr321, jr207),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = null),
        ),
        KansaiWave3StockLine(
            id = "jrwest:G",
            chinese = "JR 寶塚線",
            scope = KansaiWave3Scope.WAVE3B,
            traction = KansaiTraction.CAPE_OVERHEAD,
            cars = 7,
            fleet = listOf(
                jr321,
                jr207,
                stock("JR 223 系", KansaiTraction.CAPE_OVERHEAD, "jrWest223"),
                stock("JR 225 系", KansaiTraction.CAPE_OVERHEAD, "jrWest225"),
            ),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = null),
        ),
        // Wave 3C.
        KansaiWave3StockLine(
            id = "osakametro:Y",
            chinese = "四橋線",
            scope = KansaiWave3Scope.WAVE3C,
            traction = KansaiTraction.METRO_THIRD_RAIL,
            cars = 6,
            fleet = listOf(stock("大阪地鐵 23 系", KansaiTraction.METRO_THIRD_RAIL, "osakaMetro23")),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "綠木檢車場"),
        ),
        // The contract's comparison lines.
        KansaiWave3StockLine(
            id = "hankyu:HK",
            chinese = "阪急京都線",
            scope = KansaiWave3Scope.SPEC_BASE,
            traction = KansaiTraction.STANDARD_OVERHEAD,
            cars = 8,
            fleet = listOf(hankyu2300, hankyu1300),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "正雀車庫"),
        ),
        KansaiWave3StockLine(
            id = "osakametro:M",
            chinese = "御堂筋線",
            scope = KansaiWave3Scope.SPEC_BASE,
            traction = KansaiTraction.METRO_THIRD_RAIL,
            cars = 10,
            fleet = listOf(metro30000, kitakyu9000),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "中百舌鳥檢車場"),
        ),
        // Through-running partners on the map already.
        KansaiWave3StockLine(
            id = "hanshin:HS",
            chinese = "阪神本線",
            scope = KansaiWave3Scope.GAME_EXISTING,
            traction = KansaiTraction.STANDARD_OVERHEAD,
            cars = 6,
            fleet = listOf(
                hanshin1000,
                stock("阪神 8000 系", KansaiTraction.STANDARD_OVERHEAD, "hanshin8000"),
                stock("阪神 5700 系", KansaiTraction.STANDARD_OVERHEAD, "hanshin5700"),
            ),
            standInKey = null,
            depot = KansaiWave3Depot.Measured(english = "Amagasaki Depot"),
        ),
        KansaiWave3StockLine(
            id = "hanshin:HSN",
            chinese = "阪神難波線",
            scope = KansaiWave3Scope.GAME_EXISTING,
            traction = KansaiTraction.STANDARD_OVERHEAD,
            cars = 6,
            fleet = listOf(hanshin1000, kintetsu5820, kintetsu9020),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "尼崎車庫（阪神本線）"),
        ),
        KansaiWave3StockLine(
            id = "kintetsu:A",
            chinese = "近鐵難波・奈良線",
            scope = KansaiWave3Scope.GAME_EXISTING,
            traction = KansaiTraction.STANDARD_OVERHEAD,
            cars = 6,
            fleet = listOf(
                hanshin1000,
                stock("近鐵 8A 系", KansaiTraction.STANDARD_OVERHEAD, "kintetsu8A"),
                kintetsu5820,
                kintetsu9020,
            ),
            standInKey = null,
            depot = KansaiWave3Depot.Measured(english = "Saidaiji Depot"),
        ),
        // Named by the work order, in neither file yet.
        KansaiWave3StockLine(
            id = "osakametro:K",
            chinese = "堺筋線",
            scope = KansaiWave3Scope.OUTSIDE_SPEC,
            traction = KansaiTraction.STANDARD_OVERHEAD,
            cars = 8,
            fleet = listOf(stock("大阪地鐵 66 系", KansaiTraction.STANDARD_OVERHEAD, "osakaMetro66"), hankyu1300),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = "東吉田檢車場"),
        ),
        KansaiWave3StockLine(
            id = "osakametro:S",
            chinese = "千日前線",
            scope = KansaiWave3Scope.OUTSIDE_SPEC,
            traction = KansaiTraction.METRO_THIRD_RAIL,
            cars = 4,
            fleet = listOf(stock("大阪地鐵 25 系", KansaiTraction.METRO_THIRD_RAIL, "osakaMetro25")),
            standInKey = null,
            depot = KansaiWave3Depot.SurveyPending(candidate = null),
        ),
    )

    /** The lines whose trains run through onto one another. */
    val throughPairs: List<KansaiWave3ThroughPair> = listOf(
        KansaiWave3ThroughPair(
            from = "kitaosaka:NB",
            to = "osakametro:M",
            at = "江坂",
            sharedKey = "osakametro|江坂",
            via = null,
        ),
        KansaiWave3ThroughPair(
            from = "osakametro:K",
            to = "hankyu:HK",
            at = "天神橋筋六丁目",
            sharedKey = null,
            via = "阪急千里線 天神橋筋六丁目–淡路",
        ),
        KansaiWave3ThroughPair(
            from = "kintetsu:A",
            to = "hanshin:HSN",
            at = "大阪難波",
            sharedKey = null,
            via = null,
        ),
        KansaiWave3ThroughPair(
            from = "hanshin:HSN",
            to = "hanshin:HS",
            at = "尼崎",
            sharedKey = null,
            via = null,
        ),
        KansaiWave3ThroughPair(
            from = "jrwest:HZ",
            to = "jrwest:H",
            at = "京橋",
            sharedKey = "jrwest|京橋",
            via = null,
        ),
        KansaiWave3ThroughPair(
            from = "jrwest:HZ",
            to = "jrwest:G",
            at = "尼崎",
            sharedKey = "jrwest|尼崎",
            via = null,
        ),
    )

    fun line(id: String): KansaiWave3StockLine? = lines.firstOrNull { it.id == id }

    /** The series still to be modelled, each once, in the lines' order. */
    val pendingModels: List<String>
        get() {
            val seen = HashSet<String>()
            return lines.flatMap { it.fleet }.filter { it.isPending }.map { it.name }.filter { seen.add(it) }
        }

    /** The existing sets the lines draw, their own or a stand-in. */
    val reusedModelKeys: Set<String>
        get() = lines.flatMap { line ->
            line.fleet.mapNotNull { it.modelKey } + listOfNotNull(line.standInKey)
        }.toSet()

    /**
     * The sets `Map3DRealTrains.japanFormation(system:id:name:)` draws [line]
     * as today: its main set, its odd-numbered trains' and those of single
     * runs, each once; empty for a line it has none for.
     */
    fun drawnModelKeys(of: KansaiWave3StockLine): List<String> {
        val drawn = KansaiJapanFormationCatalog.japanFormation(of.system, of.network, of.network)
        if (drawn == null || drawn.key.isEmpty()) return emptyList()
        val runs = drawn.runs.keys.sorted().mapNotNull { drawn.runs[it] }
        val seen = HashSet<String>()
        return (listOf(drawn.key) + listOfNotNull(drawn.alternate) + runs)
            .filter { it.isNotEmpty() && seen.add(it) }
    }

    /** The lines `Map3DRealTrains.japanFormation(system:id:name:)` has no set for yet. */
    val notYetDrawn: List<String>
        get() = lines.filter { drawnModelKeys(it).isEmpty() }.map { it.id }

    /**
     * By line, the series of its fleet the game has a model of but does not
     * draw on it today ([drawnModelKeys]): a model in the game is not yet a
     * model on the line. Lines with none are left out.
     */
    val modelledButNotDrawn: Map<String, List<String>>
        get() {
            val found = LinkedHashMap<String, List<String>>()
            for (line in lines) {
                val drawn = drawnModelKeys(line).toSet()
                val names = line.fleet.filter { stock -> stock.modelKey != null && stock.modelKey !in drawn }.map { it.name }
                if (names.isNotEmpty()) found[line.id] = names
            }
            return found
        }

    /**
     * Lines whose system GameCore does not yet lay at a gauge
     * (`TrackGauge.ofRealLine` is `null`): to be added there before the line
     * goes on sale.
     */
    val gaugeNotYetInGame: List<String>
        get() = lines.map { it.id }.filter { KansaiTrackGauge.ofRealLine(it) == null }
}

/** Why a line's stock, a through pair or a depot record fails. */
internal sealed interface KansaiWave3StockViolation {
    data class DuplicateLine(val id: String) : KansaiWave3StockViolation
    data class NoCars(val id: String) : KansaiWave3StockViolation
    data class EmptyFleet(val id: String) : KansaiWave3StockViolation
    data class UnknownLine(val id: String) : KansaiWave3StockViolation
    data class UnknownModel(val line: String, val model: String) : KansaiWave3StockViolation
    data class GaugeMismatch(val line: String, val stock: String) : KansaiWave3StockViolation
    data class PowerMismatch(val line: String, val stock: String) : KansaiWave3StockViolation
    data class ThroughGaugeMismatch(val from: String, val to: String) : KansaiWave3StockViolation
    data class ThroughPowerMismatch(val from: String, val to: String) : KansaiWave3StockViolation

    /** A depot recorded as measured that the game has no site for. */
    data class DepotSiteMissing(val line: String, val depot: String) : KansaiWave3StockViolation

    /** A depot recorded as pending that the game lays already. */
    data class DepotAlreadyMeasured(val line: String) : KansaiWave3StockViolation

    /** GameCore lays the line at a gauge other than the record's. */
    data class GameGaugeDisagrees(val line: String) : KansaiWave3StockViolation
}

/**
 * Checks [KansaiWave3RollingStockSpec]: every train fits its line's gauge and
 * supply, every through pair shares both, and every depot is recorded as the
 * game has it.
 */
internal object KansaiWave3StockValidator {
    /** Everything wrong with [lines] and [through], empty when all holds. */
    fun violations(
        lines: List<KansaiWave3StockLine> = KansaiWave3RollingStockSpec.lines,
        through: List<KansaiWave3ThroughPair> = KansaiWave3RollingStockSpec.throughPairs,
    ): List<KansaiWave3StockViolation> {
        val found = ArrayList<KansaiWave3StockViolation>()
        val ids = HashSet<String>()
        for (line in lines) {
            if (!ids.add(line.id)) found.add(KansaiWave3StockViolation.DuplicateLine(line.id))
            if (line.cars <= 0) found.add(KansaiWave3StockViolation.NoCars(line.id))
            if (line.fleet.isEmpty()) found.add(KansaiWave3StockViolation.EmptyFleet(line.id))
            for (stock in line.fleet) {
                val key = stock.modelKey
                if (key != null && modelTraction(key) != stock.traction) {
                    found.add(KansaiWave3StockViolation.UnknownModel(line = line.id, model = key))
                }
                found.addAll(fit(stock.traction, named = stock.name, on = line))
            }
            val standIn = line.standInKey
            if (standIn != null) {
                found.addAll(dispatching(standIn, onto = line))
            }
            // The sets the 3D map draws the line as today, where it draws one.
            for (key in KansaiWave3RollingStockSpec.drawnModelKeys(line)) {
                found.addAll(dispatching(key, onto = line))
            }
            val gauge = KansaiTrackGauge.ofRealLine(line.id)
            if (gauge != null && gauge.rails != setOf(line.traction.gauge)) {
                found.add(KansaiWave3StockViolation.GameGaugeDisagrees(line.id))
            }
            found.addAll(depotViolations(line))
        }
        val byID = LinkedHashMap<String, KansaiWave3StockLine>()
        for (line in lines) if (line.id !in byID) byID[line.id] = line
        for (pair in through) {
            val from = byID[pair.from]
            if (from == null) {
                found.add(KansaiWave3StockViolation.UnknownLine(pair.from))
                continue
            }
            val to = byID[pair.to]
            if (to == null) {
                found.add(KansaiWave3StockViolation.UnknownLine(pair.to))
                continue
            }
            if (from.traction.gauge != to.traction.gauge) {
                found.add(KansaiWave3StockViolation.ThroughGaugeMismatch(from = pair.from, to = pair.to))
            }
            if (from.traction.power != to.traction.power) {
                found.add(KansaiWave3StockViolation.ThroughPowerMismatch(from = pair.from, to = pair.to))
            }
        }
        return found
    }

    /** What is wrong with drawing set [dispatching] on line [onto]; empty when it fits. */
    fun violations(
        dispatching: String,
        onto: String,
        lines: List<KansaiWave3StockLine> = KansaiWave3RollingStockSpec.lines,
    ): List<KansaiWave3StockViolation> {
        val line = lines.firstOrNull { it.id == onto }
            ?: return listOf(KansaiWave3StockViolation.UnknownLine(onto))
        return dispatching(dispatching, onto = line)
    }

    private fun modelTraction(key: String): KansaiTraction? =
        KansaiWave3RollingStockSpec.modelTraction[key]

    private fun dispatching(key: String, onto: KansaiWave3StockLine): List<KansaiWave3StockViolation> {
        val traction = modelTraction(key)
            ?: return listOf(KansaiWave3StockViolation.UnknownModel(line = onto.id, model = key))
        return fit(traction, named = key, on = onto)
    }

    private fun fit(
        traction: KansaiTraction,
        named: String,
        on: KansaiWave3StockLine,
    ): List<KansaiWave3StockViolation> {
        val found = ArrayList<KansaiWave3StockViolation>()
        if (traction.gauge != on.traction.gauge) {
            found.add(KansaiWave3StockViolation.GaugeMismatch(line = on.id, stock = named))
        }
        if (traction.power != on.traction.power) {
            found.add(KansaiWave3StockViolation.PowerMismatch(line = on.id, stock = named))
        }
        return found
    }

    private fun depotViolations(line: KansaiWave3StockLine): List<KansaiWave3StockViolation> {
        val sites = KansaiMeasuredDepotSites.sites(line.id)
        return when (val depot = line.depot) {
            is KansaiWave3Depot.Measured ->
                if (depot.english in sites) emptyList() else listOf(KansaiWave3StockViolation.DepotSiteMissing(line.id, depot.english))
            is KansaiWave3Depot.SurveyPending ->
                if (sites.isEmpty()) emptyList() else listOf(KansaiWave3StockViolation.DepotAlreadyMeasured(line.id))
        }
    }
}
