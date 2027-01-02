import Foundation
import GameCore

// Decision 992 (OVERSEAS-BUY-LAND, the owner's choice of 2026-11-25 in
// decision 969's §3): a new game on Hong Kong's map starts with four tiles,
// two by two, about 33 km square, and buys the rest as its railway grows,
// as Japan's has since decision 969 and Taiwan's places since this one
// (``RealWorldExpansion``). Hong Kong's and Japan's maps can also be opened
// whole from the start, as the whole of Taiwan can; such a game counts no
// achievements (``GameWorld/wholeMapOpen``). Rovaniemi, the winter event's
// map, stays whole and counted. A game already played keeps what it had:
// an old Hong Kong game stays whole and counted.
//
// The owner's references have no map bought from a start of four tiles
// (gap, as for decisions 160 and 969). Which four on Hong Kong's map is
// this project's rule: the two by two with the most people.

extension OverseasMap {
    /// Decision 992: whether a new game on its map starts with four tiles
    /// and buys the rest, and the map picker also offers its whole map
    /// open (``wholeMapSummary(in:)``): Hong Kong's and Japan's; not
    /// Rovaniemi's, which is whole.
    public var buysLand: Bool {
        switch self {
        case .hongKong, .fukuoka, .kansai, .tokyo: true
        case .rovaniemi: false
        }
    }

    /// Decision 2565: whether the stations by its map's edge bring the riders
    /// of the towns beyond it (decision 137, ``GameWorld/outsideConnections``):
    /// some 6,000 a day each way from every edge station, whatever the city.
    /// Not Rovaniemi's, whose whole city is 60,000 people with forest round
    /// it: a short line by its edge earned more than every real one there.
    public var hasOutsideConnections: Bool { self != .rovaniemi }

    /// The name of its map picker row that opens the whole map
    /// (``buysLand``).
    public func wholeMapName(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text("\(name): the whole map", "\(name)（整張全開）")
    }

    /// Decision 999: what the map picker's rows call its map: Japan for
    /// Fukuoka's, whose map is several prefectures since decision 991; the
    /// city's name for the rest. Decision 1278: Japan has two maps since
    /// Kansai's opened, so each says which part of Japan it is.
    public func pickerName(in language: DisplayLanguage) -> String {
        switch self {
        case .fukuoka: language.text("Japan · Kyushu", "日本・九州")
        case .kansai: language.text("Japan · Kansai", "日本・京阪神")
        case .tokyo: language.text("Japan · Tokyo", "日本・東京圈")
        case .hongKong, .rovaniemi: name(in: language)
        }
    }

    /// JAPAN-MAP-NAME (the owner, 2026-12-03: the settings called Japan's
    /// map pack 福岡地圖, as if it held Fukuoka alone): the places the
    /// map's pack holds, its own folder's and its parts'
    /// (``partFolders``), each region with its prefectures, for the line
    /// under its settings' row ("含九州（福岡、佐賀、長崎、熊本、鹿兒島），
    /// 一起下載、一起刪除。"); `nil` for a map in one piece. The parts
    /// download and are removed together, so the map keeps one row. The
    /// owner asked for the region before the prefecture (九州 + 福岡,
    /// 本州 + 山口: the island, as Kyushu is; not 中國, which reads as China).
    public func mapPackPlaces(in language: DisplayLanguage) -> String? {
        guard !partFolders.isEmpty else { return nil }
        func pick(_ names: PackPlaceNames) -> String {
            switch language {
            case .english: names.english
            case .traditionalChinese: names.chinese
            case .japanese: names.japanese
            }
        }
        func list(_ names: [String]) -> String {
            switch language {
            case .english: names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
            case .traditionalChinese, .japanese: names.joined(separator: "、")
            }
        }
        let folders = Set([packFolder] + partFolders)
        let held = Self.packPlaces.filter { folders.contains($0.folder) }
        guard held.count > 1 else { return nil }
        var regions: [PackPlaceNames] = []
        for place in held where !regions.contains(where: { $0.english == place.region.english }) {
            regions.append(place.region)
        }
        let groups = regions.map { region -> String in
            let prefectures = list(held.filter { $0.region.english == region.english }.map { pick($0.prefecture) })
            return language == .english ? "\(pick(region)) (\(prefectures))" : "\(pick(region))（\(prefectures)）"
        }
        let all = list(groups)
        // Decision 1855: the places alone until the map opens.
        if self == .tokyo { return all }
        // Decision 1262: Kansai's base is Osaka's.
        if self == .kansai {
            return language.text(
                "\(all): Osaka base pack required; other prefectures download on demand.",
                "含\(all)，大阪為基礎包，其餘各府縣可分別下載與刪除。"
            )
        }
        return language.text(
            "\(all): Fukuoka base pack required; other prefectures download on demand.",
            "含\(all)，福岡為基礎包，其餘各縣可分別下載與刪除。"
        )
    }

    /// Decision 1229: structured region + prefecture title for an optional
    /// map pack part folder (`"九州・佐賀"`, `"Kyushu · Saga"`, `"本州・山口"`,
    /// `"Honshu · Yamaguchi"`). Falls back to `folder` if unknown.
    public func partTitle(_ folder: String, in language: DisplayLanguage) -> String {
        guard let place = Self.packPlaces.first(where: { $0.folder == folder }) else { return folder }
        switch language {
        case .english:
            return "\(place.region.english) · \(place.prefecture.english)"
        case .traditionalChinese:
            return "\(place.region.chinese)・\(place.prefecture.chinese)"
        case .japanese:
            return "\(place.region.japanese)・\(place.prefecture.japanese)"
        }
    }

    /// Decision 1229: the optional part folder for the `index`th entry of
    /// `pack.json`'s `starts`, or `nil` when that start lies in the base pack
    /// (or the map has no optional parts). Order matches `fukuoka/pack.json`:
    /// 0 Fukuoka (base), 1 Saga, 2 Kumamoto, 3 Nagasaki, 4 Kagoshima,
    /// 5 Shimonoseki (Yamaguchi), 6 Oita, 7 Miyazaki. Decision 1262:
    /// Kansai's, in the order of `kansai/pack.json`: 0 Osaka (base),
    /// 1 Kyoto, 2 Kobe (Hyogo), 3 Nara, 4 Otsu (Shiga), 5 Wakayama.
    public func partFolder(forStartIndex index: Int) -> String? {
        if self == .kansai {
            let folders = ["kansai-kyoto", "kansai-hyogo", "kansai-nara", "kansai-shiga", "kansai-wakayama"]
            return folders.indices.contains(index - 1) ? folders[index - 1] : nil
        }
        // Decision 1855: `tokyo_packs.json`'s `start`: 0 Tokyo (base),
        // 1 Yokohama (Kanagawa), 2 Saitama, 3 Chiba.
        if self == .tokyo { return partFolders.indices.contains(index - 1) ? partFolders[index - 1] : nil }
        guard self == .fukuoka else { return nil }
        switch index {
        case 1: return "fukuoka-saga"
        case 2: return "fukuoka-kumamoto"
        case 3: return "fukuoka-nagasaki"
        case 4: return "fukuoka-kagoshima"
        case 5: return "fukuoka-yamaguchi"
        case 6: return "fukuoka-oita"
        case 7: return "fukuoka-miyazaki"
        default: return nil
        }
    }

    /// Decision 1229: compact inland geographic bounding boxes for each
    /// optional prefecture part of Japan's map (excluding open-sea PMTiles
    /// bounds and distant islands so starting in Fukuoka or adjacent
    /// prefectures never triggers false-positive downloads).
    static let partRegions: [(folder: String, extents: [MapPack.Extent])] = [
        ("fukuoka-saga", [
            MapPack.Extent(north: 33.47, south: 32.95, west: 130.06, east: 130.54),
            MapPack.Extent(north: 33.62, south: 33.03, west: 129.74, east: 130.14),
        ]),
        ("fukuoka-kumamoto", [
            MapPack.Extent(north: 33.19, south: 32.10, west: 130.42, east: 131.30),
            MapPack.Extent(north: 32.60, south: 32.10, west: 129.98, east: 130.50),
        ]),
        ("fukuoka-nagasaki", [
            MapPack.Extent(north: 33.00, south: 32.55, west: 129.50, east: 130.38),
            MapPack.Extent(north: 33.42, south: 32.95, west: 129.34, east: 129.95),
        ]),
        ("fukuoka-kagoshima", [
            MapPack.Extent(north: 32.30, south: 30.98, west: 129.67, east: 131.20),
        ]),
        ("fukuoka-yamaguchi", [
            MapPack.Extent(north: 34.70, south: 33.93, west: 130.82, east: 132.25),
            MapPack.Extent(north: 33.95, south: 33.75, west: 131.95, east: 132.25),
        ]),
        ("fukuoka-oita", [
            MapPack.Extent(north: 33.74, south: 32.72, west: 131.15, east: 132.19),
            MapPack.Extent(north: 33.42, south: 33.05, west: 130.85, east: 131.20),
        ]),
        ("fukuoka-miyazaki", [
            MapPack.Extent(north: 32.55, south: 31.36, west: 130.78, east: 131.86),
            MapPack.Extent(north: 32.84, south: 32.50, west: 131.12, east: 131.86),
        ]),
        // Decision 1266: Kansai's five, measured from OpenStreetMap's
        // prefecture borders (`tools/kansai-map/measure_kansai_prefectures.py
        // --regions`, which exits 1 when these differ from what it
        // measures): up to four boxes of 0.01° cells each wholly inside
        // its prefecture, so none reaches Osaka Prefecture's or another's,
        // chosen to hold every cell with a station of the pack or a place
        // a game begins at first, then the most land.
        ("kansai-kyoto", [
            MapPack.Extent(north: 35.31, south: 34.89, west: 135.68, east: 135.81),
            MapPack.Extent(north: 35.80, south: 35.27, west: 135.06, east: 135.44),
            MapPack.Extent(north: 35.34, south: 35.01, west: 135.42, east: 135.78),
            MapPack.Extent(north: 35.80, south: 35.61, west: 135.00, east: 135.57),
        ]),
        ("kansai-hyogo", [
            MapPack.Extent(north: 34.95, south: 34.67, west: 135.00, east: 135.37),
            MapPack.Extent(north: 34.79, south: 34.72, west: 135.00, east: 135.44),
            MapPack.Extent(north: 35.16, south: 34.55, west: 135.00, east: 135.27),
            MapPack.Extent(north: 35.23, south: 34.48, west: 135.00, east: 135.10),
        ]),
        ("kansai-nara", [
            MapPack.Extent(north: 34.70, south: 34.15, west: 135.73, east: 136.04),
            MapPack.Extent(north: 34.71, south: 34.28, west: 135.69, east: 135.84),
            MapPack.Extent(north: 34.37, south: 34.15, west: 135.73, east: 136.09),
            MapPack.Extent(north: 34.54, south: 34.45, west: 135.69, east: 136.16),
        ]),
        ("kansai-shiga", [
            MapPack.Extent(north: 35.47, south: 34.91, west: 135.92, east: 136.36),
            MapPack.Extent(north: 35.12, south: 35.00, west: 135.85, east: 136.41),
            MapPack.Extent(north: 35.52, south: 35.25, west: 136.03, east: 136.38),
            MapPack.Extent(north: 35.39, south: 34.97, west: 135.86, east: 136.37),
        ]),
        ("kansai-wakayama", [
            MapPack.Extent(north: 34.27, south: 34.15, west: 135.01, east: 135.59),
            MapPack.Extent(north: 34.32, south: 34.22, west: 135.33, east: 135.66),
            MapPack.Extent(north: 34.30, south: 34.16, west: 135.21, east: 135.62),
            MapPack.Extent(north: 34.33, south: 34.20, west: 135.00, east: 135.07),
        ]),
    ]

    private static func extentsIntersect(_ a: MapPack.Extent, _ b: MapPack.Extent) -> Bool {
        a.south <= b.north && b.south <= a.north && a.west <= b.east && b.west <= a.east
    }

    /// Decision 1229: the optional part folders whose compact inland
    /// geographic regions contain (`latitude`, `longitude`).
    public func partFolders(atLatitude latitude: Double, longitude: Double) -> Set<String> {
        let own = partFolders
        guard !own.isEmpty else { return [] }
        var matched: Set<String> = []
        for region in Self.partRegions where own.contains(region.folder) && region.extents.contains(where: { $0.holds(latitude: latitude, longitude: longitude) }) {
            matched.insert(region.folder)
        }
        return matched
    }

    /// Decision 1229: the optional part folders whose compact inland
    /// geographic regions intersect any of `tiles` on a map with `frame`
    /// (clipped to `bounds` when given).
    public func partFolders(
        intersecting tiles: some Sequence<MapTile>,
        in frame: RealWorldFrame,
        bounds: WorldBounds? = nil
    ) -> Set<String> {
        let own = partFolders
        guard !own.isEmpty else { return [] }
        let length = Double(MapExpansion.tileLength)
        var matched: Set<String> = []
        for tile in tiles {
            let minX = Double(tile.column) * length
            let minY = Double(tile.row) * length
            let rawMaxX = Double(tile.column + 1) * length
            let rawMaxY = Double(tile.row + 1) * length
            let maxX = bounds.map { min(rawMaxX, Double($0.width)) } ?? rawMaxX
            let maxY = bounds.map { min(rawMaxY, Double($0.height)) } ?? rawMaxY
            let northWest = frame.coordinate(worldX: minX, worldY: minY)
            let southEast = frame.coordinate(worldX: maxX, worldY: maxY)
            let tileBox = MapPack.Extent(
                north: northWest.latitude, south: southEast.latitude,
                west: northWest.longitude, east: southEast.longitude
            )
            for region in Self.partRegions where own.contains(region.folder) && !matched.contains(region.folder) {
                if region.extents.contains(where: { Self.extentsIntersect(tileBox, $0) }) {
                    matched.insert(region.folder)
                }
            }
        }
        return matched
    }

    /// Decision 1229: the optional part folders needed to display `world` on
    /// `ground`: every prefecture intersecting owned expansion tiles plus any
    /// prefecture containing built stations or track nodes.
    public func partFolders(neededBy world: GameWorld, ground: OverseasGround) -> Set<String> {
        guard supportsPartDownloads, ground.city == self, ground.holds(world),
              let frame = RealWorldFrame(world: world)
        else { return [] }
        var needed: Set<String> = []
        if let owned = world.mapExpansion?.owned {
            needed.formUnion(partFolders(intersecting: owned, in: frame, bounds: world.bounds))
        }
        for station in world.stations {
            let coord = frame.coordinate(worldX: Double(station.location.x), worldY: Double(station.location.y))
            needed.formUnion(partFolders(atLatitude: coord.latitude, longitude: coord.longitude))
        }
        for node in world.network.nodes {
            let coord = frame.coordinate(worldX: Double(node.position.x), worldY: Double(node.position.y))
            needed.formUnion(partFolders(atLatitude: coord.latitude, longitude: coord.longitude))
        }
        return needed
    }

    /// JAPAN-MAP-NAME: a name in the game's three languages.
    typealias PackPlaceNames = (english: String, chinese: String, japanese: String)

    private static let kyushu: PackPlaceNames = ("Kyushu", "九州", "九州")
    private static let honshu: PackPlaceNames = ("Honshu", "本州", "本州")
    private static let kansaiRegion: PackPlaceNames = ("Kansai", "關西", "関西")
    private static let kantoRegion: PackPlaceNames = ("Kanto", "關東", "関東")

    /// JAPAN-MAP-NAME: the region and prefecture each map pack folder
    /// holds, in the order ``mapPackPlaces(in:)`` lists them. Yamaguchi's
    /// is here before its part is (decision 1115 adds it), so it shows
    /// once the part does.
    static let packPlaces: [(folder: String, region: PackPlaceNames, prefecture: PackPlaceNames)] = [
        ("fukuoka", kyushu, ("Fukuoka", "福岡", "福岡")),
        ("fukuoka-saga", kyushu, ("Saga", "佐賀", "佐賀")),
        ("fukuoka-nagasaki", kyushu, ("Nagasaki", "長崎", "長崎")),
        ("fukuoka-kumamoto", kyushu, ("Kumamoto", "熊本", "熊本")),
        ("fukuoka-kagoshima", kyushu, ("Kagoshima", "鹿兒島", "鹿児島")),
        ("fukuoka-yamaguchi", honshu, ("Yamaguchi", "山口", "山口")),
        // Decision 1128 (OITA-MIYAZAKI-PACK): Kyushu's last two, after
        // Yamaguchi's so the list keeps the order the parts were added in.
        ("fukuoka-oita", kyushu, ("Oita", "大分", "大分")),
        ("fukuoka-miyazaki", kyushu, ("Miyazaki", "宮崎", "宮崎")),
        // Decision 1262: Kansai's map, Osaka's the base.
        ("kansai", kansaiRegion, ("Osaka", "大阪", "大阪")),
        ("kansai-kyoto", kansaiRegion, ("Kyoto", "京都", "京都")),
        ("kansai-hyogo", kansaiRegion, ("Hyogo", "兵庫", "兵庫")),
        ("kansai-nara", kansaiRegion, ("Nara", "奈良", "奈良")),
        ("kansai-shiga", kansaiRegion, ("Shiga", "滋賀", "滋賀")),
        ("kansai-wakayama", kansaiRegion, ("Wakayama", "和歌山", "和歌山")),
        // Decision 1855: Tokyo's map, Tokyo's own the base.
        ("tokyo", kantoRegion, ("Tokyo", "東京", "東京")),
        ("tokyo-kanagawa", kantoRegion, ("Kanagawa", "神奈川", "神奈川")),
        ("tokyo-saitama", kantoRegion, ("Saitama", "埼玉", "埼玉")),
        ("tokyo-chiba", kantoRegion, ("Chiba", "千葉", "千葉")),
    ]

    /// What the row of its whole map says (``buysLand``); `nil` for a map
    /// that is whole anyway.
    public func wholeMapSummary(in language: DisplayLanguage) -> String? {
        switch self {
        case .hongKong: language.text(
            "The whole of Hong Kong, about 63 by 45 km, all open from the start with no land to buy. Achievements and rankings do not count it.",
            "整個香港，約 63 × 45 公里，一開始全部開放、不用買地。不計成就與排名。"
        )
        case .fukuoka: language.text(
            "The whole of the Japan map, the Fukuoka, Saga, Nagasaki, Kumamoto, Kagoshima, Oita, Miyazaki and Yamaguchi prefectures, all open from the start with no land to buy. Achievements and rankings do not count it. With a large network, older devices may slow down.",
            "日本整張地圖，福岡、佐賀、長崎、熊本、鹿兒島、大分、宮崎、山口八縣，一開始全部開放、不用買地。不計成就與排名。路網蓋得大時，較舊的裝置可能變慢。"
        )
        case .kansai: language.text(
            "The whole of the Kansai map, Osaka with Kyoto, Kobe, Nara, Otsu and Wakayama, all open from the start with no land to buy. Achievements and rankings do not count it. With a large network, older devices may slow down.",
            "京阪神整張地圖，大阪與京都、神戶、奈良、大津、和歌山一帶，一開始全部開放、不用買地。不計成就與排名。路網蓋得大時，較舊的裝置可能變慢。"
        )
        // Decision 1855: Tokyo's waits until its map opens.
        case .rovaniemi, .tokyo: nil
        }
    }
}

extension OverseasGround {
    /// Decision 992: the tiles a new game on this map starts with, by row
    /// and then column: on a map that grew or names where its games
    /// begin, the layout's (``MapPack/Layout/startTiles``, decisions 969
    /// and 991, the first place's); on one that
    /// did not, the two by two with the most people in the pack's
    /// `population.json`, the first by row and then column where two have
    /// as many; the world's first two by two for a pack without people.
    /// Empty for a map that is whole (``OverseasMap/buysLand``) or smaller
    /// than two tiles by two.
    public var startTiles: [MapTile] {
        guard city.buysLand else { return [] }
        // Decision 991: or those round where a new game begins.
        if layout.anchorBounds != nil || !layout.starts.isEmpty { return layout.startTiles }
        let length = MapExpansion.tileLength
        let rows = Int((bounds.height + length - 1) / length), columns = Int((bounds.width + length - 1) / length)
        guard rows >= 2, columns >= 2 else { return [] }
        let frame = RealWorldFrame(anchor: anchor, bounds: bounds)
        var best: (tiles: [MapTile], residents: Int64)?
        for row in 0..<(rows - 1) {
            for column in 0..<(columns - 1) {
                let tiles = [MapTile(row: row, column: column), MapTile(row: row, column: column + 1),
                             MapTile(row: row + 1, column: column), MapTile(row: row + 1, column: column + 1)]
                let residents = self.residents(of: tiles, frame: frame)
                if residents > (best?.residents ?? -1) { best = (tiles, residents) }
            }
        }
        return best?.tiles ?? []
    }

    /// The people of the pack's `population.json` whose cells' middles lie
    /// in the box of `tiles` on the world of `frame`; 0 without people.
    func residents(of tiles: [MapTile], frame: RealWorldFrame) -> Int64 {
        guard let population, let top = tiles.map(\.row).min(), let bottom = tiles.map(\.row).max(),
              let left = tiles.map(\.column).min(), let right = tiles.map(\.column).max() else { return 0 }
        let length = Double(MapExpansion.tileLength)
        let northWest = frame.coordinate(worldX: Double(left) * length, worldY: Double(top) * length)
        let southEast = frame.coordinate(
            worldX: min(Double(right + 1) * length, Double(bounds.width)), worldY: min(Double(bottom + 1) * length, Double(bounds.height))
        )
        let cells = population.cells(north: northWest.latitude, south: southEast.latitude, west: northWest.longitude, east: southEast.longitude)
        return cells.reduce(Int64(0)) { sum, cell in
            let inside = (southEast.latitude..<northWest.latitude).contains(cell.centerLatitude)
                && (northWest.longitude..<southEast.longitude).contains(cell.centerLongitude)
            return inside ? sum + Int64(cell.count) : sum
        }
    }
}

extension GameWorld {
    /// Decision 992: a new game on a city's map (``newOverseasGame(_:balance:eventSeed:)``),
    /// opened whole when `wholeMap` (marked so, ``openWholeMap()``: it
    /// counts no achievements), else starting with the four tiles of
    /// ``OverseasGround/startTiles`` and buying the rest, each asking the
    /// riders their people call for, as a grown map's do
    /// (``OverseasGround/ridersStep(owning:in:)``). A map that is whole
    /// anyway (Rovaniemi) is whole and not marked, either way.
    /// Decision 991: a game that buys its land begins round the `start`th
    /// of the map's places (``MapPack/Layout/starts``).
    public static func newOverseasGame(
        _ ground: OverseasGround, wholeMap: Bool, balance: Money = startingBalance, eventSeed: UInt32 = 1, start: Int = 0
    ) -> GameWorld {
        guard ground.city.buysLand else { return newOverseasGame(ground, balance: balance, eventSeed: eventSeed, start: start) }
        guard wholeMap else {
            var world = newOverseasGame(ground, balance: balance, eventSeed: eventSeed, start: start)
            let tiles = ground.startTiles
            if world.mapExpansion == nil, !tiles.isEmpty {
                world.applyMapPackBatch { world in
                    try world.enableMapExpansion(owning: tiles, townSeed: nil, ridersStep: ground.ridersStep(owning: tiles, in: world))
                }
            }
            return world
        }
        // Laid as a game on the map is (``newOverseasGame(_:balance:eventSeed:)``),
        // over the first extent of a map that grew and grown to the map as
        // it is now, but with no land to buy.
        var world = newGame(
            anchor: ground.anchor, bounds: ground.layout.anchorBounds ?? ground.bounds, balance: balance, eventSeed: eventSeed, land: []
        )
        world.setLandOnDemand()
        world.setFarDemand(true)
        world.applyMapPackBatch { world in
            if world.bounds != ground.bounds { try world.growMap(to: ground.bounds) }
            try world.openWholeMap()
        }
        return world
    }
}

// Decision 999 (the owner, 2026-11-26: 「開圖也能選 熊本開局 福岡開局 佐賀開局等」):
// a map whose pack names several places to begin (decision 991's
// `starts`) has a map picker row for each, and a new game picked there
// owns the 2 × 2 tiles round that place (``MapPack/Layout/startTiles(at:)``).

/// Decision 999: one row of the map picker that starts a new game on a
/// city's map (``GameLauncher/overseasStartRows(for:in:)``).
public struct OverseasStartRow: Equatable, Sendable {
    public let city: OverseasMap
    /// Which of the map's places the game begins round
    /// (``MapPack/Layout/starts``), 0 for the first.
    public let start: Int
    /// Its accessibility identifier: the city's row's for the first
    /// place, as it was before there was a choice.
    public let id: String
    public let name: String
    public let summary: String
}

extension MapPack.Layout.Start {
    /// Decision 1423: the Japanese names of the places a game on a map of
    /// Japan begins round, by their English names in the packs
    /// (``englishName``). A pack names a place in English and Traditional
    /// Chinese only, and the names come from data, so the Japanese table,
    /// written from the sentences in the code, never held most of them:
    /// a Japanese player read "Osakaから開始". Japanese writes several of
    /// them with its own characters (神戸, 鹿児島, 下関), so the Chinese
    /// name is not shown in its place. `OverseasStartLandTests` reads the
    /// packs and fails when a place has no name here.
    static let japaneseNames: [String: String] = [
        // Kyushu's map.
        "Fukuoka": "福岡", "Saga": "佐賀", "Kumamoto": "熊本", "Nagasaki": "長崎",
        "Kagoshima": "鹿児島", "Shimonoseki": "下関", "Oita": "大分", "Miyazaki": "宮崎",
        // Kansai's map.
        "Osaka": "大阪", "Kyoto": "京都", "Kobe": "神戸", "Nara": "奈良",
        "Otsu": "大津", "Wakayama": "和歌山",
    ]

    /// Decision 1423: the place's name in `language`: the pack's English
    /// or Chinese name, and in Japanese its Japanese name
    /// (``japaneseNames``), else what the Japanese table has for the
    /// English name.
    public func placeName(in language: DisplayLanguage) -> String {
        switch language {
        case .english: englishName
        case .traditionalChinese: name
        case .japanese: Self.japaneseNames[englishName] ?? language.text(englishName, name)
        }
    }
}

extension GameLauncher {
    /// Decision 999: the rows that start a new game on `row`'s map: one
    /// for each place its pack names to begin round, while the map is open
    /// and names more than one; else the one row of the city.
    public func overseasStartRows(for row: OverseasMapRow, in language: DisplayLanguage) -> [OverseasStartRow] {
        let city = row.city, id = "realWorld.overseas.\(city.rawValue)"
        let layout = overseasGrounds.first { $0.city == city }?.layout ?? overseasAwaited.first { $0.city == city }?.layout
        guard row.closed == nil, city.buysLand, let starts = layout?.starts, starts.count > 1 else {
            return [OverseasStartRow(city: city, start: 0, id: id, name: city.pickerName(in: language), summary: city.mapSummary(in: language))]
        }
        let map = city.pickerName(in: language)
        return starts.enumerated().map { index, start in
            let place = start.placeName(in: language)
            return OverseasStartRow(
                city: city, start: index, id: index == 0 ? id : "\(id).start.\(index)",
                name: language.text("\(map): start in \(place)", "\(map)：從\(place)開始"),
                summary: index == 0 ? city.mapSummary(in: language) : language.text(
                    "You start with about 33 by 33 km round \(place) and buy the rest of the map as your railway grows.",
                    "一開始是\(place)一帶約 33 × 33 公里，地圖其餘部分用買的。"
                )
            )
        }
    }
}
