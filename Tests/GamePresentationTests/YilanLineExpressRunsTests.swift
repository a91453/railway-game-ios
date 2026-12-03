import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1127 (YILAN-TRAIN-TYPES): ``YilanLineExpressRuns``, the Yilan
/// Line's limited expresses drawn as their own stock, and
/// ``RealLineStock/setKeys(in:)`` giving a train on one that set.
@MainActor
final class YilanLineExpressRunsTests: XCTestCase {
    private func yilan() throws -> RealLineRuns {
        try XCTUnwrap(BundledRealData.railways().branchRuns[RealBranchLine.yilanNetwork])
    }

    /// The table is the timetable file's: every run with a model, by its
    /// first departure and last arrival, and no two of a key disagree.
    func testTheTableIsTheTimetableFiles() throws {
        let data = try BundledRealData.file("tra_branch_runs", "json")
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
        let line = try XCTUnwrap(JSONDecoder().decode(File.self, from: data).lines.first { $0.network == RealBranchLine.yilanNetwork })
        let runs = try yilan().runs
        XCTAssertEqual(line.runs.count, runs.count)
        var expected: [YilanLineExpressRuns.Run] = []
        for (raw, run) in zip(line.runs, runs) {
            let local = raw.type == "區間車" || raw.type == "區間快" || raw.positioning == true
            XCTAssertEqual(raw.model == nil, local, "train \(raw.train) (\(raw.type))")
            guard let model = raw.model, let first = run.calls.first, let last = run.calls.last else { continue }
            XCTAssertNotNil(Map3DRealTrains.traFormation(model: model), "train \(raw.train) runs as \(model), which the game has no set for")
            expected.append(.init(start: first.departure, end: last.arrival, days: run.days.reduce(0) { $0 | 1 << $1 }, model: model))
        }
        XCTAssertEqual(YilanLineExpressRuns.runs.count, 71)
        XCTAssertEqual(
            YilanLineExpressRuns.runs.sorted { ($0.start, $0.end, $0.model) < ($1.start, $1.end, $1.model) },
            expected.sorted { ($0.start, $0.end, $0.model) < ($1.start, $1.end, $1.model) }
        )
        // Each on every day it runs, by the game's days (day 0 and on).
        for run in YilanLineExpressRuns.runs {
            for day in Int64(0)..<7 where run.days & (1 << StationDemand.weekday(ofDay: day)) != 0 {
                let start = day * GameTime.secondsPerDay + run.start
                XCTAssertEqual(YilanLineExpressRuns.model(start: start, end: start + run.end - run.start), run.model, "from \(run.start) on day \(day)")
            }
        }
        XCTAssertNil(YilanLineExpressRuns.model(start: 17_100, end: 22_000), "a local train")
    }

    /// How many runs each set takes (the consist table of assets-2 #928
    /// names the same stock for each train number but 176, which it does
    /// not list).
    func testTheSetsOfTheDay() {
        var counts: [String: Int] = [:]
        for run in YilanLineExpressRuns.runs {
            counts[Map3DRealTrains.traFormation(model: run.model)?.key ?? "", default: 0] += 1
        }
        XCTAssertEqual(counts, ["emu3000": 32, "puyuma": 21, "taroko": 6, "pushPull": 6, Map3DRealTrains.dr3100.key: 4, "E200CK": 2])
    }

    /// Bought and played through a morning: a train on a limited express
    /// run is drawn as that run's set, one on a local run as the line's
    /// EMU800, and both kinds are seen.
    func testATrainIsDrawnAsItsRunsStock() throws {
        var world = try TimetableCheckupWorlds.taiwan(RealBranchLine.yilanLine, rules: .realistic)
        var seen: Set<String> = []
        for minute in 0..<(9 * 60) {
            try world.advance(ticks: 1)
            guard minute >= 6 * 60, minute.isMultiple(of: 10) else { continue }
            let keys = RealLineStock.setKeys(in: world)
            for train in world.trains where train.execution != nil {
                let key = try XCTUnwrap(keys[train.id], train.name)
                let model = YilanLineExpressRuns.model(of: train)
                XCTAssertEqual(key, model.flatMap(Map3DRealTrains.traFormation(model:))?.key ?? "emu800", "\(train.name) at minute \(minute), model \(model ?? "none")")
                seen.insert(key)
            }
        }
        XCTAssertTrue(seen.isSuperset(of: ["emu800", "emu3000", "puyuma"]), "\(seen.sorted())")
    }
}
