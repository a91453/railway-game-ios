import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1385 (KANSAI-STATION-ALIGNMENT-PHASE2-AND-HARUKA-KYOTO): where
/// the track the game lays stands in three of Kansai's station models,
/// measured in each model's own metres (east and north of the point it is
/// registered at, and along and across its platforms). Decision 1452
/// (CIOPT-35) split the tests into a class a station, each in its own CI
/// shard; this is what the three share:
///
/// - Kyoto (`KansaiStationAlignmentKyotoTests`): the Limited Express
///   Haruka's bay (track 30) ends at its buffer stop at the west end of
///   platform 0, short of the building; before, the track ran on 260 m
///   east through the west tower and the hall.
/// - Osaka (`KansaiStationAlignmentOsakaTests`): the Osaka Loop Line's two
///   tracks stand either side of the island of platforms 1 and 2; before,
///   both lay on its south side, the first 4.5 m further toward the
///   building south of the station.
/// - Shin-Osaka (`KansaiStationAlignmentShinOsakaTests`, decision 1415):
///   the Shinkansen's six tracks stand in the trackways of the model's
///   three middle islands; before (decision 1385, measured only), across
///   the islands 35 m north and 128 m east of them. The JR Kyoto Line's
///   platforms against its ground platforms.
@MainActor
enum KansaiStationAlignment {
    static let metre = RealLineAcquisition.metre

    /// Metres round a model: east and north of `centre`, and along (`u`)
    /// and across (`v`, to the left of `u`) an axis `bearing` degrees
    /// north of east.
    struct Local {
        let east: Double, north: Double

        func along(_ bearing: Double) -> (u: Double, v: Double) {
            let a = bearing * .pi / 180
            return (east * cos(a) + north * sin(a), -east * sin(a) + north * cos(a))
        }
    }

    /// World points as metres round where `landmark` is registered.
    static func registered(_ landmark: Map3DLandmarkRegistration, in world: GameWorld) throws -> (WorldCoordinate) -> Local {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = WorldVector(frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude))
        return { Local(east: (Double($0.x) - centre.x) / metre, north: (centre.y - Double($0.y)) / metre) }
    }

    /// World points as metres round where `landmark` stands in the 3D map
    /// (``Map3DScene/Builder/stationLandmarkPlace(_:snapshot:frame:)``,
    /// which may move it up to 6 m across its track).
    static func placed(_ measured: Map3DKansaiStationsTests.Measured) -> (WorldCoordinate) -> Local {
        let builder = measured.builder, centre = measured.place.centre
        return {
            let point = builder.point($0)
            return Local(east: Double(point.x - centre.x), north: Double(centre.z - point.z))
        }
    }

    /// The centre lines of the track `id` laid, each edge's points.
    static func track(of id: String, in world: GameWorld) throws -> [[WorldCoordinate]] {
        try XCTUnwrap(world.acquisition(of: id)?.track, id).compactMap { world.trackAlignment(of: $0)?.geometry.points }
    }

    /// The bearing of the line from `a` to `b`, in degrees north of east,
    /// from 0 up to 180.
    static func bearing(_ a: Local, _ b: Local) -> Double {
        let degrees = atan2(b.north - a.north, b.east - a.east) * 180 / .pi
        return degrees < 0 ? degrees + 180 : degrees >= 180 ? degrees - 180 : degrees
    }
}
