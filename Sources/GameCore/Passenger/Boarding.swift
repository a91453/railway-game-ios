// Boarding, alighting and capacity (G1b, ARCHITECTURE decision 35), ported
// from the owner's `Ci/` reference
// (`Ci/reference_snapshot/lib/app__q_c234188b7c397f91.js`):
//
// - a train at a station first lets off those whose destination it is
//   (`updateTrainAtStation`, `metroResolveTrainAlighting`), then takes on
//   those waiting for its line and direction whose destination it calls at
//   before it next turns round (`metroCollectRawTargetsForBoarding`,
//   `isValidTargetForLeg`), the farthest first, up to its room
//   (`allocateSeats`, `metroDeductBoardingPlanFromTransferQueues`);
// - its room is its operational capacity less those on board
//   (`getMetroTrainOperationalCap`: the rated capacity × 1.1).
//
// **Timing** (Stage W2b, ARCHITECTURE decision 39). A service's train lets
// passengers off and on during its dwell at a stop, once its doors have
// opened: those for the stop get off and those waiting get on together, and
// the exchange takes as long as the larger number needs at the rate of the
// train's doors (see `ServiceDwell`). While its doors stay open, passengers
// who come at a whole minute get on too. When a full train leaves, those
// it could not take are counted as refused. Who boards, in what order and
// up to what capacity is G1b's.
//
// Dependency direction (ARCHITECTURE, "GameCore 內部的依賴方向"): this file
// reads the lines' assignments, the trains' timetables, execution progress
// and cars, nothing of the track, reservations or movement, and changes
// nothing but the passengers.

/// Passengers riding a train together: from the same station to the same
/// destination.
public struct RidingGroup: Hashable, Sendable {
    /// The original station whose ledger counts the full journey.
    public let origin: StationID
    public let destination: StationID
    /// How many, at least 1.
    public let count: Int64
    /// The selected route, including subsequent rides after this train.
    /// `nil` for a direct-trip passenger from an older save.
    public let journey: PassengerJourney?

    public init(origin: StationID, destination: StationID, count: Int64, journey: PassengerJourney? = nil) {
        self.origin = origin
        self.destination = destination
        self.count = count
        self.journey = journey
    }
}

/// Everyone riding one train (G1b): the reference's `paxBuckets`, which
/// count riders by the stop they leave at, with the station they came from.
public struct TrainRiders: Hashable, Sendable {
    public let train: TrainID
    /// By ascending origin and then destination, at most one group for each
    /// pair and journey, never empty.
    public internal(set) var groups: [RidingGroup]

    public init(train: TrainID, groups: [RidingGroup]) {
        self.train = train
        self.groups = groups
    }

    /// How many ride the train.
    public var count: Int64 {
        groups.reduce(0) { $0 + $1.count }
    }

    /// Adds `count` riders from `origin` to `destination`, keeping the
    /// groups in order.
    mutating func add(_ count: Int64, from origin: StationID, to destination: StationID,
                      journey: PassengerJourney? = nil) {
        if let index = groups.firstIndex(where: { $0.origin == origin && $0.destination == destination && $0.journey == journey }) {
            groups[index] = RidingGroup(origin: origin, destination: destination,
                                        count: groups[index].count + count, journey: journey)
        } else {
            let group = RidingGroup(origin: origin, destination: destination, count: count, journey: journey)
            groups.insert(group, at: groups.firstIndex { ($0.origin, $0.destination) > (origin, destination) } ?? groups.count)
        }
    }
}

extension Train {
    /// How many passengers a standard car (a train without a type) is rated
    /// for: the reference's 6-car train of 1,920 (`{cars: 6, cap: 1920}`),
    /// per car. It is the most any car carries, so it bounds every train.
    public static let ratedCapacityPerCar: Int64 = 320

    /// How many passengers a car takes at most: its rated capacity × 1.1
    /// (the reference's `METRO_TRAIN_OPERATIONAL_LOAD_FACTOR`), exactly.
    public static let capacityPerCar: Int64 = 352

    // A train's capacity follows its type (see `TrainType.swift`); one
    // without a type has these standard cars.
}

extension GameWorld {
    // MARK: - Queries

    /// The passengers riding train `id`, by ascending origin and then
    /// destination; empty if none (or no such train).
    public func riders(of id: TrainID) -> [RidingGroup] {
        riders.first { $0.train == id }?.groups ?? []
    }

    /// How many passengers ride train `id`.
    public func riderCount(of id: TrainID) -> Int64 {
        riders.first { $0.train == id }?.count ?? 0
    }

    // MARK: - Serving stops

    /// Train `id` has just left stop `stop` of its service (Stage W2b): if
    /// it is full, it counts those it leaves behind as refused (see
    /// ``refuseLeftBehind(_:at:)``), and a line's train counts its
    /// departure, as it leaves with those on board (G1c). `distance` is how
    /// far it runs to its next call, in world units; `nil` when its service
    /// ends at this stop instead.
    mutating func serve(departureOf id: TrainID, from stop: Int, distance: Int64?) {
        // Decision 172: an empty run to a line's end is counted for its line.
        if let distance, trains.first(where: { $0.id == id })?.isDeadheading == true {
            countDeadhead(distance, of: id)
        }
        // Nothing to do without passengers or accounts: worlds without
        // demand in the free economy pay nothing.
        guard !passengers.isEmpty || !riders.isEmpty || accounts.mode == .management,
              let train = trains.first(where: { $0.id == id })
        else { return }
        if stop < train.timetable.count - 1 {
            refuseLeftBehind(train, at: stop)
        }
        if let distance, let line = assignedLine(of: id) {
            countDeparture(
                distance: distance, passengers: riderCount(of: id), seats: train.ratedCapacity, on: line,
                operatingPermille: rollingStockEconomics ? RollingStock.pricing(of: train.type).operatingPermille : 1_000
            )
        }
        // Decision 183: a passenger train leaving a stop for its next
        // counts a call for a settlement's request (once at a terminus:
        // the service that ends there does not count, the next leaving it
        // does).
        if cityRequests != nil, distance != nil, !train.isDeadheading, let line = assignedLine(of: id), lines.first(where: { $0.id == line })?.isFreight == false {
            countRequestCall(at: train.timetable[stop].station)
        }
        // Decision 1802: and for the government's contracts.
        if economyDepth, distance != nil, !train.isDeadheading, let id = assignedLine(of: id), let line = line(id: id), !line.isFreight {
            countContractDeparture(of: train, from: stop, on: line)
        }
    }

    /// The exchange of train `index` at stop `stop` of its timetable, as its
    /// doors finish opening (Stage W2b): those riding to that stop's
    /// station get off, and so does anyone still on board where the
    /// train's direction or its service ends (``directionEnd(of:from:)``;
    /// the reference's
    /// `releaseAll`; nobody boards for a station past such a stop, so there
    /// is never anyone). Then, unless it is the last stop, the train takes
    /// on passengers (see ``boardPassengers(_:at:)``). Returns the larger of
    /// the two numbers, which sets how long the exchange takes.
    mutating func exchangePassengers(_ index: Int, at stop: Int, memo: inout DispatchMemo) -> Int64 {
        // Decision 155: a freight line's train carries cargo, not people. A
        // save from before nobody could board one may still have riders on
        // it: they leave it here, abandoned.
        if let cargo = exchangeCargo(index, at: stop) {
            abandonRiders(of: trains[index].id)
            return cargo
        }
        guard !passengers.isEmpty || !riders.isEmpty else { return 0 }
        let train = trains[index]
        let entry = train.timetable[stop]
        let isLast = stop == train.timetable.count - 1
        // Nobody gets on or off at a closed station (the reference's
        // `metroStationAllowsTrainServiceAtStation`), but nobody rides on
        // past where the train's direction ends, or past the closed
        // station they ride to, either: their trip is abandoned there.
        let isOpen = station(id: entry.station)?.operationMode.allowsService ?? false
        var alighted: Int64 = 0
        // Decision 400's balance: those whose journey ends here, the
        // buses' share of whom ride home.
        var arrived: Int64 = 0
        // Decision 222: those who wait here for their next train.
        var changing: Int64 = 0
        if let slot = riders.firstIndex(where: { $0.train == train.id }) {
            // Decision 255: a train turned back short no longer calls where
            // some ride to; they leave it here too. Anywhere else everyone
            // aboard rides to a call ahead (see ``riderProblem()``).
            let ahead = isLast ? [] : Set(callsAhead(of: train, leaving: stop).map { train.timetable[$0].station })
            var kept: [RidingGroup] = []
            for group in riders[slot].groups {
                if group.destination == entry.station && isOpen {
                    if let next = group.journey?.next {
                        changing += enqueueTransfer(group.count, along: next, at: entry.station,
                                                    after: group.journey!.leg, memo: &memo)
                    } else {
                        passengers[passengerIndex(of: group.origin)].arrived += group.count
                        arrived += group.count
                    }
                    alighted += group.count
                } else if group.destination == entry.station || isLast || stop == directionEnd(of: train, from: stop) || !ahead.contains(group.destination) {
                    passengers[passengerIndex(of: group.origin)].abandoned += group.count
                    alighted += group.count
                } else {
                    kept.append(group)
                }
            }
            if kept.isEmpty {
                riders.remove(at: slot)
            } else {
                riders[slot].groups = kept
            }
        }
        countAlighting(alighted, at: entry.station)
        countBusRiders(arrived, at: entry.station)
        countCablewayRiders(arrived, at: entry.station)
        countFerryRiders(arrived, at: entry.station)
        countTransfer(changing, at: entry.station)
        let boarded = isLast || !isOpen ? 0 : boardPassengers(train, at: stop)
        return max(alighted, boarded)
    }

    /// Boarders who pay their fare together (G1c): those going to one
    /// destination, on a journey that rides a high-speed line (decision
    /// 168) or not, and one that rides a line on the state's track
    /// (decision 828) or not.
    private struct FarePayers: Hashable, Comparable {
        let destination: StationID
        let highSpeed: Bool
        var stateTrack = false

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.destination, lhs.highSpeed ? 1 : 0, lhs.stateTrack ? 1 : 0) < (rhs.destination, rhs.highSpeed ? 1 : 0, rhs.stateTrack ? 1 : 0)
        }
    }

    /// `weights` with each line's added together.
    private static func merged(_ weights: [(line: LineID, weight: Int64)]) -> [(line: LineID, weight: Int64)] {
        var byLine: [LineID: Int64] = [:]
        for entry in weights { byLine[entry.line, default: 0] += entry.weight }
        return byLine.map { (line: $0.key, weight: $0.value) }
    }

    /// The passengers at stop `stop` of `train`'s timetable it may take on:
    /// with its record's index and the eligible groups' indices among those
    /// waiting, in boarding order. `nil` at the last stop, where the train
    /// calls nowhere after, for a train not on a line, or at a station
    /// without passengers.
    ///
    /// On a ring (decision 49) the train takes those waiting either way
    /// (the reference's `metroCollectRawTargetsForBoarding`, which reads
    /// both of a ring station's queues), for a station it calls at before
    /// its lap ends back at the first stop.
    private func boardingPlan(of train: Train, at stop: Int) -> (record: Int, eligible: [Int])? {
        guard stop < train.timetable.count - 1, !train.isDeadheading, let line = assignedLine(of: train.id),
              // Decision 155: nobody rides a freight line.
              !(self.line(id: line)?.isFreight ?? false),
              let record = passengers.firstIndex(where: { $0.station == train.timetable[stop].station })
        else { return nil }
        let onRing = self.line(id: line)?.isRing ?? false
        var direction: LineDirection = stop < (train.timetable.count - 1) / 2 ? .outbound : .inbound
        // Decision 172: a trip may start at the line's last stop, or at one
        // its line has since been edited to; a leg between two stops that
        // each appear once goes the way their order along the line goes.
        if flexDispatch, let served = self.line(id: line), !served.isRing, !served.hasRuns,
           let here = served.uniqueStop(train.timetable[stop].station), let next = served.uniqueStop(train.timetable[stop + 1].station) {
            direction = here < next ? .outbound : .inbound
        }
        // Decision 133: a run goes one way, the way its stops go along the
        // line's (on a ring, decision 535, the way round below).
        if let served = self.line(id: line), served.hasRuns, !served.isRing,
           let here = served.stops.firstIndex(of: train.timetable[stop].station),
           let next = served.stops.firstIndex(of: train.timetable[stop + 1].station) {
            direction = here < next ? .outbound : .inbound
        }
        // Decision 49: a ring train goes round the way of the lap it runs,
        // its timetable's second call the ring's next stop or its last,
        // which a change of the ring's trains turns only from its next lap;
        // its place among them decides only for a lap that tells neither.
        let ringWay: RingDirection? = self.line(id: line).flatMap { served in
            guard served.isRing else { return nil }
            // Decision 535: a run of a ring goes its way round, from this
            // stop to the next that way, across the seam between the last
            // stop and the first as anywhere else, not by their order.
            if served.hasRuns {
                guard let here = served.stops.firstIndex(of: train.timetable[stop].station),
                      let next = served.stops.firstIndex(of: train.timetable[stop + 1].station) else { return nil }
                return next == (here + 1) % served.stops.count ? .inner : .outer
            }
            // Decision 172: a lap that starts elsewhere than at the first
            // stop does not tell by its second call.
            if train.timetable.count > 1, !flexDispatch || train.timetable[0].station == served.stops[0], let next = served.stops.dropFirst().first, let last = served.stops.last {
                let second = train.timetable[1].station
                if (second == next) != (second == last) { return second == next ? .inner : .outer }
            }
            return served.ringDirection(of: train.id)
        }
        let ringDirection: LineDirection = ringWay == .outer ? .inbound : .outbound
        let pattern = assignedPattern(of: train.id)
        // How far along each destination is: the first call at it.
        var reach: [StationID: Int] = [:]
        for call in callsAhead(of: train, leaving: stop) where reach[train.timetable[call].station] == nil {
            reach[train.timetable[call].station] = call
        }
        let waiting = passengers[record].waiting
        let eligible = waiting.indices
            .filter { index in
                let group = waiting[index]
                guard group.line == line, reach[group.destination] != nil,
                      group.readyAt.map({ $0 <= clock.now }) ?? true else { return false }
                if let journey = group.journey {
                    return journey.leg.from == train.timetable[stop].station &&
                        journey.leg.pattern == pattern &&
                        group.direction == (onRing ? ringDirection : direction)
                }
                return onRing || group.direction == direction
            }
            // Decision 328: each group's reach looked up once, not at
            // every comparison.
            .map { (reach: reach[waiting[$0].destination]!, index: $0) }
            .sorted { lhs, rhs in lhs.reach != rhs.reach ? lhs.reach > rhs.reach : lhs.index < rhs.index }
            .map(\.index)
        return (record, eligible)
    }

    /// `train`, assigned to a line and waiting at stop `stop` of its round
    /// trip with its doors open, takes on the passengers waiting at the
    /// stop's station for its line, in its direction (outbound until the far
    /// end, inbound from there), for a station it calls at before it next
    /// turns round. The farthest of those calls go first, and for one
    /// destination those who came first; each group boards whole while
    /// there is room, and the first that does not fit boards in part.
    /// Returns how many boarded.
    mutating func boardPassengers(_ train: Train, at stop: Int) -> Int64 {
        guard let (record, eligible) = boardingPlan(of: train, at: stop), !eligible.isEmpty else { return 0 }
        let waiting = passengers[record].waiting
        var room = max(0, train.capacity - riderCount(of: train.id))
        guard room > 0 else { return 0 }
        var taken: [Int: Int64] = [:]
        var boarded: Int64 = 0
        var boarding = riders.first { $0.train == train.id } ?? TrainRiders(train: train.id, groups: [])
        var paying: [FarePayers: Int64] = [:]
        // Decision 179: who pays, with the lines their journeys ride.
        let boardingLine = assignedLine(of: train.id)
        var shares: [FarePayers: [(line: LineID, weight: Int64)]] = [:]
        for index in eligible where room > 0 {
            let group = waiting[index]
            let count = min(group.count, room)
            taken[index] = count
            room -= count
            boarded += count
            boarding.add(count, from: group.journey?.origin ?? passengers[record].station,
                         to: group.destination, journey: group.journey)
            if group.journey?.current == nil || group.journey?.current == 0 {
                // Decision 168: a journey that rides a high-speed line pays
                // its fare.
                // Decision 828: and one that rides a line on the state's
                // track the kilometre fare.
                let payers = FarePayers(destination: group.journey?.destination ?? group.destination, highSpeed: ridesHighSpeed(group),
                                        stateTrack: ridesStateTrack(group))
                paying[payers, default: 0] += count
                if lineAccounts != nil {
                    shares[payers, default: []] += fareWeights(of: group.journey, line: boardingLine, count: count)
                }
            }
        }
        // Each destination's boarders pay together, rounded to whole
        // dollars (G1c; the reference's fare trips of a boarding plan).
        var tripFare = Money.zero
        for payers in paying.keys.sorted() {
            // Decision 1138: at the class of the train they board.
            let fare = chargeFares(paying[payers]!, from: passengers[record].station, to: payers.destination, highSpeed: payers.highSpeed,
                                   stateTrack: payers.stateTrack, fareClass: train.fareClass)
            if let weights = shares[payers] { tripFare = tripFare + shareFare(fare, among: Self.merged(weights), crediting: boardingLine) }
        }
        // Decision 223: the train's trip takes its line's share.
        creditTrip(of: train.id, fare: tripFare, boarded: boarded)
        countBoarding(boarded, on: boardingLine, at: passengers[record].station)
        // Decision 400, 10i-2: those setting out, the buses' share of them.
        countBusRiders(paying.values.reduce(0, +), at: passengers[record].station)
        // Decision 574: and the cableways' share.
        countCablewayRiders(paying.values.reduce(0, +), at: passengers[record].station)
        // Decision 585: and the ferries'.
        countFerryRiders(paying.values.reduce(0, +), at: passengers[record].station)
        passengers[record].board(taken)
        if let slot = riders.firstIndex(where: { $0.train == train.id }) {
            riders[slot] = boarding
        } else {
            riders.insert(boarding, at: riders.firstIndex { $0.train > train.id } ?? riders.count)
        }
        if passengers[record].isEmpty { passengers.remove(at: record) }
        return boarded
    }

    /// Passengers who got off at `alighting` from `line` wait for their
    /// journey's next leg: there, or at the station a walk away where it
    /// starts (see ``walkingTransfer(from:to:)``). They may board once the
    /// reference's least change time
    /// (``PassengerTransferRules.minimumChangeSeconds``, 120 s) or their
    /// walk, if longer, has passed (at the same station, the change between
    /// the two lines' platforms, decision 912); another train of the same line at the
    /// same station needs no time. Those whose next leg is gone or out of
    /// reach, or who find no room to wait, leave. Returns how many wait at
    /// `alighting` itself (decision 222 counts them once).
    private mutating func enqueueTransfer(_ count: Int64, along journey: PassengerJourney,
                                          at alighting: StationID, after ridden: PassengerJourneyLeg, memo: inout DispatchMemo) -> Int64 {
        let origin = journey.origin
        let station = journey.leg.from
        let seconds: Int64
        if station == alighting {
            // Decision 912: across one island 60 s, to another platform
            // the walk and the climb, when both lines name their platform.
            seconds = ridden.line == journey.leg.line ? 0 : memoizedPlatformChange(from: ridden, to: journey.leg, memo: &memo).minimumSeconds
        } else if let walk = walkingTransfer(from: alighting, to: station) {
            seconds = max(PassengerTransferRules.minimumChangeSeconds, walk.seconds)
        } else {
            passengers[passengerIndex(of: origin)].abandoned += count
            return 0
        }
        let planned = WaitingGroup(line: journey.leg.line, direction: journey.leg.direction,
            destination: journey.leg.to, since: clock.now, count: count, journey: journey)
        var served: [PassengerJourneyLeg: Bool] = [:]
        for leg in journey.legs.dropFirst(journey.current) {
            served[leg] = isServed(leg, memo: &memo)
        }
        guard isServed(planned, at: station, checkingLeg: { served[$0]! }) else {
            passengers[passengerIndex(of: origin)].abandoned += count
            return 0
        }
        let (readySeconds, overflow) = clock.now.seconds.addingReportingOverflow(seconds)
        guard !overflow else {
            passengers[passengerIndex(of: origin)].abandoned += count
            return 0
        }
        let ready = GameTime(seconds: readySeconds)
        let slot: Int
        if let found = passengers.firstIndex(where: { $0.station == station }) {
            slot = found
        } else {
            slot = passengers.firstIndex { $0.station > station } ?? passengers.count
            passengers.insert(StationPassengers(station: station), at: slot)
        }
        let admitted = passengers[slot].enqueueTransfer(count, along: journey, at: clock.now, readyAt: ready,
            capacity: stationCapacity(of: station))
        passengers[passengerIndex(of: origin)].abandoned += count - admitted
        return station == alighting ? admitted : 0
    }

    /// `train`, leaving stop `stop` full, counts those still waiting there
    /// that it could have taken as refused at the station (G1b's
    /// `refused`). A train with room left takes everyone it can before its
    /// doors close, so it leaves nobody it had room for.
    private mutating func refuseLeftBehind(_ train: Train, at stop: Int) {
        guard train.capacity - riderCount(of: train.id) <= 0,
              let (record, eligible) = boardingPlan(of: train, at: stop), !eligible.isEmpty
        else { return }
        let waiting = passengers[record].waiting
        passengers[record].refuse(eligible.reduce(Int64(0)) { $0 + waiting[$1].count })
    }

    /// The timetable entries `train` calls at after leaving `stop`, up to
    /// and including the end of its direction (see ``directionEnd(of:from:)``).
    func callsAhead(of train: Train, leaving stop: Int) -> ClosedRange<Int> {
        let first = stop + 1
        return first...directionEnd(of: train, from: first)
    }

    /// The entry at or after `stop` where the passengers' direction of
    /// `train` ends: on a line that is not a ring, its round trip's far end
    /// (the middle entry) and then its last entry, the direction boarding
    /// uses (``boardingPlan(of:at:)``). A mid-route turnback (V4d), where
    /// the train reverses to continue the same way along the line, ends no
    /// direction: riders stay aboard through it, as the line's stop order
    /// and the route planners assume. Any other train's direction ends at
    /// the first entry where it turns round, or its last entry.
    func directionEnd(of train: Train, from stop: Int) -> Int {
        let last = train.timetable.count - 1
        if let line = assignedLine(of: train.id), self.line(id: line)?.hasRuns == true {
            // Decision 133: a run goes one way to its end.
            return last
        }
        if let line = assignedLine(of: train.id), self.line(id: line)?.isRing == false {
            let farEnd = last / 2
            return stop <= farEnd ? farEnd : last
        }
        return (stop...last).first { train.timetable[$0].reverses } ?? last
    }

    /// Every rider of train `id` leaves it: its service ended before it
    /// reached their destinations (see ``PassengerLedger/abandoned``).
    mutating func abandonRiders(of id: TrainID) {
        guard let slot = riders.firstIndex(where: { $0.train == id }) else { return }
        for group in riders[slot].groups {
            passengers[passengerIndex(of: group.origin)].abandoned += group.count
        }
        riders.remove(at: slot)
    }

    /// After a command that can move where a running train's direction ends
    /// (``directionEnd(of:from:)`` reads its line, whether that is a ring
    /// and its pattern): riders going beyond the new end leave the train at
    /// once, abandoned, as they would leave it there, so the world still
    /// loads (see ``riderProblem()``).
    mutating func abandonStrandedRiders() {
        for slot in riders.indices.reversed() {
            guard let train = train(id: riders[slot].train), let ahead = riderReach(of: train) else { continue }
            var kept: [RidingGroup] = []
            for group in riders[slot].groups {
                // A walk on the journey's way may have gone too (a transfer
                // group left, decision 81): the save would refuse it.
                let pending = group.journey.map { $0.legs.dropFirst($0.current) } ?? []
                if ahead.contains(where: { train.timetable[$0].station == group.destination }),
                   zip(pending, pending.dropFirst()).allSatisfy(connects) {
                    kept.append(group)
                } else {
                    passengers[passengerIndex(of: group.origin)].abandoned += group.count
                }
            }
            if kept.isEmpty {
                riders.remove(at: slot)
            } else {
                riders[slot].groups = kept
            }
        }
    }

    /// The timetable entries `train`'s riders may still ride to, or `nil`
    /// for a train running no service. A train waiting at a stop may
    /// already carry those it took on there, for the calls after it (Stage
    /// W2b).
    private func riderReach(of train: Train) -> ClosedRange<Int>? {
        switch train.execution {
        case .waitingAtStop(let stop, _)?: stop...directionEnd(of: train, from: min(stop + 1, train.timetable.count - 1))
        case .travellingToStop(let stop, _)?: stop...directionEnd(of: train, from: stop)
        case nil: nil
        }
    }

    /// The index of station `id`'s record, which every rider's origin has.
    private func passengerIndex(of id: StationID) -> Int {
        passengers.firstIndex { $0.station == id }!
    }

    // MARK: - Validation

    /// Why the riders break a G1b rule, or `nil`. ``TrainRiders``' decoder
    /// has checked each entry on its own; `passengerProblem()` the
    /// stations' records.
    ///
    /// Entries are by ascending train, each of an existing train running a
    /// service, with no more riders than it takes; every rider came from a
    /// station with a record, and rides to a station its train still calls
    /// at before it next turns round; and every station's riders make its
    /// counts add up to what it released.
    func riderProblem() -> String? {
        guard zip(riders, riders.dropFirst()).allSatisfy({ $0.train < $1.train }) else {
            return "Riders must be listed once for each train, by ascending train."
        }
        var riding: [StationID: Int64] = [:]
        for entry in riders {
            let id = entry.train.rawValue
            guard let train = train(id: entry.train), let ahead = riderReach(of: train) else {
                return "Passengers ride train \(id), which runs no service."
            }
            guard entry.count <= train.capacity else { return "More passengers ride train \(id) than it takes." }
            for group in entry.groups {
                guard passengers.contains(where: { $0.station == group.origin }) else {
                    return "Passengers ride train \(id) from station \(group.origin.rawValue), which released none."
                }
                guard ahead.contains(where: { train.timetable[$0].station == group.destination }) else {
                    return "Passengers ride train \(id) to a station it does not call at before it turns round."
                }
                if let journey = group.journey {
                    let pending = journey.legs.dropFirst(journey.current)
                    guard zip(pending, pending.dropFirst()).allSatisfy(connects) else {
                        return "Passengers ride train \(id) on a journey whose next ride starts out of walking reach."
                    }
                }
                riding[group.origin, default: 0] += group.count
            }
        }
        var waiting: [StationID: Int64] = [:]
        for record in passengers {
            for group in record.waiting {
                waiting[group.journey?.origin ?? record.station, default: 0] += group.count
            }
        }
        for record in passengers {
            let unaccounted = record.released - record.arrived - record.overflowed - record.abandoned - record.gaveUp
            if unaccounted != (waiting[record.station] ?? 0) + (riding[record.station] ?? 0) {
                return "Station \(record.station.rawValue)'s passengers do not add up to those it released."
            }
        }
        return nil
    }
}

extension RidingGroup: Codable {
    private enum CodingKeys: String, CodingKey {
        case origin, destination, count, journey
    }

    /// Decodes a group, rejecting a count outside
    /// `1...Train.maximumCars × Train.capacityPerCar` and a group riding to
    /// where it came from.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        origin = try container.decode(StationID.self, forKey: .origin)
        destination = try container.decode(StationID.self, forKey: .destination)
        count = try container.decode(Int64.self, forKey: .count)
        journey = try container.decodeIfPresent(PassengerJourney.self, forKey: .journey)
        guard (1...Int64(Train.maximumCars) * Train.capacityPerCar).contains(count) else {
            throw DecodingError.dataCorruptedError(forKey: .count, in: container, debugDescription: "A riding group has 1 to a full train's passengers.")
        }
        guard origin != destination || journey != nil else {
            throw DecodingError.dataCorruptedError(forKey: .destination, in: container, debugDescription: "A riding group rides to another station.")
        }
        if let journey, journey.origin != origin || journey.leg.to != destination {
            throw DecodingError.dataCorruptedError(forKey: .journey, in: container,
                debugDescription: "A riding group's current journey leg must match its train destination.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(origin, forKey: .origin)
        try container.encode(destination, forKey: .destination)
        try container.encode(count, forKey: .count)
        if let journey { try container.encode(journey, forKey: .journey) }
    }
}

extension TrainRiders: Codable {
    private enum CodingKeys: String, CodingKey {
        case train, groups
    }

    /// Decodes a train's riders, rejecting no groups, and groups out of
    /// order or twice. That the train and stations exist and the riders fit
    /// is checked by the ``GameWorld`` decoder.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        train = try container.decode(TrainID.self, forKey: .train)
        groups = try container.decode([RidingGroup].self, forKey: .groups)
        guard !groups.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .groups, in: container, debugDescription: "A train without riders is not saved.")
        }
        guard zip(groups, groups.dropFirst()).allSatisfy({ lhs, rhs in
            let left = (lhs.origin, lhs.destination)
            let right = (rhs.origin, rhs.destination)
            return left < right || left == right && lhs.journey != rhs.journey
        }) else {
            throw DecodingError.dataCorruptedError(forKey: .groups, in: container,
                debugDescription: "Riding groups must be ordered by origin and destination, without duplicate journeys.")
        }
        guard Set(groups.map { RidingGroup(origin: $0.origin, destination: $0.destination, count: 1, journey: $0.journey) }).count == groups.count else {
            throw DecodingError.dataCorruptedError(forKey: .groups, in: container,
                debugDescription: "A train must not repeat a riding journey.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(train, forKey: .train)
        try container.encode(groups, forKey: .groups)
    }
}
