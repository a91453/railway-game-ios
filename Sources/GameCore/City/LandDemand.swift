// Demand from land (Phase 6b, ARCHITECTURE decision 73): a managed
// company's stations draw their ridership from the land round them, and
// the land round well-served stations grows and spreads, this game's loop
// of a railway that makes its city.
//
// The owner's references have no rule for it (the study, PR #172): `Ci/`
// works a station's flows out on a server it does not ship
// (`/api/flowFull`), and the reference pack names OpenTTD's towns only by
// path. So the rules are this project's (gap), built on what the game
// already has:
//
// - every resident and every job of a station's catchment makes 40 trips a
//   day for every 100 (the real-world ridership's 40 per 100 residents,
//   decision 50): homes send people out in the morning, offices and shops
//   in the evening, and the existing gravity model sends each station's
//   trips to the others in proportion to theirs;
// - a station's kind (its hours) is what most of its catchment is: homes,
//   offices or shops;
// - a cell within reach of several stations is shared among them by
//   nearness, so no one is counted twice;
// - each midnight a station's daily growth rate (decision 70's: up to 1.5 %
//   a day for good service and stations reached) grows the people of its
//   catchment, and a growing station builds one new cell a day at the edge
//   of its town, nearest to it. Land never shrinks;
// - with the city's buildings on (Phase 6c-2, decision 75), a cell grows to
//   its building's capacity, and a station that served most of its trips
//   raises up to two full buildings of its catchment a density each night;
// - since decision 129, the station front (the cells within 256 m) grows at
//   three times the station's rate, and a building nine tenths full counts as
//   full, so a first line's station sees new towers within the first hour
//   of play instead of after some 60 days.
//
// Old saves and free play keep each station's own ridership: land drives it
// only where ``GameWorld/landDemand`` is on (the app's new games) and the
// company is managed.

/// The rules of demand from land (Phase 6b).
public enum LandDemand {
    /// Trips a day for every 100 residents and jobs of a station's share.
    public static let tripsPerHundred: Int64 = 40
    /// The residents of a cell a growing station builds.
    public static let newCellResidents: Int64 = 4
    /// How many residents, and how many jobs, growth fills a cell to
    /// without the city's buildings: some 98,000 and 290,000 a km², a dense
    /// city's centre. Land set or imported above it keeps what it has and
    /// does not grow. With the city's buildings on, each cell's building
    /// sets them instead (Phase 6c-2, ARCHITECTURE decision 75).
    public static let grownResidents: Int64 = 400
    public static let grownJobs: Int64 = 1_200

    // Raising the city's buildings (Phase 6c-2, ARCHITECTURE decision 75):
    // this project's numbers (gap), the study's §7.2.

    /// How many buildings a growing station raises a night, at most.
    public static let upgradesPerStation = 2
    /// The share of its trips a station must have served the day before, in
    /// thousandths, to raise buildings: 80 %.
    public static let upgradeService: Int64 = 800
    /// The stations its passengers must have reached the day before.
    public static let upgradeReached: Int64 = 1
    /// How full a city building must be to be raised, in thousandths of its
    /// table's main count: 900 since decision 129 (1,000 before).
    public static let upgradeFullness: Int64 = 900

    // The station front (ARCHITECTURE decision 129): this project's numbers
    // (gap), chosen by `BalanceReportTests`.

    /// The station front's radius: a cell whose middle lies within it of a
    /// growing station is its front. 16,384 units, 256 m, four cells.
    public static let stationFrontRadius: Int64 = 16_384
    /// How many times its rate a growing station's front grows at.
    public static let stationFrontGrowth: Int64 = 3

    // Schools and hospitals (decision 361's sequel): the island city
    // reference's `LV_W.school = 9` and `hospital = 5` (g23.js), in tenths.

    /// What a growing station's homes within ``LandValueRules/civicReach``
    /// of one of the company's schools take more of its new residents, in
    /// tenths of their share: 9, so 1.9 times; near a hospital 5, 1.5
    /// times; near both 2.4 times. Several of a kind count once.
    public static let schoolGrowthTenths: Int64 = 9
    public static let hospitalGrowthTenths: Int64 = 5

    /// What a station's share of the land holds.
    public struct Share: Hashable, Sendable {
        public var residents: Int64 = 0
        /// Jobs in offices (and, since decision 91, in factories and on
        /// farms, which commute as offices do), and in shops (with any jobs
        /// in homes).
        public var officeJobs: Int64 = 0
        public var shopJobs: Int64 = 0
        /// Decision 91: the jobs, pupils and patients of schools, hospitals
        /// and public offices, and the visitors of sights.
        public var civicJobs: Int64 = 0
        public var leisureJobs: Int64 = 0

        public init(residents: Int64 = 0, officeJobs: Int64 = 0, shopJobs: Int64 = 0, civicJobs: Int64 = 0, leisureJobs: Int64 = 0) {
            self.residents = residents
            self.officeJobs = officeJobs
            self.shopJobs = shopJobs
            self.civicJobs = civicJobs
            self.leisureJobs = leisureJobs
        }

        /// The people of the share: its residents and every kind of job.
        public var people: Int64 {
            residents + officeJobs + shopJobs + civicJobs + leisureJobs
        }

        /// Single-point destination bonus trips for rural catchments (`people < 600`)
        /// that contain a standalone civic, scenic/leisure, or market POI. Scales
        /// smoothly to 0 as catchment reaches 600 so urban stations are unaffected.
        public var ruralPOIBonus: Int64 {
            let threshold: Int64 = 600
            guard people > 0, people < threshold else { return 0 }
            let poiJobs = shopJobs + civicJobs + leisureJobs
            guard poiJobs > 0 else { return 0 }
            let taper = threshold - people
            return min(120, (poiJobs * taper + threshold / 2) / threshold)
        }

        /// The ridership it makes: ``tripsPerHundred`` for every 100
        /// residents and jobs, rounded half up, at most
        /// ``StationDemand/maximumDailyTrips``, of the kind most of it is
        /// (homes, then offices, then shops, then schools and public
        /// offices, then sights on a tie); `nil` for none.
        public var demand: StationDemand? {
            let trips = min(StationDemand.maximumDailyTrips, (people * tripsPerHundred + 50) / 100)
            guard trips > 0 else { return nil }
            let kinds: [(StationDemandKind, Int64)] = [
                (.residential, residents), (.office, officeJobs), (.shopping, shopJobs), (.civic, civicJobs), (.scenic, leisureJobs),
            ]
            // The first of the most, so the order above settles a tie.
            var kind = kinds[0]
            for candidate in kinds.dropFirst() where candidate.1 > kind.1 {
                kind = candidate
            }
            return StationDemand(kind: kind.0, dailyTrips: trips)
        }

        /// How much a home the share makes its station for tidal demand
        /// (decision 319), in thousandths: its residents' share of its
        /// people, stretched so that 40 % or less is a workplace (0) and
        /// 85 % or more a home (1000), between them in proportion, rounded
        /// down; `nil` without people. On Taiwan's real-world land, Taipei
        /// Metro's 108 stations of 2025 have 27–92 % (a median of 63 %),
        /// and their morning share of entries rises with it; the fit pulls
        /// both ends to the middle, so the ends are stretched to the
        /// research's targets (RIDERSHIP_SOURCES_AND_TIME_OF_DAY_2026-10-20.md
        /// §2.6).
        public var homeShare: Int64? {
            guard people > 0 else { return nil }
            let stretched = (1_000_000 * residents - 400_000 * people) / (450 * people)
            return min(1_000, max(0, stretched))
        }
    }

    /// Each station's share of `land`: every cell whose middle lies within
    /// ``Land/catchmentRadius`` of one or more stations is shared among
    /// them in proportion to `1000 − 1000 d² / R²` (1 to 1000, nearer more)
    /// by the largest remainder, ties to the lower station; its residents
    /// and jobs separately. Stations reaching no land have none.
    ///
    /// Decision 94: each building the player placed with someone in it is
    /// shared the same way after the cells, by ascending ID, as a point at
    /// its centre with its residents and jobs and its kind's use.
    ///
    /// Decision 168: `radius` is how far a station reaches, the metro
    /// station's ``Land/catchmentRadius`` unless a high-speed station's
    /// hinterland (``HighSpeed/hinterlandRadius``) is shared.
    public static func shares(of land: Land, among stations: [Station], placed: [PlacedBuilding] = [],
                              radius: Int64 = Land.catchmentRadius) -> [StationID: Share] {
        let squaredRadius = radius * radius
        // Each cell's stations (in the stations' order) and their weights,
        // by cell and then station.
        var reaching: [(cell: Int, station: Int, weight: Int64)] = []
        for (position, station) in stations.enumerated() {
            land.forEachCell(within: radius, of: station.location) { index, squared in
                reaching.append((index, position, 1_000 - squared * 1_000 / squaredRadius))
            }
        }
        reaching.sort { ($0.cell, $0.station) < ($1.cell, $1.station) }
        var byStation = [Share?](repeating: nil, count: stations.count)
        func add(_ residents: Int64, _ jobs: Int64, of use: LandUse, to station: Int) {
            var share = byStation[station] ?? Share()
            share.residents += residents
            switch use {
            case .office, .industrial, .agricultural:
                share.officeJobs += jobs
            case .civic:
                share.civicJobs += jobs
            case .leisure:
                share.leisureJobs += jobs
            case .residential, .commercial, .park:
                share.shopJobs += jobs
            }
            byStation[station] = share
        }
        var start = 0
        while start < reaching.count {
            var end = start + 1
            while end < reaching.count, reaching[end].cell == reaching[start].cell {
                end += 1
            }
            let cell = land.cells[reaching[start].cell]
            if end - start == 1 {
                // One station has it all, as the largest remainder of one
                // weight gives.
                add(cell.residents, cell.jobs, of: cell.use, to: reaching[start].station)
            } else {
                let near = reaching[start..<end]
                let weights = near.map(\.weight)
                let residents = GameWorld.apportion(cell.residents, by: weights)
                let jobs = GameWorld.apportion(cell.jobs, by: weights)
                for (offset, entry) in near.enumerated() {
                    add(residents[offset], jobs[offset], of: cell.use, to: entry.station)
                }
            }
            start = end
        }
        for building in placed where building.residents + building.jobs > 0 {
            let near = stations.enumerated().compactMap { position, station -> (station: Int, weight: Int64)? in
                let dx = building.centre.x - station.location.x, dy = building.centre.y - station.location.y
                let squared = dx * dx + dy * dy
                return squared < squaredRadius ? (position, 1_000 - squared * 1_000 / squaredRadius) : nil
            }
            guard !near.isEmpty else { continue }
            let weights = near.map(\.weight)
            let residents = GameWorld.apportion(building.residents, by: weights)
            let jobs = GameWorld.apportion(building.jobs, by: weights)
            for (offset, entry) in near.enumerated() {
                add(residents[offset], jobs[offset], of: building.kind.use, to: entry.station)
            }
        }
        var shares: [StationID: Share] = [:]
        for (position, share) in byStation.enumerated() {
            if let share {
                shares[stations[position].id] = share
            }
        }
        return shares
    }
}

extension GameWorld {
    // MARK: - Commands

    /// Turns demand from land on or off (Phase 6b). On, a managed
    /// company's stations take their ridership from the land round them
    /// at once, whenever a station is built or the land changes, and each
    /// midnight, and the land grows instead of each station's ridership
    /// (town growth, decision 70, measures it). Off, every station keeps
    /// the ridership it has, which the player may then set. Either way town
    /// growth starts again, as after ``setStationDemand(_:to:)``: the start
    /// it kept for a station would pull the other rule's ridership back to
    /// it, and its growth would be out of range.
    public mutating func setLandDemand(_ enabled: Bool) {
        guard enabled != landDemand else { return }
        landDemand = enabled
        townGrowth?.places = []
        refreshLandDemand()
    }

    // MARK: - Deriving

    /// Whether the land sets the stations' ridership now: demand from land
    /// is on and the company is managed.
    var drawsDemandFromLand: Bool {
        landDemand && accounts.mode == .management
    }

    /// The stations the land is shared among: all but the closed ones
    /// (decision 77), whose catchments go back to their neighbours. A
    /// station whose passengers may only not set out (flow control) keeps
    /// its share.
    var landStations: [Station] {
        stations.filter { $0.operationMode != .closed }
    }

    /// Gives every station the ridership of its share of the land (see
    /// ``LandDemand/shares(of:among:)``), when the land sets it; a closed
    /// station has none (decision 77). Decision 137: an outside connection
    /// adds its share of the outside's trips, of its land's kind or homes
    /// (``outsideTrips(among:)``), decision 298 a station by real ones its
    /// transfers (``transferTrips(among:)``). Decision 168: a high-speed station also
    /// has the people of its hinterland (``highSpeedHinterlands()``).
    /// Passengers already waiting stay.
    mutating func refreshLandDemand() {
        // Decision 400, 10i-2: the land the buses bring in, 0 without land
        // demand.
        // Decision 574: the cableways' land first; the buses draw none of
        // the cells they take.
        let cabled = refreshCablewayFeeders()
        // Decision 585: the ferries' land next, none of the cableways'; the
        // buses draw none of either's.
        let sailed = refreshFerryFeeders(excluding: cabled.cells)
        var fed = refreshBusFeeders(excluding: cabled.cells.union(sailed.cells))
        for (station, share) in cabled.shares {
            fed[station, default: LandDemand.Share()].add(share)
        }
        for (station, share) in sailed.shares {
            fed[station, default: LandDemand.Share()].add(share)
        }
        guard drawsDemandFromLand else { return }
        // Decision 94: the people in the player's buildings ride too.
        var shares = LandDemand.shares(of: land, among: landStations, placed: placedBuildings)
        for (station, share) in fed {
            shares[station, default: LandDemand.Share()].add(share)
        }
        let outside = outsideTrips(among: landStations)
        // Decision 298: the real network's transfers, as the outside's.
        let transfers = transferTrips(among: landStations)
        // Decision 168: a high-speed station's wide hinterland, whose
        // intercity trips are the pair's, not the station's own.
        let hinterlands = highSpeedHinterlands()
        var changed = false
        for station in stations {
            var demand = shares[station.id]?.demand
            if refinedWeekendDemand, let share = shares[station.id], let base = demand {
                let bonus = share.ruralPOIBonus
                if bonus > 0 {
                    demand = StationDemand(
                        kind: base.kind,
                        dailyTrips: min(StationDemand.maximumDailyTrips, base.dailyTrips + bonus),
                        hinterland: base.hinterland,
                        homeShare: base.homeShare
                    )
                }
            }
            // Decision 319: with tidal demand the share also says how much
            // a home the station is.
            let home = tidalDemand ? shares[station.id]?.homeShare : nil
            if let share = demand, home != nil {
                demand = StationDemand(kind: share.kind, dailyTrips: share.dailyTrips, homeShare: home)
            }
            if let trips = outside[station.id], trips > 0 {
                demand = StationDemand(kind: demand?.kind ?? .residential,
                                       dailyTrips: min(StationDemand.maximumDailyTrips, (demand?.dailyTrips ?? 0) + trips),
                                       homeShare: home)
            }
            if let trips = transfers[station.id], trips > 0 {
                demand = StationDemand(kind: demand?.kind ?? .residential,
                                       dailyTrips: min(StationDemand.maximumDailyTrips, (demand?.dailyTrips ?? 0) + trips),
                                       homeShare: home)
            }
            if let people = hinterlands[station.id], people > 0 {
                demand = StationDemand(kind: demand?.kind ?? .residential, dailyTrips: demand?.dailyTrips ?? 0, hinterland: people,
                                       homeShare: home)
            }
            if let index = passengers.firstIndex(where: { $0.station == station.id }) {
                guard passengers[index].demand != demand else { continue }
                passengers[index].demand = demand
                if passengers[index].isEmpty {
                    passengers.remove(at: index)
                }
                changed = true
            } else if let demand {
                var record = StationPassengers(station: station.id)
                record.demand = demand
                passengers.insert(record, at: passengers.firstIndex { $0.station > station.id } ?? passengers.count)
                changed = true
            }
        }
        if changed {
            passengerPlan = PassengerPlanCache()
        }
    }

    // MARK: - Growth

    /// Midnight's growth of the land (Phase 6b), from the day that ended,
    /// in place of each station's (decision 70): `reached` is how many
    /// stations each origin's passengers could reach in that day's plan.
    ///
    /// Each station with ridership that town growth has seen before gets
    /// decision 70's rate from yesterday's service; then, by ascending
    /// station, each with a positive rate `g`:
    ///
    /// - with the city's buildings on, if it served at least
    ///   ``LandDemand/upgradeService`` thousandths of its trips and reached
    ///   at least ``LandDemand/upgradeReached`` stations (Phase 6c-2), raises
    ///   up to ``LandDemand/upgradesPerStation`` city buildings of its
    ///   catchment by one density, by row and column: those below D4 that
    ///   were full when the midnight began (their main count, residents of
    ///   homes or jobs of shops and offices, at least
    ///   ``LandDemand/upgradeFullness`` thousandths of their table's;
    ///   decisions 77 and 129), each at most once a night (a cell a lower
    ///   station raised is passed over);
    /// - adds `((R + (k − 1) F) × g + 500) / 1000` residents (at least 1)
    ///   to its share's `R` residents, `F` being those of the cells of its
    ///   station front (``LandDemand/stationFrontRadius``) and `k`
    ///   ``LandDemand/stationFrontGrowth`` (decision 129), and likewise
    ///   jobs, shared among the cells of its catchment by their residents
    ///   (jobs), those of the front counted `k` times, by the largest
    ///   remainder (so the front grows about `k` times as fast as the rest),
    ///   each filled to at most its building's capacity with the city's
    ///   buildings on (Phase 6c-2), else ``LandDemand/grownResidents``
    ///   (``LandDemand/grownJobs``); a count already there keeps what it
    ///   has, and what does not fit is not added;
    /// - builds one new home of ``LandDemand/newCellResidents``: the empty
    ///   cell of its catchment, in the world, beside (north, south, east
    ///   or west of) a cell with people, nearest the station (then by row
    ///   and column), with its building (D1 homes) when the city's
    ///   buildings are on (Phase 6c-1); since decision 98, the zoned empty
    ///   cell worth most first, with its zone's use (``spread(towards:)``).
    ///
    /// Decision 98: cells zoned no development neither grow nor are raised.
    ///
    /// Each station growth has seen before records that day's service share
    /// and stations reached (``TownGrowth/Place/lastService``,
    /// ``TownGrowth/Place/lastReached``). The stations' ridership then
    /// follows the land, and each station's last growth is how its daily
    /// trips changed, in thousandths.
    mutating func growLand(reached: [StationID: Int]) {
        guard var growth = townGrowth, drawsDemandFromLand else {
            // Decision 158: no town grew tonight, so none was short of
            // building materials.
            if freight?.lastShort.isEmpty == false { freight?.lastShort = [] }
            return
        }
        // Decision 139: the city's demand as the midnight begins, once it
        // has a mix.
        settleCityMix()
        let levels = cityDemand.map { $0.levels(now: CityMix(of: land)) }
        var places: [TownGrowth.Place] = []
        var growing: [(station: Station, rate: Int64, raises: Bool)] = []
        var before: [StationID: Int64] = [:]
        for record in passengers {
            guard let demand = record.demand, demand.dailyTrips > 0, let station = station(id: record.station) else { continue }
            before[record.station] = demand.dailyTrips
            guard var place = growth.places.first(where: { $0.station == record.station }) else {
                places.append(TownGrowth.Place(station: record.station, base: demand.dailyTrips, counted: record.arrived))
                continue
            }
            let served = record.arrived - place.counted
            let stationReached = reached[record.station] ?? 0
            place.counted = record.arrived
            place.lastService = TownGrowth.serviceShare(served: served, trips: demand.dailyTrips)
            place.lastReached = TownGrowth.reachedCount(stationReached)
            places.append(place)
            let rate = TownGrowth.growth(served: served, trips: demand.dailyTrips, reached: stationReached)
            if rate > 0 {
                let raises = place.lastService >= LandDemand.upgradeService && place.lastReached >= LandDemand.upgradeReached
                growing.append((station, rate, raises))
            }
        }
        // Decision 158: the stations short of building materials tonight.
        var shortTonight: [StationID] = []
        if !growing.isEmpty {
            let shares = LandDemand.shares(of: land, among: landStations)
            // Phase 6c-2: the buildings full as the midnight begins, and
            // those raised tonight (membership only: the order is the
            // stations' and the cells').
            let full = cityBuildings ? fullBuildingCells() : []
            var raised: Set<CellPosition> = []
            // Decision 157: with building materials, raising a building and
            // building a new cell use the station's; a station short of them
            // grows at a quarter of its rate that night.
            let gated = freight?.buildingMaterials == true
            for (station, fullRate, raises) in growing {
                var short = false
                if raises, !full.isEmpty {
                    short = !raiseBuildings(around: station, full: full, raised: &raised, levels: levels)
                }
                if gated, materialsStock(at: station.id) < Freight.newCellMaterials {
                    short = true
                }
                if short { shortTonight.append(station.id) }
                // Decision 1090: ample materials speed up growth around this
                // station; shortage rules and freight-off worlds stay unchanged.
                let rate: Int64
                if short {
                    rate = max(1, fullRate / Freight.shortGrowthDivisor)
                } else if hasAmpleMaterials(at: station.id) {
                    rate = Freight.ampleGrowthRate(from: fullRate)
                } else {
                    rate = fullRate
                }
                let share = shares[station.id] ?? LandDemand.Share()
                if let levels, let mix = cityDemand?.baseline {
                    growSteered(around: station, share: share, rate: rate, levels: levels, mix: mix)
                } else {
                    let jobs = share.officeJobs + share.shopJobs + share.civicJobs + share.leisureJobs
                    // Decision 129: the front grows ``LandDemand/stationFrontGrowth``
                    // times as fast, so its people count that many times.
                    let front = stationFront(of: station), extra = LandDemand.stationFrontGrowth - 1
                    grow(
                        around: station, residents: Self.grown(share.residents + front.residents * extra, rate),
                        jobs: Self.grown(jobs + front.jobs * extra, rate))
                }
                if !gated {
                    spread(towards: station, levels: levels)
                } else if materialsStock(at: station.id) >= Freight.newCellMaterials, spread(towards: station, levels: levels) {
                    freight?.useMaterials(Freight.newCellMaterials, at: station.id)
                }
            }
        }
        if freight?.buildingMaterials == true {
            freight?.lastShort = shortTonight.sorted()
        }
        refreshLandDemand()
        for index in places.indices {
            let id = places[index].station
            guard let was = before[id], was > 0 else { continue }
            let now = stationDemand(of: id)?.dailyTrips ?? 0
            places[index].lastGrowth = max(-1_000, min(1_000, (now - was) * 1_000 / was))
        }
        growth.places = places
        townGrowth = growth
        // Decision 94: the company's buildings fill or empty by the service
        // measured tonight, and their riders count from now.
        if !placedBuildings.isEmpty {
            fillPlacedBuildings()
            refreshLandDemand()
        }
    }

    /// What `amount` grows by in a day at `rate` thousandths: rounded half
    /// up, at least 1 of anything.
    static func grown(_ amount: Int64, _ rate: Int64) -> Int64 {
        guard amount > 0, rate > 0 else { return 0 }
        return max(1, (amount * rate + 500) / 1_000)
    }

    /// The cells of the city buildings below D4 that are full: their main
    /// count (residents of homes, jobs of shops and offices) at least
    /// ``LandDemand/upgradeFullness`` thousandths of the table's (decisions
    /// 77 and 129); buying out by area (decision 146), of the table's less
    /// the share of the cell the company's buildings cover, as its limits.
    private func fullBuildingCells() -> Set<CellPosition> {
        var full: Set<CellPosition> = []
        let covered = areaBuyOut ? coveredAreas() : [:]
        for cell in land.cells {
            guard let building = buildings.building(row: cell.row, column: cell.column),
                  building.kind == .city, building.density < .d4
            else { continue }
            // Decision 77: full by its main count only (residents of homes,
            // jobs of shops and offices), the count its density was chosen
            // by; the other count's capacity is what the cell already holds
            // whenever that is above the table's, so it would make nearly
            // every mixed cell of a real-world map full.
            let table = Building.tableCapacity(of: building.use, building.density)
            var main = Building.mainCount(of: building.use, residents: table.residents, jobs: table.jobs)
            if let covered = covered[cell.position] {
                main = main * (Land.cellArea - covered) / Land.cellArea
            }
            if main > 0, Building.mainCount(of: building.use, residents: cell.residents, jobs: cell.jobs) * 1_000 >= main * LandDemand.upgradeFullness {
                full.insert(cell.position)
            }
        }
        return full
    }

    /// Raises up to ``LandDemand/upgradesPerStation`` of the `full`
    /// buildings of `station`'s catchment that no station has `raised`
    /// tonight by one density, by row and then column; with the city's
    /// demand `levels` (decision 139), those whose use is wanted most first
    /// (a use the valves leave alone counts as 0), then by row and column.
    ///
    /// With building materials (decision 157), each raise uses the
    /// station's (``Freight/materials(toRaise:)``), in that order: the
    /// first it cannot pay for stops the night's raising. Returns whether
    /// every raise it wanted was paid for.
    @discardableResult
    mutating func raiseBuildings(around station: Station, full: Set<CellPosition>, raised: inout Set<CellPosition>,
                                 levels: CityDemand.Levels? = nil) -> Bool {
        var cells: [CellPosition] = []
        var wanted: [Int64] = []
        land.forEachCell(within: Land.catchmentRadius, of: station.location) { index, _ in
            let position = land.cells[index].position
            // Decision 98: nothing is raised on land zoned no development;
            // decision 115: nor on a steep slope; decision 142: nor where
            // its larger square would reach one of the company's buildings.
            if full.contains(position), !raised.contains(position), allowsGrowth(row: position.row, column: position.column),
               !terrain.isSteep(row: position.row, column: position.column), !raiseIsBlocked(at: position) {
                cells.append(position)
                wanted.append(levels?.level(of: land.cells[index].use) ?? 0)
            }
        }
        if levels != nil {
            // Decision 139: the most wanted first; a stable order keeps row
            // and column among equals.
            cells = cells.indices.sorted { (-wanted[$0], $0) < (-wanted[$1], $1) }.map { cells[$0] }
        }
        let gated = freight?.buildingMaterials == true
        for position in cells.prefix(LandDemand.upgradesPerStation) {
            if gated {
                let tons = buildings.building(row: position.row, column: position.column).map { Freight.materials(toRaise: $0.density) } ?? 0
                guard materialsStock(at: station.id) >= tons else { return false }
                freight?.useMaterials(tons, at: station.id)
            }
            buildings.raise(at: position)
            raised.insert(position)
        }
        return true
    }

    /// The residents and jobs of the cells of `station`'s front: those whose
    /// middles lie within ``LandDemand/stationFrontRadius`` of it (decision
    /// 129).
    func stationFront(of station: Station) -> (residents: Int64, jobs: Int64) {
        var residents: Int64 = 0, jobs: Int64 = 0
        land.forEachCell(within: LandDemand.stationFrontRadius, of: station.location) { index, _ in
            residents += land.cells[index].residents
            jobs += land.cells[index].jobs
        }
        return (residents, jobs)
    }

    /// Adds `residents` and `jobs` to the cells of `station`'s catchment,
    /// shared by their residents (jobs), those of its front counted
    /// ``LandDemand/stationFrontGrowth`` times (decision 129), by the
    /// largest remainder, each cell filled to at most its growth limit
    /// (``growthLimits(of:)``).
    mutating func grow(around station: Station, residents: Int64, jobs: Int64) {
        var indices: [Int] = []
        var weights: [Int64] = []
        let front = LandDemand.stationFrontRadius * LandDemand.stationFrontRadius
        land.forEachCell(within: Land.catchmentRadius, of: station.location) { index, squared in
            indices.append(index)
            weights.append(squared < front ? LandDemand.stationFrontGrowth : 1)
        }
        let addedResidents = homeGrowth(residents, of: indices, by: weights)
        // Decision 728: steered by the uses of the company's buildings.
        let addedJobs = jobGrowth(jobs, of: Array(indices.indices), in: indices, by: weights)
        for (offset, index) in indices.enumerated() {
            let cell = land.cells[index]
            // Decision 98: nothing grows on land zoned no development; its
            // share is not added.
            guard allowsGrowth(row: cell.row, column: cell.column) else { continue }
            // Buying out by area (decision 146), less what the company's
            // buildings cover, as the steered growth.
            let limits = growthLimits(of: cell)
            let newResidents = cell.residents >= limits.residents ? cell.residents : min(limits.residents, cell.residents + addedResidents[offset])
            let newJobs = cell.jobs >= limits.jobs ? cell.jobs : min(limits.jobs, cell.jobs + addedJobs[offset])
            land.cells[index] = cell.with(residents: newResidents, jobs: newJobs)
        }
    }

    /// Builds the new cell of a growing `station` (see ``growLand(reached:)``),
    /// on an empty cell of its catchment that none of the company's
    /// buildings claims (decision 95) and is neither water (decision 105)
    /// nor a steep slope (decision 115):
    ///
    /// - decision 98: if any such cell is zoned for a use, the one worth
    ///   most (``landValue(row:column:)``; then the nearest, then by row
    ///   and column), with that use and its zone's new cell
    ///   (``Zone/newCell``), whether or not people live beside it;
    /// - else a new home of ``LandDemand/newCellResidents`` on the one
    ///   nearest the station (then by row and column) beside (north, south,
    ///   east or west of) a cell with people, none zoned: a cell zoned no
    ///   development or reserved is passed over.
    ///
    /// A world without zones builds as before decision 98.
    ///
    /// With the city's demand `levels` (decision 139), a zoned cell whose
    /// use is in negative demand is passed over, and the unzoned new cell
    /// is the use most in demand, when that is above 0: homes, shops
    /// (``Zone/commercial``'s new cell) or work (``Zone/office``'s), the
    /// first of them on a tie.
    ///
    /// Returns whether it built a cell.
    @discardableResult
    mutating func spread(towards station: Station, levels: CityDemand.Levels? = nil) -> Bool {
        let radius = Land.catchmentRadius, length = Land.cellLength
        let point = station.location
        let rows = Land.rows(in: bounds), columns = Land.columns(in: bounds)
        let firstRow = max(0, Land.cellIndex(point.y - radius)), lastRow = min(rows - 1, Land.cellIndex(point.y + radius))
        let firstColumn = max(0, Land.cellIndex(point.x - radius)), lastColumn = min(columns - 1, Land.cellIndex(point.x + radius))
        guard firstRow <= lastRow, firstColumn <= lastColumn else { return false }
        let zoned = !zones.isEmpty && zones.hasZone(rows: firstRow...lastRow, columns: firstColumn...lastColumn)
        var best: (squared: Int64, row: Int, column: Int)?
        var candidates: [(squared: Int64, position: CellPosition, use: LandUse, zone: Zone)] = []
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn {
                let dx = Int64(column) * length + length / 2 - point.x
                let dy = Int64(row) * length + length / 2 - point.y
                let squared = dx * dx + dy * dy
                // Decision 105: nor on water; decision 115: nor on a steep
                // slope.
                guard squared < radius * radius, land.cell(row: row, column: column) == nil,
                      !isClaimedByPlacedBuilding(row: row, column: column), !terrain.isWater(row: row, column: column),
                      !terrain.isSteep(row: row, column: column)
                else { continue }
                if zoned, let zone = zones.zone(row: row, column: column) {
                    if let use = zone.use, (levels?.level(of: use) ?? 0) >= 0 {
                        candidates.append((squared, CellPosition(row: row, column: column), use, zone))
                    }
                    continue
                }
                guard candidates.isEmpty else { continue }
                if let best, (best.squared, best.row, best.column) <= (squared, row, column) { continue }
                let beside = [(row - 1, column), (row + 1, column), (row, column - 1), (row, column + 1)]
                // A park beside it has no people (decision 91).
                guard beside.contains(where: { land.cell(row: $0.0, column: $0.1).map { $0.residents + $0.jobs > 0 } ?? false }) else { continue }
                best = (squared, row, column)
            }
        }
        if !candidates.isEmpty {
            // By row and then column, so a tie keeps the first.
            let values = landValues(at: candidates.map(\.position)).map(\.value)
            var chosen = 0
            for index in candidates.indices.dropFirst()
            where (values[index], -candidates[index].squared) > (values[chosen], -candidates[chosen].squared) {
                chosen = index
            }
            let cell = candidates[chosen], counts = cell.zone.newCell
            addLand(LandCell(row: cell.position.row, column: cell.position.column, use: cell.use, residents: counts.residents, jobs: counts.jobs))
            return true
        }
        guard let best else { return false }
        var zone = Zone.residential
        if let levels {
            // Homes unless shops or work is wanted more, and at all.
            var most = max(0, levels.homes)
            for (kind, level) in [(Zone.commercial, levels.shops), (.office, levels.work)] where level > most {
                (zone, most) = (kind, level)
            }
        }
        let counts = zone.newCell
        addLand(LandCell(row: best.row, column: best.column, use: zone.use!, residents: counts.residents, jobs: counts.jobs))
        return true
    }

    /// Decision 139: a growing `station`'s day of growth at `rate`, steered
    /// by the city's demand `levels` with the mix it keeps, `mix`. It grows
    /// as many people as ``grow(around:residents:jobs:)`` would (its share's
    /// and front's residents and jobs, the front counted
    /// ``LandDemand/stationFrontGrowth`` times, at `rate`); the jobs of
    /// schools, public offices and sights grow as they would, and the rest
    /// is shared among residents, shop jobs and jobs in work in proportion to
    /// the mix (a thousand residents to its shop jobs and its jobs in work
    /// per thousand residents, rounded down, at most a million), each times
    /// `1000 + ` its demand, by the largest remainder; what a kind has no
    /// room for (its cells that hold some, each up to its limit) goes to
    /// the kinds that have, by the mix alone, twice at most. Each kind
    /// is then shared among the cells that hold it (residents among all;
    /// shop jobs among homes, shops and parks; work among offices,
    /// factories and farms) by what they hold, those of the front `k`
    /// times, each filled to at most its limit.
    mutating func growSteered(around station: Station, share: LandDemand.Share, rate: Int64, levels: CityDemand.Levels, mix: CityMix) {
        let front = LandDemand.stationFrontRadius * LandDemand.stationFrontRadius
        let extra = LandDemand.stationFrontGrowth - 1
        var indices: [Int] = []
        var weights: [Int64] = []
        var frontResidents: Int64 = 0
        var frontJobs: Int64 = 0
        var frontOther: Int64 = 0
        land.forEachCell(within: Land.catchmentRadius, of: station.location) { index, squared in
            indices.append(index)
            let inFront = squared < front
            weights.append(inFront ? LandDemand.stationFrontGrowth : 1)
            if inFront {
                let cell = land.cells[index]
                frontResidents += cell.residents
                frontJobs += cell.jobs
                if CityDemand.Kind(of: cell.use) == nil { frontOther += cell.jobs }
            }
        }
        let shareJobs = share.officeJobs + share.shopJobs + share.civicJobs + share.leisureJobs
        let total = Self.grown(share.residents + frontResidents * extra, rate) + Self.grown(shareJobs + frontJobs * extra, rate)
        let other = min(total, Self.grown(share.civicJobs + share.leisureJobs + frontOther * extra, rate))
        // Per thousand residents, at most a thousand jobs a resident, so the
        // weights stay below 2^31 and their products with the people inside
        // an `Int64`; a kind the city has any of weighs at least 1, so
        // under a job a thousand residents does not round to none (with
        // no demand for homes, every weight was 0 and nothing grew).
        func perThousand(_ jobs: Int64) -> Int64 { jobs > 0 ? max(1, min(1_000_000, jobs / 1_000)) : 0 }
        let plain = [1_000, perThousand(mix.shopJobs), perThousand(mix.workJobs)]
        let steered = zip(plain, [levels.homes, levels.shops, levels.work]).map { $0 * (1_000 + $1) }
        // What each kind has room for: the cells that would take a share of
        // it (they hold some), each up to its limit.
        var room: [Int64] = [0, 0, 0]
        for index in indices {
            let cell = land.cells[index]
            guard allowsGrowth(row: cell.row, column: cell.column) else { continue }
            let limits = growthLimits(of: cell)
            if cell.residents > 0 { room[0] += max(0, limits.residents - cell.residents) }
            if cell.jobs > 0, let kind = CityDemand.Kind(of: cell.use) {
                room[kind == .shops ? 1 : 2] += max(0, limits.jobs - cell.jobs)
            }
        }
        var kinds = Self.apportion(total - other, by: steered)
        // What a kind has no room for goes to those that have, by the plain
        // mix (so a kind the city does not want still takes what no other
        // can: a city whose offices cannot grow keeps growing homes).
        for _ in 0..<2 {
            var spare: Int64 = 0
            for kind in 0..<3 where kinds[kind] > room[kind] {
                spare += kinds[kind] - room[kind]
                kinds[kind] = room[kind]
            }
            let open = (0..<3).map { kinds[$0] < room[$0] ? plain[$0] : 0 }
            guard spare > 0, open.contains(where: { $0 > 0 }) else { break }
            for (kind, extra) in Self.apportion(spare, by: open).enumerated() {
                kinds[kind] += extra
            }
        }
        let residents = kinds[0]
        let jobs: [CityDemand.Kind?: Int64] = [.shops: kinds[1], .work: kinds[2], nil: other]
        let addedResidents = homeGrowth(residents, of: indices, by: weights)
        var addedJobs = [Int64](repeating: 0, count: indices.count)
        for kind in [CityDemand.Kind.shops, .work, nil] {
            let members = indices.indices.filter { CityDemand.Kind(of: land.cells[indices[$0]].use) == kind }
            let shares = jobGrowth(jobs[kind] ?? 0, of: members, in: indices, by: weights)
            for (member, added) in zip(members, shares) {
                addedJobs[member] = added
            }
        }
        for (offset, index) in indices.enumerated() {
            let cell = land.cells[index]
            // Decision 98: nothing grows on land zoned no development.
            guard allowsGrowth(row: cell.row, column: cell.column) else { continue }
            let limits = growthLimits(of: cell)
            let newResidents = cell.residents >= limits.residents ? cell.residents : min(limits.residents, cell.residents + addedResidents[offset])
            let newJobs = cell.jobs >= limits.jobs ? cell.jobs : min(limits.jobs, cell.jobs + addedJobs[offset])
            land.cells[index] = cell.with(residents: newResidents, jobs: newJobs)
        }
    }

    /// The new `residents` of a growing station shared among the cells
    /// `indices` of its catchment by their residents times `weights`
    /// (decision 361's sequel): by ``civicGrowthWeights(_:of:)`` when the
    /// company has a school or a hospital, and then what a cell near one
    /// takes beyond both its room and its plain share goes to the cells
    /// with room left, by the plain weights, so that the station never
    /// loses to the cap more than it would without them. The plain share
    /// when the company has neither.
    func homeGrowth(_ residents: Int64, of indices: [Int], by weights: [Int64]) -> [Int64] {
        let plain = indices.indices.map { land.cells[indices[$0]].residents * weights[$0] }
        let civic = civicGrowthWeights(weights, of: indices)
        guard civic != weights else { return Self.apportion(residents, by: plain) }
        let room = indices.map { index in
            let cell = land.cells[index]
            return allowsGrowth(row: cell.row, column: cell.column) ? max(0, growthLimits(of: cell).residents - cell.residents) : 0
        }
        return Self.steeredShares(residents, plain: plain, steered: indices.indices.map { land.cells[indices[$0]].residents * civic[$0] }, room: room)
    }

    /// The new `jobs` of a growing station shared among the cells
    /// `members` (offsets into `indices` and `weights`, as
    /// ``homeGrowth(_:of:by:)``'s) by their jobs times their weights
    /// (decision 728): each times `10 +` the tenths the uses of the
    /// company's buildings round it lift its use when it has room to grow,
    /// and what a lifted cell takes beyond its room and its plain share
    /// goes to the cells with room left, as the homes'. The plain share
    /// when the company's buildings lift none of them.
    func jobGrowth(_ jobs: Int64, of members: [Int], in indices: [Int], by weights: [Int64]) -> [Int64] {
        let plain = members.map { land.cells[indices[$0]].jobs * weights[$0] }
        let byUse = companyCentresByUse()
        guard !byUse.isEmpty else { return Self.apportion(jobs, by: plain) }
        var lifted = false
        var steered: [Int64] = []
        steered.reserveCapacity(members.count)
        for (offset, member) in members.enumerated() {
            let cell = land.cells[indices[member]]
            guard allowsGrowth(row: cell.row, column: cell.column), cell.jobs < growthLimits(of: cell).jobs else {
                steered.append(plain[offset] * 10)
                continue
            }
            let lift = Self.industryTenths(at: cell.middle, of: cell.use, byUse).lift
            if lift > 0 { lifted = true }
            steered.append(plain[offset] * (10 + lift))
        }
        guard lifted else { return Self.apportion(jobs, by: plain) }
        let room = members.map { member in
            let cell = land.cells[indices[member]]
            return allowsGrowth(row: cell.row, column: cell.column) ? max(0, growthLimits(of: cell).jobs - cell.jobs) : 0
        }
        return Self.steeredShares(jobs, plain: plain, steered: steered, room: room)
    }

    /// `amount` shared by `steered`, what a share takes beyond both its
    /// `room` and its share by `plain` then going to the shares with room
    /// left, by `plain` (decision 361's sequel; decision 728 for jobs), so
    /// that steering never loses more to the rooms than the plain share.
    static func steeredShares(_ amount: Int64, plain: [Int64], steered: [Int64], room: [Int64]) -> [Int64] {
        let base = Self.apportion(amount, by: plain)
        var added = Self.apportion(amount, by: steered)
        var spare: Int64 = 0
        for offset in plain.indices where added[offset] > max(room[offset], base[offset]) {
            spare += added[offset] - max(room[offset], base[offset])
            added[offset] = max(room[offset], base[offset])
        }
        // Each round either places all of `spare` or fills at least one
        // more cell to its room, so it ends within one round a cell.
        while spare > 0 {
            let open = plain.indices.map { added[$0] < room[$0] ? plain[$0] : 0 }
            guard open.contains(where: { $0 > 0 }) else { break }
            let shares = Self.apportion(spare, by: open)
            spare = 0
            for (offset, extra) in shares.enumerated() where extra > 0 {
                let taken = min(extra, room[offset] - added[offset])
                added[offset] += taken
                spare += extra - taken
            }
        }
        return added
    }

    /// The weights the new residents of a growing station are shared by
    /// among the cells `indices` of its catchment (decision 361's sequel):
    /// `weights`, each times `10 +` ``LandDemand/schoolGrowthTenths`` for a
    /// cell whose middle lies within ``LandValueRules/civicReach`` of one of
    /// the company's schools and `+` ``LandDemand/hospitalGrowthTenths`` of
    /// a hospital, the rest times 10; `weights` as they are when the company
    /// has neither. Only a cell with room to grow takes the extra: a full
    /// one near a school weighs what it would without it, so that the
    /// share it could not take is not made larger and lost.
    func civicGrowthWeights(_ weights: [Int64], of indices: [Int]) -> [Int64] {
        let civics = landValueCivics()
        // Decision 728: and the uses of the company's buildings round it.
        let byUse = companyCentresByUse()
        guard !civics.schools.isEmpty || !civics.hospitals.isEmpty || !byUse.isEmpty else { return weights }
        return zip(indices, weights).map { index, weight in
            let cell = land.cells[index]
            guard allowsGrowth(row: cell.row, column: cell.column), cell.residents < growthLimits(of: cell).residents else { return weight * 10 }
            let near = Self.isNearCivics(cell.middle, civics)
            let lift = Self.industryTenths(at: cell.middle, of: cell.use, byUse).lift
            return weight * (10 + (near.school ? LandDemand.schoolGrowthTenths : 0) + (near.hospital ? LandDemand.hospitalGrowthTenths : 0) + lift)
        }
    }

    /// What `cell` grows to at most: its building's capacity with the city's
    /// buildings on (Phase 6c-2), else the fixed limits; buying out by area
    /// (decision 146), less the share of the cell the company's buildings
    /// cover, rounded down.
    func growthLimits(of cell: LandCell) -> (residents: Int64, jobs: Int64) {
        let capacity = cityBuildings ? buildings.building(row: cell.row, column: cell.column)?.capacity(on: cell) : nil
        let limits = (residents: capacity?.residents ?? LandDemand.grownResidents, jobs: capacity?.jobs ?? LandDemand.grownJobs)
        guard areaBuyOut else { return limits }
        let open = Land.cellArea - coveredArea(row: cell.row, column: cell.column)
        guard open < Land.cellArea else { return limits }
        return (limits.residents * open / Land.cellArea, limits.jobs * open / Land.cellArea)
    }
}
