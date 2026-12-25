// Decision 1479 (MULTI-REGION-PHASE-B-ENGINE): the steps by which the map
// round a train the player is riding or driving changes from one region's
// to the next while the train is in a long tunnel, whose walls hide it
// (``BorderPortalSpec/tunnelSectionID``, decision 1245).
//
// Two regions' scenery never fits in memory together on a phone, so the
// order is fixed: the old region's is let go, that is confirmed, and only
// then is the new region's loaded. The state refuses any other order. A
// slow device is not hurried: the train goes on through the tunnel at the
// speed it came in at for as long as loading takes, the extra seconds are
// counted, and the player's camera and cab stay on the train throughout.
//
// A pure value: the presentation layer tells it what happened and when (a
// count of seconds that never goes back, which it supplies; nothing here
// reads a clock) and asks it what may happen next. No rule of ``GameWorld``
// reads it and no save holds it (`docs/decisions/1479.md`).

/// Where the change of map round a followed train has got to
/// (decision 1479).
public struct SeamlessTunnelTransitionState: Hashable, Sendable {
    // MARK: - Values

    /// A step of the change.
    public enum Phase: String, CaseIterable, Codable, Hashable, Sendable {
        /// No change under way.
        case idle
        /// The train nears the tunnel; the next region's figures (not its
        /// scenery) are being read.
        case preloading
        /// In the tunnel; the old region's scenery is being let go.
        case insideTunnelReleasingOld
        /// In the tunnel, the old region's scenery gone; the next
        /// region's is being loaded.
        case insideTunnelLoadingTarget
        /// The next region's scenery is in; the train runs out of the
        /// tunnel into it.
        case exitingTunnel
        /// The train is out, on the next region's map.
        case completed
        /// The change was given up.
        case aborted
    }

    /// Why a change was given up.
    public enum AbortReason: String, CaseIterable, Codable, Hashable, Sendable {
        /// The player let the train go.
        case playerStoppedFollowing
        /// The next region could not be entered after all.
        case targetRegionUnavailable
        /// The next region's scenery could not be loaded.
        case loadFailed
        /// The device ran short of memory.
        case memoryPressure
    }

    /// Why the state refused a step. Nothing changes when it does.
    public enum Refusal: Error, Hashable, Sendable {
        /// The step does not follow the step the change is at.
        case illegalTransition(from: Phase)
        /// The old region's scenery has not been confirmed gone: the next
        /// region's may not be loaded beside it.
        case oldRegionStillResident
        /// The next region's scenery has not been confirmed in.
        case targetRegionNotLoaded
        /// The handover does not cross the portal named.
        case handoverDoesNotCrossPortal
        /// The player is neither riding nor driving the train, so no map
        /// needs changing round it.
        case notFollowed
        /// The train is driven faster than the portal's handover speed.
        case overPortalSpeed(limitKmh: Int64)
        /// The camera or the cab on the far side is not as it was handed
        /// over.
        case followStateChanged
        /// A time before second 0, or before the last one told.
        case timeWentBackwards
    }

    /// How the player is on the train: the camera's token, which way the
    /// train runs, and, when the player drives it, its speed and its power
    /// and brake notches. Carried through the tunnel unchanged.
    public struct FollowState: Hashable, Sendable {
        /// Set while the player's camera follows the train.
        public let cameraFollowToken: String?
        public let direction: PortalHandover.Direction
        /// Its speed while the player drives it, in km/h: `0...`
        /// ``LimitedRunningCurve/maximumSpeed``. The speed it holds
        /// through the tunnel.
        public let speedKmh: Int64?
        /// Its power notch while the player drives it, `0` or more.
        public let manualDriveThrottle: Int?
        /// Its brake step while the player drives it, `0` or more; never
        /// with power on.
        public let brakeStep: Int?

        /// The state, or `nil` when out of shape as a handover's would be
        /// (``PortalHandover``): an empty token, a notch or a speed below
        /// zero, power and brake together, or a speed over the game's.
        public init?(
            cameraFollowToken: String?, direction: PortalHandover.Direction, speedKmh: Int64? = nil, manualDriveThrottle: Int? = nil,
            brakeStep: Int? = nil
        ) {
            guard cameraFollowToken.map({ !$0.isEmpty }) ?? true,
                  (manualDriveThrottle ?? 0) >= 0, (brakeStep ?? 0) >= 0, !((manualDriveThrottle ?? 0) > 0 && (brakeStep ?? 0) > 0),
                  speedKmh.map({ (0...LimitedRunningCurve.maximumSpeed).contains($0) }) ?? true
            else { return nil }
            self.cameraFollowToken = cameraFollowToken
            self.direction = direction
            self.speedKmh = speedKmh
            self.manualDriveThrottle = manualDriveThrottle
            self.brakeStep = brakeStep
        }

        /// How the player is on the train of `handover`.
        public init(_ handover: PortalHandover) {
            cameraFollowToken = handover.cameraFollowToken
            direction = handover.direction
            speedKmh = handover.speedKmh
            manualDriveThrottle = handover.manualDriveThrottle
            brakeStep = handover.brakeStep
        }

        /// Whether the player is riding or driving the train at all.
        public var isFollowed: Bool {
            cameraFollowToken != nil || manualDriveThrottle != nil || brakeStep != nil || speedKmh != nil
        }
    }

    /// The crossing a change is for.
    public struct Crossing: Hashable, Sendable {
        /// The portal (``BorderPortalSpec/id``).
        public let portalID: String
        /// The region whose scenery is let go, and the one whose is
        /// loaded.
        public let fromRegion: RegionID
        public let toRegion: RegionID
        public let trainNumber: String
        public let follow: FollowState

        /// The crossing, or `nil` for an empty name or one region on both
        /// sides.
        public init?(portalID: String, fromRegion: RegionID, toRegion: RegionID, trainNumber: String, follow: FollowState) {
            guard !portalID.isEmpty, fromRegion != toRegion, !trainNumber.isEmpty else { return nil }
            self.portalID = portalID
            self.fromRegion = fromRegion
            self.toRegion = toRegion
            self.trainNumber = trainNumber
            self.follow = follow
        }
    }

    /// How long the two steps in the tunnel are expected to take, and how
    /// much longer than that is worth telling the player about.
    public struct Budget: Hashable, Sendable {
        /// Seconds letting the old region's scenery go is expected to
        /// take, `0` or more.
        public let releaseSeconds: Int64
        /// Seconds loading the next region's scenery is expected to take,
        /// `0` or more.
        public let loadSeconds: Int64
        /// Extra seconds in the tunnel beyond which
        /// ``SeamlessTunnelTransitionState/isPastHardLimit`` is set, `0`
        /// or more.
        public let hardLimitSeconds: Int64

        /// Two seconds to let go, eight to load, and a minute over before
        /// the player is told.
        public static let standard = Budget(unchecked: 2, 8, 60)

        /// The budget, or `nil` when a time is below zero.
        public init?(releaseSeconds: Int64, loadSeconds: Int64, hardLimitSeconds: Int64) {
            guard releaseSeconds >= 0, loadSeconds >= 0, hardLimitSeconds >= 0 else { return nil }
            self.init(unchecked: releaseSeconds, loadSeconds, hardLimitSeconds)
        }

        private init(unchecked release: Int64, _ load: Int64, _ hardLimit: Int64) {
            releaseSeconds = release
            loadSeconds = load
            hardLimitSeconds = hardLimit
        }
    }

    // MARK: - State

    public private(set) var phase: Phase
    /// The crossing the change is for; `nil` only while ``Phase/idle``.
    public private(set) var crossing: Crossing?
    public private(set) var budget: Budget
    /// Whether the old region's scenery has been confirmed gone. The next
    /// region's is never loading or in while this is `false`.
    public private(set) var oldRegionReleased: Bool
    /// Whether the next region's scenery has been confirmed in.
    public private(set) var targetRegionLoaded: Bool
    /// When the step it is at began, and the last time it was told, in
    /// the caller's seconds, `0` or later, never going back.
    public private(set) var phaseEnteredAtSeconds: Int64
    public private(set) var lastObservedSeconds: Int64
    /// The extra seconds in the tunnel of the steps already left.
    public private(set) var settledExtensionSeconds: Int64
    /// Why and at which step the change was given up; set only while
    /// ``Phase/aborted``.
    public private(set) var abortReason: AbortReason?
    public private(set) var abortedFrom: Phase?

    /// No change under way.
    public init(budget: Budget = .standard) {
        phase = .idle
        crossing = nil
        self.budget = budget
        oldRegionReleased = false
        targetRegionLoaded = false
        phaseEnteredAtSeconds = 0
        lastObservedSeconds = 0
        settledExtensionSeconds = 0
        abortReason = nil
        abortedFrom = nil
    }

    // MARK: - Questions

    /// Whether the change has ended, done or given up.
    public var isTerminal: Bool {
        phase == .completed || phase == .aborted
    }

    /// Whether the next region's scenery may be loaded now: only at
    /// ``Phase/insideTunnelLoadingTarget``, which is reached only after
    /// the old region's is confirmed gone.
    public var mayLoadTargetRegion: Bool {
        phase == .insideTunnelLoadingTarget && oldRegionReleased
    }

    /// The regions whose scenery is in memory or coming in: never more
    /// than one. Empty while idle (the state does not know which map the
    /// player is on then) and in the moment between the old region's
    /// going and the next one's coming.
    public var residentRegions: [RegionID] {
        guard let crossing else { return [] }
        switch phase {
        case .idle: return []
        case .preloading: return [crossing.fromRegion]
        case .insideTunnelReleasingOld: return oldRegionReleased ? [] : [crossing.fromRegion]
        case .insideTunnelLoadingTarget, .exitingTunnel, .completed: return [crossing.toRegion]
        case .aborted:
            guard oldRegionReleased else { return [crossing.fromRegion] }
            return targetRegionLoaded || abortedFrom == .insideTunnelLoadingTarget ? [crossing.toRegion] : []
        }
    }

    /// The speed the train holds through the tunnel, in km/h: the speed
    /// it was handed over at, `nil` when the player only rides.
    public var cruiseSpeedKmh: Int64? {
        crossing?.follow.speedKmh
    }

    /// The seconds the train has run on through the tunnel beyond what
    /// letting go and loading were expected to take, as of the last time
    /// told: `0` on a device that keeps up.
    public var extendedCruiseSeconds: Int64 {
        extended(by: overrun(atSecond: lastObservedSeconds))
    }

    /// Whether the tunnel has had to be made longer at all.
    public var isCruiseExtended: Bool {
        extendedCruiseSeconds > 0
    }

    /// Whether the extra seconds have passed the budget's limit. The
    /// state does nothing about it by itself: the train cruises on and
    /// the player stays on it; whoever drives the state may tell the
    /// player, or give the change up (``abort(_:atSecond:)``).
    public var isPastHardLimit: Bool {
        extendedCruiseSeconds > budget.hardLimitSeconds
    }

    // MARK: - Steps

    /// Starts a change for the followed train of `handover` through
    /// `portal`: ``Phase/idle`` → ``Phase/preloading``.
    ///
    /// Refused unless the handover crosses the portal, the player is
    /// riding or driving the train, and it is driven no faster than the
    /// portal's handover speed. (Whether the next region may be entered
    /// at all is ``MultiRegionPortalHandoverEngine``'s to say: only a
    /// handover it forwarded starts a change.)
    public mutating func begin(_ handover: PortalHandover, through portal: BorderPortalSpec, atSecond second: Int64) throws {
        guard phase == .idle else { throw Refusal.illegalTransition(from: phase) }
        // The last time told is 0 or later, and may have been told while
        // idle (decision 2183).
        guard second >= lastObservedSeconds else { throw Refusal.timeWentBackwards }
        guard handover.crosses(portal) else { throw Refusal.handoverDoesNotCrossPortal }
        guard handover.isFollowed else { throw Refusal.notFollowed }
        if let speed = handover.speedKmh, speed > portal.handoverSpeedLimitKmh {
            throw Refusal.overPortalSpeed(limitKmh: portal.handoverSpeedLimitKmh)
        }
        guard let crossing = Crossing(
            portalID: handover.portalID, fromRegion: handover.fromRegion, toRegion: handover.toRegion,
            trainNumber: handover.trainNumber, follow: FollowState(handover)
        ) else { throw Refusal.handoverDoesNotCrossPortal }
        self.crossing = crossing
        oldRegionReleased = false
        targetRegionLoaded = false
        settledExtensionSeconds = 0
        abortReason = nil
        abortedFrom = nil
        phase = .preloading
        phaseEnteredAtSeconds = second
        lastObservedSeconds = second
    }

    /// The train is in the tunnel and the old region's scenery starts to
    /// go: ``Phase/preloading`` → ``Phase/insideTunnelReleasingOld``.
    public mutating func enterTunnel(atSecond second: Int64) throws {
        try require(.preloading, atSecond: second)
        enter(.insideTunnelReleasingOld, atSecond: second)
    }

    /// The old region's scenery is gone, all of it. Only while
    /// ``Phase/insideTunnelReleasingOld``.
    public mutating func confirmOldRegionReleased(atSecond second: Int64) throws {
        try require(.insideTunnelReleasingOld, atSecond: second)
        oldRegionReleased = true
        lastObservedSeconds = second
    }

    /// The next region's scenery starts to load:
    /// ``Phase/insideTunnelReleasingOld`` → ``Phase/insideTunnelLoadingTarget``.
    ///
    /// Refused with ``Refusal/oldRegionStillResident`` until
    /// ``confirmOldRegionReleased(atSecond:)`` has been told: the two
    /// regions' scenery is never in memory together.
    public mutating func beginLoadingTarget(atSecond second: Int64) throws {
        try require(.insideTunnelReleasingOld, atSecond: second)
        guard oldRegionReleased else { throw Refusal.oldRegionStillResident }
        enter(.insideTunnelLoadingTarget, atSecond: second)
    }

    /// The next region's scenery is in, all of it. Only while
    /// ``Phase/insideTunnelLoadingTarget``.
    public mutating func confirmTargetRegionLoaded(atSecond second: Int64) throws {
        try require(.insideTunnelLoadingTarget, atSecond: second)
        guard oldRegionReleased else { throw Refusal.oldRegionStillResident }
        targetRegionLoaded = true
        lastObservedSeconds = second
    }

    /// The train runs out of the tunnel: ``Phase/insideTunnelLoadingTarget``
    /// → ``Phase/exitingTunnel``. Refused with
    /// ``Refusal/targetRegionNotLoaded`` until
    /// ``confirmTargetRegionLoaded(atSecond:)`` has been told.
    public mutating func beginExit(atSecond second: Int64) throws {
        try require(.insideTunnelLoadingTarget, atSecond: second)
        guard targetRegionLoaded else { throw Refusal.targetRegionNotLoaded }
        enter(.exitingTunnel, atSecond: second)
    }

    /// The train is out on the next region's map with the player on it as
    /// `arriving`: ``Phase/exitingTunnel`` → ``Phase/completed``. Refused
    /// with ``Refusal/followStateChanged`` unless `arriving` is exactly
    /// what was handed over: the same camera token, way, speed and
    /// notches.
    public mutating func complete(arriving: FollowState, atSecond second: Int64) throws {
        try require(.exitingTunnel, atSecond: second)
        guard oldRegionReleased else { throw Refusal.oldRegionStillResident }
        guard targetRegionLoaded else { throw Refusal.targetRegionNotLoaded }
        guard arriving == crossing?.follow else { throw Refusal.followStateChanged }
        enter(.completed, atSecond: second)
    }

    /// Tells the state the time and nothing else, so the extra seconds in
    /// the tunnel are counted while a slow device loads. It never changes
    /// the step and never takes the player off the train.
    public mutating func observe(atSecond second: Int64) throws {
        guard second >= lastObservedSeconds else { throw Refusal.timeWentBackwards }
        lastObservedSeconds = second
    }

    /// Gives the change up, from any step between ``Phase/preloading``
    /// and ``Phase/exitingTunnel``: → ``Phase/aborted``.
    /// ``residentRegions`` then says which region's scenery, if any, is
    /// still there to go back to.
    public mutating func abort(_ reason: AbortReason, atSecond second: Int64) throws {
        guard phase != .idle, !isTerminal else { throw Refusal.illegalTransition(from: phase) }
        guard second >= lastObservedSeconds else { throw Refusal.timeWentBackwards }
        let from = phase
        enter(.aborted, atSecond: second)
        abortReason = reason
        abortedFrom = from
    }

    /// Back to ``Phase/idle`` after a change has ended, keeping the
    /// budget.
    public mutating func reset() throws {
        guard isTerminal else { throw Refusal.illegalTransition(from: phase) }
        self = SeamlessTunnelTransitionState(budget: budget)
    }

    // MARK: - Private

    private func require(_ expected: Phase, atSecond second: Int64) throws {
        guard phase == expected else { throw Refusal.illegalTransition(from: phase) }
        guard second >= lastObservedSeconds else { throw Refusal.timeWentBackwards }
    }

    private mutating func enter(_ next: Phase, atSecond second: Int64) {
        settledExtensionSeconds = extended(by: overrun(atSecond: second))
        phase = next
        phaseEnteredAtSeconds = second
        lastObservedSeconds = second
    }

    /// The extra seconds of the steps already left and `seconds` more, held
    /// at the most an `Int64` holds: a decoded state may hold nearly that
    /// many (decision 2183).
    private func extended(by seconds: Int64) -> Int64 {
        let (sum, overflow) = settledExtensionSeconds.addingReportingOverflow(seconds)
        return overflow ? .max : sum
    }

    /// The seconds the step it is at has run over what it was expected to
    /// take by `second`; nothing outside the tunnel's two steps.
    private func overrun(atSecond second: Int64) -> Int64 {
        let expected: Int64
        switch phase {
        case .insideTunnelReleasingOld: expected = budget.releaseSeconds
        case .insideTunnelLoadingTarget: expected = budget.loadSeconds
        case .idle, .preloading, .exitingTunnel, .completed, .aborted: return 0
        }
        // Times are 0 or later and the budget 0 or more, so neither
        // difference can pass the ends of an `Int64`.
        return max(0, second - phaseEnteredAtSeconds - expected)
    }

    /// Whether the parts agree with the step: what a decoded state must
    /// pass, and what every step above keeps.
    private var isConsistent: Bool {
        guard phaseEnteredAtSeconds >= 0, lastObservedSeconds >= phaseEnteredAtSeconds, settledExtensionSeconds >= 0,
              oldRegionReleased || !targetRegionLoaded,
              (phase == .aborted) == (abortReason != nil), (phase == .aborted) == (abortedFrom != nil),
              (phase == .idle) == (crossing == nil)
        else { return false }
        switch phase {
        case .idle: return !oldRegionReleased && !targetRegionLoaded && settledExtensionSeconds == 0
        case .preloading: return !oldRegionReleased && !targetRegionLoaded && settledExtensionSeconds == 0
        case .insideTunnelReleasingOld: return !targetRegionLoaded
        case .insideTunnelLoadingTarget: return oldRegionReleased
        case .exitingTunnel, .completed: return oldRegionReleased && targetRegionLoaded
        case .aborted:
            switch abortedFrom {
            case .preloading?: return !oldRegionReleased
            case .insideTunnelReleasingOld?: return !targetRegionLoaded
            case .insideTunnelLoadingTarget?: return oldRegionReleased
            case .exitingTunnel?: return oldRegionReleased && targetRegionLoaded
            case .idle?, .completed?, .aborted?, nil: return false
            }
        }
    }
}

// MARK: - Coding

extension SeamlessTunnelTransitionState.FollowState: Codable {
    private enum CodingKeys: String, CodingKey {
        case cameraFollowToken, direction, speedKmh, manualDriveThrottle, brakeStep
    }

    /// Decodes how the player is on the train, refusing what a handover
    /// would refuse.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let state = Self(
            cameraFollowToken: try container.decodeIfPresent(String.self, forKey: .cameraFollowToken),
            direction: try container.decode(PortalHandover.Direction.self, forKey: .direction),
            speedKmh: try container.decodeIfPresent(Int64.self, forKey: .speedKmh),
            manualDriveThrottle: try container.decodeIfPresent(Int.self, forKey: .manualDriveThrottle),
            brakeStep: try container.decodeIfPresent(Int.self, forKey: .brakeStep)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .direction, in: container,
                debugDescription: "A followed train's camera token is not empty and its cab is within the game's limits, never power and brake together."
            )
        }
        self = state
    }
}

extension SeamlessTunnelTransitionState.Crossing: Codable {
    private enum CodingKeys: String, CodingKey {
        case portalID, fromRegion, toRegion, trainNumber, follow
    }

    /// Decodes a crossing, refusing an empty name or one region on both
    /// sides.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let crossing = Self(
            portalID: try container.decode(String.self, forKey: .portalID),
            fromRegion: try container.decode(RegionID.self, forKey: .fromRegion),
            toRegion: try container.decode(RegionID.self, forKey: .toRegion),
            trainNumber: try container.decode(String.self, forKey: .trainNumber),
            follow: try container.decode(SeamlessTunnelTransitionState.FollowState.self, forKey: .follow)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .portalID, in: container, debugDescription: "A crossing names its portal, its train and two regions."
            )
        }
        self = crossing
    }
}

extension SeamlessTunnelTransitionState.Budget: Codable {
    private enum CodingKeys: String, CodingKey {
        case releaseSeconds, loadSeconds, hardLimitSeconds
    }

    /// Decodes a budget, refusing a time below zero.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let budget = Self(
            releaseSeconds: try container.decode(Int64.self, forKey: .releaseSeconds),
            loadSeconds: try container.decode(Int64.self, forKey: .loadSeconds),
            hardLimitSeconds: try container.decode(Int64.self, forKey: .hardLimitSeconds)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .releaseSeconds, in: container, debugDescription: "A budget's times are 0 or more."
            )
        }
        self = budget
    }
}

extension SeamlessTunnelTransitionState: Codable {
    private enum CodingKeys: String, CodingKey {
        case phase, crossing, budget, oldRegionReleased, targetRegionLoaded, phaseEnteredAtSeconds, lastObservedSeconds,
             settledExtensionSeconds, abortReason, abortedFrom
    }

    /// Decodes a state, refusing one whose parts do not agree with its
    /// step: above all one with the next region's scenery loading or in
    /// while the old region's is not confirmed gone.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        phase = try container.decode(Phase.self, forKey: .phase)
        crossing = try container.decodeIfPresent(Crossing.self, forKey: .crossing)
        budget = try container.decodeIfPresent(Budget.self, forKey: .budget) ?? .standard
        oldRegionReleased = try container.decodeIfPresent(Bool.self, forKey: .oldRegionReleased) ?? false
        targetRegionLoaded = try container.decodeIfPresent(Bool.self, forKey: .targetRegionLoaded) ?? false
        phaseEnteredAtSeconds = try container.decodeIfPresent(Int64.self, forKey: .phaseEnteredAtSeconds) ?? 0
        lastObservedSeconds = try container.decodeIfPresent(Int64.self, forKey: .lastObservedSeconds) ?? 0
        settledExtensionSeconds = try container.decodeIfPresent(Int64.self, forKey: .settledExtensionSeconds) ?? 0
        abortReason = try container.decodeIfPresent(AbortReason.self, forKey: .abortReason)
        abortedFrom = try container.decodeIfPresent(Phase.self, forKey: .abortedFrom)
        guard isConsistent else {
            throw DecodingError.dataCorruptedError(
                forKey: .phase, in: container,
                debugDescription: "A tunnel change's parts agree with its step: the next region's scenery is never there before the old region's is gone."
            )
        }
    }
}
