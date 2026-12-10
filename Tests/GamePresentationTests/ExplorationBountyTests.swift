import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1098 (REF-EXPLORATION-BOUNTY): verifies catalog integrity,
/// region prioritization, and deterministic live progress evaluation for
/// scenic rail exploration missions.
final class ExplorationBountyTests: XCTestCase {
    // MARK: - Helpers

    private func makeAnchor(latitude: Double, longitude: Double) throws -> GeoAnchor {
        try XCTUnwrap(GeoAnchor(
            latitude: Int64((latitude * 10_000_000).rounded()),
            longitude: Int64((longitude * 10_000_000).rounded())
        ))
    }

    private func makeWorld(anchor: GeoAnchor? = nil) throws -> GameWorld {
        if let anchor {
            return GameWorld.newGame(anchor: anchor)
        }
        let bounds = try WorldBounds(width: 16_384 * 64, height: 16_384 * 64)
        return GameWorld(bounds: bounds, economy: GameEconomy(balance: 1_000_000_000_000))
    }

    private func makeStamp(
        key: String,
        chinese: String,
        english: String? = nil,
        system: String = "tra_sched"
    ) -> StationStamp {
        StationStamp(
            key: key,
            chinese: chinese,
            english: english,
            system: system,
            earned: Date(timeIntervalSince1970: 1_795_000_000)
        )
    }

    // MARK: - Catalog Integrity

    func testCatalogIntegrityAndTrilingualCopy() {
        let catalog = ExplorationBounty.catalog
        XCTAssertGreaterThanOrEqual(catalog.count, 10)

        // Every mission ID is unique.
        let ids = catalog.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "Mission IDs must be unique")

        // Every region has at least one curated mission.
        for region in ExplorationBountyRegion.allCases {
            XCTAssertTrue(
                catalog.contains { $0.region == region },
                "Missing missions for region \(region.rawValue)"
            )
            for lang in DisplayLanguage.allCases {
                XCTAssertFalse(region.title(in: lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }

        let bannedTerms = [
            "舊版", "old website", "earlier version", "legacy site",
            "賞金", "bounty", "gps", "參考專案", "伺服器", "錄製",
        ]

        for mission in catalog {
            XCTAssertGreaterThan(mission.targetCount, 0, "Mission \(mission.id) must have target > 0")
            XCTAssertFalse(mission.symbolName.isEmpty, "Mission \(mission.id) needs an SF Symbol")

            if case .stations(let stops, let target) = mission.requirement {
                XCTAssertGreaterThanOrEqual(stops.count, target, "Mission \(mission.id) must have at least target stops")
                let stopKeys = stops.map(\.key)
                XCTAssertEqual(Set(stopKeys).count, stopKeys.count, "Duplicate stop keys in \(mission.id)")
                for stop in stops {
                    XCTAssertFalse(stop.key.isEmpty, "Empty canonical key in \(mission.id)")
                    XCTAssertFalse(stop.aliases.isEmpty, "Empty aliases in \(mission.id)")
                    for lang in DisplayLanguage.allCases {
                        XCTAssertFalse(stop.name(in: lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }

            let emptyProgress = ExplorationBounty.evaluate(mission, world: nil, stamps: [])
            XCTAssertEqual(emptyProgress.completedCount, 0)
            XCTAssertFalse(emptyProgress.isCompleted)

            for lang in DisplayLanguage.allCases {
                let title = mission.title(in: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                let desc = mission.description(in: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                let hint = emptyProgress.nextHint(in: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                XCTAssertFalse(title.isEmpty, "Empty title for \(mission.id) in \(lang)")
                XCTAssertFalse(desc.isEmpty, "Empty description for \(mission.id) in \(lang)")
                XCTAssertFalse(hint.isEmpty, "Empty hint for \(mission.id) in \(lang)")

                let combined = "\(title) \(desc) \(hint)".lowercased()
                for banned in bannedTerms {
                    XCTAssertFalse(
                        combined.contains(banned),
                        "Banned term '\(banned)' found in mission \(mission.id) (\(lang)): \(combined)"
                    )
                }
            }
        }

        // Static UI copy is non-empty and clean in all three languages.
        for lang in DisplayLanguage.allCases {
            XCTAssertFalse(ExplorationBounty.sectionTitle(in: lang).isEmpty)
            XCTAssertFalse(ExplorationBounty.summary(completed: 2, total: catalog.count, in: lang).isEmpty)
            XCTAssertFalse(ExplorationBounty.otherRegionsToggle(expanded: false, count: 4, in: lang).isEmpty)
            XCTAssertFalse(ExplorationBounty.otherRegionsToggle(expanded: true, count: 4, in: lang).isEmpty)
            XCTAssertFalse(ExplorationBounty.completedLabel(in: lang).isEmpty)
        }
    }

    func testAllCuratedStopsMatchBundledRealRailways() throws {
        let loaded = RealRailways.load(
            overseas: OverseasMaps.open,
            pack: HongKongRailwaysTests.pack
        ) { name, ext in
            try BundledRealData.file(name, ext)
        }
        let railways = try XCTUnwrap(loaded.railways)
        let knownKeys = Set(railways.stations.map { RealRailways.stationKey($0.chinese) })

        for mission in ExplorationBounty.catalog {
            guard case .stations(let stops, _) = mission.requirement else { continue }
            for stop in stops {
                XCTAssertTrue(
                    knownKeys.contains(stop.key),
                    "Curated stop '\(stop.nameZH)' (key: '\(stop.key)') in \(mission.id) not found in bundled real railways"
                )
            }
        }
    }

    // MARK: - Region Prioritization

    func testRegionPrioritizationAcrossAllMapsAndBlankMap() throws {
        let cases: [(name: String, anchor: GeoAnchor?, expectedFirst: ExplorationBountyRegion, expectedSecond: ExplorationBountyRegion)] = [
            ("Taiwan", try makeAnchor(latitude: 25.0478, longitude: 121.5170), .taiwan, .universal),
            ("Hong Kong", try makeAnchor(latitude: 22.2850, longitude: 114.1580), .hongKong, .universal),
            ("Kyushu", try makeAnchor(latitude: 33.5900, longitude: 130.4207), .kyushu, .universal),
            ("Kansai", try makeAnchor(latitude: 34.7034, longitude: 135.4976), .kansai, .universal),
            ("Rovaniemi", try makeAnchor(latitude: 66.4979, longitude: 25.7061), .rovaniemi, .universal),
            ("Blank Map", nil, .universal, .taiwan),
        ]

        for testCase in cases {
            let world = try makeWorld(anchor: testCase.anchor)
            let regionOrder = ExplorationBounty.prioritizedRegions(for: world)
            XCTAssertEqual(regionOrder.first, testCase.expectedFirst, "\(testCase.name) first region")
            XCTAssertEqual(regionOrder.dropFirst().first, testCase.expectedSecond, "\(testCase.name) second region")
            XCTAssertEqual(Set(regionOrder), Set(ExplorationBountyRegion.allCases), "\(testCase.name) includes all regions")

            let ordered = ExplorationBounty.orderedMissions(for: world)
            XCTAssertEqual(ordered.first?.region, testCase.expectedFirst, "\(testCase.name) first mission region")
            XCTAssertEqual(ordered.count, ExplorationBounty.catalog.count)

            let evaluated = ExplorationBounty.evaluate(world: world)
            let split = ExplorationBounty.partition(evaluated, world: world)
            if testCase.anchor == nil {
                XCTAssertTrue(split.featured.allSatisfy { $0.mission.region == .universal }, "Blank map features universal missions")
            } else {
                XCTAssertTrue(
                    split.featured.contains { $0.mission.region == testCase.expectedFirst }
                        && split.featured.contains { $0.mission.region == .universal },
                    "\(testCase.name) features active region + universal"
                )
            }
            XCTAssertEqual(split.featured.count + split.otherRegions.count, evaluated.count)
        }
    }

    func testRegionInferenceFromStampsWhenNoActiveWorld() {
        let kyushuStamps = [
            makeStamp(key: "博多", chinese: "博多", english: "Hakata", system: "fksubway"),
            makeStamp(key: "武雄溫泉", chinese: "武雄溫泉", english: "Takeo-Onsen", system: "kyushushinkansen"),
            makeStamp(key: "台北", chinese: "臺北", english: "Taipei", system: "tra_sched"),
        ]
        XCTAssertEqual(ExplorationBountyRegion.inferFromStamps(kyushuStamps), .kyushu)
        XCTAssertEqual(ExplorationBounty.prioritizedRegions(for: nil, stamps: kyushuStamps).first, .kyushu)

        let hkStamps = [
            makeStamp(key: "香港", chinese: "香港", english: "Hong Kong", system: "hkmtr"),
        ]
        XCTAssertEqual(ExplorationBountyRegion.inferFromStamps(hkStamps), .hongKong)

        let fiStamps = [
            makeStamp(key: "羅瓦涅米", chinese: "羅瓦涅米", english: "Rovaniemi", system: "vr"),
        ]
        XCTAssertEqual(ExplorationBountyRegion.inferFromStamps(fiStamps), .rovaniemi)

        // Decision 1278: Kansai's stamps are Kansai's, not Kyushu's.
        let kansaiStamps = [
            makeStamp(key: "梅田", chinese: "梅田", english: "Umeda", system: "osakametro"),
            makeStamp(key: "京都", chinese: "京都", english: "Kyoto", system: "jrwest"),
        ]
        XCTAssertEqual(ExplorationBountyRegion.inferFromStamps(kansaiStamps), .kansai)
        XCTAssertNil(ExplorationBountyRegion.inferFromStamps([]))
    }

    // MARK: - Live Progress & Completion Evaluation

    func testStationMissionProgressFromWorldAndStampsCombinedAndDeduplicated() throws {
        var world = try makeWorld(anchor: try makeAnchor(latitude: 25.0600, longitude: 121.8200))
        let ruifang = try world.buildStation(named: "瑞芳", at: PlanPoint(x: 64 * 100, y: 64 * 100))
        let houtong = try world.buildStation(named: "猴硐", at: PlanPoint(x: 64 * 140, y: 64 * 100))
        let shifen = try world.buildStation(named: "十分", at: PlanPoint(x: 64 * 180, y: 64 * 100))
        let pingxi = try world.buildStation(named: "平溪", at: PlanPoint(x: 64 * 220, y: 64 * 100))
        // Closed station should NOT count even if placed on a line.
        try world.setStationOperationMode(pingxi.id, to: .closed)
        // Passenger line links Ruifang -> Houtong -> Shifen (plus closed Pingxi).
        _ = try world.createLine(named: "平溪線", stops: [ruifang.id, houtong.id, shifen.id, pingxi.id])

        // Stamp for Houtong (already served in world — must not double-count!) + Jingtong (not yet in world).
        let stamps = [
            makeStamp(key: "猴硐", chinese: "猴硐", english: "Houtong", system: "tra_sched"),
            makeStamp(key: "菁桐", chinese: "菁桐", english: "Jingtong", system: "tra_sched"),
        ]

        let mission = try XCTUnwrap(ExplorationBounty.catalog.first { $0.id == "tw-pingxi-branch" })

        // World only: 3 active served stops (Ruifang, Houtong, Shifen) — Pingxi is closed.
        let worldOnly = ExplorationBounty.evaluate(mission, world: world, stamps: [])
        XCTAssertEqual(worldOnly.completedCount, 3)
        XCTAssertEqual(worldOnly.targetCount, 4)
        XCTAssertEqual(worldOnly.fraction, 0.75, accuracy: 1e-9)
        XCTAssertFalse(worldOnly.isCompleted)
        XCTAssertEqual(worldOnly.counterText, "3/4")
        XCTAssertTrue(worldOnly.nextHint(in: .traditionalChinese).contains("平溪"))
        XCTAssertTrue(worldOnly.nextHint(in: .english).contains("Pingxi"))

        // Combined world + stamps: Ruifang, Houtong (deduped), Shifen, Jingtong = 4/4 -> Complete!
        let combined = ExplorationBounty.evaluate(mission, world: world, stamps: stamps)
        XCTAssertEqual(combined.completedCount, 4)
        XCTAssertEqual(combined.clampedCount, 4)
        XCTAssertEqual(combined.fraction, 1.0, accuracy: 1e-9)
        XCTAssertTrue(combined.isCompleted)
        XCTAssertTrue(combined.nextHint(in: .traditionalChinese).contains("已完成"))
        XCTAssertTrue(combined.nextHint(in: .english).contains("complete"))
        XCTAssertTrue(combined.nextHint(in: .japanese).contains("達成"))
    }

    func testStationMissionMatchesEnglishAndVariantStationNames() throws {
        var world = try makeWorld(anchor: try makeAnchor(latitude: 66.4979, longitude: 25.7061))
        let s1 = try world.buildStation(named: "Rovaniemi", at: PlanPoint(x: 64 * 100, y: 64 * 100))
        let s2 = try world.buildStation(named: "Muurola", at: PlanPoint(x: 64 * 150, y: 64 * 100))
        let s3 = try world.buildStation(named: "Kemijärvi", at: PlanPoint(x: 64 * 200, y: 64 * 100))
        _ = try world.createLine(named: "Arctic Express", stops: [s1.id, s2.id, s3.id])

        let mission = try XCTUnwrap(ExplorationBounty.catalog.first { $0.id == "fi-arctic-snowline" })
        let progress = ExplorationBounty.evaluate(mission, world: world, stamps: [])
        XCTAssertEqual(progress.completedCount, 3)
        XCTAssertTrue(progress.isCompleted)
        XCTAssertEqual(progress.fraction, 1.0, accuracy: 1e-9)
    }

    func testFreightLinesAndDepotsDoNotCountTowardPassengerExplorationMissions() throws {
        var world = GameWorld.newGame()
        let s1 = try world.buildStation(named: "甲站", at: PlanPoint(x: 64 * 100, y: 64 * 100))
        let s2 = try world.buildStation(named: "乙站", at: PlanPoint(x: 64 * 200, y: 64 * 100))
        let s3 = try world.buildStation(named: "丙站", at: PlanPoint(x: 64 * 300, y: 64 * 100))
        let depot = try world.buildStation(named: "瑞芳", at: PlanPoint(x: 64 * 400, y: 64 * 100))
        try world.setStationDepot(depot.id, to: true)
        let freightLine = try world.createLine(named: "貨運線", stops: [s1.id, s2.id, s3.id])
        try world.setLineFreight(freightLine.id, to: true)
        let train = try world.purchaseTrain(named: "貨列 1")
        try world.assignTrain(train.id, to: freightLine.id)

        let branch = try XCTUnwrap(ExplorationBounty.catalog.first { $0.id == "uni-branch-dispatch" })
        let served = try XCTUnwrap(ExplorationBounty.catalog.first { $0.id == "uni-network-stations" })
        let lines = try XCTUnwrap(ExplorationBounty.catalog.first { $0.id == "uni-multi-line-network" })
        let pingxi = try XCTUnwrap(ExplorationBounty.catalog.first { $0.id == "tw-pingxi-branch" })

        XCTAssertEqual(ExplorationBounty.evaluate(branch, world: world).completedCount, 0)
        XCTAssertEqual(ExplorationBounty.evaluate(served, world: world).completedCount, 0)
        XCTAssertEqual(ExplorationBounty.evaluate(lines, world: world).completedCount, 0)
        XCTAssertEqual(ExplorationBounty.evaluate(pingxi, world: world).completedCount, 0)
    }

    func testUniversalNetworkAndStampMilestonesEvaluateLiveWorldAndStamps() throws {
        var world = try makeWorld()
        var stations: [Station] = []
        for idx in 1...8 {
            let station = try world.buildStation(
                named: "車站 \(idx)",
                at: PlanPoint(x: Int64(64 * (100 + idx * 40)), y: 64 * 100)
            )
            stations.append(station)
        }

        // Line 1: 4 stops (stations 1..4) with train -> satisfies branchLineStops (3+)!
        let line1 = try world.createLine(named: "山線支線", stops: [stations[0].id, stations[1].id, stations[2].id, stations[3].id])
        let t1 = try world.purchaseTrain(named: "列車 1")
        try world.assignTrain(t1.id, to: line1.id)

        // Line 2: 3 stops sharing stations[0] -> creates an interchange hub!
        let line2 = try world.createLine(named: "海線幹線", stops: [stations[0].id, stations[4].id, stations[5].id])
        let t2 = try world.purchaseTrain(named: "列車 2")
        try world.assignTrain(t2.id, to: line2.id)

        // Line 3: 3 stops covering stations[6] and stations[7] -> 3 active lines, 8 served stations!
        let line3 = try world.createLine(named: "郊區環線", stops: [stations[5].id, stations[6].id, stations[7].id])
        let t3 = try world.purchaseTrain(named: "列車 3")
        try world.assignTrain(t3.id, to: line3.id)

        let stamps = (1...8).map { i in
            makeStamp(key: "s\(i)", chinese: "名站\(i)", english: "Station \(i)", system: "tra_sched")
        }

        let results = Dictionary(
            uniqueKeysWithValues: ExplorationBounty.evaluate(world: world, stamps: stamps).map { ($0.id, $0) }
        )

        XCTAssertEqual(results["uni-branch-dispatch"]?.isCompleted, true)
        XCTAssertEqual(results["uni-interchange-hub"]?.isCompleted, true)
        XCTAssertEqual(results["uni-interchange-hub"]?.completedCount, 2, "stations[0] and stations[5] each have 2 lines")
        XCTAssertEqual(results["uni-multi-line-network"]?.isCompleted, true)
        XCTAssertEqual(results["uni-multi-line-network"]?.completedCount, 3)
        XCTAssertEqual(results["uni-network-stations"]?.isCompleted, true)
        XCTAssertEqual(results["uni-network-stations"]?.completedCount, 8)
        XCTAssertEqual(results["uni-passport-voyager"]?.isCompleted, true)
        XCTAssertEqual(results["uni-passport-voyager"]?.completedCount, 8)
    }
}
