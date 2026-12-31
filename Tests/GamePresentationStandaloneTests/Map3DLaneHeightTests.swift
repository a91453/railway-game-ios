import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// BUS-ON-ROAD-HEIGHT (the height audit of 2026-11-29, ticket F): a lane
/// lies on its road's bed all along it, and a bus route's way takes the
/// height of the lane it drives along.
final class Map3DLaneHeightTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A road straight over ground that rises and falls from one 64 m
    /// square to the next: its lane is on the road's bed every metre, not
    /// only at the ends of each 16 m of it.
    func testALaneFollowsItsRoadsBedWhereItBends() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        let heights = (0..<side * side).map { Int16(20 + (($0 % side) % 2 == 0 ? 0 : 5) + (($0 / side) % 2 == 0 ? 0 : 5)) }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        let road = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [Map3DBaseMap.Point(x: 90, z: 310), Map3DBaseMap.Point(x: 930, z: 650)],
                                     bounds: Self.bounds, bridgeLevel: 0)
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: [road]))
        let lane = try XCTUnwrap(builder.streetLife.lanes.first)
        XCTAssertEqual(builder.streetLife.lanes.count, 1)
        let lift = Map3DScene.Builder.lift(of: .secondary) + 0.02
        let length = (840.0 * 840 + 340 * 340).squareRoot(), along = (x: 840 / length, z: 340 / length)
        var bends = false
        var before: Float?, slope: Float?
        for step in stride(from: Float(1), to: lane.path.length - 1, by: 1) {
            let on = lane.path.at(step).point
            let bed = builder.roadGround(at: Map3DBaseMap.Point(x: Double(on.x), z: Double(on.z)), along: along, onDeck: false, beyond: 2.5)
            XCTAssertEqual(on.y, bed + lift, accuracy: 0.15, "\(step) m along")
            if let before {
                if let slope, abs((on.y - before) - slope) > 0.02 { bends = true }
                slope = on.y - before
            }
            before = on.y
        }
        XCTAssertTrue(bends, "the bed bends along the road")
    }

    private func lane(_ points: [Map3DPoint], offBusRoads: Bool = false) throws -> Map3DStreetLife.Lane {
        var lane = Map3DStreetLife.Lane(path: try XCTUnwrap(Map3DStreetLife.Path(points)), half: 4, twoWay: true, speed: 10, perHundred: 1, scooters: false,
                                        seed: (1, 2))
        lane.offBusRoads = offBusRoads
        return lane
    }

    /// A street, a flyover over it (up from the street and down to it),
    /// and an expressway over both: a way along the street stays on the
    /// street under the flyover, a way along the flyover climbs it, and
    /// neither takes the expressway's height.
    func testAWayKeepsToTheLevelOfTheLaneItDrivesAlong() throws {
        let street = try lane([Map3DPoint(0, 5, 0), Map3DPoint(400, 5, 0)])
        let flyover = try lane([Map3DPoint(100, 5, 0.6), Map3DPoint(160, 12, 0.6), Map3DPoint(240, 12, 0.6), Map3DPoint(300, 5, 0.6)])
        let expressway = try lane([Map3DPoint(0, 20, 0.2), Map3DPoint(400, 20, 0.2)], offBusRoads: true)
        let ends = [Map3DPoint(0, 0, 0), Map3DPoint(400, 0, 0)]
        let roads = Map3DBuses.RoadIndex(lanes: [expressway, street, flyover], near: ends)
        func way(z: Float) -> [Map3DPoint] { stride(from: Float(0), through: 400, by: 16).map { Map3DPoint($0, 0, z) } }

        let below = try XCTUnwrap(roads.laid(way(z: 0)))
        XCTAssertTrue(below.heights.allSatisfy { abs($0 - 5) < 0.01 }, "\(below.heights)")
        XCTAssertTrue(below.between.allSatisfy(\.isEmpty))

        let over = [Map3DPoint(0, 0, 0), Map3DPoint(100, 0, 0.6), Map3DPoint(200, 0, 0.6), Map3DPoint(300, 0, 0.6), Map3DPoint(400, 0, 0)]
        let above = try XCTUnwrap(roads.laid(over))
        XCTAssertEqual(above.heights[2], 12, accuracy: 0.01)
        XCTAssertEqual(above.heights[0], 5, accuracy: 0.01)
        // Where the flyover's height turns between two of the way's
        // points, a point is kept: at 160 m and at 240 m.
        let kept = above.between.flatMap { $0 }
        XCTAssertTrue(kept.contains { abs($0.x - 160) < 2.1 && abs($0.y - 12) < 0.3 }, "\(kept)")
        XCTAssertTrue(kept.contains { abs($0.x - 240) < 2.1 && abs($0.y - 12) < 0.3 }, "\(kept)")
        // Nothing is put on the expressway, and nothing found on it.
        XCTAssertEqual(try XCTUnwrap(roads.nearest(to: Map3DPoint(50, 0, 0.2), within: 40)).point.y, 5, accuracy: 0.01)
    }

    /// Decision 2358: a street that ends at the mouth of a ramp 9 m over it
    /// (Rovaniemi, at the E75): a way from it onto the ramp steps up there,
    /// as the road drawn does. Every metre it is at the street's height or
    /// the ramp's, and it steps once.
    func testAWayStepsFromOneRoadToAnotherAndIsNeverBetweenThem() throws {
        let street = try lane([Map3DPoint(0, 5, 0), Map3DPoint(100, 5, 0), Map3DPoint(100, 14, 0)])
        let ramp = try lane([Map3DPoint(100, 14, 0), Map3DPoint(200, 14, 0)])
        for spacing: Float in [16, 7, 1] {
            let way = stride(from: Float(0), through: 200, by: spacing).map { Map3DPoint($0, 0, 0) }
            let laid = try XCTUnwrap(Map3DBuses.RoadIndex(lanes: [street, ramp], near: way).laid(way))
            var line: [Map3DPoint] = []
            for (index, point) in way.enumerated() { line += laid.between[index] + [Map3DPoint(point.x, laid.heights[index], point.z)] }
            let path = try XCTUnwrap(try XCTUnwrap(Map3DStreetLife.Path(line)).shifted(2))
            var steps = 0, before: Float?
            for at in stride(from: Float(0), through: path.length, by: 0.5) {
                let on = path.at(at).point
                XCTAssertTrue(abs(on.y - 5) < 0.01 || abs(on.y - 14) < 0.01, "\(spacing) m apart, \(at) m along: \(on.y)")
                XCTAssertEqual(on.z, 2, accuracy: 0.01, "it keeps to its side")
                XCTAssertTrue(on.y < 6 ? on.x < 103 : on.x > 97, "the step is where the roads meet: \(on)")
                if let before, abs(on.y - before) > 1 { steps += 1 }
                before = on.y
            }
            XCTAssertEqual(steps, 1)
        }
    }

    /// Decision 2358: a way to a piece of a lane so short that its ends are
    /// one node, and one over a leap of 2 m, whose two heights are.
    func testAWayEndsOnAShortPieceAndCrossesASmallLeap() throws {
        let short = try lane([Map3DPoint(0, 5, 0), Map3DPoint(50, 5, 0), Map3DPoint(50.1, 5, 0), Map3DPoint(100, 5, 0), Map3DPoint(100, 7, 0),
                              Map3DPoint(150, 7, 0)])
        let points = [Map3DPoint(0, 0, 0), Map3DPoint(150, 0, 0)]
        let roads = Map3DBuses.RoadIndex(lanes: [short], near: points)
        for x: Float in [50.05, 100, 100.05, 140] {
            let from = try XCTUnwrap(roads.nearest(to: points[0], within: 1)), to = try XCTUnwrap(roads.nearest(to: Map3DPoint(x, 0, 0), within: 1))
            let way = try XCTUnwrap(roads.way(from: from, to: to, longest: 200), "to \(x) m")
            let length = zip(way, way.dropFirst()).reduce(Float(0)) { $0 + Map3DPoint($1.1.x - $1.0.x, 0, $1.1.z - $1.0.z).length }
            XCTAssertEqual(length, x, accuracy: 0.6, "to \(x) m")
        }
    }

    /// Decision 2358: a way out of one lane, across a main road 0.6 m higher
    /// and on in another lane: on the main road from kerb to kerb, though it
    /// runs square across the way and the lanes along it (Rovaniemi, 0.59 m
    /// into the road).
    func testAWayAcrossAMainRoadIsOnItFromKerbToKerb() throws {
        let west = try lane([Map3DPoint(0, 5.6, 0), Map3DPoint(40, 5.6, 0)]), east = try lane([Map3DPoint(54, 5, 0), Map3DPoint(100, 5, 0)])
        let main = try lane([Map3DPoint(47, 5.6, -100), Map3DPoint(47, 5.6, 100)])
        let way = stride(from: Float(0), through: 100, by: 1).map { Map3DPoint($0, 0, 0) }
        let laid = try XCTUnwrap(Map3DBuses.RoadIndex(lanes: [west, main, east], near: way).laid(way))
        // The lanes here are 4 m to a side: the main road alone from 44 to
        // 50 m, under both it and the lane beyond to 51 m.
        for (point, height) in zip(way, laid.heights) where point.x < 50 { XCTAssertEqual(height, 5.6, accuracy: 0.01, "\(point.x) m") }
        for (point, height) in zip(way, laid.heights) where point.x >= 52 { XCTAssertEqual(height, 5, accuracy: 0.01, "\(point.x) m") }
    }
}
