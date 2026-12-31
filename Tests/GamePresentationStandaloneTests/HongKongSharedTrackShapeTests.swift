import Foundation
import XCTest

/// Decision 2406: where Hong Kong's Airport Express and Tung Chung Line
/// share one pair of tracks, the pack draws one line on each, side by side,
/// and they meet only where one really runs over the other.
final class HongKongSharedTrackShapeTests: XCTestCase {
    private struct Point { var x: Double, y: Double }

    private struct Track: Decodable {
        struct Properties: Decodable { var id: String }
        struct Geometry: Decodable { var coordinates: [[Double]] }
        var properties: Properties
        var geometry: Geometry
    }

    private struct Tracks: Decodable { var features: [Track] }

    private static let pack = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources/MapPacks/hongkong")
    private static let sunnyBay = flat(longitude: 114.028894, latitude: 22.33182)
    private static let expo = flat(longitude: 113.942219, latitude: 22.321997)

    /// Metres about the airport: a flat map is within a few centimetres over a few metres.
    private static func flat(longitude: Double, latitude: Double) -> Point {
        Point(x: (longitude - 114) * 111_320 * cos(22.33 * .pi / 180), y: (latitude - 22.33) * 110_740)
    }

    private func shapes() throws -> (express: [Point], local: [Point]) {
        let tracks = try JSONDecoder().decode(Tracks.self, from: Data(contentsOf: Self.pack.appendingPathComponent("track_lines.geojson"))).features
        func shape(_ id: String) throws -> [Point] {
            try XCTUnwrap(tracks.first { $0.properties.id == id }).geometry.coordinates.map { Self.flat(longitude: $0[0], latitude: $0[1]) }
        }
        return try (shape("AEL"), shape("TCL"))
    }

    /// Where `point` is nearest `line`: how far off, on its right above 0,
    /// and how far along it.
    private func beside(_ point: Point, _ line: [Point]) -> (right: Double, along: Double) {
        var best = (off: Double.infinity, right: 0.0, along: 0.0), along = 0.0
        for (a, b) in zip(line, line.dropFirst()) {
            let dx = b.x - a.x, dy = b.y - a.y, length = hypot(dx, dy)
            guard length > 0 else { continue }
            let share = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / (length * length)))
            let ex = point.x - a.x - share * dx, ey = point.y - a.y - share * dy, off = hypot(ex, ey)
            if off < best.off { best = (off, dy * ex - dx * ey >= 0 ? off : -off, along + share * length) }
            along += length
        }
        return (best.right, best.along)
    }

    /// Every place the sides of two lines cross or touch, one for each within a metre.
    private func meetings(_ first: [Point], _ second: [Point]) -> [Double] {
        func side(_ p: Point, _ q: Point, _ r: Point) -> Double { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        var found: [Double] = [], along = 0.0
        for (p, q) in zip(first, first.dropFirst()) {
            let length = hypot(q.x - p.x, q.y - p.y)
            for (r, s) in zip(second, second.dropFirst())
            where max(p.x, q.x) >= min(r.x, s.x) && min(p.x, q.x) <= max(r.x, s.x) && max(p.y, q.y) >= min(r.y, s.y) && min(p.y, q.y) <= max(r.y, s.y) {
                let start = side(r, s, p), end = side(r, s, q)
                guard side(p, q, r) * side(p, q, s) <= 0, start * end <= 0 else { continue }
                let place = along + (start == end ? 0 : start / (start - end)) * length
                if found.allSatisfy({ abs($0 - place) > 1 }) { found.append(place) }
            }
            along += length
        }
        return found.sorted()
    }

    /// From Sunny Bay to AsiaWorld-Expo they were drawn across each other
    /// time after time. Two places are left, both real: the Airport Express
    /// in its tunnel under the Tung Chung Line, and over that line's tunnel
    /// at Tung Chung.
    func testFromSunnyBayToTheExpoTheyMeetOnlyWhereOneRunsOverTheOther() throws {
        let (express, local) = try shapes()
        let bay = beside(Self.sunnyBay, express), expo = beside(Self.expo, express)
        XCTAssertLessThan(abs(bay.right), 60)
        XCTAssertLessThan(abs(expo.right), 60)
        let found = meetings(express, local).filter { $0 >= bay.along && $0 <= expo.along }
        XCTAssertEqual(found.count, 2, "\(found)")
        XCTAssertGreaterThan(try XCTUnwrap(found.last) - XCTUnwrap(found.first), 2_000)
    }

    /// Decision 2443: from end to end, not only on the shared tracks, the two
    /// meet nowhere on the ground: at each place one of them is in a tunnel
    /// or on a bridge. Under the harbour they are in one tunnel, on one line.
    func testTheyMeetNowhereOnTheGround() throws {
        struct Structures: Decodable {
            struct Structure: Decodable {
                var kind: String
                var points: [[Double]]
            }

            var structures: [Structure]
        }
        let (express, local) = try shapes()
        let structures = try JSONDecoder().decode(Structures.self, from: Data(contentsOf: Self.pack.appendingPathComponent("rail_structures.json"))).structures
            .filter { $0.kind == "bridge" || $0.kind == "tunnel" }
            .map { $0.points.map { Self.flat(longitude: $0[0], latitude: $0[1]) } }
        XCTAssertFalse(structures.isEmpty)
        let found = meetings(express, local)
        XCTAssertFalse(found.isEmpty)
        var along = 0.0
        for (a, b) in zip(express, express.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y)
            for place in found where place >= along && place < along + length {
                let share = (place - along) / length, at = Point(x: a.x + share * (b.x - a.x), y: a.y + share * (b.y - a.y))
                XCTAssertTrue(structures.contains { abs(beside(at, $0).right) < 1.5 }, "on the ground \(place) m along")
            }
            along += length
        }
    }

    /// Every ten metres of the shared tracks, from past Tsing Yi to where
    /// they part: the Airport Express on the right-hand one, a real pair's
    /// spacing away.
    func testTheyStandSideBySideOnTheSharedTracks() throws {
        let (express, local) = try shapes()
        var along = 0.0, next = 12_200.0, checked = 0
        for (a, b) in zip(express, express.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y)
            while next <= along + length, next < 27_900 {
                let share = (next - along) / length
                let right = beside(Point(x: a.x + share * (b.x - a.x), y: a.y + share * (b.y - a.y)), local).right
                XCTAssertGreaterThan(right, 3.8, "at \(next)")
                XCTAssertLessThan(right, 9.5, "at \(next)")
                next += 10
                checked += 1
            }
            along += length
        }
        XCTAssertEqual(checked, 1_570)
    }
}
