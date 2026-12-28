import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2336: the raised roads' expansion joints.
final class Map3DRoadExpansionJointsTests: XCTestCase {
    private typealias Joints = Map3DRoadExpansionJoints
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)
    private static let spacing = Double(Map3DElevatedLook.roadBridge.pierSpacing)

    // MARK: Where they are

    func testAJointEveryThreeOrFourSpans() {
        XCTAssertEqual(Self.spacing, 38)
        for kind in Map3DBaseMap.RoadKind.allCases {
            XCTAssertEqual(Joints.spans(of: kind, isRamp: false), kind == .motorway || kind == .trunk ? 4 : 3, "\(kind)")
            XCTAssertEqual(Joints.spans(of: kind, isRamp: true), 3, "\(kind) ramp")
        }
        for spans in [3, 4] {
            for start in stride(from: 0.0, through: 80, by: 7) {
                for length in stride(from: 0.0, through: 1_500, by: 13) {
                    let end = start + length
                    let stations = Joints.stations(from: start, to: end, spacing: Self.spacing, spans: spans)
                    guard length >= Double(spans) * Self.spacing else {
                        XCTAssertTrue(stations.isEmpty, "\(length) m is less than one unit")
                        continue
                    }
                    for (a, b) in zip(stations, stations.dropFirst()) { XCTAssertEqual(b - a, Double(spans) * 38, accuracy: 1e-6) }
                    for station in stations {
                        XCTAssertGreaterThanOrEqual(station, start + 57 - 1e-6, "clear of the abutment")
                        XCTAssertLessThanOrEqual(station, end - 57 + 1e-6)
                        // Over a pier: the middle of a spacing from the road's start.
                        XCTAssertEqual((station / 38 - 0.5).rounded(), station / 38 - 0.5, accuracy: 1e-6)
                    }
                    // None missing at the far end.
                    if let last = stations.last { XCTAssertGreaterThan(last + Double(spans) * 38, end - 57) }
                    if length >= Double(spans) * 38 + 38 { XCTAssertFalse(stations.isEmpty, "\(start) + \(length)") }
                }
            }
        }
        XCTAssertEqual(Joints.stations(from: 0, to: 600, spacing: 38, spans: 3), [57, 171, 285, 399, 513])
        XCTAssertEqual(Joints.stations(from: 0, to: 600, spacing: 38, spans: 4), [57, 209, 361, 513])
        XCTAssertEqual(Joints.stations(from: 0, to: 600, spacing: 0, spans: 4), [])
    }

    // MARK: On the roads

    private func world() throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        return world
    }

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind = .trunk, level: Int = 1, isRamp: Bool = false) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: isRamp, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds, bridgeLevel: level)
    }

    /// Streets under the viaducts every 100 m, which their decks stand up
    /// over.
    private static let streets = stride(from: 60.0, through: 960, by: 100).map { x in
        Map3DBaseMap.Road(kind: .minor, isRamp: false, points: [Map3DBaseMap.Point(x: x, z: 20), Map3DBaseMap.Point(x: x, z: 1_004)], bounds: bounds, bridgeLevel: 0)
    }

    private func built(_ roads: [Map3DBaseMap.Road]) throws -> Map3DScene.Builder {
        let world = try world(), snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        return builder
    }

    /// The heights of the drawn faces over (`x`, `z`) in the colours of
    /// `wanted`.
    private func heights(over x: Float, _ z: Float, in meshes: [Map3DMesh], where wanted: (Map3DVertex) -> Bool) -> [Float] {
        var found: [Float] = []
        for mesh in meshes {
            for start in stride(from: 0, to: mesh.indices.count, by: 3) {
                let v = (0..<3).map { mesh.vertices[Int(mesh.indices[start + $0])] }
                guard wanted(v[0]) else { continue }
                let (a, b, c) = (v[0], v[1], v[2]), area = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
                guard abs(area) > 1e-6 else { continue }
                let s = ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / area, t = ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / area
                guard s >= -1e-4, t >= -1e-4, s + t <= 1.0001 else { continue }
                found.append(a.y + (b.y - a.y) * s + (c.y - a.y) * t)
            }
        }
        return found
    }

    /// Laid across a long viaduct's lanes and no wider, at the stations'
    /// spacing, a few millimetres over the road and its lines everywhere,
    /// two triangles each, in the near meshes alone.
    func testTheJointsLieOnTheDeck() throws {
        for (kind, apart) in [(Map3DBaseMap.RoadKind.motorway, Float(152)), (.trunk, 152), (.primary, 114)] {
            let builder = try built([road([(12, 512), (1_012, 512)], kind: kind)] + Self.streets), width = kind.width(ramp: false)
            let joints = builder.state.elevated.roadJoints.sorted { $0[0].x < $1[0].x }
            XCTAssertGreaterThanOrEqual(joints.count, kind == .primary ? 6 : 4, "\(kind)")
            let middles = joints.map { ($0[0].x + $0[2].x) / 2 }
            for (a, b) in zip(middles, middles.dropFirst()) { XCTAssertEqual(b - a, apart, accuracy: 0.01, "\(kind)") }
            let near = Array(builder.nearMeshes.values), all = near + Array(builder.meshes.values)
            for (joint, middle) in zip(joints, middles) {
                XCTAssertGreaterThan(middle, 12 + 57 - 0.01)
                XCTAssertLessThan(middle, 1_012 - 57 + 0.01)
                let xs = joint.map(\.x), zs = joint.map(\.z)
                XCTAssertEqual(xs.max()! - xs.min()!, Joints.width, accuracy: 0.001)
                XCTAssertEqual(zs.max()! - zs.min()!, width, accuracy: 0.001)
                for z in stride(from: 512 - width / 2 + 0.05, through: 512 + width / 2 - 0.05, by: 0.37) {
                    let own = try XCTUnwrap(heights(over: middle, z, in: near) { $0.color == Joints.colour }.max())
                    let deck = try XCTUnwrap(heights(over: middle, z, in: all) { $0.color == Map3DPalette.road(kind) }.max())
                    XCTAssertGreaterThan(own - deck, 0.004, "\(kind): over the road")
                    XCTAssertLessThan(own - deck, 0.03, "\(kind): on the road")
                    let under = heights(over: middle, z, in: all) { $0.layer == Map3DVertex.roadMarking && $0.color != Joints.colour }.max()
                    if let under { XCTAssertGreaterThan(own - under, 0.004, "\(kind): over its lines") }
                }
            }
            let drawn = near.map { mesh in mesh.indices.filter { mesh.vertices[Int($0)].color == Joints.colour && mesh.vertices[Int($0)].layer == Map3DVertex.roadMarking }.count }
            XCTAssertEqual(drawn.reduce(0, +), joints.count * 6, "two triangles a joint")
            XCTAssertFalse(builder.meshes.values.contains { $0.vertices.contains { $0.color == Joints.colour && $0.layer == Map3DVertex.roadMarking } }, "none in the far views")
        }
    }

    /// None on a road on the ground, nor on a deck shorter than a unit; on a
    /// bend a joint is square to the road.
    func testWhereThereAreNone() throws {
        XCTAssertTrue(try built([road([(12, 512), (1_012, 512)], level: 0)] + Self.streets).state.elevated.roadJoints.isEmpty)
        XCTAssertTrue(try built([road([(400, 512), (510, 512)])] + Self.streets).state.elevated.roadJoints.isEmpty)
        let bent = try built([road([(100, 100), (500, 300), (900, 900)], kind: .secondary)] + Self.streets).state.elevated.roadJoints
        XCTAssertGreaterThan(bent.count, 3)
        for joint in bent {
            let across = joint[1] - joint[0], along = joint[2] - joint[1]
            XCTAssertEqual(across.x * along.x + across.z * along.z, 0, accuracy: 0.01)
            XCTAssertEqual(across.length, Map3DBaseMap.RoadKind.secondary.width(ramp: false), accuracy: 0.05)
        }
    }

    /// A dark line, not a painted one: near the asphalt's own grey, but told
    /// from it.
    func testItsColourIsQuiet() {
        func light(_ colour: UInt32) -> Float { Float(colour & 0xFF) * 0.3 + Float(colour >> 8 & 0xFF) * 0.59 + Float(colour >> 16 & 0xFF) * 0.11 }
        for kind in Map3DBaseMap.RoadKind.allCases {
            let apart = abs(light(Joints.colour) - light(Map3DPalette.road(kind)))
            print("MEASURE joint against \(kind): \(apart)")
            XCTAssertGreaterThan(apart, 5, "\(kind)")
            XCTAssertLessThan(apart, 60, "\(kind)")
        }
        XCTAssertLessThan(light(Joints.colour), light(Map3DPalette.concrete), "darker than the bridge")
    }

    /// On the real map, within a kilometre of Taipei Main Station: the
    /// elevated roads have them, on their decks, and they cost next to
    /// nothing.
    func testTaipeisElevatedRoadsHaveThem() throws {
        let tiles = try BaseMapTiles(data: Data(contentsOf: Map3DFrameCostReportTests.baseMap.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), reach = 1_000 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: frame.middleX - reach, minY: frame.middleY - reach, maxX: frame.middleX + reach, maxY: frame.middleY + reach)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: frame.middleX, originY: frame.middleY)
        var builder = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        _ = builder.addBaseMap(map)
        let joints = builder.state.elevated.roadJoints
        let triangles = (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).reduce(0) { $0 + $1.indices.count / 3 }
        print("MEASURE Taipei Main, 2 km square: \(joints.count) joints, \(joints.count * 2) of \(triangles) triangles")
        XCTAssertGreaterThan(joints.count, 20)
        XCTAssertLessThan(joints.count * 2 * 200, triangles, "under half a hundredth of the roads' triangles")
        for joint in joints {
            XCTAssertGreaterThan(joint.map(\.y).min()! - builder.openGround(x: joint[0].x, z: joint[0].z), 2, "on a raised deck")
            // Its corners at one height, but for the ground's own slope.
            XCTAssertLessThan(joint.map(\.y).max()! - joint.map(\.y).min()!, 1)
        }
    }
}
