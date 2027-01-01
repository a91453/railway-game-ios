import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1336 (QUAD-TRACK-PHASE2B-A1-A3-CORE), the lanes' way through a
/// purchase: a run's lane (decision 1304) read from the real timetable's
/// file, kept when the line's stops are counted from its other end,
/// when the track a line joins names its legs, when a station's platform
/// is laid again, and through a save; a leg named three times (for no
/// lane, the stopping lane and the fast lane) stays three; and a fast run
/// that starts at a station between the line's ends does not stop at the
/// next one. A line with no lanes (the Taoyuan Airport MRT and its
/// expresses, the Osaka Loop Line and its ways round) reads and runs as
/// before, to the bit.
final class RealLineLaneRoundTripTests: XCTestCase {
    static let everyDay = "[0,1,2,3,4,5,6]"

    static func root(file: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(file)").deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// A timetable file of the made-up four-track line of
    /// ``RealLineQuadTrackTests`` (A, B, C and D): a stopping train and a
    /// fast one from A to D, the fast one passing C, and a fast one that
    /// starts at B, between the ends, and passes C too.
    static func file(lanes: Bool = true, extra: String = "") -> Data {
        func lane(_ name: String) -> String { lanes ? ",\"lane\":\"\(name)\"" : "" }
        return Data("""
        {"stops":["A","B","C","D"],"overnight":{"A":2},"runs":[
        {"train":"P1","type":"普通","calls":[["A",600,600],["B",1200,1260],["C",1860,2400],["D",3000,3000]],"days":\(everyDay)\(lane("local"))},
        {"train":"S1","type":"新快速","calls":[["A",780,780],["B",1380,1440],["C",2000,2000],["D",2580,2580]],"days":\(everyDay),"passes":["C"]\(lane("express"))},
        {"train":"S3","type":"新快速","calls":[["B",4000,4000],["C",4600,4600],["D",5200,5200]],"days":[1,2,3,4,5],"passes":["C"]\(lane("express"))}\(extra)
        ]}
        """.utf8)
    }

    /// What ``RealLineRuns/Run/lineRun(stops:reversed:)`` answered before
    /// decision 1336, written out again: no lane, and a run from a
    /// station between the ends calling at the station after it.
    static func before(_ run: RealLineRuns.Run, stops: [String], reversed: Bool) -> LineRun {
        let last = stops.count - 1
        func index(_ station: String) -> Int {
            let found = stops.firstIndex(of: station) ?? 0
            return reversed ? last - found : found
        }
        var passes = run.passes
        if run.calls.count > 1, run.calls[0].station != stops.first, run.calls[0].station != stops.last {
            passes.removeAll { $0 == run.calls[1].station }
        }
        let stopping = passes.isEmpty ? run.calls : run.calls.filter { !passes.contains($0.station) }
        return LineRun(
            from: index(run.calls[0].station), to: index(run.calls[run.calls.count - 1].station),
            times: stopping.map { LineRunTime(arrival: $0.arrival, departure: $0.departure) },
            days: run.days.reduce(0) { $0 | 1 << $1 },
            way: reversed ? run.way.map { $0 == .inner ? .outer : .inner } : run.way,
            passes: passes.map(index)
        )
    }

    // MARK: - Reading the file

    func testAFileNamesEachRunsLaneAndKind() throws {
        let runs = try RealLineRuns(data: Self.file())
        XCTAssertEqual(runs.runs.map(\.lane), [.local, .express, .express])
        XCTAssertEqual(runs.runs.map(\.kind), ["普通", "新快速", "新快速"])
        XCTAssertEqual(runs.laneConflicts.count, 0)
        // Its runs for the line: each with its lane, both ways along the stops.
        for reversed in [false, true] {
            XCTAssertEqual(runs.runs.map { $0.lineRun(stops: runs.stops, reversed: reversed).lane }, [.local, .express, .express])
        }
        // A file that names no lane has none, and a kind that is not a
        // name is read as none rather than refusing the file.
        let plain = try RealLineRuns(data: Self.file(lanes: false, extra: """
        ,{"train":"X","type":7,"calls":[["D",9000,9000],["C",9600,9600]],"days":[0]}
        """))
        XCTAssertEqual(plain.runs.map(\.lane), [nil, nil, nil, nil])
        XCTAssertEqual(plain.runs.map(\.kind), ["普通", "新快速", "新快速", nil])
        XCTAssertEqual(plain.laneConflicts.count, 0)
    }

    func testAFileWithAWrongLaneIsRefused() {
        // A lane that is not one of the two.
        XCTAssertThrowsError(try RealLineRuns(data: Self.file(lanes: false, extra: """
        ,{"train":"X","calls":[["D",9000,9000],["C",9600,9600]],"days":[0],"lane":"fast"}
        """)))
        // The same stops in the same order on two lanes, and on a lane
        // and on none: a train on its way reads its lane back from its
        // calls (decision 1304), so the line would refuse them.
        for other in [",\"lane\":\"express\"", ""] {
            XCTAssertThrowsError(try RealLineRuns(data: Self.file(extra: """
            ,{"train":"P2","calls":[["A",7000,7000],["B",7600,7660],["C",8260,8300],["D",9000,9000]],"days":[0]\(other)}
            """))) { error in
                XCTAssertTrue("\(error)".contains("P1") && "\(error)".contains("P2"), "names both trains: \(error)")
            }
        }
        // A ring's runs have no lanes.
        XCTAssertThrowsError(try RealLineRuns(data: Data("""
        {"stops":["A","B","C"],"overnight":{},"loop":true,"runs":[
        {"train":"1","calls":[["A",0,0],["B",60,60],["C",120,120]],"days":[0],"way":"inner","lane":"local"}]}
        """.utf8)))
    }

    func testKindsArePutOnTheirLanes() throws {
        let plain = try RealLineRuns(data: Self.file(lanes: false))
        let spec = RealLineQuadTrackTests.spec(express: .outer)
        let quad = QuadTrackSpec(
            line: spec.line, express: .outer, from: "A", to: "D", stations: spec.stations, depotLane: .express, lanes: ["新快速": .express]
        )
        let laned = try XCTUnwrap(plain.laned(by: quad.lane(ofKind:)))
        XCTAssertEqual(laned.runs.map(\.lane), [.local, .express, .express], "a kind not named runs on the stopping lane")
        XCTAssertEqual(laned.runs.map(\.train), plain.runs.map(\.train))
        // A run that names its own lane keeps it.
        let named = try RealLineRuns(data: Self.file())
        XCTAssertEqual(named.laned { _ in .local }?.runs.map(\.lane), [.local, .express, .express])
        // Two kinds with the same stops on different lanes: nothing is
        // put on a lane quietly.
        let clash = try RealLineRuns(data: Self.file(lanes: false, extra: """
        ,{"train":"R1","type":"快速","calls":[["A",7000,7000],["B",7600,7660],["C",8260,8300],["D",9000,9000]],"days":[0]}
        """))
        XCTAssertNil(clash.laned { $0 == "普通" ? .local : .express })
        XCTAssertNotNil(clash.laned { $0 == "新快速" ? .express : .local })
        // A ring has no lanes.
        var ring = plain
        ring.ring = true
        XCTAssertNil(ring.laned { _ in .local })
    }

    // MARK: - A fast run from a station between the ends

    /// JR West's Kyoto Line from Yamashina to Takatsuki: a special rapid
    /// that starts at Kyoto, between the line's ends, runs past Nishioji
    /// and the five stations after it to Takatsuki.
    func testAFastRunFromKyotoDoesNotStopAtNishioji() throws {
        let stops = ["山科", "京都", "西大路", "桂川", "向日町", "長岡京", "山崎", "島本", "高槻"]
        func file(lane: String) -> Data {
            let between = stops[2...7].enumerated().map { "[\"\($1)\",\(21_800 + $0 * 180),\(21_800 + $0 * 180)]" }.joined(separator: ",")
            let passes = stops[2...7].map { "\"\($0)\"" }.joined(separator: ",")
            let names = stops.map { "\"\($0)\"" }.joined(separator: ",")
            return Data("""
            {"stops":[\(names)],"overnight":{},"runs":[
            {"train":"3401M","type":"新快速","calls":[["京都",21600,21600],\(between),["高槻",22380,22380]],"days":\(Self.everyDay),"passes":[\(passes)]\(lane)}]}
            """.utf8)
        }
        let fast = try XCTUnwrap(RealLineRuns(data: file(lane: ",\"lane\":\"express\"")).runs.first)
        for reversed in [false, true] {
            let run = fast.lineRun(stops: stops, reversed: reversed)
            let index = { (name: String) in reversed ? 8 - stops.firstIndex(of: name)! : stops.firstIndex(of: name)! }
            XCTAssertEqual(run.lane, .express)
            XCTAssertEqual(run.from, index("京都"))
            XCTAssertEqual(run.to, index("高槻"))
            XCTAssertEqual(Set(run.passes), Set(stops[2...7].map(index)), "it passes Nishioji and the five after it")
            XCTAssertTrue(run.passes.contains(index("西大路")))
            XCTAssertEqual(run.times, [LineRunTime(arrival: 21_600, departure: 21_600), LineRunTime(arrival: 22_380, departure: 22_380)])
        }
        // The same run of no lane, as the Taoyuan Airport MRT's
        // expresses from Huanbei: it calls at the station after the one
        // it starts from (decision 605), as before.
        let old = try XCTUnwrap(RealLineRuns(data: file(lane: "")).runs.first)
        let run = old.lineRun(stops: stops)
        XCTAssertNil(run.lane)
        XCTAssertFalse(run.passes.contains(2), "a run of no lane from between the ends calls at the next station")
        XCTAssertEqual(run.times.count, 3)
        XCTAssertEqual(run, Self.before(old, stops: stops, reversed: false))
    }

    // MARK: - The lines sold, as before

    /// The Taoyuan Airport MRT (its expresses pass stations, some from
    /// Huanbei between the ends) and the Osaka Loop Line (a ring, its
    /// runs each way round), from the game's own files: no lane, and
    /// every run the game's run it was before.
    func testTheAirportLineAndTheLoopLineReadAsBefore() throws {
        let files = ["RailwayGameApp/Resources/RealRailways/metro_runs.json": "tymc:A", "RailwayGameApp/Resources/MapPacks/kansai/metro_runs.json": "jrwest:O"]
        for (path, id) in files.sorted(by: { $0.key < $1.key }) {
            let lines = try RealLineRuns.metroLines(data: Data(contentsOf: Self.root().appendingPathComponent(path)))
            let line = try XCTUnwrap(lines[id], id)
            XCTAssertFalse(line.runs.isEmpty, id)
            XCTAssertTrue(line.runs.allSatisfy { $0.lane == nil }, "\(id) has no lanes")
            XCTAssertEqual(line.laneConflicts.count, 0, id)
            for reversed in [false, true] {
                for run in line.runs {
                    XCTAssertEqual(run.lineRun(stops: line.stops, reversed: reversed), Self.before(run, stops: line.stops, reversed: reversed), "\(id) \(run.train)")
                }
            }
            // Every file's lines read, none refused for a lane: only the
            // JR Kyoto and Kobe lines' runs have them (decision 2549).
            let laned = Set(lines.filter { $0.value.runs.contains { $0.lane != nil } }.keys)
            XCTAssertEqual(laned, id == "jrwest:O" ? ["jrwest:A"] : [], path)
        }
        // The airport line's expresses from between the ends still call
        // at the station after the one they start from.
        let airport = try XCTUnwrap(RealLineRuns.metroLines(data: Data(contentsOf: Self.root().appendingPathComponent("RailwayGameApp/Resources/RealRailways/metro_runs.json")))["tymc:A"])
        let fromBetween = airport.runs.filter { run in
            run.calls.count > 1 && run.calls[0].station != airport.stops.first && run.calls[0].station != airport.stops.last && run.passes.contains(run.calls[1].station)
        }
        XCTAssertFalse(fromBetween.isEmpty, "the airport line has expresses from between its ends")
        for run in fromBetween {
            let second = try XCTUnwrap(airport.stops.firstIndex(of: run.calls[1].station))
            XCTAssertFalse(run.lineRun(stops: airport.stops).passes.contains(second), run.train)
        }
        // The loop line is a ring, each run one way round it, turned with
        // the stops.
        let loop = try XCTUnwrap(RealLineRuns.metroLines(data: Data(contentsOf: Self.root().appendingPathComponent("RailwayGameApp/Resources/MapPacks/kansai/metro_runs.json")))["jrwest:O"])
        XCTAssertTrue(loop.ring)
        XCTAssertNil(loop.laned { _ in .local }, "a ring is never put on lanes")
        let ways = Set(loop.runs.compactMap(\.way))
        XCTAssertEqual(ways, [.inner, .outer])
        for run in loop.runs.prefix(40) {
            let there = run.lineRun(stops: loop.stops), last = loop.stops.count - 1
            XCTAssertEqual(RealLineLaying.turned(there, last: last), run.lineRun(stops: loop.stops, reversed: true), run.train)
            XCTAssertEqual(RealLineLaying.turned(RealLineLaying.turned(there, last: last), last: last), there, run.train)
        }
    }

    // MARK: - Turned with the stops

    func testARunTurnedTwiceIsItself() throws {
        let runs = try RealLineRuns(data: Self.file())
        let last = runs.stops.count - 1
        for run in runs.runs {
            let there = run.lineRun(stops: runs.stops)
            let back = RealLineLaying.turned(there, last: last)
            // Counted from the other end, the same run: its lane and the
            // stops it passes with it.
            XCTAssertEqual(back, run.lineRun(stops: runs.stops, reversed: true), run.train)
            XCTAssertEqual(back.lane, there.lane)
            XCTAssertEqual(back.passes, there.passes.map { last - $0 })
            XCTAssertEqual(back.times, there.times)
            XCTAssertEqual(RealLineLaying.turned(back, last: last), there, run.train)
            XCTAssertEqual(run.lineRun(stops: runs.stops.reversed(), reversed: true), there, "the stops the other way round and counted back: \(run.train)")
        }
    }

    // MARK: - A leg named three times

    /// A station with five platforms on five tracks, and two others.
    static func fivePlatforms() throws -> (network: RailwayNetwork, platforms: [TrackPlatform], stops: [StationID]) {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 1_000_000_000))
        for track in 0..<5 {
            let y = Int64(8_192 + track * 320)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: y)), b = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: y))
            _ = try world.buildTrackEdge(from: a, to: b)
        }
        let before = try world.buildStation(named: "R", at: PlanPoint(x: 10_000, y: 4_000))
        let station = try world.buildStation(named: "S", at: PlanPoint(x: 10_000, y: 12_000))
        let after = try world.buildStation(named: "T", at: PlanPoint(x: 10_000, y: 20_000))
        for edge in 1...5 { try world.addTrackPlatform(station.id, on: .edge(edge), from: 0, to: 100) }
        return (world.network, (1...5).map { TrackPlatform(station: station.id, edge: .edge($0), start: 0, end: 100) }, [before.id, station.id, after.id])
    }

    func testThreePreferencesOfOneLegStayThreeThroughEachRegrouping() throws {
        let (network, platforms, stops) = try Self.fivePlatforms()
        let p = platforms[0], p2 = platforms[1], q = platforms[2], q2 = platforms[3]
        let three = [
            LineRoutePreference(from: 0, to: 1, platform: p),
            LineRoutePreference(from: 0, to: 1, platform: p, lane: .local),
            LineRoutePreference(from: 0, to: 1, platform: q, lane: .express),
        ]
        func keys(_ preferences: [LineRoutePreference]) -> [String] {
            preferences.map { "\($0.from)>\($0.to) \($0.lane?.rawValue ?? "none")" }
        }
        let expected = ["0>1 none", "0>1 local", "0>1 express"]

        // A platform laid again (the rebuild's): each of the three legs
        // into it goes to the new one, with its lane; the fast lane's,
        // into another platform, is as it was.
        let moved = RealLineRebuild.moved(three, from: [p], to: [p2])
        XCTAssertEqual(keys(moved), expected)
        XCTAssertEqual(moved.map(\.platform), [p2, p2, q])
        XCTAssertEqual(RealLineRebuild.moved(three, from: [q, p], to: [q2, p2]).map(\.platform), [p2, p2, q2])
        XCTAssertEqual(RealLineRebuild.moved(three, from: [], to: []), three)

        // The legs a purchase names beside those of the track it joins:
        // only the same leg of the same lane gives way.
        let own = [LineRoutePreference(from: 0, to: 1, platform: p), LineRoutePreference(from: 2, to: 1, platform: p2)]
        let express = LineRoutePreference(from: 0, to: 1, platform: q, lane: .express)
        XCTAssertEqual(keys(RealLineLaying.legs(own: own, onTrack: [express])), ["0>1 none", "2>1 none", "0>1 express"], "a lane's leg does not take the place of the leg of no lane")
        let theirs = LineRoutePreference(from: 0, to: 1, platform: p2)
        XCTAssertEqual(RealLineLaying.legs(own: own, onTrack: [theirs, express]).map(\.platform), [p2, p2, q], "the joined track's leg of no lane does")
        XCTAssertEqual(RealLineLaying.legs(own: own, onTrack: []), own)

        // Kept to their own platforms (decision 1281) at a station with
        // another line's platform: each lane lists its own lane's
        // platforms, never the other's.
        let both = three + [
            LineRoutePreference(from: 2, to: 1, platform: p2),
            LineRoutePreference(from: 2, to: 1, platform: p2, lane: .local),
            LineRoutePreference(from: 2, to: 1, platform: q2, lane: .express),
        ]
        let kept = RealLineLaying.keptToOwnPlatforms(both, stops: stops, in: network)
        XCTAssertEqual(keys(kept), expected + ["2>1 none", "2>1 local", "2>1 express"])
        XCTAssertEqual(kept.map(\.platform), both.map(\.platform))
        XCTAssertEqual(kept.map(\.alternates), [[p2], [p2], [q2], [p], [p], [q]])
        // With no lanes, one list a station, as before.
        let plain = [LineRoutePreference(from: 0, to: 1, platform: p), LineRoutePreference(from: 2, to: 1, platform: p2)]
        XCTAssertEqual(RealLineLaying.keptToOwnPlatforms(plain, stops: stops, in: network).map(\.alternates), [[p2], [p]])

        // The standing alternates and the legs past stations (decision
        // 1147) keep them too.
        let runs = [LineRun(from: 0, to: 2, times: [LineRunTime(arrival: 0, departure: 0), LineRunTime(arrival: 120, departure: 120)], passes: [1], lane: .express)]
        let onward = [LineRoutePreference(from: 1, to: 2, platform: q2), LineRoutePreference(from: 1, to: 2, platform: q2, lane: .express)]
        XCTAssertEqual(keys(RealLineLaying.standingAlternates(of: runs, preferences: three, platformsOf: [1: [p, q]], stops: 3)), expected)
        XCTAssertEqual(keys(RealLineLaying.passingLegs(of: runs, preferences: three + onward)), ["0>2 express"])
    }

    // MARK: - From the file to the line built, and through a save

    func testLanesGoFromTheFileThroughThePurchaseAndASave() throws {
        let timetable = try RealLineRuns(data: Self.file())
        let laid = try RealLineQuadTrackTests.laying(express: .outer)
        var world = try RealLineQuadTrackTests.emptyWorld()
        let runs = timetable.runs.map { $0.lineRun(stops: timetable.stops) }
        _ = try RealLineQuadTrackTests.laying(in: world).build(RealLineQuadTrackTests.acquisition(laid, runs: runs), in: &world)
        let line = try XCTUnwrap(world.lines.first)
        let last = timetable.stops.count - 1

        // The line's runs: the file's, counted from the line's first stop
        // (the purchase's last), each with its lane.
        XCTAssertEqual(line.runs, timetable.runs.map { $0.lineRun(stops: timetable.stops, reversed: true) })
        XCTAssertEqual(line.runs.map(\.lane), [.local, .express, .express])
        // The fast run from B, between the ends: B to D past C, and the
        // line names that leg by its whole way on the fast lane's track.
        let fromBetween = line.runs[2]
        XCTAssertEqual([fromBetween.from, fromBetween.to, fromBetween.passes.first], [last - 1, 0, last - 2])
        XCTAssertEqual(fromBetween.times.count, 2, "it does not stop at C")
        let leg = try XCTUnwrap(line.routePreferences.first { $0.from == last - 1 && $0.to == 0 && $0.lane == .express })
        XCTAssertFalse(leg.tracks.isEmpty)
        XCTAssertEqual(leg.tracks.last?.edge, leg.platform.edge)

        // A to B and back, where both lanes stop: three preferences each
        // way, of no lane, the stopping lane and the fast lane.
        for (from, to) in [(last, last - 1), (last - 1, last)] {
            let named = line.routePreferences.filter { $0.from == from && $0.to == to }
            XCTAssertEqual(Set(named.map(\.lane)), [nil, .local, .express], "\(from) to \(to)")
            XCTAssertEqual(named.count, 3)
        }
        XCTAssertTrue(RealLineRebuild.runsOnLanes(line), "a line on lanes is not rebuilt as a two-track station")

        // A platform of B's laid again: the line takes the legs moved,
        // each still its lane's.
        let b = line.stops[last - 1]
        let into = try XCTUnwrap(line.routePreferences.first { $0.from == last && $0.to == last - 1 && $0.lane == nil })
        let other = try XCTUnwrap(world.network.platforms(of: b).first { $0 != into.platform })
        let moved = RealLineRebuild.moved(line.routePreferences, from: [into.platform], to: [other])
        XCTAssertEqual(moved.map(\.lane), line.routePreferences.map(\.lane))
        XCTAssertEqual(moved.filter { $0.from == last && $0.to == last - 1 && $0.lane != .express }.map(\.platform), [other, other])
        var relaid = world
        try relaid.setLineRoutePreferences(line.id, to: moved)
        XCTAssertEqual(relaid.line(id: line.id)?.routePreferences, moved)

        // Through a save: the runs and every preference, lane for lane.
        for saved in [world, relaid] {
            let reopened = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: saved))).world
            let before = try XCTUnwrap(saved.line(id: line.id)), after = try XCTUnwrap(reopened.line(id: line.id))
            XCTAssertEqual(after.runs, before.runs)
            XCTAssertEqual(after.routePreferences, before.routePreferences)
            XCTAssertEqual(after.runs.map(\.lane), [.local, .express, .express])
        }

        // The same file with no lanes, on a line of no lanes: as before
        // decision 1336, the run from B calls at C.
        let plain = try RealLineRuns(data: Self.file(lanes: false))
        XCTAssertEqual(plain.runs.map { $0.lineRun(stops: plain.stops) }, plain.runs.map { Self.before($0, stops: plain.stops, reversed: false) })
        XCTAssertEqual(plain.runs[2].lineRun(stops: plain.stops).passes, [])
    }
}
