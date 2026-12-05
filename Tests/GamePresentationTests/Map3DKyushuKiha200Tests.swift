import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1164: JR Kyushu's KiHa 200 and KiHa 220 diesel railcars, made
/// by the local studio from photographs.
final class Map3DKyushuKiha200Tests: XCTestCase {
    typealias Unit = Map3DKyushuKiha200.Unit

    func testTheCarsDecodeAtTheRealSize() throws {
        for unit in Unit.allCases {
            for far in [false, true] {
                let name = "\(unit) far \(far)"
                let model = try XCTUnwrap(Map3DKyushuKiha200.model(unit, far: far), name)
                XCTAssertEqual(model.length, unit.pitch, accuracy: 0.01, name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 3.0, accuracy: 0.01, "\(name): 3.0 m wide")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, name)
                XCTAssertEqual(model.maximum.z, 3.98, accuracy: 0.01, "\(name): the aerial 3.98 m up")
                XCTAssertTrue(Map3DKyushuKiha200.registration.triangles.contains(model.triangleCount), name)
                XCTAssertTrue(Map3DKyushuKiha200.registration.length.contains(model.length), name)
            }
        }
    }

    /// Decision 420: a far car has fewer than half its near car's
    /// triangles.
    func testTheFarCarsAreLessThanHalf() throws {
        for unit in Unit.allCases {
            let near = try XCTUnwrap(Map3DKyushuKiha200.model(unit)).triangleCount
            let far = try XCTUnwrap(Map3DKyushuKiha200.model(unit, far: true)).triangleCount
            XCTAssertLessThan(2 * far, near, "\(unit)")
        }
    }

    /// The wheels stand on the 1,067 mm gauge, and only the dark running
    /// gear reaches the rail.
    func testTheWheelsStandOnTheNarrowGauge() throws {
        for unit in Unit.allCases {
            let low = try XCTUnwrap(Map3DKyushuKiha200.model(unit)).vertices.filter { $0.z < 0.05 }
            XCTAssertFalse(low.isEmpty, "\(unit)")
            XCTAssertTrue(low.allSatisfy { $0.color == Map3DPalette.dark }, "\(unit): only the wheels reach the rail")
            let widest = low.map { abs($0.y) }.max() ?? 0
            XCTAssertGreaterThan(widest, 1.067 / 2, "\(unit)")
            XCTAssertLessThan(widest, 1.067 / 2 + 0.15, "\(unit)")
        }
    }

    /// Only the palette's colours: the red body, the steel doors, the
    /// silver roof, and the lamps on the cab's face at +x, and on the
    /// KiHa 220 at -x too.
    func testTheColoursAreThePalettes() throws {
        let colours = Set(Map3DKyushuKiha200.meshPalette)
        for unit in Unit.allCases {
            for far in [false, true] {
                let name = "\(unit) far \(far)"
                let model = try XCTUnwrap(Map3DKyushuKiha200.model(unit, far: far))
                let used = Set(model.vertices.map(\.color))
                XCTAssertTrue(used.isSubset(of: colours), name)
                for colour in [Map3DPalette.mtrRed, Map3DPalette.steel, Map3DPalette.mtrRoofSilver, Map3DPalette.dark,
                               Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
                    XCTAssertTrue(used.contains(colour), "\(name): \(colour)")
                }
                let lamps = model.vertices.filter { $0.color == Map3DTrainStyle.headlamp || $0.color == Map3DPalette.lantern }
                XCTAssertTrue(lamps.contains { $0.x > 10 }, name)
                XCTAssertEqual(lamps.contains { $0.x < -10 }, unit == .kiha220, "\(name): a cab at the back only on the KiHa 220")
                XCTAssertTrue(lamps.allSatisfy { abs($0.x) > 10 }, name)
            }
        }
    }

    /// Each door is the run of triangles the studio's tool wrote as its
    /// node, all of them inside its outline on its own wall, and no other
    /// triangle on that wall is.
    func testEachDoorIsAPieceOfItsOwn() throws {
        for unit in Unit.allCases {
            for far in [false, true] {
                let name = "\(unit) far \(far)"
                let model = try XCTUnwrap(Map3DKyushuKiha200.model(unit, far: far))
                let vertices = model.vertices
                let doors = Map3DKyushuKiha200.doors(unit, far: far)
                XCTAssertEqual(doors.count, 6, name)
                var taken = Set<Int>()
                for door in doors {
                    let run = door.triangles(side: door.side)
                    XCTAssertFalse(run.isEmpty, name)
                    // The unpainted stainless panels, their windows and
                    // the windows' gaskets.
                    XCTAssertTrue(run.contains { vertices[3 * $0].color == Map3DPalette.steel }, name)
                    for triangle in run {
                        taken.insert(triangle)
                        XCTAssertTrue([Map3DPalette.steel, Map3DTrainStyle.glass, Map3DPalette.dark].contains(vertices[3 * triangle].color),
                                      "\(name): door triangle \(triangle)")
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

    /// The KiHa 200 is always its two cars back to back, the one car
    /// leading and turned round at the back, its white lamps lit at the
    /// front and the red ones at the back.
    func testTheKiha200IsTwoCarsBackToBack() throws {
        for far in [false, true] {
            let set = Map3DTrainSet.kyushuKiha200(far: far)
            XCTAssertEqual(set.fixedCars, 2)
            XCTAssertEqual(set.far, far ? nil : "kyushuKiha200Far")
            let cars = set.build()
            XCTAssertNil(cars.middle)
            let head = cars.head, tail = try XCTUnwrap(cars.tail)
            let headGlow = head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(headGlow.isEmpty)
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 10 })
            let tailGlow = tail.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tailGlow.isEmpty)
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -10 }, "the back car's cab faces back")
        }
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushuKiha200.key, in: .english), "KiHa 200 series")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushuKiha200.key, in: .traditionalChinese), "キハ200 系")
    }

    /// The KiHa 220 is always its one car, the white lamps lit at the
    /// front cab and the red ones at the back cab.
    func testTheKiha220RunsAlone() throws {
        for far in [false, true] {
            let set = Map3DTrainSet.kyushuKiha220(far: far)
            XCTAssertEqual(set.fixedCars, 1)
            XCTAssertEqual(set.far, far ? nil : "kyushuKiha220Far")
            let car = try XCTUnwrap(set.build().single)
            let glow = car.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertTrue(glow.contains { $0.color == Map3DTrainStyle.headlamp })
            XCTAssertTrue(glow.contains { $0.color == Map3DPalette.lantern })
            XCTAssertTrue(glow.allSatisfy { $0.color == Map3DTrainStyle.headlamp ? $0.x > 10 : $0.x < -10 })
        }
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushuKiha200.key220, in: .english), "KiHa 220")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushuKiha200.key220, in: .traditionalChinese), "キハ220 形")
    }
}
