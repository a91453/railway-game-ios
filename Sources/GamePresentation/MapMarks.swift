import GameCore

/// Decision 377 (§22.2 25a, after decision 367; TestFlight 84.1: the whole
/// High Speed Rail at 6000×, 3 fps, 360 ms of the longest frame "other"):
/// what the map's alert bubbles and sight marks show of the world. Read
/// through ``GameSession/mapBubbles`` and ``GameSession/mapSights``, each
/// changed only when it differs: the two views read the world themselves (every alert, every
/// sight's stars and station, the names the bubbles give), so every tick
/// rebuilt them and every bubble and mark in them.
public struct MapMarks: Equatable, Sendable {
    /// An alert (``GameWorld/mapAlerts()`` and
    /// ``GameSession/situationAlerts``) and what its bubble names.
    public struct Bubble: Equatable, Sendable {
        public let alert: MapAlert
        /// The line's name, for a line without trains or losing money.
        public let lineName: String?
        /// The stuck train's name.
        public let trainName: String?
        /// The sight with no station.
        public let sight: Attraction?
        /// Why a crowded or full station's passengers wait (decision 210).
        public let waitReason: StationWaitReason?
    }

    /// A sight (decision 174) and its rating now.
    public struct Sight: Equatable, Sendable {
        public let attraction: Attraction
        /// ``GameWorld/stars(of:)``.
        public let stars: Int
        /// Whether a station serves it (``GameWorld/attractionStation(of:)``).
        public let isServed: Bool

        /// "3.75★" (``GameWorld/starsText(of:)``).
        public var starsText: String {
            StationMasterAdvice.starsText(stars)
        }
    }

    public var bubbles: [Bubble]
    public var sights: [Sight]

    public init(bubbles: [Bubble] = [], sights: [Sight] = []) {
        self.bubbles = bubbles
        self.sights = sights
    }

    /// What `world` shows, with the session's `situationAlerts`.
    public init(world: GameWorld, situationAlerts: [MapAlert]) {
        bubbles = Self.bubbles(of: world, situationAlerts: situationAlerts)
        sights = (world.tourism?.attractions ?? []).map { sight in
            Sight(attraction: sight, stars: world.stars(of: sight), isServed: world.attractionStation(of: sight.id) != nil)
        }
    }

    /// The bubbles alone, as ``init(world:situationAlerts:)`` makes them.
    static func bubbles(of world: GameWorld, situationAlerts: [MapAlert]) -> [Bubble] {
        (world.mapAlerts() + situationAlerts).map { alert in
            var lineName: String?, trainName: String?, sight: Attraction?, waitReason: StationWaitReason?
            switch alert.kind {
            case .lineWithoutTrains(let id), .lineLosingMoney(let id): lineName = world.line(id: id)?.name
            case .trainStuck(let id): trainName = world.train(id: id)?.name
            case .sightWithoutStation(let id): sight = world.attraction(id: id)
            case .crowded, .full: waitReason = alert.station.flatMap { world.stationWaitReason(of: $0) }
            default: break
            }
            return Bubble(alert: alert, lineName: lineName, trainName: trainName, sight: sight, waitReason: waitReason)
        }
    }
}

extension GameSession {
    /// Works ``mapBubbles`` and ``mapSights`` out again after the world
    /// changed, and sets each only when it differs; the same for
    /// ``adviceHour``.
    func refreshMapMarks() {
        refreshAdviceHour()
        let marks = MapMarks(world: world, situationAlerts: situationAlerts)
        if marks.bubbles != mapBubbles { mapBubbles = marks.bubbles }
        if marks.sights != mapSights { mapSights = marks.sights }
    }

    /// Decision 1865: ``mapBubbles`` and ``adviceHour`` under the 3D map,
    /// which shows the bubbles too, with the `situationAlerts` a tick has
    /// just worked out: once in each ``situationAlertsPeriod`` of game time,
    /// not at every tick. ``mapSights``, which only the 2D map shows, waits
    /// until the 3D map closes.
    func refreshMapBubblesUnderMap3D(situationAlerts: [MapAlert]) {
        refreshAdviceHour()
        let bubbles = MapMarks.bubbles(of: world, situationAlerts: situationAlerts)
        if bubbles != mapBubbles { mapBubbles = bubbles }
    }

    private func refreshAdviceHour() {
        let hour = world.clock.now.seconds / GameTime.secondsPerHour
        if hour != adviceHour { adviceHour = hour }
    }
}

/// Which sights lie on track (``GameSession/sightIsOnTrack(_:within:)``),
/// for one reach and command (L3-11).
struct SightsOnTrackMemo {
    let reach: Int64
    let commandRevision: Int
    var onTrack: [PlanPoint: Bool]
}

extension GameSession {
    /// Whether track passes within `reach` world units of the sight at
    /// `point`, where its mark leaves the tap to the track (decision 510).
    /// The map asks it of every mark shown, every frame, and each answer
    /// looked along every edge (L3-11): answers are kept until the reach
    /// (the map's zoom) or the track (a command) changes.
    public func sightIsOnTrack(_ point: PlanPoint, within reach: Int64) -> Bool {
        _ = world
        if sightsOnTrackMemo?.reach != reach || sightsOnTrackMemo?.commandRevision != commandRevision {
            sightsOnTrackMemo = SightsOnTrackMemo(reach: reach, commandRevision: commandRevision, onTrack: [:])
        }
        if let known = sightsOnTrackMemo?.onTrack[point] { return known }
        let onTrack = world.trackEdgePoint(near: point, within: reach) != nil
        sightsOnTrackMemo?.onTrack[point] = onTrack
        trackSearchesWorkedOut += 1
        return onTrack
    }
}
