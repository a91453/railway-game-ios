import Foundation

// Decision 1511: the integer engine of ``JapanCrossRegionTransferRegistry``.
// Three parts: the walk a connection needs at a hub and whether a late
// connection is comfortable, tight, held for or missed; the fare of a
// journey across operators (connection discount rounded down to 10 yen,
// IC transfer discounts, through-running deductions) settled between the
// operators so that the shares add up to the fare to the yen; and the
// sixteen standard cases, compared character for character. Whole numbers
// only, no randomness and no clock: the same input always gives the same
// output on every platform.

// MARK: - Results

enum JapanCrossRegionConnectionOutcome: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The margin is at least ``JapanCrossRegionTransferConstants/comfortableMarginSec``.
    case comfortableConnection
    /// The passenger makes it with less margin than that.
    case tightConnection
    /// Short, but the outbound train waits for the passenger.
    case holdTriggered
    /// Short, and the train cannot wait: the passenger takes the next one.
    case missedRebookNext
}

struct JapanCrossRegionConnectionResult: Sendable, Equatable, Hashable, Codable {
    var outcome: JapanCrossRegionConnectionOutcome
    var availableSec: Int
    var requiredSec: Int
    /// `availableSec - requiredSec`; negative when short.
    var marginSec: Int
    /// How long the outbound train is held (only ``JapanCrossRegionConnectionOutcome/holdTriggered``).
    var holdSec: Int
    /// When the passenger actually leaves the hub.
    var departureSec: Int
    /// From the actual arrival to that departure.
    var passengerWaitSec: Int
    /// How much later than planned the passenger leaves.
    var netDelaySec: Int
}

/// One operator's share of a fare.
struct JapanCrossRegionOperatorShare: Sendable, Equatable, Hashable, Codable {
    var operatorID: String
    var amountJPY: Int
}

struct JapanCrossRegionFareSettlement: Sendable, Equatable, Hashable, Codable {
    var kind: JapanCrossRegionFareKind
    /// What the passenger pays.
    var netPassengerFareJPY: Int
    /// How much less than the legs' and charges' full amounts that is.
    var discountJPY: Int
    /// Per operator, in the order operators first appear among the legs.
    var shares: [JapanCrossRegionOperatorShare]
}

enum JapanCrossRegionTransferError: Error, Sendable, Equatable, Hashable, Codable {
    case unknownHub
    case unknownLink
    case linkNotAtHub
    case timeOutOfRange
    case departureBeforeArrival
    case invalidNextDeparture
    case noNextDeparture
    case noReachableDeparture
    case invalidLegCount
    case negativeAmount
    case amountOutOfRange
    case invalidDistance
    case notTenYenUnit
    case missingBaseFare
    case missingJRLeg
    case unexpectedLegFare
    case unexpectedJRCharge
    case expressChargeMismatch
    case noThroughRunningRule

    /// The name used in a case's signature.
    var code: String {
        switch self {
        case .unknownHub: "unknownHub"
        case .unknownLink: "unknownLink"
        case .linkNotAtHub: "linkNotAtHub"
        case .timeOutOfRange: "timeOutOfRange"
        case .departureBeforeArrival: "departureBeforeArrival"
        case .invalidNextDeparture: "invalidNextDeparture"
        case .noNextDeparture: "noNextDeparture"
        case .noReachableDeparture: "noReachableDeparture"
        case .invalidLegCount: "invalidLegCount"
        case .negativeAmount: "negativeAmount"
        case .amountOutOfRange: "amountOutOfRange"
        case .invalidDistance: "invalidDistance"
        case .notTenYenUnit: "notTenYenUnit"
        case .missingBaseFare: "missingBaseFare"
        case .missingJRLeg: "missingJRLeg"
        case .unexpectedLegFare: "unexpectedLegFare"
        case .unexpectedJRCharge: "unexpectedJRCharge"
        case .expressChargeMismatch: "expressChargeMismatch"
        case .noThroughRunningRule: "noThroughRunningRule"
        }
    }
}

/// A case's result: a connection, a fare, or a rejection.
enum JapanCrossRegionCaseResult: Sendable, Equatable, Hashable, Codable {
    case connection(JapanCrossRegionConnectionResult)
    case fare(JapanCrossRegionFareSettlement)
    case rejected(JapanCrossRegionTransferError)
}

// MARK: - Engine

enum JapanCrossRegionTransferEngine {
    typealias Constants = JapanCrossRegionTransferConstants
    typealias Registry = JapanCrossRegionTransferRegistry

    // MARK: Transfer time

    /// The seconds a link needs: the walk, plus the peak penalty at the
    /// peak and the step-free extra in accessible mode.
    static func requiredSec(link: JapanCrossRegionTransferLink, peak: Bool, accessible: Bool) -> Int {
        link.minTransferSec + (peak ? link.peakPenaltySec : 0) + (accessible ? link.accessibleExtraSec : 0)
    }

    /// Whether a connection is comfortable, tight, held for or missed.
    static func evaluateConnection(
        _ request: JapanCrossRegionConnectionRequest,
        hubs: [JapanCrossRegionHub] = Registry.hubs,
        links: [JapanCrossRegionTransferLink] = Registry.links,
        holdRules: [JapanCrossRegionHoldRule] = Registry.holdRules
    ) -> Result<JapanCrossRegionConnectionResult, JapanCrossRegionTransferError> {
        guard hubs.contains(where: { $0.id == request.hubID }) else { return .failure(.unknownHub) }
        guard let link = links.first(where: { $0.id == request.linkID }) else { return .failure(.unknownLink) }
        guard link.hubID == request.hubID else { return .failure(.linkNotAtHub) }
        var times = [request.scheduledArrivalSec, request.actualArrivalSec, request.scheduledDepartureSec]
        if let next = request.nextDepartureSec { times.append(next) }
        guard times.allSatisfy({ (0 ... Constants.maxTimeSec).contains($0) }) else { return .failure(.timeOutOfRange) }
        guard request.scheduledDepartureSec >= request.scheduledArrivalSec else { return .failure(.departureBeforeArrival) }
        if let next = request.nextDepartureSec, next <= request.scheduledDepartureSec {
            return .failure(.invalidNextDeparture)
        }

        let available = request.scheduledDepartureSec - request.actualArrivalSec
        let required = requiredSec(link: link, peak: request.peak, accessible: request.accessible)
        let margin = available - required

        func result(_ outcome: JapanCrossRegionConnectionOutcome, hold: Int, departure: Int) -> JapanCrossRegionConnectionResult {
            JapanCrossRegionConnectionResult(
                outcome: outcome, availableSec: available, requiredSec: required, marginSec: margin, holdSec: hold,
                departureSec: departure, passengerWaitSec: departure - request.actualArrivalSec,
                netDelaySec: departure - request.scheduledDepartureSec)
        }

        if margin >= Constants.comfortableMarginSec {
            return .success(result(.comfortableConnection, hold: 0, departure: request.scheduledDepartureSec))
        }
        if margin >= 0 {
            return .success(result(.tightConnection, hold: 0, departure: request.scheduledDepartureSec))
        }
        let shortfall = -margin
        let maxHold = min(holdRules.first { $0.holdClass == request.outboundClass }?.maxHoldSec ?? 0, Constants.maxHoldCapSec)
        if maxHold > 0, shortfall <= maxHold {
            return .success(result(.holdTriggered, hold: shortfall, departure: request.scheduledDepartureSec + shortfall))
        }
        guard let next = request.nextDepartureSec else { return .failure(.noNextDeparture) }
        guard next - request.actualArrivalSec >= required else { return .failure(.noReachableDeparture) }
        return .success(result(.missedRebookNext, hold: 0, departure: next))
    }

    // MARK: Fares

    /// `x` rounded down to a whole 10 yen (`x >= 0`).
    static func roundDown10JPY(_ amount: Int) -> Int {
        amount - amount % Constants.yenRoundingUnit
    }

    /// The index of the main-haul leg among `indices`: the longest, the
    /// first of equals. `nil` for none.
    static func primaryIndex(of indices: [Int], legs: [JapanCrossRegionFareLeg]) -> Int? {
        var best: Int?
        for index in indices where best.map({ legs[index].distanceM > legs[$0].distanceM }) ?? true {
            best = index
        }
        return best
    }

    /// `total` split in proportion to `weights` with whole-yen floors; what
    /// the floors leave goes to `primary`. The shares always add up to
    /// `total`. With no weight at all (or no total) every share is 0.
    static func zeroLeakSplit(total: Int, weights: [Int], primary: Int) -> [Int] {
        let sum = weights.reduce(0, +)
        guard total > 0, sum > 0 else { return weights.map { _ in 0 } }
        var shares = weights.map { total * $0 / sum }
        shares[primary] += total - shares.reduce(0, +)
        return shares
    }

    /// The fare of a journey and each operator's share of it.
    static func settleFare(
        _ request: JapanCrossRegionFareRequest,
        hubs: [JapanCrossRegionHub] = Registry.hubs,
        links: [JapanCrossRegionTransferLink] = Registry.links,
        discountRules: [JapanCrossRegionTransferDiscountRule] = Registry.transferDiscountRules,
        throughRules: [JapanCrossRegionThroughRunningRule] = Registry.throughRunningRules
    ) -> Result<JapanCrossRegionFareSettlement, JapanCrossRegionTransferError> {
        guard let hub = hubs.first(where: { $0.id == request.hubID }) else { return .failure(.unknownHub) }
        let legs = request.legs
        let minLegs = request.kind == .jrThroughTicket ? 1 : 2
        guard (minLegs ... Constants.maxLegs).contains(legs.count) else { return .failure(.invalidLegCount) }
        let amounts = [request.baseFareJPY, request.shinkansenExpressJPY, request.conventionalExpressJPY] + legs.map(\.fareJPY)
        guard amounts.allSatisfy({ $0 >= 0 }) else { return .failure(.negativeAmount) }
        guard amounts.allSatisfy({ $0 <= Constants.maxAmountJPY }) else { return .failure(.amountOutOfRange) }
        guard legs.allSatisfy({ (1 ... Constants.maxLegDistanceM).contains($0.distanceM) }) else { return .failure(.invalidDistance) }

        // Per-leg shares, summed per operator at the end.
        var legShares = legs.map { _ in 0 }
        func add(_ total: Int, over indices: [Int], weight: (JapanCrossRegionFareLeg) -> Int) {
            guard let primary = primaryIndex(of: indices, legs: legs) else { return }
            let split = zeroLeakSplit(total: total, weights: indices.map { weight(legs[$0]) }, primary: indices.firstIndex(of: primary) ?? 0)
            for (position, index) in indices.enumerated() { legShares[index] += split[position] }
        }
        let all = Array(legs.indices)
        let fullAmount: Int
        let net: Int

        switch request.kind {
        case .jrThroughTicket:
            let jr = all.filter { legs[$0].role != .otherOperator }
            let shinkansen = all.filter { legs[$0].role == .jrShinkansen }
            let limitedExpress = all.filter { legs[$0].role == .jrLimitedExpress }
            let other = all.filter { legs[$0].role == .otherOperator }
            guard !jr.isEmpty else { return .failure(.missingJRLeg) }
            guard request.baseFareJPY > 0 else { return .failure(.missingBaseFare) }
            let unit = Constants.yenRoundingUnit
            guard [request.baseFareJPY, request.shinkansenExpressJPY, request.conventionalExpressJPY].allSatisfy({ $0 % unit == 0 }) else {
                return .failure(.notTenYenUnit)
            }
            guard jr.allSatisfy({ legs[$0].fareJPY == 0 }) else { return .failure(.unexpectedLegFare) }
            guard shinkansen.isEmpty == (request.shinkansenExpressJPY == 0),
                  limitedExpress.isEmpty == (request.conventionalExpressJPY == 0)
            else { return .failure(.expressChargeMismatch) }

            let eligible = request.sameDayTransfer && !shinkansen.isEmpty && !limitedExpress.isEmpty && hub.shinkansenHub
                && links.contains { $0.hubID == hub.id && $0.type == .shinkansenToConventionalGate }
            let conventional = eligible
                ? roundDown10JPY(request.conventionalExpressJPY * (Constants.permilleDenominator - Constants.connectionDiscountPermille) / Constants.permilleDenominator)
                : request.conventionalExpressJPY
            let otherFares = other.reduce(0) { $0 + legs[$1].fareJPY }
            let otherPart = max(0, otherFares - boundaryDiscount(legs: legs, rules: discountRules))

            add(request.baseFareJPY, over: jr, weight: \.distanceM)
            add(request.shinkansenExpressJPY, over: shinkansen, weight: \.distanceM)
            add(conventional, over: limitedExpress, weight: \.distanceM)
            add(otherPart, over: other, weight: \.fareJPY)
            fullAmount = request.baseFareJPY + request.shinkansenExpressJPY + request.conventionalExpressJPY + otherFares
            net = request.baseFareJPY + request.shinkansenExpressJPY + conventional + otherPart

        case .icMultiOperator:
            guard request.baseFareJPY == 0, request.shinkansenExpressJPY == 0, request.conventionalExpressJPY == 0 else {
                return .failure(.unexpectedJRCharge)
            }
            fullAmount = legs.reduce(0) { $0 + $1.fareJPY }
            net = max(0, fullAmount - boundaryDiscount(legs: legs, rules: discountRules))
            add(net, over: all, weight: \.fareJPY)

        case .physicalThroughRunning:
            guard request.baseFareJPY == 0, request.shinkansenExpressJPY == 0, request.conventionalExpressJPY == 0 else {
                return .failure(.unexpectedJRCharge)
            }
            var deduction = 0
            for index in 1 ..< legs.count {
                guard let rule = throughRule(legs[index - 1].lineID, legs[index].lineID, rules: throughRules) else {
                    return .failure(.noThroughRunningRule)
                }
                deduction += rule.duplicateBaseDeductionJPY
            }
            fullAmount = legs.reduce(0) { $0 + $1.fareJPY }
            net = roundDown10JPY(max(0, fullAmount - deduction))
            add(net, over: all, weight: \.fareJPY)
        }

        var shares: [JapanCrossRegionOperatorShare] = []
        for (index, leg) in legs.enumerated() {
            if let position = shares.firstIndex(where: { $0.operatorID == leg.operatorID }) {
                shares[position].amountJPY += legShares[index]
            } else {
                shares.append(JapanCrossRegionOperatorShare(operatorID: leg.operatorID, amountJPY: legShares[index]))
            }
        }
        return .success(JapanCrossRegionFareSettlement(kind: request.kind, netPassengerFareJPY: net, discountJPY: fullAmount - net, shares: shares))
    }

    /// The IC transfer discounts at every change of operator between
    /// consecutive legs (0 where no rule names the pair).
    static func boundaryDiscount(legs: [JapanCrossRegionFareLeg], rules: [JapanCrossRegionTransferDiscountRule]) -> Int {
        guard legs.count > 1 else { return 0 }
        var total = 0
        for index in 1 ..< legs.count {
            let a = legs[index - 1].operatorID
            let b = legs[index].operatorID
            guard a != b else { continue }
            total += rules.first { ($0.operatorA == a && $0.operatorB == b) || ($0.operatorA == b && $0.operatorB == a) }?.discountJPY ?? 0
        }
        return total
    }

    static func throughRule(_ a: String, _ b: String, rules: [JapanCrossRegionThroughRunningRule]) -> JapanCrossRegionThroughRunningRule? {
        rules.first { ($0.lineA == a && $0.lineB == b) || ($0.lineA == b && $0.lineB == a) }
    }

    // MARK: Standard cases

    static func run(_ input: JapanCrossRegionCaseInput) -> JapanCrossRegionCaseResult {
        switch input {
        case let .connection(request):
            switch evaluateConnection(request) {
            case let .success(result): .connection(result)
            case let .failure(error): .rejected(error)
            }
        case let .fare(request):
            switch settleFare(request) {
            case let .success(settlement): .fare(settlement)
            case let .failure(error): .rejected(error)
            }
        }
    }

    /// The one-line text a case's result is compared by (the audit script
    /// builds the same text).
    static func signature(of result: JapanCrossRegionCaseResult) -> String {
        switch result {
        case let .connection(r):
            "\(r.outcome.rawValue)|available=\(r.availableSec)|required=\(r.requiredSec)|margin=\(r.marginSec)|hold=\(r.holdSec)|departure=\(r.departureSec)|wait=\(r.passengerWaitSec)|delay=\(r.netDelaySec)"
        case let .fare(s):
            (["fare", "net=\(s.netPassengerFareJPY)", "discount=\(s.discountJPY)"] + s.shares.map { "\($0.operatorID)=\($0.amountJPY)" }).joined(separator: "|")
        case let .rejected(error):
            "reject|\(error.code)"
        }
    }

    /// Every standard case whose result differs from its expected
    /// signature, with what it gave instead.
    static func mismatches(_ cases: [JapanCrossRegionStandardCase] = Registry.cases) -> [(id: String, expected: String, actual: String)] {
        cases.compactMap { item in
            let actual = signature(of: run(item.input))
            return actual == item.expected ? nil : (item.id, item.expected, actual)
        }
    }

    /// FNV-1a (64-bit) of the sixteen signatures joined by newlines, as 16
    /// hex digits; the audit script and the decision pin the same digest.
    static func signatureDigest(_ cases: [JapanCrossRegionStandardCase] = Registry.cases) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in cases.map(\.expected).joined(separator: "\n").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
