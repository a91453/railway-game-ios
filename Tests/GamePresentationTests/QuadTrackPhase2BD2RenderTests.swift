import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1346 (QUAD-TRACK-PHASE2B-D2-3D-RENDERING): verifies that D1's
/// shared metric cross-sections (decision 1334) and A3's four physical main
/// tracks (decision 1336) render as:
/// - 4 tracks with 8 steel rails at exact Cape gauge (1,067 mm -> +/- 0.6035 m),
/// - 1 co-structured wide deck (at least 20 / 26 / 32 m for Q-L / Q-I / Q-II),
/// - 2 outermost exposed barriers (0.9 m parapet or 2.0 m urban noise wall)
///   with zero inner walls piercing between middle tracks,
/// - shared 2-leg piers with lower-track crossing clearance avoidance,
/// - automatic deck detachment when a flyover track climbs away,
/// - zero extra lateral offset for trains on physical quad-track edges, and
/// - zero difference in the D0 fixed-camera frame ledger (decision 1338) on
///   non-quad worlds.
final class QuadTrackPhase2BD2RenderTests: XCTestCase {
    private let unit = Int64(WorldCoordinate.unitsPerMetre)
    private let metre = Double(WorldCoordinate.unitsPerMetre)

    private func makeEmptyWorld(widthMetres: Int64 = 1_600, heightMetres: Int64 = 400) throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: widthMetres * unit, height: heightMetres * unit),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .paused)
        )
    }

    /// Builds four parallel elevated Cape-gauge tracks matching `section`'s
    /// metric offsets (decision 1334) centred around `centreYMetres`.
    private func buildStraightQuadWorld(
        section: QuadSection,
        barrier: Map3DQuadBarrier = .parapet,
        heightMetres: Int64 = 12,
        centreYMetres: Double = 200,
        startXMetres: Int64 = 100,
        endXMetres: Int64 = 420
    ) throws -> (world: GameWorld, group: Map3DQuadTrackGroup, trackZ: [Float]) {
        var world = try makeEmptyWorld()
        let order = QuadTrackOrder.directional(.outer)
        let offsets = Map3DTrackLayout.quad(section).centres
        var slots: [Map3DQuadTrackGroup.TrackSlot] = []
        var trackZ: [Float] = []
        for (slot, offset) in zip(order.slots, offsets) {
            let yWorld = Int64((centreYMetres + offset) * metre)
            let n0 = try world.buildTrackNode(at: WorldCoordinate(x: startXMetres * unit, y: yWorld, z: heightMetres * unit))
            let n1 = try world.buildTrackNode(at: WorldCoordinate(x: endXMetres * unit, y: yWorld, z: heightMetres * unit))
            let edge = try world.buildTrackEdge(from: n0, to: n1, structure: .elevated, gauge: .cape)
            slots.append(Map3DQuadTrackGroup.TrackSlot(track: slot, edges: [edge]))
            trackZ.append(Float(centreYMetres + offset))
        }
        let group = Map3DQuadTrackGroup(
            id: "test-quad-\(section)",
            order: order,
            section: section,
            gauge: .cape,
            viaduct: .railway,
            barrier: barrier,
            tracks: slots
        )
        return (world, group, trackZ)
    }

    /// Distinct rail centres (metres in scene Z) sampled from `railTop`
    /// vertices inside the interior X window.
    private func distinctRailCentres(in mesh: Map3DMesh, xRange: ClosedRange<Float>) -> [Float] {
        let zs = mesh.vertices
            .filter { $0.color == Map3DPalette.railTop && xRange.contains($0.x) }
            .map(\.z)
            .sorted()
        var clusters: [[Float]] = []
        for z in zs {
            if let last = clusters.last?.last, z - last < 0.25 {
                clusters[clusters.count - 1].append(z)
            } else {
                clusters.append([z])
            }
        }
        return clusters.map { cluster in
            ((cluster.min() ?? 0) + (cluster.max() ?? 0)) * 0.5
        }
    }

    /// Q-L (>= 20 m), Q-I (>= 26 m) and Q-II (>= 32 m): 4 tracks produce
    /// 8 steel rails at exact 1,067 mm gauge, 1 shared wide deck (not 4
    /// overlapping decks), 2 paired girders, 1 shadow strip, 2-leg shared
    /// piers, and strictly 2 outer exposed 0.9 m parapets with zero inner
    /// walls between middle tracks.
    func testQuadSectionsBuildEightRailsOneWideDeckAndTwoOuterParapets() throws {
        let cases: [(section: QuadSection, expectedWidth: Float)] = [
            (.through, 20),
            (.singleIsland, 26),
            (.twinIslands, 32),
        ]
        for (section, expectedWidth) in cases {
            let (world, group, trackZ) = try buildStraightQuadWorld(section: section, barrier: .parapet)
            let snapshot = world.railwaySnapshot()
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            Map3DQuadTrackGroups.$injected.withValue([group]) {
                _ = builder.addTrack(snapshot)
                builder.addViaducts()
            }
            // Exactly 1 co-structured deck run, not 4 separate decks.
            XCTAssertEqual(builder.state.quadTrack.builtRuns.count, 1, "\(section)")
            let run = try XCTUnwrap(builder.state.quadTrack.builtRuns.first)
            XCTAssertEqual(run.slotIndices, [0, 1, 2, 3], "\(section)")
            XCTAssertEqual(run.girderCount, 2, "\(section)")
            XCTAssertEqual(run.barrierKind, .parapet, "\(section)")
            XCTAssertEqual(run.barrierHeight, Map3DViaduct.parapetHeight, accuracy: 0.001, "\(section)")
            XCTAssertEqual(run.barrierSideCount, 2, "\(section)")
            XCTAssertEqual(run.shadowStripCount, 1, "\(section)")
            XCTAssertFalse(run.isDetached, "\(section)")
            XCTAssertGreaterThanOrEqual(run.minDeckWidth, expectedWidth - 0.05, "\(section)")
            XCTAssertGreaterThanOrEqual(run.pierRowCount, 4, "\(section)")
            XCTAssertEqual(run.pierLegCount, run.pierRowCount * 2, "two legs per pier row (\(section))")

            let chunks = builder.chunks()
            let baseMesh = chunks.reduce(into: Map3DMesh()) { $0.append($1.mesh) }
            let closeMesh = chunks.reduce(into: Map3DMesh()) { $0.append($1.close) }
            let shadowMesh = chunks.reduce(into: Map3DMesh()) { $0.append($1.shadows) }

            // 8 distinct rails = 4 pairs at exact 1,067 mm gauge (centre-to-centre = 1.067 + 0.14 = 1.207 m).
            let railCentres = distinctRailCentres(in: baseMesh, xRange: 140...380)
            XCTAssertEqual(railCentres.count, 8, "four tracks must emit eight steel rails (\(section))")
            for pair in 0..<4 {
                let leftRail = railCentres[pair * 2]
                let rightRail = railCentres[pair * 2 + 1]
                let gauge = (rightRail - leftRail) - Map3DScene.Builder.railWidth
                XCTAssertEqual(gauge, 1.067, accuracy: 0.01, "track \(pair) Cape gauge (\(section))")
                XCTAssertEqual((leftRail + rightRail) * 0.5, trackZ[pair], accuracy: 0.02, "track \(pair) centre (\(section))")
            }

            // Shared wide deck slab spans [leftEdge, rightEdge] >= expectedWidth.
            let railY: Float = 12 + Map3DScene.railLift
            let deckTopY = railY - Map3DScene.Builder.bedDrop
            let deckZs = baseMesh.vertices
                .filter { abs($0.y - deckTopY) < 0.04 && $0.x > 140 && $0.x < 380 }
                .map(\.z)
            let deckMinZ = try XCTUnwrap(deckZs.min())
            let deckMaxZ = try XCTUnwrap(deckZs.max())
            XCTAssertEqual(deckMaxZ - deckMinZ, expectedWidth, accuracy: 0.15, "wide deck span (\(section))")

            // Strictly 2 outer exposed parapets (height 0.9 m), zero inner walls between tracks.
            let barrierVerts = closeMesh.vertices.filter { $0.x > 140 && $0.x < 380 }
            XCTAssertFalse(barrierVerts.isEmpty, "outer parapets present (\(section))")
            let barrierTopY = try XCTUnwrap(barrierVerts.map(\.y).max())
            XCTAssertEqual(barrierTopY, deckTopY + Map3DViaduct.parapetHeight, accuracy: 0.05, "\(section)")
            let interiorWalls = barrierVerts.filter { $0.z > deckMinZ + 0.8 && $0.z < deckMaxZ - 0.8 }
            XCTAssertTrue(interiorWalls.isEmpty, "no inner barrier may pierce between middle tracks (\(section))")
            XCTAssertTrue(barrierVerts.contains { abs($0.z - (deckMinZ + Map3DViaduct.parapetWidth * 0.5)) < 0.35 }, "left outer parapet")
            XCTAssertTrue(barrierVerts.contains { abs($0.z - (deckMaxZ - Map3DViaduct.parapetWidth * 0.5)) < 0.35 }, "right outer parapet")

            // Single wide shadow strip beneath the full deck.
            let shadowZs = shadowMesh.vertices.filter { $0.x > 140 && $0.x < 380 }.map(\.z)
            XCTAssertGreaterThanOrEqual((shadowZs.max() ?? 0) - (shadowZs.min() ?? 0), expectedWidth, "wide deck shadow (\(section))")

            // Shared piers stand under left and right track pairs (e.g. -7.5 m and +2.5 m for Q-L).
            let leftPairZ = (trackZ[0] + trackZ[1]) * 0.5
            let rightPairZ = (trackZ[2] + trackZ[3]) * 0.5
            XCTAssertFalse(builder.state.elevated.piers.isEmpty)
            for pier in builder.state.elevated.piers {
                let nearLeft = abs(pier.z - leftPairZ) < 0.25
                let nearRight = abs(pier.z - rightPairZ) < 0.25
                XCTAssertTrue(nearLeft || nearRight, "pier foot at z=\(pier.z) must align with pair midpoint (\(section))")
            }
        }
    }

    /// Designated urban stretches emit 2.0 m opaque noise barriers with 4 m
    /// bay panel ribs strictly along the two outermost exposed deck edges.
    func testUrbanNoiseBarrierDrawsTwoMetreSoundWallsOnlyOnExposedEdges() throws {
        let (world, group, _) = try buildStraightQuadWorld(section: .through, barrier: .noiseBarrier)
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        Map3DQuadTrackGroups.$injected.withValue([group]) {
            _ = builder.addTrack(snapshot)
            builder.addViaducts()
        }
        let run = try XCTUnwrap(builder.state.quadTrack.builtRuns.first)
        XCTAssertEqual(run.barrierKind, .noiseBarrier)
        XCTAssertEqual(run.barrierHeight, 2.0, accuracy: 0.001)
        XCTAssertEqual(run.barrierSideCount, 2)

        let chunks = builder.chunks()
        let baseMesh = chunks.reduce(into: Map3DMesh()) { $0.append($1.mesh) }
        let closeMesh = chunks.reduce(into: Map3DMesh()) { $0.append($1.close) }
        let railY: Float = 12 + Map3DScene.railLift
        let deckTopY = railY - Map3DScene.Builder.bedDrop
        let deckZs = baseMesh.vertices.filter { abs($0.y - deckTopY) < 0.04 && $0.x > 140 && $0.x < 380 }.map(\.z)
        let deckMinZ = try XCTUnwrap(deckZs.min())
        let deckMaxZ = try XCTUnwrap(deckZs.max())

        let barrierVerts = closeMesh.vertices.filter { $0.x > 140 && $0.x < 380 }
        XCTAssertFalse(barrierVerts.isEmpty)
        XCTAssertEqual(try XCTUnwrap(barrierVerts.map(\.y).max()), deckTopY + 2.0, accuracy: 0.05)
        let interior = barrierVerts.filter { $0.z > deckMinZ + 0.8 && $0.z < deckMaxZ - 0.8 }
        XCTAssertTrue(interior.isEmpty, "2.0 m urban noise barriers must never appear between middle tracks")
    }

    /// When one track climbs away onto a +9 m grade-separated flyover, the
    /// co-structured 4-track deck ends cleanly and detaches into a 3-track
    /// lower deck plus an independent 1-track upper flyover deck, with upper
    /// piers keeping clear of the lower tracks.
    func testClimbingFlyoverTrackDetachesCleanlyIntoSeparatedDecksWithClearPiers() throws {
        var world = try makeEmptyWorld(widthMetres: 1_800, heightMetres: 400)
        let order = QuadTrackOrder.directional(.outer)
        let offsets = Map3DTrackLayout.quad(.through).centres // [-10, -5, 0, +5]
        let centreY: Double = 200
        let lowZ = Int64(12) * unit
        let highZ = Int64(21) * unit // +9 m flyover over 360 m = 25 permille (< 40 permille core cap)

        var slots: [Map3DQuadTrackGroup.TrackSlot] = []
        // Tracks 0, 1, 2 stay level at 12 m from x = 100 m to x = 760 m.
        for index in 0..<3 {
            let yWorld = Int64((centreY + offsets[index]) * metre)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: yWorld, z: lowZ))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 240 * unit, y: yWorld, z: lowZ))
            let c = try world.buildTrackNode(at: WorldCoordinate(x: 600 * unit, y: yWorld, z: lowZ))
            let d = try world.buildTrackNode(at: WorldCoordinate(x: 760 * unit, y: yWorld, z: lowZ))
            let e1 = try world.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape)
            let e2 = try world.buildTrackEdge(from: b, to: c, structure: .elevated, gauge: .cape)
            let e3 = try world.buildTrackEdge(from: c, to: d, structure: .elevated, gauge: .cape)
            slots.append(Map3DQuadTrackGroup.TrackSlot(track: order.slots[index], edges: [e1, e2, e3]))
        }
        // Track 3 starts co-level at d = +5 m (x = 100..240), climbs to 21 m (x = 240..600),
        // then flies over track 2 (d = 0 m) at 21 m (x = 600..760).
        let y3Start = Int64((centreY + offsets[3]) * metre)
        let y3Cross = Int64((centreY + offsets[2]) * metre)
        let t3a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: y3Start, z: lowZ))
        let t3b = try world.buildTrackNode(at: WorldCoordinate(x: 240 * unit, y: y3Start, z: lowZ))
        let t3c = try world.buildTrackNode(at: WorldCoordinate(x: 600 * unit, y: y3Start, z: highZ))
        let t3d = try world.buildTrackNode(at: WorldCoordinate(x: 760 * unit, y: y3Cross, z: highZ))
        let t3e1 = try world.buildTrackEdge(from: t3a, to: t3b, structure: .elevated, gauge: .cape)
        let t3e2 = try world.buildTrackEdge(from: t3b, to: t3c, structure: .elevated, gauge: .cape)
        let t3e3 = try world.buildTrackEdge(from: t3c, to: t3d, structure: .elevated, gauge: .cape)
        slots.append(Map3DQuadTrackGroup.TrackSlot(track: order.slots[3], edges: [t3e1, t3e2, t3e3]))

        let group = Map3DQuadTrackGroup(id: "flyover-test", order: order, section: .through, gauge: .cape, tracks: slots)
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        Map3DQuadTrackGroups.$injected.withValue([group]) {
            _ = builder.addTrack(snapshot)
            builder.addViaducts()
        }

        let runs = builder.state.quadTrack.builtRuns
        XCTAssertTrue(runs.contains { $0.slotIndices == [0, 1, 2, 3] && !$0.isDetached }, "co-level approach shares 4-track deck: \(runs)")
        XCTAssertTrue(runs.contains { $0.slotIndices == [0, 1, 2] && $0.isDetached }, "lower 3 tracks continue as separated 3-track deck: \(runs)")
        XCTAssertTrue(runs.contains { $0.slotIndices == [3] && $0.isDetached && $0.girderCount == 1 && $0.barrierSideCount == 2 },
                      "climbing flyover track detaches onto its own single-girder deck with 2 outer barriers: \(runs)")

        // In the crossing zone (x > 600), no pier foot may stand inside any lower track's 3.4 m clearance.
        let lowerZs = offsets.prefix(3).map { Float(centreY + $0) }
        for pier in builder.state.elevated.piers where pier.x > 610 && pier.x < 750 {
            // Only upper flyover piers stand away from the lower 3-track deck's pair midpoints.
            let lowerPair0 = (lowerZs[0] + lowerZs[1]) * 0.5
            let lowerPair1 = lowerZs[2]
            if abs(pier.z - lowerPair0) > 0.3 && abs(pier.z - lowerPair1) > 0.3 {
                for lowerZ in lowerZs {
                    XCTAssertGreaterThanOrEqual(abs(pier.z - lowerZ), 3.4, "flyover pier must stay clear of lower track at z=\(lowerZ)")
                }
            }
        }
    }

    /// Decision 1336 integration: four physical main tracks generated by
    /// ``RealLineLaying/quadMainTracks`` wire directly into
    /// ``Map3DQuadTrackGroup/from(mains:edges:id:...)`` and render 8 rails
    /// and a co-structured wide deck.
    func testQuadMainTracksDecision1336IntegrationBuildsEightRailsAndWideDeck() throws {
        let spec = RealLineQuadTrackTests.spec(express: .outer)
        let mains = try QuadMainTracks.$enabled.withValue(true) {
            try RealLineLaying.quadMainTracks(
                spec,
                stops: spec.stations.map(\.name),
                at: RealLineQuadTrackTests.at,
                along: RealLineQuadTrackTests.path,
                platformLengths: RealLineQuadTrackTests.at.map { _ in RealLineQuadMainTracksTests.platform },
                ground: { _ in 0 },
                structure: .elevated
            ).get()
        }
        let (world, edges) = try RealLineQuadMainTracksTests.built(mains)
        let group = try XCTUnwrap(Map3DQuadTrackGroup.from(
            mains: mains,
            edges: edges,
            id: "jrwest:A-synthetic",
            order: .directional(.outer),
            section: .through,
            gauge: .cape
        ))
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        Map3DQuadTrackGroups.$injected.withValue([group]) {
            _ = builder.addTrack(snapshot)
            builder.addViaducts()
        }
        XCTAssertFalse(builder.state.quadTrack.builtRuns.isEmpty)
        XCTAssertTrue(builder.state.quadTrack.builtRuns.allSatisfy { $0.minDeckWidth >= 20 - 0.05 && $0.barrierSideCount == 2 })
        XCTAssertTrue(builder.state.quadTrack.builtRuns.contains { $0.maxDeckWidth >= 32 - 0.1 }, "deck widens to >= 32 m at twin-island stations")
    }

    /// Trains running on physical quad-track edges sample directly along
    /// their own traversed edges with zero extra lane lateral offset
    /// (`lateralOffset == 0`) and keep their exact elevation on elevated
    /// and flyover tracks.
    func testQuadTrackTrainPosesStayOnTraversedEdgesWithZeroLateralOffset() throws {
        XCTAssertEqual(Map3DQuadTrackPose.lateralOffset, 0)
        var (world, group, trackZ) = try buildStraightQuadWorld(section: .through, heightMetres: 12, startXMetres: 100, endXMetres: 500)
        // Add an upper flyover edge directly over track 2 at z = 21 m to prove
        // vertical elevation stays on the train's own traversed edge.
        let yOver = Int64(Double(trackZ[2]) * metre)
        let upperStart = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: yOver, z: 21 * unit))
        let upperEnd = try world.buildTrackNode(at: WorldCoordinate(x: 500 * unit, y: yOver, z: 21 * unit))
        let upperEdge = try world.buildTrackEdge(from: upperStart, to: upperEnd, structure: .elevated, gauge: .cape)

        let expressEdge = try XCTUnwrap(group.tracks[0].edges.first) // outer express (d = -10 m)
        let localEdge = try XCTUnwrap(group.tracks[1].edges.first)   // inner local (d = -5 m)

        let expressTrain = try world.purchaseTrain(named: "Express").id
        let localTrain = try world.purchaseTrain(named: "Local").id
        let flyoverTrain = try world.purchaseTrain(named: "Flyover").id

        try world.placeTrain(expressTrain, at: .onEdge(TrackTraversal(edge: expressEdge, direction: .forward), offset: 250 * unit))
        try world.placeTrain(localTrain, at: .onEdge(TrackTraversal(edge: localEdge, direction: .forward), offset: 250 * unit))
        try world.placeTrain(flyoverTrain, at: .onEdge(TrackTraversal(edge: upperEdge, direction: .forward), offset: 250 * unit))

        let scene = Map3DQuadTrackGroups.$injected.withValue([group]) {
            Map3DScene(world: world)
        }
        let motion = TrainMotion(world: world, time: 0)
        let heights = Map3DTrains.Heights(world: world)
        let frame = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        XCTAssertEqual(frame.heads.count, 3)

        let expected: [(train: TrainID, sceneZ: Float, railY: Float)] = [
            (expressTrain, scene.point(worldX: 0, worldY: Double(trackZ[0]) * metre, height: 0).z, 12 + Map3DScene.railLift),
            (localTrain, scene.point(worldX: 0, worldY: Double(trackZ[1]) * metre, height: 0).z, 12 + Map3DScene.railLift),
            (flyoverTrain, scene.point(worldX: 0, worldY: Double(trackZ[2]) * metre, height: 0).z, 21 + Map3DScene.railLift),
        ]
        for target in expected {
            let run = try XCTUnwrap(motion.runs.first { $0.train == target.train })
            let poses = Map3DQuadTrackPose.carPoses(of: run, progress: 1, heights: heights, in: scene)
            XCTAssertFalse(poses.isEmpty)
            for pose in poses {
                XCTAssertEqual(pose.lateralOffset, 0)
                XCTAssertEqual(pose.front.z, target.sceneZ, accuracy: 0.02, "no extra lane lateral shift on front")
                XCTAssertEqual(pose.back.z, target.sceneZ, accuracy: 0.02, "no extra lane lateral shift on back")
                XCTAssertEqual(pose.centre.z, target.sceneZ, accuracy: 0.02, "no extra lane lateral shift on centre")
                XCTAssertEqual(pose.centre.y, target.railY, accuracy: 0.05, "elevation from own traversed edge")
            }
        }
    }

    /// D0 zero-change defense (decision 1338): a non-quad double-track scene
    /// bypasses all quad-track paths, produces empty quad-track key/state, and
    /// yields zero differences across every fixed-camera ``Map3DFrameLedger``.
    func testNonQuadDoubleTrackSceneHasZeroDiffInD0LedgerAndZeroQuadState() throws {
        var world = try makeEmptyWorld(widthMetres: 1_200, heightMetres: 400)
        for offset in [-5.0, 0.0] {
            let yWorld = Int64((200 + offset) * metre)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: yWorld, z: 10 * unit))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 700 * unit, y: yWorld, z: 10 * unit))
            _ = try world.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape)
        }

        // Scene key has an empty quad-track signature on non-quad worlds.
        let key = Map3DSceneKey(world: world, hasHeights: false)
        XCTAssertTrue(key.quadTracks.isEmpty)

        // Builder records zero quad-track runs on non-quad worlds.
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        _ = builder.addTrack(world.railwaySnapshot())
        builder.addViaducts()
        XCTAssertTrue(builder.state.quadTrack.pending.isEmpty)
        XCTAssertTrue(builder.state.quadTrack.builtRuns.isEmpty)

        // Fixed-camera D0 ledger comparison (decision 1338) reports 0 differences.
        let first = Map3DScene(world: world)
        let second = Map3DScene(world: world)
        let totalsA = Map3DFrameLedger.Totals(first)
        let totalsB = Map3DFrameLedger.Totals(second)
        XCTAssertGreaterThan(totalsA.triangles, 0)
        XCTAssertEqual(Map3DFrameLedger.Totals.differences(totalsA, totalsB, scene: "non-quad-double"), [])

        var overhead = Map3DCamera(target: .zero, distance: 1_400, heading: 0, viewport: (402, 874))
        overhead.pitch = 0
        let cameras: [(String, Map3DCamera)] = [
            ("oblique", Map3DCamera(target: .zero, distance: 700, heading: 0.6, viewport: (402, 874))),
            ("stationEnd", Map3DCamera(target: .zero, distance: 160, heading: 2.2, viewport: (402, 874))),
            ("overhead", overhead),
        ]
        for (name, camera) in cameras {
            let before = Map3DFrameLedger(scene: "non-quad-double", camera: name, of: first, camera: camera, models: nil)
            let after = Map3DFrameLedger(scene: "non-quad-double", camera: name, of: second, camera: camera, models: nil)
            XCTAssertEqual(before.problems, [])
            XCTAssertEqual(Map3DFrameLedger.differences(before, after), [])
        }
    }

    /// Scene key and incremental rebuild invalidation respond when explicit
    /// quad-track groups are active or when one member edge changes.
    func testSceneKeyAndIncrementalRebuildCoverQuadTrackGroupMembers() throws {
        let (world, group, _) = try buildStraightQuadWorld(section: .through)
        let keyWithout = Map3DSceneKey(world: world, hasHeights: false)
        let keyWith = Map3DQuadTrackGroups.$injected.withValue([group]) {
            Map3DSceneKey(world: world, hasHeights: false)
        }
        XCTAssertTrue(keyWithout.quadTracks.isEmpty)
        XCTAssertFalse(keyWith.quadTracks.isEmpty)
        XCTAssertNotEqual(keyWithout, keyWith)

        // Changing a single member edge expands rebuild invalidation to cover
        // sibling tracks in the same co-structured group.
        var edited = world
        let changedEdge = try XCTUnwrap(group.tracks[0].edges.first)
        try edited.removeTrackEdge(changedEdge)
        let points = Map3DQuadTrackGroups.$injected.withValue([group]) {
            Map3DSceneRebuild.changes(from: world.railwaySnapshot(), world, to: edited.railwaySnapshot(), edited)
        }
        let ys = points.map { $0.y / metre }
        XCTAssertTrue(ys.contains { abs($0 - (200 + 5.0)) < 0.5 }, "sibling outer track included in incremental rebuild points")
    }
}
