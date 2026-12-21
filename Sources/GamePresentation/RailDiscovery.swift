import Foundation
import GameCore

// Decision 1089 (REF-RAIL-DISCOVERY): curated scenic railway viewpoints,
// live network search (with acquisition status, running train counts, and
// station classes), and one-tap guided tour mode seamlessly bridged to
// CameraSpots (decision 1081) and CurrentPlaceName (decision 1074).
// Pure presentation: GameCore and save files never read or write it.

/// One of the real-world regions with curated railway scenic viewpoints.
public enum RailDiscoveryRegion: String, CaseIterable, Hashable, Sendable, Identifiable {
    case taiwan
    case kyushu
    /// Decision 1278: Japan's Kansai map (Osaka, Kyoto, Kobe), apart from
    /// Kyushu's.
    case kansai
    case hongKong
    case rovaniemi

    public var id: String { rawValue }

    /// ISO 3166-1 alpha-2 country/territory code matching ``CountryLookup``.
    public var countryCode: String {
        switch self {
        case .taiwan: "TW"
        case .kyushu, .kansai: "JP"
        case .hongKong: "HK"
        case .rovaniemi: "FI"
        }
    }

    /// Approximate geographic bounds `(minLat, maxLat, minLon, maxLon)` for
    /// validating curated coordinates in this region.
    public var coordinateBounds: (minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double) {
        switch self {
        case .taiwan: (21.8, 25.5, 119.3, 122.2)
        case .kyushu: (30.8, 34.2, 129.3, 132.1)
        // Decision 1278: the Kansai map pack's extent (`pack.json`).
        case .kansai: (34.1, 35.9, 134.9, 136.5)
        case .hongKong: (22.1, 22.6, 113.8, 114.5)
        case .rovaniemi: (66.1, 67.0, 25.0, 26.8)
        }
    }

    /// Trilingual region label.
    public func name(in language: DisplayLanguage) -> String {
        switch self {
        case .taiwan:
            switch language {
            case .traditionalChinese: "台灣"
            case .english: "Taiwan"
            case .japanese: "台湾"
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
        case .hongKong:
            switch language {
            case .traditionalChinese: "香港"
            case .english: "Hong Kong"
            case .japanese: "香港"
            }
        case .rovaniemi:
            switch language {
            case .traditionalChinese: "芬蘭羅瓦涅米"
            case .english: "Rovaniemi, Finland"
            case .japanese: "フィンランド・ロヴァニエミ"
            }
        }
    }

    /// Detects the discovery region for `world` from its geographic anchor,
    /// returning `nil` on blank maps or outside the four curated regions.
    public static func detect(for world: GameWorld) -> RailDiscoveryRegion? {
        guard let anchor = world.geoAnchor else { return nil }
        return detect(for: anchor)
    }

    /// Detects the discovery region for `anchor`. Decision 1278: Japan
    /// has two maps, Kyushu's (with Yamaguchi, west of 132.5° E) and
    /// Kansai's (east of 135° E), told apart by the longitude.
    public static func detect(for anchor: GeoAnchor) -> RailDiscoveryRegion? {
        switch CountryLookup.country(at: anchor) {
        case "TW": .taiwan
        case "JP": anchor.longitudeDegrees >= japanEastOfKyushu ? .kansai : .kyushu
        case "HK": .hongKong
        case "FI": .rovaniemi
        default: nil
        }
    }

    /// Decision 1278: the longitude between Japan's two maps, halfway
    /// between Kyushu's map's east edge (Yamaguchi) and Kansai's west edge.
    static let japanEastOfKyushu = 133.75
}

/// Theme category for curated railway scenic viewpoints.
public enum RailScenicCategory: String, CaseIterable, Hashable, Sendable, Identifiable {
    /// Major multi-line terminals and rail junctions.
    case hub
    /// Coastal corridors, mountain valleys, and scenic bridges.
    case scenic
    /// Urban viaducts, elevated corridors, and skyline crossings.
    case elevated
    /// Historic railway stations and classic termini.
    case heritage

    public var id: String { rawValue }

    /// SF Symbol representing this category.
    public var symbolName: String {
        switch self {
        case .hub: "arrow.triangle.branch"
        case .scenic: "mountain.2.fill"
        case .elevated: "building.2.fill"
        case .heritage: "clock.fill"
        }
    }

    /// Trilingual category title.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .hub:
            switch language {
            case .traditionalChinese: "樞紐匯流"
            case .english: "Rail Hubs"
            case .japanese: "ターミナル"
            }
        case .scenic:
            switch language {
            case .traditionalChinese: "山海絕景"
            case .english: "Mountains & Coast"
            case .japanese: "山海絶景"
            }
        case .elevated:
            switch language {
            case .traditionalChinese: "都會高架"
            case .english: "Urban Elevated"
            case .japanese: "都市高架"
            }
        case .heritage:
            switch language {
            case .traditionalChinese: "歷史名站"
            case .english: "Heritage Stations"
            case .japanese: "歴史名駅"
            }
        }
    }
}

/// Filter for player ownership status in the live network search.
public enum RailDiscoveryOwnershipFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case all
    case owned
    case unacquired

    public var id: String { rawValue }

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .all:
            language.text("All", "全部")
        case .owned:
            language.text("In service", "營運中")
        case .unacquired:
            language.text("Unacquired", "未收購")
        }
    }
}

/// A curated scenic railway viewpoint with real-world WGS-84 coordinates,
/// recommended 3D camera framing, theme category, and trilingual guide notes.
public struct RailScenicSpot: Identifiable, Hashable, Sendable {
    public let id: String
    public let region: RailDiscoveryRegion
    public let category: RailScenicCategory
    public let latitude: Double
    public let longitude: Double
    /// Recommended 3D camera distance in metres.
    public let distance: Double
    /// Recommended 3D camera yaw in degrees clockwise from north.
    public let headingDegrees: Double
    /// Recommended 3D camera pitch in degrees from straight down.
    public let pitchDegrees: Double
    public let titleZH: String
    public let titleEN: String
    public let titleJA: String
    public let guideZH: String
    public let guideEN: String
    public let guideJA: String

    public init(
        id: String,
        region: RailDiscoveryRegion,
        category: RailScenicCategory,
        latitude: Double,
        longitude: Double,
        distance: Double,
        headingDegrees: Double,
        pitchDegrees: Double,
        titleZH: String,
        titleEN: String,
        titleJA: String,
        guideZH: String,
        guideEN: String,
        guideJA: String
    ) {
        self.id = id
        self.region = region
        self.category = category
        self.latitude = latitude
        self.longitude = longitude
        self.distance = distance
        self.headingDegrees = headingDegrees
        self.pitchDegrees = pitchDegrees
        self.titleZH = titleZH
        self.titleEN = titleEN
        self.titleJA = titleJA
        self.guideZH = guideZH
        self.guideEN = guideEN
        self.guideJA = guideJA
    }

    public var coordinate: RealRailways.Coordinate {
        RealRailways.Coordinate(latitude: latitude, longitude: longitude)
    }

    /// Heading in radians clockwise from north.
    public var headingRadians: Double {
        headingDegrees * .pi / 180
    }

    /// Pitch in radians from straight down.
    public var pitchRadians: Double {
        pitchDegrees * .pi / 180
    }

    public func title(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: titleZH
        case .english: titleEN
        case .japanese: titleJA
        }
    }

    public func guideNote(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: guideZH
        case .english: guideEN
        case .japanese: guideJA
        }
    }

    /// Converts this curated viewpoint into a ``CameraSpot`` in `frame`,
    /// ready for 3D/2D camera flight or saving into ``CameraSpotStore``.
    public func cameraSpot(in frame: RealWorldFrame, language: DisplayLanguage) -> CameraSpot {
        let pos = frame.worldPosition(latitude: latitude, longitude: longitude)
        return CameraSpot(
            name: title(in: language),
            worldX: pos.x,
            worldY: pos.y,
            targetElevation: 0,
            distance: distance,
            heading: headingRadians,
            pitch: pitchRadians,
            lean: 0,
            savedIn3D: true
        )
    }

    /// Whether this viewpoint falls inside `world`'s active map bounds.
    public func isWithinMap(world: GameWorld) -> Bool {
        guard let frame = RealWorldFrame(world: world) else { return false }
        let pos = frame.worldPosition(latitude: latitude, longitude: longitude)
        let region = WorldRegion(bounds: world.bounds)
        return pos.x >= region.minX && pos.x <= region.maxX
            && pos.y >= region.minY && pos.y <= region.maxY
    }

    /// Whether `normalizedQuery` matches any trilingual title, guide note,
    /// category label, or region label.
    public func matches(normalizedQuery: String) -> Bool {
        guard !normalizedQuery.isEmpty else { return true }
        let fields = [
            titleZH, titleEN, titleJA,
            guideZH, guideEN, guideJA,
            category.title(in: .traditionalChinese),
            category.title(in: .english),
            category.title(in: .japanese),
            region.name(in: .traditionalChinese),
            region.name(in: .english),
            region.name(in: .japanese),
        ]
        return fields.contains { RailDiscovery.normalize($0).contains(normalizedQuery) }
    }
}

/// Live status of a railway line shown in the discovery network search.
public struct RailDiscoveryRoute: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let systemName: String
    public let isAcquired: Bool
    /// Whether this is a player-built line (as opposed to an acquired real line).
    public let isPlayerBuilt: Bool
    /// Number of active/assigned trains currently running on this line.
    public let activeTrainCount: Int
    public let stationCount: Int
    public let worldX: Double
    public let worldY: Double
    /// Searchable tokens across languages.
    public let searchTerms: [String]

    public init(
        id: String,
        name: String,
        subtitle: String,
        systemName: String,
        isAcquired: Bool,
        isPlayerBuilt: Bool,
        activeTrainCount: Int,
        stationCount: Int,
        worldX: Double,
        worldY: Double,
        searchTerms: [String]
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.systemName = systemName
        self.isAcquired = isAcquired
        self.isPlayerBuilt = isPlayerBuilt
        self.activeTrainCount = activeTrainCount
        self.stationCount = stationCount
        self.worldX = worldX
        self.worldY = worldY
        self.searchTerms = searchTerms
    }

    /// Builds a ``CameraSpot`` framing this route's focal point.
    public func cameraSpot(distance: Double = 650) -> CameraSpot {
        CameraSpot(
            name: name,
            worldX: worldX,
            worldY: worldY,
            targetElevation: 0,
            distance: distance,
            heading: 0,
            pitch: 56 * .pi / 180,
            lean: 0,
            savedIn3D: true
        )
    }

    /// Concise live status summary (ownership, active trains, station count).
    public func statusSummary(in language: DisplayLanguage) -> String {
        var parts: [String] = []
        if isAcquired {
            parts.append(isPlayerBuilt
                ? language.text("Company Line", "自建路線")
                : language.text("Acquired", "已收購"))
            parts.append(language.text("\(activeTrainCount) trains", "\(activeTrainCount) 列運行中"))
        } else {
            parts.append(language.text("Unacquired", "未收購"))
        }
        if stationCount > 0 {
            parts.append(language.text("\(stationCount) stops", "\(stationCount) 站"))
        }
        return parts.joined(separator: " · ")
    }
}

/// Live status of a station shown in the discovery network search.
public struct RailDiscoveryStation: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let secondaryName: String?
    public let systemName: String
    /// Station class or operational category (e.g. Special Class, Transfer Hub, Metro, Depot).
    public let categoryBadge: String
    public let isOwned: Bool
    /// Number of active/assigned trains serving lines that call at this station.
    public let activeTrainCount: Int
    public let worldX: Double
    public let worldY: Double
    public let searchTerms: [String]

    public init(
        id: String,
        name: String,
        secondaryName: String?,
        systemName: String,
        categoryBadge: String,
        isOwned: Bool,
        activeTrainCount: Int,
        worldX: Double,
        worldY: Double,
        searchTerms: [String]
    ) {
        self.id = id
        self.name = name
        self.secondaryName = secondaryName
        self.systemName = systemName
        self.categoryBadge = categoryBadge
        self.isOwned = isOwned
        self.activeTrainCount = activeTrainCount
        self.worldX = worldX
        self.worldY = worldY
        self.searchTerms = searchTerms
    }

    /// Builds a ``CameraSpot`` framing this station.
    public func cameraSpot(distance: Double = 360) -> CameraSpot {
        CameraSpot(
            name: name,
            worldX: worldX,
            worldY: worldY,
            targetElevation: 0,
            distance: distance,
            heading: 20 * .pi / 180,
            pitch: 58 * .pi / 180,
            lean: 0,
            savedIn3D: true
        )
    }

    /// Concise live status summary (category/tier, ownership, active trains).
    public func statusSummary(in language: DisplayLanguage) -> String {
        var parts: [String] = []
        if !categoryBadge.isEmpty {
            parts.append(categoryBadge)
        }
        if isOwned {
            parts.append(language.text("In service", "營運中"))
            if activeTrainCount > 0 {
                parts.append(language.text("\(activeTrainCount) trains", "\(activeTrainCount) 列運行中"))
            }
        } else {
            parts.append(language.text("Unacquired", "未收購"))
        }
        return parts.joined(separator: " · ")
    }
}

/// Interactive state machine for one-tap Guided Tour Mode (previous / next
/// scenic viewpoint stepping with wrap-around).
public struct RailDiscoveryTour: Equatable, Hashable, Sendable {
    public let spots: [RailScenicSpot]
    public private(set) var currentIndex: Int

    public init(spots: [RailScenicSpot], startingAt index: Int = 0) {
        self.spots = spots
        if spots.isEmpty {
            self.currentIndex = 0
        } else {
            self.currentIndex = ((index % spots.count) + spots.count) % spots.count
        }
    }

    public var isEmpty: Bool { spots.isEmpty }

    public var currentSpot: RailScenicSpot? {
        guard !spots.isEmpty else { return nil }
        return spots[currentIndex]
    }

    /// Human-readable counter like `"1 / 6"`.
    public var progressText: String {
        guard !spots.isEmpty else { return "0 / 0" }
        return "\(currentIndex + 1) / \(spots.count)"
    }

    /// Advances to the next curated viewpoint (wraps to the first after the last).
    @discardableResult
    public mutating func next() -> RailScenicSpot? {
        guard !spots.isEmpty else { return nil }
        currentIndex = (currentIndex + 1) % spots.count
        return spots[currentIndex]
    }

    /// Steps back to the previous curated viewpoint (wraps to the last before the first).
    @discardableResult
    public mutating func previous() -> RailScenicSpot? {
        guard !spots.isEmpty else { return nil }
        currentIndex = (currentIndex - 1 + spots.count) % spots.count
        return spots[currentIndex]
    }

    /// Jumps to the viewpoint matching `id`, if present in this tour.
    @discardableResult
    public mutating func select(id: String) -> RailScenicSpot? {
        guard let index = spots.firstIndex(where: { $0.id == id }) else { return nil }
        currentIndex = index
        return spots[index]
    }
}

/// The network tab's routes and stations (``RailDiscovery/routes(in:railways:language:ownership:query:)``
/// and ``RailDiscovery/stations(in:railways:language:ownership:query:)``),
/// built once and then filtered as the player switches between All,
/// Operating and Unacquired or types a search.
///
/// Building projects every point of every real line on the map and
/// matches every station (about 7 ms for the starting Taipei map on
/// Linux, more on a bigger map); the sheet used to do it four times for
/// each list each time it was drawn, so every tap of a tab or filter,
/// and every tick of the game clock behind the sheet, dropped frames. A screen keeps one and rebuilds it only when
/// ``Key`` changes.
public struct RailDiscoveryNetwork: Sendable {
    public let routes: [RailDiscoveryRoute]
    public let stations: [RailDiscoveryStation]
    private let routeTerms: [[String]]
    private let stationTerms: [[String]]

    public init(world: GameWorld, railways: RealRailways?, language: DisplayLanguage) {
        routes = RailDiscovery.allRoutes(in: world, railways: railways, language: language)
        stations = RailDiscovery.allStations(in: world, railways: railways, language: language)
        routeTerms = routes.map { $0.searchTerms.map(RailDiscovery.normalize) }
        stationTerms = stations.map { $0.searchTerms.map(RailDiscovery.normalize) }
    }

    /// The routes that pass `ownership` and match `query`.
    public func routes(ownership: RailDiscoveryOwnershipFilter = .all, query: String = "") -> [RailDiscoveryRoute] {
        let normalizedQuery = RailDiscovery.normalize(query)
        return zip(routes, routeTerms).compactMap { route, terms in
            Self.passes(route.isAcquired, ownership, terms, normalizedQuery) ? route : nil
        }
    }

    /// The stations that pass `ownership` and match `query`.
    public func stations(ownership: RailDiscoveryOwnershipFilter = .all, query: String = "") -> [RailDiscoveryStation] {
        let normalizedQuery = RailDiscovery.normalize(query)
        return zip(stations, stationTerms).compactMap { station, terms in
            Self.passes(station.isOwned, ownership, terms, normalizedQuery) ? station : nil
        }
    }

    private static func passes(
        _ owned: Bool,
        _ ownership: RailDiscoveryOwnershipFilter,
        _ terms: [String],
        _ normalizedQuery: String
    ) -> Bool {
        let matchesOwnership: Bool = switch ownership {
        case .all: true
        case .owned: owned
        case .unacquired: !owned
        }
        guard matchesOwnership else { return false }
        guard !normalizedQuery.isEmpty else { return true }
        return terms.contains { $0.contains(normalizedQuery) }
    }

    /// What the lists are built from, cheap to work out on every frame:
    /// the map's lines, stations, purchases and trains on the track, and
    /// the language. A sheet rebuilds its network only when this changes,
    /// not on every tick of the game clock.
    public struct Key: Hashable, Sendable {
        let language: DisplayLanguage
        let hasRailways: Bool
        let lines: [LineID]
        let stops: Int
        let stations: Int
        let acquisitions: Int
        let trains: Int
        let placedTrains: Int

        public init(world: GameWorld, railways: RealRailways?, language: DisplayLanguage) {
            self.language = language
            hasRailways = railways != nil
            lines = world.lines.map(\.id)
            stops = world.lines.reduce(0) { $0 + $1.stops.count }
            stations = world.stations.count
            acquisitions = world.acquisitions.count
            trains = world.trains.count
            placedTrains = world.trains.reduce(0) { $0 + ($1.position == nil ? 0 : 1) }
        }
    }
}

/// Curated railway scenic viewpoints, live network search, and bookmark
/// bridging for the native Rail Discovery experience (decision 1089).
public enum RailDiscovery {
    /// Distance threshold in metres used to recognize whether a curated scenic
    /// viewpoint is already saved in ``CameraSpotStore``.
    public static let bookmarkMatchRadiusMetres = 120.0

    /// Normalizes a search string for CJK/Latin matching (`臺` → `台`,
    /// lowercased, whitespace stripped).
    public static func normalize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "臺", with: "台")
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }

    /// All curated scenic viewpoints across Taiwan, Kyushu, Kansai, Hong Kong, and Rovaniemi.
    public static let allScenicSpots: [RailScenicSpot] =
        taiwanSpots + kyushuSpots + kansaiSpots + hongKongSpots + rovaniemiSpots

    /// Curated scenic viewpoints for `region`.
    public static func curatedSpots(for region: RailDiscoveryRegion) -> [RailScenicSpot] {
        switch region {
        case .taiwan: taiwanSpots
        case .kyushu: kyushuSpots
        case .kansai: kansaiSpots
        case .hongKong: hongKongSpots
        case .rovaniemi: rovaniemiSpots
        }
    }

    /// Curated scenic viewpoints for `world`, filtered by optional `category`
    /// and search `query`, with spots inside the current map bounds listed first.
    public static func curatedSpots(
        for world: GameWorld,
        category: RailScenicCategory? = nil,
        query: String = ""
    ) -> [RailScenicSpot] {
        curatedSpots(for: world, region: RailDiscoveryRegion.detect(for: world), category: category, query: query)
    }

    /// ``curatedSpots(for:category:query:)`` with the map's region already
    /// known (``RailDiscoveryRegion/detect(for:)`` walks every country
    /// border, too slow to repeat each time a sheet is drawn).
    public static func curatedSpots(
        for world: GameWorld,
        region: RailDiscoveryRegion?,
        category: RailScenicCategory? = nil,
        query: String = ""
    ) -> [RailScenicSpot] {
        guard let region else { return [] }
        let normalized = normalize(query)
        let matching = curatedSpots(for: region).filter { spot in
            (category == nil || spot.category == category) && spot.matches(normalizedQuery: normalized)
        }
        let onMap = matching.filter { $0.isWithinMap(world: world) }
        let offMap = matching.filter { !$0.isWithinMap(world: world) }
        return onMap + offMap
    }

    /// Builds a ``RailDiscoveryTour`` for `world`, preferring viewpoints within
    /// the current map bounds and falling back to all viewpoints in the region.
    public static func tour(
        for world: GameWorld,
        category: RailScenicCategory? = nil,
        startingAt spotID: String? = nil
    ) -> RailDiscoveryTour {
        let all = curatedSpots(for: world, category: category)
        let onMap = all.filter { $0.isWithinMap(world: world) }
        let chosen = onMap.isEmpty ? all : onMap
        var tour = RailDiscoveryTour(spots: chosen)
        if let spotID {
            tour.select(id: spotID)
        }
        return tour
    }

    /// Checks whether `spot` is already saved in `savedSpots` (matching within
    /// ``bookmarkMatchRadiusMetres`` in `frame`).
    public static func isBookmarked(
        _ spot: RailScenicSpot,
        in savedSpots: [CameraSpot],
        frame: RealWorldFrame
    ) -> Bool {
        let pos = frame.worldPosition(latitude: spot.latitude, longitude: spot.longitude)
        let unitsPerMetre = Double(WorldCoordinate.unitsPerMetre)
        return savedSpots.contains { saved in
            let distance = hypot(saved.worldX - pos.x, saved.worldY - pos.y) / unitsPerMetre
            return distance <= bookmarkMatchRadiusMetres
        }
    }

    /// Builds the live searchable route list combining player/acquired lines
    /// from `world` with unacquired real-world lines on the current map.
    ///
    /// Every call projects every point of every real line, so a screen
    /// that filters the list more than once builds a
    /// ``RailDiscoveryNetwork`` once and filters that.
    public static func routes(
        in world: GameWorld,
        railways: RealRailways?,
        language: DisplayLanguage,
        ownership: RailDiscoveryOwnershipFilter = .all,
        query: String = ""
    ) -> [RailDiscoveryRoute] {
        RailDiscoveryNetwork(world: world, railways: railways, language: language)
            .routes(ownership: ownership, query: query)
    }

    /// Every route of ``routes(in:railways:language:ownership:query:)``,
    /// unfiltered.
    static func allRoutes(
        in world: GameWorld,
        railways: RealRailways?,
        language: DisplayLanguage
    ) -> [RailDiscoveryRoute] {
        let frame = RealWorldFrame(world: world)
        let mapRegion = WorldRegion(bounds: world.bounds)
        let stationByID = Dictionary(uniqueKeysWithValues: world.stations.map { ($0.id, $0) })
        let acquisitionByLineID = Dictionary(
            uniqueKeysWithValues: world.acquisitions.compactMap { acq -> (LineID, LineAcquisition)? in
                guard acq.kind == .railway, let lineID = acq.line else { return nil }
                return (lineID, acq)
            }
        )
        let acquiredRealKeys = Set(
            world.acquisitions
                .filter { $0.kind == .railway }
                .map { normalize($0.realLine) }
        )

        var results: [RailDiscoveryRoute] = []

        // 1. Player-built and acquired ServiceLines in GameWorld.
        for line in world.lines {
            let stopCoords = line.stops.compactMap { stationByID[$0]?.location }
            guard !stopCoords.isEmpty else { continue }
            let mid = stopCoords[stopCoords.count / 2]
            let acquisition = acquisitionByLineID[line.id]
            let isPlayerBuilt = acquisition == nil
            let trainCount = activeTrainCount(for: line, in: world)
            let stopNames = line.stops.compactMap { stationByID[$0]?.name }
            let subtitle: String
            if let first = stopNames.first, let last = stopNames.last, first != last {
                subtitle = "\(first) ↔ \(last)"
            } else {
                subtitle = stopNames.first ?? ""
            }
            let systemLabel = isPlayerBuilt
                ? language.text("Company", "本公司")
                : language.text("Acquired Rail", "收購路線")
            results.append(RailDiscoveryRoute(
                id: "world-line:\(line.id.rawValue)",
                name: line.name,
                subtitle: subtitle,
                systemName: systemLabel,
                isAcquired: true,
                isPlayerBuilt: isPlayerBuilt,
                activeTrainCount: trainCount,
                stationCount: line.stops.count,
                worldX: Double(mid.x),
                worldY: Double(mid.y),
                searchTerms: [line.name, subtitle, systemLabel, acquisition?.realLine ?? ""] + stopNames
            ))
        }

        // 2. Unacquired real-world lines within the current map bounds.
        if let frame, let railways {
            var seenLineKeys: Set<String> = []
            let ownedLineNames = Set(world.lines.map { normalize($0.name) })

            for realLine in railways.lines {
                guard seenLineKeys.insert(realLine.lineKey).inserted else { continue }
                let normalizedColonKey = normalize(realLine.lineKey.replacingOccurrences(of: "|", with: ":"))
                if acquiredRealKeys.contains(normalizedColonKey) || ownedLineNames.contains(normalize(realLine.name)) {
                    continue
                }
                let onMapPoints = realLine.points.compactMap { coord -> (Double, Double)? in
                    let p = frame.worldPosition(latitude: coord.latitude, longitude: coord.longitude)
                    guard p.x >= mapRegion.minX && p.x <= mapRegion.maxX
                        && p.y >= mapRegion.minY && p.y <= mapRegion.maxY else { return nil }
                    return p
                }
                guard !onMapPoints.isEmpty else { continue }
                let focus = onMapPoints[onMapPoints.count / 2]
                let stops = railways.stops[realLine.lineKey] ?? []
                let systemName = realLine.system.name(in: language)
                let subtitle: String
                if let first = stops.first?.chinese, let last = stops.last?.chinese, first != last {
                    subtitle = "\(first) ↔ \(last)"
                } else {
                    subtitle = systemName
                }
                results.append(RailDiscoveryRoute(
                    id: "real-line:\(realLine.lineKey)",
                    name: realLine.name,
                    subtitle: subtitle,
                    systemName: systemName,
                    isAcquired: false,
                    isPlayerBuilt: false,
                    activeTrainCount: 0,
                    stationCount: stops.count,
                    worldX: focus.0,
                    worldY: focus.1,
                    searchTerms: [realLine.name, realLine.lineKey, systemName, subtitle] + stops.map(\.chinese)
                ))
            }
        }

        return results
    }

    /// Builds the live searchable station list combining player stations from
    /// `world` with real-world stations on the current map (built once by
    /// ``RailDiscoveryNetwork`` where a screen filters it more than once).
    public static func stations(
        in world: GameWorld,
        railways: RealRailways?,
        language: DisplayLanguage,
        ownership: RailDiscoveryOwnershipFilter = .all,
        query: String = ""
    ) -> [RailDiscoveryStation] {
        RailDiscoveryNetwork(world: world, railways: railways, language: language)
            .stations(ownership: ownership, query: query)
    }

    /// Every station of ``stations(in:railways:language:ownership:query:)``,
    /// unfiltered.
    static func allStations(
        in world: GameWorld,
        railways: RealRailways?,
        language: DisplayLanguage
    ) -> [RailDiscoveryStation] {
        let frame = RealWorldFrame(world: world)
        let mapRegion = WorldRegion(bounds: world.bounds)
        let unitsPerMetre = Double(WorldCoordinate.unitsPerMetre)

        // Precompute active train count per player station.
        var trainsAtStation: [StationID: Int] = [:]
        for line in world.lines {
            let count = activeTrainCount(for: line, in: world)
            guard count > 0 else { continue }
            for stopID in Set(line.stops) {
                trainsAtStation[stopID, default: 0] += count
            }
        }

        var results: [RailDiscoveryStation] = []
        var ownedPositions: [(x: Double, y: Double, key: String)] = []

        // 1. Player-owned / operating stations.
        for station in world.stations {
            let wx = Double(station.location.x)
            let wy = Double(station.location.y)
            let matchedReal: RealRailways.Station?
            if let frame, let railways {
                let geo = frame.coordinate(worldX: wx, worldY: wy)
                let coord = RealRailways.Coordinate(latitude: geo.latitude, longitude: geo.longitude)
                matchedReal = railways.nearestStation(to: coord, maximumDistanceMetres: 350)?.station
            } else {
                matchedReal = nil
            }

            let badge = stationCategoryBadge(
                playerStation: station,
                realStation: matchedReal,
                stationData: railways?.stationData,
                language: language
            )
            let secondary = secondaryStationName(
                primary: station.name,
                realStation: matchedReal,
                language: language
            )
            let systemName = matchedReal?.system.name(in: language) ?? language.text("Company", "本公司")
            var terms = [station.name, systemName, badge]
            if let secondary { terms.append(secondary) }
            if let matchedReal {
                terms.append(matchedReal.chinese)
                if let en = matchedReal.english { terms.append(en) }
                if let ja = matchedReal.japanese { terms.append(ja) }
            }

            results.append(RailDiscoveryStation(
                id: "world-station:\(station.id.rawValue)",
                name: station.name,
                secondaryName: secondary,
                systemName: systemName,
                categoryBadge: badge,
                isOwned: true,
                activeTrainCount: trainsAtStation[station.id] ?? 0,
                worldX: wx,
                worldY: wy,
                searchTerms: terms
            ))
            ownedPositions.append((wx, wy, normalize(station.name)))
        }

        // 2. Unacquired real-world stations within the current map bounds.
        if let frame, let railways {
            for realStation in railways.stations {
                let pos = frame.worldPosition(
                    latitude: realStation.coordinate.latitude,
                    longitude: realStation.coordinate.longitude
                )
                guard pos.x >= mapRegion.minX && pos.x <= mapRegion.maxX
                    && pos.y >= mapRegion.minY && pos.y <= mapRegion.maxY else { continue }

                let normalizedChinese = normalize(realStation.chinese)
                let alreadyOwned = ownedPositions.contains { owned in
                    let dist = hypot(owned.x - pos.x, owned.y - pos.y) / unitsPerMetre
                    return dist <= 350 || owned.key == normalizedChinese
                }
                if alreadyOwned { continue }

                let primary = realStation.name(in: language)
                let secondary = secondaryStationName(
                    primary: primary,
                    realStation: realStation,
                    language: language
                )
                let systemName = realStation.system.name(in: language)
                let badge = stationCategoryBadge(
                    playerStation: nil,
                    realStation: realStation,
                    stationData: railways.stationData,
                    language: language
                )
                var terms = [primary, realStation.chinese, systemName, badge]
                if let en = realStation.english { terms.append(en) }
                if let ja = realStation.japanese { terms.append(ja) }

                results.append(RailDiscoveryStation(
                    id: "real-station:\(realStation.id)",
                    name: primary,
                    secondaryName: secondary,
                    systemName: systemName,
                    categoryBadge: badge,
                    isOwned: false,
                    activeTrainCount: 0,
                    worldX: pos.x,
                    worldY: pos.y,
                    searchTerms: terms
                ))
            }
        }

        return results
    }

    // MARK: - Helpers

    private static func activeTrainCount(for line: ServiceLine, in world: GameWorld) -> Int {
        var ids = Set(line.trains)
        for pattern in line.patterns {
            ids.formUnion(pattern.trains)
        }
        guard !ids.isEmpty else { return 0 }
        let placed = world.trains.filter { ids.contains($0.id) && $0.position != nil }.count
        return placed > 0 ? placed : ids.count
    }

    private static func stationCategoryBadge(
        playerStation: Station?,
        realStation: RealRailways.Station?,
        stationData: RealStationData?,
        language: DisplayLanguage
    ) -> String {
        if let playerStation, playerStation.isDepot {
            return language.text("Depot", "機廠")
        }
        if let realStation, let grade = stationData?.stationClass(forStation: realStation.chinese) {
            return grade.name(in: language)
        }
        if let playerStation, playerStation.transferPoints > 0 {
            return language.text("Transfer Hub", "轉乘樞紐")
        }
        if let realStation {
            return realStation.system.name(in: language)
        }
        return language.text("Station", "車站")
    }

    private static func secondaryStationName(
        primary: String,
        realStation: RealRailways.Station?,
        language: DisplayLanguage
    ) -> String? {
        guard let realStation else { return nil }
        let primaryKey = normalize(primary)
        let candidate: String? = switch language {
        case .traditionalChinese:
            realStation.english.map(RealRailways.Station.shown)
        case .english:
            realStation.chinese
        case .japanese:
            realStation.english.map(RealRailways.Station.shown) ?? realStation.chinese
        }
        guard let candidate, !candidate.isEmpty, normalize(candidate) != primaryKey else { return nil }
        return candidate
    }

    // MARK: - Curated Scenic Viewpoints (Four Real-World Maps)

    private static let taiwanSpots: [RailScenicSpot] = [
        RailScenicSpot(
            id: "tw-taipei-hub",
            region: .taiwan,
            category: .hub,
            latitude: 25.0478,
            longitude: 121.5170,
            distance: 680,
            headingDegrees: 25,
            pitchDegrees: 56,
            titleZH: "台北車站三鐵共構",
            titleEN: "Taipei Main Rail Hub",
            titleJA: "台北駅トリプルハブ",
            guideZH: "台鐵、高鐵與多條捷運在此交會，俯瞰全台最繁忙的地下與站前軌道心臟。",
            guideEN: "Where TRA, High Speed Rail, and Taipei Metro converge beneath Taiwan's busiest rail hub.",
            guideJA: "台鉄・高鉄・MRTが交差する台湾最大の鉄道ハブを上空から一望できます。"
        ),
        RailScenicSpot(
            id: "tw-banqiao-viaduct",
            region: .taiwan,
            category: .elevated,
            latitude: 25.0143,
            longitude: 121.4637,
            distance: 560,
            headingDegrees: 40,
            pitchDegrees: 58,
            titleZH: "板橋都會立體匯流",
            titleEN: "Banqiao Urban Viaduct",
            titleJA: "板橋・都市立体交差",
            guideZH: "環狀線高架與三鐵走廊穿行新板特區大樓群，適合觀賞都會列車密集交會。",
            guideEN: "Elevated Circular Line viaducts weave through New Taipei's high-rise rail interchange.",
            guideJA: "環状線の高架と幹線が高層ビル群を縫うように交差する都会の鉄道風景です。"
        ),
        RailScenicSpot(
            id: "tw-pingxi-shifen",
            region: .taiwan,
            category: .scenic,
            latitude: 25.0423,
            longitude: 121.7768,
            distance: 420,
            headingDegrees: 120,
            pitchDegrees: 62,
            titleZH: "十分老街平溪山谷",
            titleEN: "Shifen Pingxi Valley",
            titleJA: "十分・平渓渓谷ライン",
            guideZH: "平溪支線沿基隆河谷貼著老街屋簷慢行，是台灣最具代表性的山城鐵道景緻。",
            guideEN: "The Pingxi Branch Line winds along the Keelung River gorge right beside Shifen Old Street.",
            guideJA: "基隆河の渓谷と老街の軒先を縫うように走る、平渓線の名撮影ポイントです。"
        ),
        RailScenicSpot(
            id: "tw-ruifang-coast",
            region: .taiwan,
            category: .heritage,
            latitude: 25.1089,
            longitude: 121.8062,
            distance: 480,
            headingDegrees: 70,
            pitchDegrees: 60,
            titleZH: "瑞芳山城與東北角分岔",
            titleEN: "Ruifang Mountain Junction",
            titleJA: "瑞芳・山間の分岐駅",
            guideZH: "宜蘭線在此分出深澳線，平溪線列車也多開到這裡，昔日礦業山城的鐵道咽喉至今列車往來不息。",
            guideEN: "Historic mining-town junction where the Shen'ao Line leaves the Yilan Line, and where many Pingxi Line trains begin and end.",
            guideJA: "宜蘭線から深澳線が分岐し、平渓線の列車も多くが発着する、かつての炭鉱町の要衝です。"
        ),
        RailScenicSpot(
            id: "tw-danhai-bay",
            region: .taiwan,
            category: .scenic,
            latitude: 25.1852,
            longitude: 121.4180,
            distance: 620,
            headingDegrees: 225,
            pitchDegrees: 58,
            titleZH: "淡海輕軌河口視野",
            titleEN: "Danhai Coastal Light Rail",
            titleJA: "淡海ライトレール河口",
            guideZH: "藍海線沿沙崙海岸平面行駛到淡水漁人碼頭，可遠眺淡水河出海口與夕陽海灣。",
            guideEN: "The Blue Ocean light rail runs at street level along the Shalun shore to Tamsui Fisherman's Wharf, looking out over the river mouth.",
            guideJA: "藍海線が沙崙の海沿いを地上で走り、淡水漁人碼頭へ。淡水河の河口と夕日の湾を望めます。"
        ),
        RailScenicSpot(
            id: "tw-kaohsiung-canopy",
            region: .taiwan,
            category: .hub,
            latitude: 22.6396,
            longitude: 120.3021,
            distance: 520,
            headingDegrees: 15,
            pitchDegrees: 55,
            titleZH: "高雄車站綠之丘天棚",
            titleEN: "Kaohsiung Station Green Hill Canopy",
            titleJA: "高雄駅「緑の丘」大屋根",
            guideZH: "綠之丘天棚橫跨鐵道地下化後的站區，與帝冠式舊站體並立，是南台灣的嶄新鐵道門戶。",
            guideEN: "The Green Hill Canopy spans the undergrounded station precinct beside the historic imperial-crown station hall.",
            guideJA: "地下化された駅エリアを覆う『緑の丘』大屋根が帝冠様式の旧駅舎と並び立つ、南台湾の新たな玄関口です。"
        ),
    ]

    private static let kyushuSpots: [RailScenicSpot] = [
        RailScenicSpot(
            id: "jp-hakata-hub",
            region: .kyushu,
            category: .hub,
            latitude: 33.5897,
            longitude: 130.4207,
            distance: 640,
            headingDegrees: 20,
            pitchDegrees: 56,
            titleZH: "博多新幹線匯流",
            titleEN: "Hakata Shinkansen Hub",
            titleJA: "博多新幹線ターミナル",
            guideZH: "山陽與九州新幹線在此直通銜接，加上在來線與福岡市地鐵，構成九州最強軌道樞紐。",
            guideEN: "Where the Sanyo and Kyushu Shinkansen meet JR Kyushu express trains and Fukuoka Subway.",
            guideJA: "山陽・九州新幹線とJR九州在来線、福岡市地下鉄が集う九州最大のターミナルです。"
        ),
        RailScenicSpot(
            id: "jp-mojiko-retro",
            region: .kyushu,
            category: .heritage,
            latitude: 33.9451,
            longitude: 130.9619,
            distance: 460,
            headingDegrees: 330,
            pitchDegrees: 60,
            titleZH: "門司港海峽復古終點",
            titleEN: "Mojiko Strait Terminus",
            titleJA: "門司港レトロ終着駅",
            guideZH: "大正時期新文藝復興木造站房面向關門海峽，港灣梳形月台充滿懷舊鐵道氣息。",
            guideEN: "Taisho-era wooden terminus facing the Kanmon Strait with classic bay platforms by the harbour.",
            guideJA: "関門海峡を望む大正建築の頭端式ホームが、九州鉄道の起点を今に伝えます。"
        ),
        RailScenicSpot(
            id: "jp-kumamoto-castle",
            region: .kyushu,
            category: .elevated,
            latitude: 32.8032,
            longitude: 130.7079,
            distance: 520,
            headingDegrees: 350,
            pitchDegrees: 58,
            titleZH: "熊本市電與城下街景",
            titleEN: "Kumamoto Tram & Castle",
            titleJA: "熊本市電と城下町",
            guideZH: "路面電車沿護城河與林蔭大道穿梭，與熊本城石垣構成獨一無二的九州街景。",
            guideEN: "Streetcars glide along tree-lined boulevards beneath the stone walls of Kumamoto Castle.",
            guideJA: "熊本城の石垣と並木道に沿って路面電車が行き交う、風情ある城下町の風景です。"
        ),
        RailScenicSpot(
            id: "jp-nagasaki-harbor",
            region: .kyushu,
            category: .scenic,
            latitude: 32.7525,
            longitude: 129.8705,
            distance: 580,
            headingDegrees: 240,
            pitchDegrees: 60,
            titleZH: "長崎港灣西九州新幹線",
            titleEN: "Nagasaki Harbor Terminus",
            titleJA: "長崎港と西九州新幹線",
            guideZH: "高架新站房正對長崎港灣與坂道山城，西九州新幹線海鷗號從山海之間緩緩進站。",
            guideEN: "Elevated Shinkansen platforms overlook Nagasaki's deep harbour and hillside terraces.",
            guideJA: "長崎港と坂の街を望む高架ホームへ、西九州新幹線かもめが滑り込みます。"
        ),
        RailScenicSpot(
            id: "jp-kagoshima-sakurajima",
            region: .kyushu,
            category: .scenic,
            latitude: 31.5838,
            longitude: 130.5413,
            distance: 680,
            headingDegrees: 95,
            pitchDegrees: 62,
            titleZH: "鹿兒島中央眺望櫻島",
            titleEN: "Kagoshima-Chuo & Sakurajima",
            titleJA: "鹿児島中央と桜島",
            guideZH: "九州新幹線最南端總站與路面電車交織，向東望去便是錦江灣與雄偉的櫻島火山。",
            guideEN: "Southern terminus of the Kyushu Shinkansen with streetcars below and Sakurajima across the bay.",
            guideJA: "九州新幹線最南端の終着駅。東に錦江湾と雄大な桜島を望む絶景スポットです。"
        ),
    ]

    /// Decision 1278: Kansai's map, round the three lines first on sale
    /// (the Midosuji Line, JR's Kyoto and Kobe Lines, Hankyu's Kyoto Main
    /// Line).
    private static let kansaiSpots: [RailScenicSpot] = [
        RailScenicSpot(
            id: "jp-shin-osaka-three-levels",
            region: .kansai,
            category: .hub,
            latitude: 34.7334,
            longitude: 135.5002,
            distance: 620,
            headingDegrees: 30,
            pitchDegrees: 55,
            titleZH: "新大阪三層立體交會",
            titleEN: "Shin-Osaka on Three Levels",
            titleJA: "新大阪・三層の立体交差",
            guideZH: "JR 京都線在地面、御堂筋線在高架、新幹線月台在最上層，三條路線在新大阪上下交會。",
            guideEN: "JR's Kyoto Line on the ground, the Midosuji Line above it and the Shinkansen on top cross at Shin-Osaka.",
            guideJA: "地上のJR京都線、高架の御堂筋線、最上階の新幹線ホームが新大阪で上下に交差します。"
        ),
        RailScenicSpot(
            id: "jp-umeda-osaka",
            region: .kansai,
            category: .hub,
            latitude: 34.7027,
            longitude: 135.4970,
            distance: 700,
            headingDegrees: 350,
            pitchDegrees: 58,
            titleZH: "梅田・大阪站",
            titleEN: "Umeda & Osaka Station",
            titleJA: "梅田・大阪駅",
            guideZH: "JR 大阪站、御堂筋線梅田站與阪急大阪梅田站緊鄰，是大阪北邊最大的轉乘樞紐。",
            guideEN: "JR's Osaka, the Midosuji Line's Umeda and Hankyu's Osaka-umeda stand side by side in northern Osaka's busiest rail hub.",
            guideJA: "JR大阪駅、御堂筋線梅田駅、阪急大阪梅田駅が隣り合う、大阪北部・梅田最大のターミナルです。"
        ),
        RailScenicSpot(
            id: "jp-midosuji-yodogawa",
            region: .kansai,
            category: .elevated,
            latitude: 34.7188,
            longitude: 135.4985,
            distance: 560,
            headingDegrees: 90,
            pitchDegrees: 60,
            titleZH: "御堂筋線跨越淀川",
            titleEN: "Midosuji Line over the Yodo",
            titleJA: "淀川を渡る御堂筋線",
            guideZH: "地下鐵御堂筋線在中津與西中島南方之間鑽出地面，以長橋跨越淀川。",
            guideEN: "Between Nakatsu and Nishinakajima-Minamigata the subway comes up and crosses the wide Yodo River on a long bridge.",
            guideJA: "中津〜西中島南方間で地下鉄が地上に出て、長い橋で淀川を渡ります。"
        ),
        RailScenicSpot(
            id: "jp-yamazaki-tennozan",
            region: .kansai,
            category: .scenic,
            latitude: 34.8913,
            longitude: 135.6792,
            distance: 760,
            headingDegrees: 240,
            pitchDegrees: 60,
            titleZH: "山崎・天王山並行路段",
            titleEN: "Yamazaki below Tennozan",
            titleJA: "山崎・天王山の並走区間",
            guideZH: "天王山與淀川之間的狹窄走廊，JR 京都線與阪急京都本線緊貼著並行。",
            guideEN: "In the narrow pass between Tennozan and the Yodo, JR's Kyoto Line and Hankyu's Kyoto Line run side by side.",
            guideJA: "天王山と淀川に挟まれた狭い回廊を、JR京都線と阪急京都線が並んで走ります。"
        ),
        RailScenicSpot(
            id: "jp-kyoto-station",
            region: .kansai,
            category: .heritage,
            latitude: 34.9858,
            longitude: 135.7587,
            distance: 640,
            headingDegrees: 0,
            pitchDegrees: 56,
            titleZH: "京都站與京都塔",
            titleEN: "Kyoto Station & Kyoto Tower",
            titleJA: "京都駅と京都タワー",
            guideZH: "古都的玄關，JR 京都・神戶線從這裡出發，站前就是京都塔。",
            guideEN: "The old capital's gateway, where JR's Kyoto and Kobe Lines begin, with Kyoto Tower across the square.",
            guideJA: "古都の玄関口。JR京都・神戸線の起点で、駅前に京都タワーがそびえます。"
        ),
        RailScenicSpot(
            id: "jp-kobe-rokko-sea",
            region: .kansai,
            category: .scenic,
            latitude: 34.6946,
            longitude: 135.1953,
            distance: 720,
            headingDegrees: 200,
            pitchDegrees: 58,
            titleZH: "三之宮：六甲山與神戶港之間",
            titleEN: "Sannomiya between Rokko and the Sea",
            titleJA: "三ノ宮・六甲山と神戸港のあいだ",
            guideZH: "JR 神戶線夾在六甲山與大海之間，往南望去是神戶港與港塔。",
            guideEN: "JR's Kobe Line threads between the Rokko mountains and the sea, with Kobe's harbour and Port Tower to the south.",
            guideJA: "六甲山と海に挟まれてJR神戸線が走り、南に神戸港とポートタワーを望みます。"
        ),
    ]

    private static let hongKongSpots: [RailScenicSpot] = [
        RailScenicSpot(
            id: "hk-victoria-central",
            region: .hongKong,
            category: .hub,
            latitude: 22.2820,
            longitude: 114.1585,
            distance: 640,
            headingDegrees: 20,
            pitchDegrees: 58,
            titleZH: "中環與維港跨海幹線",
            titleEN: "Central & Victoria Harbour",
            titleJA: "セントラル・ビクトリア港",
            guideZH: "港島綫、荃灣綫與機場快綫交織於摩天樓與維多利亞港岸之間，展現極致高密度軌道都會。",
            guideEN: "High-density MTR lines and Airport Express link Central's skyline across Victoria Harbour.",
            guideJA: "超高層ビル群とビクトリア港を結ぶ、香港MTRの中枢ネットワークを一望できます。"
        ),
        RailScenicSpot(
            id: "hk-tsingma-bridge",
            region: .hongKong,
            category: .scenic,
            latitude: 22.3514,
            longitude: 114.0742,
            distance: 780,
            headingDegrees: 280,
            pitchDegrees: 62,
            titleZH: "青馬大橋機場快綫",
            titleEN: "Tsing Ma Airport Express",
            titleJA: "青馬大橋エアポートエクスプレス",
            guideZH: "雙層公路鐵路懸索橋橫跨馬灣海峽，機場快綫與東涌綫列車疾馳於蔚藍海面之上。",
            guideEN: "Double-deck suspension bridge carrying the Airport Express and Tung Chung Line over Ma Wan Channel.",
            guideJA: "馬湾海峡を跨ぐ二層吊り橋を、エアポートエクスプレスと東涌線が駆け抜けます。"
        ),
        RailScenicSpot(
            id: "hk-west-kowloon",
            region: .hongKong,
            category: .elevated,
            latitude: 22.3037,
            longitude: 114.1650,
            distance: 560,
            headingDegrees: 160,
            pitchDegrees: 56,
            titleZH: "西九龍高鐵與海濱天際線",
            titleEN: "West Kowloon Waterfront Hub",
            titleJA: "西九龍ウォーターフロント",
            guideZH: "曲面屋頂總站與九龍站上蓋高樓相映，南望維港兩岸燈火與跨海渡輪航道。",
            guideEN: "Sculpted station roofline rises beside Kowloon's towers overlooking Victoria Harbour.",
            guideJA: "流線型の駅舎と高層ビル群が並ぶ西九龍から、維港のスカイラインを望めます。"
        ),
        RailScenicSpot(
            id: "hk-hung-hom-heritage",
            region: .hongKong,
            category: .heritage,
            latitude: 22.3029,
            longitude: 114.1816,
            distance: 520,
            headingDegrees: 45,
            pitchDegrees: 57,
            titleZH: "紅磡跨界鐵道樞紐",
            titleEN: "Hung Hom Rail Junction",
            titleJA: "紅磡鉄道ジャンクション",
            guideZH: "百年九廣鐵路南端要衝，如今東鐵綫從這裡延伸過海，屯馬綫也在此轉乘。",
            guideEN: "Historic Kowloon-Canton Railway hub, where the East Rail Line now continues under the harbour and meets the Tuen Ma Line.",
            guideJA: "伝統ある九広鉄道の要衝。東鉄線はここから海底を越え、屯馬線と乗り換えられます。"
        ),
    ]

    private static let rovaniemiSpots: [RailScenicSpot] = [
        RailScenicSpot(
            id: "fi-rovaniemi-station",
            region: .rovaniemi,
            category: .heritage,
            latitude: 66.4979,
            longitude: 25.7058,
            distance: 460,
            headingDegrees: 35,
            pitchDegrees: 58,
            titleZH: "羅瓦涅米極圈車站",
            titleEN: "Rovaniemi Arctic Station",
            titleJA: "ロヴァニエミ北極圏駅",
            guideZH: "芬蘭國鐵極地快車停靠的北極圈門戶，1953 年完工的暖黃灰泥與紅磚站房在冬雪與針葉林映襯下格外溫潤。",
            guideEN: "Gateway station for VR's Arctic night expresses, framed by Nordic pines and Lapland snow.",
            guideJA: "フィンランド国鉄の夜行列車が発着する、北極圏ラプランドの玄関口です。"
        ),
        RailScenicSpot(
            id: "fi-kemijoki-bridge",
            region: .rovaniemi,
            category: .scenic,
            latitude: 66.4960,
            longitude: 25.7374,
            distance: 540,
            headingDegrees: 350,
            pitchDegrees: 60,
            titleZH: "凱米河鐵路大橋",
            titleEN: "Kemijoki River Rail Bridge",
            titleJA: "ケミヨキ川鉄道橋",
            guideZH: "單線鐵橋筆直橫跨寬闊的凱米河與奧納斯河匯流處，冬季河面冰封景致壯闊。",
            guideEN: "Rail bridge spanning the broad confluence of the Kemijoki and Ounasjoki rivers.",
            guideJA: "広大なケミヨキ川を渡る単線鉄道橋。冬は凍結した川面と列車が美しい絶景です。"
        ),
        RailScenicSpot(
            id: "fi-arctic-circle-line",
            region: .rovaniemi,
            category: .scenic,
            latitude: 66.5634,
            longitude: 26.3895,
            distance: 620,
            headingDegrees: 50,
            pitchDegrees: 62,
            titleZH: "北極圈林海鐵道走廊",
            titleEN: "Arctic Forest Corridor",
            titleJA: "北極圏の森の鉄道回廊",
            guideZH: "鐵軌向東北延伸穿越北緯 66.5° 針葉林海，感受北歐極地長途鐵道的靜謐與遼闊。",
            guideEN: "Tracks stretch northeast across 66.5°N through quiet Lapland boreal forests.",
            guideJA: "北緯66.5度の針葉樹林を貫く、静謐で雄大な北極圏の鉄道回廊です。"
        ),
        RailScenicSpot(
            id: "fi-rovaniemi-yard",
            region: .rovaniemi,
            category: .hub,
            latitude: 66.4980,
            longitude: 25.7078,
            distance: 500,
            headingDegrees: 210,
            pitchDegrees: 56,
            titleZH: "極地夜車與貨運調車場",
            titleEN: "Arctic Night-Train Yard",
            titleJA: "極地夜行列車操車場",
            guideZH: "雙層臥鋪客車與汽車載運車廂在此編組整備，為南下赫爾辛基的長途夜行做好準備。",
            guideEN: "Double-deck sleeper coaches and car-carrier wagons assemble here for the overnight run south.",
            guideJA: "二階建て寝台車やカートレインが組成される、長距離夜行列車の基地です。"
        ),
    ]
}
