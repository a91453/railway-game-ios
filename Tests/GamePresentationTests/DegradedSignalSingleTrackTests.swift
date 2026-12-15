import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1559 (DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC): the registry
/// of ``DegradedSignalSingleTrackSpec``, the four degraded modes, the
/// single-track token and its uniqueness invariant, the alternating cycle,
/// the dispatcher's response and the bus fleet of
/// ``DegradedSignalSingleTrackEngine``, at every boundary, and the sixteen
/// pinned lines against the decision's own copy, which the Python audit
/// (`tools/real-timetables/degraded_signal_single_track_audit.py`)
/// recomputes and compares to the same lines.
final class DegradedSignalSingleTrackTests: XCTestCase {
    private typealias Engine = DegradedSignalSingleTrackEngine
    private typealias Spec = DegradedSignalSingleTrackSpec
    private typealias C = DegradedSignalSingleTrackConstants
    private typealias Failure = DegradedSignalSingleTrackError

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Helpers

    private func fault(
        region: DegradedSignalRegion = .taiwan, lineClass: DegradedSignalLineClass = .conventional,
        lineSpeedKmh: Int = 110, failedTrackCircuits: Int = 1, expectedFaultMin: Int = 10, usableTracks: Int = 2,
        frozenSwitchAlarm: Bool = false, dispatcherConfirmed: Bool = false, sightDistanceM: Int = 450, sectionLengthM: Int = 3_000
    ) -> DegradedSignalFault {
        DegradedSignalFault(region: region, lineClass: lineClass, lineSpeedKmh: lineSpeedKmh, failedTrackCircuits: failedTrackCircuits, expectedFaultMin: expectedFaultMin, usableTracks: usableTracks, frozenSwitchAlarm: frozenSwitchAlarm, dispatcherConfirmed: dispatcherConfirmed, sightDistanceM: sightDistanceM, sectionLengthM: sectionLengthM)
    }

    private func section(length: Int = 3_200, speed: Int = 45, margin: Int = 120, up: Int = 3, down: Int = 3, follow: Int = 180, handover: Int = 240) -> SingleTrackWorkingSection {
        SingleTrackWorkingSection(sectionLengthM: length, speedKmh: speed, marginSec: margin, upBatch: up, downBatch: down, convoyFollowSec: follow, handoverSec: handover)
    }

    private func request(
        region: DegradedSignalRegion = .taiwan, permille: Int = 500, repairMin: Int = 120, crossover: Bool = true,
        priority: Int = 4, local: Int = 10, demand: Int = 6_000, cycleMin: Int = 60, capacity: Int = 60
    ) -> DisruptionResponseRequest {
        DisruptionResponseRequest(region: region, remainingCapacityPermille: permille, estimatedRepairMin: repairMin, hasCrossoverBeforeFault: crossover, priorityTph: priority, localTph: local, affectedDemandPph: demand, busCycleMin: cycleMin, busCapacity: capacity)
    }

    private func assertThrows<T>(_ expected: Failure, _ body: () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }

    // MARK: - Registry

    func testRegistryIsComplete() throws {
        XCTAssertEqual(Spec.decision, 1559)
        XCTAssertEqual(Spec.specID, "DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC")
        XCTAssertEqual(Spec.standardScenarios.count, 12)
        XCTAssertEqual(Spec.standardAuditCases.count, 16)
        XCTAssertEqual(Spec.standardScenarios.map(\.id), (1...12).map { index in String(format: "S%02d", index) })
        XCTAssertEqual(Spec.standardAuditCases.map(\.id), (1...16).map { index in String(format: "C%02d", index) })

        let listed = Spec.standardScenarios.flatMap(\.caseIDs)
        XCTAssertEqual(listed.sorted(), Spec.standardAuditCases.map(\.id))
        for auditCase in Spec.standardAuditCases {
            let scenario = try XCTUnwrap(Spec.standardScenarios.first { row in row.id == auditCase.scenarioID })
            XCTAssertTrue(scenario.caseIDs.contains(auditCase.id), auditCase.id)
            XCTAssertTrue(auditCase.expected.hasPrefix(auditCase.id + " "), auditCase.id)
        }
        for region in DegradedSignalRegion.allCases {
            XCTAssertGreaterThanOrEqual(Spec.standardScenarios.filter { row in row.region == region }.count, 2, region.rawValue)
            XCTAssertNotNil(Spec.busActivations.first { row in row.region == region }, region.rawValue)
        }

        var kinds: Set<String> = []
        var modes: Set<DegradedSignalMode> = []
        var decisions: Set<Engine.ResponseDecision> = []
        for auditCase in Spec.standardAuditCases {
            switch auditCase.input {
            case .escalation(let fault):
                kinds.insert("escalation")
                modes.insert(try Engine.mode(for: fault))
            case .singleTrack: kinds.insert("singleTrack")
            case .token: kinds.insert("token")
            case .response(let request):
                kinds.insert("response")
                decisions.insert(try Engine.respond(request).decision)
            }
        }
        XCTAssertEqual(kinds, ["escalation", "singleTrack", "token", "response"])
        XCTAssertEqual(modes, [.restrictiveSight, .substituteBlock, .fullClosureBusBridge], "normal is pinned by testEscalationLadder")
        XCTAssertEqual(decisions, Set(Engine.ResponseDecision.allCases))
    }

    func testConstantsTableMatchesTheConstants() {
        let table = Dictionary(uniqueKeysWithValues: Spec.constants.map { row in (row.name, row) })
        XCTAssertEqual(table.count, Spec.constants.count, "a constant is listed twice")
        let values: [String: Int] = [
            "substituteBlockTrackCircuitThreshold": C.substituteBlockTrackCircuitThreshold,
            "substituteBlockFaultMin": C.substituteBlockFaultMin,
            "substituteBlockClearSightM": C.substituteBlockClearSightM,
            "substituteBlockClearSightKmh": C.substituteBlockClearSightKmh,
            "substituteBlockShortSightKmh": C.substituteBlockShortSightKmh,
            "restrictiveSightMarginSec": C.restrictiveSightMarginSec,
            "substituteBlockMarginSec": C.substituteBlockMarginSec,
            "maxConvoyCount": C.maxConvoyCount,
            "speedRestrictionOnlyPermille": C.speedRestrictionOnlyPermille,
            "shortRepairMin": C.shortRepairMin,
            "permilleDenominator": C.permilleDenominator,
            "secondsPerHour": C.secondsPerHour,
            "minutesPerHour": C.minutesPerHour,
            "metresPerKilometre": C.metresPerKilometre,
            "maximumInputValue": C.maximumInputValue,
        ]
        XCTAssertEqual(Set(table.keys), Set(values.keys))
        for (name, value) in values { XCTAssertEqual(table[name]?.value, value, name) }
        let exact: Set<String> = ["permilleDenominator", "secondsPerHour", "minutesPerHour", "metresPerKilometre", "maximumInputValue"]
        for row in Spec.constants {
            XCTAssertEqual(row.status, exact.contains(row.name) ? .exactMath : .gameDefault, row.name)
        }
        XCTAssertTrue(Spec.sightCaps.allSatisfy { row in row.status == .gameDefault })
        XCTAssertTrue(Spec.busActivations.allSatisfy { row in row.status == .gameDefault })
        XCTAssertTrue(Spec.formulas.allSatisfy { row in row.status == .exactMath })
        XCTAssertEqual(Spec.formulas.map(\.id), ["tokenUniqueness", "traverseSec", "phaseClearSec", "cycleSec", "pairsPerHour", "capacityTph", "busFleet"])
        XCTAssertEqual(Spec.withdrawalOrder, [.local, .priority])
    }

    func testPendingAssumptionsListEveryGameDefault() {
        let pending = Spec.pendingAssumptions
        XCTAssertEqual(pending.count, 20)
        XCTAssertEqual(Set(pending.map(\.name)).count, pending.count)
        XCTAssertTrue(pending.contains(DegradedSignalPendingAssumption(name: "sightCap.hongKong.metro", value: "22 km/h")))
        XCTAssertTrue(pending.contains(DegradedSignalPendingAssumption(name: "constant.maxConvoyCount", value: "3 count")))
        XCTAssertTrue(pending.contains(DegradedSignalPendingAssumption(name: "busActivation.japan", value: "45 min")))
        XCTAssertTrue(pending.contains(DegradedSignalPendingAssumption(name: "withdrawalOrder", value: "local>priority")))
        XCTAssertFalse(pending.contains { item in item.name == "constant.secondsPerHour" }, "exact mathematics is not pending")
    }

    // MARK: - The sixteen cases

    func testStandardCasesPrintTheirPinnedLines() throws {
        XCTAssertEqual(Engine.auditStandardCases(), [])
        for auditCase in Spec.standardAuditCases {
            XCTAssertEqual(try Engine.format(auditCase), auditCase.expected, auditCase.id)
        }
    }

    func testDecisionTextBlockMatchesTheEngine() throws {
        let text = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1559.md"), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("### 1559. 號誌聯鎖故障降級行車（指導通信／代用閉塞）、複線暫改單線雙向調度與搶修封鎖安全契約（DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC）\n"))
        let blocks = text.components(separatedBy: "```text\n").dropFirst().map { part in part.components(separatedBy: "```")[0] }
        let block = try XCTUnwrap(blocks.first { candidate in candidate.hasPrefix("C01 ") })
        let lines = block.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, try Spec.standardAuditCases.map(Engine.format))
        XCTAssertTrue(text.contains("`--pending` 共列 \(Spec.pendingAssumptions.count) 項"))
    }

    // MARK: - 1. Degraded modes

    func testEscalationLadder() throws {
        // Nothing failed: normal at line speed, no margin.
        let normal = try Engine.escalate(fault(failedTrackCircuits: 0, sectionLengthM: 2_750))
        XCTAssertEqual(normal, Engine.EscalationResult(mode: .normal, capKmh: 110, runSec: 90, marginSec: 0, traverseSec: 90))

        // One failed circuit, short fault: restrictive sight.
        XCTAssertEqual(try Engine.mode(for: fault(failedTrackCircuits: 1)), .restrictiveSight)
        // Thresholds: 2 circuits / 19 min stay restrictive even confirmed; 3 circuits or 20 min, confirmed, are a substitute block.
        XCTAssertEqual(try Engine.mode(for: fault(failedTrackCircuits: 2, expectedFaultMin: 19, dispatcherConfirmed: true)), .restrictiveSight)
        XCTAssertEqual(try Engine.mode(for: fault(failedTrackCircuits: 3, expectedFaultMin: 0, dispatcherConfirmed: true)), .substituteBlock)
        XCTAssertEqual(try Engine.mode(for: fault(failedTrackCircuits: 1, expectedFaultMin: 20, dispatcherConfirmed: true)), .substituteBlock)
        // Serious but not confirmed: restrictive sight.
        XCTAssertEqual(try Engine.mode(for: fault(failedTrackCircuits: 9, expectedFaultMin: 600, dispatcherConfirmed: false)), .restrictiveSight)
        // No usable track closes the section whatever else holds.
        XCTAssertEqual(try Engine.mode(for: fault(failedTrackCircuits: 0, usableTracks: 0)), .fullClosureBusBridge)
        XCTAssertEqual(try Engine.escalate(fault(usableTracks: 0)), Engine.EscalationResult(mode: .fullClosureBusBridge, capKmh: 0, runSec: nil, marginSec: nil, traverseSec: nil))
        // One usable track is not a closure.
        XCTAssertEqual(try Engine.mode(for: fault(failedTrackCircuits: 0, usableTracks: 1)), .normal)
        // A frozen points alarm alone is enough to leave normal.
        XCTAssertEqual(try Engine.mode(for: fault(region: .finland, failedTrackCircuits: 0, frozenSwitchAlarm: true)), .restrictiveSight)

        // Substitute block speed by sight: 399 m short, 400 m clear.
        let short = try Engine.escalate(fault(failedTrackCircuits: 3, dispatcherConfirmed: true, sightDistanceM: 399, sectionLengthM: 4_500))
        XCTAssertEqual(short.capKmh, 45)
        XCTAssertEqual(short.runSec, 360)
        XCTAssertEqual(short.traverseSec, 480)
        let clear = try Engine.escalate(fault(failedTrackCircuits: 3, dispatcherConfirmed: true, sightDistanceM: 400, sectionLengthM: 4_500))
        XCTAssertEqual(clear.capKmh, 60)
        XCTAssertEqual(clear.traverseSec, 270 + 120)
        // The line speed caps every mode.
        XCTAssertEqual(try Engine.escalate(fault(lineSpeedKmh: 40, failedTrackCircuits: 3, dispatcherConfirmed: true)).capKmh, 40)
        XCTAssertEqual(try Engine.escalate(fault(lineSpeedKmh: 15, failedTrackCircuits: 1)).capKmh, 15)
    }

    func testRegionalSightCaps() throws {
        let expected: [(DegradedSignalRegion, DegradedSignalLineClass, Int)] = [
            (.taiwan, .conventional, 25), (.hongKong, .metro, 22), (.japan, .conventional, 25), (.japan, .shinkansen, 30), (.finland, .conventional, 35),
        ]
        XCTAssertEqual(Spec.sightCaps.count, expected.count)
        for (region, lineClass, kmh) in expected {
            XCTAssertEqual(try Engine.regionalSightCapKmh(region: region, lineClass: lineClass), kmh)
            XCTAssertEqual(try Engine.escalate(fault(region: region, lineClass: lineClass, lineSpeedKmh: 300, failedTrackCircuits: 1)).capKmh, kmh)
        }
        assertThrows(.noSightCap(region: .taiwan, lineClass: .metro)) { try Engine.escalate(fault(region: .taiwan, lineClass: .metro)) }
        assertThrows(.noSightCap(region: .finland, lineClass: .shinkansen)) { try Engine.regionalSightCapKmh(region: .finland, lineClass: .shinkansen) }
        // A substitute block needs no sight cap row.
        XCTAssertEqual(try Engine.mode(for: fault(region: .taiwan, lineClass: .metro, failedTrackCircuits: 3, dispatcherConfirmed: true)), .substituteBlock)
    }

    func testTransitionsEscalateFreelyAndRestoreOneStepAtATime() throws {
        for from in DegradedSignalMode.allCases {
            for to in DegradedSignalMode.allCases where to.level >= from.level {
                XCTAssertEqual(try Engine.transition(from: from, to: to, repairConfirmed: false), to)
            }
        }
        XCTAssertEqual(try Engine.transition(from: .fullClosureBusBridge, to: .substituteBlock, repairConfirmed: true), .substituteBlock)
        XCTAssertEqual(try Engine.transition(from: .restrictiveSight, to: .normal, repairConfirmed: true), .normal)
        assertThrows(.repairNotConfirmed) { try Engine.transition(from: .substituteBlock, to: .restrictiveSight, repairConfirmed: false) }
        assertThrows(.deescalationSkipsStep(from: .fullClosureBusBridge, to: .normal)) { try Engine.transition(from: .fullClosureBusBridge, to: .normal, repairConfirmed: true) }
        assertThrows(.deescalationSkipsStep(from: .substituteBlock, to: .normal)) { try Engine.transition(from: .substituteBlock, to: .normal, repairConfirmed: true) }
        XCTAssertEqual(DegradedSignalMode.allCases.map(\.level), [0, 1, 2, 3])
    }

    func testTraverseRoundsUp() throws {
        XCTAssertEqual(Engine.ceilDiv(10, 5), 2)
        XCTAssertEqual(Engine.ceilDiv(11, 5), 3)
        XCTAssertEqual(Engine.ceilDiv(0, 5), 0)
        // 5,400 m at 60 km/h is exactly 324 s.
        XCTAssertEqual(try Engine.traverseSec(distanceM: 5_400, speedKmh: 60, marginSec: 0), 324)
        // One metre more is 324.06 s, rounded up.
        XCTAssertEqual(try Engine.traverseSec(distanceM: 5_401, speedKmh: 60, marginSec: 0), 325)
        XCTAssertEqual(try Engine.traverseSec(distanceM: 5_400, speedKmh: 25, marginSec: 60), 778 + 60)
        XCTAssertEqual(try Engine.traverseSec(distanceM: 0, speedKmh: 25, marginSec: 60), 60)
        assertThrows(.outOfRange(field: "speedKmh")) { try Engine.traverseSec(distanceM: 100, speedKmh: 0, marginSec: 0) }
        assertThrows(.outOfRange(field: "distanceM")) { try Engine.traverseSec(distanceM: -1, speedKmh: 25, marginSec: 0) }
        assertThrows(.outOfRange(field: "distanceM")) { try Engine.traverseSec(distanceM: C.maximumInputValue + 1, speedKmh: 25, marginSec: 0) }
        // The largest input stays inside 64 bits.
        XCTAssertEqual(try Engine.traverseSec(distanceM: C.maximumInputValue, speedKmh: 1, marginSec: C.maximumInputValue), 3_600_000_000 + C.maximumInputValue)
    }

    // MARK: - 2. Single-track working

    func testSingleTrackCycleAndThroughput() throws {
        let three = try Engine.singleTrackCycle(section())
        XCTAssertEqual(three, Engine.SingleTrackCycleResult(traverseSec: 376, upClearSec: 736, downClearSec: 736, cycleSec: 1_952, pairsPerHour: 5, upPerHour: 5, downPerHour: 5))
        // A convoy of one each way: a shorter cycle but fewer trains an hour.
        let one = try Engine.singleTrackCycle(section(up: 1, down: 1))
        XCTAssertEqual(one.cycleSec, 376 + 376 + 480)
        XCTAssertEqual(one.pairsPerHour, 3_600 / 1_232)
        XCTAssertLessThan(one.pairsPerHour, three.pairsPerHour, "convoys carry more than one train at a time")
        // Each convoy train adds exactly one follow interval to its phase.
        let two = try Engine.singleTrackCycle(section(up: 2, down: 3))
        XCTAssertEqual(two.upClearSec, 376 + 180)
        XCTAssertEqual(two.downClearSec, 376 + 360)
        XCTAssertEqual(two.pairsPerHour, 2 * 3_600 / (556 + 736 + 480))
        XCTAssertEqual(two.downPerHour, 3 * 3_600 / (556 + 736 + 480))
        // Two handovers a cycle, not one.
        let noHandover = try Engine.singleTrackCycle(section(handover: 0))
        XCTAssertEqual(three.cycleSec - noHandover.cycleSec, 2 * 240)
        // The pinned asymmetric case.
        let asymmetric = try Engine.singleTrackCycle(section(length: 6_000, speed: 60, margin: 120, up: 2, down: 1, follow: 240, handover: 300))
        XCTAssertEqual(asymmetric.cycleSec, 1_800)
        XCTAssertEqual([asymmetric.pairsPerHour, asymmetric.upPerHour, asymmetric.downPerHour], [2, 4, 2])

        assertThrows(.convoyBatchOutOfRange(0)) { try Engine.singleTrackCycle(section(up: 0)) }
        assertThrows(.convoyBatchOutOfRange(4)) { try Engine.singleTrackCycle(section(down: 4)) }
        assertThrows(.outOfRange(field: "speedKmh")) { try Engine.singleTrackCycle(section(speed: 0)) }
        assertThrows(.outOfRange(field: "cycleSec")) { try Engine.singleTrackCycle(section(length: 0, margin: 0, up: 1, down: 1, follow: 0, handover: 0)) }
    }

    func testOpposingEntryIsRejectedAndChangesNothing() throws {
        let held = try Engine.apply(.enter("T1", .up), to: .idle)
        XCTAssertEqual(held, SingleTrackTokenState(holder: .up, issuedInBatch: 1, occupants: [SingleTrackOccupant(trainID: "T1", direction: .up)]))
        assertThrows(.opposingTokenConflict(trainID: "T2")) { try Engine.apply(.enter("T2", .down), to: held) }
        // After T1 clears the token is still held up: the down train still waits.
        let cleared = try Engine.apply(.clear("T1"), to: held)
        XCTAssertEqual(cleared, SingleTrackTokenState(holder: .up, issuedInBatch: 1, occupants: []))
        assertThrows(.opposingTokenConflict(trainID: "T2")) { try Engine.apply(.enter("T2", .down), to: cleared) }
        // Handed back, the down train may take it.
        let reversed = try Engine.apply(.enter("T2", .down), to: try Engine.apply(.handBack, to: cleared))
        XCTAssertEqual(reversed.holder, .down)
        // A run keeps the state of a refused event.
        let result = try Engine.run([.enter("T1", .up), .enter("T2", .down)])
        XCTAssertEqual(result.finalState, held)
        XCTAssertEqual(result.trace, ["enter up T1 granted", "enter down T2 rejected=opposingTokenConflict"])
    }

    func testConvoyFollowsUpToTheLimitThenTheTokenMustReturn() throws {
        var state = SingleTrackTokenState.idle
        for train in ["T1", "T2", "T3"] { state = try Engine.apply(.enter(train, .up), to: state) }
        XCTAssertEqual(state.issuedInBatch, C.maxConvoyCount)
        XCTAssertEqual(state.occupants.count, 3)
        assertThrows(.convoyLimitReached(trainID: "T4")) { try Engine.apply(.enter("T4", .up), to: state) }
        // Clearing does not make room: the limit counts admissions.
        for train in ["T1", "T2", "T3"] { state = try Engine.apply(.clear(train), to: state) }
        assertThrows(.convoyLimitReached(trainID: "T4")) { try Engine.apply(.enter("T4", .up), to: state) }
        state = try Engine.apply(.handBack, to: state)
        XCTAssertEqual(state, .idle)
        // Back in the same direction is a new batch.
        XCTAssertEqual(try Engine.apply(.enter("T4", .up), to: state).issuedInBatch, 1)
    }

    func testHandBackAndClearRules() throws {
        assertThrows(.tokenNotHeld) { try Engine.apply(.handBack, to: .idle) }
        let held = try Engine.apply(.enter("T1", .down), to: .idle)
        assertThrows(.sectionOccupied) { try Engine.apply(.handBack, to: held) }
        assertThrows(.unknownTrain(trainID: "T9")) { try Engine.apply(.clear("T9"), to: held) }
        assertThrows(.unknownTrain(trainID: "T1")) { try Engine.apply(.clear("T1"), to: .idle) }
        assertThrows(.duplicateTrain(trainID: "T1")) { try Engine.apply(.enter("T1", .down), to: held) }
        assertThrows(.duplicateTrain(trainID: "T1")) { try Engine.apply(.enter("T1", .up), to: held) }
        for bad in ["", "T 1", "列車", "ABCDEFGHIJKLMNOPQ"] {
            assertThrows(.invalidTrainID(bad)) { try Engine.apply(.enter(bad, .up), to: .idle) }
        }
        XCTAssertEqual(try Engine.run([.handBack]).trace, ["handBack rejected=tokenNotHeld"])
    }

    func testCorruptStatesAreDetected() {
        let up = SingleTrackOccupant(trainID: "U1", direction: .up)
        let down = SingleTrackOccupant(trainID: "D1", direction: .down)
        assertThrows(.opposingHoldersDetected) { try Engine.assertTokenUniqueness([up, down]) }
        XCTAssertNoThrow(try Engine.assertTokenUniqueness([up, SingleTrackOccupant(trainID: "U2", direction: .up)]))
        XCTAssertNoThrow(try Engine.assertTokenUniqueness([]))
        assertThrows(.opposingHoldersDetected) { try Engine.validate(SingleTrackTokenState(holder: .up, issuedInBatch: 2, occupants: [up, down])) }
        assertThrows(.opposingHoldersDetected) { try Engine.apply(.handBack, to: SingleTrackTokenState(holder: .up, issuedInBatch: 2, occupants: [up, down])) }
        let corrupt: [SingleTrackTokenState] = [
            SingleTrackTokenState(holder: nil, issuedInBatch: 1, occupants: [up]),
            SingleTrackTokenState(holder: nil, issuedInBatch: 1, occupants: []),
            SingleTrackTokenState(holder: .down, issuedInBatch: 1, occupants: [up]),
            SingleTrackTokenState(holder: .up, issuedInBatch: 0, occupants: []),
            SingleTrackTokenState(holder: .up, issuedInBatch: 1, occupants: [up, SingleTrackOccupant(trainID: "U2", direction: .up)]),
            SingleTrackTokenState(holder: .up, issuedInBatch: C.maxConvoyCount + 1, occupants: []),
            SingleTrackTokenState(holder: .up, issuedInBatch: 2, occupants: [up, up]),
            SingleTrackTokenState(holder: .up, issuedInBatch: -1, occupants: []),
        ]
        for state in corrupt {
            assertThrows(.corruptTokenState) { try Engine.validate(state) }
            assertThrows(.corruptTokenState) { try Engine.run([], from: state) }
        }
        XCTAssertNoThrow(try Engine.validate(.idle))
    }

    /// Thousands of deterministic event sequences: after every event the
    /// state is valid, so no two opposing trains are ever inside at once.
    func testTheTokenInvariantHoldsOverRandomSequences() throws {
        var seed: UInt64 = 1_559
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        let trains = ["A1", "A2", "A3", "A4", "B1", "B2", "B3", "B4"]
        var granted = 0
        var refusedOpposing = 0
        for _ in 0..<2_000 {
            var state = SingleTrackTokenState.idle
            for _ in 0..<30 {
                let event: SingleTrackTokenEvent
                switch next(4) {
                case 0, 1: event = .enter(trains[next(trains.count)], next(2) == 0 ? .up : .down)
                case 2: event = .clear(trains[next(trains.count)])
                default: event = .handBack
                }
                do {
                    let after = try Engine.apply(event, to: state)
                    if case .enter = event { granted += 1 }
                    state = after
                } catch let error as Failure {
                    if case .opposingTokenConflict = error { refusedOpposing += 1 }
                }
                XCTAssertNoThrow(try Engine.validate(state))
                XCTAssertLessThanOrEqual(Set(state.occupants.map(\.direction)).count, 1)
                XCTAssertLessThanOrEqual(state.occupants.count, C.maxConvoyCount)
            }
        }
        XCTAssertGreaterThan(granted, 1_000)
        XCTAssertGreaterThan(refusedOpposing, 1_000)
    }

    // MARK: - 3. Response and bus bridge

    func testResponseBoundaries() throws {
        // 700 permille runs every train; 699 with a long repair turns back.
        XCTAssertEqual(try Engine.respond(request(permille: 700)).decision, .speedRestrictionOnly)
        XCTAssertEqual(try Engine.respond(request(permille: 699)).decision, .shortTurn)
        // A repair of 30 minutes runs every train; 31 turns back.
        XCTAssertEqual(try Engine.respond(request(permille: 100, repairMin: 30)).decision, .speedRestrictionOnly)
        XCTAssertEqual(try Engine.respond(request(permille: 100, repairMin: 31)).decision, .shortTurn)
        // Nothing left is a bus bridge, even for a short repair.
        XCTAssertEqual(try Engine.respond(request(permille: 0, repairMin: 5)).decision, .busBridge)
        // No crossover: no short turn and no single-track working, so a bus bridge.
        XCTAssertEqual(try Engine.respond(request(permille: 699, crossover: false)).decision, .busBridge)
        // No crossover does not matter when every train runs.
        XCTAssertEqual(try Engine.respond(request(permille: 700, crossover: false)).decision, .speedRestrictionOnly)

        let all = try Engine.respond(request(permille: 800))
        XCTAssertEqual(all, Engine.DisruptionResponse(decision: .speedRestrictionOnly, capacityTph: nil, keptPriorityTph: 4, keptLocalTph: 10, withdrawnTph: 0, buses: 0, activationMin: nil))
        // Priority services are kept first; locals are withdrawn first.
        let turned = try Engine.respond(request(permille: 500))
        XCTAssertEqual(turned, Engine.DisruptionResponse(decision: .shortTurn, capacityTph: 7, keptPriorityTph: 4, keptLocalTph: 3, withdrawnTph: 7, buses: 0, activationMin: nil))
        // Capacity below the priority services: even some priority trains turn back, no local runs.
        let tight = try Engine.respond(request(permille: 200))
        XCTAssertEqual([tight.capacityTph, tight.keptPriorityTph, tight.keptLocalTph, tight.withdrawnTph], [2, 2, 0, 12])
        // Capacity is rounded down: 14 x 1 / 1000 is 0 trains an hour.
        XCTAssertEqual(try Engine.respond(request(permille: 1)).capacityTph, 0)
        // Every region has a bus activation time.
        for region in DegradedSignalRegion.allCases {
            let bridge = try Engine.respond(request(region: region, permille: 0))
            XCTAssertEqual(bridge.activationMin, Spec.busActivations.first { row in row.region == region }?.minutes)
            XCTAssertEqual(bridge.withdrawnTph, 14)
            XCTAssertEqual(bridge.keptPriorityTph + bridge.keptLocalTph, 0)
        }
    }

    func testBusFleetIsRoundedUp() throws {
        // 6,000 x 60 / (60 x 60) = 100 exactly.
        XCTAssertEqual(try Engine.busFleet(demandPph: 6_000, cycleMin: 60, capacity: 60), 100)
        XCTAssertEqual(try Engine.busFleet(demandPph: 6_001, cycleMin: 60, capacity: 60), 101)
        XCTAssertEqual(try Engine.busFleet(demandPph: 0, cycleMin: 60, capacity: 60), 0)
        XCTAssertEqual(try Engine.busFleet(demandPph: 1, cycleMin: 1, capacity: 1), 1)
        XCTAssertEqual(try Engine.busFleet(demandPph: 9_000, cycleMin: 70, capacity: 80), 132)
        XCTAssertEqual(try Engine.busFleet(demandPph: 2_400, cycleMin: 80, capacity: 45), 72)
        // Enough buses: one fewer could not carry the demand.
        for (demand, cycle, capacity) in [(9_000, 70, 80), (4_200, 55, 75), (2_400, 80, 45), (17, 13, 7)] {
            let buses = try Engine.busFleet(demandPph: demand, cycleMin: cycle, capacity: capacity)
            XCTAssertGreaterThanOrEqual(buses * 60 * capacity, demand * cycle)
            XCTAssertLessThan((buses - 1) * 60 * capacity, demand * cycle)
        }
        assertThrows(.outOfRange(field: "busCapacity")) { try Engine.busFleet(demandPph: 100, cycleMin: 60, capacity: 0) }
        assertThrows(.outOfRange(field: "busCycleMin")) { try Engine.busFleet(demandPph: 100, cycleMin: 0, capacity: 60) }
        assertThrows(.outOfRange(field: "affectedDemandPph")) { try Engine.busFleet(demandPph: -1, cycleMin: 60, capacity: 60) }
        // The largest inputs stay inside 64 bits.
        XCTAssertEqual(try Engine.busFleet(demandPph: C.maximumInputValue, cycleMin: C.maximumInputValue, capacity: 1), Engine.ceilDiv(C.maximumInputValue * C.maximumInputValue, 60))
    }

    func testOutOfRangeInputsAreRefused() {
        assertThrows(.outOfRange(field: "remainingCapacityPermille")) { try Engine.respond(request(permille: 1_001)) }
        assertThrows(.outOfRange(field: "remainingCapacityPermille")) { try Engine.respond(request(permille: -1)) }
        assertThrows(.outOfRange(field: "localTph")) { try Engine.respond(request(local: -1)) }
        assertThrows(.outOfRange(field: "usableTracks")) { try Engine.escalate(fault(usableTracks: 3)) }
        assertThrows(.outOfRange(field: "lineSpeedKmh")) { try Engine.escalate(fault(lineSpeedKmh: 0)) }
        assertThrows(.outOfRange(field: "sectionLengthM")) { try Engine.escalate(fault(sectionLengthM: C.maximumInputValue + 1)) }
        assertThrows(.outOfRange(field: "handoverSec")) { try Engine.singleTrackCycle(section(handover: -1)) }
    }

    // MARK: - Values

    func testDeterministicAndCodable() throws {
        let first = try Spec.standardAuditCases.map(Engine.format)
        let second = try Spec.standardAuditCases.map(Engine.format)
        XCTAssertEqual(first, second)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let cases = try JSONDecoder().decode([DegradedSignalAuditCase].self, from: encoder.encode(Spec.standardAuditCases))
        XCTAssertEqual(cases, Spec.standardAuditCases)
        XCTAssertEqual(Set(cases).count, 16)
        let scenarios = try JSONDecoder().decode([DegradedSignalScenario].self, from: encoder.encode(Spec.standardScenarios))
        XCTAssertEqual(scenarios, Spec.standardScenarios)
        let constants = try JSONDecoder().decode([DegradedSignalContractConstant].self, from: encoder.encode(Spec.constants))
        XCTAssertEqual(constants, Spec.constants)
        let state = try Engine.run([.enter("T1", .up), .enter("T2", .up)]).finalState
        XCTAssertEqual(try JSONDecoder().decode(SingleTrackTokenState.self, from: encoder.encode(state)), state)
        let response = try Engine.respond(request(permille: 0))
        XCTAssertEqual(try JSONDecoder().decode(Engine.DisruptionResponse.self, from: encoder.encode(response)), response)
        XCTAssertEqual(SingleTrackDirection.up.opposite, .down)
        XCTAssertEqual(SingleTrackDirection.down.opposite, .up)
    }
}
