@testable import GamePresentation
import GameCore
import XCTest

/// Decision 929: Pingxi's and Rinan's stations are the studio's own models;
/// decision 932: Jingtong's and Checheng's too; decision 937: Shanjia's and
/// Shifen's too; decision 945: Hexing's and Neiwan's, Ershui's and
/// Shuili's, and Ruifang's too.
final class Map3DStudioStationsTests: XCTestCase {
    private func station(_ id: String) throws -> Map3DStationKit.Station {
        try XCTUnwrap(Map3DStationKit.stations.first { $0.id == id })
    }

    /// The same station under another id, so drawn by its profile's
    /// recipe: since decision 937 every `heritage` station of the catalog
    /// has the studio's model.
    private func recipeTwin(of id: String) throws -> Map3DStationKit.Station {
        let s = try station(id)
        return Map3DStationKit.Station(id: s.id + "-recipe", name: s.name, system: s.system, latitude: s.latitude,
                                       longitude: s.longitude, lines: s.lines, profile: s.profile, tier: s.tier,
                                       seed: s.seed, planned: s.planned, isLandmark: s.isLandmark)
    }

    /// Each model decodes at the studio's triangle counts and bounds, on
    /// the ground, in its palette's colours only.
    func testTheModelsDecode() throws {
        let expected: [Map3DStudioStation: (near: Int, far: Int, length: Float, height: Float)] = [
            .pingxi: (3452, 592, 26, 7.4), .rinan: (2956, 864, 16.4, 6.66),
            .shanjia: (3140, 476, 41.75, 18.5), .shifen: (2132, 640, 45, 6.25),
            .jingtong: (1612, 736, 19.02, 5.85), .checheng: (2980, 724, 25.68, 8.8),
            .hexing: (1476, 648, 12.06, 5.26), .neiwan: (1864, 748, 24.36, 9.04),
            .ershui: (2454, 1022, 26.0, 5.4), .shuili: (2910, 1050, 24.0, 9.6),
            .ruifang: (1720, 806, 28.0, 8.1),
            .hsinchu: (3536, 1496, 46.0, 20.5), .taichungOld: (3532, 1472, 58.0, 19.2),
            .dongshan: (3604, 1408, 80.0, 15.2), .chishang: (2012, 868, 52.0, 11.2),
            .tainan: (3528, 1492, 51.0, 14.2), .chiayi: (3584, 1488, 64.7, 14.0),
            .beimen: (1772, 484, 16.5, 6.2),
            .zhuifen: (2568, 1016, 20.42, 7.2), .baoan: (2204, 800, 21.1, 6.8),
            .jiji: (2532, 1168, 24.84, 6.6),
            .guanshanOld: (2894, 1094, 20.0, 7.6), .fuli: (1844, 864, 28.0, 9.2),
            .yuli: (2418, 1082, 34.0, 9.6),
            .ruisui: (2476, 866, 34.0, 9.6), .guangfu: (2792, 1176, 53.4, 9.2),
            .fenglin: (2236, 1008, 77.5, 8.8), .zhiben: (2976, 1084, 50.74, 8.0),
            .fangliao: (2988, 1124, 65.4, 11.4),
            .chaozhou: (3756, 1744, 97.36, 18.8),
            .pingtung: (3916, 1788, 100.0, 21.5),
            .taimali: (2984, 1180, 56.8, 9.6),
            .dawu: (2744, 1188, 23.24, 12.8),
            .changhua: (2819, 1295, 73.72, 12.8),
            .yuanlin: (3982, 1788, 100.0, 17.5),
            .douliu: (3848, 1768, 38.48, 16.2),
            .xinying: (1990, 976, 76.2, 15.2),
            .fengyuan: (4552, 2096, 120.0, 19.5),
            .miaoli: (4480, 2000, 82.8, 15.2),
        ]
        for own in Map3DStudioStation.allCases {
            let want = try XCTUnwrap(expected[own])
            let near = try XCTUnwrap(own.model()), far = try XCTUnwrap(own.model(far: true))
            XCTAssertEqual(near.triangleCount, want.near, own.name)
            XCTAssertEqual(far.triangleCount, want.far, own.name)
            for model in [near, far] {
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, own.name)
                XCTAssertEqual(model.maximum.x - model.minimum.x, want.length, accuracy: 0.05, own.name)
                XCTAssertEqual(model.maximum.z, want.height, accuracy: 0.05, own.name)
                XCTAssertTrue(model.vertices.allSatisfy { own.meshPalette.contains($0.color) }, own.name)
            }
        }
        // Pingxi's dark railings; Rinan's panes the dark ones, not Pingxi's.
        XCTAssertTrue(try XCTUnwrap(Map3DStudioStation.pingxi.model()).vertices.contains { $0.color == Map3DPingxiStation.railWood })
        let rinan = try XCTUnwrap(Map3DStudioStation.rinan.model())
        XCTAssertTrue(rinan.vertices.contains { $0.color == Map3DDepotFacilities.glass })
        XCTAssertFalse(rinan.vertices.contains { $0.color == Map3DPalette.glazing })
    }

    /// The catalog's two stations, and no other, draw their own model.
    func testOnlyTheirStationsDrawThem() throws {
        XCTAssertEqual(try station("station-tra_sched-a5dcd0a9").name, "平溪")
        XCTAssertEqual(try station("station-tra_sched-333125bf").name, "日南")
        XCTAssertEqual(try station("station-tra_sched-6dd93a9d").name, "山佳")
        XCTAssertEqual(try station("station-tra_sched-683ebb50").name, "十分")
        XCTAssertEqual(try station("station-tra_sched-b2e8d7d9").name, "菁桐")
        XCTAssertEqual(try station("station-tra_sched-49f63912").name, "車埕")
        XCTAssertEqual(try station("station-tra_sched-23c52cff").name, "合興")
        XCTAssertEqual(try station("station-tra_sched-9d27c592").name, "內灣")
        XCTAssertEqual(try station("station-tra_sched-d598592a").name, "二水")
        XCTAssertEqual(try station("station-tra_sched-7ee31358").name, "水里")
        XCTAssertEqual(try station("station-tra_sched-ed6aa4c3").name, "瑞芳")
        XCTAssertEqual(try station("station-tra_sched-da5483c7").name, "新竹")
        XCTAssertEqual(try station("station-tra_sched-0b0fb06e").name, "臺中")
        XCTAssertEqual(try station("station-tra_sched-e85b9104").name, "冬山")
        XCTAssertEqual(try station("station-tra_sched-a34d8a41").name, "池上")
        XCTAssertEqual(try station("station-tra_sched-b726cd9e").name, "臺南")
        XCTAssertEqual(try station("station-tra_sched-5494e246").name, "嘉義")
        XCTAssertEqual(try station("station-afr_sched-6504d927").name, "北門")
        XCTAssertEqual(try station("station-tra_sched-3acfda8b").name, "追分")
        XCTAssertEqual(try station("station-tra_sched-7711185c").name, "保安")
        XCTAssertEqual(try station("station-tra_sched-29dab41a").name, "集集")
        XCTAssertEqual(try station("station-tra_sched-d399d60f").name, "關山")
        XCTAssertEqual(try station("station-tra_sched-a040f676").name, "富里")
        XCTAssertEqual(try station("station-tra_sched-7d7ee06e").name, "玉里")
        XCTAssertEqual(try station("station-tra_sched-db8a829d").name, "瑞穗")
        XCTAssertEqual(try station("station-tra_sched-25fe06cf").name, "光復")
        XCTAssertEqual(try station("station-tra_sched-9a91e508").name, "鳳林")
        XCTAssertEqual(try station("station-tra_sched-db04a72b").name, "知本")
        XCTAssertEqual(try station("station-tra_sched-971e757f").name, "枋寮")
        XCTAssertEqual(try station("station-tra_sched-5c861937").name, "潮州")
        XCTAssertEqual(try station("station-tra_sched-7106c6c3").name, "屏東")
        XCTAssertEqual(try station("station-tra_sched-d5c25f67").name, "太麻里")
        XCTAssertEqual(try station("station-tra_sched-90cbc82d").name, "大武")
        XCTAssertEqual(try station("station-tra_sched-31236ad5").name, "彰化")
        XCTAssertEqual(try station("station-tra_sched-7a9dd77a").name, "員林")
        XCTAssertEqual(try station("station-tra_sched-d0fb15e0").name, "斗六")
        XCTAssertEqual(try station("station-tra_sched-37e750cd").name, "新營")
        XCTAssertEqual(try station("station-tra_sched-388c1855").name, "豐原")
        XCTAssertEqual(try station("station-tra_sched-dfa4984b").name, "苗栗")
        for own in Map3DStudioStation.allCases {
            var kit = StationKitBuilder()
            kit.house(try station(own.rawValue))
            let model = try XCTUnwrap(own.model())
            if own.keepsKitForecourt {
                // Decision 1337: the model first, then the recipe's grounds and the forecourt.
                XCTAssertGreaterThan(kit.mesh.triangleCount, model.triangleCount, own.name)
                var alone = StationKitBuilder()
                alone.studioStation(own)
                XCTAssertEqual(Array(kit.mesh.vertices.prefix(alone.mesh.vertices.count)), alone.mesh.vertices, own.name)
            } else {
                XCTAssertEqual(kit.mesh.triangleCount, model.triangleCount, own.name)
            }
        }
        for own in Map3DStudioStation.allCases {
            var kit = StationKitBuilder()
            kit.house(try recipeTwin(of: own.rawValue))
            XCTAssertFalse(Map3DStudioStation.allCases.contains { $0.model()?.triangleCount == kit.mesh.triangleCount }, own.name)
        }
    }

    /// Decision 937: Shanjia and Shifen are no longer the kit's brick
    /// `heritage` recipe, which its other stations keep. Shanjia has the
    /// green glass clock tower far above the rest, the ochre old house in
    /// front; Shifen is long and low, the red brick gateway, the red-edged
    /// canopy and the grey-pink stone house its own; in the far versions
    /// too.
    func testShanjiaAndShifenAreNotTheHeritageRecipe() throws {
        for own in [Map3DStudioStation.shanjia, .shifen] {
            var recipe = StationKitBuilder()
            recipe.house(try recipeTwin(of: own.rawValue))
            let recipeBounds = try XCTUnwrap(recipe.mesh.bounds)
            XCTAssertEqual(try station(own.rawValue).profile, .heritage, own.name)
            var kit = StationKitBuilder()
            kit.house(try station(own.rawValue))
            XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount, own.name)
            XCTAssertNotEqual(try XCTUnwrap(kit.mesh.bounds).max.y, recipeBounds.max.y, own.name)
        }
        for far in [false, true] {
            let shanjia = try XCTUnwrap(Map3DStudioStation.shanjia.model(far: far))
            let shifen = try XCTUnwrap(Map3DStudioStation.shifen.model(far: far))
            for colour in [Map3DPalette.gymGreen, Map3DPalette.plaza, Map3DPalette.counters[1]] {
                XCTAssertTrue(shanjia.vertices.contains { $0.color == colour }, "far \(far)")
            }
            for colour in [Map3DPalette.templeRidge, Map3DScene.Builder.barrierRed, Map3DPalette.stonePink] {
                XCTAssertTrue(shifen.vertices.contains { $0.color == colour }, "far \(far)")
            }
            XCTAssertFalse(shanjia.vertices.contains { $0.color == Map3DPalette.stonePink })
            XCTAssertFalse(shifen.vertices.contains { $0.color == Map3DPalette.schoolWalls })
            XCTAssertGreaterThan(shanjia.maximum.z, shifen.maximum.z * 2.5)
            // The tower's green glass runs from the ground to the fourth
            // floor, far above the old house's ridge.
            let green = shanjia.vertices.filter { $0.color == Map3DPalette.gymGreen }
            XCTAssertGreaterThan(green.map(\.z).max() ?? 0, 14)
            let ochre = shanjia.vertices.filter { $0.color == Map3DPalette.plaza }
            XCTAssertLessThan(ochre.map(\.z).max() ?? 99, 7)
        }
    }

    /// Decision 932: Jingtong and Checheng are no longer the Alishan
    /// line's `timber` recipe, which its other stations keep; Jingtong is
    /// the white house with the brick plinth and the dark panes, Checheng
    /// the dark boarded one under the red-brown roof, its monitor roof
    /// above Jingtong's ridge, in the far versions too.
    func testJingtongAndChechengAreNotTheTimberRecipe() throws {
        let timber = try XCTUnwrap(Map3DStationKit.stations.first { $0.profile == .timber && Map3DStudioStation(rawValue: $0.id) == nil })
        var recipe = StationKitBuilder()
        recipe.house(timber)
        let recipeBounds = try XCTUnwrap(recipe.mesh.bounds)
        for own in [Map3DStudioStation.jingtong, .checheng] {
            XCTAssertEqual(try station(own.rawValue).profile, .timber, own.name)
            var kit = StationKitBuilder()
            kit.house(try station(own.rawValue))
            XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount, own.name)
            XCTAssertNotEqual(try XCTUnwrap(kit.mesh.bounds).max.y, recipeBounds.max.y, own.name)
        }
        for far in [false, true] {
            let jingtong = try XCTUnwrap(Map3DStudioStation.jingtong.model(far: far))
            let checheng = try XCTUnwrap(Map3DStudioStation.checheng.model(far: far))
            for colour in [Map3DPalette.tankWhite, Map3DPalette.arcade, Map3DContainerWagon.rust, Map3DDepotFacilities.glass] {
                XCTAssertTrue(jingtong.vertices.contains { $0.color == colour }, "far \(far)")
            }
            for colour in [Map3DPalette.timberSiding, Map3DPalette.cityRoofs[5].color, Map3DPalette.steel] {
                XCTAssertTrue(checheng.vertices.contains { $0.color == colour }, "far \(far)")
            }
            XCTAssertFalse(jingtong.vertices.contains { $0.color == Map3DPalette.cityRoofs[5].color })
            XCTAssertFalse(checheng.vertices.contains { $0.color == Map3DPalette.tankWhite })
            XCTAssertGreaterThan(checheng.maximum.z, jingtong.maximum.z + 2.5)
            // The highest of Checheng is its monitor roof, the tiles' colour
            // (but the bargeboards' few centimetres above it), over the
            // middle half of the house only.
            let top = checheng.vertices.filter { $0.z > 7.5 }
            XCTAssertTrue(top.contains { $0.color == Map3DPalette.cityRoofs[5].color })
            XCTAssertLessThan(top.map { abs($0.x) }.max() ?? 99, 8)
        }
    }

    /// Decision 945: Hexing and Neiwan are no longer the kit's `halt`,
    /// which the Neiwan Line's other stations keep. Hexing is the white
    /// boarded house with the red frames, blue plinth and boards and the
    /// dark fascia on its front gable; Neiwan the pale green tiled house
    /// with the white tower far above Hexing's ridge; in the far versions
    /// too, which the map draws for them rather than the halt's.
    func testHexingAndNeiwanAreNotTheHaltRecipe() throws {
        for own in [Map3DStudioStation.hexing, .neiwan] {
            XCTAssertEqual(try station(own.rawValue).profile, .halt, own.name)
            var recipe = StationKitBuilder()
            recipe.house(try recipeTwin(of: own.rawValue))
            var kit = StationKitBuilder()
            kit.house(try station(own.rawValue))
            XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount, own.name)
        }
        for far in [false, true] {
            let hexing = try XCTUnwrap(Map3DStudioStation.hexing.model(far: far))
            let neiwan = try XCTUnwrap(Map3DStudioStation.neiwan.model(far: far))
            for colour in [Map3DPalette.tankWhite, Map3DContainerWagon.rust, Map3DPalette.cityRoofs[2].color,
                           Map3DPalette.hallRoofs[0], Map3DPalette.arcade] {
                XCTAssertTrue(hexing.vertices.contains { $0.color == colour }, "far \(far)")
            }
            for colour in [Map3DPalette.park, Map3DPalette.tankWhite, Map3DPalette.glazing, Map3DPalette.steel] {
                XCTAssertTrue(neiwan.vertices.contains { $0.color == colour }, "far \(far)")
            }
            XCTAssertFalse(hexing.vertices.contains { $0.color == Map3DPalette.park })
            XCTAssertFalse(neiwan.vertices.contains { $0.color == Map3DContainerWagon.rust })
            XCTAssertGreaterThan(neiwan.maximum.z, hexing.maximum.z + 3)
            // Neiwan's tower is the highest of it, in front of the house.
            let top = neiwan.vertices.filter { $0.z > 8.9 }
            XCTAssertFalse(top.isEmpty)
            XCTAssertLessThan(top.map(\.y).max() ?? 99, 0)
        }
        // Neiwan's dark timber doors and green frames close up.
        let neiwan = try XCTUnwrap(Map3DStudioStation.neiwan.model())
        for colour in [Map3DPalette.timberSiding, CableParts.Paint.green] {
            XCTAssertTrue(neiwan.vertices.contains { $0.color == colour })
        }
    }

    /// Decision 945 (continued): Ershui and Shuili on the Jiji Line are no
    /// longer the kit's generic `regional` and `halt` buildings. Ershui is
    /// the flat-roofed terrazzo station with warm ochre (`crates[5]`) trim
    /// and four white portico columns; Shuili is the taller two-storey pale
    /// pink-beige station with its red-brick-coped stepped gable and grey
    /// triangular pediment; in the far versions too.
    func testErshuiAndShuiliAreNotTheirGenericRecipes() throws {
        XCTAssertEqual(try station(Map3DStudioStation.ershui.rawValue).profile, .regional)
        XCTAssertEqual(try station(Map3DStudioStation.shuili.rawValue).profile, .halt)
        for own in [Map3DStudioStation.ershui, .shuili] {
            var recipe = StationKitBuilder()
            recipe.house(try recipeTwin(of: own.rawValue))
            var kit = StationKitBuilder()
            kit.house(try station(own.rawValue))
            XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount, own.name)
        }
        for far in [false, true] {
            let ershui = try XCTUnwrap(Map3DStudioStation.ershui.model(far: far))
            let shuili = try XCTUnwrap(Map3DStudioStation.shuili.model(far: far))
            for colour in [Map3DPalette.terrazzo, Map3DPalette.crates[5], Map3DPalette.sidewalk, Map3DPalette.arcade] {
                XCTAssertTrue(ershui.vertices.contains { $0.color == colour }, "far \(far)")
            }
            for colour in [Map3DPalette.houseWalls[2].color, Map3DPalette.redBrick, Map3DPalette.portal,
                           Map3DPalette.terrazzo, Map3DPalette.arcade] {
                XCTAssertTrue(shuili.vertices.contains { $0.color == colour }, "far \(far)")
            }
            XCTAssertFalse(ershui.vertices.contains { $0.color == Map3DPalette.redBrick })
            XCTAssertFalse(shuili.vertices.contains { $0.color == Map3DPalette.crates[5] })
            XCTAssertGreaterThan(shuili.maximum.z, ershui.maximum.z + 4)
            // Shuili's stepped gable top sits above the second floor at the front,
            // capped in red brick coping over the grey pediment.
            let top = shuili.vertices.filter { $0.z > 9.0 }
            XCTAssertFalse(top.isEmpty)
            XCTAssertTrue(top.contains { $0.color == Map3DPalette.redBrick })
            XCTAssertLessThan(top.map(\.y).max() ?? 99, 0)
        }
        // Shuili's white-mullioned upper windows close up.
        let shuili = try XCTUnwrap(Map3DStudioStation.shuili.model())
        XCTAssertTrue(shuili.vertices.contains { $0.color == Map3DPalette.sidewalk })
    }

    /// Decision 945 (continued): Ruifang on the Yilan Line is no longer the
    /// kit's generic `regional` building. It is the flat-roofed pink-brick
    /// (`redBrick`) station with four stepped pebble-trim (`arcade`) vertical
    /// ribs rising above the front parapet to Z 8.10 m and four darker
    /// `trunk` portico plinths (no `terrazzo`), in the far version too.
    func testRuifangIsNotTheRegionalRecipe() throws {
        XCTAssertEqual(try station(Map3DStudioStation.ruifang.rawValue).profile, .regional)
        var recipe = StationKitBuilder()
        recipe.house(try recipeTwin(of: Map3DStudioStation.ruifang.rawValue))
        var kit = StationKitBuilder()
        kit.house(try station(Map3DStudioStation.ruifang.rawValue))
        XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount)
        for far in [false, true] {
            let ruifang = try XCTUnwrap(Map3DStudioStation.ruifang.model(far: far))
            for colour in [Map3DPalette.redBrick, Map3DPalette.trunk, Map3DPalette.arcade,
                           Map3DPalette.concrete, Map3DPalette.roof, Map3DPalette.dark] {
                XCTAssertTrue(ruifang.vertices.contains { $0.color == colour }, "far \(far)")
            }
            XCTAssertFalse(ruifang.vertices.contains { $0.color == Map3DPalette.terrazzo }, "far \(far)")
            // The four vertical Art Deco ribs rise above the parapet (Z 7.40 m)
            // on the front facade in pebble-trim (`arcade`) up to Z 8.10 m.
            let top = ruifang.vertices.filter { $0.z > 7.5 }
            XCTAssertFalse(top.isEmpty, "far \(far)")
            XCTAssertTrue(top.allSatisfy { $0.color == Map3DPalette.arcade }, "far \(far)")
            XCTAssertLessThan(top.map(\.y).max() ?? 99, 0, "far \(far)")
        }
    }

    /// Decision 1549: the two Taitung Line stations keep their distinctive
    /// facades and their platform-side canopies at both viewing distances.
    func testGuanshanOldAndFuliStationsDecodeAndShowArchitecturalFeatures() throws {
        let guanshan = Map3DStudioStation.guanshanOld, fuli = Map3DStudioStation.fuli
        XCTAssertEqual(guanshan.meshPalette, [
            Map3DPalette.bracketGreen, Map3DPalette.wallCream, Map3DPalette.taipeiTempleSoffitWarm,
            Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.roofSlate,
            Map3DPalette.timber, Map3DPalette.tymetroDark,
        ])
        XCTAssertEqual(fuli.meshPalette, [
            Map3DPalette.wallCream, Map3DPalette.limestoneWarm, Map3DPalette.trunk,
            Map3DPalette.trackPad, Map3DPalette.concrete, Map3DPalette.cityRoofs[1].color,
            Map3DPalette.tymetroDark, Map3DPalette.paneSky, Map3DPalette.redBrick,
        ])
        func checkedVertices(_ own: Map3DStudioStation, name: String, far: Bool) throws -> [Map3DVertex] {
            let entry = try station(own.rawValue)
            XCTAssertEqual(entry.name, name)
            XCTAssertEqual(entry.profile, .regional)
            let model = try XCTUnwrap(own.model(far: far))
            let label = "\(name) far \(far)"
            var kit = StationKitBuilder(), recipe = StationKitBuilder()
            if far {
                kit.studioStation(own, far: true)
            } else {
                kit.house(entry)
            }
            recipe.genericHouse(entry, expansion: nil, far: far)
            XCTAssertEqual(kit.mesh.triangleCount, model.triangleCount, label)
            XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount, label)
            XCTAssertEqual(model.maximum.y, 5.8, accuracy: 0.001, label)
            XCTAssertEqual(try XCTUnwrap(kit.mesh.bounds).min.x, 7, accuracy: 0.01, label)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(own.meshPalette), label)
            return model.vertices
        }
        for far in [false, true] {
            let old = try checkedVertices(guanshan, name: "關山", far: far)
            XCTAssertTrue(old.contains { $0.color == Map3DPalette.taipeiTempleSoffitWarm && $0.y < -3 && $0.z > 4 }, "far \(far)")
            // The five corners of the broken-slope gable above the front porch.
            let gable = old.filter { $0.color == Map3DPalette.wallCream && $0.y < -3 }
            let outline: [(Float, Float)] = [(-2.49, 4.52), (-1.15, 6.42), (1, 7.36), (3.15, 6.42), (4.49, 4.52)]
            for (x, z) in outline {
                XCTAssertTrue(gable.contains { abs($0.x - x) < 0.02 && abs($0.z - z) < 0.02 }, "gable \(x), \(z) far \(far)")
            }
            for colour in [Map3DPalette.bracketGreen, Map3DPalette.cityRoofs[1].color] {
                XCTAssertTrue(old.contains { $0.color == colour && $0.y > 5.7 && $0.z > 3 }, "canopy far \(far)")
            }

            let hall = try checkedVertices(fuli, name: "富里", far: far)
            let tower = hall.filter { $0.color == Map3DPalette.wallCream && $0.z > 8.5 }
            XCTAssertFalse(tower.isEmpty, "far \(far)")
            XCTAssertTrue(tower.allSatisfy { $0.x < -5 }, "far \(far)")
            XCTAssertTrue(hall.contains { $0.color == Map3DPalette.limestoneWarm && $0.x > 5 && $0.z > 6 }, "granary far \(far)")
            XCTAssertTrue(hall.contains { $0.color == Map3DPalette.trunk && $0.y < -3 }, "louvers far \(far)")
            XCTAssertTrue(hall.contains { $0.color == Map3DPalette.redBrick && $0.x < -5 && $0.y < 0 }, "brick far \(far)")
            // Both ends of the same recessed glazing on the forecourt side.
            let panes = hall.filter { $0.color == Map3DPalette.paneSky && abs($0.y + 1.65) < 0.02 }
            XCTAssertTrue(panes.contains { $0.z < 0.2 }, "window base far \(far)")
            XCTAssertTrue(panes.contains { $0.z > 2.5 }, "window top far \(far)")
        }
    }

    /// Decision 1563: Yuli's 2016 facade, skylights and platform canopy.
    func testYuliStationDecodesAndShowsArchitecturalFeatures() throws {
        let yuli = Map3DStudioStation.yuli
        let entry = try station(yuli.rawValue)
        XCTAssertEqual(entry.name, "玉里")
        XCTAssertEqual(entry.profile, .regional)
        XCTAssertEqual(yuli.meshPalette, [
            Map3DPalette.shopInterior, Map3DPalette.washing[4], Map3DPalette.tankSteel,
            Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.cityRoofs[2].color, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        for far in [false, true] {
            let model = try XCTUnwrap(yuli.model(far: far))
            let vertices = model.vertices, label = model.name
            var kit = StationKitBuilder(), recipe = StationKitBuilder()
            if far {
                kit.studioStation(yuli, far: true)
            } else {
                kit.house(entry)
            }
            recipe.genericHouse(entry, expansion: nil, far: far)
            XCTAssertEqual(kit.mesh.triangleCount, model.triangleCount, label)
            XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount, label)
            XCTAssertEqual(Set(vertices.map(\.color)), Set(yuli.meshPalette), label)
            XCTAssertEqual(model.minimum.y, -5.7, accuracy: 0.001, label)
            XCTAssertEqual(model.maximum.y, 5.8, accuracy: 0.001, label)
            XCTAssertEqual(try XCTUnwrap(kit.mesh.bounds).min.x, 7, accuracy: 0.01, label)

            // The concrete front rises to the right beneath the wooden soffit.
            let wall = vertices.filter { $0.color == Map3DPalette.shopInterior && $0.y < -4.4 }
            XCTAssertTrue(wall.contains { $0.x < -7 && abs($0.z - 8.26) < 0.02 }, "left edge \(label)")
            XCTAssertTrue(wall.contains { $0.x > 5 && $0.z > 9.2 }, "right edge \(label)")
            XCTAssertTrue(vertices.contains { $0.color == Map3DPalette.washing[4] && $0.y < -5.6 && $0.z > 9 }, label)
            for colour in [Map3DPalette.tankSteel, Map3DPalette.paneSky] {
                XCTAssertTrue(vertices.contains {
                    $0.color == colour && $0.x < -9 && $0.y < -2 && $0.y > -5 && $0.z > 7
                }, "skylight \(label)")
            }

            let gallery = vertices.filter { $0.x < -8 && $0.y < -2 }
            XCTAssertTrue(gallery.contains { $0.color == Map3DPalette.heritageBrick && $0.z > 4 }, label)
            let panes = gallery.filter { $0.color == Map3DPalette.paneSky && abs($0.y + 2.18) < 0.01 }
            XCTAssertTrue(panes.contains { $0.z < 0.5 }, "lower gallery \(label)")
            XCTAssertTrue(panes.contains { $0.z > 6 }, "upper gallery \(label)")
            XCTAssertTrue(gallery.contains { $0.color == Map3DPalette.tymetroDark && $0.y < -4.5 && $0.z > 7 }, label)
            // The three high windows on the right share one pane in the far model.
            let vents = vertices.filter {
                $0.color == Map3DPalette.paneSky && abs($0.x - 5.97) < 0.02 && $0.y < -1.8 && $0.z > 6.3
            }
            XCTAssertEqual(Set(vents.map(\.y)).count, far ? 2 : 6, "high windows \(label)")

            let posts = vertices.filter { $0.color == Map3DPalette.cityRoofs[2].color && $0.y > 5.2 }
            XCTAssertTrue(posts.contains { $0.x < -15 && $0.z > 3.5 }, "platform posts \(label)")
            let canopy = vertices.filter { $0.color == Map3DPalette.cityRoofs[1].color && $0.y > 5.7 }
            for end: Float in [-16.8, 16.8] {
                XCTAssertTrue(canopy.contains { abs($0.x - end) < 0.01 && abs($0.z - 3.86) < 0.01 }, "canopy \(label)")
            }
        }
    }

    /// Decision 1583: the model of `own` near or far, checked against the
    /// kit (it replaces the regional recipe), its palette (all of it near,
    /// `farPalette` far) and its platform-side edge on the kit's x 7.
    private func checkedStudioModel(_ own: Map3DStudioStation, name: String, far: Bool, front: Float = -5.7,
                                    platformEdge: Float, farPalette: [UInt32]) throws -> Map3DModelPack.Model {
        let entry = try station(own.rawValue)
        XCTAssertEqual(entry.name, name)
        XCTAssertEqual(entry.profile, .regional)
        let model = try XCTUnwrap(own.model(far: far))
        let label = model.name
        var kit = StationKitBuilder(), recipe = StationKitBuilder()
        if far {
            kit.studioStation(own, far: true)
        } else {
            kit.house(entry)
        }
        recipe.genericHouse(entry, expansion: nil, far: far)
        XCTAssertEqual(kit.mesh.triangleCount, model.triangleCount, label)
        XCTAssertNotEqual(kit.mesh.triangleCount, recipe.mesh.triangleCount, label)
        XCTAssertEqual(Set(model.vertices.map(\.color)), Set(far ? farPalette : own.meshPalette), label)
        XCTAssertEqual(model.minimum.y, front, accuracy: 0.001, label)
        XCTAssertEqual(model.maximum.y, platformEdge, accuracy: 0.001, label)
        XCTAssertEqual(try XCTUnwrap(kit.mesh.bounds).min.x, 7, accuracy: 0.01, label)
        return model
    }

    /// Decision 1583: Ruisui's S-shaped roof peaking at x −5, its four
    /// pairs of sage V columns, the clerestory under the peak and the
    /// three front steps (one slope far).
    func testRuisuiStationDecodesAndShowsArchitecturalFeatures() throws {
        let ruisui = Map3DStudioStation.ruisui
        XCTAssertEqual(ruisui.meshPalette, [
            Map3DPalette.tymetroRoof, Map3DPalette.tymetroHardware, Map3DPalette.tankSteel,
            Map3DPalette.cityRoofs[1].color, Map3DPalette.taipeiTempleRoofGreen, Map3DPalette.concrete,
            Map3DPalette.concreteWalls[2], Map3DPalette.tymetroSilver, Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
        ])
        let farPalette = ruisui.meshPalette.filter { colour in colour != Map3DPalette.concreteWalls[2] }
        XCTAssertEqual(farPalette.count, 9)
        for far in [false, true] {
            let model = try checkedStudioModel(ruisui, name: "瑞穗", far: far, platformEdge: 5.8, farPalette: farPalette)
            let vertices = model.vertices, label = model.name
            func near(_ value: Float, _ target: Float) -> Bool { abs(value - target) < 0.01 }

            // The roof's highest point is at x −5, front and back eaves; it
            // falls to 7.2 m at the left end and 5.5 m at the right.
            XCTAssertEqual(model.maximum.z, 9.6, accuracy: 0.001, label)
            let peak = vertices.filter { vertex in vertex.z > 9.55 }
            XCTAssertFalse(peak.isEmpty, label)
            XCTAssertTrue(peak.allSatisfy { vertex in near(vertex.x, -5) && near(abs(vertex.y), 4.4) }, label)
            XCTAssertTrue(peak.contains { vertex in vertex.color == Map3DPalette.tymetroRoof }, label)
            let roof = vertices.filter { vertex in vertex.color == Map3DPalette.tymetroRoof }
            XCTAssertEqual(roof.filter { vertex in near(vertex.x, -17) }.map(\.z).max() ?? 0, 7.2, accuracy: 0.01, label)
            XCTAssertEqual(roof.filter { vertex in near(vertex.x, 17) }.map(\.z).max() ?? 0, 5.5, accuracy: 0.01, label)

            // Four pairs of sage V columns on the forecourt side, each
            // narrow at its plinth and splayed under the canopy, and four
            // more columns on the platform side.
            let sage = vertices.filter { vertex in vertex.color == Map3DPalette.taipeiTempleRoofGreen }
            let front = sage.filter { vertex in vertex.y < -4 }
            for centre: Float in [-14.2, -8.8, 1.6, 10.2] {
                let pair = front.filter { vertex in abs(vertex.x - centre) < 1.5 }
                let foot = pair.filter { vertex in vertex.z < 1 }.map { vertex in abs(vertex.x - centre) }
                let head = pair.filter { vertex in vertex.z > 3.5 }.map { vertex in vertex.x - centre }
                XCTAssertLessThan(foot.max() ?? 99, 0.35, "V foot \(centre) \(label)")
                XCTAssertLessThan(head.min() ?? 0, -1, "V head \(centre) \(label)")
                XCTAssertGreaterThan(head.max() ?? 0, 1, "V head \(centre) \(label)")
                XCTAssertTrue(vertices.contains { vertex in
                    vertex.color == Map3DPalette.concrete && abs(vertex.x - centre) < 0.45 && vertex.y < -4.8
                        && near(vertex.z, 0.44)
                }, "V plinth \(centre) \(label)")
            }
            XCTAssertTrue(front.allSatisfy { vertex in
                [-14.2, -8.8, 1.6, 10.2].contains { (centre: Float) in abs(vertex.x - centre) < 1.5 }
            }, label)
            XCTAssertTrue(sage.contains { vertex in vertex.y > 4 && vertex.z > 3 }, "platform columns \(label)")

            // The clerestory glazing under the peak, both long sides.
            let clerestory = vertices.filter { vertex in vertex.color == Map3DPalette.paneSky && vertex.z > 9 }
            for side: Float in [-3.1, 3.1] {
                XCTAssertTrue(clerestory.contains { vertex in near(vertex.x, -5) && near(vertex.y, side) }, label)
            }

            // The front steps between x −7.8 and 1.4: three treads close
            // up, a single slope from the lowest edge far.
            let treads: [(y: Float, z: Float)] = far ? [(-4.68, 0.22)] : [(-4.68, 0.22), (-4.22, 0.44), (-3.76, 0.65)]
            for tread in treads {
                for end: Float in [-7.8, 1.4] {
                    XCTAssertTrue(vertices.contains { vertex in
                        vertex.color == Map3DPalette.concrete && near(vertex.x, end) && near(vertex.y, tread.y)
                            && near(vertex.z, tread.z)
                    }, "step \(tread.z) \(end) \(label)")
                }
            }
        }
        // The far model drops the clerestory's silver mullions.
        let closeUp = try XCTUnwrap(ruisui.model())
        XCTAssertTrue(closeUp.vertices.contains { vertex in vertex.color == Map3DPalette.concreteWalls[2] && vertex.z > 9 })
    }

    /// Decision 1583: Guangfu's two-storey middle block under its wavy
    /// roof, the low canopy's two raised wings, the timber louvres, the
    /// tall brick piers and the grey colonnade along the forecourt.
    func testGuangfuStationDecodesAndShowsArchitecturalFeatures() throws {
        let guangfu = Map3DStudioStation.guangfu
        XCTAssertEqual(guangfu.meshPalette, [
            Map3DPalette.tymetroRoof, Map3DPalette.concreteWalls[2], Map3DPalette.tankSteel,
            Map3DPalette.limestoneWarm, Map3DPalette.shopInterior, Map3DPalette.trunk,
            Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
        ])
        for far in [false, true] {
            let model = try checkedStudioModel(guangfu, name: "光復", far: far, platformEdge: 5.75,
                                               farPalette: guangfu.meshPalette)
            let vertices = model.vertices, label = model.name
            func near(_ value: Float, _ target: Float) -> Bool { abs(value - target) < 0.01 }

            // The upper roof covers only the middle block, highest at x −12.6.
            XCTAssertEqual(model.maximum.z, 9.2, accuracy: 0.001, label)
            let roof = vertices.filter { vertex in vertex.color == Map3DPalette.tymetroRoof }
            let upper = roof.filter { vertex in vertex.z > 7 }
            XCTAssertEqual(upper.map(\.x).min() ?? 0, -15.2, accuracy: 0.01, label)
            XCTAssertEqual(upper.map(\.x).max() ?? 0, 13.2, accuracy: 0.01, label)
            XCTAssertTrue(roof.contains { vertex in near(vertex.x, -12.6) && near(vertex.z, 9.2) }, label)
            // The low canopy's wings crest at x −21.5 and 19.5, beyond the block.
            for (x, z): (Float, Float) in [(-21.5, 5.2), (19.5, 4.6)] {
                XCTAssertTrue(roof.contains { vertex in near(vertex.x, x) && near(vertex.y, -5.7) && near(vertex.z, z) },
                              "wing \(x) \(label)")
                XCTAssertLessThan(roof.filter { vertex in near(vertex.x, x) }.map(\.z).max() ?? 99, z + 0.01, label)
            }

            // Timber louvres on the front, up to the upper floor.
            let louvres = vertices.filter { vertex in vertex.color == Map3DPalette.trunk && vertex.y < -2.5 }
            XCTAssertLessThan(louvres.map(\.z).min() ?? 99, 1.3, "louvres \(label)")
            XCTAssertGreaterThan(louvres.map(\.z).max() ?? 0, 7.5, "louvres \(label)")
            // Brick piers rising to the upper roof between them.
            let piers = vertices.filter { vertex in vertex.color == Map3DPalette.shopInterior && vertex.z > 8.5 }
            XCTAssertTrue(piers.contains { vertex in near(vertex.x, -13.42) && vertex.y < -2 }, "piers \(label)")
            XCTAssertTrue(piers.contains { vertex in vertex.y > 3 }, "piers \(label)")
            // The grey colonnade in front: twelve columns close up, six far,
            // from the ground to under the canopy.
            let columns = vertices.filter { vertex in vertex.color == Map3DPalette.cityRoofs[1].color && vertex.y < -4.5 }
            XCTAssertEqual(Set(columns.map(\.x)).count, far ? 12 : 24, "colonnade \(label)")
            XCTAssertLessThan(columns.map(\.z).min() ?? 99, 0.1, "colonnade \(label)")
            XCTAssertGreaterThan(columns.map(\.z).max() ?? 0, 4.8, "colonnade \(label)")
            XCTAssertTrue(vertices.contains { vertex in vertex.color == Map3DPalette.cityRoofs[1].color && vertex.y > 5.7 },
                          "platform columns \(label)")
        }
    }

    /// Decision 1638: Fenglin's tobacco barn and two smaller gables,
    /// Zhiben's ribbed brick walls and off-centre timber truss.
    func testFenglinAndZhibenStationsDecodeAndShowArchitecturalFeatures() throws {
        let fenglin = Map3DStudioStation.fenglin, zhiben = Map3DStudioStation.zhiben
        XCTAssertEqual(fenglin.meshPalette, [
            Map3DPalette.patinaGreen, Map3DPalette.limestoneWarm, Map3DPalette.wallCream,
            Map3DPalette.redBrick, Map3DPalette.timberSiding, Map3DPalette.tankSteel,
            Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
        ])
        XCTAssertEqual(zhiben.meshPalette, [
            Map3DPalette.redBrick, Map3DPalette.wallCream, Map3DPalette.limestoneWarm,
            Map3DPalette.trunk, Map3DPalette.timberSiding, Map3DPalette.tankSteel,
            Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
        ])
        func near(_ value: Float, _ target: Float) -> Bool { abs(value - target) < 0.02 }
        for far in [false, true] {
            let barn = try checkedStudioModel(fenglin, name: "鳳林", far: far, front: -5.9,
                                              platformEdge: 5.8, farPalette: fenglin.meshPalette)
            let roof = barn.vertices.filter { $0.color == Map3DPalette.patinaGreen }
            // The brick gables reach just under the main ridge, above the front louvres.
            let brick = barn.vertices.filter { $0.color == Map3DPalette.redBrick }
            let ridge = roof.filter { near($0.z, barn.maximum.z) }
            let centre: Float = -1.5
            for side: Float in [-1, 1] {
                XCTAssertTrue(brick.contains { ($0.x - centre) * side > 10 && $0.z > 8 }, barn.name)
                XCTAssertTrue(ridge.contains { ($0.x - centre) * side > 15 && $0.y > 0 }, barn.name)
            }
            XCTAssertTrue(barn.vertices.contains {
                $0.color == Map3DPalette.timberSiding && $0.y < 0 && $0.z > 6
            }, "louvres \(barn.name)")
            // The porch pitches along X, the north wing across Y.
            let porch = roof.filter { near($0.y, barn.minimum.y) }
            XCTAssertTrue(porch.contains { near($0.x, centre) && near($0.z, 6) }, "porch \(barn.name)")
            let north = roof.filter { $0.x > 27 && $0.z > 4 }
            XCTAssertTrue(north.contains { near($0.z, 6.1) && near($0.y, 1.75) }, "north ridge \(barn.name)")
            for side: Float in [-1, 1] {
                XCTAssertTrue(porch.contains { ($0.x - centre) * side > 7 && $0.z < 4 }, "porch eaves \(barn.name)")
                XCTAssertTrue(north.contains { $0.y * side > 1 && $0.z < 4.5 }, "north eaves \(barn.name)")
            }
            XCTAssertTrue(barn.vertices.contains {
                $0.color == Map3DPalette.concrete && near($0.y, barn.maximum.y) && near($0.z, 0)
            }, "platform plinth \(barn.name)")

            let hall = try checkedStudioModel(zhiben, name: "知本", far: far, front: -5.93,
                                              platformEdge: 5.93, farPalette: zhiben.meshPalette)
            // Cream ribs project past each face of the brick hall. Each has two X edges.
            let wall = hall.vertices.filter { $0.color == Map3DPalette.redBrick }
            for side: Float in [-1, 1] {
                let face = try XCTUnwrap(wall.map { $0.y * side }.max())
                let ribs = hall.vertices.filter { $0.color == Map3DPalette.wallCream && $0.y * side > face }
                let count = far ? (side < 0 ? 8 : 4) : 15
                let tops = Set(ribs.filter { $0.z > 7 }.map(\.x))
                XCTAssertEqual(tops.count, count * 2, "ribs \(side) \(hall.name)")
                XCTAssertEqual(tops, Set(ribs.filter { $0.z < 1 }.map(\.x)), "rib feet \(side) \(hall.name)")
            }
            // The entrance ridge and king post sit right of centre, flanked by two braces.
            let entrance: Float = 6.5
            let metal = hall.vertices.filter { $0.color == Map3DPalette.tankSteel }
            let truss = hall.vertices.filter { $0.color == Map3DPalette.trunk && $0.y < -5 }
            XCTAssertTrue(metal.contains {
                near($0.y, hall.minimum.y) && near($0.x, entrance) && near($0.z, 5.45)
            }, "entrance \(hall.name)")
            XCTAssertTrue(truss.contains { abs($0.x - entrance) < 0.2 && $0.z > 5 }, "king post \(hall.name)")
            for side: Float in [-1, 1] {
                XCTAssertTrue(truss.contains { ($0.x - entrance) * side > 2 && $0.z > 4 }, "brace \(hall.name)")
            }
            // A separate flat canopy spans the full platform side.
            for end in [hall.minimum.x, hall.maximum.x] {
                XCTAssertTrue(metal.contains {
                    near($0.x, end) && near($0.y, hall.maximum.y) && near($0.z, 3.6)
                }, "platform canopy \(hall.name)")
            }
        }
    }

    /// Decision 1650: Fangliao's dark timber arched porch, blue-and-white
    /// vertical louvre facade, left glass stair tower, symmetric brick wings,
    /// and platform-side flat canopy with near-only stainless railings.
    func testFangliaoStationDecodesAndShowsArchitecturalFeatures() throws {
        let fangliao = Map3DStudioStation.fangliao
        XCTAssertFalse(fangliao.isThroughTrack)
        XCTAssertTrue(fangliao.backsOnThePlatforms)
        XCTAssertEqual(fangliao.perMetre, 1000)
        XCTAssertEqual(fangliao.meshPalette, [
            Map3DPalette.houseWalls[6].color, Map3DPalette.limestoneWarm, Map3DPalette.timberSiding,
            Map3DPalette.hallRoofs[3], Map3DPalette.shopAwnings[3], Map3DPalette.concrete,
            Map3DPalette.portal, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )
        for colour in fangliao.meshPalette {
            XCTAssertTrue(paletteHexes.contains(colour), "fangliao colour not in Map3DPalette")
        }
        let entry = try station(fangliao.rawValue)
        XCTAssertEqual(entry.name, "枋寮")
        XCTAssertEqual(entry.system, "tra_sched")
        XCTAssertEqual(entry.lines, ["南迴線", "屏東線"])
        XCTAssertEqual(entry.latitude, 22.368247, accuracy: 0.0005)
        XCTAssertEqual(entry.longitude, 120.595286, accuracy: 0.0005)

        for far in [false, true] {
            let model = try checkedStudioModel(fangliao, name: "枋寮", far: far,
                                               front: far ? -9.28 : -9.32, platformEdge: 5.8,
                                               farPalette: fangliao.meshPalette)
            let vertices = model.vertices, label = model.name
            XCTAssertEqual(model.minimum.x, -32.7, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 32.7, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.z, 11.4, accuracy: 0.005, label)
            // Dark timber front porch projects toward the plaza (-Y).
            let porch = vertices.filter { $0.color == Map3DPalette.timberSiding && $0.y < -8.5 }
            XCTAssertFalse(porch.isEmpty, "timber porch \(label)")
            // Coastal blue-and-white vertical louvres rise above the 2F roof line.
            for colour in [Map3DPalette.hallRoofs[3], Map3DPalette.shopAwnings[3]] {
                XCTAssertTrue(vertices.contains { $0.color == colour && $0.y < -5.5 && $0.z > 9.5 }, "front louvre \(label)")
                XCTAssertTrue(vertices.contains { $0.color == colour && $0.y > 2.5 && $0.z > 9.0 }, "rear louvre crown \(label)")
            }
            // Left glass stair tower peaks at 11.4 m on the -X wing.
            let towerTop = vertices.filter { $0.z > 11.0 }
            XCTAssertFalse(towerTop.isEmpty, "left tower \(label)")
            XCTAssertTrue(towerTop.allSatisfy { $0.x < -14.0 }, "left tower side \(label)")
            // Symmetric single-storey brick wings extend to ±32.6 m.
            let wings = vertices.filter { $0.color == Map3DPalette.houseWalls[6].color && $0.z < 4.5 }
            XCTAssertLessThan(wings.map(\.x).min() ?? 0, -32.0, "left wing \(label)")
            XCTAssertGreaterThan(wings.map(\.x).max() ?? 0, 32.0, "right wing \(label)")
            // Platform-side canopy reaches Y = +5.8 m; stainless railings are near-only.
            XCTAssertTrue(vertices.contains {
                $0.color == Map3DPalette.concrete && $0.y > 5.75 && $0.z > 3.5
            }, "platform canopy \(label)")
            let platformRailings = vertices.filter { $0.color == Map3DPalette.portal && $0.y > 5.0 && $0.z < 2.0 }
            if far {
                XCTAssertTrue(platformRailings.isEmpty, "far omits platform corridor railings")
            } else {
                XCTAssertFalse(platformRailings.isEmpty, "near includes platform corridor railings")
            }
        }
    }

    /// Decision 1650: Chaozhou and Pingtung elevated through-track studio
    /// stations decode cleanly with `--centimetres` (`perMetre = 100`), keep
    /// their through-track clearance corridors unobstructed before and after
    /// vertical stretching to Taiwan's `railTop = 10 m` viaduct height, and
    /// orient their asymmetric plazas to their real compass sides in the scene
    /// builder regardless of laid platform direction.
    func testChaozhouAndPingtungThroughTrackStationsDecodeClearanceAndPlacement() throws {
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )

        struct ElevatedSpec {
            let station: Map3DStudioStation
            let name: String
            let lat: Double
            let lon: Double
            let nearTris: Int
            let farTris: Int
            let length: Float
            let width: Float
            let height: Float
            let clearYMin: Float
            let clearYMax: Float
            let clearHeight: Float
            let trackCenterY: Float
            let concourseMaxZ: Float
        }

        let specs: [ElevatedSpec] = [
            ElevatedSpec(station: .chaozhou, name: "潮州", lat: 22.549973, lon: 120.536123,
                         nearTris: 3756, farTris: 1744, length: 97.36, width: 67.16, height: 18.8,
                         clearYMin: -16.0, clearYMax: 29.0, clearHeight: 5.5,
                         trackCenterY: 6.5, concourseMaxZ: 4.55),
            ElevatedSpec(station: .pingtung, name: "屏東", lat: 22.668877, lon: 120.486129,
                         nearTris: 3916, farTris: 1788, length: 100.0, width: 39.5, height: 21.5,
                         clearYMin: -9.0, clearYMax: 18.5, clearHeight: 6.0,
                         trackCenterY: 4.75, concourseMaxZ: 4.85),
        ]

        XCTAssertEqual(Map3DStudioStation.chaozhou.meshPalette, [
            Map3DPalette.shutterGrey, Map3DPalette.concrete, Map3DPalette.tinRoofs[2],
            Map3DPalette.mtrCream, Map3DPalette.steel, Map3DPalette.roofSlate,
            Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        XCTAssertEqual(Map3DStudioStation.pingtung.meshPalette, [
            Map3DPalette.slateRoofTile, Map3DPalette.concrete, Map3DPalette.tankSteel,
            Map3DPalette.steel, Map3DPalette.roofSlate, Map3DPalette.klrtGreen,
            Map3DPalette.shutterGrey, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])

        for spec in specs {
            XCTAssertTrue(spec.station.isThroughTrack, spec.name)
            XCTAssertEqual(spec.station.perMetre, 100, spec.name)
            let layout = try XCTUnwrap(spec.station.throughTrackLayout, spec.name)
            XCTAssertEqual(layout.trackCenterY, spec.trackCenterY, accuracy: 0.01, spec.name)

            let entry = try station(spec.station.rawValue)
            XCTAssertEqual(entry.name, spec.name)
            XCTAssertEqual(entry.system, "tra_sched")
            XCTAssertEqual(entry.lines, ["屏東線"])
            XCTAssertEqual(entry.latitude, spec.lat, accuracy: 0.0005, spec.name)
            XCTAssertEqual(entry.longitude, spec.lon, accuracy: 0.0005, spec.name)

            for colour in spec.station.meshPalette {
                XCTAssertTrue(paletteHexes.contains(colour), "\(spec.name): colour not in Map3DPalette")
            }

            let nearModel = try XCTUnwrap(spec.station.model(far: false), spec.name)
            let farModel = try XCTUnwrap(spec.station.model(far: true), spec.name)
            XCTAssertEqual(nearModel.triangleCount, spec.nearTris, spec.name)
            XCTAssertEqual(farModel.triangleCount, spec.farTris, spec.name)
            XCTAssertLessThan(farModel.triangleCount * 2, nearModel.triangleCount, "\(spec.name) far < half near")

            for (far, model) in [(false, nearModel), (true, farModel)] {
                let label = "\(spec.name) far=\(far)"
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, label)
                XCTAssertEqual(model.maximum.x - model.minimum.x, spec.length, accuracy: 0.05, label)
                XCTAssertEqual(model.maximum.y - model.minimum.y, spec.width, accuracy: 0.05, label)
                XCTAssertEqual(model.maximum.z, spec.height, accuracy: 0.05, label)
                XCTAssertEqual(Set(model.vertices.map(\.color)), Set(spec.station.meshPalette), label)

                // Unstretched through-track clearance corridor (design deck top Z = 7.50 m).
                for start in stride(from: 0, to: model.vertices.count, by: 3) {
                    let a = model.vertices[start], b = model.vertices[start + 1], c = model.vertices[start + 2]
                    let cy = (a.y + b.y + c.y) / 3
                    let cz = (a.z + b.z + c.z) / 3
                    let intrudes = cy > spec.clearYMin + 0.05 && cy < spec.clearYMax - 0.05
                        && cz > 7.56 && cz < 7.5 + spec.clearHeight - 0.05
                    XCTAssertFalse(intrudes, "\(label) triangle centroid (\(cy), \(cz)) inside clearance")
                }

                // Stretched to Taiwan standard viaduct railTop = 10.0 m (target deck top = 9.6 m, delta = +2.1 m).
                var stretched = Map3DMesh()
                spec.station.appendThroughTrack(model, to: &stretched, at: .zero,
                                                forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1), railTop: 10.0)
                XCTAssertEqual(stretched.triangleCount, model.triangleCount, "zero triangle loss \(label)")
                let bounds = try XCTUnwrap(stretched.bounds)
                XCTAssertEqual(bounds.min.y, 0, accuracy: 0.02, "grounded \(label)")
                XCTAssertEqual(bounds.max.y, spec.height + 2.1, accuracy: 0.05, "lifted top \(label)")

                // Clearance corridor lifted cleanly by +2.1 m (Z = 9.66 .. 9.6 + clearHeight - 0.05).
                for start in stride(from: 0, to: stretched.vertices.count, by: 3) {
                    let a = stretched.vertices[start], b = stretched.vertices[start + 1], c = stretched.vertices[start + 2]
                    // World z = -model y because left = (0, 0, -1).
                    let cy = -(a.z + b.z + c.z) / 3
                    let cz = (a.y + b.y + c.y) / 3
                    let intrudes = cy > spec.clearYMin + 0.05 && cy < spec.clearYMax - 0.05
                        && cz > 9.66 && cz < 9.6 + spec.clearHeight - 0.05
                    XCTAssertFalse(intrudes, "\(label) stretched centroid (\(cy), \(cz)) inside lifted clearance")
                }

                if spec.station == .chaozhou {
                    // Three stepped wave roofs peak in the north (+X > 25) and warm-cream trusses span above deck.
                    let northPeak = model.vertices.filter { $0.color == Map3DPalette.tinRoofs[2] && $0.z > 18.5 }
                    XCTAssertFalse(northPeak.isEmpty, label)
                    XCTAssertTrue(northPeak.allSatisfy { $0.x > 25 }, label)
                    XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.mtrCream && $0.z > 15 }, label)
                    // Curved glazed canopy reaches Y < -30 on the east plaza (-Y).
                    XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.paneSky && $0.y < -30 }, label)
                    // Under-viaduct 1F concourse dark storefronts (Y ∈ [-17.9, -17.3], world z ∈ [17.3, 17.9]) stay grounded.
                    let mallYs = stretched.vertices.filter {
                        $0.color == Map3DPalette.tymetroDark && $0.z > 17.0 && $0.z < 18.0
                    }.map(\.y)
                    XCTAssertFalse(mallYs.isEmpty, "concourse storefronts \(label)")
                    XCTAssertLessThanOrEqual(mallYs.max() ?? 99, spec.concourseMaxZ, "concourse grounded \(label)")
                } else {
                    // Ten silver A-frame masts peak at 21.5 m; twin slate towers flank the lobby;
                    // four turquoise tree columns and 1F rear portal remain grounded when railTop = 10 m.
                    let mastTops = model.vertices.filter { $0.color == Map3DPalette.tankSteel && $0.z > 21.0 }
                    XCTAssertFalse(mastTops.isEmpty, label)
                    XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.slateRoofTile && $0.x < -20 && $0.z > 10 }, label)
                    XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.slateRoofTile && $0.x > 20 && $0.z > 10 }, label)
                    let greenYs = stretched.vertices.filter { $0.color == Map3DPalette.klrtGreen }.map(\.y)
                    XCTAssertFalse(greenYs.isEmpty, label)
                    XCTAssertEqual(greenYs.min() ?? 99, 1.4, accuracy: 0.05, "tree cones unstretched min \(label)")
                    XCTAssertEqual(greenYs.max() ?? 99, 4.75, accuracy: 0.05, "tree cones unstretched max \(label)")
                    // South 1F concourse portal (model Y ≈ +16.2 -> world z ≈ -16.2) stays grounded.
                    let rearPortalYs = stretched.vertices.filter {
                        $0.color == Map3DPalette.tymetroDark && $0.z < -15.5
                    }.map(\.y)
                    XCTAssertFalse(rearPortalYs.isEmpty, "rear concourse portal \(label)")
                    XCTAssertLessThanOrEqual(rearPortalYs.max() ?? 99, spec.concourseMaxZ, "rear portal grounded \(label)")
                }
            }
        }

        // Scene builder placement: Chaozhou (-Y front faces East +x) and Pingtung (-Y front faces North -z),
        // verified for BOTH platform laying directions so orientation is immune to track order.
        let chaozhouEntry = try station(Map3DStudioStation.chaozhou.rawValue)
        let czAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: chaozhouEntry.latitude, longitudeDegrees: chaozhouEntry.longitude))
        let czWorld = GameWorld.newGame(anchor: czAnchor)
        let czFrame = try XCTUnwrap(RealWorldFrame(world: czWorld))
        let czPos = czFrame.worldPosition(latitude: chaozhouEntry.latitude, longitude: chaozhouEntry.longitude)
        let reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        let czRegion = WorldRegion(minX: czPos.x - reach, minY: czPos.y - reach, maxX: czPos.x + reach, maxY: czPos.y + reach)

        for northToSouth in [false, true] {
            var builder = Map3DScene.Builder(originX: czPos.x.rounded(), originY: czPos.y.rounded(), region: czRegion, world: czWorld)
            let z0: Float = northToSouth ? -80 : 80
            let z1: Float = northToSouth ? 80 : -80
            builder.state.platforms.laidPlatforms = [
                Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: 1),
                                                line: [Map3DPoint(-3, 10, z0), Map3DPoint(-3, 10, z1)],
                                                offset: -2.0, width: 3.0, structure: .bridge, island: false, edge: nil, tramStop: false),
                Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: 1),
                                                line: [Map3DPoint(3, 10, z0), Map3DPoint(3, 10, z1)],
                                                offset: 2.0, width: 3.0, structure: .bridge, island: false, edge: nil, tramStop: false),
            ]
            let placed = try XCTUnwrap(builder.planThroughTrackStudioStation(.chaozhou, indices: [0, 1]))
            XCTAssertEqual(placed.railTop, 10.0, accuracy: 0.05)
            // Forward always points North (-z), so -left (model -Y east plaza) always points East (+x).
            XCTAssertLessThan(placed.forward.z, -0.9, "Chaozhou forward points NNE (northToSouth=\(northToSouth))")
            XCTAssertGreaterThan((-placed.left).x, 0.9, "Chaozhou -Y front faces East (northToSouth=\(northToSouth))")
            // Model origin shifted +6.5 m East of track centreline (0, 0) so Y ∈ [-16, +29] straddles tracks cleanly.
            XCTAssertEqual(placed.origin.x, 6.5, accuracy: 0.1)
            XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(0, 5, 0)))
            XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(0, 5, 48)))
            XCTAssertFalse(placed.pierExclusion.contains(Map3DPoint(0, 5, 51)))
            let cells = builder.addThroughTrackStudioStation(placed)
            XCTAssertFalse(cells.isEmpty)
            XCTAssertEqual(builder.state.stations.houseTriangleCount, 3756)
            XCTAssertEqual(builder.state.stations.houseFootprints.count, 1)
        }

        let pingtungEntry = try station(Map3DStudioStation.pingtung.rawValue)
        let ptAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: pingtungEntry.latitude, longitudeDegrees: pingtungEntry.longitude))
        let ptWorld = GameWorld.newGame(anchor: ptAnchor)
        let ptFrame = try XCTUnwrap(RealWorldFrame(world: ptWorld))
        let ptPos = ptFrame.worldPosition(latitude: pingtungEntry.latitude, longitude: pingtungEntry.longitude)
        let ptRegion = WorldRegion(minX: ptPos.x - reach, minY: ptPos.y - reach, maxX: ptPos.x + reach, maxY: ptPos.y + reach)

        for westToEast in [false, true] {
            var builder = Map3DScene.Builder(originX: ptPos.x.rounded(), originY: ptPos.y.rounded(), region: ptRegion, world: ptWorld)
            let x0: Float = westToEast ? -80 : 80
            let x1: Float = westToEast ? 80 : -80
            builder.state.platforms.laidPlatforms = [
                Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: 2),
                                                line: [Map3DPoint(x0, 10, -2.5), Map3DPoint(x1, 10, -2.5)],
                                                offset: -2.0, width: 3.0, structure: .bridge, island: false, edge: nil, tramStop: false),
                Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: 2),
                                                line: [Map3DPoint(x0, 10, 2.5), Map3DPoint(x1, 10, 2.5)],
                                                offset: 2.0, width: 3.0, structure: .bridge, island: false, edge: nil, tramStop: false),
            ]
            let placed = try XCTUnwrap(builder.planThroughTrackStudioStation(.pingtung, indices: [0, 1]))
            XCTAssertEqual(placed.railTop, 10.0, accuracy: 0.05)
            // Forward always points WNW (-x), so -left (model -Y front plaza) always points North (-z).
            XCTAssertLessThan(placed.forward.x, -0.9, "Pingtung forward points WNW (westToEast=\(westToEast))")
            XCTAssertLessThan((-placed.left).z, -0.9, "Pingtung -Y front faces North (westToEast=\(westToEast))")
            // Model origin shifted 4.75 m North (-z) of track centreline so Y ∈ [-9, +18.5] straddles tracks cleanly.
            XCTAssertEqual(placed.origin.z, -4.75, accuracy: 0.1)
            XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(0, 5, 0)))
            XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(49, 5, 0)))
            XCTAssertFalse(placed.pierExclusion.contains(Map3DPoint(52, 5, 0)))
            let cells = builder.addThroughTrackStudioStation(placed)
            XCTAssertFalse(cells.isEmpty)
            XCTAssertEqual(builder.state.stations.houseTriangleCount, 3916)
            XCTAssertEqual(builder.state.stations.houseFootprints.count, 1)
        }
    }

    /// Decision 1663: Taimali's seven-bay shallow-arch cream eaves, 8 front/rear
    /// grey stone corbels and rear pilasters, 3 distinct upper-left white louvres,
    /// and stepped platform canopy; Dawu's right-side mustard-ochre semi-circular
    /// glazed stair tower with double-rail parapet railing, rear-right high tower
    /// with rooftop steel water tanks, deep green marble porch and fascia band,
    /// and four-bay platform gallery with ochre arch beams.
    func testTaimaliAndDawuStationsDecodeAndShowArchitecturalFeatures() throws {
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )

        let taimali = Map3DStudioStation.taimali
        XCTAssertFalse(taimali.isThroughTrack)
        XCTAssertTrue(taimali.backsOnThePlatforms)
        XCTAssertEqual(taimali.perMetre, 1000)
        XCTAssertEqual(taimali.meshPalette, [
            Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.limestoneWarm,
            Map3DPalette.shopAwnings[3], Map3DPalette.concrete, Map3DPalette.portal,
            Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        for colour in taimali.meshPalette {
            XCTAssertTrue(paletteHexes.contains(colour), "taimali colour not in Map3DPalette")
        }
        let taimaliEntry = try station(taimali.rawValue)
        XCTAssertEqual(taimaliEntry.name, "太麻里")
        XCTAssertEqual(taimaliEntry.system, "tra_sched")
        XCTAssertEqual(taimaliEntry.lines, ["南迴線"])
        XCTAssertEqual(taimaliEntry.latitude, 22.618985, accuracy: 0.0005)
        XCTAssertEqual(taimaliEntry.longitude, 121.004662, accuracy: 0.0005)
        XCTAssertLessThan(try XCTUnwrap(taimali.model(far: true)).triangleCount * 2,
                          try XCTUnwrap(taimali.model(far: false)).triangleCount)

        let taimaliBayXs: [Float] = [-19.2, -14.2, -9.2, -4.2, 0.8, 5.8, 10.8, 15.8]
        for far in [false, true] {
            let model = try checkedStudioModel(taimali, name: "太麻里", far: far,
                                               front: -15.1, platformEdge: 5.8,
                                               farPalette: taimali.meshPalette)
            let vertices = model.vertices, label = model.name
            XCTAssertEqual(model.minimum.x, -28.4, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 28.4, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.z, 9.6, accuracy: 0.005, label)

            // 8 2F grey stone corbels on both front (-Y) and rear (+Y) eaves, plus 8 rear 2F brick pilasters.
            let frontCorbels = vertices.filter { $0.color == Map3DPalette.portal && $0.y < -12 && $0.z > 8.5 }
            let rearCorbels = vertices.filter { $0.color == Map3DPalette.portal && $0.y > -5 && $0.z > 8.5 }
            let rearPilasters = vertices.filter { $0.color == Map3DPalette.redBrick && $0.y > -5 && $0.z > 5.5 }
            for x in taimaliBayXs {
                XCTAssertTrue(frontCorbels.contains { abs($0.x - x) < 0.25 }, "2F front corbel \(x) \(label)")
                XCTAssertTrue(rearCorbels.contains { abs($0.x - x) < 0.25 }, "2F rear corbel \(x) \(label)")
                XCTAssertTrue(rearPilasters.contains { abs($0.x - x) < 0.35 }, "2F rear pilaster \(x) \(label)")
            }
            // 1F 4-bay projecting front porch (X = -9.2..+10.8) carries 5 grey stone corbels.
            let porchCorbels = vertices.filter { $0.color == Map3DPalette.portal && $0.y < -14 && $0.z > 3.8 && $0.z < 5.5 }
            for x: Float in [-9.2, -4.2, 0.8, 5.8, 10.8] {
                XCTAssertTrue(porchCorbels.contains { abs($0.x - x) < 0.25 }, "1F porch corbel \(x) \(label)")
            }
            // 3 distinct upper-left white louvres with clear brick gaps at X = -14.20 and X = -11.70.
            let upperLouvres = vertices.filter { $0.color == Map3DPalette.shopAwnings[3] && $0.x < -9 && $0.z > 5.5 }
            XCTAssertEqual(Set(upperLouvres.map { ($0.x * 100).rounded() }).count, 6, "3 separate 2F louvres \(label)")
            XCTAssertFalse(upperLouvres.contains { abs($0.x + 14.2) < 0.2 }, "pier gap at -14.2 \(label)")
            XCTAssertFalse(upperLouvres.contains { abs($0.x + 11.7) < 0.15 }, "brick mullion gap at -11.7 \(label)")
            // Full-width cream eaves reach ±28.4 m; platform-side canopy reaches Y = +5.8 m over X ∈ [-24.9, +9.5].
            let platformCanopy = vertices.filter { $0.color == Map3DPalette.limestoneWarm && $0.y > 5.75 }
            XCTAssertEqual(platformCanopy.map(\.x).min() ?? 0, -24.9, accuracy: 0.05, "platform canopy left \(label)")
            XCTAssertEqual(platformCanopy.map(\.x).max() ?? 0, 9.5, accuracy: 0.05, "platform canopy right \(label)")
            // Platform-side stainless railings are near-only and rise to Z = 1.86 m (1.26 m above 0.60 m plinth).
            let platformRailings = vertices.filter { $0.color == Map3DPalette.portal && $0.y > 4.5 && $0.z < 2.2 }
            if far {
                XCTAssertTrue(platformRailings.isEmpty, "far omits platform corridor railings")
            } else {
                XCTAssertEqual(platformRailings.map(\.z).max() ?? 0, 1.86, accuracy: 0.02, "near platform railing top")
            }
        }

        let dawu = Map3DStudioStation.dawu
        XCTAssertFalse(dawu.isThroughTrack)
        XCTAssertTrue(dawu.backsOnThePlatforms)
        XCTAssertEqual(dawu.perMetre, 1000)
        XCTAssertEqual(dawu.meshPalette, [
            Map3DPalette.hallWalls[0], Map3DPalette.hallWalls[2], Map3DPalette.slatGold,
            Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.bracketGreen, Map3DPalette.concrete,
            Map3DPalette.tankSteel, Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
        ])
        for colour in dawu.meshPalette {
            XCTAssertTrue(paletteHexes.contains(colour), "dawu colour not in Map3DPalette")
        }
        let dawuEntry = try station(dawu.rawValue)
        XCTAssertEqual(dawuEntry.name, "大武")
        XCTAssertEqual(dawuEntry.system, "tra_sched")
        XCTAssertEqual(dawuEntry.lines, ["南迴線"])
        XCTAssertEqual(dawuEntry.latitude, 22.365479, accuracy: 0.0005)
        XCTAssertEqual(dawuEntry.longitude, 120.900655, accuracy: 0.0005)
        XCTAssertLessThan(try XCTUnwrap(dawu.model(far: true)).triangleCount * 2,
                          try XCTUnwrap(dawu.model(far: false)).triangleCount)

        for far in [false, true] {
            let model = try checkedStudioModel(dawu, name: "大武", far: far,
                                               front: -6.8, platformEdge: 5.8,
                                               farPalette: dawu.meshPalette)
            let vertices = model.vertices, label = model.name
            XCTAssertEqual(model.minimum.x, -11.62, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 11.62, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.z, 12.8, accuracy: 0.005, label)

            // Right-side (+X) three-storey mustard-ochre semi-circular tower with double-rail balustrade in both LODs.
            let roundTower = vertices.filter { $0.color == Map3DPalette.slatGold && $0.x > 5 }
            XCTAssertEqual(roundTower.map(\.x).max() ?? 0, 11.62, accuracy: 0.02, "round tower right \(label)")
            XCTAssertEqual(roundTower.map(\.z).max() ?? 0, 10.2, accuracy: 0.02, "round tower parapet \(label)")
            let towerRails = vertices.filter { $0.color == Map3DPalette.tymetroDark && $0.x > 5 && $0.z > 10.4 }
            XCTAssertTrue(towerRails.contains { $0.z >= 10.65 && $0.z <= 10.75 }, "tower lower rail \(label)")
            XCTAssertTrue(towerRails.contains { $0.z >= 11.11 && $0.z <= 11.21 }, "tower upper rail \(label)")

            // Rear-right equipment tower peaks at 12.80 m with twin steel water tanks on top.
            let highTower = vertices.filter { $0.color == Map3DPalette.hallWalls[0] && $0.z > 12.0 }
            XCTAssertEqual(highTower.map(\.x).min() ?? 0, 0.6, accuracy: 0.05, "high tower left \(label)")
            XCTAssertEqual(highTower.map(\.x).max() ?? 0, 5.0, accuracy: 0.05, "high tower right \(label)")
            XCTAssertEqual(highTower.map(\.z).max() ?? 0, 12.8, accuracy: 0.02, "high tower peak \(label)")
            let waterTanks = vertices.filter { $0.color == Map3DPalette.tankSteel && $0.z > 11.5 }
            XCTAssertFalse(waterTanks.isEmpty, "rooftop steel water tanks \(label)")
            XCTAssertEqual(waterTanks.map(\.z).max() ?? 0, 12.55, accuracy: 0.02, "water tank top \(label)")

            // Deep green marble projecting front porch (Y = -6.8 m) and upper horizontal fascia band (Z = 5.1..5.9 m).
            let marblePorch = vertices.filter { $0.color == Map3DPalette.bracketGreen && $0.y < -6.5 }
            XCTAssertFalse(marblePorch.isEmpty, "marble green porch \(label)")
            let marbleBand = vertices.filter { $0.color == Map3DPalette.bracketGreen && $0.z > 5.0 }
            XCTAssertEqual(marbleBand.map(\.x).min() ?? 0, -5.1, accuracy: 0.05, "marble band left \(label)")
            XCTAssertEqual(marbleBand.map(\.x).max() ?? 0, 5.4, accuracy: 0.05, "marble band right \(label)")

            // Platform-side 4-bay 5-column gallery reaches Y = +5.80 m with ochre shallow-arch soffit beams.
            let rearGallery = vertices.filter { $0.color == Map3DPalette.hallWalls[0] && $0.y > 5.75 }
            XCTAssertEqual(rearGallery.map(\.x).min() ?? 0, -11.0, accuracy: 0.05, "rear gallery left \(label)")
            XCTAssertEqual(rearGallery.map(\.x).max() ?? 0, 3.4, accuracy: 0.05, "rear gallery right \(label)")
            let rearBeams = vertices.filter { $0.color == Map3DPalette.slatGold && $0.y > 5.0 && $0.z > 3.0 }
            XCTAssertEqual(rearBeams.map(\.x).min() ?? 0, -10.65, accuracy: 0.05, "rear ochre beams left \(label)")
            XCTAssertEqual(rearBeams.map(\.x).max() ?? 0, 2.9, accuracy: 0.05, "rear ochre beams right \(label)")
        }
    }

    /// Decision 1768: Changhua's eleven white bow arches, central diagrid
    /// glass box and glass-block wings, and Xinying's projecting concrete
    /// frame, sign panels, porch canopy and white lift tower; both back on
    /// the platforms at `Y = +5.80 m` and use `--centimetres`.
    func testChanghuaAndXinyingStationsDecodeAndShowArchitecturalFeatures() throws {
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )

        let changhua = Map3DStudioStation.changhua
        XCTAssertFalse(changhua.isThroughTrack)
        XCTAssertTrue(changhua.backsOnThePlatforms)
        XCTAssertNil(changhua.throughTrackLayout)
        XCTAssertEqual(changhua.perMetre, 100)
        XCTAssertEqual(changhua.meshPalette, [
            Map3DPalette.tileWhite, Map3DPalette.concrete, Map3DPalette.concreteWalls[2],
            Map3DPalette.shedWalls[1], Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen,
            Map3DPalette.portal, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        for colour in changhua.meshPalette {
            XCTAssertTrue(paletteHexes.contains(colour), "changhua colour not in Map3DPalette")
        }
        let changhuaEntry = try station(changhua.rawValue)
        XCTAssertEqual(changhuaEntry.system, "tra_sched")
        XCTAssertEqual(changhuaEntry.lines, ["山線", "海線", "縱貫線南段"])
        XCTAssertEqual(changhuaEntry.latitude, 24.081649, accuracy: 0.0005)
        XCTAssertEqual(changhuaEntry.longitude, 120.53825, accuracy: 0.0005)
        XCTAssertLessThan(try XCTUnwrap(changhua.model(far: true)).triangleCount * 2,
                          try XCTUnwrap(changhua.model(far: false)).triangleCount)

        for far in [false, true] {
            let model = try checkedStudioModel(changhua, name: "彰化", far: far, front: -20.06, platformEdge: 5.8,
                                               farPalette: changhua.meshPalette)
            let vertices = model.vertices, label = model.name
            XCTAssertEqual(model.minimum.x, -36.86, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 36.86, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.z, 12.8, accuracy: 0.005, label)
            // Eleven white bow-arch canopies on the front: wing crowns 4.88 m, middle three 4.63 m.
            let arches = vertices.filter { $0.color == Map3DPalette.tileWhite }
            XCTAssertEqual(arches.map(\.z).max() ?? 0, 4.88, accuracy: 0.01, "wing arch crown \(label)")
            XCTAssertEqual(arches.map(\.z).min() ?? 0, 3.85, accuracy: 0.01, "arch springing \(label)")
            XCTAssertTrue(arches.contains { abs($0.z - 4.63) < 0.01 }, "middle arch crown \(label)")
            XCTAssertTrue(arches.allSatisfy { $0.y < -17.5 }, "arches on the front \(label)")
            // The central glazed box's dark frame tops out at 12.80 m; its diagrid stays inside it.
            let boxFrame = vertices.filter { $0.color == Map3DPalette.tymetroDark && $0.z > 12.0 }
            XCTAssertEqual(boxFrame.map(\.x).min() ?? 0, -3.22, accuracy: 0.02, "box left \(label)")
            XCTAssertEqual(boxFrame.map(\.x).max() ?? 0, 7.58, accuracy: 0.02, "box right \(label)")
            let diagrid = vertices.filter { $0.color == Map3DPalette.slateRoofTile }
            XCTAssertFalse(diagrid.isEmpty, "diagrid \(label)")
            XCTAssertTrue(diagrid.allSatisfy { $0.x > -3.22 && $0.x < 7.58 && $0.z > 5.5 && $0.z < 12.5 }, "diagrid in the box \(label)")
            // Glass-block panels only in the two wings, never in the box.
            let glassBlock = vertices.filter { $0.color == Map3DPalette.shedWalls[1] }
            XCTAssertTrue(glassBlock.contains { $0.x < -10 }, "left wing glass block \(label)")
            XCTAssertTrue(glassBlock.contains { $0.x > 15 }, "right wing glass block \(label)")
            XCTAssertFalse(glassBlock.contains { $0.x > -3 && $0.x < 7.4 }, "no glass block in the box \(label)")
            // Platform-side corridor canopy reaches Y = +5.80 m at 3.40–3.70 m over the whole length.
            let canopy = vertices.filter { $0.color == Map3DPalette.portal && $0.y > 5.75 }
            XCTAssertEqual(canopy.map(\.x).min() ?? 0, -36.68, accuracy: 0.02, "platform canopy left \(label)")
            XCTAssertEqual(canopy.map(\.x).max() ?? 0, 36.68, accuracy: 0.02, "platform canopy right \(label)")
            XCTAssertEqual(canopy.map(\.z).max() ?? 0, 3.7, accuracy: 0.02, "platform canopy top \(label)")
        }

        let xinying = Map3DStudioStation.xinying
        XCTAssertFalse(xinying.isThroughTrack)
        XCTAssertTrue(xinying.backsOnThePlatforms)
        XCTAssertNil(xinying.throughTrackLayout)
        XCTAssertEqual(xinying.perMetre, 100)
        XCTAssertEqual(xinying.meshPalette, [
            Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.concreteWalls[2],
            Map3DPalette.tileWhite, Map3DPalette.patinaGreen, Map3DPalette.portal,
            Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        for colour in xinying.meshPalette {
            XCTAssertTrue(paletteHexes.contains(colour), "xinying colour not in Map3DPalette")
        }
        let xinyingEntry = try station(xinying.rawValue)
        XCTAssertEqual(xinyingEntry.system, "tra_sched")
        XCTAssertEqual(xinyingEntry.lines, ["縱貫線南段"])
        XCTAssertEqual(xinyingEntry.latitude, 23.306423, accuracy: 0.0005)
        XCTAssertEqual(xinyingEntry.longitude, 120.323291, accuracy: 0.0005)
        XCTAssertLessThan(try XCTUnwrap(xinying.model(far: true)).triangleCount * 2,
                          try XCTUnwrap(xinying.model(far: false)).triangleCount)

        for far in [false, true] {
            let model = try checkedStudioModel(xinying, name: "新營", far: far, front: -13.63, platformEdge: 5.8,
                                               farPalette: xinying.meshPalette)
            let vertices = model.vertices, label = model.name
            XCTAssertEqual(model.minimum.x, -38.1, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 38.1, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.z, 15.2, accuracy: 0.005, label)
            // The central seven-bay concrete frame tops out at 10.60 m over X −26.10..+5.05.
            let frameTop = vertices.filter { $0.color == Map3DPalette.concrete && $0.z > 10.0 }
            XCTAssertEqual(frameTop.map(\.x).min() ?? 0, -26.1, accuracy: 0.02, "frame left \(label)")
            XCTAssertEqual(frameTop.map(\.x).max() ?? 0, 5.05, accuracy: 0.02, "frame right \(label)")
            XCTAssertEqual(frameTop.map(\.z).max() ?? 0, 10.6, accuracy: 0.02, "frame top \(label)")
            // Six plain sign panels stand on the frame's front, 10.60–12.40 m.
            let signs = vertices.filter { $0.color == Map3DPalette.concreteWalls[2] && $0.z > 10.5 }
            XCTAssertEqual(signs.map(\.z).min() ?? 0, 10.6, accuracy: 0.02, "sign foot \(label)")
            XCTAssertEqual(signs.map(\.z).max() ?? 0, 12.4, accuracy: 0.02, "sign top \(label)")
            XCTAssertTrue(signs.allSatisfy { $0.y < -13 }, "signs on the front \(label)")
            // The entrance canopy stays inside the recessed porch (X −25.40..−8.65, Y −13.55..−10.80).
            let canopy = vertices.filter { $0.color == Map3DPalette.slateRoofTile && $0.z < 4 }
            XCTAssertEqual(canopy.map(\.x).min() ?? 0, -25.4, accuracy: 0.02, "canopy left \(label)")
            XCTAssertEqual(canopy.map(\.x).max() ?? 0, -8.65, accuracy: 0.02, "canopy right \(label)")
            XCTAssertEqual(canopy.map(\.y).min() ?? 0, -13.55, accuracy: 0.02, "canopy front \(label)")
            // The white lift tower on the platform side rises to 15.20 m (its dark coping on top).
            let tower = vertices.filter { $0.color == Map3DPalette.tileWhite && $0.z > 12.5 }
            XCTAssertEqual(tower.map(\.x).min() ?? 0, 20.0, accuracy: 0.02, "tower left \(label)")
            XCTAssertEqual(tower.map(\.x).max() ?? 0, 25.5, accuracy: 0.02, "tower right \(label)")
            XCTAssertTrue(vertices.contains { $0.color == Map3DPalette.slateRoofTile && $0.z > 15.1 && $0.x > 19.9 }, "tower coping \(label)")
        }
    }

    /// Decision 1768: Yuanlin's elevated through-track hall keeps its
    /// `Y ±10.50, Z 7.55–13.50 m` corridor clear before and after stretching
    /// to `railTop = 10 m`, its street-level hall and east entrance canopy
    /// grounded, and its `-Y` front facing east; Douliu's concourse spans its
    /// tracks on the ground (`Y -11.50..+21.20, Z 0–6.50 m` clear), is not
    /// stretched, and faces its `-Y` front north-west, whichever way the
    /// platforms were laid.
    func testYuanlinAndDouliuThroughTrackStationsDecodeClearanceAndPlacement() throws {
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )
        func centroids(_ vertices: [Map3DVertex]) -> [(x: Float, y: Float, z: Float)] {
            stride(from: 0, to: vertices.count, by: 3).map { start in
                let a = vertices[start], b = vertices[start + 1], c = vertices[start + 2]
                return ((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3, (a.z + b.z + c.z) / 3)
            }
        }

        let yuanlin = Map3DStudioStation.yuanlin
        XCTAssertTrue(yuanlin.isThroughTrack)
        XCTAssertFalse(yuanlin.backsOnThePlatforms)
        XCTAssertEqual(yuanlin.perMetre, 100)
        let yuanlinLayout = try XCTUnwrap(yuanlin.throughTrackLayout)
        XCTAssertFalse(yuanlinLayout.groundLevel)
        XCTAssertEqual(yuanlinLayout.trackCenterY, 0, accuracy: 0.01)
        XCTAssertEqual(yuanlin.meshPalette, [
            Map3DPalette.tileWhite, Map3DPalette.tankSteel, Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.containers[0], Map3DPalette.patinaGreen,
            Map3DPalette.roofSlate, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        let douliu = Map3DStudioStation.douliu
        XCTAssertTrue(douliu.isThroughTrack)
        XCTAssertFalse(douliu.backsOnThePlatforms)
        XCTAssertEqual(douliu.perMetre, 100)
        let douliuLayout = try XCTUnwrap(douliu.throughTrackLayout)
        XCTAssertTrue(douliuLayout.groundLevel)
        XCTAssertEqual(douliuLayout.trackCenterY, 4.85, accuracy: 0.01)
        XCTAssertEqual(douliu.meshPalette, [
            Map3DPalette.taipeiTempleOpeningWarm, Map3DPalette.gymGreen, Map3DPalette.tileWhite,
            Map3DPalette.tankSteel, Map3DPalette.concreteWalls[2], Map3DPalette.mtrSilver,
            Map3DPalette.concrete, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])
        for own in [yuanlin, douliu] {
            for colour in own.meshPalette {
                XCTAssertTrue(paletteHexes.contains(colour), "\(own.name): colour not in Map3DPalette")
            }
            XCTAssertLessThan(try XCTUnwrap(own.model(far: true)).triangleCount * 2,
                              try XCTUnwrap(own.model(far: false)).triangleCount, own.name)
        }
        let yuanlinEntry = try station(yuanlin.rawValue)
        XCTAssertEqual(yuanlinEntry.name, "員林")
        XCTAssertEqual(yuanlinEntry.system, "tra_sched")
        XCTAssertEqual(yuanlinEntry.lines, ["縱貫線南段"])
        XCTAssertEqual(yuanlinEntry.latitude, 23.959349, accuracy: 0.0005)
        XCTAssertEqual(yuanlinEntry.longitude, 120.569674, accuracy: 0.0005)
        let douliuEntry = try station(douliu.rawValue)
        XCTAssertEqual(douliuEntry.name, "斗六")
        XCTAssertEqual(douliuEntry.system, "tra_sched")
        XCTAssertEqual(douliuEntry.lines, ["縱貫線南段"])
        XCTAssertEqual(douliuEntry.latitude, 23.711823, accuracy: 0.0005)
        XCTAssertEqual(douliuEntry.longitude, 120.541144, accuracy: 0.0005)

        for far in [false, true] {
            let model = try XCTUnwrap(yuanlin.model(far: far))
            let label = "員林 far=\(far)"
            XCTAssertEqual(model.minimum.x, -50, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 50, accuracy: 0.005, label)
            XCTAssertEqual(model.minimum.y, -13.6, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.y, 13.6, accuracy: 0.005, label)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(yuanlin.meshPalette), label)
            for c in centroids(model.vertices) {
                XCTAssertFalse(abs(c.y) < 10.45 && c.z > 7.56 && c.z < 13.45, "\(label) centroid (\(c.y), \(c.z)) inside clearance")
            }
            // Stretched to railTop = 10 m: deck top 9.6 m, so everything above 5.25 m rises 2.1 m.
            var stretched = Map3DMesh()
            yuanlin.appendThroughTrack(model, to: &stretched, at: .zero,
                                       forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1), railTop: 10)
            XCTAssertEqual(stretched.triangleCount, model.triangleCount, label)
            let bounds = try XCTUnwrap(stretched.bounds)
            XCTAssertEqual(bounds.min.y, 0, accuracy: 0.02, "grounded \(label)")
            XCTAssertEqual(bounds.max.y, 17.5 + 2.1, accuracy: 0.05, "lifted top \(label)")
            for c in centroids(stretched.vertices) {
                // World z = -model y because left = (0, 0, -1); world y is up.
                XCTAssertFalse(abs(c.z) < 10.45 && c.y > 9.66 && c.y < 15.55, "\(label) stretched centroid inside lifted clearance")
            }
            // The street-level hall glazing and the east entrance canopy's red band stay where they were.
            for colour in [Map3DPalette.paneSky, Map3DPalette.containers[0]] {
                let before = model.vertices.filter { $0.color == colour }.map(\.z).max() ?? 0
                let after = stretched.vertices.filter { $0.color == colour }.map(\.y).max() ?? 0
                XCTAssertEqual(after, before, accuracy: 0.01, "grounded hall \(label)")
                XCTAssertLessThan(after, 5.25, label)
            }
            // The red band hangs from the canopy on the east front (-Y).
            XCTAssertTrue(model.vertices.filter { $0.color == Map3DPalette.containers[0] }.allSatisfy { $0.y < -13.5 }, label)
        }

        for far in [false, true] {
            let model = try XCTUnwrap(douliu.model(far: far))
            let label = "斗六 far=\(far)"
            XCTAssertEqual(model.minimum.x, -19.24, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 19.24, accuracy: 0.005, label)
            XCTAssertEqual(model.minimum.y, -33.04, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.y, 33.04, accuracy: 0.005, label)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(douliu.meshPalette), label)
            // Nothing under the span: the ground corridor is clear from the ground up to 6.50 m.
            for c in centroids(model.vertices) {
                XCTAssertFalse(c.y > -11.45 && c.y < 21.15 && c.z < 6.45, "\(label) centroid (\(c.y), \(c.z)) inside clearance")
            }
            XCTAssertFalse(model.vertices.contains { $0.y > -11.45 && $0.y < 21.15 && $0.z < 6.5 }, "\(label): no plinth under the span")
            // The corner tower's twin-arc crown peaks at 16.20 m; the plinths stand at both ends only.
            XCTAssertTrue(model.vertices.contains { $0.z > 16.15 }, label)
            let plinth = model.vertices.filter { $0.color == Map3DPalette.concrete && $0.z < 0.5 }
            XCTAssertTrue(plinth.contains { $0.y < -12 }, "front plinth \(label)")
            XCTAssertTrue(plinth.contains { $0.y > 21.4 }, "rear plinth \(label)")
            // Not stretched whatever railTop is passed.
            var placed = Map3DMesh()
            douliu.appendThroughTrack(model, to: &placed, at: .zero,
                                      forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1), railTop: 0.3)
            let bounds = try XCTUnwrap(placed.bounds)
            XCTAssertEqual(bounds.min.y, 0, accuracy: 0.02, label)
            XCTAssertEqual(bounds.max.y, 16.2, accuracy: 0.02, label)
        }

        let reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        func builder(at entry: Map3DStationKit.Station) throws -> Map3DScene.Builder {
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: entry.latitude, longitudeDegrees: entry.longitude))
            let world = GameWorld.newGame(anchor: anchor)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let at = frame.worldPosition(latitude: entry.latitude, longitude: entry.longitude)
            let region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            return Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(), region: region, world: world)
        }
        func platforms(_ id: Int, along: Map3DPoint, height: Float, structure: TrackStructure,
                       reversed: Bool) -> [Map3DScene.Builder.LaidPlatform] {
            let across = Map3DPoint(-along.z, 0, along.x)
            return [-2.5, 2.5].map { (side: Float) in
                let start = across * side + along * (reversed ? 80 : -80) + Map3DPoint(0, height, 0)
                let end = across * side + along * (reversed ? -80 : 80) + Map3DPoint(0, height, 0)
                return Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: id), line: [start, end],
                                                       offset: side < 0 ? -2 : 2, width: 3, structure: structure,
                                                       island: false, edge: nil, tramStop: false)
            }
        }

        for reversed in [false, true] {
            var yuanlinBuilder = try builder(at: yuanlinEntry)
            yuanlinBuilder.state.platforms.laidPlatforms = platforms(3, along: Map3DPoint(0, 0, 1), height: 10, structure: .bridge, reversed: reversed)
            // A viaduct station is not planned as a ground one, nor Douliu on a viaduct.
            XCTAssertNil(yuanlinBuilder.planThroughTrackStudioStation(.douliu, indices: [0, 1]))
            let placed = try XCTUnwrap(yuanlinBuilder.planThroughTrackStudioStation(.yuanlin, indices: [0, 1]))
            XCTAssertEqual(placed.railTop, 10, accuracy: 0.05)
            XCTAssertLessThan(placed.forward.z, -0.99, "Yuanlin forward points north (reversed=\(reversed))")
            XCTAssertGreaterThan((-placed.left).x, 0.99, "Yuanlin -Y front faces east (reversed=\(reversed))")
            XCTAssertEqual(placed.origin.x, 0, accuracy: 0.1)
            XCTAssertEqual(placed.origin.y, 0, accuracy: 0.05)
            XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(0, 5, 0)))
            XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(0, 5, 49)))
            XCTAssertFalse(placed.pierExclusion.contains(Map3DPoint(0, 5, 53)))
            XCTAssertFalse(yuanlinBuilder.addThroughTrackStudioStation(placed).isEmpty)
            XCTAssertEqual(yuanlinBuilder.state.stations.houseTriangleCount, 3982)
            XCTAssertEqual(yuanlinBuilder.state.stations.houseFootprints.count, 1)

            let southWest = Map3DPoint(-0.8261, 0, 0.5635)
            var douliuBuilder = try builder(at: douliuEntry)
            douliuBuilder.state.platforms.laidPlatforms = platforms(4, along: southWest, height: 0.3, structure: .surface, reversed: reversed)
            XCTAssertNil(douliuBuilder.planThroughTrackStudioStation(.yuanlin, indices: [0, 1]))
            let ground = try XCTUnwrap(douliuBuilder.planThroughTrackStudioStation(.douliu, indices: [0, 1]))
            XCTAssertEqual(ground.forward.dot(southWest), 1, accuracy: 0.01, "Douliu forward points SW (reversed=\(reversed))")
            // -Y front faces north-west: west (-x) and north (-z).
            XCTAssertLessThan((-ground.left).x, -0.5, "Douliu front west (reversed=\(reversed))")
            XCTAssertLessThan((-ground.left).z, -0.5, "Douliu front north (reversed=\(reversed))")
            // On the ground, not lifted: the model's floor is the drawn ground under the tracks.
            XCTAssertEqual(ground.railTop, 0.3, accuracy: 0.05)
            XCTAssertEqual(ground.origin.y, 0, accuracy: 0.05)
            // The corridor's middle (model Y +4.85) over the track centre.
            let corridor = ground.origin + ground.left * douliuLayout.trackCenterY
            XCTAssertEqual(corridor.x, 0, accuracy: 0.1)
            XCTAssertEqual(corridor.z, 0, accuracy: 0.1)
            XCTAssertFalse(douliuBuilder.addThroughTrackStudioStation(ground).isEmpty)
            XCTAssertEqual(douliuBuilder.state.stations.houseTriangleCount, 3848)
            XCTAssertEqual(douliuBuilder.state.stations.houseFootprints.count, 1)
        }
    }

    /// Decision 1770: Fengyuan's elevated through-track hall keeps its
    /// `Y ±12.50, Z 7.55–13.80 m` corridor clear before and after stretching
    /// to `railTop = 10 m`, its street-level 1F concourse and west four-peak
    /// origami canopy grounded, and its `-Y` west front facing WNW (Zhongzheng
    /// Rd plaza); Miaoli's ground-level cross-track concourse keeps
    /// `Y -33.00..+18.00, Z 0–6.50 m` clear under its `6.80 m` bridge soffit,
    /// is not stretched, skips the kit footbridge, faces its `+Y` tung-blossom
    /// east hall ENE and its `-Y` terrace west, whichever way the platforms
    /// were laid.
    func testFengyuanAndMiaoliThroughTrackStationsDecodeClearanceAndPlacement() throws {
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )
        func centroids(_ vertices: [Map3DVertex]) -> [(x: Float, y: Float, z: Float)] {
            stride(from: 0, to: vertices.count, by: 3).map { start in
                let a = vertices[start], b = vertices[start + 1], c = vertices[start + 2]
                return ((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3, (a.z + b.z + c.z) / 3)
            }
        }

        let fengyuan = Map3DStudioStation.fengyuan
        XCTAssertTrue(fengyuan.isThroughTrack)
        XCTAssertFalse(fengyuan.backsOnThePlatforms)
        XCTAssertEqual(fengyuan.perMetre, 100)
        let fengyuanLayout = try XCTUnwrap(fengyuan.throughTrackLayout)
        XCTAssertFalse(fengyuanLayout.groundLevel)
        XCTAssertEqual(fengyuanLayout.trackCenterY, 0, accuracy: 0.01)
        XCTAssertEqual(fengyuanLayout.halfLength, 60, accuracy: 0.01)
        XCTAssertEqual(fengyuanLayout.pierHalfWidth, 13.4, accuracy: 0.01)
        XCTAssertEqual(fengyuan.meshPalette, [
            Map3DPalette.concrete, Map3DPalette.mtrSilver, Map3DPalette.slateRoofTile,
            Map3DPalette.heritageBrick, Map3DPalette.concreteWalls[2], Map3DPalette.tymetroDark,
            Map3DPalette.roofSlate, Map3DPalette.patinaGreen, Map3DPalette.paneSky,
        ])

        let miaoli = Map3DStudioStation.miaoli
        XCTAssertTrue(miaoli.isThroughTrack)
        XCTAssertFalse(miaoli.backsOnThePlatforms)
        XCTAssertEqual(miaoli.perMetre, 100)
        let miaoliLayout = try XCTUnwrap(miaoli.throughTrackLayout)
        XCTAssertTrue(miaoliLayout.groundLevel)
        XCTAssertEqual(miaoliLayout.trackCenterY, -7.5, accuracy: 0.01)
        XCTAssertEqual(miaoliLayout.pierHalfWidth, 25.5, accuracy: 0.01)
        XCTAssertEqual(miaoli.meshPalette, [
            Map3DPalette.mtrSilver, Map3DPalette.tankSteel, Map3DPalette.tileWhite,
            Map3DPalette.concrete, Map3DPalette.slatGold, Map3DPalette.heritageBrick,
            Map3DPalette.portal, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
        ])

        for own in [fengyuan, miaoli] {
            for colour in own.meshPalette {
                XCTAssertTrue(paletteHexes.contains(colour), "\(own.name): colour not in Map3DPalette")
            }
            XCTAssertLessThan(try XCTUnwrap(own.model(far: true)).triangleCount * 2,
                              try XCTUnwrap(own.model(far: false)).triangleCount, own.name)
        }

        let fengyuanEntry = try station(fengyuan.rawValue)
        XCTAssertEqual(fengyuanEntry.name, "豐原")
        XCTAssertEqual(fengyuanEntry.system, "tra_sched")
        XCTAssertEqual(fengyuanEntry.lines, ["山線"])
        XCTAssertEqual(fengyuanEntry.latitude, 24.254532, accuracy: 0.0005)
        XCTAssertEqual(fengyuanEntry.longitude, 120.723706, accuracy: 0.0005)

        let miaoliEntry = try station(miaoli.rawValue)
        XCTAssertEqual(miaoliEntry.name, "苗栗")
        XCTAssertEqual(miaoliEntry.system, "tra_sched")
        XCTAssertEqual(miaoliEntry.lines, ["山線"])
        XCTAssertEqual(miaoliEntry.latitude, 24.569234, accuracy: 0.0005)
        XCTAssertEqual(miaoliEntry.longitude, 120.822282, accuracy: 0.0005)

        for far in [false, true] {
            let model = try XCTUnwrap(fengyuan.model(far: far))
            let label = "豐原 far=\(far)"
            XCTAssertEqual(model.minimum.x, -60, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 60, accuracy: 0.005, label)
            XCTAssertEqual(model.minimum.y, -16, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.y, 15, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.z, 19.5, accuracy: 0.005, label)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(fengyuan.meshPalette), label)
            // Through-track clearance corridor Y ±12.50, Z 7.55..13.80 m.
            for c in centroids(model.vertices) {
                XCTAssertFalse(abs(c.y) < 12.45 && c.z > 7.56 && c.z < 13.75, "\(label) centroid (\(c.y), \(c.z)) inside clearance")
            }
            // Architectural features: west origami timber canopy (-Y), protruding silver cap boxes
            // atop shorter west columns, slanted teal skylights, and east open H-frame crossbeams (+Y).
            let canopy = model.vertices.filter { $0.color == Map3DPalette.heritageBrick }
            XCTAssertEqual(canopy.map(\.y).min() ?? 0, -16, accuracy: 0.02, "west canopy front \(label)")
            XCTAssertEqual(canopy.map(\.y).max() ?? 0, -11.5, accuracy: 0.02, "west canopy rear \(label)")
            XCTAssertEqual(canopy.map(\.z).max() ?? 0, 5.4, accuracy: 0.02, "west canopy peak \(label)")
            let capBoxes = model.vertices.filter { $0.color == Map3DPalette.mtrSilver && $0.y < -13.9 }
            XCTAssertEqual(capBoxes.map(\.z).max() ?? 0, 18.7, accuracy: 0.02, "west silver cap box top \(label)")
            XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.patinaGreen && $0.z > 17.5 }, "teal skylights \(label)")
            XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.concrete && $0.y > 13.7 && $0.z > 18.8 }, "east H-frame \(label)")

            // Stretched to railTop = 10 m: deck top 9.6 m, everything above 5.80 m rises 2.1 m.
            var stretched = Map3DMesh()
            fengyuan.appendThroughTrack(model, to: &stretched, at: .zero,
                                        forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1), railTop: 10)
            XCTAssertEqual(stretched.triangleCount, model.triangleCount, label)
            let bounds = try XCTUnwrap(stretched.bounds)
            XCTAssertEqual(bounds.min.y, 0, accuracy: 0.02, "grounded \(label)")
            XCTAssertEqual(bounds.max.y, 19.5 + 2.1, accuracy: 0.05, "lifted top \(label)")
            for c in centroids(stretched.vertices) {
                // World z = -model y because left = (0, 0, -1); world y is up.
                XCTAssertFalse(abs(c.z) < 12.45 && c.y > 9.66 && c.y < 15.85, "\(label) stretched centroid inside lifted clearance")
            }
            // West origami timber canopy and canopy steel frame (≤ 5.70 m) remain grounded.
            let canopyAfter = stretched.vertices.filter { $0.color == Map3DPalette.heritageBrick }.map(\.y)
            XCTAssertEqual(canopyAfter.max() ?? 0, 5.4, accuracy: 0.01, "canopy grounded \(label)")
            XCTAssertEqual(canopyAfter.min() ?? 0, 3.82, accuracy: 0.01, "canopy base grounded \(label)")
            let canopyFrameAfter = stretched.vertices.filter {
                $0.color == Map3DPalette.slateRoofTile && $0.z > 11.5 && $0.y < 7.0
            }.map(\.y)
            XCTAssertEqual(canopyFrameAfter.max() ?? 0, 5.7, accuracy: 0.02, "canopy frame grounded \(label)")
        }

        for far in [false, true] {
            let model = try XCTUnwrap(miaoli.model(far: far))
            let label = "苗栗 far=\(far)"
            XCTAssertEqual(model.minimum.x, -56.4, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.x, 26.4, accuracy: 0.005, label)
            XCTAssertEqual(model.minimum.y, -72, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.y, 42.45, accuracy: 0.005, label)
            XCTAssertEqual(model.maximum.z, 15.2, accuracy: 0.005, label)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(miaoli.meshPalette), label)
            // Ground track corridor Y -33.00..+18.00, Z 0..6.50 m is 100% clear; bridge soffit sits at 6.80 m.
            for c in centroids(model.vertices) {
                XCTAssertFalse(c.y > -32.95 && c.y < 17.95 && c.z < 6.45, "\(label) centroid (\(c.y), \(c.z)) inside clearance")
            }
            XCTAssertFalse(model.vertices.contains { $0.y > -32.95 && $0.y < 17.95 && $0.z < 6.5 }, "\(label): no geometry inside corridor")
            let bridgeOverTrack = model.vertices.filter { $0.y > -32 && $0.y < 17 }
            XCTAssertEqual(bridgeOverTrack.map(\.z).min() ?? 0, 6.8, accuracy: 0.02, "bridge soffit \(label)")
            // East hall tung blossoms (+Y), west terrace wine-red soffit (-Y), and low north annex (-X).
            let blossoms = model.vertices.filter { $0.color == Map3DPalette.slatGold }
            XCTAssertFalse(blossoms.isEmpty, label)
            XCTAssertTrue(blossoms.allSatisfy { $0.y > 37 }, "east tung blossoms \(label)")
            let wineSoffit = model.vertices.filter { $0.color == Map3DPalette.heritageBrick }
            XCTAssertFalse(wineSoffit.isEmpty, label)
            XCTAssertTrue(wineSoffit.allSatisfy { $0.y < -49 }, "west wine soffit \(label)")
            let northAnnex = model.vertices.filter { $0.x < -27 && $0.y > 18 }
            XCTAssertFalse(northAnnex.isEmpty, label)
            XCTAssertLessThan(northAnnex.map(\.z).max() ?? 99, 5.5, "low north wing \(label)")
            // Ground-level station is never stretched.
            var placed = Map3DMesh()
            miaoli.appendThroughTrack(model, to: &placed, at: .zero,
                                      forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1), railTop: 0.3)
            XCTAssertEqual(placed.triangleCount, model.triangleCount, label)
            let bounds = try XCTUnwrap(placed.bounds)
            XCTAssertEqual(bounds.min.y, 0, accuracy: 0.02, label)
            XCTAssertEqual(bounds.max.y, 15.2, accuracy: 0.02, label)
        }

        let reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        func builder(at entry: Map3DStationKit.Station) throws -> Map3DScene.Builder {
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: entry.latitude, longitudeDegrees: entry.longitude))
            let world = GameWorld.newGame(anchor: anchor)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let at = frame.worldPosition(latitude: entry.latitude, longitude: entry.longitude)
            let region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            return Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(), region: region, world: world)
        }
        func platforms(_ id: Int, along: Map3DPoint, height: Float, structure: TrackStructure,
                       reversed: Bool) -> [Map3DScene.Builder.LaidPlatform] {
            let across = Map3DPoint(-along.z, 0, along.x)
            return [-2.5, 2.5].map { (side: Float) in
                let start = across * side + along * (reversed ? 100 : -100) + Map3DPoint(0, height, 0)
                let end = across * side + along * (reversed ? -100 : 100) + Map3DPoint(0, height, 0)
                return Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: id), line: [start, end],
                                                       offset: side < 0 ? -2 : 2, width: 3, structure: structure,
                                                       island: false, edge: nil, tramStop: false)
            }
        }

        let fengyuanSSW = Map3DPoint(-0.4524, 0, 0.8918)
        let miaoliSSE = Map3DPoint(0.1925, 0, 0.9813)
        for reversed in [false, true] {
            var fyBuilder = try builder(at: fengyuanEntry)
            fyBuilder.state.platforms.laidPlatforms = platforms(5, along: fengyuanSSW, height: 10, structure: .bridge, reversed: reversed)
            XCTAssertNil(fyBuilder.planThroughTrackStudioStation(.miaoli, indices: [0, 1]))
            let fyPlaced = try XCTUnwrap(fyBuilder.planThroughTrackStudioStation(.fengyuan, indices: [0, 1]))
            XCTAssertEqual(fyPlaced.railTop, 10, accuracy: 0.05)
            XCTAssertEqual(fyPlaced.forward.dot(fengyuanSSW), 1, accuracy: 0.01, "Fengyuan forward SSW (reversed=\(reversed))")
            // -Y west front (origami canopy + cap boxes) faces WNW (-x, -z); +Y east rear (H-frames) faces ESE (+x, +z).
            XCTAssertLessThan((-fyPlaced.left).x, -0.85, "Fengyuan -Y west front faces west (reversed=\(reversed))")
            XCTAssertLessThan((-fyPlaced.left).z, -0.4, "Fengyuan -Y west front faces north-west (reversed=\(reversed))")
            XCTAssertGreaterThan(fyPlaced.left.x, 0.85, "Fengyuan +Y east rear faces east (reversed=\(reversed))")
            XCTAssertEqual(fyPlaced.origin.x, 0, accuracy: 0.1)
            XCTAssertEqual(fyPlaced.origin.y, 0, accuracy: 0.05)
            XCTAssertEqual(fyPlaced.origin.z, 0, accuracy: 0.1)
            XCTAssertTrue(fyPlaced.pierExclusion.contains(Map3DPoint(0, 5, 0)))
            XCTAssertTrue(fyPlaced.pierExclusion.contains(fengyuanSSW * 59 + Map3DPoint(0, 5, 0)))
            XCTAssertFalse(fyPlaced.pierExclusion.contains(fengyuanSSW * 63 + Map3DPoint(0, 5, 0)))
            XCTAssertFalse(fyBuilder.addThroughTrackStudioStation(fyPlaced).isEmpty)
            XCTAssertEqual(fyBuilder.state.stations.houseTriangleCount, 4552)
            XCTAssertEqual(fyBuilder.state.stations.houseFootprints.count, 1)

            let mlPlatforms = platforms(6, along: miaoliSSE, height: 0.3, structure: .surface, reversed: reversed).map {
                let outward: Float = ($0.offset < 0 ? -3.2 : 3.2) * (reversed ? -1 : 1)
                return Map3DScene.Builder.LaidPlatform(station: $0.station, line: $0.line,
                                                       offset: outward, width: 3.2,
                                                       structure: .surface, island: false, edge: nil, tramStop: false)
            }
            let mlTracks: [(points: [Map3DPoint], kind: TrackSectionKind)] = mlPlatforms.map { (points: $0.line, kind: .surface) }
            var mlBuilder = try builder(at: miaoliEntry)
            mlBuilder.state.platforms.laidPlatforms = mlPlatforms
            mlBuilder.state.track.trackLines = mlTracks
            XCTAssertNil(mlBuilder.planThroughTrackStudioStation(.fengyuan, indices: [0, 1]))
            let mlPlaced = try XCTUnwrap(mlBuilder.planThroughTrackStudioStation(.miaoli, indices: [0, 1]))
            XCTAssertEqual(mlPlaced.forward.dot(miaoliSSE), 1, accuracy: 0.01, "Miaoli forward SSE (reversed=\(reversed))")
            // +Y east main hall faces ENE (+x, -z); -Y west terrace faces WSW (-x, +z).
            XCTAssertGreaterThan(mlPlaced.left.x, 0.95, "Miaoli +Y east hall faces east (reversed=\(reversed))")
            XCTAssertLessThan(mlPlaced.left.z, -0.15, "Miaoli +Y east hall faces north-east (reversed=\(reversed))")
            XCTAssertLessThan((-mlPlaced.left).x, -0.95, "Miaoli -Y west terrace faces west (reversed=\(reversed))")
            XCTAssertEqual(mlPlaced.railTop, 0.3, accuracy: 0.05)
            XCTAssertEqual(mlPlaced.origin.y, 0, accuracy: 0.05)
            // Corridor midpoint (model Y = -7.50) sits squarely over the track centre (0, 0).
            let corridor = mlPlaced.origin + mlPlaced.left * miaoliLayout.trackCenterY
            XCTAssertEqual(corridor.x, 0, accuracy: 0.1)
            XCTAssertEqual(corridor.z, 0, accuracy: 0.1)
            mlBuilder.state.stations.throughTrackStudioStations[StationID(rawValue: 6)] = mlPlaced
            XCTAssertFalse(mlBuilder.addThroughTrackStudioStation(mlPlaced).isEmpty)
            XCTAssertEqual(mlBuilder.state.stations.houseTriangleCount, 4480)
            XCTAssertEqual(mlBuilder.state.stations.houseFootprints.count, 1)
            // Kit footbridge is skipped when Miaoli's cross-track concourse spans the platforms
            // (a twin builder without throughTrackStudioStations places a footbridge there).
            var withoutConcourse = try builder(at: miaoliEntry)
            withoutConcourse.state.platforms.laidPlatforms = mlPlatforms
            withoutConcourse.state.track.trackLines = mlTracks
            withoutConcourse.addStationCrossings(withoutConcourse.world.railwaySnapshot())
            XCTAssertFalse(withoutConcourse.state.stationCrossings.crossingKeepOut.isEmpty,
                           "Control without concourse places kit footbridge (reversed=\(reversed))")
            mlBuilder.addStationCrossings(mlBuilder.world.railwaySnapshot())
            XCTAssertTrue(mlBuilder.state.stationCrossings.crossingKeepOut.isEmpty,
                          "Miaoli skips kit footbridge (reversed=\(reversed))")
        }
    }

    /// The platform side's clear line on x 7, where the kit's buildings
    /// have their backs (only eaves and canopies reach up to a metre past
    /// it); the long side along the platforms.
    func testTheyStandBehindThePlatformLine() throws {
        for own in Map3DStudioStation.allCases {
            var kit = StationKitBuilder()
            kit.studioStation(own)
            let bounds = try XCTUnwrap(kit.mesh.bounds)
            XCTAssertGreaterThanOrEqual(bounds.min.x, 6 - 0.01, own.name)
            XCTAssertLessThan(bounds.min.x, 7 + 0.01, own.name)
            // Decision 1768: Douliu's concourse spans its tracks, so it is
            // deeper across them (66 m) than long along them (38 m).
            if own.throughTrackLayout?.groundLevel != true {
                XCTAssertGreaterThan(bounds.max.z - bounds.min.z, bounds.max.x - bounds.min.x, own.name)
            }
            XCTAssertEqual(bounds.min.y, 0.25, accuracy: 0.02, own.name)
            var far = StationKitBuilder()
            far.studioStation(own, far: true)
            let farBounds = try XCTUnwrap(far.mesh.bounds)
            XCTAssertEqual(farBounds.min.x, bounds.min.x, accuracy: 0.05, own.name)
            XCTAssertEqual(farBounds.max.z, bounds.max.z, accuracy: 0.05, own.name)
        }
    }
}
