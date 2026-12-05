import GameCore

// Decision 400, 10i-5: the player's own bus routes. The bus tool draws a
// route from a station out along the roads, a stop at each tap, and shows
// what it would cost, how often its buses would come and how many riders
// its stops reach, worked out by running GameCore's own commands
// (`createBusRoute`, `setBusRouteStops`, `setBusRuns`, `setBusCount`,
// 10i-2) on a copy of the world. Nothing here is a game rule: GameCore
// finds the way along the roads and refuses what cannot run, and a refused
// route changes nothing. The map draws each route for the eye only:
// GameCore keeps each leg's metres, not its way. On a map with no base map
// the way runs along the road cells between the stops (``BusRoadPath``);
// decision 424: on a real-world map it runs along the base map's own roads
// (``BusRoadNetwork``), each stop put on the nearest road, and the legs'
// metres of that way go to GameCore as the legs it takes.
//
// The references have no editor for a company's own buses (geo-scene's
// `BusEngine.ts` moves real buses, the Taiwan rail site lists real stops):
// the taps, the last stop taken back and the ✓ beside it follow the map's
// own new-line draft (decision 100, `MapLineDraft`).

/// The bus route the bus tool draws (presentation state only): the station
/// it feeds, then its stops in the order the player tapped them, from the
/// station outwards. GameCore lists a route's stops the other way, the
/// farthest first and the station after the last (``coreStops``).
/// Decision 438: a city route feeds no station; its stops run in the order
/// tapped, from its first to its last, as GameCore lists them.
public struct BusRouteDraft: Hashable, Sendable {
    /// The station the route feeds, picked by the first tap.
    public var station: StationID?
    /// Whether it is a city route (decision 438), begun with a tap on a
    /// road away from a station.
    public var city = false
    /// The stops, nearest the station first; a city route's as tapped.
    public var stops: [CellPosition] = []
    /// Where each stop was put on its road (decision 424), as ``stops``:
    /// the cell's middle on a map with no base map.
    public var stopPoints: [PlanPoint] = []
    /// The metres of each leg of the way drawn along the roads, as
    /// ``coreStops`` (the farthest stop's leg first); `nil` on a map with no
    /// base map, where GameCore finds the legs along the road cells.
    public var legMetres: [Int64]?
    /// When its buses leave: every ``headwayChoices`` minutes for a new
    /// route; an edited route keeps its own until the player picks one.
    public var service: BusService = .every(minutes: BusRouteDraft.defaultHeadway)
    public var buses = BusRouteDraft.defaultBuses
    /// The bus vehicle tier operating this route.
    public var vehicle: BusVehicleKind = .standard
    /// The route whose stops it moves, or `nil` for a new route.
    public var route: BusRouteID?

    /// A new route's buses: one every 10 minutes, two buses (the
    /// balance's measured route, decision 400).
    public static let defaultHeadway: Int64 = 10
    public static let defaultBuses = 2
    /// The headways the tool and the route card offer, in minutes.
    public static let headwayChoices: [Int64] = [5, 10, 15, 20, 30, 60]

    public init() {}

    /// The stops as GameCore takes them: the farthest first, or a city
    /// route's as tapped.
    public var coreStops: [CellPosition] {
        city ? stops : stops.reversed()
    }

    /// ``stopPoints``, as ``coreStops``.
    var corePoints: [PlanPoint] {
        city ? pins : pins.reversed()
    }

    /// Whether a route is begun: its station picked, or a city route's
    /// first stop put down.
    public var isBegun: Bool {
        station != nil || city
    }

    /// Where the stops are on the plan, nearest the station first.
    var pins: [PlanPoint] {
        stopPoints.count == stops.count ? stopPoints : stops.map(\.middle)
    }

    /// Puts a stop at `point`, in `cell`, after the others.
    mutating func append(_ cell: CellPosition, at point: PlanPoint) {
        stopPoints = pins + [point]
        stops.append(cell)
    }

    /// Takes stop `index` away.
    mutating func remove(at index: Int) {
        stopPoints = pins
        stopPoints.remove(at: index)
        stops.remove(at: index)
    }

    /// The minutes between buses it sets, as a headway (peak headway for
    /// time-of-day schedules).
    public var headway: Int64 {
        switch service {
        case .every(let minutes): minutes
        case .runs: service.averageMinutes
        case .schedule(let peak, _, _): peak
        }
    }

    /// Time-of-day schedule mode of ``service``.
    public var schedulePreset: BusSchedulePreset {
        BusSchedulePreset.from(service)
    }
}

/// Time-of-day headway presets offered in the bus tool and route cards.
public enum BusSchedulePreset: String, CaseIterable, Hashable, Sendable {
    /// Same headway around the clock (`.every`).
    case allDay
    /// Peak headway in rush hours, 2× in off-peak, resting overnight (21:00–07:00).
    case daytimeOnly
    /// Peak headway in rush hours, 2× in off-peak, 3× (min 30 min) overnight.
    case peakOffPeakNight

    public static func from(_ service: BusService) -> BusSchedulePreset {
        switch service {
        case .every, .runs: .allDay
        case .schedule(_, _, nil): .daytimeOnly
        case .schedule(_, _, .some): .peakOffPeakNight
        }
    }

    public func makeService(peakMinutes: Int64) -> BusService {
        let peak = min(max(peakMinutes, 1), BusService.longestHeadway)
        switch self {
        case .allDay:
            return .every(minutes: peak)
        case .daytimeOnly:
            return .schedule(peak: peak, offPeak: min(60, peak * 2), low: nil)
        case .peakOffPeakNight:
            return .schedule(peak: peak, offPeak: min(60, peak * 2), low: min(60, max(30, peak * 3)))
        }
    }
}

extension BusService {
    /// The minutes between buses on average: the headway, the runs' average
    /// gap, or the daytime peak headway for a time-of-day schedule.
    var averageMinutes: Int64 {
        switch self {
        case .every(let minutes):
            return minutes
        case .runs(let minutes):
            guard minutes.count >= 2, let first = minutes.first, let last = minutes.last else { return GameTime.minutesPerDay }
            let gaps = Int64(minutes.count - 1)
            return ((last - first) * 2 + gaps) / (2 * gaps)
        case .schedule(let peak, _, _):
            return peak
        }
    }
}

/// What the drawn route would be, as GameCore makes it on a copy of the
/// world.
public struct BusRoutePreview: Hashable, Sendable {
    /// What opening it (or the stops and buses it adds) costs.
    public let price: Money
    /// The road's metres from the farthest stop to the station; 0 when
    /// GameCore refused it.
    public let metres: Int64
    /// The minutes between buses its buses keep, or `nil` with none or
    /// when refused.
    public let headway: Int64?
    /// The buses it runs each way a day.
    public let departures: Int64
    /// What its buses cost a day to run.
    public let dailyCost: Money
    /// The trips a day its stops reach, at most: some take the bus, some
    /// a scooter (``BusRoute/riderShare``).
    public let riders: Int64
    /// The minutes from door to station, on average.
    public let minutes: Int64
    /// Decision 438: a city route's trips a day between its own stops, and
    /// their minutes door to door, on average.
    public var localTrips: Int64 = 0
    public var localMinutes: Int64 = 0
    /// The station a city route's riders change to the trains at, by name.
    public var transfer: String?
    /// Why it cannot open, as the player reads it; `nil` when it can.
    public let problem: String?
    /// The stop and the next (or the station) no road joins, when GameCore
    /// said so: two points, or none.
    public let brokenLeg: [PlanPoint]
    /// Whether it changes nothing (an edited route as it was).
    public let isUnchanged: Bool

    public var canOpen: Bool {
        problem == nil && !isUnchanged
    }

    /// `draft` run on a copy of `world` (``GameWorld/pricingCopy()``),
    /// whose price is its cash before less after; refused there, or more
    /// than the company has, its problem says why. `nil` before a station
    /// and a stop are picked, or a city route's two stops.
    ///
    /// Decision 424: `brokenLeg` is the leg (as GameCore counts them) the
    /// way drawn along the base map's roads could not join; it cannot open.
    public static func make(_ draft: BusRouteDraft, in world: GameWorld, language: DisplayLanguage, brokenLeg: Int? = nil) -> BusRoutePreview? {
        guard draft.isBegun, draft.stops.count >= (draft.city ? 2 : 1) else { return nil }
        func ends(of leg: Int) -> [PlanPoint] {
            let location = draft.station.flatMap { world.station(id: $0)?.location }
            guard draft.city || location != nil else { return [] }
            let ends = draft.corePoints + (location.map { [$0] } ?? [])
            return leg + 1 < ends.count ? [ends[leg], ends[leg + 1]] : []
        }
        if let leg = brokenLeg {
            let toStation = !draft.city && leg == draft.stops.count - 1
            return BusRoutePreview(
                price: .zero, metres: 0, headway: nil, departures: 0, dailyCost: .zero, riders: 0, minutes: 0,
                problem: toStation
                    ? language.text("No road a bus can take joins this stop to the station.", "這個站牌到車站之間沒有公車能走的路。")
                    : language.text("No road a bus can take joins these two stops.", "這兩個站牌之間沒有公車能走的路。"),
                brokenLeg: ends(of: leg), isUnchanged: false
            )
        }
        var copy = world.pricingCopy()
        let before = copy.economy.balance
        let id: BusRouteID
        do throws(GameError) {
            id = try BusRouteEdits.run(draft, on: &copy)
        } catch {
            var broken: [PlanPoint] = []
            if case .busStopsNotConnected(let leg) = error { broken = ends(of: leg) }
            return BusRoutePreview(price: .zero, metres: 0, headway: nil, departures: 0, dailyCost: .zero, riders: 0, minutes: 0,
                                   problem: error.playerMessage(in: language), brokenLeg: broken, isUnchanged: false)
        }
        let price = before - copy.economy.balance
        let route = copy.busRoute(id: id)
        var problem: String?
        if world.accounts.mode == .management, price > .zero, !world.economy.canAfford(price) {
            problem = GameError.insufficientFunds(required: price, available: world.economy.balance).playerMessage(in: language)
        }
        let unchanged = draft.route.flatMap { world.busRoute(id: $0) }.map {
            $0.stops == draft.coreStops && $0.service == draft.service && $0.buses == draft.buses && $0.vehicle == draft.vehicle
        } ?? false
        var preview = BusRoutePreview(
            price: price, metres: route?.metres ?? 0, headway: route?.headway, departures: route?.dailyDepartures ?? 0,
            dailyCost: route?.dailyCost ?? .zero, riders: route?.feederTrips ?? 0, minutes: route?.feederMinutes ?? 0,
            problem: problem, brokenLeg: [], isUnchanged: unchanged
        )
        preview.localTrips = route?.localTrips ?? 0
        preview.localMinutes = route?.localMinutes ?? 0
        preview.transfer = route?.transfer.flatMap { copy.station(id: $0.station)?.name }
        return preview
    }

    /// The minutes a bus takes to run `metres` at `vehicle`'s speed
    /// (``BusVehicleKind/metresPerHour``), rounded, as GameCore counts a ride.
    static func rideMinutes(metres: Int64, vehicle: BusVehicleKind = .standard) -> Int64 {
        let speed = vehicle.metresPerHour
        return (metres * 60 + speed / 2) / speed
    }

    /// The figures the bus tool shows, a line each: the stops, length and
    /// minutes of the whole route (decision 424, C2), the buses, the
    /// riders, the running cost.
    public func lines(for draft: BusRouteDraft, in language: DisplayLanguage) -> [String] {
        guard metres > 0 else { return [] }
        // The legs the way drawn gave GameCore, else the route's metres
        // (the same total).
        let wholeRoute = Self.rideMinutes(metres: draft.legMetres.map { $0.reduce(0, +) } ?? metres, vehicle: draft.vehicle)
        var lines = [language.text(
            "\(BusRouteText.stops(draft.stops.count)) · \(BusRouteText.distance(metres, in: language)) · about \(wholeRoute) min",
            "\(draft.stops.count) 個站牌 · \(BusRouteText.distance(metres, in: language)) · 約 \(wholeRoute) 分"
        )]
        if let headway {
            let vehicleLabel = BusRouteText.vehicleName(draft.vehicle, in: language)
            var service = language.text(
                "A bus every \(headway) min · \(BusRouteText.buses(draft.buses)) (\(vehicleLabel), \(draft.vehicle.capacity) pax)",
                "每 \(headway) 分一班 · \(draft.buses) 輛\(vehicleLabel)（\(draft.vehicle.capacity) 人）"
            )
            if headway > draft.headway {
                service += language.text(" (too few buses for every \(draft.headway) min)", "（車不夠每 \(draft.headway) 分一班）")
            }
            lines.append(service)
        } else {
            lines.append(language.text("No buses: the route does not run.", "沒有車：路線不會開。"))
        }
        if let transfer {
            // Decision 438: a city route that meets a station.
            lines.append(language.text("Riders can change to the trains at \(transfer).", "在\(transfer)站可以轉乘。"))
        }
        if riders > 0 {
            lines.append(language.text(
                "Its stops reach up to \(riders.groupedText) trips a day, about \(minutes) min door to station",
                "站牌一帶每天最多 \(riders.groupedText) 人次，門口到車站約 \(minutes) 分"
            ))
        }
        if localTrips > 0 {
            lines.append(language.text(
                "About \(localTrips.groupedText) trips a day between its stops, about \(localMinutes) min door to door",
                "站牌之間每天約 \(localTrips.groupedText) 人次，門口到門口約 \(localMinutes) 分"
            ))
        }
        if riders == 0, localTrips == 0, headway != nil, draft.city {
            lines.append(language.text("Few people ride between its stops.", "站牌之間搭的人很少。"))
        } else if riders == 0, localTrips == 0, headway != nil {
            lines.append(language.text(
                "Few people live beyond walking distance of a station along it.",
                "沿線走路到不了車站的地方人很少。"
            ))
        }
        lines.append(language.text("Running cost \(dailyCost.moneyText) a day", "營運成本每天 \(dailyCost.moneyText)"))
        return lines
    }
}

/// The bus edits GameCore runs, shared by the commands (``PlayerCommand/Edit``)
/// and the bus tool's preview, so both make the same route.
enum BusRouteEdits {
    /// Opens `draft` as a new route, or moves the stops of the route it
    /// edits and sets its buses: returns the route.
    static func run(_ draft: BusRouteDraft, on world: inout GameWorld) throws(GameError) -> BusRouteID {
        guard draft.isBegun else { throw .invalidBusRoute }
        if let id = draft.route {
            try revise(id, stops: draft.coreStops, legMetres: draft.legMetres, service: draft.service, buses: draft.buses, vehicle: draft.vehicle, on: &world)
            return id
        }
        // Decision 438: a city route, to no station.
        return try world.createBusRoute(
            to: draft.city ? nil : draft.station, stops: draft.coreStops, legMetres: draft.legMetres, service: draft.service, buses: draft.buses, vehicle: draft.vehicle
        ).id
    }

    /// Route `id` with `stops`, `service`, `buses` and optional `vehicle`, all or none.
    /// Its legs are `legMetres` when the stops change (decision 424), else they are kept as they were.
    static func revise(_ id: BusRouteID, stops: [CellPosition], legMetres: [Int64]? = nil, service: BusService, buses: Int,
                       vehicle: BusVehicleKind? = nil, on world: inout GameWorld) throws(GameError) {
        var copy = world
        if copy.busRoute(id: id)?.stops != stops { try copy.setBusRouteStops(id, stops: stops, legMetres: legMetres) }
        try copy.setBusRuns(id, to: service)
        if let vehicle, copy.busRoute(id: id)?.vehicle != vehicle { try copy.setBusVehicle(id, to: vehicle) }
        try copy.setBusCount(id, to: buses)
        world = copy
    }
}

extension CellPosition {
    /// The middle of the land cell, on the plan.
    public var middle: PlanPoint {
        PlanPoint(x: Int64(column) * Land.cellLength + Land.cellLength / 2, y: Int64(row) * Land.cellLength + Land.cellLength / 2)
    }

    /// The land cell `point` lies in.
    public init(containing point: PlanPoint) {
        self.init(row: Int(point.y / Land.cellLength), column: Int(point.x / Land.cellLength))
    }
}

/// The way along the road cells between two cells, for drawing a bus
/// route: the same search as GameCore's ``GameWorld/busRoadMetres(from:to:)``
/// (eight neighbours, 64 m straight, 90 m corner to corner, the nearest
/// first, then by row and column), keeping the cells it went through.
public enum BusRoadPath {
    /// The most cells searched, as GameCore's.
    static let searchLimit = 65_536

    /// The cells from `start` to `end`, both included, or `nil` when no
    /// road joins them.
    public static func cells(from start: CellPosition, to end: CellPosition, roads: Set<CellPosition>) -> [CellPosition]? {
        guard roads.contains(start), roads.contains(end) else { return nil }
        guard start != end else { return [start] }
        var best: [CellPosition: Int64] = [start: 0]
        var parent: [CellPosition: CellPosition] = [:]
        var heap = Heap()
        heap.push((0, start))
        var settled = 0
        while let (metres, cell) = heap.pop() {
            guard metres == best[cell] else { continue }
            if cell == end {
                var path = [end]
                while let previous = parent[path[path.count - 1]] { path.append(previous) }
                return path.reversed()
            }
            settled += 1
            guard settled <= searchLimit else { return nil }
            for dr in -1...1 {
                for dc in -1...1 where dr != 0 || dc != 0 {
                    let next = CellPosition(row: cell.row + dr, column: cell.column + dc)
                    guard roads.contains(next) else { continue }
                    let way = metres + (dr != 0 && dc != 0 ? RoadGrid.diagonalMetres : RoadGrid.straightMetres)
                    if best[next].map({ way < $0 }) ?? true {
                        best[next] = way
                        parent[next] = cell
                        heap.push((way, next))
                    }
                }
            }
        }
        return nil
    }

    /// The line a route is drawn along: from its first stop through each
    /// stop to `station`, or to its last stop with none (a city route,
    /// decision 438), along the roads, a straight line where none joins
    /// two of them.
    public static func points(stops: [CellPosition], station: PlanPoint?, roads: Set<CellPosition>) -> [PlanPoint] {
        let ends = stops + (station.map { [CellPosition(containing: $0)] } ?? [])
        var points: [PlanPoint] = []
        for (from, to) in zip(ends, ends.dropFirst()) {
            let cells = Self.cells(from: from, to: to, roads: roads) ?? [from, to]
            points += (points.isEmpty ? cells : Array(cells.dropFirst())).map(\.middle)
        }
        if points.isEmpty, let only = stops.first { points = [only.middle] }
        if let station { points.append(station) }
        return points
    }

    /// Whether the road cells join each stop to the next, and the last to
    /// `station` when there is one.
    static func joins(stops: [CellPosition], station: PlanPoint?, roads: Set<CellPosition>) -> Bool {
        let ends = stops + (station.map { [CellPosition(containing: $0)] } ?? [])
        return zip(ends, ends.dropFirst()).allSatisfy { cells(from: $0, to: $1, roads: roads) != nil }
    }

    /// A binary heap of (metres, cell), the least first, then by row and
    /// column.
    private struct Heap {
        private var items: [(Int64, CellPosition)] = []

        private static func before(_ a: (Int64, CellPosition), _ b: (Int64, CellPosition)) -> Bool {
            a.0 != b.0 ? a.0 < b.0 : a.1 < b.1
        }

        mutating func push(_ item: (Int64, CellPosition)) {
            items.append(item)
            var child = items.count - 1
            while child > 0 {
                let up = (child - 1) / 2
                guard Self.before(items[child], items[up]) else { break }
                items.swapAt(child, up)
                child = up
            }
        }

        mutating func pop() -> (Int64, CellPosition)? {
            guard !items.isEmpty else { return nil }
            items.swapAt(0, items.count - 1)
            let top = items.removeLast()
            var parent = 0
            while true {
                let left = parent * 2 + 1, right = left + 1
                var least = parent
                if left < items.count, Self.before(items[left], items[least]) { least = left }
                if right < items.count, Self.before(items[right], items[least]) { least = right }
                guard least != parent else { break }
                items.swapAt(parent, least)
                parent = least
            }
            return top
        }
    }
}

/// What a name on the map was worked out for: the stop's place, the station
/// of its route (the real stops round it) and the language.
struct BusStopNameKey: Hashable {
    let pin: PlanPoint
    let station: PlanPoint
    let language: DisplayLanguage
}

/// A saved route's way on the map, kept for the stops and station it was
/// worked out for.
struct BusPathMemo {
    let stops: [CellPosition]
    /// The station, or `nil` for a city route.
    let station: PlanPoint?
    /// Whether it follows the base map's roads (else the road cells).
    let onRoads: Bool
    /// The player's roads it was found over (``BusRoads/ownVersion``).
    var ownRoads = 0
    let points: [PlanPoint]
    /// Where the stops lie on the way.
    let pins: [PlanPoint]
    /// The ends of the first leg no bus road joins (decision 474), or none.
    var broken: [PlanPoint] = []
}

/// The reads started off the main actor for the station the bus tool was
/// last given (``GameSession/readBusesAhead(for:)``).
struct BusReadAhead {
    let station: PlanPoint
    /// Which read it is, so that one a later read or a new map replaced
    /// finds out when it is done.
    let serial: Int
    let task: Task<Void, Never>
}

extension GameSession {
    /// The base map's bus roads (decision 424) of a real-world map with a
    /// base map and roads; `nil` on any other, whose buses go along the road
    /// cells. Decision 438: `nil` too where no loaded base map covers the
    /// world (a map outside Taiwan and all loaded overseas packs, whose roads
    /// are all the player's own).
    public var busRoads: BusRoads? {
        guard let baseMap, let grid = world.roads, let frame = RealWorldFrame(world: world) else { return nil }
        let roads: BusRoads?
        if let known = busRoadsMemo, known.frame == frame {
            roads = known.roads
        } else {
            roads = RoadsOffer.baseMapHasRoads(for: world, in: baseMap) ? BusRoads(tiles: baseMap, frame: frame) : nil
            busRoadsMemo = (frame, roads)
        }
        // Decision 476's sequel: the player's own roads are bus roads too.
        roads?.useOwnRoads(grid.built)
        return roads
    }
}

/// The player's bus routes on the 2D map (docs/MAP_LAYERS.md 24.8), and
/// the one the bus tool draws.
public struct BusMapOverlay: Hashable, Sendable {
    public struct Route: Hashable, Sendable {
        public let id: BusRouteID
        /// The line whose colour it takes: the first line calling at its
        /// station, or none (a city route's, decision 438: the ink's navy).
        public let line: LineID?
        public let color: LineColor?
        /// Its way, the farthest stop first and the station last; a city
        /// route's from its first stop to its last.
        public let points: [PlanPoint]
        public let stops: [PlanPoint]
        /// Whether it runs: a route of no bus is drawn faint.
        public let runs: Bool
        /// The number and name of each stop, as ``stops``.
        public let labels: [BusStopLabel]
        /// Decision 474: two stops (or the last and the station) no bus road
        /// joins any more, drawn as a broken line; the way is drawn from
        /// there on. Empty when every leg has a road.
        public var broken: [PlanPoint] = []

        /// The round arrows on its way, pointing at the station, `spacing`
        /// metres apart (``BusArrows/spacing(pointsPerMetre:)``).
        public func arrows(every spacing: Double) -> [BusArrow] {
            BusArrows.arrows(along: points, every: spacing)
        }
    }

    /// The route the bus tool draws, over the others.
    public struct Draft: Hashable, Sendable {
        /// Its way along the roads, from the station out.
        public let points: [PlanPoint]
        public let stops: [PlanPoint]
        /// The station it feeds; `nil` for a city route (decision 438).
        public let station: PlanPoint?
        /// Two ends no road joins, drawn as a broken line.
        public let broken: [PlanPoint]
        public let isBuildable: Bool
        /// The number and name of each stop, as ``stops``.
        public let labels: [BusStopLabel]

        /// The round arrows on its way, pointing at the station (the line
        /// is listed from the station out, so they point back along it).
        public func arrows(every spacing: Double) -> [BusArrow] {
            BusArrows.arrows(along: points.reversed(), every: spacing)
        }
    }

    public var routes: [Route] = []
    public var draft: Draft?
    /// Whether the stops are drawn as numbered pins with their names: while
    /// the bus tool is open.
    public var showsLabels = false
    /// The real bus stops round the drawn route's station, to be drawn faint
    /// and tapped; `nil` outside the bus tool and before a station.
    public var realStops: RealBusStops?

    public init(routes: [Route] = [], draft: Draft? = nil) {
        self.routes = routes
        self.draft = draft
    }
}

/// The words for buses.
public enum BusRouteText {
    /// "640 m" or "1.8 km".
    public static func distance(_ metres: Int64, in language: DisplayLanguage) -> String {
        guard metres >= 1_000 else { return language.text("\(metres) m", "\(metres) 公尺") }
        let tenths = (metres + 50) / 100
        return language.text("\(tenths / 10).\(tenths % 10) km", "\(tenths / 10).\(tenths % 10) 公里")
    }

    /// "1 stop", "3 stops".
    static func stops(_ count: Int) -> String {
        count == 1 ? "1 stop" : "\(count) stops"
    }

    /// "1 bus", "3 buses".
    static func buses(_ count: Int) -> String {
        count == 1 ? "1 bus" : "\(count) buses"
    }

    /// A route's name: "Feeder bus 3", or a city route's "City bus 3"
    /// (decision 438).
    public static func name(_ id: BusRouteID, city: Bool = false, in language: DisplayLanguage) -> String {
        city
            ? language.text("City bus \(id.rawValue)", "市區公車 \(id.rawValue) 號")
            : language.text("Feeder bus \(id.rawValue)", "接駁公車 \(id.rawValue) 號")
    }

    /// Localized name of a bus vehicle tier.
    public static func vehicleName(_ vehicle: BusVehicleKind, in language: DisplayLanguage) -> String {
        switch vehicle {
        case .minibus: language.text("Minibus", "小巴")
        case .standard: language.text("Standard Bus", "標準公車")
        case .electric: language.text("Electric Bus", "電動公車")
        case .articulated: language.text("Articulated Bus", "雙節公車")
        case .coach: language.text("Express Coach", "城際客運")
        }
    }

    /// Short picker label showing vehicle name, capacity and cruising speed.
    public static func vehicleSpec(_ vehicle: BusVehicleKind, in language: DisplayLanguage) -> String {
        let kmh = vehicle.metresPerHour / 1_000
        return language.text(
            "\(vehicleName(vehicle, in: language)) (\(vehicle.capacity) pax · \(kmh) km/h)",
            "\(vehicleName(vehicle, in: language))（\(vehicle.capacity) 人 · \(kmh) km/h）"
        )
    }

    /// Localized label for a time-of-day bus schedule preset.
    public static func schedulePresetName(_ preset: BusSchedulePreset, in language: DisplayLanguage) -> String {
        switch preset {
        case .allDay: language.text("All day", "全天等距")
        case .daytimeOnly: language.text("Peak/Off-peak (no night)", "尖離峰（夜間停駛）")
        case .peakOffPeakNight: language.text("Peak/Off-peak + Night", "尖離峰＋夜間")
        }
    }
}

/// A bus route as the station panel lists it (decision 400): its way, its
/// buses and its last day's takings, booked with the property row.
public struct BusRouteCard: Hashable, Sendable, Identifiable {
    public let id: BusRouteID
    public let title: String
    /// "1.8 km · 3 stops".
    public let wayText: String
    /// "A bus every 10 min · 2 buses", or that it does not run.
    public let serviceText: String
    /// Yesterday's riders, fares, cost and what was left, or that it has
    /// not run a whole day yet.
    public let dayText: String
    /// The last day's fares plus subsidy less its cost; `nil` before one.
    public let net: Money?
    public let headway: Int64
    public let buses: Int
    public let vehicle: BusVehicleKind
    public let vehicleText: String
    public let schedulePreset: BusSchedulePreset
    /// Yesterday's deterministic service satisfaction score (`0...100`), when enabled.
    public let satisfaction: Int?
}

extension GameWorld {
    /// The cards of the bus routes feeding station `id`, by number.
    public func busRouteCards(feeding id: StationID, in language: DisplayLanguage) -> [BusRouteCard] {
        busRoutes.filter { $0.station == id }.map { busRouteCard($0, in: language) }
    }

    /// The cards of the city routes (decision 438), which feed no station,
    /// by number.
    public func cityBusRouteCards(in language: DisplayLanguage) -> [BusRouteCard] {
        busRoutes.filter { $0.station == nil }.map { busRouteCard($0, in: language) }
    }

    private func busRouteCard(_ route: BusRoute, in language: DisplayLanguage) -> BusRouteCard {
        var way = language.text(
            "\(BusRouteText.distance(route.metres, in: language)) · \(BusRouteText.stops(route.stops.count))",
            "\(BusRouteText.distance(route.metres, in: language)) · \(route.stops.count) 個站牌"
        )
        if route.station == nil, let transfer = route.transfer.flatMap({ station(id: $0.station) }) {
            way += language.text(" · trains at \(transfer.name)", " · 可在\(transfer.name)站轉乘")
        }
        let service: String
        if let headway = route.headway {
            service = language.text("A bus every \(headway) min · \(BusRouteText.buses(route.buses))", "每 \(headway) 分一班 · \(route.buses) 輛車")
        } else {
            service = language.text("No buses: it does not run.", "沒有車：路線停駛中。")
        }
        var day: String
        if let last = route.days.last {
            let net = last.fares + last.subsidy - last.cost
            if last.subsidy > .zero {
                day = language.text(
                    "Last day: \(last.riders.groupedText) riders · fares \(last.fares.moneyText) · subsidy \(last.subsidy.moneyText) · cost \(last.cost.moneyText) · \(net.moneyText)",
                    "前一天：\(last.riders.groupedText) 人搭 · 票收 \(last.fares.moneyText) · 補貼 \(last.subsidy.moneyText) · 成本 \(last.cost.moneyText) · \(net.moneyText)"
                )
            } else {
                day = language.text(
                    "Last day: \(last.riders.groupedText) riders · fares \(last.fares.moneyText) · cost \(last.cost.moneyText) · \(net.moneyText)",
                    "前一天：\(last.riders.groupedText) 人搭 · 票收 \(last.fares.moneyText) · 成本 \(last.cost.moneyText) · \(net.moneyText)"
                )
            }
            if let score = last.satisfaction {
                day += language.text(" · satisfaction \(score)/100", " · 滿意度 \(score)/100")
            }
        } else {
            day = language.text("No whole day run yet.", "還沒跑滿一天。")
        }
        return BusRouteCard(
            id: route.id, title: BusRouteText.name(route.id, city: route.station == nil, in: language), wayText: way,
            serviceText: service, dayText: day,
            net: route.days.last.map { $0.fares + $0.subsidy - $0.cost }, headway: route.service.averageMinutes, buses: route.buses,
            vehicle: route.vehicle, vehicleText: BusRouteText.vehicleName(route.vehicle, in: language),
            schedulePreset: BusSchedulePreset.from(route.service),
            satisfaction: route.days.last?.satisfaction
        )
    }
}

extension GameSession {
    /// Whether the bus tool draws routes: in a game with roads, outside
    /// the tutorial and the lessons. Without roads it offers to turn them
    /// on (``roadsOffer``, decision 428).
    public var allowsBusTool: Bool {
        world.roads != nil && offersBusTool
    }

    /// Whether the transit tool's ferry mode can be used (decision 585):
    /// wherever the tool is offered, roads or not.
    public var allowsFerryMode: Bool {
        offersBusTool
    }

    /// A tap with the bus tool at `point`, reaching `reach`: the first picks
    /// the station the route feeds (one a road reaches), or on a road away
    /// from a station puts the first stop of a city route (decision 438);
    /// then each tap on a road puts a stop there, and a tap on a stop takes
    /// it away. In the roads mode a tap picks a road of the player's to
    /// take up (``tapRoadTool(at:)``). Never changes the world.
    public func tapBusTool(at point: PlanPoint, reach: Int64) {
        // Decision 585: piers stand by the water, roads or not.
        if busMode == .ferries {
            guard world.bounds.contains(point) else { return }
            message = nil
            tapFerry(at: point)
            return
        }
        guard world.bounds.contains(point), world.roads != nil else { return }
        message = nil
        if busMode == .roads {
            tapRoadTool(at: point)
            return
        }
        // Decision 1177: the land under the tap, and its streets with it.
        readLandUnderBusTap(at: point)
        guard let roads = world.roads else { return }
        guard busDraft.isBegun else {
            if let station = world.station(near: point, within: reach) {
                guard roads.contains(CellPosition(containing: station.location)) else {
                    message = StatusMessage(kind: .failure, text: language.text(
                        "No road reaches \(station.name) yet: build its station road in the station's panel first.",
                        "\(station.name) 還沒有路接到：先在車站面板鋪站前路。"
                    ))
                    return
                }
                busDraft.station = station.id
                refreshBusPreview()
                return
            }
            // Decision 438: a road away from a station starts a city route.
            busDraft.city = true
            guard placeBusStop(at: point, roads: roads) else {
                busDraft.city = false
                message = StatusMessage(kind: .failure, text: language.text(
                    "Tap a station for a bus to it, or a road to start a city bus route.",
                    "點車站開接駁公車，或點路面開市區公車。"
                ))
                return
            }
            refreshBusPreview()
            return
        }
        let cell = CellPosition(containing: point)
        // Decision 424: on a map with a base map a stop is put on the
        // nearest bus road within 25 m, and a tap that near a stop takes it
        // away; else the cell is the stop.
        let onRoads = busRoads
        let reach = Int64(BusRoadNetwork.snapReach) * WorldCoordinate.unitsPerMetre
        let taken: Int? = if onRoads != nil {
            busDraft.pins.indices.min { Self.squaredDistance(busDraft.pins[$0], point) < Self.squaredDistance(busDraft.pins[$1], point) }
                .flatMap { Self.squaredDistance(busDraft.pins[$0], point) <= reach * reach ? $0 : nil }
        } else {
            busDraft.stops.firstIndex(of: cell)
        }
        if let index = taken {
            busDraft.remove(at: index)
            if busDraft.city, busDraft.stops.isEmpty, busDraft.route == nil { busDraft.city = false }
        } else if !busDraft.city, busDraft.stops.isEmpty, busDraft.route == nil, let station = world.station(near: point, within: reach / 2),
                  station.id != busDraft.station, roads.contains(CellPosition(containing: station.location)) {
            // Another station, before any stop: the route starts there.
            busDraft.station = station.id
        } else {
            guard busDraft.stops.count < BusRoute.maximumStops else {
                message = StatusMessage(kind: .failure, text: language.text(
                    "A bus route has at most \(BusRoute.maximumStops) stops.", "一條公車路線最多 \(BusRoute.maximumStops) 個站牌。"
                ))
                return
            }
            guard placeBusStop(at: point, roads: roads) else {
                message = StatusMessage(kind: .failure, text: language.text("Bus stops go on roads.", "公車站牌要放在路上。"))
                return
            }
        }
        refreshBusPreview()
    }

    /// Puts a stop of the drawn route on the road at `point`, after the
    /// others: returns whether a road was there.
    private func placeBusStop(at point: PlanPoint, roads: RoadGrid) -> Bool {
        let cell = CellPosition(containing: point)
        var placed = (cell: cell, point: cell.middle)
        if let onRoads = busRoads {
            // The nearest bus road, at a cell GameCore knows as a road.
            // Decision 424, C2: a real bus stop within 25 m of the tap
            // is where the stop goes, when a bus road reaches it; else
            // the tap is put on the road as before.
            // Decision 474: on a divided road, on the side the bus goes
            // along: a route's new stop leads to the stop before it (or the
            // station); a city route's is reached from the one before it.
            let station = busDraft.station.flatMap { world.station(id: $0)?.location }
            let before = busDraft.pins.last.map { BusEnd($0) } ?? station.map { BusEnd($0, isStation: true) }
            func onARoad(near point: PlanPoint) -> PlanPoint? {
                onRoads.place(near: point, within: BusRoadNetwork.snapReach, accepting: { roads.contains(CellPosition(containing: $0)) },
                              leadingTo: busDraft.city ? nil : before, from: busDraft.city ? before : nil)
            }
            let real = realBusStops(around: busDraftCentre ?? point)?.nearest(to: point)
            if let pin = real.flatMap({ onARoad(near: $0.point) }) ?? onARoad(near: point) {
                placed = (CellPosition(containing: pin), pin)
            } else if !roads.built.contains(cell) {
                // Decision 438: the player's own roads, which the base map
                // does not have, take a stop in the cell's middle.
                return false
            }
        } else if !roads.contains(cell) {
            return false
        }
        busDraft.append(placed.cell, at: placed.point)
        return true
    }

    /// Decision 1177: on a map whose land is read in as it is needed, the
    /// land within a stop's reach (``BusRoute/stopReach``) of a tap of the
    /// bus tool, and with it the base map's roads there. A road's cells are
    /// known only where the land is read, which before was round the
    /// stations and in the tiles the company owns: on a map opened whole
    /// with no station yet, nowhere, so no street took a stop. Not an edit,
    /// as for the road drawn (``refreshRoadPreview()``) and a building.
    private func readLandUnderBusTap(at point: PlanPoint) {
        guard let read = world.landBlocks else { return }
        let wanted = Land.blocks(within: BusRoute.stopReach, of: point, in: world.bounds)
        guard wanted.contains(where: { !read.contains($0) }) else { return }
        readLand(within: BusRoute.stopReach, of: point)
    }

    /// Where the drawn route's real stops and names are looked for round:
    /// its station, or a city route's first stop.
    var busDraftCentre: PlanPoint? {
        busDraft.station.flatMap { world.station(id: $0)?.location } ?? busDraft.pins.first
    }

    /// The real bus stops round `station`, read when first asked (decision
    /// 424, C2); `nil` on a map with no base map roads, or without the
    /// app's real bus files.
    func realBusStops(around station: PlanPoint) -> RealBusStops? {
        guard busRoads != nil, let realBuses, let frame = RealWorldFrame(world: world) else { return nil }
        if let known = realBusStopsMemo[station] { return known }
        let stops = realBuses.stops(around: station, frame: frame)
        realBusStopsMemo[station] = stops
        return stops
    }

    /// Starts reading, off the main actor, what the bus tool will ask for
    /// first round station `id`: the base map's roads (``BusRoads/readAhead(round:)``)
    /// and the real bus stops (``RealBusLibrary/stops(around:frame:within:)``,
    /// handed to ``realBusStopsMemo`` when done). Changes no result: a tap
    /// before it is done reads what it needs itself, waiting for the read
    /// in progress, and gets the same. Does nothing when the tool is not the
    /// bus tool, on a map without base map roads, or when the station is
    /// the one it was last started for.
    func readBusesAhead(for id: StationID) {
        guard tool == .bus, let roads = busRoads, let frame = RealWorldFrame(world: world),
              let station = world.station(id: id)?.location, busReadAhead?.station != station else { return }
        busReadAhead?.task.cancel()
        busReadsStarted += 1
        let serial = busReadsStarted
        let library = realBuses
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            roads.readAhead(round: station)
            let stops = Task.isCancelled ? nil : library?.stops(around: station, frame: frame)
            await self?.finishBusReadAhead(serial: serial, station: station, stops: stops)
        }
        busReadAhead = BusReadAhead(station: station, serial: serial, task: task)
    }

    /// Keeps the real stops a read ahead found round `station`, unless the
    /// map or the real stops were replaced, or another station's read
    /// started, since it started.
    private func finishBusReadAhead(serial: Int, station: PlanPoint, stops: RealBusStops?) {
        guard busReadAhead?.serial == serial, let stops, realBusStopsMemo[station] == nil else { return }
        realBusStopsMemo[station] = stops
    }

    /// What a stop at `pin` of a route to `station` is called on the map: a
    /// real stop's name within 25 m, else the road's name; `nil` where
    /// neither is near. Worked out from the map's data each time it is
    /// asked for (kept only while the data is), never saved.
    func busStopName(at pin: PlanPoint, near station: PlanPoint) -> String? {
        guard let roads = busRoads else { return nil }
        let key = BusStopNameKey(pin: pin, station: station, language: language)
        if let known = busStopNameMemo[key] { return known }
        let name = realBusStops(around: station)?.nearest(to: pin)?.name ?? roads.roadName(near: pin, in: language)
        busStopNameMemo.updateValue(name, forKey: key)
        return name
    }

    /// Takes back the last stop, then the station; a new city route's
    /// last stop lets go of it.
    public func removeLastBusStop() {
        if busDraft.stops.isEmpty {
            guard busDraft.route == nil else { return }
            busDraft.station = nil
        } else {
            busDraft.remove(at: busDraft.stops.count - 1)
            if busDraft.city, busDraft.stops.isEmpty, busDraft.route == nil { busDraft.city = false }
        }
        refreshBusPreview()
    }

    /// Lets go of the route drawn: a new one starts from a station again.
    public func clearBusDraft() {
        busDraft = BusRouteDraft()
        busPreview = nil
        busDraftPath = []
        ferryDraft = []
        ferryDraftLegs = nil
    }

    /// Sets the drawn route's headway, preserving its current time-of-day preset.
    public func setBusDraftHeadway(_ minutes: Int64) {
        let next = busDraft.schedulePreset.makeService(peakMinutes: minutes)
        guard next != busDraft.service else { return }
        busDraft.service = next
        refreshBusPreview()
    }

    /// Sets the drawn route's time-of-day schedule preset.
    public func setBusDraftSchedulePreset(_ preset: BusSchedulePreset) {
        let next = preset.makeService(peakMinutes: busDraft.headway)
        guard next != busDraft.service else { return }
        busDraft.service = next
        refreshBusPreview()
    }

    /// Sets the drawn route's buses.
    public func setBusDraftBuses(_ buses: Int) {
        let buses = min(max(buses, 1), BusRoute.maximumBuses)
        guard buses != busDraft.buses else { return }
        busDraft.buses = buses
        refreshBusPreview()
    }

    /// Sets the drawn route's vehicle tier.
    public func setBusDraftVehicle(_ vehicle: BusVehicleKind) {
        guard vehicle != busDraft.vehicle else { return }
        busDraft.vehicle = vehicle
        refreshBusPreview()
    }

    /// Opens the drawn route, or saves the stops of the one edited, and
    /// pays for it. Returns whether it did.
    @discardableResult
    public func confirmBusRoute() -> Bool {
        guard busDraft.isBegun, busPreview?.canOpen == true else { return false }
        let draft = busDraft
        let stops = draft.coreStops.map(PlayerCommand.Edit.BusStop.init)
        let edit: PlayerCommand.Edit = if let id = draft.route {
            .reviseBusRoute(id, stops: stops, legMetres: draft.legMetres, service: draft.service, buses: draft.buses, vehicle: draft.vehicle)
        } else if let station = draft.station, !draft.city {
            .createBusRoute(station, stops: stops, legMetres: draft.legMetres, service: draft.service, buses: draft.buses, vehicle: draft.vehicle)
        } else {
            .createCityBusRoute(stops: stops, legMetres: draft.legMetres, service: draft.service, buses: draft.buses, vehicle: draft.vehicle)
        }
        let done = perform(edit) { _, before, after in
            let price = before.economy.balance - after.economy.balance
            if draft.city {
                // Decision 438: a city route has no station to name.
                let id = draft.route ?? after.busRoutes.last?.id ?? BusRouteID(rawValue: 0)
                let name = BusRouteText.name(id, city: true, in: language)
                return draft.route == nil
                    ? language.text("\(name) now runs, for \(price.moneyText).", "\(name)開通了，花費 \(price.moneyText)。")
                    : language.text("\(name) is changed, for \(price.moneyText).", "\(name)改好了，花費 \(price.moneyText)。")
            }
            let name = draft.station.flatMap { after.station(id: $0)?.name } ?? ""
            return draft.route == nil
                ? language.text("A bus now runs to \(name), for \(price.moneyText).", "接到\(name)的公車開通了，花費 \(price.moneyText)。")
                : language.text("The bus route to \(name) is changed, for \(price.moneyText).", "接到\(name)的公車改好了，花費 \(price.moneyText)。")
        }
        guard done != nil else { return false }
        clearBusDraft()
        return true
    }

    /// Opens the bus tool on route `id`, to move its stops.
    public func editBusRoute(_ id: BusRouteID) {
        guard let route = world.busRoute(id: id) else { return }
        selectTool(.bus)
        setBusMode(.routes)
        var draft = BusRouteDraft()
        if let fed = route.station {
            readBusesAhead(for: fed)
            draft.station = fed
            draft.stops = route.stops.reversed()
            draft.stopPoints = draft.stops.map(\.middle)
            if let roads = busRoads, let station = world.station(id: fed) {
                // Decision 424: each saved stop from its cell's middle onto the
                // nearest bus road (decision 474: on the side its bus goes
                // along; a leg no road joins any more is shown broken).
                draft.stopPoints = roads.way(ofSaved: route.stops, station: station.location).stops.dropLast().reversed()
            }
        } else {
            // Decision 438: a city route's stops, first to last.
            draft.city = true
            draft.stops = route.stops
            draft.stopPoints = route.stops.map(\.middle)
            if let roads = busRoads {
                draft.stopPoints = roads.way(ofSaved: route.stops, station: nil).stops
            }
        }
        draft.service = route.service
        draft.buses = route.buses
        draft.vehicle = route.vehicle
        draft.route = id
        busDraft = draft
        refreshBusPreview()
    }

    /// Opens the bus tool with a new route from station `id`.
    public func startBusRoute(from id: StationID) {
        selectTool(.bus)
        setBusMode(.routes)
        clearBusDraft()
        busDraft.station = id
        refreshBusPreview()
    }

    /// Runs `buses` buses on route `id` (the route card).
    public func setBusCount(_ id: BusRouteID, to buses: Int) {
        perform(.setBusCount(id, buses: buses)) { _, before, after in
            let price = before.economy.balance - after.economy.balance
            return price > .zero
                ? language.text("\(BusRouteText.buses(buses)) now run, for \(price.moneyText).", "現在跑 \(buses) 輛車，花費 \(price.moneyText)。")
                : language.text("\(BusRouteText.buses(buses)) now run.", "現在跑 \(buses) 輛車。")
        }
        refreshBusPreview()
    }

    /// Sends route `id`'s buses every `minutes`, keeping its current schedule preset.
    public func setBusHeadway(_ id: BusRouteID, to minutes: Int64) {
        let preset = world.busRoute(id: id).map { BusSchedulePreset.from($0.service) } ?? .allDay
        let next = preset.makeService(peakMinutes: minutes)
        perform(.setBusRuns(id, next)) { _, _, _ in
            language.text("A bus every \(minutes) min from now on.", "之後每 \(minutes) 分一班。")
        }
        refreshBusPreview()
    }

    /// Switches route `id`'s time-of-day schedule preset (the route card).
    public func setBusSchedulePreset(_ id: BusRouteID, to preset: BusSchedulePreset) {
        let peak = world.busRoute(id: id)?.service.averageMinutes ?? BusRouteDraft.defaultHeadway
        let next = preset.makeService(peakMinutes: peak)
        perform(.setBusRuns(id, next)) { _, _, _ in
            let label = BusRouteText.schedulePresetName(preset, in: language)
            return language.text("Schedule set to \(label).", "班次模式已改為\(label)。")
        }
        refreshBusPreview()
    }

    /// Changes route `id`'s vehicle tier (the route card).
    public func setBusVehicle(_ id: BusRouteID, to vehicle: BusVehicleKind) {
        perform(.setBusVehicle(id, vehicle)) { _, before, after in
            let price = before.economy.balance - after.economy.balance
            let name = BusRouteText.vehicleName(vehicle, in: language)
            return price > .zero
                ? language.text("Switched to \(name), for \(price.moneyText).", "已換成\(name)，花費 \(price.moneyText)。")
                : language.text("Switched to \(name).", "已換成\(name)。")
        }
        refreshBusPreview()
    }

    /// Closes route `id` (the route card): its stops and buses are not sold
    /// back.
    public func removeBusRoute(_ id: BusRouteID) {
        if busDraft.route == id { clearBusDraft() }
        perform(.removeBusRoute(id)) { _, _, _ in
            language.text("The bus route is closed.", "公車路線停駛了。")
        }
    }

    /// Works the bus tool's preview out again for the drawn route.
    func refreshBusPreview() {
        busDraft.station.map(readBusesAhead(for:))
        busDraft.legMetres = nil
        busDraftPath = []
        var broken: Int?
        let station = busDraft.station.flatMap { world.station(id: $0)?.location }
        if station != nil || busDraft.city, !busDraft.stops.isEmpty, let roads = world.roads {
            let cells = roads.allCells
            if let onRoads = busRoads {
                // Decision 424: the way along the base map's roads (and,
                // decision 476's sequel, the player's own), and its legs'
                // metres for GameCore; a leg no road joins is not drawn as a
                // straight line, and cannot open.
                let way = onRoads.way(stops: busDraft.corePoints, station: station)
                busDraft.legMetres = way.legMetres
                broken = way.firstBroken
                busDraftPath = way.points.reversed()
            } else {
                busDraftPath = BusRoadPath.points(stops: busDraft.coreStops, station: station, roads: cells).reversed()
            }
        }
        busPreview = BusRoutePreview.make(busDraft, in: world, language: language, brokenLeg: broken)
    }

    /// The player's bus routes and the one drawn, for the map; `nil` with
    /// neither. Decision 438: with the bus tool in its roads mode, the
    /// roads drawn and the player's own (``roadMapOverlay``) instead of the
    /// draft.
    public var busMapOverlay: BusMapOverlay? {
        guard let roads = world.roads, !world.busRoutes.isEmpty || busDraft.isBegun else { return nil }
        var overlay = BusMapOverlay()
        let onRoads = busRoads
        for route in world.busRoutes where route.id != busDraft.route || tool != .bus {
            let station = route.station.flatMap { world.station(id: $0) }
            guard route.station == nil || station != nil, let first = route.stops.first else { continue }
            let at = station?.location
            let memo: BusPathMemo
            let ownRoads = onRoads?.ownVersion ?? 0
            if let known = busPathMemo[route.id], known.stops == route.stops, known.station == at, known.onRoads == (onRoads != nil),
               known.ownRoads == ownRoads {
                memo = known
            } else {
                if let way = onRoads?.way(ofSaved: route.stops, station: at) {
                    // Decision 474: a leg no bus road joins is drawn broken,
                    // never straight across the blocks. Decision 476's
                    // sequel: the player's own roads are among the bus
                    // roads, so no way is taken along the cells any more.
                    memo = BusPathMemo(stops: route.stops, station: at, onRoads: true, ownRoads: ownRoads, points: way.points,
                                       pins: at == nil ? way.stops : Array(way.stops.dropLast()), broken: way.broken)
                } else {
                    memo = BusPathMemo(
                        stops: route.stops, station: at, onRoads: onRoads != nil,
                        points: BusRoadPath.points(stops: route.stops, station: at, roads: roads.allCells),
                        pins: route.stops.map(\.middle)
                    )
                }
                busPathMemo[route.id] = memo
            }
            // Decision 438: a city route takes no line's colour.
            let line = station.flatMap { world.lines(callingAt: $0.id).first }
            // GameCore lists the farthest stop first; the numbers count
            // from the station (a city route's from its first stop). Names
            // are only worked out for the tool.
            let centre = at ?? first.middle
            let labels = zip(BusStopLabel.numbers(count: memo.pins.count, farthestFirst: at != nil), memo.pins).map { number, pin in
                BusStopLabel(number: number, name: tool == .bus ? busStopName(at: pin, near: centre) : nil)
            }
            overlay.routes.append(BusMapOverlay.Route(
                id: route.id, line: line?.id, color: line?.color, points: memo.points, stops: memo.pins, runs: route.buses > 0,
                labels: labels, broken: memo.broken
            ))
        }
        overlay.showsLabels = tool == .bus
        if tool == .bus, busMode == .routes, busDraft.isBegun, let centre = busDraftCentre {
            let pins = busDraft.pins
            let station = busDraft.station.flatMap { world.station(id: $0)?.location }
            overlay.draft = BusMapOverlay.Draft(
                points: busDraftPath, stops: pins, station: station,
                broken: busPreview?.brokenLeg ?? [], isBuildable: busPreview?.canOpen ?? false,
                labels: zip(BusStopLabel.numbers(count: pins.count, farthestFirst: false), pins).map { number, pin in
                    BusStopLabel(number: number, name: busStopName(at: pin, near: centre))
                }
            )
            overlay.realStops = realBusStops(around: centre)
        }
        return overlay
    }
}
