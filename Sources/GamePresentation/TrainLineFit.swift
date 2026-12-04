import GameCore

// Decision 1047 (FUSE-BUY-CARD-FIT, the old version's question 2): the
// train types' card in the showroom says which kind of line a type suits,
// from its own figures, and on the line it is chosen for how many riders a
// day pay for one of its trains. Nothing is kept and the world is only
// read; no rule reads it.
//
// The old version's income was a type's room × how full it may get × its
// fare class × its trips a day, so a commuter train and an express were two
// kinds of business. Until decision 1138 fares belonged to the network
// alone, and since it a type has a fare class and a load limit
// (`TrainFareClassText.swift` says them on the same card); this line says
// what the type's other figures make true: big cars with many
// doors take a busy line's crowds, seated cars at speed a long ride, a small
// train a quiet line, and the sightseeing and mountain trains are what they
// are. Where the thresholds come from is in `docs/decisions/1047.md`.

/// The kind of line a train type suits (decision 1047).
public enum TrainLineFit: CaseIterable, Hashable, Sendable {
    /// Few riders: a small train is enough.
    case quietBranch
    /// Many riders: big cars that take crowds.
    case busyMain
    /// Long rides: seated cars, or high speed.
    case longDistance
    /// A sightseeing train: it draws visitors to the sights it calls near
    /// (decision 286).
    case sightseeing
    /// A mountain train: the only kind that climbs mountain track
    /// (decision 515).
    case mountain

    /// A car of at least this many riders takes a busy line's crowds.
    static let busyCar: Int64 = 200
    /// A car of at least this many riders with ``busyDoors`` doors or more
    /// does too: a commuter car (the EMU800, the Keikyu New 1000).
    static let commuterCar: Int64 = 120
    static let busyDoors: Int64 = 3
    /// A car of fewer riders than this is a seated car.
    static let seatedCar: Int64 = 60
    /// A seated car this fast or faster, km/h, is for long rides; slower,
    /// it is a small train for a quiet line (the steam train).
    static let longDistanceSpeed: Int64 = 100
    /// A train this fast or faster, km/h, is for long rides whatever its
    /// cars.
    static let highSpeed: Int64 = 200

    /// The kind of line `type` suits (`nil`: the standard car).
    public init(_ type: TrainType?) {
        let capacity = type?.ratedCapacityPerCar ?? Train.ratedCapacityPerCar
        let doors = type?.doorsPerCar ?? ServiceDwell.doorsPerCar
        let topSpeed = (type?.performance ?? .standard).topSpeed
        if type?.climbsMountains == true {
            self = .mountain
        } else if type?.isSightseeing == true {
            self = .sightseeing
        } else if type?.family == .highSpeed || topSpeed >= Self.highSpeed {
            self = .longDistance
        } else if capacity >= Self.busyCar || (capacity >= Self.commuterCar && doors >= Self.busyDoors) {
            self = .busyMain
        } else if capacity < Self.seatedCar && topSpeed >= Self.longDistanceSpeed {
            self = .longDistance
        } else {
            self = .quietBranch
        }
    }

    /// The card's line: "Best on busy main lines: big cars that take
    /// crowds."
    public func text(in language: DisplayLanguage) -> String {
        switch self {
        case .quietBranch:
            language.text(
                "Best on quiet branch lines, where a small train is enough.",
                "適合客少的支線，小車就夠載。"
            )
        case .busyMain:
            language.text(
                "Best on busy main lines: big cars that take crowds.",
                "適合客多的幹線：車廂大，載得了人潮。"
            )
        case .longDistance:
            language.text(
                "Best on long-distance runs: comfortable for long rides.",
                "適合長途：坐得久也舒服。"
            )
        case .sightseeing:
            language.text(
                "Best on scenic lines: it draws visitors to the sights it calls near.",
                "適合觀光路線：停靠站附近的景點會吸引更多遊客。"
            )
        case .mountain:
            language.text(
                "Made for mountain lines: it climbs track other trains cannot.",
                "專跑山線：爬得上其他車上不去的山區軌道。"
            )
        }
    }

    /// The SF Symbol beside the card's line.
    public var symbol: String {
        switch self {
        case .quietBranch: "leaf"
        case .busyMain: "person.3.fill"
        case .longDistance: "road.lanes"
        case .sightseeing: "camera"
        case .mountain: "mountain.2"
        }
    }
}

extension GameWorld {
    /// The fare between two of line `id`'s stops, averaged over every pair,
    /// in dollars: what decision 682's estimate takes a rider to pay when
    /// nothing says who rides, and what decision 1047's riders a day are
    /// counted at. `nil` for a company that keeps no books, a line that
    /// does not exist, a freight line, and when no fare is known.
    public func averageStopFare(onLine id: LineID) -> Double? {
        guard accounts.mode == .management, let line = line(id: id), !line.isFreight,
              let fare = meanStopFare(of: line), fare > 0
        else { return nil }
        return fare
    }

    /// The riders a day whose fares, at `fare` dollars a ride, pay the
    /// fixed running cost of one train of `type` with `cars` cars on a
    /// line (decision 1047): its day's cost (``dailyRunningCost(of:cars:)``)
    /// over the fare at the type's fare class (decision 1138), rounded up. Its trips cost more, as the card says
    /// beside it. `nil` when either is not more than nothing.
    public func breakEvenRiders(of type: TrainType?, cars: Int, fare: Double) -> Int64? {
        guard fare > 0 else { return nil }
        let cars = min(max(cars, Train.minimumCars), Train.maximumCars)
        let daily = Double(dailyRunningCost(of: type, cars: cars).amount) / 100
        guard daily > 0 else { return nil }
        // Decision 1138: each rider pays the type's fare class times the
        // fare.
        let paid = fare * Double(Train.fareClass(of: type)) / 1_000
        return Int64((daily / paid).rounded(.up))
    }
}

extension TrainLineFit {
    /// "On this line, about 1,200 riders a day pay this train's fixed cost
    /// (its trips cost more)."
    public static func breakEvenText(_ riders: Int64, in language: DisplayLanguage) -> String {
        language.text(
            "On this line, about \(riders.groupedText) riders a day pay this train's fixed cost (its trips cost more).",
            "在這條線上，每天約 \(riders.groupedText) 人次的票收可付這列車的固定開銷（行駛費另計）。"
        )
    }
}
