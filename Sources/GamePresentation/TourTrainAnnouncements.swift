import GameCore

// Decision 2584: the welcome a sightseeing or night train shows as it
// leaves its first station. It is words on the screen only: the recorded
// announcement (``CabAnnouncer``, decisions 1228 and 2297) has no recording
// of these sentences, and the system's voice beside a recorded "next stop"
// would break it in two, so what is heard stays as it was. Nothing here
// changes the world and nothing is saved.
//
// The Android twin (`TourTrainAnnouncements.kt`) reads this file in its
// tests: keep one case, one greeting and one departure to a line or block.

/// The trains with a welcome of their own.
public enum TourTrain: String, CaseIterable, Hashable, Sendable {
    case blueTrain
    case haiFeng
    case shanLan
    case asoBoy
    case finlandNight

    /// The welcome, in the game's three languages.
    public var greeting: GarageTrainStories.Trilingual {
        switch self {
        case .blueTrain:
            GarageTrainStories.Trilingual(
                "Welcome aboard the Blue Train. The windows open, so enjoy the sea breeze.",
                "歡迎搭乘藍皮解憂號。這列車的車窗可以打開，海風來了，請坐穩。",
                "藍皮解憂号へようこそ。この列車は窓が開きます。潮風をお楽しみください。"
            )
        case .haiFeng:
            GarageTrainStories.Trilingual(
                "Welcome aboard the Sea Breeze. Take in the coast through the wide windows.",
                "歡迎搭乘海風號。接下來的海岸，請從大片車窗慢慢看。",
                "海風号へようこそ。この先の海岸を、大きな窓からごゆっくりご覧ください。"
            )
        case .shanLan:
            GarageTrainStories.Trilingual(
                "Welcome aboard the Mountain Mist. Mountains line both sides of the valley.",
                "歡迎搭乘山嵐號。沿著花東縱谷，兩側都是山。",
                "山嵐号へようこそ。花東縦谷を走ります。左右に山並みが続きます。"
            )
        case .asoBoy:
            GarageTrainStories.Trilingual(
                "Welcome aboard the Aso Boy. The mountains of Aso lie ahead.",
                "歡迎搭乘阿蘇男孩號。前方就是阿蘇的山。",
                "あそぼーい！へようこそ。この先、阿蘇の山々が見えてきます。"
            )
        case .finlandNight:
            GarageTrainStories.Trilingual(
                "Welcome aboard the night train. We wish you a good night.",
                "歡迎搭乘夜車。祝您一夜好眠。",
                "夜行列車へようこそ。どうぞごゆっくりお休みください。"
            )
        }
    }

    public func greeting(in language: DisplayLanguage) -> String {
        greeting.text(in: language)
    }

    /// The sets (``Map3DTrainSet/key``) drawn as each.
    static let bySetKey: [String: TourTrain] = [
        "BLUE": .blueTrain,
        "HAIFENG": .haiFeng,
        "SHANLAN": .shanLan,
        "kyushuAsoboy": .asoBoy,
        "finlandNight": .finlandNight,
        "finlandNightSr3": .finlandNight,
    ]
}

/// Which train has a welcome, and when it is shown.
public enum TourTrainAnnouncements {
    /// How long the welcome stays on the screen, in real seconds.
    public static let captionSeconds: Double = 8
    /// How far from its listed time, in seconds, a departure of
    /// ``departures`` may be and still be that run.
    public static let departureToleranceSeconds: Int64 = 300

    /// A run known by its timetable: the station it starts from, the next
    /// one it calls at and its departure's second of the day.
    public struct Departure: Hashable, Sendable {
        public let tour: TourTrain
        public let from: String
        public let next: String
        public let second: Int64

        init(_ tour: TourTrain, _ from: String, _ next: String, _ second: Int64) {
            self.tour = tour
            self.from = from
            self.next = next
            self.second = second
        }
    }

    /// The ASO BOY! and the evening night trains of the bundled timetables
    /// (`metro_runs.json`). A bought line's trains take any run of the day,
    /// so the run says which train it is. The night trains that arrive in
    /// the north in the morning are left out: theirs is no "good night".
    public static let departures: [Departure] = [
        Departure(.asoBoy, "熊本", "新水前寺", 35_820),
        Departure(.asoBoy, "宮地", "阿蘇", 43_320),
        Departure(.finlandNight, "凱米耶爾維", "米西", 68_400),
        Departure(.finlandNight, "羅瓦涅米", "穆羅拉", 60_360),
        Departure(.finlandNight, "羅瓦涅米", "穆羅拉", 64_320),
        Departure(.finlandNight, "羅瓦涅米", "穆羅拉", 75_600),
    ]

    /// Whether `second` of the day is late enough to wish a good night:
    /// from 16:00 until 04:00.
    static func isNight(_ second: Int64) -> Bool {
        let second = secondOfDay(second)
        return second >= 57_600 || second < 14_400
    }

    static func secondOfDay(_ second: Int64) -> Int64 {
        (second % 86_400 + 86_400) % 86_400
    }

    /// The welcome of a train drawn as `setKey` that leaves its first
    /// station at `second` of the day.
    public static func tour(ofSet setKey: String, leavingAt second: Int64) -> TourTrain? {
        guard let tour = TourTrain.bySetKey[setKey] else { return nil }
        return tour == .finlandNight && !isNight(second) ? nil : tour
    }

    /// The run of ``departures`` that leaves `from` for `next` at `second`
    /// of the day.
    public static func tour(from: String, next: String, leavingAt second: Int64) -> TourTrain? {
        let second = secondOfDay(second)
        return departures.first { departure in
            departure.from == from && departure.next == next
                && abs(departure.second - second) <= departureToleranceSeconds
        }?.tour
    }

    /// The sightseeing train `train` is on its way to stop `stopIndex`, if
    /// that stop is the first after the one its trip starts from: by the
    /// appearance the player gave its line (`worn`), or by the line's own
    /// stock and its type, or by its run.
    static func tour(of train: Train, toStop stopIndex: Int, worn: String?, in world: GameWorld) -> TourTrain? {
        let departed = stopIndex - 1
        guard departed >= 0, train.timetable.indices.contains(stopIndex),
              train.trip(leaving: departed)?.lowerBound == departed else { return nil }
        let second = train.timetable[departed].departure.seconds
        if let worn { return tour(ofSet: worn, leavingAt: second) }
        let own = RealLineStock.setKeys(in: world)[train.id] ?? Map3DTrainSet.key(type: train.type, performance: train.performance)
        if let tour = tour(ofSet: own, leavingAt: second) { return tour }
        guard let from = world.station(id: train.timetable[departed].station)?.name,
              let next = world.station(id: train.timetable[stopIndex].station)?.name else { return nil }
        return tour(from: from, next: next, leavingAt: second)
    }
}

/// The welcome on the screen (``GameSession/tourTrainGreeting``).
public struct TourTrainGreeting: Hashable, Sendable {
    public let tour: TourTrain
    /// The trip it was shown for, so that no trip shows it twice.
    public let trip: Trip

    /// One trip of one train: its timetable's first departure, the lap and
    /// the stop it sets off for.
    public struct Trip: Hashable, Sendable {
        let train: TrainID
        let runStart: GameTime?
        let cycle: Int64
        let stopIndex: Int
    }

    public func text(in language: DisplayLanguage) -> String {
        tour.greeting(in: language)
    }
}

extension GameSession {
    /// Decision 2584: after `announcement` of `train`, its welcome: shown
    /// with the departure from a trip's first station at real time, taken
    /// away by any other announcement. Once a trip, also when the player
    /// stops following and comes back. A player who drives gets none.
    func updateTourTrainGreeting(after announcement: CabAnnouncement, of train: Train) {
        guard announcement.key.phase == .departure, manualDriveProgress == nil,
              !CabAnnouncerMode.isCompact(speed: world.clock.speed),
              let tour = TourTrainAnnouncements.tour(
                  of: train, toStop: announcement.key.stopIndex, worn: trainAppearanceSetKeys[train.id], in: world
              ) else {
            clearTourTrainGreeting()
            return
        }
        let trip = TourTrainGreeting.Trip(
            train: train.id, runStart: train.timetable.first?.departure,
            cycle: announcement.key.cycle, stopIndex: announcement.key.stopIndex
        )
        guard greetedTrips[train.id] != trip else { return }
        greetedTrips[train.id] = trip
        tourTrainGreeting = TourTrainGreeting(tour: tour, trip: trip)
    }

    /// Takes the welcome off the screen: its time is over, or the train is
    /// no longer heard.
    public func clearTourTrainGreeting() {
        if tourTrainGreeting != nil { tourTrainGreeting = nil }
    }
}
