// Decision 1521 (TIMETABLE-ANOMALY-REROUTE-COMPENSATION-SPEC): the pure,
// deterministic engine over `TimetableAnomalyRerouteSpec.swift`. Whole
// numbers only; every input is checked to lie in
// `0 ... maximumInputValue` first, so no sum or product below can overflow.
// The Python audit (`tools/timetable-checks/timetable_anomaly_reroute_audit.py`)
// reads the formula lines of this file and recomputes every pinned case.

import Foundation

/// Why the engine refused an input.
enum TimetableAnomalyRerouteError: Error, Sendable, Equatable {
    /// A numeric field outside `0 ... maximumInputValue`.
    case outOfRange(String)
    /// The original trip or fare is 0 (it divides).
    case nonPositiveOriginal(String)
    /// A route id empty or not lower-case ASCII letters, digits and hyphens.
    case invalidRouteID(String)
    /// Two candidates share a route id.
    case duplicateRouteID(String)
    /// A service category used outside its regions.
    case regionCategoryMismatch(TimetableDelayRegion, TimetableDelayServiceCategory)
    /// No reputation rule for a category.
    case missingReputationRule(TimetableDelayServiceCategory)
    /// Two refund tiers of one category overlap at this minute.
    case overlappingTiers(TimetableDelayServiceCategory, Int)
}

enum TimetableAnomalyRerouteEngine {
    private typealias C = TimetableAnomalyRerouteConstants

    // MARK: - 1. Anomaly detection and severity

    /// One anomaly found.
    struct DetectedAnomaly: Sendable, Equatable, Codable {
        let kind: TimetableAnomalyKind
        let subjectID: String
        /// How many seconds the anomaly is worth: the headway lost, the
        /// turnaround short, the transfer missed by, the stall.
        let impactSec: Int
        /// Bunching only: the measured headway in permille of the timetabled.
        let headwayPermille: Int?
        /// Stall only: seconds left before the red line (0 once reached).
        let leadSec: Int?
    }

    struct AnomalyReport: Sendable, Equatable, Codable {
        let severity: TimetableAnomalySeverity
        let anomalies: [DetectedAnomaly]
        let maxImpactSec: Int
    }

    /// The anomaly an observation shows, or `nil`.
    static func detect(_ observation: TimetableAnomalyObservation) throws -> DetectedAnomaly? {
        try validate(observation)
        switch observation.kind {
        case .headwayBunching:
            guard observation.scheduledHeadwaySec >= C.bunchingMinimumScheduledHeadwaySec else { return nil }
            guard observation.measuredHeadwaySec * C.permilleDenominator < C.bunchingHeadwayPermille * observation.scheduledHeadwaySec else { return nil }
            let permille = observation.measuredHeadwaySec * C.permilleDenominator / observation.scheduledHeadwaySec
            return DetectedAnomaly(kind: .headwayBunching, subjectID: observation.subjectID, impactSec: observation.scheduledHeadwaySec - observation.measuredHeadwaySec, headwayPermille: permille, leadSec: nil)
        case .terminalTurnaroundShortfall:
            let shortfall = observation.arrivalSec + observation.minimumTurnaroundSec - observation.nextDepartureSec
            guard shortfall > 0 else { return nil }
            return DetectedAnomaly(kind: .terminalTurnaroundShortfall, subjectID: observation.subjectID, impactSec: shortfall, headwayPermille: nil, leadSec: nil)
        case .missedTransferCascade:
            let missedBy = observation.feederArrivalSec + observation.minimumWalkSec - (observation.connectingDepartureSec + observation.maximumWaitGraceSec)
            guard missedBy > 0 else { return nil }
            return DetectedAnomaly(kind: .missedTransferCascade, subjectID: observation.subjectID, impactSec: missedBy, headwayPermille: nil, leadSec: nil)
        case .prolongedSectionStall:
            guard !observation.isInStation, observation.stallSec >= C.stallWarningSec else { return nil }
            let lead = max(0, C.deadlockRedLineSec - observation.stallSec)
            return DetectedAnomaly(kind: .prolongedSectionStall, subjectID: observation.subjectID, impactSec: observation.stallSec, headwayPermille: nil, leadSec: lead)
        }
    }

    /// The severity of a set of anomalies:
    /// critical: a stall at the red line, `criticalAnomalyCount` anomalies
    /// or an impact of `criticalImpactSec`; warning: any stall,
    /// `warningAnomalyCount` anomalies or an impact of `warningImpactSec`;
    /// advisory: anything else found; normal: nothing found.
    static func severity(of anomalies: [DetectedAnomaly]) -> TimetableAnomalySeverity {
        guard !anomalies.isEmpty else { return .normal }
        let maxImpact = anomalies.map(\.impactSec).max() ?? 0
        let stalls = anomalies.filter { $0.kind == .prolongedSectionStall }
        let redLine = stalls.contains { $0.impactSec >= C.deadlockRedLineSec }
        if redLine || anomalies.count >= C.criticalAnomalyCount || maxImpact >= C.criticalImpactSec {
            return .critical
        }
        if !stalls.isEmpty || anomalies.count >= C.warningAnomalyCount || maxImpact >= C.warningImpactSec {
            return .warning
        }
        return .advisory
    }

    /// Every anomaly of the observations, in their order, and the severity.
    static func classify(_ observations: [TimetableAnomalyObservation]) throws -> AnomalyReport {
        var found: [DetectedAnomaly] = []
        for observation in observations {
            if let anomaly = try detect(observation) { found.append(anomaly) }
        }
        return AnomalyReport(severity: severity(of: found), anomalies: found, maxImpactSec: found.map(\.impactSec).max() ?? 0)
    }

    // MARK: - 2. Detour ranking

    enum UnviableReason: String, Sendable, Equatable, Codable {
        case transfers
        case duration
    }

    struct RankedDetour: Sendable, Equatable, Codable {
        let routeID: String
        let generalizedMinutes: Int
        let transferCount: Int
    }

    struct UnviableDetour: Sendable, Equatable, Codable {
        let routeID: String
        let reason: UnviableReason
    }

    enum RerouteDecision: Sendable, Equatable, Codable {
        /// Neither interrupted nor late enough to look for detours.
        case notTriggered
        /// The best viable detour.
        case recommend(String)
        /// No viable detour: wait for the original route.
        case holdAndWaitOriginal
    }

    struct RerouteResult: Sendable, Equatable, Codable {
        let decision: RerouteDecision
        /// Viable detours, best first.
        let ranked: [RankedDetour]
        /// Unviable detours, in the candidates' order.
        let unviable: [UnviableDetour]
    }

    /// Whether a request asks for detours at all.
    static func isTriggered(_ request: TimetableRerouteRequest) -> Bool {
        request.isInterrupted || request.delaySec >= C.rerouteTriggerDelaySec
    }

    /// The extra fare in minutes: `fareExcessPenaltyMinPerFullFare` for an
    /// extra fare as large as the original one, pro rata, rounded down.
    static func extraFarePenaltyMin(extraFareMinor: Int, originalFareMinor: Int) -> Int {
        extraFareMinor * C.fareExcessPenaltyMinPerFullFare / originalFareMinor
    }

    static func generalizedMinutes(_ candidate: TimetableDetourCandidate, originalFareMinor: Int) -> Int {
        let penalty = extraFarePenaltyMin(extraFareMinor: candidate.extraFareMinor, originalFareMinor: originalFareMinor)
        return candidate.inVehicleMin + candidate.waitMin * C.waitMinuteWeight + candidate.transferCount * C.transferPenaltyMin + penalty
    }

    /// Why a candidate is unviable, or `nil` when it is viable. Too many
    /// transfers is checked first.
    static func unviableReason(_ candidate: TimetableDetourCandidate, originalTripMin: Int) -> UnviableReason? {
        if candidate.transferCount > C.maxTransfers { return .transfers }
        let total = candidate.inVehicleMin + candidate.waitMin
        if total * C.permilleDenominator > originalTripMin * C.maxDurationPermille { return .duration }
        return nil
    }

    /// The deterministic order: fewer generalized minutes, then fewer
    /// transfers, then the route id's byte order.
    static func ranksBefore(_ lhs: RankedDetour, _ rhs: RankedDetour) -> Bool {
        if lhs.generalizedMinutes != rhs.generalizedMinutes { return lhs.generalizedMinutes < rhs.generalizedMinutes }
        if lhs.transferCount != rhs.transferCount { return lhs.transferCount < rhs.transferCount }
        return lhs.routeID < rhs.routeID
    }

    static func rank(_ request: TimetableRerouteRequest) throws -> RerouteResult {
        try validate(request)
        guard isTriggered(request) else {
            return RerouteResult(decision: .notTriggered, ranked: [], unviable: [])
        }
        var ranked: [RankedDetour] = []
        var unviable: [UnviableDetour] = []
        for candidate in request.candidates {
            if let reason = unviableReason(candidate, originalTripMin: request.originalTripMin) {
                unviable.append(UnviableDetour(routeID: candidate.routeID, reason: reason))
            } else {
                ranked.append(RankedDetour(routeID: candidate.routeID, generalizedMinutes: generalizedMinutes(candidate, originalFareMinor: request.originalFareMinor), transferCount: candidate.transferCount))
            }
        }
        ranked.sort(by: ranksBefore)
        let decision: RerouteDecision = ranked.first.map { .recommend($0.routeID) } ?? .holdAndWaitOriginal
        return RerouteResult(decision: decision, ranked: ranked, unviable: unviable)
    }

    // MARK: - 3. Refund and reputation

    struct CompensationResult: Sendable, Equatable, Codable {
        let refundPermille: Int
        let base: TimetableRefundBase
        /// In the region's smallest currency unit, rounded down.
        let amountMinor: Int
        let issuesCertificate: Bool
        let reputationPenaltyPoints: Int
    }

    /// The tier a delay falls in, or `nil` below the first.
    static func refundTier(for category: TimetableDelayServiceCategory, delayMin: Int, tiers: [TimetableRefundTier] = TimetableAnomalyRerouteRegistry.refundTiers) throws -> TimetableRefundTier? {
        let matching = tiers.filter { $0.category == category && $0.contains(delayMin) }
        guard matching.count <= 1 else { throw TimetableAnomalyRerouteError.overlappingTiers(category, delayMin) }
        return matching.first
    }

    static func compensate(_ incident: TimetableDelayIncident) throws -> CompensationResult {
        try validate(incident)
        guard let rule = TimetableAnomalyRerouteRegistry.reputationRules.first(where: { $0.category == incident.category }), rule.minutesPerPoint > 0 else {
            throw TimetableAnomalyRerouteError.missingReputationRule(incident.category)
        }
        let tier = try refundTier(for: incident.category, delayMin: incident.delayMin)
        let base = tier?.base ?? .none
        let refundPermille = tier?.refundPermille ?? 0
        let amountBase: Int
        switch base {
        case .none: amountBase = 0
        case .wholeFare: amountBase = incident.wholeFareMinor
        case .expressSurcharge: amountBase = incident.expressSurchargeMinor
        }
        let amount = amountBase * refundPermille / C.permilleDenominator
        let points = min(C.maxPenaltyPerIncident, incident.delayMin / rule.minutesPerPoint + (tier?.reputationBonusPoints ?? 0))
        return CompensationResult(refundPermille: refundPermille, base: base, amountMinor: amount, issuesCertificate: tier?.issuesCertificate ?? false, reputationPenaltyPoints: points)
    }

    // MARK: - 4. Pinned cases

    static func format(_ verificationCase: TimetableAnomalyVerificationCase) throws -> String {
        let id = verificationCase.id
        switch verificationCase.input {
        case .anomaly(let observations):
            let report = try classify(observations)
            let items = report.anomalies.map { anomaly -> String in
                var text = "\(anomaly.kind.rawValue) \(anomaly.subjectID)"
                if let permille = anomaly.headwayPermille { text += " headway=\(permille)‰" }
                text += " impact=\(anomaly.impactSec)s"
                if let lead = anomaly.leadSec { text += " lead=\(lead)s" }
                return text
            }
            return "\(id) anomaly severity=\(report.severity.rawValue) count=\(report.anomalies.count) maxImpact=\(report.maxImpactSec)s [\(items.joined(separator: "; "))]"
        case .reroute(let request):
            let result = try rank(request)
            var text = "\(id) reroute delay=\(request.delaySec)s interrupted=\(request.isInterrupted ? "yes" : "no")"
            switch result.decision {
            case .notTriggered:
                text += " decision=notTriggered"
            case .holdAndWaitOriginal:
                text += " decision=holdAndWaitOriginal"
            case .recommend(let routeID):
                let best = result.ranked[0]
                text += " decision=recommend route=\(routeID) gen=\(best.generalizedMinutes)min transfers=\(best.transferCount)"
            }
            let ranked = result.ranked.map { "\($0.routeID):\($0.generalizedMinutes)" }.joined(separator: ", ")
            let unviable = result.unviable.map { "\($0.routeID):\($0.reason.rawValue)" }.joined(separator: ", ")
            return text + " ranked=[\(ranked)] unviable=[\(unviable)]"
        case .refund(let incident):
            let result = try compensate(incident)
            return "\(id) refund region=\(incident.region.rawValue) category=\(incident.category.rawValue) delay=\(incident.delayMin)min tier=\(result.refundPermille)‰ base=\(result.base.rawValue) amount=\(result.amountMinor) \(incident.region.currencyUnit) certificate=\(result.issuesCertificate ? "yes" : "no") reputation=-\(result.reputationPenaltyPoints)"
        }
    }

    /// Every pinned case whose computed line differs from its expected one
    /// (or that throws), as `id: computed != expected`. Empty when all agree.
    static func selfCheck(_ cases: [TimetableAnomalyVerificationCase] = TimetableAnomalyRerouteRegistry.cases) -> [String] {
        cases.compactMap { verificationCase in
            do {
                let line = try format(verificationCase)
                return line == verificationCase.expected ? nil : "\(verificationCase.id): \(line) != \(verificationCase.expected)"
            } catch {
                return "\(verificationCase.id): \(error)"
            }
        }
    }

    // MARK: - Validation

    private static func checkRange(_ value: Int, _ field: String) throws {
        guard value >= 0, value <= C.maximumInputValue else { throw TimetableAnomalyRerouteError.outOfRange(field) }
    }

    private static func validate(_ observation: TimetableAnomalyObservation) throws {
        try checkRange(observation.scheduledHeadwaySec, "scheduledHeadwaySec")
        try checkRange(observation.measuredHeadwaySec, "measuredHeadwaySec")
        try checkRange(observation.arrivalSec, "arrivalSec")
        try checkRange(observation.minimumTurnaroundSec, "minimumTurnaroundSec")
        try checkRange(observation.nextDepartureSec, "nextDepartureSec")
        try checkRange(observation.feederArrivalSec, "feederArrivalSec")
        try checkRange(observation.minimumWalkSec, "minimumWalkSec")
        try checkRange(observation.connectingDepartureSec, "connectingDepartureSec")
        try checkRange(observation.maximumWaitGraceSec, "maximumWaitGraceSec")
        try checkRange(observation.stallSec, "stallSec")
    }

    private static func isValidRouteID(_ routeID: String) -> Bool {
        !routeID.isEmpty && routeID.unicodeScalars.allSatisfy { (97...122).contains($0.value) || (48...57).contains($0.value) || $0.value == 45 }
    }

    private static func validate(_ request: TimetableRerouteRequest) throws {
        try checkRange(request.originalTripMin, "originalTripMin")
        try checkRange(request.originalFareMinor, "originalFareMinor")
        try checkRange(request.delaySec, "delaySec")
        guard request.originalTripMin > 0 else { throw TimetableAnomalyRerouteError.nonPositiveOriginal("originalTripMin") }
        guard request.originalFareMinor > 0 else { throw TimetableAnomalyRerouteError.nonPositiveOriginal("originalFareMinor") }
        var seen: Set<String> = []
        for candidate in request.candidates {
            guard isValidRouteID(candidate.routeID) else { throw TimetableAnomalyRerouteError.invalidRouteID(candidate.routeID) }
            guard seen.insert(candidate.routeID).inserted else { throw TimetableAnomalyRerouteError.duplicateRouteID(candidate.routeID) }
            try checkRange(candidate.inVehicleMin, "inVehicleMin")
            try checkRange(candidate.waitMin, "waitMin")
            try checkRange(candidate.transferCount, "transferCount")
            try checkRange(candidate.extraFareMinor, "extraFareMinor")
        }
    }

    private static func validate(_ incident: TimetableDelayIncident) throws {
        try checkRange(incident.delayMin, "delayMin")
        try checkRange(incident.wholeFareMinor, "wholeFareMinor")
        try checkRange(incident.expressSurchargeMinor, "expressSurchargeMinor")
        guard incident.category.regions.contains(incident.region) else {
            throw TimetableAnomalyRerouteError.regionCategoryMismatch(incident.region, incident.category)
        }
    }
}
