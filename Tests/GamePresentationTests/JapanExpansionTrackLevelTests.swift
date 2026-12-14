import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1491: ``JapanExpansionTrackLevelSpec`` against
/// `tools/japan-corridor/track_elevation_spec.json` row by row, and its
/// checker (``JapanExpansionTrackLevelChecker``) against
/// ``NagoyaWave1WiringSpec``, ``TokyoWave12WiringSpec`` and
/// ``BorderPortalCatalog``.
final class JapanExpansionTrackLevelTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private struct File: Decodable {
        struct Tier: Decodable {
            var id: String
            var elevationCm: Int
        }

        struct Clearance: Decodable {
            var id: String
            var minimumCm: Int
        }

        var schema: String
        var decision: Int
        var unit: String
        var tiers: [Tier]
        var clearanceClasses: [Clearance]
        var externalLines: [ExternalTrackLine]
        var segments: [TrackElevationSegment]
        var crossings: [GradeSeparatedCrossing]
        var portals: [PortalElevationAnchor]
        var pendingItems: [TrackElevationPending]
    }

    private func file() throws -> File {
        let url = Self.root.appendingPathComponent("tools/japan-corridor/track_elevation_spec.json")
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
    }

    // MARK: - The JSON, row by row

    func testTiersAndClearancesMatchTheJSON() throws {
        let file = try file()
        XCTAssertEqual(file.schema, "JAPAN-EXPANSION-TRACK-LEVEL-SPEC")
        XCTAssertEqual(file.decision, 1_491)
        XCTAssertEqual(file.unit, "cm")
        XCTAssertEqual(file.tiers.map(\.id), ExpansionTrackElevationTier.allCases.map(\.rawValue))
        for tier in file.tiers {
            XCTAssertEqual(ExpansionTrackElevationTier(rawValue: tier.id)?.elevationCm, tier.elevationCm, tier.id)
        }
        XCTAssertEqual(file.clearanceClasses.map(\.id), TractionClearanceClass.allCases.map(\.rawValue))
        for kind in file.clearanceClasses {
            XCTAssertEqual(TractionClearanceClass(rawValue: kind.id)?.minimumClearanceCm, kind.minimumCm, kind.id)
        }
        XCTAssertEqual(TractionClearanceClass.overhead.minimumClearanceCm, 600)
        XCTAssertEqual(TractionClearanceClass.thirdRail.minimumClearanceCm, 500)
        XCTAssertEqual(TractionClearanceClass.streetTram.minimumClearanceCm, 550)
    }

    func testTablesMatchTheJSONRowByRow() throws {
        let file = try file()
        let spec = JapanExpansionTrackLevelSpec.self
        XCTAssertEqual(file.externalLines, spec.externalLines)
        XCTAssertEqual(file.segments.count, spec.segments.count)
        for (json, swift) in zip(file.segments, spec.segments) { XCTAssertEqual(json, swift, json.id) }
        XCTAssertEqual(file.crossings.count, spec.crossings.count)
        for (json, swift) in zip(file.crossings, spec.crossings) { XCTAssertEqual(json, swift, json.id) }
        XCTAssertEqual(file.portals, spec.portalAnchors)
        XCTAssertEqual(file.pendingItems, spec.pendingItems)
    }

    // MARK: - The wiring specs and the portal catalog

    func testValidateAgainstWiringSpecsFindsNothing() {
        XCTAssertEqual(JapanExpansionTrackLevelSpec.validateAgainstWiringSpecs(), [])
    }

    func testEveryWiringSpecStationIsOnATier() {
        let segments = JapanExpansionTrackLevelSpec.segments
        var rows = 0
        for line in NagoyaWave1WiringSpec.lines {
            let codes = line.stations.map(\.code)
            let covered = segments.filter { $0.lineID == line.id }.flatMap { segment -> [String] in
                guard let a = codes.firstIndex(of: segment.from), let b = codes.firstIndex(of: segment.to), a <= b else { return [] }
                return Array(codes[a...b])
            }
            XCTAssertEqual(covered, codes, line.id)
            rows += covered.count
        }
        XCTAssertEqual(rows, NagoyaWave1WiringSpec.expectedRows)
        rows = 0
        for line in TokyoWave12WiringSpec.lines {
            for (branch, codes) in [(false, line.stations.map(\.code)), (true, line.branch.map(\.code))] {
                let covered = segments.filter { $0.lineID == line.id && $0.branch == branch }.flatMap { segment -> [String] in
                    guard let a = codes.firstIndex(of: segment.from), let b = codes.firstIndex(of: segment.to), a <= b else { return [] }
                    return Array(codes[a...b])
                }
                XCTAssertEqual(covered, codes, "\(line.id) branch \(branch)")
                rows += covered.count
            }
        }
        XCTAssertEqual(rows, TokyoWave12WiringSpec.expectedRows)
    }

    func testTheFourShinkansenPortalsKeepOneLevel() throws {
        let anchors = JapanExpansionTrackLevelSpec.portalAnchors
        XCTAssertEqual(anchors.map(\.portalID), JapanExpansionTrackLevelSpec.requiredPortals)
        for anchor in anchors {
            let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: anchor.portalID), anchor.portalID)
            XCTAssertEqual(portal.fromRegion, anchor.fromRegion, anchor.portalID)
            XCTAssertEqual(portal.toRegion, anchor.toRegion, anchor.portalID)
            XCTAssertEqual(portal.tunnelSectionID, anchor.tunnelSectionID, anchor.portalID)
            XCTAssertTrue(portal.systemIDs.contains(anchor.systemID), anchor.portalID)
            XCTAssertEqual(anchor.fromSideTier, anchor.toSideTier, anchor.portalID)
            XCTAssertEqual(anchor.tunnelSectionID != nil, anchor.fromSideTier == .mountainTunnel, anchor.portalID)
        }
    }

    // MARK: - Clearances

    func testEveryCrossingIsSafe() {
        let crossings = JapanExpansionTrackLevelSpec.crossings
        XCTAssertGreaterThanOrEqual(crossings.count, 12)
        for crossing in crossings {
            XCTAssertTrue(JapanExpansionTrackLevelSpec.isClearanceSafe(crossing: crossing), crossing.id)
            XCTAssertEqual(JapanExpansionTrackLevelSpec.clearanceProblems(in: crossing), [], crossing.id)
        }
        let ids = Set(crossings.map(\.id))
        for id in ["nagoya-station", "tokyo-station", "hiroshima", "keikyu-kamata", "shinagawa", "shibuya", "shinjuku", "oimachi", "okayama"] {
            XCTAssertTrue(ids.contains(id), id)
        }
    }

    func testUnsafeClearancesAreRejected() {
        let wire = TrackLineReference(lineID: "jreast:JY", station: "JY01", track: "both", traction: .overhead)
        let rail = TrackLineReference(lineID: "metro:G", station: "G01", track: "both", traction: .thirdRail)
        let tram = TrackLineReference(lineID: "hiroden:city", station: "広島駅", track: "both", traction: .streetTram)
        func crossing(_ levels: [(ExpansionTrackElevationTier, [TrackLineReference])]) -> GradeSeparatedCrossing {
            GradeSeparatedCrossing(id: "probe", region: .jpTokyo, surveyStatus: .templateBaseline, levels: levels.map { GradeSeparatedLevel(tier: $0.0, lines: $0.1) })
        }
        let spec = JapanExpansionTrackLevelSpec.self

        // 300 cm over a wire, a third rail and a tram: too little for each.
        let tight = crossing([(.standardViaduct, [wire]), (.lowViaduct, [wire])])
        XCTAssertFalse(spec.isClearanceSafe(crossing: tight))
        XCTAssertEqual(spec.clearanceProblems(in: tight), [.insufficientClearance(crossing: "probe", upper: .standardViaduct, lower: .lowViaduct, clearanceCm: 300, requiredCm: 600)])
        XCTAssertEqual(spec.clearanceProblems(in: crossing([(.standardViaduct, [wire]), (.lowViaduct, [rail])])),
                       [.insufficientClearance(crossing: "probe", upper: .standardViaduct, lower: .lowViaduct, clearanceCm: 300, requiredCm: 500)])
        XCTAssertEqual(spec.clearanceProblems(in: crossing([(.standardViaduct, [wire]), (.lowViaduct, [tram, rail])])),
                       [.insufficientClearance(crossing: "probe", upper: .standardViaduct, lower: .lowViaduct, clearanceCm: 300, requiredCm: 550)])
        // 650 cm is enough over a wire, 950 cm over a tram.
        XCTAssertTrue(spec.isClearanceSafe(crossing: crossing([(.upperViaduct, [wire]), (.standardViaduct, [wire])])))
        XCTAssertTrue(spec.isClearanceSafe(crossing: crossing([(.upperViaduct, [wire]), (.lowViaduct, [tram])])))

        // Two levels at one height: a tram in the street over a line on the ground.
        XCTAssertEqual(spec.clearanceProblems(in: crossing([(.streetTram, [tram]), (.atGrade, [wire])])), [.collision(crossing: "probe", tier: .atGrade)])
        XCTAssertTrue(spec.clearanceProblems(in: crossing([(.atGrade, [wire]), (.atGrade, [rail])])).contains(.collision(crossing: "probe", tier: .atGrade)))
        XCTAssertEqual(spec.clearanceProblems(in: crossing([(.deepUnderground, [wire]), (.atGrade, [wire])])),
                       [.levelsOutOfOrder(crossing: "probe", upper: .deepUnderground, lower: .atGrade)])
        XCTAssertEqual(spec.clearanceProblems(in: crossing([(.atGrade, [wire])])), [.tooFewLevels(crossing: "probe")])
        XCTAssertTrue(spec.clearanceProblems(in: crossing([(.atGrade, [wire]), (.shallowUnderground, [])])).contains(.emptyLevel(crossing: "probe", tier: .shallowUnderground)))
    }

    func testTheCheckerCatchesBrokenTables() throws {
        func problems(_ edit: (inout JapanExpansionTrackLevelChecker) throws -> Void) rethrows -> [JapanExpansionTrackLevelProblem] {
            var checker = JapanExpansionTrackLevelChecker()
            try edit(&checker)
            return checker.problems()
        }
        func segment(_ id: String, in checker: JapanExpansionTrackLevelChecker) throws -> Int {
            try XCTUnwrap(checker.segments.firstIndex(where: { $0.id == id }), id)
        }
        func crossing(_ id: String, in checker: JapanExpansionTrackLevelChecker) throws -> Int {
            try XCTUnwrap(checker.crossings.firstIndex(where: { $0.id == id }), id)
        }

        let fakeLine = try problems { checker in
            let index = try segment("nagoyasubway:H|H01..H04", in: checker)
            checker.segments[index].lineID = "nagoyasubway:Z"
        }
        XCTAssertTrue(fakeLine.contains(.unknownLine("nagoyasubway:Z")))
        XCTAssertTrue(fakeLine.contains(.coverage(line: "nagoyasubway:H", branch: false)))

        let fakeStation = try problems { checker in
            let index = try crossing("nagoya-station", in: checker)
            checker.crossings[index].levels[2].lines[0].station = "H99"
        }
        XCTAssertTrue(fakeStation.contains(.unknownStation(line: "nagoyasubway:H", station: "H99")))

        let sameLevel = try problems { checker in
            let index = try crossing("shinagawa", in: checker)
            checker.crossings[index].levels[0].tier = .atGrade
        }
        XCTAssertTrue(sameLevel.contains(.collision(crossing: "shinagawa", tier: .atGrade)))

        let tight = try problems { checker in
            let station = try crossing("hiroshima", in: checker)
            let viaduct = try segment("sanyoshinkansen:SYK|広島", in: checker)
            checker.crossings[station].levels[0].tier = .standardViaduct
            checker.segments[viaduct].tier = .standardViaduct
        }
        XCTAssertEqual(tight, [.insufficientClearance(crossing: "hiroshima", upper: .standardViaduct, lower: .lowViaduct, clearanceCm: 300, requiredCm: 550)])

        let traction = try problems { checker in
            let index = try crossing("tokyo-station", in: checker)
            checker.crossings[index].levels[2].lines[0].traction = .overhead
        }
        XCTAssertTrue(traction.contains(.tractionMismatch(line: "metro:M", stated: .overhead, expected: .thirdRail)))

        let disagree = try problems { checker in
            let index = try segment("jreast:JC|JC01", in: checker)
            checker.segments[index].tier = .standardViaduct
        }
        XCTAssertTrue(disagree.contains(.crossingTierMismatch(crossing: "tokyo-station", line: "jreast:JC", station: "JC01")))

        let step = problems { checker in checker.portalAnchors[0].toSideTier = .atGrade }
        XCTAssertTrue(step.contains(.portalStep("portal-tokaido-east")))
        XCTAssertTrue(step.contains(.portalTunnel("portal-tokaido-east")))

        let missing = problems { checker in checker.portalAnchors.removeLast() }
        XCTAssertTrue(missing.contains(.portalMissing("portal-kanmon")))

        let catalog = problems { checker in checker.portalAnchors[2].tunnelSectionID = "sanyo-rokko-tunnel" }
        XCTAssertTrue(catalog.contains(.portalMismatch("portal-sanyo-kansai")))

        let unpending = problems { checker in checker.pendingItems.removeAll { $0.id == "toei:A|A01..A20" } }
        XCTAssertEqual(unpending, [.pendingMissing("toei:A|A01..A20")])

        let few = problems { checker in
            checker.crossings = Array(checker.crossings.prefix(11))
            let kept = Set(checker.crossings.map(\.id))
            checker.pendingItems.removeAll { $0.scope == .crossing && !kept.contains($0.id) }
        }
        XCTAssertEqual(few, [.tooFewCrossings(11)])
    }

    // MARK: - Whole centimetres and Codable

    func testWholeCentimetresAndCodableRoundTrip() throws {
        let spec = JapanExpansionTrackLevelSpec.self
        XCTAssertEqual(spec.verticalClearanceCm(upper: .upperViaduct, lower: .deepUnderground), 3_800)
        XCTAssertEqual(spec.verticalClearanceCm(upper: .seaBridge, lower: .standardViaduct), 350)
        XCTAssertEqual(spec.verticalClearanceCm(upper: .lowViaduct, lower: .streetTram), 650)
        XCTAssertEqual(spec.verticalClearanceCm(upper: .atGrade, lower: .shallowUnderground), 1_100)
        for tier in ExpansionTrackElevationTier.allCases { XCTAssertEqual(tier.elevationCm % 50, 0, tier.rawValue) }

        struct Probe: Decodable { var elevationCm: Int }
        XCTAssertThrowsError(try JSONDecoder().decode(Probe.self, from: Data(#"{"elevationCm": 950.5}"#.utf8)))
        XCTAssertEqual(try JSONDecoder().decode(Probe.self, from: Data(#"{"elevationCm": 950}"#.utf8)).elevationCm, 950)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode([TrackElevationSegment].self, from: encoder.encode(spec.segments)), spec.segments)
        XCTAssertEqual(try decoder.decode([GradeSeparatedCrossing].self, from: encoder.encode(spec.crossings)), spec.crossings)
        XCTAssertEqual(try decoder.decode([PortalElevationAnchor].self, from: encoder.encode(spec.portalAnchors)), spec.portalAnchors)
        XCTAssertEqual(try decoder.decode([ExternalTrackLine].self, from: encoder.encode(spec.externalLines)), spec.externalLines)
        XCTAssertEqual(try decoder.decode([TrackElevationPending].self, from: encoder.encode(spec.pendingItems)), spec.pendingItems)
    }
}
