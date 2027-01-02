// Station storeys and underground malls (decision 1854). A station has up
// to three storeys under the ground, joined by stairs, escalators and lifts
// the company builds, and a mall under the street joins two stations, with
// shops that take in from the people who walk through it, or as a plain
// passage.
//
// Everything is kept in one ledger, ``GameWorld/underground``, in the shared
// immutable box (``WorldExtrasBox``), so ``GameWorld`` is no larger for it
// (decision 590) and a world that has built nothing underground is the world
// it was, saved byte for byte alike.
//
// Everything is whole numbers. The rules and numbers are this project's own
// (decision 1854 says where each comes from).

/// A storey of a station (decision 1854), from the street down.
public enum StationLevelKind: Int, CaseIterable, Comparable, Codable, Sendable {
    case ground = 0
    case b1 = 1
    case b2 = 2
    case b3 = 3

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// How far each storey's floor lies under the one above: the 4 m the
    /// levels of a change of trains are counted in (decision 912).
    public static let storeyDepth: Int64 = PlatformTransferRules.levelMetres * WorldCoordinate.unitsPerMetre

    /// How far the storey's floor lies under the ground, in world units.
    public var depth: Int64 { Int64(rawValue) * Self.storeyDepth }

    /// The deepest storey whose floor is no deeper than `depth` world units
    /// under the ground: ``ground`` for less than a storey, ``b3`` for
    /// anything deeper than it.
    init(depth: Int64) {
        let storeys = max(0, depth) / Self.storeyDepth
        self = Self(rawValue: Int(min(storeys, Int64(Self.b3.rawValue))))!
    }
}

/// What joins two storeys of a station (decision 1854).
public enum VerticalLinkKind: String, CaseIterable, Codable, Sendable {
    case stairs
    case escalator
    /// One long escalator that passes the storeys between without a landing.
    case directEscalator
    case accessibleLift

    /// What building one costs, in cents.
    public var price: Money {
        switch self {
        case .stairs: Money(200_000_000)
        case .escalator: Money(800_000_000)
        case .directEscalator: Money(2_500_000_000)
        case .accessibleLift: Money(1_200_000_000)
        }
    }

    /// The upkeep a day, in cents.
    public var upkeep: Money {
        switch self {
        case .stairs: Money(5_000)
        case .escalator: Money(30_000)
        case .directEscalator: Money(70_000)
        case .accessibleLift: Money(40_000)
        }
    }

    /// The seconds each 4 m of climb takes; `nil` for a lift, which changes
    /// no walk: it is there for whoever needs it.
    public var secondsPerStep: Int64? {
        switch self {
        case .stairs: PlatformTransferRules.climbSecondsPerStep
        case .escalator: 20
        case .directEscalator: 12
        case .accessibleLift: nil
        }
    }

    /// How many more may wait at the station for each one.
    public var capacity: Int64 {
        switch self {
        case .stairs: 50
        case .escalator: 250
        case .directEscalator: 500
        case .accessibleLift: 0
        }
    }
}

/// Stairs, an escalator or a lift between two storeys (decision 1854).
public struct VerticalLink: Hashable, Codable, Sendable {
    /// The storey nearer the street.
    public let upper: StationLevelKind
    public let lower: StationLevelKind
    public let kind: VerticalLinkKind
    /// The day it was built.
    public let builtDay: Int64

    init(upper: StationLevelKind, lower: StationLevelKind, kind: VerticalLinkKind, builtDay: Int64) {
        self.upper = upper
        self.lower = lower
        self.kind = kind
        self.builtDay = builtDay
    }
}

/// What the company built under a station (decision 1854).
public struct StationUnderground: Hashable, Sendable {
    public let station: StationID
    /// The storeys its links and malls reach, but the ground: kept with
    /// them, so the storeys a platform reaches are not among them
    /// (``GameWorld/stationLevels(of:)`` has both).
    public internal(set) var levels: Set<StationLevelKind> = []
    /// In the order they were built.
    public internal(set) var links: [VerticalLink] = []

    init(station: StationID) {
        self.station = station
    }

    /// How many more may wait there for its links, at most
    /// ``UndergroundRules/maximumLinkCapacity``.
    public var capacity: Int64 {
        min(UndergroundRules.maximumLinkCapacity, links.reduce(0) { $0 + $1.kind.capacity })
    }

    /// The seconds from storey `from` to storey `to` by the quickest way:
    /// the station's own stairs, ``PlatformTransferRules/climbSecondsPerStep``
    /// a storey, or its links, each from end to end.
    func climbSeconds(from: StationLevelKind, to: StationLevelKind) -> Int64 {
        var ways: [(Int, Int, Int64)] = (1..<StationLevelKind.allCases.count).map { ($0 - 1, $0, PlatformTransferRules.climbSecondsPerStep) }
        for link in links {
            guard let seconds = link.kind.secondsPerStep else { continue }
            ways.append((link.upper.rawValue, link.lower.rawValue, seconds * Int64(link.lower.rawValue - link.upper.rawValue)))
        }
        var best = [Int64](repeating: 1 << 40, count: StationLevelKind.allCases.count)
        best[from.rawValue] = 0
        for _ in 1..<best.count {
            for (a, b, seconds) in ways {
                best[b] = min(best[b], best[a] + seconds)
                best[a] = min(best[a], best[b] + seconds)
            }
        }
        return best[to.rawValue]
    }
}

public struct UndergroundMallID: RawRepresentable, Hashable, Comparable, Codable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What lines an underground mall (decision 1854).
public enum UndergroundMallStyle: String, CaseIterable, Codable, Sendable {
    case shops
    /// Walls and lights only: cheaper, and it takes in nothing.
    case passage

    /// What a bay costs on ``StationLevelKind/b1``, in cents.
    public var pricePerBay: Money {
        switch self {
        case .shops: Money(400_000_000)
        case .passage: Money(250_000_000)
        }
    }

    /// A bay's upkeep a day, in cents.
    public var upkeepPerBay: Money {
        switch self {
        case .shops: Money(40_000)
        case .passage: Money(15_000)
        }
    }
}

/// A mall or passage under the street from one station to another
/// (decision 1854).
public struct UndergroundMallSegment: Hashable, Codable, Sendable {
    public let id: UndergroundMallID
    /// The stations it joins, `a <= b`: the same one for a mall that comes
    /// back to where it starts.
    public let a: StationID
    public let b: StationID
    /// Its centre line from `a` to `b`, 2 to 16 points.
    public let path: [PlanPoint]
    /// ``StationLevelKind/b1`` or ``StationLevelKind/b2``.
    public let level: StationLevelKind
    /// Its bays, one for each whole 50 m, 1 to 20.
    public let bays: Int
    public let style: UndergroundMallStyle
    /// The day it was built.
    public let builtDay: Int64

    init(id: UndergroundMallID, a: StationID, b: StationID, path: [PlanPoint], level: StationLevelKind, bays: Int, style: UndergroundMallStyle, builtDay: Int64) {
        self.id = id
        self.a = a
        self.b = b
        self.path = path
        self.level = level
        self.bays = bays
        self.style = style
        self.builtDay = builtDay
    }

    public func joins(_ station: StationID) -> Bool { a == station || b == station }

    /// The upkeep a day.
    public var upkeep: Money { Money(style.upkeepPerBay.amount * Int64(bays)) }
}

/// The rules of decision 1854.
public enum UndergroundRules {
    /// The most of one kind of link a station may have.
    public static let maximumLinksPerKind = 8
    /// The most its links add to how many may wait at a station.
    public static let maximumLinkCapacity: Int64 = 4_000

    /// The points of a mall's centre line.
    public static let pathPoints: ClosedRange<Int> = 2...16
    /// How long a mall may be.
    public static let mallMetres: ClosedRange<Int64> = 50...1_000
    /// The length of a bay.
    public static let bayMetres: Int64 = 50
    /// The storeys a mall may be on.
    public static let mallLevels: ClosedRange<StationLevelKind> = .b1 ... .b2
    /// How far from a station's point a mall may start or end.
    public static let entranceMetres: Int64 = 200
    /// Malls of one storey keep their centre lines this far apart.
    public static let mallWidthMetres: Int64 = 16
    /// But for this much of each beside the station both join (or a quarter
    /// of a short one), where they meet.
    public static let meetingMetres: Int64 = 32
    /// The least from a mall's floor to a tunnel's rails, above or below:
    /// 6 m, as between two tunnels.
    public static let tunnelClearance: Int64 = TrackStructure.compactClearance
    /// How near a mall's centre line, in plan, a tunnel's is over or under it.
    public static let tunnelReachMetres: Int64 = 12

    /// What a mall on a storey costs, in thousandths of one on
    /// ``StationLevelKind/b1``.
    public static func pricePermille(on level: StationLevelKind) -> Int64 {
        level > .b1 ? 1_300 : 1_000
    }

    /// Of the people through a station who bought nothing in its own shops,
    /// how many walk through its malls, in thousandths.
    public static let walkerPermille: Int64 = 500
    /// What a customer of a mall spends, in cents.
    public static let centsPerCustomer: Int64 = 200
    /// The walkers a day at which a bay takes half its most, as
    /// ``StationCommerceLevel/halfPeople``.
    public static let halfWalkersPerBay: Int64 = 2_000

    /// What a mall of `bays` bays costs.
    public static func price(bays: Int, level: StationLevelKind, style: UndergroundMallStyle) -> Money {
        Money(style.pricePerBay.amount * Int64(bays) * pricePermille(on: level) / 1_000)
    }

    /// What `walkers` a day spend in `bays` bays of shops, in whole dollars
    /// (cents): nearing ``centsPerCustomer`` × ``halfWalkersPerBay`` a bay
    /// however many walk through.
    public static func takings(walkers: Int64, bays: Int) -> Money {
        let walkers = max(0, min(walkers, StationCommerceDay.maximumPeople)), half = halfWalkersPerBay * Int64(bays)
        guard half > 0 else { return .zero }
        return Money(centsPerCustomer * (walkers * half / (walkers + half)) / 100 * 100)
    }
}

/// A day of an underground mall (decision 1854).
public struct UndergroundMallDay: Hashable, Sendable {
    /// The people who walked through it, from both its stations.
    public let walkers: Int64
    public let takings: Money
    public let upkeep: Money

    public var net: Money { takings - upkeep }
}

/// Everything the company built underground (decision 1854).
public struct UndergroundLedger: Hashable, Sendable {
    /// The stations with links or malls, by ID.
    public internal(set) var stations: [StationUnderground] = []
    /// By ID.
    public internal(set) var malls: [UndergroundMallSegment] = []
    /// The next mall's ID.
    public internal(set) var nextMallID = 1

    /// Of a world that never built a mall and has no links: what
    /// ``WorldExtrasBox`` keeps as nothing.
    public static let empty = UndergroundLedger()

    public subscript(station: StationID) -> StationUnderground? {
        stations.first { $0.station == station }
    }

    public subscript(mall: UndergroundMallID) -> UndergroundMallSegment? {
        malls.first { $0.id == mall }
    }

    /// The malls that join station `id`, by ID.
    public func malls(at id: StationID) -> [UndergroundMallSegment] {
        malls.filter { $0.joins(id) }
    }

    /// The storeys under the ground that `links` and the malls reach at
    /// station `id`.
    func reached(at id: StationID, links: [VerticalLink]) -> Set<StationLevelKind> {
        var levels = Set(malls(at: id).map(\.level))
        for link in links { levels.formUnion([link.upper, link.lower]) }
        levels.remove(.ground)
        return levels
    }

    /// Changes station `id`'s links with `change` and brings its storeys up
    /// to date, dropping it when it has neither.
    mutating func update(_ id: StationID, _ change: (inout [VerticalLink]) -> Void = { _ in }) {
        var entry = self[id] ?? StationUnderground(station: id)
        change(&entry.links)
        entry.levels = reached(at: id, links: entry.links)
        stations.removeAll { $0.station == id }
        guard !entry.levels.isEmpty else { return }
        stations.insert(entry, at: stations.firstIndex { $0.station > id } ?? stations.count)
    }
}

// MARK: - Paths

/// Plan geometry of the malls' centre lines, in whole world units.
enum UndergroundPath {
    /// The length of `path`, each leg rounded down.
    static func length(_ path: [PlanPoint]) -> Int64 {
        zip(path, path.dropFirst()).reduce(0) { $0 + FixedPoint.squareRoot(squared($1.0, $1.1)) }
    }

    static func squared(_ p: PlanPoint, _ q: PlanPoint) -> Int64 {
        let dx = p.x - q.x, dy = p.y - q.y
        return dx * dx + dy * dy
    }

    /// The point of the leg `p`–`q` nearest `point`, and how far along the
    /// leg it is: `along` of `whole`.
    static func foot(of point: PlanPoint, on p: PlanPoint, _ q: PlanPoint) -> (point: PlanPoint, along: Int64, whole: Int64) {
        let ux = q.x - p.x, uy = q.y - p.y
        let whole = ux * ux + uy * uy
        guard whole > 0 else { return (p, 0, 1) }
        let along = min(max(0, (point.x - p.x) * ux + (point.y - p.y) * uy), whole)
        return (PlanPoint(x: p.x + part(ux, along, whole), y: p.y + part(uy, along, whole)), along, whole)
    }

    /// `value × along ÷ whole`, rounded to the nearest, multiplied in 128
    /// bits.
    static func part(_ value: Int64, _ along: Int64, _ whole: Int64) -> Int64 {
        let size = FixedPoint.roundedProduct(abs(value), times: along, over: whole)
        return value < 0 ? -size : size
    }

    /// Whether legs `a`–`b` and `c`–`d` cross at a point inside both.
    static func cross(_ a: PlanPoint, _ b: PlanPoint, _ c: PlanPoint, _ d: PlanPoint) -> Bool {
        func side(_ p: PlanPoint, _ q: PlanPoint, _ r: PlanPoint) -> Int64 {
            ((q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)).signum()
        }
        return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0
    }

    /// Whether legs `a`–`b` and `c`–`d` come nearer each other than `reach`.
    static func near(_ a: PlanPoint, _ b: PlanPoint, _ c: PlanPoint, _ d: PlanPoint, within reach: Int64) -> Bool {
        guard min(a.x, b.x) - reach < max(c.x, d.x), min(c.x, d.x) - reach < max(a.x, b.x),
              min(a.y, b.y) - reach < max(c.y, d.y), min(c.y, d.y) - reach < max(a.y, b.y) else { return false }
        if cross(a, b, c, d) { return true }
        return [(a, c, d), (b, c, d), (c, a, b), (d, a, b)].contains { point, p, q in
            squared(point, foot(of: point, on: p, q).point) < reach * reach
        }
    }

    /// Whether two paths come nearer each other than `reach`.
    static func near(_ first: [PlanPoint], _ second: [PlanPoint], within reach: Int64) -> Bool {
        zip(first, first.dropFirst()).contains { a, b in
            zip(second, second.dropFirst()).contains { c, d in near(a, b, c, d, within: reach) }
        }
    }

    /// Whether `path` is a street one can walk: no two points alike in a
    /// row, no turn sharper than a right angle, and never across itself.
    static func isWalkable(_ path: [PlanPoint]) -> Bool {
        let legs = Array(zip(path, path.dropFirst()))
        guard legs.allSatisfy({ $0.0 != $0.1 }) else { return false }
        for (first, next) in zip(legs, legs.dropFirst()) {
            let dot = (first.1.x - first.0.x) * (next.1.x - next.0.x) + (first.1.y - first.0.y) * (next.1.y - next.0.y)
            guard dot >= 0 else { return false }
        }
        for i in legs.indices {
            for j in legs.indices where j > i + 1 {
                guard !near(legs[i].0, legs[i].1, legs[j].0, legs[j].1, within: 1) else { return false }
            }
        }
        return true
    }

    /// `path` without its first `start` and last `end` units.
    static func trimmed(_ path: [PlanPoint], start: Int64, end: Int64) -> [PlanPoint] {
        func cut(_ path: [PlanPoint], _ length: Int64) -> [PlanPoint] {
            var left = length
            for index in path.indices.dropLast() where left > 0 {
                let leg = FixedPoint.squareRoot(squared(path[index], path[index + 1]))
                if leg > left {
                    let p = path[index], q = path[index + 1]
                    return [PlanPoint(x: p.x + part(q.x - p.x, left, leg), y: p.y + part(q.y - p.y, left, leg))] + path[(index + 1)...]
                }
                left -= leg
                if left == 0 { return Array(path[(index + 1)...]) }
            }
            return path
        }
        return cut(cut(path, start).reversed(), end).reversed()
    }

    /// The points of `path` every `step` units, its corners among them.
    static func samples(_ path: [PlanPoint], every step: Int64) -> [PlanPoint] {
        var points = [path[0]]
        for (p, q) in zip(path, path.dropFirst()) {
            let pieces = FixedPoint.squareRoot(squared(p, q)) / step + 1
            for piece in 1...pieces {
                points.append(PlanPoint(x: p.x + part(q.x - p.x, piece, pieces), y: p.y + part(q.y - p.y, piece, pieces)))
            }
        }
        return points
    }
}

extension UndergroundMallSegment {
    /// Whether the two lie over each other: on one storey, nearer than a
    /// mall's width anywhere but beside a station both join, where each may
    /// begin beside the other.
    func overlaps(_ other: UndergroundMallSegment) -> Bool {
        guard level == other.level else { return false }
        let width = UndergroundRules.mallWidthMetres * WorldCoordinate.unitsPerMetre
        return UndergroundPath.near(pathAway(from: other), other.path, within: width)
            || UndergroundPath.near(path, other.pathAway(from: self), within: width)
    }

    /// The path without what lies beside a station `other` joins too.
    private func pathAway(from other: UndergroundMallSegment) -> [PlanPoint] {
        let cut = min(UndergroundRules.meetingMetres * WorldCoordinate.unitsPerMetre, UndergroundPath.length(path) / 4)
        return UndergroundPath.trimmed(path, start: other.joins(a) ? cut : 0, end: other.joins(b) ? cut : 0)
    }
}

extension GameWorld {
    // MARK: - Queries

    /// The storey platform `platform` is on: by how deep its rails are for
    /// one in a tunnel, at least ``StationLevelKind/b1``; else the ground's,
    /// on a viaduct too.
    public func stationLevel(of platform: TrackPlatform) -> StationLevelKind {
        let middle = platform.start + platform.length / 2
        guard let edge = network.edge(platform.edge), let geometry = network.geometry(of: platform.edge),
              edge.sectionSpans.first(where: { $0.end > middle })?.kind == .tunnel else { return .ground }
        let position = geometry.location(at: middle).position
        return max(.b1, StationLevelKind(depth: (groundHeight(at: position.plan) ?? 0) - position.z))
    }

    /// The storeys station `id` has (decision 1854): the ground and
    /// ``StationLevelKind/b1``, where any station may dig an entrance, every
    /// storey down to its deepest platform, and those its links and malls
    /// reach. None for a depot, a signal station or no station.
    public func stationLevels(of id: StationID) -> Set<StationLevelKind> {
        guard let station = station(id: id), !station.isDepot, !station.isSignal else { return [] }
        let deepest = network.platforms(of: id).map(stationLevel(of:)).max() ?? .ground
        return Set(StationLevelKind.allCases.filter { $0 <= max(.b1, deepest) }).union(underground[id]?.levels ?? [])
    }

    /// Whether a mall may start at station `id` (decision 1854): it has a
    /// platform underground, or a way down from the street.
    public func hasUndergroundAccess(_ id: StationID) -> Bool {
        network.platforms(of: id).contains { stationLevel(of: $0) > .ground }
            || underground[id]?.links.contains { $0.upper == .ground } ?? false
    }

    /// How many more may wait at station `id` for its links (decision
    /// 1854).
    public func undergroundCapacity(of id: StationID) -> Int64 {
        underground[id]?.capacity ?? 0
    }

    /// What the links of the station of platforms `a` and `b` save, in
    /// seconds, on the `steps` steps of 4 m between them: of the part under
    /// the ground, by the share the quickest way down the storeys saves on
    /// the stairs. Nothing at a station without links.
    func undergroundClimbSaving(from a: TrackPlatform, at heightA: Int64, to b: TrackPlatform, at heightB: Int64, steps: Int64) -> Int64 {
        guard let station = underground[a.station], !station.links.isEmpty else { return 0 }
        let (high, low, bottom) = heightA > heightB ? (a, b, heightB) : (b, a, heightA)
        let from = stationLevel(of: high), to = stationLevel(of: low)
        guard from < to, let geometry = network.geometry(of: low.edge),
              let ground = groundHeight(at: geometry.location(at: low.start + low.length / 2).position.plan) else { return 0 }
        let below = min(steps, (max(0, ground - bottom) + StationLevelKind.storeyDepth - 1) / StationLevelKind.storeyDepth)
        let storeys = Int64(to.rawValue - from.rawValue)
        let saved = storeys * PlatformTransferRules.climbSecondsPerStep - station.climbSeconds(from: from, to: to)
        return below * saved / storeys
    }

    /// A day of mall `id` (decision 1854). Its walkers are, of the people
    /// through each of its stations on day `day`
    /// (``stationCommercePeople(of:onDay:)``) who bought nothing in the
    /// station's own shops, the share that goes by the malls
    /// (``UndergroundRules/walkerPermille``), split between the station's
    /// malls with shops by their bays: nobody is counted twice, and another
    /// mall at a station brings it no more of them. A passage takes in
    /// nothing.
    public func undergroundMallDay(of id: UndergroundMallID, onDay day: Int64) -> UndergroundMallDay {
        guard let mall = underground[id] else { return UndergroundMallDay(walkers: 0, takings: .zero, upkeep: .zero) }
        var walkers: Int64 = 0
        if mall.style == .shops {
            for station in mall.a == mall.b ? [mall.a] : [mall.a, mall.b] {
                let people = min(stationCommercePeople(of: station, onDay: day), StationCommerceDay.maximumPeople)
                let rest = people - (self.station(id: station)?.commerce?.customers(people: people) ?? 0)
                let bays = underground.malls(at: station).reduce(0) { $0 + ($1.style == .shops ? Int64($1.bays) : 0) }
                walkers += rest * UndergroundRules.walkerPermille / 1_000 * Int64(mall.bays) / bays
            }
        }
        return UndergroundMallDay(
            walkers: walkers, takings: Self.wholeDollars(ruleModifiers.revenue(UndergroundRules.takings(walkers: walkers, bays: mall.style == .shops ? mall.bays : 0)).amount),
            upkeep: Self.wholeDollars(ruleModifiers.maintenanceCost(mall.upkeep).amount)
        )
    }

    // MARK: - Commands

    /// Builds a mall or passage from station `from` to station `to` along
    /// `path`, on storey `level` (decision 1854), paying for its bays, kept
    /// as a building asset (30 years). It is dug out of the ground: what
    /// stands above stays. Both stations get the storey.
    ///
    /// - Throws, checked in this order: for each station,
    ///   ``GameError/unknownStation(_:)``, ``GameError/stationIsDepot(_:)``,
    ///   ``GameError/stationIsSignal(_:)``;
    ///   ``GameError/invalidUndergroundMall`` on another storey than
    ///   ``UndergroundRules/mallLevels``, or along a path with too few or
    ///   too many points, a point off the world, a sharp turn or a crossing
    ///   of itself, too short or too long, or that does not start and end
    ///   within ``UndergroundRules/entranceMetres`` of its stations;
    ///   ``GameError/stationHasNoUndergroundAccess(_:)``;
    ///   ``GameError/mapTileNotOwned(_:)``; ``GameError/groundNotLoaded``;
    ///   ``GameError/undergroundMallOverlaps(_:)``;
    ///   ``GameError/undergroundMallNearTunnel(_:)``;
    ///   ``GameError/idsExhausted``;
    ///   ``GameError/insufficientFunds(required:available:)``.
    @discardableResult
    public mutating func buildUndergroundMall(
        from: StationID, to: StationID, path: [PlanPoint], level: StationLevelKind = .b1, style: UndergroundMallStyle
    ) throws(GameError) -> UndergroundMallSegment {
        for id in [from, to] { try requirePassengerStation(id) }
        guard let bays = Self.undergroundBays(of: path, on: level, in: bounds) else { throw .invalidUndergroundMall }
        let reach = UndergroundRules.entranceMetres * WorldCoordinate.unitsPerMetre
        for (id, end) in [(from, path[0]), (to, path[path.count - 1])] {
            guard let station = station(id: id), UndergroundPath.squared(station.location, end) <= reach * reach else { throw .invalidUndergroundMall }
        }
        for id in [from, to] {
            guard hasUndergroundAccess(id) else { throw .stationHasNoUndergroundAccess(id) }
        }
        if let tile = firstTileNotOwned(along: path) { throw .mapTileNotOwned(tile) }
        let (id, nextID) = try Self.allocateID(from: underground.nextMallID)
        let mall = UndergroundMallSegment(
            id: UndergroundMallID(rawValue: id), a: min(from, to), b: max(from, to), path: from <= to ? path : path.reversed(),
            level: level, bays: bays, style: style, builtDay: dayIndex(of: clock.now)
        )
        let near = try tunnelTooNear(mall)
        if let other = underground.malls.first(where: mall.overlaps) { throw .undergroundMallOverlaps(other.id) }
        if let near { throw .undergroundMallNearTunnel(near) }
        let price = ruleModifiers.constructionCost(UndergroundRules.price(bays: bays, level: level, style: style))
        try economy.spend(price)
        var ledger = underground
        ledger.malls.append(mall)
        ledger.nextMallID = nextID
        ledger.update(mall.a)
        ledger.update(mall.b)
        underground = ledger
        acquireAsset(.undergroundMall, owner: id, cost: price)
        return mall
    }

    /// Demolishes mall `id` (decision 1854): nothing comes back, its book
    /// value is written off and its upkeep stops, as a station's shops
    /// (``demolishStationCommerce(at:)``).
    ///
    /// - Throws: ``GameError/unknownUndergroundMall(_:)``.
    public mutating func demolishUndergroundMall(_ id: UndergroundMallID) throws(GameError) {
        guard underground[id] != nil else { throw .unknownUndergroundMall(id) }
        removeUndergroundMalls { $0.id == id }
    }

    /// Builds stairs, an escalator or a lift between storeys `from` and `to`
    /// of station `id` (decision 1854), either way round, paying its price,
    /// kept as a station asset (20 years).
    ///
    /// - Throws, checked in this order: ``GameError/unknownStation(_:)``,
    ///   ``GameError/stationIsDepot(_:)``,
    ///   ``GameError/stationIsSignal(_:)``;
    ///   ``GameError/invalidVerticalLink`` from a storey to itself;
    ///   ``GameError/stationLevelMissing(_:_:)``, the upper one first
    ///   (``stationLevels(of:)``);
    ///   ``GameError/verticalLinkLimitReached(limit:)``;
    ///   ``GameError/insufficientFunds(required:available:)``.
    public mutating func addVerticalLink(
        at id: StationID, from: StationLevelKind, to: StationLevelKind, kind: VerticalLinkKind
    ) throws(GameError) {
        try requirePassengerStation(id)
        guard from != to else { throw .invalidVerticalLink }
        let link = VerticalLink(upper: min(from, to), lower: max(from, to), kind: kind, builtDay: dayIndex(of: clock.now))
        let levels = stationLevels(of: id)
        for level in [link.upper, link.lower] {
            guard levels.contains(level) else { throw .stationLevelMissing(id, level) }
        }
        let limit = UndergroundRules.maximumLinksPerKind
        guard (underground[id]?.links.count { $0.kind == kind } ?? 0) < limit else { throw .verticalLinkLimitReached(limit: limit) }
        let price = ruleModifiers.constructionCost(kind.price)
        try economy.spend(price)
        underground.update(id) { $0.append(link) }
        // An escalator makes changes of trains quicker: the riders' ways are
        // worked out again.
        passengerPlan = PassengerPlanCache()
        acquireAsset(.verticalLink, owner: id.rawValue, cost: price)
    }

    private func requirePassengerStation(_ id: StationID) throws(GameError) {
        guard let station = station(id: id) else { throw .unknownStation(id) }
        guard !station.isDepot else { throw .stationIsDepot(id) }
        guard !station.isSignal else { throw .stationIsSignal(id) }
    }

    /// The bays of a mall along `path` on `level`, or `nil` when no mall may
    /// be so, wherever its stations are.
    private static func undergroundBays(of path: [PlanPoint], on level: StationLevelKind, in bounds: WorldBounds) -> Int? {
        guard UndergroundRules.mallLevels.contains(level), UndergroundRules.pathPoints.contains(path.count),
              path.allSatisfy(bounds.contains), UndergroundPath.isWalkable(path) else { return nil }
        let unit = WorldCoordinate.unitsPerMetre
        let length = UndergroundPath.length(path), metres = UndergroundRules.mallMetres
        guard length >= metres.lowerBound * unit, length <= metres.upperBound * unit else { return nil }
        return Int(length / (UndergroundRules.bayMetres * unit))
    }

    /// The first tunnel, by edge, whose rails come nearer `mall`'s floor
    /// than ``UndergroundRules/tunnelClearance`` where it runs over or under
    /// it, or `nil`. The floor follows the ground.
    private func tunnelTooNear(_ mall: UndergroundMallSegment) throws(GameError) -> TrackEdgeID? {
        let reach = UndergroundRules.tunnelReachMetres * WorldCoordinate.unitsPerMetre
        // A third of the reach apart, so no crossing is stepped over.
        var floors: [(point: PlanPoint, height: Int64)] = []
        for point in UndergroundPath.samples(mall.path, every: reach / 3) {
            guard let ground = groundHeight(at: point) else { throw .groundNotLoaded }
            floors.append((point, ground - mall.level.depth))
        }
        let minX = mall.path.map(\.x).min()! - reach, maxX = mall.path.map(\.x).max()! + reach
        let minY = mall.path.map(\.y).min()! - reach, maxY = mall.path.map(\.y).max()! + reach
        for edge in network.edges where edge.structure == .tunnel || edge.sections.contains(where: { $0.kind == .tunnel }) {
            // An edge lies within the box of its ends and control points.
            guard let from = network.node(edge.from)?.position, let to = network.node(edge.to)?.position else { continue }
            let corners = [from.plan, to.plan] + edge.curve.controlPoints
            guard corners.contains(where: { $0.x >= minX }), corners.contains(where: { $0.x <= maxX }),
                  corners.contains(where: { $0.y >= minY }), corners.contains(where: { $0.y <= maxY }),
                  let geometry = network.geometry(of: edge.id) else { continue }
            for stretch in ClearanceShape.underground(structure: edge.structure, sections: edge.sections, length: geometry.length)
            where stretch.lowerBound < stretch.upperBound {
                let points = geometry.points(from: stretch.lowerBound, to: stretch.upperBound)
                for (p, q) in zip(points, points.dropFirst())
                where max(p.x, q.x) >= minX && min(p.x, q.x) <= maxX && max(p.y, q.y) >= minY && min(p.y, q.y) <= maxY {
                    for floor in floors {
                        let foot = UndergroundPath.foot(of: floor.point, on: p.plan, q.plan)
                        guard UndergroundPath.squared(foot.point, floor.point) < reach * reach else { continue }
                        let rail = p.z + UndergroundPath.part(q.z - p.z, foot.along, foot.whole)
                        if abs(rail - floor.height) < UndergroundRules.tunnelClearance { return edge.id }
                    }
                }
            }
        }
        return nil
    }

    /// Removes the malls `gone` names, their assets written off.
    private mutating func removeUndergroundMalls(where gone: (UndergroundMallSegment) -> Bool) {
        let removed = underground.malls.filter(gone)
        guard !removed.isEmpty else { return }
        var ledger = underground
        ledger.malls.removeAll(where: gone)
        for mall in removed {
            ledger.update(mall.a)
            ledger.update(mall.b)
        }
        underground = ledger
        for mall in removed { disposeAsset(.undergroundMall, owner: mall.id.rawValue) }
    }

    /// Takes away what is under station `id`, which is being removed: its
    /// links, and the malls that join it.
    mutating func forgetUnderground(of id: StationID) {
        guard underground[id] != nil else { return }
        removeUndergroundMalls { $0.joins(id) }
        underground.update(id) { $0 = [] }
        disposeAsset(.verticalLink, owner: id.rawValue)
    }

    // MARK: - Settlement

    /// Settles day `day` of every mall, and the upkeep of every link, as one
    /// ledger row at `time` (decision 1854).
    mutating func settleUnderground(day: Int64, time: GameTime) {
        let ledger = underground
        guard ledger != .empty else { return }
        var takings = Money.zero, malls = Money.zero, links = Money.zero
        for mall in ledger.malls {
            let result = undergroundMallDay(of: mall.id, onDay: day)
            takings = takings + result.takings
            malls = malls + result.upkeep
        }
        for link in ledger.stations.flatMap(\.links) {
            links = links + link.kind.upkeep
        }
        // Decision 2194: in whole dollars at the world's modifier, as the
        // depots' sidings are.
        links = Self.wholeDollars(ruleModifiers.maintenanceCost(links).amount)
        guard takings > .zero || malls > .zero || links > .zero else { return }
        write(LedgerEntry(
            kind: .dailyUnderground, time: time, amount: takings - malls - links,
            breakdown: [
                LedgerLine(item: .undergroundMallRevenue, amount: takings),
                LedgerLine(item: .undergroundMallUpkeep, amount: .zero - malls),
                LedgerLine(item: .verticalLinkUpkeep, amount: .zero - links),
            ]
        ), day: day)
    }

    // MARK: - Validation

    /// Why what is built underground breaks a rule, or `nil`. Track laid or
    /// taken up since does not: the storeys a platform reached and the
    /// tunnels beside a mall are checked as each is built.
    func undergroundProblem() -> String? {
        let ledger = underground
        guard ledger != .empty else { return nil }
        let today = dayIndex(of: clock.now)
        func takesPassengers(_ id: StationID) -> Bool { station(id: id).map { !$0.isDepot && !$0.isSignal } ?? false }
        guard Self.isStrictlyIncreasing(ledger.malls.map(\.id.rawValue), below: ledger.nextMallID), ledger.nextMallID >= 1 else {
            return "Underground mall IDs must be unique, ascending and below the next one."
        }
        for mall in ledger.malls {
            guard mall.a <= mall.b, takesPassengers(mall.a), takesPassengers(mall.b), mall.builtDay <= today,
                  Self.undergroundBays(of: mall.path, on: mall.level, in: bounds) == mall.bays else {
                return "Underground mall \(mall.id.rawValue) must join two stations along a path a mall may take, with a bay for each 50 m."
            }
        }
        guard zip(ledger.stations, ledger.stations.dropFirst()).allSatisfy({ $0.station < $1.station }) else {
            return "What is under the stations must be listed once each, by ascending station."
        }
        for entry in ledger.stations {
            guard takesPassengers(entry.station), !entry.levels.isEmpty,
                  entry.levels == ledger.reached(at: entry.station, links: entry.links) else {
                return "Station \(entry.station.rawValue)'s storeys must be those its links and malls reach."
            }
            guard entry.links.allSatisfy({ $0.upper < $0.lower && $0.builtDay <= today }),
                  VerticalLinkKind.allCases.allSatisfy({ kind in entry.links.count { $0.kind == kind } <= UndergroundRules.maximumLinksPerKind }) else {
                return "Station \(entry.station.rawValue)'s links must go down, and be no more than a station may have."
            }
        }
        guard ledger.malls.allSatisfy({ ledger[$0.a] != nil && ledger[$0.b] != nil }) else {
            return "A station with an underground mall must list the mall's storey."
        }
        return nil
    }
}

// MARK: - Codable

extension StationUnderground: Codable {
    private enum CodingKeys: String, CodingKey {
        case station, levels, links
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        station = try container.decode(StationID.self, forKey: .station)
        levels = Set(try container.decode([StationLevelKind].self, forKey: .levels))
        links = try container.decodeIfPresent([VerticalLink].self, forKey: .links) ?? []
    }

    /// The storeys from the top down, so the same world is always the same
    /// bytes; no `"links"` without any.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(station, forKey: .station)
        try container.encode(levels.sorted(), forKey: .levels)
        if !links.isEmpty { try container.encode(links, forKey: .links) }
    }
}

extension UndergroundLedger: Codable {
    private enum CodingKeys: String, CodingKey {
        case stations, malls, nextMallID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stations = try container.decodeIfPresent([StationUnderground].self, forKey: .stations) ?? []
        malls = try container.decodeIfPresent([UndergroundMallSegment].self, forKey: .malls) ?? []
        nextMallID = try container.decode(Int.self, forKey: .nextMallID)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !stations.isEmpty { try container.encode(stations, forKey: .stations) }
        if !malls.isEmpty { try container.encode(malls, forKey: .malls) }
        try container.encode(nextMallID, forKey: .nextMallID)
    }
}
