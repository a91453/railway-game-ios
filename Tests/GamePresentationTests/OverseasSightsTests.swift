import Foundation
import GameCore
import GamePresentation
import XCTest

/// Decision 894: Hong Kong's, Finland's and Japan's sights, each country's
/// in a table of its own, on their maps and in older saves.
final class OverseasSightsTests: XCTestCase {
    private func ground(_ city: OverseasMap) throws -> OverseasGround {
        try OverseasGround(city: city, pack: try XCTUnwrap(HongKongRailwaysTests.pack(city)))
    }

    private let tables: [(OverseasMap, [AttractionCatalog.Spot], String)] = [
        (.hongKong, AttractionCatalog.hongKongSpots, "hk"),
        (.rovaniemi, AttractionCatalog.finlandSpots, "fi"),
        (.fukuoka, AttractionCatalog.kyushuSpots, "jp"),
        (.kansai, AttractionCatalog.kansaiSpots, "ks"),
    ]

    /// Each country's table: Taiwan's first, then Hong Kong's, Finland's
    /// and Japan's; every id and name once across them all.
    func testEachCountryHasATableOfItsOwn() {
        XCTAssertEqual(AttractionCatalog.byCountry.map(\.count), [217, 21, 10, 223])
        // Decision 2304: Kansai's after Kyushu's, whose numbers stay.
        XCTAssertEqual(AttractionCatalog.japanSpots.map(\.id), (1...148).map { $0 < 10 ? "jp0\($0)" : "jp\($0)" } + (1...75).map { $0 < 10 ? "ks0\($0)" : "ks\($0)" })
        XCTAssertLessThanOrEqual(AttractionCatalog.japanSpots.count, Tourism.maximumAttractions)
        XCTAssertEqual(AttractionCatalog.allSpots.map(\.id), AttractionCatalog.byCountry.flatMap { $0 }.map(\.id))
        XCTAssertEqual(Set(AttractionCatalog.allSpots.map(\.id)).count, AttractionCatalog.allSpots.count)
        XCTAssertEqual(Set(AttractionCatalog.allSpots.map(\.name)).count, AttractionCatalog.allSpots.count)
        XCTAssertEqual(Set(AttractionCatalog.allSpots.map(\.englishName)).count, AttractionCatalog.allSpots.count)
        for (_, spots, prefix) in tables {
            XCTAssertTrue(spots.allSatisfy { $0.id.hasPrefix(prefix) && (100...500).contains($0.stars) }, prefix)
        }
        XCTAssertEqual(AttractionCatalog.hongKongSpots.first?.name, "天壇大佛", "decision 880's first keeps its number")
    }

    /// A new game on each map holds all of its own country's sights and
    /// none of another's, two or three of them asking for a line.
    func testANewGameOnEachMapHoldsItsOwnCountrysSights() throws {
        for (city, spots, _) in tables {
            // As the player gets it: a map that grew (Japan's, to Kumamoto)
            // gets the sights of its new ground when the game opens.
            let world = AttractionCatalog.withSights(GameWorld.newOverseasGame(try ground(city)))
            let names = world.tourism?.attractions.map(\.englishName) ?? []
            // Decision 994: Japan's table covers three prefectures; a map
            // holds the ones inside its bounds, in the table's order.
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let inside = AttractionCatalog.attractions(in: frame, bounds: world.bounds, only: Set(spots.map(\.id))).map(\.englishName)
            XCTAssertEqual(Set(names), Set(inside), "\(city)")
            XCTAssertEqual(names.count, inside.count, "\(city)")
            if city == .fukuoka {
                XCTAssertTrue(Set(spots.prefix(13).map(\.englishName)).isSubset(of: Set(names)), "Fukuoka city's thirteen are all on the map")
                XCTAssertTrue(inside.contains("Kumamoto Castle"), "the map reaches Kumamoto")
                XCTAssertTrue(inside.contains("Hirado Castle"), "decision 997: the map reaches Hirado")
                XCTAssertTrue(inside.contains("Sakurajima"), "decision 1070: the map reaches Kagoshima")
                XCTAssertTrue(inside.contains("Cape Sata"), "decision 1070: the map reaches Cape Sata")
                XCTAssertTrue(inside.contains("Hagi Castle Ruins"), "decision 1115: the map reaches Hagi")
                XCTAssertTrue(inside.contains("Kintai Bridge"), "decision 1115: the map reaches Iwakuni")
                XCTAssertTrue(inside.contains("Hells of Beppu"), "decision 1128: Oita Prefecture's sights")
                XCTAssertTrue(inside.contains("Cape Toi"), "decision 1128: Miyazaki Prefecture's sights")
            } else {
                XCTAssertEqual(names, spots.map(\.englishName), "\(city)")
            }
            // Kansai's map is far wider: its starts are counted one by one
            // (``testEachKansaiStartHasAtMostThreeAlertedSights``).
            guard city != .kansai else { continue }
            let alerted = spots.filter { $0.stars >= GameWorld.alertedSightStars }.count
            XCTAssertTrue((2...3).contains(alerted), "\(city): \(alerted)")
        }
    }

    /// A Hong Kong game saved after decision 880, holding only the Tian
    /// Tan Buddha with a souvenir shop, keeps it as it is and gets the
    /// others after it; opened again it changes nothing.
    func testAnOlderHongKongSaveKeepsItsBuddhaAndGetsTheRest() throws {
        var world = GameWorld.newOverseasGame(try ground(.hongKong), balance: Money(100_000_000))
        world.setEconomyMode(.management)
        let buddha = try XCTUnwrap(world.tourism?.attractions.first)
        world.setTourism([buddha])
        try world.investInSouvenirShop(of: buddha.id)
        let shop = try XCTUnwrap(world.tourism?.attractions.first)
        XCTAssertEqual(shop.souvenir, 1)

        let opened = AttractionCatalog.withSights(world)
        let sights = try XCTUnwrap(opened.tourism?.attractions)
        XCTAssertEqual(sights.first, shop, "the Buddha keeps its number, shop and counts")
        XCTAssertEqual(sights.map(\.englishName), AttractionCatalog.hongKongSpots.map(\.englishName))
        XCTAssertEqual(sights.map(\.id.rawValue), Array(1...AttractionCatalog.hongKongSpots.count))
        XCTAssertEqual(AttractionCatalog.withSights(opened), opened)
    }

    /// Decision 2065: a Hong Kong save holds its theme park by the name it
    /// had. Loaded and opened now, the park has its new names, keeps its
    /// number, place, shop and counts, and gets no second one beside it.
    func testAnOlderHongKongSavesThemeParkTakesItsNewName() throws {
        var world = GameWorld.newOverseasGame(try ground(.hongKong), balance: Money(100_000_000))
        world.setEconomyMode(.management)
        world.setTourism(try XCTUnwrap(world.tourism?.attractions).map { sight in
            guard sight.englishName == "Penny's Bay Theme Park" else { return sight }
            return Attraction(id: sight.id, name: "香港迪士尼樂園", englishName: "Hong Kong Disneyland",
                              point: sight.point, kind: sight.kind, baseStars: sight.baseStars)
        })
        let old = try XCTUnwrap(world.tourism?.attractions.first { $0.englishName == "Hong Kong Disneyland" })
        try world.investInSouvenirShop(of: old.id)
        let save = try JSONEncoder().encode(SavedGame(world: world))
        let loaded = try JSONDecoder().decode(SavedGame.self, from: save).world

        let opened = AttractionCatalog.withSights(loaded)
        let before = try XCTUnwrap(loaded.tourism), after = try XCTUnwrap(opened.tourism)
        XCTAssertEqual(after.attractions.map(\.englishName), AttractionCatalog.hongKongSpots.map(\.englishName))
        XCTAssertEqual(after.attractions.map(\.name), AttractionCatalog.hongKongSpots.map(\.name))
        XCTAssertEqual(after.nextID, before.nextID)
        for (was, now) in zip(before.attractions, after.attractions) where was.id != old.id { XCTAssertEqual(was, now) }
        let was = try XCTUnwrap(before.attractions.first { $0.id == old.id })
        let now = try XCTUnwrap(after.attractions.first { $0.id == old.id })
        XCTAssertEqual(now.souvenir, 1)
        XCTAssertEqual([now.yesterday, now.thisYear, now.lastYear], [was.yesterday, was.thisYear, was.lastYear])
        XCTAssertEqual(now.point, was.point)
        XCTAssertEqual(now.stars, was.stars)
        XCTAssertEqual(AttractionCatalog.withSights(opened), opened, "opened again it changes nothing")
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: opened))).world, opened)
    }

    /// Decision 994: every Japanese sight lies in Fukuoka, Saga or
    /// Kumamoto prefecture, decision 997: or Nagasaki, decision 1070: or
    /// Kagoshima, decision 1115: or Yamaguchi, decision 1128: or Oita or
    /// Miyazaki (their box: 30.9–34.7 N,
    /// 129.3–132.25 E), and a
    /// Fukuoka game saved before them gets those inside its map after its
    /// own, keeping its own numbers.
    func testJapansSightsCoverTheThreePrefecturesAndReachOlderSaves() throws {
        for spot in AttractionCatalog.kyushuSpots {
            XCTAssertTrue((30.9...34.7).contains(spot.latitude) && (129.3...132.25).contains(spot.longitude), spot.name)
        }
        var world = AttractionCatalog.withSights(GameWorld.newOverseasGame(try ground(.fukuoka)))
        let all = try XCTUnwrap(world.tourism?.attractions)
        XCTAssertGreaterThan(all.count, 13)
        let older = Set(AttractionCatalog.kyushuSpots.prefix(13).map(\.englishName))
        world.setTourism(all.filter { older.contains($0.englishName) })
        let opened = AttractionCatalog.withSights(world)
        let sights = try XCTUnwrap(opened.tourism?.attractions)
        XCTAssertEqual(Set(sights.map(\.englishName)), Set(all.map(\.englishName)))
        XCTAssertEqual(Array(sights.prefix(13)), Array(world.tourism?.attractions ?? []))
        XCTAssertEqual(sights.map(\.id.rawValue), Array(1...sights.count))
    }

    /// Decision 2304: every Kansai sight lies on the pack's extent, and a
    /// new game's start, the 16 km round it or all the land it owns, holds
    /// at most three that ask for a line.
    func testEachKansaiStartHasAtMostThreeAlertedSights() throws {
        let ground = try ground(.kansai)
        for spot in AttractionCatalog.kansaiSpots {
            XCTAssertTrue((ground.extent.south...ground.extent.north).contains(spot.latitude)
                && (ground.extent.west...ground.extent.east).contains(spot.longitude), spot.name)
        }
        let world = GameWorld.newOverseasGame(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let stars = AttractionCatalog.kansaiSpots.filter { $0.stars >= GameWorld.alertedSightStars }
        XCTAssertTrue(AttractionCatalog.kansaiSpots.allSatisfy { $0.stars <= 400 })
        var near: [Int] = [], owned: [Int] = []
        for (index, start) in ground.layout.starts.enumerated() {
            let half = 64.0 * 8_000
            let middle = frame.worldPosition(latitude: start.coordinate.latitude, longitude: start.coordinate.longitude)
            near.append(stars.count { spot in
                let point = frame.worldPosition(latitude: spot.latitude, longitude: spot.longitude)
                return abs(point.x - middle.x) <= half && abs(point.y - middle.y) <= half
            })
            let tiles = Set(ground.layout.startTiles(at: index))
            owned.append(stars.count { spot in
                let point = frame.worldPosition(latitude: spot.latitude, longitude: spot.longitude)
                return tiles.contains(MapTile(row: Int(point.y) / Int(MapExpansion.tileLength), column: Int(point.x) / Int(MapExpansion.tileLength)))
            })
        }
        XCTAssertEqual(near, [2, 3, 1, 2, 2, 0], "Osaka, Kyoto, Kobe, Nara, Otsu, Wakayama")
        XCTAssertEqual(owned, [2, 3, 1, 2, 3, 0], "on the land a new game owns there")
    }

    /// Decision 2304: a Kansai game saved before its sights has none; loaded
    /// and opened now it has all 75, numbered from 1, and opened again it
    /// changes nothing. One that holds some keeps them first.
    @MainActor
    func testAnOlderKansaiSaveGetsItsSights() throws {
        var old = GameWorld.newOverseasGame(try ground(.kansai), balance: Money(100_000_000), start: 1)
        old.setEconomyMode(.management)
        XCTAssertTrue(old.hasTourism, "a new game has them from the start")
        old.setTourism(nil)
        XCTAssertFalse(old.hasTourism, "as a save made before this decision")
        let save = try JSONEncoder().encode(SavedGame(world: old))
        let loaded = try JSONDecoder().decode(SavedGame.self, from: save).world

        let opened = AttractionCatalog.withSights(loaded)
        XCTAssertTrue(opened.hasTourism)
        let sights = try XCTUnwrap(opened.tourism?.attractions)
        XCTAssertEqual(sights.map(\.englishName), AttractionCatalog.kansaiSpots.map(\.englishName))
        XCTAssertEqual(sights.map(\.id.rawValue), Array(1...75))
        XCTAssertEqual(AttractionCatalog.withSights(opened), opened, "opened again it changes nothing")
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: opened))).world, opened)
        XCTAssertTrue(GameSession(world: loaded).world.hasTourism, "as the app opens it")

        var some = loaded
        some.setTourism(Array(sights.suffix(2)))
        let filled = try XCTUnwrap(AttractionCatalog.withSights(some).tourism?.attractions)
        XCTAssertEqual(Array(filled.prefix(2)), some.tourism?.attractions, "the ones it had keep their numbers")
        XCTAssertEqual(Set(filled.map(\.englishName)), Set(sights.map(\.englishName)))
        XCTAssertEqual(filled.count, 75)
    }

    /// Taiwan's maps are left as they are: none of the overseas sights lie
    /// on them.
    func testTaiwansMapsGetNoOverseasSights() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        let world = GameWorld.newGame(anchor: anchor, bounds: try WorldBounds(width: 128 * Land.cellLength, height: 128 * Land.cellLength), land: [])
        XCTAssertEqual(AttractionCatalog.withSights(world), world)
        let overseas = Set(AttractionCatalog.byCountry.dropFirst().flatMap { $0 }.map(\.englishName))
        XCTAssertTrue(world.tourism?.attractions.allSatisfy { !overseas.contains($0.englishName) } ?? true)
    }
}
