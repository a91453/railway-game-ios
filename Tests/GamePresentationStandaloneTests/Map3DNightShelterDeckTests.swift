import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1400 (REVIEW-L52 P3-4, REVIEW-L51 P3-6): a clear night lends
/// the overhead depth map (``Map3DShelter``) only where a raised deck
/// stands in the square it would hold (``Map3DScene/Chunk/raisedDeck``,
/// ``Map3DRoadPresentation/wantsNightOverhead(lights:sunStrength:raisedDeckInView:)``),
/// and the shelter's map is redrawn at once when it changes hands or its
/// square jumps (``Map3DShelter/redrawsAtOnce(drawn:wanted:)``).
final class Map3DNightShelterDeckTests: XCTestCase {
    // MARK: Which chunks carry a deck

    /// A viaduct marks every chunk it passes over, even along one long
    /// straight piece with two points; track on the ground marks none.
    func testAViaductMarksTheChunksItCrosses() {
        let world = GameWorld.newGame()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.addTrackPiece([Map3DPoint(100, 12, 100), Map3DPoint(1_400, 12, 100)], kind: .viaduct)
        builder.addTrackPiece([Map3DPoint(100, 0, 1_100), Map3DPoint(300, 0, 1_100)], kind: .surface)
        let decks = builder.state.elevated.deckChunks
        for column in 0...2 {
            XCTAssertTrue(decks.contains(Map3DScene.ChunkKey(column: column, row: 0)), "column \(column)")
        }
        XCTAssertFalse(decks.contains(Map3DScene.ChunkKey(column: 0, row: 2)), "track on the ground")
        XCTAssertEqual(decks.count, 3)

        let chunks = builder.chunks()
        let ground = chunks.filter { $0.row == 2 }
        XCTAssertFalse(ground.isEmpty)
        XCTAssertTrue(ground.allSatisfy { !$0.raisedDeck }, "flat ground has nothing overhead")
        let raised = chunks.filter { $0.row == 0 }
        XCTAssertFalse(raised.isEmpty)
        XCTAssertTrue(raised.allSatisfy(\.raisedDeck))
    }

    /// A scene of flat track only has no chunk with a deck.
    func testFlatTrackMarksNothing() {
        let world = GameWorld.newGame()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.addTrackPiece([Map3DPoint(0, 0, 50), Map3DPoint(900, 0, 50)], kind: .surface)
        XCTAssertTrue(builder.state.elevated.deckChunks.isEmpty)
        XCTAssertFalse(builder.chunks().contains(where: \.raisedDeck))
    }

    // MARK: When the night asks for the map

    /// After dark with the lights on the map is lent only with a deck in
    /// view; the question is not asked by day or with the lights off.
    func testTheClearNightAsksOnlyWithADeckInView() {
        XCTAssertTrue(Map3DRoadPresentation.wantsNightOverhead(lights: 0.8, sunStrength: 0) { true })
        XCTAssertFalse(Map3DRoadPresentation.wantsNightOverhead(lights: 0.8, sunStrength: 0) { false }, "flat ground: no depth pass")
        var asked = 0
        XCTAssertFalse(Map3DRoadPresentation.wantsNightOverhead(lights: 0.8, sunStrength: 0.3) { asked += 1; return true })
        XCTAssertFalse(Map3DRoadPresentation.wantsNightOverhead(lights: 0, sunStrength: 0) { asked += 1; return true })
        XCTAssertEqual(asked, 0, "by day and with the lights off the chunks are not looked at")
        // Decision 1299's two-argument form still lends it.
        XCTAssertTrue(Map3DRoadPresentation.wantsNightOverhead(lights: 0.8, sunStrength: 0))
    }

    /// A chunk reaches into the square when their ground footprints overlap.
    func testAChunkReachesIntoTheSquare() throws {
        let square = try XCTUnwrap(Map3DSunShadow.region(target: Map3DPoint(1_000, 0, 1_000), distance: 300, sun: Map3DShelter.overhead, size: 1_024))
        let e = square.extent, c = square.centre
        func box(_ x: Float, _ z: Float) -> (Map3DPoint, Map3DPoint) {
            (Map3DPoint(x, -5, z), Map3DPoint(x + Map3DScene.chunkSize, 40, z + Map3DScene.chunkSize))
        }
        let inside = box(c.x - 10, c.z - 10)
        XCTAssertTrue(Map3DRoadPresentation.reaches(square, minimum: inside.0, maximum: inside.1))
        let touching = box(c.x + e, c.z)
        XCTAssertTrue(Map3DRoadPresentation.reaches(square, minimum: touching.0, maximum: touching.1))
        let east = box(c.x + e + 1, c.z)
        XCTAssertFalse(Map3DRoadPresentation.reaches(square, minimum: east.0, maximum: east.1))
        let north = box(c.x, c.z - e - 1 - Map3DScene.chunkSize)
        XCTAssertFalse(Map3DRoadPresentation.reaches(square, minimum: north.0, maximum: north.1))
    }

    /// Rain still asks for the shelter with no deck anywhere: the night's
    /// question only adds to it.
    func testRainStillShelters() {
        let rain = Map3DRain(MapWeather(sky: .typhoon))
        XCTAssertTrue(Map3DSurfaceWeather.wantsShelter(rain: rain, surface: .dry, nightOverhead: false))
        XCTAssertFalse(Map3DSurfaceWeather.wantsShelter(rain: .none, surface: .dry, nightOverhead: false))
        XCTAssertTrue(Map3DSurfaceWeather.wantsShelter(rain: .none, surface: .dry, nightOverhead: true))
    }

    // MARK: Redrawn at once

    /// The map is redrawn at once when it changes hands, or when the
    /// shelter's square jumps half its half side or more; a small step
    /// keeps decision 1295's interval, and the sun's own map is untouched.
    func testTheShelterIsRedrawnAtOnceOnAJump() throws {
        func down(_ x: Float, _ z: Float = 0) throws -> Map3DSunShadow.Region {
            try XCTUnwrap(Map3DSunShadow.region(target: Map3DPoint(x, 0, z), distance: 300, sun: Map3DShelter.overhead, size: 1_024))
        }
        func sun(_ x: Float) throws -> Map3DSunShadow.Region {
            try XCTUnwrap(Map3DSunShadow.region(target: Map3DPoint(x, 0, 0), distance: 300, sun: Map3DPoint(0.4, 0.8, 0.3), size: 1_024))
        }
        let still = try down(0)
        XCTAssertFalse(Map3DShelter.redrawsAtOnce(drawn: still, wanted: still), "a still camera asks nothing")
        let extent = still.extent
        let step = try down(extent * 0.3)
        XCTAssertNotEqual(step.centre, still.centre, "the square moved a grid step")
        XCTAssertFalse(Map3DShelter.redrawsAtOnce(drawn: still, wanted: step), "a small step waits out the interval")
        XCTAssertTrue(Map3DShelter.redrawsAtOnce(drawn: still, wanted: try down(extent * Map3DShelter.jumpShare * 1.6)))
        XCTAssertTrue(Map3DShelter.redrawsAtOnce(drawn: still, wanted: try down(0, -extent * 2)), "any way across")
        // Changing hands, either way.
        XCTAssertTrue(Map3DShelter.redrawsAtOnce(drawn: try sun(0), wanted: still))
        XCTAssertTrue(Map3DShelter.redrawsAtOnce(drawn: still, wanted: try sun(0)))
        // The sun's map keeps its own cadence, however far it moved.
        XCTAssertFalse(Map3DShelter.redrawsAtOnce(drawn: try sun(0), wanted: try sun(extent * 3)))
        // Decision 1295's interval is unchanged.
        XCTAssertEqual(Map3DShelter.redrawInterval(planInterval: Map3DSunShadow.interval, looksDown: true, sunStrength: 0), Map3DSunShadow.loweredInterval)
    }

    /// The Metal view asks the chunks for a deck only through the night's
    /// question, and redraws at once before the interval.
    func testTheViewAsksForADeckAndRedrawsOnAJump() throws {
        let view = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DMetalView.swift"), encoding: .utf8)
        for line in [
            "let nightOverhead = Map3DRoadPresentation.wantsNightOverhead(lights: shown.lights, sunStrength: Map3DSunShadow.strength(shown)) { raisedDeckInShelterView() }",
            "let square = Map3DSunShadow.region(camera: camera, sun: Map3DShelter.overhead, size: plan.size) else { return false }",
            "return chunks.contains { $0.raisedDeck && Map3DRoadPresentation.reaches(square, minimum: $0.minimum, maximum: $0.maximum) }",
            "made.raisedDeck = chunk.raisedDeck",
            "let redrawInterval = Map3DShelter.redrawsAtOnce(drawn: drawn, wanted: wanted)",
        ] {
            XCTAssertTrue(view.contains(line), line)
        }
    }
}
