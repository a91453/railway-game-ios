import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// LANDMARK-PLINTH: a landmark with a ``Map3DLandmarkRegistration/plinth``
/// stands on the highest drawn ground under its foot, so no part of its
/// foot is sunk into the ground (Dazaifu's hall's porch and railing were,
/// the ground under it rising 2.6 m), on a base that reaches down below
/// the lowest ground under it, so it floats nowhere either.
final class Map3DLandmarkPlinthTests: XCTestCase {
    static var plinthed: [Map3DLandmarkRegistration] { Map3DLandmarkRegistry.landmarks.filter { $0.plinth != nil } }

    func testDazaifusHallAndGateStandOnABase() {
        let ids = Set(Self.plinthed.map(\.id))
        XCTAssertTrue(ids.isSuperset(of: ["jp-dazaifu-honden", "jp-dazaifu-romon"]), "\(ids)")
        // Decision 1284: three of Kansai's hero stations stand on a base too;
        // decision 1898: and Taiwan's old Kaohsiung station.
        XCTAssertTrue(Self.plinthed.allSatisfy { ["fukuoka", "hongkong", "kansai", "taiwan"].contains($0.map) && $0.sink == 0 && $0.deck == nil })
    }

    func testNoFootIsSunkAndNoneFloats() throws {
        for landmark in Self.plinthed {
            let stood = try Self.built(landmark)
            XCTAssertEqual(stood.foot, stood.high, accuracy: 0.05, "\(landmark.id): its foot on the highest ground under it")
            XCTAssertLessThanOrEqual(stood.lowest, stood.low - LandmarkMesh.plinthTuck + 0.05,
                                     "\(landmark.id): its base down below the lowest ground under it")
        }
    }

    /// LANDMARK-PLINTH-DEFAULT (decision 1053): a landmark that asked for
    /// no base takes one of its own accord where its uphill side would be
    /// in the ground: Karatsu castle's keep (6.5 m from one side to the
    /// other on the map's ground) and Kokura castle's (5.4 m). Kumamoto
    /// castle's keep, one of the two until decision 2118, has a sink now.
    func testALandmarkThatAskedForNoneTakesOneOnASlope() throws {
        for id in ["jp-castles-karatsu", "jp-castles-kokura"] {
            let landmark = try XCTUnwrap(Map3DLandmarkRegistry.registration(id))
            XCTAssertNil(landmark.plinth)
            XCTAssertTrue(landmark.takesDefaultPlinth)
            let stood = try Self.built(landmark)
            XCTAssertGreaterThan(stood.high - stood.low, 3, id)
            XCTAssertEqual(stood.foot, min(stood.high, stood.low + LandmarkMesh.plinthMost), accuracy: 0.1,
                           "\(id): its foot on the highest ground under it (capped at plinthMost)")
            XCTAssertLessThanOrEqual(stood.lowest, stood.low - LandmarkMesh.plinthTuck + 0.1, "\(id): its base down below the lowest ground under it")
            XCTAssertTrue(stood.colours.contains(LandmarkMesh.plinthStone), "\(id): of stone")
        }
    }

    /// One with a floor, a deck, a foot or a station of its own, and those
    /// named to stand low, take none.
    func testThoseThatStandTheirOwnWayTakeNone() throws {
        for id in ["hk-peak-tower", "tw-bitan-bridge", "tw-miramar-wheel", "hakata-station", "jp-dazaifu-honden", "jp-bridges-tsujun",
                   "jp-dazaifu-taiko-bridge", "tw-dragon-tiger-pagodas"] {
            XCTAssertFalse(try XCTUnwrap(Map3DLandmarkRegistry.registration(id), id).takesDefaultPlinth, id)
        }
        XCTAssertTrue(LandmarkMesh.standingLow.allSatisfy { Map3DLandmarkRegistry.registration($0) != nil }, "each a landmark")
    }

    /// Where the floor goes and how deep the base: nowhere under half a
    /// metre, the highest ground past it, six metres over the lowest at
    /// most, never lower than it stood.
    func testTheDefaultFooting() throws {
        XCTAssertNil(LandmarkMesh.defaultFooting(heights: [10, 10.4], standing: 10))
        XCTAssertNil(LandmarkMesh.defaultFooting(heights: [], standing: 10))
        let hall = try XCTUnwrap(LandmarkMesh.defaultFooting(heights: [10, 11, 12], standing: 10))
        XCTAssertEqual(hall.floor, 12)
        XCTAssertEqual(hall.depth, 2 + LandmarkMesh.plinthTuck, accuracy: 1e-5)
        let steep = try XCTUnwrap(LandmarkMesh.defaultFooting(heights: [10, 20], standing: 10))
        XCTAssertEqual(steep.floor, 10 + LandmarkMesh.plinthMost)
        XCTAssertEqual(steep.depth, LandmarkMesh.plinthMost + LandmarkMesh.plinthTuck, accuracy: 1e-5)
        // Its body's corners lower than any ground under its foot (a round
        // hall in its square box).
        let round = try XCTUnwrap(LandmarkMesh.defaultFooting(heights: [10.2, 10.3], standing: 9))
        XCTAssertEqual(round.floor, 10.3)
        XCTAssertEqual(round.depth, 0.1 + LandmarkMesh.plinthTuck, accuracy: 1e-4)
        // And higher than six metres over the lowest: it stays.
        let high = try XCTUnwrap(LandmarkMesh.defaultFooting(heights: [0, 20], standing: 9))
        XCTAssertEqual(high.floor, 9)
    }

    /// `landmark` built on its map's ground: how high its model's foot
    /// was set and the lowest of what was built under it, the highest and
    /// lowest drawn ground under its foot, and its colours.
    static func built(_ landmark: Map3DLandmarkRegistration) throws -> (foot: Float, lowest: Float, high: Float, low: Float, colours: Set<UInt32>) {
        var builder: Map3DScene.Builder
        let frame: RealWorldFrame
        if landmark.map == "taiwan" {
            (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                           longitude: landmark.longitude, half: 200)
        } else {
            let ground = switch landmark.map {
            case "hongkong": try HongKongMapTests.ground()
            case "kansai": try KansaiRailwaysTests.ground()
            default: try FukuokaRailwaysTests.ground()
            }
            var world = GameWorld.newOverseasGame(ground)
            try world.mapGround()
            frame = try XCTUnwrap(RealWorldFrame(world: world))
            let metre = Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let region = WorldRegion(minX: at.x - 200 * metre, minY: at.y - 200 * metre, maxX: at.x + 200 * metre, maxY: at.y + 200 * metre)
            builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        }
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), landmark.id)
        let model = landmark.model(full: true)
        let foot = try XCTUnwrap(model.footOutline(), landmark.id)
        // A landmark's roof can cantilever past its foot (e.g. West Kowloon
        // Station's south V-wing), so compare against the highest vertex inside
        // `foot.ring`.
        let top = try XCTUnwrap(model.vertices.filter { LandmarkMesh.contains(foot.ring, (x: $0.x, y: $0.y)) }.map(\.z).max())
        var built: [Map3DVertex] = []
        for mesh in builder.nearMeshes.values {
            for vertex in mesh.vertices where LandmarkMesh.contains(foot.ring, (x: vertex.x, y: -vertex.z)) { built.append(vertex) }
        }
        // Where its model's foot was set: its top's height less the model's.
        let placed = try XCTUnwrap(built.map(\.y).max()) - top
        // A station landmark stands on its separate parts' ground, not on
        // the open tracks between them (decision 1284: Shin-Osaka's hull
        // spans the JR lines beside its concourse).
        let rings = landmark.station == nil ? [foot.ring] : model.footConnectedParts()?.rings ?? [foot.ring]
        let heights = rings.flatMap { LandmarkMesh.plinthSamples($0, step: 1) }.map { builder.drawnGround(x: $0.x, z: -$0.y) }
        return (placed + foot.z, try XCTUnwrap(built.map(\.y).min()), try XCTUnwrap(heights.max()), try XCTUnwrap(heights.min()),
                Set(built.map(\.color)))
    }

    /// The outline round a model's foot is its convex hull, counter-clockwise.
    func testFootOutline() {
        let ring = LandmarkMesh.convexHull([(x: 0, y: 0), (x: 2, y: 0), (x: 1, y: 1), (x: 2, y: 2), (x: 0, y: 2), (x: 1, y: 0)])
        XCTAssertEqual(ring.map(\.x), [0, 2, 2, 0])
        XCTAssertEqual(ring.map(\.y), [0, 0, 2, 2])
        XCTAssertTrue(LandmarkMesh.contains(ring, (x: 1, y: 1)))
        XCTAssertFalse(LandmarkMesh.contains(ring, (x: 3, y: 1)))
        XCTAssertEqual(LandmarkMesh.plinthSamples(ring, step: 1).count, 4 + 9)
    }
}
