import GameCore

extension PlayerCommand {
    /// An edit from a panel or a tool other than the network tool's track
    /// (ARCHITECTURE decision 193, later): the `GameWorld` command it is,
    /// with the values the panel worked out for it, so the command log keeps
    /// it and a replay makes it again. Each does what its function's
    /// closure did before; ``GameSession/apply(_:to:)`` runs it.
    ///
    /// Written with GameCore's own coding of its values (a train's
    /// performance, a timetable, fare rules…): a refused edit's value that
    /// a world cannot hold does not read back, and the replay stops there
    /// (``CommandLog/Entry``).
    public enum Edit: Hashable, Sendable, Codable {
        // MARK: The company
        case setTrafficControl(Bool)
        /// Switches take time to throw (decision 756).
        case setSwitchInterlocking(Bool)
        case setDisruptions(Disruptions?)
        /// Decision 2257: the world's money rules (decision 1800), and the
        /// deeper economy (decision 1802) with what its contracts are drawn
        /// from and its region's multiplier.
        case setWorldRules(WorldRuleModifiers)
        case setEconomyDepth(Bool, seed: UInt32, regionMultiplier: Int64)
        case acceptGovernmentContract(Int)
        case declineGovernmentContract(Int)
        case setPassengerRoutingMode(PassengerRoutingMode)
        case setEconomyMode(EconomyMode)
        case setFareRules(FareRules)
        /// The day pass's price, or none on sale (decision 324).
        case setDayPass(Money?)
        case borrow(Money)
        case repayLoan(Money)
        /// A term loan signed for a number of years (decision 715).
        case takeTermLoan(Money, years: Int64)
        /// A term loan, by its ID, paid back before it falls due.
        case repayTermLoanEarly(Int64)
        case setServiceDay(ServiceDay)

        // MARK: Trains
        case purchaseTrain(name: String)
        case sellTrain(TrainID)
        /// A train on no line stopped, taken off the track and sold
        /// (decision 327: the fleet list's and the map's sale).
        case sellTrainWhereItStands(TrainID)
        case setTrainCars(TrainID, cars: Int)
        /// The car type, and, for a train still running as standard, the
        /// type's own way of running (decision 168).
        case setTrainType(TrainID, TrainType?)
        /// A train on the track, on no trip, taken off, given a type and
        /// put back where it stood (decision 960), on a line back on its
        /// service.
        case refitTrain(TrainID, TrainType?)
        /// The same with another number of cars (decision 2303).
        case refitTrainCars(TrainID, cars: Int)
        /// A train of a type with its cars bought off the track (decision
        /// 960: the train types opened from the fleet).
        case purchaseTrainOfType(name: String, TrainType?, cars: Int)
        /// A train off the track put where a line's trips start and
        /// assigned to its own service (decision 960, buy first, assign
        /// later).
        case assignUnplacedTrain(TrainID, LineID)
        case setTrainRate(TrainID, rate: Int64)
        /// ``GameWorld/useTrainPerformanceForMovement(_:)``.
        case resumeTrain(TrainID)
        /// A path to a berth, then running at its performance.
        case sendTrain(TrainID, along: [Step], stoppingAt: Int64?)
        case reverseTrain(TrainID)
        case unplaceTrain(TrainID)
        /// The performance, and running at it if the train is moving.
        case setTrainPerformance(TrainID, TrainPerformance)
        /// A train back to its type's own performance (decision 962,
        /// ``GameWorld/restoreTrainFactoryPerformance(_:)``).
        case restoreTrainFactoryPerformance(TrainID)
        case setTrainTimetable(TrainID, [ScheduledStop], period: Int64?)
        case startTrainService(TrainID)
        case stopTrainService(TrainID)
        /// To a service of a line, setting it to run its trains when it
        /// runs none (``GameSession/assignSelectedTrainToSelectedLine(pattern:)``).
        case assignTrain(TrainID, LineID, pattern: Int?)
        case unassignTrain(TrainID)
        /// Off its line, if on one, and to another line's own service as
        /// ``assignTrain(_:_:pattern:)`` does (decision 512: the roster's
        /// drag).
        case moveTrainToLine(TrainID, LineID)
        /// Its own repeating timetable `by` seconds later, its service
        /// stopped and started again where it waits at its first stop
        /// (decision 512: the roster's drag).
        case shiftTrainTimetable(TrainID, by: Int64)
        /// On a platform of a station, the way nearer `heading`
        /// (``GameSession/placeSelectedTrain()``).
        case placeTrain(TrainID, at: StationID, heading: CompassHeading)
        /// On the platform the player picked, alone, the way nearer
        /// `heading` (decision 584: a station of two or more platforms).
        case placeTrainOnPlatform(TrainID, TrackPlatform, heading: CompassHeading)
        /// Trains bought, placed and assigned to run a line every `headway`
        /// minutes (decision 101), named in `language`.
        case staffLine(LineID, headway: Int64, type: TrainType?, cars: Int, language: DisplayLanguage)
        /// A line's waiting trains re-formed (decision 180); what is left as
        /// it was is said in `language`.
        case reformLine(LineID, type: TrainType?, cars: Int?, language: DisplayLanguage)
        /// `count` trains bought, placed and assigned to a line, and its
        /// target headways set to `targets` (decision 194, later: the line
        /// card's "run more trains"), named in `language`.
        case addLineTrains(LineID, count: Int, type: TrainType?, cars: Int, targets: TargetHeadways, language: DisplayLanguage)
        /// `count` of a line's own trains taken off it, those waiting for
        /// their next trip first, and its target headways set to `targets`
        /// (the line panel's headway for a line that runs).
        case removeLineTrains(LineID, count: Int, targets: TargetHeadways)

        // MARK: Stations
        case renameStation(StationID, name: String)
        case removeStation(StationID)
        case setStationDemand(StationID, StationDemand?)
        /// A station's demand given to every station of its lines.
        case applyStationDemand(StationDemand, to: [StationID])
        case setStationOperationMode(StationID, StationOperationMode)
        case linkTransfer(StationID, StationID)
        case unlinkTransfer(StationID)
        case buildFreightYard(StationID)
        case removeFreightYard(StationID)
        /// A road from the station to the nearest road (decision 400).
        case buildStationRoad(StationID)
        /// The roads turned on in a game without them, round `towns` (a
        /// blank map's, ``GameWorld/startingTowns()``; none on a real-world
        /// map, whose roads are read with its land) (decision 428).
        case turnOnRoads(towns: [PlanPoint])
        case setFreightProduct(StationID, CargoKind)
        /// Decision 2257: a yard sends its goods as express, or not.
        case setFreightExpress(StationID, Bool)
        /// A depot, or an ordinary station again (decision 209).
        case setStationDepot(StationID, Bool)
        /// The arrival chime the station rings, `nil` for automatic
        /// (decision 866).
        case setStationChime(StationID, StationChime?)
        /// The melody the station plays as doors close, `nil` for each
        /// line's own (decision 866).
        case setStationDepartureMelody(StationID, DepartureMelody?)
        /// A melody the player wrote (decision 883).
        case addPlayerMelody(name: String, notes: [MelodyNote])
        case editPlayerMelody(PlayerMelodyID, name: String, notes: [MelodyNote])
        case removePlayerMelody(PlayerMelodyID)
        /// The player melody the station plays, `nil` for each line's own
        /// (decision 883).
        case setStationPlayerMelody(StationID, PlayerMelodyID?)

        // MARK: Lines
        /// A line, and the real line's target headways where it is one.
        /// Decision 2452: and the colour it opens in, `nil` for its ID's own,
        /// as a command recorded before has.
        /// Decision 2574: `keepsRight` is `true` on a map whose trains keep
        /// right (``GameWorld/runsOnTheRight``); a command recorded before
        /// has none, and runs as it did.
        case createLine(name: String, stops: [StationID], targets: TargetHeadways?, color: LineColor? = nil, keepsRight: Bool? = nil)
        /// Decision 2452: `color` is the one the original is drawn in where
        /// the player gave it none, so that the copy, whose ID is another, is
        /// that colour too; `nil` for the original's, as a command recorded
        /// before has.
        case duplicateLine(LineID, name: String, color: LineColor? = nil)
        case removeLine(LineID)
        /// A line removed and its trains sold (decision 327).
        case removeLineSellingTrains(LineID)
        case renameLine(LineID, name: String)
        case setLineColor(LineID, LineColor?)
        /// The line's code, or `nil` for the app's own (decision 216).
        case setLineCode(LineID, LineCode?)
        case setLineStops(LineID, [StationID])
        case reverseLineStops(LineID)
        case setLineRoutes(LineID, [LineRoutePreference], pattern: Int?)
        case setLineWindow(LineID, ServiceWindow)
        /// Decision 1150, later.
        case setLineRunHours(LineID, LineRunHours?)
        case setLineRing(LineID, Bool)
        case setLineTrains(LineID, TrainsInService, pattern: Int?)
        case setLineTargets(LineID, TargetHeadways, pattern: Int?)
        /// How the line's own service spaces its trains out (decision 309).
        case setLineDispatchPattern(LineID, DispatchPattern)
        case addLinePattern(LineID, calls: [Int])
        case removeLinePattern(LineID, index: Int)
        case setLinePerformance(LineID, TrainPerformance)
        case setLineFreight(LineID, Bool)
        /// The depot a line keeps its trains at, or none (decision 209).
        case setLineDepot(LineID, StationID?)
        /// The depots a line keeps its trains at, none for none (decision
        /// 221: the line panel's checklist).
        case setLineDepots(LineID, [StationID])
        /// Decision 1195: the departure melody a line plays outbound or
        /// inbound, `nil` for automatic.
        case setLineDepartureMelody(LineID, direction: LineDirection, melody: AssignedDepartureMelody?)

        // MARK: Land and the city
        /// The site's land read in (decision 95), then the building, in
        /// its look (decision 361; none for the first, as every edit
        /// before had).
        case placeBuilding(PlacedBuildingKind, at: PlanPoint, look: Int? = nil)
        case sellBuilding(PlacedBuildingID)
        case demolishBuilding(PlacedBuildingID)
        /// A zone, or `nil` to clear.
        case setZone(ZoneChoice, rows: ClosedRange<Int>, columns: ClosedRange<Int>)
        case buyMapTile(MapTile)
        case acceptRequest(Int)
        case declineRequest(Int)
        case investInSouvenirShop(AttractionID)
        /// A station's shops (decision 222): built, a level up, demolished.
        case buildStationCommerce(StationID)
        case upgradeStationCommerce(StationID)
        case demolishStationCommerce(StationID)
        /// A station expanded a step (decision 506).
        case expandStation(StationID)

        // MARK: Buses (decision 400, 10i-5)
        /// A bus route to a station through its stops, the farthest first.
        /// Decision 424: `legMetres` are the metres of the road the app drew
        /// between them (one a stop, the last to the station), or none for
        /// the cells' shortest ways (a command logged before 424, or a map
        /// whose roads are the player's own).
        case createBusRoute(StationID, stops: [BusStop], legMetres: [Int64]? = nil, service: BusService, buses: Int, vehicle: BusVehicleKind? = nil)
        /// A route's stops, service, buses and vehicle, all or none (the bus tool's
        /// edit); `legMetres` as ``createBusRoute(_:stops:legMetres:service:buses:vehicle:)``.
        case reviseBusRoute(BusRouteID, stops: [BusStop], legMetres: [Int64]? = nil, service: BusService, buses: Int, vehicle: BusVehicleKind? = nil)
        case setBusCount(BusRouteID, buses: Int)
        case setBusRuns(BusRouteID, BusService)
        case setBusVehicle(BusRouteID, BusVehicleKind)
        case removeBusRoute(BusRouteID)
        /// Decision 438: a city route, to no station, through its stops
        /// from the first to the last; `legMetres` as
        /// ``createBusRoute(_:stops:legMetres:service:buses:vehicle:)``, one fewer
        /// than the stops.
        case createCityBusRoute(stops: [BusStop], legMetres: [Int64]? = nil, service: BusService, buses: Int, vehicle: BusVehicleKind? = nil)
        /// Decision 438: the player's road along these cells, each beside
        /// the last, and the player's roads in these cells taken up.
        case buildRoad(along: [BusStop])
        case removeRoads([BusStop])

        // MARK: Cable cars (decision 574)
        /// A cable car through its stops in order; `legMetres`, one fewer
        /// than the stops, are a real one's spans, or none for the
        /// straight lines between the cells' middles. Decision 1040: `kind`
        /// a funicular's, or none for a gondola lift (so a command recorded
        /// before reads as it did).
        case createCableway(stops: [CablewayStop], legMetres: [Int64]? = nil, meetsNear: PlanPoint? = nil, kind: Cableway.Kind? = nil)
        case removeCableway(CablewayID)

        // MARK: Ferries (decision 585)
        /// A ferry route through its piers in order; `legMetres`, one fewer
        /// than the piers, are a real one's crossings, or none for the
        /// straight lines between the cells' middles.
        case createFerryRoute(piers: [BusStop], legMetres: [Int64]? = nil, service: BusService, boats: Int)
        case setFerryBoats(FerryRouteID, boats: Int)
        case setFerryRuns(FerryRouteID, BusService)
        case removeFerryRoute(FerryRouteID)

        // MARK: Air routes (decisions 758, 759)
        /// A real route an airport flies, bought: to an airport of the map
        /// (`farAirport`) or a place outside it `metres` away.
        case buyAirRoute(airport: Int, destination: String, farAirport: Int?, metres: Int64?, size: AircraftSize, frequency: AirRouteFrequency)
        case setAirRouteFrequency(AirRouteID, AirRouteFrequency)
        case setAirRouteSize(AirRouteID, AircraftSize)
        case sellAirRoute(AirRouteID)

        // MARK: Closing track by hand (decision 716)
        /// The pieces of track with these numbers closed to trains
        /// together: at once, or once the trains using them have left.
        case closeTrack(edges: [Int])
        /// The pieces of track with these numbers open to trains again.
        case openTrack(edges: [Int])

        // MARK: Driving by hand (decision 693)
        /// A run the player drove by hand, settled when it ended
        /// (``GameWorld/settleDrivenRun(_:)``).
        case settleDrivenRun(DrivenRun)

        /// A bus stop's land cell; a road's too (decision 438).
        public struct BusStop: Hashable, Sendable, Codable {
            public let row: Int
            public let column: Int

            public init(_ cell: CellPosition) {
                row = cell.row
                column = cell.column
            }

            var cell: CellPosition {
                CellPosition(row: row, column: column)
            }
        }

        /// A step of a train's path: an edge and the way along it.
        public struct Step: Hashable, Sendable, Codable {
            public let edge: Int
            public let forward: Bool

            public init(_ traversal: TrackTraversal) {
                edge = traversal.edge.number
                forward = traversal.direction == .forward
            }

            var traversal: TrackTraversal {
                TrackTraversal(edge: .edge(edge), direction: forward ? .forward : .backward)
            }
        }

        /// A zone, or none, written by its raw value.
        public struct ZoneChoice: Hashable, Sendable, Codable {
            public let zone: Zone?

            public init(_ zone: Zone?) {
                self.zone = zone
            }

            public init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if container.decodeNil() {
                    zone = nil
                } else {
                    let raw = try container.decode(String.self)
                    guard let zone = Zone(rawValue: raw) else {
                        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown zone \(raw).")
                    }
                    self.zone = zone
                }
            }

            public func encode(to encoder: any Encoder) throws {
                var container = encoder.singleValueContainer()
                try container.encode(zone?.rawValue)
            }
        }

        /// The name the log gives it: its case.
        public var name: String {
            String(String(describing: self).prefix { $0 != "(" })
        }
    }
}

extension GameSession {
    /// Runs `edit` on `world`, as its function's closure did: all of it or,
    /// throwing, none.
    func apply(_ edit: PlayerCommand.Edit, to world: inout GameWorld) throws(GameError) -> PlayerCommand.Outcome {
        var outcome = PlayerCommand.Outcome()
        switch edit {
        case .setTrafficControl(let enabled): try world.setTrafficControl(enabled)
        case .setSwitchInterlocking(let enabled): world.setSwitchInterlocking(enabled)
        case .setDisruptions(let disruptions): world.setDisruptions(disruptions)
        case .setWorldRules(let modifiers): world.setRuleModifiers(modifiers)
        case .setEconomyDepth(let enabled, let seed, let multiplier): world.setEconomyDepth(enabled, seed: seed, regionMultiplier: multiplier)
        case .acceptGovernmentContract(let id): try world.acceptGovernmentContract(id)
        case .declineGovernmentContract(let id): try world.declineGovernmentContract(id)
        case .setPassengerRoutingMode(let mode): world.setPassengerRoutingMode(mode)
        case .setEconomyMode(let mode):
            // Decision 497 (P2-5, B): a managed company switching to free
            // play gets unlimited funds, as free play earns nothing.
            let wasManaged = world.accounts.mode == .management
            world.setEconomyMode(mode)
            if mode == .free, wasManaged { world.setUnlimitedFunds(true) }
        case .setFareRules(let rules): try world.setFareRules(rules)
        case .setDayPass(let price): try world.setDayPass(price)
        case .borrow(let amount): try world.borrow(amount)
        case .repayLoan(let amount): try world.repayLoan(amount)
        case .takeTermLoan(let principal, let years): try world.takeTermLoan(principal: principal, years: years)
        case .repayTermLoanEarly(let id): try world.repayTermLoanEarly(id)
        case .setServiceDay(let day): try world.setServiceDay(day)

        case .purchaseTrain(let name): outcome.train = try world.purchaseTrain(named: name)
        case .sellTrain(let id): try world.sellTrain(id)
        case .sellTrainWhereItStands(let id): try Self.sellWhereItStands(id, offLine: false, in: &world)
        case .setTrainCars(let id, let cars): try world.setTrainCars(id, to: cars)
        case .setTrainType(let id, let type):
            guard let train = world.train(id: id) else { throw .unknownTrain(id) }
            try world.setTrainType(id, to: type)
            try world.runAsItsType(id, ranAs: train.type)
            if let line = world.assignedLine(of: id) {
                outcome.highSpeed = try world.planAtHighSpeedWhenRunByHighSpeedSets(line)
            }
        case .refitTrain(let id, let type):
            try Self.refit(id, to: type, in: &world)
            if let line = world.assignedLine(of: id) {
                outcome.highSpeed = try world.planAtHighSpeedWhenRunByHighSpeedSets(line)
            }
        case .refitTrainCars(let id, let cars):
            try Self.refit(id, toCars: cars, in: &world)
        case .purchaseTrainOfType(let name, let type, let cars):
            let train: Train
            if let type { train = try world.purchaseTrain(named: name, as: type) } else { train = try world.purchaseTrain(named: name) }
            if cars > Train.minimumCars { try world.setTrainCars(train.id, to: cars) }
            outcome.train = world.train(id: train.id)
        case .assignUnplacedTrain(let id, let line):
            try Self.placeForLine(id, of: line, in: &world)
            try world.assignTrain(id, to: line, pattern: nil)
            try GameSession.runAsStreetTram(id, on: line, in: &world)
            outcome.highSpeed = try world.planAtHighSpeedWhenRunByHighSpeedSets(line)
        case .setTrainRate(let id, let rate): try world.setTrainMovementRate(id, to: rate)
        case .resumeTrain(let id): try world.useTrainPerformanceForMovement(id)
        case .sendTrain(let id, let steps, let end):
            try world.setTrainContinuation(id, along: steps.map(\.traversal), stoppingAt: end)
            try world.useTrainPerformanceForMovement(id)
        case .reverseTrain(let id): try world.reverseTrain(id)
        case .unplaceTrain(let id): try world.unplaceTrain(id)
        case .setTrainPerformance(let id, let performance):
            guard let train = world.train(id: id) else { throw .unknownTrain(id) }
            try world.setTrainPerformance(id, to: performance)
            if train.position != nil, train.movement.rate > 0 { try world.useTrainPerformanceForMovement(id) }
        case .restoreTrainFactoryPerformance(let id):
            guard let train = world.train(id: id) else { throw .unknownTrain(id) }
            try world.restoreTrainFactoryPerformance(id)
            if train.position != nil, train.movement.rate > 0 { try world.useTrainPerformanceForMovement(id) }
        case .setTrainTimetable(let id, let stops, let period): try world.setTrainTimetable(id, to: stops, repeatingEvery: period)
        case .startTrainService(let id):
            try world.startTrainService(id)
            try world.useTrainPerformanceForMovement(id)
        case .stopTrainService(let id): try world.stopTrainService(id)
        case .assignTrain(let id, let lineID, let pattern):
            guard let train = world.train(id: id) else { throw .unknownTrain(id) }
            try world.assignTrain(id, to: lineID, pattern: pattern)
            try GameSession.runAsStreetTram(id, on: lineID, in: &world)
            if train.position != nil { try world.useTrainPerformanceForMovement(id) }
            // Decision 168: a line that runs high-speed sets and nothing else
            // is a high-speed line, without a second step.
            outcome.highSpeed = try world.planAtHighSpeedWhenRunByHighSpeedSets(lineID)
            if let assigned = world.line(id: lineID) {
                let service = pattern.map { $0 + 1 } ?? 0
                let counts = service == 0 ? assigned.trainsInService : assigned.patterns[service - 1].trainsInService
                let targets = service == 0 ? assigned.targetHeadways : assigned.patterns[service - 1].targetHeadways
                if counts == .none, targets == TargetHeadways() {
                    let trains = (service == 0 ? assigned.trains : assigned.patterns[service - 1].trains).count
                    let started = assigned.isRing ? max(2, trains + trains % 2) : max(1, trains)
                    try world.setLineTrainsInService(lineID, to: TrainsInService(peak: started, offPeak: started, low: started), pattern: pattern)
                    outcome.number = started
                }
            }
        case .unassignTrain(let id): try world.unassignTrain(id)
        case .moveTrainToLine(let id, let lineID):
            if world.assignedLine(of: id) != nil { try world.unassignTrain(id) }
            outcome = try apply(.assignTrain(id, lineID, pattern: nil), to: &world)
        case .shiftTrainTimetable(let id, let seconds):
            guard let train = world.train(id: id) else { throw .unknownTrain(id) }
            guard let stops = TrainRosterDrag.shiftedTimetable(of: train, by: seconds) else { throw .invalidTimetable }
            let running = train.execution != nil
            if running { try world.stopTrainService(id) }
            try world.setTrainTimetable(id, to: stops, repeatingEvery: train.timetablePeriod)
            if running {
                try world.startTrainService(id)
                try world.useTrainPerformanceForMovement(id)
            }
        case .placeTrain(let id, let station, let heading):
            outcome.placed = try Self.place(id, atPlatformOf: station, heading: heading, in: &world)
        case .placeTrainOnPlatform(let id, let platform, let heading):
            outcome.placed = try Self.place(id, on: platform, heading: heading, in: &world)
        case .staffLine(let id, let headway, let type, let cars, let language):
            let standard = world.line(id: id)?.performance == .standard
            (outcome.held, outcome.unfit) = try Self.staff(id, headway: headway, type: type, cars: cars, in: &world, language: language)
            outcome.highSpeed = standard && world.line(id: id)?.performance == .highSpeed
        case .reformLine(let id, let type, let cars, let language):
            (outcome.number, outcome.left) = try Self.reform(id, type: type, cars: cars, in: &world, language: language)
            // Decision 168 rule 7, as for a set assigned one by one.
            outcome.highSpeed = try world.planAtHighSpeedWhenRunByHighSpeedSets(id)
        case .addLineTrains(let id, let count, let type, let cars, let targets, let language):
            (outcome.held, outcome.unfit) = try Self.addTrains(count, of: type, cars: cars, to: id, in: &world, language: language)
            outcome.highSpeed = try world.planAtHighSpeedWhenRunByHighSpeedSets(id)
            try world.setLineTargetHeadways(id, to: targets, pattern: nil)
        case .removeLineTrains(let id, let count, let targets):
            try Self.removeTrains(count, from: id, targets: targets, in: &world)

        case .renameStation(let id, let name): try world.renameStation(id, to: name)
        case .removeStation(let id): try world.removeStation(id)
        case .setStationDemand(let id, let demand): try world.setStationDemand(id, to: demand)
        case .applyStationDemand(let demand, let targets):
            for target in targets {
                try world.setStationDemand(target, to: Self.demand(demand, for: target, in: world))
            }
        case .setStationOperationMode(let id, let mode): try world.setStationOperationMode(id, to: mode)
        case .linkTransfer(let a, let b): _ = try world.linkTransfer(a, b)
        case .unlinkTransfer(let id): try world.unlinkTransfer(id)
        case .buildFreightYard(let id): try world.buildFreightFacility(at: id)
        case .removeFreightYard(let id): try world.removeFreightFacility(at: id)
        case .buildStationRoad(let id): try world.buildStationRoad(at: id)
        case .turnOnRoads(let towns): try world.turnOnRoads(towns: towns)
        case .createBusRoute(let station, let stops, let legMetres, let service, let buses, let vehicle):
            try world.createBusRoute(to: station, stops: stops.map(\.cell), legMetres: legMetres, service: service, buses: buses, vehicle: vehicle ?? .standard)
        case .reviseBusRoute(let id, let stops, let legMetres, let service, let buses, let vehicle):
            try BusRouteEdits.revise(id, stops: stops.map(\.cell), legMetres: legMetres, service: service, buses: buses, vehicle: vehicle, on: &world)
        case .setBusCount(let id, let buses): try world.setBusCount(id, to: buses)
        case .setBusRuns(let id, let service): try world.setBusRuns(id, to: service)
        case .setBusVehicle(let id, let vehicle): try world.setBusVehicle(id, to: vehicle)
        case .removeBusRoute(let id): try world.removeBusRoute(id)
        case .createCityBusRoute(let stops, let legMetres, let service, let buses, let vehicle):
            try world.createBusRoute(to: nil, stops: stops.map(\.cell), legMetres: legMetres, service: service, buses: buses, vehicle: vehicle ?? .standard)
        case .buildRoad(let cells): try world.buildRoad(along: cells.map(\.cell))
        case .removeRoads(let cells): try world.removeRoads(cells.map(\.cell))
        case .createCableway(let stops, let legMetres, let meetsNear, let kind):
            try world.createCableway(stops: stops, legMetres: legMetres, meetsNear: meetsNear, kind: kind ?? .aerial)
        case .removeCableway(let id): try world.removeCableway(id)
        case .closeTrack(let edges): try world.closeTrack(edges.map { TrackEdgeID.edge($0) })
        case .openTrack(let edges): for edge in edges { try world.openTrack(.edge(edge)) }
        case .createFerryRoute(let piers, let legMetres, let service, let boats):
            try world.createFerryRoute(piers: piers.map(\.cell), legMetres: legMetres, service: service, boats: boats)
        case .setFerryBoats(let id, let boats): try world.setFerryBoats(id, to: boats)
        case .setFerryRuns(let id, let service): try world.setFerryRuns(id, to: service)
        case .removeFerryRoute(let id): try world.removeFerryRoute(id)
        case .buyAirRoute(let airport, let destination, let farAirport, let metres, let size, let frequency):
            try world.buyAirRoute(from: airport, to: destination, farAirport: farAirport, metres: metres, size: size, frequency: frequency)
        case .setAirRouteFrequency(let id, let frequency): try world.setAirRouteFrequency(id, to: frequency)
        case .setAirRouteSize(let id, let size): try world.setAirRouteSize(id, to: size)
        case .sellAirRoute(let id): try world.sellAirRoute(id)
        case .setFreightProduct(let id, let kind): try world.setFreightProduct(at: id, to: kind)
        case .setFreightExpress(let id, let enabled): try world.setFreightExpress(at: id, to: enabled)
        case .setStationDepot(let id, let isDepot): try world.setStationDepot(id, to: isDepot)
        case .setStationChime(let id, let chime): try world.setStationChime(id, to: chime)
        case .setStationDepartureMelody(let id, let melody): try world.setStationDepartureMelody(id, to: melody)
        case .addPlayerMelody(let name, let notes): try world.addPlayerMelody(named: name, notes: notes)
        case .editPlayerMelody(let id, let name, let notes): try world.editPlayerMelody(id, name: name, notes: notes)
        case .removePlayerMelody(let id): try world.removePlayerMelody(id)
        case .setStationPlayerMelody(let id, let melody): try world.setStationPlayerMelody(id, to: melody)

        case .createLine(let name, let stops, let targets, let color, let keepsRight):
            let line = try world.createLine(named: name, stops: stops)
            if let targets { try world.setLineTargetHeadways(line.id, to: targets, pattern: nil) }
            if let color { try world.setLineColor(line.id, to: color) }
            if keepsRight == true { try world.setLineKeepsRight(line.id, to: true) }
            outcome.line = line
        case .duplicateLine(let id, let name, let color):
            let copy = try world.duplicateLine(id, named: name)
            if let color { try world.setLineColor(copy.id, to: color) }
            outcome.line = copy
        case .removeLine(let id): try world.removeLine(id)
        case .removeLineSellingTrains(let id): outcome.number = try Self.removeLineSellingTrains(id, in: &world)
        case .renameLine(let id, let name): try world.renameLine(id, to: name)
        case .setLineColor(let id, let color): try world.setLineColor(id, to: color)
        case .setLineCode(let id, let code): try world.setLineCode(id, to: code)
        case .setLineStops(let id, let stops): try world.setLineStops(id, to: stops)
        case .reverseLineStops(let id): try world.reverseLineStops(id)
        case .setLineRoutes(let id, let routes, let pattern): try world.setLineRoutePreferences(id, to: routes, pattern: pattern)
        case .setLineWindow(let id, let window): try world.setLineServiceWindow(id, to: window)
        case .setLineRunHours(let id, let hours): try world.setLineRunHours(id, to: hours)
        case .setLineRing(let id, let ring): try world.setLineRing(id, to: ring)
        case .setLineTrains(let id, let trains, let pattern): try world.setLineTrainsInService(id, to: trains, pattern: pattern)
        case .setLineTargets(let id, let targets, let pattern): try world.setLineTargetHeadways(id, to: targets, pattern: pattern)
        case .setLineDispatchPattern(let id, let pattern): try world.setLineDispatchPattern(id, to: pattern)
        case .addLinePattern(let id, let calls): outcome.number = try world.addLinePattern(id, calling: calls)
        case .removeLinePattern(let id, let index): try world.removeLinePattern(id, at: index)
        case .setLinePerformance(let id, let performance): try world.setLinePerformance(id, to: performance)
        case .setLineFreight(let id, let freight): try world.setLineFreight(id, to: freight)
        case .setLineDepot(let id, let depot): try world.setLineDepot(id, to: depot)
        case .setLineDepots(let id, let depots): try world.setLineDepots(id, to: depots)
        case .setLineDepartureMelody(let id, let direction, let melody): try world.setLineDepartureMelody(id, direction: direction, to: melody)

        case .placeBuilding(let kind, let point, let look):
            // The site's land, read when it was picked, may have gone with an
            // undo since: read it again, as part of the edit (decision 95).
            Self.readLand(within: Self.buildingLandReach, of: [point], in: &world, population: population, places: places, water: water, coverage: coverage)
            outcome.number = world.placedBuildingQuote(kind, at: point)?.cleared.count ?? 0
            outcome.building = try world.placeBuilding(kind, at: point, look: look ?? 0)
        case .sellBuilding(let id): outcome.sale = try world.sellPlacedBuilding(id)
        case .demolishBuilding(let id): try world.removePlacedBuilding(id)
        case .settleDrivenRun(let run): outcome.drivenRun = try world.settleDrivenRun(run)
        case .setZone(let choice, let rows, let columns): outcome.number = try world.setZone(choice.zone, rows: rows, columns: columns)
        case .buyMapTile(let tile): try world.buyMapTile(tile)
        case .acceptRequest(let id): try world.acceptRequest(id)
        case .declineRequest(let id): try world.declineRequest(id)
        case .investInSouvenirShop(let id): try world.investInSouvenirShop(of: id)
        case .buildStationCommerce(let id): try world.buildStationCommerce(at: id)
        case .upgradeStationCommerce(let id): try world.upgradeStationCommerce(at: id)
        case .demolishStationCommerce(let id): try world.demolishStationCommerce(at: id)
        case .expandStation(let id): try world.expandStation(at: id)
        }
        return outcome
    }
}
