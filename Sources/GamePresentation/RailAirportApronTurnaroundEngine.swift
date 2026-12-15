// RAIL-AIRPORT-APRON-TURNAROUND-SPEC (decision 1568): the deterministic
// whole-number engine of RailAirportApronTurnaroundSpec.swift. No floating
// point, no randomness, no clock: the same request gives the same verdict
// and the same text on every platform.
//
// tools/airport-audit/rail_airport_apron_turnaround_audit.py repeats each
// rule below in Python and compares the sixteen standard outputs exactly.

import Foundation

/// What the interlock does to a neighbouring stand while a request holds
/// its own stand.
enum RailAirportApronLock: Sendable, Equatable, Codable {
    /// The neighbour's own envelope already clears the request.
    case clear
    /// The neighbour takes nothing wider than this many millimetres.
    case cap(Int)
    /// The neighbour takes nothing at all (not even code C clears).
    case blocked
}

/// The outcome of a stand request.
enum RailAirportApronStandOutcome: String, Sendable, Equatable, Codable, CaseIterable {
    case assigned
    case deferred
    case downgrade
    case rejected
}

/// One neighbour's lock.
struct RailAirportApronStandLock: Sendable, Equatable, Codable {
    let stand: String
    let lock: RailAirportApronLock
}

/// A stand request's verdict.
struct RailAirportApronStandVerdict: Sendable, Equatable, Codable {
    let outcome: RailAirportApronStandOutcome
    /// The type that takes the stand (the fallback after a downgrade).
    let typeCode: String
    let wingspanMm: Int
    let onSec: Int
    let offSec: Int
    let waitSec: Int
    /// The occupied neighbours the request waited for or clashed with.
    let blockingStands: [String]
    let locks: [RailAirportApronStandLock]
    let reason: String?
    let text: String
}

/// How a leg of a rotation ended.
enum RailAirportApronLegStatus: String, Sendable, Equatable, Codable, CaseIterable {
    case flown
    case diverted
    case curfewCancel
    case cancelled
}

/// One leg as the engine flew it.
struct RailAirportApronLegResult: Sendable, Equatable, Codable {
    let flight: String
    let status: RailAirportApronLegStatus
    let tail: String
    let offSec: Int
    let landSec: Int
    let inSec: Int
    /// `turnReadySec`: in-block plus deboarding, cleaning and boarding.
    let readySec: Int
    let delaySec: Int
}

/// A rotation's verdict.
struct RailAirportApronTurnaroundVerdict: Sendable, Equatable, Codable {
    let rejectedReason: String?
    let legs: [RailAirportApronLegResult]
    let text: String
}

/// What happens to the last airport train.
enum RailAirportApronHoldOutcome: String, Sendable, Equatable, Codable, CaseIterable {
    case onTime
    case hold
    case released
    case rejected
}

/// A last-train hold verdict.
struct RailAirportApronHoldVerdict: Sendable, Equatable, Codable {
    let outcome: RailAirportApronHoldOutcome
    let holdSec: Int
    let departSec: Int
    let clearSec: Int
    let possessionStartSec: Int
    let possessionSec: Int
    let text: String
}

enum RailAirportApronTurnaroundEngine {
    typealias Registry = RailAirportApronRegistry

    // MARK: Arithmetic

    /// Division rounding up, for a non-negative numerator and a positive
    /// denominator.
    static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }

    /// `HH:MM`, or `HH:MM:SS` when the second is not whole; hours run past
    /// 24 into the next morning.
    static func clock(_ sec: Int) -> String {
        let hours = sec / 3_600, minutes = (sec % 3_600) / 60, seconds = sec % 60
        let base = pad(hours) + ":" + pad(minutes)
        return seconds == 0 ? base : base + ":" + pad(seconds)
    }

    private static func pad(_ value: Int) -> String {
        value < 10 ? "0" + String(value) : String(value)
    }

    // MARK: 1. Wingspan envelopes and the adjacent-stand interlock

    /// The code letter of a wingspan; nil outside code C to F.
    static func code(forWingspanMm span: Int) -> RailAirportApronCode? {
        if span < Registry.codeCMinWingspanMm || span >= Registry.codeFLimitWingspanMm { return nil }
        if span < Registry.codeDMinWingspanMm { return .codeC }
        if span < Registry.codeEMinWingspanMm { return .codeD }
        if span < Registry.codeFMinWingspanMm { return .codeE }
        return .codeF
    }

    /// The widest wingspan (inclusive) a stand of `code` takes.
    static func envelopeMaxMm(_ code: RailAirportApronCode) -> Int {
        switch code {
        case .codeC: Registry.codeDMinWingspanMm - 1
        case .codeD: Registry.codeEMinWingspanMm - 1
        case .codeE: Registry.codeFMinWingspanMm - 1
        case .codeF: Registry.codeFLimitWingspanMm - 1
        }
    }

    static func body(forWingspanMm span: Int) -> RailAirportApronBody {
        span < Registry.codeDMinWingspanMm ? .narrow : .wide
    }

    /// ICAO's wing-tip clearance at a stand for an aircraft of this span.
    static func clearanceMm(forWingspanMm span: Int) -> Int {
        span < Registry.codeDMinWingspanMm ? Registry.codeCClearanceMm : Registry.codeDEFClearanceMm
    }

    /// Two aircraft keep the wider of their two clearances.
    static func pairClearanceMm(_ a: Int, _ b: Int) -> Int {
        max(clearanceMm(forWingspanMm: a), clearanceMm(forWingspanMm: b))
    }

    /// `exactMath`: the least centre distance two stands need, half the sum
    /// of the spans (rounded up to the millimetre) plus the clearance.
    static func requiredCentreDistanceMm(_ a: Int, _ b: Int) -> Int {
        ceilDiv(a + b, 2) + pairClearanceMm(a, b)
    }

    /// `exactMath`: whether two aircraft on stands `distance` apart touch
    /// the clearance: `2 × D < Sa + Sb + 2 × m`, which for whole
    /// millimetres is the same as `D < ceil((Sa + Sb) / 2) + m`.
    static func conflicts(distanceMm distance: Int, _ a: Int, _ b: Int) -> Bool {
        2 * distance < a + b + 2 * pairClearanceMm(a, b)
    }

    /// What a neighbour `distance` away, built for `envelope`, may take
    /// while an aircraft of `span` stands next to it.
    static func lock(distanceMm distance: Int, requestMm span: Int, envelope: RailAirportApronCode) -> RailAirportApronLock {
        let widest = envelopeMaxMm(envelope)
        if !conflicts(distanceMm: distance, span, widest) { return .clear }
        let wide = 2 * distance - span - 2 * Registry.codeDEFClearanceMm
        if wide >= Registry.codeDMinWingspanMm { return .cap(min(wide, widest)) }
        let narrow = min(Registry.codeDMinWingspanMm - 1, 2 * distance - span - 2 * clearanceMm(forWingspanMm: span))
        return narrow >= Registry.codeCMinWingspanMm ? .cap(narrow) : .blocked
    }

    /// The occupied neighbours whose aircraft clash with `span` during
    /// `[on, off)`.
    static func clashes(_ neighbors: [RailAirportApronNeighbor], span: Int, on: Int, off: Int) -> [RailAirportApronNeighbor] {
        neighbors.filter { neighbor in
            guard let occupant = neighbor.occupant else { return false }
            return occupant.inSec < off && on < occupant.outSec
                && conflicts(distanceMm: neighbor.centreDistanceMm, span, occupant.wingspanMm)
        }
    }

    static func standLock(_ request: RailAirportApronStandRequest) -> RailAirportApronStandVerdict {
        let head = request.airport + " "
        func rejected(_ reason: String) -> RailAirportApronStandVerdict {
            RailAirportApronStandVerdict(
                outcome: .rejected, typeCode: request.typeCode, wingspanMm: request.wingspanMm, onSec: request.onSec,
                offSec: request.offSec, waitSec: 0, blockingStands: [], locks: [], reason: reason,
                text: head + "rejected " + request.typeCode + "@" + request.stand + " reason=" + reason)
        }
        let occupants = request.neighbors.compactMap(\.occupant)
        if request.onSec < 0 || request.offSec < 0 || occupants.contains(where: { o in o.inSec < 0 || o.outSec < 0 }) {
            return rejected("negativeTime")
        }
        if request.wingspanMm <= 0 || (request.fallbackWingspanMm ?? 1) <= 0
            || request.neighbors.contains(where: { n in n.centreDistanceMm <= 0 })
            || occupants.contains(where: { o in o.wingspanMm <= 0 }) {
            return rejected("nonPositiveLength")
        }
        if request.offSec <= request.onSec || occupants.contains(where: { o in o.outSec <= o.inSec }) {
            return rejected("emptyWindow")
        }
        let spans = [request.wingspanMm] + (request.fallbackWingspanMm.map { span in [span] } ?? []) + occupants.map(\.wingspanMm)
        if spans.contains(where: { span in code(forWingspanMm: span) == nil }) {
            return rejected("outsideCodeCtoF")
        }

        func locks(for span: Int) -> [RailAirportApronStandLock] {
            request.neighbors.compactMap { neighbor in
                let found = Self.lock(distanceMm: neighbor.centreDistanceMm, requestMm: span, envelope: neighbor.envelope)
                return found == .clear ? nil : RailAirportApronStandLock(stand: neighbor.stand, lock: found)
            }
        }
        func lockText(_ locks: [RailAirportApronStandLock]) -> String {
            if locks.isEmpty { return "none" }
            return locks.map { item in
                switch item.lock {
                case .cap(let mm): item.stand + ":cap=" + (code(forWingspanMm: mm)?.rawValue ?? "?") + "/" + String(mm)
                case .blocked: item.stand + ":blocked"
                case .clear: item.stand + ":clear"
                }
            }.joined(separator: ",")
        }

        let envelopeFits = request.wingspanMm <= envelopeMaxMm(request.envelope)
        let firstClashes = clashes(request.neighbors, span: request.wingspanMm, on: request.onSec, off: request.offSec)
        var reason = "standEnvelope"
        if envelopeFits {
            let duration = request.offSec - request.onSec
            var start = request.onSec
            var waitedFor: [String] = []
            var settled = false
            while start - request.onSec <= Registry.standDeferMaxSec {
                let found = clashes(request.neighbors, span: request.wingspanMm, on: start, off: start + duration)
                if found.isEmpty {
                    settled = true
                    break
                }
                for neighbor in found where !waitedFor.contains(neighbor.stand) { waitedFor.append(neighbor.stand) }
                start = found.compactMap { neighbor in neighbor.occupant?.outSec }.max() ?? start
            }
            if settled {
                let wait = start - request.onSec
                let given = locks(for: request.wingspanMm)
                let window = "on=" + clock(start) + " off=" + clock(start + duration)
                let text = wait == 0
                    ? head + "assigned " + request.typeCode + "@" + request.stand + " " + window + " locks=" + lockText(given)
                    : head + "deferred " + request.typeCode + "@" + request.stand + " " + window + " wait=+" + String(wait)
                        + "s after=" + waitedFor.joined(separator: ",") + " locks=" + lockText(given)
                return RailAirportApronStandVerdict(
                    outcome: wait == 0 ? .assigned : .deferred, typeCode: request.typeCode, wingspanMm: request.wingspanMm,
                    onSec: start, offSec: start + duration, waitSec: wait, blockingStands: waitedFor, locks: given,
                    reason: nil, text: text)
            }
            reason = "neighborConflict(" + firstClashes.map(\.stand).joined(separator: ",") + ")"
        }
        if let fallbackCode = request.fallbackTypeCode, let fallbackSpan = request.fallbackWingspanMm,
           fallbackSpan <= envelopeMaxMm(request.envelope),
           clashes(request.neighbors, span: fallbackSpan, on: request.onSec, off: request.offSec).isEmpty {
            let given = locks(for: fallbackSpan)
            return RailAirportApronStandVerdict(
                outcome: .downgrade, typeCode: fallbackCode, wingspanMm: fallbackSpan, onSec: request.onSec,
                offSec: request.offSec, waitSec: 0, blockingStands: firstClashes.map(\.stand), locks: given, reason: reason,
                text: head + "downgrade->" + fallbackCode + "@" + request.stand + " reason=" + reason + " on="
                    + clock(request.onSec) + " off=" + clock(request.offSec) + " locks=" + lockText(given))
        }
        return rejected(reason)
    }

    // MARK: 2. Cross-leg airframe turnaround

    /// `exactMath`: the landing second rounded up to the whole minute.
    static func roundedLanding(_ sec: Int) -> Int {
        ceilDiv(sec, Registry.landingRoundingSec) * Registry.landingRoundingSec
    }

    static func steps(_ airport: RailAirportApronAirport, _ body: RailAirportApronBody) -> RailAirportApronTurnSteps {
        body == .narrow ? airport.narrow : airport.wide
    }

    /// The least ground time from in-block to push-back.
    static func groundSec(_ airport: RailAirportApronAirport, _ body: RailAirportApronBody) -> Int {
        let steps = Self.steps(airport, body)
        return steps.deboardSec + steps.cleanSec + steps.boardSec
    }

    /// Whether movements are allowed at `sec` (no curfew, or between the
    /// reopening and the cut-off, both included).
    static func open(_ curfew: RailAirportApronCurfew?, cutoff: (RailAirportApronCurfew) -> Int, at sec: Int) -> Bool {
        guard let curfew else { return true }
        let day = sec % Registry.secondsPerDay
        return curfew.reopenSec <= day && day <= cutoff(curfew)
    }

    static func turnaround(_ request: RailAirportApronTurnaroundRequest) -> RailAirportApronTurnaroundVerdict {
        let head = request.tail + " " + request.typeCode
        func rejected(_ reason: String) -> RailAirportApronTurnaroundVerdict {
            RailAirportApronTurnaroundVerdict(rejectedReason: reason, legs: [], text: head + " rejected reason=" + reason)
        }
        let legs = request.legs
        if request.initialDelaySec < 0 || (request.spare?.readySec ?? 0) < 0
            || legs.contains(where: { leg in leg.scheduledOffSec < 0 || leg.scheduledInSec < 0 || leg.extraDelaySec < 0 }) {
            return rejected("negativeTime")
        }
        guard !legs.isEmpty, let type = Registry.aircraftType(request.typeCode),
              legs.allSatisfy({ leg in Registry.airport(leg.from) != nil && Registry.airport(leg.to) != nil }),
              request.spare.map({ spare in Registry.aircraftType(spare.typeCode) != nil && Registry.airport(spare.airport) != nil }) ?? true
        else { return rejected("unknownCode") }
        for index in legs.indices.dropFirst() where legs[index].from != legs[index - 1].to {
            return rejected("brokenChain(" + legs[index].flight + ")")
        }
        for index in legs.indices.dropFirst() where legs[index].scheduledOffSec < legs[index - 1].scheduledInSec {
            return rejected("airframeDoubleBooked(" + legs[index].flight + ")")
        }
        for leg in legs {
            let destination = Registry.airport(leg.to)!
            if leg.scheduledInSec - destination.taxiInSec <= leg.scheduledOffSec {
                return rejected("impossibleBlockTime(" + leg.flight + ")")
            }
        }

        var results: [RailAirportApronLegResult] = []
        var parts: [String] = [head]
        var tail = request.tail
        var body = Self.body(forWingspanMm: type.wingspanMm)
        var swapped = false
        var previousReady = 0
        var ended = false
        for (index, leg) in legs.enumerated() {
            let route = leg.flight + " " + leg.from + "-" + leg.to
            if ended {
                results.append(RailAirportApronLegResult(flight: leg.flight, status: .cancelled, tail: tail, offSec: 0,
                                                         landSec: 0, inSec: 0, readySec: 0, delaySec: 0))
                parts.append(leg.flight + " cancelled")
                continue
            }
            let origin = Registry.airport(leg.from)!, destination = Registry.airport(leg.to)!
            var off = index == 0 ? leg.scheduledOffSec + request.initialDelaySec : max(leg.scheduledOffSec, previousReady)
            var swapNote = ""
            if index > 0, !swapped, let spare = request.spare, spare.airport == leg.from,
               off - leg.scheduledOffSec > Registry.airframeSwapThresholdSec {
                let spareBody = Self.body(forWingspanMm: Registry.aircraftType(spare.typeCode)!.wingspanMm)
                let spareOff = max(leg.scheduledOffSec, spare.readySec + steps(origin, spareBody).boardSec)
                if spareOff < off {
                    off = spareOff
                    tail = spare.tail
                    body = spareBody
                    swapped = true
                    swapNote = " swap->" + spare.tail
                }
            }
            let delay = off - leg.scheduledOffSec
            if !open(origin.curfew, cutoff: { curfew in curfew.departureCutoffSec }, at: off) {
                results.append(RailAirportApronLegResult(flight: leg.flight, status: .curfewCancel, tail: tail, offSec: off,
                                                         landSec: 0, inSec: 0, readySec: 0, delaySec: delay))
                parts.append(route + " curfewCancel off=" + clock(off) + " cutoff=" + clock(origin.curfew!.departureCutoffSec))
                ended = true
                continue
            }
            let airborne = leg.scheduledInSec - destination.taxiInSec - leg.scheduledOffSec
            let land = roundedLanding(off + airborne + leg.extraDelaySec)
            if !open(destination.curfew, cutoff: { curfew in curfew.arrivalCutoffSec }, at: land) {
                results.append(RailAirportApronLegResult(flight: leg.flight, status: .diverted, tail: tail, offSec: off,
                                                         landSec: land, inSec: 0, readySec: 0, delaySec: delay))
                parts.append(route + swapNote + " off=" + clock(off) + " land=" + clock(land) + " divert->"
                             + destination.alternate + " delay=+" + String(delay) + "s")
                ended = true
                continue
            }
            let inBlock = land + destination.taxiInSec
            let ready = inBlock + groundSec(destination, body)
            results.append(RailAirportApronLegResult(flight: leg.flight, status: .flown, tail: tail, offSec: off,
                                                     landSec: land, inSec: inBlock, readySec: ready, delaySec: delay))
            parts.append(route + swapNote + " off=" + clock(off) + " land=" + clock(land) + " in=" + clock(inBlock)
                         + " ready=" + clock(ready) + " delay=+" + String(delay) + "s")
            previousReady = ready
        }
        return RailAirportApronTurnaroundVerdict(rejectedReason: nil, legs: results, text: parts.joined(separator: " | "))
    }

    // MARK: 3. Curfew and the last airport train

    static func lastTrainHold(_ request: RailAirportApronHoldRequest) -> RailAirportApronHoldVerdict {
        let head = request.airport + " " + request.flight + " "
        func verdict(_ outcome: RailAirportApronHoldOutcome, _ text: String, hold: Int = 0, depart: Int = 0, clear: Int = 0,
                     start: Int = 0, length: Int = 0) -> RailAirportApronHoldVerdict {
            RailAirportApronHoldVerdict(outcome: outcome, holdSec: hold, departSec: depart, clearSec: clear,
                                        possessionStartSec: start, possessionSec: length, text: head + text)
        }
        if request.inBlockSec < 0 { return verdict(.rejected, "rejected reason=negativeTime") }
        if request.passengers < 0 { return verdict(.rejected, "rejected reason=negativeCount") }
        guard let link = Registry.railLink(request.link), let airport = Registry.airport(request.airport) else {
            return verdict(.rejected, "rejected reason=unknownLink")
        }
        if link.airport != airport.code { return verdict(.rejected, "rejected reason=linkAirportMismatch") }
        let need = request.inBlockSec + airport.egressSec
        if need <= link.lastDepartureSec {
            return verdict(.onTime, "onTime " + link.id + " need=" + clock(need) + " last=" + clock(link.lastDepartureSec),
                           depart: link.lastDepartureSec, clear: link.lastDepartureSec + link.runSec,
                           start: link.possessionStartSec, length: link.firstTrainOutSec - link.possessionStartSec)
        }
        let hold = need - link.lastDepartureSec
        let released = "released " + link.id + " reason="
        if request.passengers < Registry.minHoldPassengers {
            return verdict(.released, released + "belowThreshold passengers=" + String(request.passengers) + "<"
                           + String(Registry.minHoldPassengers), depart: link.lastDepartureSec)
        }
        if hold > link.maxHoldSec {
            return verdict(.released, released + "exceedsMaxHold need=+" + String(hold) + "s cap=" + String(link.maxHoldSec) + "s",
                           depart: link.lastDepartureSec)
        }
        let depart = link.lastDepartureSec + hold
        let clear = depart + link.runSec
        let start = max(link.possessionStartSec, clear)
        let length = link.firstTrainOutSec - start
        if length < Registry.minimumPossessionSec {
            return verdict(.released, released + "possessionClash need=+" + String(hold) + "s possession=" + String(length)
                           + "s<" + String(Registry.minimumPossessionSec) + "s", depart: link.lastDepartureSec)
        }
        return verdict(.hold, "hold " + link.id + " +" + String(hold) + "s depart=" + clock(depart) + " clear=" + clock(clear)
                       + " possession=" + clock(start) + "-" + clock(link.firstTrainOutSec) + "(" + String(length) + "s)",
                       hold: hold, depart: depart, clear: clear, start: start, length: length)
    }

    // MARK: Standard cases

    static func evaluate(_ input: RailAirportApronCaseInput) -> String {
        switch input {
        case .stand(let request): standLock(request).text
        case .turnaround(let request): turnaround(request).text
        case .hold(let request): lastTrainHold(request).text
        }
    }

    /// The ids of the standard cases whose output differs from the
    /// registry's; empty when every one agrees.
    static func selfCheck() -> [String] {
        Registry.cases.filter { standard in evaluate(standard.input) != standard.expected }.map(\.id)
    }
}
