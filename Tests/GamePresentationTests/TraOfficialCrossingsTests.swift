import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1092 (`REF-TRA-OFFICIAL-CROSSINGS`): tests for Taiwan Railway's
/// 384 official level crossings dataset (``TraOfficialCrossings``) and the
/// calibration layer in ``Map3DScene/Builder/addRealLevelCrossings()``.
final class TraOfficialCrossingsTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A 1,024 m square flat world at 20 m elevation, anchored at (`latitude`,
    /// `longitude`) so the middle of the world (512 m, 512 m) sits on that
    /// WGS84 coordinate.
    private func anchoredWorld(latitude: Double, longitude: Double) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts),
                                  clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0),
                                                       heights: [Int16](repeating: 20, count: side * side)))])
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        world.setGeoAnchor(anchor)
        return world
    }

    private func road(_ points: [(Double, Double)], level: Int = 0, kind: Map3DBaseMap.RoadKind = .secondary) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false,
                          points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) },
                          bounds: Self.bounds, bridgeLevel: level)
    }

    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road], real: [[Map3DPoint]] = []) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realSurfaceLines = real
        builder.addRealLevelCrossings()
        return builder
    }

    /// Dataset integrity: 384 active official crossings, valid Taiwan WGS84
    /// bounds, non-empty names/lines, valid track counts, and key entries.
    func testDatasetIntegrity() throws {
        let all = TraOfficialCrossings.all
        XCTAssertEqual(all.count, 384)
        for entry in all {
            XCTAssertFalse(entry.name.isEmpty)
            XCTAssertFalse(entry.line.isEmpty)
            XCTAssertTrue(TraOfficialCrossings.latitudeRange.contains(entry.latitude),
                          "\(entry.name) lat \(entry.latitude) out of Taiwan bounds")
            XCTAssertTrue(TraOfficialCrossings.longitudeRange.contains(entry.longitude),
                          "\(entry.name) lon \(entry.longitude) out of Taiwan bounds")
            XCTAssertLessThanOrEqual(entry.tracks, 6)
        }
        let beipu = try XCTUnwrap(all.first { $0.name == "北埔村" && $0.line == "北迴線" })
        XCTAssertEqual(beipu.tracks, 6)
        XCTAssertEqual(beipu.kind, .first)
        XCTAssertEqual(beipu.electrified, true)

        let dapu = try XCTUnwrap(all.first { $0.name == "大埔路" && $0.line == "宜蘭線" })
        XCTAssertEqual(dapu.tracks, 4)

        let ruiping = try XCTUnwrap(all.first { $0.name == "瑞平" && $0.line == "PINGXI" })
        XCTAssertEqual(ruiping.tracks, 1)
        XCTAssertEqual(ruiping.electrified, false)
    }

    /// Blind-spot fill-in: when OSM roads miss an official TRA crossing on a
    /// Taiwan map, the calibration layer snaps it onto the nearest surface
    /// track, sets perpendicular road orientation and official spread, and
    /// lays both barrier posts without floating.
    func testBlindSpotFillInSnapsToTrackAndCalibratesSpread() throws {
        let entry = try XCTUnwrap(TraOfficialCrossings.all.first { $0.name == "成功路" && $0.line == "縱貫線北段" })
        let world = try anchoredWorld(latitude: entry.latitude, longitude: entry.longitude)
        let rails = Float(20) + Map3DScene.railLift
        // Surface track runs east-west 4 m south of the exact official coordinate (z = 516).
        let track = [[Map3DPoint(100, rails, 516), Map3DPoint(900, rails, 516)]]
        let builder = built(world, roads: [], real: track)

        XCTAssertEqual(builder.state.streets.crossings.count, 1)
        let crossing = try XCTUnwrap(builder.state.streets.crossings.first)
        XCTAssertEqual(crossing.officialName, "成功路")
        XCTAssertEqual(crossing.officialTracks, 2)
        XCTAssertEqual(crossing.electrified, true)
        XCTAssertEqual(crossing.point.x, 512, accuracy: 0.5)
        XCTAssertEqual(crossing.point.z, 516, accuracy: 0.2, "snapped onto surface track")
        XCTAssertEqual(crossing.point.y, rails, accuracy: 0.05)
        XCTAssertEqual(crossing.spread, 4, accuracy: 0.1, "2 tracks → 4 m spread")
        XCTAssertEqual(crossing.kind, .minor)
        XCTAssertEqual(abs(crossing.along.z), 1, accuracy: 0.01, "perpendicular to east-west track")
        XCTAssertEqual(crossing.gateFeet.map(\.end), [-1, 1])
    }

    /// Blind-spot fill-in adopts a nearby crossing road's direction and class
    /// even when the road ended just short of the track (so procedural skipped it).
    func testBlindSpotAdoptsNearbyRoadDirectionAndKind() throws {
        let entry = try XCTUnwrap(TraOfficialCrossings.all.first { $0.name == "瑞平" && $0.line == "PINGXI" })
        let world = try anchoredWorld(latitude: entry.latitude, longitude: entry.longitude)
        let rails = Float(20) + Map3DScene.railLift
        let track = [[Map3DPoint(100, rails, 512), Map3DPoint(900, rails, 512)]]
        // Road ends 5 m short of the track at a slight diagonal, so procedural
        // road × track misses it, but official fill-in picks up its angle & kind.
        let stubRoad = road([(500, 300), (512, 507)], kind: .tertiary)
        let builder = built(world, roads: [stubRoad], real: track)

        XCTAssertEqual(builder.state.streets.crossings.count, 1)
        let crossing = try XCTUnwrap(builder.state.streets.crossings.first)
        XCTAssertEqual(crossing.officialName, "瑞平")
        XCTAssertEqual(crossing.kind, .tertiary)
        XCTAssertEqual(crossing.spread, 0, accuracy: 0.01, "single-track branch crossing")
    }

    /// Multi-track spread calibration & deduplication: when procedural detects
    /// a single track polyline (plus a nearby spurious duplicate hit) at a
    /// 4-track official crossing (`大埔路`), calibration deduplicates the
    /// fragment, widens spread to 12 m, and generates 4 rubber deck panels.
    func testMultiTrackCalibrationAndDeduplication() throws {
        let entry = try XCTUnwrap(TraOfficialCrossings.all.first { $0.name == "大埔路" && $0.line == "宜蘭線" })
        let world = try anchoredWorld(latitude: entry.latitude, longitude: entry.longitude)
        let rails = Float(20) + Map3DScene.railLift
        let track = [[Map3DPoint(100, rails, 512), Map3DPoint(900, rails, 512)]]
        // Two closely-spaced parallel roads 6 m apart crossing the single polyline.
        let mainRoad = road([(512, 300), (512, 724)], kind: .secondary)
        let duplicateFragment = road([(518, 300), (518, 724)], kind: .minor)
        let builder = built(world, roads: [mainRoad, duplicateFragment], real: track)

        XCTAssertEqual(builder.state.streets.crossings.count, 1, "duplicate fragment deduplicated")
        let crossing = try XCTUnwrap(builder.state.streets.crossings.first)
        XCTAssertEqual(crossing.officialName, "大埔路")
        XCTAssertEqual(crossing.officialTracks, 4)
        XCTAssertEqual(crossing.spread, 12, accuracy: 0.1, "4 tracks × 4 m spacing = 12 m")
        XCTAssertEqual(crossing.kind, .secondary, "kept the closest matched road")
        XCTAssertEqual(Map3DLevelCrossingDeck.tracks(of: crossing).count, 4, "one rubber panel per track")
    }

    /// Elevated or absent track at an official crossing produces NO floating
    /// crossing.
    func testNoFloatingCrossingWhenTrackElevatedOrAbsent() throws {
        let entry = try XCTUnwrap(TraOfficialCrossings.all.first { $0.name == "北埔村" && $0.line == "北迴線" })
        let world = try anchoredWorld(latitude: entry.latitude, longitude: entry.longitude)
        // Track on viaduct 10 m above ground.
        let elevated = [[Map3DPoint(100, 30, 512), Map3DPoint(900, 30, 512)]]
        XCTAssertTrue(built(world, roads: [], real: elevated).state.streets.crossings.isEmpty, "elevated track")
        // Track 40 m away (outside snap radius).
        let farAway = [[Map3DPoint(100, Float(20) + Map3DScene.railLift, 560), Map3DPoint(900, Float(20) + Map3DScene.railLift, 560)]]
        XCTAssertTrue(built(world, roads: [], real: farAway).state.streets.crossings.isEmpty, "too far from track")
    }

    /// Outside Taiwan (e.g. Fukuoka, Japan), Taiwan's official crossings are
    /// never applied.
    func testNonTaiwanWorldIgnoresTraOfficialCrossings() throws {
        let world = try anchoredWorld(latitude: 33.5900, longitude: 130.4204)
        let rails = Float(20) + Map3DScene.railLift
        let track = [[Map3DPoint(100, rails, 512), Map3DPoint(900, rails, 512)]]
        let builder = built(world, roads: [], real: track)
        XCTAssertTrue(builder.state.streets.crossings.isEmpty)
    }
}
