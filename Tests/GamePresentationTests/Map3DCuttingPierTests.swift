@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1439: the 20 m terrain stays in place outside each cutting.
@MainActor
final class Map3DCuttingPierTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    private func flatWorld() throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let heights = [Int16](repeating: 20, count: GroundBlock.side * GroundBlock.side)
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        return world
    }

    private func road(_ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point, kind: Map3DBaseMap.RoadKind = .secondary,
                      level: Int = 0) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: [a, b],
                          bounds: .init(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024), bridgeLevel: level)
    }

    private func cut(x: ClosedRange<Double>, z: ClosedRange<Double>) -> Map3DTrenches {
        let ring = [
            Map3DBaseMap.Point(x: x.lowerBound, z: z.lowerBound), Map3DBaseMap.Point(x: x.upperBound, z: z.lowerBound),
            Map3DBaseMap.Point(x: x.upperBound, z: z.upperBound), Map3DBaseMap.Point(x: x.lowerBound, z: z.upperBound),
        ]
        return Map3DTrenches(cutouts: [(ring, 12, Map3DPoint(1, 0, 0))])
    }

    func testRoadBridgeSkipsTheCutAndRampWallsReachItsFloor() throws {
        let world = try flatWorld()
        let map = Map3DBaseMap(roads: [
            road(.init(x: 100, z: 300), .init(x: 400, z: 300), level: 1),
            road(.init(x: 100, z: 306), .init(x: 400, z: 306), level: 1),
            road(.init(x: 250, z: 200), .init(x: 250, z: 400), kind: .minor),
        ])
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.state.roadBridges = builder.bridgeDecks(of: map, frame: nil)
        var uncut = builder
        uncut.addRoadBridges(map.roads)
        // Half a spacing from x = 100, then every 38 m. The two decks
        // share a column at x = 233, z = 303 until the cut reaches it.
        XCTAssertTrue(uncut.state.elevated.roadBridgePiers.contains { abs($0.x - 233) < 0.01 && abs($0.z - 303) < 0.01 })
        builder.state.roadBed.cuts = cut(x: 227...239, z: 260...340)
        XCTAssertNil(builder.roadPierGround(x: 233, z: 300, column: 2))
        builder.addRoadBridges(map.roads)
        let piers = builder.state.elevated.roadBridgePiers
        XCTAssertFalse(piers.isEmpty)
        XCTAssertFalse(piers.contains { abs($0.x - 233) <= 6 })
        XCTAssertTrue(piers.allSatisfy { abs($0.z - 303) < 0.01 && $0.y == 20 })
        XCTAssertTrue(builder.state.elevated.piers.isEmpty)

        let line = [Map3DPoint(233, 24, 300), Map3DPoint(250, 23, 300)]
        builder.addRampWalls([[line], [line]], at: line[0], width: 8, look: .roadBridge)
        let feet = builder.state.elevated.rampWallFeet.suffix(4)
        XCTAssertEqual(feet.filter { $0.x == 233 && abs($0.y - 11.7) < 0.01 }.count, 2)
        XCTAssertEqual(feet.filter { $0.x == 250 && abs($0.y - 19.7) < 0.01 }.count, 2)
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&builder), 0)
    }

    func testSharedRailPierReachesBothTheCutAndTheCap() throws {
        let world = try flatWorld()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.state.roadBed.cuts = cut(x: 190...240, z: 299...301)
        for z: Float in [298, 302] {
            builder.addTrackPiece([Map3DPoint(200, 32, z), Map3DPoint(232, 32, z)], kind: .viaduct)
        }
        XCTAssertEqual(builder.state.elevated.viaducts.piers.map(\.foot), [20, 20])
        builder.addViaducts()
        XCTAssertEqual(builder.state.elevated.piers, [Map3DPoint(216, 12, 300)])
        // At the wall's own corners (6.2 m across), distinct from the
        // wider cap's corners, check the column still meets its cap.
        let corners = builder.meshes.values.flatMap(\.vertices).filter {
            abs(abs($0.x - 216) - 0.8) < 0.01 && abs(abs($0.z - 300) - 3.1) < 0.01
        }
        let look = Map3DViaduct.railwayLook
        XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), 12, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 32 - Builder.bedDrop - look.girderDepth - look.capDepth, accuracy: 0.01)
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&builder), 0)
    }

    /// The girder is below the original terrain. The decision to stand
    /// a pier at all must already use the cut floor.
    func testLowViaductCanSlideAndStandAtStationEndsInACut() throws {
        let world = try flatWorld()
        let line = [Map3DPoint(200, 22, 300), Map3DPoint(232, 22, 300)]
        var crossing = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let street = road(.init(x: 216, z: 200), .init(x: 216, z: 400))
        _ = crossing.addBaseMap(Map3DBaseMap(roads: [street]))
        crossing.state.roadBed.cuts = cut(x: 190...240, z: 290...310)
        crossing.addTrackPiece(line, kind: .viaduct)
        XCTAssertEqual(crossing.state.elevated.viaducts.piers.map(\.foot), [12])
        crossing.addViaducts()
        XCTAssertEqual(crossing.state.elevated.piers, [Map3DPoint(221, 12, 300)])

        var station = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        station.state.roadBed.cuts = cut(x: 205...227, z: 290...310)
        station.state.stations.elevatedPierExclusions.append(.init(
            origin: Map3DPoint(216, 12, 300), forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1),
            halfLength: 7, halfWidth: 5, endPierAlong: 10
        ))
        station.addTrackPiece(line, kind: .viaduct)
        station.addViaducts()
        XCTAssertEqual(station.state.elevated.piers, [Map3DPoint(206, 12, 300), Map3DPoint(226, 12, 300)])
    }

    /// Decision 1447 (REVIEW-L54 P2-3): a pair's pier moved along its line
    /// off a street reaches the cutting's floor under one of its tracks,
    /// as one not moved does, not halfway between the two tracks' ground.
    func testASlidSharedPierReachesTheCutUnderOneTrack() throws {
        let world = try flatWorld()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        _ = builder.addBaseMap(Map3DBaseMap(roads: [road(.init(x: 216, z: 200), .init(x: 216, z: 400))]))
        // Only the track at z = 302 runs over the cut; the pier's middle
        // (z = 300) and the other track (z = 298) are on the 20 m ground.
        builder.state.roadBed.cuts = cut(x: 190...240, z: 301...303)
        for z: Float in [298, 302] {
            builder.addTrackPiece([Map3DPoint(200, 32, z), Map3DPoint(232, 32, z)], kind: .viaduct)
        }
        XCTAssertEqual(builder.state.elevated.viaducts.piers.map(\.top.x), [216, 216])
        XCTAssertEqual(builder.openGround(x: 216, z: 300), 20)
        builder.addViaducts()
        let pier = try XCTUnwrap(builder.state.elevated.piers.first)
        XCTAssertEqual(builder.state.elevated.piers.count, 1)
        XCTAssertGreaterThanOrEqual(abs(pier.x - 216), 4, "moved off the street")
        XCTAssertEqual(pier.z, 300, accuracy: 0.01)
        XCTAssertEqual(pier.y, 12, accuracy: 0.01, "the cut's floor, not (20 + 12) / 2")
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&builder), 0)
    }

    func testEmbankmentAbutmentsExtendIntoTheCut() throws {
        let world = try flatWorld()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.state.roadBed.cuts = cut(x: 190...240, z: 290...310)
        builder.state.roadBridges.openings = [(.init(x: 216, z: 300), 4)]
        builder.addTrackPiece([Map3DPoint(200, 24, 300), Map3DPoint(232, 24, 300)], kind: .embankment)
        let vertices = builder.meshes.values.flatMap(\.vertices)
        for x: Float in [212, 220] {
            let low = vertices.filter { abs($0.x - x) < 0.01 }.map(\.y).min()
            XCTAssertEqual(try XCTUnwrap(low), 12 - 0.05, accuracy: 0.01)
        }
    }

    func testASidewaysPierAndEachPortalLegUseTheirOwnGround() throws {
        let world = try flatWorld()
        for kind in [Map3DBaseMap.RoadKind.service, .secondary] {
            var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            let lane = road(.init(x: 100, z: 300), .init(x: 400, z: 300), kind: kind)
            _ = builder.addBaseMap(Map3DBaseMap(roads: [lane]))
            // Only the positive-z side is cut. The samples on the
            // centre line can't tell the two feet apart.
            builder.state.roadBed.cuts = cut(x: 190...240, z: 302...310)
            builder.addTrackPiece([Map3DPoint(200, 32, 300), Map3DPoint(232, 32, 300)], kind: .viaduct)
            builder.addViaducts()
            if kind == .service {
                XCTAssertTrue(builder.state.elevated.portals.isEmpty)
                XCTAssertEqual(builder.state.elevated.piers, [Map3DPoint(216, 12, 303)])
            } else {
                let portal = try XCTUnwrap(builder.state.elevated.portals.first)
                XCTAssertEqual(portal.left.y, 20)
                XCTAssertEqual(portal.right.y, 12)
                XCTAssertEqual(builder.state.elevated.piers, [portal.left, portal.right])
            }
            XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&builder), 0)
        }
    }

    func testExplicitQuadTrackSamplesAndBothLegsReachTheMotorwayCut() throws {
        var world = try flatWorld()
        let order = QuadTrackOrder.directional(.outer)
        var slots: [Map3DQuadTrackGroup.TrackSlot] = []
        for (slot, offset) in zip(order.slots, Map3DTrackLayout.quad(.through).centres) {
            let y = Int64((300 + offset) * Double(WorldCoordinate.unitsPerMetre))
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * 64, y: y, z: 32 * 64))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 420 * 64, y: y, z: 32 * 64))
            let edge = try world.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape)
            slots.append(.init(track: slot, edges: [edge]))
        }
        let group = Map3DQuadTrackGroup(id: "cutting", order: order, tracks: slots)
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.state.roadGrade.cuts = cut(x: 90...430, z: 280...320)
        XCTAssertNil(builder.roadPierGround(x: 200, z: 300, column: 2))
        Map3DQuadTrackGroups.$injected.withValue([group]) {
            _ = builder.addTrack(world.railwaySnapshot())
            XCTAssertFalse(builder.state.quadTrack.pending.isEmpty)
            for span in builder.state.quadTrack.pending {
                XCTAssertTrue(span.grounds.allSatisfy { $0 == 12 })
            }
            builder.addViaducts()
        }
        let run = try XCTUnwrap(builder.state.quadTrack.builtRuns.first)
        XCTAssertGreaterThan(run.pierRowCount, 0)
        XCTAssertEqual(builder.state.elevated.piers.count, run.pierRowCount * 2)
        XCTAssertTrue(builder.state.elevated.piers.allSatisfy { $0.y == 12 })
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&builder), 0)
    }

    func testAChunkUsesTheWholeNetworksRailCutJustOutsideItsEdge() throws {
        var world = try flatWorld()
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 64 * 64, y: 511 * 64, z: 10 * 64))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 960 * 64, y: 511 * 64, z: 10 * 64))
        try world.buildTrackEdge(from: a, to: b, structure: .automatic)
        let region = WorldRegion(bounds: world.bounds)
        var whole = Builder(originX: 0, originY: 0, region: region, world: world)
        whole.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &whole)
        let grid = Map3DStreaming(originX: 0, originY: 0, map: region)
        let block = grid.region(of: Map3DStreaming.Key(column: 0, row: 1))
        var part = Builder(originX: 0, originY: 0, region: block, world: world)
        part.shared = whole.trackCover.shared
        part.trackCover = whole.trackCover
        // The rail at z = 511 lies outside the chunk. Its trench still
        // reaches the first pier inside, asked for at z = 513 and moved 1 m
        // along its line, off that rail's trains (decision 2407).
        let end = Map3DPoint(300, 32, 547)
        whole.addTrackPiece([Map3DPoint(300, 32, 465), end], kind: .viaduct, from: 0)
        part.addTrackPiece([Map3DPoint(300, 32, 512), end], kind: .viaduct, from: 47)
        whole.addViaducts()
        part.addViaducts()
        let floor = whole.openGround(x: 300, z: 513)
        XCTAssertLessThan(floor, 12)
        XCTAssertEqual(part.openGround(x: 300, z: 513), floor)
        XCTAssertEqual(part.state.elevated.piers, whole.state.elevated.piers.filter { $0.z >= 512 })
        let foot = try XCTUnwrap(part.state.elevated.piers.first)
        XCTAssertEqual(foot.z, 514, accuracy: 0.01)
        XCTAssertEqual(foot.y, floor, accuracy: 0.01)
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&part), 0)
    }

    func testD13CountsAllThreeKindsOnlyInsideTheSquareAndAboveTolerance() throws {
        let world = try flatWorld()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.state.roadBed.cuts = cut(x: 100...400, z: 200...400)
        builder.state.elevated.piers = [Map3DPoint(200, 20, 300), Map3DPoint(200, 12.10, 300)]
        builder.state.elevated.roadBridgePiers = [Map3DPoint(550, 20.11, 300), Map3DPoint(-551, 40, 300)]
        builder.state.elevated.rampWallFeet = [Map3DPoint(300, 19.7, 300), Map3DPoint(300, 40, 551)]
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&builder), 3)
    }
}
