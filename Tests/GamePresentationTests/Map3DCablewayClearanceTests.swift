import GameCore
@testable import GamePresentation
import XCTest

/// Decision 575 續 (CABLEWAY-FOOT-CLEARANCE): a hall stands on the highest
/// ground under it with a plinth below, a real cable car's where its
/// station is; a span's towers are as tall as the ground and the roofs
/// under its cabins need.
final class Map3DCablewayClearanceTests: XCTestCase {
    /// The least a cabin's floor is over `ground` and `roofs` along
    /// `span`, every 2 m, clear of the halls' approaches.
    func clearances(_ span: Map3DCableways.Span, ground: (Float, Float) -> Float, roofs: Map3DCableRoofs = .init())
        -> (ground: Float, roof: Float) {
        let a = span.supports[0], b = span.supports[span.supports.count - 1]
        let length = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
        var least: (ground: Float, roof: Float) = (.infinity, .infinity)
        var at = Map3DCableways.approachReach
        while at <= length - Map3DCableways.approachReach {
            let rope = Map3DCableways.ropePoint(span, share: at / length)
            for left in Map3DCableways.sampleLefts {
                let p = rope + span.left * left, floor = rope.y - Map3DCableCar.cabinDrop
                least.ground = min(least.ground, floor - ground(p.x, p.z))
                if let top = roofs.top(x: p.x, z: p.z) { least.roof = min(least.roof, floor - top) }
            }
            at += 2
        }
        return least
    }

    func testAHallStandsOnTheHighestGroundUnderItAndNoMoreThanThePlinthLimitOverTheLowest() {
        let plan = Map3DCableCar.plinthPlan(.terminal)
        let gentle = Map3DCableways.hallFloor(at: .zero, along: Map3DPoint(1, 0, 0), kind: .terminal) { x, _ in 100 + 0.2 * x }
        XCTAssertEqual(gentle.floor, 100 + 0.2 * plan.along.upperBound, accuracy: 0.01)
        XCTAssertEqual(gentle.low, 100 + 0.2 * plan.along.lowerBound, accuracy: 0.01)
        let steep = Map3DCableways.hallFloor(at: .zero, along: Map3DPoint(1, 0, 0), kind: .terminal) { x, _ in 100 + x }
        XCTAssertEqual(steep.floor - steep.low, Map3DCableways.plinthLimit, accuracy: 0.01)
        // Turned, the slope runs across it.
        let across = Map3DCableways.hallFloor(at: .zero, along: Map3DPoint(0, 0, 1), kind: .terminal) { x, _ in 0.2 * x }
        XCTAssertEqual(across.floor, 0.2 * plan.left.upperBound, accuracy: 0.01)
    }

    func testThePlinthReachesFromTheFloorToUnderTheLowestGround() throws {
        let pack = Map3DModelPack.standard
        let index = try XCTUnwrap(pack.index(of: Map3DCableCar.plinthName))
        let model = pack.models[index]
        XCTAssertEqual(model.minimum.z, -1, accuracy: 0.001)
        XCTAssertEqual(model.maximum.z, 0, accuracy: 0.001)
        XCTAssertEqual(model.maximum.x - model.minimum.x, 1, accuracy: 0.001)
        let hall = Map3DCableways.Hall(foot: Map3DPoint(10, 50, 20), along: Map3DPoint(0, 0, 1), kind: .terminal, low: 46)
        let plinth = Map3DCableways.plinth(index, under: hall, low: 46)
        let plan = Map3DCableCar.plinthPlan(.terminal)
        XCTAssertEqual(plinth.transform[9], 4 + Map3DCableways.plinthFooting, accuracy: 0.001, "its depth")
        XCTAssertEqual(plinth.transform[2], plan.along.upperBound - plan.along.lowerBound, accuracy: 0.001, "its length along the hall")
        XCTAssertEqual(plinth.transform[13], 50, accuracy: 0.001, "its top at the floor")
    }

    func testEveryTowerHeightHasItsModelsAndTheTallerAreThicker() throws {
        let pack = Map3DModelPack.standard
        let models = try XCTUnwrap(Map3DCableways.Models(pack))
        XCTAssertEqual(models.towers.count, Map3DCableCar.towerHeights.count - 1)
        var girth: Float = 0
        for height in Map3DCableCar.towerHeights {
            let pair = models.tower(height: height)
            XCTAssertEqual(pack.models[pair.near].name, Map3DCableCar.towerName(height: height))
            XCTAssertEqual(pack.models[pair.far].name, Map3DCableCar.towerName(height: height) + "-far")
            XCTAssertEqual(pack.models[pair.near].maximum.z, Map3DCableCar.ropeHeight(ofTower: height), accuracy: 0.05)
            XCTAssertEqual(pack.models[pair.far].maximum.z, Map3DCableCar.ropeHeight(ofTower: height), accuracy: 0.1)
            XCTAssertGreaterThanOrEqual(pack.models[pair.near].maximum.x, girth)
            girth = pack.models[pair.near].maximum.x
            XCTAssertLessThan(pack.models[pair.near].triangleCount, 4_000)
        }
        XCTAssertEqual(Map3DCableCar.towerHeights, Map3DCableCar.towerHeights.sorted())
    }

    func testOnLevelGroundEveryTowerIsTheShortest() {
        let span = Map3DCableways.span(from: Map3DPoint(0, 5, 0), to: Map3DPoint(600, 5, 0), ground: { _, _ in 5 }, roofs: .init())
        XCTAssertTrue(span.towerHeights.allSatisfy { $0 == Map3DCableCar.towerHeight })
        XCTAssertGreaterThanOrEqual(clearances(span) { _, _ in 5 }.ground, Map3DCableways.groundClearance)
        // A short span stands its towers evenly, none by the halls: one
        // in the middle lifts the cabins clear of the ground between; a
        // shorter span yet has no room for one.
        let short = Map3DCableways.span(from: .zero, to: Map3DPoint(70, 0, 0), ground: { _, _ in 0 }, roofs: .init())
        XCTAssertEqual(short.towers.count, 1)
        XCTAssertEqual(short.shares, [0, 0.5, 1])
        let shortest = Map3DCableways.span(from: .zero, to: Map3DPoint(50, 0, 0), ground: { _, _ in 0 }, roofs: .init())
        XCTAssertEqual(shortest.shares, [0, 1])
    }

    func testTheTowersGrowOverARidgeUnderTheRopes() {
        // A ridge 22 m high across the middle of a 600 m span.
        let ground: (Float, Float) -> Float = { x, _ in max(0, 22 - abs(x - 300) * 0.5) }
        let span = Map3DCableways.span(from: .zero, to: Map3DPoint(600, 0, 0), ground: ground, roofs: .init())
        XCTAssertGreaterThan(span.towerHeights.max() ?? 0, Map3DCableCar.towerHeight)
        XCTAssertGreaterThanOrEqual(clearances(span, ground: ground).ground, Map3DCableways.groundClearance)
        // The cabins climbing out of a hall under a slope clear it too.
        let slope: (Float, Float) -> Float = { x, _ in max(0, x - 12) * 0.4 }
        let climbing = Map3DCableways.span(from: .zero, to: Map3DPoint(400, 160, 0), ground: slope, roofs: .init())
        XCTAssertGreaterThanOrEqual(clearances(climbing, ground: slope).ground, Map3DCableways.groundClearance)
    }

    func testTheTowersGrowOverARoofUnderACabin() {
        // A six-storey block under one rope only.
        let block = Map3DCableRoofs.Roof(ring: [(290, 1), (310, 1), (310, 9), (290, 9)], top: 19.2)
        let roofs = Map3DCableRoofs([block])
        XCTAssertEqual(roofs.top(x: 300, z: 5), 19.2)
        XCTAssertNil(roofs.top(x: 300, z: -5))
        let span = Map3DCableways.span(from: .zero, to: Map3DPoint(600, 0, 0), ground: { _, _ in 0 }, roofs: roofs)
        XCTAssertGreaterThan(span.towerHeights.max() ?? 0, Map3DCableCar.towerHeight)
        XCTAssertGreaterThanOrEqual(clearances(span, ground: { _, _ in 0 }, roofs: roofs).roof, Map3DCableways.roofClearance)
        // Beside the ropes it asks nothing.
        let beside = Map3DCableRoofs([.init(ring: [(290, 8), (310, 8), (310, 30), (290, 30)], top: 19.2)])
        let low = Map3DCableways.span(from: .zero, to: Map3DPoint(600, 0, 0), ground: { _, _ in 0 }, roofs: beside)
        XCTAssertTrue(low.towerHeights.allSatisfy { $0 == Map3DCableCar.towerHeight })
    }

    func testATowerNoTowerClearsStandsTheTallestAndMoreOfThemNoCloserThanAllowed() {
        // A 70 m block: no tower is that tall.
        let roofs = Map3DCableRoofs([.init(ring: [(290, -9), (310, -9), (310, 9), (290, 9)], top: 70)])
        let span = Map3DCableways.span(from: .zero, to: Map3DPoint(600, 0, 0), ground: { _, _ in 0 }, roofs: roofs)
        XCTAssertEqual(span.towerHeights.max(), Map3DCableCar.towerHeights.last)
        let flat = Map3DCableways.span(from: .zero, to: Map3DPoint(600, 0, 0), ground: { _, _ in 0 }, roofs: .init())
        XCTAssertGreaterThanOrEqual(span.towers.count, flat.towers.count)
        for (a, b) in zip(span.towers, span.towers.dropFirst()) {
            XCTAssertGreaterThanOrEqual((b - a).length, Map3DCableways.closestTowers - 0.01)
        }
    }

    /// The Maokong Gondola laid as it is: its halls where OpenStreetMap's
    /// stations are, and the real buildings there not drawn.
    func testARealCableCarsHallsStandAtItsStationsAndClearTheBuildingsThere() throws {
        let world = Map3DCablewaysTests.world, scene = Map3DCablewaysTests.scene
        let line = try XCTUnwrap(Map3DCablewaysTests.laid.lines.first)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        XCTAssertEqual(RealCableway.maokong.stations.count, RealCableway.maokong.stops.count)
        for (hall, station) in zip(line.halls, RealCableway.maokong.stations) {
            let place = frame.worldPosition(latitude: station.latitude, longitude: station.longitude), at = scene.worldPosition(of: hall.foot)
            XCTAssertLessThan(((place.0 - at.x) * (place.0 - at.x) + (place.1 - at.y) * (place.1 - at.y)).squareRoot() / metre, 0.5)
        }
        // Its stops stay on the cells they were laid on.
        XCTAssertEqual(RealCableway.maokong.stops(in: world), world.cableways.first?.stops)
        let squares = Map3DCableways.hallSquares(world, region: scene.region, originX: scene.originX, originY: scene.originY)
        XCTAssertEqual(squares.count, line.halls.count)
        let builder = Map3DScene.Builder(originX: scene.originX, originY: scene.originY, region: scene.region, world: world)
        for hall in line.halls {
            let house = [(-4, -4), (4, -4), (4, 4), (-4, 4)].map { Map3DPoint(hall.foot.x + Float($0.0), 0, hall.foot.z + Float($0.1)) }
            XCTAssertTrue(builder.onPlacedGround(house))
            let away = house.map { $0 + Map3DPoint(60, 0, 60) }
            XCTAssertFalse(builder.onPlacedGround(away))
        }
        // None taken far from them.
        XCTAssertTrue(Map3DCableways.hallSquares(world, region: WorldRegion(minX: -9e9, minY: -9e9, maxX: -8e9, maxY: -8e9),
                                                 originX: scene.originX, originY: scene.originY).isEmpty)
    }

    /// The player's own stand at their cells' middles, as before.
    func testAPlayersCableCarsHallsStandAtTheirCellsMiddles() throws {
        var world = DemoWorld.make(in: .english)
        let rows = Land.rows(in: world.bounds), columns = Land.columns(in: world.bounds)
        let stops = [CablewayStop(cell: CellPosition(row: rows / 2, column: columns / 2), boards: true),
                     CablewayStop(cell: CellPosition(row: rows / 2 + 3, column: columns / 2 + 6), boards: true)]
        _ = try world.createCableway(stops: stops)
        let scene = Map3DScene(world: world)
        let line = try XCTUnwrap(Map3DCableways(world: world, scene: scene).lines.first)
        for (hall, stop) in zip(line.halls, stops) {
            let at = scene.worldPosition(of: hall.foot)
            XCTAssertEqual(at.x, Double(stop.cell.middle.x), accuracy: 1)
            XCTAssertEqual(at.y, Double(stop.cell.middle.y), accuracy: 1)
        }
    }
}
