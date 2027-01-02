package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailDiscoveryEngine.Region

/*
 * Decision 2584: the seasonal specials board as the goals panel shows it
 * (iOS `SeasonalTourismPanel.swift`, decision 1618): the specials of the
 * map's own country first, those of the others folded away. Pure Kotlin;
 * the words are iOS's.
 */
class SeasonalTourismBoard(
    month: Int,
    openedStationNames: List<String>,
    /** The country of the map being played; `null` on a blank map. */
    val mapRegion: SeasonalTourismRegion?,
    catalog: List<SeasonalTourismSpecialSpec> = SeasonalTourismSpecialSpec.catalog,
    /** How each special can be seen now, by its id; one not here is shown as not open. */
    val visits: Map<String, SeasonalTourismVisit> = emptyMap(),
) {
    /** The game's month the board is for, 1 to 12. */
    val month: Int = SeasonalTourismSpecialEngine.normalizedMonth(month)

    /** The specials of [mapRegion], in the board's order; every one of them when it is `null`. */
    val featured: List<SeasonalTourismSpecialEngine.Status>

    /** The specials of the other countries; empty when [mapRegion] is `null`. */
    val elsewhere: List<SeasonalTourismSpecialEngine.Status>

    init {
        val board = SeasonalTourismSpecialEngine.board(this.month, openedStationNames, catalog = catalog)
        featured = board.filter { mapRegion == null || it.spec.region == mapRegion }
        elsewhere = board.filter { mapRegion != null && it.spec.region != mapRegion }
    }

    /** What the section says when the map's country has no special this month or next; `null` when it has one. */
    fun emptyText(language: AdvisorLanguage): String? {
        if (featured.isNotEmpty()) return null
        val region = mapRegion?.title(language) ?: return EMPTY_ANYWHERE.text(language)
        return SeasonalTourismText(
            "No seasonal specials in $region this month or next.",
            "${region}本月與下月沒有季節觀光列車。",
            "${region}では今月と来月、季節の観光臨時列車がありません。",
        ).text(language)
    }

    /** The folded group's title: the other countries' specials and how many. */
    fun elsewhereTitle(language: AdvisorLanguage): String {
        val count = elsewhere.size
        return SeasonalTourismText("Other regions ($count)", "其他地區（$count）", "ほかの地域（$count）").text(language)
    }

    fun featuredCards(language: AdvisorLanguage): List<SeasonalTourismCard> = featured.map { card(it, language) }
    fun elsewhereCards(language: AdvisorLanguage): List<SeasonalTourismCard> = elsewhere.map { card(it, language) }

    private fun card(status: SeasonalTourismSpecialEngine.Status, language: AdvisorLanguage) =
        SeasonalTourismCard.of(status, visits[status.id] ?: SeasonalTourismVisit.NOT_OPEN, language)

    companion object {
        /** The section's title. */
        val HEADER = SeasonalTourismText("Seasonal specials", "季節觀光列車", "季節の観光臨時列車")

        /** The section's footnote. */
        val FOOTER = SeasonalTourismText(
            "Specials running this month and starting next month. Open their stations and add the extra trains on the line to carry the crowds.",
            "本月進行中與下月開始的觀光列車。開通沿線車站、在路線上加開列車，就能載走湧來的觀光客。",
            "今月運行中と来月から始まる観光臨時列車です。沿線の駅を開業し、路線に増発列車を加えれば観光客を運べます。",
        )

        private val EMPTY_ANYWHERE = SeasonalTourismText(
            "No seasonal specials this month or next.",
            "本月與下月沒有季節觀光列車。",
            "今月と来月は季節の観光臨時列車がありません。",
        )

        /** The specials' country of a map: Japan's for both Japanese maps, its own for each of the others. */
        internal fun mapRegion(region: Region?): SeasonalTourismRegion? = when (region) {
            Region.TAIWAN -> SeasonalTourismRegion.TAIWAN
            Region.KYUSHU, Region.KANSAI -> SeasonalTourismRegion.JAPAN
            Region.HONG_KONG -> SeasonalTourismRegion.HONG_KONG
            Region.ROVANIEMI -> SeasonalTourismRegion.ROVANIEMI
            null -> null
        }
    }
}

/** One special's card, its words in one language (iOS `SeasonalTourismCard`). */
data class SeasonalTourismCard(
    val id: String,
    val title: String,
    val phaseText: String,
    val isInSeason: Boolean,
    val scheduleText: String,
    val trainText: String,
    val readinessText: String,
    val isEligible: Boolean,
    val forecastText: String?,
    val summary: String,
    val visitText: String,
    val canVisit: Boolean,
    val visitNote: String?,
) {
    companion object {
        /** The garage's names of the specials' trains (iOS `Map3DShowcase.Entry`). */
        val TRAIN_NAMES: Map<String, SeasonalTourismText> = mapOf(
            "dieselRailcar" to SeasonalTourismText("DR1000 railcar", "DR1000 柴油客車", "DR1000形気動車"),
            "SHANLAN" to SeasonalTourismText("Shan-Lan sightseeing train", "山嵐號", "山嵐号"),
            "SUMMER" to SeasonalTourismText("Midsummer Formosa steam train", "仲夏寶島號", "仲夏宝島号"),
            "BLUE" to SeasonalTourismText("Blue Train sightseeing train", "藍皮解憂號", "藍皮解憂号"),
            "meitetsu2000" to SeasonalTourismText("Meitetsu Series 2000 Mu-Sky", "名鐵 2000 系 μSKY", "名鉄2000系 ミュースカイ"),
            "hankyu1300" to SeasonalTourismText("Hankyu 1300 series", "阪急 1300 系", "阪急 1300系"),
            "kyushuAsoboy" to SeasonalTourismText("JR Kyushu ASO BOY!", "JR 九州 ASO BOY!", "JR九州 あそぼーい！"),
            "kyushuYufuinNoMori" to SeasonalTourismText("JR Kyushu Yufuin no Mori", "JR 九州由布院之森", "JR九州 ゆふいんの森"),
            "mtrUrbanLine" to SeasonalTourismText("Hong Kong urban line train", "香港市區綫列車", "香港MTR市街地路線の車両"),
            "finlandNight" to SeasonalTourismText(
                "Finnish night train, double-deck sleepers (Sr2)",
                "芬蘭夜車（雙層臥鋪車，Sr2）",
                "フィンランドの夜行列車（2階建て寝台車・Sr2）",
            ),
        )

        fun of(status: SeasonalTourismSpecialEngine.Status, visit: SeasonalTourismVisit, language: AdvisorLanguage): SeasonalTourismCard {
            val spec = status.spec
            val train = TRAIN_NAMES[spec.trainKey]?.text(language) ?: spec.trainKey
            return SeasonalTourismCard(
                id = spec.id,
                title = spec.title(language),
                phaseText = status.phase.title(language),
                isInSeason = status.phase == SeasonalTourismSpecialEngine.Phase.IN_SEASON,
                scheduleText = "${status.daysText(language)} · ${spec.region.title(language)}",
                trainText = SeasonalTourismText("Train: $train", "適合車型：$train", "車両：$train").text(language),
                readinessText = status.readinessText(language),
                isEligible = status.isEligible,
                forecastText = if (status.isEligible || status.expectedExtraVisitors > 0) status.forecastText(language) else null,
                summary = spec.summary(language),
                visitText = SeasonalTourismVisit.BUTTON_TITLE.text(language),
                canVisit = visit == SeasonalTourismVisit.READY,
                visitNote = visit.note?.text(language),
            )
        }
    }
}
