import GameCore

// Decision 1591: the seasonal sightseeing specials and event extras of
// Taiwan and Japan (decision 2584: and of Hong Kong and Rovaniemi), as contracts the operations board reads (see
// ``SeasonalTourismSpecialEngine``). Every number is a whole number: the
// peak demand is in basis points (10,000 = 1×), so nothing here is a
// floating-point value. Nothing is kept; the board is read from the month
// and the stations the player has opened.

/// Which side of the board a seasonal special belongs to.
public enum SeasonalTourismRegion: String, CaseIterable, Hashable, Sendable, Identifiable {
    case taiwan
    case japan
    case hongKong
    case rovaniemi

    public var id: String { rawValue }

    /// Its name on the board.
    public var title: GarageTrainStories.Trilingual {
        switch self {
        case .taiwan: GarageTrainStories.Trilingual("Taiwan", "台灣", "台湾")
        case .japan: GarageTrainStories.Trilingual("Japan", "日本", "日本")
        case .hongKong: GarageTrainStories.Trilingual("Hong Kong", "香港", "香港")
        case .rovaniemi: GarageTrainStories.Trilingual("Rovaniemi", "羅瓦涅米", "ロヴァニエミ")
        }
    }

    public func title(in language: DisplayLanguage) -> String {
        title.text(in: language)
    }
}

/// One seasonal sightseeing special or event extra: when it runs, how much
/// busier its stations get, which stations it needs, which train suits it,
/// and its name and story in three languages.
public struct SeasonalTourismSpecialSpec: Identifiable, Equatable, Sendable {
    /// The basis points of 1× demand.
    public static let basisPointScale = 10_000
    /// The highest peak a contract may ask for (3×), so the engine's
    /// arithmetic stays far inside `Int64`.
    public static let maximumPeakBasisPoints = 30_000

    public let id: String
    public let region: SeasonalTourismRegion
    /// The months it runs, 1 to 12.
    public let months: Set<Int>
    /// Whether it runs only on weekends and holidays inside those months.
    public let weekendsOnly: Bool
    /// The stations' demand in season, in basis points (13,500 = 1.35×).
    public let peakDemandBasisPoints: Int
    /// The extra runs a day the real operator adds at the peak; the most
    /// extra sets the board recommends.
    public let suggestedExtraRuns: Int
    /// The sightseers a day the event draws to its stations at 1×, before
    /// the peak.
    public let baseDailyVisitors: Int
    /// The seats one set of ``trainKey`` offers.
    public let seatsPerConsist: Int
    /// The stations it calls at, in running order.
    public let stations: [ExplorationStop]
    /// How many of ``stations`` the player must have opened for it to run.
    public let requiredStationCount: Int
    /// The train it suits: a ``Map3DShowcase`` key (a registered train's
    /// ``Map3DTrainRegistration/id`` or a hand-written Taiwan set's key).
    public let trainKey: String
    public let title: GarageTrainStories.Trilingual
    public let summary: GarageTrainStories.Trilingual

    public init(
        id: String,
        region: SeasonalTourismRegion,
        months: Set<Int>,
        weekendsOnly: Bool = false,
        peakDemandBasisPoints: Int,
        suggestedExtraRuns: Int,
        baseDailyVisitors: Int,
        seatsPerConsist: Int,
        stations: [ExplorationStop],
        requiredStationCount: Int,
        trainKey: String,
        title: GarageTrainStories.Trilingual,
        summary: GarageTrainStories.Trilingual
    ) {
        self.id = id
        self.region = region
        self.months = months
        self.weekendsOnly = weekendsOnly
        self.peakDemandBasisPoints = peakDemandBasisPoints
        self.suggestedExtraRuns = suggestedExtraRuns
        self.baseDailyVisitors = baseDailyVisitors
        self.seatsPerConsist = seatsPerConsist
        self.stations = stations
        self.requiredStationCount = requiredStationCount
        self.trainKey = trainKey
        self.title = title
        self.summary = summary
    }

    /// Whether it runs in `month` (1 to 12).
    public func runs(inMonth month: Int) -> Bool {
        months.contains(month)
    }

    /// The months it runs, in order.
    public var sortedMonths: [Int] { months.sorted() }

    public func title(in language: DisplayLanguage) -> String { title.text(in: language) }
    public func summary(in language: DisplayLanguage) -> String { summary.text(in: language) }
}

extension SeasonalTourismSpecialSpec {
    /// Every contract, Taiwan's first; the board keeps this order among
    /// specials of the same standing.
    public static let catalog: [SeasonalTourismSpecialSpec] = taiwan + japan + hongKong + rovaniemi

    /// The contract `id`.
    public static func spec(_ id: String) -> SeasonalTourismSpecialSpec? {
        catalog.first { $0.id == id }
    }

    static let taiwan: [SeasonalTourismSpecialSpec] = [
        SeasonalTourismSpecialSpec(
            id: "tw-pingxi-lantern-extras",
            region: .taiwan,
            months: [2],
            peakDemandBasisPoints: 18_000,
            suggestedExtraRuns: 8,
            baseDailyVisitors: 6_000,
            seatsPerConsist: 300,
            stations: [
                ExplorationStop(nameZH: "瑞芳", nameEN: "Ruifang", nameJA: "瑞芳"),
                ExplorationStop(nameZH: "十分", nameEN: "Shifen", nameJA: "十分"),
                ExplorationStop(nameZH: "平溪", nameEN: "Pingxi", nameJA: "平渓"),
                ExplorationStop(nameZH: "菁桐", nameEN: "Jingtong", nameJA: "菁桐"),
            ],
            requiredStationCount: 4,
            trainKey: "dieselRailcar",
            title: GarageTrainStories.Trilingual(
                "Pingxi Sky Lantern Festival extras",
                "平溪天燈節加班車",
                "平渓天灯祭の臨時列車"
            ),
            summary: GarageTrainStories.Trilingual(
                "Lantern night fills the valley: extra railcars shuttle crowds from Ruifang up to Shifen, Pingxi and Jingtong.",
                "天燈節湧入大批遊客，加開柴油客車從瑞芳往返十分、平溪與菁桐，把人潮送進山谷。",
                "天灯祭の夜は谷が人でいっぱい。瑞芳から十分・平渓・菁桐へ気動車を増発して見物客を運ぶ。"
            )
        ),
        SeasonalTourismSpecialSpec(
            id: "tw-shanlan-rice-waves",
            region: .taiwan,
            months: [5, 6, 10, 11],
            peakDemandBasisPoints: 14_000,
            suggestedExtraRuns: 2,
            baseDailyVisitors: 1_500,
            seatsPerConsist: 200,
            stations: [
                ExplorationStop(nameZH: "花蓮", nameEN: "Hualien", nameJA: "花蓮"),
                ExplorationStop(nameZH: "光復", nameEN: "Guangfu", nameJA: "光復"),
                ExplorationStop(nameZH: "瑞穗", nameEN: "Ruisui", nameJA: "瑞穂"),
                ExplorationStop(nameZH: "玉里", nameEN: "Yuli", nameJA: "玉里"),
                ExplorationStop(nameZH: "池上", nameEN: "Chishang", nameJA: "池上"),
            ],
            requiredStationCount: 4,
            trainKey: "SHANLAN",
            title: GarageTrainStories.Trilingual(
                "Shan-Lan rice-wave sightseeing train",
                "山嵐號稻浪景觀列車",
                "山嵐号・稲穂の景観列車"
            ),
            summary: GarageTrainStories.Trilingual(
                "When the Rift Valley's rice turns green and gold, the Shan-Lan runs from Hualien down to Chishang's fields.",
                "花東縱谷稻浪轉綠轉金的季節，山嵐號從花蓮一路開到池上田野。",
                "花東縦谷の稲穂が緑から金色に変わる季節、山嵐号が花蓮から池上の田園へ走る。"
            )
        ),
        SeasonalTourismSpecialSpec(
            id: "tw-midsummer-formosa-steam",
            region: .taiwan,
            months: [6, 7, 8],
            peakDemandBasisPoints: 13_500,
            suggestedExtraRuns: 2,
            baseDailyVisitors: 1_200,
            seatsPerConsist: 300,
            stations: [
                ExplorationStop(nameZH: "玉里", nameEN: "Yuli", nameJA: "玉里"),
                ExplorationStop(nameZH: "池上", nameEN: "Chishang", nameJA: "池上"),
                ExplorationStop(nameZH: "關山", nameEN: "Guanshan", nameJA: "関山"),
                ExplorationStop(nameZH: "臺東", nameEN: "Taitung", nameJA: "台東"),
            ],
            requiredStationCount: 3,
            trainKey: "SUMMER",
            title: GarageTrainStories.Trilingual(
                "Midsummer Formosa steam special",
                "仲夏寶島號花東蒸機專列",
                "仲夏宝島号・花東SL特別列車"
            ),
            summary: GarageTrainStories.Trilingual(
                "Every summer the steam locomotive returns to the Rift Valley, running from Yuli to Taitung with its whistle across the fields.",
                "每年夏天蒸汽機車重返花東縱谷，從玉里一路鳴笛開到臺東。",
                "毎年夏、蒸気機関車が花東縦谷に戻り、汽笛を響かせて玉里から台東まで走る。"
            )
        ),
        SeasonalTourismSpecialSpec(
            id: "tw-blue-train-south-link",
            region: .taiwan,
            months: Set(1...12),
            weekendsOnly: true,
            peakDemandBasisPoints: 12_500,
            suggestedExtraRuns: 1,
            baseDailyVisitors: 800,
            seatsPerConsist: 360,
            stations: [
                ExplorationStop(nameZH: "枋寮", nameEN: "Fangliao", nameJA: "枋寮"),
                ExplorationStop(nameZH: "大武", nameEN: "Dawu", nameJA: "大武"),
                ExplorationStop(nameZH: "金崙", nameEN: "Jinlun", nameJA: "金崙"),
                ExplorationStop(nameZH: "太麻里", nameEN: "Taimali", nameJA: "太麻里"),
                ExplorationStop(nameZH: "臺東", nameEN: "Taitung", nameJA: "台東"),
            ],
            requiredStationCount: 5,
            trainKey: "BLUE",
            title: GarageTrainStories.Trilingual(
                "Blue Train South-Link seaside special",
                "藍皮解憂號南迴海景專列",
                "藍皮解憂号・南廻線の海景列車"
            ),
            summary: GarageTrainStories.Trilingual(
                "Open windows and ceiling fans along the Pacific: the old blue coaches run Fangliao to Taitung every weekend.",
                "推開車窗、吊扇輕轉，復古藍皮客車每個週末沿太平洋從枋寮開往臺東。",
                "窓を開けて扇風機が回る。懐かしい青い客車が毎週末、太平洋沿いに枋寮から台東へ走る。"
            )
        ),
    ]

    static let japan: [SeasonalTourismSpecialSpec] = [
        SeasonalTourismSpecialSpec(
            id: "jp-nagoya-museky-holiday",
            region: .japan,
            months: [1, 3, 4, 5, 7, 8, 12],
            peakDemandBasisPoints: 12_500,
            suggestedExtraRuns: 4,
            baseDailyVisitors: 5_000,
            seatsPerConsist: 200,
            stations: [
                ExplorationStop(nameZH: "名鐵名古屋", nameEN: "Meitetsu Nagoya", nameJA: "名鉄名古屋"),
                ExplorationStop(nameZH: "神宮前", nameEN: "Jingu-mae", nameJA: "神宮前"),
                ExplorationStop(
                    nameZH: "中部國際機場", nameEN: "Central Japan International Airport", nameJA: "中部国際空港",
                    extraAliases: ["中部國際空港"]
                ),
            ],
            requiredStationCount: 3,
            trainKey: "meitetsu2000",
            title: GarageTrainStories.Trilingual(
                "μSKY holiday extras with sightseeing passes",
                "ミュースカイ觀光套票增班",
                "ミュースカイ観光きっぷ増発"
            ),
            summary: GarageTrainStories.Trilingual(
                "New Year, spring, Golden Week and summer travellers fill the airport express: add μSKY runs from Meitetsu Nagoya to the airport.",
                "新年、春假、黃金週與暑假旅客擠滿機場特急，加開名鐵名古屋往中部國際機場的ミュースカイ。",
                "年末年始・春・GW・夏休みは空港特急が満員。名鉄名古屋から中部国際空港へミュースカイを増発しよう。"
            )
        ),
        SeasonalTourismSpecialSpec(
            id: "jp-kyoto-arashiyama-seasonal",
            region: .japan,
            months: [3, 4, 11],
            peakDemandBasisPoints: 16_000,
            suggestedExtraRuns: 6,
            baseDailyVisitors: 8_000,
            seatsPerConsist: 900,
            stations: [
                ExplorationStop(nameZH: "大阪梅田", nameEN: "Osaka-umeda", nameJA: "大阪梅田"),
                ExplorationStop(nameZH: "京都河原町", nameEN: "Kyoto-kawaramachi", nameJA: "京都河原町"),
                ExplorationStop(nameZH: "桂", nameEN: "Katsura", nameJA: "桂"),
                ExplorationStop(nameZH: "嵐山", nameEN: "Arashiyama", nameJA: "嵐山"),
            ],
            requiredStationCount: 3,
            trainKey: "hankyu1300",
            title: GarageTrainStories.Trilingual(
                "Arashiyama cherry and autumn-leaf specials",
                "京都嵐山賞櫻賞楓臨時直通車",
                "嵐山 桜・紅葉シーズンの臨時直通列車"
            ),
            summary: GarageTrainStories.Trilingual(
                "Cherry blossom and autumn leaves bring crowds to Arashiyama: run through trains from Osaka-umeda and Kyoto-kawaramachi via Katsura.",
                "賞櫻與賞楓季節嵐山人潮洶湧，從大阪梅田與京都河原町經桂加開直通列車。",
                "桜と紅葉の季節は嵐山が大混雑。大阪梅田・京都河原町から桂経由で直通列車を走らせよう。"
            )
        ),
        SeasonalTourismSpecialSpec(
            id: "jp-aso-boy-highlands",
            region: .japan,
            months: [3, 4, 5, 7, 8, 10, 11],
            weekendsOnly: true,
            peakDemandBasisPoints: 13_000,
            suggestedExtraRuns: 2,
            baseDailyVisitors: 1_000,
            seatsPerConsist: 170,
            stations: [
                ExplorationStop(nameZH: "熊本", nameEN: "Kumamoto", nameJA: "熊本"),
                ExplorationStop(nameZH: "肥後大津", nameEN: "Higo-Ozu", nameJA: "肥後大津"),
                ExplorationStop(nameZH: "阿蘇", nameEN: "Aso", nameJA: "阿蘇"),
            ],
            requiredStationCount: 3,
            trainKey: "kyushuAsoboy",
            title: GarageTrainStories.Trilingual(
                "ASO BOY! highland seasonal runs",
                "阿蘇男孩高原季節加班",
                "あそぼーい！高原シーズン増発"
            ),
            summary: GarageTrainStories.Trilingual(
                "Families head for the Aso caldera on spring, summer and autumn weekends: run the ASO BOY! from Kumamoto up to Aso.",
                "春夏秋的週末親子遊客湧向阿蘇火山口，加開 ASO BOY! 從熊本開上阿蘇。",
                "春・夏・秋の週末は家族連れが阿蘇へ。熊本から阿蘇へあそぼーい！を増発しよう。"
            )
        ),
        SeasonalTourismSpecialSpec(
            id: "jp-yufuin-no-mori-onsen",
            region: .japan,
            months: [4, 5, 7, 8, 10, 11],
            peakDemandBasisPoints: 14_500,
            suggestedExtraRuns: 2,
            baseDailyVisitors: 2_000,
            seatsPerConsist: 200,
            stations: [
                ExplorationStop(nameZH: "博多", nameEN: "Hakata", nameJA: "博多"),
                ExplorationStop(nameZH: "久留米", nameEN: "Kurume", nameJA: "久留米"),
                ExplorationStop(nameZH: "由布院", nameEN: "Yufuin", nameJA: "由布院", extraAliases: ["由布院駅"]),
                ExplorationStop(nameZH: "別府", nameEN: "Beppu", nameJA: "別府"),
            ],
            requiredStationCount: 3,
            trainKey: "kyushuYufuinNoMori",
            title: GarageTrainStories.Trilingual(
                "Yufuin no Mori hot-spring seasonal runs",
                "由布院之森溫泉季節加班",
                "ゆふいんの森 温泉シーズン増発"
            ),
            summary: GarageTrainStories.Trilingual(
                "Golden Week, summer and autumn leaves fill the hot-spring towns: add Yufuin no Mori runs from Hakata to Yufuin and Beppu.",
                "黃金週、暑假與賞楓季節溫泉鄉客滿，加開由布院之森從博多前往由布院與別府。",
                "GW・夏休み・紅葉の季節は温泉地が満員。博多から由布院・別府へゆふいんの森を増発しよう。"
            )
        ),
    ]

    static let hongKong: [SeasonalTourismSpecialSpec] = [
        SeasonalTourismSpecialSpec(
            id: "hk-mid-autumn-overnight",
            region: .hongKong,
            months: [9, 10],
            peakDemandBasisPoints: 15_000,
            suggestedExtraRuns: 8,
            baseDailyVisitors: 30_000,
            seatsPerConsist: 2_500,
            stations: [
                ExplorationStop(nameZH: "尖沙咀", nameEN: "Tsim Sha Tsui", nameJA: "尖沙咀"),
                ExplorationStop(nameZH: "金鐘", nameEN: "Admiralty", nameJA: "金鐘"),
                ExplorationStop(nameZH: "銅鑼灣", nameEN: "Causeway Bay", nameJA: "銅鑼湾"),
                ExplorationStop(nameZH: "天后", nameEN: "Tin Hau", nameJA: "天后"),
            ],
            requiredStationCount: 3,
            trainKey: "mtrUrbanLine",
            title: GarageTrainStories.Trilingual(
                "Mid-Autumn overnight trains",
                "中秋通宵列車",
                "中秋節の終夜運転"
            ),
            summary: GarageTrainStories.Trilingual(
                "On Mid-Autumn night most city lines run until dawn: see the moon over the harbour at Tsim Sha Tsui, then the lanterns near Tin Hau.",
                "中秋夜大多數市區線通宵行駛，先到尖沙咀看海港上的月亮，再搭往天后看維園花燈。",
                "中秋節の夜は市街地のほとんどの路線が終夜運転。尖沙咀で港に浮かぶ月を眺め、天后の近くで灯籠を楽しもう。"
            )
        ),
    ]

    static let rovaniemi: [SeasonalTourismSpecialSpec] = [
        SeasonalTourismSpecialSpec(
            id: "fi-christmas-night-train",
            region: .rovaniemi,
            months: [1, 2, 3, 12],
            peakDemandBasisPoints: 16_000,
            suggestedExtraRuns: 2,
            baseDailyVisitors: 600,
            seatsPerConsist: 240,
            stations: [
                ExplorationStop(nameZH: "羅瓦涅米", nameEN: "Rovaniemi", nameJA: "ロヴァニエミ"),
                ExplorationStop(nameZH: "米西", nameEN: "Misi", nameJA: "ミシ"),
                ExplorationStop(nameZH: "凱米耶爾維", nameEN: "Kemijärvi", nameJA: "ケミヤルヴィ"),
            ],
            requiredStationCount: 3,
            trainKey: "finlandNight",
            title: GarageTrainStories.Trilingual(
                "Christmas night train season",
                "聖誕夜車季",
                "クリスマスの夜行列車シーズン"
            ),
            summary: GarageTrainStories.Trilingual(
                "Double-deck sleepers carry travellers from the south up to the Arctic Circle, for snowy forests and, on clear nights, the northern lights.",
                "雙層臥鋪夜車載著旅客從南方開往北極圈，窗外是積雪的森林，天氣晴朗的夜裡還有機會看到極光。",
                "2階建ての寝台列車が、南から北極圏へ旅人を運ぶ。車窓には雪の森、晴れた夜にはオーロラが見えることも。"
            )
        ),
    ]
}
