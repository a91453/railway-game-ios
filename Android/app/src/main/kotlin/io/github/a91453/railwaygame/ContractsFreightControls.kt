package io.github.a91453.railwaygame

import java.util.Locale

/*
 * Decision 2527: what the player can change on the cards of decision 2490 (the
 * money rules, the deeper economy, a station's freight yard, a line's freight)
 * and what is said once it is done. iOS's `WorldRulesSection`, the freight part
 * of its station panel and the freight switch of its line panel.
 *
 * Pure Kotlin. Every control carries the press it makes, or none where there is
 * nothing to press. Decision 2534: what a yard sends, and the same rules chosen
 * for a new game ([NewGameOptions]). Every word is iOS's; `ContractsFreightControlsTest` holds
 * them to its sources and its Japanese table.
 */

// region The money rules and the deeper economy

/** One choice of a rule, with the rules it makes; none for the one there is. */
internal data class WorldRuleOption(val text: String, val selected: Boolean, val rules: WorldRuleModifiers?)

/** One rule the player sets, under "Custom". */
internal sealed interface WorldRuleControl {
    val label: String

    data class Switch(override val label: String, val isOn: Boolean, val rules: WorldRuleModifiers?) : WorldRuleControl

    data class Choices(override val label: String, val options: List<WorldRuleOption>) : WorldRuleControl
}

/**
 * iOS's `WorldRulesSection`, over the open game's [rules] or a new game's.
 * [picksCustom]: the player opened "Custom", which keeps the rules there are, to
 * change from. [rulesAreFixed]: a scenario's, which nothing changes.
 */
internal data class WorldRulesEditor(val rules: WorldRuleModifiers, val picksCustom: Boolean, val rulesAreFixed: Boolean = false) {
    val preset: WorldRulePreset get() = if (picksCustom) WorldRulePreset.CUSTOM else WorldRulePreset.of(rules)

    /** [preset]'s rules; none for "Custom", and where they are the rules there are. */
    fun choose(preset: WorldRulePreset): WorldRuleModifiers? = preset.modifiers?.let(::changeTo)

    private fun changeTo(rules: WorldRuleModifiers): WorldRuleModifiers? = rules.takeIf { it != this.rules && !rulesAreFixed }

    /** The rules one by one, for "Custom" only. */
    fun controls(language: AdvisorLanguage): List<WorldRuleControl> {
        if (preset != WorldRulePreset.CUSTOM || rulesAreFixed) return emptyList()
        fun shares(label: String, steps: List<Long>, current: Long, isCost: Boolean, with: (Long) -> WorldRuleModifiers) = WorldRuleControl.Choices(
            label,
            WorldRuleSteps.offering(steps, current).map { WorldRuleOption(WorldRuleSteps.shareText(it, isCost, language), it == current, changeTo(with(it))) },
        )
        return buildList {
            add(WorldRuleControl.Switch(language.pick("Everything is free", "全部免費", "すべて無料"), rules.noCosts, changeTo(rules.copy(noCosts = !rules.noCosts))))
            add(
                shares(language.pick("Income", "收入", "収入"), WorldRuleSteps.REVENUE, rules.revenueMultiplierPermille, isCost = false) {
                    rules.copy(revenueMultiplierPermille = it)
                },
            )
            // Nothing costs anything there, so there is no price to set.
            if (rules.noCosts) return@buildList
            add(
                shares(language.pick("Building and buying", "建造與購買", "建設と購入"), WorldRuleSteps.COSTS, rules.constructionCostMultiplierPermille, isCost = true) {
                    rules.copy(constructionCostMultiplierPermille = it)
                },
            )
            add(
                shares(language.pick("Running and upkeep", "營運與維護", "運行と維持"), WorldRuleSteps.COSTS, rules.maintenanceCostMultiplierPermille, isCost = true) {
                    rules.copy(maintenanceCostMultiplierPermille = it)
                },
            )
            val refunds = rules.refundsMisbuilds()
            add(WorldRuleControl.Switch(language.pick("Refund for building by mistake", "誤建退費", "建て間違いの返金"), refunds, changeTo(rules.refunding(!refunds))))
            if (refunds) {
                val window = rules.misbuildRefundWindowSeconds
                add(
                    WorldRuleControl.Choices(
                        language.pick("Refund within (game time)", "退費期限（遊戲時間）", "返金の期限（ゲーム内時間）"),
                        WorldRuleSteps.offering(WorldRuleSteps.WINDOWS, window).map {
                            WorldRuleOption(WorldRuleSteps.windowText(it, language), it == window, changeTo(rules.copy(misbuildRefundWindowSeconds = it)))
                        },
                    ),
                )
            }
        }
    }
}

/** iOS's `WorldRuleModifiers.refundsMisbuilds` set: turned on, it is for the first window, at the usual share. */
internal fun WorldRuleModifiers.refunding(on: Boolean): WorldRuleModifiers =
    if (on) {
        copy(
            misbuildRefundWindowSeconds = WorldRuleSteps.WINDOWS.first(),
            misbuildRefundPermille = WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefundPermille,
        )
    } else {
        copy(misbuildRefundWindowSeconds = 0L)
    }

/** What is asked before something that cannot be taken back. */
internal data class ContractsFreightQuestion(val title: String, val note: String?, val confirm: String) {
    companion object {
        fun turningDepthOff(language: AdvisorLanguage) = ContractsFreightQuestion(
            title = language.pick(
                "The contracts in hand end, subsidies not yet paid are lost, and express yards send ordinary goods.",
                "進行中的合約會結束，還沒入帳的補助會取消，快遞貨運場改回一般貨物。",
                "契約中のものは終了し、未入金の補助金はなくなり、宅配貨物のヤードは普通の貨物に戻ります。",
            ),
            note = null,
            confirm = language.pick("Turn off", "關閉", "オフにする"),
        )

        fun removingYard(language: AdvisorLanguage) = ContractsFreightQuestion(
            title = language.pick("Remove the freight yard?", "拆除貨運場？", "貨物ヤードを撤去しますか？"),
            note = language.pick("The goods waiting there go with it.", "場內等著運送的貨物也會一起消失。", "そこで待っている貨物も失われます。"),
            confirm = language.pick("Remove Freight Yard", "拆除貨運場", "貨物ヤードを撤去"),
        )
    }
}

// endregion

// region A station's yard and a line's freight

/** One of the cargoes a yard can send, with the press that chooses it; none for the one it sends. */
internal data class FreightProductOption(val text: String, val selected: Boolean, val request: ContractsFreightRequest?)

/** The freight part of a station's page. */
internal data class StationFreightControl(
    val heading: String,
    /** What its yard holds and is made, and the rent of what nobody uses; `null` without a yard. */
    val yard: FreightExpressYardRowModel?,
    val rentLabel: String,
    /** What an outside connection's yard sells, and how much more today; `null` at any other station. */
    val sellsOutside: String?,
    val productTitle: String,
    /** What it can send, in a game with building materials; empty in any other, and without a yard. */
    val products: List<FreightProductOption>,
    val buildTitle: String,
    val build: ContractsFreightRequest?,
    val priceCents: Long,
    /** Whether it sends express, where that can be chosen. */
    val isExpress: Boolean?,
    val express: ContractsFreightRequest?,
    val expressTitle: String,
    val expressHelp: String,
    val removeTitle: String,
    val remove: ContractsFreightRequest?,
    val help: String,
) {
    companion object {
        /** `null` in a game without freight. */
        fun of(state: ContractsFreightState, stationId: Long, language: AdvisorLanguage): StationFreightControl? {
            if (state.freight == null) return null
            val card = ContractsFreightPresenter.present(state.input(), language).freight
            val price = AdvisorText.moneyText(state.yardPrice.amount)
            val express = state.isExpress(stationId)?.let { state.expressRequest(stationId, !it) }
            return StationFreightControl(
                heading = card.sectionTitle,
                yard = card.yards.firstOrNull { it.stationId == stationId },
                rentLabel = card.storageRentLabel,
                sellsOutside = sellsOutside(state, stationId, language),
                productTitle = language.pick("Sends", "出貨", "発送"),
                products = products(state, stationId, language),
                buildTitle = language.pick("Build Freight Yard $price", "蓋貨運場 $price", "貨物ヤードを建設 $price"),
                build = state.buildYardRequest(stationId),
                priceCents = state.yardPrice.amount,
                isExpress = if (express != null) state.isExpress(stationId) else null,
                express = express,
                expressTitle = card.expressSectionLabel,
                expressHelp = card.expressHelpText,
                removeTitle = language.pick("Remove Freight Yard", "拆除貨運場", "貨物ヤードを撤去"),
                remove = state.removeYardRequest(stationId),
                help = yardHelp(state, language),
            )
        }

        /** iOS's `freightExportText(at:in:)`. */
        private fun sellsOutside(state: ContractsFreightState, stationId: Long, language: AdvisorLanguage): String? {
            val freight = state.freight ?: return null
            if (state.stations.none { it.id == stationId && it.sellsOutside }) return null
            val price = AdvisorText.wholeText(FreightEngine.EXPORT_PRICE_PER_TON.amount)
            val limit = FreightEngine.EXPORT_TONS_PER_DAY
            val left = limit - freight.exportedToday
            val sells = language.pick(
                "Cargo that trains bring here is sold outside: $price a ton on top of its fare. Cargo from another outside connection is not bought.",
                "火車運到這站的貨會賣到外地：運費之外，每噸再收 $price。從別的外地連絡站運來的不收。",
                "列車がこの駅に運んだ貨物は域外に販売されます：運賃とは別に1 tあたり$price。ほかの外部接続駅から運んだ貨物は買い取られません。",
            )
            val today = if (left > 0L) {
                language.pick(
                    "The outside buys $left t more today ($limit t a day from the whole company).",
                    "外地今天還收 $left 噸（全公司每天 $limit 噸）。",
                    "域外は今日あと$left t買い取ります（会社全体で1日$limit t）。",
                )
            } else {
                language.pick(
                    "The outside has bought its $limit t for today; more earns only its fare until midnight.",
                    "外地今天的 $limit 噸收滿了；午夜前再運來的只算運費。",
                    "域外は今日の$limit tを買い終えました。深夜0時までは運賃のみになります。",
                )
            }
            return sells + "\n" + today
        }

        private fun products(state: ContractsFreightState, stationId: Long, language: AdvisorLanguage): List<FreightProductOption> {
            val sent = state.product(stationId)
            if (sent == null || state.freight?.buildingMaterials != true) return emptyList()
            return ExpressCargoKind.entries.map {
                FreightProductOption(ContractsFreightPresenter.cargoKindLabel(it, language), it == sent, state.productRequest(stationId, it))
            }
        }

        /** iOS's `freightYardHelp(in:)`. */
        private fun yardHelp(state: ContractsFreightState, language: AdvisorLanguage): String {
            val radius = FreightEngine.CATCHMENT_RADIUS / WorldCoordinate.UNITS_PER_METRE
            val help = language.pick(
                "A freight yard takes the cargo the industrial land within $radius m makes, and holds it until a train of a freight line loads it. Trains let their cargo off at the next yard and are paid by the ton and the kilometre.",
                "貨運場收下周圍 $radius 公尺內工業區產出的貨物，存放到貨運路線的列車來裝。列車在下一個貨運場卸貨，依噸數與公里數計運費。",
                "貨物ヤードは$radius m以内の工業用地が生む貨物を受け取り、貨物路線の列車が積むまで保管します。列車は次のヤードで貨物を降ろし、トン数と距離に応じて運賃を受け取ります。",
            )
            if (!state.outsideConnections || state.mode != EconomyMode.MANAGEMENT) return help
            val limit = FreightEngine.EXPORT_TONS_PER_DAY
            return help + " " + language.pick(
                "Cargo let off at the yard of an outside connection is also sold outside, up to $limit t a day.",
                "在外地連絡站的貨運場卸下的貨還會賣到外地，每天最多 $limit 噸。",
                "外部接続駅の貨物ヤードで降ろした貨物は域外にも販売されます（1日最大$limit t）。",
            )
        }
    }
}

/** The freight switch of a line's page, or what to do first. */
internal data class LineFreightControl(
    val title: String,
    /** `null` while there is no yard: only [note] is shown then. */
    val isFreight: Boolean?,
    /** `null` while a train is on the line. */
    val change: ContractsFreightRequest?,
    val note: String,
) {
    companion object {
        /** `null` in a game without freight, and for a line it does not have. */
        fun of(state: ContractsFreightState, lineId: Long, language: AdvisorLanguage): LineFreightControl? {
            val freight = state.freight ?: return null
            val line = state.line(lineId) ?: return null
            val title = language.pick("Freight line", "貨運路線", "貨物路線")
            if (!line.isFreight && freight.facilities.isEmpty()) {
                return LineFreightControl(
                    title, isFreight = null, change = null,
                    note = language.pick(
                        "To make a line carry freight, build a freight yard at one of its stations first.",
                        "先在車站蓋貨運場，才能把路線改成貨運。",
                        "路線を貨物用にするには、先に停車駅に貨物ヤードを建設してください。",
                    ),
                )
            }
            val cargo = ContractsFreightPresenter.present(state.input(), language).freight.lines.firstOrNull { it.lineId == lineId }?.carryingText
            val tons = FreightEngine.TONS_PER_CAR
            val note = when {
                cargo == null -> language.pick(
                    "Nobody rides a freight line: its trains, $tons t a car, load and unload at the stations with a freight yard. Take its trains off first to change it.",
                    "貨運路線不載客：列車（每節車廂 $tons 噸）只在有貨運場的車站裝卸貨。要改變類型，先把列車從路線上拿下來。",
                    "貨物路線は乗客を乗せません：列車（1両$tons t）は貨物ヤードのある駅で積み降ろしします。変更するには先に列車を外してください。",
                )
                line.trainCount == 0 -> cargo
                else -> cargo + "\n" + language.pick(
                    "Take this line's trains off first to change it back to passengers.",
                    "要改回客運，先把這條線的列車拿下來。",
                    "旅客路線に戻すには、先にこの路線の列車を外してください。",
                )
            }
            return LineFreightControl(title, line.isFreight, state.lineFreightRequest(lineId, !line.isFreight), note)
        }
    }
}

// endregion

// region What became of a press

/** What the banner of a card says of a press. */
internal data class ContractsFreightFeedback(val kind: FeedbackKind, val tone: FeedbackTone, val amountCents: Long = 0L) {
    companion object {
        fun of(request: ContractsFreightRequest, answer: ContractsFreightAnswer): ContractsFreightFeedback {
            if (answer == ContractsFreightAnswer.DONE) {
                val amount = (request as? ContractsFreightRequest.BuildYard)?.shownPrice?.amount ?: 0L
                return ContractsFreightFeedback(done(request), FeedbackTone.SUCCESS, amount)
            }
            val why = when (answer) {
                ContractsFreightAnswer.LOCKED -> FeedbackKind.WORLD_RULES_FIXED
                ContractsFreightAnswer.NEEDS_MANAGEMENT -> FeedbackKind.ECONOMY_DEPTH_NEEDS_MANAGEMENT
                ContractsFreightAnswer.CONTRACTS_FULL -> FeedbackKind.CONTRACTS_FULL
                ContractsFreightAnswer.INSUFFICIENT_FUNDS -> FeedbackKind.FREIGHT_YARD_INSUFFICIENT_FUNDS
                ContractsFreightAnswer.TRAIN_ON_LINE -> FeedbackKind.LINE_FREIGHT_HAS_TRAINS
                else -> null
            }
            return if (why != null) ContractsFreightFeedback(why, FeedbackTone.WARNING) else ContractsFreightFeedback(FeedbackKind.WORLD_CHANGE_FAILED, FeedbackTone.ERROR)
        }

        private fun done(request: ContractsFreightRequest): FeedbackKind = when (request) {
            is ContractsFreightRequest.SetRules -> FeedbackKind.WORLD_RULES_CHANGED
            is ContractsFreightRequest.SetEconomyDepth -> if (request.enabled) FeedbackKind.ECONOMY_DEPTH_ON else FeedbackKind.ECONOMY_DEPTH_OFF
            is ContractsFreightRequest.Accept -> FeedbackKind.CONTRACT_ACCEPTED
            is ContractsFreightRequest.Decline -> if (request.shownInHand) FeedbackKind.CONTRACT_GIVEN_UP else FeedbackKind.CONTRACT_TURNED_DOWN
            is ContractsFreightRequest.SetExpress -> if (request.enabled) FeedbackKind.FREIGHT_YARD_EXPRESS_ON else FeedbackKind.FREIGHT_YARD_EXPRESS_OFF
            is ContractsFreightRequest.SetProduct -> when (request.product) {
                ExpressCargoKind.GOODS -> FeedbackKind.FREIGHT_YARD_SENDS_GOODS
                ExpressCargoKind.MATERIALS -> FeedbackKind.FREIGHT_YARD_SENDS_MATERIALS
            }
            is ContractsFreightRequest.BuildYard -> FeedbackKind.FREIGHT_YARD_BUILT
            is ContractsFreightRequest.RemoveYard -> FeedbackKind.FREIGHT_YARD_REMOVED
            is ContractsFreightRequest.SetLineFreight -> if (request.isFreight) FeedbackKind.LINE_FREIGHT_ON else FeedbackKind.LINE_FREIGHT_OFF
        }

        /**
         * iOS's message for [feedback], whose subject is the preset, contract,
         * station or line as the card named it; `null` for a kind that is not
         * these cards', and for the two the app's own strings say.
         */
        fun text(feedback: InteractiveActionFeedback, language: AdvisorLanguage): String? {
            val name = feedback.subject
            val price = AdvisorText.moneyText(feedback.amountCents)
            return when (feedback.kind) {
                FeedbackKind.WORLD_RULES_CHANGED -> language.pick("Money rules: $name.", "收支規則：$name。", "収支ルール：$name。")
                FeedbackKind.WORLD_RULES_FIXED -> language.pick(
                    "The rules of challenges and lessons are fixed.",
                    "挑戰與教學的規則固定，不能更改。",
                    "チャレンジとレッスンのルールは固定です。",
                )
                FeedbackKind.ECONOMY_DEPTH_ON -> language.pick(
                    "Deeper economy on. The first contract may come on the 1st of next month.",
                    "深度經營已開啟。下個月 1 日起會有政府合約。",
                    "本格経営をオンにしました。来月1日から政府の契約が出ることがあります。",
                )
                FeedbackKind.ECONOMY_DEPTH_OFF -> language.pick("Deeper economy off.", "深度經營已關閉。", "本格経営をオフにしました。")
                FeedbackKind.ECONOMY_DEPTH_NEEDS_MANAGEMENT -> language.pick(
                    "Deeper economy needs management mode.",
                    "深度經營只在經營模式有效。",
                    "本格経営は経営モードでのみ使えます。",
                )
                FeedbackKind.CONTRACT_ACCEPTED -> language.pick(
                    "Contract taken on, starting tomorrow. $name.",
                    "已承接合約，明天開始計算。$name。",
                    "契約を引き受けました。明日から始まります。$name。",
                )
                FeedbackKind.CONTRACT_GIVEN_UP -> language.pick("Contract given up. $name.", "已放棄合約。$name。", "契約をやめました。$name。")
                FeedbackKind.CONTRACT_TURNED_DOWN -> language.pick("Contract turned down. $name.", "已婉拒合約。$name。", "契約を断りました。$name。")
                FeedbackKind.CONTRACTS_FULL -> ContractsFreightPresenter.contractsFullText(GovernmentContracts.CAPACITY, language)
                FeedbackKind.FREIGHT_YARD_BUILT -> language.pick("$name has a freight yard for $price.", "$name 蓋了貨運場，花費 $price。", "${name}に貨物ヤードを建設しました（$price）。")
                FeedbackKind.FREIGHT_YARD_REMOVED -> language.pick("$name's freight yard is gone.", "$name 的貨運場已拆除。", "${name}の貨物ヤードを撤去しました。")
                FeedbackKind.FREIGHT_YARD_EXPRESS_ON -> language.pick("$name's yard sends express cargo.", "$name 的貨運場改送快遞。", "${name}の貨物ヤードは宅配貨物を送ります。")
                FeedbackKind.FREIGHT_YARD_EXPRESS_OFF -> language.pick("$name's yard sends ordinary goods again.", "$name 的貨運場改回一般貨物。", "${name}の貨物ヤードは普通の貨物に戻りました。")
                FeedbackKind.FREIGHT_YARD_SENDS_GOODS -> sendsText(name, ExpressCargoKind.GOODS, language)
                FeedbackKind.FREIGHT_YARD_SENDS_MATERIALS -> sendsText(name, ExpressCargoKind.MATERIALS, language)
                FeedbackKind.LINE_FREIGHT_ON -> language.pick("$name now carries freight.", "$name 改為貨運路線。", "${name}は貨物路線になりました。")
                FeedbackKind.LINE_FREIGHT_OFF -> language.pick("$name carries passengers again.", "$name 改回客運路線。", "${name}は旅客路線に戻りました。")
                FeedbackKind.LINE_FREIGHT_HAS_TRAINS -> language.pick(
                    "That train runs for a line. Take it off the line first.",
                    "這列車正在為路線服務。請先把它從路線移除。",
                    "その列車は路線用です。先に路線から外してください。",
                )
                else -> null
            }
        }

        private fun sendsText(station: String, kind: ExpressCargoKind, language: AdvisorLanguage): String {
            val cargo = ContractsFreightPresenter.cargoKindLabel(kind, language)
            return language.pick(
                "$station's yard sends ${cargo.lowercase(Locale.ROOT)}.",
                "$station 的貨運場改出$cargo。",
                "${station}のヤードは${cargo}を出荷します。",
            )
        }
    }
}

// endregion
