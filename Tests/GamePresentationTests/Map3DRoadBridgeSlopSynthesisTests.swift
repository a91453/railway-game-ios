import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1790 (ROAD-BRIDGES-SLOP-SYNTHESIS): fuses slop-taipei's
/// `build-elevated.mjs` (MIT, Copyright (c) 2026 Mr.doob) elevated bridge
/// strategies into the shared all-map `Map3DRoadBridge*` engine:
/// 1. L4 (27 m) and L5 (33 m) multi-level stack elevations (clamped at L5,
///    preserving L1–L3 9/15/21 m and separating stacked decks cleanly);
/// 2. Opposing twin-carriageway central pier merging (`<= 22 m`, opposing
///    within 25°, same road class, height difference `<= 2.0 m`, projection
///    + corridor deduplication, preserving Decision 1417's `<= 7 m` pairs
///    and single-carriageway piers);
/// 3. Junction / crossing-road / track / cutting `±10 / ±20 m` pier slide
///    avoidance along the deck centreline with parallel surface-street
///    median exemption and `minUnderside = 2.5 m` clearance.
@MainActor
final class Map3DRoadBridgeSlopSynthesisTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    private func flatWorld(trackY: Int64? = nil, trackHeight: Int64 = 20) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        if let trackY {
            let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: trackY * 64, z: trackHeight * 64)) }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        return world
    }

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind = .trunk, level: Int = 0,
                      isRamp: Bool = false, oneway: Bool = false) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: isRamp, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) },
                          bounds: Self.bounds, bridgeLevel: level, oneway: oneway)
    }

    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road]) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        _ = builder.addTrack(snapshot)
        return builder
    }

    private func meshes(_ builder: Map3DScene.Builder) -> [Map3DMesh] {
        Array(builder.meshes.values) + Array(builder.nearMeshes.values)
    }

    // MARK: 1. L4 / L5 multi-level stack elevations

    /// `rise(ofLevel:)` preserves L1–L3 (9, 15, 21 m), steps cleanly to L4
    /// (27 m) and L5 (33 m), and clamps levels above `maxLevel` (5) to 33 m.
    func testRiseOfLevelSupportsL4AndL5AndPreservesL1ToL3() {
        XCTAssertEqual(Map3DRoadBridges.maxLevel, 5)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 0), 9)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 1), 9)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 2), 15)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 3), 21)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 4), 27)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 5), 33)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 6), 33, "clamped at maxLevel (L5)")
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 9), 33, "clamped at maxLevel (L5)")
    }

    /// A 5-level crossing interchange stack (ground + L1..L5) separates every
    /// level cleanly by 6 m (9, 15, 21, 27, 33 m) with zero interpenetration,
    /// and a coincident parallel L4/L5 double-decker stack keeps L4 at 27 m
    /// and L5 at 33 m instead of collapsing onto one height.
    func testL4AndL5MultiLevelStacksSeparateWithoutCollision() throws {
        let world = try flatWorld()
        // Five levels crossing over (500, 500) at distinct headings, plus a
        // ground street underneath.
        let crossingRoads = [
            road([(300, 500), (700, 500)], kind: .minor, level: 0),
            road([(500, 300), (500, 700)], kind: .secondary, level: 1),
            road([(330, 380), (670, 620)], kind: .primary, level: 2),
            road([(330, 620), (670, 380)], kind: .trunk, level: 3),
            road([(380, 330), (620, 670)], kind: .motorway, level: 4),
            road([(620, 330), (380, 670)], kind: .motorway, level: 5),
        ]
        var builder = built(world, roads: crossingRoads)
        let centre = Map3DBaseMap.Point(x: 500, z: 500)
        let l1 = builder.roadRise(at: centre, along: (0, 1), onDeck: true, level: 1).rise
        let l2 = builder.roadRise(at: centre, along: (340 / hypot(340, 240), 240 / hypot(340, 240)), onDeck: true, level: 2).rise
        let l3 = builder.roadRise(at: centre, along: (340 / hypot(340, -240), -240 / hypot(340, -240)), onDeck: true, level: 3).rise
        let l4 = builder.roadRise(at: centre, along: (240 / hypot(240, 340), 340 / hypot(240, 340)), onDeck: true, level: 4).rise
        let l5 = builder.roadRise(at: centre, along: (-240 / hypot(-240, 340), 340 / hypot(-240, 340)), onDeck: true, level: 5).rise
        XCTAssertEqual(l1, 9, accuracy: 0.05)
        XCTAssertEqual(l2, 15, accuracy: 0.05)
        XCTAssertEqual(l3, 21, accuracy: 0.05)
        XCTAssertEqual(l4, 27, accuracy: 0.05)
        XCTAssertEqual(l5, 33, accuracy: 0.05)
        for (low, high) in zip([l1, l2, l3, l4], [l2, l3, l4, l5]) {
            XCTAssertGreaterThan(high - low - Map3DElevatedLook.roadBridge.girderDepth, 4.0, "clear between stacked levels")
        }

        // Shallow-angle braided stack (10° angle, within the 25.8° parallel
        // tolerance of `roadRise`): L4 and L5 cross at exact (500, 500) where
        // both centrelines have distance 0, and must remain 6 m apart (27 m
        // vs 33 m) instead of collapsing onto one level.
        let braided = built(world, roads: [
            road([(500, 300), (500, 700)], kind: .minor, level: 0),
            road([(100, 465), (900, 535)], kind: .motorway, level: 4),
            road([(100, 535), (900, 465)], kind: .motorway, level: 5),
        ])
        let lift = Map3DScene.Builder.lift(of: .motorway)
        let braidedHeights = Map3DTrenchTests.heights(over: 500, 500, in: meshes(braided), colours: [Map3DPalette.road(.motorway)]).sorted()
        XCTAssertTrue(braidedHeights.contains { abs($0 - (20 + lift + 27)) < 0.05 }, "L4 deck at 27 m: \(braidedHeights)")
        XCTAssertTrue(braidedHeights.contains { abs($0 - (20 + lift + 33)) < 0.05 }, "L5 deck at 33 m: \(braidedHeights)")

        // Parallel overlapping double-decker stack (3 m centreline offset, well
        // inside motorway 6.5 m half-width): L4 at z = 500 and L5 at z = 503
        // keep 27 m and 33 m across their shared overlap at (500, 501.5).
        let parallelStacked = built(world, roads: [
            road([(500, 300), (500, 700)], kind: .minor, level: 0),
            road([(100, 500), (900, 500)], kind: .motorway, level: 4),
            road([(100, 503), (900, 503)], kind: .motorway, level: 5),
        ])
        let overlapHeights = Map3DTrenchTests.heights(over: 500, 501.5, in: meshes(parallelStacked), colours: [Map3DPalette.road(.motorway)]).sorted()
        XCTAssertTrue(overlapHeights.contains { abs($0 - (20 + lift + 27)) < 0.05 }, "L4 deck at 27 m: \(overlapHeights)")
        XCTAssertTrue(overlapHeights.contains { abs($0 - (20 + lift + 33)) < 0.05 }, "L5 deck at 33 m: \(overlapHeights)")
    }

    // MARK: 2. Opposing twin-carriageway central pier merge

    private func req(_ x: Float, _ z: Float, heading: Float = 0, deckTop: Float = 29, width: Float = 13,
                     kind: Map3DBaseMap.RoadKind = .motorway, isRamp: Bool = false) -> Map3DRoadBridgePiers.Request {
        Map3DRoadBridgePiers.Request(foot: Map3DPoint(x, 20, z), deckTop: deckTop,
                                     forward: Map3DPoint(cosf(heading) * 4, 0, sinf(heading) * 4),
                                     width: width, anchor: Map3DPoint(x, 0, z), kind: kind, isRamp: isRamp)
    }

    /// Opposing parallel carriageways of the same road class within 22 m,
    /// `<= 25°` opposing, and `<= 2.0 m` height difference merge into a single
    /// central pier; wider spacing, sharper angle, larger height gap,
    /// different road classes, or non-opposing decks > 7 m keep their own.
    func testOpposingTwinPierMergeRulesAndBoundaries() throws {
        func run(_ list: [Map3DRoadBridgePiers.Request], ground: Float? = 20) -> [Map3DRoadBridgePiers.Standing] {
            var piers = Map3DRoadBridgePiers()
            for r in list { piers.ask(r) }
            return piers.standing(look: .roadBridge, ground: { _, _ in ground })
        }

        // Opposing at 10 m, 14 m, and 22 m merge into 1 centred pier.
        for spacing: Float in [10, 14, 22] {
            let stood = run([req(100, 600, heading: 0), req(100, 600 + spacing, heading: .pi)])
            XCTAssertEqual(stood.count, 1, "opposing twin at \(spacing) m")
            let pier = try XCTUnwrap(stood.first)
            XCTAssertTrue(pier.isTwinMerged)
            XCTAssertEqual(pier.foot.x, 100, accuracy: 0.01)
            XCTAssertEqual(pier.foot.z, 600 + spacing / 2, accuracy: 0.01, "centred in median")
            XCTAssertLessThanOrEqual(pier.column, Map3DRoadBridgePiers.maxTwinColumn + 0.001, "slender median column")
            XCTAssertGreaterThan(pier.cap, spacing, "T-cap spans under both decks")
        }
        // Opposing at 14 m with 20° deviation (<= 25°) and 1.8 m height diff (<= 2.0 m) still merges.
        let tilted = run([req(100, 600, heading: 0, deckTop: 29), req(100, 614, heading: .pi + 20 * .pi / 180, deckTop: 30.8)])
        XCTAssertEqual(tilted.count, 1)
        XCTAssertEqual(tilted[0].lowTop, 29, accuracy: 0.01)
        XCTAssertEqual(tilted[0].deckTop, 30.8, accuracy: 0.01)

        // Rejection boundaries.
        XCTAssertEqual(run([req(100, 600, heading: 0), req(100, 622.5, heading: .pi)]).count, 2, "> 22 m apart")
        XCTAssertEqual(run([req(100, 600, heading: 0), req(100, 614, heading: .pi + 30 * .pi / 180)]).count, 2, "30° > 25°")
        XCTAssertEqual(run([req(100, 600, heading: 0, deckTop: 29), req(100, 614, heading: .pi, deckTop: 31.2)]).count, 2, "2.2 m > 2.0 m")
        XCTAssertEqual(run([req(100, 600, heading: 0, kind: .motorway), req(100, 614, heading: .pi, kind: .secondary)]).count, 2, "different road class")
        XCTAssertEqual(run([req(100, 600, heading: 0, isRamp: false), req(100, 614, heading: .pi, isRamp: true)]).count, 2, "ramp vs main")
        XCTAssertEqual(run([req(100, 600, heading: 0), req(100, 614, heading: 0)]).count, 2, "same direction > 7 m stays separate")
        XCTAssertEqual(run([req(100, 600, heading: 0)]).count, 1, "single deck untouched")
    }

    /// Full scene integration: opposing dual-carriageway elevated trunk road
    /// (14 m apart, 400 m long, opposing travel directions with offset sampling
    /// phases) halves its pier count compared to two unmerged decks, centres
    /// every pier in the median (`z = 607`), leaves a single carriageway
    /// untouched, and falls back to side piers when a railway track runs down
    /// the central median.
    func testOpposingDualCarriagewayViaductHalvesPiersAndRespectsMedianTrack() throws {
        let world = try flatWorld()
        let cross = road([(250, 480), (250, 740)], kind: .minor, level: 0)
        // Control: single carriageway.
        let solo = built(world, roads: [
            road([(100, 600), (500, 600)], kind: .trunk, level: 1, oneway: true),
            cross,
        ])
        let soloPiers = solo.state.elevated.roadBridgePiers
        XCTAssertGreaterThanOrEqual(soloPiers.count, 9)
        XCTAssertTrue(soloPiers.allSatisfy { abs($0.z - 600) < 0.05 }, "single deck piers under its own centreline")

        // Opposing dual carriageways, 14 m apart, reversed vertex order (offset pier phases).
        var dual = built(world, roads: [
            road([(100, 600), (500, 600)], kind: .trunk, level: 1, oneway: true),
            road([(500, 614), (100, 614)], kind: .trunk, level: 1, oneway: true),
            cross,
        ])
        let dualPiers = dual.state.elevated.roadBridgePiers
        XCTAssertEqual(dualPiers.count, soloPiers.count, "pier count halved vs two staggered rows (\(dualPiers.count) vs \(soloPiers.count))")
        for pier in dualPiers {
            XCTAssertEqual(pier.z, 607, accuracy: 0.05, "central pier in median: \(pier)")
            XCTAssertEqual(pier.y, 20, accuracy: 0.01)
        }
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&dual), 0)

        // When a railway track runs right along the median (z = 607), the
        // central merge is refused and each carriageway places clear side piers.
        let medianTrackWorld = try flatWorld(trackY: 607, trackHeight: 20)
        let split = built(medianTrackWorld, roads: [
            road([(100, 600), (500, 600)], kind: .trunk, level: 1, oneway: true),
            road([(500, 614), (100, 614)], kind: .trunk, level: 1, oneway: true),
            cross,
        ])
        let splitPiers = split.state.elevated.roadBridgePiers
        XCTAssertGreaterThan(splitPiers.count, soloPiers.count, "both carriageways fall back to side piers")
        XCTAssertTrue(splitPiers.allSatisfy { abs($0.z - 607) >= 4.0 }, "zero piers in median track clearance zone")
    }

    // MARK: 3. Junction / crossing-road / obstacle ±10 / ±20 m pier slide avoidance

    /// A nominal pier landing inside a crossing ground street slides ±10 m
    /// clear of the carriageway (0 piers in the crossing road, 0 lost spans);
    /// a wider crossing blocking ±10 m slides ±20 m clear; a parallel street
    /// directly under the viaduct keeps median piers exempt while a 4-way
    /// crossing street under the same viaduct still forces a clean slide.
    func testPierSlidesClearOfCrossingStreetsWhileKeepingParallelMedianPiers() throws {
        let world = try flatWorld()
        // Bridge x = 100...400 along z = 500 -> nominal piers at x = 119, 157, 195, 233, 271, 309, 347, 385.
        let deck = road([(100, 500), (400, 500)], kind: .trunk, level: 1)

        // Case A: crossing primary street (width 9 m, half 4.5 m) centred right on nominal pier x = 233.
        let crossA = road([(233, 350), (233, 650)], kind: .primary, level: 0)
        var sceneA = built(world, roads: [deck, crossA])
        let piersA = sceneA.state.elevated.roadBridgePiers
        XCTAssertEqual(piersA.count, 8, "slid clear without dropping a pier")
        let minClearA = Double(Map3DBaseMap.RoadKind.primary.width(ramp: false)) / 2 + Double(Map3DElevatedLook.roadBridge.column) / 2
            + Map3DRoadBridgePiers.roadClearance
        for pier in piersA {
            XCTAssertGreaterThanOrEqual(abs(Double(pier.x) - 233), minClearA - 0.01, "pier clear of crossing street: \(pier)")
        }
        XCTAssertTrue(piersA.contains { abs($0.x - 243) < 0.1 }, "nominal x=233 slid +10 m to x=243")
        XCTAssertEqual(Map3DPlacementAuditTests.floatingFeet(&sceneA), 0)

        // Case B: wide crossing junction blocking 0, +10, and -10 around x = 233 -> slides +20 m to x = 253.
        let wideCross = [
            road([(223, 350), (223, 650)], kind: .primary, level: 0),
            road([(233, 350), (233, 650)], kind: .primary, level: 0),
            road([(243, 350), (243, 650)], kind: .primary, level: 0),
        ]
        let sceneB = built(world, roads: [deck] + wideCross)
        let piersB = sceneB.state.elevated.roadBridgePiers
        XCTAssertEqual(piersB.count, 8, "slides +20 m clear of wide junction")
        for xCross in [223.0, 233.0, 243.0] {
            for pier in piersB {
                XCTAssertGreaterThanOrEqual(abs(Double(pier.x) - xCross), minClearA - 0.01, "pier clear of wide junction arm \(xCross)")
            }
        }
        XCTAssertTrue(piersB.contains { abs($0.x - 253) < 0.1 }, "nominal x=233 slid +20 m to x=253")

        // Case C: parallel surface avenue directly under the viaduct PLUS a 4-way
        // crossing street at x = 233. Piers outside the intersection stand on the
        // parallel avenue's median; the pier at x = 233 still slides +10 m clear!
        let parallelUnder = road([(50, 500), (450, 500)], kind: .primary, level: 0)
        let sceneC = built(world, roads: [deck, parallelUnder, crossA])
        let piersC = sceneC.state.elevated.roadBridgePiers
        XCTAssertEqual(piersC.count, 8, "parallel median piers kept, intersection pier slid")
        XCTAssertTrue(piersC.contains { abs($0.x - 157) < 0.1 }, "median pier along parallel avenue kept at nominal x=157")
        XCTAssertTrue(piersC.contains { abs($0.x - 195) < 0.1 }, "median pier along parallel avenue kept at nominal x=195")
        XCTAssertTrue(piersC.contains { abs($0.x - 243) < 0.1 }, "intersection pier slid +10 m to x=243 on parallel median")
        for pier in piersC {
            XCTAssertGreaterThanOrEqual(abs(Double(pier.x) - 233), minClearA - 0.01, "no pier inside crossing street at 4-way junction")
        }
    }

    /// A pier blocked by a railway track right beneath its nominal station
    /// slides ±10 m clear of the track clearance zone instead of dropping.
    func testPierOverTrackSlidesClearInsteadOfDropping() throws {
        // Track runs along z = 512; bridge runs north-south from z = 360 to 660
        // so nominal piers fall at z = 379, 417, 455, 493, 531... shift start to
        // z = 379 so nominal pier falls right on z = 512 (379 + 19 + 3*38 = 512)!
        let world = try flatWorld(trackY: 512, trackHeight: 20)
        let bridge = road([(500, 379), (500, 679)], kind: .secondary, level: 1)
        let builder = built(world, roads: [bridge])
        let piers = builder.state.elevated.roadBridgePiers
        XCTAssertEqual(piers.count, 8, "pier over track slides clear instead of vanishing")
        for pier in piers {
            XCTAssertGreaterThanOrEqual(abs(pier.z - 512), 4.0, "outside railway track clearance zone: \(pier)")
        }
        XCTAssertTrue(piers.contains { abs($0.z - 522) < 0.1 }, "nominal z=512 slid +10 m to z=522")
    }

    /// A slide alternate whose girder underside clearance is below `minUnderside`
    /// (2.5 m) is rejected so piers never stand in shallow ramp landings.
    func testSlideRefusesShallowUndersideBelowMinClearance() {
        var piers = Map3DRoadBridgePiers()
        let look = Map3DElevatedLook.roadBridge
        // Ground at y = 20; girderDepth = 1.6 + 0.04 = 1.64 m -> deckTop 24.0 gives
        // underside 2.36 m (< 2.5 m, rejected), deckTop 25.0 gives 3.36 m (>= 2.5 m, accepted).
        let shallowSlide = Map3DRoadBridgePiers.Slide(offset: 10, position: Map3DPoint(110, 0, 500),
                                                      deckTop: 24.0, forward: Map3DPoint(1, 0, 0), anchor: Map3DPoint(110, 0, 500))
        let clearSlide = Map3DRoadBridgePiers.Slide(offset: -10, position: Map3DPoint(90, 0, 500),
                                                    deckTop: 25.0, forward: Map3DPoint(1, 0, 0), anchor: Map3DPoint(90, 0, 500))
        piers.ask(Map3DRoadBridgePiers.Request(
            foot: Map3DPoint(100, 20, 500), deckTop: 29, forward: Map3DPoint(1, 0, 0),
            width: 14, anchor: Map3DPoint(100, 0, 500), nominalValid: false, slides: [shallowSlide, clearSlide]
        ))
        let stood = piers.standing(look: look, ground: { _, _ in 20 })
        XCTAssertEqual(stood.count, 1)
        XCTAssertEqual(stood[0].foot.x, 90, accuracy: 0.01, "skipped shallow +10 m slide, took -10 m slide")
        XCTAssertEqual(stood[0].slideOffset, -10, accuracy: 0.01)
    }

    // MARK: 4. Real-world Taipei quantification (taiwan.pmtiles)

    /// Quantifies Decision 1790 on real Taipei elevated corridors (Civic Blvd,
    /// Jianguo Viaduct, Huanhe / Zhongxiao / Taipei Main, and Banqiao / Dahan)
    /// from the bundled `taiwan.pmtiles`: verifies zero road bridge piers
    /// inside non-parallel crossing carriageways, zero floating feet (`D13`),
    /// and measurable twin-pier reductions & junction slides.
    func testRealTaipeiViaductsQuantifyTwinMergesAndJunctionAvoidance() throws {
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped))
        let heights = try HeightGrid(data: Data(contentsOf: BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld/taiwan_heights.dat")))
        let sites: [(name: String, lat: Double, lon: Double)] = [
            ("Taipei Main / Civic Blvd / Huanhe", 25.0478, 121.5170),
            ("Jianguo Viaduct / Civic Blvd", 25.0445, 121.5372),
            ("Zhoumei / Fuguo / Huanhe Stack", 25.0868, 121.5095),
        ]
        var totalTwinMerged = 0, totalSlid = 0, totalStanding = 0, totalCandidates = 0
        var totalBeforeCrossHits = 0, totalAfterCrossHits = 0, totalFloating = 0
        var levelCounts: [Int: Int] = [:]

        for site in sites {
            var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: site.lat, longitudeDegrees: site.lon)))
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let metre = Double(WorldCoordinate.unitsPerMetre), reach = 650.0
            let at = frame.worldPosition(latitude: site.lat, longitude: site.lon)
            let region = WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
            let base = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
            for b in base.bridges { levelCounts[b.level, default: 0] += 1 }
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights)
            builder.state.roadGrade = builder.gradeMotorways(of: base)
            _ = builder.addBaseMap(base)
            let floating = Map3DPlacementAuditTests.floatingFeet(&builder)
            totalFloating += floating

            // Reproduce the exact pier set in inspection mode to count before/after metrics.
            let look = Map3DElevatedLook.roadBridge
            var piers = Map3DRoadBridgePiers()
            var baselineCrossHits = 0
            for (roadIndex, road) in base.roads.enumerated() where road.points.count >= 2 {
                let xs = road.points.map(\.x), zs = road.points.map(\.z)
                guard builder.nearRaisedRoad(from: .init(x: xs.min()!, z: zs.min()!), to: .init(x: xs.max()!, z: zs.max()!)) else { continue }
                let width = road.kind.width(ramp: road.isRamp) + (road.isRamp ? 0 : 2 * Map3DScene.Builder.sidewalk(of: road.kind))
                let lift = Map3DScene.Builder.lift(of: road.kind)
                let queriedLevel: Int? = road.bridgeLevel > 0 ? road.bridgeLevel : nil
                struct Sample { let at: Map3DBaseMap.Point; let top: Map3DPoint; let rise: Float; let clear: Bool; let travelled: Double; let corner: Bool }
                var samples: [Sample] = []
                var travelled = 0.0
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                    defer { travelled += length }
                    guard length > 0.01 else { continue }
                    let along = (x: dx / length, z: dz / length)
                    let steps = max(1, Int((length / Map3DScene.Builder.raisedStep).rounded(.up)))
                    for step in (samples.isEmpty ? 0 : 1)...steps {
                        let t = Double(step) / Double(steps)
                        let p = Map3DBaseMap.Point(x: a.x + dx * t, z: a.z + dz * t)
                        let raised = builder.roadRise(at: p, along: along, onDeck: road.bridgeLevel > 0, level: queriedLevel)
                        let top = Map3DPoint(Float(p.x), builder.roadGround(at: p, along: along, onDeck: road.bridgeLevel > 0) + lift + raised.rise, Float(p.z))
                        samples.append(Sample(at: p, top: top, rise: raised.rise, clear: raised.onBridge && raised.rise >= look.girderDepth + 0.5,
                                              travelled: travelled + length * t, corner: step == steps))
                    }
                }
                var idx = 1
                while idx < samples.count {
                    let a = samples[idx - 1], b = samples[idx]
                    let middle = Map3DBaseMap.Point(x: (a.at.x + b.at.x) / 2, z: (a.at.z + b.at.z) / 2)
                    guard a.rise > 0.05 || b.rise > 0.05, Map3DRoadMarkings.inside(middle, road.bounds) else { idx += 1; continue }
                    let clear = a.clear && b.clear
                    let chunk = builder.key(of: Map3DPoint(Float(middle.x), 0, Float(middle.z)))
                    var run = [a, b]
                    idx += 1
                    while idx < samples.count {
                        let c = samples[idx - 1], d = samples[idx]
                        let next = Map3DBaseMap.Point(x: (c.at.x + d.at.x) / 2, z: (c.at.z + d.at.z) / 2)
                        guard c.rise > 0.05 || d.rise > 0.05, (c.clear && d.clear) == clear, Map3DRoadMarkings.inside(next, road.bounds),
                              builder.key(of: Map3DPoint(Float(next.x), 0, Float(next.z))) == chunk else { break }
                        run.append(d)
                        idx += 1
                    }
                    guard clear else { continue }
                    let first = idx - run.count
                    let deckLevel = min(max(road.bridgeLevel, 1), Map3DRoadBridges.maxLevel)
                    for (segA, segB) in zip(run, run.dropFirst()) {
                        piers.addDeckSegment(.init(a: Map3DPoint(segA.top.x, segA.top.y - lift, segA.top.z),
                                                   b: Map3DPoint(segB.top.x, segB.top.y - lift, segB.top.z),
                                                   width: width, kind: road.kind, isRamp: road.isRamp, level: deckLevel, deckID: roadIndex))
                    }
                    var clearStart = first
                    while clearStart > 0 && samples[clearStart - 1].clear { clearStart -= 1 }
                    var clearEnd = first + run.count - 1
                    while clearEnd + 1 < samples.count && samples[clearEnd + 1].clear { clearEnd += 1 }
                    let spacing = Double(look.pierSpacing)
                    for (c, d) in zip(run, run.dropFirst()) {
                        let mark = ((c.travelled / spacing - 0.5).rounded(.up) + 0.5) * spacing
                        guard mark < d.travelled || (mark == d.travelled && d.travelled == run.last!.travelled) else { continue }
                        let share = Float((mark - c.travelled) / max(d.travelled - c.travelled, 1e-9))
                        let top = c.top + (d.top - c.top) * share
                        let fwd = d.top - c.top
                        let ground = builder.roadPierGround(x: top.x, z: top.z, column: look.column)
                        if ground != nil, let normFwd = Map3DPoint(fwd.x, 0, fwd.z).normalized,
                           !builder.roadPierClearOfCrossingRoads(x: top.x, z: top.z, forward: normFwd, halfAlong: look.column / 2, halfAcross: look.column / 2) {
                            baselineCrossHits += 1
                        }
                        var slides: [Map3DRoadBridgePiers.Slide] = []
                        let minS = samples[clearStart].travelled + 2, maxS = samples[clearEnd].travelled - 2
                        if minS <= maxS {
                            for off in Map3DRoadBridgePiers.slideOffsets {
                                let target = mark + Double(off)
                                guard target >= minS, target <= maxS else { continue }
                                var lo = clearStart, hi = clearEnd
                                while lo + 1 < hi { let mid = (lo + hi) / 2; if samples[mid].travelled < target { lo = mid } else { hi = mid } }
                                let sA = samples[lo], sB = samples[hi]
                                let sh = Float(min(max((target - sA.travelled) / max(sB.travelled - sA.travelled, 1e-9), 0), 1))
                                let pos = sA.top + (sB.top - sA.top) * sh
                                if Map3DRoadMarkings.inside(.init(x: Double(pos.x), z: Double(pos.z)), road.bounds) {
                                    slides.append(.init(offset: off, position: Map3DPoint(pos.x, 0, pos.z), deckTop: pos.y - lift,
                                                        forward: sB.top - sA.top, anchor: Map3DPoint(pos.x, 0, pos.z)))
                                }
                            }
                        }
                        piers.ask(.init(foot: Map3DPoint(top.x, ground ?? builder.openGround(x: top.x, z: top.z), top.z),
                                        deckTop: top.y - lift, forward: fwd, width: width, anchor: Map3DPoint(Float(middle.x), 0, Float(middle.z)),
                                        kind: road.kind, isRamp: road.isRamp, level: deckLevel, deckID: roadIndex,
                                        nominalValid: ground != nil, slides: slides))
                    }
                }
            }
            let stood = piers.standing(look: look, ground: { foot, column in
                builder.roadPierGround(x: foot.x, z: foot.z, column: column)
            }, roadClear: { foot, forward, halfAlong, halfAcross in
                builder.roadPierClearOfCrossingRoads(x: foot.x, z: foot.z, forward: forward, halfAlong: halfAlong, halfAcross: halfAcross)
            })
            let afterCrossHits = stood.filter { pier in
                guard let normFwd = Map3DPoint(pier.forward.x, 0, pier.forward.z).normalized else { return false }
                return !builder.roadPierClearOfCrossingRoads(x: pier.foot.x, z: pier.foot.z, forward: normFwd,
                                                             halfAlong: look.column / 2, halfAcross: pier.column / 2)
            }.count
            let twinCount = stood.filter(\.isTwinMerged).count
            let slidCount = stood.filter { $0.slideOffset != 0 }.count
            print("SLOP1790 [\(site.name)]: candidates=\(piers.requests.count) standing=\(stood.count) twinMerged=\(twinCount) slid=\(slidCount) crossHits \(baselineCrossHits)->\(afterCrossHits) floating=\(floating)")
            totalCandidates += piers.requests.count
            totalStanding += stood.count
            totalTwinMerged += twinCount
            totalSlid += slidCount
            totalBeforeCrossHits += baselineCrossHits
            totalAfterCrossHits += afterCrossHits
        }
        print("SLOP1790 TOTAL: candidates=\(totalCandidates) standing=\(totalStanding) twinMerged=\(totalTwinMerged) slid=\(totalSlid) crossHits \(totalBeforeCrossHits)->\(totalAfterCrossHits) floating=\(totalFloating) levels=\(levelCounts.sorted { $0.key < $1.key })")
        XCTAssertGreaterThan(totalCandidates, 100)
        XCTAssertGreaterThan(totalTwinMerged, 0, "opposing twin viaducts merged in Taipei")
        XCTAssertGreaterThan(totalSlid, 0, "junction piers slid clear in Taipei")
        XCTAssertEqual(totalAfterCrossHits, 0, "zero standing road bridge piers left inside non-parallel crossing carriageways")
        XCTAssertEqual(totalFloating, 0, "zero floating pier feet (D13)")
    }
}
