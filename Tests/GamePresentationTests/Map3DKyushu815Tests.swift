import XCTest
@testable import GamePresentation

/// Decision 1152: JR Kyushu's 815 series, the two-car local electric
/// units, the owner's old cars rebuilt by the local studio.
final class Map3DKyushu815Tests: XCTestCase {
    func testEveryCarDecodesAtTheRealSize() throws {
        for unit in Map3DKyushu815.Unit.allCases {
            for far in [false, true] {
                let name = unit.rawValue + (far ? "-far" : "")
                let model = try XCTUnwrap(Map3DKyushu815.model(unit, far: far), name)
                XCTAssertEqual(model.length, unit.pitch, accuracy: 0.01, name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.95, accuracy: 0.01, "\(name) is 2.95 m wide")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, name)
                // The KuMoHa's pantograph 4.18 m up, the KuHa's air
                // conditioner 3.927 m.
                XCTAssertEqual(model.maximum.z, unit == .motor ? 4.18 : 3.927, accuracy: 0.01, name)
                XCTAssertTrue(Map3DKyushu815.registration.triangles.contains(model.triangleCount), name)
                XCTAssertTrue(Map3DKyushu815.registration.length.contains(model.length), name)
            }
        }
    }

    /// Decision 420: the far car has fewer than half the near car's
    /// triangles.
    func testTheFarCarsAreLessThanHalf() throws {
        for unit in Map3DKyushu815.Unit.allCases {
            let near = try XCTUnwrap(Map3DKyushu815.model(unit)).triangleCount
            let far = try XCTUnwrap(Map3DKyushu815.model(unit, far: true)).triangleCount
            XCTAssertLessThan(2 * far, near, unit.rawValue)
        }
    }

    /// The wheels stand on the 1,067 mm gauge, and only the dark running
    /// gear reaches the rail.
    func testTheWheelsStandOnTheNarrowGauge() throws {
        for unit in Map3DKyushu815.Unit.allCases {
            let low = try XCTUnwrap(Map3DKyushu815.model(unit)).vertices.filter { $0.z < 0.05 }
            XCTAssertFalse(low.isEmpty, unit.rawValue)
            XCTAssertTrue(low.allSatisfy { $0.color == Map3DPalette.dark }, "\(unit.rawValue): only the wheels reach the rail")
            let widest = low.map { abs($0.y) }.max() ?? 0
            XCTAssertGreaterThan(widest, 1.067 / 2, unit.rawValue)
            XCTAssertLessThan(widest, 1.067 / 2 + 0.15, unit.rawValue)
        }
    }

    /// Only the palette's colours: the aluminium body, the red front and
    /// doors, both cars' cabs with their lamps.
    func testTheColoursAreThePalettes() throws {
        let colours = Set(Map3DKyushu815.meshPalette)
        for unit in Map3DKyushu815.Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DKyushu815.model(unit, far: far))
                let used = Set(model.vertices.map(\.color))
                XCTAssertTrue(used.isSubset(of: colours), unit.rawValue)
                for colour in [Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRed, Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
                    XCTAssertTrue(used.contains(colour), "\(unit.rawValue) far \(far): \(colour)")
                }
                // The lamps are on the cab's face, at +x.
                let lamps = model.vertices.filter { $0.color == Map3DTrainStyle.headlamp || $0.color == Map3DPalette.lantern }
                XCTAssertTrue(lamps.allSatisfy { $0.x > 9 }, unit.rawValue)
            }
        }
    }

    /// Each door is the run of triangles the studio's tool wrote as its
    /// node, all of them inside its outline on its own wall, and no other
    /// triangle on that wall is.
    func testEachDoorIsAPieceOfItsOwn() throws {
        for unit in Map3DKyushu815.Unit.allCases {
            for far in [false, true] {
                let name = unit.rawValue + (far ? "-far" : "")
                let vertices = try XCTUnwrap(Map3DKyushu815.model(unit, far: far)).vertices
                let doors = Map3DKyushu815.doors(unit, far: far)
                XCTAssertEqual(doors.count, 6, name)
                var taken = Set<Int>()
                for door in doors {
                    let run = door.triangles(side: door.side)
                    XCTAssertFalse(run.isEmpty, name)
                    for triangle in run {
                        taken.insert(triangle)
                        XCTAssertTrue(vertices[3 * triangle].color == Map3DPalette.mtrRed || vertices[3 * triangle].color == Map3DPalette.steel
                                      || vertices[3 * triangle].color == Map3DTrainStyle.glass || vertices[3 * triangle].color == Map3DPalette.dark,
                                      "\(name): triangle \(triangle)")
                        for corner in vertices[3 * triangle ..< 3 * triangle + 3] {
                            XCTAssertTrue(door.contains(Map3DPoint(corner.x, corner.y, corner.z)),
                                          "\(name): triangle \(triangle) is outside its door")
                        }
                    }
                }
                XCTAssertEqual(taken.count, doors.map { $0.triangles(side: $0.side).count }.reduce(0, +), "\(name): no triangle in two doors")
                XCTAssertEqual(taken.max().map { $0 + 1 }, vertices.count / 3, "\(name): the doors are the mesh's last triangles")
                for triangle in 0 ..< vertices.count / 3 where !taken.contains(triangle) {
                    let corners = vertices[3 * triangle ..< 3 * triangle + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
                    XCTAssertFalse(doors.contains { door in corners.allSatisfy { door.contains($0) } },
                                   "\(name): wall triangle \(triangle) lies in a door")
                }
            }
        }
    }

    /// The set is always the two cars, the KuMoHa leading and the KuHa
    /// turned round at the back, its white lamps lit at the front and the
    /// red ones at the back.
    func testTheSetIsOneTwoCarUnitLitAtItsEnds() throws {
        for far in [false, true] {
            let set = Map3DTrainSet.kyushu815(far: far)
            XCTAssertEqual(set.fixedCars, 2)
            XCTAssertEqual(set.far, far ? nil : "kyushu815Far")
            let cars = set.build()
            XCTAssertNil(cars.middle)
            let head = cars.head, tail = try XCTUnwrap(cars.tail)
            XCTAssertEqual(head.maximum.z, 4.18, accuracy: 0.01, "the pantograph car leads")
            XCTAssertEqual(tail.maximum.z, 3.927, accuracy: 0.01)
            let headGlow = head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(headGlow.isEmpty)
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 9 })
            let tailGlow = tail.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tailGlow.isEmpty)
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -9 }, "the KuHa's cab faces back")
        }
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushu815.key, in: .english), "Series 815")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushu815.key, in: .traditionalChinese), "815 系")
    }
}
