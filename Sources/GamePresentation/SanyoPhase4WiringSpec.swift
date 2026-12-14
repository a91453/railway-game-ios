// Decision 1481 (SANYO-PHASE4-WIRING-SPEC): the Swift side of the Sanyo
// map's Phase 4 contract, `tools/sanyo-map/sanyo_phase4_spec.json`, row for
// row.
//
// With it: the Sanyo Shinkansen's twelve stations from Shin-Kobe to
// Shin-Iwakuni, each with its platforms, passing tracks and who stops there
// (``SanyoPhase4Station``, ``SanyoPhase4Layout``), the Okayama and
// Hiroshima depots of the Hakata General Depot (``SanyoPhase4Depot``), the
// six standard daytime stopping patterns of an hour (data, not code:
// ``SanyoPhase4StoppingPattern``), the eleven conventional, tram and
// guideway lines round Okayama and Hiroshima with the five kinds of track
// and power they run on and which of them may share track
// (``SanyoPhase4RegionalLine``, ``SanyoPhase4TractionClass``), the dates the
// 2026 map is pinned to (``SanyoPhase4Milestone``), the PLATEAU tiles to
// fetch (``SanyoPhase4MeshCell``) and what is still to be settled
// (``SanyoPhase4PendingItem``). ``SanyoPhase4WiringChecker`` holds them to
// each other.
//
// Data and checks only: nothing here lays track, sells a line, adds a map
// pack, changes a save, GameCore, ``TrackGauge/ofRealLine(_:)`` or
// ``RealTrackLevel/declared``. The line runs on past both ends of the
// Sanyo map: Shin-Kobe is east of `portal-sanyo-kansai` and on Kansai's
// map, Shin-Iwakuni west of `portal-kanmon` and on Kyushu's
// (``BorderPortalCatalog/japan``). `SanyoPhase4WiringTests` holds these
// tables to the JSON, and `tools/sanyo-map/sanyo_phase4_contracts.py`
// holds the JSON to these tables.

import Foundation
import GameCore

/// How likely a station name is to be misread by a voice: high where a
/// voice is known to read it wrong, medium where it may, low otherwise.
enum SanyoPhase4TTSRisk: String, Hashable, Sendable, CaseIterable {
    case high
    case medium
    case low
}

/// The language a voice override is for.
enum SanyoPhase4VoiceLanguage: String, Hashable, Sendable, CaseIterable {
    case ja
    case zh
}

// MARK: - Stations

/// How a station's platforms stand.
enum SanyoPhase4PlatformForm: String, Hashable, Sendable, CaseIterable {
    /// Two side platforms (相対式).
    case opposed
    /// Island platforms (島式).
    case island
    /// One island and one side platform.
    case islandAndOpposed
}

/// Whether a station has through tracks a train that does not stop takes.
enum SanyoPhase4Passing: String, Hashable, Sendable, CaseIterable {
    /// None: every train stops (`"none"` in the JSON).
    case absent = "none"
    case present
    /// Not settled from the public sources; waits for an aerial photograph
    /// or the operator's track plan.
    case uncertain
}

/// A numbered platform track and what it is used for.
struct SanyoPhase4TrackNumber: Hashable, Sendable {
    var number: Int
    var role: String

    init(_ number: Int, _ role: String) {
        self.number = number
        self.role = role
    }
}

/// A Shinkansen station's track layout.
struct SanyoPhase4Layout: Hashable, Sendable {
    var form: SanyoPhase4PlatformForm
    /// Platform faces (面).
    var platforms: Int
    /// Tracks beside a platform (線).
    var platformTracks: Int
    var passing: SanyoPhase4Passing
    /// Through tracks; `nil` while ``passing`` is uncertain.
    var passingTracks: Int?
    /// Platform and through tracks; `nil` while ``passing`` is uncertain.
    var totalTracks: Int?
    /// Whether every train stops: the contract's word, checked against the
    /// stopping patterns.
    var allTrainsStop: Bool
    var trackNumbers: [SanyoPhase4TrackNumber] = []
    var platformLengthM: Int? = nil
    var maxCars: Int? = nil
    /// Room kept for a bigger station, platforms then tracks.
    var reservedPlatforms: Int? = nil
    var reservedPlatformTracks: Int? = nil
}

/// The PLATEAU data of a station's city.
struct SanyoPhase4Plateau: Hashable, Sendable {
    var fiscalYears: [Int]
    var version: String?
    /// The levels of detail confirmed round the station.
    var lods: [String]
    /// Whether LOD2 round the station is confirmed (`"present"`) or still to
    /// be looked up (`"pending"`).
    var lod2Confirmed: Bool
    var lod1AreaKm2: Double?
    var lod2AreaKm2: Double?
    /// A milestone the data is older than (``SanyoPhase4Milestone/id``).
    var predates: String?
}

/// A station's third-level grid square (JIS X 0410) and the squares round
/// it that are fetched with it.
struct SanyoPhase4MeshCell: Hashable, Sendable {
    var station: String
    var extra: [String]
    var lat: Double
    var lon: Double

    /// Every square to fetch, the station's first.
    var cells: [String] { [station] + extra }
}

/// One of the twelve Sanyo Shinkansen stations of Phase 4.
struct SanyoPhase4Station: Hashable, Sendable {
    /// The contract's key.
    var id: String
    var ja: String
    var zh: String
    var en: String
    /// The reading in hiragana.
    var kana: String
    /// Operating kilometres from Shin-Osaka.
    var km: Double
    /// JR West's conventional-line station numbers.
    var jrCodes: [String]
    /// Other operators' numbers, `<operator>|<line>|<code>`.
    var otherCodes: [String]
    /// The map the station lies on, by the border portals.
    var region: RegionID
    /// The map pack that already has it, if any.
    var currentGameMap: String?
    /// The opening date, `yyyy` or `yyyy-mm-dd`, where the contract gives it.
    var opened: String?
    var layout: SanyoPhase4Layout
    /// Down trains stopping an hour in the day (13–14 o'clock).
    var tphMin: Int
    var tphMax: Int
    /// Trains ending here that hour on top of the range.
    var extraTerminatingTph: Int
    var municipalityCode: String
    var municipalityJA: String
    var plateau: SanyoPhase4Plateau?
    var mesh: SanyoPhase4MeshCell?
    var ttsJA: SanyoPhase4TTSRisk
    var ttsZH: SanyoPhase4TTSRisk

    /// What a Japanese voice is given: the reading where the name is at
    /// risk, the name itself otherwise.
    var writtenTextJa: String { ttsJA == .low ? ja : kana }
}

/// A station a voice must be told how to say.
struct SanyoPhase4VoiceOverride: Hashable, Sendable {
    var station: String
    var language: SanyoPhase4VoiceLanguage
    var writeAs: String
    var misreadings: [String]
}

// MARK: - Depots

/// Which side of its station a depot lies.
enum SanyoPhase4Side: String, Hashable, Sendable, CaseIterable {
    case east
    case west
}

/// Arrival and departure tracks of one length.
struct SanyoPhase4ArrivalTracks: Hashable, Sendable {
    var numbers: [Int]
    var cars: Int
}

/// A Shinkansen depot of the line, a branch of the Hakata General Depot.
struct SanyoPhase4Depot: Hashable, Sendable {
    var id: String
    var ja: String
    var formerJA: String
    var parentJA: String
    var operatorJA: String
    /// The station its trains leave from (``SanyoPhase4Station/id``).
    var station: String
    var side: SanyoPhase4Side
    var locationJA: String
    var inspectionTracks: Int
    var stablingTracks: Int
    var testTracks: Int
    var arrivalTracks: [SanyoPhase4ArrivalTracks]
    /// Whether trainsets are assigned to it; `nil` where the contract says
    /// nothing.
    var assignsSets: Bool?
    var duties: [String]
    var access: String

    var arrivalTrackCount: Int { arrivalTracks.reduce(0) { $0 + $1.numbers.count } }
}

// MARK: - Stopping patterns

/// A train of the standard daytime hour, and where it stops between
/// Shin-Kobe and Shin-Iwakuni.
struct SanyoPhase4StoppingPattern: Hashable, Sendable {
    var id: String
    var typeJA: String
    var from: String
    var to: String
    /// The minute past the hour it leaves Shin-Osaka, where the contract
    /// gives it.
    var shinOsakaMinute: Int?
    /// The train numbers' form (`6x`, `7xx`), where the contract gives it.
    var trainNumber: String?
    var cars: Int
    /// Whether it comes in through the eastern end (from Shin-Osaka).
    var entersFromEast: Bool
    /// Whether it runs on past the western end (towards Hakata).
    var exitsToWest: Bool
    /// The stations it stops at, east to west (``SanyoPhase4Station/id``).
    var stops: [String]
    var note: String?
}

// MARK: - Traction

/// How a train takes its current.
enum SanyoPhase4Collection: String, Hashable, Sendable, CaseIterable {
    case overhead
    case sideRail
}

/// What holds a train on its way.
enum SanyoPhase4Guidance: String, Hashable, Sendable, CaseIterable {
    case steelRail
    case rubberTyreSideGuide
}

/// Why a train of one class cannot run on another's track.
enum SanyoPhase4TractionMismatch: String, Hashable, Sendable, CaseIterable {
    case guidance
    case gauge
    case loading
    case current
    case voltage
    case frequency
    case collection
}

/// The five kinds of track and power of the Sanyo map.
enum SanyoPhase4TractionClass: String, Hashable, Sendable, CaseIterable {
    /// 1,435 mm at the Shinkansen's loading gauge, 25 kV 60 Hz overhead.
    case shinkansen = "shinkansen-ac25000-60hz-overhead"
    /// 1,067 mm, 1,500 V DC overhead: JR West's conventional lines.
    case capeDC1500 = "cape-dc1500-overhead"
    /// 1,067 mm, 600 V DC overhead: the Okayama trams.
    case capeDC600 = "cape-dc600-overhead"
    /// 1,435 mm, 600 V DC overhead: the Hiroshima trams.
    case standardDC600 = "standard-dc600-overhead"
    /// Rubber tyres between side guides, 750 V DC from a side rail: the
    /// Astram Line. No rails, so no gauge.
    case rubberDC750 = "rubber-dc750-side-rail"

    var gaugeMm: Int? {
        switch self {
        case .shinkansen, .standardDC600: 1_435
        case .capeDC1500, .capeDC600: 1_067
        case .rubberDC750: nil
        }
    }

    var loading: LoadingGauge? {
        switch self {
        case .shinkansen: .shinkansen
        case .capeDC1500, .capeDC600, .standardDC600: .conventional
        case .rubberDC750: nil
        }
    }

    /// Whether the current is alternating.
    var isAC: Bool { self == .shinkansen }

    var volts: Int {
        switch self {
        case .shinkansen: 25_000
        case .capeDC1500: 1_500
        case .capeDC600, .standardDC600: 600
        case .rubberDC750: 750
        }
    }

    /// The frequency of an alternating current.
    var hz: Int? { isAC ? 60 : nil }

    var collection: SanyoPhase4Collection { self == .rubberDC750 ? .sideRail : .overhead }

    var guidance: SanyoPhase4Guidance { self == .rubberDC750 ? .rubberTyreSideGuide : .steelRail }

    /// The gauge the game lays a line of this class at; `nil` for the
    /// guideway, which the game has no track for.
    var trackGauge: TrackGauge? {
        switch self {
        case .shinkansen: .shinkansen
        case .capeDC1500, .capeDC600: .cape
        case .standardDC600: .standard
        case .rubberDC750: nil
        }
    }

    /// Everything that keeps a train of this class off `other`'s track;
    /// empty when it may run there.
    func mismatches(with other: SanyoPhase4TractionClass) -> [SanyoPhase4TractionMismatch] {
        var found: [SanyoPhase4TractionMismatch] = []
        if guidance != other.guidance { found.append(.guidance) }
        if gaugeMm != other.gaugeMm { found.append(.gauge) }
        if loading != other.loading { found.append(.loading) }
        if isAC != other.isAC { found.append(.current) }
        if volts != other.volts { found.append(.voltage) }
        if hz != other.hz { found.append(.frequency) }
        if collection != other.collection { found.append(.collection) }
        return found
    }

    func canShareTrack(with other: SanyoPhase4TractionClass) -> Bool { mismatches(with: other).isEmpty }

    /// Whether a check of the rail gauge alone would let the two share
    /// track though they cannot: the same gauge, different power, or a
    /// guideway the game would not tell from rails.
    func isGaugeOnlyBlindSpot(with other: SanyoPhase4TractionClass) -> Bool {
        guard self != other else { return false }
        if guidance != other.guidance { return true }
        return gaugeMm == other.gaugeMm && !canShareTrack(with: other)
    }
}

/// Which city a regional line belongs to.
enum SanyoPhase4Area: String, Hashable, Sendable, CaseIterable {
    case okayama
    case hiroshima
}

/// A train a regional line runs.
struct SanyoPhase4Stock: Hashable, Sendable {
    var series: String
    var nickname: String?
    var operatorJA: String
    var carsMin: Int?
    var carsMax: Int?
    /// Another series whose 3D body this one may share, with another livery.
    var sharedBodyWith: String?
    /// The day it took over the line's service, where the contract gives it.
    var since: String?
}

/// A train a line no longer runs.
struct SanyoPhase4Retired: Hashable, Sendable {
    var series: String
    var date: String
}

enum SanyoPhase4DayType: String, Hashable, Sendable, CaseIterable {
    case daily
    case weekday
    case holiday
}

enum SanyoPhase4Direction: String, Hashable, Sendable, CaseIterable {
    case both
    case down
    case up
    case roundTrip
}

/// How often a line runs over one section.
struct SanyoPhase4Service: Hashable, Sendable {
    var section: String
    var dayType: SanyoPhase4DayType
    var direction: SanyoPhase4Direction
    var tphMin: Int? = nil
    var tphMax: Int? = nil
    var headwayMin: Double? = nil
    var trainsPerDay: Int? = nil
}

/// A conventional, tram or guideway line round Okayama or Hiroshima.
struct SanyoPhase4RegionalLine: Hashable, Sendable {
    var id: String
    var operatorJA: String
    var area: SanyoPhase4Area
    var traction: SanyoPhase4TractionClass
    var nameJA: String
    var nameZH: String
    var nameEN: String
    /// JR West's line letters, where the line has them.
    var lineSymbols: [String]
    /// Its two ends; none for a network (the Hiroshima city tram).
    var termini: [String]
    var lengthKm: Double?
    var stops: Int?
    var singleTrack: Bool
    /// The shortest and longest trains it runs, where stock is coupled.
    var formationMin: Int?
    var formationMax: Int?
    var stock: [SanyoPhase4Stock]
    var retired: [SanyoPhase4Retired]
    var service: [SanyoPhase4Service]

    /// The system, the part of the id before the colon.
    var system: String { String(id.split(separator: ":").first ?? Substring(id)) }
}

/// Two lines whose trains run onto each other's track.
struct SanyoPhase4ThroughRun: Hashable, Sendable {
    var lineA: String
    var lineB: String
    var section: String
}

/// Two classes that must never share track, and why.
struct SanyoPhase4ForbiddenPair: Hashable, Sendable {
    var a: SanyoPhase4TractionClass
    var b: SanyoPhase4TractionClass
    var reason: String
}

// MARK: - Milestones

enum SanyoPhase4MilestoneStatus: String, Hashable, Sendable, CaseIterable {
    case opened
    case planned
}

/// A dated change to the network the 2026 map is pinned against.
struct SanyoPhase4Milestone: Hashable, Sendable {
    var id: String
    /// `yyyy-mm-dd`, or `yyyy-mm` for a month announced ahead.
    var date: String
    var status: SanyoPhase4MilestoneStatus
    /// `station:<id>` or `line:<id>`.
    var subject: String
    var ja: String
    var zh: String

    /// Whether it is part of the 2026 map: on or before the baseline day.
    var isInBaseline: Bool { date <= SanyoPhase4WiringSpec.baselineDate }

    var year: Int { Int(date.prefix(4)) ?? 0 }
}

// MARK: - Pending

/// Something the contract leaves open on purpose.
struct SanyoPhase4PendingItem: Hashable, Sendable {
    var scope: String
    var field: String
    var resolveWhen: String
}

// MARK: - The tables

enum SanyoPhase4WiringSpec {
    static let decision = 1481
    static let region = RegionID.jpSanyo
    static let baselineYear = 2026
    static let baselineDate = "2026-12-14"
    static let eastPortal = "portal-sanyo-kansai"
    static let westPortal = "portal-kanmon"

    static let shinkansenID = "sanyoshinkansen:SY"
    static let shinkansenOperatorJA = "西日本旅客鉄道"
    static let shinkansenNames = (ja: "山陽新幹線", zh: "山陽新幹線", en: "Sanyo Shinkansen")
    static let shinkansenKmOrigin = "新大阪"
    static let shinkansenTraction = SanyoPhase4TractionClass.shinkansen
    static let shinkansenMaxKmh = 300

    /// A neighbouring grid square closer than this to the station is
    /// fetched with it.
    static let mustFetchWithinM = 100.0

    // MARK: - Stations

    static let stations: [SanyoPhase4Station] = [
        SanyoPhase4Station(
            id: "shin-kobe", ja: "新神戸", zh: "新神戶", en: "Shin-Kobe", kana: "しんこうべ", km: 32.6,
            jrCodes: [], otherCodes: ["神戸市交通局|西神・山手線|S02"], region: .jpKansai, currentGameMap: "kansai", opened: nil,
            layout: .init(form: .opposed, platforms: 2, platformTracks: 2, passing: .absent, passingTracks: 0, totalTracks: 2, allTrainsStop: true),
            tphMin: 5, tphMax: 7, extraTerminatingTph: 0, municipalityCode: "28100", municipalityJA: "神戸市", plateau: nil,
            mesh: .init(station: "52350145", extra: [], lat: 34.70463, lon: 135.19577), ttsJA: .medium, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "nishi-akashi", ja: "西明石", zh: "西明石", en: "Nishi-Akashi", kana: "にしあかし", km: 54.8,
            jrCodes: ["JR-A74"], otherCodes: [], region: .jpSanyo, currentGameMap: "kansai", opened: nil,
            layout: .init(form: .opposed, platforms: 2, platformTracks: 2, passing: .present, passingTracks: 2, totalTracks: 4, allTrainsStop: false),
            tphMin: 1, tphMax: 1, extraTerminatingTph: 0, municipalityCode: "28203", municipalityJA: "明石市", plateau: nil,
            mesh: nil, ttsJA: .medium, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "himeji", ja: "姫路", zh: "姬路", en: "Himeji", kana: "ひめじ", km: 85.9,
            jrCodes: ["JR-A85"], otherCodes: [], region: .jpSanyo, currentGameMap: "kansai", opened: nil,
            layout: .init(
                form: .islandAndOpposed, platforms: 2, platformTracks: 3, passing: .present, passingTracks: 2, totalTracks: 5, allTrainsStop: false,
                trackNumbers: [.init(11, "上行"), .init(12, "下行"), .init(13, "下行")]
            ),
            tphMin: 2, tphMax: 2, extraTerminatingTph: 0, municipalityCode: "28201", municipalityJA: "姫路市",
            plateau: .init(fiscalYears: [2023], version: "v4", lods: ["LOD1", "LOD2"], lod2Confirmed: true, lod1AreaKm2: nil, lod2AreaKm2: nil, predates: nil),
            mesh: .init(station: "52341595", extra: ["52341585", "52341594"], lat: 34.82627, lon: 134.69045), ttsJA: .low, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "aioi", ja: "相生", zh: "相生", en: "Aioi", kana: "あいおい", km: 105.9,
            jrCodes: [], otherCodes: [], region: .jpSanyo, currentGameMap: nil, opened: nil,
            layout: .init(form: .opposed, platforms: 2, platformTracks: 2, passing: .present, passingTracks: 2, totalTracks: 4, allTrainsStop: false),
            tphMin: 1, tphMax: 1, extraTerminatingTph: 0, municipalityCode: "28208", municipalityJA: "相生市", plateau: nil,
            mesh: nil, ttsJA: .high, ttsZH: .high
        ),
        SanyoPhase4Station(
            id: "okayama", ja: "岡山", zh: "岡山", en: "Okayama", kana: "おかやま", km: 160.9,
            jrCodes: ["JR-S01", "JR-W01", "JR-M01", "JR-L01", "JR-U01", "JR-N01", "JR-V01"], otherCodes: [], region: .jpSanyo, currentGameMap: nil, opened: nil,
            layout: .init(
                form: .island, platforms: 2, platformTracks: 4, passing: .absent, passingTracks: 0, totalTracks: 4, allTrainsStop: true,
                trackNumbers: [.init(21, "副本線"), .init(22, "本線"), .init(23, "本線"), .init(24, "副本線")]
            ),
            tphMin: 6, tphMax: 7, extraTerminatingTph: 0, municipalityCode: "33100", municipalityJA: "岡山市",
            plateau: .init(fiscalYears: [2025], version: nil, lods: [], lod2Confirmed: false, lod1AreaKm2: nil, lod2AreaKm2: nil, predates: nil),
            mesh: .init(station: "51337793", extra: ["52330703"], lat: 34.66642, lon: 133.91811), ttsJA: .low, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "shin-kurashiki", ja: "新倉敷", zh: "新倉敷", en: "Shin-Kurashiki", kana: "しんくらしき", km: 186.7,
            jrCodes: ["JR-W07"], otherCodes: [], region: .jpSanyo, currentGameMap: nil, opened: nil,
            layout: .init(form: .opposed, platforms: 2, platformTracks: 2, passing: .present, passingTracks: 2, totalTracks: 4, allTrainsStop: false),
            tphMin: 1, tphMax: 1, extraTerminatingTph: 0, municipalityCode: "33202", municipalityJA: "倉敷市",
            plateau: .init(fiscalYears: [2024], version: nil, lods: [], lod2Confirmed: false, lod1AreaKm2: nil, lod2AreaKm2: nil, predates: nil),
            mesh: nil, ttsJA: .low, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "fukuyama", ja: "福山", zh: "福山", en: "Fukuyama", kana: "ふくやま", km: 217.7,
            jrCodes: ["JR-W14", "JR-X14"], otherCodes: [], region: .jpSanyo, currentGameMap: nil, opened: nil,
            layout: .init(
                form: .opposed, platforms: 2, platformTracks: 2, passing: .present, passingTracks: 2, totalTracks: 4, allTrainsStop: false,
                platformLengthM: 410, maxCars: 16
            ),
            tphMin: 4, tphMax: 4, extraTerminatingTph: 0, municipalityCode: "34207", municipalityJA: "福山市",
            plateau: .init(fiscalYears: [2020], version: nil, lods: [], lod2Confirmed: false, lod1AreaKm2: nil, lod2AreaKm2: nil, predates: nil),
            mesh: .init(station: "51335288", extra: ["51335289"], lat: 34.48905, lon: 133.36173), ttsJA: .low, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "shin-onomichi", ja: "新尾道", zh: "新尾道", en: "Shin-Onomichi", kana: "しんおのみち", km: 235.1,
            jrCodes: [], otherCodes: [], region: .jpSanyo, currentGameMap: nil, opened: "1988",
            layout: .init(form: .opposed, platforms: 2, platformTracks: 2, passing: .present, passingTracks: 2, totalTracks: 4, allTrainsStop: false),
            tphMin: 1, tphMax: 1, extraTerminatingTph: 0, municipalityCode: "34205", municipalityJA: "尾道市", plateau: nil,
            mesh: nil, ttsJA: .high, ttsZH: .low
        ),
        // Whether Mihara has through tracks is not settled: the kodama
        // waits nine minutes here, which a station without them could not
        // let a nozomi pass.
        SanyoPhase4Station(
            id: "mihara", ja: "三原", zh: "三原", en: "Mihara", kana: "みはら", km: 245.6,
            jrCodes: ["JR-X20", "JR-G16", "JR-Y31"], otherCodes: [], region: .jpSanyo, currentGameMap: nil, opened: nil,
            layout: .init(
                form: .opposed, platforms: 2, platformTracks: 2, passing: .uncertain, passingTracks: nil, totalTracks: nil, allTrainsStop: false,
                trackNumbers: [.init(6, "往広島"), .init(7, "往岡山")], platformLengthM: 410
            ),
            tphMin: 1, tphMax: 1, extraTerminatingTph: 0, municipalityCode: "34204", municipalityJA: "三原市", plateau: nil,
            mesh: nil, ttsJA: .low, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "higashi-hiroshima", ja: "東広島", zh: "東廣島", en: "Higashi-Hiroshima", kana: "ひがしひろしま", km: 276.5,
            jrCodes: [], otherCodes: [], region: .jpSanyo, currentGameMap: nil, opened: "1988",
            layout: .init(form: .opposed, platforms: 2, platformTracks: 2, passing: .present, passingTracks: 2, totalTracks: 4, allTrainsStop: false),
            tphMin: 1, tphMax: 1, extraTerminatingTph: 0, municipalityCode: "34212", municipalityJA: "東広島市", plateau: nil,
            mesh: nil, ttsJA: .low, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "hiroshima", ja: "広島", zh: "廣島", en: "Hiroshima", kana: "ひろしま", km: 305.8,
            jrCodes: ["JR-G01", "JR-R01", "JR-B01", "JR-P01", "JR-Y01"], otherCodes: ["広島電鉄|市内線|M1"], region: .jpSanyo, currentGameMap: nil, opened: nil,
            layout: .init(
                form: .island, platforms: 2, platformTracks: 4, passing: .absent, passingTracks: 0, totalTracks: 4, allTrainsStop: true,
                trackNumbers: [.init(11, "島式"), .init(12, "島式"), .init(13, "島式"), .init(14, "島式")],
                reservedPlatforms: 4, reservedPlatformTracks: 6
            ),
            tphMin: 4, tphMax: 6, extraTerminatingTph: 1, municipalityCode: "34100", municipalityJA: "広島市",
            plateau: .init(
                fiscalYears: [2024, 2022], version: nil, lods: ["LOD1", "LOD2", "LOD3"], lod2Confirmed: true, lod1AreaKm2: 7, lod2AreaKm2: 1.5,
                predates: "hiroshima-minamoa"
            ),
            mesh: .init(station: "51324388", extra: ["51324378", "51324387", "51324377"], lat: 34.40021, lon: 132.47557), ttsJA: .low, ttsZH: .low
        ),
        SanyoPhase4Station(
            id: "shin-iwakuni", ja: "新岩国", zh: "新岩國", en: "Shin-Iwakuni", kana: "しんいわくに", km: 350.0,
            jrCodes: [], otherCodes: [], region: .fukuoka, currentGameMap: "fukuoka", opened: "1975-03-10",
            layout: .init(
                form: .islandAndOpposed, platforms: 2, platformTracks: 3, passing: .present, passingTracks: 2, totalTracks: 5, allTrainsStop: false,
                trackNumbers: [.init(1, "島式"), .init(2, "島式"), .init(3, "相對式")]
            ),
            tphMin: 1, tphMax: 1, extraTerminatingTph: 0, municipalityCode: "35208", municipalityJA: "岩国市", plateau: nil,
            mesh: nil, ttsJA: .medium, ttsZH: .low
        ),
    ]

    // MARK: - Voice overrides

    static let voiceOverrides: [SanyoPhase4VoiceOverride] = [
        .init(station: "shin-kobe", language: .ja, writeAs: "しんこうべ", misreadings: ["かんべ", "ごうど"]),
        .init(station: "nishi-akashi", language: .ja, writeAs: "にしあかし", misreadings: ["にしめいせき"]),
        .init(station: "aioi", language: .ja, writeAs: "あいおい", misreadings: ["そうせい", "あいしょう"]),
        .init(station: "aioi", language: .zh, writeAs: "香生", misreadings: ["xiàng shēng"]),
        .init(station: "shin-onomichi", language: .ja, writeAs: "しんおのみち", misreadings: ["おどう", "びどう"]),
        .init(station: "shin-iwakuni", language: .ja, writeAs: "しんいわくに", misreadings: ["がんこく"]),
    ]

    // MARK: - Depots

    static let depots: [SanyoPhase4Depot] = [
        SanyoPhase4Depot(
            id: "okayama", ja: "博多総合車両所岡山支所", formerJA: "岡山新幹線運転所", parentJA: "博多総合車両所", operatorJA: "西日本旅客鉄道",
            station: "okayama", side: .west, locationJA: "岡山市北区北長瀬本町（岡山駅西側）",
            inspectionTracks: 2, stablingTracks: 14, testTracks: 0,
            arrivalTracks: [], assignsSets: false, duties: ["仕業検査", "交番検査", "ATC 検査"], access: "17 號通路線接保守基地"
        ),
        SanyoPhase4Depot(
            id: "hiroshima", ja: "博多総合車両所広島支所", formerJA: "広島新幹線運転所", parentJA: "博多総合車両所", operatorJA: "西日本旅客鉄道",
            station: "hiroshima", side: .east, locationJA: "広島市東区（芸備線矢賀駅北側）",
            inspectionTracks: 2, stablingTracks: 8, testTracks: 1,
            arrivalTracks: [.init(numbers: [12, 13, 14, 15, 16, 17], cars: 8), .init(numbers: [18, 19, 20], cars: 16)],
            assignsSets: nil, duties: [], access: "広島駅東側的上下本線之間以單線出入線分出"
        ),
    ]

    // MARK: - Stopping patterns

    static let stoppingPatterns: [SanyoPhase4StoppingPattern] = [
        .init(
            id: "nozomiHakataA", typeJA: "のぞみ", from: "東京", to: "博多", shinOsakaMinute: 2, trainNumber: nil, cars: 16,
            entersFromEast: true, exitsToWest: true, stops: ["shin-kobe", "okayama", "fukuyama", "hiroshima"], note: nil
        ),
        .init(
            id: "nozomiHakataB", typeJA: "のぞみ", from: "東京", to: "博多", shinOsakaMinute: 41, trainNumber: nil, cars: 16,
            entersFromEast: true, exitsToWest: true, stops: ["shin-kobe", "okayama", "hiroshima"], note: nil
        ),
        .init(
            id: "nozomiHiroshima", typeJA: "のぞみ", from: "東京", to: "広島", shinOsakaMinute: 17, trainNumber: "6x", cars: 16,
            entersFromEast: true, exitsToWest: false, stops: ["shin-kobe", "himeji", "okayama", "hiroshima"], note: "広島終到"
        ),
        .init(
            id: "sakura", typeJA: "さくら", from: "新大阪", to: "鹿児島中央", shinOsakaMinute: nil, trainNumber: nil, cars: 8,
            entersFromEast: true, exitsToWest: true, stops: ["shin-kobe", "okayama", "fukuyama", "hiroshima"], note: "部分早晚班加停姫路"
        ),
        .init(
            id: "hikariOkayama", typeJA: "ひかり", from: "東京", to: "岡山", shinOsakaMinute: 59, trainNumber: "7xx", cars: 16,
            entersFromEast: true, exitsToWest: false, stops: ["shin-kobe", "nishi-akashi", "himeji", "aioi", "okayama"],
            note: "岡山終到；白天取代新大阪–岡山間こだま"
        ),
        .init(
            id: "kodamaSanyo", typeJA: "こだま", from: "岡山", to: "博多", shinOsakaMinute: nil, trainNumber: nil, cars: 8,
            entersFromEast: false, exitsToWest: true,
            stops: ["okayama", "shin-kurashiki", "fukuyama", "shin-onomichi", "mihara", "higashi-hiroshima", "hiroshima", "shin-iwakuni"],
            note: "岡山起各站停"
        ),
    ]

    /// The pattern that stops at every station of its run.
    static let allStationsPattern = "kodamaSanyo"

    // MARK: - Regional lines

    static let regionalLines: [SanyoPhase4RegionalLine] = [
        SanyoPhase4RegionalLine(
            id: "jrwest:sanyo-okayama", operatorJA: "西日本旅客鉄道", area: .okayama, traction: .capeDC1500,
            nameJA: "山陽本線（岡山地区）", nameZH: "JR 山陽本線（岡山地區）", nameEN: "JR Sanyo Line (Okayama area)",
            lineSymbols: ["S", "W"], termini: ["姫路", "三原"], lengthKm: nil, stops: nil, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [.init(series: "227系500番台", nickname: "Urara", operatorJA: "西日本旅客鉄道", carsMin: 2, carsMax: 3, sharedBodyWith: "227系0番台", since: nil)],
            retired: [], service: []
        ),
        SanyoPhase4RegionalLine(
            id: "jrwest:marine-liner", operatorJA: "西日本旅客鉄道", area: .okayama, traction: .capeDC1500,
            nameJA: "快速マリンライナー（宇野線・瀬戸大橋線）", nameZH: "快速 Marine Liner（宇野線・瀨戶大橋線）",
            nameEN: "Rapid Marine Liner (Uno and Seto-Ohashi Lines)",
            lineSymbols: ["M"], termini: ["岡山", "高松"], lengthKm: nil, stops: nil, singleTrack: false, formationMin: 5, formationMax: 9,
            stock: [
                .init(series: "223系5000番台", nickname: nil, operatorJA: "西日本旅客鉄道", carsMin: 2, carsMax: 2, sharedBodyWith: nil, since: nil),
                .init(series: "5000系", nickname: nil, operatorJA: "四国旅客鉄道", carsMin: 3, carsMax: 3, sharedBodyWith: nil, since: nil),
            ],
            retired: [],
            service: [
                .init(section: "岡山–高松", dayType: .daily, direction: .both, tphMin: 2, tphMax: 2),
                .init(section: "岡山–高松", dayType: .daily, direction: .down, trainsPerDay: 38),
                .init(section: "岡山–高松", dayType: .daily, direction: .up, trainsPerDay: 35),
            ]
        ),
        SanyoPhase4RegionalLine(
            id: "jrwest:yakumo", operatorJA: "西日本旅客鉄道", area: .okayama, traction: .capeDC1500,
            nameJA: "特急やくも（伯備線）", nameZH: "特急八雲（伯備線）", nameEN: "Limited Express Yakumo (Hakubi Line)",
            lineSymbols: ["V"], termini: ["倉敷", "伯耆大山"], lengthKm: nil, stops: nil, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [.init(series: "273系", nickname: nil, operatorJA: "西日本旅客鉄道", carsMin: 4, carsMax: 4, sharedBodyWith: nil, since: "2024-04-06")],
            retired: [],
            service: [.init(section: "岡山–伯耆大山", dayType: .daily, direction: .roundTrip, trainsPerDay: 15)]
        ),
        SanyoPhase4RegionalLine(
            id: "okaden:higashiyama", operatorJA: "岡山電気軌道", area: .okayama, traction: .capeDC600,
            nameJA: "東山本線", nameZH: "岡山電氣軌道東山本線", nameEN: "Okaden Higashiyama Main Line",
            lineSymbols: [], termini: ["岡山駅前", "東山・おかでんミュージアム駅"], lengthKm: 3.1, stops: 10, singleTrack: false,
            formationMin: nil, formationMax: nil,
            stock: [.init(series: "9200形", nickname: "MOMO", operatorJA: "岡山電気軌道", carsMin: 2, carsMax: 2, sharedBodyWith: nil, since: nil)],
            retired: [],
            service: [.init(section: "岡山駅前–東山・おかでんミュージアム駅", dayType: .weekday, direction: .both, headwayMin: 6)]
        ),
        SanyoPhase4RegionalLine(
            id: "okaden:seikibashi", operatorJA: "岡山電気軌道", area: .okayama, traction: .capeDC600,
            nameJA: "清輝橋線", nameZH: "岡山電氣軌道清輝橋線", nameEN: "Okaden Seikibashi Line",
            lineSymbols: [], termini: ["柳川", "清輝橋"], lengthKm: 1.6, stops: nil, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [], retired: [],
            service: [.init(section: "岡山駅前–清輝橋", dayType: .weekday, direction: .both, headwayMin: 12)]
        ),
        SanyoPhase4RegionalLine(
            id: "jrwest:sanyo-hiroshima", operatorJA: "西日本旅客鉄道", area: .hiroshima, traction: .capeDC1500,
            nameJA: "山陽本線（広島地区）", nameZH: "JR 山陽本線（廣島地區）", nameEN: "JR Sanyo Line (Hiroshima area)",
            lineSymbols: ["G", "R"], termini: ["福山", "新山口"], lengthKm: nil, stops: nil, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [.init(series: "227系0番台", nickname: "Red Wing", operatorJA: "西日本旅客鉄道", carsMin: 2, carsMax: 3, sharedBodyWith: "227系500番台", since: nil)],
            retired: [], service: []
        ),
        SanyoPhase4RegionalLine(
            id: "jrwest:kabe", operatorJA: "西日本旅客鉄道", area: .hiroshima, traction: .capeDC1500,
            nameJA: "可部線", nameZH: "JR 可部線", nameEN: "JR Kabe Line",
            lineSymbols: ["B"], termini: ["横川", "あき亀山"], lengthKm: nil, stops: nil, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [.init(series: "227系", nickname: nil, operatorJA: "西日本旅客鉄道", carsMin: 2, carsMax: 4, sharedBodyWith: nil, since: nil)],
            retired: [],
            service: [
                .init(section: "広島–緑井", dayType: .daily, direction: .both, tphMin: 3, tphMax: 3),
                .init(section: "緑井–あき亀山", dayType: .daily, direction: .both, tphMin: 2, tphMax: 2),
            ]
        ),
        SanyoPhase4RegionalLine(
            id: "jrwest:kure", operatorJA: "西日本旅客鉄道", area: .hiroshima, traction: .capeDC1500,
            nameJA: "呉線", nameZH: "JR 吳線", nameEN: "JR Kure Line",
            lineSymbols: ["Y"], termini: ["三原", "海田市"], lengthKm: 87.0, stops: nil, singleTrack: true, formationMin: nil, formationMax: nil,
            stock: [.init(series: "227系", nickname: nil, operatorJA: "西日本旅客鉄道", carsMin: 2, carsMax: 6, sharedBodyWith: nil, since: nil)],
            retired: [],
            service: [
                .init(section: "三原–広", dayType: .daily, direction: .both, tphMin: 1, tphMax: 1),
                .init(section: "広–広島", dayType: .daily, direction: .both, tphMin: 1, tphMax: 2),
            ]
        ),
        SanyoPhase4RegionalLine(
            id: "hiroden:city", operatorJA: "広島電鉄", area: .hiroshima, traction: .standardDC600,
            nameJA: "市内線", nameZH: "廣島電鐵市內線", nameEN: "Hiroden City Lines",
            lineSymbols: [], termini: [], lengthKm: 19.0, stops: nil, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [
                .init(series: "5100形", nickname: nil, operatorJA: "広島電鉄", carsMin: nil, carsMax: nil, sharedBodyWith: nil, since: nil),
                .init(series: "5200形", nickname: nil, operatorJA: "広島電鉄", carsMin: nil, carsMax: nil, sharedBodyWith: nil, since: nil),
                .init(series: "5000形", nickname: nil, operatorJA: "広島電鉄", carsMin: nil, carsMax: nil, sharedBodyWith: nil, since: nil),
                .init(series: "1000形", nickname: nil, operatorJA: "広島電鉄", carsMin: nil, carsMax: nil, sharedBodyWith: nil, since: nil),
            ],
            retired: [],
            service: [
                .init(section: "循環線", dayType: .weekday, direction: .both, headwayMin: 25),
                .init(section: "循環線", dayType: .holiday, direction: .both, headwayMin: 45),
            ]
        ),
        SanyoPhase4RegionalLine(
            id: "hiroden:miyajima", operatorJA: "広島電鉄", area: .hiroshima, traction: .standardDC600,
            nameJA: "宮島線", nameZH: "廣島電鐵宮島線", nameEN: "Hiroden Miyajima Line",
            lineSymbols: [], termini: ["広電西広島", "広電宮島口"], lengthKm: 16.1, stops: nil, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [], retired: [], service: []
        ),
        SanyoPhase4RegionalLine(
            id: "astram:1", operatorJA: "広島高速交通", area: .hiroshima, traction: .rubberDC750,
            nameJA: "アストラムライン（広島新交通1号線）", nameZH: "Astram Line（廣島新交通 1 號線）", nameEN: "Astram Line",
            lineSymbols: [], termini: ["本通", "広域公園前"], lengthKm: 18.4, stops: 22, singleTrack: false, formationMin: nil, formationMax: nil,
            stock: [.init(series: "7000系", nickname: nil, operatorJA: "広島高速交通", carsMin: 6, carsMax: 6, sharedBodyWith: nil, since: nil)],
            retired: [.init(series: "6000系", date: "2025-05-18")],
            service: [.init(section: "本通–広域公園前", dayType: .daily, direction: .both, headwayMin: 10)]
        ),
    ]

    // MARK: - Shared track

    static let throughRunning: [SanyoPhase4ThroughRun] = [
        .init(lineA: "jrwest:yakumo", lineB: "jrwest:sanyo-okayama", section: "岡山–倉敷"),
        .init(lineA: "okaden:seikibashi", lineB: "okaden:higashiyama", section: "岡山駅前–柳川"),
        .init(lineA: "jrwest:kabe", lineB: "jrwest:sanyo-hiroshima", section: "広島–横川"),
        .init(lineA: "jrwest:kure", lineB: "jrwest:sanyo-hiroshima", section: "海田市–広島"),
        .init(lineA: "hiroden:miyajima", lineB: "hiroden:city", section: "広島駅–広電西広島（2 號系統）"),
    ]

    static let forbiddenSharedTrack: [SanyoPhase4ForbiddenPair] = [
        .init(a: .standardDC600, b: .shinkansen, reason: "同為 1435 mm，但 DC 600 V 對 AC 25 kV 60 Hz，車輛限界也不同"),
        .init(a: .capeDC600, b: .capeDC1500, reason: "同為 1067 mm，但 DC 600 V 對 DC 1500 V"),
        .init(a: .rubberDC750, b: .shinkansen, reason: "膠輪側方導軌，不是鋼軌"),
        .init(a: .rubberDC750, b: .capeDC1500, reason: "膠輪側方導軌，不是鋼軌"),
        .init(a: .rubberDC750, b: .capeDC600, reason: "膠輪側方導軌，不是鋼軌"),
        .init(a: .rubberDC750, b: .standardDC600, reason: "膠輪側方導軌，不是鋼軌"),
    ]

    // MARK: - Milestones

    static let milestones: [SanyoPhase4Milestone] = [
        .init(
            id: "hiroshima-minamoa", date: "2025-03-24", status: .opened, subject: "station:hiroshima",
            ja: "JR 広島駅新駅ビル minamoa 開業", zh: "JR 廣島站新站房 minamoa 開業"
        ),
        .init(
            id: "hiroden-ekimae-ohashi", date: "2025-08-03", status: .opened, subject: "line:hiroden:city",
            ja: "広電 駅前大橋ルート開業、電車が JR 広島駅 2 階へ直進", zh: "廣電「站前大橋路線」開業，電車高架直入 JR 廣島站 2 樓"
        ),
        .init(
            id: "hiroden-loop", date: "2026-03-28", status: .opened, subject: "line:hiroden:city",
            ja: "広電 循環線開業", zh: "廣電「循環線」開業"
        ),
        .init(
            id: "okaden-station-plaza", date: "2027-03", status: .planned, subject: "line:okaden:higashiyama",
            ja: "岡山電気軌道 駅前広場乗り入れ（予定）", zh: "岡山電軌站前廣場延伸（預定，2026 基線未完工）"
        ),
    ]

    // MARK: - Pending

    static let pending: [SanyoPhase4PendingItem] = [
        .init(scope: "station:mihara", field: "layout.passing", resolveWhen: "航照或 JR 西日本構內圖確認有無通過線"),
        .init(scope: "station:fukuyama", field: "daytimeDownTph", resolveWhen: "時刻表逐班核對：6 種標準模式在福山只有 3 班，第 4 班屬哪一種"),
        .init(
            scope: "stations", field: "lat/lon",
            resolveWhen: "開山陽地圖包時量 7 座站（西明石、相生、新倉敷、新尾道、三原、東広島、新岩国）的月台中心"
        ),
        .init(scope: "plateau:okayama", field: "lod2", resolveWhen: "下載岡山市 2025 年度 PLATEAU 確認站周邊 LOD2"),
        .init(scope: "plateau:shin-kurashiki", field: "lod2", resolveWhen: "下載倉敷市 2024 年度 PLATEAU 確認站周邊 LOD2"),
        .init(scope: "plateau:fukuyama", field: "lod2", resolveWhen: "下載福山市 2020 年度 PLATEAU 確認站周邊 LOD2"),
        .init(scope: "plateau:hiroshima", field: "predates", resolveWhen: "PLATEAU 更新到 minamoa 之後，或另建新站房模型"),
        .init(scope: "depot:okayama", field: "stablingTracks.cars", resolveWhen: "構內圖確認 14 股電留線各可停幾輛"),
        .init(scope: "milestone:okaden-station-plaza", field: "date", resolveWhen: "岡山電気軌道公告開業日"),
        .init(scope: "game", field: "TrackGauge.ofRealLine", resolveWhen: "開地圖包時登錄 okaden（1067）、hiroden（1435）；astram 不登錄"),
        .init(scope: "game", field: "guideway", resolveWhen: "遊戲有膠輪新交通軌道型別時接 astram:1"),
        .init(scope: "line:jrwest:sanyo-okayama", field: "service", resolveWhen: "時刻表定班距"),
        .init(scope: "line:jrwest:sanyo-hiroshima", field: "service", resolveWhen: "時刻表定班距"),
        .init(scope: "line:hiroden:miyajima", field: "service", resolveWhen: "時刻表定班距"),
        .init(scope: "line:okaden:seikibashi", field: "stock", resolveWhen: "與東山本線共用車隊，確認專用車"),
        .init(scope: "line:hiroden:miyajima", field: "stock", resolveWhen: "與市內線直通共用車隊，確認專用車"),
    ]
}

// MARK: - Grid squares

/// Third-level grid squares (JIS X 0410): 30″ of latitude by 45″ of
/// longitude, about 1 km square in Japan.
enum SanyoPhase4Mesh {
    static let earthM = 6_371_008.8

    /// The square's row and column counted from 0° N, 100° E.
    static func indices(lat: Double, lon: Double) -> (row: Int, column: Int) {
        (Int((lat * 120).rounded(.down)), Int(((lon - 100) * 80).rounded(.down)))
    }

    /// The eight-digit code of the square at `row`, `column`.
    static func code(row: Int, column: Int) -> String {
        let first = String(format: "%02d%02d", row / 80, column / 80)
        return first + "\((row % 80) / 10)\((column % 80) / 10)\(row % 10)\(column % 10)"
    }

    static func code(lat: Double, lon: Double) -> String {
        let (row, column) = indices(lat: lat, lon: lon)
        return code(row: row, column: column)
    }

    /// The row and column of an eight-digit code; `nil` for anything else.
    static func indices(of code: String) -> (row: Int, column: Int)? {
        let digits = code.compactMap(\.wholeNumberValue)
        guard code.count == 8, digits.count == 8 else { return nil }
        let row = (digits[0] * 10 + digits[1]) * 80 + digits[4] * 10 + digits[6]
        let column = (digits[2] * 10 + digits[3]) * 80 + digits[5] * 10 + digits[7]
        return (row, column)
    }

    /// Metres from the point to its square's south, north, west and east
    /// edges.
    static func edgeDistancesM(lat: Double, lon: Double) -> (south: Double, north: Double, west: Double, east: Double) {
        let metresPerDegree = earthM * Double.pi / 180
        let rowFraction = lat * 120 - (lat * 120).rounded(.down)
        let columnFraction = (lon - 100) * 80 - ((lon - 100) * 80).rounded(.down)
        let northSouth = metresPerDegree / 120
        let eastWest = metresPerDegree * cos(lat * Double.pi / 180) / 80
        return (rowFraction * northSouth, (1 - rowFraction) * northSouth, columnFraction * eastWest, (1 - columnFraction) * eastWest)
    }

    /// The squares a point within `withinM` of an edge or corner must be
    /// fetched with, its own first.
    static func required(lat: Double, lon: Double, withinM: Double) -> [String] {
        let (row, column) = indices(lat: lat, lon: lon)
        let edges = edgeDistancesM(lat: lat, lon: lon)
        var rows = [0]
        if edges.south < withinM { rows.append(-1) }
        if edges.north < withinM { rows.append(1) }
        var columns = [0]
        if edges.west < withinM { columns.append(-1) }
        if edges.east < withinM { columns.append(1) }
        return rows.flatMap { dRow in columns.map { dColumn in code(row: row + dRow, column: column + dColumn) } }
    }

    /// Whether two squares touch at an edge or a corner.
    static func areNeighbours(_ a: String, _ b: String) -> Bool {
        guard let p = indices(of: a), let q = indices(of: b), a != b else { return false }
        return abs(p.row - q.row) <= 1 && abs(p.column - q.column) <= 1
    }
}

// MARK: - Checker

/// What the checker finds wrong.
enum SanyoPhase4WiringProblem: Hashable, Sendable {
    case count(String)
    case duplicate(String)
    case emptyField(String)
    case notHiragana(String)
    case englishHyphen(String)
    case kilometres(String)
    case region(String)
    case layout(String)
    case pattern(String)
    case allStopSkipped(String, String)
    case passedWithoutPassingTrack(String, String)
    case trainsPerHour(String)
    case depot(String)
    case voice(String)
    case announcerConflict(String)
    case traction(String)
    case forbiddenUnlisted(String, String)
    case forbiddenWrong(String, String)
    case throughRun(String, String)
    case gameGauge(String)
    case line(String)
    case milestone(String)
    case plateau(String)
    case mesh(String)
    case pendingMissing(String)
    case pendingUnknown(String)
}

struct SanyoPhase4WiringChecker: Sendable {
    var stations: [SanyoPhase4Station] = SanyoPhase4WiringSpec.stations
    var voiceOverrides: [SanyoPhase4VoiceOverride] = SanyoPhase4WiringSpec.voiceOverrides
    var depots: [SanyoPhase4Depot] = SanyoPhase4WiringSpec.depots
    var patterns: [SanyoPhase4StoppingPattern] = SanyoPhase4WiringSpec.stoppingPatterns
    var regionalLines: [SanyoPhase4RegionalLine] = SanyoPhase4WiringSpec.regionalLines
    var throughRunning: [SanyoPhase4ThroughRun] = SanyoPhase4WiringSpec.throughRunning
    var forbidden: [SanyoPhase4ForbiddenPair] = SanyoPhase4WiringSpec.forbiddenSharedTrack
    var milestones: [SanyoPhase4Milestone] = SanyoPhase4WiringSpec.milestones
    var pending: [SanyoPhase4PendingItem] = SanyoPhase4WiringSpec.pending
    /// Whether to hold the voice overrides against ``CabAnnouncerPronunciation``.
    var checksAnnouncer = true
    /// Whether to hold the lines against ``TrackGauge/ofRealLine(_:)``.
    var checksGameGauge = true

    static let expectedStations = 12
    static let expectedRegionalLines = 11
    /// The class every line of a system runs on.
    static let systemTraction: [String: SanyoPhase4TractionClass] = [
        "jrwest": .capeDC1500, "okaden": .capeDC600, "hiroden": .standardDC600, "astram": .rubberDC750,
    ]
    static let prefixesTakingHyphen = ["Shin", "Higashi", "Nishi"]

    private func has(_ scope: String, _ field: String) -> Bool {
        pending.contains { $0.scope == scope && $0.field == field }
    }

    /// The stations a pattern runs through, in order, by index.
    func span(of pattern: SanyoPhase4StoppingPattern) -> ClosedRange<Int>? {
        let index = Dictionary(stations.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let stops = pattern.stops.compactMap { index[$0] }
        guard let first = stops.first, let last = stops.last, !stations.isEmpty else { return nil }
        let start = pattern.entersFromEast ? 0 : first
        let end = pattern.exitsToWest ? stations.count - 1 : last
        return start <= end ? start...end : nil
    }

    /// The patterns that end at `station` without running on.
    func terminating(at station: String) -> [SanyoPhase4StoppingPattern] {
        patterns.filter { !$0.exitsToWest && $0.stops.last == station }
    }

    /// The patterns that start at `station` without coming in from the east.
    func originating(at station: String) -> [SanyoPhase4StoppingPattern] {
        patterns.filter { !$0.entersFromEast && $0.stops.first == station }
    }

    func problems() -> [SanyoPhase4WiringProblem] {
        var found: [SanyoPhase4WiringProblem] = []
        checkStations(into: &found)
        checkPatterns(into: &found)
        checkDepots(into: &found)
        checkVoice(into: &found)
        checkTraction(into: &found)
        checkLines(into: &found)
        checkMilestones(into: &found)
        checkPlateau(into: &found)
        checkPendingScopes(into: &found)
        var unique: [SanyoPhase4WiringProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    // MARK: Stations

    private func checkStations(into found: inout [SanyoPhase4WiringProblem]) {
        if stations.count != Self.expectedStations { found.append(.count("stations \(stations.count)")) }
        var ids: Set<String> = []
        for station in stations {
            if !ids.insert(station.id).inserted { found.append(.duplicate(station.id)) }
            let fields = [station.id, station.ja, station.zh, station.en, station.kana, station.municipalityCode, station.municipalityJA]
            if fields.contains(where: { $0.allSatisfy(\.isWhitespace) }) { found.append(.emptyField(station.id)) }
            if !station.kana.unicodeScalars.allSatisfy({ (0x3041...0x309F).contains($0.value) || $0.value == 0x30FC }) {
                found.append(.notHiragana(station.id))
            }
            for prefix in Self.prefixesTakingHyphen where station.en.hasPrefix(prefix) && !station.en.hasPrefix(prefix + "-") {
                found.append(.englishHyphen(station.id))
            }
            if station.municipalityCode.count != 5 || !station.municipalityCode.allSatisfy(\.isNumber) {
                found.append(.emptyField("\(station.id).municipalityCode"))
            }
            checkLayout(station, into: &found)
            if station.tphMin < 1 || station.tphMin > station.tphMax || station.extraTerminatingTph < 0 {
                found.append(.trainsPerHour(station.id))
            }
        }
        for (a, b) in zip(stations, stations.dropFirst()) where !(a.km < b.km) {
            found.append(.kilometres("\(a.id)→\(b.id)"))
        }
        // Shin-Kobe is east of the Kobe Tunnel portal, on Kansai's map;
        // Shin-Iwakuni west of the Oze River portal, on Kyushu's.
        for (index, station) in stations.enumerated() {
            let wanted: RegionID = index == 0 ? .jpKansai : index == stations.count - 1 ? .fukuoka : SanyoPhase4WiringSpec.region
            if station.region != wanted { found.append(.region(station.id)) }
        }
    }

    private func checkLayout(_ station: SanyoPhase4Station, into found: inout [SanyoPhase4WiringProblem]) {
        let layout = station.layout
        let at = station.id
        if layout.platforms < 1 || layout.platformTracks < layout.platforms { found.append(.layout(at)) }
        switch layout.passing {
        case .absent:
            if layout.passingTracks != 0 || !layout.allTrainsStop { found.append(.layout(at)) }
        case .present:
            if (layout.passingTracks ?? 0) < 1 { found.append(.layout(at)) }
        case .uncertain:
            if layout.passingTracks != nil || layout.totalTracks != nil { found.append(.layout(at)) }
            if !has("station:\(at)", "layout.passing") { found.append(.pendingMissing("station:\(at)|layout.passing")) }
        }
        if let passing = layout.passingTracks, layout.totalTracks != layout.platformTracks + passing { found.append(.layout(at)) }
        if !layout.trackNumbers.isEmpty {
            if layout.trackNumbers.count != layout.platformTracks || Set(layout.trackNumbers.map(\.number)).count != layout.trackNumbers.count {
                found.append(.layout(at))
            }
        }
        if layout.form == .island && layout.platformTracks != layout.platforms * 2 { found.append(.layout(at)) }
        if layout.form == .opposed && layout.platformTracks != layout.platforms { found.append(.layout(at)) }
        if layout.form == .islandAndOpposed && layout.platformTracks != layout.platforms + 1 { found.append(.layout(at)) }
        if let platforms = layout.reservedPlatforms, let tracks = layout.reservedPlatformTracks,
           platforms <= layout.platforms || tracks <= layout.platformTracks {
            found.append(.layout(at))
        }
    }

    // MARK: Patterns

    private func checkPatterns(into found: inout [SanyoPhase4WiringProblem]) {
        let index = Dictionary(stations.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let byID = Dictionary(stations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ids: Set<String> = []
        var minutes: Set<Int> = []
        for pattern in patterns {
            if !ids.insert(pattern.id).inserted { found.append(.duplicate("pattern:\(pattern.id)")) }
            let positions = pattern.stops.map { index[$0] }
            if positions.contains(nil) || pattern.stops.isEmpty { found.append(.pattern(pattern.id)); continue }
            let known = positions.compactMap { $0 }
            if known != known.sorted() || Set(known).count != known.count { found.append(.pattern(pattern.id)) }
            if !pattern.entersFromEast, byID[pattern.stops[0]]?.ja != pattern.from { found.append(.pattern(pattern.id)) }
            if !pattern.exitsToWest, byID[pattern.stops[pattern.stops.count - 1]]?.ja != pattern.to { found.append(.pattern(pattern.id)) }
            if let minute = pattern.shinOsakaMinute, !(0..<60).contains(minute) || !minutes.insert(minute).inserted {
                found.append(.pattern(pattern.id))
            }
            guard let span = span(of: pattern) else { found.append(.pattern(pattern.id)); continue }
            for position in span {
                let station = stations[position]
                let stops = pattern.stops.contains(station.id)
                if station.layout.allTrainsStop && !stops { found.append(.allStopSkipped(pattern.id, station.id)) }
                if !stops && station.layout.passing == .absent { found.append(.passedWithoutPassingTrack(pattern.id, station.id)) }
                if pattern.id == SanyoPhase4WiringSpec.allStationsPattern && !stops { found.append(.allStopSkipped(pattern.id, station.id)) }
            }
        }
        // Trains an hour: each pattern is one train; a station may have
        // more than the patterns show only where the contract says so.
        for station in stations {
            let stopping = patterns.filter { $0.stops.contains(station.id) }.count - station.extraTerminatingTph
            if stopping > station.tphMax || terminating(at: station.id).count < station.extraTerminatingTph {
                found.append(.trainsPerHour(station.id))
            }
            if stopping < station.tphMin && !has("station:\(station.id)", "daytimeDownTph") {
                found.append(.pendingMissing("station:\(station.id)|daytimeDownTph"))
            }
        }
    }

    // MARK: Depots

    private func checkDepots(into found: inout [SanyoPhase4WiringProblem]) {
        let stationIDs = Set(stations.map(\.id))
        var ids: Set<String> = []
        for depot in depots {
            if !ids.insert(depot.id).inserted { found.append(.duplicate("depot:\(depot.id)")) }
            if !stationIDs.contains(depot.station) { found.append(.depot(depot.id)) }
            if depot.inspectionTracks < 1 || depot.stablingTracks < 1 || depot.testTracks < 0 { found.append(.depot(depot.id)) }
            let numbers = depot.arrivalTracks.flatMap(\.numbers)
            if Set(numbers).count != numbers.count || depot.arrivalTracks.contains(where: { $0.cars < 1 || $0.numbers.isEmpty }) {
                found.append(.depot(depot.id))
            }
        }
        // A train that turns inside the map needs a depot at that station,
        // with room for its length where the depot's tracks are known.
        for station in stations {
            let turning = terminating(at: station.id) + originating(at: station.id)
            guard !turning.isEmpty else { continue }
            guard let depot = depots.first(where: { $0.station == station.id }) else {
                found.append(.depot("none at \(station.id)"))
                continue
            }
            if !depot.arrivalTracks.isEmpty {
                for pattern in turning where !depot.arrivalTracks.contains(where: { $0.cars >= pattern.cars }) {
                    found.append(.depot("\(depot.id) too short for \(pattern.id)"))
                }
            }
        }
    }

    // MARK: Voice

    private func checkVoice(into found: inout [SanyoPhase4WiringProblem]) {
        let byID = Dictionary(stations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<String> = []
        for entry in voiceOverrides {
            let key = "\(entry.language.rawValue)|\(entry.station)"
            if !seen.insert(key).inserted { found.append(.duplicate("voice:\(key)")) }
            guard let station = byID[entry.station] else { found.append(.voice(key)); continue }
            if entry.misreadings.isEmpty || entry.misreadings.contains(entry.writeAs) || entry.writeAs.isEmpty {
                found.append(.voice(key))
            }
            if entry.language == .ja && entry.writeAs != station.kana { found.append(.voice(key)) }
            if checksAnnouncer {
                let language: DisplayLanguage = entry.language == .ja ? .japanese : .traditionalChinese
                let name = entry.language == .ja ? station.ja : station.zh
                let spoken = CabAnnouncerPronunciation.spoken(name, for: language)
                if spoken != name && spoken != entry.writeAs { found.append(.announcerConflict(key)) }
            }
        }
        for station in stations {
            for (language, risk) in [(SanyoPhase4VoiceLanguage.ja, station.ttsJA), (SanyoPhase4VoiceLanguage.zh, station.ttsZH)] {
                let key = "\(language.rawValue)|\(station.id)"
                if (risk != .low) != seen.contains(key) { found.append(.voice(key)) }
            }
        }
    }

    // MARK: Traction

    private func checkTraction(into found: inout [SanyoPhase4WiringProblem]) {
        let classes = SanyoPhase4TractionClass.allCases
        for (offset, a) in classes.enumerated() {
            for b in classes[(offset + 1)...] {
                let listed = forbidden.filter { Set([$0.a, $0.b]) == Set([a, b]) }
                if a.isGaugeOnlyBlindSpot(with: b) && listed.isEmpty { found.append(.forbiddenUnlisted(a.rawValue, b.rawValue)) }
                if listed.count > 1 { found.append(.duplicate("forbidden:\(a.rawValue)|\(b.rawValue)")) }
            }
        }
        for pair in forbidden where pair.a == pair.b || pair.a.canShareTrack(with: pair.b) || pair.reason.isEmpty {
            found.append(.forbiddenWrong(pair.a.rawValue, pair.b.rawValue))
        }
        let byID = Dictionary(regionalLines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for run in throughRunning {
            guard let a = byID[run.lineA], let b = byID[run.lineB], a.id != b.id else {
                found.append(.throughRun(run.lineA, run.lineB))
                continue
            }
            if !a.traction.canShareTrack(with: b.traction) { found.append(.throughRun(a.id, b.id)) }
            if forbidden.contains(where: { Set([$0.a, $0.b]) == Set([a.traction, b.traction]) }) { found.append(.throughRun(a.id, b.id)) }
        }
        guard checksGameGauge else { return }
        if TrackGauge.ofRealLine(SanyoPhase4WiringSpec.shinkansenID) != SanyoPhase4WiringSpec.shinkansenTraction.trackGauge {
            found.append(.gameGauge(SanyoPhase4WiringSpec.shinkansenID))
        }
        for line in regionalLines {
            guard let gauge = TrackGauge.ofRealLine(line.id) else { continue }
            if gauge != line.traction.trackGauge { found.append(.gameGauge(line.id)) }
        }
    }

    // MARK: Lines

    private func checkLines(into found: inout [SanyoPhase4WiringProblem]) {
        if regionalLines.count != Self.expectedRegionalLines { found.append(.count("regional lines \(regionalLines.count)")) }
        var ids: Set<String> = []
        for line in regionalLines {
            if !ids.insert(line.id).inserted { found.append(.duplicate("line:\(line.id)")) }
            if !line.id.contains(":") || line.nameJA.isEmpty || line.nameZH.isEmpty || line.nameEN.isEmpty { found.append(.emptyField(line.id)) }
            if ![0, 2].contains(line.termini.count) { found.append(.line(line.id)) }
            if let length = line.lengthKm, length <= 0 { found.append(.line(line.id)) }
            for stock in line.stock {
                if let low = stock.carsMin, let high = stock.carsMax, low > high || low < 1 { found.append(.line("\(line.id)|\(stock.series)")) }
                if (stock.carsMin == nil) != (stock.carsMax == nil) { found.append(.line("\(line.id)|\(stock.series)")) }
                if let since = stock.since, since > SanyoPhase4WiringSpec.baselineDate { found.append(.line("\(line.id)|\(stock.series)")) }
            }
            for retired in line.retired where retired.date > SanyoPhase4WiringSpec.baselineDate || line.stock.contains(where: { $0.series == retired.series }) {
                found.append(.line("\(line.id)|\(retired.series)"))
            }
            if let low = line.formationMin, let high = line.formationMax {
                let base = line.stock.compactMap(\.carsMin).reduce(0, +)
                if low != base || high < low { found.append(.line(line.id)) }
            }
            for service in line.service {
                let given = [service.tphMin != nil, service.headwayMin != nil, service.trainsPerDay != nil].filter { $0 }.count
                if given != 1 || (service.tphMin != nil) != (service.tphMax != nil) { found.append(.line("\(line.id)|\(service.section)")) }
                if let low = service.tphMin, let high = service.tphMax, low > high || low < 1 { found.append(.line("\(line.id)|\(service.section)")) }
            }
            if line.service.isEmpty && !has("line:\(line.id)", "service") { found.append(.pendingMissing("line:\(line.id)|service")) }
            if line.stock.isEmpty && !has("line:\(line.id)", "stock") { found.append(.pendingMissing("line:\(line.id)|stock")) }
            if Self.systemTraction[line.system] != line.traction { found.append(.traction(line.id)) }
        }
        // Bodies shared between series point at each other.
        let series = Dictionary(regionalLines.flatMap(\.stock).map { ($0.series, $0) }, uniquingKeysWith: { first, _ in first })
        for stock in regionalLines.flatMap(\.stock) {
            guard let other = stock.sharedBodyWith else { continue }
            if series[other]?.sharedBodyWith != stock.series { found.append(.line("sharedBody \(stock.series)")) }
        }
        if regionalLines.contains(where: { $0.traction == .rubberDC750 }) && !has("game", "guideway") {
            found.append(.pendingMissing("game|guideway"))
        }
        if checksGameGauge {
            let unregistered = regionalLines.filter { $0.traction.trackGauge != nil && TrackGauge.ofRealLine($0.id) == nil }
            if !unregistered.isEmpty && !has("game", "TrackGauge.ofRealLine") { found.append(.pendingMissing("game|TrackGauge.ofRealLine")) }
            for line in regionalLines where line.traction.trackGauge == nil && TrackGauge.ofRealLine(line.id) != nil {
                found.append(.gameGauge(line.id))
            }
        }
    }

    // MARK: Milestones

    private func checkMilestones(into found: inout [SanyoPhase4WiringProblem]) {
        let stationIDs = Set(stations.map(\.id))
        let lineIDs = Set(regionalLines.map(\.id))
        var ids: Set<String> = []
        for milestone in milestones {
            if !ids.insert(milestone.id).inserted { found.append(.duplicate("milestone:\(milestone.id)")) }
            let parts = milestone.date.split(separator: "-")
            if !(parts.count == 2 || parts.count == 3) || parts.first?.count != 4 { found.append(.milestone(milestone.id)) }
            if (milestone.status == .opened) != milestone.isInBaseline { found.append(.milestone(milestone.id)) }
            if milestone.status == .planned && !has("milestone:\(milestone.id)", "date") {
                found.append(.pendingMissing("milestone:\(milestone.id)|date"))
            }
            if milestone.status == .opened && parts.count != 3 { found.append(.milestone(milestone.id)) }
            let subject = milestone.subject
            let known = subject.hasPrefix("station:") ? stationIDs.contains(String(subject.dropFirst(8)))
                : subject.hasPrefix("line:") ? lineIDs.contains(String(subject.dropFirst(5))) : false
            if !known { found.append(.milestone(milestone.id)) }
        }
        for (a, b) in zip(milestones, milestones.dropFirst()) where !(a.date < b.date) { found.append(.milestone("\(a.id)→\(b.id)")) }
    }

    // MARK: PLATEAU and grid squares

    private func checkPlateau(into found: inout [SanyoPhase4WiringProblem]) {
        let byMilestone = Dictionary(milestones.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var missingPosition = false
        for station in stations {
            if let plateau = station.plateau {
                if plateau.fiscalYears.isEmpty || plateau.fiscalYears.contains(where: { $0 < 2020 || $0 > SanyoPhase4WiringSpec.baselineYear }) {
                    found.append(.plateau(station.id))
                }
                if plateau.lod2Confirmed != plateau.lods.contains("LOD2") { found.append(.plateau(station.id)) }
                if !plateau.lod2Confirmed && !has("plateau:\(station.id)", "lod2") { found.append(.pendingMissing("plateau:\(station.id)|lod2")) }
                if plateau.lod2AreaKm2 != nil && !plateau.lod2Confirmed { found.append(.plateau(station.id)) }
                if let id = plateau.predates {
                    let milestone = byMilestone[id]
                    if milestone?.status != .opened || !plateau.fiscalYears.allSatisfy({ $0 <= (milestone?.year ?? 0) }) {
                        found.append(.plateau(station.id))
                    }
                    if !has("plateau:\(station.id)", "predates") { found.append(.pendingMissing("plateau:\(station.id)|predates")) }
                }
            }
            guard let mesh = station.mesh else {
                missingPosition = true
                continue
            }
            if SanyoPhase4Mesh.code(lat: mesh.lat, lon: mesh.lon) != mesh.station { found.append(.mesh(station.id)) }
            let required = SanyoPhase4Mesh.required(lat: mesh.lat, lon: mesh.lon, withinM: SanyoPhase4WiringSpec.mustFetchWithinM)
            if !Set(required).isSubset(of: Set(mesh.cells)) { found.append(.mesh(station.id)) }
            if Set(mesh.cells).count != mesh.cells.count { found.append(.mesh(station.id)) }
            for cell in mesh.extra where !SanyoPhase4Mesh.areNeighbours(cell, mesh.station) { found.append(.mesh("\(station.id)|\(cell)")) }
        }
        if missingPosition && !has("stations", "lat/lon") { found.append(.pendingMissing("stations|lat/lon")) }
    }

    // MARK: Pending

    private func checkPendingScopes(into found: inout [SanyoPhase4WiringProblem]) {
        let stationIDs = Set(stations.map(\.id))
        let depotIDs = Set(depots.map(\.id))
        let lineIDs = Set(regionalLines.map(\.id))
        let milestoneIDs = Set(milestones.map(\.id))
        var seen: Set<String> = []
        for item in pending {
            if !seen.insert("\(item.scope)|\(item.field)").inserted { found.append(.duplicate("pending:\(item.scope)|\(item.field)")) }
            let parts = item.scope.split(separator: ":", maxSplits: 1).map(String.init)
            let known: Bool
            switch parts.first ?? "" {
            case "station", "plateau": known = parts.count == 2 && stationIDs.contains(parts[1])
            case "depot": known = parts.count == 2 && depotIDs.contains(parts[1])
            case "line": known = parts.count == 2 && lineIDs.contains(parts[1])
            case "milestone": known = parts.count == 2 && milestoneIDs.contains(parts[1])
            case "stations", "game": known = parts.count == 1
            default: known = false
            }
            if !known || item.field.isEmpty || item.resolveWhen.isEmpty { found.append(.pendingUnknown("\(item.scope)|\(item.field)")) }
        }
    }
}
