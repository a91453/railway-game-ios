import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2404: Yakushiji and Toshodaiji in Nara, Sanfong Temple in
/// Kaohsiung, Kom Tong Hall in Hong Kong and Lappia Hall in Rovaniemi, from
/// the studio's models: where they were surveyed, from every beginning of
/// their maps' games, before the lines round them are laid and after; the
/// ground over none of their floors, courts and stairs and no hole beside
/// them, no footing in the air; clear of the streets; of the real buildings
/// only their own not drawn again, no tree or lamp of the map's in them;
/// Lappia Hall's doors over the Aalto Center's square; their light after
/// dark. (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2404LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private struct Site {
        let landmark: Map3DLandmarkRegistration
        let origin: (latitude: Double, longitude: Double)
        let faces: (near: Int, far: Int)
        /// Its foot over the sea on the map's ground; how far the beginning
        /// of a game may move that (Taiwan's grid lies otherwise in each).
        let foot: Float
        var within: Float = 0.05
        /// The real buildings' outlines not drawn again, and at least how
        /// many others round it are.
        let own: Int, neighbours: Int
        var checks: Sites.Site { Sites.Site(landmark: landmark, origin: origin, middle: .zero, triangles: faces, floor: 0) }
        /// West, east, south and north of its middle.
        var box: [Float] { [-landmark.size.x / 2, landmark.size.x / 2, -landmark.size.y / 2, landmark.size.y / 2] }
    }

    private static let yakushiji = Site(landmark: Map3DYakushiji.registration, origin: (34.66840535039154, 135.78431156667077),
                                        faces: (5_998, 2_678), foot: 57.8, own: 7, neighbours: 30)
    private static let toshodaiji = Site(landmark: Map3DToshodaiji.registration, origin: (34.67535844266784, 135.78474756827978),
                                         faces: (5_990, 2_634), foot: 62.64, own: 5, neighbours: 30)
    private static let sanfong = Site(landmark: Map3DKaohsiungSanfongTemple.registration, origin: (22.63607702224326, 120.29408690357566),
                                      faces: (5_482, 2_350), foot: 0.4, within: 0.1, own: 1, neighbours: 10)
    private static let mansion = Site(landmark: Map3DHKKomTongHall.registration, origin: (22.28196809808377, 114.15080019386424),
                                      faces: (4_488, 1_966), foot: 77.18, own: 1, neighbours: 30)
    /// Of the two not drawn one is the city hall across the square, which
    /// the Aalto Center draws (``Map3DRovaniemiAaltoCenter``).
    private static let lappia = Site(landmark: Map3DLappiaHall.registration, origin: (66.49700942412115, 25.720438395062438),
                                     faces: (3_984, 1_664), foot: 86.26, own: 2, neighbours: 5)
    private static let sites = [yakushiji, toshodaiji, sanfong, mansion, lappia]

    /// Every triangle kept, near and far in one box, registered at the
    /// studio's origin: the middle of its plan.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(landmark.latitude, site.origin.latitude, accuracy: 1e-9, id)
            XCTAssertEqual(landmark.longitude, site.origin.longitude, accuracy: 1e-9, id)
            for (full, faces) in [(true, site.faces.near), (false, site.faces.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                let ends = [vertices.map(\.x).min(), vertices.map(\.x).max(), vertices.map(\.y).min(), vertices.map(\.y).max(), vertices.map(\.z).min()]
                for (found, wanted) in zip(ends, site.box + [0]) { XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.03, "\(id) \(full)") }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// From each beginning of their maps' games (64 of Taiwan's, whose grid
    /// lies otherwise in each) their feet where they were surveyed and every
    /// footing down in the ground.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        for site in Self.sites {
            let landmark = site.landmark, feet = Self.feet(site)
            var foots = Set<Float>(), low = Float.infinity, at: (Float, Float) = (0, 0), beginnings = 0
            func look(_ builder: Map3DScene.Builder) {
                let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
                foots.insert(foot)
                beginnings += 1
                for spot in feet {
                    let buried = builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.bottom
                    if buried < low { (low, at) = (buried, (spot.x, spot.y)) }
                }
            }
            if landmark.map == "taiwan" {
                for step in 0..<64 { look(try Sites.scene(site.checks, east: Double(step % 8) * 8, north: Double(step / 8) * 8).builder) }
            } else {
                for start in 0..<max(try Self.ground(landmark).layout.starts.count, 1) { look(try Self.scene(site, start: start).builder) }
            }
            let ends = (least: try XCTUnwrap(foots.min()), most: try XCTUnwrap(foots.max()))
            print("DECISION-2404 \(landmark.id): its foot \(ends.least) to \(ends.most) m from \(beginnings) beginnings, \(feet.count) footings \(low) m or more in the ground, at \(at)")
            XCTAssertEqual(ends.least, site.foot, accuracy: site.within, landmark.id)
            XCTAssertEqual(ends.most, site.foot, accuracy: site.within, landmark.id)
            XCTAssertGreaterThan(feet.count, 100, landmark.id)
            XCTAssertGreaterThan(low, 0.9, "\(landmark.id): a footing in the air at \(at)")
        }
    }

    /// The ground as the map lays it, the lines round them laid or not: none
    /// over a floor, a court or a window, no hole beside them.
    func testTheLaidGround() async throws {
        for site in Self.sites {
            try checkLaid(site, "before", nil)
            if let world = try await Self.bought(site.landmark.map) { try checkLaid(site, "bought", world) }
        }
    }

    private func checkLaid(_ site: Site, _ name: String, _ world: GameWorld?) throws {
        let landmark = site.landmark, box = site.box
        var (builder, frame) = try Self.scene(site, world)
        let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
        XCTAssertEqual(foot, Self.foot(site, bought: world != nil), accuracy: site.within, "\(landmark.id) \(name)")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id) \(name)")
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < box[1] + 70 && abs($0.z) < box[3] + 70 } })
        for full in [true, false] {
            let model = landmark.model(full: full), body = Solid(model)
            if let panes = model.vertices.filter({ $0.layer == LandmarkMesh.curtain }).map({ $0.z + foot - (laid.heights($0.x, -$0.y).max() ?? -.infinity) }).min() {
                print("DECISION-2404 \(landmark.id) \(name): its lowest pane \(panes) m over the ground")
                XCTAssertGreaterThan(panes, 0, "\(landmark.id) \(name): a window in the ground")
            }
            // The highest of it over a point; and whether it is level there,
            // no skirt, which goes down into the ground.
            func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            var spots = 0, over = -Float.infinity, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0, buried = Float.zero
            for x in stride(from: box[0] - 1.77, to: box[1] + 2, by: 1.5) {
                for y in stride(from: box[2] - 1.77, to: box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }
                    guard let highest = top(x, y) else {
                        if ground == nil { holes.append((x, y)) }
                        continue
                    }
                    spots += 1
                    guard let ground else { continue }
                    let rise = ground - highest
                    if rise > -0.02, !level(x, y, highest) { toes += 1; buried = max(buried, rise) } else if rise > over { (over, worst) = (rise, (x, y)) }
                }
            }
            print("DECISION-2404 \(landmark.id) \(name) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over their floors at \(worst), over \(toes) spots of their skirts, \(buried) m at most; \(holes.count) holes \(holes.prefix(6))")
            XCTAssertGreaterThan(spots, 250, name)
            XCTAssertLessThan(over, 0, "\(landmark.id) \(name): the laid ground at \(worst)")
            XCTAssertLessThan(toes, max(1, spots / 100), "\(landmark.id) \(name): their skirts")
            XCTAssertLessThan(buried, 0.5, "\(landmark.id) \(name): a skirt")
            XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
        }
    }

    /// Lappia Hall's glass doors on the square stand over its paving, which
    /// the Aalto Center draws up to the hall's wall, and over the ground,
    /// before the Kemijärvi line lifts both and after.
    func testLappiaHallsDoorsAreOverTheSquare() async throws {
        let hall = Self.lappia.landmark, centre = Map3DRovaniemiAaltoCenter.registration
        let doors = hall.model(full: true).vertices.filter { $0.layer == LandmarkMesh.curtain && $0.z < 3.2 && $0.x > 20 && abs($0.y) < 20 }
        XCTAssertGreaterThan(doors.count, 20)
        for world in [nil, try await Self.bought("rovaniemi")] {
            var (builder, frame) = try Self.scene(Self.lappia, world)
            let at = frame.worldPosition(latitude: centre.latitude, longitude: centre.longitude), middle = builder.point(x: at.x, y: at.y, height: 0)
            let foot = builder.steadyGround(x: 0, z: 0) - hall.sink, square = builder.steadyGround(x: middle.x, z: middle.z) - centre.sink
            for full in [true, false] {
                let body = Solid(centre.model(full: full))
                var least = Float.infinity, paved = 0
                for door in doors {
                    // Out on the square before them, east by south.
                    let x = door.x + 0.95, y = door.y - 0.33
                    let paving = body.crossings(x - middle.x, y + middle.z).map(\.height).max().map { $0 + square }
                    if paving != nil { paved += 1 }
                    least = min(least, door.z + foot - max(paving ?? -.infinity, builder.drawnGround(x: x, z: -y)))
                }
                print("DECISION-2404 Lappia Hall's doors \(world == nil ? "before" : "bought") \(full ? "near" : "far"): \(least) m or more over the square, \(paved) of \(doors.count) on its paving")
                XCTAssertGreaterThan(paved, doors.count / 3)
                XCTAssertGreaterThan(least, 0, "a door in the paving")
                XCTAssertLessThan(least, 0.6, "a door in the air")
            }
        }
    }

    /// Of the real buildings only `own` are not drawn, nothing of a landmark
    /// is half a metre or more inside one that is, and those each was told to
    /// leave stand do.
    func testTheirNeighboursAreDrawn() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id, reach = max(site.box[1], site.box[3]) + 60
            var (builder, frame) = try Self.scene(site)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            var bare = try Self.scene(site).builder
            builder.target = .near
            bare.target = .near
            let placed = Sites.triangles(builder), body = Solid(landmark.model(full: true))
            var spots: [Map3DPoint] = []
            for x in stride(from: site.box[0] + 0.1, to: site.box[1], by: 1) {
                for y in stride(from: site.box[2] + 0.1, to: site.box[3], by: 1) where !body.crossings(x, y).isEmpty { spots.append(Map3DPoint(x, 0, -y)) }
            }
            var gone: [String] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard abs(middle.x) < reach, abs(middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Sites.triangles(before) > Sites.triangles(bare) else { continue }
                guard Sites.triangles(alone) > placed else {
                    gone.append("(\(middle.x), \(-middle.z))")
                    continue
                }
                stays.append(ring)
                let inside = spots.filter { spot in
                    Map3DScene.Builder.comes(spot, within: 0, of: ring)
                        && zip(ring, ring.dropFirst() + ring.prefix(1)).allSatisfy { Map3DScene.Builder.distance(spot, $0, $1) > 0.5 }
                }
                XCTAssertEqual(inside.count, 0, "\(id): the building at (\(middle.x), \(-middle.z)) drawn in it, at \(inside.prefix(4))")
            }
            print("DECISION-2404 \(id): \(gone.count) not drawn \(gone), \(stays.count) drawn")
            XCTAssertEqual(gone.count, site.own, "\(id): \(gone)")
            XCTAssertGreaterThanOrEqual(stays.count, site.neighbours, id)
            for keep in landmark.keeps {
                XCTAssertTrue(stays.contains { Map3DScene.Builder.comes(Map3DPoint(keep.east, 0, -keep.north), within: 0.05, of: $0) }, "\(id): no building at \(keep)")
            }
        }
    }

    /// With the lines round them laid each still stands, on the same foot
    /// (Lappia Hall 1.13 m higher with its ground), no train through it.
    func testBesideTheirLines() async throws {
        for site in Self.sites {
            let landmark = site.landmark
            guard let world = try await Self.bought(landmark.map) else { continue }
            var (after, frame) = try Self.scene(site, world)
            let feet = Self.feet(site), foot = max(after.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            let low = try XCTUnwrap(feet.map { after.steadyGround(x: $0.x, z: -$0.y) - foot - $0.bottom }.min())
            let snapshot = world.railwaySnapshot(), body = Solid(landmark.model(full: true))
            let lines = snapshot.edges.map { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }
            let steps = lines.flatMap { zip($0, $0.dropFirst()) }
            let nearest = steps.map { Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)) }.min() ?? .infinity
            print("DECISION-2404 \(landmark.id) bought: its foot \(foot) m, its footings \(low) m or more in the ground, the nearest track \(nearest) m from its middle")
            XCTAssertEqual(foot, Self.foot(site, bought: true), accuracy: site.within, landmark.id)
            XCTAssertGreaterThan(low, 0.9, landmark.id)
            XCTAssertLessThan(nearest, 700, "\(landmark.id): no line laid by it")
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id): gone with the lines laid")
            XCTAssertFalse(steps.contains { a, _ in abs(a.x) < 200 && abs(a.z) < 200 && !body.crossings(a.x, -a.z).isEmpty }, "\(landmark.id): a track in it")
        }
    }

    /// No real line of their maps comes within 75 m of one's middle: those
    /// that were not laid above too.
    func testTheRealLinesPassThemBy() throws {
        for site in Self.sites {
            let landmark = site.landmark, (builder, frame) = try Self.scene(site)
            var nearest: [String: Float] = [:]
            for line in try Self.railways(landmark.map).lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    let distance = Map3DScene.Builder.distance(.zero, a, b)
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, distance)
                }
            }
            let closest = nearest.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(3)
            print("DECISION-2404 \(landmark.id): the nearest real lines \(closest.map { "\($0.key) \($0.value) m" })")
            XCTAssertGreaterThan(try XCTUnwrap(closest.first).value, 75, landmark.id)
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for site in Self.sites {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Self.scene(site)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id), stands, "\(site.landmark.id) \(kind)")
            }
        }
    }

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses one is free from half a metre over the ground to
    /// five metres.
    func testTheStreets() throws {
        for site in Self.sites {
            let landmark = site.landmark
            let (builder, frame) = try Self.scene(site)
            let foot = site.foot, body = Solid(landmark.model(full: true))
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site.checks), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
                .cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
            var through: [String: (steps: Int, blocked: Int)] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01 else { continue }
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps))
                        let across = stride(from: Float(-1), through: 1, by: 0.05).map { p + side * $0 }
                        guard across.contains(where: { !body.crossings($0.x, -$0.z).isEmpty }) else { continue }
                        let blocked = across.contains { q in
                            let ground = max(builder.steadyGround(x: q.x, z: q.z) - foot, 0)
                            return [0.5, 1.5, 2.5, 3.5, 4.5, 5].contains { body.holds(q.x, -q.z, ground + $0) }
                        }
                        let key = "\(road.kind) \(Int(p.x / 20) * 20) \(Int(-p.z / 20) * 20)"
                        through[key, default: (0, 0)].steps += 1
                        if blocked { through[key, default: (0, 0)].blocked += 1 }
                    }
                }
            }
            print("DECISION-2404 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// In the scene as the game builds it nothing of the map's, its grass and
    /// parks among it (drawn some 0.2 m over the bare ground), lies over a
    /// floor, a court or a step.
    func testNothingOfTheMapsIsDrawnOverTheirFloors() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id, scene = try Self.drawn(site), body = Solid(landmark.model(full: true))
            let near = { (face: [Map3DPoint]) in face.contains { abs($0.x) < site.box[1] + 70 && abs($0.z) < site.box[3] + 70 } }
            let laid = Tops(scene.chunks.flatMap { (Self.corners(of: $0.mesh) + Self.corners(of: $0.close)).filter(near) })
            let foot = max(try Self.scene(site).builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            var floors = 0, over: [String] = [], room = Float.infinity
            for x in stride(from: site.box[0] + 0.13, to: site.box[1], by: 0.7) {
                for y in stride(from: site.box[2] + 0.17, to: site.box[3], by: 0.7) {
                    // Level, and nothing solid on it.
                    let own = body.crossings(x, y).filter { spot in
                        spot.up && spot.height > 0.1 && !body.holds(x, y, spot.height + 0.1)
                            && [(Float(0.04), Float(0)), (0, 0.04)].allSatisfy { east, north in
                                body.crossings(x + east, y + north).contains { $0.up && abs($0.height - spot.height) < 0.001 }
                            }
                    }.map(\.height)
                    guard let floor = own.min() else { continue }
                    floors += 1
                    // The scene holds the landmark too: what is its own is no cover.
                    let whole = body.crossings(x, y).map(\.height)
                    for height in laid.heights(x, -y).map({ $0 - foot }) where !whole.contains(where: { abs($0 - height) < 0.01 }) {
                        if height < floor { room = min(room, floor - height) }
                        if height > floor + 0.005, height < floor + 1.5 { over.append("\(x) \(y): \(height - floor)") }
                    }
                }
            }
            print("DECISION-2404 \(id): \(floors) spots of its floors, \(room) m or more over what the map draws, \(over.count) covered \(over.prefix(5))")
            XCTAssertGreaterThan(floors, 200, id)
            XCTAssertEqual(over.count, 0, "\(id): \(over.prefix(5))")
            // Nearer than this the two flicker through each other from afar.
            XCTAssertGreaterThan(room, 0.15, id)
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let landmark = site.landmark, scene = try Self.drawn(site)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2404 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(landmark.id): nothing round it")
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for site in Self.sites {
            let landmark = site.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertTrue(colours(Map3DVertex.floodlit).isSubset(of: Set(landmark.floodlit.map { landmark.palette[$0] })), name)
                XCTAssertFalse(colours(Map3DVertex.floodlit).isEmpty, name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), Set(landmark.glass.map { landmark.palette[$0] }), name)
                XCTAssertFalse(colours(LandmarkMesh.plain).isEmpty, name)
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2404 \(name): floodlit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.5, name)
            }
        }
    }

    // MARK: -

    /// Its foot with the lines laid: the Kemijärvi line, 83 m from Lappia
    /// Hall's middle, levels the ground there 1.13 m higher, and the hall and
    /// the square stand up on it as every landmark given no height of its own.
    private static func foot(_ site: Site, bought: Bool) -> Float {
        bought && site.landmark.id == lappia.landmark.id ? 87.39 : site.foot
    }

    /// The lowest of its near and far models, a metre apart, where that is
    /// a footing.
    private static func feet(_ site: Site) -> [(x: Float, y: Float, bottom: Float)] {
        [true, false].map { Solid(site.landmark.model(full: $0)) }.flatMap { body in
            stride(from: site.box[0] + 0.1, to: site.box[1], by: 1).flatMap { x in
                stride(from: site.box[2] + 0.1, to: site.box[3], by: 1).compactMap { y in
                    body.crossings(x, y).map(\.height).min().flatMap { $0 < 0.1 ? (x, y, $0) : nil }
                }
            }
        }
    }

    private static func railways(_ map: String) throws -> RealRailways {
        switch map {
        case "taiwan": try TRADemoTests.railways()
        case "hongkong": try HongKongRailwaysTests.railways()
        case "kansai": try KansaiRailwaysTests.railways()
        default: try RovaniemiRailwaysTests.railways()
        }
    }

    /// The real lines round Kom Tong Hall and Lappia Hall laid, once a map
    /// for the tests that ask; `nil` for the others, which no line comes
    /// within 300 m of the middle of (`testTheRealLinesPassThemBy`).
    private static var laid: [String: Task<GameWorld, Error>] = [:]

    private static func bought(_ map: String) async throws -> GameWorld? {
        guard ["hongkong", "rovaniemi"].contains(map) else { return nil }
        let task = laid[map] ?? Task { @MainActor () throws -> GameWorld in
            let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[map]).get()
            var world = GameWorld.newOverseasGame(ground, start: 0)
            world.setUnlimitedFunds(true)
            try world.mapGround()
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try railways(map)
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            for id in map == "rovaniemi" ? ["vr:KJA", "vr:MUL"] : [] {
                let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) not in \(session.buyableRealLines.map(\.id))")
                XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
            }
            if map == "hongkong" {
                let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = 2_500 * Double(WorldCoordinate.unitsPerMetre)
                let at = frame.worldPosition(latitude: mansion.landmark.latitude, longitude: mansion.landmark.longitude)
                let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
                let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
                XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            }
            return session.world
        }
        laid[map] = task
        return try await task.value
    }

    private static func ground(_ landmark: Map3DLandmarkRegistration) throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
    }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it.
    private static func scene(_ site: Site, _ played: GameWorld? = nil, start: Int = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let landmark = site.landmark
        guard landmark.map != "taiwan" else { return try Sites.scene(site.checks) }
        let ground = try ground(landmark)
        var world = played ?? GameWorld.newOverseasGame(ground, start: start)
        if played == nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        // Without its track a builder draws a landmark whatever runs through it.
        builder.populateTrackLinesForClearance(snapshot)
        return (builder, frame)
    }

    /// The scene the game builds round one: the ground, the streets, the parks.
    private static func drawn(_ site: Site) throws -> Map3DScene {
        let (builder, _) = try scene(site), overseas = site.landmark.map == "taiwan" ? nil : try ground(site.landmark)
        return Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                          baseMap: try Sites.baseMap(site.checks), cityTiles: [],
                          heights: try overseas.map(\.heights) ?? Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                          landCover: overseas?.landCover, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
