package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.EVERGREEN_TEA
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.FLOODED_TRANSPLANT
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.FLOWER_BLOOM
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.GOLDEN_HARVEST
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.GROWING_GREEN
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.ORCHARD_CANOPY
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.STORED_WATER_FALLOW
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.TILLED_FALLOW

/*
 * Decision 2055: the Android copy of iOS's decision 1498
 * (Sources/GamePresentation/Map3DFarmlandShadingSpec.swift), value by value the
 * same: how a Fields of The World (FTW) parcel of Taiwan's farmland is shaded on
 * the 3D map. Its season by farming region and month, its fill and bund colours,
 * how much its flooded water shines, how it blends into the land cover under it,
 * how it dims after dark, and where it gives way to the railway, buildings and
 * landmarks.
 *
 * Colours are integer sRGB triples, soft, a little warm, low in saturation.
 * Nothing reads this yet, on iOS or here. Map3DFarmlandShadingEngineTest reads
 * the Swift file and holds every table and constant to it, so change the two
 * together.
 */

// Colour

/** An sRGB colour as three 0–255 integers; a channel out of range is clamped. */
internal class FarmlandSRGB(r: Int, g: Int, b: Int) {
    val r: Int = r.coerceIn(0, 255)
    val g: Int = g.coerceIn(0, 255)
    val b: Int = b.coerceIn(0, 255)

    /** The 3D map's own layout on iOS (`Map3DColor`): red, green, blue from the low byte up, then an opaque alpha. */
    val packed: UInt
        get() = r.toUInt() or (g.toUInt() shl 8) or (b.toUInt() shl 16) or (255u shl 24)

    /** Rec. 709 luma of the encoded channels, in permille (0..1000). */
    val lumaPermille: Int
        get() = (2126 * r + 7152 * g + 722 * b) / 2550

    /** The largest channel less the smallest: a cheap saturation measure. */
    val channelSpread: Int
        get() = maxOf(r, g, b) - minOf(r, g, b)

    /** Each channel times [permille] / 1000, rounded. */
    fun scaled(permille: Int): FarmlandSRGB {
        val p = permille.coerceIn(0, 1000)
        return FarmlandSRGB((r * p + 500) / 1000, (g * p + 500) / 1000, (b * p + 500) / 1000)
    }

    /** Each channel moved by [step], clamped. */
    fun nudged(step: Int): FarmlandSRGB {
        // No channel moves more than 255, and the held step cannot pass 32 bits.
        val held = step.coerceIn(-255, 255)
        return FarmlandSRGB(r + held, g + held, b + held)
    }

    override fun equals(other: Any?): Boolean = other is FarmlandSRGB && r == other.r && g == other.g && b == other.b

    override fun hashCode(): Int = packed.hashCode()

    override fun toString(): String = "FarmlandSRGB($r, $g, $b)"
}

// The parcel record

/**
 * One FTW parcel as the `fields/1` record decodes it: its colour seed (0..15, so
 * neighbouring fields differ), its confidence band (0..3), its crop hint (0..15)
 * and the month shown (1..12), with its area. Made by [of].
 */
@ConsistentCopyVisibility
internal data class FTWFieldParcel private constructor(
    val colorSeed: Int,
    val confidenceBand: Int,
    val cropHint: Int,
    val month: Int,
    val areaSquareMetres: Int,
) {
    val crop: TaiwanFarmlandCrop
        get() = TaiwanFarmlandCrop.fromCropHint(cropHint)

    companion object {
        /** The parcel, or `null` for any value out of range. */
        fun of(colorSeed: Int, confidenceBand: Int, cropHint: Int, month: Int, areaSquareMetres: Int): FTWFieldParcel? {
            val valid = colorSeed in Map3DFarmlandShadingSpec.COLOR_SEED_RANGE &&
                confidenceBand in Map3DFarmlandShadingSpec.CONFIDENCE_BAND_RANGE &&
                cropHint in Map3DFarmlandShadingSpec.CROP_HINT_RANGE &&
                month in Map3DFarmlandShadingSpec.MONTH_RANGE &&
                areaSquareMetres > 0
            return if (valid) FTWFieldParcel(colorSeed, confidenceBand, cropHint, month, areaSquareMetres) else null
        }
    }
}

// Regions, crops and seasons

/** Taiwan's three farming regions as the 3D map shades them. */
internal enum class TaiwanFarmlandZone(val rawValue: String) {
    /** Changhua, Yunlin, Chiayi and Tainan: the Chianan plain's two rice crops a year. */
    WESTERN_DOUBLE_CROP_PLAIN("westernDoubleCropPlain"),

    /** Yilan's Lanyang plain: one rice crop, then fields left flooded through the autumn and winter. */
    LANYANG_SINGLE_CROP_PLAIN("lanyangSingleCropPlain"),

    /** The Huatung valley's narrow terraces and the western foothills' tea gardens and orchards. */
    EAST_RIFT_AND_FOOTHILL_TERRACE("eastRiftAndFoothillTerrace");

    companion object {
        /**
         * The region a parcel at ([latitude], [longitude]), [elevationMetres] up, is
         * shaded as: the Lanyang plain's box first, then east of the Central Range,
         * then any foothill at or above
         * [Map3DFarmlandShadingSpec.FOOTHILL_ELEVATION_METRES]; the rest is the
         * western plain. A `NaN` passes no test, as in Swift.
         */
        fun classify(latitude: Double, longitude: Double, elevationMetres: Double): TaiwanFarmlandZone {
            val spec = Map3DFarmlandShadingSpec
            if (latitude in spec.LANYANG_LATITUDE && longitude in spec.LANYANG_LONGITUDE) return LANYANG_SINGLE_CROP_PLAIN
            if (longitude >= spec.EAST_RIFT_MINIMUM_LONGITUDE && latitude < spec.EAST_RIFT_MAXIMUM_LATITUDE) {
                return EAST_RIFT_AND_FOOTHILL_TERRACE
            }
            if (elevationMetres >= spec.FOOTHILL_ELEVATION_METRES) return EAST_RIFT_AND_FOOTHILL_TERRACE
            return WESTERN_DOUBLE_CROP_PLAIN
        }
    }
}

/** What a parcel grows. */
internal enum class TaiwanFarmlandCrop(val rawValue: String) {
    PADDY("paddy"),
    TEA("tea"),
    ORCHARD("orchard"),
    TERRACE("terrace");

    companion object {
        /** From FTW's crop hint: 1 tea, 2 orchard, 3 terrace; 0 and every other hint the region's rice. */
        fun fromCropHint(cropHint: Int): TaiwanFarmlandCrop = when (cropHint) {
            1 -> TEA
            2 -> ORCHARD
            3 -> TERRACE
            else -> PADDY
        }
    }
}

/** What a field looks like in a month. */
internal enum class TaiwanFarmlandSeasonStage(val rawValue: String) {
    /** 插秧水鏡: flooded for transplanting, the sky in it. */
    FLOODED_TRANSPLANT("floodedTransplant"),

    /** 稻浪: the rice growing, green. */
    GROWING_GREEN("growingGreen"),

    /** 金黃稻穗: ripe, harvested this month. */
    GOLDEN_HARVEST("goldenHarvest"),

    /** 冬休犁田: ploughed and left dry. */
    TILLED_FALLOW("tilledFallow"),

    /** 綠肥花海: rapeseed or cosmos sown as green manure, in flower. */
    FLOWER_BLOOM("flowerBloom"),

    /** 蘭陽冬休蓄水: left flooded after the one crop. */
    STORED_WATER_FALLOW("storedWaterFallow"),

    /** 茶園: evergreen rows. */
    EVERGREEN_TEA("evergreenTea"),

    /** 果園: an orchard's canopy. */
    ORCHARD_CANOPY("orchardCanopy");

    /** The stages whose water shows. */
    val isWaterMirror: Boolean
        get() = this == FLOODED_TRANSPLANT || this == STORED_WATER_FALLOW
}

/** The light the map is drawn in. */
internal enum class FarmlandLighting(
    val rawValue: String,
    /**
     * How bright a field's colours are drawn, in permille of the day's. The night's
     * stays at or under [Map3DFarmlandShadingSpec.NIGHT_LUMINANCE_CEILING_PERMILLE],
     * so the fields stay quiet beside the stations' lights.
     */
    val luminancePermille: Int,
    /** How much of the water's shine is left, in permille. */
    val specularPermille: Int,
) {
    DAY("day", 1000, 1000),
    OVERCAST_RAIN("overcastRain", 760, 450),
    DUSK("dusk", 560, 900),
    NIGHT("night", 160, 250),
}

/** The land cover under a parcel: iOS's `LandCoverGrid.Cover`, which Android does not have yet. */
internal enum class FarmlandGroundCover(val rawValue: Int) {
    UNKNOWN(0),
    FOREST(1),
    SHRUBLAND(2),
    GRASSLAND(3),
    CROPLAND(4),
    BUILT_UP(5),
    BARE(6),
    WATER(7),
    WETLAND(8),
}

// The contract

internal object Map3DFarmlandShadingSpec {
    const val SPEC_ID = "TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC"
    const val DECISION = 1498

    /** The credit FTW's CC BY 4.0 licence asks for, word for word. */
    const val REQUIRED_ATTRIBUTION =
        "Fields of The World, second edition (CC BY 4.0) Contains modified Copernicus Sentinel data (2025), Taylor Geospatial mosaics"

    /** The credit shown wherever the fields are drawn. */
    const val ATTRIBUTION = REQUIRED_ATTRIBUTION

    /**
     * Whether [text] carries the whole of [REQUIRED_ATTRIBUTION]. Swift compares
     * whole characters, so there an accent put on the last letter makes it another
     * one; looking for a mark after it says the same here, but for a few rare
     * scripts' (decision 2055 §2).
     */
    fun attributionIsComplete(text: String): Boolean =
        Regex(Regex.escape(REQUIRED_ATTRIBUTION) + "(?![\\p{M}\\u200C\\u200D])").containsMatchIn(text)

    // The `fields/1` record's ranges.
    val COLOR_SEED_RANGE = 0..15
    val CONFIDENCE_BAND_RANGE = 0..3
    val CROP_HINT_RANGE = 0..15
    val MONTH_RANGE = 1..12

    // Where each region lies (TaiwanFarmlandZone.classify).
    val LANYANG_LATITUDE = 24.55..24.95
    val LANYANG_LONGITUDE = 121.55..121.95
    const val EAST_RIFT_MINIMUM_LONGITUDE = 121.15
    const val EAST_RIFT_MAXIMUM_LATITUDE = 24.35
    const val FOOTHILL_ELEVATION_METRES = 100.0

    // Season calendars, January first

    /**
     * The Chianan plain: first crop flooded February–March, green April–May, cut in
     * June; second crop flooded July–August, green September–October, cut in
     * November; ploughed December–January, some of it in flower
     * ([WESTERN_WINTER_FLOWER_SEED_MODULUS]).
     */
    val WESTERN_PADDY_CALENDAR: List<TaiwanFarmlandSeasonStage> = listOf(
        TILLED_FALLOW, FLOODED_TRANSPLANT, FLOODED_TRANSPLANT, GROWING_GREEN,
        GROWING_GREEN, GOLDEN_HARVEST, FLOODED_TRANSPLANT, FLOODED_TRANSPLANT,
        GROWING_GREEN, GROWING_GREEN, GOLDEN_HARVEST, TILLED_FALLOW,
    )

    /**
     * The Lanyang plain: flooded February–March, green April–June, cut in July,
     * then left flooded August–January.
     */
    val LANYANG_PADDY_CALENDAR: List<TaiwanFarmlandSeasonStage> = listOf(
        STORED_WATER_FALLOW, FLOODED_TRANSPLANT, FLOODED_TRANSPLANT, GROWING_GREEN,
        GROWING_GREEN, GROWING_GREEN, GOLDEN_HARVEST, STORED_WATER_FALLOW,
        STORED_WATER_FALLOW, STORED_WATER_FALLOW, STORED_WATER_FALLOW, STORED_WATER_FALLOW,
    )

    /**
     * The Huatung valley's terraces: rapeseed and cosmos in flower in January,
     * flooded February–March, green April–May, cut in June; flooded again in July,
     * green August–September, cut in October; ploughed and sown with green manure
     * November–December.
     */
    val EAST_TERRACE_CALENDAR: List<TaiwanFarmlandSeasonStage> = listOf(
        FLOWER_BLOOM, FLOODED_TRANSPLANT, FLOODED_TRANSPLANT, GROWING_GREEN,
        GROWING_GREEN, GOLDEN_HARVEST, FLOODED_TRANSPLANT, GROWING_GREEN,
        GROWING_GREEN, GOLDEN_HARVEST, TILLED_FALLOW, TILLED_FALLOW,
    )

    /** On the western plain one ploughed field in this many (its colour seed a multiple of it) is in flower instead. */
    const val WESTERN_WINTER_FLOWER_SEED_MODULUS = 4

    // Palettes: four seasons by four tones, then the crop slots. The names in
    // brackets are iOS's `Map3DPalette` slots each set sits beside.

    /** Paler and greyer than `water`: the sky in a flooded field. Also the Lanyang plain's winter water. */
    val FLOODED_TONES: List<FarmlandSRGB> = listOf(
        FarmlandSRGB(176, 212, 220), FarmlandSRGB(166, 204, 214),
        FarmlandSRGB(186, 218, 222), FarmlandSRGB(170, 210, 208),
    )

    /** A little livelier than `park`: young rice. */
    val GROWING_TONES: List<FarmlandSRGB> = listOf(
        FarmlandSRGB(190, 216, 160), FarmlandSRGB(180, 208, 150),
        FarmlandSRGB(198, 222, 170), FarmlandSRGB(186, 204, 152),
    )

    /** Warmer than `plaza`: ripe rice. */
    val GOLDEN_TONES: List<FarmlandSRGB> = listOf(
        FarmlandSRGB(226, 206, 140), FarmlandSRGB(232, 214, 154),
        FarmlandSRGB(218, 196, 132), FarmlandSRGB(228, 204, 150),
    )

    /** Browner than `paved`: ploughed soil. */
    val TILLED_TONES: List<FarmlandSRGB> = listOf(
        FarmlandSRGB(204, 186, 160), FarmlandSRGB(194, 176, 150),
        FarmlandSRGB(212, 196, 170), FarmlandSRGB(200, 186, 152),
    )

    /** Deeper than `park`: tea rows. */
    val TEA_TONES: List<FarmlandSRGB> = listOf(
        FarmlandSRGB(150, 186, 130), FarmlandSRGB(140, 178, 124),
        FarmlandSRGB(158, 192, 140), FarmlandSRGB(146, 184, 132),
    )

    /** Between `park` and the woods: an orchard. */
    val ORCHARD_TONES: List<FarmlandSRGB> = listOf(
        FarmlandSRGB(170, 196, 140), FarmlandSRGB(162, 188, 132),
        FarmlandSRGB(178, 202, 150), FarmlandSRGB(160, 192, 140),
    )

    /** Rapeseed yellow and cosmos pink, softened. */
    val FLOWER_TONES: List<FarmlandSRGB> = listOf(
        FarmlandSRGB(236, 220, 128), FarmlandSRGB(240, 228, 142),
        FarmlandSRGB(232, 198, 204), FarmlandSRGB(226, 206, 212),
    )

    /** A stage's four tones; the colour seed picks one and its own step. */
    fun tones(stage: TaiwanFarmlandSeasonStage): List<FarmlandSRGB> = when (stage) {
        FLOODED_TRANSPLANT, STORED_WATER_FALLOW -> FLOODED_TONES
        GROWING_GREEN -> GROWING_TONES
        GOLDEN_HARVEST -> GOLDEN_TONES
        TILLED_FALLOW -> TILLED_TONES
        FLOWER_BLOOM -> FLOWER_TONES
        EVERGREEN_TEA -> TEA_TONES
        ORCHARD_CANOPY -> ORCHARD_TONES
    }

    /** The four steps the colour seed's upper two bits move a tone by, so all sixteen seeds of a stage differ. */
    val SEED_STEPS: List<Int> = listOf(-3, -1, 1, 3)

    /** The bund's soil, darker than the field it rings. */
    fun bundSoil(stage: TaiwanFarmlandSeasonStage): FarmlandSRGB = when (stage) {
        FLOODED_TRANSPLANT, STORED_WATER_FALLOW -> FarmlandSRGB(168, 152, 124)
        GROWING_GREEN -> FarmlandSRGB(166, 158, 124)
        GOLDEN_HARVEST -> FarmlandSRGB(172, 150, 112)
        TILLED_FALLOW -> FarmlandSRGB(156, 136, 108)
        FLOWER_BLOOM -> FarmlandSRGB(170, 154, 120)
        EVERGREEN_TEA -> FarmlandSRGB(128, 114, 92)
        ORCHARD_CANOPY -> FarmlandSRGB(166, 150, 118)
    }

    // Water shine (permille)

    /** A stage's shine: [base] plus [step] for each of the seed's tone. */
    data class Specular(val base: Int, val step: Int) {
        val range: IntRange
            get() = base..(base + 3 * step)
    }

    fun specular(stage: TaiwanFarmlandSeasonStage): Specular = when (stage) {
        FLOODED_TRANSPLANT -> Specular(base = 640, step = 40)
        STORED_WATER_FALLOW -> Specular(base = 580, step = 30)
        GROWING_GREEN -> Specular(base = 240, step = 30)
        GOLDEN_HARVEST -> Specular(base = 60, step = 15)
        TILLED_FALLOW -> Specular(base = 40, step = 10)
        FLOWER_BLOOM -> Specular(base = 60, step = 10)
        EVERGREEN_TEA -> Specular(base = 60, step = 10)
        ORCHARD_CANOPY -> Specular(base = 80, step = 10)
    }

    /** Where the water stages' shine lies. */
    val WATER_MIRROR_SPECULAR = 550..780

    /** Where the ripe and ploughed stages' shine lies. */
    val DRY_SPECULAR = 40..120

    // Bunds, blending and night

    val BUND_WIDTH_RANGE = 120..180

    /** Consolidated western plots, Lanyang's, the east's terraces. */
    fun bundBaseCentimetres(zone: TaiwanFarmlandZone): Int = when (zone) {
        TaiwanFarmlandZone.WESTERN_DOUBLE_CROP_PLAIN -> 140
        TaiwanFarmlandZone.LANYANG_SINGLE_CROP_PLAIN -> 130
        TaiwanFarmlandZone.EAST_RIFT_AND_FOOTHILL_TERRACE -> 150
    }

    fun bundCropCentimetres(crop: TaiwanFarmlandCrop): Int = when (crop) {
        TaiwanFarmlandCrop.PADDY -> 0
        TaiwanFarmlandCrop.TEA, TaiwanFarmlandCrop.ORCHARD -> 10
        TaiwanFarmlandCrop.TERRACE -> 20
    }

    /** Smaller than this, the bund is 10 cm narrower. */
    const val SMALL_PARCEL_SQUARE_METRES = 1_500

    /** From this up, 10 cm wider; from [LARGE_PARCEL_SQUARE_METRES] 20. */
    const val MEDIUM_PARCEL_SQUARE_METRES = 6_000
    const val LARGE_PARCEL_SQUARE_METRES = 20_000

    /**
     * How opaque a parcel is over the land cover's ground, by confidence band: a
     * doubtful field blends into ESA WorldCover's, a sure one is drawn whole.
     */
    val ALPHA_PERMILLE_BY_BAND: List<Int> = listOf(550, 700, 850, 1000)

    const val NIGHT_LUMINANCE_CEILING_PERMILLE = 180

    /** A spring flush brightens the tea a step, the winter darkens it. */
    fun teaMonthStep(month: Int): Int = when (month) {
        in 3..5 -> 4
        12, 1, 2 -> -4
        else -> 0
    }
}

// Giving way

/** Where fields give way: the railway's land, buildings, landmarks and the chunk's triangle budget. */
internal object FarmlandExclusionRules {
    /** The railway's land beside a field. */
    enum class RightOfWay(
        val rawValue: String,
        /**
         * How far from the line's centre, each side, no field is drawn: clear of a
         * viaduct's piers, and of a ground line's or an embankment's ballast and slopes.
         */
        val clearanceMetres: Double,
    ) {
        ELEVATED_VIADUCT("elevatedViaduct", 6.0),
        GROUND_LINE("groundLine", 8.0),
        EMBANKMENT("embankment", 8.0),
    }

    /** What stands on a parcel's ground. */
    enum class Footprint(val rawValue: String) {
        OPEN("open"),
        REPLACED_PLOT("replacedPlot"),
        UNDER_LANDMARK("underLandmark");

        /**
         * Only open ground draws its field: under a replaced plot or a landmark the
         * field is cut away, never through a floor.
         */
        val drawsParcel: Boolean
            get() = this == OPEN
    }

    /** The order things are drawn in, bottom first, each lifted a little above the one below. */
    enum class Layer(val rawValue: Int, val liftCentimetres: Int) {
        LAND_COVER_GROUND(0, 0),
        FARMLAND_FILL(1, 2),
        FARMLAND_BUND(2, 4),
        RAILWAY_RIGHT_OF_WAY(3, 6),
        BUILDING_FOOTPRINT(4, 8),
        LANDMARK(5, 10),
    }

    /** A parcel's outline at most this many points in one z16 tile. */
    const val MAX_VERTICES_PER_PARCEL = 64
    const val CHUNK_SIDE_METRES = 512

    /** The fields' triangles in one 512 m chunk. */
    const val MAX_TRIANGLES_PER_CHUNK = 8_192

    /** A parcel's triangles: its fill's fan (n − 2) and its bund's ring (2n). `Long`: three times an `Int`. */
    fun triangles(vertexCount: Int): Long {
        val n = vertexCount.toLong()
        return if (n < 3) 0 else (n - 2) + 2 * n
    }

    /**
     * Whether a parcel is drawn over the land cover's [cover]: not over forest (its
     * trees stand there), built-up land (the city's lots) or water.
     */
    fun drawsOver(cover: FarmlandGroundCover): Boolean = when (cover) {
        FarmlandGroundCover.FOREST, FarmlandGroundCover.BUILT_UP, FarmlandGroundCover.WATER -> false
        FarmlandGroundCover.UNKNOWN, FarmlandGroundCover.SHRUBLAND, FarmlandGroundCover.GRASSLAND,
        FarmlandGroundCover.CROPLAND, FarmlandGroundCover.BARE, FarmlandGroundCover.WETLAND,
        -> true
    }
}
