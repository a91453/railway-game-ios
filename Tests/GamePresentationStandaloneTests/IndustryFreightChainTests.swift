@testable import GamePresentation
import XCTest

/// Decision 2263: ``IndustryFreightChainSpec`` and ``IndustryFreightChainEngine``.
/// Android has the same sixteen standard cases, the same 10,000 random
/// SplitMix64 questions with identical batch checksums, and source-sync locks in
/// `IndustryFreightChainEngineTest.kt`.
final class IndustryFreightChainTests: XCTestCase {
    private typealias Spec = IndustryFreightChainSpec
    private typealias Engine = IndustryFreightChainEngine

    // MARK: - Catalogue Integrity

    func testActiveRegionsAndNodeKinds() {
        XCTAssertEqual(
            IndustryFreightRegion.allCases.map(\.rawValue),
            ["tw", "hk", "jp-kyushu", "jp-kansai", "fi-rovaniemi"]
        )
        XCTAssertEqual(
            IndustryFreightNodeKind.allCases.map(\.rawValue),
            ["port", "agriculture", "industrial", "warehouse", "forestry"]
        )
        for region in IndustryFreightRegion.allCases {
            XCTAssertFalse(region.titleZH.isEmpty)
            XCTAssertFalse(region.titleEN.isEmpty)
            XCTAssertFalse(region.titleJA.isEmpty)
        }
        for nodeKind in IndustryFreightNodeKind.allCases {
            XCTAssertFalse(nodeKind.titleZH.isEmpty)
            XCTAssertFalse(nodeKind.titleEN.isEmpty)
            XCTAssertFalse(nodeKind.titleJA.isEmpty)
        }
    }

    func testRecipesCoverAllRegionsAndNodeKinds() {
        XCTAssertEqual(Spec.recipes.count, 8)
        XCTAssertEqual(Set(Spec.recipes.map(\.id)).count, Spec.recipes.count)

        let coveredRegions = Set(Spec.recipes.compactMap(\.region))
        XCTAssertEqual(coveredRegions, Set(IndustryFreightRegion.allCases))

        var coveredNodes: Set<IndustryFreightNodeKind> = []
        for recipe in Spec.recipes {
            XCTAssertGreaterThanOrEqual(recipe.stages.count, 2, recipe.id)
            XCTAssertEqual(recipe.stages.map(\.stageIndex), Array(0..<recipe.stages.count), recipe.id)
            XCTAssertTrue((0...Spec.permilleScale).contains(recipe.chainCompletionBonusPermille), recipe.id)
            XCTAssertFalse(recipe.titleZH.isEmpty, recipe.id)
            XCTAssertFalse(recipe.titleEN.isEmpty, recipe.id)
            XCTAssertFalse(recipe.titleJA.isEmpty, recipe.id)
            for stage in recipe.stages {
                coveredNodes.insert(stage.fromNodeKind)
                coveredNodes.insert(stage.toNodeKind)
                XCTAssertTrue((1...Spec.permilleScale).contains(stage.yieldPermille), recipe.id)
                XCTAssertGreaterThan(stage.baseValuePerTon, 0, recipe.id)
            }
            for index in 1..<recipe.stages.count {
                XCTAssertEqual(
                    recipe.stages[index - 1].outputCommodity,
                    recipe.stages[index].inputCommodity,
                    "\(recipe.id) stage \(index) commodity continuity"
                )
            }
        }
        XCTAssertEqual(coveredNodes, Set(IndustryFreightNodeKind.allCases))
    }

    func testChaptersAreWellFormedAcrossAllFiveRegions() {
        XCTAssertEqual(Spec.chapters.count, 15)
        XCTAssertEqual(Set(Spec.chapters.map(\.id)).count, Spec.chapters.count)
        let recipeIDs = Set(Spec.recipes.map(\.id))
        let chapterIDs = Set(Spec.chapters.map(\.id))

        for region in IndustryFreightRegion.allCases {
            let regional = Spec.chapters.filter { $0.region == region }
            XCTAssertEqual(regional.count, 3, region.rawValue)
            XCTAssertEqual(regional.map(\.chapterOrder), [1, 2, 3], region.rawValue)
            XCTAssertNil(regional[0].prerequisiteChapterID)
            XCTAssertEqual(regional[0].requiredRegionPoints, 0)
            XCTAssertEqual(regional[1].prerequisiteChapterID, regional[0].id)
            XCTAssertEqual(regional[2].prerequisiteChapterID, regional[1].id)
        }

        for chapter in Spec.chapters {
            XCTAssertTrue(recipeIDs.contains(chapter.recipeID), chapter.id)
            if let prereq = chapter.prerequisiteChapterID {
                XCTAssertTrue(chapterIDs.contains(prereq), chapter.id)
                XCTAssertNotNil(chapter.minimumPrerequisiteGrade, chapter.id)
            }
            XCTAssertGreaterThan(chapter.targetFinalTons, 0, chapter.id)
            XCTAssertGreaterThan(chapter.deadlineDays, 0, chapter.id)
            XCTAssertGreaterThan(chapter.baseRewardCredits, 0, chapter.id)
            XCTAssertFalse(chapter.titleZH.isEmpty, chapter.id)
            XCTAssertFalse(chapter.titleEN.isEmpty, chapter.id)
            XCTAssertFalse(chapter.titleJA.isEmpty, chapter.id)
        }
    }

    // MARK: - FNV-1a 64-bit Reference Vectors & 16 Standard Cases

    func testFnv1a64StandardVectors() {
        XCTAssertEqual(Spec.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Spec.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Spec.fnv1a64("foobar"), 0x8594_4171_f739_67e8)
    }

    func testAllSixteenCrossPlatformStandardCases() {
        XCTAssertEqual(
            Spec.cases.map(\.id),
            (1...16).map { $0 < 10 ? "C0\($0)" : "C\($0)" }
        )
        for worked in Spec.cases {
            let actual = Engine.answer(worked)
            XCTAssertEqual(actual, worked.expected, worked.id)
            XCTAssertEqual(Spec.fnv1a64(actual), worked.digest, worked.id)
        }
    }

    // MARK: - Supply / Demand, Mass Conservation & Transfer Bonus Boundaries

    func testStageTransferBonusBoundariesAndAntiExploit() {
        let portHubStage = IndustryFreightStageSpec(
            stageIndex: 0, fromNodeKind: .warehouse, toNodeKind: .port,
            inputCommodity: .exportContainers, outputCommodity: .exportContainers,
            yieldPermille: 1_000, baseValuePerTon: 200, requiresTransferHub: true
        )
        // Zero delivered tons yields zero bonus/penalty regardless of hops.
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 0, hops: 2, usesDedicatedTransferHub: true, congestionPermille: 0
            ),
            0
        )
        // Dedicated hub + 1 hop + port = 120 + 0 + 80 = 200.
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 100, hops: 1, usesDedicatedTransferHub: true, congestionPermille: 850
            ),
            200
        )
        // Dedicated hub + 2 hops + port = 120 + 40 + 80 = 240 (capped <= 250).
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 100, hops: 2, usesDedicatedTransferHub: true, congestionPermille: 850
            ),
            240
        )
        // 3 hops adds no more bonus beyond maxBonusExtraHops (1 extra hop), no excess penalty yet.
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 100, hops: 3, usesDedicatedTransferHub: true, congestionPermille: 0
            ),
            240
        )
        // Linear congestion attenuation: at 925 permille (midpoint of 850..1000), 240 -> 120.
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 100, hops: 2, usesDedicatedTransferHub: true, congestionPermille: 925
            ),
            120
        )
        // Congestion >= 1000 cuts positive bonus to 0.
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 100, hops: 2, usesDedicatedTransferHub: true, congestionPermille: 1_000
            ),
            0
        )
        // Excess hops (> 3) subtract 50 permille per hop, floored at -150.
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 100, hops: 4, usesDedicatedTransferHub: true, congestionPermille: 1_000
            ),
            -50
        )
        XCTAssertEqual(
            Engine.stageTransferBonusPermille(
                stage: portHubStage, deliveredTons: 100, hops: 10, usesDedicatedTransferHub: true, congestionPermille: 1_000
            ),
            -150
        )
    }

    func testBottleneckThresholdExactBoundaries() {
        let recipe = Spec.recipe(id: "tw:recipe:agri-cold-chain")!

        // Upstream starvation: 800 permille is clean; 799 is warning; 500 is warning; 499 is critical.
        let at800 = Engine.evaluateChain(recipe: recipe, observations: [
            IndustryFreightStageObservation(stageIndex: 0, sourceSupplyTons: 800, transportCapacityTons: 1_000, destinationDemandTons: 1_000),
            IndustryFreightStageObservation(stageIndex: 1, sourceSupplyTons: 0, transportCapacityTons: 1_000, destinationDemandTons: 600),
        ])
        XCTAssertFalse(at800.stages[0].alerts.contains { $0.kind == .upstreamStarvation })

        let at799 = Engine.evaluateChain(recipe: recipe, observations: [
            IndustryFreightStageObservation(stageIndex: 0, sourceSupplyTons: 799, transportCapacityTons: 1_000, destinationDemandTons: 1_000),
            IndustryFreightStageObservation(stageIndex: 1, sourceSupplyTons: 0, transportCapacityTons: 1_000, destinationDemandTons: 600),
        ])
        XCTAssertEqual(at799.stages[0].alerts.first { $0.kind == .upstreamStarvation }?.severity, .warning)

        let at499 = Engine.evaluateChain(recipe: recipe, observations: [
            IndustryFreightStageObservation(stageIndex: 0, sourceSupplyTons: 499, transportCapacityTons: 1_000, destinationDemandTons: 1_000),
            IndustryFreightStageObservation(stageIndex: 1, sourceSupplyTons: 0, transportCapacityTons: 1_000, destinationDemandTons: 600),
        ])
        XCTAssertEqual(at499.stages[0].alerts.first { $0.kind == .upstreamStarvation }?.severity, .critical)

        // Capacity shortfall: 850 clean, 849 warning, 499 critical.
        let cap850 = Engine.evaluateChain(recipe: recipe, observations: [
            IndustryFreightStageObservation(stageIndex: 0, sourceSupplyTons: 1_000, transportCapacityTons: 850, destinationDemandTons: 850),
            IndustryFreightStageObservation(stageIndex: 1, sourceSupplyTons: 0, transportCapacityTons: 800, destinationDemandTons: 700),
        ])
        XCTAssertFalse(cap850.stages[0].alerts.contains { $0.kind == .capacityShortfall })

        let cap849 = Engine.evaluateChain(recipe: recipe, observations: [
            IndustryFreightStageObservation(stageIndex: 0, sourceSupplyTons: 1_000, transportCapacityTons: 849, destinationDemandTons: 849),
            IndustryFreightStageObservation(stageIndex: 1, sourceSupplyTons: 0, transportCapacityTons: 800, destinationDemandTons: 700),
        ])
        XCTAssertEqual(cap849.stages[0].alerts.first { $0.kind == .capacityShortfall }?.severity, .warning)

        let cap499 = Engine.evaluateChain(recipe: recipe, observations: [
            IndustryFreightStageObservation(stageIndex: 0, sourceSupplyTons: 1_000, transportCapacityTons: 499, destinationDemandTons: 499),
            IndustryFreightStageObservation(stageIndex: 1, sourceSupplyTons: 0, transportCapacityTons: 800, destinationDemandTons: 400),
        ])
        XCTAssertEqual(cap499.stages[0].alerts.first { $0.kind == .capacityShortfall }?.severity, .critical)
    }

    // MARK: - Contract Grading S/A/B/C & Overdue Boundaries

    func testContractGradeExactBoundaries() {
        // S requires >= 250 early, 0 critical, <= 1 warning, unbroken chain.
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 250, criticalCount: 0, warningCount: 1, isChainUnbroken: true), .s)
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 249, criticalCount: 0, warningCount: 0, isChainUnbroken: true), .a)
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 300, criticalCount: 0, warningCount: 2, isChainUnbroken: true), .a)
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 300, criticalCount: 0, warningCount: 0, isChainUnbroken: false), .a)

        // A requires >= 150 early and 0 critical.
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 150, criticalCount: 0, warningCount: 5, isChainUnbroken: false), .a)
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 149, criticalCount: 0, warningCount: 0, isChainUnbroken: true), .b)
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 300, criticalCount: 1, warningCount: 0, isChainUnbroken: true), .b)

        // B requires >= 50 early and <= 1 critical.
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 50, criticalCount: 1, warningCount: 4, isChainUnbroken: false), .b)
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 49, criticalCount: 0, warningCount: 0, isChainUnbroken: true), .c)
        XCTAssertEqual(Engine.contractGrade(earlyMarginPermille: 400, criticalCount: 2, warningCount: 0, isChainUnbroken: true), .c)
    }

    func testLateDeliveryAfterDeadlineFailsWithOvertimeMetric() {
        let late = Engine.evaluateContract(IndustryFreightContractInput(
            chapterID: "hk:chapter:1",
            elapsedDays: 20, // deadline is 18
            deliveredFinalTonsSoFar: 600,
            stageObservations: [
                IndustryFreightStageObservation(stageIndex: 0, sourceSupplyTons: 100, transportCapacityTons: 100, destinationDemandTons: 100),
                IndustryFreightStageObservation(stageIndex: 1, sourceSupplyTons: 0, transportCapacityTons: 100, destinationDemandTons: 90),
            ]
        ))
        XCTAssertEqual(late?.status, .overdueFailed)
        XCTAssertEqual(late?.grade, .unmet)
        XCTAssertEqual(late?.contractRewardCredits, 0)
        let deadlineAlert = late?.alerts.first { $0.kind == .deadlineRisk }
        XCTAssertEqual(deadlineAlert?.severity, .critical)
        XCTAssertEqual(deadlineAlert?.metricPermille, 111) // (20 - 18) * 1000 / 18 = 111
        XCTAssertEqual(deadlineAlert?.shortfallTons, 0)
    }

    func testUnknownChapterReturnsNilAndFormattedInvalidAnswer() {
        let unknown = IndustryFreightContractInput(chapterID: "unknown:chapter:99", elapsedDays: 5, stageObservations: [])
        XCTAssertNil(Engine.evaluateContract(unknown))
        let badCase = IndustryFreightStandardCase(
            id: "BAD", chapterID: "unknown:chapter:99", elapsedDays: 5, stageObservations: [], expected: "", digest: 0
        )
        XCTAssertEqual(Engine.answer(badCase), "BAD invalid-chapter=unknown:chapter:99")
    }

    // MARK: - Campaign Unlock, Merge Algebraic Laws & Rank Thresholds

    func testRecordMergeCommutativeAssociativeIdempotentAndUTF8Ordered() {
        let a = [
            IndustryFreightCampaignRecord(chapterID: "zz:\u{FF5E}", bestGrade: .b, bestElapsedDays: 18, bestDeliveredTons: 500),
            IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .c, bestElapsedDays: 19, bestDeliveredTons: 600),
            IndustryFreightCampaignRecord(chapterID: "", bestGrade: .s, bestElapsedDays: 1, bestDeliveredTons: 999),
        ]
        let b = [
            IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .a, bestElapsedDays: 15, bestDeliveredTons: 650),
            IndustryFreightCampaignRecord(chapterID: "zz:\u{1F600}", bestGrade: .unmet, bestElapsedDays: 5, bestDeliveredTons: 100),
        ]
        let c = [
            IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .unmet, bestElapsedDays: 2, bestDeliveredTons: 800),
            IndustryFreightCampaignRecord(chapterID: "hk:chapter:1", bestGrade: .s, bestElapsedDays: 10, bestDeliveredTons: 550),
        ]

        // Commutative
        XCTAssertEqual(Engine.mergeRecords(a, b), Engine.mergeRecords(b, a))
        // Associative
        XCTAssertEqual(Engine.mergeRecords(Engine.mergeRecords(a, b), c), Engine.mergeRecords(a, Engine.mergeRecords(b, c)))
        // Idempotent
        let ab = Engine.mergeRecords(a, b)
        XCTAssertEqual(Engine.mergeRecords(ab, ab), ab)
        // UTF-8 byte order puts U+FF5E (0xEF...) before U+1F600 (0xF0...), unlike UTF-16.
        let mergedAll = Engine.mergeRecords(ab, c)
        XCTAssertEqual(mergedAll.map(\.chapterID), ["hk:chapter:1", "tw:chapter:1", "zz:\u{FF5E}", "zz:\u{1F600}"])
        // Passing elapsed days (15) is NOT overwritten by a faster unmet/failed attempt (2 days).
        let tw1 = mergedAll.first { $0.chapterID == "tw:chapter:1" }
        XCTAssertEqual(tw1?.bestGrade, .a)
        XCTAssertEqual(tw1?.bestElapsedDays, 15)
        XCTAssertEqual(tw1?.bestDeliveredTons, 800)
    }

    func testCampaignRankThresholdsAndSingleRegionFiltering() {
        let expectedRanks: [(Int64, IndustryFreightCampaignRank)] = [
            (-10, .apprentice), (0, .apprentice), (149, .apprentice),
            (150, .dispatcher), (399, .dispatcher),
            (400, .corridorDirector), (699, .corridorDirector),
            (700, .regionalMaster), (949, .regionalMaster),
            (950, .grandLogistics), (1_000, .grandLogistics),
        ]
        for (permille, rank) in expectedRanks {
            XCTAssertEqual(Engine.campaignRank(pointsPermille: permille), rank, "\(permille)")
        }

        // Single-region view isolates Taiwan cleanly without requiring other maps.
        let single = Engine.evaluateCampaign(
            records: [
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .s, bestElapsedDays: 12, bestDeliveredTons: 700),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:2", bestGrade: .s, bestElapsedDays: 14, bestDeliveredTons: 950),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:3", bestGrade: .s, bestElapsedDays: 18, bestDeliveredTons: 1_500),
            ],
            activeRegions: [.taiwan]
        )
        XCTAssertEqual(single.regions.count, 1)
        XCTAssertEqual(single.totalChapters, 3)
        XCTAssertEqual(single.completedChapters, 3)
        XCTAssertEqual(single.earnedPoints, 12)
        XCTAssertEqual(single.maxPoints, 12)
        XCTAssertEqual(single.pointsPermille, 1_000)
        XCTAssertEqual(single.rank, .grandLogistics)
        XCTAssertNil(single.recommendedChapterID)
    }

    // MARK: - 10,000 Random SplitMix64 Cross-Platform Parity & Conservation Stress Test

    func testTenThousandRandomQuestionsMatchPinnedChecksumsAndConserveMass() {
        var rng = SplitMix64(state: 2_263)
        let chapters = Spec.chapters
        let grades = IndustryFreightContractGrade.allCases
        let regions = IndustryFreightRegion.allCases

        var actualDigests: [String] = []
        for _ in 0..<10 {
            var block = ""
            for _ in 0..<1_000 {
                let chapter = chapters[Int(rng.next(bound: chapters.count))]
                let recipe = Spec.recipe(id: chapter.recipeID)!
                let elapsed = rng.next(bound: 40) - 3
                let priorTons = rng.next(bound: 800) - 50
                let obsCount = Int(rng.next(bound: recipe.stages.count + 2))
                var stageObs: [IndustryFreightStageObservation] = []
                for _ in 0..<obsCount {
                    stageObs.append(IndustryFreightStageObservation(
                        stageIndex: Int(rng.next(bound: recipe.stages.count)),
                        sourceSupplyTons: rng.next(bound: 2_200) - 100,
                        transportCapacityTons: rng.next(bound: 2_200) - 100,
                        destinationDemandTons: rng.next(bound: 2_000) - 50,
                        destinationStockTons: rng.next(bound: 1_500) - 50,
                        destinationStorageCapTons: rng.next(bound: 2_400) - 50,
                        transferHops: rng.next(bound: 10) - 1,
                        usesDedicatedTransferHub: rng.next(bound: 2) == 1,
                        transferCongestionPermille: rng.next(bound: 1_400) - 50
                    ))
                }
                let recCount = Int(rng.next(bound: 8))
                var recs: [IndustryFreightCampaignRecord] = []
                for _ in 0..<recCount {
                    recs.append(IndustryFreightCampaignRecord(
                        chapterID: chapters[Int(rng.next(bound: chapters.count))].id,
                        bestGrade: grades[Int(rng.next(bound: grades.count))],
                        bestElapsedDays: rng.next(bound: 35) - 2,
                        bestDeliveredTons: rng.next(bound: 2_000) - 20
                    ))
                }
                var active: Set<IndustryFreightRegion> = []
                for region in regions where rng.next(bound: 3) > 0 {
                    active.insert(region)
                }
                if active.isEmpty { active.insert(chapter.region) }

                let worked = IndustryFreightStandardCase(
                    id: "Q",
                    chapterID: chapter.id,
                    elapsedDays: elapsed,
                    deliveredFinalTonsSoFar: priorTons,
                    stageObservations: stageObs,
                    priorCampaignRecords: recs,
                    activeRegions: active,
                    expected: "",
                    digest: 0
                )
                let answer = Engine.answer(worked)
                XCTAssertTrue(answer.contains("mass=true"), answer)
                block += answer + "\n"
            }
            let hex = String(Spec.fnv1a64(block), radix: 16)
            actualDigests.append(String(repeating: "0", count: max(0, 16 - hex.count)) + hex)
        }
        XCTAssertEqual(actualDigests, Self.randomBatchDigests)
    }

    private struct SplitMix64 {
        var state: UInt64

        mutating func next(bound: Int) -> Int64 {
            state = state &+ 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return Int64((z ^ (z >> 31)) % UInt64(bound))
        }
    }

    /// Ten 1,000-case FNV-1a 64-bit checksums, mirrored identically in `IndustryFreightChainEngineTest.kt`.
    static let randomBatchDigests = [
        "e1d3a26bb8069a5e", "decac6b93d4c8e49", "7e868b203db66dc1", "20c6378cec98f4e3", "e6b653811edc0e2e",
        "eeadfbcf2ac8c13b", "f2d0ae40238ae255", "8d7494e753e7e20f", "1dd90ea7c111298b", "d037d8152cb4f701",
    ]
}
