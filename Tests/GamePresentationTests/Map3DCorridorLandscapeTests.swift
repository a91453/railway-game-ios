import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1493: the corridor landscape's specification
/// (``Map3DCorridorLandscapeSpec``) and its rules
/// (``Map3DCorridorLandscapeEngine``, ``Map3DCorridorLandscapeChecker``).
final class Map3DCorridorLandscapeTests: XCTestCase {
    typealias Engine = Map3DCorridorLandscapeEngine
    typealias Point = Map3DCorridorPoint

    static let spec = Map3DCorridorLandscapeSpec.standard
    static let rules = spec.parcels
    static let budget = spec.budget
    static let clearance = spec.clearance

    static func rectangle(_ width: Int, _ depth: Int, x: Int = 0, z: Int = 0) -> [Point] {
        [Point(x: x, z: z), Point(x: x + width, z: z), Point(x: x + width, z: z + depth), Point(x: x, z: z + depth)]
    }

    static func profile(_ biome: Map3DCorridorBiome) throws -> Map3DCorridorBiomeProfile {
        try XCTUnwrap(spec.profile(biome))
    }

    // MARK: The whole specification

    func testStandardSpecificationHasNoProblems() {
        XCTAssertEqual(Map3DCorridorLandscapeChecker.problems(Self.spec), [])
    }

    func testCodableRoundTrip() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let spec = try decoder.decode(Map3DCorridorLandscapeSpec.self, from: encoder.encode(Self.spec))
        XCTAssertEqual(spec, Self.spec)
        let parcel = try XCTUnwrap(Engine.quantize(Self.rectangle(3000, 2000), seed: 42, rules: Self.rules).parcel)
        XCTAssertEqual(try decoder.decode(Map3DCorridorParcel.self, from: encoder.encode(parcel)), parcel)
        let estimate = Engine.estimate(parcelCount: 300, averageVertices: 8, budget: Self.budget)
        XCTAssertEqual(try decoder.decode(Map3DCorridorChunkEstimate.self, from: encoder.encode(estimate)), estimate)
        let json = try XCTUnwrap(String(data: encoder.encode(Self.spec), encoding: .utf8))
        XCTAssertTrue(json.contains("\"jp-nagoya\""), "regions keep their saved names")
        XCTAssertTrue(json.contains("\"taiwanDoubleRice\""))
    }

    // MARK: Biomes

    func testSixBiomesEachOnce() {
        XCTAssertEqual(Map3DCorridorBiome.allCases.count, 6)
        XCTAssertEqual(Self.spec.biomes.count, 6)
        XCTAssertEqual(Set(Self.spec.biomes.map(\.biome)), Set(Map3DCorridorBiome.allCases))
    }

    func testBiomeSharesSumToOneHundred() {
        for profile in Self.spec.biomes {
            XCTAssertEqual(profile.cover.total, 100, profile.biome.rawValue)
            XCTAssertEqual(profile.trees.total, 100, profile.biome.rawValue)
            XCTAssertEqual(Map3DCorridorTreeKind.allCases.map { profile.trees.share(of: $0) }.reduce(0, +), 100)
        }
    }

    func testBiomesLieInTheirCountries() {
        for profile in Self.spec.biomes {
            XCTAssertFalse(profile.regions.isEmpty)
            if profile.biome.isTaiwan {
                XCTAssertEqual(profile.regions, [.taiwan], profile.biome.rawValue)
                XCTAssertEqual(profile.calendar, .taiwanDoubleRice)
                XCTAssertEqual(profile.pierSpacingCentimetres, 3000, "the high-speed line's full-span girders")
            } else {
                XCTAssertTrue(profile.regions.allSatisfy(\.isJapanRegion), profile.biome.rawValue)
                XCTAssertEqual(profile.calendar, .japanSingleRice)
                XCTAssertEqual(profile.pierSpacingCentimetres, 1000, "the Shinkansen's rigid-frame viaducts")
            }
        }
        XCTAssertEqual(Self.spec.biomes.filter(\.biome.isTaiwan).count, 2)
    }

    func testEachBiomeLeadsInItsOwnCharacter() throws {
        func leader(_ value: (Map3DCorridorBiomeProfile) -> Int) -> Map3DCorridorBiome? {
            Self.spec.biomes.max { value($0) < value($1) }?.biome
        }
        XCTAssertEqual(leader(\.cover.field), .taiwanWesternPlain)
        XCTAssertEqual(leader(\.viaductPercent), .taiwanWesternPlain)
        XCTAssertEqual(leader(\.riverSandbarPercent), .taiwanEastRiftValley)
        XCTAssertEqual(leader(\.hillReliefMetres), .taiwanEastRiftValley)
        XCTAssertEqual(leader(\.trees.teaRow), .tokaidoFujiTeaHills)
        XCTAssertEqual(leader(\.cover.urban), .tokaidoNobiKansaiUrban)
        XCTAssertEqual(leader(\.tunnelPercent), .sanyoSetoInlandTunnel)
        XCTAssertEqual(leader(\.terracedFieldPercent), .kyushuVolcanicValley)

        XCTAssertGreaterThan(try Self.profile(.taiwanWesternPlain).windbreakSpacingMetres, 0)
        XCTAssertEqual(try Self.profile(.taiwanWesternPlain).terracedFieldPercent, 0)
        XCTAssertEqual(try Self.profile(.taiwanEastRiftValley).noiseBarrier, .noBarrier)
        XCTAssertEqual(try Self.profile(.tokaidoFujiTeaHills).orchardCrop, .tea)
        XCTAssertEqual(try Self.profile(.sanyoSetoInlandTunnel).orchardCrop, .citrus)
        XCTAssertEqual(try Self.profile(.kyushuVolcanicValley).orchardCrop, .tea)
        XCTAssertEqual(try Self.profile(.tokaidoNobiKansaiUrban).noiseBarrier, .transparentPanel)
        XCTAssertEqual(try Self.profile(.kyushuVolcanicValley).regions, [.fukuoka])
    }

    // MARK: Seasons and tones

    func testCalendarsHaveTwelveMonthsOfEightTones() {
        for calendar in Map3DCorridorCropCalendar.allCases {
            XCTAssertEqual(calendar.monthWeights.count, 12)
            for row in calendar.monthWeights {
                XCTAssertEqual(row.count, Map3DCorridorParcelTone.allCases.count)
                XCTAssertEqual(row.reduce(0, +), 100)
            }
            XCTAssertEqual(Map3DCorridorLandscapeChecker.calendarProblems(calendar.rawValue, calendar.monthWeights), [])
        }
        XCTAssertEqual(Map3DCorridorParcelTone.allCases.map(\.rawValue), Array(0...7))
    }

    func testSeasonOfMonth() {
        let expected: [Int: Map3DCorridorSeason] = [
            1: .winter, 2: .winter, 3: .spring, 5: .spring, 6: .summer, 8: .summer,
            9: .autumn, 11: .autumn, 12: .winter, 13: .winter, 0: .winter, -1: .autumn,
        ]
        for (month, season) in expected { XCTAssertEqual(Map3DCorridorSeason(month: month), season, "month \(month)") }
        XCTAssertEqual(Map3DCorridorCropCalendar.japanSingleRice.weights(month: 17), Map3DCorridorCropCalendar.japanSingleRice.weights(month: 5))
    }

    func testTonesAreDeterministic() {
        for index in 0..<200 {
            let seed = Engine.parcelSeed(column: -4, row: 9, index: index)
            XCTAssertEqual(seed, Engine.parcelSeed(column: -4, row: 9, index: index))
            for month in 1...12 {
                for calendar in Map3DCorridorCropCalendar.allCases {
                    XCTAssertEqual(Engine.tone(seed: seed, month: month, calendar: calendar), Engine.tone(seed: seed, month: month, calendar: calendar))
                    XCTAssertEqual(Engine.tone(seed: seed, month: month + 12, calendar: calendar), Engine.tone(seed: seed, month: month, calendar: calendar))
                }
            }
        }
    }

    func testParcelSeedsDoNotRepeat() {
        var seeds = Set<UInt64>()
        for column in -3...3 {
            for row in -3...3 {
                for index in 0..<50 { seeds.insert(Engine.parcelSeed(column: column, row: row, index: index)) }
            }
        }
        XCTAssertEqual(seeds.count, 7 * 7 * 50)
    }

    func testToneSharesFollowTheMonthsWeights() {
        let seeds = (0..<20_000).map { Engine.parcelSeed(column: 3, row: -7, index: $0) }
        for calendar in Map3DCorridorCropCalendar.allCases {
            for month in 1...12 {
                let counts = Engine.toneCounts(seeds: seeds, month: month, calendar: calendar)
                XCTAssertEqual(counts.reduce(0, +), seeds.count)
                for (tone, weight) in calendar.weights(month: month).enumerated() {
                    if weight == 0 {
                        XCTAssertEqual(counts[tone], 0, "\(calendar) month \(month) tone \(tone)")
                    } else {
                        // 1.5 percentage points of 20,000 parcels.
                        XCTAssertLessThanOrEqual(abs(counts[tone] - weight * 200), 300, "\(calendar) month \(month) tone \(tone)")
                    }
                }
            }
        }
    }

    func testFourSeasonsOfJapansSingleCrop() {
        let japan = Map3DCorridorCropCalendar.japanSingleRice
        func share(_ month: Int, _ tones: [Map3DCorridorParcelTone]) -> Int { tones.map { japan.weights(month: month)[$0.rawValue] }.reduce(0, +) }
        // Spring: flooded and planted in May.
        XCTAssertGreaterThanOrEqual(share(5, [.floodedMirror, .seedlingGreen]), 80)
        // Summer: green.
        for month in 6...8 { XCTAssertGreaterThanOrEqual(share(month, [.seedlingGreen, .lushGreen, .deepGreen]), 75, "month \(month)") }
        // Autumn: gold, then the harvest.
        for month in 9...10 { XCTAssertGreaterThanOrEqual(share(month, [.ripeningGold, .harvestGold]), 65, "month \(month)") }
        // Winter: stubble and ploughed fields, a little rape.
        for month in [12, 1, 2] { XCTAssertGreaterThanOrEqual(share(month, [.ploughedSoil, .rapeseedYellow, .harvestGold]), 95, "month \(month)") }
        XCTAssertGreaterThan(share(3, [.rapeseedYellow]), 0)
    }

    func testFourSeasonsOfTaiwansDoubleCrop() {
        let taiwan = Map3DCorridorCropCalendar.taiwanDoubleRice
        func dominant(_ month: Int) -> Map3DCorridorParcelTone? {
            let row = taiwan.weights(month: month)
            return row.indices.max { row[$0] < row[$1] }.flatMap { Map3DCorridorParcelTone(rawValue: $0) }
        }
        XCTAssertEqual(dominant(2), .floodedMirror, "the first crop planted")
        XCTAssertEqual(dominant(4), .lushGreen)
        XCTAssertEqual(dominant(8), .seedlingGreen, "the second crop planted")
        XCTAssertEqual(dominant(10), .ripeningGold)
        XCTAssertEqual(dominant(11), .harvestGold)
        XCTAssertEqual(dominant(12), .ploughedSoil)
        // July: the first crop cut while the second goes in beside it.
        let july = taiwan.weights(month: 7)
        XCTAssertGreaterThanOrEqual(july[Map3DCorridorParcelTone.floodedMirror.rawValue], 25)
        XCTAssertGreaterThanOrEqual(july[Map3DCorridorParcelTone.harvestGold.rawValue], 25)
        // Winter: rape or green manure flowers in January.
        XCTAssertGreaterThanOrEqual(taiwan.weights(month: 1)[Map3DCorridorParcelTone.rapeseedYellow.rawValue], 30)
    }

    func testNeighbouringParcelsMakeAPatchwork() {
        let seeds = (0..<64).map { Engine.parcelSeed(column: 12, row: 34, index: $0) }
        for calendar in Map3DCorridorCropCalendar.allCases {
            for month in 1...12 {
                let counts = Engine.toneCounts(seeds: seeds, month: month, calendar: calendar)
                XCTAssertGreaterThanOrEqual(counts.filter { $0 > 0 }.count, 3, "\(calendar) month \(month)")
                if calendar == .taiwanDoubleRice || (4...10).contains(month) {
                    XCTAssertLessThanOrEqual(counts.max() ?? 0, 40, "\(calendar) month \(month): one tone over five eighths")
                }
            }
        }
    }

    func testTonesUseThePalettesGround() {
        var looks = Set<String>()
        for tone in Map3DCorridorParcelTone.allCases {
            XCTAssertTrue((-2...2).contains(tone.shadeStep), "\(tone)")
            looks.insert("\(tone.groundKind) \(tone.shadeStep)")
        }
        XCTAssertEqual(looks.count, 8, "no two tones look the same")
        XCTAssertEqual(Map3DCorridorParcelTone.floodedMirror.groundKind, .marsh)
        XCTAssertEqual(Map3DCorridorParcelTone.ploughedSoil.groundKind, .bareGround)
        XCTAssertEqual(Map3DCorridorParcelTone.lushGreen.groundKind, .field)
    }

    // MARK: Parcels

    func testNoiseUnderFourHundredSquareMetresIsDropped() {
        XCTAssertEqual(Engine.quantize(Self.rectangle(1900, 2000), seed: 1, rules: Self.rules), .tooSmall(areaSquareMetres: 380))
        XCTAssertEqual(Engine.quantize(Self.rectangle(500, 500), seed: 1, rules: Self.rules), .tooSmall(areaSquareMetres: 25))
        let kept = Engine.quantize(Self.rectangle(2000, 2000), seed: 1, rules: Self.rules).parcel
        XCTAssertEqual(kept?.areaSquareMetres, 400)
    }

    func testDegenerateOutlinesAreDropped() {
        XCTAssertEqual(Engine.quantize([Point(x: 0, z: 0), Point(x: 3000, z: 0)], seed: 1, rules: Self.rules), .degenerate)
        XCTAssertEqual(Engine.quantize([Point(x: 0, z: 0), Point(x: 3000, z: 0), Point(x: 6000, z: 0)], seed: 1, rules: Self.rules), .degenerate)
        XCTAssertEqual(Engine.quantize([Point(x: 0, z: 0), Point(x: 0, z: 0), Point(x: 0, z: 0)], seed: 1, rules: Self.rules), .degenerate)
    }

    func testClockwiseAndClosedOutlinesGiveTheSameParcel() throws {
        let square = Self.rectangle(3000, 3000)
        let expected = try XCTUnwrap(Engine.quantize(square, seed: 7, rules: Self.rules).parcel)
        XCTAssertEqual(Engine.quantize(Array(square.reversed()), seed: 7, rules: Self.rules).parcel?.outline, expected.outline)
        XCTAssertEqual(Engine.quantize(square + [square[0]], seed: 7, rules: Self.rules).parcel, expected)
        XCTAssertGreaterThan(Engine.doubledArea(expected.outline), 0)
    }

    func testStraightCornersAreRemoved() throws {
        let outline = [Point(x: 0, z: 0), Point(x: 1000, z: 0), Point(x: 2000, z: 0), Point(x: 2000, z: 2000), Point(x: 0, z: 2000), Point(x: 0, z: 1000)]
        let parcel = try XCTUnwrap(Engine.quantize(outline, seed: 3, rules: Self.rules).parcel)
        XCTAssertEqual(parcel.outline, Self.rectangle(2000, 2000))
    }

    func testCornersAreCappedAtSixteen() throws {
        let circle = (0..<40).map { k -> Point in
            let angle = 2 * Double.pi * Double(k) / 40
            return Point(x: Int((5000 * cos(angle)).rounded()), z: Int((5000 * sin(angle)).rounded()))
        }
        let parcel = try XCTUnwrap(Engine.quantize(circle, seed: Engine.parcelSeed(column: 1, row: 2, index: 3), rules: Self.rules).parcel)
        XCTAssertEqual(parcel.outline.count, Self.rules.maximumVertices)
        XCTAssertLessThanOrEqual(parcel.outline.count, 16)
        XCTAssertEqual(parcel.inset.count, parcel.outline.count)
        XCTAssertGreaterThan(Double(Engine.doubledArea(parcel.outline)), 0.95 * Double(Engine.doubledArea(circle)), "the outline keeps its shape")
        for _ in 0..<3 {
            XCTAssertEqual(Engine.quantize(circle, seed: parcel.seed, rules: Self.rules).parcel, parcel)
        }
    }

    func testBundInsetsBetweenOnePointTwoAndTwoMetres() throws {
        var widths = Set<Int>()
        for index in 0..<1000 {
            let width = Engine.insetCentimetres(seed: Engine.parcelSeed(column: 5, row: 5, index: index), rules: Self.rules)
            XCTAssertTrue((120...200).contains(width))
            widths.insert(width)
        }
        XCTAssertGreaterThan(widths.count, 60, "the bunds vary")

        let parcel = try XCTUnwrap(Engine.quantize(Self.rectangle(2000, 2000), seed: 11, rules: Self.rules).parcel)
        let d = parcel.insetCentimetres
        XCTAssertEqual(parcel.inset, [Point(x: d, z: d), Point(x: 2000 - d, z: d), Point(x: 2000 - d, z: 2000 - d), Point(x: d, z: 2000 - d)])
    }

    func testConcaveParcelInsetsAtItsInnerCorner() throws {
        let outline = [Point(x: 0, z: 0), Point(x: 6000, z: 0), Point(x: 6000, z: 2000), Point(x: 2000, z: 2000), Point(x: 2000, z: 6000), Point(x: 0, z: 6000)]
        let parcel = try XCTUnwrap(Engine.quantize(outline, seed: 99, rules: Self.rules).parcel)
        let d = parcel.insetCentimetres
        XCTAssertEqual(parcel.areaSquareMetres, 2000)
        XCTAssertEqual(parcel.inset[3], Point(x: 2000 - d, z: 2000 - d))
        XCTAssertLessThan(Engine.doubledArea(parcel.inset), Engine.doubledArea(parcel.outline))
    }

    func testThinSliverCollapsesUnderItsBund() {
        // 2 m by 300 m: 600 m², but two bunds of at least 1.2 m are wider.
        XCTAssertEqual(Engine.quantize(Self.rectangle(30_000, 200), seed: 5, rules: Self.rules), .collapsedByInset)
    }

    // MARK: Chunk budget

    func testChunkEstimateIsExact() {
        let typical = Engine.estimate(parcelCount: 300, averageVertices: 8, budget: Self.budget)
        XCTAssertEqual(typical.vertexCount, 2400)
        XCTAssertEqual(typical.encodedBytes, 16 + 300 * 4 + 2400 * 4)
        XCTAssertEqual(typical.encodedBytes, 10_816)
        XCTAssertEqual(typical.nearTriangles, 6600)
        XCTAssertEqual(typical.farTriangles, 1800)
        XCTAssertEqual(typical.mode, .meshParcels)

        let empty = Engine.estimate(parcelCount: 0, averageVertices: 8, budget: Self.budget)
        XCTAssertEqual(empty.encodedBytes, 16)
        XCTAssertEqual(empty.nearTriangles, 0)
        XCTAssertEqual(empty.mode, .meshParcels)
        XCTAssertEqual(Engine.estimate(parcelCount: 10, averageVertices: 40, budget: Self.budget).vertexCount, 160, "at most 16 corners")
        XCTAssertEqual(Engine.estimate(parcelCount: 10, averageVertices: 1, budget: Self.budget).vertexCount, 30, "at least 3 corners")
    }

    func testOverBudgetChunksDegrade() {
        let farOver = Engine.estimate(parcelCount: 800, averageVertices: 10, budget: Self.budget)
        XCTAssertEqual(farOver.nearTriangles, 22_400)
        XCTAssertEqual(farOver.farTriangles, 6400)
        XCTAssertEqual(farOver.mode, .meshNearDrapeFar)

        let nearOver = Engine.estimate(parcelCount: 900, averageVertices: 10, budget: Self.budget)
        XCTAssertEqual(nearOver.encodedBytes, 39_616)
        XCTAssertEqual(nearOver.nearTriangles, 25_200)
        XCTAssertEqual(nearOver.mode, .drapeOnly)

        let bytesOver = Engine.estimate(parcelCount: 1000, averageVertices: 16, budget: Self.budget)
        XCTAssertEqual(bytesOver.encodedBytes, 68_016)
        XCTAssertEqual(bytesOver.mode, .drapeOnly)
    }

    func testEstimatesGrowWithParcelsAndCorners() {
        for corners in 3...16 {
            var previous = Engine.estimate(parcelCount: 0, averageVertices: corners, budget: Self.budget)
            for parcels in stride(from: 50, through: 1200, by: 50) {
                let next = Engine.estimate(parcelCount: parcels, averageVertices: corners, budget: Self.budget)
                XCTAssertGreaterThan(next.encodedBytes, previous.encodedBytes)
                XCTAssertGreaterThan(next.nearTriangles, previous.nearTriangles)
                XCTAssertGreaterThan(next.farTriangles, previous.farTriangles)
                previous = next
            }
        }
        for parcels in [1, 300, 1000] {
            for corners in 3..<16 {
                let fewer = Engine.estimate(parcelCount: parcels, averageVertices: corners, budget: Self.budget)
                let more = Engine.estimate(parcelCount: parcels, averageVertices: corners + 1, budget: Self.budget)
                XCTAssertGreaterThan(more.encodedBytes, fewer.encodedBytes)
                XCTAssertGreaterThan(more.nearTriangles, fewer.nearTriangles)
            }
        }
    }

    func testEstimateOfParcelsCountsTheirCorners() throws {
        let square = try XCTUnwrap(Engine.quantize(Self.rectangle(3000, 3000), seed: 1, rules: Self.rules).parcel)
        let ell = try XCTUnwrap(Engine.quantize(
            [Point(x: 0, z: 0), Point(x: 6000, z: 0), Point(x: 6000, z: 2000), Point(x: 2000, z: 2000), Point(x: 2000, z: 6000), Point(x: 0, z: 6000)],
            seed: 2, rules: Self.rules).parcel)
        let estimate = Engine.estimate(parcels: [square, ell], budget: Self.budget)
        XCTAssertEqual(estimate, Engine.estimate(parcelCount: 2, vertexCount: 10, budget: Self.budget))
        XCTAssertEqual(estimate.nearTriangles, 3 * 10 - 2 * 2)
        XCTAssertEqual(estimate.farTriangles, (4 - 2) + (6 - 2))
    }

    // MARK: Clearances

    func testSetbacksMeetTheirFloors() {
        XCTAssertGreaterThanOrEqual(Self.clearance.viaductTallTreeSetbackCentimetres, 600)
        XCTAssertGreaterThanOrEqual(Self.clearance.atGradeSetbackCentimetres, 800)
    }

    func testLineOnTheGroundKeepsEverythingEightMetresOff() {
        for form in [Map3DCorridorTrackForm.atGrade, .embankment, .cutting] {
            XCTAssertEqual(Engine.verdict(for: .parcel, lateralCentimetres: 799, form: form, clearance: Self.clearance), .tooCloseToLine)
            XCTAssertEqual(Engine.verdict(for: .parcel, lateralCentimetres: 800, form: form, clearance: Self.clearance), .allowed)
            XCTAssertEqual(Engine.verdict(for: .parcel, lateralCentimetres: -800, form: form, clearance: Self.clearance), .allowed)
            let tree = Map3DCorridorPlanting.tree(kind: .broadleaf, heightCentimetres: 900, crownRadiusCentimetres: 300)
            XCTAssertEqual(Engine.verdict(for: tree, lateralCentimetres: 1099, form: form, clearance: Self.clearance), .tooCloseToLine)
            XCTAssertEqual(Engine.verdict(for: tree, lateralCentimetres: 1100, form: form, clearance: Self.clearance), .allowed)
            let tea = Map3DCorridorPlanting.tree(kind: .teaRow, heightCentimetres: 100, crownRadiusCentimetres: 60)
            XCTAssertEqual(Engine.verdict(for: tea, lateralCentimetres: 500, form: form, clearance: Self.clearance), .tooCloseToLine)
        }
    }

    func testTallTreesStayClearOfTheDeck() {
        let tall = Map3DCorridorPlanting.tree(kind: .conifer, heightCentimetres: 1500, crownRadiusCentimetres: 300)
        for form in [Map3DCorridorTrackForm.viaduct, .bridge] {
            XCTAssertEqual(Engine.verdict(for: tall, lateralCentimetres: 1050, form: form, deckSoffitCentimetres: 900, clearance: Self.clearance), .allowed)
            XCTAssertEqual(Engine.verdict(for: tall, lateralCentimetres: 1000, form: form, deckSoffitCentimetres: 900, clearance: Self.clearance), .wouldPierceDeck)
            XCTAssertEqual(Engine.verdict(for: tall, lateralCentimetres: 0, form: form, deckSoffitCentimetres: 900, clearance: Self.clearance), .wouldPierceDeck)
            // Under a high deck the same tree fits with its headroom.
            XCTAssertEqual(Engine.verdict(for: tall, lateralCentimetres: 0, form: form, deckSoffitCentimetres: 1600, clearance: Self.clearance), .allowed)
            XCTAssertEqual(Engine.verdict(for: tall, lateralCentimetres: 0, form: form, deckSoffitCentimetres: 1599, clearance: Self.clearance), .wouldPierceDeck)
        }
        // The viaduct's floor of 6 m holds for every tree beside it.
        let atFloor = Map3DCorridorPlanting.tree(kind: .bamboo, heightCentimetres: 2000, crownRadiusCentimetres: 0)
        XCTAssertEqual(Engine.verdict(for: atFloor, lateralCentimetres: 599, form: .viaduct, deckSoffitCentimetres: 900, clearance: Self.clearance), .wouldPierceDeck)
    }

    func testFieldsAndLowPlantsGoUnderTheViaductButOffItsPiers() {
        XCTAssertEqual(Engine.verdict(for: .parcel, lateralCentimetres: 0, form: .viaduct, clearance: Self.clearance), .allowed)
        XCTAssertEqual(Engine.verdict(for: .parcel, lateralCentimetres: 0, form: .viaduct, pierDistanceCentimetres: 299, clearance: Self.clearance), .onPierFootprint)
        XCTAssertEqual(Engine.verdict(for: .parcel, lateralCentimetres: 0, form: .viaduct, pierDistanceCentimetres: 300, clearance: Self.clearance), .allowed)
        let tea = Map3DCorridorPlanting.tree(kind: .teaRow, heightCentimetres: 100, crownRadiusCentimetres: 60)
        XCTAssertEqual(Engine.verdict(for: tea, lateralCentimetres: 0, form: .viaduct, deckSoffitCentimetres: 900, clearance: Self.clearance), .allowed)
        XCTAssertEqual(Engine.verdict(for: tea, lateralCentimetres: 0, form: .viaduct, deckSoffitCentimetres: 900, pierDistanceCentimetres: 100, clearance: Self.clearance), .onPierFootprint)
    }

    func testTunnelLeavesTheSurfaceAlone() {
        let tall = Map3DCorridorPlanting.tree(kind: .conifer, heightCentimetres: 2500, crownRadiusCentimetres: 400)
        XCTAssertEqual(Engine.verdict(for: tall, lateralCentimetres: 0, form: .tunnel, clearance: Self.clearance), .allowed)
        XCTAssertEqual(Engine.verdict(for: .parcel, lateralCentimetres: 0, form: .tunnel, clearance: Self.clearance), .allowed)
        XCTAssertFalse(Map3DCorridorTrackForm.tunnel.isElevated)
        XCTAssertTrue(Map3DCorridorTrackForm.bridge.isElevated)
    }

    func testRiverPiersStandOnlyInTheBedsAllowedBand() {
        let river = Map3DCorridorRiverSection(widthCentimetres: 120_000, mainChannelFromCentimetres: 40_000, mainChannelToCentimetres: 55_000, bankStyle: .concreteRevetment)
        let c = Self.clearance
        XCTAssertFalse(Engine.pierAllowed(atCentimetres: 999, river: river, clearance: c), "on the revetment's berm")
        XCTAssertTrue(Engine.pierAllowed(atCentimetres: 1000, river: river, clearance: c))
        XCTAssertTrue(Engine.pierAllowed(atCentimetres: 39_499, river: river, clearance: c))
        XCTAssertFalse(Engine.pierAllowed(atCentimetres: 39_500, river: river, clearance: c), "in the channel's margin")
        XCTAssertFalse(Engine.pierAllowed(atCentimetres: 47_000, river: river, clearance: c), "in the low-water channel")
        XCTAssertFalse(Engine.pierAllowed(atCentimetres: 55_500, river: river, clearance: c))
        XCTAssertTrue(Engine.pierAllowed(atCentimetres: 55_501, river: river, clearance: c))
        XCTAssertTrue(Engine.pierAllowed(atCentimetres: 119_000, river: river, clearance: c))
        XCTAssertFalse(Engine.pierAllowed(atCentimetres: 119_001, river: river, clearance: c))

        let piers = Engine.piers(across: river, spacingCentimetres: 3000, clearance: c)
        XCTAssertEqual(piers.count, 35)
        XCTAssertEqual(piers.first, 1000)
        XCTAssertEqual(piers.last, 118_501)
        XCTAssertTrue(piers.allSatisfy { Engine.pierAllowed(atCentimetres: $0, river: river, clearance: c) })
        XCTAssertEqual(Engine.longestSpan(piers: piers, river: river), 18_501, "the channel is spanned")
        XCTAssertEqual(Engine.piers(across: river, spacingCentimetres: 0, clearance: c), [])
    }

    // MARK: Layers

    func testLayersStackFromRiverBedToBarrier() {
        XCTAssertEqual(Map3DCorridorLandscapeChecker.layerProblems(), [])
        let flat = Map3DCorridorLayer.allCases.filter(\.isFlat)
        XCTAssertEqual(flat, [.riverBed, .groundPlain, .fieldParcel, .bundAndCanal])
        XCTAssertLessThan(Map3DCorridorLayer.riverBed.liftCentimetres, 0)
        XCTAssertEqual(Map3DCorridorLayer.groundPlain.liftCentimetres, 0)
        XCTAssertEqual(Map3DCorridorLayer.allCases.last, .barrier)
        XCTAssertLessThan(Map3DCorridorLayer.pierShaft.rawValue, Map3DCorridorLayer.deck.rawValue)
    }

    // MARK: The checker catches what breaks

    func testCheckerCatchesBrokenRules() {
        func problems(_ change: (inout Map3DCorridorLandscapeSpec) -> Void) -> [String] {
            var spec = Self.spec
            change(&spec)
            return Map3DCorridorLandscapeChecker.problems(spec)
        }
        func assertCaught(_ needle: String, _ change: (inout Map3DCorridorLandscapeSpec) -> Void, line: UInt = #line) {
            let found = problems(change)
            XCTAssertTrue(found.contains { $0.contains(needle) }, "\(needle) not in \(found)", line: line)
        }
        assertCaught("viaduct setback") { $0.clearance.viaductTallTreeSetbackCentimetres = 599 }
        assertCaught("at-grade setback") { $0.clearance.atGradeSetbackCentimetres = 799 }
        assertCaught("least area") { $0.parcels.minimumAreaSquareMetres = 399 }
        assertCaught("corners outside") { $0.parcels.maximumVertices = 17 }
        assertCaught("inset") { $0.parcels.minimumInsetCentimetres = 100 }
        assertCaught("inset") { $0.parcels.maximumInsetCentimetres = 250 }
        assertCaught("near") { $0.budget.farTriangleBudget = 30_000 }
        assertCaught("Int16") { $0.budget.chunkSideMetres = 4000 }
        assertCaught("2 profiles") { $0.biomes.append($0.biomes[0]) }
        assertCaught("0 profiles") { $0.biomes.removeLast() }
        assertCaught("cover sums to 101") { $0.biomes[0].cover.field += 1 }
        assertCaught("trees sum to 99") { $0.biomes[1].trees.bamboo -= 1 }
        assertCaught("outside Taiwan") { $0.biomes[0].regions = [.taiwan, .fukuoka] }
        assertCaught("outside Japan") { $0.biomes[2].regions = [.taiwan] }
        assertCaught("two crops") { $0.biomes[1].calendar = .japanSingleRice }
        assertCaught("one crop") { $0.biomes[3].calendar = .taiwanDoubleRice }
        assertCaught("barrier") { $0.biomes[1].barrierHeightCentimetres = 200 }
        assertCaught("barrier") { $0.biomes[2].barrierHeightCentimetres = 0 }
        assertCaught("pier spacing") { $0.biomes[0].pierSpacingCentimetres = 100 }
        assertCaught("viaduct and tunnel") { $0.biomes[4].viaductPercent = 60 }
        assertCaught("tea rows") {
            $0.biomes[2].trees.teaRow = 0
            $0.biomes[2].trees.broadleaf += 25
        }
    }

    func testCheckerCatchesBrokenCalendars() {
        let good = Map3DCorridorCropCalendar.japanSingleRiceWeights
        func caught(_ table: [[Int]], _ needle: String, line: UInt = #line) {
            let found = Map3DCorridorLandscapeChecker.calendarProblems("test", table)
            XCTAssertTrue(found.contains { $0.contains(needle) }, "\(needle) not in \(found)", line: line)
        }
        caught(Array(good.dropLast()), "11 months")
        var short = good
        short[4] = [55, 25, 5, 0, 0, 0, 15]
        caught(short, "7 tones")
        var offSum = good
        offSum[6][2] -= 1
        caught(offSum, "sums to 99")
        var single = good
        single[0] = [0, 0, 0, 0, 0, 0, 100, 0]
        caught(single, "one tone only")
        var heavy = good
        heavy[0] = [0, 0, 0, 0, 0, 5, 95, 0]
        caught(heavy, "over 90")
        let noYellow = good.map { row -> [Int] in
            var row = row
            row[6] += row[7]
            row[7] = 0
            return row
        }
        caught(noYellow, "never used")
    }
}
