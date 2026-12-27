package io.github.a91453.railwaygame

/** Decision 2314: iOS's words for [TrainCarsPlan] (decision 2303), and for what became of it. */
internal class TrainCarsText(
    private val language: AdvisorLanguage,
    private val currency: DisplayTextEngine.DisplayCurrency = DisplayTextEngine.DisplayCurrency.TWD,
) {
    private fun text(en: String, zh: String, ja: String) = language.pick(en, zh, ja)

    /** "1 car", "6 cars", 「6 節」. */
    fun carsText(cars: Int): String = if (cars == 1) text("1 car", "1 節", "1両") else text("$cars cars", "$cars 節", "${cars}両")

    private fun carsText(fewest: Int, most: Int): String =
        if (fewest == most) carsText(most) else text("$fewest–$most cars", "$fewest–$most 節", "$fewest–${most}両")

    /** The number between − and +: the cars asked for once [chosen], else those the trains have. */
    fun countText(plan: TrainCarsPlan, chosen: Boolean): String =
        if (chosen || !plan.asksForChange) carsText(plan.target)
        else carsText(minOf(plan.fewest, plan.target), maxOf(plan.most, plan.target))

    /** "4 節 → 6 節｜單列運能 +50%｜費用 $ 1,200", or how many cars they have while no other number is asked for. */
    fun changeText(plan: TrainCarsPlan): String {
        val from = carsText(plan.fewest, plan.most)
        if (!plan.asksForChange) return from
        val change = "$from → ${carsText(plan.target)}"
        if (plan.changing == 0) return change
        val percent = plan.capacityPercent.let { if (it > 0) "+$it%" else if (it < 0) "−${-it}%" else "0%" }
        return listOfNotNull(
            change,
            text("capacity a train $percent", "單列運能 $percent", "1編成の輸送力 $percent"),
            currency.moneyText(plan.cost).takeIf { plan.cost > Money.ZERO || !plan.removesCars }
                ?.let { text("cost $it", "費用 $it", "費用 $it") },
            text("no refund", "不退費", "返金なし").takeIf { plan.removesCars },
        ).joinToString(text(" · ", "｜", "｜"))
    }

    /** Which trains change now and which do not, or why none can. */
    fun scopeText(plan: TrainCarsPlan): String? {
        if (!plan.asksForChange) return null
        if (plan.scope is TrainCarsPlan.Scope.OneTrain) {
            if (!plan.isOnTrip) return null
            return text(
                "It is on a trip. Its cars can change while it waits at a station for its next one.",
                "列車正在行駛，等它在站上等下一趟時就能改。",
                "運行中です。駅で次の便を待っている間に変更できます。",
            )
        }
        val (changing, running) = plan.changing to plan.running
        if (changing == 0) {
            return text(
                "All that would change are on a trip ($running). Try again while one waits at a station.",
                "要改的 $running 列都在行駛，現在改不了；等有列車在站上等下一趟時再按。",
                "変更できる列車はすべて運行中です（${running}編成）。駅で次の便を待つ列車があるときにもう一度押してください。",
            )
        }
        val now = text("Changes $changing ${trains(changing)} now.", "現在會改 $changing 列。", "今すぐ${changing}編成を変更します。")
        if (running == 0) return now
        return now + text(
            " $running on a trip ${if (running == 1) "stays as it is" else "stay as they are"}.",
            "$running 列正在行駛，維持原樣。",
            "運行中の${running}編成はそのままです。",
        )
    }

    /** What the platforms have to say about trains this long. */
    fun platformText(plan: TrainCarsPlan): String? = plan.shortPlatform?.takeIf { plan.asksForChange }?.let(::platformText)

    private fun platformText(short: TrainCarsPlan.ShortPlatform): String {
        val (name, fit) = short.station to carsText(short.cars)
        return if (short.overhangs) {
            text(
                "The platforms at $name take $fit: the last car would stop past the end.",
                "${name}的月台只夠停 $fit，最後一節會停在月台外。",
                "${name}のホームに停まれるのは${fit}まで。最後の1両がホームからはみ出します。",
            )
        } else {
            text(
                "The platforms at $name take $fit: longer trains cannot stop there. Lengthen them first.",
                "${name}的月台只夠停 $fit，再長就停不了，請先加長月台。",
                "${name}のホームに停まれるのは${fit}まで。これより長い列車は停まれません。先にホームを延ばしてください。",
            )
        }
    }

    /** The button's words; [confirming] once it has been pressed. */
    fun actionTitle(plan: TrainCarsPlan, confirming: Boolean): String {
        val cars = carsText(plan.target)
        if (!confirming) return text("Change to $cars", "改成 $cars", "${cars}に変更")
        if (plan.cost > Money.ZERO) {
            val cost = currency.moneyText(plan.cost)
            return text("Press again to pay $cost", "再按一次，花費 $cost", "もう一度押すと $cost を支払います")
        }
        return text("Press again: no refund", "再按一次，不退費", "もう一度押して確定（返金なし）")
    }

    fun answerText(answer: TrainCarsDesk.Answer): String = when (answer) {
        is TrainCarsDesk.Answer.Changed -> changedText(answer)
        is TrainCarsDesk.Answer.Refused -> DisplayTextEngine.gameErrorPlayerMessage(
            answer.error, DisplayTextEngine.DisplayLanguage.entries.first { it.toAdvisorLanguage() == language }, currency,
        )
        is TrainCarsDesk.Answer.NotTaken -> if (answer.refusal == RealLineHandover.Refusal.PAUSED_LINES) {
            text(
                "Resume your paused lines first, then change the cars.", "先讓暫停的路線恢復行駛，再來改節數。",
                "運休中の路線を再開してから両数を変更してください。",
            )
        } else {
            text(
                "The cars could not be changed. Your game is as it was.", "節數沒有改成，你的遊戲維持原樣。",
                "両数を変更できませんでした。ゲームは元のままです。",
            )
        }
    }

    private fun changedText(answer: TrainCarsDesk.Answer.Changed): String {
        val (name, cars, paid) = Triple(answer.name, carsText(answer.cars), currency.moneyText(answer.paid))
        val said = when {
            answer.changed == 0 -> ""
            !answer.isLine && answer.paid > Money.ZERO ->
                text("$name now has $cars, for $paid.", "$name 現在有 $cars，花費 $paid。", "${name}は${cars}になりました（$paid）。")
            !answer.isLine -> text("$name now has $cars.", "$name 現在有 $cars。", "${name}は${cars}になりました。")
            else -> text(
                "$name: ${answer.changed} ${trains(answer.changed)} re-formed into $cars, each keeping its type, for $paid.",
                "$name：${answer.changed} 列車改編為 $cars，車型不變，花費 $paid。",
                "$name：列車${answer.changed}本を${cars}に組成変更しました（車種はそのまま、$paid）。",
            )
        }
        if (answer.left.isEmpty()) return said
        val left = answer.left.joinToString(text(", ", "、", "、")) { train ->
            val why = train.error?.let {
                DisplayTextEngine.gameErrorPlayerMessage(
                    it, DisplayTextEngine.DisplayLanguage.entries.first { shown -> shown.toAdvisorLanguage() == language }, currency,
                )
            } ?: text("on a trip", "正在行駛", "運行中")
            text("${train.name} ($why)", "${train.name}（$why）", "${train.name}（$why）")
        }
        return (said + text(" Left as they were: $left.", "沒有改的：$left。", "変更なし：$left。")).trim()
    }

    private fun trains(count: Int) = if (count == 1) "train" else "trains"
}
