package io.github.a91453.railwaygame

/**
 * Decision 1731: what the build panel and the train and track cards show from
 * decision 1728's four advisors (multi-line blueprint, airport apron
 * turnaround, freight tonnage and siding, degraded signalling on single
 * track), built from what the panels already hold (the build catalogue, the
 * company's cash, the selected train or track). Pure Kotlin, JVM-testable:
 * the cards only lay these states out; every number and every sentence, in
 * the three [AdvisorLanguage]s, is decided here. No `strings.xml` entry.
 */

/** How a card or a row reads at a glance; the cards map it to a status colour. */
enum class SpecialAdvisorTone { HEALTHY, WARNING, BLOCKED }

// MARK: - Multi-line blueprint (decisions 1577, 1627, 1728)

/** Where the blueprint's trial stands. */
enum class BlueprintDraftStatus {
    /** Every check passes and nothing to watch. */
    READY,

    /** Every check passes, with a credit draw, a slow payback or a shared section to note. */
    READY_WITH_NOTES,

    /** The layout is sound but the money is not there (short, or into the reserve). */
    SHORT_OF_FUNDS,

    /** The drawing itself has to change (gauge, power, a station, a crossing). */
    BLOCKED,

    /** The chosen phase has no line. */
    EMPTY,
}

/** One choice the blueprint card offers (a plan or a phase). */
data class BlueprintDraftChoice(val id: String, val title: String, val selected: Boolean)

/** The build catalogue's lines not built yet, priced as one draft (all of them or none). */
data class BlueprintCatalogDraft(
    val lineCount: Int,
    val totalCents: Long,
    val affordable: Boolean,
    val summary: String,
    val verdict: String,
)

data class BlueprintDraftCardState(
    val title: String,
    val scenarioId: String,
    val scenarioTitle: String,
    /** "3 / 12": which catalogue plan this is. */
    val scenarioPosition: String,
    /** The previous / next plan buttons' spoken names. */
    val previousPlanLabel: String,
    val nextPlanLabel: String,
    val phases: List<BlueprintDraftChoice>,
    val fundsChoices: List<BlueprintDraftChoice>,
    val usesScenarioFunds: Boolean,
    val status: BlueprintDraftStatus,
    val tone: SpecialAdvisorTone,
    val badge: String,
    val lineCount: Int,
    val stretchCount: Int,
    val totalCents: Long,
    val totalLabel: String,
    val totalText: String,
    val fundsLabel: String,
    val fundsText: String,
    /** The selection's riders a day and payback, one line. */
    val estimateText: String,
    val readiness: String,
    /** How many station pairs two charged lines share (built once, by the first). */
    val sharedSections: Int,
    val sharedWarning: String?,
    val blockers: List<String>,
    val notes: List<String>,
    val atomicNote: String,
    val catalogDraft: BlueprintCatalogDraft?,
)

object BlueprintDraftPresenter {
    /** Sandbox money: large enough for any plan, far from `Long` overflow in the ledger's sums. */
    const val UNLIMITED_FUNDS_CENTS = 1_000_000_000_000_000L

    /** The catalogue plans in order, for the card's previous / next buttons. */
    val scenarioIds: List<String> get() = BlueprintMultilineDraftSpec.scenarios.map { it.id }

    /** The plan `step` places after (or before) `current`, wrapping round. */
    fun step(current: String, step: Int): String {
        val ids = scenarioIds
        val index = ids.indexOf(current).coerceAtLeast(0)
        val size = ids.size
        return ids[((index + step) % size + size) % size]
    }

    /** The catalogue's lines not built yet, priced together; `null` when every line is built. */
    fun catalogDraft(
        catalog: List<BuyableLineSummary>,
        balanceCents: Long,
        unlimitedFunds: Boolean,
        language: AdvisorLanguage,
    ): BlueprintCatalogDraft? {
        val open = catalog.filter { !it.isOwned }
        if (open.isEmpty()) return null
        var total = 0L
        for (line in open) total = saturatingAdd(total, maxOf(0L, line.costCents))
        val cash = maxOf(0L, balanceCents)
        val affordable = unlimitedFunds || cash >= total
        val count = open.size
        val totalText = AdvisorText.compactText(total, language)
        val summary = language.pick(
            "$count lines not built yet · together $totalText",
            "尚未興建 $count 條 · 合計 $totalText",
            "未建設の路線 $count 本・合計 $totalText",
        )
        val verdict = if (affordable) {
            language.pick("Cash covers all of them", "現金足以全部興建", "手元資金ですべて建設できます")
        } else {
            val short = AdvisorText.compactText(total - cash, language)
            language.pick(
                "Short by $short to build them all",
                "全部興建還差 $short",
                "すべて建設するには${short}不足しています",
            )
        }
        return BlueprintCatalogDraft(count, total, affordable, summary, verdict)
    }

    /** Station pairs at least two charged lines run over (iOS's shared segments, paid once). */
    fun sharedSections(advisor: BlueprintMultilineDraftAdvisor): Int {
        val charged = BlueprintMultilineDraftEngine.chargedLines(advisor.draft, advisor.selection)
        val owners = HashMap<String, MutableSet<String>>()
        for (line in charged) {
            for (index in line.segments.indices) {
                val key = BlueprintMultilineDraftEngine.pairKey(line.stationIDs[index], line.stationIDs[index + 1])
                owners.getOrPut(key) { HashSet() }.add(line.id)
            }
        }
        return owners.values.count { it.size >= 2 }
    }

    /**
     * The card for the plan `scenarioId` in `phase` (its own phase when
     * null), priced against the company's cash or the plan's example funds.
     * `null` when the plan is not in the catalogue.
     */
    fun present(
        scenarioId: String,
        phase: BlueprintMultilineDraftSelection?,
        useScenarioFunds: Boolean,
        balanceCents: Long,
        unlimitedFunds: Boolean,
        catalog: List<BuyableLineSummary>,
        language: AdvisorLanguage,
    ): BlueprintDraftCardState? {
        var advisor = BlueprintMultilineDraftAdvisor.create(scenarioId) ?: return null
        if (phase != null) advisor = advisor.selectPhase(phase)
        advisor = advisor.withScenarioFunds(useScenarioFunds)
        return present(advisor, balanceCents, unlimitedFunds, catalog, language)
    }

    fun present(
        advisor: BlueprintMultilineDraftAdvisor,
        balanceCents: Long,
        unlimitedFunds: Boolean,
        catalog: List<BuyableLineSummary>,
        language: AdvisorLanguage,
    ): BlueprintDraftCardState {
        val sandbox = unlimitedFunds && !advisor.usesScenarioFunds
        val balance = if (sandbox) UNLIMITED_FUNDS_CENTS else balanceCents
        val verdict = advisor.quote(balance)
        val ledger = advisor.ledger(balance)
        val blockers = verdict.blockers
        val shared = sharedSections(advisor)

        val status = when {
            blockers.any { it == BlueprintMultilineDraftIssue.EmptySelection } -> BlueprintDraftStatus.EMPTY
            blockers.isEmpty() ->
                if (verdict.warnings.isEmpty() && shared == 0) BlueprintDraftStatus.READY else BlueprintDraftStatus.READY_WITH_NOTES
            blockers.all { it is BlueprintMultilineDraftIssue.InsufficientFunds || it is BlueprintMultilineDraftIssue.ReserveBreached } ->
                BlueprintDraftStatus.SHORT_OF_FUNDS
            else -> BlueprintDraftStatus.BLOCKED
        }
        val tone = when (status) {
            BlueprintDraftStatus.READY -> SpecialAdvisorTone.HEALTHY
            BlueprintDraftStatus.READY_WITH_NOTES, BlueprintDraftStatus.EMPTY -> SpecialAdvisorTone.WARNING
            BlueprintDraftStatus.SHORT_OF_FUNDS, BlueprintDraftStatus.BLOCKED -> SpecialAdvisorTone.BLOCKED
        }
        val badge = when (status) {
            BlueprintDraftStatus.READY -> language.pick("Ready to build", "可開工", "着工可能")
            BlueprintDraftStatus.READY_WITH_NOTES -> language.pick("Ready · see notes", "可開工 · 請留意", "着工可能・要確認")
            BlueprintDraftStatus.SHORT_OF_FUNDS -> language.pick("Short of funds", "資金不足", "資金不足")
            BlueprintDraftStatus.BLOCKED -> language.pick("Fix the layout", "配置需調整", "配置の修正が必要")
            BlueprintDraftStatus.EMPTY -> language.pick("No lines", "無路線", "路線なし")
        }
        val readiness = when (status) {
            BlueprintDraftStatus.READY, BlueprintDraftStatus.READY_WITH_NOTES -> language.pick(
                "Every line in this selection can start at once.",
                "所選路線可一次全部開工。",
                "選んだ路線はすべて同時に着工できます。",
            )
            BlueprintDraftStatus.SHORT_OF_FUNDS -> language.pick(
                "Nothing starts until the money covers every line.",
                "資金不足以涵蓋全部路線前，一條都不會開工。",
                "全路線分の資金がそろうまで、どの路線も着工しません。",
            )
            BlueprintDraftStatus.BLOCKED -> language.pick(
                "Nothing starts until the layout is fixed.",
                "配置修正前，一條都不會開工。",
                "配置を直すまで、どの路線も着工しません。",
            )
            BlueprintDraftStatus.EMPTY -> language.pick(
                "No lines in this phase. Choose another phase.",
                "這一期沒有路線，請改選其他分期。",
                "この工期に該当する路線がありません。別の工期を選んでください。",
            )
        }

        val notes = ArrayList<String>()
        for (warning in verdict.warnings) notes.add(warningText(warning, language))
        if (advisor.hasHiddenConstructionIssue(verdict)) {
            notes.add(
                language.pick(
                    "Another phase of this plan also needs a fix before it can be built.",
                    "此藍圖的其他分期也有需要修正的地方。",
                    "この計画の別の工期にも修正が必要な箇所があります。",
                ),
            )
        }
        val sharedWarning = if (shared == 0) {
            null
        } else {
            language.pick(
                if (shared == 1) {
                    "1 shared section is built once, by the first line to use it."
                } else {
                    "$shared shared sections are built once, by the first line to use them."
                },
                "$shared 段共用區段只建一次，由最先使用的路線負擔。",
                "共用する${shared}区間は、最初に使う路線が一度だけ建設します。",
            )
        }

        val payback = verdict.estimate.paybackDays
        val riders = AdvisorText.grouped(verdict.estimate.ridersPerDay)
        val estimateText = if (payback == null) {
            language.pick(
                "About $riders riders a day · does not pay back",
                "每日約 $riders 人次 · 無法回本",
                "1日約${riders}人・投資は回収できません",
            )
        } else {
            val days = AdvisorText.grouped(payback)
            language.pick(
                "About $riders riders a day · pays back in $days days",
                "每日約 $riders 人次 · 約 $days 天回本",
                "1日約${riders}人・約${days}日で投資回収",
            )
        }

        val ids = scenarioIds
        val position = "${ids.indexOf(advisor.scenario.id) + 1} / ${ids.size}"
        val phases = BlueprintMultilineDraftSelection.entries.map {
            BlueprintDraftChoice(it.raw, BlueprintMultilineDraftAdvisor.phaseTitle(it, language), it == advisor.selection)
        }
        val funds = listOf(
            BlueprintDraftChoice(FUNDS_COMPANY, language.pick("Company cash", "公司現金", "自社の資金"), !advisor.usesScenarioFunds),
            BlueprintDraftChoice(FUNDS_EXAMPLE, language.pick("Example funds", "範例資金", "例の資金"), advisor.usesScenarioFunds),
        )
        val fundsText = when {
            sandbox -> language.pick("Unlimited", "無限資金", "無制限")
            advisor.usesScenarioFunds -> {
                val cash = AdvisorText.compactText(ledger.cashCredits, language)
                val credit = AdvisorText.compactText(maxOf(0L, ledger.creditLimitCredits - ledger.creditDrawnCredits), language)
                language.pick("$cash + credit $credit", "$cash + 信用額度 $credit", "$cash + 融資枠 $credit")
            }
            else -> AdvisorText.compactText(ledger.cashCredits, language)
        }

        return BlueprintDraftCardState(
            title = BlueprintMultilineDraftAdvisor.title(language),
            scenarioId = advisor.scenario.id,
            scenarioTitle = BlueprintMultilineDraftAdvisor.scenarioTitle(advisor.scenario.id, language),
            scenarioPosition = position,
            previousPlanLabel = language.pick("Previous plan", "上一個藍圖", "前の計画"),
            nextPlanLabel = language.pick("Next plan", "下一個藍圖", "次の計画"),
            phases = phases,
            fundsChoices = funds,
            usesScenarioFunds = advisor.usesScenarioFunds,
            status = status,
            tone = tone,
            badge = badge,
            lineCount = verdict.cost.lineIDs.size,
            stretchCount = advisor.stretches.size,
            totalCents = verdict.cost.totalCredits,
            totalLabel = language.pick(
                "${verdict.cost.lineIDs.size} lines · total",
                "${verdict.cost.lineIDs.size} 條路線 · 總價",
                "${verdict.cost.lineIDs.size}路線・総額",
            ),
            totalText = AdvisorText.compactText(verdict.cost.totalCredits, language),
            fundsLabel = language.pick("Available", "可用資金", "使える資金"),
            fundsText = fundsText,
            estimateText = estimateText,
            readiness = readiness,
            sharedSections = shared,
            sharedWarning = sharedWarning,
            blockers = blockers.filter { it != BlueprintMultilineDraftIssue.EmptySelection }
                .map { BlueprintMultilineDraftAdvisor.reason(it, language) },
            notes = notes,
            atomicNote = language.pick(
                "All or nothing: if any check fails, no line is built.",
                "全有或全無：任一項檢查不通過，就一條都不建。",
                "一括判定：一つでも条件を満たさなければ、どの路線も建設しません。",
            ),
            catalogDraft = catalogDraft(catalog, balanceCents, unlimitedFunds, language),
        )
    }

    const val FUNDS_COMPANY = "company"
    const val FUNDS_EXAMPLE = "example"

    private fun warningText(warning: BlueprintMultilineDraftWarning, language: AdvisorLanguage): String = when (warning) {
        is BlueprintMultilineDraftWarning.DrawsCredit -> {
            val amount = AdvisorText.compactText(warning.credits, language)
            language.pick(
                "Draws $amount on the credit line.",
                "將動用信用額度 $amount。",
                "融資枠から${amount}を借り入れます。",
            )
        }
        BlueprintMultilineDraftWarning.OperatingLoss -> language.pick(
            "Upkeep would be at least the fares.",
            "維護費將不低於票收。",
            "維持費が運賃収入以上になります。",
        )
        is BlueprintMultilineDraftWarning.SlowPayback -> {
            val days = AdvisorText.grouped(warning.days)
            language.pick(
                "Slow to pay back: $days days.",
                "回本較慢：需 $days 天。",
                "投資回収に${days}日かかります。",
            )
        }
    }

    private fun saturatingAdd(a: Long, b: Long): Long {
        val sum = a + b
        return if (((a xor sum) and (b xor sum)) < 0) Long.MAX_VALUE else sum
    }
}

// MARK: - Airport apron turnaround (decisions 1568, 1630, 1728)

/**
 * A build catalogue line that serves an airport, and the airports it serves
 * (the airport catalogue's names, keys, hours and runways, as iOS's
 * `AirportCatalog` lists them).
 */
data class AirportCatalogLink(
    val key: String,
    val code: String,
    val colorRgb: Int,
    val isOwned: Boolean,
    val airportName: String,
    val readiness: String,
)

data class AirportApronRowState(
    val id: Int,
    val name: String,
    val turnaround: String,
    val adjacent: String,
    val capacity: String,
    val tone: SpecialAdvisorTone,
    val badge: String,
    val minimumMinutes: Long,
)

data class AirportApronCardState(
    val title: String,
    val rows: List<AirportApronRowState>,
    val links: List<AirportCatalogLink>,
    val note: String,
    val tone: SpecialAdvisorTone,
    /** True when no air route serves any airport yet: every row is an example. */
    val examplesOnly: Boolean,
)

object AirportApronPresenter {
    private data class CatalogAirport(val airport: ApronAirport, val english: String, val chinese: String, val japanese: String)

    private val taoyuan1 = ApronAirport(
        id = 1, name = "桃園機場第一航廈", englishName = "Taoyuan Airport Terminal 1", catalogKey = "tpe1",
        firstHour = 0, lastHour = 24, longestRunwayMetres = 3_800,
    )
    private val taoyuan2 = ApronAirport(
        id = 2, name = "桃園機場第二航廈", englishName = "Taoyuan Airport Terminal 2", catalogKey = "tpe2",
        firstHour = 0, lastHour = 24, longestRunwayMetres = 3_800,
    )
    private val songshan = ApronAirport(
        id = 3, name = "臺北松山機場", englishName = "Taipei Songshan Airport", japaneseName = "台北松山空港",
        catalogKey = "tsa", firstHour = 6, lastHour = 23, longestRunwayMetres = 2_605,
    )

    /** The build catalogue's lines that reach an airport: the Airport MRT (Taoyuan) and the Wenhu Line (Songshan). */
    private fun airportsOf(key: String): List<ApronAirport> = when (key) {
        "tymc:A" -> listOf(taoyuan1, taoyuan2)
        "trtc:BR" -> listOf(songshan)
        else -> emptyList()
    }

    private fun airportName(key: String, language: AdvisorLanguage): String = when (key) {
        "tymc:A" -> language.pick("Taoyuan Airport", "桃園機場", "桃園空港")
        else -> language.pick("Taipei Songshan Airport", "臺北松山機場", "台北松山空港")
    }

    /** Whether a catalogue line serves an airport. */
    fun servesAirport(key: String): Boolean = airportsOf(key).isNotEmpty()

    /**
     * The card for the build panel: the world's airports and air routes when
     * the caller has them; otherwise the airports the catalogue's airport
     * lines reach, as examples. `null` when neither gives an airport.
     */
    fun present(
        catalog: List<BuyableLineSummary>,
        language: AdvisorLanguage,
        airports: List<ApronAirport> = emptyList(),
        routes: List<ApronAirRoute> = emptyList(),
        standCounts: Map<String, Int> = emptyMap(),
        region: AdvisorRailRegion? = AdvisorRailRegion.TAIWAN,
    ): AirportApronCardState? {
        val airportLines = catalog.filter { servesAirport(it.key) }
        val links = airportLines.map { line ->
            val readiness = if (line.isOwned) {
                language.pick("Rail link built", "軌道接駁已通車", "鉄道アクセス開業済み")
            } else {
                language.pick("Rail link not built yet", "軌道接駁尚未興建", "鉄道アクセスは未建設")
            }
            AirportCatalogLink(line.key, line.code, line.colorRgb, line.isOwned, airportName(line.key, language), readiness)
        }
        val world = airports.isNotEmpty()
        val source = if (world) airports else airportLines.flatMap { airportsOf(it.key) }.distinctBy { it.id }
        val advisor = AirportApronTurnaroundAdvisor.create(source, if (world) routes else emptyList(), region, language)
            ?: return null
        val card = advisor.card(standCounts)
        if (card.rows.isEmpty()) return null
        val rows = card.rows.map { row ->
            val tone = when {
                row.blocked || row.shortfall -> SpecialAdvisorTone.BLOCKED
                row.lock is RailAirportApronLock.Cap || row.lock == null -> SpecialAdvisorTone.WARNING
                else -> SpecialAdvisorTone.HEALTHY
            }
            val badge = when {
                row.shortfall -> language.pick("Stand shortage", "機位不足", "スポット不足")
                row.blocked -> language.pick("Neighbour stays empty", "鄰位須留空", "隣接スポット使用不可")
                tone == SpecialAdvisorTone.WARNING -> language.pick("Neighbour limited", "鄰位受限", "隣接スポットに制限")
                else -> language.pick("Stands clear", "機位正常", "スポット良好")
            }
            AirportApronRowState(
                id = row.id, name = row.name, turnaround = row.turnaround, adjacent = row.adjacent,
                capacity = row.capacity, tone = tone, badge = badge,
                minimumMinutes = RailAirportApronTurnaroundEngine.ceilDiv(row.minimumSec, RailAirportApronRegistry.SECONDS_PER_MINUTE),
            )
        }
        val tone = when {
            rows.any { it.tone == SpecialAdvisorTone.BLOCKED } -> SpecialAdvisorTone.BLOCKED
            rows.any { it.tone == SpecialAdvisorTone.WARNING } -> SpecialAdvisorTone.WARNING
            else -> SpecialAdvisorTone.HEALTHY
        }
        val examplesOnly = !world || routes.isEmpty()
        return AirportApronCardState(card.title, rows, links, card.note, tone, examplesOnly)
    }
}

// MARK: - Freight tonnage and siding (decisions 1562, 1629, 1728)

/** What the selected train gives the freight card (iOS `Selection`). */
data class FreightTrainSnapshot(
    val region: AdvisorRailRegion,
    /** null when the train has no line; false when the line is a passenger line. */
    val assignedLineIsFreight: Boolean?,
    val leadType: FreightLeadTrainType?,
    val cars: Long,
    val cargoTons: Long,
    /** The route's steepest grade and sharpest curve; null uses the region's corridor. */
    val track: FreightTonnageTrack? = null,
)

sealed interface FreightTonnageCardState {
    /** No train, a passenger train, or an empty train with no line: no card. */
    data object Hidden : FreightTonnageCardState

    /** A freight train the engine cannot rate (no cars, overloaded, beyond its grades). */
    data class Unavailable(val title: String, val message: String) : FreightTonnageCardState

    data class Ready(
        val title: String,
        val tone: SpecialAdvisorTone,
        val badge: String,
        val traction: String,
        val tractionTone: SpecialAdvisorTone,
        val tonnage: String,
        val summary: String,
        val shunting: String,
        val shuntingTone: SpecialAdvisorTone,
        val sidingDetails: List<String>,
        val note: String,
    ) : FreightTonnageCardState
}

object FreightTonnagePresenter {
    fun present(snapshot: FreightTrainSnapshot?, language: AdvisorLanguage): FreightTonnageCardState {
        val train = snapshot ?: return FreightTonnageCardState.Hidden
        if (!FreightTonnageShuntingAdvisor.shows(train.assignedLineIsFreight, train.cargoTons)) return FreightTonnageCardState.Hidden
        val title = FreightTonnageShuntingAdvisor.title(language)
        val advisor = FreightTonnageShuntingAdvisor.estimate(train.region, train.leadType, train.cars, train.cargoTons, train.track)
            ?: return FreightTonnageCardState.Unavailable(title, FreightTonnageShuntingAdvisor.unavailable(language))
        val tractionTone = when (advisor.result.verdict) {
            FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING -> SpecialAdvisorTone.HEALTHY
            FreightTonnageVerdict.REQUIRE_BANKING_HELPER, FreightTonnageVerdict.SPLIT_CONSIST_REQUIRED -> SpecialAdvisorTone.WARNING
            FreightTonnageVerdict.OVER_RATING_REJECTED, FreightTonnageVerdict.AXLE_LOAD_EXCEEDED -> SpecialAdvisorTone.BLOCKED
        }
        val shuntingTone = when {
            advisor.sidingWarning -> SpecialAdvisorTone.WARNING
            advisor.result.shunting == RailFreightShuntingVerdict.NOT_REACHED -> SpecialAdvisorTone.WARNING
            else -> SpecialAdvisorTone.HEALTHY
        }
        val tone = when {
            tractionTone == SpecialAdvisorTone.BLOCKED -> SpecialAdvisorTone.BLOCKED
            tractionTone == SpecialAdvisorTone.WARNING || advisor.sidingWarning -> SpecialAdvisorTone.WARNING
            else -> SpecialAdvisorTone.HEALTHY
        }
        val badge = when (tone) {
            SpecialAdvisorTone.HEALTHY -> language.pick("Within rating", "額定內", "けん引定数内")
            SpecialAdvisorTone.WARNING -> language.pick("Action needed", "需處置", "要対応")
            SpecialAdvisorTone.BLOCKED -> language.pick("Rejected", "拒收", "運転不可")
        }
        return FreightTonnageCardState.Ready(
            title = title,
            tone = tone,
            badge = badge,
            traction = advisor.traction(language),
            tractionTone = tractionTone,
            tonnage = advisor.tonnage(language),
            summary = advisor.summary(language),
            shunting = advisor.shunting(language),
            shuntingTone = shuntingTone,
            sidingDetails = advisor.sidingDetails(language)?.split('\n').orEmpty(),
            note = advisor.note(language),
        )
    }
}

// MARK: - Degraded signalling on single track (decisions 1559, 1635, 1728)

/** What the inspector gives the signalling card: the network snapshot and the selection. */
data class DegradedSignalSnapshot(
    val network: DegradedSignalNetwork,
    val target: DegradedSignalSingleTrackAdvisor.Target,
)

data class DegradedSignalRowState(
    val id: String,
    val title: String,
    val metrics: String,
    val tone: SpecialAdvisorTone,
    val pairsPerHour: Long,
)

sealed interface DegradedSignalCardState {
    /** No rail track selected, or a map outside the four regions: no card. */
    data object Hidden : DegradedSignalCardState

    data class Ready(
        val title: String,
        val section: String,
        val tone: SpecialAdvisorTone,
        val badge: String,
        val current: DegradedSignalRowState,
        val comparisonTitle: String,
        val comparisons: List<DegradedSignalRowState>,
        val token: String,
        val bus: String,
    ) : DegradedSignalCardState
}

object DegradedSignalPresenter {
    fun tone(mode: DegradedSignalMode): SpecialAdvisorTone = when (mode) {
        DegradedSignalMode.NORMAL -> SpecialAdvisorTone.HEALTHY
        DegradedSignalMode.RESTRICTIVE_SIGHT, DegradedSignalMode.SUBSTITUTE_BLOCK -> SpecialAdvisorTone.WARNING
        DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE -> SpecialAdvisorTone.BLOCKED
    }

    private fun row(estimate: DegradedSignalSingleTrackAdvisor.Estimate) =
        DegradedSignalRowState(estimate.id, estimate.title, estimate.metrics, tone(estimate.mode), estimate.pairsPerHour)

    fun present(snapshot: DegradedSignalSnapshot?, language: AdvisorLanguage): DegradedSignalCardState {
        val selection = snapshot ?: return DegradedSignalCardState.Hidden
        val advisor = DegradedSignalSingleTrackAdvisor.advisory(selection.network, selection.target, language)
            ?: return DegradedSignalCardState.Hidden
        val current = row(advisor.current)
        // A selected track that is closed or closing is worth a look even when the signals are healthy.
        val network = selection.network
        val picked = (selection.target as? DegradedSignalSingleTrackAdvisor.Target.Edge)?.id
        val reduced = current.tone == SpecialAdvisorTone.HEALTHY &&
            listOfNotNull(picked, advisor.edge).any { network.isClosed(it) || network.isClosing(it) }
        val tone = if (reduced) SpecialAdvisorTone.WARNING else current.tone
        val badge = when (tone) {
            SpecialAdvisorTone.HEALTHY -> language.pick("Normal", "正常", "通常")
            SpecialAdvisorTone.WARNING -> language.pick("Degraded", "降級運轉", "縮退運転")
            SpecialAdvisorTone.BLOCKED -> language.pick("Closed", "封閉", "運転見合わせ")
        }
        return DegradedSignalCardState.Ready(
            title = advisor.title,
            section = advisor.section,
            tone = tone,
            badge = badge,
            current = current,
            comparisonTitle = advisor.comparisonTitle,
            comparisons = advisor.comparisons.map { row(it) },
            token = advisor.token,
            bus = advisor.bus,
        )
    }
}
