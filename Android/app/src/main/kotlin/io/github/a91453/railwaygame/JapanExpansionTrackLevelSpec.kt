package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ExpansionTrackElevationTier.AT_GRADE
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.DEEP_UNDERGROUND
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.LOW_VIADUCT
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.MOUNTAIN_TUNNEL
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.SEA_BRIDGE
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.SHALLOW_UNDERGROUND
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.STANDARD_VIADUCT
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.STREET_TRAM
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.UPPER_VIADUCT
import io.github.a91453.railwaygame.Map3DCorridorRegion.FUKUOKA
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_HOKURIKU
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_KANSAI
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_NAGOYA
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_SANYO
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_TOKYO
import io.github.a91453.railwaygame.TrackElevationPendingScope.CROSSING
import io.github.a91453.railwaygame.TrackElevationPendingScope.GENERAL
import io.github.a91453.railwaygame.TrackElevationPendingScope.PORTAL
import io.github.a91453.railwaygame.TrackElevationPendingScope.SEGMENT
import io.github.a91453.railwaygame.TrackSurveyStatus.TEMPLATE_BASELINE
import io.github.a91453.railwaygame.TrackSurveyStatus.TIER_CONFIRMED
import io.github.a91453.railwaygame.TractionClearanceClass.OVERHEAD
import io.github.a91453.railwaygame.TractionClearanceClass.STREET_TRAM as TRACTION_STREET_TRAM
import io.github.a91453.railwaygame.TractionClearanceClass.THIRD_RAIL

/*
 * Decision 2109: the Android copy of iOS's decision 1491
 * (Sources/GamePresentation/JapanExpansionTrackLevelSpec.swift), the track level
 * contract of Japan's three expansion regions — Nagoya Wave 1, Tokyo Wave 1+2 and
 * Sanyo Phase 4 (`tools/japan-corridor/track_elevation_spec.json`): nine elevation
 * tiers in whole centimetres, vertical clearances by the lower track's traction
 * class, every station of the eighteen Nagoya and Tokyo lines on a tier, seventeen
 * grade-separated crossings, and the four Shinkansen border portal anchors.
 *
 * Pure data and validation rules only: nothing here lays track, changes saves or
 * GameCore, or renders yet. Reuses [Map3DCorridorRegion] for GameCore's `RegionID`.
 * Change iOS first: JapanExpansionTrackLevelSpecTest reads the Swift sources and
 * JSON contract and holds every table, constant, enum and hash lock to them.
 */

/**
 * The level a track stands at, as the height of its rail above the ground at the
 * place, in whole centimetres.
 */
internal enum class ExpansionTrackElevationTier(
    val rawValue: String,
    val elevationCm: Int,
    /** Below the ground or inside a tunnel: a portal crossed in the open cannot be on one of these. */
    val isEnclosed: Boolean,
) {
    /** A shield tunnel or a deep station: the Toei Asakusa Line, the Sobu Line's Tokyo Station. */
    DEEP_UNDERGROUND("deepUnderground", elevationCm = -2_200, isEnclosed = true),

    /** A cut-and-cover subway: the Higashiyama, Meijo, Ginza and Marunouchi Lines. */
    SHALLOW_UNDERGROUND("shallowUnderground", elevationCm = -1_100, isEnclosed = true),

    /** Inside a long mountain or undersea tunnel, the rail at its portals' level: Shin-Tanna, Rokko, Shin-Kanmon. */
    MOUNTAIN_TUNNEL("mountainTunnel", elevationCm = 0, isEnclosed = true),

    /** A tram in the street. */
    STREET_TRAM("streetTram", elevationCm = 0, isEnclosed = false),

    /** A line on its own way at ground level, an embankment or a shallow cutting. */
    AT_GRADE("atGrade", elevationCm = 0, isEnclosed = false),

    /** A low viaduct or a first-floor platform: Hiroden's way into Hiroshima Station. */
    LOW_VIADUCT("lowViaduct", elevationCm = 650, isEnclosed = false),

    /** A city viaduct or a Shinkansen's. */
    STANDARD_VIADUCT("standardViaduct", elevationCm = 950, isEnclosed = false),

    /** The upper deck over another viaduct: the Chuo Line at Tokyo, Keikyu Kamata's third floor. */
    UPPER_VIADUCT("upperViaduct", elevationCm = 1_600, isEnclosed = false),

    /** A bridge over the sea: Chubu Centrair's. */
    SEA_BRIDGE("seaBridge", elevationCm = 1_300, isEnclosed = false),
    ;

    companion object {
        fun fromRawValue(rawValue: String): ExpansionTrackElevationTier? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * How the lower of two crossing tracks takes its power, which sets how far over
 * it the upper one's rail must be.
 */
internal enum class TractionClearanceClass(
    val rawValue: String,
    /** The least height of the upper rail over the lower, structure and contact system included. */
    val minimumClearanceCm: Int,
) {
    /** A 1,500 V DC or 25 kV AC wire. */
    OVERHEAD("overhead", minimumClearanceCm = 600),

    /** A third rail or a rubber-tyred guideway. */
    THIRD_RAIL("thirdRail", minimumClearanceCm = 500),

    /** A 600 V DC tram wire. */
    STREET_TRAM("streetTram", minimumClearanceCm = 550),
    ;

    companion object {
        fun fromRawValue(rawValue: String): TractionClearanceClass? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * How sure a row is: its tier is public record (the height is the tier's), or a
 * template that waits for a survey and has a pending item.
 */
internal enum class TrackSurveyStatus(val rawValue: String) {
    TIER_CONFIRMED("tierConfirmed"),
    TEMPLATE_BASELINE("templateBaseline"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): TrackSurveyStatus? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * A stretch of one line on one tier: the stations [from] through [to] in the
 * wiring spec's order, or, for a line with no wiring spec, the place named
 * (a station where [from] and [to] are the same).
 */
internal data class TrackElevationSegment(
    val id: String,
    val region: Map3DCorridorRegion,
    val lineID: String,
    val from: String,
    val to: String,
    /** On the Marunouchi Line's Honancho branch. */
    val branch: Boolean = false,
    val tier: ExpansionTrackElevationTier,
    /** The other decks of a station on two levels (Keikyu Kamata). */
    val deckTiers: List<ExpansionTrackElevationTier> = emptyList(),
    val surveyStatus: TrackSurveyStatus,
)

/**
 * A line at a station of a crossing, with the clearance class it needs under
 * whatever stands over it.
 */
internal data class TrackLineReference(
    val lineID: String,
    /** A station code for a wiring spec's line, the station's name otherwise. */
    val station: String,
    /** `both`, or `up` or `down` where a station's tracks are on two decks. */
    val track: String = "both",
    val traction: TractionClearanceClass,
)

/** One level of a crossing: lines side by side at one height (decision 848), never over one another. */
internal data class GradeSeparatedLevel(
    val tier: ExpansionTrackElevationTier,
    val lines: List<TrackLineReference>,
)

/** A station where lines stand over one another, its levels from the top down. */
internal data class GradeSeparatedCrossing(
    val id: String,
    val region: Map3DCorridorRegion,
    val surveyStatus: TrackSurveyStatus,
    val levels: List<GradeSeparatedLevel>,
)

/** The level a Shinkansen keeps on each side of a border portal. */
internal data class PortalElevationAnchor(
    val portalID: String,
    val fromRegion: Map3DCorridorRegion,
    val toRegion: Map3DCorridorRegion,
    val systemID: String,
    val lineID: String,
    val tunnelSectionID: String?,
    val fromSideTier: ExpansionTrackElevationTier,
    val toSideTier: ExpansionTrackElevationTier,
    val surveyStatus: TrackSurveyStatus,
)

/**
 * A line outside the Nagoya and Tokyo wiring specs that a crossing or a portal
 * needs. [provisional] until a map pack names it; one that is not must belong to
 * a system a border portal names.
 */
internal data class ExternalTrackLine(
    val lineID: String,
    val traction: TractionClearanceClass,
    val provisional: Boolean,
)

internal enum class TrackElevationPendingScope(val rawValue: String) {
    SEGMENT("segment"),
    CROSSING("crossing"),
    PORTAL("portal"),
    GENERAL("general"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): TrackElevationPendingScope? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** Something not yet measured: every template row has one, by its [id]. */
internal data class TrackElevationPending(
    val id: String,
    val scope: TrackElevationPendingScope,
)

/**
 * Minimal wiring-spec projection used by [JapanExpansionTrackLevelChecker] until
 * the full Nagoya and Tokyo wiring specs are ported to Android. Held against
 * `NagoyaWave1WiringSpec.swift` and `TokyoWave12WiringSpec.swift` in tests.
 */
internal data class ExpansionWiringLineSpec(
    val id: String,
    val region: Map3DCorridorRegion,
    val main: List<String>,
    val branch: List<String> = emptyList(),
    val extra: List<String> = emptyList(),
    val traction: TractionClearanceClass?,
)

/**
 * Minimal border-portal projection of GameCore's `BorderPortalCatalog.japan` used
 * by [JapanExpansionTrackLevelChecker]. Held against `MultiRegionContracts.swift` in tests.
 */
internal data class ExpansionBorderPortalRef(
    val id: String,
    val fromRegion: Map3DCorridorRegion,
    val toRegion: Map3DCorridorRegion,
    val systemIDs: List<String>,
    val tunnelSectionID: String?,
)

internal object JapanExpansionTrackLevelSpec {
    /** The four Shinkansen portals of the three regions. */
    val REQUIRED_PORTALS: List<String> = listOf(
        "portal-tokaido-east",
        "portal-tokaido-central",
        "portal-sanyo-kansai",
        "portal-kanmon",
    )

    const val MINIMUM_CROSSINGS = 12
    const val NAGOYA_EXPECTED_ROWS = 80
    const val TOKYO_EXPECTED_ROWS = 238

    val externalLines: List<ExternalTrackLine> = listOf(
        external("tokaidoshinkansen:TK", OVERHEAD, provisional = false),
        external("sanyoshinkansen:SYK", OVERHEAD, provisional = false),
        external("hiroden:city", TRACTION_STREET_TRAM, provisional = true),
        external("okaden:higashiyama", TRACTION_STREET_TRAM, provisional = true),
        external("jrwest:sanyo-okayama", OVERHEAD, provisional = true),
        external("jrwest:sanyo-hiroshima", OVERHEAD, provisional = true),
        external("kobesubway:S", OVERHEAD, provisional = true),
        external("twr:R", OVERHEAD, provisional = true),
    )

    val segments: List<TrackElevationSegment> = listOf(
        seg("meitetsu:TA|NH36", JP_NAGOYA, "meitetsu:TA", "NH36", "NH36", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("meitetsu:TA|NH34..TA07", JP_NAGOYA, "meitetsu:TA", "NH34", "TA07", AT_GRADE, TEMPLATE_BASELINE),
        seg("meitetsu:TA|TA09", JP_NAGOYA, "meitetsu:TA", "TA09", "TA09", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("meitetsu:TA|TA10..TA16", JP_NAGOYA, "meitetsu:TA", "TA10", "TA16", AT_GRADE, TEMPLATE_BASELINE),
        seg("meitetsu:TA|TA22..TA23", JP_NAGOYA, "meitetsu:TA", "TA22", "TA23", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("meitetsu:TA|TA24", JP_NAGOYA, "meitetsu:TA", "TA24", "TA24", SEA_BRIDGE, TEMPLATE_BASELINE),
        seg("jrcentral:CA|CA42..CA61", JP_NAGOYA, "jrcentral:CA", "CA42", "CA61", AT_GRADE, TEMPLATE_BASELINE),
        seg("jrcentral:CA|CA66", JP_NAGOYA, "jrcentral:CA", "CA66", "CA66", AT_GRADE, TIER_CONFIRMED),
        seg("jrcentral:CA|CA68", JP_NAGOYA, "jrcentral:CA", "CA68", "CA68", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jrcentral:CA|CA71", JP_NAGOYA, "jrcentral:CA", "CA71", "CA71", AT_GRADE, TEMPLATE_BASELINE),
        seg("jrcentral:CA|CA72..CA74", JP_NAGOYA, "jrcentral:CA", "CA72", "CA74", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("jrcentral:CF|CF00", JP_NAGOYA, "jrcentral:CF", "CF00", "CF00", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jrcentral:CF|CF01", JP_NAGOYA, "jrcentral:CF", "CF01", "CF01", AT_GRADE, TIER_CONFIRMED),
        seg("jrcentral:CF|CF02", JP_NAGOYA, "jrcentral:CF", "CF02", "CF02", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("jrcentral:CF|CF03", JP_NAGOYA, "jrcentral:CF", "CF03", "CF03", AT_GRADE, TEMPLATE_BASELINE),
        seg("jrcentral:CF|CF04", JP_NAGOYA, "jrcentral:CF", "CF04", "CF04", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("jrcentral:CF|CF05", JP_NAGOYA, "jrcentral:CF", "CF05", "CF05", AT_GRADE, TEMPLATE_BASELINE),
        seg("jrcentral:CF|CF06", JP_NAGOYA, "jrcentral:CF", "CF06", "CF06", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("jrcentral:CF|CF07..CF12", JP_NAGOYA, "jrcentral:CF", "CF07", "CF12", AT_GRADE, TEMPLATE_BASELINE),
        seg("kintetsu:E|E01", JP_NAGOYA, "kintetsu:E", "E01", "E01", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("kintetsu:E|E08..E17", JP_NAGOYA, "kintetsu:E", "E08", "E17", AT_GRADE, TEMPLATE_BASELINE),
        seg("kintetsu:E|E21", JP_NAGOYA, "kintetsu:E", "E21", "E21", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("kintetsu:E|E24..E39", JP_NAGOYA, "kintetsu:E", "E24", "E39", AT_GRADE, TEMPLATE_BASELINE),
        seg("nagoyasubway:H|H01..H04", JP_NAGOYA, "nagoyasubway:H", "H01", "H04", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("nagoyasubway:H|H08", JP_NAGOYA, "nagoyasubway:H", "H08", "H08", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("nagoyasubway:H|H09..H18", JP_NAGOYA, "nagoyasubway:H", "H09", "H18", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("nagoyasubway:H|H20..H22", JP_NAGOYA, "nagoyasubway:H", "H20", "H22", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("nagoyasubway:M|M01..M03", JP_NAGOYA, "nagoyasubway:M", "M01", "M03", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("nagoyasubway:M|M05", JP_NAGOYA, "nagoyasubway:M", "M05", "M05", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("nagoyasubway:M|M06..M13", JP_NAGOYA, "nagoyasubway:M", "M06", "M13", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("nagoyasubway:M|M17", JP_NAGOYA, "nagoyasubway:M", "M17", "M17", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("nagoyasubway:M|M18..M23", JP_NAGOYA, "nagoyasubway:M", "M18", "M23", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("aonami:AN|AN01..AN11", JP_NAGOYA, "aonami:AN", "AN01", "AN11", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("jreast:JY|JY01..JY04", JP_TOKYO, "jreast:JY", "JY01", "JY04", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JY|JY05..JY19", JP_TOKYO, "jreast:JY", "JY05", "JY19", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JY|JY20", JP_TOKYO, "jreast:JY", "JY20", "JY20", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JY|JY21..JY27", JP_TOKYO, "jreast:JY", "JY21", "JY27", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JY|JY28..JY30", JP_TOKYO, "jreast:JY", "JY28", "JY30", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JK|JK01..JK05", JP_TOKYO, "jreast:JK", "JK01", "JK05", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JK|JK06..JK11", JP_TOKYO, "jreast:JK", "JK06", "JK11", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("jreast:JK|JK12..JK22", JP_TOKYO, "jreast:JK", "JK12", "JK22", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JK|JK23..JK29", JP_TOKYO, "jreast:JK", "JK23", "JK29", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JK|JK30..JK37", JP_TOKYO, "jreast:JK", "JK30", "JK37", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JK|JK38", JP_TOKYO, "jreast:JK", "JK38", "JK38", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JK|JK39..JK47", JP_TOKYO, "jreast:JK", "JK39", "JK47", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JC|JC01", JP_TOKYO, "jreast:JC", "JC01", "JC01", UPPER_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JC|JC02", JP_TOKYO, "jreast:JC", "JC02", "JC02", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JC|JC03..JC06", JP_TOKYO, "jreast:JC", "JC03", "JC06", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JC|JC07..JC15", JP_TOKYO, "jreast:JC", "JC07", "JC15", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("jreast:JC|JC16..JC24", JP_TOKYO, "jreast:JC", "JC16", "JC24", AT_GRADE, TEMPLATE_BASELINE),
        seg("jreast:JT|JT01..JT02", JP_TOKYO, "jreast:JT", "JT01", "JT02", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("jreast:JT|JT03..JT05", JP_TOKYO, "jreast:JT", "JT03", "JT05", AT_GRADE, TIER_CONFIRMED),
        seg("metro:G|G01", JP_TOKYO, "metro:G", "G01", "G01", UPPER_VIADUCT, TIER_CONFIRMED),
        seg("metro:G|G02..G19", JP_TOKYO, "metro:G", "G02", "G19", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("metro:M|M01..M11", JP_TOKYO, "metro:M", "M01", "M11", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("metro:M|M12", JP_TOKYO, "metro:M", "M12", "M12", LOW_VIADUCT, TEMPLATE_BASELINE),
        seg("metro:M|M13..M21", JP_TOKYO, "metro:M", "M13", "M21", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("metro:M|M22", JP_TOKYO, "metro:M", "M22", "M22", LOW_VIADUCT, TEMPLATE_BASELINE),
        seg("metro:M|M23", JP_TOKYO, "metro:M", "M23", "M23", AT_GRADE, TEMPLATE_BASELINE),
        seg("metro:M|M24..M25", JP_TOKYO, "metro:M", "M24", "M25", SHALLOW_UNDERGROUND, TIER_CONFIRMED),
        seg("metro:M|m03..m06", JP_TOKYO, "metro:M", "m03", "m06", SHALLOW_UNDERGROUND, TIER_CONFIRMED, branch = true),
        seg("toei:A|A01..A20", JP_TOKYO, "toei:A", "A01", "A20", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("keikyu:KK|KK00", JP_TOKYO, "keikyu:KK", "KK00", "KK00", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("keikyu:KK|KK01", JP_TOKYO, "keikyu:KK", "KK01", "KK01", LOW_VIADUCT, TEMPLATE_BASELINE),
        seg("keikyu:KK|KK02", JP_TOKYO, "keikyu:KK", "KK02", "KK02", AT_GRADE, TEMPLATE_BASELINE),
        seg("keikyu:KK|KK03..KK10", JP_TOKYO, "keikyu:KK", "KK03", "KK10", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("keikyu:KK|KK11", JP_TOKYO, "keikyu:KK", "KK11", "KK11", STANDARD_VIADUCT, TIER_CONFIRMED, decks = listOf(UPPER_VIADUCT)),
        seg("keikyu:KK|KK18..KK20", JP_TOKYO, "keikyu:KK", "KK18", "KK20", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("keikyu:KK|KK27..KK36", JP_TOKYO, "keikyu:KK", "KK27", "KK36", AT_GRADE, TEMPLATE_BASELINE),
        seg("keikyu:KK|KK37", JP_TOKYO, "keikyu:KK", "KK37", "KK37", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("keikyu:KK-airport|KK12", JP_TOKYO, "keikyu:KK-airport", "KK12", "KK12", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("keikyu:KK-airport|KK13", JP_TOKYO, "keikyu:KK-airport", "KK13", "KK13", SHALLOW_UNDERGROUND, TEMPLATE_BASELINE),
        seg("keikyu:KK-airport|KK14", JP_TOKYO, "keikyu:KK-airport", "KK14", "KK14", AT_GRADE, TEMPLATE_BASELINE),
        seg("keikyu:KK-airport|KK15..KK17", JP_TOKYO, "keikyu:KK-airport", "KK15", "KK17", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("jreast:JO|JO19..JO18", JP_TOKYO, "jreast:JO", "JO19", "JO18", DEEP_UNDERGROUND, TIER_CONFIRMED),
        seg("jreast:JO|JO17..JO09", JP_TOKYO, "jreast:JO", "JO17", "JO09", AT_GRADE, TEMPLATE_BASELINE),
        seg("tokyu:TY|TY01", JP_TOKYO, "tokyu:TY", "TY01", "TY01", DEEP_UNDERGROUND, TIER_CONFIRMED),
        seg("tokyu:TY|TY02", JP_TOKYO, "tokyu:TY", "TY02", "TY02", AT_GRADE, TEMPLATE_BASELINE),
        seg("tokyu:TY|TY03..TY06", JP_TOKYO, "tokyu:TY", "TY03", "TY06", STANDARD_VIADUCT, TEMPLATE_BASELINE),
        seg("tokyu:TY|TY07", JP_TOKYO, "tokyu:TY", "TY07", "TY07", AT_GRADE, TEMPLATE_BASELINE),
        seg("tokyu:TY|TY08..TY09", JP_TOKYO, "tokyu:TY", "TY08", "TY09", SHALLOW_UNDERGROUND, TEMPLATE_BASELINE),
        seg("tokyu:TY|TY10..TY19", JP_TOKYO, "tokyu:TY", "TY10", "TY19", AT_GRADE, TEMPLATE_BASELINE),
        seg("tokyu:TY|TY20", JP_TOKYO, "tokyu:TY", "TY20", "TY20", SHALLOW_UNDERGROUND, TEMPLATE_BASELINE),
        seg("tokyu:TY|TY21", JP_TOKYO, "tokyu:TY", "TY21", "TY21", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("tokaidoshinkansen:TK|東京", JP_TOKYO, "tokaidoshinkansen:TK", "東京", "東京", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("tokaidoshinkansen:TK|品川", JP_TOKYO, "tokaidoshinkansen:TK", "品川", "品川", AT_GRADE, TIER_CONFIRMED),
        seg("tokaido-shin-tanna-tunnel", JP_NAGOYA, "tokaidoshinkansen:TK", "熱海", "三島", MOUNTAIN_TUNNEL, TIER_CONFIRMED),
        seg("portal-tokaido-central-open", JP_NAGOYA, "tokaidoshinkansen:TK", "米原", "岐阜羽島", AT_GRADE, TEMPLATE_BASELINE),
        seg("tokaidoshinkansen:TK|名古屋", JP_NAGOYA, "tokaidoshinkansen:TK", "名古屋", "名古屋", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("sanyo-rokko-tunnel", JP_KANSAI, "sanyoshinkansen:SYK", "新神戸", "新大阪", MOUNTAIN_TUNNEL, TIER_CONFIRMED),
        seg("sanyoshinkansen:SYK|新神戸", JP_KANSAI, "sanyoshinkansen:SYK", "新神戸", "新神戸", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("sanyo-kobe-tunnel", JP_SANYO, "sanyoshinkansen:SYK", "新神戸", "西明石", MOUNTAIN_TUNNEL, TIER_CONFIRMED),
        seg("sanyoshinkansen:SYK|岡山", JP_SANYO, "sanyoshinkansen:SYK", "岡山", "岡山", STANDARD_VIADUCT, TIER_CONFIRMED),
        seg("sanyoshinkansen:SYK|広島", JP_SANYO, "sanyoshinkansen:SYK", "広島", "広島", UPPER_VIADUCT, TEMPLATE_BASELINE),
        seg("sanyo-iwakuni-tunnel", FUKUOKA, "sanyoshinkansen:SYK", "新岩国", "広島", MOUNTAIN_TUNNEL, TIER_CONFIRMED),
        seg("sanyo-shin-kanmon-tunnel", FUKUOKA, "sanyoshinkansen:SYK", "新下関", "小倉", MOUNTAIN_TUNNEL, TIER_CONFIRMED),
        seg("hiroden:city|広島駅", JP_SANYO, "hiroden:city", "広島駅", "広島駅", LOW_VIADUCT, TEMPLATE_BASELINE),
        seg("hiroden:city|広島駅..稲荷町", JP_SANYO, "hiroden:city", "広島駅", "稲荷町", STREET_TRAM, TEMPLATE_BASELINE),
        seg("hiroden:city|稲荷町..紙屋町東", JP_SANYO, "hiroden:city", "稲荷町", "紙屋町東", STREET_TRAM, TIER_CONFIRMED),
        seg("okaden:higashiyama|岡山駅前..東山", JP_SANYO, "okaden:higashiyama", "岡山駅前", "東山・おかでんミュージアム駅", STREET_TRAM, TIER_CONFIRMED),
        seg("jrwest:sanyo-okayama|岡山", JP_SANYO, "jrwest:sanyo-okayama", "岡山", "岡山", AT_GRADE, TIER_CONFIRMED),
        seg("jrwest:sanyo-hiroshima|広島", JP_SANYO, "jrwest:sanyo-hiroshima", "広島", "広島", AT_GRADE, TIER_CONFIRMED),
        seg("kobesubway:S|新神戸", JP_KANSAI, "kobesubway:S", "新神戸", "新神戸", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
        seg("twr:R|大井町", JP_TOKYO, "twr:R", "大井町", "大井町", DEEP_UNDERGROUND, TEMPLATE_BASELINE),
    )

    val crossings: List<GradeSeparatedCrossing> = listOf(
        crossing(
            "nagoya-station", JP_NAGOYA, TEMPLATE_BASELINE,
            listOf(
                level(STANDARD_VIADUCT, listOf(ref("jrcentral:CA", "CA68", OVERHEAD), ref("jrcentral:CF", "CF00", OVERHEAD), ref("aonami:AN", "AN01", OVERHEAD), ref("tokaidoshinkansen:TK", "名古屋", OVERHEAD))),
                level(SHALLOW_UNDERGROUND, listOf(ref("meitetsu:TA", "NH36", OVERHEAD), ref("kintetsu:E", "E01", OVERHEAD))),
                level(DEEP_UNDERGROUND, listOf(ref("nagoyasubway:H", "H08", THIRD_RAIL))),
            ),
        ),
        crossing(
            "kanayama", JP_NAGOYA, TEMPLATE_BASELINE,
            listOf(
                level(AT_GRADE, listOf(ref("jrcentral:CA", "CA66", OVERHEAD), ref("jrcentral:CF", "CF01", OVERHEAD), ref("meitetsu:TA", "NH34", OVERHEAD))),
                level(SHALLOW_UNDERGROUND, listOf(ref("nagoyasubway:M", "M01", THIRD_RAIL))),
            ),
        ),
        crossing(
            "sakae", JP_NAGOYA, TEMPLATE_BASELINE,
            listOf(
                level(SHALLOW_UNDERGROUND, listOf(ref("nagoyasubway:H", "H10", THIRD_RAIL))),
                level(DEEP_UNDERGROUND, listOf(ref("nagoyasubway:M", "M05", THIRD_RAIL))),
            ),
        ),
        crossing(
            "chikusa", JP_NAGOYA, TEMPLATE_BASELINE,
            listOf(
                level(AT_GRADE, listOf(ref("jrcentral:CF", "CF03", OVERHEAD))),
                level(SHALLOW_UNDERGROUND, listOf(ref("nagoyasubway:H", "H12", THIRD_RAIL))),
            ),
        ),
        crossing(
            "ozone", JP_NAGOYA, TEMPLATE_BASELINE,
            listOf(
                level(STANDARD_VIADUCT, listOf(ref("jrcentral:CF", "CF04", OVERHEAD))),
                level(SHALLOW_UNDERGROUND, listOf(ref("nagoyasubway:M", "M12", THIRD_RAIL))),
            ),
        ),
        crossing(
            "motoyama", JP_NAGOYA, TEMPLATE_BASELINE,
            listOf(
                level(SHALLOW_UNDERGROUND, listOf(ref("nagoyasubway:H", "H16", THIRD_RAIL))),
                level(DEEP_UNDERGROUND, listOf(ref("nagoyasubway:M", "M17", THIRD_RAIL))),
            ),
        ),
        crossing(
            "tokyo-station", JP_TOKYO, TIER_CONFIRMED,
            listOf(
                level(UPPER_VIADUCT, listOf(ref("jreast:JC", "JC01", OVERHEAD))),
                level(STANDARD_VIADUCT, listOf(ref("jreast:JY", "JY01", OVERHEAD), ref("jreast:JK", "JK26", OVERHEAD), ref("jreast:JT", "JT01", OVERHEAD), ref("tokaidoshinkansen:TK", "東京", OVERHEAD))),
                level(SHALLOW_UNDERGROUND, listOf(ref("metro:M", "M17", THIRD_RAIL))),
                level(DEEP_UNDERGROUND, listOf(ref("jreast:JO", "JO19", OVERHEAD))),
            ),
        ),
        crossing(
            "shinagawa", JP_TOKYO, TEMPLATE_BASELINE,
            listOf(
                level(LOW_VIADUCT, listOf(ref("keikyu:KK", "KK01", OVERHEAD))),
                level(AT_GRADE, listOf(ref("jreast:JY", "JY25", OVERHEAD), ref("jreast:JK", "JK20", OVERHEAD), ref("jreast:JT", "JT03", OVERHEAD), ref("jreast:JO", "JO17", OVERHEAD), ref("tokaidoshinkansen:TK", "品川", OVERHEAD))),
            ),
        ),
        crossing(
            "keikyu-kamata", JP_TOKYO, TIER_CONFIRMED,
            listOf(
                level(UPPER_VIADUCT, listOf(ref("keikyu:KK", "KK11", OVERHEAD, track = "down"))),
                level(STANDARD_VIADUCT, listOf(ref("keikyu:KK", "KK11", OVERHEAD, track = "up"))),
            ),
        ),
        crossing(
            "oimachi", JP_TOKYO, TEMPLATE_BASELINE,
            listOf(
                level(AT_GRADE, listOf(ref("jreast:JK", "JK19", OVERHEAD))),
                level(DEEP_UNDERGROUND, listOf(ref("twr:R", "大井町", OVERHEAD))),
            ),
        ),
        crossing(
            "shibuya", JP_TOKYO, TIER_CONFIRMED,
            listOf(
                level(UPPER_VIADUCT, listOf(ref("metro:G", "G01", THIRD_RAIL))),
                level(STANDARD_VIADUCT, listOf(ref("jreast:JY", "JY20", OVERHEAD))),
                level(DEEP_UNDERGROUND, listOf(ref("tokyu:TY", "TY01", OVERHEAD))),
            ),
        ),
        crossing(
            "yotsuya", JP_TOKYO, TEMPLATE_BASELINE,
            listOf(
                level(LOW_VIADUCT, listOf(ref("metro:M", "M12", THIRD_RAIL))),
                level(AT_GRADE, listOf(ref("jreast:JC", "JC04", OVERHEAD))),
            ),
        ),
        crossing(
            "shinjuku", JP_TOKYO, TIER_CONFIRMED,
            listOf(
                level(AT_GRADE, listOf(ref("jreast:JY", "JY17", OVERHEAD), ref("jreast:JC", "JC05", OVERHEAD))),
                level(SHALLOW_UNDERGROUND, listOf(ref("metro:M", "M08", THIRD_RAIL))),
            ),
        ),
        crossing(
            "yokohama", JP_TOKYO, TEMPLATE_BASELINE,
            listOf(
                level(AT_GRADE, listOf(ref("jreast:JK", "JK12", OVERHEAD), ref("jreast:JT", "JT05", OVERHEAD), ref("jreast:JO", "JO13", OVERHEAD))),
                level(DEEP_UNDERGROUND, listOf(ref("tokyu:TY", "TY21", OVERHEAD))),
            ),
        ),
        crossing(
            "shin-kobe", JP_KANSAI, TEMPLATE_BASELINE,
            listOf(
                level(STANDARD_VIADUCT, listOf(ref("sanyoshinkansen:SYK", "新神戸", OVERHEAD))),
                level(DEEP_UNDERGROUND, listOf(ref("kobesubway:S", "新神戸", OVERHEAD))),
            ),
        ),
        crossing(
            "okayama", JP_SANYO, TEMPLATE_BASELINE,
            listOf(
                level(STANDARD_VIADUCT, listOf(ref("sanyoshinkansen:SYK", "岡山", OVERHEAD))),
                level(AT_GRADE, listOf(ref("jrwest:sanyo-okayama", "岡山", OVERHEAD))),
            ),
        ),
        crossing(
            "hiroshima", JP_SANYO, TEMPLATE_BASELINE,
            listOf(
                level(UPPER_VIADUCT, listOf(ref("sanyoshinkansen:SYK", "広島", OVERHEAD))),
                level(LOW_VIADUCT, listOf(ref("hiroden:city", "広島駅", TRACTION_STREET_TRAM))),
                level(AT_GRADE, listOf(ref("jrwest:sanyo-hiroshima", "広島", OVERHEAD))),
            ),
        ),
    )

    val portalAnchors: List<PortalElevationAnchor> = listOf(
        anchor("portal-tokaido-east", JP_NAGOYA, JP_TOKYO, "tokaidoshinkansen", "tokaidoshinkansen:TK", tunnel = "tokaido-shin-tanna-tunnel", MOUNTAIN_TUNNEL, MOUNTAIN_TUNNEL, TIER_CONFIRMED),
        anchor("portal-tokaido-central", JP_KANSAI, JP_NAGOYA, "tokaidoshinkansen", "tokaidoshinkansen:TK", tunnel = null, AT_GRADE, AT_GRADE, TEMPLATE_BASELINE),
        anchor("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, "sanyoshinkansen", "sanyoshinkansen:SYK", tunnel = "sanyo-kobe-tunnel", MOUNTAIN_TUNNEL, MOUNTAIN_TUNNEL, TIER_CONFIRMED),
        anchor("portal-kanmon", FUKUOKA, JP_SANYO, "sanyoshinkansen", "sanyoshinkansen:SYK", tunnel = "sanyo-iwakuni-tunnel", MOUNTAIN_TUNNEL, MOUNTAIN_TUNNEL, TEMPLATE_BASELINE),
    )

    val pendingItems: List<TrackElevationPending> = listOf(
        pending("meitetsu:TA|NH34..TA07", SEGMENT),
        pending("meitetsu:TA|TA09", SEGMENT),
        pending("meitetsu:TA|TA10..TA16", SEGMENT),
        pending("meitetsu:TA|TA22..TA23", SEGMENT),
        pending("meitetsu:TA|TA24", SEGMENT),
        pending("jrcentral:CA|CA42..CA61", SEGMENT),
        pending("jrcentral:CA|CA71", SEGMENT),
        pending("jrcentral:CA|CA72..CA74", SEGMENT),
        pending("jrcentral:CF|CF02", SEGMENT),
        pending("jrcentral:CF|CF03", SEGMENT),
        pending("jrcentral:CF|CF04", SEGMENT),
        pending("jrcentral:CF|CF05", SEGMENT),
        pending("jrcentral:CF|CF06", SEGMENT),
        pending("jrcentral:CF|CF07..CF12", SEGMENT),
        pending("kintetsu:E|E08..E17", SEGMENT),
        pending("kintetsu:E|E21", SEGMENT),
        pending("kintetsu:E|E24..E39", SEGMENT),
        pending("nagoyasubway:H|H08", SEGMENT),
        pending("nagoyasubway:H|H20..H22", SEGMENT),
        pending("nagoyasubway:M|M05", SEGMENT),
        pending("nagoyasubway:M|M17", SEGMENT),
        pending("aonami:AN|AN01..AN11", SEGMENT),
        pending("jreast:JY|JY05..JY19", SEGMENT),
        pending("jreast:JY|JY21..JY27", SEGMENT),
        pending("jreast:JK|JK01..JK05", SEGMENT),
        pending("jreast:JK|JK06..JK11", SEGMENT),
        pending("jreast:JK|JK12..JK22", SEGMENT),
        pending("jreast:JK|JK30..JK37", SEGMENT),
        pending("jreast:JK|JK39..JK47", SEGMENT),
        pending("jreast:JC|JC03..JC06", SEGMENT),
        pending("jreast:JC|JC07..JC15", SEGMENT),
        pending("jreast:JC|JC16..JC24", SEGMENT),
        pending("metro:M|M12", SEGMENT),
        pending("metro:M|M22", SEGMENT),
        pending("metro:M|M23", SEGMENT),
        pending("toei:A|A01..A20", SEGMENT),
        pending("keikyu:KK|KK00", SEGMENT),
        pending("keikyu:KK|KK01", SEGMENT),
        pending("keikyu:KK|KK02", SEGMENT),
        pending("keikyu:KK|KK03..KK10", SEGMENT),
        pending("keikyu:KK|KK18..KK20", SEGMENT),
        pending("keikyu:KK|KK27..KK36", SEGMENT),
        pending("keikyu:KK|KK37", SEGMENT),
        pending("keikyu:KK-airport|KK12", SEGMENT),
        pending("keikyu:KK-airport|KK13", SEGMENT),
        pending("keikyu:KK-airport|KK14", SEGMENT),
        pending("keikyu:KK-airport|KK15..KK17", SEGMENT),
        pending("jreast:JO|JO17..JO09", SEGMENT),
        pending("tokyu:TY|TY02", SEGMENT),
        pending("tokyu:TY|TY03..TY06", SEGMENT),
        pending("tokyu:TY|TY07", SEGMENT),
        pending("tokyu:TY|TY08..TY09", SEGMENT),
        pending("tokyu:TY|TY10..TY19", SEGMENT),
        pending("tokyu:TY|TY20", SEGMENT),
        pending("tokyu:TY|TY21", SEGMENT),
        pending("portal-tokaido-central-open", SEGMENT),
        pending("sanyoshinkansen:SYK|広島", SEGMENT),
        pending("hiroden:city|広島駅", SEGMENT),
        pending("hiroden:city|広島駅..稲荷町", SEGMENT),
        pending("kobesubway:S|新神戸", SEGMENT),
        pending("twr:R|大井町", SEGMENT),
        pending("nagoya-station", CROSSING),
        pending("kanayama", CROSSING),
        pending("sakae", CROSSING),
        pending("chikusa", CROSSING),
        pending("ozone", CROSSING),
        pending("motoyama", CROSSING),
        pending("shinagawa", CROSSING),
        pending("oimachi", CROSSING),
        pending("yotsuya", CROSSING),
        pending("yokohama", CROSSING),
        pending("shin-kobe", CROSSING),
        pending("okayama", CROSSING),
        pending("hiroshima", CROSSING),
        pending("portal-tokaido-central", PORTAL),
        pending("portal-kanmon", PORTAL),
        pending("keikyu-shinagawa-ground-level", GENERAL),
        pending("marunouchi-kanda-river-bridge", GENERAL),
        pending("okaden-station-plaza", GENERAL),
        pending("nagoya-sakuradori", GENERAL),
        pending("portal-hokuriku-south", GENERAL),
        pending("game-crossing-clearance-8m", GENERAL),
    )

    /** Nagoya Wave 1 lines (decision 1476): line IDs, station codes and traction clearance classes. */
    val nagoyaWiringLines: List<ExpansionWiringLineSpec> = listOf(
        ExpansionWiringLineSpec(
            id = "meitetsu:TA", region = JP_NAGOYA, traction = OVERHEAD,
            main = listOf("NH36", "NH34", "NH33", "TA03", "TA07", "TA09", "TA10", "TA12", "TA16", "TA22", "TA23", "TA24"),
        ),
        ExpansionWiringLineSpec(
            id = "jrcentral:CA", region = JP_NAGOYA, traction = OVERHEAD,
            main = listOf("CA42", "CA47", "CA52", "CA54", "CA58", "CA60", "CA61", "CA66", "CA68", "CA71", "CA72", "CA74"),
        ),
        ExpansionWiringLineSpec(
            id = "jrcentral:CF", region = JP_NAGOYA, traction = OVERHEAD,
            main = listOf("CF00", "CF01", "CF02", "CF03", "CF04", "CF05", "CF06", "CF07", "CF08", "CF09", "CF12"),
        ),
        ExpansionWiringLineSpec(
            id = "kintetsu:E", region = JP_NAGOYA, traction = OVERHEAD,
            main = listOf("E01", "E08", "E11", "E13", "E17", "E21", "E24", "E29", "E31", "E38", "E39"),
        ),
        ExpansionWiringLineSpec(
            id = "nagoyasubway:H", region = JP_NAGOYA, traction = THIRD_RAIL,
            main = listOf("H01", "H03", "H04", "H08", "H09", "H10", "H12", "H13", "H14", "H16", "H17", "H18", "H20", "H22"),
        ),
        ExpansionWiringLineSpec(
            id = "nagoyasubway:M", region = JP_NAGOYA, traction = THIRD_RAIL,
            main = listOf("M01", "M03", "M05", "M06", "M07", "M11", "M12", "M13", "M17", "M18", "M20", "M23"),
        ),
        ExpansionWiringLineSpec(
            id = "aonami:AN", region = JP_NAGOYA, traction = OVERHEAD,
            main = listOf("AN01", "AN02", "AN04", "AN06", "AN07", "AN08", "AN09", "AN11"),
        ),
    )

    /** Tokyo Wave 1+2 lines (decision 1478): line IDs, main/branch station codes, joins and traction clearance classes. */
    val tokyoWiringLines: List<ExpansionWiringLineSpec> = listOf(
        ExpansionWiringLineSpec(
            id = "jreast:JY", region = JP_TOKYO, traction = OVERHEAD,
            main = (1..30).map { "JY${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "jreast:JK", region = JP_TOKYO, traction = OVERHEAD,
            main = (1..47).map { "JK${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "jreast:JC", region = JP_TOKYO, traction = OVERHEAD,
            main = (1..24).map { "JC${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "jreast:JT", region = JP_TOKYO, traction = OVERHEAD,
            main = (1..5).map { "JT${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "metro:G", region = JP_TOKYO, traction = THIRD_RAIL,
            main = (1..19).map { "G${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "metro:M", region = JP_TOKYO, traction = THIRD_RAIL,
            main = (1..25).map { "M${it.toString().padStart(2, '0')}" },
            branch = (3..6).map { "m${it.toString().padStart(2, '0')}" },
            extra = listOf("M06"),
        ),
        ExpansionWiringLineSpec(
            id = "toei:A", region = JP_TOKYO, traction = OVERHEAD,
            main = (1..20).map { "A${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "keikyu:KK", region = JP_TOKYO, traction = OVERHEAD,
            main = (0..11).map { "KK${it.toString().padStart(2, '0')}" } +
                (18..20).map { "KK${it.toString().padStart(2, '0')}" } +
                (27..37).map { "KK${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "keikyu:KK-airport", region = JP_TOKYO, traction = OVERHEAD,
            main = (12..17).map { "KK${it.toString().padStart(2, '0')}" },
            extra = listOf("KK11"),
        ),
        ExpansionWiringLineSpec(
            id = "jreast:JO", region = JP_TOKYO, traction = OVERHEAD,
            main = (19 downTo 9).map { "JO${it.toString().padStart(2, '0')}" },
        ),
        ExpansionWiringLineSpec(
            id = "tokyu:TY", region = JP_TOKYO, traction = OVERHEAD,
            main = (1..21).map { "TY${it.toString().padStart(2, '0')}" },
        ),
    )

    /** BorderPortalCatalog.japan (decision 1245), the five portals of Japan's regions. */
    val japanBorderPortals: List<ExpansionBorderPortalRef> = listOf(
        ExpansionBorderPortalRef("portal-kanmon", FUKUOKA, JP_SANYO, listOf("sanyoshinkansen"), "sanyo-iwakuni-tunnel"),
        ExpansionBorderPortalRef("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, listOf("sanyoshinkansen"), "sanyo-kobe-tunnel"),
        ExpansionBorderPortalRef("portal-tokaido-central", JP_KANSAI, JP_NAGOYA, listOf("tokaidoshinkansen"), null),
        ExpansionBorderPortalRef("portal-tokaido-east", JP_NAGOYA, JP_TOKYO, listOf("tokaidoshinkansen"), "tokaido-shin-tanna-tunnel"),
        ExpansionBorderPortalRef("portal-hokuriku-south", JP_KANSAI, JP_HOKURIKU, listOf("hokurikushinkansen"), "hokuriku-shin-hokuriku-tunnel"),
    )

    /** The portal named [id] among [inCatalog], null when none is. */
    fun borderPortal(id: String, inCatalog: List<ExpansionBorderPortalRef> = japanBorderPortals): ExpansionBorderPortalRef? =
        inCatalog.firstOrNull { it.id == id }

    /** How far the upper rail is over the lower one. */
    fun verticalClearanceCm(upper: ExpansionTrackElevationTier, lower: ExpansionTrackElevationTier): Int =
        upper.elevationCm - lower.elevationCm

    /** The clearance a level needs over it: the largest of its lines'. */
    fun requiredClearanceCm(under: GradeSeparatedLevel): Int? =
        under.lines.maxOfOrNull { it.traction.minimumClearanceCm }

    /**
     * What is wrong with a crossing's levels alone: fewer than two, an empty one,
     * two at one height, out of order, or too close.
     */
    fun clearanceProblems(inCrossing: GradeSeparatedCrossing): List<JapanExpansionTrackLevelProblem> {
        val found = mutableListOf<JapanExpansionTrackLevelProblem>()
        if (inCrossing.levels.size < 2) {
            found += JapanExpansionTrackLevelProblem.TooFewLevels(crossing = inCrossing.id)
        }
        for (level in inCrossing.levels) {
            if (level.lines.isEmpty()) {
                found += JapanExpansionTrackLevelProblem.EmptyLevel(crossing = inCrossing.id, tier = level.tier)
            }
        }
        val heights = mutableSetOf<Int>()
        for (level in inCrossing.levels) {
            if (!heights.add(level.tier.elevationCm)) {
                found += JapanExpansionTrackLevelProblem.Collision(crossing = inCrossing.id, tier = level.tier)
            }
        }
        for ((upper, lower) in inCrossing.levels.zipWithNext()) {
            val clearance = verticalClearanceCm(upper = upper.tier, lower = lower.tier)
            if (clearance == 0) continue
            if (clearance < 0) {
                found += JapanExpansionTrackLevelProblem.LevelsOutOfOrder(
                    crossing = inCrossing.id,
                    upper = upper.tier,
                    lower = lower.tier,
                )
            } else {
                val required = requiredClearanceCm(under = lower)
                if (required != null && clearance < required) {
                    found += JapanExpansionTrackLevelProblem.InsufficientClearance(
                        crossing = inCrossing.id,
                        upper = upper.tier,
                        lower = lower.tier,
                        clearanceCm = clearance,
                        requiredCm = required,
                    )
                }
            }
        }
        return found
    }

    fun isClearanceSafe(crossing: GradeSeparatedCrossing): Boolean =
        clearanceProblems(inCrossing = crossing).isEmpty()

    /** Everything that disagrees with the wiring specs, the portal catalog or the rules; empty when the tables hold. */
    fun validateAgainstWiringSpecs(): List<JapanExpansionTrackLevelProblem> =
        JapanExpansionTrackLevelChecker().problems()

    private fun external(lineID: String, traction: TractionClearanceClass, provisional: Boolean) =
        ExternalTrackLine(lineID = lineID, traction = traction, provisional = provisional)

    @Suppress("LongParameterList")
    private fun seg(
        id: String,
        region: Map3DCorridorRegion,
        lineID: String,
        from: String,
        to: String,
        tier: ExpansionTrackElevationTier,
        status: TrackSurveyStatus,
        branch: Boolean = false,
        decks: List<ExpansionTrackElevationTier> = emptyList(),
    ) = TrackElevationSegment(
        id = id,
        region = region,
        lineID = lineID,
        from = from,
        to = to,
        branch = branch,
        tier = tier,
        deckTiers = decks,
        surveyStatus = status,
    )

    private fun ref(lineID: String, station: String, traction: TractionClearanceClass, track: String = "both") =
        TrackLineReference(lineID = lineID, station = station, track = track, traction = traction)

    private fun level(tier: ExpansionTrackElevationTier, lines: List<TrackLineReference>) =
        GradeSeparatedLevel(tier = tier, lines = lines)

    private fun crossing(
        id: String,
        region: Map3DCorridorRegion,
        status: TrackSurveyStatus,
        levels: List<GradeSeparatedLevel>,
    ) = GradeSeparatedCrossing(id = id, region = region, surveyStatus = status, levels = levels)

    @Suppress("LongParameterList")
    private fun anchor(
        portalID: String,
        from: Map3DCorridorRegion,
        to: Map3DCorridorRegion,
        systemID: String,
        lineID: String,
        tunnel: String?,
        fromSide: ExpansionTrackElevationTier,
        toSide: ExpansionTrackElevationTier,
        status: TrackSurveyStatus,
    ) = PortalElevationAnchor(
        portalID = portalID,
        fromRegion = from,
        toRegion = to,
        systemID = systemID,
        lineID = lineID,
        tunnelSectionID = tunnel,
        fromSideTier = fromSide,
        toSideTier = toSide,
        surveyStatus = status,
    )

    private fun pending(id: String, scope: TrackElevationPendingScope) =
        TrackElevationPending(id = id, scope = scope)
}

// Checks

internal sealed interface JapanExpansionTrackLevelProblem {
    /** A line in neither wiring spec nor [JapanExpansionTrackLevelSpec.externalLines]. */
    data class UnknownLine(val lineID: String) : JapanExpansionTrackLevelProblem

    /** A station code the line's wiring spec does not have. */
    data class UnknownStation(val line: String, val station: String) : JapanExpansionTrackLevelProblem

    /** Two rows with one id, or an external line with a wiring spec's id. */
    data class DuplicateID(val id: String) : JapanExpansionTrackLevelProblem

    /** A segment whose ends are not on its line, or run backwards. */
    data class SegmentRange(val id: String) : JapanExpansionTrackLevelProblem

    /** A wiring spec line's stations (or its branch's) not covered once each, in order, by its segments. */
    data class Coverage(val line: String, val branch: Boolean) : JapanExpansionTrackLevelProblem

    /** A row in a region its line is not in. */
    data class WrongRegion(val id: String) : JapanExpansionTrackLevelProblem

    /** A line's clearance class is not the one its wiring spec's traction gives. */
    data class TractionMismatch(
        val line: String,
        val stated: TractionClearanceClass,
        val expected: TractionClearanceClass,
    ) : JapanExpansionTrackLevelProblem

    /** A crossing puts a line's station on a tier its segments do not. */
    data class CrossingTierMismatch(val crossing: String, val line: String, val station: String) :
        JapanExpansionTrackLevelProblem

    data class TooFewLevels(val crossing: String) : JapanExpansionTrackLevelProblem
    data class EmptyLevel(val crossing: String, val tier: ExpansionTrackElevationTier) : JapanExpansionTrackLevelProblem

    /** Two levels of a crossing at one height. */
    data class Collision(val crossing: String, val tier: ExpansionTrackElevationTier) : JapanExpansionTrackLevelProblem
    data class LevelsOutOfOrder(
        val crossing: String,
        val upper: ExpansionTrackElevationTier,
        val lower: ExpansionTrackElevationTier,
    ) : JapanExpansionTrackLevelProblem

    data class InsufficientClearance(
        val crossing: String,
        val upper: ExpansionTrackElevationTier,
        val lower: ExpansionTrackElevationTier,
        val clearanceCm: Int,
        val requiredCm: Int,
    ) : JapanExpansionTrackLevelProblem

    data class TooFewCrossings(val count: Int) : JapanExpansionTrackLevelProblem

    /** A required portal with no anchor, or an anchor the catalog does not have. */
    data class PortalMissing(val portalID: String) : JapanExpansionTrackLevelProblem

    /** An anchor's regions, system, line or tunnel differ from the catalog's. */
    data class PortalMismatch(val portalID: String) : JapanExpansionTrackLevelProblem

    /** A portal's two sides on different tiers. */
    data class PortalStep(val portalID: String) : JapanExpansionTrackLevelProblem

    /** A tunnel portal not inside its tunnel's segment, or an open one enclosed. */
    data class PortalTunnel(val portalID: String) : JapanExpansionTrackLevelProblem

    /** A template row with no pending item. */
    data class PendingMissing(val id: String) : JapanExpansionTrackLevelProblem

    /** A pending item for a row that is not a template. */
    data class PendingDangling(val id: String) : JapanExpansionTrackLevelProblem

    /** An external line marked settled whose system no portal names. */
    data class ExternalNotProvisional(val lineID: String) : JapanExpansionTrackLevelProblem
}

/**
 * Holds the track level tables to the wiring specs and the portal catalog. Every
 * input can be replaced, so a test can break one.
 */
internal data class JapanExpansionTrackLevelChecker(
    val segments: List<TrackElevationSegment> = JapanExpansionTrackLevelSpec.segments,
    val crossings: List<GradeSeparatedCrossing> = JapanExpansionTrackLevelSpec.crossings,
    val portalAnchors: List<PortalElevationAnchor> = JapanExpansionTrackLevelSpec.portalAnchors,
    val externalLines: List<ExternalTrackLine> = JapanExpansionTrackLevelSpec.externalLines,
    val pendingItems: List<TrackElevationPending> = JapanExpansionTrackLevelSpec.pendingItems,
    val nagoyaLines: List<ExpansionWiringLineSpec> = JapanExpansionTrackLevelSpec.nagoyaWiringLines,
    val tokyoLines: List<ExpansionWiringLineSpec> = JapanExpansionTrackLevelSpec.tokyoWiringLines,
    val portalCatalog: List<ExpansionBorderPortalRef> = JapanExpansionTrackLevelSpec.japanBorderPortals,
) {
    private val specLines: Map<String, ExpansionWiringLineSpec>
        get() {
            val lines = LinkedHashMap<String, ExpansionWiringLineSpec>()
            for (line in nagoyaLines) lines[line.id] = line
            for (line in tokyoLines) lines[line.id] = line
            return lines
        }

    fun problems(): List<JapanExpansionTrackLevelProblem> {
        val found = mutableListOf<JapanExpansionTrackLevelProblem>()
        val spec = specLines
        val external = LinkedHashMap<String, ExternalTrackLine>()
        for (line in externalLines) {
            external.putIfAbsent(line.lineID, line)
        }
        val portalSystems = portalCatalog.flatMap { it.systemIDs }.toSet()

        for (line in externalLines) {
            if (spec[line.lineID] != null) {
                found += JapanExpansionTrackLevelProblem.DuplicateID(line.lineID)
            }
            val system = lineSystemPrefix(line.lineID)
            if (!line.provisional && system !in portalSystems) {
                found += JapanExpansionTrackLevelProblem.ExternalNotProvisional(line.lineID)
            }
        }
        val idLists: List<List<String>> = listOf(
            externalLines.map { it.lineID },
            segments.map { it.id },
            crossings.map { it.id },
            portalAnchors.map { it.portalID },
            pendingItems.map { it.id },
        )
        for (ids in idLists) {
            found += duplicates(ids)
        }

        // Segments: on a known line, in its region, its stations covered once each in order.
        val coveredMain = mutableMapOf<String, MutableList<String>>()
        val coveredBranch = mutableMapOf<String, MutableList<String>>()
        val tierAt = mutableMapOf<String, MutableList<ExpansionTrackElevationTier>>()
        for (segment in segments) {
            val specLine = spec[segment.lineID]
            if (specLine != null) {
                if (segment.region != specLine.region) {
                    found += JapanExpansionTrackLevelProblem.WrongRegion(segment.id)
                }
                val codes = if (segment.branch) specLine.branch else specLine.main
                val start = codes.indexOf(segment.from)
                val end = codes.indexOf(segment.to)
                if (start < 0 || end < 0 || start > end) {
                    found += JapanExpansionTrackLevelProblem.SegmentRange(segment.id)
                    continue
                }
                val run = codes.subList(start, end + 1)
                if (segment.branch) {
                    coveredBranch.getOrPut(segment.lineID) { mutableListOf() }.addAll(run)
                } else {
                    coveredMain.getOrPut(segment.lineID) { mutableListOf() }.addAll(run)
                }
                for (code in run) {
                    tierAt.getOrPut("${segment.lineID}|$code") { mutableListOf() }
                        .addAll(listOf(segment.tier) + segment.deckTiers)
                }
            } else if (external[segment.lineID] != null) {
                if (segment.from.isEmpty() || segment.to.isEmpty()) {
                    found += JapanExpansionTrackLevelProblem.SegmentRange(segment.id)
                }
                if (segment.from == segment.to) {
                    tierAt.getOrPut("${segment.lineID}|${segment.from}") { mutableListOf() }
                        .addAll(listOf(segment.tier) + segment.deckTiers)
                }
            } else {
                found += JapanExpansionTrackLevelProblem.UnknownLine(segment.lineID)
            }
        }
        for ((id, line) in spec.entries.sortedBy { it.key }) {
            val haveMain = coveredMain[id].orEmpty()
            val haveBranch = coveredBranch[id].orEmpty()
            if (haveMain != line.main) {
                found += JapanExpansionTrackLevelProblem.Coverage(line = id, branch = false)
            }
            if (haveBranch != line.branch) {
                found += JapanExpansionTrackLevelProblem.Coverage(line = id, branch = true)
            }
        }

        // Crossings: known lines and stations, the segments' tiers, the right classes, safe clearances.
        if (crossings.size < JapanExpansionTrackLevelSpec.MINIMUM_CROSSINGS) {
            found += JapanExpansionTrackLevelProblem.TooFewCrossings(crossings.size)
        }
        for (crossing in crossings) {
            for (level in crossing.levels) {
                for (ref in level.lines) {
                    val expected: TractionClearanceClass?
                    val specLine = spec[ref.lineID]
                    val externalLine = external[ref.lineID]
                    if (specLine != null) {
                        if (ref.station !in (specLine.main + specLine.branch + specLine.extra)) {
                            found += JapanExpansionTrackLevelProblem.UnknownStation(line = ref.lineID, station = ref.station)
                        }
                        if (specLine.region != crossing.region) {
                            found += JapanExpansionTrackLevelProblem.WrongRegion(crossing.id)
                        }
                        expected = specLine.traction
                    } else if (externalLine != null) {
                        expected = externalLine.traction
                    } else {
                        found += JapanExpansionTrackLevelProblem.UnknownLine(ref.lineID)
                        continue
                    }
                    if (expected != null && expected != ref.traction) {
                        found += JapanExpansionTrackLevelProblem.TractionMismatch(
                            line = ref.lineID,
                            stated = ref.traction,
                            expected = expected,
                        )
                    }
                    if (level.tier !in tierAt["${ref.lineID}|${ref.station}"].orEmpty()) {
                        found += JapanExpansionTrackLevelProblem.CrossingTierMismatch(
                            crossing = crossing.id,
                            line = ref.lineID,
                            station = ref.station,
                        )
                    }
                }
            }
            found += JapanExpansionTrackLevelSpec.clearanceProblems(inCrossing = crossing)
        }

        // Portals: the catalog's four, the same tier on both sides, inside their tunnels.
        for (id in JapanExpansionTrackLevelSpec.REQUIRED_PORTALS) {
            if (portalAnchors.none { it.portalID == id }) {
                found += JapanExpansionTrackLevelProblem.PortalMissing(id)
            }
        }
        for (anchor in portalAnchors) {
            val portal = JapanExpansionTrackLevelSpec.borderPortal(id = anchor.portalID, inCatalog = portalCatalog)
            if (portal == null) {
                found += JapanExpansionTrackLevelProblem.PortalMissing(anchor.portalID)
                continue
            }
            val lineSystem = lineSystemPrefix(anchor.lineID)
            if (portal.fromRegion != anchor.fromRegion ||
                portal.toRegion != anchor.toRegion ||
                portal.tunnelSectionID != anchor.tunnelSectionID ||
                anchor.systemID !in portal.systemIDs ||
                lineSystem != anchor.systemID ||
                external[anchor.lineID]?.provisional != false
            ) {
                found += JapanExpansionTrackLevelProblem.PortalMismatch(anchor.portalID)
            }
            if (anchor.fromSideTier != anchor.toSideTier) {
                found += JapanExpansionTrackLevelProblem.PortalStep(anchor.portalID)
            }
            val tunnel = anchor.tunnelSectionID
            if (tunnel != null) {
                val inside = segments.any { it.id == tunnel && it.lineID == anchor.lineID && it.tier == MOUNTAIN_TUNNEL }
                if (!inside || anchor.fromSideTier != MOUNTAIN_TUNNEL || anchor.toSideTier != MOUNTAIN_TUNNEL) {
                    found += JapanExpansionTrackLevelProblem.PortalTunnel(anchor.portalID)
                }
            } else if (anchor.fromSideTier.isEnclosed || anchor.toSideTier.isEnclosed) {
                found += JapanExpansionTrackLevelProblem.PortalTunnel(anchor.portalID)
            }
        }

        // Pending: one item for every template row, none for a settled one.
        val templates = LinkedHashMap<String, TrackElevationPendingScope>()
        for (segment in segments) {
            if (segment.surveyStatus == TEMPLATE_BASELINE) templates[segment.id] = SEGMENT
        }
        for (crossing in crossings) {
            if (crossing.surveyStatus == TEMPLATE_BASELINE) templates[crossing.id] = CROSSING
        }
        for (anchor in portalAnchors) {
            if (anchor.surveyStatus == TEMPLATE_BASELINE) templates[anchor.portalID] = PORTAL
        }
        for ((id, scope) in templates.entries.sortedBy { it.key }) {
            if (TrackElevationPending(id = id, scope = scope) !in pendingItems) {
                found += JapanExpansionTrackLevelProblem.PendingMissing(id)
            }
        }
        for (item in pendingItems) {
            if (item.scope != GENERAL && templates[item.id] != item.scope) {
                found += JapanExpansionTrackLevelProblem.PendingDangling(item.id)
            }
        }

        return found.distinct()
    }

    private fun duplicates(ids: List<String>): List<JapanExpansionTrackLevelProblem> {
        val seen = mutableSetOf<String>()
        val found = mutableListOf<JapanExpansionTrackLevelProblem>()
        for (id in ids) {
            if (!seen.add(id)) {
                found += JapanExpansionTrackLevelProblem.DuplicateID(id)
            }
        }
        return found
    }

    /** Matches Swift's `String(lineID.split(separator: ":", maxSplits: 1).first ?? "")`. */
    private fun lineSystemPrefix(lineID: String): String =
        lineID.trimStart(':').substringBefore(':')
}
