// Passenger demand, release and queues (G1a, ARCHITECTURE decision 34),
// ported from the owner's `Ci/` reference
// (`Ci/reference_snapshot/lib/app__q_c234188b7c397f91.js`):
//
// - a station's demand shapes its trips over the day
//   (`buildStationFlowPresetCurves`, `applyStationHourlyODMultsToHourlyOD`:
//   the origin's `out` curve times the destination's `in` curve);
// - each origin–destination pair releases its hourly trips minute by
//   minute, interpolated between this hour and the next, keeping the
//   fraction for the next minute (`metroSpawnPassengersFromDispatchRuntime`,
//   `_metroFlowSpawnCountFromRate`);
// - released passengers wait at the origin, grouped by line, direction and
//   destination, up to the station's capacity, and the rest leave at once
//   (`_metroAdmitDispatchPassengers`, `metroGetStationWaitAdmitHeadroom`).
//
// Everything is integer arithmetic: the reference's floating-point rates
// become whole trips per hour, apportioned by largest remainder, and the
// minute's interpolation becomes a numerator over 3600.
//
// Dependency direction (ARCHITECTURE, "GameCore 內部的依賴方向"): this file
// direct demand reads stations, the lines' stops and the clock. Network
// demand also uses the derived physical service queries of PassengerRoutes;
// neither mode changes anything but the passengers and its route credits.

/// Precomputed world-wide inputs shared across repeated calls to
/// ``GameWorld/dailyDemands(from:context:)``,
/// ``GameWorld/dailyDemand(from:to:context:shouldContinue:)``,
/// ``GameWorld/hourlyDemand(of:from:to:context:)``,
/// ``GameWorld/modeShiftLosses(from:context:)``, and
/// ``GameWorld/modeShiftTotals(from:context:)`` on one immutable ``GameWorld``
/// snapshot (decisions 1236 and 1250).
///
/// Building the passenger route graph, reusing any matching
/// `PassengerRouteMemo`, and precomputing today's tourist/extra flows and
/// world-level multipliers once eliminates rebuilding them per station while
/// producing bit-identical results.
public struct DailyDemandContext: Sendable {
    let network: Bool
    let graph: PassengerRouteGraph?
    let precomputedMemo: PassengerRouteMemo?
    let tourists: TouristFlows
    let typhoons: [StationID: Int64]
    let rivals: [StationID: [StationID: CoachLink]]
    let classKeeps: [LineID: Int64]
    let serviceStations: Set<StationID>
    let attractions: [StationID: Int64]
    let timedEvents: [StationID: DemandEvent]
    let isWeekend: Bool
}

extension GameWorld {
    /// A passenger's release is counted in 1/3600ths: a trip rate per hour,
    /// spread over the 60 minutes of the hour.
    static let releaseUnit: Int64 = 3_600

    /// The game day demand is worked out for, with weekly demand, events
    /// or holidays: today's. `nil` without any, when every day is the same.
    var demandDay: Int64? {
        // Decision 533: a school's students come on school days only.
        weeklyDemand || demandEvents != nil || disruptions != nil || tourism != nil
            || placedBuildings.contains(where: \.kind.bringsRiders) || !airports.isEmpty || !coachStops.isEmpty ? dayIndex(of: clock.now) : nil
    }

    /// Whether today's demand follows the weekend's hours: on a weekend,
    /// and (decision 154) on a holiday.
    var isDemandWeekend: Bool {
        let day = dayIndex(of: clock.now)
        return weeklyDemand && (StationDemand.isWeekend(day: day) || holiday(onDay: day) != nil)
    }

    /// The trips station `station`, with `demand`, starts today: its daily
    /// trips, or with weekly demand today's share of its week (see
    /// ``StationDemand/trips(onDay:)``), raised by any event there (see
    /// ``demandMultiplier(at:)``) and by today's holiday (decision 154,
    /// ``holidayMultiplier``), lowered by today's weather (decision 162),
    /// rounded half up. A typhoon lowers each pair's trips after they are
    /// shared out (``keptTrips(_:from:to:typhoons:)``), so that the
    /// stations it misses draw no more than before.
    func trips(of demand: StationDemand, at station: StationID) -> Int64 {
        scaledTrips(weeklyDemand ? demand.trips(onDay: dayIndex(of: clock.now)) : demand.dailyTrips, at: station)
    }

    /// `trips` of station `station` raised by any event there and by
    /// today's holiday, lowered by today's weather, rounded half up (see
    /// ``trips(of:at:)``); those of game day `day` instead, when given.
    func scaledTrips(_ trips: Int64, at station: StationID, onDay day: Int64? = nil) -> Int64 {
        guard demandEvents != nil || disruptions != nil else { return trips }
        let counted = day ?? dayIndex(of: clock.now)
        // Without holidays or weather the network's multiplier is 1000, and
        // this is the event's rounding alone, as before them.
        let network = (1_000 + (holiday(onDay: counted)?.boost ?? 0) + transitDisruptionDemandBoost(onDay: counted))
            * (1_000 - weatherDrop(onDay: counted, at: station)) / 1_000
        let local = demandEvents != nil ? demandMultiplier(at: station, onDay: counted) : 1_000
        return (trips * local * network + 500_000) / 1_000_000
    }

    /// Each of `drawing`'s stations' ``attraction(of:at:)``, worked out
    /// once for a plan rather than once for each origin.
    func pulls(of drawing: [StationPassengers]) -> [StationID: Int64] {
        Dictionary(uniqueKeysWithValues: drawing.map { ($0.station, attraction(of: $0.demand!, at: $0.station)) })
    }

    /// How strongly station `station`, with `demand`, draws travellers
    /// today: its daily trips, raised by any event there. Only the ratios
    /// between stations count (see ``apportion(_:by:)``). A typhoon does
    /// not change them (decision 162): it cuts the trips to its stations
    /// rather than sending them to others.
    func attraction(of demand: StationDemand, at station: StationID) -> Int64 {
        demandEvents != nil ? demand.dailyTrips * demandMultiplier(at: station) : demand.dailyTrips
    }

    // MARK: - Commands

    /// Turns weekly demand on or off (item 4 of the author's order): with
    /// it, each day's trips follow the reference's weekday factors and
    /// weekends its weekend hours. Passengers already waiting stay; the
    /// next release uses the new demand.
    public mutating func setWeeklyDemand(_ enabled: Bool) {
        guard enabled != weeklyDemand else { return }
        weeklyDemand = enabled
        passengerPlan = PassengerPlanCache()
    }

    /// Turns tidal demand on or off (decision 319): with it, a home's
    /// trips leave in the morning and come back in the evening and a
    /// workplace's the other way round, far more strongly than the
    /// reference's hours, the night after 01:00 is all but empty, and each
    /// hour releases its own trips. Passengers already waiting stay; the
    /// next release uses the new hours.
    public mutating func setTidalDemand(_ enabled: Bool) {
        guard enabled != tidalDemand else { return }
        tidalDemand = enabled
        passengerPlan = PassengerPlanCache()
        // The land's stations take their home shares, or drop them.
        refreshLandDemand()
    }

    /// Selects how future passenger releases choose a service. Groups
    /// already waiting or riding keep their chosen trip or journey.
    public mutating func setPassengerRoutingMode(_ mode: PassengerRoutingMode) {
        guard mode != passengerRoutingMode else { return }
        passengerRoutingMode = mode
        passengerRouteBalances = []
        passengerPlan = PassengerPlanCache()
    }

    /// Sets the demand of station `id`, or clears it with `nil` (G1a). Free.
    ///
    /// Passengers already waiting stay: a new demand changes only the trips
    /// released from now on (see ``advance(ticks:)``).
    ///
    /// - Throws, checked in this order: ``GameError/unknownStation(_:)``,
    ///   ``GameError/invalidStationDemand`` for daily trips outside
    ///   `0...StationDemand.maximumDailyTrips`, or
    ///   ``GameError/stationDemandFromLand`` while the land sets a managed
    ///   company's ridership (Phase 6b).
    public mutating func setStationDemand(_ id: StationID, to demand: StationDemand?) throws(GameError) {
        guard station(id: id) != nil else { throw .unknownStation(id) }
        guard demand?.isValid ?? true else { throw .invalidStationDemand }
        guard !drawsDemandFromLand else { throw .stationDemandFromLand }
        passengerPlan = PassengerPlanCache()
        // Town growth (item 5) starts again from the demand set here: the
        // old start would pull it back, and its growth would be out of
        // range.
        townGrowth?.places.removeAll { $0.station == id }

        if let index = passengers.firstIndex(where: { $0.station == id }) {
            passengers[index].demand = demand
            if passengers[index].isEmpty {
                passengers.remove(at: index)
            }
        } else if demand != nil {
            var record = StationPassengers(station: id)
            record.demand = demand
            passengers.insert(record, at: passengers.firstIndex { $0.station > id } ?? passengers.count)
        }
    }

    // MARK: - Queries

    /// The demand of station `id`, or `nil` if it has none (or does not
    /// exist).
    public func stationDemand(of id: StationID) -> StationDemand? {
        passengerRecord(of: id)?.demand
    }

    /// The groups waiting at station `id`, first come first; empty if none.
    public func waitingPassengers(at id: StationID) -> [WaitingGroup] {
        passengerRecord(of: id)?.waiting ?? []
    }

    /// The conservation audit of station `id`: every passenger released
    /// there, and where they are now.
    public func passengerLedger(of id: StationID) -> PassengerLedger {
        guard let record = passengerRecord(of: id) else { return .empty }
        let waiting = passengers.reduce(Int64(0)) { sum, entry in
            entry.waiting.reduce(sum) { $0 + (($1.journey?.origin ?? entry.station) == id ? $1.count : 0) }
        }
        let riding = riders.reduce(Int64(0)) { sum, entry in
            entry.groups.reduce(sum) { $1.origin == id ? $0 + $1.count : $0 }
        }
        return record.ledger(waiting: waiting, riding: riding)
    }

    /// The trip from `origin` to `destination`: the lowest-numbered line
    /// calling at both, and the way from the origin's first call on it to
    /// the destination's first call (the reference's
    /// `metroFindStationIndexOnLine`, which takes the first index), or `nil`
    /// if no line calls at both, or they are the same station. Only same-line
    /// trips exist in G1: no transfers.
    public func passengerTrip(from origin: StationID, to destination: StationID) -> PassengerTrip? {
        guard origin != destination else { return nil }
        for line in lines where !line.isFreight {
            if let trip = Self.trip(on: line, from: origin, to: destination) { return trip }
        }
        return nil
    }

    /// The trips from `origin` to `destination` each day: the origin's
    /// daily trips shared among the stations it reaches (see
    /// ``passengerTrip(from:to:)``) that have demand, in proportion to their
    /// own daily trips, by largest remainder (ties to the lower station
    /// ID). 0 when the origin has no demand or does not reach the
    /// destination. With network routing a pair's trips also fall with its
    /// fastest route's generalized minutes (see ``PassengerCrowding``).
    public func dailyDemand(from origin: StationID, to destination: StationID) -> Int64 {
        dailyDemand(from: origin, to: destination, context: nil) { true } ?? 0
    }

    /// Decision 1250: like ``dailyDemand(from:to:)``, reusing a shared `context`
    /// from ``dailyDemandContext()`` and skipping K-shortest enumeration on
    /// non-target destinations when `precomputedMemo` has no entry; returns
    /// `nil` early if `shouldContinue()` turns `false`.
    public func dailyDemand(
        from origin: StationID,
        to destination: StationID,
        context: DailyDemandContext? = nil,
        shouldContinue: () -> Bool
    ) -> Int64? {
        guard let details = dailyDemandDetailsOrNil(
            from: origin, context: context, onlyDestination: destination, shouldContinue: shouldContinue
        ) else {
            return nil
        }
        return details.first(where: { $0.destination == destination })?.trips ?? 0
    }

    /// The trips from `origin` to `destination` in each hour of the day
    /// (24 entries, hour 0 first), which add up to
    /// ``dailyDemand(from:to:)``: the day's trips shared among the hours in
    /// proportion to ``StationDemand/dayShape`` × the origin's
    /// ``StationDemandKind/departureShape`` × the destination's
    /// ``StationDemandKind/arrivalShape``, by largest remainder (ties to the
    /// earlier hour). All zero without trips.
    public func hourlyDemand(from origin: StationID, to destination: StationID) -> [Int64] {
        hourlyDemand(of: dailyDemand(from: origin, to: destination), from: origin, to: destination)
    }

    /// Precomputes the world-wide route graph, reusable route memo (when
    /// `passengerRouteMemo.graph == graph`), tourist/extra flows, and demand
    /// multipliers once for repeated ``dailyDemands(from:context:)``,
    /// ``dailyDemand(from:to:context:shouldContinue:)``,
    /// ``hourlyDemand(of:from:to:context:)``,
    /// ``modeShiftLosses(from:context:)``, and ``modeShiftTotals(from:context:)``
    /// queries on this world snapshot (decisions 1236 and 1250).
    public func dailyDemandContext() -> DailyDemandContext {
        makeDailyDemandContext(shouldContinue: { true })!
    }

    /// Decision 1236: like ``dailyDemandContext()``, returning `nil` early if
    /// `shouldContinue()` becomes `false` before the shared context finishes.
    public func dailyDemandContext(shouldContinue: () -> Bool) -> DailyDemandContext? {
        makeDailyDemandContext(shouldContinue: shouldContinue)
    }

    private func makeDailyDemandContext(shouldContinue: () -> Bool) -> DailyDemandContext? {
        var stopped = false
        func keepsGoing() -> Bool {
            if stopped { return false }
            if !shouldContinue() {
                stopped = true
                return false
            }
            return true
        }
        guard keepsGoing() else { return nil }
        let network = passengerRoutingMode == .network
        let graph = network ? PassengerRouteGraph(world: self) : nil
        guard keepsGoing() else { return nil }
        let precomputedMemo: PassengerRouteMemo? = (graph != nil && passengerRouteMemo.graph == graph) ? passengerRouteMemo : nil
        let tourists = currentTouristFlows(graph: graph, precomputedMemo: precomputedMemo, shouldContinue: keepsGoing)
        guard keepsGoing() else { return nil }
        let typhoons = typhoonMultipliers()
        guard keepsGoing() else { return nil }
        let rivals = network ? coachRivals() : [:]
        guard keepsGoing() else { return nil }
        let classKeeps = fareClassKeeps()
        guard keepsGoing() else { return nil }
        let serviceStations = Set(stations.filter(\.operationMode.allowsService).map(\.id))
        guard keepsGoing() else { return nil }
        var attractions: [StationID: Int64] = [:]
        attractions.reserveCapacity(passengers.count)
        for record in passengers {
            guard keepsGoing() else { return nil }
            if let demand = record.demand, demand.dailyTrips > 0 {
                attractions[record.station] = attraction(of: demand, at: record.station)
            }
        }
        return DailyDemandContext(
            network: network,
            graph: graph,
            precomputedMemo: precomputedMemo,
            tourists: tourists,
            typhoons: typhoons,
            rivals: rivals,
            classKeeps: classKeeps,
            serviceStations: serviceStations,
            attractions: attractions,
            timedEvents: timedDemandEvents(onDay: dayIndex(of: clock.now)),
            isWeekend: isDemandWeekend
        )
    }

    /// The trips from `origin` to each station it reaches each day, as
    /// ``dailyDemand(from:to:)`` gives them one by one, worked out once for
    /// all of them: a station's ridership panel reads every pair, and asking
    /// pair by pair works the origin's whole share out again each time.
    /// Stations it sends no trips to are left out.
    /// Decision 1236: pass a shared `context` from ``dailyDemandContext()``
    /// when querying multiple stations on the same world snapshot.
    public func dailyDemands(from origin: StationID, context: DailyDemandContext? = nil) -> [StationID: Int64] {
        dailyDemands(from: origin, context: context) { true } ?? [:]
    }

    /// Decision 1250: like ``dailyDemands(from:context:)``, returning `nil`
    /// early if `shouldContinue()` turns `false`.
    public func dailyDemands(
        from origin: StationID,
        context: DailyDemandContext? = nil,
        shouldContinue: () -> Bool
    ) -> [StationID: Int64]? {
        guard let details = dailyDemandDetailsOrNil(
            from: origin, context: context, onlyDestination: nil, shouldContinue: shouldContinue
        ) else {
            return nil
        }
        var trips: [StationID: Int64] = [:]
        for entry in details where entry.trips > 0 {
            trips[entry.destination] = entry.trips
        }
        return trips
    }

    /// `trips` a day from `origin` to `destination` shared among the 24
    /// hours as ``hourlyDemand(from:to:)`` shares that pair's: for daily
    /// trips already read from ``dailyDemands(from:)``.
    /// Decision 1250: pass `context` from ``dailyDemandContext()`` so repeated
    /// calls reuse the precomputed tourist flows, timed events, and weekend flag.
    public func hourlyDemand(
        of trips: Int64,
        from origin: StationID,
        to destination: StationID,
        context: DailyDemandContext? = nil
    ) -> [Int64] {
        guard trips > 0, let from = stationDemand(of: origin), let to = stationDemand(of: destination) else {
            return Array(repeating: 0, count: 24)
        }
        // Decision 174: the tourists keep their own hours.
        let tourists = context?.tourists ?? currentTouristFlows()
        let extra = tourists.trips(from: origin, to: destination)
        let timed = context?.timedEvents ?? timedDemandEvents(onDay: dayIndex(of: clock.now))
        let weekend = context?.isWeekend ?? isDemandWeekend
        guard extra > 0 else { return eventHourly(trips, from: origin, from, to: destination, to, weekend: weekend, timed: timed) }
        let ordinary = eventHourly(max(0, trips - extra), from: origin, from, to: destination, to, weekend: weekend, timed: timed)
        return zip(ordinary, tourists.hourly(from: origin, to: destination)).map { $0 + $1 }
    }

    // MARK: - Derivation

    private func passengerRecord(of id: StationID) -> StationPassengers? {
        passengers.first { $0.station == id }
    }

    /// The trip on `line` from `origin` to `destination`, if it calls at
    /// both: the way from the origin's first call to the destination's.
    static func trip(on line: ServiceLine, from origin: StationID, to destination: StationID) -> PassengerTrip? {
        guard origin != destination,
              let from = line.stops.firstIndex(of: origin),
              let to = line.stops.firstIndex(of: destination),
              // Decision 149: on a line with runs, only a way and stretch
              // some run goes.
              line.runsServe(from: from, to: to)
        else { return nil }
        return PassengerTrip(line: line.id, direction: to > from ? .outbound : .inbound)
    }

    /// Whether `group`, waiting at `station`, still has its trip: its line
    /// exists, carries passengers (decision 155) unless `onFreightLines`,
    /// and still takes it that way.
    func isServed(_ group: WaitingGroup, at station: StationID,
                  checkingLeg check: ((PassengerJourneyLeg) -> Bool)? = nil, onFreightLines: Bool = false) -> Bool {
        guard let line = line(id: group.line), onFreightLines || !line.isFreight else { return false }
        if let journey = group.journey {
            guard journey.leg.from == station,
                  journey.leg.line == group.line,
                  journey.leg.direction == group.direction,
                  journey.leg.to == group.destination else { return false }
            let pending = journey.legs.dropFirst(journey.current)
            return pending.allSatisfy(check ?? { isServed($0, onFreightLines: onFreightLines) })
                && zip(pending, pending.dropFirst()).allSatisfy(connects)
        }
        // A closed station neither sends nor receives passengers.
        guard allowsService(at: station), allowsService(at: group.destination) else { return false }
        return Self.trip(on: line, from: station, to: group.destination) == group.trip
    }

    /// Whether passengers may board, alight, change or arrive at station
    /// `id` (see ``StationOperationMode/allowsService``); `false` for an
    /// unknown station.
    func allowsService(at id: StationID) -> Bool {
        station(id: id)?.operationMode.allowsService ?? false
    }

    /// Whether new passengers may set out from station `id` (see
    /// ``StationOperationMode/allowsEntry``); `false` for an unknown
    /// station.
    func allowsEntry(at id: StationID) -> Bool {
        station(id: id)?.operationMode.allowsEntry ?? false
    }

    /// Everyone waiting at station `id` leaves it, counted as abandoned at
    /// their original station (the reference's
    /// `clearStationWaitingPassengers` when a station closes).
    mutating func abandonPassengers(waitingAt id: StationID) {
        guard let index = passengers.firstIndex(where: { $0.station == id }) else { return }
        var abandoned: [StationID: Int64] = [:]
        for group in passengers[index].abandonGroups(unless: { _ in false }) {
            abandoned[group.journey?.origin ?? id, default: 0] += group.count
        }
        for origin in abandoned.keys.sorted() {
            if let record = passengers.firstIndex(where: { $0.station == origin }) {
                passengers[record].abandoned += abandoned[origin]!
            }
        }
        passengers.removeAll { $0.isEmpty }
    }

    /// Decision 504: at ``LineAcquisition/sameDayCutoff`` (04:00), as each
    /// operating day starts, everyone still waiting at any station goes
    /// home, counted as abandoned at their original station, as when a
    /// station closes (``abandonPassengers(waitingAt:)``). Nobody waits
    /// through the night; riders on board are not touched. After the
    /// hour's settlement, so the hour that ends counts who waited in it.
    mutating func sendWaitingPassengersHome(at now: GameTime) {
        let day = GameTime.secondsPerDay
        guard (now.seconds % day + day) % day == LineAcquisition.sameDayCutoff else { return }
        var abandoned: [StationID: Int64] = [:]
        for index in passengers.indices where !passengers[index].waiting.isEmpty {
            let station = passengers[index].station
            for group in passengers[index].abandonGroups(unless: { _ in false }) {
                abandoned[group.journey?.origin ?? station, default: 0] += group.count
            }
        }
        guard !abandoned.isEmpty else { return }
        for origin in abandoned.keys.sorted() {
            if let record = passengers.firstIndex(where: { $0.station == origin }) {
                passengers[record].abandoned += abandoned[origin]!
            }
        }
        passengers.removeAll { $0.isEmpty }
    }

    /// Whether `leg` is served (see ``isServed(_:)``), with whether its
    /// line's service runs from `memo` once worked out there: the journeys
    /// and headways it reads change only by a command, never within an
    /// advance.
    func isServed(_ leg: PassengerJourneyLeg, memo: inout DispatchMemo) -> Bool {
        let key = ScheduledService(line: leg.line, pattern: leg.pattern)
        let runs: Bool
        if let known = memo.scheduledServices[key] {
            runs = known
        } else {
            runs = isScheduled(leg.line, pattern: leg.pattern)
            memo.scheduledServices[key] = runs
        }
        return isServed(leg, scheduled: runs)
    }

    /// A planned ride can wait across the nightly closure, but must still
    /// have a physical journey and a service planned at some level.
    func isServed(_ leg: PassengerJourneyLeg, onFreightLines: Bool = false) -> Bool {
        isServed(leg, scheduled: isScheduled(leg.line, pattern: leg.pattern), onFreightLines: onFreightLines)
    }

    /// Whether line `id`'s service `pattern` has a journey and runs trains
    /// at some level of its window.
    private func isScheduled(_ id: LineID, pattern: Int?) -> Bool {
        var journeys: [LineID: [Int: LineJourney?]] = [:]
        return isScheduled(id, pattern: pattern, journeys: &journeys)
    }

    /// ``isScheduled(_:pattern:)``, each service's journey driven once and
    /// kept in `journeys`, by line and service (decision 614). It asked
    /// ``lineJourney(_:pattern:)`` and then ``lineHeadway(_:at:pattern:)``
    /// at each level of the line's window, which drives the service and
    /// every one before it again each time: on a big network, most of what
    /// a build command cost. The same journeys, so the same answer.
    private func isScheduled(_ id: LineID, pattern: Int?, journeys: inout [LineID: [Int: LineJourney?]]) -> Bool {
        guard let line = line(id: id), let service = line.service(pattern) else { return false }
        func kept(_ earlier: Int, _ journeys: inout [LineID: [Int: LineJourney?]]) -> LineJourney? {
            if let known = journeys[id]?[earlier] { return known }
            let journey = self.journey(of: line, service: earlier)
            journeys[id, default: [:]][earlier] = .some(journey)
            return journey
        }
        // The service's own journey first: without it, no other is driven.
        guard let own = kept(service, &journeys) else { return false }
        let driven = (0..<service).map { kept($0, &journeys) } + [Optional(own)]
        let roundTrips = driven.map { $0?.roundTripMinutes }
        let capacities = capacityProfiles(of: line, journeys: driven)
        return scheduledLevels(of: line).contains { level in
            line.services(at: level, roundTrips: roundTrips, capacities: capacities).plans[service]?.headway != nil
        }
    }

    /// ``isServed(_:)`` with `scheduled` whether the leg's service runs
    /// (see ``isScheduled(_:pattern:)``); nobody rides a freight line
    /// (decision 155) unless `onFreightLines`.
    private func isServed(_ leg: PassengerJourneyLeg, scheduled: Bool, onFreightLines: Bool = false) -> Bool {
        guard allowsService(at: leg.from), allowsService(at: leg.to),
              let line = line(id: leg.line), onFreightLines || !line.isFreight, scheduled
        else { return false }
        // Decision 535: on a ring with runs, a way round and arc some run
        // goes, across the seam as anywhere else.
        if line.isRing, line.hasRuns {
            guard leg.pattern == nil, let from = line.stops.firstIndex(of: leg.from), let to = line.stops.firstIndex(of: leg.to) else { return false }
            return line.runsServe(from: from, to: to, way: leg.direction == .outbound ? .inner : .outer)
        }
        if line.isRing {
            let direction: RingDirection = leg.direction == .outbound ? .inner : .outer
            guard line.ringWayRuns(direction), journey(of: line, service: 0, direction: direction) != nil else { return false }
            let calls = line.ringCalls(direction).map { line.stops[$0] }
            return calls.indices.contains { index in
                calls[index] == leg.from && calls.dropFirst(index + 1).contains(leg.to)
            }
        }
        // Decision 149: on a line with runs (no patterns, no station
        // twice), only a way and stretch some run goes.
        if line.hasRuns {
            guard leg.pattern == nil, let from = line.stops.firstIndex(of: leg.from), let to = line.stops.firstIndex(of: leg.to),
                  (from < to) == (leg.direction == .outbound)
            else { return false }
            return line.runsServe(from: from, to: to)
        }
        let service = (leg.pattern ?? -1) + 1
        guard (0..<line.serviceCount).contains(service) else { return false }
        let calls = line.calls(ofService: service).map { line.stops[$0] }
        let ordered = leg.direction == .outbound ? calls : Array(calls.reversed())
        return ordered.indices.contains { index in
            ordered[index] == leg.from && ordered.dropFirst(index + 1).contains(leg.to)
        }
    }

    private func scheduledLevels(of line: ServiceLine) -> [ServiceLevel] {
        var levels = serviceDay.bands.filter { line.window.contains(minuteOfDay: $0.start) }.map(\.level)
        if case .hours(let open, _) = line.window {
            levels.append(serviceDay.level(atMinuteOfDay: open))
        }
        return levels
    }

    /// The origin's daily trips to each station it reaches that has demand,
    /// by ascending station ID, leaving out those with no trips.
    func dailyDemand(from origin: StationID, context: DailyDemandContext? = nil) -> [(destination: StationID, trips: Int64, trip: PassengerTrip)] {
        dailyDemandDetails(from: origin, context: context).compactMap { $0.trips > 0 ? ($0.destination, $0.trips, $0.trip) : nil }
    }

    /// Each pair from `origin` that ``dailyDemand(from:)`` works out, with
    /// what decisions 36 and 332 took off it, those with no trips left
    /// too, by ascending station ID.
    struct DemandDetail: Equatable {
        let destination: StationID
        /// All the pair's trips, as ``dailyDemand(from:)`` gives them.
        let trips: Int64
        let trip: PassengerTrip
        /// The ordinary trips the fare kept from going (decision 36).
        let tooExpensive: Int64
        /// The ordinary trips that took a scooter or a car instead
        /// (decision 332).
        let switched: Int64
        /// The trips that rode a coach instead (decision 706).
        let byCoach: Int64
        /// The fastest route, in a network game.
        let route: PassengerRoute?
    }

    func dailyDemandDetails(
        from origin: StationID,
        context: DailyDemandContext? = nil,
        onlyDestination target: StationID? = nil,
        shouldContinue: () -> Bool = { true }
    ) -> [DemandDetail] {
        dailyDemandDetailsOrNil(
            from: origin, context: context, onlyDestination: target, shouldContinue: shouldContinue
        ) ?? []
    }

    func dailyDemandDetailsOrNil(
        from origin: StationID,
        context: DailyDemandContext? = nil,
        onlyDestination target: StationID? = nil,
        shouldContinue: () -> Bool = { true }
    ) -> [DemandDetail]? {
        var stopped = false
        func keepsGoing() -> Bool {
            if stopped { return false }
            if !shouldContinue() {
                stopped = true
                return false
            }
            return true
        }
        guard keepsGoing() else { return nil }
        // The reference releases passengers only where they may enter
        // (`metroStationAllowsEntryForLine`), for destinations that are not
        // closed (`metroStationAllowsPassengerDestination`).
        // Decision 168: in a network game a high-speed station with people
        // round it has intercity trips though its own catchment has none.
        guard let demand = stationDemand(of: origin), allowsEntry(at: origin) else { return [] }
        let network = context?.network ?? (passengerRoutingMode == .network)
        var graph = context?.graph
        let precomputedMemo = context?.precomputedMemo
        // Decision 174: the tourists' trips from here, added to its others.
        // Decision 1236: reuse the precomputed graph & tourist flows when a
        // shared context is given, and build the graph at most once even for a
        // single-station query.
        let tourists: [StationID: TouristFlows.Pair]
        if let context {
            tourists = context.tourists.pairs[origin] ?? [:]
        } else if hasPassengerExtraFlows {
            if network, graph == nil {
                guard keepsGoing() else { return nil }
                graph = PassengerRouteGraph(world: self)
            }
            tourists = currentTouristFlows(graph: graph, shouldContinue: keepsGoing).pairs[origin] ?? [:]
            guard !stopped else { return nil }
        } else {
            tourists = [:]
        }
        guard demand.dailyTrips > 0 || (network && demand.hinterland > 0) || !tourists.isEmpty else { return [] }
        if let target {
            guard origin != target,
                  let targetDemand = stationDemand(of: target),
                  targetDemand.dailyTrips > 0 || (network && targetDemand.hinterland > 0) || tourists[target] != nil,
                  context?.serviceStations.contains(target) ?? allowsService(at: target) else {
                return []
            }
        }
        if network, graph == nil {
            guard keepsGoing() else { return nil }
            graph = PassengerRouteGraph(world: self)
        }
        var searches = graph.map { PassengerRouteSearches(graph: $0) }

        func eligibleDestination(_ record: StationPassengers) -> (demand: StationDemand, weight: Int64)? {
            guard let recordDemand = record.demand,
                  recordDemand.dailyTrips > 0 || (network && recordDemand.hinterland > 0) || tourists[record.station] != nil,
                  context?.serviceStations.contains(record.station) ?? allowsService(at: record.station) else {
                return nil
            }
            let weight = recordDemand.dailyTrips > 0
                ? (context?.attractions[record.station] ?? attraction(of: recordDemand, at: record.station))
                : 0
            return (recordDemand, weight)
        }

        func routeInfo(for destination: StationID) -> (trip: PassengerTrip, fastest: PassengerRoute?)? {
            if network {
                let pair = PassengerRouteMemo.Pair(origin: origin, destination: destination)
                let choices = precomputedMemo?[pair] ?? passengerRouteChoices(from: origin, to: destination, searches: &searches!)
                guard let leg = choices.first?.route.legs.first else { return nil }
                return (PassengerTrip(line: leg.line, direction: leg.direction), choices.map(\.route).min { $0.totalMinutes < $1.totalMinutes })
            } else {
                return passengerTrip(from: origin, to: destination).map { ($0, nil) }
            }
        }

        func makeDetail(
            destination: StationID,
            destinationDemand: StationDemand,
            trip: PassengerTrip,
            share: Int64,
            route: PassengerRoute?,
            typhoons: [StationID: Int64],
            rivals: [StationID: [StationID: CoachLink]],
            classKeeps: [LineID: Int64]
        ) -> DemandDetail {
            // ``keptTrips(_:from:to:typhoons:)``, the fare's step apart.
            let left = distancedTrips(Self.typhoonTrips(share, from: origin, to: destination, multipliers: typhoons),
                                      from: origin, to: destination)
            var trips = Self.fareClassKept(faredTrips(left, from: origin, to: destination), on: trip.line, keeps: classKeeps)
            let tooExpensive = left - trips
            var switched: Int64 = 0
            var byCoach: Int64 = 0
            // Decision 168: the pair's intercity trips, kept by the minutes
            // of the way as its others are.
            var between = network ? Self.fareClassKept(
                intercityTrips(from: origin, demand, to: destination, destinationDemand, typhoons: typhoons),
                on: trip.line, keeps: classKeeps
            ) : 0
            if let minutes = route?.totalMinutes {
                // Decision 332: then some take a scooter or a car instead.
                let decayed = PassengerCrowding.decayed(trips, minutes: minutes)
                trips = modeShiftKept(decayed, from: origin, to: destination, minutes: minutes)
                switched = decayed - trips
                between = PassengerCrowding.decayed(between, minutes: minutes)
                // Decision 706: then some ride a direct coach instead.
                if let rival = rivals[origin]?[destination] {
                    let before = trips + between
                    let fast = route.map(ridesHighSpeed) ?? false
                    trips = coachKept(trips, from: origin, to: destination, minutes: minutes, highSpeed: fast, rival: rival)
                    between = coachKept(between, from: origin, to: destination, minutes: minutes, highSpeed: fast, rival: rival)
                    byCoach = before - trips - between
                }
            }
            let extra = tourists[destination]?.total ?? 0
            return DemandDetail(destination: destination, trips: trips + between + extra, trip: trip,
                                tooExpensive: tooExpensive, switched: switched, byCoach: byCoach, route: route)
        }

        let originTrips = trips(of: demand, at: origin)
        if let target {
            guard keepsGoing() else { return nil }
            guard let targetRoute = routeInfo(for: target) else { return [] }
            let targetDemand = stationDemand(of: target)!
            let share: Int64
            if originTrips == 0 {
                share = 0
            } else {
                var reached: [(destination: StationID, weight: Int64)] = []
                var targetIndex: Int?
                for record in passengers {
                    guard keepsGoing() else { return nil }
                    guard let eligible = eligibleDestination(record) else { continue }
                    if record.station == target {
                        targetIndex = reached.count
                        reached.append((record.station, eligible.weight))
                    } else {
                        let isReached: Bool
                        if network {
                            let pair = PassengerRouteMemo.Pair(origin: origin, destination: record.station)
                            if let cached = precomputedMemo?[pair] {
                                isReached = cached.first?.route.legs.first != nil
                            } else {
                                isReached = hasPassengerRouteChoice(from: origin, to: record.station, searches: &searches!)
                            }
                        } else {
                            isReached = passengerTrip(from: origin, to: record.station) != nil
                        }
                        guard isReached else { continue }
                        reached.append((record.station, eligible.weight))
                    }
                }
                guard keepsGoing() else { return nil }
                guard let targetIndex else { return [] }
                let shares = Self.apportion(originTrips, by: reached.map { farWeight($0.weight, from: origin, to: $0.destination) })
                share = shares[targetIndex]
            }
            let typhoons = context?.typhoons ?? typhoonMultipliers()
            let rivals = context?.rivals ?? (network ? coachRivals() : [:])
            let classKeeps = context?.classKeeps ?? fareClassKeeps()
            return [makeDetail(destination: target, destinationDemand: targetDemand, trip: targetRoute.trip,
                               share: share, route: targetRoute.fastest,
                               typhoons: typhoons, rivals: rivals, classKeeps: classKeeps)]
        }

        var reached: [(destination: StationID, weight: Int64, trip: PassengerTrip)] = []
        var fastest: [StationID: PassengerRoute] = [:]
        var destinations: [StationID: StationDemand] = [:]
        for record in passengers {
            guard keepsGoing() else { return nil }
            guard let eligible = eligibleDestination(record) else { continue }
            destinations[record.station] = eligible.demand
            guard let info = routeInfo(for: record.station) else { continue }
            if let route = info.fastest {
                fastest[record.station] = route
            }
            reached.append((record.station, eligible.weight, info.trip))
        }
        guard keepsGoing() else { return nil }
        let shares = Self.apportion(originTrips, by: reached.map { farWeight($0.weight, from: origin, to: $0.destination) })
        let typhoons = context?.typhoons ?? typhoonMultipliers()
        let rivals = context?.rivals ?? (network ? coachRivals() : [:])
        // Decision 1138: fewer set out on a line of dearer trains.
        let classKeeps = context?.classKeeps ?? fareClassKeeps()
        return zip(reached, shares).map { reached, share in
            makeDetail(destination: reached.destination, destinationDemand: destinations[reached.destination]!,
                       trip: reached.trip, share: share, route: fastest[reached.destination],
                       typhoons: typhoons, rivals: rivals, classKeeps: classKeeps)
        }
    }

    /// `trips` as the fare between the pair leaves them (G1c, ARCHITECTURE
    /// decision 36): times its ``FareRules/demandFactor(fare:)`` in
    /// thousandths, rounded half up, while fares change demand (the
    /// company is managed and the player has set fare rules); unchanged
    /// otherwise. The reference scales the pair's hourly rate by the same
    /// factor, so scaling the day scales every hour alike.
    func faredTrips(_ trips: Int64, from origin: StationID, to destination: StationID) -> Int64 {
        guard trips > 0, let factor = demandFactor(from: origin, to: destination) else { return trips }
        return (trips * factor + 500) / 1_000
    }

    /// `trips` shared among the 24 hours (see ``hourlyDemand(from:to:)``).
    static func hourly(_ trips: Int64, from origin: StationDemandKind, to destination: StationDemandKind,
                       weekend: Bool = false) -> [Int64] {
        hourly(trips, from: StationDemand(kind: origin, dailyTrips: 0), to: StationDemand(kind: destination, dailyTrips: 0), weekend: weekend)
    }

    /// `trips` from a station of demand `origin` to one of `destination`
    /// shared among the 24 hours. With tidal demand (decision 319) a
    /// working day keeps the stations' tidal hours
    /// (``StationDemand/departureShape(tidal:)``) and
    /// ``StationDemand/tidalDayShape``, a weekend or holiday their kinds'
    /// hours and ``StationDemand/tidalWeekendShape``.
    static func hourly(_ trips: Int64, from origin: StationDemand, to destination: StationDemand,
                       weekend: Bool = false, tidal: Bool = false) -> [Int64] {
        let tide = tidal && !weekend
        let departures = origin.departureShape(tidal: tide)
        let arrivals = destination.arrivalShape(tidal: tide)
        let day = switch (tidal, weekend) {
        case (false, false): StationDemand.dayShape
        case (false, true): StationDemand.weekendShape
        case (true, false): StationDemand.tidalDayShape
        case (true, true): StationDemand.tidalWeekendShape
        }
        let weights = (0..<24).map { day[$0] * departures[$0] * arrivals[$0] }
        return apportion(trips, by: weights)
    }

    /// `trips` a day from station `origin`, with demand `from`, to station
    /// `destination`, with demand `to`, shared among the 24 hours as
    /// ``hourly(_:from:to:weekend:tidal:)`` shares them, but for an event
    /// with hours at either end (decision 730, `timed` from
    /// ``timedDemandEvents(onDay:)``): the travellers the event brings
    /// (the trips beyond those its boost multiplied, rounded half up) set
    /// out in one wave instead, from it about half an hour after it closes
    /// and to it about half an hour before it opens. The hours add up to
    /// `trips` all the same.
    func eventHourly(_ trips: Int64, from origin: StationID, _ from: StationDemand, to destination: StationID, _ to: StationDemand,
                     weekend: Bool, timed: [StationID: DemandEvent]) -> [Int64] {
        var rest = trips
        var waves: [(trips: Int64, minute: Int64)] = []
        if let event = timed[origin], let closes = event.closes {
            let wave = Self.eventShare(of: rest, boost: event.boost)
            waves.append((wave, closes + 30))
            rest -= wave
        }
        if let event = timed[destination], let opens = event.opens {
            let wave = Self.eventShare(of: rest, boost: event.boost)
            waves.append((wave, opens - 30))
            rest -= wave
        }
        var hours = Self.hourly(rest, from: from, to: to, weekend: weekend, tidal: tidalDemand)
        // An hour's trips are released most at its start, or with tidal
        // demand at its middle (see ``releasePassengers(at:_:)``): a wave
        // on the hour goes into one hour, one on the half hour half into
        // each of the two around it.
        let offset: Int64 = tidalDemand ? 30 : 0
        for wave in waves where wave.trips > 0 {
            let centre = wave.minute - offset
            let hour = Int(centre / 60)
            if centre % 60 == 0 {
                hours[hour] += wave.trips
            } else {
                hours[hour] += wave.trips - wave.trips / 2
                hours[hour + 1] += wave.trips / 2
            }
        }
        return hours
    }

    /// The part of `trips` an event of `boost` thousandths brings: `trips`
    /// less `trips / (1 + boost)`, rounded half up.
    static func eventShare(of trips: Int64, boost: Int64) -> Int64 {
        let multiplier = 1_000 + boost
        return trips - (trips * 1_000 + multiplier / 2) / multiplier
    }

    /// `total` shared in proportion to `weights` (all non-negative) by the
    /// largest-remainder method: each share is the whole part of its
    /// quota, and the units left over go one each to the largest
    /// remainders, ties to the lower index. All zero when the weights add up
    /// to 0. The shares add up to `total` otherwise.
    ///
    /// `total` is at most ``StationDemand/maximumDailyTrips`` and every
    /// weight at most 2035 × 2923 × 2923 (decision 319's tidal hours) or
    /// 1,000,000 × 3,000 × 1,000 (an attraction drawn by decision 828's
    /// far share), so `total × weight` stays inside an `Int64`.
    static func apportion(_ total: Int64, by weights: [Int64]) -> [Int64] {
        let sum = weights.reduce(0, +)
        guard sum > 0 else { return Array(repeating: 0, count: weights.count) }
        var shares = weights.map { total * $0 / sum }
        let remainders = weights.map { total * $0 % sum }
        let left = total - shares.reduce(0, +)
        let order = weights.indices.sorted { remainders[$0] != remainders[$1] ? remainders[$0] > remainders[$1] : $0 < $1 }
        for index in order.prefix(Int(left)) {
            shares[index] += 1
        }
        return shares
    }

    // MARK: - Release

    /// Every trip that releases passengers: the flows, by ascending origin
    /// and then destination, and their hourly trips. Direct plans depend on
    /// demand and calls only; network plans also depend on physical service,
    /// its window and level. A network batch rebuilds when the service level
    /// changes and keeps the previous release's fractional OD remainders.
    struct PassengerPlan: Sendable {
        struct Choice: Sendable {
            let journey: PassengerJourney
            let weight: Int64
        }
        struct Flow: Sendable {
            /// The origin, looked up when the flow releases: a transfer may
            /// insert another station record while a batch is advancing.
            let origin: StationID
            /// Its index when the plan was built, retained for the G1 plan
            /// audit; release looks up `origin` again after transfer inserts.
            let record: Int
            let destination: StationID
            let trip: PassengerTrip
            let choices: [Choice]
        }

        let flows: [Flow]
        /// Each flow's trips in each hour of the day: 24 entries a flow, in
        /// the order of ``flows``.
        let hourly: [Int64]
    }

    /// The plan the world last worked out, if it is still current. Not game
    /// state: it is never saved, and two worlds compare equal whatever
    /// their caches hold.
    struct PassengerPlanCache: Equatable, Sendable {
        /// `nil` until worked out; then the plan, `nil` inside when no pair
        /// has trips.
        var plan: PassengerPlan??
        /// What a network plan was worked out from (see
        /// ``GameWorld/passengerPlanKey()``); `nil` for a direct plan,
        /// which every command that changes it forgets.
        var key: PassengerPlanKey?
        /// The game day the plan is for, with weekly demand; `nil` without,
        /// when every day is the same.
        var day: Int64?
        /// The sights' ratings the plan was worked out with (decision 174).
        var stars: [Int] = []
        /// The company's temples and night markets as sights (decision 361
        /// and its sequel): one built or sold changes the tourists' trips.
        var temples: [Attraction] = []
        /// The company's schools and hospitals (decision 533): one built or
        /// sold changes their riders' trips.
        var civic: [PlacedBuildingID] = []
        /// The airports' stations (decision 695): a station that starts or
        /// stops serving a terminal changes the air passengers' trips.
        var airports: [StationID?] = []
        /// The coach stops' stations (decision 706), likewise.
        var coaches: [StationID?] = []

        static func == (_: Self, _: Self) -> Bool {
            true
        }
    }

    /// What a network release plan reads: everything
    /// ``PassengerRouteGraph/init(world:)`` reads (the lines, stations with
    /// their operation modes, track network, traffic control, train lengths
    /// and each line's service level at the current minute), the stations'
    /// records and demands, the fare rules that scale demand, the demand
    /// day, weekly demand and demand events, and demand by distance and the
    /// outside connections (decision 137). A station's links between storeys
    /// (decision 1854) are not in it, as it lies in ``GameWorld`` itself:
    /// building one forgets the plan. A plan
    /// kept while its key is unchanged is exactly the plan worked out
    /// afresh (`PassengerPlanKeyTests`).
    struct PassengerPlanKey: Equatable, Sendable {
        let lines: [ServiceLine]
        let stations: [Station]
        let network: RailwayNetwork
        let trafficControl: Bool
        let trains: [TrainID]
        let trainLengths: [Int64]
        /// Each train's capacity and the service day set a path's daily
        /// capacity (see ``PassengerCrowding``).
        let trainCapacities: [Int64]
        /// Decision 1138: each train's fare class sets its line's demand.
        let trainFareClasses: [Int64]
        let serviceDay: ServiceDay
        let levels: [ServiceLevel?]
        let records: [StationID]
        let demands: [StationDemand?]
        let economyMode: EconomyMode
        let fareRules: FareRules?
        let fareBaseline: Money
        /// Weekly demand and demand events (decisions 68, 69): a plan is for
        /// one day (see ``GameWorld/demandDay``).
        let day: Int64?
        let weeklyDemand: Bool
        /// Decision 319: the tidal hours.
        let tidalDemand: Bool
        /// Decision 332: the riders who take a scooter or a car instead.
        let modeShift: ModeShift?
        let demandEvents: DemandEventSchedule?
        /// Decision 154: the holidays.
        let disruptions: Disruptions?
        /// Decision 137: each pair's share by its distance, and which
        /// stations are outside connections (their points are in
        /// ``stations``).
        let distanceDemand: Bool
        let outsideConnections: Bool
        /// Decision 828: each destination's draw by its distance.
        let farDemand: Bool
        /// Decision 174: the sights and their shops, and each one's rating
        /// with the hotels near it.
        let tourism: Tourism?
        let tourismStars: [Int]
        /// Decision 207: the legs' planned seconds and the dwells.
        let realisticOperation: Bool
        /// Decision 217: the legs' planned seconds under curve limits.
        let curveSpeedLimits: Bool
        /// Decision 400, 10i-2: each bus route's station, trips and
        /// door-to-door minutes, which the mode shift reads.
        let busFeeders: [Int64]
    }

    /// Each sight's rating now, with its hotels and sightseeing trains
    /// (empty without tourism): a plan is worked out again when a hotel
    /// goes up or comes down, or a sightseeing train starts or stops
    /// calling near a sight.
    var tourismStars: [Int] {
        guard let tourism else { return [] }
        let stops = sightseeingStops()
        return tourism.attractions.map { stars(of: $0, sightseeingStops: stops) }
    }

    /// The key of the network plan ``makePassengerPlan()`` works out now.
    /// The lines without when they last sent trains out
    /// (``ServiceLine/lastDispatch`` and the run days), which change at
    /// every departure and which no plan reads: otherwise the plan was
    /// worked out again after almost every departure.
    func passengerPlanKey() -> PassengerPlanKey {
        let planned = lines.map(\.withoutDispatchTimes)
        return PassengerPlanKey(
            lines: planned, stations: stations, network: network, trafficControl: isTrafficControlEnabled,
            trains: trains.map(\.id), trainLengths: trains.map(\.length),
            trainCapacities: trains.map(\.capacity), trainFareClasses: trains.map(\.fareClass), serviceDay: serviceDay,
            levels: serviceLevels(at: clock.now),
            records: passengers.map(\.station), demands: passengers.map(\.demand),
            economyMode: accounts.mode, fareRules: accounts.fareRules, fareBaseline: accounts.fareBaseline,
            day: demandDay, weeklyDemand: weeklyDemand, tidalDemand: tidalDemand, modeShift: modeShift, demandEvents: demandEvents, disruptions: disruptions,
            distanceDemand: distanceDemand, outsideConnections: outsideConnections, farDemand: farDemand, tourism: tourism,
            tourismStars: tourismStars, realisticOperation: realisticOperation,
            curveSpeedLimits: curveSpeedLimits,
            busFeeders: busRoutes.flatMap { [Int64($0.feeds?.rawValue ?? 0), $0.feederTrips, $0.feederMinutes] }
                + cableways.flatMap { [Int64($0.transfer?.station.rawValue ?? 0), $0.feederTrips, $0.feederMinutes] }
                + ferryRoutes.flatMap { [Int64($0.transfer?.station.rawValue ?? 0), $0.feederTrips, $0.feederMinutes] }
        )
    }

    /// Worked out from scratch (see ``dailyDemand(from:to:)`` and
    /// ``hourlyDemand(from:to:)``, which it agrees with), looking each
    /// line's first calls up once.
    func makePassengerPlan() -> PassengerPlan? {
        var memo = PassengerRouteMemo()
        return makePassengerPlan(memo: &memo)
    }

    /// The same, reusing and extending `memo`'s route choices in a network
    /// game.
    func makePassengerPlan(memo: inout PassengerRouteMemo) -> PassengerPlan? {
        if passengerRoutingMode == .network { return makeNetworkPassengerPlan(memo: &memo) }
        // Once for the plan: a Taiwanese holiday is worked out from the
        // year's days off (decision 211), too much for every pair.
        let weekend = isDemandWeekend
        let firstCalls = lines.map { line in
            var calls: [StationID: Int] = [:]
            // Decision 155: nobody rides a freight line.
            for (index, stop) in line.stops.enumerated() where calls[stop] == nil && !line.isFreight {
                calls[stop] = index
            }
            return calls
        }
        func trip(from origin: StationID, to destination: StationID) -> PassengerTrip? {
            guard origin != destination else { return nil }
            for (index, calls) in firstCalls.enumerated() {
                // Decision 149, as `Self.trip(on:from:to:)` does: on a line
                // with runs, only a way and stretch some run goes.
                if let from = calls[origin], let to = calls[destination], lines[index].runsServe(from: from, to: to) {
                    return PassengerTrip(line: lines[index].id, direction: to > from ? .outbound : .inbound)
                }
            }
            return nil
        }
        let drawing = passengers.filter { ($0.demand?.dailyTrips ?? 0) > 0 && allowsService(at: $0.station) }
        let pull = pulls(of: drawing)
        let typhoons = typhoonMultipliers()
        // Decision 730: the events with hours today.
        let timed = timedDemandEvents(onDay: dayIndex(of: clock.now))
        // Decision 174: the tourists' pairs, added to the ordinary ones.
        // Decision 533: and the riders of the company's schools and hospitals.
        let tourists = passengerExtraFlows(onDay: dayIndex(of: clock.now)) { trip(from: $0, to: $1) != nil }
        let drawingStations = Set(drawing.map(\.station))
        // Decision 1138: fewer set out on a line of dearer trains.
        let classKeeps = fareClassKeeps()
        var flows: [PassengerPlan.Flow] = []
        var hourly: [Int64] = []
        for record in passengers {
            guard let origin = record.demand, origin.dailyTrips > 0 || tourists.pairs[record.station] != nil, allowsEntry(at: record.station) else { continue }
            let touristTo = tourists.pairs[record.station].map { Set($0.keys) } ?? []
            let candidates = touristTo.isEmpty ? drawing : passengers.filter {
                $0.demand != nil && (touristTo.contains($0.station) || drawingStations.contains($0.station))
            }
            let reached = candidates.compactMap { other in trip(from: record.station, to: other.station).map { (other, $0) } }
            let shares = Self.apportion(trips(of: origin, at: record.station), by: reached.map { farWeight(pull[$0.0.station] ?? 0, from: record.station, to: $0.0.station) })
            for ((destination, trip), shared) in zip(reached, shares) {
                let trips = Self.fareClassKept(keptTrips(shared, from: record.station, to: destination.station, typhoons: typhoons),
                                               on: trip.line, keeps: classKeeps)
                let extra = tourists.trips(from: record.station, to: destination.station)
                guard trips + extra > 0 else { continue }
                flows.append(PassengerPlan.Flow(origin: record.station,
                    record: passengers.firstIndex(where: { $0.station == record.station })!,
                    destination: destination.station, trip: trip, choices: []))
                var hours = eventHourly(trips, from: record.station, origin, to: destination.station, destination.demand!, weekend: weekend, timed: timed)
                if extra > 0 { hours = zip(hours, tourists.hourly(from: record.station, to: destination.station)).map { $0 + $1 } }
                hourly += hours
            }
        }
        return flows.isEmpty ? nil : PassengerPlan(flows: flows, hourly: hourly)
    }

    /// The network plan. A pair's daily trips fall with its fastest
    /// route's generalized minutes, and its choices' weights follow their
    /// crowded costs under the plan's own daily loads (see
    /// ``PassengerCrowding``).
    private func makeNetworkPassengerPlan(memo: inout PassengerRouteMemo) -> PassengerPlan? {
        // Once for the plan, as in `makePassengerPlan(memo:)`.
        let weekend = isDemandWeekend
        // Decision 168: a high-speed station is also a place intercity
        // trips go to and set out from, whether or not its own catchment
        // has people (`pull` is 0 then: the others' ordinary trips are
        // not drawn to it).
        let drawing = passengers.filter {
            (($0.demand?.dailyTrips ?? 0) > 0 || ($0.demand?.hinterland ?? 0) > 0) && allowsService(at: $0.station)
        }
        let pull = pulls(of: drawing)
        let typhoons = typhoonMultipliers()
        // Decision 730: the events with hours today.
        let timed = timedDemandEvents(onDay: dayIndex(of: clock.now))
        let graph = PassengerRouteGraph(world: self)
        memo.use(graph)
        var searches = PassengerRouteSearches(graph: graph)
        // Decision 174: the tourists' pairs, added to the ordinary ones.
        // Decision 533: and the riders of the company's schools and hospitals.
        let tourists = passengerExtraFlows(onDay: dayIndex(of: clock.now)) { from, to in
            let pair = PassengerRouteMemo.Pair(origin: from, destination: to)
            let found = memo[pair] ?? passengerRouteChoices(from: from, to: to, searches: &searches)
            memo[pair] = found
            return !found.isEmpty
        }
        let drawingStations = Set(drawing.map(\.station))
        let rivals = coachRivals()
        // Decision 1138: fewer set out on a line of dearer trains.
        let classKeeps = fareClassKeeps()
        struct Draft {
            let origin: StationID
            let record: Int
            let destination: StationPassengers
            let demand: StationDemand
            let options: [PassengerRouteChoice]
            let journeys: [PassengerJourney]
            /// The ordinary trips, and with the tourists' all of them.
            let ordinary: Int64
            let trips: Int64
        }
        var drafts: [Draft] = []
        for (index, record) in passengers.enumerated() {
            guard let origin = record.demand, origin.dailyTrips > 0 || origin.hinterland > 0 || tourists.pairs[record.station] != nil,
                  allowsEntry(at: record.station) else { continue }
            let touristTo = tourists.pairs[record.station].map { Set($0.keys) } ?? []
            let candidates = touristTo.isEmpty ? drawing : passengers.filter {
                $0.demand != nil && (touristTo.contains($0.station) || drawingStations.contains($0.station))
            }
            let reached = candidates.compactMap { other -> (StationPassengers, [PassengerRouteChoice], [PassengerJourney])? in
                let pair = PassengerRouteMemo.Pair(origin: record.station, destination: other.station)
                let found = memo[pair] ?? passengerRouteChoices(from: record.station, to: other.station, searches: &searches)
                memo[pair] = found
                var options: [PassengerRouteChoice] = []
                var journeys: [PassengerJourney] = []
                for choice in found {
                    // A line calling twice at the same stations rides between
                    // them twice, the rides differing only in their seconds:
                    // one journey, kept once, as the first (better) choice.
                    guard let journey = PassengerJourney(origin: record.station, route: choice.route),
                          !journeys.contains(journey) else { continue }
                    options.append(choice)
                    journeys.append(journey)
                }
                return options.isEmpty ? nil : (other, options, journeys)
            }
            let shares = Self.apportion(trips(of: origin, at: record.station), by: reached.map { farWeight(pull[$0.0.station] ?? 0, from: record.station, to: $0.0.station) })
            for ((destination, options, journeys), shared) in zip(reached, shares) {
                // Decision 1138: the line the best way rides first, whose
                // train the pair's riders pay on.
                let boards = journeys[0].leg.line
                let fared = Self.fareClassKept(keptTrips(shared, from: record.station, to: destination.station, typhoons: typhoons),
                                               on: boards, keeps: classKeeps)
                let minutes = options.map(\.route.totalMinutes).min()!
                // Decision 168: the pair's intercity trips, kept by the
                // minutes of the way like its ordinary ones.
                let intercity = Self.fareClassKept(
                    intercityTrips(from: record.station, origin, to: destination.station, destination.demand!, typhoons: typhoons),
                    on: boards, keeps: classKeeps)
                // Decision 332: then some of the ordinary trips take a
                // scooter or a car instead.
                var ordinary = modeShiftKept(PassengerCrowding.decayed(fared, minutes: minutes),
                                             from: record.station, to: destination.station, minutes: minutes)
                var between = PassengerCrowding.decayed(intercity, minutes: minutes)
                // Decision 706: then some ride a direct coach instead.
                if let rival = rivals[record.station]?[destination.station] {
                    let fast = options.min { $0.route.totalMinutes < $1.route.totalMinutes }.map { ridesHighSpeed($0.route) } ?? false
                    ordinary = coachKept(ordinary, from: record.station, to: destination.station, minutes: minutes, highSpeed: fast, rival: rival)
                    between = coachKept(between, from: record.station, to: destination.station, minutes: minutes, highSpeed: fast, rival: rival)
                }
                let trips = ordinary + between
                let extra = tourists.trips(from: record.station, to: destination.station)
                guard trips + extra > 0 else { continue }
                drafts.append(Draft(origin: record.station, record: index, destination: destination,
                                    demand: origin, options: options, journeys: journeys,
                                    ordinary: trips, trips: trips + extra))
            }
        }
        // The plan's own daily loads, on the uncrowded weights.
        var used: [PassengerRouteGraph.Segment: Int64] = [:]
        for draft in drafts {
            let shares = Self.apportion(draft.trips, by: draft.options.map(\.weight))
            for (option, share) in zip(draft.options, shares) where share > 0 {
                for segment in graph.segments(of: option.route) ?? [] {
                    used[segment, default: 0] += share
                }
            }
        }
        var flows: [PassengerPlan.Flow] = []
        var hourly: [Int64] = []
        for draft in drafts {
            let weights = PassengerCrowding.crowdedWeights(draft.options, used: used, on: graph)
            let choices = zip(draft.journeys, weights).map { PassengerPlan.Choice(journey: $0.0, weight: $0.1) }
            let first = choices[0].journey.leg
            flows.append(PassengerPlan.Flow(origin: draft.origin, record: draft.record,
                destination: draft.destination.station,
                trip: PassengerTrip(line: first.line, direction: first.direction), choices: choices))
            var hours = eventHourly(draft.ordinary, from: draft.origin, draft.demand, to: draft.destination.station, draft.destination.demand!,
                                    weekend: weekend, timed: timed)
            if draft.trips > draft.ordinary {
                hours = zip(hours, tourists.hourly(from: draft.origin, to: draft.destination.station)).map { $0 + $1 }
            }
            hourly += hours
        }
        return flows.isEmpty ? nil : PassengerPlan(flows: flows, hourly: hourly)
    }

    /// One call's release: the plan, and each flow's remainder, loaded from
    /// the records at the start of the call and kept at its end.
    struct PassengerRelease {
        let plan: PassengerPlan
        var remainders: [Int64]
    }

    /// The release for a call of ``advance(ticks:)``, or `nil` when no pair
    /// has trips; works the plan out first if no current one is kept.
    mutating func passengerRelease() -> PassengerRelease? {
        // With weekly demand a plan is for one day.
        let temples = companySights().map(\.sight)
        let civic = civicRiderBuildings
        if passengerPlan.plan != nil, passengerPlan.day != demandDay || passengerPlan.stars != tourismStars || passengerPlan.temples != temples
            || passengerPlan.civic != civic || passengerPlan.airports != airportStations || passengerPlan.coaches != coachStations {
            passengerPlan = PassengerPlanCache()
        }
        if passengerPlan.plan == nil {
            passengerPlan.key = passengerRoutingMode == .network ? passengerPlanKey() : nil
            passengerPlan.day = demandDay
            passengerPlan.stars = tourismStars
            passengerPlan.temples = temples
            passengerPlan.civic = civic
            passengerPlan.airports = airportStations
            passengerPlan.coaches = coachStations
            passengerPlan.plan = .some(makePassengerPlan(memo: &passengerRouteMemo))
        }
        guard case .some(.some(let plan)) = passengerPlan.plan else { return nil }
        var remainders = Array(repeating: Int64(0), count: plan.flows.count)
        // A record's flows are together, by ascending destination, like its
        // remainders: one walk through both.
        var index = 0
        while index < plan.flows.count {
            let origin = plan.flows[index].origin
            let kept = passengers.first { $0.station == origin }!.remainders
            var next = 0
            while index < plan.flows.count, plan.flows[index].origin == origin {
                let destination = plan.flows[index].destination
                while next < kept.count, kept[next].destination < destination {
                    next += 1
                }
                if next < kept.count, kept[next].destination == destination {
                    remainders[index] = kept[next].value
                }
                index += 1
            }
        }
        return PassengerRelease(plan: plan, remainders: remainders)
    }

    /// The release phase of the basic step from `now` to the next minute:
    /// every pair adds this minute's share of its trips, interpolated
    /// between this hour's and the next hour's (the reference's
    /// `(1 − f)·R_h + f·R_{h+1}` per hour with `f` the minute's part of the
    /// hour, divided by 60), to its remainder; each whole passenger in it is
    /// released at the origin, pair by pair in ``PassengerPlan/flows``
    /// order (see ``StationPassengers/release(_:to:along:at:)``).
    ///
    /// Over any 1440 minutes in a row a pair releases exactly its daily
    /// trips: each hour's trips are counted `1830 + 1770 = 3600` times, in
    /// its own hour and the one before, so the remainder comes back to what
    /// it was.
    ///
    /// With tidal demand (decision 319) each hour's rate is its middle's,
    /// not its start's: the interpolation runs half an hour later, from the
    /// half hour before to the half hour after, so an hour releases about
    /// its own trips rather than half of the next hour's (the reference's
    /// rates came out half an hour early). The day's sum is the same.
    mutating func releasePassengers(at now: GameTime, _ release: inout PassengerRelease) {
        let minute = tidalDemand ? (now.minuteOfDay + 1_410) % 1_440 : now.minuteOfDay
        let hour = minute / 60
        let next = (hour + 1) % 24
        let into = Int64(minute % 60)
        let plan = release.plan
        let unopened = linesNotYetRunning(at: now)
        let expanded = expandedStationCapacities
        for index in plan.flows.indices {
            let share = (60 - into) * plan.hourly[24 * index + hour] + into * plan.hourly[24 * index + next]
            let total = release.remainders[index] + share
            release.remainders[index] = total % Self.releaseUnit
            let count = total / Self.releaseUnit
            if count > 0 {
                let flow = plan.flows[index]
                guard let record = passengers.firstIndex(where: { $0.station == flow.origin }) else { continue }
                let capacity = expanded.isEmpty ? StationPassengers.capacity
                    : expanded[flow.origin] ?? StationPassengers.capacity
                if flow.choices.isEmpty {
                    guard !unopened.contains(flow.trip.line) else { continue }
                    passengers[record].release(count, to: flow.destination, along: flow.trip, at: now, capacity: capacity)
                } else {
                    let shares = allocateRouteRelease(count, from: flow.origin, flow: flow)
                    for (choice, share) in zip(flow.choices, shares) where share > 0
                        && (unopened.isEmpty || !choice.journey.legs.contains(where: { unopened.contains($0.line) })) {
                        passengers[record].release(share, along: choice.journey, at: now, capacity: capacity)
                    }
                }
            }
        }
    }

    /// The lines bought today that run from tomorrow's first train
    /// (``LineAcquisition/firstServiceDay(at:)``): every run of theirs is
    /// marked done through today. Nobody sets out to ride one before it
    /// runs, or a day's riders would wait at its stations for the next
    /// morning (decision 490). Usually empty.
    func linesNotYetRunning(at now: GameTime) -> Set<LineID> {
        guard !acquisitions.isEmpty else { return [] }
        let today = GameTime.floorDivide(now.seconds, GameTime.secondsPerDay)
        var unopened: Set<LineID> = []
        for acquisition in acquisitions where acquisition.day == today {
            guard let id = acquisition.line, let line = line(id: id), !line.runDays.isEmpty,
                  line.runDays.allSatisfy({ $0 == today }) else { continue }
            unopened.insert(id)
        }
        return unopened
    }

    /// Weighted fair allocation with a saved fractional balance. It assigns
    /// this minute's whole passengers one at a time, so a succession of
    /// one-passenger releases can still use every route in proportion.
    private mutating func allocateRouteRelease(_ count: Int64, from origin: StationID,
                                                flow: PassengerPlan.Flow) -> [Int64] {
        let choices = flow.choices
        let journeys = choices.map(\.journey)
        let weights = choices.map(\.weight)
        let index = passengerRouteBalances.firstIndex { $0.origin == origin && $0.destination == flow.destination }
        var balance = index.map { passengerRouteBalances[$0] }
        if balance?.journeys != journeys || balance?.weights != weights {
            balance = PassengerRouteBalance(origin: origin, destination: flow.destination,
                journeys: journeys, weights: weights, balances: Array(repeating: 0, count: choices.count))
        }
        var state = balance!
        let shares = state.allocate(count)
        if let index { passengerRouteBalances[index] = state }
        else {
            let insert = passengerRouteBalances.firstIndex {
                ($0.origin, $0.destination) > (origin, flow.destination)
            } ?? passengerRouteBalances.count
            passengerRouteBalances.insert(state, at: insert)
        }
        return shares
    }

    /// Keeps the remainders `release` ended the call with, record by record.
    mutating func keepRemainders(of release: PassengerRelease) {
        var index = 0
        let flows = release.plan.flows
        while index < flows.count {
            let origin = flows[index].origin
            var updates: [DemandRemainder] = []
            while index < flows.count, flows[index].origin == origin {
                updates.append(DemandRemainder(destination: flows[index].destination, value: release.remainders[index]))
                index += 1
            }
            if let record = passengers.firstIndex(where: { $0.station == origin }) {
                passengers[record].updateRemainders(updates)
            }
        }
    }

    /// Makes `edit`, several track, platform and line commands, one command
    /// for the passengers (decision 275): none of its steps sends away a
    /// group waiting for a trip, or a rider, that a later step serves again;
    /// once `edit` is done, those the finished edit leaves unserved leave
    /// as after any one command (``abandonUnservedPassengers()``).
    /// Levelling a platform's stretch takes its platforms and track out
    /// and lays them again; one at a time, the step that takes the track
    /// out sent away everyone changing trains onto it. All or nothing:
    /// when `edit` throws, the world is as it was. Returns what `edit`
    /// returns.
    public mutating func editTrackAsOne<Result>(
        _ edit: (inout GameWorld) throws(GameError) -> Result
    ) throws(GameError) -> Result {
        var draft = self
        draft.trackEditDepth += 1
        let result = try edit(&draft)
        draft.trackEditDepth -= 1
        draft.abandonUnservedPassengers()
        self = draft
        return result
    }

    /// After a line's stops change or it is removed, or anything else its
    /// journey or the service it can run depends on (its track, platforms,
    /// performance, route preferences and trains): every group waiting for
    /// a trip no line takes that way any more leaves its station (see
    /// ``PassengerLedger/abandoned``), and every rider whose train no
    /// longer calls at their destination before it turns round leaves the
    /// train (see ``abandonStrandedRiders()``), so the world still loads.
    mutating func abandonUnservedPassengers() {
        // Decision 275: once, at the end of an edit made as one.
        guard trackEditDepth == 0 else { return }
        // Decision 515 continued: a line whose way now runs on mountain
        // track keeps only its mountain trains.
        releaseTrainsThatCannotClimb()
        // Decision 951: and a line on a guideway only that guideway's.
        releaseTrainsOffTheirSystem()
        // Decision 970: and a line keeps only trains its track's gauge fits.
        releaseTrainsOffTheirGauge()
        passengerPlan = PassengerPlanCache()
        abandonStrandedRiders()
        // A pair's balanced routes must still be ridable one after another,
        // as the save checks; the next release plans the pair anew.
        let walkable = self
        passengerRouteBalances.removeAll { balance in
            !balance.journeys.allSatisfy { zip($0.legs, $0.legs.dropFirst()).allSatisfy(walkable.connects) }
        }
        let world = self
        let valid = servedWaitingLegs()
        var abandoned: [StationID: Int64] = [:]
        for index in passengers.indices {
            let station = passengers[index].station
            for group in passengers[index].abandonGroups(unless: { world.isServed($0, at: station, checkingLeg: { valid.contains($0) }) }) {
                abandoned[group.journey?.origin ?? station, default: 0] += group.count
            }
        }
        for origin in abandoned.keys.sorted() {
            if let index = passengers.firstIndex(where: { $0.station == origin }) {
                passengers[index].abandoned += abandoned[origin]!
            }
        }
        passengers.removeAll { $0.isEmpty }
    }

    /// The end of ``passengerProblem()``'s answer for a group waiting for
    /// a trip no line takes that way (decision 1101: a save is not refused
    /// for it, ``sendAwayPassengersWaitingForNoTrip()``).
    static let waitingForNoTrip = "wait for a trip no line takes that way."

    /// Decision 1101: when a save is read, every group waiting for a trip
    /// no line takes that way leaves its station, counted as abandoned at
    /// its origin, as ``abandonUnservedPassengers()`` does after an edit,
    /// rather than the whole save being refused (``passengerProblem()``).
    /// The game while it runs could leave such a group behind until the
    /// next edit: 0.6.0 (157) put passengers on a stretch of a line with
    /// runs where every run going that way passes their stop, and every
    /// save made meanwhile was refused. Only what that check would refuse
    /// goes: a group at a station that no longer exists, or whose origin
    /// keeps no record, is left for it to refuse, and so is a group whose
    /// trip is wrong in any other way (``waitsForAMissingRun(_:at:)``).
    mutating func sendAwayPassengersWaitingForNoTrip() {
        let world = self
        let valid = servedWaitingLegs(onFreightLines: true)
        var abandoned: [StationID: Int64] = [:]
        for index in passengers.indices {
            let station = passengers[index].station
            guard world.station(id: station) != nil else { continue }
            for group in passengers[index].abandonGroups(unless: { group in
                let origin = group.journey?.origin ?? station
                return !world.passengers.contains { $0.station == origin }
                    || !world.waitsForAMissingRun(group, at: station)
                    || world.isServed(group, at: station, checkingLeg: { valid.contains($0) }, onFreightLines: true)
            }) {
                abandoned[group.journey?.origin ?? station, default: 0] += group.count
            }
        }
        for origin in abandoned.keys.sorted() {
            if let index = passengers.firstIndex(where: { $0.station == origin }) {
                passengers[index].abandoned += abandoned[origin]!
            }
        }
        // Decision 2194: as ``abandonUnservedPassengers()`` does, so what is
        // read can be saved and read again.
        passengers.removeAll { $0.isEmpty }
    }

    /// Decision 1101: whether `group`, waiting at `station`, has a trip
    /// that is sound in every way but one: a leg still to ride is on a line
    /// with runs (not a ring) between two of its stops, the way they lie,
    /// and no run that way calls at both (``ServiceLine/runsServe(from:to:)``).
    /// Only such a group leaves when a save is read; anything else wrong
    /// with a group still has the save refused.
    func waitsForAMissingRun(_ group: WaitingGroup, at station: StationID) -> Bool {
        func missingRun(_ line: LineID, _ direction: LineDirection, _ from: StationID, _ to: StationID) -> Bool {
            guard let line = self.line(id: line), line.hasRuns, !line.isRing,
                  let start = line.stops.firstIndex(of: from), let end = line.stops.firstIndex(of: to),
                  start != end, (end > start) == (direction == .outbound) else { return false }
            return !line.runsServe(from: start, to: end)
        }
        guard let journey = group.journey else {
            return missingRun(group.line, group.direction, station, group.destination)
        }
        guard journey.leg.from == station, journey.leg.line == group.line,
              journey.leg.direction == group.direction, journey.leg.to == group.destination else { return false }
        return journey.legs.dropFirst(journey.current).contains { missingRun($0.line, $0.direction, $0.from, $0.to) }
    }

    /// Validate each distinct planned leg once, even with a full station's
    /// thousands of minute groups. Legacy direct queues need no graph work.
    /// Whether a leg's service runs (``isScheduled(_:pattern:)``, which works
    /// out the service's journey) is worked out once per service, not once
    /// per leg: many legs share one.
    func servedWaitingLegs(onFreightLines: Bool = false) -> Set<PassengerJourneyLeg> {
        let pending = Set(passengers.flatMap(\.waiting).flatMap { group in
            group.journey.map { Array($0.legs.dropFirst($0.current)) } ?? []
        })
        var scheduled: [ScheduledService: Bool] = [:]
        // Decision 614: a line's services share their journeys.
        var journeys: [LineID: [Int: LineJourney?]] = [:]
        return Set(pending.filter { leg in
            let key = ScheduledService(line: leg.line, pattern: leg.pattern)
            let runs = scheduled[key] ?? isScheduled(leg.line, pattern: leg.pattern, journeys: &journeys)
            scheduled[key] = runs
            return isServed(leg, scheduled: runs, onFreightLines: onFreightLines)
        })
    }

    mutating func reindexPassengerJourneys(on line: LineID, removing pattern: Int) {
        var abandoned: [StationID: Int64] = [:]
        for index in passengers.indices {
            for group in passengers[index].reindexJourneys(on: line, removing: pattern) {
                abandoned[group.journey!.origin, default: 0] += group.count
            }
        }
        for index in riders.indices {
            riders[index].groups = riders[index].groups.compactMap { group in
                guard let journey = group.journey else { return group }
                guard let updated = journey.reindexed(on: line, removing: pattern, riding: true) else {
                    abandoned[group.origin, default: 0] += group.count
                    return nil
                }
                return RidingGroup(origin: group.origin, destination: group.destination,
                    count: group.count, journey: updated)
            }
        }
        riders.removeAll { $0.groups.isEmpty }
        for origin in abandoned.keys.sorted() {
            let index = passengers.firstIndex { $0.station == origin }!
            passengers[index].abandoned += abandoned[origin]!
        }
        // Decision 2194: a station where only transfers waited keeps no
        // record of nothing, which a save refuses.
        passengers.removeAll { $0.isEmpty }
        passengerRouteBalances.removeAll { balance in
            balance.journeys.contains { journey in
                journey.legs.contains { $0.line == line && ($0.pattern ?? -1) >= pattern }
            }
        }
    }

    // MARK: - Validation

    /// Why the passengers break a G1a rule, or `nil`. ``StationPassengers``'
    /// decoder has checked each record on its own.
    ///
    /// Records are by ascending station, each of an existing station; every
    /// group waits for an existing line that takes its trip that way, and
    /// was released before now; every remainder is for another
    /// existing station.
    func passengerProblem() -> String? {
        guard zip(passengers, passengers.dropFirst()).allSatisfy({ $0.station < $1.station }) else {
            return "Passenger records must be listed once each, by ascending station."
        }
        // A save from before passengers waiting for a line were sent away
        // when it became a freight line may still hold them: it loads, no
        // freight train takes them on, and the next command that checks the
        // waiting (`abandonUnservedPassengers`) sends them away.
        let valid = servedWaitingLegs(onFreightLines: true)
        for record in passengers {
            let id = record.station.rawValue
            guard station(id: record.station) != nil else { return "Passengers wait at station \(id), which does not exist." }
            // Decision 506: an expanded station holds more; decision 1854,
            // so does one with links between storeys.
            guard record.waitingCount <= stationCapacity(of: record.station) else { return "More passengers wait at station \(id) than it holds." }
            if let day = record.lastFullDay, day > clock.now.seconds / 86_400 {
                return "Station \(id) was full on a day still to come."
            }
            for group in record.waiting {
                guard isServed(group, at: record.station, checkingLeg: { valid.contains($0) }, onFreightLines: true) else {
                    return "Passengers at station \(id) \(Self.waitingForNoTrip)"
                }
                if let journey = group.journey,
                   !passengers.contains(where: { $0.station == journey.origin && $0.released > 0 }) {
                    return "A transfer group at station \(id) has no releasing origin."
                }
                // The step from minute T releases at T and ends at T + 1.
                guard group.since < clock.now else { return "Passengers at station \(id) were released at or after the current minute." }
            }
            for remainder in record.remainders {
                guard remainder.destination != record.station, station(id: remainder.destination) != nil else {
                    return "Station \(id) keeps a remainder for a station it cannot send passengers to."
                }
            }
        }
        guard zip(passengerRouteBalances, passengerRouteBalances.dropFirst()).allSatisfy({
            ($0.origin, $0.destination) < ($1.origin, $1.destination)
        }) else { return "Route balances must be listed once per OD pair, in order." }
        for balance in passengerRouteBalances {
            guard passengerRoutingMode == .network,
                  balance.origin != balance.destination,
                  station(id: balance.origin) != nil, station(id: balance.destination) != nil,
                  (1...3).contains(balance.journeys.count),
                  Set(balance.journeys).count == balance.journeys.count,
                  balance.weights.count == balance.journeys.count,
                  balance.balances.count == balance.journeys.count,
                  balance.weights.allSatisfy({ (1...10_000).contains($0) }),
                  balance.journeys.allSatisfy({ $0.current == 0 && $0.origin == balance.origin && $0.destination == balance.destination }),
                  // Each next ride starts where the last ends, or a walk
                  // away, as for those riding and waiting.
                  balance.journeys.allSatisfy({ zip($0.legs, $0.legs.dropFirst()).allSatisfy(connects) })
            else { return "An OD route balance is invalid." }
            let sum = balance.weights.reduce(Int64(0), +)
            guard balance.balances.allSatisfy({ (-sum...sum).contains($0) }),
                  balance.balances.reduce(0, +) == 0 else { return "An OD route balance is invalid." }
        }
        return nil
    }
}
