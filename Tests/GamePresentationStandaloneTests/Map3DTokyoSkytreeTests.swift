import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1928: Tokyo Skytree, the studio's model: as it was passed, its
/// axis where the real one stands, and the shopping town it stands inside
/// of still drawn. Tokyo has no map pack yet (decision 1855), so the scene
/// here is level ground at its place; `Map3DPlacementAuditLandmarksTests`
/// and `Map3DLandmarkGroundTests` read the real one once the map opens.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DTokyoSkytreeTests: XCTestCase {
    private static let skytree = Map3DTokyoSkytree.registration
    /// The real tower's axis (OpenStreetMap way 557938593).
    private static let axis = (latitude: 35.7100443, longitude: 139.8107108)

    func testTheModelIsTheStudios() throws {
        XCTAssertEqual(Self.skytree.map, OverseasMap.tokyo.packFolder)
        XCTAssertEqual(Self.skytree.sink, 0.25)
        for (full, triangles) in [(true, 4_494), (false, 1_784)] {
            let model = Self.skytree.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let top = try XCTUnwrap(model.vertices.map(\.z).max())
            XCTAssertEqual(top - Self.skytree.sink, 634, accuracy: 0.001, "634 m over the ground")

            // Its windows, lit after dark: upright panes in the hall, on the
            // Tembo Deck and round the Tembo Galleria; none between them.
            // Decision 2242: the decks and the antenna are floodlit, the
            // white lattice is not.
            let glass = model.vertices.filter { ![LandmarkMesh.plain, Map3DVertex.floodlit].contains($0.layer) }
            let floodlit = Set(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
            XCTAssertEqual(floodlit, [Map3DPalette.officeWalls[1], Map3DPalette.concreteWalls[2], Map3DPalette.steel], "\(full)")
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.01 })
            let floors: [ClosedRange<Float>] = [0...7, 340...358, 444...459]
            for floor in floors { XCTAssertTrue(glass.contains { floor.contains($0.z) }, "\(full): glass at \(floor) m") }
            XCTAssertTrue(glass.allSatisfy { v in floors.contains { $0.contains(v.z) } }, "\(full): glass elsewhere")
        }
    }

    /// `glb_to_swift.py --centre` puts the middle of the tower's box, not
    /// its axis, at the model's origin, and the registration is moved by as
    /// much: the antenna stands on the real axis to the centimetre.
    func testItsAxisIsWhereTheRealOneIs() throws {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        // A world laid over the tower, and one over the middle of the whole
        // Tokyo map (tools/tokyo-map/tokyo_region.json): a metre of the
        // world is a metre of the Earth at its anchor's latitude.
        for anchor in [Self.axis, (latitude: 35.577, longitude: 139.7)] {
            let frame = RealWorldFrame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: anchor.latitude, longitudeDegrees: anchor.longitude)),
                                       bounds: GameWorld.newGameBounds)
            let origin = frame.worldPosition(latitude: Self.skytree.latitude, longitude: Self.skytree.longitude)
            let real = frame.worldPosition(latitude: Self.axis.latitude, longitude: Self.axis.longitude)
            for full in [true, false] {
                let antenna = Self.skytree.model(full: full).vertices.filter { $0.z > 600 }
                let xs = antenna.map(\.x), ys = antenna.map(\.y)
                let east = (origin.x - real.x) / metre + Double(try XCTUnwrap(xs.min()) + XCTUnwrap(xs.max())) / 2
                let north = (real.y - origin.y) / metre + Double(try XCTUnwrap(ys.min()) + XCTUnwrap(ys.max())) / 2
                print("DECISION-1928 anchor \(anchor.latitude), full \(full): axis \(east) m east, \(north) m north of the real one")
                XCTAssertLessThanOrEqual(hypot(east, north), 0.01, "\(anchor), \(full)")
            }
        }
    }

    /// Tokyo Solamachi is one outline with the tower inside it and no hole:
    /// the rule that a landmark's own building is not drawn again took the
    /// whole of it. It is drawn as it is with no tower, near and far, and
    /// so is its podium; the tower's own outline is not.
    func testTheShoppingTownRoundItStays() throws {
        var (stood, frame) = try Self.scene()
        let (bare, _) = try Self.scene()
        XCTAssertTrue(stood.addHongKongLandmarks(frame: frame).contains(Self.skytree.id))
        func building(_ ring: [(Double, Double)], storeys: Int) -> Map3DFootprints.Building {
            Map3DFootprints.Building(storeys: storeys, storeysFrom: .tags, use: 3,
                                     rings: [ring.map { frame.worldPosition(latitude: $0.0, longitude: $0.1) }])
        }
        let own = building(Self.towerOutline, storeys: 3)
        let town = building(Self.solamachi, storeys: 4), podium = building(Self.podium, storeys: 5)

        // The measure: the rule alone would leave the town out.
        let ring = town.rings[0].map { stood.point(x: $0.x, y: $0.y, height: 0) }
        let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
        XCTAssertTrue(stood.underLandmark(middle) || stood.underLandmark(outline: ring))

        func triangles(_ builder: Map3DScene.Builder, _ target: Map3DScene.Builder.Target, _ building: Map3DFootprints.Building) -> Int {
            var builder = builder
            builder.target = target
            func count() -> Int { (target == .near ? builder.nearMeshes : builder.farMeshes).values.reduce(0) { $0 + $1.triangleCount } }
            let before = count()
            builder.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            return count() - before
        }
        for target in [Map3DScene.Builder.Target.near, .far] {
            for (name, building) in [("the town", town), ("its podium", podium)] {
                let drawn = triangles(stood, target, building)
                XCTAssertGreaterThan(drawn, 0, "\(target): \(name)")
                XCTAssertEqual(drawn, triangles(bare, target, building), "\(target): \(name) as with no tower")
            }
            XCTAssertGreaterThan(triangles(bare, target, own), 0, "the measure")
            XCTAssertEqual(triangles(stood, target, own), 0, "\(target): the tower's own outline")
        }
        // Only by asking for it: without, the rule takes the town.
        XCTAssertEqual(Self.skytree.keeps.count, 1)
        stood.state.landmarks.keptSpots = []
        for target in [Map3DScene.Builder.Target.near, .far] { XCTAssertEqual(triangles(stood, target, town), 0, "\(target): the measure") }
    }

    /// A scene 600 m a side round the tower, on level ground.
    private static func scene() throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: axis.latitude, longitudeDegrees: axis.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: axis.latitude, longitude: axis.longitude), half = 300 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        return (Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world), frame)
    }

    // © OpenStreetMap contributors, ODbL 1.0, read 2026-12-23: way
    // 557938593, relation 7967788 (way 158806760) and way 362351420.
    private static let towerOutline: [(Double, Double)] = [
        (35.7103802, 139.8106636), (35.7098409, 139.8103704), (35.7099119, 139.8110983),
    ]
    private static let solamachi: [(Double, Double)] = [
        (35.7108230, 139.8127263), (35.7106940, 139.8128153), (35.7106585, 139.8128390), (35.7105846, 139.8128914), (35.7104510, 139.8129811),
        (35.7103616, 139.8130423), (35.7103636, 139.8130799), (35.7101426, 139.8131018), (35.7100501, 139.8130807), (35.7099928, 139.8129974),
        (35.7099533, 139.8128305), (35.7098724, 139.8117651), (35.7099540, 139.8116929), (35.7100032, 139.8115782), (35.7099980, 139.8114674),
        (35.7099483, 139.8113761), (35.7098111, 139.8111244), (35.7097635, 139.8110908), (35.7096960, 139.8104156), (35.7097285, 139.8103757),
        (35.7096431, 139.8094127), (35.7096470, 139.8093139), (35.7096725, 139.8092127), (35.7096814, 139.8091773), (35.7097976, 139.8091649),
        (35.7098196, 139.8091625), (35.7097885, 139.8087813), (35.7098034, 139.8087544), (35.7101882, 139.8087156), (35.7102185, 139.8090352),
        (35.7102530, 139.8090404), (35.7102718, 139.8090509), (35.7102906, 139.8090711), (35.7103063, 139.8091103), (35.7103241, 139.8091795),
        (35.7103570, 139.8095439), (35.7103672, 139.8096541), (35.7103874, 139.8096536), (35.7103906, 139.8096890), (35.7104241, 139.8096859),
        (35.7104343, 139.8097959), (35.7106182, 139.8117707), (35.7106471, 139.8117658),
    ]
    private static let podium: [(Double, Double)] = [
        (35.7100724, 139.8087413), (35.7097997, 139.8087673), (35.7098377, 139.8091746), (35.7098289, 139.8091756), (35.7097913, 139.8091801),
        (35.7096928, 139.8091940), (35.7096976, 139.8092462), (35.7096810, 139.8092486), (35.7096854, 139.8092960), (35.7096696, 139.8092982),
        (35.7096788, 139.8093971), (35.7096620, 139.8093995), (35.7097162, 139.8099824), (35.7097662, 139.8100077), (35.7097905, 139.8102681),
        (35.7097972, 139.8103402), (35.7097510, 139.8103824), (35.7097070, 139.8104225), (35.7097717, 139.8110882), (35.7100658, 139.8112443),
        (35.7101466, 139.8111700), (35.7104486, 139.8108923), (35.7104046, 139.8104191), (35.7103206, 139.8103741), (35.7102469, 139.8096074),
        (35.7101870, 139.8096176), (35.7101808, 139.8095625), (35.7102069, 139.8095455), (35.7101415, 139.8093666), (35.7101326, 139.8092462),
        (35.7101006, 139.8092501), (35.7100945, 139.8091494), (35.7101102, 139.8091472), (35.7100745, 139.8087637),
    ]
}
