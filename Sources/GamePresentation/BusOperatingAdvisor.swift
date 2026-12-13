import GameCore

// Decision 1409: a read-only advisor for a bus body's running cost per
// bus-kilometre and what it is made of, how long it stands at a stop, and
// whether it fits under a region's height limit and a bridge or tunnel.
// Integers only (centimetres, milliseconds, metres, Money's cents, parts
// per thousand), value types, nothing saved and nothing that changes the
// simulation: GameCore's `BusVehicleKind` keeps its capacity, seats, speed
// and cost per kilometre, which the profiles of the existing kinds read
// rather than copy. The three double-deckers are planning references, not
// vehicles a route can run.

/// Double-deckers the advisor plans for; not GameCore vehicles (decision 1409).
public enum PlannedDoubleDeckerKind: String, CaseIterable, Hashable, Sendable {
    /// A Hong Kong style 12 m three-axle diesel double-decker.
    case doubleDecker
    /// The same body with a battery.
    case doubleDeckerElectric
    /// A single-door sightseeing double-decker with an open upper deck.
    case openTopSightseeing
}

/// A bus body the advisor knows: one of GameCore's kinds, or a planned double-decker.
public enum BusOperatingVehicle: Hashable, Sendable {
    case existing(BusVehicleKind)
    case planned(PlannedDoubleDeckerKind)

    /// Every existing kind, then every planned one.
    public static var allCases: [BusOperatingVehicle] {
        BusVehicleKind.allCases.map { .existing($0) } + PlannedDoubleDeckerKind.allCases.map { .planned($0) }
    }
}

/// What a bus burns for each kilometre it runs.
public enum BusEnergyUse: Hashable, Sendable {
    case dieselMillilitresPerKilometre(Int64)
    case electricWattHoursPerKilometre(Int64)

    /// Millilitres of diesel or watt-hours a kilometre.
    public var perKilometre: Int64 {
        switch self {
        case .dieselMillilitresPerKilometre(let amount), .electricWattHoursPerKilometre(let amount): amount
        }
    }

    public var isElectric: Bool {
        if case .electricWattHoursPerKilometre = self { return true }
        return false
    }
}

/// A bus-kilometre's running cost split into its parts, Money's cents.
public struct BusCostPerKilometre: Hashable, Sendable {
    public let energy: Money
    public let maintenance: Money
    public let driver: Money
    public let depreciation: Money

    public init(energy: Int64, maintenance: Int64, driver: Int64, depreciation: Int64) {
        self.energy = Money(energy)
        self.maintenance = Money(maintenance)
        self.driver = Money(driver)
        self.depreciation = Money(depreciation)
    }

    /// The parts' sum, exactly.
    public var total: Money {
        Money(energy.amount + maintenance.amount + driver.amount + depreciation.amount)
    }
}

/// A bus body's size, height, running cost and stop time (decision 1409).
public struct BusOperatingProfile: Hashable, Sendable {
    public let vehicle: BusOperatingVehicle
    /// Its overall height, centimetres.
    public let heightCentimetres: Int64
    public let seats: Int64
    public let standing: Int64
    /// What it costs to run a kilometre; for an existing kind its sum is
    /// GameCore's ``BusVehicleKind/costPerKilometre``.
    public let costPerKilometre: BusCostPerKilometre
    /// Whether ``costPerKilometre`` carries the bus's purchase written off
    /// over its kilometres. GameCore's electric bus does not: its 0.75 of a
    /// standard bus is the cheaper power and upkeep alone, the dearer bus
    /// being paid in its ``BusVehicleKind/price`` when bought.
    public let depreciationInRunningCost: Bool
    public let energy: BusEnergyUse
    /// What each rider's boarding or alighting time is multiplied by,
    /// thousandths: 1000 for a standard two-door low-floor bus.
    public let dwellFactorPerMille: Int64

    /// Seated and standing places together.
    public var capacity: Int64 { seats + standing }

    /// Its cost per kilometre against a standard bus's, thousandths, rounded half up.
    public var costCoefficientPerMille: Int64 {
        let standard = BusVehicleKind.standard.costPerKilometre.amount
        return (costPerKilometre.total.amount * 1_000 + standard / 2) / standard
    }

    /// The profile of a vehicle.
    public static func profile(for vehicle: BusOperatingVehicle) -> BusOperatingProfile {
        switch vehicle {
        case .existing(let kind): existing(kind)
        case .planned(let kind): planned(kind)
        }
    }

    /// Every vehicle's profile, in ``BusOperatingVehicle/allCases``'s order.
    public static var all: [BusOperatingProfile] {
        BusOperatingVehicle.allCases.map(profile(for:))
    }

    // GameCore's own kinds: seats and capacity from GameCore; heights from
    // the buses each stands for (Taipei's 12 m electric low-floor bus 3.279 m,
    // Japan's 10.5 m electric 3.33 m, Taiwan's 3.5 m limit for a new
    // two-axle coach; minibus and articulated not measured); cost split
    // about 55 driver, 20 energy, 25 upkeep and write-off for a standard bus.
    private static func existing(_ kind: BusVehicleKind) -> BusOperatingProfile {
        let height: Int64, cost: BusCostPerKilometre, energy: BusEnergyUse, dwell: Int64
        var depreciation = true
        switch kind {
        case .minibus:
            height = 290
            cost = BusCostPerKilometre(energy: 700, maintenance: 400, driver: 2_200, depreciation: 300)
            energy = .dieselMillilitresPerKilometre(250)
            dwell = 1_200
        case .standard:
            height = 328
            cost = BusCostPerKilometre(energy: 1_200, maintenance: 800, driver: 3_300, depreciation: 700)
            energy = .dieselMillilitresPerKilometre(450)
            dwell = 1_000
        case .electric:
            height = 333
            cost = BusCostPerKilometre(energy: 800, maintenance: 400, driver: 3_300, depreciation: 0)
            energy = .electricWattHoursPerKilometre(1_100)
            dwell = 1_000
            depreciation = false
        case .articulated:
            height = 320
            cost = BusCostPerKilometre(energy: 2_400, maintenance: 2_100, driver: 3_300, depreciation: 1_800)
            energy = .dieselMillilitresPerKilometre(650)
            dwell = 875
        case .coach:
            height = 350
            cost = BusCostPerKilometre(energy: 1_600, maintenance: 1_100, driver: 3_600, depreciation: 900)
            energy = .dieselMillilitresPerKilometre(300)
            dwell = 1_500
        }
        return BusOperatingProfile(
            vehicle: .existing(kind), heightCentimetres: height, seats: kind.seats, standing: kind.capacity - kind.seats,
            costPerKilometre: cost, depreciationInRunningCost: depreciation, energy: energy, dwellFactorPerMille: dwell
        )
    }

    // The planned double-deckers: Hong Kong's 12 m buses (4.4 m, 130 riders
    // of whom 85 seated; the electric one 4.3 m, 120 and 82), Taipei's
    // open-top sightseeing bus (about 4.0 m, 56 seats, nobody standing).
    // A double-decker keeps one driver, burns about 1.5 times the fuel and
    // costs about 1.8 times the upkeep and write-off: 1.30 of a standard bus.
    private static func planned(_ kind: PlannedDoubleDeckerKind) -> BusOperatingProfile {
        switch kind {
        case .doubleDecker:
            BusOperatingProfile(
                vehicle: .planned(kind), heightCentimetres: 440, seats: 85, standing: 45,
                costPerKilometre: BusCostPerKilometre(energy: 1_800, maintenance: 1_400, driver: 3_300, depreciation: 1_300),
                depreciationInRunningCost: true, energy: .dieselMillilitresPerKilometre(651), dwellFactorPerMille: 1_100
            )
        case .doubleDeckerElectric:
            BusOperatingProfile(
                vehicle: .planned(kind), heightCentimetres: 430, seats: 82, standing: 38,
                costPerKilometre: BusCostPerKilometre(energy: 1_000, maintenance: 600, driver: 3_300, depreciation: 1_250),
                depreciationInRunningCost: true, energy: .electricWattHoursPerKilometre(1_350), dwellFactorPerMille: 1_100
            )
        case .openTopSightseeing:
            BusOperatingProfile(
                vehicle: .planned(kind), heightCentimetres: 400, seats: 56, standing: 0,
                costPerKilometre: BusCostPerKilometre(energy: 1_800, maintenance: 1_400, driver: 3_300, depreciation: 1_300),
                depreciationInRunningCost: true, energy: .dieselMillilitresPerKilometre(651), dwellFactorPerMille: 1_800
            )
        }
    }
}

/// A region's legal height limit for a bus, centimetres (decision 1409).
public enum BusClearanceRegion: String, CaseIterable, Hashable, Sendable {
    /// Hong Kong, a double-decker: 4.6 m.
    case hongKong
    /// Taiwan, a double-decker: 4.4 m.
    case taiwanDoubleDecker
    /// Taiwan, an open-top double-decker or one cleared for expressways: 4.0 m.
    case taiwanOpenTopOrExpressway
    /// Japan, a road's general limit: 3.8 m.
    case japanGeneralRoad
    /// Japan, a road designated for taller vehicles: 4.1 m.
    case japanDesignatedRoad

    public var statutoryLimitCentimetres: Int64 {
        switch self {
        case .hongKong: 460
        case .taiwanDoubleDecker: 440
        case .taiwanOpenTopOrExpressway: 400
        case .japanGeneralRoad: 380
        case .japanDesignatedRoad: 410
        }
    }
}

/// Whether a bus may pass: under the region's legal limit, and under a
/// bridge's or tunnel's clearance when there is one (decision 1409).
public struct ClearanceCheck: Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case clear
        /// Under the structure, but by less than ``ClearanceCheck/tightMarginCentimetres``.
        case tightMargin
        case exceedsStatutoryLimit
        case exceedsStructureClearance
    }

    /// A structure's clearance left above the bus below which it is tight: 20 cm.
    public static let tightMarginCentimetres: Int64 = 20

    public let vehicleHeightCentimetres: Int64
    public let region: BusClearanceRegion
    public let structureClearanceCentimetres: Int64?

    public init(vehicleHeightCentimetres: Int64, region: BusClearanceRegion, structureClearanceCentimetres: Int64? = nil) {
        self.vehicleHeightCentimetres = vehicleHeightCentimetres
        self.region = region
        self.structureClearanceCentimetres = structureClearanceCentimetres
    }

    public init(profile: BusOperatingProfile, region: BusClearanceRegion, structureClearanceCentimetres: Int64? = nil) {
        self.init(vehicleHeightCentimetres: profile.heightCentimetres, region: region, structureClearanceCentimetres: structureClearanceCentimetres)
    }

    /// The legal limit less the bus's height; below 0 when it is over.
    public var statutoryMarginCentimetres: Int64 {
        region.statutoryLimitCentimetres - vehicleHeightCentimetres
    }

    /// The structure's clearance less the bus's height, `nil` with no structure.
    public var structureMarginCentimetres: Int64? {
        structureClearanceCentimetres.map { $0 - vehicleHeightCentimetres }
    }

    /// The smaller of the two margins.
    public var marginCentimetres: Int64 {
        min(statutoryMarginCentimetres, structureMarginCentimetres ?? statutoryMarginCentimetres)
    }

    /// The first thing wrong, the legal limit before the structure; a bus
    /// standing exactly at the legal limit is legal and clear of it.
    public var outcome: Outcome {
        if statutoryMarginCentimetres < 0 { return .exceedsStatutoryLimit }
        guard let structure = structureMarginCentimetres else { return .clear }
        if structure < 0 { return .exceedsStructureClearance }
        if structure < Self.tightMarginCentimetres { return .tightMargin }
        return .clear
    }

    /// Whether the bus may pass, tight or not.
    public var isPermitted: Bool {
        outcome == .clear || outcome == .tightMargin
    }
}

/// How long a bus stands at a stop, milliseconds (decision 1409).
public struct BusDwellEstimate: Hashable, Sendable {
    /// Opening and closing the doors.
    public let doorMilliseconds: Int64
    /// The riders getting on and off, the body's factor applied.
    public let passengerMilliseconds: Int64
    /// Whether the riders on board passed the crowding threshold.
    public let crowded: Bool

    public var totalMilliseconds: Int64 { doorMilliseconds + passengerMilliseconds }
    /// Whole seconds, rounded up.
    public var totalSeconds: Int64 { (totalMilliseconds + 999) / 1_000 }
}

/// One day of a route's running for a bus body: its kilometres, energy and
/// cost split into parts whose sum is the cost (decision 1409).
public struct BusDailyOperatingEstimate: Hashable, Sendable {
    /// Every bus's metres together: departures × 2 × the route's metres,
    /// as GameCore's ``BusRoute/dailyCost`` counts them.
    public let fleetMetres: Int64
    /// The fleet's metres shared by its buses, rounded down; 0 with no bus.
    public let metresPerBus: Int64
    /// Millilitres of diesel or watt-hours, rounded half up.
    public let energyUse: Int64
    public let energy: Money
    public let maintenance: Money
    public let driver: Money
    public let depreciation: Money
    /// The day's cost, rounded half up exactly as GameCore's ``BusRoute/dailyCost``.
    public let total: Money
}

/// The advisor's sums (decision 1409).
public enum BusOperatingAdvisor {
    /// Opening and closing the doors at a stop: 4 s.
    public static let doorBaseMilliseconds: Int64 = 4_000
    /// A rider boarding or alighting with a smart card: 2.75 s.
    public static let perPassengerMilliseconds: Int64 = 2_750
    /// Each rider's extra time when the bus is crowded: 0.5 s.
    public static let crowdingExtraMilliseconds: Int64 = 500
    /// Crowded when riders on board pass this share of the seats, thousandths: 140%.
    public static let crowdingThresholdPerMille: Int64 = 1_400

    /// A stop's time for `boarding` and `alighting` riders with `onBoard`
    /// riders aboard. Each count is held between 0 and the bus's capacity,
    /// so the sum never overflows.
    public static func dwell(_ profile: BusOperatingProfile, boarding: Int64, alighting: Int64, onBoard: Int64) -> BusDwellEstimate {
        let capacity = profile.capacity
        let boarding = min(max(boarding, 0), capacity)
        let alighting = min(max(alighting, 0), capacity)
        let onBoard = min(max(onBoard, 0), capacity)
        let crowded = onBoard * 1_000 > profile.seats * crowdingThresholdPerMille
        let each = perPassengerMilliseconds + (crowded ? crowdingExtraMilliseconds : 0)
        let passengers = ((boarding + alighting) * each * profile.dwellFactorPerMille + 500) / 1_000
        return BusDwellEstimate(doorMilliseconds: doorBaseMilliseconds, passengerMilliseconds: passengers, crowded: crowded)
    }

    /// A route's day for `buses` buses of a body making `dailyDepartures`
    /// over `routeMetres`. Energy, upkeep and write-off are rounded down and
    /// the driver takes what is left, so the four parts add up to the total.
    public static func dailyEstimate(_ profile: BusOperatingProfile, routeMetres: Int64, dailyDepartures: Int64, buses: Int64) -> BusDailyOperatingEstimate {
        let fleet = max(dailyDepartures, 0) * 2 * max(routeMetres, 0)
        let cost = profile.costPerKilometre
        let total = (fleet * cost.total.amount + 500) / 1_000
        let energy = fleet * cost.energy.amount / 1_000
        let maintenance = fleet * cost.maintenance.amount / 1_000
        let depreciation = fleet * cost.depreciation.amount / 1_000
        return BusDailyOperatingEstimate(
            fleetMetres: fleet,
            metresPerBus: buses > 0 ? fleet / buses : 0,
            energyUse: (fleet * profile.energy.perKilometre + 500) / 1_000,
            energy: Money(energy),
            maintenance: Money(maintenance),
            driver: Money(total - energy - maintenance - depreciation),
            depreciation: Money(depreciation),
            total: Money(total)
        )
    }
}
