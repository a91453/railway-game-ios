import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1498 (TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC): FTW farmland
/// parcels shaded by region and month, their water's shine, bunds,
/// blending and night light, and where they give way to the railway,
/// buildings, landmarks and the chunk's budget.
final class Map3DFarmlandShadingTests: XCTestCase {
    typealias Spec = Map3DFarmlandShadingSpec
    typealias Engine = Map3DFarmlandShadingEngine
    typealias Rules = FarmlandExclusionRules

    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func parcel(seed: Int = 1, band: Int = 3, crop: Int = 0, month: Int, area: Int = 3_000) -> FTWFieldParcel {
        FTWFieldParcel(colorSeed: seed, confidenceBand: band, cropHint: crop, month: month, areaSquareMetres: area)!
    }

    /// Every combination of region, seed, band, crop hint and month.
    private func everyAppearance() -> [FarmlandMaterialAppearance] {
        var all: [FarmlandMaterialAppearance] = []
        for zone in TaiwanFarmlandZone.allCases {
            for seed in Spec.colorSeedRange {
                for band in Spec.confidenceBandRange {
                    for crop in 0...4 {
                        for month in Spec.monthRange {
                            all.append(Engine.appearance(zone: zone, parcel: parcel(seed: seed, band: band, crop: crop, month: month)))
                        }
                    }
                }
            }
        }
        return all
    }

    // MARK: The record

    func testFieldsRecordRangesAreChecked() {
        XCTAssertNotNil(FTWFieldParcel(colorSeed: 15, confidenceBand: 3, cropHint: 15, month: 12, areaSquareMetres: 1))
        XCTAssertNotNil(FTWFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, month: 1, areaSquareMetres: 1))
        XCTAssertNil(FTWFieldParcel(colorSeed: 16, confidenceBand: 0, cropHint: 0, month: 1, areaSquareMetres: 1))
        XCTAssertNil(FTWFieldParcel(colorSeed: -1, confidenceBand: 0, cropHint: 0, month: 1, areaSquareMetres: 1))
        XCTAssertNil(FTWFieldParcel(colorSeed: 0, confidenceBand: 4, cropHint: 0, month: 1, areaSquareMetres: 1))
        XCTAssertNil(FTWFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 16, month: 1, areaSquareMetres: 1))
        XCTAssertNil(FTWFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, month: 0, areaSquareMetres: 1))
        XCTAssertNil(FTWFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, month: 13, areaSquareMetres: 1))
        XCTAssertNil(FTWFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, month: 1, areaSquareMetres: 0))
    }

    func testCropHints() {
        XCTAssertEqual(TaiwanFarmlandCrop(cropHint: 0), .paddy)
        XCTAssertEqual(TaiwanFarmlandCrop(cropHint: 1), .tea)
        XCTAssertEqual(TaiwanFarmlandCrop(cropHint: 2), .orchard)
        XCTAssertEqual(TaiwanFarmlandCrop(cropHint: 3), .terrace)
        for hint in 4...15 { XCTAssertEqual(TaiwanFarmlandCrop(cropHint: hint), .paddy, "\(hint)") }
    }

    func testZonesByPlace() {
        // Yilan city, on the Lanyang plain.
        XCTAssertEqual(TaiwanFarmlandZone.classify(latitude: 24.75, longitude: 121.75, elevationMetres: 8), .lanyangSingleCropPlain)
        // Chishang, in the Huatung valley.
        XCTAssertEqual(TaiwanFarmlandZone.classify(latitude: 23.10, longitude: 121.22, elevationMetres: 270), .eastRiftAndFoothillTerrace)
        // Changhua's plain and Chiayi's.
        XCTAssertEqual(TaiwanFarmlandZone.classify(latitude: 24.00, longitude: 120.50, elevationMetres: 20), .westernDoubleCropPlain)
        XCTAssertEqual(TaiwanFarmlandZone.classify(latitude: 23.45, longitude: 120.30, elevationMetres: 15), .westernDoubleCropPlain)
        // Lugu's tea hills.
        XCTAssertEqual(TaiwanFarmlandZone.classify(latitude: 23.75, longitude: 120.75, elevationMetres: 700), .eastRiftAndFoothillTerrace)
    }

    // MARK: Seasons

    func testWesternPlainTwoCrops() {
        // A seed that is not a flower field.
        let table = Engine.seasonTable(zone: .westernDoubleCropPlain, crop: .paddy, colorSeed: 1)
        XCTAssertEqual(table, [
            .tilledFallow, .floodedTransplant, .floodedTransplant, .growingGreen,
            .growingGreen, .goldenHarvest, .floodedTransplant, .floodedTransplant,
            .growingGreen, .growingGreen, .goldenHarvest, .tilledFallow,
        ])
        XCTAssertEqual(table.filter { $0 == .goldenHarvest }.count, 2, "two harvests, June and November")
    }

    func testWesternWinterFlowersAreLocal() {
        for month in [12, 1] {
            let flowers = Spec.colorSeedRange.filter {
                Engine.stage(zone: .westernDoubleCropPlain, crop: .paddy, month: month, colorSeed: $0) == .flowerBloom
            }
            XCTAssertEqual(flowers, [0, 4, 8, 12], "one ploughed field in four in flower in month \(month)")
        }
        for month in 2...11 {
            XCTAssertNotEqual(Engine.stage(zone: .westernDoubleCropPlain, crop: .paddy, month: month, colorSeed: 0), .flowerBloom)
        }
    }

    func testLanyangOneCropThenStoredWater() {
        for seed in Spec.colorSeedRange {
            XCTAssertEqual(Engine.seasonTable(zone: .lanyangSingleCropPlain, crop: .paddy, colorSeed: seed), [
                .storedWaterFallow, .floodedTransplant, .floodedTransplant, .growingGreen,
                .growingGreen, .growingGreen, .goldenHarvest, .storedWaterFallow,
                .storedWaterFallow, .storedWaterFallow, .storedWaterFallow, .storedWaterFallow,
            ])
        }
    }

    func testEastTerracesFlowerInJanuary() {
        for crop in [TaiwanFarmlandCrop.paddy, .terrace] {
            let table = Engine.seasonTable(zone: .eastRiftAndFoothillTerrace, crop: crop, colorSeed: 5)
            XCTAssertEqual(table, Spec.eastTerraceCalendar)
            XCTAssertEqual(table[0], .flowerBloom)
            XCTAssertEqual(table.filter { $0 == .goldenHarvest }.count, 2)
        }
    }

    func testTeaAndOrchardsStayEvergreenEverywhere() {
        for zone in TaiwanFarmlandZone.allCases {
            for seed in Spec.colorSeedRange {
                XCTAssertEqual(Set(Engine.seasonTable(zone: zone, crop: .tea, colorSeed: seed)), [.evergreenTea])
                XCTAssertEqual(Set(Engine.seasonTable(zone: zone, crop: .orchard, colorSeed: seed)), [.orchardCanopy])
            }
        }
        // The spring flush is a step brighter than the winter.
        let spring = Engine.fill(.evergreenTea, colorSeed: 6, month: 4)
        let winter = Engine.fill(.evergreenTea, colorSeed: 6, month: 1)
        XCTAssertGreaterThan(spring.lumaPermille, winter.lumaPermille)
    }

    func testEveryMonthHasAStage() {
        for zone in TaiwanFarmlandZone.allCases {
            for crop in TaiwanFarmlandCrop.allCases {
                XCTAssertEqual(Engine.calendar(zone: zone, crop: crop).count, 12)
            }
        }
    }

    // MARK: Colours

    func testSixteenSeedsDifferAndNeighboursNeverShareATone() {
        for stage in TaiwanFarmlandSeasonStage.allCases {
            XCTAssertEqual(Spec.tones(stage).count, 4, stage.rawValue)
            XCTAssertEqual(Set(Spec.tones(stage)).count, 4, stage.rawValue)
            for month in Spec.monthRange {
                let fills = Spec.colorSeedRange.map { Engine.fill(stage, colorSeed: $0, month: month) }
                XCTAssertEqual(Set(fills).count, 16, "\(stage.rawValue) month \(month)")
                for seed in 0..<15 {
                    XCTAssertNotEqual(fills[seed], fills[seed + 1], "\(stage.rawValue) seeds \(seed), \(seed + 1)")
                }
            }
        }
    }

    func testFourSeasonsByFourTonesAndCropSlots() {
        let main = [Spec.floodedTones, Spec.growingTones, Spec.goldenTones, Spec.tilledTones]
        XCTAssertEqual(main.flatMap { $0 }.count, 16)
        XCTAssertEqual(Set(main.flatMap { $0 }).count, 16)
        let slots = Spec.teaTones + Spec.orchardTones + Spec.flowerTones
        XCTAssertEqual(Set(slots).count, 12)
        XCTAssertTrue(Set(slots).isDisjoint(with: Set(main.flatMap { $0 })))
    }

    func testColoursAreSoftAndWarm() {
        let all = Spec.floodedTones + Spec.growingTones + Spec.goldenTones + Spec.tilledTones
            + Spec.teaTones + Spec.orchardTones + Spec.flowerTones
        for colour in all {
            XCTAssertLessThanOrEqual(colour.channelSpread, 112, "\(colour)")
            XCTAssertTrue((550...920).contains(colour.lumaPermille), "\(colour) luma \(colour.lumaPermille)")
        }
    }

    func testBundsStandOffTheirFields() {
        for appearance in everyAppearance() {
            XCTAssertGreaterThanOrEqual(appearance.fill.lumaPermille - appearance.bund.lumaPermille, 60, "\(appearance.stage)")
        }
    }

    func testPackedColourIsTheMapsLayout() {
        let colour = FarmlandSRGB(1, 2, 3)
        XCTAssertEqual(colour.packed, Map3DColor.rgb(PopTravel.RGB(red: 1, green: 2, blue: 3)))
        XCTAssertEqual(Engine.groundTintFallback, Map3DPalette.farm)
    }

    // MARK: Water

    func testWaterShinesWhenFloodedAndNotWhenRipeOrPloughed() {
        for appearance in everyAppearance() {
            switch appearance.stage {
            case .floodedTransplant, .storedWaterFallow:
                XCTAssertTrue(Spec.waterMirrorSpecular.contains(appearance.waterSpecularPermille), "\(appearance)")
            case .goldenHarvest, .tilledFallow:
                XCTAssertTrue(Spec.drySpecular.contains(appearance.waterSpecularPermille), "\(appearance)")
            default:
                XCTAssertTrue((0...1000).contains(appearance.waterSpecularPermille))
            }
        }
        for zone in TaiwanFarmlandZone.allCases {
            let months = (1...12).map { Engine.appearance(zone: zone, parcel: parcel(seed: 3, month: $0)) }
            let wet = months.filter { $0.stage.isWaterMirror }.map(\.waterSpecularPermille)
            let dry = months.filter { $0.stage == .goldenHarvest }.map(\.waterSpecularPermille)
            XCTAssertFalse(wet.isEmpty, "\(zone)")
            XCTAssertFalse(dry.isEmpty, "\(zone)")
            XCTAssertGreaterThan(wet.min()!, dry.max()!, "\(zone)")
        }
    }

    // MARK: Bunds and blending

    func testBundWidths() {
        for appearance in everyAppearance() {
            XCTAssertTrue(Spec.bundWidthRange.contains(appearance.bundWidthCentimetres))
        }
        for zone in TaiwanFarmlandZone.allCases {
            for area in [400, 3_000, 8_000, 50_000] {
                let width = Engine.bundWidthCentimetres(zone: zone, crop: .paddy, areaSquareMetres: area)
                XCTAssertTrue(Spec.bundWidthRange.contains(width))
                XCTAssertGreaterThanOrEqual(Engine.bundWidthCentimetres(zone: zone, crop: .terrace, areaSquareMetres: area), width)
            }
            XCTAssertLessThan(
                Engine.bundWidthCentimetres(zone: zone, crop: .paddy, areaSquareMetres: 500),
                Engine.bundWidthCentimetres(zone: zone, crop: .paddy, areaSquareMetres: 30_000))
        }
        XCTAssertEqual(Engine.bundWidthCentimetres(zone: .lanyangSingleCropPlain, crop: .paddy, areaSquareMetres: 100), 120)
        XCTAssertEqual(Engine.bundWidthCentimetres(zone: .eastRiftAndFoothillTerrace, crop: .terrace, areaSquareMetres: 90_000), 180)
    }

    func testAlphaRisesWithConfidence() {
        let alphas = Spec.confidenceBandRange.map { Engine.alphaPermille(confidenceBand: $0) }
        XCTAssertEqual(alphas, [550, 700, 850, 1000])
        XCTAssertEqual(alphas, alphas.sorted())
        XCTAssertEqual(Set(alphas).count, 4)
    }

    // MARK: Light

    func testNightIsQuiet() {
        XCTAssertLessThanOrEqual(FarmlandLighting.night.luminancePermille, Spec.nightLuminanceCeilingPermille)
        let order = [FarmlandLighting.day, .overcastRain, .dusk, .night].map(\.luminancePermille)
        XCTAssertEqual(order, order.sorted(by: >))
        for appearance in everyAppearance() {
            let night = appearance.lit(.night)
            XCTAssertLessThanOrEqual(night.fill.lumaPermille, Spec.nightLuminanceCeilingPermille, "\(appearance)")
            XCTAssertLessThanOrEqual(night.bund.lumaPermille, Spec.nightLuminanceCeilingPermille)
            XCTAssertLessThan(night.waterSpecularPermille, appearance.waterSpecularPermille + 1)
            for lighting in FarmlandLighting.allCases {
                let lit = appearance.lit(lighting)
                XCTAssertLessThanOrEqual(lit.fill.lumaPermille, appearance.fill.lumaPermille)
                XCTAssertTrue((0...1000).contains(lit.waterSpecularPermille))
                XCTAssertEqual(lit.alphaPermille, appearance.alphaPermille)
            }
        }
    }

    // MARK: Giving way

    func testRailwayClearances() {
        XCTAssertGreaterThanOrEqual(Rules.RightOfWay.elevatedViaduct.clearanceMetres, 6.0)
        XCTAssertGreaterThanOrEqual(Rules.RightOfWay.groundLine.clearanceMetres, 8.0)
        XCTAssertGreaterThanOrEqual(Rules.RightOfWay.embankment.clearanceMetres, 8.0)
        XCTAssertEqual(Engine.rightOfWayInsetMetres(.elevatedViaduct, edgeFromCentrelineMetres: 2.5), 3.5)
        XCTAssertEqual(Engine.rightOfWayInsetMetres(.groundLine, edgeFromCentrelineMetres: 3.0), 5.0)
        XCTAssertEqual(Engine.rightOfWayInsetMetres(.embankment, edgeFromCentrelineMetres: 12.0), 0)
        XCTAssertEqual(Engine.rightOfWayInsetMetres(nil, edgeFromCentrelineMetres: 0), 0)
        // Every edge, once pulled back, clears its line.
        for kind in Rules.RightOfWay.allCases {
            for edge in stride(from: 0.0, through: 12.0, by: 0.5) {
                let inset = Engine.rightOfWayInsetMetres(kind, edgeFromCentrelineMetres: edge)
                XCTAssertGreaterThanOrEqual(edge + inset, kind.clearanceMetres)
            }
        }
        let placed = Engine.planChunk([
            FarmlandChunkParcel(id: 1, confidenceBand: 3, vertexCount: 8, rightOfWay: .elevatedViaduct, edgeFromCentrelineMetres: 4.0),
            FarmlandChunkParcel(id: 2, confidenceBand: 3, vertexCount: 8, rightOfWay: .groundLine, edgeFromCentrelineMetres: 10.0),
        ])
        XCTAssertEqual(placed.map(\.rightOfWayInsetMetres), [2.0, 0])
    }

    func testBuildingsAndLandmarksHideTheirFields() {
        XCTAssertTrue(Rules.Footprint.open.drawsParcel)
        XCTAssertFalse(Rules.Footprint.replacedPlot.drawsParcel)
        XCTAssertFalse(Rules.Footprint.underLandmark.drawsParcel)
        let placed = Engine.planChunk([
            FarmlandChunkParcel(id: 1, confidenceBand: 3, vertexCount: 8, footprint: .replacedPlot),
            FarmlandChunkParcel(id: 2, confidenceBand: 3, vertexCount: 8, footprint: .underLandmark),
            FarmlandChunkParcel(id: 3, confidenceBand: 0, vertexCount: 8),
        ])
        XCTAssertEqual(placed.map(\.outcome), [.hidden, .hidden, .shaded])
        XCTAssertEqual(placed.map(\.reason), [.underFootprint, .underFootprint, nil])
        XCTAssertEqual(placed.map(\.triangles), [0, 0, Rules.triangles(vertexCount: 8)])
    }

    func testDrawOrderPutsFieldsUnderTheRailwayAndBuildings() {
        let layers = Rules.Layer.allCases
        XCTAssertEqual(layers, layers.sorted())
        XCTAssertLessThan(Rules.Layer.landCoverGround, .farmlandFill)
        XCTAssertLessThan(Rules.Layer.farmlandFill, .farmlandBund)
        XCTAssertLessThan(Rules.Layer.farmlandBund, .railwayRightOfWay)
        XCTAssertLessThan(Rules.Layer.railwayRightOfWay, .buildingFootprint)
        XCTAssertLessThan(Rules.Layer.buildingFootprint, .landmark)
        let lifts = layers.map(\.liftCentimetres)
        XCTAssertEqual(Set(lifts).count, lifts.count)
        XCTAssertEqual(lifts, lifts.sorted())
    }

    func testFieldsGiveWayToForestCityAndWater() {
        XCTAssertFalse(Rules.drawsOver(.forest))
        XCTAssertFalse(Rules.drawsOver(.builtUp))
        XCTAssertFalse(Rules.drawsOver(.water))
        for cover in [LandCoverGrid.Cover.cropland, .grassland, .shrubland, .bare, .wetland, .unknown] {
            XCTAssertTrue(Rules.drawsOver(cover), "\(cover)")
        }
    }

    func testVertexCapLeavesALargeOutlineToTheGround() {
        XCTAssertEqual(Rules.maxVerticesPerParcel, 64)
        XCTAssertEqual(Rules.chunkSideMetres, 512)
        XCTAssertEqual(Rules.triangles(vertexCount: 4), 2 + 8)
        XCTAssertEqual(Rules.triangles(vertexCount: 2), 0)
        let placed = Engine.planChunk([
            FarmlandChunkParcel(id: 1, confidenceBand: 3, vertexCount: 64),
            FarmlandChunkParcel(id: 2, confidenceBand: 3, vertexCount: 65),
            FarmlandChunkParcel(id: 3, confidenceBand: 3, vertexCount: 2),
        ])
        XCTAssertEqual(placed.map(\.outcome), [.shaded, .groundTint, .groundTint])
        XCTAssertEqual(placed[1].reason, .overVertexCap)
    }

    func testChunkBudgetLeavesTheLeastSureToTheGroundFirst() {
        // 64 points cost 190 triangles; 50 of them pass the budget.
        let cost = Rules.triangles(vertexCount: 64)
        XCTAssertEqual(cost, 190)
        var parcels: [FarmlandChunkParcel] = []
        for id in 0..<50 { parcels.append(FarmlandChunkParcel(id: id, confidenceBand: id % 4, vertexCount: 64)) }
        let placed = Engine.planChunk(parcels)
        let shaded = placed.filter { $0.outcome == .shaded }
        XCTAssertLessThanOrEqual(shaded.map(\.triangles).reduce(0, +), Rules.maxTrianglesPerChunk)
        let dropped = placed.filter { $0.reason == .overChunkBudget }
        let overflow = 50 * cost - Rules.maxTrianglesPerChunk
        XCTAssertEqual(dropped.count, (overflow + cost - 1) / cost)
        // Band 0 goes first, lowest id first.
        XCTAssertTrue(dropped.allSatisfy { parcels[$0.id].confidenceBand == 0 })
        XCTAssertEqual(dropped.map(\.id), Array(stride(from: 0, to: 4 * dropped.count, by: 4)))
        // Within budget, nothing is dropped.
        XCTAssertTrue(Engine.planChunk(Array(parcels.prefix(40))).allSatisfy { $0.outcome == .shaded })
        // The same chunk gives the same plan.
        XCTAssertEqual(Engine.planChunk(parcels), placed)
    }

    // MARK: Licence and colour literals

    func testAttributionCarriesTheWholeCredit() {
        let credit = "Fields of The World, second edition (CC BY 4.0) Contains modified Copernicus Sentinel data (2025), Taylor Geospatial mosaics"
        XCTAssertTrue(Spec.attribution.contains(credit))
        XCTAssertTrue(Spec.attributionIsComplete(Spec.attribution))
        XCTAssertFalse(Spec.attributionIsComplete("Fields of The World (CC BY 4.0)"))
        XCTAssertFalse(Spec.attributionIsComplete(credit.replacingOccurrences(of: " (2025)", with: "")))
        XCTAssertEqual(Spec.specID, "TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC")
        XCTAssertEqual(Spec.decision, 1498)
    }

    func testNoHexColourLiterals() throws {
        let literal = "rgb" + "(" + "0x"
        for name in ["Map3DFarmlandShadingSpec.swift", "Map3DFarmlandShadingEngine.swift"] {
            let url = Self.root.appendingPathComponent("Sources/GamePresentation").appendingPathComponent(name)
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(text.contains(literal), name)
            XCTAssertFalse(text.contains("rgbColor("), name)
        }
    }

    func testTheSameParcelAlwaysLooksTheSame() {
        XCTAssertEqual(everyAppearance(), everyAppearance())
    }
}
