// Decision 1564 (TW-RAIL-DISASTER-BUS-BRIDGE-SPEC): the engine of
// `TaiwanRailDisasterBusBridgeSpec`. Pure, deterministic functions of whole
// numbers: the coach fleet a cut section needs and what it carries, the
// stranded queue and the guidance passengers get, the turnback shuttles on
// both sides of the closure and the trainsets shared between them, and the
// settlement with the coach companies. An input outside its range is
// refused with an error, never clamped or wrapped.

import Foundation

/// Why the engine refused an input.
enum TaiwanRailDisasterBusBridgeError: Error, Sendable, Equatable, Hashable {
    /// A number lies outside its allowed range.
    case outOfRange(field: String)
    /// An identifier that is empty, too long or not lower-case ASCII letters, digits and hyphens.
    case invalidIdentifier(String)
    /// A coach asked to carry standing passengers on a freeway or mountain road.
    case standingNotAllowed
    /// Spare seats given with no other trunk line to carry them.
    case spareSeatsWithoutAlternate
    /// A turnback station with no track to reverse on.
    case noTurnbackTrack(station: String)
    /// A turnback station inside the closed corridor: its shuttle would run into the closure.
    case turnbackInsideBlockedCorridor(station: String)
    /// A settlement with no coach company.
    case noOperators
    /// The same coach company twice in a settlement.
    case duplicateOperator(String)
    /// An extra fare asked of passengers who hold tickets for the cut section.
    case passengerExtraFareForbidden

    /// The words a rejected audit case prints after `rejected=`.
    var auditText: String {
        switch self {
        case .outOfRange(let field): "outOfRange field=" + field
        case .invalidIdentifier: "invalidIdentifier"
        case .standingNotAllowed: "standingNotAllowed"
        case .spareSeatsWithoutAlternate: "spareSeatsWithoutAlternate"
        case .noTurnbackTrack(let station): "noTurnbackTrack station=" + station
        case .turnbackInsideBlockedCorridor(let station): "turnbackInsideBlockedCorridor station=" + station
        case .noOperators: "noOperators"
        case .duplicateOperator: "duplicateOperator"
        case .passengerExtraFareForbidden: "passengerExtraFareForbidden"
        }
    }
}

enum TaiwanRailDisasterBusBridgeEngine {
    private typealias C = TaiwanRailDisasterBusBridgeConstants
    private typealias Spec = TaiwanRailDisasterBusBridgeSpec
    private typealias Failure = TaiwanRailDisasterBusBridgeError

    // MARK: - Results

    /// The coach fleet of a bridge (rule 1).
    struct FleetPlan: Sendable, Equatable, Hashable, Codable {
        let cycleSec: Int
        let requiredBuses: Int
        let dispatchedBuses: Int
        let shortfallBuses: Int
        /// nil when no coach runs.
        let headwaySec: Int?
        let tripsPerHour: Int
        let hourlyCapacityPax: Int
    }

    /// The queue, the guidance and what follows from it (rule 2).
    struct BridgeEvaluation: Sendable, Equatable, Hashable, Codable {
        let fleet: FleetPlan
        let netDrainPerHour: Int
        /// nil when the queue never drains (diverging).
        let drainMin: Int?
        let guidance: DisasterBusBridgeGuidance
        /// The drain an hour once the guidance takes effect; nil after an evacuation.
        let afterNetDrainPerHour: Int?
        /// nil when it still never drains, or after an evacuation.
        let afterDrainMin: Int?
        /// Every ticket is refunded (evacuation) rather than on request.
        let refundsAll: Bool
        let refundFeeNtd: Int
        let reputationPenalty: Int
        let passengerExtraFareNtd: Int
    }

    /// One side's turnback shuttle.
    struct TurnbackSidePlan: Sendable, Equatable, Hashable, Codable {
        let station: String
        let chainageMeters: Int
        let cycleSec: Int
        let trainsetsNeeded: Int
        let trainsetsAssigned: Int
        let pairsPerHour: Int
    }

    /// Both sides' shuttles (rule 2).
    struct TurnbackPlan: Sendable, Equatable, Hashable, Codable {
        let north: TurnbackSidePlan
        let south: TurnbackSidePlan?
        let spareTrainsets: Int
        /// Always true for a plan the engine returns; a plan that would cross the closure is refused.
        let blockedCorridorGuard: Bool
    }

    /// What one coach company is paid.
    struct OperatorPayment: Sendable, Equatable, Hashable, Codable {
        let operatorID: String
        let payableNtd: Int
    }

    /// What the railway pays the coach companies (rule 3).
    struct SettlementResult: Sendable, Equatable, Hashable, Codable {
        let totalBuses: Int
        let baseNtd: Int
        let mileageNtd: Int
        let overtimeSecPerBus: Int
        let overtimeNtd: Int
        let payableNtd: Int
        let split: [OperatorPayment]
        let passengerExtraFareNtd: Int
    }

    // MARK: - Arithmetic

    /// Whole-number division rounded up, for non-negative numerators and positive denominators.
    static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }

    /// Minutes to clear `strandedPax` at `netDrainPerHour`; nil when the queue never clears.
    static func drainMinutes(strandedPax: Int, netDrainPerHour: Int) -> Int? {
        if netDrainPerHour > 0 { return ceilDiv(strandedPax * C.secondsPerMinute, netDrainPerHour) }
        if netDrainPerHour == 0, strandedPax == 0 { return 0 }
        return nil
    }

    // MARK: - 1. The coach fleet

    static func fleet(_ request: DisasterBusBridgeRequest) throws -> FleetPlan {
        try validate(request)
        let cycleSec = request.outboundSec + request.turnLoadSec + request.returnSec + request.turnUnloadSec
        let requiredBuses = ceilDiv(cycleSec, request.targetHeadwaySec)
        let dispatchedBuses = request.roadOpen ? min(requiredBuses, request.availableBuses) : 0
        guard dispatchedBuses > 0 else {
            return FleetPlan(cycleSec: cycleSec, requiredBuses: requiredBuses, dispatchedBuses: 0, shortfallBuses: requiredBuses, headwaySec: nil, tripsPerHour: 0, hourlyCapacityPax: 0)
        }
        let headwaySec = max(request.targetHeadwaySec, ceilDiv(cycleSec, dispatchedBuses))
        let tripsPerHour = C.secondsPerHour / headwaySec
        return FleetPlan(
            cycleSec: cycleSec, requiredBuses: requiredBuses, dispatchedBuses: dispatchedBuses, shortfallBuses: requiredBuses - dispatchedBuses,
            headwaySec: headwaySec, tripsPerHour: tripsPerHour, hourlyCapacityPax: tripsPerHour * request.busCapacityPax
        )
    }

    // MARK: - 2. The queue and the guidance

    static func evaluate(_ request: DisasterBusBridgeRequest) throws -> BridgeEvaluation {
        let plan = try fleet(request)
        let capacity = plan.hourlyCapacityPax
        let net = capacity - request.arrivalRatePerHour
        let drain = drainMinutes(strandedPax: request.strandedPax, netDrainPerHour: net)
        let guidance: DisasterBusBridgeGuidance
        let afterNet: Int?
        if capacity > 0, let minutes = drain, minutes <= C.bridgeOnlyMaxDrainMin {
            guidance = .busBridgeOnly
            afterNet = net
        } else if let rule = Spec.alternateRules.first(where: { row in row.alternate == request.alternate }), request.alternateSparePaxPerHour >= rule.minSparePaxPerHour {
            guidance = .rerouteViaOtherTrunk
            afterNet = capacity + request.alternateSparePaxPerHour - request.arrivalRatePerHour
        } else if capacity > 0 {
            guidance = .suspendOriginTicketing
            let stillArriving = ceilDiv(request.arrivalRatePerHour * (C.permilleDenominator - C.suspendTicketingCutPermille), C.permilleDenominator)
            afterNet = capacity - stillArriving
        } else {
            guidance = .emergencyEvacWithRefund
            afterNet = nil
        }
        let afterDrain = afterNet.flatMap { value in drainMinutes(strandedPax: request.strandedPax, netDrainPerHour: value) }
        return BridgeEvaluation(
            fleet: plan, netDrainPerHour: net, drainMin: drain, guidance: guidance, afterNetDrainPerHour: afterNet, afterDrainMin: afterDrain,
            refundsAll: guidance == .emergencyEvacWithRefund, refundFeeNtd: C.disasterRefundFeeNtd, reputationPenalty: C.disasterReputationPenalty,
            passengerExtraFareNtd: C.passengerExtraFareNtd
        )
    }

    // MARK: - 2. The turnback shuttles

    static func turnback(_ request: DisasterBusBridgeTurnbackRequest) throws -> TurnbackPlan {
        try validate(request)
        let pairs = request.scheduledPairsPerHour
        let northCycle = 2 * (request.north.runSec + request.north.turnaroundSec)
        let northNeed = ceilDiv(northCycle * pairs, C.secondsPerHour)
        let southCycle = request.south.map { side in 2 * (side.runSec + side.turnaroundSec) }
        let southNeed = southCycle.map { cycle in ceilDiv(cycle * pairs, C.secondsPerHour) } ?? 0
        let available = request.availableTrainsets
        let northSets: Int
        let southSets: Int
        if available >= northNeed + southNeed {
            northSets = northNeed
            southSets = southNeed
        } else {
            // Short of sets: shared in proportion to need, rounded down for
            // the north side, the rest to the south side.
            northSets = available * northNeed / (northNeed + southNeed)
            southSets = available - northSets
        }
        func sidePairs(_ sets: Int, _ cycle: Int) -> Int {
            min(pairs, sets * C.secondsPerHour / cycle)
        }
        let north = TurnbackSidePlan(station: request.north.station, chainageMeters: request.north.chainageMeters, cycleSec: northCycle, trainsetsNeeded: northNeed, trainsetsAssigned: northSets, pairsPerHour: sidePairs(northSets, northCycle))
        var south: TurnbackSidePlan?
        if let side = request.south, let cycle = southCycle {
            south = TurnbackSidePlan(station: side.station, chainageMeters: side.chainageMeters, cycleSec: cycle, trainsetsNeeded: southNeed, trainsetsAssigned: southSets, pairsPerHour: sidePairs(southSets, cycle))
        }
        let blockedCorridorGuard = request.north.chainageMeters <= request.blockedFromMeters && (request.south.map { side in side.chainageMeters >= request.blockedToMeters } ?? true)
        return TurnbackPlan(north: north, south: south, spareTrainsets: available - northSets - (south == nil ? 0 : southSets), blockedCorridorGuard: blockedCorridorGuard)
    }

    // MARK: - 3. The settlement

    static func settle(_ request: DisasterBusBridgeSettlementRequest) throws -> SettlementResult {
        try validate(request)
        let totalBuses = request.operators.reduce(0) { sum, share in sum + share.buses }
        let plainBase = totalBuses * C.baseDispatchFeeNtd
        let baseNtd = request.emergencyCallout ? ceilDiv(plainBase * C.emergencyCalloutPermille, C.permilleDenominator) : plainBase
        let mileageNtd = ceilDiv(request.tripsOperated * request.tripMeters * C.perKmFeeNtd, C.metersPerKilometer)
        let overtimeSecPerBus = max(0, request.serviceSecPerBus - C.driverShiftSec)
        let overtimeNtd = ceilDiv(overtimeSecPerBus * totalBuses * C.overtimeNtdPerHour, C.secondsPerHour)
        let payableNtd = baseNtd + mileageNtd + overtimeNtd
        // Split by coaches sent, rounded down; the remainder goes to the first company.
        var shares = request.operators.map { share in payableNtd * share.buses / totalBuses }
        shares[0] += payableNtd - shares.reduce(0, +)
        let split = zip(request.operators, shares).map { pair in OperatorPayment(operatorID: pair.0.operatorID, payableNtd: pair.1) }
        return SettlementResult(
            totalBuses: totalBuses, baseNtd: baseNtd, mileageNtd: mileageNtd, overtimeSecPerBus: overtimeSecPerBus, overtimeNtd: overtimeNtd,
            payableNtd: payableNtd, split: split, passengerExtraFareNtd: C.passengerExtraFareNtd
        )
    }

    // MARK: - 4. Cases

    /// The one line a case prints, as the decision and the audit write it.
    /// A refused input prints `rejected=` and the reason rather than throwing.
    static func format(_ auditCase: DisasterBusBridgeAuditCase) -> String {
        switch auditCase.input {
        case .bridge(let request):
            let head = auditCase.id + " bridge corridor=" + request.corridorID
            do {
                return head + " " + bridgeText(request, try evaluate(request))
            } catch {
                return head + " rejected=" + rejection(error)
            }
        case .turnback(let request):
            let head = auditCase.id + " turnback corridor=" + request.corridorID
            do {
                return head + " " + turnbackText(request, try turnback(request))
            } catch {
                return head + " rejected=" + rejection(error)
            }
        case .settlement(let request):
            let head = auditCase.id + " settlement corridor=" + request.corridorID
            do {
                return head + " " + settlementText(request, try settle(request))
            } catch {
                return head + " rejected=" + rejection(error)
            }
        }
    }

    /// Each standard case whose printed line differs from its pinned one,
    /// as `id: expected / actual`; empty when all agree.
    static func auditStandardCases(_ cases: [DisasterBusBridgeAuditCase] = Spec.standardAuditCases) -> [String] {
        cases.compactMap { auditCase in
            let actual = format(auditCase)
            return actual == auditCase.expected ? nil : auditCase.id + ": " + auditCase.expected + " / " + actual
        }
    }

    private static func rejection(_ error: Error) -> String {
        (error as? Failure)?.auditText ?? String(describing: error)
    }

    private static func minutesText(_ value: Int?) -> String {
        value.map { minutes in String(minutes) + "min" } ?? "diverging"
    }

    private static func bridgeText(_ request: DisasterBusBridgeRequest, _ result: BridgeEvaluation) -> String {
        let plan = result.fleet
        let headway = plan.headwaySec.map { value in String(value) + "s" } ?? "-"
        let afterNet = result.afterNetDrainPerHour.map { value in String(value) + "pph" } ?? "-"
        let after = result.afterNetDrainPerHour == nil ? "-" : minutesText(result.afterDrainMin)
        return [
            "operator=" + request.railOperator.rawValue,
            "road=" + (request.roadOpen ? "open" : "closed"),
            "cycle=\(plan.cycleSec)s",
            "required=\(plan.requiredBuses)",
            "available=\(request.availableBuses)",
            "dispatched=\(plan.dispatchedBuses)",
            "shortfall=\(plan.shortfallBuses)",
            "headway=" + headway,
            "tripsPerHour=\(plan.tripsPerHour)",
            "capacity=\(plan.hourlyCapacityPax)pph",
            "stranded=\(request.strandedPax)",
            "arrival=\(request.arrivalRatePerHour)pph",
            "net=\(result.netDrainPerHour)pph",
            "drain=" + minutesText(result.drainMin),
            "guidance=" + result.guidance.rawValue,
            "alternate=" + request.alternate.rawValue,
            "spare=\(request.alternateSparePaxPerHour)pph",
            "afterNet=" + afterNet,
            "after=" + after,
            "refund=" + (result.refundsAll ? "all" : "onRequest"),
            "fee=\(result.refundFeeNtd)ntd",
            "reputation=\(result.reputationPenalty)",
            "extraFare=\(result.passengerExtraFareNtd)ntd",
        ].joined(separator: " ")
    }

    private static func sideText(_ side: TurnbackSidePlan) -> String {
        "\(side.station)@\(side.chainageMeters)m cycle=\(side.cycleSec)s need=\(side.trainsetsNeeded) got=\(side.trainsetsAssigned) pairs=\(side.pairsPerHour)"
    }

    private static func turnbackText(_ request: DisasterBusBridgeTurnbackRequest, _ plan: TurnbackPlan) -> String {
        let south = plan.south.map(sideText) ?? "none"
        return "blocked=\(request.blockedFromMeters)m..\(request.blockedToMeters)m scheduled=\(request.scheduledPairsPerHour) available=\(request.availableTrainsets) north=" + sideText(plan.north)
            + " south=" + south + " spare=\(plan.spareTrainsets) guard=" + (plan.blockedCorridorGuard ? "true" : "false")
    }

    private static func settlementText(_ request: DisasterBusBridgeSettlementRequest, _ result: SettlementResult) -> String {
        let split = result.split.map { payment in payment.operatorID + ":" + String(payment.payableNtd) }.joined(separator: ",")
        return "buses=\(result.totalBuses) trips=\(request.tripsOperated) tripMeters=\(request.tripMeters) callout=" + (request.emergencyCallout ? "emergency" : "normal")
            + " base=\(result.baseNtd)ntd mileage=\(result.mileageNtd)ntd overtimeSec=\(result.overtimeSecPerBus)s overtime=\(result.overtimeNtd)ntd payable=\(result.payableNtd)ntd split=[" + split + "] extraFare=\(result.passengerExtraFareNtd)ntd"
    }

    // MARK: - Validation

    private static func checkRange(_ value: Int, _ field: String, minimum: Int = 0, maximum: Int = C.maximumInputValue) throws {
        guard value >= minimum, value <= maximum else { throw Failure.outOfRange(field: field) }
    }

    /// Lower-case ASCII letters, digits and hyphens, 1 to 32 of them.
    private static func checkIdentifier(_ identifier: String) throws {
        let allowed = identifier.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39) || (scalar.value >= 0x61 && scalar.value <= 0x7A) || scalar.value == 0x2D
        }
        guard !identifier.isEmpty, identifier.unicodeScalars.count <= 32, allowed else { throw Failure.invalidIdentifier(identifier) }
    }

    private static func validate(_ request: DisasterBusBridgeRequest) throws {
        try checkIdentifier(request.corridorID)
        try checkRange(request.outboundSec, "outboundSec", minimum: 1)
        try checkRange(request.turnLoadSec, "turnLoadSec")
        try checkRange(request.returnSec, "returnSec", minimum: 1)
        try checkRange(request.turnUnloadSec, "turnUnloadSec")
        try checkRange(request.targetHeadwaySec, "targetHeadwaySec", minimum: 1)
        try checkRange(request.availableBuses, "availableBuses", maximum: C.maximumBuses)
        try checkRange(request.busCapacityPax, "busCapacityPax", minimum: 1, maximum: C.maxBusSeatsPax)
        try checkRange(request.standingPax, "standingPax")
        guard request.standingPax == C.standingPaxAllowed else { throw Failure.standingNotAllowed }
        try checkRange(request.strandedPax, "strandedPax")
        try checkRange(request.arrivalRatePerHour, "arrivalRatePerHour")
        try checkRange(request.alternateSparePaxPerHour, "alternateSparePaxPerHour")
        if request.alternate == .noAlternate, request.alternateSparePaxPerHour > 0 { throw Failure.spareSeatsWithoutAlternate }
    }

    private static func validate(_ side: DisasterBusBridgeTurnbackSide) throws {
        guard !side.station.isEmpty, side.station.count <= 16 else { throw Failure.invalidIdentifier(side.station) }
        try checkRange(side.chainageMeters, "chainageMeters")
        try checkRange(side.turnbackTracks, "turnbackTracks")
        guard side.turnbackTracks > 0 else { throw Failure.noTurnbackTrack(station: side.station) }
        try checkRange(side.runSec, "runSec", minimum: 1)
        try checkRange(side.turnaroundSec, "turnaroundSec")
    }

    private static func validate(_ request: DisasterBusBridgeTurnbackRequest) throws {
        try checkIdentifier(request.corridorID)
        try checkRange(request.blockedFromMeters, "blockedFromMeters")
        try checkRange(request.blockedToMeters, "blockedToMeters", minimum: request.blockedFromMeters + 1)
        try validate(request.north)
        if let south = request.south { try validate(south) }
        try checkRange(request.scheduledPairsPerHour, "scheduledPairsPerHour")
        try checkRange(request.availableTrainsets, "availableTrainsets", maximum: C.maximumBuses)
        // The guard: neither shuttle may turn back inside the closure.
        if request.north.chainageMeters > request.blockedFromMeters { throw Failure.turnbackInsideBlockedCorridor(station: request.north.station) }
        if let south = request.south, south.chainageMeters < request.blockedToMeters { throw Failure.turnbackInsideBlockedCorridor(station: south.station) }
    }

    private static func validate(_ request: DisasterBusBridgeSettlementRequest) throws {
        try checkIdentifier(request.corridorID)
        guard !request.operators.isEmpty else { throw Failure.noOperators }
        var seen: Set<String> = []
        for share in request.operators {
            try checkIdentifier(share.operatorID)
            try checkRange(share.buses, "buses", minimum: 1, maximum: C.maximumBuses)
            guard seen.insert(share.operatorID).inserted else { throw Failure.duplicateOperator(share.operatorID) }
        }
        try checkRange(request.operators.reduce(0) { sum, share in sum + share.buses }, "totalBuses", maximum: C.maximumBuses)
        try checkRange(request.tripsOperated, "tripsOperated")
        try checkRange(request.tripMeters, "tripMeters")
        try checkRange(request.serviceSecPerBus, "serviceSecPerBus")
        try checkRange(request.requestedPassengerExtraFareNtd, "requestedPassengerExtraFareNtd", minimum: 0, maximum: C.maximumInputValue)
        guard request.requestedPassengerExtraFareNtd == C.passengerExtraFareNtd else { throw Failure.passengerExtraFareForbidden }
    }
}
