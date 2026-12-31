import Foundation

/// Decision 2318: what the player has done for the passport's city stamps.
/// It is no part of a `GameWorld` or its save: whoever keeps it writes it
/// where it likes. It only ever grows.
public struct RailPassportProgress: Hashable, Sendable {
    /// The stations passenger trains have called at, by the stamp of the
    /// city they are in. A station goes by the name it keeps in every game
    /// (``RealRailways/stationKey(_:)``), not by its `StationID`, which
    /// another game gives to another station.
    public fileprivate(set) var stations: [String: Set<String>]
    /// The landmarks whose postcards are taken (``PostcardSpot/id``).
    public fileprivate(set) var postcards: Set<String>

    /// Names of nothing but spaces are left out. One the catalogues do not
    /// have (a later version's) is kept, and counts for nothing.
    public init(stations: [String: Set<String>] = [:], postcards: Set<String> = []) {
        func isNamed(_ name: String) -> Bool { !name.allSatisfy(\.isWhitespace) }
        self.stations = stations.mapValues { $0.filter(isNamed) }.filter { isNamed($0.key) && !$0.value.isEmpty }
        self.postcards = postcards.filter(isNamed)
    }

    /// Decision 2322: keeps the postcard of `landmarkID`; whether it is a
    /// new one. A landmark with no postcard changes nothing.
    @discardableResult
    public mutating func record(postcard landmarkID: String) -> Bool {
        PostcardCatalogue.spot(landmarkID: landmarkID) != nil && postcards.insert(landmarkID).inserted
    }
}

extension RailPassportProgress: Codable {
    private enum CodingKeys: String, CodingKey { case stations, postcards }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(stations: try container.decodeIfPresent([String: Set<String>].self, forKey: .stations) ?? [:],
                  postcards: try container.decodeIfPresent(Set<String>.self, forKey: .postcards) ?? [])
    }

    /// In alphabetical order, so the same progress is written the same way.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(stations.mapValues { $0.sorted() }, forKey: .stations)
        try container.encode(postcards.sorted(), forKey: .postcards)
    }
}

/// Decision 2318: how far one city stamp is.
public struct RailPassportStampStatus: Hashable, Sendable, Codable, Identifiable {
    /// The stamp's (``RailPassportStamp/id``).
    public let id: String
    /// Different stations called at, and postcards taken; they go on
    /// counting past what the stamp asks for.
    public let stationStops: Int
    public let requiredStationStops: Int
    public let postcards: Int
    public let requiredPostcards: Int

    /// Whether the stamp is in colour.
    public var isUnlocked: Bool { stationStops >= requiredStationStops && postcards >= requiredPostcards }
}

/// Decision 2318: how much of a region, or of the whole passport, is done.
public struct RailPassportCompletion: Hashable, Sendable, Codable {
    public let unlockedStamps: Int
    public let totalStamps: Int
    public let postcards: Int
    public let totalPostcards: Int

    public var isComplete: Bool { unlockedStamps == totalStamps && postcards == totalPostcards }

    /// Stamps and postcards alike, rounded down: 100 only when all are done.
    public var percent: Int {
        let total = totalStamps + totalPostcards
        return total > 0 ? (unlockedStamps + postcards) * 100 / total : 100
    }
}

/// Decision 2318: something new in the passport, for the screen to celebrate.
public enum RailPassportEvent: Hashable, Sendable, Codable {
    case stationVisited(stampID: String, station: String)
    case postcardTaken(landmarkID: String)
    case stampUnlocked(stampID: String)
    /// Every stamp and every postcard of the region.
    case regionCompleted(StationPassportRegion)
    case passportCompleted

    /// Decision 2322: whether it is more than one more of something.
    public var isMilestone: Bool {
        switch self {
        case .stationVisited, .postcardTaken: false
        case .stampUnlocked, .regionCompleted, .passportCompleted: true
        }
    }
}

/// Decision 2318: a picture as it was taken.
public struct PostcardShot: Hashable, Sendable {
    /// Decision 2322: what a camera shows of the landmark, measured in its
    /// own picture, up and down as well as to the sides.
    public struct Framing: Hashable, Sendable {
        public let isInPicture: Bool
        /// How much of the picture the landmark fills, the fuller of its
        /// height and width; over 1 it is cut off.
        public let share: Float

        public init(isInPicture: Bool, share: Float) {
            self.isInPicture = isInPicture
            self.share = share
        }
    }

    /// What it is of; its `id` is the postcard's landmark.
    public let landmark: PhotoPostcardSightline.Landmark
    public let viewpoint: PhotoPostcardSightline.Viewpoint
    /// Which way the camera faces, degrees from north through east.
    public let heading: Float
    public let lens: PhotoLensPreset
    /// How wide the picture is for 1 tall.
    public let aspect: Float
    /// What stands about.
    public let occluders: [PhotoPostcardSightline.Occluder]
    /// As a camera measured it; `nil` to reckon it from `heading`, `lens`
    /// and `aspect`, whichever way up or down the camera looks.
    public let framing: Framing?

    public init(of landmark: PhotoPostcardSightline.Landmark, from viewpoint: PhotoPostcardSightline.Viewpoint, heading: Float,
                lens: PhotoLensPreset, aspect: Float = 1.5, occluders: [PhotoPostcardSightline.Occluder] = [], framing: Framing? = nil) {
        self.landmark = landmark
        self.viewpoint = viewpoint
        self.heading = heading
        self.lens = lens
        self.aspect = aspect
        self.occluders = occluders
        self.framing = framing
    }
}

/// Decision 2318: whether a picture is a postcard, and if not, why.
public enum PostcardVerdict: Hashable, Sendable {
    case accepted
    /// The landmark has no postcard.
    case noPostcard
    /// Taken in a tunnel.
    case underground
    /// Farther than ``RailPassportEngine/farthest``.
    case tooFar
    /// The camera faces another way.
    case notInPicture
    /// Too small in the picture: nearer, or a longer lens.
    case tooSmall
    /// Cut off by the picture's edge: farther, or a wider lens.
    case cutOff
    /// Something hides it, with the way round where there is one.
    case hidden(PhotoPostcardSightline.Obstruction)
}

/// Decision 2318: the rules of the passport's city stamps and postcards.
/// Every function is pure and gives the same answer in whatever order
/// things were done.
public enum RailPassportEngine {
    /// The farthest a postcard is taken from, metres: beyond it the 3D map
    /// draws no shadows (decision 2315).
    public static let farthest: Float = 4_000
    /// The least of the picture the landmark fills, a third of what is
    /// comfortable (``PhotoPostcardSightline/comfortableShare``).
    public static let leastShare: Float = 0.2

    // MARK: - Doing something

    /// The passport after something was done, and what is new in it.
    public struct Update: Hashable, Sendable {
        public let progress: RailPassportProgress
        /// In the order to show them: the station or the postcard, the
        /// stamp, the region, the passport. Empty when nothing is new.
        public let events: [RailPassportEvent]
    }

    /// A train called at `station` (``RailPassportProgress/stations``) in
    /// the city of `stampID`. One that carries no passengers, a station
    /// already counted and a city with no stamp change nothing.
    public static func recordStop(at station: String, stampID: String, carriesPassengers: Bool, in progress: RailPassportProgress) -> Update {
        guard carriesPassengers, RailPassportStampCatalogue.stamp(id: stampID) != nil, !station.allSatisfy(\.isWhitespace) else {
            return Update(progress: progress, events: [])
        }
        var after = progress
        after.stations[stampID, default: []].insert(station)
        return Update(progress: after, events: events(from: progress, to: after))
    }

    /// `shot` was taken: its postcard is kept when the ``verdict(on:)``
    /// accepts it.
    public static func recordPhoto(_ shot: PostcardShot, in progress: RailPassportProgress) -> (verdict: PostcardVerdict, update: Update) {
        let verdict = verdict(on: shot)
        guard verdict == .accepted else { return (verdict, Update(progress: progress, events: [])) }
        var after = progress
        after.record(postcard: shot.landmark.id)
        return (verdict, Update(progress: after, events: events(from: progress, to: after)))
    }

    // MARK: - The picture

    /// Whether `shot` is its landmark's postcard. The lens, the hour and
    /// the exposure the postcard recommends are advice: any that show the
    /// landmark well will do.
    public static func verdict(on shot: PostcardShot) -> PostcardVerdict {
        guard let spot = PostcardCatalogue.spot(landmarkID: shot.landmark.id) else { return .noPostcard }
        guard shot.viewpoint.place != .undergroundTrack else { return .underground }
        let plan = PhotoPostcardSightline.plan(of: shot.landmark, from: shot.viewpoint, aspect: shot.aspect, occluders: shot.occluders)
        guard plan.distance <= farthest else { return .tooFar }
        guard shot.framing?.isInPicture ?? isInPicture(shot, plan: plan) else { return .notInPicture }
        // The plan's share is with its own lens; a picture's grows with the focal length.
        let share = shot.framing?.share ?? plan.share * Float(shot.lens.focalLength) / Float(plan.lens.focalLength)
        guard share >= leastShare else { return .tooSmall }
        // A train's window cannot step back: from beside the line, the
        // recommended lens is as much of the landmark as there is to have.
        let isAsWideAsAdvised = spot.vantage == .trainWindow && shot.lens.focalLength <= spot.recommendedLens.focalLength
        guard share <= 1 || isAsWideAsAdvised else { return .cutOff }
        if let obstruction = plan.obstruction { return .hidden(obstruction) }
        return .accepted
    }

    /// Whether the landmark's middle is between the picture's sides, or,
    /// from right beside it, the camera faces some part of it. How far up
    /// or down the camera looks is not asked: ``PostcardShot/framing`` does.
    private static func isInPicture(_ shot: PostcardShot, plan: PhotoPostcardSightline.Plan) -> Bool {
        guard shot.heading.isFinite else { return false }
        let off = abs((plan.bearing - shot.heading).remainder(dividingBy: 360)) * .pi / 180
        let halfPicture = shot.lens.horizontalFieldOfView(aspect: shot.aspect) / 2
        let halfWidth = shot.landmark.width / 2
        let halfLandmark: Float = plan.distance > halfWidth ? asinf(halfWidth / plan.distance) : .pi
        return off <= max(halfPicture, halfLandmark)
    }

    // MARK: - How far it is

    public static func status(of stamp: RailPassportStamp, in progress: RailPassportProgress) -> RailPassportStampStatus {
        RailPassportStampStatus(id: stamp.id, stationStops: progress.stations[stamp.id]?.count ?? 0,
                                requiredStationStops: stamp.requiredStationStops,
                                postcards: PostcardCatalogue.spots(stampID: stamp.id).count { progress.postcards.contains($0.id) },
                                requiredPostcards: stamp.requiredPostcards)
    }

    /// Every stamp's, in the catalogue's order.
    public static func statuses(in progress: RailPassportProgress) -> [RailPassportStampStatus] {
        RailPassportStampCatalogue.stamps.map { status(of: $0, in: progress) }
    }

    /// How much of `region` is done; of the whole passport for `nil`.
    public static func completion(of region: StationPassportRegion? = nil, in progress: RailPassportProgress) -> RailPassportCompletion {
        let stamps = region.map(RailPassportStampCatalogue.stamps(in:)) ?? RailPassportStampCatalogue.stamps
        let spots = region.map(PostcardCatalogue.spots(in:)) ?? PostcardCatalogue.spots
        return RailPassportCompletion(unlockedStamps: stamps.count { status(of: $0, in: progress).isUnlocked }, totalStamps: stamps.count,
                                      postcards: spots.count { progress.postcards.contains($0.id) }, totalPostcards: spots.count)
    }

    // MARK: - What is new

    /// What `after` has that `before` had not, in the order to show it
    /// (``Update/events``), the stamps and postcards in the catalogues'.
    public static func events(from before: RailPassportProgress, to after: RailPassportProgress) -> [RailPassportEvent] {
        guard before != after else { return [] }
        var events: [RailPassportEvent] = []
        for stamp in RailPassportStampCatalogue.stamps {
            let new = (after.stations[stamp.id] ?? []).subtracting(before.stations[stamp.id] ?? [])
            events += new.sorted().map { .stationVisited(stampID: stamp.id, station: $0) }
        }
        for spot in PostcardCatalogue.spots where after.postcards.contains(spot.id) && !before.postcards.contains(spot.id) {
            events.append(.postcardTaken(landmarkID: spot.id))
        }
        for stamp in RailPassportStampCatalogue.stamps
        where status(of: stamp, in: after).isUnlocked && !status(of: stamp, in: before).isUnlocked {
            events.append(.stampUnlocked(stampID: stamp.id))
        }
        for region in StationPassportRegion.allCases
        where completion(of: region, in: after).isComplete && !completion(of: region, in: before).isComplete {
            events.append(.regionCompleted(region))
        }
        if completion(in: after).isComplete, !completion(in: before).isComplete { events.append(.passportCompleted) }
        return events
    }
}
