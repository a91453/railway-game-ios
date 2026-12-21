package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DegradedSignalSingleTrackAdvisor.Target
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1731: the presenters that bridge the build panel, the selected
 * freight train and the selected track into decision 1728's four advisors,
 * in all three languages, with healthy, warning, blocked and empty states,
 * and none of decision 1645's prohibited terms.
 */
class BuildSpecialAdvisorPresentersTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE
    private val languages = listOf(en, zh, ja)

    /** Decisions 1645 and 1670's prohibited terms (`tools/translations/check_terms.py`). */
    private val prohibited = listOf(
        "台湾鉄道", "台北メトロ", "桃園メトロ", "桃園空港メトロ", "新北メトロ", "台中メトロ", "高雄メトロ",
        "香港鉄路", "軽鉄", "折返し", "閉そく", "区間閉鎖",
    )

    private fun assertCleanTerms(texts: List<String>) {
        for (text in texts) {
            for (term in prohibited) assertFalse("'$term' in: $text", text.contains(term))
            assertFalse("abbreviated 端站 in: $text", Regex("(?<!頭)端站").containsMatchIn(text))
            assertTrue("empty text", text.isNotBlank())
        }
    }

    private fun line(key: String, code: String, cost: Long, owned: Boolean = false) = BuyableLineSummary(
        key = key, code = code, defaultName = code, colorRgb = 0x8246AF, stationCount = 10,
        trackLengthMetres = 10_000, costCents = cost, isOwned = owned, isAffordable = true,
        isElevated = false, isLightRail = false, isUnderground = true, initialTrains = 4, carsPerTrain = 6,
        defaultHeadwayMinutes = 6,
    )

    // MARK: - Multi-line blueprint

    private fun blueprint(
        scenario: String = "fullNetworkOnCredit",
        phase: BlueprintMultilineDraftSelection? = null,
        example: Boolean = false,
        balance: Long = 30_000_000_000,
        unlimited: Boolean = false,
        catalog: List<BuyableLineSummary> = emptyList(),
        language: AdvisorLanguage = en,
    ): BlueprintDraftCardState {
        val state = BlueprintDraftPresenter.present(scenario, phase, example, balance, unlimited, catalog, language)
        assertNotNull(scenario, state)
        return state!!
    }

    private fun texts(state: BlueprintDraftCardState): List<String> = listOfNotNull(
        state.title, state.scenarioTitle, state.previousPlanLabel, state.nextPlanLabel, state.badge,
        state.totalLabel, state.totalText, state.fundsLabel, state.fundsText, state.estimateText, state.readiness,
        state.sharedWarning, state.atomicNote, state.catalogDraft?.summary, state.catalogDraft?.verdict,
    ) + state.phases.map { it.title } + state.fundsChoices.map { it.title } + state.blockers + state.notes

    @Test
    fun blueprintWithEnoughCashIsReadyAndChargesTheWholeNetwork() {
        // Decision 1728's pinned trial: NT$ 300 million leaves 6,765,242,500 after 23,234,757,500.
        val state = blueprint()
        assertEquals(23_234_757_500L, state.totalCents)
        assertEquals(6, state.lineCount)
        assertTrue(state.blockers.isEmpty())
        assertTrue(state.status == BlueprintDraftStatus.READY || state.status == BlueprintDraftStatus.READY_WITH_NOTES)
        assertNotEquals(SpecialAdvisorTone.BLOCKED, state.tone)
        assertEquals("Every line in this selection can start at once.", state.readiness)
        assertEquals("2 / 12", state.scenarioPosition)
        assertEquals("NT$ 300,000,000", state.fundsText)
        assertEquals(BlueprintMultilineDraftSelection.ALL_PHASES.raw, state.phases.single { it.selected }.id)
        assertEquals(BlueprintDraftPresenter.FUNDS_COMPANY, state.fundsChoices.single { it.selected }.id)
        assertEquals("所選路線可一次全部開工。", blueprint(language = zh).readiness)
        assertEquals("選んだ路線はすべて同時に着工できます。", blueprint(language = ja).readiness)
    }

    @Test
    fun blueprintOneCentShortStartsNothing() {
        val state = blueprint(balance = 23_234_757_499)
        assertEquals(BlueprintDraftStatus.SHORT_OF_FUNDS, state.status)
        assertEquals(SpecialAdvisorTone.BLOCKED, state.tone)
        assertEquals(listOf("Short by NT$ 0.01."), state.blockers)
        assertEquals("Short of funds", state.badge)
        assertEquals("Nothing starts until the money covers every line.", state.readiness)
        assertEquals(listOf("資金還差 NT$ 0.01。"), blueprint(balance = 23_234_757_499, language = zh).blockers)
        assertEquals(listOf("資金がNT$ 0.01不足しています。"), blueprint(balance = 23_234_757_499, language = ja).blockers)
        // A company in debt has no cash to spend.
        val debt = blueprint(balance = -5_000)
        assertEquals("NT$ 0", debt.fundsText)
        assertEquals(BlueprintDraftStatus.SHORT_OF_FUNDS, debt.status)
    }

    @Test
    fun blueprintExampleFundsUseThePlansLedger() {
        val short = blueprint(scenario = "shortOfFunds", example = true)
        assertEquals(BlueprintDraftStatus.SHORT_OF_FUNDS, short.status)
        assertEquals(listOf("Short by NT$ 25,875,875.00."), short.blockers)
        assertEquals(BlueprintDraftPresenter.FUNDS_EXAMPLE, short.fundsChoices.single { it.selected }.id)
        assertTrue(short.fundsText.contains("credit"))
        val reserve = blueprint(scenario = "reserveBreached", example = true, language = zh)
        assertEquals(BlueprintDraftStatus.SHORT_OF_FUNDS, reserve.status)
        assertEquals(listOf("將動用 NT$ 5,875,875.00 的營運準備金。"), reserve.blockers)
        assertTrue(reserve.fundsText.contains("信用額度"))
        val onCredit = blueprint(example = true, language = ja)
        assertTrue(onCredit.blockers.isEmpty())
        assertTrue("draws on credit", onCredit.notes.any { it.startsWith("融資枠から") })
        assertEquals(BlueprintDraftStatus.READY_WITH_NOTES, onCredit.status)
        assertEquals(SpecialAdvisorTone.WARNING, onCredit.tone)
    }

    @Test
    fun blueprintLayoutProblemsBlock() {
        val gauge = blueprint(scenario = "gaugeClash")
        assertEquals(BlueprintDraftStatus.BLOCKED, gauge.status)
        assertEquals(SpecialAdvisorTone.BLOCKED, gauge.tone)
        assertEquals(listOf("Track gauges differ on S04~S07."), gauge.blockers)
        assertEquals("Nothing starts until the layout is fixed.", gauge.readiness)
        assertEquals("配置需調整", blueprint(scenario = "gaugeClash", language = zh).badge)
        assertEquals("配置の修正が必要", blueprint(scenario = "gaugeClash", language = ja).badge)
        assertEquals(listOf("S04~S07の軌間が一致しません。"), blueprint(scenario = "gaugeClash", language = ja).blockers)
        val bridge = blueprint(scenario = "seaBridgeAtGrade")
        assertEquals(BlueprintDraftStatus.BLOCKED, bridge.status)
        assertEquals(listOf("Change the crossing or elevation on L9, section 1."), bridge.blockers)
    }

    @Test
    fun blueprintEmptyPhaseSaysSo() {
        val empty = blueprint(scenario = "phase1Core", phase = BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1)
        assertEquals(BlueprintDraftStatus.EMPTY, empty.status)
        assertEquals(SpecialAdvisorTone.WARNING, empty.tone)
        assertTrue(empty.blockers.isEmpty())
        assertEquals(0, empty.lineCount)
        assertEquals(0, empty.stretchCount)
        assertEquals("No lines in this phase. Choose another phase.", empty.readiness)
        assertEquals("無路線", blueprint(scenario = "phase1Core", phase = BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1, language = zh).badge)
        assertEquals("路線なし", blueprint(scenario = "phase1Core", phase = BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1, language = ja).badge)
    }

    @Test
    fun blueprintSharedSectionsAreCountedOnceAndWarned() {
        for (id in BlueprintDraftPresenter.scenarioIds) {
            val advisor = BlueprintMultilineDraftAdvisor.create(id)!!
            val shared = BlueprintDraftPresenter.sharedSections(advisor)
            val charged = BlueprintMultilineDraftEngine.chargedLines(advisor.draft, advisor.selection)
            val segments = charged.sumOf { it.segments.size }
            val pairs = charged.flatMap { line ->
                line.segments.indices.map { BlueprintMultilineDraftEngine.pairKey(line.stationIDs[it], line.stationIDs[it + 1]) }
            }.toSet().size
            assertTrue(id, shared <= segments - pairs)
            assertEquals(id, shared > 0, segments > pairs)
            val state = blueprint(scenario = id, example = true)
            assertEquals(id, shared, state.sharedSections)
            assertEquals(id, shared > 0, state.sharedWarning != null)
            if (shared > 0) assertNotEquals(id, BlueprintDraftStatus.READY, state.status)
        }
        // The six-line network has no shared pair; L4 and L7 share S04~S07.
        assertEquals(0, blueprint().sharedSections)
        assertNull(blueprint().sharedWarning)
        val clash = blueprint(scenario = "gaugeClash")
        assertEquals(1, clash.sharedSections)
        assertEquals("1 shared section is built once, by the first line to use it.", clash.sharedWarning)
        assertEquals("1 段共用區段只建一次，由最先使用的路線負擔。", blueprint(scenario = "gaugeClash", language = zh).sharedWarning)
        assertEquals("共用する1区間は、最初に使う路線が一度だけ建設します。", blueprint(scenario = "gaugeClash", language = ja).sharedWarning)
    }

    @Test
    fun blueprintUnlimitedFundsAndUnknownPlan() {
        val sandbox = blueprint(balance = 0, unlimited = true)
        assertTrue(sandbox.blockers.isEmpty())
        assertEquals("Unlimited", sandbox.fundsText)
        assertEquals("無限資金", blueprint(balance = 0, unlimited = true, language = zh).fundsText)
        assertEquals("無制限", blueprint(balance = 0, unlimited = true, language = ja).fundsText)
        assertNull(BlueprintDraftPresenter.present("noSuchPlan", null, false, 0, false, emptyList(), en))
    }

    @Test
    fun blueprintPlanStepsWrapRound() {
        val ids = BlueprintDraftPresenter.scenarioIds
        assertEquals(12, ids.size)
        assertEquals(ids.last(), BlueprintDraftPresenter.step(ids.first(), -1))
        assertEquals(ids.first(), BlueprintDraftPresenter.step(ids.last(), 1))
        assertEquals(ids[1], BlueprintDraftPresenter.step(ids[0], 1))
        assertEquals(ids[1], BlueprintDraftPresenter.step("noSuchPlan", 1))
    }

    @Test
    fun catalogDraftPricesEveryUnbuiltLineTogether() {
        val catalog = listOf(
            line("trtc:R", "R", 10_000),
            line("trtc:G", "G", 25_000),
            line("trtc:BL", "BL", 99_900, owned = true),
        )
        val short = BlueprintDraftPresenter.catalogDraft(catalog, 30_000, false, en)!!
        assertEquals(2, short.lineCount)
        assertEquals(35_000L, short.totalCents)
        assertFalse(short.affordable)
        assertEquals("2 lines not built yet · together NT$ 350", short.summary)
        assertEquals("Short by NT$ 50 to build them all", short.verdict)
        assertEquals("全部興建還差 NT$ 50", BlueprintDraftPresenter.catalogDraft(catalog, 30_000, false, zh)!!.verdict)
        assertEquals("すべて建設するにはNT$ 50不足しています", BlueprintDraftPresenter.catalogDraft(catalog, 30_000, false, ja)!!.verdict)
        val enough = BlueprintDraftPresenter.catalogDraft(catalog, 35_000, false, zh)!!
        assertTrue(enough.affordable)
        assertEquals("現金足以全部興建", enough.verdict)
        assertEquals("尚未興建 2 條 · 合計 NT$ 350", enough.summary)
        assertTrue(BlueprintDraftPresenter.catalogDraft(catalog, -1, true, ja)!!.affordable)
        assertNull(BlueprintDraftPresenter.catalogDraft(catalog.map { it.copy(isOwned = true) }, 0, false, en))
        assertNull(BlueprintDraftPresenter.catalogDraft(emptyList(), 0, false, en))
        // The card carries the same draft.
        assertEquals(short, blueprint(balance = 30_000, catalog = catalog).catalogDraft)
    }

    // MARK: - Airport apron turnaround

    @Test
    fun apronCardAppearsOnlyForAnAirportLine() {
        assertNull(AirportApronPresenter.present(emptyList(), en))
        assertNull(AirportApronPresenter.present(listOf(line("trtc:R", "R", 1)), en))
        assertTrue(AirportApronPresenter.servesAirport("tymc:A"))
        assertTrue(AirportApronPresenter.servesAirport("trtc:BR"))
        assertFalse(AirportApronPresenter.servesAirport("trtc:G"))
    }

    @Test
    fun airportMrtInTheCatalogShowsTaoyuanAsAnExample() {
        val catalog = listOf(line("tymc:A", "A", 1), line("trtc:R", "R", 1))
        val names = mapOf(en to "Taoyuan Airport", zh to "桃園機場", ja to "桃園空港")
        val ready = mapOf(en to "Rail link not built yet", zh to "軌道接駁尚未興建", ja to "鉄道アクセスは未建設")
        val example = mapOf(en to "Example · ", zh to "範例 · ", ja to "例 · ")
        for (language in languages) {
            val card = AirportApronPresenter.present(catalog, language)
            assertNotNull(card)
            card!!
            assertTrue(card.examplesOnly)
            // Both Taoyuan terminals are one apron.
            assertEquals(1, card.rows.size)
            assertEquals(names[language], card.rows.single().name)
            assertTrue(card.rows.single().turnaround, card.rows.single().turnaround.startsWith(example[language]!!))
            assertTrue(card.rows.single().minimumMinutes > 0)
            assertEquals(listOf("A"), card.links.map { it.code })
            assertEquals(names[language], card.links.single().airportName)
            assertEquals(ready[language], card.links.single().readiness)
            assertCleanTerms(listOf(card.title, card.note) + card.rows.flatMap { listOf(it.name, it.turnaround, it.adjacent, it.capacity, it.badge) } +
                card.links.flatMap { listOf(it.airportName, it.readiness) })
        }
    }

    @Test
    fun wenhuLineShowsSongshanAndBothAirportsTogether() {
        val built = AirportApronPresenter.present(listOf(line("trtc:BR", "BR", 1, owned = true)), ja)!!
        assertEquals(listOf("台北松山空港"), built.rows.map { it.name })
        assertEquals("鉄道アクセス開業済み", built.links.single().readiness)
        assertEquals("Rail link built", AirportApronPresenter.present(listOf(line("trtc:BR", "BR", 1, owned = true)), en)!!.links.single().readiness)
        val both = AirportApronPresenter.present(listOf(line("trtc:BR", "BR", 1), line("tymc:A", "A", 1)), zh)!!
        assertEquals(setOf("桃園機場", "臺北松山機場"), both.rows.map { it.name }.toSet())
        assertEquals("停機位與航機折返整備", both.title)
    }

    @Test
    fun worldRoutesBeyondTheStandsBlock() {
        val songshan = ApronAirport(
            id = 7, name = "臺北松山機場", englishName = "Taipei Songshan Airport", japaneseName = "台北松山空港",
            catalogKey = "tsa", firstHour = 6, lastHour = 23, longestRunwayMetres = 2_605,
        )
        val routes = listOf(ApronAirRoute(airport = 7, farAirport = null, aircraft = 50, size = ApronAircraftSize.NARROW_BODY))
        val short = AirportApronPresenter.present(emptyList(), en, listOf(songshan), routes, mapOf("TSA" to 44))!!
        assertFalse(short.examplesOnly)
        assertEquals(SpecialAdvisorTone.BLOCKED, short.tone)
        assertEquals(SpecialAdvisorTone.BLOCKED, short.rows.single().tone)
        assertEquals("Stand shortage", short.rows.single().badge)
        assertTrue(short.rows.single().capacity.contains("Overnight stand shortage · 6"))
        assertEquals("機位不足", AirportApronPresenter.present(emptyList(), zh, listOf(songshan), routes, mapOf("TSA" to 44))!!.rows.single().badge)
        assertEquals("スポット不足", AirportApronPresenter.present(emptyList(), ja, listOf(songshan), routes, mapOf("TSA" to 44))!!.rows.single().badge)
        val roomy = AirportApronPresenter.present(emptyList(), en, listOf(songshan), routes, mapOf("TSA" to 80))!!
        assertNotEquals(SpecialAdvisorTone.BLOCKED, roomy.rows.single().tone)
        assertTrue(roomy.rows.single().capacity.contains("Overnight stands left · 30"))
    }

    // MARK: - Freight tonnage and siding

    private val levelStraight = FreightTonnageTrack.of(0, 1)

    private fun freight(
        region: AdvisorRailRegion,
        cars: Long,
        cargo: Long,
        type: FreightLeadTrainType? = null,
        track: FreightTonnageTrack? = null,
        language: AdvisorLanguage = en,
        freightLine: Boolean? = true,
    ) = FreightTonnagePresenter.present(FreightTrainSnapshot(region, freightLine, type, cars, cargo, track), language)

    private fun ready(state: FreightTonnageCardState): FreightTonnageCardState.Ready {
        assertTrue("$state", state is FreightTonnageCardState.Ready)
        return state as FreightTonnageCardState.Ready
    }

    @Test
    fun freightCardHiddenForPassengerAndEmptyTrains() {
        assertEquals(FreightTonnageCardState.Hidden, FreightTonnagePresenter.present(null, en))
        assertEquals(FreightTonnageCardState.Hidden, freight(AdvisorRailRegion.TAIWAN, 4, 81, freightLine = false))
        assertEquals(FreightTonnageCardState.Hidden, freight(AdvisorRailRegion.TAIWAN, 4, 0, freightLine = null))
        assertTrue(freight(AdvisorRailRegion.TAIWAN, 4, 81, freightLine = null) is FreightTonnageCardState.Ready)
    }

    @Test
    fun freightWithinRatingIsHealthy() {
        val state = ready(freight(AdvisorRailRegion.TAIWAN, 4, 81, track = levelStraight))
        assertEquals(SpecialAdvisorTone.HEALTHY, state.tone)
        assertEquals(SpecialAdvisorTone.HEALTHY, state.tractionTone)
        assertEquals("Within rating", state.badge)
        assertEquals("One locomotive is enough", state.traction)
        assertEquals("Est. train weight 268 t · Equivalent ruling grade 1‰", state.summary)
        assertEquals(4, state.sidingDetails.size)
        val zhState = ready(freight(AdvisorRailRegion.TAIWAN, 4, 81, track = levelStraight, language = zh))
        assertEquals("額定內", zhState.badge)
        assertEquals("單機可牽引", zhState.traction)
        val jaState = ready(freight(AdvisorRailRegion.TAIWAN, 4, 81, track = levelStraight, language = ja))
        assertEquals("けん引定数内", jaState.badge)
        assertEquals("機関車1両でけん引可能", jaState.traction)
    }

    @Test
    fun freightSidingProblemIsAWarning() {
        val long = ready(freight(AdvisorRailRegion.KANSAI, 27, 567))
        assertEquals(SpecialAdvisorTone.HEALTHY, long.tractionTone)
        assertEquals(SpecialAdvisorTone.WARNING, long.shuntingTone)
        assertEquals(SpecialAdvisorTone.WARNING, long.tone)
        assertEquals("Action needed", long.badge)
        assertEquals("Train too long for siding", long.shunting)
        val timber = ready(freight(AdvisorRailRegion.ROVANIEMI, 25, 1_000, language = ja))
        assertEquals("踏切では2回に分けて推進", timber.shunting)
        assertEquals("要対応", timber.badge)
    }

    @Test
    fun freightGradeNeedsAHelperOrIsRejected() {
        val climb = FreightTonnageTrack.of(192, 8_192)
        val taiwan = ready(freight(AdvisorRailRegion.TAIWAN, 20, 800, track = climb))
        val kansai = ready(freight(AdvisorRailRegion.KANSAI, 20, 800, track = climb))
        assertEquals(SpecialAdvisorTone.WARNING, taiwan.tractionTone)
        assertEquals(SpecialAdvisorTone.BLOCKED, kansai.tractionTone)
        assertEquals(SpecialAdvisorTone.BLOCKED, kansai.tone)
        assertEquals("Rejected", kansai.badge)
    }

    @Test
    fun freightAxleLoadRejectsAndUnratableConsistsSaySo() {
        val alishan = ready(freight(AdvisorRailRegion.TAIWAN, 1, 40, type = FreightLeadTrainType.ALISHAN, language = zh))
        assertEquals(SpecialAdvisorTone.BLOCKED, alishan.tone)
        assertEquals("拒收", alishan.badge)
        assertEquals("軸重超限拒收", alishan.traction)
        assertTrue(alishan.sidingDetails.isEmpty())
        assertEquals(SpecialAdvisorTone.WARNING, alishan.shuntingTone)
        assertEquals("運転不可", ready(freight(AdvisorRailRegion.TAIWAN, 1, 40, type = FreightLeadTrainType.ALISHAN, language = ja)).badge)
        val none = freight(AdvisorRailRegion.TAIWAN, 0, 0)
        assertEquals(FreightTonnageCardState.Unavailable("Freight tonnage and siding assessment", "No estimate for this consist"), none)
        val overloaded = freight(AdvisorRailRegion.TAIWAN, 4, 161, language = ja) as FreightTonnageCardState.Unavailable
        assertEquals("この編成では試算できません", overloaded.message)
    }

    // MARK: - Degraded signalling on single track

    private class Railway {
        val nodes = mutableListOf<DegradedSignalNode>()
        val edges = mutableListOf<DegradedSignalTrack>()
        val closed = mutableListOf<Long>()
        val closing = mutableListOf<Long>()
        var country = DegradedSignalNetwork.HOME_COUNTRY

        fun node(x: Long, y: Long): Long {
            val id = nodes.size + 1L
            nodes.add(DegradedSignalNode(id, DegradedSignalPoint(x, y), emptyList()))
            return id
        }

        fun edge(from: Long, to: Long): Long {
            val id = edges.size + 1L
            val a = nodes.first { it.id == from }.position
            val b = nodes.first { it.id == to }.position
            val length = kotlin.math.abs(b.x - a.x) + kotlin.math.abs(b.y - a.y)
            edges.add(DegradedSignalTrack(id, from, to, length, midpoint = DegradedSignalPoint((a.x + b.x) / 2, (a.y + b.y) / 2)))
            for (end in listOf(from, to)) {
                val index = nodes.indexOfFirst { it.id == end }
                nodes[index] = nodes[index].copy(ends = (nodes[index].ends + id).sorted())
            }
            return id
        }

        fun network() = DegradedSignalNetwork(nodes.toList(), edges.toList(), closed.sorted(), closing.sorted(), emptyMap(), country)
    }

    /** Edge 1: 5,400 m along y = 40,000; with `double`, edge 2 runs 5 m beside it. */
    private fun railway(double: Boolean = false): Railway {
        val world = Railway()
        world.edge(world.node(10_000, 40_000), world.node(355_600, 40_000))
        if (double) world.edge(world.node(10_000, 40_320), world.node(355_600, 40_320))
        return world
    }

    private fun signal(world: Railway, target: Target = Target.Edge(1), language: AdvisorLanguage = en): DegradedSignalCardState.Ready {
        val state = DegradedSignalPresenter.present(DegradedSignalSnapshot(world.network(), target), language)
        assertTrue("$state", state is DegradedSignalCardState.Ready)
        return state as DegradedSignalCardState.Ready
    }

    @Test
    fun signalCardHiddenWithoutTrackOrRegion() {
        assertEquals(DegradedSignalCardState.Hidden, DegradedSignalPresenter.present(null, en))
        assertEquals(DegradedSignalCardState.Hidden, DegradedSignalPresenter.present(DegradedSignalSnapshot(DegradedSignalNetwork(), Target.Network), en))
        assertEquals(DegradedSignalCardState.Hidden, DegradedSignalPresenter.present(DegradedSignalSnapshot(railway().network(), Target.Edge(99)), en))
        val elsewhere = railway().apply { country = "DE" }
        assertEquals(DegradedSignalCardState.Hidden, DegradedSignalPresenter.present(DegradedSignalSnapshot(elsewhere.network(), Target.Edge(1)), en))
    }

    @Test
    fun healthySingleTrackComparesFailureAndClosure() {
        val state = signal(railway())
        assertEquals(SpecialAdvisorTone.HEALTHY, state.tone)
        assertEquals("Normal", state.badge)
        assertEquals(DegradedSignalMode.NORMAL.raw, state.current.id)
        assertEquals(
            listOf(SpecialAdvisorTone.WARNING, SpecialAdvisorTone.WARNING, SpecialAdvisorTone.BLOCKED),
            state.comparisons.map { it.tone },
        )
        assertEquals("25 km/h · 838 s · single track up to 3 pairs/h", state.comparisons.first().metrics)
        assertTrue(state.section.contains("Single track"))
        assertEquals(0L, state.comparisons.last().pairsPerHour)
        assertEquals("正常", signal(railway(), language = zh).badge)
        assertEquals("通常", signal(railway(), language = ja).badge)
    }

    @Test
    fun closedSingleTrackIsBlocked() {
        val world = railway().apply { closed.add(1) }
        for ((language, badge) in listOf(en to "Closed", zh to "封閉", ja to "運転見合わせ")) {
            val state = signal(world, language = language)
            assertEquals(SpecialAdvisorTone.BLOCKED, state.tone)
            assertEquals(badge, state.badge)
            assertEquals(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE.raw, state.current.id)
            assertTrue(state.comparisons.isEmpty())
        }
    }

    @Test
    fun oneTrackOfTwoClosedIsDegraded() {
        val world = railway(double = true).apply { closed.add(1) }
        for ((language, badge) in listOf(en to "Degraded", zh to "降級運轉", ja to "縮退運転")) {
            val state = signal(world, language = language)
            assertEquals(SpecialAdvisorTone.HEALTHY, state.current.tone)
            assertEquals(SpecialAdvisorTone.WARNING, state.tone)
            assertEquals(badge, state.badge)
            assertEquals(3, state.comparisons.size)
        }
        assertTrue(signal(world).section.contains("One track remains open"))
        // Both open: double track, healthy.
        val open = signal(railway(double = true))
        assertEquals(SpecialAdvisorTone.HEALTHY, open.tone)
        assertTrue(open.section.contains("Both tracks open"))
    }

    // MARK: - Every language, every state: no prohibited term

    @Test
    fun everyTextIsCleanAndTrilingual() {
        val all = ArrayList<String>()
        val catalog = listOf(line("tymc:A", "A", 10_000), line("trtc:BR", "BR", 10_000, owned = true))
        for (language in languages) {
            for (id in BlueprintDraftPresenter.scenarioIds) {
                for (phase in BlueprintMultilineDraftSelection.entries) {
                    for (example in listOf(false, true)) {
                        all += texts(blueprint(scenario = id, phase = phase, example = example, balance = 1_000, catalog = catalog, language = language))
                    }
                }
            }
            val apron = AirportApronPresenter.present(catalog, language)!!
            all += listOf(apron.title, apron.note) + apron.rows.flatMap { listOf(it.name, it.turnaround, it.adjacent, it.capacity, it.badge) }
            for (state in listOf(
                freight(AdvisorRailRegion.TAIWAN, 4, 81, track = levelStraight, language = language),
                freight(AdvisorRailRegion.KANSAI, 27, 567, language = language),
                freight(AdvisorRailRegion.ROVANIEMI, 25, 1_000, language = language),
                freight(AdvisorRailRegion.HONG_KONG, 10, 300, language = language),
                freight(AdvisorRailRegion.KYUSHU, 10, 300, language = language),
                freight(AdvisorRailRegion.TAIWAN, 1, 40, type = FreightLeadTrainType.ALISHAN, language = language),
            )) {
                val ready = ready(state)
                all += listOf(ready.title, ready.badge, ready.traction, ready.tonnage, ready.summary, ready.shunting, ready.note) + ready.sidingDetails
            }
            for (country in listOf("TW", "HK", "JP", "FI")) {
                for (world in listOf(railway(), railway(double = true).apply { closed.add(1) }, railway().apply { closing.add(1) })) {
                    world.country = country
                    val state = signal(world, language = language)
                    all += listOf(state.title, state.section, state.badge, state.comparisonTitle, state.token, state.bus, state.current.title, state.current.metrics) +
                        state.comparisons.flatMap { listOf(it.title, it.metrics) }
                }
            }
        }
        assertTrue(all.size > 1_000)
        assertCleanTerms(all)
        // The Japanese uses the glossary's spellings.
        val jaSignal = signal(railway(), language = ja)
        assertTrue(jaSignal.comparisons.any { it.title.contains("閉塞") })
        // Each language says it in its own words.
        assertEquals(3, languages.map { blueprint(language = it).title }.toSet().size)
        assertEquals(3, languages.map { signal(railway(), language = it).token }.toSet().size)
        assertEquals(3, languages.map { ready(freight(AdvisorRailRegion.TAIWAN, 4, 81, language = it)).title }.toSet().size)
    }
}
