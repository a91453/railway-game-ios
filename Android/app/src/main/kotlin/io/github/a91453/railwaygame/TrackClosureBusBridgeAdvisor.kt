package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.BusBridgeConstants as C

/**
 * Decision 1720: the replacement-bus and two-end turnback estimates for a
 * closed section, a port of iOS
 * `Sources/GamePresentation/TrackClosureBusBridgeAdvisor.swift` (decisions
 * 1631 and 1655) with the engine it runs on,
 * `TaiwanRailDisasterBusBridgeEngine.swift` and the contract values of
 * `TaiwanRailDisasterBusBridgeSpec.swift` (decision 1564). Whole numbers
 * only, in `Long` as Swift's 64-bit `Int`; an input outside its range is
 * refused, never clamped. Pure Kotlin: the caller hands in a snapshot of the
 * network ([BusBridgeNetwork]); nothing here reads or changes GameCore.
 */

// MARK: - Contract values (decision 1564)

object BusBridgeConstants {
    const val DEFAULT_BUS_CAPACITY_PAX = 42L
    const val STANDING_PAX_ALLOWED = 0L
    const val MAX_BUS_SEATS_PAX = 60L
    const val DEFAULT_TURN_LOAD_SEC = 600L
    const val DEFAULT_TURN_UNLOAD_SEC = 300L
    const val BRIDGE_ONLY_MAX_DRAIN_MIN = 90L
    const val SUSPEND_TICKETING_CUT_PERMILLE = 700L
    const val BASE_DISPATCH_FEE_NTD = 6_000L
    const val PER_KM_FEE_NTD = 40L
    const val DRIVER_SHIFT_SEC = 28_800L
    const val OVERTIME_NTD_PER_HOUR = 300L
    const val EMERGENCY_CALLOUT_PERMILLE = 1_500L
    const val SECONDS_PER_HOUR = 3_600L
    const val SECONDS_PER_MINUTE = 60L
    const val METERS_PER_KILOMETER = 1_000L
    const val PERMILLE_DENOMINATOR = 1_000L
    const val DISASTER_REFUND_FEE_NTD = 0L
    const val DISASTER_REPUTATION_PENALTY = 0L
    const val PASSENGER_EXTRA_FARE_NTD = 0L
    const val MAXIMUM_INPUT_VALUE = 1_000_000L
    const val MAXIMUM_BUSES = 10_000L
}

enum class BusBridgeRailOperator(val raw: String) { TRA("tra"), THSR("thsr") }

enum class BusBridgeAlternateTrunk(val raw: String) {
    NO_ALTERNATE("noAlternate"),
    COAST_LINE("coastLine"),
    MOUNTAIN_LINE("mountainLine"),
    TRA_WEST_TRUNK("traWestTrunk"),
    THSR("thsr"),
}

enum class BusBridgeGuidance(val raw: String) {
    BUS_BRIDGE_ONLY("busBridgeOnly"),
    REROUTE_VIA_OTHER_TRUNK("rerouteViaOtherTrunk"),
    SUSPEND_ORIGIN_TICKETING("suspendOriginTicketing"),
    EMERGENCY_EVAC_WITH_REFUND("emergencyEvacWithRefund"),
}

data class BusBridgeAlternateRule(val alternate: BusBridgeAlternateTrunk, val minSparePaxPerHour: Long)

data class BusBridgeRequest(
    val corridorId: String,
    val railOperator: BusBridgeRailOperator,
    val roadOpen: Boolean,
    val outboundSec: Long,
    val turnLoadSec: Long,
    val returnSec: Long,
    val turnUnloadSec: Long,
    val targetHeadwaySec: Long,
    val availableBuses: Long,
    val busCapacityPax: Long,
    val standingPax: Long,
    val strandedPax: Long,
    val arrivalRatePerHour: Long,
    val alternate: BusBridgeAlternateTrunk,
    val alternateSparePaxPerHour: Long,
)

data class BusBridgeTurnbackSide(
    val station: String,
    val chainageMeters: Long,
    val turnbackTracks: Long,
    val runSec: Long,
    val turnaroundSec: Long,
)

data class BusBridgeTurnbackRequest(
    val corridorId: String,
    val blockedFromMeters: Long,
    val blockedToMeters: Long,
    val north: BusBridgeTurnbackSide,
    val south: BusBridgeTurnbackSide?,
    val scheduledPairsPerHour: Long,
    val availableTrainsets: Long,
)

data class BusBridgeOperatorShare(val operatorId: String, val buses: Long)

data class BusBridgeSettlementRequest(
    val corridorId: String,
    val operators: List<BusBridgeOperatorShare>,
    val tripsOperated: Long,
    val tripMeters: Long,
    val serviceSecPerBus: Long,
    val emergencyCallout: Boolean,
    val requestedPassengerExtraFareNtd: Long,
)

/** One pinned audit case of decision 1564. */
sealed class BusBridgeAuditInput {
    data class Bridge(val request: BusBridgeRequest) : BusBridgeAuditInput()
    data class Turnback(val request: BusBridgeTurnbackRequest) : BusBridgeAuditInput()
    data class Settlement(val request: BusBridgeSettlementRequest) : BusBridgeAuditInput()
}

data class BusBridgeAuditCase(val id: String, val input: BusBridgeAuditInput, val expected: String)

/** Why the engine refused an input (iOS `TaiwanRailDisasterBusBridgeError`). */
sealed class BusBridgeError(val auditText: String) : Exception(auditText) {
    class OutOfRange(val field: String) : BusBridgeError("outOfRange field=$field")
    class InvalidIdentifier(val identifier: String) : BusBridgeError("invalidIdentifier")
    class StandingNotAllowed : BusBridgeError("standingNotAllowed")
    class SpareSeatsWithoutAlternate : BusBridgeError("spareSeatsWithoutAlternate")
    class NoTurnbackTrack(val station: String) : BusBridgeError("noTurnbackTrack station=$station")
    class TurnbackInsideBlockedCorridor(val station: String) :
        BusBridgeError("turnbackInsideBlockedCorridor station=$station")
    class NoOperators : BusBridgeError("noOperators")
    class DuplicateOperator(val operatorId: String) : BusBridgeError("duplicateOperator")
    class PassengerExtraFareForbidden : BusBridgeError("passengerExtraFareForbidden")
}

object BusBridgeSpec {
    /** The spare seats each other trunk must offer (game defaults). */
    val alternateRules: List<BusBridgeAlternateRule> = listOf(
        BusBridgeAlternateRule(BusBridgeAlternateTrunk.COAST_LINE, 200),
        BusBridgeAlternateRule(BusBridgeAlternateTrunk.MOUNTAIN_LINE, 200),
        BusBridgeAlternateRule(BusBridgeAlternateTrunk.TRA_WEST_TRUNK, 300),
        BusBridgeAlternateRule(BusBridgeAlternateTrunk.THSR, 300),
    )

    private fun bridge(
        id: String, op: BusBridgeRailOperator, road: Boolean, out: Long, load: Long, back: Long, unload: Long,
        headway: Long, buses: Long, standing: Long, stranded: Long, arrival: Long,
        alternate: BusBridgeAlternateTrunk = BusBridgeAlternateTrunk.NO_ALTERNATE, spare: Long = 0,
    ) = BusBridgeAuditInput.Bridge(
        BusBridgeRequest(id, op, road, out, load, back, unload, headway, buses, 42, standing, stranded, arrival, alternate, spare),
    )

    private val tra = BusBridgeRailOperator.TRA
    private val thsr = BusBridgeRailOperator.THSR

    /** The sixteen pinned cases of decision 1564, inputs and printed lines as iOS pins them. */
    val standardAuditCases: List<BusBridgeAuditCase> = listOf(
        BusBridgeAuditCase(
            "C01", bridge("suao-hualien", tra, true, 5_700, 600, 5_400, 300, 600, 18, 0, 1_200, 480),
            "C01 bridge corridor=suao-hualien operator=tra road=open cycle=12000s required=20 available=18 dispatched=18 shortfall=2 headway=667s tripsPerHour=5 capacity=210pph stranded=1200 arrival=480pph net=-270pph drain=diverging guidance=suspendOriginTicketing alternate=noAlternate spare=0pph afterNet=66pph after=1091min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd",
        ),
        BusBridgeAuditCase(
            "C02",
            BusBridgeAuditInput.Turnback(
                BusBridgeTurnbackRequest(
                    "suao-hualien", 0, 79_200, BusBridgeTurnbackSide("蘇澳新", 0, 2, 7_200, 900),
                    BusBridgeTurnbackSide("花蓮", 79_200, 3, 9_000, 900), 3, 24,
                ),
            ),
            "C02 turnback corridor=suao-hualien blocked=0m..79200m scheduled=3 available=24 north=蘇澳新@0m cycle=16200s need=14 got=10 pairs=2 south=花蓮@79200m cycle=19800s need=17 got=14 pairs=2 spare=0 guard=true",
        ),
        BusBridgeAuditCase(
            "C03", bridge("fenglin-yuli", tra, true, 3_000, 600, 2_700, 300, 900, 10, 0, 100, 90),
            "C03 bridge corridor=fenglin-yuli operator=tra road=open cycle=6600s required=8 available=10 dispatched=8 shortfall=0 headway=900s tripsPerHour=4 capacity=168pph stranded=100 arrival=90pph net=78pph drain=77min guidance=busBridgeOnly alternate=noAlternate spare=0pph afterNet=78pph after=77min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd",
        ),
        BusBridgeAuditCase(
            "C04",
            BusBridgeAuditInput.Turnback(
                BusBridgeTurnbackRequest(
                    "fenglin-yuli", 39_200, 87_600, BusBridgeTurnbackSide("鳳林", 39_200, 1, 2_400, 600),
                    BusBridgeTurnbackSide("玉里", 87_600, 2, 4_800, 600), 2, 12,
                ),
            ),
            "C04 turnback corridor=fenglin-yuli blocked=39200m..87600m scheduled=2 available=12 north=鳳林@39200m cycle=6000s need=4 got=4 pairs=2 south=玉里@87600m cycle=10800s need=6 got=6 pairs=2 spare=2 guard=true",
        ),
        BusBridgeAuditCase(
            "C05", bridge("zhuoshui-checheng", tra, false, 1_500, 600, 1_500, 300, 1_800, 6, 0, 80, 40),
            "C05 bridge corridor=zhuoshui-checheng operator=tra road=closed cycle=3900s required=3 available=6 dispatched=0 shortfall=3 headway=- tripsPerHour=0 capacity=0pph stranded=80 arrival=40pph net=-40pph drain=diverging guidance=emergencyEvacWithRefund alternate=noAlternate spare=0pph afterNet=- after=- refund=all fee=0ntd reputation=0 extraFare=0ntd",
        ),
        BusBridgeAuditCase(
            "C06",
            BusBridgeAuditInput.Turnback(
                BusBridgeTurnbackRequest(
                    "zhuoshui-checheng", 10_500, 29_700, BusBridgeTurnbackSide("濁水", 10_500, 1, 900, 300), null, 1, 1,
                ),
            ),
            "C06 turnback corridor=zhuoshui-checheng blocked=10500m..29700m scheduled=1 available=1 north=濁水@10500m cycle=2400s need=1 got=1 pairs=1 south=none spare=0 guard=true",
        ),
        BusBridgeAuditCase(
            "C07",
            bridge(
                "thsr-miaoli-taichung", thsr, true, 3_000, 600, 2_700, 300, 300, 12, 0, 3_000, 2_400,
                BusBridgeAlternateTrunk.TRA_WEST_TRUNK, 2_600,
            ),
            "C07 bridge corridor=thsr-miaoli-taichung operator=thsr road=open cycle=6600s required=22 available=12 dispatched=12 shortfall=10 headway=550s tripsPerHour=6 capacity=252pph stranded=3000 arrival=2400pph net=-2148pph drain=diverging guidance=rerouteViaOtherTrunk alternate=traWestTrunk spare=2600pph afterNet=452pph after=399min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd",
        ),
        BusBridgeAuditCase(
            "C08",
            BusBridgeAuditInput.Turnback(
                BusBridgeTurnbackRequest(
                    "thsr-miaoli-taichung", 104_900, 165_700, BusBridgeTurnbackSide("苗栗", 104_900, 2, 2_700, 900),
                    BusBridgeTurnbackSide("台中", 165_700, 4, 3_600, 900), 6, 22,
                ),
            ),
            "C08 turnback corridor=thsr-miaoli-taichung blocked=104900m..165700m scheduled=6 available=22 north=苗栗@104900m cycle=7200s need=12 got=9 pairs=4 south=台中@165700m cycle=9000s need=15 got=13 pairs=5 spare=0 guard=true",
        ),
        BusBridgeAuditCase(
            "C09",
            bridge(
                "sanyi-fengyuan", tra, true, 2_400, 600, 2_100, 300, 600, 9, 0, 400, 360,
                BusBridgeAlternateTrunk.COAST_LINE, 500,
            ),
            "C09 bridge corridor=sanyi-fengyuan operator=tra road=open cycle=5400s required=9 available=9 dispatched=9 shortfall=0 headway=600s tripsPerHour=6 capacity=252pph stranded=400 arrival=360pph net=-108pph drain=diverging guidance=rerouteViaOtherTrunk alternate=coastLine spare=500pph afterNet=392pph after=62min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd",
        ),
        BusBridgeAuditCase(
            "C10",
            BusBridgeAuditInput.Settlement(
                BusBridgeSettlementRequest(
                    "fangliao-dawu", listOf(BusBridgeOperatorShare("pingtung-bus", 8), BusBridgeOperatorShare("dingdong-bus", 6)),
                    170, 52_000, 36_000, true, 0,
                ),
            ),
            "C10 settlement corridor=fangliao-dawu buses=14 trips=170 tripMeters=52000 callout=emergency base=126000ntd mileage=353600ntd overtimeSec=7200s overtime=8400ntd payable=488000ntd split=[pingtung-bus:278858,dingdong-bus:209142] extraFare=0ntd",
        ),
        BusBridgeAuditCase(
            "C11", bridge("mudan-dali", tra, true, 1_800, 600, 1_800, 300, 600, 5, 0, 60, 100),
            "C11 bridge corridor=mudan-dali operator=tra road=open cycle=4500s required=8 available=5 dispatched=5 shortfall=3 headway=900s tripsPerHour=4 capacity=168pph stranded=60 arrival=100pph net=68pph drain=53min guidance=busBridgeOnly alternate=noAlternate spare=0pph afterNet=68pph after=53min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd",
        ),
        BusBridgeAuditCase(
            "C12", bridge("shifen-jingtong", tra, true, 1_200, 600, 1_200, 300, 900, 4, 8, 150, 120),
            "C12 bridge corridor=shifen-jingtong rejected=standingNotAllowed",
        ),
        BusBridgeAuditCase(
            "C13", bridge("zhudong-neiwan", tra, true, 1_500, 600, 1_500, 300, 1_200, 4, 0, -30, 60),
            "C13 bridge corridor=zhudong-neiwan rejected=outOfRange field=strandedPax",
        ),
        BusBridgeAuditCase(
            "C14",
            BusBridgeAuditInput.Turnback(
                BusBridgeTurnbackRequest(
                    "thsr-chiayi-tainan", 251_600, 314_000, BusBridgeTurnbackSide("嘉義", 251_600, 2, 4_800, 900),
                    BusBridgeTurnbackSide("台南", 299_000, 2, 900, 900), 6, 20,
                ),
            ),
            "C14 turnback corridor=thsr-chiayi-tainan rejected=turnbackInsideBlockedCorridor station=台南",
        ),
        BusBridgeAuditCase(
            "C15",
            BusBridgeAuditInput.Settlement(
                BusBridgeSettlementRequest("dajia-rinan", listOf(BusBridgeOperatorShare("fengyuan-bus", 5)), 80, 9_000, 18_000, false, 50),
            ),
            "C15 settlement corridor=dajia-rinan rejected=passengerExtraFareForbidden",
        ),
        BusBridgeAuditCase(
            "C16",
            BusBridgeAuditInput.Settlement(
                BusBridgeSettlementRequest("thsr-hsinchu-miaoli", listOf(BusBridgeOperatorShare("kuo-kuang", 10)), 60, 38_000, 21_600, false, 0),
            ),
            "C16 settlement corridor=thsr-hsinchu-miaoli buses=10 trips=60 tripMeters=38000 callout=normal base=60000ntd mileage=91200ntd overtimeSec=0s overtime=0ntd payable=151200ntd split=[kuo-kuang:151200] extraFare=0ntd",
        ),
    )
}

// MARK: - The engine (iOS TaiwanRailDisasterBusBridgeEngine)

object BusBridgeEngine {
    /** The coach fleet of a bridge (rule 1). */
    data class FleetPlan(
        val cycleSec: Long,
        val requiredBuses: Long,
        val dispatchedBuses: Long,
        val shortfallBuses: Long,
        /** `null` when no coach runs. */
        val headwaySec: Long?,
        val tripsPerHour: Long,
        val hourlyCapacityPax: Long,
    )

    /** The queue, the guidance and what follows from it (rule 2). */
    data class BridgeEvaluation(
        val fleet: FleetPlan,
        val netDrainPerHour: Long,
        /** `null` when the queue never drains. */
        val drainMin: Long?,
        val guidance: BusBridgeGuidance,
        /** The drain an hour once the guidance takes effect; `null` after an evacuation. */
        val afterNetDrainPerHour: Long?,
        /** `null` when it still never drains, or after an evacuation. */
        val afterDrainMin: Long?,
        val refundsAll: Boolean,
        val refundFeeNtd: Long,
        val reputationPenalty: Long,
        val passengerExtraFareNtd: Long,
    )

    data class TurnbackSidePlan(
        val station: String,
        val chainageMeters: Long,
        val cycleSec: Long,
        val trainsetsNeeded: Long,
        val trainsetsAssigned: Long,
        val pairsPerHour: Long,
    )

    data class TurnbackPlan(
        val north: TurnbackSidePlan,
        val south: TurnbackSidePlan?,
        val spareTrainsets: Long,
        /** Always true for a plan the engine returns; one that would cross the closure is refused. */
        val blockedCorridorGuard: Boolean,
    )

    data class OperatorPayment(val operatorId: String, val payableNtd: Long)

    data class SettlementResult(
        val totalBuses: Long,
        val baseNtd: Long,
        val mileageNtd: Long,
        val overtimeSecPerBus: Long,
        val overtimeNtd: Long,
        val payableNtd: Long,
        val split: List<OperatorPayment>,
        val passengerExtraFareNtd: Long,
    )

    /** Whole-number division rounded up, for non-negative numerators and positive denominators. */
    fun ceilDiv(numerator: Long, denominator: Long): Long = (numerator + denominator - 1) / denominator

    /** Minutes to clear `strandedPax` at `netDrainPerHour`; `null` when the queue never clears. */
    fun drainMinutes(strandedPax: Long, netDrainPerHour: Long): Long? {
        if (netDrainPerHour > 0) return ceilDiv(strandedPax * C.SECONDS_PER_MINUTE, netDrainPerHour)
        if (netDrainPerHour == 0L && strandedPax == 0L) return 0
        return null
    }

    fun fleet(request: BusBridgeRequest): FleetPlan {
        validate(request)
        val cycleSec = request.outboundSec + request.turnLoadSec + request.returnSec + request.turnUnloadSec
        val requiredBuses = ceilDiv(cycleSec, request.targetHeadwaySec)
        val dispatchedBuses = if (request.roadOpen) minOf(requiredBuses, request.availableBuses) else 0L
        if (dispatchedBuses <= 0) {
            return FleetPlan(cycleSec, requiredBuses, 0, requiredBuses, null, 0, 0)
        }
        val headwaySec = maxOf(request.targetHeadwaySec, ceilDiv(cycleSec, dispatchedBuses))
        val tripsPerHour = C.SECONDS_PER_HOUR / headwaySec
        return FleetPlan(
            cycleSec, requiredBuses, dispatchedBuses, requiredBuses - dispatchedBuses,
            headwaySec, tripsPerHour, tripsPerHour * request.busCapacityPax,
        )
    }

    fun evaluate(request: BusBridgeRequest): BridgeEvaluation {
        val plan = fleet(request)
        val capacity = plan.hourlyCapacityPax
        val net = capacity - request.arrivalRatePerHour
        val drain = drainMinutes(request.strandedPax, net)
        val rule = BusBridgeSpec.alternateRules.firstOrNull { it.alternate == request.alternate }
        val guidance: BusBridgeGuidance
        val afterNet: Long?
        if (capacity > 0 && drain != null && drain <= C.BRIDGE_ONLY_MAX_DRAIN_MIN) {
            guidance = BusBridgeGuidance.BUS_BRIDGE_ONLY
            afterNet = net
        } else if (rule != null && request.alternateSparePaxPerHour >= rule.minSparePaxPerHour) {
            guidance = BusBridgeGuidance.REROUTE_VIA_OTHER_TRUNK
            afterNet = capacity + request.alternateSparePaxPerHour - request.arrivalRatePerHour
        } else if (capacity > 0) {
            guidance = BusBridgeGuidance.SUSPEND_ORIGIN_TICKETING
            val stillArriving = ceilDiv(
                request.arrivalRatePerHour * (C.PERMILLE_DENOMINATOR - C.SUSPEND_TICKETING_CUT_PERMILLE),
                C.PERMILLE_DENOMINATOR,
            )
            afterNet = capacity - stillArriving
        } else {
            guidance = BusBridgeGuidance.EMERGENCY_EVAC_WITH_REFUND
            afterNet = null
        }
        val afterDrain = afterNet?.let { drainMinutes(request.strandedPax, it) }
        return BridgeEvaluation(
            plan, net, drain, guidance, afterNet, afterDrain,
            refundsAll = guidance == BusBridgeGuidance.EMERGENCY_EVAC_WITH_REFUND,
            refundFeeNtd = C.DISASTER_REFUND_FEE_NTD, reputationPenalty = C.DISASTER_REPUTATION_PENALTY,
            passengerExtraFareNtd = C.PASSENGER_EXTRA_FARE_NTD,
        )
    }

    fun turnback(request: BusBridgeTurnbackRequest): TurnbackPlan {
        validate(request)
        val pairs = request.scheduledPairsPerHour
        val northCycle = 2 * (request.north.runSec + request.north.turnaroundSec)
        val northNeed = ceilDiv(northCycle * pairs, C.SECONDS_PER_HOUR)
        val southCycle = request.south?.let { 2 * (it.runSec + it.turnaroundSec) }
        val southNeed = southCycle?.let { ceilDiv(it * pairs, C.SECONDS_PER_HOUR) } ?: 0L
        val available = request.availableTrainsets
        val northSets: Long
        val southSets: Long
        if (available >= northNeed + southNeed) {
            northSets = northNeed
            southSets = southNeed
        } else {
            // Short of sets: shared in proportion to need, rounded down for
            // the north side, the rest to the south side.
            northSets = available * northNeed / (northNeed + southNeed)
            southSets = available - northSets
        }
        fun sidePairs(sets: Long, cycle: Long): Long = minOf(pairs, sets * C.SECONDS_PER_HOUR / cycle)
        val north = TurnbackSidePlan(
            request.north.station, request.north.chainageMeters, northCycle, northNeed, northSets,
            sidePairs(northSets, northCycle),
        )
        val southSide = request.south
        val south = if (southSide != null && southCycle != null) {
            TurnbackSidePlan(southSide.station, southSide.chainageMeters, southCycle, southNeed, southSets, sidePairs(southSets, southCycle))
        } else {
            null
        }
        val guard = request.north.chainageMeters <= request.blockedFromMeters &&
            (southSide?.let { it.chainageMeters >= request.blockedToMeters } ?: true)
        return TurnbackPlan(north, south, available - northSets - (if (south == null) 0L else southSets), guard)
    }

    fun settle(request: BusBridgeSettlementRequest): SettlementResult {
        validate(request)
        val totalBuses = request.operators.sumOf { it.buses }
        val plainBase = totalBuses * C.BASE_DISPATCH_FEE_NTD
        val baseNtd = if (request.emergencyCallout) {
            ceilDiv(plainBase * C.EMERGENCY_CALLOUT_PERMILLE, C.PERMILLE_DENOMINATOR)
        } else {
            plainBase
        }
        val mileageNtd = ceilDiv(request.tripsOperated * request.tripMeters * C.PER_KM_FEE_NTD, C.METERS_PER_KILOMETER)
        val overtimeSecPerBus = maxOf(0L, request.serviceSecPerBus - C.DRIVER_SHIFT_SEC)
        val overtimeNtd = ceilDiv(overtimeSecPerBus * totalBuses * C.OVERTIME_NTD_PER_HOUR, C.SECONDS_PER_HOUR)
        val payableNtd = baseNtd + mileageNtd + overtimeNtd
        // Split by coaches sent, rounded down; the remainder goes to the first company.
        val shares = request.operators.map { payableNtd * it.buses / totalBuses }.toMutableList()
        shares[0] += payableNtd - shares.sum()
        val split = request.operators.zip(shares).map { (share, amount) -> OperatorPayment(share.operatorId, amount) }
        return SettlementResult(
            totalBuses, baseNtd, mileageNtd, overtimeSecPerBus, overtimeNtd, payableNtd, split,
            C.PASSENGER_EXTRA_FARE_NTD,
        )
    }

    // MARK: Audit lines

    /** The one line a case prints, as decision 1564 and its audit write it. */
    fun format(case: BusBridgeAuditCase): String = when (val input = case.input) {
        is BusBridgeAuditInput.Bridge -> {
            val head = "${case.id} bridge corridor=${input.request.corridorId}"
            try {
                head + " " + bridgeText(input.request, evaluate(input.request))
            } catch (error: BusBridgeError) {
                head + " rejected=" + error.auditText
            }
        }
        is BusBridgeAuditInput.Turnback -> {
            val head = "${case.id} turnback corridor=${input.request.corridorId}"
            try {
                head + " " + turnbackText(input.request, turnback(input.request))
            } catch (error: BusBridgeError) {
                head + " rejected=" + error.auditText
            }
        }
        is BusBridgeAuditInput.Settlement -> {
            val head = "${case.id} settlement corridor=${input.request.corridorId}"
            try {
                head + " " + settlementText(input.request, settle(input.request))
            } catch (error: BusBridgeError) {
                head + " rejected=" + error.auditText
            }
        }
    }

    /** Each case whose printed line differs from its pinned one, as `id: expected / actual`. */
    fun auditStandardCases(cases: List<BusBridgeAuditCase> = BusBridgeSpec.standardAuditCases): List<String> =
        cases.mapNotNull { case ->
            val actual = format(case)
            if (actual == case.expected) null else "${case.id}: ${case.expected} / $actual"
        }

    private fun minutesText(value: Long?): String = value?.let { "${it}min" } ?: "diverging"

    private fun bridgeText(request: BusBridgeRequest, result: BridgeEvaluation): String {
        val plan = result.fleet
        val headway = plan.headwaySec?.let { "${it}s" } ?: "-"
        val afterNet = result.afterNetDrainPerHour?.let { "${it}pph" } ?: "-"
        val after = if (result.afterNetDrainPerHour == null) "-" else minutesText(result.afterDrainMin)
        return listOf(
            "operator=" + request.railOperator.raw,
            "road=" + if (request.roadOpen) "open" else "closed",
            "cycle=${plan.cycleSec}s",
            "required=${plan.requiredBuses}",
            "available=${request.availableBuses}",
            "dispatched=${plan.dispatchedBuses}",
            "shortfall=${plan.shortfallBuses}",
            "headway=$headway",
            "tripsPerHour=${plan.tripsPerHour}",
            "capacity=${plan.hourlyCapacityPax}pph",
            "stranded=${request.strandedPax}",
            "arrival=${request.arrivalRatePerHour}pph",
            "net=${result.netDrainPerHour}pph",
            "drain=" + minutesText(result.drainMin),
            "guidance=" + result.guidance.raw,
            "alternate=" + request.alternate.raw,
            "spare=${request.alternateSparePaxPerHour}pph",
            "afterNet=$afterNet",
            "after=$after",
            "refund=" + if (result.refundsAll) "all" else "onRequest",
            "fee=${result.refundFeeNtd}ntd",
            "reputation=${result.reputationPenalty}",
            "extraFare=${result.passengerExtraFareNtd}ntd",
        ).joinToString(" ")
    }

    private fun sideText(side: TurnbackSidePlan): String =
        "${side.station}@${side.chainageMeters}m cycle=${side.cycleSec}s need=${side.trainsetsNeeded} " +
            "got=${side.trainsetsAssigned} pairs=${side.pairsPerHour}"

    private fun turnbackText(request: BusBridgeTurnbackRequest, plan: TurnbackPlan): String {
        val south = plan.south?.let(::sideText) ?: "none"
        return "blocked=${request.blockedFromMeters}m..${request.blockedToMeters}m scheduled=${request.scheduledPairsPerHour} " +
            "available=${request.availableTrainsets} north=" + sideText(plan.north) + " south=" + south +
            " spare=${plan.spareTrainsets} guard=" + if (plan.blockedCorridorGuard) "true" else "false"
    }

    private fun settlementText(request: BusBridgeSettlementRequest, result: SettlementResult): String {
        val split = result.split.joinToString(",") { "${it.operatorId}:${it.payableNtd}" }
        return "buses=${result.totalBuses} trips=${request.tripsOperated} tripMeters=${request.tripMeters} callout=" +
            (if (request.emergencyCallout) "emergency" else "normal") +
            " base=${result.baseNtd}ntd mileage=${result.mileageNtd}ntd overtimeSec=${result.overtimeSecPerBus}s " +
            "overtime=${result.overtimeNtd}ntd payable=${result.payableNtd}ntd split=[$split] " +
            "extraFare=${result.passengerExtraFareNtd}ntd"
    }

    // MARK: Validation

    private fun checkRange(value: Long, field: String, minimum: Long = 0, maximum: Long = C.MAXIMUM_INPUT_VALUE) {
        if (value < minimum || value > maximum) throw BusBridgeError.OutOfRange(field)
    }

    /** Lower-case ASCII letters, digits and hyphens, 1 to 32 of them. */
    private fun checkIdentifier(identifier: String) {
        val allowed = identifier.all { it in '0'..'9' || it in 'a'..'z' || it == '-' }
        if (identifier.isEmpty() || identifier.length > 32 || !allowed) throw BusBridgeError.InvalidIdentifier(identifier)
    }

    private fun validate(request: BusBridgeRequest) {
        checkIdentifier(request.corridorId)
        checkRange(request.outboundSec, "outboundSec", minimum = 1)
        checkRange(request.turnLoadSec, "turnLoadSec")
        checkRange(request.returnSec, "returnSec", minimum = 1)
        checkRange(request.turnUnloadSec, "turnUnloadSec")
        checkRange(request.targetHeadwaySec, "targetHeadwaySec", minimum = 1)
        checkRange(request.availableBuses, "availableBuses", maximum = C.MAXIMUM_BUSES)
        checkRange(request.busCapacityPax, "busCapacityPax", minimum = 1, maximum = C.MAX_BUS_SEATS_PAX)
        checkRange(request.standingPax, "standingPax")
        if (request.standingPax != C.STANDING_PAX_ALLOWED) throw BusBridgeError.StandingNotAllowed()
        checkRange(request.strandedPax, "strandedPax")
        checkRange(request.arrivalRatePerHour, "arrivalRatePerHour")
        checkRange(request.alternateSparePaxPerHour, "alternateSparePaxPerHour")
        if (request.alternate == BusBridgeAlternateTrunk.NO_ALTERNATE && request.alternateSparePaxPerHour > 0) {
            throw BusBridgeError.SpareSeatsWithoutAlternate()
        }
    }

    private fun validate(side: BusBridgeTurnbackSide) {
        // Swift counts characters; for the station tokens used (ASCII and CJK) code points are the same.
        val length = side.station.codePointCount(0, side.station.length)
        if (side.station.isEmpty() || length > 16) throw BusBridgeError.InvalidIdentifier(side.station)
        checkRange(side.chainageMeters, "chainageMeters")
        checkRange(side.turnbackTracks, "turnbackTracks")
        if (side.turnbackTracks <= 0) throw BusBridgeError.NoTurnbackTrack(side.station)
        checkRange(side.runSec, "runSec", minimum = 1)
        checkRange(side.turnaroundSec, "turnaroundSec")
    }

    private fun validate(request: BusBridgeTurnbackRequest) {
        checkIdentifier(request.corridorId)
        checkRange(request.blockedFromMeters, "blockedFromMeters")
        checkRange(request.blockedToMeters, "blockedToMeters", minimum = request.blockedFromMeters + 1)
        validate(request.north)
        request.south?.let { validate(it) }
        checkRange(request.scheduledPairsPerHour, "scheduledPairsPerHour")
        checkRange(request.availableTrainsets, "availableTrainsets", maximum = C.MAXIMUM_BUSES)
        // The guard: neither shuttle may turn back inside the closure.
        if (request.north.chainageMeters > request.blockedFromMeters) {
            throw BusBridgeError.TurnbackInsideBlockedCorridor(request.north.station)
        }
        val south = request.south
        if (south != null && south.chainageMeters < request.blockedToMeters) {
            throw BusBridgeError.TurnbackInsideBlockedCorridor(south.station)
        }
    }

    private fun validate(request: BusBridgeSettlementRequest) {
        checkIdentifier(request.corridorId)
        if (request.operators.isEmpty()) throw BusBridgeError.NoOperators()
        val seen = HashSet<String>()
        for (share in request.operators) {
            checkIdentifier(share.operatorId)
            checkRange(share.buses, "buses", minimum = 1, maximum = C.MAXIMUM_BUSES)
            if (!seen.add(share.operatorId)) throw BusBridgeError.DuplicateOperator(share.operatorId)
        }
        checkRange(request.operators.sumOf { it.buses }, "totalBuses", maximum = C.MAXIMUM_BUSES)
        checkRange(request.tripsOperated, "tripsOperated")
        checkRange(request.tripMeters, "tripMeters")
        checkRange(request.serviceSecPerBus, "serviceSecPerBus")
        checkRange(request.requestedPassengerExtraFareNtd, "requestedPassengerExtraFareNtd")
        if (request.requestedPassengerExtraFareNtd != C.PASSENGER_EXTRA_FARE_NTD) {
            throw BusBridgeError.PassengerExtraFareForbidden()
        }
    }
}

// MARK: - The network snapshot the advisor reads

/** Two adjacent calls of a line, by their index in the line's stops (iOS `LineDrivenParts.Leg`). */
data class BusBridgeLeg(val from: Int, val to: Int)

/** One driven leg of a journey: its calls and its path's length in world units. */
data class BusBridgeJourneyLeg(val from: Int, val to: Int, val distanceUnits: Long)

/** One way the line's trains run (iOS `LineJourney`). */
data class BusBridgeJourney(
    val legs: List<BusBridgeJourneyLeg>,
    val isRing: Boolean,
    val roundTripSeconds: Long,
    val terminalDwellSeconds: Long,
)

/** What of a line the trains can drive (iOS `LineDrivenParts`). */
data class BusBridgeDrivenParts(val journeys: List<BusBridgeJourney>, val broken: List<BusBridgeLeg>)

/** Riders waiting at a station for one line to one destination. */
data class BusBridgeWaitingGroup(val lineId: Long, val destination: Long, val count: Long)

/** One service line, with what GameCore answers about it now and with every closure open. */
data class BusBridgeLine(
    val id: Long,
    val name: String,
    /** Station ids in call order. */
    val stops: List<Long>,
    val isFreight: Boolean = false,
    val isHighSpeed: Boolean = false,
    val isRing: Boolean = false,
    val assignedTrains: Int = 0,
    /** `lineDrivenParts` of the world as it is. */
    val current: BusBridgeDrivenParts? = null,
    /** `lineDrivenParts` with every closed and closing edge opened again. */
    val open: BusBridgeDrivenParts? = null,
    /** `lineHeadway(at: .peak)` of the opened world, as GameCore gives it. */
    val peakHeadway: Long? = null,
)

/** A value snapshot of the network, taken by the caller (iOS reads a `GameWorld` copy). */
data class BusBridgeNetwork(
    val lines: List<BusBridgeLine>,
    /** Station names by id; a station not here does not exist. */
    val stations: Map<Long, String>,
    /** Whether any track is closed or closing; none means a drill. */
    val hasClosure: Boolean,
    val waiting: Map<Long, List<BusBridgeWaitingGroup>> = emptyMap(),
    /** Each station's daily trips, by id. */
    val dailyTrips: Map<Long, Long> = emptyMap(),
    /** [TrackClosureBusBridgeAdvisor.isTaiwanMap] of the world's anchor. */
    val isTaiwan: Boolean = false,
)

// MARK: - The advisor (iOS TrackClosureBusBridgeAdvisor, decision 1631)

/** One estimate is for one cut in one passenger service; different cuts are alternatives, never combined. */
data class TrackClosureBusBridgeAdvisor(val isDrill: Boolean, val estimates: List<Estimate>) {
    data class Estimate(
        val id: String,
        val corridor: String,
        val request: BusBridgeRequest,
        val bridge: BusBridgeEngine.BridgeEvaluation,
        val turnback: BusBridgeEngine.TurnbackPlan?,
        val settlement: BusBridgeEngine.SettlementResult,
        val firstStation: String,
        val secondStation: String?,
        val isTaiwan: Boolean,
    ) {
        fun fleetText(language: AdvisorLanguage): String {
            val fleet = bridge.fleet
            val need = AdvisorText.grouped(fleet.requiredBuses)
            val available = AdvisorText.grouped(fleet.dispatchedBuses)
            val capacity = AdvisorText.grouped(fleet.hourlyCapacityPax)
            return language.pick(
                "Coaches required $need · Available to dispatch $available · $capacity seats per hour each way",
                "需大客車 $need 輛，可派 $available 輛，單向每小時 $capacity 席",
                "必要なバス ${need}台・配車可能 ${available}台・片道毎時 ${capacity}席",
            )
        }

        fun guidanceText(language: AdvisorLanguage): String {
            val advice = when (bridge.guidance) {
                BusBridgeGuidance.BUS_BRIDGE_ONLY -> language.pick(
                    "Direct passengers to the replacement buses.", "引導旅客搭乘接駁公車。", "代行バスに案内します。",
                )
                BusBridgeGuidance.REROUTE_VIA_OTHER_TRUNK -> if (isTaiwan) {
                    language.pick(
                        "Direct some passengers to Taiwan Railway express trains.", "引導部分旅客改搭台鐵自強號。",
                        "一部の乗客を台鉄の自強号に案内します。",
                    )
                } else {
                    language.pick(
                        "Direct some passengers to parallel trunk express trains.", "引導部分旅客改搭替代幹線列車。",
                        "一部の乗客を代替の幹線特急列車に案内します。",
                    )
                }
                BusBridgeGuidance.SUSPEND_ORIGIN_TICKETING -> language.pick(
                    "Pause ticket sales into the closed section.", "建議停售前往中斷區間的車票。",
                    "運転見合わせ区間への乗車券の発売を一時停止します。",
                )
                BusBridgeGuidance.EMERGENCY_EVAC_WITH_REFUND -> language.pick(
                    "Evacuate passengers and offer full refunds.", "疏散旅客並全額退票。", "乗客を避難させ、運賃を全額払い戻します。",
                )
            }
            val waiting = AdvisorText.grouped(request.strandedPax)
            val arrivals = AdvisorText.grouped(request.arrivalRatePerHour)
            // iOS's Japanese table has no line for this one, so Japanese shows the English.
            val english = "Waiting $waiting · Arriving per hour $arrivals"
            val queue = language.pick(english, "滯留 $waiting 人，每小時預計再到 $arrivals 人", english)
            if (bridge.refundsAll || bridge.afterDrainMin == 0L) return queue + "\n" + advice
            val minutes = bridge.afterDrainMin
            val clearance = if (minutes != null) {
                val text = AdvisorText.grouped(minutes)
                language.pick("Queue clears in $text min.", "預計 $text 分鐘後疏運完畢。", "約${text}分で待ち列が解消する見込みです。")
            } else {
                language.pick("The queue will not clear.", "仍無法疏運完畢。", "待ち列を解消できません。")
            }
            return queue + "\n" + advice + " " + clearance
        }

        fun turnbackText(language: AdvisorLanguage): String {
            val plan = turnback ?: return language.pick(
                "No section is available for a return trip.", "沒有可往返的折返區間。", "折り返し運転ができる区間はありません。",
            )
            fun description(station: String, side: BusBridgeEngine.TurnbackSidePlan): String {
                val sets = AdvisorText.grouped(side.trainsetsAssigned)
                val need = AdvisorText.grouped(side.trainsetsNeeded)
                val pairs = AdvisorText.grouped(side.pairsPerHour)
                return language.pick(
                    "Turn back at $station · $sets of $need trainsets · $pairs round trips per hour",
                    "$station 折返 · 分配 $sets 組，需 $need 組 · 每小時 $pairs 對",
                    "${station}で折り返し・${need}編成のうち${sets}編成を配分・毎時${pairs}往復",
                )
            }
            val rows = mutableListOf(description(firstStation, plan.north))
            val second = secondStation
            val south = plan.south
            if (second != null && south != null) rows.add(description(second, south))
            return rows.joinToString("\n")
        }

        /** In New Taiwan dollars, the only currency Android shows. */
        fun settlementText(language: AdvisorLanguage): String {
            val payment = AdvisorText.moneyText(settlement.payableNtd * 100)
            return language.pick(
                "First-hour payment to the bus operator · $payment · No extra fare for ticket holders",
                "首小時客運業者結算 $payment · 持票旅客免補差額",
                "最初の1時間のバス事業者への支払額 ${payment}・乗車券があれば追加運賃なし",
            )
        }
    }

    fun title(language: AdvisorLanguage): String = if (isDrill) {
        language.pick("Emergency bus bridge drill", "應變接駁預案試算", "緊急時のバス代行輸送の試算")
    } else {
        language.pick(
            "Replacement buses and train turnbacks during a closure", "區間中斷公車接駁與雙端折返試算",
            "運転見合わせ区間のバス代行輸送と両端での折り返し運転の試算",
        )
    }

    fun note(language: AdvisorLanguage): String = if (isDrill) {
        language.pick(
            "Practice only. No buses will be dispatched and no fees charged.", "僅供演練，不會實際派車或扣款。",
            "訓練用の試算です。実際の配車や支払いはありません。",
        )
    } else {
        language.pick(
            "Each estimate assumes open roads and covers one section. No trains are rescheduled or fees charged.",
            "假設公路暢通，各區間分開試算，不會變更班次或扣款。",
            "道路が通行できると仮定し、区間ごとに試算します。実際のダイヤ変更や支払いはありません。",
        )
    }

    /** A run of consecutive lost legs. */
    data class Gap(val from: Int, val to: Int, val metres: Long)

    companion object {
        /** GameCore's world units per metre (`WorldCoordinate.unitsPerMetre`). */
        const val UNITS_PER_METRE = 64L

        /**
         * The estimates for `network`, or `null` with nothing to show: no
         * passenger line, or closures that cut no passenger line.
         */
        fun advise(network: BusBridgeNetwork, language: AdvisorLanguage): TrackClosureBusBridgeAdvisor? {
            val passengerLines = network.lines.filter { !it.isFreight && it.stops.size >= 2 }
            if (passengerLines.isEmpty()) return null
            if (!network.hasClosure) {
                val example = drill(passengerLines.any { it.isHighSpeed }, passengerLines, network, language) ?: return null
                return TrackClosureBusBridgeAdvisor(true, listOf(example))
            }
            val results = mutableListOf<Estimate>()
            for (line in passengerLines) {
                val parts = line.current ?: continue
                if (parts.broken.isEmpty()) continue
                val open = line.open ?: continue
                val gaps = gaps(open, parts, line.isRing)
                if (gaps.isEmpty()) continue
                val pairs = line.peakHeadway?.let { maxOf(1L, 60L / maxOf(1L, it)) } ?: if (line.isHighSpeed) 6L else 2L
                for (gap in gaps) {
                    live(gap, line, parts, pairs, network)?.let(results::add)
                }
            }
            if (results.isEmpty()) return null
            return TrackClosureBusBridgeAdvisor(false, results)
        }

        /**
         * Decision 1655: the country lookup answers Taiwan outside its coverage,
         * so Taiwan's bounds are checked beside the country code. Latitude and
         * longitude in ten-millionths of a degree, as GameCore's `GeoAnchor`.
         */
        fun isTaiwanMap(latitude: Long?, longitude: Long?, countryCode: String?): Boolean {
            if (latitude == null || longitude == null) return false
            return latitude in 215_000_000L..265_000_000L &&
                longitude in 1_180_000_000L..1_225_000_000L &&
                countryCode == "TW"
        }

        private fun sampleSection(line: BusBridgeLine, network: BusBridgeNetwork): Pair<String, String>? {
            val stops = line.stops
            if (stops.size < 2) return null
            val preferred = if (stops.size >= 4) stops.size / 2 - 1 else 0
            val indices = listOf(preferred) + (0 until stops.size - 1).filter { it != preferred }
            for (index in indices) {
                val from = network.stations[stops[index]]
                val to = network.stations[stops[index + 1]]
                if (from != null && to != null) return from to to
            }
            return null
        }

        private fun auditInputs(highSpeed: Boolean): Pair<BusBridgeRequest, BusBridgeTurnbackRequest>? {
            val cases = BusBridgeSpec.standardAuditCases
            val bridge = cases.firstOrNull { it.id == if (highSpeed) "C07" else "C03" }?.input as? BusBridgeAuditInput.Bridge
            val turnback = cases.firstOrNull { it.id == if (highSpeed) "C08" else "C04" }?.input as? BusBridgeAuditInput.Turnback
            if (bridge == null || turnback == null || bridge.request.corridorId != turnback.request.corridorId) return null
            return bridge.request to turnback.request
        }

        /**
         * The two complete, road-open exercises of decision 1564. Decision
         * 1655: Taiwan corridor names on Taiwan maps only; elsewhere a section
         * of the player's own network, or neutral names.
         */
        private fun drill(
            highSpeed: Boolean,
            passengerLines: List<BusBridgeLine>,
            network: BusBridgeNetwork,
            language: AdvisorLanguage,
        ): Estimate? {
            val (request, turnback) = auditInputs(highSpeed) ?: return null
            val first: String
            val second: String
            val corridor: String
            if (network.isTaiwan) {
                first = if (highSpeed) language.pick("Miaoli", "苗栗", "苗栗") else language.pick("Fenglin", "鳳林", "鳳林")
                second = if (highSpeed) language.pick("Taichung", "台中", "台中") else language.pick("Yuli", "玉里", "玉里")
                val railway = if (highSpeed) {
                    language.pick("Taiwan High Speed Rail", "台灣高鐵", "台湾高速鉄道")
                } else {
                    language.pick("Taiwan Railway", "台鐵", "台鉄")
                }
                corridor = "$railway · $first ↔ $second"
            } else {
                val sampleLine = (if (highSpeed) passengerLines.firstOrNull { it.isHighSpeed } else null) ?: passengerLines.firstOrNull()
                val section = sampleLine?.let { sampleSection(it, network) }
                if (sampleLine != null && section != null) {
                    first = section.first
                    second = section.second
                    corridor = "${sampleLine.name} · $first ↔ $second"
                } else {
                    first = language.pick("Station A", "甲站", "A駅")
                    second = language.pick("Station B", "乙站", "B駅")
                    val railway = if (highSpeed) {
                        language.pick("High-speed rail sample", "高鐵示範路線", "高速鉄道の試算例")
                    } else {
                        language.pick("Trunk rail sample", "幹線鐵路示範", "幹線鉄道の試算例")
                    }
                    corridor = "$railway · $first ↔ $second"
                }
            }
            return estimate(
                request, corridor, turnback.blockedToMeters - turnback.blockedFromMeters, turnback, first, second, network.isTaiwan,
            )
        }

        /**
         * Consecutive lost legs combined (both sides of a closed platform).
         * Legs already broken with every closure open, and surviving parallel
         * routes, are not counted.
         */
        fun gaps(open: BusBridgeDrivenParts, current: BusBridgeDrivenParts, ring: Boolean): List<Gap> {
            val broken = current.broken.toSet()
            val gaps = mutableListOf<Gap>()
            for (journey in open.journeys) {
                for (leg in journey.legs) {
                    if (!(ring || leg.from < leg.to)) continue
                    val lost = BusBridgeLeg(leg.from, leg.to) in broken ||
                        (!ring && BusBridgeLeg(leg.to, leg.from) in broken)
                    if (!lost) continue
                    val metres = maxOf(1L, leg.distanceUnits / UNITS_PER_METRE)
                    val last = gaps.lastOrNull()
                    if (last != null && last.to == leg.from && last.from != leg.to) {
                        gaps[gaps.size - 1] = Gap(last.from, leg.to, last.metres + metres)
                    } else {
                        gaps.add(Gap(leg.from, leg.to, metres))
                    }
                }
            }
            return gaps
        }

        private fun live(
            gap: Gap,
            line: BusBridgeLine,
            parts: BusBridgeDrivenParts,
            pairs: Long,
            network: BusBridgeNetwork,
        ): Estimate? {
            val fromId = line.stops[gap.from]
            val toId = line.stops[gap.to]
            val fromName = network.stations[fromId] ?: return null
            val toName = network.stations[toId] ?: return null
            if (gap.metres > C.MAXIMUM_INPUT_VALUE) return null

            // Size the service for the busier end. Only count queues for this
            // line going across the cut. Daily origins proxy new arrivals.
            fun waiting(station: Long, across: Set<Long>): Long? {
                var count = 0L
                for (group in network.waiting[station].orEmpty()) {
                    if (group.lineId != line.id || group.destination !in across) continue
                    if (group.count > C.MAXIMUM_INPUT_VALUE - count) return null
                    count += group.count
                }
                return count
            }
            // A ring has no terminal beyond either end: only riders between the two endpoints.
            val towardEnd = if (line.isRing) setOf(toId) else line.stops.subList(gap.to, line.stops.size).toSet()
            val towardStart = if (line.isRing) setOf(fromId) else line.stops.subList(0, gap.from + 1).toSet()
            val firstQueue = waiting(fromId, towardEnd) ?: return null
            val secondQueue = waiting(toId, towardStart) ?: return null
            val daily = maxOf(network.dailyTrips[fromId] ?: 0L, network.dailyTrips[toId] ?: 0L)
            val id = "line-${line.id}-${gap.from}"
            val seconds = BusBridgeEngine.ceilDiv(gap.metres, 10) // road follows rail at 36 km/h
            val request = BusBridgeRequest(
                corridorId = id,
                railOperator = if (line.isHighSpeed) BusBridgeRailOperator.THSR else BusBridgeRailOperator.TRA,
                roadOpen = true,
                outboundSec = seconds, turnLoadSec = C.DEFAULT_TURN_LOAD_SEC,
                returnSec = seconds, turnUnloadSec = C.DEFAULT_TURN_UNLOAD_SEC,
                targetHeadwaySec = if (line.isHighSpeed) 300 else 600,
                availableBuses = if (line.isHighSpeed) 12 else 18,
                busCapacityPax = C.DEFAULT_BUS_CAPACITY_PAX, standingPax = C.STANDING_PAX_ALLOWED,
                strandedPax = maxOf(firstQueue, secondQueue),
                arrivalRatePerHour = BusBridgeEngine.ceilDiv(daily, 24),
                alternate = BusBridgeAlternateTrunk.NO_ALTERNATE, alternateSparePaxPerHour = 0,
            )

            // Only a surviving round trip proves the train can turn back.
            // Chainage is rebased when only the far side survives (1564 needs a north side).
            val roundTrips = parts.journeys.filter { !it.isRing }
            val left = roundTrips.firstOrNull { journey -> journey.legs.maxOfOrNull { it.to } == gap.from }
            val right = roundTrips.firstOrNull { it.legs.firstOrNull()?.from == gap.to }
            fun side(journey: BusBridgeJourney, metres: Long) = BusBridgeTurnbackSide(
                // The contract limits station tokens to 16 characters; the
                // player's full station name is shown separately.
                station = if (metres == 0L) "near" else "far",
                chainageMeters = metres,
                turnbackTracks = 1,
                runSec = maxOf(1L, journey.roundTripSeconds / 2 - journey.terminalDwellSeconds),
                turnaroundSec = journey.terminalDwellSeconds,
            )
            val firstJourney = left ?: right
            val turnback = firstJourney?.let { first ->
                BusBridgeTurnbackRequest(
                    corridorId = id, blockedFromMeters = 0, blockedToMeters = gap.metres,
                    north = side(first, 0),
                    south = if (left == null) null else right?.let { side(it, gap.metres) },
                    scheduledPairsPerHour = pairs, availableTrainsets = line.assignedTrains.toLong(),
                )
            }
            return estimate(
                request, "${line.name} · $fromName ↔ $toName", gap.metres, turnback,
                firstStation = if (left == null) toName else fromName,
                secondStation = if (turnback?.south == null) null else toName,
                isTaiwan = network.isTaiwan,
            )
        }

        /** iOS `Estimate.init?`: the bridge, the turnback and one emergency charter for the first hour. */
        private fun estimate(
            request: BusBridgeRequest,
            corridor: String,
            metres: Long,
            turnback: BusBridgeTurnbackRequest?,
            firstStation: String,
            secondStation: String?,
            isTaiwan: Boolean,
        ): Estimate? {
            val bridge = runCatching { BusBridgeEngine.evaluate(request) }.getOrNull() ?: return null
            // One emergency charter for the first hour, both directions.
            val charter = BusBridgeSettlementRequest(
                corridorId = request.corridorId,
                operators = listOf(BusBridgeOperatorShare("charter", bridge.fleet.dispatchedBuses)),
                tripsOperated = 2 * bridge.fleet.tripsPerHour, tripMeters = metres,
                serviceSecPerBus = C.SECONDS_PER_HOUR, emergencyCallout = true,
                requestedPassengerExtraFareNtd = C.PASSENGER_EXTRA_FARE_NTD,
            )
            val settlement = runCatching { BusBridgeEngine.settle(charter) }.getOrNull() ?: return null
            return Estimate(
                id = request.corridorId,
                corridor = corridor,
                request = request,
                bridge = bridge,
                turnback = turnback?.let { runCatching { BusBridgeEngine.turnback(it) }.getOrNull() },
                settlement = settlement,
                firstStation = firstStation,
                secondStation = secondStation,
                isTaiwan = isTaiwan,
            )
        }
    }
}
