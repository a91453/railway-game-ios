import GameCore
import GamePresentation
import XCTest

/// Decision 1317. All distances and heights below are in world units.
final class LineElevationProfileTests: XCTestCase {
    /// Six edges of 8,192 each. From either departure berth the train runs
    /// 2,048 on level track, four whole slopes, then 6,144 to the last berth.
    private func crossing() throws -> (world: GameWorld, east: LineID, west: LineID) {
        var world = try makeWorld(width: 53_248, height: 8_192, balance: 1_000_000)
        let heights: [Int64] = [0, 0, 192, 0, -128, 0, 0]
        for (index, height) in heights.enumerated() {
            try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + Int64(index) * 8_192, y: 4_096, z: height))
        }
        let structures: [TrackStructure] = [.surface, .bridge, .bridge, .tunnel, .tunnel, .surface]
        let climb = TrackProfile(startTransition: 1_111, endTransition: 2_345)
        for (index, structure) in structures.enumerated() {
            try world.buildTrackEdge(
                from: .node(index + 1), to: .node(index + 2), profile: index == 1 ? climb : .uniform, structure: structure
            )
        }
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 5_120, y: 4_608)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 46_080, y: 4_608)).id
        try world.addTrackPlatform(a, on: .edge(1), from: 2_048, to: 6_144)
        try world.addTrackPlatform(b, on: .edge(6), from: 2_048, to: 6_144)
        let east = try world.createLine(named: "East", stops: [a, b]).id
        let west = try world.createLine(named: "West", stops: [b, a]).id
        return (world, east, west)
    }

    func testOppositeServicesMirrorTheAsymmetricGradeEvenBetweenSamples() throws {
        let (world, east, west) = try crossing()
        let out = try XCTUnwrap(LineElevationProfile(line: east, in: world, sampleBudget: 2))
        let back = try XCTUnwrap(LineElevationProfile(line: west, in: world, sampleBudget: 2))
        let slope = try XCTUnwrap(world.trackGeometry(of: .edge(2)))
        XCTAssertEqual(out.length, 40_960)
        XCTAssertEqual(back.length, out.length)
        XCTAssertEqual(out.stations.map(\.distance), [0, 40_960])
        let climb = out.samples.filter { $0.distance > 2_048 && $0.distance < 10_240 }
        let descent = back.samples.filter { $0.distance > 26_624 && $0.distance < 34_816 }
        XCTAssertEqual(climb.map(\.distance), [3_159, 7_895])
        XCTAssertEqual(descent.map(\.distance), [28_969, 33_705])
        XCTAssertEqual(climb.map(\.trackHeight), descent.reversed().map(\.trackHeight))
        XCTAssertEqual(climb.map(\.grade), descent.reversed().map(\.grade.reversed))
        for offset: Int64 in [517, 1_111, 3_927, 5_847, 7_995] {
            let forward = out.hitTest(at: 2_048 + offset)
            let reverse = back.hitTest(at: 26_624 + slope.length - offset)
            XCTAssertEqual(forward.trackHeight, slope.height(at: offset))
            XCTAssertEqual(forward.grade, slope.grade(at: offset))
            XCTAssertEqual(reverse.trackHeight, forward.trackHeight)
            XCTAssertEqual(reverse.grade, forward.grade.reversed)
            XCTAssertEqual(reverse.segment.traversal, TrackTraversal(edge: .edge(2), direction: .backward))
        }
    }

    func testDownsamplingKeepsCrestTroughAndStructureChangesWithoutInventingGround() throws {
        let (world, east, _) = try crossing()
        let full = try XCTUnwrap(LineElevationProfile(line: east, in: world))
        let reduced = try XCTUnwrap(LineElevationProfile(line: east, in: world, sampleBudget: 12))
        XCTAssertEqual(reduced.samples.count, 12)
        XCTAssertLessThan(reduced.samples.count, full.samples.count)
        XCTAssertTrue(full.samples.allSatisfy { $0.groundHeight == nil })
        XCTAssertEqual(reduced.samples.first { $0.distance == 10_240 }?.trackHeight, 192)
        XCTAssertEqual(reduced.samples.first { $0.distance == 26_624 }?.trackHeight, -128)
        let distances = reduced.samples.map(\.distance)
        XCTAssertEqual(distances, Set(distances).sorted())
        for distance: Int64 in [0, 2_048, 3_159, 7_895, 18_432, 34_816, 40_960] {
            XCTAssertTrue(distances.contains(distance), "missing break at \(distance)")
        }
    }

    func testScrubClampsTiesAndUsesTheStructureUnderTheFinger() throws {
        let (world, east, _) = try crossing()
        let profile = try XCTUnwrap(LineElevationProfile(line: east, in: world, sampleBudget: 2))
        XCTAssertEqual(profile.hitTest(at: .min).distance, 0)
        XCTAssertEqual(profile.hitTest(at: .max).distance, 40_960)
        XCTAssertEqual(profile.hitTest(at: .max).segment.traversal.edge, .edge(6))
        XCTAssertEqual(profile.hitTest(at: 1_024).sample.distance, 0)
        XCTAssertEqual(profile.hitTest(at: 20_480).station.stopIndex, 0)
        XCTAssertEqual(profile.hitTest(at: 20_481).station.stopIndex, 1)
        let before = profile.hitTest(at: 18_431)
        XCTAssertEqual(before.sample.distance, 18_432)
        XCTAssertEqual(before.structure, .bridge)
        XCTAssertEqual(profile.hitTest(at: 18_432).structure, .tunnel)
        XCTAssertEqual(profile.hitTest(at: 18_432).segment.traversal.edge, .edge(4))
    }

    func testIntermediateTurnbackCountsTheSameTrackTwice() throws {
        var (world, east, _) = try crossing()
        let stops = try XCTUnwrap(world.line(id: east)).stops
        let line = try world.createLine(named: "Return", stops: stops + [stops[0]]).id
        try world.setTrafficControl(true)
        let profile = try XCTUnwrap(LineElevationProfile(line: line, in: world, sampleBudget: 0))
        // The train reverses where it stopped at B. It returns to A's
        // other berth, 4,096 further west than the departure point.
        XCTAssertEqual(profile.stations.map(\.distance), [0, 40_960, 86_016])
        XCTAssertEqual(profile.stations.map(\.stopIndex), [0, 1, 2])
        XCTAssertEqual(profile.stations.map(\.occurrenceIndex), [0, 0, 1])
        let turn = profile.hitTest(at: 40_960)
        XCTAssertEqual(turn.sample.distance, turn.distance)
        XCTAssertEqual(turn.segment.traversal.direction, .backward)
        XCTAssertEqual(turn.segment.legIndex, 1)
        XCTAssertEqual(profile, LineElevationProfile(line: line, in: world, sampleBudget: .min))
    }

    func testChosenDetourReplacesTheShorterBridgeAndTunnelRoute() throws {
        var (world, east, _) = try crossing()
        let mid = try world.buildTrackNode(at: WorldCoordinate(x: 25_600, y: 6_144))
        let left = try world.buildTrackEdge(
            from: .node(2), to: mid, curve: .cubic(.init(x: 11_264, y: 4_096), .init(x: 11_264, y: 6_144))
        )
        let right = try world.buildTrackEdge(
            from: mid, to: .node(6), curve: .cubic(.init(x: 39_936, y: 6_144), .init(x: 39_936, y: 4_096))
        )
        let destination = try XCTUnwrap(world.line(id: east)?.stops.last)
        let platform = try XCTUnwrap(world.network.platforms(of: destination).first)
        let walk = [TrackEdgeID.edge(1), left, right, .edge(6)].map { TrackTraversal(edge: $0, direction: .forward) }
        try world.setLineRoutePreferences(east, to: [.init(from: 0, to: 1, tracks: walk, platform: platform)])
        let profile = try XCTUnwrap(LineElevationProfile(line: east, in: world, sampleBudget: 2))
        XCTAssertEqual(profile.segments.map(\.traversal), walk)
        XCTAssertTrue(profile.segments.allSatisfy { $0.structure == .surface })
        XCTAssertGreaterThan(profile.length, 40_960)
        XCTAssertEqual(profile.samples.map(\.distance), [0, profile.length])
    }

    func testAutomaticPortalsAndGroundExtremaWithinOneEdge() throws {
        var world = try makeWorld(width: 262_144, height: 262_144, balance: 1_000_000)
        // A hill with a local dip between two peaks over the same tunnel.
        let columns: [Int16] = [0, 0, 20, 26, 17, 20, 20, 0]
        let side = GroundBlock.side
        let heights = (0..<(side * side)).map { columns[min($0 % side, columns.count - 1)] }
        let block = try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))
        try world.setGround([block])
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 2_048))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 33_792, y: 2_048))
        let edge = try world.buildTrackEdge(from: a, to: b, structure: .automatic)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 2_048, y: 2_560)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 31_744, y: 2_560)).id
        try world.addTrackPlatform(west, on: edge, from: 512, to: 1_536)
        try world.addTrackPlatform(east, on: edge, from: 30_208, to: 31_232)
        let outward = try world.createLine(named: "Out", stops: [west, east]).id
        let inward = try world.createLine(named: "Back", stops: [east, west]).id
        let out = try XCTUnwrap(LineElevationProfile(line: outward, in: world, sampleBudget: 2))
        let back = try XCTUnwrap(LineElevationProfile(line: inward, in: world, sampleBudget: 2))
        // Portals are 5,120 and 25,600 from the edge origin. The two
        // departure berths are at 1,536 and 30,208 from that origin.
        XCTAssertEqual(out.length, 29_696)
        XCTAssertEqual(out.segments.map(\.structure), [.surface, .cutting, .tunnel, .cutting, .surface])
        XCTAssertEqual(out.segments.map(\.start), [0, 1_536, 3_584, 24_064, 26_112])
        XCTAssertEqual(back.hitTest(at: 4_608).structure, .tunnel)
        XCTAssertEqual(back.hitTest(at: 25_088).structure, .cutting)
        XCTAssertEqual(out.samples.first?.groundHeight, 0)
        XCTAssertEqual(out.samples.first { $0.distance == 9_728 }?.groundHeight, 26 * 64)
        XCTAssertEqual(out.samples.first { $0.distance == 13_824 }?.groundHeight, 17 * 64)
        XCTAssertEqual(back.samples.first { $0.distance == 18_944 }?.groundHeight, 26 * 64)
        // Both ends of the second, flat summit survive in both directions.
        XCTAssertEqual(out.samples.filter { $0.groundHeight == 20 * 64 }.map(\.distance), [17_920, 22_016])
        XCTAssertEqual(back.samples.filter { $0.groundHeight == 20 * 64 }.map(\.distance), [6_656, 10_752])
    }

    func testRingKeepsBothVisitsToItsFirstStationAndMeasuresCurves() throws {
        var world = try makeWorld(width: 8_192, height: 8_192, balance: 1_000_000)
        let left = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        let right = try world.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 4_096))
        let top = try world.buildTrackEdge(from: left, to: right, curve: .cubic(.init(x: 2_048, y: 1_024), .init(x: 6_144, y: 1_024)))
        let bottom = try world.buildTrackEdge(from: right, to: left, curve: .cubic(.init(x: 6_144, y: 7_168), .init(x: 2_048, y: 7_168)))
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 1_536, y: 3_072)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 1_024)).id
        let c = try world.buildStation(named: "C", at: PlanPoint(x: 6_656, y: 5_120)).id
        try world.addTrackPlatform(a, on: top, from: 512, to: 1_024)
        try world.addTrackPlatform(b, on: top, from: 3_072, to: 3_584)
        let ring = try world.createLine(named: "Ring", stops: [a, b, c]).id
        try world.setLineRing(ring, to: true)
        XCTAssertNil(LineElevationProfile(line: ring, in: world), "C has no platform yet")
        try world.addTrackPlatform(c, on: bottom, from: 512, to: 1_024)
        let profile = try XCTUnwrap(LineElevationProfile(line: ring, in: world, sampleBudget: 2))
        let topLength = try XCTUnwrap(world.trackGeometry(of: top)).length
        let lap = topLength + (try XCTUnwrap(world.trackGeometry(of: bottom))).length
        XCTAssertEqual(profile.length, lap)
        XCTAssertEqual(profile.stations.map(\.station), [a, b, c, a])
        XCTAssertEqual(profile.stations.map(\.occurrenceIndex), [0, 0, 0, 1])
        XCTAssertEqual(profile.stations.map(\.distance), [0, 2_560, topLength, lap])
        for visit in profile.stations {
            let hit = profile.hitTest(at: visit.distance)
            XCTAssertEqual(hit.sample.distance, visit.distance)
            XCTAssertEqual(hit.station.station, visit.station)
            XCTAssertEqual(hit.station.occurrenceIndex, visit.occurrenceIndex)
        }
    }
}
