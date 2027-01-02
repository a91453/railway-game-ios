package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFarGroundEngine.GroundKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLightEngine.NorthernGroundSeason

/**
 * Decision 2582 (H3 + H2 + H10): 1:1 Kotlin pure-rule port of iOS
 * `Sources/GamePresentation/Map3DFieldSeason.swift` and the seasonal northern
 * ground palette in `Sources/GamePresentation/Map3DNorthernMap.swift`.
 *
 * Pure value & integer rules (no Android, Compose, or Filament imports; zero
 * `!!`; deterministic `StrictMath` and 32-bit `map3DRandom` matching Swift 6.4).
 * Change Swift first: `Map3DFieldSeasonEngineTest` reads both Swift sources and
 * checks constant, calendar, palette, and golden-table parity.
 */
internal object Map3DFieldSeasonEngine {
    /** Regions with 12-month seasonal farmland recolouring; Hong Kong and Rovaniemi return `null`. */
    enum class Region(val raw: String) {
        TAIWAN("taiwan"),
        KYUSHU("kyushu"),
        KANSAI("kansai"),
    }

    /** Taiwan's four agricultural phenology sub-zones. */
    enum class TaiwanSubZone(val raw: String) {
        NORTH("north"),
        LANYANG("lanyang"),
        CENTRAL_SOUTH("centralSouth"),
        EAST_RIFT("eastRift");

        companion object {
            const val NORTH_MIN_LATITUDE = 24.55
            const val EAST_RIFT_MAX_LATITUDE = 24.55
            const val EAST_RIFT_MIN_LONGITUDE = 121.10

            fun classify(latitude: Double, longitude: Double): TaiwanSubZone {
                if (latitude in Map3DFarmlandShadingSpec.LANYANG_LATITUDE &&
                    longitude in Map3DFarmlandShadingSpec.LANYANG_LONGITUDE
                ) {
                    return LANYANG
                }
                if (latitude < EAST_RIFT_MAX_LATITUDE && longitude >= EAST_RIFT_MIN_LONGITUDE) {
                    return EAST_RIFT
                }
                if (latitude >= NORTH_MIN_LATITUDE) {
                    return NORTH
                }
                return CENTRAL_SOUTH
            }
        }
    }

    /** Half-month slot (`0..23`): days 1–14 are first half, days 15–31 second half. */
    data class HalfMonth(val month: Int, val secondHalf: Boolean) {
        val index: Int get() = (month - 1) * 2 + if (secondHalf) 1 else 0

        companion object {
            fun of(month: Int, secondHalf: Boolean): HalfMonth =
                HalfMonth(month.coerceIn(1, 12), secondHalf)

            fun ofDay(month: Int, dayOfMonth: Int): HalfMonth {
                val clampedDay = dayOfMonth.coerceIn(1, 31)
                return of(month, clampedDay >= 15)
            }

            fun ofGameSecond(second: Long): HalfMonth {
                val date = DisplayTextEngine.gameTimeDate(GameTime(second))
                return ofDay(date.month, date.dayOfMonth)
            }
        }
    }

    /** Active seasonal farmland signature mirroring `Map3DFieldSeason.Signature`. */
    sealed class Signature {
        data class Taiwan(
            val north: TaiwanFarmlandSeasonStage,
            val lanyang: TaiwanFarmlandSeasonStage,
            val centralSouth: TaiwanFarmlandSeasonStage,
            val eastRift: TaiwanFarmlandSeasonStage,
        ) : Signature()

        data class Kyushu(val stage: TaiwanFarmlandSeasonStage) : Signature()

        data class Kansai(val stage: TaiwanFarmlandSeasonStage) : Signature()
    }

    const val STAGE_WEIGHT = 55
    const val BASE_WEIGHT = 45
    const val HASH_SALT = 2_582

    /** Longitude boundary dividing Kyushu/Yamaguchi and Kansai (`RailDiscoveryRegion.japanEastOfKyushu`). */
    const val JAPAN_EAST_OF_KYUSHU = 133.75

    /** `#E8E3A4` packed in ABGR (`Map3DColor.rgb` layout). */
    val TAIWAN_WINTER_FLOWER_COLOR: UInt = blended(Map3DFarmlandShadingSpec.FLOWER_TONES[0]).packed

    /** Farmland region for WGS-84 anchor in 1e-7 degrees; `null` for Hong Kong, Rovaniemi, or northern maps. */
    fun region(latitudeE7: Long, longitudeE7: Long): Region? {
        val streets = Map3DStreetLightEngine.region(latitudeE7, longitudeE7)
        val snow = latitudeE7 >= Map3DStreetLightEngine.SNOW_LATITUDE
        return when (streets) {
            StreetRegion.TAIWAN -> if (snow) null else Region.TAIWAN
            StreetRegion.JAPAN -> if (longitudeE7 / 1e7 < JAPAN_EAST_OF_KYUSHU) Region.KYUSHU else Region.KANSAI
            StreetRegion.HONG_KONG, StreetRegion.FINLAND -> null
        }
    }

    fun signature(region: Region, halfMonth: HalfMonth): Signature = when (region) {
        Region.TAIWAN -> Signature.Taiwan(
            north = taiwanStage(TaiwanSubZone.NORTH, halfMonth),
            lanyang = taiwanStage(TaiwanSubZone.LANYANG, halfMonth),
            centralSouth = taiwanStage(TaiwanSubZone.CENTRAL_SOUTH, halfMonth),
            eastRift = taiwanStage(TaiwanSubZone.EAST_RIFT, halfMonth),
        )
        Region.KYUSHU -> Signature.Kyushu(kyushuStage(halfMonth))
        Region.KANSAI -> Signature.Kansai(kansaiStage(halfMonth))
    }

    /** Mirrors `Map3DWeeklyRebuild.keepsFields(from:to:)`. */
    fun keepsFields(before: Signature?, after: Signature?): Boolean = before == after

    // region Half-month regional calendars (24 slots: 1上, 1下, ..., 12上, 12下)

    private val FALLOW = TaiwanFarmlandSeasonStage.TILLED_FALLOW
    private val FLOODED = TaiwanFarmlandSeasonStage.FLOODED_TRANSPLANT
    private val GROWING = TaiwanFarmlandSeasonStage.GROWING_GREEN
    private val GOLDEN = TaiwanFarmlandSeasonStage.GOLDEN_HARVEST
    private val STORED = TaiwanFarmlandSeasonStage.STORED_WATER_FALLOW
    private val FLOWER = TaiwanFarmlandSeasonStage.FLOWER_BLOOM

    val taiwanNorthCalendar: List<TaiwanFarmlandSeasonStage> = listOf(
        FALLOW, FALLOW, FALLOW, FLOODED, FLOODED, FLOODED, GROWING, GROWING,
        GROWING, GROWING, GOLDEN, GOLDEN, GOLDEN, FALLOW, FLOODED, FLOODED,
        GROWING, GROWING, GROWING, GROWING, GOLDEN, GOLDEN, FALLOW, FALLOW,
    )

    val taiwanLanyangCalendar: List<TaiwanFarmlandSeasonStage> = listOf(
        STORED, STORED, FLOODED, FLOODED, FLOODED, FLOODED, GROWING, GROWING,
        GROWING, GROWING, GROWING, GOLDEN, GOLDEN, GOLDEN, STORED, STORED,
        STORED, STORED, STORED, STORED, STORED, STORED, STORED, STORED,
    )

    val taiwanCentralSouthCalendar: List<TaiwanFarmlandSeasonStage> = listOf(
        FALLOW, FALLOW, FLOODED, FLOODED, FLOODED, GROWING, GROWING, GROWING,
        GROWING, GROWING, GOLDEN, GOLDEN, FALLOW, FLOODED, FLOODED, FLOODED,
        GROWING, GROWING, GROWING, GROWING, GOLDEN, GOLDEN, FALLOW, FALLOW,
    )

    val taiwanEastRiftCalendar: List<TaiwanFarmlandSeasonStage> = listOf(
        FALLOW, FALLOW, FLOODED, FLOODED, FLOODED, FLOODED, GROWING, GROWING,
        GROWING, GROWING, GOLDEN, GOLDEN, FALLOW, FLOODED, FLOODED, FLOODED,
        GROWING, GROWING, GROWING, GOLDEN, GOLDEN, FALLOW, FALLOW, FALLOW,
    )

    val kyushuCalendar: List<TaiwanFarmlandSeasonStage> = listOf(
        FALLOW, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW,
        FALLOW, FALLOW, FALLOW, FLOODED, GROWING, GROWING, GROWING, GROWING,
        GROWING, GROWING, GOLDEN, GOLDEN, FALLOW, FALLOW, FALLOW, FALLOW,
    )

    val kansaiCalendar: List<TaiwanFarmlandSeasonStage> = listOf(
        FALLOW, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW,
        FALLOW, FLOODED, GROWING, GROWING, GROWING, GROWING, GROWING, GROWING,
        GOLDEN, GOLDEN, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW, FALLOW,
    )

    fun taiwanStage(subZone: TaiwanSubZone, halfMonth: HalfMonth): TaiwanFarmlandSeasonStage = when (subZone) {
        TaiwanSubZone.NORTH -> taiwanNorthCalendar[halfMonth.index]
        TaiwanSubZone.LANYANG -> taiwanLanyangCalendar[halfMonth.index]
        TaiwanSubZone.CENTRAL_SOUTH -> taiwanCentralSouthCalendar[halfMonth.index]
        TaiwanSubZone.EAST_RIFT -> taiwanEastRiftCalendar[halfMonth.index]
    }

    fun kyushuStage(halfMonth: HalfMonth): TaiwanFarmlandSeasonStage = kyushuCalendar[halfMonth.index]

    fun kansaiStage(halfMonth: HalfMonth): TaiwanFarmlandSeasonStage = kansaiCalendar[halfMonth.index]

    fun stage(
        region: Region,
        halfMonth: HalfMonth,
        taiwanSubZone: TaiwanSubZone = TaiwanSubZone.CENTRAL_SOUTH,
        toneIndex: Int,
    ): TaiwanFarmlandSeasonStage {
        val base = when (region) {
            Region.TAIWAN -> taiwanStage(taiwanSubZone, halfMonth)
            Region.KYUSHU -> kyushuStage(halfMonth)
            Region.KANSAI -> kansaiStage(halfMonth)
        }
        if (region == Region.TAIWAN && base == FALLOW && (halfMonth.month == 12 || halfMonth.month <= 2) && (toneIndex and 3) == 0) {
            return FLOWER
        }
        return base
    }

    // endregion

    // region 55:45 blend, 64 m grid hash, and groundMixes decomposition

    fun blended(tone: FarmlandSRGB): FarmlandSRGB {
        val farm = Map3DRealGroundEngine.COLOR_FARM
        val baseR = (farm and 0xFFu).toInt()
        val baseG = ((farm shr 8) and 0xFFu).toInt()
        val baseB = ((farm shr 16) and 0xFFu).toInt()
        return FarmlandSRGB(
            (tone.r * STAGE_WEIGHT + baseR * BASE_WEIGHT + 50) / 100,
            (tone.g * STAGE_WEIGHT + baseG * BASE_WEIGHT + 50) / 100,
            (tone.b * STAGE_WEIGHT + baseB * BASE_WEIGHT + 50) / 100,
        )
    }

    fun cellCoordinate(sceneMetres: Float, origin: Double): Int {
        if (!sceneMetres.isFinite() || !origin.isFinite()) return 0
        val worldUnits = origin + sceneMetres.toDouble() * Map3DRealGroundEngine.METRE
        if (!worldUnits.isFinite()) return 0
        val floored = StrictMath.floor(worldUnits / Map3DRealGroundEngine.CELL_LENGTH)
        return floored.coerceIn(Int.MIN_VALUE.toDouble(), Int.MAX_VALUE.toDouble()).toInt()
    }

    fun toneIndex(cellColumn: Int, cellRow: Int): Int {
        val draw = Map3DRealGroundEngine.map3DRandom(cellColumn, cellRow, HASH_SALT)
        return (draw * 4f).toInt().coerceIn(0, 3)
    }

    fun cellColor(
        region: Region,
        halfMonth: HalfMonth,
        taiwanSubZone: TaiwanSubZone = TaiwanSubZone.CENTRAL_SOUTH,
        cellColumn: Int,
        cellRow: Int,
    ): FarmlandSRGB {
        val tone = toneIndex(cellColumn, cellRow)
        val effective = stage(region, halfMonth, taiwanSubZone, tone)
        return blended(Map3DFarmlandShadingSpec.tones(effective)[tone])
    }

    internal data class FieldMix(val fieldCount: UInt, val otherR: UInt, val otherG: UInt, val otherB: UInt) {
        fun recoloured(target: FarmlandSRGB, preservingAlphaOf: UInt): UInt {
            val r = (otherR + fieldCount * target.r.toUInt() + 2u) / 4u
            val g = (otherG + fieldCount * target.g.toUInt() + 2u) / 4u
            val b = (otherB + fieldCount * target.b.toUInt() + 2u) / 4u
            return r or (g shl 8) or (b shl 16) or (preservingAlphaOf and 0xFF00_0000u)
        }
    }

    internal val fieldMixes: Map<UInt, FieldMix> = buildMap {
        val kinds = listOf(GroundKind.PLAIN, GroundKind.YARD, GroundKind.PAVED, GroundKind.FOREST, GroundKind.FIELD, GroundKind.MARSH)
        for (a in kinds) for (b in kinds) for (c in kinds) for (d in kinds) {
            val quad = listOf(a, b, c, d)
            var fieldCount = 0u
            var otherR = 0u
            var otherG = 0u
            var otherB = 0u
            for (kind in quad) {
                if (kind == GroundKind.FIELD) {
                    fieldCount += 1u
                } else {
                    val col = kind.colour
                    otherR += col and 0xFFu
                    otherG += (col shr 8) and 0xFFu
                    otherB += (col shr 16) and 0xFFu
                }
            }
            if (fieldCount == 0u) continue
            val key = Map3DFarGroundEngine.mixed(quad)
            if (!containsKey(key)) {
                put(key, FieldMix(fieldCount, otherR, otherG, otherB))
            }
        }
    }

    /** Restyles one vertex colour for a farmland cell; non-farmland colours stay identical. */
    fun restyleColor(
        originalColor: UInt,
        region: Region?,
        halfMonth: HalfMonth,
        taiwanSubZone: TaiwanSubZone = TaiwanSubZone.CENTRAL_SOUTH,
        cellColumn: Int,
        cellRow: Int,
    ): UInt {
        if (region == null) return originalColor
        val mix = fieldMixes[originalColor or 0xFF00_0000u] ?: return originalColor
        val target = cellColor(region, halfMonth, taiwanSubZone, cellColumn, cellRow)
        return mix.recoloured(target, originalColor)
    }

    // endregion

    // region Rovaniemi northern seasonal ground palettes (1:1 with Map3DNorthernMap.swift)

    private fun rgb(hex: UInt): UInt = Map3DRealGroundEngine.rgb(hex)

    val NORDIC_SUMMER_GROUND: UInt = rgb(0xDDE9D4u)
    val NORDIC_SUMMER_GRASS: UInt = rgb(0xCFE4BEu)
    val NORDIC_SUMMER_PARK: UInt = rgb(0xBDD9B0u)
    val NORDIC_SUMMER_YARD: UInt = rgb(0xD4E6C5u)
    val NORDIC_SUMMER_FOREST_FLOOR: UInt = rgb(0xC4DEC9u)
    val NORDIC_SUMMER_WOOD: UInt = rgb(0xA9D2BEu)
    val NORDIC_SUMMER_WETLAND: UInt = rgb(0xC6DDD6u)

    val NORDIC_RUSKA_GROUND: UInt = rgb(0xE5D7B8u)
    val NORDIC_RUSKA_GRASS: UInt = rgb(0xDFC699u)
    val NORDIC_RUSKA_PARK: UInt = rgb(0xD4B28Eu)
    val NORDIC_RUSKA_YARD: UInt = rgb(0xE2D1AEu)
    val NORDIC_RUSKA_FOREST_FLOOR: UInt = rgb(0xCFC7A6u)
    val NORDIC_RUSKA_WOOD: UInt = rgb(0xBEB998u)
    val NORDIC_RUSKA_WETLAND: UInt = rgb(0xC9C2B0u)
    val NORDIC_RUSKA_EMBANKMENT: UInt = rgb(0xB6A278u)
    val NORDIC_RUSKA_BIRCH: UInt = rgb(0xD9A53Cu)
    val NORDIC_RUSKA_BERRY: UInt = rgb(0xC8643Cu)

    val SNOW_FIELD: UInt = Map3DRealGroundEngine.COLOR_SIDEWALK
    val SNOW_WOOD: UInt = rgb(0xD1E6E0u)
    val SNOW_ICE: UInt = Map3DRealGroundEngine.COLOR_WETLAND
    private val EMBANKMENT: UInt = rgb(0x9DB07Eu)

    private fun makeNorthernGroundMap(
        plain: UInt,
        yard: UInt,
        forest: UInt,
        fieldGrass: UInt,
        park: UInt,
        wood: UInt,
        wetland: UInt,
        embankment: UInt? = null,
    ): Map<UInt, UInt> = buildMap {
        fun mapped(kind: GroundKind): UInt = when (kind) {
            GroundKind.PLAIN -> plain
            GroundKind.YARD -> yard
            GroundKind.PAVED, GroundKind.BARE_GROUND -> GroundKind.PAVED.colour
            GroundKind.FOREST -> forest
            GroundKind.FIELD, GroundKind.MEADOW -> fieldGrass
            GroundKind.MARSH -> wetland
        }
        fun mix4(a: UInt, b: UInt, c: UInt, d: UInt): UInt {
            val r = ((a and 0xFFu) + (b and 0xFFu) + (c and 0xFFu) + (d and 0xFFu) + 2u) / 4u
            val g = (((a shr 8) and 0xFFu) + ((b shr 8) and 0xFFu) + ((c shr 8) and 0xFFu) + ((d shr 8) and 0xFFu) + 2u) / 4u
            val bl = (((a shr 16) and 0xFFu) + ((b shr 16) and 0xFFu) + ((c shr 16) and 0xFFu) + ((d shr 16) and 0xFFu) + 2u) / 4u
            return r or (g shl 8) or (bl shl 16) or 0xFF00_0000u
        }
        put(GroundKind.PLAIN.colour, plain)
        put(GroundKind.YARD.colour, yard)
        put(GroundKind.FOREST.colour, forest)
        put(Map3DRealGroundEngine.COLOR_FARM, fieldGrass)
        put(Map3DRealGroundEngine.COLOR_GRASS, fieldGrass)
        put(Map3DRealGroundEngine.COLOR_PARK, park)
        put(Map3DRealGroundEngine.COLOR_WOOD, wood)
        put(Map3DRealGroundEngine.COLOR_WETLAND, wetland)
        if (embankment != null) put(EMBANKMENT, embankment)
        val all = GroundKind.entries
        for (a in all) for (b in all) for (c in all) for (d in all) {
            val from = Map3DFarGroundEngine.mixed(listOf(a, b, c, d))
            val to = mix4(mapped(a), mapped(b), mapped(c), mapped(d))
            if (from != to && !containsKey(from)) put(from, to)
        }
    }

    val northernSnowColours: Map<UInt, UInt> = buildMap {
        put(Map3DRealGroundEngine.COLOR_FARM, SNOW_FIELD)
        put(Map3DRealGroundEngine.COLOR_GRASS, SNOW_FIELD)
        put(Map3DRealGroundEngine.COLOR_PARK, SNOW_FIELD)
        put(Map3DRealGroundEngine.COLOR_SAND, GroundKind.PLAIN.colour)
        put(Map3DRealGroundEngine.COLOR_WOOD, SNOW_WOOD)
        put(EMBANKMENT, GroundKind.PAVED.colour)
        val all = GroundKind.entries
        fun snowed(kind: GroundKind) = if (kind == GroundKind.YARD) GroundKind.PLAIN else kind
        for (a in all) for (b in all) for (c in all) for (d in all) {
            val from = Map3DFarGroundEngine.mixed(listOf(a, b, c, d))
            val to = Map3DFarGroundEngine.mixed(listOf(a, b, c, d).map(::snowed))
            if (from != to && !containsKey(from)) put(from, to)
        }
    }

    val northernSummerColours: Map<UInt, UInt> = makeNorthernGroundMap(
        plain = NORDIC_SUMMER_GROUND,
        yard = NORDIC_SUMMER_YARD,
        forest = NORDIC_SUMMER_FOREST_FLOOR,
        fieldGrass = NORDIC_SUMMER_GRASS,
        park = NORDIC_SUMMER_PARK,
        wood = NORDIC_SUMMER_WOOD,
        wetland = NORDIC_SUMMER_WETLAND,
    )

    val northernRuskaColours: Map<UInt, UInt> = makeNorthernGroundMap(
        plain = NORDIC_RUSKA_GROUND,
        yard = NORDIC_RUSKA_YARD,
        forest = NORDIC_RUSKA_FOREST_FLOOR,
        fieldGrass = NORDIC_RUSKA_GRASS,
        park = NORDIC_RUSKA_PARK,
        wood = NORDIC_RUSKA_WOOD,
        wetland = NORDIC_RUSKA_WETLAND,
        embankment = NORDIC_RUSKA_EMBANKMENT,
    )

    fun northernGroundColor(originalColor: UInt, season: NorthernGroundSeason): UInt {
        val table = when (season) {
            NorthernGroundSeason.SNOW -> northernSnowColours
            NorthernGroundSeason.SUMMER -> northernSummerColours
            NorthernGroundSeason.RUSKA -> northernRuskaColours
        }
        val mapped = table[originalColor or 0xFF00_0000u] ?: return originalColor
        return (mapped and 0x00FF_FFFFu) or (originalColor and 0xFF00_0000u)
    }

    // endregion
}
