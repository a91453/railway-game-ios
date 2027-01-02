import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2589: Tai Fu Tai Mansion in San Tin, and the Butokuden of the
/// former prison and the Datun District Office in Taichung, from the author's
/// own models: where they were surveyed; no footing in the air, no window
/// under the ground and the ground over none of their floors, wherever the
/// scene or the game begins and with the real lines round them
/// laid too; clear of the streets and of Hong Kong's footbridges; of the real
/// buildings only their own not drawn again, no tree or lamp of the map's in
/// them, and no other landmark; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
///
/// The worlds and scenes are made once, read by every test and let go when
/// the class is done; a test that changes one changes its own copy.
@MainActor
final class Map3DDecision2589LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops
    private typealias Scene = (builder: Map3DScene.Builder, frame: RealWorldFrame)

    private struct Place {
        let landmark: Map3DLandmarkRegistration
        /// The middle of its footprint as surveyed, where it is registered.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// How many of the map's buildings are its own.
        let own: Int
        /// How deep its shallowest footing is in the drawn ground at least.
        let buried: Float
        /// The top of its concrete footing over its foot, no floor of it.
        let footing: Float
        /// Where the hillside runs over the lowest steps of its stairs, metres
        /// west, east, south and north of its middle, and by how much at
        /// most: no floor, door or window is there.
        var steps: [(west: Float, east: Float, south: Float, north: Float, over: Float)] = []
        /// How much of it is floodlit at most. The Butokuden's washed stone is
        /// one colour from its walls down to its buried base, half of it under
        /// the ground.
        var lit: Float = 0.12
        /// What the landmark beside it is not drawn for, metres east and north:
        /// the four old annexes west of the Prefectural Hall that hall leaves
        /// out (`Map3DTaichungPrefecturalHallTests`).
        var besides: [(east: Float, north: Float)] = []
        /// How far round it the real lines are laid, metres: San Tin has no two
        /// stations of one line within 2.5 km, Sheung Shui and Lok Ma Chau
        /// are within 6.
        var reach: Double = 2_500
        var id: String { landmark.id }
        var isInTaiwan: Bool { landmark.map == "taiwan" }
        var site: Sites.Site {
            Sites.Site(landmark: landmark, origin: (latitude, longitude), middle: .zero, triangles: (near, far), floor: 0)
        }
    }

    private static let taiFuTai = Place(landmark: Map3DHKTaiFuTaiMansion.registration, latitude: 22.499657787153833, longitude: 114.0764355980237,
                                        near: 5_970, far: 2_622, own: 1, buried: 0.45, footing: 0.4, reach: 6_000)
    private static let butokuden = Place(landmark: Map3DTaichungButokuden.registration, latitude: 24.1343697, longitude: 120.6740067,
                                         near: 5_972, far: 2_612, own: 3, buried: 1.5, footing: 1.5, lit: 0.3)
    private static let datun = Place(landmark: Map3DTaichungDatunDistrictOffice.registration, latitude: 24.1382458, longitude: 120.6768757,
                                     near: 5_990, far: 2_622, own: 4, buried: 2, footing: 2,
                                     besides: [(60.91, 63.14), (86.04, 20.91), (80.18, -8.25), (67.45, 1.63)])
    private static let places = [taiFuTai, butokuden, datun]

    /// Every triangle kept, near and far in one box, each where it was
    /// surveyed to the last digit.
    func testTheyStandAsSurveyed() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(landmark.latitude, place.latitude, id)
            XCTAssertEqual(landmark.longitude, place.longitude, id)
            for (full, faces) in [(true, place.near), (false, place.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    // The mansion's plan is 0.11 m off its origin.
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.12, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Every footing goes down into the drawn ground and every window is over
    /// it, wherever in a 64 m square the scene is laid from (in Hong Kong) or
    /// the game begins (in Taiwan, and on the whole island's map), and with
    /// the real lines laid.
    func testTheyStandOnTheGround() async throws {
        for place in Self.places {
            let landmark = place.landmark, half = landmark.size
            var feet: [SIMD3<Float>] = []
            for body in Self.bodies(place) {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 0.5) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 0.5) {
                        // What starts over the ground is a porch or an eave.
                        func lowest(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).min() }
                        guard let bottom = lowest(x, y), bottom < max(landmark.sink - 0.1, 0.01) else { continue }
                        // So is a ledge high on a wall that goes down to the foot beside it.
                        let beside: [(Float, Float)] = [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5), (0.35, 0.35), (0.35, -0.35), (-0.35, 0.35), (-0.35, -0.35)]
                        if bottom > 1, beside.contains(where: { (lowest(x + $0.0, y + $0.1) ?? 1) < 0.1 }) { continue }
                        feet.append([x, y, bottom])
                    }
                }
            }
            let panes = Set([true, false].flatMap { full in
                landmark.model(full: full).vertices.filter { $0.layer == LandmarkMesh.curtain }.map { SIMD3($0.x, $0.y, $0.z) }
            })
            XCTAssertEqual(panes.isEmpty, landmark.glass.isEmpty, place.id)
            var (low, bare, sill, foots, scenes) = (Float.infinity, SIMD3<Float>.zero, Float.infinity, Set<Float>(), 0)
            func look(_ scene: Scene, east: Float = 0, north: Float = 0) {
                let foot = scene.builder.steadyGround(x: -east, z: north) - landmark.sink
                foots.insert(foot)
                scenes += 1
                func over(_ spot: SIMD3<Float>) -> Float { scene.builder.steadyGround(x: spot.x - east, z: north - spot.y) - foot - spot.z }
                for spot in feet where over(spot) < low { (low, bare) = (over(spot), spot) }
                for spot in panes { sill = min(sill, -over(spot)) }
            }
            if place.isInTaiwan {
                for step in 0..<64 { look(try Self.lay(place, try Self.begun(place, east: Double(step % 8) * 8, north: Double(step / 8) * 8))) }
                look(try Self.lay(place, try Self.island()))
            } else {
                for step in 0..<16 {
                    let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                    look(try Self.lay(place, try Self.begun(place), east: east, north: north), east: Float(east), north: Float(north))
                }
            }
            look(try await Self.bought(place))
            print("DECISION-2589 \(place.id): \(feet.count) footings in \(scenes) scenes, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare)); its lowest pane \(sill) m over it")
            XCTAssertGreaterThan(feet.count, 200, place.id)
            XCTAssertGreaterThan(low, place.buried, "\(place.id): a footing in the air at \(bare)")
            XCTAssertGreaterThan(sill, 0, "\(place.id): a window under the ground")
        }
    }

    /// The ground as the map lays it, its lawns and parks too, the lines round
    /// them laid or not: under every floor, and no hole beside them.
    func testTheLaidGround() async throws {
        for place in Self.places {
            let half = place.landmark.size
            var scenes = [("as begun", try Self.scene(place)), ("bought", try await Self.bought(place))]
            if place.isInTaiwan {
                for (east, north) in [(24.0, 40.0), (48, 16)] { scenes.append(("from \(east), \(north)", try Self.lay(place, try Self.begun(place, east: east, north: north)))) }
            }
            for (name, scene) in scenes {
                var (builder, frame) = scene
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(place.id), "\(place.id) \(name)")
                let foot = Self.foot(place, builder)
                builder.nearMeshes = [:]
                builder.target = .near
                builder.addGround(water: false)
                builder.addTerraceBeds()
                _ = builder.addBaseMap(Map3DBaseMap(areas: try Self.map(place, scene).areas))
                let laid = Tops(Array(builder.nearMeshes.values).flatMap(Self.corners)
                    .filter { $0.contains { abs($0.x) < half.x / 2 + 80 && abs($0.z) < half.y / 2 + 80 } })
                for (body, level) in zip(Self.bodies(place), ["near", "far"]) {
                    var spots = 0, over = -Float.infinity, worst: (Float, Float) = (0, 0), holes: [(Float, Float)] = []
                    var stepped = [Float](repeating: -.infinity, count: place.steps.count)
                    for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: 0.9) {
                        for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: 0.9) {
                            let ground = laid.heights(x, -y).max().map { $0 - foot }
                            if var highest = body.crossings(x, y).map(\.height).max(), highest > place.footing + 0.02 {
                                spots += 1
                                // A spot on the very line of a wall may meet only its footing: what stands a hand's breadth beside it counts.
                                if let ground, ground - highest > -0.05 {
                                    let beside = [(0.05, 0), (-0.05, 0), (0, 0.05), (0, -0.05)].flatMap { (east: Float, north: Float) in body.crossings(x + east, y + north).map(\.height) }
                                    highest = max(highest, beside.max() ?? highest)
                                }
                                guard let ground else { continue }
                                if let step = place.steps.firstIndex(where: { $0.west < x && x < $0.east && $0.south < y && y < $0.north }) {
                                    stepped[step] = max(stepped[step], ground - highest)
                                } else if ground - highest > over { (over, worst) = (ground - highest, (x, y)) }
                            } else if ground == nil, body.crossings(x, y).isEmpty {
                                holes.append((x, y))
                            }
                        }
                    }
                    print("DECISION-2589 \(place.id) \(name) \(level): \(spots) spots, the laid ground \(over) m over its floors at \(worst), \(stepped) m over its steps; \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 120, place.id)
                    XCTAssertLessThan(over, -0.045, "\(place.id) \(name) \(level): the laid ground over its floor at \(worst)")
                    for (step, most) in zip(stepped, place.steps) { XCTAssertLessThan(step, most.over, "\(place.id) \(name) \(level): over its steps at \(most)") }
                    XCTAssertEqual(holes.count, 0, "\(place.id) \(name) \(level): no ground")
                }
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, every one
    /// each was told to leave stands, and none of those drawn has a corner in
    /// it: on the whole island's map too, where they are a little larger than
    /// the models.
    func testTheirNeighboursAreDrawn() throws {
        for place in Self.places {
            let landmark = place.landmark, body = Self.bodies(place)[0]
            let reach = max(hypot(landmark.size.x, landmark.size.y) / 2 + 40, (landmark.keeps.map { hypot($0.east, $0.north) }.max() ?? 0) + 20)
            var scenes = [("as begun", try Self.scene(place))]
            if place.isInTaiwan { scenes.append(("on the whole island", try Self.lay(place, try Self.island()))) }
            for (name, scene) in scenes {
                var (builder, frame) = scene
                let id = "\(place.id) \(name)"
                var bare = builder
                bare.target = .near
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(place.id))
                builder.target = .near
                let placed = Sites.triangles(builder), empty = Sites.triangles(bare)
                var gone: [[Map3DPoint]] = [], stays: [[Map3DPoint]] = []
                // The houses other landmarks stand for are not drawn either.
                let others = Map3DLandmarkRegistry.landmarks.filter { $0.map == landmark.map && $0.id != place.id }.flatMap { other in
                    let at = frame.worldPosition(ofLandmark: other.id, latitude: other.latitude, longitude: other.longitude)
                    let middle = builder.point(x: at.x, y: at.y, height: 0)
                    return other.replaces.map { Map3DPoint(middle.x + $0.east, 0, middle.z - $0.north) }
                } + place.besides.map { Map3DPoint($0.east, 0, -$0.north) }
                for building in Map3DFootprints(tiles: try Self.footprints(place), frame: frame, region: builder.region).buildings {
                    guard let outline = building.rings.first, outline.count >= 3 else { continue }
                    let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }, middle = Self.middle(ring)
                    guard hypot(middle.x, middle.z) < reach,
                          !others.contains(where: { Map3DScene.Builder.comes($0, within: 0.05, of: ring) }) else { continue }
                    var alone = builder, before = bare
                    alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                    before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                    // One the map leaves out of itself is none of its doing.
                    guard Sites.triangles(before) > empty else { continue }
                    if Sites.triangles(alone) > placed { stays.append(ring) } else { gone.append(ring) }
                }
                // A neighbour's corner may be a hand's breadth in it, no more.
                let within = stays.filter { ring in
                    ring.contains { corner in
                        [(0.3, 0), (-0.3, 0), (0, 0.3), (0, -0.3)].allSatisfy { (east: Float, south: Float) in
                            !body.crossings(corner.x + east, -(corner.z + south)).isEmpty
                        }
                    }
                }
                func holds(_ rings: [[Map3DPoint]], _ spot: (east: Float, north: Float)) -> Bool {
                    rings.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) }
                }
                print("DECISION-2589 \(id): not drawn \(gone.map { Self.middle($0) }.map { "(\($0.x), \(-$0.z))" }); \(stays.count) drawn within \(reach) m, \(within.count) with a corner over 0.3 m in it; drawn \(stays.map { Self.middle($0) }.map { "(\($0.x), \(-$0.z))" })")
                XCTAssertEqual(gone.count, place.own, "\(id): only its own are not drawn")
                for ring in gone {
                    let middle = Self.middle(ring)
                    XCTAssertTrue(abs(middle.x) < landmark.size.x / 2 && abs(middle.z) < landmark.size.y / 2, "\(id): a neighbour at \(middle) is not drawn")
                }
                XCTAssertGreaterThan(stays.count, landmark.keeps.count, id)
                XCTAssertEqual(within.count, 0, "\(id): a neighbour in it")
                for spot in landmark.keeps { XCTAssertTrue(holds(stays, spot), "\(id): the house at \(spot)") }
            }
        }
    }

    /// No street for cars, as wide as the map draws it, comes through any, and
    /// none of Hong Kong's footbridges, their stairs or the slopes' walls.
    func testTheStreetsAndFootbridgesAreClear() throws {
        for place in Self.places {
            let id = place.id, scene = try Self.scene(place), (builder, frame) = scene, foot = Self.foot(place, builder), bodies = Self.bodies(place)
            let map = try Self.map(place, scene)
            var near = 0, touching = Set<String>(), clear = Float.infinity
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < 150 else { continue }
                    near += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -15...15 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 15)
                            let over = (bodies.compactMap { $0.crossings(p.x, -p.z).map(\.height).min() }.min() ?? .infinity) - (builder.steadyGround(x: p.x, z: p.z) - foot)
                            clear = min(clear, over)
                            if over < 4.5 { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            XCTAssertGreaterThan(near, 3, id)
            XCTAssertEqual(touching, [], id)
            print("DECISION-2589 \(id): \(near) stretches of street round it, \(clear) m clear over them")
            guard !place.isInTaiwan else { continue }

            let heights = try XCTUnwrap(try Self.hongKong().heights), bridges = try XCTUnwrap(heights.footbridges)
            var walks = builder
            walks.nearMeshes = [:]
            walks.closeMeshes = [:]
            walks.addHongKongWalkways(footbridges: bridges, slopes: heights.slopes, frame: frame)
            // A slope's face lies on the ground, under its floors
            // (``testTheLaidGround``); what rises over that is a bridge or a wall.
            let drawn = (Array(walks.nearMeshes.values) + Array(walks.closeMeshes.values)).flatMap(Self.corners)
            let standing = drawn.filter { triangle in
                triangle.contains { $0.y > walks.steadyGround(x: $0.x, z: $0.z) + 0.5 }
            }
            // A triangle in it: one that has a point between its floor and
            // its roof there.
            let inside = standing.filter { triangle in
                let middle = (triangle[0] + triangle[1] + triangle[2]) * (1 / 3)
                return (triangle + [middle]).contains { corner in
                    let heights = bodies[0].crossings(corner.x, -corner.z).map { $0.height + foot }
                    return heights.contains { $0 > corner.y } && heights.contains { $0 < corner.y }
                }
            }
            print("DECISION-2589 \(id): \(drawn.count) triangles of footbridges and slopes, \(standing.count) over the ground, \(inside.count) in it")
            XCTAssertFalse(drawn.isEmpty, "\(id): footbridges and slopes")
            XCTAssertEqual(inside.count, 0, "\(id): a footbridge or a wall in it")
        }
    }

    /// No other landmark stands in any: their boxes' half diagonals together
    /// are less than how far apart they are, and where they are not (the
    /// Datun District Office beside the Prefectural Hall), their walls are.
    func testNoOtherLandmarkStandsInThem() throws {
        for place in Self.places {
            let frame = try Self.scene(place).frame, metre = Double(WorldCoordinate.unitsPerMetre)
            func middle(_ latitude: Double, _ longitude: Double) -> (x: Double, y: Double) { frame.worldPosition(latitude: latitude, longitude: longitude) }
            let at = middle(place.latitude, place.longitude), half = Double(hypot(place.landmark.size.x, place.landmark.size.y)) / 2
            var others = Map3DLandmarkRegistry.landmarks.filter { $0.map == place.landmark.map && $0.id != place.id }
                .map { (id: $0.id, at: middle($0.latitude, $0.longitude), half: Double(hypot($0.size.x, $0.size.y)) / 2) }
            if place.isInTaiwan {
                for other in Map3DTaipeiLandmark.allCases {
                    let reach = other.model(full: true).vertices.map { hypot($0.x, $0.y) }.max() ?? 0
                    others.append(("\(other)", middle(other.latitude, other.longitude), Double(reach)))
                }
            }
            var nearest = (id: "", apart: Double.infinity, gap: Double.infinity)
            for other in others {
                let apart = hypot(other.at.x - at.x, other.at.y - at.y) / metre, gap = apart - half - other.half
                if gap < nearest.gap { nearest = (other.id, apart, gap) }
            }
            print("DECISION-2589 \(place.id): nearest \(nearest.id), \(nearest.apart) m, \(nearest.gap) m between their boxes")
            guard nearest.gap <= 0 else { continue }
            XCTAssertEqual(others.filter { hypot($0.at.x - at.x, $0.at.y - at.y) / metre < half + $0.half }.map(\.id), [nearest.id], place.id)
            let other = try XCTUnwrap(Map3DLandmarkRegistry.registration(nearest.id)), there = middle(other.latitude, other.longitude)
            let offset = Map3DPoint(Float((there.x - at.x) / metre), 0, Float((there.y - at.y) / metre))
            let mine = Self.plan(place.landmark), its = Self.plan(other, at: offset)
            var apart = Float.infinity
            for (edges, corners) in [(mine.edges, its.corners), (its.edges, mine.corners)] {
                for corner in corners {
                    for (from, to) in edges { apart = min(apart, Map3DScene.Builder.distance(corner, from, to)) }
                }
            }
            print("DECISION-2589 \(place.id): \(apart) m between its walls and \(nearest.id)'s")
            XCTAssertGreaterThan(apart, 30, "\(place.id): \(nearest.id)")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for place in Self.places {
            let (builder, _) = try Self.scene(place)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(place.site), cityTiles: [], heights: try Self.ground(place).heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let standing = props.filter { !Self.bodies(place)[0].crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2589 \(place.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(place.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(place.id): nothing round it")
        }
    }

    /// With the real lines round them laid each still stands, on the same
    /// foot, no track in it.
    func testBesideTheLinesLaid() async throws {
        for place in Self.places {
            var (after, frame) = try await Self.bought(place)
            let before = Self.foot(place, try Self.scene(place).builder), foot = Self.foot(place, after), lines = after.state.track.trackLines
            var nearest: [String: Float] = [:]
            for line in lines {
                for (a, b) in zip(line.points, line.points.dropFirst()) {
                    nearest["\(line.kind)"] = min(nearest["\(line.kind)"] ?? .infinity, Map3DScene.Builder.distance(.zero, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)))
                }
            }
            print("DECISION-2589 \(place.id) bought: its foot \(foot) (\(before) before), the nearest track \(nearest)")
            XCTAssertEqual(foot, before, accuracy: 0.05, "\(place.id): its foot moved")
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(place.id), "\(place.id): gone with the lines laid")
            for line in lines where line.kind != .tunnel {
                XCTAssertTrue(line.points.allSatisfy { Self.bodies(place)[0].crossings($0.x, -$0.z).isEmpty }, "\(place.id): a track in it")
            }
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for place in Self.places {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Self.scene(place)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(place.id), stands, "\(place.id) \(kind)")
            }
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for place in Self.places {
            let landmark = place.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(place.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                func painted(_ slots: Set<Int>) -> Set<UInt32> { Set(slots.map { landmark.palette[$0] }) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), painted(landmark.floodlit), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), painted(landmark.glass), name)
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2589 \(name): floodlit \(lit), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
                XCTAssertGreaterThan(lit, 0, name)
                // Only what draws its shape, never the whole of it.
                XCTAssertLessThan(lit, place.lit, name)
            }
        }
    }

    // MARK: - Made once, let go at the end

    private static var solids: [String: [Solid]] = [:]
    private static var hongKongWorld: GameWorld?, islandWorld: GameWorld?
    private static var laid: [String: Task<GameWorld, Error>] = [:]
    private static var scenes: [String: Scene] = [:]
    private static var taiwan: (water: WaterGrid, footprints: FootprintTiles)?

    override class func tearDown() {
        MainActor.assumeIsolated {
            (hongKongWorld, islandWorld, taiwan, laid) = (nil, nil, nil, [:])
            solids = [:]
            scenes = [:]
        }
        super.tearDown()
    }

    /// Its near and far models.
    private static func bodies(_ place: Place) -> [Solid] {
        if let made = solids[place.id] { return made }
        let made = [true, false].map { Solid(place.landmark.model(full: $0)) }
        solids[place.id] = made
        return made
    }

    private static func hongKong() throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["hongkong"]).get()
    }

    /// Taiwan's water and real buildings, as the app holds them.
    private static func taiwanFiles() throws -> (water: WaterGrid, footprints: FootprintTiles) {
        if let taiwan { return taiwan }
        func file(_ path: String) throws -> Data { try Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources").appendingPathComponent(path), options: .alwaysMapped) }
        let made = (water: try WaterGrid(data: file("RealWorld/taiwan_water.json")),
                    footprints: try FootprintTiles(data: file("BaseMap/taiwan_buildings.pmtiles"), cities: []))
        taiwan = made
        return made
    }

    private static func ground(_ place: Place) throws -> (heights: HeightGrid?, water: WaterGrid?) {
        guard place.isInTaiwan else {
            let ground = try hongKong()
            return (ground.heights, ground.water)
        }
        return (try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), try taiwanFiles().water)
    }

    private static func footprints(_ place: Place) throws -> FootprintTiles {
        guard !place.isInTaiwan else { return try taiwanFiles().footprints }
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let files = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    /// The real map round one, its service roads cut off at the surveyed
    /// places as the scene draws it.
    private static func map(_ place: Place, _ scene: Scene) throws -> Map3DBaseMap {
        let (builder, frame) = scene
        return Map3DBaseMap(tiles: try Sites.baseMap(place.site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            .cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
    }

    /// Hong Kong as the game begins, or a game begun in Taiwan so far east and
    /// north of the landmark.
    private static func begun(_ place: Place, east: Double = 0, north: Double = 0) throws -> GameWorld {
        if place.isInTaiwan {
            let degree = 111_319.49, water = try taiwanFiles().water
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude + north / degree,
                                                 longitudeDegrees: place.longitude + east / (degree * cos(place.latitude * .pi / 180))))
            let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
            var world = GameWorld.newGame(anchor: anchor, land: [], water: water.cells(frame: start, bounds: GameWorld.newGameBounds))
            try world.mapGround()
            return world
        }
        if let hongKongWorld { return hongKongWorld }
        var made = GameWorld.newOverseasGame(try hongKong())
        try made.mapGround()
        hongKongWorld = made
        return made
    }

    /// The whole island's map, whose metres are a little longer in Taichung.
    private static func island() throws -> GameWorld {
        if let islandWorld { return islandWorld }
        var made = GameWorld.newWholeTaiwanGame()
        try made.mapGround()
        islandWorld = made
        return made
    }

    /// The game with the real lines laid within ``Place/reach`` of one, and the scene
    /// round it.
    private static func bought(_ place: Place) async throws -> Scene {
        if let scene = scenes["bought \(place.id)"] { return scene }
        let task = laid[place.id] ?? Task { @MainActor () throws -> GameWorld in
            var world = try begun(place)
            world.setUnlimitedFunds(true)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = place.isInTaiwan ? try TRADemoTests.railways() : try HongKongRailwaysTests.railways()
            if !place.isInTaiwan { session.population = try hongKong().population }
            (session.heights, session.water) = try ground(place)
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = place.reach * Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
            XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            return session.world
        }
        laid[place.id] = task
        let scene = try lay(place, try await task.value)
        scenes["bought \(place.id)"] = scene
        return scene
    }

    private static func scene(_ place: Place) throws -> Scene {
        if let scene = scenes[place.id] { return scene }
        let scene = try lay(place, try begun(place))
        scenes[place.id] = scene
        return scene
    }

    /// The scene round one, the ground as the map draws it, its middle so far
    /// east and north of the landmark.
    private static func lay(_ place: Place, _ world: GameWorld, east: Double = 0, north: Double = 0) throws -> Scene {
        let (heights, water) = try ground(place), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let metre = Double(WorldCoordinate.unitsPerMetre), half = 400 * metre
        var at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        // The world's y runs south.
        (at.x, at.y) = (at.x + east * metre, at.y - north * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: heights)
        builder.state.water.grid = water
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        builder.populateTrackLinesForClearance(snapshot)
        return (builder, frame)
    }

    private static func foot(_ place: Place, _ builder: Map3DScene.Builder) -> Float {
        max(builder.steadyGround(x: 0, z: 0), place.landmark.baseHeight) - place.landmark.sink
    }

    private static func middle(_ ring: [Map3DPoint]) -> Map3DPoint {
        ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
    }

    /// Every edge and corner of a landmark's near and far models seen from
    /// above, once each, to the decimetre, its middle at `origin`.
    private static func plan(_ landmark: Map3DLandmarkRegistration, at origin: Map3DPoint = .zero) -> (edges: [(Map3DPoint, Map3DPoint)], corners: [Map3DPoint]) {
        var edges = Set<[SIMD2<Int32>]>()
        for model in [landmark.model(full: true), landmark.model(full: false)] {
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    .map { SIMD2(Int32(($0.x * 10).rounded()), Int32((-$0.y * 10).rounded())) }
                for k in 0..<3 {
                    let (a, b) = (corners[k], corners[(k + 1) % 3])
                    if a != b { edges.insert((a.x, a.y) < (b.x, b.y) ? [a, b] : [b, a]) }
                }
            }
        }
        func point(_ spot: SIMD2<Int32>) -> Map3DPoint { origin + Map3DPoint(Float(spot.x) / 10, 0, Float(spot.y) / 10) }
        return (edges.map { (point($0[0]), point($0[1])) }, Set(edges.joined()).map(point))
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
