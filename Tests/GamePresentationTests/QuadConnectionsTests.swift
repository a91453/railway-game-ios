import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1383. The Swift B8 check against the repository's own synthetic
/// files: decision 1371's 150 B2 runs, 192 pairs and seven hubs, and the
/// core's cross-system links (shared stations and junctions).
final class QuadConnectionsTests: XCTestCase {
    typealias C = RealLineQuadConnections
    typealias V = QuadConnectionValidator

    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("tools/kansai-map")

    private func data(_ name: String) throws -> Data {
        try Data(contentsOf: Self.folder.appendingPathComponent(name))
    }

    private func inputs() throws -> (C.Layout, C.Diagram, C.Spec) {
        let decoder = JSONDecoder()
        return try (
            decoder.decode(C.Layout.self, from: data("quad_jrwest_a.json")),
            decoder.decode(C.Diagram.self, from: data("quad_jrwest_a_daytime_runs.json")),
            decoder.decode(C.Spec.self, from: data("quad_jrwest_a_connections.json"))
        )
    }

    /// The spec with `change` applied to its JSON object.
    private func spec(_ change: (inout [String: Any]) -> Void) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data("quad_jrwest_a_connections.json")) as? [String: Any])
        change(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    private func contractError(_ spec: Data) throws -> String {
        do {
            _ = try V.evaluate(layout: data("quad_jrwest_a.json"), diagram: data("quad_jrwest_a_daytime_runs.json"), spec: spec)
        } catch let error as C.ContractError {
            return error.message
        }
        XCTFail("the spec was accepted")
        return ""
    }

    // MARK: - B8 against decision 1371

    func testB8MatchesDecision1371() throws {
        let (layout, diagram, spec) = try inputs()
        let report = try V.evaluate(layout: layout, diagram: diagram, spec: spec)
        XCTAssertEqual(report.conflicts, [], report.diagnostics)
        XCTAssertEqual(report.runs.count, 150)
        XCTAssertEqual(report.outcomes.count, 192)
        XCTAssertEqual(report.achieved, 152)
        XCTAssertEqual(report.missed, 40)
        XCTAssertEqual(report.heldAndAchieved, 24)
        XCTAssertEqual(report.missReasons, ["占用衝突/face": 1, "占用衝突/switch": 15, "超過120秒": 24])
        XCTAssertEqual(report.locks.count, 23_469)
        XCTAssertEqual(report.locks.reduce(0) { $0 + $1.end - $1.start }, 1_243_718)
        XCTAssertEqual(Set(report.outcomes.filter { $0.wait > 0 && $0.miss == nil }.map(\.wait)), [1, 29, 31])
        XCTAssertEqual(Set(report.outcomes.filter { $0.wait > 0 && $0.miss == nil }.map(\.pair.code)), ["JR-A49"])

        // Planned, achieved, missed, then section, switch, crossing, face and
        // siding reservations and throat seconds, as `--report` prints them.
        let expected: [String: (String, Int, Int, Int, [Int], Int)] = [
            "JR-A38": ("高槻", 16, 16, 0, [729, 246, 2, 122, 0], 9_920),
            "JR-A46": ("新大阪", 32, 16, 16, [610, 300, 56, 122, 0], 14_240),
            "JR-A47": ("大阪", 32, 32, 0, [915, 300, 56, 122, 0], 14_240),
            "JR-A49": ("尼崎", 32, 32, 0, [962, 360, 60, 150, 2], 17_520),
            "JR-A54": ("芦屋", 32, 32, 0, [472, 242, 2, 120, 0], 9_760),
            "JR-A61": ("三之宮", 32, 8, 24, [413, 238, 2, 118, 0], 9_600),
            "JR-A63": ("神戶", 16, 16, 0, [237, 238, 0, 119, 0], 9_520),
        ]
        XCTAssertEqual(Set(expected.keys), Set(C.hubCodes))
        for code in C.hubCodes {
            let s = report.summary(of: code)
            let e = try XCTUnwrap(expected[code])
            XCTAssertEqual(s.name, e.0, code)
            XCTAssertEqual(s.planned, e.1, code)
            XCTAssertEqual(s.achieved, e.2, code)
            XCTAssertEqual(s.missed, e.3, code)
            XCTAssertEqual(s.counts, e.4, code)
            XCTAssertEqual(s.throatSeconds, e.5, code)
        }
        XCTAssertTrue(report.diagnostics.contains("路徑 150 預定 192 達成 152 失接 40 加等達成 24 衝突 0"), report.diagnostics)
    }

    /// The index between the 192 pairs and the 150 runs: every pair names
    /// two B2 runs, and every run it names finds the pair again.
    func testPairIndexCoversRunsAndPairs() throws {
        let (layout, diagram, spec) = try inputs()
        let report = try V.evaluate(layout: layout, diagram: diagram, spec: spec)
        let runs = Set(diagram.runs.map(\.id))
        let index = report.pairsByRun
        XCTAssertTrue(Set(index.keys).isSubset(of: runs))
        for outcome in report.outcomes {
            let pair = outcome.pair
            XCTAssertNotEqual(pair.feeder, pair.receiver)
            XCTAssertTrue(index[pair.feeder]?.contains(pair) ?? false, "\(pair)")
            XCTAssertTrue(index[pair.receiver]?.contains(pair) ?? false, "\(pair)")
            XCTAssertEqual(pair.seconds, C.transferSeconds[pair.path] ?? 60)
        }
        XCTAssertEqual(index.values.reduce(0) { $0 + $1.count }, 2 * report.outcomes.count)
        XCTAssertEqual(Set(report.outcomes.map(\.pair)).count, 192)
    }

    /// No field the engine reads, or does not read, moved in the JSON.
    func testSpecFieldsHaveNotDrifted() throws {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data("quad_jrwest_a_connections.json")) as? [String: Any])
        XCTAssertEqual(Set(object.keys), [
            "decision", "testDataOnly", "realLineID", "layoutVersion", "notice", "transferSec", "maxHoldSec",
            "rejectWaitCycles", "resources", "pairing", "hubs", "morning", "ashiyaOvertake", "hyogo",
        ])
        let hubs = try XCTUnwrap(object["hubs"] as? [String: [String: Any]])
        XCTAssertEqual(Set(hubs.keys), Set(C.hubCodes))
        for (code, hub) in hubs {
            XCTAssertTrue(Set(hub.keys).isSubset(of: ["name", "tracks", "excludedPublicTracks", "path", "match", "pairs"]), code)
        }
        let (layout, _, spec) = try inputs()
        XCTAssertEqual(spec.decision, 1371)
        XCTAssertTrue(spec.testDataOnly)
        XCTAssertEqual(spec.realLineID, layout.realLineID)
        XCTAssertEqual(spec.layoutVersion, layout.layoutVersion)
        XCTAssertEqual(spec.transferSec, C.transferSeconds)
        XCTAssertEqual(spec.resources.kinds, C.resourceKinds)
        XCTAssertEqual(spec.hubs.mapValues(\.name), [
            "JR-A38": "高槻", "JR-A46": "新大阪", "JR-A47": "大阪", "JR-A49": "尼崎",
            "JR-A54": "芦屋", "JR-A61": "三之宮", "JR-A63": "神戶",
        ])
        XCTAssertEqual(spec.hubs.values.reduce(0) { $0 + $1.pairs.count * 2 * 8 }, 192)
    }

    func testMissingB8HubIsRefused() throws {
        let message = try contractError(spec { object in
            var hubs = object["hubs"] as? [String: Any] ?? [:]
            hubs["JR-A61"] = nil
            object["hubs"] = hubs
        })
        XCTAssertTrue(message.contains("缺樞紐 JR-A61"), message)
    }

    func testAmagasakiOnSameIslandIsRefused() throws {
        let message = try contractError(spec { object in
            var hubs = object["hubs"] as? [String: Any] ?? [:]
            var amagasaki = hubs["JR-A49"] as? [String: Any] ?? [:]
            amagasaki["path"] = "sameIsland"
            hubs["JR-A49"] = amagasaki
            object["hubs"] = hubs
        })
        XCTAssertEqual(message, "JR-A49: island not confirmed")
    }

    // MARK: - Cross-system links

    private func problems(_ links: [C.Link]) throws -> [C.LinkProblem] {
        let (layout, diagram, spec) = try inputs()
        return V.linkProblems(links, layout: layout, runs: diagram.runs, hubRules: spec.hubs)
    }

    /// The table with the link to `target` (and `branch`) at `code` replaced.
    private func replacing(_ code: String, _ target: String, branch: String? = nil,
                           with make: (C.Link) -> C.Link) throws -> [C.Link] {
        let index = try XCTUnwrap(C.jrwestALinks.firstIndex {
            $0.stationCode == code && $0.target == target && $0.branch == branch
        })
        var links = C.jrwestALinks
        links[index] = make(links[index])
        return links
    }

    private func link(_ old: C.Link, kind: C.LinkKind? = nil, level: C.Level?? = nil, gaugeMm: Int? = nil,
                      power: C.Power? = nil) -> C.Link {
        C.Link(stationCode: old.stationCode, target: old.target, kind: kind ?? old.kind, level: level ?? old.level,
               gaugeMm: gaugeMm ?? old.gaugeMm, power: power ?? old.power, branch: old.branch, tracks: old.tracks)
    }

    func testLinkTableHasNoProblems() throws {
        let found = try problems(C.jrwestALinks)
        XCTAssertEqual(found, [], V.diagnostics(found))
        XCTAssertEqual(V.diagnostics(found), "接續 0 問題")
        let (layout, diagram, _) = try inputs()
        XCTAssertEqual(V.hostPower(layout), .dc1500Overhead)
        XCTAssertEqual(TrackGauge.ofRealLine(layout.realLineID)?.widest.millimetres, layout.gaugeMm)
        // Five stations: Kyoto, Shin-Osaka and Osaka share platforms with
        // other lines; Amagasaki and Kobe join lines trains run onto.
        XCTAssertEqual(Set(C.jrwestALinks.map(\.stationCode)), ["JR-A31", "JR-A46", "JR-A47", "JR-A49", "JR-A63"])
        XCTAssertEqual(C.jrwestALinks.filter { $0.kind == .transfer }.count, 5)
        XCTAssertEqual(C.jrwestALinks.filter { $0.kind == .throughRunning }.count, 4)
        for link in C.jrwestALinks {
            XCTAssertEqual(TrackGauge.ofRealLine(link.target)?.widest.millimetres, link.gaugeMm, link.target)
            if link.kind == .throughRunning {
                XCTAssertEqual(link.gaugeMm, layout.gaugeMm)
                XCTAssertEqual(link.power, .dc1500Overhead)
                // Every B2 run to or from that terminal stops on the
                // junction's tracks.
                let branch = try XCTUnwrap(link.branch)
                let runs = diagram.runs.filter { $0.origin == branch || $0.destination == branch }
                XCTAssertEqual(runs.count, 28, branch)
                for run in runs {
                    let call = try XCTUnwrap(run.calls.first { $0.code == link.stationCode })
                    XCTAssertTrue(link.tracks.contains(call.trackKey), "\(run.id) \(call.trackKey)")
                }
            }
        }
    }

    /// A transfer between gauges and power systems is fine: no track joins.
    func testTransferAcrossGaugeAndPowerIsAllowed() throws {
        let subway = try XCTUnwrap(C.jrwestALinks.first { $0.target == "osakametro:M" })
        XCTAssertEqual(subway.kind, .transfer)
        XCTAssertEqual(subway.gaugeMm, 1_435)
        XCTAssertEqual(subway.power, .dc750ThirdRail)
        XCTAssertEqual(try problems(C.jrwestALinks).filter { $0.stationCode == "JR-A46" }, [])
    }

    func testThroughRunningAcrossGaugesIsRefused() throws {
        let links = try replacing("JR-A49", "jrwest:G", branch: "A49/Takarazuka") { self.link($0, gaugeMm: 1_435) }
        let found = try problems(links)
        XCTAssertEqual(found.map(\.kind), [.gaugeMismatchThrough], V.diagnostics(found))
        XCTAssertTrue(V.diagnostics(found).contains("異軌距（1435 mm 對 1067 mm）"), V.diagnostics(found))
    }

    func testThroughRunningAcrossPowerIsRefused() throws {
        let links = try replacing("JR-A49", "jrwest:H", branch: "A49/Tozai") { self.link($0, power: .dc750ThirdRail) }
        let found = try problems(links)
        XCTAssertEqual(found.map(\.kind), [.powerMismatchThrough], V.diagnostics(found))
    }

    /// The subway declared as a junction instead of a transfer: wrong gauge,
    /// wrong power, a different level, and no B2 terminal or track.
    func testSubwayAsThroughRunningIsRefused() throws {
        let links = try replacing("JR-A46", "osakametro:M") { self.link($0, kind: .throughRunning) }
        let kinds = try Set(problems(links).map(\.kind))
        XCTAssertEqual(kinds, [.gaugeMismatchThrough, .powerMismatchThrough, .gradeSeparatedThrough, .unknownBranch, .unknownTrack])
    }

    func testUndeclaredLevelIsRefused() throws {
        let links = try replacing("JR-A63", "jrwest:A", branch: "A63/Suma") { self.link($0, level: .some(nil)) }
        let found = try problems(links)
        XCTAssertEqual(found.map(\.kind), [.undeclaredLevel], V.diagnostics(found))
        XCTAssertEqual(found.first?.stationCode, "JR-A63")
    }

    func testGradeSeparatedThroughIsRefused() throws {
        let links = try replacing("JR-A49", "jrwest:G", branch: "A49/Takarazuka") { self.link($0, level: C.Level.elevated) }
        let found = try problems(links)
        XCTAssertEqual(found.map(\.kind), [.gradeSeparatedThrough], V.diagnostics(found))
    }

    func testMissingHubIsRefused() throws {
        let found = try problems(C.jrwestALinks.filter { $0.stationCode != "JR-A49" })
        XCTAssertEqual(found.map(\.kind), [.missingHub], V.diagnostics(found))
        XCTAssertEqual(found.first?.stationCode, "JR-A49")
        XCTAssertTrue(V.diagnostics(found).contains("缺樞紐：尼崎"), V.diagnostics(found))
    }

    func testMissingSharedStationLinkIsRefused() throws {
        let found = try problems(C.jrwestALinks.filter { $0.target != "sanyoshinkansen:SYK" })
        XCTAssertEqual(found.map(\.kind), [.missingLink])
        XCTAssertEqual(found.first?.target, "sanyoshinkansen:SYK")
    }
}
