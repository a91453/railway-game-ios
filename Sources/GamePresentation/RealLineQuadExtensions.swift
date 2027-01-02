import GameCore

// QUAD-TRACK-PHASE2B-E1-W1-SWIFT (decision 1382): the candidate ends of
// the four-track JR Kyoto and Kobe Lines as values the four-track engine
// can read. Decision 1358 tabled the core, Kyoto to Kobe (33 stations);
// decision 1370 added the candidate east end, Kusatsu to Yamashina (E1),
// and west end, Hyogo to Nishi-Akashi (W1), and the rule for the map's
// west edge. This file is those two tables as one corridor of 51 stations
// and 50 sections, with two checks:
//
// - ``QuadExtensionBoundaryGuard``: the shipped map ends at 135.00° E, and
//   the line's last two stations lie beyond it. A stretch that reaches
//   them asks for the extended map and is refused on the shipped one;
//   nothing is moved, squeezed or snapped to the edge.
// - ``QuadExtensionRolloutValidator``: E1 and W1 may open one after the
//   other. Where an end joins the core (Kyoto, Kobe) the four main tracks,
//   their arrangement and their order across the way must carry on
//   unchanged.
//
// The tables hold only what the two contracts hold. The ends have no
// surveyed coordinates, distances, platform numbers or speed limits, so
// none are written here: a position reaches the guard as a survey sample
// (``QuadExtensionSurvey``), and a field still to be surveyed is `nil`.
//
// Nothing here is reached by a line sold: the corridor is test data
// (``QuadExtensionCorridor/onSale`` is `false`). The line decision 2549 sells
// on four tracks is Kyoto to Kobe's alone.
//
// Neither reference lays four tracks: native.

/// One of a four-track line's four main tracks, by its key in the station
/// tables. Down runs toward the larger station code (Kyoto to Kobe), which
/// is up the way as the laying counts it.
enum QuadMainTrack: String, Hashable, Sendable, CaseIterable {
    case expressDown = "ED"
    case localDown = "LD"
    case localUp = "LU"
    case expressUp = "EU"

    /// Its lane and way as the laying knows them.
    var track: QuadTrackLaying.Track {
        switch self {
        case .expressDown: return QuadTrackLaying.Track(lane: .express, up: true)
        case .localDown: return QuadTrackLaying.Track(lane: .local, up: true)
        case .localUp: return QuadTrackLaying.Track(lane: .local, up: false)
        case .expressUp: return QuadTrackLaying.Track(lane: .express, up: false)
        }
    }

    init?(_ track: QuadTrackLaying.Track) {
        guard let match = QuadMainTrack.allCases.first(where: { $0.track == track }) else { return nil }
        self = match
    }

    /// The four in the order `order` stands them across the way.
    static func slots(of order: QuadTrackOrder) -> [QuadMainTrack] {
        order.slots.compactMap { QuadMainTrack($0) }
    }
}

/// A pair of main tracks a station's platforms serve: the express pair
/// (列車線) or the local pair (電車線).
enum QuadExtensionPair: String, Hashable, Sendable, CaseIterable {
    case express = "E"
    case local = "L"

    var lane: RunLane { self == .express ? .express : .local }
}

/// A daytime service that calls at a station.
enum QuadExtensionService: String, Hashable, Sendable, CaseIterable {
    case specialRapid = "S"
    case rapid = "R"
    case local = "P"
}

/// Where a station's platforms stand, by its code in the tables.
enum QuadExtensionForm: String, Hashable, Sendable, CaseIterable {
    /// One island between the two local tracks.
    case singleIsland = "Q-I"
    /// Two islands.
    case twinIslands = "Q-II"
    /// The station's own layout, set station by station.
    case perStation = "Q-X"

    /// The standard cross-section it is laid on; `nil` for a station's own
    /// layout.
    var section: QuadSection? {
        switch self {
        case .singleIsland: return .singleIsland
        case .twinIslands: return .twinIslands
        case .perStation: return nil
        }
    }
}

/// Which part of the corridor a station or a section belongs to. A section
/// that joins an end to the core belongs to the end.
enum QuadExtensionPart: String, Hashable, Sendable, CaseIterable {
    /// E1: Kusatsu to Yamashina, and on to Kyoto.
    case east
    /// Kyoto to Kobe (decision 1358).
    case core
    /// W1: Hyogo to Nishi-Akashi, and back to Kobe.
    case west
}

/// How far a row can be trusted.
enum QuadExtensionEvidence: String, Hashable, Sendable {
    /// A row of the core table.
    case coreTable = "core"
    /// A candidate row: station order checked, nothing surveyed.
    case workingHypothesis = "working_hypothesis"
}

/// A main track's survey at an arrangement exchange; `nil` until surveyed.
struct QuadTrackSurvey: Hashable, Sendable {
    var electrification: String?
    var bridgeTunnel: String?
}

/// Where a line's four tracks change from one arrangement to the other
/// (by direction east of Hyogo, by line west of it): one pair passes over
/// the other, so the two never share a node and no train turns from one
/// to the other there.
struct QuadArrangementExchange: Hashable, Sendable {
    var from: TrackArrangement
    var to: TrackArrangement
    var gradeSeparated: Bool
    var sharedNode: Bool
    /// Whether the crossing is taken to stand at the station's middle. It
    /// is not: its place is surveyed.
    var useStationCenter: Bool
    var separateDepotAndBranch: Bool
    /// Ways a train may turn where the pairs cross. None.
    var crossingExits: [String]
    // Still to be surveyed.
    var overTracks: [QuadMainTrack]?
    var underTracks: [QuadMainTrack]?
    var startChainageM: Double?
    var transitionLengthM: Double?
    var changeoverChainageDownM: Double?
    var changeoverChainageUpM: Double?
    var trackSurvey: [QuadMainTrack: QuadTrackSurvey]

    /// Whether every field a laying needs has been surveyed.
    var surveyed: Bool {
        overTracks != nil && underTracks != nil && startChainageM != nil && transitionLengthM != nil
            && changeoverChainageDownM != nil && changeoverChainageUpM != nil
            && QuadMainTrack.allCases.allSatisfy { trackSurvey[$0]?.electrification != nil && trackSurvey[$0]?.bridgeTunnel != nil }
    }
}

/// What a candidate station must keep apart or leave open.
enum QuadExtensionConstraint: Hashable, Sendable {
    /// Lines that come in on tracks of their own (Kusatsu).
    case separateEntries([String], turnback: Bool)
    /// The express tracks have no platform in use (Seta).
    case expressFacesClosed
    /// A branch that joins no main track (Zeze).
    case isolatedBranch
    /// Ways kept apart, never joined because they run close (Yamashina).
    case separatePaths([String], inferByProximity: Bool)
    /// The arrangement changes here (Hyogo).
    case arrangementExchange(QuadArrangementExchange)
    /// A freight branch with no passenger platform (Takatori).
    case separateFreightBranch(freightPassengerFaces: Bool)
    /// Trains of one pair turn back here (Suma); where, `nil` until
    /// surveyed.
    case shortTurn(pair: QuadExtensionPair, occupiesExpressMain: Bool, turnbackLocation: String?)
    /// Each pair on a way of its own (Shioya).
    case independentPairAlignments
    /// Passengers change here (Akashi), not assumed across one platform.
    case transfer(assumeSameDirectionIsland: Bool)
    /// The line's west end (Nishi-Akashi). It has no border portal of its
    /// own (`portalID` is `nil`): the one nearby is the Sanyo Shinkansen's.
    case terminus(arrivalMainTracks: Int, separateRoutes: [String], shinkansenShared: Bool, portalID: String?)
}

/// A station of the corridor.
struct QuadExtensionStation: Hashable, Sendable {
    /// Its station code, the one key that holds across layouts.
    var code: String
    var ja: String
    /// Its name as the map pack writes it.
    var zh: String
    var part: QuadExtensionPart
    var form: QuadExtensionForm
    /// Whether its express tracks have platforms.
    var expressPlatforms: ExpressPlatformUse
    var calls: [QuadExtensionService]
    /// Its tracks, by key: the four main tracks and any loop, stopping
    /// branch or turnback of its own.
    var trackKeys: [String]
    /// Whether the lanes may change tracks here.
    var changeover: Bool
    var constraints: [QuadExtensionConstraint]
    var evidence: QuadExtensionEvidence

    /// The number of its code (24 for `JR-A24`).
    var number: Int? {
        code.hasPrefix(QuadExtensionCorridor.codePrefix) ? Int(code.dropFirst(QuadExtensionCorridor.codePrefix.count)) : nil
    }

    /// Its main tracks.
    var mains: [QuadMainTrack] { QuadMainTrack.allCases.filter { trackKeys.contains($0.rawValue) } }

    /// The pairs whose trains stop here by day.
    var stopPairs: [QuadExtensionPair] { expressPlatforms == .open ? [.express, .local] : [.local] }

    /// The tracks each of its islands stands between where its tracks are
    /// shared out as `arrangement`; `nil` where the tables do not fix it
    /// (a station's own layout, or two islands on a line by line, where a
    /// change across one platform the same way is not assumed).
    func islands(in arrangement: TrackArrangement) -> [[QuadMainTrack]]? {
        switch (form, arrangement) {
        case (.singleIsland, _): return [[.localDown, .localUp]]
        case (.twinIslands, .directional): return [[.expressDown, .localDown], [.localUp, .expressUp]]
        case (.twinIslands, .byLine), (.perStation, _): return nil
        }
    }
}

/// The fastest each pair runs on a section, in km/h.
struct QuadExtensionSpeed: Hashable, Sendable {
    var expressKmh: Int
    var localKmh: Int
}

/// The line between two neighbouring stations.
struct QuadExtensionSection: Hashable, Sendable {
    /// Its two stations' codes, toward the larger code.
    var from: String
    var to: String
    var part: QuadExtensionPart
    var arrangement: TrackArrangement
    /// How many main tracks it has.
    var mainTracks: Int
    /// Its main tracks across the way; `nil` where the order still awaits
    /// a survey (west of the exchange, which pair stands on which side).
    var slotOrder: [QuadMainTrack]?
    /// `nil` where no limit has been surveyed.
    var speed: QuadExtensionSpeed?
    var evidence: QuadExtensionEvidence
}

/// One layout of the line: the old double track, the four-track core, or
/// the whole four-track line. All three are the one line a company buys
/// once.
struct QuadExtensionLayout: Hashable, Sendable {
    var layoutVersion: String
    var mapRevision: String
    var onSale: Bool

    static let legacy = QuadExtensionLayout(layoutVersion: "double-33", mapRevision: "kansai-2026-12-base", onSale: true)
    static let core = QuadExtensionLayout(layoutVersion: "quad-core-33-v1", mapRevision: "kansai-2026-12-base", onSale: false)
    static let full = QuadExtensionLayout(layoutVersion: "quad-51-candidate", mapRevision: "kansai-west-candidate", onSale: false)
}

/// The whole corridor, east to west.
struct QuadExtensionCorridor: Hashable, Sendable {
    static let codePrefix = "JR-A"

    /// The line, as it is sold.
    var line: String
    var region: String
    var stations: [QuadExtensionStation]
    var sections: [QuadExtensionSection]
    /// The stations where an end joins the core: trains run through on all
    /// four tracks, none made to turn back.
    var throughAt: [String]
    var testDataOnly: Bool
    var onSale: Bool

    func index(of code: String) -> Int? { stations.firstIndex { $0.code == code } }

    func station(_ code: String) -> QuadExtensionStation? { stations.first { $0.code == code } }

    func stations(of part: QuadExtensionPart) -> [QuadExtensionStation] { stations.filter { $0.part == part } }

    func sections(of part: QuadExtensionPart) -> [QuadExtensionSection] { sections.filter { $0.part == part } }

    /// How its tracks are shared out at a station: as on the section
    /// beyond it, or the one before at the last station.
    func arrangement(at code: String) -> TrackArrangement? {
        (sections.first { $0.from == code } ?? sections.first { $0.to == code })?.arrangement
    }

    /// The same parts only: the stations and sections `rollout` opens.
    func opening(_ rollout: QuadExtensionRollout) -> QuadExtensionCorridor {
        var opened = self
        opened.stations = stations.filter { rollout.parts.contains($0.part) }
        opened.sections = sections.filter { rollout.parts.contains($0.part) }
        return opened
    }

    /// A station's place among the stops of what `rollout` opens. Only the
    /// code holds across layouts: Kyoto is stop 0 of the core and stop 7
    /// of the whole line.
    func stopIndex(of code: String, opening rollout: QuadExtensionRollout) -> Int? {
        opening(rollout).index(of: code)
    }
}

extension QuadExtensionCorridor {
    /// JR West's A line, Kusatsu to Nishi-Akashi: 51 stations, 50 sections.
    static let jrwestA = QuadExtensionCorridor(
        line: "jrwest:A", region: "jp-kansai", stations: jrwestAStations, sections: sections(between: jrwestAStations),
        throughAt: ["JR-A31", "JR-A63"], testDataOnly: true, onSale: false
    )

    /// The core's first and last station numbers.
    private static let coreNumbers = 31...63
    /// The station the arrangement changes at.
    private static let exchangeNumber = 64
    private static let mainKeys = QuadMainTrack.allCases.map(\.rawValue)
    private static let srp: [QuadExtensionService] = [.specialRapid, .rapid, .local]
    private static let rp: [QuadExtensionService] = [.rapid, .local]
    private static let p: [QuadExtensionService] = [.local]

    /// A candidate station of an end. One whose express tracks have
    /// platforms is also where the special rapid calls.
    private static func candidate(
        _ number: Int, _ ja: String, zh: String? = nil, _ form: QuadExtensionForm, express: Bool = false, rapid: Bool = false,
        _ constraints: [QuadExtensionConstraint] = []
    ) -> QuadExtensionStation {
        let calls: [QuadExtensionService] = (express ? [.specialRapid] : []) + (rapid ? [.rapid] : []) + [.local]
        return QuadExtensionStation(
            code: "\(codePrefix)\(number)", ja: ja, zh: zh ?? ja, part: number < coreNumbers.lowerBound ? .east : .west, form: form,
            expressPlatforms: express ? .open : .closed, calls: calls, trackKeys: mainKeys, changeover: false, constraints: constraints,
            evidence: .workingHypothesis
        )
    }

    /// A station of the core table.
    private static func core(
        _ number: Int, _ ja: String, zh: String? = nil, _ form: QuadExtensionForm, _ calls: [QuadExtensionService],
        express: ExpressPlatformUse = .closed, keys: [String]? = nil, changeover: Bool = false
    ) -> QuadExtensionStation {
        QuadExtensionStation(
            code: "\(codePrefix)\(number)", ja: ja, zh: zh ?? ja, part: .core, form: form, expressPlatforms: express, calls: calls,
            trackKeys: keys ?? mainKeys, changeover: changeover, constraints: [], evidence: .coreTable
        )
    }

    private static let hyogoExchange = QuadArrangementExchange(
        from: .directional, to: .byLine, gradeSeparated: true, sharedNode: false, useStationCenter: false, separateDepotAndBranch: true,
        crossingExits: [], overTracks: nil, underTracks: nil, startChainageM: nil, transitionLengthM: nil, changeoverChainageDownM: nil,
        changeoverChainageUpM: nil,
        trackSurvey: [
            .expressDown: QuadTrackSurvey(electrification: nil, bridgeTunnel: nil),
            .localDown: QuadTrackSurvey(electrification: nil, bridgeTunnel: nil),
            .localUp: QuadTrackSurvey(electrification: nil, bridgeTunnel: nil),
            .expressUp: QuadTrackSurvey(electrification: nil, bridgeTunnel: nil),
        ]
    )

    private static let jrwestAStations: [QuadExtensionStation] = eastStations + coreStations + westStations

    private static let eastStations: [QuadExtensionStation] = [
        candidate(24, "草津", .perStation, express: true, [.separateEntries(["eastMain", "kusatsuBranch"], turnback: true)]),
        candidate(25, "南草津", .twinIslands, express: true),
        candidate(26, "瀬田", zh: "瀨田", .twinIslands, [.expressFacesClosed]),
        candidate(27, "石山", .twinIslands, express: true),
        candidate(28, "膳所", .twinIslands, [.isolatedBranch]),
        candidate(29, "大津", .twinIslands, express: true),
        candidate(
            30, "山科", .perStation, express: true,
            [.separatePaths(["main", "koseiBranch", "tunnelApproaches", "shinkansen"], inferByProximity: false)]
        ),
    ]

    private static let coreStations: [QuadExtensionStation] = [
        core(31, "京都", .perStation, srp, express: .open),
        core(32, "西大路", .twinIslands, rp),
        core(33, "桂川", .singleIsland, rp),
        core(34, "向日町", .twinIslands, rp),
        core(35, "長岡京", .twinIslands, rp),
        core(36, "山崎", .twinIslands, rp),
        core(37, "島本", .singleIsland, rp),
        core(38, "高槻", .perStation, srp, express: .open, keys: ["ED", "LD_LOOP", "LD", "LU", "LU_LOOP", "EU"], changeover: true),
        core(39, "摂津富田", zh: "攝津富田", .twinIslands, p),
        core(40, "JR総持寺", zh: "JR總持寺", .singleIsland, p),
        core(41, "茨木", .twinIslands, rp, express: .peakOnly),
        core(42, "千里丘", .twinIslands, p),
        core(43, "岸辺", zh: "岸邊", .twinIslands, p),
        core(44, "吹田", .twinIslands, p),
        core(45, "東淀川", .twinIslands, p),
        core(46, "新大阪", .perStation, srp, express: .open),
        core(47, "大阪", .perStation, srp, express: .open),
        core(48, "塚本", .twinIslands, p),
        core(49, "尼崎", .perStation, srp, express: .open),
        core(50, "立花", .twinIslands, p),
        core(51, "甲子園口", .perStation, p, keys: ["ED", "LD", "TURNBACK_U", "LU", "EU"]),
        core(52, "西宮", .twinIslands, rp, express: .peakOnly),
        core(53, "さくら夙川", zh: "櫻夙川", .singleIsland, p),
        core(54, "芦屋", zh: "蘆屋", .perStation, srp, express: .open, keys: ["ED", "ED_STOP", "LD", "LU", "EU_STOP", "EU"], changeover: true),
        core(55, "甲南山手", .singleIsland, p),
        core(56, "摂津本山", zh: "攝津本山", .twinIslands, p),
        core(57, "住吉", .twinIslands, rp),
        core(58, "六甲道", .twinIslands, rp, express: .peakOnly),
        core(59, "摩耶", .singleIsland, p),
        core(60, "灘", .twinIslands, p),
        core(61, "三ノ宮", zh: "三之宮", .twinIslands, srp, express: .open),
        core(62, "元町", .twinIslands, rp),
        core(63, "神戸", zh: "神戶", .perStation, srp, express: .open, keys: ["ED", "LD", "LU", "EU", "EU_LOOP"]),
    ]

    private static let westStations: [QuadExtensionStation] = [
        candidate(64, "兵庫", .perStation, rapid: true, [.arrangementExchange(hyogoExchange)]),
        candidate(65, "新長田", .singleIsland),
        candidate(66, "鷹取", .singleIsland, [.separateFreightBranch(freightPassengerFaces: false)]),
        candidate(67, "須磨海浜公園", zh: "須磨海濱公園", .singleIsland),
        candidate(68, "須磨", .perStation, rapid: true, [.shortTurn(pair: .local, occupiesExpressMain: false, turnbackLocation: nil)]),
        candidate(69, "塩屋", zh: "鹽屋", .singleIsland, [.independentPairAlignments]),
        candidate(70, "垂水", .singleIsland, rapid: true),
        candidate(71, "舞子", .singleIsland, rapid: true),
        candidate(72, "朝霧", .singleIsland),
        candidate(73, "明石", .twinIslands, express: true, rapid: true, [.transfer(assumeSameDirectionIsland: false)]),
        candidate(
            74, "西明石", .perStation, express: true, rapid: true,
            [
                .terminus(
                    arrivalMainTracks: 4, separateRoutes: ["westContinuation", "depot", "positioning", "turnback"], shinkansenShared: false,
                    portalID: nil
                ),
            ]
        ),
    ]

    /// The section between each two neighbours of `stations`. The core's
    /// run by direction with the express pair outside, at the core table's
    /// limits; an end's section carries the four main tracks on in the
    /// same order as far as the exchange, and by line beyond it, where the
    /// order across the way awaits a survey. No end has a surveyed limit.
    private static func sections(between stations: [QuadExtensionStation]) -> [QuadExtensionSection] {
        let outer = QuadMainTrack.slots(of: .directional(.outer))
        return zip(stations, stations.dropFirst()).map { from, to in
            let part: QuadExtensionPart = from.part == .core && to.part == .core ? .core : from.part == .east ? .east : .west
            let byLine = (from.number ?? 0) >= exchangeNumber
            return QuadExtensionSection(
                from: from.code, to: to.code, part: part, arrangement: byLine ? .byLine : .directional, mainTracks: QuadMainTrack.allCases.count,
                slotOrder: byLine ? nil : outer, speed: part == .core ? QuadExtensionSpeed(expressKmh: 130, localKmh: 120) : nil,
                evidence: part == .core ? .coreTable : .workingHypothesis
            )
        }
    }
}

// MARK: - The map's west edge

/// A map's edges, in degrees.
struct QuadExtensionMapExtent: Hashable, Sendable {
    var north: Double
    var south: Double
    var west: Double
    var east: Double

    /// The shipped Kansai map.
    static let legacy = QuadExtensionMapExtent(north: 35.80, south: 34.15, west: 135.00, east: 136.46)

    var isValid: Bool { [north, south, west, east].allSatisfy(\.isFinite) && west < east && south < north }

    /// Whether `point` lies within it; a point on an edge does.
    func contains(_ point: QuadExtensionSurvey.Point) -> Bool {
        west <= point.longitude && point.longitude <= east && south <= point.latitude && point.latitude <= north
    }
}

/// What the map contract of decision 1370 fixes.
enum QuadExtensionMapContract {
    /// What must be surveyed and found within the new map before the west
    /// end is laid: the last two stations, each main track, and every
    /// limit of the works and of a train standing at them.
    static let requiredEnvelopes = ["JR-A73", "JR-A74", "ED", "LD", "LU", "EU", "throat", "trainTail", "roadbed", "turnback", "depot"]
    /// The stations among them.
    static let westEdgeStations = requiredEnvelopes.filter { $0.hasPrefix(QuadExtensionCorridor.codePrefix) }
    /// The map packs the whole line stands on.
    static let requiredPacks = ["kansai", "kansai-shiga", "kansai-kyoto", "kansai-hyogo"]
    /// The new west edge: not yet surveyed.
    static let newWest: Double? = nil
    /// Only a new game takes the extended map: a game begun on the shipped
    /// one keeps its map, its anchor and what it can buy.
    static let newGamesOnly = true
    /// The edge is set west of the westmost outline by at least this many
    /// terrain samples and a construction margin, then out to a whole map
    /// tile.
    static let minTerrainSamples = 1
    static let constructionBufferRequired = true
    /// The border portal kept for the Sanyo Shinkansen alone, and that
    /// line.
    static let reservedPortal = "portal-sanyo-kansai"
    static let reservedPortalSystem = "sanyoshinkansen"
    static let reservedPortalLine = "SYK"
}

/// A map as installed: its revision, its edges and the packs it has.
struct QuadExtensionMapPack: Hashable, Sendable {
    var revision: String
    var extent: QuadExtensionMapExtent
    var folders: Set<String>

    /// The shipped map with every pack the line stands on.
    static let legacy = QuadExtensionMapPack(
        revision: QuadExtensionLayout.legacy.mapRevision, extent: .legacy, folders: Set(QuadExtensionMapContract.requiredPacks)
    )

    /// Whether it reaches west of the shipped map's edge.
    var reachesWestOfLegacy: Bool { extent.west < QuadExtensionMapExtent.legacy.west }
}

/// Surveyed points, by what they outline: a station's code, a main
/// track's key, or one of ``QuadExtensionMapContract/requiredEnvelopes``.
struct QuadExtensionSurvey: Hashable, Sendable {
    struct Point: Hashable, Sendable {
        var longitude: Double
        var latitude: Double
    }

    var samples: [String: [Point]]
}

/// Keeps a stretch that needs the extended map off the shipped one
/// (decision 1382). It answers with a verdict for any station codes and
/// any numbers: it never traps, and never moves a point to fit.
enum QuadExtensionBoundaryGuard {
    enum PackRequirement: Hashable, Sendable {
        /// Stands on the shipped map.
        case legacyPack
        /// Lies, or may lie, west of 135.00° E.
        case requiresExtendedPack
    }

    enum Refusal: Hashable, Sendable {
        case unknownStation(String)
        case invalidExtent
        /// Packs the line stands on that are not installed.
        case missingPacks([String])
        /// These stations need the extended map.
        case requiresExtendedPack(stations: [String])
        /// Nothing surveyed for this outline.
        case missingEnvelope(String)
        /// A point of this outline is not a number.
        case invalidSample(String)
        /// A point of this outline lies beyond the map.
        case outsideExtent(String)
    }

    enum Verdict: Hashable, Sendable {
        case allowed
        case refused([Refusal])

        var isAllowed: Bool { self == .allowed }
    }

    /// What map the station `code` needs. The stations the contract names
    /// at the west edge need the extended one whatever is surveyed, as do
    /// any whose surveyed points pass west of the shipped edge.
    static func requirement(of code: String, survey: QuadExtensionSurvey? = nil) -> PackRequirement {
        if QuadExtensionMapContract.westEdgeStations.contains(code) { return .requiresExtendedPack }
        let west = QuadExtensionMapExtent.legacy.west
        if let points = survey?.samples[code], points.contains(where: { !($0.longitude >= west) }) { return .requiresExtendedPack }
        return .legacyPack
    }

    /// What map a section needs: the extended one when either of its
    /// stations does. `nil` for an index the corridor has no section at.
    static func requirement(
        ofSection index: Int, in corridor: QuadExtensionCorridor = .jrwestA, survey: QuadExtensionSurvey? = nil
    ) -> PackRequirement? {
        guard corridor.sections.indices.contains(index) else { return nil }
        let section = corridor.sections[index]
        let extended = [section.from, section.to].contains { requirement(of: $0, survey: survey) == .requiresExtendedPack }
        return extended ? .requiresExtendedPack : .legacyPack
    }

    /// The stations of `corridor` that need the extended map.
    static func stationsRequiringExtendedPack(in corridor: QuadExtensionCorridor = .jrwestA, survey: QuadExtensionSurvey? = nil) -> [String] {
        corridor.stations.map(\.code).filter { requirement(of: $0, survey: survey) == .requiresExtendedPack }
    }

    /// The sections of `corridor` that need it, by index.
    static func sectionsRequiringExtendedPack(in corridor: QuadExtensionCorridor = .jrwestA, survey: QuadExtensionSurvey? = nil) -> [Int] {
        corridor.sections.indices.filter { requirement(ofSection: $0, in: corridor, survey: survey) == .requiresExtendedPack }
    }

    /// Whether the stretch between the stations `from` and `to` (either
    /// way round) may be laid on `pack`.
    ///
    /// On a map that ends at the shipped west edge, a stretch with a
    /// station that needs the extended map is refused whole; one without
    /// is allowed, its own stations' surveyed points (if any) within the
    /// map. On a map that reaches further west, a stretch to the west end
    /// is allowed only with every outline of
    /// ``QuadExtensionMapContract/requiredEnvelopes`` surveyed and every
    /// surveyed point within the map.
    static func verdict(
        laying from: String, to: String, of corridor: QuadExtensionCorridor = .jrwestA, on pack: QuadExtensionMapPack,
        survey: QuadExtensionSurvey? = nil
    ) -> Verdict {
        guard let first = corridor.index(of: from) else { return .refused([.unknownStation(from)]) }
        guard let last = corridor.index(of: to) else { return .refused([.unknownStation(to)]) }
        guard pack.extent.isValid else { return .refused([.invalidExtent]) }
        var refusals: [Refusal] = []
        let missing = QuadExtensionMapContract.requiredPacks.filter { !pack.folders.contains($0) }
        if !missing.isEmpty { refusals.append(.missingPacks(missing)) }

        let span = corridor.stations[min(first, last)...max(first, last)].map(\.code)
        let flagged = span.filter { requirement(of: $0, survey: survey) == .requiresExtendedPack }
        if !flagged.isEmpty, !pack.reachesWestOfLegacy {
            refusals.append(.requiresExtendedPack(stations: flagged))
            return .refused(refusals)
        }
        let samples = survey?.samples ?? [:]
        let toWestEnd = span.contains { QuadExtensionMapContract.westEdgeStations.contains($0) }
        if toWestEnd {
            for key in QuadExtensionMapContract.requiredEnvelopes where samples[key]?.isEmpty ?? true {
                refusals.append(.missingEnvelope(key))
            }
        }
        // To the west end every outline counts; short of it, the
        // stretch's own stations'.
        for key in samples.keys.sorted() where toWestEnd || span.contains(key) {
            let points = samples[key] ?? []
            if points.contains(where: { !$0.longitude.isFinite || !$0.latitude.isFinite }) {
                refusals.append(.invalidSample(key))
            } else if points.contains(where: { !pack.extent.contains($0) }) {
                refusals.append(.outsideExtent(key))
            }
        }
        return refusals.isEmpty ? .allowed : .refused(refusals)
    }
}

// MARK: - Opening the ends in stages

/// Which parts of the corridor are open.
struct QuadExtensionRollout: Hashable, Sendable {
    var parts: Set<QuadExtensionPart>

    /// Kyoto to Kobe.
    static let core = QuadExtensionRollout(parts: [.core])
    /// E1: Kusatsu to Kobe.
    static let e1 = QuadExtensionRollout(parts: [.east, .core])
    /// W1: Kyoto to Nishi-Akashi.
    static let w1 = QuadExtensionRollout(parts: [.core, .west])
    /// Kusatsu to Nishi-Akashi.
    static let full = QuadExtensionRollout(parts: Set(QuadExtensionPart.allCases))
}

/// Checks that the ends join the core with no break (decision 1382): the
/// stations in code order, a section between each two, and at every
/// station the same number of main tracks, the same arrangement and the
/// same order across the way on both sides. The one change of arrangement
/// allowed is a declared exchange where one pair passes over the other;
/// at a seam (Kyoto, Kobe) not even that.
enum QuadExtensionRolloutValidator {
    enum Issue: Hashable, Sendable {
        /// An end opened without the core it joins.
        case withoutCore
        /// A station twice, or not one code after the station before.
        case stationOrder(String)
        /// No section joins these two neighbours, or a section joins
        /// stations that are not neighbours.
        case brokenSection(from: String, to: String)
        /// An end joins the core at a station the corridor does not name
        /// as a seam.
        case undeclaredSeam(String)
        /// A station without one of the four main tracks.
        case missingMain(String, QuadMainTrack)
        /// The number of main tracks changes at a station.
        case trackCount(at: String, before: Int, after: Int)
        /// The arrangement changes with no declared exchange.
        case arrangementBreak(at: String)
        /// The tracks' order across the way changes, or is not known at a
        /// seam.
        case slotOrderBreak(at: String)
    }

    /// What must still be surveyed or decided before what a rollout opens
    /// could be sold. A rollout with no ``Issue`` is not thereby ready.
    enum Pending: Hashable, Sendable {
        /// The corridor is test data, not on sale.
        case offSale
        /// The part's stations and sections are a working hypothesis.
        case hypothesis(QuadExtensionPart)
        /// An arrangement exchange not yet surveyed, by its station.
        case exchangeSurvey(String)
        /// A station whose turnback has no surveyed place.
        case turnbackSurvey(String)
        /// A section whose order across the way is not known.
        case slotOrder(from: String, to: String)
        /// A part with no surveyed speed limits.
        case speedLimits(QuadExtensionPart)
        /// The map's new west edge.
        case westEdge
    }

    /// The seams `rollout` crosses: the core's first station when the
    /// east end is open, its last when the west end is.
    static func seams(opening rollout: QuadExtensionRollout, of corridor: QuadExtensionCorridor = .jrwestA) -> [String] {
        let core = corridor.stations(of: .core)
        var codes: [String] = []
        if rollout.parts.contains(.east), let first = core.first { codes.append(first.code) }
        if rollout.parts.contains(.west), let last = core.last { codes.append(last.code) }
        return codes
    }

    /// What is wrong with the tracks at the station `code` of `corridor`;
    /// empty when they carry on unbroken. A `seam` allows no exchange and
    /// needs a section and a known order on both sides.
    static func continuityIssues(at code: String, of corridor: QuadExtensionCorridor = .jrwestA, seam: Bool = false) -> [Issue] {
        guard let station = corridor.station(code) else { return [.stationOrder(code)] }
        var issues = QuadMainTrack.allCases.filter { !station.mains.contains($0) }.map { Issue.missingMain(code, $0) }
        let before = corridor.sections.first { $0.to == code }
        let after = corridor.sections.first { $0.from == code }
        guard let before, let after else {
            // An end of the line: nothing to carry on. A seam needs both.
            if seam {
                let index = corridor.index(of: code) ?? 0
                let previous = index > 0 ? corridor.stations[index - 1].code : code
                let next = index + 1 < corridor.stations.count ? corridor.stations[index + 1].code : code
                issues.append(before == nil ? .brokenSection(from: previous, to: code) : .brokenSection(from: code, to: next))
            }
            return issues
        }
        if before.mainTracks != after.mainTracks {
            issues.append(.trackCount(at: code, before: before.mainTracks, after: after.mainTracks))
        }
        if before.arrangement != after.arrangement {
            let declared = station.constraints.contains { constraint in
                guard case .arrangementExchange(let exchange) = constraint else { return false }
                return exchange.from == before.arrangement && exchange.to == after.arrangement && exchange.gradeSeparated && !exchange.sharedNode
            }
            if seam || !declared { issues.append(.arrangementBreak(at: code)) }
        } else if before.slotOrder != after.slotOrder || (seam && before.slotOrder == nil) {
            issues.append(.slotOrderBreak(at: code))
        }
        return issues
    }

    /// What is wrong with opening `rollout` of `corridor`; empty when the
    /// parts it opens are one unbroken four-track line.
    static func issues(opening rollout: QuadExtensionRollout, of corridor: QuadExtensionCorridor = .jrwestA) -> [Issue] {
        guard rollout.parts.contains(.core) else { return [.withoutCore] }
        let opened = corridor.opening(rollout)
        let stations = opened.stations, sections = opened.sections
        var issues: [Issue] = []

        var seen: Set<String> = []
        for (index, station) in stations.enumerated() {
            var follows = true
            if index > 0 {
                if let previous = stations[index - 1].number, let number = station.number { follows = number == previous + 1 } else { follows = false }
            }
            if !seen.insert(station.code).inserted || !follows { issues.append(.stationOrder(station.code)) }
        }
        for (index, pair) in zip(stations, stations.dropFirst()).enumerated() {
            let section = sections.indices.contains(index) ? sections[index] : nil
            if section?.from != pair.0.code || section?.to != pair.1.code { issues.append(.brokenSection(from: pair.0.code, to: pair.1.code)) }
        }
        for extra in sections.dropFirst(max(0, stations.count - 1)) { issues.append(.brokenSection(from: extra.from, to: extra.to)) }

        let joints = seams(opening: rollout, of: corridor)
        for code in joints where !corridor.throughAt.contains(code) { issues.append(.undeclaredSeam(code)) }
        for station in stations {
            for issue in continuityIssues(at: station.code, of: opened, seam: joints.contains(station.code)) where !issues.contains(issue) {
                issues.append(issue)
            }
        }
        return issues
    }

    /// What the parts `rollout` opens still await.
    static func pending(opening rollout: QuadExtensionRollout, of corridor: QuadExtensionCorridor = .jrwestA) -> [Pending] {
        let opened = corridor.opening(rollout)
        var items: [Pending] = corridor.onSale && !corridor.testDataOnly ? [] : [.offSale]
        for part in QuadExtensionPart.allCases where rollout.parts.contains(part) {
            let rows = opened.stations(of: part).map(\.evidence) + opened.sections(of: part).map(\.evidence)
            if rows.contains(.workingHypothesis) { items.append(.hypothesis(part)) }
            if opened.sections(of: part).contains(where: { $0.speed == nil }) { items.append(.speedLimits(part)) }
        }
        for station in opened.stations {
            for constraint in station.constraints {
                switch constraint {
                case .arrangementExchange(let exchange) where !exchange.surveyed: items.append(.exchangeSurvey(station.code))
                case .shortTurn(_, _, turnbackLocation: nil): items.append(.turnbackSurvey(station.code))
                default: break
                }
            }
        }
        for section in opened.sections where section.slotOrder == nil { items.append(.slotOrder(from: section.from, to: section.to)) }
        let reachesWestEdge = opened.stations.contains { QuadExtensionMapContract.westEdgeStations.contains($0.code) }
        if reachesWestEdge, QuadExtensionMapContract.newWest == nil { items.append(.westEdge) }
        return items
    }
}
