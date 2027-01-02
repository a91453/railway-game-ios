import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// The high-speed demo's real day (decisions 197, 221 and 228), from 07:00
/// to half past seven the next morning, minute by minute: its sets keep to
/// the real day, never two on one track at once, and stand in the depots at
/// night. A class of its own, as a day takes minutes in a debug build: CI
/// runs it in a shard of its own (`campaigns-16`, `.github/scripts/swift-shards.sh`).
final class HighSpeedDemoDayTests: XCTestCase {
    /// The game as it runs, from 07:00 to half past seven the next morning,
    /// minute by minute (decision 228), as the tests of the real day read
    /// it. Run once for them: a day takes some minutes in a debug build.
    struct Day {
        /// Two sets on one edge at once, from 07:00 to 03:00: the minute,
        /// the sets, the edge and how far they overlap.
        var overlaps: [String] = []
        /// A set running against its way's track.
        var against: [String] = []
        var seen = (down: 0, up: 0)
        /// How late each set ran at most, in seconds, on a run.
        var late: [String: Int64] = [:]
        /// At 04:00 (after overnight depot transfers arrive and before the
        /// first morning pull-outs), every set that is still moving, shares a
        /// track with another, or stands outside the depots and Zuoying's
        /// southern overflow platforms.
        var night: [String] = []
        /// How many sets stood at each station or depot at 04:00.
        var nightStanding: [String: Int] = [:]
        /// How many train-minutes each depot held sets over the day.
        var depotMinutes: [String: Int] = [:]
        /// Each time a set calling at a station between the ends, where its
        /// run neither starts nor ends, stood on a through track there
        /// (decision 518), but at the island stations: the minute it was
        /// first seen, the set, the station and its way, that way's loop
        /// platforms there, and the minutes it stood there.
        var onTheThroughTrack: [String: (seen: String, train: TrainID, loops: Set<TrackEdgeID>, first: Int64, last: Int64)] = [:]
        /// The sets on each loop platform, minute by minute.
        var onTheLoops: [TrackEdgeID: [Int64: Set<TrainID>]] = [:]
        var world: GameWorld
    }

    /// Taipei and Banqiao, whose platforms serve the through tracks too:
    /// Taipei's as the real island platforms, Banqiao's its only two.
    private static let islandStations: Set<Int> = [1, 2]

    private static let day: Result<Day, Error> = Result {
        var world = try HighSpeedDemoTests.opened.get()
        let tracks = try HighSpeedDemoTests.built.get().tracks
        var day = Day(world: world)
        let through = Set((tracks.through.south + tracks.through.north).map(\.edge))
        var stationOf: [TrackEdgeID: StationID] = [:]
        for platform in world.network.platforms { stationOf[platform.edge] = platform.station }
        let stations = tracks.stations
        let loopEdges = tracks.loops.south.union(tracks.loops.north)
        // Decision 2354: whether a train is where it turns back between the
        // ends, within 1.5 km (its loops and crossovers) of the station its
        // run begins or ends at: Taichung and Taipei. On its way in or out
        // it runs along the platform's track the other way than those that
        // go on. The demo's own line of runs turning there, which had these
        // edges planned both ways, is now part of the one line.
        func turnsBack(_ train: Train) -> Bool {
            guard case .onEdge(let traversal, let offset)? = train.position, let geometry = world.trackGeometry(of: traversal.edge) else { return false }
            let at = geometry.location(at: traversal.direction == .forward ? offset : geometry.length - offset).position
            return [train.timetable.first, train.timetable.last].compactMap(\.self).contains { call in
                guard let index = stations.firstIndex(of: call.station), index > 0, index < stations.count - 1,
                      let point = world.station(id: call.station)?.point else { return false }
                return WorldVector(x: Double(at.x - point.x), y: Double(at.y - point.y)).length < 1_500 * HighSpeedDemoTests.metre
            }
        }
        // Decision 2354: whether a train that runs against its way's track
        // has no other way: within 1.5 km of the end station or the depot
        // its run begins or ends at, where every way there is from the
        // platform or siding it set out from to its call runs along that
        // edge that way. So it is out of a platform's track that ends at
        // the buffers, as Zuoying's do, over the turnouts before it, and
        // to the depot beside them. Asked once for each.
        var onlyWays: [String: Bool] = [:]
        func hasNoOtherWay(_ train: Train, from start: TrainPosition?) -> Bool {
            guard case .travellingToStop(let stop, _)? = train.execution, stop > 0, let start,
                  case .onEdge(let traversal, let offset)? = train.position, let geometry = world.trackGeometry(of: traversal.edge) else { return false }
            let at = geometry.location(at: traversal.direction == .forward ? offset : geometry.length - offset).position
            let isNear = [train.timetable[stop - 1], train.timetable[stop]].contains { call in
                guard let station = world.station(id: call.station), station.isDepot || [stations.first, stations.last].contains(station.id) else { return false }
                return WorldVector(x: Double(at.x - station.point.x), y: Double(at.y - station.point.y)).length < 1_500 * HighSpeedDemoTests.metre
            }
            guard isNear else { return false }
            let call = train.timetable[stop].station
            let key = "\(start) \(call) \(traversal)"
            if let known = onlyWays[key] { return known }
            guard case .onEdge(let stood, let head) = start, let edge = world.network.edge(stood.edge) else { return false }
            // It may turn back where it stood.
            let onlyWay = [start, .onEdge(stood.reversed, offset: min(edge.length, edge.length - head + train.length))].allSatisfy {
                world.trafficPath(from: $0, toStation: call, length: train.length, berthPenalty: [:], edgePenalty: [:], forbidden: [traversal]) == nil
            }
            onlyWays[key] = onlyWay
            return onlyWay
        }
        // Where each train last stood at a call.
        var stoodAt: [TrainID: TrainPosition] = [:]
        for _ in 0..<(24 * 60 + 30) {
            for train in world.trains {
                if case .travellingToStop? = train.execution { continue }
                stoodAt[train.id] = train.position
            }
            try world.advance(ticks: 1)
            let minute = world.clock.now.minute
            for train in world.trains {
                for stretch in world.bodyStretches(of: train) where loopEdges.contains(stretch.traversal.edge) {
                    day.onTheLoops[stretch.traversal.edge, default: [:]][minute, default: []].insert(train.id)
                }
            }
            for train in world.trains {
                guard case .waitingAtStop(let stop, let cycle)? = train.execution, case .onEdge(let traversal, _)? = train.position,
                      stop > 0, train.call(after: stop, cycle: cycle) != nil,
                      through.contains(traversal.edge), let station = stationOf[traversal.edge],
                      let index = stations.firstIndex(of: station), index > 0, index < stations.count - 1,
                      !HighSpeedDemoDayTests.islandStations.contains(index)
                else { continue }
                let southbound = tracks.south[traversal.edge] != nil
                let key = "\(train.name) \(stop) \(cycle)"
                let loops = Set(world.network.platforms(of: station).map(\.edge).filter { (southbound ? tracks.loops.south : tracks.loops.north).contains($0) })
                if let stand = day.onTheThroughTrack[key] {
                    day.onTheThroughTrack[key]?.last = max(stand.last, minute)
                } else {
                    let seen = "\(minute / 60 % 24):\(String(format: "%02d", minute % 60)) \(train.name) at \(world.station(id: station)?.name ?? "?"), \(southbound ? "southbound" : "northbound")"
                    day.onTheThroughTrack[key] = (seen, train.id, loops, minute, minute)
                }
            }
            for train in world.trains where train.execution == nil {
                if let station = world.stationsStoppedAt(by: train.id).first.flatMap({ world.station(id: $0) }), station.isDepot {
                    day.depotMinutes[station.name, default: 0] += 1
                }
            }
            if minute == 1_440 + 4 * 60 {
                var sidings: Set<TrackEdgeID> = []
                var zuoyingOverflow = 0
                for train in world.trains {
                    let at = world.stationsStoppedAt(by: train.id).first.flatMap { world.station(id: $0) }
                    if train.execution != nil {
                        day.night.append("\(train.name) is still moving at 04:00")
                    } else if let at {
                        day.nightStanding[at.name, default: 0] += 1
                        if !at.isDepot {
                            if at.name == "Zuoying" {
                                zuoyingOverflow += 1
                            } else {
                                day.night.append("\(train.name) is at \(at.name) instead of a depot at 04:00")
                            }
                        }
                    } else {
                        day.night.append("\(train.name) stands nowhere at 04:00")
                    }
                    if case .onEdge(let traversal, _)? = train.position, !sidings.insert(traversal.edge).inserted {
                        day.night.append("\(train.name) shares a track at 04:00")
                    }
                }
                if zuoyingOverflow > 3 {
                    day.night.append("\(zuoyingOverflow) sets stand on Zuoying's platforms at 04:00 (at most 3 overflow expected)")
                }
            }
            if minute <= 1_440 + 4 * 60 {
                for overlap in overlaps(in: world) {
                    let names = [overlap.trains.0, overlap.trains.1].map { world.train(id: $0)?.name ?? "?" }
                    day.overlaps.append("\(minute / 60 % 24):\(minute % 60) \(names[0]) and \(names[1]) on \(overlap.edge), \(overlap.length / Int64(HighSpeedDemoTests.metre)) m")
                }
            }
            for train in world.trains where train.execution != nil {
                day.late[train.name] = max(day.late[train.name] ?? 0, world.lateness(of: train.id) ?? 0)
                guard case .onEdge(let traversal, _)? = train.position else { continue }
                if tracks.isAgainst(traversal), !turnsBack(train), !hasNoOtherWay(train, from: stoodAt[train.id]) { day.against.append("\(train.name) at minute \(minute)") }
                if tracks.southbound.contains(traversal.edge) { day.seen.down += 1 }
                if tracks.northbound.contains(traversal.edge) { day.seen.up += 1 }
            }
        }
        day.world = world
        return day
    }

    /// The game as it runs, from 07:00 to half past seven the next morning:
    /// no set runs against its way's track, so no two sets going opposite
    /// ways are ever on the same track (but where sets turn back, or there
    /// is no other way out of a platform at the end); both
    /// tracks are used all day; no set is more than a few minutes late
    /// (decision 228: a set held up by the one ahead goes on at its pace);
    /// no run is dropped; and the next morning's runs leave again (decision
    /// 197).
    func testItsSetsKeepToTheRealDay() throws {
        let day = try Self.day.get()
        XCTAssertEqual(day.against, [], "against its way's track")
        XCTAssertGreaterThan(day.seen.down, 5_000)
        XCTAssertGreaterThan(day.seen.up, 5_000)
        let latest = day.late.values.max() ?? 0
        XCTAssertLessThan(latest, Self.latestAllowed, "\(day.late.filter { $0.value >= Self.latestAllowed })")
        let world = day.world
        XCTAssertEqual(world.clock.now.minute % 1_440, 7 * 60 + 30)
        let now = world.clock.now.seconds - GameTime.secondsPerDay
        for line in world.lines {
            for (index, run) in line.runs.enumerated() {
                let day: Int64 = run.times[0].departure + LineRun.latestDispatch < now ? 1 : 0
                XCTAssertGreaterThanOrEqual(line.runDays[index] ?? -1, day, "\(line.name): the run leaving at \(run.times[0].departure / 60) min")
            }
        }
    }

    /// How late a set may run at most over the day (decision 228): the
    /// spacing rules hold a set behind the one ahead for a few minutes where
    /// the game's runs close up on the real day's spacing.
    static let latestAllowed: Int64 = 30 * 60

    /// Decision 518: a set that calls at a station between the ends
    /// stands on a loop beside the through track, as at the real side
    /// platforms, and leaves the through track to the sets that pass; on
    /// the through track only while every loop of its way there is taken
    /// (Taipei and Banqiao, whose island platforms serve the through
    /// tracks, aside). So none stands there while a loop of its way stays
    /// empty from a clearance (``GameWorld/platformClearance``) before it
    /// came to a clearance after it left: a loop another set is due on,
    /// or has only just left, is taken (decision 228).
    func testCallingSetsStandOnTheLoops() throws {
        let day = try Self.day.get()
        let clearance = GameWorld.platformClearance / 60
        let wrong = day.onTheThroughTrack.values.filter { stand in
            stand.loops.contains { loop in
                (stand.first - clearance...stand.last + clearance).allSatisfy { minute in
                    (day.onTheLoops[loop]?[minute] ?? []).subtracting([stand.train]).isEmpty
                }
            }
        }.map(\.seen).sorted()
        XCTAssertEqual(wrong, [], wrong.joined(separator: "\n"))
    }

    /// Decision 228 (the author's report of 62.1: two sets on one track at
    /// Zuoying): from 07:00 to 04:00, minute by minute, no two sets' bodies
    /// are ever on the same edge at once, at a platform or between stations;
    /// and by 04:00 every set stands still on a track of its own, with all
    /// four real depots (Nangang Sidings, Wuri Depot, Yanchao Main Workshop
    /// and Zuoying Depot) actively stabling sets and at most the three
    /// southern overflow sets (decision 2548 / 2576) on Zuoying's platforms.
    func testNoTwoSetsOverlapAllDay() throws {
        let day = try Self.day.get()
        XCTAssertEqual(day.overlaps, [], "two sets on one edge")
        XCTAssertEqual(day.night, [], "at night")
        XCTAssertGreaterThan(day.depotMinutes["Wuri Depot"] ?? 0, 0, "Wuri Depot stabled sets")
        XCTAssertGreaterThan(day.depotMinutes["Yanchao Main Workshop"] ?? 0, 0, "Yanchao Main Workshop stabled sets")
        XCTAssertEqual(day.nightStanding["Zuoying Depot"], 21, "Zuoying Depot filled all 21 real tracks")
        XCTAssertEqual(day.nightStanding["Yanchao Main Workshop"], 6, "Yanchao Main Workshop filled all 6 real tracks")
    }

    /// Where two sets' bodies lie on the same edge at once: each pair of
    /// sets, the edge, and how far they overlap along it (world units).
    static func overlaps(in world: GameWorld) -> [(trains: (TrainID, TrainID), edge: TrackEdgeID, length: Int64)] {
        var bodies: [TrackEdgeID: [(TrainID, Int64, Int64)]] = [:]
        for train in world.trains {
            for stretch in world.bodyStretches(of: train) where stretch.to > stretch.from {
                guard let length = world.network.edge(stretch.traversal.edge)?.length else { continue }
                let (low, high) = stretch.traversal.direction == .forward ? (stretch.from, stretch.to) : (length - stretch.to, length - stretch.from)
                bodies[stretch.traversal.edge, default: []].append((train.id, low, high))
            }
        }
        var found: [(trains: (TrainID, TrainID), edge: TrackEdgeID, length: Int64)] = []
        for (edge, on) in bodies.sorted(by: { $0.key < $1.key }) where on.count > 1 {
            for i in on.indices {
                for j in on.indices where j > i && on[i].0 != on[j].0 {
                    let length = min(on[i].2, on[j].2) - max(on[i].1, on[j].1)
                    if length > 0 { found.append(((on[i].0, on[j].0), edge, length)) }
                }
            }
        }
        return found
    }

    /// The real day minute by minute, measured, and printed only on
    /// request (decision 228): by station (of a platform on the edge, or
    /// "-") and hour, how many minutes two sets overlapped, and the most
    /// sets standing at each station at once against its platforms; and
    /// how late each set ran at most:
    ///
    ///     HSR_OVERLAP_REPORT=1 swift test -c release -Xswiftc -enable-testing --filter HighSpeedDemoDayTests/testOverlapReport
    func testOverlapReport() throws {
        guard ProcessInfo.processInfo.environment["HSR_OVERLAP_REPORT"] != nil else { throw XCTSkip("Set HSR_OVERLAP_REPORT=1.") }
        var world = try HighSpeedDemoTests.opened.get()
        var stationOf: [TrackEdgeID: String] = [:]
        for platform in world.network.platforms {
            stationOf[platform.edge] = world.station(id: platform.station)?.name
        }
        var counts: [String: [Int: Int]] = [:]
        var occupancy: [String: [Int: Int]] = [:]
        var late: [String: Int64] = [:]
        for _ in 0..<(20 * 60) {
            try world.advance(ticks: 1)
            let hour = Int(world.clock.now.minute / 60 % 24)
            var here: [String: Int] = [:]
            for train in world.trains {
                for station in world.stationsStoppedAt(by: train.id) {
                    here[world.station(id: station)?.name ?? "?", default: 0] += 1
                }
                if train.execution != nil { late[train.name] = max(late[train.name] ?? 0, world.lateness(of: train.id) ?? 0) }
            }
            for (station, count) in here {
                occupancy[station, default: [:]][hour] = max(occupancy[station]?[hour] ?? 0, count)
            }
            for overlap in Self.overlaps(in: world) {
                counts[stationOf[overlap.edge] ?? "-", default: [:]][hour, default: 0] += 1
            }
        }
        var lines = ["most sets standing at once, by station and hour:"]
        for (station, hours) in occupancy.sorted(by: { $0.key < $1.key }) {
            let platforms = world.stations.first { $0.name == station }.map { world.network.platforms(of: $0.id).count } ?? 0
            lines.append("\(station): platforms \(platforms); " + hours.sorted { $0.key < $1.key }.map { "\($0.key)h \($0.value)" }.joined(separator: ", "))
        }
        lines.append("overlaps (pairs of sets, minutes) by station and hour:")
        for (station, hours) in counts.sorted(by: { $0.key < $1.key }) {
            lines.append("\(station): total \(hours.values.reduce(0, +)); " + hours.sorted { $0.key < $1.key }.map { "\($0.key)h \($0.value)" }.joined(separator: ", "))
        }
        lines.append("latest each set ran, minutes: " + late.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value / 60)" }.joined(separator: ", "))
        FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
    }
}
