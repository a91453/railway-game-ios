@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2388: no row of made-up shops (decision 322's) stands beside a
/// station's building any more, and what other layers still ask of its file.
final class Map3DShopStreetTests: XCTestCase {
    private static let station = StationID(rawValue: 7)

    /// A builder with one platform 120 m long along x, on the right (+z)
    /// of its track at z 0, and a through track at z −5 (as
    /// `Map3DStationsTests` lays it), and `roads` (their z) along x.
    private func builder(roads: [Float] = []) -> Map3DScene.Builder {
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                                         world: GameWorld.newGame())
        func line(_ z: Float) -> [Map3DPoint] { stride(from: Float(-60), through: 60, by: 2).map { Map3DPoint($0, Map3DScene.railLift, z) } }
        builder.state.platforms.laidPlatforms = [Map3DScene.Builder.LaidPlatform(station: Self.station, line: line(0), offset: 3.5, width: 3.2, structure: .surface)]
        builder.state.track.trackLines = [(line(0), .surface), (line(-5), .surface)]
        builder.state.baseMap.roadLines = roads.map { z in ([Map3DPoint(-300, 0, z), Map3DPoint(300, 0, z)], 5) }
        return builder
    }

    /// A station's building with the shops asked for lays what it lays
    /// without: no shop, no sign, no shopper before them.
    func testNoShopStreetBesideAStation() {
        var asked = builder(), plain = builder()
        let snapshot = GameWorld.newGame().railwaySnapshot()
        XCTAssertEqual(asked.addStations(snapshot, frame: nil), plain.addStations(snapshot, frame: nil, shops: false))
        XCTAssertEqual(asked.nearMeshes.mapValues(\.vertices), plain.nearMeshes.mapValues(\.vertices))
        XCTAssertEqual(asked.farMeshes.mapValues(\.vertices), plain.farMeshes.mapValues(\.vertices))
        XCTAssertFalse(asked.nearMeshes.values.flatMap(\.vertices).contains { $0.color == Map3DPalette.awningCream })
        XCTAssertTrue(asked.signs.isEmpty)
        XCTAssertTrue(asked.streetLife.spots.filter { $0.kind == .shops }.isEmpty)
        XCTAssertFalse(asked.nearMeshes.isEmpty, "the building itself still stands")
    }

    /// Nor in the whole scene of a made-up map or a real one: neither
    /// layer is there, whatever the station has built.
    func testNoneInAWholeScene() throws {
        for anchor in [nil, GeoAnchor(latitudeDegrees: 25.0141, longitudeDegrees: 121.4637)] {
            var world = anchor.map { GameWorld.newGame(anchor: $0) } ?? GameWorld.newGame()
            for index in world.stations.indices where !world.stations[index].isDepot { world.setStationCommerce(.mall, at: index) }
            let scene = Map3DScene(world: world)
            XCTAssertFalse(scene.layers.isEmpty)
            XCTAssertFalse(scene.layers.contains { $0.layer == "station commerce" })
            XCTAssertFalse(scene.chunks.flatMap(\.mesh.vertices).contains { $0.color == Map3DPalette.awningCream }, "no striped awning")
        }
    }

    /// Ground clear of the track, the platforms, the roads.
    func testWhichGroundIsClear() {
        let forward = Map3DPoint(0, 0, 1)
        func ground(_ z: Float) -> [Map3DPoint] { [Map3DPoint(-5, 0, z), Map3DPoint(5, 0, z), Map3DPoint(5, 0, z + 10), Map3DPoint(-5, 0, z + 10)] }
        let b = builder(roads: [60])
        XCTAssertTrue(b.isClear(ground(20), facing: forward))
        XCTAssertFalse(b.isClear(ground(0), facing: forward), "the track")
        XCTAssertFalse(b.isClear(ground(5), facing: forward), "the platform")
        XCTAssertFalse(b.isClear(ground(46), facing: forward), "the road's pavement")
        XCTAssertTrue(b.isClear(ground(43), facing: forward))
    }
}
