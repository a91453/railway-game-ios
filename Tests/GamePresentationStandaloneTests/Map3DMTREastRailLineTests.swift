import Foundation
import XCTest
@testable import GamePresentation

/// Decision 843: the local studio's cars of Hong Kong's East Rail line train.
/// Decision 2251: its four cars made again, with doors that open.
/// Decision 2277: its cab car's front rounder.
final class Map3DMTREastRailLineTests: XCTestCase {
    typealias Unit = Map3DMTREastRailLine.Unit

    func testEveryUnitDecodesNearAndFarInTheSameFrame() throws {
        for unit in Map3DMTREastRailLine.Unit.allCases {
            let near = try XCTUnwrap(Map3DMTREastRailLine.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DMTREastRailLine.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.length, unit.pitch, accuracy: 0.01, unit.rawValue)
            XCTAssertEqual(far.length, near.length, accuracy: 0.01)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.001, "\(unit.rawValue) stands on the rail")
            XCTAssertEqual(far.minimum.z, 0, accuracy: 0.001)
            XCTAssertEqual(near.maximum.y - near.minimum.y, 3.22, accuracy: 0.05, "\(unit.rawValue) is about 3.22 m wide")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount + 1_000, "\(unit.rawValue): the far car much lighter")
            XCTAssertLessThan(far.triangleCount, near.triangleCount, unit.rawValue)
            // The far car's colours are some of the near car's.
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), unit.rawValue)
        }
    }

    /// The cab car's lamps at its front: white headlamps and red tail
    /// lamps, so the game lights the right end; its rounded nose narrows
    /// towards the front.
    func testTheCabHasItsLampsAndARoundedNose() throws {
        let model = try XCTUnwrap(Map3DMTREastRailLine.model(.cab))
        let front = Map3DMTREastRailLine.Unit.cab.pitch / 2 - 2.5
        for lens in [Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
            let xs = model.vertices.filter { $0.color == lens }.map(\.x)
            XCTAssertFalse(xs.isEmpty)
            XCTAssertGreaterThan(xs.min() ?? 0, front, "its lamps at the cab end")
        }
        func halfWidth(at x: Float) -> Float {
            model.vertices.filter { abs($0.x - x) < 0.15 && $0.z > 1.2 }.map { abs($0.y) }.max() ?? 0
        }
        XCTAssertLessThan(halfWidth(at: model.maximum.x - 0.1), halfWidth(at: 0) - 0.2, "the nose rounds in towards the front")
    }

    /// Every car has the red line along its eaves and dark grey doors and
    /// window bays.
    func testEveryCarHasTheRedEavesLineAndDarkGreyBays() throws {
        for unit in Map3DMTREastRailLine.Unit.allCases {
            let model = try XCTUnwrap(Map3DMTREastRailLine.model(unit))
            XCTAssertFalse(model.vertices.filter { $0.color == Map3DPalette.mtrRed && abs($0.x) < 5 && $0.z > 3 }.isEmpty, unit.rawValue)
            XCTAssertFalse(model.vertices.filter { $0.color == Map3DPalette.mtrCharcoal && $0.z > 1.2 && $0.z < 3 }.isEmpty, unit.rawValue)
        }
    }

    /// Nine cars as the real trains run, D P M F P M M P D: the first class
    /// car fourth, the pantograph cars second, fifth and eighth, the last
    /// one turned round.
    func testTheNineCarsAreLaidAsTheRealTrains() throws {
        let pack = Map3DModelPack.standard
        let names = try (0..<9).map { car in
            let index = try XCTUnwrap(pack.modelIndex(forType: Map3DMTREastRailLine.key, carIndex: car, count: 9))
            return pack.models[index].name
        }
        let key = Map3DMTREastRailLine.key
        XCTAssertEqual(names, ["head", "panto", "car", "centre", "panto", "car", "car", "fourth", "tail"].map { "set-\(key)-\($0)" })
        let layout = try XCTUnwrap(pack.layout(forType: key, count: 9))
        XCTAssertEqual(layout.count, 9)
        XCTAssertEqual(layout.map(\.length).reduce(0, +), 25.0 * 2 + 24.136 * 7, accuracy: 0.1, "218.952 m")
    }

    /// Decision 2251: each car is the studio's whole mesh, none of its
    /// triangles lost on the way in (its report's count), the far car under
    /// 45% of the near one and in the very same outline.
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Unit: (Int, Int)] = [.cab: (6_236, 2_680), .car: (3_532, 1_420), .pantograph: (3_748, 1_492), .first: (3_004, 1_084)]
        for unit in Unit.allCases {
            let near = try XCTUnwrap(Map3DMTREastRailLine.model(unit)), far = try XCTUnwrap(Map3DMTREastRailLine.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
            XCTAssertEqual(near.maximum.z, unit == .pantograph ? 4.59 : 3.81, accuracy: 0.001, unit.rawValue)
        }
    }

    /// Decision 2251: the nine cars together, under half of what they were
    /// (79,306 near), within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so three quarters of each for
    /// nine).
    func testTheNineCarsStayWithinATrainsBudget() throws {
        let formation: [Unit] = [.cab, .pantograph, .car, .first, .pantograph, .car, .car, .pantograph, .cab]
        for (far, triangles) in [(false, 37_316), (true, 15_180)] {
            let train = try formation.reduce(0) { sum, unit in
                try sum + XCTUnwrap(Map3DMTREastRailLine.model(unit, far: far)).triangleCount
            }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 90_000 : 180_000, "far=\(far)")
        }
    }

    /// Decision 2251: the front leans back into its rounded roof: its
    /// foremost point 2.7 m up is further back than 1.5 m up, and further
    /// back again under the roof.
    func testTheFrontLeansBackIntoTheRoof() throws {
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DMTREastRailLine.model(.cab, far: far))
            let low = Self.front(of: model, at: 1.5)
            for (height, back) in [(2.7, 0.19), (3.27, 0.34), (3.5, 0.49)] as [(Float, Float)] {
                XCTAssertEqual(low - Self.front(of: model, at: height), back, accuracy: 0.03, "\(model.name) \(height) m up")
            }
        }
    }

    /// Decision 2277: the coupler cover is one curved piece: from side to
    /// side it draws back, more and more, from the middle; going up it leans
    /// back into the front without a step; and its upper seam is an arch.
    /// The square cover before was flat for 2.4 m, its top edge standing
    /// 9 cm out over it.
    func testTheCouplerCoverIsRounded() throws {
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DMTREastRailLine.model(.cab, far: far))
            for side in [-1, 1] as [Float] {
                for height in [0.65, 0.85] as [Float] {
                    let across = stride(from: Float(0.011), to: 1.4, by: 0.1).map { Self.front(of: model, at: height, beside: $0 * side) }
                    XCTAssertTrue(zip(across, across.dropFirst()).allSatisfy { $0 >= $1 - 0.001 }, "\(model.name) \(height) m up, side \(side): \(across)")
                    XCTAssertEqual(across[0] - across[12], 0.14, accuracy: 0.02, "\(model.name) \(height) m up, side \(side)")
                }
                for beside in [0.011, 0.6] as [Float] {
                    let up = stride(from: Float(0.8), to: 1.16, by: 0.05).map { Self.front(of: model, at: $0, beside: beside * side) }
                    XCTAssertTrue(zip(up, up.dropFirst()).allSatisfy { $0 >= $1 - 0.001 }, "\(model.name) \(beside) m to side \(side): \(up)")
                }
            }
            let seam = model.vertices.filter { $0.color == Map3DPalette.steel && $0.x > 12.2 && (0.85...1.2).contains($0.z) }
            func top(_ beside: ClosedRange<Float>) throws -> Float {
                try XCTUnwrap(seam.filter { beside.contains(abs($0.y)) }.map(\.z).max(), "\(model.name): the seam \(beside) m to the side")
            }
            XCTAssertEqual(try top(0...0.05), 1.041, accuracy: 0.005, model.name)
            XCTAssertGreaterThan(try top(0...0.05), try top(0.9...1.1) + 0.05, "\(model.name): the seam falls away to the sides")
            XCTAssertGreaterThan(try top(0.9...1.1), try top(1.2...1.4) + 0.03, "\(model.name): the seam falls away to the sides")
        }
    }

    /// Decision 2251: by day both glasses are glass, the saloon's and the
    /// cab's, and nothing else is: read from the mesh's own palette indices,
    /// for the two have one colour. In a cab car the cab's lies ahead of
    /// where the cab begins at night, the saloon's behind it.
    func testBothGlassesAreGlassByDay() throws {
        let from = Unit.cab.pitch / 2 - Map3DMTREastRailLine.cabReach
        for unit in Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DMTREastRailLine.model(unit, far: far))
                let slots = try Self.slots(of: model)
                for (triangle, slot) in slots.enumerated() {
                    let corners = model.vertices[3 * triangle ..< 3 * triangle + 3], face = corners.first!
                    let saloon = slot == Map3DMTREastRailLine.glassIndex, cab = slot == Map3DMTREastRailLine.cabGlassIndex
                    XCTAssertEqual(face.layer == Map3DVertex.trainGlass,
                                   (saloon || cab) && face.nz >= Map3DTrainMaterial.lowestNormal, "\(model.name) triangle \(triangle)")
                    guard unit.isCab, saloon || cab else { continue }
                    XCTAssertTrue(corners.allSatisfy { cab == ($0.x > from) }, "\(model.name) triangle \(triangle)")
                }
                XCTAssertTrue(slots.contains(Map3DMTREastRailLine.glassIndex), model.name)
                XCTAssertEqual(slots.contains(Map3DMTREastRailLine.cabGlassIndex), unit.isCab, model.name)
            }
        }
    }

    /// Decision 2251: at night the saloon's and the doors' windows are lit,
    /// as many faces as the studio's night view has; the front and the crew
    /// windows, glass by day, are dark.
    func testTheCabIsDarkAtNight() throws {
        for far in [false, true] {
            let models = Map3DTrainSet.mtrEastRailLine(far: far).models()
            XCTAssertEqual(Set(models.map(Self.role)), ["head", "panto", "car", "centre", "fourth", "tail"])
            for model in models {
                let role = Self.role(model)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                XCTAssertEqual(panes.count / 3, far ? (role == "centre" ? 44 : 56) : 216, "\(model.name): the lit faces")
                XCTAssertEqual(panes.filter { $0.y > 0 }.count, panes.filter { $0.y < 0 }.count, "\(model.name): the same on both sides")
                guard role == "head" || role == "tail" else { continue }
                XCTAssertEqual(Map3DTrainLights.cabReach(for: model.name), Map3DMTREastRailLine.cabReach, model.name)
                let way: Float = role == "head" ? 1 : -1
                XCTAssertTrue(panes.allSatisfy { $0.x * way < 10.4 }, "\(model.name): the cab dark")
                let crew = model.vertices.filter { $0.layer == Map3DVertex.trainGlass && $0.x * way > 10.45 && abs($0.y) > 1.3 }
                XCTAssertEqual(Set(crew.map { $0.y > 0 }), [true, false], "\(model.name): crew windows, glass by day, on both sides")
            }
        }
    }

    /// Decision 2251: the first class car has seven windows a side, one in
    /// its very middle, and yellow over them; no other car has the yellow
    /// along its eaves.
    func testTheFirstClassCarHasSevenWindowsAndItsYellowLine() throws {
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DMTREastRailLine.model(.first, far: far))
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[Unit.first.rawValue])
            for side in [-1, 1] as [Float] {
                let panes = stride(from: 0, to: model.vertices.count, by: 3).map { model.vertices[$0 ..< $0 + 3] }.filter { face in
                    face.first!.layer == Map3DVertex.trainGlass && face.first!.y * side > 0
                        && !doors.contains { door in face.allSatisfy { door.x.contains($0.x) } }
                }
                var windows: [ClosedRange<Float>] = []
                for pane in panes.map({ $0.map(\.x).min()! ... $0.map(\.x).max()! }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                    if let last = windows.last, pane.lowerBound <= last.upperBound {
                        windows[windows.count - 1] = last.lowerBound ... max(last.upperBound, pane.upperBound)
                    } else {
                        windows.append(pane)
                    }
                }
                XCTAssertEqual(windows.count, 7, "\(model.name) side \(side)")
                XCTAssertTrue(windows.contains { $0.contains(0) }, "\(model.name) side \(side)")
            }
            for unit in Unit.allCases {
                let car = try XCTUnwrap(Map3DMTREastRailLine.model(unit, far: far))
                XCTAssertEqual(car.vertices.contains { $0.color == Map3DPalette.warningYellow && $0.z > 3.3 }, unit == .first, car.name)
            }
        }
    }

    /// Decision 2251: five pairs of doors a side (two on the first class
    /// car), right side first, evenly apart, each its own triangles and none
    /// of the car's other faces in its frame; the back cab car's and the
    /// back pantograph car's turned round with them.
    func testThePairsOfDoorsASide() throws {
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DMTREastRailLine.model(unit))
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue], unit.rawValue)
            let pairs = unit == .first ? 2 : 5
            XCTAssertEqual(doors.map(\.side), Array(repeating: -1, count: pairs) + Array(repeating: 1, count: pairs), unit.rawValue)
            XCTAssertFalse(doors.contains(where: \.crew), unit.rawValue)
            for side in [doors.prefix(pairs), doors.suffix(pairs)] {
                for (one, next) in zip(side, side.dropFirst()) {
                    XCTAssertEqual(next.x.lowerBound - one.x.lowerBound, unit == .first ? 10.88 : 4.8, accuracy: 0.001, unit.rawValue)
                }
            }
            for door in doors {
                let range = door.triangles(side: door.side)
                XCTAssertEqual(range.count, 156, unit.rawValue)
                let framed = (0..<model.triangleCount).filter { triangle in
                    model.vertices[3 * triangle ..< 3 * triangle + 3].allSatisfy { door.contains($0.position) }
                }
                XCTAssertEqual(framed, Array(range), "\(unit.rawValue) side \(door.side)")
            }
        }
        let table = Map3DTrainDoors.definitions
        for (role, turned) in [("head", "tail"), ("panto", "fourth")] {
            let one = try XCTUnwrap(table["set-mtrEastRailLine-\(role)"]), other = try XCTUnwrap(table["set-mtrEastRailLine-\(turned)"])
            XCTAssertEqual(other.map(\.x), one.map { -$0.x.upperBound ... -$0.x.lowerBound }, turned)
            XCTAssertEqual(other.map(\.side), one.map { -$0.side }, turned)
        }
    }

    /// Decision 2251: every door opens as two leaves, sliding apart 0.81 m
    /// each, 168 leaves on the whole train. Pushed out as the game does, a
    /// leaf clears the wall beside it: its window, set into the leaf, lies
    /// outside the wall's face.
    func testTheDoorsOpenOutsideTheWall() throws {
        let pack = Map3DModelPack.standard.withoutVertices()
        var train = 0
        for role in ["head", "panto", "car", "centre", "panto", "car", "car", "fourth", "tail"] {
            let name = "set-mtrEastRailLine-\(role)"
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, role == "centre" ? 8 : 20, name)
            XCTAssertEqual(leaves.filter { $0.side == .left }.count * 2, leaves.count, name)
            for leaf in leaves {
                XCTAssertEqual(abs(leaf.travel), 1.92 * 0.42, accuracy: 0.0005, name)
                XCTAssertFalse(leaf.windows.isEmpty, "\(name): the leaf's window is lit and slides with it")
            }
            train += leaves.count
        }
        XCTAssertEqual(train, 168)
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DMTREastRailLine.model(unit))
            for door in try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue]) {
                let way = Float(door.side)
                let panes = door.triangles(side: door.side).flatMap { model.vertices[3 * $0 ..< 3 * $0 + 3] }
                    .filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertFalse(panes.isEmpty, unit.rawValue)
                // The wall's outer face is 1.546 m from the middle; the
                // game pushes an opening leaf out 18 mm.
                XCTAssertTrue(panes.allSatisfy { $0.y * way + 0.018 > 1.546 }, unit.rawValue)
            }
        }
    }

    /// Where `model` reaches furthest forward `height` metres up: the
    /// furthest point of its edges that cross that height.
    private static func front(of model: Map3DModelPack.Model, at height: Float) -> Float {
        var most = -Float.infinity
        for start in stride(from: 0, to: model.vertices.count, by: 3) {
            for k in 0..<3 {
                let a = model.vertices[start + k], b = model.vertices[start + (k + 1) % 3]
                guard (a.z - height) * (b.z - height) <= 0, a.z != b.z else { continue }
                most = max(most, a.x + (b.x - a.x) * (height - a.z) / (b.z - a.z))
            }
        }
        return most
    }

    /// Where `model` reaches furthest forward `height` metres up and
    /// `beside` metres to the left.
    private static func front(of model: Map3DModelPack.Model, at height: Float, beside: Float) -> Float {
        var most = -Float.infinity
        for start in stride(from: 0, to: model.vertices.count, by: 3) {
            // The triangle's cut at that height, then that cut beside.
            var cut: [Map3DPoint] = []
            for k in 0..<3 {
                let a = model.vertices[start + k].position, b = model.vertices[start + (k + 1) % 3].position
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
        let text = try XCTUnwrap(Map3DMTREastRailLine.encoded[model.name], model.name)
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters), model.name))
        let faces = 2 + (Int(bytes[0]) + Int(bytes[1]) * 256) * 6 + 2
        XCTAssertEqual(bytes.count, faces + model.triangleCount * 7, "\(model.name): no triangle lost")
        return stride(from: faces + 6, to: bytes.count, by: 7).map { Int(bytes[$0]) }
    }
}
