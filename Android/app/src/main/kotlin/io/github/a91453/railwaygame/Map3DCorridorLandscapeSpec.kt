package io.github.a91453.railwaygame

/*
 * Decision 2052: the Android copy of iOS's decision 1493
 * (Sources/GamePresentation/Map3DCorridorLandscapeSpec.swift), the natural
 * landscape beside Taiwan's and Japan's high-speed and main lines as plain
 * values: how a field becomes a parcel and its tone in each month, six corridor
 * biomes, the clearances that keep fields, trees and piers off the line, and the
 * layers from river bed up to the viaduct's barrier.
 *
 * Nothing here draws, and no renderer reads it yet, on iOS or here. No colour is
 * written here either: a tone names a ground of the palette and a shade step.
 *
 * Every number is a Long, because Swift's Int has 64 bits; only positions in a
 * list and enum indices are Int. The rules are in Map3DCorridorLandscapeEngine.
 * Change iOS first: Map3DCorridorLandscapeEngineTest reads the Swift files and
 * holds these to them.
 */

// Biomes

/** The six kinds of corridor landscape. */
internal enum class Map3DCorridorBiome(val rawValue: String, val isTaiwan: Boolean) {
    /** Changhua, Yunlin and Chiayi: paddies, windbreaks, wide braided rivers. */
    TAIWAN_WESTERN_PLAIN("taiwanWesternPlain", true),

    /** Hualien and Taitung: a narrow valley of terraced paddies between two ranges. */
    TAIWAN_EAST_RIFT_VALLEY("taiwanEastRiftValley", true),

    /** Shizuoka: tea on the hills, coastal pines, the Fuji and Oi rivers. */
    TOKAIDO_FUJI_TEA_HILLS("tokaidoFujiTeaHills", false),

    /** The Nobi plain to Keihanshin: dense towns and small fields between. */
    TOKAIDO_NOBI_KANSAI_URBAN("tokaidoNobiKansaiUrban", false),

    /** The Sanyo line: long tunnels, Seto Inland Sea hills and citrus. */
    SANYO_SETO_INLAND_TUNNEL("sanyoSetoInlandTunnel", false),

    /** Kyushu: Aso and Kagoshima's volcanic hills and fields. */
    KYUSHU_VOLCANIC_VALLEY("kyushuVolcanicValley", false),
}

/** The game's regions by the names they are saved under (GameCore's `RegionID`). */
internal enum class Map3DCorridorRegion(val rawValue: String, val isJapanRegion: Boolean) {
    TAIWAN("taiwan", false),
    HONG_KONG("hongKong", false),
    ROVANIEMI("rovaniemi", false),
    FUKUOKA("fukuoka", true),
    JP_KANSAI("jp-kansai", true),
    JP_NAGOYA("jp-nagoya", true),
    JP_TOKYO("jp-tokyo", true),
    JP_SANYO("jp-sanyo", true),
    JP_HOKURIKU("jp-hokuriku", true),
}

/** The four kinds of tree a corridor plants. */
internal enum class Map3DCorridorTreeKind(val rawValue: String) {
    CONIFER("conifer"),
    BROADLEAF("broadleaf"),
    BAMBOO("bamboo"),
    TEA_ROW("teaRow"),
}

/** What a viaduct carries at its edges. */
internal enum class Map3DCorridorNoiseBarrier(val rawValue: String) {
    NO_BARRIER("noBarrier"),
    LOW_PARAPET("lowParapet"),
    CONCRETE_WALL("concreteWall"),
    TRANSPARENT_PANEL("transparentPanel"),
}

/** How a river's banks are built. */
internal enum class Map3DCorridorBankStyle(val rawValue: String) {
    CONCRETE_REVETMENT("concreteRevetment"),
    RIPRAP("riprap"),
    GABION("gabion"),
    NATURAL_BANK("naturalBank"),
}

/** What a corridor's orchards grow. */
internal enum class Map3DCorridorOrchardCrop(val rawValue: String) {
    TEA("tea"),
    CITRUS("citrus"),
    FRUIT_TREES("fruitTrees"),
}

/** A biome's share of each kind of tree, in percent (sum 100). */
internal data class Map3DCorridorTreeMix(
    val conifer: Long,
    val broadleaf: Long,
    val bamboo: Long,
    val teaRow: Long,
) {
    fun share(kind: Map3DCorridorTreeKind): Long = when (kind) {
        Map3DCorridorTreeKind.CONIFER -> conifer
        Map3DCorridorTreeKind.BROADLEAF -> broadleaf
        Map3DCorridorTreeKind.BAMBOO -> bamboo
        Map3DCorridorTreeKind.TEA_ROW -> teaRow
    }

    val total: Long get() = conifer + broadleaf + bamboo + teaRow
}

/** A biome's share of the land beside the line, in percent (sum 100). */
internal data class Map3DCorridorCoverMix(
    val field: Long,
    val orchard: Long,
    val forest: Long,
    val urban: Long,
    val river: Long,
) {
    val total: Long get() = this.field + orchard + forest + urban + river
}

/** One corridor biome. The weights are look targets for the scene's mix, rounded, not survey figures. */
internal data class Map3DCorridorBiomeProfile(
    val biome: Map3DCorridorBiome,
    /** The game's regions whose maps the biome lies in. */
    val regions: List<Map3DCorridorRegion>,
    val calendar: Map3DCorridorCropCalendar,
    val cover: Map3DCorridorCoverMix,
    val trees: Map3DCorridorTreeMix,
    val orchardCrop: Map3DCorridorOrchardCrop,
    /** The share of the fields laid as terraces, in percent. */
    val terracedFieldPercent: Long,
    /** The distance between two piers of the usual viaduct. */
    val pierSpacingCentimetres: Long,
    /** The share of the line on viaduct and in tunnel, in percent. */
    val viaductPercent: Long,
    val tunnelPercent: Long,
    val noiseBarrier: Map3DCorridorNoiseBarrier,
    /** The barrier's height above the deck; 0 with no barrier. */
    val barrierHeightCentimetres: Long,
    /** The share of a river's bed between its banks that lies dry as gravel bars outside floods, in percent. */
    val riverSandbarPercent: Long,
    val bankStyle: Map3DCorridorBankStyle,
    /** How high the hills nearest the line rise above it. */
    val hillReliefMetres: Long,
    /** The distance between two windbreak rows across the fields; 0 for none. */
    val windbreakSpacingMetres: Long,
)

// Seasons and tones

/** The season of a month (spring March to May). */
internal enum class Map3DCorridorSeason(val rawValue: String) {
    SPRING("spring"),
    SUMMER("summer"),
    AUTUMN("autumn"),
    WINTER("winter");

    companion object {
        /** The season of [month] (1..12, any other wrapped into it). */
        fun of(month: Long): Map3DCorridorSeason = when (Map3DCorridorCropCalendar.monthIndex(month) + 1) {
            in 3..5 -> SPRING
            in 6..8 -> SUMMER
            in 9..11 -> AUTUMN
            else -> WINTER
        }
    }
}

/** The grounds of iOS's `Map3DPalette.GroundKind`, in its order. Android's palette has no such list yet. */
internal enum class Map3DCorridorGroundKind(val rawValue: String) {
    PLAIN("plain"),
    YARD("yard"),
    PAVED("paved"),
    FOREST("forest"),
    FIELD("field"),
    MEADOW("meadow"),
    BARE_GROUND("bareGround"),
    MARSH("marsh"),
}

/**
 * A field parcel's eight tones by Swift's names ([caseName]); Swift's raw value
 * 0..7 is the `ordinal`.
 *
 * [groundKind] is the palette's ground the tone starts from, and [shadeStep] how
 * many lightness steps it lies from it: negative deeper, positive paler.
 */
internal enum class Map3DCorridorParcelTone(
    val caseName: String,
    val groundKind: Map3DCorridorGroundKind,
    val shadeStep: Long,
) {
    /** Flooded for planting: the sky in the water. */
    FLOODED_MIRROR("floodedMirror", Map3DCorridorGroundKind.MARSH, 1),
    SEEDLING_GREEN("seedlingGreen", Map3DCorridorGroundKind.FIELD, 1),
    LUSH_GREEN("lushGreen", Map3DCorridorGroundKind.FIELD, 0),
    DEEP_GREEN("deepGreen", Map3DCorridorGroundKind.FIELD, -2),
    RIPENING_GOLD("ripeningGold", Map3DCorridorGroundKind.MEADOW, 0),
    HARVEST_GOLD("harvestGold", Map3DCorridorGroundKind.MEADOW, 1),

    /** Ploughed or stubble, left over winter. */
    PLOUGHED_SOIL("ploughedSoil", Map3DCorridorGroundKind.BARE_GROUND, -1),

    /** Rape or green manure in flower. */
    RAPESEED_YELLOW("rapeseedYellow", Map3DCorridorGroundKind.MEADOW, 2),
}

/**
 * A rice calendar: [monthWeights] has a row for each month, January to December,
 * and in it each tone's share of the parcels in percent.
 */
internal enum class Map3DCorridorCropCalendar(val rawValue: String, val monthWeights: List<List<Long>>) {
    /**
     * Two crops a year: planted February to March and July to August, harvested
     * June to July and October to November; rape or green manure over winter.
     */
    TAIWAN_DOUBLE_RICE(
        "taiwanDoubleRice",
        listOf(
            listOf(5, 5, 5, 0, 0, 0, 45, 40),
            listOf(35, 20, 0, 0, 0, 0, 30, 15),
            listOf(25, 45, 15, 0, 0, 0, 10, 5),
            listOf(5, 25, 50, 20, 0, 0, 0, 0),
            listOf(0, 5, 35, 40, 20, 0, 0, 0),
            listOf(0, 0, 10, 25, 40, 20, 5, 0),
            listOf(30, 10, 0, 5, 10, 30, 15, 0),
            listOf(15, 40, 35, 10, 0, 0, 0, 0),
            listOf(0, 10, 45, 40, 5, 0, 0, 0),
            listOf(0, 0, 10, 30, 40, 20, 0, 0),
            listOf(0, 0, 0, 5, 20, 45, 30, 0),
            listOf(0, 0, 5, 0, 0, 10, 60, 25),
        ),
    ),

    /**
     * One crop a year: flooded and planted in May, harvested September to
     * October; stubble and ploughed fields over winter.
     */
    JAPAN_SINGLE_RICE(
        "japanSingleRice",
        listOf(
            listOf(0, 0, 0, 0, 0, 5, 90, 5),
            listOf(0, 0, 0, 0, 0, 5, 85, 10),
            listOf(0, 5, 5, 0, 0, 0, 70, 20),
            listOf(15, 10, 10, 0, 0, 0, 45, 20),
            listOf(55, 25, 5, 0, 0, 0, 15, 0),
            listOf(15, 50, 30, 5, 0, 0, 0, 0),
            listOf(0, 10, 50, 40, 0, 0, 0, 0),
            listOf(0, 0, 25, 50, 25, 0, 0, 0),
            listOf(0, 0, 5, 20, 45, 30, 0, 0),
            listOf(0, 0, 0, 5, 15, 50, 30, 0),
            listOf(0, 0, 0, 0, 0, 25, 70, 5),
            listOf(0, 0, 0, 0, 0, 10, 85, 5),
        ),
    );

    /** The weights of [month] (1..12, any other wrapped into it). */
    fun weights(month: Long): List<Long> = monthWeights[monthIndex(month)]

    companion object {
        /** [month] (1..12, any other wrapped into it) as a row index 0..11. */
        fun monthIndex(month: Long): Int = (((month - 1) % 12 + 12) % 12).toInt()
    }
}

// Parcels and budgets

/** How a field's outline becomes a low-polygon parcel. */
internal data class Map3DCorridorParcelRules(
    /** A parcel smaller than this is noise and dropped. */
    val minimumAreaSquareMetres: Long,
    /** A parcel keeps at most this many corners. */
    val maximumVertices: Long,
    /**
     * The bund (the earth ridge or canal edge) shows as the parcel's edge inset
     * by this much, the parcel's seed picking within it.
     */
    val minimumInsetCentimetres: Long,
    val maximumInsetCentimetres: Long,
    /** A corner's inset may reach at most this many times the inset. */
    val miterLimit: Long,
) {
    /** The bounds the rules may not cross (the checker's). */
    companion object {
        const val FLOOR_AREA_SQUARE_METRES = 400L
        const val CEILING_VERTICES = 16L
        val INSET_RANGE_CENTIMETRES = 120L..200L
    }
}

/**
 * One 1 km x 1 km chunk's budget for its field parcels. Coordinates are stored
 * in decimetres, the first corner of a parcel as two 16-bit numbers and each next
 * corner as two 16-bit differences.
 */
internal data class Map3DCorridorChunkBudget(
    val chunkSideMetres: Long,
    val nearTriangleBudget: Long,
    val farTriangleBudget: Long,
    val byteBudget: Long,
    /** The chunk's header: its key, parcel count and calendar. */
    val chunkHeaderBytes: Long,
    /** Each parcel's header: corner count, inset and seed. */
    val parcelHeaderBytes: Long,
    /** Each corner: two 16-bit numbers. */
    val vertexBytes: Long,
)

/** How a chunk's fields are drawn. */
internal enum class Map3DCorridorChunkMode(val rawValue: String) {
    /** Parcels as meshes near and far. */
    MESH_PARCELS("meshParcels"),

    /** Parcels as meshes near; far, a texture draped on the ground. */
    MESH_NEAR_DRAPE_FAR("meshNearDrapeFar"),

    /** Over budget: the fields only a texture on the ground. */
    DRAPE_ONLY("drapeOnly"),
}

// Clearances

/** How a section of line is built; [isElevated] when it runs on a deck above the ground. */
internal enum class Map3DCorridorTrackForm(val rawValue: String, val isElevated: Boolean) {
    AT_GRADE("atGrade", false),
    EMBANKMENT("embankment", false),
    CUTTING("cutting", false),
    VIADUCT("viaduct", true),
    BRIDGE("bridge", true),
    TUNNEL("tunnel", false),
}

/** The distances that keep the landscape off the line. */
internal data class Map3DCorridorClearance(
    /**
     * Beside a viaduct or bridge, a tree taller than the deck's underside stands
     * at least this far from the centre line (its crown's edge).
     */
    val viaductTallTreeSetbackCentimetres: Long,
    /** Beside a line on the ground, every parcel and tree stands at least this far from the centre line. */
    val atGradeSetbackCentimetres: Long,
    /** Under a deck, a low plant's top stays this far below the deck. */
    val underDeckHeadroomCentimetres: Long,
    /** A parcel under a viaduct keeps this far from a pier's centre. */
    val pierClearRadiusCentimetres: Long,
    /** The strip along each bank (the revetment and its berm) no pier stands in. */
    val revetmentBermCentimetres: Long,
    /** The margin beyond the low-water channel no pier stands in. */
    val channelMarginCentimetres: Long,
) {
    /** The smallest setbacks the checker accepts. */
    companion object {
        const val FLOOR_VIADUCT_TALL_TREE_SETBACK_CENTIMETRES = 600L
        const val FLOOR_AT_GRADE_SETBACK_CENTIMETRES = 800L
    }
}

/** A river's cross-section where the line bridges it, measured from the left bank. */
internal data class Map3DCorridorRiverSection(
    /** Bank to bank. */
    val widthCentimetres: Long,
    /** The low-water channel, which only a span crosses. */
    val mainChannelFromCentimetres: Long,
    val mainChannelToCentimetres: Long,
    val bankStyle: Map3DCorridorBankStyle,
)

// Layers

/**
 * The visual layers of a corridor by Swift's names ([caseName]), in draw order from
 * the river bed up; Swift's raw value is the `ordinal`. A flat sheet on the ground ([isFlat]) lies at its
 * [liftCentimetres] above the plain ground, so that no two fight for the same
 * depth; a solid layer's lift is 0.
 */
internal enum class Map3DCorridorLayer(val caseName: String, val isFlat: Boolean, val liftCentimetres: Long) {
    RIVER_BED("riverBed", true, -80),
    GROUND_PLAIN("groundPlain", true, 0),
    FIELD_PARCEL("fieldParcel", true, 3),
    BUND_AND_CANAL("bundAndCanal", true, 25),
    REVETMENT("revetment", false, 0),
    UNDERSTOREY("understorey", false, 0),
    CANOPY("canopy", false, 0),
    PIER_SHAFT("pierShaft", false, 0),
    DECK("deck", false, 0),
    BARRIER("barrier", false, 0);

    companion object {
        /** The smallest gap between two flat layers. */
        const val MINIMUM_FLAT_GAP_CENTIMETRES = 2L
    }
}

// The specification

/** The whole specification; [STANDARD] is the game's. */
internal data class Map3DCorridorLandscapeSpec(
    val parcels: Map3DCorridorParcelRules,
    val budget: Map3DCorridorChunkBudget,
    val clearance: Map3DCorridorClearance,
    val biomes: List<Map3DCorridorBiomeProfile>,
) {
    /** The profile of [biome]. */
    fun profile(biome: Map3DCorridorBiome): Map3DCorridorBiomeProfile? = biomes.firstOrNull { it.biome == biome }

    companion object {
        val STANDARD = Map3DCorridorLandscapeSpec(
            parcels = Map3DCorridorParcelRules(
                minimumAreaSquareMetres = 400,
                maximumVertices = 16,
                minimumInsetCentimetres = 120,
                maximumInsetCentimetres = 200,
                miterLimit = 3,
            ),
            budget = Map3DCorridorChunkBudget(
                chunkSideMetres = 1000,
                nearTriangleBudget = 24_000,
                farTriangleBudget = 6_000,
                byteBudget = 49_152,
                chunkHeaderBytes = 16,
                parcelHeaderBytes = 4,
                vertexBytes = 4,
            ),
            clearance = Map3DCorridorClearance(
                viaductTallTreeSetbackCentimetres = 750,
                atGradeSetbackCentimetres = 800,
                underDeckHeadroomCentimetres = 100,
                pierClearRadiusCentimetres = 300,
                revetmentBermCentimetres = 1000,
                channelMarginCentimetres = 500,
            ),
            biomes = listOf(
                Map3DCorridorBiomeProfile(
                    biome = Map3DCorridorBiome.TAIWAN_WESTERN_PLAIN,
                    regions = listOf(Map3DCorridorRegion.TAIWAN),
                    calendar = Map3DCorridorCropCalendar.TAIWAN_DOUBLE_RICE,
                    cover = Map3DCorridorCoverMix(field = 62, orchard = 6, forest = 8, urban = 16, river = 8),
                    trees = Map3DCorridorTreeMix(conifer = 10, broadleaf = 60, bamboo = 25, teaRow = 5),
                    orchardCrop = Map3DCorridorOrchardCrop.FRUIT_TREES,
                    terracedFieldPercent = 0,
                    pierSpacingCentimetres = 3000,
                    viaductPercent = 75,
                    tunnelPercent = 3,
                    noiseBarrier = Map3DCorridorNoiseBarrier.LOW_PARAPET,
                    barrierHeightCentimetres = 110,
                    riverSandbarPercent = 70,
                    bankStyle = Map3DCorridorBankStyle.CONCRETE_REVETMENT,
                    hillReliefMetres = 10,
                    windbreakSpacingMetres = 300,
                ),
                Map3DCorridorBiomeProfile(
                    biome = Map3DCorridorBiome.TAIWAN_EAST_RIFT_VALLEY,
                    regions = listOf(Map3DCorridorRegion.TAIWAN),
                    calendar = Map3DCorridorCropCalendar.TAIWAN_DOUBLE_RICE,
                    cover = Map3DCorridorCoverMix(field = 45, orchard = 5, forest = 35, urban = 5, river = 10),
                    trees = Map3DCorridorTreeMix(conifer = 15, broadleaf = 55, bamboo = 25, teaRow = 5),
                    orchardCrop = Map3DCorridorOrchardCrop.FRUIT_TREES,
                    terracedFieldPercent = 35,
                    pierSpacingCentimetres = 3000,
                    viaductPercent = 15,
                    tunnelPercent = 10,
                    noiseBarrier = Map3DCorridorNoiseBarrier.NO_BARRIER,
                    barrierHeightCentimetres = 0,
                    riverSandbarPercent = 75,
                    bankStyle = Map3DCorridorBankStyle.RIPRAP,
                    hillReliefMetres = 1200,
                    windbreakSpacingMetres = 0,
                ),
                Map3DCorridorBiomeProfile(
                    biome = Map3DCorridorBiome.TOKAIDO_FUJI_TEA_HILLS,
                    regions = listOf(Map3DCorridorRegion.JP_NAGOYA, Map3DCorridorRegion.JP_TOKYO),
                    calendar = Map3DCorridorCropCalendar.JAPAN_SINGLE_RICE,
                    cover = Map3DCorridorCoverMix(field = 30, orchard = 30, forest = 25, urban = 10, river = 5),
                    trees = Map3DCorridorTreeMix(conifer = 45, broadleaf = 20, bamboo = 10, teaRow = 25),
                    orchardCrop = Map3DCorridorOrchardCrop.TEA,
                    terracedFieldPercent = 20,
                    pierSpacingCentimetres = 1000,
                    viaductPercent = 30,
                    tunnelPercent = 15,
                    noiseBarrier = Map3DCorridorNoiseBarrier.CONCRETE_WALL,
                    barrierHeightCentimetres = 200,
                    riverSandbarPercent = 60,
                    bankStyle = Map3DCorridorBankStyle.RIPRAP,
                    hillReliefMetres = 300,
                    windbreakSpacingMetres = 0,
                ),
                Map3DCorridorBiomeProfile(
                    biome = Map3DCorridorBiome.TOKAIDO_NOBI_KANSAI_URBAN,
                    regions = listOf(Map3DCorridorRegion.JP_NAGOYA, Map3DCorridorRegion.JP_KANSAI),
                    calendar = Map3DCorridorCropCalendar.JAPAN_SINGLE_RICE,
                    cover = Map3DCorridorCoverMix(field = 30, orchard = 2, forest = 8, urban = 52, river = 8),
                    trees = Map3DCorridorTreeMix(conifer = 20, broadleaf = 60, bamboo = 20, teaRow = 0),
                    orchardCrop = Map3DCorridorOrchardCrop.FRUIT_TREES,
                    terracedFieldPercent = 0,
                    pierSpacingCentimetres = 1000,
                    viaductPercent = 45,
                    tunnelPercent = 5,
                    noiseBarrier = Map3DCorridorNoiseBarrier.TRANSPARENT_PANEL,
                    barrierHeightCentimetres = 200,
                    riverSandbarPercent = 25,
                    bankStyle = Map3DCorridorBankStyle.CONCRETE_REVETMENT,
                    hillReliefMetres = 20,
                    windbreakSpacingMetres = 0,
                ),
                Map3DCorridorBiomeProfile(
                    biome = Map3DCorridorBiome.SANYO_SETO_INLAND_TUNNEL,
                    regions = listOf(Map3DCorridorRegion.JP_KANSAI, Map3DCorridorRegion.JP_SANYO),
                    calendar = Map3DCorridorCropCalendar.JAPAN_SINGLE_RICE,
                    cover = Map3DCorridorCoverMix(field = 20, orchard = 20, forest = 45, urban = 10, river = 5),
                    trees = Map3DCorridorTreeMix(conifer = 40, broadleaf = 45, bamboo = 15, teaRow = 0),
                    orchardCrop = Map3DCorridorOrchardCrop.CITRUS,
                    terracedFieldPercent = 30,
                    pierSpacingCentimetres = 1000,
                    viaductPercent = 20,
                    tunnelPercent = 55,
                    noiseBarrier = Map3DCorridorNoiseBarrier.CONCRETE_WALL,
                    barrierHeightCentimetres = 200,
                    riverSandbarPercent = 20,
                    bankStyle = Map3DCorridorBankStyle.RIPRAP,
                    hillReliefMetres = 400,
                    windbreakSpacingMetres = 0,
                ),
                Map3DCorridorBiomeProfile(
                    biome = Map3DCorridorBiome.KYUSHU_VOLCANIC_VALLEY,
                    regions = listOf(Map3DCorridorRegion.FUKUOKA),
                    calendar = Map3DCorridorCropCalendar.JAPAN_SINGLE_RICE,
                    cover = Map3DCorridorCoverMix(field = 35, orchard = 10, forest = 40, urban = 10, river = 5),
                    trees = Map3DCorridorTreeMix(conifer = 45, broadleaf = 35, bamboo = 15, teaRow = 5),
                    orchardCrop = Map3DCorridorOrchardCrop.TEA,
                    terracedFieldPercent = 40,
                    pierSpacingCentimetres = 1000,
                    viaductPercent = 25,
                    tunnelPercent = 50,
                    noiseBarrier = Map3DCorridorNoiseBarrier.CONCRETE_WALL,
                    barrierHeightCentimetres = 200,
                    riverSandbarPercent = 30,
                    bankStyle = Map3DCorridorBankStyle.NATURAL_BANK,
                    hillReliefMetres = 900,
                    windbreakSpacingMetres = 0,
                ),
            ),
        )
    }
}
