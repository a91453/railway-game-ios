import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DStreamingMemoryGuardTests: XCTestCase {
    private typealias Pressure = Map3DStreaming.MemoryPressure
    private typealias Key = Map3DStreaming.Key

    private func window(radius: Double = 0) -> Map3DStreaming.Window {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let half = 50_000 * metre
        let grid = Map3DStreaming(originX: half, originY: half,
                                  map: WorldRegion(minX: 0, minY: 0, maxX: 2 * half, maxY: 2 * half))
        let reach = radius * metre
        return Map3DStreaming.Window(grid: grid, region: WorldRegion(minX: half - reach, minY: half - reach,
                                                                    maxX: half + reach, maxY: half + reach))
    }

    func testThresholdsAndWarningCooldown() {
        XCTAssertEqual(Pressure(available: 0), .normal)
        XCTAssertEqual(Pressure(available: 1_000 << 20), .normal)
        XCTAssertEqual(Pressure(available: (1_000 << 20) - 1), .warning)
        XCTAssertEqual(Pressure(available: 500 << 20), .warning)
        XCTAssertEqual(Pressure(available: (500 << 20) - 1), .critical)
        XCTAssertEqual(Pressure(available: 1, at: 5, lastWarning: 4), .critical)
        XCTAssertEqual(Pressure(available: 0, at: 5, lastWarning: 4), .warning)
        XCTAssertEqual(Pressure(available: 2 << 30, at: 13.99, lastWarning: 4), .warning)
        XCTAssertEqual(Pressure(available: 2 << 30, at: 14, lastWarning: 4), .normal)
    }

    func testNormalKeepsFiveByFiveAndSecondBuilderWhileWarningAllowsOnlyOne() {
        let east = SIMD2<Float>(1, 0)
        var original = window()
        let first = original.step(target: .zero, at: 0).build
        XCTAssertEqual(first.count, 25)
        for available: UInt64 in [0, 1_000 << 20] {
            var normal = window()
            let memory = Pressure(available: available)
            XCTAssertEqual(normal.step(target: .zero, at: 0, memory: memory).build, first)
            XCTAssertFalse(normal.step(target: .zero, at: 1, ahead: east, memory: memory).build.isEmpty)
        }
        var limited = window()
        let small = limited.step(target: .zero, at: 0, memory: .warning).build
        XCTAssertEqual(small.count, 9)
        XCTAssertTrue(limited.step(target: .zero, at: 1, ahead: east, memory: .warning).build.isEmpty)
        XCTAssertTrue(limited.step(target: Map3DPoint(500, 0, 0), at: 2, memory: .warning).build.isEmpty)
        XCTAssertEqual(limited.building, small)
        XCTAssertTrue(limited.finished(small, generation: 0))
        XCTAssertFalse(limited.step(target: Map3DPoint(500, 0, 0), at: 2.01, memory: .warning).build.isEmpty)
    }

    func testWarningDoesNotFillPastWantedOrExpandEditedBlock() {
        var limited = window(radius: 4_096)
        let edge = Key(column: 5, row: 0)
        let extra = Key(column: 6, row: 0)
        limited.letGo([edge, extra])
        var normal = limited
        XCTAssertTrue(normal.step(target: .zero, at: 0).build.contains(extra))
        XCTAssertEqual(limited.step(target: .zero, at: 0, room: true, memory: .warning).build, [edge])

        var edited = window()
        let keys = Set(edited.grid.wanted(target: .zero, velocity: .zero))
        let block = edited.step(target: .zero, at: 0, priority: keys, memory: .warning).build
        XCTAssertEqual(block.count, 9)
        XCTAssertEqual(Set(block.map(\.column)).count, 3)
        XCTAssertEqual(Set(block.map(\.row)).count, 3)
    }

    func testWarningThrottlesFastRescueAndCriticalPausesEvenRescueUntilRecovery() {
        var moving = window()
        let start = moving.step(target: .zero, at: 0).build
        XCTAssertTrue(moving.finished(start, generation: 0))
        let target = Map3DPoint(1_600, 0, 0)
        var critical = moving
        let rescue = moving.step(target: target, at: 2, memory: .warning).build
        XCTAssertFalse(rescue.isEmpty)
        XCTAssertTrue(moving.buildingCoarseOnly)
        XCTAssertLessThanOrEqual(rescue.count, 9)
        XCTAssertTrue(moving.step(target: Map3DPoint(2_000, 0, 0), at: 2.5, memory: .warning).build.isEmpty)
        XCTAssertTrue(moving.finished(rescue, generation: 0, coarseOnly: true))
        XCTAssertTrue(Set(rescue).isSubset(of: moving.coarse))

        let edits: Set<Key> = [critical.grid.key(of: target)]
        XCTAssertTrue(critical.step(target: target, at: 2, priority: edits, memory: .critical).build.isEmpty)
        XCTAssertTrue(critical.building.isEmpty)
        XCTAssertTrue(critical.step(target: target, at: 3, priority: edits, memory: .critical).build.isEmpty)
        XCTAssertFalse(critical.step(target: target, at: 4, priority: edits, memory: .normal).build.isEmpty)
    }

    func testPressureShedsAndDoesNotRebuildDistantStops() {
        for memory in [Pressure.warning, .critical] {
            var wide = window(radius: 6_144)
            let far = Key(column: 10, row: 0)
            let near = Key(column: 0, row: 0)
            XCTAssertTrue(wide.built.contains(far))
            let step = wide.step(target: .zero, at: 0, stops: [Map3DPoint(30_000, 0, 0)], memory: memory)
            XCTAssertTrue(step.drop.contains(far))
            XCTAssertTrue(wide.gone.contains(far))
            XCTAssertTrue(wide.built.contains(near))
            XCTAssertTrue(step.build.isEmpty)
        }
    }

    func testCriticalShedsOffscreenImmediatelyDespitePlanningInterval() {
        var wide = window(radius: 6_144)
        let camera = Map3DCamera(distance: 250)
        let behind = Key(column: 0, row: 4)
        XCTAssertFalse(wide.grid.isSeen(behind, by: camera))
        _ = wide.step(target: .zero, at: 0, seeing: camera, memory: .warning)
        XCTAssertTrue(wide.built.contains(behind))
        let critical = wide.step(target: .zero, at: 0.01, seeing: camera, memory: .critical)
        XCTAssertTrue(critical.drop.contains(behind))
        XCTAssertTrue(critical.build.isEmpty)
        XCTAssertTrue(wide.built.contains(wide.grid.key(of: .zero)))
    }

    func testAbandonedBlockIsNotPlacedAndCanBeRetried() {
        var limited = window()
        let keys = limited.step(target: .zero, at: 0).build
        limited.abandon(keys, generation: 1, coarseOnly: false)
        XCTAssertEqual(limited.building, keys)
        limited.abandon(keys, generation: 0, coarseOnly: false)
        XCTAssertTrue(limited.building.isEmpty)
        XCTAssertFalse(limited.finished(keys, generation: 0))
        XCTAssertTrue(limited.built.isEmpty)
        let retry = limited.step(target: .zero, at: 0.01, memory: .warning).build
        XCTAssertEqual(retry.count, 9)
        XCTAssertTrue(retry.contains(limited.grid.key(of: .zero)))
    }

    func testTieredWatchRetainsLegacyThresholdAndCooldown() {
        XCTAssertEqual(Map3DMemoryWatch.least, 300 << 20)
        let tiers: [(DeviceMemoryTier, UInt64)] = [(.tight, 300), (.roomy, 500), (.ample, 800)]
        for (tier, mib) in tiers {
            let threshold = mib << 20
            XCTAssertEqual(Map3DMemoryWatch.least(for: tier), threshold)
            var watch = Map3DMemoryWatch()
            XCTAssertFalse(watch.record(available: nil, tier: tier))
            XCTAssertFalse(watch.record(available: 0, tier: tier))
            XCTAssertFalse(watch.record(available: threshold, tier: tier))
            XCTAssertTrue(watch.record(available: threshold - 1, tier: tier))
            for _ in 1..<Map3DMemoryWatch.waitWindows {
                XCTAssertFalse(watch.record(available: 1, tier: tier))
            }
            XCTAssertTrue(watch.record(available: 1, tier: tier))
        }
    }

    func testOverseasArchivesStayTogetherByWorldIncludingAllInstalledParts() throws {
        let root = Map3DRealTrainsTests.resources.appendingPathComponent("MapPacks")
        let cities: [OverseasMap] = [.hongKong, .kansai, .fukuoka, .rovaniemi]
        let packs = cities.map { MapPack(root: root.appendingPathComponent($0.packFolder)) }
        for (city, pack) in zip(cities, packs) {
            let extent = try pack.extent()
            let world = GameWorld.newGame(anchor: try XCTUnwrap(extent.anchor), bounds: try XCTUnwrap(extent.bounds), land: [])
            let selected = BaseMapTiles.cityPacks(for: world, from: packs)
            let folders = [city.packFolder] + city.partFolders.sorted()
            XCTAssertEqual(folders.count, city == .kansai ? 6 : city == .fukuoka ? 8 : 1)
            XCTAssertEqual(selected.flatMap(\.baseMapFiles).map { $0.deletingLastPathComponent().lastPathComponent }, folders)
            XCTAssertEqual(selected.flatMap(\.buildingsFiles).map { $0.deletingLastPathComponent().lastPathComponent }, folders)
        }
        // The west edge reaches the pack although the anchor lies outside.
        let edge = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 34.7, longitudeDegrees: 136.47)), land: [])
        XCTAssertEqual(BaseMapTiles.cityPacks(for: edge, from: packs).map(\.root), [packs[1].root])
        let partial = MapPack(root: packs[1].root, files: [:], activeParts: ["kansai-kyoto"])
        let installed = BaseMapTiles.cityPacks(for: edge, from: [packs[0], partial])
        XCTAssertEqual(installed.flatMap(\.buildingsFiles).map { $0.deletingLastPathComponent().lastPathComponent },
                       ["kansai", "kansai-kyoto"])
        let taiwan = GameWorld.newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds, land: [])
        XCTAssertTrue(BaseMapTiles.cityPacks(for: taiwan, from: packs).isEmpty)
        XCTAssertTrue(BaseMapTiles.cityPacks(for: GameWorld.newGame(), from: packs).isEmpty)
        let unknown = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 0, longitudeDegrees: 0)), land: [])
        XCTAssertEqual(BaseMapTiles.cityPacks(for: unknown, from: packs).map(\.root), packs.map(\.root))
    }

    func testSharedHighSpeedTrackCachesAndInvalidatesOnChange() throws {
        var world = try makeWorld(width: 16_384, height: 6_144, balance: 1_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 15_360, y: 3_072))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 2_560, y: 3_584)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 12_800, y: 3_584)).id
        try world.addTrackPlatform(west, on: edge, from: 1_024, to: 5_120)
        try world.addTrackPlatform(east, on: edge, from: 9_216, to: 13_312)
        let line = try world.createLine(named: "Express", stops: [west, east]).id

        let shared = Map3DSharedBuild()
        XCTAssertTrue(shared.highSpeedTrack(in: world).isEmpty)

        try world.setLinePerformance(line, to: .highSpeed)
        let expected = Map3DScene.Builder.highSpeedTrack(in: world)
        XCTAssertEqual(expected, [edge])
        XCTAssertEqual(shared.highSpeedTrack(in: world), expected)
        XCTAssertEqual(shared.highSpeedTrack(in: world), expected)

        try world.setLinePerformance(line, to: .standard)
        XCTAssertTrue(shared.highSpeedTrack(in: world).isEmpty)
    }

    func testTakeChunksKeepingMatchesFilteredChunksAndDropsApron() throws {
        let world = GameWorld.newGame()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: 0, minY: 0, maxX: 1_024 * metre, maxY: 1_024 * metre)
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: region, world: world)
        let a = Map3DScene.ChunkKey(column: 0, row: 0)
        let b = Map3DScene.ChunkKey(column: 1, row: 0)
        builder.meshes[a, default: Map3DMesh()].addBox(base: Map3DPoint(15, 0, 15), length: 10, width: 10, height: 5, top: 0xFF88_8888, side: 0xFF77_7777)
        builder.meshes[b, default: Map3DMesh()].addBox(base: Map3DPoint(605, 0, 15), length: 10, width: 10, height: 5, top: 0xFF66_6666, side: 0xFF55_5555)
        builder.nearMeshes[a, default: Map3DMesh()].addBox(base: Map3DPoint(15, 5, 15), length: 6, width: 6, height: 4, top: 0xFFAA_AAAA, side: 0xFF99_9999)

        let all = builder.chunks()
        XCTAssertEqual(all.count, 2)
        let expected = try XCTUnwrap(all.first { $0.column == a.column && $0.row == a.row })

        var consumed = builder
        let kept = consumed.takeChunks(keeping: [a])
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(kept[0].column, expected.column)
        XCTAssertEqual(kept[0].row, expected.row)
        XCTAssertEqual(kept[0].mesh.vertices, expected.mesh.vertices)
        XCTAssertEqual(kept[0].mesh.indices, expected.mesh.indices)
        XCTAssertTrue(consumed.meshes.isEmpty)
        XCTAssertTrue(consumed.nearMeshes.isEmpty)
    }

    // MARK: - Decision 1408

    private static let east = SIMD2<Float>(1, 0)
    /// A High Speed Rail train at ten times real time, metres a second.
    private static let fast: Float = 833

    /// A followed train's camera over `target`, looking the way it runs
    /// (east): what lies more than a kilometre or so behind is off its
    /// screen.
    private func following(_ target: Map3DPoint) -> Map3DCamera {
        Map3DCamera(target: target, distance: 250, heading: .pi / 2)
    }

    private func isPassed(_ key: Key, target: Map3DPoint, by camera: Map3DCamera, in grid: Map3DStreaming) -> Bool {
        Map3DStreaming.isBehind(key, target: target, forward: Self.east) && !grid.isSeen(key, by: camera, slack: Map3DStreaming.slack)
    }

    /// Headroom hovering at a threshold does not flip the level each time
    /// it reads a megabyte over: a level is left only with a quarter more
    /// than it was entered at, and entered as before.
    func testPressureLeavesALevelOnlyWithHeadroomToSpare() {
        let mib: UInt64 = 1 << 20
        for was in [Pressure.normal, .warning, .critical] {
            XCTAssertEqual(Pressure(available: 499 * mib, was: was), .critical)
            XCTAssertEqual(Pressure(available: 2_000 * mib, was: was), .normal)
            XCTAssertEqual(Pressure(available: 0, was: was), .normal, "unknown headroom limits nothing")
        }
        XCTAssertEqual(Pressure(available: 1_000 * mib, was: .normal), .normal)
        XCTAssertEqual(Pressure(available: 1_000 * mib, was: .warning), .warning)
        XCTAssertEqual(Pressure(available: 1_250 * mib - 1, was: .warning), .warning)
        XCTAssertEqual(Pressure(available: 1_250 * mib, was: .warning), .normal)
        XCTAssertEqual(Pressure(available: 500 * mib, was: .warning), .warning)
        XCTAssertEqual(Pressure(available: 500 * mib, was: .critical), .critical)
        XCTAssertEqual(Pressure(available: 625 * mib - 1, was: .critical), .critical)
        XCTAssertEqual(Pressure(available: 625 * mib, was: .critical), .warning)
        XCTAssertEqual(Pressure(available: 1_250 * mib - 1, was: .critical), .warning)
        XCTAssertEqual(Pressure(available: 1_250 * mib, was: .critical), .normal)
        // The watch's cooldown holds whatever the level was.
        XCTAssertEqual(Pressure(available: 2_000 * mib, at: 5, lastWarning: 4, was: .normal), .warning)

        var level = Pressure.normal, changes = 0
        for available: UInt64 in [1_010, 990, 1_010, 990, 1_010, 1_100, 1_249, 1_300] {
            let next = Pressure(available: available * mib, was: level)
            if next != level { changes += 1 }
            level = next
        }
        XCTAssertEqual(changes, 2, "into the warning once and out of it once")
        XCTAssertEqual(level, .normal)
    }

    /// A train followed 36 km at ten times High Speed Rail's speed with
    /// the scene's buffers over their budget all the way: what it has
    /// passed out of the camera's sight is let go (the farthest first) and
    /// not asked for again, the chunks held stay within what the plan
    /// keeps less that, what is remembered as left behind stays the size
    /// of the half disc behind it, and the ground under it is never missing.
    func testLongFastFollowOverBudgetLetsGoBehindFirstAndStaysBounded() {
        var followed = window(radius: 6_000)
        let grid = followed.grid
        let frames = Int(36_000 / Self.fast * 60)
        var due: [(keys: [Key], at: Double)] = []
        var mostLeftBehind = 0, letGoBehind = 0, missingUnder = 0, leastFreed = Int.max
        for frame in 0...frames {
            let now = Double(frame) / 60
            for block in due where now >= block.at { _ = followed.finished(block.keys, generation: 0) }
            due.removeAll { now >= $0.at }
            let target = Map3DPoint(Self.fast * Float(now), 0, 0)
            let camera = following(target)
            let moving = frame >= 60
            // Over the budget, the streamer lets go four times a second.
            if frame % 15 == 0 {
                let drop = followed.shed(farFrom: target, radius: Map3DStreaming.sight(of: camera), seeing: camera, ahead: Self.east)
                let distances = drop.map { Map3DStreaming.distance(of: $0, to: target) }
                XCTAssertEqual(distances, distances.sorted(by: >), "the farthest goes first")
                letGoBehind += drop.filter { Map3DStreaming.isBehind($0, target: target, forward: Self.east) }.count
                if moving {
                    let building = Set(followed.building)
                    let held = followed.built.subtracting(building)
                    XCTAssertEqual(held.filter { isPassed($0, target: target, by: camera, in: grid) }, [],
                                   "nothing behind the train out of sight is held at \(now) s")
                    // What the plan keeps round a train this fast, and of it what is passed.
                    let kept = Set(grid.wantedWithin(slack: Map3DStreaming.slack, target: target, velocity: Self.east * Self.fast).map(\.key))
                    let passed = kept.filter { isPassed($0, target: target, by: camera, in: grid) }
                    XCTAssertLessThanOrEqual(followed.built.count, kept.count - passed.count + building.count, "at \(now) s")
                    if frame >= 600 { leastFreed = min(leastFreed, passed.count) }
                }
            }
            let step = followed.step(target: target, at: now, ahead: Self.east, sight: camera.distance, seeing: camera, room: false)
            XCTAssertTrue(step.build.allSatisfy { !followed.leftBehind.contains($0) })
            if moving {
                XCTAssertEqual(step.build.filter { isPassed($0, target: target, by: camera, in: grid) }, [],
                               "nothing behind the train out of sight is asked for at \(now) s")
            }
            if !step.build.isEmpty { due.append((step.build, now + 0.2)) }
            mostLeftBehind = max(mostLeftBehind, followed.leftBehind.count)
            // Never more than the half disc behind the train, however long the run.
            XCTAssertLessThan(followed.leftBehind.count, grid.area(round: target, radius: Map3DStreaming.around + Map3DStreaming.slack).count / 2)
            if !followed.built.contains(grid.key(of: target)) { missingUnder += 1 }
        }
        XCTAssertEqual(missingUnder, 0, "the ground under the train is never missing")
        XCTAssertGreaterThan(letGoBehind, 0)
        XCTAssertGreaterThan(mostLeftBehind, 0)
        // A good part of what the plan keeps is behind the train out of sight.
        XCTAssertGreaterThanOrEqual(leastFreed, 24, "of the chunks kept, those let go behind the train")
    }

    /// The system's memory warning lets go of what lies behind a fast
    /// train (decision 711); through the warning's ten seconds none of it
    /// is asked for again, where a rescue block and then full blocks built
    /// it straight back. A train that turns back has it ahead, and it is
    /// wanted as ever.
    func testWhatAWarningLetsGoBehindIsNotBuiltBackUntilTheTrainTurns() {
        var run = window(radius: 6_000)
        var target = Map3DPoint(0, 0, 0)
        for frame in 0...60 {
            let now = Double(frame) / 60
            target = Map3DPoint(Self.fast * Float(now), 0, 0)
            let step = run.step(target: target, at: now, ahead: Self.east)
            if !step.build.isEmpty { _ = run.finished(step.build, generation: 0) }
        }
        let behind = run.grid.key(of: Map3DPoint(target.x - 2_500, 0, 0))
        let ahead = run.grid.key(of: Map3DPoint(target.x + 2_500, 0, 0))
        XCTAssertTrue(run.built.contains(behind))
        XCTAssertTrue(run.built.contains(ahead))
        let dropped = run.shed(farFrom: target, radius: 100, seeing: nil, ahead: Self.east)
        XCTAssertTrue(dropped.contains(behind))
        XCTAssertFalse(dropped.contains(ahead))
        XCTAssertTrue(run.leftBehind.contains(behind))

        var asked: [Key] = []
        for frame in 61...180 {
            let now = Double(frame) / 60
            target = Map3DPoint(Self.fast * Float(now), 0, 0)
            let step = run.step(target: target, at: now, ahead: Self.east, memory: .warning)
            XCTAssertEqual(step.build.filter { Map3DStreaming.isBehind($0, target: target, forward: Self.east) }, [], "at \(now) s")
            asked += step.build
            if !step.build.isEmpty { _ = run.finished(step.build, generation: 0) }
        }
        XCTAssertFalse(asked.contains(behind))
        XCTAssertFalse(asked.isEmpty, "the way ahead is still built")

        // It stands, then heads back west: the chunk 2 km west is ahead.
        let west = SIMD2<Float>(-1, 0)
        let back = run.grid.key(of: Map3DPoint(target.x - 2_000, 0, 0))
        XCTAssertTrue(run.leftBehind.contains(back))
        XCTAssertFalse(run.built.contains(back))
        var seconds = 3.0
        for _ in 0..<400 where !run.built.contains(back) {
            seconds += 0.5
            let step = run.step(target: target, at: seconds, ahead: west, memory: .warning)
            if !step.build.isEmpty { _ = run.finished(step.build, generation: 0) }
        }
        XCTAssertTrue(run.built.contains(back))
        XCTAssertFalse(run.leftBehind.contains(back))
    }

    /// What was let go behind the train stays gone while the camera looks
    /// ahead, and is built again once the camera turns to it.
    func testLookingBackBringsBackWhatWasLetGoBehind() throws {
        var view = window(radius: 6_000)
        var target = Map3DPoint(0, 0, 0)
        for frame in 0...60 {
            let now = Double(frame) / 60
            target = Map3DPoint(Self.fast * Float(now), 0, 0)
            let step = view.step(target: target, at: now, ahead: Self.east, seeing: following(target))
            if !step.build.isEmpty { _ = view.finished(step.build, generation: 0) }
        }
        let grid = view.grid
        let forward = following(target)
        XCTAssertFalse(view.shed(farFrom: target, radius: Map3DStreaming.sight(of: forward), seeing: forward, ahead: Self.east).isEmpty)
        // The same place seen from a camera turned round and leant over.
        var lookingBack = Map3DCamera(target: target, distance: 250, heading: Float.pi * 3 / 2)
        lookingBack.pitch = Float.pi * 70 / 180
        let back = try XCTUnwrap(view.leftBehind.sorted().first {
            grid.isSeen($0, by: lookingBack, slack: Map3DStreaming.slack)
                && Map3DStreaming.distance(of: $0, to: target) <= Map3DStreaming.around
        })
        XCTAssertFalse(grid.isSeen(back, by: forward, slack: Map3DStreaming.slack))
        // The train stands at a station, the camera still looking ahead.
        var seconds = 1.0
        for _ in 0..<20 {
            seconds += 0.5
            let step = view.step(target: target, at: seconds, ahead: Self.east, sight: forward.distance, seeing: forward, room: false)
            XCTAssertFalse(step.build.contains(back))
            if !step.build.isEmpty { _ = view.finished(step.build, generation: 0) }
        }
        XCTAssertTrue(view.leftBehind.contains(back))
        XCTAssertFalse(view.built.contains(back))
        for _ in 0..<400 where !view.built.contains(back) {
            seconds += 0.5
            let step = view.step(target: target, at: seconds, ahead: Self.east, sight: lookingBack.distance, seeing: lookingBack, room: false)
            if !step.build.isEmpty { _ = view.finished(step.build, generation: 0) }
        }
        XCTAssertTrue(view.built.contains(back))
        XCTAssertFalse(view.leftBehind.contains(back))
    }

    /// A train that stands (it only heads somewhere) keeps the ground
    /// round it as before: over the budget, only what is further than the
    /// window keeps and off the screen goes.
    func testOverBudgetBehindAStandingTrainIsAsBefore() {
        var standing = window(radius: 6_000)
        let camera = following(.zero)
        _ = standing.step(target: .zero, at: 0, ahead: Self.east, seeing: camera)
        _ = standing.step(target: .zero, at: 1, ahead: Self.east, seeing: camera)
        let round = standing.grid.area(round: .zero, radius: Map3DStreaming.around)
        XCTAssertTrue(round.allSatisfy { standing.built.contains($0) })
        let dropped = standing.shed(farFrom: .zero, radius: Map3DStreaming.sight(of: camera), seeing: camera, ahead: Self.east)
        XCTAssertFalse(dropped.isEmpty)
        XCTAssertTrue(dropped.allSatisfy { Map3DStreaming.distance(of: $0, to: .zero) > Map3DStreaming.around })
        XCTAssertTrue(round.allSatisfy { standing.built.contains($0) })
        XCTAssertTrue(standing.leftBehind.isEmpty)
    }

    /// A block's chunks are made ready one at a time, each let go of
    /// before the next is made, in the order built.
    func testHandOverLetsGoOfEachBeforeTheNext() {
        final class Count {
            var released = 0
        }
        final class Built {
            let number: Int
            private let count: Count
            init(_ number: Int, _ count: Count) {
                self.number = number
                self.count = count
            }
            deinit { count.released += 1 }
        }
        let count = Count()
        var built = (0..<8).map { Built($0, count) }
        var order: [Int] = []
        let ready: [Int] = Map3DStreaming.handOver(&built) { chunk in
            XCTAssertEqual(count.released, chunk.number, "every one before it is let go")
            order.append(chunk.number)
            return chunk.number == 3 ? nil : chunk.number * 10
        }
        XCTAssertEqual(order, Array(0..<8))
        XCTAssertEqual(ready, [0, 10, 20, 40, 50, 60, 70])
        XCTAssertTrue(built.isEmpty)
        XCTAssertEqual(count.released, 8)
        var none: [Built] = []
        XCTAssertTrue(Map3DStreaming.handOver(&none) { $0.number }.isEmpty)
    }

    /// A chunk's meshes are kept with no more room than they hold, and
    /// putting two together once holds what adding one to the other does.
    func testChunkMeshesAreKeptWithNoSpareRoom() throws {
        var roomy: [UInt32] = []
        roomy.reserveCapacity(100_000)
        roomy.append(contentsOf: 0..<10_000)
        let exact = Map3DMesh.trimmed(roomy)
        XCTAssertEqual(exact, roomy)
        XCTAssertLessThan(exact.capacity, roomy.capacity / 2)
        // Too little to be worth a copy: as it is.
        var small: [UInt32] = []
        small.reserveCapacity(1_000)
        small.append(contentsOf: 0..<600)
        XCTAssertEqual(Map3DMesh.trimmed(small).capacity, small.capacity)

        var boxes = 0
        func add(to mesh: inout Map3DMesh) {
            mesh.addBox(base: Map3DPoint(15 + Float(boxes % 30) * 8, 0, 15 + Float(boxes / 30 % 30) * 8), length: 6, width: 6, height: 5,
                        top: 0xFF88_8888, side: 0xFF77_7777)
            boxes += 1
        }
        var ground = Map3DMesh(), near = Map3DMesh()
        for _ in 0..<50 { add(to: &ground) }
        for _ in 0..<40 { add(to: &near) }
        var added = ground, once = ground
        added.append(near)
        once.appendOnce(near)
        XCTAssertEqual(once.vertices, added.vertices)
        XCTAssertEqual(once.indices, added.indices)
        XCTAssertLessThanOrEqual(once.vertices.capacity, added.vertices.capacity)

        // Built by adding to them, as the builder's are, until the array
        // has just grown: a quarter and more of it spare. In the builder
        // itself, so the arrays are its own and nothing else's copy.
        func grow(_ mesh: inout Map3DMesh) {
            while mesh.vertices.count < 20_000 || mesh.vertices.capacity - mesh.vertices.count <= mesh.vertices.count / 4 { add(to: &mesh) }
        }
        let world = GameWorld.newGame()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: 0, minY: 0, maxX: 1_024 * metre, maxY: 1_024 * metre)
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: region, world: world)
        let key = Map3DScene.ChunkKey(column: 0, row: 0)
        grow(&builder.meshes[key, default: Map3DMesh()])
        grow(&builder.farMeshes[key, default: Map3DMesh()])
        builder.nearMeshes[key] = near
        let groundCount = builder.meshes[key]?.vertices.count ?? 0, groundIndices = builder.meshes[key]?.indices.count ?? 0
        let farCount = builder.farMeshes[key]?.vertices.count ?? 0, farCapacity = builder.farMeshes[key]?.vertices.capacity ?? 0
        XCTAssertGreaterThan(farCapacity - farCount, farCount / 4)

        let chunk = try XCTUnwrap(builder.takeChunks(keeping: [key]).first)
        XCTAssertEqual(chunk.mesh.vertices.count, groundCount + near.vertices.count)
        XCTAssertEqual(chunk.mesh.indices.count, groundIndices + near.indices.count)
        XCTAssertEqual(chunk.far.vertices.count, farCount)
        for (name, vertices) in [("mesh", chunk.mesh.vertices), ("far", chunk.far.vertices)] {
            let spare = vertices.capacity - vertices.count
            XCTAssertTrue(spare <= vertices.count / 8 || spare * MemoryLayout<Map3DVertex>.stride <= 64 << 10,
                          "\(name): \(spare) spare of \(vertices.count)")
        }
        XCTAssertLessThan(chunk.far.vertices.capacity, farCapacity)
    }
}
