package io.github.a91453.railwaygame

/*
 * Decision 2101: Android 1:1 port of iOS decision 1575
 * (`Sources/GamePresentation/NagoyaWave2NetworkGaugeSpec.swift`): the seven
 * Nagoya Wave 2 lines, all 1,067 mm, beside Wave 1's 1,435 mm subway lines:
 * their gauge and traction class, route length, stations, trains an hour,
 * speeds, the widest car each line's structure gauge takes, the formations it
 * may run, the rolling stock that may be sent onto them, the through-running
 * junctions, twelve operating scenarios and the fact ledger that keeps sourced
 * values (verified), derived values (exactMath) and game values still to be
 * checked (pendingAssumption) apart.
 *
 * The guard this contract enforces: the Nagoya Municipal Subway is never one
 * gauge for the whole operator. Its H, M and E lines are 1,435 mm on a 600 V
 * third rail; its S, T and K lines are 1,067 mm under a 1,500 V wire. And
 * although JR Central's Kansai line, Meitetsu and the S, T and K lines all
 * share 1,067 mm and 1,500 V overhead, the subway's tunnels take cars no wider
 * than 2,750 mm, so a 2,978 mm JR 313 or 315 is refused there.
 *
 * Data and checks only: every number is an integer (mm, tenths of a km, km/h,
 * volts, trains an hour). The rules live in [NagoyaWave2NetworkGaugeEngine].
 * `NagoyaWave2NetworkGaugeEngineTest` reads the original Swift files and the
 * Python audit to lock constants, enums, tables, copy and digest.
 */

/** Where a value comes from. */
internal enum class NagoyaWave2Evidence(val rawValue: String) {
    /** Computed from other values by a stated integer rule. */
    EXACT_MATH("exactMath"),

    /** Taken from the public sources this decision checked. */
    VERIFIED("verified"),

    /** A game value standing in until a source is found; never a fact. */
    PENDING_ASSUMPTION("pendingAssumption"),
}

/** How a train draws its current, or that it draws none. */
internal enum class NagoyaWave2Collection(val rawValue: String) {
    OVERHEAD("overhead"),
    THIRD_RAIL("thirdRail"),
    NONE("none"),
}

/**
 * A line's gauge and supply. Wave 1's `NagoyaWave1Traction` has the first
 * three; decision 1575 adds the unwired 1,067 mm class of the Takayama line.
 */
internal enum class NagoyaWave2TractionClass(
    val rawValue: String,
    val gaugeMm: Int,
    /** Direct current in volts, 0 with no wire. */
    val volts: Int,
    val collection: NagoyaWave2Collection,
) {
    /** 1,435 mm, 600 V DC third rail: the subway's H, M and E lines. */
    STANDARD_DC600_THIRD_RAIL("standardDc600ThirdRail", 1_435, 600, NagoyaWave2Collection.THIRD_RAIL),

    /** 1,435 mm, 1,500 V DC overhead: Kintetsu. */
    STANDARD_DC1500_OVERHEAD("standardDc1500Overhead", 1_435, 1_500, NagoyaWave2Collection.OVERHEAD),

    /** 1,067 mm, 1,500 V DC overhead: the subway's S, T and K lines, Meitetsu and JR Central's electrified lines. */
    CAPE_DC1500_OVERHEAD("capeDc1500Overhead", 1_067, 1_500, NagoyaWave2Collection.OVERHEAD),

    /** 1,067 mm with no wire: the Takayama line, wholly unelectrified. */
    CAPE_NONELECTRIFIED("capeNonelectrified", 1_067, 0, NagoyaWave2Collection.NONE),
}

/** What moves a train. */
internal enum class NagoyaWave2Propulsion(
    val rawValue: String,
    val volts: Int,
    val collection: NagoyaWave2Collection,
) {
    /** 1,500 V DC from a pantograph. */
    DC1500_PANTOGRAPH("dc1500Pantograph", 1_500, NagoyaWave2Collection.OVERHEAD),

    /** 600 V DC from a third-rail shoe. */
    DC600_THIRD_RAIL_SHOE("dc600ThirdRailShoe", 600, NagoyaWave2Collection.THIRD_RAIL),

    /** A diesel engine with a battery and electric drive (HC85). */
    DIESEL_HYBRID("dieselHybrid", 0, NagoyaWave2Collection.NONE),

    /** A diesel engine with a hydraulic drive (KiHa 25, KiHa 75). */
    DIESEL_HYDRAULIC("dieselHydraulic", 0, NagoyaWave2Collection.NONE),
    ;

    /** It burns fuel on board, so a subway tunnel refuses it. */
    val burnsFuel: Boolean get() = collection == NagoyaWave2Collection.NONE
}

/** One stretch of a line at the peak. */
internal data class NagoyaWave2PeakSegment(
    val label: String,
    val tph: Int,
    /** The cars a train runs in on that stretch, where the source says. */
    val cars: Int? = null,
)

/** What the dispatch check reads of a line. */
internal data class NagoyaWave2LineEnvelope(
    val id: String,
    val traction: NagoyaWave2TractionClass,
    /** The widest car its structure gauge takes. */
    val maxCarWidthMm: Int,
    /** The formations its platforms and signalling take. */
    val allowedCars: List<Int>,
    /** A subway tunnel: no fuel burnt on board. */
    val combustionBan: Boolean,
)

/** A Wave 2 line. */
internal data class NagoyaWave2Line(
    val id: String,
    val nameJA: String,
    val from: String,
    val to: String,
    val traction: NagoyaWave2TractionClass,
    val lengthTenthKm: Int,
    /** `null` where the count is pending. */
    val stationCount: Int?,
    val peak: List<NagoyaWave2PeakSegment>,
    val offpeakTph: Int?,
    val maxKmh: Int?,
    val maxCarWidthMm: Int,
    val allowedCars: List<Int>,
    val combustionBan: Boolean,
) {
    val envelope: NagoyaWave2LineEnvelope
        get() = NagoyaWave2LineEnvelope(id, traction, maxCarWidthMm, allowedCars, combustionBan)
}

/** A line Wave 2 meets: Wave 1's subway lines and Kintetsu for the guards, and the through-running partners. */
internal data class NagoyaWave2NeighbourLine(
    val id: String,
    val nameJA: String,
    val traction: NagoyaWave2TractionClass,
    val maxCarWidthMm: Int,
    val allowedCars: List<Int>,
    val combustionBan: Boolean,
) {
    val envelope: NagoyaWave2LineEnvelope
        get() = NagoyaWave2LineEnvelope(id, traction, maxCarWidthMm, allowedCars, combustionBan)
}

/** A train type, its size and the formations it runs in. */
internal data class NagoyaWave2RollingStock(
    val key: String,
    val nameJA: String,
    val gaugeMm: Int,
    val propulsion: NagoyaWave2Propulsion,
    val lengthMm: Int?,
    val widthMm: Int,
    val heightMm: Int?,
    /** Doors a side. */
    val doors: Int?,
    val formations: List<Int>,
    /** Pantographs a set; 0 for a train with none. */
    val pantographs: Int?,
)

/** A station where two lines' trains run through onto each other. */
internal data class NagoyaWave2Junction(
    val station: String,
    val lineA: String,
    val lineB: String,
) {
    fun joins(first: String, second: String): Boolean =
        (lineA == first && lineB == second) || (lineA == second && lineB == first)
}

/** A train of one type sent over one or more lines, and the verdict the engine must give. */
internal data class NagoyaWave2Scenario(
    val id: String,
    val legs: List<String>,
    val trainKey: String,
    val cars: Int,
    val expected: String,
)

/** One row of the fact ledger. */
internal data class NagoyaWave2Fact(
    val key: String,
    val evidence: NagoyaWave2Evidence,
    val note: String,
)

/** Decision 1575 / 2101: the tables. */
internal object NagoyaWave2NetworkGaugeSpec {
    const val DECISION = 1575
    const val TASK = "NAGOYA-WAVE2-NETWORK-GAUGE-SPEC"

    /** The operator whose gauge depends on the line code. */
    const val SUBWAY_OPERATOR = "nagoyasubway"

    /** The subway's line codes and their classes. */
    val subwayCodeTraction: Map<String, NagoyaWave2TractionClass> = mapOf(
        "H" to NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL,
        "M" to NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL,
        "E" to NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL,
        "S" to NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD,
        "T" to NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD,
        "K" to NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD,
    )

    /** The widest car the S, T and K tunnels take. */
    const val SUBWAY_TUNNEL_MAX_WIDTH_MM = 2_750

    /** Limited express Hida from Nagoya, round trips a day. */
    const val HIDA_DAILY_ROUND_TRIPS = 10

    // The seven Wave 2 lines

    val lines: List<NagoyaWave2Line> = listOf(
        NagoyaWave2Line(
            id = "nagoyasubway:S", nameJA = "桜通線", from = "S01 太閤通", to = "S21 徳重",
            traction = NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, lengthTenthKm = 191, stationCount = 21,
            peak = listOf(NagoyaWave2PeakSegment("吹上→今池", tph = 13, cars = 5)), offpeakTph = 6, maxKmh = 75,
            maxCarWidthMm = 2_750, allowedCars = listOf(5), combustionBan = true,
        ),
        NagoyaWave2Line(
            id = "nagoyasubway:T", nameJA = "鶴舞線", from = "T01 上小田井", to = "T20 赤池",
            traction = NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, lengthTenthKm = 204, stationCount = 20,
            peak = listOf(NagoyaWave2PeakSegment("八事→いりなか", tph = 13, cars = 6)), offpeakTph = 6, maxKmh = 75,
            maxCarWidthMm = 2_750, allowedCars = listOf(6), combustionBan = true,
        ),
        NagoyaWave2Line(
            id = "nagoyasubway:K", nameJA = "上飯田線", from = "K01 上飯田", to = "K02 平安通",
            traction = NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, lengthTenthKm = 8, stationCount = 2,
            peak = listOf(NagoyaWave2PeakSegment("上飯田→平安通", tph = 7, cars = 4)), offpeakTph = null, maxKmh = 75,
            maxCarWidthMm = 2_750, allowedCars = listOf(4), combustionBan = true,
        ),
        NagoyaWave2Line(
            id = "meitetsu:NH", nameJA = "名古屋本線", from = "NH01 豊橋", to = "NH60 名鉄岐阜",
            traction = NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, lengthTenthKm = 998, stationCount = 60,
            peak = listOf(NagoyaWave2PeakSegment("神宮前→金山", tph = 34), NagoyaWave2PeakSegment("栄生→名鉄名古屋", tph = 28)),
            offpeakTph = null, maxKmh = 120,
            maxCarWidthMm = 2_750, allowedCars = listOf(2, 4, 6, 8), combustionBan = false,
        ),
        NagoyaWave2Line(
            id = "meitetsu:IY", nameJA = "犬山線", from = "IY01 下小田井", to = "IY17 新鵜沼",
            traction = NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, lengthTenthKm = 268, stationCount = 17,
            peak = listOf(NagoyaWave2PeakSegment("下小田井→枇杷島分岐点", tph = 11)), offpeakTph = null, maxKmh = 110,
            maxCarWidthMm = 2_750, allowedCars = listOf(4, 6, 8), combustionBan = false,
        ),
        NagoyaWave2Line(
            id = "jrcentral:CJ", nameJA = "関西本線", from = "CJ00 名古屋", to = "CJ17 亀山",
            traction = NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, lengthTenthKm = 599, stationCount = 18,
            peak = listOf(NagoyaWave2PeakSegment("八田→名古屋", tph = 7, cars = 4)), offpeakTph = null, maxKmh = 120,
            maxCarWidthMm = 3_000, allowedCars = listOf(2, 3, 4, 6), combustionBan = false,
        ),
        NagoyaWave2Line(
            id = "jrcentral:CG", nameJA = "高山本線", from = "CG00 岐阜", to = "猪谷",
            traction = NagoyaWave2TractionClass.CAPE_NONELECTRIFIED, lengthTenthKm = 1_892, stationCount = null,
            peak = listOf(NagoyaWave2PeakSegment("岐阜→美濃太田", tph = 2)), offpeakTph = null, maxKmh = null,
            maxCarWidthMm = 3_000, allowedCars = listOf(2, 4, 6), combustionBan = false,
        ),
    )

    // Neighbour lines

    val neighbours: List<NagoyaWave2NeighbourLine> = listOf(
        NagoyaWave2NeighbourLine("nagoyasubway:H", "東山線", NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL, 2_550, listOf(6), true),
        NagoyaWave2NeighbourLine("nagoyasubway:M", "名城線", NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL, 2_550, listOf(6), true),
        NagoyaWave2NeighbourLine("nagoyasubway:E", "名港線", NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL, 2_550, listOf(6), true),
        NagoyaWave2NeighbourLine("kintetsu:E", "近鉄名古屋線", NagoyaWave2TractionClass.STANDARD_DC1500_OVERHEAD, 2_800, listOf(2, 4, 6, 8, 10), false),
        NagoyaWave2NeighbourLine("meitetsu:TT", "豊田線", NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, 2_750, listOf(6), false),
        NagoyaWave2NeighbourLine("meitetsu:KM", "小牧線", NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, 2_750, listOf(4), false),
        NagoyaWave2NeighbourLine("jrcentral:CA", "東海道本線", NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, 3_000, listOf(2, 3, 4, 6, 8, 10), false),
    )

    // Rolling stock

    val rollingStock: List<NagoyaWave2RollingStock> = listOf(
        NagoyaWave2RollingStock("nagoyasubway-6000", "名古屋市交通局6000形・6050形", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, 20_000, 2_746, 4_140, 4, listOf(5), 3),
        NagoyaWave2RollingStock("nagoyasubway-n3000", "名古屋市交通局3050形・N3000形", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, 20_000, 2_746, 4_067, 4, listOf(6), 3),
        NagoyaWave2RollingStock("nagoyasubway-7000", "名古屋市交通局7000形", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, null, 2_746, null, null, listOf(4), null),
        NagoyaWave2RollingStock("meitetsu-100-200", "名鉄100系・200系", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, null, 2_730, null, null, listOf(6), null),
        NagoyaWave2RollingStock("meitetsu-300", "名鉄300系", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, null, 2_740, null, null, listOf(4), null),
        NagoyaWave2RollingStock("meitetsu-nh-general", "名鉄2200系・3500系・3300系・3150系・9500系", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, null, 2_700, null, null, listOf(2, 4, 6, 8), null),
        NagoyaWave2RollingStock("jrcentral-313", "JR東海313系", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, null, 2_978, null, null, listOf(2, 3, 4, 6), null),
        NagoyaWave2RollingStock("jrcentral-315", "JR東海315系", 1_067, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, null, 2_978, null, null, listOf(4, 8), null),
        NagoyaWave2RollingStock("jrcentral-hc85", "JR東海HC85系", 1_067, NagoyaWave2Propulsion.DIESEL_HYBRID, null, 2_930, null, null, listOf(2, 4, 6), 0),
        NagoyaWave2RollingStock("jrcentral-kiha25", "JR東海キハ25形", 1_067, NagoyaWave2Propulsion.DIESEL_HYDRAULIC, null, 2_930, null, null, listOf(2), 0),
        NagoyaWave2RollingStock("jrcentral-kiha75", "JR東海キハ75形", 1_067, NagoyaWave2Propulsion.DIESEL_HYDRAULIC, null, 2_930, null, null, listOf(2, 4), 0),
        NagoyaWave2RollingStock("nagoyasubway-n1000", "名古屋市交通局N1000形", 1_435, NagoyaWave2Propulsion.DC600_THIRD_RAIL_SHOE, null, 2_546, null, null, listOf(6), 0),
        NagoyaWave2RollingStock("kintetsu-nagoya-commuter", "近鉄名古屋線一般車", 1_435, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, null, 2_800, null, null, listOf(2, 4, 6), null),
    )

    // Through-running junctions

    val junctions: List<NagoyaWave2Junction> = listOf(
        NagoyaWave2Junction("上小田井", "nagoyasubway:T", "meitetsu:IY"),
        NagoyaWave2Junction("赤池", "nagoyasubway:T", "meitetsu:TT"),
        NagoyaWave2Junction("上飯田", "nagoyasubway:K", "meitetsu:KM"),
        NagoyaWave2Junction("枇杷島分岐点", "meitetsu:NH", "meitetsu:IY"),
        NagoyaWave2Junction("岐阜", "jrcentral:CA", "jrcentral:CG"),
    )

    // The twelve operating scenarios

    val scenarios: List<NagoyaWave2Scenario> = listOf(
        NagoyaWave2Scenario("sakuradori-6000-local", listOf("nagoyasubway:S"), "nagoyasubway-6000", 5, "accepted"),
        NagoyaWave2Scenario("tsurumai-inuyama-n3000", listOf("nagoyasubway:T", "meitetsu:IY"), "nagoyasubway-n3000", 6, "accepted"),
        NagoyaWave2Scenario("toyota-tsurumai-meitetsu100", listOf("meitetsu:TT", "nagoyasubway:T"), "meitetsu-100-200", 6, "accepted"),
        NagoyaWave2Scenario("komaki-kamiiida-meitetsu300", listOf("meitetsu:KM", "nagoyasubway:K"), "meitetsu-300", 4, "accepted"),
        NagoyaWave2Scenario("mie-kiha75-kansai", listOf("jrcentral:CJ"), "jrcentral-kiha75", 4, "accepted"),
        NagoyaWave2Scenario("jr313-into-tsurumai", listOf("nagoyasubway:T"), "jrcentral-313", 6, "rejected:nagoyasubway:T/width:228"),
        NagoyaWave2Scenario("jr315-into-kamiiida", listOf("nagoyasubway:K"), "jrcentral-315", 4, "rejected:nagoyasubway:K/width:228"),
        NagoyaWave2Scenario("hida-hc85-gifu-takayama", listOf("jrcentral:CA", "jrcentral:CG"), "jrcentral-hc85", 6, "accepted"),
        NagoyaWave2Scenario("jr313-into-takayama", listOf("jrcentral:CG"), "jrcentral-313", 2, "rejected:jrcentral:CG/traction:noWire"),
        NagoyaWave2Scenario(
            "kintetsu-into-higashiyama", listOf("nagoyasubway:H"), "kintetsu-nagoya-commuter", 6,
            "rejected:nagoyasubway:H/traction:volts;nagoyasubway:H/traction:collection;nagoyasubway:H/width:250",
        ),
        NagoyaWave2Scenario(
            "higashiyama-n1000-into-kintetsu", listOf("kintetsu:E"), "nagoyasubway-n1000", 6,
            "rejected:kintetsu:E/traction:volts;kintetsu:E/traction:collection",
        ),
        NagoyaWave2Scenario(
            "kiha75-into-kamiiida", listOf("nagoyasubway:K"), "jrcentral-kiha75", 4,
            "rejected:nagoyasubway:K/traction:combustion;nagoyasubway:K/width:180",
        ),
    )

    // The fact ledger

    val facts: List<NagoyaWave2Fact> = listOf(
        NagoyaWave2Fact("split.nagoyasubway.HME", NagoyaWave2Evidence.VERIFIED, "東山・名城・名港線 1,435 mm、DC 600 V 第三軌"),
        NagoyaWave2Fact("split.nagoyasubway.STK", NagoyaWave2Evidence.VERIFIED, "櫻通・鶴舞・上飯田線 1,067 mm、DC 1,500 V 架空線"),
        NagoyaWave2Fact("loadingGauge.nagoyasubway.STK.2750", NagoyaWave2Evidence.VERIFIED, "S/T/K 隧道車寬上限 2,750 mm"),
        NagoyaWave2Fact("line.nagoyasubway:S.contract", NagoyaWave2Evidence.VERIFIED, "19.1 km、21 站、尖峰 13 本、日間 6 本、75 km/h"),
        NagoyaWave2Fact("line.nagoyasubway:T.contract", NagoyaWave2Evidence.VERIFIED, "20.4 km、20 站、尖峰 13 本、日間 6 本、75 km/h"),
        NagoyaWave2Fact("line.nagoyasubway:K.contract", NagoyaWave2Evidence.VERIFIED, "0.8 km、2 站、尖峰 7 本、75 km/h"),
        NagoyaWave2Fact("line.meitetsu:NH.contract", NagoyaWave2Evidence.VERIFIED, "99.8 km、60 站、東段 34 本、西段 28 本、120 km/h"),
        NagoyaWave2Fact("line.meitetsu:NH.sharedSectionKmh", NagoyaWave2Evidence.VERIFIED, "豊橋—平井信號場 JR 共用段 85 km/h"),
        NagoyaWave2Fact("line.meitetsu:IY.contract", NagoyaWave2Evidence.VERIFIED, "26.8 km、17 站、尖峰 11 本、110 km/h"),
        NagoyaWave2Fact("line.jrcentral:CJ.contract", NagoyaWave2Evidence.VERIFIED, "59.9 km、18 站、尖峰 7 本、120 km/h（名古屋—河原田）"),
        NagoyaWave2Fact("line.jrcentral:CG.contract", NagoyaWave2Evidence.VERIFIED, "岐阜—猪谷 189.2 km、全線非電化、岐阜—美濃太田 2 本"),
        NagoyaWave2Fact("constant.hidaDailyRoundTrips", NagoyaWave2Evidence.VERIFIED, "特急ひだ名古屋發每日 10 往返"),
        NagoyaWave2Fact("train.nagoyasubway-6000.dimensions", NagoyaWave2Evidence.VERIFIED, "20,000 × 2,746 × 4,140 mm、4 扉、5 輛、3 弓"),
        NagoyaWave2Fact("train.nagoyasubway-n3000.dimensions", NagoyaWave2Evidence.VERIFIED, "20,000 × 2,746 × 4,067 mm、4 扉、6 輛、3 弓"),
        NagoyaWave2Fact("train.nagoyasubway-7000.widthMm", NagoyaWave2Evidence.VERIFIED, "2,746 mm、4 輛"),
        NagoyaWave2Fact("train.jrcentral-313.widthMm", NagoyaWave2Evidence.VERIFIED, "2,978 mm"),
        NagoyaWave2Fact("train.jrcentral-315.widthMm", NagoyaWave2Evidence.VERIFIED, "2,978 mm"),
        NagoyaWave2Fact("train.jrcentral-hc85.noPantograph", NagoyaWave2Evidence.VERIFIED, "油電混動、無集電弓、4+2 增結"),
        NagoyaWave2Fact("junction.上小田井", NagoyaWave2Evidence.VERIFIED, "鶴舞線—名鐵犬山線直通"),
        NagoyaWave2Fact("junction.赤池", NagoyaWave2Evidence.VERIFIED, "鶴舞線—名鐵豊田線直通"),
        NagoyaWave2Fact("junction.上飯田", NagoyaWave2Evidence.VERIFIED, "上飯田線—名鐵小牧線直通"),
        NagoyaWave2Fact("junction.枇杷島分岐点", NagoyaWave2Evidence.VERIFIED, "名古屋本線—犬山線分岐"),
        NagoyaWave2Fact("junction.岐阜", NagoyaWave2Evidence.VERIFIED, "東海道本線電化區—高山本線非電化區（特急ひだ）"),
        NagoyaWave2Fact("rule.headwayHalfUp", NagoyaWave2Evidence.EXACT_MATH, "班距十分之一分 = (1200 + tph) / (2 × tph)，四捨五入"),
        NagoyaWave2Fact("rule.averageSpacingFloor", NagoyaWave2Evidence.EXACT_MATH, "平均站距公尺 = tenthKm × 100 / (站數 − 1)，捨去"),
        NagoyaWave2Fact("rule.widthOverrun", NagoyaWave2Evidence.EXACT_MATH, "超寬 = 車寬 − 線路車寬上限"),
        NagoyaWave2Fact("line.nagoyasubway:K.offpeakTph", NagoyaWave2Evidence.PENDING_ASSUMPTION, "上飯田線日間班次未取得"),
        NagoyaWave2Fact("line.meitetsu:NH.offpeakTph", NagoyaWave2Evidence.PENDING_ASSUMPTION, "名古屋本線日間班次未取得"),
        NagoyaWave2Fact("line.meitetsu:NH.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("line.meitetsu:NH.stockDimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "2200/3500/3300/3150/9500 系尺寸細節"),
        NagoyaWave2Fact("line.meitetsu:IY.offpeakTph", NagoyaWave2Evidence.PENDING_ASSUMPTION, "犬山線日間班次未取得"),
        NagoyaWave2Fact("line.meitetsu:IY.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("line.meitetsu:IY.tsurumaiDaytimeThrough", NagoyaWave2Evidence.PENDING_ASSUMPTION, "鶴舞線日間直通犬山線有無"),
        NagoyaWave2Fact("line.jrcentral:CJ.offpeakTph", NagoyaWave2Evidence.PENDING_ASSUMPTION, "關西本線日間班次未取得"),
        NagoyaWave2Fact("line.jrcentral:CJ.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "在來線車寬上限採 3,000 mm 遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CJ.allowedCars", NagoyaWave2Evidence.PENDING_ASSUMPTION, "關西本線編成 2/3/4/6 為遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CG.stationCount", NagoyaWave2Evidence.PENDING_ASSUMPTION, "高山本線 JR 東海段站數口徑"),
        NagoyaWave2Fact("line.jrcentral:CG.maxKmh", NagoyaWave2Evidence.PENDING_ASSUMPTION, "高山本線最高營運速度差異"),
        NagoyaWave2Fact("line.jrcentral:CG.offpeakTph", NagoyaWave2Evidence.PENDING_ASSUMPTION, "高山本線日間班次口徑"),
        NagoyaWave2Fact("line.jrcentral:CG.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "在來線車寬上限採 3,000 mm 遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CG.allowedCars", NagoyaWave2Evidence.PENDING_ASSUMPTION, "高山本線編成 2/4/6 為遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CG.terminalCode", NagoyaWave2Evidence.PENDING_ASSUMPTION, "猪谷站號"),
        NagoyaWave2Fact("neighbour.nagoyasubway:HME.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "東山・名城・名港線車寬上限採 2,550 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.kintetsu:E.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "近鐵車寬上限採 2,800 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.kintetsu:E.allowedCars", NagoyaWave2Evidence.PENDING_ASSUMPTION, "近鐵名古屋線編成為遊戲值"),
        NagoyaWave2Fact("neighbour.meitetsu:TT.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.meitetsu:KM.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.jrcentral:CA.maxCarWidthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "在來線車寬上限採 3,000 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.jrcentral:CA.allowedCars", NagoyaWave2Evidence.PENDING_ASSUMPTION, "東海道本線編成為遊戲值"),
        NagoyaWave2Fact("train.nagoyasubway-7000.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-100-200.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬 2,730 mm 為遊戲值（約 2,700–2,740 mm）"),
        NagoyaWave2Fact("train.meitetsu-100-200.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-300.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬 2,740 mm 為遊戲值（約 2,700–2,740 mm）"),
        NagoyaWave2Fact("train.meitetsu-300.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-nh-general.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬約 2,700 mm 為遊戲值"),
        NagoyaWave2Fact("train.meitetsu-nh-general.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-nh-general.formations", NagoyaWave2Evidence.PENDING_ASSUMPTION, "各系編成合併為 2/4/6/8"),
        NagoyaWave2Fact("train.jrcentral-313.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.jrcentral-313.formations", NagoyaWave2Evidence.PENDING_ASSUMPTION, "編成 2/3/4/6 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-315.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.jrcentral-315.formations", NagoyaWave2Evidence.PENDING_ASSUMPTION, "編成 4/8 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-hc85.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬 2,930 mm 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-hc85.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.jrcentral-kiha25.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬 2,930 mm 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-kiha25.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.jrcentral-kiha25.formations", NagoyaWave2Evidence.PENDING_ASSUMPTION, "編成 2 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-kiha75.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬 2,930 mm 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-kiha75.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.jrcentral-kiha75.formations", NagoyaWave2Evidence.PENDING_ASSUMPTION, "編成 2/4 為遊戲值"),
        NagoyaWave2Fact("train.nagoyasubway-n1000.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬 2,546 mm 為遊戲值"),
        NagoyaWave2Fact("train.nagoyasubway-n1000.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.kintetsu-nagoya-commuter.widthMm", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車寬 2,800 mm 為遊戲值"),
        NagoyaWave2Fact("train.kintetsu-nagoya-commuter.dimensions", NagoyaWave2Evidence.PENDING_ASSUMPTION, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.kintetsu-nagoya-commuter.formations", NagoyaWave2Evidence.PENDING_ASSUMPTION, "編成 2/4/6 為遊戲值"),
    )

    /** The ledger's pending rows. */
    val pendingItems: List<NagoyaWave2Fact>
        get() = facts.filter { it.evidence == NagoyaWave2Evidence.PENDING_ASSUMPTION }

    fun isPending(key: String): Boolean =
        facts.any { it.key == key && it.evidence == NagoyaWave2Evidence.PENDING_ASSUMPTION }
}
