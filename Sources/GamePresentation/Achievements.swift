import Foundation
import GameCore

// Achievements (ARCHITECTURE decision 181): 38 marks of what the player
// has done (39 since decision 509's town planning), kept on the device
// across games, checked each midnight. The
// list, its "how to get it" lines and its progress readings are the
// reference's (`Railway/site_archive_clean/index.html`: `ACHIEVEMENTS`,
// `ACH_TESTS`, `ACH_PROG`, `achContext`), which judged them by the rides the
// player followed; here they are judged by the state of the game, and the
// marks the reference had no game for (the challenges, the company's
// buildings, freight, the map) are this project's. Nothing here is game
// state: the record is a file beside the saves, like the challenge
// records, and GameCore is untouched.

/// What a world has, read once for every achievement's test (the
/// reference's `achContext`).
public struct AchievementFacts: Hashable, Sendable {
    public var figures: CompanyFigures
    /// Whether any day the accounts keep had freight delivered.
    public var hasDeliveredFreight = false
    /// The company's own buildings (decision 94).
    public var companyBuildings = 0
    /// The tiles of the map bought beyond the first (decision 160).
    public var tilesBought = 0
    /// Whether a D4 building stands within 800 m of an open station.
    public var towerByAStation = false
    /// Whether today is the day after the typhoon season (1 July to the
    /// end of October) and the company owes nothing: no loan, cash not
    /// below zero.
    public var typhoonSeasonOverDebtFree = false
    public var hasRingLine = false
    /// A line with trains whose service starts before 05:00.
    public var hasEarlyLine = false
    /// A line with trains that runs past midnight.
    public var hasOvernightLine = false
    /// A train of the High Speed Rail's performance or type.
    public var hasHighSpeedTrain = false
    /// The most passenger lines calling at one station.
    public var mostLinesAtAStation = 0
    /// The longest passenger line, station to station in straight lines,
    /// in metres.
    public var longestLineMetres: Int64 = 0
    /// The most calls of a passenger line.
    public var mostStopsOnALine = 0
    public var trains = 0
    /// The scenario completed with gold, if any, and the completed
    /// scenario's ID.
    public var completedGold = false
    public var completedScenario: String?
    /// Whether the world has attractions (decision 174's `tourism`).
    public var hasTourism = false
    /// The tourists the railway brought to an attraction yesterday, at the
    /// busiest one.
    public var touristsYesterday: Int64 = 0
    /// The most tourists of a year, this one or the last, at all the
    /// attractions together.
    public var touristsInAYear: Int64 = 0
    /// The highest souvenir shop level and attraction rating (hundredths
    /// of a star).
    public var bestSouvenirShop = 0
    public var bestStars = 0
    /// The company's businesses (decision 173): how many, of which kinds,
    /// and the best one's profit since it opened.
    public var subsidiaries = 0
    public var subsidiaryKinds = 0
    public var bestSubsidiaryProfit: Money = .zero
    /// Whether the world prices its trains by type (decision 180's
    /// `rollingStockEconomics`).
    public var hasRollingStockEconomics = false
    /// The kinds of train in the fleet (a train without a type is a
    /// standard one), the longest train's cars, and what the fleet cost
    /// (the rolling stock's asset records, cents).
    public var trainTypes = 0
    public var longestTrainCars = 0
    public var rollingStockCost: Money = .zero
    /// Decision 509: the cells the player zoned for a use that a city
    /// building of that use stands on.
    public var zonedCellsBuilt = 0
    /// Decision 751: the newest closed year, while it is still last
    /// year, graded A on every count (``YearEndAppraisal/isAllA``).
    public var yearEndAllA = false
    /// Decision 751: the closed years in a row, up to the newest, whose
    /// net profit after tax grew on the year before.
    public var profitGrowthYears = 0

    public init(figures: CompanyFigures = CompanyFigures()) {
        self.figures = figures
    }

    public init(world: GameWorld) {
        figures = CompanyFigures(world: world)
        let today = world.clock.now.seconds / GameTime.secondsPerDay
        hasDeliveredFreight = world.accounts.days.contains { $0.freightRevenue > .zero }
        companyBuildings = world.placedBuildings.count
        // Decision 969: the tiles given as a city's map grew are not bought.
        tilesBought = world.mapExpansion?.bought ?? 0
        typhoonSeasonOverDebtFree = GameCalendar.dayOfYear(today) == AchievementFacts.typhoonSeasonEnd
            && !world.lines.isEmpty && world.accounts.loan == .zero && world.economy.balance >= .zero
        let served = CompanyFigures.servedCells(in: world)
        towerByAStation = world.buildings.all.contains { building in
            building.density == .d4 && building.cells.contains { served.contains($0) }
        }
        var linesAt: [StationID: Int] = [:]
        for line in world.lines where !line.isFreight {
            let running = !line.trains.isEmpty || line.patterns.contains { !$0.trains.isEmpty }
            for stop in Set(line.stops) { linesAt[stop, default: 0] += 1 }
            mostStopsOnALine = max(mostStopsOnALine, line.stops.count)
            var points = line.stops.compactMap { world.station(id: $0)?.location }
            // A ring runs on from its last stop back to its first.
            if line.isRing, let first = points.first { points.append(first) }
            var length: Int64 = 0
            for (a, b) in zip(points, points.dropFirst()) {
                let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
                length += Int64((dx * dx + dy * dy).squareRoot())
            }
            longestLineMetres = max(longestLineMetres, length / WorldCoordinate.unitsPerMetre)
            guard running else { continue }
            if line.isRing { hasRingLine = true }
            switch line.window {
            case .allDay:
                hasEarlyLine = true
                hasOvernightLine = true
            case .hours(let open, let close):
                if open < 300 { hasEarlyLine = true }
                if close > 1440 { hasOvernightLine = true }
            }
        }
        mostLinesAtAStation = linesAt.values.max() ?? 0
        hasHighSpeedTrain = world.trains.contains { $0.performance == .highSpeed || $0.type?.isHighSpeed == true }
        trains = world.trains.count
        if let tourism = world.tourism, !tourism.attractions.isEmpty {
            let attractions = tourism.attractions
            hasTourism = true
            touristsYesterday = attractions.map(\.yesterday).max() ?? 0
            touristsInAYear = max(attractions.reduce(0) { $0 + $1.thisYear }, attractions.reduce(0) { $0 + $1.lastYear })
            bestSouvenirShop = attractions.map(\.souvenir).max() ?? 0
            bestStars = attractions.map { world.stars(of: $0) }.max() ?? 0
        }
        let businesses = world.placedBuildings.filter(\.kind.isSubsidiary)
        // Review J: the two marks name a department store, a hotel and an
        // amusement park, so a temple or a night market (decision 361 and
        // its sequel) counts towards neither.
        let named = businesses.filter { [.departmentStore, .hotel, .amusementPark].contains($0.kind) }
        subsidiaries = named.count
        subsidiaryKinds = Set(named.map(\.kind)).count
        bestSubsidiaryProfit = businesses.map(\.books.totalProfit).max() ?? .zero
        hasRollingStockEconomics = world.rollingStockEconomics
        trainTypes = Set(world.trains.map(\.type)).count
        longestTrainCars = world.trains.map(\.cars).max() ?? 0
        rollingStockCost = world.balanceSheet().rollingStock.cost
        zonedCellsBuilt = world.zones.cells.count { cell in
            guard let use = cell.zone.use else { return false }
            return world.zonedUseBuilt(row: cell.row, column: cell.column) == use
        }
        let years = world.accounts.years
        if let last = years.last, last.year == GameCalendar.year(ofDay: today) - 1,
           let appraisal = YearEndAppraisal(latestOf: world) {
            yearEndAllA = appraisal.isAllA
        }
        for (later, earlier) in zip(years.reversed(), years.reversed().dropFirst()) {
            guard later.year == earlier.year + 1, later.afterTaxProfit > earlier.afterTaxProfit else { break }
            profitGrowthYears += 1
        }
        if let state = world.scenario, case .completed(_, let rating)? = state.outcome {
            completedScenario = state.scenario.id
            completedGold = rating == .gold
        }
    }

    /// The day of the year after the typhoon season (days 180 to 299,
    /// ``Disruptions``): 28 October (29 in a leap year; decision 1107).
    static let typhoonSeasonEnd: Int64 = 300
}

/// One achievement (the reference's `ACHIEVEMENTS` entry with its
/// `ACH_TESTS` and `ACH_PROG`).
public struct Achievement: Identifiable, Hashable, Sendable {
    public let id: String
    let english: (title: String, detail: String, how: String)
    let chinese: (title: String, detail: String, how: String)
    /// How far the facts are towards it, `now` of `need`; `nil` for a mark
    /// that is had or not (the reference's `note` progress).
    let progress: @Sendable (AchievementFacts) -> (now: Int64, need: Int64)?
    let test: @Sendable (AchievementFacts) -> Bool

    /// Its badge in the asset catalog, the same picture as its Game Center
    /// achievement (decision 396): `Achievement-<id>`.
    public var imageName: String { "Achievement-\(id)" }

    public static func == (lhs: Achievement, rhs: Achievement) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    public func title(in language: DisplayLanguage) -> String {
        language.text(english.title, chinese.title)
    }

    /// What it asks (the reference's `desc`).
    public func detail(in language: DisplayLanguage) -> String {
        language.text(english.detail, chinese.detail)
    }

    /// How to get it (the reference's `how`).
    public func how(in language: DisplayLanguage) -> String {
        language.text(english.how, chinese.how)
    }

    /// Whether `facts` meet it. One the game does not list
    /// (``isListed(for:)``) is not met there: the rolling-stock marks need
    /// trains priced by type (decision 180), which a challenge or an old
    /// save does not price, though its trains still take cars and types.
    public func isMet(by facts: AchievementFacts) -> Bool {
        isListed(for: facts) && test(facts)
    }

    /// How far `facts` are towards it, or `nil` for a mark that is had or
    /// not.
    public func progress(of facts: AchievementFacts) -> (now: Int64, need: Int64)? {
        progress(facts).map { (min($0.now, $0.need), $0.need) }
    }

    /// "31,200 / 50,000", "12.4 / 50.0 km" for a length (metres).
    public func progressText(of facts: AchievementFacts) -> String? {
        guard let (now, need) = progress(of: facts) else { return nil }
        if id == "businessProfit" || id == "fleetInvestment" { return "\(Money(now).moneyText) / \(Money(need).moneyText)" }
        if id == "fiveStars" { return "\(now / 100).\(now % 100 / 10) / 5.0 ★" }
        guard isLength else { return "\(now.groupedText) / \(need.groupedText)" }
        func km(_ metres: Int64) -> String { WorldBounds.kilometresText(metres * WorldCoordinate.unitsPerMetre) }
        return "\(km(now)) / \(km(need)) km"
    }

    /// Whether its count is a length in metres.
    private var isLength: Bool {
        id.hasPrefix("track") || id == "longLine"
    }

    // MARK: - The list

    /// What a business must have made since it opened for "Paying Business".
    private static let businessProfit = Money(300_000_000)
    /// What the fleet must have cost for "Rolling Stock Investor".
    private static let fleetInvestment = Money(1_500_000_000)

    /// A mark reached when a count passes `need`.
    private static func count(
        _ id: String, need: Int64, _ english: (String, String, String), _ chinese: (String, String, String),
        _ value: @escaping @Sendable (AchievementFacts) -> Int64
    ) -> Achievement {
        Achievement(
            id: id, english: english, chinese: chinese, progress: { (value($0), need) }, test: { value($0) >= need }
        )
    }

    /// A mark that is had or not.
    private static func flag(
        _ id: String, _ english: (String, String, String), _ chinese: (String, String, String),
        _ test: @escaping @Sendable (AchievementFacts) -> Bool
    ) -> Achievement {
        Achievement(id: id, english: english, chinese: chinese, progress: { _ in nil }, test: test)
    }

    /// Whether it can only be had on a map with attractions (decision 174):
    /// a game without them does not list it.
    public var needsTourism: Bool {
        Self.tourismIDs.contains(id)
    }

    private static let tourismIDs: Set<String> = ["firstTourists", "tourists100k", "souvenirShop", "fiveStars"]

    /// Whether it can only be had where trains are priced by type
    /// (decision 180): a game without that does not list it.
    public var needsRollingStockEconomics: Bool {
        Self.rollingStockIDs.contains(id)
    }

    private static let rollingStockIDs: Set<String> = ["mixedFleet", "longTrain", "fleetInvestment"]

    /// Whether a game whose facts are `facts` lists it; every one is
    /// listed without a game (the start screen).
    public func isListed(for facts: AchievementFacts?) -> Bool {
        guard let facts else { return true }
        return (facts.hasTourism || !needsTourism) && (facts.hasRollingStockEconomics || !needsRollingStockEconomics)
    }

    /// The 41 achievements, in the order the list shows them.
    public static let all: [Achievement] = [
        // The reference's `first`, `rider5`, `rider15`: rides followed,
        // here riders in a day.
        count("firstFare", need: 1,
              ("First Fare", "Take a passenger's first fare", "Build two stations, a line between them and a train: the first rider pays."),
              ("第一筆票收", "收到第一位旅客的車資", "蓋兩座車站、一條路線和一列車，第一位乘客就會付錢。")) { $0.figures.bestDayRiders },
        count("riders1k", need: 1_000,
              ("Regulars", "1,000 riders in a day", "Stations in the middle of towns fill trains faster than ones at the edge."),
              ("月台常客", "單日旅客 1,000 人次", "車站蓋在城鎮中心，比蓋在邊緣更快坐滿。")) { $0.figures.bestDayRiders },
        count("riders10k", need: 10_000,
              ("Railway Soul", "10,000 riders in a day", "Join two towns: trips between towns are what fill a line."),
              ("鐵道魂", "單日旅客 10,000 人次", "把兩個城鎮連起來：城鎮之間的旅次才坐得滿。")) { $0.figures.bestDayRiders },
        count("riders100k", need: 100_000,
              ("Rush Hour", "100,000 riders in a day", "More trains at the peak and longer trains on the busy lines."),
              ("尖峰時刻", "單日旅客 100,000 人次", "尖峰多開車，忙的路線加長編組。")) { $0.figures.bestDayRiders },
        count("riders1m", need: 1_000_000,
              ("A Million a Day", "1,000,000 riders in a day", "A long-term goal: a network that reaches every town on a large map."),
              ("百萬運量", "單日旅客 1,000,000 人次", "長期目標：路網連到大地圖上的每一個城鎮。")) { $0.figures.bestDayRiders },
        // `km100` to `km5000`: kilometres ridden, here kilometres built.
        count("track10", need: 10_000,
              ("Ten Kilometres", "Build 10 km of track", "Each line's track counts, sidings and the second track too."),
              ("十公里", "路網長度 10 km", "每一條軌道都算，側線與複線也算。")) { $0.figures.trackMetres },
        count("track50", need: 50_000,
              ("Across the County", "Build 50 km of track", "Reach for the next town rather than doubling what you have."),
              ("跨越縣境", "路網長度 50 km", "往下一個城鎮延伸，比在原地加線快。")) { $0.figures.trackMetres },
        count("track200", need: 200_000,
              ("A Thousand Li", "Build 200 km of track", "About Taipei to Taichung: a trunk line between cities."),
              ("千里鐵道", "路網長度 200 km", "大約臺北到臺中的距離：一條城市之間的幹線。")) { $0.figures.trackMetres },
        count("track1000", need: 1_000_000,
              ("The Thousand-Kilometre Club", "Build 1,000 km of track", "A long-term goal; the whole of Taiwan or a large map bought tile by tile."),
              ("千公里俱樂部", "路網長度 1,000 km", "長期目標：全台灣地圖，或一塊一塊買大的地圖。")) { $0.figures.trackMetres },
        // `long300` and `stops50`: one long ride, one stopping train.
        count("longLine", need: 50_000,
              ("In One Go", "A line 50 km long, station to station", "Measured in straight lines from each station to the next."),
              ("一氣呵成", "一條 50 km 以上的路線（站間直線）", "從每一站到下一站的直線距離加起來。")) { $0.longestLineMetres },
        count("stoppingLine", need: 20,
              ("Every Station Is a View", "A line calling at 20 stations", "A stopping service that serves every town along the way."),
              ("站站是風景", "一條停靠 20 站以上的路線", "站站都停的路線，沿途城鎮都服務到。")) { Int64($0.mostStopsOnALine) },
        // `early` and `night`: a train's departure, here a line's hours.
        flag("earlyBird",
             ("Early Bird", "A line whose first train leaves before 05:00", "Open the line's hours earlier in its timetable."),
             ("早鳥", "一條 05:00 前就發出首班車的路線", "在路線的時刻表把營運時間提早。")) { $0.hasEarlyLine },
        flag("nightOwl",
             ("Night Owl", "A line that runs past midnight", "Close the line's hours after 24:00, or run it all day."),
             ("夜行者", "一條跨午夜營運的路線", "把路線的收班時間設在 24:00 以後，或整天營運。")) { $0.hasOvernightLine },
        // `loop`: round the island, here a ring line.
        flag("ringLine",
             ("Round and Round", "Run a ring line", "Make a line whose last station is its first and send trains round it."),
             ("繞圈圈", "第一條營運中的環狀線", "建一條頭尾相接的路線，並派車行駛。")) { $0.hasRingLine },
        // `day3`: three rides in a day, here three lines at a station.
        count("hub", need: 3,
              ("Interchange", "Three lines calling at one station", "Bring a second and a third line into your busiest station."),
              ("轉乘樞紐", "三條路線共用一站", "把第二、第三條路線接進最忙的車站。")) { Int64($0.mostLinesAtAStation) },
        // `tilting`: the tilting trains, here the High Speed Rail's.
        flag("highSpeed",
             ("Bullet Train", "Run a train of the High Speed Rail's performance", "Choose the High Speed Rail for a line on long, straight track."),
             ("子彈列車", "一列高鐵性能的列車", "在又長又直的軌道上，讓路線使用高鐵車種。")) { $0.hasHighSpeedTrain },
        // `stockAll`: the rolling stock collected, here the fleet.
        count("fleet20", need: 20,
              ("Fleet", "Own 20 trains", "Busy lines need more trains at the peak."),
              ("車隊成形", "擁有 20 列車", "忙的路線在尖峰需要更多列車。")) { Int64($0.trains) },
        // `stn25`, `stn100`: stations collected, here stations built.
        count("stations25", need: 25,
              ("Station Tour", "Build 25 stations", "Every station counts, each line's own and shared ones."),
              ("車站巡禮", "車站 25 座", "每一座車站都算。")) { Int64($0.figures.stations) },
        count("stations50", need: 50,
              ("Fifty Stations", "Build 50 stations", "A stop every kilometre or two in town, farther apart between towns."),
              ("五十站", "車站 50 座", "市區每一兩公里一站，城鎮之間站距拉長。")) { Int64($0.figures.stations) },
        count("stations100", need: 100,
              ("A Hundred Stations", "Build 100 stations", "A network that reaches every town."),
              ("百站達成", "車站 100 座", "路網連到每一個城鎮。")) { Int64($0.figures.stations) },
        // This project's own: what a company does.
        count("firstBuilding", need: 1,
              ("Developer", "Put up the company's first building", "Build an office or homes by a station: its rent comes every day."),
              ("建商起步", "第一棟公司建物", "在車站旁蓋辦公大樓或住宅，每天收租。")) { Int64($0.companyBuildings) },
        flag("firstFreight",
             ("First Tonne", "Deliver freight", "Run a freight line from a factory to a station that wants its goods."),
             ("第一噸貨", "第一次送達貨物", "開一條從工廠到需要貨物的車站的貨運路線。")) { $0.hasDeliveredFreight },
        // Decision 509: the zoning tool.
        count("cityPlanner", need: 10,
              ("Town Planner", "The town builds on 10 cells you zoned", "Build → Zoning: zone the empty land beside a growing station, and the town builds what you chose there first."),
              ("都市計畫", "城市在你劃的分區蓋起 10 格", "建設 →「分區」：在成長中的車站旁劃空地，城市會先在那裡蓋你選的用途。")) { Int64($0.zonedCellsBuilt) },
        count("firstTile", need: 1,
              ("New Ground", "Buy a tile of the map", "On a map bought tile by tile, a best day of riders unlocks the next tile."),
              ("開疆闢土", "買下第一格地圖", "分區購買的地圖上，最佳單日運量會解鎖下一塊。")) { Int64($0.tilesBought) },
        flag("tower",
             ("Station Tower", "A high-rise within 800 m of a station", "Well-served stations raise the buildings round them a density a night."),
             ("站前大樓", "車站 800 公尺內出現高樓", "服務好的車站，周圍的建物每晚會長高一級。")) { $0.towerByAStation },
        flag("typhoonSeason",
             ("Weathered the Storms", "End the typhoon season with no debt", "On 1 November, no loan and cash not below zero."),
             ("安然度颱", "颱風季結束時沒有負債", "11 月 1 日那天沒有借款，現金也不是負的。")) { $0.typhoonSeasonOverDebtFree },
        flag("challengeGold",
             ("Gold Medal", "Complete a challenge with gold", "Meet every goal within the gold days."),
             ("挑戰金牌", "以金牌完成一項挑戰", "在金牌天數內達成所有目標。")) { $0.completedGold },
        flag("pingxi",
             ("Pingxi Line", "Complete the Pingxi challenge", "Taiwan railway history: the Pingxi Line's coal and its lantern festival."),
             ("平溪線", "完成平溪線劇本", "台灣鐵道史：平溪線的運煤與天燈節。")) { $0.completedScenario == "history.pingxi" },
        flag("liuMingchuan",
             ("Liu Mingchuan's Railway", "Complete the Liu Mingchuan challenge", "Taiwan railway history: Keelung to Hsinchu, milestone by milestone."),
             ("劉銘傳鐵路", "完成劉銘傳劇本", "台灣鐵道史：基隆到新竹，一個里程碑一個里程碑。")) { $0.completedScenario == "history.liuMingchuan" },
        // Decision 174: the attractions, on maps that have them.
        count("firstTourists", need: 1,
              ("Day Trippers", "Bring tourists to an attraction", "Build a station within 800 m of an attraction and run a passenger line to it."),
              ("一日遊", "第一次把觀光客載到景點", "在景點 800 m 內蓋車站，並讓客運路線停靠。")) { $0.touristsYesterday },
        count("tourists100k", need: 100_000,
              ("Tourist Season", "100,000 tourists in a year", "Weekends and holidays bring the most; reach the attractions with more stars."),
              ("觀光旺季", "一年 100,000 位觀光客", "週末與連假人最多；先接星等高的景點。")) { $0.touristsInAYear },
        count("souvenirShop", need: Int64(Tourism.maximumSouvenirLevel),
              ("Local Specialties", "A souvenir shop at its highest level", "Invest in an attraction's souvenir shop from the attractions panel."),
              ("名產名店", "一間名產店升到最高級", "在觀光景點面板投資景點的名產店。")) { Int64($0.bestSouvenirShop) },
        count("fiveStars", need: 500,
              ("Five Stars", "An attraction rated five stars", "A 4.5-star attraction with its souvenir shop raised twice."),
              ("五星景點", "一處五星的景點", "4.5 星的景點把名產店升兩級。")) { Int64($0.bestStars) },
        // Decision 173: the company's businesses.
        count("firstSubsidiary", need: 1,
              ("In Business", "Open a department store, hotel or amusement park", "Its takings follow the riders of the stations within 800 m."),
              ("多角經營", "開第一間百貨公司、飯店或遊樂園", "營收跟著 800 m 內車站的旅客走。")) { Int64($0.subsidiaries) },
        count("allBusinesses", need: 3,
              ("Group", "Run a department store, a hotel and an amusement park", "One of each kind; hotels need an attraction or an intercity station nearby."),
              ("企業集團", "百貨公司、飯店、遊樂園各一間", "三種各一間；飯店要靠景點或城際車站的旅客。")) { Int64($0.subsidiaryKinds) },
        count("businessProfit", need: businessProfit.amount,
              ("Paying Business", "A business that has made \(businessProfit.wholeText) since it opened", "Build beside a busy station before the district grows."),
              ("生意興隆", "一間事業開業以來賺進 \(businessProfit.wholeText)", "趁地區還沒發展，在熱鬧的車站旁先蓋。")) { $0.bestSubsidiaryProfit.amount },
        // Decision 180: trains priced by type.
        count("mixedFleet", need: 3,
              ("Mixed Fleet", "Trains of three types", "Choose a type for each line: light rail for short hops, faster trains between towns."),
              ("車種齊全", "車隊有三種以上車種", "依路線選車種：短程用輕軌，城鎮之間用快的車。")) { Int64($0.trainTypes) },
        count("longTrain", need: 10,
              ("Long Train", "A train of 10 cars or more", "Add cars to the trains of a crowded line, or reform the whole line at once."),
              ("長編組", "一列 10 節以上的列車", "擁擠的路線加長編組，或整條線一起改編組。")) { Int64($0.longestTrainCars) },
        count("fleetInvestment", need: fleetInvestment.amount,
              ("Rolling Stock Investor", "Spend \(fleetInvestment.wholeText) on trains", "What the fleet cost, conversions included; selling a train takes it off."),
              ("車隊投資", "車隊的購置成本達 \(fleetInvestment.wholeText)", "列車與車廂的購置與改裝成本；賣掉的列車不算。")) { $0.rollingStockCost.amount },
        // Decision 751: the year-end appraisal.
        flag("yearEndAllA",
             ("Straight A's", "A on every count of a year-end appraisal", "Grow revenue and riders by a tenth on the year before, make a profit and keep debt under 30% of assets."),
             ("年終考核全 A", "年終考核每一項都是 A", "營收與運量比前一年多一成以上、有賺錢、負債不到資產的三成。")) { $0.yearEndAllA },
        count("profitGrowth3", need: 3,
              ("Three Good Years", "Net profit up three years in a row", "Each closed year's profit after tax above the year before's."),
              ("連三年淨利成長", "連續三年淨利成長", "每一年結算的稅後淨利都比前一年多。")) { Int64($0.profitGrowthYears) },
    ]

    public static func named(_ id: String) -> Achievement? {
        all.first { $0.id == id }
    }
}

/// The achievements the player has unlocked and when (decision 181): a
/// small JSON file beside the saves (`achievements.data`, beside
/// `challenge-records.data`), not a save. A file that cannot be read is
/// none unlocked; an ID no longer in the list is kept, not shown. A file
/// that could not be read is never written over: an unlock reads it again
/// first and adds to what it holds, leaves alone one it still cannot read
/// or one of a newer version (the unlock is kept until the app quits), and
/// moves a damaged one aside (`achievements.data.damaged`) before writing.
public struct AchievementRecords: Sendable {
    public let file: URL
    /// When each was unlocked, by ID.
    public private(set) var unlocked: [String: Date]

    public static let fileName = "achievements.data"

    private struct VersionHeader: Decodable {
        let version: Int
    }

    private struct Stored: Codable {
        var version: Int
        var unlocked: [String: Date]
    }

    private static let version = 1
    private static let lock = NSLock()

    public init(file: URL) {
        self.file = file
        unlocked = Self.lock.withLock {
            let decoder = JSONDecoder()
            guard let data = try? Data(contentsOf: file),
                  let header = try? decoder.decode(VersionHeader.self, from: data),
                  header.version >= 1,
                  header.version <= Self.version,
                  let stored = try? decoder.decode(Stored.self, from: data)
            else { return [:] }
            return stored.unlocked
        }
    }

    /// How many of the list are unlocked.
    public var count: Int {
        Achievement.all.count { unlocked[$0.id] != nil }
    }

    public func isUnlocked(_ achievement: Achievement) -> Bool {
        unlocked[achievement.id] != nil
    }

    /// Unlocks what `facts` meet that is not unlocked yet, writes the file
    /// and returns them, in the list's order.
    public mutating func unlock(meeting facts: AchievementFacts, at date: Date = Date(), only allowed: Set<String>? = nil) -> [Achievement] {
        let new = Achievement.all.filter { unlocked[$0.id] == nil && allowed?.contains($0.id) != false && $0.isMet(by: facts) }
        guard !new.isEmpty else { return [] }
        for achievement in new { unlocked[achievement.id] = date }
        save()
        return new
    }

    /// Writes the file, after adding what it holds now (its own date where
    /// both have one), so an unlock never writes over records that could
    /// not be read when the app started.
    private mutating func save() {
        Self.lock.withLock {
            let manager = FileManager.default
            if manager.fileExists(atPath: file.path) {
                guard let data = try? Data(contentsOf: file) else { return }
                let decoder = JSONDecoder()
                let header = try? decoder.decode(VersionHeader.self, from: data)
                if let header, header.version > Self.version { return }
                if let header, header.version >= 1, let stored = try? decoder.decode(Stored.self, from: data) {
                    unlocked.merge(stored.unlocked) { mine, theirs in min(mine, theirs) }
                } else {
                    let damaged = file.appendingPathExtension("damaged")
                    try? manager.removeItem(at: damaged)
                    guard (try? manager.moveItem(at: file, to: damaged)) != nil else { return }
                }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? encoder.encode(Stored(version: Self.version, unlocked: unlocked)).write(to: file, options: .atomic)
        }
    }
}

extension GameSession {
    /// Says that `achievements` were unlocked (decision 181): an item each
    /// in the news log, the status line and the coins.
    public func noteAchievements(_ achievements: [Achievement]) {
        guard let first = achievements.first else { return }
        for achievement in achievements {
            news.add(day: world.clock.now.seconds / GameTime.secondsPerDay, .achievement) { language in
                language.text(
                    "Achievement unlocked: \(achievement.title(in: language)) (\(achievement.detail(in: language)))",
                    "解鎖成就：\(achievement.title(in: language))（\(achievement.detail(in: language))）"
                )
            }
        }
        let more = achievements.count - 1
        isMessageKeptOutOfNews = true
        message = StatusMessage(kind: .success, text: more > 0
            ? language.text(
                "Achievement unlocked: \(first.title(in: language)) and \(more) more",
                "解鎖成就：\(first.title(in: language))等 \(achievements.count) 項"
            )
            : language.text("Achievement unlocked: \(first.title(in: language))", "解鎖成就：\(first.title(in: language))"))
        isMessageKeptOutOfNews = false
        playSound?(.income)
    }
}
