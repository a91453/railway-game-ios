import GameCore

// Decision 2261: the passport's third way of listing, the districts along the
// lines and their local food: what the player's record of decision 2087 says,
// one region at a time, as the screen shows it. A region that is not open is
// never listed, and a page not open yet says how to open it.

public struct StationDistrictJournalPresenter: Hashable, Sendable {
    private typealias Spec = DistrictStationPassportJournalSpec

    /// One of a station's two or three steps.
    public struct Step: Hashable, Sendable, Identifiable {
        public let stage: PassportUnlockStage
        public let title: String
        public let isDone: Bool

        public var id: Int { stage.rawValue }
    }

    public struct Card: Hashable, Sendable, Identifiable {
        /// ``PassportStationEntrySpec/id``.
        public let id: String
        public let name: String
        public let lineName: String
        public let stage: PassportUnlockStage
        /// All the steps this station has are done: two without an indoor
        /// walk, three with one.
        public let isComplete: Bool
        public let stateTitle: String
        public let symbolName: String
        public let steps: [Step]
        /// What the station and its district are.
        public let place: String
        /// "Local food: Rice Sheet Soup".
        public let food: String
        /// What the food is, once it is unlocked.
        public let foodStory: String?
        /// How the next step is done; `nil` once all are.
        public let clue: String?

        /// The card in one reading for VoiceOver.
        public let accessibilityLabel: String
    }

    public struct Line: Hashable, Sendable, Identifiable {
        /// ``PassportStationEntrySpec/lineGroupID``.
        public let id: String
        public let name: String
        /// `nil` for a line with nothing left to collect.
        public let badge: PassportLineBadge?
        /// The stations served, of the badge's.
        public let served: Int
        /// The steps done of all the line's, 0 to 1: a station served moves
        /// it, though the badge waits for whole stations.
        public let fraction: Double
        /// "Served 3/9 · Complete 1/9".
        public let progress: String
        /// The furthest open first, each stage in the catalogue's order.
        public let cards: [Card]

        public var isEarned: Bool { badge?.isEarned ?? false }
        public let accessibilityLabel: String
    }

    public let region: PassportRegionCode
    /// "Served 3/20 · Food 1/20 · Complete 1/20".
    public let summary: String
    public let lines: [Line]

    public init(payload: PassportJournalSavePayload, region: PassportRegionCode, language: DisplayLanguage) {
        self.init(payload: payload, region: region, language: language, entries: Spec.stations)
    }

    init(payload: PassportJournalSavePayload, region: PassportRegionCode, language: DisplayLanguage, entries: [PassportStationEntrySpec]) {
        let journal = DistrictStationPassportJournalEngine.journal(
            payload, activeRegions: PassportRegionCode.activeLaunchRegions.intersection([region]), entries: entries
        )
        self.region = region
        let served = journal.stations.count { $0.entry.lifecycle == .active && $0.stage > .locked }
        summary = Self.text(
            in: language,
            english: "Served \(served)/\(journal.totalStations) · Food \(journal.completedFoods)/\(journal.totalFoods) · Complete \(journal.completedStations)/\(journal.totalStations)",
            chinese: "開通 \(served)/\(journal.totalStations) · 美食 \(journal.completedFoods)/\(journal.totalFoods) · 集滿 \(journal.completedStations)/\(journal.totalStations)",
            japanese: "開通 \(served)/\(journal.totalStations) · グルメ \(journal.completedFoods)/\(journal.totalFoods) · 達成 \(journal.completedStations)/\(journal.totalStations)"
        )
        // The badges' lines, then those only a retired page is left of.
        var ids = journal.lineBadges.map(\.id)
        for state in journal.stations where !ids.contains(state.entry.lineGroupID) { ids.append(state.entry.lineGroupID) }
        lines = ids.map { id in
            Self.line(id, badge: journal.lineBadges.first { $0.id == id },
                      stations: journal.stations.filter { $0.entry.lineGroupID == id }, in: language)
        }
    }

    private static func line(_ id: String, badge: PassportLineBadge?, stations: [PassportStationState], in language: DisplayLanguage) -> Line {
        let name = lineName(id, in: language)
        let active = stations.filter { $0.entry.lifecycle == .active }
        let served = active.count { $0.stage > .locked }
        let steps = active.reduce(0) { $0 + $1.totalSteps }
        let completed = badge?.completed ?? 0
        let progress = badge?.isEarned == true
            ? text(in: language, english: "Line badge earned", chinese: "已獲得路線徽章", japanese: "路線バッジ獲得")
            : text(
                in: language,
                english: "Served \(served)/\(active.count) · Complete \(completed)/\(active.count)",
                chinese: "開通 \(served)/\(active.count) · 集滿 \(completed)/\(active.count)",
                japanese: "開通 \(served)/\(active.count) · 達成 \(completed)/\(active.count)"
            )
        // Each stage in the catalogue's order.
        let sorted = PassportUnlockStage.allCases.reversed().flatMap { stage in stations.filter { $0.stage == stage } }
        return Line(
            id: id, name: name, badge: badge, served: served,
            fraction: steps == 0 ? 0 : Double(active.reduce(0) { $0 + $1.doneSteps }) / Double(steps),
            progress: progress,
            cards: sorted.map { card($0, lineName: name, in: language) },
            accessibilityLabel: text(in: language, english: "\(name), line badge. \(progress)", chinese: "\(name)路線徽章，\(progress)",
                                     japanese: "\(name)の路線バッジ、\(progress)")
        )
    }

    private static func card(_ state: PassportStationState, lineName: String, in language: DisplayLanguage) -> Card {
        let entry = state.entry
        let name = text(in: language, english: entry.titleEN, chinese: entry.titleZH, japanese: entry.titleJA)
        let place = text(in: language, english: entry.hintEN, chinese: entry.hintZH, japanese: entry.hintJA)
        let dish = Spec.foods.first { $0.id == entry.foodItemID }
        let foodName = dish.map { text(in: language, english: $0.titleEN, chinese: $0.titleZH, japanese: $0.titleJA) } ?? ""
        let food = text(in: language, english: "Local food: \(foodName)", chinese: "在地美食：\(foodName)", japanese: "ご当地グルメ：\(foodName)")
        let foodStory = state.stage >= .foodByRide
            ? dish.map { text(in: language, english: $0.textEN, chinese: $0.textZH, japanese: $0.textJA) } : nil
        let clue = clue(for: state, in: language)
        let stateTitle = stateTitle(of: state, in: language)
        let steps = PassportUnlockStage.allCases.filter { $0 > .locked && $0.rawValue <= state.totalSteps }.map {
            Step(stage: $0, title: stepTitle($0, in: language), isDone: $0 <= state.stage)
        }
        let read = [
            text(in: language, english: "\(name), \(lineName). \(stateTitle), \(state.doneSteps) of \(state.totalSteps).",
                 chinese: "\(name)，\(lineName)。\(stateTitle)，\(state.totalSteps) 步完成 \(state.doneSteps) 步。",
                 japanese: "\(name)、\(lineName)。\(stateTitle)、\(state.totalSteps)段階中\(state.doneSteps)段階。"),
            place, food + (language == .english ? "." : "。"), foodStory, clue,
        ]
        return Card(
            id: entry.id, name: name, lineName: lineName, stage: state.stage, isComplete: state.isComplete,
            stateTitle: stateTitle, symbolName: symbolName(of: state), steps: steps,
            place: place, food: food, foodStory: foodStory, clue: clue,
            accessibilityLabel: read.compactMap { $0 }.joined(separator: language == .english ? " " : "")
        )
    }

    // MARK: The regions

    /// The open regions with a page to collect, in the passport's order.
    public static let regions: [PassportRegionCode] = regions(of: Spec.stations)

    static func regions(of entries: [PassportStationEntrySpec]) -> [PassportRegionCode] {
        PassportRegionCode.allCases.filter { region in
            PassportRegionCode.activeLaunchRegions.contains(region) && entries.contains { $0.region == region && $0.lifecycle == .active }
        }
    }

    /// How many of the stations with a page are open, of how many, in every
    /// region the passport lists (decision 2304).
    public struct Opened: Hashable, Sendable {
        public let served: Int
        public let total: Int
    }

    public static func opened(in payload: PassportJournalSavePayload) -> Opened {
        let journal = DistrictStationPassportJournalEngine.journal(payload, activeRegions: Set(regions))
        return Opened(served: journal.stations.count { $0.entry.lifecycle == .active && $0.stage > .locked }, total: journal.totalStations)
    }

    /// Where the player is: the region of the game's map, or, with no game
    /// or on a made-up map, the one with the most stamps; `nil` for neither.
    public static func homeRegion(world: GameWorld?, stamps: [StationStamp]) -> PassportRegionCode? {
        (ExplorationBountyRegion.detect(for: world) ?? ExplorationBountyRegion.inferFromStamps(stamps)).flatMap { home in
            PassportRegionCode.allCases.first { PassportRegionCode.activeLaunchRegions.contains($0) && $0.explorationRegion == home }
        }
    }

    /// The region shown first: the player's, or the first there is while
    /// that one has no page.
    public static func firstRegion(home: PassportRegionCode?) -> PassportRegionCode {
        home.flatMap { regions.contains($0) ? $0 : nil } ?? regions.first ?? .taiwan
    }

    public static func title(of region: PassportRegionCode, in language: DisplayLanguage) -> String {
        region.explorationRegion?.title(in: language) ?? ""
    }

    /// Said above the list where the player's own map has no page.
    public static func elsewhereNote(home: PassportRegionCode?, in language: DisplayLanguage) -> String? {
        guard let home, !regions.contains(home) else { return nil }
        return text(
            in: language,
            english: "The stations on your map have no district pages yet. Here are those of other places.",
            chinese: "你這張地圖的車站還沒有街區頁，先看看其他地方的。",
            japanese: "今の地図の駅には、まだ沿線グルメのページがありません。ほかの地域のページを紹介します。"
        )
    }

    // MARK: The words

    /// The lines' names, by ``PassportStationEntrySpec/lineGroupID``.
    static let lineNames: [String: (english: String, chinese: String, japanese: String)] = [
        "tw:line:west-coast": ("West Coast line", "縱貫線", "縦貫線"),
        "tw:line:tamsui": ("Taipei Metro Red Line", "台北捷運紅線", "台北MRTレッドライン"),
        "tw:line:east-coast": ("East Coast line", "東部幹線", "東部幹線"),
        "tw:line:high-speed": ("High-speed line", "高鐵", "高鉄"),
        "tw:line:alishan-forest": ("Alishan Forest Railway", "阿里山林鐵", "阿里山森林鉄道"),
        "tw:line:kaohsiung-metro": ("Kaohsiung Metro", "高雄捷運", "高雄MRT"),
        "hk:line:tsuen-wan": ("Tsuen Wan line", "荃灣線", "荃湾線"),
        "hk:line:east-rail": ("East Rail line", "東鐵線", "東鉄線"),
    ]

    private static func lineName(_ id: String, in language: DisplayLanguage) -> String {
        let name = lineNames[id] ?? ("Other stations", "其他車站", "その他の駅")
        return text(in: language, english: name.english, chinese: name.chinese, japanese: name.japanese)
    }

    static func stepTitle(_ stage: PassportUnlockStage, in language: DisplayLanguage) -> String {
        switch stage {
        case .locked: text(in: language, english: "Not yet", chinese: "未解鎖", japanese: "未解放")
        case .openedByService: text(in: language, english: "Served", chinese: "開通", japanese: "開通")
        case .foodByRide: text(in: language, english: "Food", chinese: "美食解鎖", japanese: "グルメ解放")
        case .colorByWalk: text(in: language, english: "Colour stamp", chinese: "彩色章", japanese: "カラースタンプ")
        }
    }

    private static func stateTitle(of state: PassportStationState, in language: DisplayLanguage) -> String {
        state.isComplete ? text(in: language, english: "Complete", chinese: "集滿", japanese: "達成") : stepTitle(state.stage, in: language)
    }

    private static func symbolName(of state: PassportStationState) -> String {
        if state.isComplete { return "seal.fill" }
        return switch state.stage {
        case .locked: "lock.fill"
        case .openedByService: "tram.fill"
        case .foodByRide, .colorByWalk: "fork.knife"
        }
    }

    private static func clue(for state: PassportStationState, in language: DisplayLanguage) -> String? {
        guard !state.isComplete, state.entry.lifecycle == .active else { return nil }
        return switch state.stage {
        case .locked:
            text(
                in: language,
                english: "Run a train that carries passengers here, and the page opens the next day.",
                chinese: "讓列車載客停靠這一站，第二天就開通。",
                japanese: "この駅に列車を停めて乗客を運ぶと、翌日に開通します。"
            )
        case .openedByService:
            text(
                in: language,
                english: "Follow a train on the 3D map in the Window or Cab view, from the stop before to here, to unlock the food.",
                chinese: "在 3D 地圖跟車，用「車窗」或「駕駛室」視角從前一站搭到這裡，就解鎖美食。",
                japanese: "3Dマップで列車を追い、「窓側」か「運転台」の視点で前の駅からここまで乗ると、グルメが解放されます。"
            )
        case .foodByRide, .colorByWalk:
            text(
                in: language,
                english: "When the stamp desk inside the station opens, walk there to turn the stamp to colour.",
                chinese: "站內的集章檯開放後，走過去就能把印章換成彩色。",
                japanese: "駅の中のスタンプ台が開いたら、歩いて行くとスタンプがカラーになります。"
            )
        }
    }

    /// What the screen says of the passport's file.
    public static func text(of notice: StationPassportJournalStore.Notice, in language: DisplayLanguage) -> String {
        switch notice {
        case .newerVersion:
            text(
                in: language,
                english: "A newer version of the game keeps this passport. Update the game to see and add to all of it.",
                chinese: "這本護照是較新版本的遊戲記錄的。更新遊戲，就能看到全部並繼續收集。",
                japanese: "このパスポートは新しいバージョンのゲームで記録されています。ゲームを更新すると、すべて表示して続けられます。"
            )
        case .unreadable:
            text(
                in: language,
                english: "The passport cannot be read right now. The stations your trains served are shown; open it again later for the rest.",
                chinese: "現在讀不到護照的紀錄，先顯示列車停靠過的車站。請稍後再打開一次。",
                japanese: "いまはパスポートの記録を読み込めません。列車が停車した駅だけを表示しています。後でもう一度開いてください。"
            )
        case .startedAgain:
            text(
                in: language,
                english: "The passport was damaged, so it begins again from the stations your trains served.",
                chinese: "護照的紀錄損壞了，已從列車停靠過的車站重新開始。",
                japanese: "パスポートの記録が壊れていたため、列車が停車した駅から新しく始めました。"
            )
        case .notSaved:
            text(
                in: language,
                english: "This progress could not be saved. Check that the device has free space, then open the passport again.",
                chinese: "這次的進度沒有存起來。請確認裝置還有空間，再打開一次護照。",
                japanese: "今回の進み具合を保存できませんでした。端末の空き容量を確かめて、もう一度開いてください。"
            )
        }
    }

    private static func text(in language: DisplayLanguage, english: String, chinese: String, japanese: String) -> String {
        switch language {
        case .english: english
        case .traditionalChinese: chinese
        case .japanese: japanese
        }
    }
}

extension PassportRegionCode {
    /// The same region among the exploration missions', whose name it goes
    /// by; `nil` for one that is not open.
    var explorationRegion: ExplorationBountyRegion? {
        switch self {
        case .taiwan: .taiwan
        case .hongKong: .hongKong
        case .kyushu: .kyushu
        case .kansai: .kansai
        case .rovaniemi: .rovaniemi
        case .tokyo, .nagoya, .hokkaido: nil
        }
    }
}
