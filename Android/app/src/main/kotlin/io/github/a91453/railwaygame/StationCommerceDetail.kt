package io.github.a91453.railwaygame

// Decision 2413: what the station panel shows of a station's shops, after
// iOS's `StationCommerceText.swift` (decision 222), worked out by
// [StationCommerceEngine] from what Android is told of the station.
//
// GameCore's C interface gives yesterday's riders on and off but not how many
// of them only changed trains, whom the shops count once, so yesterday's
// people are at most those two together, and so is what is worked out from
// them; today's are known. It gives neither a game's own money rules (the
// standard ones are taken) nor a way to build, upgrade or demolish shops: this
// only tells. Pure Kotlin, JVM-testable.

/** The name of a level, in iOS's words. */
internal fun StationCommerceLevel.title(language: AdvisorLanguage): String = when (this) {
    StationCommerceLevel.CONVENIENCE_STORE -> language.pick("Convenience store", "便利商店", "コンビニ")
    StationCommerceLevel.ARCADE -> language.pick("Station arcade", "站內商店街", "駅ナカ商店街")
    StationCommerceLevel.MALL -> language.pick("Station mall", "車站商場", "駅ビル")
}

internal data class StationCommerceDetail(
    /** `null` with no shops yet. */
    val level: StationCommerceLevel?,
    /** The people through the station today, so far. */
    val peopleToday: Long,
    /** Yesterday at the most; `null` where nobody was counted: a new station, a closed one, or a game that keeps no count. */
    val yesterday: StationCommerceDay?,
    /** `null` at the top. */
    val offer: Offer?,
) {
    /** The next level, and what it would bring over the one there is. */
    data class Offer(
        val level: StationCommerceLevel,
        val price: Money,
        /** How much more a day at the most; `null` without a yesterday to go by. */
        val extraPerDay: Money?,
        /** In how many years at the least it pays back, in tenths; `null` when it would not. */
        val paybackTenths: Long?,
    )

    /** [label] and [value], a row of the card. */
    data class Row(val label: String, val value: String, val isLoss: Boolean = false)

    fun heading(language: AdvisorLanguage): String = language.pick("Shops", "車站商業", "駅ナカ店舗")

    /** The level, today's people, then yesterday's day in the shops. */
    fun rows(language: AdvisorLanguage): List<Row> = buildList {
        val shops = level?.title(language) ?: language.pick("None yet", "還沒有", "まだありません")
        add(Row(language.pick("Level", "等級", "規模"), shops))
        add(Row(language.pick("People today so far", "今天到目前經過", "今日これまでの利用者"), people(peopleToday, language)))
        val day = yesterday ?: return@buildList
        add(Row(language.pick("People yesterday", "昨天經過", "昨日の利用者"), atMost(people(day.people, language), language)))
        if (level == null) return@buildList
        add(Row(language.pick("Takings yesterday", "昨天營收", "昨日の売上"), atMost(AdvisorText.moneyText(day.takings.amount), language)))
        add(Row(language.pick("Upkeep yesterday", "昨天維護費", "昨日の維持費"), AdvisorText.moneyText(day.upkeep.amount)))
        add(Row(language.pick("Made yesterday", "昨天淨賺", "昨日の利益"), atMost(signed(day.net), language), isLoss = day.net < Money.ZERO))
    }

    /** "Next: Station mall · NT$ 37,500,000". */
    fun offerTitle(language: AdvisorLanguage): String? {
        val offer = offer ?: return null
        val what = "${offer.level.title(language)} · ${AdvisorText.moneyText(offer.price.amount)}"
        return if (level == null) {
            language.pick("First: $what", "第一級：$what", "最初の段階：$what")
        } else {
            language.pick("Next: $what", "下一級：$what", "次の段階：$what")
        }
    }

    /** How much more a day the next level makes, and when it pays back. */
    fun offerText(language: AdvisorLanguage): String? {
        val offer = offer ?: return null
        val extra = offer.extraPerDay ?: return null
        val tenths = offer.paybackTenths ?: return language.pick(
            "Not enough people pass through yet to pay it back.",
            "這一站經過的人還不夠多，暫時回不了本。",
            "まだ通る人が少なく、元が取れません。",
        )
        val money = AdvisorText.moneyText(extra.amount)
        val years = "${tenths / 10}.${tenths % 10}"
        return language.pick(
            "Up to $money more a day · pays back in $years years or more",
            "每天最多多賺 $money・至少 $years 年回本",
            "1日最大${money}増 · 回収まで${years}年以上",
        )
    }

    /** Under it all: why "up to", what shops are for, and that this only tells. */
    fun notes(language: AdvisorLanguage): List<String> = buildList {
        if (level == null) {
            add(
                language.pick(
                    "Shops in the station earn from the people who pass through it: the busier the station, the more they make.",
                    "在車站裡開店，經過的人越多賺越多。",
                    "駅の店舗は駅を通る人から稼ぎます：駅がにぎわうほど売上が増えます。",
                ),
            )
        }
        if (yesterday != null) {
            add(
                language.pick(
                    "People changing trains count once, so the real figures may be lower.",
                    "轉乘的人只算一次，實際數字可能少一些。",
                    "乗り換える人は1人と数えるため、実際の数字は少なくなることがあります。",
                ),
            )
        }
        add(
            language.pick(
                "Shops can't be built or upgraded on Android yet.",
                "Android 版還不能在這裡開店或升級。",
                "Android版では、まだ出店やアップグレードはできません。",
            ),
        )
    }

    companion object {
        private const val TODAY = 1L
        private const val YESTERDAY = 0L

        /** `null` where iOS shows no shops: outside the management game, at a depot or at a signal. */
        fun of(station: StationDetail, economy: WorldEconomySummary?): StationCommerceDetail? {
            if (economy?.managementMode != true || station.isDepot || station.isSignal) return null
            val level = StationCommerceLevel.fromRawValue(station.commerceLevel)
            val id = station.stationId
            val world = StationCommerceWorld(
                stations = listOf(
                    StationCommerceStation(
                        id,
                        operationMode = if (station.operationMode == StationOperationKind.CLOSED) {
                            StationCommerceOperationMode.CLOSED
                        } else {
                            StationCommerceOperationMode.NORMAL
                        },
                        commerce = level,
                    ),
                ),
                lineAccounts = LineAccounts(
                    flows = listOf(
                        StationFlowDay(id, YESTERDAY, station.yesterdayBoarded, station.yesterdayAlighted),
                        StationFlowDay(id, TODAY, station.todayBoarded, station.todayAlighted, station.todayTransferred),
                    ),
                ),
            )
            val yesterday = StationCommerceEngine.stationCommerceDay(world, id, onDay = YESTERDAY)
                .copy(people = StationCommerceEngine.stationCommercePeople(world, id, YESTERDAY)).takeIf { it.people > 0 }
            val next = if (level == null) StationCommerceLevel.CONVENIENCE_STORE else level.next
            return StationCommerceDetail(
                level = level,
                peopleToday = StationCommerceEngine.stationCommercePeople(world, id, TODAY),
                yesterday = yesterday,
                offer = next?.let {
                    val price = world.ruleModifiers.constructionCost(it.price)
                    // The more people, the more a higher level has over a lower: at the most people, the most.
                    val extra = yesterday?.let { now -> StationCommerceEngine.stationCommerceDay(world, id, it, YESTERDAY).net - now.net }
                    Offer(it, price, extra, extra?.let { perDay -> paybackTenths(price, perDay) })
                },
            )
        }

        /** iOS `StationCommerceCard.paybackTenths`: years to make [price] back at [perDay], in tenths, rounded up. */
        fun paybackTenths(price: Money, perDay: Money): Long? {
            if (perDay <= Money.ZERO) return null
            val days = (price.amount + perDay.amount - 1) / perDay.amount
            val year = GameCalendar.COMMON_YEAR_DAYS
            return (days * 10 + year - 1) / year
        }

        private fun people(count: Long, language: AdvisorLanguage): String {
            val number = AdvisorText.grouped(count)
            return language.pick(number, "$number 人次", "${number}人")
        }

        private fun atMost(what: String, language: AdvisorLanguage): String = language.pick("up to $what", "最多 $what", "最大 $what")

        /** iOS writes the sign before the currency. */
        private fun signed(amount: Money): String =
            (if (amount < Money.ZERO) "−" else "+") + AdvisorText.moneyText(kotlin.math.abs(amount.amount))
    }
}
