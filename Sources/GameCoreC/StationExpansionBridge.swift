import GameCore

// Decision 2515: a station's room to wait through the C interface: what the
// next expansion gives, costs and still needs, and expanding it. GameCore's
// command (decisions 506 and 534) decides everything; this only turns a
// station's number into its ID and a refusal into a status.

/// The station has had both expansions: `GameError.stationExpansionMaxedOut`.
public let rgStatusExpansionMaxedOut: Int32 = 12
/// Too few people went through it yesterday: `GameError.stationTooQuietToExpand`.
public let rgStatusStationTooQuiet: Int32 = 13
/// It has not been full on enough of the last days: `GameError.stationNotFullToExpand`.
public let rgStatusStationNotFull: Int32 = 14

/// How many Int64 ``worldStationExpansionOffer(_:_:_:_:)`` writes.
public let stationExpansionOfferStride = 12

/// Writes at most `count` of `[level, capacity, nextLevel, nextCapacity,
/// nextPriceCents, affordable, status, people, neededPeople, fullDays,
/// neededFullDays, fullDaysWindow]` for station `stationID` and gives how
/// many. Levels are 0 for none, then 1 and 2; the price is what this world's
/// rules charge; `status` is what ``worldExpandStation(_:_:_:_:)`` would answer
/// now; `people` went through it yesterday. The next level, its capacity, its
/// price, whether it can be paid and the people it needs are 0 at the top.
/// 0 for an unknown station, a depot or a signal station.
@c(rg_world_station_expansion_offer)
public func worldStationExpansionOffer(
    _ handle: UnsafeMutableRawPointer?, _ stationID: Int64, _ out: UnsafeMutablePointer<Int64>?, _ count: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), let out, count > 0, let raw = Int(exactly: stationID),
          let station = box.world.station(id: StationID(rawValue: raw)), !station.isDepot, !station.isSignal
    else { return 0 }
    let next = box.world.nextStationExpansion(of: station.id)
    let price = next.map { box.world.ruleModifiers.constructionCost($0.price) }
    // The command itself, on a copy: its own checks in its own order.
    var trial = box.world
    let values: [Int64] = [
        Int64(station.expansion?.rawValue ?? 0),
        station.capacity,
        Int64(next?.rawValue ?? 0),
        next?.capacity ?? 0,
        price?.amount ?? 0,
        price.map(box.world.economy.canAfford) == true ? 1 : 0,
        Int64(expand(station.id, in: &trial)),
        box.world.stationExpansionPeople(of: station.id),
        next?.threshold ?? 0,
        box.world.stationFullDays(of: station.id),
        StationExpansion.fullDaysNeeded,
        StationExpansion.fullDaysWindow,
    ]
    let written = min(Int(count), stationExpansionOfferStride)
    for index in 0..<written { out[index] = values[index] }
    return Int32(written)
}

/// Expands station `stationID` a step. On `rgStatusOk` its new level is in
/// `outLevel` and the price in `outPriceCents`; otherwise the world and they
/// stay as they were.
@c(rg_world_expand_station)
public func worldExpandStation(
    _ handle: UnsafeMutableRawPointer?, _ stationID: Int64,
    _ outLevel: UnsafeMutablePointer<Int64>?, _ outPriceCents: UnsafeMutablePointer<Int64>?
) -> Int32 {
    guard let box = WorldBox.from(handle), let raw = Int(exactly: stationID) else { return rgStatusInvalidTarget }
    let id = StationID(rawValue: raw)
    let status = expand(id, in: &box.world)
    guard status == rgStatusOk else { return status }
    // The 3D mesh here does not draw a station's expansion, and no line's price
    // depends on it: only the save's bytes are out of date.
    box.invalidateSaveCache()
    if let level = box.world.station(id: id)?.expansion {
        outLevel?.pointee = Int64(level.rawValue)
        // The price under the world's rules, whether or not its money is unlimited.
        outPriceCents?.pointee = box.world.ruleModifiers.constructionCost(level.price).amount
    }
    return rgStatusOk
}

/// Runs GameCore's command on `world`, which stays as it was when refused.
private func expand(_ id: StationID, in world: inout GameWorld) -> Int32 {
    do {
        try world.expandStation(at: id)
        return rgStatusOk
    } catch {
        return switch error {
        case .insufficientFunds: rgStatusInsufficientFunds
        case .stationExpansionMaxedOut: rgStatusExpansionMaxedOut
        case .stationTooQuietToExpand: rgStatusStationTooQuiet
        case .stationNotFullToExpand: rgStatusStationNotFull
        case .unknownStation, .stationIsDepot, .stationIsSignal: rgStatusInvalidTarget
        default: rgStatusFailed
        }
    }
}
