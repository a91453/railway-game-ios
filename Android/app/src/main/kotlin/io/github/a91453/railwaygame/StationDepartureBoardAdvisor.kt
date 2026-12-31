package io.github.a91453.railwaygame

/**
 * Decision 1727: the high-speed station's LED departure board, a port of iOS
 * `Sources/GamePresentation/StationDepartureBoardAdvisor.swift` (decision
 * 1628) with the rules it borrows from `ShinkansenDepartureBoardEngine.swift`
 * and `ShinkansenDepartureBoardSpec.swift` (decision 1490): the board's
 * timing and status, the down-odd / up-even train numbers, the Sanyo and
 * through-run stopping patterns that name a Kodama, Nozomi, Mizuho or Sakura,
 * the corridor's station names in three languages, and every row's text.
 *
 * iOS reads the station's calls from the world (unsent runs and running
 * trains); Android hands in the calls it already knows
 * ([DepartureBoardCall]), and the board keeps only what iOS keeps: open
 * passenger stations of a high-speed line, departures (never a train ending
 * here) within [ShinkansenBoardRules.HORIZON_SECONDS], at most
 * [ShinkansenBoardRules.ROWS_PER_DIRECTION] a direction, a departed train for
 * [ShinkansenBoardRules.DEPARTED_GRACE_SECONDS]. Pure Kotlin, whole seconds.
 */

/** Which way a train runs: down (westbound, odd numbers) or up (eastbound, even numbers). */
enum class BoardDirection(val trainNumberParity: Int) {
    /** Down (下り, 下行): towards Hakata and Kagoshima-Chuo, or the line's last stop. */
    WESTBOUND(1),

    /** Up (上り, 上行): towards Tokyo, or the line's first stop. */
    EASTBOUND(0),
}

/** The five Shinkansen services of the corridor, fastest first (iOS `ShinkansenServiceClass`). */
enum class ShinkansenServiceClass(val ja: String, val zh: String, val en: String) {
    NOZOMI("のぞみ", "希望", "Nozomi"),
    HIKARI("ひかり", "光", "Hikari"),
    KODAMA("こだま", "回聲", "Kodama"),
    MIZUHO("みずほ", "瑞穗", "Mizuho"),
    SAKURA("さくら", "櫻花", "Sakura"),
    ;

    fun name(language: AdvisorLanguage): String = language.pick(en, zh, ja)
}

/** The board's status of a row (iOS `ShinkansenBoardStatus`). */
sealed interface BoardStatus {
    data object OnTime : BoardStatus
    data class Delayed(val minutes: Int) : BoardStatus

    /** Within [ShinkansenBoardRules.DEPARTING_WINDOW_SECONDS] of leaving. */
    data object Departing : BoardStatus

    /** Left, within [ShinkansenBoardRules.DEPARTED_GRACE_SECONDS]. */
    data object Departed : BoardStatus
}

/** "06:05", the whole minutes late (rounded down) and the status of one departure. */
data class BoardTiming(val hhmm: String, val delayMinutes: Int, val status: BoardStatus)

/** A station of the Tokaido and Sanyo Shinkansen corridor and its region (decision 1245's id). */
data class ShinkansenCorridorNode(val id: String, val ja: String, val zh: String, val en: String, val region: String) {
    fun name(language: AdvisorLanguage): String = language.pick(en, zh, ja)
}

object ShinkansenBoardRules {
    /** How long a train that has left stays on the board, as "Departed". */
    const val DEPARTED_GRACE_SECONDS = 60L

    /** How long before leaving a train shows "Departing". */
    const val DEPARTING_WINDOW_SECONDS = 120L

    /** iOS `DepartureBoard.horizonSeconds`: three hours ahead. */
    const val HORIZON_SECONDS = 3L * 3_600L

    /** iOS `DepartureBoard.rowsPerDirection`. */
    const val ROWS_PER_DIRECTION = 6

    /** The Sanyo Shinkansen's real line in the acquisition catalogue. */
    const val SANYO_REAL_LINE = "sanyoshinkansen:SY"

    /** iOS `ShinkansenThroughRuns.realLineID`: the Kyushu through runs. */
    const val KYUSHU_THROUGH_REAL_LINE = "kyushushinkansen:THROUGH"

    /** The 35 stations of the corridor from Tokyo (iOS `ShinkansenCorridor.nodes`). */
    val corridorNodes: List<ShinkansenCorridorNode> = listOf(
        ShinkansenCorridorNode("tokyo", "東京", "東京", "Tokyo", "jpTokyo"),
        ShinkansenCorridorNode("shinagawa", "品川", "品川", "Shinagawa", "jpTokyo"),
        ShinkansenCorridorNode("shin-yokohama", "新横浜", "新橫濱", "Shin-Yokohama", "jpTokyo"),
        ShinkansenCorridorNode("odawara", "小田原", "小田原", "Odawara", "jpTokyo"),
        ShinkansenCorridorNode("atami", "熱海", "熱海", "Atami", "jpTokyo"),
        ShinkansenCorridorNode("mishima", "三島", "三島", "Mishima", "jpNagoya"),
        ShinkansenCorridorNode("shin-fuji", "新富士", "新富士", "Shin-Fuji", "jpNagoya"),
        ShinkansenCorridorNode("shizuoka", "静岡", "靜岡", "Shizuoka", "jpNagoya"),
        ShinkansenCorridorNode("kakegawa", "掛川", "掛川", "Kakegawa", "jpNagoya"),
        ShinkansenCorridorNode("hamamatsu", "浜松", "濱松", "Hamamatsu", "jpNagoya"),
        ShinkansenCorridorNode("toyohashi", "豊橋", "豐橋", "Toyohashi", "jpNagoya"),
        ShinkansenCorridorNode("mikawa-anjo", "三河安城", "三河安城", "Mikawa-Anjo", "jpNagoya"),
        ShinkansenCorridorNode("nagoya", "名古屋", "名古屋", "Nagoya", "jpNagoya"),
        ShinkansenCorridorNode("gifu-hashima", "岐阜羽島", "岐阜羽島", "Gifu-Hashima", "jpNagoya"),
        ShinkansenCorridorNode("maibara", "米原", "米原", "Maibara", "jpKansai"),
        ShinkansenCorridorNode("kyoto", "京都", "京都", "Kyoto", "jpKansai"),
        ShinkansenCorridorNode("shin-osaka", "新大阪", "新大阪", "Shin-Osaka", "jpKansai"),
        ShinkansenCorridorNode("shin-kobe", "新神戸", "新神戶", "Shin-Kobe", "jpKansai"),
        ShinkansenCorridorNode("nishi-akashi", "西明石", "西明石", "Nishi-Akashi", "jpSanyo"),
        ShinkansenCorridorNode("himeji", "姫路", "姬路", "Himeji", "jpSanyo"),
        ShinkansenCorridorNode("aioi", "相生", "相生", "Aioi", "jpSanyo"),
        ShinkansenCorridorNode("okayama", "岡山", "岡山", "Okayama", "jpSanyo"),
        ShinkansenCorridorNode("shin-kurashiki", "新倉敷", "新倉敷", "Shin-Kurashiki", "jpSanyo"),
        ShinkansenCorridorNode("fukuyama", "福山", "福山", "Fukuyama", "jpSanyo"),
        ShinkansenCorridorNode("shin-onomichi", "新尾道", "新尾道", "Shin-Onomichi", "jpSanyo"),
        ShinkansenCorridorNode("mihara", "三原", "三原", "Mihara", "jpSanyo"),
        ShinkansenCorridorNode("higashi-hiroshima", "東広島", "東廣島", "Higashi-Hiroshima", "jpSanyo"),
        ShinkansenCorridorNode("hiroshima", "広島", "廣島", "Hiroshima", "jpSanyo"),
        ShinkansenCorridorNode("shin-iwakuni", "新岩国", "新岩國", "Shin-Iwakuni", "fukuoka"),
        ShinkansenCorridorNode("tokuyama", "徳山", "德山", "Tokuyama", "fukuoka"),
        ShinkansenCorridorNode("shin-yamaguchi", "新山口", "新山口", "Shin-Yamaguchi", "fukuoka"),
        ShinkansenCorridorNode("asa", "厚狭", "厚狹", "Asa", "fukuoka"),
        ShinkansenCorridorNode("shin-shimonoseki", "新下関", "新下關", "Shin-Shimonoseki", "fukuoka"),
        ShinkansenCorridorNode("kokura", "小倉", "小倉", "Kokura", "fukuoka"),
        ShinkansenCorridorNode("hakata", "博多", "博多", "Hakata", "fukuoka"),
    )

    /** The corridor's train numbers of each service that reaches Hakata (iOS `ShinkansenTrainTemplate.all`). */
    private val hakataNumberRanges: Map<ShinkansenServiceClass, List<IntRange>> = mapOf(
        ShinkansenServiceClass.NOZOMI to listOf(1..59, 100..199),
        ShinkansenServiceClass.KODAMA to listOf(830..879),
        ShinkansenServiceClass.MIZUHO to listOf(600..619),
        ShinkansenServiceClass.SAKURA to listOf(540..579),
    )

    /** The corridor station a station's name is, in any of the three languages. */
    fun corridorNode(name: String): ShinkansenCorridorNode? =
        corridorNodes.firstOrNull { it.ja == name || it.zh == name || it.en == name }

    /** Its place along the corridor from Tokyo, `null` off the corridor. */
    fun corridorIndex(name: String): Int? = corridorNode(name)?.let { node -> corridorNodes.indexOf(node) }

    /** The corridor's region id the game's map region holds (Fukuoka is Kyushu's, Shin-Osaka Kansai's). */
    fun corridorRegion(region: AdvisorRailRegion?): String? = when (region) {
        AdvisorRailRegion.KYUSHU -> "fukuoka"
        AdvisorRailRegion.KANSAI -> "jpKansai"
        else -> null
    }

    /** Whether `trainNumber` may run `direction`: down odd, up even, from 1. */
    fun validateTrainNumberParity(trainNumber: Int, direction: BoardDirection): Boolean =
        trainNumber > 0 && trainNumber % 2 == direction.trainNumberParity

    /** iOS `Reader.number`: the `ordinal`-th train of a line, odd down, even up. */
    fun trainNumber(ordinal: Int, direction: BoardDirection): Int = ordinal * 2 + 2 - direction.trainNumberParity

    /**
     * iOS `Route.kind`: the service a whole-route run of a real line's
     * stopping pattern is, only where the game's Sanyo and through
     * schedules leave no doubt. [calls] are the stop indices it calls at, in
     * running order; a partial run or one with a set way is never named.
     */
    fun serviceKind(
        realLine: String,
        stopCount: Int,
        from: Int,
        to: Int,
        calls: List<Int>,
        hasWay: Boolean = false,
    ): ShinkansenServiceClass? {
        if (hasWay || kotlin.math.abs(to - from) != stopCount - 1) return null
        val ordered = if (to >= from) calls else calls.reversed()
        return when {
            realLine == SANYO_REAL_LINE && stopCount == 7 && ordered == listOf(0, 1, 2, 3, 4, 5, 6) ->
                ShinkansenServiceClass.KODAMA
            realLine == SANYO_REAL_LINE && stopCount == 7 && ordered == listOf(0, 1, 4, 6) ->
                ShinkansenServiceClass.NOZOMI
            realLine == KYUSHU_THROUGH_REAL_LINE && (
                (stopCount == 5 && ordered == listOf(0, 3, 4)) ||
                    (stopCount == 13 && ordered == listOf(0, 5, 11, 12)) ||
                    (stopCount == 13 && ordered == listOf(0, 1, 5, 9, 11, 12))
                ) -> ShinkansenServiceClass.MIZUHO
            realLine == KYUSHU_THROUGH_REAL_LINE && (
                (stopCount == 5 && ordered == listOf(0, 1, 2, 3, 4)) ||
                    (stopCount == 13 && ordered == listOf(0, 1, 5, 9, 10, 11, 12)) ||
                    (stopCount == 13 && ordered == listOf(0, 1, 2, 3, 4, 5, 9, 10, 11, 12))
                ) -> ShinkansenServiceClass.SAKURA
            else -> null
        }
    }

    /** iOS `Route.number(for:ordinal:direction:)`: the `ordinal`-th number of `kind` running `direction`. */
    fun serviceNumber(kind: ShinkansenServiceClass, ordinal: Int, direction: BoardDirection): Int? {
        val ranges = hakataNumberRanges[kind] ?: return null
        var remaining = ordinal
        for (range in ranges) {
            for (number in range) {
                if (!validateTrainNumberParity(number, direction)) continue
                if (remaining == 0) return number
                remaining -= 1
            }
        }
        return null
    }

    /** "06:05" for seconds from the start of day 0; past midnight wraps, a negative time counts back. */
    fun hhmm(seconds: Long): String {
        val minutes = ((seconds / 60L) % 1_440L + 1_440L) % 1_440L
        return twoDigits(minutes / 60L) + ":" + twoDigits(minutes % 60L)
    }

    private fun twoDigits(value: Long): String = if (value < 10L) "0$value" else "$value"

    /** iOS `ShinkansenDepartureBoardEngine.departure(scheduled:expected:nowSeconds:)`. */
    fun departure(scheduled: Long, expected: Long, nowSeconds: Long): BoardTiming {
        val delayMinutes = (maxOf(0L, expected - scheduled) / 60L).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
        val status = when {
            nowSeconds > expected -> BoardStatus.Departed
            expected - nowSeconds <= DEPARTING_WINDOW_SECONDS -> BoardStatus.Departing
            delayMinutes > 0 -> BoardStatus.Delayed(delayMinutes)
            else -> BoardStatus.OnTime
        }
        return BoardTiming(hhmm(scheduled), delayMinutes, status)
    }

    /** iOS `ShinkansenBoardStatus.badge(in:)`: "定刻", "誤點 5 分", "Departing"… */
    fun badge(status: BoardStatus, language: AdvisorLanguage): String = when (status) {
        BoardStatus.OnTime -> language.pick("On time", "準點", "定刻")
        is BoardStatus.Delayed -> language.pick(
            "Delayed ${status.minutes} min", "誤點 ${status.minutes} 分", "遅れ ${status.minutes}分",
        )
        BoardStatus.Departing -> language.pick("Departing", "發車中", "まもなく発車")
        BoardStatus.Departed -> language.pick("Departed", "已發車", "発車済")
    }

    /** iOS `ShinkansenBoardLexicon.trainNumberSuffix`. */
    fun trainNumberSuffix(language: AdvisorLanguage): String = language.pick("", "號", "号")
}

/** The station the board is asked for. */
data class DepartureBoardStation(
    val name: String,
    val closed: Boolean,
    val isDepot: Boolean,
    val isSignal: Boolean,
    /** Its platforms; a station of one names it on every row. */
    val platformCount: Int,
)

/** A call leaving the station: a train's next departure or an unsent run's. */
data class DepartureBoardCall(
    val id: String,
    val direction: BoardDirection,
    val number: Int,
    /** The Shinkansen service, `null` where the stopping pattern names none. */
    val kind: ShinkansenServiceClass? = null,
    /** A Japanese line or the corridor: Shinkansen words and corridor names. */
    val japanese: Boolean = false,
    /** It passes a stop or runs in the express lane. */
    val express: Boolean = false,
    /** The live train, `null` for a run not yet sent. */
    val trainId: Long? = null,
    val destinationName: String,
    val scheduledSeconds: Long,
    val expectedSeconds: Long,
    /** The platform's number from 1 when the route names it. */
    val platform: Int? = null,
)

/** One row of the LED board. */
data class DepartureBoardRow(
    val id: String,
    val direction: BoardDirection,
    val service: String,
    val trainNumber: Int,
    val numberText: String,
    val destination: String,
    val departureHHMM: String,
    val scheduledSeconds: Long,
    val expectedSeconds: Long,
    /** Seconds until it leaves, never below 0 (a departed train shows 0). */
    val secondsUntil: Long,
    val delayMinutes: Int,
    val platform: String,
    val platformKnown: Boolean,
    val status: BoardStatus,
    val statusText: String,
)

/** The board of one station, both directions. */
data class StationDepartureBoard(
    val title: String,
    val down: String,
    val up: String,
    val empty: String,
    val westbound: List<DepartureBoardRow>,
    val eastbound: List<DepartureBoardRow>,
) {
    fun rows(direction: BoardDirection): List<DepartureBoardRow> =
        if (direction == BoardDirection.WESTBOUND) westbound else eastbound

    /** iOS `initialDirection`: down unless only up has a departure. */
    val initialDirection: BoardDirection
        get() = if (westbound.isEmpty() && eastbound.isNotEmpty()) BoardDirection.EASTBOUND else BoardDirection.WESTBOUND
}

object StationDepartureBoardAdvisor {
    /**
     * The board, or `null` where iOS shows none: a closed station, a depot,
     * a signal, or a station with neither a high-speed line ([highSpeed])
     * nor the corridor ([corridor], a real Japanese map whose region holds
     * this station). [shinkansen]: one of its lines is a Japanese Shinkansen.
     */
    fun board(
        station: DepartureBoardStation,
        highSpeed: Boolean,
        shinkansen: Boolean,
        corridor: Boolean,
        calls: List<DepartureBoardCall>,
        nowSeconds: Long,
        language: AdvisorLanguage,
    ): StationDepartureBoard? {
        if (station.closed || station.isDepot || station.isSignal) return null
        if (!corridor && !highSpeed) return null
        val kept = calls.filter { call ->
            val until = call.expectedSeconds - nowSeconds
            until <= ShinkansenBoardRules.HORIZON_SECONDS &&
                nowSeconds - call.expectedSeconds <= ShinkansenBoardRules.DEPARTED_GRACE_SECONDS
        }
        return StationDepartureBoard(
            title = if (corridor || shinkansen) {
                language.pick("Shinkansen departures", "新幹線發車資訊", "新幹線の発車案内")
            } else {
                language.pick("High-speed rail departures", "高鐵發車資訊", "高速鉄道の発車案内")
            },
            down = language.pick("Downbound", "下行", "下り"),
            up = language.pick("Upbound", "上行", "上り"),
            empty = language.pick(
                "No departures in this direction in the next three hours.",
                "此方向未來三小時沒有班次。",
                "この方面は今後3時間、発車する列車がありません。",
            ),
            westbound = rows(kept, BoardDirection.WESTBOUND, station, nowSeconds, language),
            eastbound = rows(kept, BoardDirection.EASTBOUND, station, nowSeconds, language),
        )
    }

    private fun rows(
        calls: List<DepartureBoardCall>,
        direction: BoardDirection,
        station: DepartureBoardStation,
        nowSeconds: Long,
        language: AdvisorLanguage,
    ): List<DepartureBoardRow> = calls
        .filter { it.direction == direction }
        .sortedWith(compareBy<DepartureBoardCall>({ it.expectedSeconds }, { it.number }, { it.id }))
        .take(ShinkansenBoardRules.ROWS_PER_DIRECTION)
        .map { call ->
            val platform = if (station.platformCount == 1) 1 else call.platform
            row(call, platform, nowSeconds, language)
        }

    /** iOS `StationDepartureBoardAdvisor.row(call:destination:platform:now:language:)`. */
    fun row(call: DepartureBoardCall, platform: Int?, nowSeconds: Long, language: AdvisorLanguage): DepartureBoardRow {
        val timing = ShinkansenBoardRules.departure(call.scheduledSeconds, call.expectedSeconds, nowSeconds)
        val statusText = when (val status = timing.status) {
            is BoardStatus.Delayed -> language.pick(
                "Delayed +${status.minutes} min", "誤點 +${status.minutes} 分", "遅れ +${status.minutes}分",
            )
            BoardStatus.Departing -> language.pick("Departing soon", "即將發車", "まもなく発車")
            BoardStatus.Departed, BoardStatus.OnTime -> ShinkansenBoardRules.badge(status, language)
        }
        val name = when {
            call.kind != null -> call.kind.name(language)
            call.express -> language.pick("Express", "快車", "優等列車")
            call.japanese -> language.pick("Shinkansen", "新幹線", "新幹線")
            else -> language.pick("High-speed", "高鐵", "高速鉄道")
        }
        val number = call.number.toString()
        val suffix = ShinkansenBoardRules.trainNumberSuffix(language)
        val terminal = if (call.japanese) {
            ShinkansenBoardRules.corridorNode(call.destinationName)?.name(language) ?: call.destinationName
        } else {
            call.destinationName
        }
        return DepartureBoardRow(
            id = call.id,
            direction = call.direction,
            service = name,
            trainNumber = call.number,
            numberText = if (suffix.isEmpty()) number else "$number $suffix",
            destination = language.pick("To $terminal", "往 $terminal", "${terminal}行き"),
            departureHHMM = timing.hhmm,
            scheduledSeconds = call.scheduledSeconds,
            expectedSeconds = call.expectedSeconds,
            secondsUntil = maxOf(0L, call.expectedSeconds - nowSeconds),
            delayMinutes = timing.delayMinutes,
            platform = platform?.let { language.pick("Platform $it", "第 $it 月台", "${it}番線") }
                ?: language.pick("Platform pending", "月台未定", "番線未定"),
            platformKnown = platform != null,
            status = timing.status,
            statusText = statusText,
        )
    }
}
