import Foundation
import XCTest
@testable import GamePresentation

/// Decision 786: the local studio's cars of Hong Kong's urban line train.
/// Decision 2239: its three cars made again, with doors that open.
/// Decision 2279: its cab car's front rounder.
final class Map3DMTRUrbanLineTests: XCTestCase {
    typealias Unit = Map3DMTRUrbanLine.Unit

    /// Decision 2239: each car is the studio's whole mesh, none of its
    /// triangles lost on the way in (its report's count), the far car under
    /// 45% of the near one and in the very same outline.
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Unit: (Int, Int)] = [.cab: (6_418, 2_488), .car: (3_364, 1_296), .pantograph: (3_580, 1_368)]
        for unit in Unit.allCases {
            let near = try XCTUnwrap(Map3DMTRUrbanLine.model(unit)), far = try XCTUnwrap(Map3DMTRUrbanLine.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
            XCTAssertEqual(near.maximum.z, unit == .pantograph ? 4.59 : 3.76, accuracy: 0.001, unit.rawValue)
        }
    }

    /// Decision 2239: the eight cars together, about half of what they were
    /// (60,754 near), within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so two thirds of each for eight).
    func testTheEightCarsStayWithinATrainsBudget() throws {
        let formation: [Unit] = [.cab, .pantograph, .car, .pantograph, .car, .pantograph, .car, .cab]
        for (far, triangles) in [(false, 33_668), (true, 12_968)] {
            let train = try formation.reduce(0) { sum, unit in
                try sum + XCTUnwrap(Map3DMTRUrbanLine.model(unit, far: far)).triangleCount
            }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 80_000 : 160_000, "far=\(far)")
        }
    }

    /// Decision 2279: the front is rounded, on both sides, near and far. The
    /// covers beside the coupler draw back more and more towards the side
    /// (they were flat wedges, 23 mm every 10 cm); the silver cheeks draw
    /// back without a step and still stand well forward at the corner (it
    /// was cut off, up to 0.8 m further back); the brow leans back over a
    /// longer curve (3.6 m up it lay 0.36 m behind the face, now 0.08 m).
    func testTheFrontIsRounded() throws {
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DMTRUrbanLine.model(.cab, far: far))
            let front = stride(from: 0, to: model.vertices.count, by: 3).map { model.vertices[$0 ..< $0 + 3].map(\.position) }
                .filter { $0.contains { $0.x > 10 } }
            for side in [-1, 1] as [Float] {
                for height in [0.7, 0.8] as [Float] {
                    let cover = stride(from: Float(0.811), to: 1.42, by: 0.1).map { Self.reach(of: front, at: height, beside: $0 * side) }
                    let steps = zip(cover, cover.dropFirst()).map { $0 - $1 }
                    XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 }, "\(model.name) cover \(height) m up, side \(side): \(cover)")
                    XCTAssertGreaterThan(steps[5], 4 * steps[0], "\(model.name) cover \(height) m up, side \(side): \(cover)")
                }
                for height in [1.15, 1.2] as [Float] {
                    let cheek = stride(from: Float(0.011), to: 1.52, by: 0.1).map { Self.reach(of: front, at: height, beside: $0 * side) }
                    XCTAssertTrue(zip(cheek, cheek.dropFirst()).allSatisfy { $0 >= $1 - 0.002 }, "\(model.name) cheek \(height) m up, side \(side): \(cheek)")
                    XCTAssertGreaterThan(cheek[15], 11.95, "\(model.name) cheek \(height) m up, side \(side)")
                }
                XCTAssertGreaterThan(Self.reach(of: front, at: 3.6, beside: 0.011 * side), 12.2, "\(model.name): the brow, side \(side)")
                XCTAssertGreaterThan(Self.reach(of: front, at: 3.6, beside: 0.611 * side), 12.05, "\(model.name): the brow, side \(side)")
            }
        }
    }

    /// Decision 2239: other trains take their greys from the first mesh's
    /// palette, so it stays as it was; this train's own has the studio's
    /// fifteen slots.
    func testTheSharedPaletteStaysAsItWas() {
        XCTAssertEqual(Map3DMTRUrbanLine.meshPalette, [
            Map3DPalette.mtrSilver, Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrCharcoal,
            Map3DPalette.mtrRed, Map3DColor.rgb(0x1D2125), Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
            Map3DPalette.lantern, Map3DColor.rgb(0x7A858E), Map3DColor.rgb(0x4B535C), Map3DColor.rgb(0x30363D),
        ])
        XCTAssertEqual(Map3DMTRUrbanLine.urbanPalette.count, 15)
        XCTAssertEqual(Map3DMTRUrbanLine.urbanPalette[Map3DMTRUrbanLine.glassIndex], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DMTRUrbanLine.urbanPalette[Map3DMTRUrbanLine.cabGlassIndex], Map3DTrainStyle.glass)
    }

    /// Decision 2239: by day both glasses are glass, the saloon's and the
    /// cab's, and nothing else is: read from the mesh's own palette indices,
    /// for the two have one colour. In a cab car the cab's lies ahead of
    /// where the cab begins at night, the saloon's behind it.
    func testBothGlassesAreGlassByDay() throws {
        let from = Unit.cab.pitch / 2 - Map3DMTRUrbanLine.cabReach
        for unit in Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DMTRUrbanLine.model(unit, far: far))
                let slots = try Self.slots(of: model)
                for (triangle, slot) in slots.enumerated() {
                    let corners = model.vertices[3 * triangle ..< 3 * triangle + 3], face = corners.first!
                    let saloon = slot == Map3DMTRUrbanLine.glassIndex, cab = slot == Map3DMTRUrbanLine.cabGlassIndex
                    XCTAssertEqual(face.layer == Map3DVertex.trainGlass,
                                   (saloon || cab) && face.nz >= Map3DTrainMaterial.lowestNormal, "\(model.name) triangle \(triangle)")
                    guard unit.isCab, saloon || cab else { continue }
                    XCTAssertTrue(corners.allSatisfy { cab == ($0.x > from) }, "\(model.name) triangle \(triangle)")
                }
                XCTAssertTrue(slots.contains(Map3DMTRUrbanLine.glassIndex), model.name)
                XCTAssertEqual(slots.contains(Map3DMTRUrbanLine.cabGlassIndex), unit.isCab, model.name)
            }
        }
    }

    /// Decision 2239: at night the saloon's and the doors' windows are lit,
    /// as many faces as the studio's night view has; the front and the crew
    /// windows, glass by day, are dark.
    func testTheCabIsDarkAtNight() throws {
        for role in ["head", "tail"] {
            for key in ["mtrUrbanLine", "mtrUrbanLineFar"] {
                XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-\(role)"), 3.0)
            }
        }
        for far in [false, true] {
            let models = Map3DTrainSet.mtrUrbanLine(far: far).models()
            XCTAssertEqual(Set(models.map(Self.role)), ["head", "car", "panto", "tail"])
            for model in models {
                let role = Self.role(model)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                XCTAssertEqual(panes.count / 3, far ? 56 : 216, "\(model.name): the lit faces")
                XCTAssertEqual(panes.filter { $0.y > 0 }.count, panes.filter { $0.y < 0 }.count, "\(model.name): the same on both sides")
                guard role == "head" || role == "tail" else { continue }
                let way: Float = role == "head" ? 1 : -1
                XCTAssertTrue(panes.allSatisfy { $0.x * way < 9.0 }, "\(model.name): the cab dark")
                let crew = model.vertices.filter { $0.layer == Map3DVertex.trainGlass && $0.x * way > 9.3 && abs($0.y) > 1.3 }
                XCTAssertEqual(Set(crew.map { $0.y > 0 }), [true, false], "\(model.name): crew windows, glass by day, on both sides")
            }
        }
    }

    /// Decision 2239: five pairs of doors a side, right side first, 4.5 m
    /// apart, each its own triangles and none of the car's other faces in
    /// its frame; the back car's turned round with it.
    func testFivePairsOfDoorsASide() throws {
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DMTRUrbanLine.model(unit))
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue], unit.rawValue)
            XCTAssertEqual(doors.map(\.side), [-1, -1, -1, -1, -1, 1, 1, 1, 1, 1], unit.rawValue)
            XCTAssertFalse(doors.contains(where: \.crew), unit.rawValue)
            for side in [doors.prefix(5), doors.suffix(5)] {
                for (one, next) in zip(side, side.dropFirst()) {
                    XCTAssertEqual(next.x.lowerBound - one.x.lowerBound, 4.5, accuracy: 0.001, unit.rawValue)
                }
            }
            for door in doors {
                let range = door.triangles(side: door.side)
                XCTAssertEqual(range.count, 124, unit.rawValue)
                let framed = (0..<model.triangleCount).filter { triangle in
                    model.vertices[3 * triangle ..< 3 * triangle + 3].allSatisfy { door.contains($0.position) }
                }
                XCTAssertEqual(framed, Array(range), "\(unit.rawValue) side \(door.side)")
            }
        }
        let table = Map3DTrainDoors.definitions
        let head = try XCTUnwrap(table["set-mtrUrbanLine-head"]), tail = try XCTUnwrap(table["set-mtrUrbanLine-tail"])
        XCTAssertEqual(tail.map(\.x), head.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), head.map { -$0.side })
    }

    /// Decision 2239: every door opens as two leaves, sliding apart 0.79 m
    /// each. Pushed out as the game does, a leaf clears the wall beside it:
    /// its window, set into the leaf, lies outside the wall's face.
    func testTheDoorsOpenOutsideTheWall() throws {
        let pack = Map3DModelPack.standard.withoutVertices()
        for role in ["head", "car", "panto", "tail"] {
            let name = "set-mtrUrbanLine-\(role)"
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 20, name)
            XCTAssertEqual(leaves.filter { $0.side == .left }.count, 10, name)
            for leaf in leaves {
                XCTAssertEqual(abs(leaf.travel), 1.892 * 0.42, accuracy: 0.0005, name)
                XCTAssertFalse(leaf.windows.isEmpty, "\(name): the leaf's window is lit and slides with it")
            }
        }
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DMTRUrbanLine.model(unit))
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            for door in doors {
                let way = Float(door.side)
                let panes = door.triangles(side: door.side).flatMap { model.vertices[3 * $0 ..< 3 * $0 + 3] }
                    .filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertFalse(panes.isEmpty, unit.rawValue)
                // The wall's outer face is 1.486 m from the middle; the
                // game pushes an opening leaf out 18 mm.
                XCTAssertTrue(panes.allSatisfy { $0.y * way + 0.018 > 1.486 }, unit.rawValue)
            }
        }
    }

    /// How far forward `triangles` reach `height` metres up and `beside`
    /// metres to the left.
    private static func reach(of triangles: [[Map3DPoint]], at height: Float, beside: Float) -> Float {
        var most = -Float.infinity
        for corners in triangles {
            // The triangle's cut at that height, then that cut beside.
            var cut: [Map3DPoint] = []
            for k in 0..<3 {
                let a = corners[k], b = corners[(k + 1) % 3]
                guard (a.z <= height) != (b.z <= height) else { continue }
                cut.append(a + (b - a) * ((height - a.z) / (b.z - a.z)))
            }
            guard cut.count == 2, (cut[0].y <= beside) != (cut[1].y <= beside) else { continue }
            most = max(most, cut[0].x + (cut[1].x - cut[0].x) * (beside - cut[0].y) / (cut[1].y - cut[0].y))
        }
        return most
    }

    /// A set's model's place in it: the last part of its name.
    private static func role(_ model: Map3DModelPack.Model) -> String {
        String(model.name.split(separator: "-").last!)
    }

    /// Each triangle's palette index in `model`'s encoded mesh: the byte
    /// after its three corners (`glb_to_swift.py`).
    private static func slots(of model: Map3DModelPack.Model) throws -> [Int] {
        let text = try XCTUnwrap(Map3DMTRUrbanLine.encoded[model.name], model.name)
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters), model.name))
        let faces = 2 + (Int(bytes[0]) + Int(bytes[1]) * 256) * 6 + 2
        XCTAssertEqual(bytes.count, faces + model.triangleCount * 7, "\(model.name): no triangle lost")
        return stride(from: faces + 6, to: bytes.count, by: 7).map { Int(bytes[$0]) }
    }

    func testEveryUnitDecodesNearAndFarInTheSameFrame() throws {
        for unit in Map3DMTRUrbanLine.Unit.allCases {
            let near = try XCTUnwrap(Map3DMTRUrbanLine.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DMTRUrbanLine.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.length, unit.pitch, accuracy: 0.01, unit.rawValue)
            XCTAssertEqual(far.length, near.length, accuracy: 0.01)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.001, "\(unit.rawValue) stands on the rail")
            XCTAssertEqual(far.minimum.z, 0, accuracy: 0.001)
            XCTAssertEqual(near.maximum.y - near.minimum.y, 3.1, accuracy: 0.05, "\(unit.rawValue) is about 3.1 m wide")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(unit.rawValue): the far car under half the near")
            // The far car's colours are some of the near car's.
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), unit.rawValue)
        }
    }

    /// The cab car's lamps at its front: white headlamps and red tail
    /// lamps, so the game lights the right end; its front is black and
    /// edged in red.
    func testTheCabHasItsLampsAndRedEdgedBlackFront() throws {
        let model = try XCTUnwrap(Map3DMTRUrbanLine.model(.cab))
        let front = Map3DMTRUrbanLine.Unit.cab.pitch / 2 - 2
        for lens in [Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
            let xs = model.vertices.filter { $0.color == lens }.map(\.x)
            XCTAssertFalse(xs.isEmpty)
            XCTAssertGreaterThan(xs.min() ?? 0, front, "its lamps at the cab end")
        }
        for colour in [Map3DColor.rgb(0x1D2125), Map3DPalette.mtrRed] {
            XCTAssertFalse(model.vertices.filter { $0.color == colour && $0.x > front }.isEmpty)
        }
    }

    /// Every car has the red line along its eaves and dark grey doors.
    func testEveryCarHasTheRedEavesAndDarkDoors() throws {
        for unit in Map3DMTRUrbanLine.Unit.allCases {
            let model = try XCTUnwrap(Map3DMTRUrbanLine.model(unit))
            XCTAssertFalse(model.vertices.filter { $0.color == Map3DPalette.mtrRed && $0.x < 5 && $0.z > 3 }.isEmpty, unit.rawValue)
            XCTAssertFalse(model.vertices.filter { $0.color == Map3DPalette.mtrCharcoal }.isEmpty, unit.rawValue)
        }
    }

    /// Eight cars as the real trains run, A C B C B C B A: the pantograph
    /// on the C cars, the second cab car turned round at the back.
    func testTheEightCarsAreLaidAsTheRealTrains() throws {
        let pack = Map3DModelPack.standard
        let names = try (0..<8).map { car in
            let index = try XCTUnwrap(pack.modelIndex(forType: Map3DMTRUrbanLine.key, carIndex: car, count: 8))
            return pack.models[index].name
        }
        XCTAssertEqual(names, ["set-mtrUrbanLine-head", "set-mtrUrbanLine-panto", "set-mtrUrbanLine-car", "set-mtrUrbanLine-panto",
                               "set-mtrUrbanLine-car", "set-mtrUrbanLine-panto", "set-mtrUrbanLine-car", "set-mtrUrbanLine-tail"])
    }
}
