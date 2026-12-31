package io.github.a91453.railwaygame

// Decision 2515: what the station panel shows of a station's room to wait,
// after iOS's `StationExpansionText.swift` (decision 506) and in its words.
// Every number is GameCore's own ([StationExpansionOffer]). Pure Kotlin,
// JVM-testable.

/** Its name, in iOS's words. */
internal fun StationExpansion.title(language: AdvisorLanguage): String = when (this) {
    StationExpansion.CONCOURSE -> language.pick("Bigger concourse", "擴大站廳", "コンコース拡張")
    StationExpansion.HALL -> language.pick("Grand station hall", "大型車站", "大駅舎")
}

internal data class StationExpansionDetail(
    val stationId: Long,
    val stationName: String,
    val worldEpoch: Long,
    /** How many wait there now. */
    val waiting: Long,
    val offer: StationExpansionOffer,
) {
    /** `null` with no expansion yet. */
    val expansion: StationExpansion? get() = StationExpansion.fromRawValue(offer.level)

    /** The next expansion; `null` at the largest. */
    private val next: StationExpansion? get() = StationExpansion.fromRawValue(offer.nextLevel)

    /** Whether the station is busy enough and only the money is short. */
    val isShortOfMoney: Boolean get() = offer.status == GameCoreNative.STATUS_INSUFFICIENT_FUNDS

    fun heading(language: AdvisorLanguage): String = language.pick("Station Size", "車站規模", "駅の規模")

    fun levelLabel(language: AdvisorLanguage): String = language.pick("Level", "等級", "規模")

    fun levelText(language: AdvisorLanguage): String =
        expansion?.title(language) ?: language.pick("Standard station", "一般車站", "一般駅")

    /** How many can wait, and how many do. */
    fun capacityText(language: AdvisorLanguage): String {
        val room = AdvisorText.grouped(offer.capacity)
        val now = AdvisorText.grouped(waiting)
        return language.pick(
            "Room for $room waiting · $now waiting now",
            "可容納 $room 人候車・目前 $now 人",
            "待合定員${room}人 · 現在${now}人待ち",
        )
    }

    /** The button: iOS's words, then the price; `null` at the largest. */
    fun offerTitle(language: AdvisorLanguage): String? {
        val what = next?.title(language) ?: return null
        val action = language.pick("Expand: ${what.lowercase()}", "擴建：$what", "駅改良：$what")
        return "$action · ${AdvisorText.moneyText(offer.priceCents)}"
    }

    /** What the expansion gives, or how busy the station must get first. */
    fun offerText(language: AdvisorLanguage): String {
        if (next == null) return language.pick("The station is at its largest.", "車站已經擴建到最大。", "駅は最大規模です。")
        return when (offer.status) {
            GameCoreNative.STATUS_STATION_TOO_QUIET -> {
                val needed = AdvisorText.grouped(offer.neededPeople)
                val people = AdvisorText.grouped(offer.people)
                language.pick(
                    "Opens once $needed people a day pass through (yesterday $people).",
                    "每日進出達 $needed 人次才能擴建（昨天 $people）。",
                    "1日${needed}人が通過すると解放されます（昨日${people}人）。",
                )
            }
            GameCoreNative.STATUS_STATION_NOT_FULL -> {
                val (window, needed, days) = Triple(offer.fullDaysWindow, offer.neededFullDays, offer.fullDays)
                language.pick(
                    "Opens once the station has been full, turning people away, on $needed of the last $window days (so far $days).",
                    "最近 $window 天裡要有 $needed 天客滿、有旅客進不來，才能擴建（目前 $days 天）。",
                    "直近${window}日のうち${needed}日、満員で人を断ると解放されます（現在${days}日）。",
                )
            }
            else -> {
                val room = AdvisorText.grouped(offer.nextCapacity)
                language.pick(
                    "Room for $room waiting, so fewer are turned away when it fills.",
                    "可容納 $room 人候車，客滿時少流失一些旅客。",
                    "待合定員が${room}人になり、満員時に断られる人が減ります。",
                )
            }
        }
    }

    /** What an expansion is for, until the station has had one. */
    fun note(language: AdvisorLanguage): String? = if (offer.level != 0) null else language.pick(
        "When the station is full, those who come are turned away. A busy station that fills up can be expanded to hold more.",
        "車站客滿時，再來的旅客會離開。人多又會客滿的車站可以擴建，容納更多人候車。",
        "駅が満員になると、来た人は去ってしまいます。満員になるほどにぎわう駅は、拡張してもっと多くの人を収容できます。",
    )

    /** What the button asks for; `null` while GameCore would refuse. */
    fun request(): StationExpansionRequest? =
        if (next != null && offer.status == GameCoreNative.STATUS_OK) {
            StationExpansionRequest(stationId, stationName, offer.level, worldEpoch)
        } else {
            null
        }

    companion object {
        /** `null` where iOS shows no size: outside the management game, at a depot or at a signal. */
        fun of(station: StationDetail, economy: WorldEconomySummary?): StationExpansionDetail? {
            if (economy?.managementMode != true || station.isDepot || station.isSignal) return null
            val offer = station.expansionOffer ?: return null
            return StationExpansionDetail(station.stationId, station.name, station.worldEpoch, station.waitingCount, offer)
        }
    }
}
