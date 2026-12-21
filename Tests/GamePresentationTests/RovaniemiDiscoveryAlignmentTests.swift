import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1743: Rovaniemi's curated discovery spots stand on the real
/// track of its map pack (`vr.json`), the Kemijoki one on the railway
/// bridge of `rail_structures.json`, and the station's guide names the
/// building's plaster and brick, not wood.
final class RovaniemiDiscoveryAlignmentTests: XCTestCase {
    private static func packFile(_ name: String) throws -> Data {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        return try Data(contentsOf: pack.root.appendingPathComponent(name))
    }

    /// Every VR line's shape, as (latitude, longitude) points.
    private static func trackLines() throws -> [[(Double, Double)]] {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: packFile("vr.json")) as? [String: Any])
        let lines = try XCTUnwrap(object["lines"] as? [[String: Any]])
        return try lines.map { line in
            let shape = try XCTUnwrap(line["shape"] as? [[Double]])
            return shape.map { ($0[0], $0[1]) }
        }
    }

    /// Metres from `point` to the segment `a`–`b` on a local flat plane.
    private static func metres(_ point: (Double, Double), _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let kx = 111_320 * cos(point.0 * .pi / 180), ky = 110_540.0
        let ax = (a.1 - point.1) * kx, ay = (a.0 - point.0) * ky
        let dx = (b.1 - a.1) * kx, dy = (b.0 - a.0) * ky
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, -(ax * dx + ay * dy) / length))
        return hypot(ax + t * dx, ay + t * dy)
    }

    private static func metres(_ point: (Double, Double), toPolyline line: [(Double, Double)]) -> Double {
        zip(line, line.dropFirst()).map { metres(point, $0, $1) }.min() ?? .infinity
    }

    private func spot(_ id: String) throws -> RailScenicSpot {
        try XCTUnwrap(RailDiscovery.curatedSpots(for: .rovaniemi).first { $0.id == id }, id)
    }

    func testEverySpotLiesOnTheRealTrack() throws {
        let lines = try Self.trackLines()
        let spots = RailDiscovery.curatedSpots(for: .rovaniemi)
        XCTAssertEqual(spots.count, 4)
        for spot in spots {
            let point = (spot.latitude, spot.longitude)
            let nearest = lines.map { Self.metres(point, toPolyline: $0) }.min() ?? .infinity
            XCTAssertLessThanOrEqual(nearest, 100, "\(spot.id) is \(Int(nearest)) m from the track")
        }
    }

    func testKemijokiSpotIsOnTheRailwayBridge() throws {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.packFile("rail_structures.json")) as? [String: Any])
        let structures = try XCTUnwrap(object["structures"] as? [[String: Any]])
        // OSM way 114708519: the VR bridge over the Kemijoki, some 380 m.
        let bridge = try XCTUnwrap(structures.first { ($0["way"] as? Int) == 114_708_519 })
        XCTAssertEqual(bridge["kind"] as? String, "bridge")
        let points = try XCTUnwrap(bridge["points"] as? [[Double]]).map { ($0[1], $0[0]) }
        let kemijoki = try spot("fi-kemijoki-bridge")
        let distance = Self.metres((kemijoki.latitude, kemijoki.longitude), toPolyline: points)
        XCTAssertLessThanOrEqual(distance, 100, "fi-kemijoki-bridge is \(Int(distance)) m from the bridge")
    }

    func testStationGuideDoesNotCallTheBuildingWooden() throws {
        let station = try spot("fi-rovaniemi-station")
        XCTAssertFalse(station.guideZH.contains("木色"))
        XCTAssertTrue(station.guideZH.contains("1953"))
    }
}

