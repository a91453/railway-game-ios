import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1564 (TW-RAIL-DISASTER-BUS-BRIDGE-SPEC): the registry of
/// ``TaiwanRailDisasterBusBridgeSpec``, the coach fleet, the queue and its
/// guidance, the turnback shuttles and their corridor guard, and the
/// settlement of ``TaiwanRailDisasterBusBridgeEngine``, at every boundary,
/// and the sixteen pinned lines against the decision's own copy, which the
/// Python audit (`tools/taiwan-rail/taiwan_rail_disaster_bus_bridge_audit.py`)
/// recomputes and compares to the same lines.
final class TaiwanRailDisasterBusBridgeTests: XCTestCase {
    private typealias Engine = TaiwanRailDisasterBusBridgeEngine
    private typealias Spec = TaiwanRailDisasterBusBridgeSpec
    private typealias C = TaiwanRailDisasterBusBridgeConstants
    private typealias Failure = TaiwanRailDisasterBusBridgeError

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Helpers

    private func bridge(
        roadOpen: Bool = true, outbound: Int = 3_000, load: Int = C.defaultTurnLoadSec, back: Int = 2_700, unload: Int = C.defaultTurnUnloadSec,
        headway: Int = 900, available: Int = 10, seats: Int = C.defaultBusCapacityPax, standing: Int = 0,
        stranded: Int = 100, arrival: Int = 90, alternate: DisasterBusBridgeAlternateTrunk = .noAlternate, spare: Int = 0
    ) -> DisasterBusBridgeRequest {
        DisasterBusBridgeRequest(
            corridorID: "test-corridor", railOperator: .tra, roadOpen: roadOpen, outboundSec: outbound, turnLoadSec: load, returnSec: back,
            turnUnloadSec: unload, targetHeadwaySec: headway, availableBuses: available, busCapacityPax: seats, standingPax: standing,
            strandedPax: stranded, arrivalRatePerHour: arrival, alternate: alternate, alternateSparePaxPerHour: spare
        )
    }

    private func side(_ station: String, at chainage: Int, tracks: Int = 2, run: Int = 2_400, turnaround: Int = 600) -> DisasterBusBridgeTurnbackSide {
        DisasterBusBridgeTurnbackSide(station: station, chainageMeters: chainage, turnbackTracks: tracks, runSec: run, turnaroundSec: turnaround)
    }

    private func turnback(
        from: Int = 10_000, to: Int = 20_000, north: DisasterBusBridgeTurnbackSide? = nil, south: DisasterBusBridgeTurnbackSide?? = nil,
        pairs: Int = 2, trainsets: Int = 12
    ) -> DisasterBusBridgeTurnbackRequest {
        DisasterBusBridgeTurnbackRequest(
            corridorID: "test-corridor", blockedFromMeters: from, blockedToMeters: to, north: north ?? side("北站", at: from),
            south: south ?? side("南站", at: to, run: 4_800), scheduledPairsPerHour: pairs, availableTrainsets: trainsets
        )
    }

    private func settlement(
        operators: [DisasterBusBridgeOperatorShare] = [DisasterBusBridgeOperatorShare(operatorID: "bus-a", buses: 8), DisasterBusBridgeOperatorShare(operatorID: "bus-b", buses: 6)],
        trips: Int = 170, tripMeters: Int = 52_000, service: Int = 36_000, emergency: Bool = true, extraFare: Int = 0
    ) -> DisasterBusBridgeSettlementRequest {
        DisasterBusBridgeSettlementRequest(
            corridorID: "test-corridor", operators: operators, tripsOperated: trips, tripMeters: tripMeters, serviceSecPerBus: service,
            emergencyCallout: emergency, requestedPassengerExtraFareNtd: extraFare
        )
    }

    private func assertThrows<T>(_ expected: Failure, _ body: () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }

    // MARK: - Registry

    func testRegistryIsComplete() throws {
        XCTAssertEqual(Spec.decision, 1564)
        XCTAssertEqual(Spec.specID, "TW-RAIL-DISASTER-BUS-BRIDGE-SPEC")
        XCTAssertEqual(Spec.standardScenarios.count, 12)
        XCTAssertEqual(Spec.standardAuditCases.count, 16)
        XCTAssertEqual(Spec.standardScenarios.map(\.id), (1...12).map { index in String(format: "S%02d", index) })
        XCTAssertEqual(Spec.standardAuditCases.map(\.id), (1...16).map { index in String(format: "C%02d", index) })
        XCTAssertEqual(Spec.standardScenarios.flatMap(\.caseIDs).sorted(), Spec.standardAuditCases.map(\.id))
        for auditCase in Spec.standardAuditCases {
            let scenario = try XCTUnwrap(Spec.standardScenarios.first { row in row.id == auditCase.scenarioID })
            XCTAssertTrue(scenario.caseIDs.contains(auditCase.id), auditCase.id)
            XCTAssertTrue(auditCase.expected.hasPrefix(auditCase.id + " "), auditCase.id)
        }
        for railOperator in DisasterBusBridgeRailOperator.allCases {
            XCTAssertGreaterThanOrEqual(Spec.standardScenarios.filter { row in row.railOperator == railOperator }.count, 2, railOperator.rawValue)
        }

        // The cases pin every guidance, a diverging queue, a shortfall, a
        // one-sided turnback and the four rejections.
        let lines = Spec.standardAuditCases.map(\.expected)
        for guidance in DisasterBusBridgeGuidance.allCases {
            XCTAssertTrue(lines.contains { line in line.contains(" guidance=" + guidance.rawValue + " ") }, guidance.rawValue)
        }
        XCTAssertTrue(lines.contains { line in line.contains("drain=diverging") })
        XCTAssertTrue(lines.contains { line in line.contains(" shortfall=") && !line.contains(" shortfall=0 ") })
        XCTAssertTrue(lines.contains { line in line.contains(" south=none ") })
        for rejection in ["standingNotAllowed", "outOfRange field=strandedPax", "turnbackInsideBlockedCorridor", "passengerExtraFareForbidden"] {
            XCTAssertTrue(lines.contains { line in line.contains("rejected=" + rejection) }, rejection)
        }
        XCTAssertEqual(Set(Spec.alternateRules.map(\.alternate)), Set(DisasterBusBridgeAlternateTrunk.allCases.filter { trunk in trunk != .noAlternate }))
        XCTAssertEqual(Spec.guidanceOrder, DisasterBusBridgeGuidance.allCases)
        XCTAssertEqual(Spec.formulas.count, 13)
        XCTAssertTrue(Spec.formulas.allSatisfy { formula in formula.status == .exactMath })
    }

    func testConstantsTableMatchesTheConstants() {
        let table = Dictionary(uniqueKeysWithValues: Spec.constants.map { row in (row.name, row) })
        let expected: [(String, Int, DisasterBusBridgeValueStatus)] = [
            ("defaultBusCapacityPax", C.defaultBusCapacityPax, .gameDefault),
            ("standingPaxAllowed", C.standingPaxAllowed, .gameDefault),
            ("maxBusSeatsPax", C.maxBusSeatsPax, .gameDefault),
            ("defaultTurnLoadSec", C.defaultTurnLoadSec, .gameDefault),
            ("defaultTurnUnloadSec", C.defaultTurnUnloadSec, .gameDefault),
            ("bridgeOnlyMaxDrainMin", C.bridgeOnlyMaxDrainMin, .gameDefault),
            ("suspendTicketingCutPermille", C.suspendTicketingCutPermille, .gameDefault),
            ("baseDispatchFeeNtd", C.baseDispatchFeeNtd, .gameDefault),
            ("perKmFeeNtd", C.perKmFeeNtd, .gameDefault),
            ("driverShiftSec", C.driverShiftSec, .gameDefault),
            ("overtimeNtdPerHour", C.overtimeNtdPerHour, .gameDefault),
            ("emergencyCalloutPermille", C.emergencyCalloutPermille, .gameDefault),
            ("secondsPerHour", C.secondsPerHour, .exactMath),
            ("secondsPerMinute", C.secondsPerMinute, .exactMath),
            ("metersPerKilometer", C.metersPerKilometer, .exactMath),
            ("permilleDenominator", C.permilleDenominator, .exactMath),
            ("disasterRefundFeeNtd", C.disasterRefundFeeNtd, .exactMath),
            ("disasterReputationPenalty", C.disasterReputationPenalty, .exactMath),
            ("passengerExtraFareNtd", C.passengerExtraFareNtd, .exactMath),
            ("maximumInputValue", C.maximumInputValue, .exactMath),
            ("maximumBuses", C.maximumBuses, .exactMath),
        ]
        XCTAssertEqual(table.count, expected.count)
        for (name, value, status) in expected {
            XCTAssertEqual(table[name]?.value, value, name)
            XCTAssertEqual(table[name]?.status, status, name)
        }
        XCTAssertEqual(C.defaultBusCapacityPax, 42)
        XCTAssertEqual(C.standingPaxAllowed, 0)
        XCTAssertEqual(C.disasterRefundFeeNtd, 0)
        XCTAssertEqual(C.disasterReputationPenalty, 0)
        XCTAssertEqual(C.passengerExtraFareNtd, 0)
    }

    func testPendingAssumptionsListEveryGameDefault() {
        let pending = Spec.pendingAssumptions
        XCTAssertEqual(pending.count, 17)
        XCTAssertEqual(pending.filter { item in item.name.hasPrefix("constant.") }.count, 12)
        XCTAssertEqual(pending.filter { item in item.name.hasPrefix("alternate.") }.count, 4)
        XCTAssertTrue(pending.contains(DisasterBusBridgePendingAssumption(name: "constant.defaultBusCapacityPax", value: "42 passengers")))
        XCTAssertTrue(pending.contains(DisasterBusBridgePendingAssumption(name: "alternate.traWestTrunk", value: "300 passengers/hour")))
        XCTAssertEqual(pending.last, DisasterBusBridgePendingAssumption(name: "guidanceOrder", value: "busBridgeOnly>rerouteViaOtherTrunk>suspendOriginTicketing>emergencyEvacWithRefund"))
        XCTAssertFalse(pending.contains { item in item.name == "constant.passengerExtraFareNtd" })
    }

    // MARK: - The sixteen cases

    func testStandardCasesPrintTheirPinnedLines() {
        XCTAssertEqual(Engine.auditStandardCases(), [])
    }

    func testDecisionTextBlockMatchesTheEngine() throws {
        let text = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1564.md"), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("### 1564. 臺鐵／高鐵災害中斷公路接駁、越站轉乘誘導與單區間封閉時刻表重排契約（TW-RAIL-DISASTER-BUS-BRIDGE-SPEC）\n"))
        XCTAssertTrue(text.contains("舊版功能與既有契約邊界"))
        let start = try XCTUnwrap(text.range(of: "```text\nC01 "))
        let body = text[text.index(start.lowerBound, offsetBy: 8)...]
        let end = try XCTUnwrap(body.range(of: "```"))
        let lines = body[..<end.lowerBound].split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, Spec.standardAuditCases.map(Engine.format))
    }

    /// The Python audit keeps its own copy of the constants and the
    /// alternate thresholds; both copies must agree with Swift's.
    func testAuditToolKeepsTheSameConstants() throws {
        let tool = try String(contentsOf: Self.root.appendingPathComponent("tools/taiwan-rail/taiwan_rail_disaster_bus_bridge_audit.py"), encoding: .utf8)
        for row in Spec.constants {
            let copy = "\"" + row.name + "\": (" + String(row.value) + ", \"" + row.unit + "\", \"" + row.status.rawValue + "\"),"
            XCTAssertTrue(tool.contains(copy), copy)
        }
        for rule in Spec.alternateRules {
            XCTAssertTrue(tool.contains("\"" + rule.alternate.rawValue + "\": " + String(rule.minSparePaxPerHour)), rule.alternate.rawValue)
        }
        XCTAssertTrue(tool.contains("GUIDANCE_ORDER = [" + Spec.guidanceOrder.map { item in "\"" + item.rawValue + "\"" }.joined(separator: ", ") + "]"))
    }

    /// Runs the Python audit's `--check` where a Python 3 interpreter is installed.
    func testPythonAuditCheckPasses() throws {
        #if os(macOS) || os(Linux)
        let interpreter = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"].first { path in FileManager.default.isExecutableFile(atPath: path) }
        guard let python = interpreter else { throw XCTSkip("no python3") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", "-B", Self.root.appendingPathComponent("tools/taiwan-rail/taiwan_rail_disaster_bus_bridge_audit.py").path, "--check"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, text)
        XCTAssertTrue(text.hasPrefix("check: OK"), text)
        #else
        throw XCTSkip("no subprocess on this platform")
        #endif
    }

    // MARK: - 1. The coach fleet

    func testCycleAndRequiredBusesRoundUp() throws {
        // 3000 + 600 + 2700 + 300 = 6600 s; 6600 / 900 = 7.33 -> 8 coaches.
        let plan = try Engine.fleet(bridge())
        XCTAssertEqual(plan.cycleSec, 6_600)
        XCTAssertEqual(plan.requiredBuses, 8)
        XCTAssertEqual(plan.dispatchedBuses, 8)
        XCTAssertEqual(plan.shortfallBuses, 0)
        XCTAssertEqual(plan.headwaySec, 900)
        XCTAssertEqual(plan.tripsPerHour, 4)
        XCTAssertEqual(plan.hourlyCapacityPax, 168)

        // An exact multiple needs no extra coach: 2700 + 600 + 3600 + 300 = 7200 = 4 * 1800.
        XCTAssertEqual(try Engine.fleet(bridge(outbound: 2_700, back: 3_600, headway: 1_800)).requiredBuses, 4)
        XCTAssertEqual(try Engine.fleet(bridge(outbound: 2_701, back: 3_600, headway: 1_800)).requiredBuses, 5)
        XCTAssertEqual(Engine.ceilDiv(0, 7), 0)
        XCTAssertEqual(Engine.ceilDiv(14, 7), 2)
        XCTAssertEqual(Engine.ceilDiv(15, 7), 3)
    }

    func testFleetShortfallStretchesTheHeadway() throws {
        // 4500 s cycle, 600 s target: 8 coaches needed, 5 sent, 900 s headway.
        let plan = try Engine.fleet(bridge(outbound: 1_800, back: 1_800, headway: 600, available: 5))
        XCTAssertEqual(plan.requiredBuses, 8)
        XCTAssertEqual(plan.dispatchedBuses, 5)
        XCTAssertEqual(plan.shortfallBuses, 3)
        XCTAssertEqual(plan.headwaySec, 900)
        XCTAssertEqual(plan.hourlyCapacityPax, 4 * 42)
        // 12000 / 18 = 666.7 rounds up to 667 s; 3600 / 667 = 5.4 rounds down to 5.
        let stretched = try Engine.fleet(bridge(outbound: 5_700, back: 5_400, headway: 600, available: 18))
        XCTAssertEqual(stretched.headwaySec, 667)
        XCTAssertEqual(stretched.tripsPerHour, 5)
        // More coaches than needed never shorten the target headway.
        let surplus = try Engine.fleet(bridge(available: 50))
        XCTAssertEqual(surplus.dispatchedBuses, 8)
        XCTAssertEqual(surplus.headwaySec, 900)
    }

    func testNoFleetOrClosedRoadCarriesNobody() throws {
        for request in [bridge(available: 0), bridge(roadOpen: false)] {
            let plan = try Engine.fleet(request)
            XCTAssertEqual(plan.dispatchedBuses, 0)
            XCTAssertEqual(plan.shortfallBuses, plan.requiredBuses)
            XCTAssertNil(plan.headwaySec)
            XCTAssertEqual(plan.hourlyCapacityPax, 0)
        }
    }

    func testStandingIsRefusedAndSeatsAreCapped() {
        assertThrows(.standingNotAllowed) { try Engine.fleet(bridge(standing: 1)) }
        assertThrows(.outOfRange(field: "standingPax")) { try Engine.fleet(bridge(standing: -1)) }
        assertThrows(.outOfRange(field: "busCapacityPax")) { try Engine.fleet(bridge(seats: C.maxBusSeatsPax + 1)) }
        assertThrows(.outOfRange(field: "busCapacityPax")) { try Engine.fleet(bridge(seats: 0)) }
        XCTAssertNoThrow(try Engine.fleet(bridge(seats: C.maxBusSeatsPax)))
    }

    // MARK: - 2. The queue and the guidance

    func testDrainMinutesBoundaries() {
        XCTAssertEqual(Engine.drainMinutes(strandedPax: 100, netDrainPerHour: 78), 77)
        XCTAssertEqual(Engine.drainMinutes(strandedPax: 60, netDrainPerHour: 60), 60)
        XCTAssertEqual(Engine.drainMinutes(strandedPax: 0, netDrainPerHour: 10), 0)
        XCTAssertEqual(Engine.drainMinutes(strandedPax: 0, netDrainPerHour: 0), 0)
        XCTAssertNil(Engine.drainMinutes(strandedPax: 1, netDrainPerHour: 0))
        XCTAssertNil(Engine.drainMinutes(strandedPax: 0, netDrainPerHour: -1))
        XCTAssertNil(Engine.drainMinutes(strandedPax: 500, netDrainPerHour: -270))
    }

    func testGuidanceLadder() throws {
        // Drains in 90 minutes exactly: the bridge alone. 168 - 48 = 120 an hour; 180 * 60 / 120 = 90.
        let atLimit = try Engine.evaluate(bridge(stranded: 180, arrival: 48))
        XCTAssertEqual(atLimit.drainMin, 90)
        XCTAssertEqual(atLimit.guidance, .busBridgeOnly)
        // One more passenger: 91 minutes, no alternate, coaches running -> stop selling tickets.
        let over = try Engine.evaluate(bridge(stranded: 181, arrival: 48))
        XCTAssertEqual(over.drainMin, 91)
        XCTAssertEqual(over.guidance, .suspendOriginTicketing)
        // 48 * 300 / 1000 = 14.4 -> 15 still arrive; 168 - 15 = 153.
        XCTAssertEqual(over.afterNetDrainPerHour, 153)
        XCTAssertEqual(over.afterDrainMin, 71)

        // An alternate at its threshold takes over; one seat short of it does not.
        let reroute = try Engine.evaluate(bridge(stranded: 400, arrival: 300, alternate: .coastLine, spare: 200))
        XCTAssertEqual(reroute.guidance, .rerouteViaOtherTrunk)
        XCTAssertEqual(reroute.afterNetDrainPerHour, 168 + 200 - 300)
        XCTAssertEqual(try Engine.evaluate(bridge(stranded: 400, arrival: 300, alternate: .coastLine, spare: 199)).guidance, .suspendOriginTicketing)
        XCTAssertEqual(try Engine.evaluate(bridge(stranded: 400, arrival: 300, alternate: .thsr, spare: 299)).guidance, .suspendOriginTicketing)
        XCTAssertEqual(try Engine.evaluate(bridge(stranded: 400, arrival: 300, alternate: .thsr, spare: 300)).guidance, .rerouteViaOtherTrunk)

        // The road closed too, but another trunk reaches the far side.
        let roundabout = try Engine.evaluate(bridge(roadOpen: false, stranded: 400, arrival: 300, alternate: .mountainLine, spare: 600))
        XCTAssertEqual(roundabout.guidance, .rerouteViaOtherTrunk)
        XCTAssertEqual(roundabout.afterDrainMin, 80)

        // Suspension can still leave a diverging queue.
        let stillGrowing = try Engine.evaluate(bridge(available: 2, stranded: 500, arrival: 600))
        XCTAssertEqual(stillGrowing.guidance, .suspendOriginTicketing)
        XCTAssertNil(stillGrowing.drainMin)
        XCTAssertNil(stillGrowing.afterDrainMin)
    }

    func testNoFleetAndNoAlternateEvacuatesWithAFullRefund() throws {
        for request in [bridge(available: 0, stranded: 80, arrival: 40), bridge(roadOpen: false, stranded: 0, arrival: 0)] {
            let result = try Engine.evaluate(request)
            XCTAssertEqual(result.guidance, .emergencyEvacWithRefund)
            XCTAssertTrue(result.refundsAll)
            XCTAssertNil(result.afterNetDrainPerHour)
            XCTAssertNil(result.afterDrainMin)
            XCTAssertEqual(result.refundFeeNtd, 0)
            XCTAssertEqual(result.reputationPenalty, 0)
            XCTAssertEqual(result.passengerExtraFareNtd, 0)
        }
        // Every other guidance refunds on request, still with no fee.
        let bridged = try Engine.evaluate(bridge())
        XCTAssertFalse(bridged.refundsAll)
        XCTAssertEqual(bridged.refundFeeNtd, 0)
        XCTAssertEqual(bridged.passengerExtraFareNtd, 0)
    }

    func testSpareSeatsNeedAnAlternate() {
        assertThrows(.spareSeatsWithoutAlternate) { try Engine.evaluate(bridge(spare: 1)) }
        XCTAssertNoThrow(try Engine.evaluate(bridge(alternate: .traWestTrunk, spare: 0)))
    }

    // MARK: - 2. The turnback shuttles

    func testTurnbackGivesEachSideItsNeedWhenSetsSuffice() throws {
        // North 2 * (2400 + 600) = 6000 s, 2 pairs -> ceil(12000 / 3600) = 4 sets; south 10800 s -> 6 sets.
        let plan = try Engine.turnback(turnback())
        XCTAssertEqual(plan.north.cycleSec, 6_000)
        XCTAssertEqual(plan.north.trainsetsNeeded, 4)
        XCTAssertEqual(plan.north.trainsetsAssigned, 4)
        XCTAssertEqual(plan.north.pairsPerHour, 2)
        let south = try XCTUnwrap(plan.south)
        XCTAssertEqual(south.cycleSec, 10_800)
        XCTAssertEqual(south.trainsetsNeeded, 6)
        XCTAssertEqual(south.pairsPerHour, 2)
        XCTAssertEqual(plan.spareTrainsets, 2)
        XCTAssertTrue(plan.blockedCorridorGuard)
    }

    func testTurnbackSharesScarceSetsInProportion() throws {
        // Need 4 + 6 = 10, have 5: north floor(5 * 4 / 10) = 2, south 3.
        let plan = try Engine.turnback(turnback(trainsets: 5))
        XCTAssertEqual(plan.north.trainsetsAssigned, 2)
        XCTAssertEqual(plan.south?.trainsetsAssigned, 3)
        XCTAssertEqual(plan.spareTrainsets, 0)
        XCTAssertEqual(plan.north.pairsPerHour, 1)
        XCTAssertEqual(plan.south?.pairsPerHour, 1)
        // No sets at all: no pairs on either side.
        let empty = try Engine.turnback(turnback(trainsets: 0))
        XCTAssertEqual(empty.north.pairsPerHour, 0)
        XCTAssertEqual(empty.south?.pairsPerHour, 0)
        // No timetable to keep: nothing needed, everything spare.
        let idle = try Engine.turnback(turnback(pairs: 0, trainsets: 3))
        XCTAssertEqual(idle.spareTrainsets, 3)
    }

    func testOneSidedTurnbackAtTheLinesEnd() throws {
        let plan = try Engine.turnback(turnback(south: .some(nil), pairs: 1, trainsets: 3))
        XCTAssertNil(plan.south)
        XCTAssertEqual(plan.north.trainsetsAssigned, 2)
        XCTAssertEqual(plan.spareTrainsets, 1)
    }

    func testBlockedCorridorGuard() {
        // On the boundary is outside the closure.
        XCTAssertNoThrow(try Engine.turnback(turnback(north: side("北站", at: 10_000), south: side("南站", at: 20_000))))
        assertThrows(.turnbackInsideBlockedCorridor(station: "北站")) { try Engine.turnback(turnback(north: side("北站", at: 10_001))) }
        assertThrows(.turnbackInsideBlockedCorridor(station: "南站")) { try Engine.turnback(turnback(south: side("南站", at: 19_999))) }
        assertThrows(.noTurnbackTrack(station: "北站")) { try Engine.turnback(turnback(north: side("北站", at: 10_000, tracks: 0))) }
        assertThrows(.outOfRange(field: "blockedToMeters")) { try Engine.turnback(turnback(from: 10_000, to: 10_000)) }
        assertThrows(.invalidIdentifier("")) { try Engine.turnback(turnback(north: side("", at: 10_000))) }
    }

    // MARK: - 3. The settlement

    func testSettlementSplitsWithTheRemainderToTheFirstCompany() throws {
        let result = try Engine.settle(settlement())
        XCTAssertEqual(result.totalBuses, 14)
        XCTAssertEqual(result.baseNtd, 126_000)
        XCTAssertEqual(result.mileageNtd, 353_600)
        XCTAssertEqual(result.overtimeSecPerBus, 7_200)
        XCTAssertEqual(result.overtimeNtd, 8_400)
        XCTAssertEqual(result.payableNtd, 488_000)
        XCTAssertEqual(result.split.map(\.payableNtd), [278_858, 209_142])
        XCTAssertEqual(result.split.map(\.payableNtd).reduce(0, +), result.payableNtd)
        XCTAssertEqual(result.passengerExtraFareNtd, 0)

        let plain = try Engine.settle(settlement(trips: 1, tripMeters: 1, service: C.driverShiftSec, emergency: false))
        XCTAssertEqual(plain.baseNtd, 14 * C.baseDispatchFeeNtd)
        XCTAssertEqual(plain.mileageNtd, 1)
        XCTAssertEqual(plain.overtimeNtd, 0)
    }

    func testPassengersNeverPayExtra() {
        assertThrows(.passengerExtraFareForbidden) { try Engine.settle(settlement(extraFare: 50)) }
        assertThrows(.passengerExtraFareForbidden) { try Engine.settle(settlement(extraFare: 1)) }
        assertThrows(.outOfRange(field: "requestedPassengerExtraFareNtd")) { try Engine.settle(settlement(extraFare: -1)) }
        for auditCase in Spec.standardAuditCases where !auditCase.expected.contains("rejected=") && !auditCase.expected.contains(" turnback ") {
            XCTAssertTrue(auditCase.expected.hasSuffix(" extraFare=0ntd"), auditCase.id)
        }
    }

    func testSettlementRejectsBadCompanies() {
        assertThrows(.noOperators) { try Engine.settle(settlement(operators: [])) }
        let twice = [DisasterBusBridgeOperatorShare(operatorID: "bus-a", buses: 1), DisasterBusBridgeOperatorShare(operatorID: "bus-a", buses: 2)]
        assertThrows(.duplicateOperator("bus-a")) { try Engine.settle(settlement(operators: twice)) }
        assertThrows(.invalidIdentifier("Bus A")) { try Engine.settle(settlement(operators: [DisasterBusBridgeOperatorShare(operatorID: "Bus A", buses: 1)])) }
        assertThrows(.outOfRange(field: "buses")) { try Engine.settle(settlement(operators: [DisasterBusBridgeOperatorShare(operatorID: "bus-a", buses: 0)])) }
    }

    // MARK: - Invalid input

    func testNegativeInputsAreRefused() {
        assertThrows(.outOfRange(field: "strandedPax")) { try Engine.evaluate(bridge(stranded: -30)) }
        assertThrows(.outOfRange(field: "arrivalRatePerHour")) { try Engine.evaluate(bridge(arrival: -1)) }
        assertThrows(.outOfRange(field: "availableBuses")) { try Engine.evaluate(bridge(available: -1)) }
        assertThrows(.outOfRange(field: "turnLoadSec")) { try Engine.evaluate(bridge(load: -1)) }
        assertThrows(.outOfRange(field: "outboundSec")) { try Engine.evaluate(bridge(outbound: 0)) }
        assertThrows(.outOfRange(field: "targetHeadwaySec")) { try Engine.evaluate(bridge(headway: 0)) }
        assertThrows(.outOfRange(field: "alternateSparePaxPerHour")) { try Engine.evaluate(bridge(alternate: .thsr, spare: -5)) }
        assertThrows(.outOfRange(field: "strandedPax")) { try Engine.evaluate(bridge(stranded: C.maximumInputValue + 1)) }
        assertThrows(.outOfRange(field: "availableBuses")) { try Engine.evaluate(bridge(available: C.maximumBuses + 1)) }
        assertThrows(.outOfRange(field: "scheduledPairsPerHour")) { try Engine.turnback(turnback(pairs: -1)) }
        assertThrows(.outOfRange(field: "availableTrainsets")) { try Engine.turnback(turnback(trainsets: -1)) }
        assertThrows(.outOfRange(field: "tripMeters")) { try Engine.settle(settlement(tripMeters: -1)) }
        assertThrows(.outOfRange(field: "serviceSecPerBus")) { try Engine.settle(settlement(service: -1)) }
        let badID = DisasterBusBridgeRequest(
            corridorID: "Suao Hualien", railOperator: .tra, roadOpen: true, outboundSec: 1, turnLoadSec: 0, returnSec: 1, turnUnloadSec: 0,
            targetHeadwaySec: 1, availableBuses: 1, busCapacityPax: 42, standingPax: 0, strandedPax: 0, arrivalRatePerHour: 0,
            alternate: .noAlternate, alternateSparePaxPerHour: 0
        )
        assertThrows(.invalidIdentifier("Suao Hualien")) { try Engine.evaluate(badID) }
    }

    func testTheLargestInputsDoNotOverflow() throws {
        let big = settlement(
            operators: [DisasterBusBridgeOperatorShare(operatorID: "bus-a", buses: C.maximumBuses)], trips: C.maximumInputValue,
            tripMeters: C.maximumInputValue, service: C.maximumInputValue, emergency: true
        )
        let result = try Engine.settle(big)
        XCTAssertGreaterThan(result.payableNtd, 0)
        XCTAssertEqual(result.split.first?.payableNtd, result.payableNtd)
        let wide = try Engine.evaluate(bridge(outbound: C.maximumInputValue, back: C.maximumInputValue, headway: 1, available: C.maximumBuses, stranded: C.maximumInputValue, arrival: C.maximumInputValue))
        XCTAssertEqual(wide.fleet.dispatchedBuses, C.maximumBuses)
    }

    // MARK: - Determinism and the sources

    func testDeterministicAndCodable() throws {
        let first = Spec.standardAuditCases.map(Engine.format)
        let second = Spec.standardAuditCases.map(Engine.format)
        XCTAssertEqual(first, second)
        let encoded = try JSONEncoder().encode(Spec.standardAuditCases)
        XCTAssertEqual(try JSONDecoder().decode([DisasterBusBridgeAuditCase].self, from: encoded), Spec.standardAuditCases)
        let scenarios = try JSONEncoder().encode(Spec.standardScenarios)
        XCTAssertEqual(try JSONDecoder().decode([DisasterBusBridgeScenario].self, from: scenarios), Spec.standardScenarios)
        let evaluation = try Engine.evaluate(bridge())
        XCTAssertEqual(try JSONDecoder().decode(Engine.BridgeEvaluation.self, from: JSONEncoder().encode(evaluation)), evaluation)
        XCTAssertEqual(Set(Spec.standardAuditCases).count, 16)
    }

    func testSourcesStayFoundationOnlyAndWholeNumbers() throws {
        for name in ["TaiwanRailDisasterBusBridgeSpec.swift", "TaiwanRailDisasterBusBridgeEngine.swift"] {
            let text = try String(contentsOf: Self.root.appendingPathComponent("Sources/GamePresentation/" + name), encoding: .utf8)
            let code = text.split(separator: "\n").filter { line in !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            XCTAssertEqual(code.filter { line in line.hasPrefix("import ") }, ["import Foundation"], name)
            for word in ["Double", "Float", "CGFloat", "Decimal"] {
                XCTAssertFalse(code.contains { line in line.contains(word) }, name + " " + word)
            }
            let dollar = Character("\u{24}")
            XCTAssertFalse(code.contains { line in line.contains(dollar) }, name)
        }
    }
}
