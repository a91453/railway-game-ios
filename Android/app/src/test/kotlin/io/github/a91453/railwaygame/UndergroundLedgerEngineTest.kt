package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/** Decision 1854 on Android: the same rules, bytes and midnight as GameCore's `UndergroundMall.swift`. */
class UndergroundLedgerEngineTest {
    private fun file(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val swift = file("Sources/GameCore/City/UndergroundMall.swift")
    private val code = swift.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private val saved: JsonValue by lazy {
        MultiRegionJsonObject(MultiRegionJson.parse(file("SaveFixtures/v132-underground-mall.json"))).value("world")
    }

    private fun world() = GameWorldCodableEngine.decode(saved, madeBeforeSpacing = false)

    private val a = StationID(1L)
    private val b = StationID(2L)
    private fun link(from: StationLevelKind, to: StationLevelKind, kind: VerticalLinkKind) = VerticalLink(from, to, kind, 0L)

    // region The same rules as GameCore

    @Test
    fun swiftSourceIsTheOnePorted() {
        val hash = MessageDigest.getInstance("SHA-256").digest(code.encodeToByteArray()).joinToString("") { "%02x".format(it) }
        assertEquals("UndergroundMall.swift changed: carry the change over to Kotlin, then update this lock", "35549bd66b489367f541d1efa440b7508373ff286b96f033552d62445f9183b1", hash)
    }

    @Test
    fun rulesAreSwifts() {
        /** The numbers a Swift `switch` gives [names], in their order. */
        fun table(property: String, names: List<String>, from: String): List<Long?> {
            val body = code.substringAfter(from).substringAfter(property).substringBefore("}}")
            return names.map { name -> Regex("\\.$name:(?:Money\\()?([\\d_]+)").find(body)?.groupValues?.get(1)?.replace("_", "")?.toLong() }
        }
        val kinds = VerticalLinkKind.entries.map { it.rawValue }
        val linkCode = "enumVerticalLinkKind"
        assertEquals(kinds, Regex("""case (\w+)\n""").findAll(swift.substringAfter("enum VerticalLinkKind").substringBefore("public var")).map { it.groupValues[1] }.toList())
        assertEquals(table("price:Money{", kinds, linkCode), VerticalLinkKind.entries.map { it.price.amount })
        assertEquals(table("upkeep:Money{", kinds, linkCode), VerticalLinkKind.entries.map { it.upkeep.amount })
        assertEquals(table("capacity:Int64{", kinds, linkCode), VerticalLinkKind.entries.map { it.capacity })
        val styles = UndergroundMallStyle.entries.map { it.rawValue }
        assertEquals(table("pricePerBay:Money{", styles, "enumUndergroundMallStyle"), UndergroundMallStyle.entries.map { it.pricePerBay.amount })
        assertEquals(table("upkeepPerBay:Money{", styles, "enumUndergroundMallStyle"), UndergroundMallStyle.entries.map { it.upkeepPerBay.amount })
    }

    @Test
    fun takingsAreGameCores() {
        assertEquals(0L, UndergroundRules.takings(0L, 6L).amount)
        assertEquals(1_200_000L, UndergroundRules.takings(12_000L, 6L).amount)
        assertEquals(200L * 6_153L, UndergroundRules.takings(10_000L, 8L).amount)
        assertTrue(UndergroundRules.takings(Long.MAX_VALUE, 20L).amount < 200L * 40_000L)
        assertEquals(0L, UndergroundRules.takings(5_000L, 0L).amount)
    }

    @Test
    fun linksAddRoomUpToTheMostAndShortenTheClimb() {
        fun station(vararg links: VerticalLink) = StationUnderground(a, setOf(StationLevelKind.B1), links.toList())
        val direct = link(StationLevelKind.GROUND, StationLevelKind.B3, VerticalLinkKind.DIRECT_ESCALATOR)
        val escalator = link(StationLevelKind.GROUND, StationLevelKind.B1, VerticalLinkKind.ESCALATOR)
        val lift = link(StationLevelKind.GROUND, StationLevelKind.B3, VerticalLinkKind.ACCESSIBLE_LIFT)
        assertEquals(750L, station(direct, escalator, lift).capacity)
        assertEquals(4_000L, StationUnderground(a, emptySet(), List(8) { direct } + List(8) { escalator }).capacity)
        fun climb(vararg links: VerticalLink) = station(*links).climbSeconds(StationLevelKind.GROUND, StationLevelKind.B3)
        assertEquals("the station's own stairs", 90L, climb())
        assertEquals("a lift changes no walk", 90L, climb(lift))
        assertEquals("an escalator down one storey", 80L, climb(escalator))
        assertEquals("straight down", 36L, climb(direct))
        assertEquals("up as down", 36L, station(direct).climbSeconds(StationLevelKind.B3, StationLevelKind.GROUND))
    }

    @Test
    fun aStationsRoomCountsItsLinks() {
        val world = StationExpWorld(
            stations = listOf(StationExpStation(1L), StationExpStation(2L, linkCapacity = 750L), StationExpStation(3L, expansion = StationExpansion.HALL, linkCapacity = 250L)),
        )
        assertEquals(listOf(4_000L, 4_750L, 16_250L), (1L..3L).map { StationExpansionEngine.stationCapacity(world, it) })
        assertEquals(mapOf(2L to 4_750L, 3L to 16_250L), StationExpansionEngine.expandedStationCapacities(world))
    }

    // endregion

    // region Saves

    @Test
    fun theVersion132SaveIsReadAndWrittenAlike() {
        val world = world()
        assertNull(GameWorldCodableEngine.invariantViolation(world))
        val ledger = world.underground
        assertEquals(listOf(1L, 2L, 3L, 4L), ledger.stations.map { it.station.rawValue })
        assertEquals(listOf(6L, 3L), ledger.malls.map { it.bays })
        assertEquals(4L, ledger.nextMallID)
        val written = MultiRegionJsonObject(GameWorldCodableEngine.encodeToJson(world))
        assertEquals(MultiRegionJson.encode(MultiRegionJsonObject(saved).value("underground")), MultiRegionJson.encode(written.value("underground")))
        assertEquals(MultiRegionJson.encode(MultiRegionJsonObject(saved).value("accounts")), MultiRegionJson.encode(written.value("accounts")))
    }

    @Test
    fun aWorldWithNothingUndergroundWritesNothingOfIt() {
        val world = world()
        world.underground = UndergroundLedger.EMPTY
        assertNull(world.worldExtrasBox)
        val json = GameWorldCodableEngine.encodeToJson(world) as JsonValue.Object
        assertFalse("underground" in json.members)
        val empty = JsonValue.Object(json.members + ("underground" to UndergroundLedger.EMPTY.toJson()))
        assertThrows(MultiRegionDecodingException::class.java) { GameWorldCodableEngine.decode(empty, madeBeforeSpacing = false) }
    }

    @Test
    fun aBrokenLedgerIsRefused() {
        fun problem(change: (UndergroundLedger) -> UndergroundLedger): String? {
            val world = world()
            world.underground = change(world.underground)
            return UndergroundLedgerEngine.problem(world)
        }
        fun mall(change: (UndergroundMallSegment) -> UndergroundMallSegment) =
            problem { ledger -> ledger.copy(malls = listOf(change(ledger.malls[0])) + ledger.malls.drop(1)) }
        assertNull(problem { it })
        assertNotNull("a number to come", problem { it.copy(nextMallID = 3L) })
        assertNotNull("twice", problem { it.copy(malls = it.malls + it.malls) })
        assertNotNull("a bay too many", mall { it.copy(bays = it.bays + 1L) })
        assertNotNull("a deep mall", mall { it.copy(level = StationLevelKind.B3) })
        assertNotNull("no such station", mall { it.copy(b = StationID(99L)) })
        assertNotNull("a day to come", mall { it.copy(builtDay = 1_000L) })
        assertNotNull("back on itself", mall { it.copy(path = it.path + it.path.first()) })
        assertNotNull("stations out of order", problem { it.copy(stations = it.stations.reversed()) })
        assertNotNull("a mall's station not listed", problem { it.copy(stations = it.stations.dropLast(1)) })
        assertNotNull("a storey nothing reaches", problem { ledger ->
            ledger.copy(stations = ledger.stations.map { if (it.station == a) it.copy(levels = it.levels + StationLevelKind.B2) else it })
        })
        assertNotNull("nine of a kind", problem { it.updating(a) { List(9) { link(StationLevelKind.GROUND, StationLevelKind.B1, VerticalLinkKind.STAIRS) } } })
        assertNotNull("upwards", problem { it.updating(a) { listOf(link(StationLevelKind.B1, StationLevelKind.GROUND, VerticalLinkKind.STAIRS)) } })
    }

    // endregion

    // region Commands and midnight

    @Test
    fun aStationWithSomethingUnderItStaysAStation() {
        val refused = GameErrorOutcome.Refused(GameError.StationHasUnderground(4L))
        val world = world()
        val before = GameWorldCodableEngine.encode(world)
        assertEquals(refused, GameWorldOperationsEngine.setStationDepot(world, StationID(4L), true))
        assertEquals(refused, GameWorldOperationsEngine.setStationSignal(world, StationID(4L), true))
        assertEquals(before, GameWorldCodableEngine.encode(world))
    }

    @Test
    fun removingAStationTakesWhatIsUnderIt() {
        val world = world()
        UndergroundLedgerEngine.forget(world, b)
        assertEquals("station 3 had only the mall; 4 keeps its stairs", listOf(1L, 4L), world.underground.stations.map { it.station.rawValue })
        assertEquals(emptyList<UndergroundMallSegment>(), world.underground.malls)
        assertEquals("numbers are never used again", 4L, world.underground.nextMallID)
        val kept = world.accounts.assets.filter { it.kind == BuildingSaleAssetKind.UNDERGROUND_MALL || it.kind == BuildingSaleAssetKind.VERTICAL_LINK }
        assertEquals(listOf(4L, 1L, 1L), kept.map { it.owner })
        assertNull(UndergroundLedgerEngine.problem(world))
    }

    @Test
    fun midnightSettlesOneRowInWholeDollars() {
        val time = GameTime(86_400L)
        val path = listOf(CatalogPlanPoint(40_960L, 40_960L), CatalogPlanPoint(61_440L, 40_960L))
        val mall = UndergroundMallSegment(1L, a, b, path, StationLevelKind.B1, 6L, UndergroundMallStyle.SHOPS, 0L)
        val ledger = UndergroundLedger(malls = listOf(mall), nextMallID = 2L)
            .updating(a) { listOf(link(StationLevelKind.GROUND, StationLevelKind.B1, VerticalLinkKind.ESCALATOR)) }
            .updating(b) { listOf(link(StationLevelKind.GROUND, StationLevelKind.B1, VerticalLinkKind.ACCESSIBLE_LIFT)) }
        val rules = WorldRuleModifiers(revenueMultiplierPermille = 777L, maintenanceCostMultiplierPermille = 333L)
        val row = UndergroundLedgerEngine.dailyEntry(ledger, time, rules) { 12_000L }!!
        assertEquals(LedgerEntry.Kind.DAILY_UNDERGROUND, row.kind)
        // GameCore's upkeep of the same mall and links (UndergroundMallTests), and 1,200,000 × 0.777 of takings.
        assertEquals(
            listOf(
                LedgerLine(LedgerItem.UNDERGROUND_MALL_REVENUE, Money(932_400L)),
                LedgerLine(LedgerItem.UNDERGROUND_MALL_UPKEEP, Money(-79_900L)),
                LedgerLine(LedgerItem.VERTICAL_LINK_UPKEEP, Money(-23_300L)),
            ),
            row.breakdown,
        )
        assertEquals(932_400L - 79_900L - 23_300L, row.amount.amount)
        assertTrue(OperationsEngine.isWellFormed(row))
        assertFalse("a wrong sum", OperationsEngine.isWellFormed(row.copy(amount = row.amount + Money(100L))))
        val turned = row.breakdown.map { LedgerLine(it.item, Money.ZERO - it.amount) }
        assertFalse("signs turned", OperationsEngine.isWellFormed(row.copy(amount = Money.ZERO - row.amount, breakdown = turned)))
        assertNull(UndergroundLedgerEngine.dailyEntry(UndergroundLedger.EMPTY, time, rules) { 12_000L })
        assertNull("free play", UndergroundLedgerEngine.dailyEntry(ledger, time, WorldRuleModifiers(noCosts = true, revenueMultiplierPermille = 0L)) { 0L })
    }

    /** Two malls at a station share its walkers by their bays; a passage takes none. */
    @Test
    fun nobodyIsCountedTwice() {
        val path = listOf(CatalogPlanPoint(0L, 0L), CatalogPlanPoint(9_600L, 0L))
        fun mall(id: Long, to: Long, bays: Long, style: UndergroundMallStyle) = UndergroundMallSegment(id, a, StationID(to), path, StationLevelKind.B1, bays, style, 0L)
        val ledger = UndergroundLedger(
            malls = listOf(mall(1L, 2L, 3L, UndergroundMallStyle.SHOPS), mall(2L, 3L, 1L, UndergroundMallStyle.SHOPS), mall(3L, 4L, 9L, UndergroundMallStyle.PASSAGE)),
            nextMallID = 4L,
        )
        val walkers = ledger.malls.map { mall -> UndergroundLedgerEngine.mallDay(ledger, mall, WorldRuleModifiers.STANDARD) { if (it == a) 8_000L else 0L }.walkers }
        assertEquals(listOf(3_000L, 1_000L, 0L), walkers)
    }

    // endregion

    /** Each new refusal reads as it does on iOS, in every language. */
    @Test
    fun refusalsReadAsOnIOS() {
        val text = file("Sources/GamePresentation/DisplayText.swift")
        val japanese = listOf("A_C", "D_K", "L_O", "P_S", "T_Z").joinToString("\n") { file("Sources/GamePresentation/Translations/Japanese_$it.swift") }
        val errors = listOf(
            GameError.InvalidUndergroundMall, GameError.UndergroundMallOverlaps(1L), GameError.UndergroundMallNearTunnel(1L),
            GameError.StationHasNoUndergroundAccess(1L), GameError.UnknownUndergroundMall(1L), GameError.InvalidVerticalLink,
            GameError.StationLevelMissing(1L, StationLevelKind.B1), GameError.VerticalLinkLimitReached(8L), GameError.StationHasUnderground(1L),
        )
        for (error in errors) {
            val (english, chinese, translated) = listOf(
                DisplayTextEngine.DisplayLanguage.ENGLISH, DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE, DisplayTextEngine.DisplayLanguage.JAPANESE,
            ).map { DisplayTextEngine.gameErrorPlayerMessage(error, it) }
            val limited = error is GameError.VerticalLinkLimitReached
            fun source(message: String, mark: String) = if (limited) message.replace("8", mark) else message
            assertTrue(english, source(english, "\\(limit)") in text)
            assertTrue(chinese, source(chinese, "\\(limit)") in text)
            assertTrue(translated, "${source(english, "{0}")}\t${source(translated, "{0}")}" in japanese)
        }
    }
}
