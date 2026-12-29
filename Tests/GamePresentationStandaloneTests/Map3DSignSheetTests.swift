import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2388: each map's streets hang its own country's signs.
final class Map3DSignSheetTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static func pack(_ name: String, _ file: String) throws -> Data {
        try Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/\(name)/\(file)"), options: .alwaysMapped)
    }

    /// What Taiwan's alone, and never a Hong Kong street's, sell.
    private static let taiwanese = ["滷肉飯", "肉圓", "鹹酥雞", "手搖飲", "豆花", "便當", "自助餐", "牛肉麵", "早餐店", "冰店", "小吃", "夜市",
                                    "便利商店", "文具行", "機車行", "彩券行"]

    // MARK: - The sheets

    /// Japan's atlas: the tool's words in their order, the same cells as
    /// Taiwan's, its picture 2,048 pixels square.
    func testJapansAtlasHoldsTheToolsWordsInItsOrder() throws {
        let file = Self.root.appendingPathComponent("tools/map3d-signs/words-japan.json")
        let words = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(words["shopWords"] as? [String], Map3DSignSheet.japaneseWords)
        XCTAssertEqual(Set(Map3DSignSheet.japaneseWords).count, Map3DSignAtlas.shopWords.count)
        XCTAssertEqual((words["posters"] as? [[String]])?.count, Map3DSignAtlas.posters)
        XCTAssertEqual((words["bannerWords"] as? [String])?.count, Map3DSignAtlas.banners)
        for sheet in Map3DSignSheet.allCases {
            let png = try Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/Map3D/\(sheet.picture).png"))
            func big(_ at: Int) -> Int { png[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) } }
            XCTAssertEqual([big(16), big(20)], [Map3DSignAtlas.side, Map3DSignAtlas.side], sheet.picture)
            XCTAssertLessThan(png.count, 600_000, sheet.picture)
        }
        // And in the app's project, or the map would hang no signs at all.
        let project = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj"), encoding: .utf8)
        for sheet in Map3DSignSheet.allCases { XCTAssertTrue(project.contains("\(sheet.picture).png in Resources"), sheet.picture) }
    }

    /// Every word, poster and banner a sheet may show is one it holds.
    func testEverySheetsShopsAreItsOwn() {
        for sheet in Map3DSignSheet.allCases {
            XCTAssertEqual(sheet.shopWords.count, 64)
            XCTAssertGreaterThanOrEqual(sheet.shops.count, 25, "\(sheet)")
            XCTAssertEqual(Set(sheet.shops.map(\.name)).count, sheet.shops.count, "\(sheet)")
            for shop in sheet.shops {
                XCTAssertEqual(shop.sheet, sheet)
                XCTAssertEqual(sheet.word(shop.word), shop.picture, shop.name)
            }
            XCTAssertTrue(sheet.posters.allSatisfy((0..<Map3DSignAtlas.posters).contains))
            XCTAssertTrue(sheet.banners.allSatisfy((0..<Map3DSignAtlas.banners).contains))
            XCTAssertEqual(sheet.shop(0), sheet.shops.first)
            XCTAssertEqual(sheet.shop(1.5), sheet.shops.last)
            XCTAssertEqual(sheet.shop(-1), sheet.shops.first)
            for word in sheet.shopWords.indices {
                for share: Float in [0, 1] { XCTAssertTrue((60...Map3DSign.allNight).contains(sheet.closes(word, share: share))) }
            }
        }
        // A screen runs through every poster of its atlas.
        for sheet in Map3DSignSheet.allCases where sheet.hasScreens { XCTAssertEqual(sheet.posters.count, Map3DSignAtlas.posters) }
        XCTAssertEqual(Map3DSignSheet.japan.shopWords[Map3DSignSheet.japan.mall], "百貨店")
        XCTAssertEqual(Map3DSignSheet.hongKong.shopWords[Map3DSignSheet.hongKong.mall], "商場")
    }

    /// Hong Kong's say none of Taiwan's own snacks and trades, whatever a
    /// place is called; Japan's none of Taiwan's words at all.
    func testNoneOfTaiwansWordsElsewhere() {
        let hongKong = Map3DSignSheet.hongKong, japan = Map3DSignSheet.japan
        for word in Self.taiwanese {
            XCTAssertFalse(hongKong.shops.contains { $0.word == word }, word)
            XCTAssertFalse(Self.taiwanese.contains(hongKong.shopWords[hongKong.word(forName: "老張" + word)]), word)
            XCTAssertNil(japan.word(word), word)
        }
        // Posters 手搖飲 豆花 牛肉麵 夜市 剉冰, banners 夜市 牛肉麵 電玩 手搖飲.
        XCTAssertTrue(Set(hongKong.posters).isDisjoint(with: [0, 1, 6, 7, 12, 13, 18]))
        XCTAssertTrue(Set(hongKong.banners).isDisjoint(with: [0, 1, 2, 7]))
        XCTAssertFalse(hongKong.hasScreens)
        XCTAssertEqual(japan.shopWords[japan.word(forName: "駅前漫画喫茶")], "漫画喫茶")
        XCTAssertEqual(japan.shopWords[japan.word(forName: "ABC", title: true)], "ビル")
        // Taiwan's as they were.
        let taiwan = Map3DSignSheet.taiwan
        XCTAssertEqual(taiwan.shops, Map3DShopNames.all)
        XCTAssertEqual(taiwan.shopWords[taiwan.word(forName: "阿明滷肉飯")], "滷肉飯")
    }

    // MARK: - The maps

    /// The scene round a station there, 900 m across, on a line of three,
    /// with a mall and a hall: as many signs as it can have.
    private func scene(_ latitude: Double, _ longitude: Double, pack: String) throws -> Map3DScene {
        let start = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let spot = try XCTUnwrap(RealWorldFrame(world: start)).worldPosition(latitude: latitude, longitude: longitude)
        let at = PlanPoint(x: Int64(spot.x), y: Int64(spot.y)), across = 2_000 * WorldCoordinate.unitsPerMetre
        var world = try LineBuilder.line(through: [PlanPoint(x: at.x - across, y: at.y), at, PlanPoint(x: at.x + across, y: at.y)], in: start)
        for index in world.stations.indices where !world.stations[index].isDepot {
            world.setStationCommerce(.mall, at: index)
            world.setStationExpansion(.hall, at: index)
        }
        let reach = 450 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: Double(at.x) - reach, minY: Double(at.y) - reach, maxX: Double(at.x) + reach, maxY: Double(at.y) + reach)
        return Map3DScene(world: world, snapshot: nil, skyline: nil, frame: (region, Double(at.x), Double(at.y)),
                          baseMap: try BaseMapTiles(data: Self.pack(pack, "basemap.pmtiles")), cityTiles: [],
                          footprints: try FootprintTiles(data: Self.pack(pack, "buildings.pmtiles")), heights: nil, lineBands: nil, railways: nil, temples: nil)
    }

    private func triangles(_ scene: Map3DScene, _ layer: String) -> Int {
        scene.layers.filter { $0.layer == layer }.reduce(0) { $0 + $1.near + $1.far + $1.close }
    }

    /// Hannan and Fukuoka: Japan's signs from Japan's atlas alone, on the
    /// real buildings; no made-up shops, mall or concourse.
    func testAJapaneseTownHangsJapaneseSignsOnly() throws {
        for (name, latitude, longitude, pack) in [("Hannan", 34.3580, 135.2390, "kansai"), ("Fukuoka", 33.5897, 130.4207, "fukuoka")] {
            let scene = try scene(latitude, longitude, pack: pack)
            XCTAssertEqual(scene.signSheet, .japan, name)
            XCTAssertEqual(scene.signSheet?.picture, "Map3DSignsJapan", name)
            let words = scene.chunks.flatMap(\.signs).filter { [.across, .down].contains($0.kind) }.map { Map3DSignSheet.japaneseWords[$0.picture] }
            XCTAssertFalse(words.isEmpty, name)
            XCTAssertTrue(Set(words).isSubset(of: Set(Map3DSignSheet.japaneseShops.map(\.word) + ["百貨店"])), name)
            XCTAssertTrue(Set(words).isDisjoint(with: Self.taiwanese), name)
            XCTAssertEqual(triangles(scene, "station hubs"), 0, name)
            XCTAssertEqual(triangles(scene, "station commerce"), 0, name)
        }
    }

    /// Rovaniemi: not one sign, and so no atlas.
    func testAFinnishTownHangsNoSigns() throws {
        let scene = try scene(66.4980, 25.7080, pack: "rovaniemi")
        XCTAssertNil(scene.signSheet)
        XCTAssertEqual(scene.chunks.flatMap(\.signs).count, 0)
        XCTAssertEqual(triangles(scene, "station hubs"), 0)
        // Nor on a lot the game grows itself.
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.4980, longitudeDegrees: 25.7080)))
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000), world: world)
        for seed in Int32(0)..<40 {
            builder.addMall(base: .zero, lot: 60, r: Map3DScene.Builder.numbers((seed, 1)))
            builder.addBlockAds(base: .zero, side: 60, density: 4, office: false, commercial: true, r: Map3DScene.Builder.numbers((seed, 2)))
        }
        XCTAssertTrue(builder.signs.isEmpty)
    }

    /// Hong Kong: Taiwan's atlas, none of its own snacks or pictures of
    /// them, and no screen that would run through them.
    func testAHongKongStreetHangsNoneOfTaiwansSnacks() throws {
        let scene = try scene(22.3030, 114.1810, pack: "hongkong")
        XCTAssertEqual(scene.signSheet, .hongKong)
        let signs = scene.chunks.flatMap(\.signs)
        let words = signs.filter { [.across, .down].contains($0.kind) }.map { Map3DSignAtlas.shopWords[$0.picture] }
        XCTAssertFalse(words.isEmpty)
        XCTAssertTrue(Set(words).isDisjoint(with: Self.taiwanese), "\(Set(words))")
        XCTAssertFalse(signs.contains { $0.kind == .screen })
        XCTAssertTrue(signs.filter { $0.kind == .poster }.allSatisfy { Map3DSignSheet.hongKong.posters.contains($0.picture) })
        XCTAssertTrue(signs.filter { $0.kind == .banner }.allSatisfy { Map3DSignSheet.hongKong.banners.contains($0.picture) })
        XCTAssertEqual(triangles(scene, "station hubs"), 0)
    }
}
