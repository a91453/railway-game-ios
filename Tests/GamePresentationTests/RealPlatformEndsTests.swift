import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// STATION-ALIGN-APPLY (decision 1022): the real platforms' ends the app
/// carries (`real_platforms.json`), and how a line's stations are moved
/// along its way onto them (``RealLineAcquisition/alignedStations(_:realEnds:half:length:endReach:gap:)``).
final class RealPlatformEndsTests: XCTestCase {
    private let metre = RealLineAcquisition.metre

    func testTheBundledFileIsRead() throws {
        let ends = try XCTUnwrap(BundledRealData.railways().platformEnds)
        XCTAssertGreaterThan(ends.ends.count, 150)
        // Tainan's TRA platforms (the underground ones, decision 1021) and
        // the High Speed Rail's.
        let tainan = try XCTUnwrap(ends.ends(system: "tra_sched", station: "臺南"))
        XCTAssertLessThan(tainan.first.distance(to: tainan.last), 600)
        XCTAssertGreaterThan(tainan.first.distance(to: tainan.last), 100)
        for value in ends.ends.values {
            XCTAssertLessThan(value.first.distance(to: value.last), 2_000)
        }
    }

    func testKeys() {
        XCTAssertEqual(RealPlatformEnds.key(line: "tra:NEIWAN", station: "合興"), "tra:NEIWAN|合興")
        XCTAssertEqual(RealPlatformEnds.key(system: "tra_sched", station: "臺南"), "tra_sched|臺南")
    }

    /// A station moves to its real platforms' middle; one with none, or
    /// whose real platforms lie too far off, stays.
    func testStationsMoveToTheRealPlatformsMiddle() {
        let at: [(along: Double, away: Double)] = [(300, 0), (2_000, 1), (4_000, 2), (6_000, 0)].map { ($0.0 * metre, $0.1 * metre) }
        let ends: [(Double, Double)?] = [nil, (2_050, 2_150), (4_000 + 400, 4_000 + 500), (5_900, 6_000)].map { pair in
            pair.map { ($0.0 * metre, $0.1 * metre) }
        }
        let placed = RealLineAcquisition.alignedStations(
            at, realEnds: ends, half: 60 * metre, length: 6_300 * metre, endReach: 250 * metre, gap: 500 * metre
        )
        XCTAssertEqual(placed.map { $0.along / metre }, [300, 2_100, 4_000, 5_950])
        XCTAssertEqual(placed.map(\.away), at.map(\.away))
    }

    /// Not past where an end's loops still lie on the way, nor nearer a
    /// neighbour than two platforms and their loops (where it was farther).
    func testEndsAndNeighboursKeepTheirRoom() {
        let at: [(along: Double, away: Double)] = [(260, 0), (900, 0), (1_500, 0)].map { ($0.0 * metre, $0.1 * metre) }
        let ends: [(Double, Double)?] = [(100.0, 200.0), (1_150.0, 1_250.0), (1_600.0, 1_700.0)].map { ($0.0 * metre, $0.1 * metre) }
        let placed = RealLineAcquisition.alignedStations(
            at, realEnds: ends, half: 60 * metre, length: 1_760 * metre, endReach: 250 * metre, gap: 400 * metre
        )
        // The first only to 250 m (its loops' reach); the second not to
        // 1,200 m, 300 m short of the third; the third only to 1,510 m.
        XCTAssertEqual(placed.map { $0.along / metre }, [250, 900, 1_510])
    }

    /// The old version's measures Chien handed over on 2026-11-25
    /// (assets-2 `docs/planning/OLD-3D-COMPAT.md` §3–4), so its station
    /// and depot modules still fit once imported: the platforms moved
    /// along their line onto the real ones keep their height over the rail
    /// (1.08–1.15 m) and their edge from the track's middle (1.55–1.76 m,
    /// never under 1.50 m, where a car would touch it), and a building over
    /// the track leaves 6.50 m (``Map3DTrainRoom/trackAbove``). Aligning moves a station along its line
    /// only, never across (``testStationsMoveToTheRealPlatformsMiddle``).
    func testTheOldVersionsPlatformMeasuresHold() {
        XCTAssertTrue((1.08...1.15).contains(Map3DScene.Builder.platformHeight))
        for edge in [Map3DScene.Builder.platformEdge, Map3DScene.Builder.highSpeedPlatformEdge] {
            XCTAssertTrue((1.55...1.76).contains(edge), "\(edge)")
        }
        XCTAssertGreaterThanOrEqual(Map3DTrainRoom.trackAbove, 6.5)
    }

    // MARK: - Kansai's hub stations (decision 1395)

    /// Decision 1395: the stations of Kansai's hubs (Shin-Osaka, Osaka and
    /// Osaka-Umeda, Tennoji) whose platforms OpenStreetMap draws as
    /// outlines, each by its line: how long the platforms are, in metres,
    /// and the compass bearing from their first end to their last, which
    /// is the way the line's stops are listed.
    static let kansaiHubs: [(line: String, station: String, length: Double, bearing: Double)] = [
        ("hankyu:HK", "大阪梅田", 194, 348),
        ("jrwest:A", "大阪", 399, 239),
        ("jrwest:A", "新大阪", 255, 192),
        ("jrwest:HRK", "天王寺", 192, 107),
        ("jrwest:HRK", "新大阪", 276, 190),
        ("jrwest:O", "大阪", 282, 238),
        ("jrwest:O", "天王寺", 183, 108),
        ("jrwest:R", "天王寺", 252, 108),
    ]

    /// Kansai's lines on sale (its pack's `metro_runs.json`).
    static let kansaiLines = [
        "osakametro:M", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:A", "jrwest:O", "jrwest:R", "jrwest:S", "jrwest:HRK",
        "hankyu:HK", "hanshin:HS", "hanshin:HSN", "kintetsu:A",
    ]

    /// Where `point` lies from `origin`, in metres east and north: a flat
    /// plan, near enough over a station's length.
    private static func plan(_ point: RealRailways.Coordinate, from origin: RealRailways.Coordinate) -> (east: Double, north: Double) {
        let metresPerDegree = 6_378_137.0 * Double.pi / 180
        return (
            (point.longitude - origin.longitude) * metresPerDegree * cos(origin.latitude * Double.pi / 180),
            (point.latitude - origin.latitude) * metresPerDegree
        )
    }

    /// Each is in the bundled file under the name its line calls the
    /// station by, as long as the real platforms and lying the way they
    /// do, and the line's own station is by them: no more than
    /// ``RealPlatformEnds/acrossTrusted`` beside the line through their two
    /// ends, no more than ``RealPlatformEnds/farthest`` along it from
    /// their middle.
    func testKansaiHubsHaveTheirRealPlatforms() throws {
        let railways = try BundledRealData.railways()
        let ends = try XCTUnwrap(railways.platformEnds)
        for hub in Self.kansaiHubs {
            let key = RealPlatformEnds.key(line: hub.line, station: hub.station)
            let found = try XCTUnwrap(ends.ends(line: hub.line, station: hub.station), key)
            let runs = try XCTUnwrap(railways.metroRuns[hub.line], key)
            XCTAssertTrue(runs.stops.contains(hub.station), key)
            let stops = try XCTUnwrap(railways.stops[hub.line.replacingOccurrences(of: ":", with: "|")], key)
            let stop = try XCTUnwrap(stops.first { $0.chinese == hub.station }, key)

            XCTAssertEqual(found.first.distance(to: found.last), hub.length, accuracy: 15, key)
            let way = Self.plan(found.last, from: found.first)
            let length = (way.east * way.east + way.north * way.north).squareRoot()
            let bearing = (atan2(way.east, way.north) * 180 / Double.pi + 360).truncatingRemainder(dividingBy: 360)
            let turn = abs((bearing - hub.bearing + 540).truncatingRemainder(dividingBy: 360) - 180)
            XCTAssertLessThanOrEqual(turn, 5, "\(key): \(bearing)°")

            let at = Self.plan(stop.coordinate, from: found.middle)
            let across = (at.east * way.north - at.north * way.east) / length
            let along = (at.east * way.east + at.north * way.north) / length
            XCTAssertLessThanOrEqual(abs(across), RealPlatformEnds.acrossTrusted, "\(key): \(across) m beside its real platforms")
            XCTAssertLessThanOrEqual(abs(along), RealPlatformEnds.farthest, "\(key): \(along) m along from their middle")
        }
    }

    /// Decision 1395: of Kansai's stations only those are in the file.
    /// Not the two whose line lies more than
    /// ``RealPlatformEnds/acrossTrusted`` beside its real platforms (the
    /// Sanyo Shinkansen at Shin-Osaka, the JR Kyoto Line at Kyoto), which
    /// wait for their track to be moved; nor a station whose ends were
    /// worked out from a nominal length rather than read off a platform's
    /// outline, which waits to be measured. One added is added to
    /// ``kansaiHubs`` and to the decision with it.
    func testOnlyTheMeasuredKansaiStationsAreKept() throws {
        let railways = try BundledRealData.railways()
        let ends = try XCTUnwrap(railways.platformEnds)
        for line in Self.kansaiLines {
            XCTAssertNotNil(railways.metroRuns[line], line)
        }
        XCTAssertNil(ends.ends(line: "sanyoshinkansen:SYK", station: "新大阪"), "21.8 m beside its real platforms")
        XCTAssertNil(ends.ends(line: "jrwest:A", station: "京都"), "23.8 m beside its real platforms")
        let kept = ends.ends.keys.filter { key in Self.kansaiLines.contains { key.hasPrefix("\($0)|") } }
        let measured = Self.kansaiHubs.map { RealPlatformEnds.key(line: $0.line, station: $0.station) }
        XCTAssertEqual(Set(kept), Set(measured), "a Kansai station in real_platforms.json that decision 1395 does not list")
    }
}
