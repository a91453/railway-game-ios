import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1352 (QUAD-TRACK-PHASE2B-D3-PLATFORMS-OVERHEAD): verifies:
/// - Explicit twin-island platforms drawn exactly once per `(stationID, level,
///   islandID, interval)` with conventional 1.6 m edge clearance and 1.15 m top
///   height, unequal face-length overhang segmentation, and zero `addPlatformDeck`
///   duplication on co-structured quad viaducts;
/// - Closed platform faces emitting only a trackside safety fence with zero
///   waiting passengers, zero door-side `PlatformGuide`s, and zero platform props;
/// - Shared Shinkansen stations (`world.highSpeedStations`) never misclassifying
///   conventional JR-A quad tracks to the 1.76 m high-speed edge clearance;
/// - Large station landmark registration (Osaka `.all`, Shin-Osaka `.elevated`,
///   Kyoto `.elevated`) suppressing covered generic slabs while preserving
///   `platformLines`, door-side `PlatformGuide`s, and `stationRoom` clearance;
/// - Explicit DC 1,500 V conventional ballast/slab electrification for enabled
///   quad-track members (including auxiliary sidings/crossovers) without adding
///   `jrwest` to `Map3DTrackKind.wiredMetros` or altering non-member lines;
/// - Four contact wires + four messenger wires on four tracks, shared steel
///   portal gantries at <= 40 m spacing with cross-chunk global phase alignment,
///   island-zone intermediate columns, and zero overlap with 2.0 m noise barriers;
/// - D0 zero-diff guard (decision 1338) across all three fixed cameras on
///   non-quad worlds.
final class QuadTrackPhase2BD3PlatformsOverheadTests: XCTestCase {
    private let unit = Int64(WorldCoordinate.unitsPerMetre)
    private let metre = Double(WorldCoordinate.unitsPerMetre)

    private func makeEmptyWorld(widthMetres: Int64 = 2_000, heightMetres: Int64 = 500) throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: widthMetres * unit, height: heightMetres * unit),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .paused)
        )
    }

    private func buildStraightQuadTracks(
        in world: inout GameWorld,
        section: QuadSection,
        structure: TrackStructure,
        heightMetres: Int64,
        centreYMetres: Double = 250,
        startXMetres: Int64 = 100,
        endXMetres: Int64 = 600
    ) throws -> (slots: [Map3DQuadTrackGroup.TrackSlot], edges: [TrackEdgeID], trackZ: [Float]) {
        let order = QuadTrackOrder.directional(.outer)
        let offsets = Map3DTrackLayout.quad(section).centres
        var slots: [Map3DQuadTrackGroup.TrackSlot] = []
        var edges: [TrackEdgeID] = []
        var trackZ: [Float] = []
        for (slot, offset) in zip(order.slots, offsets) {
            let yWorld = Int64((centreYMetres + offset) * metre)
            let n0 = try world.buildTrackNode(at: WorldCoordinate(x: startXMetres * unit, y: yWorld, z: heightMetres * unit))
            let n1 = try world.buildTrackNode(at: WorldCoordinate(x: endXMetres * unit, y: yWorld, z: heightMetres * unit))
            let edge = try world.buildTrackEdge(from: n0, to: n1, structure: structure, gauge: .cape)
            slots.append(Map3DQuadTrackGroup.TrackSlot(track: slot, edges: [edge]))
            edges.append(edge)
            trackZ.append(Float(centreYMetres + offset))
        }
        return (slots, edges, trackZ)
    }

    /// Twin-island Q-II elevated station: each explicit island `(stationID,
    /// level, islandID, interval)` emits exactly ONE 7.8 m concrete slab at
    /// 1.6 m edge clearance and 1.15 m height (zero duplicate slabs, zero
    /// `addPlatformDeck` duplication); closed outer faces draw only a fence
    /// with zero waiting crowds, zero guides and zero props; unequal face
    /// lengths segment cleanly into overlap + overhang with end caps.
    func testExplicitTwinIslandEmitsSingleSlabPerIslandAndFenceOnlyOnClosedFaces() throws {
        var world = try makeEmptyWorld()
        let (slots, edges, trackZ) = try buildStraightQuadTracks(
            in: &world,
            section: .twinIslands,
            structure: .elevated,
            heightMetres: 12,
            startXMetres: 100,
            endXMetres: 600
        )
        let station = try world.buildStation(named: "Motomachi", at: PlanPoint(x: 350 * unit, y: 250 * unit))
        // Inner local faces (LD = edges[1], LU = edges[2]) have 240 m platforms;
        // Island 1 outer face (ED = edges[0]) is permanently closed (no GameCore berth).
        // Island 2 outer face (EU = edges[3]) is open and longer (300 m) to verify
        // unequal-length segmentation (overlap + overhang).
        try world.addTrackPlatform(station.id, on: edges[1], from: 130 * unit, to: 370 * unit)
        try world.addTrackPlatform(station.id, on: edges[2], from: 130 * unit, to: 370 * unit)
        try world.addTrackPlatform(station.id, on: edges[3], from: 100 * unit, to: 400 * unit)

        let islandDown = Map3DQuadIslandSpec(
            station: station.id,
            level: 1,
            islandID: "island-down",
            structure: .elevated,
            faces: [
                Map3DQuadPlatformFace(faceID: "1-ED", edge: edges[0], boardRule: .closed, railSide: 1),
                Map3DQuadPlatformFace(faceID: "2-LD", edge: edges[1], boardRule: .open, railSide: -1),
            ]
        )
        let islandUp = Map3DQuadIslandSpec(
            station: station.id,
            level: 1,
            islandID: "island-up",
            structure: .elevated,
            faces: [
                Map3DQuadPlatformFace(faceID: "3-LU", edge: edges[2], boardRule: .open, railSide: 1),
                Map3DQuadPlatformFace(faceID: "4-EU", edge: edges[3], boardRule: .open, railSide: -1),
            ]
        )
        let group = Map3DQuadTrackGroup(
            id: "jrwest:A-twin-island",
            order: .directional(.outer),
            section: .twinIslands,
            gauge: .cape,
            viaduct: .railway,
            tracks: slots,
            islands: [islandDown, islandUp]
        )

        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        Map3DQuadTrackGroups.$injected.withValue([group]) {
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot, frame: nil, suppressed: [:])
            builder.addViaducts()
            builder.addPlatformProps()
        }

        // Island-down has 1 continuous segment; island-up splits into 3 segments
        // (left 30 m overhang, 240 m shared overlap, right 30 m overhang).
        let downBuilt = builder.state.quadTrack.builtPlatforms.filter { $0.islandID == "island-down" }
        let upBuilt = builder.state.quadTrack.builtPlatforms.filter { $0.islandID == "island-up" }
        XCTAssertEqual(downBuilt.count, 1, "island-down emitted exactly once")
        XCTAssertEqual(upBuilt.count, 3, "unequal-length island-up splits into overhang + overlap + overhang")

        for built in downBuilt + upBuilt {
            XCTAssertTrue(built.slabEmitted)
            XCTAssertFalse(built.suppressedByLandmark)
            XCTAssertFalse(built.usedPlatformDeck, "co-structured quad viaduct must not duplicate platform decks")
            XCTAssertEqual(built.edgeClearance, 1.6, accuracy: 0.001, "conventional 1.6 m edge clearance")
            XCTAssertEqual(built.platformHeight, 1.15, accuracy: 0.001, "conventional 1.15 m platform height")
            XCTAssertEqual(built.minWidth, 7.8, accuracy: 0.05, "11 m island spacing minus 2 * 1.6 m = 7.8 m net width")
            XCTAssertEqual(built.closedFaceLifeCount, 0)
            XCTAssertEqual(built.closedFacePropCount, 0)
        }

        // Closed face (edges[0]) draws a fence, has ZERO PlatformGuide, ZERO LaidPlatform
        // (so zero stop boards/name boards/props) and ZERO waiting-crowd spots.
        let down = try XCTUnwrap(downBuilt.first)
        XCTAssertEqual(down.closedFaceFenceCount, 1, "closed outer face draws a safety fence")
        XCTAssertEqual(down.openFaceGuideCount, 1, "only the open inner face emits a door-side guide")
        XCTAssertFalse(builder.state.platforms.guides.contains { $0.edge == edges[0] }, "closed face must never emit PlatformGuide")
        XCTAssertTrue(builder.state.platforms.guides.contains { $0.edge == edges[1] }, "open LD face emits PlatformGuide")
        XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.edge == edges[0] }, "closed face emits zero LaidPlatform props")

        // Verify actual slab vertices span [trackZ[0] + 1.6, trackZ[1] - 1.6] at y = railY + 1.15.
        let railY: Float = 12 + Map3DScene.railLift
        let platTopY = railY + 1.15
        let chunks = builder.chunks()
        let baseMesh = chunks.reduce(into: Map3DMesh()) { $0.append($1.mesh) }
        let downSlabVerts = baseMesh.vertices.filter {
            $0.color == Map3DPalette.platform && abs($0.y - platTopY) < 0.03
                && $0.x > 250 && $0.x < 450 && $0.z < trackZ[1]
        }
        XCTAssertFalse(downSlabVerts.isEmpty)
        XCTAssertEqual(try XCTUnwrap(downSlabVerts.map(\.z).min()), trackZ[0] + 1.6, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(downSlabVerts.map(\.z).max()), trackZ[1] - 1.6, accuracy: 0.05)

        // Verify closed-face fence rises to platform top + 1.15 m along trackZ[0] + 1.6 + 0.22.
        let fenceZ = trackZ[0] + 1.6 + Map3DScene.Builder.quadClosedFenceInset
        let fenceTopY = platTopY + Map3DScene.Builder.quadClosedFenceHeight
        let fenceVerts = baseMesh.vertices.filter {
            abs($0.z - fenceZ) < 0.15 && abs($0.y - fenceTopY) < 0.12 && $0.x > 250 && $0.x < 450
        }
        XCTAssertFalse(fenceVerts.isEmpty, "closed face must emit safety fence geometry")

        // Waiting crowds on island-down sit strictly on the open inner half (closer to trackZ[1]).
        let downCrowd = builder.streetLife.spots.filter { $0.kind == .platform && $0.station == station.id && ($0.path.points.first?.z ?? 0) < trackZ[1] }
        XCTAssertEqual(downCrowd.count, 1)
        let downMidZ = (trackZ[0] + trackZ[1]) * 0.5
        XCTAssertGreaterThan(try XCTUnwrap(downCrowd.first?.path.points.first?.z), downMidZ, "waiting crowd stays on open half, never on closed half")
    }

    /// Shared Shinkansen station (such as Kyoto or Shin-Osaka) where
    /// `world.highSpeedStations` contains the StationID: conventional JR-A
    /// quad tracks keep 1.6 m edge clearance (and are never dropped as
    /// high-speed through tracks), while the Shinkansen track at the same
    /// station retains 1.76 m clearance.
    func testSharedHighSpeedStationKeepsConventional160mClearanceForQuadTracks() throws {
        var world = try makeEmptyWorld()
        let (slots, edges, _) = try buildStraightQuadTracks(
            in: &world,
            section: .twinIslands,
            structure: .surface,
            heightMetres: 0,
            centreYMetres: 200,
            startXMetres: 100,
            endXMetres: 600
        )
        // Add an elevated Shinkansen pair 50 m south sharing the exact same StationID.
        let hsA0 = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: 260 * unit, z: 12 * unit))
        let hsA1 = try world.buildTrackNode(at: WorldCoordinate(x: 600 * unit, y: 260 * unit, z: 12 * unit))
        let hsEdge = try world.buildTrackEdge(from: hsA0, to: hsA1, structure: .elevated, gauge: .standard)

        let sharedStation = try world.buildStation(named: "Kyoto", at: PlanPoint(x: 350 * unit, y: 220 * unit))
        let otherStation = try world.buildStation(named: "Shin-Osaka", at: PlanPoint(x: 560 * unit, y: 220 * unit))
        for edge in edges {
            try world.addTrackPlatform(sharedStation.id, on: edge, from: 130 * unit, to: 370 * unit)
        }
        try world.addTrackPlatform(sharedStation.id, on: hsEdge, from: 130 * unit, to: 370 * unit)
        try world.addTrackPlatform(otherStation.id, on: hsEdge, from: 410 * unit, to: 480 * unit)

        let hsLine = try world.createLine(named: "Tokaido Shinkansen", stops: [sharedStation.id, otherStation.id])
        try world.setLinePerformance(hsLine.id, to: try XCTUnwrap(TrainType.highSpeed.performance))
        XCTAssertTrue(world.highSpeedStations.contains(sharedStation.id), "StationID is registered as a high-speed station")

        let islands = [
            Map3DQuadIslandSpec(
                station: sharedStation.id,
                level: 0,
                islandID: "kyoto-jr-down",
                structure: .surface,
                faces: [
                    Map3DQuadPlatformFace(faceID: "ED", edge: edges[0], boardRule: .open, railSide: 1),
                    Map3DQuadPlatformFace(faceID: "LD", edge: edges[1], boardRule: .open, railSide: -1),
                ]
            ),
            Map3DQuadIslandSpec(
                station: sharedStation.id,
                level: 0,
                islandID: "kyoto-jr-up",
                structure: .surface,
                faces: [
                    Map3DQuadPlatformFace(faceID: "LU", edge: edges[2], boardRule: .open, railSide: 1),
                    Map3DQuadPlatformFace(faceID: "EU", edge: edges[3], boardRule: .open, railSide: -1),
                ]
            ),
        ]
        let group = Map3DQuadTrackGroup(
            id: "jrwest:A-kyoto",
            order: .directional(.outer),
            section: .twinIslands,
            gauge: .cape,
            tracks: slots,
            islands: islands
        )

        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        Map3DQuadTrackGroups.$injected.withValue([group]) {
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot, frame: nil, suppressed: [:])
        }

        // Conventional JR-A quad tracks get 1.60 m edge clearance, NOT 1.76 m.
        XCTAssertEqual(builder.state.quadTrack.builtPlatforms.count, 2)
        for built in builder.state.quadTrack.builtPlatforms {
            XCTAssertEqual(built.edgeClearance, 1.6, accuracy: 0.001, "quad tracks must never inherit 1.76 m from shared StationID")
            XCTAssertEqual(built.minWidth, 7.8, accuracy: 0.05)
        }
        for edge in edges {
            let guide = try XCTUnwrap(builder.state.platforms.guides.first { $0.edge == edge })
            XCTAssertEqual(abs(guide.offset), 1.6, accuracy: 0.001, "quad PlatformGuide uses 1.6 m clearance")
        }
        // Shinkansen track at the exact same StationID keeps 1.76 m edge clearance.
        let hsGuide = try XCTUnwrap(builder.state.platforms.guides.first { $0.edge == hsEdge })
        XCTAssertEqual(abs(hsGuide.offset), 1.76, accuracy: 0.001, "Shinkansen track keeps 1.76 m clearance")
    }

    /// Station landmark suppression & clearance registration for Osaka (`.all`),
    /// Shin-Osaka (`.elevated`, `keepsBelow: 1.2`) and Kyoto (`.elevated`):
    /// - Osaka suppresses elevated JR-A generic slabs while preserving
    ///   `platformLines`, door-side `PlatformGuide`s (1.6 m) and `stationRoom`.
    /// - Shin-Osaka and Kyoto keep ground-level `.surface` JR-A twin-island
    ///   slabs at 1.6 m while suppressing elevated platforms.
    func testOsakaShinOsakaKyotoStationLandmarkSuppressionAndClearanceAlignment() throws {
        // Confirm upstream landmark registrations match §6.3.
        XCTAssertEqual(Map3DOsakaStation.registration.station?.railHeight, 7.0)
        XCTAssertEqual(Map3DOsakaStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.railHeight, 5.9)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.keepsBelow, 1.2)
        XCTAssertEqual(Map3DKyotoStation.registration.station?.railHeight, 11.5)
        XCTAssertEqual(Map3DKyotoStation.registration.station?.suppressesPlatforms, .elevated)

        struct Case {
            let name: String
            let landmark: Map3DLandmarkRegistration
            let jrStructure: TrackStructure
            let jrHeight: Int64
            let expectSuppressed: Bool
            let expectSlabs: Int
        }
        let cases: [Case] = [
            Case(name: "Osaka", landmark: Map3DOsakaStation.registration, jrStructure: .elevated, jrHeight: 10, expectSuppressed: true, expectSlabs: 0),
            Case(name: "Shin-Osaka", landmark: Map3DShinOsakaStation.registration, jrStructure: .surface, jrHeight: 0, expectSuppressed: false, expectSlabs: 2),
            Case(name: "Kyoto", landmark: Map3DKyotoStation.registration, jrStructure: .surface, jrHeight: 0, expectSuppressed: false, expectSlabs: 2),
        ]

        for item in cases {
            var world = try makeEmptyWorld()
            let (slots, edges, _) = try buildStraightQuadTracks(
                in: &world,
                section: .twinIslands,
                structure: item.jrStructure,
                heightMetres: item.jrHeight,
                startXMetres: 100,
                endXMetres: 600
            )
            let station = try world.buildStation(named: item.name, at: PlanPoint(x: 350 * unit, y: 250 * unit))
            for edge in edges {
                try world.addTrackPlatform(station.id, on: edge, from: 130 * unit, to: 370 * unit)
            }
            let islands = [
                Map3DQuadIslandSpec(
                    station: station.id,
                    level: item.jrStructure == .surface ? 0 : 1,
                    islandID: "\(item.name)-down",
                    structure: item.jrStructure,
                    faces: [
                        Map3DQuadPlatformFace(faceID: "ED", edge: edges[0], boardRule: .open, railSide: 1),
                        Map3DQuadPlatformFace(faceID: "LD", edge: edges[1], boardRule: .open, railSide: -1),
                    ]
                ),
                Map3DQuadIslandSpec(
                    station: station.id,
                    level: item.jrStructure == .surface ? 0 : 1,
                    islandID: "\(item.name)-up",
                    structure: item.jrStructure,
                    faces: [
                        Map3DQuadPlatformFace(faceID: "LU", edge: edges[2], boardRule: .open, railSide: 1),
                        Map3DQuadPlatformFace(faceID: "EU", edge: edges[3], boardRule: .open, railSide: -1),
                    ]
                ),
            ]
            let group = Map3DQuadTrackGroup(
                id: "jrwest:A-\(item.name)",
                order: .directional(.outer),
                section: .twinIslands,
                gauge: .cape,
                tracks: slots,
                islands: islands
            )
            let snapshot = world.railwaySnapshot()
            let suppression = try XCTUnwrap(item.landmark.station?.suppressesPlatforms)
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            let alignment = Map3DQuadTrackGroups.$injected.withValue([group]) {
                _ = builder.addTrack(snapshot)
                builder.addPlatforms(snapshot, frame: nil, suppressed: [station.id: suppression])
                return builder.quadStationLandmarkAlignment(
                    station: station.id,
                    structure: item.jrStructure,
                    landmark: item.landmark,
                    groups: [group]
                )
            }
            XCTAssertEqual(alignment.suppressesStructure, item.expectSuppressed, item.name)
            XCTAssertEqual(alignment.slabsEmitted, item.expectSlabs, item.name)
            XCTAssertEqual(alignment.platformLinesRecorded, 4, "\(item.name) preserves all 4 platformLines for street exclusion")
            XCTAssertEqual(alignment.openFaceGuidesRecorded, 4, "\(item.name) preserves all 4 door-side PlatformGuides")
            XCTAssertEqual(alignment.closedFaceGuidesRecorded, 0, item.name)
            XCTAssertTrue(alignment.edgeClearances.allSatisfy { abs($0 - 1.6) < 0.001 }, "\(item.name) keeps 1.6 m clearance")

            // Station room clearance still covers the four quad tracks under the landmark.
            let roomBox = (min: Map3DPoint(100, 0, 200), max: Map3DPoint(600, 30, 300))
            let room = Map3DQuadTrackGroups.$injected.withValue([group]) {
                builder.stationRoom(snapshot, within: roomBox)
            }
            let measuredRailY = room.railHeight(near: Map3DPoint(350, 0, 250), within: 40)
            XCTAssertEqual(try XCTUnwrap(measuredRailY), Float(item.jrHeight) + Map3DScene.railLift, accuracy: 0.1, "\(item.name) stationRoom tracks rail height")
        }
    }

    /// Explicit DC 1,500 V track-kind override (§6.2): enabled quad-track
    /// members (including auxiliary sidings/crossovers) running `.b` trains
    /// receive explicit conventional `.ballast` or `.slab` + overhead line
    /// without adding `jrwest` to `Map3DTrackKind.wiredMetros` and without
    /// changing a co-existing non-quad Osaka Loop Line running `.b` trains.
    func testExplicitQuadElectrificationDoesNotMutateWiredMetrosOrLoopLine() throws {
        XCTAssertFalse(Map3DTrackKind.wiredMetros.contains("jrwest"), "jrwest must never be globally added to wiredMetros")

        var world = try makeEmptyWorld()
        let (slots, edges, _) = try buildStraightQuadTracks(
            in: &world,
            section: .through,
            structure: .elevated,
            heightMetres: 10,
            centreYMetres: 200,
            startXMetres: 100,
            endXMetres: 600
        )
        // Auxiliary crossover/siding owned by the quad group (clear of the four tracks at y = 190..205 m).
        let auxA = try world.buildTrackNode(at: WorldCoordinate(x: 600 * unit, y: 230 * unit, z: 10 * unit))
        let auxB = try world.buildTrackNode(at: WorldCoordinate(x: 720 * unit, y: 230 * unit, z: 10 * unit))
        let auxEdge = try world.buildTrackEdge(from: auxA, to: auxB, structure: .elevated, gauge: .cape)

        // Co-existing non-quad line (simulating Osaka Loop Line running `.b` stock).
        let loopN0 = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: 340 * unit, z: 10 * unit))
        let loopN1 = try world.buildTrackNode(at: WorldCoordinate(x: 600 * unit, y: 340 * unit, z: 10 * unit))
        let loopEdge = try world.buildTrackEdge(from: loopN0, to: loopN1, structure: .elevated, gauge: .cape)

        let stQuad0 = try world.buildStation(named: "QuadA", at: PlanPoint(x: 200 * unit, y: 200 * unit))
        let stQuad1 = try world.buildStation(named: "QuadB", at: PlanPoint(x: 500 * unit, y: 200 * unit))
        try world.addTrackPlatform(stQuad0.id, on: edges[1], from: 20 * unit, to: 180 * unit)
        try world.addTrackPlatform(stQuad1.id, on: edges[1], from: 320 * unit, to: 480 * unit)
        let quadLine = try world.createLine(named: "JR-A", stops: [stQuad0.id, stQuad1.id])
        let quadTrain = try world.purchaseTrain(named: "223-series", as: .b)
        try world.assignTrain(quadTrain.id, to: quadLine.id)

        let stLoop0 = try world.buildStation(named: "LoopA", at: PlanPoint(x: 200 * unit, y: 340 * unit))
        let stLoop1 = try world.buildStation(named: "LoopB", at: PlanPoint(x: 500 * unit, y: 340 * unit))
        try world.addTrackPlatform(stLoop0.id, on: loopEdge, from: 20 * unit, to: 180 * unit)
        try world.addTrackPlatform(stLoop1.id, on: loopEdge, from: 320 * unit, to: 480 * unit)
        let loopLine = try world.createLine(named: "Loop-O", stops: [stLoop0.id, stLoop1.id])
        let loopTrain = try world.purchaseTrain(named: "323-series", as: .b)
        try world.assignTrain(loopTrain.id, to: loopLine.id)

        // Baseline without quad group: `.b` train classifies edges as `.thirdRail`.
        let baselineKinds = Map3DTrackKind.edges(in: world)
        XCTAssertEqual(baselineKinds[edges[1]], .thirdRail)
        XCTAssertEqual(baselineKinds[loopEdge], .thirdRail)

        // With explicit quad group enabled (default ballast + edges[0] & auxEdge designated slab):
        let group = Map3DQuadTrackGroup(
            id: "jrwest:A-dc1500v",
            order: .directional(.outer),
            section: .through,
            gauge: .cape,
            viaduct: .railway,
            tracks: slots,
            trackKind: .ballast,
            slabEdges: [edges[0], auxEdge],
            auxiliaryEdges: [auxEdge]
        )
        let quadKinds = Map3DQuadTrackGroups.$injected.withValue([group]) {
            Map3DTrackKind.edges(in: world)
        }
        XCTAssertEqual(quadKinds[edges[0]], .slab, "designated slab edge resolves to conventional .slab")
        XCTAssertEqual(quadKinds[auxEdge], .slab, "auxiliary siding/crossover resolves to explicit .slab")
        XCTAssertNil(quadKinds[edges[1]], "ballast member edge overrides .thirdRail back to conventional .ballast (nil in non-ballast map)")
        XCTAssertTrue((quadKinds[edges[0]] ?? .ballast).hasOverheadLine)
        XCTAssertFalse((quadKinds[edges[0]] ?? .ballast).ridesMetroViaduct)
        XCTAssertTrue((quadKinds[edges[1]] ?? .ballast).hasOverheadLine)
        XCTAssertFalse((quadKinds[edges[1]] ?? .ballast).ridesMetroViaduct)
        // Non-quad Osaka Loop Line edge remains 100% untouched.
        XCTAssertEqual(quadKinds[loopEdge], baselineKinds[loopEdge], "non-quad line must stay completely unaffected")
    }

    /// DC 1,500 V four-track overhead line (§6.2):
    /// - 4 tracks emit 4 distinct contact wires and 4 messenger wires;
    /// - Shared portal gantries stay <= 40 m apart, with island-zone intermediate
    ///   masts on Q-II and zero overlap with 2.0 m urban noise barriers;
    /// - Portal longitudinal phase stays identical across 512 m chunk clips.
    func testQuadOverheadEmitsFourContactWiresSharedPortalsClearOfNoiseWallsAndCrossChunkPhaseAligned() throws {
        for section in [QuadSection.through, QuadSection.twinIslands] {
            var world = try makeEmptyWorld(widthMetres: 1_600, heightMetres: 500)
            let (slots, _, _) = try buildStraightQuadTracks(
                in: &world,
                section: section,
                structure: .elevated,
                heightMetres: 12,
                centreYMetres: 250,
                startXMetres: 100,
                endXMetres: 1_220
            )
            let group = Map3DQuadTrackGroup(
                id: "jrwest:A-ohl-\(section)",
                order: .directional(.outer),
                section: section,
                gauge: .cape,
                viaduct: .railway,
                barrier: .noiseBarrier,
                tracks: slots
            )
            let snapshot = world.railwaySnapshot()
            var fullBuilder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            Map3DQuadTrackGroups.$injected.withValue([group]) {
                _ = fullBuilder.addTrack(snapshot)
                fullBuilder.addViaducts()
                fullBuilder.addOverheadLine()
            }

            XCTAssertEqual(fullBuilder.state.quadTrack.builtOverheads.count, 1, "\(section)")
            let ohl = try XCTUnwrap(fullBuilder.state.quadTrack.builtOverheads.first)
            XCTAssertEqual(ohl.slotIndices, [0, 1, 2, 3], "\(section)")
            XCTAssertEqual(ohl.contactWireTrackCount, 4, "four tracks emit four contact wires (\(section))")
            XCTAssertEqual(ohl.messengerWireTrackCount, 4, "four tracks emit four messenger wires (\(section))")
            XCTAssertGreaterThanOrEqual(ohl.portalCount, 28, "\(section)")
            XCTAssertLessThanOrEqual(ohl.maxPortalSpacing, 40.01, "portal spacing <= 40 m (\(section))")
            XCTAssertEqual(ohl.barrierKind, .noiseBarrier, "\(section)")
            XCTAssertEqual(ohl.wallOverlaps, 0, "zero portal mast overlap with 2.0 m urban noise barriers (\(section))")
            XCTAssertGreaterThan(ohl.edgeMastCount, 0, "\(section)")
            if section == .twinIslands {
                XCTAssertEqual(ohl.islandMastCount, ohl.portalCount * 2, "Q-II twin-island places 2 intermediate island-zone columns per portal")
            } else {
                XCTAssertEqual(ohl.islandMastCount, 0, "Q-L plain section places zero columns in 5 m track gaps")
            }

            // Directly verify every portal mast stays strictly outside the left and
            // right 2.0 m noise barrier footprints.
            let mastHalf = Map3DScene.Builder.quadPortalMastWidth * 0.5
            for off in ohl.mastLateralOffsets {
                XCTAssertTrue(
                    off - mastHalf > ohl.leftBarrierRange.upperBound && off + mastHalf < ohl.rightBarrierRange.lowerBound,
                    "mast at offset \(off) must stay clear of 2.0 m noise walls (\(ohl.leftBarrierRange), \(ohl.rightBarrierRange))"
                )
            }

            // Cross-chunk global phase alignment: building only the second chunk
            // window [400 m .. 1100 m] must place interior portals at the exact
            // same global world X coordinates as the full build.
            let subRegion = WorldRegion(minX: 400 * metre, minY: 0, maxX: 1_100 * metre, maxY: 500 * metre)
            var chunkBuilder = Map3DScene.Builder(originX: 0, originY: 0, region: subRegion, world: world)
            Map3DQuadTrackGroups.$injected.withValue([group]) {
                _ = chunkBuilder.addTrack(snapshot)
                chunkBuilder.addViaducts()
                chunkBuilder.addOverheadLine()
            }
            let chunkOhl = try XCTUnwrap(chunkBuilder.state.quadTrack.builtOverheads.first)
            let fullInterior = ohl.portalGlobalS.filter { $0 > 420 && $0 < 1_080 }
            let chunkInterior = chunkOhl.portalGlobalS.filter { $0 > 420 && $0 < 1_080 }
            XCTAssertFalse(fullInterior.isEmpty)
            XCTAssertEqual(chunkInterior.count, fullInterior.count, "cross-chunk portal count matches (\(section))")
            for (a, b) in zip(fullInterior, chunkInterior) {
                XCTAssertEqual(a, b, accuracy: 0.05, "portal phase must align across 512 m chunks (\(section))")
            }
        }
    }

    /// D0 zero-change defense (decision 1338): a non-quad double-track scene
    /// with platforms, a high-speed station and overhead catenary skips all D3
    /// quad-track paths and produces zero differences across all three fixed
    /// cameras (`oblique`, `stationEnd`, `overhead`) in ``Map3DFrameLedger``.
    func testNonQuadSceneWithPlatformsAndOverheadHasZeroDiffInD0FixedCameras() throws {
        var world = try makeEmptyWorld(widthMetres: 1_200, heightMetres: 400)
        var edges: [TrackEdgeID] = []
        for offset in [-5.0, 0.0] {
            let yWorld = Int64((200 + offset) * metre)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: yWorld, z: 10 * unit))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 700 * unit, y: yWorld, z: 10 * unit))
            edges.append(try world.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape))
        }
        let st = try world.buildStation(named: "Baseline", at: PlanPoint(x: 400 * unit, y: 200 * unit))
        for edge in edges {
            try world.addTrackPlatform(st.id, on: edge, from: 200 * unit, to: 360 * unit)
        }

        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot, frame: nil, suppressed: [:])
        builder.addViaducts()
        builder.addOverheadLine()
        XCTAssertTrue(builder.state.quadTrack.builtPlatforms.isEmpty)
        XCTAssertTrue(builder.state.quadTrack.builtOverheads.isEmpty)
        XCTAssertTrue(builder.state.quadTrack.overheadLineIndices.isEmpty)

        let first = Map3DScene(world: world)
        let second = Map3DScene(world: world)
        let totalsA = Map3DFrameLedger.Totals(first)
        let totalsB = Map3DFrameLedger.Totals(second)
        XCTAssertGreaterThan(totalsA.triangles, 0)
        XCTAssertEqual(Map3DFrameLedger.Totals.differences(totalsA, totalsB, scene: "non-quad-d3-baseline"), [])

        var overhead = Map3DCamera(target: .zero, distance: 1_400, heading: 0, viewport: (402, 874))
        overhead.pitch = 0
        let cameras: [(String, Map3DCamera)] = [
            ("oblique", Map3DCamera(target: .zero, distance: 700, heading: 0.6, viewport: (402, 874))),
            ("stationEnd", Map3DCamera(target: .zero, distance: 160, heading: 2.2, viewport: (402, 874))),
            ("overhead", overhead),
        ]
        for (name, camera) in cameras {
            let before = Map3DFrameLedger(scene: "non-quad-d3-baseline", camera: name, of: first, camera: camera, models: nil)
            let after = Map3DFrameLedger(scene: "non-quad-d3-baseline", camera: name, of: second, camera: camera, models: nil)
            XCTAssertEqual(before.problems, [])
            XCTAssertEqual(Map3DFrameLedger.differences(before, after), [])
        }
    }
}
