// Decision 1491 (JAPAN-EXPANSION-TRACK-LEVEL-SPEC): the track level
// contract of Japan's three expansion regions, Nagoya Wave 1, Tokyo
// Wave 1+2 and Sanyo Phase 4 (`tools/japan-corridor/track_elevation_spec.json`):
// nine elevation tiers in whole centimetres, the vertical clearance one
// track needs over another by how the lower one takes its power, every
// station of the eighteen Nagoya and Tokyo lines on a tier, the stations
// where lines stand over one another, and the level a Shinkansen keeps on
// both sides of the four border portals.
//
// Data and checks only: nothing here lays track, changes
// ``RealTrackLevel`` or ``RealTrackLevel/declared``, a map pack, a save or
// GameCore. ``JapanExpansionTrackLevelChecker`` holds the tables to
// ``NagoyaWave1WiringSpec``, ``TokyoWave12WiringSpec`` and
// ``BorderPortalCatalog``; `JapanExpansionTrackLevelTests` holds them to
// the JSON row by row, and `tools/japan-corridor/track_elevation_contracts.py`
// checks the JSON and this file without Swift.

import Foundation
import GameCore

/// The level a track stands at, as the height of its rail above the
/// ground at the place, in whole centimetres.
enum ExpansionTrackElevationTier: String, Codable, Hashable, Sendable, CaseIterable {
    /// A shield tunnel or a deep station: the Toei Asakusa Line, the
    /// Sobu Line's Tokyo Station.
    case deepUnderground
    /// A cut-and-cover subway: the Higashiyama, Meijo, Ginza and
    /// Marunouchi Lines.
    case shallowUnderground
    /// Inside a long mountain or undersea tunnel, the rail at its portals'
    /// level: Shin-Tanna, Rokko, Shin-Kanmon.
    case mountainTunnel
    /// A tram in the street.
    case streetTram
    /// A line on its own way at ground level, an embankment or a shallow
    /// cutting.
    case atGrade
    /// A low viaduct or a first-floor platform: Hiroden's way into
    /// Hiroshima Station.
    case lowViaduct
    /// A city viaduct or a Shinkansen's.
    case standardViaduct
    /// The upper deck over another viaduct: the Chuo Line at Tokyo,
    /// Keikyu Kamata's third floor.
    case upperViaduct
    /// A bridge over the sea: Chubu Centrair's.
    case seaBridge

    var elevationCm: Int {
        switch self {
        case .deepUnderground: -2_200
        case .shallowUnderground: -1_100
        case .mountainTunnel: 0
        case .streetTram: 0
        case .atGrade: 0
        case .lowViaduct: 650
        case .standardViaduct: 950
        case .upperViaduct: 1_600
        case .seaBridge: 1_300
        }
    }

    /// Below the ground or inside a tunnel: a portal crossed in the open
    /// cannot be on one of these.
    var isEnclosed: Bool {
        switch self {
        case .deepUnderground, .shallowUnderground, .mountainTunnel: true
        case .streetTram, .atGrade, .lowViaduct, .standardViaduct, .upperViaduct, .seaBridge: false
        }
    }
}

/// How the lower of two crossing tracks takes its power, which sets how
/// far over it the upper one's rail must be.
enum TractionClearanceClass: String, Codable, Hashable, Sendable, CaseIterable {
    /// A 1,500 V DC or 25 kV AC wire.
    case overhead
    /// A third rail or a rubber-tyred guideway.
    case thirdRail
    /// A 600 V DC tram wire.
    case streetTram

    /// The least height of the upper rail over the lower, structure and
    /// contact system included.
    var minimumClearanceCm: Int {
        switch self {
        case .overhead: 600
        case .thirdRail: 500
        case .streetTram: 550
        }
    }
}

/// How sure a row is: its tier is public record (the height is the
/// tier's), or a template that waits for a survey and has a pending item.
enum TrackSurveyStatus: String, Codable, Hashable, Sendable, CaseIterable {
    case tierConfirmed
    case templateBaseline
}

/// A stretch of one line on one tier: the stations `from` through `to`
/// in the wiring spec's order, or, for a line with no wiring spec, the
/// place named (a station where `from` and `to` are the same).
struct TrackElevationSegment: Codable, Hashable, Sendable {
    var id: String
    var region: RegionID
    var lineID: String
    var from: String
    var to: String
    /// On the Marunouchi Line's Honancho branch.
    var branch: Bool
    var tier: ExpansionTrackElevationTier
    /// The other decks of a station on two levels (Keikyu Kamata).
    var deckTiers: [ExpansionTrackElevationTier]
    var surveyStatus: TrackSurveyStatus
}

/// A line at a station of a crossing, with the clearance class it needs
/// under whatever stands over it.
struct TrackLineReference: Codable, Hashable, Sendable {
    var lineID: String
    /// A station code for a wiring spec's line, the station's name
    /// otherwise.
    var station: String
    /// `both`, or `up` or `down` where a station's tracks are on two decks.
    var track: String
    var traction: TractionClearanceClass
}

/// One level of a crossing: lines side by side at one height (decision
/// 848), never over one another.
struct GradeSeparatedLevel: Codable, Hashable, Sendable {
    var tier: ExpansionTrackElevationTier
    var lines: [TrackLineReference]
}

/// A station where lines stand over one another, its levels from the top
/// down.
struct GradeSeparatedCrossing: Codable, Hashable, Sendable {
    var id: String
    var region: RegionID
    var surveyStatus: TrackSurveyStatus
    var levels: [GradeSeparatedLevel]
}

/// The level a Shinkansen keeps on each side of a border portal.
struct PortalElevationAnchor: Codable, Hashable, Sendable {
    var portalID: String
    var fromRegion: RegionID
    var toRegion: RegionID
    var systemID: String
    var lineID: String
    var tunnelSectionID: String?
    var fromSideTier: ExpansionTrackElevationTier
    var toSideTier: ExpansionTrackElevationTier
    var surveyStatus: TrackSurveyStatus
}

/// A line outside the Nagoya and Tokyo wiring specs that a crossing or a
/// portal needs. `provisional` until a map pack names it; one that is not
/// must belong to a system a border portal names.
struct ExternalTrackLine: Codable, Hashable, Sendable {
    var lineID: String
    var traction: TractionClearanceClass
    var provisional: Bool
}

enum TrackElevationPendingScope: String, Codable, Hashable, Sendable, CaseIterable {
    case segment
    case crossing
    case portal
    case general
}

/// Something not yet measured: every template row has one, by its id.
struct TrackElevationPending: Codable, Hashable, Sendable {
    var id: String
    var scope: TrackElevationPendingScope
}

enum JapanExpansionTrackLevelSpec {
    /// The four Shinkansen portals of the three regions.
    static let requiredPortals = ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]
    static let minimumCrossings = 12

    static let externalLines: [ExternalTrackLine] = [
        external("tokaidoshinkansen:TK", .overhead, provisional: false),
        external("sanyoshinkansen:SYK", .overhead, provisional: false),
        external("hiroden:city", .streetTram, provisional: true),
        external("okaden:higashiyama", .streetTram, provisional: true),
        external("jrwest:sanyo-okayama", .overhead, provisional: true),
        external("jrwest:sanyo-hiroshima", .overhead, provisional: true),
        external("kobesubway:S", .overhead, provisional: true),
        external("twr:R", .overhead, provisional: true),
    ]

    static let segments: [TrackElevationSegment] = [
        seg("meitetsu:TA|NH36", .jpNagoya, "meitetsu:TA", "NH36", "NH36", .shallowUnderground, .tierConfirmed),
        seg("meitetsu:TA|NH34..TA07", .jpNagoya, "meitetsu:TA", "NH34", "TA07", .atGrade, .templateBaseline),
        seg("meitetsu:TA|TA09", .jpNagoya, "meitetsu:TA", "TA09", "TA09", .standardViaduct, .templateBaseline),
        seg("meitetsu:TA|TA10..TA16", .jpNagoya, "meitetsu:TA", "TA10", "TA16", .atGrade, .templateBaseline),
        seg("meitetsu:TA|TA22..TA23", .jpNagoya, "meitetsu:TA", "TA22", "TA23", .standardViaduct, .templateBaseline),
        seg("meitetsu:TA|TA24", .jpNagoya, "meitetsu:TA", "TA24", "TA24", .seaBridge, .templateBaseline),
        seg("jrcentral:CA|CA42..CA61", .jpNagoya, "jrcentral:CA", "CA42", "CA61", .atGrade, .templateBaseline),
        seg("jrcentral:CA|CA66", .jpNagoya, "jrcentral:CA", "CA66", "CA66", .atGrade, .tierConfirmed),
        seg("jrcentral:CA|CA68", .jpNagoya, "jrcentral:CA", "CA68", "CA68", .standardViaduct, .tierConfirmed),
        seg("jrcentral:CA|CA71", .jpNagoya, "jrcentral:CA", "CA71", "CA71", .atGrade, .templateBaseline),
        seg("jrcentral:CA|CA72..CA74", .jpNagoya, "jrcentral:CA", "CA72", "CA74", .standardViaduct, .templateBaseline),
        seg("jrcentral:CF|CF00", .jpNagoya, "jrcentral:CF", "CF00", "CF00", .standardViaduct, .tierConfirmed),
        seg("jrcentral:CF|CF01", .jpNagoya, "jrcentral:CF", "CF01", "CF01", .atGrade, .tierConfirmed),
        seg("jrcentral:CF|CF02", .jpNagoya, "jrcentral:CF", "CF02", "CF02", .standardViaduct, .templateBaseline),
        seg("jrcentral:CF|CF03", .jpNagoya, "jrcentral:CF", "CF03", "CF03", .atGrade, .templateBaseline),
        seg("jrcentral:CF|CF04", .jpNagoya, "jrcentral:CF", "CF04", "CF04", .standardViaduct, .templateBaseline),
        seg("jrcentral:CF|CF05", .jpNagoya, "jrcentral:CF", "CF05", "CF05", .atGrade, .templateBaseline),
        seg("jrcentral:CF|CF06", .jpNagoya, "jrcentral:CF", "CF06", "CF06", .standardViaduct, .templateBaseline),
        seg("jrcentral:CF|CF07..CF12", .jpNagoya, "jrcentral:CF", "CF07", "CF12", .atGrade, .templateBaseline),
        seg("kintetsu:E|E01", .jpNagoya, "kintetsu:E", "E01", "E01", .shallowUnderground, .tierConfirmed),
        seg("kintetsu:E|E08..E17", .jpNagoya, "kintetsu:E", "E08", "E17", .atGrade, .templateBaseline),
        seg("kintetsu:E|E21", .jpNagoya, "kintetsu:E", "E21", "E21", .standardViaduct, .templateBaseline),
        seg("kintetsu:E|E24..E39", .jpNagoya, "kintetsu:E", "E24", "E39", .atGrade, .templateBaseline),
        seg("nagoyasubway:H|H01..H04", .jpNagoya, "nagoyasubway:H", "H01", "H04", .shallowUnderground, .tierConfirmed),
        seg("nagoyasubway:H|H08", .jpNagoya, "nagoyasubway:H", "H08", "H08", .deepUnderground, .templateBaseline),
        seg("nagoyasubway:H|H09..H18", .jpNagoya, "nagoyasubway:H", "H09", "H18", .shallowUnderground, .tierConfirmed),
        seg("nagoyasubway:H|H20..H22", .jpNagoya, "nagoyasubway:H", "H20", "H22", .standardViaduct, .templateBaseline),
        seg("nagoyasubway:M|M01..M03", .jpNagoya, "nagoyasubway:M", "M01", "M03", .shallowUnderground, .tierConfirmed),
        seg("nagoyasubway:M|M05", .jpNagoya, "nagoyasubway:M", "M05", "M05", .deepUnderground, .templateBaseline),
        seg("nagoyasubway:M|M06..M13", .jpNagoya, "nagoyasubway:M", "M06", "M13", .shallowUnderground, .tierConfirmed),
        seg("nagoyasubway:M|M17", .jpNagoya, "nagoyasubway:M", "M17", "M17", .deepUnderground, .templateBaseline),
        seg("nagoyasubway:M|M18..M23", .jpNagoya, "nagoyasubway:M", "M18", "M23", .shallowUnderground, .tierConfirmed),
        seg("aonami:AN|AN01..AN11", .jpNagoya, "aonami:AN", "AN01", "AN11", .standardViaduct, .templateBaseline),
        seg("jreast:JY|JY01..JY04", .jpTokyo, "jreast:JY", "JY01", "JY04", .standardViaduct, .tierConfirmed),
        seg("jreast:JY|JY05..JY19", .jpTokyo, "jreast:JY", "JY05", "JY19", .atGrade, .templateBaseline),
        seg("jreast:JY|JY20", .jpTokyo, "jreast:JY", "JY20", "JY20", .standardViaduct, .tierConfirmed),
        seg("jreast:JY|JY21..JY27", .jpTokyo, "jreast:JY", "JY21", "JY27", .atGrade, .templateBaseline),
        seg("jreast:JY|JY28..JY30", .jpTokyo, "jreast:JY", "JY28", "JY30", .standardViaduct, .tierConfirmed),
        seg("jreast:JK|JK01..JK05", .jpTokyo, "jreast:JK", "JK01", "JK05", .atGrade, .templateBaseline),
        seg("jreast:JK|JK06..JK11", .jpTokyo, "jreast:JK", "JK06", "JK11", .standardViaduct, .templateBaseline),
        seg("jreast:JK|JK12..JK22", .jpTokyo, "jreast:JK", "JK12", "JK22", .atGrade, .templateBaseline),
        seg("jreast:JK|JK23..JK29", .jpTokyo, "jreast:JK", "JK23", "JK29", .standardViaduct, .tierConfirmed),
        seg("jreast:JK|JK30..JK37", .jpTokyo, "jreast:JK", "JK30", "JK37", .atGrade, .templateBaseline),
        seg("jreast:JK|JK38", .jpTokyo, "jreast:JK", "JK38", "JK38", .standardViaduct, .tierConfirmed),
        seg("jreast:JK|JK39..JK47", .jpTokyo, "jreast:JK", "JK39", "JK47", .atGrade, .templateBaseline),
        seg("jreast:JC|JC01", .jpTokyo, "jreast:JC", "JC01", "JC01", .upperViaduct, .tierConfirmed),
        seg("jreast:JC|JC02", .jpTokyo, "jreast:JC", "JC02", "JC02", .standardViaduct, .tierConfirmed),
        seg("jreast:JC|JC03..JC06", .jpTokyo, "jreast:JC", "JC03", "JC06", .atGrade, .templateBaseline),
        seg("jreast:JC|JC07..JC15", .jpTokyo, "jreast:JC", "JC07", "JC15", .standardViaduct, .templateBaseline),
        seg("jreast:JC|JC16..JC24", .jpTokyo, "jreast:JC", "JC16", "JC24", .atGrade, .templateBaseline),
        seg("jreast:JT|JT01..JT02", .jpTokyo, "jreast:JT", "JT01", "JT02", .standardViaduct, .tierConfirmed),
        seg("jreast:JT|JT03..JT05", .jpTokyo, "jreast:JT", "JT03", "JT05", .atGrade, .tierConfirmed),
        seg("metro:G|G01", .jpTokyo, "metro:G", "G01", "G01", .upperViaduct, .tierConfirmed),
        seg("metro:G|G02..G19", .jpTokyo, "metro:G", "G02", "G19", .shallowUnderground, .tierConfirmed),
        seg("metro:M|M01..M11", .jpTokyo, "metro:M", "M01", "M11", .shallowUnderground, .tierConfirmed),
        seg("metro:M|M12", .jpTokyo, "metro:M", "M12", "M12", .lowViaduct, .templateBaseline),
        seg("metro:M|M13..M21", .jpTokyo, "metro:M", "M13", "M21", .shallowUnderground, .tierConfirmed),
        seg("metro:M|M22", .jpTokyo, "metro:M", "M22", "M22", .lowViaduct, .templateBaseline),
        seg("metro:M|M23", .jpTokyo, "metro:M", "M23", "M23", .atGrade, .templateBaseline),
        seg("metro:M|M24..M25", .jpTokyo, "metro:M", "M24", "M25", .shallowUnderground, .tierConfirmed),
        seg("metro:M|m03..m06", .jpTokyo, "metro:M", "m03", "m06", .shallowUnderground, .tierConfirmed, branch: true),
        seg("toei:A|A01..A20", .jpTokyo, "toei:A", "A01", "A20", .deepUnderground, .templateBaseline),
        seg("keikyu:KK|KK00", .jpTokyo, "keikyu:KK", "KK00", "KK00", .deepUnderground, .templateBaseline),
        seg("keikyu:KK|KK01", .jpTokyo, "keikyu:KK", "KK01", "KK01", .lowViaduct, .templateBaseline),
        seg("keikyu:KK|KK02", .jpTokyo, "keikyu:KK", "KK02", "KK02", .atGrade, .templateBaseline),
        seg("keikyu:KK|KK03..KK10", .jpTokyo, "keikyu:KK", "KK03", "KK10", .standardViaduct, .templateBaseline),
        seg("keikyu:KK|KK11", .jpTokyo, "keikyu:KK", "KK11", "KK11", .standardViaduct, .tierConfirmed, decks: [.upperViaduct]),
        seg("keikyu:KK|KK18..KK20", .jpTokyo, "keikyu:KK", "KK18", "KK20", .standardViaduct, .templateBaseline),
        seg("keikyu:KK|KK21..KK30", .jpTokyo, "keikyu:KK", "KK21", "KK30", .atGrade, .templateBaseline),
        seg("keikyu:KK|KK31", .jpTokyo, "keikyu:KK", "KK31", "KK31", .standardViaduct, .templateBaseline),
        seg("keikyu:KK-airport|KK12", .jpTokyo, "keikyu:KK-airport", "KK12", "KK12", .standardViaduct, .templateBaseline),
        seg("keikyu:KK-airport|KK13", .jpTokyo, "keikyu:KK-airport", "KK13", "KK13", .shallowUnderground, .templateBaseline),
        seg("keikyu:KK-airport|KK14", .jpTokyo, "keikyu:KK-airport", "KK14", "KK14", .atGrade, .templateBaseline),
        seg("keikyu:KK-airport|KK15..KK17", .jpTokyo, "keikyu:KK-airport", "KK15", "KK17", .deepUnderground, .templateBaseline),
        seg("jreast:JO|JO19..JO18", .jpTokyo, "jreast:JO", "JO19", "JO18", .deepUnderground, .tierConfirmed),
        seg("jreast:JO|JO17..JO09", .jpTokyo, "jreast:JO", "JO17", "JO09", .atGrade, .templateBaseline),
        seg("tokyu:TY|TY01", .jpTokyo, "tokyu:TY", "TY01", "TY01", .deepUnderground, .tierConfirmed),
        seg("tokyu:TY|TY02", .jpTokyo, "tokyu:TY", "TY02", "TY02", .atGrade, .templateBaseline),
        seg("tokyu:TY|TY03..TY06", .jpTokyo, "tokyu:TY", "TY03", "TY06", .standardViaduct, .templateBaseline),
        seg("tokyu:TY|TY07", .jpTokyo, "tokyu:TY", "TY07", "TY07", .atGrade, .templateBaseline),
        seg("tokyu:TY|TY08..TY09", .jpTokyo, "tokyu:TY", "TY08", "TY09", .shallowUnderground, .templateBaseline),
        seg("tokyu:TY|TY10..TY19", .jpTokyo, "tokyu:TY", "TY10", "TY19", .atGrade, .templateBaseline),
        seg("tokyu:TY|TY20", .jpTokyo, "tokyu:TY", "TY20", "TY20", .shallowUnderground, .templateBaseline),
        seg("tokyu:TY|TY21", .jpTokyo, "tokyu:TY", "TY21", "TY21", .deepUnderground, .templateBaseline),
        seg("tokaidoshinkansen:TK|東京", .jpTokyo, "tokaidoshinkansen:TK", "東京", "東京", .standardViaduct, .tierConfirmed),
        seg("tokaidoshinkansen:TK|品川", .jpTokyo, "tokaidoshinkansen:TK", "品川", "品川", .atGrade, .tierConfirmed),
        seg("tokaido-shin-tanna-tunnel", .jpNagoya, "tokaidoshinkansen:TK", "熱海", "三島", .mountainTunnel, .tierConfirmed),
        seg("portal-tokaido-central-open", .jpNagoya, "tokaidoshinkansen:TK", "米原", "岐阜羽島", .atGrade, .templateBaseline),
        seg("tokaidoshinkansen:TK|名古屋", .jpNagoya, "tokaidoshinkansen:TK", "名古屋", "名古屋", .standardViaduct, .tierConfirmed),
        seg("sanyo-rokko-tunnel", .jpKansai, "sanyoshinkansen:SYK", "新神戸", "新大阪", .mountainTunnel, .tierConfirmed),
        seg("sanyoshinkansen:SYK|新神戸", .jpKansai, "sanyoshinkansen:SYK", "新神戸", "新神戸", .standardViaduct, .tierConfirmed),
        seg("sanyo-kobe-tunnel", .jpSanyo, "sanyoshinkansen:SYK", "新神戸", "西明石", .mountainTunnel, .tierConfirmed),
        seg("sanyoshinkansen:SYK|岡山", .jpSanyo, "sanyoshinkansen:SYK", "岡山", "岡山", .standardViaduct, .tierConfirmed),
        seg("sanyoshinkansen:SYK|広島", .jpSanyo, "sanyoshinkansen:SYK", "広島", "広島", .upperViaduct, .templateBaseline),
        seg("sanyo-iwakuni-tunnel", .fukuoka, "sanyoshinkansen:SYK", "新岩国", "広島", .mountainTunnel, .tierConfirmed),
        seg("sanyo-shin-kanmon-tunnel", .fukuoka, "sanyoshinkansen:SYK", "新下関", "小倉", .mountainTunnel, .tierConfirmed),
        seg("hiroden:city|広島駅", .jpSanyo, "hiroden:city", "広島駅", "広島駅", .lowViaduct, .templateBaseline),
        seg("hiroden:city|広島駅..稲荷町", .jpSanyo, "hiroden:city", "広島駅", "稲荷町", .streetTram, .templateBaseline),
        seg("hiroden:city|稲荷町..紙屋町東", .jpSanyo, "hiroden:city", "稲荷町", "紙屋町東", .streetTram, .tierConfirmed),
        seg("okaden:higashiyama|岡山駅前..東山", .jpSanyo, "okaden:higashiyama", "岡山駅前", "東山・おかでんミュージアム駅", .streetTram, .tierConfirmed),
        seg("jrwest:sanyo-okayama|岡山", .jpSanyo, "jrwest:sanyo-okayama", "岡山", "岡山", .atGrade, .tierConfirmed),
        seg("jrwest:sanyo-hiroshima|広島", .jpSanyo, "jrwest:sanyo-hiroshima", "広島", "広島", .atGrade, .tierConfirmed),
        seg("kobesubway:S|新神戸", .jpKansai, "kobesubway:S", "新神戸", "新神戸", .deepUnderground, .templateBaseline),
        seg("twr:R|大井町", .jpTokyo, "twr:R", "大井町", "大井町", .deepUnderground, .templateBaseline),
    ]

    static let crossings: [GradeSeparatedCrossing] = [
        crossing("nagoya-station", .jpNagoya, .templateBaseline, [
            level(.standardViaduct, [ref("jrcentral:CA", "CA68", .overhead), ref("jrcentral:CF", "CF00", .overhead), ref("aonami:AN", "AN01", .overhead), ref("tokaidoshinkansen:TK", "名古屋", .overhead)]),
            level(.shallowUnderground, [ref("meitetsu:TA", "NH36", .overhead), ref("kintetsu:E", "E01", .overhead)]),
            level(.deepUnderground, [ref("nagoyasubway:H", "H08", .thirdRail)]),
        ]),
        crossing("kanayama", .jpNagoya, .templateBaseline, [
            level(.atGrade, [ref("jrcentral:CA", "CA66", .overhead), ref("jrcentral:CF", "CF01", .overhead), ref("meitetsu:TA", "NH34", .overhead)]),
            level(.shallowUnderground, [ref("nagoyasubway:M", "M01", .thirdRail)]),
        ]),
        crossing("sakae", .jpNagoya, .templateBaseline, [
            level(.shallowUnderground, [ref("nagoyasubway:H", "H10", .thirdRail)]),
            level(.deepUnderground, [ref("nagoyasubway:M", "M05", .thirdRail)]),
        ]),
        crossing("chikusa", .jpNagoya, .templateBaseline, [
            level(.atGrade, [ref("jrcentral:CF", "CF03", .overhead)]),
            level(.shallowUnderground, [ref("nagoyasubway:H", "H12", .thirdRail)]),
        ]),
        crossing("ozone", .jpNagoya, .templateBaseline, [
            level(.standardViaduct, [ref("jrcentral:CF", "CF04", .overhead)]),
            level(.shallowUnderground, [ref("nagoyasubway:M", "M12", .thirdRail)]),
        ]),
        crossing("motoyama", .jpNagoya, .templateBaseline, [
            level(.shallowUnderground, [ref("nagoyasubway:H", "H16", .thirdRail)]),
            level(.deepUnderground, [ref("nagoyasubway:M", "M17", .thirdRail)]),
        ]),
        crossing("tokyo-station", .jpTokyo, .tierConfirmed, [
            level(.upperViaduct, [ref("jreast:JC", "JC01", .overhead)]),
            level(.standardViaduct, [ref("jreast:JY", "JY01", .overhead), ref("jreast:JK", "JK26", .overhead), ref("jreast:JT", "JT01", .overhead), ref("tokaidoshinkansen:TK", "東京", .overhead)]),
            level(.shallowUnderground, [ref("metro:M", "M17", .thirdRail)]),
            level(.deepUnderground, [ref("jreast:JO", "JO19", .overhead)]),
        ]),
        crossing("shinagawa", .jpTokyo, .templateBaseline, [
            level(.lowViaduct, [ref("keikyu:KK", "KK01", .overhead)]),
            level(.atGrade, [ref("jreast:JY", "JY25", .overhead), ref("jreast:JK", "JK20", .overhead), ref("jreast:JT", "JT03", .overhead), ref("jreast:JO", "JO17", .overhead), ref("tokaidoshinkansen:TK", "品川", .overhead)]),
        ]),
        crossing("keikyu-kamata", .jpTokyo, .tierConfirmed, [
            level(.upperViaduct, [ref("keikyu:KK", "KK11", .overhead, track: "down")]),
            level(.standardViaduct, [ref("keikyu:KK", "KK11", .overhead, track: "up")]),
        ]),
        crossing("oimachi", .jpTokyo, .templateBaseline, [
            level(.atGrade, [ref("jreast:JK", "JK19", .overhead)]),
            level(.deepUnderground, [ref("twr:R", "大井町", .overhead)]),
        ]),
        crossing("shibuya", .jpTokyo, .tierConfirmed, [
            level(.upperViaduct, [ref("metro:G", "G01", .thirdRail)]),
            level(.standardViaduct, [ref("jreast:JY", "JY20", .overhead)]),
            level(.deepUnderground, [ref("tokyu:TY", "TY01", .overhead)]),
        ]),
        crossing("yotsuya", .jpTokyo, .templateBaseline, [
            level(.lowViaduct, [ref("metro:M", "M12", .thirdRail)]),
            level(.atGrade, [ref("jreast:JC", "JC04", .overhead)]),
        ]),
        crossing("shinjuku", .jpTokyo, .tierConfirmed, [
            level(.atGrade, [ref("jreast:JY", "JY17", .overhead), ref("jreast:JC", "JC05", .overhead)]),
            level(.shallowUnderground, [ref("metro:M", "M08", .thirdRail)]),
        ]),
        crossing("yokohama", .jpTokyo, .templateBaseline, [
            level(.atGrade, [ref("jreast:JK", "JK12", .overhead), ref("jreast:JT", "JT05", .overhead), ref("jreast:JO", "JO13", .overhead)]),
            level(.deepUnderground, [ref("tokyu:TY", "TY21", .overhead)]),
        ]),
        crossing("shin-kobe", .jpKansai, .templateBaseline, [
            level(.standardViaduct, [ref("sanyoshinkansen:SYK", "新神戸", .overhead)]),
            level(.deepUnderground, [ref("kobesubway:S", "新神戸", .overhead)]),
        ]),
        crossing("okayama", .jpSanyo, .templateBaseline, [
            level(.standardViaduct, [ref("sanyoshinkansen:SYK", "岡山", .overhead)]),
            level(.atGrade, [ref("jrwest:sanyo-okayama", "岡山", .overhead)]),
        ]),
        crossing("hiroshima", .jpSanyo, .templateBaseline, [
            level(.upperViaduct, [ref("sanyoshinkansen:SYK", "広島", .overhead)]),
            level(.lowViaduct, [ref("hiroden:city", "広島駅", .streetTram)]),
            level(.atGrade, [ref("jrwest:sanyo-hiroshima", "広島", .overhead)]),
        ]),
    ]

    static let portalAnchors: [PortalElevationAnchor] = [
        anchor("portal-tokaido-east", .jpNagoya, .jpTokyo, "tokaidoshinkansen", "tokaidoshinkansen:TK", tunnel: "tokaido-shin-tanna-tunnel", .mountainTunnel, .mountainTunnel, .tierConfirmed),
        anchor("portal-tokaido-central", .jpKansai, .jpNagoya, "tokaidoshinkansen", "tokaidoshinkansen:TK", tunnel: nil, .atGrade, .atGrade, .templateBaseline),
        anchor("portal-sanyo-kansai", .jpSanyo, .jpKansai, "sanyoshinkansen", "sanyoshinkansen:SYK", tunnel: "sanyo-kobe-tunnel", .mountainTunnel, .mountainTunnel, .tierConfirmed),
        anchor("portal-kanmon", .fukuoka, .jpSanyo, "sanyoshinkansen", "sanyoshinkansen:SYK", tunnel: "sanyo-iwakuni-tunnel", .mountainTunnel, .mountainTunnel, .templateBaseline),
    ]

    static let pendingItems: [TrackElevationPending] = [
        pending("meitetsu:TA|NH34..TA07", .segment),
        pending("meitetsu:TA|TA09", .segment),
        pending("meitetsu:TA|TA10..TA16", .segment),
        pending("meitetsu:TA|TA22..TA23", .segment),
        pending("meitetsu:TA|TA24", .segment),
        pending("jrcentral:CA|CA42..CA61", .segment),
        pending("jrcentral:CA|CA71", .segment),
        pending("jrcentral:CA|CA72..CA74", .segment),
        pending("jrcentral:CF|CF02", .segment),
        pending("jrcentral:CF|CF03", .segment),
        pending("jrcentral:CF|CF04", .segment),
        pending("jrcentral:CF|CF05", .segment),
        pending("jrcentral:CF|CF06", .segment),
        pending("jrcentral:CF|CF07..CF12", .segment),
        pending("kintetsu:E|E08..E17", .segment),
        pending("kintetsu:E|E21", .segment),
        pending("kintetsu:E|E24..E39", .segment),
        pending("nagoyasubway:H|H08", .segment),
        pending("nagoyasubway:H|H20..H22", .segment),
        pending("nagoyasubway:M|M05", .segment),
        pending("nagoyasubway:M|M17", .segment),
        pending("aonami:AN|AN01..AN11", .segment),
        pending("jreast:JY|JY05..JY19", .segment),
        pending("jreast:JY|JY21..JY27", .segment),
        pending("jreast:JK|JK01..JK05", .segment),
        pending("jreast:JK|JK06..JK11", .segment),
        pending("jreast:JK|JK12..JK22", .segment),
        pending("jreast:JK|JK30..JK37", .segment),
        pending("jreast:JK|JK39..JK47", .segment),
        pending("jreast:JC|JC03..JC06", .segment),
        pending("jreast:JC|JC07..JC15", .segment),
        pending("jreast:JC|JC16..JC24", .segment),
        pending("metro:M|M12", .segment),
        pending("metro:M|M22", .segment),
        pending("metro:M|M23", .segment),
        pending("toei:A|A01..A20", .segment),
        pending("keikyu:KK|KK00", .segment),
        pending("keikyu:KK|KK01", .segment),
        pending("keikyu:KK|KK02", .segment),
        pending("keikyu:KK|KK03..KK10", .segment),
        pending("keikyu:KK|KK18..KK20", .segment),
        pending("keikyu:KK|KK21..KK30", .segment),
        pending("keikyu:KK|KK31", .segment),
        pending("keikyu:KK-airport|KK12", .segment),
        pending("keikyu:KK-airport|KK13", .segment),
        pending("keikyu:KK-airport|KK14", .segment),
        pending("keikyu:KK-airport|KK15..KK17", .segment),
        pending("jreast:JO|JO17..JO09", .segment),
        pending("tokyu:TY|TY02", .segment),
        pending("tokyu:TY|TY03..TY06", .segment),
        pending("tokyu:TY|TY07", .segment),
        pending("tokyu:TY|TY08..TY09", .segment),
        pending("tokyu:TY|TY10..TY19", .segment),
        pending("tokyu:TY|TY20", .segment),
        pending("tokyu:TY|TY21", .segment),
        pending("portal-tokaido-central-open", .segment),
        pending("sanyoshinkansen:SYK|広島", .segment),
        pending("hiroden:city|広島駅", .segment),
        pending("hiroden:city|広島駅..稲荷町", .segment),
        pending("kobesubway:S|新神戸", .segment),
        pending("twr:R|大井町", .segment),
        pending("nagoya-station", .crossing),
        pending("kanayama", .crossing),
        pending("sakae", .crossing),
        pending("chikusa", .crossing),
        pending("ozone", .crossing),
        pending("motoyama", .crossing),
        pending("shinagawa", .crossing),
        pending("oimachi", .crossing),
        pending("yotsuya", .crossing),
        pending("yokohama", .crossing),
        pending("shin-kobe", .crossing),
        pending("okayama", .crossing),
        pending("hiroshima", .crossing),
        pending("portal-tokaido-central", .portal),
        pending("portal-kanmon", .portal),
        pending("keikyu-shinagawa-ground-level", .general),
        pending("marunouchi-kanda-river-bridge", .general),
        pending("okaden-station-plaza", .general),
        pending("nagoya-sakuradori", .general),
        pending("portal-hokuriku-south", .general),
        pending("game-crossing-clearance-8m", .general),
    ]

    /// How far the upper rail is over the lower one.
    static func verticalClearanceCm(upper: ExpansionTrackElevationTier, lower: ExpansionTrackElevationTier) -> Int {
        upper.elevationCm - lower.elevationCm
    }

    /// The clearance a level needs over it: the largest of its lines'.
    static func requiredClearanceCm(under level: GradeSeparatedLevel) -> Int? {
        level.lines.map(\.traction.minimumClearanceCm).max()
    }

    /// What is wrong with a crossing's levels alone: fewer than two, an
    /// empty one, two at one height, out of order, or too close.
    static func clearanceProblems(in crossing: GradeSeparatedCrossing) -> [JapanExpansionTrackLevelProblem] {
        var found: [JapanExpansionTrackLevelProblem] = []
        if crossing.levels.count < 2 { found.append(.tooFewLevels(crossing: crossing.id)) }
        for level in crossing.levels where level.lines.isEmpty {
            found.append(.emptyLevel(crossing: crossing.id, tier: level.tier))
        }
        var heights: Set<Int> = []
        for level in crossing.levels where !heights.insert(level.tier.elevationCm).inserted {
            found.append(.collision(crossing: crossing.id, tier: level.tier))
        }
        for (upper, lower) in zip(crossing.levels, crossing.levels.dropFirst()) {
            let clearance = verticalClearanceCm(upper: upper.tier, lower: lower.tier)
            guard clearance != 0 else { continue }
            if clearance < 0 {
                found.append(.levelsOutOfOrder(crossing: crossing.id, upper: upper.tier, lower: lower.tier))
            } else if let required = requiredClearanceCm(under: lower), clearance < required {
                found.append(.insufficientClearance(crossing: crossing.id, upper: upper.tier, lower: lower.tier, clearanceCm: clearance, requiredCm: required))
            }
        }
        return found
    }

    static func isClearanceSafe(crossing: GradeSeparatedCrossing) -> Bool {
        clearanceProblems(in: crossing).isEmpty
    }

    /// Everything that disagrees with the wiring specs, the portal
    /// catalog or the rules; empty when the tables hold.
    static func validateAgainstWiringSpecs() -> [JapanExpansionTrackLevelProblem] {
        JapanExpansionTrackLevelChecker().problems()
    }

    private static func external(_ lineID: String, _ traction: TractionClearanceClass, provisional: Bool) -> ExternalTrackLine {
        ExternalTrackLine(lineID: lineID, traction: traction, provisional: provisional)
    }

    private static func seg(
        _ id: String, _ region: RegionID, _ lineID: String, _ from: String, _ to: String,
        _ tier: ExpansionTrackElevationTier, _ status: TrackSurveyStatus,
        branch: Bool = false, decks: [ExpansionTrackElevationTier] = []
    ) -> TrackElevationSegment {
        TrackElevationSegment(id: id, region: region, lineID: lineID, from: from, to: to, branch: branch, tier: tier, deckTiers: decks, surveyStatus: status)
    }

    private static func ref(_ lineID: String, _ station: String, _ traction: TractionClearanceClass, track: String = "both") -> TrackLineReference {
        TrackLineReference(lineID: lineID, station: station, track: track, traction: traction)
    }

    private static func level(_ tier: ExpansionTrackElevationTier, _ lines: [TrackLineReference]) -> GradeSeparatedLevel {
        GradeSeparatedLevel(tier: tier, lines: lines)
    }

    private static func crossing(_ id: String, _ region: RegionID, _ status: TrackSurveyStatus, _ levels: [GradeSeparatedLevel]) -> GradeSeparatedCrossing {
        GradeSeparatedCrossing(id: id, region: region, surveyStatus: status, levels: levels)
    }

    private static func anchor(
        _ portalID: String, _ from: RegionID, _ to: RegionID, _ systemID: String, _ lineID: String, tunnel: String?,
        _ fromSide: ExpansionTrackElevationTier, _ toSide: ExpansionTrackElevationTier, _ status: TrackSurveyStatus
    ) -> PortalElevationAnchor {
        PortalElevationAnchor(
            portalID: portalID, fromRegion: from, toRegion: to, systemID: systemID, lineID: lineID, tunnelSectionID: tunnel,
            fromSideTier: fromSide, toSideTier: toSide, surveyStatus: status
        )
    }

    private static func pending(_ id: String, _ scope: TrackElevationPendingScope) -> TrackElevationPending {
        TrackElevationPending(id: id, scope: scope)
    }
}

// MARK: - Checks

enum JapanExpansionTrackLevelProblem: Hashable, Sendable {
    /// A line in neither wiring spec nor ``JapanExpansionTrackLevelSpec/externalLines``.
    case unknownLine(String)
    /// A station code the line's wiring spec does not have.
    case unknownStation(line: String, station: String)
    /// Two rows with one id, or an external line with a wiring spec's id.
    case duplicateID(String)
    /// A segment whose ends are not on its line, or run backwards.
    case segmentRange(String)
    /// A wiring spec line's stations (or its branch's) not covered once
    /// each, in order, by its segments.
    case coverage(line: String, branch: Bool)
    /// A row in a region its line is not in.
    case wrongRegion(String)
    /// A line's clearance class is not the one its wiring spec's traction gives.
    case tractionMismatch(line: String, stated: TractionClearanceClass, expected: TractionClearanceClass)
    /// A crossing puts a line's station on a tier its segments do not.
    case crossingTierMismatch(crossing: String, line: String, station: String)
    case tooFewLevels(crossing: String)
    case emptyLevel(crossing: String, tier: ExpansionTrackElevationTier)
    /// Two levels of a crossing at one height.
    case collision(crossing: String, tier: ExpansionTrackElevationTier)
    case levelsOutOfOrder(crossing: String, upper: ExpansionTrackElevationTier, lower: ExpansionTrackElevationTier)
    case insufficientClearance(crossing: String, upper: ExpansionTrackElevationTier, lower: ExpansionTrackElevationTier, clearanceCm: Int, requiredCm: Int)
    case tooFewCrossings(Int)
    /// A required portal with no anchor, or an anchor the catalog does not have.
    case portalMissing(String)
    /// An anchor's regions, system, line or tunnel differ from the catalog's.
    case portalMismatch(String)
    /// A portal's two sides on different tiers.
    case portalStep(String)
    /// A tunnel portal not inside its tunnel's segment, or an open one enclosed.
    case portalTunnel(String)
    /// A template row with no pending item.
    case pendingMissing(String)
    /// A pending item for a row that is not a template.
    case pendingDangling(String)
    /// An external line marked settled whose system no portal names.
    case externalNotProvisional(String)
}

/// Holds the track level tables to the wiring specs and the portal
/// catalog. Every input can be replaced, so a test can break one.
struct JapanExpansionTrackLevelChecker: Sendable {
    var segments = JapanExpansionTrackLevelSpec.segments
    var crossings = JapanExpansionTrackLevelSpec.crossings
    var portalAnchors = JapanExpansionTrackLevelSpec.portalAnchors
    var externalLines = JapanExpansionTrackLevelSpec.externalLines
    var pendingItems = JapanExpansionTrackLevelSpec.pendingItems
    var nagoyaLines = NagoyaWave1WiringSpec.lines
    var tokyoLines = TokyoWave12WiringSpec.lines
    var portalCatalog = BorderPortalCatalog.japan

    /// A wiring spec line as the checks see it.
    private struct SpecLine {
        var region: RegionID
        var main: [String]
        var branch: [String]
        var extra: [String]
        var traction: TractionClearanceClass?
    }

    private var specLines: [String: SpecLine] {
        var lines: [String: SpecLine] = [:]
        for line in nagoyaLines {
            let traction: TractionClearanceClass = line.traction.collection == .overhead ? .overhead : .thirdRail
            lines[line.id] = SpecLine(region: .jpNagoya, main: line.stations.map(\.code), branch: [], extra: [], traction: traction)
        }
        for line in tokyoLines {
            let traction = line.traction.map { $0.collection == .overhead ? TractionClearanceClass.overhead : .thirdRail }
            lines[line.id] = SpecLine(
                region: .jpTokyo, main: line.stations.map(\.code), branch: line.branch.map(\.code),
                extra: [line.joins, line.branchJoins].compactMap { $0 }, traction: traction
            )
        }
        return lines
    }

    func problems() -> [JapanExpansionTrackLevelProblem] {
        var found: [JapanExpansionTrackLevelProblem] = []
        let spec = specLines
        let external = Dictionary(externalLines.map { ($0.lineID, $0) }, uniquingKeysWith: { first, _ in first })
        let portalSystems = Set(portalCatalog.flatMap(\.systemIDs))

        for line in externalLines {
            if spec[line.lineID] != nil { found.append(.duplicateID(line.lineID)) }
            let system = String(line.lineID.split(separator: ":", maxSplits: 1).first ?? "")
            if !line.provisional, !portalSystems.contains(system) { found.append(.externalNotProvisional(line.lineID)) }
        }
        let idLists: [[String]] = [
            externalLines.map(\.lineID), segments.map(\.id), crossings.map(\.id), portalAnchors.map(\.portalID), pendingItems.map(\.id),
        ]
        for ids in idLists { found += duplicates(ids) }

        // Segments: on a known line, in its region, its stations covered once each in order.
        var covered: [String: (main: [String], branch: [String])] = [:]
        var tierAt: [String: [ExpansionTrackElevationTier]] = [:]
        for segment in segments {
            if let line = spec[segment.lineID] {
                if segment.region != line.region { found.append(.wrongRegion(segment.id)) }
                let codes = segment.branch ? line.branch : line.main
                guard let start = codes.firstIndex(of: segment.from), let end = codes.firstIndex(of: segment.to), start <= end else {
                    found.append(.segmentRange(segment.id))
                    continue
                }
                let run = Array(codes[start...end])
                if segment.branch { covered[segment.lineID, default: ([], [])].branch += run } else { covered[segment.lineID, default: ([], [])].main += run }
                for code in run { tierAt["\(segment.lineID)|\(code)", default: []] += [segment.tier] + segment.deckTiers }
            } else if external[segment.lineID] != nil {
                if segment.from.isEmpty || segment.to.isEmpty { found.append(.segmentRange(segment.id)) }
                if segment.from == segment.to { tierAt["\(segment.lineID)|\(segment.from)", default: []] += [segment.tier] + segment.deckTiers }
            } else {
                found.append(.unknownLine(segment.lineID))
            }
        }
        for (id, line) in spec.sorted(by: { $0.key < $1.key }) {
            let have = covered[id] ?? ([], [])
            if have.main != line.main { found.append(.coverage(line: id, branch: false)) }
            if have.branch != line.branch { found.append(.coverage(line: id, branch: true)) }
        }

        // Crossings: known lines and stations, the segments' tiers, the right classes, safe clearances.
        if crossings.count < JapanExpansionTrackLevelSpec.minimumCrossings { found.append(.tooFewCrossings(crossings.count)) }
        for crossing in crossings {
            for level in crossing.levels {
                for ref in level.lines {
                    let expected: TractionClearanceClass?
                    if let line = spec[ref.lineID] {
                        if !(line.main + line.branch + line.extra).contains(ref.station) {
                            found.append(.unknownStation(line: ref.lineID, station: ref.station))
                        }
                        if line.region != crossing.region { found.append(.wrongRegion(crossing.id)) }
                        expected = line.traction
                    } else if let line = external[ref.lineID] {
                        expected = line.traction
                    } else {
                        found.append(.unknownLine(ref.lineID))
                        continue
                    }
                    if let expected, expected != ref.traction {
                        found.append(.tractionMismatch(line: ref.lineID, stated: ref.traction, expected: expected))
                    }
                    if !(tierAt["\(ref.lineID)|\(ref.station)"] ?? []).contains(level.tier) {
                        found.append(.crossingTierMismatch(crossing: crossing.id, line: ref.lineID, station: ref.station))
                    }
                }
            }
            found += JapanExpansionTrackLevelSpec.clearanceProblems(in: crossing)
        }

        // Portals: the catalog's four, the same tier on both sides, inside their tunnels.
        for id in JapanExpansionTrackLevelSpec.requiredPortals where !portalAnchors.contains(where: { $0.portalID == id }) {
            found.append(.portalMissing(id))
        }
        for anchor in portalAnchors {
            guard let portal = BorderPortalCatalog.portal(id: anchor.portalID, in: portalCatalog) else {
                found.append(.portalMissing(anchor.portalID))
                continue
            }
            let lineSystem = String(anchor.lineID.split(separator: ":", maxSplits: 1).first ?? "")
            if portal.fromRegion != anchor.fromRegion || portal.toRegion != anchor.toRegion
                || portal.tunnelSectionID != anchor.tunnelSectionID || !portal.systemIDs.contains(anchor.systemID)
                || lineSystem != anchor.systemID || external[anchor.lineID]?.provisional != false {
                found.append(.portalMismatch(anchor.portalID))
            }
            if anchor.fromSideTier != anchor.toSideTier { found.append(.portalStep(anchor.portalID)) }
            if let tunnel = anchor.tunnelSectionID {
                let inside = segments.contains { $0.id == tunnel && $0.lineID == anchor.lineID && $0.tier == .mountainTunnel }
                if !inside || anchor.fromSideTier != .mountainTunnel || anchor.toSideTier != .mountainTunnel {
                    found.append(.portalTunnel(anchor.portalID))
                }
            } else if anchor.fromSideTier.isEnclosed || anchor.toSideTier.isEnclosed {
                found.append(.portalTunnel(anchor.portalID))
            }
        }

        // Pending: one item for every template row, none for a settled one.
        var templates: [String: TrackElevationPendingScope] = [:]
        for segment in segments where segment.surveyStatus == .templateBaseline { templates[segment.id] = .segment }
        for crossing in crossings where crossing.surveyStatus == .templateBaseline { templates[crossing.id] = .crossing }
        for anchor in portalAnchors where anchor.surveyStatus == .templateBaseline { templates[anchor.portalID] = .portal }
        for (id, scope) in templates.sorted(by: { $0.key < $1.key }) where !pendingItems.contains(TrackElevationPending(id: id, scope: scope)) {
            found.append(.pendingMissing(id))
        }
        for item in pendingItems where item.scope != .general && templates[item.id] != item.scope {
            found.append(.pendingDangling(item.id))
        }

        var unique: [JapanExpansionTrackLevelProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    private func duplicates(_ ids: [String]) -> [JapanExpansionTrackLevelProblem] {
        var seen: Set<String> = []
        var found: [JapanExpansionTrackLevelProblem] = []
        for id in ids where !seen.insert(id).inserted { found.append(.duplicateID(id)) }
        return found
    }
}
