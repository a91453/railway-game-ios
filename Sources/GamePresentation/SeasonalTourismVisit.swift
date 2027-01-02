import GameCore

// Decision 2584: "View now" on the sights panel's seasonal specials
// (``SeasonalTourismCard``): follow the special's train if one is running,
// otherwise fly to the first of its stations on the map. Where a special
// cannot be seen the card says why, so the player does not look for
// something to build. Nothing here changes the world and nothing is saved.
//
// The Android twin (`SeasonalTourismVisit.kt`) reads this file in its
// tests: keep one route to a block and one place to a line.

/// Where a special can be seen on the real maps.
public struct SeasonalTourismRoute: Equatable, Sendable {
    public struct Place: Equatable, Sendable {
        public let latitude: Double
        public let longitude: Double

        init(_ latitude: Double, _ longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    /// The map it is on.
    public let map: RailDiscoveryRegion
    /// Where its stations are, in the order of
    /// ``SeasonalTourismSpecialSpec/stations`` (the maps' own
    /// `track_stations.geojson`).
    public let places: [Place]

    /// The route of each special on a map of the game. A special not here
    /// (Nagoya's, Arashiyama's and Yufuin's) has stations no map has yet.
    public static let routes: [String: SeasonalTourismRoute] = [
        "tw-pingxi-lantern-extras": SeasonalTourismRoute(map: .taiwan, places: [
            Place(25.108976, 121.80655),
            Place(25.041055, 121.7752),
            Place(25.025673, 121.740198),
            Place(25.023976, 121.723901),
        ]),
        "tw-shanlan-rice-waves": SeasonalTourismRoute(map: .taiwan, places: [
            Place(23.992667, 121.600862),
            Place(23.666401, 121.42098),
            Place(23.497744, 121.376599),
            Place(23.331557, 121.311564),
            Place(23.126317, 121.219434),
        ]),
        "tw-midsummer-formosa-steam": SeasonalTourismRoute(map: .taiwan, places: [
            Place(23.331557, 121.311564),
            Place(23.126317, 121.219434),
            Place(23.045617, 121.164506),
            Place(22.793468, 121.122361),
        ]),
        "tw-blue-train-south-link": SeasonalTourismRoute(map: .taiwan, places: [
            Place(22.368247, 120.595286),
            Place(22.365479, 120.900655),
            Place(22.531328, 120.9675),
            Place(22.618985, 121.004662),
            Place(22.793468, 121.122361),
        ]),
        "jp-aso-boy-highlands": SeasonalTourismRoute(map: .kyushu, places: [
            Place(32.789872, 130.688538),
            Place(32.877413, 130.865937),
            Place(32.937391, 131.080056),
        ]),
        "hk-mid-autumn-overnight": SeasonalTourismRoute(map: .hongKong, places: [
            Place(22.29718, 114.172169),
            Place(22.27932, 114.165338),
            Place(22.280087, 114.184014),
            Place(22.282231, 114.191849),
        ]),
        "fi-christmas-night-train": SeasonalTourismRoute(map: .rovaniemi, places: [
            Place(66.498014, 25.705335),
            Place(66.617959, 26.687584),
            Place(66.724271, 27.40377),
        ]),
    ]

    /// The trains that also run on other lines: one of these is the
    /// special's only where it calls at two of the special's stations.
    public static let sharedTrainKeys: Set<String> = ["dieselRailcar", "mtrUrbanLine"]
}

/// Whether a special can be seen now.
public enum SeasonalTourismVisit: String, CaseIterable, Hashable, Sendable {
    /// There is a train or a station to go to.
    case ready
    /// No map of the game has it yet.
    case notOpen
    /// It is on another map than the one being played.
    case otherMap
    /// It is on this map, but past the part that is open.
    case outsideMap

    /// The button's title.
    public static let buttonTitle = GarageTrainStories.Trilingual("View now", "現在去看", "今すぐ見に行く")

    /// Why the button is off; `nil` when it is on.
    public var note: GarageTrainStories.Trilingual? {
        switch self {
        case .ready: nil
        case .notOpen: GarageTrainStories.Trilingual("This route is not open yet", "這條路線還沒有開放", "この路線はまだ開放されていません")
        case .otherMap: GarageTrainStories.Trilingual("This route is on another map", "這條路線在另一張地圖上", "この路線は別のマップにあります")
        case .outsideMap: GarageTrainStories.Trilingual("This route is outside your map for now", "這條路線在目前的地圖範圍外", "この路線は今のマップの範囲外です")
        }
    }

    /// Where `spec` stands: not open when no map has its stations;
    /// otherwise ready with a train or a built station of its own, or on
    /// its own map with the place of a station within it.
    static func of(
        _ spec: SeasonalTourismSpecialSpec, hasTrain: Bool, hasStation: Bool, map: RailDiscoveryRegion?, hasPlace: Bool
    ) -> SeasonalTourismVisit {
        guard let route = SeasonalTourismRoute.routes[spec.id] else { return .notOpen }
        if hasTrain || hasStation { return .ready }
        guard route.map == map else { return .otherMap }
        return hasPlace ? .ready : .outsideMap
    }
}

extension GameSession {
    /// The train to follow for `spec`: one on the track drawn as the
    /// special's own, the one calling at most of its stations first, then
    /// the lowest number. `nil` when none runs.
    func seasonalTourismTrain(of spec: SeasonalTourismSpecialSpec, drawnAs keys: SeasonalTourismTrainKeys) -> TrainID? {
        guard SeasonalTourismRoute.routes[spec.id] != nil else { return nil }
        let isShared = SeasonalTourismRoute.sharedTrainKeys.contains(spec.trainKey)
        var best: (id: TrainID, calls: Int)?
        for train in world.trains where train.position != nil && !train.isDeadheading {
            guard keys.isTrain(train, ofSet: spec.trainKey, in: world) else { continue }
            // Its timetable's calls; before its first run, its line's.
            let line = train.timetable.isEmpty ? world.assignedLine(of: train.id).flatMap { world.line(id: $0) } : nil
            let names = Set(line?.stops ?? train.timetable.map(\.station)).compactMap { world.station(id: $0)?.name }
            let stations = SeasonalTourismSpecialEngine.stationKeys(names)
            let calls = spec.stations.count { $0.matches(normalizedKeys: stations) }
            if isShared, calls < 2 { continue }
            if let best, (best.calls, train.id.rawValue) >= (calls, best.id.rawValue) { continue }
            best = (train.id, calls)
        }
        return best?.id
    }

    /// The point of the map to fly to for `spec`: its first station the
    /// company has open, otherwise, on its own map, the first place of its
    /// stations within the map.
    func seasonalTourismPlace(of spec: SeasonalTourismSpecialSpec) -> (point: PlanPoint, isStation: Bool)? {
        guard let route = SeasonalTourismRoute.routes[spec.id] else { return nil }
        let open = world.stations.filter { !$0.isDepot && $0.operationMode != .closed }
        for stop in spec.stations {
            if let station = open.first(where: { stop.matches(normalizedKeys: [RealRailways.stationKey($0.name)]) }) {
                return (station.point, true)
            }
        }
        guard route.map == RailDiscoveryRegion.detect(for: world), let frame = RealWorldFrame(world: world) else { return nil }
        for place in route.places {
            let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            let point = PlanPoint(x: Int64(at.x.rounded()), y: Int64(at.y.rounded()))
            if world.bounds.contains(point) { return (point, false) }
        }
        return nil
    }

    /// How each special of `specs` can be seen now.
    func seasonalTourismVisits(of specs: [SeasonalTourismSpecialSpec]) -> [String: SeasonalTourismVisit] {
        let keys = SeasonalTourismTrainKeys(session: self)
        let map = RailDiscoveryRegion.detect(for: world)
        var visits: [String: SeasonalTourismVisit] = [:]
        for spec in specs {
            let place = seasonalTourismPlace(of: spec)
            visits[spec.id] = SeasonalTourismVisit.of(
                spec, hasTrain: place == nil && seasonalTourismTrain(of: spec, drawnAs: keys) != nil,
                hasStation: place?.isStation == true, map: map, hasPlace: place != nil
            )
        }
        return visits
    }

    /// Decision 2584: the card's "View now": follows the special's train if
    /// one runs, otherwise stops following and moves the map to its first
    /// station. Whether there was anything to go to.
    @discardableResult
    public func visitSeasonalSpecial(_ id: String) -> Bool {
        guard let spec = SeasonalTourismSpecialSpec.spec(id) else { return false }
        if let train = seasonalTourismTrain(of: spec, drawnAs: SeasonalTourismTrainKeys(session: self)) {
            followTrain(train)
            return true
        }
        guard let place = seasonalTourismPlace(of: spec) else {
            // The train it was ready for has gone: work the board out again.
            seasonalTourismBoardMemo = nil
            return false
        }
        stopFollowingTrain()
        lookAt(place.point)
        return true
    }
}

/// What the company's trains are drawn as, worked out once for all the
/// specials asked about.
@MainActor
struct SeasonalTourismTrainKeys {
    private let worn: [TrainID: String]
    private let own: [TrainID: String]

    init(session: GameSession) {
        worn = session.trainAppearanceSetKeys
        own = RealLineStock.setKeys(in: session.world)
    }

    /// Whether `train` is drawn as `key` now, or is on a night train's run
    /// for the night train.
    func isTrain(_ train: Train, ofSet key: String, in world: GameWorld) -> Bool {
        let name = worn[train.id] ?? own[train.id] ?? Map3DTrainSet.key(type: train.type, performance: train.performance)
        // A type's code stands for its set (`DR1000` for the railcar's).
        let drawn = Map3DTrainSet.set(forKey: name, count: train.cars)?.key ?? name
        if drawn == key { return true }
        guard key == Map3DFinlandSleeper.key else { return false }
        if drawn == Map3DFinlandSleeper.sr3Key { return true }
        guard worn[train.id] == nil, train.timetable.count > 1,
              let from = world.station(id: train.timetable[0].station)?.name,
              let next = world.station(id: train.timetable[1].station)?.name else { return false }
        return TourTrainAnnouncements.tour(from: from, next: next, leavingAt: train.timetable[0].departure.seconds) == .finlandNight
    }
}
