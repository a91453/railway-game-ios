import Foundation
@testable import GameCore
@testable import GameCoreC
@testable import GamePresentation
import Map3DTrackLayout
import XCTest

/// Decision 2349: Android's curved track leans as iOS's does, and what it
/// tells of each car (`flags`, bits 3 to 15) stands the car on it.
final class Scene3DTrackCantTests: XCTestCase {
    private typealias Vertex = RGVertex3D
    private static let unit = Double(WorldCoordinate.unitsPerMetre)

    /// 600 m east, a quarter turn left of 400 m, one right, 600 m east, a
    /// platform at each end and a train of 3 cars on a line between them.
    private func sCurve(gauge: TrackGauge = .cape, speed: TrainPerformance = .express, structure: TrackStructure = .surface,
                        height: Double = 0, at place: (edge: Int, direction: TrackEdgeDirection, metres: Double) = (1, .forward, 400)) throws -> (world: GameWorld, edges: [TrackEdgeID], line: LineID, train: TrainID) {
        var world = GameWorld(bounds: try WorldBounds(width: 192_000, height: 128_000), economy: GameEconomy(balance: 100_000_000_000))
        let r = 400.0, k = r * 0.5522847
        func plan(_ x: Double, _ y: Double) -> PlanPoint { PlanPoint(x: Int64((x * Self.unit).rounded()), y: Int64((y * Self.unit).rounded())) }
        let nodes = try [(200, 1_500), (800, 1_500), (1_200, 1_100), (1_600, 700), (2_200, 700)].map { x, y in
            try world.buildTrackNode(at: WorldCoordinate(x: plan(x, y).x, y: plan(x, y).y, z: Int64(height * Self.unit)))
        }
        let curves: [TrackCurve] = [.straight, .cubic(plan(800 + k, 1_500), plan(1_200, 1_100 + k)), .cubic(plan(1_200, 1_100 - k), plan(1_600 - k, 700)), .straight]
        var edges: [TrackEdgeID] = []
        for (index, curve) in curves.enumerated() {
            edges.append(try world.buildTrackEdge(from: nodes[index], to: nodes[index + 1], curve: curve, structure: structure, gauge: gauge))
        }
        let west = try world.buildStation(named: "West", at: plan(320, 1_510)).id, east = try world.buildStation(named: "East", at: plan(2_000, 710)).id
        try world.addTrackPlatform(west, on: edges[0], from: Int64(50 * Self.unit), to: Int64(200 * Self.unit))
        try world.addTrackPlatform(east, on: edges[3], from: Int64(350 * Self.unit), to: Int64(500 * Self.unit))
        let line = try world.createLine(named: "S", stops: [west, east]).id
        try world.setLinePerformance(line, to: speed)
        let train = try world.purchaseTrain(named: "S 1").id
        try world.setTrainCars(train, to: 3)
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edges[place.edge], direction: place.direction), offset: Int64(place.metres * Self.unit)))
        try world.assignTrain(train, to: line)
        return (world, edges, line, train)
    }

    private func build(_ world: GameWorld, cant: Map3DTrackCantField? = nil) -> Scene3DMesh {
        Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 6_000, cant: cant)
    }

    /// The four corners of each rail's top: left and right at its start,
    /// right and left at its end.
    private func railTops(of mesh: Scene3DMesh) -> [[Vertex]] {
        let rails = mesh.vertices.filter { $0.color == Scene3DPalette.railTop }
        return stride(from: 0, to: rails.count - 3, by: 4).map { Array(rails[$0..<$0 + 4]) }
    }

    /// The rails that lie `half` a metre off a track's middle turn about the
    /// inner rail's head by the cant there, to the height the car's wheels are.
    func testTheRailsTurnAboutTheInnerOneByTheCant() throws {
        for (structure, height) in [(TrackStructure.surface, 0.0), (.elevated, 12)] {
            for (gauge, speed) in [(TrackGauge.cape, TrainPerformance.express), (.standard, .metro)] {
                let (world, _, _, _) = try sCurve(gauge: gauge, speed: speed, structure: structure, height: height)
                let field = Map3DTrackCantField(world: world), origin = Scene3DBuilder.sceneOrigin(of: world)
                var checked = 0, highest = 0.0, widest = 0.0
                for top in railTops(of: build(world)) {
                    let x = Double(top[0].x + top[1].x) / 2, z = Double(top[0].z + top[1].z) / 2, y = Double(top[0].y + top[1].y) / 2
                    let dx = Double(top[3].x - top[0].x), dz = Double(top[3].z - top[0].z), size = hypot(dx, dz)
                    guard size > 0.2 else { continue }
                    let across = (x: -dz / size, z: dx / size)
                    for side in [-1.0, 1] {
                        let at = (x: x - across.x * side * 0.72, z: z - across.z * side * 0.72)
                        guard let lean = field.lean(x: origin.x + at.x * Self.unit, y: origin.y + at.z * Self.unit, z: height * Self.unit, dx: dx, dy: dz),
                              abs(lean.signedCantMm) > 1 else { continue }
                        let stood = lean.pose.placing(.init(lateral: side * 0.72, height: 0)).height
                        // On the ground the rails follow the land drawn; on a viaduct they are at its height.
                        if structure == .elevated { XCTAssertEqual(y - height - Double(Scene3DBuilder.railLift), stood, accuracy: 0.002) }
                        let slope = Double(top[1].y - top[0].y) / hypot(Double(top[1].x - top[0].x), Double(top[1].z - top[0].z))
                        XCTAssertEqual(slope, tan(lean.pose.rollRadians), accuracy: 0.002, "\(gauge.code)")
                        highest = max(highest, stood)
                        widest = max(widest, abs(lean.signedCantMm))
                        checked += 1
                    }
                }
                XCTAssertGreaterThan(checked, 200, gauge.code)
                XCTAssertGreaterThan(highest, 0.06)
                XCTAssertGreaterThan(widest, 60)
            }
        }
    }

    /// The same track, trains and mesh with no curve leaning are the old
    /// ones; straights stay so to the bit beside one that leans.
    func testLevelTrackIsTheMeshItWas() throws {
        let (world, _, _, _) = try sCurve(structure: .elevated, height: 12)
        let leaning = build(world), level = build(world, cant: Map3DTrackCantField()), origin = Scene3DBuilder.sceneOrigin(of: world)
        func straights(_ mesh: Scene3DMesh) -> [Vertex] {
            mesh.vertices.filter {
                let x = origin.x / Self.unit + Double($0.x)
                return x < 700 || x > 1_800
            }
        }
        let (now, was) = (straights(leaning), straights(level))
        XCTAssertEqual(now.count, was.count)
        // A straight laid in one piece with the ramp at its end has its far
        // end worked out anew: within a rounding of a `Float` that far out, a tenth of a millimetre.
        for (a, b) in zip(now, was) where a != b {
            XCTAssertEqual([a.color, a.meta], [b.color, b.meta])
            for (x, y) in [(a.x, b.x), (a.y, b.y), (a.z, b.z)] { XCTAssertEqual(x, y, accuracy: 1.3e-4) }
        }
        XCTAssertGreaterThan(leaning.vertices.count, level.vertices.count)
        print("decision 2349 Android triangles: \(level.indices.count / 3) -> \(leaning.indices.count / 3)")
        // What stands on the platforms' own ground is the same to the bit.
        XCTAssertEqual(leaning.vertices.filter { $0.color == Scene3DPalette.platformEdge }, level.vertices.filter { $0.color == Scene3DPalette.platformEdge })
        var bare = world
        bare.lines = []
        XCTAssertEqual(build(bare).vertices, build(bare, cant: Map3DTrackCantField()).vertices)
        // The deck and its parapets are the level ones, vertex for vertex.
        for colour in [Scene3DPalette.concrete, Scene3DPalette.parapet, Scene3DPalette.pier] {
            XCTAssertEqual(leaning.vertices.filter { $0.color == colour }, level.vertices.filter { $0.color == colour })
        }
    }

    /// The ballast banked up under the outer rail lies on the bed, inside a
    /// viaduct's parapets, and under both rails' heads.
    func testTheBankedBallastStaysOnItsDeck() throws {
        let (world, _, _, _) = try sCurve(structure: .elevated, height: 12)
        let level = Set(build(world, cant: Map3DTrackCantField()).vertices.filter { $0.color == Scene3DPalette.ballast }.map { [$0.x, $0.y, $0.z] })
        let banked = build(world).vertices.filter { $0.color == Scene3DPalette.ballast && !level.contains([$0.x, $0.y, $0.z]) }
        XCTAssertGreaterThan(banked.count, 200)
        let rails = Float(12) + Scene3DBuilder.railLift
        for vertex in banked {
            XCTAssertTrue((-0.146 ... 0.05).contains(vertex.y - rails), "\(vertex.y - rails)")
            XCTAssertLessThanOrEqual(abs(vertex.v), 1.9)
            XCTAssertGreaterThan(decodeTangentNormal(tx: vertex.tx, ty: vertex.ty, tz: vertex.tz, tw: vertex.tw).ny, 0.9, "it faces up")
        }
    }

    /// Each car is told the cant of the rails under its middle, seen along
    /// itself, and nothing else of it changes.
    func testEachCarIsToldTheCantUnderIt() throws {
        for (edge, direction, sign) in [(1, TrackEdgeDirection.forward, 1.0), (2, .forward, -1), (1, .backward, -1), (2, .backward, 1)] {
            let (world, _, _, train) = try sCurve(at: (edge, direction, 350))
            let field = Map3DTrackCantField(world: world), origin = Scene3DBuilder.sceneOrigin(of: world)
            let request = QuadCarPoseStream.Request(quadTrains: [train], originX: origin.x, originY: origin.y)
            let level = QuadCarPoseStream.snapshot(world: world, request: request).poses
            let poses = QuadCarPoseStream.snapshot(world: world, request: request, cant: field).poses
            XCTAssertEqual(poses.count, 3)
            for (pose, plain) in zip(poses, level) {
                XCTAssertGreaterThan(pose.signedCantMm * sign, 60)
                XCTAssertEqual(pose.cantSpanMm, 1_120)
                let lean = try XCTUnwrap(field.lean(x: origin.x + Double(pose.centerX) * Self.unit, y: origin.y + Double(pose.centerZ) * Self.unit,
                                                    z: Double(pose.centerY - Scene3DBuilder.railLift) * Self.unit,
                                                    dx: Double(pose.frontX - pose.backX), dy: Double(pose.frontZ - pose.backZ)))
                XCTAssertEqual(pose.signedCantMm, lean.signedCantMm, accuracy: 0.126)
                XCTAssertEqual(pose.flags & 7, plain.flags, "the old flags as they were")
                XCTAssertEqual(plain.flags >> 3, 0)
                XCTAssertEqual([pose.frontX, pose.frontY, pose.frontZ, pose.backX, pose.backY, pose.backZ],
                               [plain.frontX, plain.frontY, plain.frontZ, plain.backX, plain.backY, plain.backZ])
            }
        }
    }

    func testTheCantInACarsFlagsIsReadBackToAQuarterMillimetre() {
        for profile in [Map3DTrackCant.CantProfile.tra, .thsr, .finlandVR] {
            for quarters in stride(from: -720, through: 720, by: 7) {
                let cant = Double(quarters) / 4
                var pose = RGCarPose3DV1(trainID: 1, carIndex: 0, carRole: .single, tunnelVisibility: .visible, modelClass: 0,
                                         flags: RGCarPose3DV1.cantFlags(.init(signedCantMm: cant, profile: profile)),
                                         frontX: 1, frontY: 0, frontZ: 0, backX: 0, backY: 0, backZ: 0)
                XCTAssertEqual(pose.signedCantMm, cant)
                XCTAssertEqual(pose.cantSpanMm, cant == 0 ? 0 : profile.railCentreMm)
                pose.flags |= 7
                XCTAssertEqual(pose.signedCantMm, cant)
            }
        }
        XCTAssertEqual(RGCarPose3DV1.cantFlags(nil), 0)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.size, 36)
    }

    /// Through the C interface: level until the scene's mesh is made, then as
    /// its rails were laid.
    func testTheCarsStandAsTheDrawnMeshDoes() throws {
        let (world, _, _, train) = try sCurve(), box = WorldBox(world: world)
        let handle = Unmanaged.passUnretained(box).toOpaque()
        func cants() -> [Double] {
            var ids = [Int32(train.rawValue)], required: Int32 = 0, seq: UInt64 = 0
            XCTAssertEqual(worldCarPoses3DV1(handle, &ids, 1, 0, 0, nil, nil, 0, &required, &seq), carPoses3DStatusOK)
            let blank = RGCarPose3DV1(trainID: 0, carIndex: 0, carRole: .middle, tunnelVisibility: .hidden, modelClass: 0, flags: 0,
                                      frontX: 0, frontY: 0, frontZ: 0, backX: 0, backY: 0, backZ: 0)
            var poses = [RGCarPose3DV1](repeating: blank, count: Int(required))
            let status = poses.withUnsafeMutableBytes { worldCarPoses3DV1(handle, &ids, 1, 0, seq, nil, $0.baseAddress, required, &required, &seq) }
            XCTAssertEqual(status, carPoses3DStatusOK)
            return poses.map(\.signedCantMm)
        }
        XCTAssertEqual(cants(), [0, 0, 0])
        var vertices: Int32 = 0, indices: Int32 = 0
        XCTAssertEqual(worldSceneMesh(handle, 0, 0, 6_000, nil, 0, nil, 0, &vertices, &indices), 1)
        XCTAssertTrue(cants().allSatisfy { $0 > 60 })
        // A slower line is another mesh, though nothing else changed.
        try box.world.setLinePerformance(box.world.lines[0].id, to: .steam)
        let before = vertices
        XCTAssertEqual(worldSceneMesh(handle, 0, 0, 6_000, nil, 0, nil, 0, &vertices, &indices), 1)
        XCTAssertNotEqual(before, vertices)
    }
}
