@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2549: the JR Kyoto and Kobe Lines bought have four tracks from
/// Nishioji to Motomachi, the special rapid trains on the outer two, whether
/// Haruka beside them is the company's before or after; and a line bought on
/// two tracks keeps its timetable. Where the four do not fit the purchase
/// goes through on two, which the player is not told, so these look at the
/// track laid, not at whether it was bought.
@MainActor
final class KansaiQuadTrackTests: XCTestCase {
    private static let kobe = "jrwest:A", haruka = "jrwest:HRK"

    private func buy(_ id: String, in session: GameSession, file: StaticString = #filePath, line: UInt = #line) throws {
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, file: file, line: line)
        let offer = session.realLineOffer(for: real)
        XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")", file: file, line: line)
    }

    private func sell(_ id: String, in session: GameSession, file: StaticString = #filePath, line: UInt = #line) throws {
        let bought = try XCTUnwrap(session.world.acquisition(of: id)?.line, file: file, line: line)
        session.selectLine(bought)
        session.removeSelectedLine()
        XCTAssertNil(session.world.line(id: bought), session.message?.text ?? "", file: file, line: line)
    }

    private func line(_ world: GameWorld, file: StaticString = #filePath, line: UInt = #line) throws -> ServiceLine {
        try XCTUnwrap(world.acquisition(of: Self.kobe)?.line.flatMap { world.line(id: $0) }, file: file, line: line)
    }

    /// How far right of the line's first track each of its tracks stands at
    /// its station `name`, in metres, and the height of each.
    private func section(_ name: String, in world: GameWorld) throws -> (across: [Double], heights: [Double]) {
        let metre = RealLineAcquisition.metre, line = try line(world)
        let track = Set(try XCTUnwrap(world.acquisition(of: Self.kobe)?.track))
        let stop = try XCTUnwrap(line.stops.first { world.station(id: $0)?.name == name })
        let platform = try XCTUnwrap(world.network.platforms(of: stop).first { track.contains($0.edge) })
        let along = try XCTUnwrap(world.trackGeometry(of: platform.edge)), middle = (platform.start + platform.end) / 2
        let at = WorldVector(along.location(at: middle).position.plan), before = WorldVector(along.location(at: middle - 640).position.plan)
        let way = at - before, normal = (way * (1 / way.length)).normal
        var found: [(Double, Double)] = []
        for edge in track {
            guard let geometry = world.trackGeometry(of: edge) else { continue }
            let path = WorldPath(geometry.points.map { WorldVector($0.plan) }), near = path.nearest(at)
            let apart = path.point(at: near.along) - at
            guard near.away < 30 * metre, abs(apart.dot(way)) / way.length < 3 * metre else { continue }
            found.append((apart.dot(normal) / metre, Double(geometry.location(at: min(geometry.length, Int64(near.along))).position.z) / metre))
        }
        found.sort { $0.0 < $1.0 }
        return (found.map(\.0), found.map(\.1))
    }

    /// The line has four tracks at each of its 31 stations between the ends,
    /// as their real forms have them, on the ground, and its two kinds of
    /// trains: the special rapids on the outer two.
    private func checkFourTracks(_ world: GameWorld, _ what: String, file: StaticString = #filePath, line number: UInt = #line) throws -> [Double] {
        let line = try line(world), spec = QuadTrackSpec.kyotoKobe
        var heights: [Double] = []
        for station in spec.stations {
            let (across, rails) = try section(station.name, in: world)
            guard across.count == 4 else {
                XCTFail("\(what): \(station.name) has \(across.count) tracks", file: file, line: number)
                continue
            }
            let gaps = zip(across, across.dropFirst()).map { ($1 - $0).rounded() }
            XCTAssertTrue(gaps == (station.form == .localIsland ? [5, 11, 5] : [11, 5, 11]), "\(what): \(station.name) \(gaps)", file: file, line: number)
            XCTAssertLessThan(rails.max()! - rails.min()!, 0.5, "\(what): \(station.name) at one level", file: file, line: number)
            heights.append(rails[0])
        }
        let fast = line.runs.filter { $0.lane == .express }
        XCTAssertEqual(line.runs.count, 496, what, file: file, line: number)
        XCTAssertEqual(fast.count, 150, what, file: file, line: number)
        // Each leg of theirs to a platform no stopping train's leg names.
        let legs = line.routePreferences
        let theirs = Set(legs.filter { $0.lane == .express }.map(\.platform)), others = Set(legs.filter { $0.lane != .express }.map(\.platform))
        XCTAssertFalse(theirs.isEmpty, what, file: file, line: number)
        XCTAssertTrue(theirs.isDisjoint(with: others), what, file: file, line: number)
        for run in fast {
            let calls = stride(from: run.from, through: run.to, by: run.to > run.from ? 1 : -1).filter { !run.passes.contains($0) }
            for (from, to) in zip(calls, calls.dropFirst()) {
                XCTAssertTrue(legs.contains { $0.lane == .express && $0.from == from && $0.to == to }, "\(what): \(from) to \(to)", file: file, line: number)
            }
        }
        return heights
    }

    /// Alone, before Haruka and after it: the same four tracks at the same
    /// heights. After Haruka it was laid on two: two of its nodes, worked out
    /// by different sums, rounded to one place, and Haruka stood in the way
    /// of the outer track.
    func testFourTracksWhicheverIsBoughtFirst() throws {
        let first = try KansaiRailwaysTests.kansai(rules: .realistic)
        try buy(Self.kobe, in: first)
        let alone = try checkFourTracks(first.world, "alone")
        try buy(Self.haruka, in: first)
        _ = try checkFourTracks(first.world, "before Haruka")
        let second = try KansaiRailwaysTests.kansai(rules: .realistic)
        try buy(Self.haruka, in: second)
        try buy(Self.kobe, in: second)
        let after = try checkFourTracks(second.world, "after Haruka")
        for (a, b) in zip(alone, after) { XCTAssertEqual(a, b, accuracy: 1) }
        // Removed and bought again, beside Haruka.
        try sell(Self.kobe, in: second)
        try buy(Self.kobe, in: second)
        _ = try checkFourTracks(second.world, "bought again")
    }

    /// A line bought on two tracks runs on as it was: the timetable with the
    /// special rapids is not offered it. Bought again it has four tracks.
    func testALineBoughtOnTwoTracksKeepsItsTimetable() throws {
        let session = try KansaiRailwaysTests.kansai(flat: true, rules: .simple)
        try QuadTrackSpec.$injected.withValue([]) { try buy(Self.kobe, in: session) }
        XCTAssertEqual(try section("高槻", in: session.world).across.count, 2)
        var saved = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: session.world))).world
        XCTAssertEqual(saved, session.world)
        let id = try line(saved).id
        XCTAssertFalse(try line(saved).runs.contains { $0.lane == .express })
        // Of another day than the latest, as one bought before is.
        try saved.removeLineRuns(id, at: [0])
        XCTAssertNil(RealLineTimetableRefresh.latest(of: id, in: saved, railways: session.railways))
        XCTAssertFalse(session.refreshesRealTimetable(id))
        try sell(Self.kobe, in: session)
        try buy(Self.kobe, in: session)
        _ = try checkFourTracks(session.world, "bought again")
        // And one with them is offered it.
        let now = try line(session.world).id
        var world = session.world
        XCTAssertEqual(RealLineTimetableRefresh.latest(of: now, in: world, railways: session.railways)?.isUpToDate, true)
        try world.removeLineRuns(now, at: [0])
        XCTAssertEqual(RealLineTimetableRefresh.latest(of: now, in: world, railways: session.railways)?.isUpToDate, false)
    }

    /// A Haruka bought while its lane was 20 m off stands where the outer
    /// track goes: the line is laid on two tracks at their own height, not
    /// on a viaduct over it from end to end.
    func testAnOlderHarukaLeavesTheLineOnTwoTracksOnItsOwnGround() throws {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        var older = session.realLineLaying
        older.lanes[Self.haruka] = RealBranchLine.lanes(of: Self.haruka).map { $0.beside == Self.kobe ? RealLineLane(beside: Self.kobe, offset: -20) : $0 }
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.haruka })
        XCTAssertTrue(session.acquireRealLine(older.offer(for: real)), session.message?.text ?? "")
        try buy(Self.kobe, in: session)
        XCTAssertFalse(try line(session.world).runs.contains { $0.lane == .express })
        // Takatsuki's rails, which the four tracks' stand at too.
        let (across, rails) = try section("高槻", in: session.world)
        XCTAssertEqual(across.count, 2)
        XCTAssertEqual(rails[0], 12.2, accuracy: 1)
    }

    /// Between Nishioji and Katsuragawa the Tokaido Shinkansen's viaduct
    /// stands beside the line. Its piers stood on the outer track's rails on
    /// the real ground; on the flat one the line bought after it was laid on
    /// two tracks, as there both climb to the bridge over the Katsura River
    /// and the outer track came within GameCore's 4 m of it.
    func testTheShinkansensPiersStandClearOfTheOuterTrack() throws {
        for (flat, shinkansenFirst) in [(false, false), (true, true)] {
            let what = flat ? "flat, after the Shinkansen" : "before the Shinkansen"
            let session = try KansaiRailwaysTests.kansai(balance: Money(1_000_000_000_000), flat: flat, rules: .realistic)
            let shinkansen = ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK"]
            for ids in shinkansenFirst ? [shinkansen, [Self.kobe]] : [[Self.kobe], shinkansen] { try TimetableCheckupAllBoughtTests.buyAsSold(ids, in: session) }
            _ = try checkFourTracks(session.world, what)
            let world = session.world, metre = RealLineAcquisition.metre, half = 320 * metre
            let centre = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: 34.97830, longitude: 135.72640)
            var rails: [SIMD3<Double>] = []
            for edge in try XCTUnwrap(world.acquisition(of: Self.kobe)?.track) {
                guard let geometry = world.trackGeometry(of: edge) else { continue }
                for along in stride(from: Int64(0), through: geometry.length, by: 64) {
                    let at = geometry.location(at: along).position, x = Double(at.x) - centre.x, y = Double(at.y) - centre.y
                    if abs(x) < half * 1.2, abs(y) < half * 1.2 { rails.append(SIMD3(x, y, Double(at.z)) / metre) }
                }
            }
            XCTAssertFalse(rails.isEmpty, what)
            let snapshot = world.railwaySnapshot()
            var builder = Map3DScene.Builder(originX: centre.x, originY: centre.y,
                                             region: WorldRegion(minX: centre.x - half, minY: centre.y - half, maxX: centre.x + half, maxY: centre.y + half),
                                             world: world, heights: session.heights)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            builder.levelGround(under: snapshot)
            builder.addGround()
            _ = builder.addTrack(snapshot)
            builder.addViaducts()
            var beside = 0
            for (foot, top) in zip(builder.state.elevated.piers, builder.state.elevated.pierTops) {
                let under = rails.filter { $0.z < Double(top) - 1 }
                let near = under.map { hypot($0.x - Double(foot.x), $0.y - Double(foot.z)) }.min() ?? .infinity
                if near < 15 { beside += 1 }
                // A train's half width and a wide pier's.
                XCTAssertGreaterThan(near, 5, "\(what): a pier at \(foot.x), \(foot.z)")
            }
            XCTAssertGreaterThan(beside, 9, "\(what): the viaduct runs beside the line here")
            XCTAssertTrue(builder.state.elevated.portals.isEmpty, "\(what): none has to stand astride it")
        }
    }

    /// A stretch moved aside is so far off at its middle, back on the drawing
    /// past its ends, and the same elsewhere.
    func testAStretchMovedAside() {
        let metre = RealLineAcquisition.metre
        let way = WorldPath([0, 400, 900, 2_000, 3_000].map { WorldVector(x: $0 * metre, y: 0) })
        let moved = QuadAside(latitude: 0, longitude: 0, half: 120, ease: 250, offset: 5.5).moved(way, middle: WorldVector(x: 1_500 * metre, y: 0))
        for (x, off) in [(0.0, 0.0), (1_100, 0), (1_255, 2.75), (1_385, 5.5), (1_500, 5.5), (1_615, 5.5), (1_745, 2.75), (1_900, 0), (3_000, 0)] {
            XCTAssertEqual(moved.nearest(WorldVector(x: x * metre, y: off * metre)).away / metre, 0, accuracy: 0.05, "at \(x) m")
        }
        XCTAssertEqual(moved.points.first, way.points.first)
        XCTAssertEqual(moved.points.last, way.points.last)
        XCTAssertLessThan(moved.length - way.length, metre / 2)
    }

    /// Two nodes that come to one place are one: the fast track finds the
    /// line's own there, and asks for no other.
    func testANodeWorkedOutTwoWaysIsOne() throws {
        let spec = QuadTrackSpec.kyotoKobe, stops = ["京都"] + spec.stations.map(\.name) + ["神戶"], metre = RealLineAcquisition.metre
        let spans = stops.indices.map { index -> ClosedRange<Double> in
            let at = (400 + 2_000 * Double(index)) * metre
            return (at - 120 * metre)...(at + 120 * metre)
        }
        let gap = 30 * metre, ramp = 100 * metre
        let a = spans[0].upperBound + 200 * metre, b = spans[32].lowerBound - 200 * metre
        let pair = try XCTUnwrap(QuadExpressPair(
            spec, stops: stops, spans: spans, second: (a, b), first: .init(at: spans[0].upperBound, offset: 11.8 * metre),
            last: .init(at: spans[32].lowerBound, offset: -11.6 * metre), gap: gap, ramp: ramp
        ))
        let nodes = pair.forced.sorted()
        XCTAssertNotNil(pair.beside(nodes, up: true))
        XCTAssertEqual(pair.beside(nodes.map { $0 + 3.7e-12 * metre }, up: true), pair.beside(nodes, up: true))
        XCTAssertEqual(pair.beside(nodes.map { $0 + 0.4 * metre }, up: false), pair.beside(nodes, up: false))
        XCTAssertNil(pair.beside(nodes.map { $0 + 2 * metre }, up: true))
    }
}
