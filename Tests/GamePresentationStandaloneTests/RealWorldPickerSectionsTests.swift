import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2594: the real-world map picker's tabs. In every one the starts
/// that count towards achievements come first and a whole map, which does
/// not, only in the last section; each region has its tab and its place on
/// the map; and typing lists the matches of every region.
final class RealWorldPickerSectionsTests: XCTestCase {
    /// The maps offered today: every one but Tokyo's, which is not open.
    private static let maps: [OverseasMap] = [.hongKong, .rovaniemi, .fukuoka, .kansai]

    private static func start(_ map: OverseasMap, _ index: Int, _ name: String) -> OverseasStartRow {
        let id = "realWorld.overseas.\(map.rawValue)"
        return OverseasStartRow(city: map, start: index, id: index == 0 ? id : "\(id).start.\(index)", name: name, summary: "")
    }

    private static func region(_ map: OverseasMap, closed: String? = nil) -> RealWorldPickerRegion {
        let name = map.pickerName(in: .traditionalChinese)
        let places: [String] = switch map {
        case .fukuoka: ["福岡", "佐賀", "熊本", "長崎", "鹿兒島", "下關", "大分", "宮崎"]
        case .kansai: ["大阪", "京都", "神戶", "奈良", "大津", "和歌山"]
        default: []
        }
        let starts = places.isEmpty ? [start(map, 0, name)] : places.enumerated().map { start(map, $0.offset, "\(name)：從\($0.element)開始") }
        return RealWorldPickerRegion(row: OverseasMapRow(city: map, closed: closed), starts: starts)
    }

    private let regions = maps.map { region($0) }
    private var tabs: [RealWorldPickerTab] { RealWorldPickerTab.all(offering: Self.maps) }

    private func items(_ sections: [RealWorldPickerSection]) -> [RealWorldPickerItem] { sections.flatMap(\.items) }

    // MARK: - The tabs

    func testTheFiveRegionsAreTabsInOrderAndThePickerOpensAtTaiwan() {
        XCTAssertEqual(tabs, [.taiwan, .overseas(.hongKong), .overseas(.kansai), .overseas(.fukuoka), .overseas(.rovaniemi)])
        XCTAssertEqual(tabs.map { $0.title(in: .traditionalChinese) }, ["台灣", "香港", "京阪神", "九州・山口", "羅瓦涅米"])
        XCTAssertEqual(tabs.map { $0.title(in: .english) }, ["Taiwan", "Hong Kong", "Kansai", "Kyushu and Yamaguchi", "Rovaniemi"])
        XCTAssertEqual(RealWorldPickerTab.standard, .taiwan)
        XCTAssertEqual(tabs.map(\.accessibilityIdentifier), [
            "realWorld.tab.taiwan", "realWorld.tab.hongKong", "realWorld.tab.kansai", "realWorld.tab.fukuoka", "realWorld.tab.rovaniemi",
        ])
        for tab in tabs {
            XCTAssertNotEqual(tab.title(in: .japanese), "", tab.id)
        }
    }

    /// A map opened later gets its tab with no change here, and one the app
    /// does not offer has none.
    func testEveryMapOfferedGetsATabAndNoOther() {
        let all = RealWorldPickerTab.all(offering: OverseasMap.allCases)
        XCTAssertEqual(all.count, 1 + OverseasMap.allCases.count)
        XCTAssertEqual(Set(all).count, all.count)
        for map in OverseasMap.allCases { XCTAssertTrue(all.contains(.overseas(map)), map.rawValue) }
        XCTAssertEqual(Array(all.prefix(5)), tabs, "the later ones follow")
        XCTAssertEqual(RealWorldPickerTab.all(offering: []), [.taiwan])
    }

    func testEachTabsMapLooksAtItsOwnRegion() {
        // South, west, north and east of what each region's map holds.
        let bounds: [RealWorldPickerTab: (ClosedRange<Double>, ClosedRange<Double>)] = [
            .taiwan: (21.8...25.4, 119.3...122.1),
            .overseas(.hongKong): (22.27...22.34, 114.10...114.25),
            .overseas(.kansai): (34.69...35.02, 135.49...135.78),
            .overseas(.fukuoka): (33.4...33.9, 130.2...130.9),
            .overseas(.rovaniemi): (66.4...66.6, 25.5...25.9),
        ]
        for tab in tabs {
            guard let (latitudes, longitudes) = bounds[tab] else {
                XCTFail("\(tab.id) has no bounds here")
                continue
            }
            XCTAssertTrue(latitudes.contains(tab.focus.latitude), "\(tab.id): \(tab.focus)")
            XCTAssertTrue(longitudes.contains(tab.focus.longitude), "\(tab.id): \(tab.focus)")
        }
        for tab in RealWorldPickerTab.all(offering: OverseasMap.allCases) {
            XCTAssertTrue((10_000...400_000).contains(tab.focus.spanMetres), "\(tab.id): \(tab.focus)")
        }
        // Osaka and Kyoto are both in the Kansai tab's view.
        let kansai = RealWorldPickerTab.overseas(.kansai).focus
        for (latitude, longitude) in [(34.7025, 135.4960), (34.9858, 135.7588)] {
            XCTAssertLessThan(abs(latitude - kansai.latitude) * 111_000, kansai.spanMetres / 2)
            XCTAssertLessThan(abs(longitude - kansai.longitude) * 91_000, kansai.spanMetres / 2)
        }
    }

    /// Build Here builds on the square, which only Taiwan's tab has.
    func testOnlyTaiwansTabPlacesTheSquare() {
        XCTAssertEqual(tabs.filter(\.placesSquare), [.taiwan])
    }

    func testATabShowsWhyItsRegionCannotBeStarted() {
        XCTAssertNil(RealWorldPickerBadge(OverseasMapRow(city: .hongKong, closed: nil)))
        XCTAssertEqual(RealWorldPickerBadge(OverseasMapRow(city: .hongKong, closed: "x")), .locked)
        XCTAssertEqual(RealWorldPickerBadge(OverseasMapRow(city: .kansai, closed: "x", waitsForDownload: true)), .notDownloaded)
        XCTAssertEqual(RealWorldPickerBadge.locked.symbol, "lock.fill")
        XCTAssertEqual(RealWorldPickerBadge.notDownloaded.symbol, "arrow.down.circle")
    }

    // MARK: - What a tab lists

    func testTaiwansListBeginsWithStartsThatCountAndNotTheWholeOfTaiwan() throws {
        let sections = RealWorldPickerSections.browsing(.taiwan, regions: regions)
        XCTAssertEqual(sections.map(\.kind), [.standardStarts, .railwayStations, .elsewhere, .unrankedWholeMap])
        guard case .placeGroup(let group)? = items(sections).first else { return XCTFail("Taiwan's places come first") }
        XCTAssertEqual(group.id, "country-TW")
        XCTAssertEqual(group.places.count, 22)
        XCTAssertEqual(sections.last?.items, [.wholeTaiwan])
    }

    /// The places games were started at before come above, for one tap.
    func testTaiwansRecentPlacesComeFirst() {
        let recent = [RealWorldPlace.standard.anchor]
        let sections = RealWorldPickerSections.browsing(.taiwan, regions: regions, recent: recent)
        XCTAssertEqual(sections.first?.kind, .recent)
        XCTAssertEqual(items(sections).first?.id, "recent.0")
        XCTAssertEqual(items(sections).first?.isWholeMap, false)
        for region in regions {
            XCTAssertFalse(RealWorldPickerSections.browsing(region.tab, regions: regions, recent: recent).contains { $0.kind == .recent })
        }
    }

    func testARegionsTabListsItsOwnStartsAndThenItsWholeMap() throws {
        for region in regions {
            let map = region.row.city
            let sections = RealWorldPickerSections.browsing(region.tab, regions: regions)
            XCTAssertEqual(sections.first?.kind, .standardStarts, map.rawValue)
            XCTAssertEqual(sections.first?.items.map(\.id), region.starts.map(\.id), map.rawValue)
            if map == .rovaniemi {
                XCTAssertEqual(sections.map(\.kind), [.standardStarts], "Rovaniemi has one start, and no whole map apart from it")
            } else {
                XCTAssertEqual(sections.map(\.kind), [.standardStarts, .unrankedWholeMap], map.rawValue)
                XCTAssertEqual(sections.last?.items, [.wholeOverseas(region.row)], map.rawValue)
            }
            XCTAssertLessThanOrEqual(items(sections).count, 9, "\(map.rawValue): a short list")
        }
        XCTAssertEqual(RealWorldPickerSections.browsing(.overseas(.tokyo), regions: regions), [], "not offered")
    }

    /// Whatever is shown, a whole map is in the last section alone, and that
    /// section holds nothing else.
    func testWholeMapsAreOnlyEverInTheLastSection() {
        let browsed = tabs.map { RealWorldPickerSections.browsing($0, regions: regions, recent: [RealWorldPlace.standard.anchor]) }
        let searched = ["台灣", "Taiwan", "香港", "日本", "九州", "a", "zzz"].map { RealWorldPickerSections.searching($0, regions: regions) }
        for sections in browsed + searched {
            for section in sections.dropLast() {
                XCTAssertNotEqual(section.kind, .unrankedWholeMap)
                XCTAssertFalse(section.items.contains(where: \.isWholeMap), "\(section.kind)")
            }
            if let last = sections.last {
                XCTAssertEqual(last.kind == .unrankedWholeMap, last.items.contains(where: \.isWholeMap))
                if last.kind == .unrankedWholeMap { XCTAssertTrue(last.items.allSatisfy(\.isWholeMap)) }
            }
            XCTAssertEqual(sections.first.map { $0.kind == .unrankedWholeMap }, false)
        }
        let whole = browsed.flatMap { items($0) }.filter(\.isWholeMap).map(\.id)
        XCTAssertEqual(whole, [
            "realWorld.wholeTaiwan", "realWorld.overseas.hongKong.whole", "realWorld.overseas.kansai.whole", "realWorld.overseas.fukuoka.whole",
        ], "each once, in its own region's tab")
    }

    /// Every row the one long list had is in some tab, once, under the
    /// identifier it had.
    func testEveryRowKeepsItsIdentifier() throws {
        let ids = tabs.flatMap { items(RealWorldPickerSections.browsing($0, regions: regions)) }.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Set(ids), Set(
            RealWorldPlace.groups.map { "placeGroup.\($0.id)" } + regions.flatMap(\.starts).map(\.id)
                + ["realWorld.wholeTaiwan"] + ["hongKong", "kansai", "fukuoka"].map { "realWorld.overseas.\($0).whole" }
        ))
        let picker = try source("RailwayGameApp/Views/RealWorldPicker.swift")
        for id in [
            "realWorld.start", "realWorld.confirmFirstMap", "realWorld.map", "realWorld.locationTrace", "realWorld.middle",
            "realWorld.myLocation", "realWorld.locationMessage", "realWorld.locationMessage.close", "realWorld.firstMapHint",
            "realWorld.placementHint", "realWorld.area", "realWorld.places", "railway.\\(system.id)", "station.\\(station.id)",
        ] {
            XCTAssertTrue(picker.contains("accessibilityIdentifier(\"\(id)\")"), id)
        }
        XCTAssertTrue(picker.contains("id: \"place.\\(place.id)\""), "the places in a group")
        let hongKong = RealWorldPickerSections.browsing(.overseas(.hongKong), regions: regions)
        XCTAssertEqual(hongKong.first?.titleIdentifier, "realWorld.overseasMaps")
    }

    // MARK: - The headings

    func testTheHeadingsSayWhatCounts() {
        let sections = RealWorldPickerSections.browsing(.taiwan, regions: regions)
        let starts = sections[0], whole = sections[3]
        XCTAssertEqual(starts.title(countsFeats: true, in: .traditionalChinese), "標準開局（計成就與排名）")
        XCTAssertEqual(starts.title(countsFeats: false, in: .traditionalChinese), "標準開局")
        XCTAssertEqual(whole.title(countsFeats: true, in: .traditionalChinese), "自由全開（不計成就與排名）")
        XCTAssertEqual(whole.title(countsFeats: true, in: .english), "Whole map (unranked)")
        XCTAssertEqual(whole.title(countsFeats: true, in: .japanese), "全開放（実績・ランキング対象外）")
        for section in sections {
            for counts in [true, false] {
                guard let english = section.title(countsFeats: counts, in: .english) else { continue }
                XCTAssertNotEqual(section.title(countsFeats: counts, in: .japanese), english, "\(section.kind) has no Japanese")
            }
        }
    }

    /// The heading promises achievements only where the options allow them.
    func testTheOptionsSayWhetherAchievementsCount() {
        var options = NewGameOptions()
        XCTAssertTrue(options.countsFeats)
        options.funds = .unlimited
        XCTAssertFalse(options.countsFeats)
        options.funds = .standard
        options.worldRules.constructionCostMultiplierPermille = 500
        XCTAssertFalse(options.countsFeats)
    }

    // MARK: - The search

    func testTypingAnythingSearchesEveryRegion() {
        XCTAssertFalse(RealWorldPickerSections.isSearching(""))
        XCTAssertFalse(RealWorldPickerSections.isSearching("  "))
        XCTAssertTrue(RealWorldPickerSections.isSearching("京"))

        let kyoto = items(RealWorldPickerSections.searching("京都", regions: regions)).map(\.id)
        XCTAssertEqual(kyoto, ["match.kyoto", "realWorld.overseas.kansai.start.1"])
        let taipei = items(RealWorldPickerSections.searching("台北", regions: regions)).map(\.id)
        XCTAssertEqual(taipei, ["match.tra-taipei"])
        let hongKong = items(RealWorldPickerSections.searching("hong kong", regions: regions)).map(\.id)
        XCTAssertEqual(hongKong, ["match.hongkong", "realWorld.overseas.hongKong", "realWorld.overseas.hongKong.whole"],
                       "a region by its name in any language")
        XCTAssertEqual(items(RealWorldPickerSections.searching("全台灣", regions: regions)), [.wholeTaiwan])
        XCTAssertEqual(items(RealWorldPickerSections.searching("zzz", regions: regions)), [])
    }

    /// The stations' matches and the map's own results stand above the whole
    /// maps.
    func testTheMatchesTheViewFillsStandAboveTheWholeMaps() {
        XCTAssertEqual(RealWorldPickerSections.searching("香港", regions: regions).map(\.kind),
                       [.cities, .railwayStations, .standardStarts, .mapResults, .unrankedWholeMap])
        XCTAssertEqual(RealWorldPickerSections.searching("zzz", regions: regions).map(\.kind), [.railwayStations, .mapResults])
    }

    // MARK: - The view

    /// What the view does with the tabs, read as text: the app's target does
    /// not build on Linux.
    func testTheViewFollowsTheTabs() throws {
        let picker = try source("RailwayGameApp/Views/RealWorldPicker.swift")
        XCTAssertTrue(picker.contains("ScrollView(.horizontal, showsIndicators: false)"), "one row, however many regions")
        XCTAssertTrue(picker.contains(".frame(minWidth: 44, minHeight: 44)"))
        XCTAssertTrue(picker.contains("withAnimation(MotionRule.cameraFlight.layout(reduceMotion: reduceMotion))"))
        XCTAssertTrue(picker.contains(".disabled(anchor == nil || !tab.placesSquare)"), "Build Here only with the square")
        XCTAssertFalse(picker.contains("lineLimit(1)\n            .minimumScaleFactor"), "the names grow with the text size")
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }
}
