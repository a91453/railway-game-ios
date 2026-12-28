import GameCore

// Decision 2303 (build 185's playtest): buses, cable cars and ferries bring
// riders to the trains, but stood in three places: ferries inside the bus
// tool, cable cars last of the track network's modes, and on the 3D map both
// under More. They are now one way in, the Transit tool, with one row that
// chooses between them. Only the way in changed: a cable car is still put
// down by the network tool in its cable car mode, so the map's taps, the
// price and the commands are the ones it always had.

/// What the Transit tool puts down, in the order its row lists them.
public enum FeederMode: String, CaseIterable, Hashable, Sendable {
    case buses
    case cableways
    case ferries
    /// The player's own roads, for the buses.
    case roads

    /// The bus tool's mode it is, or `nil` for the cable car, which the
    /// network tool puts down.
    public var busMode: BusToolMode? {
        switch self {
        case .buses: .routes
        case .cableways: nil
        case .ferries: .ferries
        case .roads: .roads
        }
    }

    public init(_ busMode: BusToolMode) {
        switch busMode {
        case .routes: self = .buses
        case .roads: self = .roads
        case .ferries: self = .ferries
        }
    }

    /// Its name in the row: 公車, 纜車, 渡輪, 道路.
    public func title(in language: DisplayLanguage) -> String {
        busMode?.title(in: language) ?? NetworkToolMode.cableway.title(in: language)
    }
}

extension GameSession {
    /// What the Transit tool offers in this game: nothing in the tutorial or
    /// a lesson, which teach the railway.
    public var feederModes: [FeederMode] {
        offersBusTool ? FeederMode.allCases : []
    }

    /// What the Transit tool puts down now, or `nil` with another tool.
    public var feederMode: FeederMode? {
        switch tool {
        case .bus: FeederMode(busMode)
        case .network where networkMode == .cableway: .cableways
        case .select, .network, .train, .building: nil
        }
    }

    /// Chooses what the Transit tool puts down. What was picked for another
    /// of its modes is let go; the one already chosen keeps its own.
    public func setFeederMode(_ mode: FeederMode) {
        guard feederModes.contains(mode) else { return }
        lastFeederMode = mode
        guard mode != feederMode else { return }
        if let busMode = mode.busMode {
            selectTool(.bus)
            setBusMode(busMode)
        } else {
            selectTool(.network)
            setNetworkMode(.cableway)
        }
    }

    /// The track network's own modes, for its row: laying track, stations,
    /// removing, and once unlocked passing loops and depots. The cable car
    /// is the Transit tool's.
    public var trackModes: [NetworkToolMode] {
        NetworkToolMode.allCases.filter { $0 != .cableway && allows($0) }
    }
}
