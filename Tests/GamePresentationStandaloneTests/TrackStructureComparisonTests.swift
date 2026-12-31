import GameCore
import GamePresentation
import XCTest

final class TrackStructureComparisonTests: XCTestCase {
    func testAnnualRouteOperatingCostMatchesGameCoreRates() {
        // 0 m costs 0.
        XCTAssertEqual(TrackStructureComparison.annualRouteOperatingCost(length: 0), .zero)
        XCTAssertEqual(TrackStructureComparison.annualRouteOperatingCost(length: -100), .zero)

        // 1 km = 64,000 units: (36 * 24 + 660) * 365 = 556,260 NTD/yr (decision 1107).
        let oneKm = 1_000 * WorldCoordinate.unitsPerMetre
        XCTAssertEqual(TrackStructureComparison.annualRouteOperatingCost(length: oneKm), Money(556_260 * 100))

        // 500 m = 32,000 units: 278,130 NTD/yr.
        let halfKm = 500 * WorldCoordinate.unitsPerMetre
        XCTAssertEqual(TrackStructureComparison.annualRouteOperatingCost(length: halfKm), Money(278_130 * 100))

        // 16 m = 1,024 units: 556,260 * 1,024 / 64,000 = 8,900.16 -> rounds to 8,900 NTD.
        XCTAssertEqual(TrackStructureComparison.annualRouteOperatingCost(length: 1_024), Money(8_900 * 100))
    }

    func testPaybackYearsCalculationAndGuards() {
        XCTAssertNil(TrackStructureComparison.paybackYears(extraConstruction: .zero, annualSavings: Money(10_000)))
        XCTAssertNil(TrackStructureComparison.paybackYears(extraConstruction: Money(10_000), annualSavings: .zero))
        XCTAssertNil(TrackStructureComparison.paybackYears(extraConstruction: Money(-5_000), annualSavings: Money(10_000)))
        XCTAssertNil(TrackStructureComparison.paybackYears(extraConstruction: Money(10_000), annualSavings: Money(-5_000)))

        // Exact division: 100,000 / 25,000 = 4 years.
        XCTAssertEqual(TrackStructureComparison.paybackYears(extraConstruction: Money(100_000), annualSavings: Money(25_000)), 4)
        // Rounds up: 100,001 / 25,000 = 5 years.
        XCTAssertEqual(TrackStructureComparison.paybackYears(extraConstruction: Money(100_001), annualSavings: Money(25_000)), 5)
        // Less than one year rounds up to 1.
        XCTAssertEqual(TrackStructureComparison.paybackYears(extraConstruction: Money(1_000), annualSavings: Money(25_000)), 1)
    }

    func testComparisonDeltasPaybackAndFallbackBaseline() {
        let entries: [TrackStructureComparison.Entry] = [
            .init(structure: .surface, constructionCost: Money(100_000 * 100), annualOperatingCost: Money(50_000 * 100)),
            .init(structure: .elevated, constructionCost: Money(300_000 * 100), annualOperatingCost: Money(30_000 * 100)),
            .init(structure: .tunnel, constructionCost: Money(500_000 * 100), annualOperatingCost: Money(60_000 * 100)),
        ]
        let comparison = TrackStructureComparison(entries: entries, selectedStructure: .elevated)
        XCTAssertEqual(comparison.options.count, 3)

        let surface = comparison.options[0]
        XCTAssertTrue(surface.isBaseline)
        XCTAssertFalse(surface.isSelected)
        XCTAssertEqual(surface.constructionDelta, .zero)
        XCTAssertEqual(surface.annualOperatingDelta, .zero)
        XCTAssertNil(surface.paybackYears)

        let elevated = comparison.options[1]
        XCTAssertFalse(elevated.isBaseline)
        XCTAssertTrue(elevated.isSelected)
        XCTAssertEqual(elevated.constructionDelta, Money(200_000 * 100))
        XCTAssertEqual(elevated.annualOperatingDelta, Money(-20_000 * 100))
        // Extra 200,000 saved at 20,000/yr = 10 years.
        XCTAssertEqual(elevated.paybackYears, 10)
        XCTAssertEqual(elevated.annualCostText(in: .english), "-\(Money(20_000 * 100).moneyText)/yr")
        XCTAssertEqual(elevated.annualCostText(in: .traditionalChinese), "-\(Money(20_000 * 100).moneyText)/年")
        XCTAssertEqual(elevated.noteText(in: .english), "~10 yr payback")
        XCTAssertEqual(elevated.noteText(in: .traditionalChinese), "約 10 年回本")

        let tunnel = comparison.options[2]
        XCTAssertEqual(tunnel.annualOperatingDelta, Money(10_000 * 100))
        XCTAssertNil(tunnel.paybackYears)
        XCTAssertEqual(tunnel.annualCostText(in: .english), "+\(Money(10_000 * 100).moneyText)/yr")
        XCTAssertEqual(tunnel.annualCostText(in: .traditionalChinese), "+\(Money(10_000 * 100).moneyText)/年")
        XCTAssertEqual(tunnel.noteText(in: .traditionalChinese), "不受地表地形限制")

        // When surface is unavailable, the cheapest available option becomes baseline.
        let noSurfaceEntries: [TrackStructureComparison.Entry] = [
            .init(structure: .surface, constructionCost: nil, annualOperatingCost: nil, isAffordable: false, unavailableReason: "Too high"),
            .init(structure: .elevated, constructionCost: Money(300_000 * 100), annualOperatingCost: Money(40_000 * 100)),
            .init(structure: .tunnel, constructionCost: Money(500_000 * 100), annualOperatingCost: Money(40_000 * 100)),
        ]
        let noSurface = TrackStructureComparison(entries: noSurfaceEntries, selectedStructure: .elevated)
        XCTAssertFalse(noSurface.options[0].isAvailable)
        XCTAssertEqual(noSurface.options[0].constructionCostText(), "—")
        XCTAssertNil(noSurface.options[0].annualCostText(in: .english))
        XCTAssertEqual(noSurface.options[0].noteText(in: .english), "Too high")
        XCTAssertTrue(noSurface.options[1].isBaseline)
        XCTAssertEqual(noSurface.options[1].constructionDelta, .zero)
        XCTAssertEqual(noSurface.options[2].constructionDelta, Money(200_000 * 100))
    }

    @MainActor
    func testSessionDraftComparisonAndStructureSwitch() throws {
        let world = GameWorld(
            bounds: try WorldBounds(width: 64_000, height: 64_000),
            economy: GameEconomy(balance: Money(50_000_000 * 100))
        )
        let session = GameSession(world: world, language: .traditionalChinese)
        session.selectTool(.network)
        session.setNetworkMode(.build)
        XCTAssertNil(session.networkStructureComparison)

        // Draft a 160 m flat stretch on ground (height 0 m).
        let start = PlanPoint(x: 10_000, y: 10_000)
        let end = PlanPoint(x: 10_000 + 160 * WorldCoordinate.unitsPerMetre, y: 10_000)
        session.tapNetwork(at: start, reach: 64)
        session.tapNetwork(at: end, reach: 64)

        guard let comparison = session.networkStructureComparison else {
            return XCTFail("Expected structure comparison for drafted stretch")
        }
        XCTAssertEqual(comparison.options.map(\.structure), [.surface, .elevated, .tunnel])
        XCTAssertEqual(comparison.selectedStructure, .surface)

        let surface = comparison.options[0]
        let elevated = comparison.options[1]
        let tunnel = comparison.options[2]

        XCTAssertTrue(surface.isAvailable)
        XCTAssertTrue(elevated.isAvailable)
        XCTAssertTrue(tunnel.isAvailable)
        XCTAssertTrue(surface.isSelected)
        XCTAssertFalse(elevated.isSelected)
        XCTAssertFalse(tunnel.isSelected)

        // Real GameCore costFactor ratio: 1 : 3 : 5 on flat unmapped ground.
        guard let surfaceCost = surface.constructionCost,
              let elevatedCost = elevated.constructionCost,
              let tunnelCost = tunnel.constructionCost else {
            return XCTFail("Expected real construction costs for all three structures")
        }
        XCTAssertGreaterThan(surfaceCost.amount, 0)
        XCTAssertEqual(elevatedCost.amount, surfaceCost.amount * 3)
        XCTAssertEqual(tunnelCost.amount, surfaceCost.amount * 5)

        // Same annual route-km operating cost in GameCore -> no payback, shows plain-language pros.
        XCTAssertEqual(surface.annualOperatingCost, elevated.annualOperatingCost)
        XCTAssertEqual(elevated.annualOperatingCost, tunnel.annualOperatingCost)
        XCTAssertNil(elevated.paybackYears)
        XCTAssertNil(tunnel.paybackYears)
        XCTAssertEqual(surface.noteText(in: .traditionalChinese), "造價最省")
        XCTAssertEqual(elevated.noteText(in: .traditionalChinese), "不佔地面道路")
        XCTAssertEqual(tunnel.noteText(in: .traditionalChinese), "不受地表地形限制")

        // Clicking elevated switches networkStructure directly.
        session.selectNetworkStructure(.elevated)
        XCTAssertEqual(session.networkStructure, .elevated)
        XCTAssertEqual(session.networkStructureComparison?.selectedStructure, .elevated)
        XCTAssertEqual(session.networkStructureComparison?.options[1].isSelected, true)

        // Raising height to +8 m makes surface and tunnel unavailable while keeping elevated available.
        session.networkHeight = 8 * WorldCoordinate.unitsPerMetre
        guard let highComparison = session.networkStructureComparison else {
            return XCTFail("Expected structure comparison at elevated height")
        }
        XCTAssertFalse(highComparison.options[0].isAvailable)
        XCTAssertNotNil(highComparison.options[0].unavailableReason)
        XCTAssertTrue(highComparison.options[1].isAvailable)
        XCTAssertTrue(highComparison.options[1].isBaseline)
        XCTAssertFalse(highComparison.options[2].isAvailable)
        XCTAssertNotNil(highComparison.options[2].unavailableReason)
    }

    @MainActor
    func testLowBalanceFlagsUnaffordableOptions() throws {
        // ConstructionCosts.standard has track = Money(3_000) per 16 m:
        // 160 m = 10 lengths -> surface 30_000, elevated 90_000, tunnel 150_000.
        let world = GameWorld(
            bounds: try WorldBounds(width: 64_000, height: 64_000),
            economy: GameEconomy(balance: Money(50_000))
        )
        let session = GameSession(world: world, language: .english)
        session.selectTool(.network)
        session.setNetworkMode(.build)
        session.tapNetwork(at: PlanPoint(x: 10_000, y: 10_000), reach: 64)
        session.tapNetwork(at: PlanPoint(x: 10_000 + 160 * WorldCoordinate.unitsPerMetre, y: 10_000), reach: 64)

        guard let comparison = session.networkStructureComparison else {
            return XCTFail("Expected comparison")
        }
        XCTAssertTrue(comparison.options[0].isAvailable)
        XCTAssertTrue(comparison.options[0].isAffordable)
        XCTAssertTrue(comparison.options[1].isAvailable)
        XCTAssertFalse(comparison.options[1].isAffordable)
        XCTAssertEqual(comparison.options[1].shortfallText(in: .english), "Short of cash")
        XCTAssertTrue(comparison.options[2].isAvailable)
        XCTAssertFalse(comparison.options[2].isAffordable)
    }

    func testAllTextsExistInEnglishChineseAndJapaneseWithoutForbiddenTerms() {
        let titleEn = TrackStructureComparison.title(in: .english)
        let titleZh = TrackStructureComparison.title(in: .traditionalChinese)
        let titleJa = TrackStructureComparison.title(in: .japanese)
        XCTAssertNotEqual(titleZh, titleEn)
        XCTAssertNotEqual(titleJa, titleEn)

        let badgeEn = TrackStructureComparison.Option.selectedBadge(in: .english)
        let badgeZh = TrackStructureComparison.Option.selectedBadge(in: .traditionalChinese)
        let badgeJa = TrackStructureComparison.Option.selectedBadge(in: .japanese)
        XCTAssertNotEqual(badgeZh, badgeEn)
        XCTAssertNotEqual(badgeJa, badgeEn)

        let entries: [TrackStructureComparison.Entry] = [
            .init(structure: .surface, constructionCost: Money(100_000 * 100), annualOperatingCost: Money(50_000 * 100), isAffordable: false),
            .init(structure: .elevated, constructionCost: Money(200_000 * 100), annualOperatingCost: Money(40_000 * 100)),
            .init(structure: .tunnel, constructionCost: Money(300_000 * 100), annualOperatingCost: Money(60_000 * 100)),
        ]
        let comparison = TrackStructureComparison(entries: entries, selectedStructure: .surface)
        for option in comparison.options {
            let noteEn = option.noteText(in: .english)
            let noteZh = option.noteText(in: .traditionalChinese)
            let noteJa = option.noteText(in: .japanese)
            XCTAssertNotEqual(noteZh, noteEn)
            XCTAssertNotEqual(noteJa, noteEn, "\(option.structure): Japanese note must come from table")

            if let annEn = option.annualCostText(in: .english),
               let annZh = option.annualCostText(in: .traditionalChinese),
               let annJa = option.annualCostText(in: .japanese) {
                XCTAssertNotEqual(annZh, annEn)
                XCTAssertNotEqual(annJa, annEn, "\(option.structure): Japanese annual cost must come from table")
            }

            for text in [
                noteEn, noteZh, noteJa,
                option.accessibilityLabel(in: .english),
                option.accessibilityLabel(in: .traditionalChinese),
                option.accessibilityLabel(in: .japanese),
            ] {
                XCTAssertFalse(text.contains("舊版"), text)
                XCTAssertFalse(text.contains("高辨識度配色"), text)
            }
        }

        // Verify 1-year payback, shortfall, and default unavailable text in Japanese.
        let oneYear = TrackStructureComparison(
            entries: [
                .init(structure: .surface, constructionCost: Money(100_000 * 100), annualOperatingCost: Money(100_000 * 100), isAffordable: false),
                .init(structure: .elevated, constructionCost: Money(150_000 * 100), annualOperatingCost: Money(20_000 * 100)),
                .init(structure: .tunnel, constructionCost: nil, annualOperatingCost: nil, isAffordable: false),
            ],
            selectedStructure: .surface
        )
        XCTAssertNotEqual(oneYear.options[0].shortfallText(in: .japanese), oneYear.options[0].shortfallText(in: .english))
        XCTAssertNotEqual(oneYear.options[1].noteText(in: .japanese), oneYear.options[1].noteText(in: .english))
        XCTAssertNotEqual(oneYear.options[2].noteText(in: .japanese), oneYear.options[2].noteText(in: .english))
    }
}
