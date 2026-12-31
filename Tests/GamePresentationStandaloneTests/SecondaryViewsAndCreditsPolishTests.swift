import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1956: the data sources page is whole in the three languages, and
/// the train roster, the train types, the finance charts and the monthly
/// report keep their touch areas, their dark colours and their columns with
/// larger text. The app target does not compile on Linux, so what only the
/// views hold is read from their source.
final class SecondaryViewsAndCreditsPolishTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func view(_ name: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/\(name).swift"), encoding: .utf8)
    }

    private func block(from opening: String, to closing: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let end = try XCTUnwrap(text.range(of: closing, range: start.upperBound..<text.endIndex), closing)
        return String(text[start.lowerBound..<end.lowerBound])
    }

    private func credit(_ id: String, in language: DisplayLanguage) throws -> DataSourceCredit {
        try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == id }, id)
    }

    // MARK: - The data sources page

    /// C-P1-10: who recorded the rain and the thunder, under what licence
    /// and where, and that the recordings themselves are not played.
    func testTheWeatherRecordingsAreCreditedInJapanese() throws {
        let notice = try credit("weatherSound", in: .japanese).notice
        for recording in DataSourceCredits.weatherRecordings {
            XCTAssertTrue(notice.contains(recording.title), "\(recording.title): \(notice)")
        }
        for words in ["Wu, Tsan-Cheng による録音", "CC BY 3.0 に基づき", "radio aporee ::: maps", "録音そのものは再生せず"] {
            XCTAssertTrue(notice.contains(words), "\(words): \(notice)")
        }
        XCTAssertFalse(notice.contains("all by"), notice)
        XCTAssertFalse(notice.contains("under CC"), notice)
    }

    /// C-P1-11: the National Land Survey of Finland's data in Japanese:
    /// whose, which, of when, and the licence.
    func testTheFinnishSurveyIsCreditedInJapanese() throws {
        for id in ["rovaniemiBuildings", "rovaniemiTerrain"] {
            let notice = try credit(id, in: .japanese).notice
            XCTAssertTrue(notice.contains("フィンランド国立土地測量局（Maanmittauslaitos）"), notice)
            XCTAssertTrue(notice.contains("クリエイティブ・コモンズ 表示 4.0"), notice)
            XCTAssertTrue(notice.contains("のデータを含みます"), notice)
            XCTAssertFalse(notice.contains("Contains data"), notice)
            XCTAssertFalse(notice.contains("National Land Survey"), notice)
        }
        let buildings = try credit("rovaniemiBuildings", in: .japanese).notice
        for words in ["地形データベース", "3D建物（2022年）", "OpenStreetMap contributors", "ODbL"] {
            XCTAssertTrue(buildings.contains(words), "\(words): \(buildings)")
        }
    }

    /// The notice the Copernicus DEM's licence words itself, shown as it is
    /// in every language.
    private static let wordedByItsLicence: Set<String> = ["copernicusDEM"]
    /// The credit line OpenFreeMap asks for, word for word.
    private static let openFreeMapLine = "OpenFreeMap © OpenMapTiles Data from OpenStreetMap"

    /// Every credit is in all three languages, with the same links; no
    /// sentence of the page falls back to English in Japanese.
    func testEveryCreditIsWholeInThreeLanguages() throws {
        let english = DataSourceCredits.sections(in: .english)
        for language in [DisplayLanguage.traditionalChinese, .japanese] {
            let sections = DataSourceCredits.sections(in: language)
            XCTAssertEqual(sections.map(\.id), english.map(\.id))
            for (section, original) in zip(sections, english) {
                XCTAssertEqual(section.credits.map(\.id), original.credits.map(\.id))
                for (credit, source) in zip(section.credits, original.credits) {
                    let place = "\(language) \(credit.id)"
                    XCTAssertFalse(credit.title.isEmpty, place)
                    XCTAssertEqual(credit.detail.isEmpty, source.detail.isEmpty, place)
                    XCTAssertEqual(credit.notice.isEmpty, source.notice.isEmpty, place)
                    XCTAssertEqual(credit.links.map(\.url), source.links.map(\.url), place)
                    var texts = [(credit.detail, source.detail)]
                    if Self.wordedByItsLicence.contains(credit.id) {
                        XCTAssertEqual(credit.notice, source.notice, "\(place): the licence's own words")
                    } else {
                        texts.append((credit.notice, source.notice))
                    }
                    for (text, from) in texts where !from.isEmpty {
                        XCTAssertNotEqual(text, from, "\(place) is the English")
                        XCTAssertTrue(Self.isEastAsian(text), "\(place): \(text)")
                        XCTAssertFalse(text.contains("{0}") || text.contains("{1}"), "\(place): \(text)")
                    }
                }
            }
        }
    }

    /// No sentence of the Japanese page opens with a clause left in
    /// English, as the Finnish survey's did ("Contains data from …").
    func testNoJapaneseCreditKeepsAnEnglishClause() {
        let clauses = ["Contains data", "Contains information", "under the ", "licensed under", " used under", "Data from", " all by ", "The game "]
        for credit in DataSourceCredits.sections(in: .japanese).flatMap(\.credits) where !Self.wordedByItsLicence.contains(credit.id) {
            let notice = credit.notice.replacingOccurrences(of: Self.openFreeMapLine, with: "")
            for clause in clauses {
                XCTAssertFalse(credit.detail.contains(clause), "\(credit.id): \(clause)")
                XCTAssertFalse(notice.contains(clause), "\(credit.id): \(clause)")
            }
        }
    }

    private static func isEastAsian(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    // MARK: - The roster's sizes

    func testTheRosterIsAsItWasAtTheStandardTextSize() {
        for scale in [0.8, 1, .nan, -.infinity] {
            XCTAssertEqual(TrainRosterLayout.rowHeight(compact: false, textScale: scale), 44)
            XCTAssertEqual(TrainRosterLayout.rowHeight(compact: true, textScale: scale), 26)
            XCTAssertEqual(TrainRosterLayout.axisHeight(textScale: scale), 24)
            XCTAssertEqual(TrainRosterLayout.nameWidth(base: 104, textScale: scale, tableWidth: 377), 104)
        }
    }

    /// The rows hold their lines of text at every size up to the largest,
    /// where they stop growing.
    func testTheRowsGrowWithTheText() {
        var last = 0.0
        for scale in stride(from: 1.0, through: TrainRosterLayout.largestTextScale, by: 0.05) {
            let full = TrainRosterLayout.rowHeight(compact: false, textScale: scale)
            // A caption (16 a line) and a caption 2 (13).
            XCTAssertGreaterThanOrEqual(full, 29 * scale + 15, "\(scale)")
            XCTAssertGreaterThanOrEqual(TrainRosterLayout.rowHeight(compact: true, textScale: scale), 16 * scale + 10, "\(scale)")
            XCTAssertGreaterThanOrEqual(TrainRosterLayout.axisHeight(textScale: scale), 13 * scale + 11, "\(scale)")
            XCTAssertGreaterThanOrEqual(full, last)
            XCTAssertEqual(full, full.rounded(), "whole points, so the names keep level with the boxes")
            last = full
        }
        XCTAssertEqual(TrainRosterLayout.rowHeight(compact: false, textScale: 3), last)
    }

    /// The names take more of the table with larger text, and leave the
    /// hours the larger part.
    func testTheNamesLeaveTheHoursTheLargerPart() {
        XCTAssertEqual(TrainRosterLayout.nameWidth(base: 104, textScale: 1.75, tableWidth: 377), 169)
        XCTAssertEqual(TrainRosterLayout.nameWidth(base: 150, textScale: 1.75, tableWidth: 1_000), 262)
        XCTAssertEqual(TrainRosterLayout.nameWidth(base: 104, textScale: 1.75, tableWidth: 120), 104, "never under the standard")
    }

    /// A finger finds the row it is on when the rows have grown.
    func testTheRowUnderTheFingerWithLargerText() {
        let axis = TrainRosterLayout.axisHeight(textScale: 1.75)
        let row = TrainRosterLayout.rowHeight(compact: false, textScale: 1.75)
        XCTAssertNil(TrainRosterDrag.row(atY: axis - 1, axisHeight: axis, rowHeight: row, rows: 3))
        for index in 0..<3 {
            XCTAssertEqual(TrainRosterDrag.row(atY: axis + row * (Double(index) + 0.5), axisHeight: axis, rowHeight: row, rows: 3), index)
        }
    }

    /// Four figures side by side, two from the first larger size, one at
    /// the largest accessibility sizes.
    func testTheTrainTypesFiguresGoUnderEachOther() {
        XCTAssertEqual([0.9, 1, 1.19, 1.44, 1.75, 2, 2.5, .nan].map(RollingStockCatalog.figureColumns(textScale:)), [4, 4, 2, 2, 2, 2, 1, 4])
    }

    // MARK: - The views

    /// No fixed grey, white or black, and not the map's own dark ground,
    /// which stayed indigo when the panels went slate (decision 1945).
    func testTheSecondaryViewsTakeTheirColoursFromTheTheme() throws {
        for name in ["TrainRosterView", "RollingStockCatalogView", "FinanceCompositionChart", "FinanceTrendCharts", "MonthlyReport", "YearEndReport", "DataSourcesView"] {
            let text = try view(name)
            for fixed in ["Color.white", "Color.black", "Color.gray", "Color(white:", "Color(red:", "foregroundStyle(.white)", "foregroundStyle(.black)", "foregroundStyle(.gray)", "Palette.markerFill"] {
                XCTAssertFalse(text.contains(fixed), "\(name): \(fixed)")
            }
        }
    }

    /// A late trip's corner shows on its box in the dark: the pale ink on
    /// the pale warning was 1.44:1.
    func testTheLateCornerShowsInTheDark() throws {
        let roster = try view("TrainRosterView")
        XCTAssertTrue(roster.contains("context.fill(corner, with: .color(Theme.onAccent))"))
        let theme = try view("Theme")
        func dark(_ name: String) throws -> UInt32 {
            let line = try XCTUnwrap(theme.components(separatedBy: "\n").first { $0.contains("static let \(name) = dynamic(") }, name)
            let value = try XCTUnwrap(line.range(of: "dark: 0x"))
            return try XCTUnwrap(UInt32(line[value.upperBound...].prefix(6), radix: 16))
        }
        func luminance(_ rgb: UInt32) -> Double {
            func linear(_ shift: UInt32) -> Double {
                let value = Double((rgb >> shift) & 0xFF) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        }
        let corner = luminance(try dark("onAccent")), box = luminance(try dark("warning"))
        XCTAssertGreaterThanOrEqual((max(corner, box) + 0.05) / (min(corner, box) + 0.05), 3, "WCAG 1.4.11")
    }

    func testTheSmallControlsAre44PointsToTheFinger() throws {
        let catalog = try view("RollingStockCatalogView")
        let affordable = try block(from: "private func affordableToggle", to: "private func listColumn", in: catalog)
        // 36 and the button style's 4 above and below.
        XCTAssertTrue(affordable.contains(".frame(minHeight: 36)"))
        XCTAssertTrue(affordable.contains("ThemeSelectableButtonStyle"))
        XCTAssertTrue(try view("Theme").contains("""
                configuration.label
                    .padding(.vertical, 4)
        """))
        let slice = try block(from: "private struct CompositionSliceRow", to: ".buttonStyle(.plain)", in: try view("FinanceCompositionChart"))
        XCTAssertTrue(slice.contains(".frame(minHeight: 44)"))
        let link = try block(from: "Link(destination: url)", to: ".buttonStyle(.borderless)", in: try view("DataSourcesView"))
        XCTAssertTrue(link.contains("minHeight: 44"))
        XCTAssertTrue(link.contains(".contentShape(Rectangle())"))
    }

    func testTheArrowsAndTheLockAreSaidAloud() throws {
        let catalog = try view("RollingStockCatalogView")
        XCTAssertTrue(catalog.contains(#"identifier: "catalog.previous""#))
        XCTAssertTrue(catalog.contains(#"identifier: "catalog.next""#))
        XCTAssertTrue(catalog.contains(".accessibilityValue(Text(verbatim: session.world.lessonUnlockText(for: other.type, in: language) ?? \"\"))"))
        XCTAssertTrue(try view("DataSourcesView").contains(#".accessibilityIdentifier("dataSources.done")"#))
    }

    /// The roster's text stops where its rows do.
    func testTheRostersTextAndRowsStopTogether() throws {
        let roster = try view("TrainRosterView")
        XCTAssertTrue(roster.contains(".dynamicTypeSize(...DynamicTypeSize.accessibility1)"))
        XCTAssertTrue(roster.contains("TrainRosterLayout.textScale("))
        XCTAssertFalse(roster.contains("TrainRosterLayout.fullRowHeight"), "the rows' heights go through rowHeight(compact:textScale:)")
    }
}
