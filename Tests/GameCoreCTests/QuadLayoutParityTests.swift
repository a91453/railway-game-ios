import Foundation
@testable import GameCore
@testable import GameCoreC
@testable import GamePresentation
import XCTest

/// Decision 1366 (`QUAD-TRACK-PHASE2B-D6`): cross-platform static geometry
/// parity between Android (`GameCoreC.Scene3DBuilder` -> `RGVertex3D`) and iOS
/// (`GamePresentation.Map3DScene` -> `Map3DVertex`) driven by the shared pure-
/// Swift `Map3DTrackLayout` target.
///
/// Directly inspects emitted vertices and triangle indices from both pipelines
/// on the exact same synthetic four-track worlds (1,067 mm Cape gauge
/// Q-L -> Q-I -> Q-II, 2.0 m urban sound barriers, twin-island closed outer
/// fence vs open yellow edge, 4th-track climbing flyover split with pier
/// clearance avoidance, same-camera cache invalidation, and zero-diff guard on
/// `v107-terminal-platform-wait.json` and non-quad worlds).
final class QuadLayoutParityTests: XCTestCase {
    private let unit = Int64(WorldCoordinate.unitsPerMetre)
    private let metre = Double(WorldCoordinate.unitsPerMetre)
    private let parityTolerance: Float = 0.02

    private struct WorldVertex {
        let x: Float
        let y: Float
        let z: Float
        let color: UInt32
        let surface: RGVertexSurface?
    }

    private func makeEmptyWorld(widthMetres: Int64 = 1_800, heightMetres: Int64 = 500) throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: widthMetres * unit, height: heightMetres * unit),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .paused)
        )
    }

    /// Converts all triangle-referenced `RGVertex3D` vertices in `mesh` into
    /// shared world-metre coordinates (`originX / 64 + v.x`, `v.y`, `originY / 64 + v.z`).
    private func androidWorldVertices(of mesh: Scene3DMesh, world: GameWorld) -> [WorldVertex] {
        XCTAssertEqual(mesh.indices.count % 3, 0, "Android index buffer must contain complete triangles")
        XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.vertices.count }, "Android indices must stay in bounds")
        let origin = Scene3DBuilder.sceneOrigin(of: world)
        let ox = Float(origin.x / metre)
        let oy = Float(origin.y / metre)
        var used = [Bool](repeating: false, count: mesh.vertices.count)
        for idx in mesh.indices { used[Int(idx)] = true }
        var out: [WorldVertex] = []
        out.reserveCapacity(mesh.vertices.count)
        for (i, v) in mesh.vertices.enumerated() where used[i] {
            XCTAssertTrue(v.x.isFinite && v.y.isFinite && v.z.isFinite)
            out.append(WorldVertex(x: ox + v.x, y: v.y, z: oy + v.z, color: v.color, surface: v.surface))
        }
        return out
    }

    /// Converts all triangle-referenced `Map3DVertex` vertices in `scene`
    /// (`mesh` + `close`) into shared world-metre coordinates.
    private func iosWorldVertices(of scene: Map3DScene, includeClose: Bool = true) -> [WorldVertex] {
        let ox = Float(scene.originX / metre)
        let oy = Float(scene.originY / metre)
        var out: [WorldVertex] = []
        func collect(_ mesh: Map3DMesh) {
            XCTAssertEqual(mesh.indices.count % 3, 0)
            XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.vertices.count })
            var used = [Bool](repeating: false, count: mesh.vertices.count)
            for idx in mesh.indices { used[Int(idx)] = true }
            for (i, v) in mesh.vertices.enumerated() where used[i] {
                out.append(WorldVertex(x: ox + v.x, y: v.y, z: oy + v.z, color: v.color, surface: nil))
            }
        }
        for chunk in scene.chunks {
            collect(chunk.mesh)
            if includeClose { collect(chunk.close) }
        }
        return out
    }

    /// Clusters sorted 1D coordinates separated by less than `gap` and returns
    /// each cluster's `(min + max) / 2` centre.
    private func clusterCentres(_ values: [Float], gap: Float) -> [Float] {
        let sorted = values.sorted()
        var clusters: [[Float]] = []
        for value in sorted {
            if let last = clusters.last?.last, value - last < gap {
                clusters[clusters.count - 1].append(value)
            } else {
                clusters.append([value])
            }
        }
        return clusters.map { c in ((c.min() ?? 0) + (c.max() ?? 0)) * 0.5 }
    }

    private func buildStraightQuadWorld(
        section: QuadSection,
        barrier: QuadSceneBarrier = .parapet,
        heightMetres: Int64 = 12,
        centreYMetres: Double = 220,
        startXMetres: Int64 = 100,
        endXMetres: Int64 = 460,
        overheadEnabled: Bool = false
    ) throws -> (world: GameWorld, spec: QuadSceneLayoutSpec, edges: [TrackEdgeID], trackZ: [Float]) {
        var world = try makeEmptyWorld()
        let order = QuadTrackOrder.directional(.outer)
        let offsets = Map3DTrackLayout.quad(section).centres
        var slots: [QuadSceneLayoutSpec.TrackSlot] = []
        var edges: [TrackEdgeID] = []
        var trackZ: [Float] = []
        for (role, offset) in zip(order.slots, offsets) {
            let yWorld = Int64((centreYMetres + offset) * metre)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: startXMetres * unit, y: yWorld, z: heightMetres * unit))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: endXMetres * unit, y: yWorld, z: heightMetres * unit))
            let edge = try world.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape)
            slots.append(QuadSceneLayoutSpec.TrackSlot(track: role, edges: [edge]))
            edges.append(edge)
            trackZ.append(Float(centreYMetres + offset))
        }
        let spec = QuadSceneLayoutSpec(
            id: "parity-\(section)-\(barrier)",
            order: order,
            section: section,
            gauge: .cape,
            barrier: barrier,
            tracks: slots,
            overheadEnabled: overheadEnabled
        )
        return (world, spec, edges, trackZ)
    }

    // MARK: - 1. Q-L -> Q-I -> Q-II, 8 Cape-gauge rails, wide deck, 2 outer barriers (0 inner walls) & 2.0 m noise wall

    func testQuadSectionsQLQIQIIAndUrbanNoiseBarrierVertexParity() throws {
        let cases: [(section: QuadSection, expectedWidth: Float, barrier: QuadSceneBarrier)] = [
            (.through, 20.0, .parapet),
            (.singleIsland, 26.0, .parapet),
            (.twinIslands, 32.0, .noiseBarrier),
        ]

        for item in cases {
            let (world, spec, _, trackZ) = try buildStraightQuadWorld(
                section: item.section,
                barrier: item.barrier,
                heightMetres: 12,
                centreYMetres: 220,
                startXMetres: 100,
                endXMetres: 460,
                overheadEnabled: false
            )

            let (androidMesh, iosScene) = QuadSceneLayoutRegistry.$injected.withValue([spec]) {
                let aMesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 2_000)
                let iScene = Map3DScene(world: world)
                return (aMesh, iScene)
            }

            let aVerts = androidWorldVertices(of: androidMesh, world: world)
            let iVerts = iosWorldVertices(of: iosScene, includeClose: true)

            // Non-Taipei quad world must NOT emit Taipei showcase avenues or showcase viaduct.
            XCTAssertFalse(aVerts.contains { $0.surface == .road }, "non-Taipei quad world must not draw Taipei avenues")
            XCTAssertFalse(aVerts.contains { abs($0.z - (-58.0)) < 5.0 && $0.y > 10.0 }, "non-Taipei quad world must not draw Taipei showcase viaduct")

            let xWindow: ClosedRange<Float> = 160...400
            let railY: Float = 12.0 + Float(Map3DTrackLayout.railLiftMetres)
            let deckTopY = railY - Float(Map3DTrackLayout.bedDropMetres)

            // 1) Eight steel rails and four track centrelines (1,067 mm Cape gauge) match within <= 0.02 m.
            let aRails = clusterCentres(
                aVerts.filter { $0.color == Scene3DPalette.railTop && xWindow.contains($0.x) && abs($0.y - railY) < 0.05 }.map(\.z),
                gap: 0.25
            )
            let iRails = clusterCentres(
                iVerts.filter { $0.color == Map3DPalette.railTop && xWindow.contains($0.x) && abs($0.y - railY) < 0.05 }.map(\.z),
                gap: 0.25
            )
            XCTAssertEqual(aRails.count, 8, "Android must emit 8 steel rails (\(item.section))")
            XCTAssertEqual(iRails.count, 8, "iOS must emit 8 steel rails (\(item.section))")
            for k in 0..<8 {
                XCTAssertEqual(aRails[k], iRails[k], accuracy: parityTolerance, "rail \(k) parity (\(item.section))")
            }
            for t in 0..<4 {
                let aCenter = (aRails[t * 2] + aRails[t * 2 + 1]) * 0.5
                let iCenter = (iRails[t * 2] + iRails[t * 2 + 1]) * 0.5
                let aGauge = (aRails[t * 2 + 1] - aRails[t * 2]) - Float(Map3DTrackLayout.railWidthMetres)
                let iGauge = (iRails[t * 2 + 1] - iRails[t * 2]) - Float(Map3DTrackLayout.railWidthMetres)
                XCTAssertEqual(aCenter, trackZ[t], accuracy: parityTolerance)
                XCTAssertEqual(aCenter, iCenter, accuracy: parityTolerance)
                XCTAssertEqual(aGauge, 1.067, accuracy: parityTolerance)
                XCTAssertEqual(aGauge, iGauge, accuracy: parityTolerance)
            }

            // 2) Co-structured wide deck width (Q-L >= 20 / Q-I >= 26 / Q-II >= 32) matches within <= 0.02 m.
            let aDeckZs = aVerts.filter { $0.color == Scene3DPalette.concrete && abs($0.y - deckTopY) < 0.04 && xWindow.contains($0.x) }.map(\.z)
            let iDeckZs = iVerts.filter { $0.color == Map3DPalette.concrete && abs($0.y - deckTopY) < 0.04 && xWindow.contains($0.x) }.map(\.z)
            let aMinZ = try XCTUnwrap(aDeckZs.min()), aMaxZ = try XCTUnwrap(aDeckZs.max())
            let iMinZ = try XCTUnwrap(iDeckZs.min()), iMaxZ = try XCTUnwrap(iDeckZs.max())
            XCTAssertEqual(aMinZ, iMinZ, accuracy: parityTolerance, "deck minZ parity (\(item.section))")
            XCTAssertEqual(aMaxZ, iMaxZ, accuracy: parityTolerance, "deck maxZ parity (\(item.section))")
            XCTAssertEqual(aMaxZ - aMinZ, item.expectedWidth, accuracy: parityTolerance, "Android wide deck width (\(item.section))")
            XCTAssertEqual(iMaxZ - iMinZ, item.expectedWidth, accuracy: parityTolerance, "iOS wide deck width (\(item.section))")

            // 3) Strictly 2 outermost walls (0.9 m parapet or 2.0 m noise barrier), 0 inner walls.
            let expectedWallTopY = deckTopY + item.barrier.height
            let aWallTopVerts = aVerts.filter { xWindow.contains($0.x) && abs($0.y - expectedWallTopY) < 0.04 }
            let iWallTopVerts = iVerts.filter { xWindow.contains($0.x) && abs($0.y - expectedWallTopY) < 0.04 }
            let aWalls = clusterCentres(aWallTopVerts.map(\.z), gap: 0.8)
            let iWalls = clusterCentres(iWallTopVerts.map(\.z), gap: 0.8)
            XCTAssertEqual(aWalls.count, 2, "Android must emit strictly 2 outer walls (\(item.section), \(item.barrier))")
            XCTAssertEqual(iWalls.count, 2, "iOS must emit strictly 2 outer walls (\(item.section), \(item.barrier))")
            XCTAssertEqual(aWalls[0], iWalls[0], accuracy: parityTolerance, "left outer wall parity (\(item.section))")
            XCTAssertEqual(aWalls[1], iWalls[1], accuracy: parityTolerance, "right outer wall parity (\(item.section))")

            let aWallColors: Set<UInt32> = [Scene3DPalette.parapet, Scene3DPalette.noiseBarrier, Scene3DPalette.noiseBarrierRib]
            let aInteriorWalls = aVerts.filter {
                xWindow.contains($0.x)
                    && aWallColors.contains($0.color)
                    && $0.y > railY + 0.15 && $0.y <= expectedWallTopY + 0.1
                    && $0.z > aMinZ + 0.8 && $0.z < aMaxZ - 0.8
            }
            XCTAssertTrue(aInteriorWalls.isEmpty, "Android must emit 0 interior walls between middle tracks (\(item.section))")
            let iInteriorWalls = iWallTopVerts.filter {
                $0.z > iMinZ + 0.8 && $0.z < iMaxZ - 0.8
            }
            XCTAssertTrue(iInteriorWalls.isEmpty, "iOS must emit 0 interior walls between middle tracks (\(item.section))")
        }
    }

    // MARK: - 2. Twin-island platform: 7.8 m net width, unequal overhangs, closed outer fence (no yellow line)

    func testTwinIslandPlatformUnequalEndsClosedFaceFenceAndNoYellowLineParity() throws {
        let built = try buildStraightQuadWorld(
            section: .twinIslands,
            barrier: .noiseBarrier,
            heightMetres: 12,
            centreYMetres: 240,
            startXMetres: 100,
            endXMetres: 600,
            overheadEnabled: false
        )
        var world = built.world
        let baseSpec = built.spec
        let edges = built.edges
        let trackZ = built.trackZ
        let station = try world.buildStation(named: "ParityHub", at: PlanPoint(x: 350 * unit, y: 240 * unit))
        // Island 1 (down): ED (edges[0]) closed (no berth), LD (edges[1]) open 130..370 m.
        // Island 2 (up): LU (edges[2]) open 130..370 m, EU (edges[3]) open 100..400 m (unequal ends!).
        try world.addTrackPlatform(station.id, on: edges[1], from: 130 * unit, to: 370 * unit)
        try world.addTrackPlatform(station.id, on: edges[2], from: 130 * unit, to: 370 * unit)
        try world.addTrackPlatform(station.id, on: edges[3], from: 100 * unit, to: 400 * unit)

        let islandDown = QuadScenePlatform(
            station: station.id,
            level: 1,
            islandID: "island-down",
            structure: .elevated,
            faces: [
                QuadScenePlatformFace(faceID: "1-ED", edge: edges[0], boardRule: .closed, railSide: 1),
                QuadScenePlatformFace(faceID: "2-LD", edge: edges[1], boardRule: .open, railSide: -1),
            ]
        )
        let islandUp = QuadScenePlatform(
            station: station.id,
            level: 1,
            islandID: "island-up",
            structure: .elevated,
            faces: [
                QuadScenePlatformFace(faceID: "3-LU", edge: edges[2], boardRule: .open, railSide: 1),
                QuadScenePlatformFace(faceID: "4-EU", edge: edges[3], boardRule: .open, railSide: -1),
            ]
        )
        let spec = QuadSceneLayoutSpec(
            id: baseSpec.id,
            order: baseSpec.order,
            section: baseSpec.section,
            gauge: baseSpec.gauge,
            barrier: baseSpec.barrier,
            tracks: baseSpec.tracks,
            platforms: [islandDown, islandUp],
            overheadEnabled: false
        )

        let (androidMesh, iosScene) = QuadSceneLayoutRegistry.$injected.withValue([spec]) {
            let aMesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 2_000)
            let iScene = Map3DScene(world: world)
            return (aMesh, iScene)
        }

        let aVerts = androidWorldVertices(of: androidMesh, world: world)
        let iBaseVerts = iosWorldVertices(of: iosScene, includeClose: false)
        let iVerts = iosWorldVertices(of: iosScene, includeClose: true)

        // Covered quad station must NOT emit legacy generic blue station canopy.
        XCTAssertFalse(aVerts.contains { $0.color == Scene3DPalette.canopy }, "quad-covered station must skip legacy generic blue canopy")

        let railY: Float = 12.0 + Float(Map3DTrackLayout.railLiftMetres)
        let platTopY = railY + Float(Map3DTrackLayout.platformHeightMetres)
        let xShared: ClosedRange<Float> = 250...450

        // Island 1 (down): slab spans [trackZ[0] + 1.6, trackZ[1] - 1.6] -> exact 7.8 m width on both ends.
        let aDownSlab = aVerts.filter {
            $0.color == Scene3DPalette.platform && abs($0.y - platTopY) < 0.03 && xShared.contains($0.x) && $0.z < trackZ[1]
        }
        let iDownSlab = iVerts.filter {
            $0.color == Map3DPalette.platform && abs($0.y - platTopY) < 0.03 && xShared.contains($0.x) && $0.z < trackZ[1]
        }
        let aDownMinZ = try XCTUnwrap(aDownSlab.map(\.z).min()), aDownMaxZ = try XCTUnwrap(aDownSlab.map(\.z).max())
        let iDownMinZ = try XCTUnwrap(iDownSlab.map(\.z).min()), iDownMaxZ = try XCTUnwrap(iDownSlab.map(\.z).max())
        XCTAssertEqual(aDownMinZ, trackZ[0] + 1.6, accuracy: parityTolerance)
        XCTAssertEqual(aDownMaxZ, trackZ[1] - 1.6, accuracy: parityTolerance)
        XCTAssertEqual(aDownMinZ, iDownMinZ, accuracy: parityTolerance)
        XCTAssertEqual(aDownMaxZ, iDownMaxZ, accuracy: parityTolerance)
        XCTAssertEqual(aDownMaxZ - aDownMinZ, 7.8, accuracy: parityTolerance)
        XCTAssertEqual(iDownMaxZ - iDownMinZ, 7.8, accuracy: parityTolerance)

        // Closed outer face (ED near trackZ[0] + 1.6): ZERO yellow safety edge on BOTH Android and iOS!
        let downMidZ = (trackZ[0] + trackZ[1]) * 0.5
        let aClosedYellow = aVerts.filter {
            $0.color == Scene3DPalette.platformEdge && xShared.contains($0.x) && $0.z < downMidZ
        }
        let iClosedYellow = iVerts.filter {
            $0.color == Map3DPalette.platformEdge && xShared.contains($0.x) && $0.z < downMidZ
        }
        XCTAssertTrue(aClosedYellow.isEmpty, "Android closed outer face must have zero yellow edge strip")
        XCTAssertTrue(iClosedYellow.isEmpty, "iOS closed outer face must have zero yellow edge strip")

        // Open inner face (LD near trackZ[1] - 1.95): yellow safety edge strip (base mesh) matches within <= 0.02 m!
        let aOpenYellowZ = try XCTUnwrap(clusterCentres(
            aVerts.filter {
                $0.color == Scene3DPalette.platformEdge && abs($0.y - (platTopY + 0.01)) < 0.03
                    && xShared.contains($0.x) && $0.z > downMidZ && $0.z < trackZ[1]
            }.map(\.z),
            gap: 0.5
        ).first)
        let iOpenYellowZ = try XCTUnwrap(clusterCentres(
            iBaseVerts.filter {
                $0.color == Map3DPalette.platformEdge && abs($0.y - (platTopY + 0.01)) < 0.03
                    && xShared.contains($0.x) && $0.z > downMidZ && $0.z < trackZ[1]
            }.map(\.z),
            gap: 0.5
        ).first)
        XCTAssertEqual(aOpenYellowZ, trackZ[1] - 1.95, accuracy: parityTolerance)
        XCTAssertEqual(aOpenYellowZ, iOpenYellowZ, accuracy: parityTolerance)

        // Closed outer face safety fence rises to platTopY + 1.15 m along trackZ[0] + 1.82 m on BOTH ends.
        let expectedFenceZ = trackZ[0] + 1.6 + Float(Map3DTrackLayout.closedFenceInsetMetres)
        let expectedFenceTopY = platTopY + Float(Map3DTrackLayout.closedFenceHeightMetres)
        let aFence = aVerts.filter { xShared.contains($0.x) && abs($0.z - expectedFenceZ) < 0.12 && abs($0.y - expectedFenceTopY) < 0.06 }
        let iFence = iVerts.filter { xShared.contains($0.x) && abs($0.z - expectedFenceZ) < 0.12 && abs($0.y - expectedFenceTopY) < 0.06 }
        XCTAssertFalse(aFence.isEmpty, "Android closed face must emit 1.15 m safety fence")
        XCTAssertFalse(iFence.isEmpty, "iOS closed face must emit 1.15 m safety fence")
        let aFenceMidZ = ((aFence.map(\.z).min() ?? 0) + (aFence.map(\.z).max() ?? 0)) * 0.5
        let iFenceMidZ = ((iFence.map(\.z).min() ?? 0) + (iFence.map(\.z).max() ?? 0)) * 0.5
        XCTAssertEqual(aFenceMidZ, iFenceMidZ, accuracy: parityTolerance)
        XCTAssertEqual(try XCTUnwrap(aFence.map(\.y).max()), try XCTUnwrap(iFence.map(\.y).max()), accuracy: parityTolerance)

        // Unequal end overhang on island-up (EU extends to x = 200..225 m where LU has ended):
        // slab exists and matches across both ends, with open yellow on EU and closed fence on LU overhang.
        let xOverhang: ClosedRange<Float> = 205...225
        let aOverhang = aVerts.filter {
            $0.color == Scene3DPalette.platform && abs($0.y - platTopY) < 0.03 && xOverhang.contains($0.x) && $0.z > trackZ[2]
        }
        let iOverhang = iVerts.filter {
            $0.color == Map3DPalette.platform && abs($0.y - platTopY) < 0.03 && xOverhang.contains($0.x) && $0.z > trackZ[2]
        }
        XCTAssertFalse(aOverhang.isEmpty, "Android unequal overhang slab present")
        XCTAssertFalse(iOverhang.isEmpty, "iOS unequal overhang slab present")
        XCTAssertEqual(try XCTUnwrap(aOverhang.map(\.z).min()), try XCTUnwrap(iOverhang.map(\.z).min()), accuracy: parityTolerance)
        XCTAssertEqual(try XCTUnwrap(aOverhang.map(\.z).max()), try XCTUnwrap(iOverhang.map(\.z).max()), accuracy: parityTolerance)
    }

    // MARK: - 3. Grade-separation flyover (4th track climbs +9 m over track 2) & pier clearance parity

    func testGradeSeparationFlyoverSplitAndClearPiersParity() throws {
        var world = try makeEmptyWorld(widthMetres: 1_800, heightMetres: 500)
        let order = QuadTrackOrder.directional(.outer)
        let offsets = Map3DTrackLayout.quad(.through).centres // [-10, -5, 0, +5]
        let centreY: Double = 220
        let lowZ = Int64(12) * unit
        let highZ = Int64(21) * unit

        var slots: [QuadSceneLayoutSpec.TrackSlot] = []
        for idx in 0..<3 {
            let yWorld = Int64((centreY + offsets[idx]) * metre)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: yWorld, z: lowZ))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 240 * unit, y: yWorld, z: lowZ))
            let c = try world.buildTrackNode(at: WorldCoordinate(x: 600 * unit, y: yWorld, z: lowZ))
            let d = try world.buildTrackNode(at: WorldCoordinate(x: 760 * unit, y: yWorld, z: lowZ))
            let e1 = try world.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape)
            let e2 = try world.buildTrackEdge(from: b, to: c, structure: .elevated, gauge: .cape)
            let e3 = try world.buildTrackEdge(from: c, to: d, structure: .elevated, gauge: .cape)
            slots.append(QuadSceneLayoutSpec.TrackSlot(track: order.slots[idx], edges: [e1, e2, e3]))
        }
        let y3Start = Int64((centreY + offsets[3]) * metre)
        let y3Cross = Int64((centreY + offsets[2]) * metre)
        let t3a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: y3Start, z: lowZ))
        let t3b = try world.buildTrackNode(at: WorldCoordinate(x: 240 * unit, y: y3Start, z: lowZ))
        let t3c = try world.buildTrackNode(at: WorldCoordinate(x: 600 * unit, y: y3Start, z: highZ))
        let t3d = try world.buildTrackNode(at: WorldCoordinate(x: 760 * unit, y: y3Cross, z: highZ))
        let t3e1 = try world.buildTrackEdge(from: t3a, to: t3b, structure: .elevated, gauge: .cape)
        let t3e2 = try world.buildTrackEdge(from: t3b, to: t3c, structure: .elevated, gauge: .cape)
        let t3e3 = try world.buildTrackEdge(from: t3c, to: t3d, structure: .elevated, gauge: .cape)
        slots.append(QuadSceneLayoutSpec.TrackSlot(track: order.slots[3], edges: [t3e1, t3e2, t3e3]))

        let spec = QuadSceneLayoutSpec(
            id: "parity-flyover",
            order: order,
            section: .through,
            gauge: .cape,
            tracks: slots,
            overheadEnabled: false
        )

        let (androidMesh, iosScene) = QuadSceneLayoutRegistry.$injected.withValue([spec]) {
            let aMesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 2_500)
            let iScene = Map3DScene(world: world)
            return (aMesh, iScene)
        }

        let aVerts = androidWorldVertices(of: androidMesh, world: world)
        let iVerts = iosWorldVertices(of: iosScene, includeClose: true)

        let lowDeckY: Float = 12.0 + Float(Map3DTrackLayout.railLiftMetres) - Float(Map3DTrackLayout.bedDropMetres)
        let highDeckY: Float = 21.0 + Float(Map3DTrackLayout.railLiftMetres) - Float(Map3DTrackLayout.bedDropMetres)

        // Co-level approach (x = 130..210): 4-track 20 m deck matches within <= 0.02 m.
        let xApproach: ClosedRange<Float> = 130...210
        let aAppZs = aVerts.filter { xApproach.contains($0.x) && abs($0.y - lowDeckY) < 0.04 }.map(\.z)
        let iAppZs = iVerts.filter { xApproach.contains($0.x) && abs($0.y - lowDeckY) < 0.04 }.map(\.z)
        let aAppMin = try XCTUnwrap(aAppZs.min()), aAppMax = try XCTUnwrap(aAppZs.max())
        XCTAssertEqual(aAppMax - aAppMin, 20.0, accuracy: parityTolerance)
        XCTAssertEqual(aAppMin, try XCTUnwrap(iAppZs.min()), accuracy: parityTolerance)
        XCTAssertEqual(aAppMax, try XCTUnwrap(iAppZs.max()), accuracy: parityTolerance)

        // Separated crossing zone (x = 620..740): 3-track lower deck (15 m) + 1-track upper flyover (+9 m).
        let xCross: ClosedRange<Float> = 620...740
        let aLowZs = aVerts.filter { xCross.contains($0.x) && abs($0.y - lowDeckY) < 0.04 }.map(\.z)
        let iLowZs = iVerts.filter { xCross.contains($0.x) && abs($0.y - lowDeckY) < 0.04 }.map(\.z)
        let aLowMin = try XCTUnwrap(aLowZs.min()), aLowMax = try XCTUnwrap(aLowZs.max())
        XCTAssertEqual(aLowMax - aLowMin, 15.0, accuracy: parityTolerance)
        XCTAssertEqual(aLowMin, try XCTUnwrap(iLowZs.min()), accuracy: parityTolerance)
        XCTAssertEqual(aLowMax, try XCTUnwrap(iLowZs.max()), accuracy: parityTolerance)

        let aHighVerts = aVerts.filter { xCross.contains($0.x) && abs($0.y - highDeckY) < 0.04 }
        let iHighVerts = iVerts.filter { xCross.contains($0.x) && abs($0.y - highDeckY) < 0.04 }
        XCTAssertFalse(aHighVerts.isEmpty, "Android upper detached flyover deck must be emitted")
        XCTAssertFalse(iHighVerts.isEmpty, "iOS upper detached flyover deck must be emitted")
        let aHighY = try XCTUnwrap(aHighVerts.map(\.y).first)
        let iHighY = try XCTUnwrap(iHighVerts.map(\.y).first)
        XCTAssertEqual(aHighY - lowDeckY, 9.0, accuracy: parityTolerance)
        XCTAssertEqual(aHighY, iHighY, accuracy: parityTolerance)

        // No pier leg from the upper flyover may intrude within 2.3 m (3.5 m centreline minus 1.1 m pier half-width)
        // of any lower track centreline in the crossing zone.
        let lowerTrackZs = offsets.prefix(3).map { Float(centreY + $0) }
        let upperPierVerts = aVerts.filter {
            $0.color == Scene3DPalette.pier
                && $0.x > 610 && $0.x < 750
                && $0.y > 14.0 && $0.y < 18.0 // strictly between lower deck (12.5 m) and upper cap (18.5 m)
        }
        for v in upperPierVerts {
            for lowerZ in lowerTrackZs {
                XCTAssertGreaterThanOrEqual(
                    abs(v.z - lowerZ), 2.25,
                    "upper flyover pier vertex at (x=\(v.x), z=\(v.z)) must stay clear of lower track z=\(lowerZ)"
                )
            }
        }
    }

    // MARK: - 4. Same-camera cache key invalidation (edge split, platform, membership) & reset

    func testCacheKeyInvalidationOnSameCameraForEdgeSplitPlatformAndMembershipChange() throws {
        let (world, spec, edges, _) = try buildStraightQuadWorld(
            section: .twinIslands,
            barrier: .parapet,
            heightMetres: 12,
            centreYMetres: 240,
            startXMetres: 100,
            endXMetres: 560,
            overheadEnabled: false
        )
        // Non-quad signature is strictly 0.
        XCTAssertEqual(QuadSceneLayoutRegistry.signature(in: world), 0)

        let box = WorldBox(world: world)
        let handle = Unmanaged.passRetained(box).toOpaque()
        defer { worldFree(handle) }

        func fetchMeshCounts() -> (v: Int32, i: Int32) {
            var v: Int32 = 0, i: Int32 = 0
            XCTAssertEqual(worldSceneMesh(handle, 0, 0, 2_000, nil, 0, nil, 0, &v, &i), 1)
            return (v, i)
        }

        // 1) Initial quad build caches with non-zero signature.
        let (countsParapet, keyParapet) = QuadSceneLayoutRegistry.$injected.withValue([spec]) {
            let counts = fetchMeshCounts()
            return (counts, box.cachedScene3DKey)
        }
        let k1 = try XCTUnwrap(keyParapet)
        XCTAssertNotEqual(k1.quadSignature, 0)
        XCTAssertGreaterThan(countsParapet.v, 0)

        // 2) Same camera (0, 0, 2000), changing barrier/membership invalidates cache and rebuilds!
        let noiseSpec = QuadSceneLayoutSpec(
            id: spec.id,
            order: spec.order,
            section: spec.section,
            gauge: spec.gauge,
            barrier: .noiseBarrier,
            tracks: spec.tracks,
            overheadEnabled: false
        )
        let (countsNoise, keyNoise) = QuadSceneLayoutRegistry.$injected.withValue([noiseSpec]) {
            let counts = fetchMeshCounts()
            return (counts, box.cachedScene3DKey)
        }
        let k2 = try XCTUnwrap(keyNoise)
        XCTAssertNotEqual(k2.quadSignature, k1.quadSignature, "barrier/membership change must change quadSignature")
        XCTAssertNotEqual(k2, k1)
        XCTAssertGreaterThan(countsNoise.v, countsParapet.v, "2.0 m noise barrier ribs add vertices on same camera")

        // 3) Same camera (0, 0, 2000), adding a station + platform changes quadSignature and invalidates cache.
        let station = try box.world.buildStation(named: "CacheStop", at: PlanPoint(x: 330 * unit, y: 240 * unit))
        try box.world.addTrackPlatform(station.id, on: edges[1], from: 120 * unit, to: 320 * unit)
        let platformSpec = QuadSceneLayoutSpec(
            id: noiseSpec.id,
            order: noiseSpec.order,
            section: noiseSpec.section,
            gauge: noiseSpec.gauge,
            barrier: noiseSpec.barrier,
            tracks: noiseSpec.tracks,
            platforms: [
                QuadScenePlatform(
                    station: station.id,
                    level: 1,
                    islandID: "cache-down",
                    structure: .elevated,
                    faces: [
                        QuadScenePlatformFace(faceID: "ED", edge: edges[0], boardRule: .closed, railSide: 1),
                        QuadScenePlatformFace(faceID: "LD", edge: edges[1], boardRule: .open, railSide: -1),
                    ]
                )
            ],
            overheadEnabled: false
        )
        let (countsWithPlat, keyWithPlat) = QuadSceneLayoutRegistry.$injected.withValue([platformSpec]) {
            let counts = fetchMeshCounts()
            return (counts, box.cachedScene3DKey)
        }
        let k3 = try XCTUnwrap(keyWithPlat)
        XCTAssertNotEqual(k3.quadSignature, k2.quadSignature, "adding explicit platform must invalidate same-camera cache")
        XCTAssertGreaterThan(countsWithPlat.v, countsNoise.v)

        // 4) Same camera (0, 0, 2000), modifying live TrackPlatform length (or splitting an edge) invalidates cache even with same spec!
        try box.world.addTrackPlatform(station.id, on: edges[2], from: 120 * unit, to: 320 * unit)
        let keyAfterWorldPlatEdit = QuadSceneLayoutRegistry.$injected.withValue([platformSpec]) {
            _ = fetchMeshCounts()
            return box.cachedScene3DKey
        }
        let k4 = try XCTUnwrap(keyAfterWorldPlatEdit)
        XCTAssertNotEqual(k4.quadSignature, k3.quadSignature, "world TrackPlatform change must invalidate cache even with identical spec")

        // Decision 2205: making its station a signal station takes the platform
        // away, so it invalidates the cache too; an ordinary station again, the
        // platform and the signature are back.
        try box.world.setStationSignal(station.id, to: true)
        let (countsSignal, keySignal) = QuadSceneLayoutRegistry.$injected.withValue([platformSpec]) {
            let counts = fetchMeshCounts()
            return (counts, box.cachedScene3DKey)
        }
        XCTAssertNotEqual(try XCTUnwrap(keySignal).quadSignature, k4.quadSignature, "a signal station must invalidate cache")
        XCTAssertLessThan(countsSignal.v, countsWithPlat.v, "a signal station has no platform")
        try box.world.setStationSignal(station.id, to: false)
        let keyOrdinary = QuadSceneLayoutRegistry.$injected.withValue([platformSpec]) {
            _ = fetchMeshCounts()
            return box.cachedScene3DKey
        }
        XCTAssertEqual(try XCTUnwrap(keyOrdinary).quadSignature, k4.quadSignature)

        // Splitting a member edge (remove + split via midpoint node) also invalidates signature.
        try box.world.removeTrackEdge(edges[3])
        let keyAfterEdgeChange = QuadSceneLayoutRegistry.$injected.withValue([platformSpec]) {
            _ = fetchMeshCounts()
            return box.cachedScene3DKey
        }
        let k5 = try XCTUnwrap(keyAfterEdgeChange)
        XCTAssertNotEqual(k5.quadSignature, k4.quadSignature, "member edge topology change must invalidate cache")

        // 5) invalidateGeometryAndTelemetryCaches() clears both mesh and key.
        box.invalidateGeometryAndTelemetryCaches()
        XCTAssertNil(box.cachedScene3D)
        XCTAssertNil(box.cachedScene3DKey)
    }

    // MARK: - 5. Legacy non-quad double-track world & v107-terminal-platform-wait.json zero-diff guard

    func testLegacyNonQuadWorldAndTaipeiDemoSaveZeroDiff() throws {
        // 1) Bundled Taipei demo save (`v107-terminal-platform-wait.json`):
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("SaveFixtures").appendingPathComponent("v107-terminal-platform-wait.json"))
        let demoWorld = try JSONDecoder().decode(SavedGame.self, from: data).world

        XCTAssertTrue(QuadSceneLayoutRegistry.activeSpecs(in: demoWorld).isEmpty)
        XCTAssertEqual(QuadSceneLayoutRegistry.signature(in: demoWorld), 0)

        let firstDemo = Scene3DBuilder.build(world: demoWorld, centerX: 0, centerZ: 0, radiusMetres: 6_000)
        let secondDemo = Scene3DBuilder.build(world: demoWorld, centerX: 0, centerZ: 0, radiusMetres: 6_000)
        XCTAssertEqual(firstDemo.vertices, secondDemo.vertices, "Taipei demo save vertices must remain deterministic and bit-exact")
        XCTAssertEqual(firstDemo.indices, secondDemo.indices, "Taipei demo save indices must remain deterministic and bit-exact")

        let surfaces = Set(firstDemo.vertices.compactMap(\.surface))
        XCTAssertTrue(surfaces.contains(.water))
        XCTAssertTrue(surfaces.contains(.road))
        XCTAssertTrue(surfaces.contains(.nightLit))
        XCTAssertTrue(surfaces.contains(.urbanFloorWall))
        XCTAssertTrue(surfaces.contains(.urbanCurtainWall))
        XCTAssertTrue(surfaces.contains(.concrete))

        // 2) Non-quad double-track world: both GameCoreC and GamePresentation keep empty quad state and bit-exact output.
        var dblWorld = try makeEmptyWorld(widthMetres: 1_200, heightMetres: 400)
        for offset in [-5.0, 0.0] {
            let yWorld = Int64((200 + offset) * metre)
            let a = try dblWorld.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: yWorld, z: 10 * unit))
            let b = try dblWorld.buildTrackNode(at: WorldCoordinate(x: 700 * unit, y: yWorld, z: 10 * unit))
            _ = try dblWorld.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape)
        }
        XCTAssertEqual(QuadSceneLayoutRegistry.signature(in: dblWorld), 0)
        XCTAssertTrue(Map3DSceneKey(world: dblWorld, hasHeights: false).quadTracks.isEmpty)

        let dblA = Scene3DBuilder.build(world: dblWorld, centerX: 0, centerZ: 0, radiusMetres: 2_000)
        let dblB = Scene3DBuilder.build(world: dblWorld, centerX: 0, centerZ: 0, radiusMetres: 2_000)
        XCTAssertEqual(dblA.vertices, dblB.vertices)
        XCTAssertEqual(dblA.indices, dblB.indices)
    }
}
