import Foundation
import GameCore

// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): computes subtle edge-of-screen
// directional destination labels ("Toward Keelung", "往基隆", "基隆方面") from
// the 3D camera's position and heading (yaw) using the game's existing
// RealWorldPlace catalog, loaded RealRailways stations, PlaceNames townships
// and player-built stations. Pure presentation: GameCore and saved games never
// read it.

/// Distant destination labels shown along the top, left and right edges of the
/// 3D map according to the camera's current position and heading.
public struct Map3DCompassEdgeLabels: Equatable, Hashable, Sendable {
    /// Which edge of the 3D viewport a directional label sits on.
    public enum Edge: Hashable, CaseIterable, Sendable {
        /// Top edge — straight ahead of the camera.
        case ahead
        /// Left edge — 90° counter-clockwise from the camera heading.
        case left
        /// Right edge — 90° clockwise from the camera heading.
        case right

        /// SF Symbol arrow matching the screen edge.
        public var symbolName: String {
            switch self {
            case .ahead: "arrow.up"
            case .left: "arrow.left"
            case .right: "arrow.right"
            }
        }
    }

    /// A single directional destination label on one edge of the screen.
    public struct Label: Equatable, Hashable, Sendable {
        /// Screen edge this label sits on.
        public let edge: Edge
        /// Destination name in the player's display language.
        public let placeName: String
        /// Localized directional text (e.g. "Toward Keelung", "往基隆", "基隆方面").
        public let text: String
        /// Approximate distance from the camera focus in metres.
        public let distanceMetres: Double
        /// Compass bearing from north in radians, clockwise (`0` = north, `π/2` = east).
        public let bearingRadians: Double

        public init(
            edge: Edge,
            placeName: String,
            text: String,
            distanceMetres: Double,
            bearingRadians: Double
        ) {
            self.edge = edge
            self.placeName = placeName
            self.text = text
            self.distanceMetres = distanceMetres
            self.bearingRadians = bearingRadians
        }

        /// VoiceOver label in `language`.
        public func accessibilityLabel(in language: DisplayLanguage) -> String {
            switch edge {
            case .ahead:
                language.text("Ahead: \(text)", "前方：\(text)")
            case .left:
                language.text("Left: \(text)", "左方：\(text)")
            case .right:
                language.text("Right: \(text)", "右方：\(text)")
            }
        }
    }

    /// Destination straight ahead (top edge), or `nil` when none fits the sector.
    public let ahead: Label?
    /// Destination to the left (left edge), or `nil` when none fits the sector.
    public let left: Label?
    /// Destination to the right (right edge), or `nil` when none fits the sector.
    public let right: Label?

    public init(ahead: Label?, left: Label?, right: Label?) {
        self.ahead = ahead
        self.left = left
        self.right = right
    }

    /// True when no edge has a resolved destination label.
    public var isEmpty: Bool {
        ahead == nil && left == nil && right == nil
    }

    /// An empty set of edge labels.
    public static let empty = Map3DCompassEdgeLabels(ahead: nil, left: nil, right: nil)

    /// Minimum distance in metres on real-world maps so the place directly
    /// under the camera (already shown by ``CurrentPlaceName``) is not echoed
    /// as a distant destination.
    public static let defaultMinimumDistanceMetres = 1_200.0
    /// Minimum distance in metres on blank (non-geographic) maps.
    public static let defaultBlankMapMinimumDistanceMetres = 500.0
    /// Maximum distance in metres for regional destination labels.
    public static let defaultMaximumDistanceMetres = 250_000.0
    /// Half-width of each edge's angular sector (±38°).
    public static let defaultSectorHalfAngleRadians = 38.0 * .pi / 180.0
    /// Minimum time interval in seconds between camera-driven updates.
    public static let defaultMinimumIntervalSeconds = 0.15
    /// Minimum camera focus movement in metres before re-querying.
    public static let defaultMinimumMoveMetres = 100.0
    /// Minimum camera heading change in radians (4°) before re-querying.
    public static let defaultMinimumHeadingDeltaRadians = 4.0 * .pi / 180.0

    /// Formats a destination name in `language` ("Toward X" / "往X" / "X方面").
    public static func format(placeName: String, in language: DisplayLanguage) -> String {
        language.text("Toward \(placeName)", "往\(placeName)")
    }

    /// Normalizes an angle in radians to `(-π, π]`.
    public static func normalizeAngle(_ radians: Double) -> Double {
        var angle = radians.truncatingRemainder(dividingBy: 2 * .pi)
        if angle <= -.pi { angle += 2 * .pi }
        if angle > .pi { angle -= 2 * .pi }
        return angle
    }

    /// Resolves edge destination labels for the 3D camera at `(worldX, worldY)`
    /// facing `heading` (radians clockwise from north).
    public static func resolve(
        worldX: Double,
        worldY: Double,
        heading: Float,
        world: GameWorld,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        language: DisplayLanguage,
        places: [RealWorldPlace] = RealWorldPlace.all,
        minimumDistanceMetres: Double = defaultMinimumDistanceMetres,
        maximumDistanceMetres: Double = defaultMaximumDistanceMetres,
        sectorHalfAngleRadians: Double = defaultSectorHalfAngleRadians
    ) -> Map3DCompassEdgeLabels {
        guard heading.isFinite else { return .empty }
        let headingRadians = normalizeAngle(Double(heading))

        // Blank (non-geo) maps: use player-built stations beyond the reach threshold.
        guard let frame = RealWorldFrame(world: world) else {
            let unitsPerMetre = Double(WorldCoordinate.unitsPerMetre)
            let minDistance = min(minimumDistanceMetres, defaultBlankMapMinimumDistanceMetres)
            var candidates: [Candidate] = []
            candidates.reserveCapacity(world.stations.count)
            for station in world.stations {
                let east = (Double(station.location.x) - worldX) / unitsPerMetre
                // World Y increases southward (see RealWorldFrame.metresFromAnchor).
                let north = -(Double(station.location.y) - worldY) / unitsPerMetre
                let distance = hypot(east, north)
                guard distance >= minDistance else { continue }
                let trimmed = station.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let distanceScore = abs(log10(max(distance, 500.0) / 4_000.0)) * 0.8
                candidates.append(
                    Candidate(
                        name: trimmed,
                        key: normalizedKey(trimmed),
                        distanceMetres: distance,
                        bearingRadians: atan2(east, north),
                        baseScore: distanceScore
                    )
                )
            }
            return pickEdges(
                from: candidates,
                headingRadians: headingRadians,
                sectorHalfAngleRadians: sectorHalfAngleRadians,
                language: language
            )
        }

        let origin = frame.coordinate(worldX: worldX, worldY: worldY)
        let originCoordinate = RealRailways.Coordinate(latitude: origin.latitude, longitude: origin.longitude)

        let playerStations: [(name: String, coordinate: RealRailways.Coordinate)] = world.stations.compactMap { station in
            let trimmed = station.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let at = frame.coordinate(worldX: Double(station.location.x), worldY: Double(station.location.y))
            return (trimmed, RealRailways.Coordinate(latitude: at.latitude, longitude: at.longitude))
        }

        return resolve(
            coordinate: originCoordinate,
            heading: heading,
            railways: railways,
            placeNames: placeNames,
            playerStations: playerStations,
            language: language,
            places: places,
            minimumDistanceMetres: minimumDistanceMetres,
            maximumDistanceMetres: maximumDistanceMetres,
            sectorHalfAngleRadians: sectorHalfAngleRadians
        )
    }

    /// Resolves edge destination labels directly from a geographic `coordinate`
    /// and `heading` (radians clockwise from north).
    public static func resolve(
        coordinate origin: RealRailways.Coordinate,
        heading: Float,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        playerStations: [(name: String, coordinate: RealRailways.Coordinate)] = [],
        language: DisplayLanguage,
        places: [RealWorldPlace] = RealWorldPlace.all,
        minimumDistanceMetres: Double = defaultMinimumDistanceMetres,
        maximumDistanceMetres: Double = defaultMaximumDistanceMetres,
        sectorHalfAngleRadians: Double = defaultSectorHalfAngleRadians
    ) -> Map3DCompassEdgeLabels {
        guard heading.isFinite else { return .empty }
        let headingRadians = normalizeAngle(Double(heading))
        let cosLat = max(cos(origin.latitude * .pi / 180.0), 0.05)

        func offsetAndDistance(to target: RealRailways.Coordinate) -> (east: Double, north: Double, distance: Double) {
            let north = (target.latitude - origin.latitude) * 111_320.0
            let east = (target.longitude - origin.longitude) * 111_320.0 * cosLat
            return (east, north, hypot(east, north))
        }

        var candidates: [Candidate] = []

        // 1. Regional cities and county seats from RealWorldPlace.all.
        for place in places {
            let target = RealRailways.Coordinate(
                latitude: place.anchor.latitudeDegrees,
                longitude: place.anchor.longitudeDegrees
            )
            let (east, north, distance) = offsetAndDistance(to: target)
            guard distance >= minimumDistanceMetres, distance <= maximumDistanceMetres else { continue }
            let name = place.name(in: language).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let distanceScore = abs(log10(max(distance, 1_000.0) / 22_000.0)) * 0.9
            let populationBonus = min(log10(Double(max(place.population, 10))), 4.5) * 0.12
            candidates.append(
                Candidate(
                    name: name,
                    key: normalizedKey(name),
                    distanceMetres: distance,
                    bearingRadians: atan2(east, north),
                    baseScore: distanceScore - populationBonus
                )
            )
        }

        // 2. Loaded real railway stations (multi-system hubs rank higher).
        if let stations = railways?.stations, !stations.isEmpty {
            let maxStationDistance = min(maximumDistanceMetres, 80_000.0)
            var grouped: [String: (name: String, systems: Set<String>, sumLat: Double, sumLon: Double, count: Int)] = [:]
            for station in stations {
                let (_, _, roughDistance) = offsetAndDistance(to: station.coordinate)
                guard roughDistance >= minimumDistanceMetres, roughDistance <= maxStationDistance else { continue }
                let name = station.name(in: language).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let key = normalizedKey(name)
                if var entry = grouped[key] {
                    entry.systems.insert(station.system.id)
                    entry.sumLat += station.coordinate.latitude
                    entry.sumLon += station.coordinate.longitude
                    entry.count += 1
                    grouped[key] = entry
                } else {
                    grouped[key] = (
                        name: name,
                        systems: [station.system.id],
                        sumLat: station.coordinate.latitude,
                        sumLon: station.coordinate.longitude,
                        count: 1
                    )
                }
            }
            for (key, entry) in grouped {
                let target = RealRailways.Coordinate(
                    latitude: entry.sumLat / Double(entry.count),
                    longitude: entry.sumLon / Double(entry.count)
                )
                let (east, north, distance) = offsetAndDistance(to: target)
                guard distance >= minimumDistanceMetres, distance <= maxStationDistance else { continue }
                let tierRank = entry.systems.count >= 2 ? 0.35 : 0.95
                let distanceScore = abs(log10(max(distance, 1_000.0) / 10_000.0)) * 0.85
                candidates.append(
                    Candidate(
                        name: entry.name,
                        key: key,
                        distanceMetres: distance,
                        bearingRadians: atan2(east, north),
                        baseScore: tierRank + distanceScore
                    )
                )
            }
        }

        // 3. Player-built stations (useful on remote regions or custom networks).
        for station in playerStations {
            let (east, north, distance) = offsetAndDistance(to: station.coordinate)
            guard distance >= minimumDistanceMetres, distance <= maximumDistanceMetres else { continue }
            let trimmed = station.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let distanceScore = abs(log10(max(distance, 1_000.0) / 8_000.0)) * 0.85
            candidates.append(
                Candidate(
                    name: trimmed,
                    key: normalizedKey(trimmed),
                    distanceMetres: distance,
                    bearingRadians: atan2(east, north),
                    baseScore: 0.80 + distanceScore
                )
            )
        }

        // 4. Townships / districts from PlaceNames as fallback for quiet sectors.
        if let townships = placeNames?.townships, !townships.isEmpty {
            let minTownshipDistance = max(minimumDistanceMetres, 2_000.0)
            let maxTownshipDistance = min(maximumDistanceMetres, 60_000.0)
            for township in townships {
                let center = RealRailways.Coordinate(
                    latitude: (township.south + township.north) / 2,
                    longitude: (township.west + township.east) / 2
                )
                let (east, north, distance) = offsetAndDistance(to: center)
                guard distance >= minTownshipDistance, distance <= maxTownshipDistance else { continue }
                let name = township.name.name(in: language).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let distanceScore = abs(log10(max(distance, 1_000.0) / 12_000.0)) * 0.85
                candidates.append(
                    Candidate(
                        name: name,
                        key: normalizedKey(name),
                        distanceMetres: distance,
                        bearingRadians: atan2(east, north),
                        baseScore: 1.45 + distanceScore
                    )
                )
            }
        }

        return pickEdges(
            from: candidates,
            headingRadians: headingRadians,
            sectorHalfAngleRadians: sectorHalfAngleRadians,
            language: language
        )
    }

    // MARK: - Private Selection

    private struct Candidate {
        let name: String
        let key: String
        let distanceMetres: Double
        let bearingRadians: Double
        let baseScore: Double
    }

    private static func normalizedKey(_ name: String) -> String {
        RealRailways.stationKey(name)
    }

    private static func pickEdges(
        from candidates: [Candidate],
        headingRadians: Double,
        sectorHalfAngleRadians: Double,
        language: DisplayLanguage
    ) -> Map3DCompassEdgeLabels {
        guard !candidates.isEmpty, sectorHalfAngleRadians > 0 else { return .empty }

        var usedKeys = Set<String>()

        func pick(for edge: Edge, targetAngle: Double) -> Label? {
            var best: (candidate: Candidate, score: Double)?
            for candidate in candidates {
                guard !usedKeys.contains(candidate.key) else { continue }
                let delta = abs(normalizeAngle(candidate.bearingRadians - targetAngle))
                guard delta <= sectorHalfAngleRadians else { continue }
                let anglePenalty = (delta / sectorHalfAngleRadians) * 0.65
                let totalScore = candidate.baseScore + anglePenalty
                if let current = best {
                    let isBetter = totalScore < current.score
                        || (totalScore == current.score && candidate.distanceMetres < current.candidate.distanceMetres)
                        || (totalScore == current.score && candidate.distanceMetres == current.candidate.distanceMetres && candidate.name < current.candidate.name)
                    if isBetter {
                        best = (candidate, totalScore)
                    }
                } else {
                    best = (candidate, totalScore)
                }
            }
            guard let chosen = best?.candidate else { return nil }
            usedKeys.insert(chosen.key)
            return Label(
                edge: edge,
                placeName: chosen.name,
                text: format(placeName: chosen.name, in: language),
                distanceMetres: chosen.distanceMetres,
                bearingRadians: chosen.bearingRadians
            )
        }

        let ahead = pick(for: .ahead, targetAngle: headingRadians)
        let left = pick(for: .left, targetAngle: normalizeAngle(headingRadians - .pi / 2))
        let right = pick(for: .right, targetAngle: normalizeAngle(headingRadians + .pi / 2))
        return Map3DCompassEdgeLabels(ahead: ahead, left: left, right: right)
    }
}

/// Throttles and debounces ``Map3DCompassEdgeLabels`` lookups while the 3D
/// camera moves or rotates so 60–120 Hz rendering never recomputes every frame.
public struct Map3DCompassEdgeLabelsTracker: Sendable {
    /// Minimum time in seconds between queries.
    public let minimumIntervalSeconds: Double
    /// Minimum camera focus movement in metres between queries.
    public let minimumMoveMetres: Double
    /// Minimum camera heading change in radians between queries.
    public let minimumHeadingDeltaRadians: Double
    /// Most recently resolved edge labels.
    public private(set) var current: Map3DCompassEdgeLabels = .empty

    private var lastWorldX: Double?
    private var lastWorldY: Double?
    private var lastHeading: Double?
    private var lastTime: Double?
    private var lastLanguage: DisplayLanguage?
    private var lastStationCount: Int?

    public init(
        minimumIntervalSeconds: Double = Map3DCompassEdgeLabels.defaultMinimumIntervalSeconds,
        minimumMoveMetres: Double = Map3DCompassEdgeLabels.defaultMinimumMoveMetres,
        minimumHeadingDeltaRadians: Double = Map3DCompassEdgeLabels.defaultMinimumHeadingDeltaRadians
    ) {
        self.minimumIntervalSeconds = minimumIntervalSeconds
        self.minimumMoveMetres = minimumMoveMetres
        self.minimumHeadingDeltaRadians = minimumHeadingDeltaRadians
    }

    /// Clears cached query state so the next update runs immediately.
    public mutating func reset() {
        current = .empty
        lastWorldX = nil
        lastWorldY = nil
        lastHeading = nil
        lastTime = nil
        lastLanguage = nil
        lastStationCount = nil
    }

    /// Whether a new lookup should run for `(worldX, worldY, heading)` at `time`.
    public func shouldUpdate(
        worldX: Double,
        worldY: Double,
        heading: Float,
        at time: Double,
        language: DisplayLanguage,
        stationCount: Int = 0,
        force: Bool = false
    ) -> Bool {
        guard !force,
              let lastWorldX,
              let lastWorldY,
              let lastHeading,
              let lastTime,
              lastLanguage == language,
              lastStationCount == stationCount
        else { return true }
        guard time - lastTime >= minimumIntervalSeconds else { return false }
        let headingDelta = abs(Map3DCompassEdgeLabels.normalizeAngle(Double(heading) - lastHeading))
        if headingDelta >= minimumHeadingDeltaRadians { return true }
        let movedMetres = hypot(worldX - lastWorldX, worldY - lastWorldY) / Double(WorldCoordinate.unitsPerMetre)
        return movedMetres >= minimumMoveMetres
    }

    /// Runs a lookup when throttling permits and returns `true` only when
    /// ``current`` actually changed.
    @discardableResult
    public mutating func update(
        worldX: Double,
        worldY: Double,
        heading: Float,
        at time: Double,
        world: GameWorld,
        railways: RealRailways?,
        placeNames: PlaceNames?,
        language: DisplayLanguage,
        force: Bool = false
    ) -> Bool {
        guard shouldUpdate(
            worldX: worldX,
            worldY: worldY,
            heading: heading,
            at: time,
            language: language,
            stationCount: world.stations.count,
            force: force
        ) else { return false }

        let resolved = Map3DCompassEdgeLabels.resolve(
            worldX: worldX,
            worldY: worldY,
            heading: heading,
            world: world,
            railways: railways,
            placeNames: placeNames,
            language: language
        )
        lastWorldX = worldX
        lastWorldY = worldY
        lastHeading = Map3DCompassEdgeLabels.normalizeAngle(Double(heading))
        lastTime = time
        lastLanguage = language
        lastStationCount = world.stations.count
        guard resolved != current else { return false }
        current = resolved
        return true
    }
}
