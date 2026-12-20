import Foundation
@testable import GameCore
import XCTest

/// Decision 1709: how far one track must be over another depends on what
/// carries them. Two tunnels keep ``TrackStructure/compactClearance`` (384
/// units, 6 m); every other pair keeps ``TrackStructure/overheadClearance``
/// (512 units, 8 m), as all track did before. Expected values worked out
/// by hand from the rule.
final class GradedVerticalClearanceTests: XCTestCase {
    private func makeWorld() throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: 32_768, height: 32_768), economy: GameEconomy(balance: 100_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500)),
            clock: GameClock(speed: .normal)
        )
    }

    /// A level straight edge from (x0, y0) to (x1, y1) at `z`.
    @discardableResult
    private func edge(
        _ x0: Int64, _ y0: Int64, _ x1: Int64, _ y1: Int64, z: Int64, _ structure: TrackStructure, in world: inout GameWorld
    ) throws -> TrackEdgeID {
        let from = try world.buildTrackNode(at: WorldCoordinate(x: x0, y: y0, z: z))
        let to = try world.buildTrackNode(at: WorldCoordinate(x: x1, y: y1, z: z))
        return try world.buildTrackEdge(from: from, to: to, structure: structure)
    }

    /// Whether an edge of `upper` at `high` may cross one of `lower` at
    /// `low` at right angles, built in either order: the two answers must
    /// agree, and a refusal names the other edge and changes nothing.
    private func crosses(
        _ lower: TrackStructure, at low: Int64, under upper: TrackStructure, at high: Int64, file: StaticString = #filePath, line: UInt = #line
    ) throws -> Bool {
        var answers: [Bool] = []
        for lowerFirst in [true, false] {
            var world = try makeWorld()
            let along = (lower, low, Int64(4_096), Int64(8_192), Int64(12_288), Int64(8_192))
            let across = (upper, high, Int64(8_192), Int64(4_096), Int64(8_192), Int64(12_288))
            let (first, second) = lowerFirst ? (along, across) : (across, along)
            let built = try edge(first.2, first.3, first.4, first.5, z: first.1, first.0, in: &world)
            let before = world
            do {
                try edge(second.2, second.3, second.4, second.5, z: second.1, second.0, in: &world)
                answers.append(true)
                // What was built loads again: the decoder judges it alike.
                let saved = try JSONEncoder().encode(world)
                XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: saved), world, file: file, line: line)
            } catch {
                XCTAssertEqual(error as? GameError, .trackConflict(built), file: file, line: line)
                XCTAssertEqual(world.network.edges, before.network.edges, "a refused edge is not built", file: file, line: line)
                answers.append(false)
            }
        }
        XCTAssertEqual(answers[0], answers[1], "the order they are built in does not matter", file: file, line: line)
        return answers[0]
    }

    // MARK: - The rule

    func testTheConstants() {
        XCTAssertEqual(TrackStructure.overheadClearance, 512)
        XCTAssertEqual(TrackStructure.compactClearance, 384)
        XCTAssertEqual(TrackStructure.clearance, TrackStructure.overheadClearance, "what callers that do not know the structures keep")
    }

    func testOnlyTwoTunnelsAskTheCompactClearance() {
        for a in TrackSectionKind.allCases {
            for b in TrackSectionKind.allCases {
                let expected: Int64 = a == .tunnel && b == .tunnel ? 384 : 512
                XCTAssertEqual(TrackStructure.requiredClearance(between: a, and: b), expected, "\(a) × \(b)")
                XCTAssertEqual(TrackStructure.requiredClearance(between: a, and: b), TrackStructure.requiredClearance(between: b, and: a))
            }
        }
        for a in TrackStructure.allCases {
            for b in TrackStructure.allCases {
                let expected: Int64 = a == .tunnel && b == .tunnel ? 384 : 512
                XCTAssertEqual(TrackStructure.requiredClearance(between: a, and: b), expected, "\(a) × \(b)")
                XCTAssertEqual(TrackStructure.requiredClearance(between: a, and: b), TrackStructure.requiredClearance(between: b, and: a))
            }
        }
    }

    // MARK: - Crossings

    func testViaductOverViaductKeepsEightMetres() throws {
        XCTAssertFalse(try crosses(.elevated, at: 256, under: .elevated, at: 256 + 384), "6 m is refused")
        XCTAssertFalse(try crosses(.elevated, at: 256, under: .elevated, at: 256 + 511))
        XCTAssertTrue(try crosses(.elevated, at: 256, under: .elevated, at: 256 + 512), "8 m passes")
    }

    func testTrackOverSurfaceTrackKeepsEightMetres() throws {
        XCTAssertFalse(try crosses(.surface, at: 0, under: .elevated, at: 384))
        XCTAssertFalse(try crosses(.surface, at: 0, under: .bridge, at: 511))
        XCTAssertTrue(try crosses(.surface, at: 0, under: .elevated, at: 512))
        XCTAssertTrue(try crosses(.surface, at: 0, under: .bridge, at: 512))
    }

    func testTunnelUnderOpenTrackKeepsEightMetres() throws {
        // Only one of the two is a tunnel: the old rule.
        XCTAssertFalse(try crosses(.tunnel, at: -384, under: .surface, at: 0))
        XCTAssertFalse(try crosses(.tunnel, at: -511, under: .surface, at: 0))
        XCTAssertTrue(try crosses(.tunnel, at: -512, under: .surface, at: 0))
        XCTAssertFalse(try crosses(.tunnel, at: 0, under: .elevated, at: 384))
        XCTAssertTrue(try crosses(.tunnel, at: 0, under: .elevated, at: 512))
    }

    func testTunnelOverTunnelKeepsSixMetres() throws {
        XCTAssertFalse(try crosses(.tunnel, at: -1_024, under: .tunnel, at: -1_024), "at one height they would have to share a node")
        XCTAssertFalse(try crosses(.tunnel, at: -1_024, under: .tunnel, at: -1_024 + 383), "less than 6 m is refused")
        XCTAssertTrue(try crosses(.tunnel, at: -1_024, under: .tunnel, at: -1_024 + 384), "6 m passes")
        XCTAssertTrue(try crosses(.tunnel, at: -1_024, under: .tunnel, at: -1_024 + 512))
        XCTAssertTrue(try crosses(.tunnel, at: -384, under: .tunnel, at: 0))
    }

    // MARK: - One over the other along the way

    func testStackedTunnelsKeepSixMetres() throws {
        // 128 units (2 m) apart in plan, so the centre lines never meet:
        // only the spacing rule judges them.
        var world = try makeWorld()
        let lower = try edge(4_096, 8_192, 12_288, 8_192, z: -1_024, .tunnel, in: &world)
        let from = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 8_320, z: -1_024 + 383))
        let to = try world.buildTrackNode(at: WorldCoordinate(x: 12_288, y: 8_320, z: -1_024 + 383))
        XCTAssertThrowsError(try world.buildTrackEdge(from: from, to: to, structure: .tunnel)) {
            XCTAssertEqual($0 as? GameError, .trackTooClose(lower))
        }
        try edge(4_096, 8_320, 12_288, 8_320, z: -1_024 + 384, .tunnel, in: &world)
        XCTAssertTrue(world.network.spacingExemptions.isEmpty)
        let saved = try JSONEncoder().encode(world)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: saved), world)
    }

    func testStackedOpenTracksKeepEightMetres() throws {
        var world = try makeWorld()
        let lower = try edge(4_096, 8_192, 12_288, 8_192, z: 0, .surface, in: &world)
        for (structure, y) in [(TrackStructure.elevated, Int64(8_320)), (.bridge, 8_300)] {
            let from = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: y, z: 384))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: 12_288, y: y, z: 384))
            XCTAssertThrowsError(try world.buildTrackEdge(from: from, to: to, structure: structure)) {
                XCTAssertEqual($0 as? GameError, .trackTooClose(lower))
            }
        }
        // A tunnel 6 m under surface track is refused as well.
        let from = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 8_064, z: -384))
        let to = try world.buildTrackNode(at: WorldCoordinate(x: 12_288, y: 8_064, z: -384))
        XCTAssertThrowsError(try world.buildTrackEdge(from: from, to: to, structure: .tunnel)) {
            XCTAssertEqual($0 as? GameError, .trackTooClose(lower))
        }
        try edge(4_096, 8_320, 12_288, 8_320, z: 512, .elevated, in: &world)
        try edge(4_096, 8_064, 12_288, 8_064, z: -512, .tunnel, in: &world)
    }

    func testStackedTunnelsDoNotFoulEachOther() throws {
        var world = try makeWorld()
        try edge(4_096, 8_192, 12_288, 8_192, z: -1_024, .tunnel, in: &world)
        try edge(4_096, 8_320, 12_288, 8_320, z: -1_024 + 384, .tunnel, in: &world)
        XCTAssertTrue(world.network.workOutFouling().isEmpty)
        XCTAssertTrue(world.network.foulingSpans.isEmpty, "6 m apart they are two levels, as open track 8 m apart is")
    }

    // MARK: - Automatic edges: stretch by stretch

    func testTunnelStretchesOfAnAutomaticEdge() {
        let priced = ConstructionCosts.trackPricingLength
        let sections = [
            TrackSection(kind: .surface, lengths: 2), TrackSection(kind: .tunnel, lengths: 3), TrackSection(kind: .tunnel, lengths: 1),
            TrackSection(kind: .viaduct, lengths: 1), TrackSection(kind: .tunnel, lengths: 2),
        ]
        let length = 9 * priced - 100
        XCTAssertEqual(
            ClearanceShape.underground(structure: .automatic, sections: sections, length: length),
            [2 * priced...6 * priced, 7 * priced...length])
        XCTAssertEqual(ClearanceShape.underground(structure: .tunnel, sections: [], length: 500), [0...500])
        for structure in TrackStructure.allCases where structure != .tunnel {
            XCTAssertEqual(ClearanceShape.underground(structure: structure, sections: [], length: 500), [])
        }
    }

    /// A level straight shape along x at height `z`, in a tunnel over
    /// `underground`.
    private func shape(
        _ ids: (Int, Int), from: (Int64, Int64), to: (Int64, Int64), z: Int64, underground: [ClosedRange<Int64>]
    ) throws -> ClearanceShape {
        let geometry = try XCTUnwrap(TrackGeometry(
            from: WorldCoordinate(x: from.0, y: from.1, z: z), to: WorldCoordinate(x: to.0, y: to.1, z: z), curve: .straight, profile: .uniform))
        return ClearanceShape(from: .node(ids.0), to: .node(ids.1), curve: .straight, geometry: geometry, underground: underground)
    }

    func testAPortalIsNotUnderground() throws {
        let a = try shape((1, 2), from: (0, 0), to: (8_192, 0), z: -1_024, underground: [2_048...4_096, 6_144...8_192])
        XCTAssertFalse(a.isUnderground(at: 0))
        XCTAssertFalse(a.isUnderground(at: 2_048), "the portal itself is open")
        XCTAssertTrue(a.isUnderground(at: 2_049))
        XCTAssertTrue(a.isUnderground(at: 4_095))
        XCTAssertFalse(a.isUnderground(at: 4_096))
        XCTAssertFalse(a.isUnderground(at: 5_000))
        XCTAssertFalse(a.isUnderground(at: 6_144))
        XCTAssertTrue(a.isUnderground(at: 8_192), "a tunnel that reaches the edge's end holds it")
        let whole = try shape((1, 2), from: (0, 0), to: (8_192, 0), z: -1_024, underground: [0...8_192])
        XCTAssertTrue(whole.isUnderground(at: 0))
        XCTAssertTrue(whole.isUnderground(at: 8_192))
    }

    func testAnAutomaticEdgeIsJudgedWhereTheyCross() throws {
        // `a` runs along x 6 m under `b`, which crosses it at x = 3,000
        // (inside a's tunnel) or x = 5,000 (in the open between its two).
        let a = try shape((1, 2), from: (0, 0), to: (8_192, 0), z: -1_024, underground: [2_048...4_096, 6_144...8_192])
        let inTunnel = try shape((3, 4), from: (3_000, -2_048), to: (3_000, 2_048), z: -640, underground: [0...4_096])
        let inTheOpen = try shape((5, 6), from: (5_000, -2_048), to: (5_000, 2_048), z: -640, underground: [0...4_096])
        let openOver = try shape((7, 8), from: (3_000, -2_048), to: (3_000, 2_048), z: -640, underground: [])
        XCTAssertTrue(TrackClearance.isClear(a, inTunnel))
        XCTAssertTrue(TrackClearance.isClear(inTunnel, a))
        XCTAssertFalse(TrackClearance.isClear(a, inTheOpen), "a is not in a tunnel there")
        XCTAssertFalse(TrackClearance.isClear(inTheOpen, a))
        XCTAssertFalse(TrackClearance.isClear(a, openOver), "the upper one is not a tunnel")
        XCTAssertFalse(TrackClearance.isClear(openOver, a))
        // Less than 6 m is refused wherever they cross.
        let close = try shape((9, 10), from: (3_000, -2_048), to: (3_000, 2_048), z: -641, underground: [0...4_096])
        XCTAssertFalse(TrackClearance.isClear(a, close))
    }

    func testTheSpacingRuleJudgesAutomaticEdgesPointByPoint() throws {
        // `b` lies 2 m beside `a` in plan and 6 m over it all the way; a is
        // in a tunnel only from 2,048 to 4,096, so beyond that they are too
        // close.
        let far: (TrackNodeID, TrackNodeID) -> Int64? = { _, _ in nil }
        let a = try shape((1, 2), from: (0, 0), to: (8_192, 0), z: -1_024, underground: [2_048...4_096])
        let b = try shape((3, 4), from: (0, 128), to: (8_192, 128), z: -640, underground: [0...8_192])
        XCTAssertFalse(TrackSpacing.isSpaced(a, b, distance: far))
        XCTAssertFalse(TrackSpacing.isSpaced(b, a, distance: far))
        let whole = try shape((1, 2), from: (0, 0), to: (8_192, 0), z: -1_024, underground: [0...8_192])
        XCTAssertTrue(TrackSpacing.isSpaced(whole, b, distance: far))
        XCTAssertTrue(TrackSpacing.isSpaced(b, whole, distance: far))
        // Prepared beforehand, as a loaded save is checked: the same.
        XCTAssertFalse(TrackSpacing.isSpaced(TrackSpacing.Prepared(a), TrackSpacing.Prepared(b), distance: far))
        XCTAssertTrue(TrackSpacing.isSpaced(TrackSpacing.Prepared(whole), TrackSpacing.Prepared(b), distance: far))
        XCTAssertTrue(TrackSpacing.isSpaced(TrackSpacing.Prepared(b), TrackSpacing.Prepared(whole), distance: far))
        // Where they are close: only outside a's tunnel.
        let beside = TrackSpacing.besidePoints(a, b, within: 0, distance: far).map(\.0)
        XCTAssertFalse(beside.isEmpty)
        XCTAssertTrue(beside.allSatisfy { $0 <= 2_048 || $0 >= 4_096 }, "\(beside.filter { $0 > 2_048 && $0 < 4_096 })")
        XCTAssertEqual(
            Set(TrackSpacing.besidePoints(TrackSpacing.Prepared(a), TrackSpacing.Prepared(b), within: 0, distance: far).map(\.0)), Set(beside))
    }
}
