import Foundation

// Decision 1578 (HSR-AIR-COMPETITION-PRICING-SPEC): how a long-distance rail
// fare is built from four tiers of train (commuter local, rapid, limited
// express and high-speed, the last with an all-stop, a semi-fast and a
// super-express pattern), each a distance-tapered base fare plus a tapered
// express surcharge; how a rail corridor shares its travellers with domestic
// flights (or a parallel line) by the ratio of the two door-to-door
// generalised journey times, which on its own puts the crossing of rail and
// air near 1,300 km; how a fare far above its reference price moves riders
// to the rival or keeps them at home; and how an average delay, weighted
// 3.01 times in the time a traveller feels, lowers a line's share, its
// satisfaction and the fare it can hold, while a punctual line earns room
// for a premium.
// ``HSRAirCompetitionPricingEngine`` runs it; the audit
// `tools/revenue-checks/hsr_air_competition_pricing_audit.py` re-derives
// every case from this file's literals and checks them against
// `docs/decisions/1578.md`.
//
// Whole numbers only: distances in kilometres (`km`), fares in the game's
// fare unit (`fareUnits`), times in minutes (`minutes`), weights and rates
// in per-mille (`permille`) and shares in basis points (`bps`, the two
// modes always adding up to 10,000). Every value is tagged in
// ``HSRAirCompetitionPricingRegistry/provenance`` as a public railway fact,
// exact maths or a game default; the game defaults are
// ``HSRAirCompetitionPricingRegistry/pendingAssumptions`` and the audit's
// `--pending`. Nothing here runs a train, changes a save or touches
// GameCore: GameCore's fares (decision 36), the High Speed Rail's real fare
// table (decision 325), the Kyushu Shinkansen fares (decision 1082) and the
// Japanese through-fare settlement (decision 1486) are neither read nor
// changed.

// MARK: - Enumerations

/// The four fare groups of rail service.
enum HSRAirCompetitionPricingRailTier: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Local and regional stopping trains (普通、區間).
    case commuterLocal
    /// Rapid and special rapid trains (快速、新快速).
    case rapidRegional
    /// Conventional-line limited expresses (在來線特急、自強號), with an express charge.
    case limitedExpress
    /// High-speed lines (高鐵、新幹線), with an express charge by stopping pattern.
    case highSpeedShinkansen
}

/// How often a train stops; only the high-speed tier offers more than one.
enum HSRAirCompetitionPricingServicePattern: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Every station (こだま, the all-stop high-speed train; every train of the lower tiers).
    case allStop
    /// The main stations only (ひかり, さくら).
    case semiFast
    /// The fewest stops (のぞみ, みずほ, かがやき), with a surcharge.
    case superExpress
}

/// Which part of a rail fare a bracket prices.
enum HSRAirCompetitionPricingFarePart: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The base fare (運賃).
    case base
    /// The express surcharge (特急料金).
    case surcharge
}

/// What the rail corridor competes with.
enum HSRAirCompetitionPricingRivalMode: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Domestic flights between the same two cities.
    case domesticAir
    /// Another rail line along the same corridor.
    case parallelRail
}

/// Where a value comes from.
enum HSRAirCompetitionPricingProvenanceKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// A public railway or airline fact (a distance, how a fare is built).
    case publicFact
    /// A formula or identity that holds by arithmetic.
    case exactMath
    /// A number the game chose; listed by the audit's `--pending`.
    case gameDefault
}

/// Why a corridor cannot be priced.
enum HSRAirCompetitionPricingRejection: String, Error, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The distance is zero, negative or beyond what the tier runs.
    case distanceOutOfRange
    /// The tier does not run that stopping pattern.
    case patternNotOffered
    /// The rival cannot serve the corridor (flights under the shortest air
    /// distance, a parallel line beyond its tier or a pattern it lacks).
    case rivalNotOffered
    /// A journey time or delay is negative or too long.
    case invalidMinutes
    /// A fare is negative or too large.
    case invalidFare
    /// A per-mille is outside 0...1000.
    case invalidPermille
    /// The day's trips are negative or too many.
    case invalidTrips
}

// MARK: - Constants

/// Global constants of the contract.
enum HSRAirCompetitionPricingConstants {
    /// Per-mille denominator (exact).
    static let permilleDenominator = 1_000
    /// The two modes' shares always add up to this many basis points (exact).
    static let bpsTotal = 10_000
    /// Brackets are priced per this many kilometres (exact).
    static let bracketKm = 100
    /// Fares are rounded up to a multiple of this many fare units.
    static let fareRoundingUnits = 10
    /// How heavily a minute of average delay weighs in the time a traveller feels (3.01 times).
    static let delayWeightPermille = 3_010
    /// From the airport access to the gate: travel to the airport, check-in and security.
    static let airAccessMinutes = 95
    /// Taxi, take-off and landing of one flight.
    static let airTaxiMinutes = 25
    /// Average block speed of a domestic flight in the air.
    static let airCruiseKmPerHour = 750
    /// Shortest corridor that has flights.
    static let airMinimumKm = 150
    /// The air fare before its distance part.
    static let airBaseFare = 8_000
    /// Longest corridor accepted.
    static let maxKm = 3_000
    /// Longest journey time or delay accepted.
    static let maxMinutes = 2_000
    /// Largest fare accepted.
    static let maxFare = 10_000_000
    /// Most trips a day accepted.
    static let maxDailyTrips = 10_000_000
    /// A fare up to this share of its reference price costs no riders.
    static let fareTolerancePermille = 1_150
    /// A mode whose average delay is at most this many minutes counts as punctual.
    static let punctualDelayMinutes = 1
    /// What punctuality adds to the fare tolerance.
    static let punctualBonusPermille = 100
    /// What each minute of felt delay takes off the fare tolerance.
    static let tolerancePerPenaltyMinutePermille = 5
    /// The fare tolerance never falls below this.
    static let toleranceFloorPermille = 600
    /// Basis points of share a mode loses for each per-mille its fare is above its tolerance.
    static let shareShiftBpsPerPermille = 8
    /// Overpricing keeps at most this share of travellers at home.
    static let maxDemandSuppressionPermille = 400
    /// The share-weighted overpricing is divided by this to give the travellers kept at home.
    static let suppressionDivisor = 2
    /// Of the travellers whose flight a typhoon cancels, this many per mille take the train.
    static let typhoonDivertPermille = 800
    /// A line's satisfaction before punctuality, delay and price.
    static let satisfactionBasePermille = 900
    /// What punctuality adds to satisfaction.
    static let satisfactionPunctualBonusPermille = 100
    /// What each minute of felt delay takes off satisfaction.
    static let satisfactionPerPenaltyMinutePermille = 8
    /// Overpricing per mille is divided by this before it comes off satisfaction.
    static let satisfactionExcessDivisor = 2
}

// MARK: - Registry records

/// What one rail tier charges at least, how long its station takes and how far it runs.
struct HSRAirCompetitionPricingTierRule: Sendable, Equatable, Hashable, Codable {
    var tier: HSRAirCompetitionPricingRailTier
    /// The base fare never falls below this.
    var minimumBaseFare: Int
    /// The express surcharge never falls below this (0 for a tier without one).
    var minimumSurcharge: Int
    /// Getting to the platform: walking, buying, the gates and the wait (25 for high-speed rail).
    var stationAccessMinutes: Int
    /// Longest distance this tier runs.
    var maxKm: Int
}

/// How fast one stopping pattern of a tier runs and what it adds to the surcharge.
struct HSRAirCompetitionPricingPatternRule: Sendable, Equatable, Hashable, Codable {
    var tier: HSRAirCompetitionPricingRailTier
    var pattern: HSRAirCompetitionPricingServicePattern
    /// Scheduled average speed, stops included.
    var averageKmPerHour: Int
    /// What the pattern multiplies the tapered surcharge by.
    var surchargePermille: Int
}

/// One step of a tapered fare: every kilometre up to `upToKm` (from the
/// previous bracket's end) costs `unitsPer100Km` per hundred kilometres.
struct HSRAirCompetitionPricingFareBracket: Sendable, Equatable, Hashable, Codable {
    var tier: HSRAirCompetitionPricingRailTier
    var part: HSRAirCompetitionPricingFarePart
    var upToKm: Int
    var unitsPer100Km: Int
}

/// One step of the tapered air fare.
struct HSRAirCompetitionPricingAirFareBracket: Sendable, Equatable, Hashable, Codable {
    var upToKm: Int
    var unitsPer100Km: Int
}

/// One point of the curve from the ratio of rail to rival generalised time
/// to the rail share; between points the share is read off a straight line.
struct HSRAirCompetitionPricingSharePoint: Sendable, Equatable, Hashable, Codable {
    /// Rail generalised minutes per thousand rival generalised minutes.
    var ratioPermille: Int
    var railBps: Int
}

/// Where a value comes from.
struct HSRAirCompetitionPricingProvenance: Sendable, Equatable, Hashable, Codable {
    var key: String
    var kind: HSRAirCompetitionPricingProvenanceKind
    var note: String
}

/// One corridor to price: a rail service against its rival on one day.
struct HSRAirCompetitionPricingCase: Sendable, Equatable, Hashable, Codable {
    var id: String
    var title: String
    var tier: HSRAirCompetitionPricingRailTier
    var pattern: HSRAirCompetitionPricingServicePattern
    var rival: HSRAirCompetitionPricingRivalMode
    /// The parallel line's tier; nil for flights.
    var rivalTier: HSRAirCompetitionPricingRailTier?
    /// The parallel line's stopping pattern; nil for flights.
    var rivalPattern: HSRAirCompetitionPricingServicePattern?
    var km: Int
    /// Time on the train; 0 works it out from the pattern's average speed.
    var railInVehicleMinutes: Int
    /// Time on the parallel train; 0 works it out (flights always do).
    var rivalInVehicleMinutes: Int
    var railDelayMinutes: Int
    var rivalDelayMinutes: Int
    /// The fare the rail line asks; 0 asks the reference fare.
    var railFare: Int
    /// The fare the rival asks; 0 asks the reference fare.
    var rivalFare: Int
    /// Per mille of the rival's departures a typhoon cancels.
    var rivalCancelPermille: Int
    /// Trips the corridor would have on the day, both modes, before any stay at home.
    var dailyTrips: Int
    /// The pinned signature.
    var expected: String
}

// MARK: - Registry

/// Every table of the contract.
struct HSRAirCompetitionPricingRegistry: Sendable, Equatable, Hashable, Codable {
    var tierRules: [HSRAirCompetitionPricingTierRule]
    var patternRules: [HSRAirCompetitionPricingPatternRule]
    var fareBrackets: [HSRAirCompetitionPricingFareBracket]
    var airFareBrackets: [HSRAirCompetitionPricingAirFareBracket]
    var sharePoints: [HSRAirCompetitionPricingSharePoint]
    var provenance: [HSRAirCompetitionPricingProvenance]

    func tierRule(_ tier: HSRAirCompetitionPricingRailTier) -> HSRAirCompetitionPricingTierRule? {
        tierRules.first { rule in rule.tier == tier }
    }

    func patternRule(
        _ tier: HSRAirCompetitionPricingRailTier, _ pattern: HSRAirCompetitionPricingServicePattern
    ) -> HSRAirCompetitionPricingPatternRule? {
        patternRules.first { rule in rule.tier == tier && rule.pattern == pattern }
    }

    func brackets(
        _ tier: HSRAirCompetitionPricingRailTier, _ part: HSRAirCompetitionPricingFarePart
    ) -> [HSRAirCompetitionPricingFareBracket] {
        fareBrackets.filter { bracket in bracket.tier == tier && bracket.part == part }
    }

    /// The game defaults still to be checked against a source.
    var pendingAssumptions: [String] {
        provenance.filter { item in item.kind == .gameDefault }.map(\.key)
    }

    static let standard = HSRAirCompetitionPricingRegistry(
        tierRules: [
            HSRAirCompetitionPricingTierRule(tier: .commuterLocal, minimumBaseFare: 150, minimumSurcharge: 0, stationAccessMinutes: 8, maxKm: 150),
            HSRAirCompetitionPricingTierRule(tier: .rapidRegional, minimumBaseFare: 170, minimumSurcharge: 0, stationAccessMinutes: 10, maxKm: 300),
            HSRAirCompetitionPricingTierRule(tier: .limitedExpress, minimumBaseFare: 190, minimumSurcharge: 520, stationAccessMinutes: 15, maxKm: 1_000),
            HSRAirCompetitionPricingTierRule(tier: .highSpeedShinkansen, minimumBaseFare: 190, minimumSurcharge: 870, stationAccessMinutes: 25, maxKm: 3_000),
        ],
        patternRules: [
            HSRAirCompetitionPricingPatternRule(tier: .commuterLocal, pattern: .allStop, averageKmPerHour: 45, surchargePermille: 1_000),
            HSRAirCompetitionPricingPatternRule(tier: .rapidRegional, pattern: .allStop, averageKmPerHour: 70, surchargePermille: 1_000),
            HSRAirCompetitionPricingPatternRule(tier: .limitedExpress, pattern: .allStop, averageKmPerHour: 95, surchargePermille: 1_000),
            HSRAirCompetitionPricingPatternRule(tier: .highSpeedShinkansen, pattern: .allStop, averageKmPerHour: 165, surchargePermille: 1_000),
            HSRAirCompetitionPricingPatternRule(tier: .highSpeedShinkansen, pattern: .semiFast, averageKmPerHour: 195, surchargePermille: 1_030),
            HSRAirCompetitionPricingPatternRule(tier: .highSpeedShinkansen, pattern: .superExpress, averageKmPerHour: 215, surchargePermille: 1_080),
        ],
        fareBrackets: [
            HSRAirCompetitionPricingFareBracket(tier: .commuterLocal, part: .base, upToKm: 50, unitsPer100Km: 1_600),
            HSRAirCompetitionPricingFareBracket(tier: .commuterLocal, part: .base, upToKm: 150, unitsPer100Km: 1_400),
            HSRAirCompetitionPricingFareBracket(tier: .rapidRegional, part: .base, upToKm: 100, unitsPer100Km: 1_700),
            HSRAirCompetitionPricingFareBracket(tier: .rapidRegional, part: .base, upToKm: 300, unitsPer100Km: 1_450),
            HSRAirCompetitionPricingFareBracket(tier: .limitedExpress, part: .base, upToKm: 300, unitsPer100Km: 1_620),
            HSRAirCompetitionPricingFareBracket(tier: .limitedExpress, part: .base, upToKm: 600, unitsPer100Km: 1_285),
            HSRAirCompetitionPricingFareBracket(tier: .limitedExpress, part: .base, upToKm: 1_000, unitsPer100Km: 705),
            HSRAirCompetitionPricingFareBracket(tier: .limitedExpress, part: .surcharge, upToKm: 200, unitsPer100Km: 1_000),
            HSRAirCompetitionPricingFareBracket(tier: .limitedExpress, part: .surcharge, upToKm: 400, unitsPer100Km: 500),
            HSRAirCompetitionPricingFareBracket(tier: .limitedExpress, part: .surcharge, upToKm: 1_000, unitsPer100Km: 250),
            HSRAirCompetitionPricingFareBracket(tier: .highSpeedShinkansen, part: .base, upToKm: 300, unitsPer100Km: 1_620),
            HSRAirCompetitionPricingFareBracket(tier: .highSpeedShinkansen, part: .base, upToKm: 600, unitsPer100Km: 1_285),
            HSRAirCompetitionPricingFareBracket(tier: .highSpeedShinkansen, part: .base, upToKm: 3_000, unitsPer100Km: 705),
            HSRAirCompetitionPricingFareBracket(tier: .highSpeedShinkansen, part: .surcharge, upToKm: 200, unitsPer100Km: 1_600),
            HSRAirCompetitionPricingFareBracket(tier: .highSpeedShinkansen, part: .surcharge, upToKm: 500, unitsPer100Km: 900),
            HSRAirCompetitionPricingFareBracket(tier: .highSpeedShinkansen, part: .surcharge, upToKm: 3_000, unitsPer100Km: 450),
        ],
        airFareBrackets: [
            HSRAirCompetitionPricingAirFareBracket(upToKm: 500, unitsPer100Km: 1_600),
            HSRAirCompetitionPricingAirFareBracket(upToKm: 1_000, unitsPer100Km: 900),
            HSRAirCompetitionPricingAirFareBracket(upToKm: 3_000, unitsPer100Km: 500),
        ],
        sharePoints: [
            HSRAirCompetitionPricingSharePoint(ratioPermille: 0, railBps: 9_900),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 800, railBps: 8_500),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 1_000, railBps: 8_200),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 1_400, railBps: 6_200),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 1_760, railBps: 5_000),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 1_900, railBps: 3_000),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 2_200, railBps: 2_000),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 3_000, railBps: 1_000),
            HSRAirCompetitionPricingSharePoint(ratioPermille: 5_000, railBps: 300),
        ],
        provenance: [
            HSRAirCompetitionPricingProvenance(key: "formula.taperedFare", kind: .exactMath, note: "fare = max(minimum, roundUp10(ceil(sum over brackets of km in bracket * unitsPer100Km / 100))); surcharge times pattern permille before the ceiling"),
            HSRAirCompetitionPricingProvenance(key: "formula.perceivedMinutes", kind: .exactMath, note: "perceived = in-vehicle + access + (delay * 3010 + 500) / 1000"),
            HSRAirCompetitionPricingProvenance(key: "formula.timeRatio", kind: .exactMath, note: "ratio = floor(rail perceived * 1000 / rival perceived)"),
            HSRAirCompetitionPricingProvenance(key: "formula.interpolation", kind: .exactMath, note: "share = a.bps - floor((ratio - a.ratio) * (a.bps - b.bps) / (b.ratio - a.ratio)), held flat outside the table"),
            HSRAirCompetitionPricingProvenance(key: "formula.shareConservation", kind: .exactMath, note: "rail bps + rival bps == 10000 at every step"),
            HSRAirCompetitionPricingProvenance(key: "formula.tripConservation", kind: .exactMath, note: "rail trips + rival trips + trips kept at home == daily trips"),
            HSRAirCompetitionPricingProvenance(key: "formula.fareCeiling", kind: .exactMath, note: "ceiling = roundDown10(reference * effective tolerance / 1000)"),
            HSRAirCompetitionPricingProvenance(key: "fact.corridorDistances", kind: .publicFact, note: "Taipei-Zuoying about 345 km, Tokyo-Shin-Osaka 515 km, Shin-Osaka-Hakata 622 km, Tokyo-Hakata 1069 km, Tokyo-Kagoshima-Chuo about 1350 km by line"),
            HSRAirCompetitionPricingProvenance(key: "fact.tieredExpressFares", kind: .publicFact, note: "a Japanese express ticket is a base fare plus an express charge; Nozomi and Mizuho charge more than Hikari and Kodama"),
            HSRAirCompetitionPricingProvenance(key: "fact.distanceTaper", kind: .publicFact, note: "the JR base fare per kilometre falls beyond 300 km and again beyond 600 km"),
            HSRAirCompetitionPricingProvenance(key: "tier.fareBrackets", kind: .gameDefault, note: "every tier's base and surcharge brackets and the air fare brackets"),
            HSRAirCompetitionPricingProvenance(key: "tier.minimumFares", kind: .gameDefault, note: "minimum base fares 150, 170, 190, 190; minimum surcharges 520 and 870; air base fare 8000"),
            HSRAirCompetitionPricingProvenance(key: "tier.accessMinutes", kind: .gameDefault, note: "station access 8, 10, 15 and 25 min; airport access 95 min, taxi 25 min"),
            HSRAirCompetitionPricingProvenance(key: "tier.maxKm", kind: .gameDefault, note: "tiers run up to 150, 300, 1000 and 3000 km; flights from 150 km"),
            HSRAirCompetitionPricingProvenance(key: "pattern.speedsAndSurcharges", kind: .gameDefault, note: "average speeds 45, 70, 95, 165, 195, 215 km/h; surcharge 1000, 1030, 1080 permille; air 750 km/h"),
            HSRAirCompetitionPricingProvenance(key: "share.timeRatioCurve", kind: .gameDefault, note: "the nine points from time ratio to rail share"),
            HSRAirCompetitionPricingProvenance(key: "delay.weightPermille", kind: .gameDefault, note: "a minute of average delay feels like 3.01 minutes"),
            HSRAirCompetitionPricingProvenance(key: "price.tolerance", kind: .gameDefault, note: "tolerance 1150 permille, punctual at most 1 min delay adds 100, each felt delay minute takes 5, floor 600"),
            HSRAirCompetitionPricingProvenance(key: "price.shareShift", kind: .gameDefault, note: "8 bps of share per permille above tolerance"),
            HSRAirCompetitionPricingProvenance(key: "price.demandSuppression", kind: .gameDefault, note: "share-weighted overpricing / 2 stays at home, at most 400 permille"),
            HSRAirCompetitionPricingProvenance(key: "typhoon.divert", kind: .gameDefault, note: "800 permille of cancelled flyers take the train"),
            HSRAirCompetitionPricingProvenance(key: "satisfaction.weights", kind: .gameDefault, note: "base 900, punctual +100, 8 per felt delay minute, overpricing / 2"),
            HSRAirCompetitionPricingProvenance(key: "scenario.numbers", kind: .gameDefault, note: "every journey time, delay, fare, cancellation and trip count of the scenarios and cases"),
        ]
    )

    // MARK: Scenarios

    static let standardScenarios: [HSRAirCompetitionPricingCase] = [
        HSRAirCompetitionPricingCase(
            id: "s01-taipei-zuoying-345", title: "台北–左營 345 km：高鐵直達對國內航線",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 345, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 40_000,
            expected: "km=345 fare=10310/13520 ref=10310/13520 pen=0/0 gen=122/148 ratio=824 time=8464 tol=1250/1250 share=8464/1536 dem=1000 trips=33856/6144/0 rev=349055360 ceil=12880 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "s02-tokyo-shin-osaka-515", title: "東京–新大阪 515 km：のぞみ對羽田–伊丹",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 60_000,
            expected: "km=515 fare=14080/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=7985/2015 dem=1000 trips=47910/12090/0 rev=674572800 ceil=17600 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "s03-shin-osaka-hakata-622", title: "新大阪–博多 622 km：のぞみ對伊丹–福岡",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 622, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 25_000,
            expected: "km=622 fare=15850/17100 ref=15850/17100 pen=0/0 gen=199/170 ratio=1170 time=7350 tol=1250/1250 share=7350/2650 dem=1000 trips=18375/6625/0 rev=291243750 ceil=19810 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "s04-tokyo-hakata-1069", title: "東京–博多 1,069 km：のぞみ全程對羽田–福岡",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_069, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 30_000,
            expected: "km=1069 fare=21170/20850 ref=21170/20850 pen=0/0 gen=324/206 ratio=1572 time=5627 tol=1250/1250 share=5627/4373 dem=1000 trips=16881/13119/0 rev=357370770 ceil=26460 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "s05-kagoshima-tokyo-1350-crossover", title: "鹿兒島中央–東京 1,350 km 交叉區：以みずほ＋のぞみ直達速度估算",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_350, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 12_000,
            expected: "km=1350 fare=24520/22250 ref=24520/22250 pen=0/0 gen=402/228 ratio=1763 time=4958 tol=1250/1250 share=4958/5042 dem=1000 trips=5949/6051/0 rev=145869480 ceil=30650 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "s06-long-corridor-1800-air-led", title: "1,800 km 長走廊：高鐵直達仍輸給航空",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_800, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 8_000,
            expected: "km=1800 fare=29870/24500 ref=29870/24500 pen=0/0 gen=528/264 ratio=2000 time=2667 tol=1250/1250 share=2667/7333 dem=1000 trips=2133/5867/0 rev=63712710 ceil=37330 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "s07-tokyo-osaka-delay-12-shock", title: "東京–新大阪高誤點衝擊：平均誤點 12 分＝感知多 36 分，票價須降",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 12, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 60_000,
            expected: "km=515 fare=14080/16140 ref=14080/16140 pen=36/0 gen=205/162 ratio=1265 time=6875 tol=970/1250 share=6635/3365 dem=990 trips=39411/19989/600 rev=554906880 ceil=13650 sat=597"
        ),
        HSRAirCompetitionPricingCase(
            id: "s08-tokyo-hakata-typhoon", title: "東京–博多颱風：六成航班取消，八成改搭新幹線，鐵道平均誤點 8 分",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_069, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 8, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 600, dailyTrips: 30_000,
            expected: "km=1069 fare=21170/20850 ref=21170/20850 pen=24/0 gen=348/206 ratio=1689 time=5237 tol=1030/1250 share=7978/2022 dem=942 trips=22545/5715/1740 rev=477277650 ceil=21800 sat=708"
        ),
        HSRAirCompetitionPricingCase(
            id: "s09-taipei-zuoying-rail-overpriced", title: "台北–左營高鐵加價四成：市佔移給航空且部分旅客不出門",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 345, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 14_430, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 40_000,
            expected: "km=345 fare=14430/13520 ref=10310/13520 pen=0/0 gen=122/148 ratio=824 time=8464 tol=1250/1250 share=7272/2728 dem=937 trips=27255/10225/2520 rev=393289650 ceil=12880 sat=926"
        ),
        HSRAirCompetitionPricingCase(
            id: "s10-tokyo-hakata-air-holiday-peak", title: "東京–博多連假機票漲六成：旅客轉向新幹線",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_069, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 32_000, rivalCancelPermille: 0, dailyTrips: 30_000,
            expected: "km=1069 fare=21170/32000 ref=21170/20850 pen=0/0 gen=324/206 ratio=1572 time=5627 tol=1250/1250 share=7899/2101 dem=938 trips=22227/5913/1860 rev=470545590 ceil=26460 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "s11-limited-express-371-vs-air", title: "在來線特急台北–高雄 371 km：自強號 250 分對國內航線",
            tier: .limitedExpress, pattern: .allStop, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 371, railInVehicleMinutes: 250, rivalInVehicleMinutes: 0, railDelayMinutes: 3, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 20_000,
            expected: "km=371 fare=8640/13940 ref=8640/13940 pen=9/0 gen=274/150 ratio=1826 time=4058 tol=1105/1250 share=4058/5942 dem=1000 trips=8116/11884/0 rev=70122240 ceil=9540 sat=828"
        ),
        HSRAirCompetitionPricingCase(
            id: "s12-taipei-taichung-hsr-vs-tra", title: "台北–台中 160 km：準點高鐵加價兩成對平行 120 分、誤點 6 分的自強號",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .parallelRail, rivalTier: .limitedExpress, rivalPattern: .allStop,
            km: 160, railInVehicleMinutes: 0, rivalInVehicleMinutes: 120, railDelayMinutes: 0, rivalDelayMinutes: 6,
            railFare: 6_440, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 50_000,
            expected: "km=160 fare=6440/4200 ref=5370/4200 pen=0/18 gen=70/153 ratio=457 time=9101 tol=1250/1060 share=9101/899 dem=1000 trips=45505/4495/0 rev=293052200 ceil=6710 sat=1000"
        ),
    ]

    // MARK: Audit cases

    static let standardAuditCases: [HSRAirCompetitionPricingCase] = [
        HSRAirCompetitionPricingCase(
            id: "c01-local-vs-rapid-40", title: "區間車對平行快速 40 km：最低票價與遞減第一段",
            tier: .commuterLocal, pattern: .allStop, rival: .parallelRail, rivalTier: .rapidRegional, rivalPattern: .allStop,
            km: 40, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=40 fare=640/680 ref=640/680 pen=0/0 gen=62/45 ratio=1377 time=6315 tol=1250/1250 share=6315/3685 dem=1000 trips=6315/3685/0 rev=4041600 ceil=800 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c02-super-express-300", title: "高鐵直達 300 km：第一段費率最後一公里，鐵道 ≥ 85%",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 300, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=300 fare=9290/12800 ref=9290/12800 pen=0/0 gen=109/144 ratio=756 time=8577 tol=1250/1250 share=8577/1423 dem=1000 trips=8577/1423/0 rev=79680330 ceil=11610 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c03-all-stop-301", title: "高鐵全停 301 km：第 301 公里改用第二段遞減費率",
            tier: .highSpeedShinkansen, pattern: .allStop, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 301, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=301 fare=8990/12820 ref=8990/12820 pen=0/0 gen=135/145 ratio=931 time=8304 tol=1250/1250 share=8304/1696 dem=1000 trips=8304/1696/0 rev=74652960 ceil=11230 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c04-semi-fast-515", title: "ひかり型半快速 515 km：加成 1,030‰ 介於全停與直達之間",
            tier: .highSpeedShinkansen, pattern: .semiFast, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=515 fare=13780/16140 ref=13780/16140 pen=0/0 gen=184/162 ratio=1135 time=7525 tol=1250/1250 share=7525/2475 dem=1000 trips=7525/2475/0 rev=103694500 ceil=17220 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c05-crossover-1300", title: "1,300 km 自然交叉點：鐵道與航空各約一半",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_300, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=1300 fare=23910/22000 ref=23910/22000 pen=0/0 gen=388/224 ratio=1732 time=5094 tol=1250/1250 share=5094/4906 dem=1000 trips=5094/4906/0 rev=121797540 ceil=29880 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c06-air-led-1600", title: "1,600 km：航空 ≥ 70%",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_600, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=1600 fare=27490/23500 ref=27490/23500 pen=0/0 gen=472/248 ratio=1903 time=2990 tol=1250/1250 share=2990/7010 dem=1000 trips=2990/7010/0 rev=82195100 ceil=34360 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c07-delay-1-still-punctual", title: "平均誤點 1 分：仍算準點，容忍度 1,250‰，感知只多 3 分",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 1, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=515 fare=14080/16140 ref=14080/16140 pen=3/0 gen=172/162 ratio=1061 time=7895 tol=1235/1250 share=7895/2105 dem=1000 trips=7895/2105/0 rev=111161600 ceil=17380 sat=976"
        ),
        HSRAirCompetitionPricingCase(
            id: "c08-delay-2-loses-bonus", title: "平均誤點 2 分：失去準點加成，感知多 6 分",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 2, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=515 fare=14080/16140 ref=14080/16140 pen=6/0 gen=175/162 ratio=1080 time=7800 tol=1120/1250 share=7800/2200 dem=1000 trips=7800/2200/0 rev=109824000 ceil=15760 sat=852"
        ),
        HSRAirCompetitionPricingCase(
            id: "c09-delay-12-is-36", title: "平均誤點 12 分恰等於感知 36 分",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_069, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 12, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=1069 fare=21170/20850 ref=21170/20850 pen=36/0 gen=360/206 ratio=1747 time=5044 tol=970/1250 share=4804/5196 dem=993 trips=4770/5160/70 rev=100980900 ceil=20530 sat=597"
        ),
        HSRAirCompetitionPricingCase(
            id: "c10-delay-50-half-up-floor", title: "平均誤點 50 分：150.5 分四捨五入為 151，容忍度落到下限 600‰",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 50, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=515 fare=14080/16140 ref=14080/16140 pen=151/0 gen=320/162 ratio=1975 time=2750 tol=600/1250 share=0/10000 dem=945 trips=0/9450/550 rev=0 ceil=8440 sat=0"
        ),
        HSRAirCompetitionPricingCase(
            id: "c11-premium-at-tolerance", title: "準點高鐵票價恰為參考價 1,250‰：不掉客",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 17_600, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=515 fare=17600/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=7985/2015 dem=1000 trips=7985/2015/0 rev=140536000 ceil=17600 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c12-premium-one-over", title: "票價超過容忍度 1‰：移出 8 bps",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 17_620, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=515 fare=17620/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=7977/2023 dem=1000 trips=7977/2023/0 rev=140554740 ceil=17600 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c13-typhoon-all-flights-cancelled", title: "颱風取消全部航班：鐵道 10,000 bps，被取消旅客兩成延後出門",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 1_069, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 1_000, dailyTrips: 10_000,
            expected: "km=1069 fare=21170/20850 ref=21170/20850 pen=0/0 gen=324/206 ratio=1572 time=5627 tol=1250/1250 share=10000/0 dem=912 trips=9120/0/880 rev=193070400 ceil=26460 sat=1000"
        ),
        HSRAirCompetitionPricingCase(
            id: "c14-share-clamped-at-zero", title: "高鐵票價四倍：市佔夾在 0，需求抑制封頂 400‰",
            tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 515, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 56_320, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "km=515 fare=56320/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=0/10000 dem=600 trips=0/6000/4000 rev=0 ceil=17600 sat=0"
        ),
        HSRAirCompetitionPricingCase(
            id: "c15-reject-pattern-not-offered", title: "在來線特急沒有直達特快加成：拒絕",
            tier: .limitedExpress, pattern: .superExpress, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 400, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "reject:patternNotOffered"
        ),
        HSRAirCompetitionPricingCase(
            id: "c16-reject-air-too-short", title: "120 km 沒有航班可比：拒絕",
            tier: .highSpeedShinkansen, pattern: .allStop, rival: .domesticAir, rivalTier: nil, rivalPattern: nil,
            km: 120, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: 0, rivalDelayMinutes: 0,
            railFare: 0, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 10_000,
            expected: "reject:rivalNotOffered"
        ),
    ]

    /// FNV-1a 64 of the 28 signatures joined by newlines.
    static let expectedDigest = "d6836b1a6a919710"
}
