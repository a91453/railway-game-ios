import Foundation

// Decision 1577 (BLUEPRINT-MULTILINE-DRAFT-SPEC): the tables of a
// blueprint draft that holds several new lines at once, their stations,
// crossovers and quadruple track, priced on a seven-tier elevation ladder
// times a water crossing times a track count, plus land, demolished
// buildings, stations and crossovers. The rules that read these tables are
// in `BlueprintMultilineDraftEngine.swift`; the second, independent copy of
// both is `tools/ui-checks/blueprint_multiline_draft_audit.py`.
//
// This is draft state of the presentation layer only. It does not import
// GameCore, adds nothing to a save and changes no golden or replay: the
// single-line draft (`LineDraftRoute`, `LineDraftSummary`,
// `MapLineDraft`) stays as it is, and a later decision maps an approved
// blueprint onto `GameWorld` commands. Every number is an integer: metres,
// permille, credits, riders a day and days.

/// The seven tiers of the elevation cost ladder, from deepest to highest.
public enum BlueprintMultilineDraftElevationTier: String, CaseIterable, Hashable, Sendable {
    case deepTunnel
    case cutAndCover
    case cutting
    case atGrade
    case embankment
    case viaduct
    case highViaduct

    /// −3 (deep tunnel) to +3 (high viaduct); 0 is at grade.
    public var tier: Int {
        switch self {
        case .deepTunnel: -3
        case .cutAndCover: -2
        case .cutting: -1
        case .atGrade: 0
        case .embankment: 1
        case .viaduct: 2
        case .highViaduct: 3
        }
    }

    /// Credits a metre of one dry track (game default).
    public var baseCreditsPerMeter: Int {
        switch self {
        case .deepTunnel: 180_000
        case .cutAndCover: 115_000
        case .cutting: 52_000
        case .atGrade: 30_000
        case .embankment: 41_000
        case .viaduct: 86_000
        case .highViaduct: 132_000
        }
    }

    /// How much of the land under the route is bought, in permille: none
    /// for a bored tunnel, more than the route's width for an embankment's
    /// slopes, only the piers for a viaduct (game default).
    public var footprintPermille: Int {
        switch self {
        case .deepTunnel: 0
        case .cutAndCover: 1_000
        case .cutting: 1_000
        case .atGrade: 1_000
        case .embankment: 1_200
        case .viaduct: 400
        case .highViaduct: 450
        }
    }
}

/// What a segment crosses: nothing, a river, a bay or the sea, or the
/// water bored under.
public enum BlueprintMultilineDraftWaterCrossing: String, CaseIterable, Hashable, Sendable {
    case none
    case riverBridge
    case baySeaBridge
    case underwaterShieldTunnel

    /// The cost multiplier, in permille (game default).
    public var permille: Int {
        switch self {
        case .none: 1_000
        case .riverBridge: 1_650
        case .baySeaBridge: 2_600
        case .underwaterShieldTunnel: 3_100
        }
    }

    /// The tiers the crossing can be built on: a river bridge from an
    /// embankment up, a bay or sea bridge only on a viaduct, a shield
    /// tunnel only bored deep.
    public var allowedTiers: [BlueprintMultilineDraftElevationTier] {
        let lowest: Int
        switch self {
        case .none: return BlueprintMultilineDraftElevationTier.allCases
        case .underwaterShieldTunnel: return [.deepTunnel]
        case .riverBridge: lowest = 1
        case .baySeaBridge: lowest = 2
        }
        return BlueprintMultilineDraftElevationTier.allCases.filter { item in item.tier >= lowest }
    }
}

/// How many tracks a segment lays.
public enum BlueprintMultilineDraftTrackCount: String, CaseIterable, Hashable, Sendable {
    case single
    case double
    case quadruple

    public var tracks: Int {
        switch self {
        case .single: 1
        case .double: 2
        case .quadruple: 4
        }
    }

    /// The cost multiplier, in permille (game default).
    public var permille: Int {
        switch self {
        case .single: 1_000
        case .double: 1_750
        case .quadruple: 3_150
        }
    }
}

/// The land a segment's route takes.
public enum BlueprintMultilineDraftLandClass: String, CaseIterable, Hashable, Sendable {
    case none
    case rural
    case suburban
    case urban

    /// Credits a metre of one track's width (game default).
    public var creditsPerMeter: Int {
        switch self {
        case .none: 0
        case .rural: 4_000
        case .suburban: 18_000
        case .urban: 65_000
        }
    }
}

/// A crossover between the tracks of a double or quadruple segment.
public enum BlueprintMultilineDraftCrossoverKind: String, CaseIterable, Hashable, Sendable {
    case single
    case scissors

    /// Credits (game default).
    public var credits: Int {
        switch self {
        case .single: 45_000_000
        case .scissors: 110_000_000
        }
    }
}

/// How a line is powered; two lines on one track must agree.
public enum BlueprintMultilineDraftPower: String, CaseIterable, Hashable, Sendable {
    case dc1500Overhead
    case ac25kvOverhead
    case dc750ThirdRail
    case nonElectrified
}

/// Which batch of the blueprint a line is built in.
public enum BlueprintMultilineDraftPhase: String, CaseIterable, Hashable, Sendable {
    case phase1
    case phase2
}

/// What one commit builds.
public enum BlueprintMultilineDraftSelection: String, CaseIterable, Hashable, Sendable {
    /// Phase 1's lines and their stations.
    case phase1Only
    /// Phase 2's lines, Phase 1 already built: a station or a shared
    /// segment Phase 1 built is not paid again.
    case phase2AfterPhase1
    /// Every line at once.
    case allPhases
}

/// A station of the blueprint.
public struct BlueprintMultilineDraftStation: Equatable, Hashable, Sendable {
    public let id: String
    /// The station's own level; it sets the station's price class.
    public let tier: BlueprintMultilineDraftElevationTier
    public let platformTracks: Int
    /// The riders a day who live or work within reach of the station.
    public let catchmentRiders: Int
    /// The existing lines a passenger can change to here; above zero, the
    /// station joins the blueprint to the network already built.
    public let existingTransfers: Int

    public init(id: String, tier: BlueprintMultilineDraftElevationTier, platformTracks: Int, catchmentRiders: Int, existingTransfers: Int) {
        self.id = id
        self.tier = tier
        self.platformTracks = platformTracks
        self.catchmentRiders = catchmentRiders
        self.existingTransfers = existingTransfers
    }
}

/// The track between two consecutive stations of a line.
public struct BlueprintMultilineDraftSegment: Equatable, Hashable, Sendable {
    public let meters: Int
    public let tier: BlueprintMultilineDraftElevationTier
    public let water: BlueprintMultilineDraftWaterCrossing
    public let tracks: BlueprintMultilineDraftTrackCount
    public let land: BlueprintMultilineDraftLandClass
    public let demolishedBuildings: Int

    public init(
        meters: Int, tier: BlueprintMultilineDraftElevationTier, water: BlueprintMultilineDraftWaterCrossing,
        tracks: BlueprintMultilineDraftTrackCount, land: BlueprintMultilineDraftLandClass, demolishedBuildings: Int
    ) {
        self.meters = meters
        self.tier = tier
        self.water = water
        self.tracks = tracks
        self.land = land
        self.demolishedBuildings = demolishedBuildings
    }
}

/// A crossover on one of a line's segments.
public struct BlueprintMultilineDraftCrossover: Equatable, Hashable, Sendable {
    /// The index of the segment in the line's `segments`.
    public let segment: Int
    public let kind: BlueprintMultilineDraftCrossoverKind

    public init(segment: Int, kind: BlueprintMultilineDraftCrossoverKind) {
        self.segment = segment
        self.kind = kind
    }
}

/// One line of the blueprint: its stations in order and one segment
/// between each two.
public struct BlueprintMultilineDraftLine: Equatable, Hashable, Sendable {
    public let id: String
    public let gaugeMm: Int
    public let power: BlueprintMultilineDraftPower
    public let phase: BlueprintMultilineDraftPhase
    public let stationIDs: [String]
    public let segments: [BlueprintMultilineDraftSegment]
    public let crossovers: [BlueprintMultilineDraftCrossover]

    public init(
        id: String, gaugeMm: Int, power: BlueprintMultilineDraftPower, phase: BlueprintMultilineDraftPhase,
        stationIDs: [String], segments: [BlueprintMultilineDraftSegment], crossovers: [BlueprintMultilineDraftCrossover] = []
    ) {
        self.id = id
        self.gaugeMm = gaugeMm
        self.power = power
        self.phase = phase
        self.stationIDs = stationIDs
        self.segments = segments
        self.crossovers = crossovers
    }
}

/// The whole blueprint: every station and line the player has drawn and
/// not yet built.
public struct BlueprintMultilineDraft: Equatable, Hashable, Sendable {
    public let stations: [BlueprintMultilineDraftStation]
    public let lines: [BlueprintMultilineDraftLine]

    public init(stations: [BlueprintMultilineDraftStation], lines: [BlueprintMultilineDraftLine]) {
        self.stations = stations
        self.lines = lines
    }
}

/// The money a commit draws on, as the draft reads it.
public struct BlueprintMultilineDraftLedger: Equatable, Hashable, Sendable {
    public let cashCredits: Int
    public let creditLimitCredits: Int
    public let creditDrawnCredits: Int
    /// Kept back for running the network in an emergency; a commit may not
    /// spend into it.
    public let reserveBufferCredits: Int

    public init(cashCredits: Int, creditLimitCredits: Int, creditDrawnCredits: Int, reserveBufferCredits: Int) {
        self.cashCredits = cashCredits
        self.creditLimitCredits = creditLimitCredits
        self.creditDrawnCredits = creditDrawnCredits
        self.reserveBufferCredits = reserveBufferCredits
    }
}

/// One operating scenario: a blueprint drawn from the catalogue, a ledger,
/// what to build, and the verdict the gate must give.
public struct BlueprintMultilineDraftScenario: Equatable, Sendable {
    public let id: String
    public let stationIDs: [String]
    public let lineIDs: [String]
    public let ledger: BlueprintMultilineDraftLedger
    public let selection: BlueprintMultilineDraftSelection
    /// `["approved"]`, or the blockers' codes in order.
    public let expected: [String]
}

/// Whether a fact is arithmetic that holds whatever the values, or a game
/// value chosen for play.
public enum BlueprintMultilineDraftFactCategory: String, CaseIterable, Hashable, Sendable {
    case exactMath
    case gameDefault
}

/// One row of the fact ledger.
public struct BlueprintMultilineDraftFact: Equatable, Sendable {
    public let key: String
    public let category: BlueprintMultilineDraftFactCategory
    public let note: String
}

/// One named game value.
public struct BlueprintMultilineDraftRate: Equatable, Sendable {
    public let key: String
    public let value: Int
}

/// Decision 1577's tables.
public enum BlueprintMultilineDraftSpec {
    public static let decision = 1_577
    public static let task = "BLUEPRINT-MULTILINE-DRAFT-SPEC"

    /// The gauges a blueprint line may use, in millimetres.
    public static let legalGaugesMm = [762, 1_067, 1_435]

    // MARK: - Game values

    public static let buildingCompensationCredits = 25_000_000
    public static let stationUndergroundCredits = 900_000_000
    public static let stationSurfaceCredits = 300_000_000
    public static let stationElevatedCredits = 600_000_000
    public static let stationPlatformTrackCredits = 80_000_000
    public static let segmentMetersMin = 1
    public static let segmentMetersMax = 100_000
    public static let capturePermille = 180
    public static let transferBonusPermille = 120
    public static let transferBonusCap = 3
    public static let interchangeBonusPermille = 80
    public static let interchangeBonusCap = 3
    public static let tripSharePermille = 450
    public static let tripMetersMin = 2_000
    public static let tripMetersMax = 25_000
    public static let fareBaseCredits = 25
    public static let farePerKmCredits = 4
    public static let trackUpkeepPer100000 = 3
    public static let stationUpkeepCredits = 200_000
    public static let crossoverUpkeepCredits = 30_000
    public static let slowPaybackDays = 7_300
    public static let undoFeeCredits = 0

    /// Every value above, by the key the fact ledger and the audit use.
    public static let rates: [BlueprintMultilineDraftRate] = [
        BlueprintMultilineDraftRate(key: "buildingCompensationCredits", value: buildingCompensationCredits),
        BlueprintMultilineDraftRate(key: "stationUndergroundCredits", value: stationUndergroundCredits),
        BlueprintMultilineDraftRate(key: "stationSurfaceCredits", value: stationSurfaceCredits),
        BlueprintMultilineDraftRate(key: "stationElevatedCredits", value: stationElevatedCredits),
        BlueprintMultilineDraftRate(key: "stationPlatformTrackCredits", value: stationPlatformTrackCredits),
        BlueprintMultilineDraftRate(key: "segmentMetersMin", value: segmentMetersMin),
        BlueprintMultilineDraftRate(key: "segmentMetersMax", value: segmentMetersMax),
        BlueprintMultilineDraftRate(key: "capturePermille", value: capturePermille),
        BlueprintMultilineDraftRate(key: "transferBonusPermille", value: transferBonusPermille),
        BlueprintMultilineDraftRate(key: "transferBonusCap", value: transferBonusCap),
        BlueprintMultilineDraftRate(key: "interchangeBonusPermille", value: interchangeBonusPermille),
        BlueprintMultilineDraftRate(key: "interchangeBonusCap", value: interchangeBonusCap),
        BlueprintMultilineDraftRate(key: "tripSharePermille", value: tripSharePermille),
        BlueprintMultilineDraftRate(key: "tripMetersMin", value: tripMetersMin),
        BlueprintMultilineDraftRate(key: "tripMetersMax", value: tripMetersMax),
        BlueprintMultilineDraftRate(key: "fareBaseCredits", value: fareBaseCredits),
        BlueprintMultilineDraftRate(key: "farePerKmCredits", value: farePerKmCredits),
        BlueprintMultilineDraftRate(key: "trackUpkeepPer100000", value: trackUpkeepPer100000),
        BlueprintMultilineDraftRate(key: "stationUpkeepCredits", value: stationUpkeepCredits),
        BlueprintMultilineDraftRate(key: "crossoverUpkeepCredits", value: crossoverUpkeepCredits),
        BlueprintMultilineDraftRate(key: "slowPaybackDays", value: slowPaybackDays),
        BlueprintMultilineDraftRate(key: "undoFeeCredits", value: undoFeeCredits),
    ]

    // MARK: - The catalogue

    private static func station(_ id: String, _ tier: BlueprintMultilineDraftElevationTier, _ platforms: Int, _ catchment: Int, _ transfers: Int) -> BlueprintMultilineDraftStation {
        BlueprintMultilineDraftStation(id: id, tier: tier, platformTracks: platforms, catchmentRiders: catchment, existingTransfers: transfers)
    }

    private static func segment(
        _ meters: Int, _ tier: BlueprintMultilineDraftElevationTier, _ water: BlueprintMultilineDraftWaterCrossing,
        _ tracks: BlueprintMultilineDraftTrackCount, _ land: BlueprintMultilineDraftLandClass, _ buildings: Int
    ) -> BlueprintMultilineDraftSegment {
        BlueprintMultilineDraftSegment(meters: meters, tier: tier, water: water, tracks: tracks, land: land, demolishedBuildings: buildings)
    }

    /// The ten stations the scenarios draw from.
    public static let stations: [BlueprintMultilineDraftStation] = [
        station("S01", .deepTunnel, 4, 180_000, 2),
        station("S02", .cutAndCover, 2, 90_000, 0),
        station("S03", .viaduct, 2, 40_000, 0),
        station("S04", .atGrade, 2, 55_000, 1),
        station("S05", .viaduct, 2, 30_000, 0),
        station("S06", .cutAndCover, 2, 70_000, 0),
        station("S07", .atGrade, 4, 20_000, 0),
        station("S08", .embankment, 2, 25_000, 0),
        station("S09", .highViaduct, 4, 60_000, 1),
        station("S10", .atGrade, 1, 5_000, 0),
    ]

    /// The quadruple viaduct between S04 and S07, which L4 owns and the
    /// clashing lines L7 and L8 try to share.
    private static let quadrupleS04S07 = segment(4_000, .viaduct, .none, .quadruple, .urban, 12)

    /// The lines the scenarios draw from: L1 to L6 are one sound network;
    /// L7 to L11 each break one rule.
    public static let lines: [BlueprintMultilineDraftLine] = [
        BlueprintMultilineDraftLine(id: "L1", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S01", "S02", "S04"], segments: [
            segment(2_400, .deepTunnel, .none, .double, .urban, 0),
            segment(1_800, .cutAndCover, .none, .double, .urban, 6),
        ], crossovers: [BlueprintMultilineDraftCrossover(segment: 1, kind: .scissors)]),
        BlueprintMultilineDraftLine(id: "L2", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S04", "S03", "S05"], segments: [
            segment(3_000, .viaduct, .riverBridge, .double, .suburban, 2),
            segment(2_200, .embankment, .none, .double, .suburban, 4),
        ], crossovers: [BlueprintMultilineDraftCrossover(segment: 0, kind: .single)]),
        BlueprintMultilineDraftLine(id: "L3", gaugeMm: 1_435, power: .ac25kvOverhead, phase: .phase2, stationIDs: ["S01", "S06"], segments: [
            segment(6_500, .deepTunnel, .underwaterShieldTunnel, .double, .none, 0),
        ]),
        BlueprintMultilineDraftLine(id: "L4", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S04", "S07", "S09"], segments: [
            quadrupleS04S07,
            segment(3_500, .highViaduct, .none, .quadruple, .suburban, 3),
        ], crossovers: [
            BlueprintMultilineDraftCrossover(segment: 0, kind: .scissors),
            BlueprintMultilineDraftCrossover(segment: 1, kind: .single),
        ]),
        BlueprintMultilineDraftLine(id: "L5", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase2, stationIDs: ["S07", "S08"], segments: [
            segment(2_800, .cutting, .none, .single, .rural, 0),
        ]),
        BlueprintMultilineDraftLine(id: "L6", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase2, stationIDs: ["S05", "S09"], segments: [
            segment(5_200, .highViaduct, .baySeaBridge, .double, .none, 0),
        ]),
        BlueprintMultilineDraftLine(id: "L7", gaugeMm: 1_435, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S04", "S07"], segments: [quadrupleS04S07]),
        BlueprintMultilineDraftLine(id: "L8", gaugeMm: 1_067, power: .dc750ThirdRail, phase: .phase1, stationIDs: ["S04", "S07"], segments: [quadrupleS04S07]),
        BlueprintMultilineDraftLine(id: "L9", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S02", "S08"], segments: [
            segment(3_000, .atGrade, .baySeaBridge, .single, .rural, 0),
        ]),
        BlueprintMultilineDraftLine(id: "L10", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S07", "S08"], segments: [
            segment(2_800, .cutting, .none, .single, .rural, 0),
        ], crossovers: [BlueprintMultilineDraftCrossover(segment: 0, kind: .single)]),
        BlueprintMultilineDraftLine(id: "L11", gaugeMm: 1_000, power: .dc1500Overhead, phase: .phase2, stationIDs: ["S07", "S08"], segments: [
            segment(2_800, .cutting, .none, .single, .rural, 0),
        ]),
    ]

    // MARK: - The twelve scenarios

    private static func ledger(_ cash: Int, _ limit: Int, _ drawn: Int, _ reserve: Int) -> BlueprintMultilineDraftLedger {
        BlueprintMultilineDraftLedger(cashCredits: cash, creditLimitCredits: limit, creditDrawnCredits: drawn, reserveBufferCredits: reserve)
    }

    public static let ampleLedger = ledger(40_000_000_000, 10_000_000_000, 0, 2_000_000_000)
    private static let fullNetwork = ["S01", "S02", "S03", "S04", "S05", "S06", "S07", "S08", "S09"]
    private static let phase1Core = ["S01", "S02", "S03", "S04", "S05", "S07", "S09"]
    private static let soundLines = ["L1", "L2", "L3", "L4", "L5", "L6"]

    private static func scenario(
        _ id: String, _ stations: [String], _ lines: [String], _ ledger: BlueprintMultilineDraftLedger,
        _ selection: BlueprintMultilineDraftSelection, _ expected: [String]
    ) -> BlueprintMultilineDraftScenario {
        BlueprintMultilineDraftScenario(id: id, stationIDs: stations, lineIDs: lines, ledger: ledger, selection: selection, expected: expected)
    }

    /// Four the gate approves and eight it blocks, each for one reason.
    public static let scenarios: [BlueprintMultilineDraftScenario] = [
        scenario("phase1Core", phase1Core, ["L1", "L2", "L4"], ampleLedger, .phase1Only, ["approved"]),
        scenario("fullNetworkOnCredit", fullNetwork, soundLines, ledger(20_000_000_000, 15_000_000_000, 1_000_000_000, 1_500_000_000), .allPhases, ["approved"]),
        scenario("phase2AfterPhase1", fullNetwork, soundLines, ampleLedger, .phase2AfterPhase1, ["approved"]),
        scenario("airportExpress", ["S01", "S02", "S04", "S06"], ["L1", "L3"], ampleLedger, .allPhases, ["approved"]),
        scenario("shortOfFunds", phase1Core, ["L1", "L2", "L4"], ledger(8_000_000_000, 2_000_000_000, 500_000_000, 500_000_000), .phase1Only, ["insufficientFunds:2587587500"]),
        scenario("reserveBreached", phase1Core, ["L1", "L2", "L4"], ledger(11_000_000_000, 2_000_000_000, 0, 1_500_000_000), .phase1Only, ["reserveBreached:587587500"]),
        scenario("isolatedHalt", ["S01", "S02", "S04", "S10"], ["L1"], ampleLedger, .allPhases, ["isolatedStation:S10"]),
        scenario("gaugeClash", ["S04", "S07", "S09"], ["L4", "L7"], ampleLedger, .allPhases, ["gaugeMix:S04~S07"]),
        scenario("powerClash", ["S04", "S07", "S09"], ["L4", "L8"], ampleLedger, .allPhases, ["powerMix:S04~S07"]),
        scenario("duplicateStation", ["S01", "S02", "S04", "S04"], ["L1"], ampleLedger, .allPhases, ["duplicateStation:S04"]),
        scenario("seaBridgeAtGrade", ["S01", "S02", "S04", "S08"], ["L1", "L9"], ampleLedger, .allPhases, ["waterTier:L9#0"]),
        scenario("crossoverOnSingle", ["S04", "S07", "S08", "S09"], ["L4", "L10"], ampleLedger, .allPhases, ["crossoverSingle:L10#0"]),
    ]

    // MARK: - The fact ledger

    private static let exactFacts: [(String, String)] = [
        ("rule.segmentCost", "track = round(m x base x water x tracks / 1,000,000), half up"),
        ("rule.landCost", "land = round(m x rate x tracks x footprint / 1,000,000), half up"),
        ("rule.totalCost", "total = track + land + buildings + stations + crossovers"),
        ("rule.segmentCount", "a line has one segment fewer than its stations"),
        ("rule.sharedSegment", "a station pair two lines share is built once, by its first owner"),
        ("rule.headroom", "headroom = cash + (limit - drawn) - reserve"),
        ("rule.spendOrder", "cash first, then the credit line"),
        ("rule.payback", "payback days = ceil(total / (revenue - upkeep))"),
        ("rule.undo", "undo restores the ledger before the commit exactly"),
    ]

    /// The exact rules first, then every game value; `--pending` prints the
    /// game values.
    public static let facts: [BlueprintMultilineDraftFact] = {
        var rows = exactFacts.map { item in BlueprintMultilineDraftFact(key: item.0, category: .exactMath, note: item.1) }
        func game(_ key: String, _ note: String) {
            rows.append(BlueprintMultilineDraftFact(key: key, category: .gameDefault, note: note))
        }
        for tier in BlueprintMultilineDraftElevationTier.allCases {
            game("tier." + tier.rawValue + ".base", String(tier.baseCreditsPerMeter) + " credits/m")
            game("tier." + tier.rawValue + ".footprint", String(tier.footprintPermille) + " permille")
        }
        for water in BlueprintMultilineDraftWaterCrossing.allCases {
            game("water." + water.rawValue, String(water.permille) + " permille")
        }
        for tracks in BlueprintMultilineDraftTrackCount.allCases {
            game("tracks." + tracks.rawValue, String(tracks.permille) + " permille")
        }
        for land in BlueprintMultilineDraftLandClass.allCases {
            game("land." + land.rawValue, String(land.creditsPerMeter) + " credits/m")
        }
        for kind in BlueprintMultilineDraftCrossoverKind.allCases {
            game("crossover." + kind.rawValue, String(kind.credits) + " credits")
        }
        for item in rates {
            game("rate." + item.key, String(item.value))
        }
        return rows
    }()
}
