import Foundation

// Decision 2388: whose signs a map's streets hang. Until now every map
// outside Finland drew Taiwan's words, so 滷肉飯 and 文具行 hung in a
// Japanese town. The country's look (``Map3DRegionLook``, from the map's
// anchor alone) now names its sheet: the picture its words are drawn in,
// the words, posters and banners it may show, and the shops that hang
// them. Japan has an atlas of its own, cell for cell the same size as
// Taiwan's, so the shader reads both alike and one is loaded at a time.

/// Decision 2388: the signs of one place's streets.
public enum Map3DSignSheet: Sendable, CaseIterable {
    case taiwan
    /// Taiwan's atlas, without the snacks, trades and pictures that are
    /// Taiwan's alone.
    case hongKong
    case japan

    /// The picture its words are drawn in (`tools/map3d-signs/`).
    public var picture: String { self == .japan ? "Map3DSignsJapan" : "Map3DSigns" }

    /// Its picture's shop words, in the atlas's order.
    public var shopWords: [String] { self == .japan ? Self.japaneseWords : Map3DSignAtlas.shopWords }

    /// The posters' cells it may show.
    public var posters: [Int] {
        self == .hongKong ? [2, 3, 4, 5, 8, 9, 10, 11, 14, 15, 16, 17, 19, 20, 21, 22, 23] : Array(0..<Map3DSignAtlas.posters)
    }

    /// The banners' cells it may show.
    public var banners: [Int] { self == .hongKong ? [3, 4, 5, 6] : Array(0..<Map3DSignAtlas.banners) }

    /// Whether it has LED screens: one runs through every poster of the
    /// atlas, so a sheet that leaves some out hangs a still poster instead.
    public var hasScreens: Bool { self != .hongKong }

    public func word(_ text: String) -> Int? { shopWords.firstIndex(of: text) }

    /// The poster, and the banner, a whole number picks.
    func poster(_ number: Int) -> Int { posters[number % posters.count] }
    func banner(_ number: Int) -> Int { banners[number % banners.count] }

    /// What a shopping mall's band says.
    var mall: Int { word(self == .japan ? "百貨店" : "商場") ?? 0 }

    /// The shops its streets' signs belong to.
    var shops: [Map3DShopName] {
        switch self {
        case .taiwan: Map3DShopNames.all
        case .hongKong: Self.hongKongShops
        case .japan: Self.japaneseShops
        }
    }

    /// The shop a share from 0 to 1 picks.
    func shop(_ share: Float) -> Map3DShopName {
        shops[min(max(Int(share * Float(shops.count)), 0), shops.count - 1)]
    }

    /// The word for a place called `name` (``Map3DSignAtlas/word(forName:title:)``),
    /// one of this sheet's own.
    func word(forName name: String, title: Bool = false) -> Int {
        let building = word(self == .japan ? "ビル" : "大樓") ?? 0
        func everyday() -> Int { shops[Int(Map3DSignAtlas.stableHash(name) % UInt32(shops.count))].picture }
        switch self {
        case .taiwan:
            return Map3DSignAtlas.word(forName: name, title: title)
        case .hongKong:
            let word = Map3DSignAtlas.word(forName: name, title: title)
            return word == building || word == mall || shops.contains { $0.picture == word } ? word : title ? building : everyday()
        case .japan:
            // Its words are the trades' own names: one a name holds, the
            // longest first (漫画喫茶 before 喫茶).
            let held = shopWords.filter { name.contains($0) }.max { $0.count < $1.count }
            return held.flatMap(word) ?? (title ? building : everyday())
        }
    }

    /// Minutes after noon a shop selling `word` turns its sign off, by a
    /// share from 0 to 1 (``Map3DSignAtlas/closes(_:share:)``).
    func closes(_ word: Int, share: Float) -> Float {
        guard self == .japan else { return Map3DSignAtlas.closes(word, share: share) }
        return Map3DSignAtlas.closes(Self.japaneseHours(shopWords[word]), share: share)
    }

    // MARK: - Hong Kong

    static let hongKongShops: [Map3DShopName] = ([
        ("超市", 0x16794C), ("麵店", 0x7A1F2B), ("水餃", 0xE8650A), ("咖啡", 0x3A2414), ("麵包", 0xF4F1EA), ("火鍋", 0xC8102E),
        ("書店", 0x1F7A7A), ("花店", 0xD93B7E), ("洗衣店", 0x0F6FC6), ("五金行", 0xF6C400), ("鐘錶行", 0x14213D), ("服飾", 0xD93B7E),
        ("銀行", 0x1757A6), ("診所", 0x16794C), ("牙醫", 0x0F6FC6), ("旅館", 0x14213D), ("美髮", 0xD93B7E), ("寵物", 0xE8650A),
        ("茶行", 0x1F7A7A), ("米店", 0xF4F1EA), ("燒臘", 0xC8102E), ("海產", 0x1757A6), ("粥", 0xF4F1EA), ("鞋店", 0x151515),
        ("布行", 0x7A1F2B), ("冷氣", 0x0F6FC6), ("影印", 0x5A5D61), ("KTV", 0x151515), ("按摩", 0x3A2414),
    ] as [(String, UInt32)]).map { Map3DShopName(name: "街坊" + $0.0, word: $0.0, board: $0.1, sheet: .hongKong) }

    // MARK: - Japan

    /// `tools/map3d-signs/words-japan.json`'s `shopWords`; a test checks
    /// they agree.
    static let japaneseWords = [
        "コンビニ", "スーパー", "喫茶", "甘味処", "カフェ", "ラーメン", "定食", "お弁当",
        "餃子", "うどん", "丼", "珈琲", "パン", "アイス", "焼鳥", "鍋料理",
        "食堂", "酒屋", "文房具", "雑貨", "書店", "花屋", "クリーニング", "青果",
        "金物", "写真館", "薬局", "メガネ", "洋服", "時計", "電器", "バイク",
        "銀行", "内科", "歯科", "旅館", "学習塾", "美容室", "不動産", "携帯",
        "宝くじ", "ペット", "漢方", "自転車", "お茶", "米店", "そば", "焼肉",
        "寿司", "居酒屋", "靴", "呉服", "はんこ", "理容", "和菓子", "印刷",
        "カラオケ", "整体", "漫画喫茶", "ゲーム", "商店街", "ホテル", "ビル", "百貨店",
    ]

    /// Everyday shops of a Japanese street, each in a colour of its trade.
    static let japaneseShops: [Map3DShopName] = ([
        ("コンビニ", 0x1757A6), ("スーパー", 0x16794C), ("喫茶", 0x3A2414), ("カフェ", 0x16794C), ("ラーメン", 0xC8102E),
        ("定食", 0xE8650A), ("お弁当", 0xF6C400), ("餃子", 0xC8102E), ("うどん", 0x14213D), ("丼", 0xE8650A), ("珈琲", 0x3A2414),
        ("パン", 0xF4F1EA), ("焼鳥", 0x7A1F2B), ("食堂", 0xF4F1EA), ("酒屋", 0x14213D), ("文房具", 0x1757A6), ("雑貨", 0x1F7A7A),
        ("書店", 0x1F7A7A), ("花屋", 0xD93B7E), ("クリーニング", 0x0F6FC6), ("青果", 0x16794C), ("金物", 0x5A5D61), ("写真館", 0x151515),
        ("薬局", 0x16794C), ("メガネ", 0x14213D), ("洋服", 0x7A1F2B), ("時計", 0x151515), ("電器", 0x1757A6), ("内科", 0x0F6FC6),
        ("歯科", 0x0F6FC6), ("学習塾", 0xF6C400), ("美容室", 0xD93B7E), ("不動産", 0x16794C), ("自転車", 0xE8650A), ("お茶", 0x1F7A7A),
        ("米店", 0xF4F1EA), ("そば", 0x14213D), ("焼肉", 0x151515), ("寿司", 0x1757A6), ("居酒屋", 0xC8102E), ("靴", 0x5A5D61),
        ("呉服", 0x7A1F2B), ("はんこ", 0x5A5D61), ("理容", 0x1757A6), ("和菓子", 0xF4F1EA), ("印刷", 0x5A5D61), ("整体", 0x16794C),
    ] as [(String, UInt32)]).map { Map3DShopName(name: "町の" + $0.0, word: $0.0, board: $0.1, sheet: .japan) }

    static func japaneseHours(_ word: String) -> Map3DSignAtlas.Hours {
        switch word {
        case "コンビニ", "漫画喫茶", "カラオケ": .allNight
        case "ラーメン", "焼鳥", "鍋料理", "焼肉", "寿司", "居酒屋", "ゲーム", "ホテル", "旅館", "整体": .lateFood
        case "喫茶", "甘味処", "カフェ", "定食", "お弁当", "餃子", "うどん", "丼", "珈琲", "パン", "アイス", "食堂", "そば", "和菓子": .food
        case "銀行", "内科", "歯科", "学習塾", "不動産", "携帯", "漢方", "ビル": .office
        default: .shop
        }
    }
}

extension Map3DRegionLook.Buildings {
    /// Decision 2388: the signs its streets hang; `nil` hangs none
    /// (Finland's plain fronts: no word, poster or banner of anyone's).
    public var signs: Map3DSignSheet? {
        switch self {
        case .taiwan: .taiwan
        case .hongKong: .hongKong
        case .japan: .japan
        case .nordic: nil
        }
    }
}
