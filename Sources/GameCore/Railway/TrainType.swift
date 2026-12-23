// Train types: how many passengers a car carries and how many doors it has
// (Phase 7 groundwork, ported from the owner's `Ci/` reference's
// `TRAIN_TYPES`). A train rates `round(ppc × cars)` (`getTrainCap`) and takes
// `round(rated × 1.1)` (`getMetroTrainOperationalCap`,
// `METRO_TRAIN_OPERATIONAL_LOAD_FACTOR`), but for a type that never
// overloads.
//
// Since decision 225 each type's numbers are a row of the built-in catalog
// (`TrainTypeCatalog.swift`, which says where each number comes from); a
// type is its row, known by its code.

/// A type of train car (the reference's `TRAIN_TYPES`): what a car is rated
/// to carry and how many doors it has, one row of ``TrainTypeCatalog``. A
/// train without a type has the standard car of G1b: 320 passengers and four
/// doors.
public struct TrainType: RawRepresentable, Hashable, Codable, CaseIterable, Sendable {
    /// Its row in ``TrainTypeCatalog/builtIn``.
    let row: Int

    /// The type with code `rawValue`, or `nil` for a code no type has.
    public init?(rawValue: String) {
        guard let row = TrainTypeCatalog.rowByCode[rawValue] else { return nil }
        self.row = row
    }

    private init(row: Int) {
        self.row = row
    }

    /// A type the catalog lists; traps on a code it does not.
    private init(listed code: String) {
        guard let type = Self(rawValue: code) else { preconditionFailure("No train type has the code \(code).") }
        self = type
    }

    /// Its code: what saves, golden scenarios and replays store.
    public var rawValue: String { TrainTypeCatalog.builtIn[row].code }

    /// Its row of the catalog.
    public var spec: TrainTypeSpec { TrainTypeCatalog.builtIn[row] }

    /// Every type, in the catalog's order.
    public static let allCases: [TrainType] = TrainTypeCatalog.builtIn.indices.map(TrainType.init(row:))

    public static let a = TrainType(listed: "A")
    public static let b = TrainType(listed: "B")
    public static let c = TrainType(listed: "C")
    public static let l = TrainType(listed: "L")
    public static let d = TrainType(listed: "D")
    public static let apm = TrainType(listed: "APM")
    public static let maglev = TrainType(listed: "MAGLEV")
    public static let skyRail = TrainType(listed: "SKYRAIL")
    public static let monorail = TrainType(listed: "MONORAIL")
    /// A steam train of the 1890s (decision 153): small four-wheeled
    /// coaches behind a tank engine, slow on its way. Not one of the
    /// reference's types.
    public static let steam = TrainType(listed: "STEAM")
    /// A high-speed train set (decision 168): long cars with two doors a
    /// side, rated 80 persons, which never takes more than it is rated for.
    /// Not one of the reference's `TRAIN_TYPES`: its `HSR_TRAIN_*` options.
    public static let highSpeed = TrainType(listed: "HSR")
    /// The Taiwan Railway's EMU3000 express (decision 169): twelve cars of
    /// 45 seats, two doors a side. Not one of the reference's types: neither
    /// reference has a Taiwanese train but its high-speed options.
    public static let emu3000 = TrainType(listed: "EMU3000")
    /// The Taiwan Railway's EMU100 express (decision 252).
    public static let emu100 = TrainType(listed: "EMU100")
    /// Chu-Kuang coaches behind an E200 electric locomotive (decision 252),
    /// as one set whose cars are the coaches.
    public static let e200ChuKuang = TrainType(listed: "E200CK")
    /// Chu-Kuang coaches behind an E500 (decision 252).
    public static let e500ChuKuang = TrainType(listed: "E500CK")
    /// Chu-Kuang coaches behind an R100 diesel (decision 252).
    public static let r100ChuKuang = TrainType(listed: "R100CK")
    /// Chu-Kuang coaches behind an R200 diesel (decision 252).
    public static let r200ChuKuang = TrainType(listed: "R200CK")
    /// The Hai-Feng tourist train (decision 252).
    public static let haiFeng = TrainType(listed: "HAIFENG")
    /// The Blue Train (藍皮解憂號, decision 286): old blue coaches behind an
    /// R100-class diesel, as one set whose cars are the coaches.
    public static let blueTrain = TrainType(listed: "BLUE")
    /// The Shan-Lan (山嵐號, decision 286, later): the Hai-Feng's sister, the
    /// same EMU500 rebuild.
    public static let shanLan = TrainType(listed: "SHANLAN")
    /// The Ming-Ri (鳴日號, decision 286, later): luxury coaches behind an
    /// E500, as one set whose cars are the coaches.
    public static let mingRi = TrainType(listed: "MINGRI")
    /// The Formosa Star (環島之星, decision 286, later, third): Chu-Kuang
    /// coaches behind an E500, round the island every day.
    public static let formosaStar = TrainType(listed: "STAR")
    /// The Midsummer Formosa (仲夏寶島號, decision 286, later, fourth):
    /// Chu-Kuang coaches behind the CT273 steam locomotive. Not the steam
    /// train of decision 153 (``steam``), which only an era offers.
    public static let midsummerFormosa = TrainType(listed: "SUMMER")
    /// The Alishan Forest Railway's train (阿里山林鐵, decision 515): small
    /// coaches behind a diesel, the only type that climbs mountain track.
    public static let alishan = TrainType(listed: "ALISHAN")
    /// The Taroko tilting express, TEMU1000 (decision 961).
    public static let taroko = TrainType(listed: "TAROKO")
    /// The Puyuma tilting express, TEMU2000 (decision 961).
    public static let puyuma = TrainType(listed: "PUYUMA")
    /// The Taiwan Railway's EMU800 local train (decision 961).
    public static let emu800 = TrainType(listed: "EMU800")
    /// The push-pull Tze-Chiang: coaches between two power cars, as one
    /// set whose cars are the coaches (decision 961).
    public static let pushPull = TrainType(listed: "PUSHPULL")
    /// The DR3100 diesel Tze-Chiang (decision 961).
    public static let dr3100 = TrainType(listed: "DR3100")
    /// The DR1000 diesel railcar of the branch lines (decision 961).
    public static let dr1000 = TrainType(listed: "DR1000")
    /// Taipei Metro's C381 (decision 961).
    public static let c381 = TrainType(listed: "C381")
    /// The Keikyu New 1000 (京急新1000形, decision 986): a standard-gauge
    /// commuter EMU of 18 m cars.
    public static let keikyuNew1000 = TrainType(listed: "KEIKYU1000")
    /// JR East's four-door commuter EMU of 20.0 m cars (the E233 and E235
    /// series, decision 1855): the trains of the `jreast` lines, on no menu
    /// while Tokyo's map is not open.
    public static let jrEastCommuter = TrainType(listed: "JREAST20")

    /// The reference's main types, offered everywhere
    /// (`LINE_TRAIN_TYPE_MAIN`); the others are its extras
    /// (`LINE_TRAIN_TYPE_EXTRA`).
    public static let main: [TrainType] = allCases.filter { $0.spec.offer == .referenceMain }

    /// The reference's types (`TRAIN_TYPES`), main and extra: every type
    /// but this project's own (the steam train of decision 153, the
    /// high-speed set of decision 168 and the EMU3000 of decision 169).
    public static let reference: [TrainType] = allCases.filter { [.referenceMain, .referenceExtra].contains($0.spec.offer) }

    /// The types a world without an era offers: every type but those only
    /// an era offers (decisions 153, 168 and 169).
    public static let offered: [TrainType] = allCases.filter { $0.spec.offer != .eraOnly }

    /// The type the reference gives a new line (`_lineFormState.type`, and
    /// `normalizeLineTrainTypeForCityKey`'s fallback).
    public static let referenceDefault: TrainType = .b

    /// Passengers a car is rated for (`TRAIN_TYPES[type].ppc`).
    public var ratedCapacityPerCar: Int64 { TrainTypeCatalog.builtIn[row].ratedCapacityPerCar }

    /// Whether a train of this type took up to 1.1 times what it is rated
    /// for before decision 1138 (`METRO_TRAIN_OPERATIONAL_LOAD_FACTOR`):
    /// every type but the high-speed set, which never overloads (decision
    /// 168). A train saved before decision 1138 still does; one bought
    /// since takes its type's ``loadLimit``.
    public var overloads: Bool { TrainTypeCatalog.builtIn[row].overloads }

    /// What a rider who boards a train of this type pays, in thousandths
    /// of the trip's fare (decision 1138).
    public var fareClass: Int64 { TrainTypeCatalog.builtIn[row].fareClass }

    /// How many passengers a train of this type takes at most, in
    /// thousandths of what it is rated for (decision 1138).
    public var loadLimit: Int64 { TrainTypeCatalog.builtIn[row].loadLimit }

    /// Doors on a car's platform side (gap: the reference has no doors).
    public var doorsPerCar: Int64 { TrainTypeCatalog.builtIn[row].doorsPerCar }

    /// How a train of this type runs, when the type has its own way
    /// (decision 153): the steam train's ``TrainPerformance/steam``, the
    /// high-speed set's ``TrainPerformance/highSpeed`` (`PERF_HSR`) and the
    /// EMU3000's ``TrainPerformance/emu3000``. Every other type runs as the
    /// train is set to.
    public var performance: TrainPerformance? { TrainTypeCatalog.builtIn[row].performance }

    /// How far apart its cars stand in a world with real car lengths, in
    /// world units (decision 227).
    public var carLength: Int64 { TrainTypeCatalog.builtIn[row].carLength }

    /// Its family in the catalogue (decision 224).
    public var family: TrainFamily { TrainTypeCatalog.builtIn[row].family }

    /// Whether it is a high-speed set (decision 168): its family is high
    /// speed.
    public var isHighSpeed: Bool { TrainTypeCatalog.builtIn[row].family == .highSpeed }

    /// Whether it is a sightseeing train (decision 286): the Hai-Feng, the
    /// Blue Train, the Shan-Lan, the Ming-Ri, the Formosa Star and the
    /// Midsummer Formosa.
    public var isSightseeing: Bool { TrainTypeCatalog.builtIn[row].isSightseeing }

    /// What one of its trains calling near a sight adds to the sight's
    /// rating, in hundredths of a star (decision 286): none for a type that
    /// is not a sightseeing train.
    public var sightseeingStars: Int { TrainTypeCatalog.builtIn[row].sightseeingStars }

    /// Whether a train of this type may run on mountain track (decision
    /// 515, ``TrackEdge/mountain``): only the Alishan Forest Railway's.
    public var climbsMountains: Bool { TrainTypeCatalog.builtIn[row].climbsMountains }

    /// The track system a train of this type runs on (decision 951,
    /// ``TrackEdge/system``): a guideway for `MONORAIL`, `MAGLEV` and
    /// `SKYRAIL`, ordinary track for the rest.
    public var trackSystem: TrackSystem { TrainTypeCatalog.builtIn[row].trackSystem }

    /// The wheels and body of the real train it is (decision 970): the
    /// Taiwan Railway's models 1,067 mm, the high-speed set a Shinkansen
    /// train's, the forest railway's 762 mm, Taipei Metro's C381 standard
    /// gauge; `nil` for the reference's types, which run on any ordinary
    /// track but the forest railway's, and the guideway trains.
    public var gauge: TrainGauge? { TrainTypeCatalog.builtIn[row].gauge }

    /// Reads a code; a code no type has does not read, as the type's codes
    /// did when they were an enum's raw values.
    public init(from decoder: any Decoder) throws {
        let code = try decoder.singleValueContainer().decode(String.self)
        guard let type = Self(rawValue: code) else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "Cannot initialize TrainType from invalid String value \(code)"
            ))
        }
        self = type
    }

    /// Writes its code.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// What moves a train and so how loud it is (decision 1805), in the order of
/// ``TrainType/traction``'s table. How loud each is, is
/// ``TrainTraction/l25`` (`City/RailNoise.swift`). Derived from the type,
/// never saved.
public enum TrainTraction: Int, CaseIterable, Hashable, Sendable {
    /// Electric trains on rubber tyres: monorails, sky rail, people movers.
    case rubberTyre
    /// Electric trains with motors along the train, and the maglev.
    case electricMultiple
    /// Coaches moved by electric locomotives or power cars.
    case electricLocoHauled
    /// Diesel railcars.
    case dieselMultiple
    /// Coaches behind a diesel locomotive.
    case dieselLocoHauled
    /// Coaches behind a steam locomotive.
    case steam
    /// High-speed sets.
    case highSpeed

    /// Whether it burns fuel on the train, so counts in a town's share of
    /// diesel trains (``GameWorld/townDieselSharePermille(of:)``).
    public var isDieselOrSteam: Bool {
        switch self {
        case .dieselMultiple, .dieselLocoHauled, .steam: true
        case .rubberTyre, .electricMultiple, .electricLocoHauled, .highSpeed: false
        }
    }
}

extension TrainType {
    /// What moves a train of this type (decision 1805). A type not named
    /// here is an electric multiple unit: `RailNoiseTests` counts them, so
    /// a type added to the catalog is red there until it is looked at.
    public var traction: TrainTraction {
        switch self {
        case .apm, .monorail, .skyRail: .rubberTyre
        case .e200ChuKuang, .e500ChuKuang, .mingRi, .formosaStar, .pushPull: .electricLocoHauled
        case .dr1000, .dr3100: .dieselMultiple
        case .r100ChuKuang, .r200ChuKuang, .blueTrain, .alishan: .dieselLocoHauled
        case .steam, .midsummerFormosa: .steam
        case .highSpeed: .highSpeed
        default: .electricMultiple
        }
    }
}

extension Train {
    /// What moves the train (decision 1805): its type's, or an electric
    /// multiple unit's for the standard car.
    public var traction: TrainTraction {
        type?.traction ?? .electricMultiple
    }

    /// Passengers each car is rated for: its type's, or the standard 320.
    public var ratedCapacityPerCar: Int64 {
        type?.ratedCapacityPerCar ?? Self.ratedCapacityPerCar
    }

    /// Doors on each car's platform side: its type's, or the standard four.
    public var doorsPerCar: Int64 {
        type?.doorsPerCar ?? ServiceDwell.doorsPerCar
    }

    /// How many passengers the train is rated for: its cars × its car's
    /// rated capacity (the reference's `round(ppc × cars)`, exact here).
    public var ratedCapacity: Int64 {
        Int64(cars) * ratedCapacityPerCar
    }

    /// How many passengers the train takes at most (G1b): its rated capacity
    /// × its ``loadLimit``, rounded half up. At the reference's 1.1
    /// (`round(rated × METRO_TRAIN_OPERATIONAL_LOAD_FACTOR)`), as a train
    /// without a type has it, its cars × 352, as before types. A high-speed
    /// set takes no more than it is rated for (decision 168), and since
    /// decision 1138 each type has its own limit.
    public var capacity: Int64 {
        Self.capacity(rated: ratedCapacity, loadLimit: loadLimit)
    }

    /// `rated` passengers at `loadLimit` thousandths, rounded half up.
    public static func capacity(rated: Int64, loadLimit: Int64) -> Int64 {
        (rated * loadLimit + 500) / 1_000
    }

    /// A train's fare class until it is of a type with another (decision
    /// 1138): the trip's fare.
    public static let standardFareClass: Int64 = 1_000
    /// The fare classes a train may have: a tenth of the fare to ten times.
    public static let fareClasses: ClosedRange<Int64> = 100...10_000
    /// The load limits a train may have: what it is rated for to twice.
    public static let loadLimits: ClosedRange<Int64> = 1_000...2_000

    /// The load limit before decision 1138: 1.1 times the rating
    /// (`METRO_TRAIN_OPERATIONAL_LOAD_FACTOR`), or the rating for a type
    /// that never overloaded (the high-speed set, decision 168).
    public static func legacyLoadLimit(overloads: Bool) -> Int64 {
        overloads ? 1_100 : 1_000
    }

    /// The load limit a train of `type` (`nil`: the standard car) had
    /// before decision 1138, and a train saved before it keeps.
    public static func legacyLoadLimit(of type: TrainType?) -> Int64 {
        legacyLoadLimit(overloads: type?.overloads ?? true)
    }

    /// The fare class and load limit a train of `type` (`nil`: the
    /// standard car) is bought with (decision 1138).
    public static func fareClass(of type: TrainType?) -> Int64 {
        type?.fareClass ?? standardFareClass
    }

    public static func loadLimit(of type: TrainType?) -> Int64 {
        type?.loadLimit ?? legacyLoadLimit(of: nil)
    }

    /// How many passengers get off, or on, in a second: through every door
    /// of every car (see ``ServiceDwell/passengersPerDoorPerSecond``).
    /// Whether it may run on mountain track (decision 515): its type
    /// climbs mountains. The standard car does not.
    public var climbsMountains: Bool {
        type?.climbsMountains ?? false
    }

    /// How its type runs (decision 961): the type's own performance, or
    /// `nil` for a train without a type or of a type without one of its
    /// own, which runs as its line plans.
    public var factoryPerformance: TrainPerformance? {
        type?.performance
    }

    /// Whether it runs otherwise than its type does (decision 961): a
    /// performance set before the type and performance became one choice,
    /// which a save may still hold (an EMU100 running as the Hai-Feng).
    public var hasCustomPerformance: Bool {
        factoryPerformance.map { $0 != performance } ?? false
    }

    public var passengersPerSecond: Int64 {
        ServiceDwell.passengersPerDoorPerSecond * doorsPerCar * Int64(cars)
    }

    /// The whole seconds `count` passengers take to get off or on, rounded
    /// up (see ``ServiceDwell/exchangeSeconds(_:cars:)``), in a crowd of
    /// `crowd` thousandths of the train's rating at its doors (decision 169,
    /// see ``DoorCrowding``); none, as before it.
    func exchangeSeconds(_ count: Int64, crowd: Int64 = 0) -> Int64 {
        DoorCrowding.exchangeSeconds(count, rate: passengersPerSecond, crowd: crowd)
    }
}
