import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2253: Two IFC, The Center and the Bank of China Tower in
/// Central, the studio's models: where the towers they take the place of
/// were surveyed, their curtain walls lit at night; on the ground the map
/// draws, none of what is under it showing, the water courts of the Bank of
/// China cut into its hillside; the buildings of The Center's block drawn
/// round it and no street through any of them; and the track kept clear.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DHKCentralTowersTests: XCTestCase {
    /// `zero` the studio's 0 over the model's foot, `height` its top over
    /// that, `old` where decision 791 surveyed the tower.
    private struct Tower {
        let landmark: Map3DLandmarkRegistration
        let zero: Float, height: Float
        let old: (latitude: Double, longitude: Double), moved: (east: Double, north: Double)
        let near: Int, far: Int
    }

    private static let ifc = Tower(landmark: Map3DHKTwoIFC.registration, zero: 2, height: 415.8, old: (22.2853516, 114.1592872),
                                   moved: (-0.71, -6.01), near: 4_480, far: 1_776)
    private static let center = Tower(landmark: Map3DHKTheCenter.registration, zero: 2, height: 346, old: (22.2846127, 114.1547296),
                                      moved: (-1.19, 6.99), near: 4_138, far: 1_750)
    private static let bank = Tower(landmark: Map3DHKBankOfChinaTower.registration, zero: 3, height: 367.4, old: (22.2792662, 114.1615700),
                                    moved: (-0.13, -1.49), near: 3_498, far: 1_434)
    private static let towers = [ifc, center, bank]

    /// Every triangle kept, near and far in the same box, the middle of each
    /// where the tower was surveyed but for what its podium adds to a side.
    func testTheyStandAsSurveyed() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try HongKongMapTests.ground())))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        for tower in Self.towers {
            let landmark = tower.landmark
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.hongKong.packFolder)
            for (full, triangles) in [(true, tower.near), (false, tower.far)] {
                let model = landmark.model(full: full), vertices = model.vertices, size = landmark.size
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), -size.x / 2), (XCTUnwrap(vertices.map(\.x).max()), size.x / 2),
                                            (XCTUnwrap(vertices.map(\.y).min()), -size.y / 2), (XCTUnwrap(vertices.map(\.y).max()), size.y / 2),
                                            (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), tower.zero + tower.height)] {
                    XCTAssertEqual(found, wanted, accuracy: 0.02, "\(landmark.id) \(full)")
                }
                // Its curtain wall is glass, lit at night, up to its crown.
                let glass = vertices.filter { $0.color == Map3DPalette.paneSky }
                XCTAssertTrue(glass.allSatisfy { $0.layer != LandmarkMesh.plain }, "\(landmark.id) \(full): not drawn as glass")
                XCTAssertGreaterThan(glass.map(\.z).max() ?? 0, tower.height * 0.7, "\(landmark.id) \(full)")
                XCTAssertTrue(vertices.allSatisfy { $0.color == Map3DPalette.paneSky || $0.layer == LandmarkMesh.plain }, "\(landmark.id) \(full)")
            }
            let old = frame.worldPosition(latitude: tower.old.latitude, longitude: tower.old.longitude)
            let new = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            XCTAssertEqual((new.x - old.x) / metre, tower.moved.east, accuracy: 0.1, landmark.id)
            XCTAssertEqual((old.y - new.y) / metre, tower.moved.north, accuracy: 0.1, landmark.id)
        }
    }

    /// The ground the map draws is over the studio's 0 wherever they meet
    /// it: the dark foundation under that shows nowhere, near or far; and it
    /// is over no doorstep of Two IFC and no deck of The Center's podium.
    func testNothingUnderTheGroundShows() throws {
        for tower in Self.towers {
            let landmark = tower.landmark, (builder, _) = try Self.scene(of: landmark)
            let zero = builder.steadyGround(x: 0, z: 0) - landmark.sink + tower.zero
            for full in [true, false] {
                let model = landmark.model(full: full)
                // Along every edge of what lies at the 0 or under it.
                var ground: [Float] = []
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    for (a, b) in zip(corners, corners.dropFirst() + corners.prefix(1)) where a.z < tower.zero + 0.011 && b.z < tower.zero + 0.011 {
                        let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y).rounded(.up)))
                        for step in 0...steps {
                            let t = Float(step) / Float(steps)
                            ground.append(builder.steadyGround(x: a.x + (b.x - a.x) * t, z: -(a.y + (b.y - a.y) * t)) - zero)
                        }
                    }
                }
                let low = try XCTUnwrap(ground.min()), high = try XCTUnwrap(ground.max())
                print("DECISION-2253 \(landmark.id) \(full ? "near" : "far"): its 0 at \(zero) m, the ground \(low) to \(high) m over it")
                XCTAssertGreaterThan(low, 0, "\(landmark.id) \(full): its foundation shows")
                switch landmark.id {
                case Self.ifc.landmark.id: XCTAssertLessThan(high, 0.5, "over its doorstep")
                case Self.center.landmark.id: XCTAssertLessThan(high, 7.25 - 0.5, "over its podium's deck")
                default: XCTAssertLessThan(high, 7.4, "over its platform")
                }
            }
        }
    }

    /// The stone foot of The Center's podium comes up to the real hillside
    /// (its seam, 1 to 5 m over the 0): the map's ground is about as high.
    func testTheCentersFootFollowsItsStreet() throws {
        let landmark = Self.center.landmark, (builder, _) = try Self.scene(of: landmark)
        let zero = builder.steadyGround(x: 0, z: 0) - landmark.sink + Self.center.zero
        let raise = Self.center.zero, heights = (raise + 0.5)...(raise + 5.2)
        let seam = landmark.model(full: true).vertices.filter { $0.color == Map3DPalette.rail && abs($0.nz) < 0.1 && heights.contains($0.z) }
        let over = seam.map { vertex -> Float in
            let ground: Float = builder.steadyGround(x: vertex.x, z: -vertex.y)
            return ground - zero - (vertex.z - raise)
        }.sorted()
        XCTAssertGreaterThan(over.count, 100)
        let low = try XCTUnwrap(over.first), high = try XCTUnwrap(over.last), median = over[over.count / 2]
        print("DECISION-2253 the ground over the top of The Center's stone foot: \(low) to \(high) m, half way \(median) m, at \(over.count) points")
        XCTAssertEqual(median, 0, accuracy: 0.5)
        XCTAssertGreaterThan(low, -2)
        XCTAssertLessThan(high, 2.5)
    }

    /// Nothing the map lays as ground is over the water courts of the Bank
    /// of China, their stairs or the platform at its south; the hillside was
    /// over them, and their retaining walls stand.
    func testTheWaterCourtsLieOpen() throws {
        let landmark = Self.bank.landmark, (planned, frame) = try Self.scene(of: landmark)
        XCTAssertEqual(planned.surveyedCorners(of: Map3DHKBankOfChinaTower.ground, frame: frame).count, Map3DHKBankOfChinaTower.ground.corners.count,
                       "the grid is laid out otherwise")
        XCTAssertEqual(planned.state.terraces.stands[landmark.id], true)
        let foot = planned.steadyGround(x: 0, z: 0) - landmark.sink
        var laidOut = planned
        laidOut.target = .near
        laidOut.addGround(water: false)
        var laid: [[Map3DPoint]] = []
        for mesh in laidOut.nearMeshes.values {
            for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                let corners = mesh.indices[at..<(at + 3)].map { index -> Map3DPoint in
                    let vertex = mesh.vertices[Int(index)]
                    return Map3DPoint(vertex.x, vertex.y, vertex.z)
                }
                if corners.contains(where: { abs($0.x) < 130 && abs($0.z) < 130 }) { laid.append(corners) }
            }
        }
        var spots = 0, uncut = -Float.infinity, buried = -Float.infinity, bare = [0, 0]
        let bodies = [true, false].map { full in Self.trianglesOf(landmark.model(full: full), foot: foot).filter { $0.contains { $0.y < foot + 12 } } }
        for terrace in landmark.terraces {
            let xs = terrace.ring.map(\.x), ys = terrace.ring.map(\.y)
            for x in stride(from: xs.min()! + 0.17, to: xs.max()!, by: 1) {
                for y in stride(from: ys.min()! + 0.17, to: ys.max()!, by: 1) where terrace.holds(x: x, y: y) {
                    spots += 1
                    let floor = foot + terrace.floor(x: x, y: y)
                    uncut = max(uncut, planned.steadyGround(x: x, z: -y) - floor)
                    if let top = Self.heights(laid, x, -y).max() { buried = max(buried, top - floor) }
                    for (index, body) in bodies.enumerated() where !Self.heights(body, x, -y).contains(where: { $0 > floor - 0.03 }) { bare[index] += 1 }
                }
            }
        }
        // The platform, 7.4 m over the 0, and the ground before it.
        var platform: [Float] = []
        for x in stride(from: Float(-31), through: 15, by: 2) {
            // Its middle line runs from (-32.3, -19.5) to (16.2, -33.4).
            let y = -19.5 - (x + 32.3) * 13.9 / 48.5
            platform.append((Self.heights(laid, x, -y).max() ?? -.infinity) - foot - Self.bank.zero - 7.4)
        }
        let walls = try XCTUnwrap(planned.state.terraces.walls[landmark.id])
        print("DECISION-2253 the water courts: \(spots) spots, the ground \(uncut) m over them before the cut, \(buried) m after, \(bare) bare; \(walls.triangleCount) triangles of walls; the platform's ground \(platform.min() ?? 0) to \(platform.max() ?? 0) m over it")
        XCTAssertGreaterThan(spots, 700)
        XCTAssertGreaterThan(uncut, 2, "the measure: the hillside is over them")
        XCTAssertLessThan(buried, -0.05, "the ground over a court")
        XCTAssertEqual(bare, [0, 0], "a court that is not the model's")
        XCTAssertLessThan(try XCTUnwrap(platform.max()), 0, "the ground over the platform")
        XCTAssertLessThan(walls.triangleCount, 200)
    }

    /// No street runs through them; of the real buildings only their own
    /// outlines are not drawn again (and round Two IFC the mall whose one
    /// outline is drawn through the tower): the eight that share The
    /// Center's block are, and none stands in it.
    func testOnTheMap() throws {
        for (tower, dropped) in [(Self.ifc, 2), (Self.center, 3), (Self.bank, 2)] {
            let landmark = tower.landmark, ground = try HongKongMapTests.ground()
            var (builder, frame) = try Self.scene(of: landmark)
            let outline = try XCTUnwrap(landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
            func clear(of p: Map3DPoint) -> Float {
                Map3DScene.Builder.comes(p, within: 0, of: outline) ? 0
                    : zip(outline, outline.dropFirst() + outline.prefix(1)).map { Map3DScene.Builder.distance(p, $0, $1) }.min() ?? 0
            }
            func clear(_ a: Map3DPoint, _ b: Map3DPoint) -> Float {
                let steps = max(1, Int(((b - a).length * 2).rounded(.up)))
                return (0...steps).map { clear(of: a + (b - a) * (Float($0) / Float(steps))) }.min() ?? .infinity
            }
            let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets: [Float] = []
            for road in map.roads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                let least = zip(road.points, road.points.dropFirst()).map { a, b in
                    clear(Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z)))
                }.min() ?? .infinity
                streets.append(least - half)
            }
            let nearest = try XCTUnwrap(streets.min())
            XCTAssertGreaterThan(nearest, 0, "\(landmark.id): in a street")

            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
            builder.target = .near
            let placed = Self.triangles(builder)
            // The same with only the other landmarks' ground taken.
            let plan = LandmarkPlan(landmark.model(full: false).placed(origin: .zero, ground: 0, rotation: 0))
            var others = builder
            others.state.landmarks.landmarkPlans.removeAll { $0 == plan }
            XCTAssertEqual(others.state.landmarks.landmarkPlans.count, builder.state.landmarks.landmarkPlans.count - 1)
            let footprints = try FootprintTiles(data: Data(contentsOf: try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile), options: .alwaysMapped), cities: [])
            let model = Self.trianglesOf(landmark.model(full: true), foot: 0)
            var gone: [SIMD2<Float>] = [], stays: [(ring: [(x: Double, y: Double)], inIt: Int)] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let corners = building.rings.first, corners.count >= 3 else { continue }
                let ring = corners.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let least = zip(ring, ring.dropFirst() + ring.prefix(1)).map { clear($0, $1) }.min() ?? .infinity
                guard least < 25 else { continue }
                func isDrawn(_ builder: Map3DScene.Builder) -> Bool {
                    var alone = builder
                    alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                    return Self.triangles(alone) > placed
                }
                if isDrawn(builder) {
                    // How much of its walls, every half metre, stands in the model.
                    var inIt = 0
                    for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                        let steps = max(1, Int(((b - a).length * 2).rounded(.up)))
                        for step in 0..<steps {
                            let p = a + (b - a) * (Float(step) / Float(steps))
                            if !Self.heights(model, p.x, p.z).isEmpty { inIt += 1 }
                        }
                    }
                    stays.append((ring.map { (Double($0.x), Double(-$0.z)) }, inIt))
                } else if isDrawn(others) {
                    let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                    gone.append(SIMD2(middle.x, -middle.z))
                }
            }
            print("DECISION-2253 \(landmark.id): the nearest street \(nearest) m; not drawn for it \(gone); \(stays.count) drawn within 25 m, \(stays.filter { $0.inIt > 0 }.count) of them in it")
            XCTAssertEqual(gone.count, dropped, "\(landmark.id): \(gone)")
            for spot in landmark.keeps {
                let kept = stays.first { Map3DOceanParkRides.contains($0.ring, x: Double(spot.east), y: Double(spot.north)) }
                XCTAssertNotNil(kept, "\(landmark.id): the building at \(spot) is not drawn")
            }
            XCTAssertTrue(stays.allSatisfy { $0.inIt == 0 }, "\(landmark.id): a building stands in it")
        }
    }

    /// The Bank of China's courts have their own trees: none of the map's,
    /// nor a lamp, stands in them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInTheCourts() throws {
        let landmark = Self.bank.landmark, ground = try HongKongMapTests.ground(), (builder, _) = try Self.scene(of: landmark)
        let half = 130 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                               baseMap: try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst())),
                               cityTiles: [], heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil,
                               water: ground.water)
        let outline = try XCTUnwrap(landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
        XCTAssertFalse(props.contains { Map3DScene.Builder.comes($0, within: 0, of: outline) })
        XCTAssertFalse(props.isEmpty, "nothing round it")
    }

    /// A line through any of them leaves it out; a tunnel under it, or a
    /// line past it, does not.
    func testTheTrackKeepsClearOfThem() throws {
        for tower in Self.towers {
            let (builder, frame) = try Self.scene(of: tower.landmark)
            func stands(_ y: Float, _ kind: TrackSectionKind = .surface) -> Bool {
                var crossed = builder
                crossed.state.track.trackLines = [(stride(from: Float(-90), through: 90, by: 2).map { Map3DPoint($0, 0, -y) }, kind)]
                return crossed.addHongKongLandmarks(frame: frame).contains(tower.landmark.id)
            }
            XCTAssertFalse(stands(0), tower.landmark.id)
            XCTAssertTrue(stands(0, .tunnel), tower.landmark.id)
            XCTAssertTrue(stands(tower.landmark.size.y / 2 + 12), tower.landmark.id)
        }
    }

    // MARK: -

    /// The scene round `landmark`, its middle at the scene's, its ground as
    /// the map draws it and its terraces planned.
    private static func scene(of landmark: Map3DLandmarkRegistration) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try HongKongMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return (builder, frame)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    /// The triangles of `model` in the scene, its foot at `foot`.
    private static func trianglesOf(_ model: LandmarkMesh, foot: Float) -> [[Map3DPoint]] {
        stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            model.indices[at..<(at + 3)].map { index -> Map3DPoint in
                let vertex = model.vertices[Int(index)]
                return Map3DPoint(vertex.x, foot + vertex.z, -vertex.y)
            }
        }
    }

    /// The heights of `triangles` over (or under) a point.
    private static func heights(_ triangles: [[Map3DPoint]], _ x: Float, _ z: Float) -> [Float] {
        triangles.compactMap { t in
            let (a, b, c) = (t[0], t[1], t[2])
            let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
            guard abs(area) > 1e-4 else { return nil }
            let v = ((x - a.x) * (c.z - a.z) - (z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)) / area
            guard v >= 0, w >= 0, v + w <= 1 else { return nil }
            return a.y + (b.y - a.y) * v + (c.y - a.y) * w
        }
    }
}
