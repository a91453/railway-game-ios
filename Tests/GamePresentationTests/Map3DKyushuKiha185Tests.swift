import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1152 (continued): JR Kyushu's KiHa 185 series, the Kyushu Odan
/// Limited Express's diesel railcars, the owner's old car rebuilt by the
/// local studio, and the Hohi Line's trains drawn as it but for the ASO
/// BOY!'s own runs.
final class Map3DKyushuKiha185Tests: XCTestCase {
    func testTheCarDecodesAtTheRealSize() throws {
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DKyushuKiha185.model(far: far), "far \(far)")
            XCTAssertEqual(model.length, Map3DKyushuKiha185.pitch, accuracy: 0.01)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 2.912, accuracy: 0.01, "2.912 m wide")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01)
            XCTAssertEqual(model.maximum.z, 4.01, accuracy: 0.01, "the air conditioners and the exhaust 4.01 m up")
            XCTAssertTrue(Map3DKyushuKiha185.registration.triangles.contains(model.triangleCount))
            XCTAssertTrue(Map3DKyushuKiha185.registration.length.contains(model.length))
        }
    }

    /// Decision 420: the far car has fewer than half the near car's
    /// triangles.
    func testTheFarCarIsLessThanHalf() throws {
        let near = try XCTUnwrap(Map3DKyushuKiha185.model()).triangleCount
        let far = try XCTUnwrap(Map3DKyushuKiha185.model(far: true)).triangleCount
        XCTAssertLessThan(2 * far, near)
    }

    /// The wheels stand on the 1,067 mm gauge, and only the dark running
    /// gear reaches the rail.
    func testTheWheelsStandOnTheNarrowGauge() throws {
        let low = try XCTUnwrap(Map3DKyushuKiha185.model()).vertices.filter { $0.z < 0.05 }
        XCTAssertFalse(low.isEmpty)
        XCTAssertTrue(low.allSatisfy { $0.color == Map3DPalette.dark }, "only the wheels reach the rail")
        let widest = low.map { abs($0.y) }.max() ?? 0
        XCTAssertGreaterThan(widest, 1.067 / 2)
        XCTAssertLessThan(widest, 1.067 / 2 + 0.15)
    }

    /// Only the palette's colours: the red body and doors, the dark roof,
    /// and the cab's lamps on its face at +x.
    func testTheColoursAreThePalettes() throws {
        let colours = Set(Map3DKyushuKiha185.meshPalette)
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DKyushuKiha185.model(far: far))
            let used = Set(model.vertices.map(\.color))
            XCTAssertTrue(used.isSubset(of: colours), "far \(far)")
            for colour in [Map3DPalette.mtrRed, Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
                XCTAssertTrue(used.contains(colour), "far \(far): \(colour)")
            }
            let lamps = model.vertices.filter { $0.color == Map3DTrainStyle.headlamp || $0.color == Map3DPalette.lantern }
            XCTAssertTrue(lamps.allSatisfy { $0.x > 9 }, "far \(far)")
        }
    }

    /// Each door is the run of triangles the studio's tool wrote as its
    /// node, all of them inside its outline on its own wall, and no other
    /// triangle on that wall is.
    func testEachDoorIsAPieceOfItsOwn() throws {
        for far in [false, true] {
            let name = "far \(far)"
            let vertices = try XCTUnwrap(Map3DKyushuKiha185.model(far: far)).vertices
            let doors = Map3DKyushuKiha185.doors(far: far)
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

    /// The set is always the two cars back to back, the one car leading
    /// and turned round at the back, its white lamps lit at the front and
    /// the red ones at the back.
    func testTheSetIsTwoCarsBackToBack() throws {
        for far in [false, true] {
            let set = Map3DTrainSet.kyushuKiha185(far: far)
            XCTAssertEqual(set.fixedCars, 2)
            XCTAssertEqual(set.far, far ? nil : "kyushuKiha185Far")
            let cars = set.build()
            XCTAssertNil(cars.middle)
            let head = cars.head, tail = try XCTUnwrap(cars.tail)
            let headGlow = head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(headGlow.isEmpty)
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 9 })
            let tailGlow = tail.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tailGlow.isEmpty)
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -9 }, "the back car's cab faces back")
        }
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushuKiha185.key, in: .english), "KiHa 185 series")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushuKiha185.key, in: .traditionalChinese), "キハ185 系")
    }

    /// The Hohi Line's Kyushu Odan runs are drawn as the KiHa 185's two
    /// cars, its morning Kumamoto–Miyaji sightseeing round trip as the ASO
    /// BOY!'s four and its afternoon Kumamoto–Miyaji round trip as the
    /// Kawasemi Yamasemi's two (decision 1773); decision 1164: its local runs
    /// between Miyaji and Bungo-Taketa (the eleventh) as the KiHa 220, and
    /// those from Mie-machi or Oita to Miyaji as the KiHa 200's two. The
    /// run numbers ``Map3DRealTrains`` names are those of the bundled
    /// timetable.
    func testTheHohiLineRunsTheKiha185AndTheAsoboyOnItsOwnRuns() throws {
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "jrkyushu", id: "HH", name: ""))
        XCTAssertEqual(line.key, Map3DKyushuKiha185.key)
        XCTAssertEqual(line.cars, 2)

        let url = Map3DRealTrainsTests.resources.appendingPathComponent("MapPacks/fukuoka/jrkyushu_times.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let lines = try XCTUnwrap(json["lines"] as? [String: Any])
        let hohi = try XCTUnwrap(lines["HH"] as? [String: Any])
        let sets = try XCTUnwrap(hohi["sets"] as? [String: [[Int]]])
        XCTAssertEqual(sets.count, 1)
        let runs = try XCTUnwrap(sets.values.first)
        let (kumamoto, miyaji, taketa, mieMachi, oita) = (0, 7, 10, 12, 13)
        func ending(_ ends: [Set<Int>]) -> Set<Int> {
            Set(runs.indices.filter { ends.contains([runs[$0].first ?? -1, runs[$0][runs[$0].count - 2]]) })
        }
        let sightseeing = ending([[kumamoto, miyaji]])
        let asoboy = sightseeing.filter { runs[$0][1] < 13 * 3600 }
        let kawasemi = sightseeing.filter { runs[$0][1] >= 13 * 3600 }
        let kiha220 = ending([[miyaji, taketa]])
        let kiha200 = ending([[miyaji, mieMachi], [miyaji, oita]])
        XCTAssertEqual(asoboy, Map3DRealTrains.hohiAsoboyRuns)
        XCTAssertEqual(kawasemi, Map3DRealTrains.hohiKawasemiYamasemiRuns)
        XCTAssertEqual(kiha220, Map3DRealTrains.hohiKiha220Runs)
        XCTAssertEqual(kiha200, Map3DRealTrains.hohiKiha200Runs)
        XCTAssertEqual(ending([[kumamoto, oita]]).count, 6, "the Kyushu Odan's six")
        XCTAssertEqual(asoboy.count + kawasemi.count + kiha220.count + kiha200.count + 6, runs.count, "no run of another kind")

        for number in runs.indices {
            let expected: Map3DRealTrains.Formation
            if asoboy.contains(number) {
                expected = .init(key: Map3DKyushuAsoboy.key, cars: 4)
            } else if kawasemi.contains(number) {
                expected = .init(key: Map3DKyushuKawasemiYamasemi.key, cars: 2)
            } else if kiha220.contains(number) {
                expected = .init(key: Map3DKyushuKiha200.key220, cars: 1)
            } else if kiha200.contains(number) {
                expected = .init(key: Map3DKyushuKiha200.key, cars: 2)
            } else {
                expected = .init(key: Map3DKyushuKiha185.key, cars: 2)
            }
            let drawn = Map3DRealTrains.formation(of: line, system: "jrkyushu", place: "每日#E\(number)")
            XCTAssertEqual(drawn, expected, "run \(number)")
            let dayBefore = Map3DRealTrains.formation(of: line, system: "jrkyushu", place: "-每日#E\(number)")
            XCTAssertEqual(dayBefore.key, drawn.key, "run \(number) of the day before")
        }
        // The Relay Kamome keeps its two fleets.
        let relay = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "jrkyushu", id: "RK", name: ""))
        XCTAssertTrue(relay.runs.isEmpty)
    }

    /// Decision 1292: the front folding passenger door (1.78–2.46 m behind
    /// the nose) lights synchronously with the rear door at night, while
    /// the cab windshield (within 0.44 m of the nose) stays dark.
    func testNightWindowsLightFrontAndRearDoorsWhileKeepingCabDark() throws {
        let pack = Map3DModelPack.standard
        for (modelName, sign) in [
            ("set-kyushuKiha185-head", Float(1)),
            ("set-kyushuKiha185Far-head", Float(1)),
            ("set-kyushuKiha185-tail", Float(-1)),
            ("set-kyushuKiha185Far-tail", Float(-1)),
        ] {
            let carIndex = try XCTUnwrap(pack.index(of: modelName), modelName)
            let windowsIndex = try XCTUnwrap(pack.lights[carIndex]?.windows, modelName)
            let windows = pack.models[windowsIndex]
            let xs = windows.vertices.map { $0.x * sign }
            XCTAssertTrue(xs.contains { $0 > 8.15 && $0 < 9.0 }, "\(modelName): front folding door should light")
            XCTAssertTrue(xs.contains { $0 < -8.15 && $0 > -9.0 }, "\(modelName): rear folding door should light")
            XCTAssertFalse(xs.contains { $0 > 9.5 }, "\(modelName): cab windshield must stay dark")
        }
    }

    /// Decision 1328: the car is the studio's whole second round, none of
    /// its triangles lost on the way in; at night the saloon's windows and
    /// the doors' are lit (126 near and 80 far, as the studio's night
    /// record), the cab's own glass (all of it beyond 9.5 m from the car's
    /// middle) dark, at the front car and the back car turned round; by
    /// day the cab's glass is glass.
    func testTheSecondRoundsWindowsAndCabAtNight() throws {
        XCTAssertEqual(try XCTUnwrap(Map3DKyushuKiha185.model()).triangleCount, 4_418)
        XCTAssertEqual(try XCTUnwrap(Map3DKyushuKiha185.model(far: true)).triangleCount, 2_082)
        let cabGlass: [Bool: Int] = [false: 67, true: 59]
        for far in [false, true] {
            for m in Map3DTrainSet.kyushuKiha185(far: far).models() {
                let way: Float = m.name.hasSuffix("-head") ? 1 : -1
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), m.name).vertices
                XCTAssertEqual(panes.count / 3, far ? 80 : 126, "\(m.name): its lit windows")
                XCTAssertTrue(panes.allSatisfy { $0.x * way < 9.5 }, "\(m.name): the cab dark")
                var cab = 0
                for start in stride(from: 0, to: m.vertices.count, by: 3) where m.vertices[start].layer == Map3DVertex.trainGlass {
                    if (m.vertices[start].x + m.vertices[start + 1].x + m.vertices[start + 2].x) / 3 * way > 9.5 { cab += 1 }
                }
                XCTAssertEqual(cab, cabGlass[far]!, "\(m.name): the cab's glass is glass by day")
            }
        }
    }
}
