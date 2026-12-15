import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1545 (OVERTAKE-LOOP-PRIORITY-SPEC): verifies the 12 real-world
/// Japan/Taiwan scenarios, 16 canonical audit cases, freight siding length
/// guard, double-island cross-platform timed transfer floor, escape-vs-refuge
/// boundary, heavy-freight continuous climb bonus, and pocket-siding /
/// emergency-main-track anti-deadlock guards.
final class OvertakeLoopPriorityTests: XCTestCase {
    private typealias Spec = OvertakeLoopPrioritySpec
    private typealias Engine = OvertakeLoopPriorityEngine

    /// Pinned 64-bit FNV-1a digest of the 16 canonical audit summaries,
    /// cross-checked by `tools/real-timetables/overtake_loop_priority_audit.py`.
    private static let pinnedDigest = "8c7a68228f6825a9"

    // MARK: - Registry & Standard Audit Suite

    func testSpecRegistryCountsAndUniqueness() {
        XCTAssertEqual(Spec.decisionNumber, 1545)
        XCTAssertEqual(Spec.formulaVersion, "overtake-loop-priority-v1")
        XCTAssertEqual(Spec.standardScenarios.count, 12)
        XCTAssertEqual(Set(Spec.standardScenarios.map(\.id)).count, 12)
        XCTAssertEqual(Spec.standardAuditCases.count, 16)
        XCTAssertEqual(Set(Spec.standardAuditCases.map(\.id)).count, 16)

        let scenarioIDs = Set(Spec.standardScenarios.map(\.id))
        let referencedCaseIDs = Spec.standardScenarios.flatMap(\.caseIDs)
        XCTAssertEqual(Set(referencedCaseIDs), Set(Spec.standardAuditCases.map(\.id)))
        XCTAssertEqual(referencedCaseIDs.count, 16)

        for auditCase in Spec.standardAuditCases {
            XCTAssertTrue(scenarioIDs.contains(auditCase.scenarioID), "Unknown scenario \(auditCase.scenarioID)")
            XCTAssertEqual(auditCase.id, auditCase.input.caseID)
        }
    }

    func testPendingAssumptionsSeparateExactMathAndGameDefault() {
        let exact = Spec.pendingAssumptions.filter { $0.provenance == .exactMath }
        let defaults = Spec.pendingAssumptions.filter { $0.provenance == .gameDefault }

        XCTAssertEqual(exact.count, 5)
        XCTAssertEqual(defaults.count, 10)
        XCTAssertEqual(Set(Spec.pendingAssumptions.map(\.id)).count, Spec.pendingAssumptions.count)

        let defaultIDs = Set(defaults.map(\.id))
        XCTAssertTrue(defaultIDs.contains("default.timedTransferWindowSec"))
        XCTAssertTrue(defaultIDs.contains("default.heavyFreightClimbPriorityBonusSec"))
        XCTAssertTrue(defaultIDs.contains("default.pocketSidingLockoutThresholdPermille"))
        XCTAssertTrue(defaultIDs.contains("default.minEmergencyMainTracks"))
        XCTAssertTrue(defaultIDs.contains("default.passAheadMarginSec"))
    }

    func testAllSixteenStandardAuditCasesAndPinnedDigest() {
        let report = Engine.auditStandardCases()
        XCTAssertEqual(report.totalCases, 16)
        XCTAssertEqual(report.passedCases, 16)
        XCTAssertTrue(report.mismatches.isEmpty, "Mismatches: \(report.mismatches)")
        XCTAssertTrue(report.isAllPassed)
        XCTAssertEqual(report.digestHex, Self.pinnedDigest)
    }

    // MARK: - Rule 1: Escape vs Refuge Kinematics & Heavy Freight Climb Bonus

    func testEscapeVsRefugeExactBoundaryAtPassAheadMargin() {
        let base = try! XCTUnwrap(Spec.standardAuditCases.first { $0.id == "C04" }?.input)
        // C04 has lead 360 -> margin 30 (< 45) -> refuge
        let below = Engine.evaluate(base)
        XCTAssertEqual(below.statusCode, .okPassThroughRefuge)
        XCTAssertEqual(below.selectedAction, .passThroughRefuge)
        XCTAssertEqual(below.expressClearMarginSec, 30)
        XCTAssertEqual(below.slowExtraHoldSec, 420)

        // Lead 374 -> margin 44 (< 45) -> still refuge
        let justBelow = Engine.evaluate(replacingLead(base, leadSec: 374))
        XCTAssertEqual(justBelow.statusCode, .okPassThroughRefuge)
        XCTAssertEqual(justBelow.expressClearMarginSec, 44)

        // Lead 375 -> margin 45 (== 45) -> escape permitted
        let exactBoundary = Engine.evaluate(replacingLead(base, leadSec: 375))
        XCTAssertEqual(exactBoundary.statusCode, .okEscapeAhead)
        XCTAssertEqual(exactBoundary.selectedAction, .escapeToNextRefuge)
        XCTAssertEqual(exactBoundary.expressClearMarginSec, 45)
        XCTAssertEqual(exactBoundary.slowExtraHoldSec, 0)
    }

    func testHeavyFreightClimbPriorityNeverOverridesNegativeClearanceMargin() {
        let climbFreight = try! XCTUnwrap(Spec.standardAuditCases.first { $0.id == "C10" }?.input)
        // Margin = +5 -> exact lowered threshold (45 - 40 = 5) -> escapes
        let atFive = Engine.evaluate(replacingLead(climbFreight, leadSec: 385))
        XCTAssertEqual(atFive.statusCode, .okEscapeAhead)
        XCTAssertEqual(atFive.expressClearMarginSec, 5)
        XCTAssertEqual(atFive.flags, [.heavyFreightClimbPriorityApplied])

        // Margin = +4 (< 5) -> must refuge even with climb bonus
        let atFour = Engine.evaluate(replacingLead(climbFreight, leadSec: 384))
        XCTAssertEqual(atFour.statusCode, .okPassThroughRefuge)
        XCTAssertEqual(atFour.expressClearMarginSec, 4)
        XCTAssertEqual(atFour.flags, [.heavyFreightClimbPriorityApplied])

        // Margin = -1 (< 0) -> hard block safety forbids escape even if passAheadMarginSec == 20
        let negative = Engine.evaluate(
            OvertakeEvaluationInput(
                caseID: "NEG-CLIMB",
                corridorName: climbFreight.corridorName,
                slowTrainClass: .freightHeavy,
                expressTrainClass: climbFreight.expressTrainClass,
                slowTrainLengthM: climbFreight.slowTrainLengthM,
                distanceToNextRefugeM: climbFreight.distanceToNextRefugeM,
                slowRunToNextRefugeSec: climbFreight.slowRunToNextRefugeSec,
                expressRunToNextRefugeSec: climbFreight.expressRunToNextRefugeSec,
                slowAvgSpeedKmh: climbFreight.slowAvgSpeedKmh,
                expressAvgSpeedKmh: climbFreight.expressAvgSpeedKmh,
                currentLeadSec: 379,
                minHeadwaySec: climbFreight.minHeadwaySec,
                passAheadMarginSec: 20,
                switchClearanceSec: climbFreight.switchClearanceSec,
                slowScheduledDwellSec: 0,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 20,
                climbLengthM: 5_000,
                currentStation: climbFreight.currentStation,
                nextRefugeStation: nil
            )
        )
        XCTAssertEqual(negative.statusCode, .okPassThroughRefuge)
        XCTAssertEqual(negative.expressClearMarginSec, -1)
        XCTAssertTrue(negative.flags.contains(.heavyFreightClimbPriorityApplied))
    }

    func testIntegerCeilingSpeedDerivationExactness() {
        XCTAssertEqual(Engine.derivedRunTimeSec(distanceM: 5_500, speedKmh: 64), 310)
        XCTAssertEqual(Engine.derivedRunTimeSec(distanceM: 5_500, speedKmh: 95), 209)
        XCTAssertEqual(Engine.derivedRunTimeSec(distanceM: 6_000, speedKmh: 60), 360)
        XCTAssertEqual(Engine.derivedRunTimeSec(distanceM: 1_000, speedKmh: 100), 36)
        // 1001 m at 100 km/h = 36.036 s -> exact integer ceiling = 37 s
        XCTAssertEqual(Engine.derivedRunTimeSec(distanceM: 1_001, speedKmh: 100), 37)
    }

    // MARK: - Rule 2: Cross-Platform Timed Transfer Guarantee & Degradation

    func testTimedTransferEnforcesMinimumWindowAndDegradesWhenBroken() {
        let shulin = try! XCTUnwrap(Spec.standardAuditCases.first { $0.id == "C07" }?.input)
        let ok = Engine.evaluate(shulin)
        XCTAssertEqual(ok.statusCode, .okTimedTransferRefuge)
        XCTAssertEqual(ok.selectedAction, .timedTransferRefuge)
        // lead 50 + timedTransferWindowSec 90 = 140 > (50 + 20) + 60 = 130
        XCTAssertEqual(ok.slowExtraHoldSec, 140)
        XCTAssertEqual(ok.flags, [.crossPlatformTransferGuaranteed])

        // If express passes nonstop, timed transfer degrades to pass-through refuge.
        let nonstop = OvertakeEvaluationInput(
            caseID: "NONSTOP-BREAK",
            corridorName: shulin.corridorName,
            slowTrainClass: .local,
            expressTrainClass: .limitedExpress,
            slowTrainLengthM: shulin.slowTrainLengthM,
            distanceToNextRefugeM: shulin.distanceToNextRefugeM,
            slowRunToNextRefugeSec: shulin.slowRunToNextRefugeSec,
            expressRunToNextRefugeSec: shulin.expressRunToNextRefugeSec,
            slowAvgSpeedKmh: shulin.slowAvgSpeedKmh,
            expressAvgSpeedKmh: shulin.expressAvgSpeedKmh,
            currentLeadSec: shulin.currentLeadSec,
            minHeadwaySec: shulin.minHeadwaySec,
            passAheadMarginSec: shulin.passAheadMarginSec,
            switchClearanceSec: shulin.switchClearanceSec,
            slowScheduledDwellSec: shulin.slowScheduledDwellSec,
            expressStopsAtCurrentStation: false,
            expressDwellAtCurrentStationSec: 0,
            requestTimedTransfer: true,
            climbGradePermille: 0,
            climbLengthM: 0,
            currentStation: shulin.currentStation,
            nextRefugeStation: nil
        )
        let degraded = Engine.evaluate(nonstop)
        XCTAssertEqual(degraded.statusCode, .degradedTransferBrokenToPassRefuge)
        XCTAssertEqual(degraded.selectedAction, .passThroughRefuge)
        XCTAssertEqual(degraded.slowExtraHoldSec, 110)
        XCTAssertEqual(degraded.flags, [.timedTransferBroken])

        // Freight train cannot execute passenger cross-platform timed transfer.
        let freightTransfer = OvertakeEvaluationInput(
            caseID: "FREIGHT-NO-XFER",
            corridorName: shulin.corridorName,
            slowTrainClass: .freightLight,
            expressTrainClass: .limitedExpress,
            slowTrainLengthM: 200,
            distanceToNextRefugeM: shulin.distanceToNextRefugeM,
            slowRunToNextRefugeSec: shulin.slowRunToNextRefugeSec,
            expressRunToNextRefugeSec: shulin.expressRunToNextRefugeSec,
            slowAvgSpeedKmh: shulin.slowAvgSpeedKmh,
            expressAvgSpeedKmh: shulin.expressAvgSpeedKmh,
            currentLeadSec: 50,
            minHeadwaySec: 150,
            passAheadMarginSec: 45,
            switchClearanceSec: 30,
            slowScheduledDwellSec: 0,
            expressStopsAtCurrentStation: true,
            expressDwellAtCurrentStationSec: 20,
            requestTimedTransfer: true,
            climbGradePermille: 0,
            climbLengthM: 0,
            currentStation: shulin.currentStation,
            nextRefugeStation: nil
        )
        let freightResult = Engine.evaluate(freightTransfer)
        XCTAssertEqual(freightResult.statusCode, .degradedTransferBrokenToPassRefuge)
        XCTAssertEqual(freightResult.flags, [.timedTransferBroken])
    }

    // MARK: - Rule 3: Freight Siding Length Guard & Anti-Deadlock Protection

    func testFreightLengthExactFitVsOneMeterOverflow() {
        let chongde = try! XCTUnwrap(Spec.standardAuditCases.first { $0.id == "C08" }?.input)
        // Exact fit: 260 m consist into 260 m siding -> accepted!
        let exactFit = OvertakeEvaluationInput(
            caseID: "EXACT-260",
            corridorName: chongde.corridorName,
            slowTrainClass: .freightHeavy,
            expressTrainClass: chongde.expressTrainClass,
            slowTrainLengthM: 260,
            distanceToNextRefugeM: chongde.distanceToNextRefugeM,
            slowRunToNextRefugeSec: chongde.slowRunToNextRefugeSec,
            expressRunToNextRefugeSec: chongde.expressRunToNextRefugeSec,
            slowAvgSpeedKmh: chongde.slowAvgSpeedKmh,
            expressAvgSpeedKmh: chongde.expressAvgSpeedKmh,
            currentLeadSec: chongde.currentLeadSec,
            minHeadwaySec: chongde.minHeadwaySec,
            passAheadMarginSec: chongde.passAheadMarginSec,
            switchClearanceSec: chongde.switchClearanceSec,
            slowScheduledDwellSec: 0,
            expressStopsAtCurrentStation: false,
            expressDwellAtCurrentStationSec: 0,
            requestTimedTransfer: false,
            climbGradePermille: 0,
            climbLengthM: 0,
            currentStation: chongde.currentStation,
            nextRefugeStation: chongde.nextRefugeStation
        )
        let fitResult = Engine.evaluate(exactFit)
        XCTAssertEqual(fitResult.statusCode, .okPassThroughRefuge)
        XCTAssertEqual(fitResult.selectedAction, .passThroughRefuge)

        // One meter overflow: 261 m consist into 260 m siding -> skips to Heping 460 m!
        let overflow = OvertakeEvaluationInput(
            caseID: "OVER-261",
            corridorName: chongde.corridorName,
            slowTrainClass: .freightHeavy,
            expressTrainClass: chongde.expressTrainClass,
            slowTrainLengthM: 261,
            distanceToNextRefugeM: chongde.distanceToNextRefugeM,
            slowRunToNextRefugeSec: chongde.slowRunToNextRefugeSec,
            expressRunToNextRefugeSec: chongde.expressRunToNextRefugeSec,
            slowAvgSpeedKmh: chongde.slowAvgSpeedKmh,
            expressAvgSpeedKmh: chongde.expressAvgSpeedKmh,
            currentLeadSec: chongde.currentLeadSec,
            minHeadwaySec: chongde.minHeadwaySec,
            passAheadMarginSec: chongde.passAheadMarginSec,
            switchClearanceSec: chongde.switchClearanceSec,
            slowScheduledDwellSec: 0,
            expressStopsAtCurrentStation: false,
            expressDwellAtCurrentStationSec: 0,
            requestTimedTransfer: false,
            climbGradePermille: 0,
            climbLengthM: 0,
            currentStation: chongde.currentStation,
            nextRefugeStation: chongde.nextRefugeStation
        )
        let overResult = Engine.evaluate(overflow)
        XCTAssertEqual(overResult.statusCode, .okSkipShortSidingToNext)
        XCTAssertEqual(overResult.selectedAction, .skipToNextLongSiding)
        XCTAssertTrue(overResult.flags.contains(.sidingLengthExceeded))
        XCTAssertTrue(overResult.flags.contains(.skipShortSidingToFarStation))
    }

    func testPocketSidingLockoutAndEmergencyMainTrackAndExcessiveHoldWarning() {
        let pocketCase = try! XCTUnwrap(Spec.standardAuditCases.first { $0.id == "C12" }?.input)
        // Partially occupied pocket siding (1/2 = 500 permille < 1000) still accepts refuge.
        let halfFullStation = StationRefugeProfile(
            stationID: pocketCase.currentStation.stationID,
            stationName: pocketCase.currentStation.stationName,
            totalTracks: 4,
            mainTracks: 2,
            occupiedMainTracks: 0,
            sidingTracks: 2,
            occupiedSidingTracks: 1,
            sidingEffectiveLengthM: 220,
            isDoubleIslandPlatform: false,
            isPocketSiding: true
        )
        XCTAssertEqual(Engine.sidingOccupancyPermille(for: halfFullStation), 500)
        XCTAssertTrue(Engine.canStationAcceptSidingRefuge(station: halfFullStation, trainLengthM: 160))

        // Full pocket siding (2/2 = 1000 permille) triggers deadlock guard.
        let fullResult = Engine.evaluate(pocketCase)
        XCTAssertEqual(fullResult.statusCode, .okUpstreamHoldDeadlockGuard)
        XCTAssertEqual(fullResult.selectedAction, .holdAtUpstreamStation)
        XCTAssertEqual(fullResult.flags, [.sidingFullLockout, .pocketSidingBlocked])

        // Excessive hold (> 600 s) on a long-spacing corridor emits excessiveHoldWarning.
        let longSpacingPocket = OvertakeEvaluationInput(
            caseID: "LONG-HOLD-601",
            corridorName: pocketCase.corridorName,
            slowTrainClass: .local,
            expressTrainClass: .limitedExpress,
            slowTrainLengthM: 160,
            distanceToNextRefugeM: 18_000,
            slowRunToNextRefugeSec: 1_200,
            expressRunToNextRefugeSec: 600,
            slowAvgSpeedKmh: 54,
            expressAvgSpeedKmh: 108,
            currentLeadSec: 541,
            minHeadwaySec: 120,
            passAheadMarginSec: 45,
            switchClearanceSec: 30,
            slowScheduledDwellSec: 30,
            expressStopsAtCurrentStation: false,
            expressDwellAtCurrentStationSec: 0,
            requestTimedTransfer: false,
            climbGradePermille: 0,
            climbLengthM: 0,
            currentStation: pocketCase.currentStation,
            nextRefugeStation: nil
        )
        let exactCap = Engine.evaluate(replacingLead(longSpacingPocket, leadSec: 540))
        XCTAssertEqual(exactCap.statusCode, .okUpstreamHoldDeadlockGuard)
        XCTAssertEqual(exactCap.slowExtraHoldSec, 600)
        XCTAssertFalse(exactCap.flags.contains(.excessiveHoldWarning))

        let overCap = Engine.evaluate(longSpacingPocket)
        XCTAssertEqual(overCap.statusCode, .okUpstreamHoldDeadlockGuard)
        XCTAssertEqual(overCap.slowExtraHoldSec, 601)
        XCTAssertTrue(overCap.flags.contains(.excessiveHoldWarning))

        // Emergency main track violation (0 free main tracks).
        let congested = try! XCTUnwrap(Spec.standardAuditCases.first { $0.id == "C14" }?.input)
        let congestedResult = Engine.evaluate(congested)
        XCTAssertEqual(congestedResult.statusCode, .rejectedNoEmergencyMainTrack)
        XCTAssertEqual(congestedResult.flags, [.emergencyMainTrackViolated])
    }

    func testInvalidStationTopologyAndParametersRejectedDeterministically() {
        let base = try! XCTUnwrap(Spec.standardAuditCases.first { $0.id == "C03" }?.input)
        // Mismatched totalTracks != mainTracks + sidingTracks
        let brokenStation = StationRefugeProfile(
            stationID: "BROKEN",
            stationName: "異常配線",
            totalTracks: 5,
            mainTracks: 2,
            occupiedMainTracks: 0,
            sidingTracks: 2,
            occupiedSidingTracks: 0,
            sidingEffectiveLengthM: 260,
            isDoubleIslandPlatform: true,
            isPocketSiding: false
        )
        let invalidTopology = OvertakeEvaluationInput(
            caseID: "BAD-TOPO",
            corridorName: base.corridorName,
            slowTrainClass: .local,
            expressTrainClass: .express,
            slowTrainLengthM: 140,
            distanceToNextRefugeM: 6_000,
            slowRunToNextRefugeSec: 360,
            expressRunToNextRefugeSec: 240,
            slowAvgSpeedKmh: 60,
            expressAvgSpeedKmh: 90,
            currentLeadSec: 330,
            minHeadwaySec: 120,
            passAheadMarginSec: 45,
            switchClearanceSec: 30,
            slowScheduledDwellSec: 30,
            expressStopsAtCurrentStation: false,
            expressDwellAtCurrentStationSec: 0,
            requestTimedTransfer: false,
            climbGradePermille: 0,
            climbLengthM: 0,
            currentStation: brokenStation,
            nextRefugeStation: nil
        )
        let topoResult = Engine.evaluate(invalidTopology)
        XCTAssertEqual(topoResult.statusCode, .rejectedInvalidInput)
        XCTAssertEqual(topoResult.selectedAction, .rejectInput)
        XCTAssertEqual(topoResult.flags, [.invalidStationTopology])
    }

    // MARK: - Helpers

    private func replacingLead(_ input: OvertakeEvaluationInput, leadSec: Int) -> OvertakeEvaluationInput {
        OvertakeEvaluationInput(
            caseID: input.caseID,
            corridorName: input.corridorName,
            slowTrainClass: input.slowTrainClass,
            expressTrainClass: input.expressTrainClass,
            slowTrainLengthM: input.slowTrainLengthM,
            distanceToNextRefugeM: input.distanceToNextRefugeM,
            slowRunToNextRefugeSec: input.slowRunToNextRefugeSec,
            expressRunToNextRefugeSec: input.expressRunToNextRefugeSec,
            slowAvgSpeedKmh: input.slowAvgSpeedKmh,
            expressAvgSpeedKmh: input.expressAvgSpeedKmh,
            currentLeadSec: leadSec,
            minHeadwaySec: input.minHeadwaySec,
            passAheadMarginSec: input.passAheadMarginSec,
            switchClearanceSec: input.switchClearanceSec,
            slowScheduledDwellSec: input.slowScheduledDwellSec,
            expressStopsAtCurrentStation: input.expressStopsAtCurrentStation,
            expressDwellAtCurrentStationSec: input.expressDwellAtCurrentStationSec,
            requestTimedTransfer: input.requestTimedTransfer,
            climbGradePermille: input.climbGradePermille,
            climbLengthM: input.climbLengthM,
            currentStation: input.currentStation,
            nextRefugeStation: input.nextRefugeStation
        )
    }
}
