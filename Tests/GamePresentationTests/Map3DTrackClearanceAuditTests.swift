import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1210: automated railway structure-gauge clearance audit covering
/// vegetation props, roadside non-station buildings, platform waiting crowds,
/// and non-level-crossing pedestrians across all active same-level tracks.
final class Map3DTrackClearanceAuditTests: XCTestCase {
    // MARK: - Spatial-grid & clipping unit invariants

    func testSpatialGridDetectsSameLevelIntrusionAndIgnoresVerticalSeparation() {
        let track = [Map3DPoint(0, 10, 0), Map3DPoint(100, 10, 0)]
        let grid = Map3DTrackClearance.Grid(tracks: [(points: track, isTunnel: false)])

        // Same level inside ±2.5 m -> intrudes.
        XCTAssertTrue(grid.intrudes(x: 50, z: 2.0, yMin: 10, yMax: 12, radius: Map3DTrackClearance.treeRadius))
        // Outside ±2.5 m -> clear.
        XCTAssertFalse(grid.intrudes(x: 50, z: 2.8, yMin: 10, yMax: 12, radius: Map3DTrackClearance.treeRadius))
        // Ground-level person under an elevated 10 m viaduct (y ∈ [0, 1.85]) -> clear.
        XCTAssertFalse(grid.intrudes(x: 50, z: 0.2, yMin: 0, yMax: Map3DTrackClearance.personHeight, radius: Map3DTrackClearance.streetPersonRadius))
        // Tall 10 m tree under a 10 m viaduct (y ∈ [0, 10] overlaps [9.5, 15.5]) -> intrudes.
        XCTAssertTrue(grid.intrudes(x: 50, z: 1.0, yMin: 0, yMax: 10, radius: Map3DTrackClearance.treeRadius))
        // Surface person over a deep -12 m tunnel -> clear.
        let tunnelGrid = Map3DTrackClearance.Grid(tracks: [(points: [Map3DPoint(0, -12, 0), Map3DPoint(100, -12, 0)], isTunnel: true)])
        XCTAssertFalse(tunnelGrid.intrudes(x: 50, z: 0, yMin: 0, yMax: Map3DTrackClearance.personHeight, radius: Map3DTrackClearance.streetPersonRadius))
    }

    func testClipSpotsRemovesIntrudingStationFrontAndPreservesLevelCrossingSidewalk() throws {
        // Two parallel tracks at z = 0 and z = 8 (island platform centred at z = 4).
        let grid = Map3DTrackClearance.Grid(tracks: [
            (points: [Map3DPoint(0, 0, 0), Map3DPoint(80, 0, 0)], isTunnel: false),
            (points: [Map3DPoint(0, 0, 8), Map3DPoint(80, 0, 8)], isTunnel: false),
        ])
        let platformPath = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(10, 1.16, 4), Map3DPoint(70, 1.16, 4)]))
        let badFrontPath = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(10, 0.05, 8.2), Map3DPoint(70, 0.05, 8.2)]))
        let crossingSidewalkPath = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(40, 0.05, -20), Map3DPoint(40, 0.05, 25)]))
        let nonCrossingSidewalkPath = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(5, 0.05, -1), Map3DPoint(25, 0.05, -1)]))

        let spots: [Map3DStreetLife.Spot] = [
            Map3DStreetLife.Spot(kind: .platform, path: platformPath, width: 0.9, people: 0, station: StationID(rawValue: 1), seed: (1, 1)),
            Map3DStreetLife.Spot(kind: .stationFront, path: badFrontPath, width: 2.5, people: 0, station: StationID(rawValue: 1), seed: (2, 1)),
            Map3DStreetLife.Spot(kind: .sidewalk, path: crossingSidewalkPath, width: 0.4, people: 6, station: nil, seed: (3, 1)),
            Map3DStreetLife.Spot(kind: .sidewalk, path: nonCrossingSidewalkPath, width: 0.4, people: 6, station: nil, seed: (4, 1)),
        ]
        let crossing = Map3DTrackClearance.CrossingZone(
            point: Map3DPoint(40, 0, 4),
            along: Map3DPoint(0, 0, 1),
            halfLength: 9,
            halfWidth: 5
        )
        let clipped = Map3DTrackClearance.clipSpots(spots, against: grid, crossings: [crossing])
        XCTAssertEqual(clipped.filter { $0.kind == .platform }.count, 1, "clear island platform spot preserved")
        XCTAssertTrue(clipped.filter { $0.kind == .stationFront }.isEmpty, "stationFront sitting on partner track removed")
        XCTAssertEqual(clipped.filter { $0.kind == .sidewalk }.count, 1, "non-crossing track-hugging sidewalk removed; crossing sidewalk kept")
    }

    // MARK: - Island platform & multi-track station crowd regression (real-device bug)

    /// Builds a double-track surface island-platform station where two tracks
    /// run parallel 7 m apart with an island platform between them, and verifies
    /// that waiting passengers appear on the platform while ZERO pedestrians
    /// stand on either track centreline.
    func testIslandPlatformNeverSpawnsStationCrowdOnPartnerTrack() throws {
        let station = StationID(rawValue: 1)
        let trackA = [Map3DPoint(-60, Map3DScene.railLift, 0), Map3DPoint(60, Map3DScene.railLift, 0)]
        let trackB = [Map3DPoint(-60, Map3DScene.railLift, 7.2), Map3DPoint(60, Map3DScene.railLift, 7.2)]
        let world = try makeWorld(width: 2_048, height: 2_048, balance: 1_000_000)
        var builder = Map3DScene.Builder(
            originX: 1_024, originY: 1_024,
            region: WorldRegion(minX: 0, minY: 0, maxX: 2_048, maxY: 2_048),
            world: world
        )
        builder.state.track.trackLines = [
            (points: trackA, kind: .surface),
            (points: trackB, kind: .surface),
        ]
        // Simulate island platform on trackA's right (towards trackB at +7.2 m):
        // edge = 1.6 m, half-width = 7.2 / 2 - 1.6 = 2.0 m, offset = 1.6 + 1.0 = 2.6 m.
        builder.addStationLife(line: trackA, offset: 2.6, width: 2.0, station: station, outside: false)
        // Also simulate a mistakenly added `outside: true` spot to prove the final pass catches it too.
        builder.addStationLife(line: trackA, offset: 2.6, width: 2.0, station: station, outside: true)
        builder.clearPropsAndStreetLifeOffTracks()

        let grid = builder.trackClearanceGrid()
        var activity = Map3DStreetLife.Activity()
        activity.platform[station] = 36
        activity.front[station] = 60

        let frame = builder.streetLife.frame(
            target: Map3DPoint(0, 1, 3.6),
            distance: 100,
            time: 12,
            detail: .full,
            activity: activity
        )
        XCTAssertGreaterThan(frame.people, 10, "waiting passengers still appear on the island platform")
        for instance in frame.instances {
            let x = instance.transform[12], y = instance.transform[13], z = instance.transform[14]
            let dist = grid.nearestTrackDistance(
                x: x, z: z, yMin: y, yMax: y + Map3DTrackClearance.personHeight,
                within: Map3DTrackClearance.platformPersonRadius
            )
            XCTAssertNil(dist, "person at (\(x), \(y), \(z)) intruded within \(Map3DTrackClearance.platformPersonRadius) m of track (\(dist ?? -1) m)")
        }
    }

    // MARK: - Full-line automated structure-gauge clearance audit (< 2 s)

    private static let highSpeedWorld: Result<GameWorld, Error> = Result {
        try HighSpeedDemo.make(in: .traditionalChinese, railways: HighSpeedDemoTests.railways())
    }

    private func auditScene(
        _ scene: Map3DScene,
        world: GameWorld,
        label: String,
        checkRoadsideFrontage: Bool = true
    ) {
        let snapshot = world.railwaySnapshot()
        var tracks: [(points: [Map3DPoint], isTunnel: Bool)] = []
        for alignment in snapshot.edges {
            let pts = alignment.geometry.points.map { scene.point($0) + Map3DPoint(0, Map3DScene.railLift, 0) }
            if pts.count >= 2 {
                tracks.append((points: pts, isTunnel: alignment.edge.structure == .tunnel))
            }
        }
        for lane in scene.realTrains?.shownLanes ?? [] where lane.count >= 2 {
            tracks.append((points: lane, isTunnel: false))
        }
        let grid = Map3DTrackClearance.Grid(tracks: tracks)
        XCTAssertFalse(grid.segments.isEmpty, "\(label): expected active track segments")

        let crossings: [Map3DTrackClearance.CrossingZone] = scene.levelCrossings.map { crossing in
            Map3DTrackClearance.CrossingZone(
                point: crossing.point,
                along: crossing.along,
                halfLength: crossing.spread / 2 + 4.5,
                halfWidth: crossing.kind.width(ramp: false) / 2 + 4.5
            )
        }

        // 1. Vegetation props (trees, studio species trees, conifers, shrubs/bushes).
        let vegHeights = Map3DTrackClearance.vegetationModelHeights
        var treeIntrusions = 0
        for chunk in scene.chunks {
            for prop in chunk.props {
                guard let baseHeight = vegHeights[prop.model] else { continue }
                let x = prop.transform[12], y = prop.transform[13], z = prop.transform[14]
                let scale = (prop.transform[0] * prop.transform[0]
                    + prop.transform[1] * prop.transform[1]
                    + prop.transform[2] * prop.transform[2]).squareRoot()
                let height = baseHeight * max(scale, 0.5)
                if grid.intrudes(x: x, z: z, yMin: y, yMax: y + height, radius: Map3DTrackClearance.treeRadius) {
                    treeIntrusions += 1
                }
            }
        }
        XCTAssertEqual(treeIntrusions, 0, "\(label): vegetation props intruded within ±\(Map3DTrackClearance.treeRadius) m of active track")

        // 2. Pedestrians & platform waiting crowds (both spot bands and rendered frame instances).
        var spotIntrusions = 0
        for spot in scene.streetLife.spots {
            let radius = spot.kind == .platform ? Map3DTrackClearance.platformPersonRadius : Map3DTrackClearance.streetPersonRadius
            let allowCrossings = spot.kind == .sidewalk && !crossings.isEmpty
            let steps = max(2, Int((spot.path.length / 2.0).rounded(.up)))
            for s in 0...steps {
                let d = spot.path.length * Float(s) / Float(steps)
                let place = spot.path.at(d)
                for u: Float in [-spot.width, 0, spot.width] {
                    let foot = place.point + place.right * u
                    if allowCrossings && crossings.contains(where: { $0.contains(foot) }) { continue }
                    if grid.intrudes(x: foot.x, z: foot.z, yMin: foot.y, yMax: foot.y + Map3DTrackClearance.personHeight, radius: radius) {
                        spotIntrusions += 1
                    }
                }
            }
        }
        XCTAssertEqual(spotIntrusions, 0, "\(label): pedestrian / platform spot samples intruded into track structure gauge")

        // Rendered crowd instances at every station platform with realistic busy crowds.
        var activity = Map3DStreetLife.Activity()
        for station in world.stations {
            activity.platform[station.id] = 36
            activity.front[station.id] = 60
        }
        var renderedPersonIntrusions = 0
        let personModels = Set(Map3DStreetModel.allCases.filter(\.isPerson).compactMap { Map3DModelCatalog.standard.index(of: $0.modelName) })
        let platformTargets = scene.streetLife.spots.filter { $0.kind == .platform }.map { $0.path.at($0.path.length / 2).point }
        for target in platformTargets {
            let frame = scene.streetLife.frame(target: target, distance: 120, time: 30, detail: .full, activity: activity)
            for instance in frame.instances where personModels.contains(instance.model) {
                let foot = Map3DPoint(instance.transform[12], instance.transform[13], instance.transform[14])
                if crossings.contains(where: { $0.contains(foot) }) { continue }
                if grid.intrudes(x: foot.x, z: foot.z, yMin: foot.y, yMax: foot.y + Map3DTrackClearance.personHeight,
                                 radius: Map3DTrackClearance.platformPersonRadius) {
                    renderedPersonIntrusions += 1
                }
            }
        }
        XCTAssertEqual(renderedPersonIntrusions, 0, "\(label): rendered platform/station pedestrians intruded onto track")

        // 3. Roadside non-station building footprints (via builder track-outline invariant).
        if checkRoadsideFrontage {
            let farBoxIntrusions = scene.chunks.reduce(0) { count, chunk in
                count + chunk.farBoxes.filter { box in
                    let hw = box.width / 2, hl = box.length / 2
                    let forward = Map3DPoint(box.alongX, 0, box.alongZ).normalized ?? Map3DPoint(1, 0, 0)
                    let right = Map3DPoint(-forward.z, 0, forward.x)
                    let c = Map3DPoint(box.x, box.y, box.z)
                    let ring = [
                        c + forward * hl + right * hw,
                        c + forward * hl - right * hw,
                        c - forward * hl - right * hw,
                        c - forward * hl + right * hw,
                    ]
                    return grid.intrudesPolygon(ring, yMin: box.y, yMax: box.y + box.height, radius: Map3DTrackClearance.buildingRadius)
                }.count
            }
            XCTAssertEqual(farBoxIntrusions, 0, "\(label): roadside non-station building boxes intruded within ±\(Map3DTrackClearance.buildingRadius) m of track")
        }
    }

    /// Fast (< 1 s) end-to-end scene clearance audit covering a real `Map3DScene`
    /// with surface railway, stations, seeded streets, roadside buildings, trees
    /// and platform crowds.
    func testCompactTownLineClearsTreesBuildingsAndPedestrians() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 5, row: 1)
        try track.build(in: &world)
        _ = try track.buildStation(named: "East", beside: 1, at: 0, in: &world)
        _ = try track.buildStation(named: "West", beside: 3, at: 0, in: &world)
        let scene = Map3DScene(world: world)
        XCTAssertFalse(scene.streetLife.spots.filter { $0.kind == .platform }.isEmpty)
        auditScene(scene, world: world, label: "compact-line")
    }

    /// Full multi-station HSR audit (Nangang, Taipei, Hsinchu, Taichung — covers
    /// island platforms, loops, elevated/surface/underground tracks). Set
    /// `TRACK_CLEARANCE_FULL=1` to run the full-map sweep.
    func testHighSpeedDemoStationsClearTracksOfTreesBuildingsAndPlatformCrowds() throws {
        guard ProcessInfo.processInfo.environment["TRACK_CLEARANCE_FULL"] != nil else {
            throw XCTSkip("Set TRACK_CLEARANCE_FULL=1 to run the multi-station HighSpeedDemo clearance sweep.")
        }
        let world = try Self.highSpeedWorld.get()
        for station in world.stations where ["南港", "台北", "新竹", "台中"].contains(station.name) {
            let scene = Map3DScene(world: world, focus: (x: Double(station.point.x), y: Double(station.point.y)))
            auditScene(scene, world: world, label: "HSR-\(station.name)")
        }
    }
}
