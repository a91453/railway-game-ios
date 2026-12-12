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
}
