import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2409: every station's real platforms (`real_platforms.json`)
/// are by the track its own trains run on. The report that wrote them takes
/// every platform within 30 m of the nearest, so at a station two lines
/// share it could take the other line's (the High Speed Rail's for the
/// Shalun Line's Shalun, the conventional lines' for a Shinkansen's), and
/// the game then laid the station's platforms along those.
///
/// `tools/station-alignment/audit_platforms.py` measures the same and
/// writes the corrections; `reviewed_platforms.json` beside it lists every
/// station more than ``RealPlatformEnds/acrossTrusted`` off and what was
/// found there.
@MainActor
final class RealPlatformTrackDistanceTests: XCTestCase {
    private typealias Coordinate = RealRailways.Coordinate
    private typealias Plan = (east: Double, north: Double)

    /// Where `point` lies from `origin`, in metres.
    private static func plan(_ point: Coordinate, from origin: Coordinate) -> Plan {
        let metresPerDegree = 6_378_137.0 * Double.pi / 180
        return (
            (point.longitude - origin.longitude) * metresPerDegree * cos(origin.latitude * Double.pi / 180),
            (point.latitude - origin.latitude) * metresPerDegree
        )
    }

    /// How far `origin` lies from the line through `points`, in metres;
    /// with `past`, its first and last pieces run on straight, so a
    /// platform past a terminal's end is measured beside the line, not
    /// from its end.
    private static func distance(from origin: Coordinate, to points: [Coordinate], past: Bool = false) -> Double {
        let line = points.map { plan($0, from: origin) }
        var best = Double.infinity
        for index in line.indices.dropLast() {
            let a = line[index], b = line[index + 1]
            let dx = b.east - a.east, dy = b.north - a.north, square = dx * dx + dy * dy
            guard square > 0 else { continue }
            var t = -(a.east * dx + a.north * dy) / square
            if !(past && index == 0) { t = max(t, 0) }
            if !(past && index == line.count - 2) { t = min(t, 1) }
            let east = a.east + dx * t, north = a.north + dy * t
            best = min(best, (east * east + north * north).squareRoot())
        }
        return best
    }

    /// The pieces of the line (or, for a station bought by itself, of its
    /// system's lines through it) an entry's trains run on, as drawn.
    private static func drawn(_ key: String, in railways: RealRailways) -> (system: String, lines: [RealRailways.Line]) {
        let parts = key.split(separator: "|").map(String.init)
        let owner = parts[0].split(separator: ":").map(String.init)
        let system = ["tra": "tra_sched", "trtc": "mrt"][owner[0]] ?? owner[0]
        if owner.count == 2 {
            let own = railways.lines.filter { $0.lineKey == "\(system)|\(owner[1])" }
            if !own.isEmpty { return (system, own) }
        }
        let through = Set(railways.stops.filter { $0.key.hasPrefix("\(system)|") && $0.value.contains { $0.chinese == parts[1] } }.keys)
        return (system, railways.lines.filter { through.contains($0.lineKey) })
    }

    /// From an entry's middle to its nearest track (Taiwan's running tracks
    /// of its system, or its line as drawn), and beside its line run on
    /// past its ends.
    private static func measure(_ key: String, _ ends: RealPlatformEnds.Ends, in railways: RealRailways) -> (away: Double, beside: Double) {
        let (system, lines) = drawn(key, in: railways)
        let middle = ends.middle
        let near = (railways.tracks?.tracks ?? []).filter { track in
            track.system == system
                && abs(track.points[0].latitude - middle.latitude) < 0.1 && abs(track.points[0].longitude - middle.longitude) < 0.1
        }
        let away = (lines.map(\.points) + near.map(\.points)).map { distance(from: middle, to: $0) }.min() ?? .infinity
        let piece = lines.min { distance(from: middle, to: $0.points) < distance(from: middle, to: $1.points) }
        return (away, piece.map { distance(from: middle, to: $0.points, past: true) } ?? .infinity)
    }

    /// Every station more than 15 m from its track was looked at: its own
    /// platforms, kept for a reason, or corrected. One no longer that far
    /// is taken off the list of those kept.
    func testEveryStationFarFromItsTrackWasLookedAt() throws {
        let railways = try BundledRealData.railways()
        let ends = try XCTUnwrap(railways.platformEnds)
        let reviewed = try StationAlignmentReportTests.reviewed.get()
        var far: Set<String> = []
        for (key, value) in ends.ends {
            let measured = Self.measure(key, value, in: railways)
            XCTAssertTrue(measured.away.isFinite, "\(key): no track of its own")
            if measured.away > RealPlatformEnds.acrossTrusted, reviewed.corrected[key] == nil { far.insert(key) }
        }
        XCTAssertGreaterThan(ends.ends.count, 250)
        XCTAssertEqual(far, Set(reviewed.kept.keys), "stations more than 15 m from their track, and those reviewed and kept")
    }

    /// A corrected station's platforms lie within 15 m beside its own
    /// line, and its ends are vertices of its own platforms, no other's.
    func testCorrectedStationsAreByTheirOwnTrack() throws {
        let railways = try BundledRealData.railways()
        let ends = try XCTUnwrap(railways.platformEnds)
        let reviewed = try StationAlignmentReportTests.reviewed.get()
        XCTAssertEqual(reviewed.corrected.count, 14)
        let regions = ["hkmtr": "hong_kong", "kyushushinkansen": "kyushu"]
        var osm: [String: StationAlignmentReportTests.OSMData] = [:]
        for (key, entry) in reviewed.corrected {
            let value = try XCTUnwrap(ends.ends[key], key)
            let beside = Self.measure(key, value, in: railways).beside
            XCTAssertLessThanOrEqual(beside, RealPlatformEnds.acrossTrusted, "\(key): \(beside) m beside its line")

            let region = regions[String(key.prefix { $0 != ":" && $0 != "|" })] ?? "taiwan"
            if osm[region] == nil { osm[region] = try StationAlignmentReportTests.osm(region) }
            let ids = try XCTUnwrap(entry.platforms, key)
            let own = try XCTUnwrap(osm[region]).platforms.filter { ids.contains($0.id) }
            XCTAssertEqual(Set(own.map(\.id)), Set(ids), key)
            let vertices = own.flatMap(\.shapes).flatMap { $0 }
            for end in [value.first, value.last] {
                XCTAssertTrue(
                    vertices.contains { abs($0[0] - end.latitude) < 1.5e-6 && abs($0[1] - end.longitude) < 1.5e-6 },
                    "\(key): \(end) is not on its own platforms"
                )
            }
        }
        for key in reviewed.removed.keys {
            XCTAssertNil(ends.ends[key], "\(key): another line's platforms")
        }
    }
}
