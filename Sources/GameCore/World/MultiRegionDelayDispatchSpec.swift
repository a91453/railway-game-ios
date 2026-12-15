// Decision 1488 (MULTI-REGION-DELAY-RECOVERY-DISPATCH-SPEC): the value
// types of the dispatching engine that carries one late train's delay
// down a line through the regions of Japan (Tokyo, Nagoya, Kansai, Sanyo,
// Kyushu): which train goes first, where a slower train may wait in a
// passing loop for a faster one, how much of a late arrival a terminal's
// turnaround swallows, and what delay a train carries through each
// ``BorderPortalSpec`` of ``BorderPortalCatalog``.
//
// Pure values, nothing more: no ``GameWorld`` rule reads them yet, no save
// holds them (``SavedGame/currentVersion`` stays as it is). Whole numbers
// only: every point in time and every duration is in whole game seconds
// (`Int64`, as ``PortalHandover/crossingTimeSeconds``), never a floating
// point. The engine is ``MultiRegionDelayRecoveryEngine``. Docs:
// `docs/decisions/1488.md`.

// MARK: - Priority

/// Which trains a dispatcher lets through first: the seven tiers of a
/// Japanese line, from the fastest Shinkansen down to an empty train.
///
/// Ordered by precedence: a tier is *less than* another when it gives way
/// to it, so `.deadhead < .conventionalLocal < … < .shinkansenSuperExpress`.
/// A train may pass another only when its tier ``outranks(_:)`` the other's,
/// never one of the same tier.
public enum DispatchPriorityTier: String, CaseIterable, Codable, Hashable, Sendable {
    /// Nozomi and Mizuho: the highest.
    case shinkansenSuperExpress
    /// Hikari and Sakura.
    case shinkansenExpress
    /// Kodama and Tsubame.
    case shinkansenLocal
    /// Limited expresses and airport expresses on the conventional lines.
    case conventionalLimitedExpress
    /// Special rapids, rapids and the like.
    case conventionalRapid
    /// Trains that call at every station.
    case conventionalLocal
    /// A train running empty: the lowest.
    case deadhead

    /// Its place from the top, `1` (``shinkansenSuperExpress``) to `7`
    /// (``deadhead``).
    public var rank: Int {
        switch self {
        case .shinkansenSuperExpress: 1
        case .shinkansenExpress: 2
        case .shinkansenLocal: 3
        case .conventionalLimitedExpress: 4
        case .conventionalRapid: 5
        case .conventionalLocal: 6
        case .deadhead: 7
        }
    }

    /// Whether a train of this tier goes before one of `other`: strictly
    /// higher, never the same tier.
    public func outranks(_ other: DispatchPriorityTier) -> Bool {
        rank < other.rank
    }
}

extension DispatchPriorityTier: Comparable {
    /// `lhs` gives way to `rhs`.
    public static func < (lhs: DispatchPriorityTier, rhs: DispatchPriorityTier) -> Bool {
        rhs.outranks(lhs)
    }
}

// MARK: - Defaults

/// The standard values of the engine: headways, the overtake clearance and
/// the shortest turnarounds, in whole game seconds.
public enum DelayDispatchDefaults {
    /// The Shinkansen's usual block headway: three minutes.
    public static let shinkansenStandardHeadwaySeconds: Int64 = 180
    /// The Shinkansen's headway in the peak, as the Tokaido runs it.
    public static let shinkansenPeakHeadwaySeconds: Int64 = 150
    /// A busy conventional trunk line in a city.
    public static let metropolitanTrunkHeadwaySeconds: Int64 = 120
    /// How long a train held in a passing loop waits after the train that
    /// passed it, at least, before it leaves.
    public static let overtakeClearanceSeconds: Int64 = 60
    /// The shortest Shinkansen turnaround at a terminal (cleaning and the
    /// crew changing ends).
    public static let shinkansenMinimumTurnaroundSeconds: Int64 = 720
    /// The shortest turnaround of a city metro.
    public static let metroMinimumTurnaroundSeconds: Int64 = 180

    /// The largest headway or clearance the engine takes: an hour.
    public static let maximumIntervalSeconds: Int64 = GameTime.secondsPerHour
    /// The largest point in time or duration the engine takes: a week, so
    /// no sum it makes can overflow.
    public static let maximumTimetableSeconds: Int64 = 7 * GameTime.secondsPerDay
}

// MARK: - Stations

/// Whether a station has tracks beside the main line for a train to wait
/// on while another passes it.
public enum StationPassingCapability: Hashable, Sendable {
    /// No passing loop (Shin-Kobe, Atami, Okayama, Hiroshima): trains leave
    /// in the order they came, and one that catches up follows at the
    /// headway.
    case none
    /// A passing loop with `passingTracks` tracks beside the main line
    /// (Hamamatsu, Toyohashi, Nishi-Akashi, Himeji, Fukuyama): a slower
    /// train calling here may be held for a faster one to pass.
    case sideSiding(passingTracks: Int)

    /// The tracks of its passing loop, `0` with none.
    public var passingTracks: Int {
        switch self {
        case .none: 0
        case let .sideSiding(passingTracks): passingTracks
        }
    }

    /// Whether a train may be passed here.
    public var allowsOvertake: Bool {
        passingTracks > 0
    }

    /// The most tracks a passing loop may have.
    public static let maximumPassingTracks = 16

    /// Whether it is in shape: a passing loop has `1...16` tracks.
    public var isWellFormed: Bool {
        switch self {
        case .none: true
        case let .sideSiding(passingTracks): (1...Self.maximumPassingTracks).contains(passingTracks)
        }
    }
}

extension StationPassingCapability: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, passingTracks
    }

    /// Decodes `{"kind":"none"}` or `{"kind":"sideSiding","passingTracks":N}`,
    /// rejecting a loop of no tracks or more than ``maximumPassingTracks``.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        let capability: StationPassingCapability
        switch kind {
        case "none":
            capability = .none
        case "sideSiding":
            capability = .sideSiding(passingTracks: try container.decode(Int.self, forKey: .passingTracks))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "A station's passing capability is none or sideSiding."
            )
        }
        guard capability.isWellFormed else {
            throw DecodingError.dataCorruptedError(
                forKey: .passingTracks, in: container, debugDescription: "A passing loop has 1 to 16 tracks."
            )
        }
        self = capability
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try container.encode("none", forKey: .kind)
        case let .sideSiding(passingTracks):
            try container.encode("sideSiding", forKey: .kind)
            try container.encode(passingTracks, forKey: .passingTracks)
        }
    }
}

/// A station of the line the engine runs, in the order trains pass them.
public struct CorridorDispatchStation: Hashable, Codable, Sendable {
    public var id: String
    /// The region whose map it is on.
    public var regionID: RegionID
    public var passingCapability: StationPassingCapability
    /// The shortest stop a late train may make here, in seconds; a train
    /// whose timetable gives it a longer stop makes up the difference.
    public var minimumDwellSeconds: Int64
    /// The headway of the section from here to the next station when it
    /// is longer than the line's, `nil` for the line's.
    public var sectionHeadwaySeconds: Int64?
    /// The ``BorderPortalSpec`` the line passes between here and the next
    /// station, which must join this station's region with the next one's;
    /// `nil` when both are in one region.
    public var portalToNextID: String?

    public init(
        id: String, regionID: RegionID, passingCapability: StationPassingCapability, minimumDwellSeconds: Int64 = 0,
        sectionHeadwaySeconds: Int64? = nil, portalToNextID: String? = nil
    ) {
        self.id = id
        self.regionID = regionID
        self.passingCapability = passingCapability
        self.minimumDwellSeconds = minimumDwellSeconds
        self.sectionHeadwaySeconds = sectionHeadwaySeconds
        self.portalToNextID = portalToNextID
    }

    /// Whether its own fields are in shape: a name, a passing loop of
    /// `1...16` tracks if any, a minimum stop and a headway within an hour,
    /// a portal named if given. (Whether its portal joins the right regions
    /// is the corridor's check, ``MultiRegionDelayRecoveryEngine/validateInputs(stations:trains:initialDelays:minHeadwaySeconds:overtakeClearanceSeconds:portals:)``.)
    public var isWellFormed: Bool {
        !id.isEmpty && passingCapability.isWellFormed
            && (0...DelayDispatchDefaults.maximumIntervalSeconds).contains(minimumDwellSeconds)
            && (sectionHeadwaySeconds.map { (1...DelayDispatchDefaults.maximumIntervalSeconds).contains($0) } ?? true)
            && (portalToNextID.map { !$0.isEmpty } ?? true)
    }
}

// MARK: - Trains

/// What a terminal's turnaround gives a train before it runs back.
public struct TurnaroundPolicy: Hashable, Codable, Sendable {
    /// The time the timetable gives it between arriving and leaving again.
    public var scheduledTurnaroundSeconds: Int64
    /// The shortest it can be: cleaning and the crew changing ends.
    public var minTurnaroundSeconds: Int64
    /// The train it runs back as, `nil` when it is not named.
    public var returnTrainID: String?

    public init(scheduledTurnaroundSeconds: Int64, minTurnaroundSeconds: Int64, returnTrainID: String? = nil) {
        self.scheduledTurnaroundSeconds = scheduledTurnaroundSeconds
        self.minTurnaroundSeconds = minTurnaroundSeconds
        self.returnTrainID = returnTrainID
    }

    /// A Shinkansen terminal's: at least ``DelayDispatchDefaults/shinkansenMinimumTurnaroundSeconds``.
    public static func shinkansenTerminal(scheduledTurnaroundSeconds: Int64, returnTrainID: String? = nil) -> TurnaroundPolicy {
        TurnaroundPolicy(
            scheduledTurnaroundSeconds: scheduledTurnaroundSeconds,
            minTurnaroundSeconds: DelayDispatchDefaults.shinkansenMinimumTurnaroundSeconds, returnTrainID: returnTrainID
        )
    }

    /// A city metro's: at least ``DelayDispatchDefaults/metroMinimumTurnaroundSeconds``.
    public static func metroTerminal(scheduledTurnaroundSeconds: Int64, returnTrainID: String? = nil) -> TurnaroundPolicy {
        TurnaroundPolicy(
            scheduledTurnaroundSeconds: scheduledTurnaroundSeconds,
            minTurnaroundSeconds: DelayDispatchDefaults.metroMinimumTurnaroundSeconds, returnTrainID: returnTrainID
        )
    }

    /// The time it can give up to a late arrival:
    /// `max(0, scheduled − minimum)`.
    public var slackSeconds: Int64 {
        max(0, scheduledTurnaroundSeconds - minTurnaroundSeconds)
    }

    /// Whether it is in shape: a minimum of `0...` and a timetable no
    /// shorter than the minimum, both within a week, a return train named
    /// if given.
    public var isWellFormed: Bool {
        (0...DelayDispatchDefaults.maximumTimetableSeconds).contains(minTurnaroundSeconds)
            && (minTurnaroundSeconds...DelayDispatchDefaults.maximumTimetableSeconds).contains(scheduledTurnaroundSeconds)
            && (returnTrainID.map { !$0.isEmpty } ?? true)
    }
}

/// One train's run down the line: when its timetable has it at each
/// station, from the one it starts at to the one it ends at, with none
/// skipped (a station it does not call at is passed, ``Call/stops`` false).
public struct ScheduledTrainLeg: Hashable, Codable, Sendable {
    /// The train at one station.
    public struct Call: Hashable, Codable, Sendable {
        public var stationID: String
        /// When the timetable has it arrive (or pass), in game seconds;
        /// at the first station, ignored.
        public var arrivalSeconds: Int64
        /// When the timetable has it leave (or pass); at the last station,
        /// ignored.
        public var departureSeconds: Int64
        /// Whether it calls here; a train passing has the same arrival and
        /// departure and cannot be held for another to pass it.
        public var stops: Bool
        /// The recovery time (余裕時分) of the section to the next station:
        /// how much faster than its timetable it can run that section when
        /// late, `0..<` its running time; `0` at the last station.
        public var recoveryAllowanceSeconds: Int64

        public init(stationID: String, arrivalSeconds: Int64, departureSeconds: Int64, stops: Bool = true, recoveryAllowanceSeconds: Int64 = 0) {
            self.stationID = stationID
            self.arrivalSeconds = arrivalSeconds
            self.departureSeconds = departureSeconds
            self.stops = stops
            self.recoveryAllowanceSeconds = recoveryAllowanceSeconds
        }

        /// The timetable's departure as a ``GameTime``.
        public var scheduledDeparture: GameTime {
            GameTime(seconds: departureSeconds)
        }

        /// The timetable's arrival as a ``GameTime``.
        public var scheduledArrival: GameTime {
            GameTime(seconds: arrivalSeconds)
        }
    }

    public var trainID: String
    public var tier: DispatchPriorityTier
    /// Its stations in the line's order, two at least.
    public var calls: [Call]
    /// What its last station's turnaround gives it, `nil` when it does not
    /// run back.
    public var turnaround: TurnaroundPolicy?

    public init(trainID: String, tier: DispatchPriorityTier, calls: [Call], turnaround: TurnaroundPolicy? = nil) {
        self.trainID = trainID
        self.tier = tier
        self.calls = calls
        self.turnaround = turnaround
    }

    /// Whether its own fields are in shape: a name, two calls at least,
    /// a turnaround in shape if any. (Its stations and times are checked
    /// against the line by the engine's
    /// ``MultiRegionDelayRecoveryEngine/validateInputs(stations:trains:initialDelays:minHeadwaySeconds:overtakeClearanceSeconds:portals:)``.)
    public var isWellFormed: Bool {
        !trainID.isEmpty && calls.count >= 2 && (turnaround?.isWellFormed ?? true)
    }
}

/// A delay that starts the cascade: a train leaving a station later than it
/// otherwise could (a door fault, a passenger taken ill, a late crew).
public struct DelayInjection: Hashable, Codable, Sendable {
    public var trainID: String
    /// The station it leaves late, any of its stations but its last.
    public var stationID: String
    /// How much later, `1...` a day.
    public var extraSeconds: Int64

    public init(trainID: String, stationID: String, extraSeconds: Int64) {
        self.trainID = trainID
        self.stationID = stationID
        self.extraSeconds = extraSeconds
    }
}

// MARK: - Overtakes

/// A train standing at a station, about to leave down the next section: what
/// ``MultiRegionDelayRecoveryEngine/evaluateOvertake(ahead:behind:at:clearanceSeconds:minHeadwaySeconds:section:)``
/// weighs.
public struct DispatchTrainState: Hashable, Codable, Sendable {
    public var trainID: String
    public var tier: DispatchPriorityTier
    /// The earliest it can leave: its timetable, its arrival plus the
    /// shortest stop, and any delay put on it here.
    public var readySeconds: Int64
    /// When its timetable has it leave.
    public var scheduledDepartureSeconds: Int64
    /// Whether it calls here, so may be held for another train.
    public var canWaitHere: Bool
    /// The fastest it can run the next section: its timetable's running
    /// time less the recovery allowance.
    public var minimumRunSecondsToNext: Int64
    /// When its timetable has it at the next station; it never arrives
    /// earlier.
    public var scheduledArrivalAtNextSeconds: Int64

    public init(
        trainID: String, tier: DispatchPriorityTier, readySeconds: Int64, scheduledDepartureSeconds: Int64, canWaitHere: Bool,
        minimumRunSecondsToNext: Int64, scheduledArrivalAtNextSeconds: Int64
    ) {
        self.trainID = trainID
        self.tier = tier
        self.readySeconds = readySeconds
        self.scheduledDepartureSeconds = scheduledDepartureSeconds
        self.canWaitHere = canWaitHere
        self.minimumRunSecondsToNext = minimumRunSecondsToNext
        self.scheduledArrivalAtNextSeconds = scheduledArrivalAtNextSeconds
    }
}

/// The section ahead as the last train into it left it: when that train
/// left the station and when it reached the next, `nil` when no train has
/// gone yet.
public struct SectionClearance: Hashable, Codable, Sendable {
    public var lastDepartureSeconds: Int64?
    public var lastArrivalSeconds: Int64?

    public init(lastDepartureSeconds: Int64?, lastArrivalSeconds: Int64?) {
        self.lastDepartureSeconds = lastDepartureSeconds
        self.lastArrivalSeconds = lastArrivalSeconds
    }

    /// No train has gone into the section yet.
    public static let free = SectionClearance(lastDepartureSeconds: nil, lastArrivalSeconds: nil)
}

/// A slower train held in a passing loop so a faster one behind it goes
/// first.
public struct OvertakeDecision: Hashable, Codable, Sendable {
    /// The station whose loop the slower train waits in.
    public var stationID: String
    public var heldTrainID: String
    public var heldTier: DispatchPriorityTier
    public var overtakingTrainID: String
    public var overtakingTier: DispatchPriorityTier
    /// When the faster train leaves (or passes) the station.
    public var overtakingDepartureSeconds: Int64
    /// When the faster train reaches the next station.
    public var overtakingArrivalAtNextSeconds: Int64
    /// The earliest the held train may leave now: the faster train's
    /// departure plus the clearance, or its own ready time if later.
    public var heldEarliestDepartureSeconds: Int64
    /// How much later the held train leaves than it would have, `0...`.
    public var heldExtraDelaySeconds: Int64
    /// How much earlier the faster train reaches the next station than
    /// it would have behind the slower one, `1...`.
    public var overtakingSavedSeconds: Int64
    /// Whether the timetable already has the faster train leave first (a
    /// planned 待避), not one the dispatcher made.
    public var wasPlanned: Bool

    public init(
        stationID: String, heldTrainID: String, heldTier: DispatchPriorityTier, overtakingTrainID: String,
        overtakingTier: DispatchPriorityTier, overtakingDepartureSeconds: Int64, overtakingArrivalAtNextSeconds: Int64,
        heldEarliestDepartureSeconds: Int64, heldExtraDelaySeconds: Int64, overtakingSavedSeconds: Int64, wasPlanned: Bool
    ) {
        self.stationID = stationID
        self.heldTrainID = heldTrainID
        self.heldTier = heldTier
        self.overtakingTrainID = overtakingTrainID
        self.overtakingTier = overtakingTier
        self.overtakingDepartureSeconds = overtakingDepartureSeconds
        self.overtakingArrivalAtNextSeconds = overtakingArrivalAtNextSeconds
        self.heldEarliestDepartureSeconds = heldEarliestDepartureSeconds
        self.heldExtraDelaySeconds = heldExtraDelaySeconds
        self.overtakingSavedSeconds = overtakingSavedSeconds
        self.wasPlanned = wasPlanned
    }
}

// MARK: - Results

/// What a terminal's turnaround did with a late arrival:
/// `absorbed = min(delay, max(0, scheduled − minimum))`, and the rest is
/// carried into the train running back.
public struct TurnaroundRecovery: Hashable, Codable, Sendable {
    /// The arrival's delay, `0` when it was early or on time.
    public var arrivalDelaySeconds: Int64
    /// The time the turnaround could give up.
    public var slackSeconds: Int64
    /// The part of the delay the turnaround swallowed.
    public var absorbedSeconds: Int64
    /// The part the train running back leaves late by, never negative.
    public var propagatedReturnDelaySeconds: Int64
    /// The train it runs back as, when named.
    public var returnTrainID: String?

    public init(arrivalDelaySeconds: Int64, slackSeconds: Int64, absorbedSeconds: Int64, propagatedReturnDelaySeconds: Int64, returnTrainID: String?) {
        self.arrivalDelaySeconds = arrivalDelaySeconds
        self.slackSeconds = slackSeconds
        self.absorbedSeconds = absorbedSeconds
        self.propagatedReturnDelaySeconds = propagatedReturnDelaySeconds
        self.returnTrainID = returnTrainID
    }
}

/// A train's delay as it passed one ``BorderPortalSpec``: the same names as
/// ``PortalHandover``'s, for the hand-over to the next region's map.
public struct PortalDelaySnapshot: Hashable, Codable, Sendable {
    public var portalID: String
    public var fromRegion: RegionID
    public var toRegion: RegionID
    public var trainID: String
    /// The middle of its run through the section the portal is in:
    /// `departure + (arrival − departure) / 2`, rounded down.
    public var crossingTimeSeconds: Int64
    /// The same of its timetable.
    public var scheduledCrossingTimeSeconds: Int64
    /// How late it crossed, `0...`.
    public var delaySeconds: Int64

    public init(
        portalID: String, fromRegion: RegionID, toRegion: RegionID, trainID: String, crossingTimeSeconds: Int64,
        scheduledCrossingTimeSeconds: Int64, delaySeconds: Int64
    ) {
        self.portalID = portalID
        self.fromRegion = fromRegion
        self.toRegion = toRegion
        self.trainID = trainID
        self.crossingTimeSeconds = crossingTimeSeconds
        self.scheduledCrossingTimeSeconds = scheduledCrossingTimeSeconds
        self.delaySeconds = delaySeconds
    }
}

/// What one start of delay did to the whole line: every train's times,
/// the overtakes the dispatcher made, the delays carried through each
/// portal, and the dispatcher's summary.
public struct DelayCascadeReport: Hashable, Codable, Sendable {
    /// A train at one station.
    public struct StationRecord: Hashable, Codable, Sendable {
        public var stationID: String
        public var regionID: RegionID
        /// When it arrived (or passed), `nil` at its first station.
        public var arrivalSeconds: Int64?
        /// When it left (or passed), `nil` at its last station.
        public var departureSeconds: Int64?
        /// How late it arrived, `0` at its first station.
        public var arrivalDelaySeconds: Int64
        /// How late it left, `0` at its last station.
        public var departureDelaySeconds: Int64

        public init(stationID: String, regionID: RegionID, arrivalSeconds: Int64?, departureSeconds: Int64?, arrivalDelaySeconds: Int64, departureDelaySeconds: Int64) {
            self.stationID = stationID
            self.regionID = regionID
            self.arrivalSeconds = arrivalSeconds
            self.departureSeconds = departureSeconds
            self.arrivalDelaySeconds = arrivalDelaySeconds
            self.departureDelaySeconds = departureDelaySeconds
        }

        /// Its delay at the station: how late it left, or at its last
        /// station how late it arrived.
        public var delaySeconds: Int64 {
            departureSeconds == nil ? arrivalDelaySeconds : departureDelaySeconds
        }
    }

    /// One train's run.
    public struct TrainOutcome: Hashable, Codable, Sendable {
        public var trainID: String
        public var tier: DispatchPriorityTier
        public var stations: [StationRecord]
        /// The most it was late anywhere, arriving or leaving.
        public var maximumDelaySeconds: Int64
        /// How late it reached its last station.
        public var terminalDelaySeconds: Int64
        /// The station from which it ran on time to the end, `nil` when it
        /// was never late or was still late at its end.
        public var recoveryStationID: String?
        /// When it left that station on time (or arrived, at its last).
        public var recoveredAtSeconds: Int64?
        /// What its terminal's turnaround did, `nil` when it does not run
        /// back.
        public var turnaround: TurnaroundRecovery?

        public init(
            trainID: String, tier: DispatchPriorityTier, stations: [StationRecord], maximumDelaySeconds: Int64,
            terminalDelaySeconds: Int64, recoveryStationID: String?, recoveredAtSeconds: Int64?, turnaround: TurnaroundRecovery?
        ) {
            self.trainID = trainID
            self.tier = tier
            self.stations = stations
            self.maximumDelaySeconds = maximumDelaySeconds
            self.terminalDelaySeconds = terminalDelaySeconds
            self.recoveryStationID = recoveryStationID
            self.recoveredAtSeconds = recoveredAtSeconds
            self.turnaround = turnaround
        }

        /// Whether it was late anywhere.
        public var wasDelayed: Bool {
            maximumDelaySeconds > 0
        }
    }

    /// The dispatcher's summary (運転整理): how bad, how wide, how much
    /// the turnarounds swallowed and how much crossed into another region.
    public struct Summary: Hashable, Codable, Sendable {
        /// The most any train was late.
        public var maximumDelaySeconds: Int64
        /// The trains late anywhere.
        public var affectedTrainCount: Int
        /// The trains still late at their last station.
        public var unrecoveredTrainCount: Int
        /// The sum of every train's delay at its last station.
        public var totalTerminalDelaySeconds: Int64
        /// The sum of what the turnarounds swallowed.
        public var totalAbsorbedSeconds: Int64
        /// The sum of what the turnarounds passed on to trains running back.
        public var totalPropagatedReturnDelaySeconds: Int64
        /// The sum of the delays carried through the portals into another
        /// region.
        public var crossRegionSpilloverSeconds: Int64
        /// The overtakes the dispatcher made, planned ones not counted.
        public var unplannedOvertakeCount: Int

        public init(
            maximumDelaySeconds: Int64, affectedTrainCount: Int, unrecoveredTrainCount: Int, totalTerminalDelaySeconds: Int64,
            totalAbsorbedSeconds: Int64, totalPropagatedReturnDelaySeconds: Int64, crossRegionSpilloverSeconds: Int64,
            unplannedOvertakeCount: Int
        ) {
            self.maximumDelaySeconds = maximumDelaySeconds
            self.affectedTrainCount = affectedTrainCount
            self.unrecoveredTrainCount = unrecoveredTrainCount
            self.totalTerminalDelaySeconds = totalTerminalDelaySeconds
            self.totalAbsorbedSeconds = totalAbsorbedSeconds
            self.totalPropagatedReturnDelaySeconds = totalPropagatedReturnDelaySeconds
            self.crossRegionSpilloverSeconds = crossRegionSpilloverSeconds
            self.unplannedOvertakeCount = unplannedOvertakeCount
        }
    }

    /// Every train, by its first timetabled departure, then its name.
    public var trains: [TrainOutcome]
    /// Every overtake, planned ones too, station by station in the order
    /// they happened.
    public var overtakes: [OvertakeDecision]
    /// Every train through every portal, section by section down the line,
    /// then by crossing time, then by train.
    public var portalSnapshots: [PortalDelaySnapshot]
    public var summary: Summary

    public init(trains: [TrainOutcome], overtakes: [OvertakeDecision], portalSnapshots: [PortalDelaySnapshot], summary: Summary) {
        self.trains = trains
        self.overtakes = overtakes
        self.portalSnapshots = portalSnapshots
        self.summary = summary
    }

    /// The train named `trainID`, `nil` when none is.
    public func outcome(of trainID: String) -> TrainOutcome? {
        trains.first { $0.trainID == trainID }
    }
}

// MARK: - Errors

/// Why the engine refused its inputs, the first problem found: the line's
/// settings, then the stations in order, then the trains in order, then
/// the delays in order, then whether the timetable runs on time at all.
public enum DelayDispatchInputError: Error, Hashable, Sendable {
    /// A headway outside `1...` an hour.
    case headwayOutOfRange(Int64)
    /// An overtake clearance outside `0...` an hour.
    case clearanceOutOfRange(Int64)
    /// Fewer than two stations.
    case corridorTooShort
    case stationOutOfShape(stationID: String)
    case duplicateStationID(String)
    /// The last station names a portal: there is no section after it.
    case portalPastLastStation(stationID: String)
    /// The next station is in another region but no portal is named.
    case regionChangeWithoutPortal(stationID: String)
    /// The portal is not one of the catalog's.
    case unknownPortal(stationID: String, portalID: String)
    /// The portal does not join this station's region with the next one's.
    case portalDoesNotJoin(stationID: String, portalID: String)
    case trainOutOfShape(trainID: String)
    case duplicateTrainID(String)
    /// A call at a station the line does not have.
    case unknownStation(trainID: String, stationID: String)
    /// Calls not at consecutive stations of the line, in its order.
    case callsNotInCorridorOrder(trainID: String)
    /// A time out of a week, a departure before its arrival, a pass with
    /// a stop's times, a section of no running time, or a recovery
    /// allowance outside `0..<` its running time.
    case timesOutOfOrder(trainID: String, stationID: String)
    case unknownInjectionTrain(trainID: String)
    /// A delay at a station the train does not leave.
    case injectionOffRoute(trainID: String, stationID: String)
    /// A delay outside `1...` a day.
    case injectionOutOfRange(trainID: String, stationID: String)
    case duplicateInjection(trainID: String, stationID: String)
    /// With no delay at all, this train cannot keep its timetable here
    /// (two trains closer than the headway, an overtake with no loop or
    /// no clearance): the timetable itself does not run.
    case timetableNotRunnable(trainID: String, stationID: String)
}
