package io.github.a91453.railwaygame

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.TreeMap
import kotlin.math.min

/*
 * Decision 2588: iOS's Lunar New Year event (`LunarNewYearEvent.swift`), from
 * New Year's Eve (the day before the year's first) to the Lantern Festival
 * (fourteen days after it) by the device's own date: 5 to 20 February in 2027.
 * Three missions and a badge for each, to be earned again each year; and the
 * days of two real lantern festivals, Taiwan's and Nagasaki's.
 *
 * Plain Kotlin with no Android in it. Nothing here is game state: the badges are
 * kept among the device's preferences ([LunarNewYearStore]) and never in a save.
 * The words are iOS's own, and change with the map being played, not with the
 * language: on the maps of Japan and Finland it is a small journey in February.
 */

/** The day [epochMillis] falls on in [zone]. */
private fun dayAt(epochMillis: Long, zone: ZoneId): LocalDate = Instant.ofEpochMilli(epochMillis).atZone(zone).toLocalDate()

/** A run of the device's days: `EventWindow`, [first] and [last] in it. */
internal data class EventWindow(val first: LocalDate, val last: LocalDate) {
    val year: Int get() = first.year

    /** Whether [epochMillis] falls in it: from the first moment of the first day to the last of the last in [zone]. */
    fun contains(epochMillis: Long, zone: ZoneId): Boolean = dayAt(epochMillis, zone) in first..last

    /** The dates, every language alike: "2/5–2/20". */
    val periodText: String get() = "${first.monthValue}/${first.dayOfMonth}–${last.monthValue}/${last.dayOfMonth}"
}

/** The event's calendar: `LunarNewYearEvent`. */
internal object LunarNewYearEventEngine {
    /** The Lunar New Year of real year [year], from the game's own table of lunar dates. */
    fun newYear(year: Int): LocalDate {
        val mmdd = TaiwanHolidaysEngine.lunarDates(ofRealYear = year.toLong())[0]
        return LocalDate.of(year, mmdd / 100, mmdd % 100)
    }

    /** Year [year]'s event: New Year's Eve to the Lantern Festival. */
    fun window(year: Int): EventWindow = newYear(year).let { EventWindow(it.minusDays(1), it.plusDays(14)) }

    /** The event [epochMillis] falls in, or `null` outside one. */
    fun windowAt(epochMillis: Long, zone: ZoneId): EventWindow? =
        window(dayAt(epochMillis, zone).year).takeIf { it.contains(epochMillis, zone) }

    /**
     * Whether the event is on at [epochMillis]. From 2028 on some years' begins
     * before the opening festival ends: both are on then, each with its own
     * missions and its own records.
     */
    fun isOn(epochMillis: Long, zone: ZoneId): Boolean = windowAt(epochMillis, zone) != null

    /** Whether its decorations show: during the event, unless the player switched the festive decorations off. */
    fun showsDecorations(epochMillis: Long, zone: ZoneId, switchedOn: Boolean): Boolean = switchedOn && isOn(epochMillis, zone)
}

/** A real lantern festival beside a map's railways, in the year its organiser has given dates for: `LanternFestival`. */
internal enum class LanternFestival(
    val id: String,
    val window: EventWindow,
    /** The map it is on. */
    val map: Map3DScenicMapID,
    /** The landmark of the 3D map it is held beside, if any. */
    val landmarkId: String?,
    /** The card's words; `null` for a festival only the station master speaks of. */
    val card: LanternFestivalCard?,
) {
    /** Taiwan's of 2027, beside Miaoli's high-speed station. */
    TAIWAN_2027(
        "taiwan2027", EventWindow(LocalDate.of(2027, 2, 20), LocalDate.of(2027, 3, 7)),
        Map3DScenicMapID.TAIWAN, "tw-station-hsr-miaoli",
        LanternFestivalCard(
            title = TrilingualLabel("The 2027 Taiwan Lantern Festival is in Miaoli", "2027 台灣燈會在苗栗", "2027年の台湾ランタンフェスティバルは苗栗で"),
            detail = TrilingualLabel(
                "From 20 February to 7 March, the lanterns are right beside Miaoli's high-speed station. If a line of yours goes there, have a look at the station at night.",
                "2 月 20 日到 3 月 7 日，燈會就在苗栗的高鐵站旁邊。有路線經過那裡的話，晚上去看看車站。",
                "2月20日から3月7日まで、ランタンは苗栗の高速鉄道駅のすぐそば。路線が通っていたら、夜の駅をのぞいてみてください。",
            ),
            photoHint = TrilingualLabel(
                "Shoot from the front of the station, with the white sun louvres and the platforms' long roofs in one frame. After dark the platform columns light up.",
                "從站前往車站拍，把白色的遮陽百葉和月台的長屋頂放進同一張。入夜後月台的柱子會亮燈。",
                "駅前から、白い日よけルーバーとホームの長い屋根を1枚に収めて。夜になるとホームの柱に灯りがともります。",
            ),
            postcardTitle = TrilingualLabel("Miaoli's High-Speed Station in Lantern Season", "苗栗的高鐵站・燈會季", "苗栗の高速鉄道駅・ランタンの季節"),
            postcardDetail = TrilingualLabel(
                "The 2027 Taiwan Lantern Festival is held beside this station, lit on the evening of 20 February and running until 7 March.",
                "2027 年的台灣燈會在這座車站旁舉行，2 月 20 日晚上點燈，到 3 月 7 日。",
                "2027年の台湾ランタンフェスティバルはこの駅のそばで開催。2月20日の夜に点灯、3月7日まで。",
            ),
        ),
    ),

    /** Nagasaki's of 2027, in the city's streets. */
    NAGASAKI_2027(
        "nagasaki2027", EventWindow(LocalDate.of(2027, 2, 5), LocalDate.of(2027, 2, 21)),
        Map3DScenicMapID.FUKUOKA, null, null,
    ),
    ;

    companion object {
        /** The festival on at [epochMillis] on [map], or `null`: none on another map. */
        fun on(epochMillis: Long, zone: ZoneId, map: Map3DScenicMapID?): LanternFestival? =
            entries.firstOrNull { it.map == map && it.window.contains(epochMillis, zone) }
    }
}

/** A lantern festival's words: the seasonal card's, the hint for a photo of the station and the postcard's. */
internal data class LanternFestivalCard(
    val title: TrilingualLabel,
    val detail: TrilingualLabel,
    val photoHint: TrilingualLabel,
    val postcardTitle: TrilingualLabel,
    val postcardDetail: TrilingualLabel,
)

/** How the event is spoken of on a map: `LunarNewYearVoice`. */
internal enum class LunarNewYearVoice(val title: TrilingualLabel) {
    /** Going home for the New Year: Taiwan's and Hong Kong's maps. */
    HOMECOMING(TrilingualLabel("Homeward for the New Year", "新春返鄉", "新春の里帰り")),

    /** A small journey in February, no New Year in it: the maps of Japan and Finland, and a map of no real place. */
    FEBRUARY(TrilingualLabel("A Little February Journey", "二月的小旅行", "二月のちいさな旅")),
    ;

    /** The news of [mission]'s badge. */
    fun news(mission: LunarNewYearMission, language: AdvisorLanguage): String {
        val name = title.text(language)
        val done = mission.title.text(language)
        val badge = mission.badge.text(language)
        return language.pick(
            "$name: $done done. Badge earned: $badge.",
            "$name：完成「$done」，獲得徽章「$badge」。",
            "$name：「$done」達成。バッジ「$badge」を獲得しました。",
        )
    }

    companion object {
        /** The voice of [map], `null` for a map of no real place. */
        fun of(map: Map3DScenicMapID?): LunarNewYearVoice = when (map) {
            Map3DScenicMapID.TAIWAN, Map3DScenicMapID.HONG_KONG -> HOMECOMING
            Map3DScenicMapID.FUKUOKA, Map3DScenicMapID.KANSAI, Map3DScenicMapID.ROVANIEMI, null -> FEBRUARY
        }
    }
}

/** What the three missions read, all of it now or yesterday, so every player starts alike: `LunarNewYearFacts`. */
internal data class LunarNewYearFacts(
    /** Trains of the lines running to time at once ([TrainsOnTimeLook]), counted no further than the mission asks. */
    val trainsOnTime: Long = 0,
    /** The real stations passengers got on or off at yesterday, each place once; a map of no real place, its own stations. */
    val stationsVisited: Long = 0,
    /** The game's time of day, in minutes ([minuteOfDay]). */
    val minuteOfDay: Int = 12 * 60,
    /** Whether the player just took a photo of a landmark in the 3D map. */
    val photographedLandmark: Boolean = false,
) {
    /** Whether the lamps are lit: from 18:00 until 06:00. */
    val isNight: Boolean get() = minuteOfDay >= NIGHT_STARTS || minuteOfDay < NIGHT_ENDS

    companion object {
        const val NIGHT_STARTS = 18 * 60
        const val NIGHT_ENDS = 6 * 60

        /** The minute of the day game second [second] falls in. */
        fun minuteOfDay(second: Long): Int = (Math.floorMod(second, 86_400L) / 60).toInt()
    }
}

/** One of the event's missions, in iOS's order. [id] is iOS's own, and what the badge is kept by. */
internal enum class LunarNewYearMission(
    val id: String,
    val title: TrilingualLabel,
    val how: TrilingualLabel,
    /** The badge the mission gives. */
    val badge: TrilingualLabel,
    /** What is said as its badge is earned. */
    val cheer: TrilingualLabel,
) {
    HOMEWARD(
        "homeward",
        title = TrilingualLabel("Bring Everyone Home", "送大家回家", "みんなを家へ"),
        how = TrilingualLabel("Have 3 trains running on time at once.", "讓 3 班列車同時準點行駛。", "3本の列車を同時に定時で走らせる。"),
        badge = TrilingualLabel("Homeward Conductor", "返鄉列車長", "里帰りの車掌"),
        cheer = TrilingualLabel(
            "Every train on time, and the way home feels a little shorter.",
            "每一班都準點，回家的路就近了一點。",
            "どの列車も定時。家までの道が、少し近くなりました。",
        ),
    ),
    LANTERN(
        "lantern",
        title = TrilingualLabel("Lights After Dark", "入夜的燈", "夜の灯り"),
        how = TrilingualLabel(
            "Between 6 pm and 6 am game time, take a photo of a landmark on the 3D map.",
            "在遊戲時間晚上 6 點到早上 6 點之間，在 3D 地圖拍下一座地標。",
            "ゲーム内の夜6時から朝6時のあいだに、3Dマップでランドマークを1つ撮る。",
        ),
        badge = TrilingualLabel("Lantern Bearer", "提燈的人", "灯りを持つ人"),
        cheer = TrilingualLabel(
            "Someone is always waiting at the station at night. With the lights on, everyone finds the way.",
            "夜裡的站前也有人在等車，燈亮著，大家就找得到路。",
            "夜の駅前にも列車を待つ人がいます。灯りがあれば、みんな道に迷いません。",
        ),
    ),
    WANDER(
        "wander",
        title = TrilingualLabel("Five Stations to Visit", "五站走春", "5つの駅めぐり"),
        how = TrilingualLabel(
            "Have passengers get on or off at 5 real stations in one day.",
            "讓 5 座真實的車站一天內都有乘客上下車。",
            "実在する5つの駅で、1日のうちに乗り降りがあるようにする。",
        ),
        badge = TrilingualLabel("New Year Wanderer", "走春的人", "新春のそぞろ歩き"),
        cheer = TrilingualLabel(
            "People coming and going at five stations. A lively start to the year.",
            "五座車站都有人來來去去，這趟走春很熱鬧。",
            "5つの駅に人の行き来があります。にぎやかな年の始まりです。",
        ),
    ),
    ;

    fun isMetBy(facts: LunarNewYearFacts): Boolean = when (this) {
        HOMEWARD -> facts.trainsOnTime >= TRAINS_NEEDED
        LANTERN -> facts.photographedLandmark && facts.isNight
        WANDER -> facts.stationsVisited >= STATIONS_NEEDED
    }

    /** How far it has come, `null` for the one with nothing to count. */
    fun progressOf(facts: LunarNewYearFacts): OpeningProgress? = when (this) {
        HOMEWARD -> OpeningProgress(min(facts.trainsOnTime, TRAINS_NEEDED), TRAINS_NEEDED)
        LANTERN -> null
        WANDER -> OpeningProgress(min(facts.stationsVisited, STATIONS_NEEDED), STATIONS_NEEDED)
    }

    companion object {
        const val TRAINS_NEEDED = 3L
        const val STATIONS_NEEDED = 5L

        /** The line under the event's card. */
        val FOOTER = TrilingualLabel(
            "Do them in any order. Badges stay on this device, in every game.",
            "三件事不分先後。徽章留在這台裝置上，每一局都看得到。",
            "どの順番でもかまいません。バッジはこの端末に残り、どのゲームでも見られます。",
        )
    }
}

/**
 * How many trains of any line run to time at once: `LunarNewYearFacts.trainsOnTime`,
 * counted no further than [need]. As [OnTimeTrainLook], the trains themselves are
 * asked, at most [perLook] new ones a look; those found before are asked again
 * first, so a train counts only while it runs to time.
 */
internal class TrainsOnTimeLook(private val need: Int = LunarNewYearMission.TRAINS_NEEDED.toInt(), private val perLook: Int = 64) {
    private var from = 0
    private var found = emptyList<Long>()

    fun clear() {
        from = 0
        found = emptyList()
    }

    /**
     * One look at the first [count] trains of [trains3d], those out on the track.
     * [latenessOf] is how many seconds late a train runs, `null` for one of no
     * line or without a service.
     */
    fun look(trains3d: FloatArray, count: Int, latenessOf: (Long) -> Double?): Long {
        fun isOnTime(id: Long) = latenessOf(id)?.let { it <= OnTimeTrainLook.ON_TIME_SECONDS } == true
        val rows = FleetOverviewMath.rowCount(trains3d, count)
        val out = if (found.isEmpty()) emptySet() else (0 until rows).mapTo(HashSet()) { trainIdAt(trains3d, it) }
        val now = found.filterTo(ArrayList()) { it in out && isOnTime(it) }
        if (rows > 0) {
            val first = from % rows
            var asked = 0
            while (now.size < need && asked < min(perLook, rows)) {
                val id = trainIdAt(trains3d, (first + asked) % rows)
                asked += 1
                if (id !in now && isOnTime(id)) now += id
            }
            from = (first + asked) % rows
        }
        found = now
        return now.size.toLong()
    }
}

/** Where the badges are kept on the device: one text, and what the station master last told of. */
internal interface LunarNewYearStore {
    fun readRecords(): String?

    fun writeRecords(text: String)

    /** Keeps [text], which cannot be read, apart from the records: what comes next does not write over it. */
    fun setAside(text: String)

    /** The year of the last event told of: `LunarNewYearStationMaster.toldKey`. */
    fun readToldYear(): String?

    fun writeToldYear(year: String)

    /** The day an event's beginning was last told of, the opening festival's or this one's: `lastToldDayKey`. */
    fun readLastToldDay(): String?

    fun writeLastToldDay(day: String)
}

/** A [LunarNewYearStore] in memory, for tests and previews. */
internal class InMemoryLunarNewYearStore(
    var records: String? = null, var toldYear: String? = null, var lastToldDay: String? = null,
) : LunarNewYearStore {
    var damaged: String? = null
        private set

    override fun readRecords(): String? = records

    override fun writeRecords(text: String) {
        records = text
    }

    override fun setAside(text: String) {
        damaged = text
    }

    override fun readToldYear(): String? = toldYear

    override fun writeToldYear(year: String) {
        toldYear = year
    }

    override fun readLastToldDay(): String? = lastToldDay

    override fun writeLastToldDay(day: String) {
        lastToldDay = day
    }
}

/**
 * The badges the player earned each year: `LunarNewYearRecords`. Not a save, so a
 * new game keeps them, and a text that cannot be read is none earned. [earned] is
 * when each was, in epoch milliseconds, by "year.mission" ("2027.homeward").
 */
internal data class LunarNewYearRecords(val earned: Map<String, Long> = emptyMap()) {
    /** What an [earn] came to: the records after it, and the badges it gave. */
    data class Earning(val records: LunarNewYearRecords, val missions: List<LunarNewYearMission>)

    fun hasEarned(mission: LunarNewYearMission, year: Int): Boolean = key(year, mission) in earned

    /** The year's badges, in the missions' order. */
    fun badges(year: Int): List<LunarNewYearMission> = LunarNewYearMission.entries.filter { hasEarned(it, year) }

    fun hasAllBadges(year: Int): Boolean = badges(year).size == LunarNewYearMission.entries.size

    /** Earns every badge [facts] meet that is not earned yet this year, while the event is on at [epochMillis], and keeps it in [store]. */
    fun earn(facts: LunarNewYearFacts, epochMillis: Long, zone: ZoneId, store: LunarNewYearStore): Earning {
        val year = LunarNewYearEventEngine.windowAt(epochMillis, zone)?.year ?: return Earning(this, emptyList())
        val new = LunarNewYearMission.entries.filter { !hasEarned(it, year) && it.isMetBy(facts) }
        if (new.isEmpty()) return Earning(this, emptyList())
        return Earning(LunarNewYearRecords(earned + new.associate { key(year, it) to epochMillis }).saved(store), new)
    }

    /**
     * Writes these after adding what [store] holds now, the earlier moment where
     * both have one. What a newer version of the game wrote is left as it is.
     */
    private fun saved(store: LunarNewYearStore): LunarNewYearRecords {
        var all = this
        store.readRecords()?.let { text ->
            val stored = decode(text)
            when {
                stored == null -> store.setAside(text)
                stored.version > VERSION -> return this
                else -> all = LunarNewYearRecords(
                    (earned.keys + stored.earned.keys).associateWith { id ->
                        min(earned[id] ?: Long.MAX_VALUE, stored.earned[id] ?: Long.MAX_VALUE)
                    },
                )
            }
        }
        store.writeRecords(all.encoded())
        return all
    }

    private fun encoded(): String = MultiRegionJson.encode(
        MultiRegionJson.obj(
            "version" to MultiRegionJson.number(VERSION),
            "earned" to JsonValue.Object(TreeMap(earned).mapValues { MultiRegionJson.number(it.value) }),
        ),
    )

    private class Stored(val version: Long, val earned: Map<String, Long>)

    companion object {
        const val VERSION = 1L

        fun key(year: Int, mission: LunarNewYearMission): String = "$year.${mission.id}"

        fun read(store: LunarNewYearStore): LunarNewYearRecords {
            val stored = store.readRecords()?.let(::decode)?.takeIf { it.version <= VERSION }
            return LunarNewYearRecords(stored?.earned.orEmpty())
        }

        /** `null` for a text that is not the records of any version. */
        private fun decode(text: String): Stored? {
            val all = MiniJson.parse(text) as? JsonValue.Object ?: return null
            val version = all.long("version") ?: return null
            val earned = all.obj("earned")?.members ?: return null
            return Stored(version, earned.mapValues { (it.value as? JsonValue.Number ?: return null).value })
        }
    }
}

/**
 * The station master's part: it says once a year that the event has begun, and
 * has a word for how many missions are left. `LunarNewYearStationMaster`.
 */
internal object LunarNewYearStationMaster {
    /** What it says as the event begins, with the [year] and the [day] to keep once it is said. */
    data class Opening(val year: String, val day: String, val words: TrilingualLabel)

    /** The day [epochMillis] falls on: "2028-1-25". */
    fun dayKey(epochMillis: Long, zone: ZoneId): String =
        dayAt(epochMillis, zone).let { "${it.year}-${it.monthValue}-${it.dayOfMonth}" }

    /**
     * The opening to say at [epochMillis] on [map], if this year's event was not
     * told of yet ([told], the year last told of). While the opening festival is
     * on too, its own comes first ([openingTold], the year of it last told of),
     * and this one a day after ([lastToldDay], the day either was last told of).
     */
    fun opening(
        epochMillis: Long, zone: ZoneId, told: String?, openingTold: String?, lastToldDay: String?, map: Map3DScenicMapID?,
    ): Opening? {
        val window = LunarNewYearEventEngine.windowAt(epochMillis, zone) ?: return null
        if (told == window.year.toString()) return null
        val day = dayKey(epochMillis, zone)
        if (OpeningEventEngine.announcement(epochMillis, zone, openingTold) != null || lastToldDay == day) return null
        return Opening(window.year.toString(), day, words(window, epochMillis, zone, map))
    }

    /** The opening's words: the day the event ends is the year's own, and Nagasaki's lanterns are spoken of on its map while they are up. */
    private fun words(window: EventWindow, epochMillis: Long, zone: ZoneId, map: Map3DScenicMapID?): TrilingualLabel {
        val month = window.last.monthValue
        val day = window.last.dayOfMonth
        val monthName = if (month == 1) "January" else if (month == 2) "February" else "March"
        val english = "Three small things until $day $monthName, no hurry."
        val chinese = "$month 月 $day 日前有三件小事，慢慢來。"
        val japanese = "${month}月${day}日まで、小さなお願いが3つ。ごゆっくり。"
        return when (LunarNewYearVoice.of(map)) {
            LunarNewYearVoice.HOMECOMING -> TrilingualLabel(
                "Everyone is heading home for the New Year. $english", "大家要回家過年了。$chinese", "みんなが里帰りする季節です。$japanese",
            )
            LunarNewYearVoice.FEBRUARY -> {
                val isFebruary = dayAt(epochMillis, zone).monthValue == 2
                val lanterns = LanternFestival.on(epochMillis, zone, map) == LanternFestival.NAGASAKI_2027
                TrilingualLabel(
                    (if (isFebruary) "It is February, and still cold out. " else "It is still cold out. ") + english +
                        if (lanterns) " Nagasaki's streets are hung with lanterns these days. A good time for a walk." else "",
                    (if (isFebruary) "二月了，外面還很冷。" else "外面還很冷。") + chinese +
                        if (lanterns) "這些天長崎的街上掛滿了燈籠，出門走走也很好。" else "",
                    (if (isFebruary) "2月になりました。" else "") + "まだ寒い日が続きます。" + japanese +
                        if (lanterns) "この時期、長崎の街はランタンでいっぱい。散歩にもいい季節です。" else "",
                )
            }
        }
    }

    /** Its word with [left] missions to go on [map]: none while nothing is done yet, the thanks at 0. */
    fun word(left: Int, map: Map3DScenicMapID?): TrilingualLabel? = when (LunarNewYearVoice.of(map)) {
        LunarNewYearVoice.HOMECOMING -> when (left) {
            2 -> TrilingualLabel(
                "More people are carrying New Year shopping through the stations. Two small things left, whenever you like.",
                "車站裡提著年貨的人變多了。還有兩件小事，想做再做。",
                "駅には正月の買い物袋を持った人が増えてきました。残りは2つ。気が向いたときにどうぞ。",
            )
            1 -> TrilingualLabel(
                "Just one small thing left. No rush, there are a few days after New Year too.",
                "只剩一件小事了，不急，過完年也還有幾天。",
                "残りはひとつだけ。急がなくて大丈夫、お正月のあとも少しあります。",
            )
            0 -> TrilingualLabel(
                "All three done. Thank you for getting everyone home safely. On the night of the Lantern Festival, look up at the lights.",
                "三件都做完了，謝謝你把大家平安送回家。元宵那晚，記得抬頭看看燈。",
                "3つとも完了です。みんなを無事に家まで送ってくれて、ありがとう。元宵の夜は、灯りを見上げてみてください。",
            )
            else -> null
        }
        LunarNewYearVoice.FEBRUARY -> when (left) {
            2 -> TrilingualLabel(
                "The wind on the platforms is still cold. Two small things left, whenever you like.",
                "月台上的風還是很冷。還有兩件小事，想做再做。",
                "ホームの風はまだ冷たいですね。残りは2つ。気が向いたときにどうぞ。",
            )
            1 -> TrilingualLabel("Just one small thing left. No rush.", "只剩一件小事了，不急。", "残りはひとつだけ。急がなくて大丈夫です。")
            0 -> TrilingualLabel(
                "All three done. Thank you. However cold it gets, the trains still come on time.",
                "三件都做完了，謝謝你。天氣再冷，車還是準時來。",
                "3つとも完了です。ありがとう。どんなに寒くても、列車は時間どおりに来ます。",
            )
            else -> null
        }
    }
}
