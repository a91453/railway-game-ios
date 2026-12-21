package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DegradedSignalSingleTrackConstants as C
import io.github.a91453.railwaygame.DegradedSignalSingleTrackSpec as Spec

/**
 * Decision 1559 (DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC), a port of iOS
 * `Sources/GamePresentation/DegradedSignalSingleTrackSpec.swift` and
 * `DegradedSignalSingleTrackEngine.swift`: a value contract for running
 * trains when the signalling or the track fails, in four regions (Taiwan,
 * Hong Kong, Japan, Finland):
 *
 * 1. four degraded working modes, escalating from normal running through
 *    restrictive sight running and a substitute block to a full closure with
 *    a rail-replacement bus bridge;
 * 2. temporary single-track working on one track of a double-track line,
 *    where one token alone admits trains, all in one direction, at most
 *    [C.MAX_CONVOY_COUNT] in a convoy before it is handed back;
 * 3. what the dispatcher does with the trains: restrict, turn back short at a
 *    crossover (keeping the priority services) or suspend and size a bus bridge;
 * 4. twelve scenarios and sixteen pinned audit cases.
 *
 * Whole numbers only, in `Long` as Swift's 64-bit `Int`; every input lies in
 * `0 ... MAXIMUM_INPUT_VALUE`, so no product overflows. Every rejected token
 * event leaves the state as it was. Pure Kotlin: nothing here reads GameCore.
 */

// MARK: - Constants

/** Every threshold of the contract (iOS `DegradedSignalSingleTrackConstants`). */
object DegradedSignalSingleTrackConstants {
    /** This many failed track circuits in the section call for a substitute block. */
    const val SUBSTITUTE_BLOCK_TRACK_CIRCUIT_THRESHOLD = 3L

    /** A fault expected to last this long calls for a substitute block. */
    const val SUBSTITUTE_BLOCK_FAULT_MIN = 20L

    /** With at least this much sight distance a substitute block runs at the higher speed. */
    const val SUBSTITUTE_BLOCK_CLEAR_SIGHT_M = 400L

    /** Substitute block speed with clear sight. */
    const val SUBSTITUTE_BLOCK_CLEAR_SIGHT_KMH = 60L

    /** Substitute block speed with short sight. */
    const val SUBSTITUTE_BLOCK_SHORT_SIGHT_KMH = 45L

    /** Restrictive sight running: stop, call the dispatcher, then proceed. */
    const val RESTRICTIVE_SIGHT_MARGIN_SEC = 60L

    /** Substitute block: the written order or token is checked before departure. */
    const val SUBSTITUTE_BLOCK_MARGIN_SEC = 120L

    /** At most this many trains follow one another under one token. */
    const val MAX_CONVOY_COUNT = 3L

    /** At least this much capacity left: run every train at a restricted speed. */
    const val SPEED_RESTRICTION_ONLY_PERMILLE = 700L

    /** A repair expected within this long: run every train at a restricted speed. */
    const val SHORT_REPAIR_MIN = 30L

    /** One whole in permille. */
    const val PERMILLE_DENOMINATOR = 1_000L

    /** Seconds in an hour. */
    const val SECONDS_PER_HOUR = 3_600L

    /** Minutes in an hour. */
    const val MINUTES_PER_HOUR = 60L

    /** Metres in a kilometre. */
    const val METRES_PER_KILOMETRE = 1_000L

    /** Every numeric input lies in `0 ... MAXIMUM_INPUT_VALUE`, so no product overflows a `Long`. */
    const val MAXIMUM_INPUT_VALUE = 1_000_000_000L
}

/** Whether a value is exact mathematics or a game default. */
enum class DegradedSignalValueStatus(val raw: String) {
    EXACT_MATH("exactMath"),
    GAME_DEFAULT("gameDefault"),
}

/** One row of the constants table. */
data class DegradedSignalContractConstant(
    val name: String,
    val value: Long,
    val unit: String,
    val status: DegradedSignalValueStatus,
    val note: String,
)

// MARK: - Regions, lines and modes

/** The four regions the contract covers. */
enum class DegradedSignalRegion(val raw: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    JAPAN("japan"),
    FINLAND("finland"),
}

/** The kind of line, where a region's sight speed differs by line. */
enum class DegradedSignalLineClass(val raw: String) {
    CONVENTIONAL("conventional"),
    METRO("metro"),
    SHINKANSEN("shinkansen"),
}

/** The four degraded working modes, in escalating order; [level] is 0 to 3. */
enum class DegradedSignalMode(val raw: String, val level: Int) {
    NORMAL("normal", 0),
    RESTRICTIVE_SIGHT("restrictiveSight", 1),
    SUBSTITUTE_BLOCK("substituteBlock", 2),
    FULL_CLOSURE_BUS_BRIDGE("fullClosureBusBridge", 3),
}

/** One region's restrictive sight speed on one kind of line. */
data class DegradedSignalSightCap(
    val region: DegradedSignalRegion,
    val lineClass: DegradedSignalLineClass,
    val kmh: Long,
    val status: DegradedSignalValueStatus,
    val note: String,
)

/** How long after a full closure the first replacement bus leaves, by region. */
data class DegradedSignalBusActivation(
    val region: DegradedSignalRegion,
    val minutes: Long,
    val status: DegradedSignalValueStatus,
    val note: String,
)

/** Which trains are withdrawn (turned back short) first when capacity falls. */
enum class DegradedSignalServiceTier(val raw: String) {
    LOCAL("local"),
    PRIORITY("priority"),
}

/** One exact formula of the contract. */
data class DegradedSignalFormula(val id: String, val expression: String, val status: DegradedSignalValueStatus)

/** One item still to be checked against an operator's rules. */
data class DegradedSignalPendingAssumption(val name: String, val value: String)

// MARK: - Inputs

/** A signalling or track fault in one section. */
data class DegradedSignalFault(
    val region: DegradedSignalRegion,
    val lineClass: DegradedSignalLineClass,
    val lineSpeedKmh: Long,
    val failedTrackCircuits: Long,
    val expectedFaultMin: Long,
    /** Tracks still usable in the section (0, 1 or 2). */
    val usableTracks: Long,
    val frozenSwitchAlarm: Boolean,
    val dispatcherConfirmed: Boolean,
    val sightDistanceM: Long,
    val sectionLengthM: Long,
)

/** The two directions of a temporary single-track section (iOS `SingleTrackDirection`). */
enum class DegradedSignalSingleTrackDirection(val raw: String) {
    UP("up"),
    DOWN("down"),
    ;

    val opposite: DegradedSignalSingleTrackDirection get() = if (this == UP) DOWN else UP
}

/** One track of a double-track line worked in both directions (iOS `SingleTrackWorkingSection`). */
data class DegradedSignalSingleTrackWorkingSection(
    val sectionLengthM: Long,
    val speedKmh: Long,
    val marginSec: Long,
    val upBatch: Long,
    val downBatch: Long,
    val convoyFollowSec: Long,
    val handoverSec: Long,
)

/** A train inside the single-track section (iOS `SingleTrackOccupant`). */
data class DegradedSignalSingleTrackOccupant(val trainID: String, val direction: DegradedSignalSingleTrackDirection)

/** The token of one single-track section (iOS `SingleTrackTokenState`). */
data class DegradedSignalSingleTrackTokenState(
    val holder: DegradedSignalSingleTrackDirection?,
    val issuedInBatch: Long,
    val occupants: List<DegradedSignalSingleTrackOccupant>,
) {
    companion object {
        /** The token at rest: nobody holds it and the section is empty. */
        val IDLE = DegradedSignalSingleTrackTokenState(null, 0, emptyList())
    }
}

/** One thing that happens to the token (iOS `SingleTrackTokenEvent`). */
sealed class DegradedSignalSingleTrackTokenEvent {
    data class Enter(val trainID: String, val direction: DegradedSignalSingleTrackDirection) :
        DegradedSignalSingleTrackTokenEvent()

    data class Clear(val trainID: String) : DegradedSignalSingleTrackTokenEvent()

    data object HandBack : DegradedSignalSingleTrackTokenEvent()
}

/** What the dispatcher has to decide with when a section loses capacity (iOS `DisruptionResponseRequest`). */
data class DegradedSignalDisruptionResponseRequest(
    val region: DegradedSignalRegion,
    val remainingCapacityPermille: Long,
    val estimatedRepairMin: Long,
    val hasCrossoverBeforeFault: Boolean,
    val priorityTph: Long,
    val localTph: Long,
    val affectedDemandPph: Long,
    val busCycleMin: Long,
    val busCapacity: Long,
)

// MARK: - Scenarios and audit cases

/** One case's input. */
sealed class DegradedSignalAuditInput {
    data class Escalation(val fault: DegradedSignalFault) : DegradedSignalAuditInput()
    data class SingleTrack(val section: DegradedSignalSingleTrackWorkingSection) : DegradedSignalAuditInput()
    data class Token(val events: List<DegradedSignalSingleTrackTokenEvent>) : DegradedSignalAuditInput()
    data class Response(val request: DegradedSignalDisruptionResponseRequest) : DegradedSignalAuditInput()
}

/** One of the twelve unplanned-failure scenarios. */
data class DegradedSignalScenario(
    val id: String,
    val region: DegradedSignalRegion,
    val caseIDs: List<String>,
    val title: String,
)

/** One of the sixteen pinned audit cases and the line it must print. */
data class DegradedSignalAuditCase(
    val id: String,
    val scenarioID: String,
    val input: DegradedSignalAuditInput,
    val expected: String,
)

/** Why the engine refused an input or an event; [traceName] is the word a token trace prints. */
sealed class DegradedSignalSingleTrackError(val traceName: String) : Exception(traceName) {
    data class OutOfRange(val field: String) : DegradedSignalSingleTrackError("outOfRange")
    data class NoSightCap(val region: DegradedSignalRegion, val lineClass: DegradedSignalLineClass) :
        DegradedSignalSingleTrackError("noSightCap")
    data class ConvoyBatchOutOfRange(val batch: Long) : DegradedSignalSingleTrackError("convoyBatchOutOfRange")
    data class InvalidTrainID(val trainID: String) : DegradedSignalSingleTrackError("invalidTrainID")
    data class OpposingTokenConflict(val trainID: String) : DegradedSignalSingleTrackError("opposingTokenConflict")
    data class ConvoyLimitReached(val trainID: String) : DegradedSignalSingleTrackError("convoyLimitReached")
    data class DuplicateTrain(val trainID: String) : DegradedSignalSingleTrackError("duplicateTrain")
    data class UnknownTrain(val trainID: String) : DegradedSignalSingleTrackError("unknownTrain")
    data object SectionOccupied : DegradedSignalSingleTrackError("sectionOccupied")
    data object TokenNotHeld : DegradedSignalSingleTrackError("tokenNotHeld")
    data object OpposingHoldersDetected : DegradedSignalSingleTrackError("opposingHoldersDetected")
    data object CorruptTokenState : DegradedSignalSingleTrackError("corruptTokenState")
    data class DeescalationSkipsStep(val from: DegradedSignalMode, val to: DegradedSignalMode) :
        DegradedSignalSingleTrackError("deescalationSkipsStep")
    data object RepairNotConfirmed : DegradedSignalSingleTrackError("repairNotConfirmed")
}

// MARK: - The contract

/** Decision 1559's registry: constants, tables, formulas, scenarios and cases. */
object DegradedSignalSingleTrackSpec {
    const val DECISION = 1559
    const val SPEC_ID = "DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC"

    private val gameDefault = DegradedSignalValueStatus.GAME_DEFAULT
    private val exactMath = DegradedSignalValueStatus.EXACT_MATH

    val constants: List<DegradedSignalContractConstant> = listOf(
        DegradedSignalContractConstant("substituteBlockTrackCircuitThreshold", 3, "count", gameDefault, "failed track circuits that call for a substitute block"),
        DegradedSignalContractConstant("substituteBlockFaultMin", 20, "min", gameDefault, "expected fault length that calls for a substitute block"),
        DegradedSignalContractConstant("substituteBlockClearSightM", 400, "m", gameDefault, "sight distance for the higher substitute block speed"),
        DegradedSignalContractConstant("substituteBlockClearSightKmh", 60, "km/h", gameDefault, "substitute block speed with clear sight"),
        DegradedSignalContractConstant("substituteBlockShortSightKmh", 45, "km/h", gameDefault, "substitute block speed with short sight"),
        DegradedSignalContractConstant("restrictiveSightMarginSec", 60, "s", gameDefault, "stop, call and proceed"),
        DegradedSignalContractConstant("substituteBlockMarginSec", 120, "s", gameDefault, "order or token checked before departure"),
        DegradedSignalContractConstant("maxConvoyCount", 3, "count", gameDefault, "trains under one token before it is handed back"),
        DegradedSignalContractConstant("speedRestrictionOnlyPermille", 700, "permille", gameDefault, "capacity left for running every train"),
        DegradedSignalContractConstant("shortRepairMin", 30, "min", gameDefault, "repair short enough for running every train"),
        DegradedSignalContractConstant("permilleDenominator", 1_000, "permille", exactMath, "one whole"),
        DegradedSignalContractConstant("secondsPerHour", 3_600, "s", exactMath, "unit"),
        DegradedSignalContractConstant("minutesPerHour", 60, "min", exactMath, "unit"),
        DegradedSignalContractConstant("metresPerKilometre", 1_000, "m", exactMath, "unit"),
        DegradedSignalContractConstant("maximumInputValue", 1_000_000_000, "any", exactMath, "overflow guard, not an operating threshold"),
    )

    val sightCaps: List<DegradedSignalSightCap> = listOf(
        DegradedSignalSightCap(DegradedSignalRegion.TAIWAN, DegradedSignalLineClass.CONVENTIONAL, 25, gameDefault, "TRA sight running after authorisation"),
        DegradedSignalSightCap(DegradedSignalRegion.HONG_KONG, DegradedSignalLineClass.METRO, 22, gameDefault, "MTR restricted manual"),
        DegradedSignalSightCap(DegradedSignalRegion.JAPAN, DegradedSignalLineClass.CONVENTIONAL, 25, gameDefault, "conventional line sight running"),
        DegradedSignalSightCap(DegradedSignalRegion.JAPAN, DegradedSignalLineClass.SHINKANSEN, 30, gameDefault, "shinkansen running on the controller's order"),
        DegradedSignalSightCap(DegradedSignalRegion.FINLAND, DegradedSignalLineClass.CONVENTIONAL, 35, gameDefault, "frozen points alarm"),
    )

    val busActivations: List<DegradedSignalBusActivation> = listOf(
        DegradedSignalBusActivation(DegradedSignalRegion.TAIWAN, 60, gameDefault, "first replacement bus after a full closure"),
        DegradedSignalBusActivation(DegradedSignalRegion.HONG_KONG, 30, gameDefault, "first replacement bus after a full closure"),
        DegradedSignalBusActivation(DegradedSignalRegion.JAPAN, 45, gameDefault, "first replacement bus after a full closure"),
        DegradedSignalBusActivation(DegradedSignalRegion.FINLAND, 60, gameDefault, "first replacement bus after a full closure"),
    )

    /** Withdrawn first to last (a game default). */
    val withdrawalOrder: List<DegradedSignalServiceTier> = listOf(DegradedSignalServiceTier.LOCAL, DegradedSignalServiceTier.PRIORITY)

    val formulas: List<DegradedSignalFormula> = listOf(
        DegradedSignalFormula("tokenUniqueness", "occupants never hold both directions; occupants.count <= issuedInBatch <= maxConvoyCount; holder == nil implies no occupants", exactMath),
        DegradedSignalFormula("traverseSec", "ceil(distanceM * 3600 / (speedKmh * 1000)) + marginSec", exactMath),
        DegradedSignalFormula("phaseClearSec", "traverseSec + (batch - 1) * convoyFollowSec", exactMath),
        DegradedSignalFormula("cycleSec", "upClearSec + downClearSec + 2 * handoverSec", exactMath),
        DegradedSignalFormula("pairsPerHour", "floor(min(upBatch, downBatch) * 3600 / cycleSec)", exactMath),
        DegradedSignalFormula("capacityTph", "floor((priorityTph + localTph) * remainingCapacityPermille / 1000)", exactMath),
        DegradedSignalFormula("busFleet", "ceil(affectedDemandPph * busCycleMin / (60 * busCapacity))", exactMath),
    )

    /** Every game default, as `--pending` in the audit prints it. */
    val pendingAssumptions: List<DegradedSignalPendingAssumption>
        get() = constants.filter { it.status == gameDefault }
            .map { DegradedSignalPendingAssumption("constant." + it.name, "${it.value} ${it.unit}") } +
            sightCaps.map { DegradedSignalPendingAssumption("sightCap." + it.region.raw + "." + it.lineClass.raw, "${it.kmh} km/h") } +
            busActivations.map { DegradedSignalPendingAssumption("busActivation." + it.region.raw, "${it.minutes} min") } +
            listOf(DegradedSignalPendingAssumption("withdrawalOrder", withdrawalOrder.joinToString(">") { it.raw }))

    val standardScenarios: List<DegradedSignalScenario> = listOf(
        DegradedSignalScenario("S01", DegradedSignalRegion.TAIWAN, listOf("C01", "C02"), "台鐵海線無號誌區間：指導通信式代用閉塞，未經人工確認退回目視"),
        DegradedSignalScenario("S02", DegradedSignalRegion.TAIWAN, listOf("C03", "C04"), "台鐵複線一線土石滑落：暫改單線，3 列編隊續行後交還路籤換向"),
        DegradedSignalScenario("S03", DegradedSignalRegion.JAPAN, listOf("C05"), "在來線單線運轉：對向列車搶占路籤立即拒絕"),
        DegradedSignalScenario("S04", DegradedSignalRegion.HONG_KONG, listOf("C06", "C07"), "港鐵東涌綫／機場快綫：故障前橫渡線折返，保留機場快綫，區間目視 22 km/h"),
        DegradedSignalScenario("S05", DegradedSignalRegion.TAIWAN, listOf("C08"), "台北捷運：故障前橫渡線區間折返減班"),
        DegradedSignalScenario("S06", DegradedSignalRegion.FINLAND, listOf("C09"), "芬蘭冬季道岔加熱失靈：降速 35 km/h 保護"),
        DegradedSignalScenario("S07", DegradedSignalRegion.JAPAN, listOf("C10"), "東海道線全線封鎖：接駁巴士車隊數估算"),
        DegradedSignalScenario("S08", DegradedSignalRegion.JAPAN, listOf("C11"), "關西無橫渡線區間：不能折返，改站間接駁巴士"),
        DegradedSignalScenario("S09", DegradedSignalRegion.JAPAN, listOf("C12"), "東海道新幹線軌道電路故障：指令調車 30 km/h"),
        DegradedSignalScenario("S10", DegradedSignalRegion.FINLAND, listOf("C13"), "芬蘭幹線一線封鎖：上行 2 列續行、下行 1 列的不對稱單線"),
        DegradedSignalScenario("S11", DegradedSignalRegion.HONG_KONG, listOf("C14"), "港鐵東鐵綫短時故障：全數限速放行"),
        DegradedSignalScenario("S12", DegradedSignalRegion.TAIWAN, listOf("C15", "C16"), "台鐵宜蘭線雙線中斷：全線搶修封鎖與接駁巴士"),
    )

    private fun escalation(
        region: DegradedSignalRegion, lineClass: DegradedSignalLineClass, speed: Long, failed: Long, faultMin: Long,
        usable: Long, frozen: Boolean, confirmed: Boolean, sight: Long, length: Long,
    ) = DegradedSignalAuditInput.Escalation(
        DegradedSignalFault(region, lineClass, speed, failed, faultMin, usable, frozen, confirmed, sight, length),
    )

    private fun singleTrack(length: Long, speed: Long, margin: Long, up: Long, down: Long, follow: Long, handover: Long) =
        DegradedSignalAuditInput.SingleTrack(DegradedSignalSingleTrackWorkingSection(length, speed, margin, up, down, follow, handover))

    private fun response(
        region: DegradedSignalRegion, permille: Long, repair: Long, crossover: Boolean, priority: Long, local: Long,
        demand: Long, cycle: Long, capacity: Long,
    ) = DegradedSignalAuditInput.Response(
        DegradedSignalDisruptionResponseRequest(region, permille, repair, crossover, priority, local, demand, cycle, capacity),
    )

    private fun enter(train: String, direction: DegradedSignalSingleTrackDirection) =
        DegradedSignalSingleTrackTokenEvent.Enter(train, direction)

    private fun clear(train: String) = DegradedSignalSingleTrackTokenEvent.Clear(train)

    private val handBack = DegradedSignalSingleTrackTokenEvent.HandBack
    private val up = DegradedSignalSingleTrackDirection.UP
    private val down = DegradedSignalSingleTrackDirection.DOWN
    private val taiwan = DegradedSignalRegion.TAIWAN
    private val hongKong = DegradedSignalRegion.HONG_KONG
    private val japan = DegradedSignalRegion.JAPAN
    private val finland = DegradedSignalRegion.FINLAND
    private val conventional = DegradedSignalLineClass.CONVENTIONAL

    val standardAuditCases: List<DegradedSignalAuditCase> = listOf(
        DegradedSignalAuditCase(
            "C01", "S01", escalation(taiwan, conventional, 110, 4, 90, 2, false, true, 450, 5_400),
            "C01 escalation region=taiwan line=conventional mode=substituteBlock cap=60km/h run=324s margin=120s traverse=444s",
        ),
        DegradedSignalAuditCase(
            "C02", "S01", escalation(taiwan, conventional, 110, 4, 90, 2, false, false, 450, 5_400),
            "C02 escalation region=taiwan line=conventional mode=restrictiveSight cap=25km/h run=778s margin=60s traverse=838s",
        ),
        DegradedSignalAuditCase(
            "C03", "S02", singleTrack(3_200, 45, 120, 3, 3, 180, 240),
            "C03 singleTrack length=3200m speed=45km/h up=3 down=3 traverse=376s upClear=736s downClear=736s handover=240s cycle=1952s pairsPerHour=5 upPerHour=5 downPerHour=5",
        ),
        DegradedSignalAuditCase(
            "C04", "S02",
            DegradedSignalAuditInput.Token(
                listOf(
                    enter("T1", up), enter("T2", up), enter("T3", up), enter("T4", up), enter("T5", down),
                    clear("T1"), clear("T2"), handBack, clear("T3"), handBack, enter("T5", down),
                ),
            ),
            "C04 token max=3 trace=[enter up T1 granted; enter up T2 granted; enter up T3 granted; enter up T4 rejected=convoyLimitReached; enter down T5 rejected=opposingTokenConflict; clear T1; clear T2; handBack rejected=sectionOccupied; clear T3; handBack; enter down T5 granted] final=holder:down issued:1 occupants:[T5]",
        ),
        DegradedSignalAuditCase(
            "C05", "S03",
            DegradedSignalAuditInput.Token(
                listOf(
                    enter("A1", up), enter("B1", down), clear("A1"), enter("B1", down), handBack, enter("B1", down),
                    clear("B9"), enter("B1", down),
                ),
            ),
            "C05 token max=3 trace=[enter up A1 granted; enter down B1 rejected=opposingTokenConflict; clear A1; enter down B1 rejected=opposingTokenConflict; handBack; enter down B1 granted; clear B9 rejected=unknownTrain; enter down B1 rejected=duplicateTrain] final=holder:down issued:1 occupants:[B1]",
        ),
        DegradedSignalAuditCase(
            "C06", "S04", response(hongKong, 500, 120, true, 4, 10, 18_000, 50, 120),
            "C06 response region=hongKong decision=shortTurn capacity=500‰ repair=120min capacityTph=7 kept=priority:4 local:3 withdrawn=7 buses=0 activation=-",
        ),
        DegradedSignalAuditCase(
            "C07", "S04", escalation(hongKong, DegradedSignalLineClass.METRO, 80, 1, 10, 2, false, false, 150, 1_800),
            "C07 escalation region=hongKong line=metro mode=restrictiveSight cap=22km/h run=295s margin=60s traverse=355s",
        ),
        DegradedSignalAuditCase(
            "C08", "S05", response(taiwan, 400, 90, true, 0, 20, 22_000, 40, 70),
            "C08 response region=taiwan decision=shortTurn capacity=400‰ repair=90min capacityTph=8 kept=priority:0 local:8 withdrawn=12 buses=0 activation=-",
        ),
        DegradedSignalAuditCase(
            "C09", "S06", escalation(finland, conventional, 160, 0, 45, 2, true, false, 300, 2_500),
            "C09 escalation region=finland line=conventional mode=restrictiveSight cap=35km/h run=258s margin=60s traverse=318s",
        ),
        DegradedSignalAuditCase(
            "C10", "S07", response(japan, 0, 480, true, 6, 8, 9_000, 70, 80),
            "C10 response region=japan decision=busBridge capacity=0‰ repair=480min capacityTph=- kept=priority:0 local:0 withdrawn=14 buses=132 activation=45min",
        ),
        DegradedSignalAuditCase(
            "C11", "S08", response(japan, 300, 240, false, 4, 8, 4_200, 55, 75),
            "C11 response region=japan decision=busBridge capacity=300‰ repair=240min capacityTph=- kept=priority:0 local:0 withdrawn=12 buses=52 activation=45min",
        ),
        DegradedSignalAuditCase(
            "C12", "S09", escalation(japan, DegradedSignalLineClass.SHINKANSEN, 285, 2, 15, 2, false, true, 600, 3_000),
            "C12 escalation region=japan line=shinkansen mode=restrictiveSight cap=30km/h run=360s margin=60s traverse=420s",
        ),
        DegradedSignalAuditCase(
            "C13", "S10", singleTrack(6_000, 60, 120, 2, 1, 240, 300),
            "C13 singleTrack length=6000m speed=60km/h up=2 down=1 traverse=480s upClear=720s downClear=480s handover=300s cycle=1800s pairsPerHour=2 upPerHour=4 downPerHour=2",
        ),
        DegradedSignalAuditCase(
            "C14", "S11", response(hongKong, 600, 25, true, 0, 24, 30_000, 45, 120),
            "C14 response region=hongKong decision=speedRestrictionOnly capacity=600‰ repair=25min capacityTph=- kept=priority:0 local:24 withdrawn=0 buses=0 activation=-",
        ),
        DegradedSignalAuditCase(
            "C15", "S12", escalation(taiwan, conventional, 110, 6, 720, 0, false, true, 500, 7_200),
            "C15 escalation region=taiwan line=conventional mode=fullClosureBusBridge cap=0km/h run=- margin=- traverse=closed",
        ),
        DegradedSignalAuditCase(
            "C16", "S12", response(taiwan, 0, 720, true, 3, 4, 2_400, 80, 45),
            "C16 response region=taiwan decision=busBridge capacity=0‰ repair=720min capacityTph=- kept=priority:0 local:0 withdrawn=7 buses=72 activation=60min",
        ),
    )
}

// MARK: - The engine

/** Decision 1559's calculations (iOS `DegradedSignalSingleTrackEngine`). */
object DegradedSignalSingleTrackEngine {
    // MARK: Arithmetic

    /** `a / b` rounded up, for `a >= 0` and `b > 0`. */
    fun ceilDiv(numerator: Long, denominator: Long): Long = (numerator + denominator - 1) / denominator

    /** `ceil(distanceM * 3600 / (speedKmh * 1000)) + marginSec`. */
    fun traverseSec(distanceM: Long, speedKmh: Long, marginSec: Long): Long {
        checkRange(distanceM, "distanceM")
        checkRange(marginSec, "marginSec")
        checkRange(speedKmh, "speedKmh", minimum = 1)
        return runSec(distanceM, speedKmh) + marginSec
    }

    private fun runSec(distanceM: Long, speedKmh: Long): Long =
        ceilDiv(distanceM * C.SECONDS_PER_HOUR, speedKmh * C.METRES_PER_KILOMETRE)

    // MARK: 1. Degraded working modes

    /** The mode a fault calls for, the speed it allows and the time to cross; the times are null when closed. */
    data class EscalationResult(
        val mode: DegradedSignalMode,
        val capKmh: Long,
        val runSec: Long?,
        val marginSec: Long?,
        val traverseSec: Long?,
    )

    /** One region's restrictive sight speed on one kind of line. */
    fun regionalSightCapKmh(
        region: DegradedSignalRegion,
        lineClass: DegradedSignalLineClass,
        caps: List<DegradedSignalSightCap> = Spec.sightCaps,
    ): Long {
        val cap = caps.firstOrNull { it.region == region && it.lineClass == lineClass }
            ?: throw DegradedSignalSingleTrackError.NoSightCap(region, lineClass)
        return cap.kmh
    }

    /**
     * Checked in order: no usable track closes the section; no failed
     * circuit and no frozen points is normal; enough failed circuits or a
     * long enough fault, confirmed, is a substitute block; else restrictive sight.
     */
    fun mode(fault: DegradedSignalFault): DegradedSignalMode {
        validate(fault)
        if (fault.usableTracks == 0L) return DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE
        if (fault.failedTrackCircuits == 0L && !fault.frozenSwitchAlarm) return DegradedSignalMode.NORMAL
        val serious = fault.failedTrackCircuits >= C.SUBSTITUTE_BLOCK_TRACK_CIRCUIT_THRESHOLD ||
            fault.expectedFaultMin >= C.SUBSTITUTE_BLOCK_FAULT_MIN
        if (serious && fault.dispatcherConfirmed) return DegradedSignalMode.SUBSTITUTE_BLOCK
        return DegradedSignalMode.RESTRICTIVE_SIGHT
    }

    fun escalate(fault: DegradedSignalFault): EscalationResult {
        val mode = mode(fault)
        val capKmh: Long
        val marginSec: Long
        when (mode) {
            DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE -> return EscalationResult(mode, 0, null, null, null)
            DegradedSignalMode.NORMAL -> {
                capKmh = fault.lineSpeedKmh
                marginSec = 0
            }
            DegradedSignalMode.RESTRICTIVE_SIGHT -> {
                val sightKmh = regionalSightCapKmh(fault.region, fault.lineClass)
                capKmh = minOf(fault.lineSpeedKmh, sightKmh)
                marginSec = C.RESTRICTIVE_SIGHT_MARGIN_SEC
            }
            DegradedSignalMode.SUBSTITUTE_BLOCK -> {
                val blockKmh = if (fault.sightDistanceM >= C.SUBSTITUTE_BLOCK_CLEAR_SIGHT_M) {
                    C.SUBSTITUTE_BLOCK_CLEAR_SIGHT_KMH
                } else {
                    C.SUBSTITUTE_BLOCK_SHORT_SIGHT_KMH
                }
                capKmh = minOf(fault.lineSpeedKmh, blockKmh)
                marginSec = C.SUBSTITUTE_BLOCK_MARGIN_SEC
            }
        }
        val run = runSec(fault.sectionLengthM, capKmh)
        return EscalationResult(mode, capKmh, run, marginSec, run + marginSec)
    }

    /** Up by any number of steps at once; back down one step at a time, once the repair is confirmed. */
    fun transition(current: DegradedSignalMode, next: DegradedSignalMode, repairConfirmed: Boolean): DegradedSignalMode {
        if (next.level >= current.level) return next
        if (!repairConfirmed) throw DegradedSignalSingleTrackError.RepairNotConfirmed
        if (current.level - next.level != 1) throw DegradedSignalSingleTrackError.DeescalationSkipsStep(current, next)
        return next
    }

    // MARK: 2. Temporary single-track working

    /** One alternating cycle of a single-track section and what it carries. */
    data class SingleTrackCycleResult(
        val traverseSec: Long,
        val upClearSec: Long,
        val downClearSec: Long,
        val cycleSec: Long,
        val pairsPerHour: Long,
        val upPerHour: Long,
        val downPerHour: Long,
    )

    /** `cycle = upClear + downClear + 2 * handover`, each convoy clearing `traverse + (batch - 1) * follow`. */
    fun singleTrackCycle(section: DegradedSignalSingleTrackWorkingSection): SingleTrackCycleResult {
        validate(section)
        val traverse = traverseSec(section.sectionLengthM, section.speedKmh, section.marginSec)
        val upClear = traverse + (section.upBatch - 1) * section.convoyFollowSec
        val downClear = traverse + (section.downBatch - 1) * section.convoyFollowSec
        val cycle = upClear + downClear + 2 * section.handoverSec
        return SingleTrackCycleResult(
            traverseSec = traverse,
            upClearSec = upClear,
            downClearSec = downClear,
            cycleSec = cycle,
            pairsPerHour = minOf(section.upBatch, section.downBatch) * C.SECONDS_PER_HOUR / cycle,
            upPerHour = section.upBatch * C.SECONDS_PER_HOUR / cycle,
            downPerHour = section.downBatch * C.SECONDS_PER_HOUR / cycle,
        )
    }

    /** The exact invariant: never trains of both directions inside at once. */
    fun assertTokenUniqueness(occupants: List<DegradedSignalSingleTrackOccupant>) {
        if (occupants.map { it.direction }.toSet().size > 1) throw DegradedSignalSingleTrackError.OpposingHoldersDetected
    }

    /** Uniqueness, occupants only in the holder's direction, `occupants <= issued <= max`, nothing without a holder. */
    fun validate(state: DegradedSignalSingleTrackTokenState) {
        assertTokenUniqueness(state.occupants)
        if (!(state.issuedInBatch >= 0 && state.issuedInBatch <= C.MAX_CONVOY_COUNT &&
                state.occupants.size <= state.issuedInBatch &&
                state.occupants.map { it.trainID }.toSet().size == state.occupants.size)
        ) {
            throw DegradedSignalSingleTrackError.CorruptTokenState
        }
        val holder = state.holder
        if (holder == null) {
            if (state.issuedInBatch != 0L) throw DegradedSignalSingleTrackError.CorruptTokenState
            return
        }
        if (!(state.issuedInBatch >= 1 && state.occupants.all { it.direction == holder })) {
            throw DegradedSignalSingleTrackError.CorruptTokenState
        }
    }

    /** One event applied to the token; a refused event throws and changes nothing. */
    fun apply(event: DegradedSignalSingleTrackTokenEvent, state: DegradedSignalSingleTrackTokenState): DegradedSignalSingleTrackTokenState {
        validate(state)
        when (event) {
            is DegradedSignalSingleTrackTokenEvent.Enter -> {
                val trainID = event.trainID
                validateTrainID(trainID)
                if (state.occupants.any { it.trainID == trainID }) throw DegradedSignalSingleTrackError.DuplicateTrain(trainID)
                val holder = state.holder
                if (holder != null) {
                    if (holder != event.direction) throw DegradedSignalSingleTrackError.OpposingTokenConflict(trainID)
                    if (state.issuedInBatch >= C.MAX_CONVOY_COUNT) throw DegradedSignalSingleTrackError.ConvoyLimitReached(trainID)
                }
                val next = DegradedSignalSingleTrackTokenState(
                    event.direction,
                    state.issuedInBatch + 1,
                    state.occupants + DegradedSignalSingleTrackOccupant(trainID, event.direction),
                )
                validate(next)
                return next
            }
            is DegradedSignalSingleTrackTokenEvent.Clear -> {
                val trainID = event.trainID
                validateTrainID(trainID)
                if (state.occupants.none { it.trainID == trainID }) throw DegradedSignalSingleTrackError.UnknownTrain(trainID)
                return DegradedSignalSingleTrackTokenState(state.holder, state.issuedInBatch, state.occupants.filter { it.trainID != trainID })
            }
            DegradedSignalSingleTrackTokenEvent.HandBack -> {
                if (state.holder == null) throw DegradedSignalSingleTrackError.TokenNotHeld
                if (state.occupants.isNotEmpty()) throw DegradedSignalSingleTrackError.SectionOccupied
                return DegradedSignalSingleTrackTokenState.IDLE
            }
        }
    }

    /** Events run in order; each refused one is written in the trace and skipped. */
    data class TokenRunResult(val trace: List<String>, val finalState: DegradedSignalSingleTrackTokenState)

    fun run(
        events: List<DegradedSignalSingleTrackTokenEvent>,
        start: DegradedSignalSingleTrackTokenState = DegradedSignalSingleTrackTokenState.IDLE,
    ): TokenRunResult {
        validate(start)
        var state = start
        val trace = mutableListOf<String>()
        for (event in events) {
            val label = when (event) {
                is DegradedSignalSingleTrackTokenEvent.Enter -> "enter " + event.direction.raw + " " + event.trainID
                is DegradedSignalSingleTrackTokenEvent.Clear -> "clear " + event.trainID
                DegradedSignalSingleTrackTokenEvent.HandBack -> "handBack"
            }
            try {
                state = apply(event, state)
                trace.add(if (event is DegradedSignalSingleTrackTokenEvent.Enter) "$label granted" else label)
            } catch (error: DegradedSignalSingleTrackError) {
                trace.add(label + " rejected=" + error.traceName)
            }
        }
        return TokenRunResult(trace, state)
    }

    // MARK: 3. Dispatcher's response

    enum class ResponseDecision(val raw: String) {
        /** Every train runs, held and slowed through the section. */
        SPEED_RESTRICTION_ONLY("speedRestrictionOnly"),

        /** Trains past the remaining capacity turn back at the crossover; priority services stay through. */
        SHORT_TURN("shortTurn"),

        /** The section is suspended and buses carry its passengers. */
        BUS_BRIDGE("busBridge"),
    }

    data class DisruptionResponse(
        val decision: ResponseDecision,
        /** Trains per hour the section can take; null unless turning back short. */
        val capacityTph: Long?,
        val keptPriorityTph: Long,
        val keptLocalTph: Long,
        val withdrawnTph: Long,
        val buses: Long,
        /** Minutes to the first replacement bus; null without a bus bridge. */
        val activationMin: Long?,
    )

    /** `ceil(affectedDemandPph * busCycleMin / (60 * busCapacity))`. */
    fun busFleet(demandPph: Long, cycleMin: Long, capacity: Long): Long {
        checkRange(demandPph, "affectedDemandPph")
        checkRange(cycleMin, "busCycleMin", minimum = 1)
        checkRange(capacity, "busCapacity", minimum = 1)
        return ceilDiv(demandPph * cycleMin, C.MINUTES_PER_HOUR * capacity)
    }

    /**
     * Checked in order: nothing left is a bus bridge; enough left or a short
     * repair runs every train slowly; a crossover before the fault turns the
     * trains past capacity back (locals first); no crossover is a bus bridge.
     */
    fun respond(request: DegradedSignalDisruptionResponseRequest): DisruptionResponse {
        validate(request)
        val total = request.priorityTph + request.localTph
        if (request.remainingCapacityPermille > 0 &&
            (request.remainingCapacityPermille >= C.SPEED_RESTRICTION_ONLY_PERMILLE || request.estimatedRepairMin <= C.SHORT_REPAIR_MIN)
        ) {
            return DisruptionResponse(ResponseDecision.SPEED_RESTRICTION_ONLY, null, request.priorityTph, request.localTph, 0, 0, null)
        }
        if (request.remainingCapacityPermille > 0 && request.hasCrossoverBeforeFault) {
            val capacity = total * request.remainingCapacityPermille / C.PERMILLE_DENOMINATOR
            var left = capacity
            val kept = mutableMapOf<DegradedSignalServiceTier, Long>()
            for (tier in Spec.withdrawalOrder.reversed()) {
                val offered = if (tier == DegradedSignalServiceTier.PRIORITY) request.priorityTph else request.localTph
                val take = minOf(offered, left)
                kept[tier] = take
                left -= take
            }
            val keptPriority = kept[DegradedSignalServiceTier.PRIORITY] ?: 0
            val keptLocal = kept[DegradedSignalServiceTier.LOCAL] ?: 0
            return DisruptionResponse(
                ResponseDecision.SHORT_TURN, capacity, keptPriority, keptLocal, total - keptPriority - keptLocal, 0, null,
            )
        }
        val buses = busFleet(request.affectedDemandPph, request.busCycleMin, request.busCapacity)
        val activation = Spec.busActivations.firstOrNull { it.region == request.region }?.minutes
        return DisruptionResponse(ResponseDecision.BUS_BRIDGE, null, 0, 0, total, buses, activation)
    }

    // MARK: 4. Cases

    /** The one line a case prints, as the decision and the audit write it. */
    fun format(auditCase: DegradedSignalAuditCase): String = when (val input = auditCase.input) {
        is DegradedSignalAuditInput.Escalation -> {
            val fault = input.fault
            val result = escalate(fault)
            val run = result.runSec?.let { "${it}s" } ?: "-"
            val margin = result.marginSec?.let { "${it}s" } ?: "-"
            val traverse = result.traverseSec?.let { "${it}s" } ?: "closed"
            "${auditCase.id} escalation region=${fault.region.raw} line=${fault.lineClass.raw} mode=${result.mode.raw} " +
                "cap=${result.capKmh}km/h run=$run margin=$margin traverse=$traverse"
        }
        is DegradedSignalAuditInput.SingleTrack -> {
            val section = input.section
            val result = singleTrackCycle(section)
            "${auditCase.id} singleTrack length=${section.sectionLengthM}m speed=${section.speedKmh}km/h " +
                "up=${section.upBatch} down=${section.downBatch} traverse=${result.traverseSec}s " +
                "upClear=${result.upClearSec}s downClear=${result.downClearSec}s handover=${section.handoverSec}s " +
                "cycle=${result.cycleSec}s pairsPerHour=${result.pairsPerHour} upPerHour=${result.upPerHour} " +
                "downPerHour=${result.downPerHour}"
        }
        is DegradedSignalAuditInput.Token -> {
            val result = run(input.events)
            val holder = result.finalState.holder?.raw ?: "none"
            val occupants = result.finalState.occupants.joinToString(",") { it.trainID }
            "${auditCase.id} token max=${C.MAX_CONVOY_COUNT} trace=[${result.trace.joinToString("; ")}] " +
                "final=holder:$holder issued:${result.finalState.issuedInBatch} occupants:[$occupants]"
        }
        is DegradedSignalAuditInput.Response -> {
            val request = input.request
            val result = respond(request)
            val capacity = result.capacityTph?.toString() ?: "-"
            val activation = result.activationMin?.let { "${it}min" } ?: "-"
            "${auditCase.id} response region=${request.region.raw} decision=${result.decision.raw} " +
                "capacity=${request.remainingCapacityPermille}‰ repair=${request.estimatedRepairMin}min " +
                "capacityTph=$capacity kept=priority:${result.keptPriorityTph} local:${result.keptLocalTph} " +
                "withdrawn=${result.withdrawnTph} buses=${result.buses} activation=$activation"
        }
    }

    /** Each standard case whose printed line differs from its pinned one (or that throws); empty when all agree. */
    fun auditStandardCases(cases: List<DegradedSignalAuditCase> = Spec.standardAuditCases): List<String> =
        cases.mapNotNull { auditCase ->
            try {
                val actual = format(auditCase)
                if (actual == auditCase.expected) null else auditCase.id + ": " + auditCase.expected + " / " + actual
            } catch (error: DegradedSignalSingleTrackError) {
                auditCase.id + ": threw " + error
            }
        }

    // MARK: Validation

    private fun checkRange(value: Long, field: String, minimum: Long = 0, maximum: Long = C.MAXIMUM_INPUT_VALUE) {
        if (value < minimum || value > maximum) throw DegradedSignalSingleTrackError.OutOfRange(field)
    }

    private fun validate(fault: DegradedSignalFault) {
        checkRange(fault.lineSpeedKmh, "lineSpeedKmh", minimum = 1)
        checkRange(fault.failedTrackCircuits, "failedTrackCircuits")
        checkRange(fault.expectedFaultMin, "expectedFaultMin")
        checkRange(fault.usableTracks, "usableTracks", maximum = 2)
        checkRange(fault.sightDistanceM, "sightDistanceM")
        checkRange(fault.sectionLengthM, "sectionLengthM")
    }

    private fun validate(section: DegradedSignalSingleTrackWorkingSection) {
        checkRange(section.sectionLengthM, "sectionLengthM")
        checkRange(section.speedKmh, "speedKmh", minimum = 1)
        checkRange(section.marginSec, "marginSec")
        checkRange(section.convoyFollowSec, "convoyFollowSec")
        checkRange(section.handoverSec, "handoverSec")
        for (batch in listOf(section.upBatch, section.downBatch)) {
            if (batch < 1 || batch > C.MAX_CONVOY_COUNT) throw DegradedSignalSingleTrackError.ConvoyBatchOutOfRange(batch)
        }
        // A cycle of zero seconds would carry infinitely many trains.
        if (section.sectionLengthM == 0L && section.marginSec == 0L && section.handoverSec == 0L && section.convoyFollowSec == 0L) {
            throw DegradedSignalSingleTrackError.OutOfRange("cycleSec")
        }
    }

    private fun validate(request: DegradedSignalDisruptionResponseRequest) {
        checkRange(request.remainingCapacityPermille, "remainingCapacityPermille", maximum = C.PERMILLE_DENOMINATOR)
        checkRange(request.estimatedRepairMin, "estimatedRepairMin")
        checkRange(request.priorityTph, "priorityTph")
        checkRange(request.localTph, "localTph")
        checkRange(request.affectedDemandPph, "affectedDemandPph")
        checkRange(request.busCycleMin, "busCycleMin", minimum = 1)
        checkRange(request.busCapacity, "busCapacity", minimum = 1)
    }

    /** Non-empty, at most 16 Unicode scalars, only ASCII letters, digits and hyphens. */
    private fun validateTrainID(trainID: String) {
        val allowed = trainID.all { it in '0'..'9' || it in 'A'..'Z' || it in 'a'..'z' || it == '-' }
        if (trainID.isEmpty() || trainID.codePointCount(0, trainID.length) > 16 || !allowed) {
            throw DegradedSignalSingleTrackError.InvalidTrainID(trainID)
        }
    }
}
