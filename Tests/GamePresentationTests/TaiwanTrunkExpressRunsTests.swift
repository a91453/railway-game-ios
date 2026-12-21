import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1765: ``TaiwanTrunkExpressRuns``, the limited expresses of the
/// North-Link, Taitung, South-Link and Pingtung lines drawn as their own
/// stock once bought, and ``RealLineStock/setKeys(in:)`` giving a train on
/// one that set, as the Yilan Line's (``YilanLineExpressRunsTests``).
@MainActor
final class TaiwanTrunkExpressRunsTests: XCTestCase {
    private static let lines: [(network: String, id: String, table: [YilanLineExpressRuns.Run])] = [
        (RealBranchLine.northLinkNetwork, RealBranchLine.northLinkLine, TaiwanTrunkExpressRuns.northLinkRuns),
        (RealBranchLine.taitungNetwork, RealBranchLine.taitungLine, TaiwanTrunkExpressRuns.taitungRuns),
        (RealBranchLine.southLinkNetwork, RealBranchLine.southLinkLine, TaiwanTrunkExpressRuns.southLinkRuns),
        (RealBranchLine.pingtungNetwork, RealBranchLine.pingtungLine, TaiwanTrunkExpressRuns.pingtungRuns),
    ]

    private static func sorted(_ runs: [YilanLineExpressRuns.Run]) -> [YilanLineExpressRuns.Run] {
        runs.sorted { ($0.start, $0.end, $0.days, $0.model) < ($1.start, $1.end, $1.days, $1.model) }
    }

    /// Each table is the timetable file's: every run with a model, by its
    /// first departure and last arrival as the game reads the file, and
    /// every model one the game has a set for; a local run has none.
    func testTheTablesAreTheTimetableFiles() throws {
        struct File: Decodable {
            struct Line: Decodable {
                struct Run: Decodable {
                    let train: String
                    let type: String
                    let model: String?
                    let positioning: Bool?
                }

                let network: String
                let runs: [Run]
            }

            let lines: [Line]
        }
        let file = try JSONDecoder().decode(File.self, from: BundledRealData.file("tra_branch_runs", "json"))
        let railways = try BundledRealData.railways()
        for (network, id, table) in Self.lines {
            let raw = try XCTUnwrap(file.lines.first { $0.network == network }, network)
            let runs = try XCTUnwrap(railways.branchRuns[network], network).runs
            XCTAssertEqual(raw.runs.count, runs.count, network)
            var expected: [YilanLineExpressRuns.Run] = []
            for (raw, run) in zip(raw.runs, runs) {
                let local = raw.type.contains("區間") || raw.type.contains("回送") || raw.positioning == true
                XCTAssertEqual(raw.model == nil, local, "\(network) train \(raw.train) (\(raw.type))")
                guard let model = raw.model, let first = run.calls.first, let last = run.calls.last else { continue }
                XCTAssertNotNil(Map3DRealTrains.traFormation(model: model), "\(network) train \(raw.train) runs as \(model), which the game has no set for")
                expected.append(.init(start: first.departure, end: last.arrival, days: run.days.reduce(0) { $0 | 1 << $1 }, model: model))
            }
            XCTAssertEqual(Self.sorted(table), Self.sorted(expected), network)
            XCTAssertNotNil(TaiwanTrunkExpressRuns.byLine[id], id)
        }
        XCTAssertEqual(Self.lines.map(\.table.count), [79, 49, 34, 89])
    }

    /// How many runs each set takes, line by line.
    func testTheSetsOfEachLine() {
        let expected: [String: [String: Int]] = [
            RealBranchLine.northLinkLine: ["emu3000": 38, "puyuma": 24, "taroko": 6, "pushPull": 5, Map3DRealTrains.dr3100.key: 4, "E200CK": 2],
            RealBranchLine.taitungLine: ["emu3000": 35, "puyuma": 12, "E200CK": 2],
            RealBranchLine.southLinkLine: ["emu3000": 26, "puyuma": 6, "E200CK": 2],
            RealBranchLine.pingtungLine: ["emu3000": 50, "puyuma": 8, "pushPull": 26, "E200CK": 5],
        ]
        for (_, id, table) in Self.lines {
            var counts: [String: Int] = [:]
            for run in table { counts[Map3DRealTrains.traFormation(model: run.model)?.key ?? "", default: 0] += 1 }
            XCTAssertEqual(counts, expected[id], id)
        }
    }

    /// Each line bought: the runs GameCore holds are the file's, so every
    /// limited express of the table is a run of the bought line, by the
    /// same first departure and last arrival on the same days, and no
    /// local run of the bought line is taken for one.
    func testTheBoughtLinesRunsMatchTheTables() throws {
        for (_, id, table) in Self.lines {
            let world = try TimetableCheckupWorlds.taiwan(id, rules: .realistic)
            let lineID = try XCTUnwrap(world.acquisition(of: id)?.line, id)
            let runs = try XCTUnwrap(world.line(id: lineID), id).runs
            var bought: [Int64: [Int]] = [:]
            for run in runs {
                guard let first = run.times.first, let last = run.times.last else { continue }
                bought[YilanLineExpressRuns.key(start: first.departure, end: last.arrival), default: []].append(run.days)
            }
            for run in table {
                let days = bought[YilanLineExpressRuns.key(start: run.start, end: run.end)] ?? []
                XCTAssertTrue(days.contains { $0 & run.days == run.days }, "\(id): the run from \(run.start) to \(run.end) (\(run.model)) is not bought")
            }
            let expresses = runs.filter { run in
                guard let first = run.times.first, let last = run.times.last else { return false }
                return YilanLineExpressRuns.model(start: first.departure, end: last.arrival, in: TaiwanTrunkExpressRuns.byLine[id] ?? [:]) != nil
            }
            XCTAssertEqual(expresses.count, table.count, "\(id): each limited express once, no local run among them")
        }
    }

    /// The South-Link Line bought and played through a morning: a train
    /// on a limited express run is drawn as that run's set, one on a
    /// local run as the line's EMU800, and both kinds are seen.
    func testATrainIsDrawnAsItsRunsStock() throws {
        let id = RealBranchLine.southLinkLine
        var world = try TimetableCheckupWorlds.taiwan(id, rules: .realistic)
        var seen: Set<String> = []
        for minute in 0..<(14 * 60) {
            try world.advance(ticks: 1)
            guard minute >= 5 * 60, minute.isMultiple(of: 10) else { continue }
            let keys = RealLineStock.setKeys(in: world)
            for train in world.trains where train.execution != nil {
                let key = try XCTUnwrap(keys[train.id], train.name)
                let model = TaiwanTrunkExpressRuns.model(of: train, onRealLine: id)
                XCTAssertEqual(key, model.flatMap(Map3DRealTrains.traFormation(model:))?.key ?? "emu800", "\(train.name) at minute \(minute), model \(model ?? "none")")
                seen.insert(key)
                XCTAssertNotNil(world.boughtStockText(of: train.id, in: .japanese), "\(train.name) as \(key) has a name")
            }
        }
        XCTAssertTrue(seen.isSuperset(of: ["emu800", "emu3000"]), "\(seen.sorted())")
    }

    /// A train's run is looked up in its own line's table only: the Yilan
    /// Line's table is not the North-Link Line's, and a line with no
    /// table has no limited expresses.
    func testEachLineHasItsOwnTable() throws {
        XCTAssertNil(TaiwanTrunkExpressRuns.byLine[RealBranchLine.yilanLine])
        XCTAssertNil(TaiwanTrunkExpressRuns.byLine["tra:PINGXI"])
        let run = try XCTUnwrap(TaiwanTrunkExpressRuns.northLinkRuns.first)
        let table = try XCTUnwrap(TaiwanTrunkExpressRuns.byLine[RealBranchLine.northLinkLine])
        XCTAssertEqual(YilanLineExpressRuns.model(start: run.start, end: run.end, in: table), run.model)
        XCTAssertNil(YilanLineExpressRuns.model(start: run.start + 1, end: run.end, in: table))
    }
}
