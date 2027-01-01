import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2540: a real line drawn closed on itself (the Kaohsiung
/// Circular Light Rail, the Osaka Loop Line) is traced across the point
/// where its drawing begins and ends, the shorter way round, not all the
/// way round the other side.
@MainActor
final class RealRailwayLoopTracingTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let reach: Int64 = 24 * WorldCoordinate.unitsPerMetre
    private static let light = "krtc|C", osaka = "jrwest|O"

    /// A game on a closed line's map, with the line and its stops in order.
    private struct Ring {
        let session: GameSession
        let traces: RealRailwayTraces
        let line: RealRailwayTraces.Line
        let stops: [(name: String, point: PlanPoint)]

        /// How far it is from one stop to another along the drawing, the
        /// shorter way round.
        func arc(_ a: Int, _ b: Int) -> Double {
            let apart = abs(line.path.project(WorldVector(stops[a].point)) - line.path.project(WorldVector(stops[b].point)))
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
            session = try KansaiRailwaysTests.kansai(flat: true).kept()
        } else {
            session = try Self.kaohsiung().kept()
        }
        let railways = try XCTUnwrap(session.railways), traces = try XCTUnwrap(session.realRailwayTraces)
        let parts = key.split(separator: "|").map(String.init)
        let drawn = try XCTUnwrap(railways.lines.first { $0.lineKey == key })
        let first = try BundledRealData.point(drawn.points[0], in: session.world)
        // The line that starts where its drawing does.
        let line = try XCTUnwrap(traces.lines.first {
            $0.system == parts[0] && ($0.path.points[0] - WorldVector(first)).length < Self.metre
                && ($0.path.points[$0.path.points.count - 1] - WorldVector(first)).length < Self.metre
        })
        let own = try XCTUnwrap(railways.stops[key])
        let stops = try XCTUnwrap(railways.metroRuns["\(parts[0]):\(parts[1])"]).stops.map { name in
            (name, try BundledRealData.point(try XCTUnwrap(own.first { $0.chinese == name }, name).coordinate, in: session.world))
        }
        let ring = Ring(session: session, traces: traces, line: line, stops: stops)
        Self.rings[key] = ring
        return ring
    }

    /// A game at the light rail's first station, on the real ground.
    private static func kaohsiung() throws -> GameSession {
        var world = GameWorld.newGame(anchor: try XCTUnwrap(BundledRealData.station("籬仔內", in: "krtc").anchor))
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.heights = try HeightGrid(
            data: Data(contentsOf: BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld/taiwan_heights.dat"))
        )
        session.railways = try BundledRealData.railways()
        return session
    }

    private func tracing(_ session: GameSession) {
        session.selectTool(.network)
        session.setNetworkMode(.build)
        session.networkTracesRealRailway = true
        session.networkBuildsDouble = false
    }

    private func metres(_ points: [WorldVector]) -> Double {
        WorldPath(points).length / Self.metre
    }

    /// 籬仔內 and 凱旋瑞田 are neighbours some 750 m apart, either side of
    /// where the drawing closes: the track laid between them was 21.1 km
    /// long, round the whole ring.
    func testTheStretchAcrossTheJoinIsLaidTheShortWay() throws {
        for (a, b) in [("籬仔內", "凱旋瑞田"), ("凱旋瑞田", "籬仔內")] {
            let session = try Self.kaohsiung().kept()
            tracing(session)
            let from = try BundledRealData.point(BundledRealData.station(a, in: "krtc").coordinate, in: session.world)
            let to = try BundledRealData.point(BundledRealData.station(b, in: "krtc").coordinate, in: session.world)
            let straight = (WorldVector(to) - WorldVector(from)).length / Self.metre
            session.tapNetwork(at: from, reach: Self.reach)
            session.tapNetwork(at: to, reach: Self.reach)
            let preview = try XCTUnwrap(session.networkPreview)
            XCTAssertNil(preview.problem)
            XCTAssertNil(preview.traceNote)
            XCTAssertNotNil(preview.traced)
            session.buildNetworkTrack()
            XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
            _ = session.kept()
            let edges = session.world.network.edges
            let laid = Double(edges.reduce(0) { $0 + $1.length }) / Self.metre
            XCTAssertLessThanOrEqual(laid, 1_500, "\(a) → \(b)")
            XCTAssertGreaterThan(laid, straight - 50, "\(a) → \(b): it reaches the other station")
            // On the street all the way, as the real one.
            for edge in edges {
                for span in edge.sectionSpans where span.end > span.start { XCTAssertEqual(span.kind, .surface, "\(a) → \(b)") }
            }
        }
    }

    /// Each station to the next all the way round, the last to the first
    /// too, both ways: as long as the drawing between them, what the tool
    /// lays and the network's own way alike.
    func testEveryNeighbouringPairIsTracedAsLongAsTheLineBetweenThem() throws {
        for (key, count) in [(Self.light, 38), (Self.osaka, 19)] {
            let ring = try ring(key)
            XCTAssertEqual(ring.stops.count, count, key)
            var total = 0.0
            for index in ring.stops.indices {
                let next = (index + 1) % ring.stops.count
                let arc = ring.arc(index, next) / Self.metre
                total += arc
                for (a, b) in [(index, next), (next, index)] {
                    let from = ring.stops[a], to = ring.stops[b], name = "\(key) \(from.name) → \(to.name)"
                    let start = WorldVector(from.point), end = WorldVector(to.point)
                    let places = try [start, end].map { try XCTUnwrap(ring.traces.snap($0, within: 50 * Self.metre, only: ring.line.id), name).place }
                    let route = try XCTUnwrap(ring.traces.route(from: places[0], to: places[1]), name)
                    XCTAssertEqual(metres(route.points), arc, accuracy: 1, name)
                    XCTAssertEqual(route.hops, [], "\(name): along the one line, not over another's track")
                    let tool = try XCTUnwrap(
                        ring.session.tracedRoute(from: from.point, to: to.point, reach: GameSession.traceReach(NetworkBuilding.minimumSpacing * 2)), name
                    )
                    XCTAssertLessThanOrEqual(metres(tool.points), arc + 2, name)
                    XCTAssertGreaterThanOrEqual(metres(tool.points), (end - start).length / Self.metre - 1, name)
                }
            }
            XCTAssertEqual(total, ring.line.path.length / Self.metre, accuracy: 5, "\(key): the stretches make one round")
        }
    }

    /// Any two places on the ring, the shorter way round.
    func testAnyTwoStationsAreJoinedTheShorterWayRound() throws {
        for key in [Self.light, Self.osaka] {
            let ring = try ring(key)
            let places = ring.stops.map { RealRailwayTraces.Place(line: ring.line.id, along: ring.line.path.project(WorldVector($0.point))) }
            for a in places.indices {
                for b in places.indices where a != b {
                    let way = try XCTUnwrap(ring.traces.path(from: places[a], to: places[b]))
                    XCTAssertEqual(metres(way), ring.arc(a, b) / Self.metre, accuracy: 1, "\(key) \(ring.stops[a].name) → \(ring.stops[b].name)")
                }
            }
        }
    }

    /// The closed lines of the five regions are the two above: another
    /// one added to a map is to be looked at here too. No other line's
    /// two ends are so near that they would count as closed.
    func testTheClosedLinesOfTheFiveRegions() throws {
        let railways = try BundledRealData.railways()
        XCTAssertTrue(Set(["krtc", "hkmtr", "vr", "jrkyushu", "jrwest"]).isSubset(of: railways.lines.map(\.system.id)), "all five regions")
        func apart(_ line: RealRailways.Line) -> Double {
            let a = line.points[0], b = line.points[line.points.count - 1]
            return hypot((a.latitude - b.latitude) * 110_574, (a.longitude - b.longitude) * 111_320 * cos(a.latitude * .pi / 180))
        }
        XCTAssertEqual(Set(railways.lines.filter { apart($0) < 1 }.map(\.lineKey)), [Self.light, Self.osaka])
    }

    /// The same line with its last stretch left out is not closed: the way
    /// goes round, and does not jump the opening.
    func testALineThatDoesNotCloseIsNotJoined() throws {
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: BundledRealData.file("track_lines", "geojson")) as? [String: Any])
        var features = try XCTUnwrap(file["features"] as? [[String: Any]])
        let index = try XCTUnwrap(features.firstIndex { ($0["properties"] as? [String: Any])?["lineKey"] as? String == Self.light })
        var geometry = try XCTUnwrap(features[index]["geometry"] as? [String: Any])
        var points = try XCTUnwrap(geometry["coordinates"] as? [[Double]])
        // Its end some 10 m short of its start.
        let first = points[0], before = points[points.count - 2]
        let share = 10 / hypot((first[0] - before[0]) * 102_800, (first[1] - before[1]) * 110_574)
        XCTAssertLessThan(share, 1)
        points[points.count - 1] = [first[0] + (before[0] - first[0]) * share, first[1] + (before[1] - first[1]) * share]
        geometry["coordinates"] = points
        features[index]["geometry"] = geometry
        file["features"] = [features[index]]
        let railways = try RealRailways(
            lines: JSONSerialization.data(withJSONObject: file), stations: BundledRealData.file("track_stations", "geojson"),
            names: BundledRealData.file("station_names", "json")
        )
        let world = GameWorld.newGame(anchor: try XCTUnwrap(BundledRealData.station("籬仔內", in: "krtc").anchor))
        let traces = RealRailwayTraces(railways: railways, frame: try XCTUnwrap(RealWorldFrame(world: world)), bounds: world.bounds)
        let line = try XCTUnwrap(traces.lines.first)
        XCTAssertEqual(traces.lines.count, 1)
        let length = line.path.length
        let way = try XCTUnwrap(traces.path(from: .init(line: 0, along: 100 * Self.metre), to: .init(line: 0, along: length - 100 * Self.metre)))
        XCTAssertEqual(metres(way), length / Self.metre - 200, accuracy: 1)
    }

    /// The ring for sale is offered for a trace along any of its stretches:
    /// the one from its last station back to its first, and those at
    /// Hamasen, which the Orange Line calls at too. They were covered by
    /// the one stretch traced all the way round.
    func testARingForSaleIsOfferedAlongAllItsStretches() throws {
        for (key, id) in [(Self.light, "krtc:C"), (Self.osaka, "jrwest:O")] {
            let ring = try ring(key), session = ring.session, count = ring.stops.count
            let way = try XCTUnwrap(session.saleLineWays.first { $0.line.id == id })
            XCTAssertEqual(way.pieces.count, count, "\(id): a stretch from each station to the next")
            XCTAssertEqual(way.pieces.reduce(0) { $0 + $1.path.length }, ring.line.path.length, accuracy: 5 * Self.metre, "\(id): one round in all")
            tracing(session)
            // Other lines for sale run beside the Osaka Loop Line's west side.
            for index in key == Self.light ? Array(ring.stops.indices) : [count - 1] {
                let from = ring.stops[index], to = ring.stops[(index + 1) % count]
                XCTAssertEqual(session.tracedSaleLine(from: .point(from.point), to: .point(to.point))?.id, id, "\(from.name) → \(to.name)")
            }
        }
    }
}
