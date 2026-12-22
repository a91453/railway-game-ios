import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class JapaneseInterpolationTests: XCTestCase {
    func testAircraftNamesIncludeTheSuffixOnceInTheButtonMessageAndCard() throws {
        var world = GameWorld.newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds,
                                      balance: 10_000_000_000_000, land: [], rules: .simple)
        world.setEconomyMode(.management)
        let session = GameSession(world: world, language: .japanese)
        let listing = try XCTUnwrap(session.airRouteListings.first { $0.airportName == "臺北松山機場" && $0.destination.name == "澎湖" })
        XCTAssertTrue(session.buyAirRoute(listing, size: .regional, frequency: .real))
        let id = try XCTUnwrap(session.world.airRoutes.first?.id)
        let names: [(AircraftSize, String)] = [
            (.commuter, "19席のコミューター機"), (.regional, "70席のターボプロップ機"),
            (.narrowBody, "ナローボディ機"), (.wideBody, "ワイドボディ機"),
        ]
        for (size, name) in names {
            XCTAssertEqual(DisplayLanguage.japanese.text("Fly \(size.name(in: .japanese))", ""), "\(name)にする")
            let price = try XCTUnwrap(session.airRouteChangePrice(id, size: size))
            session.setAirRouteSize(id, to: size)
            XCTAssertEqual(session.message?.text, "\(name)での運航に変更しました（\(price.moneyText)）。")
            let route = try XCTUnwrap(session.world.airRoute(id: id))
            XCTAssertEqual(session.airRouteCard(id)?.rows.first,
                           "1日片道\(route.departures)便（実際は\(route.realDepartures)便）· \(name)×\(route.aircraft)")
        }
    }

    func testCommercialZoningIsDistinctFromStationShops() throws {
        var world = try makeWorld(width: 20_480, height: 20_480)
        try world.setZone(.commercial, rows: 0...0, columns: 0...0)
        try world.setLand([LandCell(row: 0, column: 0, use: .commercial, residents: 0, jobs: 10)])
        let cell = try XCTUnwrap(world.cityCellInfo(atX: 100, y: 100))
        XCTAssertTrue(cell.lines(in: .english).contains("Zoned: Shops"))
        XCTAssertTrue(cell.lines(in: .traditionalChinese).contains("分區：商業區"))
        XCTAssertTrue(cell.lines(in: .japanese).contains("用途地域：商業"))
        let session = GameSession(world: world, language: .japanese)
        session.zoningZone = .commercial
        XCTAssertTrue(session.zoningHelpText.contains("用途を「商業」に指定"))
        session.zonedCellsAwaitingBuilding = [CellPosition(row: 0, column: 0)]
        session.noteZonedCellsBuiltOn()
        XCTAssertEqual(session.message?.text, "あなたが指定した用途地域に、都市が最初の建物を建てました：商業。")
        XCTAssertEqual(TranslationTable.japanese.translate("Station shops"), "駅ナカ店舗")
    }

    func testTutorialNamesTheBuildingToSelect() throws {
        let step = try XCTUnwrap(Lesson.ninthGuide.first { $0.id == "lesson.9.put" })
        let session = GameSession(world: try makeWorld(), language: .japanese)
        session.selectTool(.building)
        session.tutorial = Tutorial(steps: [step], over: session.world)
        XCTAssertEqual(session.tutorialHint?.text, "先にホテルをタップしてください。")
    }

    func testBuildingNameInBothConstructionMessagesTheQuoteAndTheSale() throws {
        var world = try makeWorld(width: 20_480, height: 20_480, balance: 100_000_000)
        let site = PlanPoint(x: 5_000, y: 5_000)
        let free = GameSession(world: world, language: .japanese)
        free.selectTool(.building)
        XCTAssertTrue(free.placeBuilding(at: site))
        XCTAssertEqual(free.message?.text, "住宅を建てました。")

        world.setEconomyMode(.management)
        let managed = GameSession(world: world, language: .japanese)
        managed.selectTool(.building)
        XCTAssertTrue(try XCTUnwrap(managed.buildingQuoteText).hasPrefix("住宅：建設費"))
        XCTAssertTrue(managed.placeBuilding(at: site))
        let paid = world.economy.balance - managed.world.economy.balance
        XCTAssertEqual(managed.message?.text, "住宅を\(paid.moneyText)で建てました。")
        managed.buildingMode = .sell
        XCTAssertTrue(managed.tapBuildingTool(at: site, reach: 500))
        XCTAssertEqual(managed.salePreviewLines.first, "住宅 #1 · 入居 0／11人（0%）")
    }

    func testConstructionIncludesTheDemolitionInTheSameLanguage() throws {
        var world = try makeWorld(width: 131_072, height: 98_304, balance: 1_000_000_000)
        try world.setLand([LandCell(row: 5, column: 5, use: .residential, residents: 1_000, jobs: 3)])
        world.setCityBuildings(true)
        world.setEconomyMode(.management)
        let cost = Money(993_792_000).moneyText
        let messages: [(DisplayLanguage, String)] = [
            (.english, "Built office block for \(cost), pulling down 1 city building."),
            (.traditionalChinese, "蓋好辦公大樓，花費 \(cost)，拆除城市建物 1 棟。"),
            (.japanese, "オフィスビルを\(cost)で建てました（市内の建物を1棟解体）。"),
        ]
        for (language, message) in messages {
            let session = GameSession(world: world, language: language)
            session.selectTool(.building)
            session.buildingKind = .office
            XCTAssertTrue(session.placeBuilding(at: PlanPoint(x: 22_528, y: 22_528)))
            XCTAssertEqual(session.message?.text, message)
        }
    }

    func testStationOffersAndCommandMessages() throws {
        var world = try makeWorld(width: 16_384, height: 6_144, balance: 1_000_000_000)
        let id = try world.buildStation(named: "大阪", at: PlanPoint(x: 2_560, y: 3_584)).id
        world.enableBuildingMaterials()
        try world.buildFreightFacility(at: id)
        let session = GameSession(world: world, language: .japanese)
        session.selectStation(id)
        XCTAssertEqual(StationExpansionCard(station: id, in: world)?.offerTitle(in: .japanese), "駅改良：コンコース拡張")
        let shops = try XCTUnwrap(StationCommerceCard(station: id, in: world))
        XCTAssertEqual(shops.offerTitle(in: .english), "Build a convenience store")
        XCTAssertEqual(shops.offerTitle(in: .traditionalChinese), "蓋便利商店")
        XCTAssertEqual(shops.offerTitle(in: .japanese), "コンビニを建てる")
        session.buildNextStationCommerce(at: id)
        XCTAssertEqual(session.message?.text, "大阪にコンビニができました（\(StationCommerceLevel.convenienceStore.price.moneyText)）。")
        XCTAssertEqual(StationCommerceCard(station: id, in: session.world)?.offerTitle(in: .japanese), "駅ナカ商店街にアップグレード")
        session.setSelectedStationChime(.metro)
        XCTAssertEqual(session.message?.text, "大阪のベルを乗換駅のベルにしました。")
        session.setSelectedStationChime(nil)
        XCTAssertEqual(session.message?.text, "大阪は自動のベルに戻りました：小駅のベル。")
        session.setSelectedStationDepartureMelody(.a)
        XCTAssertEqual(session.message?.text, "大阪の発車メロディをメロディ1にしました。")
        session.setSelectedStationOperationMode(.flowControl)
        XCTAssertEqual(session.message?.text, "大阪：入場規制。")
        session.setFreightProductAtSelectedStation(.materials)
        XCTAssertEqual(session.message?.text, "大阪のヤードは建材を出荷します。")
    }

    func testCurrencyAndNextRankNames() throws {
        let note = try XCTUnwrap(Money.currencyNoteText(in: .japanese, currency: .jpy))
        XCTAssertTrue(note.contains("日本円（¥）に換算"))
        XCTAssertEqual(CompanyRank(figures: CompanyFigures()).nextTitleText(in: .japanese), "あと40ポイントで駅員")
        XCTAssertEqual(CompanyRank(figures: CompanyFigures(stations: 40)).nextTitleText(in: .japanese), "あと40ポイントで出札主任")
    }

    func testKansaiCreditsIncludeKeihanAndNankai() throws {
        func lines(_ language: DisplayLanguage) throws -> DataSourceCredit {
            try XCTUnwrap(DataSourceCredits.kansaiSection(in: language).credits.first { $0.id == "kansaiLines" })
        }
        let english = try lines(.english)
        XCTAssertTrue(english.detail.contains("Keihan’s Main, Oto and Nakanoshima Lines and Nankai’s Main and Airport Lines"))
        XCTAssertTrue(english.notice.contains("Keihan Electric Railway, Nankai Electric Railway"))
        let chinese = try lines(.traditionalChinese)
        XCTAssertTrue(chinese.detail.contains("京阪本線・鴨東線與中之島線，以及南海本線與空港線"))
        XCTAssertTrue(chinese.notice.contains("京阪電氣鐵道、南海電氣鐵道"))
        let japanese = try lines(.japanese)
        XCTAssertTrue(japanese.detail.contains("京阪電鉄（京阪本線・鴨東線・中之島線）、南海電鉄（南海本線・空港線）"))
        XCTAssertTrue(japanese.notice.contains("京阪電気鉄道、南海電気鉄道"))
    }

    // Decision 1572: counts said with `cond ? "1 x" : "n xs"` are now two
    // `language.text` calls each, so the table has both.
    func testZoningMessagesAndCountsReadInJapanese() throws {
        let session = GameSession(world: try makeWorld(width: 131_072, height: 98_304), language: .japanese)
        session.selectTool(.building)
        session.buildingMode = .zone
        XCTAssertEqual(session.zonedCellsText, "用途地域 0マス")
        XCTAssertTrue(session.tapBuildingTool(at: PlanPoint(x: 5_000, y: 9_000), reach: 0))
        XCTAssertTrue(try XCTUnwrap(session.message?.text).hasPrefix("1マスを「住宅」に指定しました。"))
        XCTAssertEqual(session.zonedCellsText, "用途地域 1マス")
        session.zoningZone = .commercial
        XCTAssertTrue(session.endZoneDrag(from: PlanPoint(x: 5_000, y: 9_000), to: PlanPoint(x: 13_000, y: 17_000)))
        XCTAssertTrue(try XCTUnwrap(session.message?.text).hasPrefix("9マスを「商業」に指定しました。"))
        XCTAssertEqual(session.zonedCellsText, "用途地域 9マス")
        session.zoningZone = nil
        XCTAssertTrue(session.endZoneDrag(from: PlanPoint(x: 5_000, y: 9_000), to: PlanPoint(x: 9_000, y: 9_000)))
        XCTAssertEqual(session.message?.text, "2マスの用途地域を解除しました。")
        XCTAssertTrue(session.tapBuildingTool(at: PlanPoint(x: 13_000, y: 9_000), reach: 0))
        XCTAssertEqual(session.message?.text, "1マスの用途地域を解除しました。")
    }

    func testFerryBoatsFollowTheLanguage() {
        XCTAssertEqual(FerryText.boats(1, in: .english), "1 boat")
        XCTAssertEqual(FerryText.boats(3, in: .english), "3 boats")
        XCTAssertEqual(FerryText.boats(3, in: .traditionalChinese), "3 艘船")
        XCTAssertEqual(FerryText.boats(1, in: .japanese), "1隻")
        XCTAssertEqual(FerryText.boats(3, in: .japanese), "3隻")
        XCTAssertEqual(DisplayLanguage.japanese.text("\(FerryText.boats(3, in: .japanese)) now sail.", ""), "運航：3隻。")
    }

    func testCountsReadInJapanese() {
        XCTAssertEqual(MapClutter.badgeText(1, in: .japanese), "通知 1件")
        XCTAssertEqual(MapClutter.badgeText(3, in: .japanese), "通知 3件")
        XCTAssertEqual(MapClutter.badgeText(3, in: .english), "3 alerts")
        XCTAssertEqual(MapClutter.badgeText(3, in: .traditionalChinese), "3 則提醒")
        XCTAssertEqual(Train.carsText(1, in: .japanese), "1両")
        XCTAssertEqual(Train.carsText(6, in: .japanese), "6両")
        XCTAssertEqual(Train.carsText(6, in: .english), "6 cars")
        XCTAssertEqual(
            CloudSaves.waiting(uploads: 1, downloads: 2, needsUpdate: 0).footnote(in: .japanese),
            "1件のセーブがiCloudへのアップロード待ちです。オンラインになるとアップロードされます。 別の端末のセーブ2件をダウンロード中です。"
        )
        XCTAssertEqual(
            CloudSaves.waiting(uploads: 2, downloads: 0, needsUpdate: 0).footnote(in: .english),
            "2 saves are waiting to go up to iCloud; they go when you are online."
        )
    }

    func testHelpSearchFindsJapaneseTitles() {
        XCTAssertTrue(WhatsNew.shows(matching: "新機能"))
        XCTAssertTrue(WhatsNew.shows(matching: "最新アップデート"))
        XCTAssertTrue(DataSourcesEntry.shows(matching: "ライセンス"))
        XCTAssertTrue(DataSourcesEntry.shows(matching: "データ出典"))
        XCTAssertFalse(DataSourcesEntry.shows(matching: "存在しない語"))
    }
}
