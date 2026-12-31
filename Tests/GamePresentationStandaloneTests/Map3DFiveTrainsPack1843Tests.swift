import XCTest
@testable import GameCore
@testable import GamePresentation

/// Decision 1843: five-train integration pack — Tokaido / Sanyo Shinkansen
/// N700A, Kagoshima City Tram 9500 type, Kumamoto City Tram 1200 / 1350 type,
/// Nagasaki Electric Tramway 200 / 211 / 300 type, and JR Kyushu 305 series.
final class Map3DFiveTrainsPack1843Tests: XCTestCase {
    // MARK: - 1. Shinkansen N700A

    func testN700ADecodesAtRealDimensionsAndExactTriangleCounts() throws {
        typealias Train = Map3DN700A
        let expected: [Train.Unit: (near: Int, far: Int, length: Float, height: Float)] = [
            .cab: (4_052, 1_974, 27.350, 3.670),
            .middle: (3_428, 1_348, 25.000, 3.670),
            .pantograph: (3_856, 1_680, 25.000, 4.520),
        ]
        for unit in Train.Unit.allCases {
            let spec = try XCTUnwrap(expected[unit])
            for far in [false, true] {
                let model = try XCTUnwrap(Train.model(unit, far: far), "\(unit) far=\(far)")
                XCTAssertEqual(model.triangleCount, far ? spec.far : spec.near, "\(unit) far=\(far)")
                XCTAssertEqual(model.length, spec.length, accuracy: 0.005, "\(unit) far=\(far)")
                XCTAssertEqual(model.maximum.y - model.minimum.y, 3.360, accuracy: 0.005, "\(unit) far=\(far)")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, "\(unit) far=\(far)")
                XCTAssertEqual(model.maximum.z, spec.height, accuracy: 0.01, "\(unit) far=\(far)")
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Train.meshPalette)), "\(unit) far=\(far)")
            }
        }
        // Fixed 16-car formation (404.700 m) with pantographs on cars 5 & 12 ([4, 11]).
        let pack = Map3DModelPack.standard
        let layout = try XCTUnwrap(pack.layout(forType: Train.key, count: 16))
        XCTAssertEqual(layout.count, 16)
        let totalLength = layout.reduce(Float(0)) { $0 + $1.length }
        XCTAssertEqual(totalLength, 404.700, accuracy: 0.05)
        XCTAssertEqual(pack.models[layout[0].model].name, "set-n700a-head")
        XCTAssertEqual(pack.models[layout[4].model].name, "set-n700a-panto")
        XCTAssertEqual(pack.models[layout[11].model].name, "set-n700a-pantoBack")
        XCTAssertEqual(pack.models[layout[15].model].name, "set-n700a-tail")
        // Pocket-door rigs on all 6 near roles.
        for role in ["head", "car", "panto", "carBack", "pantoBack", "tail"] {
            let idx = try XCTUnwrap(pack.index(of: "set-n700a-\(role)"), role)
            let rig = try XCTUnwrap(pack.doorRigs[idx], role)
            XCTAssertTrue(rig.slidesInside, role)
        }
    }

    func testN700ACabGlassStaysDarkAndOnlySaloonGlassLightsAtNight() throws {
        let pack = Map3DModelPack.unbaked
        for name in ["set-n700a-head", "set-n700a-tail", "set-n700aFar-head", "set-n700aFar-tail"] {
            let model = pack.models[try XCTUnwrap(pack.index(of: name), name)]
            let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), name)
            XCTAssertGreaterThanOrEqual(panes.triangleCount, 50, name)
            // Nose cab_glass occupies x ∈ [2.390, 8.932] on head ([-8.932, -2.390] on tail);
            // saloon glass stops at x ≤ 1.760 on head (≥ -1.760 on tail).
            for v in panes.vertices {
                if name.hasSuffix("-head") {
                    XCTAssertLessThanOrEqual(v.x, 1.80, "\(name): cab glass lit at x=\(v.x)")
                } else {
                    XCTAssertGreaterThanOrEqual(v.x, -1.80, "\(name): cab glass lit at x=\(v.x)")
                }
            }
        }
    }

    // MARK: - 2. Kyushu Classic High-Floor Streetcars

    func testKagoshima9500Kumamoto1200AndNagasaki300DecodeAndLightSaloonOnly() throws {
        struct TramCase {
            let key: String
            let near: Map3DModelPack.Model?
            let far: Map3DModelPack.Model?
            let palette: [UInt32]
            let nearTris: Int
            let farTris: Int
            let length: Float
            let width: Float
            let height: Float
            let cabReach: Float
            let nearWindowTris: Int
            let farWindowTris: Int
        }
        let cases: [TramCase] = [
            TramCase(key: Map3DKagoshimaTram9500.key, near: Map3DKagoshimaTram9500.model(), far: Map3DKagoshimaTram9500.model(far: true),
                     palette: Map3DKagoshimaTram9500.meshPalette, nearTris: 3_592, farTris: 1_792,
                     length: 12.500, width: 2.470, height: 4.450, cabReach: 0.80, nearWindowTris: 184, farWindowTris: 112),
            TramCase(key: Map3DKumamotoTram1200.key, near: Map3DKumamotoTram1200.model(), far: Map3DKumamotoTram1200.model(far: true),
                     palette: Map3DKumamotoTram1200.meshPalette, nearTris: 3_600, farTris: 1_796,
                     length: 12.000, width: 2.306, height: 4.450, cabReach: 0.65, nearWindowTris: 144, farWindowTris: 84),
            TramCase(key: Map3DNagasakiTram300.key, near: Map3DNagasakiTram300.model(), far: Map3DNagasakiTram300.model(far: true),
                     palette: Map3DNagasakiTram300.meshPalette, nearTris: 3_600, farTris: 1_796,
                     length: 11.000, width: 2.260, height: 4.350, cabReach: 0.75, nearWindowTris: 84, farWindowTris: 84),
        ]
        let unbaked = Map3DModelPack.unbaked
        let pack = Map3DModelPack.standard
        for tram in cases {
            let near = try XCTUnwrap(tram.near, tram.key)
            let far = try XCTUnwrap(tram.far, tram.key)
            XCTAssertEqual(near.triangleCount, tram.nearTris, tram.key)
            XCTAssertEqual(far.triangleCount, tram.farTris, tram.key)
            for (model, tag) in [(near, "near"), (far, "far")] {
                XCTAssertEqual(model.length, tram.length, accuracy: 0.005, "\(tram.key) \(tag)")
                XCTAssertEqual(model.maximum.y - model.minimum.y, tram.width, accuracy: 0.005, "\(tram.key) \(tag)")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, "\(tram.key) \(tag)")
                XCTAssertEqual(model.maximum.z, tram.height, accuracy: 0.01, "\(tram.key) \(tag)")
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(tram.palette)), "\(tram.key) \(tag)")
            }
            for suffix in ["single", "head"] {
                let modelName = "set-\(tram.key)-\(suffix)"
                XCTAssertEqual(Map3DTrainLights.cabReach(for: modelName), tram.cabReach, accuracy: 0.001, modelName)
                let idx = try XCTUnwrap(pack.index(of: modelName), modelName)
                XCTAssertNotNil(pack.doorRigs[idx], "\(modelName) door rig")
            }
            for (name, expectedWindowTris) in [
                ("set-\(tram.key)-single", tram.nearWindowTris),
                ("set-\(tram.key)Far-single", tram.farWindowTris),
            ] {
                let model = unbaked.models[try XCTUnwrap(unbaked.index(of: name), name)]
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), name)
                XCTAssertEqual(panes.triangleCount, expectedWindowTris, name)
                for v in panes.vertices {
                    XCTAssertGreaterThan(v.x, model.minimum.x + tram.cabReach - 0.01, "\(name): rear cab lit")
                    XCTAssertLessThan(v.x, model.maximum.x - tram.cabReach + 0.01, "\(name): front cab lit")
                }
            }
        }
    }

    // MARK: - 3. JR Kyushu 305 series

    func testKyushu305DecodesSixCarFormationAndCabReach() throws {
        typealias Train = Map3DKyushu305
        let expected: [Train.Unit: (near: Int, far: Int, length: Float, height: Float)] = [
            .cab: (4_572, 1_774, 20.250, 4.050),
            .middle: (3_370, 1_334, 20.000, 4.050),
            .pantograph: (4_034, 1_798, 20.000, 4.650),
        ]
        for unit in Train.Unit.allCases {
            let spec = try XCTUnwrap(expected[unit])
            for far in [false, true] {
                let model = try XCTUnwrap(Train.model(unit, far: far), "\(unit) far=\(far)")
                XCTAssertEqual(model.triangleCount, far ? spec.far : spec.near, "\(unit) far=\(far)")
                XCTAssertEqual(model.length, spec.length, accuracy: 0.005, "\(unit) far=\(far)")
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.800, accuracy: 0.005, "\(unit) far=\(far)")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, "\(unit) far=\(far)")
                XCTAssertEqual(model.maximum.z, spec.height, accuracy: 0.01, "\(unit) far=\(far)")
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Train.meshPalette)), "\(unit) far=\(far)")
            }
        }
        // Fixed 6-car formation (120.500 m): cab, mid, panto, mid, panto, cab(turned).
        let pack = Map3DModelPack.standard
        let layout = try XCTUnwrap(pack.layout(forType: Train.key, count: 6))
        XCTAssertEqual(layout.count, 6)
        let totalLength = layout.reduce(Float(0)) { $0 + $1.length }
        XCTAssertEqual(totalLength, 120.500, accuracy: 0.05)
        XCTAssertEqual(layout.map { pack.models[$0.model].name }, [
            "set-kyushu305-head", "set-kyushu305-car", "set-kyushu305-panto",
            "set-kyushu305-car", "set-kyushu305-panto", "set-kyushu305-tail",
        ])
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-kyushu305-head"), 1.60, accuracy: 0.001)
        let unbaked = Map3DModelPack.unbaked
        for (name, expectedWindowTris) in [
            ("set-kyushu305-head", 232), ("set-kyushu305-tail", 232),
            ("set-kyushu305-car", 244), ("set-kyushu305-panto", 244),
        ] {
            let model = unbaked.models[try XCTUnwrap(unbaked.index(of: name), name)]
            let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model), name)
            XCTAssertEqual(panes.triangleCount, expectedWindowTris, name)
        }
    }

    // MARK: - 4. Cross-Cutting Wiring (Cabs, Electrification, Dioramas, Stories, Lines, Appearance Picker)

    func testAllFiveTrainsWireCabsElectrificationDioramaStoriesAndAppearanceOptions() throws {
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DN700A.key), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKagoshimaTram9500.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKumamotoTram1200.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DNagasakiTram300.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyushu305.key), .slim)

        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: Map3DN700A.key), .ac25k60Hz)
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: Map3DKagoshimaTram9500.key), .dc600Tramway)
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: Map3DKumamotoTram1200.key), .dc600Tramway)
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: Map3DNagasakiTram300.key), .dc600Tramway)
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: Map3DKyushu305.key), .dc1500Overhead)

        let keys = [Map3DN700A.key, Map3DKagoshimaTram9500.key, Map3DKumamotoTram1200.key,
                    Map3DNagasakiTram300.key, Map3DKyushu305.key]
        for key in keys {
            XCTAssertEqual(GarageDiorama.recommended(forKey: key), .japanShinkansen, key)
            XCTAssertNotNil(GarageTrainStories.curated[key], key)
            XCTAssertNotNil(Map3DShowcase.entry(key), key)
            for lang in DisplayLanguage.allCases {
                XCTAssertNotNil(RealLineStock.name(ofSet: key, in: lang), "\(key) \(lang)")
            }
        }

        // Airport Line runs JR Kyushu 305 on odd runs; Hakozaki Line never runs 305.
        let kuko = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "fksubway", id: "K", name: "K"))
        let hakozaki = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "fksubway", id: "H", name: "H"))
        XCTAssertEqual(kuko.alternate, Map3DKyushu305.key)
        XCTAssertNil(hakozaki.alternate)

        // D1 Appearance Picker options resolve cleanly and pass integrity checks.
        for optionID in [
            "kyushu.hsr.n700a_16", "kansai.hsr.n700a_16", "kyushu.commuter.series305",
            "kyushu.tram.classic1200", "kyushu.tram.classic300", "kyushu.tram.classic9500",
        ] {
            XCTAssertNotNil(TrainAppearanceOverrideRegistry.option(id: optionID), optionID)
        }
        XCTAssertEqual(TrainAppearanceOverrideEngine.catalogIntegrityIssues(), [])
    }
}
