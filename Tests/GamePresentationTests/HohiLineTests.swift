import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1144 (HOHI-LINE): JR Kyushu's Hohi Line from Kumamoto over Aso
/// to Oita, the second conventional JR line on Japan's map, in the
/// Relay Kamome's system (`jrkyushu`) but sold by itself: single track,
/// wired only from Kumamoto to Higo-Ozu, run by the KiHa 185 and the
/// ASO BOY! (decision 1152, continued) to JR
/// Kyushu's timetable of its limited expresses. Its day's
/// lateness is the checkup's (`TimetableCheckupAllBoughtTests.testHohiLine`).
@MainActor
final class HohiLineTests: XCTestCase {
    static let id = "jrkyushu:HH"
    static let stops = ["熊本", "新水前寺", "肥後大津", "瀨田", "立野", "立野折返線", "阿蘇", "宮地", "波野", "豐後荻", "豐後竹田", "緒方", "三重町", "大分"]
    /// Decision 1161 (TATENO-ZIGZAG): the switchback's two stops, Tateno's
    /// station and the dead end above it, where every train reverses; the
    /// dead end is no station, only a stop of the line.
    static let switchback = ["立野", "立野折返線"]
    static let signal = "立野折返線"
    /// The loops where the limited expresses meet, which none calls at.
    static let passed: Set = ["瀨田", "波野"]

    /// Its thirteen stations with their English names and the dead end
    /// above Tateno, on 1,067 mm track;
    /// the Kyushu Odan Express three times each way from end to end, the
    /// ASO BOY! twice each way from Kumamoto to Miyaji, at the timetable's
    /// times, every train passing Seta and Namino; decision 1164: ten local
    /// trains east of Miyaji, calling at every station of the game's.
    func testThePackHasTheLine() throws {
        XCTAssertEqual(FukuokaRailwaysTests.open.issues, [])
        let railways = try FukuokaRailwaysTests.railways()
        let lines = railways.lines.filter { $0.lineKey == "jrkyushu|HH" }
        XCTAssertFalse(lines.isEmpty)
        XCTAssertTrue(lines.allSatisfy { $0.system.id == "jrkyushu" })
        let stations = railways.stations.filter { $0.system.id == "jrkyushu" && Self.stops.contains($0.chinese) }
        XCTAssertEqual(stations.map(\.chinese).sorted(), Self.stops.sorted())
        XCTAssertEqual(stations.first { $0.chinese == "豐後竹田" }?.english, "Bungo-Taketa")
        XCTAssertEqual(stations.first { $0.chinese == "豐後竹田" }?.japanese, "豊後竹田")
        XCTAssertEqual(stations.first { $0.chinese == "肥後大津" }?.english, "Higo-Ozu")
        XCTAssertEqual(stations.first { $0.chinese == "波野" }?.english, "Namino")

        let runs = try XCTUnwrap(railways.metroRuns[Self.id])
        XCTAssertEqual(runs.stops, Self.stops)
        let all = runs.runs.filter { !$0.positioning }
        XCTAssertEqual(all.count, 20)
        // The limited expresses, those from Kumamoto; decision 1164: the
        // locals, east of Miyaji, stop at every station and pass none.
        let real = all.filter { [$0.calls.first?.station, $0.calls.last?.station].contains("熊本") }
        XCTAssertEqual(real.count, 10)
        let locals = all.filter { !real.contains($0) }
        XCTAssertTrue(locals.allSatisfy { $0.passes.isEmpty && $0.calls.contains { $0.station == "宮地" } && !$0.calls.contains { $0.station == "阿蘇" } })
        XCTAssertEqual(locals.filter { $0.calls.contains { $0.station == "大分" || $0.station == "三重町" } }.count, 2)
        let whole = real.filter { $0.calls.count == Self.stops.count }
        // Decision 1161: every train calls at the dead end above Tateno,
        // between Tateno and Aso, to reverse; none has passengers there.
        XCTAssertTrue(real.allSatisfy { run in
            let calls = run.calls.map(\.station)
            guard let at = calls.firstIndex(of: Self.signal), at > 0, at < calls.count - 1 else { return false }
            return Set([calls[at - 1], calls[at + 1]]) == ["立野", "阿蘇"] && !run.passes.contains(Self.signal)
        })
        XCTAssertEqual(runs.tracks[Self.signal], 1)
        XCTAssertEqual(stations.first { $0.chinese == Self.signal }?.english, "Tateno Switchback")
        XCTAssertEqual(RealBranchLine.zigzags[Self.id]?.stops, Set(Self.switchback))
        XCTAssertEqual(RealBranchLine.zigzags[Self.id]?.signals, [Self.signal])
        XCTAssertEqual(whole.count, 6, "the Kyushu Odan Express, three each way")
        let miyaji = real.filter { [$0.calls.first?.station, $0.calls.last?.station].contains("宮地") }
        XCTAssertEqual(miyaji.count, 4, "the ASO BOY!, two each way")
        XCTAssertTrue(miyaji.allSatisfy { [$0.calls.first?.station, $0.calls.last?.station].contains("熊本") })
        // Every train passes Seta and Namino but where it waits there for
        // one the other way: the ASO BOY! 1, the Odan 3 and the Odan 6.
        XCTAssertTrue(real.allSatisfy { Set($0.passes).isSubset(of: Self.passed) })
        let waits = real.flatMap { run in run.calls.map(\.station).filter { Self.passed.contains($0) && !run.passes.contains($0) } }
        XCTAssertEqual(waits.sorted(), ["波野", "波野", "瀨田"])
        // The Kyushu Odan 1 leaves Kumamoto at 8:25 and reaches Oita at
        // 11:49 (the 2026-03-14 timetable).
        let first = try XCTUnwrap(whole.first { $0.calls.first?.station == "熊本" && $0.calls.first?.departure == 8 * 3600 + 25 * 60 })
        XCTAssertEqual(first.calls.last?.arrival, 11 * 3600 + 49 * 60)

        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .cape)
        XCTAssertTrue(RealBranchLine.singleTrackUrban.contains(Self.id))
        let bundles = try FukuokaRailwaysTests.fukuoka().realLineListings.map { $0.bundle.lines.map(\.id) }
            .filter { $0.contains(Self.id) }
        XCTAssertEqual(bundles, [[Self.id]], "sold by itself")
    }

    /// Bought alone from a new game begun round Kumamoto: sets of four cars on 1,067 mm
    /// track, its thirteen stations and the signal station above Tateno, its
    /// trains reversing at both (decision 1161), and a whole day with every
    /// train sent and none in a deadlock.
    func testTheLineIsBoughtAloneAndRunsItsDay() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.map(\.id) == [Self.id] }, "sold by itself")
        XCTAssertTrue(listing.isBuyable)

        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        XCTAssertEqual(real.cars, 4, "the ASO BOY!'s four")
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem)
        let acquisition = try XCTUnwrap(offer.acquisition)
        XCTAssertEqual(acquisition.cars, 4)
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")

        let world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: Self.id))
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
        XCTAssertFalse(line.isHighSpeed)
        XCTAssertEqual(line.stops.compactMap { world.station(id: $0)?.name }.sorted(), Self.stops.sorted())
        XCTAssertEqual(line.runs.count, 22, "decision 1164: twenty trains and two empty runs to Mie-machi and Oita at night")
        for id in line.trains {
            XCTAssertEqual(try XCTUnwrap(world.train(id: id)).cars, 4)
        }
        let track = Set(try XCTUnwrap(bought.track))
        let edges = world.network.edges.filter { track.contains($0.id) }
        XCTAssertEqual(Set(edges.map(\.gauge)), [.cape])

        // Decision 1161: the switchback. The dead end above Tateno is a
        // signal station, closed to passengers; the line's trains turn
        // back there and at Tateno, up the line and down it; nothing else
        // of the general purchase is lost: no mountain track, the real
        // line's short bridges, a loop at Tateno.
        let signals = world.stations.filter(\.isSignal)
        XCTAssertEqual(signals.map(\.name), [Self.signal])
        XCTAssertTrue(signals.allSatisfy { $0.operationMode == .closed && line.stops.contains($0.id) })
        let journey = try XCTUnwrap(world.lineJourney(line.id))
        let turned = journey.intermediateTurnbacks.compactMap { world.station(id: line.stops[journey.legs[$0].from])?.name }
        XCTAssertEqual(turned.sorted(), (Self.switchback + Self.switchback).sorted(), "each once up the line and once down it")
        XCTAssertFalse(edges.contains(where: \.mountain))
        XCTAssertTrue(edges.contains { $0.structure == .bridge }, "the real line's short bridges")
        let main = try XCTUnwrap(acquisition.pieces.first)
        XCTAssertEqual(main.folds?.count, 2)
        for name in Self.switchback {
            let station = try XCTUnwrap(world.stations.first { $0.name == name })
            XCTAssertEqual(world.network.platforms(of: station.id).count, name == Self.signal ? 1 : 2, name)
            // Each of its tracks ends past it: no way leads on.
            for platform in world.network.platforms(of: station.id) {
                XCTAssertTrue(Self.endsInADeadEnd(platform.edge, in: world.network), name)
            }
        }

        var played = world
        var stuck = 0
        var drawn = Set<String>()
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            if !played.deadlockedTrains().isEmpty { stuck += 1 }
            drawn.formUnion(RealLineStock.setKeys(in: played).values)
        }
        XCTAssertEqual(stuck, 0, "minutes of the day with a deadlock")
        // Decision 1152 (continued) & decision 1773: drawn as the Kyushu
        // Odan's KiHa 185, the morning Kumamoto–Miyaji runs as ASO BOY!, the
        // afternoon runs as Kawasemi Yamasemi; decision 1164: the locals as
        // the KiHa 220 and the KiHa 200.
        XCTAssertEqual(drawn, [Map3DKyushuKiha185.key, Map3DKyushuAsoboy.key, Map3DKyushuKawasemiYamasemi.key,
                               Map3DKyushuKiha200.key, Map3DKyushuKiha200.key220])
        let after = try XCTUnwrap(played.line(id: line.id))
        XCTAssertEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, 22, "every run of the day sent")
    }

    /// On request (`TATENO_PLAN=<file>`): the track laid within 2.5 km of
    /// Tateno, each edge's centre line sampled every 10 m with its height
    /// and what carries it, and the stations' platforms, as JSON, for the
    /// plan the pull request shows (decision 1161).
    func testWritesTheSwitchbacksPlan() throws {
        guard let file = ProcessInfo.processInfo.environment["TATENO_PLAN"] else { throw XCTSkip("Set TATENO_PLAN=<file>.") }
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let tateno = try XCTUnwrap(world.stations.first { $0.name == "立野" })
        let reach = Int64(2_500) * WorldCoordinate.unitsPerMetre
        func near(_ point: PlanPoint) -> Bool { abs(point.x - tateno.location.x) < reach && abs(point.y - tateno.location.y) < reach }
        var edges: [[String: Any]] = []
        for edge in world.network.edges {
            guard let geometry = world.trackGeometry(of: edge.id), near(geometry.location(at: 0).position.plan) else { continue }
            let step = 10 * WorldCoordinate.unitsPerMetre
            let at = Array(stride(from: Int64(0), to: geometry.length, by: Int(step))) + [geometry.length]
            edges.append([
                "id": edge.id.networkNumber ?? -1, "structure": edge.structure.rawValue,
                "points": at.map { distance -> [Int64] in
                    let position = geometry.location(at: distance).position
                    return [position.x - tateno.location.x, position.y - tateno.location.y, position.z]
                },
            ])
        }
        let platforms = world.stations.filter { near($0.location) }.flatMap { station in
            world.network.platforms(of: station.id).compactMap { platform -> [String: Any]? in
                guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
                let a = geometry.location(at: platform.start).position, b = geometry.location(at: platform.end).position
                return ["station": station.name, "signal": station.isSignal,
                        "from": [a.x - tateno.location.x, a.y - tateno.location.y], "to": [b.x - tateno.location.x, b.y - tateno.location.y]]
            }
        }
        let data = try JSONSerialization.data(withJSONObject: ["unitsPerMetre": WorldCoordinate.unitsPerMetre, "edges": edges, "platforms": platforms])
        try data.write(to: URL(fileURLWithPath: file))
    }

    /// Whether the track `edge` is on leads, within some forty nodes, to a
    /// dead end: a switchback's tail, its loop's two ends on it.
    static func endsInADeadEnd(_ edge: TrackEdgeID, in network: RailwayNetwork) -> Bool {
        var degree: [TrackNodeID: Int] = [:]
        for edge in network.edges {
            degree[edge.from, default: 0] += 1
            degree[edge.to, default: 0] += 1
        }
        guard let start = network.edge(edge) else { return false }
        var seen: Set<TrackEdgeID> = [edge]
        var queue = [start.from, start.to]
        var visited: Set<TrackNodeID> = []
        var ends = 0
        // Nearest first, so the search does not wander off down the line.
        while !queue.isEmpty {
            let node = queue.removeFirst()
            guard visited.insert(node).inserted else { continue }
            if degree[node] == 1 { ends += 1 }
            guard visited.count < 40 else { return ends > 0 }
            for next in network.edges where (next.from == node || next.to == node) && seen.insert(next.id).inserted {
                queue.append(next.from == node ? next.to : next.from)
            }
        }
        return ends > 0
    }

    /// A game on the map laid before decision 1115, whose east edge is at
    /// 131.33° E, does not hold Bungo-Taketa or Oita: the line is not
    /// offered there.
    func testAnOldMapIsNotOfferedTheLine() throws {
        let session = try KyushuShinkansenOldMapTests.oldFukuoka()
        let listing = session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.id } }
        XCTAssertFalse(listing?.isBuyable ?? false)
    }
}
