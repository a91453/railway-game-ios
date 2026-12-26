@testable import GamePresentation
import Foundation
import XCTest

/// Decision 2240: the JR West 281 series "Haruka", its four cars made
/// again near and far with a smooth nose. `Map3DKansaiModelsTests` checks
/// their size, gauge, lamps' places and formation with the other Kansai
/// trains, `Map3DTrainDoorsTests` how their doors open; this file what the
/// new cars add.
final class Map3DJRWest281Tests: XCTestCase {
    typealias Unit = Map3DJRWest281.Unit

    /// Each car is the studio's whole mesh, none of its triangles lost on
    /// the way in (its report's count), the far car under 45% of the near
    /// one and in the very same outline.
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Unit: (Int, Int)] = [.cabGreen: (9_102, 4_014), .cab: (9_230, 4_030),
                                             .middle: (4_240, 1_888), .middlePantograph: (4_896, 2_032)]
        for unit in Unit.allCases {
            let near = try XCTUnwrap(Map3DJRWest281.model(unit)), far = try XCTUnwrap(Map3DJRWest281.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
            XCTAssertEqual(near.length, unit.isCab ? 20.74 : 20, accuracy: 0.001, unit.rawValue)
            XCTAssertEqual(near.maximum.z, unit == .middlePantograph ? 4.95 : 3.935, accuracy: 0.001, unit.rawValue)
        }
    }

    /// The six cars together stay within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so half of each for six).
    func testTheSixCarsStayWithinATrainsBudget() throws {
        for (far, triangles) in [(false, 36_604), (true, 15_884)] {
            let train = try Self.formation.reduce(0) { sum, unit in
                try sum + XCTUnwrap(Map3DJRWest281.model(unit, far: far)).triangleCount
            }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 60_000 : 120_000, "far=\(far)")
        }
    }

    /// By day both glasses are glass, the saloon's and the cab's, and
    /// nothing else is: read from the mesh's own palette indices, for the
    /// two have one colour. In a cab car the cab's lies beyond 6.90 m of the
    /// middle, the saloon's short of it.
    func testBothGlassesAreGlassByDay() throws {
        for unit in Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DJRWest281.model(unit, far: far))
                let slots = try Self.slots(of: model)
                for (triangle, slot) in slots.enumerated() {
                    let corners = model.vertices[3 * triangle ..< 3 * triangle + 3], face = corners.first!
                    let saloon = slot == Map3DJRWest281.glassIndex, cab = slot == Map3DJRWest281.cabGlassIndex
                    XCTAssertEqual(face.layer == Map3DVertex.trainGlass,
                                   (saloon || cab) && face.nz >= Map3DTrainMaterial.lowestNormal, "\(model.name) triangle \(triangle)")
                    guard unit.isCab, saloon || cab else { continue }
                    XCTAssertTrue(corners.allSatisfy { cab == ($0.x > Map3DJRWest281.cabGlassFrom) }, "\(model.name) triangle \(triangle)")
                }
                XCTAssertTrue(slots.contains(Map3DJRWest281.glassIndex), model.name)
                XCTAssertEqual(slots.contains(Map3DJRWest281.cabGlassIndex), unit.isCab, model.name)
            }
        }
    }

    /// The usual cab's length ends in the middle of the crew doors'
    /// windows; the 281's own takes them in whole. Lit at night: the
    /// saloon's windows and the passenger doors', as many faces as the
    /// studio's night view has; dark: the cab's glass and the crew doors',
    /// which are glass by day.
    func testTheCabAndItsCrewDoorsAreDarkAtNight() throws {
        XCTAssertEqual(Map3DJRWest281.cabReach, 3.47)
        for role in ["head", "tail"] {
            for key in ["jrWest281", "jrWest281Far"] {
                XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-\(role)"), Map3DJRWest281.cabReach)
            }
        }
        let lit: [String: (Int, Int)] = ["head": (92, 36), "tail": (80, 32), "panto": (148, 60), "car": (136, 56)]
        for far in [false, true] {
            let models = Map3DTrainSet.jrWest281(far: far).models()
            XCTAssertEqual(Set(models.map(Self.role)), Set(lit.keys))
            for model in models {
                let role = Self.role(model)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                XCTAssertEqual(panes.count / 3, far ? lit[role]!.1 : lit[role]!.0, "\(model.name): the lit faces")
                guard role == "head" || role == "tail" else { continue }
                let way: Float = role == "head" ? 1 : -1
                XCTAssertTrue(panes.allSatisfy { $0.x * way < Map3DJRWest281.cabGlassFrom }, "\(model.name): the cab and its crew doors dark")
                let crewDoor = model.vertices.filter { $0.layer == Map3DVertex.trainGlass && (7.3...7.8).contains($0.x * way) }
                XCTAssertFalse(crewDoor.isEmpty, "\(model.name): the crew doors' windows are glass by day")
                XCTAssertEqual(Set(crewDoor.map { $0.y > 0 }), [true, false], "\(model.name): on both sides")
            }
        }
    }

    /// Each side's separate lit windows, as the studio laid them out, the
    /// passenger doors' own among them: the Green car's five large ones and
    /// a door's, car 6's four and a door's, the middle cars' six and two
    /// doors', the pantograph cars' seven and two doors'.
    func testEachCarsWindowsASide() throws {
        let windows = ["head": 5 + 1, "tail": 4 + 1, "car": 6 + 2, "panto": 7 + 2]
        for far in [false, true] {
            for model in Map3DTrainSet.jrWest281(far: far).models() {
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
                    XCTAssertEqual(count, windows[Self.role(model)], "\(model.name) side \(side)")
                }
            }
        }
    }

    /// The front car's white lamps in their hollows and the back car's red
    /// ones on the skirt below them, alike on both sides, and none between
    /// the cars.
    func testTheLampsAsTheStudioDrewThem() throws {
        for far in [false, true] {
            let cars = Map3DTrainSet.jrWest281(far: far).build()
            func glowing(_ model: Map3DModelPack.Model, _ colour: UInt32) -> [Map3DVertex] {
                model.vertices.filter { $0.layer == Map3DVertex.glowing && $0.color == colour }
            }
            let tail = try XCTUnwrap(cars.tail)
            let white = glowing(cars.head, Map3DTrainStyle.headlamp), red = glowing(tail, Map3DPalette.lantern)
            XCTAssertEqual(white.count / 3, far ? 40 : 88, "far=\(far)")
            XCTAssertEqual(red.count / 3, 40, "far=\(far)")
            for lamps in [white, red] {
                XCTAssertEqual(lamps.filter { $0.y > 0 }.count, lamps.filter { $0.y < 0 }.count, "far=\(far): the same on both sides")
            }
            XCTAssertGreaterThan(try XCTUnwrap(white.map(\.z).min()), try XCTUnwrap(red.map(\.z).max()), "far=\(far): the red ones below")
            XCTAssertTrue(glowing(cars.head, Map3DPalette.lantern).isEmpty, "far=\(far): the head's red lamps dark")
            XCTAssertTrue(glowing(tail, Map3DTrainStyle.headlamp).isEmpty, "far=\(far): the tail's white lamps dark")
            for middle in [cars.middle, cars.pantograph] {
                XCTAssertFalse(try XCTUnwrap(middle).vertices.contains { $0.layer == Map3DVertex.glowing }, "far=\(far): no lamps between the cars")
            }
        }
    }

    /// The passenger doors, the right side's first, each its own triangles,
    /// and none of the car's other faces in its frame.
    func testEachDoorIsItsOwnTriangles() throws {
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DJRWest281.model(unit))
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue], unit.rawValue)
            XCTAssertEqual(doors.map(\.side), unit.isCab ? [-1, 1] : [-1, -1, 1, 1], unit.rawValue)
            XCTAssertFalse(doors.contains(where: \.crew), unit.rawValue)
            for door in doors {
                let range = door.triangles(side: door.side)
                XCTAssertEqual(range.count, 106, unit.rawValue)
                let framed = (0..<model.triangleCount).filter { triangle in
                    model.vertices[3 * triangle ..< 3 * triangle + 3].allSatisfy { door.contains($0.position) }
                }
                XCTAssertEqual(framed, Array(range), "\(unit.rawValue) side \(door.side)")
            }
        }
    }

    /// The set from the front.
    private static let formation: [Unit] = [.cabGreen, .middlePantograph, .middle, .middle, .middlePantograph, .cab]

    /// A set's model's place in it: the last part of its name.
    private static func role(_ model: Map3DModelPack.Model) -> String {
        String(model.name.split(separator: "-").last!)
    }

    /// Each triangle's palette index in `model`'s encoded mesh: the byte
    /// after its three corners (`glb_to_swift.py`).
    private static func slots(of model: Map3DModelPack.Model) throws -> [Int] {
        let text = try XCTUnwrap(Map3DJRWest281.encoded[model.name], model.name)
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters), model.name))
        let faces = 2 + (Int(bytes[0]) + Int(bytes[1]) * 256) * 6 + 2
        XCTAssertEqual(bytes.count, faces + model.triangleCount * 7, "\(model.name): no triangle lost")
        return stride(from: faces + 6, to: bytes.count, by: 7).map { Int(bytes[$0]) }
    }
}
