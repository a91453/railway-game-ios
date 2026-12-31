// Station expansion (decision 506): a station holds 4,000 waiting
// passengers (``StationPassengers/capacity``); the company can pay to
// expand it twice, to 8,000 and then 16,000, each once the station is busy
// enough. The owner, 2026-10-30, on a full station every day: 「要嗎不然每
// 天都一直滿」.
//
// The reference's metro quotas (`hsr.capacity.platform_expanded`,
// `metroQuotaFormatValue`, decision 506's mapping table) sell a station
// more room in steps; it has no ridership threshold, and its prices are its
// own currency's. The levels, prices and thresholds here are this
// project's, measured on the owner's 97.1 save (decision 506, 量到的).

/// How far a station has been expanded (decision 506).
public enum StationExpansion: Int, CaseIterable, Comparable, Codable, Sendable {
    /// The first expansion: a bigger concourse, 8,000 waiting.
    case concourse = 1
    /// The second: more platforms and a hall, 16,000 waiting.
    case hall = 2

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The first expansion, for a station not expanded yet.
    public static let first: StationExpansion = .concourse

    /// The expansion after this one, `nil` for the last.
    public var next: StationExpansion? { Self(rawValue: rawValue + 1) }

    /// How many passengers may wait at a station expanded this far.
    public var capacity: Int64 {
        switch self {
        case .concourse: 8_000
        case .hall: 16_000
        }
    }

    /// What this expansion costs, in cents (of the New Taiwan dollar,
    /// decision 499): NT$30 million, then NT$90 million, kept as a station
    /// asset (20 years). On the owner's save of long trips the first pays
    /// back within weeks at Taipei and Banqiao; a new game's short fares
    /// make it slower, not yet measured (decision 506, 量到的).
    public var price: Money {
        switch self {
        case .concourse: Money(3_000_000_000)
        case .hall: Money(9_000_000_000)
        }
    }

    /// The people a day (got on and off, a change once: the count the
    /// station's shops use, ``GameWorld/stationCommercePeople(of:onDay:)``)
    /// the station must have had yesterday before this expansion opens:
    /// 50,000, then 100,000. On the owner's save the first opens at its
    /// four busiest stations (Taipei, Banqiao, Hsinchu, Taichung) and at
    /// none of those a line left unserved; the second at Taipei, and at
    /// Banqiao once its first expansion brings it past 100,000.
    public var threshold: Int64 {
        switch self {
        case .concourse: 50_000
        case .hall: 100_000
        }
    }

    /// How many recent days an expansion looks back over for full days,
    /// today included (decision 534).
    public static let fullDaysWindow: Int64 = 7

    /// On how many of those days the station must have turned passengers
    /// away for want of room (decision 534).
    public static let fullDaysNeeded: Int64 = 4
}

extension Station {
    /// How many passengers may wait here (decision 506).
    public var capacity: Int64 {
        expansion?.capacity ?? StationPassengers.capacity
    }
}

extension GameWorld {
    // MARK: - Queries

    /// How many passengers may wait at station `id` (decision 506): 4,000,
    /// or its expansion's, and more for its links between storeys (decision
    /// 1854); 4,000 for an unknown station.
    public func stationCapacity(of id: StationID) -> Int64 {
        (station(id: id)?.capacity ?? StationPassengers.capacity) + undergroundCapacity(of: id)
    }

    /// The capacities of the expanded stations and of those with links
    /// between storeys, empty when none is: the
    /// release step looks a station up here only when one is.
    var expandedStationCapacities: [StationID: Int64] {
        var capacities: [StationID: Int64] = [:]
        for station in stations {
            if let expansion = station.expansion { capacities[station.id] = expansion.capacity }
        }
        for entry in underground.stations where entry.capacity > 0 {
            capacities[entry.station, default: StationPassengers.capacity] += entry.capacity
        }
        return capacities
    }

    /// The people through station `id` yesterday that an expansion's
    /// threshold is held to (decision 506): the day before today.
    public func stationExpansionPeople(of id: StationID) -> Int64 {
        let today = clock.now.seconds / 86_400
        guard today > 0 else { return 0 }
        return stationCommercePeople(of: id, onDay: today - 1)
    }

    /// On how many of the last ``StationExpansion/fullDaysWindow`` days
    /// (today included) station `id` turned a passenger away for want of
    /// room (decision 534).
    public func stationFullDays(of id: StationID) -> Int64 {
        guard let record = passengers.first(where: { $0.station == id }) else { return 0 }
        return record.fullDayCount(endingOn: clock.now.seconds / 86_400, window: StationExpansion.fullDaysWindow)
    }

    /// Whether station `id` filled often enough lately for an expansion to
    /// open: on ``StationExpansion/fullDaysNeeded`` of the last
    /// ``StationExpansion/fullDaysWindow`` days (decision 534; decision 506
    /// took one full day, yesterday or today, and a new game's one peak
    /// opened it for a day).
    public func stationWasFullLately(_ id: StationID) -> Bool {
        stationFullDays(of: id) >= StationExpansion.fullDaysNeeded
    }

    /// The expansion station `id` would get next, `nil` when it has had
    /// both or is not a station that can be expanded (a depot, or a signal
    /// station: decisions 1153 and 2194).
    public func nextStationExpansion(of id: StationID) -> StationExpansion? {
        guard let station = station(id: id), !station.isDepot, !station.isSignal else { return nil }
        guard let expansion = station.expansion else { return .first }
        return expansion.next
    }

    // MARK: - Commands

    /// Expands station `id` one step (decision 506), paying its price, kept
    /// as a station asset (20 years). The station must have had the
    /// step's threshold of people yesterday and turned passengers away
    /// for want of room on enough of the last days
    /// (``GameWorld/stationWasFullLately(_:)``, decision 534).
    ///
    /// - Throws, in this order: ``GameError/unknownStation(_:)``,
    ///   ``GameError/stationIsDepot(_:)``,
    ///   ``GameError/stationIsSignal(_:)`` (decision 1153),
    ///   ``GameError/stationExpansionMaxedOut``,
    ///   ``GameError/stationTooQuietToExpand(needed:)``,
    ///   ``GameError/stationNotFullToExpand``,
    ///   ``GameError/insufficientFunds(required:available:)``.
    public mutating func expandStation(at id: StationID) throws(GameError) {
        guard let index = stations.firstIndex(where: { $0.id == id }) else { throw .unknownStation(id) }
        guard !stations[index].isDepot else { throw .stationIsDepot(id) }
        guard !stations[index].isSignal else { throw .stationIsSignal(id) }
        let next: StationExpansion
        if let expansion = stations[index].expansion {
            guard let after = expansion.next else { throw .stationExpansionMaxedOut }
            next = after
        } else {
            next = .first
        }
        guard stationExpansionPeople(of: id) >= next.threshold else {
            throw .stationTooQuietToExpand(needed: next.threshold)
        }
        guard stationWasFullLately(id) else { throw .stationNotFullToExpand }
        let price = ruleModifiers.constructionCost(next.price)
        try economy.spend(price)
        setStationExpansion(next, at: index)
        acquireAsset(.stationExpansion, owner: id.rawValue, cost: price)
    }
}
