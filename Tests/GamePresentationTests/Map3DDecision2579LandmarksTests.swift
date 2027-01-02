import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2579: University Hall at Pok Fu Lam and the former Marine Police
/// Headquarters at Tsim Sha Tsui, from the author's own models: where they were
/// surveyed; the ground over none of their floors and no footing in the air, the
/// real lines round them laid too; clear of the streets; of the real buildings
/// only their own not drawn again, no tree or lamp of the map's in them; the hill
/// round them as it was, and no other landmark in either; their light after
/// dark; and what they clear out of Hong Kong's slopes and footbridges
/// (``Map3DHongKongClearing``): that and no more, each cut closed by its walls,
/// and nothing where they do not stand.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
///
/// The worlds and scenes are made once, read by every test and let go when
/// the class is done; a test that changes one changes its own copy.
@MainActor
final class Map3DDecision2579LandmarksTests: XCTestCase {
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
        /// How far over a street what stands over it is at least.
        let clearance: Float
        /// The top of its stone base over its foot, no floor of it: the
        /// hillside runs over it, and the lodge before the hall stands on it.
        let footing: Float
        /// How far it goes down with its hill when the lines round it are
        /// laid, where a track in the open gives the ground of its cells back.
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

    private static let hall = Place(Map3DHKUniversityHall.registration, (22.263530200871063, 114.13525349861705), middle: SIMD2(-2.435, -0.49), (5_994, 2_598),
                                    foot: 150.87, buried: 4, own: 1, footing: 9.7)
    private static let police = Place(Map3DHKOldMarinePoliceHQ.registration, (22.295262641609522, 114.16994101050057), (9_998, 4_490),
                                      foot: 3.145, buried: 0.15, own: 8, footing: 1.2, drop: 0.077)
    private static let places = [hall, police]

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
            print("DECISION-2579 \(place.id): \(feet.count) footings in 17 scenes, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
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
                            var ground = laid.heights(x, -y).max().map { $0 - foot }
                            if var highest = body.crossings(x, y).map(\.height).max(), highest > place.footing + 0.02 {
                                spots += 1
                                // A spot on the very line of a wall may meet only its footing: what stands a hand's breadth beside it counts.
                                if let ground, ground - highest > -0.05 {
                                    let beside = [(0.05, 0), (-0.05, 0), (0, 0.05), (0, -0.05)].flatMap { (east: Float, north: Float) in body.crossings(x + east, y + north).map(\.height) }
                                    highest = max(highest, beside.max() ?? highest)
                                }
                                // So may one on the very edge of a court: its floor and the cut's edge are one line.
                                if let whole = ground, whole - highest > -0.05 {
                                    ground = [(0.05, 0), (-0.05, 0), (0, 0.05), (0, -0.05)].compactMap { (east: Float, north: Float) in laid.heights(x + east, -(y + north)).max() }.map { $0 - foot }.min() ?? whole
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
                    print("DECISION-2579 \(place.id) \(name) \(level): \(spots) spots, the laid ground \(over) m over its floors at \(worst), \(stepped) m over its steps; \(holes.count) holes \(holes.prefix(4))")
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
            // What another landmark beside it stands for is none of its own.
            let others = Map3DLandmarkRegistry.landmarks.filter { $0.map == "hongkong" && $0.id != id }.map { other in
                let at = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
                return (middle: builder.point(x: at.x, y: at.y, height: 0), size: other.size)
            }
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
                if Sites.triangles(alone) > placed {
                    stays.append(ring)
                } else if !others.contains(where: { abs(middle.x - $0.middle.x) < $0.size.x / 2 && abs(middle.z - $0.middle.z) < $0.size.y / 2 }) {
                    gone.append(ring)
                }
            }
            // A neighbour's corner may be a hand's breadth in it, no more.
            let within = stays.filter { ring in
                ring.contains { corner in
                    [(0.3, 0), (-0.3, 0), (0, 0.3), (0, -0.3)].allSatisfy { (east: Float, south: Float) in
                        body.crossings(corner.x + east, -(corner.z + south)).contains { $0.height > place.footing }
                    }
                }
            }
            func holds(_ rings: [[Map3DPoint]], _ spot: (east: Float, north: Float)) -> Bool {
                rings.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) }
            }
            print("DECISION-2579 \(id): not drawn \(gone.map { Self.middle($0) }.map { "(\($0.x), \(-$0.z))" }); \(stays.count) drawn within \(reach) m, \(within.count) with a corner over 0.3 m in it")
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
            print("DECISION-2579 \(id): \(near) stretches of street round it, \(clear) m clear over them; \(drawn.count) triangles of footbridges and slopes, \(standing.count) over the ground, the nearest corner \(closest) m from its middle, \(inside.count) in it")
            XCTAssertFalse(drawn.isEmpty, "\(id): footbridges and slopes")
            XCTAssertEqual(inside.count, 0, "\(id): a footbridge or a wall in it")
        }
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
            XCTAssertEqual(courts.isEmpty, place.id == Self.police.id, place.id)
            guard !courts.isEmpty else { continue }
            let (builder, _) = try Self.scene(place)
            var uncut = builder
            uncut.state.terraces = .init()
            let cut = laid(builder), whole = laid(uncut)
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
            print("DECISION-2579 \(place.id): \(spots) spots of ground within 150 m, \(inTheCourts) by its courts; the rest moved \(moved) m")
            XCTAssertGreaterThan(spots, 20_000, place.id)
            XCTAssertGreaterThan(inTheCourts, 5, place.id)
            XCTAssertLessThan(moved, 0.01, place.id)
        }
    }

    /// No other landmark stands in any: their boxes lie apart, east to west or
    /// north to south.
    func testNoOtherLandmarkStandsInThem() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: try Self.begun())), metre = Double(WorldCoordinate.unitsPerMetre)
        func middle(_ landmark: Map3DLandmarkRegistration) -> (x: Double, y: Double) {
            frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        }
        for place in Self.places {
            let at = middle(place.landmark), size = place.landmark.size
            var nearest = (id: "", apart: Double.infinity, gap: Double.infinity)
            for other in Map3DLandmarkRegistry.landmarks where other.map == "hongkong" && other.id != place.id {
                let to = middle(other), east = abs(to.x - at.x) / metre, north = abs(to.y - at.y) / metre
                let gap = max(east - Double(size.x + other.size.x) / 2, north - Double(size.y + other.size.y) / 2)
                if gap < nearest.gap { nearest = (other.id, hypot(east, north), gap) }
            }
            print("DECISION-2579 \(place.id): nearest \(nearest.id), \(nearest.apart) m, \(nearest.gap) m between their boxes")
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
            print("DECISION-2579 \(place.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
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
            print("DECISION-2579 \(place.id) bought: its foot \(foot) (\(before) before), the nearest track \(nearest)")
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
                print("DECISION-2579 \(name): floodlit \(lit), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
                XCTAssertGreaterThan(lit, 0, name)
                XCTAssertLessThan(lit, 0.2, name)
            }
        }
    }

    // MARK: - What they clear out of the slopes and footbridges

    /// The files the numbers of the slopes and bridges are of: with another
    /// edition every one of them is looked up again.
    func testTheFilesAreTheOnesTheNumbersAreOf() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        for (name, hash) in [("slopes", "ad304315fbd0bbb609512809fa7e557a80e00bc0d131f2ee4220b092ca3c27b7"),
                             ("footbridges", "39086547caa8f0520df377328155cd25f221e1243053af4f8fa0ccb144760c95")] {
            XCTAssertEqual(PrivateMapPack.hex(TaiwanOverlayCrypto.sha256([UInt8](try pack.file(name, "dat")))), hash,
                           "\(name).dat is another edition: look the numbers in Map3DHongKongClearing.all up again")
        }
        let heights = try XCTUnwrap(try Self.ground().heights), slopes = try XCTUnwrap(heights.slopes), bridges = try XCTUnwrap(heights.footbridges)
        XCTAssertEqual(Set(Map3DHongKongClearing.all.keys), Set(Self.places.map(\.id)))
        XCTAssertEqual(Map3DHKOldMarinePoliceHQ.clearing.slopes.map(\.face), [28_113, 28_199, 28_208, 28_259])
        XCTAssertEqual(Map3DHKOldMarinePoliceHQ.clearing.bridges.map(\.number), [759])
        XCTAssertEqual(Map3DHKUniversityHall.clearing.slopes.map(\.face), [19_474])
        XCTAssertTrue(Map3DHKUniversityHall.clearing.bridges.isEmpty)
        for (id, clearing) in Map3DHongKongClearing.all {
            for slope in clearing.slopes {
                let face = slopes.faces[slope.face]
                XCTAssertEqual(face.rings.count, 1, "\(id) \(slope.face)")
                XCTAssertEqual(slopes.corners[slopes.ringCorners[face.rings.lowerBound].lowerBound], slope.first, "\(id) \(slope.face)")
                for ring in slope.rings {
                    for index in ring.indices {
                        let a = ring[index], b = ring[(index + 1) % ring.count], c = ring[(index + 2) % ring.count]
                        XCTAssertGreaterThan((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x), 0, "\(id) \(slope.face): convex, anticlockwise")
                    }
                }
            }
            for bridge in clearing.bridges {
                let lines = bridges.bridges[bridge.number].lines
                XCTAssertEqual(bridges.vertices[bridges.lineVertices[lines.lowerBound].lowerBound], bridge.first, id)
                XCTAssertEqual(lines.count, 52, id)
                XCTAssertEqual(bridges.landings.indices.filter { bridges.landings[$0].bridge == bridge.number }, [686, 687, 688, 689], id)
            }
        }
    }

    /// Every triangle of the layer they leave alone is drawn bit for bit as
    /// without them, in the same order; only the headquarters' own deck, with its
    /// stairs, is not drawn.
    func testEveryOtherSlopeAndBridgeIsAsItWas() throws {
        for place in Self.places {
            let clearing = try XCTUnwrap(Map3DHongKongClearing.all[place.id]), faces = Set(clearing.slopes.map(\.face))
            let (builder, frame) = try Self.scene(place), heights = try XCTUnwrap(try Self.ground().heights)
            let slopes = try XCTUnwrap(heights.slopes), bridges = try XCTUnwrap(heights.footbridges)
            XCTAssertEqual(Set(builder.state.hongKongClearings.slopes.keys), faces, place.id)
            var whole = builder
            whole.state.hongKongClearings = .init()
            let cleared = Self.walkways(builder, bridges, slopes, frame), before = Self.walkways(whole, bridges, slopes, frame)
            XCTAssertEqual(before.state.hongKongWalkways.clearedLines + before.state.hongKongWalkways.clearedLandings + before.state.hongKongWalkways.clearedWalls, 0, place.id)
            // The bridges alone, then the slopes alone.
            let own = clearing.bridges.isEmpty ? 0 : 1
            XCTAssertEqual(cleared.state.hongKongWalkways.clearedLines, own * 52, place.id)
            XCTAssertEqual(cleared.state.hongKongWalkways.clearedLandings, own * 4, place.id)
            let lines = (before.state.hongKongWalkways.lines.values.reduce(0, +), cleared.state.hongKongWalkways.lines.values.reduce(0, +))
            XCTAssertEqual(lines.0 - lines.1, own * 51, "\(place.id): one of the deck's lines is too short to draw")
            // With the cleared faces and bridge left out of both, nothing differs.
            let left = (Self.without(faces, before, builder, slopes, frame), Self.without(faces, cleared, builder, slopes, frame))
            let extra = Self.subtract(left.0, left.1), new = Self.subtract(left.1, left.0)
            XCTAssertEqual(new.count, 0, "\(place.id): triangles that were not there")
            XCTAssertEqual(extra.isEmpty, own == 0, place.id)
            // What is gone with the bridge is all over the headquarters.
            let half = place.landmark.size
            for triangle in extra {
                XCTAssertTrue(triangle.allSatisfy { abs($0.x) < half.x / 2 + 3 && abs($0.z) < half.y / 2 + 3 }, "\(place.id): \(triangle)")
            }
            print("DECISION-2579 \(place.id): \(left.1.count) triangles of slopes, walls and bridges round it as they were, \(extra.count) of its own deck gone; lines \(lines)")
        }
    }

    /// What is left of the cut slopes is none of it inside a ring, and all of it
    /// outside; each cut edge has its wall, from the slope's face down into the
    /// ground, along its whole length and nowhere else.
    func testTheSlopesAreCutAndTheCutsClosed() throws {
        for place in Self.places {
            let clearing = try XCTUnwrap(Map3DHongKongClearing.all[place.id])
            // Every 16 m of the 64 m square the ground is laid in.
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                let (builder, frame) = try Self.lay(place, try Self.begun(), east: east, north: north)
                let slopes = try XCTUnwrap(try XCTUnwrap(try Self.ground().heights).slopes)
                var bare = builder
                bare.state.hongKongClearings = .init()
                for slope in clearing.slopes {
                    let rings = slope.rings.map { $0.map { (x: $0.x - east, y: $0.y - north) } }
                    let before = Self.face(slope.face, bare, slopes, frame), after = Self.face(slope.face, builder, slopes, frame)
                    let walls = after.filter { Self.isUpright($0) }, left = after.filter { !Self.isUpright($0) }
                    let name = "\(place.id) \(slope.face) from \(east), \(north)"
                    // By area: cut and left are all there was, nothing left in a ring.
                    func inside(_ triangles: [[Map3DPoint]]) -> Double { triangles.reduce(0) { $0 + Self.area($1, in: rings) } }
                    func plan(_ triangles: [[Map3DPoint]]) -> Double { triangles.reduce(0) { $0 + Map3DSlopeCut.area(Self.flat($1)) } }
                    XCTAssertLessThan(inside(left), 0.002, name)
                    XCTAssertEqual(plan(left), plan(before) - inside(before), accuracy: 0.01, name)
                    XCTAssertGreaterThan(inside(before), 1, name)
                    // The cut's outline, looked at every 2 cm without the cutting's own sums.
                    var missing = 0, spare = 0, outline = 0
                    for (number, ring) in rings.enumerated() {
                        for index in ring.indices {
                            let a = ring[index], b = ring[(index + 1) % ring.count], length = hypot(b.x - a.x, b.y - a.y)
                            let out = (x: (b.y - a.y) / length, y: (a.x - b.x) / length)
                            for along in stride(from: 0.01, to: length, by: 0.02) {
                                let p = (x: a.x + (b.x - a.x) * along / length, y: a.y + (b.y - a.y) * along / length)
                                // Beside a corner of the face or of another ring either is right.
                                func stands(_ off: Double, _ slide: Double) -> Bool {
                                    let q = (x: p.x + out.x * off - out.y * slide, y: p.y + out.y * off + out.x * slide)
                                    let taken = rings.enumerated().contains { $0.offset != number && Self.holds($0.element, q) }
                                    return !taken && before.contains { Self.holds(Self.flat($0).map { ($0.x, $0.y) }, q) }
                                }
                                let edge = [-0.01, 0, 0.01].map { stands(0.003, $0) }
                                guard Set(edge).count == 1 else { continue }
                                let near = walls.filter { Self.runs($0, by: p) }
                                if edge[0] {
                                    outline += 1
                                    if near.isEmpty { missing += 1 }
                                } else if near.contains(where: { Self.faces($0, along: (b.x - a.x, b.y - a.y)) }), !Self.touchesAnother(rings, number, p) { spare += 1 }
                            }
                        }
                    }
                    XCTAssertEqual(missing, 0, "\(name): \(missing) of \(outline) spots of the cut's edge open")
                    XCTAssertEqual(spare, 0, "\(name): a wall where nothing is cut")
                    XCTAssertGreaterThan(outline, 20, name)
                    for corner in walls.flatMap({ $0 }) {
                        let over = corner.y - builder.steadyGround(x: corner.x, z: corner.z)
                        XCTAssertTrue(abs(over + Map3DScene.Builder.slopeWallFoot) < 0.01 || over > -Map3DScene.Builder.slopeWallFoot, "\(name): a wall's foot \(over)")
                    }
                    if step == 0 { print("DECISION-2579 \(name): \(plan(before)) m2, \(inside(before)) cut, \(plan(left)) left in \(left.count) triangles; \(outline * 2) cm of edge, \(walls.count) triangles of wall") }
                }
            }
        }
    }

    /// No slope lies over their floors: what the cuts are for.
    func testNoSlopeLiesOverTheirFloors() throws {
        for place in Self.places {
            let clearing = try XCTUnwrap(Map3DHongKongClearing.all[place.id])
            for cut in [true, false] {
                var (builder, frame) = try Self.scene(place)
                if !cut { builder.state.hongKongClearings = .init() }
                let slopes = try XCTUnwrap(try XCTUnwrap(try Self.ground().heights).slopes), foot = Self.foot(place, builder)
                let drawn = Tops(clearing.slopes.flatMap { Self.face($0.face, builder, slopes, frame) }.filter { !Self.isUpright($0) })
                let half = place.landmark.size
                var over = 0, through = 0
                for x in stride(from: -half.x / 2, to: half.x / 2, by: 0.3) {
                    for y in stride(from: -half.y / 2, to: half.y / 2, by: 0.3) {
                        guard let slope = drawn.heights(x, -y).max() else { continue }
                        let heights = Self.bodies(place)[0].crossings(x, y).map(\.height)
                        guard let high = heights.max(), high > place.footing + 0.02 else { continue }
                        if slope - foot > high + 0.01 {
                            over += 1
                        } else if heights.count(where: { $0 > slope - foot }) % 2 == 1 {
                            // Inside its stone: an odd number of its faces over the spot.
                            through += 1
                        }
                    }
                }
                print("DECISION-2579 \(place.id) \(cut ? "cut" : "as surveyed"): \(over) spots of slope over it, \(through) in its walls")
                if cut {
                    XCTAssertEqual(over, 0, place.id)
                    // The headquarters' plinths and walls stand in its slopes, not under
                    // them; the hall's stone base goes down through its own.
                    if place.id == Self.police.id { XCTAssertEqual(through, 0, place.id) }
                } else {
                    XCTAssertGreaterThan(over + through, 0, "\(place.id): nothing to cut")
                }
            }
        }
    }

    /// Where a landmark does not stand, a track through it, the slopes are
    /// drawn bit for bit as before; so they are with another edition of the
    /// file, where its numbers are of something else; and a block that
    /// its middle does not lie in clears the same.
    func testNothingIsClearedWithoutThem() throws {
        let heights = try XCTUnwrap(try Self.ground().heights), slopes = try XCTUnwrap(heights.slopes), bridges = try XCTUnwrap(heights.footbridges)
        for place in Self.places {
            let (builder, frame) = try Self.scene(place)
            XCTAssertFalse(builder.state.hongKongClearings.slopes.isEmpty, place.id)
            var gone = builder, whole = builder
            gone.state.hongKongClearings = .init()
            gone.state.terraces.stands[place.id] = false
            gone.planHongKongClearings(builder.world.railwaySnapshot(), frame: frame)
            XCTAssertTrue(gone.state.hongKongClearings.slopes.isEmpty && gone.state.hongKongClearings.bridges.isEmpty, place.id)
            whole.state.hongKongClearings = .init()
            let before = Self.walkways(whole, bridges, slopes, frame)
            XCTAssertEqual(Self.triangles(Self.walkways(gone, bridges, slopes, frame)), Self.triangles(before), place.id)
            var other = builder
            for (face, cuts) in other.state.hongKongClearings.slopes {
                other.state.hongKongClearings.slopes[face] = cuts.map { (.init(easting: $0.first.easting + 1, northing: $0.first.northing), $0.rings) }
            }
            for (number, first) in other.state.hongKongClearings.bridges {
                other.state.hongKongClearings.bridges[number] = .init(easting: first.easting, northing: first.northing, level: first.level + 1)
            }
            XCTAssertEqual(Self.triangles(Self.walkways(other, bridges, slopes, frame)), Self.triangles(before), "\(place.id): another edition")
            // The block to its west, its own middle outside.
            let region = builder.region, x = builder.originX - 20 * Double(WorldCoordinate.unitsPerMetre)
            var beside = Map3DScene.Builder(originX: builder.originX, originY: builder.originY, region: WorldRegion(minX: region.minX, minY: region.minY, maxX: x, maxY: region.maxY),
                                            world: builder.world, heights: heights)
            beside.planHongKongClearings(builder.world.railwaySnapshot(), frame: frame)
            XCTAssertEqual(Set(beside.state.hongKongClearings.slopes.keys), Set(builder.state.hongKongClearings.slopes.keys), place.id)
            XCTAssertEqual(beside.state.hongKongClearings.bridges, builder.state.hongKongClearings.bridges, place.id)
        }
    }

    /// An edge that runs on past a ring's corner is walled as far as the
    /// corner, neither left open nor walled to its end; a triangle clear of the
    /// rings is left in one piece.
    func testAnEdgePastTheCornerIsWalledToTheCorner() {
        typealias Corner = Map3DSlopeCut.Corner
        let square: [(x: Double, y: Double)] = [(0, 0), (4, 0), (4, 4), (0, 4)]
        // Its lower edge lies on the ring's top, from 2 to 9.
        let piece = [Corner(x: 2, y: 4, z: 1), Corner(x: 9, y: 4, z: 8), Corner(x: 2, y: 9, z: 1)]
        XCTAssertEqual(Map3DSlopeCut.cut(piece, by: [square]).count, 1)
        let rims = Map3DSlopeCut.rims(piece, on: [square])
        XCTAssertEqual(rims.count, 1)
        XCTAssertEqual(rims.first.map { [$0.from.x, $0.from.z, $0.to.x, $0.to.z, $0.into.y] }, [2, 1, 4, 3, -1])
        // Cut in two rings that share a line, no stretch is walled twice.
        let twice = Map3DSlopeCut.rims(piece, on: [square, [(1, 1), (3, 1), (3, 4), (1, 4)]])
        XCTAssertEqual(twice.reduce(0) { $0 + abs($1.to.x - $1.from.x) }, 2, accuracy: 1e-9)
        // A hole in the middle of a triangle: all of it but the hole.
        let large = [Corner(x: -20, y: -20, z: 0), Corner(x: 30, y: -20, z: 50), Corner(x: -20, y: 30, z: 0)]
        let left = Map3DSlopeCut.cut(large, by: [square])
        XCTAssertEqual(left.reduce(0) { $0 + Map3DSlopeCut.area($1) }, 1_250 - 16, accuracy: 1e-9)
        for corner in left.flatMap({ $0 }) { XCTAssertEqual(corner.z, corner.x + 20, accuracy: 1e-9, "in the triangle's own plane") }
        XCTAssertEqual(left.flatMap { Map3DSlopeCut.rims($0, on: [square]) }.reduce(0) { $0 + hypot($1.to.x - $1.from.x, $1.to.y - $1.from.y) }, 16, accuracy: 1e-9)
    }

    // MARK: The layer, drawn alone

    private static func walkways(_ builder: Map3DScene.Builder, _ bridges: HKFootbridges?, _ slopes: HKSlopes?, _ frame: RealWorldFrame) -> Map3DScene.Builder {
        var builder = builder
        (builder.nearMeshes, builder.closeMeshes) = ([:], [:])
        builder.addHongKongWalkways(footbridges: bridges, slopes: slopes, frame: frame)
        return builder
    }

    /// Every triangle of it, by block, in the order drawn.
    private static func triangles(_ builder: Map3DScene.Builder) -> [[Map3DPoint]] {
        [builder.nearMeshes, builder.closeMeshes].flatMap { meshes in meshes.keys.sorted().flatMap { corners(of: meshes[$0]!) } }
    }

    /// The triangles slope `face` is drawn with: those the layer draws of a file of it alone.
    private static func face(_ face: Int, _ builder: Map3DScene.Builder, _ slopes: HKSlopes, _ frame: RealWorldFrame) -> [[Map3DPoint]] {
        var alone = builder
        alone.nearMeshes = [:]
        alone.target = .near
        alone.addHongKongSlopeFaces(slopes, frame: frame, only: [face])
        return alone.nearMeshes.keys.sorted().flatMap { corners(of: alone.nearMeshes[$0]!) }
    }

    /// What `drawn` holds besides the slopes `faces`, as they are drawn there.
    private static func without(_ faces: Set<Int>, _ drawn: Map3DScene.Builder, _ builder: Map3DScene.Builder, _ slopes: HKSlopes, _ frame: RealWorldFrame) -> [[Map3DPoint]] {
        var scene = builder
        scene.state.hongKongClearings = drawn.state.hongKongClearings
        return subtract(triangles(drawn), faces.sorted().flatMap { face($0, scene, slopes, frame) })
    }

    /// `whole` less `part`, each triangle as often as it is there.
    private static func subtract(_ whole: [[Map3DPoint]], _ part: [[Map3DPoint]]) -> [[Map3DPoint]] {
        func key(_ triangle: [Map3DPoint]) -> [UInt32] { triangle.flatMap { [$0.x.bitPattern, $0.y.bitPattern, $0.z.bitPattern] } }
        var counts: [[UInt32]: Int] = [:]
        for triangle in part { counts[key(triangle), default: 0] += 1 }
        return whole.filter { triangle in
            guard let count = counts[key(triangle)], count > 0 else { return true }
            counts[key(triangle)] = count - 1
            return false
        }
    }

    /// East and north of the scene's middle, with its height.
    private static func flat(_ triangle: [Map3DPoint]) -> [Map3DSlopeCut.Corner] {
        triangle.map { .init(x: Double($0.x), y: Double(-$0.z), z: Double($0.y)) }
    }

    /// Whether a triangle of a cut slope is of its walls.
    private static func isUpright(_ triangle: [Map3DPoint]) -> Bool {
        let normal = (triangle[1] - triangle[0]).cross(triangle[2] - triangle[0])
        return abs(normal.y) < 0.02 * normal.length
    }

    /// How much of a triangle's plan lies in any of `rings`.
    private static func area(_ triangle: [Map3DPoint], in rings: [[(x: Double, y: Double)]]) -> Double {
        var total = 0.0
        for (number, ring) in rings.enumerated() {
            var inner = flat(triangle)
            for index in ring.indices where inner.count >= 3 { inner = Map3DSlopeCut.half(inner, ring[index], ring[(index + 1) % ring.count], side: 1) }
            guard inner.count >= 3 else { continue }
            // Counted once where two rings lie over each other.
            total += Map3DSlopeCut.cut(inner, by: Array(rings.prefix(number))).reduce(0) { $0 + Map3DSlopeCut.area($1) }
        }
        return total
    }

    private static func holds(_ ring: [(x: Double, y: Double)], _ p: (x: Double, y: Double)) -> Bool {
        let sides = ring.indices.map { index -> Double in
            let a = ring[index], b = ring[(index + 1) % ring.count]
            return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
        }
        return sides.allSatisfy { $0 >= 0 } || sides.allSatisfy { $0 <= 0 }
    }

    /// Whether a wall's triangle runs by `p`, seen from above, within 2 mm.
    private static func runs(_ wall: [Map3DPoint], by p: (x: Double, y: Double)) -> Bool {
        let at = Map3DPoint(Float(p.x), 0, Float(-p.y)), flat = wall.map { Map3DPoint($0.x, 0, $0.z) }
        return [(0, 1), (1, 2), (2, 0)].contains { Map3DScene.Builder.distance(at, flat[$0.0], flat[$0.1]) < 0.002 }
    }

    private static func faces(_ wall: [Map3DPoint], along way: (Double, Double)) -> Bool {
        let normal = (wall[1] - wall[0]).cross(wall[2] - wall[0])
        return abs(Double(normal.x) * way.0 - Double(normal.z) * way.1) < 0.02 * Double(normal.length) * hypot(way.0, way.1)
    }

    /// Whether another ring's side passes within 2 cm of `p`.
    private static func touchesAnother(_ rings: [[(x: Double, y: Double)]], _ number: Int, _ p: (x: Double, y: Double)) -> Bool {
        let at = Map3DPoint(Float(p.x), 0, Float(-p.y))
        return rings.enumerated().contains { other in
            other.offset != number && other.element.indices.contains { index in
                let a = other.element[index], b = other.element[(index + 1) % other.element.count]
                return Map3DScene.Builder.distance(at, Map3DPoint(Float(a.x), 0, Float(-a.y)), Map3DPoint(Float(b.x), 0, Float(-b.y))) < 0.02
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

    /// Hong Kong with the real lines laid within 2.5 km of one, and the scene
    /// round it.
    private static func bought(_ place: Place) async throws -> Scene {
        if let scene = scenes["bought \(place.id)"] { return scene }
        let task = laid[place.id] ?? Task { @MainActor () throws -> GameWorld in
            let ground = try ground()
            var world = try begun()
            world.setUnlimitedFunds(true)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try HongKongRailwaysTests.railways()
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = 2_500 * Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: place.landmark.latitude, longitude: place.landmark.longitude)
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
        builder.planHongKongClearings(snapshot, frame: frame)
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
