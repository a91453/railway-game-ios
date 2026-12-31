package io.github.a91453.railwaygame

/*
 * Decision 2090: the Android copy of iOS's decision 1490
 * (Sources/GamePresentation/ShinkansenDepartureBoardSpec.swift), the values a
 * station's Shinkansen LED departure board is written from, along the one
 * corridor of the Tokaido and Sanyo Shinkansen (Tokyo–Hakata, with the Mizuho
 * and Sakura running through onto the Kyushu Shinkansen): the 35 stations in
 * order with the region (decision 1245) each is in, the five kinds of train
 * with their numbers, cars and stopping patterns, a train's run, and the
 * board's row in Japanese, Traditional Chinese or English.
 *
 * Pure values, nothing more: no rule of the game reads them and no save holds
 * them. Whole numbers only: distances in metres of operating kilometres from
 * Tokyo, times in seconds from the start of service day 0. The engine is
 * [ShinkansenDepartureBoardEngine].
 *
 * Names are Swift's, but for two the app already had for the live station
 * board (decision 1628, StationDepartureBoardAdvisor.kt): the five classes are
 * its [ShinkansenServiceClass], and a corridor station is
 * [ShinkansenCorridorStation] here (Swift's `ShinkansenCorridorNode`) because
 * that file's `ShinkansenCorridorNode` is a smaller row. A region is
 * [Map3DCorridorRegion], GameCore's `RegionID` by its saved names.
 * ShinkansenDepartureBoardEngineTest reads the Swift file and holds every
 * table, constant and word to it, so change the two together.
 */

/**
 * Which way a Shinkansen train runs along the corridor. Japanese railways
 * number a train by its way: down trains (westbound, towards Hakata and
 * Kagoshima-Chuo) are odd, up trains (eastbound, towards Shin-Osaka and Tokyo)
 * are even.
 */
internal enum class ShinkansenDirection(val rawValue: String, val trainNumberParity: Int) {
    /** Down (下り): towards Hakata and Kagoshima-Chuo; odd numbers. */
    WESTBOUND("westbound", 1),

    /** Up (上り): towards Shin-Osaka and Tokyo; even numbers. */
    EASTBOUND("eastbound", 0),
}

/**
 * The language a board is shown in. Each keeps to its own script: Traditional
 * Chinese has no kana, English has no CJK at all.
 */
internal enum class ShinkansenBoardLanguage(val rawValue: String) {
    JA("ja"),
    ZH_HANT("zh-Hant"),
    EN("en"),
}

/** A name in the board's three languages. */
internal data class ShinkansenTrilingualName(val ja: String, val zhHant: String, val en: String) {
    fun text(language: ShinkansenBoardLanguage): String = when (language) {
        ShinkansenBoardLanguage.JA -> ja
        ShinkansenBoardLanguage.ZH_HANT -> zhHant
        ShinkansenBoardLanguage.EN -> en
    }
}

/** Swift's raw value of the class: `nozomi`, `hikari`, `kodama`, `mizuho`, `sakura`. */
internal val ShinkansenServiceClass.rawValue: String get() = name.lowercase()

/** The train's name: のぞみ / 希望 / Nozomi and so on. */
internal val ShinkansenServiceClass.names: ShinkansenTrilingualName get() = ShinkansenTrilingualName(ja, zh, en)

/** Its place in the classes, fastest first: the last tie-break of a board's order. */
internal val ShinkansenServiceClass.order: Int get() = ordinal

/** "のぞみ 1 号", "希望 1 號" or "Nozomi 1". */
internal fun ShinkansenServiceClass.displayName(number: Int, language: ShinkansenBoardLanguage): String {
    val name = names.text(language)
    return when (language) {
        ShinkansenBoardLanguage.JA, ShinkansenBoardLanguage.ZH_HANT ->
            "$name $number ${ShinkansenBoardLexicon.TRAIN_NUMBER_SUFFIX.text(language)}"
        ShinkansenBoardLanguage.EN -> "$name $number"
    }
}

/** The fixed words of the board, each in the three languages. */
internal object ShinkansenBoardLexicon {
    val ON_TIME = ShinkansenTrilingualName(ja = "定刻", zhHant = "準點", en = "On time")
    val DELAYED = ShinkansenTrilingualName(ja = "遅れ", zhHant = "延誤", en = "Delayed")
    val MINUTE_UNIT = ShinkansenTrilingualName(ja = "分", zhHant = "分", en = "min")
    val DEPARTING = ShinkansenTrilingualName(ja = "まもなく発車", zhHant = "發車中", en = "Departing")
    val DEPARTED = ShinkansenTrilingualName(ja = "発車済", zhHant = "已發車", en = "Departed")
    val CAR_UNIT = ShinkansenTrilingualName(ja = "両", zhHant = "輛", en = "cars")
    val TRAIN_NUMBER_SUFFIX = ShinkansenTrilingualName(ja = "号", zhHant = "號", en = "")

    /** Every fixed word, for the purity checks. */
    val ALL: List<ShinkansenTrilingualName> = listOf(
        ON_TIME, DELAYED, MINUTE_UNIT, DEPARTING, DEPARTED, CAR_UNIT, TRAIN_NUMBER_SUFFIX,
    )

    /** "16両", "16 輛" or "16 cars". */
    fun carCount(cars: Int, language: ShinkansenBoardLanguage): String = when (language) {
        ShinkansenBoardLanguage.JA -> "$cars${CAR_UNIT.ja}"
        ShinkansenBoardLanguage.ZH_HANT -> "$cars ${CAR_UNIT.zhHant}"
        ShinkansenBoardLanguage.EN -> "$cars ${CAR_UNIT.en}"
    }

    /** "遅れ 5分", "延誤 5 分" or "Delayed 5 min". */
    fun delay(minutes: Int, language: ShinkansenBoardLanguage): String = when (language) {
        ShinkansenBoardLanguage.JA -> "${DELAYED.ja} $minutes${MINUTE_UNIT.ja}"
        ShinkansenBoardLanguage.ZH_HANT -> "${DELAYED.zhHant} $minutes ${MINUTE_UNIT.zhHant}"
        ShinkansenBoardLanguage.EN -> "${DELAYED.en} $minutes ${MINUTE_UNIT.en}"
    }
}

/** A station of the corridor (Swift `ShinkansenCorridorNode`). */
internal data class ShinkansenCorridorStation(
    /** Its name in the corridor, lower-case romaji: `shin-kobe`. */
    val id: String,
    val name: ShinkansenTrilingualName,
    /** The region (decision 1245) whose map it is on. */
    val region: Map3DCorridorRegion,
    /** Operating kilometres from Tokyo, in metres. */
    val operatingMetres: Int,
)

/**
 * Where a decision 1245 portal falls on the corridor: between two neighbouring
 * stations, at a point of the operating-kilometre scale.
 */
internal data class ShinkansenPortalMark(
    /** The border portal's id. */
    val portalID: String,
    /** The neighbouring stations, the eastern one first. */
    val eastNodeID: String,
    val westNodeID: String,
    /** The game's estimate on the operating-kilometre scale, in metres. */
    val operatingMetres: Int,
)

/** The corridor: Tokyo to Hakata, 35 stations. */
internal object ShinkansenCorridor {
    /**
     * The stations from Tokyo westward. Kilometres are the public operating
     * kilometres (Tokaido 552.6 km, Sanyo 622.3 km); regions as decision 1245
     * drew them: Atami is Tokyo's (the Shin-Tanna Tunnel portal is west of it),
     * Maibara and Shin-Kobe are Kansai's, Shin-Iwakuni is Kyushu's (Yamaguchi
     * stays in that map).
     */
    val NODES: List<ShinkansenCorridorStation> = listOf(
        node("tokyo", "東京", "東京", "Tokyo", Map3DCorridorRegion.JP_TOKYO, 0),
        node("shinagawa", "品川", "品川", "Shinagawa", Map3DCorridorRegion.JP_TOKYO, 6_800),
        node("shin-yokohama", "新横浜", "新橫濱", "Shin-Yokohama", Map3DCorridorRegion.JP_TOKYO, 28_800),
        node("odawara", "小田原", "小田原", "Odawara", Map3DCorridorRegion.JP_TOKYO, 83_900),
        node("atami", "熱海", "熱海", "Atami", Map3DCorridorRegion.JP_TOKYO, 104_600),
        node("mishima", "三島", "三島", "Mishima", Map3DCorridorRegion.JP_NAGOYA, 120_700),
        node("shin-fuji", "新富士", "新富士", "Shin-Fuji", Map3DCorridorRegion.JP_NAGOYA, 146_200),
        node("shizuoka", "静岡", "靜岡", "Shizuoka", Map3DCorridorRegion.JP_NAGOYA, 180_200),
        node("kakegawa", "掛川", "掛川", "Kakegawa", Map3DCorridorRegion.JP_NAGOYA, 229_300),
        node("hamamatsu", "浜松", "濱松", "Hamamatsu", Map3DCorridorRegion.JP_NAGOYA, 257_100),
        node("toyohashi", "豊橋", "豐橋", "Toyohashi", Map3DCorridorRegion.JP_NAGOYA, 293_600),
        node("mikawa-anjo", "三河安城", "三河安城", "Mikawa-Anjo", Map3DCorridorRegion.JP_NAGOYA, 336_300),
        node("nagoya", "名古屋", "名古屋", "Nagoya", Map3DCorridorRegion.JP_NAGOYA, 366_000),
        node("gifu-hashima", "岐阜羽島", "岐阜羽島", "Gifu-Hashima", Map3DCorridorRegion.JP_NAGOYA, 396_300),
        node("maibara", "米原", "米原", "Maibara", Map3DCorridorRegion.JP_KANSAI, 445_900),
        node("kyoto", "京都", "京都", "Kyoto", Map3DCorridorRegion.JP_KANSAI, 513_600),
        node("shin-osaka", "新大阪", "新大阪", "Shin-Osaka", Map3DCorridorRegion.JP_KANSAI, 552_600),
        node("shin-kobe", "新神戸", "新神戶", "Shin-Kobe", Map3DCorridorRegion.JP_KANSAI, 589_500),
        node("nishi-akashi", "西明石", "西明石", "Nishi-Akashi", Map3DCorridorRegion.JP_SANYO, 612_300),
        node("himeji", "姫路", "姬路", "Himeji", Map3DCorridorRegion.JP_SANYO, 644_300),
        node("aioi", "相生", "相生", "Aioi", Map3DCorridorRegion.JP_SANYO, 665_000),
        node("okayama", "岡山", "岡山", "Okayama", Map3DCorridorRegion.JP_SANYO, 732_900),
        node("shin-kurashiki", "新倉敷", "新倉敷", "Shin-Kurashiki", Map3DCorridorRegion.JP_SANYO, 758_700),
        node("fukuyama", "福山", "福山", "Fukuyama", Map3DCorridorRegion.JP_SANYO, 791_400),
        node("shin-onomichi", "新尾道", "新尾道", "Shin-Onomichi", Map3DCorridorRegion.JP_SANYO, 811_200),
        node("mihara", "三原", "三原", "Mihara", Map3DCorridorRegion.JP_SANYO, 822_800),
        node("higashi-hiroshima", "東広島", "東廣島", "Higashi-Hiroshima", Map3DCorridorRegion.JP_SANYO, 862_400),
        node("hiroshima", "広島", "廣島", "Hiroshima", Map3DCorridorRegion.JP_SANYO, 894_200),
        node("shin-iwakuni", "新岩国", "新岩國", "Shin-Iwakuni", Map3DCorridorRegion.FUKUOKA, 935_600),
        node("tokuyama", "徳山", "德山", "Tokuyama", Map3DCorridorRegion.FUKUOKA, 982_700),
        node("shin-yamaguchi", "新山口", "新山口", "Shin-Yamaguchi", Map3DCorridorRegion.FUKUOKA, 1_027_000),
        node("asa", "厚狭", "厚狹", "Asa", Map3DCorridorRegion.FUKUOKA, 1_062_600),
        node("shin-shimonoseki", "新下関", "新下關", "Shin-Shimonoseki", Map3DCorridorRegion.FUKUOKA, 1_088_700),
        node("kokura", "小倉", "小倉", "Kokura", Map3DCorridorRegion.FUKUOKA, 1_107_700),
        node("hakata", "博多", "博多", "Hakata", Map3DCorridorRegion.FUKUOKA, 1_174_900),
    )

    /** Where the Tokaido Shinkansen ends and the Sanyo begins. */
    const val SHIN_OSAKA_ID = "shin-osaka"

    /** Where the Mizuho and Sakura run on to, beyond Hakata on the Kyushu Shinkansen, past the corridor. */
    val KAGOSHIMA_CHUO = ShinkansenTrilingualName(ja = "鹿児島中央", zhHant = "鹿兒島中央", en = "Kagoshima-Chuo")

    /**
     * The four portals of decision 1245 the corridor crosses, from the east.
     * The points are the game's estimates (the middle of the Shin-Tanna and
     * Kobe tunnels, the Gifu–Shiga and Hiroshima–Yamaguchi borders) on the
     * operating-kilometre scale.
     */
    val PORTAL_MARKS: List<ShinkansenPortalMark> = listOf(
        ShinkansenPortalMark("portal-tokaido-east", "atami", "mishima", 109_200),
        ShinkansenPortalMark("portal-tokaido-central", "gifu-hashima", "maibara", 434_000),
        ShinkansenPortalMark("portal-sanyo-kansai", "shin-kobe", "nishi-akashi", 593_800),
        ShinkansenPortalMark("portal-kanmon", "hiroshima", "shin-iwakuni", 929_600),
    )

    val SHIN_OSAKA_INDEX: Int = NODES.indexOfFirst { it.id == SHIN_OSAKA_ID }.coerceAtLeast(0)

    /**
     * The game's standard running speed between two stations, whole km/h, by
     * the index of the eastern one: 130 between Tokyo and Shin-Yokohama, 255 on
     * the rest of the Tokaido, 285 on the Sanyo. A timetable template of the
     * game, not the operator's timetable.
     */
    fun runningSpeedKmh(segment: Int): Int {
        if (segment < 2) return 130
        return if (segment < SHIN_OSAKA_INDEX) 255 else 285
    }

    /**
     * The seconds a train takes between neighbouring stations at the standard
     * speed, without stopping: 34 segments, from Tokyo's.
     */
    val SEGMENT_RUN_SECONDS: List<Int> = (0 until NODES.size - 1).map { index ->
        val metres = NODES[index + 1].operatingMetres - NODES[index].operatingMetres
        val metresPerHour = runningSpeedKmh(index) * 1_000
        (metres * 3_600 + metresPerHour / 2) / metresPerHour
    }

    /** The station named [id], `null` when the corridor has none. */
    fun node(id: String): ShinkansenCorridorStation? = NODES.firstOrNull { it.id == id }

    /** The station's place from Tokyo, from 0. */
    fun index(id: String): Int? = NODES.indexOfFirst { it.id == id }.takeIf { it >= 0 }

    private fun node(id: String, ja: String, zhHant: String, en: String, region: Map3DCorridorRegion, metres: Int) =
        ShinkansenCorridorStation(id, ShinkansenTrilingualName(ja, zhHant, en), region, metres)
}

/**
 * One kind of run: which numbers it has, how many cars, where it stops. The
 * game's standard hourly pattern, not the operator's timetable.
 */
internal data class ShinkansenTrainTemplate(
    val id: String,
    val serviceClass: ShinkansenServiceClass,
    /** The train numbers of this kind, both ways (odd down, even up). */
    val numberRanges: List<IntRange>,
    val carCount: Int,
    /** The stations it calls at, from the east (Tokyo's end) westward. */
    val stopIDs: List<String>,
    /** Where a westbound train runs on to past Hakata, `null` when it ends at its last stop in the corridor. */
    val westThroughDestination: ShinkansenTrilingualName?,
    /** How long it stands at an intermediate stop. */
    val dwellSeconds: Int,
) {
    fun contains(number: Int): Boolean = numberRanges.any { number in it }

    /** Its stops in the way [direction] runs. */
    fun stops(direction: ShinkansenDirection): List<String> =
        if (direction == ShinkansenDirection.WESTBOUND) stopIDs else stopIDs.reversed()

    /** How long it stands at [stationID], an intermediate stop. */
    fun dwell(stationID: String): Int =
        if (westThroughDestination != null && stationID == "hakata") THROUGH_CALL_DWELL_SECONDS else dwellSeconds

    companion object {
        /** A Mizuho or Sakura stands at Hakata two minutes (decision 1066). */
        const val THROUGH_CALL_DWELL_SECONDS = 120

        private val NOZOMI_STOPS = listOf(
            "tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka",
            "shin-kobe", "okayama", "hiroshima", "kokura", "hakata",
        )
        private val HIKARI_STOPS = listOf(
            "tokyo", "shinagawa", "shin-yokohama", "odawara", "shizuoka", "hamamatsu",
            "nagoya", "gifu-hashima", "maibara", "kyoto", "shin-osaka",
        )

        /** The nine kinds of run, the five classes in order. */
        val ALL: List<ShinkansenTrainTemplate> = listOf(
            ShinkansenTrainTemplate(
                "nozomi-tokyo-hakata", ShinkansenServiceClass.NOZOMI, listOf(1..59, 100..199),
                16, NOZOMI_STOPS, null, 60,
            ),
            ShinkansenTrainTemplate(
                "nozomi-tokyo-hiroshima", ShinkansenServiceClass.NOZOMI, listOf(60..99),
                16, NOZOMI_STOPS.take(9), null, 60,
            ),
            ShinkansenTrainTemplate(
                "nozomi-tokyo-shin-osaka", ShinkansenServiceClass.NOZOMI, listOf(200..259),
                16, NOZOMI_STOPS.take(6), null, 60,
            ),
            ShinkansenTrainTemplate(
                "hikari-tokyo-shin-osaka", ShinkansenServiceClass.HIKARI, listOf(500..579),
                16, HIKARI_STOPS, null, 60,
            ),
            ShinkansenTrainTemplate(
                "hikari-tokyo-okayama", ShinkansenServiceClass.HIKARI, listOf(580..599),
                16, HIKARI_STOPS + listOf("shin-kobe", "nishi-akashi", "himeji", "okayama"), null, 60,
            ),
            ShinkansenTrainTemplate(
                "kodama-tokaido", ShinkansenServiceClass.KODAMA, listOf(700..799),
                16, ShinkansenCorridor.NODES.take(ShinkansenCorridor.SHIN_OSAKA_INDEX + 1).map { it.id }, null, 120,
            ),
            ShinkansenTrainTemplate(
                "kodama-sanyo", ShinkansenServiceClass.KODAMA, listOf(830..879),
                8, ShinkansenCorridor.NODES.drop(ShinkansenCorridor.SHIN_OSAKA_INDEX).map { it.id }, null, 120,
            ),
            ShinkansenTrainTemplate(
                "mizuho-shin-osaka-kagoshima-chuo", ShinkansenServiceClass.MIZUHO, listOf(600..619),
                8, listOf("shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"),
                ShinkansenCorridor.KAGOSHIMA_CHUO, 60,
            ),
            ShinkansenTrainTemplate(
                "sakura-shin-osaka-kagoshima-chuo", ShinkansenServiceClass.SAKURA, listOf(540..579),
                8,
                listOf(
                    "shin-osaka", "shin-kobe", "himeji", "okayama", "fukuyama", "hiroshima",
                    "tokuyama", "shin-yamaguchi", "kokura", "hakata",
                ),
                ShinkansenCorridor.KAGOSHIMA_CHUO, 60,
            ),
        )

        /** The kind of run [number] of [serviceClass] is, `null` when none has it. */
        fun resolve(serviceClass: ShinkansenServiceClass, trainNumber: Int): ShinkansenTrainTemplate? =
            ALL.firstOrNull { it.serviceClass == serviceClass && it.contains(trainNumber) }
    }
}

/**
 * One train's run along the corridor: which train, which way, from which
 * station at what time, and how late it is now. Made only by [of], which
 * refuses what Swift's failable initializer refuses (and what its decoder
 * throws on).
 */
internal class ShinkansenScheduledRun private constructor(
    val serviceClass: ShinkansenServiceClass,
    val trainNumber: Int,
    val direction: ShinkansenDirection,
    /** The corridor stop it is followed from: its first stop the way it runs unless a later one is given. */
    val originStationID: String,
    /** The service day, from 0; a time past midnight stays on its day. */
    val serviceDay: Int,
    /** Its time at [originStationID], minutes after midnight, `0 until 1440`. */
    val departureMinuteOfDay: Int,
    /** How late it is now, seconds, never negative. */
    val delaySeconds: Int,
    /** The kind of run its number makes it. */
    val template: ShinkansenTrainTemplate,
) {
    /** Its time at the origin, seconds from the start of service day 0. */
    val originDepartureSeconds: Int get() = serviceDay * SECONDS_PER_DAY + departureMinuteOfDay * 60

    /** The same run, [delaySeconds] late; `null` when that is out of range. */
    fun withDelay(delaySeconds: Int): ShinkansenScheduledRun? =
        of(serviceClass, trainNumber, direction, originStationID, serviceDay, departureMinuteOfDay, delaySeconds)

    private val fields get() = listOf(serviceClass, trainNumber, direction, originStationID, serviceDay, departureMinuteOfDay, delaySeconds)

    override fun equals(other: Any?): Boolean = other is ShinkansenScheduledRun && other.fields == fields

    override fun hashCode(): Int = fields.hashCode()

    override fun toString(): String =
        "ShinkansenScheduledRun(${serviceClass.rawValue} $trainNumber ${direction.rawValue} from $originStationID, " +
            "day $serviceDay, minute $departureMinuteOfDay, delay $delaySeconds)"

    companion object {
        const val SECONDS_PER_DAY = 86_400

        /** The most service days a run may be on (some 27 years). */
        const val MAXIMUM_SERVICE_DAY = 9_999

        /**
         * `null` when the number is not one of the class, its parity is not the
         * way it runs ([ShinkansenDepartureBoardEngine.validateTrainNumberParity]),
         * the origin is not one of its stops before the last, or a time is out
         * of range.
         */
        fun of(
            serviceClass: ShinkansenServiceClass,
            trainNumber: Int,
            direction: ShinkansenDirection,
            originStationID: String? = null,
            serviceDay: Int = 0,
            departureMinuteOfDay: Int,
            delaySeconds: Int = 0,
        ): ShinkansenScheduledRun? {
            if (!ShinkansenDepartureBoardEngine.validateTrainNumberParity(trainNumber, direction)) return null
            val template = ShinkansenTrainTemplate.resolve(serviceClass, trainNumber) ?: return null
            if (serviceDay !in 0..MAXIMUM_SERVICE_DAY) return null
            if (departureMinuteOfDay !in 0 until 1_440) return null
            if (delaySeconds !in 0..SECONDS_PER_DAY) return null
            val stops = template.stops(direction)
            val origin = originStationID ?: stops[0]
            val at = stops.indexOf(origin)
            if (at < 0 || at >= stops.size - 1) return null
            return ShinkansenScheduledRun(
                serviceClass, trainNumber, direction, origin, serviceDay, departureMinuteOfDay, delaySeconds, template,
            )
        }
    }
}

/**
 * A run's time at one of its stops, seconds from the start of service day 0:
 * as timetabled and as expected with its delay.
 */
internal data class ShinkansenStopEstimate(
    val stationID: String,
    val region: Map3DCorridorRegion,
    /** `null` at the origin. */
    val scheduledArrivalSeconds: Int?,
    /** `null` at the last stop, but for a Mizuho or Sakura leaving Hakata for Kagoshima-Chuo. */
    val scheduledDepartureSeconds: Int?,
    val expectedArrivalSeconds: Int?,
    val expectedDepartureSeconds: Int?,
) {
    /** Whether the run ends here. */
    val isLastStop: Boolean get() = scheduledDepartureSeconds == null
}

/** When a run is expected through a decision 1245 portal. */
internal data class ShinkansenPortalCrossingEstimate(
    val portalID: String,
    val fromRegion: Map3DCorridorRegion,
    val toRegion: Map3DCorridorRegion,
    val scheduledSeconds: Int,
    val expectedSeconds: Int,
)

/** A run's stops and crossings, from its origin onward. */
internal data class ShinkansenRunEstimate(
    val run: ShinkansenScheduledRun,
    val stops: List<ShinkansenStopEstimate>,
    val portalCrossings: List<ShinkansenPortalCrossingEstimate>,
) {
    /** The stops not passed at [nowSeconds]: those it has not left yet (its last stop until it arrives there). */
    fun remainingStops(nowSeconds: Int): List<ShinkansenStopEstimate> = stops.filter { stop ->
        val departure = stop.expectedDepartureSeconds
        if (departure != null) departure >= nowSeconds else (stop.expectedArrivalSeconds ?: 0) >= nowSeconds
    }
}

/** What the board says of a train. */
internal sealed interface ShinkansenBoardStatus {
    data object OnTime : ShinkansenBoardStatus

    data class Delayed(val minutes: Int) : ShinkansenBoardStatus

    /** Within [ShinkansenDepartureBoardEngine.DEPARTING_WINDOW_SECONDS] of leaving. */
    data object Departing : ShinkansenBoardStatus

    /** Left, within [ShinkansenDepartureBoardEngine.DEPARTED_GRACE_SECONDS]. */
    data object Departed : ShinkansenBoardStatus

    /** "定刻", "延誤 5 分", "Departing"… */
    fun badge(language: ShinkansenBoardLanguage): String = when (this) {
        OnTime -> ShinkansenBoardLexicon.ON_TIME.text(language)
        is Delayed -> ShinkansenBoardLexicon.delay(minutes, language)
        Departing -> ShinkansenBoardLexicon.DEPARTING.text(language)
        Departed -> ShinkansenBoardLexicon.DEPARTED.text(language)
    }
}

/** One line of a station's LED departure board, in one language. */
internal data class ShinkansenBoardRow(
    val language: ShinkansenBoardLanguage,
    val serviceClass: ShinkansenServiceClass,
    val trainNumber: Int,
    /** "のぞみ 1 号", "希望 1 號", "Nozomi 1". */
    val serviceDisplayName: String,
    val destinationDisplayName: String,
    /** The timetabled time here, "06:00" (a real board shows the delay beside it, not a new time). */
    val departureHHMM: String,
    val scheduledDepartureSeconds: Int,
    val expectedDepartureSeconds: Int,
    val carCount: Int,
    /** "16両", "16 輛", "16 cars". */
    val carCountDisplay: String,
    /** Whole minutes late, rounded down. */
    val delayMinutes: Int,
    val status: ShinkansenBoardStatus,
    val statusBadge: String,
    /** The stops after this station, in order, with the destination past the corridor last for a Mizuho or Sakura. */
    val callingAtDisplayList: List<String>,
    /** The regions it runs into after leaving here, in order. */
    val crossesRegions: List<Map3DCorridorRegion>,
)
