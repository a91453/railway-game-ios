import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 392: the 3D map's platforms stand clear of every track, so a
/// train stopping at a platform or passing one, and the cab view riding
/// it, never runs into a platform (TestFlight 86.1, the owner's iPhone:
/// 「過站的時候會撞到月台」).
final class Map3DPlatformClearanceTests: XCTestCase {
    // MARK: - Releasable cache, shared snapshot/stopping tracks, and parallel station checks (decision 2547)

    private final class HighSpeedCache: @unchecked Sendable {
        private let lock = NSLock()
        private var world: GameWorld?

        func get() throws -> GameWorld {
            if let existing = lock.withLock({ world }) { return existing }
            let built = try HighSpeedDemo.make(in: .traditionalChinese, railways: HighSpeedDemoTests.railways())
            lock.withLock { world = built }
            return built
        }

        func clear() {
            lock.withLock { world = nil }
        }
    }

    private static let highSpeedCache = HighSpeedCache()

    override class func tearDown() {
        highSpeedCache.clear()
        MainActor.assumeIsolated { GameSession.letWaitingRunsAheadEnd() }
        super.tearDown()
    }

    /// The high-speed demo as a device opens it, released in `tearDown()`.
    private static func highSpeedWorld() throws -> GameWorld {
        try highSpeedCache.get()
    }

    /// How far a platform's body comes over a track: positive where it is
    /// closer to the track's middle than its edge stands from its own
    /// (metres), with where.
    struct Intrusion: CustomStringConvertible, Sendable {
        let station: String
        let metres: Float
        var description: String { "\(station) \(String(format: "%.2f", metres)) m" }
    }

    /// Every platform of the scene round `focus` against every track
    /// laid there: the deepest a platform's body reaches within its edge's
    /// distance (1.76 m at a high-speed station, else 1.6 m) of a track's
    /// middle, for each station, beyond its ends' last 2 m; and how many
    /// platforms each station has.
    static func intrusions(world: GameWorld, focus: (x: Double, y: Double)) -> (found: [Intrusion], laid: [StationID: Int]) {
        intrusions(world: world, snapshot: world.railwaySnapshot(), stopping: Map3DStoppingTracks(world: world), focus: focus)
    }

    private static func intrusions(
        world: GameWorld, snapshot: RailwaySnapshot, stopping: Map3DStoppingTracks, focus: (x: Double, y: Double)
    ) -> (found: [Intrusion], laid: [StationID: Int]) {
        let frame = Map3DScene.frame(world: world, focus: focus)
        var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
        // As ``Map3DScene`` sets them, before the platforms in them.
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.state.underground.undergroundStations = Map3DUndergroundStations(
            snapshot, point: builder.point, cover: builder.trackCover, stopping: stopping
        )
        _ = builder.addTrack(snapshot)
        // Decision 2244: the map draws the studio's platforms at Taichung;
        // these are the game's own, as without its model.
        builder.addPlatforms(snapshot, suppressed: [:])
        var deepest: [StationID: Float] = [:]
        // Decision 2354: those in tunnels too (decision 860), in their
        // stations' boxes: the bought line's Nangang and Taipei.
        let platforms = builder.state.platforms.laidPlatforms + builder.state.underground.laidUnderground
        let laid = Dictionary(grouping: platforms, by: \.station).mapValues(\.count)
        // Precompute per-track XZ bounding boxes once so distant tracks skip
        // point-by-point checks without altering any comparison.
        let trackBoxes: [(points: [Map3DPoint], minX: Float, maxX: Float, minZ: Float, maxZ: Float)] = builder.state.track.trackLines.compactMap { track in
            guard let first = track.points.first else { return nil }
            var loX = first.x, hiX = first.x, loZ = first.z, hiZ = first.z
            for p in track.points.dropFirst() {
                if p.x < loX { loX = p.x } else if p.x > hiX { hiX = p.x }
                if p.z < loZ { loZ = p.z } else if p.z > hiZ { hiZ = p.z }
            }
            return (track.points, loX, hiX, loZ, hiZ)
        }
        for platform in platforms {
            let edge = world.isHighSpeedStation(platform.station) ? Map3DScene.Builder.highSpeedPlatformEdge : Map3DScene.Builder.platformEdge
            let line = platform.line, across = Map3DMesh.acrossDirections(line)
            let inner = platform.offset - platform.width / 2, outer = platform.offset + platform.width / 2
            var along: [Float] = [0]
            along.reserveCapacity(line.count)
            for index in 1..<line.count { along.append(along[index - 1] + (line[index] - line[index - 1]).length) }
            let length = along.last ?? 0
            guard let firstPoint = line.first else { continue }
            var loX = firstPoint.x, hiX = firstPoint.x, loZ = firstPoint.z, hiZ = firstPoint.z
            for p in line.dropFirst() {
                if p.x < loX { loX = p.x } else if p.x > hiX { hiX = p.x }
                if p.z < loZ { loZ = p.z } else if p.z > hiZ { hiZ = p.z }
            }
            let minX = loX - 20, maxX = hiX + 20, minZ = loZ - 20, maxZ = hiZ + 20
            let upperAlong = length - 2
            for track in trackBoxes where track.maxX > minX && track.minX < maxX && track.maxZ > minZ && track.minZ < maxZ {
                for point in track.points where point.x > minX && point.x < maxX && point.z > minZ && point.z < maxZ {
                    // The nearest sample of the platform's line (squared
                    // Euclidean distance is strictly monotonic with `.length`),
                    // and how far across it the track's middle lies there.
                    var bestIndex = 0
                    var bestDistSq = Float.infinity
                    for i in 0..<line.count {
                        let d = line[i] - point
                        let distSq = d.x * d.x + d.y * d.y + d.z * d.z
                        if distSq < bestDistSq {
                            bestDistSq = distSq
                            bestIndex = i
                        }
                    }
                    guard along[bestIndex] > 2, along[bestIndex] < upperAlong,
                          bestDistSq < 400, abs(point.y - line[bestIndex].y) < 3
                    else { continue }
                    let lateral = (point - line[bestIndex]).dot(across[bestIndex])
                    let clearance = lateral < inner ? inner - lateral : lateral > outer ? lateral - outer : -min(lateral - inner, outer - lateral)
                    deepest[platform.station] = max(deepest[platform.station] ?? -.infinity, edge - clearance)
                }
            }
        }
        let found = deepest.filter { $0.value > 0.01 }
            .map { Intrusion(station: world.station(id: $0.key)?.name ?? "\($0.key.rawValue)", metres: $0.value) }
            .sorted { $0.station < $1.station }
        return (found, laid)
    }

    private final class WorkerPool<T: Sendable>: @unchecked Sendable {
        let lock = NSLock()
        var next = 0
        var results: [T?]
        init(_ count: Int) { results = Array(repeating: nil, count: count) }
        func take(_ count: Int) -> Int? { lock.withLock { guard next < count else { return nil }; defer { next += 1 }; return next } }
        func store(_ index: Int, _ result: T) { lock.withLock { results[index] = result } }
    }

    private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) -> T) -> [T] {
        guard count > 1 else { return (0..<count).map(work) }
        let workers = min(count, max(1, min(ProcessInfo.processInfo.activeProcessorCount, 4)))
        let pool = WorkerPool<T>(count), group = DispatchGroup()
        for _ in 0..<workers {
            group.enter()
            let thread = Thread {
                while let index = pool.take(count) { pool.store(index, work(index)) }
                group.leave()
            }
            thread.stackSize = 16 << 20
            thread.start()
        }
        group.wait()
        return pool.results.map { $0! }
    }

    private struct SceneResult: Sendable {
        let found: [Intrusion]
        let laid: [StationID: Int]
    }

    func testTheHighSpeedDemosPlatformsStandClearOfEveryTrack() throws {
        let world = try Self.highSpeedWorld()
        let snapshot = world.railwaySnapshot()
        let stopping = Map3DStoppingTracks(world: world)
        // A train's body is drawn 2.9 m wide on its track's middle; the
        // platform's edge stands where the real one does from it, 1.76 m
        // on the High Speed Rail. On origin/main every station's platforms
        // reached 2.2 m to 2.5 m past that, over the next track's middle:
        // the through track's and its loop's, 5 m apart and staggered
        // 10 m, were taken for an island 11 m wide.
        // An end (Nangang), the island stations' first (Taipei), a
        // turnback station with second loops (Taichung) and a plain one
        // (Hsinchu); 1.6 m at the depots, which are not high-speed
        // stations.
        let targets: Set<String> = ["南港", "台北", "新竹", "台中", "烏日機廠"]
        let stations = world.stations.filter { targets.contains($0.name) }
        let scenes = Self.parallel(stations.count) { index -> SceneResult in
            let station = stations[index]
            let result = Self.intrusions(world: world, snapshot: snapshot, stopping: stopping, focus: (x: Double(station.point.x), y: Double(station.point.y)))
            return SceneResult(found: result.found, laid: result.laid)
        }
        XCTAssertEqual(scenes.count, stations.count)
        var found: [Intrusion] = []
        for (station, scene) in zip(stations, scenes) {
            found += scene.found
            // Its side platforms beside the loops (or the end's platform
            // tracks) are still there.
            if !station.isDepot { XCTAssertGreaterThanOrEqual(scene.laid[station.id] ?? 0, 2, station.name) }
        }
        XCTAssertEqual(found.map(\.description), [], "platforms over a track")
    }
}

extension Map3DPlatformClearanceTests {
    /// A platform's line 100 m along x at z 0, at the rails' height.
    private static let line = stride(from: Float(-50), through: 50, by: 10).map { Map3DPoint($0, Map3DScene.railLift, 0) }

    private static func track(_ z: Float, from: Float = -80, to: Float = 80, y: Float = 0) -> [Map3DPoint] {
        [Map3DPoint(from, y, z), Map3DPoint(to, y, z)]
    }

    func testTheNearestTrackEitherSideIsMeasuredAcrossThePlatformsLine() {
        // Left is across the line's negative side: 5 m one way and 12 m
        // the other, the nearer of two on a side.
        let across = Map3DMesh.acrossDirections(Self.line)[0]
        let left: Float = across.z > 0 ? -1 : 1
        let near = Map3DScene.Builder.nearestTracks(beside: Self.line, others: [
            Self.track(left * 5), Self.track(left * 9), Self.track(-left * 12),
        ])
        XCTAssertEqual(near[0], 5, accuracy: 0.01)
        XCTAssertEqual(near[1], 12, accuracy: 0.01)
    }

    func testTracksBeyondItsEndsAboveOrBelowOrItsOwnAreNotBesideIt() {
        let near = Map3DScene.Builder.nearestTracks(beside: Self.line, others: [
            Self.track(4, from: 60, to: 120),   // beyond its end
            Self.track(-4, y: 8),               // on a viaduct over it
            Self.track(0.5),                    // its own, past a node
            Self.track(20),                     // too far
        ])
        XCTAssertEqual(near, [.infinity, .infinity])
    }
}
