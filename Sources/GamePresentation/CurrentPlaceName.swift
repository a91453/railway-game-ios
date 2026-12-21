import Foundation
import GameCore

// Decision 1074 (CURRENT-PLACE-NAME): shows the nearest station, street or
// place name for the camera's focus beside the map or HUD, using the game's
// existing stations, real railways, road landmarks and OpenStreetMap place
// names. Pure presentation: GameCore and saved games never read it.

/// The station, street or place currently under the map camera's focus.
public struct CurrentPlaceName: Equatable, Hashable, Sendable {
    /// What kind of feature the focus name came from.
    public enum Kind: Hashable, Sendable {
        /// A player-built station or a real railway station.
        case station
        /// A nearby street or road name from OpenStreetMap landmarks.
        case street
        /// A settlement, village/ward or township/district name.
        case place
    }

    /// Resolution detail for camera-focus place lookups (Decision 1238,
    /// `MAP3D-HSR-COARSE-PLACE-NAME`).
    public enum Granularity: Hashable, Sendable {
        /// Station -> road -> nearby settlement/ward -> township (`0.2 s / 25 m`).
        case detailed
        /// Station -> containing township/district, skipping roads and rural
        /// hamlets/wards (`1.0 s / 500 m`) for high-speed rail travel.
        case coarse
    }

    /// Primary name shown in the player's current display language.
    public let primary: String
    /// Optional second-language name (for example English alongside Chinese,
    /// or Chinese alongside English), `nil` when absent or identical.
    public let secondary: String?
    /// Whether the label came from a station, a street or a general place.
    public let kind: Kind

    public init(primary: String, secondary: String? = nil, kind: Kind) {
        self.primary = primary
        self.secondary = secondary
        self.kind = kind
    }

    /// SF Symbol name matching ``kind``.
    public var symbolName: String {
        switch kind {
        case .station: "tram.fill"
        case .street: "road.lanes"
        case .place: "mappin.and.ellipse"
        }
    }

    /// Single-line combined text (`primary · secondary` when a second name exists).
    public var text: String {
        if let secondary, !secondary.isEmpty {
            return "\(primary) · \(secondary)"
        }
        return primary
    }

    /// VoiceOver label in `language`.
    public func accessibilityLabel(in language: DisplayLanguage) -> String {
        let shown = text
        return language.text("Current location: \(shown)", "目前位置：\(shown)")
    }

    /// Maximum distance in metres from the camera focus to match a station.
    public static let defaultStationReachMetres = 350.0
    /// Maximum distance in metres from the camera focus to match a road name.
    public static let defaultStreetReachMetres = 120.0
    /// Minimum time interval in seconds between camera-driven lookups.
    public static let defaultMinimumIntervalSeconds = 0.2
    /// Minimum camera focus movement in metres before re-querying.
    public static let defaultMinimumMoveMetres = 25.0
    /// Minimum time interval in seconds between camera-driven lookups in
    /// ``Granularity/coarse`` mode (Decision 1238).
    public static let coarseMinimumIntervalSeconds = 1.0
    /// Minimum camera focus movement in metres before re-querying in
    /// ``Granularity/coarse`` mode (Decision 1238).
    public static let coarseMinimumMoveMetres = 500.0
    /// Speed threshold in km/h above which a followed or manually driven train
    /// switches to ``Granularity/coarse`` place names (Decision 1238).
    public static let coarseSpeedThresholdKMH = 160.0

    /// Decision 1238 (`MAP3D-HSR-COARSE-PLACE-NAME`): picks ``Granularity/coarse``
    /// when following or manually driving a high-speed train (or any train
    /// currently running at ≥ ``coarseSpeedThresholdKMH`` km/h), and
    /// ``Granularity/detailed`` for conventional rail, metro, light rail, other
    /// vehicles and free browsing.
    public static func granularity(
        following follow: Map3DFollow?,
        in world: GameWorld,
        manualDriveSpeedKMH: Double? = nil
    ) -> Granularity {
        guard let subject = follow?.subject else { return .detailed }
        switch subject {
        case .train(let id):
            if let train = world.train(id: id) {
                if train.type?.isHighSpeed == true || train.performance.isHighSpeed {
                    return .coarse
                }
                if let lineID = world.assignedLine(of: id), world.line(id: lineID)?.isHighSpeed == true {
                    return .coarse
                }
            }
            let speedKMH = manualDriveSpeedKMH ?? world.trainSpeedKMH(of: id)
            return speedKMH >= coarseSpeedThresholdKMH ? .coarse : .detailed
        case .realTrain(let id):
            return isHighSpeedRealSystem(id.system) ? .coarse : .detailed
        case .bus, .cabin, .ferry, .aircraft:
            return .detailed
        }
    }

    private static func isHighSpeedRealSystem(_ system: String) -> Bool {
        switch system.lowercased() {
        case "thsr", "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen":
            true
        default:
            false
        }
    }

    /// Resolves the best station, street or place name at the world point
    /// `(worldX, worldY)` (in world units, 64 units per metre).
    public static func resolve(
        worldX: Double,
        worldY: Double,
        world: GameWorld,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        language: DisplayLanguage,
        stationReachMetres: Double = defaultStationReachMetres,
        streetReachMetres: Double = defaultStreetReachMetres,
        granularity: Granularity = .detailed
    ) -> CurrentPlaceName? {
        var hint: Int?
        return resolve(
            worldX: worldX,
            worldY: worldY,
            world: world,
            railways: railways,
            placeNames: placeNames,
            language: language,
            stationReachMetres: stationReachMetres,
            streetReachMetres: streetReachMetres,
            granularity: granularity,
            townshipHintIndex: &hint
        )
    }

    static func resolve(
        worldX: Double,
        worldY: Double,
        world: GameWorld,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        language: DisplayLanguage,
        stationReachMetres: Double = defaultStationReachMetres,
        streetReachMetres: Double = defaultStreetReachMetres,
        granularity: Granularity = .detailed,
        townshipHintIndex: inout Int?
    ) -> CurrentPlaceName? {
        let frame = RealWorldFrame(world: world)

        // 1. Nearest player-built station within reach.
        if let station = nearestPlayerStation(worldX: worldX, worldY: worldY, in: world, withinMetres: stationReachMetres) {
            let secondary = playerStationSecondaryName(
                station: station,
                frame: frame,
                railways: railways,
                language: language,
                reachMetres: stationReachMetres
            )
            return CurrentPlaceName(primary: station.name, secondary: secondary, kind: .station)
        }

        // Blank / non-geo maps only have player stations.
        guard let frame else { return nil }
        let at = frame.coordinate(worldX: worldX, worldY: worldY)
        let coordinate = RealRailways.Coordinate(latitude: at.latitude, longitude: at.longitude)
        return resolve(
            coordinate: coordinate,
            railways: railways,
            placeNames: placeNames,
            language: language,
            stationReachMetres: stationReachMetres,
            streetReachMetres: streetReachMetres,
            granularity: granularity,
            townshipHintIndex: &townshipHintIndex
        )
    }

    /// Resolves the best real-world station, street or place name at a
    /// geographic `coordinate`.
    public static func resolve(
        coordinate: RealRailways.Coordinate,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        language: DisplayLanguage,
        stationReachMetres: Double = defaultStationReachMetres,
        streetReachMetres: Double = defaultStreetReachMetres,
        granularity: Granularity = .detailed
    ) -> CurrentPlaceName? {
        var hint: Int?
        return resolve(
            coordinate: coordinate,
            railways: railways,
            placeNames: placeNames,
            language: language,
            stationReachMetres: stationReachMetres,
            streetReachMetres: streetReachMetres,
            granularity: granularity,
            townshipHintIndex: &hint
        )
    }

    static func resolve(
        coordinate: RealRailways.Coordinate,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        language: DisplayLanguage,
        stationReachMetres: Double = defaultStationReachMetres,
        streetReachMetres: Double = defaultStreetReachMetres,
        granularity: Granularity = .detailed,
        townshipHintIndex: inout Int?
    ) -> CurrentPlaceName? {
        // 2. Nearest real railway station within reach.
        if let nearest = railways?.nearestStation(to: coordinate, maximumDistanceMetres: stationReachMetres) {
            let primary = nearest.station.name(in: language)
            let secondary = realStationSecondaryName(of: nearest.station, primary: primary, language: language)
            return CurrentPlaceName(primary: primary, secondary: secondary, kind: .station)
        }

        let namesInLatin = placeNames?.namesInLatin ?? false

        // 3. Detailed mode only: nearest road name, then nearest settlement/ward.
        if granularity == .detailed {
            if let road = placeNames?.landmarks?.road(near: coordinate, within: streetReachMetres) {
                return fromPlaceName(road.thing, kind: .street, language: language)
            }
            if let place = placeNames?.nearby(coordinate).first {
                return fromPlaceName(place, kind: .place, language: language, namesInLatin: namesInLatin)
            }
            // Decision 1785: the Taiwan extra pack's sights, temples and
            // schools (L4), while it is on; empty while off.
            let packPlaces = TaiwanOverlayPackStore.activePlaces
            if !packPlaces.isEmpty,
               let place = TaiwanOverlayPlaces.nearest(packPlaces, latitude: coordinate.latitude, longitude: coordinate.longitude,
                                                       within: streetReachMetres) {
                return CurrentPlaceName(primary: place.name, kind: .place)
            }
        }

        // 4. Containing township/district (O(1) cached-index fast path).
        if let match = placeNames?.township(containing: coordinate, hintIndex: townshipHintIndex) {
            townshipHintIndex = match.index
            return fromPlaceName(match.name, kind: .place, language: language, namesInLatin: namesInLatin)
        }

        return nil
    }

    private static func nearestPlayerStation(
        worldX: Double,
        worldY: Double,
        in world: GameWorld,
        withinMetres reach: Double
    ) -> Station? {
        let unitsPerMetre = Double(WorldCoordinate.unitsPerMetre)
        var best: (station: Station, metres: Double)?
        for station in world.stations {
            let dx = Double(station.location.x) - worldX
            let dy = Double(station.location.y) - worldY
            let metres = hypot(dx, dy) / unitsPerMetre
            guard metres <= reach else { continue }
            if let current = best {
                if metres < current.metres || (metres == current.metres && station.id.rawValue < current.station.id.rawValue) {
                    best = (station, metres)
                }
            } else {
                best = (station, metres)
            }
        }
        return best?.station
    }

    private static func playerStationSecondaryName(
        station: Station,
        frame: RealWorldFrame?,
        railways: RealRailways?,
        language: DisplayLanguage,
        reachMetres: Double
    ) -> String? {
        guard let frame, let railways else { return nil }
        let at = frame.coordinate(worldX: Double(station.location.x), worldY: Double(station.location.y))
        let coordinate = RealRailways.Coordinate(latitude: at.latitude, longitude: at.longitude)
        let nearby = railways.nearbyStations(to: coordinate, maximumDistanceMetres: reachMetres)
        let key = RealRailways.stationKey(station.name)
        let matched = nearby.map(\.station).filter { candidate in
            RealRailways.stationKey(candidate.chinese) == key
                || candidate.english.map { RealRailways.stationKey(RealRailways.Station.shown($0)) == key } == true
                || candidate.japanese.map { RealRailways.stationKey($0) == key } == true
        }
        guard let real = matched.first(where: { $0.english != nil }) ?? matched.first else { return nil }
        let english = real.english.map(RealRailways.Station.shown)
        let isEnglish = english.map { RealRailways.stationKey($0) == key } ?? false
        let second: String?
        if isEnglish {
            second = language.base == .english && real.system.namesInLatin ? nil : real.chinese
        } else {
            second = english
        }
        guard let second, !second.isEmpty, RealRailways.stationKey(second) != key else { return nil }
        return second
    }

    private static func realStationSecondaryName(
        of station: RealRailways.Station,
        primary: String,
        language: DisplayLanguage
    ) -> String? {
        let key = RealRailways.stationKey(primary)
        let english = station.english.map(RealRailways.Station.shown)
        let candidate: String?
        switch language {
        case .traditionalChinese:
            candidate = english
        case .english:
            candidate = station.system.namesInLatin ? nil : station.chinese
        case .japanese:
            if station.japanese != nil {
                candidate = english
            } else {
                candidate = station.system.namesInLatin ? nil : station.chinese
            }
        }
        guard let candidate, !candidate.isEmpty, RealRailways.stationKey(candidate) != key else {
            return nil
        }
        return candidate
    }

    private static func fromPlaceName(
        _ name: PlaceNames.Name,
        kind: Kind,
        language: DisplayLanguage,
        namesInLatin: Bool = false
    ) -> CurrentPlaceName {
        let primary = name.name(in: language)
        let candidate: String?
        switch language {
        case .traditionalChinese:
            candidate = name.english
        case .english:
            candidate = namesInLatin ? nil : (name.english != nil ? (name.japanese ?? (name.chinese.isEmpty ? nil : name.chinese)) : nil)
        case .japanese:
            if name.japanese != nil {
                candidate = name.english
            } else if namesInLatin {
                candidate = nil
            } else {
                candidate = name.english != nil && !name.chinese.isEmpty ? name.chinese : nil
            }
        }
        let clean = candidate?.trimmingCharacters(in: .whitespacesAndNewlines)
        let secondary = (clean?.isEmpty == false && clean != primary) ? clean : nil
        return CurrentPlaceName(primary: primary, secondary: secondary, kind: kind)
    }
}

/// Throttles and debounces ``CurrentPlaceName`` lookups while the map camera
/// moves so rapid panning or 60–120 Hz 3D rendering does not recompute every
/// frame.
public struct CurrentPlaceNameTracker: Sendable {
    /// Minimum time in seconds between queries in ``CurrentPlaceName/Granularity/detailed`` mode.
    public let minimumIntervalSeconds: Double
    /// Minimum movement in metres between queries in ``CurrentPlaceName/Granularity/detailed`` mode.
    public let minimumMoveMetres: Double
    /// Minimum time in seconds between queries in ``CurrentPlaceName/Granularity/coarse`` mode.
    public let coarseMinimumIntervalSeconds: Double
    /// Minimum movement in metres between queries in ``CurrentPlaceName/Granularity/coarse`` mode.
    public let coarseMinimumMoveMetres: Double
    /// Last resolved place name, or `nil` when none matched.
    public private(set) var current: CurrentPlaceName?

    private var lastWorldX: Double?
    private var lastWorldY: Double?
    private var lastTime: Double?
    private var lastLanguage: DisplayLanguage?
    private var lastStationCount: Int?
    private var lastGranularity: CurrentPlaceName.Granularity?
    private var lastTownshipIndex: Int?

    public init(
        minimumIntervalSeconds: Double = CurrentPlaceName.defaultMinimumIntervalSeconds,
        minimumMoveMetres: Double = CurrentPlaceName.defaultMinimumMoveMetres,
        coarseMinimumIntervalSeconds: Double = CurrentPlaceName.coarseMinimumIntervalSeconds,
        coarseMinimumMoveMetres: Double = CurrentPlaceName.coarseMinimumMoveMetres
    ) {
        self.minimumIntervalSeconds = minimumIntervalSeconds
        self.minimumMoveMetres = minimumMoveMetres
        self.coarseMinimumIntervalSeconds = coarseMinimumIntervalSeconds
        self.coarseMinimumMoveMetres = coarseMinimumMoveMetres
    }

    /// Clears cached query state so the next update runs immediately.
    public mutating func reset() {
        current = nil
        lastWorldX = nil
        lastWorldY = nil
        lastTime = nil
        lastLanguage = nil
        lastStationCount = nil
        lastGranularity = nil
        lastTownshipIndex = nil
    }

    /// Whether a new lookup should run for the camera focus `(worldX, worldY)`
    /// at `time`.
    public func shouldUpdate(
        worldX: Double,
        worldY: Double,
        at time: Double,
        language: DisplayLanguage,
        stationCount: Int = 0,
        granularity: CurrentPlaceName.Granularity = .detailed,
        force: Bool = false
    ) -> Bool {
        guard !force,
              let lastWorldX,
              let lastWorldY,
              let lastTime,
              lastLanguage == language,
              lastStationCount == stationCount,
              lastGranularity == granularity
        else { return true }
        let interval = granularity == .coarse ? coarseMinimumIntervalSeconds : minimumIntervalSeconds
        let move = granularity == .coarse ? coarseMinimumMoveMetres : minimumMoveMetres
        guard time - lastTime >= interval else { return false }
        let movedMetres = hypot(worldX - lastWorldX, worldY - lastWorldY) / Double(WorldCoordinate.unitsPerMetre)
        return movedMetres >= move
    }

    /// Runs a lookup when throttling/debouncing permits and returns `true`
    /// only when ``current`` actually changed.
    @discardableResult
    public mutating func update(
        worldX: Double,
        worldY: Double,
        at time: Double,
        world: GameWorld,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        language: DisplayLanguage,
        granularity: CurrentPlaceName.Granularity = .detailed,
        force: Bool = false
    ) -> Bool {
        guard shouldUpdate(
            worldX: worldX,
            worldY: worldY,
            at: time,
            language: language,
            stationCount: world.stations.count,
            granularity: granularity,
            force: force
        ) else { return false }

        let resolved = CurrentPlaceName.resolve(
            worldX: worldX,
            worldY: worldY,
            world: world,
            railways: railways,
            placeNames: placeNames,
            language: language,
            granularity: granularity,
            townshipHintIndex: &lastTownshipIndex
        )
        lastWorldX = worldX
        lastWorldY = worldY
        lastTime = time
        lastLanguage = language
        lastStationCount = world.stations.count
        lastGranularity = granularity
        guard resolved != current else { return false }
        current = resolved
        return true
    }
}
