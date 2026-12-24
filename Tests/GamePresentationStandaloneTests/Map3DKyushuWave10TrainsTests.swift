import XCTest
@testable import GamePresentation

/// Decision 1116: the studio's Nagasaki and Kagoshima trams and three of
/// JR Kyushu's sightseeing trains (``Map3DNagasakiTram``,
/// ``Map3DKagoshimaTram``, ``Map3DKyushuTamatebako``,
/// ``Map3DKyushuYufuinNoMori``, ``Map3DKyushuAsoboy``).
final class Map3DKyushuWave10TrainsTests: XCTestCase {
    /// Each tram decodes near and far at the real tram's length, on the
    /// rail, the far one less than half the near one, in its own
    /// palette's colours.
    func testTheTramsDecodeAtTheirRealSize() throws {
        for unit in Map3DNagasakiTram.Unit.allCases {
            let near = try XCTUnwrap(Map3DNagasakiTram.model(unit)), far = try XCTUnwrap(Map3DNagasakiTram.model(unit, far: true))
            for (model, label) in [(near, "\(unit) near"), (far, "\(unit) far")] {
                XCTAssertEqual(model.length, unit.length, accuracy: 0.02, label)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.3, accuracy: 0.02, label)
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.03, label)
                XCTAssertEqual(model.maximum.z, 4.5, accuracy: 0.02, "\(label): the raised pantograph")
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Map3DNagasakiTram.meshPalette)), label)
            }
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount + 200, "\(unit)")
        }
        for unit in Map3DKagoshimaTram.Unit.allCases {
            let near = try XCTUnwrap(Map3DKagoshimaTram.model(unit)), far = try XCTUnwrap(Map3DKagoshimaTram.model(unit, far: true))
            for (model, label) in [(near, "\(unit) near"), (far, "\(unit) far")] {
                XCTAssertEqual(model.length, unit.length, accuracy: 0.02, label)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.45, accuracy: 0.05, label)
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.03, label)
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Map3DKagoshimaTram.meshPalette)), label)
            }
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount + 200, "\(unit)")
        }
    }

    /// Each type wears its own colours: the 3000 its aqua band, the 5000
    /// its red, the 6000 its spring green; the Kagoshima trams their
    /// yellow, the 7500 its green band.
    func testEachTypeWearsItsOwnColours() throws {
        func colours(_ model: Map3DModelPack.Model?) throws -> Set<UInt32> { Set(try XCTUnwrap(model).vertices.map(\.color)) }
        XCTAssertTrue(try colours(Map3DNagasakiTram.model(.type3000)).contains(Map3DPalette.nagasakiAqua))
        XCTAssertTrue(try colours(Map3DNagasakiTram.model(.type5000)).contains(Map3DPalette.nagasakiRed))
        XCTAssertTrue(try colours(Map3DNagasakiTram.model(.type6000)).contains(Map3DPalette.nagasakiSpring))
        for unit in Map3DKagoshimaTram.Unit.allCases {
            XCTAssertTrue(try colours(Map3DKagoshimaTram.model(unit)).contains(Map3DPalette.kagoshimaYellow), "\(unit)")
        }
        XCTAssertTrue(try colours(Map3DKagoshimaTram.model(.type7500)).contains(Map3DPalette.kagoshimaGreen))
        XCTAssertTrue(try colours(Map3DKyushuTamatebako.model(.first)).contains(Map3DPalette.tamatebakoBlack))
        XCTAssertTrue(try colours(Map3DKyushuYufuinNoMori.model(.cab)).contains(Map3DPalette.yufuinGreen))
    }

    /// The sightseeing trains' cars decode near and far on the 1,067 mm
    /// gauge's rail at their real lengths, and their sets are as many cars
    /// as the real trains: two, five and four.
    func testTheSightseeingTrains() throws {
        let cars: [(Map3DModelPack.Model?, Map3DModelPack.Model?, Float, String)] =
            Map3DKyushuTamatebako.Unit.allCases.map { (Map3DKyushuTamatebako.model($0), Map3DKyushuTamatebako.model($0, far: true), 21.3, $0.rawValue) }
            + Map3DKyushuYufuinNoMori.Unit.allCases.map {
                (Map3DKyushuYufuinNoMori.model($0), Map3DKyushuYufuinNoMori.model($0, far: true), $0 == .cab ? 22.48 : 21.3, $0.rawValue)
            }
            + Map3DKyushuAsoboy.Unit.allCases.map {
                (Map3DKyushuAsoboy.model($0), Map3DKyushuAsoboy.model($0, far: true), $0 == .cab ? 21.7 : 21.3, $0.rawValue)
            }
        for (near, far, length, name) in cars {
            for model in [try XCTUnwrap(near, name), try XCTUnwrap(far, name)] {
                XCTAssertEqual(model.length, length, accuracy: 0.05, name)
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.03, name)
            }
        }
        for (key, count) in [(Map3DKyushuTamatebako.key, 2), (Map3DKyushuYufuinNoMori.key, 5), (Map3DKyushuAsoboy.key, 4)] {
            XCTAssertEqual(Map3DTrainSet.named(key)?.fixedCars, count, key)
            XCTAssertEqual(Map3DShowcase.entry(key)?.defaultCars, count, key)
        }
    }

    /// The Nagasaki lines' trains are the three types, one in four the
    /// 3000, two the 5000, one the 6000, by their numbers, where the
    /// Kumamoto tram stood in for them; and they are named so.
    func testTheNagasakiLinesRunTheThreeTypes() throws {
        for id in ["1", "3"] {
            let formation = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "nagasakitram", id: id, name: ""), id)
            XCTAssertEqual(formation.key, Map3DNagasakiTram.lineKey, id)
            XCTAssertEqual(formation.cars, 1, id)
            XCTAssertTrue(formation.runsFollowTrainNumber, id)
            XCTAssertEqual(formation.runs[2]?.key, Map3DNagasakiTram300.key, id)
        }
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "nagasakitram", id: "1", name: ""))
        let drawn = (0..<8).map { Map3DRealTrains.formation(of: line, system: "nagasakitram", number: $0).key }
        XCTAssertEqual(drawn, ["nagasakiTram3000", "nagasakiTram5000", "nagasakiTram300", "nagasakiTram6000",
                               "nagasakiTram3000", "nagasakiTram5000", "nagasakiTram300", "nagasakiTram6000"])
        XCTAssertEqual(RealLineStock.name(ofSet: "nagasakiTram6000", in: .traditionalChinese), "長崎電氣軌道 6000 形")
        XCTAssertEqual(RealLineStock.name(ofSet: "nagasakiTram3000", in: .japanese), "長崎電気軌道 3000形")
        XCTAssertEqual(RealLineStock.lineName(ofSet: Map3DNagasakiTram.lineKey, in: .english), "Nagasaki Tram 3000 / 5000 / 6000 types")
    }

    /// KAGOSHIMA-TRAM-MODEL (decision 1119's later note) & decision 1843:
    /// the Kagoshima lines run all four types (1000, 7000, 9500 and 7500).
    func testTheKagoshimaLinesRunTheThreeTypes() throws {
        for id in ["1", "2"] {
            let formation = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "kagoshimatram", id: id, name: ""), id)
            XCTAssertEqual(formation.key, Map3DKagoshimaTram.lineKey, id)
            XCTAssertEqual(formation.cars, 1, id)
            XCTAssertTrue(formation.runsFollowTrainNumber, id)
            XCTAssertEqual(formation.runs[2]?.key, Map3DKagoshimaTram9500.key, id)
        }
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "kagoshimatram", id: "1", name: ""))
        let drawn = (0..<8).map { Map3DRealTrains.formation(of: line, system: "kagoshimatram", number: $0).key }
        XCTAssertEqual(drawn, ["kagoshimaTram1000", "kagoshimaTram7000", "kagoshimaTram9500", "kagoshimaTram7500",
                               "kagoshimaTram1000", "kagoshimaTram7000", "kagoshimaTram9500", "kagoshimaTram7500"])
        XCTAssertEqual(RealLineStock.name(ofSet: "kagoshimaTram7000", in: .traditionalChinese), "鹿兒島市電 7000 形")
        XCTAssertEqual(RealLineStock.name(ofSet: "kagoshimaTram7500", in: .japanese), "鹿児島市電 7500形")
        XCTAssertEqual(RealLineStock.lineName(ofSet: Map3DKagoshimaTram.lineKey, in: .english),
                       "Kagoshima City Tram 1000 / 7000 / 7500 types")
    }

    /// Decision 1689: the Yufuin no Mori's third round, none of its
    /// triangles lost on the way in. Its cab glass is the saloon's colour
    /// in its own palette index, never lit: at night a cab car lights its
    /// 64 saloon and passenger-door panes near and far, the middle car its
    /// 72, the buffet car its 58.
    func testYufuinNoMoriThirdRoundsWindowsAtNight() throws {
        typealias Train = Map3DKyushuYufuinNoMori
        let triangles: [Train.Unit: (Int, Int)] = [.cab: (4_746, 2_158), .middle: (2_896, 1_224), .buffet: (2_984, 1_344)]
        for unit in Train.Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Train.model(unit, far: far))
                XCTAssertEqual(model.triangleCount, far ? triangles[unit]!.1 : triangles[unit]!.0, "\(unit) far=\(far)")
            }
        }
        XCTAssertEqual(Train.meshPalette.count, 9)
        XCTAssertEqual(Train.meshPalette[Train.cabGlassIndex], Map3DTrainStyle.glass)
        let windows: [String: Int] = ["head": 64, "tail": 64, "car": 72, "centre": 58]
        for far in [false, true] {
            for m in Map3DTrainSet.kyushuYufuinNoMori(far: far).models() {
                let role = String(m.name.split(separator: "-").last!)
                let count = try XCTUnwrap(windows[role], m.name)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), m.name)
                XCTAssertEqual(panes.triangleCount, count, "\(m.name): its lit windows")
            }
        }
    }

    /// Decision 1292: the ASO BOY!'s high-deck cab side windows (more
    /// than 4 m behind the nose, z = 3.61–3.95 m) stay dark at night
    /// while its 1F saloon windows light.
    func testAsoboyCabDeckWindowsStayDarkAtNight() throws {
        let pack = Map3DModelPack.standard
        for modelName in [
            "set-kyushuAsoboy-head",
            "set-kyushuAsoboy-tail",
            "set-kyushuAsoboyFar-head",
            "set-kyushuAsoboyFar-tail",
        ] {
            let carIndex = try XCTUnwrap(pack.index(of: modelName), modelName)
            let windowsIndex = try XCTUnwrap(pack.lights[carIndex]?.windows, modelName)
            let windows = pack.models[windowsIndex]
            let maxZ = try XCTUnwrap(windows.vertices.map(\.z).max(), modelName)
            XCTAssertLessThan(maxZ, 3.2, "\(modelName): 2F cab side windows must stay dark")
            XCTAssertGreaterThanOrEqual(windows.triangleCount, 70, "\(modelName): 1F saloon windows still light")
        }
    }

    /// Decision 1328: the ASO BOY!'s second round, none of its triangles
    /// lost on the way in. At night every side window of the saloon, the
    /// downstairs panorama and the doors is lit (84 on a cab car near and
    /// far, 92 and 76 on the second car, 92 and 84 on the third), the
    /// upstairs cab's windows, their own palette index in the trains'
    /// dark, never.
    func testAsoboySecondRoundsWindowsAtNight() throws {
        let triangles: [Map3DKyushuAsoboy.Unit: (Int, Int)] = [.cab: (4_516, 2_106), .middle: (3_716, 1_268), .third: (4_032, 1_356)]
        for unit in Map3DKyushuAsoboy.Unit.allCases {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DKyushuAsoboy.model(unit, far: far))
                XCTAssertEqual(model.triangleCount, far ? triangles[unit]!.1 : triangles[unit]!.0, "\(unit) far=\(far)")
            }
        }
        XCTAssertEqual(Map3DKyushuAsoboy.meshPalette[Map3DKyushuAsoboy.cabGlassIndex], Map3DPalette.dark)
        XCTAssertEqual(Map3DKyushuAsoboy.meshPalette[Map3DKyushuAsoboy.doorIndex], Map3DPalette.tileWhite)
        let windows: [String: (Int, Int)] = ["head": (84, 84), "tail": (84, 84), "car": (92, 76), "centre": (92, 84)]
        for far in [false, true] {
            let models = Map3DTrainSet.kyushuAsoboy(far: far).models()
            for m in models {
                let role = String(m.name.split(separator: "-").last!)
                let count = try XCTUnwrap(windows[role], m.name)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), m.name)
                XCTAssertEqual(panes.triangleCount, far ? count.1 : count.0, "\(m.name): its lit windows")
            }
        }
    }
}
