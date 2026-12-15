import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1509: the coast datum, underpass clearance and flood rules,
/// pier avoidance and merging, the terminal handoff index, and the 16
/// standard cases against the Python checker's digests.
final class Map3DCoastUnderpassElevationTests: XCTestCase {
    typealias R = Map3DCoastUnderpassRegistry
    typealias E = Map3DCoastUnderpassEngine

    // MARK: Registry

    func testRegistryConstantsMatchTheirTableAndExactSums() {
        let values: [String: Int] = [
            "seaDatumMM": R.seaDatumMM, "tideBandMM": R.tideBandMM, "coastalFreeboardMM": R.coastalFreeboardMM,
            "shoreFaultThresholdMM": R.shoreFaultThresholdMM, "closedWaterMaxCells": R.closedWaterMaxCells,
            "arterialClearanceMM": R.arterialClearanceMM, "urbanClearanceMM": R.urbanClearanceMM, "lightClearanceMM": R.lightClearanceMM,
            "deckSlabMM": R.deckSlabMM, "pavementMM": R.pavementMM, "maxMotorRampPermille": R.maxMotorRampPermille,
            "maxLightRampPermille": R.maxLightRampPermille, "carriagewayClearanceMM": R.carriagewayClearanceMM,
            "maxSlidePermille": R.maxSlidePermille, "slideStepMM": R.slideStepMM, "hammerheadReachMM": R.hammerheadReachMM,
            "portalHalfReachMM": R.portalHalfReachMM, "portalLegHalfMM": R.portalLegHalfMM, "mergeWindowMinMM": R.mergeWindowMinMM,
            "mergeWindowMaxMM": R.mergeWindowMaxMM, "mergeParallelPermille": R.mergeParallelPermille,
            "deadEndOverrunMarginMM": R.deadEndOverrunMarginMM, "throughOverrunMarginMM": R.throughOverrunMarginMM,
            "arterialStackMM": R.arterialStackMM, "urbanStackMM": R.urbanStackMM, "lightStackMM": R.lightStackMM,
            "portalMaxSpanMM": R.portalMaxSpanMM, "floodSafetyLineAboveWaterMM": R.floodSafetyLineAboveWaterMM,
        ]
        XCTAssertEqual(R.constants.count, values.count)
        XCTAssertEqual(Set(R.constants.map(\.key)).count, R.constants.count)
        for constant in R.constants {
            XCTAssertEqual(values[constant.key], constant.value, constant.key)
        }
        XCTAssertEqual(R.arterialStackMM, E.requiredStackMM(.arterial))
        XCTAssertEqual(R.urbanStackMM, E.requiredStackMM(.urban))
        XCTAssertEqual(R.lightStackMM, E.requiredStackMM(.light))
        XCTAssertEqual(R.portalMaxSpanMM, 2 * R.portalHalfReachMM)
        XCTAssertEqual(R.floodSafetyLineAboveWaterMM, R.tideBandMM + R.coastalFreeboardMM)
        for constant in R.constants where constant.basis == .exactMath {
            XCTAssertTrue(constant.key.hasSuffix("MM"), constant.key)
        }
        XCTAssertEqual(R.constant("coastalFreeboardMM")?.basis, .gameDefault)
        XCTAssertEqual(R.constant("tideBandMM")?.basis, .inheritedDecision)
        XCTAssertNil(R.constant("missing"))
    }

    func testScenariosCoverEveryCaseOnceInThreeRegions() {
        XCTAssertEqual(R.scenarios.count, 12)
        XCTAssertEqual(R.cases.count, 16)
        XCTAssertEqual(Set(R.scenarios.map(\.id)).count, 12)
        XCTAssertEqual(Set(R.scenarios.map(\.region)), Set(Map3DCoastUnderpassRegion.allCases))
        XCTAssertEqual(R.cases.map(\.id), (1...16).map { String(format: "CU%02d", $0) })
        XCTAssertEqual(R.scenarios.flatMap(\.caseIDs).sorted(), R.cases.map(\.id))
        for standard in R.cases {
            let owner = R.scenarios.first { $0.id == standard.scenarioID }
            XCTAssertEqual(owner?.caseIDs.contains(standard.id), true, standard.id)
        }
    }

    func testRegistryRoundTripsThroughCodable() throws {
        let data = try JSONEncoder().encode(R.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DCoastUnderpassCase].self, from: data), R.cases)
        let scenarios = try JSONEncoder().encode(R.scenarios)
        XCTAssertEqual(try JSONDecoder().decode([Map3DCoastUnderpassScenario].self, from: scenarios), R.scenarios)
    }

    // MARK: Coast datum

    func testOpenWaterSnapsToTheSeaWithinTheOneMetreTideBand() {
        for kind in [Map3DCoastWaterKind.openSea, .tidalEstuary, .river] {
            let atBand = E.coastalDatum(Map3DCoastWaterSample(kind: kind, rawLevelMM: 1_000, shoreCornersMM: []))
            XCTAssertEqual(atBand.levelMM, 0)
            XCTAssertTrue(atBand.tideSnapped)
            let above = E.coastalDatum(Map3DCoastWaterSample(kind: kind, rawLevelMM: 1_001, shoreCornersMM: []))
            XCTAssertEqual(above.levelMM, 1_001)
            XCTAssertFalse(above.tideSnapped)
            XCTAssertEqual(E.coastalDatum(Map3DCoastWaterSample(kind: kind, rawLevelMM: -2_000, shoreCornersMM: [])).levelMM, 0)
        }
    }

    func testClosedLakeDropsCornersMoreThanThirtyMetresBelowTheMedian() {
        // Lower median 100_000: 70_000 is exactly 30 m below and stays, 69_999 is a hole.
        let lake = E.coastalDatum(Map3DCoastWaterSample(kind: .closedLake, rawLevelMM: 0,
                                                        shoreCornersMM: [100_000, 101_000, 70_000, 69_999, 102_000]))
        XCTAssertEqual(lake.levelMM, 70_000)
        XCTAssertEqual(lake.faultCornersDropped, 1)
        let tight = E.coastalDatum(Map3DCoastWaterSample(kind: .closedLake, rawLevelMM: 0,
                                                         shoreCornersMM: [100_000, 101_000, 70_001, 102_000]))
        XCTAssertEqual(tight.levelMM, 70_001)
        XCTAssertEqual(tight.faultCornersDropped, 0)
    }

    func testClosedLakeNeverLiesBelowTheSeaAndNeedsAShore() {
        let lagoon = E.coastalDatum(Map3DCoastWaterSample(kind: .closedLake, rawLevelMM: 0, shoreCornersMM: [-500, -300, -200]))
        XCTAssertEqual(lagoon.levelMM, R.seaDatumMM)
        XCTAssertTrue(lagoon.clampedToSea)
        let empty = E.coastalDatum(Map3DCoastWaterSample(kind: .closedLake, rawLevelMM: 0, shoreCornersMM: []))
        XCTAssertEqual(empty.issues, [.emptyShore])
    }

    // MARK: Underpasses

    private func underpass(_ roadClass: Map3DUnderpassRoadClass, headroom: Int, water: Int? = nil, gate: Bool = false, crest: Int = 0,
                           ramp: Map3DUnderpassRamp = Map3DUnderpassRamp(runMM: 60_000, dropMM: 3_000), floor: Int = -5_000) -> Map3DUnderpassResult {
        let top = floor + R.pavementMM + headroom + R.deckSlabMM
        return E.validateUnderpass(Map3DUnderpassInput(roadClass: roadClass, floorMM: floor, overheadTopMM: top, ramps: [ramp],
                                                       localWaterLevelMM: water, hasFloodGateAndPump: gate, floodGateCrestMM: crest))
    }

    func testUnderpassClearanceThresholdsByRoadClass() {
        for (roadClass, clearance) in [(Map3DUnderpassRoadClass.arterial, 4_700), (.urban, 4_500), (.light, 3_000)] {
            XCTAssertEqual(underpass(roadClass, headroom: clearance).issues, [], "\(roadClass)")
            XCTAssertEqual(underpass(roadClass, headroom: clearance - 1).issues, [.clearanceConflict], "\(roadClass)")
            XCTAssertEqual(underpass(roadClass, headroom: clearance).headroomMM, clearance)
        }
    }

    func testFloodLineNeedsAGateAndPumpWithFreeboard() {
        // Floor just below water + tide band: needs protection.
        XCTAssertEqual(underpass(.urban, headroom: 4_500, water: 0, floor: 999).issues, [.floodRiskUnprotected])
        XCTAssertEqual(underpass(.urban, headroom: 4_500, water: 0, floor: 1_000).issues, [])
        XCTAssertEqual(underpass(.urban, headroom: 4_500, water: 0, gate: true, crest: 2_200, floor: -3_000).issues, [])
        XCTAssertEqual(underpass(.urban, headroom: 4_500, water: 0, gate: true, crest: 2_199, floor: -3_000).issues, [.freeboardViolation])
        XCTAssertNil(underpass(.urban, headroom: 4_500, floor: -30_000).floodLineMM)
        XCTAssertEqual(underpass(.urban, headroom: 4_500, water: 2_000, gate: true, crest: 4_200).floodLineMM, 3_000)
    }

    func testRampGradeIsRoundedUpAndLimitedByClass() {
        XCTAssertEqual(underpass(.arterial, headroom: 4_700, ramp: Map3DUnderpassRamp(runMM: 60_000, dropMM: 4_800)).issues, [])
        let over = underpass(.arterial, headroom: 4_700, ramp: Map3DUnderpassRamp(runMM: 60_000, dropMM: 4_801))
        XCTAssertEqual(over.steepestRampPermille, 81)
        XCTAssertEqual(over.issues, [.rampTooSteep])
        XCTAssertEqual(underpass(.light, headroom: 3_000, ramp: Map3DUnderpassRamp(runMM: 10_000, dropMM: 1_200)).issues, [])
        XCTAssertEqual(underpass(.light, headroom: 3_000, ramp: Map3DUnderpassRamp(runMM: 10_000, dropMM: 1_201)).issues, [.rampTooSteep])
        XCTAssertEqual(underpass(.urban, headroom: 4_500, ramp: Map3DUnderpassRamp(runMM: 0, dropMM: 1)).issues, [.invalidGeometry])
    }

    // MARK: Piers

    private func pier(left: Int, right: Int, slide: Int? = nil, span: Int = 30_000) -> Map3DPierAvoidanceResult {
        E.classifyPier(Map3DPierAvoidanceInput(footHalfAcrossMM: 1_000, roadLeftMM: left, roadRightMM: right, spanMM: span, alongClearSlideMM: slide))
    }

    func testCarriagewayClearanceBoundaryIsOneHundredMillimetres() {
        let clear = pier(left: 1_100, right: 8_000)
        XCTAssertEqual(clear.intrusionMM, 0)
        XCTAssertEqual(clear.strategy, .keepInPlace)
        let touching = pier(left: 1_099, right: 8_000)
        XCTAssertEqual(touching.intrusionMM, 1)
        XCTAssertNotEqual(touching.strategy, .keepInPlace)
    }

    func testSlideIsWholeStepsWithinThreeTenthsOfASpan() {
        // 0.3 of a 30 m span is 9 m; 8_001 mm rounds up to 9 whole steps and fits.
        let slid = pier(left: -50_000, right: 50_000, slide: 8_001)
        XCTAssertEqual(slid.strategy, .slideAlongSpan)
        XCTAssertEqual(slid.slideMM, 9_000)
        XCTAssertEqual(pier(left: -50_000, right: 50_000, slide: 9_000).strategy, .slideAlongSpan)
        // 9_001 mm rounds up to 10 steps, past 0.3 of the span; a crossing road leaves no side or portal.
        XCTAssertEqual(pier(left: -50_000, right: 50_000, slide: 9_001).strategy, .collisionBlocked)
        XCTAssertEqual(pier(left: -50_000, right: 50_000, slide: 0, span: 0).strategy, .collisionBlocked)
    }

    func testHammerheadThenPortalThenBlocked() {
        let aside = pier(left: -1_900, right: 5_000)
        XCTAssertEqual(aside.strategy, .hammerheadAside)
        XCTAssertEqual(aside.offsetMM, 3_000)
        XCTAssertEqual(pier(left: -1_901, right: 5_000).strategy, .portalFrame)
        let portal = pier(left: -15_100, right: 15_100)
        XCTAssertEqual(portal.strategy, .portalFrame)
        XCTAssertEqual(portal.portalSpanMM, R.portalMaxSpanMM)
        XCTAssertEqual(pier(left: -15_100, right: 15_101).strategy, .collisionBlocked)
    }

    func testRoadPiersMergeOnlyInsideTheWindow() {
        func verdict(_ a: Map3DPierOwner, _ b: Map3DPierOwner, _ spacing: Int, _ parallel: Int = 1_000) -> Map3DPierMergeVerdict {
            E.mergeVerdict(Map3DPierMergeInput(firstOwner: a, secondOwner: b, lateralSpacingMM: spacing, parallelPermille: parallel))
        }
        XCTAssertEqual(verdict(.road, .road, 1_500), .merge)
        XCTAssertEqual(verdict(.road, .road, 1_499), .tooClose)
        XCTAssertEqual(verdict(.road, .road, 8_600), .merge)
        XCTAssertEqual(verdict(.road, .road, 8_601), .tooFar)
        XCTAssertEqual(verdict(.road, .road, 4_000, 900), .merge)
        XCTAssertEqual(verdict(.road, .road, 4_000, 899), .notParallel)
    }

    func testRailwayAndRoadPiersNeverMerge() {
        for spacing in [0, 1_500, 4_000, 8_600] {
            XCTAssertEqual(E.mergeVerdict(Map3DPierMergeInput(firstOwner: .railway, secondOwner: .road, lateralSpacingMM: spacing, parallelPermille: 1_000)),
                           .railwayAndRoadMergeForbidden)
            XCTAssertEqual(E.mergeVerdict(Map3DPierMergeInput(firstOwner: .road, secondOwner: .railway, lateralSpacingMM: spacing, parallelPermille: 1_000)),
                           .railwayAndRoadMergeForbidden)
        }
        XCTAssertEqual(E.mergeVerdict(Map3DPierMergeInput(firstOwner: .railway, secondOwner: .railway, lateralSpacingMM: 4_000, parallelPermille: 1_000)),
                       .railwayPairDeferredToDecision1417)
    }

    // MARK: Terminal handoff index

    private func entry(_ station: String, _ direction: Map3DTerminalEntryDirection, _ edge: Int, kind: Map3DTerminalTrackKind = .deadEndTerminus,
                       bidirectional: Bool = true, turnback: Bool = true, lock: Int = 1, effective: Int = 160_000, overrun: Int = 10_000,
                       consist: Int = 150_000) -> Map3DTerminalHandoffEntry {
        Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: station, entryDirection: direction, trackEdgeID: edge), trackKind: kind,
                                  isBidirectionalTrack: bidirectional, supportsBidirectionalTurnback: turnback, throatLockGroupID: lock,
                                  effectiveLengthMM: effective, overrunMarginMM: overrun, plannedConsistLengthMM: consist)
    }

    func testIndexLooksUpByCompositeKey() {
        let rows = (1...500).map { entry("s\($0 % 25)", $0 % 2 == 0 ? .upbound : .downbound, $0) }
        let built = Map3DTerminalHandoffIndex.build(rows)
        XCTAssertEqual(built.findings, [])
        XCTAssertEqual(built.index.count, 500)
        XCTAssertEqual(built.index.sortedKeys, rows.map(\.key).sorted())
        let key = Map3DTerminalHandoffKey(stationID: "s7", entryDirection: .downbound, trackEdgeID: 257)
        XCTAssertEqual(built.index.lookupTerminalHandoff(key, trainLengthMM: 160_000), .found(rows[256]))
        XCTAssertEqual(built.index.lookupTerminalHandoff(key, trainLengthMM: 160_001), .rejected(.trainTooLongForPlatform))
        let other = Map3DTerminalHandoffKey(stationID: "s7", entryDirection: .upbound, trackEdgeID: 257)
        XCTAssertEqual(built.index.lookupTerminalHandoff(other, trainLengthMM: 1), .missing)
    }

    func testIndexRejectsDuplicatesMislabelsShortPlatformsAndMargins() {
        let findings = E.validateTerminalIndex([
            entry("a", .upbound, 1),
            entry("a", .upbound, 1, consist: 1),
            entry("a", .upbound, 2, bidirectional: false),
            entry("a", .upbound, 3, turnback: false),
            entry("a", .upbound, 4, effective: 140_000),
            entry("a", .upbound, 5, overrun: 9_999),
            entry("a", .upbound, 6, kind: .throughTerminal, overrun: 4_999),
            entry("a", .upbound, 7, kind: .throughTerminal, overrun: 5_000),
            entry("a", .upbound, 8, lock: 0),
        ])
        XCTAssertEqual(findings.map { "\($0.issue.rawValue)@\($0.key.label)" }, [
            "duplicateHandoffKey@a/upbound/1",
            "turnbackOnUnidirectionalTrack@a/upbound/2",
            "deadEndWithoutTurnback@a/upbound/3",
            "trainTooLongForPlatform@a/upbound/4",
            "insufficientOverrunMargin@a/upbound/5",
            "insufficientOverrunMargin@a/upbound/6",
            "invalidThroatLockGroup@a/upbound/8",
        ])
    }

    // MARK: Standard cases

    func testStandardCasesMatchTheirExpectedDigests() {
        XCTAssertEqual(E.mismatchedCases(), [])
        for standard in R.cases {
            XCTAssertEqual(E.digest(standard), standard.expected, standard.id)
        }
    }

    func testStandardCasesMatchThePythonCheckerVerbatim() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tool = root.appendingPathComponent("tools/map3d-preview/coast_underpass_elevation_audit.py")
        let text = try String(contentsOf: tool, encoding: .utf8)
        guard let start = text.range(of: "EXPECTED_DIGESTS = (\n"), let end = text.range(of: "\n)\n", range: start.upperBound..<text.endIndex) else {
            return XCTFail("EXPECTED_DIGESTS not found in the checker")
        }
        let python = text[start.upperBound..<end.lowerBound].split(separator: "\n").map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return String(trimmed.dropFirst().dropLast(2))
        }
        XCTAssertEqual(python, R.cases.map(E.digest))
    }
}
