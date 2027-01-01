import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2546: a station bought by itself beside the point where a
/// closed line's drawing begins and ends (the Kaohsiung Circular Light
/// Rail's 籬仔內, the Osaka Loop Line's 天王寺) has its track on along the
/// ring both ways, as any other of its stations: it neither stops at that
/// point nor turns onto the line beside it.
@MainActor
final class RealStationLoopBoundaryTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let light = "krtc|C", osaka = "jrwest|O"

    private struct Ring {
        let session: GameSession
        let traces: RealRailwayTraces
        let line: RealRailwayTraces.Line
        let stops: [(name: String, point: PlanPoint)]

        /// How far `b` is from `a` along the ring, the shorter way round.
        func apart(_ a: WorldVector, _ b: WorldVector) -> Double {
            let apart = abs(line.path.project(a) - line.path.project(b))
            return min(apart, line.path.length - apart)
        }
    }

    private static var rings: [String: Ring] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            rings = [:]
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private func ring(_ key: String) throws -> Ring {
        if let ring = Self.rings[key] { return ring }
        let session: GameSession
        if key == Self.osaka {
            session = try KansaiRailwaysTests.kansai().kept()
        } else {
            var world = GameWorld.newGame(anchor: try XCTUnwrap(BundledRealData.station("籬仔內", in: "krtc").anchor))
            try world.mapGround()
            session = GameSession(world: world, language: .traditionalChinese).kept()
            session.heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
            session.railways = try BundledRealData.railways()
        }
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let parts = key.split(separator: "|").map(String.init)
        let railways = try XCTUnwrap(session.railways), traces = try XCTUnwrap(session.realRailwayTraces)
        let drawn = try XCTUnwrap(railways.lines.first { $0.lineKey == key })
        let first = WorldVector(try BundledRealData.point(drawn.points[0], in: session.world))
        let line = try XCTUnwrap(traces.lines.first {
            $0.system == parts[0] && $0.closes && ($0.path.points[0] - first).length < 2 * Self.metre
        })
        let own = try XCTUnwrap(railways.stops[key])
        let stops = try XCTUnwrap(railways.metroRuns["\(parts[0]):\(parts[1])"]).stops.map { name in
            (name, try BundledRealData.point(try XCTUnwrap(own.first { $0.chinese == name }, name).coordinate, in: session.world))
        }
        let ring = Ring(session: session, traces: traces, line: line, stops: stops)
        Self.rings[key] = ring
        return ring
    }

    /// From every station of both rings, 650 m each way (more than any
    /// purchase asks for) is 650 m along the ring and nowhere off it.
    func testEveryStationOfBothRingsIsWalkedAlongTheRingBothWays() throws {
        for (key, count) in [(Self.light, 38), (Self.osaka, 19)] {
            let ring = try ring(key), reach = 650 * Self.metre
            XCTAssertEqual(ring.stops.count, count)
            for stop in ring.stops {
                let place = RealRailwayTraces.Place(line: ring.line.id, along: ring.line.path.project(WorldVector(stop.point)))
                var ends: [WorldVector] = []
                for forward in [false, true] {
                    let name = "\(key) \(stop.name) \(forward ? "on" : "back")"
                    let way = WorldPath(ring.traces.walk(from: place, distance: reach, forward: forward))
                    XCTAssertEqual(way.length / Self.metre, 650, accuracy: 1, name)
                    let away = way.points.map { ring.line.path.nearest($0).away }.max() ?? .infinity
                    XCTAssertLessThan(away / Self.metre, 0.1, "\(name): off the ring")
                    let end = way.point(at: way.length)
                    XCTAssertEqual(ring.apart(way.point(at: 0), end) / Self.metre, 650, accuracy: 1, "\(name): on, not back over itself")
                    ends.append(end)
                }
                XCTAssertEqual(ring.apart(ends[0], ends[1]) / Self.metre, 1_300, accuracy: 2, "\(key) \(stop.name): the two ways part")
            }
        }
    }

    /// The stations beside the join, bought: the whole run-on past both
    /// ends of the platform, the platform at the station, and the track on
    /// the ring.
    func testTheStationsBesideTheJoinAreBoughtWholeAndOnTheRing() throws {
        for (key, names) in [(Self.light, ["輕軌機廠站", "籬仔內", "凱旋瑞田"]), (Self.osaka, ["新今宮", "天王寺", "寺田町"])] {
            let ring = try ring(key), session = ring.session
            let system = String(key.prefix { $0 != "|" })
            for name in names {
                let stop = try XCTUnwrap(ring.stops.first { $0.name == name }, name)
                let pin = try XCTUnwrap(session.realStations(near: stop.point, within: 450).first { pin in
                    pin.stations.contains { $0.system.id == system && $0.chinese == name }
                }, name)
                let offer = session.realStationOffer(for: pin, system: system)
                let purchase = try XCTUnwrap(offer.purchase, "\(name): \(offer.problem ?? "")")
                let platform = Double(try XCTUnwrap(purchase.platformLength)) / Self.metre
                XCTAssertGreaterThanOrEqual(Double(offer.metres), platform + 300 - 2, "\(name): the run-on past both ends")
                var world = session.world
                let station = try session.build(purchase, in: &world)
                XCTAssertFalse(world.network.platforms(of: station.id).isEmpty, name)
                // The first track's edges, laid first.
                for edge in world.network.edges.prefix(purchase.stretches.count) {
                    let geometry = try XCTUnwrap(world.trackGeometry(of: edge.id))
                    for along in stride(from: Int64(0), through: edge.length, by: Int(5 * Self.metre)) {
                        let point = WorldVector(geometry.location(at: along).position.plan)
                        XCTAssertLessThan(ring.line.path.nearest(point).away / Self.metre, 10, "\(name): the track leaves the ring")
                    }
                }
                // Round the real platforms' middle where the data has it
                // (all or half of the way to it), or the station's point.
                let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
                var centres = [WorldVector(stop.point)]
                if let ends = session.railways?.platformEnds?.ends(system: system, station: name) {
                    let middle = WorldVector(frame.worldPosition(latitude: ends.middle.latitude, longitude: ends.middle.longitude))
                    centres += [middle, centres[0] + (middle - centres[0]) * 0.5]
                }
                let off = centres.map { ring.apart($0, WorldVector(purchase.at)) }.min() ?? .infinity
                XCTAssertLessThan(off / Self.metre, 5, "\(name): the platform is at the station")
            }
        }
    }

    // MARK: - Drawn lines

    /// A network of lines drawn for the test, all of one system, each
    /// given as points in metres east and south of the map's middle.
    private func traces(_ lines: [[(Double, Double)]]) throws -> RealRailwayTraces {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(BundledRealData.station("籬仔內", in: "krtc").anchor))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: BundledRealData.file("track_lines", "geojson")) as? [String: Any])
        let features = try XCTUnwrap(file["features"] as? [[String: Any]])
        let like = try XCTUnwrap(features.first { ($0["properties"] as? [String: Any])?["lineKey"] as? String == Self.light })
        file["features"] = try lines.map { points -> [String: Any] in
            var feature = like, geometry = try XCTUnwrap(like["geometry"] as? [String: Any])
            geometry["coordinates"] = points.map { point -> [Double] in
                let at = frame.coordinate(worldX: frame.middleX + point.0 * Self.metre, worldY: frame.middleY + point.1 * Self.metre)
                return [at.longitude, at.latitude]
            }
            feature["geometry"] = geometry
            return feature
        }
        let railways = try RealRailways(
            lines: JSONSerialization.data(withJSONObject: file), stations: BundledRealData.file("track_stations", "geojson"),
            names: BundledRealData.file("station_names", "json")
        )
        let traces = RealRailwayTraces(railways: railways, frame: frame, bounds: world.bounds)
        XCTAssertEqual(traces.lines.count, lines.count)
        return traces
    }

    private func metres(_ points: [WorldVector]) -> Double { WorldPath(points).length / Self.metre }

    /// A square 4 km round, closed in the middle of its north side, and a
    /// branch that ends right beside that point.
    private let square: [(Double, Double)] = [(0, 0), (500, 0), (500, 1_000), (-500, 1_000), (-500, 0), (0, 0)]

    func testAClosedLineIsWalkedPastItsJoinAndNotOntoTheBranchThere() throws {
        let traces = try traces([square, [(0, -10), (0, -900)]])
        let ring = traces.lines[0], length = ring.path.length
        XCTAssertTrue(ring.closes)
        XCTAssertFalse(traces.links.isEmpty, "the branch joins the ring")
        // From either side of the join, and from the join itself at either
        // of its two ends.
        for (along, forward) in [(100 * Self.metre, false), (length - 100 * Self.metre, true), (0, false), (length, true), (0, true), (length, false)] {
            let way = traces.walk(from: .init(line: 0, along: along), distance: 400 * Self.metre, forward: forward)
            XCTAssertEqual(metres(way), 400, accuracy: 1, "\(along / Self.metre) \(forward)")
            XCTAssertLessThan(way.map { ring.path.nearest($0).away }.max() ?? .infinity, Self.metre)
        }
    }

    /// However far is asked, once round and no more, from anywhere on it.
    func testAClosedLineIsWalkedOnceRoundAtMost() throws {
        let traces = try traces([square])
        let path = traces.lines[0].path
        for along in [0, 100 * Self.metre, path.length / 2, path.length] {
            for forward in [false, true] {
                let way = traces.walk(from: .init(line: 0, along: along), distance: 9_000 * Self.metre, forward: forward)
                XCTAssertEqual(metres(way), path.length / Self.metre, accuracy: 1)
                XCTAssertLessThan((try XCTUnwrap(way.last) - path.point(at: along)).length, Self.metre, "back where it began")
            }
        }
    }

    /// A line whose ends are 10 m apart is not closed: it ends there. And
    /// one drawn in two pieces still goes on from the one to the other.
    func testOpenLinesEndOrGoOnAsBefore() throws {
        var open = square
        open[open.count - 1] = (-10, 0)
        let gap = try traces([open])
        XCTAssertFalse(gap.lines[0].closes)
        XCTAssertEqual(metres(gap.walk(from: .init(line: 0, along: 100 * Self.metre), distance: 400 * Self.metre, forward: false)), 100, accuracy: 1)
        let pieces = try traces([[(0, 0), (1_000, 0)], [(1_005, 0), (2_000, 0)]])
        XCTAssertEqual(metres(pieces.walk(from: .init(line: 0, along: 900 * Self.metre), distance: 400 * Self.metre, forward: true)), 400, accuracy: 6)
        XCTAssertEqual(metres(pieces.walk(from: .init(line: 1, along: 900 * Self.metre), distance: 5_000 * Self.metre, forward: true)), 95, accuracy: 1)
    }

    /// Two lines drawn from one terminal along the same street, and one
    /// that goes straight on from it: the way goes on along that one, and
    /// where there is none ends at the terminal. It went back along the
    /// second line, over the track it had come by.
    func testTheWayDoesNotTurnBackAtASharedTerminal() throws {
        let first: [(Double, Double)] = [(0, 0), (2_000, 0)], beside: [(Double, Double)] = [(0, 0), (1_000, 0), (1_500, 900)]
        let place = RealRailwayTraces.Place(line: 0, along: 300 * Self.metre)
        let ends = try traces([first, beside])
        XCTAssertEqual(metres(ends.walk(from: place, distance: 650 * Self.metre, forward: false)), 300, accuracy: 1)
        let on = try traces([first, beside, [(0, 1), (-1_500, 1)]])
        let way = on.walk(from: place, distance: 650 * Self.metre, forward: false)
        XCTAssertEqual(metres(way), 650, accuracy: 3)
        XCTAssertEqual((try XCTUnwrap(way.last) - way[0]).length / Self.metre, 650, accuracy: 3, "straight on")
        // Joined in the middle of a line, its longer side back the way it
        // came: the other side.
        let middle = try traces([[(0, 0), (1_000, 0)], [(-2_000, 400), (200, 400), (1_000, 2), (1_700, 2)]])
        let past = middle.walk(from: .init(line: 0, along: 900 * Self.metre), distance: 400 * Self.metre, forward: true)
        XCTAssertEqual(metres(past), 400, accuracy: 3)
        XCTAssertEqual((try XCTUnwrap(past.last) - past[0]).length / Self.metre, 400, accuracy: 3, "on, not back")
    }

    /// The same at real stations: 彰化, where the Mountain and the Coast
    /// Line meet and the line goes on south, and stations by a terminal
    /// two lines share. The track each way from the station goes away from
    /// it, never back past it.
    func testRealStationsByASharedTerminalAreNotWalkedBackOverThemselves() throws {
        let railways = try BundledRealData.railways()
        for (system, name, both) in [
            ("tra_sched", "彰化", true), ("mrt", "南勢角", false), ("ntdlrt", "紅樹林", false), ("hkmtr", "香港", false),
            ("kumamotocity", "健軍交番前", false), ("nagasakitram", "住吉", false), ("kagoshimatram", "櫻島棧橋通", false),
        ] {
            let station = try BundledRealData.station(name, in: system)
            let frame = RealWorldFrame(anchor: try XCTUnwrap(station.anchor), bounds: try WorldBounds(width: 1 << 18, height: 1 << 18))
            let traces = RealRailwayTraces(railways: railways, frame: frame, bounds: try WorldBounds(width: 1 << 18, height: 1 << 18))
            let at = WorldVector(frame.worldPosition(latitude: station.coordinate.latitude, longitude: station.coordinate.longitude))
            let place = try XCTUnwrap(traces.snap(at, within: DemoRealLines.stationReach, system: system), name).place
            let ways = [false, true].map { traces.walk(from: place, distance: 650 * Self.metre, forward: $0) }
            let lengths = ways.map(metres)
            XCTAssertEqual(lengths.max() ?? 0, 650, accuracy: 2, name)
            if both { XCTAssertEqual(lengths.min() ?? 0, 650, accuracy: 2, name) }
            let path = WorldPath(Array(ways[0].reversed()) + ways[1].dropFirst())
            // 100 m further along is always further on: a track that
            // doubled back would be where it had been.
            for along in stride(from: 50 * Self.metre, through: path.length - 50 * Self.metre, by: 10 * Self.metre) {
                let apart = (path.point(at: along + 50 * Self.metre) - path.point(at: along - 50 * Self.metre)).length / Self.metre
                XCTAssertGreaterThan(apart, 60, "\(system) \(name): doubles back \(Int(along / Self.metre)) m along")
            }
        }
    }

    /// Those stations can be bought: they were refused, the track asked for
    /// doubling back at the station.
    func testStationsWhereTheWayTurnedBackCanBeBought() throws {
        let railways = try BundledRealData.railways()
        for (system, name, tracks) in [
            ("tra_sched", "彰化", 2), ("mrt", "南勢角", 1), ("ntdlrt", "紅樹林", 1), ("hkmtr", "香港", 1), ("hkmtr", "調景嶺", 1),
            ("kumamotocity", "健軍町", 1), ("nagasakitram", "赤迫", 1), ("nagasakitram", "螢茶屋", 1), ("kagoshimatram", "鹿兒島站前", 1),
            ("jrkyushu", "大分", 1), ("jrwest", "關西機場", 1),
        ] {
            let real = try BundledRealData.station(name, in: system)
            let world = GameWorld.newGame(
                anchor: try XCTUnwrap(real.anchor), bounds: try WorldBounds(width: 1 << 18, height: 1 << 18), balance: Money(100_000_000_000), rules: .simple
            )
            let session = GameSession(world: world, language: .traditionalChinese)
            session.railways = railways
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let pin = try XCTUnwrap(session.realStations(near: BundledRealData.point(real.coordinate, in: world), within: 450).first { pin in
                pin.stations.contains { $0.id == real.id }
            }, name)
            let offer = session.realStationOffer(for: pin, system: system)
            XCTAssertNil(offer.problem, "\(system) \(name)")
            XCTAssertTrue(session.buyRealStation(offer), "\(system) \(name): \(session.message?.text ?? "")")
            let station = try XCTUnwrap(session.world.stations.first, name)
            XCTAssertEqual(session.world.network.platforms(of: station.id).count, tracks, "\(system) \(name)")
        }
    }
}
