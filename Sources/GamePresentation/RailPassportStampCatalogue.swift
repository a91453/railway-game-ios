/// Decision 2318: a city's stamp in the railway passport: grey until
/// passenger trains have called at enough stations of the city and enough
/// of its postcards are taken, then in colour. Apart from the stamp each
/// station has of its own (decisions 348 and 2066).
public struct RailPassportStamp: Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let region: StationPassportRegion
    public let frameShape: StationPassportFrame
    /// How many different stations of the city.
    public let requiredStationStops: Int
    /// How many different postcards of the city; 0 for a city with none.
    public let requiredPostcards: Int
    public let name: RailPassportText
    public let unlockHint: RailPassportText
    /// What the passport gains when it is unlocked.
    public let rewardText: RailPassportText
    /// Decision 2586: which passport volume this stamp belongs to (1 for the
    /// initial 15 city stamps; 2+ for later volumes).
    public let volume: Int

    public init(id: String, region: StationPassportRegion, frameShape: StationPassportFrame, requiredStationStops: Int,
                requiredPostcards: Int, name: RailPassportText, unlockHint: RailPassportText, rewardText: RailPassportText,
                volume: Int = RailPassportStampCatalogue.defaultVolume) {
        self.id = id
        self.region = region
        self.frameShape = frameShape
        self.requiredStationStops = requiredStationStops
        self.requiredPostcards = requiredPostcards
        self.name = name
        self.unlockHint = unlockHint
        self.rewardText = rewardText
        self.volume = volume
    }

    private enum CodingKeys: String, CodingKey {
        case id, region, frameShape, requiredStationStops, requiredPostcards, name, unlockHint, rewardText, volume
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            region: try container.decode(StationPassportRegion.self, forKey: .region),
            frameShape: try container.decode(StationPassportFrame.self, forKey: .frameShape),
            requiredStationStops: try container.decode(Int.self, forKey: .requiredStationStops),
            requiredPostcards: try container.decode(Int.self, forKey: .requiredPostcards),
            name: try container.decode(RailPassportText.self, forKey: .name),
            unlockHint: try container.decode(RailPassportText.self, forKey: .unlockHint),
            rewardText: try container.decode(RailPassportText.self, forKey: .rewardText),
            volume: try container.decodeIfPresent(Int.self, forKey: .volume) ?? RailPassportStampCatalogue.defaultVolume
        )
    }
}

public enum RailPassportStampCatalogue {
    /// Decision 2586: the first volume's number, and the default when none is named.
    public static let defaultVolume = 1

    // MARK: - Finding one

    /// The passport volumes present in the catalogue, in ascending order.
    public static let volumes: [Int] = Array(Set(stamps.map(\.volume))).sorted()

    public static func stamp(id: String) -> RailPassportStamp? { byID[id] }

    /// In the catalogue's order.
    public static func stamps(in region: StationPassportRegion) -> [RailPassportStamp] { byRegion[region] ?? [] }

    /// Every stamp of `volume`, in the catalogue's order.
    public static func stamps(inVolume volume: Int) -> [RailPassportStamp] { byVolume[volume] ?? [] }

    /// Every stamp of `region` in `volume`, in the catalogue's order.
    public static func stamps(in region: StationPassportRegion, volume: Int) -> [RailPassportStamp] {
        (byRegion[region] ?? []).filter { $0.volume == volume }
    }

    private static let byID = Dictionary(stamps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    private static let byRegion = Dictionary(grouping: stamps, by: \.region)
    private static let byVolume = Dictionary(grouping: stamps, by: \.volume)

    // MARK: - Checking the tables

    /// Something wrong with a stamp or a postcard, by its ID.
    public enum Problem: Hashable, Sendable {
        case repeatedStamp(String)
        case repeatedPostcard(String)
        /// A stamp nothing has to be done for, or with a negative requirement.
        case freeStamp(String)
        /// A stamp that asks for more postcards than its city has in its volume.
        case tooFewPostcards(String)
        /// A postcard whose stamp there is none of, or one of another region or volume.
        case strayPostcard(String)
        /// An empty line in one of the languages.
        case missingText(String)
        /// A stamp or postcard whose volume number is less than 1.
        case invalidVolume(String)
    }

    /// Whether every stamp can be unlocked and every postcard counts for one.
    public static var isValid: Bool { problems().isEmpty }

    static func problems(stamps: [RailPassportStamp] = stamps, postcards: [PostcardSpot] = PostcardCatalogue.spots) -> [Problem] {
        var found: [Problem] = []
        var stampMeta: [String: (region: StationPassportRegion, volume: Int)] = [:]
        func isMissing(_ texts: [RailPassportText]) -> Bool {
            texts.contains { text in DisplayLanguage.allCases.contains { text.text(in: $0).allSatisfy(\.isWhitespace) } }
        }
        for stamp in stamps {
            if stampMeta.updateValue((stamp.region, stamp.volume), forKey: stamp.id) != nil { found.append(.repeatedStamp(stamp.id)) }
            if stamp.volume < 1 { found.append(.invalidVolume(stamp.id)) }
            if stamp.requiredStationStops < 1 || stamp.requiredPostcards < 0 { found.append(.freeStamp(stamp.id)) }
            if postcards.count(where: { $0.stampID == stamp.id && $0.volume == stamp.volume }) < stamp.requiredPostcards {
                found.append(.tooFewPostcards(stamp.id))
            }
            if isMissing([stamp.name, stamp.unlockHint, stamp.rewardText]) { found.append(.missingText(stamp.id)) }
        }
        var seen = Set<String>()
        for postcard in postcards {
            if !seen.insert(postcard.id).inserted { found.append(.repeatedPostcard(postcard.id)) }
            if postcard.volume < 1 { found.append(.invalidVolume(postcard.id)) }
            let expected = stampMeta[postcard.stampID]
            if expected?.region != postcard.region || expected?.volume != postcard.volume { found.append(.strayPostcard(postcard.id)) }
            if isMissing([postcard.title, postcard.tip]) { found.append(.missingText(postcard.id)) }
        }
        return found
    }

    // MARK: - The stamps

    public static let stamps: [RailPassportStamp] = [
        // Taiwan
        .init(id: "tw:city:north", region: .taiwan, frameShape: .circle, requiredStationStops: 3, requiredPostcards: 1,
              name: .init("North Taiwan: River Mouth", "北台灣・河口", "台湾北部・河口"),
              unlockHint: .init("Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                                "在北台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                                "台湾北部で旅客列車を3駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour and a gold river line joins the cover",
                                "北台灣章轉成彩色，護照封面加一道河口金線",
                                "台湾北部のスタンプがカラーに。表紙に河口の金の線")),
        .init(id: "tw:city:central", region: .taiwan, frameShape: .circle, requiredStationStops: 3, requiredPostcards: 1,
              name: .init("Central Taiwan: Hills and Lake", "中台灣・山線湖光", "台湾中部・山の線と湖"),
              unlockHint: .init("Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                                "在中台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                                "台湾中部で旅客列車を3駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a border of rice ears",
                                "中台灣章轉成彩色，內頁加一圈稻穗花邊",
                                "台湾中部のスタンプがカラーに。稲穂の飾り枠つき")),
        .init(id: "tw:city:south", region: .taiwan, frameShape: .circle, requiredStationStops: 3, requiredPostcards: 1,
              name: .init("South Taiwan: Harbour City", "南台灣・港都", "台湾南部・港町"),
              unlockHint: .init("Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                                "在南台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                                "台湾南部で旅客列車を3駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a sprig of flame-tree flowers",
                                "南台灣章轉成彩色，內頁加一枝鳳凰花",
                                "台湾南部のスタンプがカラーに。鳳凰木の花を添えて")),
        .init(id: "tw:city:east", region: .taiwan, frameShape: .circle, requiredStationStops: 3, requiredPostcards: 0,
              name: .init("East Taiwan: Valley and Sea", "東台灣・縱谷與海", "台湾東部・縦谷と海"),
              unlockHint: .init("Have passenger trains call at 3 stations here",
                                "在東台灣讓載客列車停靠 3 座車站",
                                "台湾東部で旅客列車を3駅に停める"),
              rewardText: .init("The stamp turns to colour with a line of breaking waves",
                                "東台灣章轉成彩色，內頁加一道浪花",
                                "台湾東部のスタンプがカラーに。波しぶきの線つき")),
        // Kansai
        .init(id: "jp-kansai:city:osaka", region: .kansai, frameShape: .octagon, requiredStationStops: 3, requiredPostcards: 1,
              name: .init("Osaka: River City and Castle", "大阪・水都與城", "大阪・水の都と城"),
              unlockHint: .init("Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                                "在大阪讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                                "大阪で旅客列車を3駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a strip of lights on the river",
                                "大阪章轉成彩色，內頁加一排河面燈影",
                                "大阪のスタンプがカラーに。川面の灯りの帯つき")),
        .init(id: "jp-kansai:city:kyoto", region: .kansai, frameShape: .vermilionTorii, requiredStationStops: 3, requiredPostcards: 1,
              name: .init("Kyoto: Vermilion Gates and Pagoda", "京都・朱門與古塔", "京都・朱の門と古い塔"),
              unlockHint: .init("Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                                "在京都讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                                "京都で旅客列車を3駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a red maple leaf",
                                "京都章轉成彩色，內頁加一片紅楓",
                                "京都のスタンプがカラーに。紅葉をひとひら")),
        .init(id: "jp-kansai:city:kobe", region: .kansai, frameShape: .octagon, requiredStationStops: 2, requiredPostcards: 1,
              name: .init("Kobe: Harbour and Hills", "神戶・港與山", "神戸・港と山"),
              unlockHint: .init("Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                                "在神戶讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                                "神戸で旅客列車を2駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a small anchor",
                                "神戶章轉成彩色，內頁加一枚小錨",
                                "神戸のスタンプがカラーに。小さな錨つき")),
        // Kyushu and Yamaguchi
        .init(id: "jp-kyushu:city:fukuoka", region: .kyushuYamaguchi, frameShape: .octagon, requiredStationStops: 3, requiredPostcards: 1,
              name: .init("Fukuoka: Bay and Strait", "福岡・海灣與海峽", "福岡・湾と海峡"),
              unlockHint: .init("Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                                "在福岡讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                                "福岡で旅客列車を3駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a paper lantern",
                                "福岡章轉成彩色，內頁加一盞紙燈籠",
                                "福岡のスタンプがカラーに。紙の提灯つき")),
        .init(id: "jp-kyushu:city:nagasaki", region: .kyushuYamaguchi, frameShape: .octagon, requiredStationStops: 2, requiredPostcards: 1,
              name: .init("Nagasaki: Slopes and Trams", "長崎・坡道與電車", "長崎・坂道と電車"),
              unlockHint: .init("Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                                "在長崎讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                                "長崎で旅客列車を2駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a double-arched stone bridge",
                                "長崎章轉成彩色，內頁加一座雙拱石橋",
                                "長崎のスタンプがカラーに。二連アーチの石橋つき")),
        .init(id: "jp-kyushu:city:kagoshima", region: .kyushuYamaguchi, frameShape: .stationWindow, requiredStationStops: 2, requiredPostcards: 1,
              name: .init("Kagoshima: Volcano Bay", "鹿兒島・火山灣", "鹿児島・火山の湾"),
              unlockHint: .init("Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                                "在鹿兒島讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                                "鹿児島で旅客列車を2駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a wisp of volcanic smoke",
                                "鹿兒島章轉成彩色，內頁加一縷火山煙",
                                "鹿児島のスタンプがカラーに。噴煙のひとすじつき")),
        .init(id: "jp-kyushu:city:beppu-oita", region: .kyushuYamaguchi, frameShape: .octagon, requiredStationStops: 2, requiredPostcards: 1,
              name: .init("Beppu-Oita: Hot-Spring Steam", "別府大分・湯煙", "別府大分・湯けむり"),
              unlockHint: .init("Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                                "在別府大分讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                                "別府大分で旅客列車を2駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with three plumes of steam",
                                "別府大分章轉成彩色，內頁加三道湯煙",
                                "別府大分のスタンプがカラーに。湯けむり三本つき")),
        .init(id: "jp-kyushu:city:kumamoto", region: .kyushuYamaguchi, frameShape: .octagon, requiredStationStops: 2, requiredPostcards: 1,
              name: .init("Kumamoto: Stone Walls and Volcano", "熊本・石垣與火山", "熊本・石垣と火山"),
              unlockHint: .init("Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                                "在熊本讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                                "熊本で旅客列車を2駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a curved stone wall",
                                "熊本章轉成彩色，內頁加一段弧形石垣",
                                "熊本のスタンプがカラーに。反りの石垣つき")),
        // Hong Kong
        .init(id: "hk:city:island-kowloon", region: .hongKong, frameShape: .circle, requiredStationStops: 3, requiredPostcards: 1,
              name: .init("Island and Kowloon: The Harbour", "港島九龍・維港", "香港島・九龍・港の夜"),
              unlockHint: .init("Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                                "在港島九龍讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                                "香港島・九龍で旅客列車を3駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a red sail",
                                "港島九龍章轉成彩色，內頁加一面紅帆",
                                "香港島・九龍のスタンプがカラーに。赤い帆つき")),
        .init(id: "hk:city:nt-lantau", region: .hongKong, frameShape: .circle, requiredStationStops: 2, requiredPostcards: 1,
              name: .init("New Territories and Lantau", "新界大嶼山・山與廟", "新界・ランタオ・山と廟"),
              unlockHint: .init("Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                                "在新界大嶼山讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                                "新界・ランタオで旅客列車を2駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a lotus flower",
                                "新界大嶼山章轉成彩色，內頁加一朵蓮花",
                                "新界・ランタオのスタンプがカラーに。蓮の花つき")),
        // Rovaniemi
        .init(id: "fi-rovaniemi:city:rovaniemi", region: .rovaniemi, frameShape: .snowflakeArctic, requiredStationStops: 2, requiredPostcards: 1,
              name: .init("Rovaniemi: The Arctic Circle", "羅瓦涅米・北極圈", "ロヴァニエミ・北極圏"),
              unlockHint: .init("Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                                "在羅瓦涅米讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                                "ロヴァニエミで旅客列車を2駅に停める。撮影スポットで1枚撮る"),
              rewardText: .init("The stamp turns to colour with a band of aurora",
                                "羅瓦涅米章轉成彩色，內頁加一道極光",
                                "ロヴァニエミのスタンプがカラーに。オーロラの帯つき")),
    ]
}
