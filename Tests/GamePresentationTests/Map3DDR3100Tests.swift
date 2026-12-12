import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1099: the DR3100 diesel express and the 45DR1000 railcar,
/// the studio's own cars (``Map3DTRADiesel``), and the DR3100's real trains
/// on the real lines.
final class Map3DDR3100Tests: XCTestCase {
    private var operations: RealRailwayOperations {
        get throws { try XCTUnwrap(Map3DRealTrainsTests.railways?.operations) }
    }

    /// One or two cars are a 45DR1000, three or more the DR3100 set: its
    /// DR3100 cab car at the front, DR3150s between, the cab car turned
    /// round at the back, near and far.
    func testTheDieselExpressIsADR3100Set() throws {
        let pack = Map3DModelPack.standard
        func names(_ count: Int) -> [String] {
            (0..<count).compactMap { car in pack.modelIndex(forType: "dieselExpress", carIndex: car, count: count).map { pack.models[$0].name } }
        }
        XCTAssertEqual(Map3DTrainSet.set(forKey: "dieselExpress", count: 1)?.key, "dieselRailcar")
        XCTAssertEqual(Map3DTrainSet.set(forKey: "dieselExpress", count: 2)?.key, "dieselRailcar")
        for count in [3, 6, 9] { XCTAssertEqual(Map3DTrainSet.set(forKey: "dieselExpress", count: count)?.key, "dieselExpress", "\(count)") }
        XCTAssertEqual(names(3), ["set-dieselExpress-head", "set-dieselExpress-car", "set-dieselExpress-tail"])
        XCTAssertEqual(Map3DTrainSet.named("dieselExpress")?.far, "dieselExpressFar")
        XCTAssertNotNil(pack.models(forType: "dieselExpressFar"))

        for far in [false, true] {
            let suffix = far ? "Far" : ""
            func model(_ name: String) throws -> Map3DModelPack.Model {
                try XCTUnwrap(pack.models.first { $0.name == "set-\(name)" }, name)
            }
            let head = try model("dieselExpress\(suffix)-head"), middle = try model("dieselExpress\(suffix)-car")
            let tail = try model("dieselExpress\(suffix)-tail"), railcar = try model("dieselRailcar\(suffix)-head")
            let cab = try XCTUnwrap(Map3DTRADiesel.model(.dr3100Cab, far: far))
            let trailer = try XCTUnwrap(Map3DTRADiesel.model(.dr3150Middle, far: far))
            let dr1000 = try XCTUnwrap(Map3DTRADiesel.model(.dr1000, far: far))
            XCTAssertEqual(head.vertices.count, cab.vertices.count)
            XCTAssertEqual(middle.vertices.map { [$0.x, $0.y, $0.z] }, trailer.vertices.map { [$0.x, $0.y, $0.z] }, "the DR3150 between")
            XCTAssertEqual(tail.vertices.count, cab.vertices.count)
            XCTAssertEqual(railcar.vertices.count, dr1000.vertices.count)
            // The cab (its lamps) at the front of the head car, at the back
            // of the tail.
            let lens: Set = [Map3DTRADiesel.headLamp, Map3DTRADiesel.tailLamp]
            let cars = try XCTUnwrap(Map3DTrainSet.named("dieselExpress\(suffix)")).build()
            let headLenses = try XCTUnwrap(cars.head).vertices.filter { lens.contains($0.color) }.map(\.x)
            let tailLenses = try XCTUnwrap(cars.tail).vertices.filter { lens.contains($0.color) }.map(\.x)
            XCTAssertTrue(!headLenses.isEmpty && headLenses.allSatisfy { $0 > 9 }, "\(far): the head's cab at its front")
            XCTAssertTrue(!tailLenses.isEmpty && tailLenses.allSatisfy { $0 < -9 }, "\(far): the tail's cab at its back")
            // The DR3150 has no lamps; the express's cars are the same
            // width, the 45DR1000 some 20 cm narrower.
            XCTAssertFalse(trailer.vertices.contains { $0.color == Map3DTRADiesel.headLamp || $0.color == Map3DTRADiesel.tailLamp })
            XCTAssertEqual(cab.maximum.y - cab.minimum.y, 2.886, accuracy: 0.002)
            XCTAssertEqual(trailer.maximum.y - trailer.minimum.y, 2.886, accuracy: 0.002)
            XCTAssertEqual(dr1000.maximum.y - dr1000.minimum.y, 2.690, accuracy: 0.002)
        }
    }

    /// The studio's six cars decode at its triangle counts (nothing lost),
    /// on the rail, at the real cars' lengths and heights, the far ones
    /// under half the near ones, in the palette's colours only.
    func testTheStudioCarsDecodeAtTheirSizes() throws {
        let specs: [(Map3DTRADiesel.Unit, near: Int, far: Int, length: Float)] = [
            // Decision 1328: the studio's second round, the windows split by mullions.
            (.dr3100Cab, 4014, 1968, 20.274), (.dr3150Middle, 3116, 1420, 20.274), (.dr1000, 4468, 2172, 19.774),
        ]
        let palette = Set(Map3DTRADiesel.meshPalette)
        for (unit, nearCount, farCount, length) in specs {
            let near = try XCTUnwrap(Map3DTRADiesel.model(unit)), far = try XCTUnwrap(Map3DTRADiesel.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, nearCount, unit.rawValue)
            XCTAssertEqual(far.triangleCount, farCount, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for model in [near, far] {
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.x - model.minimum.x, length, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.z, 4.07, accuracy: 0.03, model.name)
                XCTAssertTrue(model.vertices.allSatisfy { palette.contains($0.color) }, model.name)
                XCTAssertTrue(model.vertices.contains { $0.layer == Map3DVertex.trainGlass }, "\(model.name): its windows light")
            }
        }
    }

    /// The white lamps glow only at the train's front, the red only at its
    /// back; a car between shows none, and a 45DR1000 alone shows both.
    func testTheLampsAtTheTrainsEnds() throws {
        // The sets' own cars: the pack takes a running car's lamps out
        // into its lights (decision 449).
        func glowing(_ model: Map3DModelPack.Model?) throws -> (white: [Float], red: [Float]) {
            let lit = try XCTUnwrap(model).vertices.filter { $0.layer == Map3DVertex.glowing }
            return (lit.filter { $0.color == Map3DTRADiesel.headLamp }.map(\.x), lit.filter { $0.color == Map3DTRADiesel.tailLamp }.map(\.x))
        }
        for key in ["dieselExpress", "dieselExpressFar", "dieselRailcar", "dieselRailcarFar"] {
            let cars = try XCTUnwrap(Map3DTrainSet.named(key), key).build()
            let head = try glowing(cars.head), tail = try glowing(cars.tail), middle = try glowing(cars.middle)
            XCTAssertFalse(head.white.isEmpty, key)
            XCTAssertTrue(head.white.allSatisfy { $0 > 9 } && head.red.isEmpty, key)
            XCTAssertFalse(tail.red.isEmpty, key)
            XCTAssertTrue(tail.red.allSatisfy { $0 < -9 } && tail.white.isEmpty, key)
            XCTAssertTrue(middle.white.isEmpty && middle.red.isEmpty, key)
        }
        for key in ["dieselRailcar", "dieselRailcarFar"] {
            let single = try glowing(try XCTUnwrap(Map3DTrainSet.named(key), key).build().single)
            XCTAssertTrue(!single.white.isEmpty && single.white.allSatisfy { $0 > 9 }, key)
            XCTAssertTrue(!single.red.isEmpty && single.red.allSatisfy { $0 < -9 }, key)
        }
    }

    /// Decision 825: the DR1000 railcar and the DR3100 are drawn as their
    /// far sets from 500 m out (``Map3DTrainSet/nearOnly``), not their
    /// near cars as far as 900 m (MODEL-AGE §2.4).
    func testTheirFarSetsAreDrawnFrom500Metres() throws {
        let pack = Map3DModelPack.standard
        XCTAssertTrue(Map3DTrainSet.nearOnly.isSuperset(of: ["dieselRailcar", "dieselExpress"]))
        for (code, count, farKey) in [("dieselExpress", 3, "dieselExpressFar"), ("dieselExpress", 2, "dieselRailcarFar"), ("dieselExpress", 1, "dieselRailcarFar")] {
            let near = try XCTUnwrap(pack.modelIndex(forType: code, carIndex: 0, count: count))
            XCTAssertEqual(pack.model(near, forType: code, count: count, at: 300), near, "\(count) cars at 300 m")
            let far = try XCTUnwrap(pack.model(near, forType: code, count: count, at: 700), "\(count) cars at 700 m")
            XCTAssertTrue(pack.models[far].name.hasPrefix("set-\(farKey)-"), "\(count) cars at 700 m: \(pack.models[far].name)")
            XCTAssertNil(pack.model(near, forType: code, count: count, at: 950), "\(count) cars at 950 m")
        }
    }

    /// The trains the DR3100 runs: 209, 221, 238 and 246, Shulin to
    /// Hualien, every day of the TRA's week (decision 532's
    /// `tra-schedule.json`, which took over decision 511's own file).
    func testItsTrains() throws {
        let week = try XCTUnwrap(try operations.weekSchedule(forSystem: RealTrainTraffic.traSchedule))
        let trains = week.trains.filter { $0.model == "自強(D31)" }
        XCTAssertEqual(trains.map(\.number).sorted(), ["209", "221", "238", "246"])
        for train in trains {
            XCTAssertEqual(train.dayBits, 0xFF, train.number)
            XCTAssertEqual(Set([train.stops.first?.name, train.stops.last?.name]), ["樹林", "花蓮"], train.number)
        }
    }

    /// They run on the three lines they take, each day, among those lines'
    /// own trains, drawn as the DR3100's three cars; the other trains as
    /// their own models.
    func testTheyRunOnTheRealLines() throws {
        let operations = try operations
        let traffic = RealTrainTraffic(operations: operations) { _ in true }
        let wednesday = RealServiceDay(weekday: 3), tuesday = RealServiceDay(weekday: 2)
        func dr3100(on line: RealTrainTraffic.Line) -> Set<String> {
            guard case .week(let days) = line.schedule else { return [] }
            let runs = days[RealWeekTimetable.bit(of: wednesday)]
            return Set(runs.runs.indices.map(runs.key).filter { $0.hasPrefix("自強(D31)#") })
        }
        let withDR3100 = traffic.lines.filter { !dr3100(on: $0).isEmpty }
        XCTAssertEqual(Set(withDR3100.map(\.line.id)), ["縱貫線北段", "宜蘭線", "北迴線"])
        for line in withDR3100 { XCTAssertEqual(dr3100(on: line).count, 4, line.line.id) }

        // 209 halfway between Hualien and Su'aoxin: on the North-link line.
        let week = try XCTUnwrap(operations.weekSchedule(forSystem: RealTrainTraffic.traSchedule))
        let train = try XCTUnwrap(week.trains.first { $0.number == "209" })
        let hualien = try XCTUnwrap(train.stops.first { $0.name == "花蓮" }), suaoxin = try XCTUnwrap(train.stops.first { $0.name == "蘇澳新" })
        let second = Double(hualien.departure + suaoxin.arrival) / 2
        let northLink = try XCTUnwrap(traffic.lines.first { $0.line.id == "北迴線" })
        let places = traffic.places(of: northLink, at: second, on: wednesday, dayBefore: tuesday)
        XCTAssertEqual(places.filter { $0.key == "自強(D31)#209" }.count, 1)

        let local = Map3DRealTrains.formation(system: "tra", line: northLink.line)
        for place in places {
            let formation = Map3DRealTrains.formation(of: local, system: "tra", place: place.key)
            if place.key.hasPrefix("自強(D31)#") {
                XCTAssertEqual(formation, .init(key: "dieselExpress", cars: 3))
                XCTAssertEqual(Map3DTrainSet.set(forKey: formation.key, count: formation.cars)?.key, "dieselExpress")
            }
        }
        XCTAssertEqual(Map3DRealTrains.formation(of: local, system: "tra", place: "-自強(D31)#221"), .init(key: "dieselExpress", cars: 3),
                       "one from the day before")
    }

    /// Decision 1328: at night every saloon and passenger door window is
    /// lit, as the studio's night record (the DR3100 60, the DR3150 72,
    /// the 45DR1000 48, near and far), the cab's own glass dark (the
    /// DR3100's beyond 7.3 m ahead of its middle, the 45DR1000's beyond
    /// 8.5 m at each end); by day the cab's glass is glass.
    func testTheSecondRoundsWindowsAndCabAtNight() throws {
        // (lit windows, the cab's glass, where it begins, which way its
        // cab faces: +1 front, -1 back, 0 both ends; the DR3150 has none)
        let counts: [String: (Int, Int, Float, Float)] = [
            "dieselExpress-head": (60, 14, 7.3, 1), "dieselExpress-car": (72, 0, 9.0, 1), "dieselExpress-tail": (60, 14, 7.3, -1),
            "dieselRailcar-head": (48, 20, 8.5, 0), "dieselRailcar-car": (48, 20, 8.5, 0), "dieselRailcar-tail": (48, 20, 8.5, 0),
            "dieselRailcar-single": (48, 20, 8.5, 0),
        ]
        for (key, express) in [("dieselExpress", true), ("dieselRailcar", false), ("dieselExpressFar", true), ("dieselRailcarFar", false)] {
            let models = try XCTUnwrap(Map3DTrainSet.named(key), key).models()
            XCTAssertEqual(models.count, express ? 3 : 4, key)
            for m in models {
                let role = String(m.name.split(separator: "-").last!)
                let count = try XCTUnwrap(counts[(express ? "dieselExpress-" : "dieselRailcar-") + role], m.name)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), m.name).vertices
                XCTAssertEqual(panes.count / 3, count.0, "\(m.name): its lit windows")
                // How far toward a cab end `x` is.
                func ahead(_ x: Float) -> Float { count.3 == 0 ? abs(x) : x * count.3 }
                if count.1 > 0 { XCTAssertTrue(panes.allSatisfy { ahead($0.x) < count.2 }, "\(m.name): the cab dark") }
                var cab = 0
                for start in stride(from: 0, to: m.vertices.count, by: 3) where m.vertices[start].layer == Map3DVertex.trainGlass {
                    if ahead((m.vertices[start].x + m.vertices[start + 1].x + m.vertices[start + 2].x) / 3) > count.2 { cab += 1 }
                }
                XCTAssertEqual(cab, count.1, "\(m.name): the cab's glass is glass by day")
            }
        }
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-dieselRailcarFar-single"), 1.5)
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-dieselExpress-head"), Map3DTrainLights.cabReach)
    }
}
