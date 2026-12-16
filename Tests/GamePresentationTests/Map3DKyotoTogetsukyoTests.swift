import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1639: Togetsukyo crosses the Katsura at Arashiyama.
final class Map3DKyotoTogetsukyoTests: XCTestCase {
    private let bridge = Map3DKyotoTogetsukyo.registration

    func testTheBridgeBearingAndUpstreamPosts() throws {
        let registered = try XCTUnwrap(Map3DLandmarkRegistry.registration("kansai-kyoto-togetsukyo"))
        XCTAssertEqual(registered.map, "kansai")
        XCTAssertEqual(registered.latitude, 35.0128703, accuracy: 1e-7)
        XCTAssertEqual(registered.longitude, 135.6777636, accuracy: 1e-7)
        let deck = try XCTUnwrap(registered.deck)
        XCTAssertEqual(deck, 5.3)
        for full in [true, false] {
            let model = registered.model(full: full)
            XCTAssertEqual(model.indices.count / 3, full ? 5_232 : 2_272)
            let ends = try XCTUnwrap(Map3DScene.Builder.deckEnds(of: model, deck: deck))
            XCTAssertEqual(hypot(ends[0].x - ends[1].x, ends[0].y - ends[1].y), 154.33, accuracy: 0.05)

            // deckEnds spans opposite pavement corners. Measure the bearing
            // to the middle of the carriageway at the north abutment.
            let road = model.vertices.filter { $0.color == Map3DPalette.slateRoofTile && $0.y > 75 }
            let west = try XCTUnwrap(road.min { $0.x < $1.x })
            let east = try XCTUnwrap(road.max { $0.x < $1.x })
            let bearing = atan2(west.x + east.x, west.y + east.y)
            XCTAssertEqual(bearing * 180 / .pi, 5.9, accuracy: 0.02)

            // Both sides have diagonal braces, but only the upstream side
            // has the row of posts beyond the 11.4 m wide deck.
            let feet = model.vertices.filter { $0.color == Map3DPalette.timberSiding && $0.z == 0 }
            let upstream = feet.map { $0.y * sin(bearing) - $0.x * cos(bearing) }
            XCTAssertEqual(try XCTUnwrap(upstream.max()), 6.1, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(upstream.min()), -5.5, accuracy: 0.02)
        }
    }

    func testTheRoadMeetsTheBanksAndReplacesTheMapBridge() throws {
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(
            map: bridge.map, latitude: bridge.latitude, longitude: bridge.longitude, half: 300)
        let deck = try XCTUnwrap(bridge.deck)
        let ends = try XCTUnwrap(Map3DScene.Builder.deckEnds(of: bridge.model(full: true), deck: deck))
        let banks = ends.map { builder.drawnGround(x: $0.x, z: -$0.y) }
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(bridge.id))
        let road = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.slateRoofTile && abs($0.z) > 75 }
        let level = (banks[0] + banks[1]) / 2
        for (end, bank) in zip(ends, banks) {
            let surface = try XCTUnwrap(road.first { $0.z * end.y < 0 })
            XCTAssertEqual(surface.y, level, accuracy: 0.01)
            XCTAssertEqual(surface.y, bank, accuracy: 0.2)
        }

        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[bridge.map]).get()
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped),
                                     cities: ground.baseMaps)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let left = map.leavingOut(builder.landmarkDecks(frame: frame))
        func onDeck(_ points: [Map3DBaseMap.Point]) -> Bool {
            points.allSatisfy { abs($0.x) < 14 && abs($0.z) < 82 }
        }
        let roads = map.roads.filter { $0.bridgeLevel > 0 && onDeck($0.points) }
        let bridges = map.bridges.filter { onDeck($0.points) }
        XCTAssertFalse(roads.isEmpty)
        XCTAssertFalse(bridges.isEmpty)
        XCTAssertFalse(left.roads.contains { $0.bridgeLevel > 0 && onDeck($0.points) })
        XCTAssertFalse(left.bridges.contains { onDeck($0.points) })
        XCTAssertEqual(map.roads.count - left.roads.count, roads.count, "keep the approaches")
        XCTAssertEqual(map.bridges.count - left.bridges.count, bridges.count, "keep other bridges")
    }
}
