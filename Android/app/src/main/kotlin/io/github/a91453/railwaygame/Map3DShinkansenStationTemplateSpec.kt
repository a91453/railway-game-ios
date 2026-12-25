package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ShinkansenCanopyStyle.BUTTERFLY
import io.github.a91453.railwaygame.ShinkansenCanopyStyle.CANTILEVER
import io.github.a91453.railwaygame.ShinkansenCanopyStyle.FULL_SPAN_VAULT
import io.github.a91453.railwaygame.ShinkansenConcourseClass.LARGE
import io.github.a91453.railwaygame.ShinkansenConcourseClass.MEDIUM
import io.github.a91453.railwaygame.ShinkansenConcourseClass.SMALL
import io.github.a91453.railwaygame.ShinkansenCorridorOperator.JR_CENTRAL_TOKAIDO
import io.github.a91453.railwaygame.ShinkansenCorridorOperator.JR_WEST_SANYO
import io.github.a91453.railwaygame.ShinkansenStationTopology.MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH
import io.github.a91453.railwaygame.ShinkansenStationTopology.TWO_ISLAND_FOUR_TRACK_ALL_STOP
import io.github.a91453.railwaygame.ShinkansenStationTopology.TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP
import io.github.a91453.railwaygame.ShinkansenStationTopology.TWO_SIDE_TWO_PASS_THROUGH
import io.github.a91453.railwaygame.ShinkansenTopologyVariant.STANDARD
import io.github.a91453.railwaygame.ShinkansenTopologyVariant.THREE_TRACK_REFUGE_VARIANT
import io.github.a91453.railwaygame.ShinkansenTunnelPortalArrangement.BOTH_ENDS
import io.github.a91453.railwaygame.ShinkansenTunnelPortalArrangement.NONE
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import java.text.Normalizer
import kotlin.math.abs

/*
 * Decision 2078: the Android copy of iOS's decision 1482
 * (Sources/GamePresentation/Map3DShinkansenStationTemplateSpec.swift), the
 * templates the Tōkaidō and San'yō Shinkansen's middle stations are built from
 * instead of a model of each: 11 on the Tōkaidō (JR Central), 10 on the San'yō
 * (JR West), and Okayama and Hiroshima as the reference prototype of a large
 * island-platform stop. Pure values, no renderer: [Map3DShinkansenStationGeometryBuilder]
 * turns an entry into boxes (metres, +x along the platforms, +y across them, +z
 * up, the ground at z 0). Nothing draws them yet, on iOS or here.
 *
 * Colours are ARGB (`0xAARRGGBB`). Types, fields and functions have their Swift
 * names. Map3DShinkansenStationTemplateEngineTest reads the Swift file and holds
 * every table, constant and default to it, so change the two together.
 */
internal object Map3DShinkansenStationTemplateSpec {
    /** Every template, the Tōkaidō's from Tokyo, then the San'yō's from Shin-Osaka. */
    val ALL: List<ShinkansenStationTemplateEntry> = listOf(
        // Tōkaidō Shinkansen (JR Central): the middle stations.
        row(
            "tokaido-odawara", 1, "小田原", "小田原", "Odawara", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = MEDIUM, landmark = "odawara-castle",
        ),
        row(
            "tokaido-atami", 2, "熱海", "熱海", "Atami", JR_CENTRAL_TOKAIDO, TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP,
            height = 7.5, canopy = CANTILEVER, portals = BOTH_ENDS,
            pending = false, concourse = SMALL, landmark = "atami-onsen-hillside",
        ),
        row(
            "tokaido-mishima", 3, "三島", "三島", "Mishima", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE, variant = THREE_TRACK_REFUGE_VARIANT,
            pending = false, concourse = MEDIUM, landmark = "rakujuen-spring-garden",
        ),
        row(
            "tokaido-shin-fuji", 4, "新富士", "新富士", "Shin-Fuji", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "mt-fuji-backdrop",
        ),
        row(
            "tokaido-shizuoka", 5, "靜岡", "静岡", "Shizuoka", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = LARGE, landmark = "sunpu-castle-park",
        ),
        row(
            "tokaido-kakegawa", 6, "掛川", "掛川", "Kakegawa", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "kakegawa-castle",
        ),
        row(
            "tokaido-hamamatsu", 7, "濱松", "浜松", "Hamamatsu", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = LARGE, landmark = "act-city-tower",
        ),
        row(
            "tokaido-toyohashi", 8, "豐橋", "豊橋", "Toyohashi", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = MEDIUM, landmark = "toyohashi-ekimae-tram",
        ),
        row(
            "tokaido-mikawa-anjo", 9, "三河安城", "三河安城", "Mikawa-Anjō", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "nishi-mikawa-farmland",
        ),
        row(
            "tokaido-gifu-hashima", 10, "岐阜羽島", "岐阜羽島", "Gifu-Hashima", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "nobi-plain-paddies",
        ),
        row(
            "tokaido-maibara", 11, "米原", "米原", "Maibara", JR_CENTRAL_TOKAIDO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = MEDIUM, landmark = "ibuki-snow-belt",
        ),
        // San'yō Shinkansen (JR West): the middle stations, and Okayama and
        // Hiroshima as the large island-platform reference prototype.
        row(
            "sanyo-shin-kobe", 1, "新神戶", "新神戸", "Shin-Kobe", JR_WEST_SANYO, TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP,
            height = 12.0, canopy = FULL_SPAN_VAULT, portals = BOTH_ENDS,
            pending = false, concourse = MEDIUM, landmark = "rokko-tunnel-nunobiki-falls",
        ),
        row(
            "sanyo-nishi-akashi", 2, "西明石", "西明石", "Nishi-Akashi", JR_WEST_SANYO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "harima-coast-plain",
        ),
        row(
            "sanyo-himeji", 3, "姬路", "姫路", "Himeji", JR_WEST_SANYO, MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH,
            height = 10.5, canopy = BUTTERFLY, portals = NONE,
            pending = false, concourse = MEDIUM, landmark = "himeji-castle-axis",
        ),
        row(
            "sanyo-aioi", 4, "相生", "相生", "Aioi", JR_WEST_SANYO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "aioi-bay-shipyard",
        ),
        row(
            "sanyo-okayama", 5, "岡山", "岡山", "Okayama", JR_WEST_SANYO, TWO_ISLAND_FOUR_TRACK_ALL_STOP,
            height = 9.5, canopy = BUTTERFLY, portals = NONE,
            pending = false, concourse = LARGE, landmark = "okayama-castle-korakuen",
        ),
        row(
            "sanyo-shin-kurashiki", 6, "新倉敷", "新倉敷", "Shin-Kurashiki", JR_WEST_SANYO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "kurashiki-bikan-gateway",
        ),
        row(
            "sanyo-fukuyama", 7, "福山", "福山", "Fukuyama", JR_WEST_SANYO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 13.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = MEDIUM, landmark = "fukuyama-castle",
        ),
        row(
            "sanyo-shin-onomichi", 8, "新尾道", "新尾道", "Shin-Onomichi", JR_WEST_SANYO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 11.0, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "onomichi-hills",
        ),
        row(
            "sanyo-mihara", 9, "三原", "三原", "Mihara", JR_WEST_SANYO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 12.0, canopy = CANTILEVER, portals = NONE,
            pending = true, concourse = MEDIUM, landmark = "mihara-castle-ruins",
        ),
        row(
            "sanyo-higashi-hiroshima", 10, "東廣島", "東広島", "Higashi-Hiroshima", JR_WEST_SANYO, TWO_SIDE_TWO_PASS_THROUGH,
            height = 9.5, canopy = CANTILEVER, portals = NONE,
            pending = false, concourse = SMALL, landmark = "kamo-plateau",
        ),
        row(
            "sanyo-hiroshima", 11, "廣島", "広島", "Hiroshima", JR_WEST_SANYO, TWO_ISLAND_FOUR_TRACK_ALL_STOP,
            height = 9.5, canopy = BUTTERFLY, portals = NONE,
            pending = false, tram = true, concourse = LARGE, landmark = "hiroshima-minamoa-2f-tram",
        ),
        row(
            "sanyo-shin-iwakuni", 12, "新岩國", "新岩国", "Shin-Iwakuni", JR_WEST_SANYO, MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH,
            height = 9.5, canopy = BUTTERFLY, portals = NONE,
            pending = false, concourse = SMALL, landmark = "kintaikyo-gateway",
        ),
    )

    /** The number of templates on each corridor (Okayama and Hiroshima counted on the San'yō). */
    val EXPECTED_COUNTS: Map<ShinkansenCorridorOperator, Int> = mapOf(JR_CENTRAL_TOKAIDO to 11, JR_WEST_SANYO to 12)

    /** The template [id], if there is one. */
    fun entry(id: String): ShinkansenStationTemplateEntry? = ALL.firstOrNull { it.id == id }

    /** The templates on a corridor, in station order. */
    fun entries(on: ShinkansenCorridorOperator): List<ShinkansenStationTemplateEntry> =
        ALL.filter { it.corridorOperator == on }.sortedBy { it.sequence }

    /** The templates of a topology, in catalogue order. */
    fun entries(with: ShinkansenStationTopology): List<ShinkansenStationTemplateEntry> = ALL.filter { it.topology == with }

    /**
     * What is wrong with the catalogue: repeated ids, a corridor's count or
     * station order, and each entry's own problems. Empty when sound.
     */
    fun problems(of: List<ShinkansenStationTemplateEntry> = ALL): List<String> {
        val found = mutableListOf<String>()
        val seen = mutableSetOf<String>()
        for (entry in of) {
            // Swift takes an accented letter written as one character or two as the same.
            if (!seen.add(Normalizer.normalize(entry.id, Normalizer.Form.NFC))) found += "${entry.id}: id repeated"
            found += entry.problems()
        }
        for (corridor in ShinkansenCorridorOperator.entries) {
            val sequences = of.filter { it.corridorOperator == corridor }.map { it.sequence }.sorted()
            if (sequences.size != EXPECTED_COUNTS[corridor]) {
                found += "${corridor.rawValue}: ${sequences.size} templates, expected ${EXPECTED_COUNTS[corridor] ?: 0}"
            }
            if (sequences != (1..sequences.size).toList()) {
                found += "${corridor.rawValue}: station order is not 1…${sequences.size}"
            }
        }
        return found
    }

    private fun row(
        id: String, sequence: Int, zhName: String, jaName: String, enName: String,
        corridor: ShinkansenCorridorOperator, topology: ShinkansenStationTopology,
        height: Double, canopy: ShinkansenCanopyStyle, portals: ShinkansenTunnelPortalArrangement,
        variant: ShinkansenTopologyVariant = STANDARD, pending: Boolean, tram: Boolean = false,
        concourse: ShinkansenConcourseClass, landmark: String,
    ) = ShinkansenStationTemplateEntry(
        id = id, sequence = sequence, zhName = zhName, jaName = jaName, enName = enName,
        corridorOperator = corridor, topology = topology, topologyVariant = variant,
        viaductHeightMeters = height,
        platformLengthMeters = ShinkansenStationDimensions.SIXTEEN_CAR_PLATFORM_LENGTH,
        canopyStyle = canopy, tunnelPortals = portals,
        passingTrackVerificationPending = pending, elevatedTramLinkReserved = tram,
        concourseClass = concourse, landmarkTag = landmark,
        dimensions = ShinkansenStationDimensions.standard(concourse),
    )
}

// The kinds

/** Which company's corridor a station is on: its band colour and palette. */
internal enum class ShinkansenCorridorOperator(val rawValue: String) {
    /** JR Central's Tōkaidō Shinkansen (Tokyo–Shin-Osaka). */
    JR_CENTRAL_TOKAIDO("jrCentralTokaido"),

    /** JR West's San'yō Shinkansen (Shin-Osaka–Hakata). */
    JR_WEST_SANYO("jrWestSanyo"),
    ;

    val livery: ShinkansenStationLiveryPalette
        get() = when (this) {
            JR_CENTRAL_TOKAIDO -> ShinkansenStationLiveryPalette.JR_CENTRAL
            JR_WEST_SANYO -> ShinkansenStationLiveryPalette.JR_WEST
        }
}

/** The four track and platform arrangements of the templates. */
internal enum class ShinkansenStationTopology(val rawValue: String) {
    /**
     * Two side platforms on the outer tracks, two through tracks in the middle:
     * four tracks (the standard elevated passing station).
     */
    TWO_SIDE_TWO_PASS_THROUGH("twoSideTwoPassThrough"),

    /** Two side platforms, no through track, a tunnel at each end: two tracks (Atami, Shin-Kobe). */
    TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP("twoSideTunnelBracketedAllStop"),

    /**
     * One side and one island platform on three stopping tracks, two through
     * tracks in the middle: five tracks (Himeji, Shin-Iwakuni).
     */
    MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH("mixedIslandSideThreeTrackTwoPassThrough"),

    /**
     * Two island platforms on four stopping tracks, no through track (the
     * large-station prototype: Okayama, Hiroshima).
     */
    TWO_ISLAND_FOUR_TRACK_ALL_STOP("twoIslandFourTrackAllStop"),
    ;

    val stoppingTrackCount: Int
        get() = when (this) {
            TWO_SIDE_TWO_PASS_THROUGH -> 2
            TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP -> 2
            MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH -> 3
            TWO_ISLAND_FOUR_TRACK_ALL_STOP -> 4
        }

    val passThroughTrackCount: Int
        get() = when (this) {
            TWO_SIDE_TWO_PASS_THROUGH, MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH -> 2
            TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP, TWO_ISLAND_FOUR_TRACK_ALL_STOP -> 0
        }

    val trackCount: Int get() = stoppingTrackCount + passThroughTrackCount

    val sidePlatformCount: Int
        get() = when (this) {
            TWO_SIDE_TWO_PASS_THROUGH, TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP -> 2
            MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH -> 1
            TWO_ISLAND_FOUR_TRACK_ALL_STOP -> 0
        }

    val islandPlatformCount: Int
        get() = when (this) {
            TWO_SIDE_TWO_PASS_THROUGH, TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP -> 0
            MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH -> 1
            TWO_ISLAND_FOUR_TRACK_ALL_STOP -> 2
        }

    val platformCount: Int get() = sidePlatformCount + islandPlatformCount
}

/** A note on a station whose real track layout differs from its topology's in a way the template does not draw. */
internal enum class ShinkansenTopologyVariant(val rawValue: String) {
    STANDARD("standard"),

    /**
     * Mishima: one platform road is a third refuge track; drawn as the standard
     * four-track passing station until the layout is surveyed.
     */
    THREE_TRACK_REFUGE_VARIANT("threeTrackRefugeVariant"),
}

/** The platform roofs. */
internal enum class ShinkansenCanopyStyle(val rawValue: String) {
    /**
     * A flat roof over each platform on one row of columns (a side platform's
     * along its back, an island's down its middle).
     */
    CANTILEVER("cantilever"),

    /** Each platform's roof two wings over a lower gutter on its middle row of columns. */
    BUTTERFLY("butterfly"),

    /**
     * One roof over every platform and track, its crown raised, on a row of
     * columns at each outer platform's back.
     */
    FULL_SPAN_VAULT("fullSpanVault"),
}

/** Tunnel portals at the station's ends. */
internal enum class ShinkansenTunnelPortalArrangement(val rawValue: String) {
    NONE("none"),
    BOTH_ENDS("bothEnds"),
    ;

    val hasPortals: Boolean get() = this == BOTH_ENDS
}

/** The size of the concourse under the viaduct: [length] along the platforms, [depth] across them, metres. */
internal enum class ShinkansenConcourseClass(val rawValue: String, val length: Double, val depth: Double) {
    SMALL("small", length = 48.0, depth = 16.0),
    MEDIUM("medium", length = 64.0, depth = 20.0),
    LARGE("large", length = 120.0, depth = 28.0),
}

// Dimensions

/**
 * The engineering numbers of a template, metres. The defaults are the standard
 * elevated Shinkansen station; [problems] checks each against its allowed range.
 */
internal data class ShinkansenStationDimensions(
    /** Standard gauge. */
    val trackGauge: Double = 1.435,
    /** Between the two main lines' centres (and the two through tracks'). */
    val trackCenterSpacing: Double = 4.30,
    /** Between a through track and the stopping track beside it. */
    val passToStopTrackSpacing: Double = 4.60,
    /** From a stopping track's centre to its platform's edge: half the structure gauge at platform height. */
    val structureGaugeHalfWidth: Double = 1.725,
    val trackSlabHalfWidth: Double = 1.5,
    val trackSlabThickness: Double = 0.20,
    val railHeight: Double = 0.15,
    /** Platform top over the rail top (the Shinkansen's high platform). */
    val platformHeightAboveRail: Double = 1.25,
    val sidePlatformWidth: Double = 6.5,
    val islandPlatformWidth: Double = 10.5,
    val soundBarrierHeight: Double = 2.3,
    val pierSpacing: Double = 27.0,
    /** Between the AC 25 kV overhead line's portal frames. */
    val catenaryPortalSpacing: Double = 45.0,
    /** Contact wire over the rail top. */
    val contactWireHeight: Double = 5.0,
    val concourseLength: Double = 64.0,
    val concourseDepth: Double = 20.0,
    /** How far the yellow warning strip stands above the platform top. */
    val warningStripLift: Double = 0.02,
    /** From a platform's end to the middle of the tunnel portal beyond it. */
    val portalOffset: Double = 20.0,
    /** The viaduct beyond each platform end where there is no portal. */
    val approachLength: Double = 20.0,
) {
    /** Each number outside its range. Empty when sound. */
    fun problems(): List<String> {
        val tolerance = 1e-9
        val found = mutableListOf<String>()
        fun check(ok: Boolean, what: () -> String) {
            if (!ok) found += what()
        }
        fun text(value: Double) = swiftDescription(value)
        check(abs(trackGauge - TRACK_GAUGE_METERS) < tolerance) { "trackGauge ${text(trackGauge)} is not ${text(TRACK_GAUGE_METERS)}" }
        check(trackCenterSpacing >= MINIMUM_TRACK_CENTER_SPACING - tolerance) {
            "trackCenterSpacing ${text(trackCenterSpacing)} below ${text(MINIMUM_TRACK_CENTER_SPACING)}"
        }
        check(passToStopTrackSpacing >= MINIMUM_TRACK_CENTER_SPACING - tolerance) {
            "passToStopTrackSpacing ${text(passToStopTrackSpacing)} below ${text(MINIMUM_TRACK_CENTER_SPACING)}"
        }
        check(structureGaugeHalfWidth in STRUCTURE_GAUGE_HALF_WIDTH_RANGE) {
            "structureGaugeHalfWidth ${text(structureGaugeHalfWidth)} outside 1.70…1.75"
        }
        check(trackSlabHalfWidth > 0 && trackSlabHalfWidth < structureGaugeHalfWidth) {
            "trackSlabHalfWidth ${text(trackSlabHalfWidth)} reaches the platform edge"
        }
        check(trackSlabThickness > 0 && railHeight > 0) { "track slab and rail must have height" }
        check(abs(platformHeightAboveRail - PLATFORM_HEIGHT_ABOVE_RAIL_METERS) < tolerance) {
            "platformHeightAboveRail ${text(platformHeightAboveRail)} is not 1.25"
        }
        check(sidePlatformWidth in SIDE_PLATFORM_WIDTH_RANGE) { "sidePlatformWidth ${text(sidePlatformWidth)} outside 5.5…7.5" }
        check(islandPlatformWidth in ISLAND_PLATFORM_WIDTH_RANGE) { "islandPlatformWidth ${text(islandPlatformWidth)} outside 9.0…12.0" }
        check(soundBarrierHeight in SOUND_BARRIER_HEIGHT_RANGE) { "soundBarrierHeight ${text(soundBarrierHeight)} outside 2.0…2.6" }
        check(pierSpacing in PIER_SPACING_RANGE) { "pierSpacing ${text(pierSpacing)} outside 24.0…30.0" }
        check(catenaryPortalSpacing in CATENARY_PORTAL_SPACING_RANGE) {
            "catenaryPortalSpacing ${text(catenaryPortalSpacing)} outside 40.0…50.0"
        }
        check(abs(contactWireHeight - CONTACT_WIRE_HEIGHT_METERS) < tolerance) { "contactWireHeight ${text(contactWireHeight)} is not 5.0" }
        check(concourseLength > 0 && concourseDepth > 0) { "concourse must have a size" }
        check(warningStripLift >= MINIMUM_WARNING_STRIP_LIFT - tolerance) { "warningStripLift ${text(warningStripLift)} below 0.02" }
        check(portalOffset > 2 && approachLength > 2) { "portalOffset and approachLength must clear the platform end" }
        return found
    }

    companion object {
        const val TRACK_GAUGE_METERS = 1.435
        const val MINIMUM_TRACK_CENTER_SPACING = 4.30
        val STRUCTURE_GAUGE_HALF_WIDTH_RANGE = 1.70..1.75
        const val STANDARD_VIADUCT_DECK_HEIGHT = 9.5
        val VIADUCT_DECK_HEIGHT_RANGE = 7.5..14.0

        /** A 16-car N700S or N700A is about 404.7 m; the platform keeps a margin. */
        const val SIXTEEN_CAR_TRAIN_LENGTH = 404.7
        const val SIXTEEN_CAR_PLATFORM_LENGTH = 410.0
        val SIDE_PLATFORM_WIDTH_RANGE = 5.5..7.5
        val ISLAND_PLATFORM_WIDTH_RANGE = 9.0..12.0
        const val PLATFORM_HEIGHT_ABOVE_RAIL_METERS = 1.25
        val SOUND_BARRIER_HEIGHT_RANGE = 2.0..2.6
        val PIER_SPACING_RANGE = 24.0..30.0
        val CATENARY_PORTAL_SPACING_RANGE = 40.0..50.0
        const val CONTACT_WIRE_HEIGHT_METERS = 5.0
        const val MINIMUM_WARNING_STRIP_LIFT = 0.02

        /** Faces of the same direction closer than this must not overlap. */
        const val MINIMUM_COPLANAR_OFFSET = 0.015

        /** The standard numbers with [concourse]'s size. */
        fun standard(concourse: ShinkansenConcourseClass) =
            ShinkansenStationDimensions(concourseLength = concourse.length, concourseDepth = concourse.depth)
    }
}

// Colours

/**
 * A corridor's colours, ARGB (`0xAARRGGBB`, alpha always FF). The 3D map draws no
 * letters: the name boards are blocks of the corridor's band colour on white.
 */
internal data class ShinkansenStationLiveryPalette(
    val viaductConcrete: UInt,
    val soundBarrier: UInt,
    val trackSlab: UInt,
    val rail: UInt,
    val platformSurface: UInt,
    val warningStrip: UInt,
    val platformFence: UInt,
    val canopyRoof: UInt,
    val canopySteel: UInt,
    val catenarySteel: UInt,
    val contactWire: UInt,
    val concourseWall: UInt,
    val concourseGlassNight: UInt,
    val canopyLightNight: UInt,
    val portalConcrete: UInt,
    val hillside: UInt,
    val nameBoard: UInt,
    val corridorBand: UInt,
) {
    /** Every colour, in declaration order. */
    val allColors: List<UInt>
        get() = listOf(
            viaductConcrete, soundBarrier, trackSlab, rail, platformSurface, warningStrip, platformFence,
            canopyRoof, canopySteel, catenarySteel, contactWire, concourseWall, concourseGlassNight,
            canopyLightNight, portalConcrete, hillside, nameBoard, corridorBand,
        )

    companion object {
        /** The Tōkaidō's: JR Central's orange band. */
        val JR_CENTRAL = ShinkansenStationLiveryPalette(
            viaductConcrete = 0xFFCFCBC2u,
            soundBarrier = 0xFFDADCDDu,
            trackSlab = 0xFF7E786Du,
            rail = 0xFF6E7379u,
            platformSurface = 0xFFDCD6C8u,
            warningStrip = 0xFFF2C94Cu,
            platformFence = 0xFFC9CED4u,
            canopyRoof = 0xFFC4C8D6u,
            canopySteel = 0xFF8A9099u,
            catenarySteel = 0xFF8A9099u,
            contactWire = 0xFF2B2F36u,
            concourseWall = 0xFFE3DCCBu,
            concourseGlassNight = 0xFFFFE2A6u,
            canopyLightNight = 0xFFFFE2A6u,
            portalConcrete = 0xFF8B9096u,
            hillside = 0xFF9DB07Eu,
            nameBoard = 0xFFEDEFF0u,
            corridorBand = 0xFFFF7F00u,
        )

        /** The San'yō's: JR West's blue band. */
        val JR_WEST = ShinkansenStationLiveryPalette(
            viaductConcrete = 0xFFCFCBC2u,
            soundBarrier = 0xFFDADCDDu,
            trackSlab = 0xFF7E786Du,
            rail = 0xFF6E7379u,
            platformSurface = 0xFFDCD6C8u,
            warningStrip = 0xFFF2C94Cu,
            platformFence = 0xFFC9CED4u,
            canopyRoof = 0xFFC8CDD2u,
            canopySteel = 0xFF8A9099u,
            catenarySteel = 0xFF8A9099u,
            contactWire = 0xFF2B2F36u,
            concourseWall = 0xFFE3DCCBu,
            concourseGlassNight = 0xFFFFE2A6u,
            canopyLightNight = 0xFFFFE2A6u,
            portalConcrete = 0xFF8B9096u,
            hillside = 0xFF9DB07Eu,
            nameBoard = 0xFFEDEFF0u,
            corridorBand = 0xFF0072BCu,
        )

        /** [argb] without its alpha: `0xRRGGBB`. */
        fun rgb(argb: UInt): UInt = argb and 0x00FFFFFFu
    }
}

// The entry

/** One station's template. */
internal data class ShinkansenStationTemplateEntry(
    val id: String,
    /**
     * The station's place on its corridor (1 the nearest Tokyo on the Tōkaidō,
     * the nearest Shin-Osaka on the San'yō), counting only the templates.
     */
    val sequence: Int,
    val zhName: String,
    val jaName: String,
    val enName: String,
    val corridorOperator: ShinkansenCorridorOperator,
    val topology: ShinkansenStationTopology,
    val topologyVariant: ShinkansenTopologyVariant,
    /** The viaduct deck's top over the ground. */
    val viaductHeightMeters: Double,
    val platformLengthMeters: Double,
    val canopyStyle: ShinkansenCanopyStyle,
    val tunnelPortals: ShinkansenTunnelPortalArrangement,
    /** Whether the station's through tracks are still to be checked against a track plan (Mihara). */
    val passingTrackVerificationPending: Boolean,
    /**
     * Hiroshima: the 2025 station building (minamoa) and the tram's second-floor
     * entry, a place kept for them in the concourse.
     */
    val elevatedTramLinkReserved: Boolean,
    val concourseClass: ShinkansenConcourseClass,
    /** The landmark or setting the station is known by, for whoever places scenery next to it. */
    val landmarkTag: String,
    val dimensions: ShinkansenStationDimensions,
) {
    val livery: ShinkansenStationLiveryPalette get() = corridorOperator.livery

    /** Okayama and Hiroshima: the large-station reference prototype. */
    val isLargeReferencePrototype: Boolean get() = topology == TWO_ISLAND_FOUR_TRACK_ALL_STOP

    /** What is wrong with this entry. Empty when sound. */
    fun problems(): List<String> {
        val found = dimensions.problems().map { "$id: $it" }.toMutableList()
        if (id.isEmpty() || zhName.isEmpty() || jaName.isEmpty() || enName.isEmpty() || landmarkTag.isEmpty()) {
            found += "$id: a name or the landmark tag is empty"
        }
        if (sequence < 1) found += "$id: sequence $sequence below 1"
        if (viaductHeightMeters !in ShinkansenStationDimensions.VIADUCT_DECK_HEIGHT_RANGE) {
            found += "$id: viaduct height ${swiftDescription(viaductHeightMeters)} outside 7.5…14.0"
        }
        if (platformLengthMeters < ShinkansenStationDimensions.SIXTEEN_CAR_PLATFORM_LENGTH) {
            found += "$id: platform ${swiftDescription(platformLengthMeters)} m shorter than 410 m"
        }
        if (abs(dimensions.concourseLength - concourseClass.length) > 1e-9 || abs(dimensions.concourseDepth - concourseClass.depth) > 1e-9) {
            found += "$id: concourse size is not its class's"
        }
        if ((topology == TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP) != tunnelPortals.hasPortals) {
            found += "$id: tunnel portals only, and always, at a tunnel-bracketed station"
        }
        if (passingTrackVerificationPending && topology.passThroughTrackCount == 0) {
            found += "$id: no through track to verify"
        }
        if (elevatedTramLinkReserved && !isLargeReferencePrototype) {
            found += "$id: the tram link is kept only at a large station"
        }
        for (color in livery.allColors) {
            if (color shr 24 != 0xFFu) found += "$id: colour ${color.toString(16)} is not opaque"
        }
        return found
    }
}

/**
 * [value] as Swift prints a `Double`: the fewest digits that read back as the same
 * number, `1e-05` and `1e+16` where Kotlin writes `1.0E-5` and `1.0E16`. Kotlin's
 * own text is not always the shortest before Java 19, nor on every Android.
 */
internal fun swiftDescription(value: Double): String {
    if (value.isNaN()) return "nan"
    if (value.isInfinite()) return if (value > 0) "inf" else "-inf"
    val sign = if (value.toRawBits() < 0) "-" else ""
    val size = abs(value)
    if (size == 0.0) return "${sign}0.0"
    val exact = BigDecimal(size)
    val shortest = (1..17).firstNotNullOf { digits ->
        // The nearest; of two as near, the even one, so that one comes first.
        listOf(RoundingMode.HALF_EVEN, RoundingMode.DOWN, RoundingMode.UP).map { exact.round(MathContext(digits, it)) }
            .filter { it.toDouble() == size }.minByOrNull { (it - exact).abs() }
    }.stripTrailingZeros()
    val digits = shortest.unscaledValue().toString()
    // The number is 0.digits times ten to this.
    val point = digits.length - shortest.scale()
    return sign + when {
        point < -3 || size > 9_007_199_254_740_992.0 -> {
            val exponent = point - 1
            val fraction = if (digits.length > 1) "." + digits.drop(1) else ""
            "${digits.first()}${fraction}e${if (exponent < 0) "-" else "+"}${abs(exponent).toString().padStart(2, '0')}"
        }
        point <= 0 -> "0." + "0".repeat(-point) + digits
        point >= digits.length -> digits + "0".repeat(point - digits.length) + ".0"
        else -> digits.take(point) + "." + digits.drop(point)
    }
}
