import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1530: viaduct noise barriers, tunnel micro-pressure wave hoods
/// and catenary mast spacing (Map3DViaductBarrierCatenarySpec.swift and
/// Map3DViaductBarrierCatenaryEngine.swift).
final class Map3DViaductBarrierCatenaryTests: XCTestCase {
    private typealias Registry = Map3DViaductBarrierCatenaryRegistry

    /// The sixteen outputs exactly as decision 1530's table and the audit
    /// tool (tools/map3d-preview/viaduct_barrier_catenary_audit.py) hold them.
    private static let pythonOutputs: [String: String] = [
        "C01": "barrier(L=semiEnclosedHood360cm@360cm/clr450/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(n/a) ; catenary(portalGantry,span=55m,sag=0cm,masts=21,posts=42,anchors=none)",
        "C02": "barrier(L=absorptiveWall240cm@240cm/clr330/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(len=34m,table=34m,want=34m,why=fit) ; catenary(portalGantry,span=55m,sag=0cm,masts=11,posts=22,anchors=none)",
        "C03": "barrier(n/a) ; hood(len=0m,table=0m,want=0m,why=notRequired) ; catenary(thirdRail,masts=0,posts=0,anchors=none)",
        "C04": "barrier(n/a) ; hood(len=0m,table=0m,want=0m,why=notRequired) ; catenary(cantileverSingle,span=25m,sag=27cm,masts=13,posts=13,anchors=none)",
        "C05": "barrier(L=lowParapet110cm@110cm/clr280/matrix+steelTruss,R=lowParapet110cm@110cm/clr280/matrix+steelTruss) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=9,posts=18,anchors=none)",
        "C06": "barrier(n/a) ; hood(len=0m,table=22m,want=22m,why=turnoutThroat) ; catenary(portalGantry,span=55m,sag=0cm,masts=7,posts=14,anchors=none)",
        "C07": "barrier(n/a) ; hood(len=12m,table=22m,want=22m,why=turnoutThroat) ; catenary(portalGantry,span=55m,sag=0cm,masts=7,posts=14,anchors=none)",
        "C08": "barrier(L=absorptiveWall240cm@240cm/clr280/matrix+airportCap,R=absorptiveWall240cm@240cm/clr280/matrix) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=11,posts=22,anchors=none)",
        "C09": "barrier(L=none@0cm/clr280/matrix+airportCap,R=none@0cm/clr280/matrix+airportCap) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=11,posts=22,anchors=none)",
        "C10": "barrier(n/a) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=22,posts=44,anchors=480m/520m)",
        "C11": "barrier(L=fullAcousticTube@820cm/clr530/fullTube,R=fullAcousticTube@820cm/clr530/fullTube) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=27cm,masts=13,posts=26,anchors=none)",
        "C12": "barrier(L=absorptiveWall240cm@240cm/clr250/matrix,R=absorptiveWall240cm@240cm/clr250/matrix) ; hood(n/a) ; catenary(portalGantry,span=35m,sag=26cm,masts=21,posts=42,anchors=none)",
        "C13": "barrier(n/a) ; hood(n/a) ; catenary(radiusTooTight,R=250m,sag25=32cm,masts=0)",
        "C14": "barrier(n/a) ; hood(n/a) ; catenary(cantileverSingle,span=25m,sag=30cm,masts=9,posts=9,anchors=none)",
        "C15": "barrier(L=absorptiveWall240cm@240cm/clr330/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(len=22m,table=22m,want=22m,why=fit) ; catenary(portalGantry,span=55m,sag=0cm,masts=11,posts=22,anchors=none)",
        "C16": "barrier(n/a) ; hood(len=12m,table=34m,want=22m,why=platformEnd) ; catenary(portalGantry,span=55m,sag=0cm,masts=5,posts=10,anchors=none)",
    ]

    private func catenary(
        _ lineClass: VBCLineClass = .elevatedTrunk, traction: VBCTraction = .overheadCatenary, tracks: Int = 2,
        radius: Int = 0, length: Int = 500, neutral: VBCNeutralSection? = nil
    ) -> VBCCatenaryResult {
        VBCCatenaryPlanner.plan(
            lineClass: lineClass, traction: traction, tracks: tracks, radiusM: radius, sectionLengthM: length, neutral: neutral)
    }

    private func tunnel(_ length: Int, _ bed: VBCTrackBed = .slab, turnout: Int? = nil, platform: Int? = nil) -> VBCTunnelInput {
        VBCTunnelInput(tunnelLengthM: length, trackBed: bed, turnoutThroatDistanceM: turnout, platformEndDistanceM: platform)
    }

    private func sides(_ result: VBCBarrierResult) throws -> (VBCBarrierSide, VBCBarrierSide) {
        guard case let .placed(left, right) = result else {
            XCTFail("barrier refused: \(result.formatted)")
            throw CocoaError(.featureUnsupported)
        }
        return (left, right)
    }

    // MARK: - Registry

    func testConstantsAndTablesAreComplete() {
        for name in [
            "maxStaggerDevCm", "cmPerMetre", "sagittaDivisor", "portalMinTracks", "maxTracks", "conventionalMaxKmh",
            "fullTubeMinSpeedKmh", "hoodTurnoutClearM", "hoodPlatformClearM",
        ] {
            XCTAssertGreaterThan(Registry.constant(name), 0, name)
        }
        XCTAssertEqual(Registry.constant("maxStaggerDevCm"), 30)
        XCTAssertEqual(Registry.constant("cmPerMetre"), 100)
        XCTAssertEqual(Registry.constant("sagittaDivisor"), 8)
        XCTAssertEqual(Set(Registry.constants.map(\.name)).count, Registry.constants.count)
        XCTAssertEqual(Registry.barrierRules.map(\.type), VBCBarrierType.allCases)
        XCTAssertEqual(Registry.barrierRules.map(\.rank), Array(0..<5))
        let heights = Registry.barrierRules.map(\.heightCm)
        XCTAssertEqual(heights, heights.sorted())
        XCTAssertEqual(Registry.barrierRule(.lowParapet110cm)?.heightCm, 110)
        XCTAssertEqual(Registry.barrierRule(.absorptiveWall240cm)?.heightCm, 240)
        XCTAssertEqual(Registry.barrierRule(.semiEnclosedHood360cm)?.heightCm, 360)
        XCTAssertEqual(Registry.barrierMatrix.count, VBCLineClass.allCases.count * VBCSensitivity.allCases.count)
        XCTAssertFalse(Registry.barrierMatrix.contains { $0.barrier == .fullAcousticTube || $0.barrier == .none })
        XCTAssertEqual(Registry.hoodLadderM, [34, 22, 12, 0])
        XCTAssertEqual(Registry.spanLadderM, Registry.spanLadderM.sorted(by: >))
        XCTAssertEqual(Registry.lineClassRule(.elevatedTrunk)?.baseSpanM, 50)
        XCTAssertEqual(Registry.lineClassRule(.highSpeed)?.baseSpanM, 55)
        XCTAssertEqual(Registry.scenarios.map(\.id), (1...12).map { String(format: "S%02d", $0) })
        XCTAssertEqual(Registry.standardCases.map(\.id), (1...16).map { String(format: "C%02d", $0) })
    }

    func testRegistryRoundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(Registry.scenarios)
        XCTAssertEqual(try JSONDecoder().decode([VBCScenario].self, from: data), Registry.scenarios)
        let cases = try JSONEncoder().encode(Registry.standardCases)
        XCTAssertEqual(try JSONDecoder().decode([VBCStandardCase].self, from: cases), Registry.standardCases)
    }

    // MARK: - Third rail

    func testThirdRailNeverGetsAMast() {
        for tracks in [0, 1, 2, 4, 9] {
            for radius in [-5, 0, 100, 300, 5_000] {
                let neutral = VBCNeutralSection(startM: 100, endM: 120)
                let result = catenary(.urbanConventional, traction: .thirdRail, tracks: tracks, radius: radius, neutral: neutral)
                XCTAssertEqual(result.kind, .thirdRail)
                XCTAssertTrue(result.mastPositionsM.isEmpty)
                XCTAssertTrue(result.anchorsM.isEmpty)
                XCTAssertEqual(result.posts, 0)
                XCTAssertEqual(result.formatted, "catenary(thirdRail,masts=0,posts=0,anchors=none)")
            }
        }
    }

    // MARK: - Mast kind

    func testOneTrackIsCantileverAndTwoToFourArePortalGantries() {
        let single = catenary(tracks: 1)
        XCTAssertEqual(single.kind, .cantileverSingle)
        XCTAssertEqual(single.posts, single.mastPositionsM.count)
        for tracks in 2...4 {
            let gantry = catenary(tracks: tracks)
            XCTAssertEqual(gantry.kind, .portalGantry, "\(tracks)")
            XCTAssertEqual(gantry.posts, gantry.mastPositionsM.count * 2)
        }
        XCTAssertEqual(catenary(tracks: 0).formatted, "catenary(invalid,tracks=0)")
        XCTAssertEqual(catenary(tracks: 5).formatted, "catenary(invalid,tracks=5)")
        XCTAssertEqual(catenary(radius: -1).formatted, "catenary(invalid,R=-1)")
        XCTAssertEqual(catenary(length: 0).formatted, "catenary(invalid,section=0)")
        XCTAssertEqual(catenary(neutral: VBCNeutralSection(startM: 400, endM: 600)).formatted, "catenary(invalid,neutral=400-600)")
    }

    // MARK: - Curve densification

    func testSagittaFormulaIsExactCeiling() {
        XCTAssertEqual(VBCCatenaryPlanner.sagittaCm(spanM: 55, radiusM: 0), 0)
        XCTAssertEqual(VBCCatenaryPlanner.sagittaCm(spanM: 25, radiusM: 300), 27)
        XCTAssertEqual(VBCCatenaryPlanner.sagittaCm(spanM: 30, radiusM: 300), 38)
        XCTAssertEqual(VBCCatenaryPlanner.sagittaCm(spanM: 25, radiusM: 261), 30)
        XCTAssertEqual(VBCCatenaryPlanner.sagittaCm(spanM: 25, radiusM: 260), 31)
        // 100 × 40² / (8 × 500) = 40 exactly: no rounding up.
        XCTAssertEqual(VBCCatenaryPlanner.sagittaCm(spanM: 40, radiusM: 500), 40)
    }

    func testCurveSpanKeepsSagittaWithinThePantographOnEveryRadius() {
        let limit = Registry.constant("maxStaggerDevCm")
        for lineClass in VBCLineClass.allCases {
            let base = Registry.lineClassRule(lineClass)?.baseSpanM ?? 0
            var previous = 0
            for radius in stride(from: 100, through: 6_000, by: 7) {
                guard let span = VBCCatenaryPlanner.span(for: lineClass, radiusM: radius) else {
                    XCTAssertGreaterThan(VBCCatenaryPlanner.sagittaCm(spanM: 25, radiusM: radius), limit)
                    continue
                }
                XCTAssertLessThanOrEqual(VBCCatenaryPlanner.sagittaCm(spanM: span, radiusM: radius), limit)
                XCTAssertLessThanOrEqual(span, base)
                XCTAssertGreaterThanOrEqual(span, previous, "a wider curve never needs closer masts")
                previous = span
                // The next longer span on the ladder would pass the limit.
                if let longer = VBCCatenaryPlanner.ladder(for: lineClass).last(where: { $0 > span }) {
                    XCTAssertGreaterThan(VBCCatenaryPlanner.sagittaCm(spanM: longer, radiusM: radius), limit)
                }
            }
        }
        XCTAssertEqual(VBCCatenaryPlanner.span(for: .elevatedTrunk, radiusM: 0), 50)
        XCTAssertEqual(VBCCatenaryPlanner.span(for: .highSpeed, radiusM: 0), 55)
    }

    func testTaiwanEastRadius300IsDensifiedTo25Metres() {
        let result = catenary(.elevatedTrunk, tracks: 1, radius: 300, length: 300)
        XCTAssertEqual(result.kind, .cantileverSingle)
        XCTAssertEqual(result.spanM, 25)
        XCTAssertEqual(result.sagittaCm, 27)
        XCTAssertLessThan(result.sagittaCm, 30)
        XCTAssertEqual(result.mastPositionsM, Array(stride(from: 0, through: 300, by: 25)))
    }

    func testRadiusBoundaryAt261And260() {
        let ok = catenary(tracks: 1, radius: 261, length: 200)
        XCTAssertEqual(ok.spanM, 25)
        XCTAssertEqual(ok.sagittaCm, 30)
        let tight = catenary(tracks: 1, radius: 260, length: 200)
        XCTAssertEqual(tight.kind, .radiusTooTight)
        XCTAssertEqual(tight.formatted, "catenary(radiusTooTight,R=260m,sag25=31cm,masts=0)")
    }

    // MARK: - Neutral sections

    func testNeutralSectionEndsAreAnchorMasts() {
        let neutral = VBCNeutralSection(startM: 480, endM: 520)
        let result = catenary(length: 1_000, neutral: neutral)
        XCTAssertEqual(result.anchorsM, [480, 520])
        XCTAssertTrue(result.mastPositionsM.contains(480))
        XCTAssertTrue(result.mastPositionsM.contains(520))
        XCTAssertEqual(result.mastPositionsM.count, 22)
        XCTAssertEqual(result.mastPositionsM, result.mastPositionsM.sorted())
        XCTAssertEqual(Set(result.mastPositionsM).count, result.mastPositionsM.count)
        for (a, b) in zip(result.mastPositionsM, result.mastPositionsM.dropFirst()) {
            XCTAssertLessThanOrEqual(b - a, result.spanM)
        }
        // A neutral section at the very start or end does not add a mast twice.
        let atStart = catenary(length: 100, neutral: VBCNeutralSection(startM: 0, endM: 50))
        XCTAssertEqual(atStart.mastPositionsM, [0, 50, 100])
    }

    // MARK: - Barriers

    func testBarrierSidesAreIndependent() throws {
        let viaduct = VBCViaductInput(structure: .concreteViaduct, left: .hospitalSchoolDense, right: .industrialOpen, airportHeightCapCm: nil)
        let (left, right) = try sides(VBCBarrierSelector.select(lineClass: .elevatedTrunk, designSpeedKmh: 130, viaduct: viaduct))
        XCTAssertEqual(left.type, .semiEnclosedHood360cm)
        XCTAssertEqual(left.clearanceCm, 280 + 120)
        XCTAssertEqual(right.type, .lowParapet110cm)
        XCTAssertEqual(right.clearanceCm, 280)
    }

    func testFullTubeNeedsBothSidesAndSpeed() throws {
        let both = VBCViaductInput(structure: .concreteViaduct, left: .hospitalSchoolDense, right: .hospitalSchoolDense, airportHeightCapCm: nil)
        let (tubeL, tubeR) = try sides(VBCBarrierSelector.select(lineClass: .highSpeed, designSpeedKmh: 300, viaduct: both))
        XCTAssertEqual(tubeL.type, .fullAcousticTube)
        XCTAssertEqual(tubeR.type, .fullAcousticTube)
        let (slowL, _) = try sides(VBCBarrierSelector.select(lineClass: .highSpeed, designSpeedKmh: 299, viaduct: both))
        XCTAssertEqual(slowL.type, .semiEnclosedHood360cm)
        let (trunkL, _) = try sides(VBCBarrierSelector.select(lineClass: .elevatedTrunk, designSpeedKmh: 300, viaduct: both))
        XCTAssertEqual(trunkL.type, .semiEnclosedHood360cm)
    }

    func testSteelTrussNeverCarriesAnOutwardHood() throws {
        for lineClass in VBCLineClass.allCases {
            for left in VBCSensitivity.allCases {
                for right in VBCSensitivity.allCases {
                    let viaduct = VBCViaductInput(structure: .steelTrussBridge, left: left, right: right, airportHeightCapCm: nil)
                    let (l, r) = try sides(VBCBarrierSelector.select(lineClass: lineClass, designSpeedKmh: 320, viaduct: viaduct))
                    for side in [l, r] {
                        XCTAssertLessThanOrEqual(VBCBarrierSelector.rank(side.type), VBCBarrierSelector.rank(.lowParapet110cm))
                        XCTAssertEqual(Registry.barrierRule(side.type)?.outwardHood, false)
                    }
                }
            }
        }
    }

    func testAirportCapStepsDown() throws {
        let viaduct = { (cap: Int) in
            VBCViaductInput(structure: .concreteViaduct, left: .hospitalSchoolDense, right: .generalResidential, airportHeightCapCm: cap)
        }
        for cap in [0, 50, 109, 110, 239, 240, 300, 359, 360, 1_000] {
            let (l, r) = try sides(VBCBarrierSelector.select(lineClass: .elevatedTrunk, designSpeedKmh: 130, viaduct: viaduct(cap)))
            XCTAssertLessThanOrEqual(l.heightCm, cap)
            XCTAssertLessThanOrEqual(r.heightCm, cap)
        }
        XCTAssertEqual(
            VBCBarrierSelector.select(lineClass: .elevatedTrunk, designSpeedKmh: 130, viaduct: viaduct(-1)).formatted,
            "barrier(invalid,cap=-1)")
    }

    // MARK: - Hoods

    func testHoodTableAndLongTunnelAt300() {
        XCTAssertEqual(VBCHoodPlanner.tableLength(designSpeedKmh: 300, tunnelLengthM: 7_360), 34)
        XCTAssertEqual(VBCHoodPlanner.tableLength(designSpeedKmh: 300, tunnelLengthM: 4_999), 22)
        XCTAssertEqual(VBCHoodPlanner.tableLength(designSpeedKmh: 260, tunnelLengthM: 300), 12)
        XCTAssertEqual(VBCHoodPlanner.tableLength(designSpeedKmh: 259, tunnelLengthM: 5_000), 22)
        XCTAssertEqual(VBCHoodPlanner.tableLength(designSpeedKmh: 200, tunnelLengthM: 999), 0)
        XCTAssertEqual(VBCHoodPlanner.tableLength(designSpeedKmh: 199, tunnelLengthM: 20_000), 0)
        XCTAssertEqual(VBCHoodPlanner.tableLength(designSpeedKmh: 130, tunnelLengthM: 20_000), 0)
        let long = VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(7_360))
        XCTAssertEqual(long, VBCHoodResult(tableM: 34, wantM: 34, lengthM: 34, reason: .fit))
        let ballast = VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(7_360, .ballast))
        XCTAssertEqual(ballast.wantM, 22)
    }

    func testHoodNeverEntersTheTurnoutThroat() {
        let clear = Registry.constant("hoodTurnoutClearM")
        for distance in 0...80 {
            let result = VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(7_360, turnout: distance))
            if result.lengthM > 0 {
                XCTAssertLessThanOrEqual(result.lengthM + clear, distance)
            }
            if result.lengthM < result.wantM {
                XCTAssertEqual(result.reason, .turnoutThroat)
            }
        }
        XCTAssertEqual(VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(3_000, turnout: 30)).lengthM, 0)
        XCTAssertEqual(VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(3_000, turnout: 31)).lengthM, 0)
        XCTAssertEqual(VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(3_000, turnout: 32)).lengthM, 12)
        XCTAssertEqual(VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(3_000, turnout: 42)).lengthM, 22)
    }

    func testTurnoutReasonWinsOverPlatform() {
        let both = VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(7_360, turnout: 40, platform: 40))
        XCTAssertEqual(both.reason, .turnoutThroat)
        XCTAssertEqual(both.lengthM, 12)
        let platform = VBCHoodPlanner.plan(designSpeedKmh: 300, tunnel: tunnel(7_360, platform: 40))
        XCTAssertEqual(platform.reason, .platformEnd)
        XCTAssertEqual(platform.lengthM, 22)
    }

    // MARK: - Standard cases

    func testSixteenStandardCasesMatchTheRegistryAndThePythonAudit() {
        let results = VBCStandardCaseRunner.runAll()
        XCTAssertEqual(results.count, 16)
        for result in results {
            XCTAssertEqual(result.actual, result.expected, result.id)
            XCTAssertEqual(result.actual, Self.pythonOutputs[result.id], result.id)
        }
        XCTAssertEqual(Set(results.map(\.id)), Set(Self.pythonOutputs.keys))
        XCTAssertTrue(VBCStandardCaseRunner.allMatch)
        XCTAssertEqual(Map3DViaductBarrierCatenaryEngine.formulaVersion, "viaduct-barrier-catenary-v1")
    }

    func testEngineIsDeterministic() {
        XCTAssertEqual(VBCStandardCaseRunner.runAll(), VBCStandardCaseRunner.runAll())
    }
}
