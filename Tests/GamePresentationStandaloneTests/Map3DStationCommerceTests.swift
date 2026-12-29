import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2388: a station's commerce shows on the real buildings round it
/// (``Map3DScene/Builder/planStationQuarters(_:)``), and no made-up
/// commercial scene (decision 331's) stands before it.
final class Map3DStationCommerceTests: XCTestCase {
    typealias Builder = Map3DScene.Builder
    private static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    /// Only the city and high-speed rail stations are big.
    func testOnlyTheCityStationsAreBig() {
        let big = Map3DStationKit.stations.filter(Builder.isBig)
        XCTAssertTrue(big.contains { $0.profile == .taipei })
        XCTAssertTrue(big.contains { $0.profile == .hsrTaichung })
        XCTAssertLessThan(big.count, Map3DStationKit.stations.count)
    }

    /// Farther and stronger with each level, whole by the station, nothing
    /// at its reach, all of it within what a change builds again.
    func testTheLiftOfEachLevel() {
        XCTAssertEqual(StationCommerceLevel.allCases.map(Builder.quarterReach), [150, 200, 250])
        for level in StationCommerceLevel.allCases {
            let reach = Builder.quarterReach(level)
            XCTAssertLessThanOrEqual(reach, Map3DSceneRebuild.reach)
            XCTAssertEqual(Builder.quarterLift(level, distance: 0), Builder.quarterStrength(level))
            XCTAssertEqual(Builder.quarterLift(level, distance: reach * 0.6), Builder.quarterStrength(level), accuracy: 0.001)
            XCTAssertEqual(Builder.quarterLift(level, distance: reach), 0)
            XCTAssertEqual(Builder.quarterLift(level, distance: reach + 100), 0)
            if let next = level.next {
                for metres: Float in [0, 80, 140] { XCTAssertGreaterThan(Builder.quarterLift(next, distance: metres), Builder.quarterLift(level, distance: metres)) }
            }
        }
        // Shops as they were without commerce, none shuttered at its most.
        typealias State = Map3DRealFacade.ShopState
        XCTAssertEqual([0.49, 0.77, 0.79].map { State.pick($0) }, [.bright, .dim, .shuttered])
        XCTAssertEqual([0.49, 0.77, 0.79, 0.99].map { State.pick($0, lift: 1) }, [.bright, .bright, .bright, .dim])
    }

    /// A line of three stations, the middle one at Chiayi, and its index.
    private func chiayi() throws -> (world: GameWorld, index: Int) {
        let start = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 23.4791, longitudeDegrees: 120.4411)))
        let spot = try XCTUnwrap(RealWorldFrame(world: start)).worldPosition(latitude: 23.4791, longitude: 120.4411)
        let at = PlanPoint(x: Int64(spot.x), y: Int64(spot.y)), across = 2_000 * WorldCoordinate.unitsPerMetre
        let world = try LineBuilder.line(through: [PlanPoint(x: at.x - across, y: at.y), at, PlanPoint(x: at.x + across, y: at.y)], in: start)
        return (world, try XCTUnwrap(world.stations.firstIndex { $0.point == at }))
    }

    /// The scene round the middle station, 900 m across, with its commerce at `level`.
    private func scene(level: StationCommerceLevel?, tiles: BaseMapTiles, prints: FootprintTiles) throws -> (scene: Map3DScene, centres: [Map3DPoint]) {
        let (start, index) = try chiayi()
        var world = start
        world.setStationCommerce(level, at: index)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 450 * metre
        let x = Double(world.stations[index].point.x), y = Double(world.stations[index].point.y)
        let region = WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach)
        let scene = Map3DScene(world: world, snapshot: nil, skyline: nil, frame: (region, x, y), baseMap: tiles, cityTiles: [], footprints: prints,
                               heights: nil, lineBands: nil, railways: nil, temples: nil)
        var builder = Builder(originX: x, originY: y, region: region, world: world)
        builder.planStationQuarters(world.railwaySnapshot())
        return (scene, builder.state.quarters.places.map(\.centre))
    }

    /// The point of it all: each level hangs more signs on the real
    /// buildings and lights more of their shop windows, only within its
    /// reach, and takes nothing away elsewhere.
    func testEachLevelBringsTheRealBuildingsToLife() throws {
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.resources.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let prints = try FootprintTiles(data: Data(contentsOf: Self.resources.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let levels: [StationCommerceLevel?] = [nil, .convenienceStore, .arcade, .mall]
        let built = try levels.map { try scene(level: $0, tiles: tiles, prints: prints) }
        XCTAssertTrue(built[0].centres.isEmpty)
        let signs = built.map { $0.scene.chunks.flatMap(\.signs) }
        // The street fronts' light: warm panels along their shop windows.
        func light(_ scene: Map3DScene) -> Float {
            scene.chunks.reduce(0) { sum, chunk in
                let lit = chunk.facade.vertices
                return stride(from: 0, to: chunk.facade.indices.count, by: 3).reduce(sum) { sum, start in
                    let corners = (0..<3).map { lit[Int(chunk.facade.indices[start + $0])] }
                    guard corners.allSatisfy(\.glows) else { return sum }
                    return sum + (corners[1].position - corners[0].position).cross(corners[2].position - corners[0].position).length / 2
                }
            }
        }
        let lights = built.map { light($0.scene) }
        print("Map3DStationCommerceTests: signs \(signs.map(\.count)), lit window area \(lights) m²")
        for step in 1..<levels.count {
            XCTAssertGreaterThan(signs[step].count, signs[step - 1].count, "\(String(describing: levels[step]))")
            XCTAssertGreaterThan(lights[step], lights[step - 1], "\(String(describing: levels[step]))")
            let reach = Builder.quarterReach(try XCTUnwrap(levels[step])), centre = try XCTUnwrap(built[step].centres.first)
            // A sign on a building whose middle is within reach: its own
            // half length more, at most.
            func far(_ signs: [Map3DSign]) -> [[Float]] {
                signs.filter { Map3DPoint($0.centre.x - centre.x, 0, $0.centre.z - centre.z).length > reach + 60 }.map(\.floats).sorted { $0.lexicographicallyPrecedes($1) }
            }
            XCTAssertEqual(far(signs[step]), far(signs[0]), "nothing beyond its reach")
            XCTAssertEqual(built[step].scene.triangleCount > 0, true)
        }
        // By a mall, a real street's worth of signs, in Taiwan's words.
        XCTAssertGreaterThan(signs[3].count, signs[0].count + 50)
        XCTAssertEqual(built[3].scene.signSheet, .taiwan)
        // The same every time.
        XCTAssertEqual(try scene(level: .mall, tiles: tiles, prints: prints).scene.chunks.flatMap(\.signs), signs[3])
    }

    /// A store built, or made an arcade, builds the chunks round its
    /// station again and no more; nothing else about the key moves.
    func testAChangeOfLevelBuildsItsChunksAgain() throws {
        let (old, index) = try chiayi()
        var store = old, arcade = old
        store.setStationCommerce(.convenienceStore, at: index)
        arcade.setStationCommerce(.arcade, at: index)
        let keys = [old, store, arcade].map { Map3DSceneKey(world: $0, hasHeights: false) }
        for (before, after) in [(keys[0], keys[1]), (keys[1], keys[2])] {
            XCTAssertNotEqual(before, after)
            XCTAssertTrue(before.hasIncrementalChange(comparedTo: after))
            XCTAssertTrue(before.differsOnlyInTrack(from: after))
        }
        let point = old.stations[index].point
        let changes = Map3DSceneRebuild.changes(from: old.railwaySnapshot(), old, to: store.railwaySnapshot(), store)
        XCTAssertTrue(changes.contains { $0.x == Double(point.x) && $0.y == Double(point.y) })
    }

    /// None in Finland, whose fronts hang nothing.
    func testNoQuarterWhereNoSignsHang() throws {
        let start = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.4980, longitudeDegrees: 25.7080)))
        let middle = PlanPoint(x: start.bounds.width / 2, y: start.bounds.height / 2)
        let across = 2_000 * WorldCoordinate.unitsPerMetre
        var world = try LineBuilder.line(through: [PlanPoint(x: middle.x - across, y: middle.y), middle, PlanPoint(x: middle.x + across, y: middle.y)], in: start)
        XCTAssertFalse(world.stations.isEmpty)
        for index in world.stations.indices where !world.stations[index].isDepot { world.setStationCommerce(.mall, at: index) }
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(minX: -1, minY: -1, maxX: 1, maxY: 1), world: world)
        builder.planStationQuarters(world.railwaySnapshot())
        XCTAssertTrue(builder.state.quarters.places.isEmpty)
        XCTAssertEqual(builder.quarterLift(at: .zero), 0)
    }
}
