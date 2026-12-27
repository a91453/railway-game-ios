package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Offer
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Problem
import java.math.BigDecimal
import java.math.RoundingMode

internal class RealLineAcquisitionText(
    private val language: AdvisorLanguage,
    private val currency: DisplayTextEngine.DisplayCurrency = DisplayTextEngine.DisplayCurrency.TWD,
) {
    private fun text(en: String, zh: String, ja: String) = language.pick(en, zh, ja)
    fun realLinesForSaleNote(
        guided: Boolean, anchored: Boolean, loaded: Boolean, sale: () -> RealLineAcquisitionOffers.Sale,
    ): String? {
        if (guided) return null
        if (!anchored) return text("Real branch lines are for sale on real-world maps.",
            "真實支線只在實景地圖上可以收購。", "実在の支線は実在の地図で購入できます。")
        if (!loaded) return text("The real railways are still loading.", "真實鐵路還在載入。", "実在の鉄道を読み込み中です。")
        val result = sale()
        if (result.lines.isNotEmpty()) return null
        if (result.partlyOnTheMap.isNotEmpty()) {
            val names = result.partlyOnTheMap.joinToString(text(" and ", "、", "、"), transform = ::name)
            return text("This map holds only part of the $names. A line is for sale when all its stations are on the map.",
                "這張地圖只框到${names}的一部分。整條線的車站都在地圖上，才可以收購。",
                "この地図には${names}の一部しか入っていません。全駅が地図内にある路線を購入できます。")
        }
        return if (result.bought) text("You own every real branch line on this map.",
            "這張地圖上的真實支線都是你的了。", "この地図の実在の支線はすべて所有済みです。")
        else text("No real branch line runs through this map.", "這張地圖上沒有可以收購的真實支線。", "この地図を通る実在の支線はありません。")
    }


    fun name(line: RealLineAcquisitionEngine.RealBranchLine): String {
        val names = when (line.id) {
            "tra:北迴線" -> "North-Link Line" to "北迴線"
            "tra:臺東線" -> "Taitung Line" to "臺東線"
            "tra:南迴線" -> "South-Link Line" to "南迴線"
            "tra:屏東線" -> "Pingtung Line" to "屏東線"
            else -> line.english to line.chinese
        }
        return text(names.first, names.second, japanese[line.system + "|" + line.network] ?: translated[names.first] ?: names.first)
    }

    fun monthlyFeeText(offer: Offer): String? {
        val amount = RealLineAcquisitionEngine.monthlyFee(offer.line.id)
        if (amount <= 0) return null
        val fee = currency.moneyText(Money(amount))
        return text("Once bought, it pays $fee a month for its upkeep.", "買下後每月另付維護費 $fee。", "購入後は維持費として毎月${fee}かかります。")
    }

    fun priceRows(offer: Offer): List<Pair<String, Money>> {
        val price = offer.price ?: return emptyList()
        val plan = offer.acquisition ?: return emptyList()
        val tiles = plan.tiles.orEmpty().size
        val trains = plan.trainsBought
        val riders = DisplayTextEngine.groupedText(plan.dailyRiders)
        return buildList {
            if (tiles > 0) add(text(
                "$tiles ${if (tiles == 1) "tile" else "tiles"} of land along it", "沿線的 $tiles 塊地", "沿線の土地${tiles}区画",
            ) to price.land)
            add(text("Track, stations and platforms", "軌道、車站與月台", "線路・駅・ホーム") to price.building)
            add(text("$trains trains", "$trains 列車", "列車${trains}本") to price.trains)
            val label = if (offer.line.isUrban) text("Its regulars along the line", "沿線的常客", "沿線の常連客")
            else text("Its regulars along the line, about $riders a day", "沿線的常客：每天約 $riders 人", "沿線の常連客（1日約${riders}人）")
            add(label to price.riders)
            add(text("Total", "合計", "合計") to price.total)
        }
    }

    fun summaryText(offer: Offer, clearing: String? = null): String {
        val stops = offer.line.stops
        val n = stops.size
        val trains = offer.acquisition?.trainsBought ?: return text("$n stations", "$n 站", "${n}駅")
        val a = stops.firstOrNull().orEmpty()
        val b = stops.lastOrNull().orEmpty()
        val summary = if (offer.line.isRing) text(
            "Round the ring: $n stations, $trains trains and the real timetable",
            "繞一圈：$n 站、$trains 列車與真實班次", "環状一周：${n}駅、列車${trains}本、実際のダイヤ",
        ) else text(
            "$a to $b: $n stations, $trains trains and the real timetable", "$a—$b：$n 站、$trains 列車與真實班次",
            "$a〜$b：${n}駅、列車${trains}本、実際のダイヤ",
        )
        return if (clearing == null) summary else summary + text(". ", "。", "。") + clearing
    }

    fun title(bundle: List<RealLineAcquisitionEngine.RealBranchLine>): String {
        val first = name(bundle.first())
        val more = bundle.size - 1
        return if (more == 0) first else text("$first and $more more", "${first}等 ${more + 1} 條路線", "${first}ほか${more}路線")
    }

    fun togetherText(bundle: List<RealLineAcquisitionEngine.RealBranchLine>): String? {
        if (bundle.size < 2) return null
        val names = bundle.joinToString(text(", ", "、", "、"), transform = ::name)
        return text("These lines share stations and are bought together: $names.", "這幾條線共用車站，一起收購：$names。",
            "これらの路線は駅を共有するため一括購入です：$names。")
    }

    /** The card's rows for all its lines together, the total last. */
    fun priceRows(offers: List<Offer>, price: Build.Price): List<Pair<String, Money>> {
        offers.singleOrNull()?.let { return priceRows(it) }
        val plans = offers.mapNotNull { it.acquisition }
        val tiles = plans.sumOf { it.tiles.orEmpty().size }
        val trains = plans.sumOf { it.trainsBought }
        return buildList {
            if (tiles > 0) add(text(
                "$tiles ${if (tiles == 1) "tile" else "tiles"} of land along them", "沿線的 $tiles 塊地", "沿線の土地${tiles}区画",
            ) to price.land)
            add(text("Track, stations and platforms", "軌道、車站與月台", "線路・駅・ホーム") to price.building)
            add(text("$trains trains", "$trains 列車", "列車${trains}本") to price.trains)
            add(text("Their regulars along the lines", "沿線的常客", "沿線の常連客") to price.riders)
            add(text("Total", "合計", "合計") to price.total)
        }
    }

    /** Why the last of [offers] cannot be bought, by its line's name where there is more than one. */
    fun problemText(bundle: List<RealLineAcquisitionEngine.RealBranchLine>, offers: List<Offer>): String? {
        val refused = offers.lastOrNull()?.takeIf { it.problem != null || it.acquisition == null } ?: return null
        val problem = problemText(refused)
        return if (bundle.size == 1) problem else name(refused.line) + text(": ", "：", "：") + problem
    }

    private fun problemText(offer: Offer): String = when (offer.problem) {
        Problem.OWNED -> text("This line is already yours.", "這條線已經是你的了。", "この路線はすでにあなたのものです。")
        Problem.NEEDS_HOST -> text(
            "Its trains run onto the Kyushu Shinkansen's track and stand at its platforms: buy the Kyushu Shinkansen first.",
            "這條線的列車開進九州新幹線的軌道、停在它的月台，要先買九州新幹線。",
            "この路線の列車は九州新幹線の線路に乗り入れ、そのホームに停まります。先に九州新幹線を購入してください。",
        )
        Problem.OUTSIDE -> text("The whole line is not on this map.", "這張地圖框不住整條線。", "この地図には路線全体が入っていません。")
        Problem.STATIONS -> text("The real line's stations are not along its track here.", "真實車站不在這段鐵路上。",
            "実際の駅がこの区間の線路沿いにありません。")
        Problem.LAND -> text(
            "The land this line crosses does not touch yours. Use Expand Map to buy up to the line first, then buy it.",
            "這條線經過的地和你的地不相連。先用「擴建地圖」買到這條線旁邊，再收購。",
            "この路線が通る土地は自分の土地と接していません。「地図を拡張」で路線まで買い広げてから購入してください。",
        )
        Problem.SECOND_TRACK -> text("The line is too short for its second track here.", "這條線太短，放不下第二條正線。",
            "この路線は短すぎて、2本目の本線を敷けません。")
        Problem.GRADE -> text(
            "The track cannot climb along this line within the steepest grade.", "沿這條線的高低差超過遊戲的坡度上限，鋪不上去。",
            "この路線沿いでは、最急勾配以内で線路を敷けません。",
        )
        Problem.LOOPS -> text("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。",
            "必要な数の線路を敷けない駅があります。")
        Problem.OVERNIGHT -> text("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。",
            "この路線の列車を夜間に停めておく場所がありません。")
        Problem.BUILD, Problem.MISSING_DATA, null -> offer.error?.let(::errorText)
            ?: text("This map has no real railway to buy.", "這張地圖沒有可以收購的真實鐵路。", "この地図には購入できる実在の鉄道がありません。")
    }

    fun errorText(error: GameError): String = DisplayTextEngine.gameErrorPlayerMessage(
        error, DisplayTextEngine.DisplayLanguage.entries.first { it.toAdvisorLanguage() == language }, currency,
    )

    fun refusalText(refusal: RealLineHandover.Refusal): String = when (refusal) {
        RealLineHandover.Refusal.PAUSED_LINES -> text(
            "Resume your paused lines first, then buy this one.", "先讓暫停的路線恢復行駛，再來收購。",
            "運休中の路線を再開してから購入してください。",
        )
        RealLineHandover.Refusal.SAVE_NOT_KEPT, RealLineHandover.Refusal.NOT_TAKEN -> text(
            "The line could not be bought. Your game is as it was.", "沒有買成，你的遊戲維持原樣。",
            "購入できませんでした。ゲームは元のままです。",
        )
    }

    fun preparingText() = text("Planning the line and its price…", "正在規劃路線與估價…", "路線と価格を計画中…")
    fun loadingText() = text("Loading this map’s real lines…", "正在載入這張地圖的真實路線…", "このマップの実在路線を読み込み中…")
    fun forSaleTitle() = text("Real lines for sale", "可以收購的真實路線", "購入できる実在の路線")
    fun seePriceText() = text("See the price", "看價格", "価格を見る")
    fun buyText(bundle: List<RealLineAcquisitionEngine.RealBranchLine>) =
        title(bundle).let { text("Buy $it", "收購$it", "${it}を買収") }
    fun borrowText(loan: Loan) = currency.moneyText(loan.amount).let { text("Borrow $it and Buy", "借入 $it 並收購", "${it}を借りて買収") }
    fun interestText(loan: Loan) = currency.moneyText(loan.dailyInterest).let {
        text("Adds $it a day in interest, paid at midnight.", "每天多付利息 $it，午夜支付。", "毎日${it}の利息が加わり、深夜0時に支払います。")
    }
    fun cancelText() = text("Cancel", "取消", "キャンセル")
    fun doneText() = text("OK", "好", "OK")
    fun money(amount: Money) = currency.moneyText(amount)

    fun transfersOffText() = text(
        "Real transfers are off: the line has only the riders of the towns along it.",
        "關掉了真實轉乘，這條線只有沿線城鎮的旅客。", "実際の乗り換えはオフです：沿線の町の乗客だけが利用します。",
    )

    data class Loan(val amount: Money, val dailyInterest: Money)

    fun loanPlan(offer: Offer, world: GameWorldEngine.GameWorld): Loan? =
        if (offer.acquisition == null || offer.problem != null) null else offer.price?.let { loanFor(it.total, world) }

    fun shortfallText(offer: Offer, balance: Money, availableLoan: Money? = null): String? =
        offer.price?.let { shortfallText(it.total, balance, availableLoan) }

    fun shortfallText(total: Money, balance: Money, availableLoan: Money?): String? {
        if (balance >= total) return null
        val short = currency.moneyText(total - balance)
        if (availableLoan == null) return text("$short short of the price.", "還差 $short。", "価格まであと${short}足りません。")
        val available = currency.moneyText(availableLoan)
        if (loan(total, balance, availableLoan, Money.ZERO) != null) return text(
            "$short short of the price. You can borrow up to $available in Finance, or borrow and buy below.",
            "還差 $short。目前還可貸款 $available，可到「財務」借款，或在下方直接借款收購。",
            "価格まであと${short}足りません。財務で最大${available}まで借りられるほか、下から借りてそのまま買収できます。",
        )
        if (availableLoan > Money.ZERO) return text(
            "$short short of the price. Even borrowing the remaining $available is not enough.",
            "還差 $short。即使借滿剩餘可貸額度 $available 仍不足。",
            "価格まであと${short}足りません。残りの融資枠${available}を全額借りても足りません。",
        )
        return text(
            "$short short of the price. Loan limit reached — no more can be borrowed.", "還差 $short。已達貸款上限，無法再借款。",
            "価格まであと${short}足りません。融資上限に達しているため、これ以上借りられません。",
        )
    }

    data class Acquired(
        val line: GameWorldEngine.LineID, val name: String, val color: GameWorldEngine.LineColor?,
        val from: String, val to: String, val stations: Int, val metres: Long, val trains: Int, val weekdayTrains: Int,
        val startsToday: Boolean, val ring: Boolean, val with: List<Acquired> = emptyList(),
    ) {
        constructor(plan: Build.Acquisition, id: GameWorldEngine.LineID, today: Boolean) : this(
            id, plan.lineName, plan.color, plan.stops.firstOrNull()?.name.orEmpty(), plan.stops.lastOrNull()?.name.orEmpty(),
            plan.stops.size, plan.metres, plan.trains.size, plan.weekdayTrains, today, plan.ring == true,
        )
        override fun hashCode() = line.hashCode()
    }

    fun titleText(a: Acquired) = with(a) {
        val n = with.size
        if (n == 0) name else text("$name and $n more", "${name}等 ${n + 1} 條路線", "${name}ほか${n}路線")
    }
    fun endsText(a: Acquired) = with(a) {
        val n = with.size + 1
        when {
            n > 1 -> text("$n lines", "$n 條路線", "${n}路線")
            ring -> text("Round the ring", "繞一圈", "環状一周")
            else -> "$from—$to"
        }
    }
    fun sealText(a: Acquired) = with(a) {
        val n = with.size + 1
        when {
            n > 1 -> text("Bought: $n lines", "收購：$n 條路線", "購入：${n}路線")
            ring -> text("Bought: round the ring", "收購：繞一圈", "購入：環状一周")
            else -> text("Bought: $from to $to", "收購：$from—$to", "購入：$from〜$to")
        }
    }
    fun sizeText(a: Acquired) = with(a) {
        val km = BigDecimal(metres.toDouble() / 1000).setScale(1, RoundingMode.HALF_EVEN).toPlainString()
        text(
            "$stations stations, $km km, $trains ${if (trains == 1) "train" else "trains"}",
            "$stations 站、$km 公里、$trains 列車", "${stations}駅、$km km、列車${trains}本",
        )
    }
    fun sizeTexts(a: Acquired) = if (a.with.isEmpty()) listOf(sizeText(a))
    else (listOf(a) + a.with).map { it.name + text(": ", "：", "：") + sizeText(it) }

    fun handoverText(today: Boolean) = if (today) text(
        "Yours to run from today's first train", "今天首班車起由你經營", "本日の始発から経営",
    ) else text("Yours to run from tomorrow's first train", "明天首班車起由你經營", "明日の始発から経営")

    fun timetableText(a: Acquired): String {
        val n = a.weekdayTrains + a.with.sumOf { it.weekdayTrains }
        return text("Real timetable: $n trains a weekday", "真實班次：平日 $n 班", "実際のダイヤ：平日${n}本")
    }

    companion object {
        private fun loan(total: Money, cash: Money, available: Money, current: Money): Loan? {
            if (total <= cash || available <= Money.ZERO) return null
            return try {
                val short = (total - cash).amount
                val step = CompanyAccounts.LOAN_STEP.amount
                val amount = Money(Math.multiplyExact((short - 1) / step + 1, step))
                if (amount > available) null else Loan(
                    amount, OperationsEngine.dailyLoanInterest(current + amount) - OperationsEngine.dailyLoanInterest(current),
                )
            } catch (_: ArithmeticException) {
                null
            }
        }

        /** The whole steps that cover what is short of [total]; `null` where none is needed, allowed or enough. */
        fun loanFor(total: Money, world: GameWorldEngine.GameWorld): Loan? {
            if (world.accounts.mode != EconomyMode.MANAGEMENT || world.economy.unlimitedFunds) return null
            val cash = world.economy.balance
            val current = world.accounts.loan
            return loan(total, cash, CompanyAccounts.MAXIMUM_LOAN - current, current)
                ?.takeIf { cash.amount <= Long.MAX_VALUE - it.amount.amount }
        }

        private val japanese = mapOf(
            "fksubway|K" to "空港線",
            "fksubway|H" to "箱崎線",
            "fksubway|N" to "七隈線",
            "kyushushinkansen|KS" to "九州新幹線",
            "kyushushinkansen|NK" to "西九州新幹線",
            "jrkyushu|RK" to "リレーかもめ",
            "jrkyushu|HH" to "豊肥本線",
            "jrkyushu|NP" to "日豊本線（小倉〜大分）",
            "jrkyushu|NS" to "日豊本線（大分〜宮崎空港）",
            "kumamotocity|A" to "熊本市電A系統",
            "kumamotocity|B" to "熊本市電B系統",
            "nagasakitram|1" to "長崎電気軌道1号系統",
            "nagasakitram|3" to "長崎電気軌道3号系統",
            "kagoshimatram|1" to "鹿児島市電1系統",
            "kagoshimatram|2" to "鹿児島市電2系統",
            "kitakyushumonorail|KM" to "北九州モノレール小倉線",
            "jrwest|O" to "大阪環状線",
            "sanyoshinkansen|SYK" to "山陽新幹線（新神戸〜新大阪）",
            "tokaidoshinkansen|TK" to "東海道新幹線",
            "jrwest|R" to "阪和線",
            "jrwest|S" to "関西空港線",
            "jrwest|HRK" to "特急はるか",
            "hanshin|HS" to "阪神本線",
            "hanshin|HSN" to "阪神なんば線",
            "kintetsu|A" to "近鉄難波線・奈良線",
            "keihan|KH" to "京阪本線・鴨東線",
            "keihan|KHN" to "京阪中之島線",
            "nankai|NK" to "南海本線",
            "nankai|NKA" to "南海空港線",
        )
        private val translated = mapOf(
            "Danhai LRT Green Mountain Line" to "淡海ライトレール緑山線",
            "Danhai LRT Blue Coast Line" to "淡海ライトレール藍海線",
            "Ankeng LRT" to "安坑ライトレール",
            "Xinbeitou Branch Line" to "新北投支線",
            "Xiaobitan Branch Line" to "小碧潭支線",
            "Sanying Line" to "三鶯線",
            "Wenhu Line" to "文湖線",
            "Circular Line" to "環状線",
            "Taoyuan Airport MRT" to "桃園空港MRT",
            "Kaohsiung Circular Light Rail" to "高雄ライトレール環状線",
            "Taichung Metro Green Line" to "台中MRTグリーンライン",
            "Kaohsiung Metro Red Line" to "高雄MRTレッドライン",
            "Kaohsiung Metro Orange Line" to "高雄MRTオレンジライン",
            "Taiwan High Speed Rail" to "台湾高速鉄道",
            "Alishan Forest Railway" to "阿里山森林鉄道",
            "Kemijärvi Line" to "ケミヤルヴィ線",
            "Rovaniemi–Muurola" to "ロヴァニエミ〜ムーロラ",
            "Kyushu Shinkansen" to "九州新幹線",
            "Kyushu Shinkansen (Shin-Minamata)" to "九州新幹線（新水俣）",
            "Nishi-Kyushu Shinkansen" to "西九州新幹線",
            "Relay Kamome" to "リレーかもめ",
            "Hohi Line" to "豊肥本線",
            "Nippo Line (Kokura–Oita)" to "日豊本線（小倉〜大分）",
            "Nippo Line (Oita–Miyazaki Airport)" to "日豊本線（大分〜宮崎空港）",
            "Sanyo Shinkansen" to "山陽新幹線",
            "Kitakyushu Monorail" to "北九州モノレール",
            "Midosuji Line" to "御堂筋線",
            "JR Kyoto and Kobe Lines" to "JR京都線・JR神戸線",
            "Hankyu Kyoto Main Line" to "阪急京都本線",
            "Hanshin Main Line" to "阪神本線",
            "Hanshin Namba Line" to "阪神なんば線",
            "Kintetsu Namba and Nara Line" to "近鉄難波線・奈良線",
            "Keihan Main and Oto Lines" to "京阪本線・鴨東線",
            "Keihan Nakanoshima Line" to "京阪中之島線",
            "Nankai Main Line" to "南海本線",
            "Nankai Airport Line" to "南海空港線",
            "Pingxi Line" to "平渓線",
            "Jiji Line" to "集集線",
            "Neiwan Line" to "内湾線",
            "Shenao Line" to "深澳線",
            "Liujia Line" to "六家線",
            "Shalun Line" to "沙崙線",
            "Yilan Line" to "宜蘭線",
            "North-Link Line" to "北廻線",
            "Taitung Line" to "台東線",
            "South-Link Line" to "南廻線",
            "Pingtung Line" to "屏東線",
        )
    }
}
