@testable import GamePresentation
import XCTest

/// Decision 2169: JR West's 500 series 7000, its five cars made again near
/// and far with a smooth nose; decision 2272: their grey blue roofs.
/// `Map3DKansaiModelsTests` checks their size, gauge and formation with the
/// other Kansai trains, `Map3DTrainDoorsTests` their doors; this file what
/// the new cars add.
final class Map3DShinkansen500Tests: XCTestCase {
    typealias Unit = Map3DShinkansen500.Unit

    /// Each car is the studio's whole mesh, none of its triangles lost on
    /// the way in (its report's count), the far car under 45% of the near
    /// one and in the very same outline.
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Unit: (Int, Int)] = [.cab: (10_282, 3_120), .middlePantograph: (4_546, 1_516), .middle: (3_988, 1_316),
                                             .car6: (3_752, 1_240), .car7: (3_874, 1_324)]
        for unit in Unit.allCases {
            let near = try XCTUnwrap(Map3DShinkansen500.model(unit)), far = try XCTUnwrap(Map3DShinkansen500.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
            let pantograph = unit == .middlePantograph || unit == .car7
            XCTAssertEqual(near.maximum.z, pantograph ? 4.74 : 3.69, accuracy: 0.001, unit.rawValue)
        }
    }

    /// The eight cars together stay within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so two thirds of each for eight).
    func testTheEightCarsStayWithinATrainsBudget() throws {
        for (far, triangles) in [(false, 44_700), (true, 14_268)] {
            let train = try Self.formation.reduce(0) { sum, unit in
                try sum + XCTUnwrap(Map3DShinkansen500.model(unit, far: far)).triangleCount
            }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 80_000 : 160_000, "far=\(far)")
        }
    }

    /// The crew doors stand behind the 10.5 m nose, far past the usual
    /// cab's length: with the usual reach their windows would be lit at
    /// night. Lit instead: the saloon's windows and the passenger doors',
    /// as many faces as the studio's night view has; dark: the cab's glass
    /// and the crew doors', which are glass by day.
    func testTheCabAndItsCrewDoorsAreDarkAtNight() throws {
        XCTAssertEqual(Map3DShinkansen500.cabReach, 12.5)
        for role in ["head", "tail"] {
            for key in ["shinkansen500", "shinkansen500Far"] {
                XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-\(role)"), Map3DShinkansen500.cabReach)
            }
        }
        let lit: [String: (Int, Int)] = ["head": (308, 152), "tail": (308, 152), "panto": (520, 256), "car": (472, 232),
                                         "centre": (452, 224), "fourth": (328, 160)]
        for far in [false, true] {
            let models = Map3DTrainSet.shinkansen500(far: far).models()
            XCTAssertEqual(Set(models.map(Self.role)), Set(lit.keys))
            for model in models {
                let role = Self.role(model)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                XCTAssertEqual(panes.count / 3, far ? lit[role]!.1 : lit[role]!.0, "\(model.name): the lit faces")
                guard role == "head" || role == "tail" else { continue }
                let way: Float = role == "head" ? 1 : -1
                XCTAssertTrue(panes.allSatisfy { $0.x * way < 1 }, "\(model.name): the cab and its crew doors dark")
                let crewDoor = model.vertices.filter { $0.layer == Map3DVertex.trainGlass && (1.35...2.15).contains($0.x * way) }
                XCTAssertFalse(crewDoor.isEmpty, "\(model.name): the crew doors' windows are glass by day")
                XCTAssertEqual(Set(crewDoor.map { $0.y > 0 }), [true, false], "\(model.name): on both sides")
            }
        }
    }

    /// Each side's separate windows between the doors, as the studio laid
    /// them out from photographs: 12 on the cab cars and car 7, 20 on car
    /// 2, 18 on cars 3 to 6.
    func testEachCarsWindowsASide() throws {
        let windows = ["head": 12, "tail": 12, "panto": 20, "car": 18, "centre": 18, "fourth": 12]
        for far in [false, true] {
            for model in Map3DTrainSet.shinkansen500(far: far).models() {
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), model.name).vertices
                for side in [Float(1), -1] {
                    // The passenger doors, 10.75 m or more from the middle,
                    // have windows of their own.
                    let spans = stride(from: 0, to: panes.count, by: 3)
                        .map { panes[$0 ..< $0 + 3] }
                        .filter { $0.allSatisfy { $0.y * side > 0 && abs($0.x) < 10.75 } }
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

    /// The front car's two white lamps and the back car's two red ones,
    /// alike on both sides, and none between the cars.
    func testTheLampsAsTheStudioDrewThem() throws {
        for far in [false, true] {
            let cars = Map3DTrainSet.shinkansen500(far: far).build()
            func glowing(_ model: Map3DModelPack.Model, _ colour: UInt32) -> [Map3DVertex] {
                model.vertices.filter { $0.layer == Map3DVertex.glowing && $0.color == colour }
            }
            let tail = try XCTUnwrap(cars.tail)
            let white = glowing(cars.head, Map3DTrainStyle.headlamp), red = glowing(tail, Map3DPalette.lantern)
            XCTAssertEqual(white.count / 3, far ? 8 : 28, "far=\(far): the head's white lamps")
            XCTAssertEqual(red.count / 3, far ? 4 : 12, "far=\(far): the tail's red lamps")
            for lamps in [white, red] {
                XCTAssertEqual(lamps.filter { $0.y > 0 }.count, lamps.filter { $0.y < 0 }.count, "far=\(far): the same on both sides")
            }
            XCTAssertTrue(glowing(cars.head, Map3DPalette.lantern).isEmpty, "far=\(far): the head's red lamps dark")
            XCTAssertTrue(glowing(tail, Map3DTrainStyle.headlamp).isEmpty, "far=\(far): the tail's white lamps dark")
            for middle in [cars.middle, cars.pantograph, cars.centre, cars.fourth] {
                XCTAssertFalse(try XCTUnwrap(middle).vertices.contains { $0.layer == Map3DVertex.glowing }, "far=\(far): no lamps between the cars")
            }
        }
    }

    /// Decision 2272: one grey blue from behind the nose's silver lip to the
    /// last car's: as many faces of it as the studio recoloured, reaching
    /// both ends of every car equally wide, so the eight roofs join; the
    /// deep blue left to the stripe under the windows and the dark grey to
    /// the window band.
    func testTheNosesBackAndTheRoofsAreOneGreyBlue() throws {
        XCTAssertEqual(Map3DPalette.shinkansen500RoofBlue, Map3DColor.rgb(0x84A1D6))
        XCTAssertEqual(Map3DShinkansen500.meshPalette.count, 14)
        XCTAssertEqual(Map3DShinkansen500.meshPalette.last, Map3DPalette.shinkansen500RoofBlue)
        let faces: [Unit: (Int, Int)] = [.cab: (1_232, 372), .middlePantograph: (106, 38), .middle: (104, 36), .car6: (104, 36), .car7: (106, 38)]
        for unit in Unit.allCases {
            for far in [false, true] {
                let name = "\(unit.rawValue) far=\(far)"
                let vertices = try XCTUnwrap(Map3DShinkansen500.model(unit, far: far), name).vertices
                func painted(_ colour: UInt32) -> [Map3DVertex] { vertices.filter { $0.color == colour } }
                let roof = painted(Map3DPalette.shinkansen500RoofBlue)
                XCTAssertEqual(roof.count / 3, far ? faces[unit]!.1 : faces[unit]!.0, name)
                for end in unit.isCab ? [Float(-13.25)] : [-12.25, 12.25] {
                    let edge = roof.filter { abs($0.x - end) < 0.001 }.map(\.y)
                    XCTAssertEqual(try XCTUnwrap(edge.max(), name), 0.78, accuracy: 0.001, "\(name) at \(end)")
                    XCTAssertEqual(try XCTUnwrap(edge.min(), name), -0.78, accuracy: 0.001, "\(name) at \(end)")
                }
                if unit.isCab { XCTAssertGreaterThan(try XCTUnwrap(roof.map(\.x).max(), name), 13.4, "\(name): to the nose's lip") }
                XCTAssertLessThan(try XCTUnwrap(painted(Map3DPalette.canopy).map(\.z).max(), name), 2.24, "\(name): the stripe")
                XCTAssertLessThan(try XCTUnwrap(painted(Map3DPalette.slateRoofTile).map(\.z).max(), name), 2.93, "\(name): the window band")
            }
        }
    }

    /// The map draws that grey blue as it is: the pack only bakes its soft
    /// shade in (a face in the open keeps its colour), and never the pale
    /// version ``Map3DLook`` gives the city's colours.
    func testTheMapDoesNotPaleTheRoofs() {
        let blue = Map3DPalette.shinkansen500RoofBlue, pale = Map3DLook.colour(blue)
        XCTAssertNotEqual(pale, blue)
        for far in [false, true] {
            let pack = Map3DModelPack(recipes: Map3DTrainSet.shinkansen500(far: far).models(), baked: true)
            for model in pack.models where Map3DTrainOcclusion.isTrain(model.name) {
                let colours = Set(model.vertices.map(\.color))
                XCTAssertTrue(colours.contains(blue), model.name)
                XCTAssertFalse(colours.contains(pale), model.name)
            }
        }
    }

    /// A V set from the front.
    private static let formation: [Unit] = [.cab, .middlePantograph, .middle, .middle, .middle, .car6, .car7, .cab]

    /// A set's model's place in it: the last part of its name.
    private static func role(_ model: Map3DModelPack.Model) -> String {
        String(model.name.split(separator: "-").last!)
    }
}
