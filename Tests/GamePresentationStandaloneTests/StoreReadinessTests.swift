import Foundation
import GameCore
import GamePresentation
import XCTest

/// Decision 2065: what the App Store release needs of the words players
/// read: no entertainment company's trademark, each map's own data sources,
/// and three languages in the line panel.
final class StoreReadinessTests: XCTestCase {
    private static let trademarks = ["mickey", "米奇", "ミッキー", "disney", "迪士尼", "ディズニ"]

    private func assertClean(_ text: String, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        for word in Self.trademarks {
            XCTAssertFalse(text.lowercased().contains(word), "\(context): \(text)", file: file, line: line)
        }
        XCTAssertFalse(text.isEmpty, context, file: file, line: line)
    }

    func testTheGarageTheSightsAndTheBountiesNameNoTrademark() {
        for language in DisplayLanguage.allCases {
            for entry in Map3DShowcase.catalog {
                assertClean(entry.name(in: language), "\(entry.key) \(language)")
                let story = GarageTrainStories.story(for: entry.key)
                for text in [story.tagline, story.summary, story.route, story.era] + story.highlights {
                    assertClean(text.text(in: language), "\(entry.key) story \(language)")
                }
            }
            for spot in AttractionCatalog.allSpots {
                assertClean(language.text(spot.englishName, spot.name), "\(spot.id) \(language)")
            }
            for mission in ExplorationBounty.catalog {
                assertClean(mission.title(in: language), "\(mission.id) \(language)")
                assertClean(mission.description(in: language), "\(mission.id) \(language)")
                if case .stations(let stops, _) = mission.requirement {
                    for stop in stops { assertClean(stop.name(in: language), "\(mission.id) \(language)") }
                }
            }
        }
    }

    /// The theme park's new name in each language, under its old id.
    func testTheThemeParkIsNamedByItsBay() throws {
        let park = try XCTUnwrap(AttractionCatalog.hongKongSpots.first { $0.id == "hk03" })
        XCTAssertEqual(DisplayLanguage.english.text(park.englishName, park.name), "Penny's Bay Theme Park")
        XCTAssertEqual(DisplayLanguage.traditionalChinese.text(park.englishName, park.name), "竹篙灣主題樂園")
        XCTAssertEqual(DisplayLanguage.japanese.text(park.englishName, park.name), "竹篙湾テーマパーク")
    }

    /// The bounty's stop shows the new name and still counts a stamp
    /// collected at the map's station, whichever of its names it has.
    func testTheBountyStillCountsTheStampOfTheResortsStation() throws {
        let mission = try XCTUnwrap(ExplorationBounty.catalog.first { $0.id == "hk-harbour-airport-branch" })
        guard case .stations(let stops, _) = mission.requirement else { return XCTFail("a mission of stations") }
        XCTAssertEqual(stops.last?.key, "迪士尼", "the stop's key is the map's station, as before")
        for (key, chinese, english) in [("迪士尼", "迪士尼", "Disneyland Resort"), ("disneylandresort", "Disneyland Resort", "Disneyland Resort")] {
            let stamp = StationStamp(key: key, chinese: chinese, english: english, system: "hkmtr", earned: Date(timeIntervalSince1970: 1_795_000_000))
            let progress = ExplorationBounty.evaluate(mission, world: nil, stamps: [stamp])
            XCTAssertEqual(progress.matchedStopKeys, ["迪士尼"], key)
        }
    }

    // MARK: - Each map's own sources

    private static let maps: [(name: String, anchor: GeoAnchor?, own: [DisplayLanguage: String])] = [
        ("Hong Kong", GeoAnchor(latitudeDegrees: 22.3542, longitudeDegrees: 114.1375),
         [.english: "LandsD / CSDI", .traditionalChinese: "地政總署 / CSDI", .japanese: "地政総署 / CSDI"]),
        ("Kyushu", GeoAnchor(latitudeDegrees: 33.62, longitudeDegrees: 130.385),
         [.english: "GSI", .traditionalChinese: "國土地理院", .japanese: "国土地理院"]),
        ("Kansai", GeoAnchor(latitudeDegrees: 34.975, longitudeDegrees: 135.73),
         [.english: "GSI", .traditionalChinese: "國土地理院", .japanese: "国土地理院"]),
        ("Rovaniemi", GeoAnchor(latitudeDegrees: 66.5, longitudeDegrees: 25.73),
         [.english: "MML · Fintraffic", .traditionalChinese: "MML · Fintraffic", .japanese: "MML · Fintraffic"]),
    ]
    private static let taiwansOwn = ["MOI", "內政部", "内政部", "TDX", "Copernicus", "WorldCover"]

    func testAMapOutsideTaiwanCreditsItsOwnSourcesAndNoneOfTaiwans() throws {
        for map in Self.maps {
            let anchor = try XCTUnwrap(map.anchor, map.name)
            for language in DisplayLanguage.allCases {
                let own = try XCTUnwrap(map.own[language])
                let credits = [
                    DataSourceCredits.map3DPhoto(at: anchor, in: language),
                    DataSourceCredits.mapCorner(baseMap: true, railways: false, at: anchor, in: language),
                    DataSourceCredits.mapCorner(baseMap: true, railways: true, at: anchor, in: language),
                    DataSourceCredits.mapCorner(baseMap: false, railways: true, at: anchor, in: language),
                ]
                for credit in credits {
                    XCTAssertTrue(credit.contains("© OpenStreetMap"), "\(map.name): \(credit)")
                    XCTAssertTrue(credit.contains(own), "\(map.name): \(credit)")
                    for word in Self.taiwansOwn { XCTAssertFalse(credit.contains(word), "\(map.name): \(credit)") }
                    for other in Self.maps where other.own[language] != own {
                        XCTAssertFalse(credit.contains(other.own[language] ?? ""), "\(map.name): \(credit)")
                    }
                }
                XCTAssertTrue(credits[1].hasPrefix("© OpenMapTiles"), "the base map's schema asks for its credit")
                XCTAssertFalse(credits[3].contains("OpenMapTiles"), "Apple's map and the postcard draw no tiles of it")
                XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: false, railways: false, at: anchor, in: language), "")
                // The 3D city models are Japan's; Overture's outlines are in
                // Kyushu's pack alone.
                XCTAssertEqual(credits[0].contains("PLATEAU"), ["Kyushu", "Kansai"].contains(map.name), credits[0])
                XCTAssertEqual(credits[0].contains("Overture Maps"), map.name == "Kyushu", credits[0])
            }
        }
    }

    func testTaiwansCreditsAreAsTheyWere() {
        let taipei = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)
        XCTAssertEqual(
            DataSourceCredits.map3DPhoto(at: taipei, in: .english),
            "© OpenStreetMap · Overture Maps · MOI DTM · Copernicus DEM · © ESA WorldCover · MOTC TDX"
        )
        XCTAssertEqual(
            DataSourceCredits.map3DPhoto(at: taipei, in: .traditionalChinese),
            "© OpenStreetMap · Overture Maps · 內政部 DTM · Copernicus DEM · © ESA WorldCover · 交通部 TDX"
        )
        XCTAssertEqual(DataSourceCredits.map3DPhoto(at: nil, in: .english), "")
    }

    /// The pack's own licences say whose data it is: a pack that takes up
    /// Overture's buildings needs them named on its photos too.
    func testThePacksLicencesAgreeWithThePhotosCredit() throws {
        for (folder, map) in [("hongkong", Self.maps[0]), ("fukuoka", Self.maps[1]), ("kansai", Self.maps[2]), ("rovaniemi", Self.maps[3])] {
            let data = try Data(contentsOf: Self.app.appendingPathComponent("Resources/MapPacks/\(folder)/pack.json"))
            let pack = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let licences = try XCTUnwrap(pack["licences"] as? [String: String])
            let credit = DataSourceCredits.map3DPhoto(at: try XCTUnwrap(map.anchor), in: .english)
            XCTAssertEqual(licences.keys.contains { $0.contains("Overture") }, credit.contains("Overture"), folder)
        }
    }

    // MARK: - The line panel

    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp")

    /// The trains of a line's service are read from the string catalog by
    /// this key; the catalog has it in Chinese and Japanese.
    func testTheLinePanelsTrainCountIsInThreeLanguages() throws {
        let panel = try String(contentsOf: Self.app.appendingPathComponent("Views/LinesPanel.swift"), encoding: .utf8)
        XCTAssertTrue(panel.contains(#"Text("\(summary.assigned) assigned · \(summary.running) on a trip")"#))
        let data = try Data(contentsOf: Self.app.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        let translations = try XCTUnwrap(strings["%lld assigned · %lld on a trip"]?["localizations"] as? [String: [String: Any]])
        for locale in ["zh-Hant", "ja"] {
            let value = try XCTUnwrap((translations[locale]?["stringUnit"] as? [String: String])?["value"], locale)
            XCTAssertEqual(value.components(separatedBy: "%lld").count, 3, "both numbers: \(value)")
            XCTAssertFalse(value.contains("assigned") || value.contains("trip"), value)
        }
    }
}
