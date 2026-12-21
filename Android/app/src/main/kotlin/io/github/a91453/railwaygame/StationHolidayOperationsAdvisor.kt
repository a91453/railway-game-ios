package io.github.a91453.railwaygame

/**
 * Decision 1729 (iOS decision 1622): a station's weekend and holiday
 * forecast for one passenger line, never a dispatch command. The occasion
 * (today's holiday or weekend, or the nearest holiday through day seven) is
 * read from the game's calendar ([GameHolidayCalendar]); decision 1527's
 * engine ([MultiRegionHolidayMultiplierEngine]) sizes the extra trains, the
 * dwell and the last train. iOS's reading of the world (`advisory(world:)`,
 * `primaryService`) is the Android presenter's; this object is the rest of
 * iOS `StationHolidayOperationsAdvisor`, line for line, with its three
 * languages' text.
 */
data class StationHolidayAdvisory(val title: String, val service: String, val operations: String)

object StationHolidayOperationsAdvisor {
    /** iOS `ServiceLine.minimumHeadwayMinutes`. */
    const val MINIMUM_HEADWAY_MINUTES: Int = 2

    private const val MINUTES_PER_DAY = 1_440
    private const val SECONDS_PER_MINUTE = 60

    /** One direction over the service day. Empty section times mean double track. */
    data class Service(
        val name: String,
        val serviceClass: MultiRegionHolidayServiceClass,
        val baseTrains: Int,
        val firstMinute: Int,
        val lastMinute: Int,
        val singleTrackSeconds: List<Int>,
        val spareConsists: Int,
        val turnbackSlots: Int,
        val loadPermille: Int,
        val stops: Int,
    )

    /** What the day is. */
    sealed interface Occasion {
        data class Holiday(val kind: HolidayKind) : Occasion
        data object NewYearsEve : Occasion
        data object LunarEve : Occasion
        data object Obon : Occasion
        data object Weekend : Occasion

        fun title(language: AdvisorLanguage): String = when (this) {
            is Holiday -> kind.title(language)
            NewYearsEve -> language.pick("New Year’s Eve", "跨年", "大晦日")
            LunarEve -> language.pick("Lunar New Year’s Eve", "除夕", "旧正月の大晦日")
            Obon -> language.pick("Obon", "盂蘭盆節", "お盆")
            Weekend -> language.pick("Weekend", "週末", "週末")
        }
    }

    data class Event(
        val region: MultiRegionHolidayRegion,
        val mode: MultiRegionHolidayMode,
        val occasion: Occasion,
        val daysAhead: Long,
    )

    /** The holiday region of a map; Kyushu takes Tokyo's Japanese intercity profile, Rovaniemi none. */
    fun region(map: AdvisorRailRegion): MultiRegionHolidayRegion? = when (map) {
        AdvisorRailRegion.TAIWAN -> MultiRegionHolidayRegion.TAIWAN
        AdvisorRailRegion.HONG_KONG -> MultiRegionHolidayRegion.HONG_KONG
        AdvisorRailRegion.KANSAI -> MultiRegionHolidayRegion.KANSAI
        AdvisorRailRegion.KYUSHU -> MultiRegionHolidayRegion.TOKYO
        AdvisorRailRegion.ROVANIEMI -> null
    }

    /** iOS `RailDiscoveryRegion.countryCode`: whose calendar the map keeps. */
    fun countryCode(map: AdvisorRailRegion): String = when (map) {
        AdvisorRailRegion.TAIWAN -> "TW"
        AdvisorRailRegion.KYUSHU, AdvisorRailRegion.KANSAI -> "JP"
        AdvisorRailRegion.HONG_KONG -> "HK"
        AdvisorRailRegion.ROVANIEMI -> "FI"
    }

    /**
     * Today's occasion or the nearest one through day seven. GameCore's
     * calendar gives the movable Taiwan runs, substitute days included; Hong
     * Kong's calendar is read a day further to find the lunar eve.
     */
    fun event(region: MultiRegionHolidayRegion, todayDay: Long, holidays: List<HolidayRun>): Event? {
        for (offset in 0..GameHolidayCalendar.HOLIDAY_NOTICE) {
            val day = todayDay + offset
            val date = GameHolidayCalendar.dateOfDay(day)
            val run = holidays.filter { it.isActive(day) }.maxByOrNull { it.boost }
            val mode: MultiRegionHolidayMode
            val occasion: Occasion
            if (date.month == 12 && date.day == 31) {
                occasion = Occasion.NewYearsEve
                mode = when (region) {
                    MultiRegionHolidayRegion.TAIWAN -> MultiRegionHolidayMode.TW_THREE_DAY_HOLIDAY
                    MultiRegionHolidayRegion.HONG_KONG -> MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT
                    MultiRegionHolidayRegion.TOKYO -> MultiRegionHolidayMode.TOKYO_MAJOR_EVENT_SURGE
                    MultiRegionHolidayRegion.KANSAI -> MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL
                }
            } else if (region == MultiRegionHolidayRegion.HONG_KONG &&
                holidays.any { it.holiday.kind == HolidayKind.SPRING_FESTIVAL && it.start == day + 1 }
            ) {
                occasion = Occasion.LunarEve
                mode = MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT
            } else if ((region == MultiRegionHolidayRegion.TOKYO || region == MultiRegionHolidayRegion.KANSAI) &&
                date.month == 8 && date.day in 13..16
            ) {
                occasion = Occasion.Obon
                mode = if (region == MultiRegionHolidayRegion.TOKYO) {
                    MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK
                } else {
                    MultiRegionHolidayMode.WEEKEND_REGULAR
                }
            } else if (run != null) {
                val kind = run.holiday.kind
                occasion = Occasion.Holiday(kind)
                mode = when {
                    region == MultiRegionHolidayRegion.TAIWAN && kind == HolidayKind.SPRING_FESTIVAL ->
                        MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR
                    region == MultiRegionHolidayRegion.TAIWAN -> MultiRegionHolidayMode.TW_THREE_DAY_HOLIDAY
                    region == MultiRegionHolidayRegion.HONG_KONG && kind == HolidayKind.SPRING_FESTIVAL && day == run.start ->
                        MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT
                    region == MultiRegionHolidayRegion.HONG_KONG && kind == HolidayKind.MID_AUTUMN ->
                        MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT
                    region == MultiRegionHolidayRegion.TOKYO &&
                        (kind == HolidayKind.GOLDEN_WEEK || kind == HolidayKind.NEW_YEAR) ->
                        MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK
                    region == MultiRegionHolidayRegion.KANSAI && kind == HolidayKind.NEW_YEAR ->
                        MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL
                    else -> MultiRegionHolidayMode.WEEKEND_REGULAR
                }
            } else if (offset == 0L && GameHolidayCalendar.isWeekend(day)) {
                occasion = Occasion.Weekend
                mode = MultiRegionHolidayMode.WEEKEND_REGULAR
            } else {
                continue
            }
            if (!MultiRegionHolidayMultiplierEngine.modeApplies(mode, region)) continue
            return Event(region, mode, occasion, offset)
        }
        return null
    }

    /**
     * The event of the map [map] on game day [todayDay]: the map's country's
     * calendar at the standard level, whatever the world's disruptions are
     * set to (as iOS); `null` for a map with no holiday region.
     */
    fun event(map: AdvisorRailRegion, todayDay: Long): Event? {
        val region = region(map) ?: return null
        val holidays = GameHolidayCalendar.runs(countryCode(map), todayDay, todayDay + GameHolidayCalendar.HOLIDAY_NOTICE + 1)
        return event(region, todayDay, holidays)
    }

    /** The forecast of [service] on [event], or `null` when the engine has no displayable answer. */
    fun advisory(event: Event, service: Service, language: AdvisorLanguage): StationHolidayAdvisory? {
        val input = MultiRegionHolidayCaseInput(
            region = event.region,
            mode = event.mode,
            serviceClass = service.serviceClass,
            trackKind = if (service.singleTrackSeconds.isEmpty()) {
                MultiRegionHolidayTrackKind.DOUBLE_TRACK
            } else {
                MultiRegionHolidayTrackKind.SINGLE_TRACK
            },
            signalledHeadwaySec = MINIMUM_HEADWAY_MINUTES * SECONDS_PER_MINUTE,
            singleTrackSectionRunSec = service.singleTrackSeconds,
            windowSec = (service.lastMinute - service.firstMinute) * 60,
            baseTrains = service.baseTrains,
            baseLoadPermille = service.loadPermille,
            spareConsistsAvailable = service.spareConsists,
            neighborLoanConsists = 0,
            terminalTurnbackSlots = service.turnbackSlots,
            affectedStops = service.stops,
            lastTrainMinute = service.lastMinute,
            firstTrainMinute = service.firstMinute,
        )
        // The engine returns its audited key=value record; every shown field
        // is required, so no error or raw token reaches the player.
        val fields = HashMap<String, String>()
        for (token in MultiRegionHolidayMultiplierEngine.evaluate(input).split(' ')) {
            val pair = token.split('=', limit = 2)
            if (pair.size == 2) fields[pair[0]] = pair[1]
        }
        val rule = MultiRegionHolidayMultiplierRegistry.modeRule(event.mode) ?: return null
        val multiplier = fields["ridership"]?.toIntOrNull() ?: return null
        val planned = fields["planned"]?.toIntOrNull() ?: return null
        val requested = fields["requested"]?.toIntOrNull() ?: return null
        val granted = fields["granted"]?.toIntOrNull() ?: return null
        val limit = fields["bottleneck"]?.let { MultiRegionHolidayBottleneck.of(it) } ?: return null
        val dwell = fields["dwell"]?.dropLast(1)?.toIntOrNull() ?: return null
        val window = fields["window"]?.toIntOrNull() ?: return null

        val days = event.daysAhead
        val whenText = if (days == 0L) {
            language.pick("Today", "今日生效", "本日適用")
        } else {
            language.pick(if (days == 1L) "In 1 day" else "In $days days", "$days 天後預告", "${days}日後の予告")
        }
        val fraction = (multiplier % 1_000) / 10
        val factor = "${multiplier / 1_000}.${if (fraction < 10) "0" else ""}$fraction×"
        val trips = language.pick("Ridership $factor", "旅客量 $factor", "利用者数 $factor")
        val title = "${event.occasion.title(language)} · $whenText · $trips"
        val base = language.pick(
            if (planned == 1) "About 1 train each way" else "About $planned trains each way",
            "預估單向 $planned 班",
            "片道${planned}本の見込み",
        )
        var plan = "${service.name} · $base"
        if (requested > 0) {
            plan += language.pick(", suggested extras +$requested", "，建議加班 +$requested 班", "、増発案 +${requested}本")
        }
        val reason: String? = when (limit) {
            MultiRegionHolidayBottleneck.DEMAND_MET -> null
            MultiRegionHolidayBottleneck.BLOCK_HEADWAY -> language.pick("block headway", "閉塞間隔", "閉塞間隔")
            MultiRegionHolidayBottleneck.TURNBACK_SLOTS -> language.pick("turnback tracks", "折返股道", "折り返し線")
            MultiRegionHolidayBottleneck.SPARE_CONSISTS -> language.pick("spare trains", "備用編組", "予備編成")
        }
        if (reason != null) {
            plan += language.pick(" (max +$granted, $reason)", "（${reason}上限 +$granted 班）", "（${reason}の上限 +${granted}本）")
        }
        val details = ArrayList<String>()
        if (dwell > 0) {
            details.add(language.pick("Dwell +$dwell s", "停站 +$dwell 秒", "停車 +${dwell}秒"))
        }
        val delay = MINUTES_PER_DAY + service.firstMinute - window - service.lastMinute
        if (rule.overnightPolicy == MultiRegionHolidayOvernightPolicy.OVERNIGHT_LOOP) {
            details.add(language.pick("Overnight until first train", "跨夜運轉至首班車", "始発まで終夜運転"))
        } else if (delay > 0) {
            details.add(language.pick("Last train $delay min later", "延後收班 $delay 分", "終電を${delay}分繰り下げ"))
        } else {
            details.add(language.pick("Usual last train", "照常收班", "終電は通常通り"))
        }
        return StationHolidayAdvisory(title, plan, details.joinToString(" · "))
    }

    /** iOS `serviceClass(type:highSpeed:)`, the train type replaced by what the caller knows of it. */
    fun serviceClass(
        highSpeed: Boolean,
        guidewayOrApm: Boolean,
        metro: Boolean,
        dearerRailway: Boolean,
    ): MultiRegionHolidayServiceClass = when {
        highSpeed -> MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL
        guidewayOrApm -> MultiRegionHolidayServiceClass.OPEN_AIR_LIGHT_RAIL
        metro -> MultiRegionHolidayServiceClass.URBAN_METRO
        dearerRailway -> MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS
        else -> MultiRegionHolidayServiceClass.COMMUTER_LOCAL
    }
}
