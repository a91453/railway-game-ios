@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1337: Zhuifen's, Bao'an's and Jiji's buildings are the
/// studio's (`Map3DClassicStations.swift`), with the kit's grounds round
/// them: nothing of the grounds goes into the building, everything stands
/// on the ground, and on the game's own ground, with their lines bought,
/// none sinks into the slope or stands on air.
@MainActor
final class Map3DClassicStationsTests: XCTestCase {
    static let classic: [Map3DStudioStation] = [.zhuifen, .baoan, .jiji]

    /// The studio's building alone and its grounds, each as triangles.
    private func split(_ own: Map3DStudioStation) throws -> (model: [[Map3DPoint]], grounds: [[Map3DPoint]]) {
        var alone = StationKitBuilder(), whole = StationKitBuilder()
        alone.studioStation(own)
        whole.classicStation(own, back: 7)
        let count = alone.mesh.indices.count
        XCTAssertEqual(Array(whole.mesh.vertices.prefix(alone.mesh.vertices.count)), alone.mesh.vertices, own.name)
        XCTAssertEqual(Array(whole.mesh.indices.prefix(count)), alone.mesh.indices, own.name)
        let all = Self.triangles(whole.mesh)
        return (Array(all.prefix(count / 3)), Array(all.dropFirst(count / 3)))
    }

    func testTheyKeepTheirGroundsAndTheirStudioModels() throws {
        for own in Self.classic {
            XCTAssertTrue(own.keepsKitForecourt)
            XCTAssertTrue(own.backsOnThePlatforms)
            let station = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == own.rawValue })
            XCTAssertEqual(Map3DStudioStation(classic: station.profile), own)
            let (model, grounds) = try split(own)
            XCTAssertEqual(model.count, try XCTUnwrap(own.model()).triangleCount, own.name)
            XCTAssertGreaterThan(grounds.count, 0, own.name)
        }
        XCTAssertFalse(Map3DStudioStation.pingxi.keepsKitForecourt)
        XCTAssertNil(Map3DStudioStation(classic: .timber))
    }

    /// Every piece of the grounds stands on the forecourt's level (0.25)
    /// or above it (but the palm's trunk, planted a few centimetres in),
    /// and none goes into the building by more than the few centimetres a
    /// sign's foot sits into a sloping roof (`allowed`).
    func testTheGroundsStandClearOfTheBuilding() throws {
        let allowed: Float = 0.08
        // The measure itself: a board through a wall, and one on it.
        let wall = [Map3DPoint(0, 0, -1), Map3DPoint(0, 2, -1), Map3DPoint(0, 0, 1)]
        XCTAssertGreaterThan(Self.penetration([Map3DPoint(-0.3, 0.5, 0), Map3DPoint(0.3, 0.5, 0), Map3DPoint(0.3, 0.9, 0.1)], wall), 0.2)
        XCTAssertEqual(Self.penetration([Map3DPoint(0, 0.5, 0), Map3DPoint(0, 0.9, 0), Map3DPoint(0, 0.9, 0.3)], wall), 0)
        for own in Self.classic {
            let (model, grounds) = try split(own)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(grounds.joined().map(\.y).min()), 0.25 - 0.05, own.name)
            let a = model, b = grounds
            var worst: Float = 0, pairs = 0
            for g in b {
                for m in a where Self.boxesOverlap(g, m, by: 0) {
                    let depth = Self.penetration(g, m)
                    if depth > allowed { pairs += 1 }
                    worst = max(worst, depth)
                }
            }
            print("CLASSIC-STATION \(own.name): grounds \(b.count) triangles, deepest into the building \(worst) m")
            XCTAssertEqual(pairs, 0, "\(own.name): grounds into the building (deepest \(worst) m)")
        }
    }

    /// Each stands on the highest of the drawn ground under its house's
    /// outline, on a plinth down to the lowest (`addHouse`): no deeper
    /// than this on the island's slopes.
    static let plinthAtMost: Float = 2

    /// Where the building stands in its house's kit (x across the line,
    /// towards the front, z along it): the model's outline, and the
    /// house's bounds, by which the map places it (``Map3DScene/Builder``'s
    /// `addHouse`: the bounds' back on its foot).
    struct Outline {
        let house: (min: Map3DPoint, max: Map3DPoint)
        let model: (x: ClosedRange<Float>, z: ClosedRange<Float>)

        init(_ own: Map3DStudioStation) throws {
            let station = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == own.rawValue })
            var kit = StationKitBuilder()
            kit.house(station)
            let bounds = try XCTUnwrap(kit.mesh.bounds), model = try XCTUnwrap(own.model())
            house = (bounds.min, bounds.max)
            self.model = (7...7 + model.maximum.y - model.minimum.y, -model.maximum.x...(-model.minimum.x))
        }

        /// The drawn ground over the model's outline, its foot on `foot`
        /// facing `forward`: the ground at its foot, the lowest and the
        /// highest.
        func ground(foot: Map3DPoint, forward: Map3DPoint, on builder: inout Map3DScene.Builder) -> (floor: Float, low: Float, high: Float) {
            let right = forward.cross(.up), middle = (house.min.z + house.max.z) / 2
            var heights: [Float] = []
            for i in 0...24 {
                for j in 0...24 {
                    let x = model.x.lowerBound + (model.x.upperBound - model.x.lowerBound) * Float(i) / 24
                    let z = model.z.lowerBound + (model.z.upperBound - model.z.lowerBound) * Float(j) / 24
                    let p = foot + forward * (x - house.min.x) + right * (z - middle)
                    heights.append(builder.drawnGround(x: p.x, z: p.z))
                }
            }
            return (builder.drawnGround(x: foot.x, z: foot.z), heights.min() ?? 0, heights.max() ?? 0)
        }
    }

    /// Where OpenStreetMap has each building (its outline's middle) and
    /// which way its platforms are (degrees from north): the studio's
    /// `ref/osm-footprints.json` (© OpenStreetMap contributors, ODbL).
    static let surveyed: [Map3DStudioStation: (latitude: Double, longitude: Double, platforms: Double)] = [
        .zhuifen: (24.1205177, 120.5701802, 196.9), .baoan: (22.9329678, 120.2316068, 62.2),
        .jiji: (23.8264702, 120.7848773, 177.0),
    ]

    /// Each stands where it is, its back to its platforms, on the whole
    /// island's drawn ground (Zhuifen's and Bao'an's main lines are not
    /// for sale; a player's line through either draws them there).
    func testTheyStandOnTheDrawnGroundWhereTheyAre() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        for own in Self.classic {
            let at = try XCTUnwrap(Self.surveyed[own])
            let place = frame.worldPosition(latitude: at.latitude, longitude: at.longitude)
            let reach = 300 * metre
            let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
            var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world,
                                             heights: session.heights)
            builder.addGround(water: true)
            // Away from the platforms: x east, z south.
            let bearing = Float((at.platforms + 180) * .pi / 180)
            let forward = Map3DPoint(sinf(bearing), 0, -cosf(bearing))
            let outline = try Outline(own)
            let centre = Map3DPoint(Float(place.x - place.x.rounded()) / Float(metre), 0, Float(place.y - place.y.rounded()) / Float(metre))
            let middle = (outline.house.min.z + outline.house.max.z) / 2
            let modelMiddle = (x: (outline.model.x.lowerBound + outline.model.x.upperBound) / 2,
                               z: (outline.model.z.lowerBound + outline.model.z.upperBound) / 2)
            var foot = centre - forward * (modelMiddle.x - outline.house.min.x) - forward.cross(.up) * (modelMiddle.z - middle)
            let g = outline.ground(foot: foot, forward: forward, on: &builder)
            let house = builder.drawnGroundRange(foot: foot, forward: forward, depth: outline.house.max.x - outline.house.min.x,
                                                 wide: outline.house.max.z - outline.house.min.z)
            foot.y = house.upperBound
            print("CLASSIC-STATION \(own.name) where it is: floor \(foot.y) m (its back's ground \(g.floor) m), building's ground "
                  + "\(g.low)…\(g.high) m, house's \(house.lowerBound)…\(house.upperBound) m, plinth \(foot.y - house.lowerBound) m")
            XCTAssertLessThanOrEqual(g.high, foot.y + 0.01, "\(own.name): the ground over its floor")
            XCTAssertLessThan(foot.y - house.lowerBound, Self.plinthAtMost, "\(own.name): its plinth")
        }
    }

    /// Jiji bought with its line (the Jiji Line, on sale): its building
    /// beside its platforms, on the drawn ground as above, nothing of it
    /// over its platforms' track.
    func testJijiStandsOnTheDrawnGroundWithItsLineBought() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["tra:JIJI"], on: session)
        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let snapshot = world.railwaySnapshot()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let entry = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.jiji.rawValue })
        let stop = try XCTUnwrap(world.stations.first { $0.name == entry.name }, entry.name)
        let place = frame.worldPosition(latitude: entry.latitude, longitude: entry.longitude)
        let reach = 400 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world,
                                         heights: session.heights)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        let laid = builder.state.platforms.laidPlatforms.filter { $0.station == stop.id }
        XCTAssertFalse(laid.isEmpty, "its platforms")
        func away(_ p: Map3DPoint) -> Float { (p.x * p.x + p.z * p.z).squareRoot() }
        let front = try XCTUnwrap(builder.state.stations.stationFronts.min { away($0.centre) < away($1.centre) }, "its building")
        XCTAssertLessThan(away(front.centre), 120, "its building by its place")
        let outline = try Outline(.jiji)
        XCTAssertEqual(front.depth, outline.house.max.x - outline.house.min.x, accuracy: 0.01)
        let foot = front.centre - front.forward * (front.depth / 2)
        let g = outline.ground(foot: foot, forward: front.forward, on: &builder)
        let house = builder.drawnGroundRange(foot: foot, forward: front.forward, depth: front.depth, wide: front.wide)
        print("CLASSIC-STATION 集集 bought: floor \(front.centre.y) m (its back's ground \(g.floor) m), building's ground "
              + "\(g.low)…\(g.high) m, house's \(house.lowerBound)…\(house.upperBound) m, platforms \(laid.count)")
        XCTAssertEqual(front.centre.y, house.upperBound, accuracy: 0.01, "on the highest ground under it")
        XCTAssertLessThanOrEqual(g.high, front.centre.y + 0.01, "the ground over its floor")
        XCTAssertLessThan(front.centre.y - house.lowerBound, Self.plinthAtMost, "its plinth")
        // The plinth: something of the house down at the lowest ground under it.
        let right = front.forward.cross(.up)
        let base = builder.ownColourNear.values.flatMap(\.vertices).filter { v in
            let d = Map3DPoint(v.x, 0, v.z) - Map3DPoint(front.centre.x, 0, front.centre.z)
            return abs(d.dot(front.forward)) <= front.depth / 2 + 0.01 && abs(d.dot(right)) <= front.wide / 2 + 0.01
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(base.map(\.y).min()), house.lowerBound, "its plinth down to the lowest ground")
        // Nothing of the building over its platforms' track.
        let corners = try XCTUnwrap(builder.state.stations.houseFootprints.min { a, b in
            away(a.reduce(.zero, +) * 0.25 - front.centre) < away(b.reduce(.zero, +) * 0.25 - front.centre)
        })
        for platform in laid {
            for point in platform.line { XCTAssertFalse(Self.inside(point, corners), "its building over a platform's track") }
        }
    }

    // MARK: - Geometry

    static func triangles(_ mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { i in
            (i..<i + 3).map { let v = mesh.vertices[Int(mesh.indices[$0])]; return Map3DPoint(v.x, v.y, v.z) }
        }
    }

    static func boxesOverlap(_ a: [Map3DPoint], _ b: [Map3DPoint], by margin: Float) -> Bool {
        for axis in 0..<3 {
            func c(_ p: Map3DPoint) -> Float { axis == 0 ? p.x : axis == 1 ? p.y : p.z }
            let lowA = a.map(c).min()!, highA = a.map(c).max()!, lowB = b.map(c).min()!, highB = b.map(c).max()!
            if min(highA, highB) - max(lowA, lowB) < margin { return false }
        }
        return true
    }

    /// How far two triangles go into each other: 0 when a separating
    /// axis keeps them apart (touching counts as apart, as a sign's back
    /// on a wall); otherwise the shallower of the two ways through, each
    /// the lesser reach of one triangle to either side of the other's
    /// plane (a board 1 cm through a wall: 0.01).
    static func penetration(_ a: [Map3DPoint], _ b: [Map3DPoint]) -> Float {
        let ea = [a[1] - a[0], a[2] - a[1], a[0] - a[2]], eb = [b[1] - b[0], b[2] - b[1], b[0] - b[2]]
        let na = ea[0].cross(ea[1]), nb = eb[0].cross(eb[1])
        var axes = [na, nb]
        for e in ea { for f in eb { axes.append(e.cross(f)) } }
        for axis in axes where axis.length > 1e-6 {
            guard let n = axis.normalized else { continue }
            let pa = a.map { $0.dot(n) }, pb = b.map { $0.dot(n) }
            if pa.max()! < pb.min()! + 1e-5 || pb.max()! < pa.min()! + 1e-5 { return 0 }
        }
        func through(_ t: [Map3DPoint], _ plane: [Map3DPoint], _ normal: Map3DPoint) -> Float {
            guard let n = normal.normalized, normal.length > 1e-6 else { return 0 }
            let d = t.map { ($0 - plane[0]).dot(n) }
            return min(max(d.max()!, 0), max(-d.min()!, 0))
        }
        return min(through(a, b, nb), through(b, a, na))
    }

    static func inside(_ p: Map3DPoint, _ ring: [Map3DPoint]) -> Bool {
        var inside = false
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            if (a.z > p.z) != (b.z > p.z), p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
        }
        return inside
    }
}
