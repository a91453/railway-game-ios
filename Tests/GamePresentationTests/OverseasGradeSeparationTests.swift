import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2407: four places on the overseas maps where one real line
/// passes over another (Shin-Osaka, Kyobashi, Nishikujo and Jono), bought
/// as a player buys them. Whichever is bought first, with one of them
/// alone, and with the lower one removed and bought again: the line on top
/// is the one on top in reality, by a crossing's clearance; no slope is
/// steeper than 6 %, no rail jumps; and no pier or column of the upper line
/// stands in the lower one's trains.
@MainActor
final class OverseasGradeSeparationTests: XCTestCase {
    private struct Place {
        let name: String, latitude: Double, longitude: Double
        /// The lines as they are sold together.
        let upper: [String], lower: [String]
        /// Which of `upper` crosses which of `lower` there.
        let over: String, under: String
    }

    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private struct Rail { let line: String, points: [(x: Double, y: Double, z: Double, along: Double)] }

    func testTheShinkansenOverTheMidosujiLineAtShinOsaka() throws {
        try check(Place(name: "新大阪", latitude: 34.7332, longitude: 135.4985, upper: ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK"],
                        lower: ["osakametro:M"], over: "sanyoshinkansen:SYK", under: "osakametro:M"), in: KansaiRailwaysTests.kansai(balance: Money(1_000_000_000_000)))
    }

    func testKeihanOverTheLoopLineAtKyobashi() throws {
        try check(Place(name: "京橋", latitude: 34.6975, longitude: 135.5336, upper: ["keihan:KH", "keihan:KHN"], lower: ["jrwest:O"],
                        over: "keihan:KH", under: "jrwest:O"),
                  in: KansaiRailwaysTests.kansai(balance: Money(1_000_000_000_000)))
    }

    func testTheHanshinNambaLineOverTheLoopLineAtNishikujo() throws {
        try check(Place(name: "西九條", latitude: 34.6821, longitude: 135.4662, upper: ["hanshin:HS", "hanshin:HSN", "kintetsu:A"],
                        lower: ["jrwest:O"], over: "hanshin:HSN", under: "jrwest:O"), in: KansaiRailwaysTests.kansai(balance: Money(1_000_000_000_000)))
    }

    func testTheMonorailOverTheNippoLineAtJono() throws {
        try check(Place(name: "城野", latitude: 33.8621, longitude: 130.8800, upper: ["kitakyushumonorail:KM"], lower: ["jrkyushu:NP", "jrkyushu:NS"],
                        over: "kitakyushumonorail:KM", under: "jrkyushu:NP"), in: KitakyushuMonorailSaleTests.kokuraSession())
    }

    /// The lower line alone, the upper one after it, the upper one alone
    /// (the lower removed), and the lower one bought after it.
    private func check(_ place: Place, in session: GameSession, file: StaticString = #filePath, line: UInt = #line) throws {
        try TimetableCheckupAllBoughtTests.buyAsSold(place.lower, in: session, file: file, line: line)
        try measure(place, in: session, crossing: false, "\(place.name)，只有下層", file: file, line: line)
        try TimetableCheckupAllBoughtTests.buyAsSold(place.upper, in: session, file: file, line: line)
        try measure(place, in: session, crossing: true, "\(place.name)，先買下層", file: file, line: line)
        let lower = try XCTUnwrap(session.world.acquisition(of: place.under)?.line, file: file, line: line)
        session.selectLine(lower)
        session.removeSelectedLine()
        XCTAssertNil(session.world.line(id: lower), session.message?.text ?? "", file: file, line: line)
        try measure(place, in: session, crossing: nil, "\(place.name)，拆掉下層", file: file, line: line)
        try TimetableCheckupAllBoughtTests.buyAsSold(place.lower, in: session, file: file, line: line)
        try measure(place, in: session, crossing: true, "\(place.name)，先買上層", file: file, line: line)
    }

    /// `crossing`: whether the two lines' track must cross there, `nil`
    /// where the removed line's track may or may not still lie.
    private func measure(_ place: Place, in session: GameSession, crossing: Bool?, _ message: String, file: StaticString, line: UInt) throws {
        let world = session.world, m = Self.metre
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        var owner: [TrackEdgeID: String] = [:]
        for id in place.upper + place.lower { for edge in world.acquisition(of: id)?.track ?? world.trackLeft(by: id) { owner[edge] = id } }
        var rails: [Rail] = []
        var ends: [TrackNodeID: [Double]] = [:]
        for edge in world.network.edges {
            guard let id = owner[edge.id], let geometry = world.trackGeometry(of: edge.id) else { continue }
            let points = stride(from: Int64(0), to: geometry.length + 256, by: 256).map { at -> (x: Double, y: Double, z: Double, along: Double) in
                let along = min(at, geometry.length), p = geometry.location(at: along).position
                return ((Double(p.x) - centre.x) / m, (Double(p.y) - centre.y) / m, Double(p.z) / m, Double(along) / m)
            }
            guard points.contains(where: { hypot($0.x, $0.y) < 600 }), let first = points.first, let last = points.last else { continue }
            rails.append(Rail(line: id, points: points))
            ends[edge.from, default: []].append(first.z)
            ends[edge.to, default: []].append(last.z)
            for (a, b) in zip(points, points.dropFirst()) where b.along - a.along > 1 {
                XCTAssertLessThanOrEqual(abs(b.z - a.z) / (b.along - a.along), 0.06, "\(message)：\(id) 太陡", file: file, line: line)
            }
        }
        XCTAssertFalse(rails.isEmpty, message, file: file, line: line)
        for heights in ends.values {
            XCTAssertEqual(try XCTUnwrap(heights.max()), try XCTUnwrap(heights.min()), accuracy: 0.02, "\(message)：軌面不連續", file: file, line: line)
        }
        // The crossings.
        var crossings = 0
        for upper in rails where upper.line == place.over {
            for lower in rails where lower.line == place.under {
                for (a, b) in zip(upper.points, upper.points.dropFirst()) where hypot(a.x, a.y) < 200 {
                    for (c, d) in zip(lower.points, lower.points.dropFirst()) where abs(c.x - a.x) < 10 && abs(c.y - a.y) < 10 {
                        let r = (x: b.x - a.x, y: b.y - a.y), t = (x: d.x - c.x, y: d.y - c.y), cross = r.x * t.y - r.y * t.x
                        guard abs(cross) > 1e-6 else { continue }
                        let u = ((c.x - a.x) * t.y - (c.y - a.y) * t.x) / cross, v = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / cross
                        guard (0...1).contains(u), (0...1).contains(v) else { continue }
                        crossings += 1
                        XCTAssertGreaterThanOrEqual(a.z + (b.z - a.z) * u - c.z - (d.z - c.z) * v, 6, "\(message)：上下層淨高不足", file: file, line: line)
                    }
                }
            }
        }
        if let crossing { XCTAssertEqual(crossings > 0, crossing, "\(message)：\(crossings) 處交叉", file: file, line: line) }
        try checkPiers(place, rails: rails, centre: centre, in: session, message, file: file, line: line)
    }

    /// The scene's own piers and columns there, against the lower rails.
    private func checkPiers(_ place: Place, rails: [Rail], centre: (x: Double, y: Double), in session: GameSession, _ message: String,
                            file: StaticString, line: UInt) throws {
        let world = session.world, half = 320 * Self.metre
        let region = WorldRegion(minX: centre.x - half, minY: centre.y - half, maxX: centre.x + half, maxY: centre.y + half)
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: centre.x, originY: centre.y, region: region, world: world, heights: session.heights)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.levelGround(under: snapshot)
        builder.addGround()
        _ = builder.addTrack(snapshot)
        builder.addViaducts()
        let elevated = builder.state.elevated
        XCTAssertEqual(elevated.piers.count, elevated.pierTops.count, file: file, line: line)
        let lower = rails.filter { place.lower.contains($0.line) }.flatMap(\.points)
        for (foot, top) in zip(elevated.piers, elevated.pierTops) + builder.state.guideway.columns.map({ ($0, $0.y) }) {
            // Half a car (1.45 m) and half the narrowest column (0.5 m).
            let near = lower.filter { $0.z < Double(top) - 1 }.map { hypot($0.x - Double(foot.x), $0.y - Double(foot.z)) }.min() ?? .infinity
            XCTAssertGreaterThan(near, 2.4, "\(message)：橋墩站在下層軌道上 (\(foot.x), \(foot.z))", file: file, line: line)
        }
    }
}
