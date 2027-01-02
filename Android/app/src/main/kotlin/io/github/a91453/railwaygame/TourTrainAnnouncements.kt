package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2584: the welcome a sightseeing or night train shows as it leaves
 * its first station (iOS `TourTrainAnnouncements.swift`, ported one to one).
 * It is words on the screen only: no recording has these sentences, so what
 * is heard ([CabAnnouncerEngine]) stays as it was. Pure Kotlin.
 */

/** The trains with a welcome of their own. */
enum class TourTrain(val rawValue: String, val greeting: SeasonalTourismText) {
    BLUE_TRAIN(
        "blueTrain",
        SeasonalTourismText(
            "Welcome aboard the Blue Train. The windows open, so enjoy the sea breeze.",
            "歡迎搭乘藍皮解憂號。這列車的車窗可以打開，海風來了，請坐穩。",
            "藍皮解憂号へようこそ。この列車は窓が開きます。潮風をお楽しみください。",
        ),
    ),
    HAI_FENG(
        "haiFeng",
        SeasonalTourismText(
            "Welcome aboard the Sea Breeze. Take in the coast through the wide windows.",
            "歡迎搭乘海風號。接下來的海岸，請從大片車窗慢慢看。",
            "海風号へようこそ。この先の海岸を、大きな窓からごゆっくりご覧ください。",
        ),
    ),
    SHAN_LAN(
        "shanLan",
        SeasonalTourismText(
            "Welcome aboard the Mountain Mist. Mountains line both sides of the valley.",
            "歡迎搭乘山嵐號。沿著花東縱谷，兩側都是山。",
            "山嵐号へようこそ。花東縦谷を走ります。左右に山並みが続きます。",
        ),
    ),
    ASO_BOY(
        "asoBoy",
        SeasonalTourismText(
            "Welcome aboard the Aso Boy. The mountains of Aso lie ahead.",
            "歡迎搭乘阿蘇男孩號。前方就是阿蘇的山。",
            "あそぼーい！へようこそ。この先、阿蘇の山々が見えてきます。",
        ),
    ),
    FINLAND_NIGHT(
        "finlandNight",
        SeasonalTourismText(
            "Welcome aboard the night train. We wish you a good night.",
            "歡迎搭乘夜車。祝您一夜好眠。",
            "夜行列車へようこそ。どうぞごゆっくりお休みください。",
        ),
    ),
    ;

    fun greeting(language: AdvisorLanguage): String = greeting.text(language)

    companion object {
        /** The sets (iOS `Map3DTrainSet.key`) drawn as each. */
        val BY_SET_KEY: Map<String, TourTrain> = mapOf(
            "BLUE" to BLUE_TRAIN,
            "HAIFENG" to HAI_FENG,
            "SHANLAN" to SHAN_LAN,
            "kyushuAsoboy" to ASO_BOY,
            "finlandNight" to FINLAND_NIGHT,
            "finlandNightSr3" to FINLAND_NIGHT,
        )
    }
}

/** Which train has a welcome, and when it is shown. */
object TourTrainAnnouncements {
    /** How long the welcome stays on the screen, in real seconds. */
    const val CAPTION_SECONDS: Long = 8

    /** How far from its listed time, in seconds, a departure of [DEPARTURES] may be and still be that run. */
    const val DEPARTURE_TOLERANCE_SECONDS: Long = 300

    private const val DAY = 86_400L

    /** A run known by its timetable: its first station, the next one it calls at and its departure's second of the day. */
    data class Departure(val tour: TourTrain, val from: String, val next: String, val second: Long)

    /** The ASO BOY! and the evening night trains of the bundled timetables. */
    val DEPARTURES: List<Departure> = listOf(
        Departure(TourTrain.ASO_BOY, "熊本", "新水前寺", 35_820),
        Departure(TourTrain.ASO_BOY, "宮地", "阿蘇", 43_320),
        Departure(TourTrain.FINLAND_NIGHT, "凱米耶爾維", "米西", 68_400),
        Departure(TourTrain.FINLAND_NIGHT, "羅瓦涅米", "穆羅拉", 60_360),
        Departure(TourTrain.FINLAND_NIGHT, "羅瓦涅米", "穆羅拉", 64_320),
        Departure(TourTrain.FINLAND_NIGHT, "羅瓦涅米", "穆羅拉", 75_600),
    )

    /** Whether `second` of the day is late enough to wish a good night: from 16:00 until 04:00. */
    fun isNight(second: Long): Boolean = secondOfDay(second).let { it >= 57_600 || it < 14_400 }

    fun secondOfDay(second: Long): Long = (second % DAY + DAY) % DAY

    /** The welcome of a train drawn as `setKey` that leaves its first station at `second` of the day. */
    fun tour(setKey: String, leavingAt: Long): TourTrain? {
        val tour = TourTrain.BY_SET_KEY[setKey] ?: return null
        return if (tour == TourTrain.FINLAND_NIGHT && !isNight(leavingAt)) null else tour
    }

    /** The run of [DEPARTURES] that leaves `from` for `next` at `second` of the day. */
    fun tour(from: String, next: String, leavingAt: Long): TourTrain? {
        val second = secondOfDay(leavingAt)
        return DEPARTURES.firstOrNull {
            it.from == from && it.next == next && abs(it.second - second) <= DEPARTURE_TOLERANCE_SECONDS
        }?.tour
    }
}

/** The welcome on the screen; [departedAt]: the game second of the departure it was shown for. */
data class TourTrainGreeting(val tour: TourTrain, val trainId: Long, val departedAt: Long)

/**
 * Watches the train followed and says when its welcome is shown: as it sets
 * off from its trip's first station at real time, once a trip. A player who
 * drives gets none. iOS reads the trip from `GameWorld`; Android, which has
 * no Kotlin `GameWorld`, sees the train leave a station, and takes the trip's
 * start from the listed departures, or from the ends of a line whose trains
 * the player dressed as a sightseeing train.
 */
class TourTrainGreetingTracker {
    private var previous: TrainFollowState? = null
    private val greetedAt = HashMap<Long, Long>()

    /** What is on the screen now. */
    var shown: TourTrainGreeting? = null
        private set

    /** Takes it off the screen: its time is over. */
    fun clear() {
        shown = null
    }

    /**
     * One look at the train followed ([followed]; `null` for none). [wornSetKey]
     * is the set the player dressed its line as, [lineEnds] the stations that
     * line's trips start from (`null` while not known).
     */
    fun observe(
        followed: TrainFollowState?,
        nowGameSeconds: Long?,
        speed: Speed,
        isDriving: Boolean,
        stations: List<StationPlace>,
        wornSetKey: String?,
        lineEnds: Set<Int>?,
    ): TourTrainGreeting? {
        val before = previous
        previous = followed
        if (followed == null || nowGameSeconds == null || isDriving || followed.isDeadheading ||
            speed == Speed.PAUSED || speed.tenthsPerTick > Speed.X1.tenthsPerTick
        ) {
            shown = null
            return null
        }
        if (shown?.trainId != followed.trainId) shown = null
        val departed = before != null && before.trainId == followed.trainId &&
            before.isWaitingAtStation && !followed.isWaitingAtStation && followed.isTravelling
        if (!departed) {
            if (followed.isWaitingAtStation) shown = null
            return shown
        }
        shown = null
        val from = before.currentStationIndex
        val scheduled = nowGameSeconds - maxOf(0L, followed.latenessSeconds)
        val tour = if (wornSetKey != null) {
            if (lineEnds != null && from in lineEnds) TourTrainAnnouncements.tour(wornSetKey, scheduled) else null
        } else {
            val fromName = stations.firstOrNull { it.index == from }?.name
            val nextName = stations.firstOrNull { it.index == followed.nextStationIndex }?.name
            if (fromName != null && nextName != null) TourTrainAnnouncements.tour(fromName, nextName, scheduled) else null
        } ?: return null
        // The same trip again: the train held at the platform it had just left.
        val last = greetedAt[followed.trainId]
        if (last != null && abs(nowGameSeconds - last) <= TourTrainAnnouncements.DEPARTURE_TOLERANCE_SECONDS) return null
        greetedAt[followed.trainId] = nowGameSeconds
        shown = TourTrainGreeting(tour, followed.trainId, nowGameSeconds)
        return shown
    }

    companion object {
        /** The stations a line's trips start from: both ends, or a ring's first. */
        fun lineEnds(stops: List<Int>?, isRing: Boolean): Set<Int>? {
            if (stops.isNullOrEmpty()) return null
            return if (isRing) setOf(stops.first()) else setOf(stops.first(), stops.last())
        }
    }
}
