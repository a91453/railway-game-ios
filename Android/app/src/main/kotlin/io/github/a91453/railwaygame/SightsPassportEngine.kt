package io.github.a91453.railwaygame

import kotlin.math.cos

/** A station as [SightsPassportEngine] asks of it. */
internal data class SightStation(
    val latitude: Double,
    val longitude: Double,
    /** It takes passengers, and a passenger line with trains calls at it (iOS's `takesTourists`). */
    val takesVisitors: Boolean,
)

internal enum class SightFilter { ALL, REACHED, NOT_REACHED }

/** How many of some sights are reached. */
internal data class SightProgress(val reached: Int, val total: Int) {
    val fraction: Float get() = if (total == 0) 0f else reached.toFloat() / total
}

/**
 * Decision 2314: which of [KansaiSightsCatalog]'s sights the company's trains reach, by the rule of
 * iOS's tourism panel (`GameWorld.servingStation(at:)`): a station within 800 m. Nothing here
 * changes the game.
 */
internal object SightsPassportEngine {
    /** iOS's `Tourism.reach`. */
    const val REACH_METRES = 800.0

    /** iOS's `RealWorldFrame`: metres in a degree of longitude at the equator. */
    private const val METRES_PER_DEGREE = 111_319.49

    /** Only the Kansai map has sights here: GameCore's `RegionID` of it. */
    const val KANSAI_REGION_ID = "jp-kansai"

    fun hasSights(regionId: String?): Boolean = regionId == KANSAI_REGION_ID

    /** The ids of [sights] reached. [anchorLatitude] is the map's: its metres are true there, as on iOS's map. */
    fun reached(
        stations: List<SightStation>, anchorLatitude: Double, sights: List<KansaiSight> = KansaiSightsCatalog.sights,
    ): Set<String> {
        val open = stations.filter { it.takesVisitors }
        return sights.filter { sight ->
            open.any { squaredMetres(sight, it, anchorLatitude) <= REACH_METRES * REACH_METRES }
        }.mapTo(LinkedHashSet()) { it.id }
    }

    /** On the game's Mercator map, whose north to south grows with the latitude as its east to west does. */
    private fun squaredMetres(sight: KansaiSight, station: SightStation, anchorLatitude: Double): Double {
        val perLongitude = METRES_PER_DEGREE * cos(Math.toRadians(anchorLatitude))
        val east = (station.longitude - sight.longitude) * perLongitude
        val north = (station.latitude - sight.latitude) * perLongitude / cos(Math.toRadians(sight.latitude))
        return north * north + east * east
    }

    fun shown(
        prefecture: KansaiPrefecture?, filter: SightFilter, reached: Set<String>, sights: List<KansaiSight> = KansaiSightsCatalog.sights,
    ): List<KansaiSight> = sights.filter { sight ->
        (prefecture == null || sight.prefecture == prefecture) && when (filter) {
            SightFilter.ALL -> true
            SightFilter.REACHED -> sight.id in reached
            SightFilter.NOT_REACHED -> sight.id !in reached
        }
    }

    /** Of [prefecture]'s sights, or of all with `null`. */
    fun progress(
        prefecture: KansaiPrefecture?, reached: Set<String>, sights: List<KansaiSight> = KansaiSightsCatalog.sights,
    ): SightProgress {
        val of = shown(prefecture, SightFilter.ALL, reached, sights)
        return SightProgress(of.count { it.id in reached }, of.size)
    }
}

/** Decision 2314: the sights' names and words, as iOS writes them. */
internal class SightsPassportText(private val language: AdvisorLanguage) {
    fun name(sight: KansaiSight): String = language.pick(sight.nameEN, sight.nameZH, sight.nameJA)

    fun name(prefecture: KansaiPrefecture): String = language.pick(prefecture.titleEN, prefecture.titleZH, prefecture.titleJA)

    /** iOS's `AttractionKind.title(in:)`. */
    fun title(kind: AttractionKind): String = when (kind) {
        AttractionKind.COAST -> language.pick("Coast", "海岸", "海岸")
        AttractionKind.MOUNTAIN -> language.pick("Mountain", "山岳", "山岳")
        AttractionKind.HOT_SPRING -> language.pick("Hot spring", "溫泉", "温泉")
        AttractionKind.TOWN -> language.pick("Old town", "城鎮文化", "古い町並み")
        AttractionKind.NIGHT_MARKET -> language.pick("Night market", "夜市", "夜市")
        AttractionKind.LANDMARK -> language.pick("Landmark", "地標", "ランドマーク")
        AttractionKind.MUSEUM -> language.pick("Museum", "博物館", "博物館")
        AttractionKind.TEMPLE -> language.pick("Temple", "廟宇", "寺院")
        AttractionKind.HARBOUR -> language.pick("Harbour", "港口碼頭", "港")
    }

    /** "4★". */
    fun stars(sight: KansaiSight): String = StationMasterAdviceEngine.starsText(sight.stars)

    /** The rating said aloud, where a star alone would be read as a symbol. */
    fun starsRead(sight: KansaiSight): String = StationMasterAdviceEngine.starsText(sight.stars).dropLast(1).let {
        language.pick("rated $it stars", "$it 顆星", "星$it")
    }

    fun state(isReached: Boolean): String =
        if (isReached) language.pick("Reached by your trains", "列車到得了", "列車で行けます")
        else language.pick("No station within 800 m with a train", "800 公尺內沒有車站（或沒有列車停靠）", "800 m以内に列車の停まる駅がない")

    /** The whole row for TalkBack. */
    fun read(sight: KansaiSight, isReached: Boolean): String = listOf(
        name(sight), starsRead(sight), title(sight.kind), name(sight.prefecture), state(isReached),
    ).joinToString(language.pick(", ", "，", "、"))
}
