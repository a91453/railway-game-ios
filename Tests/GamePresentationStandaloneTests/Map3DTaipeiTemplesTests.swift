import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decisions 725 & 1085: the ten Taipei temples and church from the city's
/// religious buildings' 3D models, now individual registered landmarks
/// (decision 895), in the game's softened temple palette.
final class Map3DTaipeiTemplesTests: XCTestCase {
    /// The colours `tools/tpe-temples/recipes.mjs` paints the parts in,
    /// lightened toward decision 720's paving with their colour kept
    /// (`soften`; `palette()` in build.mjs prints them).
    static let palette: Set<UInt32> = Set([0x595453, 0x827470, 0x8EB6A3, 0x9AB8A5, 0x9E5846, 0x9E7A70, 0xA5867C, 0xAAB0B8, 0xB56A4C,
                                           0xC67868, 0xC8C4BD, 0xC9C4BB, 0xD2A695, 0xD37566, 0xDB9E7F, 0xE3DCCF, 0xE5C581, 0xE6A499,
                                           0xEDE6DC].map(Map3DColor.rgb))

    /// All ten are registered in `Map3DLandmarkRegistry`, decode near and far,
    /// stand on z = 0, and use only the softened Taipei temple palette.
    func testEachTempleIsRegisteredInTheGamesColours() {
        XCTAssertEqual(Map3DTaipeiTemples.registrations.count, 10)
        for landmark in Map3DTaipeiTemples.registrations {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, landmark.id, landmark.id)
            XCTAssertEqual(landmark.map, "taiwan", landmark.id)
            let near = landmark.model(full: true), far = landmark.model(full: false)
            XCTAssertGreaterThan(near.indices.count / 3, 500, landmark.id)
            // Decision 1921: 4,500 until the studio's Longshan Temple
            // (4,798), made to its brief's 4,800.
            XCTAssertLessThanOrEqual(near.indices.count / 3, 4_800, landmark.id)
            XCTAssertGreaterThan(far.indices.count / 3, 150, landmark.id)
            XCTAssertLessThanOrEqual(far.indices.count * 2, near.indices.count + 3, landmark.id)
            let zs = near.vertices.map(\.z)
            XCTAssertEqual(zs.min() ?? .nan, 0, accuracy: 0.01, "\(landmark.id): its ground at 0")
            // Decision 1935: over the ground at its middle, not over the foot
            // of a retaining wall down the hillside (Zhinan Temple's).
            let tall = (zs.max() ?? 0) - landmark.sink
            XCTAssertTrue((8...35).contains(tall), "\(landmark.id): \(tall) m tall")
            XCTAssertLessThan(max(landmark.size.x, landmark.size.y), 100, landmark.id)
            // Decision 1924: the studio's church has a window, stone, slate
            // and door colour of its own from the game's palette.
            let church = [Map3DPalette.paneSky, Map3DPalette.limestoneWarm, Map3DPalette.slateRoofTile, Map3DPalette.trunk]
            let palette = landmark.id == "tpe-church-jinan" ? Self.palette.union(church) : Self.palette
            let colours = Set(near.vertices.map(\.color))
            XCTAssertTrue(colours.isSubset(of: palette), "\(landmark.id): \(colours.subtracting(palette))")
        }
    }

    /// A new game at Longshan Temple stands it via the landmark registry,
    /// near and far, its colours kept, and the kit's temple (decision 331)
    /// finds no room on its ground.
    func testTheSceneStandsThemAndNoKitTempleOnThem() throws {
        let longshan = Map3DLongshanTemple.registration
        let world = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: longshan.latitude, longitudeDegrees: longshan.longitude)!)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains(longshan.id))
        let near = builder.nearMeshes.values.reduce(0) { $0 + $1.indices.count / 3 }
        XCTAssertGreaterThanOrEqual(near, longshan.model(full: true).indices.count / 3)
        XCTAssertGreaterThan(builder.farMeshes.values.reduce(0) { $0 + $1.indices.count / 3 }, 0)
        XCTAssertTrue(builder.state.landmarks.keptColours.values.contains { Set(longshan.palette).isSubset(of: $0) })
        let temples = RealTemples(temples: [.init(latitude: longshan.latitude, longitude: longshan.longitude, size: .large)])
        XCTAssertTrue(builder.addTemples(temples, frame: frame, clearOf: []).isEmpty)
    }

    /// Decisions 1085 & 1086: all 10 Taipei temples and church (20 near and
    /// far meshes) keep zero edges wound against their neighbours.
    func testEveryConvertedTaipeiTempleMeshIsWoundConsistently() {
        XCTAssertEqual(Map3DTaipeiTemples.registrations.count, 10)
        for landmark in Map3DTaipeiTemples.registrations {
            for (suffix, full) in [("", true), ("-far", false)] {
                let model = landmark.model(full: full)
                let triangles = stride(from: 0, to: model.indices.count, by: 3).map { start in
                    (0..<3).map { model.vertices[Int(model.indices[start + $0])].position }
                }
                let mesh = Map3DBundledModelFilesTests.Mesh(fileTriangles: triangles.count, triangles: triangles)
                XCTAssertGreaterThan(mesh.triangles.count, 0, "\(landmark.id)\(suffix)")
                XCTAssertEqual(mesh.edgesWoundAlike, 0, "\(landmark.id)\(suffix): triangles wound against their neighbours")
            }
        }
    }
}
