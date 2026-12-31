import Foundation
import GameCore

// Decision 1098 (REF-EXPLORATION-BOUNTY): curated scenic rail exploration
// missions woven into the Station Stamp Passport. Live progress is evaluated
// purely from existing `GameWorld` and `StationStamp` state with zero
// save-format or GameCore changes.

/// Geographic scope of a curated scenic rail exploration mission.
public enum ExplorationBountyRegion: String, CaseIterable, Hashable, Sendable, Identifiable {
    case taiwan
    case hongKong
    case kyushu
    /// Decision 1278: Japan's Kansai map, apart from Kyushu's.
    case kansai
    case rovaniemi
    case universal

    public var id: String { rawValue }

    /// Canonical order of real-world regions when no specific region is active.
    public static let realWorldRegions: [ExplorationBountyRegion] = [
        .taiwan, .hongKong, .kyushu, .kansai, .rovaniemi,
    ]

    /// Creates a bounty region corresponding to a ``RailDiscoveryRegion``.
    public init(_ discoveryRegion: RailDiscoveryRegion) {
        switch discoveryRegion {
        case .taiwan: self = .taiwan
        case .hongKong: self = .hongKong
        case .kyushu: self = .kyushu
        case .kansai: self = .kansai
        case .rovaniemi: self = .rovaniemi
        }
    }

    /// SF Symbol representing this region in the passport.
    public var symbolName: String {
        switch self {
        case .taiwan: "tram.fill"
        case .hongKong: "ferry.fill"
        case .kyushu: "sparkles"
        case .kansai: "building.columns.fill"
        case .rovaniemi: "snowflake"
        case .universal: "map.fill"
        }
    }

    /// Trilingual display name for this region.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .taiwan:
            switch language {
            case .traditionalChinese: "台灣鐵道"
            case .english: "Taiwan"
            case .japanese: "台湾"
            }
        case .hongKong:
            switch language {
            case .traditionalChinese: "香港鐵道"
            case .english: "Hong Kong"
            case .japanese: "香港"
            }
        case .kyushu:
            switch language {
            case .traditionalChinese: "日本九州"
            case .english: "Kyushu, Japan"
            case .japanese: "日本・九州"
            }
        case .kansai:
            switch language {
            case .traditionalChinese: "日本京阪神"
            case .english: "Kansai, Japan"
            case .japanese: "日本・京阪神"
            }
        case .rovaniemi:
            switch language {
            case .traditionalChinese: "芬蘭羅瓦涅米"
            case .english: "Rovaniemi, Finland"
            case .japanese: "フィンランド・ロヴァニエミ"
            }
        case .universal:
            switch language {
            case .traditionalChinese: "全路網探索"
            case .english: "All Maps"
            case .japanese: "全マップ共通"
            }
        }
    }

    /// Detects the active map's region from `world`'s geographic anchor,
    /// returning `nil` on blank/custom maps or when no world is supplied.
    public static func detect(for world: GameWorld?) -> ExplorationBountyRegion? {
        guard let world, let discovery = RailDiscoveryRegion.detect(for: world) else { return nil }
        return ExplorationBountyRegion(discovery)
    }

    /// Infers the player's primary region from collected station stamps when no
    /// active `GameWorld` is open (for example, on the start screen).
    public static func inferFromStamps(_ stamps: [StationStamp]) -> ExplorationBountyRegion? {
        guard !stamps.isEmpty else { return nil }
        var counts: [ExplorationBountyRegion: Int] = [:]
        for stamp in stamps {
            let region: ExplorationBountyRegion
            // Decision 1266: by the station, for a system two maps share
            // (the Sanyo Shinkansen's Kansai stations are Kansai's).
            if let overseas = OverseasMap.map(ofSystem: stamp.system, station: stamp.chinese) {
                switch overseas {
                case .hongKong: region = .hongKong
                case .fukuoka: region = .kyushu
                // Decision 1278: Kansai's bounties are its own.
                case .kansai: region = .kansai
                case .rovaniemi: region = .rovaniemi
                // Decision 1855: Tokyo has no bounties while it is not open.
                case .tokyo: continue
                }
            } else {
                region = .taiwan
            }
            counts[region, default: 0] += 1
        }
        return realWorldRegions.max { lhs, rhs in
            let leftCount = counts[lhs, default: 0]
            let rightCount = counts[rhs, default: 0]
            if leftCount != rightCount { return leftCount < rightCount }
            // Deterministic tie-breaker: preserve canonical order (earlier wins).
            return realWorldRegions.firstIndex(of: lhs)! > realWorldRegions.firstIndex(of: rhs)!
        }.flatMap { counts[$0, default: 0] > 0 ? $0 : nil }
    }
}

/// A curated real-world station target counted toward a scenic rail mission.
public struct ExplorationStop: Hashable, Sendable {
    /// Canonical normalized station key matching ``RealRailways/stationKey(_:)``.
    public let key: String
    /// Pre-normalized lookup keys across Chinese, English, and Japanese spellings.
    public let aliases: [String]
    public let nameZH: String
    public let nameEN: String
    public let nameJA: String

    /// - Parameter stationName: the Chinese name of the station on the map,
    ///   where the stop is shown by another (decision 2065: the theme
    ///   park's trademark); its key and its first alias.
    public init(
        nameZH: String,
        nameEN: String,
        nameJA: String,
        stationName: String? = nil,
        extraAliases: [String] = []
    ) {
        let canonical = RealRailways.stationKey(stationName ?? nameZH)
        self.key = canonical
        self.nameZH = nameZH
        self.nameEN = nameEN
        self.nameJA = nameJA
        var unique: [String] = []
        for raw in [stationName ?? nameZH, nameEN, nameJA] + extraAliases {
            let normalized = RealRailways.stationKey(raw)
            if !normalized.isEmpty && !unique.contains(normalized) {
                unique.append(normalized)
            }
        }
        self.aliases = unique
    }

    public func name(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: nameZH
        case .english: nameEN
        case .japanese: nameJA
        }
    }

    /// Whether any normalized station/stamp key in `normalizedKeys` matches this stop.
    public func matches(normalizedKeys: Set<String>) -> Bool {
        aliases.contains { normalizedKeys.contains($0) }
    }
}

/// Completion rule evaluated deterministically from `GameWorld` and `StationStamp`s.
public enum ExplorationBountyRequirement: Hashable, Sendable {
    /// Serve (on a passenger line / with ridership) or stamp at least `target` of `stops`.
    case stations([ExplorationStop], target: Int)
    /// Operate at least `targetLines` passenger lines calling at `minStops`+ active stops with trains or timetable runs.
    case branchLineStops(minStops: Int, targetLines: Int)
    /// Operate at least `target` passenger lines with trains assigned or timetable runs.
    case activePassengerLines(target: Int)
    /// Connect at least `target` interchange stations served by `minLines`+ passenger lines.
    case interchangeHubs(minLines: Int, target: Int)
    /// Serve at least `target` active passenger stations across your lines.
    case servedStations(target: Int)
    /// Collect at least `target` unique station stamps across any real-world maps.
    case collectedStamps(target: Int)

    public var targetCount: Int {
        switch self {
        case .stations(_, let target): target
        case .branchLineStops(_, let targetLines): targetLines
        case .activePassengerLines(let target): target
        case .interchangeHubs(_, let target): target
        case .servedStations(let target): target
        case .collectedStamps(let target): target
        }
    }
}

/// A single curated scenic rail exploration mission.
public struct ExplorationBountyMission: Identifiable, Hashable, Sendable {
    public let id: String
    public let region: ExplorationBountyRegion
    public let symbolName: String
    public let titleZH: String
    public let titleEN: String
    public let titleJA: String
    public let descriptionZH: String
    public let descriptionEN: String
    public let descriptionJA: String
    public let requirement: ExplorationBountyRequirement

    public init(
        id: String,
        region: ExplorationBountyRegion,
        symbolName: String,
        titleZH: String,
        titleEN: String,
        titleJA: String,
        descriptionZH: String,
        descriptionEN: String,
        descriptionJA: String,
        requirement: ExplorationBountyRequirement
    ) {
        self.id = id
        self.region = region
        self.symbolName = symbolName
        self.titleZH = titleZH
        self.titleEN = titleEN
        self.titleJA = titleJA
        self.descriptionZH = descriptionZH
        self.descriptionEN = descriptionEN
        self.descriptionJA = descriptionJA
        self.requirement = requirement
    }

    public var targetCount: Int { requirement.targetCount }

    public func title(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: titleZH
        case .english: titleEN
        case .japanese: titleJA
        }
    }

    public func description(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: descriptionZH
        case .english: descriptionEN
        case .japanese: descriptionJA
        }
    }
}

/// Live evaluated progress of an ``ExplorationBountyMission``.
public struct ExplorationBountyProgress: Identifiable, Hashable, Sendable {
    public let mission: ExplorationBountyMission
    public let completedCount: Int
    public let targetCount: Int
    /// Canonical keys of curated stops already reached (empty for non-station missions).
    public let matchedStopKeys: [String]
    /// Curated stops not yet reached, in catalog order (empty for non-station missions).
    public let remainingStops: [ExplorationStop]

    public var id: String { mission.id }

    /// Progress clamped to `0...targetCount` for display counters.
    public var clampedCount: Int {
        min(max(0, completedCount), max(0, targetCount))
    }

    /// Completion fraction in `0.0...1.0`.
    public var fraction: Double {
        guard targetCount > 0 else { return 1.0 }
        return min(1.0, max(0.0, Double(completedCount) / Double(targetCount)))
    }

    /// Whether the mission target has been reached.
    public var isCompleted: Bool {
        completedCount >= targetCount
    }

    /// Compact `completed/target` counter string.
    public var counterText: String {
        "\(clampedCount)/\(targetCount)"
    }

    /// Actionable trilingual next-step hint tailored to remaining progress.
    public func nextHint(in language: DisplayLanguage) -> String {
        if isCompleted {
            switch language {
            case .traditionalChinese: return "已完成這趟巡線探索！"
            case .english: return "Exploration mission complete!"
            case .japanese: return "この巡線ミッションを達成しました！"
            }
        }
        let remaining = max(1, targetCount - completedCount)
        switch mission.requirement {
        case .stations:
            let suggestions = remainingStops.prefix(2).map { $0.name(in: language) }
            if !suggestions.isEmpty {
                switch language {
                case .traditionalChinese:
                    return "下一站建議：\(suggestions.joined(separator: "、"))（開通載客路線或收集紀念章即可計入）"
                case .english:
                    return "Next stops to serve or stamp: \(suggestions.joined(separator: ", "))"
                case .japanese:
                    return "次の目標駅：\(suggestions.joined(separator: "・"))（旅客路線で結ぶかスタンプ獲得で達成）"
                }
            }
            switch language {
            case .traditionalChinese:
                return "還差 \(remaining) 座指定車站，開通客運或收集紀念章即可計入。"
            case .english:
                return "Serve or stamp \(remaining) more featured station(s)."
            case .japanese:
                return "あと \(remaining) 駅を旅客路線で結ぶかスタンプを集めよう。"
            }

        case .branchLineStops(let minStops, _):
            switch language {
            case .traditionalChinese:
                return "營運 \(remaining) 條停靠 \(minStops) 站以上並已配車的客運路線。"
            case .english:
                return "Operate \(remaining) more passenger line(s) with \(minStops)+ stops and assigned trains."
            case .japanese:
                return "\(minStops) 駅以上に停車し列車を配置した旅客路線をあと \(remaining) 路線運行しよう。"
            }

        case .activePassengerLines:
            switch language {
            case .traditionalChinese:
                return "再開通 \(remaining) 條配置列車營運中的客運路線。"
            case .english:
                return "Run \(remaining) more active passenger line(s) with trains assigned."
            case .japanese:
                return "列車を運行する旅客路線をあと \(remaining) 路線増やそう。"
            }

        case .interchangeHubs(let minLines, _):
            switch language {
            case .traditionalChinese:
                return "再串聯 \(remaining) 座由 \(minLines) 條以上客運線交會的轉乘站。"
            case .english:
                return "Link \(remaining) more interchange station(s) served by \(minLines)+ passenger lines."
            case .japanese:
                return "\(minLines) 路線以上が交わる乗換駅をあと \(remaining) 駅つくろう。"
            }

        case .servedStations:
            switch language {
            case .traditionalChinese:
                return "讓客運路線再服務 \(remaining) 座營運中車站。"
            case .english:
                return "Connect \(remaining) more active passenger station(s) to your lines."
            case .japanese:
                return "旅客路線であと \(remaining) 駅を新たに結ぼう。"
            }

        case .collectedStamps:
            switch language {
            case .traditionalChinese:
                return "在實景地圖載客停靠真實車站，再收集 \(remaining) 枚紀念章。"
            case .english:
                return "Carry passengers on real-world maps to collect \(remaining) more station stamp(s)."
            case .japanese:
                return "実在の地図で旅客を運び、あと \(remaining) 枚の駅スタンプを集めよう。"
            }
        }
    }
}

/// Curated catalog and deterministic evaluator for scenic rail exploration missions.
public enum ExplorationBounty {

    /// Internal snapshot of live network and stamp facts for deterministic evaluation.
    private struct Snapshot {
        let visitedStationKeys: Set<String>
        let activePassengerLineCount: Int
        let servedPassengerStationCount: Int
        let passengerLinesByStopCount: [Int]
        let lineCountPerStation: [StationID: Int]
        let collectedStampCount: Int

        init(world: GameWorld?, stamps: [StationStamp]) {
            var keys = Set<String>()
            var uniqueStampKeys = Set<String>()
            for stamp in stamps {
                uniqueStampKeys.insert(stamp.key)
                let k1 = RealRailways.stationKey(stamp.key)
                if !k1.isEmpty { keys.insert(k1) }
                let k2 = RealRailways.stationKey(stamp.chinese)
                if !k2.isEmpty { keys.insert(k2) }
                if let english = stamp.english {
                    let k3 = RealRailways.stationKey(english)
                    if !k3.isEmpty { keys.insert(k3) }
                    let k4 = RealRailways.stationKey(RealRailways.Station.shown(english))
                    if !k4.isEmpty { keys.insert(k4) }
                }
            }
            self.collectedStampCount = uniqueStampKeys.count

            guard let world else {
                self.visitedStationKeys = keys
                self.activePassengerLineCount = 0
                self.servedPassengerStationCount = 0
                self.passengerLinesByStopCount = []
                self.lineCountPerStation = [:]
                return
            }

            let activeStationsByID: [StationID: Station] = Dictionary(
                uniqueKeysWithValues: world.stations
                    .filter { !$0.isDepot && $0.operationMode != .closed }
                    .map { ($0.id, $0) }
            )

            var servedStationIDs = Set<StationID>()
            var linesAtStation: [StationID: Int] = [:]
            var activeLines = 0
            var activeLineStopCounts: [Int] = []

            for line in world.lines where !line.isFreight {
                let uniqueActiveStops = Set(line.stops).filter { activeStationsByID[$0] != nil }
                guard uniqueActiveStops.count >= 2 else { continue }
                for stopID in uniqueActiveStops {
                    servedStationIDs.insert(stopID)
                    linesAtStation[stopID, default: 0] += 1
                }
                let hasService = !line.assignedTrains.isEmpty || !line.runs.isEmpty
                if hasService {
                    activeLines += 1
                    activeLineStopCounts.append(uniqueActiveStops.count)
                }
            }

            for station in activeStationsByID.values {
                let flow = world.stationFlowYesterday(station.id)
                if flow.boarded > 0 || flow.alighted > 0 {
                    servedStationIDs.insert(station.id)
                }
            }

            for stationID in servedStationIDs {
                if let station = activeStationsByID[stationID] {
                    let key = RealRailways.stationKey(station.name)
                    if !key.isEmpty { keys.insert(key) }
                }
            }

            self.visitedStationKeys = keys
            self.activePassengerLineCount = activeLines
            self.servedPassengerStationCount = servedStationIDs.count
            self.passengerLinesByStopCount = activeLineStopCounts
            self.lineCountPerStation = linesAtStation
        }
    }

    // MARK: - Curated Catalog

    /// All curated scenic rail exploration missions across Taiwan, Hong Kong,
    /// Kyushu, Rovaniemi, and universal network milestones.
    public static let catalog: [ExplorationBountyMission] = [
        // MARK: Taiwan
        ExplorationBountyMission(
            id: "tw-pingxi-branch",
            region: .taiwan,
            symbolName: "mountain.2.fill",
            titleZH: "平溪支線山谷巡禮",
            titleEN: "Pingxi Valley Branch Tour",
            titleJA: "平渓線・渓谷の支線めぐり",
            descriptionZH: "深入基隆河谷煤礦支線，走訪瑞芳、猴硐、十分、平溪與菁桐五座經典山谷小站中的任四站。",
            descriptionEN: "Trace the Keelung River valley branch by serving or stamping 4 of 5 stations from Ruifang to Jingtong.",
            descriptionJA: "基隆河渓谷を走る平渓線で、瑞芳・猴硐・十分・平渓・菁桐の5駅のうち4駅を結ぶかスタンプを集めよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "瑞芳", nameEN: "Ruifang", nameJA: "瑞芳"),
                ExplorationStop(nameZH: "猴硐", nameEN: "Houtong", nameJA: "猴硐"),
                ExplorationStop(nameZH: "十分", nameEN: "Shifen", nameJA: "十分"),
                ExplorationStop(nameZH: "平溪", nameEN: "Pingxi", nameJA: "平渓"),
                ExplorationStop(nameZH: "菁桐", nameEN: "Jingtong", nameJA: "菁桐"),
            ], target: 4)
        ),
        ExplorationBountyMission(
            id: "tw-mountain-branches",
            region: .taiwan,
            symbolName: "leaf.fill",
            titleZH: "集集與內灣山城小站",
            titleEN: "Jiji & Neiwan Hilltop Gems",
            titleJA: "集集線・内湾線の山あいの小駅",
            descriptionZH: "串聯南投集集線與新竹內灣線的山城風情，造訪二水、集集、車埕、竹中、合興與內灣中的任四站。",
            descriptionEN: "Explore Taiwan's timber and valley branches by serving or stamping 4 of 6 stations across Jiji and Neiwan.",
            descriptionJA: "集集線と内湾線の名駅をめぐり、二水・集集・車埕・竹中・合興・内湾の6駅から4駅を訪れよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "二水", nameEN: "Ershui", nameJA: "二水"),
                ExplorationStop(nameZH: "集集", nameEN: "Jiji", nameJA: "集集"),
                ExplorationStop(nameZH: "車埕", nameEN: "Checheng", nameJA: "車埕"),
                ExplorationStop(nameZH: "竹中", nameEN: "Zhuzhong", nameJA: "竹中"),
                ExplorationStop(nameZH: "合興", nameEN: "Hexing", nameJA: "合興"),
                ExplorationStop(nameZH: "內灣", nameEN: "Neiwan", nameJA: "内湾"),
            ], target: 4)
        ),
        ExplorationBountyMission(
            id: "tw-east-rift-coast",
            region: .taiwan,
            symbolName: "water.waves",
            titleZH: "花東海岸與縱谷巡線",
            titleEN: "East Rift Valley & Pacific Line",
            titleJA: "花東縦谷と太平洋沿岸ルート",
            descriptionZH: "沿著太平洋岸與花東縱谷一路南行，於宜蘭、花蓮、玉里、池上、臺東與枋寮六站中達成任四站。",
            descriptionEN: "Follow Taiwan's eastern coast and rift valley by serving or stamping 4 of 6 stops from Yilan to Fangliao.",
            descriptionJA: "太平洋岸から花東縦谷へ南下し、宜蘭・花蓮・玉里・池上・台東・枋寮の6駅のうち4駅を達成しよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "宜蘭", nameEN: "Yilan", nameJA: "宜蘭"),
                ExplorationStop(nameZH: "花蓮", nameEN: "Hualien", nameJA: "花蓮"),
                ExplorationStop(nameZH: "玉里", nameEN: "Yuli", nameJA: "玉里"),
                ExplorationStop(nameZH: "池上", nameEN: "Chishang", nameJA: "池上"),
                ExplorationStop(nameZH: "臺東", nameEN: "Taitung", nameJA: "台東"),
                ExplorationStop(nameZH: "枋寮", nameEN: "Fangliao", nameJA: "枋寮"),
            ], target: 4)
        ),
        ExplorationBountyMission(
            id: "tw-round-island-hubs",
            region: .taiwan,
            symbolName: "arrow.triangle.2.circlepath",
            titleZH: "環島縱貫起訖巡禮",
            titleEN: "Round-Island Mainline Terminals",
            titleJA: "台湾縦貫・主要ターミナル巡礼",
            descriptionZH: "橫跨北中南縱貫鐵道重要樞紐，走訪基隆、臺北、彰化、嘉義、高雄與屏東六大名站中的任四站。",
            descriptionEN: "Span Taiwan's historic western mainline by serving or stamping 4 of 6 landmark terminals from Keelung to Pingtung.",
            descriptionJA: "基隆・台北・彰化・嘉義・高雄・屏東の6大主要駅のうち4駅を旅客路線で結ぶかスタンプを集めよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "基隆", nameEN: "Keelung", nameJA: "基隆"),
                ExplorationStop(nameZH: "臺北", nameEN: "Taipei", nameJA: "台北", extraAliases: ["台北車站", "Taipei Main Station"]),
                ExplorationStop(nameZH: "彰化", nameEN: "Changhua", nameJA: "彰化"),
                ExplorationStop(nameZH: "嘉義", nameEN: "Chiayi", nameJA: "嘉義"),
                ExplorationStop(nameZH: "高雄", nameEN: "Kaohsiung", nameJA: "高雄"),
                ExplorationStop(nameZH: "屏東", nameEN: "Pingtung", nameJA: "屏東"),
            ], target: 4)
        ),

        // MARK: Hong Kong
        ExplorationBountyMission(
            id: "hk-harbour-airport-branch",
            region: .hongKong,
            symbolName: "airplane.departure",
            titleZH: "渡海機場與竹篙灣支線探索",
            titleEN: "Harbour, Airport & Resort Branch",
            titleJA: "維多利亜港・空港＆リゾート支線",
            descriptionZH: "橫越維港與大嶼山跨海走廊，於香港、九龍、青衣、機場、欣澳與竹篙灣主題樂園六站中達成任四站。",
            descriptionEN: "Cross Victoria Harbour out to Lantau by serving or stamping 4 of 6 stations from Hong Kong to Penny's Bay Theme Park.",
            descriptionJA: "ビクトリアハーバーからランタオ島へ渡り、香港・九龍・青衣・空港・欣澳・竹篙湾テーマパークの6駅から4駅を達成しよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "香港", nameEN: "Hong Kong", nameJA: "香港"),
                ExplorationStop(nameZH: "九龍", nameEN: "Kowloon", nameJA: "九龍"),
                ExplorationStop(nameZH: "青衣", nameEN: "Tsing Yi", nameJA: "青衣"),
                ExplorationStop(nameZH: "機場", nameEN: "Airport", nameJA: "空港", extraAliases: ["香港國際機場"]),
                ExplorationStop(nameZH: "欣澳", nameEN: "Sunny Bay", nameJA: "欣澳"),
                // Decision 2065: shown by its bay; matched, as before, by
                // the names the map's station and the players' stamps have.
                ExplorationStop(
                    nameZH: "竹篙灣主題樂園", nameEN: "Penny's Bay Theme Park", nameJA: "竹篙湾テーマパーク",
                    stationName: "迪士尼", extraAliases: ["Disneyland Resort", "ディズニーリゾート"]
                ),
            ], target: 4)
        ),
        ExplorationBountyMission(
            id: "hk-island-tuenma-corridor",
            region: .hongKong,
            symbolName: "ferry.fill",
            titleZH: "港島南岸與屯馬山海巡線",
            titleEN: "South Island & Tuen Ma Corridor",
            titleJA: "南港島線＆屯馬線の山海ルート",
            descriptionZH: "串起港島南區高架海景與新界屯馬大動脈，走訪金鐘、海洋公園、海怡半島、紅磡、沙田與屯門中的任四站。",
            descriptionEN: "Pair the South Island coastal viaduct with the New Territories spine across 4 of 6 stops from Admiralty to Tuen Mun.",
            descriptionJA: "南港島線の海辺高架と新界の幹線を巡り、金鐘・海洋公園・海怡半島・紅磡・沙田・屯門から4駅を訪れよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "金鐘", nameEN: "Admiralty", nameJA: "金鐘"),
                ExplorationStop(nameZH: "海洋公園", nameEN: "Ocean Park", nameJA: "オーシャンパーク"),
                ExplorationStop(nameZH: "海怡半島", nameEN: "South Horizons", nameJA: "海怡半島"),
                ExplorationStop(nameZH: "紅磡", nameEN: "Hung Hom", nameJA: "紅磡"),
                ExplorationStop(nameZH: "沙田", nameEN: "Sha Tin", nameJA: "沙田"),
                ExplorationStop(nameZH: "屯門", nameEN: "Tuen Mun", nameJA: "屯門"),
            ], target: 4)
        ),

        // MARK: Japan Kyushu
        ExplorationBountyMission(
            id: "jp-kyushu-onsen-shinkansen",
            region: .kyushu,
            symbolName: "sparkles",
            titleZH: "九州名站與西九州溫泉支線",
            titleEN: "Kyushu Hubs & Onsen Shinkansen",
            titleJA: "九州の名駅と西九州温泉ルート",
            descriptionZH: "從博多與小倉轉乘西九州溫泉走廊，造訪博多、小倉、佐賀、武雄溫泉、嬉野溫泉與長崎六站中的任四站。",
            descriptionEN: "Ride from Hakata and Kokura into the hot-spring corridor by serving or stamping 4 of 6 stations to Nagasaki.",
            descriptionJA: "博多・小倉から佐賀・武雄温泉・嬉野温泉・長崎へと続く西九州温泉ルート6駅のうち4駅を達成しよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "博多", nameEN: "Hakata", nameJA: "博多"),
                ExplorationStop(nameZH: "小倉", nameEN: "Kokura", nameJA: "小倉"),
                ExplorationStop(nameZH: "佐賀", nameEN: "Saga", nameJA: "佐賀"),
                ExplorationStop(nameZH: "武雄溫泉", nameEN: "Takeo-Onsen", nameJA: "武雄温泉"),
                ExplorationStop(nameZH: "嬉野溫泉", nameEN: "Ureshino-Onsen", nameJA: "嬉野温泉"),
                ExplorationStop(nameZH: "長崎", nameEN: "Nagasaki", nameJA: "長崎"),
            ], target: 4)
        ),
        ExplorationBountyMission(
            id: "jp-fukuoka-kumamoto-tram",
            region: .kyushu,
            symbolName: "tram.circle.fill",
            titleZH: "福岡都會與熊本城下市電巡禮",
            titleEN: "Fukuoka Metro & Kumamoto Castle Tram",
            titleJA: "福岡都市圏と熊本城下・市電めぐり",
            descriptionZH: "串聯福岡地下鐵與熊本路面電車城下街景，走訪天神、福岡機場、大濠公園、熊本、熊本城・市役所前與水前寺公園中的任四站。",
            descriptionEN: "Link Fukuoka's subway with Kumamoto's castle-town trams across 4 of 6 stops from Tenjin to Suizenji Park.",
            descriptionJA: "福岡市地下鉄と熊本市電を巡り、天神・福岡空港・大濠公園・熊本・熊本城・市役所前・水前寺公園から4駅を達成しよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "天神", nameEN: "Tenjin", nameJA: "天神"),
                ExplorationStop(nameZH: "福岡機場", nameEN: "Fukuoka Airport", nameJA: "福岡空港"),
                ExplorationStop(nameZH: "大濠公園", nameEN: "Ohorikoen", nameJA: "大濠公園"),
                ExplorationStop(nameZH: "熊本", nameEN: "Kumamoto", nameJA: "熊本"),
                ExplorationStop(nameZH: "熊本城・市役所前", nameEN: "Kumamoto Castle / City Hall", nameJA: "熊本城・市役所前"),
                ExplorationStop(nameZH: "水前寺公園", nameEN: "Suizenji Park", nameJA: "水前寺公園"),
            ], target: 4)
        ),

        // MARK: Japan Kansai (decision 1278)
        ExplorationBountyMission(
            id: "jp-kansai-three-cities",
            region: .kansai,
            symbolName: "building.columns.fill",
            titleZH: "京阪神三都巡禮",
            titleEN: "Kyoto, Osaka & Kobe",
            titleJA: "京阪神・三都めぐり",
            descriptionZH: "沿 JR 京都・神戶線串起三座城市，走訪京都、高槻、新大阪、大阪、三之宮與神戶六站中的任四站。",
            descriptionEN: "Link the three cities along JR's Kyoto and Kobe Lines by serving or stamping 4 of 6 stations from Kyoto to Kobe.",
            descriptionJA: "JR京都・神戸線で三都を結び、京都・高槻・新大阪・大阪・三ノ宮・神戸の6駅から4駅を達成しよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "京都", nameEN: "Kyoto", nameJA: "京都"),
                ExplorationStop(nameZH: "高槻", nameEN: "Takatsuki", nameJA: "高槻"),
                ExplorationStop(nameZH: "新大阪", nameEN: "Shin-Osaka", nameJA: "新大阪"),
                ExplorationStop(nameZH: "大阪", nameEN: "Osaka", nameJA: "大阪"),
                ExplorationStop(nameZH: "三之宮", nameEN: "Sannomiya", nameJA: "三ノ宮"),
                ExplorationStop(nameZH: "神戶", nameEN: "Kobe", nameJA: "神戸"),
            ], target: 4)
        ),
        ExplorationBountyMission(
            id: "jp-kansai-midosuji-hankyu",
            region: .kansai,
            symbolName: "tram.circle.fill",
            titleZH: "御堂筋線與阪急京都線",
            titleEN: "Midosuji Line & Hankyu to Kyoto",
            titleJA: "御堂筋線と阪急京都線",
            descriptionZH: "從難波沿御堂筋線北上梅田，再搭阪急到京都，走訪難波、梅田、大阪梅田、十三、桂與京都河原町六站中的任四站。",
            descriptionEN: "Ride the Midosuji Line north to Umeda, then Hankyu to Kyoto: 4 of 6 stations from Namba to Kyoto-kawaramachi.",
            descriptionJA: "御堂筋線で梅田へ、阪急で京都へ。なんば・梅田・大阪梅田・十三・桂・京都河原町の6駅から4駅を達成しよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "難波", nameEN: "Namba", nameJA: "なんば", extraAliases: ["難波"]),
                ExplorationStop(nameZH: "梅田", nameEN: "Umeda", nameJA: "梅田"),
                ExplorationStop(nameZH: "大阪梅田", nameEN: "Osaka-umeda", nameJA: "大阪梅田"),
                ExplorationStop(nameZH: "十三", nameEN: "Juso", nameJA: "十三"),
                ExplorationStop(nameZH: "桂", nameEN: "Katsura", nameJA: "桂"),
                ExplorationStop(nameZH: "京都河原町", nameEN: "Kyoto-kawaramachi", nameJA: "京都河原町"),
            ], target: 4)
        ),

        // MARK: Finland Rovaniemi
        ExplorationBountyMission(
            id: "fi-arctic-snowline",
            region: .rovaniemi,
            symbolName: "snowflake",
            titleZH: "北極圈雪國鐵道巡禮",
            titleEN: "Arctic Circle Snowline Journey",
            titleJA: "北極圏・雪国の鉄道めぐり",
            descriptionZH: "奔馳在拉普蘭銀白針葉林與極光鐵道，於羅瓦涅米、穆羅拉、米西與凱米耶爾維四座極圈車站中達成任三站。",
            descriptionEN: "Cross Lapland's snowy forest tracks by serving or stamping 3 of 4 stations across Rovaniemi, Muurola, Misi, and Kemijärvi.",
            descriptionJA: "ラップランドの白銀の鉄路を走り、ロヴァニエミ・ムーロラ・ミシ・ケミヤルヴィの4駅から3駅を達成しよう。",
            requirement: .stations([
                ExplorationStop(nameZH: "羅瓦涅米", nameEN: "Rovaniemi", nameJA: "ロヴァニエミ"),
                ExplorationStop(nameZH: "穆羅拉", nameEN: "Muurola", nameJA: "ムーロラ"),
                ExplorationStop(nameZH: "米西", nameEN: "Misi", nameJA: "ミシ"),
                ExplorationStop(nameZH: "凱米耶爾維", nameEN: "Kemijärvi", nameJA: "ケミヤルヴィ", extraAliases: ["Kemijarvi"]),
            ], target: 3)
        ),

        // MARK: Universal (All Maps including Blank/Custom)
        ExplorationBountyMission(
            id: "uni-branch-dispatch",
            region: .universal,
            symbolName: "point.topleft.down.to.point.bottomright.curvepath",
            titleZH: "支線列車啟航",
            titleEN: "Scenic Branch Dispatch",
            titleJA: "ローカル支線の運行開始",
            descriptionZH: "在任意地圖營運至少 1 條停靠 3 座以上車站並配置列車的客運路線。",
            descriptionEN: "Operate at least 1 passenger line calling at 3 or more stops with trains assigned on any map.",
            descriptionJA: "どのマップでもOK。3駅以上に停車し列車を配置した旅客路線を1路線以上運行しよう。",
            requirement: .branchLineStops(minStops: 3, targetLines: 1)
        ),
        ExplorationBountyMission(
            id: "uni-interchange-hub",
            region: .universal,
            symbolName: "arrow.triangle.branch",
            titleZH: "多線轉乘樞紐",
            titleEN: "Multi-Line Interchange",
            titleJA: "複数路線が交わる乗換駅",
            descriptionZH: "讓任意一座車站同時由 2 條以上客運路線停靠，打造方便旅人轉乘的樞紐。",
            descriptionEN: "Connect at least 1 interchange station served by 2 or more passenger lines.",
            descriptionJA: "2路線以上の旅客路線が乗り入れる乗換駅を1駅以上つくろう。",
            requirement: .interchangeHubs(minLines: 2, target: 1)
        ),
        ExplorationBountyMission(
            id: "uni-multi-line-network",
            region: .universal,
            symbolName: "tram.fill.tunnel",
            titleZH: "三線齊發路網",
            titleEN: "Three-Line Rail Network",
            titleJA: "3路線ネットワーク構築",
            descriptionZH: "同時營運 3 條配置列車的客運路線，讓城市與郊區班次相互銜接。",
            descriptionEN: "Run 3 active passenger lines with trains assigned across your network.",
            descriptionJA: "列車を配置した旅客路線を同時に3路線運行しよう。",
            requirement: .activePassengerLines(target: 3)
        ),
        ExplorationBountyMission(
            id: "uni-network-stations",
            region: .universal,
            symbolName: "mappin.and.ellipse",
            titleZH: "串聯沿線八站",
            titleEN: "Eight-Station Corridor",
            titleJA: "沿線8駅ネットワーク",
            descriptionZH: "在當前路網中以客運路線服務至少 8 座營運中的車站，展開跨區旅運。",
            descriptionEN: "Serve at least 8 active passenger stations across your current rail network.",
            descriptionJA: "現在の路線網で8駅以上の旅客駅に列車を停車させよう。",
            requirement: .servedStations(target: 8)
        ),
        ExplorationBountyMission(
            id: "uni-passport-voyager",
            region: .universal,
            symbolName: "seal.fill",
            titleZH: "紀念章巡禮旅人",
            titleEN: "Stamp Passport Voyager",
            titleJA: "駅スタンプ巡礼トラベラー",
            descriptionZH: "在各張實景地圖累積收集 8 枚車站紀念章，留下屬於你的鐵道足跡。",
            descriptionEN: "Collect 8 unique station stamps across real-world maps in your Station Stamp Passport.",
            descriptionJA: "実在の地図で駅スタンプを合計8枚集めて、旅の記録を残そう。",
            requirement: .collectedStamps(target: 8)
        ),
    ]

    // MARK: - Prioritization & Evaluation

    /// Region display priority for the given `world` and `stamps`:
    /// - On a real-world map: active region first, then `.universal`, then other regions.
    /// - On a blank/custom map (`world != nil`, no real-world anchor): `.universal` first, then real-world regions.
    /// - Without an active world (e.g. Start screen): inferred region from stamps (if any) + `.universal` + remaining regions.
    public static func prioritizedRegions(
        for world: GameWorld?,
        stamps: [StationStamp] = []
    ) -> [ExplorationBountyRegion] {
        if let active = ExplorationBountyRegion.detect(for: world) {
            let others = ExplorationBountyRegion.realWorldRegions.filter { $0 != active }
            return [active, .universal] + others
        }
        if world != nil {
            return [.universal] + ExplorationBountyRegion.realWorldRegions
        }
        if let inferred = ExplorationBountyRegion.inferFromStamps(stamps) {
            let others = ExplorationBountyRegion.realWorldRegions.filter { $0 != inferred }
            return [inferred, .universal] + others
        }
        return ExplorationBountyRegion.realWorldRegions + [.universal]
    }

    /// All catalog missions ordered by ``prioritizedRegions(for:stamps:)``.
    public static func orderedMissions(
        for world: GameWorld?,
        stamps: [StationStamp] = []
    ) -> [ExplorationBountyMission] {
        let regionOrder = prioritizedRegions(for: world, stamps: stamps)
        return regionOrder.flatMap { region in
            catalog.filter { $0.region == region }
        }
    }

    /// Evaluates every mission in prioritized region order from live `world` and `stamps`.
    public static func evaluate(
        world: GameWorld?,
        stamps: [StationStamp] = []
    ) -> [ExplorationBountyProgress] {
        let snapshot = Snapshot(world: world, stamps: stamps)
        return orderedMissions(for: world, stamps: stamps).map { evaluate($0, using: snapshot) }
    }

    /// Convenience overload reading collected stamps directly from ``StationStampRecords``.
    public static func evaluate(
        world: GameWorld?,
        records: StationStampRecords
    ) -> [ExplorationBountyProgress] {
        evaluate(world: world, stamps: records.stamps)
    }

    /// Evaluates a single mission from live `world` and `stamps`.
    public static func evaluate(
        _ mission: ExplorationBountyMission,
        world: GameWorld?,
        stamps: [StationStamp] = []
    ) -> ExplorationBountyProgress {
        let snapshot = Snapshot(world: world, stamps: stamps)
        return evaluate(mission, using: snapshot)
    }

    /// Splits evaluated progress into featured (current region + universal, or
    /// universal-only on blank maps) and other-region missions for compact display.
    public static func partition(
        _ progress: [ExplorationBountyProgress],
        world: GameWorld?,
        stamps: [StationStamp] = []
    ) -> (featured: [ExplorationBountyProgress], otherRegions: [ExplorationBountyProgress]) {
        let featuredRegions: Set<ExplorationBountyRegion>
        if let active = ExplorationBountyRegion.detect(for: world) {
            featuredRegions = [active, .universal]
        } else if world != nil {
            featuredRegions = [.universal]
        } else if let inferred = ExplorationBountyRegion.inferFromStamps(stamps) {
            featuredRegions = [inferred, .universal]
        } else {
            featuredRegions = [.taiwan, .universal]
        }
        let featured = progress.filter { featuredRegions.contains($0.mission.region) }
        let other = progress.filter { !featuredRegions.contains($0.mission.region) }
        return (featured, other)
    }

    private static func evaluate(
        _ mission: ExplorationBountyMission,
        using snapshot: Snapshot
    ) -> ExplorationBountyProgress {
        switch mission.requirement {
        case .stations(let stops, let target):
            var matched: [String] = []
            var remaining: [ExplorationStop] = []
            for stop in stops {
                if stop.matches(normalizedKeys: snapshot.visitedStationKeys) {
                    matched.append(stop.key)
                } else {
                    remaining.append(stop)
                }
            }
            return ExplorationBountyProgress(
                mission: mission,
                completedCount: matched.count,
                targetCount: target,
                matchedStopKeys: matched,
                remainingStops: remaining
            )

        case .branchLineStops(let minStops, let targetLines):
            let count = snapshot.passengerLinesByStopCount.filter { $0 >= minStops }.count
            return ExplorationBountyProgress(
                mission: mission,
                completedCount: count,
                targetCount: targetLines,
                matchedStopKeys: [],
                remainingStops: []
            )

        case .activePassengerLines(let target):
            return ExplorationBountyProgress(
                mission: mission,
                completedCount: snapshot.activePassengerLineCount,
                targetCount: target,
                matchedStopKeys: [],
                remainingStops: []
            )

        case .interchangeHubs(let minLines, let target):
            let count = snapshot.lineCountPerStation.values.filter { $0 >= minLines }.count
            return ExplorationBountyProgress(
                mission: mission,
                completedCount: count,
                targetCount: target,
                matchedStopKeys: [],
                remainingStops: []
            )

        case .servedStations(let target):
            return ExplorationBountyProgress(
                mission: mission,
                completedCount: snapshot.servedPassengerStationCount,
                targetCount: target,
                matchedStopKeys: [],
                remainingStops: []
            )

        case .collectedStamps(let target):
            return ExplorationBountyProgress(
                mission: mission,
                completedCount: snapshot.collectedStampCount,
                targetCount: target,
                matchedStopKeys: [],
                remainingStops: []
            )
        }
    }

    // MARK: - Trilingual UI Copy

    public static func sectionTitle(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: "巡線探索任務"
        case .english: "Exploration Missions"
        case .japanese: "巡線探索ミッション"
        }
    }

    public static func summary(completed: Int, total: Int, in language: DisplayLanguage) -> String {
        "\(sectionTitle(in: language)) \(completed)/\(total)"
    }

    public static func otherRegionsToggle(expanded: Bool, count: Int, in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese:
            expanded ? "收合其他區域任務" : "查看其他區域任務（\(count) 項）"
        case .english:
            expanded ? "Hide other regions" : "Show other regions (\(count))"
        case .japanese:
            expanded ? "他地域のミッションを閉じる" : "他地域のミッションを表示（\(count) 件）"
        }
    }

    public static func completedLabel(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: "已完成"
        case .english: "Done"
        case .japanese: "達成"
        }
    }
}
