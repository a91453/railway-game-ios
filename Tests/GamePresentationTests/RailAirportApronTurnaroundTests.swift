import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1568: the adjacent-stand wingspan interlock, the cross-leg
/// airframe turnaround and the last airport train hold
/// (RailAirportApronTurnaroundSpec.swift and
/// RailAirportApronTurnaroundEngine.swift).
final class RailAirportApronTurnaroundTests: XCTestCase {
    private typealias Registry = RailAirportApronRegistry
    private typealias Engine = RailAirportApronTurnaroundEngine

    /// The sixteen outputs as tools/airport-audit/rail_airport_apron_turnaround_audit.py
    /// recomputes them; the audit compares this table with the registry.
    private static let expectedOutputs: [String: String] = [
        "C01": "HKG assigned A388@W1 on=10:00 off=13:00 locks=W2:cap=codeC/29250",
        "C02": "KIX deferred B77W@13 on=18:20 off=20:50 wait=+1200s after=12 locks=12:cap=codeD/40200",
        "C03": "TPE downgrade->A20N@C5 reason=neighborConflict(C4) on=09:00 off=12:00 locks=none",
        "C04": "NGO assigned A20N@21 on=07:00 off=08:00 locks=22:cap=codeE/61200",
        "C05": "B-99101 A333 | AL101 TPE-NGO off=08:40 land=11:35 in=11:40 ready=12:50 delay=+2400s | AL102 NGO-TPE off=12:50 land=16:06 in=16:12 ready=17:22 delay=+1200s | AL103 TPE-HKG off=17:22 land=19:14 in=19:22 ready=20:42 delay=+1320s",
        "C06": "B-99202 A20N | AL201 HKG-TPE off=09:00 land=10:39 in=10:45 ready=11:30 delay=+7200s | AL202 TPE-HKG swap->B-99209 off=09:30 land=11:12 in=11:20 ready=12:10 delay=+0s | AL203 HKG-KIX off=12:30 land=16:13 in=16:20 ready=17:05 delay=+0s",
        "C07": "B-99303 A20N | AL303 FUK-TSA off=20:45 land=23:06 divert->TPE delay=+1800s | AL304 cancelled",
        "C08": "B-99404 B738 | AL401 TPE-FUK off=17:30 land=21:30 in=21:35 ready=22:10 delay=+0s | AL402 FUK-TPE curfewCancel off=22:10 cutoff=22:00",
        "C09": "NGO AL710 hold NGO-MUSKY +480s depart=23:18 clear=23:47 possession=25:00-29:30(16200s)",
        "C10": "KIX AL720 released KIX-HARUKA reason=exceedsMaxHold need=+2760s cap=900s",
        "C11": "KIX AL720 hold KIX-RAPIT +120s depart=23:02 clear=23:40 possession=25:00-29:00(14400s)",
        "C12": "HKG AL730 released HKG-AEL reason=possessionClash need=+600s possession=14280s<14400s",
        "C13": "TPE AL740 hold TPE-AMRT +900s depart=23:50 clear=24:29 possession=24:30-29:00(16200s)",
        "C14": "B-99505 A20N rejected reason=negativeTime",
        "C15": "TPE rejected B77W@C5 reason=nonPositiveLength",
        "C16": "B-99606 B789 rejected reason=airframeDoubleBooked(AL602)",
    ]

    // MARK: Registry

    func testRegistryShape() {
        XCTAssertEqual(Registry.formulaVersion, "rail-airport-apron-turnaround-v1")
        XCTAssertEqual(Registry.constants.count, 14)
        XCTAssertEqual(Registry.aircraftTypes.count, 9)
        XCTAssertEqual(Registry.airports.map(\.code), ["NGO", "KIX", "HKG", "TPE", "TSA", "FUK"])
        XCTAssertEqual(Registry.railLinks.map(\.id), ["NGO-MUSKY", "KIX-HARUKA", "KIX-RAPIT", "HKG-AEL", "TPE-AMRT"])
        let expectedScenarios: [String] = (1...12).map { n in
            n < 10 ? "S0\(n)" : "S\(n)"
        }
        let expectedCases: [String] = (1...16).map { n in
            n < 10 ? "C0\(n)" : "C\(n)"
        }
        let scenarioIds: [String] = Registry.scenarios.map { $0.id }
        let caseIds: [String] = Registry.cases.map { $0.id }
        XCTAssertEqual(scenarioIds, expectedScenarios)
        XCTAssertEqual(caseIds, expectedCases)
        let listed = Registry.scenarios.flatMap(\.caseIds)
        XCTAssertEqual(listed.sorted(), caseIds)
        for standard in Registry.cases {
            let scenario = Registry.scenarios.first { scenario in scenario.caseIds.contains(standard.id) }
            XCTAssertEqual(scenario?.id, standard.scenario, standard.id)
        }
        for airport in Registry.airports {
            XCTAssertEqual(airport.curfew != nil, ["TSA", "FUK"].contains(airport.code), airport.code)
            XCTAssertEqual(airport.source, .gameDefault, airport.code)
            XCTAssertGreaterThanOrEqual(Engine.groundSec(airport, .wide), Engine.groundSec(airport, .narrow), airport.code)
        }
        for link in Registry.railLinks {
            let airport = Registry.airport(link.airport)
            XCTAssertNotNil(airport, link.id)
            XCTAssertNil(airport?.curfew, link.id)
            XCTAssertGreaterThanOrEqual(link.firstTrainOutSec - link.possessionStartSec, Registry.minimumPossessionSec, link.id)
            XCTAssertLessThanOrEqual(link.lastDepartureSec + link.runSec, link.possessionStartSec, link.id)
        }
    }

    func testConstantsTableMatchesStatics() {
        let statics: [String: Int] = [
            "secondsPerMinute": Registry.secondsPerMinute, "secondsPerDay": Registry.secondsPerDay,
            "landingRoundingSec": Registry.landingRoundingSec, "codeCMinWingspanMm": Registry.codeCMinWingspanMm,
            "codeDMinWingspanMm": Registry.codeDMinWingspanMm, "codeEMinWingspanMm": Registry.codeEMinWingspanMm,
            "codeFMinWingspanMm": Registry.codeFMinWingspanMm, "codeFLimitWingspanMm": Registry.codeFLimitWingspanMm,
            "codeCClearanceMm": Registry.codeCClearanceMm, "codeDEFClearanceMm": Registry.codeDEFClearanceMm,
            "standDeferMaxSec": Registry.standDeferMaxSec, "airframeSwapThresholdSec": Registry.airframeSwapThresholdSec,
            "minHoldPassengers": Registry.minHoldPassengers, "minimumPossessionSec": Registry.minimumPossessionSec,
        ]
        XCTAssertEqual(Set(Registry.constants.map(\.name)), Set(statics.keys))
        for constant in Registry.constants {
            XCTAssertEqual(statics[constant.name], constant.value, constant.name)
        }
    }

    func testPendingAssumptionsListEveryGameDefault() {
        let computed = Registry.constants.filter { c in c.source == .gameDefault }.map { c in "constant." + c.name }
            + Registry.airports.filter { a in a.source == .gameDefault }.map { a in "airport." + a.code }
            + Registry.railLinks.filter { l in l.source == .gameDefault }.map { l in "link." + l.id }
        XCTAssertEqual(Registry.pendingAssumptions, computed)
        XCTAssertTrue(Registry.aircraftTypes.allSatisfy { t in t.source == .publishedFigure })
    }

    // MARK: Standard cases

    func testStandardCasesMatchExpected() {
        XCTAssertEqual(Self.expectedOutputs.count, 16)
        for standard in Registry.cases {
            let output = Engine.evaluate(standard.input)
            XCTAssertEqual(output, standard.expected, standard.id)
            XCTAssertEqual(Self.expectedOutputs[standard.id], standard.expected, standard.id)
        }
        XCTAssertEqual(Engine.selfCheck(), [])
    }

    func testCaseTypesMatchTheirWingspans() {
        for standard in Registry.cases {
            guard case .stand(let request) = standard.input else { continue }
            var pairs = [(request.typeCode, request.wingspanMm)]
            if let code = request.fallbackTypeCode, let span = request.fallbackWingspanMm { pairs.append((code, span)) }
            pairs += request.neighbors.compactMap(\.occupant).map { o in (o.typeCode, o.wingspanMm) }
            for (code, span) in pairs where span > 0 {
                XCTAssertEqual(Registry.aircraftType(code)?.wingspanMm, span, standard.id + " " + code)
            }
        }
    }

    func testDeterministicAndCodable() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Registry.cases)
        let decoded = try JSONDecoder().decode([RailAirportApronStandardCase].self, from: data)
        XCTAssertEqual(decoded, Registry.cases)
        XCTAssertEqual(try encoder.encode(decoded), data)
        for standard in Registry.cases {
            XCTAssertEqual(Engine.evaluate(standard.input), Engine.evaluate(standard.input), standard.id)
        }
    }

    // MARK: 1. Stand interlock

    func testCodeLetterBoundaries() {
        XCTAssertNil(Engine.code(forWingspanMm: 23_999))
        XCTAssertEqual(Engine.code(forWingspanMm: 24_000), .codeC)
        XCTAssertEqual(Engine.code(forWingspanMm: 35_999), .codeC)
        XCTAssertEqual(Engine.code(forWingspanMm: 36_000), .codeD)
        XCTAssertEqual(Engine.code(forWingspanMm: 51_999), .codeD)
        XCTAssertEqual(Engine.code(forWingspanMm: 52_000), .codeE)
        XCTAssertEqual(Engine.code(forWingspanMm: 64_999), .codeE)
        XCTAssertEqual(Engine.code(forWingspanMm: 65_000), .codeF)
        XCTAssertEqual(Engine.code(forWingspanMm: 79_999), .codeF)
        XCTAssertNil(Engine.code(forWingspanMm: 80_000))
        for letter in RailAirportApronCode.allCases {
            XCTAssertEqual(Engine.code(forWingspanMm: Engine.envelopeMaxMm(letter)), letter)
            XCTAssertNotEqual(Engine.code(forWingspanMm: Engine.envelopeMaxMm(letter) + 1), letter)
        }
        for type in Registry.aircraftTypes {
            XCTAssertNotNil(Engine.code(forWingspanMm: type.wingspanMm), type.code)
        }
        XCTAssertEqual(Engine.clearanceMm(forWingspanMm: 35_999), 4_500)
        XCTAssertEqual(Engine.clearanceMm(forWingspanMm: 36_000), 7_500)
    }

    /// exactMath: `2 × D < Sa + Sb + 2m` is the same test as
    /// `D < ceil((Sa + Sb) / 2) + m`; it is symmetric and never turns a
    /// wider spacing into a clash.
    func testCentreDistanceIdentity() {
        for a in stride(from: 24_000, to: 80_000, by: 1_351) {
            for b in stride(from: 24_000, to: 80_000, by: 2_777) {
                let need = Engine.requiredCentreDistanceMm(a, b)
                XCTAssertEqual(need, (a + b + 1) / 2 + Engine.pairClearanceMm(a, b))
                XCTAssertFalse(Engine.conflicts(distanceMm: need, a, b))
                XCTAssertTrue(Engine.conflicts(distanceMm: need - 1, a, b))
                for d in stride(from: 30_000, to: 95_000, by: 1_913) {
                    XCTAssertEqual(Engine.conflicts(distanceMm: d, a, b), d < need)
                    XCTAssertEqual(Engine.conflicts(distanceMm: d, a, b), Engine.conflicts(distanceMm: d, b, a))
                }
            }
        }
        // Two A380s side by side: 79.75 m + 7.5 m.
        XCTAssertEqual(Engine.requiredCentreDistanceMm(79_750, 79_750), 87_250)
        // A320neo beside a 737-800: (35,800 + 35,790) / 2 + 4,500.
        XCTAssertEqual(Engine.requiredCentreDistanceMm(35_800, 35_790), 40_295)
    }

    /// A lock's cap is the widest wingspan that still clears; one
    /// millimetre more clashes (or the cap sits at its letter's edge).
    func testLockCapIsTight() {
        for span in stride(from: 24_000, to: 80_000, by: 2_113) {
            for distance in stride(from: 30_000, to: 100_000, by: 1_777) {
                for envelope in RailAirportApronCode.allCases {
                    let lock = Engine.lock(distanceMm: distance, requestMm: span, envelope: envelope)
                    let widest = Engine.envelopeMaxMm(envelope)
                    switch lock {
                    case .clear:
                        XCTAssertFalse(Engine.conflicts(distanceMm: distance, span, widest))
                    case .cap(let cap):
                        XCTAssertLessThan(cap, widest)
                        XCTAssertGreaterThanOrEqual(cap, Registry.codeCMinWingspanMm)
                        XCTAssertFalse(Engine.conflicts(distanceMm: distance, span, cap), "\(span) \(distance) \(cap)")
                        if cap != Registry.codeDMinWingspanMm - 1 {
                            XCTAssertTrue(Engine.conflicts(distanceMm: distance, span, cap + 1), "\(span) \(distance) \(cap)")
                        }
                    case .blocked:
                        XCTAssertTrue(Engine.conflicts(distanceMm: distance, span, Registry.codeCMinWingspanMm))
                    }
                }
            }
        }
    }

    /// An occupant that does not clash during the window always fits under
    /// the cap its stand gets.
    func testLocksNeverEvictANonClashingOccupant() {
        for standard in Registry.cases {
            guard case .stand(let request) = standard.input else { continue }
            let verdict = Engine.standLock(request)
            guard verdict.outcome != .rejected else { continue }
            for neighbor in request.neighbors {
                guard let occupant = neighbor.occupant, occupant.inSec < verdict.offSec, verdict.onSec < occupant.outSec else { continue }
                XCTAssertFalse(Engine.conflicts(distanceMm: neighbor.centreDistanceMm, verdict.wingspanMm, occupant.wingspanMm))
                if let lock = verdict.locks.first(where: { item in item.stand == neighbor.stand }), case .cap(let cap) = lock.lock {
                    XCTAssertLessThanOrEqual(occupant.wingspanMm, cap, standard.id)
                }
            }
        }
    }

    private func standRequest(_ standard: String) -> RailAirportApronStandRequest {
        guard let found = Registry.cases.first(where: { c in c.id == standard }), case .stand(let request) = found.input else {
            preconditionFailure(standard)
        }
        return request
    }

    private func replacing(_ request: RailAirportApronStandRequest, typeCode: String? = nil, wingspanMm: Int? = nil,
                           onSec: Int? = nil, offSec: Int? = nil, envelope: RailAirportApronCode? = nil,
                           fallback: (String, Int)?? = nil,
                           neighbors: [RailAirportApronNeighbor]? = nil) -> RailAirportApronStandRequest {
        let chosenFallback: (String, Int)? = fallback ?? request.fallbackTypeCode.flatMap { code in
            request.fallbackWingspanMm.map { span in (code, span) }
        }
        return RailAirportApronStandRequest(
            airport: request.airport, stand: request.stand, envelope: envelope ?? request.envelope,
            typeCode: typeCode ?? request.typeCode, wingspanMm: wingspanMm ?? request.wingspanMm,
            onSec: onSec ?? request.onSec, offSec: offSec ?? request.offSec,
            fallbackTypeCode: chosenFallback?.0, fallbackWingspanMm: chosenFallback?.1,
            neighbors: neighbors ?? request.neighbors)
    }

    func testDeferralLimitAndFallback() {
        let base = standRequest("C02")
        // The neighbour leaves 1,800 s after the request: still a deferral.
        var neighbors = base.neighbors
        let occupant = neighbors[0].occupant!
        neighbors[0] = RailAirportApronNeighbor(
            stand: "12", centreDistanceMm: 60_000, envelope: .codeE,
            occupant: RailAirportApronOccupant(typeCode: occupant.typeCode, wingspanMm: occupant.wingspanMm,
                                               inSec: occupant.inSec, outSec: base.onSec + Registry.standDeferMaxSec))
        let edge = Engine.standLock(replacing(base, neighbors: neighbors))
        XCTAssertEqual(edge.outcome, .deferred)
        XCTAssertEqual(edge.waitSec, Registry.standDeferMaxSec)
        // One second longer: refused, and with a narrow fallback it is downgraded.
        neighbors[0] = RailAirportApronNeighbor(
            stand: "12", centreDistanceMm: 60_000, envelope: .codeE,
            occupant: RailAirportApronOccupant(typeCode: occupant.typeCode, wingspanMm: occupant.wingspanMm,
                                               inSec: occupant.inSec, outSec: base.onSec + Registry.standDeferMaxSec + 1))
        let late = Engine.standLock(replacing(base, neighbors: neighbors))
        XCTAssertEqual(late.text, "KIX rejected B77W@13 reason=neighborConflict(12)")
        let downgraded = Engine.standLock(replacing(base, fallback: .some(("A20N", 35_800)), neighbors: neighbors))
        XCTAssertEqual(downgraded.outcome, .downgrade)
        XCTAssertEqual(downgraded.typeCode, "A20N")
        XCTAssertEqual(downgraded.onSec, base.onSec)
    }

    func testStandRejections() {
        let base = standRequest("C01")
        XCTAssertEqual(Engine.standLock(replacing(base, onSec: -1)).text, "HKG rejected A388@W1 reason=negativeTime")
        XCTAssertEqual(Engine.standLock(replacing(base, wingspanMm: 0)).text, "HKG rejected A388@W1 reason=nonPositiveLength")
        XCTAssertEqual(Engine.standLock(replacing(base, offSec: base.onSec)).text, "HKG rejected A388@W1 reason=emptyWindow")
        XCTAssertEqual(Engine.standLock(replacing(base, wingspanMm: 80_000)).text, "HKG rejected A388@W1 reason=outsideCodeCtoF")
        XCTAssertEqual(Engine.standLock(replacing(base, envelope: .codeE)).text, "HKG rejected A388@W1 reason=standEnvelope")
        let fallback = Engine.standLock(replacing(base, envelope: .codeE, fallback: .some(("A359", 64_750))))
        XCTAssertEqual(fallback.outcome, .downgrade)
        XCTAssertEqual(fallback.reason, "standEnvelope")
        var negativeDistance = base.neighbors
        negativeDistance[0] = RailAirportApronNeighbor(stand: "W2", centreDistanceMm: -62_000, envelope: .codeE, occupant: nil)
        XCTAssertEqual(Engine.standLock(replacing(base, neighbors: negativeDistance)).reason, "nonPositiveLength")
    }

    // MARK: 2. Cross-leg turnaround

    private func turnaroundRequest(_ standard: String) -> RailAirportApronTurnaroundRequest {
        guard let found = Registry.cases.first(where: { c in c.id == standard }), case .turnaround(let request) = found.input else {
            preconditionFailure(standard)
        }
        return request
    }

    private func with(_ request: RailAirportApronTurnaroundRequest, initialDelaySec: Int? = nil, legs: [RailAirportApronLeg]? = nil,
                      spare: RailAirportApronSpare?? = nil, typeCode: String? = nil) -> RailAirportApronTurnaroundRequest {
        RailAirportApronTurnaroundRequest(
            tail: request.tail, typeCode: typeCode ?? request.typeCode, initialDelaySec: initialDelaySec ?? request.initialDelaySec,
            legs: legs ?? request.legs, spare: spare ?? request.spare)
    }

    /// The time chain of every flown leg: push-back ≤ landing ≤ in-block ≤
    /// turnReadySec ≤ the next push-back, never before the schedule, and the
    /// ground time is exactly the airport's steps.
    func testMonotoneTimeChain() {
        for id in ["C05", "C06", "C07", "C08"] {
            let request = turnaroundRequest(id)
            for extra in stride(from: 0, through: 9_000, by: 450) {
                let verdict = Engine.turnaround(with(request, initialDelaySec: request.initialDelaySec + extra))
                XCTAssertNil(verdict.rejectedReason, id)
                var previous: (tail: String, ready: Int)?
                for (index, leg) in verdict.legs.enumerated() where leg.status == .flown {
                    let scheduled = request.legs[index]
                    XCTAssertGreaterThanOrEqual(leg.offSec, scheduled.scheduledOffSec, id)
                    if let previous, previous.tail == leg.tail {
                        XCTAssertGreaterThanOrEqual(leg.offSec, previous.ready, id)
                    }
                    XCTAssertLessThan(leg.offSec, leg.landSec, id)
                    XCTAssertEqual(leg.landSec % Registry.landingRoundingSec, 0, id)
                    XCTAssertLessThanOrEqual(leg.landSec, leg.inSec, id)
                    XCTAssertLessThanOrEqual(leg.inSec, leg.readySec, id)
                    XCTAssertEqual(leg.delaySec, leg.offSec - scheduled.scheduledOffSec, id)
                    let airport = Registry.airport(scheduled.to)!
                    XCTAssertEqual(leg.inSec - leg.landSec, airport.taxiInSec, id)
                    previous = (leg.tail, leg.readySec)
                }
            }
        }
    }

    /// More delay at the start never makes a later leg leave earlier (no
    /// spare in play), and slack in the schedule absorbs part of it.
    func testDelayPropagatesMonotonically() {
        let request = turnaroundRequest("C05")
        var previous: [Int] = []
        for delay in stride(from: 0, through: 10_800, by: 60) {
            let offs = Engine.turnaround(with(request, initialDelaySec: delay)).legs.map(\.offSec)
            if !previous.isEmpty {
                for (now, before) in zip(offs, previous) { XCTAssertGreaterThanOrEqual(now, before) }
            }
            previous = offs
        }
        let onTime = Engine.turnaround(with(request, initialDelaySec: 0)).legs
        // The 90 s headwind of AL102 crosses a minute and eats the last
        // 120 s of slack before AL103.
        XCTAssertEqual(onTime.map(\.delaySec), [0, 0, 120])
        let late = Engine.turnaround(request).legs
        XCTAssertEqual(late.map(\.delaySec), [2_400, 1_200, 1_320])
    }

    func testSpareSwapOnlyWhenItHelps() {
        let request = turnaroundRequest("C06")
        let without = Engine.turnaround(with(request, spare: .some(nil)))
        XCTAssertEqual(without.legs[1].delaySec, 7_200)
        XCTAssertEqual(without.legs[1].tail, "B-99202")
        let swapped = Engine.turnaround(request)
        XCTAssertEqual(swapped.legs[1].tail, "B-99209")
        XCTAssertEqual(swapped.legs[2].tail, "B-99209")
        // A spare that is ready later than the delayed airframe is not used.
        let lateSpare = RailAirportApronSpare(tail: "B-99209", typeCode: "A20N", airport: "TPE", readySec: 41_400)
        XCTAssertEqual(Engine.turnaround(with(request, spare: .some(lateSpare))).legs[1].tail, "B-99202")
        // Under the threshold no swap is proposed.
        let small = Engine.turnaround(with(request, initialDelaySec: Registry.airframeSwapThresholdSec - 3_600))
        XCTAssertTrue(small.legs.allSatisfy { leg in leg.tail == "B-99202" })
    }

    func testCurfewGatesAtTheirEdges() {
        // TSA: a landing at 23:00 exactly is allowed, one minute later diverts.
        let tsa = turnaroundRequest("C07")
        let onEdge = Engine.turnaround(with(tsa, initialDelaySec: 1_440))
        XCTAssertEqual(onEdge.legs[0].landSec, 82_800)
        XCTAssertEqual(onEdge.legs[0].status, .flown)
        let over = Engine.turnaround(with(tsa, initialDelaySec: 1_500))
        XCTAssertEqual(over.legs[0].status, .diverted)
        XCTAssertEqual(over.legs[1].status, .cancelled)
        // FUK: push-back at 22:00 exactly leaves, later is cancelled.
        let fuk = turnaroundRequest("C08")
        var legs = fuk.legs
        legs[0] = RailAirportApronLeg(flight: "AL401", from: "TPE", to: "FUK", scheduledOffSec: 63_000, scheduledInSec: 72_300,
                                      extraDelaySec: 4_800)
        let edge = Engine.turnaround(with(fuk, legs: legs))
        XCTAssertEqual(edge.legs[1].offSec, 79_200)
        XCTAssertEqual(edge.legs[1].status, .flown)
        XCTAssertEqual(Engine.turnaround(fuk).legs[1].status, .curfewCancel)
    }

    func testTurnaroundRejections() {
        let request = turnaroundRequest("C05")
        var broken = request.legs
        broken[1] = RailAirportApronLeg(flight: "AL102", from: "KIX", to: "TPE", scheduledOffSec: 45_000, scheduledInSec: 57_000,
                                        extraDelaySec: 0)
        XCTAssertEqual(Engine.turnaround(with(request, legs: broken)).rejectedReason, "brokenChain(AL102)")
        XCTAssertEqual(Engine.turnaround(with(request, typeCode: "X999")).rejectedReason, "unknownCode")
        XCTAssertEqual(Engine.turnaround(with(request, legs: [])).rejectedReason, "unknownCode")
        var impossible = request.legs
        impossible[0] = RailAirportApronLeg(flight: "AL101", from: "TPE", to: "NGO", scheduledOffSec: 28_800, scheduledInSec: 29_100,
                                            extraDelaySec: 0)
        XCTAssertEqual(Engine.turnaround(with(request, legs: impossible)).rejectedReason, "impossibleBlockTime(AL101)")
        var negative = request.legs
        negative[2] = RailAirportApronLeg(flight: "AL103", from: "TPE", to: "HKG", scheduledOffSec: 61_200, scheduledInSec: 68_400,
                                          extraDelaySec: -60)
        XCTAssertEqual(Engine.turnaround(with(request, legs: negative)).rejectedReason, "negativeTime")
        // Two legs of one airframe at the same moment.
        var same = request.legs
        same[1] = RailAirportApronLeg(flight: "AL102", from: "NGO", to: "TPE", scheduledOffSec: 28_800, scheduledInSec: 40_000,
                                      extraDelaySec: 0)
        XCTAssertEqual(Engine.turnaround(with(request, legs: same)).rejectedReason, "airframeDoubleBooked(AL102)")
    }

    // MARK: 3. Last airport train

    func testHoldBoundaries() {
        let rapit = RailAirportApronHoldRequest(airport: "KIX", link: "KIX-RAPIT", flight: "T1", inBlockSec: 80_700, passengers: 50)
        XCTAssertEqual(Engine.lastTrainHold(rapit).outcome, .onTime)
        let few = RailAirportApronHoldRequest(airport: "KIX", link: "KIX-RAPIT", flight: "T1", inBlockSec: 80_760,
                                              passengers: Registry.minHoldPassengers - 1)
        XCTAssertEqual(Engine.lastTrainHold(few).text, "KIX T1 released KIX-RAPIT reason=belowThreshold passengers=19<20")
        let atCap = RailAirportApronHoldRequest(airport: "TPE", link: "TPE-AMRT", flight: "T2", inBlockSec: 84_000, passengers: 20)
        XCTAssertEqual(Engine.lastTrainHold(atCap).holdSec, 900)
        let overCap = RailAirportApronHoldRequest(airport: "TPE", link: "TPE-AMRT", flight: "T2", inBlockSec: 84_001, passengers: 20)
        XCTAssertEqual(Engine.lastTrainHold(overCap).outcome, .released)
        // AEL: a 480 s hold clears exactly at the possession start; 481 s clashes.
        let ael = RailAirportApronHoldRequest(airport: "HKG", link: "HKG-AEL", flight: "T3", inBlockSec: 87_960, passengers: 30)
        XCTAssertEqual(Engine.lastTrainHold(ael).possessionSec, Registry.minimumPossessionSec)
        let aelLate = RailAirportApronHoldRequest(airport: "HKG", link: "HKG-AEL", flight: "T3", inBlockSec: 87_961, passengers: 30)
        XCTAssertEqual(Engine.lastTrainHold(aelLate).outcome, .released)
    }

    /// Sweeping every in-block second of the night: a hold never passes its
    /// cap, never shortens the possession below the minimum, never moves
    /// the first train, and once refused for lateness stays refused.
    func testHoldNeverLocksTheNight() {
        for link in Registry.railLinks {
            var refusedForLateness = false
            for inBlock in stride(from: link.lastDepartureSec - 3_600, through: link.lastDepartureSec + 1_800, by: 30) {
                let verdict = Engine.lastTrainHold(RailAirportApronHoldRequest(
                    airport: link.airport, link: link.id, flight: "SW", inBlockSec: inBlock, passengers: 100))
                switch verdict.outcome {
                case .hold:
                    XCTAssertFalse(refusedForLateness, link.id)
                    XCTAssertGreaterThan(verdict.holdSec, 0)
                    XCTAssertLessThanOrEqual(verdict.holdSec, link.maxHoldSec, link.id)
                    XCTAssertGreaterThanOrEqual(verdict.possessionSec, Registry.minimumPossessionSec, link.id)
                    XCTAssertEqual(verdict.possessionStartSec + verdict.possessionSec, link.firstTrainOutSec, link.id)
                    XCTAssertLessThanOrEqual(verdict.clearSec, verdict.possessionStartSec, link.id)
                case .released:
                    refusedForLateness = true
                case .onTime:
                    XCTAssertFalse(refusedForLateness, link.id)
                case .rejected:
                    XCTFail(link.id)
                }
            }
            XCTAssertTrue(refusedForLateness, link.id)
        }
    }

    func testHoldRejections() {
        XCTAssertEqual(Engine.lastTrainHold(RailAirportApronHoldRequest(
            airport: "NGO", link: "NGO-MUSKY", flight: "R1", inBlockSec: -1, passengers: 10)).text, "NGO R1 rejected reason=negativeTime")
        XCTAssertEqual(Engine.lastTrainHold(RailAirportApronHoldRequest(
            airport: "NGO", link: "NGO-MUSKY", flight: "R1", inBlockSec: 80_000, passengers: -1)).text, "NGO R1 rejected reason=negativeCount")
        XCTAssertEqual(Engine.lastTrainHold(RailAirportApronHoldRequest(
            airport: "NGO", link: "NGO-XXX", flight: "R1", inBlockSec: 80_000, passengers: 10)).text, "NGO R1 rejected reason=unknownLink")
        XCTAssertEqual(Engine.lastTrainHold(RailAirportApronHoldRequest(
            airport: "KIX", link: "NGO-MUSKY", flight: "R1", inBlockSec: 80_000, passengers: 10)).text,
            "KIX R1 rejected reason=linkAirportMismatch")
    }

    func testClockFormat() {
        XCTAssertEqual(Engine.clock(0), "00:00")
        XCTAssertEqual(Engine.clock(61), "00:01:01")
        XCTAssertEqual(Engine.clock(86_400 + 1_800), "24:30")
        XCTAssertEqual(Engine.clock(106_200), "29:30")
        XCTAssertEqual(Engine.roundedLanding(57_930), 57_960)
        XCTAssertEqual(Engine.roundedLanding(57_960), 57_960)
    }

    // MARK: The Python audit

    /// Runs the audit's `--check` where a Python 3 can be started (macOS
    /// and Linux); skipped on iOS and where the repository's tools are not
    /// beside the tests.
    func testPythonAuditCheckAgrees() throws {
        #if os(macOS) || os(Linux)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tool = root.appendingPathComponent("tools/airport-audit/rail_airport_apron_turnaround_audit.py")
        guard FileManager.default.fileExists(atPath: tool.path) else {
            throw XCTSkip("the audit is not beside the tests")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-I", tool.path, "--check"]
        process.currentDirectoryURL = root
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            throw XCTSkip("python3 cannot be started")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        if process.terminationStatus == 127 {
            throw XCTSkip("python3 is not installed")
        }
        XCTAssertEqual(process.terminationStatus, 0, output)
        XCTAssertTrue(output.contains("decision 1568: 16 cases"), output)
        #else
        throw XCTSkip("no Python on this platform")
        #endif
    }
}
