@testable import GamePresentation
import Foundation
import XCTest

/// Decision 2190: the Nankai 50000 series "Rapi:t", its four cars made
/// again near and far with a smooth nose. `Map3DKansaiModelsTests` checks
/// their size, gauge, lamps' places and formation with the other Kansai
/// trains, `Map3DTrainDoorsTests` how their doors open; this file what the
/// new cars add.
final class Map3DNankai50000Tests: XCTestCase {
    typealias Unit = Map3DNankai50000.Unit

    /// Each car is the studio's whole mesh, none of its triangles lost on
    /// the way in (its report's count), the far car under 45% of the near
    /// one and in the very same outline.
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Unit: (Int, Int)] = [.cab: (10_526, 3_020), .cabSuper: (10_302, 2_828),
                                             .middle: (3_536, 1_384), .middlePantograph: (4_864, 1_880)]
        for unit in Unit.allCases {
            let near = try XCTUnwrap(Map3DNankai50000.model(unit)), far = try XCTUnwrap(Map3DNankai50000.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
            XCTAssertEqual(near.length, unit.isCab ? 21.75 : 20.5, accuracy: 0.001, unit.rawValue)
            XCTAssertEqual(near.maximum.z, unit == .middlePantograph ? 4.95 : 4.14, accuracy: 0.001, unit.rawValue)
        }
    }

    /// The six cars together stay within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so half of each for six).
    func testTheSixCarsStayWithinATrainsBudget() throws {
        for (far, triangles) in [(false, 37_628), (true, 12_376)] {
            let train = try Self.formation.reduce(0) { sum, unit in
                try sum + XCTUnwrap(Map3DNankai50000.model(unit, far: far)).triangleCount
            }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 60_000 : 120_000, "far=\(far)")
        }
    }

    /// By day both glasses are glass, the saloon's and the cab's, and
    /// nothing else is: read from the mesh's own palette indices, for the
    /// two have one colour.
    func testBothGlassesAreGlassByDay() throws {
        for unit in Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DNankai50000.model(unit, far: far))
                let slots = try Self.slots(of: model)
                let glass: Set<Int> = [Map3DNankai50000.glassIndex, Map3DNankai50000.cabGlassIndex]
                for (triangle, slot) in slots.enumerated() {
                    let face = model.vertices[3 * triangle]
                    XCTAssertEqual(face.layer == Map3DVertex.trainGlass,
                                   glass.contains(slot) && face.nz >= Map3DTrainMaterial.lowestNormal, "\(model.name) triangle \(triangle)")
                }
                XCTAssertEqual(slots.contains(Map3DNankai50000.cabGlassIndex), unit.isCab, model.name)
            }
        }
    }

    /// The crew doors stand behind the 4.9 m nose, past the usual cab's
    /// length: with the usual reach their windows would be lit at night.
    /// Lit instead: the saloon's windows and the passenger doors', as many
    /// faces as the studio's night view has; dark: the cab's glass and the
    /// crew doors', which are glass by day.
    func testTheCabAndItsCrewDoorsAreDarkAtNight() throws {
        XCTAssertEqual(Map3DNankai50000.cabReach, 6.2)
        for role in ["head", "tail"] {
            for key in ["nankai50000", "nankai50000Far"] {
                XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-\(role)"), Map3DNankai50000.cabReach)
            }
        }
        let lit: [String: (Int, Int)] = ["head": (416, 144), "tail": (372, 108), "panto": (560, 192), "car": (452, 156),
                                         "centre": (452, 156), "fourth": (560, 192)]
        for far in [false, true] {
            let models = Map3DTrainSet.nankai50000(far: far).models()
            XCTAssertEqual(Set(models.map(Self.role)), Set(lit.keys))
            for model in models {
                let role = Self.role(model)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                XCTAssertEqual(panes.count / 3, far ? lit[role]!.1 : lit[role]!.0, "\(model.name): the lit faces")
                guard role == "head" || role == "tail" else { continue }
                let way: Float = role == "head" ? 1 : -1
                XCTAssertTrue(panes.allSatisfy { $0.x * way < 4.675 }, "\(model.name): the cab and its crew doors dark")
                let crewDoor = model.vertices.filter { $0.layer == Map3DVertex.trainGlass && (5.1...5.42).contains($0.x * way) }
                XCTAssertFalse(crewDoor.isEmpty, "\(model.name): the crew doors' windows are glass by day")
                XCTAssertEqual(Set(crewDoor.map { $0.y > 0 }), [true, false], "\(model.name): on both sides")
            }
        }
    }

    /// Each side's separate lit windows, as the studio laid them out from
    /// photographs: 11 ovals on car 1, 8 wider ones on the Super Seat car,
    /// 12 on cars 3 and 4 and 15 on cars 2 and 5, and the one passenger
    /// door's own.
    func testEachCarsWindowsASide() throws {
        let ovals = ["head": 11, "tail": 8, "panto": 15, "car": 12, "centre": 12, "fourth": 15]
        for far in [false, true] {
            for model in Map3DTrainSet.nankai50000(far: far).models() {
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
                    XCTAssertEqual(count, ovals[Self.role(model)]! + 1, "\(model.name) side \(side)")
                }
            }
        }
    }

    /// The front car's two white lamps and the back car's two red ones,
    /// alike on both sides, and none between the cars.
    func testTheLampsAsTheStudioDrewThem() throws {
        for far in [false, true] {
            let cars = Map3DTrainSet.nankai50000(far: far).build()
            func glowing(_ model: Map3DModelPack.Model, _ colour: UInt32) -> [Map3DVertex] {
                model.vertices.filter { $0.layer == Map3DVertex.glowing && $0.color == colour }
            }
            let tail = try XCTUnwrap(cars.tail)
            let white = glowing(cars.head, Map3DTrainStyle.headlamp), red = glowing(tail, Map3DPalette.lantern)
            for lamps in [white, red] {
                XCTAssertEqual(lamps.count / 3, far ? 12 : 28, "far=\(far)")
                XCTAssertEqual(lamps.filter { $0.y > 0 }.count, lamps.filter { $0.y < 0 }.count, "far=\(far): the same on both sides")
            }
            XCTAssertTrue(glowing(cars.head, Map3DPalette.lantern).isEmpty, "far=\(far): the head's red lamps dark")
            XCTAssertTrue(glowing(tail, Map3DTrainStyle.headlamp).isEmpty, "far=\(far): the tail's white lamps dark")
            for middle in [cars.middle, cars.pantograph, cars.centre, cars.fourth] {
                XCTAssertFalse(try XCTUnwrap(middle).vertices.contains { $0.layer == Map3DVertex.glowing }, "far=\(far): no lamps between the cars")
            }
        }
    }

    /// One passenger door a side, the right one first in the game's table
    /// (the mesh has the left one first), each its own triangles, on its
    /// own wall, and none of the car's other faces in its frame.
    func testEachDoorIsItsOwnTriangles() throws {
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DNankai50000.model(unit))
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue], unit.rawValue)
            XCTAssertEqual(doors.map(\.side), [-1, 1], unit.rawValue)
            XCTAssertFalse(doors.contains(where: \.crew), unit.rawValue)
            for door in doors {
                let range = door.triangles(side: door.side)
                XCTAssertEqual(range.count, unit.isCab ? 70 : 66, unit.rawValue)
                let framed = (0..<model.triangleCount).filter { triangle in
                    model.vertices[3 * triangle ..< 3 * triangle + 3].allSatisfy { door.contains($0.position) }
                }
                XCTAssertEqual(framed, Array(range), "\(unit.rawValue) side \(door.side)")
            }
        }
    }

    /// The set from the front.
    private static let formation: [Unit] = [.cab, .middlePantograph, .middle, .middle, .middlePantograph, .cabSuper]

    /// A set's model's place in it: the last part of its name.
    private static func role(_ model: Map3DModelPack.Model) -> String {
        String(model.name.split(separator: "-").last!)
    }

    /// Each triangle's palette index in `model`'s encoded mesh: the byte
    /// after its three corners (`glb_to_swift.py`).
    private static func slots(of model: Map3DModelPack.Model) throws -> [Int] {
        let text = try XCTUnwrap(Map3DNankai50000.encoded[model.name], model.name)
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters), model.name))
        let faces = 2 + (Int(bytes[0]) + Int(bytes[1]) * 256) * 6 + 2
        XCTAssertEqual(bytes.count, faces + model.triangleCount * 7, "\(model.name): no triangle lost")
        return stride(from: faces + 6, to: bytes.count, by: 7).map { Int(bytes[$0]) }
    }
}
