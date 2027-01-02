/// Decision 2318: the postcards the player can take: one landmark each,
/// with the lens, the hour and the exposure that suit it. Data on values
/// alone; what a picture needs to count is ``RailPassportEngine``'s.
public struct PostcardSpot: Hashable, Sendable, Codable, Identifiable {
    /// The landmark's name in the 3D map, the postcard's own too: a
    /// landmark has one postcard.
    public let landmarkID: String
    public let region: StationPassportRegion
    /// The city stamp it counts for (``RailPassportStamp/id``).
    public let stampID: String
    public let vantage: PhotoPostcardSightline.Vantage
    public let recommendedLens: PhotoLensPreset
    public let recommendedTimeOfDay: PostcardTimeOfDay
    public let recommendedEV: PhotoExposureBias
    public let title: RailPassportText
    public let tip: RailPassportText
    /// Decision 2586: which passport volume this postcard belongs to (1 for the
    /// initial catalogue; 2+ for later volumes).
    public let volume: Int

    public var id: String { landmarkID }

    public init(landmarkID: String, region: StationPassportRegion, stampID: String, vantage: PhotoPostcardSightline.Vantage,
                recommendedLens: PhotoLensPreset, recommendedTimeOfDay: PostcardTimeOfDay, recommendedEV: PhotoExposureBias,
                title: RailPassportText, tip: RailPassportText, volume: Int = PostcardCatalogue.defaultVolume) {
        self.landmarkID = landmarkID
        self.region = region
        self.stampID = stampID
        self.vantage = vantage
        self.recommendedLens = recommendedLens
        self.recommendedTimeOfDay = recommendedTimeOfDay
        self.recommendedEV = recommendedEV
        self.title = title
        self.tip = tip
        self.volume = volume
    }

    private enum CodingKeys: String, CodingKey {
        case landmarkID, region, stampID, vantage, recommendedLens, recommendedTimeOfDay, recommendedEV, title, tip, volume
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            landmarkID: try container.decode(String.self, forKey: .landmarkID),
            region: try container.decode(StationPassportRegion.self, forKey: .region),
            stampID: try container.decode(String.self, forKey: .stampID),
            vantage: try container.decode(PhotoPostcardSightline.Vantage.self, forKey: .vantage),
            recommendedLens: try container.decode(PhotoLensPreset.self, forKey: .recommendedLens),
            recommendedTimeOfDay: try container.decode(PostcardTimeOfDay.self, forKey: .recommendedTimeOfDay),
            recommendedEV: try container.decode(PhotoExposureBias.self, forKey: .recommendedEV),
            title: try container.decode(RailPassportText.self, forKey: .title),
            tip: try container.decode(RailPassportText.self, forKey: .tip),
            volume: try container.decodeIfPresent(Int.self, forKey: .volume) ?? PostcardCatalogue.defaultVolume
        )
    }
}

/// Decision 2318: when a postcard looks its best. Advice alone: a picture
/// taken at another hour counts too.
public enum PostcardTimeOfDay: String, CaseIterable, Hashable, Sendable, Codable {
    case morning, day, dusk, night
    /// Night in the rain, the lights mirrored on the wet ground.
    case rainyNight

    /// The photo mode's light for it (decision 1414). The rain is the
    /// weather's: no light brings it.
    public var lighting: PhotoLightingOverride {
        switch self {
        case .morning: .dawn
        case .day: .noon
        case .dusk: .dusk
        case .night, .rainyNight: .night
        }
    }
}

/// Decision 2318: a line of the passport in the game's three languages.
public struct RailPassportText: Hashable, Sendable, Codable {
    public let english: String
    public let chinese: String
    public let japanese: String

    public init(_ english: String, _ chinese: String, _ japanese: String) {
        self.english = english
        self.chinese = chinese
        self.japanese = japanese
    }

    public func text(in language: DisplayLanguage) -> String {
        switch language {
        case .english: english
        case .traditionalChinese: chinese
        case .japanese: japanese
        }
    }
}

public enum PostcardCatalogue {
    /// Decision 2586: the first volume's number, and the default when none is named.
    public static let defaultVolume = 1

    // MARK: - Finding one

    /// The passport volumes present in the catalogue, in ascending order.
    public static let volumes: [Int] = Array(Set(spots.map(\.volume))).sorted()

    public static func spot(landmarkID: String) -> PostcardSpot? { byLandmark[landmarkID] }

    /// In the catalogue's order.
    public static func spots(in region: StationPassportRegion) -> [PostcardSpot] { byRegion[region] ?? [] }

    /// Every postcard of `volume`, in the catalogue's order.
    public static func spots(inVolume volume: Int) -> [PostcardSpot] { byVolume[volume] ?? [] }

    /// Every postcard of `region` in `volume`, in the catalogue's order.
    public static func spots(in region: StationPassportRegion, volume: Int) -> [PostcardSpot] {
        (byRegion[region] ?? []).filter { $0.volume == volume }
    }

    /// The postcards that count for a city stamp, in the catalogue's order.
    public static func spots(stampID: String) -> [PostcardSpot] { byStamp[stampID] ?? [] }

    /// The postcards of `volume` that count for a city stamp, in the catalogue's order.
    public static func spots(stampID: String, volume: Int) -> [PostcardSpot] {
        (byStamp[stampID] ?? []).filter { $0.volume == volume }
    }

    private static let byLandmark = Dictionary(spots.map { ($0.landmarkID, $0) }, uniquingKeysWith: { first, _ in first })
    private static let byRegion = Dictionary(grouping: spots, by: \.region)
    private static let byStamp = Dictionary(grouping: spots, by: \.stampID)
    private static let byVolume = Dictionary(grouping: spots, by: \.volume)

    // MARK: - The postcards

    public static let spots: [PostcardSpot] = [
        // Taiwan
        .init(landmarkID: "taipei-101", region: .taiwan, stampID: "tw:city:north",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Bamboo-Stalk Tower of Xinyi", "信義區的竹節高塔", "信義地区の竹節タワー"),
              tip: .init("Free camera: back off about 1.8 km and use 50 mm for the whole tower",
                         "自由鏡頭退到約 1.8 公里，用 50 mm 拍全塔",
                         "自由カメラで約1.8km離れ、50mmで全体を")),
        .init(landmarkID: "tw-landmark-taipei-dome", region: .taiwan, stampID: "tw:city:north",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Taipei Dome", "臺北大巨蛋", "台北の大ドーム"),
              tip: .init("Not visible from the line. Free camera, about 250 m back, 24 mm",
                         "鐵道看不到，自由鏡頭退到約 250 m 用 24 mm",
                         "線路からは見えない。約250m離れて24mmで")),
        .init(landmarkID: "tw-miramar-wheel", region: .taiwan, stampID: "tw:city:north",
              vantage: .trainWindow, recommendedLens: .street, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("The Dazhi Ferris Wheel", "大直的摩天輪", "大直の観覧車"),
              tip: .init("Shoot south from the elevated Wenhu line; the mall hides the base",
                         "文湖線高架車窗朝南拍，商場會擋輪底",
                         "文湖線の高架から南へ。輪の下は商業施設で隠れる")),
        .init(landmarkID: "tw-landmark-taipei-performing-arts-center", region: .taiwan, stampID: "tw:city:north",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .morning, recommendedEV: .init(steps: 0),
              title: .init("Taipei Performing Arts Center", "臺北表演藝術中心", "台北パフォーミングアーツセンター"),
              tip: .init("Faces west from Jiantan's elevated platform; it is close, go wide",
                         "劍潭站高架月台朝西正對，距離近用廣角",
                         "剣潭駅の高架ホームから西へ。近いので広角で")),
        .init(landmarkID: "tw-guandu-bridge", region: .taiwan, stampID: "tw:city:north",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Guandu Bridge", "關渡大橋", "関渡大橋"),
              tip: .init("Look south-west from the riverside Tamsui line; winter sunsets behind it",
                         "淡水線沿河段朝西南，冬天夕陽落在橋後",
                         "淡水線の川沿いから南西へ。冬は夕日が橋の向こうに")),
        .init(landmarkID: "tw-station-tra-taichung", region: .taiwan, stampID: "tw:city:central",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .rainyNight, recommendedEV: .init(steps: -2),
              title: .init("Taichung Station", "臺中車站", "台中駅"),
              tip: .init("Look north-west from the platform to the old hall; rain adds reflections",
                         "高架月台朝西北看舊站房，雨夜有地面倒影",
                         "高架ホームから北西に旧駅舎。雨の夜は路面が映る")),
        .init(landmarkID: "tw-landmark-taichung-intercontinental-baseball", region: .taiwan, stampID: "tw:city:central",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .morning, recommendedEV: .init(steps: 0),
              title: .init("Taichung Intercontinental Ballpark", "臺中洲際棒球場", "台中インターコンチネンタル野球場"),
              tip: .init("About 2 km off the line. Free camera, about 250 m back, 24 mm",
                         "離山線約 2 公里，自由鏡頭退到約 250 m",
                         "山線から約2km。自由カメラで約250m離れて")),
        .init(landmarkID: "tw-wenwu-temple", region: .taiwan, stampID: "tw:city:central",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Wenwu Temple, Sun Moon Lake", "日月潭文武廟", "日月潭の文武廟"),
              tip: .init("Off the line. Free camera from the lake side, about 280 m back",
                         "不在沿線，自由鏡頭從湖面退到約 280 m",
                         "沿線の外。自由カメラで湖側から約280m")),
        .init(landmarkID: "tw-station-hsr-tainan", region: .taiwan, stampID: "tw:city:south",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Shalun High-Speed Rail Station", "沙崙的高鐵站", "沙崙の高速鉄道駅"),
              tip: .init("The viaduct runs over the station; go wide toward the south-west",
                         "高架就在站上方，廣角朝西南拍站房",
                         "高架は駅の真上。広角で南西の駅舎を")),
        .init(landmarkID: "kaohsiung-85-sky-tower", region: .taiwan, stampID: "tw:city:south",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Skyscraper by Kaohsiung Harbour", "高雄港邊的摩天大樓", "高雄港のそばの超高層ビル"),
              tip: .init("Look north-east from the harbourside light rail; sunset lights its face",
                         "環狀輕軌港邊段朝東北，夕照打在正面",
                         "環状ライトレールの港沿いから北東へ。夕日が正面に")),
        // Kansai
        .init(landmarkID: "kansai-abeno-harukas", region: .kansai, stampID: "jp-kansai:city:osaka",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Supertall Tower of Tennoji", "天王寺的超高層大樓", "天王寺の超高層ビル"),
              tip: .init("Right south of Tennoji station; it is close, so look up at 14 mm",
                         "天王寺站南側正對，距離近要 14 mm 仰拍",
                         "天王寺駅の南側すぐ。近いので14mmで見上げて")),
        .init(landmarkID: "kansai-umeda-sky", region: .kansai, stampID: "jp-kansai:city:osaka",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .rainyNight, recommendedEV: .init(steps: -2),
              title: .init("Umeda's Towers Joined in the Sky", "梅田的空中連體大樓", "梅田の空でつながるビル"),
              tip: .init("Only a distant view from the train. Free camera, about 600 m back",
                         "車窗只能遠望，自由鏡頭退到約 600 m",
                         "車窓からは遠目だけ。自由カメラで約600m離れて")),
        .init(landmarkID: "kansai-kyoto-tower", region: .kansai, stampID: "jp-kansai:city:kyoto",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("White Tower by Kyoto Station", "京都站前的白色高塔", "京都駅前の白い塔"),
              tip: .init("The station hall blocks its south side; shoot from the north or 50° off",
                         "站樓擋在塔南側，到站北側或偏 50° 以上拍",
                         "駅ビルが塔の南をふさぐ。駅の北側か50°以上ずらして")),
        .init(landmarkID: "kansai-tsutenkaku", region: .kansai, stampID: "jp-kansai:city:osaka",
              vantage: .trainWindow, recommendedLens: .standard, recommendedTimeOfDay: .rainyNight, recommendedEV: .init(steps: -2),
              title: .init("Lookout Tower of Shinsekai", "新世界的展望塔", "新世界の展望塔"),
              tip: .init("About 390 m north of the loop line; wet streets mirror it at night",
                         "環狀線車窗朝北約 390 m，雨夜看地面倒影",
                         "環状線の車窓から北へ約390m。雨の夜は路面が映る")),
        .init(landmarkID: "kansai-kobe-port-tower", region: .kansai, stampID: "jp-kansai:city:kobe",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("Red Tower of Kobe Harbour", "神戶港的紅色塔", "神戸港の赤い塔"),
              tip: .init("An expressway viaduct cuts across it. Free camera, about 380 m back",
                         "高速路高架切過塔身，自由鏡頭退到約 380 m",
                         "高速道路の高架が横切る。自由カメラで約380m")),
        .init(landmarkID: "kansai-osaka-castle-keep", region: .kansai, stampID: "jp-kansai:city:osaka",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 0),
              title: .init("Osaka Castle Keep", "大阪城天守閣", "大阪城天守閣"),
              tip: .init("Only the top half shows from the train. Free camera, about 200 m back",
                         "車窗只見天守上半，自由鏡頭退到約 200 m",
                         "車窓からは上半分だけ。自由カメラで約200m離れて")),
        .init(landmarkID: "kansai-kyoto-toji-pagoda", region: .kansai, stampID: "jp-kansai:city:kyoto",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Five-Storey Pagoda of To-ji", "東寺五重塔", "東寺の五重塔"),
              tip: .init("Seen far south from the Shinkansen viaduct. Free camera, 190 m back",
                         "新幹線高架朝南可遠望，自由鏡頭退到約 190 m",
                         "新幹線の高架から南に遠く。自由カメラで約190m")),
        .init(landmarkID: "kansai-kiyomizu-dera", region: .kansai, stampID: "jp-kansai:city:kyoto",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Kiyomizu-dera Temple", "清水寺", "清水寺"),
              tip: .init("On the Higashiyama slope, out of the line's sight. Free camera, 250 m",
                         "東山山腰看不到鐵道，自由鏡頭退到約 250 m",
                         "東山の中腹で線路から見えない。自由カメラで約250m")),
        .init(landmarkID: "kansai-fushimi-inari", region: .kansai, stampID: "jp-kansai:city:kyoto",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Fushimi Inari Taisha", "伏見稻荷大社", "伏見稲荷大社"),
              tip: .init("About 350 m east of the line; facing east, it is front-lit at dusk",
                         "鐵道東側約 350 m，朝東拍黃昏是順光",
                         "線路の東約350m。東向きなので夕方は順光")),
        .init(landmarkID: "jp-station-kyoto", region: .kansai, stampID: "jp-kansai:city:kyoto",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("Kyoto Station", "京都車站", "京都駅"),
              tip: .init("Right on the line; go wide to the north. For the whole hall, step back",
                         "就在線上，廣角朝北；全景要退到站北側",
                         "線路の真上。広角で北へ。全景は駅の北側から")),
        // Kyushu and Yamaguchi
        .init(landmarkID: "fukuoka-tower", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:fukuoka",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Seaside Tower of Momochihama", "百道濱的海邊高塔", "百道浜の海辺のタワー"),
              tip: .init("The subway runs underground here. Free camera, about 810 m back",
                         "地鐵在地下看不到，自由鏡頭退到約 810 m",
                         "地下鉄は地下で見えない。自由カメラで約810m")),
        .init(landmarkID: "fukuoka-dome", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:fukuoka",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Domed Ballpark by Tojinmachi", "唐人町旁的巨蛋球場", "唐人町そばのドーム球場"),
              tip: .init("Not visible from the line. Free camera from the sea side, 340 m back",
                         "鐵道看不到，自由鏡頭從海側退到約 340 m",
                         "線路から見えない。自由カメラで海側から約340m")),
        .init(landmarkID: "hakata-station", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:fukuoka",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .rainyNight, recommendedEV: .init(steps: -2),
              title: .init("Hakata Station", "博多車站", "博多駅"),
              tip: .init("Right on the line; for the whole hall, step back to the front square",
                         "就在線上，站房全景要退到站前廣場",
                         "線路の真上。駅舎の全景は駅前広場から")),
        .init(landmarkID: "kumamoto-castle-keep", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:kumamoto",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 0),
              title: .init("Kumamoto Castle Keep", "熊本城天守", "熊本城の天守"),
              tip: .init("Needs 100 mm or more from the tram. Free camera, about 160 m back",
                         "市電車窗要 100 mm 以上，自由鏡頭退約 160 m",
                         "市電の窓からは100mm以上。自由カメラで約160m")),
        .init(landmarkID: "jp-landmark-huis-ten-bosch", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:nagasaki",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Dutch-Style Harbour Town, Sasebo", "佐世保的荷蘭風街區", "佐世保のオランダ風の街並み"),
              tip: .init("About 16 km from the game's lines. Free camera only",
                         "離遊戲鐵道約 16 公里，只能自由鏡頭",
                         "ゲームの線路から約16km。自由カメラのみ")),
        .init(landmarkID: "oita-beppu-tower", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:beppu-oita",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Lookout Tower of Beppu", "別府的展望塔", "別府の展望タワー"),
              tip: .init("About 400 m off the line; blocks hide its base. Free camera, 350 m",
                         "離日豐本線約 400 m，大樓擋下半，退約 350 m",
                         "日豊本線から約400m。ビルが下半分を隠す。約350m")),
        .init(landmarkID: "jp-station-kagoshima-chuo", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:kagoshima",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Kagoshima-Chuo Station", "鹿兒島中央車站", "鹿児島中央駅"),
              tip: .init("The Shinkansen viaduct is on top; go wide toward the north-east",
                         "新幹線高架就在站上，廣角朝東北拍站前",
                         "新幹線の高架は駅の上。広角で北東の駅前を")),
        .init(landmarkID: "yamaguchi-kaikyo-yume-tower", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:fukuoka",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Strait Lookout Tower, Shimonoseki", "下關的海峽展望塔", "下関の海峡展望タワー"),
              tip: .init("About 6 km from the Shinkansen. Free camera, about 540 m back",
                         "離新幹線約 6 公里，自由鏡頭退到約 540 m",
                         "新幹線から約6km。自由カメラで約540m離れて")),
        .init(landmarkID: "jp-castles-kokura", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:fukuoka",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Kokura Castle", "小倉城", "小倉城"),
              tip: .init("City blocks and the monorail get in the way. Free camera, 130 m back",
                         "市區大樓與單軌擋視線，自由鏡頭退約 130 m",
                         "ビルとモノレールが視線をさえぎる。自由カメラで約130m")),
        .init(landmarkID: "nagasaki-oura-church", region: .kyushuYamaguchi, stampID: "jp-kyushu:city:nagasaki",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Oura Church", "大浦天主堂", "大浦天主堂"),
              tip: .init("Needs 100 mm or more from the tram. Free camera, about 90 m back",
                         "電車車窗要 100 mm 以上，自由鏡頭退約 90 m",
                         "電車の窓からは100mm以上。自由カメラで約90m")),
        // Hong Kong
        .init(landmarkID: "hk-peak-tower", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("Lookout atop Victoria Peak", "太平山頂的觀景台", "ビクトリアピークの展望台"),
              tip: .init("The game has no Peak funicular. Free camera, about 160 m back",
                         "遊戲沒有山頂纜車，自由鏡頭退到約 160 m",
                         "ゲームに山頂のケーブルカーはない。自由カメラで約160m")),
        .init(landmarkID: "hk-m-plus", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("West Kowloon Visual Culture Museum", "西九的視覺文化博物館", "西九龍の視覚文化ミュージアム"),
              tip: .init("The railway runs underground. Free camera from the shore, 330 m back",
                         "鐵道在地下，自由鏡頭從海濱退到約 330 m",
                         "鉄道は地下。自由カメラで海辺から約330m")),
        .init(landmarkID: "hk-observation-wheel", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .rainyNight, recommendedEV: .init(steps: -2),
              title: .init("Ferris Wheel on Central's Waterfront", "中環海濱的摩天輪", "中環の海辺の観覧車"),
              tip: .init("Central's railways are underground; shoot from the water or across it",
                         "中環一帶鐵道都在地下，從海上或對岸拍",
                         "中環の鉄道は地下。海の上か対岸から")),
        .init(landmarkID: "hk-tiantan-buddha", region: .hongKong, stampID: "hk:city:nt-lantau",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("Tian Tan Buddha", "天壇大佛", "天壇大仏"),
              tip: .init("A gateway stands in front; shift 20° left or right, or go higher",
                         "牌坊在正前方，鏡頭左右偏 20° 或升高避開",
                         "正面に牌坊。左右に20°ずらすか高い位置から")),
        .init(landmarkID: "hk-palace-museum", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -3),
              title: .init("West Kowloon Palace Art Museum", "西九的宮廷文物博物館", "西九龍の宮廷文物博物館"),
              tip: .init("The railway runs underground. Free camera from the shore, 220 m back",
                         "鐵道在地下，自由鏡頭從海濱退到約 220 m",
                         "鉄道は地下。自由カメラで海辺から約220m")),
        .init(landmarkID: "hk-wong-tai-sin", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: -1),
              title: .init("Wong Tai Sin Temple", "黃大仙祠", "黄大仙廟"),
              tip: .init("Wong Tai Sin station is underground. Free camera, about 160 m back",
                         "黃大仙站在地下，自由鏡頭退到約 160 m",
                         "黄大仙駅は地下。自由カメラで約160m")),
        .init(landmarkID: "hk-chi-lin-nunnery", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 0),
              title: .init("Chi Lin Nunnery", "志蓮淨苑", "志蓮浄苑"),
              tip: .init("Only the roofs show from the viaduct. Free camera, about 240 m back",
                         "高架段只見屋頂，自由鏡頭退到約 240 m",
                         "高架からは屋根だけ。自由カメラで約240m")),
        .init(landmarkID: "hk-che-kung-temple", region: .hongKong, stampID: "hk:city:nt-lantau",
              vantage: .trainWindow, recommendedLens: .wide, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 0),
              title: .init("Che Kung Temple", "車公廟", "車公廟"),
              tip: .init("Faces south-east from the elevated station; the roofs stay clear",
                         "車公廟站高架朝東南正對，廟頂不被擋",
                         "車公廟駅の高架から南東に正対。屋根は隠れない")),
        .init(landmarkID: "hk-kai-tak-stadium", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .morning, recommendedEV: .init(steps: 0),
              title: .init("Kai Tak Main Stadium", "啟德的主場館", "啓徳のメインスタジアム"),
              tip: .init("Nearby railways are underground. Free camera, about 310 m back",
                         "周邊的鐵道在地下，自由鏡頭退到約 310 m",
                         "近くの鉄道は地下。自由カメラで約310m")),
        .init(landmarkID: "hk-west-kowloon-station", region: .hongKong, stampID: "hk:city:island-kowloon",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("Hong Kong West Kowloon Station", "香港西九龍站", "香港西九龍駅"),
              tip: .init("The station is underground; shoot the roof park from street level",
                         "車站本身在地下，屋頂公園要從地面拍",
                         "駅は地下。屋上の公園は地上から")),
        // Rovaniemi
        .init(landmarkID: "rovaniemi-candle-bridge", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .trainWindow, recommendedLens: .wide, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("Lumberjack's Candle Bridge", "伐木工燭光橋", "木こりのろうそく橋"),
              tip: .init("Look west from the Kemijärvi line to take in the whole bridge",
                         "凱米耶爾維線車窗朝西，可拍到全橋",
                         "ケミヤルヴィ線の車窓から西に橋の全景")),
        .init(landmarkID: "rovaniemi-church", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .trainWindow, recommendedLens: .wide, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 3),
              title: .init("Rovaniemi Church", "羅瓦涅米教堂", "ロヴァニエミ教会"),
              tip: .init("About 90 m south of the line; add 1 EV for winter snow",
                         "鐵道南側約 90 m，冬天雪景加 1 EV",
                         "線路の南約90m。冬の雪景色は+1EV")),
        .init(landmarkID: "fi-landmark-rovaniemi-ounasvaara-ski-jump", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 3),
              title: .init("Ounasvaara Ski Jump", "奧納斯瓦拉跳台", "オウナスヴァーラのジャンプ台"),
              tip: .init("Forest hides its lower part. Free camera, about 300 m back",
                         "山坡森林擋下段，自由鏡頭退到約 300 m",
                         "森が下の部分を隠す。自由カメラで約300m")),
        .init(landmarkID: "rovaniemi-arctic-village", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -2),
              title: .init("Village on the Arctic Circle", "北極圈線上的村落", "北極圏の線上にある村"),
              tip: .init("About 2 km from the line. Free camera, about 180 m back",
                         "離鐵道約 2 公里，自由鏡頭退到約 180 m",
                         "線路から約2km。自由カメラで約180m")),
        .init(landmarkID: "fi-landmark-rovaniemi-pilke", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 2),
              title: .init("Timber Forest Science House", "木構森林科學館", "木造の森林科学館"),
              tip: .init("The museum to the north-east blocks it; shoot from the south-east",
                         "北極館在東北側擋住，改從東南朝西北拍",
                         "北東の博物館がさえぎる。南東から北西に向けて")),
        .init(landmarkID: "fi-landmark-rovaniemi-aalto-center", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .trainWindow, recommendedLens: .ultraWide, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 3),
              title: .init("Aalto Centre", "阿爾托中心", "アアルト・センター"),
              tip: .init("About 90 m north of the line; nearby blocks hide its sides",
                         "鐵道北側約 90 m，周邊樓房擋住側面",
                         "線路の北約90m。周りの建物が側面を隠す")),
        .init(landmarkID: "rovaniemi-glass-gallery", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .night, recommendedEV: .init(steps: -3),
              title: .init("Glass Gallery of the Arctic Museum", "北極館的玻璃長廊", "北極博物館のガラス回廊"),
              tip: .init("Riverside trees block it; shoot from across the river, 200 m back",
                         "河岸樹林擋住，從河對岸退到約 200 m",
                         "川岸の林がさえぎる。対岸から約200m")),
        .init(landmarkID: "fi-landmark-rovaniemi-korundi", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .freeCamera, recommendedLens: .wide, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 2),
              title: .init("Korundi House of Culture", "科倫迪文化館", "コルンディ文化会館"),
              tip: .init("Low and hemmed in by blocks. Free camera, about 140 m away",
                         "低矮又被樓房擋，自由鏡頭約 140 m 近拍",
                         "低くてビルに隠れる。自由カメラで約140mから")),
        .init(landmarkID: "fi-landmark-kemijarvi-church", region: .rovaniemi, stampID: "fi-rovaniemi:city:rovaniemi",
              vantage: .freeCamera, recommendedLens: .standard, recommendedTimeOfDay: .dusk, recommendedEV: .init(steps: 2),
              title: .init("Kemijärvi Church", "凱米耶爾維教堂", "ケミヤルヴィ教会"),
              tip: .init("About 1.6 km east of the line; open lakeshore. Free camera, 330 m",
                         "鐵道東約 1.6 公里，湖岸開闊，退到約 330 m",
                         "線路の東約1.6km。湖岸は開けている。約330m")),
    ]
}

// MARK: - Written down

extension PhotoPostcardSightline {
    /// Where a postcard is best taken from: a train's window or the free
    /// camera, as ``Plan/mode`` tells them apart.
    public typealias Vantage = Mode
}

extension StationPassportRegion: Codable {}
extension StationPassportFrame: Codable {}
extension PhotoLensPreset: Codable {}

extension PhotoExposureBias: Codable {
    /// Its ``steps``; one off the dial is held at the dial's end.
    public init(from decoder: any Decoder) throws {
        self.init(steps: try decoder.singleValueContainer().decode(Int.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(steps)
    }
}

extension PhotoPostcardSightline.Mode: Codable {
    private enum Name: String, Codable { case trainWindow, freeCamera }

    public init(from decoder: any Decoder) throws {
        self = switch try decoder.singleValueContainer().decode(Name.self) {
        case .trainWindow: .trainWindow
        case .freeCamera: .freeCamera
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(self == .trainWindow ? Name.trainWindow : .freeCamera)
    }
}
