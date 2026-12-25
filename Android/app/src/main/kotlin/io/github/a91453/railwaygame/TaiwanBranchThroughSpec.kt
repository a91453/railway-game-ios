package io.github.a91453.railwaygame

/*
 * Decision 2109: the Android copy of iOS's decision 1386 & 1402
 * (Sources/GamePresentation/TaiwanBranchThroughSpec.swift), decision 1372's data
 * contract for the Taiwan Railway's branch through services and long consists
 * (`tools/taiwan-map/taiwan_branch_through_spec.json`), written as Kotlin values,
 * with the platform and wire checks the contract describes.
 *
 * Pure data and validation rules only: nothing here lays track, changes saves or
 * GameCore, or renders yet. Change iOS first: TaiwanBranchThroughSpecTest reads
 * the Swift source and JSON contracts and holds every table, constant, enum and
 * hash lock to them.
 */

/** Decision 1386 (Android port decision 2109): the Taiwan branch through services and long consists contract. */
internal object TaiwanBranchThroughSpec {
    /** The decision that wrote the data contract this mirrors. */
    const val CONTRACT_DECISION = 1372

    /** The contract's task name. */
    const val CONTRACT_TASK = "TAIWAN-BRANCH-THROUGH-AND-LONG-CONSIST-PREP"

    /** Whether the contract is test data only (the game does not load it). */
    const val TEST_DATA_ONLY = true

    /** Where a row comes from. */
    enum class Source(val rawValue: String) {
        /** Decision 1372's `taiwan_branch_through_spec.json`. */
        CONTRACT("contract"),

        /** The bundled sale data, `tra_branch_runs.json`, with `RealBranchLine.doubleTrack`. */
        BUNDLED_SALE_DATA("bundledSaleData"),
    }

    /** How a train draws its power. */
    enum class Traction(val rawValue: String) {
        /** From the overhead wire: an electric multiple unit or locomotive. */
        ELECTRIC("electric"),

        /** From its own engine: a diesel railcar. */
        DIESEL("diesel"),
    }

    /** A branch line on sale: its stops in order and each one's platform tracks. */
    data class BranchLine(
        val network: String,
        val stops: List<String>,
        val platformTracks: List<Int>,
        /** Passenger runs a week, null where decision 1372 did not count them (the Jiji and Shalun lines). */
        val weeklyPassengerRuns: Int?,
        val source: Source,
    )

    /** A stretch of line a through service runs over. */
    data class Segment(
        val id: String,
        /** Main-line tracks between stations: 1 or 2. */
        val tracks: Int,
        val electrified: Boolean,
        /** Its stops, where the contract lists them for the stretch itself. */
        val stops: List<String>?,
        val platformTracks: List<Int>?,
        /** The stations a single-track stretch's tests are cut at. */
        val blockLimits: List<String>?,
        val source: Source,
    )

    /** A through service over several segments. */
    data class Route(
        val id: String,
        val from: String,
        val to: String,
        /** The segments it runs over, in order ([segments] keys). */
        val legs: List<String>,
        /** The station between each two legs. */
        val junctions: List<String>,
        /** The stock the contract tests it with, not a real timetable's. */
        val stock: String,
        val weeklyMatchedRuns: Int?,
        /** The shortest and longest wait between its two sold parts. */
        val gapSeconds: List<Int>?,
        val source: Source,
    )

    /** Where two sold lines meet and riders change, with no train through. */
    data class Transfer(
        val station: String,
        val between: List<String>,
        val directRun: Boolean,
    )

    /** A consist's cars, their real pitch and how they are powered. */
    data class Consist(
        val code: String,
        val cars: Int,
        /** Its real centre-to-centre pitch, in world units. */
        val pitch: Long,
        val traction: Traction,
        val source: Source,
    ) {
        /** From its first car's centre to its last car's. */
        val centreSpan: Long get() = (cars - 1).toLong() * pitch

        /** Twice how far its body reaches past the end cars' centres at each end: half a pitch, kept whole. */
        val overhangEachEndHalves: Long get() = pitch

        /** End to end, with real car lengths. */
        val realLength: Long get() = cars.toLong() * pitch

        /** End to end, at the standard 16 m car (`Train.carLength == STANDARD_PITCH`). */
        val standardLength: Long get() = cars.toLong() * STANDARD_PITCH

        /** The platform the acquisition formula lays for as many cars: a car more at 16 m. */
        val acquisitionPlatform: Long get() = (cars + 1).toLong() * STANDARD_PITCH

        /** How much longer its real length is than that platform. */
        val shortfall: Long get() = maxOf(0L, realLength - acquisitionPlatform)

        /** Its real length in whole metres, rounded up. */
        val minimumMetres: Long get() = wholeMetres(realLength)
    }

    /** A station on the long-consist corridor (Badu to Fangliao). */
    data class LongConsistStation(
        val name: String,
        val code: String,
        /** Most passing tracks a direction has, null where none are listed. */
        val passingTracks: Int?,
        /**
         * Its longest platform today in whole metres, rounded down (decision 1402):
         * the shortest official reading, else the OpenStreetMap one; the Yilan Line's
         * four keep decision 1372's 285 m test target, not a measurement.
         */
        val plannedMetres: Long,
        /** Each source's reading in metres ([readingSources]), empty on the Yilan Line. */
        val readings: Map<String, Double>,
        /** The consists longer than its platform ([consists] keys). */
        val shortFor: List<String>,
        /** Monday EMU3000 calls in the bundled timetable. */
        val emu3000Calls: Int,
    )

    /** World units in a metre. */
    const val UNITS_PER_METRE: Long = 64L

    /** The standard car pitch: 16 m. */
    const val STANDARD_PITCH: Long = 1_024L

    /** Cars of a branch line's trains and of the eastern trunk's. */
    const val BRANCH_CARS = 3
    const val EASTERN_TRUNK_CARS = 8

    /** The lines that run [EASTERN_TRUNK_CARS], in trunk order. */
    val easternTrunkLines: List<String> = listOf("宜蘭線", "北迴線", "臺東線", "南迴線")

    /** Stations of the Taiwan Railway whose platforms hold more cars than the line's trains: none. */
    val traOverrides: List<String> = emptyList()

    /**
     * Stations a source shows long enough whose adopted length still cannot take
     * an EMU3000 (decision 1402): the two plans disagree at Kangle, the official
     * reading is the shorter at Jinlun and Longxi.
     */
    val conservative: List<String> = listOf("康樂", "金崙", "瀧溪")

    /** The sources a station's [LongConsistStation.readings] are keyed by. */
    val readingSources: List<String> = listOf("hualienTaitung2021", "southLink2013", "osm")

    /** [units] in whole metres, rounded up. */
    fun wholeMetres(units: Long): Long = (units + UNITS_PER_METRE - 1L) / UNITS_PER_METRE

    // Contract rows

    val soldBranches: Map<String, BranchLine> = linkedMapOf(
        "PINGXI" to BranchLine(
            network = "PINGXI",
            stops = listOf("三貂嶺", "大華", "十分", "望古", "嶺腳", "平溪", "菁桐"),
            platformTracks = listOf(3, 1, 2, 1, 1, 1, 1),
            weeklyPassengerRuns = 231,
            source = Source.CONTRACT,
        ),
        "SHENAO" to BranchLine(
            network = "SHENAO",
            stops = listOf("瑞芳", "海科館", "八斗子"),
            platformTracks = listOf(1, 1, 1),
            weeklyPassengerRuns = 120,
            source = Source.CONTRACT,
        ),
        "NEIWAN" to BranchLine(
            network = "NEIWAN",
            stops = listOf("竹中", "上員", "榮華", "竹東", "橫山", "九讚頭", "合興", "富貴", "內灣"),
            platformTracks = listOf(2, 1, 1, 2, 1, 2, 1, 1, 1),
            weeklyPassengerRuns = 258,
            source = Source.CONTRACT,
        ),
        "LIUJIA" to BranchLine(
            network = "LIUJIA",
            stops = listOf("竹中", "六家"),
            platformTracks = listOf(2, 1),
            weeklyPassengerRuns = 574,
            source = Source.CONTRACT,
        ),
        "JIJI" to BranchLine(
            network = "JIJI",
            stops = listOf("二水", "源泉", "濁水", "龍泉", "集集", "水里", "車埕"),
            platformTracks = listOf(2, 1, 2, 1, 1, 1, 1),
            weeklyPassengerRuns = null,
            source = Source.BUNDLED_SALE_DATA,
        ),
        "SHALUN" to BranchLine(
            network = "SHALUN",
            stops = listOf("中洲", "長榮大學", "沙崙"),
            platformTracks = listOf(3, 2, 3),
            weeklyPassengerRuns = null,
            source = Source.BUNDLED_SALE_DATA,
        ),
    )

    val segments: Map<String, Segment> = linkedMapOf(
        "PINGXI" to Segment(
            id = "PINGXI", tracks = 1, electrified = false, stops = null, platformTracks = null,
            blockLimits = listOf("三貂嶺", "十分", "菁桐"), source = Source.CONTRACT,
        ),
        "宜蘭線" to Segment(
            id = "宜蘭線", tracks = 2, electrified = true, stops = listOf("三貂嶺", "猴硐", "瑞芳"),
            platformTracks = listOf(2, 4, 4), blockLimits = null, source = Source.CONTRACT,
        ),
        "SHENAO" to Segment(
            id = "SHENAO", tracks = 1, electrified = false, stops = null, platformTracks = null,
            blockLimits = listOf("瑞芳", "八斗子"), source = Source.CONTRACT,
        ),
        "hsinchu" to Segment(
            id = "hsinchu", tracks = 2, electrified = true, stops = listOf("新竹", "北新竹", "千甲", "新莊", "竹中"),
            platformTracks = null, blockLimits = null, source = Source.CONTRACT,
        ),
        "NEIWAN" to Segment(
            id = "NEIWAN", tracks = 1, electrified = false, stops = null, platformTracks = null,
            blockLimits = listOf("竹中", "竹東", "九讚頭", "內灣"), source = Source.CONTRACT,
        ),
        "LIUJIA" to Segment(
            id = "LIUJIA", tracks = 2, electrified = true, stops = null, platformTracks = null,
            blockLimits = null, source = Source.CONTRACT,
        ),
        "ershui" to Segment(
            id = "ershui", tracks = 2, electrified = true, stops = listOf("二水"),
            platformTracks = null, blockLimits = null, source = Source.BUNDLED_SALE_DATA,
        ),
        "JIJI" to Segment(
            id = "JIJI", tracks = 1, electrified = false, stops = null, platformTracks = null,
            blockLimits = listOf("二水", "濁水", "車埕"), source = Source.BUNDLED_SALE_DATA,
        ),
        "tainan" to Segment(
            id = "tainan", tracks = 2, electrified = true, stops = listOf("臺南", "保安", "仁德", "中洲"),
            platformTracks = null, blockLimits = null, source = Source.BUNDLED_SALE_DATA,
        ),
        "SHALUN" to Segment(
            id = "SHALUN", tracks = 2, electrified = true, stops = null, platformTracks = null,
            blockLimits = null, source = Source.BUNDLED_SALE_DATA,
        ),
    )

    val routes: Map<String, Route> = linkedMapOf(
        "pingxiShenao" to Route(
            id = "pingxiShenao", from = "菁桐", to = "八斗子", legs = listOf("PINGXI", "宜蘭線", "SHENAO"),
            junctions = listOf("三貂嶺", "瑞芳"), stock = "DR1000", weeklyMatchedRuns = 120,
            gapSeconds = listOf(630, 990), source = Source.CONTRACT,
        ),
        "hsinchuNeiwan" to Route(
            id = "hsinchuNeiwan", from = "新竹", to = "內灣", legs = listOf("hsinchu", "NEIWAN"),
            junctions = listOf("竹中"), stock = "DR1000", weeklyMatchedRuns = null, gapSeconds = null,
            source = Source.CONTRACT,
        ),
        "hsinchuLiujia" to Route(
            id = "hsinchuLiujia", from = "新竹", to = "六家", legs = listOf("hsinchu", "LIUJIA"),
            junctions = listOf("竹中"), stock = "EMU800", weeklyMatchedRuns = null, gapSeconds = null,
            source = Source.CONTRACT,
        ),
        "ershuiCheting" to Route(
            id = "ershuiCheting", from = "二水", to = "車埕", legs = listOf("ershui", "JIJI"),
            junctions = listOf("二水"), stock = "DR1000", weeklyMatchedRuns = null, gapSeconds = null,
            source = Source.BUNDLED_SALE_DATA,
        ),
        "tainanShalun" to Route(
            id = "tainanShalun", from = "臺南", to = "沙崙", legs = listOf("tainan", "SHALUN"),
            junctions = listOf("中洲"), stock = "EMU800", weeklyMatchedRuns = null, gapSeconds = null,
            source = Source.BUNDLED_SALE_DATA,
        ),
    )

    val transfer = Transfer(station = "竹中", between = listOf("NEIWAN", "LIUJIA"), directRun = false)

    /** The contract's two long consists, both 20.3 m a car: `(203 * 64 + 5) / 10` = 1,299 units. */
    val consists: Map<String, Consist> = linkedMapOf(
        "EMU3000" to Consist(code = "EMU3000", cars = 12, pitch = 1_299L, traction = Traction.ELECTRIC, source = Source.CONTRACT),
        "PUSHPULL" to Consist(code = "PUSHPULL", cars = 14, pitch = 1_299L, traction = Traction.ELECTRIC, source = Source.CONTRACT),
    )

    /** The branch lines' three DR1000 cars, 20 m each. */
    val branchConsist = Consist(
        code = "DR1000",
        cars = 3,
        pitch = 1_280L,
        traction = Traction.DIESEL,
        source = Source.BUNDLED_SALE_DATA,
    )

    /** The stock the routes are tested with and how each is powered. */
    val traction: Map<String, Traction> = linkedMapOf(
        "EMU3000" to Traction.ELECTRIC,
        "PUSHPULL" to Traction.ELECTRIC,
        "EMU800" to Traction.ELECTRIC,
        "DR1000" to Traction.DIESEL,
    )

    /**
     * Decision 1402's 28 stations: the Yilan Line's four at decision 1372's 285 m
     * test target, then every station south of Suaoxin where a Monday EMU3000 calls,
     * each at its longest platform today.
     */
    val longConsistStations: List<LongConsistStation> = listOf(
        LongConsistStation("八堵", "0920", 1, 285L, emptyMap(), emptyList(), 5),
        LongConsistStation("瑞芳", "7360", 3, 285L, emptyMap(), emptyList(), 5),
        LongConsistStation("宜蘭", "7190", 2, 285L, emptyMap(), emptyList(), 25),
        LongConsistStation("羅東", "7160", 3, 285L, emptyMap(), emptyList(), 24),
        LongConsistStation("蘇澳新", "7130", 2, 301L, linkedMapOf("osm" to 301.0), emptyList(), 1),
        LongConsistStation("南澳", "7090", 4, 309L, linkedMapOf("osm" to 309.0), emptyList(), 1),
        LongConsistStation("新城 (太魯閣)", "7030", 3, 315L, linkedMapOf("osm" to 315.0), emptyList(), 5),
        LongConsistStation("花蓮", "7000", 2, 303L, linkedMapOf("hualienTaitung2021" to 303.0, "osm" to 332.0), emptyList(), 34),
        LongConsistStation("吉安", "6250", 2, 300L, linkedMapOf("hualienTaitung2021" to 300.0, "osm" to 315.0), emptyList(), 18),
        LongConsistStation("志學", "6240", 2, 280L, linkedMapOf("hualienTaitung2021" to 280.0, "osm" to 276.0), listOf("PUSHPULL"), 16),
        LongConsistStation("壽豐", "6220", 2, 300L, linkedMapOf("hualienTaitung2021" to 300.0, "osm" to 280.0), emptyList(), 20),
        LongConsistStation("林榮新光", "6200", 1, 260L, linkedMapOf("hualienTaitung2021" to 260.0, "osm" to 253.0), listOf("PUSHPULL"), 5),
        LongConsistStation("鳳林", "6180", 2, 300L, linkedMapOf("hualienTaitung2021" to 300.0), emptyList(), 19),
        LongConsistStation("光復", "6160", 2, 301L, linkedMapOf("hualienTaitung2021" to 301.5), emptyList(), 19),
        LongConsistStation("瑞穗", "6130", 4, 300L, linkedMapOf("hualienTaitung2021" to 300.0), emptyList(), 23),
        LongConsistStation("玉里", "6110", 2, 300L, linkedMapOf("hualienTaitung2021" to 300.0, "osm" to 308.0), emptyList(), 27),
        LongConsistStation("富里", "6080", 3, 285L, linkedMapOf("hualienTaitung2021" to 285.0, "osm" to 177.0), emptyList(), 18),
        LongConsistStation("池上", "6070", 2, 310L, linkedMapOf("hualienTaitung2021" to 310.0), emptyList(), 21),
        LongConsistStation("關山", "6050", 4, 280L, linkedMapOf("hualienTaitung2021" to 280.0, "osm" to 293.0), listOf("PUSHPULL"), 22),
        LongConsistStation("鹿野", "6020", 2, 265L, linkedMapOf("hualienTaitung2021" to 265.0, "osm" to 276.0), listOf("PUSHPULL"), 14),
        LongConsistStation("臺東", "6000", null, 300L, linkedMapOf("hualienTaitung2021" to 300.0, "osm" to 315.0), emptyList(), 38),
        LongConsistStation("康樂", "5240", 2, 200L, linkedMapOf("hualienTaitung2021" to 300.0, "southLink2013" to 200.0), listOf("EMU3000", "PUSHPULL"), 2),
        LongConsistStation("知本", "5230", 2, 300L, linkedMapOf("hualienTaitung2021" to 300.0, "southLink2013" to 300.0, "osm" to 261.0), emptyList(), 23),
        LongConsistStation("太麻里", "5220", 2, 300L, linkedMapOf("southLink2013" to 300.0, "osm" to 313.0), emptyList(), 19),
        LongConsistStation("金崙", "5210", 3, 240L, linkedMapOf("southLink2013" to 240.0, "osm" to 289.0), listOf("EMU3000", "PUSHPULL"), 13),
        LongConsistStation("瀧溪", "5200", 3, 200L, linkedMapOf("southLink2013" to 200.0, "osm" to 252.0), listOf("EMU3000", "PUSHPULL"), 2),
        LongConsistStation("大武", "5190", 3, 300L, linkedMapOf("southLink2013" to 300.0, "osm" to 312.0), emptyList(), 19),
        LongConsistStation("枋寮", "5120", 2, 300L, linkedMapOf("southLink2013" to 300.0, "osm" to 325.0), emptyList(), 22),
    )

    /** The platform the acquisition formula lays for a branch line's three cars (64 m). */
    val branchPlatform: Long get() = (BRANCH_CARS + 1).toLong() * STANDARD_PITCH

    /** The platform the acquisition formula lays for the eastern trunk's eight cars (144 m). */
    val easternTrunkPlatform: Long get() = (EASTERN_TRUNK_CARS + 1).toLong() * STANDARD_PITCH
}

// Wire check

/** Decision 1386: whether a stock may run a through service, by its traction and each leg's wire. */
internal class TaiwanBranchThroughValidator {
    sealed interface Verdict {
        /** Every leg can take it. */
        data object Compatible : Verdict

        /**
         * An electric train on legs with no wire: those legs, and the junctions
         * where the wire ends or starts along the route.
         */
        data class Rejected(val unwiredLegs: List<String>, val wireEnds: List<String>) : Verdict

        /** The route, a leg or the stock is not in the contract. */
        data class Unknown(val id: String) : Verdict
    }

    /** [stock] on route [route]. */
    fun check(route: String, stock: String): Verdict {
        val specRoute = TaiwanBranchThroughSpec.routes[route] ?: return Verdict.Unknown(route)
        val traction = TaiwanBranchThroughSpec.traction[stock] ?: return Verdict.Unknown(stock)
        val wired = mutableListOf<Boolean>()
        for (leg in specRoute.legs) {
            val segment = TaiwanBranchThroughSpec.segments[leg] ?: return Verdict.Unknown(leg)
            wired += segment.electrified
        }
        if (traction != TaiwanBranchThroughSpec.Traction.ELECTRIC) return Verdict.Compatible
        val unwired = specRoute.legs.zip(wired).filter { !it.second }.map { it.first }
        if (unwired.isEmpty()) return Verdict.Compatible
        val ends = mutableListOf<String>()
        for (index in specRoute.junctions.indices) {
            if (index + 1 < wired.size && wired[index] != wired[index + 1]) {
                ends += specRoute.junctions[index]
            }
        }
        return Verdict.Rejected(unwiredLegs = unwired, wireEnds = ends)
    }

    /** The route's own stock on it ([TaiwanBranchThroughSpec.Route.stock]). */
    fun checkOwnStock(route: String): Verdict {
        val specRoute = TaiwanBranchThroughSpec.routes[route] ?: return Verdict.Unknown(route)
        return check(route = route, stock = specRoute.stock)
    }
}

// Platform check

/**
 * Decision 1386: whether a consist stands whole at each platform, by the standard
 * formula or by real car lengths.
 */
internal class TaiwanLongConsistPlatformValidator(val basis: Basis) {
    /** What a train's length is measured by. */
    enum class Basis(val rawValue: String) {
        /**
         * Every car 16 m, the game without real car lengths: the acquisition
         * formula's 208 m and 240 m platforms hold the trains.
         */
        STANDARD_FORMULA("standardFormula"),

        /**
         * Each type's real car (decision 227): EMU3000 12 cars 243.5625 m,
         * push-pull 14 cars 284.15625 m.
         */
        REAL_CAR_LENGTH("realCarLength"),
    }

    /** A station's platform, in world units. */
    data class Platform(
        val station: String,
        val length: Long,
    )

    /** A platform too short for the train, and by how much. */
    data class Short(
        val station: String,
        val length: Long,
        val shortfall: Long,
    )

    data class Verdict(
        val consist: String,
        val basis: Basis,
        /** The train's length end to end. */
        val required: Long,
        /** The platforms too short, in the order given. */
        val short: List<Short>,
    ) {
        /** Whether it stands whole at every platform. */
        val accepted: Boolean get() = short.isEmpty()

        /** The stations it may not call at. */
        val affectedStations: List<String> get() = short.map { it.station }

        /** The most any platform must be lengthened by. */
        val minimumExtension: Long get() = short.maxOfOrNull { it.shortfall } ?: 0L

        /** That in whole metres, rounded up. */
        val minimumExtensionMetres: Long get() = TaiwanBranchThroughSpec.wholeMetres(minimumExtension)
    }

    /** The consist's length on this basis. */
    fun required(consist: TaiwanBranchThroughSpec.Consist): Long =
        if (basis == Basis.REAL_CAR_LENGTH) consist.realLength else consist.standardLength

    /** The consist at each of [platforms]; no partial stop is allowed. */
    fun check(consist: TaiwanBranchThroughSpec.Consist, at: List<Platform>): Verdict {
        val needed = required(consist)
        val short = at.filter { it.length < needed }
            .map { Short(station = it.station, length = it.length, shortfall = needed - it.length) }
        return Verdict(consist = consist.code, basis = basis, required = needed, short = short)
    }

    /**
     * The consist at every stop of the branch line [onBranch], its platforms as
     * the acquisition formula lays them (three cars, 64 m).
     */
    fun check(consist: TaiwanBranchThroughSpec.Consist, onBranch: String): Verdict? {
        val line = TaiwanBranchThroughSpec.soldBranches[onBranch] ?: return null
        val platforms = line.stops.map { Platform(station = it, length = TaiwanBranchThroughSpec.branchPlatform) }
        return check(consist = consist, at = platforms)
    }

    /**
     * The consist along the corridor at each station's real platform ([upgraded],
     * decision 1402) or at the eastern trunk's 144 m as bought.
     */
    fun checkCorridor(consist: TaiwanBranchThroughSpec.Consist, upgraded: Boolean): Verdict {
        val platforms = TaiwanBranchThroughSpec.longConsistStations.map {
            Platform(
                station = it.name,
                length = if (upgraded) {
                    it.plannedMetres * TaiwanBranchThroughSpec.UNITS_PER_METRE
                } else {
                    TaiwanBranchThroughSpec.easternTrunkPlatform
                },
            )
        }
        return check(consist = consist, at = platforms)
    }
}
