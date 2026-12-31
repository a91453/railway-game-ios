@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2054: the colours a landmark keeps out of the model look
/// (``Map3DLook``) are kept in the one chunk it stands in, not in the whole
/// scene: a street in another chunk that uses the same colour looks the
/// same whether the landmark was built with it or not, so a chunk built
/// again alone is the chunk the whole scene had.
final class Map3DLandmarkColoursTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    private func scene(_ latitude: Double, _ longitude: Double) throws -> (builder: Builder, frame: RealWorldFrame) {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        return (Builder(originX: originX, originY: originY, region: region, world: world, heights: nil), try XCTUnwrap(RealWorldFrame(world: world)))
    }

    /// Taichung Prefectural Hall's window frames and slate are the colours
    /// of the shops' signs and awnings (decision 2000): those of the
    /// streets in other chunks are drawn as without the hall, in every
    /// mesh, and the hall keeps its own.
    func testAStreetInAnotherChunkIsDrawnAsWithoutTheLandmark() throws {
        let hall = Map3DTaichungPrefecturalHall.registration
        let shared = [Map3DPalette.signBracket, Map3DPalette.slateRoofTile]
        XCTAssertTrue(Set(shared).isSubset(of: Set(hall.palette)), "the measure: colours the hall and the shops share")
        let (plain, frame) = try scene(hall.latitude, hall.longitude)
        // As the builder places it: the middle of the map is a chunk's
        // corner, so its rounding picks the chunk.
        let at = frame.worldPosition(latitude: hall.latitude, longitude: hall.longitude)
        let middle = plain.point(x: at.x, y: at.y, height: 0), home = plain.key(of: middle)

        /// Shop colours in the hall's chunk and the two west of it (Taichung
        /// Station, decision 2293, stands in the one east of it).
        func chunks(withHall: Bool) -> [Map3DScene.Chunk] {
            var builder = plain
            if withHall { XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(hall.id)) }
            for target in [Builder.Target.near, .far, .close, .standIn, .facade] {
                builder.target = target
                for west in 0...2 {
                    let at = middle + Map3DPoint(-Float(west) * Map3DScene.chunkSize, 0, 0)
                    for colour in shared {
                        builder.mesh(at: at) {
                            $0.addBox(base: at, forward: Map3DPoint(1, 0, 0), length: 4, width: 4, height: 3, top: colour, side: colour)
                        }
                    }
                }
            }
            return builder.takeChunks()
        }
        let with = chunks(withHall: true), without = chunks(withHall: false)
        func chunk(_ chunks: [Map3DScene.Chunk], _ west: Int) throws -> Map3DScene.Chunk {
            try XCTUnwrap(chunks.first { $0.column == home.column - west && $0.row == home.row })
        }
        for west in 1...2 {
            let a = try chunk(with, west), b = try chunk(without, west)
            for (name, mesh) in [("mesh", \Map3DScene.Chunk.mesh), ("far", \.far), ("close", \.close), ("standIn", \.standIn), ("facade", \.facade)] {
                XCTAssertFalse(b[keyPath: mesh].vertices.isEmpty, name)
                XCTAssertEqual(a[keyPath: mesh].vertices, b[keyPath: mesh].vertices, "\(name), \(west) west")
                XCTAssertTrue(Set(b[keyPath: mesh].vertices.map(\.color)).isDisjoint(with: shared), "the measure: the look changes them, \(name)")
            }
        }
        let own = try chunk(with, 0)
        for mesh in [own.mesh, own.far] { XCTAssertTrue(Set(shared).isSubset(of: Set(mesh.vertices.map(\.color)))) }
    }

    /// However a landmark is laid, none of its colours are kept in the
    /// whole scene, where the stations read them too, and all are in the
    /// chunk it stands in.
    func testNoLandmarkKeepsItsColoursInTheWholeScene() throws {
        func check(_ name: String, _ latitude: Double, _ longitude: Double, colours: Set<UInt32>, _ lay: (inout Builder, RealWorldFrame) -> Bool) throws {
            var (builder, frame) = try scene(latitude, longitude)
            XCTAssertTrue(lay(&builder, frame), "\(name) stands")
            XCTAssertEqual(builder.keptColours, [], name)
            XCTAssertTrue(builder.state.landmarks.keptColours.values.contains { colours.isSubset(of: $0) }, name)
            XCTAssertEqual(builder.keptColours(in: Map3DScene.ChunkKey(column: 100, row: 100)), [], name)
        }
        func colours(_ model: LandmarkMesh) -> Set<UInt32> { Set(model.vertices.map(\.color)) }

        let hall = Map3DTaichungPrefecturalHall.registration
        try check("registered", hall.latitude, hall.longitude, colours: colours(hall.model(full: true))) {
            $0.addHongKongLandmarks(frame: $1).contains(hall.id)
        }
        let tower = Map3DTaipeiLandmark.shinKongLifeTower
        try check("Taipei's", tower.latitude, tower.longitude, colours: colours(tower.model(full: true))) {
            $0.addTaipeiLandmarks(frame: $1)[tower] != nil
        }
        // The parked locomotives with it (decision 581).
        let roundhouse = Map3DChanghuaRoundhouse.registration
        try check("with its locomotives", roundhouse.latitude, roundhouse.longitude,
                  colours: colours(roundhouse.model(full: true)).union(colours(Map3DRoundhouseStock.model(full: true)))) {
            $0.addHongKongLandmarks(frame: $1)
            $0.addRoundhouseStock(frame: $1)
            return $0.state.landmarks.placedGround[roundhouse.id] != nil
        }
        // A pier has its timber ramp too, the pavilion its stone base.
        for landmark in Map3DSunMoonLandmark.all where landmark.model != .boat {
            let ground: Set<UInt32> = landmark.model == .pier ? [Map3DPalette.timber] : landmark.base == nil ? [] : [Map3DPalette.stone, Map3DPalette.granite]
            try check(landmark.name, landmark.latitude, landmark.longitude, colours: colours(landmark.model.mesh(full: true)).union(ground)) {
                $0.addSunMoonLandmarks(frame: $1).contains(landmark.name)
            }
        }
        let bridge = Map3DTrussBridge.xiluo
        try check("a truss bridge", bridge.line.latitude, bridge.line.longitude, colours: colours(bridge.model("tw-xiluo-span", full: true))) {
            $0.addTrussBridges(frame: $1) > 0
        }
    }
}
