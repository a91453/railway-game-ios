package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailAirportApronRegistry as Registry

/**
 * Decision 1568 (ported for decision 1630's advisor): the airside half of an
 * airport that a railway serves, a port of iOS
 * `Sources/GamePresentation/RailAirportApronTurnaroundSpec.swift` (the
 * registry) and `RailAirportApronTurnaroundEngine.swift` (the engine).
 * Three rules, in whole numbers only:
 *
 * 1. Stand wingspan envelopes and the adjacent-stand interlock: two
 *    neighbouring stands whose centres are closer than half the sum of the
 *    two wingspans plus the wing-tip clearance may not both hold the
 *    aircraft they are built for; the neighbour is capped to a smaller code
 *    letter (or blocked), the request waits for the neighbour to push back,
 *    or it is downgraded to a narrow-body fallback.
 * 2. The cross-leg turnaround of one airframe: landing rounded up to the
 *    minute, plus taxi-in, deboarding, cleaning and boarding, is the
 *    earliest push-back of the next leg; a delay carries forward leg by leg,
 *    or a spare airframe takes the rest of the rotation.
 * 3. Curfews and the last airport train: a curfewed city airport refuses a
 *    late departure or diverts a late arrival; a late arrival at a 24-hour
 *    airport may hold the last airport train within a cap that never eats
 *    into the night possession or the first morning train.
 *
 * Units: seconds (`Sec`) on one game clock that runs past 24:00 into the
 * next morning, millimetres (`Mm`), passengers. Every value is a `Long`, as
 * Swift's 64-bit `Int`; division truncates toward zero as Swift's does. No
 * floating point, no randomness, no clock: the same request gives the same
 * verdict and the same text on every platform. Pure Kotlin.
 */

// MARK: - Registry types (RailAirportApronTurnaroundSpec.swift)

/** Where a value comes from (decision 1568). */
enum class RailAirportApronValueSource(val raw: String) {
    /** A unit, an arithmetic boundary or an identity of the rules. */
    EXACT_MATH("exactMath"),

    /** A published standard or maker's figure. */
    PUBLISHED_FIGURE("publishedFigure"),

    /** A representative value still to be tuned. */
    GAME_DEFAULT("gameDefault"),
}

/**
 * The aerodrome reference code letters the contract handles (ICAO Annex 14):
 * C is the narrow-body letter, D, E and F the wide-bodies.
 */
enum class RailAirportApronCode(val raw: String) {
    CODE_C("codeC"),
    CODE_D("codeD"),
    CODE_E("codeE"),
    CODE_F("codeF"),
}

/** Narrow-body (code C) or wide-body (D, E or F): which ground-handling times a turnaround takes. */
enum class RailAirportApronBody(val raw: String) {
    NARROW("narrow"),
    WIDE("wide"),
}

/** A named whole-number constant of the rules. */
data class RailAirportApronConstant(
    val name: String,
    val value: Long,
    val unit: String,
    val source: RailAirportApronValueSource,
)

/** An aircraft type (ICAO type designator) and its wingspan. */
data class RailAirportApronAircraftType(
    val code: String,
    val title: String,
    val wingspanMm: Long,
    val source: RailAirportApronValueSource,
)

/** The ground-handling steps between in-block and push-back. */
data class RailAirportApronTurnSteps(val deboardSec: Long, val cleanSec: Long, val boardSec: Long)

/**
 * The hours a curfewed airport is closed: movements are allowed from
 * [reopenSec] to the cut-off, both included, each day.
 */
data class RailAirportApronCurfew(val departureCutoffSec: Long, val arrivalCutoffSec: Long, val reopenSec: Long)

/** One of the six airports of the contract. */
data class RailAirportApronAirport(
    /** IATA code. */
    val code: String,
    val title: String,
    /** Touchdown to in-block. */
    val taxiInSec: Long,
    val narrow: RailAirportApronTurnSteps,
    val wide: RailAirportApronTurnSteps,
    /** `null` for a 24-hour airport. */
    val curfew: RailAirportApronCurfew?,
    /** Where a flight goes when it cannot land here. */
    val alternate: String,
    /** In-block to the airport station's platform (deplaning, passport control, baggage, walk). */
    val egressSec: Long,
    val source: RailAirportApronValueSource,
)

/** The last train of an airport railway and the night that follows it. */
data class RailAirportApronRailLink(
    val id: String,
    val airport: String,
    val title: String,
    /** The last train's scheduled departure from the airport station. */
    val lastDepartureSec: Long,
    /** The longest the last train may wait. */
    val maxHoldSec: Long,
    /** Airport station to the far terminus. */
    val runSec: Long,
    /** When the night possession (maintenance, track closed) is planned to start. */
    val possessionStartSec: Long,
    /** The first morning train's depot departure; never moved. */
    val firstTrainOutSec: Long,
    val source: RailAirportApronValueSource,
)

/** An aircraft already on a stand. */
data class RailAirportApronOccupant(val typeCode: String, val wingspanMm: Long, val inSec: Long, val outSec: Long)

/** A stand next to the one asked for. */
data class RailAirportApronNeighbor(
    val stand: String,
    /** Centre line to centre line. */
    val centreDistanceMm: Long,
    /** The largest code letter the stand is built for. */
    val envelope: RailAirportApronCode,
    val occupant: RailAirportApronOccupant?,
)

/** A request to put an aircraft on a stand for `[onSec, offSec)`. */
data class RailAirportApronStandRequest(
    val airport: String,
    val stand: String,
    val envelope: RailAirportApronCode,
    val typeCode: String,
    val wingspanMm: Long,
    val onSec: Long,
    val offSec: Long,
    /** The narrow-body that could take the slot instead, if any. */
    val fallbackTypeCode: String?,
    val fallbackWingspanMm: Long?,
    val neighbors: List<RailAirportApronNeighbor>,
)

/** One leg of an airframe's rotation. */
data class RailAirportApronLeg(
    val flight: String,
    val from: String,
    val to: String,
    val scheduledOffSec: Long,
    val scheduledInSec: Long,
    /** Extra airborne or holding time of this leg. */
    val extraDelaySec: Long,
)

/** A spare airframe standing at an airport, ready to board from [readySec]. */
data class RailAirportApronSpare(val tail: String, val typeCode: String, val airport: String, val readySec: Long)

/** One airframe's legs in order, and the delay of its first push-back. */
data class RailAirportApronTurnaroundRequest(
    val tail: String,
    val typeCode: String,
    val initialDelaySec: Long,
    val legs: List<RailAirportApronLeg>,
    val spare: RailAirportApronSpare?,
)

/** A late arrival whose passengers want the last airport train. */
data class RailAirportApronHoldRequest(
    val airport: String,
    val link: String,
    val flight: String,
    val inBlockSec: Long,
    val passengers: Long,
)

/** What a standard case asks the engine. */
sealed class RailAirportApronCaseInput {
    data class Stand(val request: RailAirportApronStandRequest) : RailAirportApronCaseInput()
    data class Turnaround(val request: RailAirportApronTurnaroundRequest) : RailAirportApronCaseInput()
    data class Hold(val request: RailAirportApronHoldRequest) : RailAirportApronCaseInput()
}

/** A scenario: a real airport's situation and the cases that check it. */
data class RailAirportApronScenario(
    val id: String,
    val title: String,
    val airports: List<String>,
    val caseIds: List<String>,
)

/** A standard case: an input and the engine's exact output. */
data class RailAirportApronStandardCase(
    val id: String,
    val scenario: String,
    val input: RailAirportApronCaseInput,
    val expected: String,
)

/** The constants, the six airports, the airport railways, the 12 scenarios and the 16 standard cases (decision 1568). */
object RailAirportApronRegistry {
    const val FORMULA_VERSION = "rail-airport-apron-turnaround-v1"

    const val SECONDS_PER_MINUTE = 60L
    const val SECONDS_PER_DAY = 86_400L
    const val LANDING_ROUNDING_SEC = 60L
    const val CODE_C_MIN_WINGSPAN_MM = 24_000L
    const val CODE_D_MIN_WINGSPAN_MM = 36_000L
    const val CODE_E_MIN_WINGSPAN_MM = 52_000L
    const val CODE_F_MIN_WINGSPAN_MM = 65_000L
    const val CODE_F_LIMIT_WINGSPAN_MM = 80_000L
    const val CODE_C_CLEARANCE_MM = 4_500L
    const val CODE_DEF_CLEARANCE_MM = 7_500L
    const val STAND_DEFER_MAX_SEC = 1_800L
    const val AIRFRAME_SWAP_THRESHOLD_SEC = 5_400L
    const val MIN_HOLD_PASSENGERS = 20L
    const val MINIMUM_POSSESSION_SEC = 14_400L

    private val exactMath = RailAirportApronValueSource.EXACT_MATH
    private val published = RailAirportApronValueSource.PUBLISHED_FIGURE
    private val gameDefault = RailAirportApronValueSource.GAME_DEFAULT

    val constants: List<RailAirportApronConstant> = listOf(
        RailAirportApronConstant("secondsPerMinute", 60, "s", exactMath),
        RailAirportApronConstant("secondsPerDay", 86_400, "s", exactMath),
        RailAirportApronConstant("landingRoundingSec", 60, "s", exactMath),
        RailAirportApronConstant("codeCMinWingspanMm", 24_000, "mm", published),
        RailAirportApronConstant("codeDMinWingspanMm", 36_000, "mm", published),
        RailAirportApronConstant("codeEMinWingspanMm", 52_000, "mm", published),
        RailAirportApronConstant("codeFMinWingspanMm", 65_000, "mm", published),
        RailAirportApronConstant("codeFLimitWingspanMm", 80_000, "mm", published),
        RailAirportApronConstant("codeCClearanceMm", 4_500, "mm", published),
        RailAirportApronConstant("codeDEFClearanceMm", 7_500, "mm", published),
        RailAirportApronConstant("standDeferMaxSec", 1_800, "s", gameDefault),
        RailAirportApronConstant("airframeSwapThresholdSec", 5_400, "s", gameDefault),
        RailAirportApronConstant("minHoldPassengers", 20, "pax", gameDefault),
        RailAirportApronConstant("minimumPossessionSec", 14_400, "s", gameDefault),
    )

    val aircraftTypes: List<RailAirportApronAircraftType> = listOf(
        RailAirportApronAircraftType("A20N", "Airbus A320neo", 35_800, published),
        RailAirportApronAircraftType("B738", "Boeing 737-800", 35_790, published),
        RailAirportApronAircraftType("B763", "Boeing 767-300ER", 47_570, published),
        RailAirportApronAircraftType("A333", "Airbus A330-300", 60_300, published),
        RailAirportApronAircraftType("B789", "Boeing 787-9", 60_120, published),
        RailAirportApronAircraftType("A359", "Airbus A350-900", 64_750, published),
        RailAirportApronAircraftType("B77W", "Boeing 777-300ER", 64_800, published),
        RailAirportApronAircraftType("B748", "Boeing 747-8", 68_400, published),
        RailAirportApronAircraftType("A388", "Airbus A380-800", 79_750, published),
    )

    private fun steps(deboard: Long, clean: Long, board: Long) = RailAirportApronTurnSteps(deboard, clean, board)

    val airports: List<RailAirportApronAirport> = listOf(
        RailAirportApronAirport(
            code = "NGO", title = "中部國際機場", taxiInSec = 300,
            narrow = steps(600, 900, 1_200), wide = steps(900, 1_500, 1_800),
            curfew = null, alternate = "KIX", egressSec = 1_800, source = gameDefault,
        ),
        RailAirportApronAirport(
            code = "KIX", title = "關西國際機場", taxiInSec = 420,
            narrow = steps(600, 900, 1_200), wide = steps(900, 1_800, 1_800),
            curfew = null, alternate = "NGO", egressSec = 2_100, source = gameDefault,
        ),
        RailAirportApronAirport(
            code = "HKG", title = "香港國際機場（赤鱲角）", taxiInSec = 480,
            narrow = steps(600, 1_200, 1_200), wide = steps(900, 1_800, 2_100),
            curfew = null, alternate = "MFM", egressSec = 1_800, source = gameDefault,
        ),
        RailAirportApronAirport(
            code = "TPE", title = "臺灣桃園國際機場", taxiInSec = 360,
            narrow = steps(600, 900, 1_200), wide = steps(900, 1_500, 1_800),
            curfew = null, alternate = "KHH", egressSec = 1_800, source = gameDefault,
        ),
        RailAirportApronAirport(
            code = "TSA", title = "臺北松山機場", taxiInSec = 240,
            narrow = steps(480, 720, 900), wide = steps(600, 1_200, 1_500),
            curfew = RailAirportApronCurfew(departureCutoffSec = 82_800, arrivalCutoffSec = 82_800, reopenSec = 21_600),
            alternate = "TPE", egressSec = 900, source = gameDefault,
        ),
        RailAirportApronAirport(
            code = "FUK", title = "福岡機場", taxiInSec = 300,
            narrow = steps(480, 720, 900), wide = steps(600, 1_200, 1_500),
            curfew = RailAirportApronCurfew(departureCutoffSec = 79_200, arrivalCutoffSec = 79_200, reopenSec = 25_200),
            alternate = "KKJ", egressSec = 600, source = gameDefault,
        ),
    )

    val railLinks: List<RailAirportApronRailLink> = listOf(
        RailAirportApronRailLink(
            id = "NGO-MUSKY", airport = "NGO", title = "名鐵 μ-SKY（中部國際機場—名鐵名古屋）",
            lastDepartureSec = 83_400, maxHoldSec = 600, runSec = 1_740,
            possessionStartSec = 90_000, firstTrainOutSec = 106_200, source = gameDefault,
        ),
        RailAirportApronRailLink(
            id = "KIX-HARUKA", airport = "KIX", title = "JR 特急 Haruka（關西機場—京都）",
            lastDepartureSec = 80_160, maxHoldSec = 900, runSec = 4_800,
            possessionStartSec = 89_400, firstTrainOutSec = 106_200, source = gameDefault,
        ),
        RailAirportApronRailLink(
            id = "KIX-RAPIT", airport = "KIX", title = "南海 Rapi:t（關西機場—難波）",
            lastDepartureSec = 82_800, maxHoldSec = 600, runSec = 2_280,
            possessionStartSec = 90_000, firstTrainOutSec = 104_400, source = gameDefault,
        ),
        RailAirportApronRailLink(
            id = "HKG-AEL", airport = "HKG", title = "港鐵機場快綫（機場—香港）",
            lastDepartureSec = 89_280, maxHoldSec = 900, runSec = 1_440,
            possessionStartSec = 91_200, firstTrainOutSec = 105_600, source = gameDefault,
        ),
        RailAirportApronRailLink(
            id = "TPE-AMRT", airport = "TPE", title = "桃園機場捷運（機場第二航廈—台北車站）",
            lastDepartureSec = 84_900, maxHoldSec = 900, runSec = 2_340,
            possessionStartSec = 88_200, firstTrainOutSec = 104_400, source = gameDefault,
        ),
    )

    val scenarios: List<RailAirportApronScenario> = listOf(
        RailAirportApronScenario("S01", "HKG 赤鱲角 A380 進 Code F 位，鄰 E 位暫降為 Code C", listOf("HKG"), listOf("C01")),
        RailAirportApronScenario("S02", "KIX 關西 777-300ER 等鄰位 787-9 後推再入位（讓渡）", listOf("KIX"), listOf("C02")),
        RailAirportApronScenario("S03", "TPE 桃園 A350 鄰位衝突過久，降階改派 A320neo", listOf("TPE"), listOf("C03")),
        RailAirportApronScenario("S04", "NGO 中部窄體與鄰位 787-9 共存並限縮鄰位包絡", listOf("NGO"), listOf("C04")),
        RailAirportApronScenario("S05", "TPE→NGO→TPE→HKG 同機三腿延誤推遲", listOf("TPE", "NGO", "HKG"), listOf("C05")),
        RailAirportApronScenario("S06", "HKG→TPE 延誤過門檻，TPE 備用機接手後兩腿", listOf("HKG", "TPE", "KIX"), listOf("C06")),
        RailAirportApronScenario("S07", "TSA 松山宵禁：晚到班機轉降 TPE", listOf("FUK", "TSA", "TPE"), listOf("C07")),
        RailAirportApronScenario("S08", "FUK 福岡宵禁離場閘門：回程取消", listOf("TPE", "FUK"), listOf("C08")),
        RailAirportApronScenario("S09", "NGO 名鐵 μ-SKY 末班保留放行", listOf("NGO"), listOf("C09")),
        RailAirportApronScenario("S10", "KIX Haruka 超過保留上限照常開出，Rapi:t 短保留", listOf("KIX"), listOf("C10", "C11")),
        RailAirportApronScenario("S11", "HKG 機場快綫撞夜間封鎖不保留，TPE 機捷保留到上限", listOf("HKG", "TPE"), listOf("C12", "C13")),
        RailAirportApronScenario("S12", "非法負時間、非法負翼展、同機同時刻雙腿佔用", listOf("TPE", "NGO"), listOf("C14", "C15", "C16")),
    )

    private fun occupant(type: String, span: Long, inSec: Long, outSec: Long) =
        RailAirportApronOccupant(type, span, inSec, outSec)

    private fun neighbor(stand: String, distance: Long, envelope: RailAirportApronCode, occupant: RailAirportApronOccupant? = null) =
        RailAirportApronNeighbor(stand, distance, envelope, occupant)

    private fun leg(flight: String, from: String, to: String, off: Long, on: Long, extra: Long) =
        RailAirportApronLeg(flight, from, to, off, on, extra)

    private val codeC = RailAirportApronCode.CODE_C
    private val codeE = RailAirportApronCode.CODE_E
    private val codeF = RailAirportApronCode.CODE_F

    val cases: List<RailAirportApronStandardCase> = listOf(
        RailAirportApronStandardCase(
            "C01", "S01",
            RailAirportApronCaseInput.Stand(
                RailAirportApronStandRequest(
                    airport = "HKG", stand = "W1", envelope = codeF, typeCode = "A388", wingspanMm = 79_750,
                    onSec = 36_000, offSec = 46_800, fallbackTypeCode = null, fallbackWingspanMm = null,
                    neighbors = listOf(
                        neighbor("W2", 62_000, codeE),
                        neighbor("W0", 90_000, codeF, occupant("B77W", 64_800, 32_400, 43_200)),
                    ),
                ),
            ),
            "HKG assigned A388@W1 on=10:00 off=13:00 locks=W2:cap=codeC/29250",
        ),
        RailAirportApronStandardCase(
            "C02", "S02",
            RailAirportApronCaseInput.Stand(
                RailAirportApronStandRequest(
                    airport = "KIX", stand = "13", envelope = codeE, typeCode = "B77W", wingspanMm = 64_800,
                    onSec = 64_800, offSec = 73_800, fallbackTypeCode = null, fallbackWingspanMm = null,
                    neighbors = listOf(
                        neighbor("12", 60_000, codeE, occupant("B789", 60_120, 59_400, 66_000)),
                        neighbor("14", 65_000, codeC),
                    ),
                ),
            ),
            "KIX deferred B77W@13 on=18:20 off=20:50 wait=+1200s after=12 locks=12:cap=codeD/40200",
        ),
        RailAirportApronStandardCase(
            "C03", "S03",
            RailAirportApronCaseInput.Stand(
                RailAirportApronStandRequest(
                    airport = "TPE", stand = "C5", envelope = codeE, typeCode = "A359", wingspanMm = 64_750,
                    onSec = 32_400, offSec = 43_200, fallbackTypeCode = "A20N", fallbackWingspanMm = 35_800,
                    neighbors = listOf(
                        neighbor("C4", 58_000, codeE, occupant("B77W", 64_800, 27_000, 39_600)),
                        neighbor("C6", 45_000, codeC),
                    ),
                ),
            ),
            "TPE downgrade->A20N@C5 reason=neighborConflict(C4) on=09:00 off=12:00 locks=none",
        ),
        RailAirportApronStandardCase(
            "C04", "S04",
            RailAirportApronCaseInput.Stand(
                RailAirportApronStandRequest(
                    airport = "NGO", stand = "21", envelope = codeC, typeCode = "A20N", wingspanMm = 35_800,
                    onSec = 25_200, offSec = 28_800, fallbackTypeCode = null, fallbackWingspanMm = null,
                    neighbors = listOf(
                        neighbor("22", 56_000, codeE, occupant("B789", 60_120, 23_400, 32_400)),
                        neighbor("20", 42_000, codeC),
                    ),
                ),
            ),
            "NGO assigned A20N@21 on=07:00 off=08:00 locks=22:cap=codeE/61200",
        ),
        RailAirportApronStandardCase(
            "C05", "S05",
            RailAirportApronCaseInput.Turnaround(
                RailAirportApronTurnaroundRequest(
                    tail = "B-99101", typeCode = "A333", initialDelaySec = 2_400,
                    legs = listOf(
                        leg("AL101", "TPE", "NGO", 28_800, 39_600, 0),
                        leg("AL102", "NGO", "TPE", 45_000, 57_000, 90),
                        leg("AL103", "TPE", "HKG", 61_200, 68_400, 0),
                    ),
                    spare = null,
                ),
            ),
            "B-99101 A333 | AL101 TPE-NGO off=08:40 land=11:35 in=11:40 ready=12:50 delay=+2400s | AL102 NGO-TPE off=12:50 land=16:06 in=16:12 ready=17:22 delay=+1200s | AL103 TPE-HKG off=17:22 land=19:14 in=19:22 ready=20:42 delay=+1320s",
        ),
        RailAirportApronStandardCase(
            "C06", "S06",
            RailAirportApronCaseInput.Turnaround(
                RailAirportApronTurnaroundRequest(
                    tail = "B-99202", typeCode = "A20N", initialDelaySec = 7_200,
                    legs = listOf(
                        leg("AL201", "HKG", "TPE", 25_200, 31_500, 0),
                        leg("AL202", "TPE", "HKG", 34_200, 40_800, 0),
                        leg("AL203", "HKG", "KIX", 45_000, 58_800, 0),
                    ),
                    spare = RailAirportApronSpare(tail = "B-99209", typeCode = "A20N", airport = "TPE", readySec = 32_400),
                ),
            ),
            "B-99202 A20N | AL201 HKG-TPE off=09:00 land=10:39 in=10:45 ready=11:30 delay=+7200s | AL202 TPE-HKG swap->B-99209 off=09:30 land=11:12 in=11:20 ready=12:10 delay=+0s | AL203 HKG-KIX off=12:30 land=16:13 in=16:20 ready=17:05 delay=+0s",
        ),
        RailAirportApronStandardCase(
            "C07", "S07",
            RailAirportApronCaseInput.Turnaround(
                RailAirportApronTurnaroundRequest(
                    tail = "B-99303", typeCode = "A20N", initialDelaySec = 1_800,
                    legs = listOf(
                        leg("AL303", "FUK", "TSA", 72_900, 81_600, 0),
                        leg("AL304", "TSA", "FUK", 113_400, 121_800, 0),
                    ),
                    spare = null,
                ),
            ),
            "B-99303 A20N | AL303 FUK-TSA off=20:45 land=23:06 divert->TPE delay=+1800s | AL304 cancelled",
        ),
        RailAirportApronStandardCase(
            "C08", "S08",
            RailAirportApronCaseInput.Turnaround(
                RailAirportApronTurnaroundRequest(
                    tail = "B-99404", typeCode = "B738", initialDelaySec = 0,
                    legs = listOf(
                        leg("AL401", "TPE", "FUK", 63_000, 72_300, 5_400),
                        leg("AL402", "FUK", "TPE", 75_600, 83_400, 0),
                    ),
                    spare = null,
                ),
            ),
            "B-99404 B738 | AL401 TPE-FUK off=17:30 land=21:30 in=21:35 ready=22:10 delay=+0s | AL402 FUK-TPE curfewCancel off=22:10 cutoff=22:00",
        ),
        RailAirportApronStandardCase(
            "C09", "S09",
            RailAirportApronCaseInput.Hold(RailAirportApronHoldRequest("NGO", "NGO-MUSKY", "AL710", 82_080, 64)),
            "NGO AL710 hold NGO-MUSKY +480s depart=23:18 clear=23:47 possession=25:00-29:30(16200s)",
        ),
        RailAirportApronStandardCase(
            "C10", "S10",
            RailAirportApronCaseInput.Hold(RailAirportApronHoldRequest("KIX", "KIX-HARUKA", "AL720", 80_820, 95)),
            "KIX AL720 released KIX-HARUKA reason=exceedsMaxHold need=+2760s cap=900s",
        ),
        RailAirportApronStandardCase(
            "C11", "S10",
            RailAirportApronCaseInput.Hold(RailAirportApronHoldRequest("KIX", "KIX-RAPIT", "AL720", 80_820, 95)),
            "KIX AL720 hold KIX-RAPIT +120s depart=23:02 clear=23:40 possession=25:00-29:00(14400s)",
        ),
        RailAirportApronStandardCase(
            "C12", "S11",
            RailAirportApronCaseInput.Hold(RailAirportApronHoldRequest("HKG", "HKG-AEL", "AL730", 88_080, 180)),
            "HKG AL730 released HKG-AEL reason=possessionClash need=+600s possession=14280s<14400s",
        ),
        RailAirportApronStandardCase(
            "C13", "S11",
            RailAirportApronCaseInput.Hold(RailAirportApronHoldRequest("TPE", "TPE-AMRT", "AL740", 84_000, 120)),
            "TPE AL740 hold TPE-AMRT +900s depart=23:50 clear=24:29 possession=24:30-29:00(16200s)",
        ),
        RailAirportApronStandardCase(
            "C14", "S12",
            RailAirportApronCaseInput.Turnaround(
                RailAirportApronTurnaroundRequest(
                    tail = "B-99505", typeCode = "A20N", initialDelaySec = -600,
                    legs = listOf(leg("AL501", "TPE", "NGO", 28_800, 39_600, 0)),
                    spare = null,
                ),
            ),
            "B-99505 A20N rejected reason=negativeTime",
        ),
        RailAirportApronStandardCase(
            "C15", "S12",
            RailAirportApronCaseInput.Stand(
                RailAirportApronStandRequest(
                    airport = "TPE", stand = "C5", envelope = codeE, typeCode = "B77W", wingspanMm = -64_800,
                    onSec = 32_400, offSec = 43_200, fallbackTypeCode = null, fallbackWingspanMm = null,
                    neighbors = listOf(neighbor("C6", 45_000, codeC)),
                ),
            ),
            "TPE rejected B77W@C5 reason=nonPositiveLength",
        ),
        RailAirportApronStandardCase(
            "C16", "S12",
            RailAirportApronCaseInput.Turnaround(
                RailAirportApronTurnaroundRequest(
                    tail = "B-99606", typeCode = "B789", initialDelaySec = 0,
                    legs = listOf(
                        leg("AL601", "TPE", "NGO", 28_800, 39_600, 0),
                        leg("AL602", "NGO", "TPE", 37_800, 49_200, 0),
                    ),
                    spare = null,
                ),
            ),
            "B-99606 B789 rejected reason=airframeDoubleBooked(AL602)",
        ),
    )

    /** Every `gameDefault` value, as the audit's `--pending` prints it. */
    val pendingAssumptions: List<String> = listOf(
        "constant.standDeferMaxSec",
        "constant.airframeSwapThresholdSec",
        "constant.minHoldPassengers",
        "constant.minimumPossessionSec",
        "airport.NGO",
        "airport.KIX",
        "airport.HKG",
        "airport.TPE",
        "airport.TSA",
        "airport.FUK",
        "link.NGO-MUSKY",
        "link.KIX-HARUKA",
        "link.KIX-RAPIT",
        "link.HKG-AEL",
        "link.TPE-AMRT",
    )

    fun aircraftType(code: String): RailAirportApronAircraftType? = aircraftTypes.firstOrNull { it.code == code }

    fun airport(code: String): RailAirportApronAirport? = airports.firstOrNull { it.code == code }

    fun railLink(id: String): RailAirportApronRailLink? = railLinks.firstOrNull { it.id == id }
}

// MARK: - Verdict types (RailAirportApronTurnaroundEngine.swift)

/** What the interlock does to a neighbouring stand while a request holds its own stand. */
sealed class RailAirportApronLock {
    /** The neighbour's own envelope already clears the request. */
    data object Clear : RailAirportApronLock()

    /** The neighbour takes nothing wider than this many millimetres. */
    data class Cap(val mm: Long) : RailAirportApronLock()

    /** The neighbour takes nothing at all (not even code C clears). */
    data object Blocked : RailAirportApronLock()
}

/** The outcome of a stand request. */
enum class RailAirportApronStandOutcome(val raw: String) {
    ASSIGNED("assigned"),
    DEFERRED("deferred"),
    DOWNGRADE("downgrade"),
    REJECTED("rejected"),
}

/** One neighbour's lock. */
data class RailAirportApronStandLock(val stand: String, val lock: RailAirportApronLock)

/** A stand request's verdict. */
data class RailAirportApronStandVerdict(
    val outcome: RailAirportApronStandOutcome,
    /** The type that takes the stand (the fallback after a downgrade). */
    val typeCode: String,
    val wingspanMm: Long,
    val onSec: Long,
    val offSec: Long,
    val waitSec: Long,
    /** The occupied neighbours the request waited for or clashed with. */
    val blockingStands: List<String>,
    val locks: List<RailAirportApronStandLock>,
    val reason: String?,
    val text: String,
)

/** How a leg of a rotation ended. */
enum class RailAirportApronLegStatus(val raw: String) {
    FLOWN("flown"),
    DIVERTED("diverted"),
    CURFEW_CANCEL("curfewCancel"),
    CANCELLED("cancelled"),
}

/** One leg as the engine flew it. */
data class RailAirportApronLegResult(
    val flight: String,
    val status: RailAirportApronLegStatus,
    val tail: String,
    val offSec: Long,
    val landSec: Long,
    val inSec: Long,
    /** `turnReadySec`: in-block plus deboarding, cleaning and boarding. */
    val readySec: Long,
    val delaySec: Long,
)

/** A rotation's verdict. */
data class RailAirportApronTurnaroundVerdict(
    val rejectedReason: String?,
    val legs: List<RailAirportApronLegResult>,
    val text: String,
)

/** What happens to the last airport train. */
enum class RailAirportApronHoldOutcome(val raw: String) {
    ON_TIME("onTime"),
    HOLD("hold"),
    RELEASED("released"),
    REJECTED("rejected"),
}

/** A last-train hold verdict. */
data class RailAirportApronHoldVerdict(
    val outcome: RailAirportApronHoldOutcome,
    val holdSec: Long,
    val departSec: Long,
    val clearSec: Long,
    val possessionStartSec: Long,
    val possessionSec: Long,
    val text: String,
)

// MARK: - Engine

object RailAirportApronTurnaroundEngine {
    // MARK: Arithmetic

    /** Division rounding up, for a non-negative numerator and a positive denominator. */
    fun ceilDiv(numerator: Long, denominator: Long): Long = (numerator + denominator - 1) / denominator

    /** `HH:MM`, or `HH:MM:SS` when the second is not whole; hours run past 24 into the next morning. */
    fun clock(sec: Long): String {
        val hours = sec / 3_600
        val minutes = (sec % 3_600) / 60
        val seconds = sec % 60
        val base = pad(hours) + ":" + pad(minutes)
        return if (seconds == 0L) base else base + ":" + pad(seconds)
    }

    private fun pad(value: Long): String = if (value < 10) "0$value" else value.toString()

    // MARK: 1. Wingspan envelopes and the adjacent-stand interlock

    /** The code letter of a wingspan; `null` outside code C to F. */
    fun code(forWingspanMm: Long): RailAirportApronCode? {
        val span = forWingspanMm
        if (span < Registry.CODE_C_MIN_WINGSPAN_MM || span >= Registry.CODE_F_LIMIT_WINGSPAN_MM) return null
        if (span < Registry.CODE_D_MIN_WINGSPAN_MM) return RailAirportApronCode.CODE_C
        if (span < Registry.CODE_E_MIN_WINGSPAN_MM) return RailAirportApronCode.CODE_D
        if (span < Registry.CODE_F_MIN_WINGSPAN_MM) return RailAirportApronCode.CODE_E
        return RailAirportApronCode.CODE_F
    }

    /** The widest wingspan (inclusive) a stand of [code] takes. */
    fun envelopeMaxMm(code: RailAirportApronCode): Long = when (code) {
        RailAirportApronCode.CODE_C -> Registry.CODE_D_MIN_WINGSPAN_MM - 1
        RailAirportApronCode.CODE_D -> Registry.CODE_E_MIN_WINGSPAN_MM - 1
        RailAirportApronCode.CODE_E -> Registry.CODE_F_MIN_WINGSPAN_MM - 1
        RailAirportApronCode.CODE_F -> Registry.CODE_F_LIMIT_WINGSPAN_MM - 1
    }

    fun body(forWingspanMm: Long): RailAirportApronBody =
        if (forWingspanMm < Registry.CODE_D_MIN_WINGSPAN_MM) RailAirportApronBody.NARROW else RailAirportApronBody.WIDE

    /** ICAO's wing-tip clearance at a stand for an aircraft of this span. */
    fun clearanceMm(forWingspanMm: Long): Long =
        if (forWingspanMm < Registry.CODE_D_MIN_WINGSPAN_MM) Registry.CODE_C_CLEARANCE_MM else Registry.CODE_DEF_CLEARANCE_MM

    /** Two aircraft keep the wider of their two clearances. */
    fun pairClearanceMm(a: Long, b: Long): Long = maxOf(clearanceMm(a), clearanceMm(b))

    /**
     * `exactMath`: the least centre distance two stands need, half the sum of
     * the spans (rounded up to the millimetre) plus the clearance.
     */
    fun requiredCentreDistanceMm(a: Long, b: Long): Long = ceilDiv(a + b, 2) + pairClearanceMm(a, b)

    /**
     * `exactMath`: whether two aircraft on stands [distanceMm] apart touch the
     * clearance: `2 × D < Sa + Sb + 2 × m`, which for whole millimetres is
     * the same as `D < ceil((Sa + Sb) / 2) + m`.
     */
    fun conflicts(distanceMm: Long, a: Long, b: Long): Boolean = 2 * distanceMm < a + b + 2 * pairClearanceMm(a, b)

    /** What a neighbour [distanceMm] away, built for [envelope], may take while an aircraft of [requestMm] stands next to it. */
    fun lock(distanceMm: Long, requestMm: Long, envelope: RailAirportApronCode): RailAirportApronLock {
        val distance = distanceMm
        val span = requestMm
        val widest = envelopeMaxMm(envelope)
        if (!conflicts(distance, span, widest)) return RailAirportApronLock.Clear
        val wide = 2 * distance - span - 2 * Registry.CODE_DEF_CLEARANCE_MM
        if (wide >= Registry.CODE_D_MIN_WINGSPAN_MM) return RailAirportApronLock.Cap(minOf(wide, widest))
        val narrow = minOf(Registry.CODE_D_MIN_WINGSPAN_MM - 1, 2 * distance - span - 2 * clearanceMm(span))
        return if (narrow >= Registry.CODE_C_MIN_WINGSPAN_MM) RailAirportApronLock.Cap(narrow) else RailAirportApronLock.Blocked
    }

    /** The occupied neighbours whose aircraft clash with [span] during `[on, off)`. */
    fun clashes(neighbors: List<RailAirportApronNeighbor>, span: Long, on: Long, off: Long): List<RailAirportApronNeighbor> =
        neighbors.filter { neighbor ->
            val occupant = neighbor.occupant ?: return@filter false
            occupant.inSec < off && on < occupant.outSec &&
                conflicts(neighbor.centreDistanceMm, span, occupant.wingspanMm)
        }

    fun standLock(request: RailAirportApronStandRequest): RailAirportApronStandVerdict {
        val head = request.airport + " "
        fun rejected(reason: String) = RailAirportApronStandVerdict(
            outcome = RailAirportApronStandOutcome.REJECTED, typeCode = request.typeCode, wingspanMm = request.wingspanMm,
            onSec = request.onSec, offSec = request.offSec, waitSec = 0, blockingStands = emptyList(), locks = emptyList(),
            reason = reason, text = head + "rejected " + request.typeCode + "@" + request.stand + " reason=" + reason,
        )
        val occupants = request.neighbors.mapNotNull { it.occupant }
        if (request.onSec < 0 || request.offSec < 0 || occupants.any { o -> o.inSec < 0 || o.outSec < 0 }) {
            return rejected("negativeTime")
        }
        if (request.wingspanMm <= 0 || (request.fallbackWingspanMm ?: 1L) <= 0 ||
            request.neighbors.any { n -> n.centreDistanceMm <= 0 } ||
            occupants.any { o -> o.wingspanMm <= 0 }
        ) {
            return rejected("nonPositiveLength")
        }
        if (request.offSec <= request.onSec || occupants.any { o -> o.outSec <= o.inSec }) {
            return rejected("emptyWindow")
        }
        val spans = listOf(request.wingspanMm) + listOfNotNull(request.fallbackWingspanMm) + occupants.map { it.wingspanMm }
        if (spans.any { span -> code(span) == null }) {
            return rejected("outsideCodeCtoF")
        }

        fun locks(span: Long): List<RailAirportApronStandLock> = request.neighbors.mapNotNull { neighbor ->
            val found = lock(neighbor.centreDistanceMm, span, neighbor.envelope)
            if (found == RailAirportApronLock.Clear) null else RailAirportApronStandLock(neighbor.stand, found)
        }
        fun lockText(locks: List<RailAirportApronStandLock>): String {
            if (locks.isEmpty()) return "none"
            return locks.joinToString(",") { item ->
                when (val lock = item.lock) {
                    is RailAirportApronLock.Cap -> item.stand + ":cap=" + (code(lock.mm)?.raw ?: "?") + "/" + lock.mm
                    RailAirportApronLock.Blocked -> item.stand + ":blocked"
                    RailAirportApronLock.Clear -> item.stand + ":clear"
                }
            }
        }

        val envelopeFits = request.wingspanMm <= envelopeMaxMm(request.envelope)
        val firstClashes = clashes(request.neighbors, request.wingspanMm, request.onSec, request.offSec)
        var reason = "standEnvelope"
        if (envelopeFits) {
            val duration = request.offSec - request.onSec
            var start = request.onSec
            val waitedFor = mutableListOf<String>()
            var settled = false
            while (start - request.onSec <= Registry.STAND_DEFER_MAX_SEC) {
                val found = clashes(request.neighbors, request.wingspanMm, start, start + duration)
                if (found.isEmpty()) {
                    settled = true
                    break
                }
                for (neighbor in found) if (!waitedFor.contains(neighbor.stand)) waitedFor.add(neighbor.stand)
                start = found.mapNotNull { it.occupant?.outSec }.maxOrNull() ?: start
            }
            if (settled) {
                val wait = start - request.onSec
                val given = locks(request.wingspanMm)
                val window = "on=" + clock(start) + " off=" + clock(start + duration)
                val text = if (wait == 0L) {
                    head + "assigned " + request.typeCode + "@" + request.stand + " " + window + " locks=" + lockText(given)
                } else {
                    head + "deferred " + request.typeCode + "@" + request.stand + " " + window + " wait=+" + wait +
                        "s after=" + waitedFor.joinToString(",") + " locks=" + lockText(given)
                }
                return RailAirportApronStandVerdict(
                    outcome = if (wait == 0L) RailAirportApronStandOutcome.ASSIGNED else RailAirportApronStandOutcome.DEFERRED,
                    typeCode = request.typeCode, wingspanMm = request.wingspanMm, onSec = start, offSec = start + duration,
                    waitSec = wait, blockingStands = waitedFor.toList(), locks = given, reason = null, text = text,
                )
            }
            reason = "neighborConflict(" + firstClashes.joinToString(",") { it.stand } + ")"
        }
        val fallbackCode = request.fallbackTypeCode
        val fallbackSpan = request.fallbackWingspanMm
        if (fallbackCode != null && fallbackSpan != null &&
            fallbackSpan <= envelopeMaxMm(request.envelope) &&
            clashes(request.neighbors, fallbackSpan, request.onSec, request.offSec).isEmpty()
        ) {
            val given = locks(fallbackSpan)
            return RailAirportApronStandVerdict(
                outcome = RailAirportApronStandOutcome.DOWNGRADE, typeCode = fallbackCode, wingspanMm = fallbackSpan,
                onSec = request.onSec, offSec = request.offSec, waitSec = 0, blockingStands = firstClashes.map { it.stand },
                locks = given, reason = reason,
                text = head + "downgrade->" + fallbackCode + "@" + request.stand + " reason=" + reason + " on=" +
                    clock(request.onSec) + " off=" + clock(request.offSec) + " locks=" + lockText(given),
            )
        }
        return rejected(reason)
    }

    // MARK: 2. Cross-leg airframe turnaround

    /** `exactMath`: the landing second rounded up to the whole minute. */
    fun roundedLanding(sec: Long): Long = ceilDiv(sec, Registry.LANDING_ROUNDING_SEC) * Registry.LANDING_ROUNDING_SEC

    fun steps(airport: RailAirportApronAirport, body: RailAirportApronBody): RailAirportApronTurnSteps =
        if (body == RailAirportApronBody.NARROW) airport.narrow else airport.wide

    /** The least ground time from in-block to push-back. */
    fun groundSec(airport: RailAirportApronAirport, body: RailAirportApronBody): Long {
        val steps = steps(airport, body)
        return steps.deboardSec + steps.cleanSec + steps.boardSec
    }

    /** Whether movements are allowed at [sec] (no curfew, or between the reopening and the cut-off, both included). */
    fun open(curfew: RailAirportApronCurfew?, cutoff: (RailAirportApronCurfew) -> Long, sec: Long): Boolean {
        if (curfew == null) return true
        val day = sec % Registry.SECONDS_PER_DAY
        return curfew.reopenSec <= day && day <= cutoff(curfew)
    }

    fun turnaround(request: RailAirportApronTurnaroundRequest): RailAirportApronTurnaroundVerdict {
        val head = request.tail + " " + request.typeCode
        fun rejected(reason: String) =
            RailAirportApronTurnaroundVerdict(rejectedReason = reason, legs = emptyList(), text = "$head rejected reason=$reason")
        val legs = request.legs
        if (request.initialDelaySec < 0 || (request.spare?.readySec ?: 0L) < 0 ||
            legs.any { leg -> leg.scheduledOffSec < 0 || leg.scheduledInSec < 0 || leg.extraDelaySec < 0 }
        ) {
            return rejected("negativeTime")
        }
        val type = Registry.aircraftType(request.typeCode)
        val spareKnown = request.spare?.let { spare ->
            Registry.aircraftType(spare.typeCode) != null && Registry.airport(spare.airport) != null
        } ?: true
        if (legs.isEmpty() || type == null ||
            !legs.all { leg -> Registry.airport(leg.from) != null && Registry.airport(leg.to) != null } ||
            !spareKnown
        ) {
            return rejected("unknownCode")
        }
        for (index in 1 until legs.size) {
            if (legs[index].from != legs[index - 1].to) return rejected("brokenChain(" + legs[index].flight + ")")
        }
        for (index in 1 until legs.size) {
            if (legs[index].scheduledOffSec < legs[index - 1].scheduledInSec) {
                return rejected("airframeDoubleBooked(" + legs[index].flight + ")")
            }
        }
        for (leg in legs) {
            val destination = Registry.airport(leg.to)!!
            if (leg.scheduledInSec - destination.taxiInSec <= leg.scheduledOffSec) {
                return rejected("impossibleBlockTime(" + leg.flight + ")")
            }
        }

        val results = mutableListOf<RailAirportApronLegResult>()
        val parts = mutableListOf(head)
        var tail = request.tail
        var currentBody = body(type.wingspanMm)
        var swapped = false
        var previousReady = 0L
        var ended = false
        for ((index, leg) in legs.withIndex()) {
            val route = leg.flight + " " + leg.from + "-" + leg.to
            if (ended) {
                results.add(
                    RailAirportApronLegResult(leg.flight, RailAirportApronLegStatus.CANCELLED, tail, 0, 0, 0, 0, 0),
                )
                parts.add(leg.flight + " cancelled")
                continue
            }
            val origin = Registry.airport(leg.from)!!
            val destination = Registry.airport(leg.to)!!
            var off = if (index == 0) leg.scheduledOffSec + request.initialDelaySec else maxOf(leg.scheduledOffSec, previousReady)
            var swapNote = ""
            val spare = request.spare
            if (index > 0 && !swapped && spare != null && spare.airport == leg.from &&
                off - leg.scheduledOffSec > Registry.AIRFRAME_SWAP_THRESHOLD_SEC
            ) {
                val spareBody = body(Registry.aircraftType(spare.typeCode)!!.wingspanMm)
                val spareOff = maxOf(leg.scheduledOffSec, spare.readySec + steps(origin, spareBody).boardSec)
                if (spareOff < off) {
                    off = spareOff
                    tail = spare.tail
                    currentBody = spareBody
                    swapped = true
                    swapNote = " swap->" + spare.tail
                }
            }
            val delay = off - leg.scheduledOffSec
            if (!open(origin.curfew, { curfew -> curfew.departureCutoffSec }, off)) {
                results.add(
                    RailAirportApronLegResult(leg.flight, RailAirportApronLegStatus.CURFEW_CANCEL, tail, off, 0, 0, 0, delay),
                )
                parts.add(route + " curfewCancel off=" + clock(off) + " cutoff=" + clock(origin.curfew!!.departureCutoffSec))
                ended = true
                continue
            }
            val airborne = leg.scheduledInSec - destination.taxiInSec - leg.scheduledOffSec
            val land = roundedLanding(off + airborne + leg.extraDelaySec)
            if (!open(destination.curfew, { curfew -> curfew.arrivalCutoffSec }, land)) {
                results.add(
                    RailAirportApronLegResult(leg.flight, RailAirportApronLegStatus.DIVERTED, tail, off, land, 0, 0, delay),
                )
                parts.add(
                    route + swapNote + " off=" + clock(off) + " land=" + clock(land) + " divert->" +
                        destination.alternate + " delay=+" + delay + "s",
                )
                ended = true
                continue
            }
            val inBlock = land + destination.taxiInSec
            val ready = inBlock + groundSec(destination, currentBody)
            results.add(
                RailAirportApronLegResult(leg.flight, RailAirportApronLegStatus.FLOWN, tail, off, land, inBlock, ready, delay),
            )
            parts.add(
                route + swapNote + " off=" + clock(off) + " land=" + clock(land) + " in=" + clock(inBlock) +
                    " ready=" + clock(ready) + " delay=+" + delay + "s",
            )
            previousReady = ready
        }
        return RailAirportApronTurnaroundVerdict(rejectedReason = null, legs = results.toList(), text = parts.joinToString(" | "))
    }

    // MARK: 3. Curfew and the last airport train

    fun lastTrainHold(request: RailAirportApronHoldRequest): RailAirportApronHoldVerdict {
        val head = request.airport + " " + request.flight + " "
        fun verdict(
            outcome: RailAirportApronHoldOutcome,
            text: String,
            hold: Long = 0,
            depart: Long = 0,
            clear: Long = 0,
            start: Long = 0,
            length: Long = 0,
        ) = RailAirportApronHoldVerdict(outcome, hold, depart, clear, start, length, head + text)
        if (request.inBlockSec < 0) return verdict(RailAirportApronHoldOutcome.REJECTED, "rejected reason=negativeTime")
        if (request.passengers < 0) return verdict(RailAirportApronHoldOutcome.REJECTED, "rejected reason=negativeCount")
        val link = Registry.railLink(request.link)
        val airport = Registry.airport(request.airport)
        if (link == null || airport == null) {
            return verdict(RailAirportApronHoldOutcome.REJECTED, "rejected reason=unknownLink")
        }
        if (link.airport != airport.code) {
            return verdict(RailAirportApronHoldOutcome.REJECTED, "rejected reason=linkAirportMismatch")
        }
        val need = request.inBlockSec + airport.egressSec
        if (need <= link.lastDepartureSec) {
            return verdict(
                RailAirportApronHoldOutcome.ON_TIME,
                "onTime " + link.id + " need=" + clock(need) + " last=" + clock(link.lastDepartureSec),
                depart = link.lastDepartureSec, clear = link.lastDepartureSec + link.runSec,
                start = link.possessionStartSec, length = link.firstTrainOutSec - link.possessionStartSec,
            )
        }
        val hold = need - link.lastDepartureSec
        val released = "released " + link.id + " reason="
        if (request.passengers < Registry.MIN_HOLD_PASSENGERS) {
            return verdict(
                RailAirportApronHoldOutcome.RELEASED,
                released + "belowThreshold passengers=" + request.passengers + "<" + Registry.MIN_HOLD_PASSENGERS,
                depart = link.lastDepartureSec,
            )
        }
        if (hold > link.maxHoldSec) {
            return verdict(
                RailAirportApronHoldOutcome.RELEASED,
                released + "exceedsMaxHold need=+" + hold + "s cap=" + link.maxHoldSec + "s",
                depart = link.lastDepartureSec,
            )
        }
        val depart = link.lastDepartureSec + hold
        val clear = depart + link.runSec
        val start = maxOf(link.possessionStartSec, clear)
        val length = link.firstTrainOutSec - start
        if (length < Registry.MINIMUM_POSSESSION_SEC) {
            return verdict(
                RailAirportApronHoldOutcome.RELEASED,
                released + "possessionClash need=+" + hold + "s possession=" + length + "s<" + Registry.MINIMUM_POSSESSION_SEC + "s",
                depart = link.lastDepartureSec,
            )
        }
        return verdict(
            RailAirportApronHoldOutcome.HOLD,
            "hold " + link.id + " +" + hold + "s depart=" + clock(depart) + " clear=" + clock(clear) +
                " possession=" + clock(start) + "-" + clock(link.firstTrainOutSec) + "(" + length + "s)",
            hold = hold, depart = depart, clear = clear, start = start, length = length,
        )
    }

    // MARK: Standard cases

    fun evaluate(input: RailAirportApronCaseInput): String = when (input) {
        is RailAirportApronCaseInput.Stand -> standLock(input.request).text
        is RailAirportApronCaseInput.Turnaround -> turnaround(input.request).text
        is RailAirportApronCaseInput.Hold -> lastTrainHold(input.request).text
    }

    /** The ids of the standard cases whose output differs from the registry's; empty when every one agrees. */
    fun selfCheck(): List<String> = Registry.cases.filter { evaluate(it.input) != it.expected }.map { it.id }
}
