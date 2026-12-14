// Decision 1479 (MULTI-REGION-PHASE-B-ENGINE): trains handed between two
// regions' maps through a portal (``BorderPortalSpec``, ``PortalHandover``,
// decision 1245), both ways:
//
// - a handover is checked against its portal before anything takes it;
// - each crossing is taken once, however often it is handed in;
// - a train bound for a region the player has not opened, or over a
//   through route the company has not bought, is not an error and does not
//   stop the game: it turns back beyond the border in figures, the company
//   is paid for the passengers it carried over, and the train comes back
//   through the same portal.
//
// Pure values and whole numbers. No rule of ``GameWorld`` reads it yet and
// no save holds it (`docs/decisions/1479.md`).

/// The trains waiting to enter each region through its portals, and the
/// crossings already taken (decision 1479).
public struct MultiRegionPortalHandoverEngine: Equatable, Sendable {
    // MARK: - Values

    /// What makes a crossing the same crossing: its portal, its train and
    /// when it crosses.
    public struct CrossingKey: Hashable, Comparable, Codable, Sendable {
        public let portalID: String
        public let trainNumber: String
        public let crossingTimeSeconds: Int64

        public init(portalID: String, trainNumber: String, crossingTimeSeconds: Int64) {
            self.portalID = portalID
            self.trainNumber = trainNumber
            self.crossingTimeSeconds = crossingTimeSeconds
        }

        /// The key of `handover`.
        public init(_ handover: PortalHandover) {
            self.init(portalID: handover.portalID, trainNumber: handover.trainNumber, crossingTimeSeconds: handover.crossingTimeSeconds)
        }

        /// By time, then portal, then train.
        public static func < (lhs: CrossingKey, rhs: CrossingKey) -> Bool {
            if lhs.crossingTimeSeconds != rhs.crossingTimeSeconds { return lhs.crossingTimeSeconds < rhs.crossingTimeSeconds }
            if lhs.portalID != rhs.portalID { return lhs.portalID < rhs.portalID }
            return lhs.trainNumber < rhs.trainNumber
        }
    }

    /// Why a train may not go on into the next region.
    public enum LockReason: String, CaseIterable, Codable, Hashable, Sendable {
        /// The player has not opened the region.
        case regionNotOpen
        /// The company has not bought the through route over the portal.
        case throughRouteNotBought
    }

    /// What the player has opened: the regions, and the portals whose
    /// through routes the company has bought.
    public struct Access: Hashable, Sendable {
        public var openRegions: Set<RegionID>
        /// The portals (``BorderPortalSpec/id``) trains may run through.
        public var throughPortalIDs: Set<String>

        public init(openRegions: Set<RegionID>, throughPortalIDs: Set<String>) {
            self.openRegions = openRegions
            self.throughPortalIDs = throughPortalIDs
        }

        /// The regions a game can be played on today
        /// (``RegionID/isOpenForGameplay``) and no through route.
        public static let gameDefault = Access(openRegions: Set(RegionID.allCases.filter(\.isOpenForGameplay)), throughPortalIDs: [])

        /// Why `handover` may not go on into its region, `nil` when it
        /// may.
        public func lockReason(for handover: PortalHandover) -> LockReason? {
            guard openRegions.contains(handover.toRegion) else { return .regionNotOpen }
            return throughPortalIDs.contains(handover.portalID) ? nil : .throughRouteNotBought
        }
    }

    /// How trains cross one portal: which way is down, which services
    /// run through it, how long a train may be, and what a train turned
    /// back beyond it earns and how long it is away.
    public struct PortalRule: Hashable, Sendable {
        /// The portal (``BorderPortalSpec/id``).
        public let portalID: String
        /// The region a down train (away from its line's origin) runs
        /// into; an up train runs into the other.
        public let downInto: RegionID
        /// The services that run through it (``PortalHandover/serviceTier``),
        /// at least one, none twice.
        public let serviceTiers: [String]
        /// The longest train through it, in cars, `1` or more.
        public let maximumCarCount: Int
        /// What the company is paid for each passenger a train carries
        /// over the border when it turns back beyond it, `0` or more.
        public let externalRevenuePerPassenger: Money
        /// How long a train turned back beyond the border is away, in
        /// seconds, `1` or more.
        public let turnbackSeconds: Int64

        /// The rule, or `nil` for an empty name, no service, a service
        /// unnamed or twice, no cars, a payment below zero or no time
        /// away.
        public init?(
            portalID: String, downInto: RegionID, serviceTiers: [String], maximumCarCount: Int,
            externalRevenuePerPassenger: Money = MultiRegionPortalHandoverEngine.standardExternalRevenuePerPassenger,
            turnbackSeconds: Int64 = MultiRegionPortalHandoverEngine.standardTurnbackSeconds
        ) {
            guard !portalID.isEmpty, !serviceTiers.isEmpty, !serviceTiers.contains(where: \.isEmpty), BorderPortalSpec.isUnique(serviceTiers),
                  maximumCarCount >= 1, externalRevenuePerPassenger >= .zero, turnbackSeconds >= 1
            else { return nil }
            self.portalID = portalID
            self.downInto = downInto
            self.serviceTiers = serviceTiers
            self.maximumCarCount = maximumCarCount
            self.externalRevenuePerPassenger = externalRevenuePerPassenger
            self.turnbackSeconds = turnbackSeconds
        }
    }

    /// Why a handover is not taken.
    public enum Rejection: Error, Hashable, Sendable {
        /// Its portal is not in the catalog.
        case unknownPortal
        /// Its portal does not join its two regions.
        case portalDoesNotJoinRegions
        /// One region on both sides.
        case sameRegionBothSides
        /// Its service does not run through its portal.
        case serviceNotThroughPortal
        /// More cars than the portal's trains have.
        case formationTooLong(maximumCarCount: Int)
        /// A down train into the region up trains run into, or the other
        /// way round.
        case againstPortalDirection
        /// Driven faster than the portal's handover speed.
        case overPortalSpeed(limitKmh: Int64)
        /// It crosses beyond ``maximumCrossingSecond``.
        case timeOutOfRange
        /// It crossed before the time the engine has forgotten up to
        /// (``forgottenBeforeSeconds``): whether it was taken is no longer
        /// known, so it is not taken again.
        case stale
    }

    /// A train that turned back beyond the border, in figures.
    public struct VirtualTurnback: Equatable, Sendable {
        /// The crossing that was turned.
        public let key: CrossingKey
        /// The region it could not go on into, and why.
        public let lockedRegion: RegionID
        public let reason: LockReason
        /// The passengers it carried over the border.
        public let passengers: Int64
        /// The train coming back through the same portal, already waiting
        /// to enter the region it left.
        public let returning: PortalHandover
        /// The camera token the player was following it by, `nil` when
        /// not: the camera stays on this side and lets the train go.
        public let releasedFollowToken: String?
    }

    /// What became of a handover.
    public enum Outcome: Equatable, Sendable {
        /// It waits to enter its region.
        case forwarded(PortalHandover)
        /// Its region is locked: it turned back beyond the border and the
        /// company was paid `externalRevenue` for its passengers.
        case virtualTurnback(externalRevenue: Money, turnback: VirtualTurnback)
        /// The crossing was taken before; nothing changed.
        case duplicate(CrossingKey)
        /// It was out of shape; nothing changed.
        case rejected(Rejection)
    }

    // MARK: - The standard portals

    /// What the company is paid for a passenger carried over a border it
    /// may not run beyond: NT$100, a through-running fee far below a fare,
    /// so that turning back never pays better than opening the region.
    public static let standardExternalRevenuePerPassenger: Money = 10_000
    /// How long a train turned back beyond a border is away: half an
    /// hour.
    public static let standardTurnbackSeconds: Int64 = 1_800
    /// The longest train through a portal that has no rule of its own, in
    /// cars: the Tokaido and Sanyo Shinkansen's sixteen.
    public static let standardMaximumCarCount = 16
    /// The latest a train may cross, far beyond any game, and small
    /// enough that its return fits an `Int64`.
    public static let maximumCrossingSecond: Int64 = Int64.max / 4

    /// The rules of the five portals of Japan (``BorderPortalCatalog/japan``),
    /// in their order.
    ///
    /// Down is away from a line's origin: from Tokyo on the Tokaido and
    /// Hokuriku Shinkansen, from Shin-Osaka on the Sanyo. Nozomi, Hikari
    /// and Kodama run the Tokaido and the Sanyo; Mizuho and Sakura come up
    /// from Kyushu as far as Shin-Osaka, so not through the Tokaido's
    /// portals; Kagayaki, Hakutaka and Tsurugi run the Hokuriku north of
    /// Tsuruga, twelve cars at most.
    public static let standardRules: [PortalRule] = [
        rule("portal-kanmon", downInto: .fukuoka, ["nozomi", "hikari", "kodama", "mizuho", "sakura"], cars: 16),
        rule("portal-sanyo-kansai", downInto: .jpSanyo, ["nozomi", "hikari", "kodama", "mizuho", "sakura"], cars: 16),
        rule("portal-tokaido-central", downInto: .jpKansai, ["nozomi", "hikari", "kodama"], cars: 16),
        rule("portal-tokaido-east", downInto: .jpNagoya, ["nozomi", "hikari", "kodama"], cars: 16),
        rule("portal-hokuriku-south", downInto: .jpKansai, ["kagayaki", "hakutaka", "tsurugi"], cars: 12),
    ]

    /// The rule of the portal named `portalID` among `rules`, `nil` when
    /// none is.
    public static func rule(for portalID: String, in rules: [PortalRule] = standardRules) -> PortalRule? {
        rules.first { $0.portalID == portalID }
    }

    private static func rule(_ portalID: String, downInto: RegionID, _ tiers: [String], cars: Int) -> PortalRule {
        guard let rule = PortalRule(portalID: portalID, downInto: downInto, serviceTiers: tiers, maximumCarCount: cars) else {
            preconditionFailure("MultiRegionPortalHandoverEngine: the rule of \(portalID) is out of shape")
        }
        return rule
    }

    // MARK: - Checking a handover

    /// Why `handover` is out of shape for its portal, `nil` when it is
    /// not: its portal is in `portals` and joins its two regions; its
    /// service runs through the portal, the right way, no longer than the
    /// portal's trains (a portal with no rule among `rules` takes any
    /// service either way, up to ``standardMaximumCarCount`` cars); and,
    /// when the player drives it, no faster than the portal's handover
    /// speed.
    public static func validate(
        _ handover: PortalHandover, portals: [BorderPortalSpec] = BorderPortalCatalog.all, rules: [PortalRule] = standardRules
    ) -> Rejection? {
        guard handover.fromRegion != handover.toRegion else { return .sameRegionBothSides }
        guard let portal = BorderPortalCatalog.portal(id: handover.portalID, in: portals) else { return .unknownPortal }
        guard handover.crosses(portal) else { return .portalDoesNotJoinRegions }
        guard handover.crossingTimeSeconds <= maximumCrossingSecond else { return .timeOutOfRange }
        let rule = Self.rule(for: handover.portalID, in: rules)
        if let rule {
            guard rule.serviceTiers.contains(handover.serviceTier) else { return .serviceNotThroughPortal }
            guard (handover.direction == .down) == (handover.toRegion == rule.downInto) else { return .againstPortalDirection }
        }
        let maximumCarCount = rule?.maximumCarCount ?? standardMaximumCarCount
        guard handover.carCount <= maximumCarCount else { return .formationTooLong(maximumCarCount: maximumCarCount) }
        if let speed = handover.speedKmh, speed > portal.handoverSpeedLimitKmh {
            return .overPortalSpeed(limitKmh: portal.handoverSpeedLimitKmh)
        }
        return nil
    }

    /// `handover` slowed to `portal`'s handover speed when the player
    /// drives it faster, as the line's speed control would; itself
    /// otherwise.
    public static func limited(_ handover: PortalHandover, to portal: BorderPortalSpec) -> PortalHandover {
        guard let speed = handover.speedKmh, speed > portal.handoverSpeedLimitKmh else { return handover }
        return PortalHandover(
            portalID: handover.portalID, fromRegion: handover.fromRegion, toRegion: handover.toRegion, direction: handover.direction,
            trainNumber: handover.trainNumber, serviceTier: handover.serviceTier, rollingStockID: handover.rollingStockID,
            carCount: handover.carCount, crossingTimeSeconds: handover.crossingTimeSeconds, delaySeconds: handover.delaySeconds,
            aboardPassengers: handover.aboardPassengers, cameraFollowToken: handover.cameraFollowToken,
            manualDriveThrottle: handover.manualDriveThrottle, brakeStep: handover.brakeStep, speedKmh: portal.handoverSpeedLimitKmh
        ) ?? handover
    }

    /// The handover of the train of `arrived` at the next portal on its
    /// way: out of the region it came into, through `portal`, at
    /// `crossingTimeSeconds`. The same train, service, cars and way, and
    /// the player's camera and cab still on it. Its passengers are those
    /// it came in with unless `aboardPassengers` says otherwise (their
    /// hubs are the next region's, so none are named), and it is as late
    /// as it was unless `delaySeconds` says.
    ///
    /// `nil` when `portal` does not touch the region it came into, is the
    /// portal it came in by, or the time is before it came in.
    public static func onward(
        from arrived: PortalHandover, through portal: BorderPortalSpec, crossingTimeSeconds: Int64,
        delaySeconds: Int64? = nil, aboardPassengers: PortalHandover.AboardPassengers? = nil
    ) -> PortalHandover? {
        guard portal.id != arrived.portalID, let next = portal.region(across: arrived.toRegion),
              crossingTimeSeconds >= arrived.crossingTimeSeconds
        else { return nil }
        return PortalHandover(
            portalID: portal.id, fromRegion: arrived.toRegion, toRegion: next, direction: arrived.direction,
            trainNumber: arrived.trainNumber, serviceTier: arrived.serviceTier, rollingStockID: arrived.rollingStockID,
            carCount: arrived.carCount, crossingTimeSeconds: crossingTimeSeconds, delaySeconds: delaySeconds ?? arrived.delaySeconds,
            aboardPassengers: aboardPassengers
                ?? PortalHandover.AboardPassengers(total: arrived.aboardPassengers.total, byHub: []) ?? .empty,
            cameraFollowToken: arrived.cameraFollowToken, manualDriveThrottle: arrived.manualDriveThrottle,
            brakeStep: arrived.brakeStep, speedKmh: arrived.speedKmh
        )
    }

    /// The number a train comes back under: the next one up for an odd
    /// number and the one below for an even, as a down train and the up
    /// train it turns into are numbered (`Nozomi 1` comes back as
    /// `Nozomi 2`, `Sakura 550` as `Sakura 549`); a name that does not
    /// end in a number gets ` R` after it.
    public static func returnTrainNumber(_ trainNumber: String) -> String {
        var digits = 0
        for character in trainNumber.reversed() {
            guard character.isASCII, character.isWholeNumber else { break }
            digits += 1
        }
        guard (1...9).contains(digits), let number = Int(String(trainNumber.suffix(digits))) else { return trainNumber + " R" }
        let paired = number % 2 == 1 ? number + 1 : max(1, number - 1)
        return String(trainNumber.dropLast(digits)) + String(paired)
    }

    // MARK: - State

    /// The trains waiting to enter a region, in the order they cross
    /// (``CrossingKey``'s order, then by the region they enter).
    public private(set) var queued: [PortalHandover]
    /// The crossings taken, in ``CrossingKey``'s order, each once, none
    /// before ``forgottenBeforeSeconds``.
    public private(set) var seen: [CrossingKey]
    /// The time the engine has forgotten crossings up to
    /// (``forget(before:)``), `0` when it has forgotten none.
    public private(set) var forgottenBeforeSeconds: Int64

    /// An engine with no train waiting and no crossing taken.
    public init() {
        queued = []
        seen = []
        forgottenBeforeSeconds = 0
    }

    // MARK: - Handing a train in

    /// Takes `handover`, once.
    ///
    /// Out of shape (``validate(_:portals:rules:)``), or from before what
    /// the engine remembers: ``Outcome/rejected(_:)``, nothing changed.
    /// A crossing taken before: ``Outcome/duplicate(_:)``, nothing
    /// changed. Into a region `access` has open over a through route it
    /// has bought: it waits to enter that region, ``Outcome/forwarded(_:)``.
    /// Otherwise it turns back beyond the border,
    /// ``Outcome/virtualTurnback(externalRevenue:turnback:)``: the company
    /// is paid the portal's rate for each passenger aboard (the most an
    /// `Int64` holds when that does not fit), and the train waits to come
    /// back into the region it left, the portal's time away later, the
    /// other way round, under its return number, with as many passengers
    /// as it took out and no camera or cab on it.
    public mutating func submit(
        _ handover: PortalHandover, access: Access, portals: [BorderPortalSpec] = BorderPortalCatalog.all,
        rules: [PortalRule] = MultiRegionPortalHandoverEngine.standardRules
    ) -> Outcome {
        if let rejection = Self.validate(handover, portals: portals, rules: rules) { return .rejected(rejection) }
        guard handover.crossingTimeSeconds >= forgottenBeforeSeconds else { return .rejected(.stale) }
        let key = CrossingKey(handover)
        guard !hasSeen(key) else { return .duplicate(key) }
        guard let reason = access.lockReason(for: handover) else {
            remember(key)
            enqueue(handover)
            return .forwarded(handover)
        }
        let rule = Self.rule(for: handover.portalID, in: rules)
        let passengers = handover.aboardPassengers.total
        let (returnsAt, late) = handover.crossingTimeSeconds.addingReportingOverflow(rule?.turnbackSeconds ?? Self.standardTurnbackSeconds)
        guard !late, let returning = PortalHandover(
            portalID: handover.portalID, fromRegion: handover.toRegion, toRegion: handover.fromRegion,
            direction: handover.direction == .down ? .up : .down, trainNumber: Self.returnTrainNumber(handover.trainNumber),
            serviceTier: handover.serviceTier, rollingStockID: handover.rollingStockID, carCount: handover.carCount,
            crossingTimeSeconds: returnsAt, delaySeconds: 0, aboardPassengers: PortalHandover.AboardPassengers(total: passengers, byHub: []) ?? .empty
        ) else { return .rejected(.timeOutOfRange) }
        let rate = (rule?.externalRevenuePerPassenger ?? Self.standardExternalRevenuePerPassenger).amount
        let (revenue, overflow) = passengers.multipliedReportingOverflow(by: rate)
        remember(key)
        let returnKey = CrossingKey(returning)
        if !hasSeen(returnKey) {
            remember(returnKey)
            enqueue(returning)
        }
        return .virtualTurnback(
            externalRevenue: Money(overflow ? Int64.max : revenue),
            turnback: VirtualTurnback(
                key: key, lockedRegion: handover.toRegion, reason: reason, passengers: passengers, returning: returning,
                releasedFollowToken: handover.cameraFollowToken
            )
        )
    }

    // MARK: - Taking trains into a region

    /// The trains waiting to enter `region` (through the portal named
    /// `portalID` only, when given), in the order they cross.
    public func pending(into region: RegionID, portalID: String? = nil) -> [PortalHandover] {
        queued.filter { $0.toRegion == region && (portalID == nil || $0.portalID == portalID) }
    }

    /// Takes out of the queue, and answers, the trains that enter `region`
    /// at `second` or before (through the portal named `portalID` only,
    /// when given), in the order they cross.
    public mutating func dequeue(into region: RegionID, upTo second: Int64, portalID: String? = nil) -> [PortalHandover] {
        let due = pending(into: region, portalID: portalID).filter { $0.crossingTimeSeconds <= second }
        guard !due.isEmpty else { return [] }
        queued.removeAll { $0.toRegion == region && (portalID == nil || $0.portalID == portalID) && $0.crossingTimeSeconds <= second }
        return due
    }

    /// Forgets the crossings before `second`, so the list of them does not
    /// grow for ever; a handover from before then is refused as
    /// ``Rejection/stale`` from now on, never taken twice. Trains still
    /// waiting stay waiting. A `second` at or before
    /// ``forgottenBeforeSeconds`` changes nothing.
    public mutating func forget(before second: Int64) {
        guard second > forgottenBeforeSeconds else { return }
        forgottenBeforeSeconds = second
        seen.removeAll { $0.crossingTimeSeconds < second }
    }

    // MARK: - Private

    private func hasSeen(_ key: CrossingKey) -> Bool {
        let index = position(of: key)
        return index < seen.count && seen[index] == key
    }

    private mutating func remember(_ key: CrossingKey) {
        let index = position(of: key)
        if index < seen.count, seen[index] == key { return }
        seen.insert(key, at: index)
    }

    /// Where `key` is or would go in ``seen``.
    private func position(of key: CrossingKey) -> Int {
        var low = 0, high = seen.count
        while low < high {
            let middle = (low + high) / 2
            if seen[middle] < key { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private mutating func enqueue(_ handover: PortalHandover) {
        let index = queued.firstIndex { Self.precedes(handover, $0) } ?? queued.count
        queued.insert(handover, at: index)
    }

    /// The queue's order: by crossing, then by the region entered.
    static func precedes(_ first: PortalHandover, _ second: PortalHandover) -> Bool {
        let firstKey = CrossingKey(first), secondKey = CrossingKey(second)
        if firstKey != secondKey { return firstKey < secondKey }
        return first.toRegion.rawValue < second.toRegion.rawValue
    }
}

// MARK: - Coding

extension MultiRegionPortalHandoverEngine: Codable {
    private enum CodingKeys: String, CodingKey {
        case queued, seen, forgottenBeforeSeconds
    }

    /// Decodes an engine; all of it may be left out (nothing waiting,
    /// nothing taken, nothing forgotten). Refuses one whose trains or
    /// crossings are out of order or twice, or that remembers a crossing
    /// from before the time it has forgotten up to.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let queued = try container.decodeIfPresent([PortalHandover].self, forKey: .queued) ?? []
        let seen = try container.decodeIfPresent([CrossingKey].self, forKey: .seen) ?? []
        let forgotten = try container.decodeIfPresent(Int64.self, forKey: .forgottenBeforeSeconds) ?? 0
        guard forgotten >= 0,
              zip(seen, seen.dropFirst()).allSatisfy({ $0 < $1 }),
              seen.allSatisfy({ $0.crossingTimeSeconds >= forgotten }),
              zip(queued, queued.dropFirst()).allSatisfy({ Self.precedes($0, $1) })
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .seen, in: container,
                debugDescription: "A handover engine's trains and crossings are in order, each once, none from before what it has forgotten."
            )
        }
        self.queued = queued
        self.seen = seen
        forgottenBeforeSeconds = forgotten
    }
}
