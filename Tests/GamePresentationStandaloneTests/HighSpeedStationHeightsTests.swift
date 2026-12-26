import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2254: how high the tracks of Taiwan High Speed Rail's stations
/// on viaducts stand (``HighSpeedStationHeights``), and how the line climbs
/// to them and comes down again (``TrackRise``).
final class HighSpeedStationHeightsTests: XCTestCase {
    private typealias Heights = HighSpeedStationHeights
    private let metre = RealWorldDemo.metre

    private static func resource(_ name: String) throws -> Any {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealRailways/\(name)")))
    }

    private func track(_ name: String) throws -> Double { try XCTUnwrap(Heights.stations.first { $0.name == name }).track }

    // MARK: - The table

    /// Every station the real line carries on a viaduct, each where the
    /// site's track has it and none of the others; the heights the real ones'.
    func testTheTableIsTheStationsOnViaducts() throws {
        XCTAssertEqual(Heights.stations.map(\.name), ["新竹", "苗栗", "台中", "彰化", "雲林", "嘉義", "台南"])
        let file = try XCTUnwrap(Self.resource("thsr_track.json") as? [String: Any])
        let line = try XCTUnwrap((file["lines"] as? [[String: Any]])?.first)
        var places: [String: (Double, Double)] = [:]
        for station in try XCTUnwrap(line["stations"] as? [[String: Any]]) {
            guard let name = station["name"] as? String, let latitude = station["lat"] as? Double,
                  let longitude = station["lon"] as? Double else { continue }
            places[name] = (latitude, longitude)
        }
        XCTAssertEqual(Set(places.keys).subtracting(Heights.stations.map(\.name)), ["南港", "台北", "板橋", "桃園", "左營"])
        for station in Heights.stations {
            let place = try XCTUnwrap(places[station.name], station.name)
            XCTAssertEqual(station.latitude, place.0, accuracy: 0.00001, station.name)
            XCTAssertEqual(station.longitude, place.1, accuracy: 0.00001, station.name)
            XCTAssertGreaterThanOrEqual(station.track * metre, TrackRise.carriedHeight, "\(station.name): a viaduct's height at least")
        }
        // Taichung's rails 16 to 18 m over the street, 0.85 m over the track.
        XCTAssertEqual(try track("台中") + 0.85, 18.4, accuracy: 0.001)
        // Hsinchu's 13.6 m over its model's foot, 1.8 m under the ground.
        XCTAssertEqual(try track("新竹") + 0.85 + 1.8, 13.6, accuracy: 0.001)
        XCTAssertEqual(try track("台南") + 0.85, 12.5, accuracy: 0.001)
    }

    // MARK: - The line nobody has bought

    /// Level along the platforms, at the site's height again past the climb,
    /// never lower than it was; no steeper than 1.25 % and no bend sharper
    /// than a vertical curve of 25 km.
    func testTheUnboughtLineClimbsGently() {
        for station in Heights.stations {
            func height(_ distance: Double) -> Double { Heights.raised(8, near: [(distance, station.track), (30_000, 17.55)]) }
            for distance in stride(from: -Heights.level, through: Heights.level, by: 20) {
                XCTAssertEqual(height(distance), station.track, accuracy: 1e-9, station.name)
            }
            XCTAssertEqual(height(Heights.level + Heights.climb), 8, accuracy: 1e-9, station.name)
            var steepest = 0.0, sharpest = 0.0
            for distance in stride(from: -2_000.0, through: 2_000, by: 8) {
                let here = height(distance), before = height(distance - 8), after = height(distance + 8)
                XCTAssertGreaterThanOrEqual(here, 8)
                steepest = max(steepest, abs(after - here) / 8)
                sharpest = max(sharpest, abs(after - 2 * here + before) / 64)
            }
            XCTAssertLessThan(steepest, 0.0125, station.name)
            XCTAssertLessThan(sharpest, 1 / 25_000.0, station.name)
        }
        XCTAssertEqual(Heights.raised(20, near: [(0, 17.55)]), 20, "a line higher already stays")
        XCTAssertEqual(Heights.raised(8, near: []), 8)
    }

    // MARK: - The line as it is laid

    /// How far up and down the ground rolls, metres.
    private static let roll = 1.0

    /// 12 km of viaduct over ground that rolls ``roll`` either way, a station of
    /// `stand` metres in the middle, its platforms' level left free as a
    /// bought station's is.
    private func laid(_ stand: Double?, level: TrackRise.Level? = nil) throws -> TrackRise {
        let path = WorldPath([0, 12_000].map { WorldVector(x: $0 * metre, y: 0) })
        let middle = 6_000 * metre, half = Heights.level * metre
        let stands = stand.map { [TrackRise.Carried.Stand(range: middle - half...middle + half, at: middle, height: $0 * metre)] } ?? []
        let ground = { (at: WorldVector) -> Double in Self.roll * self.metre * sin(at.x / (700 * self.metre)) }
        let free = TrackRise.Level(middle - 205 * metre...middle + 205 * metre, from: ground(path.point(at: middle)) + 10 * metre,
                                   to: ground(path.point(at: middle)) + 26 * metre)
        return try XCTUnwrap(TrackRise(
            path: path, ground: ground, water: { _ in false }, levels: [level ?? free],
            carried: [TrackRise.Carried(range: 0...path.length, kind: .bridge, stands: stands)], smooth: true, taut: true
        ))
    }

    /// The station at the real one's height over the ground at its middle,
    /// level from end to end; the viaduct still clear of the ground
    /// everywhere; the grades well within the line's, with no kink.
    func testTheLineClimbsToTheStationAndDownAgain() throws {
        for stand in try [track("台南"), track("台中")] {
            let rise = try laid(stand), middle = 6_000 * metre
            let ground = Self.roll * metre * sin(6_000.0 / 700)
            for distance in stride(from: -Heights.level, through: Heights.level, by: 20) {
                XCTAssertEqual(rise.height(at: middle + distance * metre), ground + stand * metre, accuracy: 1, "\(stand)")
            }
            XCTAssertEqual(try XCTUnwrap(rise.levels.first).height, ground + stand * metre, accuracy: 1, "\(stand): the platforms with it")
            var grades: [Double] = []
            // Clear of the path's ends, which start near the ground.
            for index in rise.heights.indices.dropFirst() where (1_000 * metre...11_000 * metre).contains(rise.distances[index]) {
                grades.append((rise.heights[index] - rise.heights[index - 1]) / (rise.distances[index] - rise.distances[index - 1]))
                let along = rise.distances[index]
                XCTAssertGreaterThan(rise.heights[index] - rise.ground[index], 9.9 * metre, "\(stand): the viaduct \(along / metre) m along")
            }
            XCTAssertLessThan(grades.map(abs).max() ?? 1, 0.025, "\(stand)")
            // From one 8 m sample to the next.
            XCTAssertLessThan(zip(grades, grades.dropFirst()).map { abs($1 - $0) }.max() ?? 1, 0.004, "\(stand)")
        }
    }

    /// A station the viaduct is as high at already is laid as it was, never
    /// lower; a level the player's own track fixes is kept, the station's
    /// height giving way.
    func testNoStationComesDown() throws {
        let plain = try laid(nil)
        XCTAssertLessThan(plain.height(at: 6_000 * metre) - Self.roll * metre * sin(6_000.0 / 700), 11.5 * metre)
        XCTAssertEqual(try laid(10).heights, plain.heights)
        let fixed = TrackRise.Level(5_795 * metre...6_205 * metre, at: 14 * metre)
        XCTAssertEqual(try laid(17.55, level: fixed).height(at: 6_000 * metre), 14 * metre, accuracy: 0.5)
    }

    /// The stands go to the viaduct a station is on, of its own system only.
    func testTheStationsStandOnTheirViaducts() throws {
        let station = try XCTUnwrap(Heights.stations.first { $0.name == "台中" })
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude, longitudeDegrees: station.longitude))
        let frame = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        let middle = WorldVector(frame.worldPosition(latitude: station.latitude, longitude: station.longitude))
        func path(east: Double) -> WorldPath {
            WorldPath([-2_000.0, 2_000].map { WorldVector(x: middle.x + east * metre, y: middle.y + $0 * metre) })
        }
        let found = try XCTUnwrap(Heights.stands(along: path(east: 30), frame: frame, system: "thsr_sched").first)
        XCTAssertEqual(found.at, 2_000 * metre, accuracy: metre)
        XCTAssertEqual(found.height, 17.55 * metre, accuracy: 0.001)
        XCTAssertEqual(found.range.upperBound - found.range.lowerBound, 2 * Heights.level * metre, accuracy: 0.001)
        XCTAssertTrue(Heights.stands(along: path(east: 80), frame: frame, system: "thsr_sched").isEmpty, "another line's track")
        XCTAssertTrue(Heights.stands(along: path(east: 30), frame: frame, system: "tra_sched").isEmpty)
    }
}
