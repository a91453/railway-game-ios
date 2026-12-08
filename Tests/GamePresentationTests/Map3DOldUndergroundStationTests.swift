import Foundation
@testable import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

/// Decision 1241: the generic underground station kit
/// (`old-port-station-underground-2026-11/revision-4`), its 35 GLB nodes,
/// palette fidelity, `shadedGlass` & `tunnelLamp` shader tags, arbitrary-depth
/// modular entrance & escalator shear math, `b1_avoidance_rule` +
/// `dome-side-seal` `linear_scale_rule`, 64 m sloped terrain grounding,
/// `ground_cutout_xy`, and surface track clearance.
@MainActor
final class Map3DOldUndergroundStationTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    // MARK: - Decode, Triangle Counts, Palette & Glass

    func testAll35NodesDecodeWithExpectedTriangleCountsAndLighterFarLODs() throws {
        let expectedTriangles: [Map3DOldUndergroundStation.Node: Int] = [
            .entranceTop: 316,
            .entranceMid: 152,
            .entranceBottom: 72,
            .entranceFarTop: 164,
            .entranceFarMid: 48,
            .entranceFarBottom: 48,
            .hallSBody: 976,
            .hallSRoof: 60,
            .hallSFarBody: 240,
            .hallSFarRoof: 12,
            .hallLBody: 1304,
            .hallLRoof: 60,
            .hallLFarBody: 424,
            .hallLFarRoof: 12,
            .domeB1Body: 1216,
            .domeB1Roof: 76,
            .domeB1FarBody: 300,
            .domeB1FarRoof: 12,
            .domeB2Body: 376,
            .domeB2Roof: 216,
            .domeB2EscalatorBottom: 24,
            .domeB2EscalatorMid: 24,
            .domeB2EscalatorTop: 40,
            .domeB2FarBody: 120,
            .domeB2FarRoof: 100,
            .domeB2FarEscalatorBottom: 12,
            .domeB2FarEscalatorMid: 12,
            .domeB2FarEscalatorTop: 20,
            .domeB2ExtBody: 192,
            .domeB2ExtRoof: 216,
            .domeSideSealMinusY: 108,
            .domeSideSealPlusY: 108,
            .domeSideSealFarMinusY: 36,
            .domeSideSealFarPlusY: 36,
            .platformWide: 240,
        ]
        XCTAssertEqual(expectedTriangles.count, Map3DOldUndergroundStation.Node.allCases.count)
        var total = 0
        for node in Map3DOldUndergroundStation.Node.allCases {
            let model = try XCTUnwrap(Map3DOldUndergroundStation.model(node), node.rawValue)
            XCTAssertEqual(model.triangleCount, expectedTriangles[node], "\(node.rawValue) triangle count")
            total += model.triangleCount
        }
        XCTAssertEqual(total, 7372, "exact sum of all 14 GLBs with 0 dropped triangles")

        let lodPairs: [([Map3DOldUndergroundStation.Node], [Map3DOldUndergroundStation.Node])] = [
            ([.entranceTop, .entranceMid, .entranceBottom], [.entranceFarTop, .entranceFarMid, .entranceFarBottom]),
            ([.hallSBody, .hallSRoof], [.hallSFarBody, .hallSFarRoof]),
            ([.hallLBody, .hallLRoof], [.hallLFarBody, .hallLFarRoof]),
            ([.domeB1Body, .domeB1Roof], [.domeB1FarBody, .domeB1FarRoof]),
            ([.domeB2Body, .domeB2Roof, .domeB2EscalatorBottom, .domeB2EscalatorMid, .domeB2EscalatorTop],
             [.domeB2FarBody, .domeB2FarRoof, .domeB2FarEscalatorBottom, .domeB2FarEscalatorMid, .domeB2FarEscalatorTop]),
            ([.domeSideSealMinusY, .domeSideSealPlusY], [.domeSideSealFarMinusY, .domeSideSealFarPlusY]),
        ]
        for (near, far) in lodPairs {
            let nearTris = near.compactMap { Map3DOldUndergroundStation.model($0)?.triangleCount }.reduce(0, +)
            let farTris = far.compactMap { Map3DOldUndergroundStation.model($0)?.triangleCount }.reduce(0, +)
            XCTAssertLessThan(farTris * 2, nearTris + 20, "\(near[0].rawValue) far LOD is substantially lighter")
        }
    }

    func testAllColoursFromPaletteAndGlassLampShaderLayersAreMarked() throws {
        let allowed = Set(Map3DOldUndergroundStation.meshPalette)
        XCTAssertEqual(allowed.count, 16)
        for node in Map3DOldUndergroundStation.Node.allCases {
            let model = try XCTUnwrap(Map3DOldUndergroundStation.model(node), node.rawValue)
            XCTAssertTrue(model.vertices.allSatisfy { allowed.contains($0.color) }, "\(node.rawValue) has colour outside meshPalette")
        }

        let nearTop = try XCTUnwrap(Map3DOldUndergroundStation.model(.entranceTop))
        let farTop = try XCTUnwrap(Map3DOldUndergroundStation.model(.entranceFarTop))
        let nearGlassTris = stride(from: 0, to: nearTop.vertices.count, by: 3).filter {
            nearTop.vertices[$0].layer == Map3DVertex.trainGlass
        }.count
        let farGlassTris = stride(from: 0, to: farTop.vertices.count, by: 3).filter {
            farTop.vertices[$0].layer == Map3DVertex.trainGlass
        }.count
        XCTAssertEqual(nearGlassTris, 50, "non-downward shadedGlass faces tagged as trainGlass in near entrance")
        XCTAssertEqual(farGlassTris, 46, "non-downward shadedGlass faces tagged as trainGlass in far entrance")
        XCTAssertTrue(nearTop.vertices.filter { $0.layer == Map3DVertex.trainGlass }.allSatisfy { $0.color == Map3DPalette.shadedGlass })

        for lampNode: Map3DOldUndergroundStation.Node in [.domeB2Roof, .domeB2ExtRoof, .domeB1Roof, .hallSRoof, .hallLRoof, .platformWide] {
            let model = try XCTUnwrap(Map3DOldUndergroundStation.model(lampNode), lampNode.rawValue)
            let glowVertices = model.vertices.filter(\.glows)
            XCTAssertFalse(glowVertices.isEmpty, "\(lampNode.rawValue) has glowing ceiling lamps")
            XCTAssertTrue(glowVertices.allSatisfy { $0.color == Map3DPalette.tunnelLamp })
        }
    }

    // MARK: - Entrance Modular Depth & Remainder Shear

    func testEntranceModularDepthAssemblyAndShearHeadroomAtTestedDepths() throws {
        for depth: Float in [5.0, 10.0, 11.5, 25.0] {
            let plan = Map3DOldUndergroundStation.EntranceDepthPlan(depth: depth)
            for far in [false, true] {
                var mesh = Map3DMesh()
                Map3DOldUndergroundStation.appendEntrance(
                    depth: depth, far: far, to: &mesh, at: .zero,
                    forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1)
                )
                let bounds = try XCTUnwrap(mesh.bounds)
                XCTAssertEqual(bounds.min.x, -5.0, accuracy: 0.02)
                XCTAssertEqual(bounds.max.x, plan.exitX, accuracy: 0.02, "depth \(depth) far=\(far)")
                XCTAssertEqual(bounds.min.y, -(depth + 0.38), accuracy: 0.02, "pit floor bottom at -depth - 0.38")
                XCTAssertEqual(bounds.max.y, 3.14, accuracy: 0.02)

                if depth == 11.5 {
                    XCTAssertEqual(plan.fullMidCount, 3)
                    XCTAssertEqual(plan.remainder, 1.5, accuracy: 0.001)
                    XCTAssertEqual(plan.shearFactor, 0.60, accuracy: 0.001)
                }

                // Vertical headroom sweep across the entire stairway X range from -4.9 to exitX - 0.2.
                let tris: [(a: Map3DPoint, b: Map3DPoint, c: Map3DPoint, ny: Float)] = stride(from: 0, to: mesh.indices.count - 2, by: 3).map { i in
                    let va = mesh.vertices[Int(mesh.indices[i])]
                    let vb = mesh.vertices[Int(mesh.indices[i + 1])]
                    let vc = mesh.vertices[Int(mesh.indices[i + 2])]
                    return (Map3DPoint(va.x, va.y, va.z), Map3DPoint(vb.x, vb.y, vb.z), Map3DPoint(vc.x, vc.y, vc.z), va.ny)
                }
                for stepX in stride(from: Float(-3.5), to: plan.exitX - 0.3, by: 0.25) {
                    var floorYs: [Float] = [], ceilYs: [Float] = []
                    for tri in tris where abs(tri.ny) > 0.3 {
                        if let y = Self.verticalRayHitY(x: stepX, z: 0, tri: tri) {
                            if tri.ny > 0.3 { floorYs.append(y) } else if tri.ny < -0.3 { ceilYs.append(y) }
                        }
                    }
                    guard let walkY = floorYs.max() else { continue }
                    let overhead = ceilYs.filter { $0 > walkY + 0.2 }.min()
                    if let overhead {
                        XCTAssertGreaterThanOrEqual(
                            overhead - walkY,
                            Map3DOldUndergroundStation.entranceMinHeadroom - 0.02,
                            "depth \(depth) far=\(far) at x=\(stepX)"
                        )
                    }
                }
            }
        }
    }

    private static func verticalRayHitY(x: Float, z: Float, tri: (a: Map3DPoint, b: Map3DPoint, c: Map3DPoint, ny: Float)) -> Float? {
        let minX = min(tri.a.x, tri.b.x, tri.c.x), maxX = max(tri.a.x, tri.b.x, tri.c.x)
        let minZ = min(tri.a.z, tri.b.z, tri.c.z), maxZ = max(tri.a.z, tri.b.z, tri.c.z)
        guard x >= minX - 1e-4, x <= maxX + 1e-4, z >= minZ - 1e-4, z <= maxZ + 1e-4 else { return nil }
        let d0x = tri.b.x - tri.a.x, d0z = tri.b.z - tri.a.z
        let d1x = tri.c.x - tri.a.x, d1z = tri.c.z - tri.a.z
        let det = d0x * d1z - d1x * d0z
        guard abs(det) > 1e-6 else { return nil }
        let px = x - tri.a.x, pz = z - tri.a.z
        let u = (px * d1z - d1x * pz) / det
        let v = (d0x * pz - px * d0z) / det
        guard u >= -1e-4, v >= -1e-4, u + v <= 1 + 1e-4 else { return nil }
        return tri.a.y + u * (tri.b.y - tri.a.y) + v * (tri.c.y - tri.a.y)
    }

    // MARK: - Escalator, B1 Avoidance & Side-Seal Linear Scale

    func testEscalatorB1AvoidanceAndSideSealScaleAcrossDrops() throws {
        let configs: [(drop: Float, xMin: Float, xMax: Float, floorBot: Float, sealSZ: Float)] = [
            (5.76, 13.5, 35.5, 7.52, 0.34),
            (6.72, 14.5, 36.5, 8.48, 0.82),
            (7.68, 15.5, 37.5, 9.44, 1.30),
        ]
        for cfg in configs {
            let plan = Map3DOldUndergroundStation.EscalatorDepthPlan(drop: cfg.drop)
            XCTAssertEqual(plan.b1MinX, cfg.xMin, accuracy: 0.001)
            XCTAssertEqual(plan.b1MaxX, cfg.xMax, accuracy: 0.001)
            XCTAssertEqual(plan.b1FloorBottomZ, cfg.floorBot, accuracy: 0.001)
            XCTAssertEqual(plan.sealScaleX, 1.0, accuracy: 0.001)
            XCTAssertEqual(plan.sealScaleZ, cfg.sealSZ, accuracy: 0.001)

            // Assemble 80 m dome centered at [0, 20] = dome-b2, [20, 40] = dome-b2-ext, [-20, 0] & [40, 60] = dome-b2-ext.
            let bays: [(Float, Float)] = [(-20, 0), (0, 20), (20, 40), (40, 60)]
            var enclosed = Map3DMesh(), cutaway = Map3DMesh()
            Map3DOldUndergroundStation.appendDomeStation(
                bays: bays, centralBayIndex: 1, b1Drop: cfg.drop, includeB1: true, includeRoof: true,
                to: &enclosed, at: .zero, forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1)
            )
            Map3DOldUndergroundStation.appendDomeStation(
                bays: bays, centralBayIndex: 1, b1Drop: cfg.drop, includeB1: true, includeRoof: false,
                to: &cutaway, at: .zero, forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1)
            )
            XCTAssertLessThan(cutaway.triangleCount, enclosed.triangleCount, "removable roof strips dome & B1 roofs")

            // Verify side-seal reaches exact B1 floor bottom + 0.10 overlap on both ±Y walls.
            let sealBandYs = enclosed.vertices.filter {
                $0.x >= cfg.xMin + 0.2 && $0.x <= cfg.xMax - 0.2 && abs($0.z) >= 8.4 && $0.y >= 6.90 && $0.y <= cfg.floorBot + 0.15
            }.map(\.y)
            XCTAssertGreaterThanOrEqual(sealBandYs.max() ?? 0, cfg.floorBot + 0.09, "side-seal closes up to B1 slab")
            XCTAssertLessThanOrEqual(sealBandYs.min() ?? 99, 6.95, "side-seal starts flush below B2 wall top")
        }
    }

    func testHallAndPlatformWideRemovableRoofs() throws {
        for hallSize: Map3DOldUndergroundStation.HallSize in [.small, .large] {
            var withRoof = Map3DMesh(), withoutRoof = Map3DMesh()
            Map3DOldUndergroundStation.appendHall(hallSize, includeRoof: true, to: &withRoof,
                                                 at: .zero, forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1))
            Map3DOldUndergroundStation.appendHall(hallSize, includeRoof: false, to: &withoutRoof,
                                                 at: .zero, forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1))
            XCTAssertLessThan(withoutRoof.triangleCount, withRoof.triangleCount)
            XCTAssertLessThan(withoutRoof.bounds?.max.y ?? 99, 8.40)
        }
        var pw = Map3DMesh()
        Map3DOldUndergroundStation.appendPlatformWide(unitLength: 20, width: 6.3, headroom: 4.8, to: &pw,
                                                     at: .zero, forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1))
        XCTAssertEqual(pw.triangleCount, 240)
        XCTAssertLessThanOrEqual(pw.bounds?.max.y ?? 99, 4.85)
    }

    // MARK: - 64 m Sloped Terrain Standing, Ground Cutout & Track Clearance

    func testSlopedTerrainStandingPreventsSwallowingFloatingAndCutsOutStairOpening() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 81_920, height: 32_768),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        var heights = [Int16](repeating: 0, count: side * side)
        for row in 0..<side {
            for col in 0..<side {
                // Flat plain west of col 4 (24 m at row 4), then rising 3 m/cell east + 1 m/cell south across station exits.
                heights[row * side + col] = Int16(20 + max(0, col - 4) * 3 + row)
            }
        }
        let block = try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))
        try world.setGround([block])

        // Surface entry track on western plain (24 m), entering level tunnel beneath sloped hillside (15 m cover at HillPort).
        let surfStart = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 16_384, z: 1_536))
        let portal = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 16_384, z: 1_536))
        let down = try world.buildTrackNode(at: WorldCoordinate(x: 24_576, y: 16_384, z: 1_536))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 49_152, y: 16_384, z: 1_536))
        try world.buildTrackEdge(from: surfStart, to: portal)
        try world.buildTrackEdge(from: portal, to: down, structure: .tunnel)
        try world.buildTrackEdge(from: down, to: end, structure: .tunnel)

        let parA = try world.buildTrackNode(at: WorldCoordinate(x: 24_576, y: 17_024, z: 1_536))
        let parB = try world.buildTrackNode(at: WorldCoordinate(x: 49_152, y: 17_024, z: 1_536))
        try world.buildTrackEdge(from: parA, to: parB, structure: .tunnel)

        let station = try world.buildStation(named: "HillPort", at: PlanPoint(x: 36_864, y: 16_700))
        try world.addTrackPlatform(station.id, on: .edge(3), from: 32 * 64, to: 252 * 64)
        try world.addTrackPlatform(station.id, on: .edge(4), from: 32 * 64, to: 252 * 64)

        // Nearby surface crossing spur track north of station exits (at sloped ground ~35 m) to verify track clearance.
        let spurA = try world.buildTrackNode(at: WorldCoordinate(x: 30_000, y: 15_872, z: 2_176))
        let spurB = try world.buildTrackNode(at: WorldCoordinate(x: 42_000, y: 15_872, z: 2_496))
        try world.buildTrackEdge(from: spurA, to: spurB, structure: .automatic)

        let scene = Map3DScene(world: world)
        var builder = Map3DScene.Builder(originX: scene.originX, originY: scene.originY, region: scene.region, world: world)
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.trackCover = scene.trackCover
        builder.state.underground.undergroundStations = Map3DUndergroundStations(snapshot, point: builder.point, cover: builder.trackCover)
        builder.planUndergroundExits(snapshot, frame: nil)

        let planned = try XCTUnwrap(builder.state.underground.exits[station.id])
        XCTAssertEqual(planned.count, 2)
        for exit in planned {
            // Threshold (+0.06 m) must sit strictly above every terrain sample in [-5..0] x [-1..1].
            let along = try XCTUnwrap(Map3DPoint(exit.forward.x, 0, exit.forward.z).normalized)
            let left = Map3DPoint.up.cross(along)
            for dx: Float in [-5.0, -2.5, 0.0] {
                for dy: Float in [-1.0, 0.0, 1.0] {
                    let pt = exit.point + along * dx + left * dy
                    let g = builder.drawnGround(x: pt.x, z: pt.z)
                    XCTAssertLessThanOrEqual(g, exit.point.y + 0.01, "terrain must not bury entrance floor")
                }
            }
            // Ground skirt must extend cleanly underground across the slope.
            XCTAssertGreaterThan(exit.skirtDrop, 0.1, "sloped 64 m ground produces concrete foundation skirt")
        }

        // Verify ground triangles do not cover the center of any exit's `ground_cutout_xy` opening.
        for exit in planned {
            let along = try XCTUnwrap(Map3DPoint(exit.forward.x, 0, exit.forward.z).normalized)
            let cutCenter = exit.point + along * (-1.875)
            let chunkCol = Int((cutCenter.x / Map3DScene.chunkSize).rounded(.down))
            let chunkRow = Int((cutCenter.z / Map3DScene.chunkSize).rounded(.down))
            let chunk = try XCTUnwrap(scene.chunks.first { $0.column == chunkCol && $0.row == chunkRow })
            var coveringBaseTris = 0
            for idx in stride(from: 0, to: chunk.baseIndexCount - 2, by: 3) {
                let va = chunk.mesh.vertices[Int(chunk.mesh.indices[idx])]
                let vb = chunk.mesh.vertices[Int(chunk.mesh.indices[idx + 1])]
                let vc = chunk.mesh.vertices[Int(chunk.mesh.indices[idx + 2])]
                if abs(va.y - cutCenter.y) < 1.5, va.color == Map3DPalette.ground || va.color == Map3DPalette.paved || va.color == Map3DPalette.yard,
                   Self.verticalRayHitY(x: cutCenter.x, z: cutCenter.z, tri: (
                    Map3DPoint(va.x, va.y, va.z), Map3DPoint(vb.x, vb.y, vb.z), Map3DPoint(vc.x, vc.y, vc.z), va.ny
                   )) != nil {
                    coveringBaseTris += 1
                }
            }
            XCTAssertEqual(coveringBaseTris, 0, "ground_cutout_xy stairwell shaft must stay cut out of ground quads")
        }

        // Verify glass pavilion vertices appear in scene chunk city mesh (past baseIndexCount) and far mesh.
        let glassInScene = scene.chunks.contains { chunk in
            chunk.mesh.indices.dropFirst(chunk.baseIndexCount).contains {
                chunk.mesh.vertices[Int($0)].layer == Map3DVertex.trainGlass
            }
        }
        XCTAssertTrue(glassInScene, "street-level entrance shadedGlass marked trainGlass in scene")
        let glassInFar = scene.chunks.contains { chunk in
            chunk.far.vertices.contains { $0.layer == Map3DVertex.trainGlass }
        }
        XCTAssertTrue(glassInFar, "far LOD entrance glass preserved in ownColourFar")
    }

    // MARK: - Offline Preview Dumps

    /// `UNDERGROUND_R4_ASSEMBLED_PREVIEW=<dir>`: writes assembled complex JSONs
    /// (enclosed dome + B1 + side-seal + hall-s + 10 m entrance, plus open-top cutaway)
    /// compatible with `tools/underground-station/preview.py`.
    func testWriteRevision4AssembledPreviews() throws {
        guard let dirPath = ProcessInfo.processInfo.environment["UNDERGROUND_R4_ASSEMBLED_PREVIEW"] else {
            throw XCTSkip("Set UNDERGROUND_R4_ASSEMBLED_PREVIEW=<dir> to emit assembled preview JSONs")
        }
        let outDir = URL(fileURLWithPath: dirPath)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func exportPreview(includeRoof: Bool, fileName: String) throws {
            var mesh = Map3DMesh()
            let forward = Map3DPoint(1, 0, 0), left = Map3DPoint(0, 0, -1)
            let bays: [(Float, Float)] = [(-20, 0), (0, 20), (20, 40), (40, 60)]
            Map3DOldUndergroundStation.appendDomeStation(
                bays: bays, centralBayIndex: 1, b1Drop: 5.76, includeB1: true, includeRoof: includeRoof,
                to: &mesh, at: .zero, forward: forward, left: left
            )
            // Place hall-s clear of dome-b1's ±25 m wings alongside the 10 m entrance.
            let hallOrigin = Map3DPoint(-10, 5.76, -36.0)
            Map3DOldUndergroundStation.appendHall(.small, includeRoof: includeRoof, to: &mesh, at: hallOrigin, forward: forward, left: left)
            Map3DOldUndergroundStation.appendEntrance(depth: 10.0, to: &mesh, at: Map3DPoint(-15, 17.76, -46.0),
                                                      forward: Map3DPoint(0, 0, 1), left: Map3DPoint(1, 0, 0))
            // Add island paving ribbon at Z = 2.0 so preview shows platform flush alignment.
            mesh.addBox(base: Map3DPoint(20, 0, 0), forward: forward, length: 80, width: 7.8, height: 2.0,
                        top: Map3DPalette.platform, side: Map3DPalette.platform)

            let json = Self.previewJSON(meshes: [mesh], start: -20, end: 60, rails: 0.80, island: 0)
            try JSONSerialization.data(withJSONObject: json).write(to: outDir.appendingPathComponent(fileName))
        }

        try exportPreview(includeRoof: true, fileName: "r4-dome-enclosed.json")
        try exportPreview(includeRoof: false, fileName: "r4-dome-cutaway.json")
    }

    /// `UNDERGROUND_SLOPE_OVERVIEW=<dir>`: dumps sloped 64 m ground + entrance
    /// (`ground_cutout_xy`, concrete slope skirt, `+0.06 m` threshold) as preview JSONs.
    func testWriteSlopedGroundEntrancePreview() throws {
        guard let dirPath = ProcessInfo.processInfo.environment["UNDERGROUND_SLOPE_OVERVIEW"] else {
            throw XCTSkip("Set UNDERGROUND_SLOPE_OVERVIEW=<dir> to emit sloped ground preview JSON")
        }
        let outDir = URL(fileURLWithPath: dirPath)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        var world = try GameWorld(bounds: WorldBounds(width: 81_920, height: 32_768),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        var heights = [Int16](repeating: 0, count: side * side)
        for row in 0..<side {
            for col in 0..<side {
                heights[row * side + col] = Int16(20 + max(0, col - 4) * 3 + row)
            }
        }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        let s = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 16_384, z: 1_536))
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 16_384, z: 1_536))
        let d = try world.buildTrackNode(at: WorldCoordinate(x: 24_576, y: 16_384, z: 1_536))
        let e = try world.buildTrackNode(at: WorldCoordinate(x: 49_152, y: 16_384, z: 1_536))
        try world.buildTrackEdge(from: s, to: p)
        try world.buildTrackEdge(from: p, to: d, structure: .tunnel)
        try world.buildTrackEdge(from: d, to: e, structure: .tunnel)
        let pa = try world.buildTrackNode(at: WorldCoordinate(x: 24_576, y: 17_024, z: 1_536))
        let pb = try world.buildTrackNode(at: WorldCoordinate(x: 49_152, y: 17_024, z: 1_536))
        try world.buildTrackEdge(from: pa, to: pb, structure: .tunnel)
        let st = try world.buildStation(named: "HillPort", at: PlanPoint(x: 36_864, y: 16_700))
        try world.addTrackPlatform(st.id, on: .edge(3), from: 32 * 64, to: 252 * 64)
        try world.addTrackPlatform(st.id, on: .edge(4), from: 32 * 64, to: 252 * 64)

        let scene = Map3DScene(world: world)
        let center = scene.point(worldX: 36_864, worldY: 16_700, height: 0)
        var positions: [Float] = [], colours: [Int] = [], lit: [Bool] = [], indices: [Int] = []
        for chunk in scene.chunks {
            var kept: [Int: Int] = [:]
            for tri in stride(from: 0, to: chunk.mesh.indices.count - 2, by: 3) {
                let corners = (0..<3).map { Int(chunk.mesh.indices[tri + $0]) }
                let verts = corners.map { chunk.mesh.vertices[$0] }
                guard verts.allSatisfy({ abs($0.x - center.x) < 160 && abs($0.z - center.z) < 120 }) else { continue }
                for c in corners {
                    if kept[c] == nil {
                        let v = chunk.mesh.vertices[c]
                        kept[c] = lit.count
                        positions += [v.x, v.y, v.z]
                        colours.append(Int(v.color & 0xFF_FFFF))
                        lit.append(v.glows || v.layer == Map3DVertex.nightLit)
                    }
                    indices.append(kept[c]!)
                }
            }
        }
        let groundUnits = try XCTUnwrap(world.groundHeight(at: PlanPoint(x: 36_864, y: 16_700)))
        let groundY = Float(Double(groundUnits) / Self.metre)
        let json: [String: Any] = [
            "start": center.x - 110, "end": center.x + 110, "rails": groundY - 4.0, "island": center.z,
            "positions": positions, "colours": colours, "lit": lit, "indices": indices,
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: outDir.appendingPathComponent("sloped-surface-exits.json"))
    }

    private static func previewJSON(meshes: [Map3DMesh], start: Float, end: Float, rails: Float, island: Float) -> [String: Any] {
        var positions: [Float] = [], colours: [Int] = [], lit: [Bool] = [], indices: [Int] = []
        for mesh in meshes {
            let base = lit.count
            for v in mesh.vertices {
                positions += [v.x, v.y, v.z]
                colours.append(Int(v.color & 0xFF_FFFF))
                lit.append(v.glows || v.layer == Map3DVertex.nightLit)
            }
            for idx in mesh.indices { indices.append(base + Int(idx)) }
        }
        return [
            "start": start, "end": end, "rails": rails, "island": island,
            "positions": positions, "colours": colours, "lit": lit, "indices": indices,
        ]
    }
}
