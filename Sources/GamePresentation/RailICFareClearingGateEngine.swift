import Foundation

// Decision 1566: the gate state machine of ``RailICFareClearingRegistry``.
// One event at a time, deterministic, whole numbers only: a tap-in opens a
// trip (or is turned away), a tap-out closes it and charges the card, a
// top-up or a counter changes the card's lock. A rejected event leaves the
// card exactly as it was. Every charge keeps
// `sum(allocations) + clearingFeeMinor == netPaidMinor`.

// MARK: - Results

/// What kind of event a step was.
enum RailICFareClearingStepKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// A tap-in with no trip open.
    case entry
    /// A tap-in while a trip was still open: the forgotten tap-out is charged first.
    case missedOut
    /// A tap-out on the tap-in operator's own line.
    case single
    /// A tap-out on another operator's line, reached by through running.
    case through
    /// A tap-out at the tap-in station within the window: free.
    case sameFree
    /// A tap-out at the tap-in station after the window: the starting fare.
    case sameCharged
    /// A tap-out with no tap-in.
    case noEntry
    case topUp
    case counter
}

/// What the gate did.
enum RailICFareClearingGateVerdict: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case open
    /// The card is locked (below zero, or waiting for a counter).
    case blockedLocked
    /// The balance is below what a tap-in needs.
    case blockedBalance
    /// No tap-in, and the card system shuts the gate for that.
    case blockedNoEntry
    /// The fare would take the balance past the overdraft limit.
    case blockedTopUp
    /// Not a gate: a top-up or a counter.
    case service
}

/// Why an event was refused outright.
enum RailICFareClearingRejection: String, Error, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case invalidCard
    case unknownStation
    case cardNotAccepted
    case negativeTime
    case timeOutOfRange
    case timeWentBackwards
    case nonPositiveAmount
    case amountOutOfRange
    case noThroughRoute
}

/// One party's share of a charge.
struct RailICFareClearingAllocation: Sendable, Equatable, Hashable, Codable {
    var partyID: String
    var minorUnits: Int
}

/// What one charge took and who gets it.
struct RailICFareClearingCharge: Sendable, Equatable, Hashable, Codable {
    /// The legs' fares added up (or the penalty's base).
    var grossMinor: Int
    var throughDiscountMinor: Int
    /// After the through discount and the rider's concession.
    var concessionMinor: Int
    var transferDiscountMinor: Int
    /// Seconds from the last trip's exit to this trip's entry, if there was one.
    var transferGapSec: Int?
    var netPaidMinor: Int
    var clearingFeeMinor: Int
    var allocations: [RailICFareClearingAllocation]
    /// How far this charge took the balance below zero.
    var overdraftUsedMinor: Int

    /// `sum(allocations) + clearingFeeMinor == netPaidMinor`, nothing negative.
    var conserves: Bool {
        allocations.reduce(0) { sum, share in sum + share.minorUnits } + clearingFeeMinor == netPaidMinor
            && allocations.allSatisfy { share in share.minorUnits >= 0 }
            && throughDiscountMinor >= 0 && transferDiscountMinor >= 0 && clearingFeeMinor >= 0
            && transferDiscountMinor <= concessionMinor
    }

    var signature: String {
        let gap = transferGapSec.map { seconds in String(seconds) } ?? "none"
        let parts = allocations.map { share in "\(share.partyID):\(share.minorUnits)" }.joined(separator: ",")
        return "gross=\(grossMinor) thr=\(throughDiscountMinor) conc=\(concessionMinor) xfer=\(transferDiscountMinor) gap=\(gap) "
            + "net=\(netPaidMinor) fee=\(clearingFeeMinor) alloc=\(parts) od=\(overdraftUsedMinor)"
    }
}

/// One processed event.
struct RailICFareClearingStep: Sendable, Equatable, Hashable, Codable {
    var kind: RailICFareClearingStepKind
    var gate: RailICFareClearingGateVerdict
    var charge: RailICFareClearingCharge?
    /// The least top-up that would let a `blockedTopUp` gate open.
    var needMinor: Int
    var balanceAfterMinor: Int
    var lockAfter: RailICFareClearingLock

    var signature: String {
        var parts = [kind.rawValue, gate.rawValue]
        if let charge { parts.append(charge.signature) }
        if needMinor > 0 { parts.append("need=\(needMinor)") }
        parts.append("bal=\(balanceAfterMinor) lock=\(lockAfter.rawValue)")
        return parts.joined(separator: " ")
    }
}

/// A whole case: its steps, the card at the end and the rejection that stopped it.
struct RailICFareClearingRun: Sendable, Equatable, Hashable, Codable {
    var steps: [RailICFareClearingStep]
    var finalState: RailICFareClearingCardState?
    var rejection: RailICFareClearingRejection?

    var signature: String {
        var parts = steps.map(\.signature)
        if let rejection { parts.append("reject:\(rejection.rawValue)") }
        return parts.joined(separator: " ; ")
    }
}

// MARK: - Engine

enum RailICFareClearingGateEngine {
    // MARK: Arithmetic

    /// `ceil(n / d)` for `n >= 0`, `d > 0`.
    static func ceilDiv(_ n: Int, _ d: Int) -> Int {
        (n + d - 1) / d
    }

    /// One leg's fare over `meters` on `op`'s line.
    static func legFare(_ op: RailICFareClearingOperator, meters: Int) -> Int {
        let extra = max(0, meters - op.baseMeters)
        return min(op.maxFareMinor, op.baseFareMinor + ceilDiv(extra, op.stepMeters) * op.stepFareMinor)
    }

    /// The rider's fare for `amount`: floor by per-mille, then the cap.
    static func concession(
        _ amount: Int, system: RailICFareClearingCardSystem, profile: RailICFareClearingRiderProfile,
        registry: RailICFareClearingRegistry
    ) -> Int {
        guard let rule = registry.profileRule(system, profile) else { return amount }
        let fare = amount * rule.permille / RailICFareClearingConstants.permilleDenominator
        return rule.capMinor > 0 ? min(fare, rule.capMinor) : fare
    }

    /// Largest-remainder split of `total` by `weights`: floors first, then
    /// one unit each by largest remainder, ties to the earlier index; all to
    /// the first when the weights add up to 0. The result always sums to `total`.
    static func allocate(_ total: Int, weights: [Int]) -> [Int] {
        guard !weights.isEmpty else { return [] }
        let whole = weights.reduce(0, +)
        guard whole > 0 else { return [total] + Array(repeating: 0, count: weights.count - 1) }
        var shares = weights.map { weight in total * weight / whole }
        let remainders = weights.map { weight in total * weight % whole }
        let left = total - shares.reduce(0, +)
        let order = weights.indices.sorted { a, b in remainders[a] != remainders[b] ? remainders[a] > remainders[b] : a < b }
        for index in order.prefix(left) { shares[index] += 1 }
        return shares
    }

    /// FNV-1a 64 of `text`'s UTF-8, as 16 lowercase hex digits.
    static func fnv1a64(_ text: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    // MARK: Charging

    /// Charges `net` to `state`, or returns the shortfall when it would pass
    /// the overdraft limit (the card unchanged).
    private static func settle(
        _ state: inout RailICFareClearingCardState, rule: RailICFareClearingCardRule, net: Int,
        parties: [String], weights: [Int], gross: Int, through: Int, concession: Int, transfer: Int, gap: Int?
    ) -> (charge: RailICFareClearingCharge?, need: Int) {
        let limit = rule.overdraftLimitMinor
        if state.balanceMinor - net < -limit {
            return (nil, net - limit - state.balanceMinor)
        }
        let fee = net * rule.clearingFeePermille / RailICFareClearingConstants.permilleDenominator
        let shares = allocate(net - fee, weights: weights)
        let old = state.balanceMinor
        state.balanceMinor = old - net
        let overdraft = max(0, -state.balanceMinor) - max(0, -old)
        let charge = RailICFareClearingCharge(
            grossMinor: gross, throughDiscountMinor: through, concessionMinor: concession,
            transferDiscountMinor: transfer, transferGapSec: gap, netPaidMinor: net, clearingFeeMinor: fee,
            allocations: zip(parties, shares).map { party, share in RailICFareClearingAllocation(partyID: party, minorUnits: share) },
            overdraftUsedMinor: overdraft
        )
        return (charge, 0)
    }

    /// The lock after a charge: a review stays (or is set); otherwise below zero locks until a top-up.
    private static func relock(_ state: inout RailICFareClearingCardState, review: Bool = false) {
        if review || state.lock == .review {
            state.lock = .review
        } else {
            state.lock = state.balanceMinor < 0 ? .topUp : .none
        }
    }

    private static func step(
        _ kind: RailICFareClearingStepKind, _ gate: RailICFareClearingGateVerdict,
        _ state: RailICFareClearingCardState, charge: RailICFareClearingCharge? = nil, need: Int = 0
    ) -> RailICFareClearingStep {
        RailICFareClearingStep(
            kind: kind, gate: gate, charge: charge, needMinor: need,
            balanceAfterMinor: state.balanceMinor, lockAfter: state.lock
        )
    }

    // MARK: Cards

    /// A fresh card for `seed`, or why it cannot be issued.
    static func issue(
        _ seed: RailICFareClearingCardSeed, registry: RailICFareClearingRegistry = .standard
    ) -> Result<RailICFareClearingCardState, RailICFareClearingRejection> {
        guard !seed.cardID.isEmpty,
              (0...RailICFareClearingConstants.maxAmountMinor).contains(seed.balanceMinor),
              registry.cardRule(seed.system) != nil,
              registry.profileRule(seed.system, seed.profile) != nil
        else { return .failure(.invalidCard) }
        return .success(RailICFareClearingCardState(seed: seed))
    }

    /// One event on `state`: the new card and what the gate did, or a
    /// rejection with the card left as it was.
    static func process(
        _ state: RailICFareClearingCardState, _ event: RailICFareClearingEvent,
        registry: RailICFareClearingRegistry = .standard
    ) -> Result<(state: RailICFareClearingCardState, step: RailICFareClearingStep), RailICFareClearingRejection> {
        guard let rule = registry.cardRule(state.system) else { return .failure(.invalidCard) }
        let time = event.timeSec
        if time < 0 { return .failure(.negativeTime) }
        if time > RailICFareClearingConstants.maxTimeSec { return .failure(.timeOutOfRange) }
        if time < state.lastEventSec { return .failure(.timeWentBackwards) }
        var card = state
        card.lastEventSec = time

        switch event.kind {
        case .topUp:
            guard event.amountMinor > 0 else { return .failure(.nonPositiveAmount) }
            guard card.balanceMinor + event.amountMinor <= RailICFareClearingConstants.maxAmountMinor else {
                return .failure(.amountOutOfRange)
            }
            card.balanceMinor += event.amountMinor
            if card.lock == .topUp, card.balanceMinor >= 0 { card.lock = .none }
            return .success((card, step(.topUp, .service, card)))
        case .counterClear:
            if card.lock == .review { card.lock = card.balanceMinor >= 0 ? .none : .topUp }
            return .success((card, step(.counter, .service, card)))
        case .tapIn, .tapOut:
            break
        }

        guard let station = registry.station(event.stationID),
              let op = registry.operatorRecord(station.operatorID)
        else { return .failure(.unknownStation) }
        guard op.system == card.system else { return .failure(.cardNotAccepted) }

        if event.kind == .tapIn {
            return .success(tapIn(card, untouched: state, time: time, station: station, op: op, rule: rule, registry: registry))
        }
        return tapOut(card, time: time, station: station, op: op, rule: rule, registry: registry)
    }

    private static func tapIn(
        _ start: RailICFareClearingCardState, untouched: RailICFareClearingCardState, time: Int,
        station: RailICFareClearingStation, op: RailICFareClearingOperator,
        rule: RailICFareClearingCardRule, registry: RailICFareClearingRegistry
    ) -> (state: RailICFareClearingCardState, step: RailICFareClearingStep) {
        var card = start
        var kind = RailICFareClearingStepKind.entry
        var charge: RailICFareClearingCharge?
        if let open = card.openEntry, let previous = registry.operatorRecord(open.operatorID) {
            let gross = previous.maxFareMinor
            let fare = concession(gross, system: card.system, profile: card.profile, registry: registry)
            let settled = settle(
                &card, rule: rule, net: fare, parties: [previous.id], weights: [gross],
                gross: gross, through: 0, concession: fare, transfer: 0, gap: nil
            )
            guard let paid = settled.charge else {
                var blocked = untouched
                blocked.lastEventSec = time
                return (blocked, step(.missedOut, .blockedTopUp, blocked, need: settled.need))
            }
            relock(&card)
            card.openEntry = nil
            card.lastTrip = nil
            kind = .missedOut
            charge = paid
        }
        if card.lock != .none {
            return (card, step(kind, .blockedLocked, card, charge: charge))
        }
        let floor = rule.entryNeedsBaseFare ? max(rule.entryMinimumMinor, op.baseFareMinor) : rule.entryMinimumMinor
        if card.balanceMinor < floor {
            return (card, step(kind, .blockedBalance, card, charge: charge))
        }
        card.openEntry = RailICFareClearingOpenEntry(stationID: station.id, operatorID: op.id, timeSec: time)
        return (card, step(kind, .open, card, charge: charge))
    }

    private static func tapOut(
        _ start: RailICFareClearingCardState, time: Int,
        station: RailICFareClearingStation, op: RailICFareClearingOperator,
        rule: RailICFareClearingCardRule, registry: RailICFareClearingRegistry
    ) -> Result<(state: RailICFareClearingCardState, step: RailICFareClearingStep), RailICFareClearingRejection> {
        var card = start
        guard let entry = card.openEntry,
              let entryStation = registry.station(entry.stationID),
              let entryOp = registry.operatorRecord(entry.operatorID)
        else {
            return .success(noEntry(card, op: op, rule: rule, registry: registry))
        }

        if entry.stationID == station.id {
            if time - entry.timeSec <= rule.sameStationWindowSec {
                card.openEntry = nil
                card.lastTrip = nil
                return .success((card, step(.sameFree, .open, card)))
            }
            let gross = op.baseFareMinor
            let fare = concession(gross, system: card.system, profile: card.profile, registry: registry)
            let settled = settle(
                &card, rule: rule, net: fare, parties: [op.id], weights: [gross],
                gross: gross, through: 0, concession: fare, transfer: 0, gap: nil
            )
            guard let paid = settled.charge else {
                return .success((card, step(.sameCharged, .blockedTopUp, card, need: settled.need)))
            }
            relock(&card)
            card.openEntry = nil
            card.lastTrip = nil
            return .success((card, step(.sameCharged, .open, card, charge: paid)))
        }

        // Cut the trip into legs.
        let kind: RailICFareClearingStepKind
        let legs: [(id: String, fare: Int)]
        var throughDiscount = 0
        if entryOp.id == op.id {
            kind = .single
            legs = [(op.id, legFare(op, meters: abs(entryStation.positionMeters - station.positionMeters)))]
        } else {
            guard let link = registry.throughRule(entryOp.id, op.id) else { return .failure(.noThroughRoute) }
            let entryIsA = link.operatorA == entryOp.id
            guard let boundaryIn = registry.station(entryIsA ? link.boundaryStationA : link.boundaryStationB),
                  let boundaryOut = registry.station(entryIsA ? link.boundaryStationB : link.boundaryStationA)
            else { return .failure(.unknownStation) }
            kind = .through
            legs = [
                (entryOp.id, legFare(entryOp, meters: abs(entryStation.positionMeters - boundaryIn.positionMeters))),
                (op.id, legFare(op, meters: abs(boundaryOut.positionMeters - station.positionMeters))),
            ]
            throughDiscount = min(link.throughDiscountMinor, legs.map { leg in leg.fare }.min() ?? 0)
        }
        let gross = legs.reduce(0) { sum, leg in sum + leg.fare }
        let fare = concession(gross - throughDiscount, system: card.system, profile: card.profile, registry: registry)

        // The transfer discount.
        var gap: Int?
        var transfer = 0
        var eligible = false
        if let trip = card.lastTrip {
            let measured = entry.timeSec - trip.exitTimeSec
            gap = measured
            if let transferLink = registry.transferRule(from: trip.exitOperatorID, to: entryOp.id),
               trip.chainLength < transferLink.maxChain, measured >= 0 {
                let within: Bool
                switch transferLink.anchor {
                case .previousExit: within = measured <= transferLink.windowSec
                case .journeyStart: within = entry.timeSec - trip.chainStartSec <= transferLink.windowSec
                }
                if within {
                    eligible = true
                    switch transferLink.mode {
                    case .fixedDiscount, .waiveUpToCap: transfer = min(transferLink.discountMinor, fare)
                    case .upgradeDifference: transfer = min(fare, trip.chainBestFareMinor)
                    }
                }
            }
        }
        let net = fare - transfer
        let settled = settle(
            &card, rule: rule, net: net, parties: legs.map { leg in leg.id }, weights: legs.map { leg in leg.fare },
            gross: gross, through: throughDiscount, concession: fare, transfer: transfer, gap: gap
        )
        guard let paid = settled.charge else {
            return .success((card, step(kind, .blockedTopUp, card, need: settled.need)))
        }
        relock(&card)
        if eligible, let trip = card.lastTrip {
            card.lastTrip = RailICFareClearingLastTrip(
                exitOperatorID: op.id, exitTimeSec: time, chainStartSec: trip.chainStartSec,
                chainLength: trip.chainLength + 1, chainBestFareMinor: max(trip.chainBestFareMinor, fare)
            )
        } else {
            card.lastTrip = RailICFareClearingLastTrip(
                exitOperatorID: op.id, exitTimeSec: time, chainStartSec: entry.timeSec,
                chainLength: 0, chainBestFareMinor: fare
            )
        }
        card.openEntry = nil
        return .success((card, step(kind, .open, card, charge: paid)))
    }

    private static func noEntry(
        _ start: RailICFareClearingCardState, op: RailICFareClearingOperator,
        rule: RailICFareClearingCardRule, registry: RailICFareClearingRegistry
    ) -> (state: RailICFareClearingCardState, step: RailICFareClearingStep) {
        var card = start
        let gross: Int
        let fare: Int
        switch rule.missingEntryPolicy {
        case .blockAtGate:
            return (card, step(.noEntry, .blockedNoEntry, card))
        case .chargeMinimumPenalty:
            gross = op.baseFareMinor + rule.missingEntryPenaltyMinor
            fare = concession(op.baseFareMinor, system: card.system, profile: card.profile, registry: registry)
                + rule.missingEntryPenaltyMinor
        case .chargeMaxFare, .maxFareLockPending:
            gross = op.maxFareMinor
            fare = concession(gross, system: card.system, profile: card.profile, registry: registry)
        }
        let settled = settle(
            &card, rule: rule, net: fare, parties: [op.id], weights: [gross],
            gross: gross, through: 0, concession: fare, transfer: 0, gap: nil
        )
        guard let paid = settled.charge else {
            return (card, step(.noEntry, .blockedTopUp, card, need: settled.need))
        }
        relock(&card, review: rule.missingEntryPolicy == .maxFareLockPending)
        card.lastTrip = nil
        return (card, step(.noEntry, .open, card, charge: paid))
    }

    // MARK: Cases

    /// Plays a case's events in order, stopping at the first rejection.
    static func run(_ testCase: RailICFareClearingCase, registry: RailICFareClearingRegistry = .standard) -> RailICFareClearingRun {
        var card: RailICFareClearingCardState
        switch issue(testCase.card, registry: registry) {
        case .success(let issued): card = issued
        case .failure(let reason): return RailICFareClearingRun(steps: [], finalState: nil, rejection: reason)
        }
        var steps: [RailICFareClearingStep] = []
        for event in testCase.events {
            switch process(card, event, registry: registry) {
            case .success(let outcome):
                card = outcome.state
                steps.append(outcome.step)
            case .failure(let reason):
                return RailICFareClearingRun(steps: steps, finalState: card, rejection: reason)
            }
        }
        return RailICFareClearingRun(steps: steps, finalState: card, rejection: nil)
    }

    static var allStandardCases: [RailICFareClearingCase] {
        RailICFareClearingRegistry.standardScenarios + RailICFareClearingRegistry.standardAuditCases
    }

    /// FNV-1a 64 of every standard case's signature, joined by newlines.
    static func signatureDigest(registry: RailICFareClearingRegistry = .standard) -> String {
        fnv1a64(allStandardCases.map { testCase in run(testCase, registry: registry).signature }.joined(separator: "\n"))
    }

    /// The standard cases whose signature is not the pinned one, as `id: got` lines.
    static func mismatches(registry: RailICFareClearingRegistry = .standard) -> [String] {
        allStandardCases.compactMap { testCase in
            let got = run(testCase, registry: registry).signature
            return got == testCase.expected ? nil : "\(testCase.id): \(got)"
        }
    }

    /// Problems with the registry's own data (empty when it is sound).
    static func selfCheck(_ registry: RailICFareClearingRegistry = .standard) -> [String] {
        var problems: [String] = []
        for system in RailICFareClearingCardSystem.allCases where registry.cardRule(system) == nil {
            problems.append("no card rule for \(system.rawValue)")
        }
        for rule in registry.cardRules {
            if rule.minorPerMajor <= 0 || rule.clearingFeePermille < 0 || rule.clearingFeePermille > RailICFareClearingConstants.permilleDenominator
                || rule.entryMinimumMinor < 0 || rule.overdraftLimitMinor < 0 || rule.sameStationWindowSec < 0
                || rule.missingEntryPenaltyMinor < 0 {
                problems.append("card rule \(rule.system.rawValue) has a value out of range")
            }
        }
        for op in registry.operators {
            if op.baseFareMinor < 0 || op.baseMeters < 0 || op.stepMeters <= 0 || op.stepFareMinor < 0 || op.maxFareMinor < op.baseFareMinor {
                problems.append("operator \(op.id) has a fare out of range")
            }
        }
        for station in registry.stations {
            if registry.operatorRecord(station.operatorID) == nil { problems.append("station \(station.id) has no operator") }
            if !(0...RailICFareClearingConstants.maxMeters).contains(station.positionMeters) {
                problems.append("station \(station.id) is out of range")
            }
        }
        let ids = registry.stations.map(\.id)
        if Set(ids).count != ids.count { problems.append("a station id is used twice") }
        for rule in registry.throughRules {
            let a = registry.station(rule.boundaryStationA)
            let b = registry.station(rule.boundaryStationB)
            if a?.operatorID != rule.operatorA || b?.operatorID != rule.operatorB || rule.throughDiscountMinor < 0 {
                problems.append("through rule \(rule.id) is inconsistent")
            }
        }
        for rule in registry.transferRules {
            let from = registry.operatorRecord(rule.fromOperatorID)
            let to = registry.operatorRecord(rule.toOperatorID)
            if from == nil || to == nil || from?.system != to?.system || rule.windowSec < 0 || rule.discountMinor < 0
                || !(1...RailICFareClearingConstants.maxChainLimit).contains(rule.maxChain) {
                problems.append("transfer rule \(rule.id) is inconsistent")
            }
        }
        for system in RailICFareClearingCardSystem.allCases {
            for profile in RailICFareClearingRiderProfile.allCases {
                guard let rule = registry.profileRule(system, profile) else {
                    problems.append("no profile rule for \(system.rawValue) \(profile.rawValue)")
                    continue
                }
                if !(0...RailICFareClearingConstants.permilleDenominator).contains(rule.permille) || rule.capMinor < 0 {
                    problems.append("profile rule \(system.rawValue) \(profile.rawValue) is out of range")
                }
            }
        }
        return problems
    }
}
