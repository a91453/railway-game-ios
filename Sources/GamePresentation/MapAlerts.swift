import GameCore

// What needs the player, on the map where it is (ARCHITECTURE decision
// 109, UI/UX step UX-5c): a crowded station, or a line with no train to
// run it, shows a small bubble over its station, and a tap on the bubble
// goes to it. Unciv folds its notices to an edge; the reference's `Ci/` posts crowding
// as a notice with a cooldown (`emitCrowdAndFullTrainNotices`). Here the
// bubbles are derived from the world. Decision 1312 keeps only a session's
// read IDs, and only while the corresponding cause is present.

/// Something on the map that needs the player.
public struct MapAlert: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        /// Half the station's room for waiting passengers or more is
        /// taken (``StationPassengers/capacity``).
        case crowded(waiting: Int64)
        /// The station's room is full: passengers arriving now leave.
        case full(waiting: Int64)
        /// The line has no trains, or lacks some of its scheduled fleet
        /// (see ``MapAlert/fleetShortfall``). Both lead to the same staffing page.
        case lineWithoutTrains(LineID)
        /// The line has lost money on each of the last seven days
        /// (decision 179).
        case lineLosingMoney(LineID)
        /// The town round the station was short of building materials at
        /// the last midnight and grew slowly (decision 158).
        case materialsShort
        /// The train is in a deadlock under traffic control: it waits for
        /// track only trains waiting with it hold (decision 184; Stage V2's
        /// ``GameWorld/deadlockedTrains()``). Over its head.
        case trainStuck(TrainID)
        /// A sight of four stars or more has no station within reach
        /// (decisions 174 and 184), once the company runs a line. Over it.
        case sightWithoutStation(AttractionID)
        /// A challenge is lost when the cash stays below zero this many
        /// more days (decisions 175 and 184). Over the first station.
        case insolvency(days: Int64)

        /// Keep acknowledged operational alerts in the badge. The existing
        /// freight, sightseeing and financial warnings stay on the map.
        public var foldsWhenRead: Bool {
            switch self {
            case .trainStuck, .crowded, .full, .lineWithoutTrains: true
            case .lineLosingMoney, .materialsShort, .sightWithoutStation, .insolvency: false
            }
        }
    }

    public let kind: Kind
    /// The station the bubble stands over, or `nil` for a train's or a
    /// sight's.
    public let station: StationID?
    /// Where it stands.
    public let location: PlanPoint
    /// Only the partially staffed case. Its figures, like a station's
    /// waiting count, do not identify an incident or price a later tap.
    public fileprivate(set) var fleetShortfall: LineTrainShortfall?

    /// What the bubble is about, whatever it says now (decision 184,
    /// later): the kind of worry and the station, line, train or sight it
    /// is over. The waiting count, the days left and where a train's head
    /// is are left out, so a bubble whose figure changes stays the same
    /// bubble on the map instead of popping up again at every tick; a
    /// crowded station that fills stays one bubble too.
    public struct ID: Hashable, Sendable {
        enum Subject: Hashable, Sendable {
            case waiting, lineWithoutTrains(LineID), lineLosingMoney(LineID), materialsShort
            case trainStuck(TrainID), sightWithoutStation(AttractionID), insolvency
        }

        let subject: Subject
        let station: StationID?
    }

    public var id: ID {
        let subject: ID.Subject = switch kind {
        case .crowded, .full: .waiting
        case .lineWithoutTrains(let line): .lineWithoutTrains(line)
        case .lineLosingMoney(let line): .lineLosingMoney(line)
        case .materialsShort: .materialsShort
        case .trainStuck(let train): .trainStuck(train)
        case .sightWithoutStation(let sight): .sightWithoutStation(sight)
        case .insolvency: .insolvency
        }
        return ID(subject: subject, station: station)
    }

    public init(kind: Kind, station: StationID?, location: PlanPoint) {
        self.kind = kind
        self.station = station
        self.location = location
    }

    /// What the bubble says, short.
    public func text(in language: DisplayLanguage, lineName: String? = nil, subject: String? = nil) -> String {
        if let fleetShortfall {
            let trains = language.text("Trains", "列車")
            let count = "\(trains) \(fleetShortfall.assigned)/\(fleetShortfall.wanted)"
            return lineName.map { "\($0) · \(count)" } ?? count
        }
        return switch kind {
        case .crowded(let waiting):
            language.text("Crowded · \(waiting.groupedText)", "擁擠 · \(waiting.groupedText) 人")
        case .full:
            language.text("Full", "滿了")
        case .lineWithoutTrains:
            language.text("\(lineName ?? "Line"): no trains", "\(lineName ?? "路線")：沒有列車")
        case .lineLosingMoney:
            language.text("\(lineName ?? "Line"): losing money", "\(lineName ?? "路線")：連續虧損")
        case .materialsShort:
            language.text("Short of building materials", "缺建材")
        case .trainStuck:
            language.text("\(subject ?? "Train"): stuck", "\(subject ?? "列車")：卡住了")
        case .sightWithoutStation:
            language.text("\(subject ?? "Sight"): no station", "\(subject ?? "景點")：沒有車站")
        case .insolvency(let days):
            insolvencyCountdownText(days, in: language)
        }
    }
}

/// Decision 1312. Only the identifiers of incidents seen in this session.
/// Camera movement, the bubble limit and a changed head count do not end one.
public struct MapAlertReadState: Equatable, Sendable {
    private var read: Set<MapAlert.ID> = []

    public init() {}

    public var isEmpty: Bool { read.isEmpty }

    public func isRead(_ id: MapAlert.ID) -> Bool { read.contains(id) }

    public mutating func markRead(_ id: MapAlert.ID) {
        read.insert(id)
    }

    /// Always pass the whole session's snapshot, including off-screen alerts.
    public mutating func reconcile(with active: [MapAlert]) {
        read.formIntersection(active.lazy.map(\.id))
    }

    private func order(_ alert: MapAlert) -> (Int, Int, Int, Int) {
        let station = alert.station?.rawValue ?? 0
        let subject = switch alert.kind {
        case .trainStuck(let id): id.rawValue
        case .lineWithoutTrains(let id), .lineLosingMoney(let id): id.rawValue
        case .sightWithoutStation(let id): id.rawValue
        case .crowded, .full, .materialsShort, .insolvency: station
        }
        // MapClutter numbers the most severe cause zero.
        return (MapClutter.urgency(alert.kind), isRead(alert.id) ? 1 : 0, subject, station)
    }

    /// Swift's stable sort puts full before crowded even when the earlier
    /// snapshot was crowded. Keep the first occurrence of each stable ID.
    public func ordered(_ alerts: [MapAlert]) -> [MapAlert] {
        ordered(alerts, by: \.self)
    }

    private func ordered<Element>(_ items: [Element], by alert: KeyPath<Element, MapAlert>) -> [Element] {
        guard items.count > 1 else { return items }
        var seen: Set<MapAlert.ID> = []
        return items.sorted { order($0[keyPath: alert]) < order($1[keyPath: alert]) }
            .filter { seen.insert($0[keyPath: alert].id).inserted }
    }

    /// Acknowledged operational problems remain reachable in the badge.
    /// Keep the usual map behaviour for freight, sightseeing and finance.
    public func arrange(_ bubbles: [MapMarks.Bubble], markedSights: Set<AttractionID>, limit: Int)
        -> (onMap: [MapClutter.Group], folded: [MapMarks.Bubble]) {
        let sorted = ordered(bubbles, by: \.alert)
        let candidates = sorted.filter { !$0.alert.kind.foldsWhenRead || !isRead($0.alert.id) }
        let groups = MapClutter.arrange(candidates, markedSights: markedSights, limit: limit).onMap
        // Grouping can reorder ties in the overflow list. Take the remainder
        // from the original order, excluding sights already marked on the map.
        let shown = Set(groups.map { $0.top.alert.id })
        let folded = sorted.filter { bubble in
            if case .sightWithoutStation(let id) = bubble.alert.kind, markedSights.contains(id) { return false }
            return !shown.contains(bubble.alert.id)
        }
        return (groups, folded)
    }
}

extension GameWorld {
    /// The bubbles the map shows (decision 109): each station whose
    /// waiting passengers fill half its room or more, and the first stop
    /// of each line without a train, its own or its patterns'. Urgent
    /// alerts first, then subject ID. A crowded first stop gets both.
    public func mapAlerts() -> [MapAlert] {
        var alerts: [MapAlert] = []
        // Worked out for every frame the map draws: the counts in one pass,
        // not a search of the records for each station.
        let counts = MapLayers.waitingPassengerCounts(in: self)
        for station in stations {
            let waiting = counts[station.id] ?? 0
            // Decision 506: an expanded station holds more; decision 1854,
            // so does one with escalators.
            let capacity = station.capacity + undergroundCapacity(of: station.id)
            if waiting >= capacity {
                alerts.append(MapAlert(kind: .full(waiting: waiting), station: station.id, location: station.location))
            } else if waiting * 2 >= capacity {
                alerts.append(MapAlert(kind: .crowded(waiting: waiting), station: station.id, location: station.location))
            }
        }
        for line in lines where line.trains.isEmpty && line.patterns.allSatisfy({ $0.trains.isEmpty }) {
            guard let first = line.stops.first, let station = station(id: first) else { continue }
            alerts.append(MapAlert(kind: .lineWithoutTrains(line.id), station: first, location: station.location))
        }
        // Decision 179: a line that has lost money a week running.
        for line in lines where lineLosingMoney(line.id) {
            guard let first = line.stops.first, let station = station(id: first) else { continue }
            alerts.append(MapAlert(kind: .lineLosingMoney(line.id), station: first, location: station.location))
        }
        // Decision 158: then the stations short of building materials.
        for id in freight?.lastShort ?? [] {
            guard let station = station(id: id) else { continue }
            alerts.append(MapAlert(kind: .materialsShort, station: id, location: station.location))
        }
        return MapAlertReadState().ordered(alerts)
    }

    /// The bubbles decision 184 adds, after ``mapAlerts()``: each train in
    /// a deadlock or waiting for a train standing still (decision 497,
    /// P2-7), each train with no way on, or waiting for a depot siding
    /// while another train waits for it (``GameWorld/heldDeparture(of:)``,
    /// decision 1270), lines short of trains, each sight of ``alertedSightStars`` or more without a
    /// station once a passenger line runs, and a challenge's days left in
    /// the red. Apart from ``mapAlerts()``, which the station master asks
    /// at every step: a deadlock is worked out from every waiting train.
    public func situationAlerts() -> [MapAlert] {
        let (held, waits) = heldDeparturesAndRouteWaits()
        return situationAlerts(held: held, waits: waits)
    }

    /// Decision 1254: ``situationAlerts()`` from precomputed ``heldDepartures()``
    /// and ``routeWaits()`` so callers (such as a loop tick or initial background
    /// load) never compute ``trafficPlan`` or ``routeWaits()`` twice.
    func situationAlerts(held: [TrainID: HeldDeparture], waits: [RouteWait]) -> [MapAlert] {
        var alerts: [MapAlert] = []
        // Decision 497 (P2-7): also each train waiting for one that will
        // not move off by itself (``standingStill(_:)``), which is not a
        // deadlock but waits as long.
        var stuck: Set<TrainID> = []
        for wait in waits where wait.isDeadlocked || standingStill(wait.holder, held: held[wait.holder]) != nil {
            guard let head = bodyPath(of: wait.train).first else { continue }
            stuck.insert(wait.train)
            alerts.append(MapAlert(kind: .trainStuck(wait.train), station: nil, location: PlanPoint(x: head.x, y: head.y)))
        }
        // And each train held by no train but by the track or a full
        // depot (``GameWorld/heldDeparture(of:)``), by ascending ID.
        // Under traffic control, `waits` already names every train with
        // `trainHoldingRoute(of:) != nil`; without traffic control,
        // `trainHoldingRoute(of:)` is always `nil`.
        //
        // Decision 1270: a train waiting for a depot siding, only while
        // another train waits for it. One in nobody's way stands where
        // it is for the night as on a siding (two depots of 15 sidings
        // keep the Kyushu Shinkansen's 20 sets, so five stand at
        // platforms every night), and its bubble called it stuck for
        // hours, which at 60× or faster also slowed the game to 10×
        // (decision 1206). Its card still says what it waits for.
        let heldByTrain: Set<TrainID> = isTrafficControlEnabled ? Set(waits.map(\.train)) : []
        let inTheWay = Set(waits.map(\.holder))
        for id in held.keys.sorted() where !stuck.contains(id) && !heldByTrain.contains(id) {
            if case .depotFull? = held[id], !inTheWay.contains(id) { continue }
            guard let head = bodyPath(of: id).first else { continue }
            alerts.append(MapAlert(kind: .trainStuck(id), station: nil, location: PlanPoint(x: head.x, y: head.y)))
        }
        // Decision 1312: the line page's capacity-limited shortfall can
        // require a journey search. Keep it with the background readings,
        // out of mapAlerts() and the station master's per-step advice.
        for line in lines where !line.isRing && !line.trains.isEmpty {
            guard ServiceLevel.allCases.contains(where: {
                line.targetHeadways[$0] != nil || line.trainsInService[$0] > line.trains.count
            }), let shortage = lineTrainShortfall(line.id),
               let first = line.stops.first, let station = station(id: first) else { continue }
            var alert = MapAlert(kind: .lineWithoutTrains(line.id), station: first, location: station.location)
            alert.fleetShortfall = shortage
            alerts.append(alert)
        }
        if let tourism, lines.contains(where: { !$0.isFreight }) {
            // The rating with its hotels (``stars(of:)``), as the panel shows it.
            for sight in tourism.attractions where stars(of: sight) >= Self.alertedSightStars && attractionStation(of: sight.id) == nil {
                alerts.append(MapAlert(kind: .sightWithoutStation(sight.id), station: nil, location: sight.point))
            }
        }
        if let days = insolvencyCountdown, let first = stations.first {
            alerts.append(MapAlert(kind: .insolvency(days: days), station: first.id, location: first.location))
        }
        return alerts
    }

    /// The rating from which a sight without a station shows on the map,
    /// in hundredths of a star: the ones worth a line, not all of them.
    public static let alertedSightStars = 400
}

/// A destination and an optional price, resolved together at tap time.
/// An alert never contains a command, a loan offer or a saved quote.
public struct MapAlertNavigationIntent: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case train(TrainID)
        case station(StationID, StationPanelGroup)
        case line(LineID)
        case sight(AttractionID)
        case loans(StationID)
    }

    public let target: Target
    public let location: PlanPoint
    public let cost: Money?
    public let cashShortfall: Money

    fileprivate enum Quote: Equatable, Sendable {
        case expansion(StationExpansion, price: Money)
        case staffing(LineStaffingPlan)
        case additionalTrains(LineTrainShortfall)

        var price: Money {
            switch self {
            case .expansion(_, let price): price
            case .staffing(let plan): plan.cost
            case .additionalTrains(let shortage): shortage.cost
            }
        }

        func title(in language: DisplayLanguage) -> String {
            switch self {
            case .expansion(let step, _): step.title(in: language)
            case .staffing(let plan): language.text("Every \(plan.headway) min", "每 \(plan.headway) 分")
            case .additionalTrains(let shortage): shortage.title(in: language)
            }
        }
    }

    private let quote: Quote?

    fileprivate init(_ target: Target, at location: PlanPoint, in world: GameWorld, quote: Quote? = nil) {
        self.target = target
        self.location = location
        self.quote = quote
        cost = quote?.price
        guard let cost, !world.economy.canAfford(cost) else {
            cashShortfall = .zero
            return
        }
        let (gap, overflow) = cost.amount.subtractingReportingOverflow(world.economy.balance.amount)
        cashShortfall = Money(overflow ? .max : gap)
    }

    fileprivate func shortfallText(in language: DisplayLanguage) -> String? {
        guard let quote, cashShortfall > .zero else { return nil }
        // A conversion to whole yen can hide the last cent.
        let short = cashShortfall.centsText == Money.zero.centsText
            ? cashShortfall.centsText(in: .twd) : cashShortfall.centsText
        return quote.title(in: language) + " · " + language.text("\(short) short of the price.", "還差 \(short)。")
    }
}

extension MapAlert {
    /// A background reading can outlive a vehicle, a stop or an entire line.
    /// Resolve IDs and positions in the current world before changing any UI.
    public func navigationIntent(in world: GameWorld) -> MapAlertNavigationIntent? {
        switch kind {
        case .trainStuck(let id):
            guard world.train(id: id) != nil, let head = world.bodyPath(of: id).first else { return nil }
            return .init(.train(id), at: PlanPoint(x: head.x, y: head.y), in: world)
        case .crowded, .full, .materialsShort, .insolvency:
            guard let station, let stop = world.station(id: station) else { return nil }
            if case .insolvency = kind { return .init(.loans(station), at: stop.location, in: world) }
            if case .materialsShort = kind { return .init(.station(station, .freight), at: stop.location, in: world) }
            let step = world.nextStationExpansion(of: station)
            return .init(.station(station, .riders), at: stop.location, in: world, quote: step.map {
                .expansion($0, price: world.ruleModifiers.constructionCost($0.price))
            })
        case .lineWithoutTrains(let id), .lineLosingMoney(let id):
            guard let line = world.line(id: id), let first = line.stops.first,
                  let stop = world.station(id: first) else { return nil }
            var quote: MapAlertNavigationIntent.Quote?
            if case .lineWithoutTrains = kind {
                if line.assignedTrains.isEmpty {
                    // The line page opens at ten minutes, default stock, one car.
                    quote = world.lineStaffingPlan(id, headway: 10).map { .staffing($0) }
                } else {
                    quote = world.lineTrainShortfall(id).map { .additionalTrains($0) }
                }
            }
            return .init(.line(id), at: stop.location, in: world, quote: quote)
        case .sightWithoutStation(let id):
            guard let sight = world.attraction(id: id) else { return nil }
            return .init(.sight(id), at: sight.point, in: world)
        }
    }
}

/// The bubbles ``GameSession/situationAlerts`` worked out, and for what.
struct SituationAlertsMemo {
    let revision: Int
    let period: Int64
    let alerts: [MapAlert]
}

extension GameSession {
    /// How long ``situationAlerts`` keeps its bubbles while game time runs
    /// and no command changes the world: ten game minutes, a second at the
    /// normal speed.
    nonisolated static let situationAlertsPeriod: Int64 = 10 * 60

    /// ``GameWorld/situationAlerts()``, as the map draws them: worked out
    /// again after a command (``commandRevision``, off the main actor since
    /// decision 497's P2-3) and every
    /// ``situationAlertsPeriod`` of game time, not at every tick and every
    /// read. The deadlock search behind a stuck train's bubble asks a route
    /// of every waiting train: tens of milliseconds a time on the
    /// real-world demo, read twice a frame and ten frames a second. The
    /// game loop's tick works them out off the main actor with the world
    /// it made (``GameSession/LoopTick/work()``): the bought Sanying
    /// Line's took some 70–100 ms in Linux release, at every tick at 6000×.
    public var situationAlerts: [MapAlert] {
        let period = world.clock.now.seconds / Self.situationAlertsPeriod
        if let memo = situationAlertsMemo, memo.revision == commandRevision, memo.period == period {
            return memo.alerts
        }
        // Decision 497 (P2-3): after a command, the last bubbles until the
        // new ones, worked out off the main actor, are in (tens of ms on a
        // large network, at every tap while building, pausing or undoing).
        if let memo = situationAlertsMemo, memo.revision != commandRevision {
            workOutSituationAlertsOffTheMainActor()
            return memo.alerts
        }
        // Decision 1254: in live app sessions, initial save-open evaluation
        // and period rollovers without a precomputed tick also run off the
        // main actor so opening a large save never stalls the UI thread.
        if worksOutInitialMapReadsOffTheMainActor {
            workOutSituationAlertsOffTheMainActor()
            return situationAlertsMemo?.alerts ?? []
        }
        let alerts = world.situationAlerts()
        situationAlertsWorkedOut += 1
        situationAlertsMemo = SituationAlertsMemo(revision: commandRevision, period: period, alerts: alerts)
        return alerts
    }

    /// Select and centre the live target. The caller opens its panel.
    public func jump(to alert: MapAlert) -> MapAlertNavigationIntent? {
        guard let intent = alert.navigationIntent(in: world) else { return nil }
        switch intent.target {
        case .train(let train):
            goToTrain(train)
        case .station(let station, let group):
            selectStation(station)
            if group == .riders { centreAlert(at: intent.location) }
        case .line(let line):
            openLine(line)
            centreAlert(at: intent.location)
        case .sight:
            centreAlert(at: intent.location)
        case .loans(let station):
            selectStation(station)
        }
        if let text = intent.shortfallText(in: language) {
            // The panel shows the same banner the map announces to VoiceOver.
            // A preview is not a failed purchase to record in the news.
            let previous = isMessageKeptOutOfNews
            isMessageKeptOutOfNews = true
            message = StatusMessage(kind: .failure, text: text, fundsNeeded: intent.cost)
            isMessageKeptOutOfNews = previous
        }
        return intent
    }

    private func centreAlert(at point: PlanPoint) {
        if isFollowingVehicle { stopFollowingTrain() }
        lookAt(point)
    }

    /// The guardrail and 3D map ask only whether the lines panel should open.
    @discardableResult
    public func respond(to alert: MapAlert) -> Bool {
        if case .line? = jump(to: alert)?.target { return true }
        return false
    }
}
