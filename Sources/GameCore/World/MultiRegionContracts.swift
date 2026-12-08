// Decision 1245 (KANSAI-DAY1-REGION-PORTAL-CONTRACTS, Stage A): the value
// types the regions of the game and the railways between them will be
// written in, set down before the first new region of Japan opens, so the
// region maps, the record of a region the player is not on and a train's
// crossing from one region's map into the next do not need their data
// rebuilt later.
//
// Pure values, nothing more: no rule reads them yet, no save holds them
// (``SavedGame/currentVersion`` stays as it is), and every one validates
// what it decodes, as everything GameCore keeps does. Whole numbers only:
// places in ten-millionths of a degree (``GeoAnchor``), times in game
// seconds, money in ``Money``, speeds in whole km/h (as
// ``TrackSpeedLimit``), shares in per-mille or per ten thousand.

/// A region of the game: one map, played one at a time.
///
/// The four maps the game has keep the names their games were saved under
/// (`fukuoka` is Kyushu with Yamaguchi, and stays so); the five regions of
/// Japan after it are named but not open yet.
public enum RegionID: String, CaseIterable, Codable, Hashable, Sendable {
    case taiwan
    case hongKong
    case rovaniemi
    /// Kyushu and Yamaguchi: the map opened round Fukuoka.
    case fukuoka
    /// Kyoto, Osaka and Kobe, with their prefectures round them.
    case jpKansai = "jp-kansai"
    /// Nagoya and the Tokaido between Kansai and Tokyo.
    case jpNagoya = "jp-nagoya"
    /// Tokyo and the cities round it.
    case jpTokyo = "jp-tokyo"
    /// Okayama and Hiroshima, between Kansai and Yamaguchi.
    case jpSanyo = "jp-sanyo"
    /// Tsuruga, Fukui and Kanazawa.
    case jpHokuriku = "jp-hokuriku"

    /// Whether the region is in Japan.
    public var isJapanRegion: Bool {
        switch self {
        case .taiwan, .hongKong, .rovaniemi: false
        case .fukuoka, .jpKansai, .jpNagoya, .jpTokyo, .jpSanyo, .jpHokuriku: true
        }
    }

    /// Whether a game can be played on it today: the four maps the game
    /// has; the regions of Japan after Kyushu are only named.
    public var isOpenForGameplay: Bool {
        switch self {
        case .taiwan, .hongKong, .rovaniemi, .fukuoka: true
        case .jpKansai, .jpNagoya, .jpTokyo, .jpSanyo, .jpHokuriku: false
        }
    }
}

// MARK: - Border portals

/// Where a railway leaves one region's map for the next: the point on the
/// line the two maps meet at, and how a train crosses it.
///
/// A portal joins two regions both ways; ``fromRegion`` and ``toRegion``
/// only say which way ``headingDegrees`` points.
public struct BorderPortalSpec: Hashable, Sendable {
    /// Its name, `portal-<place>`.
    public let id: String
    public let fromRegion: RegionID
    public let toRegion: RegionID
    /// The point on the line where the two maps meet.
    public let position: GeoAnchor
    /// Which way a train from ``fromRegion`` to ``toRegion`` runs there, in
    /// whole degrees clockwise from north, `0..<360`.
    public let headingDegrees: Int
    /// The systems whose lines run through it (``RealRailways`` system
    /// ids, `sanyoshinkansen`), at least one, none twice.
    public let systemIDs: [String]
    /// The tunnel a train is in while it crosses, whose walls hide the map
    /// changing round it; `nil` where the line crosses in the open.
    public let tunnelSectionID: String?
    /// The speed a train is handed over at no faster than, in km/h:
    /// `1...` ``LimitedRunningCurve/maximumSpeed``.
    public let handoverSpeedLimitKmh: Int64

    /// The portal, or `nil` when any part is out of shape: an empty name,
    /// one region on both sides, a heading outside `0..<360`, no system,
    /// a system named twice or empty, an empty tunnel, or a speed limit
    /// outside `1...` ``LimitedRunningCurve/maximumSpeed``.
    public init?(
        id: String, fromRegion: RegionID, toRegion: RegionID, position: GeoAnchor, headingDegrees: Int,
        systemIDs: [String], tunnelSectionID: String?, handoverSpeedLimitKmh: Int64
    ) {
        guard !id.isEmpty, fromRegion != toRegion, (0..<360).contains(headingDegrees),
              !systemIDs.isEmpty, !systemIDs.contains(where: \.isEmpty), Self.isUnique(systemIDs),
              tunnelSectionID.map({ !$0.isEmpty }) ?? true,
              (1...LimitedRunningCurve.maximumSpeed).contains(handoverSpeedLimitKmh)
        else { return nil }
        self.id = id
        self.fromRegion = fromRegion
        self.toRegion = toRegion
        self.position = position
        self.headingDegrees = headingDegrees
        self.systemIDs = systemIDs
        self.tunnelSectionID = tunnelSectionID
        self.handoverSpeedLimitKmh = handoverSpeedLimitKmh
    }

    /// Whether it joins `a` and `b`, either way round.
    public func connects(_ a: RegionID, _ b: RegionID) -> Bool {
        (fromRegion == a && toRegion == b) || (fromRegion == b && toRegion == a)
    }

    /// The region on its other side from `region`, `nil` when it does not
    /// touch `region`.
    public func region(across region: RegionID) -> RegionID? {
        region == fromRegion ? toRegion : region == toRegion ? fromRegion : nil
    }

    /// Which way a train leaving `region` through it runs, in whole
    /// degrees from north; `nil` when it does not touch `region`.
    public func heading(leaving region: RegionID) -> Int? {
        region == fromRegion ? headingDegrees : region == toRegion ? (headingDegrees + 180) % 360 : nil
    }

    static func isUnique(_ names: [String]) -> Bool {
        for (index, name) in names.enumerated() where names[..<index].contains(name) { return false }
        return true
    }
}

extension BorderPortalSpec: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, fromRegion, toRegion, latitude, longitude, headingDegrees, systemIDs, tunnelSectionID, handoverSpeedLimitKmh
    }

    /// Decodes a portal, its place in ten-millionths of a degree as
    /// ``GeoAnchor``'s, rejecting one out of shape (``init(id:fromRegion:toRegion:position:headingDegrees:systemIDs:tunnelSectionID:handoverSpeedLimitKmh:)``).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let position = GeoAnchor(
            latitude: try container.decode(Int64.self, forKey: .latitude),
            longitude: try container.decode(Int64.self, forKey: .longitude)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .latitude, in: container,
                debugDescription: "A portal's latitude is within ±90° and its longitude from −180° up to 180°, in ten-millionths of a degree."
            )
        }
        guard let portal = BorderPortalSpec(
            id: try container.decode(String.self, forKey: .id),
            fromRegion: try container.decode(RegionID.self, forKey: .fromRegion),
            toRegion: try container.decode(RegionID.self, forKey: .toRegion),
            position: position,
            headingDegrees: try container.decode(Int.self, forKey: .headingDegrees),
            systemIDs: try container.decode([String].self, forKey: .systemIDs),
            tunnelSectionID: try container.decodeIfPresent(String.self, forKey: .tunnelSectionID),
            handoverSpeedLimitKmh: try container.decode(Int64.self, forKey: .handoverSpeedLimitKmh)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .id, in: container,
                debugDescription: "A portal has a name, two regions, a heading in 0..<360, its systems once each and a speed limit within the game's."
            )
        }
        self = portal
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(fromRegion, forKey: .fromRegion)
        try container.encode(toRegion, forKey: .toRegion)
        try container.encode(position.latitude, forKey: .latitude)
        try container.encode(position.longitude, forKey: .longitude)
        try container.encode(headingDegrees, forKey: .headingDegrees)
        try container.encode(systemIDs, forKey: .systemIDs)
        try container.encodeIfPresent(tunnelSectionID, forKey: .tunnelSectionID)
        try container.encode(handoverSpeedLimitKmh, forKey: .handoverSpeedLimitKmh)
    }
}

/// The portals between the regions of Japan, and which regions they join.
///
/// Each point is where the line meets the next region's map, measured on
/// OpenStreetMap's tracks (© OpenStreetMap contributors, ODbL 1.0):
/// the middle of the tunnel the two maps meet in, or, where the map that
/// is open already ends (Kyushu with Yamaguchi), the prefectures' border on
/// the line. Docs: `docs/decisions/1245.md`.
public enum BorderPortalCatalog {
    /// The five portals of the regions of Japan, Kyushu's first, then
    /// eastward.
    public static let japan: [BorderPortalSpec] = [
        // Yamaguchi stays in Kyushu's map, so its border with Hiroshima is
        // the portal: the Oze River bridge between Iwakuni Tunnel
        // (Yamaguchi) and Otake Tunnel (Hiroshima).
        portal("portal-kanmon", .fukuoka, .jpSanyo, 342_275_036, 1_321_866_577, heading: 29,
               ["sanyoshinkansen"], tunnel: "sanyo-iwakuni-tunnel", kmh: 300),
        // Kobe Tunnel (7.97 km), the first west of Shin-Kobe: Shin-Kobe is
        // Kansai's.
        portal("portal-sanyo-kansai", .jpSanyo, .jpKansai, 346_978_189, 1_351_523_830, heading: 80,
               ["sanyoshinkansen"], tunnel: "sanyo-kobe-tunnel", kmh: 275),
        // Shiga is Kansai's, so the border with Gifu, east of Maibara, in
        // the tunnel there (it has no name on the map).
        portal("portal-tokaido-central", .jpKansai, .jpNagoya, 353_610_561, 1_364_133_866, heading: 95,
               ["tokaidoshinkansen"], tunnel: nil, kmh: 285),
        // Shin-Tanna Tunnel (7.96 km), Atami to Mishima.
        portal("portal-tokaido-east", .jpNagoya, .jpTokyo, 351_039_112, 1_390_197_404, heading: 98,
               ["tokaidoshinkansen"], tunnel: "tokaido-shin-tanna-tunnel", kmh: 285),
        // Shin-Hokuriku Tunnel (19.8 km), north of Tsuruga.
        portal("portal-hokuriku-south", .jpKansai, .jpHokuriku, 357_476_813, 1_361_350_306, heading: 17,
               ["hokurikushinkansen"], tunnel: "hokuriku-shin-hokuriku-tunnel", kmh: 260),
    ]

    /// Every portal the game knows.
    public static var all: [BorderPortalSpec] { japan }

    /// The portal named `id` among `portals`, `nil` when none is.
    public static func portal(id: String, in portals: [BorderPortalSpec] = all) -> BorderPortalSpec? {
        portals.first { $0.id == id }
    }

    /// The portals among `portals` that `region` has, in their order.
    public static func portals(touching region: RegionID, in portals: [BorderPortalSpec] = all) -> [BorderPortalSpec] {
        portals.filter { $0.region(across: region) != nil }
    }

    /// The portals among `portals` between `a` and `b`, in their order.
    public static func portals(between a: RegionID, and b: RegionID, in portals: [BorderPortalSpec] = all) -> [BorderPortalSpec] {
        portals.filter { $0.connects(a, b) }
    }

    /// The regions a railway through one of `portals` reaches from
    /// `region`, each once, in the order of ``RegionID/allCases``.
    public static func neighbours(of region: RegionID, in portals: [BorderPortalSpec] = all) -> [RegionID] {
        let across = portals.compactMap { $0.region(across: region) }
        return RegionID.allCases.filter(across.contains)
    }

    private static func portal(
        _ id: String, _ from: RegionID, _ to: RegionID, _ latitude: Int64, _ longitude: Int64, heading: Int,
        _ systems: [String], tunnel: String?, kmh: Int64
    ) -> BorderPortalSpec {
        guard let position = GeoAnchor(latitude: latitude, longitude: longitude),
              let portal = BorderPortalSpec(
                  id: id, fromRegion: from, toRegion: to, position: position, headingDegrees: heading,
                  systemIDs: systems, tunnelSectionID: tunnel, handoverSpeedLimitKmh: kmh
              )
        else { preconditionFailure("BorderPortalCatalog: \(id) is out of shape") }
        return portal
    }
}

// MARK: - The record of a region the player is not on

/// A part of the day a line's service is counted in.
public enum ServicePeriod: String, CaseIterable, Codable, Hashable, Sendable {
    case morningPeak
    case offPeak
    case eveningPeak
    case lateNight
}

/// How a region ran, kept when the player leaves it for another (and at
/// each midnight), so it can go on in figures while no train of it moves:
/// a day's money, its cities' growth, each line's service through the day
/// and the passengers through its portals.
public struct RegionStatisticalSnapshot: Equatable, Sendable {
    public let regionID: RegionID
    /// When it was taken, in game seconds (``GameTime/seconds``), `0` or
    /// later.
    public let capturedAtSeconds: Int64
    /// A day's fares and other takings, `0` or more.
    public let dailyRevenue: Money
    /// A day's running costs (power, upkeep, staff), `0` or more.
    public let dailyOperatingCost: Money
    /// How much its cities grow in a day, per ten thousand: `25` is
    /// 0.25 %; below zero when they shrink.
    public let cityGrowthRate: Int64
    /// Each line's service, each line once.
    public let lineMetrics: [LineMetrics]
    /// The passengers and trains through each of its portals, each portal
    /// once.
    public let portalFlows: [PortalFlow]

    /// An empty record of `regionID`: no money, no growth, no lines and no
    /// portals, taken at second 0.
    public init(emptyLedgerFor regionID: RegionID) {
        self.regionID = regionID
        capturedAtSeconds = 0
        dailyRevenue = .zero
        dailyOperatingCost = .zero
        cityGrowthRate = 0
        lineMetrics = []
        portalFlows = []
    }

    /// The record, or `nil` when a time or an amount is below zero or a
    /// line or a portal is in it twice.
    public init?(
        regionID: RegionID, capturedAtSeconds: Int64, dailyRevenue: Money, dailyOperatingCost: Money, cityGrowthRate: Int64,
        lineMetrics: [LineMetrics], portalFlows: [PortalFlow]
    ) {
        guard capturedAtSeconds >= 0, dailyRevenue >= .zero, dailyOperatingCost >= .zero,
              BorderPortalSpec.isUnique(lineMetrics.map(\.lineID)), BorderPortalSpec.isUnique(portalFlows.map(\.portalID))
        else { return nil }
        self.regionID = regionID
        self.capturedAtSeconds = capturedAtSeconds
        self.dailyRevenue = dailyRevenue
        self.dailyOperatingCost = dailyOperatingCost
        self.cityGrowthRate = cityGrowthRate
        self.lineMetrics = lineMetrics
        self.portalFlows = portalFlows
    }

    /// A line's service through the day.
    public struct LineMetrics: Equatable, Sendable {
        /// The line, as the region's map names it.
        public let lineID: String
        /// Its service in each part of the day it runs in, in the order of
        /// ``ServicePeriod/allCases``, each part once.
        public let periods: [PeriodMetrics]

        /// The line's figures, or `nil` for an empty name or parts of the
        /// day out of order or twice.
        public init?(lineID: String, periods: [PeriodMetrics]) {
            guard !lineID.isEmpty, ServicePeriod.inOrder(periods.map(\.period)) else { return nil }
            self.lineID = lineID
            self.periods = periods
        }
    }

    /// A line's service in one part of the day.
    public struct PeriodMetrics: Equatable, Sendable {
        public let period: ServicePeriod
        /// Seconds between its trains, `0` when none runs.
        public let headwaySeconds: Int64
        /// Seats an hour, each way.
        public let seatsPerHour: Int64
        /// The share of its trains on time, per-mille: `0...1000`.
        public let onTimePerMille: Int
        /// How late its trains were on average, in seconds.
        public let averageDelaySeconds: Int64
        /// How many of its trains were how late.
        public let delays: DelaySpread

        /// The figures, or `nil` when one is below zero or the on-time
        /// share is over 1000.
        public init?(
            period: ServicePeriod, headwaySeconds: Int64, seatsPerHour: Int64, onTimePerMille: Int, averageDelaySeconds: Int64,
            delays: DelaySpread
        ) {
            guard headwaySeconds >= 0, seatsPerHour >= 0, (0...1000).contains(onTimePerMille), averageDelaySeconds >= 0 else { return nil }
            self.period = period
            self.headwaySeconds = headwaySeconds
            self.seatsPerHour = seatsPerHour
            self.onTimePerMille = onTimePerMille
            self.averageDelaySeconds = averageDelaySeconds
            self.delays = delays
        }
    }

    /// How many trains were how late: within a minute, five, fifteen, or
    /// more.
    public struct DelaySpread: Equatable, Sendable {
        public let withinOneMinute: Int64
        public let withinFiveMinutes: Int64
        public let withinFifteenMinutes: Int64
        public let overFifteenMinutes: Int64

        /// No trains.
        public static let empty = DelaySpread(unchecked: 0, 0, 0, 0)

        /// The counts, or `nil` when one is below zero.
        public init?(withinOneMinute: Int64, withinFiveMinutes: Int64, withinFifteenMinutes: Int64, overFifteenMinutes: Int64) {
            guard withinOneMinute >= 0, withinFiveMinutes >= 0, withinFifteenMinutes >= 0, overFifteenMinutes >= 0 else { return nil }
            self.init(unchecked: withinOneMinute, withinFiveMinutes, withinFifteenMinutes, overFifteenMinutes)
        }

        private init(unchecked one: Int64, _ five: Int64, _ fifteen: Int64, _ over: Int64) {
            withinOneMinute = one
            withinFiveMinutes = five
            withinFifteenMinutes = fifteen
            overFifteenMinutes = over
        }
    }

    /// The passengers and trains through one portal of the region, a day.
    public struct PortalFlow: Equatable, Sendable {
        /// The portal (``BorderPortalSpec/id``).
        public let portalID: String
        /// Passengers a day leaving the region through it.
        public let outboundPassengers: Int64
        /// Passengers a day coming into the region through it.
        public let inboundPassengers: Int64
        /// Its trains' headways each way, in each part of the day there
        /// are any, in the order of ``ServicePeriod/allCases``.
        public let headways: [PortalHeadway]

        /// The flow, or `nil` for an empty portal name, a count below
        /// zero, or parts of the day out of order or twice.
        public init?(portalID: String, outboundPassengers: Int64, inboundPassengers: Int64, headways: [PortalHeadway]) {
            guard !portalID.isEmpty, outboundPassengers >= 0, inboundPassengers >= 0, ServicePeriod.inOrder(headways.map(\.period))
            else { return nil }
            self.portalID = portalID
            self.outboundPassengers = outboundPassengers
            self.inboundPassengers = inboundPassengers
            self.headways = headways
        }
    }

    /// Seconds between the trains through a portal each way in one part of
    /// the day, `0` when none runs that way.
    public struct PortalHeadway: Equatable, Sendable {
        public let period: ServicePeriod
        public let outboundHeadwaySeconds: Int64
        public let inboundHeadwaySeconds: Int64

        /// The headways, or `nil` when one is below zero.
        public init?(period: ServicePeriod, outboundHeadwaySeconds: Int64, inboundHeadwaySeconds: Int64) {
            guard outboundHeadwaySeconds >= 0, inboundHeadwaySeconds >= 0 else { return nil }
            self.period = period
            self.outboundHeadwaySeconds = outboundHeadwaySeconds
            self.inboundHeadwaySeconds = inboundHeadwaySeconds
        }
    }
}

extension ServicePeriod {
    /// Whether `periods` follow the order of ``allCases``, none twice.
    static func inOrder(_ periods: [ServicePeriod]) -> Bool {
        let ranks = periods.compactMap { period in allCases.firstIndex(of: period) }
        return zip(ranks, ranks.dropFirst()).allSatisfy { $0 < $1 }
    }
}

// MARK: - A train crossing a portal

/// A train handed from one region's map to the next through a portal: what
/// it is, when it crosses, who is aboard, and, when the player is riding
/// or driving it, how to go on doing so on the other side.
public struct PortalHandover: Equatable, Sendable {
    /// Which way it runs on its line: toward the line's origin (up) or
    /// away from it (down).
    public enum Direction: String, CaseIterable, Codable, Hashable, Sendable {
        case up
        case down
    }

    /// The passengers aboard: all of them, and how many of them are bound
    /// for each hub of the region it is going into.
    public struct AboardPassengers: Equatable, Sendable {
        public let total: Int64
        /// Each hub once; together at most ``total`` (the rest go on past
        /// the region's hubs).
        public let byHub: [HubCount]

        /// No one aboard.
        public static let empty = AboardPassengers(unchecked: 0, [])

        /// The count, or `nil` when one is below zero, a hub is unnamed or
        /// in it twice, or the hubs hold more than ``total``.
        public init?(total: Int64, byHub: [HubCount]) {
            guard total >= 0, BorderPortalSpec.isUnique(byHub.map(\.hubID)) else { return nil }
            var sum: Int64 = 0
            for hub in byHub {
                let (next, overflow) = sum.addingReportingOverflow(hub.passengers)
                guard !overflow else { return nil }
                sum = next
            }
            guard sum <= total else { return nil }
            self.init(unchecked: total, byHub)
        }

        private init(unchecked total: Int64, _ byHub: [HubCount]) {
            self.total = total
            self.byHub = byHub
        }
    }

    /// The passengers bound for one hub.
    public struct HubCount: Equatable, Sendable {
        /// The hub, as the region's map names its station.
        public let hubID: String
        public let passengers: Int64

        /// The count, or `nil` for an unnamed hub or one below zero.
        public init?(hubID: String, passengers: Int64) {
            guard !hubID.isEmpty, passengers >= 0 else { return nil }
            self.hubID = hubID
            self.passengers = passengers
        }
    }

    /// The portal (``BorderPortalSpec/id``).
    public let portalID: String
    public let fromRegion: RegionID
    public let toRegion: RegionID
    public let direction: Direction
    /// Its train number, the same on both maps (`Nozomi 1`).
    public let trainNumber: String
    /// Its service (`nozomi`, `hikari`, `kodama`, `mizuho`, `sakura`).
    public let serviceTier: String
    /// Its rolling stock, as the game's train list names it.
    public let rollingStockID: String
    /// Its cars, `1` or more.
    public let carCount: Int
    /// When it crosses, in game seconds (``GameTime/seconds``), `0` or
    /// later: one clock for every region.
    public let crossingTimeSeconds: Int64
    /// How late it crosses against its timetable, in seconds; below zero
    /// when early.
    public let delaySeconds: Int64
    public let aboardPassengers: AboardPassengers
    /// Set while the player's camera follows it, so it follows it on.
    public let cameraFollowToken: String?
    /// Its power notch while the player drives it, `0` or more.
    public let manualDriveThrottle: Int?
    /// Its brake step while the player drives it, `0` or more; never with
    /// power on.
    public let brakeStep: Int?
    /// Its speed while the player drives it, in km/h:
    /// `0...` ``LimitedRunningCurve/maximumSpeed``.
    public let speedKmh: Int64?

    /// The handover, or `nil` when any part is out of shape: an empty name,
    /// one region on both sides, no cars, a time before second 0, an empty
    /// camera token, a notch or a speed below zero, power and brake
    /// together, or a speed over the game's.
    public init?(
        portalID: String, fromRegion: RegionID, toRegion: RegionID, direction: Direction, trainNumber: String, serviceTier: String,
        rollingStockID: String, carCount: Int, crossingTimeSeconds: Int64, delaySeconds: Int64, aboardPassengers: AboardPassengers,
        cameraFollowToken: String? = nil, manualDriveThrottle: Int? = nil, brakeStep: Int? = nil, speedKmh: Int64? = nil
    ) {
        guard !portalID.isEmpty, fromRegion != toRegion, !trainNumber.isEmpty, !serviceTier.isEmpty, !rollingStockID.isEmpty,
              carCount >= 1, crossingTimeSeconds >= 0,
              cameraFollowToken.map({ !$0.isEmpty }) ?? true,
              (manualDriveThrottle ?? 0) >= 0, (brakeStep ?? 0) >= 0, !((manualDriveThrottle ?? 0) > 0 && (brakeStep ?? 0) > 0),
              speedKmh.map({ (0...LimitedRunningCurve.maximumSpeed).contains($0) }) ?? true
        else { return nil }
        self.portalID = portalID
        self.fromRegion = fromRegion
        self.toRegion = toRegion
        self.direction = direction
        self.trainNumber = trainNumber
        self.serviceTier = serviceTier
        self.rollingStockID = rollingStockID
        self.carCount = carCount
        self.crossingTimeSeconds = crossingTimeSeconds
        self.delaySeconds = delaySeconds
        self.aboardPassengers = aboardPassengers
        self.cameraFollowToken = cameraFollowToken
        self.manualDriveThrottle = manualDriveThrottle
        self.brakeStep = brakeStep
        self.speedKmh = speedKmh
    }

    /// Whether it crosses through `portal`: the portal it names, between
    /// the two regions the portal joins.
    public func crosses(_ portal: BorderPortalSpec) -> Bool {
        portal.id == portalID && portal.connects(fromRegion, toRegion)
    }

    /// Whether the player is riding or driving it, so the next map takes
    /// the camera or the cab over.
    public var isFollowed: Bool {
        cameraFollowToken != nil || manualDriveThrottle != nil || brakeStep != nil || speedKmh != nil
    }
}

// MARK: - Coding

private func corrupted<Key: CodingKey>(_ key: Key, _ container: KeyedDecodingContainer<Key>, _ what: String) -> DecodingError {
    DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: what)
}

extension RegionStatisticalSnapshot: Codable {
    private enum CodingKeys: String, CodingKey {
        case regionID, capturedAtSeconds, dailyRevenue, dailyOperatingCost, cityGrowthRate, lineMetrics, portalFlows
    }

    /// Decodes a record; everything but the region and its time may be
    /// left out (none: no money, no growth, no lines, no portals).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let snapshot = RegionStatisticalSnapshot(
            regionID: try container.decode(RegionID.self, forKey: .regionID),
            capturedAtSeconds: try container.decode(Int64.self, forKey: .capturedAtSeconds),
            dailyRevenue: try container.decodeIfPresent(Money.self, forKey: .dailyRevenue) ?? .zero,
            dailyOperatingCost: try container.decodeIfPresent(Money.self, forKey: .dailyOperatingCost) ?? .zero,
            cityGrowthRate: try container.decodeIfPresent(Int64.self, forKey: .cityGrowthRate) ?? 0,
            lineMetrics: try container.decodeIfPresent([LineMetrics].self, forKey: .lineMetrics) ?? [],
            portalFlows: try container.decodeIfPresent([PortalFlow].self, forKey: .portalFlows) ?? []
        ) else {
            throw corrupted(.capturedAtSeconds, container, "A region's record has no time or amount below zero, and each line and portal once.")
        }
        self = snapshot
    }
}

extension RegionStatisticalSnapshot.LineMetrics: Codable {
    private enum CodingKeys: String, CodingKey {
        case lineID, periods
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let metrics = Self(
            lineID: try container.decode(String.self, forKey: .lineID),
            periods: try container.decodeIfPresent([RegionStatisticalSnapshot.PeriodMetrics].self, forKey: .periods) ?? []
        ) else {
            throw corrupted(.lineID, container, "A line has a name and its parts of the day in order, each once.")
        }
        self = metrics
    }
}

extension RegionStatisticalSnapshot.PeriodMetrics: Codable {
    private enum CodingKeys: String, CodingKey {
        case period, headwaySeconds, seatsPerHour, onTimePerMille, averageDelaySeconds, delays
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let metrics = Self(
            period: try container.decode(ServicePeriod.self, forKey: .period),
            headwaySeconds: try container.decode(Int64.self, forKey: .headwaySeconds),
            seatsPerHour: try container.decode(Int64.self, forKey: .seatsPerHour),
            onTimePerMille: try container.decode(Int.self, forKey: .onTimePerMille),
            averageDelaySeconds: try container.decodeIfPresent(Int64.self, forKey: .averageDelaySeconds) ?? 0,
            delays: try container.decodeIfPresent(RegionStatisticalSnapshot.DelaySpread.self, forKey: .delays) ?? .empty
        ) else {
            throw corrupted(.period, container, "A part of the day's figures are 0 or more, its on-time share at most 1000 per mille.")
        }
        self = metrics
    }
}

extension RegionStatisticalSnapshot.DelaySpread: Codable {
    private enum CodingKeys: String, CodingKey {
        case withinOneMinute, withinFiveMinutes, withinFifteenMinutes, overFifteenMinutes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let spread = Self(
            withinOneMinute: try container.decodeIfPresent(Int64.self, forKey: .withinOneMinute) ?? 0,
            withinFiveMinutes: try container.decodeIfPresent(Int64.self, forKey: .withinFiveMinutes) ?? 0,
            withinFifteenMinutes: try container.decodeIfPresent(Int64.self, forKey: .withinFifteenMinutes) ?? 0,
            overFifteenMinutes: try container.decodeIfPresent(Int64.self, forKey: .overFifteenMinutes) ?? 0
        ) else {
            throw corrupted(.withinOneMinute, container, "Trains are counted 0 or more.")
        }
        self = spread
    }
}

extension RegionStatisticalSnapshot.PortalFlow: Codable {
    private enum CodingKeys: String, CodingKey {
        case portalID, outboundPassengers, inboundPassengers, headways
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let flow = Self(
            portalID: try container.decode(String.self, forKey: .portalID),
            outboundPassengers: try container.decodeIfPresent(Int64.self, forKey: .outboundPassengers) ?? 0,
            inboundPassengers: try container.decodeIfPresent(Int64.self, forKey: .inboundPassengers) ?? 0,
            headways: try container.decodeIfPresent([RegionStatisticalSnapshot.PortalHeadway].self, forKey: .headways) ?? []
        ) else {
            throw corrupted(.portalID, container, "A portal's flow names it, counts 0 or more and has its parts of the day in order, each once.")
        }
        self = flow
    }
}

extension RegionStatisticalSnapshot.PortalHeadway: Codable {
    private enum CodingKeys: String, CodingKey {
        case period, outboundHeadwaySeconds, inboundHeadwaySeconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let headway = Self(
            period: try container.decode(ServicePeriod.self, forKey: .period),
            outboundHeadwaySeconds: try container.decodeIfPresent(Int64.self, forKey: .outboundHeadwaySeconds) ?? 0,
            inboundHeadwaySeconds: try container.decodeIfPresent(Int64.self, forKey: .inboundHeadwaySeconds) ?? 0
        ) else {
            throw corrupted(.period, container, "A portal's headways are 0 or more.")
        }
        self = headway
    }
}

extension PortalHandover: Codable {
    private enum CodingKeys: String, CodingKey {
        case portalID, fromRegion, toRegion, direction, trainNumber, serviceTier, rollingStockID, carCount, crossingTimeSeconds,
             delaySeconds, aboardPassengers, cameraFollowToken, manualDriveThrottle, brakeStep, speedKmh
    }

    /// Decodes a handover; its delay (none), its passengers (no one) and
    /// what the player was doing on it (nothing) may be left out.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let handover = PortalHandover(
            portalID: try container.decode(String.self, forKey: .portalID),
            fromRegion: try container.decode(RegionID.self, forKey: .fromRegion),
            toRegion: try container.decode(RegionID.self, forKey: .toRegion),
            direction: try container.decode(Direction.self, forKey: .direction),
            trainNumber: try container.decode(String.self, forKey: .trainNumber),
            serviceTier: try container.decode(String.self, forKey: .serviceTier),
            rollingStockID: try container.decode(String.self, forKey: .rollingStockID),
            carCount: try container.decode(Int.self, forKey: .carCount),
            crossingTimeSeconds: try container.decode(Int64.self, forKey: .crossingTimeSeconds),
            delaySeconds: try container.decodeIfPresent(Int64.self, forKey: .delaySeconds) ?? 0,
            aboardPassengers: try container.decodeIfPresent(AboardPassengers.self, forKey: .aboardPassengers) ?? .empty,
            cameraFollowToken: try container.decodeIfPresent(String.self, forKey: .cameraFollowToken),
            manualDriveThrottle: try container.decodeIfPresent(Int.self, forKey: .manualDriveThrottle),
            brakeStep: try container.decodeIfPresent(Int.self, forKey: .brakeStep),
            speedKmh: try container.decodeIfPresent(Int64.self, forKey: .speedKmh)
        ) else {
            throw corrupted(.portalID, container, "A handover names its portal, two regions, its train and at least one car, and its cab within the game's limits.")
        }
        self = handover
    }
}

extension PortalHandover.AboardPassengers: Codable {
    private enum CodingKeys: String, CodingKey {
        case total, byHub
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let aboard = Self(
            total: try container.decode(Int64.self, forKey: .total),
            byHub: try container.decodeIfPresent([PortalHandover.HubCount].self, forKey: .byHub) ?? []
        ) else {
            throw corrupted(.total, container, "The passengers aboard are 0 or more, each hub once, the hubs together at most the total.")
        }
        self = aboard
    }
}

extension PortalHandover.HubCount: Codable {
    private enum CodingKeys: String, CodingKey {
        case hubID, passengers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let hub = Self(
            hubID: try container.decode(String.self, forKey: .hubID),
            passengers: try container.decode(Int64.self, forKey: .passengers)
        ) else {
            throw corrupted(.hubID, container, "A hub has a name and 0 or more passengers.")
        }
        self = hub
    }
}
