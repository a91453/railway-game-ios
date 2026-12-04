import XCTest
@testable import GamePresentation

/// Decision 1152: JR Kyushu's 883 series, the Sonic's older fleet, the
/// owner's old cars rebuilt by the local studio.
final class Map3DKyushu883Tests: XCTestCase {
    func testEveryCarDecodesAtTheRealSize() throws {
        for unit in Map3DKyushu883.Unit.allCases {
            for far in [false, true] {
                let name = unit.rawValue + (far ? "-far" : "")
                let model = try XCTUnwrap(Map3DKyushu883.model(unit, far: far), name)
                XCTAssertEqual(model.length, unit.pitch, accuracy: 0.01, name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.90, accuracy: 0.01, "\(name) is 2.90 m wide")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, name)
                XCTAssertEqual(model.maximum.z, unit == .pantograph ? 4.923 : 3.68, accuracy: 0.01, name)
                XCTAssertTrue(Map3DKyushu883.registration.triangles.contains(model.triangleCount), name)
                XCTAssertTrue(Map3DKyushu883.registration.length.contains(model.length), name)
            }
        }
        // The real AO set: two 21.25 m cab cars and five 20.50 m middle
        // cars, 145 m in all.
        XCTAssertEqual(2 * Map3DKyushu883.Unit.cab.pitch + 5 * Map3DKyushu883.Unit.middle.pitch, 145, accuracy: 0.001)
    }

    /// Decision 420: the far car has fewer than half the near car's
    /// triangles.
    func testTheFarCarsAreLessThanHalf() throws {
        for unit in Map3DKyushu883.Unit.allCases {
            let near = try XCTUnwrap(Map3DKyushu883.model(unit)).triangleCount
            let far = try XCTUnwrap(Map3DKyushu883.model(unit, far: true)).triangleCount
            XCTAssertLessThan(2 * far, near, unit.rawValue)
        }
    }

    /// The wheels stand on the 1,067 mm gauge, and only the dark running
    /// gear reaches the rail.
    func testTheWheelsStandOnTheNarrowGauge() throws {
        for unit in Map3DKyushu883.Unit.allCases {
            let low = try XCTUnwrap(Map3DKyushu883.model(unit)).vertices.filter { $0.z < 0.05 }
            XCTAssertFalse(low.isEmpty, unit.rawValue)
            XCTAssertTrue(low.allSatisfy { $0.color == Map3DPalette.dark }, "\(unit.rawValue): only the wheels reach the rail")
            let widest = low.map { abs($0.y) }.max() ?? 0
            XCTAssertGreaterThan(widest, 1.067 / 2, unit.rawValue)
            XCTAssertLessThan(widest, 1.067 / 2 + 0.15, unit.rawValue)
        }
    }

    /// Only the palette's colours; the lamps, the amber ones too, on the
    /// cab car's nose only.
    func testTheColoursAreThePalettes() throws {
        let colours = Set(Map3DKyushu883.meshPalette)
        let lamps: Set = [Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DPalette.platformEdge]
        for unit in Map3DKyushu883.Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DKyushu883.model(unit, far: far))
                let used = Set(model.vertices.map(\.color))
                XCTAssertTrue(used.isSubset(of: colours), unit.rawValue)
                XCTAssertTrue(used.contains(Map3DPalette.mtrAirportBlue), unit.rawValue)
                XCTAssertEqual(used.isSuperset(of: lamps), unit.isCab, "\(unit.rawValue) far \(far): the lamps")
                XCTAssertTrue(model.vertices.filter { lamps.contains($0.color) }.allSatisfy { $0.x > 8 }, unit.rawValue)
            }
        }
    }

    /// Each door is the run of triangles the studio's tool wrote as its
    /// node, all of them inside its outline on its own wall, and no other
    /// triangle on that wall is.
    func testEachDoorIsAPieceOfItsOwn() throws {
        for unit in Map3DKyushu883.Unit.allCases {
            for far in [false, true] {
                let name = unit.rawValue + (far ? "-far" : "")
                let vertices = try XCTUnwrap(Map3DKyushu883.model(unit, far: far)).vertices
                let doors = Map3DKyushu883.doors(unit, far: far)
                XCTAssertEqual(doors.count, 4, name)
                var taken = Set<Int>()
                for door in doors {
                    let run = door.triangles(side: door.side)
                    XCTAssertFalse(run.isEmpty, name)
                    for triangle in run {
                        taken.insert(triangle)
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

    /// Seven cars: the pantographs on the second, fourth and sixth, the
    /// white lamps lit at the front and the red ones at the back.
    func testTheSetIsTheSevenCarsWithThreePantographs() throws {
        for far in [false, true] {
            let set = Map3DTrainSet.kyushu883(far: far)
            XCTAssertEqual(set.fixedCars, 7)
            XCTAssertEqual(set.pantographCars, [1, 3, 5])
            XCTAssertEqual(set.far, far ? nil : "kyushu883Far")
            let cars = set.build()
            let head = cars.head, tail = try XCTUnwrap(cars.tail)
            let headGlow = head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(headGlow.isEmpty)
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 8 })
            let tailGlow = tail.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tailGlow.isEmpty)
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -8 })
            XCTAssertEqual(try XCTUnwrap(cars.pantograph).maximum.z, 4.923, accuracy: 0.01)
        }
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushu883.key, in: .english), "Series 883")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushu883.key, in: .traditionalChinese), "883 系")
    }
}
