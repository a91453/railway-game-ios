import GameCore

// Decision 2441: a station's shops through the C interface: what the next
// level costs, and building, upgrading and demolishing them. GameCore's
// commands (decision 222) decide everything; this only turns a station's
// number into its ID and a refusal into a status.

/// The station's shops are at their top level, or it has some already where
/// new ones were asked for: `GameError.stationCommerceMaxedOut`.
public let rgStatusCommerceMaxedOut: Int32 = 6
/// The station has no shops to upgrade or demolish: `GameError.noStationCommerce`.
public let rgStatusNoCommerce: Int32 = 7

/// How many Int64 ``worldStationCommerceOffer(_:_:_:_:)`` writes.
public let stationCommerceOfferStride = 4

/// Station `stationID` of the world, or `nil`; the number may be anything.
private func station(_ stationID: Int64, in world: GameWorld) -> Station? {
    Int(exactly: stationID).flatMap { world.station(id: StationID(rawValue: $0)) }
}

/// Writes at most `count` of `[level, nextLevel, nextPriceCents, affordable]`
/// for station `stationID` and gives how many: levels are 0 for none and 1 to
/// 3, the price is what this world's rules charge, and all after the level are
/// 0 at the top. 0 for an unknown station, a depot or a signal station.
@c(rg_world_station_commerce_offer)
public func worldStationCommerceOffer(
    _ handle: UnsafeMutableRawPointer?, _ stationID: Int64, _ out: UnsafeMutablePointer<Int64>?, _ count: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), let out, count > 0,
          let station = station(stationID, in: box.world), !station.isDepot, !station.isSignal
    else { return 0 }
    var values: [Int64] = [Int64(station.commerce?.rawValue ?? 0), 0, 0, 0]
    if let next = station.commerce.map(\.next) ?? .convenienceStore {
        let price = box.world.ruleModifiers.constructionCost(next.price)
        values[1] = Int64(next.rawValue)
        values[2] = price.amount
        values[3] = box.world.economy.canAfford(price) ? 1 : 0
    }
    let written = min(Int(count), stationCommerceOfferStride)
    for index in 0..<written { out[index] = values[index] }
    return Int32(written)
}

/// Builds a convenience store in station `stationID`. On `rgStatusOk` its
/// price is in `outPriceCents`; otherwise the world and it stay as they were.
@c(rg_world_build_station_commerce)
public func worldBuildStationCommerce(
    _ handle: UnsafeMutableRawPointer?, _ stationID: Int64, _ outPriceCents: UnsafeMutablePointer<Int64>?
) -> Int32 {
    changeCommerce(handle, stationID, outPriceCents) { world, id throws(GameError) in
        try world.buildStationCommerce(at: id)
    }
}

/// Builds station `stationID`'s shops up a level, as ``worldBuildStationCommerce(_:_:_:)``.
@c(rg_world_upgrade_station_commerce)
public func worldUpgradeStationCommerce(
    _ handle: UnsafeMutableRawPointer?, _ stationID: Int64, _ outPriceCents: UnsafeMutablePointer<Int64>?
) -> Int32 {
    changeCommerce(handle, stationID, outPriceCents) { world, id throws(GameError) in
        try world.upgradeStationCommerce(at: id)
    }
}

/// Demolishes station `stationID`'s shops; nothing of their price comes back.
@c(rg_world_demolish_station_commerce)
public func worldDemolishStationCommerce(_ handle: UnsafeMutableRawPointer?, _ stationID: Int64) -> Int32 {
    changeCommerce(handle, stationID, nil) { world, id throws(GameError) in
        try world.demolishStationCommerce(at: id)
    }
}

/// Runs `command` and says what became of it. The price is the new level's
/// under the world's rules, whether or not the game's money is unlimited.
private func changeCommerce(
    _ handle: UnsafeMutableRawPointer?, _ stationID: Int64, _ outPriceCents: UnsafeMutablePointer<Int64>?,
    _ command: (inout GameWorld, StationID) throws(GameError) -> Void
) -> Int32 {
    guard let box = WorldBox.from(handle), let raw = Int(exactly: stationID) else { return rgStatusInvalidTarget }
    let id = StationID(rawValue: raw)
    do {
        // GameCore's commands leave the world as it was when they throw.
        try command(&box.world, id)
    } catch {
        return switch error {
        case .insufficientFunds: rgStatusInsufficientFunds
        case .stationCommerceMaxedOut: rgStatusCommerceMaxedOut
        case .noStationCommerce: rgStatusNoCommerce
        case .unknownStation, .stationIsDepot, .stationIsSignal: rgStatusInvalidTarget
        default: rgStatusFailed
        }
    }
    // The 3D mesh here draws no shops, and no line's price depends on them:
    // only the save's bytes are out of date.
    box.invalidateSaveCache()
    if let level = box.world.station(id: id)?.commerce {
        outPriceCents?.pointee = box.world.ruleModifiers.constructionCost(level.price).amount
    }
    return rgStatusOk
}
