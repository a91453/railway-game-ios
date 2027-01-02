import Foundation
import GameCore

// Decision 2588: the Lunar New Year event, from New Year's Eve (the day
// before the year's first) to the Lantern Festival (fourteen days after it)
// by the device's own date: 5 to 20 February in 2027. Three missions and a
// badge for each, to be earned again each year; and the days of two real
// lantern festivals, Taiwan's and Nagasaki's. As the opening festival
// (decision 2173), nothing here is game state: the badges are a file beside
// the saves, and GameCore is untouched, so no save, golden value or replay
// moves.
//
// The words are written in three languages here, as the seasonal specials'
// are, and change with the map being played, not with the language: on the
// maps of Japan and Finland the event is a small journey in February.

/// A run of the device's days inside one year, January to March.
public struct EventWindow: Hashable, Sendable {
    public let year: Int
    /// The first and the last day, as month and day (MMDD).
    public let first: Int, last: Int

    /// Whether `date` falls in it, by the device's calendar: from the first
    /// second of the first day to the last of the last.
    public func contains(_ date: Date, calendar: Calendar = WinterEvent.calendar()) -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return false }
        return year == self.year && (first...last).contains(month * 100 + day)
    }

    /// The dates, every language alike: "2/5–2/20".
    public var periodText: String {
        "\(first / 100)/\(first % 100)–\(last / 100)/\(last % 100)"
    }

    /// The day `days` after month and day `mmdd` of `year` (before it, below
    /// 0), both in January to March.
    static func day(_ days: Int, after mmdd: Int, in year: Int) -> Int {
        let isLeap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let january = 31, february = isLeap ? 29 : 28
        // The day of the year, from 1.
        let start = mmdd / 100 == 1 ? 0 : mmdd / 100 == 2 ? january : january + february
        let day = start + mmdd % 100 + days
        if day <= january { return 100 + day }
        return day <= january + february ? 200 + day - january : 300 + day - january - february
    }
}

/// The Lunar New Year event's calendar.
public enum LunarNewYearEvent {
    /// The real year of ``newYearDays``' first.
    static let firstTableYear = 2025
    /// Years after which the lunar dates come round again.
    static let cycle = 19

    /// The Gregorian month and day (MMDD) of the Lunar New Year for each
    /// real year from 2025 to 2100: the first column of GameCore's own
    /// table (`TaiwanHolidays.lunarDates`, from the Hong Kong Observatory's),
    /// which a test holds this one to.
    static let newYearDays = [
        129, 217, 206, 126, 213, 203, // 2025 to 2030
        123, 211, 131, 219, 208, 128, 215, 204, 124, 212, // 2031 to 2040
        201, 122, 210, 130, 217, 206, 126, 214, 202, 123, // 2041 to 2050
        211, 201, 219, 208, 128, 215, 204, 124, 212, 202, // 2051 to 2060
        121, 209, 129, 217, 205, 126, 214, 203, 123, 211, // 2061 to 2070
        131, 219, 207, 127, 215, 205, 124, 212, 202, 122, // 2071 to 2080
        209, 129, 217, 206, 126, 214, 203, 124, 210, 130, // 2081 to 2090
        218, 207, 127, 215, 205, 125, 212, 201, 121, 209, // 2091 to 2100
    ]

    /// The Lunar New Year of real year `year` (MMDD), from the table or the
    /// year a multiple of ``cycle`` years away inside it.
    static func newYearDay(ofYear year: Int) -> Int {
        let last = firstTableYear + newYearDays.count - 1
        var inside = year
        if inside > last {
            inside -= (inside - last + cycle - 1) / cycle * cycle
        } else if inside < firstTableYear {
            inside += (firstTableYear - inside + cycle - 1) / cycle * cycle
        }
        return newYearDays[inside - firstTableYear]
    }

    /// Year `year`'s event: New Year's Eve to the Lantern Festival.
    public static func window(ofYear year: Int) -> EventWindow {
        let newYear = newYearDay(ofYear: year)
        return EventWindow(
            year: year, first: EventWindow.day(-1, after: newYear, in: year), last: EventWindow.day(14, after: newYear, in: year)
        )
    }

    /// The event `date` falls in, or `nil` outside one.
    public static func window(at date: Date, calendar: Calendar = WinterEvent.calendar()) -> EventWindow? {
        let window = window(ofYear: calendar.component(.year, from: date))
        return window.contains(date, calendar: calendar) ? window : nil
    }

    /// Whether the event is on at `date`, by the device's calendar. From
    /// 2028 on some years' begins before the opening festival ends: both
    /// are on then, each with its own missions and its own file.
    public static func isOn(at date: Date, calendar: Calendar = WinterEvent.calendar()) -> Bool {
        window(at: date, calendar: calendar) != nil
    }

    /// Whether the event's decorations show at `date`: during the event,
    /// unless the player switched the festive decorations off
    /// (``WinterEvent/decorationsKey``). The missions go on without them.
    public static func showsDecorations(at date: Date, switchedOn: Bool, calendar: Calendar = WinterEvent.calendar()) -> Bool {
        switchedOn && isOn(at: date, calendar: calendar)
    }
}

/// A real lantern festival held beside a map's railways, in the year its
/// organiser has given dates for; no dates, no festival.
public enum LanternFestival: String, CaseIterable, Identifiable, Sendable {
    /// Taiwan's of 2027, beside Miaoli's high-speed station.
    case taiwan2027
    /// Nagasaki's of 2027, in the city's streets.
    case nagasaki2027

    public var id: String { rawValue }

    public var window: EventWindow {
        switch self {
        case .taiwan2027: EventWindow(year: 2027, first: 220, last: 307)
        case .nagasaki2027: EventWindow(year: 2027, first: 205, last: 221)
        }
    }

    /// The map it is on.
    public var map: Map3DScenicMapID {
        switch self {
        case .taiwan2027: .taiwan
        case .nagasaki2027: .fukuoka
        }
    }

    /// The landmark of the 3D map it is held beside (``Map3DLandmark/id``), if any.
    public var landmarkID: String? {
        switch self {
        case .taiwan2027: "tw-station-hsr-miaoli"
        case .nagasaki2027: nil
        }
    }

    /// The festival on at `date` on `map`, or `nil`: none on another map.
    public static func on(at date: Date, map: Map3DScenicMapID?, calendar: Calendar = WinterEvent.calendar()) -> LanternFestival? {
        allCases.first { $0.map == map && $0.window.contains(date, calendar: calendar) }
    }

    /// The card's words; `nil` for a festival only the station master
    /// speaks of.
    public var card: LanternFestivalCard? {
        switch self {
        case .taiwan2027: .taiwan2027
        case .nagasaki2027: nil
        }
    }
}

/// A lantern festival's words: the seasonal card's, the hint for a photo of
/// the station and the postcard's.
public struct LanternFestivalCard: Equatable, Sendable {
    public let title: GarageTrainStories.Trilingual
    public let detail: GarageTrainStories.Trilingual
    public let photoHint: GarageTrainStories.Trilingual
    public let postcardTitle: GarageTrainStories.Trilingual
    public let postcardDetail: GarageTrainStories.Trilingual

    static let taiwan2027 = LanternFestivalCard(
        title: .init("The 2027 Taiwan Lantern Festival is in Miaoli", "2027 台灣燈會在苗栗", "2027年の台湾ランタンフェスティバルは苗栗で"),
        detail: .init(
            "From 20 February to 7 March, the lanterns are right beside Miaoli's high-speed station. If a line of yours goes there, have a look at the station at night.",
            "2 月 20 日到 3 月 7 日，燈會就在苗栗的高鐵站旁邊。有路線經過那裡的話，晚上去看看車站。",
            "2月20日から3月7日まで、ランタンは苗栗の高速鉄道駅のすぐそば。路線が通っていたら、夜の駅をのぞいてみてください。"
        ),
        photoHint: .init(
            "Shoot from the front of the station, with the white sun louvres and the platforms' long roofs in one frame. After dark the platform columns light up.",
            "從站前往車站拍，把白色的遮陽百葉和月台的長屋頂放進同一張。入夜後月台的柱子會亮燈。",
            "駅前から、白い日よけルーバーとホームの長い屋根を1枚に収めて。夜になるとホームの柱に灯りがともります。"
        ),
        postcardTitle: .init("Miaoli's High-Speed Station in Lantern Season", "苗栗的高鐵站・燈會季", "苗栗の高速鉄道駅・ランタンの季節"),
        postcardDetail: .init(
            "The 2027 Taiwan Lantern Festival is held beside this station, lit on the evening of 20 February and running until 7 March.",
            "2027 年的台灣燈會在這座車站旁舉行，2 月 20 日晚上點燈，到 3 月 7 日。",
            "2027年の台湾ランタンフェスティバルはこの駅のそばで開催。2月20日の夜に点灯、3月7日まで。"
        )
    )
}

/// How the event is spoken of on a map.
public enum LunarNewYearVoice: CaseIterable, Sendable {
    /// Going home for the New Year: Taiwan's and Hong Kong's maps.
    case homecoming
    /// A small journey in February, no New Year in it: the maps of Japan
    /// and Finland, and a map of no real place.
    case february

    /// The voice of `map`, `nil` for a map of no real place.
    public init(map: Map3DScenicMapID?) {
        switch map {
        case .taiwan, .hongKong: self = .homecoming
        case .fukuoka, .kansai, .rovaniemi, nil: self = .february
        }
    }

    /// The event's name.
    public var title: GarageTrainStories.Trilingual {
        switch self {
        case .homecoming: .init("Homeward for the New Year", "新春返鄉", "新春の里帰り")
        case .february: .init("A Little February Journey", "二月的小旅行", "二月のちいさな旅")
        }
    }

    /// The news of `mission`'s badge.
    public func news(of mission: LunarNewYearMission, in language: DisplayLanguage) -> String {
        let name = title.text(in: language), done = mission.title.text(in: language), badge = mission.badge.text(in: language)
        return switch language {
        case .english: "\(name): \(done) done. Badge earned: \(badge)."
        case .traditionalChinese: "\(name)：完成「\(done)」，獲得徽章「\(badge)」。"
        case .japanese: "\(name)：「\(done)」達成。バッジ「\(badge)」を獲得しました。"
        }
    }
}

/// What the three missions read, all of it now or yesterday, so every
/// player starts alike.
public struct LunarNewYearFacts: Hashable, Sendable {
    /// Trains of the lines running to time at once, counted no further than
    /// the mission asks.
    public var trainsOnTime: Int64 = 0
    /// The real stations passengers got on or off at yesterday.
    public var stationsVisited: Int64 = 0
    /// The game's time of day, in minutes.
    public var minuteOfDay = 12 * 60
    /// Whether the player just took a photo of a landmark in the 3D map.
    public var photographedLandmark = false

    public init() {}

    /// `railways` are the real railways of `world`'s map, `nil` while they
    /// are being read: no station counts as a real one then.
    public init(world: GameWorld, railways: RealRailways?, photographedLandmark: Bool = false) {
        trainsOnTime = Self.trainsOnTime(in: world, upTo: LunarNewYearMission.trainsNeeded)
        stationsVisited = Self.stationsVisited(in: world, railways: railways)
        minuteOfDay = Self.minuteOfDay(atSecond: world.clock.now.seconds)
        self.photographedLandmark = photographedLandmark
    }

    /// 18:00, as the winter event's nights, to 06:00.
    static let nightStarts = WinterMissionFacts.nightStarts, nightEnds = 6 * 60

    /// Whether the lamps are lit: from 18:00 until 06:00.
    public var isNight: Bool { minuteOfDay >= Self.nightStarts || minuteOfDay < Self.nightEnds }

    /// The minute of the day game second `second` falls in.
    static func minuteOfDay(atSecond second: Int64) -> Int {
        let ofDay = second % GameTime.secondsPerDay
        return Int((ofDay < 0 ? ofDay + GameTime.secondsPerDay : ofDay) / GameTime.secondsPerMinute)
    }

    /// The trains of any line in service no later than a train on time may
    /// be (``CompanyFigures/onTimeSeconds``), as the opening festival has
    /// it; it stops looking at `limit`.
    static func trainsOnTime(in world: GameWorld, upTo limit: Int64) -> Int64 {
        let assigned = Set(world.lines.flatMap(\.assignedTrains))
        guard !assigned.isEmpty else { return 0 }
        var found: Int64 = 0
        for train in world.trains where train.position != nil && assigned.contains(train.id) {
            guard found < limit else { break }
            if let late = world.lateness(of: train.id), late <= CompanyFigures.onTimeSeconds { found += 1 }
        }
        return found
    }

    /// The real stations used yesterday, each place once; on a map of no
    /// real place, its own stations.
    static func stationsVisited(in world: GameWorld, railways: RealRailways?) -> Int64 {
        let served = StationStamps.served(in: world)
        guard world.geoAnchor != nil else { return Int64(served.count) }
        guard let railways else { return 0 }
        return Int64(StationStamps.realStations(of: served, in: world, railways: railways).count)
    }
}

/// One of the event's missions.
public enum LunarNewYearMission: String, CaseIterable, Identifiable, Sendable {
    case homeward, lantern, wander

    public var id: String { rawValue }

    static let trainsNeeded: Int64 = 3
    static let stationsNeeded: Int64 = 5

    public var title: GarageTrainStories.Trilingual {
        switch self {
        case .homeward: .init("Bring Everyone Home", "送大家回家", "みんなを家へ")
        case .lantern: .init("Lights After Dark", "入夜的燈", "夜の灯り")
        case .wander: .init("Five Stations to Visit", "五站走春", "5つの駅めぐり")
        }
    }

    public var how: GarageTrainStories.Trilingual {
        switch self {
        case .homeward: .init("Have 3 trains running on time at once.", "讓 3 班列車同時準點行駛。", "3本の列車を同時に定時で走らせる。")
        case .lantern: .init(
            "Between 6 pm and 6 am game time, take a photo of a landmark on the 3D map.",
            "在遊戲時間晚上 6 點到早上 6 點之間，在 3D 地圖拍下一座地標。",
            "ゲーム内の夜6時から朝6時のあいだに、3Dマップでランドマークを1つ撮る。"
        )
        case .wander: .init(
            "Have passengers get on or off at 5 real stations in one day.",
            "讓 5 座真實的車站一天內都有乘客上下車。",
            "実在する5つの駅で、1日のうちに乗り降りがあるようにする。"
        )
        }
    }

    /// The badge the mission gives.
    public var badge: GarageTrainStories.Trilingual {
        switch self {
        case .homeward: .init("Homeward Conductor", "返鄉列車長", "里帰りの車掌")
        case .lantern: .init("Lantern Bearer", "提燈的人", "灯りを持つ人")
        case .wander: .init("New Year Wanderer", "走春的人", "新春のそぞろ歩き")
        }
    }

    /// What is said as its badge is earned.
    public var cheer: GarageTrainStories.Trilingual {
        switch self {
        case .homeward: .init(
            "Every train on time, and the way home feels a little shorter.",
            "每一班都準點，回家的路就近了一點。",
            "どの列車も定時。家までの道が、少し近くなりました。"
        )
        case .lantern: .init(
            "Someone is always waiting at the station at night. With the lights on, everyone finds the way.",
            "夜裡的站前也有人在等車，燈亮著，大家就找得到路。",
            "夜の駅前にも列車を待つ人がいます。灯りがあれば、みんな道に迷いません。"
        )
        case .wander: .init(
            "People coming and going at five stations. A lively start to the year.",
            "五座車站都有人來來去去，這趟走春很熱鬧。",
            "5つの駅に人の行き来があります。にぎやかな年の始まりです。"
        )
        }
    }

    public func isMet(by facts: LunarNewYearFacts) -> Bool {
        switch self {
        case .homeward: facts.trainsOnTime >= Self.trainsNeeded
        case .lantern: facts.photographedLandmark && facts.isNight
        case .wander: facts.stationsVisited >= Self.stationsNeeded
        }
    }

    /// How far it has come, `nil` for the one with nothing to count.
    public func progress(of facts: LunarNewYearFacts) -> (now: Int64, need: Int64)? {
        switch self {
        case .homeward: (min(facts.trainsOnTime, Self.trainsNeeded), Self.trainsNeeded)
        case .lantern: nil
        case .wander: (min(facts.stationsVisited, Self.stationsNeeded), Self.stationsNeeded)
        }
    }

    /// The line under the event's card.
    public static let footer = GarageTrainStories.Trilingual(
        "Do them in any order. Badges stay on this device, in every game.",
        "三件事不分先後。徽章留在這台裝置上，每一局都看得到。",
        "どの順番でもかまいません。バッジはこの端末に残り、どのゲームでも見られます。"
    )
}

/// The event's badges the player earned each year, kept on the device
/// beside the opening festival's: not a save, so a new game keeps them, and
/// a file that cannot be read is none earned.
public struct LunarNewYearRecords: Sendable {
    public let file: URL
    /// When each badge was earned, by "year.mission" ("2027.homeward").
    public private(set) var earned: [String: Date]

    public static let fileName = "lunar-new-year.data"

    private struct Stored: Codable {
        var version: Int
        var earned: [String: Date]
    }

    private static let version = 1

    public init(file: URL) {
        self.file = file
        let stored = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        earned = stored.flatMap { $0.version <= Self.version ? $0.earned : nil } ?? [:]
    }

    static func key(year: Int, mission: LunarNewYearMission) -> String { "\(year).\(mission.id)" }

    public func hasEarned(_ mission: LunarNewYearMission, year: Int) -> Bool {
        earned[Self.key(year: year, mission: mission)] != nil
    }

    /// The year's badges, in the missions' order.
    public func badges(year: Int) -> [LunarNewYearMission] {
        LunarNewYearMission.allCases.filter { hasEarned($0, year: year) }
    }

    public func hasAllBadges(year: Int) -> Bool {
        badges(year: year).count == LunarNewYearMission.allCases.count
    }

    /// Earns every badge `facts` meet that is not earned yet this year,
    /// while the event is on at `date`; writes the file and returns them.
    public mutating func earn(
        meeting facts: LunarNewYearFacts, at date: Date, calendar: Calendar = WinterEvent.calendar()
    ) -> [LunarNewYearMission] {
        guard let year = LunarNewYearEvent.window(at: date, calendar: calendar)?.year else { return [] }
        let new = LunarNewYearMission.allCases.filter { !hasEarned($0, year: year) && $0.isMet(by: facts) }
        guard !new.isEmpty else { return [] }
        for mission in new { earned[Self.key(year: year, mission: mission)] = date }
        save()
        return new
    }

    /// Writes the file after adding what it holds now (the earlier date
    /// where both have one), as the opening festival's does: one that
    /// cannot be read is moved aside, a newer version's is left as it is.
    private mutating func save() {
        let manager = FileManager.default
        if manager.fileExists(atPath: file.path) {
            guard let data = try? Data(contentsOf: file) else { return }
            if let stored = try? JSONDecoder().decode(Stored.self, from: data) {
                guard stored.version <= Self.version else { return }
                earned.merge(stored.earned) { mine, theirs in min(mine, theirs) }
            } else {
                let damaged = file.appendingPathExtension("damaged")
                try? manager.removeItem(at: damaged)
                guard (try? manager.moveItem(at: file, to: damaged)) != nil else { return }
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(Stored(version: Self.version, earned: earned)).write(to: file, options: .atomic)
    }
}

/// The station master's part: it says once a year that the event has begun,
/// and has a word for how many missions are left.
public enum LunarNewYearStationMaster {
    /// The year of the last event told of.
    public static let toldKey = "event.lunarNewYearTold"
    /// The day an event's beginning was last told of, the opening
    /// festival's or this one's, as ``dayKey(at:calendar:)``: on days both
    /// are on, the station master tells of one a day.
    public static let lastToldDayKey = "event.lastToldDay"

    /// What it says as the event begins, with what to keep once it is said.
    public struct Opening: Equatable, Sendable {
        /// Kept under ``toldKey``.
        public let year: String
        /// Kept under ``lastToldDayKey``.
        public let day: String
        public let words: GarageTrainStories.Trilingual
    }

    /// The day `date` falls on: "2028-1-25".
    public static func dayKey(at date: Date, calendar: Calendar = WinterEvent.calendar()) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    /// The opening to say at `date` on `map`, if this year's event was not
    /// told of yet (`told`, ``toldKey``). While the opening festival is on
    /// too, its own comes first (`openingTold`,
    /// ``OpeningStationMaster/toldKey``), and this one a day after
    /// (`lastToldDay`, ``lastToldDayKey``).
    public static func opening(
        at date: Date, told: String?, openingTold: String?, lastToldDay: String?, map: Map3DScenicMapID?,
        calendar: Calendar = WinterEvent.calendar()
    ) -> Opening? {
        guard let window = LunarNewYearEvent.window(at: date, calendar: calendar), told != String(window.year) else { return nil }
        let day = dayKey(at: date, calendar: calendar)
        guard OpeningStationMaster.announcement(at: date, told: openingTold, calendar: calendar) == nil, lastToldDay != day else { return nil }
        return Opening(year: String(window.year), day: day, words: words(in: window, at: date, map: map, calendar: calendar))
    }

    /// The opening's words: the day the event ends is the year's own, and
    /// Nagasaki's lanterns are spoken of on its map while they are up.
    static func words(in window: EventWindow, at date: Date, map: Map3DScenicMapID?, calendar: Calendar) -> GarageTrainStories.Trilingual {
        let month = window.last / 100, day = window.last % 100
        let english = "Three small things until \(day) \(month == 1 ? "January" : month == 2 ? "February" : "March"), no hurry."
        let chinese = "\(month) 月 \(day) 日前有三件小事，慢慢來。"
        let japanese = "\(month)月\(day)日まで、小さなお願いが3つ。ごゆっくり。"
        switch LunarNewYearVoice(map: map) {
        case .homecoming:
            return .init(
                "Everyone is heading home for the New Year. " + english, "大家要回家過年了。" + chinese, "みんなが里帰りする季節です。" + japanese
            )
        case .february:
            let isFebruary = calendar.component(.month, from: date) == 2
            let lanterns = LanternFestival.on(at: date, map: map, calendar: calendar) == .nagasaki2027
            return .init(
                (isFebruary ? "It is February, and still cold out. " : "It is still cold out. ") + english
                    + (lanterns ? " Nagasaki's streets are hung with lanterns these days. A good time for a walk." : ""),
                (isFebruary ? "二月了，外面還很冷。" : "外面還很冷。") + chinese + (lanterns ? "這些天長崎的街上掛滿了燈籠，出門走走也很好。" : ""),
                (isFebruary ? "2月になりました。" : "") + "まだ寒い日が続きます。" + japanese
                    + (lanterns ? "この時期、長崎の街はランタンでいっぱい。散歩にもいい季節です。" : "")
            )
        }
    }

    /// Its word with `left` missions to go on `map`: none while nothing is
    /// done yet, the thanks at 0.
    public static func word(missionsLeft left: Int, map: Map3DScenicMapID?) -> GarageTrainStories.Trilingual? {
        switch (LunarNewYearVoice(map: map), left) {
        case (.homecoming, 2): .init(
            "More people are carrying New Year shopping through the stations. Two small things left, whenever you like.",
            "車站裡提著年貨的人變多了。還有兩件小事，想做再做。",
            "駅には正月の買い物袋を持った人が増えてきました。残りは2つ。気が向いたときにどうぞ。"
        )
        case (.homecoming, 1): .init(
            "Just one small thing left. No rush, there are a few days after New Year too.",
            "只剩一件小事了，不急，過完年也還有幾天。",
            "残りはひとつだけ。急がなくて大丈夫、お正月のあとも少しあります。"
        )
        case (.homecoming, 0): .init(
            "All three done. Thank you for getting everyone home safely. On the night of the Lantern Festival, look up at the lights.",
            "三件都做完了，謝謝你把大家平安送回家。元宵那晚，記得抬頭看看燈。",
            "3つとも完了です。みんなを無事に家まで送ってくれて、ありがとう。元宵の夜は、灯りを見上げてみてください。"
        )
        case (.february, 2): .init(
            "The wind on the platforms is still cold. Two small things left, whenever you like.",
            "月台上的風還是很冷。還有兩件小事，想做再做。",
            "ホームの風はまだ冷たいですね。残りは2つ。気が向いたときにどうぞ。"
        )
        case (.february, 1): .init(
            "Just one small thing left. No rush.", "只剩一件小事了，不急。", "残りはひとつだけ。急がなくて大丈夫です。"
        )
        case (.february, 0): .init(
            "All three done. Thank you. However cold it gets, the trains still come on time.",
            "三件都做完了，謝謝你。天氣再冷，車還是準時來。",
            "3つとも完了です。ありがとう。どんなに寒くても、列車は時間どおりに来ます。"
        )
        default: nil
        }
    }
}
