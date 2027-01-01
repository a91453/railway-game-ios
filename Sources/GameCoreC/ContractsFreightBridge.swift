import GameCore

// Decision 2520: the world's rules, the government's contracts and freight
// (express cargo and freight lines) through the C interface.
//
// The snapshot tells contracts and freight under a save's own keys, which
// Android's ports already read, and every amount in whole cents. What the
// ports cannot work out without the land (what a yard is made in a day) and
// what only the world knows (whether its rules are a scenario's) is told
// beside them.
//
// The commands are GameCore's, run on a copy of the world that takes its
// place only when all went well, so a refusal leaves every byte. The checks
// made here are iOS's own (`GameWorld.worldRulesAreFixed`, and the deeper
// economy's management mode): GameCore itself would change a scenario's rules. A
// tutorial or a lesson is the app's own to know, not the world's, so the app
// refuses for those before it asks.
//
// Decision 2527 adds what a new game is missing to have any of it: the deeper
// economy's switch, and a station's freight yard built and taken away.
// Decision 2534 adds what a yard sends, goods or building materials, and where
// the cargo let off is also sold outside.

/// Both contracts the company may hold are in hand: `GameError.cityRequestLimitReached`.
public let rgStatusContractsFull: Int32 = 15
/// The game has no deeper economy, freight or building materials: `GameError.cityRequestsNotEnabled`, `freightNotEnabled`, `buildingMaterialsNotEnabled`.
public let rgStatusNotEnabled: Int32 = 16
/// A train is still on the line: `GameError.trainOnLine`.
public let rgStatusTrainOnLine: Int32 = 17

// MARK: - Reading

private func json(_ money: Money) -> TelemetryJSON { .int(money.amount) }

private func json(_ rules: WorldRuleModifiers) -> TelemetryJSON {
    .object([
        ("noCosts", .bool(rules.noCosts)),
        ("noVehicleRetirement", .bool(rules.noVehicleRetirement)),
        ("revenueMultiplierPermille", .int(Int64(rules.revenueMultiplierPermille))),
        ("constructionCostMultiplierPermille", .int(Int64(rules.constructionCostMultiplierPermille))),
        ("maintenanceCostMultiplierPermille", .int(Int64(rules.maintenanceCostMultiplierPermille))),
        ("misbuildRefundWindowSeconds", .int(Int64(rules.misbuildRefundWindowSeconds))),
        ("misbuildRefundPermille", .int(Int64(rules.misbuildRefundPermille))),
    ])
}

private func json(_ contract: GovernmentContract) -> TelemetryJSON {
    .object([
        ("id", .int(Int64(contract.id))),
        ("kind", .string(contract.kind.rawValue)),
        ("line", .optional(contract.line?.rawValue)),
        ("airport", .optional(contract.airport)),
        ("reward", json(contract.reward)),
        ("offeredDay", .int(contract.offeredDay)),
        ("acceptedAt", .optional(contract.acceptedAt?.seconds)),
        ("progress", .int(contract.progress)),
        ("shortDays", .int(contract.shortDays)),
        ("earned", json(contract.earned)),
        ("runsToday", .int(contract.runsToday)),
    ])
}

private func json(_ depth: EconomyDepth) -> TelemetryJSON {
    .object([
        ("seed", .int(Int64(depth.seed))),
        ("regionMultiplier", .int(depth.regionMultiplier)),
        ("startedDay", .int(depth.startedDay)),
        ("capacity", .int(Int64(GovernmentContracts.capacity))),
        // At most one: this month's.
        ("offers", .array((depth.offer.map { [$0] } ?? []).map(json))),
        ("active", .array(depth.active.map(json))),
        // Oldest first.
        ("results", .array(depth.results.map { result in
            .object([("contract", json(result.contract)), ("succeeded", .bool(result.succeeded)), ("day", .int(result.day))])
        })),
        ("owed", json(depth.owed)),
        ("paid", json(depth.paid)),
        ("punctualityPaid", json(depth.punctualityPaid)),
        ("nextID", .int(Int64(depth.nextID))),
    ])
}

private func json(_ state: FreightState) -> TelemetryJSON {
    .object([
        ("facilities", .array(state.facilities.map { yard in
            .object([
                ("station", .int(Int64(yard.station.rawValue))), ("stock", .int(yard.stock)),
                ("product", .string(yard.product.rawValue)), ("express", .bool(yard.isExpress)),
            ])
        })),
        ("loads", .array(state.loads.map { load in
            .object([("train", .int(Int64(load.train.rawValue))), ("groups", .array(load.groups.map { group in
                .object([
                    ("origin", .int(Int64(group.origin.rawValue))), ("kind", .string(group.kind.rawValue)),
                    ("loadedHour", .optional(group.loadedHour)), ("tons", .int(group.tons)),
                ])
            }))])
        })),
        ("pendingRevenue", json(state.pendingRevenue)),
        ("produced", .int(state.produced)),
        ("delivered", .int(state.delivered)),
        ("spilled", .int(state.spilled)),
        ("lost", .int(state.lost)),
        ("buildingMaterials", .bool(state.buildingMaterials)),
        ("materials", .array(state.materials.map { held in
            .object([("station", .int(Int64(held.station.rawValue))), ("tons", .int(held.tons)), ("byTrain", .int(held.byTrain))])
        })),
        ("materialsReceived", .int(state.materialsReceived)),
        ("materialsSupplied", .int(state.materialsSupplied)),
        ("materialsUsed", .int(state.materialsUsed)),
        ("materialsLost", .int(state.materialsLost)),
        ("lastShort", .array(state.lastShort.map { .int(Int64($0.rawValue)) })),
        ("pendingExport", json(state.pendingExport)),
        ("exportedToday", .int(state.exportedToday)),
        ("exported", .int(state.exported)),
    ])
}

/// The lines the contracts name, each with what it made on the days a rural
/// branch's subsidy is estimated from, and the airports they name.
private func namedByContracts(_ world: GameWorld) -> (lines: TelemetryJSON, airports: TelemetryJSON) {
    guard let depth = world.economyDepthState else { return (.array([]), .array([])) }
    let contracts = (depth.offer.map { [$0] } ?? []) + depth.active + depth.results.map(\.contract)
    let lines = Set(contracts.compactMap(\.line)), airports = Set(contracts.compactMap(\.airport))
    let today = worldDayIndex(world.clock.now.seconds)
    return (
        .array(world.lines.filter { lines.contains($0.id) }.map { line in
            .object([
                ("id", .int(Int64(line.id.rawValue))),
                ("name", .string(line.name)),
                ("days", .array(world.lineDays(line.id).filter { today - GovernmentContracts.ruralLossDays <= $0.day && $0.day < today }.map {
                    .object([("day", .int($0.day)), ("profit", json($0.tally.profit))])
                })),
            ])
        }),
        .array(world.airports.filter { airports.contains($0.id) }.map {
            .object([("id", .int(Int64($0.id))), ("name", .string($0.name)), ("englishName", .string($0.englishName))])
        })
    )
}

/// The stations that have a yard or hold building materials.
private func stationsJSON(_ world: GameWorld, _ state: FreightState) -> TelemetryJSON {
    let ids = Set(state.facilities.map(\.station) + state.materials.map(\.station))
    return .array(ids.sorted().compactMap { id in
        guard let station = world.station(id: id) else { return nil }
        let yard = world.freightFacility(at: id)
        return .object([
            ("id", .int(Int64(id.rawValue))),
            ("name", .string(station.name)),
            ("x", .int(station.point.x)),
            ("y", .int(station.point.y)),
            ("supplyTonsPerDay", .int(world.freightSupply(at: id))),
            // As iOS offers it: with the deeper economy, at a yard that sends goods.
            ("canSetExpress", .bool(world.economyDepth && yard?.product == .goods)),
            // A managed company's yard at an outside connection.
            ("sellsOutside", .bool(world.sellsCargoOutside(at: id))),
        ])
    })
}

/// Every line of a world with freight, so any of them can be made a freight
/// line; the trains only of those that are.
private func linesJSON(_ world: GameWorld, _ state: FreightState) -> TelemetryJSON {
    let cars = Dictionary(uniqueKeysWithValues: world.trains.map { ($0.id, $0.cars) })
    return .array(world.lines.map { line in
        let assigned = line.assignedTrains
        return .object([
            ("id", .int(Int64(line.id.rawValue))),
            ("name", .string(line.name)),
            ("isFreight", .bool(line.isFreight)),
            // As iOS offers it: a freight line, or once there is a yard; and with no train on it.
            ("canSetFreight", .bool((line.isFreight || !state.facilities.isEmpty) && assigned.isEmpty)),
            ("trainCount", .int(Int64(assigned.count))),
            ("trains", .array(line.isFreight ? assigned.map {
                .object([("id", .int(Int64($0.rawValue))), ("cars", .int(Int64(cars[$0] ?? 0)))])
            } : [])),
        ])
    })
}

/// The world's rules, contracts and freight: what iOS's economy panel reads of
/// them, from one moment of the world.
func contractsFreightJSON(_ world: GameWorld) -> String {
    let named = namedByContracts(world)
    let today = world.financeReport(.day).current
    return TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("second", .int(world.clock.now.seconds)),
        ("mode", .string(world.accounts.mode.rawValue)),
        ("rules", json(world.ruleModifiers)),
        ("rulesAreFixed", .bool(world.scenario != nil)),
        ("economyDepth", .bool(world.economyDepth)),
        ("contracts", world.economyDepthState.map(json) ?? .null),
        ("contractLines", named.lines),
        ("contractAirports", named.airports),
        ("freight", world.freight.map(json) ?? .null),
        ("outsideConnections", .bool(world.outsideConnections)),
        ("stations", world.freight.map { stationsJSON(world, $0) } ?? .array([])),
        ("lines", world.freight.map { linesJSON(world, $0) } ?? .array([])),
        // What a freight yard costs at this world's rules, as GameCore charges it.
        ("yardPrice", json(world.ruleModifiers.constructionCost(Freight.facilityCost))),
        // Settled each hour, as the day's report is.
        ("freightRevenueToday", json(today.freightRevenue)),
        ("exportRevenueToday", json(today.exportRevenue)),
    ]).text
}

/// ``contractsFreightJSON(_:)`` as UTF-8 JSON under decision 1736's buffer convention.
@c(rg_world_contracts_freight_json)
public func worldContractsFreightJSON(_ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32) -> Int32 {
    emitTelemetry(WorldBox.from(handle).map { contractsFreightJSON($0.world) }, to: out, capacity: capacity)
}

// MARK: - Commands

/// Runs `command` on a copy of the world, which takes the world's place only
/// when nothing was refused. Asked for what is so already, nothing is touched.
private func change(
    _ box: WorldBox,
    isChanged: (_ before: GameWorld, _ after: GameWorld) -> Bool = { _, _ in true },
    _ command: (inout GameWorld) throws(GameError) -> Void
) -> Int32 {
    var draft = box.world
    do {
        try command(&draft)
    } catch {
        return switch error {
        case .cityRequestsNotEnabled, .freightNotEnabled, .buildingMaterialsNotEnabled: rgStatusNotEnabled
        case .cityRequestLimitReached: rgStatusContractsFull
        case .unknownCityRequest, .noFreightFacility, .unknownLine, .unknownStation: rgStatusInvalidTarget
        case .insufficientFunds: rgStatusInsufficientFunds
        case .freightFacilityExists: rgStatusAlreadyOwned
        case .trainOnLine: rgStatusTrainOnLine
        default: rgStatusFailed
        }
    }
    guard isChanged(box.world, draft) else { return rgStatusOk }
    box.world = draft
    box.invalidateSaveCache()
    return rgStatusOk
}

/// Gives the world these rules (``GameWorld/setRuleModifiers(_:)``), each value
/// brought into its range as GameCore does. `rgStatusLocked` in a scenario,
/// whose rules are its own.
@c(rg_world_set_rule_modifiers)
public func worldSetRuleModifiers(
    _ handle: UnsafeMutableRawPointer?, _ noCosts: Int32, _ noVehicleRetirement: Int32,
    _ revenuePermille: Int64, _ constructionPermille: Int64, _ maintenancePermille: Int64,
    _ refundWindowSeconds: Int64, _ refundPermille: Int64
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgStatusInvalidTarget }
    guard box.world.scenario == nil else { return rgStatusLocked }
    let rules = WorldRuleModifiers(
        noCosts: noCosts != 0, noVehicleRetirement: noVehicleRetirement != 0,
        revenueMultiplierPermille: Int(clamping: revenuePermille),
        constructionCostMultiplierPermille: Int(clamping: constructionPermille),
        maintenanceCostMultiplierPermille: Int(clamping: maintenancePermille),
        misbuildRefundWindowSeconds: Int(clamping: refundWindowSeconds), misbuildRefundPermille: Int(clamping: refundPermille)
    )
    guard rules != box.world.ruleModifiers else { return rgStatusOk }
    // The lines for sale are quoted at what the world charges to build.
    box.cachedCatalogQuotes.removeAll(keepingCapacity: true)
    return change(box) { world throws(GameError) in world.setRuleModifiers(rules) }
}

/// iOS's `GameWorld.economyDepthRegionMultiplier`: 2 on a map of Japan, else 1.
/// A map that is none of the game's regions is where its holidays are, which iOS
/// gives a new game by the same borders this target does not have.
private func economyDepthRegionMultiplier(_ world: GameWorld) -> Int64 {
    let isJapan = RegionLocator.region(of: world)?.isJapanRegion ?? (world.geoAnchor != nil && world.disruptions?.country == "JP")
    return isJapan ? 2 : 1
}

/// Turns the deeper economy on or off as iOS does, its contracts drawn from the
/// game's own seed. `rgStatusLocked` in a scenario; `rgStatusNeedsManagement`
/// when it would be turned on outside management mode. Turned off, the contracts
/// and what they are owed are gone, and express yards send ordinary goods.
@c(rg_world_set_economy_depth)
public func worldSetEconomyDepth(_ handle: UnsafeMutableRawPointer?, _ enabled: Int32) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgStatusInvalidTarget }
    let world = box.world, enabled = enabled != 0
    guard enabled != world.economyDepth else { return rgStatusOk }
    guard world.scenario == nil else { return rgStatusLocked }
    guard !enabled || world.accounts.mode == .management else { return rgStatusNeedsManagement }
    box.cachedCatalogQuotes.removeAll(keepingCapacity: true)
    let seed = world.cityRequests?.seed ?? world.demandEvents?.seed ?? 1
    let multiplier = economyDepthRegionMultiplier(world)
    return change(box) { world throws(GameError) in world.setEconomyDepth(enabled, seed: seed, regionMultiplier: multiplier) }
}

/// Takes on the government's contract `contractID`, on offer.
@c(rg_world_accept_government_contract)
public func worldAcceptGovernmentContract(_ handle: UnsafeMutableRawPointer?, _ contractID: Int64) -> Int32 {
    guard let box = WorldBox.from(handle), let id = Int(exactly: contractID) else { return rgStatusInvalidTarget }
    return change(box) { world throws(GameError) in try world.acceptGovernmentContract(id) }
}

/// Turns down contract `contractID` on offer, or gives it up when it is in
/// hand, which GameCore's one command does both of.
@c(rg_world_decline_government_contract)
public func worldDeclineGovernmentContract(_ handle: UnsafeMutableRawPointer?, _ contractID: Int64) -> Int32 {
    guard let box = WorldBox.from(handle), let id = Int(exactly: contractID) else { return rgStatusInvalidTarget }
    return change(box) { world throws(GameError) in try world.declineGovernmentContract(id) }
}

/// Sets whether station `stationID`'s yard sends its goods as express. As on
/// iOS (`GameWorld.offersFreightExpress(at:)`), a yard that sends building
/// materials cannot be made to, `rgStatusNotEnabled`: GameCore itself would turn
/// it back to goods and lose part of what waits there.
@c(rg_world_set_station_freight_express)
public func worldSetStationFreightExpress(_ handle: UnsafeMutableRawPointer?, _ stationID: Int64, _ enabled: Int32) -> Int32 {
    guard let box = WorldBox.from(handle), let raw = Int(exactly: stationID) else { return rgStatusInvalidTarget }
    let id = StationID(rawValue: raw)
    guard enabled == 0 || box.world.freightFacility(at: id)?.product != .materials else { return rgStatusNotEnabled }
    return change(box) { $0.sendsExpress(at: id) != $1.sendsExpress(at: id) } _: { world throws(GameError) in
        try world.setFreightExpress(at: id, to: enabled != 0)
    }
}

/// Sets what station `stationID`'s yard sends: 0 goods, 1 building materials;
/// `rgStatusInvalidTarget` for any other number, `rgStatusNotEnabled` for
/// building materials in a game without them. Asked for what it sends already,
/// nothing is touched, as on iOS: GameCore itself would end its express cargo.
@c(rg_world_set_station_freight_product)
public func worldSetStationFreightProduct(_ handle: UnsafeMutableRawPointer?, _ stationID: Int64, _ product: Int32) -> Int32 {
    guard let box = WorldBox.from(handle), let raw = Int(exactly: stationID), (0...1).contains(product) else { return rgStatusInvalidTarget }
    let id = StationID(rawValue: raw), kind: CargoKind = product == 0 ? .goods : .materials
    return change(box) { $0.freightFacility(at: id)?.product != $1.freightFacility(at: id)?.product } _: { world throws(GameError) in
        try world.setFreightProduct(at: id, to: kind)
    }
}

/// Makes line `lineID` a freight line, or a passenger line again.
@c(rg_world_set_line_freight)
public func worldSetLineFreight(_ handle: UnsafeMutableRawPointer?, _ lineID: Int64, _ isFreight: Int32) -> Int32 {
    guard let box = WorldBox.from(handle), let raw = Int(exactly: lineID) else { return rgStatusInvalidTarget }
    let id = LineID(rawValue: raw)
    return change(box) { $0.line(id: id)?.isFreight != $1.line(id: id)?.isFreight } _: { world throws(GameError) in
        try world.setLineFreight(id, to: isFreight != 0)
    }
}

/// Builds station `stationID` a freight yard at ``Freight/facilityCost`` by the
/// world's rules. `rgStatusAlreadyOwned` where there is one.
@c(rg_world_build_freight_facility)
public func worldBuildFreightFacility(_ handle: UnsafeMutableRawPointer?, _ stationID: Int64) -> Int32 {
    guard let box = WorldBox.from(handle), let raw = Int(exactly: stationID) else { return rgStatusInvalidTarget }
    return change(box) { world throws(GameError) in try world.buildFreightFacility(at: StationID(rawValue: raw)) }
}

/// Takes station `stationID`'s freight yard away, with what waits there.
@c(rg_world_remove_freight_facility)
public func worldRemoveFreightFacility(_ handle: UnsafeMutableRawPointer?, _ stationID: Int64) -> Int32 {
    guard let box = WorldBox.from(handle), let raw = Int(exactly: stationID) else { return rgStatusInvalidTarget }
    return change(box) { world throws(GameError) in try world.removeFreightFacility(at: StationID(rawValue: raw)) }
}
