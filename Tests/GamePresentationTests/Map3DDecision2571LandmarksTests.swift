import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2571: the Tang Chung Ling Ancestral Hall in Fanling, Kau Yan
/// Church and King's College in Sai Ying Pun, Maryknoll Convent School in
/// Kowloon Tong and the Tin Hau Temple in Causeway Bay, from the author's own
/// models: where they were surveyed; the ground over none of their floors and
/// no footing in the air, the real lines round them laid too; clear of the
/// streets and of Hong Kong's footbridges; of the real buildings only their
/// own not drawn again, no tree or lamp of the map's in them; the hill round
/// those with courts cut into it as it was, and no other landmark in any;
/// their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
///
/// The worlds and scenes are made once, read by every test and let go when
/// the class is done; a test that changes one changes its own copy.
@MainActor
final class Map3DDecision2571LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops
    private typealias Scene = (builder: Map3DScene.Builder, frame: RealWorldFrame)

    private struct Place {
        let site: Sites.Site
        /// Its foot over the datum, how deep its shallowest footing is in the
        /// drawn ground at least, and the real buildings that are its own.
        let foot: ClosedRange<Float>, buried: Float, own: Int
        /// Where the hillside runs over its outermost steps and the foot of
        /// its grass banks, metres west, east, south and north of its middle, and
        /// by how much at most: no floor, door or window is there.
        let steps: [(west: Float, east: Float, south: Float, north: Float, over: Float)]
        /// How far over a street what stands over it is at least: less over
        /// the convent school's own drive, under its arch.
        let clearance: Float
        /// The top of its concrete footing over its foot, no floor of it.
        let footing: Float
        /// How far it goes down with its hill when the lines round it are
        /// laid: a track in the open beside the college gives the ground of
        /// its cells back to the world, which no surveyed ground may hold.
        let drop: Float
        var landmark: Map3DLandmarkRegistration { site.landmark }
        var id: String { landmark.id }

        /// `middle`: the middle of its plan from the model's own origin, metres
        /// east and north, where it is registered.
        init(_ landmark: Map3DLandmarkRegistration, _ origin: (latitude: Double, longitude: Double), middle: SIMD2<Float> = .zero,
             _ faces: (near: Int, far: Int), foot: Float, buried: Float, own: Int,
             steps: [(west: Float, east: Float, south: Float, north: Float, over: Float)] = [], clearance: Float = 4.5,
             footing: Float, drop: Float = 0) {
            site = Sites.Site(landmark: landmark, origin: origin, middle: middle, triangles: faces, floor: 0)
            (self.foot, self.buried, self.own, self.steps) = (foot - drop - 0.02...foot + 0.02, buried, own, steps)
            (self.clearance, self.footing, self.drop) = (clearance, footing, drop)
        }
    }

    private static let hall = Place(Map3DHKTangChungLingHall.registration, (22.49767678720665, 114.15280619089074), (5_500, 2_412),
                                    foot: 22.323, buried: 0.7, own: 2, footing: 0.4)
    private static let kauYan = Place(Map3DHKKauYanChurch.registration, (22.285453560634142, 114.14085664028642), (5_496, 2_416),
                                      foot: 30.409, buried: 1.3, own: 1, steps: [(-6.5, 6.5, -23, -20, 1.5)], footing: 0.5)
    private static let maryknoll = Place(Map3DHKMaryknollConventSchool.registration, (22.327494199708955, 114.17917034470283), middle: [1.12, -0.08],
                                         (8_496, 3_730), foot: 13.404, buried: 0.9, own: 2,
                                         steps: [(-38.7, 5.5, -38.9, -35.9, 1), (-51, -44.3, -38.5, 9.5, 0.6), (-39.5, -36, -6.6, -6.2, 0.5)],
                                         clearance: 3.25, footing: 0.5)
    private static let kings = Place(Map3DHKKingsCollege.registration, (22.284203460481134, 114.14052494417908), middle: [-25.21, 30.01],
                                     (7_972, 3_484), foot: 38.235, buried: 4.8, own: 3, steps: [(21, 30, -33, -25, 0.2)], footing: 1.72, drop: 2.07)
    private static let tinHau = Place(Map3DHKTinHauTempleCausewayBay.registration, (22.282207869829094, 114.19270712914287), middle: [0.68, -0.32],
                                      (5_490, 2_414), foot: 11.477, buried: 1.1, own: 1,
                                      steps: [(-11.5, -10.9, -5.1, -4.5, 0.3), (-8.8, -7.3, 8.4, 9.9, 1.05)], footing: 0.4)
    private static let places = [hall, kauYan, maryknoll, kings, tinHau]

    /// Every triangle kept, near and far in one box, each where it was
    /// surveyed.
    func testTheyStandAsSurveyed() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id, (builder, frame) = try Self.scene(place)
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            let at = frame.worldPosition(latitude: place.site.origin.latitude, longitude: place.site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -place.site.middle.x, accuracy: 0.01, "\(id): east")
            XCTAssertEqual(-origin.z, -place.site.middle.y, accuracy: 0.01, "\(id): north")
            for (full, faces) in [(true, place.site.triangles.near), (false, place.site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.1, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Every footing goes down into the drawn ground, wherever in a 64 m
    /// square the scene is laid from, and with the real lines laid.
    func testNoFootingShows() async throws {
        for place in Self.places {
            let landmark = place.landmark, half = landmark.size
            var feet: [(x: Float, y: Float, bottom: Float)] = []
            for body in Self.bodies(place) {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 0.5) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 0.5) {
                        // What starts over the ground is a porch or an eave.
                        func lowest(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).min() }
                        guard let bottom = lowest(x, y), bottom < max(landmark.sink - 0.1, 0.01) else { continue }
                        // So is a ledge high on a wall that goes down to the foot beside it.
                        let beside: [(Float, Float)] = [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5), (0.35, 0.35), (0.35, -0.35), (-0.35, 0.35), (-0.35, -0.35)]
                        if bottom > 1, beside.contains(where: { (lowest(x + $0.0, y + $0.1) ?? 1) < 0.1 }) { continue }
                        feet.append((x, y, bottom))
                    }
                }
            }
            var low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            func look(_ scene: Scene, east: Float, north: Float) {
                let foot = scene.builder.steadyGround(x: -east, z: north) - landmark.sink
                foots.insert(foot)
                for spot in feet {
                    let under = scene.builder.steadyGround(x: spot.x - east, z: north - spot.y) - foot - spot.bottom
                    if under < low { (low, bare) = (under, (spot.x, spot.y)) }
                }
            }
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                look(try Self.lay(place, try Self.begun(), east: east, north: north), east: Float(east), north: Float(north))
            }
            look(try await Self.bought(place), east: 0, north: 0)
            print("DECISION-2571 \(place.id): \(feet.count) footings in 17 scenes, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
            XCTAssertGreaterThan(feet.count, 200, place.id)
            XCTAssertGreaterThan(low, place.buried, "\(place.id): a footing in the air at \(bare)")
            for foot in foots { XCTAssertTrue(place.foot.contains(foot), "\(place.id): its foot at \(foot)") }
        }
    }

    /// The ground as the map lays it, its lawns and parks too, the lines round
    /// them laid or not: under every floor, and no hole beside them.
    func testTheLaidGround() async throws {
        for place in Self.places {
            let half = place.landmark.size
            for (name, scene) in [("as begun", try Self.scene(place)), ("bought", try await Self.bought(place))] {
                var (builder, frame) = scene
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(place.id), "\(place.id) \(name)")
                let foot = Self.foot(place, builder)
                builder.nearMeshes = [:]
                builder.target = .near
                builder.addGround(water: false)
                builder.addTerraceBeds()
                let cover = try Self.map(place, scene)
                _ = builder.addBaseMap(Map3DBaseMap(areas: cover.areas))
                // Courts are paved where their hillside is cut.
                let yards = builder.state.terraces.walls[place.id].map { [$0] } ?? []
                let laid = Tops((Array(builder.nearMeshes.values) + yards).flatMap(Self.corners)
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
                    print("DECISION-2571 \(place.id) \(name) \(level): \(spots) spots, the laid ground \(over) m over its floors at \(worst), \(stepped) m over its steps; \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 120, place.id)
                    // The college's court is paved 5 cm under its floor.
                    XCTAssertLessThan(over, -0.045, "\(place.id) \(name) \(level): the laid ground over its floor at \(worst)")
                    for (step, most) in zip(stepped, place.steps) { XCTAssertLessThan(step, most.over, "\(place.id) \(name) \(level): over its steps at \(most)") }
                    XCTAssertEqual(holes.count, 0, "\(place.id) \(name) \(level): no ground")
                }
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, every one
    /// each was told to leave stands, and none of those drawn has a corner in
    /// it.
    func testTheirNeighboursAreDrawn() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
            var (builder, frame) = try Self.scene(place)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            let placed = Sites.triangles(builder), empty = Sites.triangles(bare), body = Self.bodies(place)[0]
            var gone: [[Map3DPoint]] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: try Self.tiles(), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }, middle = Self.middle(ring)
                guard hypot(middle.x, middle.z) < reach else { continue }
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
            print("DECISION-2571 \(id): not drawn \(gone.map { Self.middle($0) }.map { "(\($0.x), \(-$0.z))" }); \(stays.count) drawn within \(reach) m, \(within.count) with a corner over 0.3 m in it")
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
                            if over < place.clearance { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            XCTAssertGreaterThan(near, 3, id)
            XCTAssertEqual(touching, [], id)

            let heights = try XCTUnwrap(try Self.ground().heights), bridges = try XCTUnwrap(heights.footbridges)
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
            let closest = standing.flatMap { $0 }.map { hypot($0.x, $0.z) }.min() ?? .infinity
            // A triangle in it: one that has a point between its floor and
            // its roof there.
            let inside = standing.filter { triangle in
                let middle = (triangle[0] + triangle[1] + triangle[2]) * (1 / 3)
                return (triangle + [middle]).contains { corner in
                    let heights = bodies[0].crossings(corner.x, -corner.z).map { $0.height + foot }
                    return heights.contains { $0 > corner.y } && heights.contains { $0 < corner.y }
                }
            }
            print("DECISION-2571 \(id): \(near) stretches of street round it, \(clear) m clear over them; \(drawn.count) triangles of footbridges and slopes, \(standing.count) over the ground, the nearest corner \(closest) m from its middle, \(inside.count) in it")
            XCTAssertFalse(drawn.isEmpty, "\(id): footbridges and slopes")
            XCTAssertEqual(inside.count, 0, "\(id): a footbridge or a wall in it")
        }
    }

    /// The places keep every digit they were surveyed with: the church is
    /// 0.42 m from the school beside it. The other three moved with their
    /// models, to the middles of their plans (``testTheyStandAsSurveyed``).
    func testTheirPlacesKeepEveryDigit() {
        for place in Self.places where place.site.middle == .zero {
            XCTAssertEqual(place.landmark.latitude, place.site.origin.latitude, place.id)
            XCTAssertEqual(place.landmark.longitude, place.site.origin.longitude, place.id)
        }
        XCTAssertEqual(Self.places.filter { $0.site.middle == .zero }.map(\.id), [Self.hall.id, Self.kauYan.id])
    }

    /// None of them levels any ground, and the hill round those with courts
    /// cut into it is drawn as it was everywhere else: no street and no house
    /// round them rises or falls.
    func testTheGroundRoundThemStays() throws {
        func laid(_ builder: Map3DScene.Builder) -> Tops {
            var builder = builder
            builder.nearMeshes = [:]
            builder.target = .near
            builder.addGround(water: false)
            return Tops(Array(builder.nearMeshes.values).flatMap(Self.corners).filter { $0.contains { abs($0.x) < 160 && abs($0.z) < 160 } })
        }
        for place in Self.places {
            let ground = Map3DSurveyedGrounds.grounds.first { $0.id == place.id }, courts = place.landmark.terraces
            XCTAssertNil(ground?.level, place.id)
            XCTAssertEqual(courts.isEmpty, place.id == Self.maryknoll.id, place.id)
            guard !courts.isEmpty else { continue }
            let (builder, _) = try Self.scene(place)
            var uncut = builder
            uncut.state.terraces = .init()
            let cut = laid(builder), whole = laid(uncut)
            // The college's own courts are cut beside the church.
            let frame = try Self.scene(place).frame, metre = Double(WorldCoordinate.unitsPerMetre)
            func middle(_ landmark: Map3DLandmarkRegistration) -> (x: Double, y: Double) { frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude) }
            let at = middle(place.landmark)
            let others = Self.places.filter { $0.id != place.id }.map { other in
                let to = middle(other.landmark), half = other.landmark.size
                return (east: Float((to.x - at.x) / metre), north: Float((at.y - to.y) / metre), x: half.x / 2 + 1, y: half.y / 2 + 1)
            }
            var spots = 0, moved: Float = 0, inTheCourts = 0
            for x in stride(from: Float(-150.3), to: 150, by: 1.7) {
                for y in stride(from: Float(-150.3), to: 150, by: 1.7) {
                    if others.contains(where: { abs(x - $0.east) < $0.x && abs(y - $0.north) < $0.y }) { continue }
                    XCTAssertEqual(builder.steadyGround(x: x, z: -y), uncut.steadyGround(x: x, z: -y), "\(place.id): the ground at \(x), \(y)")
                    let around = [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)].map { (east: Float, north: Float) in (x + east, y + north) }
                    if courts.contains(where: { court in around.contains { court.holds(x: $0.0, y: $0.1) } }) { inTheCourts += 1; continue }
                    guard let before = whole.heights(x, -y).max() else { continue }
                    let after = try XCTUnwrap(cut.heights(x, -y).max(), "\(place.id): no ground at \(x), \(y)")
                    spots += 1
                    moved = max(moved, abs(after - before))
                }
            }
            print("DECISION-2571 \(place.id): \(spots) spots of ground within 150 m, \(inTheCourts) by its courts; the rest moved \(moved) m")
            XCTAssertGreaterThan(spots, 20_000, place.id)
            XCTAssertGreaterThan(inTheCourts, 5, place.id)
            XCTAssertLessThan(moved, 0.01, place.id)
        }
    }

    /// No other landmark stands in any: their boxes' half diagonals together
    /// are less than how far apart they are.
    func testNoOtherLandmarkStandsInThem() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: try Self.begun())), metre = Double(WorldCoordinate.unitsPerMetre)
        func middle(_ landmark: Map3DLandmarkRegistration) -> (x: Double, y: Double) {
            frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        }
        for place in Self.places {
            let at = middle(place.landmark), half = Double(hypot(place.landmark.size.x, place.landmark.size.y)) / 2
            var nearest = (id: "", apart: Double.infinity, gap: Double.infinity)
            for other in Map3DLandmarkRegistry.landmarks where other.map == "hongkong" && other.id != place.id {
                let to = middle(other), apart = hypot(to.x - at.x, to.y - at.y) / metre
                let gap = apart - half - Double(hypot(other.size.x, other.size.y)) / 2
                if gap < nearest.gap { nearest = (other.id, apart, gap) }
            }
            print("DECISION-2571 \(place.id): nearest \(nearest.id), \(nearest.apart) m, \(nearest.gap) m between their boxes")
            XCTAssertGreaterThan(nearest.gap, 0, "\(place.id): \(nearest.id)")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for place in Self.places {
            let (builder, _) = try Self.scene(place)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(place.site), cityTiles: [], heights: try Self.ground().heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let standing = props.filter { !Self.bodies(place)[0].crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2571 \(place.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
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
            print("DECISION-2571 \(place.id) bought: its foot \(foot) (\(before) before), the nearest track \(nearest)")
            XCTAssertEqual(foot, before - place.drop, accuracy: place.drop > 0 ? 0.02 : 0.001, "\(place.id): its foot moved")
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
                print("DECISION-2571 \(name): floodlit \(lit), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
                // The convent school has no line of its own to light: its windows are.
                if landmark.floodlit.isEmpty {
                    XCTAssertEqual(place.id, Self.maryknoll.id)
                    XCTAssertGreaterThan(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain), 0, name)
                } else {
                    XCTAssertGreaterThan(lit, 0, name)
                }
                XCTAssertLessThan(lit, 0.2, name)
            }
        }
    }

    // MARK: - Made once, let go at the end

    private static var solids: [String: [Solid]] = [:]
    private static var world: GameWorld?
    private static var laid: [String: Task<GameWorld, Error>] = [:]
    private static var scenes: [String: Scene] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            (world, laid) = (nil, [:])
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

    private static func ground() throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["hongkong"]).get()
    }

    private static func tiles() throws -> FootprintTiles {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let files = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    /// The real map round one, its service roads cut off at the surveyed
    /// places as the scene draws it, or as it is mapped.
    private static func map(_ place: Place, _ scene: Scene, cut: Bool = true) throws -> Map3DBaseMap {
        let (builder, frame) = scene
        let map = Map3DBaseMap(tiles: try Sites.baseMap(place.site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        return cut ? map.cuttingServiceRoads(at: builder.surveyedPaths(frame: frame)) : map
    }

    /// Hong Kong as the game begins.
    private static func begun() throws -> GameWorld {
        if let world { return world }
        var made = GameWorld.newOverseasGame(try ground())
        try made.mapGround()
        world = made
        return made
    }

    /// Hong Kong with the real lines laid within 2.5 km of one (the church and
    /// the college, 124 m apart, share theirs), and the scene round it.
    private static func bought(_ place: Place) async throws -> Scene {
        if let scene = scenes["bought \(place.id)"] { return scene }
        let district = place.id == kings.id ? kauYan : place
        let task = laid[district.id] ?? Task { @MainActor () throws -> GameWorld in
            let ground = try ground()
            var world = try begun()
            world.setUnlimitedFunds(true)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try HongKongRailwaysTests.railways()
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = (place.id == hall.id ? 5_000 : 2_500) * Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: district.landmark.latitude, longitude: district.landmark.longitude)
            let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
            XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            return session.world
        }
        laid[district.id] = task
        let scene = try lay(place, try await task.value)
        scenes["bought \(place.id)"] = scene
        return scene
    }

    private static func scene(_ place: Place) throws -> Scene {
        if let scene = scenes[place.id] { return scene }
        let scene = try lay(place, try begun())
        scenes[place.id] = scene
        return scene
    }

    /// The scene round one, the ground as the map draws it, its middle so far
    /// east and north of the landmark.
    private static func lay(_ place: Place, _ world: GameWorld, east: Double = 0, north: Double = 0) throws -> Scene {
        try lay(place.landmark, world, east: east, north: north)
    }

    private static func lay(_ landmark: Map3DLandmarkRegistration, _ world: GameWorld, east: Double = 0, north: Double = 0) throws -> Scene {
        let ground = try ground(), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let metre = Double(WorldCoordinate.unitsPerMetre), half = 400 * metre
        var at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        // The world's y runs south.
        (at.x, at.y) = (at.x + east * metre, at.y - north * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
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

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
