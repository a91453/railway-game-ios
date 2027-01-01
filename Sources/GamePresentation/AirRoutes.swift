import GameCore

// Decision 712: the flights that open a city's map. A city outside Taiwan
// is opened by running an airport that flies to it: once one such airport
// had enough passengers on the company's trains in a day (yesterday's
// count, which every midnight writes, ``Airport/yesterdayRiders``), the
// flights "open" and the city's map can be chosen for a new game. The rule
// only reads the world, so GameCore, the saves and the golden scenarios
// know nothing of it; what has opened is kept on the device
// (``LauncherPreferences/airRoutesOpened``), as the lessons' stars are.
//
// Decision 763: the second way. Owning an air route (GameCore's
// ``GameWorld/airRoutes``, decision 758) to one of a map's airports opens
// that map too, the moment it is bought, whatever its riders.

extension OverseasMap {
    /// The city's name.
    public func name(in language: DisplayLanguage) -> String {
        switch self {
        case .hongKong: language.text("Hong Kong", "香港")
        case .rovaniemi: language.text("Rovaniemi", "羅瓦涅米")
        case .fukuoka: language.text("Fukuoka", "福岡")
        case .kansai: language.text("Kansai", "京阪神")
        case .tokyo: language.text("Tokyo", "東京圈")
        }
    }

    /// The name the airports' destinations call the city by
    /// (``AirDestination/name``, from ``AirportCatalog/destinations``).
    var destinationName: String {
        switch self {
        case .hongKong: "香港"
        case .rovaniemi: "羅瓦涅米"
        case .fukuoka: "福岡"
        // Decision 1262: the airports' tables call Kansai International
        // Airport Osaka.
        case .kansai: "大阪"
        // Decision 1855: Haneda. Narita's flights (`東京成田`) join it when
        // the map opens, which needs more than one name here.
        case .tokyo: "東京羽田"
        }
    }
}

extension OverseasMap {
    /// What the city's map is, for the map picker's row once it is open.
    public func mapSummary(in language: DisplayLanguage) -> String {
        switch self {
        case .hongKong: language.text(
            "Hong Kong: you start with about 33 by 33 km round Kowloon and buy the rest of its 63 by 45 km as your railway grows. You can buy the MTR's lines.",
            "香港：一開始是九龍一帶約 33 × 33 公里，整張約 63 × 45 公里的其餘部分用買的。可以收購港鐵的路線。"
        )
        case .rovaniemi: language.text(
            "Rovaniemi in Finnish Lapland and the country round it, from Muurola to Kemijärvi, about 107 by 55 km, all open from the start. You can buy the line to Kemijärvi and the main line to Muurola.",
            "芬蘭拉普蘭的羅瓦涅米，從穆羅拉一路到凱米耶爾維，約 107 × 55 公里，一開始全部開放，可以收購往凱米耶爾維與往穆羅拉的路線。"
        )
        case .fukuoka: language.text(
            "Japan's Fukuoka, Saga, Nagasaki, Kumamoto, Kagoshima, Oita, Miyazaki and Yamaguchi prefectures: you start with about 33 by 33 km round Fukuoka and buy the rest as your railway grows. You can buy Fukuoka's three subway lines, the Kitakyushu Monorail, the trams of Kumamoto, Nagasaki and Kagoshima, the high-speed lines from Hakata to Kagoshima-Chuo and from Takeo-Onsen to Nagasaki, the limited express from Hakata to Takeo-Onsen, the Hohi Line from Kumamoto to Oita and the Nippo Line from Kokura to Miyazaki Airport; with realistic rules, the high-speed line from Hakata to Shin-Iwakuni too.",
            "日本的福岡、佐賀、長崎、熊本、鹿兒島、大分、宮崎、山口八縣：一開始是福岡市一帶約 33 × 33 公里，其餘用買的。可以收購福岡的地鐵三條路線、北九州單軌電車、熊本・長崎・鹿兒島的路面電車、博多—鹿兒島中央與武雄溫泉—長崎的高速鐵路、博多—武雄溫泉的特急、熊本—大分的豐肥本線與小倉—宮崎機場的日豐本線；寫實規則下還有博多—新岩國的高速鐵路。"
        )
        case .kansai: language.text(
            "Japan's Kansai, Osaka with Kyoto, Kobe, Nara, Otsu and Wakayama: you start with about 33 by 33 km round Osaka and buy the rest as your railway grows. You can buy Osaka Metro's Midosuji Line, JR's Osaka Loop Line, the JR line from Kyoto to Kobe, JR's Hanwa Line from Tennoji to Wakayama with the Kansai Airport Line, the Hankyu line from Osaka-umeda to Kyoto-kawaramachi, the Hanshin Main Line and Hanshin Namba Line, and the Kintetsu Namba and Nara Line; with realistic rules, the high-speed lines from Shin-Kobe to Shin-Osaka and from Shin-Osaka to Kyoto and Maibara, and the Haruka limited express from Kyoto to Kansai Airport too.",
            "日本的京阪神，大阪與京都、神戶、奈良、大津、和歌山一帶：一開始是大阪市一帶約 33 × 33 公里，其餘用買的。可以收購大阪地鐵御堂筋線、JR 大阪環狀線、京都—神戶的 JR 線、天王寺—和歌山的 JR 阪和線與關西機場線、大阪梅田—京都河原町的阪急線，以及阪神本線、阪神難波線與近鐵難波・奈良線；寫實規則下還有新神戶—新大阪與新大阪—京都—米原的高速鐵路，以及京都—關西機場的特急「遙」。"
        )
        // Decision 1855: its name alone; what to say of it waits until it
        // opens.
        case .tokyo: name(in: language)
        }
    }
}

/// A map a game can be played on that flights reach (decision 712,
/// continued): the whole of Taiwan, or a city with a map pack. Data, not a
/// rule: a new map is one more of these and the routes to it.
public struct AirMap: Hashable, Sendable, Identifiable {
    public let id: String
    public let english: String
    public let chinese: String
    /// The names the airports of other maps call this map's airports by
    /// (``AirDestination/name``).
    public let airports: Set<String>

    public init(id: String, english: String, chinese: String, airports: Set<String>) {
        self.id = id
        self.english = english
        self.chinese = chinese
        self.airports = airports
    }

    public func name(in language: DisplayLanguage) -> String {
        language.text(english, chinese)
    }

    /// The region chosen for a first game, whether starting at one place
    /// or taking the whole map.
    func regionName(in language: DisplayLanguage) -> String {
        if id == Self.taiwan.id { return language.text("Taiwan", "台灣") }
        if id == OverseasMap.fukuoka.rawValue { return language.text("Kyushu and Yamaguchi", "九州・山口") }
        return OverseasMap(rawValue: id)?.pickerName(in: language) ?? name(in: language)
    }

    /// The name of the map's row in the map picker: Taiwan's is "the whole
    /// of Taiwan", a city's what the picker calls its map
    /// (``OverseasMap/pickerName(in:)``: Japan for Fukuoka's, JAPAN-MAP-NAME).
    public func rowName(in language: DisplayLanguage) -> String {
        if id == AirMap.taiwan.id { return language.text("The whole of Taiwan", "全台灣") }
        return OverseasMap(rawValue: id)?.pickerName(in: language) ?? name(in: language)
    }

    /// Taiwan: its airports are the ones the catalog's tables call
    /// domestic.
    public static let taiwan = AirMap(
        id: "taiwan", english: "Taiwan", chinese: "台灣",
        airports: Set(AirportCatalog.destinations.values.filter(\.domestic).map(\.chinese))
    )

    /// The map of `city`.
    public init(_ city: OverseasMap) {
        self.init(id: city.rawValue, english: city.name(in: .english), chinese: city.name(in: .traditionalChinese), airports: [city.destinationName])
    }
}

/// Flights from one map to another: an airport of `from` that flies to
/// `to` opens `to`'s map once it had `riders` passengers on the company's
/// trains in a day, to it and from it together.
public struct AirRoute: Hashable, Sendable {
    public static let standardRiders: Int64 = 500

    public let from: String
    public let to: String
    public let riders: Int64

    public init(from: String, to: String, riders: Int64 = AirRoute.standardRiders) {
        self.from = from
        self.to = to
        self.riders = riders
    }
}

extension Airport {
    /// Whether the airport's flights go to `map`.
    public func flies(to map: AirMap) -> Bool {
        destinations.contains { !$0.isRest && !$0.isDomestic && map.airports.contains($0.name) }
    }

    /// Whether the airport's flights go to `city`.
    public func flies(to city: OverseasMap) -> Bool {
        flies(to: AirMap(city))
    }
}

/// Decision 1791: whether a new game on a real-world map can open now,
/// requires confirming the one free region pick, or requires the unlock bundle.
public enum MapNewGameAccess: Equatable, Sendable {
    case open
    case needsFreePick(IAPRegion)
    case locked(IAPRegion)
}

/// Decision 1791: paywall-mode picker hint state carried by ``AirRoutes``.
public enum AirRoutesPaywallHint: Equatable, Sendable {
    case needsStarterSelection
    case starter(IAPRegion)
    case refundedNoStarter
}

/// The maps this build of the game offers, the flights between them and
/// the maps open to the player: what a game shows of them (the airport's
/// row) and what the map picker lists. The player's first real map is open
/// from the start, whichever it is; every other is opened by flights from
/// a map already open.
public struct AirRoutes: Equatable, Sendable {
    /// The maps, in the picker's order; Taiwan alone offers no flights.
    public var maps: [AirMap] = []
    public var routes: [AirRoute] = []
    /// The ids of the maps open to the player; none until the first is
    /// chosen, when any can be.
    public var opened: Set<String> = []
    /// The map the game is on.
    public var here: String = AirMap.taiwan.id
    /// The most passengers in a day so far towards opening each map, by
    /// its id, for the picker's closed rows.
    public var best: [String: Int64] = [:]
    /// Decision 1791: whether the 0.8.0 paywall replaces flight-based map unlocks.
    public var isPaywallActive = false
    /// Decision 1791: map IDs locked behind "Unlock All Maps" while the paywall is active.
    public var paywallLockedMapIDs: Set<String> = []
    /// Decision 1791: picker hint state when the paywall is active.
    public var paywallHint: AirRoutesPaywallHint? = nil

    public init(
        maps: [AirMap] = [],
        routes: [AirRoute] = [],
        opened: Set<String> = [],
        here: String = AirMap.taiwan.id,
        best: [String: Int64] = [:],
        isPaywallActive: Bool = false,
        paywallLockedMapIDs: Set<String> = [],
        paywallHint: AirRoutesPaywallHint? = nil
    ) {
        self.maps = maps
        self.routes = routes.filter { route in maps.contains { $0.id == route.from } && maps.contains { $0.id == route.to } }
        self.opened = opened.intersection(maps.map(\.id))
        self.here = here
        self.best = best
        self.isPaywallActive = isPaywallActive
        self.paywallLockedMapIDs = paywallLockedMapIDs
        self.paywallHint = paywallHint
    }

    /// Taiwan and `cities`, with flights both ways between Taiwan and each
    /// city; nothing at all while there is no city. Decision 818: a city
    /// whose map no flights open (``OverseasMap/opensByFlights``) is left
    /// out: the picker offers it from the start, and choosing it first
    /// leaves the others as they were.
    public init(
        cities: Set<OverseasMap>,
        opened: Set<String> = [],
        here: String = AirMap.taiwan.id,
        best: [String: Int64] = [:],
        isPaywallActive: Bool = false,
        paywallLockedMapIDs: Set<String> = [],
        paywallHint: AirRoutesPaywallHint? = nil
    ) {
        let cities = OverseasMap.allCases.filter { cities.contains($0) && $0.opensByFlights }.map(AirMap.init)
        self.init(
            maps: cities.isEmpty ? [] : [.taiwan] + cities,
            routes: cities.flatMap { [AirRoute(from: AirMap.taiwan.id, to: $0.id), AirRoute(from: $0.id, to: AirMap.taiwan.id)] },
            opened: opened,
            here: here,
            best: best,
            isPaywallActive: isPaywallActive,
            paywallLockedMapIDs: paywallLockedMapIDs,
            paywallHint: paywallHint
        )
    }

    public func map(_ id: String) -> AirMap? {
        maps.first { $0.id == id }
    }

    /// Whether the app offers the map `id`.
    public func offers(_ id: String) -> Bool {
        map(id) != nil
    }

    /// Decision 1791: whether `id` is currently locked by the 0.8.0 paywall.
    public func isLockedByPurchase(_ id: String) -> Bool {
        isPaywallActive && paywallLockedMapIDs.contains(id)
    }

    /// Whether a new game can start on the map `id`: it is open, or the
    /// player has not chosen a first map yet, or the app offers no other
    /// map (so there is nothing to open).
    public func canStart(_ id: String) -> Bool {
        if isPaywallActive {
            return !paywallLockedMapIDs.contains(id)
        }
        return opened.isEmpty || opened.contains(id) || !offers(id)
    }

    /// Decision 1426: only maps that participate in flight unlocks count.
    /// A game in Rovaniemi leaves the player's first choice open.
    func firstMap(_ id: String) -> AirMap? {
        opened.isEmpty ? map(id) : nil
    }

    /// Name the regions actually offered, including Taiwan when starting abroad,
    /// with a beginner-friendly recommendation (decision 1782), or the 0.8.0
    /// paywall free-region guidance when the paywall is active (decision 1791).
    public func firstMapHint(in language: DisplayLanguage) -> String? {
        if isPaywallActive {
            switch paywallHint {
            case .needsStarterSelection:
                return MapUnlockCopy.freeHintPicker(in: language)
            case .starter(let region):
                return MapUnlockCopy.freeRow(region: region, in: language)
            case .refundedNoStarter:
                return MapUnlockCopy.freeNoneRefunded(in: language)
            case nil:
                return nil
            }
        }
        guard opened.isEmpty, !maps.isEmpty else { return nil }
        let regions = maps.map { $0.regionName(in: language) }
            .joined(separator: language == .english ? ", " : "、")
        return language.text(
            "Choose your first real-world map (\(regions)). Flights unlock the others. New here? Taiwan or Hong Kong is a great place to start. Rovaniemi is always available and doesn't count as your first choice.",
            "選擇你的第一張實景地圖（\(regions)），其他地區等航線開航後解鎖。第一次玩建議從台灣或香港開始；羅瓦涅米隨時可玩，不占這次選擇。"
        )
    }

    /// The flights that can open the map `id`: from each map with a route
    /// to it.
    public func routes(to id: String) -> [AirRoute] {
        routes.filter { $0.to == id }
    }

    /// The most passengers yesterday at one of `world`'s airports that fly
    /// along `route`.
    func riders(along route: AirRoute, in world: GameWorld) -> Int64 {
        guard let to = map(route.to) else { return 0 }
        return world.airports.filter { $0.flies(to: to) }.map(\.yesterdayRiders).max() ?? 0
    }

    /// Whether `world` owns an air route (decision 758) to one of the
    /// airports of `route`'s map (decision 763).
    func owns(along route: AirRoute, in world: GameWorld) -> Bool {
        guard let to = map(route.to) else { return false }
        return world.airRoutes.contains { to.airports.contains($0.destination) }
    }

    /// The maps not yet open whose flights `world`, a game on ``here``,
    /// opens: one of its airports that fly there had the route's riders
    /// yesterday, or it owns an air route there (decision 763). In the
    /// order of ``maps``.
    public func earned(in world: GameWorld) -> [AirMap] {
        maps.filter { map in
            !opened.contains(map.id) && routes.contains {
                $0.from == here && $0.to == map.id && (riders(along: $0, in: world) >= $0.riders || owns(along: $0, in: world))
            }
        }
    }

    /// What buying an air route to `destination` (an ``AirDestination/name``)
    /// opens, for its offer while that map is closed (decision 763): `nil`
    /// when the destination is no airport of a map the game's own has
    /// flights to, or that map is open.
    public func opensByBuying(_ destination: String, in language: DisplayLanguage) -> String? {
        guard !isPaywallActive else { return nil }
        guard let map = maps.first(where: { $0.airports.contains(destination) }), !opened.contains(map.id),
              routes.contains(where: { $0.from == here && $0.to == map.id }) else { return nil }
        let name = map.name(in: language)
        return language.text(
            "Buying this route also opens the \(name) map: you can start a new game there.",
            "收購這條航線也會開航\(name)：之後開新遊戲可以選\(name)的地圖。"
        )
    }

    /// What opens the map `id`, for the map picker's row while it is
    /// closed: from which maps, how many passengers, and the most so far.
    public func howToOpen(_ id: String, in language: DisplayLanguage) -> String {
        if isPaywallActive {
            return MapUnlockCopy.lockedRow(in: language)
        }
        guard let map = map(id) else { return "" }
        let name = map.name(in: language)
        let ways = routes(to: id)
        let from = ways.compactMap { self.map($0.from)?.name(in: language) }
        let riders = (ways.map(\.riders).min() ?? AirRoute.standardRiders).groupedText
        var text = language.text(
            "Not open yet. On a map of \(from.joined(separator: " or ")), buy an air route to \(name), or carry \(riders) passengers in one day to or from an airport that flies there, and its flights open this map.",
            "還沒開航。在\(from.joined(separator: "或"))的地圖上，收購一條飛\(name)的航線，或讓一座飛\(name)的機場一天有 \(riders) 人搭你的列車，就會開航。"
        )
        if let best = best[id], best > 0 {
            text += language.text(" Best day so far: \(best.groupedText) of \(riders).", "目前最多的一天：\(best.groupedText)／\(riders) 人。")
        }
        return text
    }
}

extension AirportDay {
    /// How far the airport is from opening each map it flies to, or that
    /// the map is open (decision 712): a sentence for each map the game's
    /// own has flights to and the airport flies to; `nil` when there is
    /// none.
    public func airRouteText(
        in language: DisplayLanguage,
        routes: AirRoutes,
        lockedByPurchase: ((String) -> Bool)? = nil
    ) -> String? {
        let lines = routes.routes.filter { $0.from == routes.here }.compactMap { route -> String? in
            guard let map = routes.map(route.to), airport.flies(to: map) else { return nil }
            let isLocked = lockedByPurchase?(map.id) ?? routes.isLockedByPurchase(map.id)
            if isLocked, let region = AppStoreStarterRegionInferenceEngine.region(forMapID: map.id) {
                return MapUnlockCopy.airLocked(region: region, in: language)
            }
            let name = map.name(in: language)
            if routes.opened.contains(map.id) || routes.isPaywallActive {
                return language.text(
                    "\(name) flights are open. On the start screen, tap New Game, then Real-World Map: \(map.rowName(in: language)) is at the top of the list.",
                    "\(name)航線已開航。回開始畫面按「新遊戲」→「實景地圖」，清單最上面就有「\(map.rowName(in: language))」。"
                )
            }
            return language.text(
                "\(name) flights: \(airport.yesterdayRiders.groupedText) of \(route.riders.groupedText) rode your trains yesterday. Reach \(route.riders.groupedText) in a day, or buy an air route to \(name), to open the \(name) map.",
                "\(name)航線：昨天 \(airport.yesterdayRiders.groupedText)／\(route.riders.groupedText) 人搭你的列車，一天滿 \(route.riders.groupedText) 人或收購一條飛\(name)的航線就開航，可以到\(name)經營。"
            )
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

extension GameSession {
    /// Says that the flights to `maps` opened in this game (decision 712):
    /// a line of news for each and the status line, with the sound of an
    /// achievement.
    public func noteAirRoutesOpened(_ maps: [AirMap]) {
        guard let first = maps.first else { return }
        let here = airRoutes.map(airRoutes.here) ?? .taiwan
        for map in maps {
            news.add(day: world.clock.now.seconds / GameTime.secondsPerDay, .achievement) { language in
                Self.airRouteOpenedText(map, from: here, in: language)
            }
        }
        isMessageKeptOutOfNews = true
        message = StatusMessage(kind: .success, text: Self.airRouteOpenedText(first, from: here, in: language))
        isMessageKeptOutOfNews = false
        playSound?(.income)
    }

    static func airRouteOpenedText(_ map: AirMap, from here: AirMap, in language: DisplayLanguage) -> String {
        let name = map.name(in: language)
        return language.text(
            "Flights between \(here.name(in: language)) and \(name) are open. On the start screen, tap New Game, then Real-World Map: \(map.rowName(in: language)) is at the top of the list.",
            "\(here.name(in: language))↔\(name)開航了。回開始畫面按「新遊戲」→「實景地圖」，清單最上面就有「\(map.rowName(in: language))」。"
        )
    }
}

extension GameLauncher {
    /// The maps the app offers, the flights between them and the maps
    /// open to this player (decision 712): the ones the device remembers,
    /// and every one in the demo mode, as the lessons are.
    public var airRoutes: AirRoutes {
        // Decision 858: a city whose map pack is still to come has its
        // flights all the same: what the player opened does not wait for
        // a download.
        let cities = Set(overseasGrounds.map(\.city)).union(overseasAwaited.map(\.city))
        let all = AirRoutes(cities: cities)
        if isPaywallActive, let coordinator = mapUnlock {
            let snapshot = coordinator.snapshot()
            var openIDs: Set<String> = []
            var lockedIDs: Set<String> = []
            for map in all.maps {
                switch newGameAccess(forMapID: map.id) {
                case .open:
                    openIDs.insert(map.id)
                case .locked:
                    lockedIDs.insert(map.id)
                case .needsFreePick:
                    break
                }
            }
            let hint: AirRoutesPaywallHint?
            if snapshot.unlockOrigin != .locked {
                hint = nil
            } else if snapshot.needsStarterSelection {
                hint = .needsStarterSelection
            } else if let starter = snapshot.starterRegion {
                hint = .starter(starter)
            } else {
                hint = .refundedNoStarter
            }
            return AirRoutes(
                cities: cities,
                opened: openIDs,
                best: [:],
                isPaywallActive: true,
                paywallLockedMapIDs: lockedIDs,
                paywallHint: hint
            )
        }
        return AirRoutes(
            cities: cities, opened: isDemoMode ? Set(all.maps.map(\.id)) : Set(preferences.airRoutesOpened ?? []),
            best: preferences.airRouteBest ?? [:]
        )
    }

    /// Decision 818: the map picker's rows of the cities outside Taiwan, in
    /// order: each city whose flights the app offers (decision 712), closed
    /// with the way to open it until they open, and each city no flights
    /// open (Rovaniemi), open from the start. Decision 858: a city whose
    /// map pack is not on the device yet is closed, with how its download
    /// stands (`status`), until it is. None while the real-world data is
    /// read.
    /// Decision 1118: one whose pack comes only at the player's word, or
    /// did not come, is asked for by a tap on its row
    /// (``OverseasMapRow/asksForDownload``, ``askForMapPack(of:)``), and
    /// says how much of its download has come (`percent`).
    public func overseasMapRows(
        in language: DisplayLanguage, status: (OverseasMap) -> MapPackStatus = MapPackDownloads.status,
        percent: (OverseasMap) -> Int? = MapPackDownloads.percent
    ) -> [OverseasMapRow] {
        guard !isLoadingRealWorldData else { return [] }
        let routes = airRoutes
        let read = Set(overseasGrounds.map(\.city))
        let awaited = Set(overseasAwaited.map(\.city))
        return OverseasMap.allCases.compactMap { city in
            let stands = status(city)
            let canAsk = awaited.contains(city) && stands.canBeAsked
            let waiting = awaited.contains(city) ? city.notDownloadedText(
                stands, in: language, percent: percent(city), megabytes: city.downloadMegabytes, canTap: canAsk
            ) : nil
            let row = OverseasMapRow(city: city, closed: waiting, waitsForDownload: waiting != nil, asksForDownload: canAsk)
            if routes.offers(city.rawValue) {
                if isPaywallActive, case .locked = newGameAccess(forMapID: city.rawValue) {
                    // Decision 1791: purchase takes precedence over downloading a map pack.
                    return OverseasMapRow(
                        city: city,
                        closed: MapUnlockCopy.lockedRow(in: language),
                        waitsForDownload: false,
                        asksForDownload: false
                    )
                }
                guard routes.canStart(city.rawValue) else {
                    return OverseasMapRow(city: city, closed: routes.howToOpen(city.rawValue, in: language))
                }
                return row
            }
            guard !city.opensByFlights, read.contains(city) || awaited.contains(city) else { return nil }
            return row
        }
    }

    /// Decision 1118: the player tapped the row of `city` in the map
    /// picker while its map pack is not on the device: the pack is asked
    /// for (``MapPackDownloads/ask(_:)``). Only for a map open to the
    /// player and awaited; whether it was asked for.
    @discardableResult
    public func askForMapPack(of city: OverseasMap) -> Bool {
        guard overseasAwaited.contains(where: { $0.city == city }) else { return false }
        guard airRoutes.canStart(city.rawValue) else { return false }
        return MapPackDownloads.ask(city)
    }

    /// The id of the map `world` is on: the city whose ground holds it
    /// (or, decision 858, whose map it is while its pack is to come), or
    /// Taiwan.
    func airMap(of world: GameWorld) -> String {
        (overseasGrounds.first { $0.holds(world) }?.city ?? awaitedCity(of: world))?.rawValue ?? AirMap.taiwan.id
    }

    /// Opens the flights `session`'s airports earned yesterday, remembers
    /// them on the device and says so in the game; and hands the game what
    /// is open. A demo, the tutorial and the lessons open none: their
    /// trains are not the player's.
    func checkAirRoutes(of session: GameSession) {
        var routes = airRoutes
        routes.here = airMap(of: session.world)
        defer {
            var after = airRoutes
            after.here = routes.here
            session.airRoutes = after
        }
        session.airRoutes = routes
        // Decision 763: an air route bought opens its map at once.
        session.onAirRouteBought = { [weak self, weak session] in
            guard let self, let session else { return }
            self.checkAirRoutes(of: session)
        }
        // Decision 1791: under the 0.8.0 paywall, flights keep carrying
        // passengers and earning revenue, but do not unlock other maps.
        guard !isPaywallActive else { return }
        guard session.collectsStationStamps, !isDemoMode, !routes.opened.isEmpty else { return }
        var best = preferences.airRouteBest ?? [:]
        for route in routes.routes where route.from == routes.here && !routes.opened.contains(route.to) {
            best[route.to] = max(best[route.to] ?? 0, routes.riders(along: route, in: session.world))
        }
        best = best.filter { $0.value > 0 }
        rememberAirRouteBest(best)
        let earned = routes.earned(in: session.world)
        guard !earned.isEmpty else { return }
        rememberAirRoutes(earned.map(\.id))
        session.noteAirRoutesOpened(earned)
        // Decision 1118: a map whose pack comes only at the player's word
        // is fetched as its flights open, to be there when they fly.
        for city in earned.compactMap({ OverseasMap(rawValue: $0.id) }) { MapPackDownloads.ask(city) }
    }

    /// Decision 2552: whether a new game on the real map `id` may begin:
    /// `false`, with the way to open it, while it is closed (under the
    /// paywall, decision 1791, ``pendingUnlock``). It only asks: no region is
    /// claimed, remembered or written, so a map that takes time to build asks
    /// this first and ``takeMap(_:)`` once the game begins.
    func canTakeMap(_ id: String) -> Bool {
        guard isPaywallActive, let coordinator = mapUnlock else {
            let routes = airRoutes
            guard routes.canStart(id) else {
                message = StatusMessage(kind: .failure, text: routes.howToOpen(id, in: language))
                return false
            }
            return true
        }
        var access = newGameAccess(forMapID: id)
        if case .needsFreePick = access {
            guard coordinator.canReadStarterRegion() else {
                message = StatusMessage(kind: .failure, text: MapUnlockCopy.resultStorage(in: language))
                return false
            }
            // A pick read only now counts.
            access = newGameAccess(forMapID: id)
        }
        guard case .locked(let region) = access else { return true }
        pendingUnlock = region
        return false
    }

    /// As a new game on the real map `id` begins: ``canTakeMap(_:)``, and the
    /// player's first real map is remembered as open. Under the 0.8.0 paywall
    /// (decision 1791) it claims the free starter region. Only
    /// ``GameLauncher``'s `begin` calls it, with nothing left that can fail
    /// (decision 2552).
    func takeMap(_ id: String) -> Bool {
        guard canTakeMap(id) else { return false }
        guard isPaywallActive, let coordinator = mapUnlock else {
            if !isDemoMode, airRoutes.firstMap(id) != nil { rememberAirRoutes([id]) }
            return true
        }
        guard case .needsFreePick(let region) = newGameAccess(forMapID: id) else { return true }
        switch coordinator.claimStarterRegion(region) {
        case .claimed(_, let mapID):
            rememberFreeMap(mapID)
            return true
        case .storageUnavailable:
            message = StatusMessage(kind: .failure, text: MapUnlockCopy.resultStorage(in: language))
            return false
        case .blocked, .paywallDisabled:
            pendingUnlock = region
            return false
        }
    }
}

/// Decision 818: a city's row in the map picker (``GameLauncher/overseasMapRows(in:)``).
public struct OverseasMapRow: Equatable, Sendable {
    public let city: OverseasMap
    /// Why a new game cannot start there yet, `nil` when it can.
    public let closed: String?
    /// Decision 858: whether it is closed because its map pack is not on
    /// the device yet, not because its flights have not opened.
    public var waitsForDownload = false
    /// Decision 1118: whether a tap on the row asks for its map pack
    /// (``GameLauncher/askForMapPack(of:)``): it waits for the player's
    /// word, or did not come.
    public var asksForDownload = false
}
