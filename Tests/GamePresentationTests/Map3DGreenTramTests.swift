import XCTest
@testable import GamePresentation

/// Decision 1347: the green tram's sections are the local studio's
/// second round, near and far, laid two to a game car.
final class Map3DGreenTramTests: XCTestCase {
    typealias Section = Map3DGreenTram.Section

    /// The studio's triangle counts (its `report.json`), every one kept.
    static let triangles: [Section: (near: Int, far: Int)] = [.head: (1_476, 728), .middle: (1_270, 578), .tail: (1_668, 780)]

    func testTheSectionsAreTheStudiosNearAndFar() throws {
        for section in Section.allCases {
            let near = Map3DGreenTram.model(section), far = Map3DGreenTram.model(section, far: true)
            let counts = try XCTUnwrap(Self.triangles[section])
            XCTAssertEqual(near.name, section.meshName)
            XCTAssertEqual(far.name, section.meshName + "-far")
            XCTAssertEqual(near.triangleCount, counts.near, section.rawValue)
            XCTAssertEqual(far.triangleCount, counts.far, section.rawValue)
            XCTAssertLessThan(2 * far.triangleCount, near.triangleCount, "\(section): far under half the near")
            // Near and far in the same box: 10.88 m of shell, the hood to
            // 5.495 m at a gangway end, 2.62 m wide, on the rail.
            for model in [near, far] {
                XCTAssertEqual(model.minimum.y, -1.31, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.y, 1.31, accuracy: 0.001, model.name)
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.z, section == .tail ? 4.25 : 3.35, accuracy: 0.001, model.name)
                XCTAssertEqual(model.minimum.x, section == .tail ? -5.44 : -5.495, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.x, section == .head ? 5.44 : 5.495, accuracy: 0.001, model.name)
            }
        }
    }

    /// White headlamps on the head section's front only, red tail lamps
    /// on the tail section's back only, none on the middle section; the
    /// glass faces (and only they) the windows.
    func testTheLampsAndGlassAreTheirMaterials() {
        for section in Section.allCases {
            for model in [Map3DGreenTram.model(section), Map3DGreenTram.model(section, far: true)] {
                var white: [Float] = [], red: [Float] = []
                var glass = 0
                for start in stride(from: 0, to: model.vertices.count, by: 3) {
                    let face = model.vertices[start ..< start + 3]
                    let x = face.reduce(0) { $0 + $1.x } / 3
                    if face.first!.color == Map3DTrainStyle.headlamp { white.append(x) }
                    if face.first!.color == Map3DPalette.lantern { red.append(x) }
                    if face.first!.layer == Map3DVertex.trainGlass { glass += 1 }
                    XCTAssertEqual(face.first!.layer == Map3DVertex.trainGlass, face.first!.color == Map3DTrainStyle.glass, model.name)
                }
                XCTAssertEqual(white.count, section == .head ? 4 : 0, model.name)
                XCTAssertEqual(red.count, section == .tail ? 4 : 0, model.name)
                XCTAssertTrue(white.allSatisfy { $0 > 5.2 } && red.allSatisfy { $0 < -5.2 }, model.name)
                // The cab sections' 24 cab panes and 28 saloon and door
                // panes; the middle section's 56.
                XCTAssertEqual(glass, section == .middle ? 56 : 52, model.name)
            }
        }
    }

    func testDistinctUnitsAssembleWithoutExtraCabsOrWrongDatum() throws {
        let head = Map3DGreenTram.model(.head)
        let middle = Map3DGreenTram.model(.middle)
        let tail = Map3DGreenTram.model(.tail)
        let train = Map3DGreenTram.formation()
        XCTAssertEqual(train.triangleCount, head.triangleCount + middle.triangleCount + tail.triangleCount)
        // The studio's three sections, 32.960 m over their cabs.
        XCTAssertEqual(train.length, 32.96, accuracy: 0.001)
        XCTAssertLessThanOrEqual(train.maximum.y - train.minimum.y, 2.7)
        XCTAssertGreaterThan(tail.maximum.z, head.maximum.z + 0.7, "Pantograph belongs only on the rear section")
        XCTAssertLessThan(middle.maximum.z, 3.4, "Middle section has no cab or pantograph equipment")
        let names = Map3DModelPack.standard.models.map(\.name)
        for name in [head.name, middle.name, tail.name, train.name] { XCTAssertTrue(names.contains(name)) }
    }

    func testGeneratedTrianglesHaveOutwardSupportAndNoDegeneracy() {
        let models = Section.allCases.flatMap { [Map3DGreenTram.model($0), Map3DGreenTram.model($0, far: true)] } + [Map3DGreenTram.formation()]
        for model in models {
            XCTAssertGreaterThan(model.triangleCount, 400)
            XCTAssertLessThan(model.triangleCount, 15_000)
            for start in stride(from: 0, to: model.vertices.count, by: 3) {
                let a = model.vertices[start], b = model.vertices[start + 1], c = model.vertices[start + 2]
                let u = b.position - a.position, v = c.position - a.position
                XCTAssertGreaterThan(u.cross(v).length, 0.000001, "Degenerate face in \(model.name) at \(start / 3)")
                XCTAssertGreaterThan(a.color >> 24, 0, "Transparent/unsupported livery face")
            }
        }
    }

    /// The set's cars are two sections each, 11.04 m apart, near and far:
    /// the studio's pairs 21.975 m (head and middle, middle and tail) and
    /// 21.920 m (head and tail) long.
    func testTheCarsAreTwoSectionsNearAndFar() throws {
        let pack = Map3DModelPack.standard
        for (key, far) in [("greenTram", false), ("greenTramFar", true)] {
            for car in Map3DGreenTram.cars {
                let name = "set-\(key)-\(car.role)"
                let model = pack.models[try XCTUnwrap(pack.index(of: name), name)]
                let counts = [car.front, car.back].map { far ? Self.triangles[$0]!.far : Self.triangles[$0]!.near }
                XCTAssertEqual(model.triangleCount, counts.reduce(0, +), name)
                let length: Float = car.front == .head && car.back == .tail ? 21.92 : car.front == car.back ? 22.03 : 21.975
                XCTAssertEqual(model.length, length, accuracy: 0.001, name)
            }
        }
        XCTAssertEqual(Map3DTrainSet.byKey["greenTram"]?.far, "greenTramFar")
        XCTAssertTrue(Map3DTrainSet.nearOnly.contains("greenTram"))
    }

    /// At night the saloon and door windows are lit and the cabs dark: the
    /// studio's pairs, 84 lit triangles a car with one cab section, 112
    /// with none and 56 with two, near and far alike.
    func testTheSaloonsLightAndTheCabsStayDark() throws {
        let pack = Map3DModelPack.standard
        for key in ["greenTram", "greenTramFar"] {
            for (role, lit) in [("head", 84), ("car", 112), ("tail", 84), ("single", 56)] {
                let index = try XCTUnwrap(pack.index(of: "set-\(key)-\(role)"), role)
                let windows = try XCTUnwrap(pack.lights[index]?.windows, "\(key) \(role)")
                XCTAssertEqual(pack.models[windows].triangleCount, lit, "\(key) \(role)")
            }
        }
    }

    /// Each section's doors, from `--door-ranges`, are its mesh's door
    /// triangles, and a car opens its two sections' doors: the front
    /// section's where they are, the back section's after its triangles.
    func testTheCarsOpenTheirSectionsDoors() throws {
        for section in Section.allCases {
            let model = Map3DGreenTram.model(section)
            let doors = try XCTUnwrap(Map3DTrainDoorTable.doors[section.meshName], section.rawValue)
            XCTAssertEqual(doors.count, section == .middle ? 2 : 4)
            for door in doors {
                let range = door.triangles(side: door.side)
                XCTAssertFalse(range.isEmpty)
                XCTAssertTrue(model.vertices[3 * range.lowerBound ..< 3 * range.upperBound].allSatisfy { door.contains($0.position) },
                              section.rawValue)
                // Single doors 1.06 m wide on the cab sections, a 1.70 m
                // double door on the middle one.
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, section == .middle ? 1.70 : 1.059, accuracy: 0.001)
            }
        }
        let head = try XCTUnwrap(Map3DTrainDoors.definitions["set-greenTram-head"])
        XCTAssertEqual(head.count, 6)
        let offset = Map3DGreenTram.model(.head).triangleCount
        XCTAssertEqual(head[4].left, 472 + offset ..< 532 + offset)
        XCTAssertEqual(head[4].x.lowerBound, -0.85 - 5.52, accuracy: 0.0001)
        XCTAssertEqual(head[0].x.lowerBound, -2.46 + 5.52, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(Map3DTrainDoors.definitions["set-greenTram-car"]).count, 4)
        XCTAssertEqual(try XCTUnwrap(Map3DTrainDoors.definitions["set-greenTram-single"]).count, 8)
        XCTAssertNil(Map3DTrainDoors.definitions["set-greenTramFar-head"], "far cars do not open")
    }
}
