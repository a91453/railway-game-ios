// Decision 1483 (NAGOYA-WAVE1-TIMETABLE-OPERATIONS-SPEC): the Swift side of
// `tools/nagoya-map/nagoya_wave1_timetable_spec.json`, the operating plan of
// the seven Nagoya Wave 1 lines of decision 1476's ``NagoyaWave1WiringSpec``:
// each line's service patterns at the peak, the off-peak standard hour and
// late at night, the Meijo Line run both ways round its loop, the μSKY
// airport express, the walking buffers inside the nine interchanges and to
// the Tokaido Shinkansen, and the consists each line needs.
//
// Trains an hour at the peak and off it are the contract's (decision 1405);
// late-night trains, planning speeds, turnarounds and walking times are this
// decision's game defaults; what the public sources do not give is in
// ``NagoyaWave1TimetableSpec/pendingItems``, never guessed. Data and checks
// only: nothing here runs a train, sells a line or touches a save. All
// arithmetic is on whole seconds, so every result is the same on every
// platform. `NagoyaWave1TimetableTests` holds this file to the JSON field by
// field, and `nagoya_wave1_timetable_contracts.py --check` holds the JSON to
// the contract and to this file.

import Foundation
import GameCore

/// The three periods a line's service is planned for.
enum NagoyaWave1ServicePeriod: String, Hashable, Sendable, Codable, CaseIterable {
    case peak
    case offpeak
    case lateNight
}

/// The Meijo Line's two ways round. `clockwise` runs in rising station
/// numbers (Kanayama, Sakae, Ozone, Motoyama, Aratamabashi, Kanayama).
enum NagoyaWave1LoopDirection: String, Hashable, Sendable, Codable, CaseIterable {
    case clockwise
    case counterClockwise

    /// The operator's name for the direction; which name goes with rising
    /// numbers is still pending (`meijoLoop|directionNames`).
    var nameJA: String {
        switch self {
        case .clockwise: "右回り"
        case .counterClockwise: "左回り"
        }
    }
}

/// One kind of train on a line: where it calls, how often, how long it takes
/// end to end and what it runs with.
struct NagoyaWave1ServicePattern: Hashable, Sendable, Codable {
    /// `<line>|<slug>`.
    var id: String
    /// One of the line's `gameServices`.
    var gameService: String
    /// The stations every train of the pattern calls at, in line order.
    var stops: [String]
    /// Stations only some of its trains call at (pending the official list).
    var partialStops: [String]
    /// Trains an hour by period; `nil` where the public sources give only the
    /// line's total.
    var peakTph: Int?
    var offpeakTph: Int?
    var lateNightTph: Int?
    /// End to end (one lap for the loop).
    var oneWaySeconds: Int
    /// The planning speed `oneWaySeconds` comes from; `nil` when the run time
    /// is the contract's own (μSKY's 28 minutes).
    var planningSpeedKmh: Int?
    /// The contract's rolling-stock series and its longest formation.
    var series: String
    var cars: Int
    /// The 3D model key reserved for Wave 1; no model is in the game yet.
    var modelKey: String

    var lineID: String { String(id.split(separator: "|").first ?? Substring(id)) }

    /// Every station a train of the pattern may call at.
    var served: Set<String> { Set(stops).union(partialStops) }

    func tph(_ period: NagoyaWave1ServicePeriod) -> Int? {
        switch period {
        case .peak: peakTph
        case .offpeak: offpeakTph
        case .lateNight: lateNightTph
        }
    }
}

/// A faster pattern that passes a slower one somewhere on the line; where is
/// pending.
struct NagoyaWave1Overtake: Hashable, Sendable, Codable {
    var faster: String
    var slower: String
}

/// A Wave 1 line's operating plan.
struct NagoyaWave1LineOperations: Hashable, Sendable, Codable {
    var id: String
    /// The contract's figures (decision 1405).
    var peakTph: Int
    var peakHeadwayMin: Double
    var offpeakTph: Int
    var offpeakHeadwayMin: Double
    /// `ceil(offpeakTph / 2)`, a game default.
    var lateNightTph: Int
    /// Whether the off-peak figure or its split has more than one source.
    var offpeakVerified: Bool
    /// At each terminus; at Kanayama once a lap for the loop.
    var minTurnaroundSeconds: Int
    var patterns: [NagoyaWave1ServicePattern]
    var overtakes: [NagoyaWave1Overtake]

    func tph(_ period: NagoyaWave1ServicePeriod) -> Int {
        switch period {
        case .peak: peakTph
        case .offpeak: offpeakTph
        case .lateNight: lateNightTph
        }
    }

    /// The pattern with the longest run, which the line's fleet is sized on.
    var slowestPattern: NagoyaWave1ServicePattern? { patterns.max { $0.oneWaySeconds < $1.oneWaySeconds } }
}

/// The Meijo Line round its loop both ways.
struct NagoyaWave1LoopOperations: Hashable, Sendable, Codable {
    var lineID: String
    /// Where both directions' departures are timed: where the loop closes.
    var referenceStation: String
    /// The contract's loop order and the same reversed, each back to the
    /// reference station.
    var clockwise: [String]
    var counterClockwise: [String]
    /// The least time between a train each way at the reference station.
    var antiSimultaneousGuardSeconds: Int
    /// The Meiko Line's through running is left for later (decision 1405).
    var meikoThroughRunningInWave1: Bool

    func order(_ direction: NagoyaWave1LoopDirection) -> [String] {
        direction == .clockwise ? clockwise : counterClockwise
    }
}

/// The μSKY from Meitetsu Nagoya to Chubu Centrair.
struct NagoyaWave1AirportExpress: Hashable, Sendable, Codable {
    var lineID: String
    var pattern: String
    var origin: String
    var railStation: String
    var airportIATA: String
    /// The line's other patterns, each of which serves more stations.
    var strictSubsetOf: [String]
}

/// A walk between two members of an interchange, the same both ways.
struct NagoyaWave1TransferPair: Hashable, Sendable, Codable {
    var a: String
    var b: String
    var walkSeconds: Int

    init(_ a: String, _ b: String, walkSeconds: Int) {
        self.a = a
        self.b = b
        self.walkSeconds = walkSeconds
    }

    func joins(_ x: String, _ y: String) -> Bool { (a == x && b == y) || (a == y && b == x) }
}

/// A walk from a member to something outside Wave 1.
struct NagoyaWave1ExternalTransfer: Hashable, Sendable, Codable {
    var member: String
    var target: String
    /// `nil` while pending.
    var walkSeconds: Int?
    var inWave1: Bool
}

/// The walks of one of the nine interchanges.
struct NagoyaWave1HubTransfers: Hashable, Sendable, Codable {
    var hub: String
    var pairs: [NagoyaWave1TransferPair]
    var external: [NagoyaWave1ExternalTransfer]
}

/// A Tokaido Shinkansen service and the Wave 1 interchanges it calls at.
struct NagoyaWave1ShinkansenService: Hashable, Sendable, Codable {
    var name: String
    var stopsAt: [String]
    var partialStopsAt: [String]
}

/// The Tokaido Shinkansen as Wave 1 sees it: outside the wave, met at two
/// interchanges, leaving the region through two border portals.
struct NagoyaWave1ShinkansenLink: Hashable, Sendable, Codable {
    var system: String
    var inWave1: Bool
    var portals: [String]
    var services: [NagoyaWave1ShinkansenService]
}

/// Something the public sources do not give, left open on purpose.
struct NagoyaWave1TimetablePendingItem: Hashable, Sendable, Codable {
    var scope: String
    var field: String

    init(_ scope: String, _ field: String) {
        self.scope = scope
        self.field = field
    }
}

/// The whole plan, in the JSON's shape (the JSON's notes and derived tables
/// are left out; the tests recompute them).
struct NagoyaWave1Timetable: Hashable, Sendable, Codable {
    var version: Int
    var decision: Int
    var minTurnaroundFloorSeconds: Int
    var lines: [NagoyaWave1LineOperations]
    var meijoLoop: NagoyaWave1LoopOperations
    var airportExpress: NagoyaWave1AirportExpress
    var transfers: [NagoyaWave1HubTransfers]
    var shinkansen: NagoyaWave1ShinkansenLink
    var pendingItems: [NagoyaWave1TimetablePendingItem]
}

/// What ``NagoyaWave1TimetableSpec/problems(in:lines:interchanges:airport:portals:)``
/// finds wrong.
enum NagoyaWave1TimetableProblem: Hashable, Sendable {
    case header(String)
    case lineSet
    case period(String)
    case stop(String)
    case termini(String)
    case patternSet(String)
    case tph(String)
    case oneWay(String)
    case stock(String)
    case turnaround(String)
    case overtake(String)
    case loop(String)
    case loopGuard(String)
    case airport(String)
    case hub(String)
    case transfer(String)
    case portal(String)
    case pending
}

enum NagoyaWave1TimetableSpec {
    static let decision = 1483
    static let minTurnaroundFloorSeconds = 120
    static let minWalkSeconds = 60
    static let headwayToleranceMin = 0.15
    static let shinkansenSystem = "tokaidoshinkansen"
    static let portalIDs = ["portal-tokaido-central", "portal-tokaido-east"]
    static let shinkansenServices = ["のぞみ", "ひかり", "こだま"]
    static let modelKeyPrefix = "nagoya-wave1/"

    // MARK: - Lines

    static let meitetsuTA = NagoyaWave1LineOperations(
        id: "meitetsu:TA", peakTph: 17, peakHeadwayMin: 3.5, offpeakTph: 8, offpeakHeadwayMin: 7.5, lateNightTph: 4, offpeakVerified: true, minTurnaroundSeconds: 300,
        patterns: [
            .init(id: "meitetsu:TA|musky", gameService: "μSKY", stops: ["NH36", "NH34", "NH33", "TA24"], partialStops: ["TA09", "TA22"],
                  peakTph: nil, offpeakTph: 2, lateNightTph: 0, oneWaySeconds: 1680, planningSpeedKmh: nil, series: "2000系 ミュースカイ", cars: 8, modelKey: "nagoya-wave1/meitetsu-2000-musky"),
            .init(id: "meitetsu:TA|ltdexp", gameService: "特急", stops: ["NH36", "NH34", "NH33", "TA09", "TA22", "TA24"], partialStops: ["TA10", "TA12", "TA16", "TA23"],
                  peakTph: nil, offpeakTph: 2, lateNightTph: 0, oneWaySeconds: 2193, planningSpeedKmh: 55, series: "2200系", cars: 8, modelKey: "nagoya-wave1/meitetsu-2200"),
            .init(id: "meitetsu:TA|local", gameService: "普通", stops: ["NH36", "NH34", "NH33", "TA03", "TA07", "TA09", "TA10", "TA12", "TA16", "TA22", "TA23", "TA24"], partialStops: [],
                  peakTph: nil, offpeakTph: 4, lateNightTph: 4, oneWaySeconds: 3015, planningSpeedKmh: 40, series: "3300系等一般車", cars: 6, modelKey: "nagoya-wave1/meitetsu-3300-general"),
        ],
        overtakes: [.init(faster: "meitetsu:TA|musky", slower: "meitetsu:TA|ltdexp"), .init(faster: "meitetsu:TA|musky", slower: "meitetsu:TA|local"), .init(faster: "meitetsu:TA|ltdexp", slower: "meitetsu:TA|local")]
    )

    static let tokaido = NagoyaWave1LineOperations(
        id: "jrcentral:CA", peakTph: 15, peakHeadwayMin: 4.0, offpeakTph: 8, offpeakHeadwayMin: 7.5, lateNightTph: 4, offpeakVerified: true, minTurnaroundSeconds: 300,
        patterns: [
            .init(id: "jrcentral:CA|newrapid", gameService: "新快速", stops: ["CA42", "CA47", "CA52", "CA54", "CA58", "CA60", "CA66", "CA68", "CA72", "CA74"], partialStops: ["CA71"],
                  peakTph: nil, offpeakTph: 4, lateNightTph: 0, oneWaySeconds: 5282, planningSpeedKmh: 70, series: "313系 5000番台", cars: 8, modelKey: "nagoya-wave1/jrc-313-5000"),
            .init(id: "jrcentral:CA|local", gameService: "普通", stops: ["CA42", "CA47", "CA52", "CA54", "CA58", "CA60", "CA61", "CA66", "CA68", "CA71", "CA72", "CA74"], partialStops: [],
                  peakTph: nil, offpeakTph: 4, lateNightTph: 4, oneWaySeconds: 8216, planningSpeedKmh: 45, series: "313系 0番台", cars: 4, modelKey: "nagoya-wave1/jrc-313-0"),
        ],
        overtakes: [.init(faster: "jrcentral:CA|newrapid", slower: "jrcentral:CA|local")]
    )

    static let chuo = NagoyaWave1LineOperations(
        id: "jrcentral:CF", peakTph: 14, peakHeadwayMin: 4.3, offpeakTph: 6, offpeakHeadwayMin: 10.0, lateNightTph: 3, offpeakVerified: true, minTurnaroundSeconds: 240,
        patterns: [
            .init(id: "jrcentral:CF|sectrapid", gameService: "區間快速", stops: ["CF00", "CF01", "CF03", "CF04", "CF06", "CF07", "CF09", "CF12"], partialStops: ["CF02", "CF05", "CF08"],
                  peakTph: nil, offpeakTph: 3, lateNightTph: 0, oneWaySeconds: 2896, planningSpeedKmh: 45, series: "315系 0番台", cars: 8, modelKey: "nagoya-wave1/jrc-315-0"),
            .init(id: "jrcentral:CF|local", gameService: "普通", stops: ["CF00", "CF01", "CF02", "CF03", "CF04", "CF05", "CF06", "CF07", "CF08", "CF09", "CF12"], partialStops: [],
                  peakTph: nil, offpeakTph: 3, lateNightTph: 3, oneWaySeconds: 3430, planningSpeedKmh: 38, series: "315系 0番台", cars: 8, modelKey: "nagoya-wave1/jrc-315-0"),
        ],
        overtakes: [.init(faster: "jrcentral:CF|sectrapid", slower: "jrcentral:CF|local")]
    )

    static let kintetsuNagoya = NagoyaWave1LineOperations(
        id: "kintetsu:E", peakTph: 18, peakHeadwayMin: 3.3, offpeakTph: 8, offpeakHeadwayMin: 7.5, lateNightTph: 4, offpeakVerified: false, minTurnaroundSeconds: 300,
        patterns: [
            .init(id: "kintetsu:E|express", gameService: "急行", stops: ["E01", "E08", "E11", "E13", "E17", "E21", "E31", "E39"], partialStops: ["E24", "E29", "E38"],
                  peakTph: nil, offpeakTph: 3, lateNightTph: 0, oneWaySeconds: 4353, planningSpeedKmh: 55, series: "5200系", cars: 4, modelKey: "nagoya-wave1/kintetsu-5200"),
            .init(id: "kintetsu:E|local", gameService: "普通", stops: ["E01", "E08", "E11", "E13", "E17", "E21", "E24", "E29", "E31", "E38", "E39"], partialStops: [],
                  peakTph: nil, offpeakTph: 5, lateNightTph: 4, oneWaySeconds: 5985, planningSpeedKmh: 40, series: "1000、1010、1201、1230系群、9000系等", cars: 3, modelKey: "nagoya-wave1/kintetsu-1000-group"),
        ],
        overtakes: [.init(faster: "kintetsu:E|express", slower: "kintetsu:E|local")]
    )

    static let higashiyama = NagoyaWave1LineOperations(
        id: "nagoyasubway:H", peakTph: 20, peakHeadwayMin: 3.0, offpeakTph: 10, offpeakHeadwayMin: 6.0, lateNightTph: 5, offpeakVerified: false, minTurnaroundSeconds: 180,
        patterns: [
            .init(id: "nagoyasubway:H|local", gameService: "普通", stops: ["H01", "H03", "H04", "H08", "H09", "H10", "H12", "H13", "H14", "H16", "H17", "H18", "H20", "H22"], partialStops: [],
                  peakTph: 20, offpeakTph: 10, lateNightTph: 5, oneWaySeconds: 2318, planningSpeedKmh: 32, series: "N1000形", cars: 6, modelKey: "nagoya-wave1/nagoya-subway-n1000"),
        ],
        overtakes: []
    )

    static let meijo = NagoyaWave1LineOperations(
        id: "nagoyasubway:M", peakTph: 19, peakHeadwayMin: 3.2, offpeakTph: 6, offpeakHeadwayMin: 10.0, lateNightTph: 3, offpeakVerified: false, minTurnaroundSeconds: 120,
        patterns: [
            .init(id: "nagoyasubway:M|loop", gameService: "普通（雙向環狀）", stops: ["M01", "M03", "M05", "M06", "M07", "M11", "M12", "M13", "M17", "M18", "M20", "M23"], partialStops: [],
                  peakTph: 19, offpeakTph: 6, lateNightTph: 3, oneWaySeconds: 2970, planningSpeedKmh: 32, series: "2000形", cars: 6, modelKey: "nagoya-wave1/nagoya-subway-2000"),
        ],
        overtakes: []
    )

    static let aonami = NagoyaWave1LineOperations(
        id: "aonami:AN", peakTph: 6, peakHeadwayMin: 10.0, offpeakTph: 4, offpeakHeadwayMin: 15.0, lateNightTph: 2, offpeakVerified: true, minTurnaroundSeconds: 180,
        patterns: [
            .init(id: "aonami:AN|local", gameService: "普通", stops: ["AN01", "AN02", "AN04", "AN06", "AN07", "AN08", "AN09", "AN11"], partialStops: [],
                  peakTph: 6, offpeakTph: 4, lateNightTph: 2, oneWaySeconds: 1440, planningSpeedKmh: 38, series: "1000形", cars: 4, modelKey: "nagoya-wave1/aonami-1000"),
        ],
        overtakes: []
    )

    /// The seven lines in the contract's order.
    static let lines = [meitetsuTA, tokaido, chuo, kintetsuNagoya, higashiyama, meijo, aonami]

    // MARK: - Meijo loop, airport, transfers

    static let meijoLoop = NagoyaWave1LoopOperations(
        lineID: "nagoyasubway:M", referenceStation: "M01",
        clockwise: NagoyaWave1WiringSpec.meijo.loopOrder,
        counterClockwise: Array(NagoyaWave1WiringSpec.meijo.loopOrder.reversed()),
        antiSimultaneousGuardSeconds: 60, meikoThroughRunningInWave1: false
    )

    static let airportExpress = NagoyaWave1AirportExpress(
        lineID: "meitetsu:TA", pattern: "meitetsu:TA|musky", origin: "NH36", railStation: "TA24", airportIATA: "NGO",
        strictSubsetOf: ["meitetsu:TA|ltdexp", "meitetsu:TA|local"]
    )

    /// The nine interchanges in the contract's order; a pair on one line
    /// (none) or a hub with one member has no walk.
    static let transfers: [NagoyaWave1HubTransfers] = [
        .init(
            hub: "nagoya",
            pairs: [
                .init("CA68", "CF00", walkSeconds: 120),
                .init("CA68", "H08", walkSeconds: 300),
                .init("CA68", "AN01", walkSeconds: 240),
                .init("CA68", "NH36", walkSeconds: 300),
                .init("CA68", "E01", walkSeconds: 300),
                .init("CF00", "H08", walkSeconds: 300),
                .init("CF00", "AN01", walkSeconds: 240),
                .init("CF00", "NH36", walkSeconds: 300),
                .init("CF00", "E01", walkSeconds: 300),
                .init("H08", "AN01", walkSeconds: 420),
                .init("H08", "NH36", walkSeconds: 300),
                .init("H08", "E01", walkSeconds: 300),
                .init("AN01", "NH36", walkSeconds: 420),
                .init("AN01", "E01", walkSeconds: 420),
                .init("NH36", "E01", walkSeconds: 240),
            ],
            external: [
                .init(member: "CA68", target: "tokaidoshinkansen", walkSeconds: 180, inWave1: false),
                .init(member: "CF00", target: "tokaidoshinkansen", walkSeconds: 180, inWave1: false),
                .init(member: "H08", target: "tokaidoshinkansen", walkSeconds: 360, inWave1: false),
                .init(member: "AN01", target: "tokaidoshinkansen", walkSeconds: 300, inWave1: false),
                .init(member: "NH36", target: "tokaidoshinkansen", walkSeconds: 420, inWave1: false),
                .init(member: "E01", target: "tokaidoshinkansen", walkSeconds: 420, inWave1: false),
            ]
        ),
        .init(
            hub: "kanayama",
            pairs: [
                .init("NH34", "CA66", walkSeconds: 180),
                .init("NH34", "CF01", walkSeconds: 180),
                .init("NH34", "M01", walkSeconds: 240),
                .init("CA66", "CF01", walkSeconds: 120),
                .init("CA66", "M01", walkSeconds: 240),
                .init("CF01", "M01", walkSeconds: 240),
            ],
            external: []
        ),
        .init(
            hub: "sakae",
            pairs: [
                .init("H10", "M05", walkSeconds: 180),
            ],
            external: []
        ),
        .init(
            hub: "ozone",
            pairs: [
                .init("CF04", "M12", walkSeconds: 240),
            ],
            external: []
        ),
        .init(
            hub: "chikusa",
            pairs: [
                .init("CF03", "H12", walkSeconds: 180),
            ],
            external: []
        ),
        .init(
            hub: "motoyama",
            pairs: [
                .init("H16", "M17", walkSeconds: 180),
            ],
            external: []
        ),
        .init(
            hub: "chubu-airport",
            pairs: [],
            external: [
                .init(member: "TA24", target: "airport:NGO", walkSeconds: nil, inWave1: false),
            ]
        ),
        .init(
            hub: "gifu",
            pairs: [],
            external: [
                .init(member: "CA74", target: "outside:meitetsu-gifu", walkSeconds: nil, inWave1: false),
            ]
        ),
        .init(
            hub: "toyohashi",
            pairs: [],
            external: [
                .init(member: "CA42", target: "tokaidoshinkansen", walkSeconds: 180, inWave1: false),
            ]
        ),
    ]

    static let shinkansen = NagoyaWave1ShinkansenLink(
        system: "tokaidoshinkansen", inWave1: false, portals: ["portal-tokaido-central", "portal-tokaido-east"],
        services: [
            .init(name: "のぞみ", stopsAt: ["nagoya"], partialStopsAt: []),
            .init(name: "ひかり", stopsAt: ["nagoya"], partialStopsAt: ["toyohashi"]),
            .init(name: "こだま", stopsAt: ["nagoya", "toyohashi"], partialStopsAt: []),
        ]
    )

    /// The pending ledger, as ``requiredPendingItems(for:)`` derives it.
    static let pendingItems: [NagoyaWave1TimetablePendingItem] = [
        .init("timetable", "departureSecondsByStation"),
        .init("patterns", "oneWaySeconds"),
        .init("transfers", "walkSeconds"),
        .init("meitetsu:TA", "peakTph.split"),
        .init("meitetsu:TA", "lateNightTph"),
        .init("meitetsu:TA", "nightStabling.depot"),
        .init("meitetsu:TA", "modelKeys"),
        .init("meitetsu:TA|musky", "partialStops"),
        .init("meitetsu:TA|ltdexp", "partialStops"),
        .init("meitetsu:TA|musky>meitetsu:TA|ltdexp", "atStations"),
        .init("meitetsu:TA|musky>meitetsu:TA|local", "atStations"),
        .init("meitetsu:TA|ltdexp>meitetsu:TA|local", "atStations"),
        .init("jrcentral:CA", "peakTph.split"),
        .init("jrcentral:CA", "lateNightTph"),
        .init("jrcentral:CA", "nightStabling.depot"),
        .init("jrcentral:CA", "modelKeys"),
        .init("jrcentral:CA|newrapid", "partialStops"),
        .init("jrcentral:CA|newrapid>jrcentral:CA|local", "atStations"),
        .init("jrcentral:CF", "peakTph.split"),
        .init("jrcentral:CF", "lateNightTph"),
        .init("jrcentral:CF", "nightStabling.depot"),
        .init("jrcentral:CF", "modelKeys"),
        .init("jrcentral:CF|sectrapid", "partialStops"),
        .init("jrcentral:CF|sectrapid>jrcentral:CF|local", "atStations"),
        .init("kintetsu:E", "peakTph.split"),
        .init("kintetsu:E", "offpeakTph"),
        .init("kintetsu:E", "lateNightTph"),
        .init("kintetsu:E", "nightStabling.depot"),
        .init("kintetsu:E", "modelKeys"),
        .init("kintetsu:E|express", "partialStops"),
        .init("kintetsu:E|express>kintetsu:E|local", "atStations"),
        .init("nagoyasubway:H", "offpeakTph"),
        .init("nagoyasubway:H", "lateNightTph"),
        .init("nagoyasubway:H", "nightStabling.depot"),
        .init("nagoyasubway:H", "modelKeys"),
        .init("nagoyasubway:M", "offpeakTph"),
        .init("nagoyasubway:M", "lateNightTph"),
        .init("nagoyasubway:M", "nightStabling.depot"),
        .init("nagoyasubway:M", "modelKeys"),
        .init("aonami:AN", "lateNightTph"),
        .init("aonami:AN", "nightStabling.depot"),
        .init("aonami:AN", "modelKeys"),
        .init("meijoLoop", "directionNames"),
        .init("meijoLoop", "counterClockwiseTph"),
        .init("airportExpress", "flightBankWindows"),
        .init("chubu-airport|airport:NGO", "walkSeconds"),
        .init("gifu|outside:meitetsu-gifu", "walkSeconds"),
        .init("shinkansen", "connectionWindows"),
    ]

    static let timetable = NagoyaWave1Timetable(
        version: 1, decision: decision, minTurnaroundFloorSeconds: minTurnaroundFloorSeconds, lines: lines,
        meijoLoop: meijoLoop, airportExpress: airportExpress, transfers: transfers, shinkansen: shinkansen,
        pendingItems: pendingItems
    )

    // MARK: - Arithmetic

    /// `ceil(a / b)` for `a >= 0`, `b > 0`, on whole numbers.
    static func ceilDiv(_ a: Int, _ b: Int) -> Int { (a + b - 1) / b }

    /// `ceil(round(lengthKm × 1000) × 3600 / (planningSpeedKmh × 1000))`.
    static func oneWaySeconds(lengthKm: Double, planningSpeedKmh: Int) -> Int {
        ceilDiv(Int((lengthKm * 1_000).rounded()) * 3_600, planningSpeedKmh * 1_000)
    }

    static func lateNightTph(offpeakTph: Int) -> Int { ceilDiv(offpeakTph, 2) }

    /// `tph` departures in seconds past the hour, the i-th at
    /// `phaseSeconds + i × 3600 / tph` (whole-number division).
    static func evenDepartures(tph: Int, phaseSeconds: Int = 0) -> [Int] {
        guard tph > 0 else { return [] }
        return (0..<tph).map { phaseSeconds + $0 * 3_600 / tph }
    }

    /// How far the counter-clockwise trains are set after the clockwise ones.
    static func loopPhaseSeconds(tph: Int) -> Int { tph > 0 ? 3_600 / (2 * tph) : 0 }

    static func circularGapSeconds(_ a: Int, _ b: Int) -> Int {
        let d = abs(a - b) % 3_600
        return min(d, 3_600 - d)
    }

    // MARK: - Queries

    static func lineOperations(_ id: String, in timetable: NagoyaWave1Timetable = NagoyaWave1TimetableSpec.timetable) -> NagoyaWave1LineOperations? {
        timetable.lines.first { $0.id == id }
    }

    /// The line's patterns, fastest first as listed; empty for a line not in
    /// Wave 1.
    static func servicePatterns(forLineID id: String) -> [NagoyaWave1ServicePattern] {
        lineOperations(id)?.patterns ?? []
    }

    private static func isLoop(_ lineID: String, in timetable: NagoyaWave1Timetable) -> Bool {
        timetable.meijoLoop.lineID == lineID
    }

    private static func roundTrip(_ pattern: NagoyaWave1ServicePattern, turnaround: Int, loop: Bool) -> Int {
        loop ? pattern.oneWaySeconds + turnaround : 2 * (pattern.oneWaySeconds + turnaround)
    }

    private static func consists(roundTripSeconds: Int, tph: Int, loop: Bool) -> Int {
        (loop ? 2 : 1) * ceilDiv(roundTripSeconds * tph, 3_600)
    }

    /// Both ends with their turnarounds; one lap with Kanayama's recovery for
    /// the loop.
    static func roundTripSeconds(pattern: NagoyaWave1ServicePattern, in timetable: NagoyaWave1Timetable = NagoyaWave1TimetableSpec.timetable) -> Int? {
        guard let line = lineOperations(pattern.lineID, in: timetable) else { return nil }
        return roundTrip(pattern, turnaround: line.minTurnaroundSeconds, loop: isLoop(line.id, in: timetable))
    }

    /// `ceil(roundTripSeconds × tph / 3600)`, both directions for the loop;
    /// `nil` where the pattern's trains an hour are pending.
    static func requiredActiveConsists(pattern: NagoyaWave1ServicePattern, period: NagoyaWave1ServicePeriod) -> Int? {
        guard let tph = pattern.tph(period), let trip = roundTripSeconds(pattern: pattern) else { return nil }
        return consists(roundTripSeconds: trip, tph: tph, loop: isLoop(pattern.lineID, in: timetable))
    }

    /// The line's upper bound: its slowest pattern's round trip at the line's
    /// trains an hour.
    static func fleet(lineID: String, period: NagoyaWave1ServicePeriod, in timetable: NagoyaWave1Timetable = NagoyaWave1TimetableSpec.timetable) -> Int? {
        guard let line = lineOperations(lineID, in: timetable), let slowest = line.slowestPattern else { return nil }
        let loop = isLoop(lineID, in: timetable)
        let trip = roundTrip(slowest, turnaround: line.minTurnaroundSeconds, loop: loop)
        return consists(roundTripSeconds: trip, tph: line.tph(period), loop: loop)
    }

    /// Every train out at the peak is stabled overnight.
    static func nightStablingConsists(lineID: String) -> Int? { fleet(lineID: lineID, period: .peak) }

    /// The line's even departures in the period, from its first terminus (the
    /// clockwise ones for the loop).
    static func departureTemplate(lineID: String, period: NagoyaWave1ServicePeriod) -> [Int] {
        guard let line = lineOperations(lineID) else { return [] }
        return evenDepartures(tph: line.tph(period))
    }

    /// The Meijo Line's departures from Kanayama (M01) in the period, in
    /// seconds past the hour (the minute is the value / 60).
    static func loopDispatchSchedule(direction: NagoyaWave1LoopDirection, period: NagoyaWave1ServicePeriod) -> [Int] {
        guard let line = lineOperations(meijoLoop.lineID) else { return [] }
        let tph = line.tph(period)
        return evenDepartures(tph: tph, phaseSeconds: direction == .clockwise ? 0 : loopPhaseSeconds(tph: tph))
    }

    /// The least time between a train each way at Kanayama in the period.
    static func closestLoopDepartureGapSeconds(period: NagoyaWave1ServicePeriod) -> Int {
        let clockwise = loopDispatchSchedule(direction: .clockwise, period: period)
        let counter = loopDispatchSchedule(direction: .counterClockwise, period: period)
        return clockwise.flatMap { a in counter.map { circularGapSeconds(a, $0) } }.min() ?? 3_600
    }

    private static let lineOfStation: [String: String] = Dictionary(
        NagoyaWave1WiringSpec.lines.flatMap { line in line.stations.map { ($0.code, line.id) } },
        uniquingKeysWith: { first, _ in first }
    )

    /// The walk at `hub` from `fromLine`'s platforms to `toLine`'s, the same
    /// both ways; `toLine` (or `fromLine`) may be the Tokaido Shinkansen.
    /// `nil` for the same line, a line not at the hub or a walk still pending.
    static func transferBufferSeconds(atHub hub: String, fromLine: String, toLine: String) -> Int? {
        guard fromLine != toLine,
              let interchange = NagoyaWave1Interchange.wave1.first(where: { $0.id == hub }),
              let walks = transfers.first(where: { $0.hub == hub }) else { return nil }
        let member: (String) -> String? = { line in interchange.members.first { lineOfStation[$0] == line } }
        if fromLine == shinkansenSystem || toLine == shinkansenSystem {
            let other = fromLine == shinkansenSystem ? toLine : fromLine
            guard let code = member(other) else { return nil }
            return walks.external.first { $0.member == code && $0.target == shinkansenSystem }?.walkSeconds
        }
        guard let from = member(fromLine), let to = member(toLine) else { return nil }
        return walks.pairs.first { $0.joins(from, to) }?.walkSeconds
    }

    /// The window to plan a connection in: from the walk to the walk plus
    /// one gap of `toLine`'s trains in the period. `nil` where either end is
    /// missing (the Shinkansen's gap is outside Wave 1).
    static func connectionWindow(
        atHub hub: String, fromLine: String, toLine: String, period: NagoyaWave1ServicePeriod
    ) -> ClosedRange<Int>? {
        guard let walk = transferBufferSeconds(atHub: hub, fromLine: fromLine, toLine: toLine),
              let line = lineOperations(toLine), line.tph(period) > 0 else { return nil }
        return walk...(walk + ceilDiv(3_600, line.tph(period)))
    }

    // MARK: - Pending

    /// The ledger the data implies, in its order.
    static func requiredPendingItems(for timetable: NagoyaWave1Timetable) -> [NagoyaWave1TimetablePendingItem] {
        var items: [NagoyaWave1TimetablePendingItem] = [
            .init("timetable", "departureSecondsByStation"), .init("patterns", "oneWaySeconds"), .init("transfers", "walkSeconds"),
        ]
        for line in timetable.lines {
            if line.patterns.contains(where: { $0.peakTph == nil }) { items.append(.init(line.id, "peakTph.split")) }
            if !line.offpeakVerified { items.append(.init(line.id, "offpeakTph")) }
            items += [.init(line.id, "lateNightTph"), .init(line.id, "nightStabling.depot"), .init(line.id, "modelKeys")]
            for pattern in line.patterns where !pattern.partialStops.isEmpty { items.append(.init(pattern.id, "partialStops")) }
            for overtake in line.overtakes { items.append(.init("\(overtake.faster)>\(overtake.slower)", "atStations")) }
        }
        items += [.init("meijoLoop", "directionNames"), .init("meijoLoop", "counterClockwiseTph"), .init("airportExpress", "flightBankWindows")]
        for hub in timetable.transfers {
            for link in hub.external where link.walkSeconds == nil { items.append(.init("\(hub.hub)|\(link.target)", "walkSeconds")) }
        }
        items.append(.init("shinkansen", "connectionWindows"))
        return items
    }

    // MARK: - Checker

    /// The timetable against decision 1476's wiring spec in this module.
    static func validateAgainstWiringSpec() -> [NagoyaWave1TimetableProblem] { problems(in: timetable) }

    static func problems(
        in timetable: NagoyaWave1Timetable,
        lines wiring: [NagoyaWave1Line] = NagoyaWave1WiringSpec.lines,
        interchanges: [NagoyaWave1Interchange] = NagoyaWave1Interchange.wave1,
        airport: NagoyaWave1Airport = .chubuCentrair,
        portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) -> [NagoyaWave1TimetableProblem] {
        var found: [NagoyaWave1TimetableProblem] = []
        if timetable.version != 1 || timetable.decision != decision { found.append(.header("version")) }
        if timetable.minTurnaroundFloorSeconds != minTurnaroundFloorSeconds { found.append(.header("minTurnaroundFloorSeconds")) }
        if timetable.lines.map(\.id) == wiring.map(\.id) {
            for (operations, line) in zip(timetable.lines, wiring) {
                found += lineProblems(operations, line, timetable: timetable, airport: airport)
            }
            found += loopProblems(timetable, wiring)
            found += airportProblems(timetable, airport)
        } else {
            found.append(.lineSet)
        }
        found += transferProblems(timetable, wiring, interchanges)
        found += shinkansenProblems(timetable, portals)
        if timetable.pendingItems != requiredPendingItems(for: timetable) { found.append(.pending) }
        var unique: [NagoyaWave1TimetableProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    private static func lineProblems(
        _ operations: NagoyaWave1LineOperations, _ line: NagoyaWave1Line, timetable: NagoyaWave1Timetable, airport: NagoyaWave1Airport
    ) -> [NagoyaWave1TimetableProblem] {
        var found: [NagoyaWave1TimetableProblem] = []
        let id = line.id
        let service = line.service

        // Periods: the contract's figures, headways 60 / tph, late night
        // half the off-peak, rounded up.
        if operations.peakTph != service.peakTph || operations.peakHeadwayMin != service.peakHeadwayMin { found.append(.period("\(id)|peak")) }
        if operations.offpeakTph != service.offpeakTph || operations.offpeakHeadwayMin != service.offpeakHeadwayMin {
            found.append(.period("\(id)|offpeak"))
        }
        let headways: [(tph: Int, minutes: Double, name: String)] = [
            (operations.peakTph, operations.peakHeadwayMin, "peak"), (operations.offpeakTph, operations.offpeakHeadwayMin, "offpeak"),
        ]
        for headway in headways where headway.tph <= 0 || abs(60 / Double(headway.tph) - headway.minutes) > headwayToleranceMin {
            found.append(.period("\(id)|\(headway.name)Headway"))
        }
        if operations.offpeakTph <= 0 || operations.lateNightTph != lateNightTph(offpeakTph: operations.offpeakTph) {
            found.append(.period("\(id)|lateNight"))
        }

        // Patterns: one per game service, on the line's own stations, in
        // order, end to end.
        let services = operations.patterns.map(\.gameService)
        if services.sorted() != line.gameServices.sorted() || Set(services).count != services.count { found.append(.patternSet(id)) }
        let ids = operations.patterns.map(\.id)
        if Set(ids).count != ids.count || ids.contains(where: { !$0.hasPrefix("\(id)|") }) { found.append(.patternSet(id)) }
        let codes = line.stations.map(\.code)
        let index = Dictionary(codes.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let onLoop: Bool
        let termini: [String]
        switch line.topology {
        case .linear(let ends):
            onLoop = false
            termini = ends
        case .loop:
            onLoop = true
            termini = []
        }
        for pattern in operations.patterns {
            for code in pattern.stops + pattern.partialStops where index[code] == nil { found.append(.stop("\(pattern.id)|\(code)")) }
            let positions = pattern.stops.compactMap { index[$0] }
            if positions != positions.sorted() || Set(positions).count != positions.count { found.append(.stop("\(pattern.id)|order")) }
            if !Set(pattern.stops).isDisjoint(with: pattern.partialStops) { found.append(.stop("\(pattern.id)|partial")) }
            let endToEnd: Bool
            if onLoop {
                endToEnd = pattern.stops == codes && pattern.partialStops.isEmpty
            } else {
                endToEnd = !pattern.stops.isEmpty && [pattern.stops[0], pattern.stops[pattern.stops.count - 1]] == termini
            }
            if !endToEnd { found.append(.termini(pattern.id)) }
            for period in NagoyaWave1ServicePeriod.allCases where (pattern.tph(period) ?? 0) < 0 { found.append(.tph("\(pattern.id)|\(period.rawValue)")) }
            if let speed = pattern.planningSpeedKmh {
                if speed <= 0 || pattern.oneWaySeconds != oneWaySeconds(lengthKm: line.lengthKm, planningSpeedKmh: speed) {
                    found.append(.oneWay(pattern.id))
                }
            } else if pattern.oneWaySeconds != airport.fastestRailToMeitetsuNagoyaMin * 60 {
                found.append(.oneWay(pattern.id))
            }
            if line.rollingStock.first(where: { $0.series == pattern.series })?.cars.max() != pattern.cars || !pattern.modelKey.hasPrefix(modelKeyPrefix) {
                found.append(.stock(pattern.id))
            }
        }
        for period in NagoyaWave1ServicePeriod.allCases {
            let values = operations.patterns.map { $0.tph(period) }
            if operations.patterns.count == 1 && values != [operations.tph(period)] { found.append(.tph("\(id)|\(period.rawValue)")) }
            if period != .peak && values.contains(where: { $0 == nil }) { found.append(.tph("\(id)|\(period.rawValue)")) }
            let known = values.compactMap { $0 }
            if known.count == values.count && known.reduce(0, +) != operations.tph(period) { found.append(.tph("\(id)|\(period.rawValue)|sum")) }
        }

        // Turnarounds of at least the floor.
        if operations.minTurnaroundSeconds < timetable.minTurnaroundFloorSeconds || operations.minTurnaroundSeconds < minTurnaroundFloorSeconds {
            found.append(.turnaround(id))
        }

        // Overtakes: every station the faster always calls at is one the
        // slower may call at, not the other way round, and it is quicker.
        for overtake in operations.overtakes {
            guard let fast = operations.patterns.first(where: { $0.id == overtake.faster }),
                  let slow = operations.patterns.first(where: { $0.id == overtake.slower }) else {
                found.append(.overtake("\(overtake.faster)>\(overtake.slower)"))
                continue
            }
            if !Set(fast.stops).isStrictSubset(of: slow.served) || fast.oneWaySeconds >= slow.oneWaySeconds {
                found.append(.overtake("\(overtake.faster)>\(overtake.slower)"))
            }
        }
        return found
    }

    private static func loopProblems(_ timetable: NagoyaWave1Timetable, _ wiring: [NagoyaWave1Line]) -> [NagoyaWave1TimetableProblem] {
        let loop = timetable.meijoLoop
        guard let line = wiring.first(where: { $0.id == loop.lineID }), case .loop(_, _, let closesAt) = line.topology,
              let operations = timetable.lines.first(where: { $0.id == loop.lineID }), operations.patterns.count == 1 else {
            return [.loop("line")]
        }
        var found: [NagoyaWave1TimetableProblem] = []
        if loop.clockwise != line.loopOrder { found.append(.loop("clockwise")) }
        if loop.counterClockwise != Array(line.loopOrder.reversed()) { found.append(.loop("counterClockwise")) }
        for direction in NagoyaWave1LoopDirection.allCases {
            let ring = loop.order(direction)
            if ring.first != closesAt || ring.last != closesAt { found.append(.loop("\(direction.rawValue)|closed")) }
        }
        if loop.referenceStation != closesAt { found.append(.loop("referenceStation")) }
        if loop.meikoThroughRunningInWave1 { found.append(.loop("meiko")) }
        let guardSeconds = max(loop.antiSimultaneousGuardSeconds, 60)
        if loop.antiSimultaneousGuardSeconds < 60 { found.append(.loopGuard("guard")) }
        for period in NagoyaWave1ServicePeriod.allCases {
            let tph = operations.tph(period)
            let clockwise = evenDepartures(tph: tph)
            let counter = evenDepartures(tph: tph, phaseSeconds: loopPhaseSeconds(tph: tph))
            let gap = clockwise.flatMap { a in counter.map { circularGapSeconds(a, $0) } }.min() ?? 0
            if gap < guardSeconds { found.append(.loopGuard(period.rawValue)) }
        }
        return found
    }

    private static func airportProblems(_ timetable: NagoyaWave1Timetable, _ airport: NagoyaWave1Airport) -> [NagoyaWave1TimetableProblem] {
        let express = timetable.airportExpress
        guard express.lineID == airport.railLine, express.railStation == airport.railStation, express.airportIATA == airport.iata,
              let line = timetable.lines.first(where: { $0.id == express.lineID }),
              let pattern = line.patterns.first(where: { $0.id == express.pattern }) else {
            return [.airport("line")]
        }
        var found: [NagoyaWave1TimetableProblem] = []
        if pattern.stops.first != express.origin || pattern.stops.last != express.railStation { found.append(.airport("ends")) }
        if pattern.oneWaySeconds != airport.fastestRailToMeitetsuNagoyaMin * 60 { found.append(.airport("oneWay")) }
        let others = line.patterns.map(\.id).filter { $0 != pattern.id }
        if express.strictSubsetOf.sorted() != others.sorted() { found.append(.airport("strictSubsetOf")) }
        for other in line.patterns where other.id != pattern.id && !pattern.served.isStrictSubset(of: other.served) {
            found.append(.airport("subset|\(other.id)"))
        }
        return found
    }

    private static func transferProblems(
        _ timetable: NagoyaWave1Timetable, _ wiring: [NagoyaWave1Line], _ interchanges: [NagoyaWave1Interchange]
    ) -> [NagoyaWave1TimetableProblem] {
        guard timetable.transfers.map(\.hub) == interchanges.map(\.id) else { return [.hub("set")] }
        let lineOf = Dictionary(wiring.flatMap { line in line.stations.map { ($0.code, line.id) } }, uniquingKeysWith: { first, _ in first })
        var found: [NagoyaWave1TimetableProblem] = []
        for (walks, hub) in zip(timetable.transfers, interchanges) {
            var expected: Set<Set<String>> = []
            for (i, a) in hub.members.enumerated() {
                for b in hub.members[(i + 1)...] where lineOf[a] != lineOf[b] { expected.insert([a, b]) }
            }
            var seen: [Set<String>] = []
            for pair in walks.pairs {
                if !hub.members.contains(pair.a) || !hub.members.contains(pair.b) || pair.a == pair.b { found.append(.transfer("\(hub.id)|\(pair.a)-\(pair.b)")) }
                if pair.walkSeconds < minWalkSeconds { found.append(.transfer("\(hub.id)|\(pair.a)-\(pair.b)|walk")) }
                seen.append([pair.a, pair.b])
            }
            if Set(seen) != expected || seen.count != expected.count { found.append(.hub(hub.id)) }
            for link in walks.external {
                if !hub.members.contains(link.member) || link.inWave1 { found.append(.transfer("\(hub.id)|\(link.target)")) }
                if let walk = link.walkSeconds, walk < minWalkSeconds { found.append(.transfer("\(hub.id)|\(link.target)|walk")) }
            }
        }
        return found
    }

    private static func shinkansenProblems(_ timetable: NagoyaWave1Timetable, _ portals: [BorderPortalSpec]) -> [NagoyaWave1TimetableProblem] {
        let link = timetable.shinkansen
        var found: [NagoyaWave1TimetableProblem] = []
        if link.system != shinkansenSystem || link.inWave1 { found.append(.portal("system")) }
        if link.portals.sorted() != portalIDs.sorted() { found.append(.portal("set")) }
        for id in link.portals {
            let portal = BorderPortalCatalog.portal(id: id, in: portals)
            let servesNagoya = portal.map { $0.fromRegion == .jpNagoya || $0.toRegion == .jpNagoya } ?? false
            if !(portal?.systemIDs.contains(shinkansenSystem) ?? false) || !servesNagoya { found.append(.portal(id)) }
        }
        if link.services.map(\.name) != shinkansenServices { found.append(.portal("services")) }
        for service in link.services {
            for hub in service.stopsAt + service.partialStopsAt {
                let walks = timetable.transfers.first { $0.hub == hub }?.external ?? []
                if !walks.contains(where: { $0.target == shinkansenSystem }) { found.append(.portal("\(service.name)|\(hub)")) }
            }
        }
        return found
    }
}
