package io.github.a91453.railwaygame

// Decision 1729 (iOS decision 1543): the terminus turnaround contract
// (TERMINUS-TURNAROUND-CREW-SPEC), ported line for line from iOS
// `TerminusTurnaroundCrewSpec.swift` and `TerminusTurnaroundCrewEngine.swift`.
// Pure functions of their input; whole numbers only, every division a
// ceiling written in integers. Times in seconds, lengths in metres,
// formations in cars, crew in people, ratios in thousandths.

/** The four kinds of train a terminus turns, each with its own cleaning, clearance and duty values. */
enum class TerminusTurnaroundStockClass(val raw: String) {
    /** A city commuter or metro train: the driver changes ends, a quick sweep, nothing turned. */
    URBAN_COMMUTER("urbanCommuter"),

    /** A Taiwan Railway local (區間車): a short sweep and a litter round. */
    TRA_LOCAL("traLocal"),

    /** A Taiwan Railway reserved-seat express (EMU3000, Puyuma): every seat turned, a full clean. */
    TRA_RESERVED("traReserved"),

    /** A Japanese limited express or airport express: seats turned and cleaned by a team. */
    LIMITED_EXPRESS("limitedExpress"),
}

/** How the driver of the run back reaches the other cab. */
enum class TerminusTurnaroundEndChangePlan(val raw: String) {
    /** The arriving driver walks the length of the train to the other cab. */
    SAME_DRIVER_WALK("sameDriverWalk"),

    /** The timetable already has a driver waiting at the other end. */
    ROSTERED_RELAY("rosteredRelay"),
}

/** Where a number comes from. */
enum class TerminusTurnaroundProvenance(val raw: String) { EXACT_MATH("exactMath"), GAME_DEFAULT("gameDefault") }

/** The unit a number is counted in. */
enum class TerminusTurnaroundUnit(val raw: String) { S("s"), M("m"), CARS("cars"), CREW("crew"), PERMILLE("permille") }

/** One named constant of the contract. */
data class TerminusTurnaroundConstant(
    val name: String,
    val value: Int,
    val unit: TerminusTurnaroundUnit,
    val provenance: TerminusTurnaroundProvenance,
)

/** One stock class's values, gathered from the constants. */
data class TerminusTurnaroundStockProfile(
    val stockClass: TerminusTurnaroundStockClass,
    val carLengthM: Int,
    val deboardClearanceSec: Int,
    /** The whole cabin turnaround: cleaning and, with reserved seats, turning them. */
    val cabinFullSec: Int,
    /** The part of [cabinFullSec] that may be left out for a late train. */
    val cabinMinorSec: Int,
    /** The longest a driver may be on duty without a break. */
    val maxContinuousDutySec: Int,
) {
    /** The part of the cabin turnaround that is never left out. */
    val cabinEssentialSec: Int get() = cabinFullSec - cabinMinorSec
}

/** One train arriving at a terminus and what the terminus has for it. */
data class TerminusTurnaroundInput(
    val stockClass: TerminusTurnaroundStockClass,
    /** The formation, in cars; must be at least 1. */
    val cars: Int,
    /** The platform's usable length; 0 when the terminus has no platform. */
    val platformLengthM: Int,
    /** The timetable's time from arrival to the run back's departure. */
    val scheduledTurnaroundSec: Int,
    /** How late the train arrived; negative when early. */
    val arrivalDelaySec: Int,
    val endChangePlan: TerminusTurnaroundEndChangePlan,
    /** Spare drivers on call at the terminus. */
    val standbyRelayCrew: Int,
    /** How long the arriving driver has been on duty without a break. */
    val crewOnDutySec: Int,
    /** The run back's running time. */
    val returnRunSec: Int,
    /** Seconds after the platform clears until a relief driver reaches the cab; `null` when nobody is coming. */
    val reliefCrewEtaSec: Int?,
    /** A fault or inspection before the train runs in service again; 0 when none. */
    val faultHoldSec: Int,
    /** The longest the platform can be held before the next train needs it. */
    val platformHoldLimitSec: Int,
    /** Whether a pocket or turning siding beyond the platform is free. */
    val pocketSidingFree: Boolean,
    /** The cars of a reserve set ready in the depot; 0 when there is none. */
    val reserveCars: Int,
)

/** The overall outcome of a turnaround. */
enum class TurnaroundStatusCode(val raw: String) {
    /** Turned in place and leaves on time with nothing given up. */
    ON_TIME("onTime"),

    /** Turned in place and leaves on time thanks to a relay driver or a shortened clean. */
    RECOVERED("recovered"),

    /** Turned in place and leaves late. */
    DELAYED_OUTBOUND("delayedOutbound"),

    /** Shunted into the pocket siding; a reserve set runs back instead. */
    RESERVE_SUBSTITUTED("reserveSubstituted"),

    /** The run back is cancelled and passengers are told. */
    RETURN_RUN_CANCELLED("returnRunCancelled"),

    /** The input is impossible; nothing was decided. */
    REJECTED("rejected"),
}

/** What the terminus does with the train. */
enum class TurnaroundAction(val raw: String) {
    TURNBACK_IN_PLACE("turnbackInPlace"),
    SHUNT_TO_POCKET_AND_DISPATCH_RESERVE("shuntToPocketAndDispatchReserve"),
    CANCEL_RETURN_RUN_WITH_NOTICE("cancelReturnRunWithNotice"),
}

/** Why a result is as it is. A result lists its flags in this order. */
enum class TurnaroundFlag(val raw: String) {
    INVALID_CARS("invalidCars"),
    INVALID_TIME("invalidTime"),
    INVALID_COUNT("invalidCount"),
    INVALID_HOLD_LIMIT("invalidHoldLimit"),
    NO_PLATFORM("noPlatform"),
    TRAIN_LONGER_THAN_PLATFORM("trainLongerThanPlatform"),
    CREW_DUTY_LIMIT("crewDutyLimit"),
    CREW_RELIEF_ASSIGNED("crewReliefAssigned"),
    RELIEF_CREW_CALLED("reliefCrewCalled"),
    NO_RELIEF_CREW("noReliefCrew"),
    CREW_RELAY_SWAP("crewRelaySwap"),
    MINOR_CLEANING_SKIPPED("minorCleaningSkipped"),
    CLEANING_SKIP_CAP_EXCEEDED("cleaningSkipCapExceeded"),
    FAULT_HOLD("faultHold"),
    HOLD_LIMIT_EXCEEDED("holdLimitExceeded"),
    SHUNTED_TO_POCKET("shuntedToPocket"),
    DEADHEAD_TO_DEPOT("deadheadToDepot"),
    REDUCED_FORMATION("reducedFormation"),
    RESERVE_TOO_SHORT("reserveTooShort"),
    RESERVE_TOO_LONG("reserveTooLong"),
}

/** The decision for one train, and the parts it was added up from. */
data class TurnaroundDecisionResult(
    val statusCode: TurnaroundStatusCode,
    /** `null` only when the input was rejected. */
    val selectedAction: TurnaroundAction?,
    val trainLengthM: Int,
    val deboardClearanceSec: Int,
    /** The time until the driver of the run back is ready in its cab. */
    val endChangeSec: Int,
    /** The cabin turnaround actually done. */
    val cabinTurnaroundSec: Int,
    /** `deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)`. */
    val requiredTurnaroundSec: Int,
    /** `scheduledTurnaroundSec − arrivalDelaySec`; negative when the run back should already have left. */
    val availableBufferSec: Int,
    /** What the relay driver and the shortened clean won back. */
    val recoveredSec: Int,
    /** How late the run back leaves; 0 when cancelled. */
    val outboundDelaySec: Int,
    /** How long the train holds the platform from its arrival. */
    val platformHoldSec: Int,
    val flags: List<TurnaroundFlag>,
)

/** The region a situation is set in. */
enum class TerminusTurnaroundRegion { TOKYO, KANSAI, TAIWAN, HELSINKI }

/** Which rule a situation exercises. */
enum class TerminusTurnaroundFocus { TURNAROUND_BREAKDOWN, DELAY_COMPRESSION, CREW_DUTY, PLATFORM_HOLD, INPUT_VALIDATION }

/** One real-world terminus situation and the worked cases that pin it. */
data class TerminusTurnaroundScenario(
    val id: String,
    val region: TerminusTurnaroundRegion,
    val titleZh: String,
    val titleEn: String,
    val focus: TerminusTurnaroundFocus,
    val caseIds: List<String>,
)

/** One worked case: an input and its exact output line. */
data class TerminusTurnaroundAuditCase(
    val id: String,
    val scenarioId: String,
    val input: TerminusTurnaroundInput,
    val expectedLine: String,
)

/** One worked case run again: its expected line and the line the engine gives now. */
data class TerminusTurnaroundAuditOutcome(val id: String, val expectedLine: String, val actualLine: String) {
    val passed: Boolean get() = expectedLine == actualLine
}

/** One assumption of the contract: a `gameDefault` value or an `exactMath` formula. */
data class TerminusTurnaroundAssumption(val key: String, val classification: String, val note: String)

/** The registry: constants, situations and worked cases. */
object TerminusTurnaroundCrewSpec {
    // Constants for every class.
    const val CREW_WALK_SPEED_PERMILLE_MPS = 1_250
    const val CAB_LOCK_SETUP_SEC = 60
    const val RELAY_HANDOFF_SEC = 30
    const val CLEANING_SKIP_DELAY_CAP_SEC = 900
    const val POCKET_SHUNT_SEC = 180
    const val RESERVE_ENTRY_SEC = 420
    const val MIN_RESERVE_FORMATION_PERMILLE = 500
    const val PERMILLE_SCALE = 1_000

    // Constants by class.
    const val URBAN_COMMUTER_CAR_LENGTH_M = 20
    const val URBAN_COMMUTER_DEBOARD_CLEARANCE_SEC = 30
    const val URBAN_COMMUTER_CABIN_FULL_SEC = 60
    const val URBAN_COMMUTER_CABIN_MINOR_SEC = 0
    const val URBAN_COMMUTER_MAX_CONTINUOUS_DUTY_SEC = 10_800

    const val TRA_LOCAL_CAR_LENGTH_M = 20
    const val TRA_LOCAL_DEBOARD_CLEARANCE_SEC = 60
    const val TRA_LOCAL_CABIN_FULL_SEC = 180
    const val TRA_LOCAL_CABIN_MINOR_SEC = 60
    const val TRA_LOCAL_MAX_CONTINUOUS_DUTY_SEC = 14_400

    const val TRA_RESERVED_CAR_LENGTH_M = 20
    const val TRA_RESERVED_DEBOARD_CLEARANCE_SEC = 120
    const val TRA_RESERVED_CABIN_FULL_SEC = 900
    const val TRA_RESERVED_CABIN_MINOR_SEC = 300
    const val TRA_RESERVED_MAX_CONTINUOUS_DUTY_SEC = 14_400

    const val LIMITED_EXPRESS_CAR_LENGTH_M = 21
    const val LIMITED_EXPRESS_DEBOARD_CLEARANCE_SEC = 90
    const val LIMITED_EXPRESS_CABIN_FULL_SEC = 420
    const val LIMITED_EXPRESS_CABIN_MINOR_SEC = 120
    const val LIMITED_EXPRESS_MAX_CONTINUOUS_DUTY_SEC = 14_400

    /** One class's values. */
    fun profile(stockClass: TerminusTurnaroundStockClass): TerminusTurnaroundStockProfile = when (stockClass) {
        TerminusTurnaroundStockClass.URBAN_COMMUTER -> TerminusTurnaroundStockProfile(
            stockClass, URBAN_COMMUTER_CAR_LENGTH_M, URBAN_COMMUTER_DEBOARD_CLEARANCE_SEC,
            URBAN_COMMUTER_CABIN_FULL_SEC, URBAN_COMMUTER_CABIN_MINOR_SEC, URBAN_COMMUTER_MAX_CONTINUOUS_DUTY_SEC,
        )
        TerminusTurnaroundStockClass.TRA_LOCAL -> TerminusTurnaroundStockProfile(
            stockClass, TRA_LOCAL_CAR_LENGTH_M, TRA_LOCAL_DEBOARD_CLEARANCE_SEC,
            TRA_LOCAL_CABIN_FULL_SEC, TRA_LOCAL_CABIN_MINOR_SEC, TRA_LOCAL_MAX_CONTINUOUS_DUTY_SEC,
        )
        TerminusTurnaroundStockClass.TRA_RESERVED -> TerminusTurnaroundStockProfile(
            stockClass, TRA_RESERVED_CAR_LENGTH_M, TRA_RESERVED_DEBOARD_CLEARANCE_SEC,
            TRA_RESERVED_CABIN_FULL_SEC, TRA_RESERVED_CABIN_MINOR_SEC, TRA_RESERVED_MAX_CONTINUOUS_DUTY_SEC,
        )
        TerminusTurnaroundStockClass.LIMITED_EXPRESS -> TerminusTurnaroundStockProfile(
            stockClass, LIMITED_EXPRESS_CAR_LENGTH_M, LIMITED_EXPRESS_DEBOARD_CLEARANCE_SEC,
            LIMITED_EXPRESS_CABIN_FULL_SEC, LIMITED_EXPRESS_CABIN_MINOR_SEC, LIMITED_EXPRESS_MAX_CONTINUOUS_DUTY_SEC,
        )
    }

    private fun c(name: String, value: Int, unit: TerminusTurnaroundUnit, provenance: TerminusTurnaroundProvenance) =
        TerminusTurnaroundConstant(name, value, unit, provenance)

    private val S = TerminusTurnaroundUnit.S
    private val M = TerminusTurnaroundUnit.M
    private val P = TerminusTurnaroundUnit.PERMILLE
    private val G = TerminusTurnaroundProvenance.GAME_DEFAULT
    private val X = TerminusTurnaroundProvenance.EXACT_MATH

    /** Every constant, its unit and where it comes from. */
    val constants: List<TerminusTurnaroundConstant> = listOf(
        c("crewWalkSpeedPermilleMps", CREW_WALK_SPEED_PERMILLE_MPS, P, G),
        c("cabLockSetupSec", CAB_LOCK_SETUP_SEC, S, G),
        c("relayHandoffSec", RELAY_HANDOFF_SEC, S, G),
        c("cleaningSkipDelayCapSec", CLEANING_SKIP_DELAY_CAP_SEC, S, G),
        c("pocketShuntSec", POCKET_SHUNT_SEC, S, G),
        c("reserveEntrySec", RESERVE_ENTRY_SEC, S, G),
        c("minReserveFormationPermille", MIN_RESERVE_FORMATION_PERMILLE, P, G),
        c("permilleScale", PERMILLE_SCALE, P, X),
        c("urbanCommuterCarLengthM", URBAN_COMMUTER_CAR_LENGTH_M, M, G),
        c("urbanCommuterDeboardClearanceSec", URBAN_COMMUTER_DEBOARD_CLEARANCE_SEC, S, G),
        c("urbanCommuterCabinFullSec", URBAN_COMMUTER_CABIN_FULL_SEC, S, G),
        c("urbanCommuterCabinMinorSec", URBAN_COMMUTER_CABIN_MINOR_SEC, S, G),
        c("urbanCommuterMaxContinuousDutySec", URBAN_COMMUTER_MAX_CONTINUOUS_DUTY_SEC, S, G),
        c("traLocalCarLengthM", TRA_LOCAL_CAR_LENGTH_M, M, G),
        c("traLocalDeboardClearanceSec", TRA_LOCAL_DEBOARD_CLEARANCE_SEC, S, G),
        c("traLocalCabinFullSec", TRA_LOCAL_CABIN_FULL_SEC, S, G),
        c("traLocalCabinMinorSec", TRA_LOCAL_CABIN_MINOR_SEC, S, G),
        c("traLocalMaxContinuousDutySec", TRA_LOCAL_MAX_CONTINUOUS_DUTY_SEC, S, G),
        c("traReservedCarLengthM", TRA_RESERVED_CAR_LENGTH_M, M, G),
        c("traReservedDeboardClearanceSec", TRA_RESERVED_DEBOARD_CLEARANCE_SEC, S, G),
        c("traReservedCabinFullSec", TRA_RESERVED_CABIN_FULL_SEC, S, G),
        c("traReservedCabinMinorSec", TRA_RESERVED_CABIN_MINOR_SEC, S, G),
        c("traReservedMaxContinuousDutySec", TRA_RESERVED_MAX_CONTINUOUS_DUTY_SEC, S, G),
        c("limitedExpressCarLengthM", LIMITED_EXPRESS_CAR_LENGTH_M, M, G),
        c("limitedExpressDeboardClearanceSec", LIMITED_EXPRESS_DEBOARD_CLEARANCE_SEC, S, G),
        c("limitedExpressCabinFullSec", LIMITED_EXPRESS_CABIN_FULL_SEC, S, G),
        c("limitedExpressCabinMinorSec", LIMITED_EXPRESS_CABIN_MINOR_SEC, S, G),
        c("limitedExpressMaxContinuousDutySec", LIMITED_EXPRESS_MAX_CONTINUOUS_DUTY_SEC, S, G),
    )

    /** The constants still to be tuned against real operations. */
    val pendingConstants: List<TerminusTurnaroundConstant> get() = constants.filter { it.provenance == G }

    private fun a(key: String, classification: String, note: String) = TerminusTurnaroundAssumption(key, classification, note)

    /** Every assumption: the `gameDefault` values still to be tuned and the `exactMath` formulas that are not. */
    val pendingAssumptions: List<TerminusTurnaroundAssumption> = listOf(
        a("trainLengthM", "exactMath", "cars × carLengthM"),
        a("crewWalkSec", "exactMath", "ceil(trainLengthM × 1000 / crewWalkSpeedPermilleMps)"),
        a("sameDriverEndChangeSec", "exactMath", "crewWalkSec + cabLockSetupSec"),
        a("relaySavingSec", "exactMath", "sameDriverEndChangeSec − relayHandoffSec"),
        a("requiredTurnaroundSec", "exactMath", "deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)"),
        a("availableBufferSec", "exactMath", "scheduledTurnaroundSec − arrivalDelaySec"),
        a("recoveredSec", "exactMath", "required before the relay and the shortened clean − required after"),
        a("outboundDelaySec", "exactMath", "max(0, requiredTurnaroundSec + faultHoldSec − availableBufferSec)"),
        a("reserveOutboundDelaySec", "exactMath", "max(0, deboardClearanceSec + pocketShuntSec + reserveEntrySec − availableBufferSec)"),
        a("crewDutyCheck", "exactMath", "crewOnDutySec + max(planned required, availableBufferSec) + returnRunSec > maxContinuousDutySec"),
        a("reserveFormationCheck", "exactMath", "reserveCars × 1000 ≥ cars × minReserveFormationPermille"),
        a("permilleScale", "exactMath", "a thousandth is a thousandth"),
        a("crewWalkSpeedPermilleMps", "gameDefault", "1.25 m/s, an unhurried walk on a crowded platform"),
        a("cabLockSetupSec", "gameDefault", "locking one cab, setting up the other, the brake test"),
        a("relayHandoffSec", "gameDefault", "a driver already in the other cab taking over"),
        a("cleaningSkipDelayCapSec", "gameDefault", "15 minutes; a later train goes to rule 3 instead of running dirty"),
        a("pocketShuntSec", "gameDefault", "driving forward into the pocket at shunting speed"),
        a("reserveEntrySec", "gameDefault", "a reserve from the depot next to the terminus"),
        a("minReserveFormationPermille", "gameDefault", "a reserve half as long as the train it replaces"),
        a("urbanCommuterCarLengthM", "gameDefault", "a 20 m commuter car (E235, Sm5 per car rounded)"),
        a("urbanCommuterDeboardClearanceSec", "gameDefault", "wide doors, everyone leaves at once"),
        a("urbanCommuterCabinFullSec", "gameDefault", "a walk-through for litter, no seats to turn"),
        a("urbanCommuterCabinMinorSec", "gameDefault", "nothing left to skip"),
        a("urbanCommuterMaxContinuousDutySec", "gameDefault", "3 h at the controls of a dense city line"),
        a("traLocalCarLengthM", "gameDefault", "a 20 m EMU car"),
        a("traLocalDeboardClearanceSec", "gameDefault", "luggage and slower passengers"),
        a("traLocalCabinFullSec", "gameDefault", "a sweep and a litter round"),
        a("traLocalCabinMinorSec", "gameDefault", "the sweep"),
        a("traLocalMaxContinuousDutySec", "gameDefault", "4 h"),
        a("traReservedCarLengthM", "gameDefault", "EMU3000 and TEMU2000 cars rounded to 20 m"),
        a("traReservedDeboardClearanceSec", "gameDefault", "long-distance passengers with luggage"),
        a("traReservedCabinFullSec", "gameDefault", "15 min: every seat turned, a full clean"),
        a("traReservedCabinMinorSec", "gameDefault", "vacuuming and the headrest covers"),
        a("traReservedMaxContinuousDutySec", "gameDefault", "4 h"),
        a("limitedExpressCarLengthM", "gameDefault", "a 21 m limited-express car"),
        a("limitedExpressDeboardClearanceSec", "gameDefault", "airport passengers with suitcases"),
        a("limitedExpressCabinFullSec", "gameDefault", "the seven-minute team clean"),
        a("limitedExpressCabinMinorSec", "gameDefault", "the wipe-down after the seats are turned"),
        a("limitedExpressMaxContinuousDutySec", "gameDefault", "4 h"),
    )

    private fun s(id: String, region: TerminusTurnaroundRegion, zh: String, en: String, focus: TerminusTurnaroundFocus, vararg cases: String) =
        TerminusTurnaroundScenario(id, region, zh, en, focus, cases.toList())

    /** The twelve situations. */
    val standardScenarios: List<TerminusTurnaroundScenario> = listOf(
        s("S01", TerminusTurnaroundRegion.TOKYO, "山手線大崎折返：雙端預接班交接", "Yamanote Line at Osaki: a relay driver waits at the far end",
            TerminusTurnaroundFocus.TURNAROUND_BREAKDOWN, "C01", "C02"),
        s("S02", TerminusTurnaroundRegion.TOKYO, "山手線池袋折返：誤點啟動待命司機接力換端", "Yamanote Line at Ikebukuro: a standby driver relays a late train",
            TerminusTurnaroundFocus.DELAY_COMPRESSION, "C03", "C04"),
        s("S03", TerminusTurnaroundRegion.KANSAI, "關西機場はるか七分鐘快清正點發車", "Haruka at Kansai Airport: the seven-minute clean, away on time",
            TerminusTurnaroundFocus.TURNAROUND_BREAKDOWN, "C05"),
        s("S04", TerminusTurnaroundRegion.KANSAI, "關西機場はるか誤點省略次要整潔", "A late Haruka at Kansai Airport: the minor cleaning left out",
            TerminusTurnaroundFocus.DELAY_COMPRESSION, "C06"),
        s("S05", TerminusTurnaroundRegion.TAIWAN, "臺東站 EMU3000 誤點 14 分鐘佔股調入袋狀線", "An EMU3000 fourteen minutes late at Taitung goes into the pocket siding",
            TerminusTurnaroundFocus.PLATFORM_HOLD, "C07", "C08"),
        s("S06", TerminusTurnaroundRegion.TAIWAN, "內灣線內灣站單月台無袋狀線故障回送", "A faulty train at single-platform Neiwan runs empty to the depot",
            TerminusTurnaroundFocus.PLATFORM_HOLD, "C09"),
        s("S07", TerminusTurnaroundRegion.HELSINKI, "赫爾辛基中央車站尖峰減編預備替補", "A shorter reserve set at Helsinki Central in the peak",
            TerminusTurnaroundFocus.PLATFORM_HOLD, "C10", "C11"),
        s("S08", TerminusTurnaroundRegion.TAIWAN, "樹林站普悠瑪誤點 20 分鐘仍完整整備", "A Puyuma twenty minutes late at Shulin still gets its full clean",
            TerminusTurnaroundFocus.DELAY_COMPRESSION, "C12"),
        s("S09", TerminusTurnaroundRegion.TAIWAN, "台北捷運淡水站司機執勤上限叫接班", "A Taipei Metro driver at Tamsui reaches the duty limit; a relief is called",
            TerminusTurnaroundFocus.CREW_DUTY, "C13"),
        s("S10", TerminusTurnaroundRegion.TOKYO, "新宿站特急執勤上限待命司機接班", "A limited-express driver at Shinjuku is relieved by the standby driver",
            TerminusTurnaroundFocus.CREW_DUTY, "C14"),
        s("S11", TerminusTurnaroundRegion.TAIWAN, "非法負編組長度拒絕", "A negative formation length is refused",
            TerminusTurnaroundFocus.INPUT_VALIDATION, "C15"),
        s("S12", TerminusTurnaroundRegion.TAIWAN, "無月台終點拒絕", "A terminus with no platform is refused",
            TerminusTurnaroundFocus.INPUT_VALIDATION, "C16"),
    )

    @Suppress("LongParameterList")
    private fun input(
        stock: TerminusTurnaroundStockClass, cars: Int, platform: Int, scheduled: Int, delay: Int,
        plan: TerminusTurnaroundEndChangePlan, standby: Int, duty: Int, returnRun: Int, eta: Int?, fault: Int,
        holdLimit: Int, pocket: Boolean, reserve: Int,
    ) = TerminusTurnaroundInput(stock, cars, platform, scheduled, delay, plan, standby, duty, returnRun, eta, fault, holdLimit, pocket, reserve)

    private val UC = TerminusTurnaroundStockClass.URBAN_COMMUTER
    private val TL = TerminusTurnaroundStockClass.TRA_LOCAL
    private val TR = TerminusTurnaroundStockClass.TRA_RESERVED
    private val LE = TerminusTurnaroundStockClass.LIMITED_EXPRESS
    private val WALK = TerminusTurnaroundEndChangePlan.SAME_DRIVER_WALK
    private val RELAY = TerminusTurnaroundEndChangePlan.ROSTERED_RELAY

    /** The sixteen worked cases. */
    val standardAuditCases: List<TerminusTurnaroundAuditCase> = listOf(
        TerminusTurnaroundAuditCase(
            "C01", "S01", input(UC, 11, 230, 240, 0, RELAY, 0, 7_200, 3_600, null, 0, 600, true, 0),
            "C01 status=onTime action=turnbackInPlace length=220 deboard=30 endChange=30 cabin=60 required=90 buffer=240 recovered=0 outbound=0 hold=240 flags=-",
        ),
        TerminusTurnaroundAuditCase(
            "C02", "S01", input(UC, 11, 230, 240, 200, RELAY, 0, 7_200, 3_600, null, 0, 600, true, 0),
            "C02 status=delayedOutbound action=turnbackInPlace length=220 deboard=30 endChange=30 cabin=60 required=90 buffer=40 recovered=0 outbound=50 hold=90 flags=-",
        ),
        TerminusTurnaroundAuditCase(
            "C03", "S02", input(UC, 11, 230, 360, 150, WALK, 1, 5_400, 3_600, null, 0, 600, false, 0),
            "C03 status=recovered action=turnbackInPlace length=220 deboard=30 endChange=30 cabin=60 required=90 buffer=210 recovered=176 outbound=0 hold=210 flags=crewRelaySwap",
        ),
        TerminusTurnaroundAuditCase(
            "C04", "S02", input(UC, 11, 230, 360, 150, WALK, 0, 5_400, 3_600, null, 0, 600, false, 0),
            "C04 status=delayedOutbound action=turnbackInPlace length=220 deboard=30 endChange=236 cabin=60 required=266 buffer=210 recovered=0 outbound=56 hold=266 flags=-",
        ),
        TerminusTurnaroundAuditCase(
            "C05", "S03", input(LE, 9, 200, 540, 0, WALK, 0, 4_200, 4_500, null, 0, 1_200, false, 0),
            "C05 status=onTime action=turnbackInPlace length=189 deboard=90 endChange=212 cabin=420 required=510 buffer=540 recovered=0 outbound=0 hold=540 flags=-",
        ),
        TerminusTurnaroundAuditCase(
            "C06", "S04", input(LE, 9, 200, 540, 240, WALK, 0, 4_200, 4_500, null, 0, 1_200, false, 0),
            "C06 status=delayedOutbound action=turnbackInPlace length=189 deboard=90 endChange=212 cabin=300 required=390 buffer=300 recovered=120 outbound=90 hold=390 flags=minorCleaningSkipped",
        ),
        TerminusTurnaroundAuditCase(
            "C07", "S05", input(TR, 12, 260, 1_800, 840, RELAY, 0, 0, 13_200, null, 900, 1_500, true, 12),
            "C07 status=reserveSubstituted action=shuntToPocketAndDispatchReserve length=240 deboard=120 endChange=30 cabin=840 required=960 buffer=960 recovered=60 outbound=0 hold=300 flags=minorCleaningSkipped,faultHold,holdLimitExceeded,shuntedToPocket",
        ),
        TerminusTurnaroundAuditCase(
            "C08", "S05", input(TR, 12, 260, 1_800, 840, RELAY, 0, 0, 13_200, null, 900, 1_500, true, 0),
            "C08 status=returnRunCancelled action=cancelReturnRunWithNotice length=240 deboard=120 endChange=30 cabin=840 required=960 buffer=960 recovered=60 outbound=0 hold=300 flags=minorCleaningSkipped,faultHold,holdLimitExceeded,shuntedToPocket",
        ),
        TerminusTurnaroundAuditCase(
            "C09", "S06", input(TL, 3, 80, 900, 0, WALK, 0, 3_600, 2_400, null, 1_800, 1_200, false, 0),
            "C09 status=returnRunCancelled action=cancelReturnRunWithNotice length=60 deboard=60 endChange=108 cabin=180 required=240 buffer=900 recovered=0 outbound=0 hold=168 flags=faultHold,holdLimitExceeded,deadheadToDepot",
        ),
        TerminusTurnaroundAuditCase(
            "C10", "S07", input(UC, 8, 220, 420, 0, WALK, 0, 3_600, 2_700, null, 1_800, 900, true, 4),
            "C10 status=reserveSubstituted action=shuntToPocketAndDispatchReserve length=160 deboard=30 endChange=188 cabin=60 required=218 buffer=420 recovered=0 outbound=210 hold=210 flags=faultHold,holdLimitExceeded,shuntedToPocket,reducedFormation",
        ),
        TerminusTurnaroundAuditCase(
            "C11", "S07", input(UC, 8, 220, 420, 0, WALK, 0, 3_600, 2_700, null, 1_800, 900, true, 3),
            "C11 status=returnRunCancelled action=cancelReturnRunWithNotice length=160 deboard=30 endChange=188 cabin=60 required=218 buffer=420 recovered=0 outbound=0 hold=210 flags=faultHold,holdLimitExceeded,shuntedToPocket,reserveTooShort",
        ),
        TerminusTurnaroundAuditCase(
            "C12", "S08", input(TR, 8, 200, 1_500, 1_200, WALK, 0, 3_000, 7_800, null, 0, 1_800, true, 0),
            "C12 status=delayedOutbound action=turnbackInPlace length=160 deboard=120 endChange=188 cabin=900 required=1020 buffer=300 recovered=0 outbound=720 hold=1020 flags=cleaningSkipCapExceeded",
        ),
        TerminusTurnaroundAuditCase(
            "C13", "S09", input(UC, 6, 140, 240, 0, WALK, 0, 9_000, 2_400, 300, 0, 600, false, 0),
            "C13 status=delayedOutbound action=turnbackInPlace length=120 deboard=30 endChange=330 cabin=60 required=360 buffer=240 recovered=0 outbound=120 hold=360 flags=crewDutyLimit,reliefCrewCalled",
        ),
        TerminusTurnaroundAuditCase(
            "C14", "S10", input(LE, 12, 260, 600, 0, WALK, 1, 6_000, 9_000, null, 0, 900, true, 0),
            "C14 status=onTime action=turnbackInPlace length=252 deboard=90 endChange=30 cabin=420 required=510 buffer=600 recovered=0 outbound=0 hold=600 flags=crewDutyLimit,crewReliefAssigned",
        ),
        TerminusTurnaroundAuditCase(
            "C15", "S11", input(TL, -2, 200, 600, 0, WALK, 0, 0, 1_800, null, 0, 900, false, 0),
            "C15 status=rejected action=- length=0 deboard=0 endChange=0 cabin=0 required=0 buffer=0 recovered=0 outbound=0 hold=0 flags=invalidCars",
        ),
        TerminusTurnaroundAuditCase(
            "C16", "S12", input(TL, 4, 0, 600, 0, WALK, 0, 0, 1_800, null, 0, 900, false, 0),
            "C16 status=rejected action=- length=0 deboard=0 endChange=0 cabin=0 required=0 buffer=0 recovered=0 outbound=0 hold=0 flags=noPlatform",
        ),
    )

    /** What is wrong with the registry; empty when it holds together. */
    fun problems(): List<String> {
        val found = ArrayList<String>()
        if (PERMILLE_SCALE != 1_000) found.add("permilleScale is not 1000")
        if (CREW_WALK_SPEED_PERMILLE_MPS <= 0) found.add("crewWalkSpeedPermilleMps is not positive")
        if (!(RELAY_HANDOFF_SEC < CAB_LOCK_SETUP_SEC)) found.add("a relay handoff is not quicker than locking and setting up a cab")
        if (!(MIN_RESERVE_FORMATION_PERMILLE > 0 && MIN_RESERVE_FORMATION_PERMILLE <= PERMILLE_SCALE)) {
            found.add("minReserveFormationPermille is outside 1 ... 1000")
        }
        for (stockClass in TerminusTurnaroundStockClass.entries) {
            val p = profile(stockClass)
            if (p.carLengthM <= 0) found.add("${stockClass.raw} car length is not positive")
            if (p.cabinMinorSec !in 0..p.cabinFullSec) found.add("${stockClass.raw} minor cleaning is outside 0 ... the full clean")
            if (p.deboardClearanceSec <= 0 || p.maxContinuousDutySec <= 0) found.add("${stockClass.raw} clearance or duty is not positive")
        }
        val names = HashSet<String>()
        for (constant in constants) if (!names.add(constant.name)) found.add("constant ${constant.name} listed twice")
        val gameDefaults = pendingConstants.map { it.name }.toSet()
        val pendingGameDefaults = pendingAssumptions.filter { it.classification == "gameDefault" }.map { it.key }.toSet()
        if (gameDefaults != pendingGameDefaults) found.add("pendingAssumptions do not list exactly the gameDefault constants")
        for (item in pendingAssumptions) {
            if (item.classification != "gameDefault" && item.classification != "exactMath") {
                found.add("assumption ${item.key} is classified ${item.classification}")
            }
        }
        if (pendingAssumptions.map { it.key }.toSet().size != pendingAssumptions.size) found.add("an assumption is listed twice")
        if (standardScenarios.size != 12) found.add("${standardScenarios.size} scenarios, not 12")
        if (standardAuditCases.size != 16) found.add("${standardAuditCases.size} cases, not 16")
        if (standardScenarios.map { it.id }.toSet().size != standardScenarios.size) found.add("duplicate scenario id")
        if (standardAuditCases.map { it.id }.toSet().size != standardAuditCases.size) found.add("duplicate case id")
        if (standardScenarios.map { it.region }.toSet() != TerminusTurnaroundRegion.entries.toSet()) found.add("a region has no scenario")
        if (standardScenarios.map { it.focus }.toSet() != TerminusTurnaroundFocus.entries.toSet()) found.add("a rule has no scenario")
        standardAuditCases.forEachIndexed { index, item ->
            val id = "C" + (if (index + 1 < 10) "0" else "") + (index + 1)
            if (item.id != id) found.add("case ${index + 1} is ${item.id}, not $id")
            if (!item.expectedLine.startsWith(item.id + " ")) found.add("${item.id} line does not start with its id")
            val scenario = standardScenarios.firstOrNull { it.id == item.scenarioId }
            if (scenario == null) {
                found.add("${item.id} names unknown scenario ${item.scenarioId}")
            } else if (!scenario.caseIds.contains(item.id)) {
                found.add("${scenario.id} does not list ${item.id}")
            }
        }
        for (scenario in standardScenarios) {
            if (scenario.caseIds.isEmpty()) found.add("${scenario.id} has no case")
            for (caseId in scenario.caseIds) {
                if (standardAuditCases.none { it.id == caseId && it.scenarioId == scenario.id }) {
                    found.add("${scenario.id} lists $caseId, which is not its case")
                }
            }
        }
        return found
    }
}

/** The turnaround engine (iOS `TerminusTurnaroundCrewEngine`). */
object TerminusTurnaroundCrewEngine {
    private val Spec = TerminusTurnaroundCrewSpec

    /** `cars × carLengthM`. */
    fun trainLengthM(cars: Int, stockClass: TerminusTurnaroundStockClass): Int = cars * Spec.profile(stockClass).carLengthM

    /** `ceil(trainLengthM × 1000 / crewWalkSpeedPermilleMps)`: the driver's walk from one cab to the other. */
    fun crewWalkSec(trainLengthM: Int): Int =
        (trainLengthM * TerminusTurnaroundCrewSpec.PERMILLE_SCALE + TerminusTurnaroundCrewSpec.CREW_WALK_SPEED_PERMILLE_MPS - 1) /
            TerminusTurnaroundCrewSpec.CREW_WALK_SPEED_PERMILLE_MPS

    /** The same driver walking to the other cab and setting it up. */
    fun sameDriverEndChangeSec(trainLengthM: Int): Int = crewWalkSec(trainLengthM) + TerminusTurnaroundCrewSpec.CAB_LOCK_SETUP_SEC

    /** What a relay driver at the other end saves over the walk. */
    fun relaySavingSec(trainLengthM: Int): Int = sameDriverEndChangeSec(trainLengthM) - TerminusTurnaroundCrewSpec.RELAY_HANDOFF_SEC

    /** `deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)`. */
    fun requiredTurnaroundSec(deboardClearanceSec: Int, endChangeSec: Int, cabinTurnaroundSec: Int): Int =
        deboardClearanceSec + maxOf(endChangeSec, cabinTurnaroundSec)

    /** Why the input cannot be decided; empty when it can. */
    fun validationFlags(input: TerminusTurnaroundInput): List<TurnaroundFlag> {
        val flags = ArrayList<TurnaroundFlag>()
        if (input.cars <= 0) flags.add(TurnaroundFlag.INVALID_CARS)
        val times = listOf(
            input.scheduledTurnaroundSec, input.crewOnDutySec, input.returnRunSec, input.faultHoldSec, input.reliefCrewEtaSec ?: 0,
        )
        if (times.any { it < 0 }) flags.add(TurnaroundFlag.INVALID_TIME)
        if (input.standbyRelayCrew < 0 || input.reserveCars < 0) flags.add(TurnaroundFlag.INVALID_COUNT)
        if (input.platformHoldLimitSec <= 0) flags.add(TurnaroundFlag.INVALID_HOLD_LIMIT)
        if (input.platformLengthM <= 0) {
            flags.add(TurnaroundFlag.NO_PLATFORM)
        } else if (input.cars > 0 && trainLengthM(input.cars, input.stockClass) > input.platformLengthM) {
            flags.add(TurnaroundFlag.TRAIN_LONGER_THAN_PLATFORM)
        }
        return flags
    }

    /** The decision for one train. */
    fun evaluate(input: TerminusTurnaroundInput): TurnaroundDecisionResult {
        val invalid = validationFlags(input)
        if (invalid.isNotEmpty()) {
            return TurnaroundDecisionResult(
                TurnaroundStatusCode.REJECTED, null, 0, 0, 0, 0, 0, 0, 0, 0, 0, ordered(invalid),
            )
        }
        val profile = Spec.profile(input.stockClass)
        val length = trainLengthM(input.cars, input.stockClass)
        val walk = sameDriverEndChangeSec(length)
        val deboard = profile.deboardClearanceSec
        val cabinFull = profile.cabinFullSec
        val buffer = input.scheduledTurnaroundSec - input.arrivalDelaySec
        val sameDriver = input.endChangePlan == TerminusTurnaroundEndChangePlan.SAME_DRIVER_WALK
        val flags = ArrayList<TurnaroundFlag>()
        val handoff = TerminusTurnaroundCrewSpec.RELAY_HANDOFF_SEC

        // The plan as the timetable has it.
        var endChange = if (sameDriver) walk else handoff
        val planned = requiredTurnaroundSec(deboard, endChange, cabinFull)

        // Rule 3, the crew: a driver who would pass the duty limit on the run back is relieved.
        var relayed = !sameDriver
        var crewForReturn = true
        if (sameDriver && input.crewOnDutySec + maxOf(planned, buffer) + input.returnRunSec > profile.maxContinuousDutySec) {
            flags.add(TurnaroundFlag.CREW_DUTY_LIMIT)
            val eta = input.reliefCrewEtaSec
            if (input.standbyRelayCrew >= 1) {
                endChange = handoff
                relayed = true
                flags.add(TurnaroundFlag.CREW_RELIEF_ASSIGNED)
            } else if (eta != null) {
                endChange = eta + handoff
                relayed = true
                flags.add(TurnaroundFlag.RELIEF_CREW_CALLED)
            } else {
                crewForReturn = false
                flags.add(TurnaroundFlag.NO_RELIEF_CREW)
            }
        }

        // Rule 2, a late arrival: first the standby driver, then the minor cleaning.
        var cabin = cabinFull
        val base = requiredTurnaroundSec(deboard, endChange, cabin)
        var measures = false
        if (crewForReturn) {
            if (base > buffer && !relayed && input.standbyRelayCrew >= 1 && deboard + maxOf(handoff, cabin) < base) {
                endChange = handoff
                flags.add(TurnaroundFlag.CREW_RELAY_SWAP)
                measures = true
            }
            val afterRelay = deboard + maxOf(endChange, cabin)
            if (afterRelay > buffer && profile.cabinMinorSec > 0) {
                if (input.arrivalDelaySec <= TerminusTurnaroundCrewSpec.CLEANING_SKIP_DELAY_CAP_SEC) {
                    val shortened = minOf(cabinFull, maxOf(profile.cabinEssentialSec, endChange, buffer - deboard))
                    if (shortened < cabinFull) {
                        cabin = shortened
                        flags.add(TurnaroundFlag.MINOR_CLEANING_SKIPPED)
                        measures = true
                    }
                } else {
                    flags.add(TurnaroundFlag.CLEANING_SKIP_CAP_EXCEEDED)
                }
            }
        }
        val required = requiredTurnaroundSec(deboard, endChange, cabin)
        if (input.faultHoldSec > 0) flags.add(TurnaroundFlag.FAULT_HOLD)
        val ready = required + input.faultHoldSec

        // Rule 3, the platform: turn in place, or clear it.
        fun clearPlatform(): Int {
            if (input.pocketSidingFree) {
                flags.add(TurnaroundFlag.SHUNTED_TO_POCKET)
                return deboard + TerminusTurnaroundCrewSpec.POCKET_SHUNT_SEC
            }
            flags.add(TurnaroundFlag.DEADHEAD_TO_DEPOT)
            return deboard + endChange
        }
        val status: TurnaroundStatusCode
        val action: TurnaroundAction
        var outbound = 0
        var hold: Int
        if (!crewForReturn) {
            hold = clearPlatform()
            status = TurnaroundStatusCode.RETURN_RUN_CANCELLED
            action = TurnaroundAction.CANCEL_RETURN_RUN_WITH_NOTICE
        } else {
            hold = maxOf(ready, buffer)
            if (hold <= input.platformHoldLimitSec) {
                action = TurnaroundAction.TURNBACK_IN_PLACE
                outbound = maxOf(0, ready - buffer)
                status = if (outbound > 0) {
                    TurnaroundStatusCode.DELAYED_OUTBOUND
                } else if (measures) {
                    TurnaroundStatusCode.RECOVERED
                } else {
                    TurnaroundStatusCode.ON_TIME
                }
            } else {
                flags.add(TurnaroundFlag.HOLD_LIMIT_EXCEEDED)
                var reserveFits = false
                if (input.pocketSidingFree && input.reserveCars > 0) {
                    if (input.reserveCars * TerminusTurnaroundCrewSpec.PERMILLE_SCALE <
                        input.cars * TerminusTurnaroundCrewSpec.MIN_RESERVE_FORMATION_PERMILLE
                    ) {
                        flags.add(TurnaroundFlag.RESERVE_TOO_SHORT)
                    } else if (input.reserveCars * profile.carLengthM > input.platformLengthM) {
                        flags.add(TurnaroundFlag.RESERVE_TOO_LONG)
                    } else {
                        reserveFits = true
                    }
                }
                hold = clearPlatform()
                if (reserveFits) {
                    if (input.reserveCars < input.cars) flags.add(TurnaroundFlag.REDUCED_FORMATION)
                    status = TurnaroundStatusCode.RESERVE_SUBSTITUTED
                    action = TurnaroundAction.SHUNT_TO_POCKET_AND_DISPATCH_RESERVE
                    outbound = maxOf(
                        0,
                        deboard + TerminusTurnaroundCrewSpec.POCKET_SHUNT_SEC + TerminusTurnaroundCrewSpec.RESERVE_ENTRY_SEC - buffer,
                    )
                } else {
                    status = TurnaroundStatusCode.RETURN_RUN_CANCELLED
                    action = TurnaroundAction.CANCEL_RETURN_RUN_WITH_NOTICE
                }
            }
        }
        return TurnaroundDecisionResult(
            statusCode = status, selectedAction = action, trainLengthM = length,
            deboardClearanceSec = deboard, endChangeSec = endChange, cabinTurnaroundSec = cabin,
            requiredTurnaroundSec = required, availableBufferSec = buffer,
            recoveredSec = base - required, outboundDelaySec = outbound,
            platformHoldSec = hold, flags = ordered(flags),
        )
    }

    /** The flags in [TurnaroundFlag]'s order, each once. */
    fun ordered(flags: List<TurnaroundFlag>): List<TurnaroundFlag> = TurnaroundFlag.entries.filter { flags.contains(it) }

    /** The one-line form of a result, as the decision and the audit print it. */
    fun canonicalSummary(id: String, result: TurnaroundDecisionResult): String {
        val r = result
        val flags = if (r.flags.isEmpty()) "-" else r.flags.joinToString(",") { it.raw }
        return "$id status=${r.statusCode.raw} action=${r.selectedAction?.raw ?: "-"} " +
            "length=${r.trainLengthM} deboard=${r.deboardClearanceSec} endChange=${r.endChangeSec} " +
            "cabin=${r.cabinTurnaroundSec} required=${r.requiredTurnaroundSec} buffer=${r.availableBufferSec} " +
            "recovered=${r.recoveredSec} outbound=${r.outboundDelaySec} hold=${r.platformHoldSec} flags=$flags"
    }

    /** The line a worked case gives now. */
    fun canonicalSummary(auditCase: TerminusTurnaroundAuditCase): String = canonicalSummary(auditCase.id, evaluate(auditCase.input))

    /** Every worked case run again against its expected line. */
    fun auditStandardCases(): List<TerminusTurnaroundAuditOutcome> =
        TerminusTurnaroundCrewSpec.standardAuditCases.map {
            TerminusTurnaroundAuditOutcome(it.id, it.expectedLine, canonicalSummary(it))
        }
}
