// Decision 1486 (MULTI-REGION-THROUGH-FARE-SETTLEMENT-SPEC): the value
// types a through journey across the regions of Japan is priced and its
// takings split in, and the game's fare tables for them, set down before
// any rule charges a fare across a portal (``BorderPortalSpec``).
//
// Pure values, nothing more: no rule reads them yet, no save holds them
// (``SavedGame/currentVersion`` stays as it is). Whole numbers only:
// distances in tenths of an operating kilometre, amounts in whole yen
// (the smallest unit of the yen), rates in thousandths of a yen per tenth
// of a kilometre. ``JapanFareYen/money(fromYen:)`` turns yen into
// ``Money`` at the fixed rate decision 1079 shows yen at.
//
// The tables are the game's balance values, shaped like the Japanese
// railways' published fares (distance steps that get cheaper per
// kilometre the further one rides, limited-express and Shinkansen
// charges by distance, a seat reservation, a Green Car charge and the
// Nozomi and Mizuho supplement); they are not anyone's official fare
// table and are not kept up to date with one. Docs: `docs/decisions/1486.md`.

/// A through-service corridor: the operators and regions whose trains run
/// through onto each other's lines on one ticket.
public struct RailOperatorCorridor: Hashable, Codable, Sendable {
    /// Whether it is a Shinkansen trunk line or a private railway and metro
    /// through service.
    public enum Kind: String, CaseIterable, Hashable, Codable, Sendable {
        case shinkansenTrunk
        case privateThroughService
    }

    /// Its name, `corridor-<lines>`.
    public let id: String
    /// Its name in Japanese.
    public let nameJa: String
    public let kind: Kind
    /// The operators whose legs it takes, as ``ThroughJourneyLeg/operatorCode``.
    public let operatorCodes: [String]
    /// The regions its lines run in.
    public let regions: [RegionID]

    public init(id: String, nameJa: String, kind: Kind, operatorCodes: [String], regions: [RegionID]) {
        self.id = id
        self.nameJa = nameJa
        self.kind = kind
        self.operatorCodes = operatorCodes
        self.regions = regions
    }

    /// Whether every leg of `legs` is run by one of its operators in one of
    /// its regions (and there is at least one leg).
    public func admits(_ legs: [ThroughJourneyLeg]) -> Bool {
        !legs.isEmpty && legs.allSatisfy { operatorCodes.contains($0.operatorCode) && regions.contains($0.region) }
    }

    /// The corridors the game knows, the Shinkansen first.
    public static let catalog: [RailOperatorCorridor] = [
        RailOperatorCorridor(
            id: "corridor-tokaido-sanyo-shinkansen", nameJa: "東海道・山陽新幹線", kind: .shinkansenTrunk,
            operatorCodes: ["jr-central", "jr-west"], regions: [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka]
        ),
        RailOperatorCorridor(
            id: "corridor-hankyu-kyoto-sakaisuji", nameJa: "阪急京都線・大阪メトロ堺筋線", kind: .privateThroughService,
            operatorCodes: ["hankyu", "osaka-metro"], regions: [.jpKansai]
        ),
        RailOperatorCorridor(
            id: "corridor-midosuji-kita-osaka-kyuko", nameJa: "大阪メトロ御堂筋線・北大阪急行", kind: .privateThroughService,
            operatorCodes: ["osaka-metro", "kita-osaka-kyuko"], regions: [.jpKansai]
        ),
        RailOperatorCorridor(
            id: "corridor-hanshin-namba-kintetsu-nara", nameJa: "阪神なんば線・近鉄奈良線", kind: .privateThroughService,
            operatorCodes: ["hanshin", "kintetsu"], regions: [.jpKansai]
        ),
    ]
}

/// The class a passenger rides in, cheapest first.
public enum FareCabinClass: String, CaseIterable, Hashable, Codable, Sendable {
    /// A local or rapid train: the fare only.
    case local
    /// A limited express on a conventional line.
    case limitedExpress
    /// A Shinkansen's non-reserved cars.
    case shinkansenNonReserved
    /// A Shinkansen's reserved seats.
    case shinkansenReserved
    /// A Shinkansen's Green Car.
    case shinkansenGreen

    /// Whether it is a class of a Shinkansen.
    public var isShinkansen: Bool {
        switch self {
        case .local, .limitedExpress: false
        case .shinkansenNonReserved, .shinkansenReserved, .shinkansenGreen: true
        }
    }

    /// Whether a Nozomi or Mizuho charges its supplement in it: only on a
    /// reserved or Green seat; its non-reserved cars cost what a Hikari's do.
    public var paysNozomiSupplement: Bool {
        self == .shinkansenReserved || self == .shinkansenGreen
    }
}

/// One step of a distance fare: each tenth of a kilometre from
/// ``fromTenthsKm`` up to the next step's start costs
/// ``milliYenPerTenthKm`` thousandths of a yen; the last step has no end.
public struct DistanceFareBracket: Hashable, Codable, Sendable {
    public let fromTenthsKm: Int
    public let milliYenPerTenthKm: Int64

    public init(fromTenthsKm: Int, milliYenPerTenthKm: Int64) {
        self.fromTenthsKm = fromTenthsKm
        self.milliYenPerTenthKm = milliYenPerTenthKm
    }
}

/// One step of a charge by distance: a trip up to and including
/// ``upToTenthsKm`` pays ``yen``; the last step (`nil`) takes every
/// longer trip.
public struct ExpressSurchargeStep: Hashable, Codable, Sendable {
    public let upToTenthsKm: Int?
    public let yen: Int64

    public init(upToTenthsKm: Int?, yen: Int64) {
        self.upToTenthsKm = upToTenthsKm
        self.yen = yen
    }
}

/// The game's fare tables for Japan.
public struct JapanFareSchedule: Hashable, Codable, Sendable {
    /// The fare on conventional lines and the private railways' through
    /// services: dear for the first kilometres, cheaper the further.
    public let conventionalBase: [DistanceFareBracket]
    public let conventionalMinimumYen: Int64
    /// The fare when the journey rides a Shinkansen: counted through over
    /// every leg (the connecting conventional legs too) on the trunk
    /// table, the Shinkansen connection rule.
    public let shinkansenBase: [DistanceFareBracket]
    public let shinkansenMinimumYen: Int64
    /// The limited-express charge on a conventional line.
    public let limitedExpress: [ExpressSurchargeStep]
    /// The Shinkansen express charge for a non-reserved seat.
    public let shinkansenNonReserved: [ExpressSurchargeStep]
    /// What a reserved seat adds to the non-reserved charge.
    public let reservedSeatYen: Int64
    /// The Green Car charge, on top of the non-reserved charge.
    public let green: [ExpressSurchargeStep]
    /// The Nozomi and Mizuho supplement on a reserved or Green seat.
    public let nozomiSupplement: [ExpressSurchargeStep]

    public init(
        conventionalBase: [DistanceFareBracket], conventionalMinimumYen: Int64,
        shinkansenBase: [DistanceFareBracket], shinkansenMinimumYen: Int64,
        limitedExpress: [ExpressSurchargeStep], shinkansenNonReserved: [ExpressSurchargeStep], reservedSeatYen: Int64,
        green: [ExpressSurchargeStep], nozomiSupplement: [ExpressSurchargeStep]
    ) {
        self.conventionalBase = conventionalBase
        self.conventionalMinimumYen = conventionalMinimumYen
        self.shinkansenBase = shinkansenBase
        self.shinkansenMinimumYen = shinkansenMinimumYen
        self.limitedExpress = limitedExpress
        self.shinkansenNonReserved = shinkansenNonReserved
        self.reservedSeatYen = reservedSeatYen
        self.green = green
        self.nozomiSupplement = nozomiSupplement
    }

    /// The game's tables (balance values, not an official fare table).
    public static let standard = JapanFareSchedule(
        conventionalBase: JapanFareTables.conventionalBase, conventionalMinimumYen: JapanFareTables.conventionalMinimumYen,
        shinkansenBase: JapanFareTables.shinkansenBase, shinkansenMinimumYen: JapanFareTables.shinkansenMinimumYen,
        limitedExpress: JapanFareTables.limitedExpress, shinkansenNonReserved: JapanFareTables.shinkansenNonReserved,
        reservedSeatYen: JapanFareTables.reservedSeatYen,
        green: JapanFareTables.green, nozomiSupplement: JapanFareTables.nozomiSupplement
    )
}

/// The game's fare tables for Japan, written out to be read: game balance
/// values shaped like the published fares, not an official or live table.
/// `tools/japan-corridor/fare_settlement_audit.py` reads these lines.
public enum JapanFareTables {
    /// Conventional and private-railway fare: 2.40 yen a tenth of a
    /// kilometre for the first 10 km, 1.90 to 40 km, 1.62 to 300 km, 1.285
    /// to 600 km, 0.705 beyond.
    public static let conventionalBase: [DistanceFareBracket] = [
        DistanceFareBracket(fromTenthsKm: 0, milliYenPerTenthKm: 2_400),
        DistanceFareBracket(fromTenthsKm: 100, milliYenPerTenthKm: 1_900),
        DistanceFareBracket(fromTenthsKm: 400, milliYenPerTenthKm: 1_620),
        DistanceFareBracket(fromTenthsKm: 3_000, milliYenPerTenthKm: 1_285),
        DistanceFareBracket(fromTenthsKm: 6_000, milliYenPerTenthKm: 705),
    ]
    public static let conventionalMinimumYen: Int64 = 150

    /// Shinkansen connection (trunk) fare, counted through: 1.62 yen a
    /// tenth of a kilometre to 300 km, 1.285 to 600 km, 0.705 beyond.
    public static let shinkansenBase: [DistanceFareBracket] = [
        DistanceFareBracket(fromTenthsKm: 0, milliYenPerTenthKm: 1_620),
        DistanceFareBracket(fromTenthsKm: 3_000, milliYenPerTenthKm: 1_285),
        DistanceFareBracket(fromTenthsKm: 6_000, milliYenPerTenthKm: 705),
    ]
    public static let shinkansenMinimumYen: Int64 = 200

    /// Conventional limited-express charge by distance.
    public static let limitedExpress: [ExpressSurchargeStep] = [
        ExpressSurchargeStep(upToTenthsKm: 500, yen: 760),
        ExpressSurchargeStep(upToTenthsKm: 1_000, yen: 1_150),
        ExpressSurchargeStep(upToTenthsKm: 1_500, yen: 1_580),
        ExpressSurchargeStep(upToTenthsKm: 2_000, yen: 1_910),
        ExpressSurchargeStep(upToTenthsKm: 3_000, yen: 2_240),
        ExpressSurchargeStep(upToTenthsKm: 4_000, yen: 2_460),
        ExpressSurchargeStep(upToTenthsKm: 6_000, yen: 2_680),
        ExpressSurchargeStep(upToTenthsKm: nil, yen: 2_900),
    ]

    /// Shinkansen non-reserved express charge by distance.
    public static let shinkansenNonReserved: [ExpressSurchargeStep] = [
        ExpressSurchargeStep(upToTenthsKm: 500, yen: 1_000),
        ExpressSurchargeStep(upToTenthsKm: 1_000, yen: 1_500),
        ExpressSurchargeStep(upToTenthsKm: 1_500, yen: 2_000),
        ExpressSurchargeStep(upToTenthsKm: 2_000, yen: 2_400),
        ExpressSurchargeStep(upToTenthsKm: 3_000, yen: 2_800),
        ExpressSurchargeStep(upToTenthsKm: 4_000, yen: 3_100),
        ExpressSurchargeStep(upToTenthsKm: 6_000, yen: 3_500),
        ExpressSurchargeStep(upToTenthsKm: 8_000, yen: 3_900),
        ExpressSurchargeStep(upToTenthsKm: 10_000, yen: 4_200),
        ExpressSurchargeStep(upToTenthsKm: nil, yen: 4_500),
    ]

    /// What a reserved seat adds.
    public static let reservedSeatYen: Int64 = 530

    /// Green Car charge by distance.
    public static let green: [ExpressSurchargeStep] = [
        ExpressSurchargeStep(upToTenthsKm: 1_000, yen: 1_300),
        ExpressSurchargeStep(upToTenthsKm: 2_000, yen: 2_800),
        ExpressSurchargeStep(upToTenthsKm: 4_000, yen: 4_190),
        ExpressSurchargeStep(upToTenthsKm: 6_000, yen: 5_400),
        ExpressSurchargeStep(upToTenthsKm: 8_000, yen: 6_600),
        ExpressSurchargeStep(upToTenthsKm: nil, yen: 7_790),
    ]

    /// Nozomi and Mizuho supplement by distance, reserved and Green seats.
    public static let nozomiSupplement: [ExpressSurchargeStep] = [
        ExpressSurchargeStep(upToTenthsKm: 2_000, yen: 210),
        ExpressSurchargeStep(upToTenthsKm: 4_000, yen: 320),
        ExpressSurchargeStep(upToTenthsKm: 6_000, yen: 530),
        ExpressSurchargeStep(upToTenthsKm: 8_000, yen: 750),
        ExpressSurchargeStep(upToTenthsKm: 10_000, yen: 860),
        ExpressSurchargeStep(upToTenthsKm: nil, yen: 1_050),
    ]
}

/// One leg of a through journey: the part of it in one region on one
/// operator's line.
///
/// Its fields are taken as given; ``MultiRegionFareSettlementEngine``
/// checks them (a distance above zero, an operator, a region of Japan,
/// a region next to the leg before, no player's train in a region not
/// open to the player) and refuses the journey otherwise.
public struct ThroughJourneyLeg: Hashable, Codable, Sendable {
    public let region: RegionID
    /// The operator running it (`jr-central`, `hankyu`), not empty.
    public let operatorCode: String
    /// Its operating distance in tenths of a kilometre, above zero.
    public let distanceTenthsKm: Int
    /// Whether the player's company runs it.
    public let isPlayerOperated: Bool
    /// Whether its region is open to the player.
    public let isUnlockedRegion: Bool

    public init(region: RegionID, operatorCode: String, distanceTenthsKm: Int, isPlayerOperated: Bool, isUnlockedRegion: Bool) {
        self.region = region
        self.operatorCode = operatorCode
        self.distanceTenthsKm = distanceTenthsKm
        self.isPlayerOperated = isPlayerOperated
        self.isUnlockedRegion = isUnlockedRegion
    }
}

/// What a ticket costs, part by part, in whole yen.
public struct FareBreakdown: Hashable, Codable, Sendable {
    public let distanceTenthsKm: Int
    public let cabin: FareCabinClass
    public let isNozomiClass: Bool
    /// The fare by distance.
    public let baseFareYen: Int64
    /// The limited-express or Shinkansen charge, with the reserved seat.
    public let expressYen: Int64
    /// The Green Car charge.
    public let greenYen: Int64
    /// The Nozomi and Mizuho supplement.
    public let nozomiSupplementYen: Int64
    /// All of it.
    public let totalYen: Int64

    public init(
        distanceTenthsKm: Int, cabin: FareCabinClass, isNozomiClass: Bool, baseFareYen: Int64, expressYen: Int64, greenYen: Int64,
        nozomiSupplementYen: Int64, totalYen: Int64
    ) {
        self.distanceTenthsKm = distanceTenthsKm
        self.cabin = cabin
        self.isNozomiClass = isNozomiClass
        self.baseFareYen = baseFareYen
        self.expressYen = expressYen
        self.greenYen = greenYen
        self.nozomiSupplementYen = nozomiSupplementYen
        self.totalYen = totalYen
    }

    /// Everything but the fare by distance.
    public var surchargeYen: Int64 { totalYen - baseFareYen }
}

/// Whose books a leg's share goes into.
public enum LegRevenueKind: String, CaseIterable, Hashable, Codable, Sendable {
    /// The player's company ran it in a region open to the player.
    case playerRevenue
    /// Another operator ran it in a region open to the player.
    case partnerOperatorRevenue
    /// Its region is not open to the player: a partner's takings, kept out
    /// of the player's cash (``externalPartnerRevenue``).
    case externalPartnerRevenue
}

/// One leg's share of a through journey's takings.
public struct LegRevenueAllocation: Hashable, Codable, Sendable {
    /// The leg's place in the journey, from 0.
    public let legIndex: Int
    public let region: RegionID
    public let operatorCode: String
    public let distanceTenthsKm: Int
    /// Its share of the fare by distance.
    public let baseFareYen: Int64
    /// Its share of the charges.
    public let surchargeYen: Int64
    /// Both.
    public let totalYen: Int64
    public let kind: LegRevenueKind

    public init(
        legIndex: Int, region: RegionID, operatorCode: String, distanceTenthsKm: Int, baseFareYen: Int64, surchargeYen: Int64,
        totalYen: Int64, kind: LegRevenueKind
    ) {
        self.legIndex = legIndex
        self.region = region
        self.operatorCode = operatorCode
        self.distanceTenthsKm = distanceTenthsKm
        self.baseFareYen = baseFareYen
        self.surchargeYen = surchargeYen
        self.totalYen = totalYen
        self.kind = kind
    }
}

/// A through journey's ticket and how its takings split among its legs.
/// The legs' shares add up to ``fare``'s total to the yen, and so do the
/// three kinds' sums.
public struct ThroughFareSettlementResult: Hashable, Codable, Sendable {
    /// The ticket, priced over the whole journey's distance.
    public let fare: FareBreakdown
    /// Each leg's share, in the legs' order.
    public let allocations: [LegRevenueAllocation]
    /// The corridor in ``RailOperatorCorridor/catalog`` that takes every
    /// leg, `nil` when none does.
    public let corridorID: String?
    public let playerRevenueYen: Int64
    public let partnerOperatorRevenueYen: Int64
    public let externalPartnerRevenueYen: Int64

    public init(
        fare: FareBreakdown, allocations: [LegRevenueAllocation], corridorID: String?, playerRevenueYen: Int64,
        partnerOperatorRevenueYen: Int64, externalPartnerRevenueYen: Int64
    ) {
        self.fare = fare
        self.allocations = allocations
        self.corridorID = corridorID
        self.playerRevenueYen = playerRevenueYen
        self.partnerOperatorRevenueYen = partnerOperatorRevenueYen
        self.externalPartnerRevenueYen = externalPartnerRevenueYen
    }
}

/// One ride on a pass: how far it went in which region.
public struct RailPassRide: Hashable, Codable, Sendable {
    public let region: RegionID
    /// Above zero, in tenths of a kilometre.
    public let distanceTenthsKm: Int

    public init(region: RegionID, distanceTenthsKm: Int) {
        self.region = region
        self.distanceTenthsKm = distanceTenthsKm
    }
}

/// A pass the game sells: its price and where it is good.
public struct RailPassProduct: Hashable, Codable, Sendable {
    public let id: String
    public let nameJa: String
    public let priceYen: Int64
    /// The region it is sold in, whose books keep it when it is not ridden.
    public let issuingRegion: RegionID
    /// The regions it is good in, ``issuingRegion`` among them.
    public let coveredRegions: [RegionID]

    public init(id: String, nameJa: String, priceYen: Int64, issuingRegion: RegionID, coveredRegions: [RegionID]) {
        self.id = id
        self.nameJa = nameJa
        self.priceYen = priceYen
        self.issuingRegion = issuingRegion
        self.coveredRegions = coveredRegions
    }

    /// A day of the Kansai region's lines (game balance value).
    public static let kansaiAreaDayPass = RailPassProduct(
        id: "pass-kansai-area-day", nameJa: "関西エリア1日乗車券", priceYen: 2_800, issuingRegion: .jpKansai, coveredRegions: [.jpKansai]
    )
    /// The Tokaido and Sanyo Shinkansen from Tokyo to Hakata (game balance
    /// value).
    public static let tokaidoSanyoCorridorPass = RailPassProduct(
        id: "pass-tokaido-sanyo-corridor", nameJa: "東海道・山陽新幹線周遊パス", priceYen: 47_000, issuingRegion: .jpTokyo,
        coveredRegions: [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka]
    )

    /// The passes the game knows.
    public static let catalog: [RailPassProduct] = [kansaiAreaDayPass, tokaidoSanyoCorridorPass]
}

/// One region's share of a pass.
public struct RegionPassShare: Hashable, Codable, Sendable {
    public let region: RegionID
    /// The distance ridden there on the pass, `0` for the issuing region
    /// when nothing was ridden.
    public let distanceTenthsKm: Int64
    public let yen: Int64

    public init(region: RegionID, distanceTenthsKm: Int64, yen: Int64) {
        self.region = region
        self.distanceTenthsKm = distanceTenthsKm
        self.yen = yen
    }
}

/// How a pass's price splits among the regions ridden on it, in the order
/// of ``RegionID/allCases``; the shares add up to the price to the yen.
public struct RailPassAllocationResult: Hashable, Codable, Sendable {
    public let passPriceYen: Int64
    public let issuingRegion: RegionID
    public let shares: [RegionPassShare]

    public init(passPriceYen: Int64, issuingRegion: RegionID, shares: [RegionPassShare]) {
        self.passPriceYen = passPriceYen
        self.issuingRegion = issuingRegion
        self.shares = shares
    }
}

/// Why a fare or a split was refused.
public enum FareSettlementError: Error, Hashable, Codable, Sendable {
    /// A distance of zero or less.
    case invalidDistance
    /// Longer than ``MultiRegionFareSettlementEngine/maximumDistanceTenthsKm``.
    case distanceTooLong
    /// A Nozomi or Mizuho asked of a class that is not a Shinkansen's.
    case nozomiClassRequiresShinkansen
    case noLegs
    /// More than ``MultiRegionFareSettlementEngine/maximumLegs``.
    case tooManyLegs
    case invalidLegDistance(legIndex: Int)
    case emptyOperatorCode(legIndex: Int)
    case regionOutsideJapan(legIndex: Int)
    /// The leg's region is neither its predecessor's nor joined to it by a
    /// portal (``BorderPortalCatalog``).
    case regionsNotAdjacent(legIndex: Int)
    /// The player's train in a region not open to the player.
    case playerOperatedInLockedRegion(legIndex: Int)
    /// A pass price below zero or above
    /// ``MultiRegionFareSettlementEngine/maximumPassPriceYen``.
    case invalidPassPrice
    case issuingRegionOutsideJapan
    case invalidRideDistance(rideIndex: Int)
    case rideRegionOutsideJapan(rideIndex: Int)
    /// A ride in a region the pass is not good in.
    case rideOutsidePassArea(rideIndex: Int)
    /// The schedule's tables fail ``JapanFareSchedule/validateBrackets()``.
    case invalidFareTables
    /// A sum or product would pass `Int64`.
    case arithmeticOverflow
}

/// What is wrong with a table of a ``JapanFareSchedule``.
public struct FareTableIssue: Hashable, Codable, Sendable {
    public enum Problem: String, Hashable, Codable, Sendable {
        case emptyTable
        case firstBracketNotAtZero
        case boundsNotIncreasing
        case negativeRate
        case rateIncreasesWithDistance
        case openEndNotLast
        case missingOpenEnd
        case chargeDecreasesWithDistance
        case negativeAmount
    }

    /// The table's name in ``JapanFareTables``.
    public let table: String
    /// The row, from 0; `0` for a whole-table problem.
    public let index: Int
    public let problem: Problem

    public init(table: String, index: Int, problem: Problem) {
        self.table = table
        self.index = index
        self.problem = problem
    }
}
