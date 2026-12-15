// Decision 1559 (DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC): the engine of
// `DegradedSignalSingleTrackSpec`. Pure functions of whole numbers: the
// escalation of the degraded working modes, the single-track token state
// machine and its uniqueness invariant, the alternating cycle and its
// throughput, and the dispatcher's response (restrict, turn back short,
// bus bridge). Every rejected token event leaves the state as it was.

import Foundation

/// Why the engine refused an input or an event.
enum DegradedSignalSingleTrackError: Error, Sendable, Equatable, Hashable {
    /// A number lies outside its allowed range.
    case outOfRange(field: String)
    /// The region has no sight speed for this kind of line.
    case noSightCap(region: DegradedSignalRegion, lineClass: DegradedSignalLineClass)
    /// A convoy outside `1 ... maxConvoyCount`.
    case convoyBatchOutOfRange(Int)
    /// A train ID that is empty, too long or not ASCII letters, digits and hyphens.
    case invalidTrainID(String)
    /// The other direction holds the token.
    case opposingTokenConflict(trainID: String)
    /// The token has admitted `maxConvoyCount` trains; it must be handed back first.
    case convoyLimitReached(trainID: String)
    /// The train is already inside the section.
    case duplicateTrain(trainID: String)
    /// No such train is inside the section.
    case unknownTrain(trainID: String)
    /// The token cannot be handed back while a train is inside.
    case sectionOccupied
    /// Nobody holds the token, so it cannot be handed back.
    case tokenNotHeld
    /// Trains of both directions inside the section at once.
    case opposingHoldersDetected
    /// A token state that breaks the counts (more occupants than admitted, more than a convoy, occupants with no holder).
    case corruptTokenState
    /// Going back down more than one mode at a time.
    case deescalationSkipsStep(from: DegradedSignalMode, to: DegradedSignalMode)
    /// Going back down before the repair is confirmed.
    case repairNotConfirmed

    /// The word a token trace prints for a rejection.
    var traceName: String {
        switch self {
        case .outOfRange: "outOfRange"
        case .noSightCap: "noSightCap"
        case .convoyBatchOutOfRange: "convoyBatchOutOfRange"
        case .invalidTrainID: "invalidTrainID"
        case .opposingTokenConflict: "opposingTokenConflict"
        case .convoyLimitReached: "convoyLimitReached"
        case .duplicateTrain: "duplicateTrain"
        case .unknownTrain: "unknownTrain"
        case .sectionOccupied: "sectionOccupied"
        case .tokenNotHeld: "tokenNotHeld"
        case .opposingHoldersDetected: "opposingHoldersDetected"
        case .corruptTokenState: "corruptTokenState"
        case .deescalationSkipsStep: "deescalationSkipsStep"
        case .repairNotConfirmed: "repairNotConfirmed"
        }
    }
}

/// Decision 1559's calculations.
enum DegradedSignalSingleTrackEngine {
    private typealias C = DegradedSignalSingleTrackConstants
    private typealias Spec = DegradedSignalSingleTrackSpec

    // MARK: - Arithmetic

    /// `a / b` rounded up, for `a >= 0` and `b > 0`.
    static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }

    /// Seconds to run `distanceM` at `speedKmh`, rounded up, plus the margin:
    /// `ceil(distanceM * 3600 / (speedKmh * 1000)) + marginSec`.
    static func traverseSec(distanceM: Int, speedKmh: Int, marginSec: Int) throws -> Int {
        try checkRange(distanceM, "distanceM")
        try checkRange(marginSec, "marginSec")
        try checkRange(speedKmh, "speedKmh", minimum: 1)
        return runSec(distanceM: distanceM, speedKmh: speedKmh) + marginSec
    }

    private static func runSec(distanceM: Int, speedKmh: Int) -> Int {
        ceilDiv(distanceM * C.secondsPerHour, speedKmh * C.metresPerKilometre)
    }

    // MARK: - 1. Degraded working modes

    /// The mode a fault calls for, the speed it allows and the time to cross the section.
    struct EscalationResult: Sendable, Equatable, Hashable, Codable {
        let mode: DegradedSignalMode
        let capKmh: Int
        /// Running time alone; nil when the section is closed.
        let runSec: Int?
        let marginSec: Int?
        /// Running time plus margin; nil when the section is closed.
        let traverseSec: Int?
    }

    /// One region's restrictive sight speed on one kind of line.
    static func regionalSightCapKmh(region: DegradedSignalRegion, lineClass: DegradedSignalLineClass, caps: [DegradedSignalSightCap] = Spec.sightCaps) throws -> Int {
        guard let cap = caps.first(where: { row in row.region == region && row.lineClass == lineClass }) else {
            throw DegradedSignalSingleTrackError.noSightCap(region: region, lineClass: lineClass)
        }
        return cap.kmh
    }

    /// The mode a fault calls for, checked in order: no usable track closes
    /// the section; no failed circuit and no frozen points is normal; enough
    /// failed circuits or a long enough fault, confirmed by the dispatcher,
    /// is a substitute block; anything else is restrictive sight running.
    static func mode(for fault: DegradedSignalFault) throws -> DegradedSignalMode {
        try validate(fault)
        if fault.usableTracks == 0 { return .fullClosureBusBridge }
        if fault.failedTrackCircuits == 0, !fault.frozenSwitchAlarm { return .normal }
        let serious = fault.failedTrackCircuits >= C.substituteBlockTrackCircuitThreshold
            || fault.expectedFaultMin >= C.substituteBlockFaultMin
        if serious, fault.dispatcherConfirmed { return .substituteBlock }
        return .restrictiveSight
    }

    static func escalate(_ fault: DegradedSignalFault) throws -> EscalationResult {
        let mode = try mode(for: fault)
        let capKmh: Int
        let marginSec: Int
        switch mode {
        case .fullClosureBusBridge:
            return EscalationResult(mode: mode, capKmh: 0, runSec: nil, marginSec: nil, traverseSec: nil)
        case .normal:
            capKmh = fault.lineSpeedKmh
            marginSec = 0
        case .restrictiveSight:
            let sightKmh = try regionalSightCapKmh(region: fault.region, lineClass: fault.lineClass)
            capKmh = min(fault.lineSpeedKmh, sightKmh)
            marginSec = C.restrictiveSightMarginSec
        case .substituteBlock:
            let blockKmh = fault.sightDistanceM >= C.substituteBlockClearSightM ? C.substituteBlockClearSightKmh : C.substituteBlockShortSightKmh
            capKmh = min(fault.lineSpeedKmh, blockKmh)
            marginSec = C.substituteBlockMarginSec
        }
        let run = runSec(distanceM: fault.sectionLengthM, speedKmh: capKmh)
        return EscalationResult(mode: mode, capKmh: capKmh, runSec: run, marginSec: marginSec, traverseSec: run + marginSec)
    }

    /// A change of mode: up by any number of steps at once; back down one
    /// step at a time, and only once the repair is confirmed.
    static func transition(from current: DegradedSignalMode, to next: DegradedSignalMode, repairConfirmed: Bool) throws -> DegradedSignalMode {
        if next.level >= current.level { return next }
        guard repairConfirmed else { throw DegradedSignalSingleTrackError.repairNotConfirmed }
        guard current.level - next.level == 1 else {
            throw DegradedSignalSingleTrackError.deescalationSkipsStep(from: current, to: next)
        }
        return next
    }

    // MARK: - 2. Temporary single-track working

    /// One alternating cycle of a single-track section and what it carries.
    struct SingleTrackCycleResult: Sendable, Equatable, Hashable, Codable {
        let traverseSec: Int
        let upClearSec: Int
        let downClearSec: Int
        let cycleSec: Int
        let pairsPerHour: Int
        let upPerHour: Int
        let downPerHour: Int
    }

    /// Up convoy clears, the token is handed over, down convoy clears, the
    /// token is handed back: `cycle = upClear + downClear + 2 * handover`,
    /// each convoy clearing `traverse + (batch - 1) * follow` after it starts.
    static func singleTrackCycle(_ section: SingleTrackWorkingSection) throws -> SingleTrackCycleResult {
        try validate(section)
        let traverse = try traverseSec(distanceM: section.sectionLengthM, speedKmh: section.speedKmh, marginSec: section.marginSec)
        let upClear = traverse + (section.upBatch - 1) * section.convoyFollowSec
        let downClear = traverse + (section.downBatch - 1) * section.convoyFollowSec
        let cycle = upClear + downClear + 2 * section.handoverSec
        return SingleTrackCycleResult(
            traverseSec: traverse,
            upClearSec: upClear,
            downClearSec: downClear,
            cycleSec: cycle,
            pairsPerHour: min(section.upBatch, section.downBatch) * C.secondsPerHour / cycle,
            upPerHour: section.upBatch * C.secondsPerHour / cycle,
            downPerHour: section.downBatch * C.secondsPerHour / cycle
        )
    }

    /// The exact invariant: never trains of both directions inside at once.
    static func assertTokenUniqueness(_ occupants: [SingleTrackOccupant]) throws {
        let directions = Set(occupants.map(\.direction))
        if directions.count > 1 { throw DegradedSignalSingleTrackError.opposingHoldersDetected }
    }

    /// A state the token can be in: uniqueness, occupants only in the
    /// holder's direction, `occupants <= issued <= maxConvoyCount`, and no
    /// occupant, no admission without a holder.
    static func validate(_ state: SingleTrackTokenState) throws {
        try assertTokenUniqueness(state.occupants)
        guard state.issuedInBatch >= 0, state.issuedInBatch <= C.maxConvoyCount,
              state.occupants.count <= state.issuedInBatch,
              Set(state.occupants.map(\.trainID)).count == state.occupants.count
        else { throw DegradedSignalSingleTrackError.corruptTokenState }
        guard let holder = state.holder else {
            guard state.issuedInBatch == 0 else { throw DegradedSignalSingleTrackError.corruptTokenState }
            return
        }
        guard state.issuedInBatch >= 1, state.occupants.allSatisfy({ occupant in occupant.direction == holder }) else {
            throw DegradedSignalSingleTrackError.corruptTokenState
        }
    }

    /// One event applied to the token; a refused event throws and changes nothing.
    static func apply(_ event: SingleTrackTokenEvent, to state: SingleTrackTokenState) throws -> SingleTrackTokenState {
        try validate(state)
        switch event {
        case .enter(let trainID, let direction):
            try validateTrainID(trainID)
            if state.occupants.contains(where: { occupant in occupant.trainID == trainID }) {
                throw DegradedSignalSingleTrackError.duplicateTrain(trainID: trainID)
            }
            if let holder = state.holder {
                if holder != direction { throw DegradedSignalSingleTrackError.opposingTokenConflict(trainID: trainID) }
                if state.issuedInBatch >= C.maxConvoyCount { throw DegradedSignalSingleTrackError.convoyLimitReached(trainID: trainID) }
            }
            let next = SingleTrackTokenState(
                holder: direction,
                issuedInBatch: state.issuedInBatch + 1,
                occupants: state.occupants + [SingleTrackOccupant(trainID: trainID, direction: direction)]
            )
            try validate(next)
            return next
        case .clear(let trainID):
            try validateTrainID(trainID)
            guard state.occupants.contains(where: { occupant in occupant.trainID == trainID }) else {
                throw DegradedSignalSingleTrackError.unknownTrain(trainID: trainID)
            }
            return SingleTrackTokenState(
                holder: state.holder,
                issuedInBatch: state.issuedInBatch,
                occupants: state.occupants.filter { occupant in occupant.trainID != trainID }
            )
        case .handBack:
            guard state.holder != nil else { throw DegradedSignalSingleTrackError.tokenNotHeld }
            guard state.occupants.isEmpty else { throw DegradedSignalSingleTrackError.sectionOccupied }
            return .idle
        }
    }

    /// Events run in order; each refused one is written in the trace and skipped.
    struct TokenRunResult: Sendable, Equatable, Hashable, Codable {
        let trace: [String]
        let finalState: SingleTrackTokenState
    }

    static func run(_ events: [SingleTrackTokenEvent], from start: SingleTrackTokenState = .idle) throws -> TokenRunResult {
        try validate(start)
        var state = start
        var trace: [String] = []
        for event in events {
            let label: String
            switch event {
            case .enter(let trainID, let direction): label = "enter " + direction.rawValue + " " + trainID
            case .clear(let trainID): label = "clear " + trainID
            case .handBack: label = "handBack"
            }
            do {
                state = try apply(event, to: state)
                if case .enter = event { trace.append(label + " granted") } else { trace.append(label) }
            } catch let error as DegradedSignalSingleTrackError {
                trace.append(label + " rejected=" + error.traceName)
            }
        }
        return TokenRunResult(trace: trace, finalState: state)
    }

    // MARK: - 3. Dispatcher's response

    enum ResponseDecision: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
        /// Every train runs, held and slowed through the section.
        case speedRestrictionOnly
        /// Trains past the remaining capacity turn back at the crossover; priority services stay through.
        case shortTurn
        /// The section is suspended and buses carry its passengers.
        case busBridge
    }

    struct DisruptionResponse: Sendable, Equatable, Hashable, Codable {
        let decision: ResponseDecision
        /// Trains per hour the section can take; nil unless turning back short.
        let capacityTph: Int?
        let keptPriorityTph: Int
        let keptLocalTph: Int
        let withdrawnTph: Int
        let buses: Int
        /// Minutes to the first replacement bus; nil without a bus bridge.
        let activationMin: Int?
    }

    /// `ceil(affectedDemandPph * busCycleMin / (60 * busCapacity))`.
    static func busFleet(demandPph: Int, cycleMin: Int, capacity: Int) throws -> Int {
        try checkRange(demandPph, "affectedDemandPph")
        try checkRange(cycleMin, "busCycleMin", minimum: 1)
        try checkRange(capacity, "busCapacity", minimum: 1)
        return ceilDiv(demandPph * cycleMin, C.minutesPerHour * capacity)
    }

    /// Checked in order: nothing left is a bus bridge; enough left or a short
    /// repair runs every train slowly; a crossover before the fault turns the
    /// trains past capacity back (locals first); no crossover is a bus bridge.
    static func respond(_ request: DisruptionResponseRequest) throws -> DisruptionResponse {
        try validate(request)
        let total = request.priorityTph + request.localTph
        if request.remainingCapacityPermille > 0,
           request.remainingCapacityPermille >= C.speedRestrictionOnlyPermille || request.estimatedRepairMin <= C.shortRepairMin {
            return DisruptionResponse(decision: .speedRestrictionOnly, capacityTph: nil, keptPriorityTph: request.priorityTph, keptLocalTph: request.localTph, withdrawnTph: 0, buses: 0, activationMin: nil)
        }
        if request.remainingCapacityPermille > 0, request.hasCrossoverBeforeFault {
            let capacity = total * request.remainingCapacityPermille / C.permilleDenominator
            var left = capacity
            var kept: [DegradedSignalServiceTier: Int] = [:]
            for tier in Spec.withdrawalOrder.reversed() {
                let offered = tier == .priority ? request.priorityTph : request.localTph
                let take = min(offered, left)
                kept[tier] = take
                left -= take
            }
            let keptPriority = kept[.priority, default: 0]
            let keptLocal = kept[.local, default: 0]
            return DisruptionResponse(decision: .shortTurn, capacityTph: capacity, keptPriorityTph: keptPriority, keptLocalTph: keptLocal, withdrawnTph: total - keptPriority - keptLocal, buses: 0, activationMin: nil)
        }
        let buses = try busFleet(demandPph: request.affectedDemandPph, cycleMin: request.busCycleMin, capacity: request.busCapacity)
        let activation = Spec.busActivations.first { row in row.region == request.region }?.minutes
        return DisruptionResponse(decision: .busBridge, capacityTph: nil, keptPriorityTph: 0, keptLocalTph: 0, withdrawnTph: total, buses: buses, activationMin: activation)
    }

    // MARK: - 4. Cases

    /// The one line a case prints, as the decision and the audit write it.
    static func format(_ auditCase: DegradedSignalAuditCase) throws -> String {
        switch auditCase.input {
        case .escalation(let fault):
            let result = try escalate(fault)
            let run = result.runSec.map { value in String(value) + "s" } ?? "-"
            let margin = result.marginSec.map { value in String(value) + "s" } ?? "-"
            let traverse = result.traverseSec.map { value in String(value) + "s" } ?? "closed"
            return "\(auditCase.id) escalation region=\(fault.region.rawValue) line=\(fault.lineClass.rawValue) mode=\(result.mode.rawValue) cap=\(result.capKmh)km/h run=\(run) margin=\(margin) traverse=\(traverse)"
        case .singleTrack(let section):
            let result = try singleTrackCycle(section)
            return "\(auditCase.id) singleTrack length=\(section.sectionLengthM)m speed=\(section.speedKmh)km/h up=\(section.upBatch) down=\(section.downBatch) traverse=\(result.traverseSec)s upClear=\(result.upClearSec)s downClear=\(result.downClearSec)s handover=\(section.handoverSec)s cycle=\(result.cycleSec)s pairsPerHour=\(result.pairsPerHour) upPerHour=\(result.upPerHour) downPerHour=\(result.downPerHour)"
        case .token(let events):
            let result = try run(events)
            let holder = result.finalState.holder?.rawValue ?? "none"
            let occupants = result.finalState.occupants.map(\.trainID).joined(separator: ",")
            return "\(auditCase.id) token max=\(C.maxConvoyCount) trace=[\(result.trace.joined(separator: "; "))] final=holder:\(holder) issued:\(result.finalState.issuedInBatch) occupants:[\(occupants)]"
        case .response(let request):
            let result = try respond(request)
            let capacity = result.capacityTph.map(String.init) ?? "-"
            let activation = result.activationMin.map { value in String(value) + "min" } ?? "-"
            return "\(auditCase.id) response region=\(request.region.rawValue) decision=\(result.decision.rawValue) capacity=\(request.remainingCapacityPermille)‰ repair=\(request.estimatedRepairMin)min capacityTph=\(capacity) kept=priority:\(result.keptPriorityTph) local:\(result.keptLocalTph) withdrawn=\(result.withdrawnTph) buses=\(result.buses) activation=\(activation)"
        }
    }

    /// Each standard case whose printed line differs from its pinned one
    /// (or that throws), as `id: expected / actual`; empty when all agree.
    static func auditStandardCases(_ cases: [DegradedSignalAuditCase] = Spec.standardAuditCases) -> [String] {
        cases.compactMap { auditCase in
            do {
                let actual = try format(auditCase)
                return actual == auditCase.expected ? nil : auditCase.id + ": " + auditCase.expected + " / " + actual
            } catch {
                return auditCase.id + ": threw " + String(describing: error)
            }
        }
    }

    // MARK: - Validation

    private static func checkRange(_ value: Int, _ field: String, minimum: Int = 0, maximum: Int = C.maximumInputValue) throws {
        guard value >= minimum, value <= maximum else { throw DegradedSignalSingleTrackError.outOfRange(field: field) }
    }

    private static func validate(_ fault: DegradedSignalFault) throws {
        try checkRange(fault.lineSpeedKmh, "lineSpeedKmh", minimum: 1)
        try checkRange(fault.failedTrackCircuits, "failedTrackCircuits")
        try checkRange(fault.expectedFaultMin, "expectedFaultMin")
        try checkRange(fault.usableTracks, "usableTracks", maximum: 2)
        try checkRange(fault.sightDistanceM, "sightDistanceM")
        try checkRange(fault.sectionLengthM, "sectionLengthM")
    }

    private static func validate(_ section: SingleTrackWorkingSection) throws {
        try checkRange(section.sectionLengthM, "sectionLengthM")
        try checkRange(section.speedKmh, "speedKmh", minimum: 1)
        try checkRange(section.marginSec, "marginSec")
        try checkRange(section.convoyFollowSec, "convoyFollowSec")
        try checkRange(section.handoverSec, "handoverSec")
        for batch in [section.upBatch, section.downBatch] where batch < 1 || batch > C.maxConvoyCount {
            throw DegradedSignalSingleTrackError.convoyBatchOutOfRange(batch)
        }
        // A cycle of zero seconds would carry infinitely many trains.
        if section.sectionLengthM == 0, section.marginSec == 0, section.handoverSec == 0, section.convoyFollowSec == 0 {
            throw DegradedSignalSingleTrackError.outOfRange(field: "cycleSec")
        }
    }

    private static func validate(_ request: DisruptionResponseRequest) throws {
        try checkRange(request.remainingCapacityPermille, "remainingCapacityPermille", maximum: C.permilleDenominator)
        try checkRange(request.estimatedRepairMin, "estimatedRepairMin")
        try checkRange(request.priorityTph, "priorityTph")
        try checkRange(request.localTph, "localTph")
        try checkRange(request.affectedDemandPph, "affectedDemandPph")
        try checkRange(request.busCycleMin, "busCycleMin", minimum: 1)
        try checkRange(request.busCapacity, "busCapacity", minimum: 1)
    }

    private static func validateTrainID(_ trainID: String) throws {
        let allowed = trainID.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39) || (scalar.value >= 0x41 && scalar.value <= 0x5A)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A) || scalar.value == 0x2D
        }
        guard !trainID.isEmpty, trainID.unicodeScalars.count <= 16, allowed else {
            throw DegradedSignalSingleTrackError.invalidTrainID(trainID)
        }
    }
}
