@testable import GamePresentation
import Foundation
import XCTest

/// Decision 2228: the Kintetsu 80000 series "Hinotori", its four cars made
/// again near and far with a smooth nose. `Map3DKansaiModelsTests` checks
/// their size, gauge, lamps' places and formation with the other Kansai
/// trains, `Map3DTrainDoorsTests` how their doors open; this file what the
/// new cars add.
final class Map3DKintetsu80000Tests: XCTestCase {
    typealias Unit = Map3DKintetsu80000.Unit

    /// Each car is the studio's whole mesh, none of its triangles lost on
    /// the way in (its report's count), the far car under 45% of the near
    /// one and in the very same outline.
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Unit: (Int, Int)] = [.cab: (10_196, 4_016), .middle: (3_692, 1_340),
                                             .middlePantograph: (4_104, 1_436), .middlePantographFront: (4_104, 1_436)]
        let heights: [Unit: Float] = [.cab: 4.135, .middle: 4.12, .middlePantograph: 4.87, .middlePantographFront: 4.87]
        for unit in Unit.allCases {
            let near = try XCTUnwrap(Map3DKintetsu80000.model(unit)), far = try XCTUnwrap(Map3DKintetsu80000.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
            XCTAssertEqual(near.length, unit.isCab ? 21.6 : 20.5, accuracy: 0.001, unit.rawValue)
            XCTAssertEqual(near.maximum.z, heights[unit]!, accuracy: 0.001, unit.rawValue)
        }
    }

    /// The six cars together stay within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so half of each for six).
    func testTheSixCarsStayWithinATrainsBudget() throws {
        for (far, triangles) in [(false, 36_396), (true, 13_680)] {
            let train = try Self.formation.reduce(0) { sum, unit in
                try sum + XCTUnwrap(Map3DKintetsu80000.model(unit, far: far)).triangleCount
            }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 60_000 : 120_000, "far=\(far)")
        }
    }

    /// By day both glasses are glass, the saloon's and the cab's, and
    /// nothing else is: read from the mesh's own palette indices, for the
    /// two have one colour. In a cab car the cab's lies beyond 6.55 m of the
    /// middle, the saloon's short of it.
    func testBothGlassesAreGlassByDay() throws {
        for unit in Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DKintetsu80000.model(unit, far: far))
                let slots = try Self.slots(of: model)
                for (triangle, slot) in slots.enumerated() {
                    let corners = model.vertices[3 * triangle ..< 3 * triangle + 3], face = corners.first!
                    let saloon = slot == Map3DKintetsu80000.glassIndex, cab = slot == Map3DKintetsu80000.cabGlassIndex
                    XCTAssertEqual(face.layer == Map3DVertex.trainGlass,
                                   (saloon || cab) && face.nz >= Map3DTrainMaterial.lowestNormal, "\(model.name) triangle \(triangle)")
                    guard unit.isCab, saloon || cab else { continue }
                    XCTAssertTrue(corners.allSatisfy { cab == ($0.x > Map3DKintetsu80000.cabGlassFrom) }, "\(model.name) triangle \(triangle)")
                }
                XCTAssertTrue(slots.contains(Map3DKintetsu80000.glassIndex), model.name)
                XCTAssertEqual(slots.contains(Map3DKintetsu80000.cabGlassIndex), unit.isCab, model.name)
            }
        }
    }

    /// The crew doors stand behind the long nose, past the usual cab's
    /// length: with the usual reach their windows would be lit at night.
    /// Lit instead: the saloon's windows and the passenger doors', as many
    /// faces as the studio's night view has; dark: the cab's glass and the
    /// crew doors', which are glass by day.
    func testTheCabAndItsCrewDoorsAreDarkAtNight() throws {
        XCTAssertEqual(Map3DKintetsu80000.cabReach, 4.25)
        for role in ["head", "tail"] {
            for key in ["kintetsu80000", "kintetsu80000Far"] {
                XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-\(role)"), Map3DKintetsu80000.cabReach)
            }
        }
        let lit: [String: (Int, Int)] = ["head": (174, 70), "tail": (174, 70), "panto": (216, 96), "car": (216, 96), "centre": (216, 96)]
        for far in [false, true] {
            let models = Map3DTrainSet.kintetsu80000(far: far).models()
            XCTAssertEqual(Set(models.map(Self.role)), Set(lit.keys))
            for model in models {
                let role = Self.role(model)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                XCTAssertEqual(panes.count / 3, far ? lit[role]!.1 : lit[role]!.0, "\(model.name): the lit faces")
                guard role == "head" || role == "tail" else { continue }
                let way: Float = role == "head" ? 1 : -1
                XCTAssertTrue(panes.allSatisfy { $0.x * way < Map3DKintetsu80000.cabGlassFrom }, "\(model.name): the cab and its crew doors dark")
                let crewDoor = model.vertices.filter { $0.layer == Map3DVertex.trainGlass && (7.0...7.28).contains($0.x * way) }
                XCTAssertFalse(crewDoor.isEmpty, "\(model.name): the crew doors' windows are glass by day")
                XCTAssertEqual(Set(crewDoor.map { $0.y > 0 }), [true, false], "\(model.name): on both sides")
            }
        }
    }

    /// Each side's separate lit windows, as the studio laid them out: a cab
    /// car's seven raised ones, with the bench seat's own on its right side
    /// alone, a middle car's eleven, and the one passenger door's.
    func testEachCarsWindowsASide() throws {
        for far in [false, true] {
            for model in Map3DTrainSet.kintetsu80000(far: far).models() {
                let role = Self.role(model)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                for side in [Float(1), -1] {
                    let spans = stride(from: 0, to: panes.count, by: 3)
                        .map { panes[$0 ..< $0 + 3] }
                        .filter { $0.allSatisfy { $0.y * side > 0 } }
                        .map { corners in (corners.map(\.x).min()!, corners.map(\.x).max()!) }
                        .sorted { $0.0 < $1.0 }
                    var count = 0
                    var end = -Float.infinity
                    for (low, high) in spans {
                        if low > end + 0.02 { count += 1 }
                        end = max(end, high)
                    }
                    // The back car is turned round: its right side is +y.
                    let bench = role == "head" && side < 0 || role == "tail" && side > 0
                    XCTAssertEqual(count, ["head", "tail"].contains(role) ? 7 + (bench ? 1 : 0) + 1 : 11 + 1, "\(model.name) side \(side)")
                }
            }
        }
    }

    /// The front car's white lamps low on the nose and the back car's two
    /// red ones up beside the windscreen, alike on both sides, and none
    /// between the cars.
    func testTheLampsAsTheStudioDrewThem() throws {
        for far in [false, true] {
            let cars = Map3DTrainSet.kintetsu80000(far: far).build()
            func glowing(_ model: Map3DModelPack.Model, _ colour: UInt32) -> [Map3DVertex] {
                model.vertices.filter { $0.layer == Map3DVertex.glowing && $0.color == colour }
            }
            let tail = try XCTUnwrap(cars.tail)
            let white = glowing(cars.head, Map3DTrainStyle.headlamp), red = glowing(tail, Map3DPalette.lantern)
            XCTAssertEqual(white.count / 3, far ? 72 : 800, "far=\(far)")
            XCTAssertEqual(red.count / 3, 16, "far=\(far)")
            for lamps in [white, red] {
                XCTAssertEqual(lamps.filter { $0.y > 0 }.count, lamps.filter { $0.y < 0 }.count, "far=\(far): the same on both sides")
            }
            XCTAssertLessThan(try XCTUnwrap(white.map(\.z).max()), try XCTUnwrap(red.map(\.z).min()), "far=\(far): the red ones above")
            XCTAssertTrue(glowing(cars.head, Map3DPalette.lantern).isEmpty, "far=\(far): the head's red lamps dark")
            XCTAssertTrue(glowing(tail, Map3DTrainStyle.headlamp).isEmpty, "far=\(far): the tail's white lamps dark")
            for middle in [cars.middle, cars.pantograph, cars.centre] {
                XCTAssertFalse(try XCTUnwrap(middle).vertices.contains { $0.layer == Map3DVertex.glowing }, "far=\(far): no lamps between the cars")
            }
        }
    }

    /// Cars 4 and 5 raise their pantographs towards each other: car 4's at
    /// its back end, car 5's at its front end.
    func testThePantographsOfCars4And5FaceEachOther() throws {
        for far in [false, true] {
            for (unit, end) in [(Unit.middlePantograph, Float(-1)), (.middlePantographFront, 1)] {
                let raised = try XCTUnwrap(Map3DKintetsu80000.model(unit, far: far)).vertices.filter { $0.z > 4.2 }
                XCTAssertFalse(raised.isEmpty, "\(unit.rawValue) far=\(far)")
                XCTAssertTrue(raised.allSatisfy { $0.x * end > 5 }, "\(unit.rawValue) far=\(far)")
            }
        }
    }

    /// One passenger door a side, the right one first, each its own
    /// triangles, on its own wall, and none of the car's other faces in its
    /// frame.
    func testEachDoorIsItsOwnTriangles() throws {
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DKintetsu80000.model(unit))
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue], unit.rawValue)
            XCTAssertEqual(doors.map(\.side), [-1, 1], unit.rawValue)
            XCTAssertFalse(doors.contains(where: \.crew), unit.rawValue)
            for door in doors {
                let range = door.triangles(side: door.side)
                XCTAssertEqual(range.count, 164, unit.rawValue)
                let framed = (0..<model.triangleCount).filter { triangle in
                    model.vertices[3 * triangle ..< 3 * triangle + 3].allSatisfy { door.contains($0.position) }
                }
                XCTAssertEqual(framed, Array(range), "\(unit.rawValue) side \(door.side)")
            }
        }
    }

    /// The set from the front.
    private static let formation: [Unit] = [.cab, .middlePantograph, .middle, .middlePantograph, .middlePantographFront, .cab]

    /// A set's model's place in it: the last part of its name.
    private static func role(_ model: Map3DModelPack.Model) -> String {
        String(model.name.split(separator: "-").last!)
    }

    /// Each triangle's palette index in `model`'s encoded mesh: the byte
    /// after its three corners (`glb_to_swift.py`).
    private static func slots(of model: Map3DModelPack.Model) throws -> [Int] {
        let text = try XCTUnwrap(Map3DKintetsu80000.encoded[model.name], model.name)
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters), model.name))
        let faces = 2 + (Int(bytes[0]) + Int(bytes[1]) * 256) * 6 + 2
        XCTAssertEqual(bytes.count, faces + model.triangleCount * 7, "\(model.name): no triangle lost")
        return stride(from: faces + 6, to: bytes.count, by: 7).map { Int(bytes[$0]) }
    }
}
