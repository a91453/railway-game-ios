// Express cargo (decision 1802): a yard that sends goods may send them as
// express instead, fewer tons that pay three times as much when they arrive
// as soon as promised, less the longer they take, and never less than
// goods. It is not a kind of cargo (``CargoKind``): the yard says it sends
// express (``StationFreight/isExpress``), and what it loads keeps the hour
// it was loaded (``CargoGroup/loadedHour``).
//
// Its time runs only while it is on a train, from the end of the hour it was
// loaded in, so waiting in the yard costs nothing and what was loaded within
// an hour is one group.

/// The rules of express cargo (decision 1802).
public enum ExpressCargo {
    /// What a yard makes of express, in percent of what it makes of goods.
    public static let supplyPercent: Int64 = 40
    /// How many times goods' price a ton pays for a kilometre when it is on
    /// time.
    public static let priceFactor: Int64 = 3
    /// The seconds promised for any distance, and the kilometres an hour
    /// promised beyond them.
    public static let promisedBase: Int64 = 1_800
    public static let promisedSpeed: Int64 = 40

    /// The thousandths of the full price paid at each twentieth of the time
    /// promised, from 0 to 3 times it: `334 + 666 ÷ (1 + e^(6(r − 1.5)))`,
    /// rounded half up.
    public static let timeTable: [Int64] = [
        1000, 1000, 1000, 1000, 1000, 1000, 1000, 999, 999, 999,
        998, 998, 997, 996, 995, 993, 990, 987, 982, 976,
        968, 958, 945, 927, 906, 879, 846, 807, 764, 717,
        667, 617, 570, 527, 488, 455, 428, 407, 389, 376,
        366, 358, 352, 347, 344, 341, 339, 338, 337, 336,
        336, 335, 335, 335, 334, 334, 334, 334, 334, 334,
        334,
    ]
    /// The thousandths of the time promised between two rows.
    static let tableStep: Int64 = 50

    /// The seconds promised for `distance` world units.
    public static func promisedSeconds(distance: Int64) -> Int64 {
        promisedBase + distance * GameTime.secondsPerHour / (promisedSpeed * 1_000 * WorldCoordinate.unitsPerMetre)
    }

    /// The thousandths of the full price paid after `ratio` thousandths of
    /// the time promised, between the rows in proportion, rounded down.
    public static func timePermille(ratio: Int64) -> Int64 {
        let row = Int(max(0, ratio) / tableStep)
        guard row + 1 < timeTable.count else { return timeTable[timeTable.count - 1] }
        let part = max(0, ratio) % tableStep
        return (timeTable[row] * (tableStep - part) + timeTable[row + 1] * part) / tableStep
    }

    /// The thousandths of the full price paid for `distance` world units in
    /// `seconds` on board.
    public static func timePermille(seconds: Int64, distance: Int64) -> Int64 {
        let promised = promisedSeconds(distance: distance)
        // From three times the time promised on the price is the last row's.
        return timePermille(ratio: min(max(0, seconds), 3 * promised) * 1_000 / promised)
    }

    /// What `tons` tons pay for `distance` world units in `seconds` on
    /// board, in whole dollars, half up.
    static func fare(tons: Int64, distance: Int64, seconds: Int64) -> Money {
        let rate = Freight.centsPerTonKilometre * priceFactor * timePermille(seconds: seconds, distance: distance)
        let product = (tons * distance).multipliedFullWidth(by: rate)
        return GameWorld.wholeDollars((WorldCoordinate.unitsPerMetre * 1_000 * 1_000).dividingFullWidth(product).quotient)
    }

    /// The seconds cargo loaded in hour `hour` has been on board at `now`,
    /// from that hour's end.
    static func secondsOnBoard(loadedHour hour: Int64, at now: GameTime) -> Int64 {
        max(0, now.seconds - (hour + 1) * GameTime.secondsPerHour)
    }
}

extension FreightState {
    /// Whether a yard sends express or a train carries some.
    var hasExpress: Bool {
        facilities.contains(where: \.isExpress) || loads.contains { $0.groups.contains { $0.loadedHour != nil } }
    }

    /// Every yard sends ordinary goods, and express on board is goods from
    /// now on: no ton is lost.
    mutating func dropExpress() {
        for index in facilities.indices { facilities[index].isExpress = false }
        for slot in loads.indices where loads[slot].groups.contains(where: { $0.loadedHour != nil }) {
            var merged: [CargoGroup] = []
            for group in loads[slot].groups {
                if let same = merged.firstIndex(where: { $0.origin == group.origin && $0.kind == group.kind }) {
                    merged[same].tons += group.tons
                } else {
                    merged.append(CargoGroup(origin: group.origin, kind: group.kind, tons: group.tons))
                }
            }
            loads[slot].groups = merged
        }
    }
}

extension GameWorld {
    /// Whether station `id`'s yard sends express cargo (decision 1802).
    public func sendsExpress(at id: StationID) -> Bool {
        freightFacility(at: id)?.isExpress ?? false
    }

    /// Sets whether station `id`'s yard sends its goods as express (decision
    /// 1802). Free. A yard that starts to keeps
    /// ``ExpressCargo/supplyPercent`` of the tons waiting and loses the
    /// rest, as it makes that much less of it; one that stops sends what
    /// waits as goods. A yard that sends building materials sends goods
    /// from then on.
    ///
    /// - Throws, checked in this order: ``GameError/freightNotEnabled``
    ///   without freight or while the deeper economy is off, or
    ///   ``GameError/noFreightFacility(_:)``.
    public mutating func setFreightExpress(at id: StationID, to enabled: Bool) throws(GameError) {
        guard var state = freight, economyDepth else { throw .freightNotEnabled }
        guard let index = state.facilityIndex(of: id) else { throw .noFreightFacility(id) }
        guard state.facilities[index].isExpress != enabled else { return }
        if enabled {
            let kept = state.facilities[index].stock * ExpressCargo.supplyPercent / 100
            state.count(state.facilities[index].stock - kept, in: \.lost)
            state.facilities[index].stock = kept
            state.facilities[index].product = .goods
        }
        state.facilities[index].isExpress = enabled
        freight = state
    }
}
