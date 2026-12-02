import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1110 (continued): the fairy-tale park on Hong Kong's map
/// (``Map3DHKDreamPark``) stands whole on level ground, its rides turning.
final class Map3DHKDreamParkTests: XCTestCase {
    /// The park's ground is one level from fence to fence (``Map3DLevelledSite``):
    /// the surface model rose 5 m under its south half; the real map's
    /// back lanes inside it are left out, the roads round it kept; and
    /// the scene stands every ride whose parts turn, on that level.
    func testTheParkStandsLevel() throws {
        let ground = try HongKongBaseMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let site = Map3DHKDreamPark.site
        let at = frame.worldPosition(latitude: site.latitude, longitude: site.longitude)
        let half = 600 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        var heights: [Float] = []
        for north in stride(from: site.south, through: site.north, by: 50) {
            for east in stride(from: site.west, through: site.east, by: 50) {
                heights.append(builder.drawnGround(x: east, z: -north))
            }
        }
        let low = try XCTUnwrap(heights.min()), high = try XCTUnwrap(heights.max())
        XCTAssertLessThan(high - low, 0.01, "the park's ground from \(low) m to \(high) m")

        let tiles = try HongKongBaseMapTests.tiles()
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        let squares = builder.levelledSiteSquares(frame: frame)
        XCTAssertEqual(squares.count, 1)
        let left = map.leavingOutServiceRoads(within: squares)
        let gone = map.roads.count - left.roads.count
        XCTAssertGreaterThan(gone, 20, "the park's back lanes")
        XCTAssertTrue(left.roads.allSatisfy { road in
            road.kind != .service || road.bridgeLevel != 0 || !squares.contains { s in
                road.points.allSatisfy { Float($0.x) >= s.minX && Float($0.x) <= s.maxX && Float($0.z) >= s.minZ && Float($0.z) <= s.maxZ }
            }
        })
        XCTAssertEqual(left.roads.filter { $0.kind != .service }.count, map.roads.filter { $0.kind != .service }.count,
                       "no road but a service road is left out")

        let scene = Map3DScene(world: world, focus: (at.x, at.y), baseMap: tiles, heights: ground.heights)
        let rides = scene.turningRides.placements
        XCTAssertEqual(Set(rides.map(\.landmark)),
                       ["hk-park-carousel", "hk-park-teacups", "hk-park-arm-spinner", "hk-park-rocket-spinner"])
        for ride in rides { XCTAssertEqual(ride.foot.y, low, accuracy: 0.01, ride.landmark) }
    }
}
