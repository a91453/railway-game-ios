import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2407: a viaduct's pier kept off the roads under it (decision
/// 1052) but stood on the track there, with the lower line's trains driving
/// through it (the Shinkansen over the Midosuji Line at Shin-Osaka). It
/// gives way to that track as to a road, and a guideway's column does too.
@MainActor
final class Map3DPierTracksTests: XCTestCase {
    private typealias Track = (from: (x: Int64, z: Int64), to: (x: Int64, z: Int64), rail: Int64)

    /// A world 1,024 m square whose ground stands 20 m high, `tracks` laid
    /// on it (metres).
    private func built(_ tracks: [Track]) throws -> Map3DScene.Builder {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        for track in tracks {
            let nodes = try [track.from, track.to].map { try world.buildTrackNode(at: WorldCoordinate(x: $0.x * 64, y: $0.z * 64, z: track.rail * 64)) }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addTrack(snapshot)
        builder.addViaducts()
        return builder
    }

    /// A viaduct 20 m high along z 512 m, a pier every 41.36 m: one at
    /// x 498.28 m.
    private static let upper: Track = ((64, 512), (960, 512), 40)
    private static let asked: Float = 498.28

    /// The feet of the upper line's piers in `builder`, its rails' base at 40 m.
    private func upperPiers(_ builder: Map3DScene.Builder) -> [Map3DPoint] {
        XCTAssertEqual(builder.state.elevated.piers.count, builder.state.elevated.pierTops.count)
        return zip(builder.state.elevated.piers, builder.state.elevated.pierTops).filter { $0.1 > 34 }.map(\.0)
    }

    /// A line on the ground crossing under where a pier would stand (x
    /// 498 m): that pier is moved along its line, off the train's room; the
    /// others stay, and no road crossing is registered for it.
    func testAPierOnALineOnTheGroundIsMovedAlongItsOwn() throws {
        let builder = try built([Self.upper, ((498, 300), (498, 724), 20)])
        let piers = upperPiers(builder), alone = try built([Self.upper]).state.elevated.piers
        XCTAssertEqual(piers.count, alone.count, "none lost, none added")
        let nearest = try XCTUnwrap(piers.map { abs($0.x - 498) }.min())
        XCTAssertGreaterThanOrEqual(nearest, Map3DPierTracks.halfGauge + 0.8 - 0.001)
        XCTAssertLessThanOrEqual(nearest, 5, "the nearest clear place, not further")
        XCTAssertEqual(zip(piers, alone).filter { $0.x != $1.x }.count, 1, "the others stand where they did")
        XCTAssertTrue(piers.allSatisfy { abs($0.z - 512) < 0.01 }, "still under its girder")
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 0)
        XCTAssertTrue(builder.state.elevated.portals.isEmpty)
    }

    /// Under it a line on a viaduct of its own, 9 m lower: the pier keeps
    /// off that deck, and its cap off the trains on it.
    func testAPierKeepsOffALowerViaductsDeck() throws {
        let builder = try built([Self.upper, ((498, 300), (498, 724), 31)])
        let nearest = try XCTUnwrap(upperPiers(builder).map { abs($0.x - 498) }.min())
        XCTAssertGreaterThanOrEqual(nearest, Map3DViaduct.railwayLook.deckWidth / 2 + Map3DPierTracks.besideDeck + 0.8 - 0.001)
        XCTAssertLessThanOrEqual(nearest, 42 * Map3DPierRoads.slide)
    }

    /// A line on a viaduct of its own along under it: each pier over it is
    /// a portal, a leg each side of its deck.
    func testAPierOverALineAlongUnderItIsAPortal() throws {
        let builder = try built([Self.upper, ((290, 512), (710, 512), 31)])
        XCTAssertGreaterThanOrEqual(builder.state.elevated.portals.count, 9)
        let clear = Map3DViaduct.railwayLook.deckWidth / 2 + Map3DPierTracks.besideDeck + Map3DPierRoads.leg - 0.001
        for portal in builder.state.elevated.portals {
            XCTAssertLessThan(min(portal.left.z, portal.right.z), 512 - clear)
            XCTAssertGreaterThan(max(portal.left.z, portal.right.z), 512 + clear)
        }
        for pier in upperPiers(builder) where pier.x > 292 && pier.x < 708 {
            XCTAssertGreaterThan(abs(pier.z - 512), clear, "off the deck at x \(pier.x)")
        }
    }

    /// Beside a track at its own height, or one well clear of its feet,
    /// every pier stands where its span puts it.
    func testAPierWithNoTrackUnderItStandsWhereItDid() throws {
        let alone = try built([Self.upper]).state.elevated.piers
        XCTAssertEqual(try XCTUnwrap(alone.map { abs($0.x - Self.asked) }.min()), 0, accuracy: 0.01)
        let beside = try built([Self.upper, ((64, 530), (960, 530), 20)])
        XCTAssertEqual(upperPiers(beside).map(\.x), alone.map(\.x))
        XCTAssertEqual(upperPiers(beside).map(\.z), alone.map(\.z))
        let pair = try built([((64, 510), (960, 510), 40), ((64, 514), (960, 514), 40)])
        XCTAssertEqual(pair.state.elevated.piers.map(\.x), alone.map(\.x), "one pier a pair")
        XCTAssertTrue(pair.state.elevated.portals.isEmpty)
    }

    /// A guideway's column asked for on the rails under its beam stands the
    /// nearest place along it off them, one clear of them where it was.
    func testAGuidewaysColumnIsMovedAlongItsBeam() throws {
        let builder = try built([((498, 300), (498, 724), 20)])
        let beam = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(400, 32, 512), Map3DPoint(600, 32, 512)]))
        let moved = builder.guidewaySupport(at: 98, along: beam, of: .straddle)
        XCTAssertNotEqual(moved, 98)
        XCTAssertGreaterThanOrEqual(abs(moved - 98), Map3DPierTracks.halfGauge + Map3DGuideway.column(of: .straddle).along / 2 - 0.001)
        XCTAssertLessThanOrEqual(abs(moved - 98), Map3DGuideway.Kind.straddle.supportSpacing * Map3DPierTracks.guidewaySlide)
        XCTAssertEqual(builder.guidewaySupport(at: 50, along: beam, of: .straddle), 50)
    }
}
