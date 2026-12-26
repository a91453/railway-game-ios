import Foundation
import XCTest
@testable import GamePresentation

/// Decision 2245: the local studio's cars of the Taipei Metro's C381, with
/// doors that open.
final class Map3DC381Tests: XCTestCase {
    typealias Unit = Map3DC381.Unit

    /// The cars as built, the front cab, T and M; the rear cab is the front
    /// one turned round.
    private static let built: [(unit: Unit, mesh: String)] = [(.dm, "c381-cab"), (.t, "c381-car"), (.m, "c381-centre")]

    /// Each car is the studio's whole mesh, none of its triangles lost on
    /// the way in (its report's count), the far car under 45% of the near
    /// one and in the very same outline.
    func testEveryCarKeepsTheStudiosTriangles() {
        let triangles: [Unit: (Int, Int)] = [.dm: (5_470, 2_358), .t: (3_568, 1_556), .m: (3_604, 1_568), .rear: (5_470, 2_358)]
        for unit in Unit.allCases {
            let near = Map3DC381.model(unit), far = Map3DC381.model(unit, far: true)
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
        }
    }

    /// The cars keep to the space they have in tunnels and on viaducts: no
    /// wider (3.262 m) and no higher (3.713 m) than the cars they replace,
    /// and as long as their place in the train, so they meet the next car's
    /// coupling face and do not reach into it.
    func testTheCarsStayInsideTheOldOnesRoom() {
        for (index, unit) in Map3DC381.arrangement.enumerated() {
            let car = Map3DC381.model(unit), half = Map3DC381.lengths[index] / 2
            XCTAssertEqual(car.minimum.z, 0, accuracy: 0.001, "\(unit.rawValue) stands on the rail")
            XCTAssertEqual(car.maximum.z, 3.585, accuracy: 0.001, unit.rawValue)
            XCTAssertEqual(car.maximum.y, 1.600, accuracy: 0.001, unit.rawValue)
            XCTAssertEqual(car.minimum.y, -1.600, accuracy: 0.001, unit.rawValue)
            XCTAssertLessThanOrEqual(car.maximum.x, half + 0.001, unit.rawValue)
            XCTAssertGreaterThanOrEqual(car.minimum.x, -half - 0.001, unit.rawValue)
        }
    }

    /// The six cars together within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so half of each for six).
    func testTheSixCarsStayWithinATrainsBudget() {
        for (far, triangles) in [(false, 25_284), (true, 10_964)] {
            let train = Map3DC381.arrangement.reduce(0) { $0 + Map3DC381.model($1, far: far).triangleCount }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 60_000 : 120_000, "far=\(far)")
        }
    }

    /// By day both glasses are glass, the saloon's and the cab's, and
    /// nothing else is: read from the mesh's own palette indices, for the
    /// two have one colour. In the cab car the cab's lies ahead of where the
    /// cab begins at night, the saloon's behind it.
    func testBothGlassesAreGlassByDay() throws {
        let from = Map3DC381.lengths[0] / 2 - Map3DC381.cabReach
        for (unit, mesh) in Self.built {
            for far in [false, true] {
                let model = Map3DC381.model(unit, far: far)
                let slots = try Self.slots(of: mesh + (far ? "-far" : ""), triangles: model.triangleCount)
                for (triangle, slot) in slots.enumerated() {
                    let corners = model.vertices[3 * triangle ..< 3 * triangle + 3], face = corners.first!
                    let saloon = slot == Map3DC381.glassIndex, cab = slot == Map3DC381.cabGlassIndex
                    XCTAssertEqual(face.layer == Map3DVertex.trainGlass,
                                   (saloon || cab) && face.nz >= Map3DTrainMaterial.lowestNormal, "\(model.name) triangle \(triangle)")
                    guard unit == .dm, saloon || cab else { continue }
                    XCTAssertTrue(corners.allSatisfy { cab == ($0.x > from) }, "\(model.name) triangle \(triangle)")
                }
                XCTAssertTrue(slots.contains(Map3DC381.glassIndex), model.name)
                XCTAssertEqual(slots.contains(Map3DC381.cabGlassIndex), unit == .dm, model.name)
            }
        }
    }

    /// At night the saloon's and the doors' windows are lit, as many faces
    /// as the studio's night view has; the front and the crew windows,
    /// glass by day, are dark.
    func testTheCabIsDarkAtNight() throws {
        for role in ["head", "tail"] {
            for key in ["metroC381", "metroC381Far"] {
                XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-\(role)"), 2.30)
            }
        }
        for far in [false, true] {
            let models = Map3DTrainSet.metroC381(far: far).models()
            XCTAssertEqual(Set(models.map(Self.role)), ["head", "car", "centre", "tail"])
            for model in models {
                let role = Self.role(model), end = role == "head" || role == "tail"
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                XCTAssertEqual(panes.count / 3, end ? (far ? 60 : 236) : (far ? 64 : 256), "\(model.name): the lit faces")
                XCTAssertEqual(panes.filter { $0.y > 0 }.count, panes.filter { $0.y < 0 }.count, "\(model.name): the same on both sides")
                guard end else { continue }
                let way: Float = role == "head" ? 1 : -1
                XCTAssertTrue(panes.allSatisfy { $0.x * way < 9.0 }, "\(model.name): the cab dark")
                let crew = model.vertices.filter { $0.layer == Map3DVertex.trainGlass && $0.x * way > 9.555 && abs($0.y) > 1.3 }
                XCTAssertEqual(Set(crew.map { $0.y > 0 }), [true, false], "\(model.name): crew windows, glass by day, on both sides")
            }
        }
    }

    /// Both ends have white and red lenses: the front of a running train
    /// lights its white ones, the back its red ones, the same on both sides.
    func testEachEndLightsItsOwnLamps() throws {
        for far in [false, true] {
            for model in Map3DTrainSet.metroC381(far: far).models() {
                let lit = model.vertices.filter { $0.layer == Map3DVertex.glowing }
                switch Self.role(model) {
                case "head":
                    XCTAssertEqual(lit.count / 3, far ? 24 : 40, model.name)
                    XCTAssertTrue(lit.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 11 }, model.name)
                case "tail":
                    XCTAssertEqual(lit.count / 3, far ? 12 : 20, model.name)
                    XCTAssertTrue(lit.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -11 }, model.name)
                default:
                    XCTAssertTrue(lit.isEmpty, model.name)
                }
                XCTAssertEqual(lit.filter { $0.y > 0 }.count, lit.filter { $0.y < 0 }.count, model.name)
            }
        }
    }

    /// Four pairs of doors a side, right side first, 5.6 m apart, each its
    /// own triangles and none of the car's other faces in its frame; the
    /// back car's turned round with it.
    func testFourPairsOfDoorsASide() throws {
        for (unit, mesh) in Self.built {
            let model = Map3DC381.model(unit)
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[mesh], mesh)
            XCTAssertEqual(doors.map(\.side), [-1, -1, -1, -1, 1, 1, 1, 1], mesh)
            XCTAssertFalse(doors.contains(where: \.crew), mesh)
            for side in [doors.prefix(4), doors.suffix(4)] {
                for (one, next) in zip(side, side.dropFirst()) {
                    XCTAssertEqual(next.x.lowerBound - one.x.lowerBound, 5.6, accuracy: 0.001, mesh)
                }
            }
            for door in doors {
                let range = door.triangles(side: door.side)
                XCTAssertEqual(range.count, 136, mesh)
                let framed = (0..<model.triangleCount).filter { triangle in
                    model.vertices[3 * triangle ..< 3 * triangle + 3].allSatisfy { door.contains($0.position) }
                }
                XCTAssertEqual(framed, Array(range), "\(mesh) side \(door.side)")
            }
        }
        let table = Map3DTrainDoors.definitions
        let head = try XCTUnwrap(table["set-metroC381-head"]), tail = try XCTUnwrap(table["set-metroC381-tail"])
        XCTAssertEqual(tail.map(\.x), head.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), head.map { -$0.side })
    }

    /// Every door opens as two leaves, sliding apart 0.756 m each. Pushed
    /// out as the game does, a leaf clears the wall beside it: its window,
    /// set into the leaf, lies outside the wall's face.
    func testTheDoorsOpenOutsideTheWall() throws {
        let pack = Map3DModelPack.standard.withoutVertices()
        for role in ["head", "car", "centre", "tail"] {
            let name = "set-metroC381-\(role)"
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 16, name)
            XCTAssertEqual(leaves.filter { $0.side == .left }.count, 8, name)
            for leaf in leaves {
                XCTAssertEqual(abs(leaf.travel), 0.756, accuracy: 0.0005, name)
                XCTAssertFalse(leaf.windows.isEmpty, "\(name): the leaf's window is lit and slides with it")
            }
        }
        for (unit, mesh) in Self.built {
            let model = Map3DC381.model(unit)
            for door in try XCTUnwrap(Map3DTrainDoorTable.doors[mesh], mesh) {
                let panes = door.triangles(side: door.side).flatMap { model.vertices[3 * $0 ..< 3 * $0 + 3] }
                    .filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertFalse(panes.isEmpty, mesh)
                // The wall's outer face is 1.520 m from the middle; the
                // game pushes an opening leaf out 18 mm.
                XCTAssertTrue(panes.allSatisfy { $0.y * Float(door.side) + 0.018 > 1.520 }, mesh)
            }
        }
    }

    /// A set's model's place in it: the last part of its name.
    private static func role(_ model: Map3DModelPack.Model) -> String {
        String(model.name.split(separator: "-").last!)
    }

    /// Each triangle's palette index in the encoded mesh `name`: the byte
    /// after its three corners (`glb_to_swift.py`).
    private static func slots(of name: String, triangles: Int) throws -> [Int] {
        let text = try XCTUnwrap(Map3DC381.encoded[name], name)
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters), name))
        let faces = 2 + (Int(bytes[0]) + Int(bytes[1]) * 256) * 6 + 2
        XCTAssertEqual(bytes.count, faces + triangles * 7, "\(name): no triangle lost")
        return stride(from: faces + 6, to: bytes.count, by: 7).map { Int(bytes[$0]) }
    }
}
