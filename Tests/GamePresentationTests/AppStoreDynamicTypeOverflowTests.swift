import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1561: the App Store 1.0 Dynamic Type (XS to AX5) text overflow
/// and narrow window line budget contract
/// (`AppStoreDynamicTypeOverflowRegistry`, `AppStoreDynamicTypeOverflowEngine`).
/// The Python audit (`tools/ui-checks/appstore_dynamic_type_overflow_audit.py`)
/// recomputes the same strings; both compare them with the decision's tables
/// and digest.
final class AppStoreDynamicTypeOverflowTests: XCTestCase {
    private typealias Registry = AppStoreDynamicTypeOverflowRegistry
    private typealias Engine = AppStoreDynamicTypeOverflowEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func decision() throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1561.md"), encoding: .utf8)
    }

    private func layout(
        _ componentID: String, _ text: String, _ viewportPt: Int, _ size: DynamicTypeOverflowSize, maxLines: Int? = nil
    ) throws -> DynamicTypeOverflowResult {
        try Engine.layout(
            componentID: componentID, text: text, viewportPt: viewportPt, size: size,
            maxLines: maxLines ?? Engine.maxLines(componentID: componentID)
        ).get()
    }

    // MARK: - Registry

    func testRegistryHasNoIssues() {
        XCTAssertEqual(Engine.registryIssues(), [])
    }

    func testTwelveDynamicTypeSizesStrictlyIncreaseFromExtraSmallToAccessibility5() {
        let sizes = DynamicTypeOverflowSize.allCases
        XCTAssertEqual(sizes.count, 12)
        XCTAssertEqual(sizes.first, .extraSmall)
        XCTAssertEqual(sizes.last, .accessibility5)
        let scales = sizes.map(\.scalePermille)
        XCTAssertEqual(scales, [820, 880, 940, 1_000, 1_120, 1_240, 1_350, 1_650, 1_940, 2_350, 2_760, 3_100])
        for (smaller, larger) in zip(sizes, sizes.dropFirst()) {
            XCTAssertLessThan(smaller.scalePermille, larger.scalePermille, "\(smaller) → \(larger)")
            let small = Engine.fontMilliPt(basePt: 17, size: smaller)
            let large = Engine.fontMilliPt(basePt: 17, size: larger)
            XCTAssertLessThan(small, large)
            XCTAssertLessThan(Engine.lineHeightMilliPt(fontMilliPt: small), Engine.lineHeightMilliPt(fontMilliPt: large))
        }
        XCTAssertEqual(Engine.fontMilliPt(basePt: 17, size: .large), 17_000)
        XCTAssertEqual(Engine.lineHeightMilliPt(fontMilliPt: 17_000), 20_400)
        XCTAssertEqual(Registry.constant("dynamicType.large")?.provenance, .publicStandard)
        for size in sizes where size != .large {
            XCTAssertEqual(Registry.constant(size.constantKey)?.provenance, .gameDefault, size.rawValue)
        }
    }

    func testFourViewportsAndThreeLineBudgets() {
        XCTAssertEqual(DynamicTypeOverflowViewport.allCases.map(\.widthPt), [375, 393, 744, 320])
        XCTAssertEqual(DynamicTypeOverflowContainerKind.hudButtonLabel.maxLines, 1)
        XCTAssertEqual(DynamicTypeOverflowContainerKind.trainServiceRow.maxLines, 2)
        XCTAssertEqual(DynamicTypeOverflowContainerKind.acquisitionCard.maxLines, 3)
    }

    func testHighRiskComponentsAreAllRegistered() {
        for id in ["buildToolbarCapsule", "routePurchaseCardTitle", "stationBilingualTitleRow", "trainServiceRow", "settingsToggleRow", "fareAmountColumn"] {
            XCTAssertNotNil(Registry.component(id), id)
        }
        XCTAssertEqual(Registry.terms.count, 10)
    }

    func testPendingAssumptionsListEveryGameDefaultAndGeometry() {
        let keys = Registry.pendingAssumptions.map(\.key)
        let gameDefaults = Registry.constants.filter { constant in constant.provenance == .gameDefault }.map(\.key)
        XCTAssertEqual(keys, gameDefaults + Registry.components.map(\.geometryKey))
        XCTAssertTrue(keys.contains("dynamicType.accessibility5"))
        XCTAssertTrue(keys.contains("viewport.splitThird320"))
        XCTAssertTrue(keys.contains("container.acquisitionCard.maxLines"))
        XCTAssertFalse(keys.contains("dynamicType.large"))
        XCTAssertFalse(keys.contains { key in key.hasPrefix("math.") })
    }

    // MARK: - Glyph widths and line breaking

    func testGlyphClasses() {
        let expected: [(Unicode.Scalar, Int)] = [
            ("漢", 1_000), ("カ", 1_000), ("ー", 1_000), ("、", 1_000), ("가", 1_000),
            ("i", 300), ("l", 300), ("I", 300), ("1", 300), (",", 300),
            ("m", 900), ("W", 900), ("A", 680), ("5", 600), ("a", 560), ("&", 600), ("-", 600), (" ", 300),
        ]
        for (scalar, width) in expected {
            XCTAssertEqual(Engine.glyphEmMillipoints(scalar), width, String(scalar))
        }
    }

    func testCJKBreaksAtTheExactWidth() {
        // Four full-width glyphs at a 1 pt font are exactly 4,000 mpt wide.
        XCTAssertEqual(Engine.naturalWidthEm("四個漢字"), 4_000)
        XCTAssertEqual(Engine.wrapLineCount(text: "四個漢字", fontMilliPt: 1_000, availableMilliPt: 4_000),
                       DynamicTypeOverflowWrap(lines: 1, splitUnbreakable: false))
        XCTAssertEqual(Engine.wrapLineCount(text: "四個漢字", fontMilliPt: 1_000, availableMilliPt: 3_999),
                       DynamicTypeOverflowWrap(lines: 2, splitUnbreakable: false))
        XCTAssertEqual(Engine.wrapLineCount(text: "五個漢字字", fontMilliPt: 1_000, availableMilliPt: 2_000).lines, 3)
    }

    func testLatinBreaksOnlyAtSpaces() {
        // "ab cd": 1,120 + 300 + 1,120 em thousandths.
        XCTAssertEqual(Engine.naturalWidthEm("ab cd"), 2_540)
        XCTAssertEqual(Engine.naturalWidthEm("  ab cd  "), 2_540, "leading and trailing spaces take no room")
        XCTAssertEqual(Engine.wrapLineCount(text: "ab cd", fontMilliPt: 1_000, availableMilliPt: 2_540).lines, 1)
        XCTAssertEqual(Engine.wrapLineCount(text: "ab cd", fontMilliPt: 1_000, availableMilliPt: 2_539),
                       DynamicTypeOverflowWrap(lines: 2, splitUnbreakable: false))
        // One word wider than the line is split glyph by glyph and reported.
        XCTAssertEqual(Engine.wrapLineCount(text: "abcdef", fontMilliPt: 1_000, availableMilliPt: 2_000),
                       DynamicTypeOverflowWrap(lines: 2, splitUnbreakable: true))
    }

    func testKinsokuMarksStayWithTheGlyphBefore() {
        // 東 | 京、 | 大阪: the comma may not start a line.
        XCTAssertEqual(Engine.wrapLineCount(text: "東京、大阪", fontMilliPt: 1_000, availableMilliPt: 2_000),
                       DynamicTypeOverflowWrap(lines: 3, splitUnbreakable: false))
        // ラー is one unit; at 1 em it must be split.
        XCTAssertEqual(Engine.wrapLineCount(text: "ラーメン", fontMilliPt: 1_000, availableMilliPt: 1_000),
                       DynamicTypeOverflowWrap(lines: 4, splitUnbreakable: true))
    }

    func testMixedCJKAndLatinMayBreakBetweenScripts() {
        // 08:12 (2,400) + space (300) + 往 (1,000): 往 may start a new line.
        XCTAssertEqual(Engine.wrapLineCount(text: "08:12 往", fontMilliPt: 1_000, availableMilliPt: 3_700).lines, 1)
        XCTAssertEqual(Engine.wrapLineCount(text: "08:12 往", fontMilliPt: 1_000, availableMilliPt: 3_699).lines, 2)
        XCTAssertEqual(Engine.wrapLineCount(text: "Line線", fontMilliPt: 1_000, availableMilliPt: 2_100).lines, 2)
    }

    // MARK: - Geometry and stacking

    func testVerticalStackGivesTheTextTheWholeRow() throws {
        let station = try XCTUnwrap(Registry.component("stationBilingualTitleRow"))
        // 375 − 2 × 16 = 343 pt row; side by side the badge (28) and fare button (64), two 8 pt gaps and 4 pt padding.
        XCTAssertEqual(Engine.availableMilliPt(component: station, viewportPt: 375, scalePermille: 1_000, stacked: false), 227_000)
        XCTAssertEqual(Engine.availableMilliPt(component: station, viewportPt: 375, scalePermille: 1_000, stacked: true), 335_000)
        // The accessories grow with the text, so the side-by-side room shrinks.
        XCTAssertEqual(Engine.availableMilliPt(component: station, viewportPt: 375, scalePermille: 3_100, stacked: false), 33_800)
        // A window too narrow for the margins leaves no room at all.
        XCTAssertEqual(Engine.availableMilliPt(component: station, viewportPt: 30, scalePermille: 1_000, stacked: true), 0)
        let toolbar = try XCTUnwrap(Registry.component("buildToolbarCapsule"))
        XCTAssertEqual(Engine.availableMilliPt(component: toolbar, viewportPt: 320, scalePermille: 1_000, stacked: false), 58_000)
    }

    func testStackableRowsStackFromAccessibility2() throws {
        let threshold = Registry.value("layout.forceStackFromPermille")
        XCTAssertEqual(threshold, DynamicTypeOverflowSize.accessibility2.scalePermille)
        // 「建造」fits side by side on an iPad mini at every size, yet stacks from AX2.
        for size in DynamicTypeOverflowSize.allCases {
            let result = try layout("buildToolbarCapsule", "建造", 744, size)
            let expected: DynamicTypeOverflowDisposition = size.scalePermille >= threshold ? .switchToVerticalStack : .fitsSingleLine
            XCTAssertEqual(result.disposition, expected, size.rawValue)
        }
    }

    func testNonStackableCardWrapsThenViolates() throws {
        let card = try layout("routePurchaseCardTitle", "Buy the Tamsui Line", 320, .accessibility5)
        XCTAssertEqual(card.disposition, .wrapWithinBudget)
        XCTAssertEqual(card.lines, 3)
        let long = try layout("routePurchaseCardTitle", "Buy the Tamsui-Xinyi Line", 375, .accessibility5)
        XCTAssertEqual(long.disposition, .overflowTruncationViolation)
    }

    func testTextWidthNeverShrinksAsTheSizeGrows() throws {
        for term in Registry.terms {
            for language in DynamicTypeOverflowLanguage.allCases {
                var previous = 0
                for size in DynamicTypeOverflowSize.allCases {
                    let result = try layout(term.componentID, term.text(language), 320, size)
                    XCTAssertGreaterThan(result.textMilliPt, previous, "\(term.id) \(language) \(size)")
                    previous = result.textMilliPt
                }
            }
        }
    }

    func testInvalidInputIsRejected() {
        XCTAssertEqual(Engine.layout(componentID: "routePurchaseCardTitle", text: "購買", viewportPt: 0, size: .large, maxLines: 3),
                       .failure(.nonPositiveViewportWidth))
        XCTAssertEqual(Engine.layout(componentID: "routePurchaseCardTitle", text: "購買", viewportPt: -320, size: .large, maxLines: 3),
                       .failure(.nonPositiveViewportWidth))
        XCTAssertEqual(Engine.layout(componentID: "routePurchaseCardTitle", text: "購買", viewportPt: 320, size: .large, maxLines: 0),
                       .failure(.invalidMaxLines))
        XCTAssertEqual(Engine.layout(componentID: "routePurchaseCardTitle", text: "購買", viewportPt: 320, size: .large, maxLines: -1),
                       .failure(.invalidMaxLines))
        XCTAssertEqual(Engine.layout(componentID: "routePurchaseCardTitle", text: "", viewportPt: 320, size: .large, maxLines: 3),
                       .failure(.emptyText))
        XCTAssertEqual(Engine.layout(componentID: "noSuchControl", text: "購買", viewportPt: 320, size: .large, maxLines: 3),
                       .failure(.unknownComponent))
        let unknownTerm = DynamicTypeOverflowAuditCase(
            id: "x", title: "x", input: .term(id: "T99", language: .en, viewport: .iphoneSE375, size: .large), expected: ""
        )
        XCTAssertEqual(Engine.evaluate(unknownTerm), "rejected;unknownTerm")
    }

    // MARK: - Scenarios and cases

    func testTwelveScenariosMatchTheirExpectedDispositions() {
        XCTAssertEqual(Registry.standardScenarios.count, 12)
        for scenario in Registry.standardScenarios {
            XCTAssertEqual(Engine.dispositions(scenario), Engine.expectedDispositions(scenario), scenario.id)
        }
        let seen = Set(Registry.standardScenarios.flatMap { scenario in Engine.expectedDispositions(scenario).values })
        XCTAssertEqual(seen, Set(DynamicTypeOverflowDisposition.allCases), "the scenarios reach every disposition")
    }

    func testKeyScenarios() throws {
        func scenario(_ id: String) throws -> DynamicTypeOverflowScenario {
            try XCTUnwrap(Registry.standardScenarios.first { scenario in scenario.id == id })
        }
        XCTAssertEqual(Engine.dispositions(try scenario("S01-se-large-toolbar")),
                       [.zhHant: .fitsSingleLine, .ja: .fitsSingleLine, .en: .fitsSingleLine])
        XCTAssertEqual(Engine.dispositions(try scenario("S02-ja-kansai-airport-ax3"))[.ja], .switchToVerticalStack)
        let purchasing = Engine.dispositions(try scenario("S03-split320-purchasing-building"))
        XCTAssertEqual(purchasing[.en], .switchToVerticalStack)
        XCTAssertEqual(purchasing[.zhHant], .fitsSingleLine)
        XCTAssertEqual(Engine.dispositions(try scenario("S06-settings-long-en-ax5"))[.en], .overflowTruncationViolation)
        XCTAssertEqual(Engine.dispositions(try scenario("S10-card-unbreakable-ax5"))[.en], .overflowTruncationViolation)
    }

    func testSixteenStandardAuditCasesMatch() {
        let outcomes = Engine.auditStandardCases()
        XCTAssertEqual(outcomes.count, 16)
        XCTAssertEqual(Set(outcomes.map(\.id)).count, 16)
        for outcome in outcomes {
            XCTAssertTrue(outcome.passed, "\(outcome.id): got \(outcome.actual), expected \(outcome.expected)")
        }
        XCTAssertEqual(Registry.standardAuditCases.map(\.id), outcomes.map(\.id))
    }

    func testAuditCaseBoundaries() throws {
        func expected(_ id: String) throws -> String {
            try XCTUnwrap(Registry.standardAuditCases.first { auditCase in auditCase.id == id }).expected
        }
        // Sixteen 17 pt glyphs are exactly the 272 pt a 328 pt card leaves.
        XCTAssertEqual(try expected("C14-cjk-exact-fit"), "fitsSingleLine;lines=1;text=272000;avail=272000;height=36400;risk=334")
        XCTAssertTrue(try expected("C15-cjk-one-over").hasPrefix("wrapWithinBudget;lines=2;text=289000;avail=272000;"))
        XCTAssertEqual(try expected("C11-zero-width-viewport"), "rejected;nonPositiveViewportWidth")
        XCTAssertEqual(try expected("C12-negative-max-lines"), "rejected;invalidMaxLines")
        XCTAssertEqual(try expected("C13-blank-text"), "rejected;emptyText")
        XCTAssertTrue(try expected("C05-split320-purchasing-building-ax5").hasPrefix("overflowTruncationViolation;"))
        for id in ["C06-split320-service-ax5-zh", "C07-split320-service-ax5-ja", "C08-split320-service-ax5-en"] {
            XCTAssertTrue(try expected(id).hasPrefix("switchToVerticalStack;lines=2;"), id)
        }
    }

    // MARK: - Trilingual matrix

    func testTrilingualMatrixHasNoViolationAndMatchesTheDigest() {
        let lines = Engine.matrixLines()
        XCTAssertEqual(lines.count, 10 * 4 * 12 * 3)
        XCTAssertEqual(Engine.trilingualViolations(), [])
        XCTAssertEqual(Engine.digest(lines), Registry.matrixDigest)
        XCTAssertEqual(Engine.digest([]), 0xCBF2_9CE4_8422_2325)
    }

    func testWidestLanguageStaysWithinItsBudgetEverywhere() throws {
        for term in Registry.terms {
            let budget = Engine.maxLines(componentID: term.componentID)
            for viewport in DynamicTypeOverflowViewport.allCases {
                for size in DynamicTypeOverflowSize.allCases {
                    let results = try DynamicTypeOverflowLanguage.allCases.map { language in
                        try layout(term.componentID, term.text(language), viewport.widthPt, size)
                    }
                    let widest = try XCTUnwrap(results.max { first, second in first.textMilliPt < second.textMilliPt })
                    XCTAssertNotEqual(widest.disposition, .overflowTruncationViolation, "\(term.id) \(viewport) \(size)")
                    XCTAssertLessThanOrEqual(widest.lines, budget)
                    XCTAssertGreaterThan(widest.availableMilliPt, 0)
                }
            }
        }
    }

    func testExpansionRows() {
        let rows = Engine.expansionRows()
        XCTAssertEqual(rows.count, Registry.terms.count)
        XCTAssertEqual(rows[1], "T02-toolbar-timetable|zh=33000|ja=33000|en=54780|jaPermille=1000|enPermille=1660|widest=en")
        XCTAssertTrue(rows[6].hasSuffix("|widest=ja"), "the Japanese service row is the widest")
    }

    // MARK: - Decision and Codable

    func testDecisionRecordsTheCasesScenariosAndDigest() throws {
        let doc = try decision()
        XCTAssertTrue(doc.hasPrefix("### 1561. "))
        XCTAssertTrue(doc.contains(String(format: "`0x%016llX`", Registry.matrixDigest)))
        for auditCase in Registry.standardAuditCases {
            XCTAssertTrue(doc.contains("`\(auditCase.expected)`"), auditCase.id)
        }
        for scenario in Registry.standardScenarios {
            XCTAssertTrue(doc.contains("`\(scenario.id)`"), scenario.id)
        }
        for row in Engine.expansionRows() {
            let id = String(row.split(separator: "|")[0])
            XCTAssertTrue(doc.contains("`\(id)`"), id)
        }
    }

    func testCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let cases = Registry.standardAuditCases
        XCTAssertEqual(try decoder.decode([DynamicTypeOverflowAuditCase].self, from: encoder.encode(cases)), cases)
        let scenarios = Registry.standardScenarios
        XCTAssertEqual(try decoder.decode([DynamicTypeOverflowScenario].self, from: encoder.encode(scenarios)), scenarios)
        let components = Registry.components
        XCTAssertEqual(try decoder.decode([DynamicTypeOverflowComponent].self, from: encoder.encode(components)), components)
        let result = try layout("trainServiceRow", "08:12 Local to Keelung", 320, .accessibility5)
        XCTAssertEqual(try decoder.decode(DynamicTypeOverflowResult.self, from: encoder.encode(result)), result)
        XCTAssertEqual(Set(cases).count, cases.count)
    }
}
