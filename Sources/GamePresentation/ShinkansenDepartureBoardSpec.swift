import GameCore

// Decision 1490 (SHINKANSEN-CORRIDOR-DEPARTURE-BOARD-SPEC): the values a
// station's Shinkansen LED departure board is written from, along the one
// corridor of the Tokaido and Sanyo Shinkansen (Tokyo–Hakata, with the
// Mizuho and Sakura running through onto the Kyushu Shinkansen): the 35
// stations in order with the region (decision 1245) each is in, the five
// kinds of train with their numbers, cars and stopping patterns, a train's
// run, and the board's row in Japanese, Traditional Chinese or English.
//
// Pure values, nothing more: no rule reads them, no save holds them, and
// GameCore is only read (``RegionID``, ``BorderPortalCatalog``). Whole
// numbers only: distances in metres of operating kilometres from Tokyo,
// times in seconds from the start of service day 0. The engine is
// `ShinkansenDepartureBoardEngine.swift`; docs: `docs/decisions/1490.md`.

/// Which way a Shinkansen train runs along the corridor.
///
/// Japanese railways number a train by its way: down trains (westbound,
/// towards Hakata and Kagoshima-Chuo) are odd, up trains (eastbound,
/// towards Shin-Osaka and Tokyo) are even.
public enum ShinkansenDirection: String, CaseIterable, Codable, Hashable, Sendable {
    /// Down (下り): towards Hakata and Kagoshima-Chuo; odd numbers.
    case westbound
    /// Up (上り): towards Shin-Osaka and Tokyo; even numbers.
    case eastbound

    /// The remainder of a train number of this way divided by two:
    /// 1 westbound, 0 eastbound.
    public var trainNumberParity: Int {
        switch self {
        case .westbound: 1
        case .eastbound: 0
        }
    }
}

/// The language a board is shown in. Each keeps to its own script:
/// Traditional Chinese has no kana, English has no CJK at all.
public enum ShinkansenBoardLanguage: String, CaseIterable, Codable, Hashable, Sendable {
    case ja
    case zhHant = "zh-Hant"
    case en
}

/// A name in the board's three languages.
public struct ShinkansenTrilingualName: Hashable, Codable, Sendable {
    public let ja: String
    public let zhHant: String
    public let en: String

    public init(ja: String, zhHant: String, en: String) {
        self.ja = ja
        self.zhHant = zhHant
        self.en = en
    }

    public func text(in language: ShinkansenBoardLanguage) -> String {
        switch language {
        case .ja: ja
        case .zhHant: zhHant
        case .en: en
        }
    }
}

/// The five kinds of train on the corridor, fastest first.
public enum ShinkansenServiceClass: String, CaseIterable, Codable, Hashable, Sendable {
    case nozomi
    case hikari
    case kodama
    case mizuho
    case sakura

    /// The train's name: のぞみ / 希望 / Nozomi and so on.
    public var names: ShinkansenTrilingualName {
        switch self {
        case .nozomi: ShinkansenTrilingualName(ja: "のぞみ", zhHant: "希望", en: "Nozomi")
        case .hikari: ShinkansenTrilingualName(ja: "ひかり", zhHant: "光", en: "Hikari")
        case .kodama: ShinkansenTrilingualName(ja: "こだま", zhHant: "回聲", en: "Kodama")
        case .mizuho: ShinkansenTrilingualName(ja: "みずほ", zhHant: "瑞穗", en: "Mizuho")
        case .sakura: ShinkansenTrilingualName(ja: "さくら", zhHant: "櫻花", en: "Sakura")
        }
    }

    /// "のぞみ 1 号", "希望 1 號" or "Nozomi 1".
    public func displayName(number: Int, in language: ShinkansenBoardLanguage) -> String {
        let name = names.text(in: language)
        switch language {
        case .ja, .zhHant:
            return "\(name) \(number) \(ShinkansenBoardLexicon.trainNumberSuffix.text(in: language))"
        case .en:
            return "\(name) \(number)"
        }
    }

    /// Its place in ``allCases``: the last tie-break of a board's order.
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// The fixed words of the board, each in the three languages.
public enum ShinkansenBoardLexicon {
    public static let onTime = ShinkansenTrilingualName(ja: "定刻", zhHant: "準點", en: "On time")
    public static let delayed = ShinkansenTrilingualName(ja: "遅れ", zhHant: "延誤", en: "Delayed")
    public static let minuteUnit = ShinkansenTrilingualName(ja: "分", zhHant: "分", en: "min")
    public static let departing = ShinkansenTrilingualName(ja: "まもなく発車", zhHant: "發車中", en: "Departing")
    public static let departed = ShinkansenTrilingualName(ja: "発車済", zhHant: "已發車", en: "Departed")
    public static let carUnit = ShinkansenTrilingualName(ja: "両", zhHant: "輛", en: "cars")
    public static let trainNumberSuffix = ShinkansenTrilingualName(ja: "号", zhHant: "號", en: "")

    /// Every fixed word, for the purity checks.
    public static let all: [ShinkansenTrilingualName] = [
        onTime, delayed, minuteUnit, departing, departed, carUnit, trainNumberSuffix,
    ]

    /// "16両", "16 輛" or "16 cars".
    public static func carCount(_ cars: Int, in language: ShinkansenBoardLanguage) -> String {
        switch language {
        case .ja: "\(cars)\(carUnit.ja)"
        case .zhHant: "\(cars) \(carUnit.zhHant)"
        case .en: "\(cars) \(carUnit.en)"
        }
    }

    /// "遅れ 5分", "延誤 5 分" or "Delayed 5 min".
    public static func delay(minutes: Int, in language: ShinkansenBoardLanguage) -> String {
        switch language {
        case .ja: "\(delayed.ja) \(minutes)\(minuteUnit.ja)"
        case .zhHant: "\(delayed.zhHant) \(minutes) \(minuteUnit.zhHant)"
        case .en: "\(delayed.en) \(minutes) \(minuteUnit.en)"
        }
    }
}

/// A station of the corridor.
public struct ShinkansenCorridorNode: Hashable, Codable, Sendable {
    /// Its name in the corridor, lower-case romaji: `shin-kobe`.
    public let id: String
    public let name: ShinkansenTrilingualName
    /// The region (decision 1245) whose map it is on.
    public let region: RegionID
    /// Operating kilometres from Tokyo, in metres.
    public let operatingMetres: Int

    public init(id: String, name: ShinkansenTrilingualName, region: RegionID, operatingMetres: Int) {
        self.id = id
        self.name = name
        self.region = region
        self.operatingMetres = operatingMetres
    }
}

/// Where a decision 1245 portal falls on the corridor: between two
/// neighbouring stations, at a point of the operating-kilometre scale.
public struct ShinkansenPortalMark: Hashable, Codable, Sendable {
    /// The ``BorderPortalSpec/id``.
    public let portalID: String
    /// The neighbouring stations, the eastern one first.
    public let eastNodeID: String
    public let westNodeID: String
    /// The game's estimate on the operating-kilometre scale, in metres;
    /// the portal's own point is ``BorderPortalSpec/position``.
    public let operatingMetres: Int
}

/// The corridor: Tokyo to Hakata, 35 stations.
public enum ShinkansenCorridor {
    /// The stations from Tokyo westward. Kilometres are the public
    /// operating kilometres (Tokaido 552.6 km, Sanyo 622.3 km); regions as
    /// decision 1245 drew them: Atami is Tokyo's (the Shin-Tanna Tunnel
    /// portal is west of it), Maibara and Shin-Kobe are Kansai's,
    /// Shin-Iwakuni is Kyushu's (Yamaguchi stays in that map).
    public static let nodes: [ShinkansenCorridorNode] = [
        node("tokyo", ja: "東京", zhHant: "東京", en: "Tokyo", .jpTokyo, 0),
        node("shinagawa", ja: "品川", zhHant: "品川", en: "Shinagawa", .jpTokyo, 6_800),
        node("shin-yokohama", ja: "新横浜", zhHant: "新橫濱", en: "Shin-Yokohama", .jpTokyo, 28_800),
        node("odawara", ja: "小田原", zhHant: "小田原", en: "Odawara", .jpTokyo, 83_900),
        node("atami", ja: "熱海", zhHant: "熱海", en: "Atami", .jpTokyo, 104_600),
        node("mishima", ja: "三島", zhHant: "三島", en: "Mishima", .jpNagoya, 120_700),
        node("shin-fuji", ja: "新富士", zhHant: "新富士", en: "Shin-Fuji", .jpNagoya, 146_200),
        node("shizuoka", ja: "静岡", zhHant: "靜岡", en: "Shizuoka", .jpNagoya, 180_200),
        node("kakegawa", ja: "掛川", zhHant: "掛川", en: "Kakegawa", .jpNagoya, 229_300),
        node("hamamatsu", ja: "浜松", zhHant: "濱松", en: "Hamamatsu", .jpNagoya, 257_100),
        node("toyohashi", ja: "豊橋", zhHant: "豐橋", en: "Toyohashi", .jpNagoya, 293_600),
        node("mikawa-anjo", ja: "三河安城", zhHant: "三河安城", en: "Mikawa-Anjo", .jpNagoya, 336_300),
        node("nagoya", ja: "名古屋", zhHant: "名古屋", en: "Nagoya", .jpNagoya, 366_000),
        node("gifu-hashima", ja: "岐阜羽島", zhHant: "岐阜羽島", en: "Gifu-Hashima", .jpNagoya, 396_300),
        node("maibara", ja: "米原", zhHant: "米原", en: "Maibara", .jpKansai, 445_900),
        node("kyoto", ja: "京都", zhHant: "京都", en: "Kyoto", .jpKansai, 513_600),
        node("shin-osaka", ja: "新大阪", zhHant: "新大阪", en: "Shin-Osaka", .jpKansai, 552_600),
        node("shin-kobe", ja: "新神戸", zhHant: "新神戶", en: "Shin-Kobe", .jpKansai, 589_500),
        node("nishi-akashi", ja: "西明石", zhHant: "西明石", en: "Nishi-Akashi", .jpSanyo, 612_300),
        node("himeji", ja: "姫路", zhHant: "姬路", en: "Himeji", .jpSanyo, 644_300),
        node("aioi", ja: "相生", zhHant: "相生", en: "Aioi", .jpSanyo, 665_000),
        node("okayama", ja: "岡山", zhHant: "岡山", en: "Okayama", .jpSanyo, 732_900),
        node("shin-kurashiki", ja: "新倉敷", zhHant: "新倉敷", en: "Shin-Kurashiki", .jpSanyo, 758_700),
        node("fukuyama", ja: "福山", zhHant: "福山", en: "Fukuyama", .jpSanyo, 791_400),
        node("shin-onomichi", ja: "新尾道", zhHant: "新尾道", en: "Shin-Onomichi", .jpSanyo, 811_200),
        node("mihara", ja: "三原", zhHant: "三原", en: "Mihara", .jpSanyo, 822_800),
        node("higashi-hiroshima", ja: "東広島", zhHant: "東廣島", en: "Higashi-Hiroshima", .jpSanyo, 862_400),
        node("hiroshima", ja: "広島", zhHant: "廣島", en: "Hiroshima", .jpSanyo, 894_200),
        node("shin-iwakuni", ja: "新岩国", zhHant: "新岩國", en: "Shin-Iwakuni", .fukuoka, 935_600),
        node("tokuyama", ja: "徳山", zhHant: "德山", en: "Tokuyama", .fukuoka, 982_700),
        node("shin-yamaguchi", ja: "新山口", zhHant: "新山口", en: "Shin-Yamaguchi", .fukuoka, 1_027_000),
        node("asa", ja: "厚狭", zhHant: "厚狹", en: "Asa", .fukuoka, 1_062_600),
        node("shin-shimonoseki", ja: "新下関", zhHant: "新下關", en: "Shin-Shimonoseki", .fukuoka, 1_088_700),
        node("kokura", ja: "小倉", zhHant: "小倉", en: "Kokura", .fukuoka, 1_107_700),
        node("hakata", ja: "博多", zhHant: "博多", en: "Hakata", .fukuoka, 1_174_900),
    ]

    /// Where the Tokaido Shinkansen ends and the Sanyo begins.
    public static let shinOsakaID = "shin-osaka"

    /// Where the Mizuho and Sakura run on to, beyond Hakata on the Kyushu
    /// Shinkansen, past the corridor.
    public static let kagoshimaChuo = ShinkansenTrilingualName(ja: "鹿児島中央", zhHant: "鹿兒島中央", en: "Kagoshima-Chuo")

    /// The four portals of decision 1245 the corridor crosses, from the
    /// east. The points are the game's estimates (the middle of the
    /// Shin-Tanna and Kobe tunnels, the Gifu–Shiga and Hiroshima–Yamaguchi
    /// borders) on the operating-kilometre scale.
    public static let portalMarks: [ShinkansenPortalMark] = [
        ShinkansenPortalMark(portalID: "portal-tokaido-east", eastNodeID: "atami", westNodeID: "mishima",
                             operatingMetres: 109_200),
        ShinkansenPortalMark(portalID: "portal-tokaido-central", eastNodeID: "gifu-hashima", westNodeID: "maibara",
                             operatingMetres: 434_000),
        ShinkansenPortalMark(portalID: "portal-sanyo-kansai", eastNodeID: "shin-kobe", westNodeID: "nishi-akashi",
                             operatingMetres: 593_800),
        ShinkansenPortalMark(portalID: "portal-kanmon", eastNodeID: "hiroshima", westNodeID: "shin-iwakuni",
                             operatingMetres: 929_600),
    ]

    /// The game's standard running speed between two stations, whole km/h,
    /// by the index of the eastern one: 130 between Tokyo and
    /// Shin-Yokohama, 255 on the rest of the Tokaido, 285 on the Sanyo.
    /// A timetable template of the game, not the operator's timetable.
    public static func runningSpeedKmh(segment index: Int) -> Int {
        if index < 2 { return 130 }
        return index < shinOsakaIndex ? 255 : 285
    }

    /// The seconds a train takes between neighbouring stations at the
    /// standard speed, without stopping: 34 segments, from Tokyo's.
    public static let segmentRunSeconds: [Int] = (0..<(nodes.count - 1)).map { index in
        let metres = nodes[index + 1].operatingMetres - nodes[index].operatingMetres
        let metresPerHour = runningSpeedKmh(segment: index) * 1_000
        return (metres * 3_600 + metresPerHour / 2) / metresPerHour
    }

    public static let shinOsakaIndex: Int = nodes.firstIndex { $0.id == shinOsakaID } ?? 0

    /// The station named `id`, `nil` when the corridor has none.
    public static func node(id: String) -> ShinkansenCorridorNode? {
        nodes.first { $0.id == id }
    }

    /// The station's place from Tokyo, from 0.
    public static func index(of id: String) -> Int? {
        nodes.firstIndex { $0.id == id }
    }

    private static func node(
        _ id: String, ja: String, zhHant: String, en: String, _ region: RegionID, _ metres: Int
    ) -> ShinkansenCorridorNode {
        ShinkansenCorridorNode(id: id, name: ShinkansenTrilingualName(ja: ja, zhHant: zhHant, en: en),
                               region: region, operatingMetres: metres)
    }
}

/// One kind of run: which numbers it has, how many cars, where it stops.
/// The game's standard hourly pattern, not the operator's timetable.
public struct ShinkansenTrainTemplate: Hashable, Codable, Sendable {
    public let id: String
    public let serviceClass: ShinkansenServiceClass
    /// The train numbers of this kind, both ways (odd down, even up).
    public let numberRanges: [ClosedRange<Int>]
    public let carCount: Int
    /// The stations it calls at, from the east (Tokyo's end) westward.
    public let stopIDs: [String]
    /// Where a westbound train runs on to past Hakata, `nil` when it ends
    /// at its last stop in the corridor.
    public let westThroughDestination: ShinkansenTrilingualName?
    /// How long it stands at an intermediate stop.
    public let dwellSeconds: Int

    /// A Mizuho or Sakura stands at Hakata two minutes (decision 1066).
    public static let throughCallDwellSeconds = 120

    public func contains(number: Int) -> Bool {
        numberRanges.contains { $0.contains(number) }
    }

    /// Its stops in the way `direction` runs.
    public func stops(running direction: ShinkansenDirection) -> [String] {
        direction == .westbound ? stopIDs : Array(stopIDs.reversed())
    }

    /// How long it stands at `stationID`, an intermediate stop.
    public func dwell(at stationID: String) -> Int {
        westThroughDestination != nil && stationID == "hakata" ? Self.throughCallDwellSeconds : dwellSeconds
    }

    private static let nozomiStops = [
        "tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka",
        "shin-kobe", "okayama", "hiroshima", "kokura", "hakata",
    ]
    private static let hikariStops = [
        "tokyo", "shinagawa", "shin-yokohama", "odawara", "shizuoka", "hamamatsu",
        "nagoya", "gifu-hashima", "maibara", "kyoto", "shin-osaka",
    ]

    /// The nine kinds of run, the five classes in order.
    public static let all: [ShinkansenTrainTemplate] = [
        ShinkansenTrainTemplate(id: "nozomi-tokyo-hakata", serviceClass: .nozomi, numberRanges: [1...59, 100...199],
                                carCount: 16, stopIDs: nozomiStops, westThroughDestination: nil, dwellSeconds: 60),
        ShinkansenTrainTemplate(id: "nozomi-tokyo-hiroshima", serviceClass: .nozomi, numberRanges: [60...99],
                                carCount: 16, stopIDs: Array(nozomiStops.prefix(through: 8)),
                                westThroughDestination: nil, dwellSeconds: 60),
        ShinkansenTrainTemplate(id: "nozomi-tokyo-shin-osaka", serviceClass: .nozomi, numberRanges: [200...259],
                                carCount: 16, stopIDs: Array(nozomiStops.prefix(through: 5)),
                                westThroughDestination: nil, dwellSeconds: 60),
        ShinkansenTrainTemplate(id: "hikari-tokyo-shin-osaka", serviceClass: .hikari, numberRanges: [500...579],
                                carCount: 16, stopIDs: hikariStops, westThroughDestination: nil, dwellSeconds: 60),
        ShinkansenTrainTemplate(id: "hikari-tokyo-okayama", serviceClass: .hikari, numberRanges: [580...599],
                                carCount: 16,
                                stopIDs: hikariStops + ["shin-kobe", "nishi-akashi", "himeji", "okayama"],
                                westThroughDestination: nil, dwellSeconds: 60),
        ShinkansenTrainTemplate(id: "kodama-tokaido", serviceClass: .kodama, numberRanges: [700...799],
                                carCount: 16,
                                stopIDs: ShinkansenCorridor.nodes.prefix(through: ShinkansenCorridor.shinOsakaIndex).map(\.id),
                                westThroughDestination: nil, dwellSeconds: 120),
        ShinkansenTrainTemplate(id: "kodama-sanyo", serviceClass: .kodama, numberRanges: [830...879],
                                carCount: 8,
                                stopIDs: ShinkansenCorridor.nodes.suffix(from: ShinkansenCorridor.shinOsakaIndex).map(\.id),
                                westThroughDestination: nil, dwellSeconds: 120),
        ShinkansenTrainTemplate(id: "mizuho-shin-osaka-kagoshima-chuo", serviceClass: .mizuho,
                                numberRanges: [600...619], carCount: 8,
                                stopIDs: ["shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"],
                                westThroughDestination: ShinkansenCorridor.kagoshimaChuo, dwellSeconds: 60),
        ShinkansenTrainTemplate(id: "sakura-shin-osaka-kagoshima-chuo", serviceClass: .sakura,
                                numberRanges: [540...579], carCount: 8,
                                stopIDs: ["shin-osaka", "shin-kobe", "himeji", "okayama", "fukuyama", "hiroshima",
                                          "tokuyama", "shin-yamaguchi", "kokura", "hakata"],
                                westThroughDestination: ShinkansenCorridor.kagoshimaChuo, dwellSeconds: 60),
    ]

    /// The kind of run `number` of `serviceClass` is, `nil` when none has it.
    public static func resolve(serviceClass: ShinkansenServiceClass, trainNumber number: Int) -> ShinkansenTrainTemplate? {
        all.first { $0.serviceClass == serviceClass && $0.contains(number: number) }
    }
}

/// One train's run along the corridor: which train, which way, from which
/// station at what time, and how late it is now.
public struct ShinkansenScheduledRun: Hashable, Codable, Sendable {
    public let serviceClass: ShinkansenServiceClass
    public let trainNumber: Int
    public let direction: ShinkansenDirection
    /// The corridor stop it is followed from: its first stop the way it
    /// runs unless a later one is given.
    public let originStationID: String
    /// The service day, from 0; a time past midnight stays on its day.
    public let serviceDay: Int
    /// Its time at ``originStationID``, minutes after midnight, `0..<1440`.
    public let departureMinuteOfDay: Int
    /// How late it is now, seconds, never negative.
    public let delaySeconds: Int
    /// The kind of run its number makes it.
    public let template: ShinkansenTrainTemplate

    public static let secondsPerDay = 86_400
    /// The most service days a run may be on (some 27 years).
    public static let maximumServiceDay = 9_999

    /// `nil` when the number is not one of the class, its parity is not
    /// the way it runs (``ShinkansenDepartureBoardEngine/validateTrainNumberParity(trainNumber:direction:)``),
    /// the origin is not one of its stops before the last, or a time is
    /// out of range.
    public init?(
        serviceClass: ShinkansenServiceClass,
        trainNumber: Int,
        direction: ShinkansenDirection,
        originStationID: String? = nil,
        serviceDay: Int = 0,
        departureMinuteOfDay: Int,
        delaySeconds: Int = 0
    ) {
        guard ShinkansenDepartureBoardEngine.validateTrainNumberParity(trainNumber: trainNumber, direction: direction),
              let template = ShinkansenTrainTemplate.resolve(serviceClass: serviceClass, trainNumber: trainNumber),
              (0...Self.maximumServiceDay).contains(serviceDay),
              (0..<1_440).contains(departureMinuteOfDay),
              (0...Self.secondsPerDay).contains(delaySeconds)
        else { return nil }
        let stops = template.stops(running: direction)
        let origin = originStationID ?? stops[0]
        guard let at = stops.firstIndex(of: origin), at < stops.count - 1 else { return nil }
        self.serviceClass = serviceClass
        self.trainNumber = trainNumber
        self.direction = direction
        self.originStationID = origin
        self.serviceDay = serviceDay
        self.departureMinuteOfDay = departureMinuteOfDay
        self.delaySeconds = delaySeconds
        self.template = template
    }

    /// Its time at the origin, seconds from the start of service day 0.
    public var originDepartureSeconds: Int {
        serviceDay * Self.secondsPerDay + departureMinuteOfDay * 60
    }

    /// The same run, `delaySeconds` late; `nil` when that is out of range.
    public func withDelay(_ delaySeconds: Int) -> ShinkansenScheduledRun? {
        ShinkansenScheduledRun(serviceClass: serviceClass, trainNumber: trainNumber, direction: direction,
                               originStationID: originStationID, serviceDay: serviceDay,
                               departureMinuteOfDay: departureMinuteOfDay, delaySeconds: delaySeconds)
    }

    private enum CodingKeys: String, CodingKey {
        case serviceClass, trainNumber, direction, originStationID, serviceDay, departureMinuteOfDay, delaySeconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let serviceClass = try container.decode(ShinkansenServiceClass.self, forKey: .serviceClass)
        let trainNumber = try container.decode(Int.self, forKey: .trainNumber)
        let direction = try container.decode(ShinkansenDirection.self, forKey: .direction)
        let originStationID = try container.decode(String.self, forKey: .originStationID)
        let serviceDay = try container.decode(Int.self, forKey: .serviceDay)
        let departureMinuteOfDay = try container.decode(Int.self, forKey: .departureMinuteOfDay)
        let delaySeconds = try container.decode(Int.self, forKey: .delaySeconds)
        guard let run = ShinkansenScheduledRun(
            serviceClass: serviceClass, trainNumber: trainNumber, direction: direction,
            originStationID: originStationID, serviceDay: serviceDay,
            departureMinuteOfDay: departureMinuteOfDay, delaySeconds: delaySeconds
        ) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "Not a valid Shinkansen run"))
        }
        self = run
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(serviceClass, forKey: .serviceClass)
        try container.encode(trainNumber, forKey: .trainNumber)
        try container.encode(direction, forKey: .direction)
        try container.encode(originStationID, forKey: .originStationID)
        try container.encode(serviceDay, forKey: .serviceDay)
        try container.encode(departureMinuteOfDay, forKey: .departureMinuteOfDay)
        try container.encode(delaySeconds, forKey: .delaySeconds)
    }
}

/// A run's time at one of its stops, seconds from the start of service
/// day 0: as timetabled and as expected with its delay.
public struct ShinkansenStopEstimate: Hashable, Codable, Sendable {
    public let stationID: String
    public let region: RegionID
    /// `nil` at the origin.
    public let scheduledArrivalSeconds: Int?
    /// `nil` at the last stop, but for a Mizuho or Sakura leaving Hakata
    /// for Kagoshima-Chuo.
    public let scheduledDepartureSeconds: Int?
    public let expectedArrivalSeconds: Int?
    public let expectedDepartureSeconds: Int?

    /// Whether the run ends here.
    public var isLastStop: Bool { scheduledDepartureSeconds == nil }
}

/// When a run is expected through a decision 1245 portal.
public struct ShinkansenPortalCrossingEstimate: Hashable, Codable, Sendable {
    public let portalID: String
    public let fromRegion: RegionID
    public let toRegion: RegionID
    public let scheduledSeconds: Int
    public let expectedSeconds: Int
}

/// A run's stops and crossings, from its origin onward.
public struct ShinkansenRunEstimate: Hashable, Codable, Sendable {
    public let run: ShinkansenScheduledRun
    public let stops: [ShinkansenStopEstimate]
    public let portalCrossings: [ShinkansenPortalCrossingEstimate]

    /// The stops not passed at `nowSeconds`: those it has not left yet
    /// (its last stop until it arrives there).
    public func remainingStops(nowSeconds: Int) -> [ShinkansenStopEstimate] {
        stops.filter { stop in
            if let departure = stop.expectedDepartureSeconds { return departure >= nowSeconds }
            return (stop.expectedArrivalSeconds ?? 0) >= nowSeconds
        }
    }
}

/// What the board says of a train.
public enum ShinkansenBoardStatus: Hashable, Codable, Sendable {
    case onTime
    case delayed(minutes: Int)
    /// Within ``ShinkansenDepartureBoardEngine/departingWindowSeconds`` of leaving.
    case departing
    /// Left, within ``ShinkansenDepartureBoardEngine/departedGraceSeconds``.
    case departed

    /// "定刻", "延誤 5 分", "Departing"…
    public func badge(in language: ShinkansenBoardLanguage) -> String {
        switch self {
        case .onTime: ShinkansenBoardLexicon.onTime.text(in: language)
        case .delayed(let minutes): ShinkansenBoardLexicon.delay(minutes: minutes, in: language)
        case .departing: ShinkansenBoardLexicon.departing.text(in: language)
        case .departed: ShinkansenBoardLexicon.departed.text(in: language)
        }
    }
}

/// One line of a station's LED departure board, in one language.
public struct ShinkansenBoardRow: Hashable, Codable, Sendable {
    public let language: ShinkansenBoardLanguage
    public let serviceClass: ShinkansenServiceClass
    public let trainNumber: Int
    /// "のぞみ 1 号", "希望 1 號", "Nozomi 1".
    public let serviceDisplayName: String
    public let destinationDisplayName: String
    /// The timetabled time here, "06:00" (a real board shows the delay
    /// beside it, not a new time).
    public let departureHHMM: String
    public let scheduledDepartureSeconds: Int
    public let expectedDepartureSeconds: Int
    public let carCount: Int
    /// "16両", "16 輛", "16 cars".
    public let carCountDisplay: String
    /// Whole minutes late, rounded down.
    public let delayMinutes: Int
    public let status: ShinkansenBoardStatus
    public let statusBadge: String
    /// The stops after this station, in order, with the destination past
    /// the corridor last for a Mizuho or Sakura.
    public let callingAtDisplayList: [String]
    /// The regions it runs into after leaving here, in order.
    public let crossesRegions: [RegionID]
}
