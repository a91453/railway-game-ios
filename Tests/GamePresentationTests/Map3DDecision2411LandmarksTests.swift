import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2411: Shimabara Castle on Fukuoka's map and the whole of
/// Koxinga's Shrine in Tainan, from the studio's models: where they were
/// surveyed, on one ground wherever the game began; the castle on its hill
/// between the moats; the map's ground and the park's grass over none of
/// their steps, courts and floors and under none of their footings; the
/// map's pond under the open arch of the shrine's bridge; of the real
/// buildings only their own not drawn again; no street, tree or lamp in
/// them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2411LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    /// The studio's origins: the middle of the keep's outline (way
    /// 477197128), and the shrine's surveyed point, 27.87 m west of the
    /// middle of its gates, halls and garden.
    private static let castle = Sites.Site(landmark: Map3DShimabaraCastle.registration, origin: (32.7892377, 130.3672531), middle: [0.33, 0.10],
                                           triangles: (4_982, 2_156), floor: 0)
    private static let shrine = Sites.Site(landmark: Map3DKoxingaShrine.registration, origin: (22.9879, 120.2076), middle: [27.87, -0.28],
                                           triangles: (5_496, 2_414), floor: 0)
    private static let sites = [castle, shrine]
    /// Their feet over the sea, wherever the game began.
    private static let feet: [String: Float] = [castle.landmark.id: 21.4, shrine.landmark.id: 12.45]

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            let (builder, frame) = try Sites.scene(site)
            let at = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.06, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.06, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    XCTAssertEqual(try XCTUnwrap(values.min()), -size / 2, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual(try XCTUnwrap(values.max()), size / 2, accuracy: 0.02, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// From each of Fukuoka's beginnings, and from 64 round the shrine (its
    /// map's 64 m squares every 8 m): the surveyed corners held, the foot at
    /// one height, every footing in the ground and the ground over no floor.
    func testOneGroundWhereverTheGameBegan() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            let surveyed = try XCTUnwrap(Map3DSurveyedGrounds.grounds.first { $0.id == id })
            let spots = Self.spots(landmark), foot = try XCTUnwrap(Self.feet[id])
            var low = Float.infinity, over = -Float.infinity, count = 0
            for (built, frame) in try Self.beginnings(site) {
                var builder = built
                count += 1
                let corners = builder.surveyedCorners(of: surveyed, frame: frame)
                if surveyed.level == nil { XCTAssertEqual(corners.count, surveyed.corners.count, "\(id): every corner listed is one of the grid's") }
                XCTAssertGreaterThan(corners.count, 3, id)
                for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001, id) }
                XCTAssertEqual(max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink, foot, accuracy: 0.001, id)
                for spot in spots {
                    let ground = builder.steadyGround(x: spot.x, z: -spot.y) - foot
                    if spot.bottom < 0.1 { low = min(low, ground - spot.bottom) }
                    if let floor = spot.floor { over = max(over, ground - floor) }
                }
            }
            print("DECISION-2411 \(id): \(count) beginnings, \(spots.count) spots; footings \(low) m or more in the ground, the ground \(over) m over a floor")
            XCTAssertEqual(count, id == Self.castle.landmark.id ? 8 : 64)
            XCTAssertGreaterThan(spots.filter { $0.bottom < 0.1 }.count, 200, id)
            XCTAssertGreaterThan(low, 1, "\(id): a footing in the air")
            XCTAssertLessThan(over, -0.1, "\(id): the ground over a floor")
        }
    }

    /// The castle is on its hill, level round the keep, and the hill
    /// comes down ten metres and more to the streets east and north of it.
    func testTheCastleIsOnItsHill() throws {
        let (builder, _) = try Sites.scene(Self.castle)
        for x in stride(from: Float(-56), through: 6, by: 2) {
            for y in stride(from: Float(-18), through: 44, by: 2) { XCTAssertEqual(builder.steadyGround(x: x, z: -y), 27.25, accuracy: 0.05, "\(x) \(y)") }
        }
        for (x, z) in [(Float(134), Float(0)), (0, 140)] { XCTAssertLessThan(builder.steadyGround(x: x, z: z), 27.25 - 10, "\(x) \(z)") }
    }

    /// In the scene as the game builds it nothing of the map's, its park's
    /// grass among it, is drawn over a step, a court or a floor; and there is
    /// ground all round.
    func testNothingIsDrawnOverTheirFloors() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id, foot = try XCTUnwrap(Self.feet[id]), scene = try Self.drawn(site)
            let laid = Tops(scene.chunks.flatMap { Self.corners(of: $0.mesh) + Self.corners(of: $0.close) })
            var floors = 0, over: [String] = [], holes = 0
            // The model in the scene is the near one.
            let body = Solid(landmark.model(full: true))
            for spot in Self.spots(landmark, full: [true]) {
                guard let floor = spot.floor else { continue }
                floors += 1
                let heights = laid.heights(spot.x, -spot.y).map { $0 - foot }, own = body.crossings(spot.x, spot.y).map(\.height)
                if heights.isEmpty { holes += 1 }
                // What is not the model's own, over the floor and under a head.
                for height in heights where height > floor + 0.005 && height < floor + 1.5 && !own.contains(where: { abs($0 - height) < 0.01 }) {
                    over.append("\(spot.x) \(spot.y): \(height - floor)")
                }
            }
            print("DECISION-2411 \(id): \(floors) spots of its floors, \(over.count) covered \(over.prefix(5))")
            XCTAssertGreaterThan(floors, id == Self.castle.landmark.id ? 20 : 300, id)
            XCTAssertEqual(over, [], id)
            XCTAssertEqual(holes, 0, id)
        }
    }

    /// The shrine's bridge stands over the map's own pond: its arch is open
    /// from the water up, near and far.
    func testThePondIsUnderTheBridge() throws {
        let landmark = Self.shrine.landmark, foot = try XCTUnwrap(Self.feet[landmark.id]), scene = try Self.drawn(Self.shrine)
        let water = Tops(scene.chunks.flatMap { chunk in Self.corners(of: chunk.mesh, coloured: Map3DPalette.water) + Self.corners(of: chunk.close, coloured: Map3DPalette.water) })
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            var open = 0, wet = 0, room = Float.infinity, top: Float = 0
            // The bridge is 3.0 m wide, its arch from 16.6 to 21 m north.
            for x in stride(from: Float(-5.3), through: -2.2, by: 0.1) {
                for y in stride(from: Float(16.6), through: 21, by: 0.1) {
                    guard let bottom = body.crossings(x, y).map(\.height).min(), bottom > landmark.sink + 0.6 else { continue }
                    open += 1
                    top = max(top, bottom)
                    guard let surface = water.heights(x, -y).max() else { continue }
                    wet += 1
                    room = min(room, bottom - (surface - foot))
                }
            }
            print("DECISION-2411 the bridge \(full ? "near" : "far"): \(open) spots under its arch, \(wet) of them over the water, "
                + "from \(room) to \(top - landmark.sink) m over it")
            XCTAssertGreaterThan(open, 500)
            // The pond's bank curves through under the south half.
            XCTAssertGreaterThan(wet, open / 3)
            XCTAssertGreaterThan(room, 0.3)
            XCTAssertGreaterThan(top - landmark.sink, 2, "the arch is filled")
        }
    }

    /// Of the real buildings only the keep's and the shrine's own are not
    /// drawn again; the castle's corner towers and the museum beside the
    /// shrine are, and none of the others is in either.
    func testTheirNeighboursAreDrawn() throws {
        // Three corner towers (ways 477197125, 477197118 and 482767122), and
        // the museum (way 273402436), metres east and north.
        let kept: [String: [SIMD2<Float>]] = [Self.castle.landmark.id: [[-4, -38], [53, -5], [-60, -63]], Self.shrine.landmark.id: [[31.9, -55.8]]]
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            var (builder, frame) = try Sites.scene(site)
            var bare = builder
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            bare.target = .near
            let placed = Sites.triangles(builder), empty = Sites.triangles(bare), body = Solid(landmark.model(full: true))
            var gone: [SIMD2<Float>] = [], stays: [SIMD2<Float>] = [], within: [SIMD2<Float>] = []
            for building in Map3DFootprints(tiles: try Self.footprints(landmark), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
                let middle = ring.reduce(.zero, +) / Float(ring.count)
                guard hypot(middle.x, middle.y) < 110 else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Sites.triangles(before) > empty else { continue }
                guard Sites.triangles(alone) > placed else { gone.append(middle); continue }
                stays.append(middle)
                if ring.contains(where: { !body.crossings($0.x, $0.y).isEmpty }) { within.append(middle) }
            }
            print("DECISION-2411 \(id): not drawn \(gone), \(stays.count) drawn")
            XCTAssertEqual(gone.count, 1, "\(id): \(gone)")
            XCTAssertLessThan(gone.map { hypot($0.x, $0.y) }.max() ?? .infinity, 20, id)
            XCTAssertEqual(within, [], "\(id): a neighbour in it")
            for spot in try XCTUnwrap(kept[id]) { XCTAssertTrue(stays.contains { hypot($0.x - spot.x, $0.y - spot.y) < 3 }, "\(id): \(spot) not drawn; \(stays)") }
        }
    }

    /// No street for cars under or through either, across the whole of the
    /// width it is drawn.
    func testTheStreetsAreClear() throws {
        for site in Self.sites {
            let landmark = site.landmark, (builder, frame) = try Sites.scene(site), bodies = [true, false].map { Solid(landmark.model(full: $0)) }
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, touching = Set<String>()
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < 110 else { continue }
                    streets += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -5...5 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 5)
                            if bodies.contains(where: { !$0.crossings(p.x, -p.z).isEmpty }) { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            print("DECISION-2411 \(landmark.id): \(streets) stretches of street near it, in it \(touching.sorted())")
            XCTAssertGreaterThan(streets, 3, landmark.id)
            XCTAssertEqual(touching, [], landmark.id)
        }
    }

    /// No tree or lamp of the map's stands in either; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let id = site.landmark.id, props = try Self.drawn(site).chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(site.landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2411 \(id): \(props.count) props round it, \(standing.count) in it")
            XCTAssertTrue(standing.isEmpty, "\(id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and no
    /// real line for sale comes near enough to either to move its ground.
    func testTheTrackKeepsClear() throws {
        for site in Self.sites {
            let id = site.landmark.id, (builder, frame) = try Sites.scene(site)
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = builder
                crossed.state.track.trackLines = [(stride(from: -110, through: 110, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(id), stands, "\(id) \(kind)")
            }
            let railways = site.landmark.map == "taiwan" ? try TRADemoTests.railways() : try FukuokaRailwaysTests.railways()
            var nearest: [String: Float] = [:]
            for line in railways.lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) { nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, Map3DScene.Builder.distance(.zero, a, b)) }
            }
            print("DECISION-2411 \(id): the nearest real lines, metres from its middle: \(nearest.sorted { $0.value < $1.value }.prefix(3).map { "\($0.key) \($0.value)" })")
            // The furthest corner fixed of the castle's ground is 124 m off.
            XCTAssertGreaterThan(try XCTUnwrap(nearest.values.min()), 250, id)
        }
    }

    /// After dark: the castle's white plaster and the shrine's red walls and
    /// columns are lit, the stone, the roofs and the garden are not.
    func testTheirLights() {
        for (site, lit, most) in [(Self.castle, Map3DPalette.paved, Float(0.6)), (Self.shrine, Map3DPalette.terracottaTile, 0.3)] {
            for full in [true, false] {
                let model = site.landmark.model(full: full), name = "\(site.landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(Set(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color)), [lit], name)
                XCTAssertFalse(model.vertices.contains { $0.layer == Map3DVertex.glowing || $0.layer == LandmarkMesh.curtain }, name)
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2411 \(name): lit \(share) of it")
                XCTAssertGreaterThan(share, 0.1, name)
                XCTAssertLessThan(share, most, name)
            }
        }
    }

    // MARK: -

    /// Spots of a model every 0.7 m: the lowest of it there, metres over its
    /// foot, and the first level step, court or floor over the ground, under
    /// a roof too.
    private static func spots(_ landmark: Map3DLandmarkRegistration, full: [Bool] = [true, false]) -> [(x: Float, y: Float, bottom: Float, floor: Float?)] {
        full.flatMap { full in
            let body = Solid(landmark.model(full: full)), half = landmark.size
            return stride(from: -half.x / 2 + 0.13, to: half.x / 2, by: 0.7).flatMap { x in
                stride(from: -half.y / 2 + 0.17, to: half.y / 2, by: 0.7).compactMap { y -> (x: Float, y: Float, bottom: Float, floor: Float?)? in
                    let crossings = body.crossings(x, y)
                    guard let bottom = crossings.map(\.height).min() else { return nil }
                    let first = crossings.filter { $0.up && $0.height > landmark.sink + 0.1 && $0.height < landmark.sink + 2.2 }.map(\.height).min()
                    let floor = first.flatMap { height in
                        [(Float(0.04), Float(0)), (0, 0.04)].allSatisfy { east, north in
                            body.crossings(x + east, y + north).contains { $0.up && abs($0.height - height) < 0.001 }
                        } ? height : nil
                    }
                    return (x, y, bottom, floor)
                }
            }
        }
    }

    /// The scene round one from each of its map's beginnings.
    private static func beginnings(_ site: Sites.Site) throws -> [(builder: Map3DScene.Builder, frame: RealWorldFrame)] {
        let landmark = site.landmark
        if landmark.map == "taiwan" { return try (0..<64).map { try Sites.scene(site, east: Double($0 % 8) * 8, north: Double($0 / 8) * 8) } }
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
        return try ground.layout.starts.indices.map { start in
            var world = GameWorld.newOverseasGame(ground, start: start)
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let half = 200 * Double(WorldCoordinate.unitsPerMetre)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                             region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                             world: world, heights: ground.heights)
            builder.state.water.grid = ground.water
            let snapshot = world.railwaySnapshot()
            builder.keepLevelledSitesDry(frame: frame, under: snapshot)
            builder.levelGround(under: snapshot)
            builder.fixLevelledSites(frame: frame, under: snapshot)
            return (builder, frame)
        }
    }

    /// The scene round one as the game builds it, with its base map.
    private static func drawn(_ site: Sites.Site) throws -> Map3DScene {
        let (builder, _) = try Sites.scene(site), half = 130 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let heights = site.landmark.map == "taiwan" ? try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
            : try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[site.landmark.map]).get().heights
        return Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                          baseMap: try Sites.baseMap(site), cityTiles: [], heights: heights,
                          landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
    }

    private static func footprints(_ landmark: Map3DLandmarkRegistration) throws -> FootprintTiles {
        guard landmark.map != "taiwan" else { return try LandmarkAlignmentDumpTests.tiles.get() }
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    private static func corners(of mesh: Map3DMesh, coloured color: UInt32? = nil) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).compactMap { at in
            let face = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
            guard color == nil || face[0].color == color else { return nil }
            return face.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
