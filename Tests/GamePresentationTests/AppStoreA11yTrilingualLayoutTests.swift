import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1513: the App Store 1.0 Dynamic Type, tap target, contrast and
/// trilingual truncation contract (`AppStoreA11yTrilingualLayoutRegistry`,
/// `AppStoreA11yTrilingualLayoutEngine`). The Python audit
/// (`tools/ui-checks/a11y_trilingual_layout_audit.py`) recomputes the same
/// strings; both compare them with the decision's table and digest, so the
/// two agree character for character.
final class AppStoreA11yTrilingualLayoutTests: XCTestCase {
    private typealias Registry = AppStoreA11yTrilingualLayoutRegistry
    private typealias Engine = AppStoreA11yTrilingualLayoutEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    private func slot(_ id: String) throws -> AppStoreA11yLayoutSlot {
        try XCTUnwrap(Registry.slot(id))
    }

    // MARK: - Registry

    func testRegistryHasNoIssues() {
        XCTAssertEqual(Engine.registryIssues(), [])
    }

    func testViewportsAndDynamicTypeScale() {
        XCTAssertEqual(AppStoreViewportTier.allCases.map(\.widthCPT), [37_500, 39_300, 43_000, 32_000])
        XCTAssertEqual(AppStoreViewportTier.allCases.map(\.widthCPT).min(), AppStoreViewportTier.ipadSplitCompact.widthCPT)
        let scales = AppStoreDynamicTypeLevel.allCases.map(\.scalePermille)
        XCTAssertEqual(scales, [1_000, 1_120, 1_240, 1_350, 1_600, 1_900, 2_250])
        for (smaller, larger) in zip(scales, scales.dropFirst()) {
            XCTAssertLessThan(smaller, larger)
        }
        XCTAssertEqual(AppStoreDynamicTypeLevel.allCases.filter(\.isAccessibilitySize),
                       [.accessibility1, .accessibility2, .accessibility3])
    }

    func testConstantsListMatchesTheNumbersInUse() throws {
        let values = Dictionary(uniqueKeysWithValues: Registry.constants.map { ($0.key, $0) })
        XCTAssertEqual(values.count, Registry.constants.count)
        for viewport in AppStoreViewportTier.allCases {
            XCTAssertEqual(values["viewport.\(viewport.rawValue)"]?.value, viewport.widthCPT)
            XCTAssertEqual(values["viewport.\(viewport.rawValue)"]?.provenance, .publicStandard)
        }
        for level in AppStoreDynamicTypeLevel.allCases {
            XCTAssertEqual(values["dynamicType.\(level.rawValue)"]?.value, level.scalePermille)
        }
        let expected: [(String, Int, AppStoreA11yProvenance)] = [
            ("touch.minTouchTargetCPT", Registry.minTouchTargetCPT, .publicStandard),
            ("touch.minTouchGapCPT", Registry.minTouchGapCPT, .gameDefault),
            ("width.cjkCharWidthPermille", Registry.cjkCharWidthPermille, .gameDefault),
            ("width.latinCharWidthPermille", Registry.latinCharWidthPermille, .gameDefault),
            ("width.spaceWidthPermille", Registry.spaceWidthPermille, .gameDefault),
            ("layout.stackThresholdPermille", Registry.stackThresholdPermille, .gameDefault),
            ("contrast.normalTextMinContrastX100", Registry.normalTextMinContrastX100, .publicStandard),
            ("contrast.largeTextMinContrastX100", Registry.largeTextMinContrastX100, .publicStandard),
            ("contrast.luminanceRedPermyriad", Engine.luminanceRedPermyriad, .publicStandard),
            ("contrast.luminanceGreenPermyriad", Engine.luminanceGreenPermyriad, .publicStandard),
            ("contrast.luminanceBluePermyriad", Engine.luminanceBluePermyriad, .publicStandard),
            ("contrast.flareOffsetScaled", Engine.flareOffsetScaled, .publicStandard),
            ("math.sRGBLinearTableEntries", Registry.sRGBLinearPermyriad.count, .exactMath),
        ]
        for (key, value, provenance) in expected {
            let constant = try XCTUnwrap(values[key], key)
            XCTAssertEqual(constant.value, value, key)
            XCTAssertEqual(constant.provenance, provenance, key)
        }
        XCTAssertEqual(Registry.minTouchTargetCPT, 4_400)
        XCTAssertEqual(Registry.minTouchGapCPT, 800)
        XCTAssertEqual(Engine.luminanceRedPermyriad + Engine.luminanceGreenPermyriad + Engine.luminanceBluePermyriad, 10_000)
    }

    func testTwelveSlotsAndSixteenCases() {
        XCTAssertEqual(Registry.slots.count, 12)
        XCTAssertEqual(Set(Registry.slots.map(\.id)).count, 12)
        XCTAssertEqual(Registry.standardCases.count, 16)
        XCTAssertEqual(Registry.standardCases.map { String($0.id.prefix(3)) },
                       (1...16).map { String(format: "C%02d", $0) })
        for slot in Registry.slots {
            XCTAssertTrue(Registry.appleTextStyleSizesCPT.contains(slot.baseFontSizeCPT), slot.id)
        }
    }

    func testPendingListsEveryGameDefault() {
        let pending = Registry.pendingKeys
        XCTAssertEqual(pending.count, Set(pending).count)
        XCTAssertEqual(pending.count, 11 + 2 * 12)
        for constant in Registry.constants {
            XCTAssertEqual(pending.contains(constant.key), constant.provenance == .gameDefault, constant.key)
        }
        for slot in Registry.slots {
            XCTAssertTrue(pending.contains("slot.\(slot.id).maxLines"))
            XCTAssertTrue(pending.contains("slot.\(slot.id).geometry"))
        }
    }

    func testCodableRoundTrip() throws {
        let slots = try JSONDecoder().decode([AppStoreA11yLayoutSlot].self, from: JSONEncoder().encode(Registry.slots))
        XCTAssertEqual(slots, Registry.slots)
        let cases = try JSONDecoder().decode([AppStoreA11yStandardCase].self, from: JSONEncoder().encode(Registry.standardCases))
        XCTAssertEqual(cases, Registry.standardCases)
    }

    // MARK: - Tap targets

    func testTouchTargetBoundaryAt44Points() {
        XCTAssertEqual(Engine.touch(widthCPT: 4_400, heightCPT: 4_400, count: 1, gapCPT: 0).violations, [])
        XCTAssertEqual(Engine.touch(widthCPT: 4_399, heightCPT: 4_400, count: 1, gapCPT: 0).violations, [.touchTargetTooSmall])
        XCTAssertEqual(Engine.touch(widthCPT: 4_400, heightCPT: 4_399, count: 1, gapCPT: 0).violations, [.touchTargetTooSmall])
        XCTAssertEqual(Engine.touch(widthCPT: 4_000, heightCPT: 4_000, count: 1, gapCPT: 0).summary,
                       "touchTargetTooSmall;width=4000;height=4000;gap=0")
    }

    func testTouchGapBoundaryAt8Points() {
        XCTAssertEqual(Engine.touch(widthCPT: 4_400, heightCPT: 4_400, count: 2, gapCPT: 800).violations, [])
        XCTAssertEqual(Engine.touch(widthCPT: 4_400, heightCPT: 4_400, count: 2, gapCPT: 799).violations, [.touchGapTooSmall])
        XCTAssertEqual(Engine.touch(widthCPT: 4_400, heightCPT: 4_400, count: 1, gapCPT: 0).violations, [],
                       "a lone control has no neighbour")
        XCTAssertEqual(Engine.touch(widthCPT: 4_000, heightCPT: 4_400, count: 3, gapCPT: 400).violations,
                       [.touchTargetTooSmall, .touchGapTooSmall])
    }

    func testEveryTappableControlIsReachableEverywhere() throws {
        for slot in Registry.slots where slot.tappable {
            for viewport in AppStoreViewportTier.allCases {
                for level in AppStoreDynamicTypeLevel.allCases {
                    for language in AppStoreLayoutLanguage.allCases {
                        let result = Engine.touch(slot, viewport: viewport, level: level, language: language)
                        XCTAssertEqual(result.violations, [], "\(slot.id) \(viewport) \(level) \(language)")
                    }
                }
            }
        }
        let toolbar = try slot("toolbarDock")
        XCTAssertEqual(Engine.touch(toolbar, viewport: .iphoneCompact, level: .defaultLarge, language: .zhHant).summary,
                       "touchPass;width=6220;height=4800;gap=800")
        XCTAssertEqual(Engine.touch(toolbar, viewport: .iphoneStandard, level: .accessibility2, language: .zhHant).widthCPT,
                       Engine.geometry(toolbar, viewport: .iphoneStandard).rowWidthCPT, "a column gives the whole row")
    }

    // MARK: - Text width and Dynamic Type

    func testCharacterWidths() {
        XCTAssertEqual(Engine.measure("時刻表").units, 3_000)
        XCTAssertEqual(Engine.measure("かな").units, 2_000)
        XCTAssertEqual(Engine.measure("Ab1").units, 3 * 580)
        XCTAssertEqual(Engine.measure("a b").units, 580 + 320 + 580)
        XCTAssertEqual(Engine.measure("（）、。").units, 4_000, "full-width punctuation is one em")
        XCTAssertEqual(Engine.measure("Buy Karasuma Line").longestRunUnits, 8 * 580)
        XCTAssertEqual(Engine.measure("烏丸線").longestRunUnits, 0, "CJK breaks anywhere")
        XCTAssertEqual(Engine.measure("").units, 0)
    }

    func testDynamicTypeGrowsEveryLabelMonotonically() {
        for slot in Registry.slots {
            let sizes = AppStoreDynamicTypeLevel.allCases.map { Engine.fontSizeCPT(base: slot.baseFontSizeCPT, level: $0) }
            XCTAssertEqual(sizes.first, slot.baseFontSizeCPT)
            for (smaller, larger) in zip(sizes, sizes.dropFirst()) {
                XCTAssertLessThan(smaller, larger, slot.id)
            }
            for language in AppStoreLayoutLanguage.allCases {
                let units = Engine.measure(slot.label(for: language).full).units
                let widths = sizes.map { Engine.ceilDiv(units * $0, 1_000) }
                XCTAssertEqual(widths, widths.sorted(), "\(slot.id) \(language)")
            }
        }
        XCTAssertEqual(Engine.fontSizeCPT(base: 1_100, level: .xLarge), 1_232)
        XCTAssertEqual(Engine.fontSizeCPT(base: 1_300, level: .xxxLarge), 1_755)
    }

    func testNoRegistryLabelIsEverCutOff() {
        for slot in Registry.slots {
            for viewport in AppStoreViewportTier.allCases {
                for level in AppStoreDynamicTypeLevel.allCases {
                    for language in AppStoreLayoutLanguage.allCases {
                        let result = Engine.layout(slot, language: language, viewport: viewport, level: level)
                        XCTAssertNotEqual(result.disposition, .truncatedViolation, "\(slot.id) \(viewport) \(level) \(language)")
                        XCTAssertLessThanOrEqual(result.lines, slot.maxLines)
                    }
                }
            }
        }
    }

    func testStackableRowsBecomeColumnsAtAccessibilitySizes() throws {
        for slot in Registry.slots where slot.stackable {
            for viewport in AppStoreViewportTier.allCases {
                for level in AppStoreDynamicTypeLevel.allCases where level.isAccessibilitySize {
                    for language in AppStoreLayoutLanguage.allCases {
                        let result = Engine.layout(slot, language: language, viewport: viewport, level: level)
                        XCTAssertNotEqual(result.disposition, .fitsSingleLine, "\(slot.id) \(viewport) \(level)")
                        XCTAssertNotEqual(result.disposition, .wrapsWithinLineLimit, "\(slot.id) \(viewport) \(level)")
                    }
                }
            }
        }
        let toolbar = try slot("toolbarDock")
        XCTAssertEqual(Engine.layout(toolbar, language: .zhHant, viewport: .iphoneStandard, level: .accessibility2).disposition,
                       .switchToVerticalStack)
        XCTAssertEqual(Engine.layout(toolbar, language: .zhHant, viewport: .iphoneStandard, level: .xxxLarge).disposition,
                       .fitsSingleLine)
    }

    func testIPadSlideOverTrilingualBuyLineTitle() throws {
        let card = try slot("buyLineCardTitle")
        XCTAssertEqual(Engine.layout(card, language: .zhHant, viewport: .ipadSplitCompact, level: .defaultLarge).disposition,
                       .wrapsWithinLineLimit)
        XCTAssertEqual(Engine.layout(card, language: .ja, viewport: .ipadSplitCompact, level: .defaultLarge).disposition,
                       .wrapsWithinLineLimit)
        XCTAssertEqual(Engine.layout(card, language: .en, viewport: .ipadSplitCompact, level: .defaultLarge).disposition,
                       .wrapsWithinLineLimit)
        XCTAssertEqual(Engine.layout(card, language: .en, viewport: .ipadSplitCompact, level: .xxxLarge).disposition,
                       .useShortLabelFallback)
        XCTAssertEqual(Engine.layout(card, language: .zhHant, viewport: .iphoneLarge, level: .defaultLarge).disposition,
                       .fitsSingleLine, "the same title fits on the largest iPhone")
        let unshortened = Engine.layout(card, full: "Purchase the Kyoto Municipal Subway Karasuma Line",
                                        short: "Purchase the Karasuma Line", viewport: .ipadSplitCompact, level: .accessibility3)
        XCTAssertEqual(unshortened.disposition, .truncatedViolation)
    }

    func testLongJapaneseLineNamesFallBackToShortLabels() throws {
        let narrow = try slot("lineNameNarrowCard")
        XCTAssertEqual(narrow.ja.full, "京都市営地下鉄烏丸線")
        XCTAssertEqual(Engine.layout(narrow, language: .ja, viewport: .iphoneCompact, level: .xxLarge).disposition, .fitsSingleLine)
        XCTAssertEqual(Engine.layout(narrow, language: .ja, viewport: .iphoneCompact, level: .xxxLarge).disposition,
                       .useShortLabelFallback)
        let follow = try slot("followTrainCard")
        XCTAssertEqual(follow.ja.full, "北大阪急行電鉄南北線")
        XCTAssertEqual(Engine.layout(follow, language: .ja, viewport: .ipadSplitCompact, level: .defaultLarge).disposition,
                       .fitsSingleLine)
        XCTAssertEqual(Engine.layout(follow, language: .ja, viewport: .ipadSplitCompact, level: .xLarge).disposition,
                       .useShortLabelFallback)
    }

    func testUnbreakableLatinWordCountsAsOverflow() throws {
        let narrow = try slot("lineNameNarrowCard")
        // A single word wider than the card cannot wrap, whatever the line count.
        let result = Engine.layout(narrow, full: "Karasumakarasumakarasuma", short: "Karasumakarasumakarasuma",
                                   viewport: .ipadSplitCompact, level: .defaultLarge)
        XCTAssertEqual(result.disposition, .truncatedViolation)
    }

    // MARK: - Contrast

    func testSRGBTable() {
        let table = Registry.sRGBLinearPermyriad
        XCTAssertEqual(table.count, 256)
        XCTAssertEqual(table.first, 0)
        XCTAssertEqual(table.last, 10_000)
        for (lower, higher) in zip(table, table.dropFirst()) {
            XCTAssertLessThan(lower, higher)
        }
        XCTAssertEqual(table[10], 30, "the linear segment: 10 / 255 / 12.92")
        XCTAssertEqual(table[128], 2_159)
    }

    func testContrastExactThresholds() {
        XCTAssertEqual(Engine.contrast(foregroundRGB: 0x000000, backgroundRGB: 0xFFFFFF, textClass: .normalText).ratioX100, 2_100)
        XCTAssertEqual(Engine.contrast(foregroundRGB: 0xFFFFFF, backgroundRGB: 0x000000, textClass: .normalText).ratioX100, 2_100)
        XCTAssertEqual(Engine.contrast(foregroundRGB: 0xFFFFFF, backgroundRGB: 0xFFFFFF, textClass: .normalText).ratioX100, 100)
        let justPassing = Engine.contrast(foregroundRGB: 0x767676, backgroundRGB: 0xFFFFFF, textClass: .normalText)
        XCTAssertEqual(justPassing.ratioX100, 454)
        XCTAssertTrue(justPassing.passes)
        let justFailing = Engine.contrast(foregroundRGB: 0x777777, backgroundRGB: 0xFFFFFF, textClass: .normalText)
        XCTAssertEqual(justFailing.ratioX100, 447)
        XCTAssertFalse(justFailing.passes)
        let largePassing = Engine.contrast(foregroundRGB: 0x949494, backgroundRGB: 0xFFFFFF, textClass: .largeTextOrIcon)
        XCTAssertEqual(largePassing.summary, "contrastPass;ratio=303;min=300")
        let largeFailing = Engine.contrast(foregroundRGB: 0x959595, backgroundRGB: 0xFFFFFF, textClass: .largeTextOrIcon)
        XCTAssertEqual(largeFailing.summary, "contrastViolation;ratio=299;min=300")
        let lightGray = Engine.contrast(foregroundRGB: 0x98999A, backgroundRGB: 0xFFFFFF, textClass: .largeTextOrIcon)
        XCTAssertFalse(lightGray.passes, "2.85 : 1 fails even as large text")
    }

    func testEveryControlColourPassesInBothModes() {
        for slot in Registry.slots {
            for pair in [slot.light, slot.dark] {
                let result = Engine.contrast(foregroundRGB: pair.foregroundRGB, backgroundRGB: pair.backgroundRGB,
                                             textClass: slot.contrastClass)
                XCTAssertTrue(result.passes, "\(slot.id) \(result.summary)")
            }
        }
    }

    // MARK: - Language hygiene

    func testPlaceholdersAreCaught() {
        for text in ["TODO", "購買 FIXME", "%@を購入", "%d 列車", "%1$@ 站", "{name} を購入", "TBD"] {
            XCTAssertTrue(Engine.hygiene(language: .ja, text: text).contains(.placeholderLeak), text)
        }
        XCTAssertEqual(Engine.hygiene(language: .en, text: "50% off"), [])
        XCTAssertEqual(Engine.hygiene(language: .zhHant, text: "九折 50%"), [])
        XCTAssertEqual(Engine.hygiene(language: .en, text: ""), [.missingTranslation])
    }

    func testInternalNamesAndEnglishInChineseAndJapaneseAreCaught() {
        XCTAssertEqual(Engine.hygiene(language: .en, text: "Open realLineDepot"), [.internalIdentifier])
        XCTAssertEqual(Engine.hygiene(language: .en, text: "tile_id missing"), [.internalIdentifier])
        XCTAssertEqual(Engine.hygiene(language: .en, text: "map.tile"), [.internalIdentifier])
        XCTAssertEqual(Engine.hygiene(language: .zhHant, text: "購買 Line"), [.untranslatedLatin])
        XCTAssertEqual(Engine.hygiene(language: .ja, text: "路線を Buy"), [.untranslatedLatin])
        XCTAssertEqual(Engine.hygiene(language: .zhHant, text: "開啟 realLineDepot"), [.internalIdentifier, .untranslatedLatin])
        XCTAssertEqual(Engine.hygiene(language: .ja, text: "JR 東海道本線"), [])
        XCTAssertEqual(Engine.hygiene(language: .zhHant, text: "iPad 分割畫面"), [])
        XCTAssertEqual(Engine.hygiene(language: .zhHant, text: "08:12 快速 往千里中央"), [])
        XCTAssertEqual(Engine.hygieneSummary(language: .ja, text: "%@を購入"), "placeholderLeak")
    }

    func testEveryRegistryLabelIsClean() {
        for slot in Registry.slots {
            for language in AppStoreLayoutLanguage.allCases {
                let label = slot.label(for: language)
                XCTAssertEqual(Engine.hygiene(language: language, text: label.full), [], "\(slot.id) \(language)")
                XCTAssertEqual(Engine.hygiene(language: language, text: label.short), [], "\(slot.id) \(language)")
                XCTAssertLessThanOrEqual(Engine.measure(label.short).units, Engine.measure(label.full).units)
            }
        }
    }

    // MARK: - Standard cases and the decision

    /// The sixteen results, written out as the decision's table and the
    /// Python audit have them.
    private static let expectedCases: [String] = [
        "touchPass;width=6220;height=4800;gap=800",
        "fitsSingleLine;lines=1;text=5742;avail=5820",
        "wrapsWithinLineLimit;lines=2;text=26400;avail=25600",
        "wrapsWithinLineLimit;lines=2;text=28600;avail=25600",
        "useShortLabelFallback;lines=2;text=27740;avail=25600",
        "switchToVerticalStack;lines=1;text=6270;avail=35700",
        "useShortLabelFallback;lines=1;text=5265;avail=16350",
        "useShortLabelFallback;lines=1;text=5040;avail=16000",
        "truncatedViolation;lines=3;text=70785;avail=25600",
        "touchTargetTooSmall;width=4000;height=4000;gap=0",
        "touchGapTooSmall;width=4400;height=4400;gap=400",
        "contrastViolation;ratio=285;min=450",
        "contrastPass;ratio=1525;min=450",
        "contrastPass;ratio=2100;min=450",
        "contrastPass;ratio=454;min=450",
        "placeholderLeak",
    ]

    func testStandardCasesMatchWordForWord() {
        XCTAssertEqual(Engine.standardCaseMismatches(), [])
        XCTAssertEqual(Registry.standardCases.map(\.expected), Self.expectedCases)
        XCTAssertEqual(Registry.standardCases.map { Engine.evaluate($0.input) }, Self.expectedCases)
    }

    func testMatrixDigest() {
        let lines = Engine.matrixLines()
        XCTAssertEqual(lines.count, 12 * 4 * 7 * 3 + 12 * 2 + 12 * 3 * 2)
        XCTAssertEqual(Engine.digest(lines), Registry.matrixDigest)
        XCTAssertEqual(Engine.digest([]), Engine.digestOffsetBasis)
        XCTAssertEqual(Engine.digest(["a"]), 0xAF63_DC4C_8601_EC8C, "FNV-1a 64 of \"a\"")
    }

    func testDecisionAgreesWithTheRegistry() throws {
        let doc = try source("docs/decisions/1513.md")
        XCTAssertTrue(doc.hasPrefix("### 1513. App Store 1.0 無障礙動態字體（Dynamic Type）"))
        for item in Registry.standardCases {
            let row = doc.split(separator: "\n").first { $0.hasPrefix("| `\(item.id)` |") }
            XCTAssertEqual(row.map { $0.hasSuffix("| `\(item.expected)` |") }, true, item.id)
        }
        XCTAssertTrue(doc.contains(String(format: "0x%016llX", Registry.matrixDigest)))
        let pendingStart = try XCTUnwrap(doc.range(of: "## 7. 待定"))
        let pending = doc[pendingStart.upperBound...]
        for key in Registry.pendingKeys {
            XCTAssertTrue(pending.contains("- `\(key)`："), key)
        }
        for constant in Registry.constants {
            XCTAssertTrue(doc.contains("| `\(constant.key)` | \(constant.value) | `\(constant.provenance.rawValue)` |"), constant.key)
        }
    }

    func testPythonAuditPinsTheEngineFormulas() throws {
        let tool = try source("tools/ui-checks/a11y_trilingual_layout_audit.py")
        let engine = try source("Sources/GamePresentation/AppStoreA11yTrilingualLayoutEngine.swift")
        let start = try XCTUnwrap(tool.range(of: "FORMULA_PINS = ["))
        let end = try XCTUnwrap(tool.range(of: "\n]\n", range: start.upperBound..<tool.endIndex))
        let pins = tool[start.upperBound..<end.lowerBound].split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("\"") && $0.hasSuffix("\",") }
            .map { String($0.dropFirst().dropLast(2)) }
        XCTAssertGreaterThanOrEqual(pins.count, 15)
        for pin in pins {
            XCTAssertTrue(engine.contains(pin), pin)
        }
    }
}
