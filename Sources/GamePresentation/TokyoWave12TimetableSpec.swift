import Foundation
import GameCore

// Decision 1484 (TOKYO-WAVE12-TIMETABLE-OPERATIONS-SPEC): how Tokyo's Wave 1
// and Wave 2 lines of decision 1478 (``TokyoWave12WiringSpec``) run, as
// data: each line's service patterns at the peak, in the standard daytime
// hour and late at night, their headways, turnarounds and the trains each
// needs in service; the Yamanote Line both ways round with its two
// directions staggered; the Keikyu Airport Line's through trains and the
// airport's busy hours; and the Tokaido Shinkansen at Tokyo and Shinagawa,
// its turnaround and the walk to every other line there, joined to
// ``BorderPortalCatalog``'s `portal-tokaido-east`. The JSON twin is
// `tools/tokyo-map/tokyo_wave12_timetable_spec.json`;
// `tools/tokyo-map/tokyo_wave12_timetable_contracts.py` and
// `TokyoWave12TimetableTests` hold the two to each other and to the wiring.
//
// Planning values, not an official timetable: the peak and daytime
// headways are decision 1425's `service`, everything else is the game's own
// planning figure, and every official figure nobody has checked yet (each
// station's seconds, siding tracks, express stop lists) is in
// ``TokyoWave12TimetableSpec/pending``. Data and checks only: nothing here
// runs a train, sells a line, changes a save or GameCore.

// MARK: - Parts of the day

/// The three parts of the day the timetable is written for.
enum TokyoWave12TimetablePeriod: String, Hashable, Sendable, Codable, CaseIterable {
    case peak
    /// The standard daytime hour.
    case offpeak
    case lateNight

    /// The parts of GameCore's day (``ServicePeriod``) it stands for.
    var servicePeriods: [ServicePeriod] {
        switch self {
        case .peak: [.morningPeak, .eveningPeak]
        case .offpeak: [.offPeak]
        case .lateNight: [.lateNight]
        }
    }

    /// The part of the timetable's day a part of GameCore's falls in.
    static func of(_ period: ServicePeriod) -> TokyoWave12TimetablePeriod {
        switch period {
        case .morningPeak, .eveningPeak: .peak
        case .offPeak: .offpeak
        case .lateNight: .lateNight
        }
    }
}

/// A line's headway in each part of the day, in minutes (decision 1425
/// writes them so).
struct TokyoWave12LineHeadways: Hashable, Sendable, Codable {
    var peak: Double
    var offpeak: Double
    var lateNight: Double

    subscript(period: TokyoWave12TimetablePeriod) -> Double {
        switch period {
        case .peak: peak
        case .offpeak: offpeak
        case .lateNight: lateNight
        }
    }
}

/// Whole seconds in each part of the day.
struct TokyoWave12PeriodSeconds: Hashable, Sendable, Codable {
    var peak: Int
    var offpeak: Int
    var lateNight: Int

    subscript(period: TokyoWave12TimetablePeriod) -> Int {
        switch period {
        case .peak: peak
        case .offpeak: offpeak
        case .lateNight: lateNight
        }
    }
}

// MARK: - Service patterns

/// The Yamanote Line's two ways round. The station numbers run
/// counter-clockwise (Tokyo JY01, Kanda JY02, north to Ueno).
enum TokyoWave12LoopDirection: String, Hashable, Sendable, Codable, CaseIterable {
    /// 外回り: Tokyo, Shinagawa, Shibuya, Shinjuku, Ikebukuro, Ueno.
    case clockwise
    /// 内回り: Tokyo, Ueno, Ikebukuro, Shinjuku, Shibuya, Shinagawa.
    case counterClockwise
}

/// What a service pattern is.
enum TokyoWave12PatternKind: String, Hashable, Sendable, Codable, CaseIterable {
    /// Stops at every station of its route.
    case local
    /// Stops at some: both ends and a strict subset between.
    case express
    /// A short line of its own (the Marunouchi Line's Honancho branch),
    /// every station, outside the line's trunk frequency.
    case shuttle
    /// Runs through onto the Airport Line from the main line, stopping at
    /// some stations.
    case airportThrough

    /// Whether it must stop at every station of its route.
    var stopsEverywhere: Bool { self == .local || self == .shuttle }
}

/// Part of a route: the stations of one line of the wiring from `from` to
/// `to`, in the wiring's order.
struct TokyoWave12RouteSegment: Hashable, Sendable, Codable {
    var lineID: String
    var from: String
    var to: String
}

/// A pattern's trains in one part of the day.
struct TokyoWave12PeriodService: Hashable, Sendable, Codable {
    var headwaySeconds: Int
    /// The trains it needs in service at once:
    /// ``TokyoWave12TimetableSpec/requiredActiveConsists(roundTripSeconds:headwaySeconds:turnaroundSeconds:)``.
    var activeConsists: Int
}

/// One service pattern of a line: where it runs, where it stops, and how
/// often.
struct TokyoWave12ServicePattern: Hashable, Sendable, Codable {
    /// `<line>|<pattern>`.
    var id: String
    var lineID: String
    var jaName: String
    var kind: TokyoWave12PatternKind
    /// The Yamanote Line's way round; `nil` on a line with two ends.
    var direction: TokyoWave12LoopDirection?
    /// Whether its trains count toward the line's own headway.
    var trunk: Bool
    /// Its route, one segment a line; empty on the loop, whose route is the
    /// loop's order (``TokyoWave12LoopRule``).
    var segments: [TokyoWave12RouteSegment]
    /// Station codes in the order it calls at them.
    var stops: [String]
    /// Where the line's locals wait for it to pass.
    var overtakeAt: [String]
    /// Minutes from one end to the other; round the whole loop on the
    /// Yamanote Line.
    var planningRunMinutes: Int
    /// The shortest stand at each end before it runs back; `nil` on the
    /// loop, which has no end.
    var minTurnaroundSeconds: Int?
    var peak: TokyoWave12PeriodService?
    var offpeak: TokyoWave12PeriodService?
    var lateNight: TokyoWave12PeriodService?

    /// Its trains in `period`, `nil` when it does not run then.
    func service(in period: TokyoWave12TimetablePeriod) -> TokyoWave12PeriodService? {
        switch period {
        case .peak: peak
        case .offpeak: offpeak
        case .lateNight: lateNight
        }
    }

    /// Minutes a train takes to come back where it started, stands at the
    /// ends left out: there and back, or once round the loop.
    var roundTripMinutes: Int { direction == nil ? 2 * planningRunMinutes : planningRunMinutes }

    /// Its trains an hour in `period` (each way), `0` when it does not run.
    func trainsPerHour(in period: TokyoWave12TimetablePeriod) -> Int {
        guard let headway = service(in: period)?.headwaySeconds, headway > 0 else { return 0 }
        return 3_600 / headway
    }
}

/// One line's timetable.
struct TokyoWave12LineTimetable: Hashable, Sendable, Codable {
    var lineID: String
    /// ``TokyoWave12Topology``'s raw value.
    var topology: String
    /// Decision 1425's peak and daytime headways, and a late-night one.
    var headwayMinutes: TokyoWave12LineHeadways
    var patterns: [TokyoWave12ServicePattern]
}

// MARK: - The Yamanote Line

/// Where the Yamanote Line's trains go into and come out of service.
struct TokyoWave12DepotNode: Hashable, Sendable, Codable {
    var code: String
    var jaName: String
    /// `depot` or `stabling`.
    var role: String
    /// Its siding tracks; `nil` until the Tokyo map pack lays them.
    var sidingTracks: Int?
}

/// The Yamanote Line both ways round.
struct TokyoWave12LoopRule: Hashable, Sendable, Codable {
    var lineID: String
    /// Where both ways are timed from.
    var referenceStation: String
    var circuitMinutes: Int
    var clockwiseJaName: String
    var counterClockwiseJaName: String
    /// From the reference station round to it again.
    var clockwiseOrder: [String]
    var counterClockwiseOrder: [String]
    /// How long after a clockwise train a counter-clockwise one leaves the
    /// reference station: half a headway.
    var counterClockwiseOffsetSeconds: TokyoWave12PeriodSeconds
    var depotNodes: [TokyoWave12DepotNode]

    func order(_ direction: TokyoWave12LoopDirection) -> [String] {
        direction == .clockwise ? clockwiseOrder : counterClockwiseOrder
    }

    func jaName(_ direction: TokyoWave12LoopDirection) -> String {
        direction == .clockwise ? clockwiseJaName : counterClockwiseJaName
    }
}

// MARK: - Haneda

enum TokyoWave12AirportDirection: String, Hashable, Sendable, Codable, CaseIterable {
    case toAirport
    case fromAirport
}

/// A part of the day the airport's trains are busiest one way.
struct TokyoWave12AirportWindow: Hashable, Sendable, Codable {
    var id: String
    var direction: TokyoWave12AirportDirection
    var period: TokyoWave12TimetablePeriod
    /// Minutes after midnight, `fromMinute` included, `toMinute` not.
    var fromMinute: Int
    var toMinute: Int
    /// Trains an hour that must call at Terminal 1 and 2.
    var minTrainsPerHour: Int
}

/// The Airport Line's trains to Haneda.
struct TokyoWave12AirportRule: Hashable, Sendable, Codable {
    var airportKey: String
    var hub: String
    var lineID: String
    /// The main-line station the Airport Line leaves.
    var junction: String
    /// Terminal 3, then Terminal 1 and 2.
    var terminals: [String]
    /// The interchange where the through trains come onto Keikyu.
    var throughFromHub: String
    var throughPatterns: [String]
    var peakWindows: [TokyoWave12AirportWindow]
}

// MARK: - The Tokaido Shinkansen

enum TokyoWave12ShinkansenRole: String, Hashable, Sendable, Codable, CaseIterable {
    /// Trains start and end here.
    case terminal
    /// Trains call and run on.
    case through
}

/// The Shinkansen at one interchange.
struct TokyoWave12ShinkansenHub: Hashable, Sendable, Codable {
    var hub: String
    var jaName: String
    var role: TokyoWave12ShinkansenRole
    /// The shortest stand of a train that runs back from here, cleaning
    /// included.
    var minTurnaroundSeconds: Int
    /// The shortest call of a train running through; `nil` at the terminal.
    var minDwellSeconds: Int?
}

/// The Tokaido Shinkansen inside the Tokyo region and its way west.
struct TokyoWave12ShinkansenLink: Hashable, Sendable, Codable {
    /// The ``BorderPortalSpec/systemIDs`` name.
    var system: String
    /// ``BorderPortalSpec/id``.
    var portal: String
    var region: RegionID
    /// The region a westbound train goes on into.
    var westboundRegion: RegionID
    /// The interchanges a westbound train calls at, in order.
    var westboundCalls: [String]
    var tokyoToShinagawaMinutes: Int
    /// The cleaning turnaround every Shinkansen stand is at least.
    var cleaningTurnaroundSeconds: Int
    var hubs: [TokyoWave12ShinkansenHub]
    /// Seconds between westbound trains through the portal (and eastbound).
    var portalHeadwaySeconds: TokyoWave12PeriodSeconds
}

// MARK: - Transfers and pending

/// The walk between two lines at one interchange, the same both ways.
struct TokyoWave12TransferWalk: Hashable, Sendable, Codable {
    var hub: String
    /// Two line IDs, or the Shinkansen's system name.
    var lines: [String]
    var seconds: Int
}

/// Something the timetable does not settle yet.
struct TokyoWave12TimetablePending: Hashable, Sendable, Codable {
    var scope: String
    var field: String
    var resolveWhen: String
}

/// The whole contract, as the JSON holds it.
struct TokyoWave12TimetableDocument: Hashable, Sendable, Codable {
    var version: Int
    var decision: Int
    var task: String
    var basis: String
    var lines: [TokyoWave12LineTimetable]
    var loop: TokyoWave12LoopRule
    var airport: TokyoWave12AirportRule
    var shinkansen: TokyoWave12ShinkansenLink
    var transfers: [TokyoWave12TransferWalk]
    var pendingItems: [TokyoWave12TimetablePending]
}

// MARK: - The tables

enum TokyoWave12TimetableSpec {
    static let decision = 1484
    static let version = 1
    static let task = "TOKYO-WAVE12-TIMETABLE-OPERATIONS-SPEC"
    static let basis = "規劃值：班距的尖峰與日間沿用決策 1425 的 service，其餘時間與秒數是遊戲的規劃值，官方秒表見 pendingItems"

    /// The shortest turnaround any line's end may have.
    static let minimumTurnaroundSeconds = 120
    static let secondsPerHour = 3_600

    /// The eleven lines in the wiring's order.
    static let lines: [TokyoWave12LineTimetable] = [
        .init(
            lineID: "jreast:JY", topology: "loop",
            headwayMinutes: .init(peak: 2.5, offpeak: 5.0, lateNight: 10.0),
            patterns: [
                .init(
                    id: "jreast:JY|outer", lineID: "jreast:JY", jaName: "山手線外回り", kind: .local, direction: .clockwise,
                    trunk: true, segments: [],
                    stops: [
                        "JY24", "JY23", "JY22", "JY21", "JY20", "JY19", "JY18", "JY17", "JY16", "JY15", "JY14", "JY13", "JY12", "JY11",
                        "JY10", "JY09", "JY08", "JY07", "JY06", "JY05", "JY04", "JY03", "JY02", "JY01", "JY30", "JY29", "JY28", "JY27",
                        "JY26", "JY25",
                    ],
                    overtakeAt: [], planningRunMinutes: 60, minTurnaroundSeconds: nil,
                    peak: .init(headwaySeconds: 150, activeConsists: 24), offpeak: .init(headwaySeconds: 300, activeConsists: 12),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 6)
                ),
                .init(
                    id: "jreast:JY|inner", lineID: "jreast:JY", jaName: "山手線内回り", kind: .local, direction: .counterClockwise,
                    trunk: true, segments: [],
                    stops: [
                        "JY24", "JY25", "JY26", "JY27", "JY28", "JY29", "JY30", "JY01", "JY02", "JY03", "JY04", "JY05", "JY06", "JY07",
                        "JY08", "JY09", "JY10", "JY11", "JY12", "JY13", "JY14", "JY15", "JY16", "JY17", "JY18", "JY19", "JY20", "JY21",
                        "JY22", "JY23",
                    ],
                    overtakeAt: [], planningRunMinutes: 60, minTurnaroundSeconds: nil,
                    peak: .init(headwaySeconds: 150, activeConsists: 24), offpeak: .init(headwaySeconds: 300, activeConsists: 12),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 6)
                ),
            ]
        ),
        .init(
            lineID: "jreast:JK", topology: "linear",
            headwayMinutes: .init(peak: 3.0, offpeak: 5.0, lateNight: 10.0),
            patterns: [
                .init(
                    id: "jreast:JK|local", lineID: "jreast:JK", jaName: "各駅停車", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "jreast:JK", from: "JK01", to: "JK47")],
                    stops: [
                        "JK01", "JK02", "JK03", "JK04", "JK05", "JK06", "JK07", "JK08", "JK09", "JK10", "JK11", "JK12", "JK13", "JK14",
                        "JK15", "JK16", "JK17", "JK18", "JK19", "JK20", "JK21", "JK22", "JK23", "JK24", "JK25", "JK26", "JK27", "JK28",
                        "JK29", "JK30", "JK31", "JK32", "JK33", "JK34", "JK35", "JK36", "JK37", "JK38", "JK39", "JK40", "JK41", "JK42",
                        "JK43", "JK44", "JK45", "JK46", "JK47",
                    ],
                    overtakeAt: [], planningRunMinutes: 112, minTurnaroundSeconds: 300,
                    peak: .init(headwaySeconds: 180, activeConsists: 78), offpeak: .init(headwaySeconds: 300, activeConsists: 47),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 24)
                ),
            ]
        ),
        .init(
            lineID: "jreast:JC", topology: "linear",
            headwayMinutes: .init(peak: 2.5, offpeak: 5.0, lateNight: 10.0),
            patterns: [
                .init(
                    id: "jreast:JC|rapid", lineID: "jreast:JC", jaName: "快速", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "jreast:JC", from: "JC01", to: "JC24")],
                    stops: [
                        "JC01", "JC02", "JC03", "JC04", "JC05", "JC06", "JC07", "JC08", "JC09", "JC10", "JC11", "JC12", "JC13", "JC14",
                        "JC15", "JC16", "JC17", "JC18", "JC19", "JC20", "JC21", "JC22", "JC23", "JC24",
                    ],
                    overtakeAt: [], planningRunMinutes: 70, minTurnaroundSeconds: 300,
                    peak: .init(headwaySeconds: 200, activeConsists: 45), offpeak: .init(headwaySeconds: 600, activeConsists: 15),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 15)
                ),
                .init(
                    id: "jreast:JC|specialRapid", lineID: "jreast:JC", jaName: "中央特快", kind: .express, direction: nil,
                    trunk: true, segments: [.init(lineID: "jreast:JC", from: "JC01", to: "JC24")],
                    stops: ["JC01", "JC02", "JC03", "JC04", "JC05", "JC06", "JC12", "JC16", "JC19", "JC22", "JC23", "JC24"],
                    overtakeAt: [], planningRunMinutes: 58, minTurnaroundSeconds: 300,
                    peak: .init(headwaySeconds: 600, activeConsists: 13), offpeak: .init(headwaySeconds: 600, activeConsists: 13),
                    lateNight: nil
                ),
            ]
        ),
        .init(
            lineID: "jreast:JT", topology: "linear",
            headwayMinutes: .init(peak: 4.0, offpeak: 10.0, lateNight: 15.0),
            patterns: [
                .init(
                    id: "jreast:JT|local", lineID: "jreast:JT", jaName: "普通", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "jreast:JT", from: "JT01", to: "JT05")],
                    stops: ["JT01", "JT02", "JT03", "JT04", "JT05"],
                    overtakeAt: [], planningRunMinutes: 25, minTurnaroundSeconds: 300,
                    peak: .init(headwaySeconds: 240, activeConsists: 15), offpeak: .init(headwaySeconds: 600, activeConsists: 6),
                    lateNight: .init(headwaySeconds: 900, activeConsists: 4)
                ),
            ]
        ),
        .init(
            lineID: "metro:G", topology: "linear",
            headwayMinutes: .init(peak: 2.0, offpeak: 3.0, lateNight: 5.0),
            patterns: [
                .init(
                    id: "metro:G|local", lineID: "metro:G", jaName: "各駅停車", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "metro:G", from: "G01", to: "G19")],
                    stops: [
                        "G01", "G02", "G03", "G04", "G05", "G06", "G07", "G08", "G09", "G10", "G11", "G12", "G13", "G14",
                        "G15", "G16", "G17", "G18", "G19",
                    ],
                    overtakeAt: [], planningRunMinutes: 32, minTurnaroundSeconds: 180,
                    peak: .init(headwaySeconds: 120, activeConsists: 35), offpeak: .init(headwaySeconds: 180, activeConsists: 24),
                    lateNight: .init(headwaySeconds: 300, activeConsists: 14)
                ),
            ]
        ),
        .init(
            lineID: "metro:M", topology: "linear",
            headwayMinutes: .init(peak: 2.0, offpeak: 4.0, lateNight: 6.0),
            patterns: [
                .init(
                    id: "metro:M|local", lineID: "metro:M", jaName: "各駅停車", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "metro:M", from: "M01", to: "M25")],
                    stops: [
                        "M01", "M02", "M03", "M04", "M05", "M06", "M07", "M08", "M09", "M10", "M11", "M12", "M13", "M14",
                        "M15", "M16", "M17", "M18", "M19", "M20", "M21", "M22", "M23", "M24", "M25",
                    ],
                    overtakeAt: [], planningRunMinutes: 47, minTurnaroundSeconds: 180,
                    peak: .init(headwaySeconds: 120, activeConsists: 50), offpeak: .init(headwaySeconds: 240, activeConsists: 25),
                    lateNight: .init(headwaySeconds: 360, activeConsists: 17)
                ),
                .init(
                    id: "metro:M|branchShuttle", lineID: "metro:M", jaName: "方南町支線", kind: .shuttle, direction: nil,
                    trunk: false, segments: [.init(lineID: "metro:M", from: "m03", to: "m06")],
                    stops: ["m03", "m04", "m05", "m06"],
                    overtakeAt: [], planningRunMinutes: 7, minTurnaroundSeconds: 120,
                    peak: .init(headwaySeconds: 240, activeConsists: 5), offpeak: .init(headwaySeconds: 360, activeConsists: 3),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 2)
                ),
            ]
        ),
        .init(
            lineID: "toei:A", topology: "linear",
            headwayMinutes: .init(peak: 3.0, offpeak: 5.0, lateNight: 10.0),
            patterns: [
                .init(
                    id: "toei:A|local", lineID: "toei:A", jaName: "普通", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "toei:A", from: "A01", to: "A20")],
                    stops: [
                        "A01", "A02", "A03", "A04", "A05", "A06", "A07", "A08", "A09", "A10", "A11", "A12", "A13", "A14",
                        "A15", "A16", "A17", "A18", "A19", "A20",
                    ],
                    overtakeAt: [], planningRunMinutes: 36, minTurnaroundSeconds: 240,
                    peak: .init(headwaySeconds: 180, activeConsists: 27), offpeak: .init(headwaySeconds: 300, activeConsists: 16),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 8)
                ),
            ]
        ),
        .init(
            lineID: "keikyu:KK", topology: "linear",
            headwayMinutes: .init(peak: 3.0, offpeak: 5.0, lateNight: 10.0),
            patterns: [
                .init(
                    id: "keikyu:KK|local", lineID: "keikyu:KK", jaName: "普通", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "keikyu:KK", from: "KK01", to: "KK31")],
                    stops: [
                        "KK01", "KK02", "KK03", "KK04", "KK05", "KK06", "KK07", "KK08", "KK09", "KK10", "KK11", "KK18", "KK19", "KK20",
                        "KK21", "KK22", "KK23", "KK24", "KK25", "KK26", "KK27", "KK28", "KK29", "KK30", "KK31",
                    ],
                    overtakeAt: [], planningRunMinutes: 40, minTurnaroundSeconds: 240,
                    peak: .init(headwaySeconds: 360, activeConsists: 15), offpeak: .init(headwaySeconds: 600, activeConsists: 9),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 9)
                ),
                .init(
                    id: "keikyu:KK|kaitoku", lineID: "keikyu:KK", jaName: "快特", kind: .express, direction: nil,
                    trunk: true, segments: [.init(lineID: "keikyu:KK", from: "KK00", to: "KK31")],
                    stops: ["KK00", "KK01", "KK11", "KK20", "KK31"],
                    overtakeAt: ["KK08", "KK11", "KK28"], planningRunMinutes: 20, minTurnaroundSeconds: 240,
                    peak: .init(headwaySeconds: 360, activeConsists: 8), offpeak: .init(headwaySeconds: 600, activeConsists: 5),
                    lateNight: nil
                ),
            ]
        ),
        .init(
            lineID: "keikyu:KK-airport", topology: "linear",
            headwayMinutes: .init(peak: 5.0, offpeak: 10.0, lateNight: 20.0),
            patterns: [
                .init(
                    id: "keikyu:KK-airport|airportRapid", lineID: "keikyu:KK-airport", jaName: "エアポート快特", kind: .airportThrough, direction: nil,
                    trunk: true, segments: [.init(lineID: "keikyu:KK", from: "KK00", to: "KK11"), .init(lineID: "keikyu:KK-airport", from: "KK12", to: "KK17")],
                    stops: ["KK00", "KK01", "KK16", "KK17"],
                    overtakeAt: ["KK08"], planningRunMinutes: 16, minTurnaroundSeconds: 300,
                    peak: .init(headwaySeconds: 600, activeConsists: 5), offpeak: .init(headwaySeconds: 1200, activeConsists: 3),
                    lateNight: nil
                ),
                .init(
                    id: "keikyu:KK-airport|local", lineID: "keikyu:KK-airport", jaName: "普通", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "keikyu:KK", from: "KK11", to: "KK11"), .init(lineID: "keikyu:KK-airport", from: "KK12", to: "KK17")],
                    stops: ["KK11", "KK12", "KK13", "KK14", "KK15", "KK16", "KK17"],
                    overtakeAt: [], planningRunMinutes: 11, minTurnaroundSeconds: 180,
                    peak: .init(headwaySeconds: 600, activeConsists: 3), offpeak: .init(headwaySeconds: 1200, activeConsists: 2),
                    lateNight: .init(headwaySeconds: 1200, activeConsists: 2)
                ),
            ]
        ),
        .init(
            lineID: "jreast:JO", topology: "linear",
            headwayMinutes: .init(peak: 6.0, offpeak: 15.0, lateNight: 20.0),
            patterns: [
                .init(
                    id: "jreast:JO|local", lineID: "jreast:JO", jaName: "普通", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "jreast:JO", from: "JO19", to: "JO09")],
                    stops: ["JO19", "JO18", "JO17", "JO16", "JO15", "JO14", "JO13", "JO12", "JO11", "JO10", "JO09"],
                    overtakeAt: [], planningRunMinutes: 48, minTurnaroundSeconds: 300,
                    peak: .init(headwaySeconds: 360, activeConsists: 18), offpeak: .init(headwaySeconds: 900, activeConsists: 8),
                    lateNight: .init(headwaySeconds: 1200, activeConsists: 6)
                ),
            ]
        ),
        .init(
            lineID: "tokyu:TY", topology: "linear",
            headwayMinutes: .init(peak: 3.0, offpeak: 5.0, lateNight: 10.0),
            patterns: [
                .init(
                    id: "tokyu:TY|local", lineID: "tokyu:TY", jaName: "各駅停車", kind: .local, direction: nil,
                    trunk: true, segments: [.init(lineID: "tokyu:TY", from: "TY01", to: "TY21")],
                    stops: [
                        "TY01", "TY02", "TY03", "TY04", "TY05", "TY06", "TY07", "TY08", "TY09", "TY10", "TY11", "TY12", "TY13", "TY14",
                        "TY15", "TY16", "TY17", "TY18", "TY19", "TY20", "TY21",
                    ],
                    overtakeAt: [], planningRunMinutes: 44, minTurnaroundSeconds: 180,
                    peak: .init(headwaySeconds: 300, activeConsists: 19), offpeak: .init(headwaySeconds: 600, activeConsists: 10),
                    lateNight: .init(headwaySeconds: 600, activeConsists: 10)
                ),
                .init(
                    id: "tokyu:TY|limitedExpress", lineID: "tokyu:TY", jaName: "特急", kind: .express, direction: nil,
                    trunk: true, segments: [.init(lineID: "tokyu:TY", from: "TY01", to: "TY21")],
                    stops: ["TY01", "TY03", "TY07", "TY11", "TY16", "TY21"],
                    overtakeAt: ["TY07", "TY12"], planningRunMinutes: 27, minTurnaroundSeconds: 180,
                    peak: .init(headwaySeconds: 450, activeConsists: 8), offpeak: .init(headwaySeconds: 600, activeConsists: 6),
                    lateNight: nil
                ),
            ]
        ),
    ]

    /// The Yamanote Line both ways round, timed from Osaki, where its depot
    /// is.
    static let loop = TokyoWave12LoopRule(
        lineID: "jreast:JY", referenceStation: "JY24", circuitMinutes: 60,
        clockwiseJaName: "外回り", counterClockwiseJaName: "内回り",
        clockwiseOrder: [
            "JY24", "JY23", "JY22", "JY21", "JY20", "JY19", "JY18", "JY17", "JY16", "JY15", "JY14", "JY13", "JY12", "JY11", "JY10", "JY09",
            "JY08", "JY07", "JY06", "JY05", "JY04", "JY03", "JY02", "JY01", "JY30", "JY29", "JY28", "JY27", "JY26", "JY25", "JY24",
        ],
        counterClockwiseOrder: [
            "JY24", "JY25", "JY26", "JY27", "JY28", "JY29", "JY30", "JY01", "JY02", "JY03", "JY04", "JY05", "JY06", "JY07", "JY08", "JY09",
            "JY10", "JY11", "JY12", "JY13", "JY14", "JY15", "JY16", "JY17", "JY18", "JY19", "JY20", "JY21", "JY22", "JY23", "JY24",
        ],
        counterClockwiseOffsetSeconds: .init(peak: 75, offpeak: 150, lateNight: 300),
        depotNodes: [
            .init(code: "JY24", jaName: "大崎", role: "depot", sidingTracks: nil),
            .init(code: "JY25", jaName: "品川", role: "stabling", sidingTracks: nil),
            .init(code: "JY13", jaName: "池袋", role: "stabling", sidingTracks: nil),
            .init(code: "JY09", jaName: "田端", role: "stabling", sidingTracks: nil),
        ]
    )

    /// Haneda by the Keikyu Airport Line.
    static let airport = TokyoWave12AirportRule(
        airportKey: "hnd", hub: "haneda", lineID: "keikyu:KK-airport", junction: "KK11",
        terminals: ["KK16", "KK17"], throughFromHub: "sengakuji",
        throughPatterns: ["keikyu:KK-airport|airportRapid"],
        peakWindows: [
            .init(id: "morningToAirport", direction: .toAirport, period: .peak, fromMinute: 330, toMinute: 540, minTrainsPerHour: 12),
            .init(id: "eveningFromAirport", direction: .fromAirport, period: .peak, fromMinute: 1080, toMinute: 1320, minTrainsPerHour: 12),
        ]
    )

    /// The Tokaido Shinkansen at Tokyo and Shinagawa.
    static let shinkansen = TokyoWave12ShinkansenLink(
        system: "tokaidoshinkansen", portal: "portal-tokaido-east", region: .jpTokyo, westboundRegion: .jpNagoya,
        westboundCalls: ["tokyo", "shinagawa"], tokyoToShinagawaMinutes: 7, cleaningTurnaroundSeconds: 720,
        hubs: [
            .init(hub: "tokyo", jaName: "東京", role: .terminal, minTurnaroundSeconds: 720, minDwellSeconds: nil),
            .init(hub: "shinagawa", jaName: "品川", role: .through, minTurnaroundSeconds: 720, minDwellSeconds: 60),
        ],
        portalHeadwaySeconds: .init(peak: 300, offpeak: 360, lateNight: 1200)
    )

    /// Walks at Tokyo and Shinagawa, every pair of their lines once.
    static let transfers: [TokyoWave12TransferWalk] = [
        .init(hub: "tokyo", lines: ["jreast:JY", "jreast:JK"], seconds: 60),
        .init(hub: "tokyo", lines: ["jreast:JY", "jreast:JC"], seconds: 180),
        .init(hub: "tokyo", lines: ["jreast:JY", "jreast:JT"], seconds: 120),
        .init(hub: "tokyo", lines: ["jreast:JY", "metro:M"], seconds: 300),
        .init(hub: "tokyo", lines: ["jreast:JY", "jreast:JO"], seconds: 420),
        .init(hub: "tokyo", lines: ["jreast:JY", "tokaidoshinkansen"], seconds: 240),
        .init(hub: "tokyo", lines: ["jreast:JK", "jreast:JC"], seconds: 180),
        .init(hub: "tokyo", lines: ["jreast:JK", "jreast:JT"], seconds: 120),
        .init(hub: "tokyo", lines: ["jreast:JK", "metro:M"], seconds: 300),
        .init(hub: "tokyo", lines: ["jreast:JK", "jreast:JO"], seconds: 420),
        .init(hub: "tokyo", lines: ["jreast:JK", "tokaidoshinkansen"], seconds: 240),
        .init(hub: "tokyo", lines: ["jreast:JC", "jreast:JT"], seconds: 210),
        .init(hub: "tokyo", lines: ["jreast:JC", "metro:M"], seconds: 330),
        .init(hub: "tokyo", lines: ["jreast:JC", "jreast:JO"], seconds: 480),
        .init(hub: "tokyo", lines: ["jreast:JC", "tokaidoshinkansen"], seconds: 300),
        .init(hub: "tokyo", lines: ["jreast:JT", "metro:M"], seconds: 300),
        .init(hub: "tokyo", lines: ["jreast:JT", "jreast:JO"], seconds: 420),
        .init(hub: "tokyo", lines: ["jreast:JT", "tokaidoshinkansen"], seconds: 240),
        .init(hub: "tokyo", lines: ["metro:M", "jreast:JO"], seconds: 420),
        .init(hub: "tokyo", lines: ["metro:M", "tokaidoshinkansen"], seconds: 420),
        .init(hub: "tokyo", lines: ["jreast:JO", "tokaidoshinkansen"], seconds: 540),
        .init(hub: "shinagawa", lines: ["jreast:JY", "jreast:JK"], seconds: 60),
        .init(hub: "shinagawa", lines: ["jreast:JY", "jreast:JT"], seconds: 180),
        .init(hub: "shinagawa", lines: ["jreast:JY", "keikyu:KK"], seconds: 240),
        .init(hub: "shinagawa", lines: ["jreast:JY", "jreast:JO"], seconds: 240),
        .init(hub: "shinagawa", lines: ["jreast:JY", "tokaidoshinkansen"], seconds: 300),
        .init(hub: "shinagawa", lines: ["jreast:JK", "jreast:JT"], seconds: 180),
        .init(hub: "shinagawa", lines: ["jreast:JK", "keikyu:KK"], seconds: 240),
        .init(hub: "shinagawa", lines: ["jreast:JK", "jreast:JO"], seconds: 240),
        .init(hub: "shinagawa", lines: ["jreast:JK", "tokaidoshinkansen"], seconds: 300),
        .init(hub: "shinagawa", lines: ["jreast:JT", "keikyu:KK"], seconds: 240),
        .init(hub: "shinagawa", lines: ["jreast:JT", "jreast:JO"], seconds: 180),
        .init(hub: "shinagawa", lines: ["jreast:JT", "tokaidoshinkansen"], seconds: 240),
        .init(hub: "shinagawa", lines: ["keikyu:KK", "jreast:JO"], seconds: 300),
        .init(hub: "shinagawa", lines: ["keikyu:KK", "tokaidoshinkansen"], seconds: 360),
        .init(hub: "shinagawa", lines: ["jreast:JO", "tokaidoshinkansen"], seconds: 240),
    ]

    /// What the timetable does not settle yet.
    static let pending: [TokyoWave12TimetablePending] = [
        .init(scope: "timetable", field: "officialStationSeconds", resolveWhen: "各線逐站到發秒數取自營運者公開時刻表或 GTFS 後，以實測秒表取代本表的規劃值"),
        .init(scope: "timetable", field: "planningRunMinutes", resolveWhen: "取得官方所要時分後逐班型改寫，並重算在線編成數"),
        .init(scope: "timetable", field: "lateNight", resolveWhen: "深夜班距以各線末班前一小時的官方時刻表核對"),
        .init(scope: "timetable", field: "patternNamesZhEn", resolveWhen: "班型的中文與英文名稱由東京地圖包的站名表一併補上"),
        .init(scope: "jreast:JY", field: "circuitMinutes", resolveWhen: "以官方時刻表核對內外回り一圈所要時分"),
        .init(scope: "jreast:JY", field: "depotTracks", resolveWhen: "大崎、品川、池袋、田端四處出入庫線與留置線股數待東京地圖包鋪軌時定案"),
        .init(scope: "jreast:JK", field: "rapidStops", resolveWhen: "日中快速（田端～浜松町）的停車站以 JR 東日本停車站表核對後另立班型"),
        .init(scope: "jreast:JK", field: "shortTurns", resolveWhen: "南浦和、蒲田等區間折返班次待官方時刻表"),
        .init(scope: "jreast:JC", field: "specialRapidStops", resolveWhen: "中央特快停車站以 JR 東日本停車站表核對；通勤特快等其他種別待補"),
        .init(scope: "jreast:JT", field: "beyondYokohama", resolveWhen: "實際列車續行橫濱以西；在橫濱折返是地圖範圍內的簡化，範圍擴大時改寫"),
        .init(scope: "jreast:JO", field: "sobuThrough", resolveWhen: "實際列車經東京續行總武快速線；在東京折返是地圖範圍內的簡化"),
        .init(scope: "metro:M", field: "branchThrough", resolveWhen: "方南町直通池袋的班次待官方時刻表"),
        .init(scope: "toei:A", field: "throughPatterns", resolveWhen: "淺草線往京成、京急的直通種別與停車站（含淺草線內的エアポート快特）待官方停車站表"),
        .init(scope: "keikyu:KK", field: "expressStops", resolveWhen: "快特、特急、急行停車站以京急停車站表核對"),
        .init(scope: "keikyu:KK", field: "overtakeStations", resolveWhen: "待避站與待避線數以京急配線核對"),
        .init(scope: "keikyu:KK-airport", field: "airportPatterns", resolveWhen: "エアポート急行等其他機場種別待官方停車站表"),
        .init(scope: "airport:HND", field: "peakWindows", resolveWhen: "機場尖峰窗口以羽田航班時刻的出發、到達高峰核對"),
        .init(scope: "airport:HND", field: "tokyoMonorail", resolveWhen: "東京モノレール不在 Wave 1＋2，排進範圍時另立路線與班型"),
        .init(scope: "airport:NRT", field: "scope", resolveWhen: "成田機場在京成押上（keisei:KS45）以遠，不在 Wave 1＋2；排進範圍時另立直通班型"),
        .init(scope: "tokyu:TY", field: "throughRunning", resolveWhen: "實際列車在渋谷直通副都心線、在橫濱直通港未來線；兩端折返是地圖範圍內的簡化"),
        .init(scope: "tokyu:TY", field: "limitedExpressStops", resolveWhen: "特急停車站以東急停車站表核對；急行、通勤特急待補"),
        .init(scope: "shinkansen:tokyo", field: "minTurnaroundSeconds", resolveWhen: "東京站東海道新幹線折返與清掃時間以 JR 東海公開資料核對"),
        .init(scope: "shinkansen:tokyo", field: "platformTracks", resolveWhen: "東海道新幹線使用的月台股數待東京地圖包鋪站時定案"),
        .init(scope: "shinkansen:shinagawa", field: "minTurnaroundSeconds", resolveWhen: "品川站始發、折返的實際運用待官方時刻表"),
        .init(scope: "shinkansen", field: "portalRun", resolveWhen: "新橫濱、小田原、熱海停站與到 portal-tokaido-east 的所要時分待東京地圖包排進新幹線時補"),
        .init(scope: "shinkansen", field: "portalHeadwaySeconds", resolveWhen: "西行每小時班次以官方時刻表核對"),
        .init(scope: "transfers", field: "walkSeconds", resolveWhen: "東京、品川步行秒數以站內圖或實測核對"),
        .init(scope: "transfers", field: "otherHubs", resolveWhen: "新橋、渋谷、新宿、池袋、横浜、四ツ谷、泉岳寺的轉乘步行秒數待補"),
    ]

    /// The whole contract, as the JSON holds it.
    static var document: TokyoWave12TimetableDocument {
        TokyoWave12TimetableDocument(
            version: version, decision: decision, task: task, basis: basis, lines: lines, loop: loop, airport: airport,
            shinkansen: shinkansen, transfers: transfers, pendingItems: pending
        )
    }

    // MARK: Lookups

    /// A line's patterns in the contract's order; empty for a line it does
    /// not have.
    static func servicePatterns(forLineID lineID: String) -> [TokyoWave12ServicePattern] {
        lines.first { $0.lineID == lineID }?.patterns ?? []
    }

    /// The pattern named `id`.
    static func pattern(id: String) -> TokyoWave12ServicePattern? {
        lines.flatMap(\.patterns).first { $0.id == id }
    }

    /// `minutes` as whole seconds, `nil` when it is not a whole number of
    /// seconds above zero and at most a day: 2.5 minutes is 150 seconds,
    /// never 149.999….
    static func wholeSeconds(minutes: Double) -> Int? {
        let seconds = minutes * 60
        guard seconds.isFinite, seconds > 0, seconds <= 86_400, seconds == seconds.rounded() else { return nil }
        return Int(seconds)
    }

    /// The trains a pattern needs in service at once: a round trip of
    /// `roundTripSeconds`, `turnaroundSeconds` at each of its two ends (`0`
    /// on the loop), one train every `headwaySeconds`, rounded up, in whole
    /// numbers only. `nil` for a round trip or headway not above zero or a
    /// turnaround below zero.
    static func requiredActiveConsists(roundTripSeconds: Int, headwaySeconds: Int, turnaroundSeconds: Int) -> Int? {
        guard (1...86_400).contains(roundTripSeconds), (1...86_400).contains(headwaySeconds), (0...86_400).contains(turnaroundSeconds)
        else { return nil }
        let cycle = roundTripSeconds + 2 * turnaroundSeconds
        return (cycle + headwaySeconds - 1) / headwaySeconds
    }

    /// The same, with the round trip in minutes and the headway in minutes
    /// as decision 1425 writes them; `nil` when the headway is not a whole
    /// number of seconds.
    static func requiredActiveConsists(roundTripMinutes: Int, headwayMinutes: Double, minTurnaroundSeconds: Int) -> Int? {
        guard (1...1_440).contains(roundTripMinutes), let headway = wholeSeconds(minutes: headwayMinutes) else { return nil }
        return requiredActiveConsists(roundTripSeconds: roundTripMinutes * 60, headwaySeconds: headway, turnaroundSeconds: minTurnaroundSeconds)
    }

    /// The trains `pattern` needs in service in `period`, `nil` when it does
    /// not run then.
    static func requiredActiveConsists(of pattern: TokyoWave12ServicePattern, in period: TokyoWave12TimetablePeriod) -> Int? {
        guard let service = pattern.service(in: period) else { return nil }
        return requiredActiveConsists(
            roundTripSeconds: pattern.roundTripMinutes * 60, headwaySeconds: service.headwaySeconds,
            turnaroundSeconds: pattern.minTurnaroundSeconds ?? 0
        )
    }

    /// Departures every `headwaySeconds` from `offsetSeconds` on, in seconds
    /// past the hour; empty when the headway is not above zero.
    static func dispatchSchedule(headwaySeconds: Int, offsetSeconds: Int) -> [Int] {
        guard headwaySeconds > 0, (0..<secondsPerHour).contains(offsetSeconds) else { return [] }
        return Array(stride(from: offsetSeconds, to: secondsPerHour, by: headwaySeconds))
    }

    /// The Yamanote Line's departures one way round from the reference
    /// station (Osaki) in an hour of `period`, in seconds past the hour:
    /// clockwise on the headway, counter-clockwise half a headway later, so
    /// the two ways never leave together. Divide by 60 for the minute.
    static func loopDispatchSchedule(direction: TokyoWave12LoopDirection, period: TokyoWave12TimetablePeriod) -> [Int] {
        guard let pattern = lines.first(where: { $0.lineID == loop.lineID })?.patterns.first(where: { $0.direction == direction && $0.trunk }),
              let headway = pattern.service(in: period)?.headwaySeconds
        else { return [] }
        let offset = direction == .clockwise ? 0 : loop.counterClockwiseOffsetSeconds[period]
        return dispatchSchedule(headwaySeconds: headway, offsetSeconds: offset)
    }

    /// The walk between `fromLine` and `toLine` at `hub`, the same either
    /// way; `nil` for one line to itself or a pair the table does not have.
    static func transferWalkSeconds(atHub hub: String, fromLine: String, toLine: String) -> Int? {
        guard fromLine != toLine else { return nil }
        return transfers.first { $0.hub == hub && Set($0.lines) == [fromLine, toLine] }?.seconds
    }

    /// The Shinkansen platforms a hub needs in `period`: a terminal's
    /// turnaround (a through station's call) over the headway, rounded up,
    /// at least one; `nil` for a hub without the Shinkansen.
    static func shinkansenPlatformsNeeded(atHub hub: String, period: TokyoWave12TimetablePeriod) -> Int? {
        guard let station = shinkansen.hubs.first(where: { $0.hub == hub }) else { return nil }
        let headway = shinkansen.portalHeadwaySeconds[period]
        guard headway > 0 else { return nil }
        let occupied = station.role == .terminal ? station.minTurnaroundSeconds : station.minDwellSeconds ?? 0
        return max(1, (occupied + headway - 1) / headway)
    }

    /// The Shinkansen's headways through `portal-tokaido-east` in each part
    /// of GameCore's day, as a region's record keeps them.
    static func tokaidoPortalHeadways() -> [RegionStatisticalSnapshot.PortalHeadway] {
        ServicePeriod.allCases.compactMap { (period: ServicePeriod) -> RegionStatisticalSnapshot.PortalHeadway? in
            let seconds = Int64(shinkansen.portalHeadwaySeconds[TokyoWave12TimetablePeriod.of(period)])
            return RegionStatisticalSnapshot.PortalHeadway(period: period, outboundHeadwaySeconds: seconds, inboundHeadwaySeconds: seconds)
        }
    }

    /// Everything wrong with the tables, against themselves, decision
    /// 1478's wiring (``TokyoWave12WiringSpec``, ``TokyoWave12Interchange``,
    /// ``TokyoWave12ThroughRun``, ``TokyoWave12Haneda``) and
    /// ``BorderPortalCatalog``; empty when nothing is.
    static func validateAgainstWiringSpec() -> [TokyoWave12TimetableProblem] {
        TokyoWave12TimetableChecker().problems()
    }
}

// MARK: - Checker

/// What the checker finds wrong.
enum TokyoWave12TimetableProblem: Hashable, Sendable {
    case header(String)
    /// The lines are not the wiring's, in its order, with its topology.
    case lineMismatch(String)
    /// A headway is not decision 1425's, not whole seconds, or not a
    /// divisor of the hour.
    case headwayMismatch(String)
    case patternBroken(String)
    case routeBroken(String)
    /// The stops are not the route's (a local's), or not a strict subset
    /// with both ends (an express's).
    case stopsNotSubset(String)
    case stopsOutOfOrder(String)
    case turnaroundTooShort(String)
    case consistsMismatch(String)
    /// The trunk patterns' trains an hour are not the line's.
    case frequencyMismatch(String)
    case loopBroken(String)
    case offsetBroken(String)
    case depotBroken(String)
    case airportBroken(String)
    case shinkansenBroken(String)
    case portalBroken(String)
    case transferBroken(String)
    case pendingBroken(String)
}

struct TokyoWave12TimetableChecker: Sendable {
    var document: TokyoWave12TimetableDocument = TokyoWave12TimetableSpec.document
    var wiringLines: [TokyoWave12Line] = TokyoWave12WiringSpec.lines
    var interchanges: [TokyoWave12Interchange] = TokyoWave12Interchange.wave12
    var throughRuns: [TokyoWave12ThroughRun] = TokyoWave12ThroughRun.wave12
    var portals: [BorderPortalSpec] = BorderPortalCatalog.all

    /// Walks are between this and this many seconds.
    static let walkSeconds = 30...900
    /// Late-night headways are at most this many minutes.
    static let longestHeadwayMinutes = 30.0

    /// Everything wrong, each problem once.
    func problems() -> [TokyoWave12TimetableProblem] {
        var found = headerProblems()
        found += lineProblems()
        found += patternProblems()
        found += frequencyProblems()
        found += loopProblems()
        found += airportProblems()
        found += shinkansenProblems()
        found += transferProblems()
        found += pendingProblems()
        var unique: [TokyoWave12TimetableProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    /// The stations `pattern` runs past, in its order: the loop's order on
    /// the Yamanote Line, otherwise its segments one after another, each
    /// in the wiring's order and each after the first starting the spur
    /// that leaves where the one before ends. `nil` when it does not
    /// resolve.
    func route(of pattern: TokyoWave12ServicePattern) -> [String]? {
        if let direction = pattern.direction {
            let order = document.loop.order(direction)
            guard order.count > 1 else { return nil }
            return Array(order.dropLast())
        }
        guard !pattern.segments.isEmpty else { return nil }
        var codes: [String] = []
        var previousEnd: String?
        for segment in pattern.segments {
            guard let line = wiringLines.first(where: { $0.id == segment.lineID }) else { return nil }
            let main = line.stations.map(\.code)
            let list = main.contains(segment.from) && main.contains(segment.to) ? main : line.branch.map(\.code)
            guard let start = list.firstIndex(of: segment.from), let end = list.firstIndex(of: segment.to), start <= end else { return nil }
            if let previousEnd {
                guard line.joins == previousEnd, start == 0 else { return nil }
            }
            codes += list[start...end]
            previousEnd = segment.to
        }
        return codes
    }

    /// The lines with a station at `hub`, in the wiring's order, and the
    /// Shinkansen where it calls.
    func lines(atHub hub: String) -> [String] {
        let members = interchanges.first { $0.id == hub }?.members ?? []
        var ids = wiringLines.filter { line in line.allStations.contains { members.contains($0.code) } }.map(\.id)
        if document.shinkansen.hubs.contains(where: { $0.hub == hub }) { ids.append(document.shinkansen.system) }
        return ids
    }

    private func headerProblems() -> [TokyoWave12TimetableProblem] {
        var found: [TokyoWave12TimetableProblem] = []
        if document.decision != TokyoWave12TimetableSpec.decision { found.append(.header("decision")) }
        if document.version != TokyoWave12TimetableSpec.version { found.append(.header("version")) }
        if document.task != TokyoWave12TimetableSpec.task { found.append(.header("task")) }
        if document.basis.allSatisfy(\.isWhitespace) { found.append(.header("basis")) }
        return found
    }

    /// The wiring's lines in its order, its topology, decision 1425's
    /// headways, and a late-night headway no shorter than the daytime one.
    private func lineProblems() -> [TokyoWave12TimetableProblem] {
        var found: [TokyoWave12TimetableProblem] = []
        if document.lines.map(\.lineID) != wiringLines.map(\.id) { found.append(.lineMismatch("lines")) }
        for line in document.lines {
            guard let wiring = wiringLines.first(where: { $0.id == line.lineID }) else {
                found.append(.lineMismatch(line.lineID))
                continue
            }
            if line.topology != wiring.topology.rawValue { found.append(.lineMismatch("\(line.lineID)|topology")) }
            if line.headwayMinutes.peak != wiring.peakHeadwayMinutes { found.append(.headwayMismatch("\(line.lineID)|peak")) }
            if line.headwayMinutes.offpeak != wiring.offpeakHeadwayMinutes { found.append(.headwayMismatch("\(line.lineID)|offpeak")) }
            let late = line.headwayMinutes.lateNight
            if late < line.headwayMinutes.offpeak || late > Self.longestHeadwayMinutes { found.append(.headwayMismatch("\(line.lineID)|lateNight")) }
            for period in TokyoWave12TimetablePeriod.allCases {
                let seconds = TokyoWave12TimetableSpec.wholeSeconds(minutes: line.headwayMinutes[period])
                if seconds.map({ TokyoWave12TimetableSpec.secondsPerHour % $0 != 0 }) ?? true {
                    found.append(.headwayMismatch("\(line.lineID)|\(period.rawValue)"))
                }
            }
            if line.patterns.isEmpty { found.append(.patternBroken(line.lineID)) }
        }
        return found
    }

    /// Each pattern: its name, route, stops, overtaking stations,
    /// turnaround and trains in service.
    private func patternProblems() -> [TokyoWave12TimetableProblem] {
        var found: [TokyoWave12TimetableProblem] = []
        var ids: Set<String> = []
        for line in document.lines {
            let isLoop = line.topology == TokyoWave12Topology.loop.rawValue
            for pattern in line.patterns {
                let id = pattern.id
                if !ids.insert(id).inserted || pattern.lineID != line.lineID || !id.hasPrefix("\(line.lineID)|") || pattern.jaName.isEmpty {
                    found.append(.patternBroken(id))
                }
                if (pattern.direction != nil) != isLoop || (!pattern.trunk && pattern.kind != .shuttle) || pattern.peak == nil {
                    found.append(.patternBroken(id))
                }
                if pattern.planningRunMinutes <= 0 { found.append(.patternBroken("\(id)|planningRunMinutes")) }
                guard let route = route(of: pattern) else {
                    found.append(.routeBroken(id))
                    continue
                }
                found += stopProblems(of: pattern, on: route)
                if isLoop {
                    if pattern.minTurnaroundSeconds != nil { found.append(.turnaroundTooShort(id)) }
                } else if (pattern.minTurnaroundSeconds ?? 0) < TokyoWave12TimetableSpec.minimumTurnaroundSeconds {
                    found.append(.turnaroundTooShort(id))
                }
                for period in TokyoWave12TimetablePeriod.allCases {
                    guard let service = pattern.service(in: period) else { continue }
                    if service.headwaySeconds <= 0 || TokyoWave12TimetableSpec.secondsPerHour % service.headwaySeconds != 0 {
                        found.append(.headwayMismatch("\(id)|\(period.rawValue)"))
                        continue
                    }
                    if TokyoWave12TimetableSpec.requiredActiveConsists(of: pattern, in: period) != service.activeConsists {
                        found.append(.consistsMismatch("\(id)|\(period.rawValue)"))
                    }
                }
            }
        }
        return found
    }

    /// Stops in the route's order; a local's every station, an express's a
    /// strict subset with both ends; overtaking at stations between the
    /// ends.
    private func stopProblems(of pattern: TokyoWave12ServicePattern, on route: [String]) -> [TokyoWave12TimetableProblem] {
        var found: [TokyoWave12TimetableProblem] = []
        let id = pattern.id
        let positions = pattern.stops.map { route.firstIndex(of: $0) }
        if positions.contains(nil) || pattern.stops.isEmpty { found.append(.stopsNotSubset(id)) }
        let known = positions.compactMap { $0 }
        if zip(known, known.dropFirst()).contains(where: { $0 >= $1 }) { found.append(.stopsOutOfOrder(id)) }
        if pattern.kind.stopsEverywhere {
            if pattern.stops != route { found.append(.stopsNotSubset(id)) }
        } else if pattern.stops.count >= route.count || pattern.stops.first != route.first || pattern.stops.last != route.last {
            found.append(.stopsNotSubset(id))
        }
        let inner = Set(route.dropFirst().dropLast())
        if Set(pattern.overtakeAt).count != pattern.overtakeAt.count || pattern.overtakeAt.contains(where: { !inner.contains($0) }) {
            found.append(.stopsNotSubset("\(id)|overtakeAt"))
        }
        return found
    }

    /// In each part of the day the trunk patterns' trains an hour add up to
    /// the line's (each way round on the loop).
    private func frequencyProblems() -> [TokyoWave12TimetableProblem] {
        var found: [TokyoWave12TimetableProblem] = []
        let hour = TokyoWave12TimetableSpec.secondsPerHour
        for line in document.lines {
            let trunk = line.patterns.filter(\.trunk)
            let streams: [[TokyoWave12ServicePattern]] = line.topology == TokyoWave12Topology.loop.rawValue
                ? TokyoWave12LoopDirection.allCases.map { direction in trunk.filter { $0.direction == direction } }
                : [trunk]
            for period in TokyoWave12TimetablePeriod.allCases {
                guard let headway = TokyoWave12TimetableSpec.wholeSeconds(minutes: line.headwayMinutes[period]), hour % headway == 0 else { continue }
                for stream in streams where stream.reduce(0, { $0 + $1.trainsPerHour(in: period) }) != hour / headway {
                    found.append(.frequencyMismatch("\(line.lineID)|\(period.rawValue)"))
                }
            }
        }
        return found
    }

    /// The loop: the wiring's only loop line, both ways round closed from
    /// the reference station, one trunk pattern each way round the whole
    /// circuit, the two ways half a headway apart, and its depots on it.
    private func loopProblems() -> [TokyoWave12TimetableProblem] {
        let loop = document.loop
        let loopLines = wiringLines.filter { $0.topology == .loop }
        guard loopLines.count == 1, let line = loopLines.first, line.id == loop.lineID else { return [.loopBroken(loop.lineID)] }
        var found: [TokyoWave12TimetableProblem] = []
        let codes = line.stations.map(\.code)
        let backwards = Array(codes.reversed())
        guard let start = codes.firstIndex(of: loop.referenceStation), let back = backwards.firstIndex(of: loop.referenceStation) else {
            return [.loopBroken(loop.referenceStation)]
        }
        let counterClockwise = Array(codes[start...] + codes[..<start]) + [loop.referenceStation]
        let clockwise = Array(backwards[back...] + backwards[..<back]) + [loop.referenceStation]
        if loop.counterClockwiseOrder != counterClockwise { found.append(.loopBroken("counterClockwiseOrder")) }
        if loop.clockwiseOrder != clockwise { found.append(.loopBroken("clockwiseOrder")) }
        if loop.clockwiseJaName != "外回り" || loop.counterClockwiseJaName != "内回り" { found.append(.loopBroken("jaName")) }
        let patterns = document.lines.first { $0.lineID == loop.lineID }?.patterns ?? []
        var services: [TokyoWave12LoopDirection: TokyoWave12ServicePattern] = [:]
        for direction in TokyoWave12LoopDirection.allCases {
            let ways = patterns.filter { $0.direction == direction && $0.trunk }
            guard ways.count == 1, let way = ways.first else {
                found.append(.loopBroken(direction.rawValue))
                continue
            }
            if way.planningRunMinutes != loop.circuitMinutes { found.append(.loopBroken("\(way.id)|circuitMinutes")) }
            services[direction] = way
        }
        if let outer = services[.clockwise], let inner = services[.counterClockwise] {
            for period in TokyoWave12TimetablePeriod.allCases {
                let offset = loop.counterClockwiseOffsetSeconds[period]
                guard let headway = outer.service(in: period)?.headwaySeconds, headway == inner.service(in: period)?.headwaySeconds,
                      headway % 2 == 0, offset == headway / 2
                else {
                    found.append(.offsetBroken(period.rawValue))
                    continue
                }
                let both = Set(TokyoWave12TimetableSpec.dispatchSchedule(headwaySeconds: headway, offsetSeconds: 0))
                    .intersection(TokyoWave12TimetableSpec.dispatchSchedule(headwaySeconds: headway, offsetSeconds: offset))
                if !both.isEmpty { found.append(.offsetBroken(period.rawValue)) }
            }
        }
        var depots: Set<String> = []
        for node in loop.depotNodes {
            let station = line.stations.first { $0.code == node.code }
            if !depots.insert(node.code).inserted || station?.jaName != node.jaName || !["depot", "stabling"].contains(node.role)
                || (node.sidingTracks ?? 1) <= 0 {
                found.append(.depotBroken(node.code))
            }
        }
        if loop.depotNodes.filter({ $0.role == "depot" }).map(\.code) != [loop.referenceStation] { found.append(.depotBroken(loop.referenceStation)) }
        return found
    }

    /// Haneda: decision 1478's airport, line, junction and terminals; the
    /// through patterns coming onto Keikyu at the through-running
    /// interchange and calling at both terminals; and enough trains in the
    /// airport's busy hours.
    private func airportProblems() -> [TokyoWave12TimetableProblem] {
        let airport = document.airport
        guard airport.lineID == TokyoWave12Haneda.line, let line = wiringLines.first(where: { $0.id == airport.lineID }) else {
            return [.airportBroken(airport.lineID)]
        }
        var found: [TokyoWave12TimetableProblem] = []
        if airport.airportKey != TokyoWave12Haneda.airportKey { found.append(.airportBroken("airportKey")) }
        if airport.hub != TokyoWave12Haneda.hub || interchanges.first(where: { $0.id == airport.hub })?.members.contains(TokyoWave12Haneda.terminal1And2) != true {
            found.append(.airportBroken("hub"))
        }
        if airport.junction != line.joins { found.append(.airportBroken("junction")) }
        if airport.terminals != [TokyoWave12Haneda.terminal3, TokyoWave12Haneda.terminal1And2]
            || Array(line.stations.suffix(2).map(\.code)) != airport.terminals {
            found.append(.airportBroken("terminals"))
        }
        let patterns = document.lines.first { $0.lineID == airport.lineID }?.patterns ?? []
        let listed = patterns.filter { $0.kind == .airportThrough }.map(\.id)
        if airport.throughPatterns.isEmpty || airport.throughPatterns != listed { found.append(.airportBroken("throughPatterns")) }
        for id in airport.throughPatterns {
            guard let pattern = patterns.first(where: { $0.id == id }), let route = route(of: pattern) else {
                found.append(.airportBroken(id))
                continue
            }
            let entersAtHub = throughRuns.contains { $0.hub == airport.throughFromHub && $0.node == route.first }
            let callsAtBoth = airport.terminals.allSatisfy { terminal in pattern.stops.contains(terminal) }
            if !entersAtHub || !callsAtBoth || !route.contains(airport.junction) { found.append(.airportBroken(id)) }
        }
        var windows: Set<String> = []
        for window in airport.peakWindows {
            let trains = patterns.filter { $0.stops.contains(TokyoWave12Haneda.terminal1And2) }.reduce(0) { $0 + $1.trainsPerHour(in: window.period) }
            if !windows.insert(window.id).inserted || window.fromMinute < 0 || window.fromMinute >= window.toMinute || window.toMinute > 1_440
                || window.minTrainsPerHour <= 0 || trains < window.minTrainsPerHour {
                found.append(.airportBroken(window.id))
            }
        }
        if !Set(TokyoWave12AirportDirection.allCases).isSubset(of: airport.peakWindows.map(\.direction)) { found.append(.airportBroken("peakWindows")) }
        return found
    }

    /// The Shinkansen: its portal in ``BorderPortalCatalog`` joining Tokyo
    /// to the region west, its system through it, the terminal then the
    /// through stations, every stand at least the cleaning turnaround.
    private func shinkansenProblems() -> [TokyoWave12TimetableProblem] {
        let link = document.shinkansen
        var found: [TokyoWave12TimetableProblem] = []
        if let portal = portals.first(where: { $0.id == link.portal }) {
            if !portal.connects(link.region, link.westboundRegion) || !portal.systemIDs.contains(link.system) || link.region != .jpTokyo {
                found.append(.portalBroken(link.portal))
            }
        } else {
            found.append(.portalBroken(link.portal))
        }
        if link.westboundCalls != link.hubs.map(\.hub) || link.westboundCalls.isEmpty { found.append(.shinkansenBroken("westboundCalls")) }
        if link.cleaningTurnaroundSeconds < TokyoWave12TimetableSpec.minimumTurnaroundSeconds || link.tokyoToShinagawaMinutes <= 0 {
            found.append(.shinkansenBroken("cleaningTurnaroundSeconds"))
        }
        for (index, station) in link.hubs.enumerated() {
            let role: TokyoWave12ShinkansenRole = index == 0 ? .terminal : .through
            let dwellRight = role == .terminal ? station.minDwellSeconds == nil : (station.minDwellSeconds ?? 0) > 0
            if station.role != role || !dwellRight || station.minTurnaroundSeconds < link.cleaningTurnaroundSeconds
                || interchanges.first(where: { $0.id == station.hub })?.jaName != station.jaName {
                found.append(.shinkansenBroken(station.hub))
            }
        }
        let headways = link.portalHeadwaySeconds
        let ordered = headways.peak <= headways.offpeak && headways.offpeak <= headways.lateNight
        if !ordered || TokyoWave12TimetablePeriod.allCases.contains(where: { headways[$0] <= 0 || TokyoWave12TimetableSpec.secondsPerHour % headways[$0] != 0 }) {
            found.append(.shinkansenBroken("portalHeadwaySeconds"))
        }
        return found
    }

    /// Walks: two different lines of the hub, each pair once, between 30
    /// and 900 seconds, and every pair at each Shinkansen hub.
    private func transferProblems() -> [TokyoWave12TimetableProblem] {
        var found: [TokyoWave12TimetableProblem] = []
        var pairs: Set<String> = []
        for walk in document.transfers {
            let name = "\(walk.hub)|\(walk.lines.joined(separator: "~"))"
            guard walk.lines.count == 2, walk.lines[0] != walk.lines[1] else {
                found.append(.transferBroken(name))
                continue
            }
            let here = lines(atHub: walk.hub)
            if !pairs.insert("\(walk.hub)|\(walk.lines.sorted().joined(separator: "~"))").inserted
                || !Self.walkSeconds.contains(walk.seconds) || walk.lines.contains(where: { !here.contains($0) }) {
                found.append(.transferBroken(name))
            }
        }
        for station in document.shinkansen.hubs {
            let here = lines(atHub: station.hub)
            for (index, a) in here.enumerated() {
                for b in here[(index + 1)...] where !pairs.contains("\(station.hub)|\([a, b].sorted().joined(separator: "~"))") {
                    found.append(.transferBroken("\(station.hub)|\(a)~\(b)"))
                }
            }
        }
        return found
    }

    /// Pending: each scope and field once, nothing blank, and the items
    /// the tables still owe: the official seconds, the depot tracks while
    /// any is unknown, and the other interchanges' walks while they have
    /// none.
    private func pendingProblems() -> [TokyoWave12TimetableProblem] {
        var found: [TokyoWave12TimetableProblem] = []
        var fields: Set<String> = []
        for item in document.pendingItems {
            let key = "\(item.scope)|\(item.field)"
            if !fields.insert(key).inserted || [item.scope, item.field, item.resolveWhen].contains(where: { $0.allSatisfy(\.isWhitespace) }) {
                found.append(.pendingBroken(key))
            }
        }
        var owed = ["timetable|officialStationSeconds", "shinkansen|portalRun"]
        if document.loop.depotNodes.contains(where: { $0.sidingTracks == nil }) { owed.append("\(document.loop.lineID)|depotTracks") }
        let walked = Set(document.transfers.map(\.hub))
        if interchanges.contains(where: { lines(atHub: $0.id).count > 1 && !walked.contains($0.id) }) { owed.append("transfers|otherHubs") }
        for key in owed where !fields.contains(key) { found.append(.pendingBroken(key)) }
        return found
    }
}
