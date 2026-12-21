package io.github.a91453.railwaygame

/**
 * Decision 1627, as decision 1728 ports it to Android: the multi-line
 * blueprint planner's scratchpad, a port of iOS
 * `Sources/GamePresentation/BlueprintMultilineDraftAdvisor.swift` over
 * decision 1577's rules ([BlueprintMultilineDraftEngine]). Only the balance
 * crosses into this scratchpad, as `Long` cents (iOS `Money`; one credit is
 * one minor unit). The receipt belongs to the frozen trial, even if the game
 * clock has advanced since.
 *
 * A value, as the iOS struct: each change returns a new advisor and leaves
 * this one as it was. Nothing here reads or changes GameCore.
 */
class BlueprintMultilineDraftAdvisor private constructor(
    val scenario: BlueprintMultilineDraftScenario,
    val draft: BlueprintMultilineDraft,
    val selection: BlueprintMultilineDraftSelection,
    val usesScenarioFunds: Boolean,
    val trial: BlueprintMultilineDraftVerdict?,
    val undoOutcome: BlueprintMultilineDraftUndoOutcome?,
) {
    /** The build of one stretch, as its editor picks it. */
    data class Construction(
        val tier: BlueprintMultilineDraftElevationTier,
        val water: BlueprintMultilineDraftWaterCrossing,
        val tracks: BlueprintMultilineDraftTrackCount,
    )

    /** One editor per station pair, including when two lines share the track. */
    data class Stretch(
        val id: String,
        val lineID: String,
        val number: Int,
        val phase: BlueprintMultilineDraftPhase,
        val from: String,
        val to: String,
        val segment: BlueprintMultilineDraftSegment,
    ) {
        val construction: Construction get() = Construction(segment.tier, segment.water, segment.tracks)
        val trackCredits: Long get() = BlueprintMultilineDraftEngine.trackCredits(segment)
        val landCredits: Long get() = BlueprintMultilineDraftEngine.landCredits(segment)
    }

    private fun with(
        draft: BlueprintMultilineDraft = this.draft,
        selection: BlueprintMultilineDraftSelection = this.selection,
        usesScenarioFunds: Boolean = this.usesScenarioFunds,
        trial: BlueprintMultilineDraftVerdict? = this.trial,
        undoOutcome: BlueprintMultilineDraftUndoOutcome? = this.undoOutcome,
    ) = BlueprintMultilineDraftAdvisor(scenario, draft, selection, usesScenarioFunds, trial, undoOutcome)

    /** iOS `usesScenarioFunds`' setter: any assignment clears the trial. */
    fun withScenarioFunds(uses: Boolean): BlueprintMultilineDraftAdvisor =
        with(usesScenarioFunds = uses, trial = null, undoOutcome = null)

    /** Another catalogue plan, keeping the funding choice; unchanged when the plan is unknown. */
    fun selectScenario(id: String): BlueprintMultilineDraftAdvisor {
        val next = create(id) ?: return this
        return next.with(usesScenarioFunds = usesScenarioFunds)
    }

    fun selectPhase(phase: BlueprintMultilineDraftSelection): BlueprintMultilineDraftAdvisor {
        if (phase == selection) return this
        return with(selection = phase, trial = null, undoOutcome = null)
    }

    val stretches: List<Stretch>
        get() {
            // Match 1577's first owner, so a shared segment never appears twice
            // or gets a second editor/price after its phase has been built.
            val charged = BlueprintMultilineDraftEngine.chargedLines(draft, selection).map { it.id }.toHashSet()
            val seen = HashSet<String>()
            val result = ArrayList<Stretch>()
            for (phase in BlueprintMultilineDraftPhase.entries) {
                for (line in draft.lines) {
                    if (line.phase != phase) continue
                    line.segments.forEachIndexed { index, segment ->
                        val from = line.stationIDs[index]
                        val to = line.stationIDs[index + 1]
                        val key = BlueprintMultilineDraftEngine.pairKey(from, to)
                        if (seen.add(key) && line.id in charged) {
                            result.add(Stretch(key, line.id, index + 1, phase, from, to, segment))
                        }
                    }
                }
            }
            return result
        }

    /** 1577 validates the whole drawing even when only one phase is priced. */
    fun hasHiddenConstructionIssue(result: BlueprintMultilineDraftVerdict): Boolean {
        if (selection == BlueprintMultilineDraftSelection.ALL_PHASES) return false
        return result.blockers.any { issue ->
            when (issue) {
                is BlueprintMultilineDraftIssue.WaterTier -> issue.line !in result.cost.lineIDs
                is BlueprintMultilineDraftIssue.CrossoverSingle -> issue.line !in result.cost.lineIDs
                else -> false
            }
        }
    }

    fun revise(pair: String, choice: Construction): BlueprintMultilineDraftAdvisor {
        val lines = draft.lines.map { line ->
            val segments = line.segments.mapIndexed { index, old ->
                if (BlueprintMultilineDraftEngine.pairKey(line.stationIDs[index], line.stationIDs[index + 1]) != pair) {
                    old
                } else {
                    BlueprintMultilineDraftSegment(old.meters, choice.tier, choice.water, choice.tracks, old.land, old.demolishedBuildings)
                }
            }
            BlueprintMultilineDraftLine(line.id, line.gaugeMm, line.power, line.phase, line.stationIDs, segments, line.crossovers)
        }
        return with(draft = BlueprintMultilineDraft(draft.stations, lines), trial = null, undoOutcome = null)
    }

    /**
     * One credit is one minor unit of money (`balanceCents`). A company in
     * debt has no spendable cash. Do not invent borrowing capacity or a reserve.
     */
    fun ledger(balanceCents: Long): BlueprintMultilineDraftLedger {
        if (usesScenarioFunds) return scenario.ledger
        return BlueprintMultilineDraftLedger(maxOf(0L, balanceCents), 0, 0, 0)
    }

    fun quote(balanceCents: Long): BlueprintMultilineDraftVerdict =
        BlueprintMultilineDraftEngine.commit(draft, ledger(balanceCents), selection)

    fun simulate(balanceCents: Long): BlueprintMultilineDraftAdvisor =
        with(trial = quote(balanceCents), undoOutcome = null)

    fun previewUndo(): BlueprintMultilineDraftAdvisor {
        val current = trial ?: return this
        val receipt = current.receipt ?: return this
        return with(undoOutcome = BlueprintMultilineDraftEngine.undo(receipt, current.ledgerAfter))
    }

    override fun equals(other: Any?): Boolean =
        other is BlueprintMultilineDraftAdvisor &&
            scenario == other.scenario && draft == other.draft && selection == other.selection &&
            usesScenarioFunds == other.usesScenarioFunds && trial == other.trial && undoOutcome == other.undoOutcome

    override fun hashCode(): Int =
        listOf(scenario, draft, selection, usesScenarioFunds, trial, undoOutcome).hashCode()

    companion object {
        /** The plan the planner opens on (iOS `initial`). */
        val initial: BlueprintMultilineDraftAdvisor? get() = create("fullNetworkOnCredit")

        /** The planner on a catalogue plan; `null` when the plan is unknown (iOS `init?(scenarioID:)`). */
        fun create(scenarioID: String): BlueprintMultilineDraftAdvisor? {
            val scenario = BlueprintMultilineDraftSpec.scenarios.firstOrNull { it.id == scenarioID } ?: return null
            val draft = BlueprintMultilineDraftEngine.blueprint(scenario) ?: return null
            return BlueprintMultilineDraftAdvisor(scenario, draft, scenario.selection, false, null, null)
        }

        fun title(language: AdvisorLanguage): String =
            language.pick("Multi-line blueprint planner", "多線藍圖規劃試算器", "複数路線の建設計画シミュレーター")

        fun scenarioTitle(id: String, language: AdvisorLanguage): String = when (id) {
            "phase1Core" -> language.pick("Core lines", "核心路網", "基幹路線")
            "fullNetworkOnCredit" -> language.pick("Six-line network", "六線路網", "6路線の計画")
            "phase2AfterPhase1" -> language.pick("Network expansion", "路網擴建", "路線網の拡張")
            "airportExpress" -> language.pick("Airport express", "機場快線", "空港特急")
            "shortOfFunds" -> language.pick("Limited budget", "預算有限", "予算不足")
            "reserveBreached" -> language.pick("Operating reserve", "營運準備金", "運転資金の予備費")
            "isolatedHalt" -> language.pick("Unserved station", "孤立車站", "孤立した駅")
            "gaugeClash" -> language.pick("Conflicting gauges", "軌距衝突", "軌間の不一致")
            "powerClash" -> language.pick("Conflicting power systems", "供電衝突", "電化方式の不一致")
            "duplicateStation" -> language.pick("Repeated station", "重複車站", "駅の重複")
            "seaBridgeAtGrade" -> language.pick("Sea bridge at grade", "平面跨海橋", "地平の海上橋")
            "crossoverOnSingle" -> language.pick("Single-track crossover", "單線渡線", "単線の渡り線")
            else -> language.pick("Custom blueprint", "自訂藍圖", "独自の建設計画")
        }

        fun phaseTitle(phase: BlueprintMultilineDraftSelection, language: AdvisorLanguage): String = when (phase) {
            BlueprintMultilineDraftSelection.PHASE1_ONLY -> language.pick("Phase 1", "第一期", "第1期")
            BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1 -> language.pick("Phase 2", "第二期", "第2期")
            BlueprintMultilineDraftSelection.ALL_PHASES -> language.pick("All phases", "全部", "全期")
        }

        fun tierTitle(tier: BlueprintMultilineDraftElevationTier, language: AdvisorLanguage): String = when (tier) {
            BlueprintMultilineDraftElevationTier.DEEP_TUNNEL -> language.pick("Deep tunnel (−3)", "深潛隧道（−3）", "大深度トンネル（−3）")
            BlueprintMultilineDraftElevationTier.CUT_AND_COVER ->
                language.pick("Cut-and-cover tunnel (−2)", "淺埋明挖（−2）", "開削トンネル（−2）")
            BlueprintMultilineDraftElevationTier.CUTTING -> language.pick("Cutting (−1)", "路塹（−1）", "切り通し（−1）")
            BlueprintMultilineDraftElevationTier.AT_GRADE -> language.pick("At grade (0)", "平面（0）", "地平（0）")
            BlueprintMultilineDraftElevationTier.EMBANKMENT -> language.pick("Embankment (+1)", "路堤（+1）", "盛土（+1）")
            BlueprintMultilineDraftElevationTier.VIADUCT -> language.pick("Viaduct (+2)", "標準高架（+2）", "高架（+2）")
            BlueprintMultilineDraftElevationTier.HIGH_VIADUCT -> language.pick("High viaduct (+3)", "超高層立交（+3）", "超高架（+3）")
        }

        fun waterTitle(water: BlueprintMultilineDraftWaterCrossing, language: AdvisorLanguage): String = when (water) {
            BlueprintMultilineDraftWaterCrossing.NONE -> language.pick("No water", "無水", "水域なし")
            BlueprintMultilineDraftWaterCrossing.RIVER_BRIDGE -> language.pick("River bridge", "河渠橋", "河川橋")
            BlueprintMultilineDraftWaterCrossing.BAY_SEA_BRIDGE -> language.pick("Sea bridge", "跨海橋", "海上橋")
            BlueprintMultilineDraftWaterCrossing.UNDERWATER_SHIELD_TUNNEL ->
                language.pick("Underwater shield tunnel", "水底盾構隧道", "水底シールドトンネル")
        }

        fun trackTitle(tracks: BlueprintMultilineDraftTrackCount, language: AdvisorLanguage): String = when (tracks) {
            BlueprintMultilineDraftTrackCount.SINGLE -> language.pick("Single track", "單線", "単線")
            BlueprintMultilineDraftTrackCount.DOUBLE -> language.pick("Double track", "複線", "複線")
            BlueprintMultilineDraftTrackCount.QUADRUPLE -> language.pick("Quadruple track", "四軌複複線", "複々線")
        }

        fun reason(issue: BlueprintMultilineDraftIssue, language: AdvisorLanguage): String = when (issue) {
            is BlueprintMultilineDraftIssue.InsufficientFunds -> {
                val amount = AdvisorText.centsText(issue.shortfallCredits)
                language.pick("Short by $amount.", "資金還差 $amount。", "資金が${amount}不足しています。")
            }
            is BlueprintMultilineDraftIssue.ReserveBreached -> {
                val amount = AdvisorText.centsText(issue.shortfallCredits)
                language.pick(
                    "This would use $amount of the operating reserve.",
                    "將動用 $amount 的營運準備金。",
                    "運転資金の予備費を${amount}取り崩すことになります。",
                )
            }
            BlueprintMultilineDraftIssue.EmptySelection -> language.pick(
                "No lines in this phase. Choose another phase.",
                "這一期沒有路線，請改選其他分期。",
                "この工期に該当する路線がありません。別の工期を選んでください。",
            )
            is BlueprintMultilineDraftIssue.IsolatedStation ->
                language.pick("No line serves ${issue.id}.", "沒有路線停靠 ${issue.id}。", "${issue.id}に停車する路線がありません。")
            is BlueprintMultilineDraftIssue.DuplicateStation ->
                language.pick("Station ${issue.id} appears twice.", "車站 ${issue.id} 重複了。", "駅${issue.id}が重複しています。")
            is BlueprintMultilineDraftIssue.GaugeMix ->
                language.pick("Track gauges differ on ${issue.pair}.", "${issue.pair} 的軌距不一致。", "${issue.pair}の軌間が一致しません。")
            is BlueprintMultilineDraftIssue.PowerMix ->
                language.pick("Power systems differ on ${issue.pair}.", "${issue.pair} 的供電方式不一致。", "${issue.pair}の電化方式が一致しません。")
            is BlueprintMultilineDraftIssue.WaterTier -> {
                val section = issue.segment + 1
                language.pick(
                    "Change the crossing or elevation on ${issue.line}, section $section.",
                    "請調整 ${issue.line} 第 $section 段的水域工法或高程。",
                    "${issue.line}の第${section}区間の横断方法か高さを変更してください。",
                )
            }
            is BlueprintMultilineDraftIssue.CrossoverSingle -> {
                val section = issue.segment + 1
                language.pick(
                    "The crossover on ${issue.line}, section $section needs at least two tracks.",
                    "${issue.line} 第 $section 段有渡線，至少需要複線。",
                    "${issue.line}の第${section}区間に渡り線を設置するには複線以上が必要です。",
                )
            }
            // These cannot be produced by the catalogue or its construction pickers.
            is BlueprintMultilineDraftIssue.DuplicateLine, is BlueprintMultilineDraftIssue.IllegalGauge,
            is BlueprintMultilineDraftIssue.TooFewStations, is BlueprintMultilineDraftIssue.SegmentCount,
            is BlueprintMultilineDraftIssue.UnknownStation, is BlueprintMultilineDraftIssue.RepeatStation,
            is BlueprintMultilineDraftIssue.SegmentLength, is BlueprintMultilineDraftIssue.CrossoverSegment,
            is BlueprintMultilineDraftIssue.SharedSegment, is BlueprintMultilineDraftIssue.Unanchored,
            -> language.pick("Check the route and station layout.", "請檢查路線與車站配置。", "経路と駅の配置を確認してください。")
        }
    }
}
