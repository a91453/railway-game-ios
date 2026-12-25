package io.github.a91453.railwaygame

/*
 * Decision 2085: the Android mirror of iOS's pure-presentation Japanese famous
 * trains scenic window-side catalog and route-direction recommendation contract
 * (Sources/GamePresentation/Map3DScenicWindowCatalogSpec.swift), value by value
 * the same: 21 integer constants, 3 fallback label-key constants, 24 real-world
 * Japanese famous trains (11 Kyushu, 7 Tokyo, 6 Keihanshin), 12 real-world
 * scenarios, and 24 worked cases with their exact output lines. The pure
 * integer evaluation lives in Map3DScenicWindowCatalogEngine.kt.
 *
 * Every numeric quantity is a 64-bit integer (`Long` matching Swift `Int`),
 * with zero floating-point values or arithmetic anywhere in the spec or engine.
 *
 * Map3DScenicWindowCatalogTest reads the two Swift files and decision doc as
 * text to lock every constant, enum, data class, table row, function hash, and
 * 80,000 cross-platform parity answers to Swift.
 */

/** Regional corridor group represented in the Japanese scenic train catalog. */
internal enum class Map3DScenicTrainRegion(val rawValue: String) {
    KYUSHU("kyushu"),
    TOKYO("tokyo"),
    KEIHANSHIN("keihanshin"),
}

/** Real-world railway corridor family served by each cataloged train. */
internal enum class Map3DScenicRouteGroup(val rawValue: String) {
    KYUSHU_KYUDAI_MAIN("kyushuKyudaiMain"),
    KYUSHU_HOHI_MAIN("kyushuHohiMain"),
    KYUSHU_IBUSUKI_MAKURAZAKI("kyushuIbusukiMakurazaki"),
    KYUSHU_NIPPO_MAIN("kyushuNippoMain"),
    KYUSHU_NIPPO_SOUTH("kyushuNippoSouth"),
    KYUSHU_SASEBO_OMURA("kyushuSaseboOmura"),
    KYUSHU_SHINKANSEN("kyushuShinkansen"),
    KYUSHU_NISHI_SHINKANSEN("kyushuNishiShinkansen"),
    TOKYO_TOKAIDO_SHINKANSEN("tokyoTokaidoShinkansen"),
    TOKYO_NARITA_CORRIDOR("tokyoNaritaCorridor"),
    TOKYO_IZU_COAST("tokyoIzuCoast"),
    TOKYO_HAKONE_CORRIDOR("tokyoHakoneCorridor"),
    TOKYO_BAY_MIURA("tokyoBayMiura"),
    KANSAI_KINOKUNI_COAST("kansaiKinokuniCoast"),
    KANSAI_KOSEI_BIWA("kansaiKoseiBiwa"),
    KANSAI_HANKYU_KYOTO("kansaiHankyuKyoto"),
    KANSAI_AIRPORT_BAY("kansaiAirportBay"),
    KANSAI_KEIHAN_KYOTO("kansaiKeihanKyoto"),
    KANSAI_KINTETSU_MEIHAN("kansaiKintetsuMeihan"),
}

/** How a train's best scenic window side behaves across bidirectional running. */
internal enum class Map3DScenicSidePattern(val rawValue: String) {
    /** Outbound travel places the primary scenery on the left wall; inbound flips to right. */
    LEFT("left"),

    /** Outbound travel places the primary scenery on the right wall; inbound flips to left. */
    RIGHT("right"),

    /** Panoramic lounge or dual-wall counter design offers prime views from both sides. */
    BOTH_PANORAMIC("bothPanoramic"),

    /** Train reverses direction at an intermediate junction (e.g. Kokura or Haiki). */
    REVERSES_AT_JUNCTION("reversesAtJunction"),
}

/** Primary scenic highlight visible from the recommended window side. */
internal enum class Map3DScenicFocus(val rawValue: String) {
    OCEAN("ocean"),
    MOUNT_FUJI("mountFuji"),
    WATERFALL("waterfall"),
    LAKE("lake"),
    CITY_SKYLINE("citySkyline"),
    ANCIENT_GARDEN("ancientGarden"),
    MOUNTAIN_VALLEY("mountainValley"),
}

/** Direction of operation along the cataloged railway corridor. */
internal enum class Map3DScenicTravelDirection(val rawValue: String) {
    /** Down / outbound from the major origin terminal. */
    OUTBOUND("outbound"),

    /** Up / inbound returning toward the major origin terminal. */
    INBOUND("inbound"),
}

/** Real-world recommended seating zone or special car band for a scenic train. */
internal enum class Map3DScenicSeatBand(val rawValue: String) {
    FUJI_SEAT_E("fujiSeatE"),
    FRONT_REAR_PANORAMA("frontRearPanorama"),
    SEA_FACING_COUNTER("seaFacingCounter"),
    HIGH_DECK_OBSERVATION("highDeckObservation"),
    DOUBLE_DECKER_UPPER("doubleDeckerUpper"),
    KYOTO_GARDEN_SALON("kyotoGardenSalon"),
    JUNCTION_REVERSAL_SCENIC("junctionReversalScenic"),
    COUPLED_SPLIT_PANORAMA("coupledSplitPanorama"),
    GREEN_SALON_WINDOW("greenSalonWindow"),
    LAKE_VIEW_WINDOW("lakeViewWindow"),
    OCEAN_SCENIC_WINDOW("oceanScenicWindow"),
    SKYLINE_WINDOW("skylineWindow"),
    SHINKANSEN2X2_WINDOW("shinkansen2x2Window"),
    STANDARD_SCENIC_WINDOW("standardScenicWindow"),
}

/** Whether a catalog query matched a known train and whether the queried car is recommended. */
internal enum class Map3DScenicRecommendationMatchStatus(val rawValue: String) {
    MATCHED_RECOMMENDED_CAR("matchedRecommendedCar"),
    MATCHED_STANDARD_CAR("matchedStandardCar"),
    UNKNOWN_TRAIN_FALLBACK("unknownTrainFallback"),
}

/** Provenance of a named integer constant in the catalog registry. */
internal enum class Map3DScenicCatalogConstantProvenance(val rawValue: String) {
    /** Fixed by counting or arithmetic definitions. */
    EXACT_MATH("exactMath"),

    /** Verified against real Japanese railway consists and routes. */
    REAL_RAILWAY_FACT("realRailwayFact"),

    /** Project default score weight or geometry baseline aligned with Decision 2064. */
    GAME_DEFAULT("gameDefault"),
}

/** Unit of a named registry constant. */
internal enum class Map3DScenicCatalogConstantUnit(val rawValue: String) {
    COUNT("count"),
    MM("mm"),
    SCORE("score"),
}

/** Rule family pinned by a scenario and its worked cases. */
internal enum class Map3DScenicCatalogCaseFocus(val rawValue: String) {
    CATALOG_LOOKUP("catalogLookup"),
    DIRECTION_SIDE("directionSide"),
    JUNCTION_REVERSAL("junctionReversal"),
    CAR_RECOMMENDATION("carRecommendation"),
}

/** One named integer constant of Decision 2085's catalog contract. */
internal data class Map3DScenicCatalogConstant(
    val name: String,
    val value: Long,
    val unit: Map3DScenicCatalogConstantUnit,
    val provenance: Map3DScenicCatalogConstantProvenance,
)

/** One verified real-world Japanese famous train entry in the scenic window catalog. */
internal data class Map3DScenicTrainEntry(
    val trainKey: String,
    val region: Map3DScenicTrainRegion,
    val routeGroup: Map3DScenicRouteGroup,
    val realCarCount: Long,
    val seatLayout: Map3DPassengerSeatLayout,
    val carWidthMm: Long,
    val scenicSidePattern: Map3DScenicSidePattern,
    val outboundScenicSide: Map3DWindowSide,
    val inboundScenicSide: Map3DWindowSide,
    val scenicFocus: Map3DScenicFocus,
    val recommendedCarIndices: List<Long>,
    val recommendedSeatBand: Map3DScenicSeatBand,
    val junctionKey: String?,
    val labelKey: String,
    val titleZh: String,
    val titleEn: String,
    val titleJa: String,
    val scenicTagZh: String,
    val scenicTagEn: String,
    val scenicTagJa: String,
)

/** Pure query input for scenic window-side recommendation. */
internal data class Map3DScenicWindowQuery(
    val trainKey: String,
    val travelDirection: Map3DScenicTravelDirection,
    val carIndex: Long,
    val isReversedAfterJunction: Boolean,
)

/** One real-world railway scenario pinned by worked cases. */
internal data class Map3DScenicCatalogScenario(
    val id: String,
    val region: Map3DScenicTrainRegion,
    val titleZh: String,
    val titleEn: String,
    val focus: Map3DScenicCatalogCaseFocus,
    val caseIDs: List<String>,
)

/** One worked case and its exact canonical parity output line. */
internal data class Map3DScenicCatalogCase(
    val id: String,
    val scenarioID: String,
    val focus: Map3DScenicCatalogCaseFocus,
    val query: Map3DScenicWindowQuery,
    val expectedLine: String,
)

/** Decision 2085's registry: constants, 24 real Japanese famous trains, 12 scenarios, and 24 worked cases. */
internal object Map3DScenicWindowCatalogRegistry {
    // Catalog counts & consist geometry bounds

    const val CATALOG_TRAIN_COUNT = 24L
    const val KYUSHU_TRAIN_COUNT = 11L
    const val TOKYO_TRAIN_COUNT = 7L
    const val KEIHANSHIN_TRAIN_COUNT = 6L
    const val MIN_REAL_CAR_COUNT = 2L
    const val MAX_REAL_CAR_COUNT = 16L
    const val STANDARD_CAR_WIDTH_MM = 2_900L
    const val SHINKANSEN_CAR_WIDTH_MM = 3_380L

    // Pure-integer scenic priority score weights (composable with Decision 2064)

    const val SCENIC_SIDE_MATCH_BONUS_SCORE = 350L
    const val PANORAMIC_SIDE_BONUS_SCORE = 330L
    const val PRIMARY_PANORAMIC_TIE_BONUS_SCORE = 20L
    const val RECOMMENDED_CAR_BONUS_SCORE = 100L
    const val FUJI_FOCUS_BONUS_SCORE = 150L
    const val WATERFALL_FOCUS_BONUS_SCORE = 130L
    const val OCEAN_FOCUS_BONUS_SCORE = 120L
    const val LAKE_FOCUS_BONUS_SCORE = 120L
    const val ANCIENT_GARDEN_FOCUS_BONUS_SCORE = 110L
    const val MOUNTAIN_VALLEY_FOCUS_BONUS_SCORE = 110L
    const val CITY_SKYLINE_FOCUS_BONUS_SCORE = 100L

    // Verification table sizes

    const val SCENARIO_COUNT = 12L
    const val WORKED_CASE_COUNT = 24L

    // Pure label key constants (zero edits to localization tables)

    const val FALLBACK_LABEL_KEY = "scenic.fallback.standard_window"
    const val FOCUS_NONE_LABEL_KEY = "scenic.focus.none"
    const val SEAT_BAND_DEFAULT_LABEL_KEY = "scenic.band.default_window"

    fun focusBonusScore(focus: Map3DScenicFocus): Long = when (focus) {
        Map3DScenicFocus.MOUNT_FUJI -> FUJI_FOCUS_BONUS_SCORE
        Map3DScenicFocus.WATERFALL -> WATERFALL_FOCUS_BONUS_SCORE
        Map3DScenicFocus.OCEAN -> OCEAN_FOCUS_BONUS_SCORE
        Map3DScenicFocus.LAKE -> LAKE_FOCUS_BONUS_SCORE
        Map3DScenicFocus.ANCIENT_GARDEN -> ANCIENT_GARDEN_FOCUS_BONUS_SCORE
        Map3DScenicFocus.MOUNTAIN_VALLEY -> MOUNTAIN_VALLEY_FOCUS_BONUS_SCORE
        Map3DScenicFocus.CITY_SKYLINE -> CITY_SKYLINE_FOCUS_BONUS_SCORE
    }

    fun focusLabelKey(focus: Map3DScenicFocus?): String = when (focus) {
        null -> FOCUS_NONE_LABEL_KEY
        Map3DScenicFocus.OCEAN -> "scenic.focus.ocean"
        Map3DScenicFocus.MOUNT_FUJI -> "scenic.focus.mount_fuji"
        Map3DScenicFocus.WATERFALL -> "scenic.focus.waterfall"
        Map3DScenicFocus.LAKE -> "scenic.focus.lake"
        Map3DScenicFocus.CITY_SKYLINE -> "scenic.focus.city_skyline"
        Map3DScenicFocus.ANCIENT_GARDEN -> "scenic.focus.ancient_garden"
        Map3DScenicFocus.MOUNTAIN_VALLEY -> "scenic.focus.mountain_valley"
    }

    fun seatBandLabelKey(band: Map3DScenicSeatBand?): String = when (band) {
        null -> SEAT_BAND_DEFAULT_LABEL_KEY
        Map3DScenicSeatBand.FUJI_SEAT_E -> "scenic.band.fuji_seat_e"
        Map3DScenicSeatBand.FRONT_REAR_PANORAMA -> "scenic.band.front_rear_panorama"
        Map3DScenicSeatBand.SEA_FACING_COUNTER -> "scenic.band.sea_facing_counter"
        Map3DScenicSeatBand.HIGH_DECK_OBSERVATION -> "scenic.band.high_deck_observation"
        Map3DScenicSeatBand.DOUBLE_DECKER_UPPER -> "scenic.band.double_decker_upper"
        Map3DScenicSeatBand.KYOTO_GARDEN_SALON -> "scenic.band.kyoto_garden_salon"
        Map3DScenicSeatBand.JUNCTION_REVERSAL_SCENIC -> "scenic.band.junction_reversal_scenic"
        Map3DScenicSeatBand.COUPLED_SPLIT_PANORAMA -> "scenic.band.coupled_split_panorama"
        Map3DScenicSeatBand.GREEN_SALON_WINDOW -> "scenic.band.green_salon_window"
        Map3DScenicSeatBand.LAKE_VIEW_WINDOW -> "scenic.band.lake_view_window"
        Map3DScenicSeatBand.OCEAN_SCENIC_WINDOW -> "scenic.band.ocean_scenic_window"
        Map3DScenicSeatBand.SKYLINE_WINDOW -> "scenic.band.skyline_window"
        Map3DScenicSeatBand.SHINKANSEN2X2_WINDOW -> "scenic.band.shinkansen_2x2_window"
        Map3DScenicSeatBand.STANDARD_SCENIC_WINDOW -> "scenic.band.standard_scenic_window"
    }

    fun sideLabelKey(
        side: Map3DWindowSide,
        isBothPanoramic: Boolean,
        junctionReversalApplied: Boolean,
    ): String {
        if (isBothPanoramic) {
            return if (side == Map3DWindowSide.LEFT) "scenic.side.both_panoramic_left" else "scenic.side.both_panoramic_right"
        }
        if (junctionReversalApplied) {
            return if (side == Map3DWindowSide.LEFT) "scenic.side.reversed_left" else "scenic.side.reversed_right"
        }
        return if (side == Map3DWindowSide.LEFT) "scenic.side.left" else "scenic.side.right"
    }

    fun region(routeGroup: Map3DScenicRouteGroup): Map3DScenicTrainRegion = when (routeGroup) {
        Map3DScenicRouteGroup.KYUSHU_KYUDAI_MAIN,
        Map3DScenicRouteGroup.KYUSHU_HOHI_MAIN,
        Map3DScenicRouteGroup.KYUSHU_IBUSUKI_MAKURAZAKI,
        Map3DScenicRouteGroup.KYUSHU_NIPPO_MAIN,
        Map3DScenicRouteGroup.KYUSHU_NIPPO_SOUTH,
        Map3DScenicRouteGroup.KYUSHU_SASEBO_OMURA,
        Map3DScenicRouteGroup.KYUSHU_SHINKANSEN,
        Map3DScenicRouteGroup.KYUSHU_NISHI_SHINKANSEN,
        -> Map3DScenicTrainRegion.KYUSHU

        Map3DScenicRouteGroup.TOKYO_TOKAIDO_SHINKANSEN,
        Map3DScenicRouteGroup.TOKYO_NARITA_CORRIDOR,
        Map3DScenicRouteGroup.TOKYO_IZU_COAST,
        Map3DScenicRouteGroup.TOKYO_HAKONE_CORRIDOR,
        Map3DScenicRouteGroup.TOKYO_BAY_MIURA,
        -> Map3DScenicTrainRegion.TOKYO

        Map3DScenicRouteGroup.KANSAI_KINOKUNI_COAST,
        Map3DScenicRouteGroup.KANSAI_KOSEI_BIWA,
        Map3DScenicRouteGroup.KANSAI_HANKYU_KYOTO,
        Map3DScenicRouteGroup.KANSAI_AIRPORT_BAY,
        Map3DScenicRouteGroup.KANSAI_KEIHAN_KYOTO,
        Map3DScenicRouteGroup.KANSAI_KINTETSU_MEIHAN,
        -> Map3DScenicTrainRegion.KEIHANSHIN
    }

    /** Every named integer constant with its unit and provenance. */
    val CONSTANTS: List<Map3DScenicCatalogConstant> = listOf(
        Map3DScenicCatalogConstant("catalogTrainCount", CATALOG_TRAIN_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT),
        Map3DScenicCatalogConstant("kyushuTrainCount", KYUSHU_TRAIN_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT),
        Map3DScenicCatalogConstant("tokyoTrainCount", TOKYO_TRAIN_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT),
        Map3DScenicCatalogConstant("keihanshinTrainCount", KEIHANSHIN_TRAIN_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT),
        Map3DScenicCatalogConstant("minRealCarCount", MIN_REAL_CAR_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT),
        Map3DScenicCatalogConstant("maxRealCarCount", MAX_REAL_CAR_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT),
        Map3DScenicCatalogConstant("standardCarWidthMm", STANDARD_CAR_WIDTH_MM, Map3DScenicCatalogConstantUnit.MM, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("shinkansenCarWidthMm", SHINKANSEN_CAR_WIDTH_MM, Map3DScenicCatalogConstantUnit.MM, Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT),
        Map3DScenicCatalogConstant("scenicSideMatchBonusScore", SCENIC_SIDE_MATCH_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("panoramicSideBonusScore", PANORAMIC_SIDE_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("primaryPanoramicTieBonusScore", PRIMARY_PANORAMIC_TIE_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("recommendedCarBonusScore", RECOMMENDED_CAR_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("fujiFocusBonusScore", FUJI_FOCUS_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("waterfallFocusBonusScore", WATERFALL_FOCUS_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("oceanFocusBonusScore", OCEAN_FOCUS_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("lakeFocusBonusScore", LAKE_FOCUS_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("ancientGardenFocusBonusScore", ANCIENT_GARDEN_FOCUS_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("mountainValleyFocusBonusScore", MOUNTAIN_VALLEY_FOCUS_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("citySkylineFocusBonusScore", CITY_SKYLINE_FOCUS_BONUS_SCORE, Map3DScenicCatalogConstantUnit.SCORE, Map3DScenicCatalogConstantProvenance.GAME_DEFAULT),
        Map3DScenicCatalogConstant("scenarioCount", SCENARIO_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.EXACT_MATH),
        Map3DScenicCatalogConstant("workedCaseCount", WORKED_CASE_COUNT, Map3DScenicCatalogConstantUnit.COUNT, Map3DScenicCatalogConstantProvenance.EXACT_MATH),
    )

    /** The tuning constants still subject to future UI / gameplay balance review. */
    val pendingConstants: List<Map3DScenicCatalogConstant>
        get() = CONSTANTS.filter { it.provenance == Map3DScenicCatalogConstantProvenance.GAME_DEFAULT }

    // 24 real-world Japanese famous trains (11 Kyushu, 7 Tokyo, 6 Keihanshin)

    val ENTRIES: List<Map3DScenicTrainEntry> = listOf(
        // Kyushu (11 trains)
        Map3DScenicTrainEntry(
            trainKey = "kyushuYufuinNoMori",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_KYUDAI_MAIN,
            realCarCount = 5L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.WATERFALL,
            recommendedCarIndices = listOf(0L, 2L, 4L),
            recommendedSeatBand = Map3DScenicSeatBand.HIGH_DECK_OBSERVATION,
            junctionKey = null,
            labelKey = "scenic.kyushu.yufuin_no_mori.jion_falls",
            titleZh = "由布院之森",
            titleEn = "Yufuin no Mori",
            titleJa = "ゆふいんの森",
            scenicTagZh = "右側慈恩瀑布・高地板景觀",
            scenicTagEn = "Jion Falls & High-Deck Forest View",
            scenicTagJa = "慈恩の滝・ハイデッカー眺望",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushuAsoboy",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_HOHI_MAIN,
            realCarCount = 4L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.BOTH_PANORAMIC,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.MOUNTAIN_VALLEY,
            recommendedCarIndices = listOf(0L, 3L),
            recommendedSeatBand = Map3DScenicSeatBand.FRONT_REAR_PANORAMA,
            junctionKey = null,
            labelKey = "scenic.kyushu.asoboy.panorama_caldera",
            titleZh = "阿蘇男孩！",
            titleEn = "ASO BOY!",
            titleJa = "あそぼーい！",
            scenicTagZh = "1／4 號車全景展望席・阿蘇外輪山",
            scenicTagEn = "Cars 1 & 4 Panorama Seats · Aso Caldera",
            scenicTagJa = "1・4号車パノラマシート・阿蘇外輪山",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushuTamatebako",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_IBUSUKI_MAKURAZAKI,
            realCarCount = 2L,
            seatLayout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.LEFT,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 1L),
            recommendedSeatBand = Map3DScenicSeatBand.SEA_FACING_COUNTER,
            junctionKey = null,
            labelKey = "scenic.kyushu.tamatebako.kinko_bay_bar",
            titleZh = "指宿之玉手箱",
            titleEn = "Ibusuki no Tamatebako",
            titleJa = "指宿のたまて箱",
            scenicTagZh = "面海吧台窗席・錦江灣與櫻島",
            scenicTagEn = "Sea-Facing Counter · Kinko Bay & Sakurajima",
            scenicTagJa = "海向きカウンター席・錦江湾と桜島",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushu883",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_NIPPO_MAIN,
            realCarCount = 7L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.REVERSES_AT_JUNCTION,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 6L),
            recommendedSeatBand = Map3DScenicSeatBand.JUNCTION_REVERSAL_SCENIC,
            junctionKey = "kokura",
            labelKey = "scenic.kyushu.sonic883.kokura_beppu_bay",
            titleZh = "音速號 883 系",
            titleEn = "Sonic 883 Series",
            titleJa = "ソニック 883系",
            scenicTagZh = "小倉反轉後別府灣海景側",
            scenicTagEn = "Beppu Bay Ocean Side (Reverses at Kokura)",
            scenicTagJa = "小倉方向転換後の別府湾海側",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushu885",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_NIPPO_MAIN,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.REVERSES_AT_JUNCTION,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.JUNCTION_REVERSAL_SCENIC,
            junctionKey = "kokura",
            labelKey = "scenic.kyushu.sonic885.kokura_beppu_bay",
            titleZh = "白色音速號 885 系",
            titleEn = "White Sonic 885 Series",
            titleJa = "白いソニック 885系",
            scenicTagZh = "小倉反轉別府灣海景・1 號展望沙龍",
            scenicTagEn = "Beppu Bay Side (Reverses at Kokura) · Car 1 Lounge",
            scenicTagJa = "小倉方向転換別府湾側・1号車パノラマ",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushu783",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_SASEBO_OMURA,
            realCarCount = 8L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.REVERSES_AT_JUNCTION,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 3L, 4L, 7L),
            recommendedSeatBand = Map3DScenicSeatBand.COUPLED_SPLIT_PANORAMA,
            junctionKey = "haiki",
            labelKey = "scenic.kyushu.midori_htb783.haiki_sasebo_bay",
            titleZh = "綠號／豪斯登堡 783 系",
            titleEn = "Midori / Huis Ten Bosch 783 Series",
            titleJa = "みどり・ハウステンボス 783系",
            scenicTagZh = "早岐併解結反轉・佐世保灣與運河展望",
            scenicTagEn = "Haiki Split & Reversal · Sasebo Bay Panorama",
            scenicTagJa = "早岐併解結・佐世保湾パノラマ展望",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushu787",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_NIPPO_SOUTH,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.LEFT,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 3L),
            recommendedSeatBand = Map3DScenicSeatBand.GREEN_SALON_WINDOW,
            junctionKey = null,
            labelKey = "scenic.kyushu.nichirin787.hyuga_nada_coast",
            titleZh = "日輪號 787 系",
            titleEn = "Nichirin 787 Series",
            titleJa = "にちりん 787系",
            scenicTagZh = "日向灘太平洋海景・DX 綠車廂",
            scenicTagEn = "Hyuga-Nada Pacific Coast · DX Green Salon",
            scenicTagJa = "日向灘太平洋海側・DXグリーン",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushuKawasemiYamasemi",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_HOHI_MAIN,
            realCarCount = 2L,
            seatLayout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.BOTH_PANORAMIC,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.MOUNTAIN_VALLEY,
            recommendedCarIndices = listOf(0L, 1L),
            recommendedSeatBand = Map3DScenicSeatBand.FRONT_REAR_PANORAMA,
            junctionKey = null,
            labelKey = "scenic.kyushu.kawasemi_yamasemi.aso_gorge",
            titleZh = "翡翠 山翡翠",
            titleEn = "Kawasemi Yamasemi",
            titleJa = "かわせみ やませみ",
            scenicTagZh = "雙側全景溪谷窗・阿蘇與球磨山林",
            scenicTagEn = "Dual-Side Gorge Windows · Aso & Kuma Valley",
            scenicTagJa = "両側パノラマ渓谷窓・阿蘇と山林",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushuKiha185",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_HOHI_MAIN,
            realCarCount = 2L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.MOUNTAIN_VALLEY,
            recommendedCarIndices = listOf(0L, 1L),
            recommendedSeatBand = Map3DScenicSeatBand.STANDARD_SCENIC_WINDOW,
            junctionKey = null,
            labelKey = "scenic.kyushu.kiha185.aso_five_peaks",
            titleZh = "九州橫斷特急 キハ185",
            titleEn = "Kyushu Odan Limited Express KiHa 185",
            titleJa = "九州横断特急 キハ185系",
            scenicTagZh = "阿蘇五岳火山群景觀側",
            scenicTagEn = "Mount Aso Five Peaks Scenic Side",
            scenicTagJa = "阿蘇五岳・外輪山眺望側",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kyushu800",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_SHINKANSEN,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.SHINKANSEN2X2_WINDOW,
            junctionKey = null,
            labelKey = "scenic.kyushu.tsubame800.yatsushiro_sea",
            titleZh = "九州新幹線 800 系燕號",
            titleEn = "Kyushu Shinkansen 800 Tsubame",
            titleJa = "九州新幹線 800系 つばめ",
            scenicTagZh = "全車 2+2 木紋窗席・八代海景",
            scenicTagEn = "All-2+2 Wood Cabin · Yatsushiro Sea View",
            scenicTagJa = "全車2+2木目シート・八代海眺望",
        ),
        Map3DScenicTrainEntry(
            trainKey = "n700sKamome",
            region = Map3DScenicTrainRegion.KYUSHU,
            routeGroup = Map3DScenicRouteGroup.KYUSHU_NISHI_SHINKANSEN,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 1L, 2L),
            recommendedSeatBand = Map3DScenicSeatBand.SHINKANSEN2X2_WINDOW,
            junctionKey = null,
            labelKey = "scenic.kyushu.kamome_n700s.omura_bay",
            titleZh = "西九州新幹線 N700S 海鷗號",
            titleEn = "Nishi-Kyushu Shinkansen N700S Kamome",
            titleJa = "西九州新幹線 N700S かもめ",
            scenicTagZh = "1–3 號車 2+2 指定席・大村灣海景",
            scenicTagEn = "Cars 1–3 Reserved 2+2 · Omura Bay View",
            scenicTagJa = "1〜3号車2+2指定席・大村湾海側",
        ),

        // Tokyo Metropolitan & Kanto (7 trains)
        Map3DScenicTrainEntry(
            trainKey = "n700s",
            region = Map3DScenicTrainRegion.TOKYO,
            routeGroup = Map3DScenicRouteGroup.TOKYO_TOKAIDO_SHINKANSEN,
            realCarCount = 16L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 3_380L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.MOUNT_FUJI,
            recommendedCarIndices = listOf(6L, 10L),
            recommendedSeatBand = Map3DScenicSeatBand.FUJI_SEAT_E,
            junctionKey = null,
            labelKey = "scenic.tokyo.tokaido_n700s.mount_fuji_e_seat",
            titleZh = "東海道新幹線 N700S",
            titleEn = "Tokaido Shinkansen N700S",
            titleJa = "東海道新幹線 N700S",
            scenicTagZh = "E 席富士山側・新富士〜三島絕景",
            scenicTagEn = "Seat E Mount Fuji Side · Shin-Fuji View",
            scenicTagJa = "E席富士山側・新富士〜三島絶景",
        ),
        Map3DScenicTrainEntry(
            trainKey = "jreastE259",
            region = Map3DScenicTrainRegion.TOKYO,
            routeGroup = Map3DScenicRouteGroup.TOKYO_NARITA_CORRIDOR,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.LEFT,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.CITY_SKYLINE,
            recommendedCarIndices = listOf(0L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.SKYLINE_WINDOW,
            junctionKey = null,
            labelKey = "scenic.tokyo.narita_express.tokyo_skyline",
            titleZh = "成田特快 E259 系",
            titleEn = "Narita Express E259 Series",
            titleJa = "成田エクスプレス E259系",
            scenicTagZh = "晴空塔與東京灣東岸天際線",
            scenicTagEn = "Tokyo Skytree & Eastern Tokyo Skyline",
            scenicTagJa = "東京スカイツリー・都会スカイライン",
        ),
        Map3DScenicTrainEntry(
            trainKey = "jreastE261Saphir",
            region = Map3DScenicTrainRegion.TOKYO,
            routeGroup = Map3DScenicRouteGroup.TOKYO_IZU_COAST,
            realCarCount = 8L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.LEFT,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 3L, 7L),
            recommendedSeatBand = Map3DScenicSeatBand.SEA_FACING_COUNTER,
            junctionKey = null,
            labelKey = "scenic.tokyo.saphir_odoriko.sagami_izu_coast",
            titleZh = "藍寶石踴子號 E261 系",
            titleEn = "Saphir Odoriko E261 Series",
            titleJa = "サフィール踊り子 E261系",
            scenicTagZh = "全綠車相模灣海景・4 號餐車面海吧台",
            scenicTagEn = "All-Green Sagami Bay Coast · Car 4 Dining Bar",
            scenicTagJa = "相模湾オーシャンビュー・4号車ヌードルバー",
        ),
        Map3DScenicTrainEntry(
            trainKey = "odakyuRomancecarGse",
            region = Map3DScenicTrainRegion.TOKYO,
            routeGroup = Map3DScenicRouteGroup.TOKYO_HAKONE_CORRIDOR,
            realCarCount = 7L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.BOTH_PANORAMIC,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.MOUNT_FUJI,
            recommendedCarIndices = listOf(0L, 6L),
            recommendedSeatBand = Map3DScenicSeatBand.FRONT_REAR_PANORAMA,
            junctionKey = null,
            labelKey = "scenic.tokyo.romancecar_gse.hakone_fuji_panorama",
            titleZh = "小田急浪漫特快 70000 形 GSE",
            titleEn = "Odakyu Romancecar 70000 GSE",
            titleJa = "小田急ロマンスカー 70000形 GSE",
            scenicTagZh = "1／7 號車全落地展望席・箱根富士山",
            scenicTagEn = "Cars 1 & 7 Glass Observation Decks · Mt. Fuji",
            scenicTagJa = "1・7号車全面展望席・箱根と富士山",
        ),
        Map3DScenicTrainEntry(
            trainKey = "jreastE233_3000",
            region = Map3DScenicTrainRegion.TOKYO,
            routeGroup = Map3DScenicRouteGroup.TOKYO_IZU_COAST,
            realCarCount = 15L,
            seatLayout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.LEFT,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(3L, 4L),
            recommendedSeatBand = Map3DScenicSeatBand.DOUBLE_DECKER_UPPER,
            junctionKey = null,
            labelKey = "scenic.tokyo.tokaido_e233.double_deck_sagami_bay",
            titleZh = "東海道線 E233-3000 雙層綠車",
            titleEn = "Tokaido Line E233-3000 Double-Decker Green",
            titleJa = "東海道線 E233系3000番台 グリーン車",
            scenicTagZh = "4／5 號車二樓高視角相模灣海景",
            scenicTagEn = "Cars 4 & 5 Upper Deck · Sagami Bay Coast",
            scenicTagJa = "4・5号車2階席・相模湾オーシャンビュー",
        ),
        Map3DScenicTrainEntry(
            trainKey = "keikyu2100",
            region = Map3DScenicTrainRegion.TOKYO,
            routeGroup = Map3DScenicRouteGroup.TOKYO_BAY_MIURA,
            realCarCount = 8L,
            seatLayout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.LEFT,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 7L),
            recommendedSeatBand = Map3DScenicSeatBand.FRONT_REAR_PANORAMA,
            junctionKey = null,
            labelKey = "scenic.tokyo.keikyu2100.tokyo_bay_front_cross",
            titleZh = "京急 2100 形快特",
            titleEn = "Keikyu 2100 Series Rapid",
            titleJa = "京急 2100形 快特",
            scenicTagZh = "1／8 號車最前排展望交叉席・東京灣",
            scenicTagEn = "Cars 1 & 8 Front-Row Cross Seats · Tokyo Bay",
            scenicTagJa = "1・8号車前面展望クロスシート・東京湾",
        ),
        Map3DScenicTrainEntry(
            trainKey = "yurikamome7300",
            region = Map3DScenicTrainRegion.TOKYO,
            routeGroup = Map3DScenicRouteGroup.TOKYO_BAY_MIURA,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.BOTH_PANORAMIC,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.CITY_SKYLINE,
            recommendedCarIndices = listOf(0L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.FRONT_REAR_PANORAMA,
            junctionKey = null,
            labelKey = "scenic.tokyo.yurikamome7300.rainbow_bridge_skyline",
            titleZh = "百合海鷗號 7300 系",
            titleEn = "Yurikamome 7300 Series",
            titleJa = "ゆりかもめ 7300系",
            scenicTagZh = "無人駕駛首尾景觀窗・彩虹大橋天際線",
            scenicTagEn = "Driverless End Windows · Rainbow Bridge Skyline",
            scenicTagJa = "無人先頭展望席・レインボーブリッジ夜景",
        ),

        // Keihanshin / Kansai (6 trains)
        Map3DScenicTrainEntry(
            trainKey = "jrWest287Kuroshio",
            region = Map3DScenicTrainRegion.KEIHANSHIN,
            routeGroup = Map3DScenicRouteGroup.KANSAI_KINOKUNI_COAST,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.OCEAN_SCENIC_WINDOW,
            junctionKey = null,
            labelKey = "scenic.keihanshin.kuroshio287.pacific_kii_coast",
            titleZh = "特急黑潮號 287 系",
            titleEn = "Limited Express Kuroshio 287 Series",
            titleJa = "特急くろしお 287系",
            scenicTagZh = "紀伊水道與熊野灘太平洋海景側",
            scenicTagEn = "Kii Channel & Pacific Ocean Coast Side",
            scenicTagJa = "紀伊水道・太平洋オーシャンビュー側",
        ),
        Map3DScenicTrainEntry(
            trainKey = "jrWest683Thunderbird",
            region = Map3DScenicTrainRegion.KEIHANSHIN,
            routeGroup = Map3DScenicRouteGroup.KANSAI_KOSEI_BIWA,
            realCarCount = 9L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.LAKE,
            recommendedCarIndices = listOf(0L, 8L),
            recommendedSeatBand = Map3DScenicSeatBand.LAKE_VIEW_WINDOW,
            junctionKey = null,
            labelKey = "scenic.keihanshin.thunderbird683.lake_biwa_kosei",
            titleZh = "特急雷鳥號 683 系",
            titleEn = "Limited Express Thunderbird 683 Series",
            titleJa = "特急サンダーバード 683系",
            scenicTagZh = "湖西線琵琶湖側全景窗席",
            scenicTagEn = "Kosei Line Lake Biwa Scenic Side",
            scenicTagJa = "湖西線・琵琶湖眺望側",
        ),
        Map3DScenicTrainEntry(
            trainKey = "hankyu7000Garaku",
            region = Map3DScenicTrainRegion.KEIHANSHIN,
            routeGroup = Map3DScenicRouteGroup.KANSAI_HANKYU_KYOTO,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.BOTH_PANORAMIC,
            outboundScenicSide = Map3DWindowSide.LEFT,
            inboundScenicSide = Map3DWindowSide.RIGHT,
            scenicFocus = Map3DScenicFocus.ANCIENT_GARDEN,
            recommendedCarIndices = listOf(1L, 2L, 3L, 4L),
            recommendedSeatBand = Map3DScenicSeatBand.KYOTO_GARDEN_SALON,
            junctionKey = null,
            labelKey = "scenic.keihanshin.kyo_train_garaku.kyoto_garden_salon",
            titleZh = "阪急京とれいん 雅洛",
            titleEn = "Hankyu Kyo-Train Garaku",
            titleJa = "阪急 京とれいん 雅洛",
            scenicTagZh = "2／5 號車京町家坪庭・3／4 號車面窗座席",
            scenicTagEn = "Cars 2 & 5 Kyoto Gardens · Cars 3 & 4 Window Seats",
            scenicTagJa = "2・5号車坪庭・3・4号車窓向き座席",
        ),
        Map3DScenicTrainEntry(
            trainKey = "jrWest281",
            region = Map3DScenicTrainRegion.KEIHANSHIN,
            routeGroup = Map3DScenicRouteGroup.KANSAI_AIRPORT_BAY,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.OCEAN,
            recommendedCarIndices = listOf(0L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.OCEAN_SCENIC_WINDOW,
            junctionKey = null,
            labelKey = "scenic.keihanshin.haruka281.osaka_bay_sky_bridge",
            titleZh = "特急遙號 281 系",
            titleEn = "Limited Express Haruka 281 Series",
            titleJa = "特急はるか 281系",
            scenicTagZh = "大阪灣與關西機場聯絡橋海景側",
            scenicTagEn = "Osaka Bay & Sky Gate Bridge View Side",
            scenicTagJa = "大阪湾・関西空港連絡橋海側",
        ),
        Map3DScenicTrainEntry(
            trainKey = "keihan8000",
            region = Map3DScenicTrainRegion.KEIHANSHIN,
            routeGroup = Map3DScenicRouteGroup.KANSAI_KEIHAN_KYOTO,
            realCarCount = 8L,
            seatLayout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.RIGHT,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.ANCIENT_GARDEN,
            recommendedCarIndices = listOf(3L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.DOUBLE_DECKER_UPPER,
            junctionKey = null,
            labelKey = "scenic.keihanshin.keihan8000.double_deck_higashiyama",
            titleZh = "京阪 8000 系雙層特急",
            titleEn = "Keihan 8000 Series Double-Decker",
            titleJa = "京阪 8000系 ダブルデッカー特急",
            scenicTagZh = "4 號雙層車廂二樓・伏見東山古都景觀",
            scenicTagEn = "Car 4 Double-Decker Upper · Fushimi & Higashiyama",
            scenicTagJa = "4号車ダブルデッカー2階・伏見東山眺望",
        ),
        Map3DScenicTrainEntry(
            trainKey = "kintetsu80000",
            region = Map3DScenicTrainRegion.KEIHANSHIN,
            routeGroup = Map3DScenicRouteGroup.KANSAI_KINTETSU_MEIHAN,
            realCarCount = 6L,
            seatLayout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            carWidthMm = 2_900L,
            scenicSidePattern = Map3DScenicSidePattern.BOTH_PANORAMIC,
            outboundScenicSide = Map3DWindowSide.RIGHT,
            inboundScenicSide = Map3DWindowSide.LEFT,
            scenicFocus = Map3DScenicFocus.CITY_SKYLINE,
            recommendedCarIndices = listOf(0L, 5L),
            recommendedSeatBand = Map3DScenicSeatBand.HIGH_DECK_OBSERVATION,
            junctionKey = null,
            labelKey = "scenic.keihanshin.hinotori80000.high_deck_meihan_skyline",
            titleZh = "近鐵 80000 系火之鳥",
            titleEn = "Kintetsu 80000 Series Hinotori",
            titleJa = "近鉄 80000系 ひのとり",
            scenicTagZh = "1／6 號高地板尊榮展望車・名阪天際線",
            scenicTagEn = "Cars 1 & 6 High-Deck Premium · Meihan Skyline",
            scenicTagJa = "1・6号車ハイデッカープレミアム展望",
        ),
    )

    // Twelve real-world scenarios

    val SCENARIOS: List<Map3DScenicCatalogScenario> = listOf(
        Map3DScenicCatalogScenario(
            id = "S01", region = Map3DScenicTrainRegion.KYUSHU,
            titleZh = "由布院之森雙向慈恩瀑布景觀側切換",
            titleEn = "Yufuin no Mori bidirectional Jion Falls window side flip",
            focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE, caseIDs = listOf("V01", "V02"),
        ),
        Map3DScenicCatalogScenario(
            id = "S02", region = Map3DScenicTrainRegion.KYUSHU,
            titleZh = "阿蘇男孩 1／4 號車全景展望席與中間車廂導引",
            titleEn = "ASO BOY! Cars 1 & 4 panorama lounges and mid-car guidance",
            focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION, caseIDs = listOf("V03", "V04"),
        ),
        Map3DScenicCatalogScenario(
            id = "S03", region = Map3DScenicTrainRegion.KYUSHU,
            titleZh = "指宿之玉手箱雙向錦江灣面海吧台側",
            titleEn = "Ibusuki no Tamatebako bidirectional Kinko Bay counter side",
            focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE, caseIDs = listOf("V05", "V06"),
        ),
        Map3DScenicCatalogScenario(
            id = "S04", region = Map3DScenicTrainRegion.KYUSHU,
            titleZh = "883／885 音速號小倉方向反轉前後別府灣側",
            titleEn = "Sonic 883 & 885 pre/post-Kokura junction reversal for Beppu Bay",
            focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL, caseIDs = listOf("V07", "V08", "V09", "V10"),
        ),
        Map3DScenicCatalogScenario(
            id = "S05", region = Map3DScenicTrainRegion.KYUSHU,
            titleZh = "783 綠號／豪斯登堡早岐併解結與方向反轉",
            titleEn = "Midori / Huis Ten Bosch 783 Haiki split and reversal",
            focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL, caseIDs = listOf("V11", "V12"),
        ),
        Map3DScenicCatalogScenario(
            id = "S06", region = Map3DScenicTrainRegion.TOKYO,
            titleZh = "東海道新幹線 N700S 雙向 E 席富士山鎖定",
            titleEn = "Tokaido Shinkansen N700S bidirectional Seat E Mount Fuji lock",
            focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE, caseIDs = listOf("V13", "V14"),
        ),
        Map3DScenicCatalogScenario(
            id = "S07", region = Map3DScenicTrainRegion.TOKYO,
            titleZh = "成田特快天際線查詢與未知列車安全退路",
            titleEn = "Narita Express skyline lookup and unknown train fallback",
            focus = Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP, caseIDs = listOf("V15", "V16"),
        ),
        Map3DScenicCatalogScenario(
            id = "S08", region = Map3DScenicTrainRegion.TOKYO,
            titleZh = "小田急 GSE 與百合海鷗號越界車廂夾緊與展望推薦",
            titleEn = "Odakyu GSE and Yurikamome out-of-range car clamping and panorama pick",
            focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION, caseIDs = listOf("V17", "V18"),
        ),
        Map3DScenicCatalogScenario(
            id = "S09", region = Map3DScenicTrainRegion.KEIHANSHIN,
            titleZh = "黑潮號紀伊水道太平洋海景側",
            titleEn = "Kuroshio 287 Kii Channel Pacific ocean side",
            focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE, caseIDs = listOf("V19"),
        ),
        Map3DScenicCatalogScenario(
            id = "S10", region = Map3DScenicTrainRegion.KEIHANSHIN,
            titleZh = "雷鳥號湖西線返程琵琶湖景觀側",
            titleEn = "Thunderbird 683 inbound Kosei Line Lake Biwa side",
            focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE, caseIDs = listOf("V20"),
        ),
        Map3DScenicCatalogScenario(
            id = "S11", region = Map3DScenicTrainRegion.KEIHANSHIN,
            titleZh = "阪急京とれいん雅洛坪庭車與京阪 8000 雙層車導引",
            titleEn = "Hankyu Kyo-Train Garaku garden salon and Keihan 8000 double-decker pick",
            focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION, caseIDs = listOf("V21", "V22"),
        ),
        Map3DScenicCatalogScenario(
            id = "S12", region = Map3DScenicTrainRegion.KYUSHU,
            titleZh = "西九州海鷗號忽略非折返旗標與日輪號海景側查詢",
            titleEn = "Kamome ignores non-junction reversal flag and Nichirin ocean lookup",
            focus = Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP, caseIDs = listOf("V23", "V24"),
        ),
    )

    // Twenty-four worked cases (pinned to exact Swift & Kotlin parity lines)

    val CASES: List<Map3DScenicCatalogCase> = listOf(
        Map3DScenicCatalogCase(
            id = "V01", scenarioID = "S01", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("kyushuYufuinNoMori", Map3DScenicTravelDirection.OUTBOUND, 0L, false),
            expectedLine = "V01 status=matchedRecommendedCar key=kyushuYufuinNoMori reg=kyushu grp=kyushuKyudaiMain cars=5 car=0 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=waterfall recCar=true nearCar=0 band=highDeckObservation score=580 lbl=scenic.kyushu.yufuin_no_mori.jion_falls",
        ),
        Map3DScenicCatalogCase(
            id = "V02", scenarioID = "S01", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("kyushuYufuinNoMori", Map3DScenicTravelDirection.INBOUND, 4L, false),
            expectedLine = "V02 status=matchedRecommendedCar key=kyushuYufuinNoMori reg=kyushu grp=kyushuKyudaiMain cars=5 car=4 clamped=false pat=right side=left phys=right col=D pano=false rev=false junc=none foc=waterfall recCar=true nearCar=4 band=highDeckObservation score=580 lbl=scenic.kyushu.yufuin_no_mori.jion_falls",
        ),
        Map3DScenicCatalogCase(
            id = "V03", scenarioID = "S02", focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION,
            query = Map3DScenicWindowQuery("kyushuAsoboy", Map3DScenicTravelDirection.OUTBOUND, 0L, false),
            expectedLine = "V03 status=matchedRecommendedCar key=kyushuAsoboy reg=kyushu grp=kyushuHohiMain cars=4 car=0 clamped=false pat=bothPanoramic side=right phys=right col=D pano=true rev=false junc=none foc=mountainValley recCar=true nearCar=0 band=frontRearPanorama score=560 lbl=scenic.kyushu.asoboy.panorama_caldera",
        ),
        Map3DScenicCatalogCase(
            id = "V04", scenarioID = "S02", focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION,
            query = Map3DScenicWindowQuery("kyushuAsoboy", Map3DScenicTravelDirection.OUTBOUND, 2L, false),
            expectedLine = "V04 status=matchedStandardCar key=kyushuAsoboy reg=kyushu grp=kyushuHohiMain cars=4 car=2 clamped=false pat=bothPanoramic side=right phys=right col=D pano=true rev=false junc=none foc=mountainValley recCar=false nearCar=3 band=frontRearPanorama score=460 lbl=scenic.kyushu.asoboy.panorama_caldera",
        ),
        Map3DScenicCatalogCase(
            id = "V05", scenarioID = "S03", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("kyushuTamatebako", Map3DScenicTravelDirection.OUTBOUND, 0L, false),
            expectedLine = "V05 status=matchedRecommendedCar key=kyushuTamatebako reg=kyushu grp=kyushuIbusukiMakurazaki cars=2 car=0 clamped=false pat=left side=left phys=left col=A pano=false rev=false junc=none foc=ocean recCar=true nearCar=0 band=seaFacingCounter score=570 lbl=scenic.kyushu.tamatebako.kinko_bay_bar",
        ),
        Map3DScenicCatalogCase(
            id = "V06", scenarioID = "S03", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("kyushuTamatebako", Map3DScenicTravelDirection.INBOUND, 1L, false),
            expectedLine = "V06 status=matchedRecommendedCar key=kyushuTamatebako reg=kyushu grp=kyushuIbusukiMakurazaki cars=2 car=1 clamped=false pat=left side=right phys=left col=A pano=false rev=false junc=none foc=ocean recCar=true nearCar=1 band=seaFacingCounter score=570 lbl=scenic.kyushu.tamatebako.kinko_bay_bar",
        ),
        Map3DScenicCatalogCase(
            id = "V07", scenarioID = "S04", focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL,
            query = Map3DScenicWindowQuery("kyushu883", Map3DScenicTravelDirection.OUTBOUND, 0L, false),
            expectedLine = "V07 status=matchedRecommendedCar key=kyushu883 reg=kyushu grp=kyushuNippoMain cars=7 car=0 clamped=false pat=reversesAtJunction side=right phys=right col=D pano=false rev=false junc=kokura foc=ocean recCar=true nearCar=0 band=junctionReversalScenic score=570 lbl=scenic.kyushu.sonic883.kokura_beppu_bay",
        ),
        Map3DScenicCatalogCase(
            id = "V08", scenarioID = "S04", focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL,
            query = Map3DScenicWindowQuery("kyushu883", Map3DScenicTravelDirection.OUTBOUND, 0L, true),
            expectedLine = "V08 status=matchedRecommendedCar key=kyushu883 reg=kyushu grp=kyushuNippoMain cars=7 car=0 clamped=false pat=reversesAtJunction side=left phys=right col=D pano=false rev=true junc=kokura foc=ocean recCar=true nearCar=0 band=junctionReversalScenic score=570 lbl=scenic.kyushu.sonic883.kokura_beppu_bay",
        ),
        Map3DScenicCatalogCase(
            id = "V09", scenarioID = "S04", focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL,
            query = Map3DScenicWindowQuery("kyushu885", Map3DScenicTravelDirection.INBOUND, 3L, false),
            expectedLine = "V09 status=matchedStandardCar key=kyushu885 reg=kyushu grp=kyushuNippoMain cars=6 car=3 clamped=false pat=reversesAtJunction side=right phys=right col=D pano=false rev=false junc=kokura foc=ocean recCar=false nearCar=5 band=junctionReversalScenic score=470 lbl=scenic.kyushu.sonic885.kokura_beppu_bay",
        ),
        Map3DScenicCatalogCase(
            id = "V10", scenarioID = "S04", focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL,
            query = Map3DScenicWindowQuery("kyushu885", Map3DScenicTravelDirection.INBOUND, 5L, true),
            expectedLine = "V10 status=matchedRecommendedCar key=kyushu885 reg=kyushu grp=kyushuNippoMain cars=6 car=5 clamped=false pat=reversesAtJunction side=left phys=right col=D pano=false rev=true junc=kokura foc=ocean recCar=true nearCar=5 band=junctionReversalScenic score=570 lbl=scenic.kyushu.sonic885.kokura_beppu_bay",
        ),
        Map3DScenicCatalogCase(
            id = "V11", scenarioID = "S05", focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL,
            query = Map3DScenicWindowQuery("kyushu783", Map3DScenicTravelDirection.OUTBOUND, 4L, false),
            expectedLine = "V11 status=matchedRecommendedCar key=kyushu783 reg=kyushu grp=kyushuSaseboOmura cars=8 car=4 clamped=false pat=reversesAtJunction side=right phys=right col=D pano=false rev=false junc=haiki foc=ocean recCar=true nearCar=4 band=coupledSplitPanorama score=570 lbl=scenic.kyushu.midori_htb783.haiki_sasebo_bay",
        ),
        Map3DScenicCatalogCase(
            id = "V12", scenarioID = "S05", focus = Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL,
            query = Map3DScenicWindowQuery("kyushu783", Map3DScenicTravelDirection.OUTBOUND, 0L, true),
            expectedLine = "V12 status=matchedRecommendedCar key=kyushu783 reg=kyushu grp=kyushuSaseboOmura cars=8 car=0 clamped=false pat=reversesAtJunction side=left phys=right col=D pano=false rev=true junc=haiki foc=ocean recCar=true nearCar=0 band=coupledSplitPanorama score=570 lbl=scenic.kyushu.midori_htb783.haiki_sasebo_bay",
        ),
        Map3DScenicCatalogCase(
            id = "V13", scenarioID = "S06", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("n700s", Map3DScenicTravelDirection.OUTBOUND, 6L, false),
            expectedLine = "V13 status=matchedRecommendedCar key=n700s reg=tokyo grp=tokyoTokaidoShinkansen cars=16 car=6 clamped=false pat=right side=right phys=right col=E pano=false rev=false junc=none foc=mountFuji recCar=true nearCar=6 band=fujiSeatE score=600 lbl=scenic.tokyo.tokaido_n700s.mount_fuji_e_seat",
        ),
        Map3DScenicCatalogCase(
            id = "V14", scenarioID = "S06", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("n700s", Map3DScenicTravelDirection.INBOUND, 10L, false),
            expectedLine = "V14 status=matchedRecommendedCar key=n700s reg=tokyo grp=tokyoTokaidoShinkansen cars=16 car=10 clamped=false pat=right side=left phys=right col=E pano=false rev=false junc=none foc=mountFuji recCar=true nearCar=10 band=fujiSeatE score=600 lbl=scenic.tokyo.tokaido_n700s.mount_fuji_e_seat",
        ),
        Map3DScenicCatalogCase(
            id = "V15", scenarioID = "S07", focus = Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP,
            query = Map3DScenicWindowQuery("jreastE259", Map3DScenicTravelDirection.OUTBOUND, 5L, false),
            expectedLine = "V15 status=matchedRecommendedCar key=jreastE259 reg=tokyo grp=tokyoNaritaCorridor cars=6 car=5 clamped=false pat=left side=left phys=left col=A pano=false rev=false junc=none foc=citySkyline recCar=true nearCar=5 band=skylineWindow score=550 lbl=scenic.tokyo.narita_express.tokyo_skyline",
        ),
        Map3DScenicCatalogCase(
            id = "V16", scenarioID = "S07", focus = Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP,
            query = Map3DScenicWindowQuery("unknownLocal999", Map3DScenicTravelDirection.INBOUND, 3L, true),
            expectedLine = "V16 status=unknownTrainFallback key=unknownLocal999 reg=none grp=none cars=1 car=0 clamped=true pat=none side=right phys=left col=A pano=false rev=false junc=none foc=none recCar=false nearCar=0 band=none score=0 lbl=scenic.fallback.standard_window",
        ),
        Map3DScenicCatalogCase(
            id = "V17", scenarioID = "S08", focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION,
            query = Map3DScenicWindowQuery("odakyuRomancecarGse", Map3DScenicTravelDirection.OUTBOUND, 99L, false),
            expectedLine = "V17 status=matchedRecommendedCar key=odakyuRomancecarGse reg=tokyo grp=tokyoHakoneCorridor cars=7 car=6 clamped=true pat=bothPanoramic side=right phys=right col=D pano=true rev=false junc=none foc=mountFuji recCar=true nearCar=6 band=frontRearPanorama score=600 lbl=scenic.tokyo.romancecar_gse.hakone_fuji_panorama",
        ),
        Map3DScenicCatalogCase(
            id = "V18", scenarioID = "S08", focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION,
            query = Map3DScenicWindowQuery("yurikamome7300", Map3DScenicTravelDirection.OUTBOUND, -2L, false),
            expectedLine = "V18 status=matchedRecommendedCar key=yurikamome7300 reg=tokyo grp=tokyoBayMiura cars=6 car=0 clamped=true pat=bothPanoramic side=left phys=left col=L pano=true rev=false junc=none foc=citySkyline recCar=true nearCar=0 band=frontRearPanorama score=550 lbl=scenic.tokyo.yurikamome7300.rainbow_bridge_skyline",
        ),
        Map3DScenicCatalogCase(
            id = "V19", scenarioID = "S09", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("jrWest287Kuroshio", Map3DScenicTravelDirection.OUTBOUND, 0L, false),
            expectedLine = "V19 status=matchedRecommendedCar key=jrWest287Kuroshio reg=keihanshin grp=kansaiKinokuniCoast cars=6 car=0 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=ocean recCar=true nearCar=0 band=oceanScenicWindow score=570 lbl=scenic.keihanshin.kuroshio287.pacific_kii_coast",
        ),
        Map3DScenicCatalogCase(
            id = "V20", scenarioID = "S10", focus = Map3DScenicCatalogCaseFocus.DIRECTION_SIDE,
            query = Map3DScenicWindowQuery("jrWest683Thunderbird", Map3DScenicTravelDirection.INBOUND, 8L, false),
            expectedLine = "V20 status=matchedRecommendedCar key=jrWest683Thunderbird reg=keihanshin grp=kansaiKoseiBiwa cars=9 car=8 clamped=false pat=right side=left phys=right col=D pano=false rev=false junc=none foc=lake recCar=true nearCar=8 band=lakeViewWindow score=570 lbl=scenic.keihanshin.thunderbird683.lake_biwa_kosei",
        ),
        Map3DScenicCatalogCase(
            id = "V21", scenarioID = "S11", focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION,
            query = Map3DScenicWindowQuery("hankyu7000Garaku", Map3DScenicTravelDirection.OUTBOUND, 1L, false),
            expectedLine = "V21 status=matchedRecommendedCar key=hankyu7000Garaku reg=keihanshin grp=kansaiHankyuKyoto cars=6 car=1 clamped=false pat=bothPanoramic side=left phys=left col=A pano=true rev=false junc=none foc=ancientGarden recCar=true nearCar=1 band=kyotoGardenSalon score=560 lbl=scenic.keihanshin.kyo_train_garaku.kyoto_garden_salon",
        ),
        Map3DScenicCatalogCase(
            id = "V22", scenarioID = "S11", focus = Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION,
            query = Map3DScenicWindowQuery("keihan8000", Map3DScenicTravelDirection.OUTBOUND, 4L, false),
            expectedLine = "V22 status=matchedStandardCar key=keihan8000 reg=keihanshin grp=kansaiKeihanKyoto cars=8 car=4 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=ancientGarden recCar=false nearCar=3 band=doubleDeckerUpper score=460 lbl=scenic.keihanshin.keihan8000.double_deck_higashiyama",
        ),
        Map3DScenicCatalogCase(
            id = "V23", scenarioID = "S12", focus = Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP,
            query = Map3DScenicWindowQuery("n700sKamome", Map3DScenicTravelDirection.OUTBOUND, 1L, true),
            expectedLine = "V23 status=matchedRecommendedCar key=n700sKamome reg=kyushu grp=kyushuNishiShinkansen cars=6 car=1 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=ocean recCar=true nearCar=1 band=shinkansen2x2Window score=570 lbl=scenic.kyushu.kamome_n700s.omura_bay",
        ),
        Map3DScenicCatalogCase(
            id = "V24", scenarioID = "S12", focus = Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP,
            query = Map3DScenicWindowQuery("kyushu787", Map3DScenicTravelDirection.INBOUND, 2L, false),
            expectedLine = "V24 status=matchedStandardCar key=kyushu787 reg=kyushu grp=kyushuNippoSouth cars=6 car=2 clamped=false pat=left side=right phys=left col=A pano=false rev=false junc=none foc=ocean recCar=false nearCar=3 band=greenSalonWindow score=470 lbl=scenic.kyushu.nichirin787.hyuga_nada_coast",
        ),
    )

    /** What is wrong with the catalog registry; empty when every invariant holds. */
    fun problems(
        entries: List<Map3DScenicTrainEntry> = ENTRIES,
        constants: List<Map3DScenicCatalogConstant> = CONSTANTS,
        scenarios: List<Map3DScenicCatalogScenario> = SCENARIOS,
        cases: List<Map3DScenicCatalogCase> = CASES,
    ): List<String> {
        val found = mutableListOf<String>()
        if (KYUSHU_TRAIN_COUNT + TOKYO_TRAIN_COUNT + KEIHANSHIN_TRAIN_COUNT != CATALOG_TRAIN_COUNT) {
            found.add("region counts do not sum to catalogTrainCount")
        }
        if (entries.size.toLong() != CATALOG_TRAIN_COUNT) {
            found.add("${entries.size} entries, not $CATALOG_TRAIN_COUNT")
        }
        if (entries.count { it.region == Map3DScenicTrainRegion.KYUSHU }.toLong() != KYUSHU_TRAIN_COUNT) {
            found.add("kyushu entry count does not match kyushuTrainCount")
        }
        if (entries.count { it.region == Map3DScenicTrainRegion.TOKYO }.toLong() != TOKYO_TRAIN_COUNT) {
            found.add("tokyo entry count does not match tokyoTrainCount")
        }
        if (entries.count { it.region == Map3DScenicTrainRegion.KEIHANSHIN }.toLong() != KEIHANSHIN_TRAIN_COUNT) {
            found.add("keihanshin entry count does not match keihanshinTrainCount")
        }
        if (!(MIN_REAL_CAR_COUNT >= Map3DPassengerWindowSeatRegistry.MIN_CAR_COUNT &&
                MIN_REAL_CAR_COUNT < MAX_REAL_CAR_COUNT &&
                MAX_REAL_CAR_COUNT <= Map3DPassengerWindowSeatRegistry.MAX_CAR_COUNT)
        ) {
            found.add("real car count bounds out of range")
        }
        if (STANDARD_CAR_WIDTH_MM != Map3DPassengerWindowSeatRegistry.DEFAULT_CAR_WIDTH_MM) {
            found.add("standardCarWidthMm does not align with Decision 2064 defaultCarWidthMm")
        }
        if (SHINKANSEN_CAR_WIDTH_MM < Map3DPassengerWindowSeatRegistry.WIDE_BODY_WIDTH_THRESHOLD_MM) {
            found.add("shinkansenCarWidthMm is below Decision 2064 wideBodyWidthThresholdMm")
        }
        if (PANORAMIC_SIDE_BONUS_SCORE + PRIMARY_PANORAMIC_TIE_BONUS_SCORE != SCENIC_SIDE_MATCH_BONUS_SCORE) {
            found.add("panoramic side score plus tie bonus does not equal scenicSideMatchBonusScore")
        }
        val seenKeys = mutableSetOf<String>()
        val seenLabels = mutableSetOf<String>()
        for (entry in entries) {
            if (!seenKeys.add(entry.trainKey)) {
                found.add("duplicate trainKey ${entry.trainKey}")
            }
            if (!seenLabels.add(entry.labelKey)) {
                found.add("duplicate labelKey ${entry.labelKey}")
            }
            if (region(entry.routeGroup) != entry.region) {
                found.add("${entry.trainKey} routeGroup ${entry.routeGroup.rawValue} does not match region ${entry.region.rawValue}")
            }
            if (entry.realCarCount < MIN_REAL_CAR_COUNT || entry.realCarCount > MAX_REAL_CAR_COUNT) {
                found.add("${entry.trainKey} realCarCount ${entry.realCarCount} out of range")
            }
            if (entry.carWidthMm < Map3DPassengerWindowSeatRegistry.MIN_CAR_WIDTH_MM ||
                entry.carWidthMm > Map3DPassengerWindowSeatRegistry.MAX_CAR_WIDTH_MM
            ) {
                found.add("${entry.trainKey} carWidthMm ${entry.carWidthMm} out of Decision 2064 bounds")
            }
            if (entry.recommendedCarIndices.isEmpty()) {
                found.add("${entry.trainKey} has no recommendedCarIndices")
            }
            var prevCar = -1L
            for (car in entry.recommendedCarIndices) {
                if (car < 0L || car >= entry.realCarCount) {
                    found.add("${entry.trainKey} recommended car $car out of 0..<${entry.realCarCount}")
                }
                if (car <= prevCar) {
                    found.add("${entry.trainKey} recommendedCarIndices not strictly ascending")
                }
                prevCar = car
            }
            when (entry.scenicSidePattern) {
                Map3DScenicSidePattern.LEFT -> {
                    if (entry.outboundScenicSide != Map3DWindowSide.LEFT || entry.inboundScenicSide != Map3DWindowSide.RIGHT) {
                        found.add("${entry.trainKey} left pattern sides mismatch")
                    }
                    if (entry.junctionKey != null) {
                        found.add("${entry.trainKey} non-reversing train carries junctionKey")
                    }
                }
                Map3DScenicSidePattern.RIGHT -> {
                    if (entry.outboundScenicSide != Map3DWindowSide.RIGHT || entry.inboundScenicSide != Map3DWindowSide.LEFT) {
                        found.add("${entry.trainKey} right pattern sides mismatch")
                    }
                    if (entry.junctionKey != null) {
                        found.add("${entry.trainKey} non-reversing train carries junctionKey")
                    }
                }
                Map3DScenicSidePattern.BOTH_PANORAMIC -> {
                    if (entry.outboundScenicSide.opposite != entry.inboundScenicSide) {
                        found.add("${entry.trainKey} panoramic primary sides are not opposite")
                    }
                    if (entry.junctionKey != null) {
                        found.add("${entry.trainKey} panoramic train carries junctionKey")
                    }
                }
                Map3DScenicSidePattern.REVERSES_AT_JUNCTION -> {
                    if (entry.junctionKey.isNullOrEmpty()) {
                        found.add("${entry.trainKey} reversesAtJunction missing junctionKey")
                    }
                }
            }
            if (entry.titleZh.isEmpty() || entry.titleEn.isEmpty() || entry.titleJa.isEmpty() ||
                entry.scenicTagZh.isEmpty() || entry.scenicTagEn.isEmpty() || entry.scenicTagJa.isEmpty()
            ) {
                found.add("${entry.trainKey} has empty trilingual text")
            }
        }
        if (entries.map { it.scenicSidePattern }.toSet() != Map3DScenicSidePattern.entries.toSet()) {
            found.add("a scenicSidePattern has no catalog entry")
        }
        if (entries.map { it.scenicFocus }.toSet() != Map3DScenicFocus.entries.toSet()) {
            found.add("a scenicFocus has no catalog entry")
        }
        if (entries.map { it.seatLayout }.toSet() != Map3DPassengerSeatLayout.entries.toSet()) {
            found.add("a Decision 2064 seatLayout has no catalog entry")
        }
        val constNames = mutableSetOf<String>()
        for (constant in constants) {
            if (!constNames.add(constant.name)) {
                found.add("constant ${constant.name} listed twice")
            }
        }
        if (scenarios.size.toLong() != SCENARIO_COUNT) {
            found.add("${scenarios.size} scenarios, not $SCENARIO_COUNT")
        }
        if (cases.size.toLong() != WORKED_CASE_COUNT) {
            found.add("${cases.size} cases, not $WORKED_CASE_COUNT")
        }
        if (scenarios.map { it.id }.toSet().size != scenarios.size) found.add("duplicate scenario id")
        if (cases.map { it.id }.toSet().size != cases.size) found.add("duplicate case id")
        if (scenarios.map { it.region }.toSet() != Map3DScenicTrainRegion.entries.toSet()) {
            found.add("a region has no scenario")
        }
        if (scenarios.map { it.focus }.toSet() != Map3DScenicCatalogCaseFocus.entries.toSet()) {
            found.add("a focus has no scenario")
        }
        for ((index, item) in cases.withIndex()) {
            val expectedID = "V" + (index + 1).toString().padStart(2, '0')
            if (item.id != expectedID) found.add("case ${index + 1} is ${item.id}, not $expectedID")
            if (!item.expectedLine.startsWith(item.id + " ")) {
                found.add("${item.id} expectedLine does not start with its id")
            }
            val scenario = scenarios.firstOrNull { it.id == item.scenarioID }
            if (scenario == null) {
                found.add("${item.id} names unknown scenario ${item.scenarioID}")
                continue
            }
            if (!scenario.caseIDs.contains(item.id)) found.add("${scenario.id} does not list ${item.id}")
            if (scenario.focus != item.focus) found.add("${item.id} focus differs from ${scenario.id}")
        }
        for (scenario in scenarios) {
            if (scenario.caseIDs.isEmpty()) found.add("${scenario.id} has no case")
            for (caseID in scenario.caseIDs) {
                if (cases.none { it.id == caseID && it.scenarioID == scenario.id }) {
                    found.add("${scenario.id} lists $caseID, which is not its case")
                }
            }
        }
        return found
    }
}
