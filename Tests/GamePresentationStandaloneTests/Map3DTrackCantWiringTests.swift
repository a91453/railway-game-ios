import Foundation
@testable import GameCore
@testable import GamePresentation
@testable import Map3DTrackLayout
import XCTest

/// Decision 2349: the 3D map's curved track leans as real track does, 1 : 1,
/// and its trains with it, both by the one field.
/// `CarPose3DPlacementTest.kt` stands Android's cars by the same table.
final class Map3DTrackCantWiringTests: XCTestCase {
    private typealias Cant = Map3DTrackCant
    private typealias Profile = Map3DTrackCant.CantProfile
    private typealias Section = Map3DTrackCant.CrossSection
    private static let unit = Double(WorldCoordinate.unitsPerMetre)

    // MARK: The world

    private static let radius = 400.0
    private static let kansai = GeoAnchor(latitude: 347_000_000, longitude: 1_355_000_000)!
    private static let helsinki = GeoAnchor(latitude: 602_000_000, longitude: 249_000_000)!
    private static let kowloon = GeoAnchor(latitude: 223_000_000, longitude: 1_141_700_000)!

    private struct Laid {
        var world: GameWorld
        /// In order: the straight in, the left curve, the right one, the straight out.
        let edges: [TrackEdgeID]
        let line: LineID
        let train: TrainID
    }

    /// 600 m east, a quarter turn left, a quarter turn right, 600 m east,
    /// with a platform at each end; the first runs from `platform` to its
    /// end in metres along the first edge.
    private func sCurve(gauge: TrackGauge = .cape, speed: TrainPerformance = .express, anchor: GeoAnchor? = nil,
                        structure: TrackStructure = .surface, height: Double = 0, platform: ClosedRange<Double> = 50...200,
                        type: TrainType? = nil, at place: (edge: Int, direction: TrackEdgeDirection, metres: Double) = (0, .forward, 100)) throws -> Laid {
        var world = try makeWorld(width: 192_000, height: 128_000, balance: 100_000_000_000)
        world.geoAnchor = anchor
        let r = Self.radius, k = r * 0.5522847
        func plan(_ x: Double, _ y: Double) -> PlanPoint { PlanPoint(x: Int64((x * Self.unit).rounded()), y: Int64((y * Self.unit).rounded())) }
        func node(_ x: Double, _ y: Double) throws -> TrackNodeID {
            let at = plan(x, y)
            return try world.buildTrackNode(at: WorldCoordinate(x: at.x, y: at.y, z: Int64(height * Self.unit)))
        }
        let nodes = [try node(200, 1_500), try node(800, 1_500), try node(800 + r, 1_500 - r),
                     try node(800 + 2 * r, 1_500 - 2 * r), try node(1_400 + 2 * r, 1_500 - 2 * r)]
        let curves: [TrackCurve] = [
            .straight, .cubic(plan(800 + k, 1_500), plan(800 + r, 1_500 - r + k)),
            .cubic(plan(800 + r, 1_500 - r - k), plan(800 + 2 * r - k, 1_500 - 2 * r)), .straight,
        ]
        var edges: [TrackEdgeID] = []
        for (index, curve) in curves.enumerated() {
            edges.append(try world.buildTrackEdge(from: nodes[index], to: nodes[index + 1], curve: curve, structure: structure, gauge: gauge))
        }
        let west = try world.buildStation(named: "West", at: plan(320, 1_510)).id
        try world.addTrackPlatform(west, on: edges[0], from: Int64(platform.lowerBound * Self.unit), to: Int64(platform.upperBound * Self.unit))
        let east = try world.buildStation(named: "East", at: plan(1_200 + 2 * r, 1_510 - 2 * r)).id
        try world.addTrackPlatform(east, on: edges[3], from: Int64(350 * Self.unit), to: Int64(500 * Self.unit))
        let line = try world.createLine(named: "S", stops: [west, east]).id
        try world.setLinePerformance(line, to: speed)
        let train = try world.purchaseTrain(named: "S 1").id
        try world.setTrainCars(train, to: 1)
        if let type { try world.setTrainType(train, to: type) }
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edges[place.edge], direction: place.direction), offset: Int64(place.metres * Self.unit)))
        try world.assignTrain(train, to: line)
        return Laid(world: world, edges: edges, line: line, train: train)
    }

    /// Every metre along `edge`: where, and which way it runs.
    private func walk(_ edge: TrackEdgeID, in world: GameWorld, step: Double = 1) throws -> [(at: Double, x: Double, y: Double, z: Double, dx: Double, dy: Double)] {
        let points = try XCTUnwrap(world.trackGeometry(of: edge)).points.map { (Double($0.x), Double($0.y), Double($0.z)) }
        var found: [(at: Double, x: Double, y: Double, z: Double, dx: Double, dy: Double)] = [], reached = 0.0, next = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            let dx = b.0 - a.0, dy = b.1 - a.1, length = hypot(dx, dy) / Self.unit
            while next <= reached + length {
                let share = (next - reached) / length
                found.append((next, a.0 + dx * share, a.1 + dy * share, a.2 + (b.2 - a.2) * share, dx, dy))
                next += step
            }
            reached += length
        }
        return found
    }

    private func builder(_ world: GameWorld, level: Bool = false) -> Map3DScene.Builder {
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        if level { builder.trackCover.cant = Map3DSceneCant() }
        _ = builder.addTrack(snapshot)
        return builder
    }

    private func mesh(_ world: GameWorld, level: Bool = false) -> Map3DMesh {
        builder(world, level: level).chunks().reduce(into: Map3DMesh()) { $0.append($1.mesh) }
    }

    // MARK: Which track leans, and how far

    func testEachRegionsTrackIsLaidToItsOwnRules() {
        typealias Region = Map3DTrackCantRegion
        XCTAssertEqual([nil, Self.kansai, Self.helsinki, Self.kowloon].map(Region.init(anchor:)), [.taiwan, .japan, .finland, .hongKong])
        XCTAssertEqual(Profile.of(gauge: .cape, region: .taiwan), .tra)
        XCTAssertEqual(Profile.of(gauge: .shinkansen, region: .taiwan), .thsr)
        XCTAssertEqual(Profile.of(gauge: .standard, region: .taiwan), .metro)
        XCTAssertEqual(Profile.of(gauge: .standard, region: .hongKong), .mtr)
        XCTAssertEqual(Profile.of(gauge: .cape, region: .japan), .japanConventional)
        XCTAssertEqual(Profile.of(gauge: .standard, region: .japan), .japanStandardGauge)
        XCTAssertEqual(Profile.of(gauge: .shinkansen, region: .japan), .shinkansen)
        XCTAssertEqual(Profile.of(gauge: .broad, region: .finland), .finlandVR)
        XCTAssertEqual(Profile.of(gauge: .default, region: .finland), .finlandVR)
        XCTAssertNil(Profile.of(gauge: .forest, region: .taiwan))
        XCTAssertNil(Profile.of(gauge: TrackGauge(rails: [.cape, .standard], loading: .shinkansen), region: .taiwan))
        // The boxes are the map's own (`Map3DRegionLook`), corners and all.
        for latitude in stride(from: Int64(210_000_000), through: 710_000_000, by: 5_000_000) {
            for longitude in stride(from: Int64(180_000_000), through: 1_470_000_000, by: 5_000_000) {
                let anchor = GeoAnchor(latitude: latitude, longitude: longitude)!, look = Map3DRegionLook(anchor: anchor)
                XCTAssertEqual(Region(anchor: anchor) == .finland, look.gauge == Map3DTrackGauge.finnish, "\(latitude) \(longitude)")
            }
        }
    }

    /// Seen from above with south down: the left curve leans left, the right
    /// one right, whichever way it is run, always into the curve.
    func testBothCurvesLeanInwardsWhicheverWayTheyAreRun() throws {
        for (gauge, speed, anchor, most) in [(TrackGauge.cape, TrainPerformance.express, GeoAnchor?.none, 105.0), (.standard, .metro, nil, 185),
                                             (.standard, .metro, Self.kowloon, 185), (.cape, .express, Self.kansai, 105), (.broad, .express, Self.helsinki, 150)] {
            let laid = try sCurve(gauge: gauge, speed: speed, anchor: anchor), field = Map3DTrackCantField(world: laid.world)
            XCTAssertFalse(field.isLevel)
            for (edge, centre, sign) in [(laid.edges[1], (800.0, 1_500 - Self.radius), 1.0), (laid.edges[2], (800 + 2 * Self.radius, 1_500 - Self.radius), -1)] {
                var highest = 0.0
                for place in try walk(edge, in: laid.world) where place.at > 150 && place.at < 480 {
                    let lean = try XCTUnwrap(field.lean(x: place.x, y: place.y, z: place.z, dx: place.dx, dy: place.dy), "\(gauge.code) \(place.at)")
                    XCTAssertGreaterThan(lean.signedCantMm * sign, 0)
                    highest = max(highest, abs(lean.signedCantMm))
                    let back = try XCTUnwrap(field.lean(x: place.x, y: place.y, z: place.z, dx: -place.dx, dy: -place.dy))
                    XCTAssertEqual(back.signedCantMm, -lean.signedCantMm)
                    // A car's roof, on the map: towards the curve's middle.
                    let size = hypot(place.dx, place.dy), right = (x: -place.dy / size, y: place.dx / size), up = lean.pose.up
                    let toCentre = (x: centre.0 - place.x / Self.unit, y: centre.1 - place.y / Self.unit)
                    XCTAssertGreaterThan((right.x * toCentre.x + right.y * toCentre.y) * up.lateral, 0)
                    XCTAssertEqual(back.pose.up.lateral, -up.lateral)
                }
                XCTAssertGreaterThan(highest, 60, gauge.code)
                XCTAssertLessThanOrEqual(highest, most, gauge.code)
            }
        }
    }

    /// The cant neither jumps nor ramps faster than 1 in 400, whatever is
    /// asked in between: neither car nor camera jolts.
    func testTheCantRunsSmoothlyTheWholeWay() throws {
        let laid = try sCurve(), field = Map3DTrackCantField(world: laid.world)
        var before: Double?
        for edge in laid.edges {
            for place in try walk(edge, in: laid.world, step: 0.5) {
                let cant = field.lean(x: place.x, y: place.y, z: place.z, dx: place.dx, dy: place.dy)?.signedCantMm ?? 0
                if let before { XCTAssertLessThanOrEqual(abs(cant - before), 0.5 * 1_000 / 400 + 0.05, "\(edge) \(place.at)") }
                before = cant
            }
        }
    }

    /// A platform that ends where the curve begins: level along it and for a
    /// car's length on; and at every node that is more than a joint.
    func testPlatformsTurnoutsYardsAndTheCarBeforeThemAreLevel() throws {
        var laid = try sCurve(platform: 440...600)
        let car = Map3DTrackCantField.carMetres, throat = Map3DTrackCantField.turnoutMetres
        XCTAssertGreaterThanOrEqual(car, 26.4)
        func cant(_ field: Map3DTrackCantField, _ place: (at: Double, x: Double, y: Double, z: Double, dx: Double, dy: Double)) -> Double {
            field.lean(x: place.x, y: place.y, z: place.z, dx: place.dx, dy: place.dy)?.signedCantMm ?? 0
        }
        let field = Map3DTrackCantField(world: laid.world)
        for place in try walk(laid.edges[0], in: laid.world) where place.at > 440 - car { XCTAssertEqual(cant(field, place), 0) }
        let curve = try walk(laid.edges[1], in: laid.world)
        for place in curve where place.at < car - 0.5 { XCTAssertEqual(cant(field, place), 0, accuracy: 1e-6, "\(place.at)") }
        XCTAssertGreaterThan(cant(field, curve[200]), 60, "and the curve past it leans")

        // A siding off the node between the two curves: level 72 m either way,
        // and the siding, which no line runs on, all along.
        let joint = try XCTUnwrap(laid.world.network.edge(laid.edges[1])).to
        let at = try XCTUnwrap(laid.world.network.node(joint)).position
        let end = try laid.world.buildTrackNode(at: WorldCoordinate(x: at.x - Int64(120 * Self.unit), y: at.y - Int64(500 * Self.unit), z: at.z))
        let siding = try laid.world.buildTrackEdge(from: joint, to: end, curve: .cubic(PlanPoint(x: at.x, y: at.y - Int64(200 * Self.unit)),
                                                                                      PlanPoint(x: at.x - Int64(60 * Self.unit), y: at.y - Int64(350 * Self.unit))), gauge: .cape)
        let turnout = Map3DTrackCantField(world: laid.world)
        let length = try XCTUnwrap(curve.last).at
        for place in curve where place.at > length - throat - car + 1 { XCTAssertEqual(cant(turnout, place), 0, accuracy: 1e-6) }
        for place in try walk(laid.edges[2], in: laid.world) where place.at < throat + car - 1 { XCTAssertEqual(cant(turnout, place), 0, accuracy: 1e-6) }
        for place in try walk(siding, in: laid.world) where place.at > 80 { XCTAssertEqual(cant(turnout, place), 0) }
        XCTAssertGreaterThan(cant(turnout, curve[200]), 60)
    }

    func testTrackNoLineRunsOnATramsAndAnOldGaugesAreLevel() throws {
        XCTAssertTrue(Map3DTrackCantField(world: try sCurve(gauge: .standard, speed: .metro, type: .c).world).isLevel, "a tram's")
        var bare = try sCurve()
        bare.world.lines = []
        XCTAssertTrue(Map3DTrackCantField(world: bare.world).isLevel, "a yard's")
        XCTAssertTrue(Map3DTrackCantField(world: try makeWorld()).isLevel)
    }

    /// Nothing, one point, one place twice, no way to look, no number.
    func testOddQuestionsAreAnsweredLevel() throws {
        let laid = try sCurve(), field = Map3DTrackCantField(world: laid.world)
        let on = try walk(laid.edges[1], in: laid.world)[300]
        XCTAssertNotNil(field.lean(x: on.x, y: on.y, z: on.z, dx: on.dx, dy: on.dy))
        XCTAssertNil(field.lean(x: on.x, y: on.y, z: on.z, dx: 0, dy: 0))
        XCTAssertNil(field.lean(x: .nan, y: on.y, z: on.z, dx: 1, dy: 0))
        XCTAssertNil(field.lean(x: on.x, y: on.y, z: on.z, dx: .infinity, dy: 0))
        XCTAssertNil(field.lean(x: on.x, y: on.y, z: on.z, dx: -on.dy, dy: on.dx), "a track across it")
        XCTAssertNil(field.lean(x: on.x, y: on.y, z: on.z + 6 * Self.unit, dx: on.dx, dy: on.dy), "a track over it")
        let point = (x: on.x, y: on.y, z: on.z)
        XCTAssertNil(field.leaning(along: []))
        XCTAssertNil(field.leaning(along: [point]))
        // A place twice, or a stub of a metre: every point has its cant.
        let next = (x: on.x + on.dx / hypot(on.dx, on.dy) * Self.unit, y: on.y + on.dy / hypot(on.dx, on.dy) * Self.unit, z: on.z)
        let short = try XCTUnwrap(field.leaning(along: [point, point, next, next]))
        XCTAssertEqual(short.places.count, short.cants.count)
        XCTAssertTrue(short.cants.allSatisfy { $0 > 60 })
        XCTAssertEqual(try XCTUnwrap(field.leaning(along: [point, next])).places.map(\.piece), [0, 0])
    }

    // MARK: The rails

    /// Every rail laid along the curves, 1 : 1: the inner rail's head where
    /// the level track's is, the outer over it by the cant.
    func testTheInnerRailStaysAndTheOuterRisesByTheCant() throws {
        for (structure, height) in [(TrackStructure.surface, 0.0), (.elevated, 10)] {
            for (gauge, speed, anchor) in [(TrackGauge.cape, TrainPerformance.express, GeoAnchor?.none), (.standard, .metro, nil), (.broad, .express, Self.helsinki)] {
                let laid = try sCurve(gauge: gauge, speed: speed, anchor: anchor, structure: structure, height: height)
                let field = Map3DTrackCantField(world: laid.world), vertices = mesh(laid.world).vertices
                // The track's middle, every 25 cm, in squares of 50 cm.
                let track = Set(try laid.edges.flatMap { try walk($0, in: laid.world, step: 0.25) }.map {
                    [Int(($0.x / Self.unit * 2).rounded(.down)), Int(($0.y / Self.unit * 2).rounded(.down))]
                })
                var checked = 0, highest = 0.0
                // A rail's top: left and right at its start, right and left at its end.
                for at in stride(from: 0, to: vertices.count - 3, by: 4) where vertices[at..<at + 4].allSatisfy({ $0.color == Map3DPalette.railTop }) {
                    let (left, right, far) = (vertices[at].position, vertices[at + 1].position, vertices[at + 3].position)
                    guard (right - left).length < 0.2, (far - left).length > 0.5 else { continue }
                    let way = far - left
                    // The track's middle: half the rail heads' distance off, on one side or the other.
                    let middle = (left + right) * 0.5
                    let level = Map3DPoint(way.x, 0, way.z).normalized!, across = Map3DPoint(-level.z, 0, level.x)
                    let half = Float((try XCTUnwrap(Map3DTrackGauge.drawn(gauge, map: Map3DTrackGauge.metres(world: laid.world)).first) + Map3DScene.Builder.railWidth) / 2)
                    for side in [Float(-1), 1] {
                        let centre = middle - across * (side * half)
                        guard track.contains([Int((centre.x * 2).rounded(.down)), Int((centre.z * 2).rounded(.down))]) else { continue }
                        guard let lean = field.lean(x: Double(centre.x) * Self.unit, y: Double(centre.z) * Self.unit, z: height * Self.unit,
                                                    dx: Double(way.x), dy: Double(way.z)), abs(lean.signedCantMm) > 1 else { continue }
                        let rails = Float(height) + Map3DScene.railLift, gc = lean.profile.railCentreMm / 2_000
                        // The rail's head at half the rail centres' distance, off its own two edges.
                        let a = Double((left - centre).dot(across)), b = Double((right - centre).dot(across))
                        let head = Double(left.y - rails) + (Double(side) * gc - a) / (b - a) * Double(right.y - left.y)
                        let isOuter = Double(side) * lean.signedCantMm > 0
                        guard abs(abs(a + b) / 2 - Double(half)) < 0.02 else { continue }
                        XCTAssertEqual(head, isOuter ? abs(lean.signedCantMm) / 1_000 : 0, accuracy: isOuter ? 0.002 : 0.001,
                                       "\(gauge.code) \(structure) \(centre) \(side) \((far - left).length)")
                        highest = max(highest, isOuter ? head : 0)
                        checked += 1
                    }
                }
                XCTAssertGreaterThan(checked, 100, gauge.code)
                XCTAssertGreaterThan(highest, 0.06, gauge.code)
            }
        }
    }

    /// The straights and the platforms are drawn as they were, to the bit,
    /// and so is every world with no line on a curve.
    func testLevelTrackIsDrawnToTheBitAsItWas() throws {
        let laid = try sCurve(structure: .elevated, height: 10)
        func straights(_ mesh: Map3DMesh) -> [Map3DVertex] { mesh.vertices.filter { $0.x < 650 || $0.x > 1_850 } }
        let leaning = mesh(laid.world), level = mesh(laid.world, level: true)
        XCTAssertGreaterThan(straights(level).count, 500)
        let (now, was) = (straights(leaning), straights(level))
        XCTAssertEqual(now.count, was.count)
        for (a, b) in zip(now, was) where a != b { return XCTFail("\(a) was \(b)") }
        XCTAssertNotEqual(leaning.vertices.count, level.vertices.count)
        var bare = laid.world
        bare.lines = []
        let quiet = mesh(bare), quietLevel = mesh(bare, level: true)
        XCTAssertEqual(quiet.vertices, quietLevel.vertices)
        XCTAssertEqual(quiet.indices, quietLevel.indices)
    }

    /// What is drawn at every distance gains the ramps' few points only.
    func testTheFarViewCostsNextToNothingMore() throws {
        for (structure, height) in [(TrackStructure.surface, 0.0), (.elevated, 10)] {
            let laid = try sCurve(structure: structure, height: height)
            func far(_ level: Bool) -> (base: Int, far: Int) {
                builder(laid.world, level: level).chunks().reduce((0, 0)) { ($0.0 + $1.baseIndexCount / 3, $0.1 + $1.far.indices.count / 3) }
            }
            let (now, before) = (far(false), far(true))
            print("decision 2349 far triangles, \(structure): \(before) -> \(now)")
            XCTAssertEqual(now.far, before.far)
            XCTAssertLessThanOrEqual(Double(now.base), Double(before.base) * 1.05)
        }
    }

    // MARK: The trains

    /// A car's wheels, half the rail heads' distance out on each side under
    /// its middle, on the heads of the rails there.
    func testACarsWheelsStandOnBothRails() throws {
        for (gauge, speed, anchor) in [(TrackGauge.cape, TrainPerformance.express, GeoAnchor?.none), (.standard, .metro, nil), (.broad, .express, Self.helsinki)] {
            let field = Map3DTrackCantField(world: try sCurve(gauge: gauge, speed: speed, anchor: anchor).world)
            let model = Map3DModelPack.standard.models[0]
            for edge in 1...2 {
                for (direction, offset) in [(TrackEdgeDirection.forward, 200.0), (.forward, 330), (.backward, 300)] {
                    let laid = try sCurve(gauge: gauge, speed: speed, anchor: anchor, at: (edge, direction, offset))
                    let scene = Map3DScene(world: laid.world)
                    let frame = Map3DTrains.frame(TrainMotion(world: laid.world, time: 0), progress: 1, heights: .init(world: laid.world), in: scene,
                                                  models: nil, eye: nil, headlamp: laid.train)
                    let car = try XCTUnwrap(frame.heads.first?.rideCars.first), pose = try XCTUnwrap(car.lean)
                    let middle = (car.front + car.back) * 0.5, way = car.front - car.back
                    let at = (x: scene.originX + Double(middle.x) * Self.unit, y: scene.originY + Double(middle.z) * Self.unit)
                    let lean = try XCTUnwrap(field.lean(x: at.x, y: at.y, z: Double(middle.y - Map3DScene.railLift) * Self.unit, dx: Double(way.x), dy: Double(way.z)))
                    XCTAssertEqual(pose, lean.pose, "the rails' own")
                    // The model as it is drawn, whichever way round.
                    for turned in [false, true] {
                        let instance = Map3DTrains.instance(of: model, index: 0, from: turned ? car.front : car.back, to: turned ? car.back : car.front,
                                                            stripe: 0, lean: turned ? pose.reversed : pose)
                        let m = instance.transform, x = (model.minimum.x + model.maximum.x) / 2
                        let level = Map3DPoint(way.x, 0, way.z).normalized!, right = Map3DPoint(-level.z, 0, level.x)
                        for side in [-1.0, 1] {
                            let y = Float(side * lean.profile.railCentreMm / 2_000)
                            let wheel = Map3DPoint(m[0] * x + m[4] * y + m[12], m[1] * x + m[5] * y + m[13], m[2] * x + m[6] * y + m[14]) - middle
                            let lateral = Double(wheel.dot(right))
                            // Over an inner rail the head where it was; over the outer, the cant higher.
                            let head = lateral * lean.signedCantMm > 0 ? abs(lean.signedCantMm) / 1_000 : 0
                            XCTAssertEqual(Double(wheel.y), head, accuracy: 0.002)
                        }
                        // Its roof leans into the curve.
                        XCTAssertEqual(m[9] > 0.98, true)
                        XCTAssertGreaterThan(Double(-(Map3DPoint(m[8], m[9], m[10]).dot(right))) * lean.signedCantMm, 0)
                    }
                }
            }
        }
    }

    /// The eye just outside a window stays as far from the car's side when
    /// the car leans, on both sides; the camera itself does not roll.
    func testTheWindowSeatRidesWithTheLean() {
        let way = Map3DPoint(1, 0, 0), left = Map3DPoint(0, 0, -1), right = Map3DPoint(0, 0, 1)
        XCTAssertEqual(Map3DFollow.Pose.Car.place(across: 1.6, to: left, height: 2, facing: way, lean: nil), Map3DPoint(0, 2, -1.6))
        for cant in [105.0, -105] {
            let pose = Cant.pose(signedCantMm: cant, profile: .tra)
            for (out, side) in [(left, -1.0), (right, 1)] {
                let eye = Map3DFollow.Pose.Car.place(across: 1.6, to: out, height: 2, facing: way, lean: pose)
                let wall = pose.placing(Section(lateral: side * 1.46, height: 2))
                let gap = hypot(Double(eye.z) - wall.lateral, Double(eye.y) - wall.height)
                XCTAssertEqual(gap, 0.14, accuracy: 1e-5)
                XCTAssertGreaterThan(Double(eye.z) * side, wall.lateral * side, "outside it")
            }
        }
    }

    // MARK: The scene knows

    func testAFasterLineIsASceneOfItsOwnAndOnlyTheCurvesAreBuiltAgain() throws {
        var laid = try sCurve()
        let before = Map3DTrackCantSignature(world: laid.world), field = Map3DTrackCantField(world: laid.world)
        XCTAssertEqual(before, Map3DTrackCantSignature(world: laid.world))
        XCTAssertTrue(field.differences(from: field).isEmpty)
        try laid.world.setLinePerformance(laid.line, to: .steam)
        XCTAssertNotEqual(before, Map3DTrackCantSignature(world: laid.world))
        let places = Map3DTrackCantField(world: laid.world).differences(from: field)
        XCTAssertFalse(places.isEmpty)
        XCTAssertTrue(places.allSatisfy { $0.x / Self.unit > 700 && $0.x / Self.unit < 1_700 })
    }

    // MARK: Both platforms

    /// System, first curve's radius (m, positive left), second's (0 none),
    /// line speed (km/h), where the platform past the curves starts (m, 0
    /// none), heading (degrees from east towards south) and grade (‰) of the
    /// car, how far along it is (m); then the cant there (mm), the outer
    /// rail's rise (m), and the car's middle (from the level rail's), up and
    /// left, each x, y, z.
    private static let golden = """
    tra 500 0 110 0 224 11 456 105.000000 0.105000 -0.001713 0.052500 0.001774 -0.057247 0.995536 0.075045 -0.692341 -0.093744 0.715455
    tra -300 0 110 0 155 -18 492 -105.000000 0.105000 -0.001042 0.052500 -0.002235 -0.055860 0.995435 -0.077394 0.419228 0.093735 0.903029
    tra 500 -800 110 0 77 -9 770 -105.000000 0.105000 -0.002403 0.052500 0.000555 -0.089332 0.995556 0.029820 0.970269 0.093746 -0.223138
    tra 800 0 90 620 331 -15 501 85.000000 0.085000 -0.000783 0.042500 -0.001413 -0.023714 0.997004 -0.073628 -0.484407 -0.075884 -0.871545
    thsr 6250 0 300 0 284 -2 502 170.000000 0.170000 -0.004689 0.085000 -0.001169 -0.109486 0.993555 -0.029346 -0.964099 -0.113333 -0.240143
    thsr -6250 0 300 0 186 -15 341 -80.000000 0.080000 0.000112 0.040000 -0.001062 -0.009320 0.998465 -0.054607 -0.105175 0.053327 0.993023
    thsr 2500 -6250 250 0 303 -3 750 -115.000000 0.115000 0.001851 0.057500 0.001202 0.065927 0.997052 0.039247 -0.836077 0.076666 -0.543229
    thsr 6250 0 250 620 78 16 580 29.000000 0.029000 0.000137 0.014500 -0.000029 0.015585 0.999685 -0.019665 0.978029 -0.019331 -0.207570
    metro 400 0 80 0 278 -33 440 150.000000 0.150000 -0.003723 0.075000 -0.000523 -0.094460 0.994446 -0.046415 -0.985763 -0.099946 -0.135209
    metro -400 0 60 0 81 7 513 -105.000000 0.105000 -0.001817 0.052500 0.000288 -0.070231 0.997523 0.004054 0.985189 0.069998 -0.156535
    metro 200 -200 60 0 5 -13 754 -150.000000 0.150000 -0.000328 0.075000 0.003745 0.004169 0.994903 0.100747 0.088014 0.099992 -0.991088
    metro 400 0 60 620 226 -31 544 105.000000 0.105000 -0.001323 0.052500 0.001278 -0.071825 0.997068 0.026392 -0.716069 -0.069966 0.694515
    mtr 300 0 80 0 313 6 502 150.000000 0.150000 -0.002749 0.075000 -0.002564 -0.077207 0.994970 -0.063834 -0.727279 -0.099998 -0.679019
    mtr -300 0 100 0 206 -26 483 -150.000000 0.150000 0.001648 0.075000 -0.003379 0.020593 0.994651 -0.101216 -0.438510 0.099966 0.893149
    mtr 300 -600 80 0 346 8 759 -125.000000 0.125000 0.000631 0.062500 0.002531 0.012425 0.996490 0.082787 -0.241727 0.083331 -0.966760
    mtr 600 0 100 620 169 33 552 102.500000 0.102500 0.000335 0.051250 0.001721 0.045339 0.997120 0.060799 0.188151 -0.068296 0.979763
    japanConventional 400 0 95 0 77 8 510 105.000000 0.105000 0.002403 0.052500 -0.000555 0.089556 0.995564 -0.028850 0.970247 -0.093747 -0.223230
    japanConventional -600 0 95 0 304 -14 446 -105.000000 0.105000 0.002045 0.052500 0.001379 0.085516 0.995498 0.040870 -0.824652 0.093741 -0.557818
    japanConventional 600 -600 130 0 173 -26 801 -105.000000 0.105000 -0.000301 0.052500 -0.002448 -0.037109 0.995259 -0.089898 0.118914 0.093718 0.988472
    japanConventional 400 0 95 620 229 -33 534 105.000000 0.105000 -0.001861 0.052500 0.001618 -0.092297 0.995054 0.036723 -0.749357 -0.093699 0.655503
    japanStandardGauge 800 0 110 0 331 -12 414 105.000000 0.105000 -0.000892 0.052500 -0.001609 -0.023468 0.997475 -0.067026 -0.484355 -0.069995 -0.872067
    japanStandardGauge -600 0 110 0 21 23 395 -105.000000 0.105000 -0.000659 0.052500 0.001718 -0.046500 0.997283 0.057131 0.355986 0.069981 -0.931867
    japanStandardGauge 600 -600 110 0 37 27 797 -105.000000 0.105000 -0.001107 0.052500 0.001469 -0.063629 0.997184 0.039701 0.598830 0.069974 -0.797813
    japanStandardGauge 800 0 110 620 324 -2 551 103.000000 0.103000 -0.001041 0.051500 -0.001432 -0.038747 0.997638 -0.056725 -0.586509 -0.068667 -0.807027
    shinkansen 4000 0 270 0 151 -5 379 160.000000 0.160000 0.002074 0.080000 0.003742 0.047365 0.994282 0.095703 0.482510 -0.106665 0.869371
    shinkansen -2500 0 270 0 74 12 385 -160.000000 0.160000 -0.004113 0.080000 0.001179 -0.105823 0.994223 0.017933 0.955425 0.106659 -0.275295
    shinkansen 4000 -4000 270 0 188 9 800 -160.000000 0.160000 0.000596 0.080000 -0.004237 0.023706 0.994255 -0.104383 -0.137428 0.106662 0.984752
    shinkansen 2500 0 320 620 0 1 540 117.750000 0.117750 0.000000 0.058875 -0.002314 -0.000997 0.996914 -0.078500 0.000078 -0.078500 -0.996914
    finlandVR 1500 0 120 0 170 34 477 120.000000 0.120000 0.000391 0.060000 0.002219 0.046393 0.996608 0.067977 0.170649 -0.074957 0.982477
    finlandVR -1500 0 120 0 70 -35 375 -120.000000 0.120000 -0.002117 0.060000 0.000771 -0.058547 0.996573 0.058428 0.937943 0.074954 -0.338592
    finlandVR 600 -600 120 0 23 -24 782 -150.000000 0.150000 -0.001377 0.075000 0.003243 -0.014643 0.995309 0.095631 0.391081 0.093723 -0.915572
    finlandVR 600 0 200 620 42 30 539 135.000000 0.135000 0.001909 0.067500 -0.002120 0.034253 0.995986 -0.082696 0.668625 -0.084337 -0.738802
    """

    /// 300 m straight, a 300 m curve, the other after it, 300 m straight;
    /// a point every 5 m.
    static func track(_ first: Double, _ second: Double) -> [Map3DTrackCant.Point] {
        var x = 0.0, y = 0.0, heading = 0.0
        var points = [Map3DTrackCant.Point(x: 0, y: 0)]
        for step in 0..<240 {
            let radius = step < 60 || step >= 180 ? 0 : step < 120 ? first : second
            // South is down, so a left turn takes the heading back.
            let turn = radius == 0 ? 0 : -5 / radius
            x += 5 * cos(heading + turn / 2)
            y += 5 * sin(heading + turn / 2)
            heading += turn
            points.append(Map3DTrackCant.Point(x: x, y: y))
        }
        return points
    }

    private static let systems: [String: Profile] = [
        "tra": .tra, "thsr": .thsr, "metro": .metro, "mtr": .mtr, "japanConventional": .japanConventional,
        "japanStandardGauge": .japanStandardGauge, "shinkansen": .shinkansen, "finlandVR": .finlandVR,
    ]

    /// The inputs of the table, from a fixed seed.
    private static func cases() -> [String] {
        var state: UInt64 = 2_349
        func next(_ count: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(count))
        }
        let own: [(String, [Int], [Int])] = [
            ("tra", [300, 500, 800], [90, 110, 130]), ("thsr", [2_500, 6_250], [250, 300]), ("metro", [200, 400], [60, 80]), ("mtr", [300, 600], [80, 100]),
            ("japanConventional", [400, 600], [95, 130]), ("japanStandardGauge", [600, 800], [110]), ("shinkansen", [2_500, 4_000], [270, 320]),
            ("finlandVR", [600, 1_500], [120, 200]),
        ]
        return own.flatMap { system, radii, speeds in
            // Left, right, an S, and a platform just past the curve.
            (0..<4).map { shape in
                let first = radii[next(radii.count)] * (shape == 1 ? -1 : 1), second = shape == 2 ? -radii[next(radii.count)] : 0
                let platform = shape == 3 ? 620 : 0
                let at = shape == 2 ? 750 + next(60) : shape == 3 ? 480 + next(140) : 340 + next(200)
                return "\(system) \(first) \(second) \(speeds[next(speeds.count)]) \(platform) \(next(360)) \(next(70) - 35) \(at)"
            }
        }
    }

    private static func row(_ input: String) -> [Double] {
        let words = input.split(separator: " ").map(String.init), numbers = words.dropFirst().map { Double($0)! }
        let zones = numbers[3] > 0 ? [Map3DTrackCant.ZeroZone(start: numbers[3] - 27, end: numbers[3] + 200)] : []
        let layout = Map3DTrackCant.layout(along: track(numbers[0], numbers[1]), lineSpeedKmh: numbers[2], profile: systems[words[0]]!, zeroZones: zones)
        // As both platforms are told it: in quarters of a millimetre.
        let cant = (layout.signedCantMm(at: numbers[6]) * 4).rounded() / 4
        let pose = Map3DTrackCant.pose(signedCantMm: cant, profile: systems[words[0]]!)
        let heading = numbers[4] * .pi / 180
        let way = Map3DPoint(Float(cos(heading) * 10), Float(numbers[5] / 100), Float(sin(heading) * 10))
        let model = Map3DModelPack.standard.models[0], middle = (model.minimum.x + model.maximum.x) / 2
        let m = Map3DTrains.instance(of: model, index: 0, from: way * -1, to: way, stripe: 0, lean: pose).transform
        let centre = (0..<3).map { Double(m[$0] * middle + m[12 + $0]) }
        return [cant, pose.outerRailLiftMetres] + centre + (8..<11).map { Double(m[$0]) } + (4..<7).map { Double(m[$0]) }
    }

    func testTheGoldenTableOfRailsAndCars() throws {
        let cases = Self.cases()
        let rows = Self.golden.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }.filter { $0.count == 19 }
        if rows.count != cases.count {
            for input in cases { print("GOLDEN \(input) " + Self.row(input).map { String(format: "%.6f", $0) }.joined(separator: " ")) }
        }
        XCTAssertEqual(rows.map { $0.prefix(8).joined(separator: " ") }, cases)
        for (row, input) in zip(rows, cases) {
            for (value, made) in zip(row.dropFirst(8).map { Double($0)! }, Self.row(input)) { XCTAssertEqual(made, value, accuracy: 1e-5, input) }
        }
        XCTAssertTrue(rows.contains { Double($0[8])! > 50 } && rows.contains { Double($0[8])! < -50 }, "both ways")
        XCTAssertGreaterThan(rows.count { Double($0[8])! != 0 }, 20)
    }
}
