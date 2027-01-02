import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2582 (H3 + H2 + H10):
/// 1. `Map3DFieldSeason`: 12-month realistic seasonal farmland vertex recolouring
///    for Taiwan (North / Lanyang / Central-South / East Rift), Kyushu & Yamaguchi,
///    and Kansai (0 new triangles, 0 new textures, 64 m world-grid deterministic
///    4-tone hash, 55:45 blend with `Map3DPalette.farm`, `Map3DPalette.groundMixes`
///    blend corners, half-month calendar, `Map3DSceneKey.keepsFields`), leaving
///    Hong Kong, Rovaniemi, and non-anchored maps byte-for-byte untouched.
/// 2. Rovaniemi four-season ground & non-snow rainfall fix (pure presentation
///    layer; `GameCore`'s `GeoAnchor.isUnderSnow` untouched): Oct–May snow/ice/
///    snowfall, Jun–Aug Nordic summer green + liquid water + rainfall, Sep Arctic
///    *ruska* ochre/russet tundra + autumn birch/berry crowns + rainfall, with
///    `Map3DSceneKey.northernSeason` rebuilding on season boundaries without
///    spurious intra-season rebuilds and leaving Taiwan/HK/Kyushu/Kansai untouched.
final class Map3DDecision2582SeasonalGroundTests: XCTestCase {
    // MARK: - Helpers

    /// Game second at noon on `(year, month, day)` (Year 1 = 2026, day 0 = Jan 1).
    private func gameSecond(year: Int = 1, month: Int, day: Int) -> Int64 {
        let monthStarts = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
        let gameDay = Int64((year - 1) * 365 + monthStarts[month - 1] + (day - 1))
        let second = gameDay * GameTime.secondsPerDay + 43_200
        let check = GameDate(day: GameDate.floorDivide(second, GameTime.secondsPerDay))
        XCTAssertEqual(check.month, month, "date helper month mismatch for Y\(year)-\(month)-\(day)")
        XCTAssertEqual(check.dayOfMonth, day, "date helper day mismatch for Y\(year)-\(month)-\(day)")
        return second
    }

    private func anchoredWorld(latitude: Double, longitude: Double, month: Int = 1, day: Int = 10, year: Int = 1) throws -> GameWorld {
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        world.clock = GameClock(now: GameTime(seconds: gameSecond(year: year, month: month, day: day)))
        return world
    }

    private func rovaniemiWorld(month: Int, day: Int, year: Int = 1) throws -> GameWorld {
        var world = GameWorld.newOverseasGame(try RovaniemiRailwaysTests.ground())
        world.clock = GameClock(now: GameTime(seconds: gameSecond(year: year, month: month, day: day)))
        return world
    }

    /// Adds an upward-facing (`ny == +1`) horizontal quad in the x-east, z-south plane.
    private func addGroundQuad(_ mesh: inout Map3DMesh, x: Float, z: Float, width: Float, depth: Float, color: UInt32) {
        mesh.addQuad(
            Map3DPoint(x, 0, z),
            Map3DPoint(x, 0, z + depth),
            Map3DPoint(x + width, 0, z + depth),
            Map3DPoint(x + width, 0, z),
            color: color
        )
    }

    private func singleFarmQuadMesh(x: Float = 16, z: Float = 16, color: UInt32 = Map3DPalette.farm) -> Map3DMesh {
        var mesh = Map3DMesh()
        addGroundQuad(&mesh, x: x, z: z, width: 20, depth: 20, color: color)
        return mesh
    }

    // MARK: - Task 1 (H3): Regional calendars & Taiwan sub-zones

    /// Taiwan's two-crop sub-zones (North, Central-South, East Rift) show June
    /// golden harvest, August water mirror, and winter fallow with ~1/4 of 64 m
    /// cells in soft `#E8E3A4` green-manure flower bloom; Lanyang single-crop
    /// plain harvests in late June–July and keeps stored winter water August–January.
    func testTaiwanSubZonesJuneGoldenAugustWaterMirrorAndWinterFlowerSea() {
        XCTAssertEqual(Map3DFieldSeason.taiwanNorthCalendar.count, 24)
        XCTAssertEqual(Map3DFieldSeason.taiwanLanyangCalendar.count, 24)
        XCTAssertEqual(Map3DFieldSeason.taiwanCentralSouthCalendar.count, 24)
        XCTAssertEqual(Map3DFieldSeason.taiwanEastRiftCalendar.count, 24)

        // Sub-zone classification
        XCTAssertEqual(Map3DFieldSeason.TaiwanSubZone.classify(latitude: 25.04, longitude: 121.52), .north)
        XCTAssertEqual(Map3DFieldSeason.TaiwanSubZone.classify(latitude: 24.75, longitude: 121.75), .lanyang)
        XCTAssertEqual(Map3DFieldSeason.TaiwanSubZone.classify(latitude: 23.48, longitude: 120.44), .centralSouth)
        XCTAssertEqual(Map3DFieldSeason.TaiwanSubZone.classify(latitude: 23.12, longitude: 121.22), .eastRift)

        // June golden harvest & August water mirror on all two-crop sub-zones
        let juneMid = Map3DFieldSeason.HalfMonth(month: 6, dayOfMonth: 15)
        let augMid = Map3DFieldSeason.HalfMonth(month: 8, dayOfMonth: 15)
        for zone in [Map3DFieldSeason.TaiwanSubZone.north, .centralSouth, .eastRift] {
            XCTAssertEqual(Map3DFieldSeason.taiwanStage(subZone: zone, halfMonth: juneMid), .goldenHarvest, "\(zone) June")
            XCTAssertEqual(Map3DFieldSeason.taiwanStage(subZone: zone, halfMonth: augMid), .floodedTransplant, "\(zone) August")
        }
        // Lanyang single-crop plain: late June golden, August–January stored water mirror
        XCTAssertEqual(Map3DFieldSeason.taiwanStage(subZone: .lanyang, halfMonth: juneMid), .goldenHarvest)
        XCTAssertEqual(Map3DFieldSeason.taiwanStage(subZone: .lanyang, halfMonth: augMid), .storedWaterFallow)
        XCTAssertEqual(Map3DFieldSeason.taiwanStage(subZone: .lanyang, halfMonth: Map3DFieldSeason.HalfMonth(month: 1, dayOfMonth: 10)), .storedWaterFallow)

        // 55:45 blend with Map3DPalette.farm (#E2EBCF) yields exact #E8E3A4 for winter flower sea
        XCTAssertEqual(Map3DFieldSeason.taiwanWinterFlowerColor, Map3DColor.rgb(0xE8E3A4))
        let jan = Map3DFieldSeason.HalfMonth(month: 1, dayOfMonth: 10)
        var flowerCells = 0
        var tilledCells = 0
        let total = 32 * 32
        for row in 0..<32 {
            for col in 0..<32 {
                let colRGB = Map3DFieldSeason.cellColor(region: .taiwan, halfMonth: jan, taiwanSubZone: .centralSouth, cellColumn: col, cellRow: row)
                if colRGB.packed == Map3DFieldSeason.taiwanWinterFlowerColor {
                    flowerCells += 1
                } else {
                    tilledCells += 1
                }
            }
        }
        XCTAssertGreaterThanOrEqual(flowerCells, 200, "Expected ~1/4 winter flower cells, got \(flowerCells)/\(total)")
        XCTAssertLessThanOrEqual(flowerCells, 312, "Expected ~1/4 winter flower cells, got \(flowerCells)/\(total)")
        XCTAssertEqual(flowerCells + tilledCells, total)

        // Explicit 55:45 soft blend formula verification across every stage
        let farm = Map3DPalette.farm
        let baseR = Int(farm & 0xFF), baseG = Int((farm >> 8) & 0xFF), baseB = Int((farm >> 16) & 0xFF)
        for stage in TaiwanFarmlandSeasonStage.allCases {
            for raw in Map3DFarmlandShadingSpec.tones(stage) {
                let mix = Map3DFieldSeason.blended(raw)
                XCTAssertEqual(mix.r, (raw.r * 55 + baseR * 45 + 50) / 100)
                XCTAssertEqual(mix.g, (raw.g * 55 + baseG * 45 + 50) / 100)
                XCTAssertEqual(mix.b, (raw.b * 55 + baseB * 45 + 50) / 100)
            }
        }
    }

    /// Kyushu & Yamaguchi and Kansai use separate realistic Japanese calendars
    /// (not a single shared Japan calendar): Kyushu transplants in mid-June and
    /// harvests in October; Kansai transplants in mid-May and harvests in September.
    func testKyushuAndKansaiHaveDistinctRealisticRiceCalendars() throws {
        XCTAssertEqual(Map3DFieldSeason.kyushuCalendar.count, 24)
        XCTAssertEqual(Map3DFieldSeason.kansaiCalendar.count, 24)

        // Anchor mapping distinguishes Kyushu/Yamaguchi from Kansai
        let fukuoka = try anchoredWorld(latitude: 33.5902, longitude: 130.4207)
        let shimonoseki = try anchoredWorld(latitude: 33.9504, longitude: 130.9220)
        let osaka = try anchoredWorld(latitude: 34.7025, longitude: 135.4959)
        let kyoto = try anchoredWorld(latitude: 34.9858, longitude: 135.7588)
        XCTAssertEqual(Map3DFieldSeason.region(of: fukuoka), .kyushu)
        XCTAssertEqual(Map3DFieldSeason.region(of: shimonoseki), .kyushu)
        XCTAssertEqual(Map3DFieldSeason.region(of: osaka), .kansai)
        XCTAssertEqual(Map3DFieldSeason.region(of: kyoto), .kansai)

        // Kyushu & Yamaguchi: mid-June water mirror, Jul–Sep growing, Oct golden, Nov–early Jun fallow
        XCTAssertEqual(Map3DFieldSeason.kyushuStage(halfMonth: .init(month: 5, dayOfMonth: 20)), .tilledFallow)
        XCTAssertEqual(Map3DFieldSeason.kyushuStage(halfMonth: .init(month: 6, dayOfMonth: 10)), .tilledFallow)
        XCTAssertEqual(Map3DFieldSeason.kyushuStage(halfMonth: .init(month: 6, dayOfMonth: 15)), .floodedTransplant)
        XCTAssertEqual(Map3DFieldSeason.kyushuStage(halfMonth: .init(month: 7, dayOfMonth: 10)), .growingGreen)
        XCTAssertEqual(Map3DFieldSeason.kyushuStage(halfMonth: .init(month: 9, dayOfMonth: 15)), .growingGreen)
        XCTAssertEqual(Map3DFieldSeason.kyushuStage(halfMonth: .init(month: 10, dayOfMonth: 15)), .goldenHarvest)
        XCTAssertEqual(Map3DFieldSeason.kyushuStage(halfMonth: .init(month: 11, dayOfMonth: 10)), .tilledFallow)

        // Kansai: mid-May water mirror, Jun–Aug growing, Sep golden, Oct–early May fallow
        XCTAssertEqual(Map3DFieldSeason.kansaiStage(halfMonth: .init(month: 5, dayOfMonth: 10)), .tilledFallow)
        XCTAssertEqual(Map3DFieldSeason.kansaiStage(halfMonth: .init(month: 5, dayOfMonth: 15)), .floodedTransplant)
        XCTAssertEqual(Map3DFieldSeason.kansaiStage(halfMonth: .init(month: 6, dayOfMonth: 15)), .growingGreen)
        XCTAssertEqual(Map3DFieldSeason.kansaiStage(halfMonth: .init(month: 8, dayOfMonth: 20)), .growingGreen)
        XCTAssertEqual(Map3DFieldSeason.kansaiStage(halfMonth: .init(month: 9, dayOfMonth: 15)), .goldenHarvest)
        XCTAssertEqual(Map3DFieldSeason.kansaiStage(halfMonth: .init(month: 10, dayOfMonth: 15)), .tilledFallow)
    }

    /// Hong Kong, Rovaniemi, and non-anchored generated maps stay completely
    /// untouched — vertex arrays and index arrays remain byte-for-byte identical.
    func testHongKongRovaniemiAndMadeUpMapsAreByteForByteUntouched() throws {
        let hongKong = try anchoredWorld(latitude: 22.3193, longitude: 114.1694, month: 6, day: 20)
        let rovaniemi = try rovaniemiWorld(month: 7, day: 15)
        let madeUp = GameWorld.newGame()

        for (label, world) in [("Hong Kong", hongKong), ("Rovaniemi", rovaniemi), ("Made-up", madeUp)] {
            XCTAssertNil(Map3DFieldSeason.region(of: world), label)
            XCTAssertNil(Map3DFieldSeason.signature(of: world), label)

            var mesh = singleFarmQuadMesh(color: Map3DPalette.farm)
            addGroundQuad(
                &mesh, x: 64, z: 0, width: 32, depth: 32,
                color: Map3DPalette.ground(mixing: [.plain, .plain, .field, .field])
            )
            let beforeVertices = mesh.vertices
            let beforeIndices = mesh.indices
            Map3DFieldSeason.restyle(&mesh, world: world)
            XCTAssertEqual(mesh.vertices, beforeVertices, "\(label) vertices must be byte-for-byte identical")
            XCTAssertEqual(mesh.indices, beforeIndices, "\(label) indices must be byte-for-byte identical")
        }
    }

    /// 64 m world-grid deterministic hash produces all 4 distinct tones across
    /// neighbouring fields, stays invariant under chunk origin shifts, smoothly
    /// recolours `Map3DPalette.groundMixes` blend corners, preserves non-farmland
    /// vertices, and adds zero triangles or vertices.
    func testGridHashGroundMixesAndZeroAddedTriangles() throws {
        let june = Map3DFieldSeason.HalfMonth(month: 6, dayOfMonth: 20)
        var mesh = Map3DMesh()
        // 8 × 8 cells of 64 m farmland quads
        for row in 0..<8 {
            for col in 0..<8 {
                let x = Float(col) * 64 + 16
                let z = Float(row) * 64 + 16
                addGroundQuad(&mesh, x: x, z: z, width: 24, depth: 24, color: Map3DPalette.farm)
            }
        }
        // Add groundMixes 1/4, 2/4, 3/4 field blend corners
        let mix1 = Map3DPalette.ground(mixing: [.plain, .plain, .plain, .field])
        let mix2 = Map3DPalette.ground(mixing: [.plain, .forest, .field, .field])
        let mix3 = Map3DPalette.ground(mixing: [.paved, .field, .field, .field])
        let mixStart = mesh.vertices.count
        for (i, mixCol) in [mix1, mix2, mix3].enumerated() {
            let x = Float(i) * 64 + 16
            addGroundQuad(&mesh, x: x, z: 600, width: 10, depth: 10, color: mixCol)
        }
        // Non-farmland vertices: pure plain ground, water, vertical building wall with farm colour
        let untouchedStart = mesh.vertices.count
        addGroundQuad(&mesh, x: 0, z: 700, width: 10, depth: 10, color: Map3DPalette.ground)
        addGroundQuad(&mesh, x: 20, z: 700, width: 10, depth: 10, color: Map3DPalette.water)
        mesh.addQuad(Map3DPoint(40, 0, 700), Map3DPoint(50, 0, 700), Map3DPoint(50, 10, 700), Map3DPoint(40, 10, 700), color: Map3DPalette.farm)

        let vertexCountBefore = mesh.vertices.count
        let indicesBefore = mesh.indices
        let untouchedBefore = Array(mesh.vertices[untouchedStart...])

        Map3DFieldSeason.restyle(&mesh, region: .taiwan, halfMonth: june, fallbackTaiwanSubZone: .centralSouth)

        // Zero added vertices or triangles
        XCTAssertEqual(mesh.vertices.count, vertexCountBefore)
        XCTAssertEqual(mesh.indices, indicesBefore)

        // All 4 blended golden tones appear across the 64-cell grid (deterministically)
        let expectedGolden = Set(Map3DFieldSeason.blendedTones(.goldenHarvest).map(\.packed))
        let actualFarmColors = Set(mesh.vertices[0..<mixStart].map(\.color))
        XCTAssertEqual(actualFarmColors, expectedGolden)

        // Blend corners recoloured away from original mix colour (and not equal to pure golden)
        for (i, original) in [mix1, mix2, mix3].enumerated() {
            let recoloured = mesh.vertices[mixStart + i * 4].color
            XCTAssertNotEqual(recoloured, original, "groundMixes corner \(i + 1)/4 field must recolour")
            XCTAssertFalse(expectedGolden.contains(recoloured), "mixed corner must remain blended with non-field neighbour")
        }

        // Untouched ground / water / vertical wall stay bit-for-bit unchanged
        XCTAssertEqual(Array(mesh.vertices[untouchedStart...]), untouchedBefore)

        // Origin independence: shifting origin by +1 cell (4096 world units) and scene x by -64 m hits the exact same cell colour
        var meshA = singleFarmQuadMesh(x: 80, z: 16)
        var meshB = singleFarmQuadMesh(x: 16, z: 16)
        Map3DFieldSeason.restyle(&meshA, region: .kyushu, halfMonth: .init(month: 10, dayOfMonth: 15), originX: 0, originY: 0)
        Map3DFieldSeason.restyle(&meshB, region: .kyushu, halfMonth: .init(month: 10, dayOfMonth: 15), originX: Double(Land.cellLength), originY: 0)
        XCTAssertEqual(meshA.vertices.map(\.color), meshB.vertices.map(\.color))
    }

    // MARK: - Task 2 (H2 + H10): Rovaniemi four-season ground & non-snow rainfall fix

    /// Pure presentation-layer seasonal switch for Rovaniemi:
    /// - `GameCore`'s `GeoAnchor.isUnderSnow` stays `true` year-round (untouched).
    /// - Oct–May: `.snow` (snow ground, matte ice, frosted trees, snowfall).
    /// - Jun–Aug: `.summer` (Nordic summer tundra/forest greens, liquid water, rainfall).
    /// - Sep: `.ruska` (Arctic autumn gold-ochre/russet tundra, golden birches & russet shrubs, liquid water, rainfall).
    /// - Taiwan, Hong Kong, Kyushu, Kansai: `season(of:) == nil` year-round.
    func testRovaniemiSeasonScheduleAndPrecipitationVisualFix() throws {
        let rovaniemiAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.5, longitudeDegrees: 25.73))
        XCTAssertTrue(rovaniemiAnchor.isUnderSnow, "GameCore GeoAnchor.isUnderSnow must remain untouched")

        // Month-by-month Rovaniemi season schedule
        for month in 1...12 {
            let world = try rovaniemiWorld(month: month, day: 15)
            let expected: Map3DSnowGround.Season = switch month {
            case 6...8: .summer
            case 9: .ruska
            default: .snow
            }
            XCTAssertEqual(Map3DSnowGround.season(of: world), expected, "month \(month)")
            XCTAssertEqual(Map3DSnowGround.covers(world), expected == .snow, "covers month \(month)")
            XCTAssertEqual(Map3DSnowGround.hasSnow(region: .finland, gameSecond: world.clock.now.seconds), expected == .snow, "hasSnow month \(month)")
        }

        // Four non-northern regions stay untouched year-round
        let otherRegions: [(String, Double, Double, Map3DStreetRegion)] = [
            ("Taiwan", 25.04, 121.52, .taiwan),
            ("Hong Kong", 22.31, 114.17, .hongKong),
            ("Kyushu", 33.59, 130.42, .japan),
            ("Kansai", 34.70, 135.50, .japan),
        ]
        for (name, lat, lon, streetRegion) in otherRegions {
            for month in [1, 7, 9] {
                let world = try anchoredWorld(latitude: lat, longitude: lon, month: month, day: 15)
                XCTAssertNil(Map3DSnowGround.season(of: world), "\(name) month \(month)")
                XCTAssertFalse(Map3DSnowGround.covers(world), "\(name) month \(month)")
                XCTAssertFalse(Map3DSnowGround.hasSnow(region: streetRegion, gameSecond: world.clock.now.seconds), "\(name) month \(month)")
            }
        }

        // Find real rainy/stormy days in Rovaniemi across Jan, Jul, Sep and verify rain vs snow rendering
        func findWetDay(month: Int, wanted: Set<WorldSky>) throws -> GameWorld {
            for year in 1...4 {
                for day in 1...28 {
                    let candidate = try rovaniemiWorld(month: month, day: day, year: year)
                    if wanted.contains(candidate.skyToday) { return candidate }
                }
            }
            XCTFail("No wet day found in Rovaniemi for month \(month) matching \(wanted)")
            return try rovaniemiWorld(month: month, day: 15)
        }

        let janWet = try findWetDay(month: 1, wanted: [.rain, .thunderstorm, .typhoon])
        XCTAssertTrue(Map3DRain(world: janWet).snow, "Rovaniemi January precipitation must draw snowflakes")
        XCTAssertEqual(Map3DWeather(world: janWet), .snow)

        let julWet = try findWetDay(month: 7, wanted: [.rain, .thunderstorm])
        let julRain = Map3DRain(world: julWet)
        XCTAssertFalse(julRain.snow, "Rovaniemi July midnight-sun rain must draw rain droplets, not snow")
        XCTAssertGreaterThan(julRain.streakCount(.full), 0)
        XCTAssertEqual(Map3DWeather(world: julWet), .rain)

        let julStorm = try findWetDay(month: 7, wanted: [.thunderstorm])
        let julStormRain = Map3DRain(world: julStorm)
        XCTAssertFalse(julStormRain.snow, "Rovaniemi July thunderstorm must draw rain, not snow")
        XCTAssertTrue(julStormRain.flashes, "Rovaniemi July thunderstorm must flash lightning")

        let sepWet = try findWetDay(month: 9, wanted: [.rain, .thunderstorm])
        let sepRain = Map3DRain(world: sepWet)
        XCTAssertFalse(sepRain.snow, "Rovaniemi September ruska precipitation must draw rain droplets")
        XCTAssertGreaterThan(sepRain.streakCount(.full), 0)
        XCTAssertEqual(Map3DWeather(world: sepWet), .rain)
    }

    /// Ground meshes and tree instances respond distinctly across `.snow`,
    /// `.summer`, and `.ruska`, with zero added vertices or triangles.
    func testRovaniemiMeshAndTreesAcrossSnowSummerAndRuska() throws {
        func sampleMesh() -> (mesh: Map3DMesh, waterStart: Int) {
            var mesh = Map3DMesh()
            addGroundQuad(&mesh, x: 0, z: 0, width: 10, depth: 10, color: Map3DPalette.ground)
            addGroundQuad(&mesh, x: 10, z: 0, width: 10, depth: 10, color: Map3DPalette.farm)
            addGroundQuad(&mesh, x: 20, z: 0, width: 10, depth: 10, color: Map3DPalette.cover(.wood))
            addGroundQuad(&mesh, x: 30, z: 0, width: 10, depth: 10, color: Map3DPalette.embankment)
            let waterStart = mesh.vertices.count
            addGroundQuad(&mesh, x: 40, z: 0, width: 10, depth: 10, color: Map3DPalette.water)
            mesh.makeWater(from: waterStart)
            return (mesh, waterStart)
        }

        var (snowMesh, waterStart) = sampleMesh()
        var (summerMesh, _) = sampleMesh()
        var (ruskaMesh, _) = sampleMesh()
        let vertexCount = snowMesh.vertices.count
        let indexCount = snowMesh.indices.count

        Map3DSnowGround.cover(&snowMesh, season: .snow)
        Map3DSnowGround.cover(&summerMesh, season: .summer)
        Map3DSnowGround.cover(&ruskaMesh, season: .ruska)

        for mesh in [snowMesh, summerMesh, ruskaMesh] {
            XCTAssertEqual(mesh.vertices.count, vertexCount)
            XCTAssertEqual(mesh.indices.count, indexCount)
        }

        // Winter snow: white field, snow wood, frozen ice water
        XCTAssertEqual(snowMesh.vertices[4].color, Map3DSnowGround.field)
        XCTAssertEqual(snowMesh.vertices[8].color, Map3DSnowGround.wood)
        XCTAssertEqual(snowMesh.vertices[waterStart].layer, Map3DVertex.ice)
        XCTAssertEqual(snowMesh.vertices[waterStart].color, Map3DSnowGround.ice)

        // Summer: Nordic tundra/conifer greens, liquid water (not frozen)
        XCTAssertEqual(summerMesh.vertices[0].color, Map3DPalette.nordicSummerGround)
        XCTAssertEqual(summerMesh.vertices[4].color, Map3DPalette.nordicSummerGrass)
        XCTAssertEqual(summerMesh.vertices[8].color, Map3DPalette.nordicSummerWood)
        XCTAssertEqual(summerMesh.vertices[waterStart].layer, Map3DVertex.water)
        XCTAssertEqual(summerMesh.vertices[waterStart].color, Map3DPalette.water)

        // September ruska: warm ochre/russet tundra & embankment, liquid water
        XCTAssertEqual(ruskaMesh.vertices[0].color, Map3DPalette.nordicRuskaGround)
        XCTAssertEqual(ruskaMesh.vertices[4].color, Map3DPalette.nordicRuskaGrass)
        XCTAssertEqual(ruskaMesh.vertices[8].color, Map3DPalette.nordicRuskaWood)
        XCTAssertEqual(ruskaMesh.vertices[12].color, Map3DPalette.nordicRuskaEmbankment)
        XCTAssertEqual(ruskaMesh.vertices[waterStart].layer, Map3DVertex.water)
        XCTAssertEqual(ruskaMesh.vertices[waterStart].color, Map3DPalette.water)

        // Trees across seasons
        let catalog = Map3DModelCatalog.standard
        let birch = try XCTUnwrap(catalog.index(of: Map3DProp.tree.modelName))
        let pine = try XCTUnwrap(catalog.index(of: Map3DSceneryProp.pine.modelName))
        let bush = try XCTUnwrap(catalog.index(of: Map3DSceneryProp.bushes.modelName))
        let green = Map3DProp.greens[1]
        let rawProps = [
            Map3DInstance.prop(birch, at: .init(1, 0, 1), forward: .init(1, 0, 0), scale: 1, tint: green),
            Map3DInstance.prop(pine, at: .init(2, 0, 1), forward: .init(1, 0, 0), scale: 1, tint: green),
            Map3DInstance.prop(bush, at: .init(3, 0, 1), forward: .init(1, 0, 0), scale: 1, tint: green),
        ]
        let summerProps = Map3DSnowTrees.cover(rawProps, season: .summer)
        XCTAssertEqual(summerProps.map(\.floats), rawProps.map(\.floats), "Summer keeps lush green trees")

        let ruskaProps = Map3DSnowTrees.cover(rawProps, season: .ruska)
        XCTAssertGreaterThan(ruskaProps[0].stripe.0, rawProps[0].stripe.0, "Ruska warms broadleaf birch toward gold")
        XCTAssertEqual(ruskaProps[1].floats, rawProps[1].floats, "Ruska keeps spruce/pine conifers evergreen")
        XCTAssertGreaterThan(ruskaProps[2].stripe.0, rawProps[2].stripe.0, "Ruska turns low shrubs toward bilberry russet")
    }

    /// Real `Map3DScene` integration test around Rovaniemi Station across
    /// January (snow + ice), July (summer green + liquid river), and September
    /// (Arctic ruska ochre + liquid river).
    func testRovaniemiRealSceneShiftsFromWinterIceToSummerGreenAndRuska() throws {
        let ground = try RovaniemiRailwaysTests.ground()
        let baseMap = try BaseMapTiles(
            data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped),
            cities: [XCTUnwrap(ground.baseMap)]
        )
        let janWorld = try rovaniemiWorld(month: 1, day: 15)
        let julWorld = try rovaniemiWorld(month: 7, day: 15)
        let sepWorld = try rovaniemiWorld(month: 9, day: 15)
        let frame = try XCTUnwrap(RealWorldFrame(world: janWorld))
        let focus = frame.worldPosition(latitude: 66.4977, longitude: 25.7143)

        let janScene = Map3DScene(world: janWorld, focus: focus, baseMap: baseMap)
        let julScene = Map3DScene(world: julWorld, focus: focus, baseMap: baseMap)
        let sepScene = Map3DScene(world: sepWorld, focus: focus, baseMap: baseMap)

        func layersAndColors(of scene: Map3DScene) -> (layers: Set<Float>, colors: Set<UInt32>) {
            var layers = Set<Float>(), colors = Set<UInt32>()
            for chunk in scene.chunks {
                for v in chunk.mesh.vertices { layers.insert(v.layer); colors.insert(v.color | 0xFF00_0000) }
                for v in chunk.farGround.vertices { layers.insert(v.layer); colors.insert(v.color | 0xFF00_0000) }
            }
            return (layers, colors)
        }

        let jan = layersAndColors(of: janScene)
        let jul = layersAndColors(of: julScene)
        let sep = layersAndColors(of: sepScene)

        // January: frozen ice, no liquid water
        XCTAssertTrue(jan.layers.contains(Map3DVertex.ice))
        XCTAssertFalse(jan.layers.contains(Map3DVertex.water))

        // July: liquid water, no ice, Nordic summer ground present
        XCTAssertTrue(jul.layers.contains(Map3DVertex.water))
        XCTAssertFalse(jul.layers.contains(Map3DVertex.ice))
        XCTAssertTrue(jul.colors.contains(Map3DPalette.nordicSummerGround) || jul.colors.contains(Map3DPalette.nordicSummerGrass))

        // September: liquid water, no ice, Arctic ruska ground present
        XCTAssertTrue(sep.layers.contains(Map3DVertex.water))
        XCTAssertFalse(sep.layers.contains(Map3DVertex.ice))
        XCTAssertTrue(sep.colors.contains(Map3DPalette.nordicRuskaGround) || sep.colors.contains(Map3DPalette.nordicRuskaGrass))
    }

    // MARK: - Map3DSceneKey & Map3DWeeklyRebuild (`keepsFields` & `northernSeason`)

    /// `Map3DSceneKey` and `Map3DWeeklyRebuild.keepsFields` avoid unnecessary
    /// scene rebuilds when farmland colours stay the same, and trigger rebuilds
    /// cleanly on half-month crop transitions and Rovaniemi season boundaries.
    func testSceneKeyKeepsFieldsAndNorthernSeasonTransitions() throws {
        func key(_ world: GameWorld) -> Map3DSceneKey {
            Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        }

        // 1. Kyushu: Jul 1 -> Aug 20 (same growingGreen stage) keeps fields; Sep 25 -> Oct 5 (growing -> golden) rebuilds
        let kyushuJul = try anchoredWorld(latitude: 33.59, longitude: 130.42, month: 7, day: 1)
        let kyushuAug = try anchoredWorld(latitude: 33.59, longitude: 130.42, month: 8, day: 20)
        let kyushuSep = try anchoredWorld(latitude: 33.59, longitude: 130.42, month: 9, day: 25)
        let kyushuOct = try anchoredWorld(latitude: 33.59, longitude: 130.42, month: 10, day: 5)
        XCTAssertTrue(key(kyushuJul).keepsFields(comparedTo: key(kyushuAug)))
        XCTAssertTrue(Map3DWeeklyRebuild.keepsFields(from: kyushuJul, to: kyushuAug))
        XCTAssertTrue(key(kyushuJul).differsOnlyInWeek(from: key(kyushuAug)))

        XCTAssertFalse(key(kyushuSep).keepsFields(comparedTo: key(kyushuOct)))
        XCTAssertFalse(Map3DWeeklyRebuild.keepsFields(from: kyushuSep, to: kyushuOct))
        XCTAssertFalse(key(kyushuSep).differsOnlyInWeek(from: key(kyushuOct)))

        // 2. Kansai: mid-May transition on May 14 -> May 15 immediately changes key even within the same game week
        let kansaiMay14 = try anchoredWorld(latitude: 34.70, longitude: 135.50, month: 5, day: 14)
        let kansaiMay15 = try anchoredWorld(latitude: 34.70, longitude: 135.50, month: 5, day: 15)
        XCTAssertNotEqual(key(kansaiMay14), key(kansaiMay15))
        XCTAssertFalse(key(kansaiMay14).keepsFields(comparedTo: key(kansaiMay15)))

        // 3. Taiwan: Jan 1 -> Jan 8 (same winter stage) keeps fields; May 28 -> Jun 5 (growing -> golden) changes fields
        let twJan1 = try anchoredWorld(latitude: 24.14, longitude: 120.69, month: 1, day: 1)
        let twJan8 = try anchoredWorld(latitude: 24.14, longitude: 120.69, month: 1, day: 8)
        let twMay28 = try anchoredWorld(latitude: 24.14, longitude: 120.69, month: 5, day: 28)
        let twJun5 = try anchoredWorld(latitude: 24.14, longitude: 120.69, month: 6, day: 5)
        XCTAssertTrue(key(twJan1).keepsFields(comparedTo: key(twJan8)))
        XCTAssertTrue(key(twJan1).differsOnlyInWeek(from: key(twJan8)))
        XCTAssertFalse(key(twMay28).keepsFields(comparedTo: key(twJun5)))

        // 4. Hong Kong: fieldSeason is nil, keepsFields is always true
        let hkJan = try anchoredWorld(latitude: 22.31, longitude: 114.17, month: 1, day: 10)
        let hkJun = try anchoredWorld(latitude: 22.31, longitude: 114.17, month: 6, day: 20)
        XCTAssertNil(key(hkJan).fieldSeason)
        XCTAssertNil(key(hkJun).fieldSeason)
        XCTAssertTrue(key(hkJan).keepsFields(comparedTo: key(hkJun)))

        // 5. Rovaniemi: northernSeason rebuilds on May->Jun, Aug->Sep, Sep->Oct; no spurious intra-season rebuild
        let rovMay31 = try rovaniemiWorld(month: 5, day: 31)
        let rovJun1 = try rovaniemiWorld(month: 6, day: 1)
        let rovJul15 = try rovaniemiWorld(month: 7, day: 15)
        let rovSep1 = try rovaniemiWorld(month: 9, day: 1)
        let rovOct1 = try rovaniemiWorld(month: 10, day: 1)

        XCTAssertNil(key(rovJul15).fieldSeason)
        XCTAssertFalse(key(rovMay31).keepsNorthernSeason(comparedTo: key(rovJun1)))
        XCTAssertFalse(Map3DWeeklyRebuild.keepsCanopy(from: rovMay31, to: rovJun1))
        XCTAssertNotEqual(key(rovMay31), key(rovJun1))

        XCTAssertTrue(key(rovJun1).keepsNorthernSeason(comparedTo: key(rovJul15)))
        XCTAssertTrue(key(rovJun1).differsOnlyInWeek(from: key(rovJul15)))

        XCTAssertFalse(key(rovJul15).keepsNorthernSeason(comparedTo: key(rovSep1)))
        XCTAssertFalse(key(rovSep1).keepsNorthernSeason(comparedTo: key(rovOct1)))

        // Quick-building pinningWeek(to:) keeps week/fieldSeason/northernSeason stable across rollovers
        XCTAssertEqual(key(rovJun1).pinningWeek(to: key(rovMay31)), key(rovMay31))
        XCTAssertEqual(key(kyushuOct).pinningWeek(to: key(kyushuSep)), key(kyushuSep))
    }
}
