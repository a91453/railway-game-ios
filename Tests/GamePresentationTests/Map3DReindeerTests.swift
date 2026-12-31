import GameCore
@testable import GamePresentation
import XCTest

/// Decision 840: the studio's reindeer decode, near and far, stand on the
/// ground, and only the sleigh's lamps glow.
final class Map3DReindeerTests: XCTestCase {
    func testEveryUnitDecodesNearAndFarWithinItsBudget() throws {
        let budget: [Map3DReindeer.Unit: (near: Int, far: Int)] = [
            .sleigh: (8_000, 2_000), .standing: (1_000, 250), .grazing: (1_000, 250), .sledRide: (2_500, 600),
        ]
        for unit in Map3DReindeer.Unit.allCases {
            let near = try XCTUnwrap(Map3DReindeer.model(unit), "\(unit)")
            let far = try XCTUnwrap(Map3DReindeer.model(unit, far: true), "\(unit) far")
            let limit = try XCTUnwrap(budget[unit])
            XCTAssertLessThanOrEqual(near.triangleCount, limit.near, "\(unit)")
            XCTAssertLessThanOrEqual(far.triangleCount, limit.far, "\(unit)")
            XCTAssertLessThan(far.triangleCount, near.triangleCount, "\(unit)")
        }
    }

    func testTheGroundReindeerStandOnTheGroundFacingPlusX() throws {
        for unit in [Map3DReindeer.Unit.standing, .grazing, .sledRide] {
            let model = try XCTUnwrap(Map3DReindeer.model(unit))
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.05, "\(unit)")
            XCTAssertGreaterThan(model.maximum.x - model.minimum.x, model.maximum.y - model.minimum.y, "\(unit)")
            XCTAssertFalse(model.vertices.contains { $0.layer == Map3DVertex.glowing }, "\(unit)")
        }
    }

    func testTheSleighIsTheSantaFlightModel() throws {
        let model = try XCTUnwrap(Map3DReindeer.model(.sleigh))
        XCTAssertEqual(model.name, SantaFlight.Model.name)
        XCTAssertEqual(model.maximum.x - model.minimum.x, SantaFlight.Model.length, accuracy: 0.05)
        XCTAssertEqual(model.maximum.z - model.minimum.z, SantaFlight.Model.height, accuracy: 0.05)
        XCTAssertTrue(model.vertices.contains { $0.layer == Map3DVertex.glowing && $0.color == Map3DPalette.lantern })
    }

    /// A scene builder 1.5 km round `plaza` on `world`, its winter
    /// decorations and herd laid.
    private func laid(_ world: GameWorld, round plaza: String) throws -> Map3DScene.Builder {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let spot = try XCTUnwrap(Map3DWinterLights.plazas.first { $0.name == plaza })
        let place = frame.worldPosition(latitude: spot.latitude, longitude: spot.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 1_500 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x, originY: place.y, region: region, world: world, heights: nil)
        builder.addWinterDecor(frame: frame)
        builder.addReindeerHerd(frame: frame)
        return builder
    }

    /// On Rovaniemi's map the herd stands by the Santa Claus village's
    /// plaza, clear of its tree, no landmark or station building under
    /// it; by Banqiao's plaza there is none.
    func testTheHerdStandsByTheSantaClausVillage() throws {
        let builder = try laid(GameWorld.newOverseasGame(try RovaniemiRailwaysTests.ground()), round: "santa-claus-village")
        let herd = builder.state.reindeer.reindeerHerd
        XCTAssertEqual(herd.map(\.unit), Map3DReindeerHerd.members.map(\.unit))
        let tree = try XCTUnwrap(builder.state.winter.winterDecor.first { $0.decor == .treeLarge })
        for reindeer in herd {
            let flat = Map3DPoint(reindeer.point.x, 0, reindeer.point.z)
            XCTAssertLessThanOrEqual(flat.length, Map3DReindeerHerd.farthest + Map3DReindeerHerd.foot)
            XCTAssertGreaterThan((flat - Map3DPoint(tree.point.x, 0, tree.point.z)).length, 8)
            XCTAssertFalse(builder.underLandmark(reindeer.point))
            XCTAssertTrue(builder.isClearOfBuildings(reindeer.point, radius: 2))
        }
        let banqiao = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0141, longitudeDegrees: 121.4637))
        XCTAssertTrue(try laid(GameWorld.newGame(anchor: banqiao), round: "banqiao").state.reindeer.reindeerHerd.isEmpty)
    }

    /// Near the camera the near models, past ``Map3DReindeerHerd/nearReach``
    /// the far ones, past ``Map3DReindeerHerd/farReach`` none; all year.
    func testTheHerdIsDrawnByReach() throws {
        let pack = Map3DModelPack.standard
        let herd = Map3DReindeerHerd(placements: Map3DReindeerHerd.members.map {
            .init(unit: $0.unit, point: Map3DPoint($0.x, 0, $0.z), forward: Map3DPoint(1, 0, 0))
        })
        func drawn(from eye: Map3DPoint) -> [String] {
            var frame = Map3DTrains.Frame()
            herd.add(to: &frame, pack: pack, eye: eye)
            return frame.instances.map { pack.models[$0.model].name }
        }
        XCTAssertEqual(drawn(from: Map3DPoint(0, 40, 60)), Map3DReindeerHerd.members.map(\.unit.rawValue))
        XCTAssertEqual(drawn(from: Map3DPoint(0, 400, 1_000)), Map3DReindeerHerd.members.map { $0.unit.rawValue + "-far" })
        XCTAssertEqual(drawn(from: Map3DPoint(0, 400, 4_000)), [])
    }

    // MARK: - Decision 1954: walking

    /// On Rovaniemi's map, its roads and surveyed buildings laid, the sled
    /// goes round a closed loop at 2.5 m/s, on the ground all the way,
    /// over no road, track, building or landmark and clear of the herd and
    /// the plaza's tree; the grazing ones wander a step from where they
    /// stood; the standing ones stand.
    func testTheSledTrotsRoundAClearLoopByThePlaza() throws {
        let ground = try RovaniemiRailwaysTests.ground()
        let world = GameWorld.newOverseasGame(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let plaza = try XCTUnwrap(Map3DWinterLights.plazas.first { $0.name == "santa-claus-village" })
        let place = frame.worldPosition(latitude: plaza.latitude, longitude: plaza.longitude)
        let baseMap = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped),
                                       cities: [XCTUnwrap(ground.baseMap, "the pack's base map")])
        let scene = Map3DScene(world: world, focus: place, baseMap: baseMap, footprints: try RovaniemiBuildingsTests.tiles())
        let herd = scene.reindeerHerd.placements
        XCTAssertEqual(herd.map(\.unit), Map3DReindeerHerd.members.map(\.unit))
        let sled = try XCTUnwrap(herd.first { $0.unit == .sledRide })
        let loop = try XCTUnwrap(sled.loop, "a loop by the plaza has room")
        XCTAssertEqual(loop.metresPerSecond, 2.5)
        XCTAssertGreaterThan(loop.length, 25)
        XCTAssertLessThan(loop.length, 60)
        let buildings = try RovaniemiBuildingsTests.buildings(latitude: plaza.latitude, longitude: plaza.longitude, reach: 200)
        XCTAssertFalse(buildings.isEmpty)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let rings = buildings.compactMap(\.rings.first).map { ring in
            ring.map { Map3DPoint(Float(($0.x - scene.originX) / metre), 0, Float(($0.y - scene.originY) / metre)) }
        }
        let trees = scene.winterLights.placements.filter { $0.decor == .treeLarge }.map(\.point)
        XCTAssertFalse(trees.isEmpty)
        var last = loop.place(at: 0)
        for step in 1...600 {
            let now = sled.place(at: Double(step) / 10)
            XCTAssertEqual((Map3DPoint(now.point.x, 0, now.point.z) - Map3DPoint(last.point.x, 0, last.point.z)).length, 0.25, accuracy: 0.02)
            XCTAssertGreaterThan(now.forward.dot(last.forward), 0.99, "it turns evenly")
            XCTAssertEqual(now.point.y, scene.drawnGround.height(x: now.point.x, z: now.point.z, world: world), accuracy: 0.15)
            XCTAssertFalse(rings.contains { Map3DOceanParkRides.contains($0.map { (x: Double($0.x), y: Double($0.z)) }, x: Double(now.point.x), y: Double(now.point.z)) },
                           "in a building at \(now.point)")
            for tree in trees { XCTAssertGreaterThan((now.point - tree).length, 8) }
            for other in herd where other.unit != .sledRide {
                XCTAssertGreaterThan((now.point - other.place(at: Double(step) / 10).point).length, 2.2)
            }
            last = now
        }
        for placement in herd where placement.unit != .sledRide {
            guard placement.unit == .grazing else {
                XCTAssertNil(placement.loop)
                continue
            }
            let loop = try XCTUnwrap(placement.loop)
            XCTAssertLessThan(loop.metresPerSecond, 0.2)
            for second in stride(from: 0.0, through: 60, by: 1) {
                XCTAssertLessThan((placement.place(at: second).point - placement.point).length, 1.7)
            }
        }
    }

    /// The loop's places are clear by the builder's own reading too, and a
    /// place under a road or in a building is not.
    func testTheSledsRoomKeepsOffRoadsAndBuildings() throws {
        var builder = try laid(GameWorld.newOverseasGame(try RovaniemiRailwaysTests.ground()), round: "santa-claus-village")
        let sled = try XCTUnwrap(builder.state.reindeer.reindeerHerd.first { $0.unit == .sledRide })
        let point = try XCTUnwrap(sled.loop).points[0]
        XCTAssertTrue(builder.hasSledRoom(at: point, facing: Map3DPoint(1, 0, 0)))
        var walled = builder
        walled.state.roadBed.buildingGuard.add(ring: [(-3, -3), (3, -3), (3, 3), (-3, 3)].map { .init(x: Double(point.x) + $0.0, z: Double(point.z) + $0.1) })
        XCTAssertFalse(walled.hasSledRoom(at: point, facing: Map3DPoint(1, 0, 0)))
        builder.state.track.trackLines.append((points: [point + Map3DPoint(-20, 0, 3), point + Map3DPoint(0, 0, 3), point + Map3DPoint(20, 0, 3)], kind: .surface))
        XCTAssertFalse(builder.hasSledRoom(at: point, facing: Map3DPoint(1, 0, 0)))
    }

    /// With Reduce Motion (no clock given) all are drawn where they stood
    /// before; with one, the sled moves.
    func testStillTheHerdStandsWhereItStood() throws {
        let pack = Map3DModelPack.standard
        let builder = try laid(GameWorld.newOverseasGame(try RovaniemiRailwaysTests.ground()), round: "santa-claus-village")
        let herd = Map3DReindeerHerd(placements: builder.state.reindeer.reindeerHerd)
        let eye = try XCTUnwrap(herd.placements.first).point + Map3DPoint(0, 30, 40)
        func places(_ second: Double?) -> [[Float]] {
            var frame = Map3DTrains.Frame()
            herd.add(to: &frame, pack: pack, eye: eye, second: second)
            return frame.instances.map { [$0.transform[12], $0.transform[13], $0.transform[14]] }
        }
        XCTAssertEqual(places(nil), herd.placements.map { [$0.point.x, $0.point.y, $0.point.z] })
        XCTAssertNotEqual(places(100), places(nil))
        XCTAssertNotEqual(places(100), places(101))
        XCTAssertEqual(places(100), places(100))
    }

    /// Decision 840's later amendment: every reindeer's antlers dark
    /// brown, as in the photographs; Santa's team brown, the farms' grey.
    func testTheColours() throws {
        func colours(_ unit: Map3DReindeer.Unit) throws -> Set<UInt32> { Set(try XCTUnwrap(Map3DReindeer.model(unit)).vertices.map(\.color)) }
        for unit in Map3DReindeer.Unit.allCases {
            let used = try colours(unit)
            XCTAssertTrue(used.contains(Map3DReindeer.antler), "\(unit)")
            XCTAssertFalse(used.contains(Map3DPalette.concrete), "\(unit): no pale antlers")
        }
        XCTAssertTrue(try colours(.sleigh).contains(Map3DPalette.trunk))
        XCTAssertFalse(try colours(.sleigh).contains(Map3DPalette.arcade))
        XCTAssertTrue(try colours(.standing).contains(Map3DPalette.arcade))
    }
}
