import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2085: ``Map3DScenicWindowCatalogRegistry`` and
/// ``Map3DScenicWindowCatalogEngine``: the 24 real-world Japanese famous trains
/// (11 Kyushu, 7 Tokyo, 6 Keihanshin), live repository train-key alignment,
/// bidirectional window-side flips, Kokura/Haiki junction reversals, panoramic
/// car recommendations, Decision 2064 scoring & column parity, trilingual pure
/// badge formatting, 24 worked cases against both the registry and
/// `docs/decisions/2085.md`, `Codable` round-trip, and zero-float audit.
final class Map3DScenicWindowCatalogTests: XCTestCase {
    private typealias Spec = Map3DScenicWindowCatalogRegistry
    private typealias Engine = Map3DScenicWindowCatalogEngine
    private typealias SeatEngine = Map3DPassengerWindowSeatEngine
    private typealias SeatSpec = Map3DPassengerWindowSeatRegistry

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Registry invariants & live model key alignment

    func testRegistryHoldsTogether() {
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertEqual(Spec.constants.count, 21)
        XCTAssertEqual(Spec.entries.count, 24)
        XCTAssertEqual(Engine.entries(in: .kyushu).count, 11)
        XCTAssertEqual(Engine.entries(in: .tokyo).count, 7)
        XCTAssertEqual(Engine.entries(in: .keihanshin).count, 6)
        XCTAssertEqual(Spec.scenarios.count, 12)
        XCTAssertEqual(Spec.cases.count, 24)
        XCTAssertEqual(Spec.cases.map(\.id), (1 ... 24).map { String(format: "V%02d", $0) })
        XCTAssertEqual(Spec.scenarios.map(\.id), (1 ... 12).map { String(format: "S%02d", $0) })
        XCTAssertEqual(Set(Spec.entries.map(\.region)), Set(Map3DScenicTrainRegion.allCases))
        XCTAssertEqual(Set(Spec.entries.map(\.scenicSidePattern)), Set(Map3DScenicSidePattern.allCases))
        XCTAssertEqual(Set(Spec.entries.map(\.scenicFocus)), Set(Map3DScenicFocus.allCases))
        XCTAssertEqual(Set(Spec.entries.map(\.seatLayout)), Set(Map3DPassengerSeatLayout.allCases))
        XCTAssertEqual(Set(Spec.scenarios.map(\.region)), Set(Map3DScenicTrainRegion.allCases))
        XCTAssertEqual(Set(Spec.scenarios.map(\.focus)), Set(Map3DScenicCatalogCaseFocus.allCases))
        XCTAssertEqual(Set(Spec.scenarios.flatMap(\.caseIDs)), Set(Spec.cases.map(\.id)))
    }

    func testCatalogKeysAlignWithExistingMap3DModels() {
        let existingKeys: [String] = [
            Map3DKyushuYufuinNoMori.key,
            Map3DKyushuAsoboy.key,
            Map3DKyushuTamatebako.key,
            Map3DKyushu883.key,
            Map3DKyushu885.key,
            Map3DKyushu783.key,
            Map3DKyushu787.key,
            Map3DKyushuKawasemiYamasemi.key,
            Map3DKyushuKiha185.key,
            Map3DKyushu800.key,
            Map3DN700SKamome.key,
            Map3DN700S.key,
            Map3DJREastE2333000.key,
            Map3DKeikyu2100.key,
            Map3DJRWest281.key,
            Map3DKeihan8000.key,
            Map3DKintetsu80000.key,
        ]
        XCTAssertEqual(existingKeys.count, 17)
        for key in existingKeys {
            XCTAssertNotNil(Engine.lookup(trainKey: key), "missing catalog entry for repo train key \(key)")
        }
        // Verify exact car counts against fixed-consist models where single-set matches real service.
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKyushu883.key)?.realCarCount, Map3DKyushu883.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKyushu885.key)?.realCarCount, Map3DKyushu885.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKyushu787.key)?.realCarCount, Map3DKyushu787.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKyushu800.key)?.realCarCount, Map3DKyushu800.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DN700SKamome.key)?.realCarCount, Map3DN700SKamome.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKyushuKawasemiYamasemi.key)?.realCarCount, Map3DKyushuKawasemiYamasemi.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKyushuKiha185.key)?.realCarCount, Map3DKyushuKiha185.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DJREastE2333000.key)?.realCarCount, Map3DJREastE2333000.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKeikyu2100.key)?.realCarCount, Map3DKeikyu2100.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DJRWest281.key)?.realCarCount, Map3DJRWest281.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKeihan8000.key)?.realCarCount, Map3DKeihan8000.cars)
        XCTAssertEqual(Engine.lookup(trainKey: Map3DKintetsu80000.key)?.realCarCount, Map3DKintetsu80000.cars)
    }

    func testConstantTableListsEveryValueWithProvenance() {
        let names = Spec.constants.map(\.name)
        XCTAssertEqual(names.count, Set(names).count)
        let exact = Set(Spec.constants.filter { $0.provenance == .exactMath }.map(\.name))
        XCTAssertEqual(exact, ["scenarioCount", "workedCaseCount"])
        let realFacts = Set(Spec.constants.filter { $0.provenance == .realRailwayFact }.map(\.name))
        XCTAssertEqual(realFacts, [
            "catalogTrainCount", "kyushuTrainCount", "tokyoTrainCount", "keihanshinTrainCount",
            "minRealCarCount", "maxRealCarCount", "shinkansenCarWidthMm",
        ])
        XCTAssertEqual(Spec.pendingConstants.count, Spec.constants.count - exact.count - realFacts.count)
        XCTAssertTrue(Spec.pendingConstants.allSatisfy { $0.provenance == .gameDefault })
        XCTAssertEqual(Spec.standardCarWidthMm, SeatSpec.defaultCarWidthMm)
        XCTAssertGreaterThanOrEqual(Spec.shinkansenCarWidthMm, SeatSpec.wideBodyWidthThresholdMm)
    }

    // MARK: - Flagship Japanese railway facts

    func testYufuinNoMoriJionFallsRightOutboundAndLeftInbound() {
        let out = Engine.recommend(trainKey: "kyushuYufuinNoMori", travelDirection: .outbound, carIndex: 0)
        XCTAssertEqual(out.recommendedWindowSide, .right)
        XCTAssertEqual(out.physicalCarSide, .right)
        XCTAssertEqual(out.suggestedSeatColumn, "D")
        XCTAssertEqual(out.scenicFocus, .waterfall)
        XCTAssertEqual(out.matchStatus, .matchedRecommendedCar)

        let back = Engine.recommend(trainKey: "kyushuYufuinNoMori", travelDirection: .inbound, carIndex: 4)
        XCTAssertEqual(back.recommendedWindowSide, .left)
        XCTAssertEqual(back.physicalCarSide, .right)
        XCTAssertEqual(back.suggestedSeatColumn, "D")
        XCTAssertEqual(back.matchStatus, .matchedRecommendedCar)
    }

    func testTokaidoShinkansenMountFujiAlwaysMapsToESeatInBothDirections() {
        let out = Engine.recommend(trainKey: "n700s", travelDirection: .outbound, carIndex: 6)
        XCTAssertEqual(out.realCarCount, 16)
        XCTAssertEqual(out.recommendedWindowSide, .right)
        XCTAssertEqual(out.physicalCarSide, .right)
        XCTAssertEqual(out.suggestedSeatColumn, "E")
        XCTAssertEqual(out.scenicFocus, .mountFuji)
        XCTAssertEqual(out.recommendedSeatBand, .fujiSeatE)

        let back = Engine.recommend(trainKey: "n700s", travelDirection: .inbound, carIndex: 10)
        XCTAssertEqual(back.recommendedWindowSide, .left)
        XCTAssertEqual(back.physicalCarSide, .right)
        XCTAssertEqual(back.suggestedSeatColumn, "E")
    }

    func testAsoboyCarsOneAndFourPanoramaAndTamatebakoSeaCounter() {
        let asoCar1 = Engine.recommend(trainKey: "kyushuAsoboy", travelDirection: .outbound, carIndex: 0)
        let asoCar3 = Engine.recommend(trainKey: "kyushuAsoboy", travelDirection: .outbound, carIndex: 2)
        let asoCar4 = Engine.recommend(trainKey: "kyushuAsoboy", travelDirection: .inbound, carIndex: 3)
        XCTAssertTrue(asoCar1.isBothSidesPanoramic)
        XCTAssertTrue(asoCar1.isRecommendedCar)
        XCTAssertEqual(asoCar1.recommendedCarIndices, [0, 3])
        XCTAssertFalse(asoCar3.isRecommendedCar)
        XCTAssertEqual(asoCar3.nearestRecommendedCarIndex, 3)
        XCTAssertTrue(asoCar4.isRecommendedCar)

        let tamaOut = Engine.recommend(trainKey: "kyushuTamatebako", travelDirection: .outbound, carIndex: 0)
        let tamaIn = Engine.recommend(trainKey: "kyushuTamatebako", travelDirection: .inbound, carIndex: 1)
        XCTAssertEqual(tamaOut.recommendedWindowSide, .left)
        XCTAssertEqual(tamaIn.recommendedWindowSide, .right)
        XCTAssertEqual(tamaOut.physicalCarSide, .left)
        XCTAssertEqual(tamaIn.physicalCarSide, .left)
        XCTAssertEqual(tamaOut.recommendedSeatBand, .seaFacingCounter)
        XCTAssertEqual(tamaOut.scenicFocus, .ocean)
    }

    func testSonicKokuraAndMidoriHaikiJunctionReversalsPreservePhysicalSeaWall() {
        for key in ["kyushu883", "kyushu885", "kyushu783"] {
            let outPre = Engine.recommend(trainKey: key, travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: false)
            let outPost = Engine.recommend(trainKey: key, travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: true)
            let inPre = Engine.recommend(trainKey: key, travelDirection: .inbound, carIndex: 0, isReversedAfterJunction: false)
            let inPost = Engine.recommend(trainKey: key, travelDirection: .inbound, carIndex: 0, isReversedAfterJunction: true)

            XCTAssertEqual(outPre.recommendedWindowSide, .right, key)
            XCTAssertEqual(outPost.recommendedWindowSide, .left, key)
            XCTAssertEqual(inPre.recommendedWindowSide, .right, key)
            XCTAssertEqual(inPost.recommendedWindowSide, .left, key)

            XCTAssertFalse(outPre.junctionReversalApplied)
            XCTAssertTrue(outPost.junctionReversalApplied)
            XCTAssertFalse(inPre.junctionReversalApplied)
            XCTAssertTrue(inPost.junctionReversalApplied)

            // Same physical D-seat wall stays optimal across all four legs of the switchback.
            XCTAssertEqual(outPre.physicalCarSide, .right, key)
            XCTAssertEqual(outPost.physicalCarSide, .right, key)
            XCTAssertEqual(inPre.physicalCarSide, .right, key)
            XCTAssertEqual(inPost.physicalCarSide, .right, key)
            XCTAssertEqual(outPre.suggestedSeatColumn, "D", key)
            XCTAssertEqual(outPost.suggestedSeatColumn, "D", key)
        }
        XCTAssertEqual(Engine.lookup(trainKey: "kyushu883")?.junctionKey, "kokura")
        XCTAssertEqual(Engine.lookup(trainKey: "kyushu885")?.junctionKey, "kokura")
        XCTAssertEqual(Engine.lookup(trainKey: "kyushu783")?.junctionKey, "haiki")
        XCTAssertEqual(Engine.lookup(trainKey: "kyushu783")?.realCarCount, 8)
    }

    func testKansaiAndTokyoFlagshipsKuroshioThunderbirdNaritaGaraku() {
        let kuroshio = Engine.recommend(trainKey: "jrWest287Kuroshio", travelDirection: .outbound, carIndex: 0)
        XCTAssertEqual(kuroshio.recommendedWindowSide, .right)
        XCTAssertEqual(kuroshio.scenicFocus, .ocean)

        let thunderbirdOut = Engine.recommend(trainKey: "jrWest683Thunderbird", travelDirection: .outbound, carIndex: 0)
        let thunderbirdIn = Engine.recommend(trainKey: "jrWest683Thunderbird", travelDirection: .inbound, carIndex: 8)
        XCTAssertEqual(thunderbirdOut.recommendedWindowSide, .right)
        XCTAssertEqual(thunderbirdIn.recommendedWindowSide, .left)
        XCTAssertEqual(thunderbirdOut.scenicFocus, .lake)

        let nex = Engine.recommend(trainKey: "jreastE259", travelDirection: .outbound, carIndex: 5)
        XCTAssertEqual(nex.recommendedWindowSide, .left)
        XCTAssertEqual(nex.scenicFocus, .citySkyline)

        let garaku = Engine.recommend(trainKey: "hankyu7000Garaku", travelDirection: .outbound, carIndex: 1)
        XCTAssertTrue(garaku.isBothSidesPanoramic)
        XCTAssertEqual(garaku.scenicFocus, .ancientGarden)
        XCTAssertEqual(garaku.recommendedCarIndices, [1, 2, 3, 4])
        XCTAssertTrue(garaku.isRecommendedCar)
    }

    // MARK: - Clamping, tie-breaking, unknown fallback & Decision 2064 bridge

    func testNonReversingTrainsIgnoreReversalFlagAndClampOutOfRangeCars() {
        for entry in Spec.entries where entry.scenicSidePattern != .reversesAtJunction {
            let noRev = Engine.recommend(trainKey: entry.trainKey, travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: false)
            let withRev = Engine.recommend(trainKey: entry.trainKey, travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: true)
            XCTAssertEqual(noRev, withRev, entry.trainKey)
            XCTAssertFalse(withRev.junctionReversalApplied)
        }
        let low = Engine.recommend(trainKey: "kyushuYufuinNoMori", travelDirection: .outbound, carIndex: -100)
        XCTAssertTrue(low.wasCarIndexClamped)
        XCTAssertEqual(low.clampedCarIndex, 0)
        let high = Engine.recommend(trainKey: "kyushuYufuinNoMori", travelDirection: .outbound, carIndex: 999)
        XCTAssertTrue(high.wasCarIndexClamped)
        XCTAssertEqual(high.clampedCarIndex, 4)

        // Equidistant tie-break goes to smaller car index.
        XCTAssertEqual(Engine.nearestRecommendedCar(carIndex: 1, recommendedCars: [0, 2, 4]), 0)
        XCTAssertEqual(Engine.nearestRecommendedCar(carIndex: 3, recommendedCars: [0, 2, 4]), 2)
        XCTAssertEqual(Engine.nearestRecommendedCar(carIndex: 4, recommendedCars: [3, 5]), 3)
        XCTAssertEqual(Engine.nearestRecommendedCar(carIndex: -3, recommendedCars: []), 0)
    }

    func testUnknownTrainFallbackAndDecision2064Integration() {
        let fbOut = Engine.recommend(trainKey: "notInCatalog", travelDirection: .outbound, carIndex: 0)
        XCTAssertEqual(fbOut.matchStatus, .unknownTrainFallback)
        XCTAssertEqual(fbOut.recommendedWindowSide, .left)
        XCTAssertFalse(fbOut.wasCarIndexClamped)
        XCTAssertEqual(fbOut.scenicPriorityScore, 0)
        XCTAssertEqual(fbOut.labelKey, Spec.fallbackLabelKey)
        XCTAssertEqual(Engine.combinedSeatBonusScore(recommendation: fbOut, candidateWindowSide: .left, candidateCarIndex: 0), 0)
        XCTAssertEqual(Engine.scenicHintBridge(for: fbOut.scenicFocus), .none)

        // Combine Decision 2085 catalog bonus with Decision 2064 seat resolution for Tokaido Shinkansen.
        let fujiRec = Engine.recommend(trainKey: "n700s", travelDirection: .outbound, carIndex: 6)
        let profile = SeatEngine.layoutProfile(.init(
            layout: .expressReserved, carCount: fujiRec.realCarCount, carLengthMm: SeatSpec.highSpeedCarLengthMm,
            carWidthMm: Spec.shinkansenCarWidthMm, carGapMm: SeatSpec.defaultCarGapMm,
            isReversed: false, seatsAlignedToTravel: true
        ))
        XCTAssertEqual(profile.rightColumnLabel, fujiRec.suggestedSeatColumn)
        XCTAssertEqual(Engine.combinedSeatBonusScore(recommendation: fujiRec, candidateWindowSide: .right, candidateCarIndex: 6), 600)
        XCTAssertEqual(Engine.combinedSeatBonusScore(recommendation: fujiRec, candidateWindowSide: .right, candidateCarIndex: 4), 500)
        XCTAssertEqual(Engine.combinedSeatBonusScore(recommendation: fujiRec, candidateWindowSide: .left, candidateCarIndex: 6), 100)
        XCTAssertEqual(Engine.combinedSeatBonusScore(recommendation: fujiRec, candidateWindowSide: .left, candidateCarIndex: 4), 0)

        // Panoramic trains reward both sides while preserving deterministic tie-break on primary side.
        let asoRec = Engine.recommend(trainKey: "kyushuAsoboy", travelDirection: .outbound, carIndex: 0)
        let primaryScore = Engine.combinedSeatBonusScore(recommendation: asoRec, candidateWindowSide: .right, candidateCarIndex: 0)
        let oppositeScore = Engine.combinedSeatBonusScore(recommendation: asoRec, candidateWindowSide: .left, candidateCarIndex: 0)
        XCTAssertEqual(primaryScore, 560)
        XCTAssertEqual(oppositeScore, 540)
        XCTAssertGreaterThan(primaryScore, oppositeScore)

        // Ocean focus bridges to Decision 2064 `.ocean`; other focuses remain `.none`.
        XCTAssertEqual(Engine.scenicHintBridge(for: .ocean), .ocean)
        XCTAssertEqual(Engine.scenicHintBridge(for: .mountFuji), .none)
        XCTAssertEqual(Engine.scenicHintBridge(for: .waterfall), .none)
        XCTAssertEqual(Engine.scenicHintBridge(for: .lake), .none)
    }

    func testTrilingualBadgesAndRouteGroupQueries() {
        let fuji = Engine.recommend(trainKey: "n700s", travelDirection: .outbound, carIndex: 6)
        XCTAssertEqual(Engine.trilingualBadge(for: fuji, locale: .zhHant), "東海道新幹線 N700S・第 7 節・右窗（E 席）・E 席富士山側・新富士〜三島絕景")
        XCTAssertEqual(Engine.trilingualBadge(for: fuji, locale: .en), "Tokaido Shinkansen N700S · Car 7 · Right Window (Seat E) · Seat E Mount Fuji Side · Shin-Fuji View")
        XCTAssertEqual(Engine.trilingualBadge(for: fuji, locale: .ja), "東海道新幹線 N700S・7号車・右窓（E席）・E席富士山側・新富士〜三島絶景")

        let aso = Engine.recommend(trainKey: "kyushuAsoboy", travelDirection: .outbound, carIndex: 0)
        XCTAssertTrue(Engine.trilingualBadge(for: aso, locale: .zhHant).contains("雙側全景"))
        XCTAssertTrue(Engine.trilingualBadge(for: aso, locale: .en).contains("Panoramic Both Sides"))
        XCTAssertTrue(Engine.trilingualBadge(for: aso, locale: .ja).contains("両側パノラマ"))

        let fallback = Engine.recommend(trainKey: "unknown", travelDirection: .inbound, carIndex: 0)
        XCTAssertEqual(Engine.trilingualBadge(for: fallback, locale: .zhHant), "標準靠窗・右窗")
        XCTAssertEqual(Engine.trilingualBadge(for: fallback, locale: .en), "Standard Window · Right")
        XCTAssertEqual(Engine.trilingualBadge(for: fallback, locale: .ja), "標準窓側・右窓")

        XCTAssertEqual(Engine.entries(for: .mountFuji).map(\.trainKey), ["n700s", "odakyuRomancecarGse"])
        XCTAssertEqual(Engine.entries(for: .lake).map(\.trainKey), ["jrWest683Thunderbird"])
        XCTAssertEqual(Engine.entries(for: .waterfall).map(\.trainKey), ["kyushuYufuinNoMori"])
        XCTAssertEqual(Engine.entries(in: .kyushuHohiMain).count, 3)
    }

    // MARK: - Worked cases & decision doc word-for-word lock

    func testWorkedCasesMatchRegistryAndDecisionDocWordForWord() throws {
        XCTAssertEqual(Engine.mismatches(), [])
        XCTAssertEqual(Engine.allLines(), Spec.cases.map(\.expectedLine))

        let url = Self.root.appendingPathComponent("docs/decisions/2085.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("### 2085. "))
        var inside = false
        var docLines: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                inside.toggle()
                continue
            }
            if inside, line.count > 4, line.hasPrefix("V"), line.dropFirst(3).hasPrefix(" ") {
                docLines.append(line)
            }
        }
        XCTAssertEqual(docLines, Engine.allLines())
        for constant in Spec.pendingConstants {
            XCTAssertTrue(text.contains("`\(constant.name)`"), "the decision does not list \(constant.name)")
        }
    }

    // MARK: - Determinism, Codable & pure-integer audit

    func testDeterministicCodableAndZeroFloatSources() throws {
        XCTAssertEqual(Engine.allLines(), Engine.allLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let entriesData = try encoder.encode(Spec.entries)
        XCTAssertEqual(try JSONDecoder().decode([Map3DScenicTrainEntry].self, from: entriesData), Spec.entries)
        XCTAssertEqual(try encoder.encode(Spec.entries), entriesData)

        let casesData = try encoder.encode(Spec.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DScenicCatalogCase].self, from: casesData), Spec.cases)
        let rec = Engine.recommend(trainKey: "kyushu883", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: true)
        XCTAssertEqual(try JSONDecoder().decode(Map3DScenicWindowRecommendation.self, from: encoder.encode(rec)), rec)

        // Pure integer audit: neither Swift spec nor Swift engine uses Float/Double.
        let floatPattern = try NSRegularExpression(pattern: #"\b(Float|Double)\b|\d\.\d"#)
        let stringPattern = try NSRegularExpression(pattern: #""[^"]*""#)
        for file in ["Map3DScenicWindowCatalogSpec.swift", "Map3DScenicWindowCatalogEngine.swift"] {
            let source = try String(
                contentsOf: Self.root.appendingPathComponent("Sources/GamePresentation/\(file)"),
                encoding: .utf8
            )
            let noComments = source.components(separatedBy: "\n").map { line in
                if let range = line.range(of: "//") { return String(line[..<range.lowerBound]) }
                return line
            }.joined(separator: "\n")
            let stripped = stringPattern.stringByReplacingMatches(
                in: noComments,
                range: NSRange(location: 0, length: (noComments as NSString).length),
                withTemplate: ""
            )
            let hit = floatPattern.firstMatch(
                in: stripped,
                range: NSRange(location: 0, length: (stripped as NSString).length)
            )
            XCTAssertNil(hit, "\(file) must not use Float or Double")
        }
    }
}
