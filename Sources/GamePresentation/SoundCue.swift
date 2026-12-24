import Foundation
import GameCore

/// A sound the app plays for something that happened in the game: the
/// sounds of the first promo video, so the game sounds as the video does
/// (`tools/audio/`). Only what to play: the app plays it, and the player
/// can turn the sounds off. Never part of the world, never saved.
public enum SoundCue: Hashable, Sendable {
    /// A train in service arrived at a station: the station's chime.
    /// `watched` when one of the trains is one the player is looking at
    /// (``GameSession/watchedTrainIDs``); the app rings the others quieter
    /// and less often, so a busy network does not ring all the time.
    ///
    /// Decision 219: for a watched train, `chime` is the station's
    /// (``StationChime``), and `motif` plays only its first notes, at 600×
    /// and faster (``arrivalCue(for:watched:speed:in:)``).
    case arrival(watched: Bool, chime: StationChime = .local, motif: Bool = false)
    /// Track was built: a rail joint.
    case track
    /// The player moved to another tool, or into or out of a game: a whoosh.
    case transition
    /// The player put up a building or a platform (decision 117): a
    /// rising pluck over a soft thud.
    case built
    /// Fares or rent came in (decision 117): a bright double ding.
    case income
    /// The game refused what the player asked (a failure message,
    /// decision 184): two soft low plucks, falling.
    case refused
    /// A new worry in the news log (decision 184: debt, a deadline, a
    /// typhoon, a town short of materials): two short bells.
    case warning
    /// A challenge's goal or a city's request was met (decision 256): a
    /// short rising tune on the metro chime's phrase.
    case goalMet
    /// A real line was bought (decision 315): the local station chime's
    /// two notes, a cadence onto the tonic and a low stamp.
    case lineAcquired
    /// Day passes went on sale, or at a new price (decision 373): a
    /// ticket machine printing one, its cutter, the ticket dropping.
    case ticketIssued
    /// The followed train's horn (decision 403, 續二): the 3D follow
    /// bar's button, or a Taiwan Railway train nearing a stop or running
    /// into a tunnel (``TrainHorn``).
    case horn(TrainHorn)
    /// A model new to the fleet came ashore (decision 566): a short
    /// fanfare on the station chime's pentatonic scale, drum taps under it.
    case newTrain
    /// A bought line's first train out, its opening (decision 1044): a
    /// bugle call on the C major chord, a drum roll under it.
    case lineOpened
    /// Decision 675, Kenney's Interface Sounds: a button pressed, a switch or
    /// choice changed, a main action confirmed, a removal or back, a panel
    /// opened. Short, soft and quiet; heard only with the sounds on.
    case uiTap
    case uiToggle
    case uiConfirm
    case uiCancel
    case uiOpen
    /// Decision 853: a watched train's doors started closing at 60× or
    /// slower, and its line's melody plays (``DepartureMelody``).
    case departure(DepartureMelody)
    /// Decision 883: a watched train's doors started closing at a station
    /// set to a melody the player wrote, and these notes play, made on the
    /// device from the piano's samples (``PlayerMelodySynth``).
    case playerDeparture([MelodyNote])
    /// Decision 1180: the cab master-controller / brake handle moved into
    /// a new notch during manual driving.
    case notchClick
    /// Decision 1180: the manual-drive pneumatic brake valve engaged or
    /// notched deeper, venting compressed air.
    case airBrake
    /// Decision 1180: the manual-drive brake stepped back toward coasting
    /// and released cylinder pressure.
    case brakeRelease
    /// Decision 1180: an opposing train swept close past the followed
    /// train at speed in 3D view.
    case passingTrain
    /// Decision 1180: a followed train's cab/passenger doors locked just as
    /// its departure began at slow speed (60× or slower).
    case doorLock
    /// Decision 1195: 1-bar piano chime played before a native-TTS cabin
    /// announcement, synthesized on device via ``PlayerMelodySynth`` in
    /// `.chime` length.
    case cabChime([MelodyNote])
    /// Decision 1243 (PR-A2): followed train entering a tunnel in 3D view.
    case tunnelEntry
    /// Decision 1243 (PR-A2): level crossing warning bell when a surface train
    /// nears a road/railway grade crossing in 3D view.
    case levelCrossingBell
    /// Decision 1243 (PR-A2): tight-curve wheel-flange squeal (exterior 0..2,
    /// cab interior 0..1).
    case curveSqueal(inCab: Bool = false, variant: Int = 0)
    /// Decision 1243 (PR-A2): switch/turnout frog rail-joint clatter.
    case turnoutCross(variant: Int = 0)
    /// Decision 1243 (PR-A2): low-probability background air compressor while
    /// standing at a stop.
    case compressor
    /// Decision 1243 (PR-A2): brake-cylinder exhaust after coming to a stop.
    case airPurge
    /// Decision 1243 (PR-A2): low-frequency suspension rebound when coming to rest.
    case stopSettle
    /// Decision 1652: concrete/masonry demolition crumble when tearing down a
    /// building, station, station commerce, or freight yard.
    case demolished
    /// Decision 1652: crisp metallic/stone impact when dismantling track,
    /// platforms, or road stretches.
    case dismantled
    /// Decision 1652: weighty foundation thud for heavy engineering works
    /// (freight yards, real-line depots, and road paving).
    case heavyWorks

    /// When each train in service last arrived at a call, as its service
    /// times record it (`ServiceTimes/arrival`), and whether it stands at
    /// its timetable's last call, by train. Taken before the world advances
    /// and compared after it with ``trainsArrived(since:in:)``.
    static func arrivals(in world: GameWorld) -> [TrainID: Arrival] {
        var arrivals: [TrainID: Arrival] = [:]
        for train in world.trains {
            if let times = train.times {
                let atLastCall = if case .waitingAtStop(let stop, _) = train.execution { stop == train.timetable.count - 1 } else { false }
                arrivals[train.id] = Arrival(time: times.arrival, atLastCall: atLastCall, lastCall: train.timetable.last?.station)
            }
        }
        return arrivals
    }

    /// A train's last arrival before a step (``arrivals(in:)``).
    struct Arrival: Hashable, Sendable {
        var time: GameTime
        var atLastCall: Bool
        /// The station of its timetable's last call: where a service that
        /// completes within the step arrived last (decision 219).
        var lastCall: StationID?
    }

    /// A train that arrived within a step, and at which station, when it
    /// is known (decision 219).
    struct ArrivedTrain: Hashable, Sendable {
        var train: TrainID
        var station: StationID?
    }

    /// The trains in service that arrived at a call in `world` since
    /// `before` (``arrivals(in:)`` of the same world earlier), in train
    /// order.
    ///
    /// Starting a service, or a line sending a train out, counts as
    /// arriving at its first call in GameCore, and the train has left no
    /// call of that service yet (`ServiceTimes/departure` is `nil`): that
    /// is not an arrival. For a train already in service before, a new
    /// arrival time is an arrival, even one it has left again within the
    /// same step. A train whose service started within the step arrived
    /// somewhere only if it now stands at a later call, reached no earlier
    /// than it left the one before (`arrival >= departure`); one still on
    /// its way from its first call has `arrival < departure`. (At 600× a
    /// line sends a train out at a minute and it leaves 42 s later, within
    /// the same tick.)
    ///
    /// A train in service before the step that now has no service times
    /// (or another service that has left no call yet) completed its
    /// service within the step (and a line may have sent it out again).
    /// Completing means leaving the last call, so unless it already stood
    /// there before the step, it arrived there within the step: that
    /// arrival counts too. GameCore keeps no times of a completed service,
    /// and a loop step can hold several ticks
    /// (``GameSession/maximumStepDuration``).
    ///
    /// Decision 219: each with the station it arrived at. A train standing
    /// at a call arrived at that call's station; one already on its way
    /// again (it arrived and left within the step) arrived at the call it
    /// left, the one before the call it heads for; one that completed its
    /// service arrived at its last call.
    static func trainsArrived(since before: [TrainID: Arrival], in world: GameWorld) -> [ArrivedTrain] {
        world.trains.compactMap { train in
            guard let times = train.times, let departure = times.departure else {
                guard let earlier = before[train.id], !earlier.atLastCall else { return nil }
                // Still the same send-out, not left yet: no arrival.
                return train.times?.arrival == earlier.time ? nil : ArrivedTrain(train: train.id, station: earlier.lastCall)
            }
            let arrived: Bool
            if let earlier = before[train.id] {
                arrived = earlier.time != times.arrival
            } else {
                arrived = times.arrival >= departure
            }
            return arrived ? ArrivedTrain(train: train.id, station: station(arrivedAtBy: train)) : nil
        }
    }

    /// The station of the call a train in service last arrived at: the one
    /// it stands at, or the one before the call it heads for.
    private static func station(arrivedAtBy train: Train) -> StationID? {
        let timetable = train.timetable
        switch train.execution {
        case .waitingAtStop(let stop, _)?:
            return timetable.indices.contains(stop) ? timetable[stop].station : nil
        case .travellingToStop(let stop, _)?:
            let left = stop > 0 ? stop - 1 : timetable.count - 1
            return timetable.indices.contains(left) ? timetable[left].station : nil
        case nil:
            return nil
        }
    }

    /// The one sound for the trains that arrived within a step, or `nil`
    /// (decision 219, the research note's §6). The station's chime
    /// (``StationChime``) and its motif are for a watched train only:
    ///
    /// - a watched train rings its station's whole chime at 60× and
    ///   slower, and its motif, the first two or three notes, at 600× and
    ///   faster (stations are a second or two apart);
    /// - the others ring the local chime, quieter, at every speed, as
    ///   before (the app rings them at most every few seconds).
    ///
    /// A station not known rings the local chime.
    static func arrivalCue(for arrived: [ArrivedTrain], watched: Set<TrainID>, speed: GameSpeed, in world: GameWorld) -> SoundCue? {
        guard !arrived.isEmpty else { return nil }
        guard let seen = arrived.first(where: { watched.contains($0.train) }) else { return .arrival(watched: false) }
        let chime = seen.station.map { StationChime.of($0, in: world) } ?? .local
        return .arrival(watched: true, chime: chime, motif: speed.tenthsPerTick >= GameSpeed.normal.tenthsPerTick)
    }

    /// The file the app plays for the cue, in its bundle's `Audio`
    /// resources (made by `tools/audio/make_game_audio.py`, listed in
    /// `tools/audio/manifest.json`).
    public var resource: (name: String, extension: String) {
        switch self {
        case .arrival(_, let chime, true): ("chime-\(chime.rawValue)-motif", "wav")
        case .arrival(_, .local, false): ("station-chime", "wav")
        case .arrival(_, let chime, false): ("chime-\(chime.rawValue)", "wav")
        case .track: ("rail-joint", "wav")
        case .transition: ("whoosh", "wav")
        case .built: ("build-done", "wav")
        case .income: ("coins", "wav")
        case .refused: ("refused", "wav")
        case .warning: ("warning", "wav")
        // Decision 675: Kenney's short jingle (`tools/audio/kenney/SOURCE.md`).
        case .goalMet: ("kenney-jingle-goal", "wav")
        case .lineAcquired: ("line-acquired", "wav")
        case .ticketIssued: ("ticket-issued", "wav")
        case .horn(let horn): horn.resource
        case .newTrain: ("new-train", "wav")
        case .lineOpened: ("line-opened", "wav")
        case .uiTap: ("kenney-ui-tap", "wav")
        case .uiToggle: ("kenney-ui-toggle", "wav")
        case .uiConfirm: ("kenney-ui-confirm", "wav")
        case .uiCancel: ("kenney-ui-cancel", "wav")
        case .uiOpen: ("kenney-ui-open", "wav")
        // Decision 853: played once on the sampled piano, AAC as the
        // music's tunes played once are.
        case .departure(let melody): ("departure-\(melody.rawValue)", "m4a")
        // Decision 883: made on the device; this file plays only when the
        // samples cannot be read.
        case .playerDeparture: ("departure-a", "m4a")
        // Decision 1180: cab / trackside cues synthesized to third-octave spectra.
        case .notchClick: ("notch-click", "wav")
        case .airBrake: ("air-brake", "wav")
        case .brakeRelease: ("brake-release", "wav")
        case .passingTrain: ("passing-wind", "wav")
        case .doorLock: ("door-lock", "wav")
        // Decision 1195: synthesized 1-bar chime on device; falls back to
        // local station chime only if piano samples cannot be read.
        case .cabChime: ("station-chime", "wav")
        // Decision 1243 (PR-A2): 3D rail event SFX.
        case .tunnelEntry: ("rail-tunnel-entry", "m4a")
        case .levelCrossingBell: ("rail-crossing-bell", "m4a")
        case .curveSqueal(let inCab, let variant):
            if inCab {
                ("rail-squeal-int-0\(((variant % 2) + 2) % 2 + 1)", "m4a")
            } else {
                ("rail-squeal-ext-0\(((variant % 3) + 3) % 3 + 1)", "m4a")
            }
        case .turnoutCross(let variant):
            ("rail-turnout-0\(((variant % 2) + 2) % 2 + 1)", "m4a")
        case .compressor: ("rail-compressor", "m4a")
        case .airPurge: ("rail-air-purge", "m4a")
        case .stopSettle: ("rail-stop-settle", "m4a")
        // Decision 1652: demolition and heavy engineering works SFX.
        case .demolished: ("works-demolish", "wav")
        case .dismantled: ("works-dismantle", "wav")
        case .heavyWorks: ("works-heavy-place", "wav")
        }
    }

    /// Decision 1180: the `watched` trains whose doors locked to begin leaving
    /// a stop in this step, at 60× or slower.
    static func doorLocks(from before: GameWorld, to after: GameWorld, watched: Set<TrainID>) -> [TrainID] {
        guard !watched.isEmpty,
              !after.clock.isPaused,
              after.clock.speed.tenthsPerTick <= DepartureMelody.upTo.tenthsPerTick
        else { return [] }
        return watched.sorted().filter { id in
            guard let earlier = before.train(id: id),
                  let now = after.train(id: id),
                  case .waitingAtStop = earlier.execution,
                  case .travellingToStop = now.execution
            else { return false }
            return true
        }
    }
}

/// Decision 1243 (PR-A2): detects 3D followed-train rail events (tunnel entry,
/// level crossing bell, tight-curve flange squeal, turnout crossing, stop settle,
/// brake air purge, and low-probability waiting compressor) purely in presentation
/// with per-event cooldowns and edge triggers. Never mutates or reads `GameCore` state.
public struct RailEventDetector: Sendable {
    public static let maxSpeed: GameSpeed = .x60
    public static let curveSquealMaxLimitKMH: Int64 = 75
    public static let curveSquealMinSpeedKMH: Double = 12.0
    public static let curveSquealMaxSpeedKMH: Double = 95.0
    public static let curveSquealCooldownSeconds: Double = 10.0
    public static let tunnelEntryCooldownSeconds: Double = 2.5
    public static let crossingCooldownSeconds: Double = 12.0
    public static let crossingReachMetres: Double = 90.0
    public static let turnoutCooldownSeconds: Double = 1.2
    public static let turnoutMinSpeedKMH: Double = 10.0
    public static let compressorIntervalSeconds: Double = 32.0
    public static let compressorMinDwellSeconds: Double = 2.5
    public static let compressorCheckIntervalSeconds: Double = 2.0
    public static let compressorProbability = 0.18
    public static let airPurgeDelaySeconds: Double = 0.7
    public static let stopSettleCooldownSeconds: Double = 3.0

    public struct ManualState: Sendable {
        public let track: ManualDriveTrack
        public let distance: Double
        public let speedKMH: Double
        public let phase: ManualDrive.Reading.Phase
        public let limits: [ManualDrive.Limit]

        public init(
            track: ManualDriveTrack,
            distance: Double,
            speedKMH: Double,
            phase: ManualDrive.Reading.Phase,
            limits: [ManualDrive.Limit] = []
        ) {
            self.track = track
            self.distance = distance
            self.speedKMH = speedKMH
            self.phase = phase
            self.limits = limits
        }
    }

    private var lastTrainID: TrainID?
    private var lastTraversal: TrackTraversal?
    private var lastManualDistance: Double?
    private var wasInTunnel = false
    private var wasOnTightCurve = false
    private var wasNearCrossing = false
    private var wasMovingFastEnoughToSettle = false
    private var dwellStartedAt: Double?
    private var lastCompressorCheckAt: Double?
    private var pendingAirPurgeAt: Double?

    private var lastTunnelAt: Double?
    private var lastSquealAt: Double?
    private var lastCrossingAt: Double?
    private var lastTurnoutAt: Double?
    private var lastStopSettleAt: Double?
    private var lastCompressorAt: Double?

    private var squealVariant = 0
    private var turnoutVariant = 0
    private var cachedCrossingPoints: (frame: RealWorldFrame, points: [(x: Int64, y: Int64)])?

    public init() {}

    public mutating func reset() {
        lastTrainID = nil
        lastTraversal = nil
        lastManualDistance = nil
        wasInTunnel = false
        wasOnTightCurve = false
        wasNearCrossing = false
        wasMovingFastEnoughToSettle = false
        dwellStartedAt = nil
        lastCompressorCheckAt = nil
        pendingAirPurgeAt = nil
    }

    public mutating func step(
        world: GameWorld,
        followedTrainID: TrainID?,
        isMap3DOpen: Bool,
        inCab: Bool,
        manual: ManualState? = nil,
        at time: Double,
        compressorRoll: () -> Double = { Double.random(in: 0..<1) }
    ) -> [SoundCue] {
        guard isMap3DOpen,
              !world.clock.isPaused,
              world.clock.speed.tenthsPerTick <= Self.maxSpeed.tenthsPerTick,
              let trainID = followedTrainID,
              let train = world.train(id: trainID)
        else {
            reset()
            return []
        }

        let speedKMH = manual?.speedKMH ?? world.trainSpeedKMH(of: trainID)
        let isWaitingAtStop: Bool = if let manual {
            manual.phase == .over || (manual.phase == .waiting && speedKMH < 0.5)
        } else if case .waitingAtStop = train.execution {
            true
        } else {
            false
        }

        let headCoord: WorldCoordinate?
        let inTunnel: Bool
        let isOnGroundSurface: Bool
        let onPlatform: Bool
        let onTightCurve: Bool
        let currentTraversal: TrackTraversal?
        let crossedTurnout: Bool

        if let manual {
            let alongUnits = manual.track.along(metres: manual.distance)
            headCoord = manual.track.coordinate(at: alongUnits)
            inTunnel = manual.track.isInTunnel(at: manual.distance)
            isOnGroundSurface = manual.track.isOnSurface(at: manual.distance)
            onPlatform = false
            onTightCurve = manual.limits.contains {
                $0.start <= manual.distance && manual.distance < $0.end && ($0.speed * 3.6) <= Double(Self.curveSquealMaxLimitKMH)
            }
            currentTraversal = nil
            crossedTurnout = lastManualDistance.map { manual.track.crossedTurnout(from: $0, to: manual.distance) } ?? false
            lastManualDistance = manual.distance
        } else if let position = train.position, case .onEdge(let traversal, let offset) = position {
            headCoord = world.location(of: position)?.position
            currentTraversal = traversal
            if let edge = world.network.edge(traversal.edge) {
                let along = traversal.direction == .forward ? offset : edge.length - offset
                let spans = edge.sectionSpans
                let span = spans.first { $0.start <= along && along < $0.end } ?? spans.last
                inTunnel = span?.kind == .tunnel
                isOnGroundSurface = span?.kind.structure == .surface
                onPlatform = world.network.platforms(on: edge.id).contains { $0.start <= along && along <= $0.end }
                onTightCurve = edge.speedLimits.contains {
                    $0.start <= along && along < $0.end && $0.speed <= Self.curveSquealMaxLimitKMH
                }
            } else {
                inTunnel = false
                isOnGroundSurface = false
                onPlatform = false
                onTightCurve = false
            }
            if let prev = lastTraversal, prev.edge != traversal.edge, let prevEdge = world.network.edge(prev.edge) {
                let nodeID = prevEdge.end(of: prev.direction)
                if let node = world.network.node(nodeID) {
                    crossedTurnout = node.ends.count >= 3 || node.ends.contains(where: { $0.exits.count >= 2 })
                } else {
                    crossedTurnout = false
                }
            } else {
                crossedTurnout = false
            }
            lastManualDistance = nil
        } else {
            reset()
            return []
        }

        let canRingCrossing = !train.performance.isHighSpeed && train.type?.family != .metro
        let nearCrossing: Bool = if canRingCrossing, isOnGroundSurface, !inTunnel, !onPlatform, let headCoord {
            isNearCrossing(at: headCoord.plan, in: world)
        } else {
            false
        }

        // First observation of this followed train: establish baseline without firing.
        if lastTrainID != trainID {
            reset()
            lastTrainID = trainID
            lastTraversal = currentTraversal
            lastManualDistance = manual?.distance
            wasInTunnel = inTunnel
            wasOnTightCurve = onTightCurve
            wasNearCrossing = nearCrossing
            wasMovingFastEnoughToSettle = speedKMH >= 3.0
            return []
        }

        var cues: [SoundCue] = []

        if !wasInTunnel, inTunnel, cooldownClear(lastTunnelAt, Self.tunnelEntryCooldownSeconds, time) {
            lastTunnelAt = time
            cues.append(.tunnelEntry)
        }

        if crossedTurnout, speedKMH >= Self.turnoutMinSpeedKMH, cooldownClear(lastTurnoutAt, Self.turnoutCooldownSeconds, time) {
            lastTurnoutAt = time
            cues.append(.turnoutCross(variant: turnoutVariant))
            turnoutVariant &+= 1
        }

        if onTightCurve, !wasOnTightCurve,
           (Self.curveSquealMinSpeedKMH...Self.curveSquealMaxSpeedKMH).contains(speedKMH),
           cooldownClear(lastSquealAt, Self.curveSquealCooldownSeconds, time) {
            lastSquealAt = time
            cues.append(.curveSqueal(inCab: inCab, variant: squealVariant))
            squealVariant &+= 1
        }

        if nearCrossing, !wasNearCrossing, speedKMH >= 5.0,
           cooldownClear(lastCrossingAt, Self.crossingCooldownSeconds, time) {
            lastCrossingAt = time
            cues.append(.levelCrossingBell)
        }

        if speedKMH >= 3.0 {
            wasMovingFastEnoughToSettle = true
        }
        let stoppedNow = isWaitingAtStop || speedKMH < 0.5
        if wasMovingFastEnoughToSettle, stoppedNow, cooldownClear(lastStopSettleAt, Self.stopSettleCooldownSeconds, time) {
            wasMovingFastEnoughToSettle = false
            lastStopSettleAt = time
            pendingAirPurgeAt = time + Self.airPurgeDelaySeconds
            cues.append(.stopSettle)
        }
        if let purgeAt = pendingAirPurgeAt {
            if !stoppedNow {
                pendingAirPurgeAt = nil
            } else if time >= purgeAt {
                pendingAirPurgeAt = nil
                cues.append(.airPurge)
            }
        }

        if isWaitingAtStop, speedKMH < 0.5 {
            let started = dwellStartedAt ?? time
            dwellStartedAt = started
            if time - started >= Self.compressorMinDwellSeconds,
               cooldownClear(lastCompressorAt, Self.compressorIntervalSeconds, time),
               cooldownClear(lastCompressorCheckAt, Self.compressorCheckIntervalSeconds, time) {
                lastCompressorCheckAt = time
                if compressorRoll() <= Self.compressorProbability {
                    lastCompressorAt = time
                    cues.append(.compressor)
                }
            }
        } else {
            dwellStartedAt = nil
            lastCompressorCheckAt = nil
        }

        lastTraversal = currentTraversal
        wasInTunnel = inTunnel
        wasOnTightCurve = onTightCurve
        wasNearCrossing = nearCrossing
        return cues
    }

    private func cooldownClear(_ last: Double?, _ cooldown: Double, _ now: Double) -> Bool {
        guard let last else { return true }
        return now - last >= cooldown
    }

    private mutating func isNearCrossing(at point: PlanPoint, in world: GameWorld) -> Bool {
        if let frame = RealWorldFrame(world: world) {
            let anchorLat = Double(frame.anchor.latitude) / 10_000_000.0
            let anchorLon = Double(frame.anchor.longitude) / 10_000_000.0
            if (21.0...26.0).contains(anchorLat) && (119.0...123.0).contains(anchorLon) {
                let points = officialCrossingPoints(for: frame)
                let reach = Int64(Self.crossingReachMetres) * WorldCoordinate.unitsPerMetre
                let r2 = reach * reach
                for cp in points {
                    let dx = cp.x - point.x, dy = cp.y - point.y
                    if dx * dx + dy * dy <= r2 {
                        return true
                    }
                }
            }
        }
        // Decision 1976: Hong Kong's railways have no level crossings
        // (decisions 1936 and 1960), so a road there goes over or under.
        guard Map3DStreetRegion(world: world).hasRailwayCrossings else { return false }
        if let roads = world.roads {
            let len = Land.cellLength
            let row = Int(point.y >= 0 ? point.y / len : (point.y - len + 1) / len)
            let col = Int(point.x >= 0 ? point.x / len : (point.x - len + 1) / len)
            if roads.hasRoad(row: row, column: col) {
                return true
            }
        }
        return false
    }

    private mutating func officialCrossingPoints(for frame: RealWorldFrame) -> [(x: Int64, y: Int64)] {
        if let cached = cachedCrossingPoints, cached.frame == frame {
            return cached.points
        }
        let points = TraOfficialCrossings.all.map { entry -> (x: Int64, y: Int64) in
            let p = frame.worldPosition(latitude: entry.latitude, longitude: entry.longitude)
            return (Int64(p.x.rounded()), Int64(p.y.rounded()))
        }
        cachedCrossingPoints = (frame, points)
        return points
    }
}
