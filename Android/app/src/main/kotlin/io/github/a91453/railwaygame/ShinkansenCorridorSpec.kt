package io.github.a91453.railwaygame

/*
 * Decision 2125: the Android 1:1 port of iOS decision 1480
 * (`Sources/GamePresentation/ShinkansenCorridorSpec.swift`,
 * SHINKANSEN-CORRIDOR-SPEC): the Tokaido and Sanyo Shinkansen as one corridor
 * from Tokyo to Hakata across five region maps (`jp-tokyo`, `jp-nagoya`,
 * `jp-kansai`, `jp-sanyo`, `fukuoka`): its 35 stations in order, their names,
 * readings, km, region, platform layout and building; the four border portals
 * the corridor crosses, with a speed limit each way; the stops and formations
 * of the Nozomi, Hikari, Kodama, Mizuho and Sakura; and the six PLATEAU
 * stations' registration points and Shinkansen rail heights the regions' maps
 * join at.
 *
 * Data and checks only: nothing here lays track, sells a line, opens a region,
 * changes a map pack, a save or GameCore. Whole numbers only, as GameCore keeps
 * them: km in tenths, places in ten-millionths of a degree, rail heights in
 * centimetres.
 *
 * Reuses [Map3DCorridorRegion] (from `Map3DCorridorLandscapeSpec.kt`) for
 * GameCore's `RegionID`. Swift's `ShinkansenCorridorStation` is
 * [ShinkansenCorridorSpecStation] here: the departure board
 * (`ShinkansenDepartureBoardSpec.kt`) already has a type of that name.
 *
 * Change iOS first: `ShinkansenCorridorAndTokyoTimetableSpecTest` holds every
 * table to `tools/japan-corridor/shinkansen_corridor_spec.json`, the Swift
 * source and GameCore's `MultiRegionContracts.swift`.
 */

// GameCore snapshots

/**
 * GameCore's `GeoAnchor`: a place in ten-millionths of a degree. Made with
 * [orNull], which refuses one out of range.
 */
internal data class ShinkansenCorridorGeoAnchor(
    val latitude: Long,
    val longitude: Long,
) {
    init {
        require(isValid(latitude, longitude)) { "Out of range: $latitude, $longitude" }
    }

    companion object {
        /** 90°: a pole. */
        const val MAXIMUM_LATITUDE: Long = 900_000_000L

        /** 180°, itself out of range (180° east is 180° west). */
        const val LONGITUDE_LIMIT: Long = 1_800_000_000L

        fun isValid(latitude: Long, longitude: Long): Boolean =
            latitude in -MAXIMUM_LATITUDE..MAXIMUM_LATITUDE && longitude in -LONGITUDE_LIMIT until LONGITUDE_LIMIT

        fun orNull(latitude: Long, longitude: Long): ShinkansenCorridorGeoAnchor? =
            if (isValid(latitude, longitude)) ShinkansenCorridorGeoAnchor(latitude, longitude) else null
    }
}

/**
 * GameCore's `BorderPortalSpec` (decision 1245), every field of it: where a
 * railway leaves one region's map for the next.
 */
internal data class ShinkansenCorridorBorderPortal(
    val id: String,
    val fromRegion: Map3DCorridorRegion,
    val toRegion: Map3DCorridorRegion,
    val position: ShinkansenCorridorGeoAnchor,
    /** Which way a train from [fromRegion] to [toRegion] runs, in whole degrees from north. */
    val headingDegrees: Int,
    val systemIDs: List<String>,
    /** `null` where the line crosses in the open or the tunnel has no name. */
    val tunnelSectionID: String?,
    val handoverSpeedLimitKmh: Int,
) {
    /** Whether it joins [a] and [b], either way round. */
    fun connects(a: Map3DCorridorRegion, b: Map3DCorridorRegion): Boolean =
        (fromRegion == a && toRegion == b) || (fromRegion == b && toRegion == a)

    /** The region on its other side from [region], `null` when it does not touch it. */
    fun regionAcross(region: Map3DCorridorRegion): Map3DCorridorRegion? = when (region) {
        fromRegion -> toRegion
        toRegion -> fromRegion
        else -> null
    }

    /** Which way a train leaving [region] through it runs; `null` when it does not touch it. */
    fun headingLeaving(region: Map3DCorridorRegion): Int? = when (region) {
        fromRegion -> headingDegrees
        toRegion -> (headingDegrees + 180) % 360
        else -> null
    }
}

/** GameCore's `BorderPortalCatalog.japan`, every portal and field of it. */
internal object ShinkansenCorridorBorderPortalCatalog {
    val ALL: List<ShinkansenCorridorBorderPortal> = listOf(
        ShinkansenCorridorBorderPortal(
            id = "portal-kanmon",
            fromRegion = Map3DCorridorRegion.FUKUOKA,
            toRegion = Map3DCorridorRegion.JP_SANYO,
            position = ShinkansenCorridorGeoAnchor(342_275_036L, 1_321_866_577L),
            headingDegrees = 29,
            systemIDs = listOf("sanyoshinkansen"),
            tunnelSectionID = "sanyo-iwakuni-tunnel",
            handoverSpeedLimitKmh = 300,
        ),
        ShinkansenCorridorBorderPortal(
            id = "portal-sanyo-kansai",
            fromRegion = Map3DCorridorRegion.JP_SANYO,
            toRegion = Map3DCorridorRegion.JP_KANSAI,
            position = ShinkansenCorridorGeoAnchor(346_978_189L, 1_351_523_830L),
            headingDegrees = 80,
            systemIDs = listOf("sanyoshinkansen"),
            tunnelSectionID = "sanyo-kobe-tunnel",
            handoverSpeedLimitKmh = 275,
        ),
        ShinkansenCorridorBorderPortal(
            id = "portal-tokaido-central",
            fromRegion = Map3DCorridorRegion.JP_KANSAI,
            toRegion = Map3DCorridorRegion.JP_NAGOYA,
            position = ShinkansenCorridorGeoAnchor(353_610_561L, 1_364_133_866L),
            headingDegrees = 95,
            systemIDs = listOf("tokaidoshinkansen"),
            tunnelSectionID = null,
            handoverSpeedLimitKmh = 285,
        ),
        ShinkansenCorridorBorderPortal(
            id = "portal-tokaido-east",
            fromRegion = Map3DCorridorRegion.JP_NAGOYA,
            toRegion = Map3DCorridorRegion.JP_TOKYO,
            position = ShinkansenCorridorGeoAnchor(351_039_112L, 1_390_197_404L),
            headingDegrees = 98,
            systemIDs = listOf("tokaidoshinkansen"),
            tunnelSectionID = "tokaido-shin-tanna-tunnel",
            handoverSpeedLimitKmh = 285,
        ),
        ShinkansenCorridorBorderPortal(
            id = "portal-hokuriku-south",
            fromRegion = Map3DCorridorRegion.JP_KANSAI,
            toRegion = Map3DCorridorRegion.JP_HOKURIKU,
            position = ShinkansenCorridorGeoAnchor(357_476_813L, 1_361_350_306L),
            headingDegrees = 17,
            systemIDs = listOf("hokurikushinkansen"),
            tunnelSectionID = "hokuriku-shin-hokuriku-tunnel",
            handoverSpeedLimitKmh = 260,
        ),
    )

    fun portal(
        id: String,
        inPortals: List<ShinkansenCorridorBorderPortal> = ALL,
    ): ShinkansenCorridorBorderPortal? = inPortals.firstOrNull { it.id == id }
}

// Lines and stations

/** The two lines of the corridor, under their `RealRailways` system ids. */
internal enum class ShinkansenCorridorLine(
    val rawValue: String,
    /**
     * This project's station codes: `TK01` (Tokyo) to `TK17` (Shin-Osaka),
     * `SY01` (Hakata) to `SY19` (Shin-Osaka).
     */
    val codePrefix: String,
    val jaName: String,
    val enName: String,
    val stationCount: Int,
    /**
     * Fare km (営業キロ) end to end, in tenths: Sanyo's by the Gantoku Line from
     * Tokuyama west, as fares count it (its own is 644.0 km).
     */
    val operatingKmTenths: Int,
    /** Route length (実キロ) end to end, in tenths. */
    val actualKmTenths: Int,
    val maxSpeedKmh: Int,
) {
    TOKAIDO(
        rawValue = "tokaidoshinkansen",
        codePrefix = "TK",
        jaName = "東海道新幹線",
        enName = "Tokaido Shinkansen",
        stationCount = 17,
        operatingKmTenths = 5_526,
        actualKmTenths = 5_154,
        maxSpeedKmh = 285,
    ),
    SANYO(
        rawValue = "sanyoshinkansen",
        codePrefix = "SY",
        jaName = "山陽新幹線",
        enName = "Sanyo Shinkansen",
        stationCount = 19,
        operatingKmTenths = 6_223,
        actualKmTenths = 5_537,
        maxSpeedKmh = 300,
    ),
    ;

    /**
     * Both lines: 1,435 mm, AC 25 kV 60 Hz overhead (the Tokaido too, east of
     * the Fuji River, through its frequency converters).
     */
    val gaugeMm: Int get() = 1_435
    val electrification: String get() = "AC 25 kV 60 Hz overhead"

    companion object {
        fun fromRaw(raw: String): ShinkansenCorridorLine? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * Whether a value was read from two agreeing sources (or the repository's own
 * records), or is still to be checked.
 */
internal enum class ShinkansenCorridorCertainty(val rawValue: String) {
    VERIFIED("verified"),
    PENDING_VERIFICATION("pendingVerification"),
}

/** Platform faces and tracks at a station's Shinkansen level. */
internal data class ShinkansenPlatformLayout(
    val faces: Int,
    /** Tracks beside a platform. */
    val platformTracks: Int,
    /** Main tracks with no platform, for trains passing at speed. */
    val passTracks: Int,
    /** The operator's track numbers, where the repository has them. */
    val trackNumbers: String? = null,
) {
    /** The same counts, track numbers aside. */
    fun hasShape(of: ShinkansenPlatformLayout): Boolean =
        faces == of.faces && platformTracks == of.platformTracks && passTracks == of.passTracks
}

/**
 * The shapes a shared Shinkansen station building is made in, and [BESPOKE] for
 * a station that fits none.
 */
internal enum class ShinkansenStationLayoutClass(
    val rawValue: String,
    /** The layout of the class, `null` for [BESPOKE]. */
    val shape: ShinkansenPlatformLayout?,
) {
    /** 相対式 2 面 2 線＋通過線 2: two side platforms, two pass tracks. */
    TWO_SIDE_TWO_PASS("twoSideTwoPass", ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2)),

    /** 島式 2 面 4 線: two islands, four platform tracks, none passing. */
    TWO_ISLAND_FOUR_TRACK("twoIslandFourTrack", ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0)),

    /** 相対式 2 面 2 線: two side platforms, no pass track. */
    TWO_SIDE_NO_PASS("twoSideNoPass", ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 0)),

    /** 相対式 2 面 2 線＋通過線 1: two side platforms, one pass track. */
    TWO_SIDE_ONE_PASS("twoSideOnePass", ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 1)),
    BESPOKE("bespoke", null),
    ;

    val isTemplate: Boolean get() = this != BESPOKE

    companion object {
        /** The four a shared template is made for. */
        val TEMPLATES: List<ShinkansenStationLayoutClass> =
            listOf(TWO_SIDE_TWO_PASS, TWO_ISLAND_FOUR_TRACK, TWO_SIDE_NO_PASS, TWO_SIDE_ONE_PASS)
    }
}

/** Where a station's building comes from. */
internal enum class ShinkansenStationBuilding(val rawValue: String) {
    /** The PLATEAU model of decision 1405. */
    PLATEAU("plateau"),

    /** One of the shared intermediate-station templates. */
    SHARED_TEMPLATE("sharedTemplate"),

    /** A model of its own, still to be made (or its region pack's). */
    OWN_MODEL("ownModel"),
}

/** A station's place on one of the two lines. */
internal data class ShinkansenCorridorLineStop(
    val code: String,
    /** Fare km from the line's start, in tenths. */
    val operatingKmTenths: Int,
    /** Route km from the line's start, in tenths. */
    val actualKmTenths: Int,
)

/** One station of the corridor (Swift's `ShinkansenCorridorStation`). */
internal data class ShinkansenCorridorSpecStation(
    /** Its id in the JSON, `shin-osaka`. */
    val id: String,
    val jaName: String,
    /** The reading in hiragana. */
    val kana: String,
    /** The Traditional Chinese name, as the game's maps write it. */
    val zhName: String,
    val enName: String,
    val region: Map3DCorridorRegion,
    val tokaido: ShinkansenCorridorLineStop?,
    val sanyo: ShinkansenCorridorLineStop?,
    val kmCertainty: ShinkansenCorridorCertainty,
    val layout: ShinkansenPlatformLayout?,
    val layoutClass: ShinkansenStationLayoutClass?,
    val layoutCertainty: ShinkansenCorridorCertainty,
    val building: ShinkansenStationBuilding,
) {
    fun stop(on: ShinkansenCorridorLine): ShinkansenCorridorLineStop? = when (on) {
        ShinkansenCorridorLine.TOKAIDO -> tokaido
        ShinkansenCorridorLine.SANYO -> sanyo
    }

    val lines: List<ShinkansenCorridorLine> get() = ShinkansenCorridorLine.entries.filter { stop(it) != null }

    /**
     * Fare km from Tokyo, in tenths: the Tokaido's, or all of it and the
     * Sanyo's beyond Shin-Osaka.
     */
    val corridorOperatingKmTenths: Int?
        get() = tokaido?.operatingKmTenths
            ?: sanyo?.let { ShinkansenCorridorLine.TOKAIDO.operatingKmTenths + it.operatingKmTenths }

    /** Route km from Tokyo, in tenths. */
    val corridorActualKmTenths: Int?
        get() = tokaido?.actualKmTenths
            ?: sanyo?.let { ShinkansenCorridorLine.TOKAIDO.actualKmTenths + it.actualKmTenths }
}

// Border portals

/** Which way a train runs along the corridor. */
internal enum class ShinkansenCorridorDirection(val rawValue: String) {
    /** Towards Tokyo. */
    EASTBOUND("eastbound"),

    /** Towards Hakata. */
    WESTBOUND("westbound"),
}

/**
 * One of `BorderPortalCatalog`'s portals as the corridor crosses it: between
 * which two stations, and how fast each way. Its place, regions, heading and
 * tunnel are GameCore's ([catalogEntry]).
 */
internal data class ShinkansenCorridorPortal(
    val id: String,
    val line: ShinkansenCorridorLine,
    /** The station on its Tokyo side. */
    val eastStation: String,
    /** The station on its Hakata side. */
    val westStation: String,
    val eastboundSpeedLimitKmh: Int,
    val westboundSpeedLimitKmh: Int,
    /** The tunnel's Japanese name, `null` where it has none on the map. */
    val tunnelJa: String?,
) {
    /** GameCore's portal of the same id among [inPortals]. */
    fun catalogEntry(
        inPortals: List<ShinkansenCorridorBorderPortal> = ShinkansenCorridorBorderPortalCatalog.ALL,
    ): ShinkansenCorridorBorderPortal? = ShinkansenCorridorBorderPortalCatalog.portal(id, inPortals)

    fun speedLimitKmh(direction: ShinkansenCorridorDirection): Int = when (direction) {
        ShinkansenCorridorDirection.EASTBOUND -> eastboundSpeedLimitKmh
        ShinkansenCorridorDirection.WESTBOUND -> westboundSpeedLimitKmh
    }

    /**
     * Which way a train running [direction] heads through it, in whole degrees
     * from north: GameCore's heading leaving the region behind it. Every
     * corridor portal's `fromRegion` is its western side.
     */
    fun heading(
        direction: ShinkansenCorridorDirection,
        inPortals: List<ShinkansenCorridorBorderPortal> = ShinkansenCorridorBorderPortalCatalog.ALL,
    ): Int? {
        val portal = catalogEntry(inPortals) ?: return null
        return when (direction) {
            ShinkansenCorridorDirection.EASTBOUND -> portal.headingLeaving(portal.fromRegion)
            ShinkansenCorridorDirection.WESTBOUND -> portal.headingLeaving(portal.toRegion)
        }
    }

    companion object {
        val CORRIDOR: List<ShinkansenCorridorPortal> = listOf(
            ShinkansenCorridorPortal(
                id = "portal-tokaido-east",
                line = ShinkansenCorridorLine.TOKAIDO,
                eastStation = "atami",
                westStation = "mishima",
                eastboundSpeedLimitKmh = 285,
                westboundSpeedLimitKmh = 285,
                tunnelJa = "新丹那トンネル",
            ),
            ShinkansenCorridorPortal(
                id = "portal-tokaido-central",
                line = ShinkansenCorridorLine.TOKAIDO,
                eastStation = "gifu-hashima",
                westStation = "maibara",
                eastboundSpeedLimitKmh = 285,
                westboundSpeedLimitKmh = 285,
                tunnelJa = null,
            ),
            ShinkansenCorridorPortal(
                id = "portal-sanyo-kansai",
                line = ShinkansenCorridorLine.SANYO,
                eastStation = "shin-kobe",
                westStation = "nishi-akashi",
                eastboundSpeedLimitKmh = 275,
                westboundSpeedLimitKmh = 275,
                tunnelJa = "神戸トンネル",
            ),
            ShinkansenCorridorPortal(
                id = "portal-kanmon",
                line = ShinkansenCorridorLine.SANYO,
                eastStation = "hiroshima",
                westStation = "shin-iwakuni",
                eastboundSpeedLimitKmh = 300,
                westboundSpeedLimitKmh = 300,
                tunnelJa = "岩国トンネル",
            ),
        )
    }
}

// Train types

/** The five train types of the corridor. */
internal enum class ShinkansenServiceType(
    val rawValue: String,
    val jaName: String,
    val zhName: String,
    val enName: String,
) {
    NOZOMI("nozomi", "のぞみ", "希望", "Nozomi"),
    HIKARI("hikari", "ひかり", "光", "Hikari"),
    KODAMA("kodama", "こだま", "回聲", "Kodama"),
    MIZUHO("mizuho", "みずほ", "瑞穗", "Mizuho"),
    SAKURA("sakura", "さくら", "櫻花", "Sakura"),
    ;

    /** The names are already kana; the reading is the name. */
    val kana: String get() = jaName
}

/** A train as the 3D map draws it: a model key (`Map3DN700S.key` and the rest) and its cars. */
internal data class ShinkansenFormation(
    val modelKey: String,
    val cars: Int,
) {
    companion object {
        /** `Map3DN700S.key`, `Map3DN700A.key`, `Map3DKyushuN700.key`, `Map3DShinkansen500.key`, `Map3DSeries700.key`. */
        const val N700S_KEY: String = "n700s"
        const val N700A_KEY: String = "n700a"
        const val KYUSHU_N700_KEY: String = "kyushuN700"
        const val SERIES_500_KEY: String = "shinkansen500"
        const val SERIES_700_KEY: String = "series700"

        /** `Map3DKyushuN700.cars` and `Map3DShinkansen500.cars`. */
        const val KYUSHU_N700_CARS: Int = 8
        const val SERIES_500_CARS: Int = 8

        val N700S_16 = ShinkansenFormation(N700S_KEY, cars = 16)
        val KYUSHU_N700 = ShinkansenFormation(KYUSHU_N700_KEY, cars = KYUSHU_N700_CARS)
        val SERIES_500 = ShinkansenFormation(SERIES_500_KEY, cars = SERIES_500_CARS)

        /** The models a corridor train may be drawn with. */
        val KNOWN_MODEL_KEYS: Set<String> =
            setOf(N700S_KEY, N700A_KEY, KYUSHU_N700_KEY, SERIES_500_KEY, SERIES_700_KEY)
    }
}

/**
 * The part of a train type's run on one line, and the trains it runs there, the
 * first the usual one.
 */
internal data class ShinkansenServiceSegment(
    val line: ShinkansenCorridorLine,
    val from: String,
    val to: String,
    val formations: List<ShinkansenFormation>,
)

/** Where a train type runs on beyond Hakata. */
internal data class ShinkansenKyushuContinuation(
    val system: String,
    /** The game's through service line (`ShinkansenThroughRuns.realLineID`). */
    val realLineID: String,
    val terminusJa: String,
)

/**
 * A train type's run: how far it reaches, its trains on each line, where every
 * train of it stops and where only some do.
 */
internal data class ShinkansenServiceRule(
    val type: ShinkansenServiceType,
    /** One train runs across Shin-Osaka from one line onto the other. */
    val isThrough: Boolean,
    /** The farthest it runs, east end first. */
    val rangeStart: String,
    val rangeEnd: String,
    val segments: List<ShinkansenServiceSegment>,
    /** Where every train of the type stops, east to west. */
    val requiredStops: List<String>,
    /** Where some trains stop. */
    val optionalStops: List<String>,
    val continuesOnto: ShinkansenKyushuContinuation?,
) {
    val stops: Set<String> get() = requiredStops.toSet() + optionalStops

    /** The trains it runs on [on], empty where it does not run there. */
    fun formations(on: ShinkansenCorridorLine): List<ShinkansenFormation> =
        segments.filter { it.line == on }.flatMap { it.formations }

    companion object {
        /** `ShinkansenThroughRuns.realLineID`. */
        const val THROUGH_REAL_LINE_ID: String = "kyushushinkansen:THROUGH"

        val THROUGH_TO_KYUSHU = ShinkansenKyushuContinuation(
            system = "kyushushinkansen",
            realLineID = THROUGH_REAL_LINE_ID,
            terminusJa = "鹿児島中央",
        )

        val CORRIDOR: List<ShinkansenServiceRule> = listOf(
            ShinkansenServiceRule(
                type = ShinkansenServiceType.NOZOMI,
                isThrough = true,
                rangeStart = "tokyo",
                rangeEnd = "hakata",
                segments = listOf(
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.TOKAIDO,
                        from = "tokyo",
                        to = "shin-osaka",
                        formations = listOf(ShinkansenFormation.N700S_16),
                    ),
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.SANYO,
                        from = "shin-osaka",
                        to = "hakata",
                        formations = listOf(ShinkansenFormation.N700S_16),
                    ),
                ),
                requiredStops = listOf(
                    "tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka",
                    "shin-kobe", "okayama", "hiroshima", "kokura", "hakata",
                ),
                optionalStops = listOf("himeji", "fukuyama", "tokuyama", "shin-yamaguchi"),
                continuesOnto = null,
            ),
            ShinkansenServiceRule(
                type = ShinkansenServiceType.HIKARI,
                isThrough = true,
                rangeStart = "tokyo",
                rangeEnd = "okayama",
                segments = listOf(
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.TOKAIDO,
                        from = "tokyo",
                        to = "shin-osaka",
                        formations = listOf(ShinkansenFormation.N700S_16),
                    ),
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.SANYO,
                        from = "shin-osaka",
                        to = "okayama",
                        formations = listOf(ShinkansenFormation.N700S_16),
                    ),
                ),
                requiredStops = listOf("tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka"),
                optionalStops = listOf(
                    "odawara", "atami", "mishima", "shizuoka", "hamamatsu", "toyohashi",
                    "gifu-hashima", "maibara", "shin-kobe", "nishi-akashi", "himeji", "aioi",
                    "okayama",
                ),
                continuesOnto = null,
            ),
            ShinkansenServiceRule(
                type = ShinkansenServiceType.KODAMA,
                isThrough = false,
                rangeStart = "tokyo",
                rangeEnd = "hakata",
                segments = listOf(
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.TOKAIDO,
                        from = "tokyo",
                        to = "shin-osaka",
                        formations = listOf(ShinkansenFormation.N700S_16),
                    ),
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.SANYO,
                        from = "shin-osaka",
                        to = "hakata",
                        formations = listOf(ShinkansenFormation.SERIES_500, ShinkansenFormation.KYUSHU_N700),
                    ),
                ),
                requiredStops = ShinkansenCorridorSpec.STATIONS.map { it.id },
                optionalStops = emptyList(),
                continuesOnto = null,
            ),
            ShinkansenServiceRule(
                type = ShinkansenServiceType.MIZUHO,
                isThrough = false,
                rangeStart = "shin-osaka",
                rangeEnd = "hakata",
                segments = listOf(
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.SANYO,
                        from = "shin-osaka",
                        to = "hakata",
                        formations = listOf(ShinkansenFormation.KYUSHU_N700),
                    ),
                ),
                requiredStops = listOf("shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"),
                optionalStops = listOf("himeji"),
                continuesOnto = THROUGH_TO_KYUSHU,
            ),
            ShinkansenServiceRule(
                type = ShinkansenServiceType.SAKURA,
                isThrough = false,
                rangeStart = "shin-osaka",
                rangeEnd = "hakata",
                segments = listOf(
                    ShinkansenServiceSegment(
                        line = ShinkansenCorridorLine.SANYO,
                        from = "shin-osaka",
                        to = "hakata",
                        formations = listOf(ShinkansenFormation.KYUSHU_N700),
                    ),
                ),
                requiredStops = listOf("shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"),
                optionalStops = listOf("himeji", "fukuyama", "tokuyama", "shin-yamaguchi"),
                continuesOnto = THROUGH_TO_KYUSHU,
            ),
        )
    }
}

// PLATEAU stations

/**
 * Where a PLATEAU station's model is registered on the map (decision 1405's
 * bounding-box centre) and the height of its Shinkansen rails, the constants a
 * region's map joins the corridor at.
 */
internal data class ShinkansenCorridorPlateauStation(
    val id: String,
    /** Ten-millionths of a degree, as `GeoAnchor`. */
    val latitude: Long,
    val longitude: Long,
    /** The Shinkansen level's rail height in the model, in centimetres. */
    val railHeightCm: Int,
    val isElevated: Boolean,
    val trackNumbers: String?,
    val layoutJa: String,
) {
    /** `null` when the place is out of range. */
    val anchor: ShinkansenCorridorGeoAnchor? get() = ShinkansenCorridorGeoAnchor.orNull(latitude, longitude)

    companion object {
        val CORRIDOR: List<ShinkansenCorridorPlateauStation> = listOf(
            ShinkansenCorridorPlateauStation(
                id = "tokyo",
                latitude = 356_811_621L,
                longitude = 1_397_671_837L,
                railHeightCm = 852,
                isElevated = true,
                trackNumbers = "14–19",
                layoutJa = "3 面 6 線",
            ),
            ShinkansenCorridorPlateauStation(
                id = "shinagawa",
                latitude = 356_291_573L,
                longitude = 1_397_394_131L,
                railHeightCm = 50,
                isElevated = false,
                trackNumbers = "21–24",
                layoutJa = "2 面 4 線",
            ),
            ShinkansenCorridorPlateauStation(
                id = "shin-yokohama",
                latitude = 355_073_721L,
                longitude = 1_396_176_041L,
                railHeightCm = 850,
                isElevated = true,
                trackNumbers = null,
                layoutJa = "2 面 4 線",
            ),
            ShinkansenCorridorPlateauStation(
                id = "hamamatsu",
                latitude = 347_038_240L,
                longitude = 1_377_351_811L,
                railHeightCm = 852,
                isElevated = true,
                trackNumbers = null,
                layoutJa = "相對式 2 面 2 線＋通過線 2",
            ),
            ShinkansenCorridorPlateauStation(
                id = "toyohashi",
                latitude = 347_628_747L,
                longitude = 1_373_815_645L,
                railHeightCm = 0,
                isElevated = false,
                trackNumbers = null,
                layoutJa = "2 面 3 線",
            ),
            ShinkansenCorridorPlateauStation(
                id = "nagoya",
                latitude = 351_706_855L,
                longitude = 1_368_818_302L,
                railHeightCm = 700,
                isElevated = true,
                trackNumbers = "14–17",
                layoutJa = "2 面 4 線",
            ),
        )
    }
}

// Still to be verified

/** A value still to be checked before the corridor is wired. */
internal data class ShinkansenCorridorPending(
    /** A station id, a portal id or `services`. */
    val scope: String,
    val field: String,
) {
    companion object {
        /** What the stations leave unverified: their layout or their km. */
        fun derived(from: List<ShinkansenCorridorSpecStation>): List<ShinkansenCorridorPending> =
            from.flatMap { station ->
                buildList {
                    if (station.layoutCertainty == ShinkansenCorridorCertainty.PENDING_VERIFICATION) {
                        add(ShinkansenCorridorPending(station.id, "layout"))
                    }
                    if (station.kmCertainty == ShinkansenCorridorCertainty.PENDING_VERIFICATION) {
                        add(ShinkansenCorridorPending(station.id, "km"))
                    }
                }
            }

        /**
         * Beyond the stations: the tunnel east of Maibara has no name on the
         * map, and trains an hour are left to each region's timetable.
         */
        val FIXED: List<ShinkansenCorridorPending> = listOf(
            ShinkansenCorridorPending("portal-tokaido-central", "tunnelSectionID"),
            ShinkansenCorridorPending("services", "tph"),
        )

        val corridor: List<ShinkansenCorridorPending> get() = derived(ShinkansenCorridorSpec.STATIONS) + FIXED
    }
}

// The corridor

internal object ShinkansenCorridorSpec {
    /** The regions the corridor runs through, from Tokyo. */
    val REGIONS: List<Map3DCorridorRegion> = listOf(
        Map3DCorridorRegion.JP_TOKYO,
        Map3DCorridorRegion.JP_NAGOYA,
        Map3DCorridorRegion.JP_KANSAI,
        Map3DCorridorRegion.JP_SANYO,
        Map3DCorridorRegion.FUKUOKA,
    )

    /** The one station both lines share. */
    const val SHARED_STATION_ID: String = "shin-osaka"
    const val EXPECTED_STATIONS: Int = 35

    /** Fare and route km, Tokyo to Hakata, in tenths. */
    const val OPERATING_KM_TENTHS: Int = 11_749
    const val ACTUAL_KM_TENTHS: Int = 10_691

    /** The 35 stations from Tokyo to Hakata. */
    val STATIONS: List<ShinkansenCorridorSpecStation> = listOf(
        ShinkansenCorridorSpecStation(
            id = "tokyo",
            jaName = "東京",
            kana = "とうきょう",
            zhName = "東京",
            enName = "Tokyo",
            region = Map3DCorridorRegion.JP_TOKYO,
            tokaido = ShinkansenCorridorLineStop("TK01", operatingKmTenths = 0, actualKmTenths = 0),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 3, platformTracks = 6, passTracks = 0, trackNumbers = "14–19"),
            layoutClass = ShinkansenStationLayoutClass.BESPOKE,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.PLATEAU,
        ),
        ShinkansenCorridorSpecStation(
            id = "shinagawa",
            jaName = "品川",
            kana = "しながわ",
            zhName = "品川",
            enName = "Shinagawa",
            region = Map3DCorridorRegion.JP_TOKYO,
            tokaido = ShinkansenCorridorLineStop("TK02", operatingKmTenths = 68, actualKmTenths = 68),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0, trackNumbers = "21–24"),
            layoutClass = ShinkansenStationLayoutClass.TWO_ISLAND_FOUR_TRACK,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.PLATEAU,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-yokohama",
            jaName = "新横浜",
            kana = "しんよこはま",
            zhName = "新橫濱",
            enName = "Shin-Yokohama",
            region = Map3DCorridorRegion.JP_TOKYO,
            tokaido = ShinkansenCorridorLineStop("TK03", operatingKmTenths = 288, actualKmTenths = 255),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0),
            layoutClass = ShinkansenStationLayoutClass.TWO_ISLAND_FOUR_TRACK,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.PLATEAU,
        ),
        ShinkansenCorridorSpecStation(
            id = "odawara",
            jaName = "小田原",
            kana = "おだわら",
            zhName = "小田原",
            enName = "Odawara",
            region = Map3DCorridorRegion.JP_TOKYO,
            tokaido = ShinkansenCorridorLineStop("TK04", operatingKmTenths = 839, actualKmTenths = 767),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "atami",
            jaName = "熱海",
            kana = "あたみ",
            zhName = "熱海",
            enName = "Atami",
            region = Map3DCorridorRegion.JP_TOKYO,
            tokaido = ShinkansenCorridorLineStop("TK05", operatingKmTenths = 1_046, actualKmTenths = 954),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 0),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_NO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "mishima",
            jaName = "三島",
            kana = "みしま",
            zhName = "三島",
            enName = "Mishima",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK06", operatingKmTenths = 1_207, actualKmTenths = 1_113),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 1),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_ONE_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-fuji",
            jaName = "新富士",
            kana = "しんふじ",
            zhName = "新富士",
            enName = "Shin-Fuji",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK07", operatingKmTenths = 1_462, actualKmTenths = 1_350),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "shizuoka",
            jaName = "静岡",
            kana = "しずおか",
            zhName = "靜岡",
            enName = "Shizuoka",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK08", operatingKmTenths = 1_802, actualKmTenths = 1_674),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "kakegawa",
            jaName = "掛川",
            kana = "かけがわ",
            zhName = "掛川",
            enName = "Kakegawa",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK09", operatingKmTenths = 2_293, actualKmTenths = 2_113),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "hamamatsu",
            jaName = "浜松",
            kana = "はままつ",
            zhName = "濱松",
            enName = "Hamamatsu",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK10", operatingKmTenths = 2_571, actualKmTenths = 2_389),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.PLATEAU,
        ),
        ShinkansenCorridorSpecStation(
            id = "toyohashi",
            jaName = "豊橋",
            kana = "とよはし",
            zhName = "豐橋",
            enName = "Toyohashi",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK11", operatingKmTenths = 2_936, actualKmTenths = 2_742),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 1),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_ONE_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.PLATEAU,
        ),
        ShinkansenCorridorSpecStation(
            id = "mikawa-anjo",
            jaName = "三河安城",
            kana = "みかわあんじょう",
            zhName = "三河安城",
            enName = "Mikawa-Anjo",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK12", operatingKmTenths = 3_363, actualKmTenths = 3_128),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "nagoya",
            jaName = "名古屋",
            kana = "なごや",
            zhName = "名古屋",
            enName = "Nagoya",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK13", operatingKmTenths = 3_660, actualKmTenths = 3_420),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0, trackNumbers = "14–17"),
            layoutClass = ShinkansenStationLayoutClass.TWO_ISLAND_FOUR_TRACK,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.PLATEAU,
        ),
        ShinkansenCorridorSpecStation(
            id = "gifu-hashima",
            jaName = "岐阜羽島",
            kana = "ぎふはしま",
            zhName = "岐阜羽島",
            enName = "Gifu-Hashima",
            region = Map3DCorridorRegion.JP_NAGOYA,
            tokaido = ShinkansenCorridorLineStop("TK14", operatingKmTenths = 3_963, actualKmTenths = 3_671),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "maibara",
            jaName = "米原",
            kana = "まいばら",
            zhName = "米原",
            enName = "Maibara",
            region = Map3DCorridorRegion.JP_KANSAI,
            tokaido = ShinkansenCorridorLineStop("TK15", operatingKmTenths = 4_459, actualKmTenths = 4_082),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0),
            layoutClass = ShinkansenStationLayoutClass.TWO_ISLAND_FOUR_TRACK,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "kyoto",
            jaName = "京都",
            kana = "きょうと",
            zhName = "京都",
            enName = "Kyoto",
            region = Map3DCorridorRegion.JP_KANSAI,
            tokaido = ShinkansenCorridorLineStop("TK16", operatingKmTenths = 5_136, actualKmTenths = 4_763),
            sanyo = null,
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0),
            layoutClass = ShinkansenStationLayoutClass.TWO_ISLAND_FOUR_TRACK,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-osaka",
            jaName = "新大阪",
            kana = "しんおおさか",
            zhName = "新大阪",
            enName = "Shin-Osaka",
            region = Map3DCorridorRegion.JP_KANSAI,
            tokaido = ShinkansenCorridorLineStop("TK17", operatingKmTenths = 5_526, actualKmTenths = 5_154),
            sanyo = ShinkansenCorridorLineStop("SY19", operatingKmTenths = 0, actualKmTenths = 0),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-kobe",
            jaName = "新神戸",
            kana = "しんこうべ",
            zhName = "新神戶",
            enName = "Shin-Kobe",
            region = Map3DCorridorRegion.JP_KANSAI,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY18", operatingKmTenths = 369, actualKmTenths = 326),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 0),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_NO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "nishi-akashi",
            jaName = "西明石",
            kana = "にしあかし",
            zhName = "西明石",
            enName = "Nishi-Akashi",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY17", operatingKmTenths = 597, actualKmTenths = 548),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "himeji",
            jaName = "姫路",
            kana = "ひめじ",
            zhName = "姬路",
            enName = "Himeji",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY16", operatingKmTenths = 917, actualKmTenths = 859),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "aioi",
            jaName = "相生",
            kana = "あいおい",
            zhName = "相生",
            enName = "Aioi",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY15", operatingKmTenths = 1_124, actualKmTenths = 1_059),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "okayama",
            jaName = "岡山",
            kana = "おかやま",
            zhName = "岡山",
            enName = "Okayama",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY14", operatingKmTenths = 1_803, actualKmTenths = 1_609),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0, trackNumbers = "21–24"),
            layoutClass = ShinkansenStationLayoutClass.TWO_ISLAND_FOUR_TRACK,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-kurashiki",
            jaName = "新倉敷",
            kana = "しんくらしき",
            zhName = "新倉敷",
            enName = "Shin-Kurashiki",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY13", operatingKmTenths = 2_055, actualKmTenths = 1_867),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "fukuyama",
            jaName = "福山",
            kana = "ふくやま",
            zhName = "福山",
            enName = "Fukuyama",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY12", operatingKmTenths = 2_386, actualKmTenths = 2_177),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-onomichi",
            jaName = "新尾道",
            kana = "しんおのみち",
            zhName = "新尾道",
            enName = "Shin-Onomichi",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY11", operatingKmTenths = 2_587, actualKmTenths = 2_351),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "mihara",
            jaName = "三原",
            kana = "みはら",
            zhName = "三原",
            enName = "Mihara",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY10", operatingKmTenths = 2_702, actualKmTenths = 2_456),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "higashi-hiroshima",
            jaName = "東広島",
            kana = "ひがしひろしま",
            zhName = "東廣島",
            enName = "Higashi-Hiroshima",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY09", operatingKmTenths = 3_098, actualKmTenths = 2_765),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "hiroshima",
            jaName = "広島",
            kana = "ひろしま",
            zhName = "廣島",
            enName = "Hiroshima",
            region = Map3DCorridorRegion.JP_SANYO,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY08", operatingKmTenths = 3_416, actualKmTenths = 3_058),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 4, passTracks = 0, trackNumbers = "11–14"),
            layoutClass = ShinkansenStationLayoutClass.TWO_ISLAND_FOUR_TRACK,
            layoutCertainty = ShinkansenCorridorCertainty.VERIFIED,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-iwakuni",
            jaName = "新岩国",
            kana = "しんいわくに",
            zhName = "新岩國",
            enName = "Shin-Iwakuni",
            region = Map3DCorridorRegion.FUKUOKA,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY07", operatingKmTenths = 3_830, actualKmTenths = 3_500),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = ShinkansenPlatformLayout(faces = 2, platformTracks = 2, passTracks = 2),
            layoutClass = ShinkansenStationLayoutClass.TWO_SIDE_TWO_PASS,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.SHARED_TEMPLATE,
        ),
        ShinkansenCorridorSpecStation(
            id = "tokuyama",
            jaName = "徳山",
            kana = "とくやま",
            zhName = "德山",
            enName = "Tokuyama",
            region = Map3DCorridorRegion.FUKUOKA,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY06", operatingKmTenths = 4_301, actualKmTenths = 3_881),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-yamaguchi",
            jaName = "新山口",
            kana = "しんやまぐち",
            zhName = "新山口",
            enName = "Shin-Yamaguchi",
            region = Map3DCorridorRegion.FUKUOKA,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY05", operatingKmTenths = 4_744, actualKmTenths = 4_292),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "asa",
            jaName = "厚狭",
            kana = "あさ",
            zhName = "厚狹",
            enName = "Asa",
            region = Map3DCorridorRegion.FUKUOKA,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY04", operatingKmTenths = 5_095, actualKmTenths = 4_533),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "shin-shimonoseki",
            jaName = "新下関",
            kana = "しんしものせき",
            zhName = "新下關",
            enName = "Shin-Shimonoseki",
            region = Map3DCorridorRegion.FUKUOKA,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY03", operatingKmTenths = 5_361, actualKmTenths = 4_771),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "kokura",
            jaName = "小倉",
            kana = "こくら",
            zhName = "小倉",
            enName = "Kokura",
            region = Map3DCorridorRegion.FUKUOKA,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY02", operatingKmTenths = 5_551, actualKmTenths = 4_978),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
        ShinkansenCorridorSpecStation(
            id = "hakata",
            jaName = "博多",
            kana = "はかた",
            zhName = "博多",
            enName = "Hakata",
            region = Map3DCorridorRegion.FUKUOKA,
            tokaido = null,
            sanyo = ShinkansenCorridorLineStop("SY01", operatingKmTenths = 6_223, actualKmTenths = 5_537),
            kmCertainty = ShinkansenCorridorCertainty.VERIFIED,
            layout = null,
            layoutClass = null,
            layoutCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION,
            building = ShinkansenStationBuilding.OWN_MODEL,
        ),
    )

    /** Station [id], `null` when the corridor has none. */
    fun station(
        id: String,
        inStations: List<ShinkansenCorridorSpecStation> = STATIONS,
    ): ShinkansenCorridorSpecStation? = inStations.firstOrNull { it.id == id }

    /** Where station [id] is along the corridor, from Tokyo. */
    fun index(id: String, inStations: List<ShinkansenCorridorSpecStation> = STATIONS): Int? =
        inStations.indexOfFirst { it.id == id }.takeIf { it >= 0 }

    /** The stations of [line], in their order from Tokyo. */
    fun stationsOn(
        line: ShinkansenCorridorLine,
        inStations: List<ShinkansenCorridorSpecStation> = STATIONS,
    ): List<ShinkansenCorridorSpecStation> = inStations.filter { it.stop(line) != null }

    /** The stations in [region], in their order from Tokyo. */
    fun stationsIn(
        region: Map3DCorridorRegion,
        inStations: List<ShinkansenCorridorSpecStation> = STATIONS,
    ): List<ShinkansenCorridorSpecStation> = inStations.filter { it.region == region }

    /** The shared-template stations. */
    val templateStations: List<ShinkansenCorridorSpecStation>
        get() = STATIONS.filter { it.building == ShinkansenStationBuilding.SHARED_TEMPLATE }

    /**
     * The stations from [from] to [to] inclusive, in the order a train between
     * them calls; empty when either is not a corridor station.
     */
    fun span(
        from: String,
        to: String,
        inStations: List<ShinkansenCorridorSpecStation> = STATIONS,
    ): List<ShinkansenCorridorSpecStation> {
        val a = index(from, inStations) ?: return emptyList()
        val b = index(to, inStations) ?: return emptyList()
        return if (a <= b) inStations.subList(a, b + 1).toList() else inStations.subList(b, a + 1).reversed()
    }

    /** The portals a train from [from] to [to] runs through, in order. */
    fun portalsCrossed(
        from: String,
        to: String,
        inStations: List<ShinkansenCorridorSpecStation> = STATIONS,
        portals: List<ShinkansenCorridorPortal> = ShinkansenCorridorPortal.CORRIDOR,
    ): List<ShinkansenCorridorPortal> =
        span(from, to, inStations).zipWithNext().mapNotNull { (first, second) ->
            portals.firstOrNull {
                (it.eastStation == first.id && it.westStation == second.id) ||
                    (it.eastStation == second.id && it.westStation == first.id)
            }
        }

    /** The regions a train from [from] to [to] is in, in order, each once. */
    fun regionsCrossed(
        from: String,
        to: String,
        inStations: List<ShinkansenCorridorSpecStation> = STATIONS,
    ): List<Map3DCorridorRegion> = regionRuns(span(from, to, inStations))

    /** The regions of [stations] one after another, a run of one region once. */
    internal fun regionRuns(stations: List<ShinkansenCorridorSpecStation>): List<Map3DCorridorRegion> {
        val regions = ArrayList<Map3DCorridorRegion>()
        for (station in stations) {
            if (regions.lastOrNull() != station.region) regions.add(station.region)
        }
        return regions
    }

    /** The rule of [type]. */
    fun rule(
        type: ShinkansenServiceType,
        inRules: List<ShinkansenServiceRule> = ShinkansenServiceRule.CORRIDOR,
    ): ShinkansenServiceRule? = inRules.firstOrNull { it.type == type }

    /** The types some of whose trains stop at station [id]. */
    fun servicesCallingAt(
        id: String,
        inRules: List<ShinkansenServiceRule> = ShinkansenServiceRule.CORRIDOR,
    ): List<ShinkansenServiceType> = inRules.filter { id in it.stops }.map { it.type }

    /**
     * Whether one train of [type] can carry a passenger from [from] to [to]
     * without a change: both are stops of its, and where it is not a through
     * type, on the same one of its segments.
     */
    fun runsThrough(
        type: ShinkansenServiceType,
        from: String,
        to: String,
        rules: List<ShinkansenServiceRule> = ShinkansenServiceRule.CORRIDOR,
    ): Boolean {
        if (from == to) return false
        val found = rule(type, rules) ?: return false
        if (from !in found.stops || to !in found.stops) return false
        if (found.isThrough) return true
        return found.segments.any { segment ->
            val calls = span(segment.from, segment.to).map { it.id }.toSet()
            from in calls && to in calls
        }
    }
}

// Checker

/** What the checker finds wrong. */
internal sealed interface ShinkansenCorridorProblem {
    val detail: String

    data class CountMismatch(override val detail: String) : ShinkansenCorridorProblem
    data class DuplicateID(override val detail: String) : ShinkansenCorridorProblem
    data class DuplicateCode(override val detail: String) : ShinkansenCorridorProblem
    data class EmptyField(override val detail: String) : ShinkansenCorridorProblem
    data class NotHiragana(override val detail: String) : ShinkansenCorridorProblem
    data class CodeOutOfOrder(override val detail: String) : ShinkansenCorridorProblem
    data class KmNotIncreasing(override val detail: String) : ShinkansenCorridorProblem
    data class LineTotal(override val detail: String) : ShinkansenCorridorProblem
    data class RegionOrder(override val detail: String) : ShinkansenCorridorProblem
    data class SharedStation(override val detail: String) : ShinkansenCorridorProblem

    /** Two neighbouring stations in two regions with no portal between. */
    data class PortalMissing(override val detail: String) : ShinkansenCorridorProblem

    /** A portal not between the stations, regions or line it names. */
    data class PortalBroken(override val detail: String) : ShinkansenCorridorProblem

    /** A portal that is not `BorderPortalCatalog`'s, or not as it is. */
    data class PortalCatalogMismatch(override val detail: String) : ShinkansenCorridorProblem
    data class LayoutBroken(override val detail: String) : ShinkansenCorridorProblem
    data class TemplateBroken(override val detail: String) : ShinkansenCorridorProblem
    data class ServiceBroken(override val detail: String) : ShinkansenCorridorProblem
    data class FormationBroken(override val detail: String) : ShinkansenCorridorProblem
    data class PlateauBroken(override val detail: String) : ShinkansenCorridorProblem
    data class PendingMissing(override val detail: String) : ShinkansenCorridorProblem
    data class PendingSettled(override val detail: String) : ShinkansenCorridorProblem
}

internal data class ShinkansenCorridorChecker(
    val stations: List<ShinkansenCorridorSpecStation> = ShinkansenCorridorSpec.STATIONS,
    val portals: List<ShinkansenCorridorPortal> = ShinkansenCorridorPortal.CORRIDOR,
    val rules: List<ShinkansenServiceRule> = ShinkansenServiceRule.CORRIDOR,
    val plateau: List<ShinkansenCorridorPlateauStation> = ShinkansenCorridorPlateauStation.CORRIDOR,
    val pending: List<ShinkansenCorridorPending> = ShinkansenCorridorPending.corridor,
    /** GameCore's portals. */
    val catalog: List<ShinkansenCorridorBorderPortal> = ShinkansenCorridorBorderPortalCatalog.ALL,
) {
    /** Everything wrong with the tables, each problem once. */
    fun problems(): List<ShinkansenCorridorProblem> = (
        stationProblems() + orderProblems() + portalProblems() + layoutProblems() +
            serviceProblems() + plateauProblems() + pendingProblems()
        ).distinct()

    private fun stationProblems(): List<ShinkansenCorridorProblem> {
        val found = ArrayList<ShinkansenCorridorProblem>()
        if (stations.size != ShinkansenCorridorSpec.EXPECTED_STATIONS) {
            found.add(ShinkansenCorridorProblem.CountMismatch("stations ${stations.size}"))
        }
        val ids = HashSet<String>()
        val codes = HashSet<String>()
        for (station in stations) {
            if (!ids.add(station.id)) found.add(ShinkansenCorridorProblem.DuplicateID(station.id))
            val fields = listOf(station.id, station.jaName, station.kana, station.zhName, station.enName)
            if (fields.any { it.isBlank() }) found.add(ShinkansenCorridorProblem.EmptyField(station.id))
            if (!isHiragana(station.kana)) found.add(ShinkansenCorridorProblem.NotHiragana(station.id))
            if (station.lines.isEmpty()) found.add(ShinkansenCorridorProblem.SharedStation("${station.id} on no line"))
            for (line in station.lines) {
                val code = station.stop(line)?.code ?: continue
                if (!codes.add(code)) found.add(ShinkansenCorridorProblem.DuplicateCode(code))
            }
        }
        val shared = stations.filter { it.lines.size > 1 }.map { it.id }
        if (shared != listOf(ShinkansenCorridorSpec.SHARED_STATION_ID)) {
            found.add(ShinkansenCorridorProblem.SharedStation(shared.joinToString(",")))
        }
        return found
    }

    /**
     * Codes in order, km growing on each line and along the corridor, each
     * line's km ending at its total, and the regions in order.
     */
    private fun orderProblems(): List<ShinkansenCorridorProblem> {
        val found = ArrayList<ShinkansenCorridorProblem>()
        for (line in ShinkansenCorridorLine.entries) {
            val members = ShinkansenCorridorSpec.stationsOn(line, stations)
            if (members.size != line.stationCount) {
                found.add(ShinkansenCorridorProblem.CountMismatch("${line.rawValue} ${members.size}"))
            }
            for ((position, station) in members.withIndex()) {
                // Tokaido counts from Tokyo, Sanyo from Hakata.
                val number = if (line == ShinkansenCorridorLine.TOKAIDO) position + 1 else members.size - position
                val expected = line.codePrefix + if (number < 10) "0$number" else "$number"
                if (station.stop(line)?.code != expected) found.add(ShinkansenCorridorProblem.CodeOutOfOrder(station.id))
            }
            val stops = members.mapNotNull { it.stop(line) }
            for ((previous, next) in stops.zipWithNext()) {
                if (next.operatingKmTenths <= previous.operatingKmTenths || next.actualKmTenths <= previous.actualKmTenths) {
                    found.add(ShinkansenCorridorProblem.KmNotIncreasing("${line.rawValue} ${next.code}"))
                }
            }
            val first = stops.firstOrNull()
            val last = stops.lastOrNull()
            if (first?.operatingKmTenths != 0 || first.actualKmTenths != 0 ||
                last?.operatingKmTenths != line.operatingKmTenths || last.actualKmTenths != line.actualKmTenths
            ) {
                found.add(ShinkansenCorridorProblem.LineTotal(line.rawValue))
            }
        }
        for ((previous, next) in stations.zipWithNext()) {
            val a = previous.corridorOperatingKmTenths
            val b = next.corridorOperatingKmTenths
            val c = previous.corridorActualKmTenths
            val d = next.corridorActualKmTenths
            if (a != null && b != null && c != null && d != null && b > a && d > c) continue
            found.add(ShinkansenCorridorProblem.KmNotIncreasing(next.id))
        }
        if (stations.lastOrNull()?.corridorOperatingKmTenths != ShinkansenCorridorSpec.OPERATING_KM_TENTHS ||
            stations.lastOrNull()?.corridorActualKmTenths != ShinkansenCorridorSpec.ACTUAL_KM_TENTHS
        ) {
            found.add(ShinkansenCorridorProblem.LineTotal("corridor"))
        }
        val runs = ShinkansenCorridorSpec.regionRuns(stations)
        if (runs != ShinkansenCorridorSpec.REGIONS) {
            found.add(ShinkansenCorridorProblem.RegionOrder(runs.joinToString(",") { it.rawValue }))
        }
        return found
    }

    /**
     * Each region boundary has its portal; each portal joins two neighbouring
     * stations of its line, its GameCore regions are theirs (west side first),
     * and its speeds are GameCore's and the line's.
     */
    private fun portalProblems(): List<ShinkansenCorridorProblem> {
        val found = ArrayList<ShinkansenCorridorProblem>()
        val corridorCatalog = catalog.filter { portal ->
            portal.systemIDs.any { ShinkansenCorridorLine.fromRaw(it) != null }
        }
        if (corridorCatalog.map { it.id }.toSet() != portals.map { it.id }.toSet() || portals.size != corridorCatalog.size) {
            found.add(ShinkansenCorridorProblem.PortalCatalogMismatch(portals.map { it.id }.sorted().joinToString(",")))
        }
        for ((east, west) in stations.zipWithNext()) {
            if (east.region != west.region && portals.none { it.eastStation == east.id && it.westStation == west.id }) {
                found.add(ShinkansenCorridorProblem.PortalMissing("${east.id}|${west.id}"))
            }
        }
        for (portal in portals) {
            val broken = ShinkansenCorridorProblem.PortalBroken(portal.id)
            val mismatch = ShinkansenCorridorProblem.PortalCatalogMismatch(portal.id)
            val eastIndex = ShinkansenCorridorSpec.index(portal.eastStation, stations)
            val westIndex = ShinkansenCorridorSpec.index(portal.westStation, stations)
            if (eastIndex == null || westIndex == null) {
                found.add(broken)
                continue
            }
            val east = stations[eastIndex]
            val west = stations[westIndex]
            if (westIndex != eastIndex + 1 || east.region == west.region) found.add(broken)
            if (east.stop(portal.line) == null || west.stop(portal.line) == null) found.add(broken)
            if (ShinkansenCorridorDirection.entries.any { portal.speedLimitKmh(it) !in 1..portal.line.maxSpeedKmh }) {
                found.add(broken)
            }
            val spec = portal.catalogEntry(catalog)
            if (spec == null) {
                found.add(mismatch)
                continue
            }
            if (spec.fromRegion != west.region || spec.toRegion != east.region) found.add(mismatch)
            if (portal.line.rawValue !in spec.systemIDs) found.add(mismatch)
            if (portal.eastboundSpeedLimitKmh != spec.handoverSpeedLimitKmh ||
                portal.westboundSpeedLimitKmh != spec.handoverSpeedLimitKmh
            ) {
                found.add(mismatch)
            }
            if ((spec.tunnelSectionID == null) != (portal.tunnelJa == null)) found.add(mismatch)
        }
        return found
    }

    /**
     * A class needs a layout of its shape; a verified layout needs a class; a
     * shared template uses one of the four template classes.
     */
    private fun layoutProblems(): List<ShinkansenCorridorProblem> {
        val found = ArrayList<ShinkansenCorridorProblem>()
        for (station in stations) {
            val broken = ShinkansenCorridorProblem.LayoutBroken(station.id)
            val layout = station.layout
            val layoutClass = station.layoutClass
            if (layout == null && layoutClass == null) {
                if (station.layoutCertainty == ShinkansenCorridorCertainty.VERIFIED) found.add(broken)
            } else if (layout != null && layoutClass != null) {
                if (layout.faces < 1 || layout.platformTracks < 1 || layout.passTracks < 0) found.add(broken)
                val shape = layoutClass.shape
                if (shape != null && !layout.hasShape(of = shape)) found.add(broken)
            } else {
                found.add(broken)
            }
            if (station.building == ShinkansenStationBuilding.SHARED_TEMPLATE && layoutClass?.isTemplate != true) {
                found.add(ShinkansenCorridorProblem.TemplateBroken(station.id))
            }
        }
        return found
    }

    /**
     * The five types in order; stops on the corridor within the range, none
     * twice, the range's start always a stop and its end at least sometimes;
     * segments joined end to end along their lines; only sixteen cars on the
     * Tokaido; a through train keeps its formation; Kodama calls everywhere;
     * Kyushu's trains stay off the Tokaido.
     */
    private fun serviceProblems(): List<ShinkansenCorridorProblem> {
        val found = ArrayList<ShinkansenCorridorProblem>()
        fun service(detail: String) = found.add(ShinkansenCorridorProblem.ServiceBroken(detail))
        fun formation(detail: String) = found.add(ShinkansenCorridorProblem.FormationBroken(detail))
        if (rules.map { it.type } != ShinkansenServiceType.entries.toList()) {
            found.add(ShinkansenCorridorProblem.CountMismatch("services ${rules.joinToString(",") { it.type.rawValue }}"))
        }
        for (rule in rules) {
            val name = rule.type.rawValue
            val start = ShinkansenCorridorSpec.index(rule.rangeStart, stations)
            val end = ShinkansenCorridorSpec.index(rule.rangeEnd, stations)
            if (start == null || end == null || start >= end) {
                service("$name range")
                continue
            }
            val reach = stations.subList(start, end + 1).map { it.id }
            for (stop in rule.requiredStops + rule.optionalStops) {
                if (stop !in reach) service("$name $stop")
            }
            if (rule.requiredStops.any { it in rule.optionalStops } ||
                rule.requiredStops.toSet().size != rule.requiredStops.size ||
                rule.optionalStops.toSet().size != rule.optionalStops.size
            ) {
                service("$name stops twice")
            }
            if (rule.rangeStart !in rule.requiredStops || rule.rangeEnd !in rule.stops) service("$name ends")
            val order = rule.requiredStops.mapNotNull { ShinkansenCorridorSpec.index(it, stations) }
            if (order != order.sorted()) service("$name order")
            var cursor = rule.rangeStart
            for (segment in rule.segments) {
                if (segment.from != cursor) service("$name segments")
                for (id in listOf(segment.from, segment.to)) {
                    if (ShinkansenCorridorSpec.station(id, stations)?.stop(segment.line) == null) {
                        service("$name ${segment.line.rawValue} $id")
                    }
                }
                cursor = segment.to
                if (segment.formations.isEmpty()) formation("$name ${segment.line.rawValue}")
                for (train in segment.formations) {
                    if (train.modelKey !in ShinkansenFormation.KNOWN_MODEL_KEYS || train.cars !in 1..16) {
                        formation("$name ${train.modelKey}")
                    }
                    if (segment.line == ShinkansenCorridorLine.TOKAIDO && train.cars != 16) {
                        formation("$name tokaido ${train.cars}")
                    }
                }
            }
            if (cursor != rule.rangeEnd) service("$name segments")
            if (rule.isThrough) {
                if (rule.segments.size < 2) service("$name through")
                if (rule.segments.mapNotNull { it.formations.firstOrNull() }.toSet().size > 1) formation("$name through")
            }
            if (rule.type == ShinkansenServiceType.KODAMA && rule.requiredStops != reach) service("$name all stops")
            val onto = rule.continuesOnto
            if (onto != null) {
                if (rule.rangeEnd != "hakata" || rule.segments.any { it.line == ShinkansenCorridorLine.TOKAIDO }) {
                    service("$name kyushu")
                }
                if (onto.system != "kyushushinkansen" || !onto.realLineID.startsWith("kyushushinkansen:")) {
                    service("$name kyushu")
                }
            }
        }
        return found
    }

    /**
     * The PLATEAU list is the plateau-built stations; each registration is a
     * place, each rail height elevated above 4 m or ground within 1.5 m, and
     * its track numbers the station's.
     */
    private fun plateauProblems(): List<ShinkansenCorridorProblem> {
        val found = ArrayList<ShinkansenCorridorProblem>()
        val built = stations.filter { it.building == ShinkansenStationBuilding.PLATEAU }.map { it.id }
        if (built.toSet() != plateau.map { it.id }.toSet() || built.size != plateau.size) {
            found.add(ShinkansenCorridorProblem.PlateauBroken(plateau.joinToString(",") { it.id }))
        }
        for (entry in plateau) {
            val broken = ShinkansenCorridorProblem.PlateauBroken(entry.id)
            val station = ShinkansenCorridorSpec.station(entry.id, stations)
            if (station == null || entry.anchor == null) {
                found.add(broken)
                continue
            }
            if (if (entry.isElevated) entry.railHeightCm <= 400 else entry.railHeightCm !in 0..150) found.add(broken)
            if (entry.trackNumbers != null && station.layout?.trackNumbers != entry.trackNumbers) found.add(broken)
        }
        return found
    }

    /**
     * Every unverified value is listed, and a listed station value is one still
     * unverified.
     */
    private fun pendingProblems(): List<ShinkansenCorridorProblem> {
        val found = ArrayList<ShinkansenCorridorProblem>()
        val derived = ShinkansenCorridorPending.derived(stations)
        for (item in derived) {
            if (item !in pending) found.add(ShinkansenCorridorProblem.PendingMissing("${item.scope}|${item.field}"))
        }
        val ids = stations.map { it.id }.toSet()
        for (item in pending) {
            if (item.scope in ids && item !in derived) {
                found.add(ShinkansenCorridorProblem.PendingSettled("${item.scope}|${item.field}"))
            }
        }
        for (portal in portals) {
            if (portal.tunnelJa == null && ShinkansenCorridorPending(portal.id, "tunnelSectionID") !in pending) {
                found.add(ShinkansenCorridorProblem.PendingMissing("${portal.id}|tunnelSectionID"))
            }
        }
        return found
    }

    companion object {
        /** Hiragana and the long-vowel mark only, and not empty. */
        fun isHiragana(text: String): Boolean =
            text.isNotEmpty() && text.all { it in '\u3041'..'\u3096' || it == '\u30FC' }
    }
}
