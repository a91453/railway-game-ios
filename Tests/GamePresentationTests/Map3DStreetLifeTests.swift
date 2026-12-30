import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// ARCHITECTURE decision 259: the people, scooters and cars of the 3D map's
/// streets, worked out every frame from the clock, as many as the game's
/// passengers and towns say.
final class Map3DStreetLifeTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Built once for the class, released on tearDown (decision 2467)

    /// Read-only shared fixtures across the class; value types, never mutated
    /// by any test, and cleared in ``tearDown()`` to keep memory bounded.
    nonisolated(unsafe) private static var cachedTiles: BaseMapTiles?
    nonisolated(unsafe) private static var cachedTwoTowns: (world: GameWorld, scene: Map3DScene)?

    override class func tearDown() {
        cachedTwoTowns = nil
        cachedTiles = nil
        super.tearDown()
    }

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let cachedTiles { return cachedTiles }
        let loaded = try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        cachedTiles = loaded
        return loaded
    }

    private static func twoTowns() throws -> (world: GameWorld, scene: Map3DScene) {
        if let cachedTwoTowns { return cachedTwoTowns }
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let world = try newGameLine(through: [towns[0], towns[1]])
        let built = (world: world, scene: Map3DScene(world: world))
        cachedTwoTowns = built
        return built
    }

    private var pack: Map3DModelPack { .standard }

    private func model(_ kind: Map3DStreetModel) throws -> Map3DModelPack.Model {
        pack.models[try XCTUnwrap(pack.index(of: kind.modelName))]
    }

    func testTheModelsAreSmallAndTheirRealSizes() throws {
        for (kind, height, length, triangles) in [
            (Map3DStreetModel.standing, Float(1.67), Float(0.3), 60...90), (.walking, 1.67, 0.45, 60...90),
            (.scooter, 1.68, 1.9, 120...200), (.scooterPair, 1.68, 1.9, 150...260),
            // Decision 838 / 1084: Taiwan's saloon and van from their palette-indexed Swift meshes.
            (.car, 1.44, 4.63, 900...1100), (.van, 1.95, 4.7, 900...1100),
        ] {
            let shape = try model(kind)
            XCTAssertEqual(shape.minimum.z, 0, accuracy: 0.01, "\(kind) stands on the ground")
            XCTAssertEqual(shape.maximum.z, height, accuracy: 0.05, "\(kind)")
            XCTAssertEqual(shape.length, length, accuracy: 0.12, "\(kind)")
            XCTAssertTrue(triangles.contains(shape.triangleCount), "\(kind): \(shape.triangleCount) triangles")
            // Its top or paint takes the instance's colour (alpha 0).
            XCTAssertTrue(shape.vertices.contains { $0.color >> 24 == 0 }, "\(kind)")
        }
        // A walker's stride is wider than a standing figure's.
        XCTAssertGreaterThan(try model(.walking).length, try model(.standing).length + 0.1)
        // Vehicles' lamps glow at night (decision 229 續), a figure nothing.
        for kind in [Map3DStreetModel.scooter, .car, .van] {
            XCTAssertTrue(try model(kind).vertices.contains { $0.layer == Map3DVertex.glowing }, "\(kind)")
        }
        XCTAssertFalse(try model(.standing).vertices.contains { $0.layer == Map3DVertex.glowing })
    }

    /// Decision 787: the close-up commuter, standing and mid-stride, 1.67
    /// to 1.68 m tall with its backpack, its shirt the instance's colour.
    func testTheCommuterIsItsRealSizeAndWearsTheInstancesShirt() throws {
        for (kind, height, length) in [(Map3DStreetModel.commuterStanding, Float(1.68), Float(0.48)), (.commuterWalking, 1.67, 0.83)] {
            let shape = try model(kind)
            XCTAssertEqual(shape.minimum.z, 0, accuracy: 0.01, "\(kind) stands on the ground")
            XCTAssertEqual(shape.maximum.z, height, accuracy: 0.02, "\(kind)")
            XCTAssertEqual(shape.length, length, accuracy: 0.03, "\(kind)")
            XCTAssertEqual(shape.triangleCount, 288, "\(kind)")
            XCTAssertTrue(shape.vertices.contains { $0.color >> 24 == 0 }, "\(kind): the shirt")
            XCTAssertTrue(shape.vertices.contains { $0.color == Map3DStreetModel.skin }, "\(kind): the face and arms")
            XCTAssertFalse(shape.vertices.contains { $0.layer == Map3DVertex.glowing }, "\(kind)")
            // Facing +x: the backpack (dark) behind the middle.
            let dark = shape.vertices.filter { $0.color == Map3DStreetModel.tyre && $0.z > 0.9 }
            XCTAssertLessThan(dark.map(\.x).reduce(0, +) / Float(dark.count), -0.1, "\(kind): the backpack on its back")
        }
        XCTAssertGreaterThan(try model(.commuterWalking).length, try model(.commuterStanding).length + 0.1)
        XCTAssertEqual(Map3DStreetModel.standing.closeUp, .commuterStanding)
        XCTAssertEqual(Map3DStreetModel.walking.closeUp, .commuterWalking)
        XCTAssertEqual(Map3DStreetModel.car.closeUp, .car)
    }

    /// Decision 787: the commuter near the eye, at most a quarter of the
    /// people; the block figure far.
    func testTheCommuterIsDrawnCloseUpAndTheBlockFar() throws {
        let life = try Self.twoTowns().scene.streetLife
        let (id, middle) = try station(in: life)
        var busy = Map3DStreetLife.Activity()
        busy.platform[id] = Map3DStreetLife.platformCrowd(waiting: 600, platforms: 1)
        busy.front[id] = Map3DStreetLife.frontCrowd(trips: 20_000)
        // Decision 918: or one of the five more people.
        let commuter = Set(Map3DCommuterFigure.models.compactMap { Map3DStreetLife.models[$0] })
        XCTAssertEqual(commuter.count, 2)
        let others = Set(Map3DStreetLife.pedestrianModels.values)
        // Decision 1037: and the second batch's seventeen.
        XCTAssertEqual(others.count, 27)
        let commuters = commuter.union(others)
        let near = life.frame(target: middle, distance: 40, time: 0, detail: .full, activity: busy)
        XCTAssertGreaterThan(near.closeUps, 0)
        XCTAssertEqual(near.instances.filter { commuters.contains($0.model) }.count, near.closeUps)
        XCTAssertLessThanOrEqual(near.closeUps, Map3DCommuterFigure.mostCloseUp(of: Map3DStreetDetail.full.people))
        // Decision 1037: and no more triangles close up than decision
        // 918's six cost on average, whichever stand there.
        let triangles = near.instances.filter { commuters.contains($0.model) }.map { Map3DStreetLife.closeUpTriangles[$0.model] ?? 0 }
        XCTAssertLessThanOrEqual(triangles.reduce(0, +), Map3DCommuterFigure.mostCloseUpTriangles(of: Map3DStreetDetail.full.people))
        // Both the commuter and the others are among them, each person
        // the same one in the next frame.
        XCTAssertTrue(near.instances.contains { commuter.contains($0.model) })
        XCTAssertTrue(near.instances.contains { others.contains($0.model) })
        let again = life.frame(target: middle, distance: 40, time: 0, detail: .full, activity: busy)
        XCTAssertEqual(again.instances.map(\.model), near.instances.map(\.model))
        let far = life.frame(target: middle, distance: 400, time: 0, detail: .full, activity: busy)
        XCTAssertGreaterThan(far.people, 0)
        XCTAssertEqual(far.closeUps, 0, "farther than the commuter's reach")
        XCTAssertFalse(far.instances.contains { commuters.contains($0.model) })
        // On a device stepped down to few people, fewer close up.
        let few = life.frame(target: middle, distance: 40, time: 0, detail: .full, activity: busy,
                             limits: Map3DStreetLimits(people: 8, vehicles: 0, buses: 0))
        XCTAssertLessThanOrEqual(few.closeUps, 2)
        XCTAssertEqual(Map3DCommuterFigure.mostCloseUp(of: 8), 2)
        XCTAssertEqual(Map3DCommuterFigure.mostCloseUp(of: Map3DStreetDetail.full.people), 150)
    }

    func testABusierStationShowsMorePeopleButNeverTooMany() {
        XCTAssertEqual(Map3DStreetLife.platformCrowd(waiting: 0, platforms: 2), 0)
        XCTAssertEqual(Map3DStreetLife.frontCrowd(trips: 0), 2, "a few outside any station")
        var last = 0
        for waiting: Int64 in [10, 50, 150, 400] {
            let shown = Map3DStreetLife.platformCrowd(waiting: waiting, platforms: 1)
            XCTAssertGreaterThan(shown, last, "\(waiting) waiting")
            last = shown
        }
        XCTAssertLessThanOrEqual(Map3DStreetLife.platformCrowd(waiting: 1_000_000, platforms: 1), 36)
        // The waiting share the platforms.
        XCTAssertLessThan(Map3DStreetLife.platformCrowd(waiting: 300, platforms: 4), Map3DStreetLife.platformCrowd(waiting: 300, platforms: 1))
        last = 0
        for trips: Int64 in [100, 1_000, 5_000, 20_000] {
            let shown = Map3DStreetLife.frontCrowd(trips: trips)
            XCTAssertGreaterThan(shown, last, "\(trips) a day")
            last = shown
        }
        XCTAssertLessThanOrEqual(Map3DStreetLife.frontCrowd(trips: 10_000_000), 60)
        // A town's streets: livelier with more people, between 0 and 1.
        XCTAssertEqual(Map3DStreetLife.townLevel(0), 0)
        XCTAssertLessThan(Map3DStreetLife.townLevel(500), Map3DStreetLife.townLevel(5_000))
        XCTAssertLessThanOrEqual(Map3DStreetLife.townLevel(10_000_000), 1)
    }

    func testOlderDevicesDrawLess() {
        XCTAssertEqual(Map3DStreetDetail.forGPUFamily(9), .full, "A16 and on")
        XCTAssertEqual(Map3DStreetDetail.forGPUFamily(8), .full, "A15")
        XCTAssertEqual(Map3DStreetDetail.forGPUFamily(6), .reduced, "A13")
        XCTAssertEqual(Map3DStreetDetail.forGPUFamily(4), .off)
        XCTAssertEqual(Map3DStreetDetail.off.people, 0)
        XCTAssertEqual(Map3DStreetDetail.off.vehicles, 0)
        XCTAssertEqual(Map3DStreetDetail.reduced.people, 300)
        XCTAssertEqual(Map3DStreetDetail.reduced.vehicles, 90)
        XCTAssertEqual(Map3DStreetDetail.full.people, 700)
        XCTAssertEqual(Map3DStreetDetail.full.vehicles, 180)
        XCTAssertLessThan(Map3DStreetDetail.reduced.people, Map3DStreetDetail.full.people)
        XCTAssertLessThan(Map3DStreetDetail.reduced.vehicles, Map3DStreetDetail.full.vehicles)
        XCTAssertEqual(Map3DStreetDetail.full.lowered, .reduced)
        XCTAssertEqual(Map3DStreetDetail.off.lowered, .off)
        // Decision 417: stepping down is the load governor's (Map3DMotionBudgetTests).
    }

    // MARK: - Two towns and a line

    /// The middle of the first station's platform spot.
    private func station(in life: Map3DStreetLife) throws -> (StationID, Map3DPoint) {
        let spot = try XCTUnwrap(life.spots.first { $0.kind == .platform })
        return (try XCTUnwrap(spot.station), spot.path.at(spot.path.length / 2).point)
    }

    func testATownHasStreetsShopsAndStationsCrowds() throws {
        let (world, scene) = try Self.twoTowns()
        let life = scene.streetLife
        XCTAssertGreaterThan(life.lanes.count, 10, "streets between the lots")
        XCTAssertTrue(life.lanes.allSatisfy { $0.twoWay && $0.scooters && $0.path.length >= 1 })
        let kinds = Set(life.spots.map { "\($0.kind)" })
        for kind in ["platform", "stationFront", "shops", "sidewalk"] { XCTAssertTrue(kinds.contains(kind), kind) }
        // Every station with a platform has its crowd there.
        let stations = Set(world.network.platforms.map(\.station))
        XCTAssertEqual(Set(life.spots.filter { $0.kind == .platform }.compactMap(\.station)), stations)
        // Decision 263: the streets are drawn, in their kinds' navy, under
        // their traffic.
        let navy = Set([Map3DBaseMap.RoadKind.primary, .tertiary, .minor].map(Map3DPalette.road))
        let roads = scene.chunks.flatMap(\.mesh.vertices).filter { navy.contains($0.color) }
        XCTAssertGreaterThan(roads.count, 100)
        // Decision 267 (#712–#754's review): the lane's middle lies on a
        // road's triangle, just over it.
        let lane = try XCTUnwrap(life.lanes.first)
        let middle = lane.path.at(lane.path.length / 2).point
        func under(_ point: Map3DPoint) -> Float? {
            for chunk in scene.chunks {
                let v = chunk.mesh.vertices, i = chunk.mesh.indices
                for start in stride(from: 0, to: i.count, by: 3) {
                    let a = v[Int(i[start])], b = v[Int(i[start + 1])], c = v[Int(i[start + 2])]
                    guard navy.contains(a.color), navy.contains(b.color), navy.contains(c.color) else { continue }
                    func side(_ p: Map3DVertex, _ q: Map3DVertex) -> Float { (q.x - p.x) * (point.z - p.z) - (q.z - p.z) * (point.x - p.x) }
                    let s1 = side(a, b), s2 = side(b, c), s3 = side(c, a)
                    if (s1 >= 0 && s2 >= 0 && s3 >= 0) || (s1 <= 0 && s2 <= 0 && s3 <= 0) { return (a.y + b.y + c.y) / 3 }
                }
            }
            return nil
        }
        let road = try XCTUnwrap(under(middle), "a road under the lane")
        XCTAssertEqual(road, middle.y - 0.02, accuracy: 0.1, "just under the wheels")
        // Nothing but finite points.
        for spot in life.spots {
            XCTAssertTrue(spot.path.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
        // The same every time.
        let again = Map3DScene(world: world).streetLife
        XCTAssertEqual(again.lanes.map(\.path.points), life.lanes.map(\.path.points))
        XCTAssertEqual(again.spots.map(\.people), life.spots.map(\.people))
    }

    func testCloseUpTheStreetsAreAliveAndFromAfarEmpty() throws {
        let (world, scene) = try Self.twoTowns()
        let life = scene.streetLife
        let (_, middle) = try station(in: life)
        let activity = Map3DStreetLife.Activity(world: world)
        let near = life.frame(target: middle, distance: 300, time: 1_000, detail: .full, activity: activity)
        XCTAssertGreaterThan(near.people, 20)
        XCTAssertGreaterThan(near.vehicles, 5)
        XCTAssertEqual(near.instances.count, near.people + near.vehicles)
        XCTAssertTrue(near.instances.allSatisfy { $0.floats.allSatisfy(\.isFinite) })
        // The same moment is the same picture; a later one, a moved one.
        let again = life.frame(target: middle, distance: 300, time: 1_000, detail: .full, activity: activity)
        XCTAssertEqual(again.instances.map(\.floats), near.instances.map(\.floats))
        let later = life.frame(target: middle, distance: 300, time: 1_004, detail: .full, activity: activity)
        XCTAssertNotEqual(later.instances.map(\.floats), near.instances.map(\.floats))
        // Farther, the people go first, then the vehicles.
        let mid = life.frame(target: middle, distance: 800, time: 1_000, detail: .full, activity: activity)
        XCTAssertEqual(mid.people, 0)
        XCTAssertGreaterThan(mid.vehicles, 0)
        XCTAssertTrue(life.frame(target: middle, distance: 2_000, time: 1_000, detail: .full, activity: activity).instances.isEmpty)
        // Off draws nothing; reduced at most its share.
        XCTAssertTrue(life.frame(target: middle, distance: 300, time: 1_000, detail: .off, activity: activity).instances.isEmpty)
        let reduced = life.frame(target: middle, distance: 600, time: 1_000, detail: .reduced, activity: activity)
        XCTAssertLessThanOrEqual(reduced.people, Map3DStreetDetail.reduced.people)
        XCTAssertLessThanOrEqual(reduced.vehicles, Map3DStreetDetail.reduced.vehicles)
    }

    func testAtNightTheStreetsThinButNotTheStations() throws {
        let life = try Self.twoTowns().scene.streetLife
        let (id, middle) = try station(in: life)
        var activity = Map3DStreetLife.Activity()
        activity.platform[id] = 20
        activity.front[id] = 20
        // Decision 1208: pass uncapped limits so the dense test town does not
        // saturate the trimmed 700-person frame cap before night thinning is measured.
        let uncapped = Map3DStreetLimits(people: 2_000, vehicles: 0, buses: 0)
        let day = life.frame(target: middle, distance: 450, time: 0, detail: .full, activity: activity, limits: uncapped)
        let night = life.frame(target: middle, distance: 450, time: 0, lights: 1, detail: .full, activity: activity, limits: uncapped)
        XCTAssertLessThan(night.people, day.people)
        XCTAssertGreaterThan(night.people, day.people / 3)
        // The station's own crowd stays.
        var stationOnly = Map3DStreetLife()
        stationOnly.spots = life.spots.filter { $0.station != nil }
        XCTAssertEqual(stationOnly.frame(target: middle, distance: 450, time: 0, lights: 1, detail: .full, activity: activity).people,
                       stationOnly.frame(target: middle, distance: 450, time: 0, detail: .full, activity: activity).people)
    }

    func testWithReduceMotionNobodyMovesOrStrides() throws {
        let (world, scene) = try Self.twoTowns()
        let life = scene.streetLife
        let (_, middle) = try station(in: life)
        let activity = Map3DStreetLife.Activity(world: world)
        let a = life.frame(target: middle, distance: 300, time: 1_000, still: true, detail: .full, activity: activity)
        let b = life.frame(target: middle, distance: 300, time: 5_000, still: true, detail: .full, activity: activity)
        XCTAssertEqual(a.instances.map(\.floats), b.instances.map(\.floats))
        let walking = try XCTUnwrap(pack.index(of: Map3DStreetModel.walking.modelName))
        XCTAssertFalse(a.instances.contains { $0.model == walking })
    }

    func testABusierStationDrawsMorePeopleOnItsPlatforms() throws {
        let life = try Self.twoTowns().scene.streetLife
        let (id, middle) = try station(in: life)
        var quiet = Map3DStreetLife.Activity(), busy = Map3DStreetLife.Activity()
        quiet.platform[id] = Map3DStreetLife.platformCrowd(waiting: 5, platforms: 1)
        busy.platform[id] = Map3DStreetLife.platformCrowd(waiting: 600, platforms: 1)
        // Measure the station's platforms directly (the surrounding town can
        // saturate the trimmed 700-person frame cap, decision 1208, while the
        // nearest platform spots still receive their full waiting crowd first).
        var platformOnly = Map3DStreetLife()
        platformOnly.spots = life.spots.filter { $0.kind == .platform }
        let few = platformOnly.frame(target: middle, distance: 200, time: 0, detail: .full, activity: quiet)
        let many = platformOnly.frame(target: middle, distance: 200, time: 0, detail: .full, activity: busy)
        XCTAssertGreaterThan(many.people - few.people, 10)
    }

    func testVehiclesKeepRightAndApart() throws {
        // A straight two-way road, 8 m wide, along +x.
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(400, 0, 0)]))
        var life = Map3DStreetLife()
        life.lanes = [Map3DStreetLife.Lane(path: path, half: 4, twoWay: true, speed: 11, perHundred: 6, scooters: true, seed: (1, 2))]
        let frame = life.frame(target: Map3DPoint(200, 0, 0), distance: 300, time: 77, detail: .full, activity: .init())
        XCTAssertGreaterThan(frame.vehicles, 30)
        for instance in frame.instances {
            let t = instance.transform
            let heading = t[0] // the model's front along +x, times its size
            let z = t[14]
            // Going east (+x) they keep to the south (+z, the right); going
            // west, to the north.
            if heading > 0.1 { XCTAssertGreaterThan(z, 0.5) }
            if heading < -0.1 { XCTAssertLessThan(z, -0.5) }
            XCTAssertLessThan(abs(z), 4, "on the road")
        }
        // The same way and the same side of the lane: at least 8 m apart.
        let east = frame.instances.filter { $0.transform[0] > 0.9 }.map { ($0.transform[12], $0.transform[14]) }
        for (i, a) in east.enumerated() {
            for b in east[(i + 1)...] where abs(a.1 - b.1) < 0.5 {
                XCTAssertGreaterThan(abs(a.0 - b.0), 8)
            }
        }
    }

    func testAPlatformsCanopyLeavesItsEndsOpen() {
        let line = [Map3DPoint(0, 1, 0), Map3DPoint(50, 1, 0), Map3DPoint(100, 1, 0)]
        let middle = Map3DScene.Builder.middle(of: line, share: 0.6)
        XCTAssertEqual(middle.first?.x ?? 0, 20, accuracy: 1e-3)
        XCTAssertEqual(middle.last?.x ?? 0, 80, accuracy: 1e-3)
        XCTAssertEqual(middle.count, 3, "the bend in between kept")
    }

    func testAPathFindsItsPointsAndRight() throws {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(10, 0, 0), Map3DPoint(10, 0, 10)]))
        XCTAssertEqual(path.length, 20, accuracy: 1e-4)
        let place = path.at(15)
        XCTAssertEqual(place.point.x, 10, accuracy: 1e-4)
        XCTAssertEqual(place.point.z, 5, accuracy: 1e-4)
        // Going south (+z), the right is west (−x).
        XCTAssertEqual(place.right.x, -1, accuracy: 1e-4)
        XCTAssertNil(Map3DStreetLife.Path([Map3DPoint(0, 0, 0)]))
    }

    // MARK: - A real map

    func testTaipeiHasTrafficOnItsRoadsAndScootersOffTheMotorway() throws {
        let tiles = try Self.baseMapTiles()
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        let life = Map3DScene(world: world, baseMap: tiles).streetLife
        XCTAssertGreaterThan(life.lanes.count, 500)
        // 98 pieces of pavement on the 2026-10-29 base map (112 before):
        // one-way lines joined head to tail are longer, the pavement is not
        // less (54 km, 906 people; 49 km, 814 before; decision 474).
        XCTAssertGreaterThan(life.spots.filter { $0.kind == .sidewalk }.count, 90)
        XCTAssertTrue(life.lanes.contains { !$0.scooters }, "the motorway's")
        // Decision 920's later note: a one-way street's traffic goes its
        // one way (a bus route's road, so neither a ramp nor the motorway).
        XCTAssertGreaterThan(life.lanes.filter { !$0.twoWay && $0.buses }.count, 20)
        XCTAssertNil(Map3DScene.Builder.traffic(.service), "no traffic in a yard")
        let frame = life.frame(target: .zero, distance: 400, time: 0, detail: .full, activity: .init())
        XCTAssertGreaterThan(frame.vehicles, 50)
        XCTAssertLessThanOrEqual(frame.vehicles, Map3DStreetDetail.full.vehicles)
        XCTAssertLessThanOrEqual(frame.people, Map3DStreetDetail.full.people)
    }

    // MARK: - One-way roads

    /// Decision 920's later note: a one-way road's lanes are parted by white
    /// broken lines, Taiwan's 4 m painted and 6 m left out, Japan's 5 m and
    /// 5 m, and a road of one lane has none.
    func testAOneWayRoadsLanesAreBrokenLines() throws {
        let road = [Map3DBaseMap.Point(x: 0, z: 0), Map3DBaseMap.Point(x: 100, z: 0)]
        XCTAssertEqual(Map3DRoadMarkings.lanes(oneWayWidth: 3), 1)
        XCTAssertEqual(Map3DRoadMarkings.lanes(oneWayWidth: 7), 2)
        XCTAssertEqual(Map3DRoadMarkings.lanes(oneWayWidth: 20), 3)
        XCTAssertTrue(Map3DRoadMarkings.laneLines(along: road, width: 3).isEmpty)
        let taiwan = Map3DRoadMarkings.laneLines(along: road, width: 7)
        XCTAssertEqual(taiwan.count, 10)
        for dash in taiwan {
            let first = try XCTUnwrap(dash.first), last = try XCTUnwrap(dash.last)
            XCTAssertEqual(last.x - first.x, 4, accuracy: 1e-9)
            XCTAssertEqual(first.z, 0, accuracy: 1e-9, "between the two lanes")
        }
        XCTAssertEqual(taiwan[1][0].x, 10, accuracy: 1e-9)
        let japan = Map3DRoadMarkings.laneLines(along: road, width: 7, region: .japan)
        XCTAssertEqual(japan.count, 10)
        XCTAssertEqual(japan[1][0].x, 10, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(japan[0].last).x, 5, accuracy: 1e-9)
        // Three lanes: two lines, a third of the way across each.
        let wide = Map3DRoadMarkings.laneLines(along: road, width: 10)
        XCTAssertEqual(Set(wide.map { ($0[0].z * 10).rounded() / 10 }), [-1.7, 1.7])
    }
}
