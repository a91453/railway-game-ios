import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1543: ``TerminusTurnaroundCrewSpec`` and
/// ``TerminusTurnaroundCrewEngine``: the registry, the parts of a
/// turnaround, a late arrival and what can be won back, the duty limit,
/// the platform hold limit with the pocket siding and the reserve set, the
/// refused inputs, and the sixteen worked cases against the registry and
/// the decision, word for word.
final class TerminusTurnaroundCrewTests: XCTestCase {
    private typealias Spec = TerminusTurnaroundCrewSpec
    private typealias Engine = TerminusTurnaroundCrewEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func input(_ stockClass: TerminusTurnaroundStockClass = .urbanCommuter, cars: Int = 10,
                       platform: Int = 220, scheduled: Int = 600, delay: Int = 0,
                       plan: TerminusTurnaroundEndChangePlan = .sameDriverWalk, standby: Int = 0, duty: Int = 0,
                       run: Int = 1_800, eta: Int? = nil, fault: Int = 0, limit: Int = 1_200, pocket: Bool = false,
                       reserve: Int = 0) -> TerminusTurnaroundInput {
        .init(stockClass: stockClass, cars: cars, platformLengthM: platform, scheduledTurnaroundSec: scheduled,
              arrivalDelaySec: delay, endChangePlan: plan, standbyRelayCrew: standby, crewOnDutySec: duty,
              returnRunSec: run, reliefCrewEtaSec: eta, faultHoldSec: fault, platformHoldLimitSec: limit,
              pocketSidingFree: pocket, reserveCars: reserve)
    }

    // MARK: - The registry

    func testRegistryHoldsTogether() {
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertEqual(Spec.standardScenarios.count, 12)
        XCTAssertEqual(Spec.standardAuditCases.count, 16)
        XCTAssertEqual(Spec.standardScenarios.map(\.id), (1 ... 12).map { "S" + ($0 < 10 ? "0" : "") + String($0) })
        XCTAssertEqual(Spec.standardAuditCases.map(\.id), (1 ... 16).map { "C" + ($0 < 10 ? "0" : "") + String($0) })
        XCTAssertEqual(Set(Spec.standardScenarios.map(\.region)), Set(TerminusTurnaroundRegion.allCases))
        XCTAssertEqual(Set(Spec.standardScenarios.map(\.focus)), Set(TerminusTurnaroundFocus.allCases))
        XCTAssertEqual(Set(Spec.standardScenarios.flatMap(\.caseIDs)), Set(Spec.standardAuditCases.map(\.id)))
        XCTAssertEqual(Spec.standardScenarios.flatMap(\.caseIDs).count, 16)
    }

    func testConstantsAndAssumptions() {
        let names = Spec.constants.map(\.name)
        XCTAssertEqual(names.count, 28)
        XCTAssertEqual(names.count, Set(names).count)
        XCTAssertEqual(Spec.constants.filter { $0.provenance == .exactMath }.map(\.name), ["permilleScale"])
        XCTAssertEqual(Spec.pendingConstants.count, 27)
        let gameDefaults = Spec.pendingAssumptions.filter { $0.classification == "gameDefault" }.map(\.key)
        XCTAssertEqual(Set(gameDefaults), Set(Spec.pendingConstants.map(\.name)))
        let exact = Set(Spec.pendingAssumptions.filter { $0.classification == "exactMath" }.map(\.key))
        XCTAssertTrue(exact.isSuperset(of: ["crewWalkSec", "sameDriverEndChangeSec", "relaySavingSec",
                                            "requiredTurnaroundSec", "availableBufferSec", "outboundDelaySec"]))
        XCTAssertTrue(Spec.pendingAssumptions.allSatisfy { !$0.note.isEmpty })
        // The values the decision names.
        XCTAssertEqual(Spec.urbanCommuterCabinFullSec, 60)
        XCTAssertEqual(Spec.limitedExpressCabinFullSec, 420)
        XCTAssertEqual(Spec.traReservedCabinFullSec, 900)
        for stockClass in TerminusTurnaroundStockClass.allCases {
            let p = Spec.profile(for: stockClass)
            XCTAssertEqual(p.cabinEssentialSec + p.cabinMinorSec, p.cabinFullSec)
        }
    }

    // MARK: - Rule 1, the parts of a turnaround

    func testEndToEndWalkIsACeiling() {
        XCTAssertEqual(Engine.crewWalkSec(trainLengthM: 220), 176)
        XCTAssertEqual(Engine.crewWalkSec(trainLengthM: 189), 152)  // 151.2 rounded up
        XCTAssertEqual(Engine.crewWalkSec(trainLengthM: 125), 100)  // exact, not rounded up
        XCTAssertEqual(Engine.crewWalkSec(trainLengthM: 1), 1)
        XCTAssertEqual(Engine.crewWalkSec(trainLengthM: 0), 0)
        XCTAssertEqual(Engine.sameDriverEndChangeSec(trainLengthM: 220), 236)
        XCTAssertEqual(Engine.sameDriverEndChangeSec(trainLengthM: 240), 252)
        XCTAssertEqual(Engine.trainLengthM(cars: 9, stockClass: .limitedExpress), 189)
        XCTAssertEqual(Engine.trainLengthM(cars: 12, stockClass: .traReserved), 240)
    }

    func testRelaySaving() {
        XCTAssertEqual(Engine.relaySavingSec(trainLengthM: 220), 206)
        XCTAssertEqual(Engine.relaySavingSec(trainLengthM: 120), 126)
        // A train so short the walk is quicker than the setup still saves the walk only.
        XCTAssertEqual(Engine.relaySavingSec(trainLengthM: 0), Spec.cabLockSetupSec - Spec.relayHandoffSec)
    }

    func testRequiredIsClearancePlusTheLongerOfDriverAndCabin() {
        XCTAssertEqual(Engine.requiredTurnaroundSec(deboardClearanceSec: 30, endChangeSec: 236, cabinTurnaroundSec: 60), 266)
        XCTAssertEqual(Engine.requiredTurnaroundSec(deboardClearanceSec: 120, endChangeSec: 252, cabinTurnaroundSec: 900), 1_020)
        // Commuter, rostered relay: 30 + max(30, 60).
        let r = Engine.evaluate(input(cars: 11, plan: .rosteredRelay))
        XCTAssertEqual(r.requiredTurnaroundSec, 90)
        XCTAssertEqual(r.cabinTurnaroundSec, 60)
        XCTAssertEqual(r.statusCode, .onTime)
        XCTAssertEqual(r.selectedAction, .turnbackInPlace)
        // Reserved-seat express: the seats decide, not the walk.
        let reserved = Engine.evaluate(input(.traReserved, cars: 12, platform: 260, scheduled: 1_800))
        XCTAssertEqual(reserved.endChangeSec, 252)
        XCTAssertEqual(reserved.requiredTurnaroundSec, 1_020)
    }

    // MARK: - Rule 2, a late arrival

    func testOnTimeAtTheExactBuffer() {
        // Required 266 against a buffer of exactly 266 leaves on time; one second less is late.
        XCTAssertEqual(Engine.evaluate(input(cars: 11, scheduled: 266)).statusCode, .onTime)
        let late = Engine.evaluate(input(cars: 11, scheduled: 266, delay: 1))
        XCTAssertEqual(late.statusCode, .delayedOutbound)
        XCTAssertEqual(late.outboundDelaySec, 1)
        XCTAssertEqual(late.availableBufferSec, 265)
    }

    func testEarlyArrivalWidensTheBuffer() {
        let r = Engine.evaluate(input(cars: 11, scheduled: 200, delay: -100))
        XCTAssertEqual(r.availableBufferSec, 300)
        XCTAssertEqual(r.statusCode, .onTime)
        XCTAssertEqual(r.platformHoldSec, 300)
    }

    func testRelaySwapOnlyWhenNeededAndUseful() {
        // Not needed: on time, the standby driver stays on call.
        XCTAssertEqual(Engine.evaluate(input(cars: 11, scheduled: 600, standby: 1)).flags, [])
        // Needed: wins the whole walk back.
        let swapped = Engine.evaluate(input(cars: 11, scheduled: 360, delay: 150, standby: 1))
        XCTAssertEqual(swapped.flags, [.crewRelaySwap])
        XCTAssertEqual(swapped.recoveredSec, 176)
        XCTAssertEqual(swapped.statusCode, .recovered)
        // Not useful: the reserved-seat clean is longer than the walk, so no driver is spent.
        let useless = Engine.evaluate(input(.traReserved, cars: 12, platform: 260, scheduled: 1_000, delay: 0, standby: 1))
        XCTAssertFalse(useless.flags.contains(.crewRelaySwap))
    }

    func testMinorCleaningShortenedOnlyAsFarAsNeeded() {
        // Limited express, buffer 450: the clean is cut to 360, not to the essential 300.
        let partial = Engine.evaluate(input(.limitedExpress, cars: 9, platform: 200, scheduled: 540, delay: 90))
        XCTAssertEqual(partial.cabinTurnaroundSec, 360)
        XCTAssertEqual(partial.requiredTurnaroundSec, 450)
        XCTAssertEqual(partial.statusCode, .recovered)
        XCTAssertEqual(partial.recoveredSec, 60)
        // Never below the essential part.
        let floor = Engine.evaluate(input(.limitedExpress, cars: 9, platform: 200, scheduled: 540, delay: 500))
        XCTAssertEqual(floor.cabinTurnaroundSec, 300)
        XCTAssertEqual(floor.outboundDelaySec, 390 - 40)
        // Never below the driver's walk either: cutting under it wins nothing.
        let walkBound = Engine.evaluate(input(.traLocal, cars: 10, platform: 220, scheduled: 100, delay: 0))
        XCTAssertEqual(walkBound.endChangeSec, 220)
        XCTAssertEqual(walkBound.cabinTurnaroundSec, 180)
        XCTAssertFalse(walkBound.flags.contains(.minorCleaningSkipped))
        // A commuter train has nothing to leave out.
        XCTAssertFalse(Engine.evaluate(input(cars: 11, scheduled: 100)).flags.contains(.minorCleaningSkipped))
    }

    func testCleaningSkipCapBoundary() {
        let atCap = Engine.evaluate(input(.traReserved, cars: 8, platform: 200, scheduled: 1_800, delay: 900, limit: 3_000))
        XCTAssertTrue(atCap.flags.contains(.minorCleaningSkipped))
        XCTAssertEqual(atCap.cabinTurnaroundSec, 780)
        let overCap = Engine.evaluate(input(.traReserved, cars: 8, platform: 200, scheduled: 1_800, delay: 901, limit: 3_000))
        XCTAssertTrue(overCap.flags.contains(.cleaningSkipCapExceeded))
        XCTAssertEqual(overCap.cabinTurnaroundSec, 900)
        XCTAssertEqual(overCap.outboundDelaySec, 1_020 - 899)
    }

    // MARK: - Rule 3, the crew

    func testDutyLimitBoundary() {
        // 10 cars, buffer 600, run 1_800: duty 8_400 reaches 10_800 exactly and is allowed.
        XCTAssertFalse(Engine.evaluate(input(duty: 8_400)).flags.contains(.crewDutyLimit))
        let over = Engine.evaluate(input(standby: 1, duty: 8_401))
        XCTAssertEqual(over.flags, [.crewDutyLimit, .crewReliefAssigned])
        XCTAssertEqual(over.endChangeSec, Spec.relayHandoffSec)
        let called = Engine.evaluate(input(duty: 8_401, eta: 120))
        XCTAssertEqual(called.flags, [.crewDutyLimit, .reliefCrewCalled])
        XCTAssertEqual(called.endChangeSec, 150)
        // A rostered relay is never over the limit: the arriving driver goes off.
        XCTAssertFalse(Engine.evaluate(input(plan: .rosteredRelay, duty: 20_000)).flags.contains(.crewDutyLimit))
    }

    func testNoReliefCancelsTheRunBack() {
        let pocket = Engine.evaluate(input(duty: 9_000, pocket: true))
        XCTAssertEqual(pocket.statusCode, .returnRunCancelled)
        XCTAssertEqual(pocket.selectedAction, .cancelReturnRunWithNotice)
        XCTAssertEqual(pocket.flags, [.crewDutyLimit, .noReliefCrew, .shuntedToPocket])
        XCTAssertEqual(pocket.platformHoldSec, 30 + Spec.pocketShuntSec)
        let deadhead = Engine.evaluate(input(duty: 9_000, pocket: false))
        XCTAssertEqual(deadhead.flags, [.crewDutyLimit, .noReliefCrew, .deadheadToDepot])
        XCTAssertEqual(deadhead.platformHoldSec, 30 + 160 + 60)
    }

    // MARK: - Rule 3, the platform

    func testHoldLimitBoundary() {
        // Required 250 + fault 950 = 1_200: exactly the limit, turned in place.
        let at = Engine.evaluate(input(fault: 950, pocket: true, reserve: 10))
        XCTAssertEqual(at.platformHoldSec, 1_200)
        XCTAssertEqual(at.selectedAction, .turnbackInPlace)
        XCTAssertEqual(at.outboundDelaySec, 600)
        let over = Engine.evaluate(input(fault: 951, pocket: true, reserve: 10))
        XCTAssertEqual(over.selectedAction, .shuntToPocketAndDispatchReserve)
        XCTAssertEqual(over.statusCode, .reserveSubstituted)
        XCTAssertEqual(over.platformHoldSec, 210)
        XCTAssertEqual(over.outboundDelaySec, 30)
        XCTAssertEqual(over.flags, [.faultHold, .holdLimitExceeded, .shuntedToPocket])
    }

    func testReserveFormationBoundaries() {
        // 8 cars: a 4-car reserve is exactly half and is used; 3 is too short.
        let half = Engine.evaluate(input(cars: 8, scheduled: 420, fault: 1_800, limit: 900, pocket: true, reserve: 4))
        XCTAssertEqual(half.flags.last, .reducedFormation)
        XCTAssertEqual(half.selectedAction, .shuntToPocketAndDispatchReserve)
        let short = Engine.evaluate(input(cars: 8, scheduled: 420, fault: 1_800, limit: 900, pocket: true, reserve: 3))
        XCTAssertTrue(short.flags.contains(.reserveTooShort))
        XCTAssertEqual(short.selectedAction, .cancelReturnRunWithNotice)
        // A reserve longer than the platform is not used.
        let long = Engine.evaluate(input(cars: 8, platform: 180, scheduled: 420, fault: 1_800, limit: 900, pocket: true, reserve: 10))
        XCTAssertTrue(long.flags.contains(.reserveTooLong))
        XCTAssertEqual(long.statusCode, .returnRunCancelled)
        // No pocket: the reserve cannot come in, the train runs empty to the depot.
        let noPocket = Engine.evaluate(input(cars: 8, scheduled: 420, fault: 1_800, limit: 900, pocket: false, reserve: 8))
        XCTAssertEqual(noPocket.flags, [.faultHold, .holdLimitExceeded, .deadheadToDepot])
        XCTAssertEqual(noPocket.platformHoldSec, 30 + 188)
    }

    // MARK: - Refused input

    func testRefusedInput() {
        XCTAssertEqual(Engine.evaluate(input(cars: 0)).flags, [.invalidCars])
        XCTAssertEqual(Engine.evaluate(input(cars: -2)).statusCode, .rejected)
        XCTAssertNil(Engine.evaluate(input(cars: -2)).selectedAction)
        XCTAssertEqual(Engine.evaluate(input(platform: 0)).flags, [.noPlatform])
        XCTAssertEqual(Engine.evaluate(input(platform: -5)).flags, [.noPlatform])
        XCTAssertEqual(Engine.evaluate(input(cars: 11, platform: 219)).flags, [.trainLongerThanPlatform])
        XCTAssertEqual(Engine.evaluate(input(cars: 11, platform: 220)).statusCode, .onTime)
        XCTAssertEqual(Engine.evaluate(input(scheduled: -1)).flags, [.invalidTime])
        XCTAssertEqual(Engine.evaluate(input(eta: -1)).flags, [.invalidTime])
        XCTAssertEqual(Engine.evaluate(input(standby: -1)).flags, [.invalidCount])
        XCTAssertEqual(Engine.evaluate(input(limit: 0)).flags, [.invalidHoldLimit])
        XCTAssertEqual(Engine.evaluate(input(cars: -1, platform: 0, limit: 0)).flags,
                       [.invalidCars, .invalidHoldLimit, .noPlatform])
    }

    // MARK: - The twelve situations and sixteen cases

    func testEveryScenarioReachesItsAction() {
        func action(_ id: String) -> TurnaroundAction? {
            Engine.evaluate(Spec.standardAuditCases.first { $0.id == id }!.input).selectedAction
        }
        XCTAssertEqual(action("C03"), .turnbackInPlace)            // Ikebukuro, relay swap
        XCTAssertEqual(action("C05"), .turnbackInPlace)            // Haruka, seven-minute clean
        XCTAssertEqual(action("C07"), .shuntToPocketAndDispatchReserve)  // Taitung, pocket and reserve
        XCTAssertEqual(action("C08"), .cancelReturnRunWithNotice)  // Taitung, no reserve
        XCTAssertEqual(action("C10"), .shuntToPocketAndDispatchReserve)  // Helsinki, shorter reserve
        XCTAssertNil(action("C15"))
        XCTAssertNil(action("C16"))
        let statuses = Set(Spec.standardAuditCases.map { Engine.evaluate($0.input).statusCode })
        XCTAssertEqual(statuses, Set(TurnaroundStatusCode.allCases))
    }

    func testSixteenCasesMatchTheRegistry() {
        let outcomes = Engine.auditStandardCases()
        XCTAssertEqual(outcomes.count, 16)
        for outcome in outcomes {
            XCTAssertTrue(outcome.passed, "\(outcome.id)\n  expected \(outcome.expectedLine)\n  actual   \(outcome.actualLine)")
        }
    }

    func testSixteenCasesMatchTheDecision() throws {
        let url = Self.root.appendingPathComponent("docs/decisions/1543.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix(
            "### 1543. 終點站折返乘務員交班、車內清潔整備與調車入庫週轉契約（TERMINUS-TURNAROUND-CREW-SPEC）"))
        let lines = text.split(separator: "\n").map(String.init).filter { $0.hasPrefix("C") && $0.contains(" status=") }
        XCTAssertEqual(lines, Spec.standardAuditCases.map(\.expectedLine))
        for scenario in Spec.standardScenarios {
            XCTAssertTrue(text.contains("| \(scenario.id) |"), "the decision does not list \(scenario.id)")
        }
        for constant in Spec.constants {
            XCTAssertTrue(text.contains("`\(constant.name)`"), "the decision does not list \(constant.name)")
        }
    }

    func testDeterministicAndCodable() throws {
        for item in Spec.standardAuditCases {
            XCTAssertEqual(Engine.evaluate(item.input), Engine.evaluate(item.input))
            let data = try JSONEncoder().encode(item)
            XCTAssertEqual(try JSONDecoder().decode(TerminusTurnaroundAuditCase.self, from: data), item)
            let result = Engine.evaluate(item.input)
            let back = try JSONDecoder().decode(TurnaroundDecisionResult.self, from: JSONEncoder().encode(result))
            XCTAssertEqual(back, result)
        }
    }
}
