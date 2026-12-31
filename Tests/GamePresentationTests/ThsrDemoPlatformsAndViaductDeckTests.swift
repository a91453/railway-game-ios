import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Regression tests for 0.6.0 (156) THSR visual fixes:
/// 1. HighSpeedDemo Taichung matches bought THSR (decision 1060: six tracks,
///    two island platforms between inner and outer loops, no platform beside
///    the two center through tracks).
/// 2. Overlapping viaduct decks at Y-junctions / turnouts receive distinct
///    layers (no coplanar Z-fighting) while continuous runs keep one layer,
///    and diverging branches suppress inner parapets.
final class ThsrDemoPlatformsAndViaductDeckTests: XCTestCase {
    func testHighSpeedDemoTaichungHasTwoIslandsAndSixTracks() throws {
        let world = try HighSpeedDemoTests.opened.get()
        let taichung = try XCTUnwrap(world.stations.first { $0.name == "Taichung" || $0.name == "台中" })
        XCTAssertEqual(world.network.platforms(of: taichung.id).count, 6)

        let snapshot = world.railwaySnapshot()
        let frame = Map3DScene.frame(world: world, focus: (x: Double(taichung.location.x), y: Double(taichung.location.y)))
        var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
        // Decision 2244: the map draws the studio's platforms at Taichung;
        // these are the game's own, as without its model.
        builder.addPlatforms(snapshot, suppressed: [:])

        let laid = builder.state.platforms.laidPlatforms.filter { $0.station == taichung.id }
        let shape = laid.map { "\($0.island ? "island" : "side") \($0.width)" }
        // Two islands laid as four halves (one from each of the four loop tracks), no side platforms.
        XCTAssertEqual(laid.filter(\.island).count, 4, "Taichung demo two islands: \(shape)")
        XCTAssertEqual(laid.filter { !$0.island }.count, 0, "Taichung demo no side platform: \(shape)")
        for half in laid {
            XCTAssertGreaterThanOrEqual(half.width, 3, "Taichung demo island half \(half.width) m")
        }

        // Four-track intermediate station (Hsinchu) still draws two outer side platforms and none on through tracks.
        // Decision 2446: the map draws the studio's platforms at Hsinchu too;
        // these are the game's own, as without its model.
        let hsinchu = try XCTUnwrap(world.stations.first { $0.name == "Hsinchu" || $0.name == "新竹" })
        let hsinchuFrame = Map3DScene.frame(world: world, focus: (x: Double(hsinchu.location.x), y: Double(hsinchu.location.y)))
        var hsinchuBuilder = Map3DScene.Builder(originX: hsinchuFrame.originX, originY: hsinchuFrame.originY, region: hsinchuFrame.region, world: world)
        hsinchuBuilder.addPlatforms(snapshot, suppressed: [:])
        let hsinchuLaid = hsinchuBuilder.state.platforms.laidPlatforms.filter { $0.station == hsinchu.id }
        XCTAssertEqual(hsinchuLaid.filter(\.island).count, 0)
        XCTAssertEqual(hsinchuLaid.filter { !$0.island && $0.width >= 3 }.count, 2)
    }

    func testDivergingViaductDecksDoNotShareCoplanarTopHeight() {
        let railY: Float = 12 + Map3DScene.railLift
        let main1 = stride(from: Float(0), through: 96, by: 16).map { Map3DPoint($0, railY, 0) }
        let main2 = stride(from: Float(96), through: 192, by: 16).map { Map3DPoint($0, railY, 0) }
        // Diverging turnout branch leaving main1 at x = 0 and separating to z = 6 m at x = 96.
        let branch = stride(from: Float(0), through: 96, by: 16).map { x -> Map3DPoint in
            let t = x / 96
            let z = 6 * t * t * (3 - 2 * t)
            return Map3DPoint(x, railY, z)
        }

        // 1. Layer assignment: overlapping branch gets a distinct layer; continuation keeps layer 0.
        var viaducts = Map3DViaducts()
        let grounds = Array(repeating: Float(0), count: main1.count)
        viaducts.add(main1, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)
        viaducts.add(branch, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)
        viaducts.add(main2, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)
        let layers = viaducts.deckLayers(cells: viaducts.segmentCells())
        XCTAssertEqual(layers.count, 3)
        XCTAssertNotEqual(layers[0], layers[1], "diverging branch must not share deck layer with main track")
        XCTAssertEqual(layers[2], layers[0], "end-to-end continuation must inherit the same deck layer")

        // 2. Rendered viaduct meshes have two distinct deck top heights, both below the rails.
        let world = GameWorld.newGame()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.addTrackPiece(main1, kind: .viaduct, viaduct: .highSpeed)
        builder.addTrackPiece(branch, kind: .viaduct, viaduct: .highSpeed)
        let mesh = builder.chunks().reduce(into: Map3DMesh()) { $0.append($1.mesh) }

        let baseDeckY = railY - Map3DScene.Builder.bedDrop
        let droppedDeckY = baseDeckY - Map3DViaducts.deckLayerStep
        let hasBaseDeck = mesh.vertices.contains { $0.ny > 0.9 && abs($0.y - baseDeckY) < 0.002 }
        let hasDroppedDeck = mesh.vertices.contains { $0.ny > 0.9 && abs($0.y - droppedDeckY) < 0.002 }
        XCTAssertTrue(hasBaseDeck, "main deck top at base height \(baseDeckY)")
        XCTAssertTrue(hasDroppedDeck, "diverging branch deck top lowered by \(Map3DViaducts.deckLayerStep) m to \(droppedDeckY)")
        XCTAssertLessThan(baseDeckY, railY - 0.2, "deck remains well below rails")
    }

    func testDivergingViaductBranchSuppressesInnerParapet() {
        let railY: Float = 12 + Map3DScene.railLift
        let main1 = stride(from: Float(0), through: 64, by: 16).map { Map3DPoint($0, railY, 0) }
        let main2 = stride(from: Float(64), through: 128, by: 16).map { Map3DPoint($0, railY, 0) }
        // Branch running 1.0 m to the +z side of main1 (within the 0.25..2.0 m turnout nose zone).
        let branch = stride(from: Float(0), through: 64, by: 16).map { Map3DPoint($0, railY, 1.0) }

        var viaducts = Map3DViaducts()
        let grounds = Array(repeating: Float(0), count: main1.count)
        viaducts.add(main1, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)
        viaducts.add(branch, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)
        viaducts.add(main2, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)
        let cells = viaducts.segmentCells()

        let forward = Map3DPoint(1, 0, 0)
        let across = Map3DPoint(0, 0, 1)
        // Midpoint of main1's second segment sees the diverging branch at +1.0 m.
        let nearBranch = Map3DViaducts.neighbour(of: Map3DPoint(24, railY, 0), along: forward, across: across,
                                                 side: 1, skipping: 0, in: viaducts.pieces, cells: cells)
        XCTAssertNotNil(nearBranch, "diverging branch 1.0 m aside must be detected to suppress inner parapet")

        // End-to-end continuation (main2) must NOT be treated as a lateral neighbour of main1 on the -z side.
        let nearOuter = Map3DViaducts.neighbour(of: Map3DPoint(56, railY, 0), along: forward, across: across,
                                                side: -1, skipping: 0, in: viaducts.pieces, cells: cells)
        XCTAssertNil(nearOuter, "end-to-end continuation must not suppress outer parapet")
    }
}
