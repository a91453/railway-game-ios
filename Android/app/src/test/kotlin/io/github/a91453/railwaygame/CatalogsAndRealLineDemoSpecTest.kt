package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

/**
 * Decision 2126: `EventVenueCatalog.kt`, `FestivalCatalog.kt`,
 * `RollingStockCatalog.kt` and `RealLineDemoSpec.kt` against iOS.
 *
 * Part 1 is iOS's own tests of the four files, by name. Part 2 reads the
 * Swift sources and holds every row, name, field and number to them, with an
 * FNV-1a 64 lock on each source. Part 3 compares with what the Swift itself
 * answered (compiled and run with Swift 6.4.3 when this was ported).
 */
class CatalogsAndRealLineDemoSpecTest {
    // region Sources and helpers

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun presentation(name: String): String = repository("Sources/GamePresentation/$name.swift")

    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    /** The text from [start] up to [end] after it. */
    private fun slice(text: String, start: String, end: String): String {
        val from = text.indexOf(start)
        assertTrue("no $start", from >= 0)
        val to = text.indexOf(end, from)
        assertTrue("no end of $start", to > from)
        return text.substring(from, to)
    }

    private fun stripSwift(text: String): String =
        text.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }

    private fun fnv64(text: String): String {
        var digest = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return digest.toString(16)
    }

    private fun upper(name: String): String =
        name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase(Locale.ROOT)

    private fun number(text: String): Long = text.replace("_", "").toLong()

    /** iOS's translation table: each English key's Japanese. */
    private val japanese: Map<String, String> by lazy {
        listOf("A_C", "D_K", "L_O", "Other", "P_S", "T_Z")
            .flatMap { presentation("Translations/Japanese_$it").lines() }
            .filter { '\t' in it }.associate { it.substringBefore('\t') to it.substringAfter('\t') }
    }

    private val standardBounds = CatalogWorldBounds.STANDARD

    private fun frame(latitude: Double, longitude: Double): CatalogWorldFrame =
        CatalogWorldFrame(CatalogGeoAnchor.ofDegrees(latitude, longitude)!!, standardBounds)

    /** The rows of GameCore's `TrainTypeCatalog.builtIn`, each as its arguments by name. */
    private val swiftTypes: List<Map<String, String>> by lazy {
        val table = slice(repository("Sources/GameCore/Railway/TrainTypeCatalog.swift"), "public static let builtIn", "\n    ]\n")
            .lines().joinToString("\n") { it.substringBefore("//") }
        table.split(".init(").drop(1).map { row ->
            all("""(\w+): (\([^)]*\)|[^,)\s]+)""", row).associate { (name, value) -> name to value }
        }
    }

    /** A world as GameCore prices it (decision 180), from the Swift table's prices. */
    private inner class TestWorld(
        val economics: Boolean = true,
        val balance: Long = 900_000_000,
        override val offeredTypes: List<RollingStockType> = RollingStockType.offeredWithoutEra,
        val lesson: Int? = null,
        val tracks: Map<Long, RollingStockLineTrack> = emptyMap(),
        val stocks: Map<Long, RollingStockLineStock> = emptyMap(),
    ) : RollingStockWorld {
        private fun row(type: RollingStockType) = swiftTypes[type.ordinal]
        private fun cents(type: RollingStockType, name: String) = number(row(type).getValue(name)) * 100

        override fun lessonUnlocking(type: RollingStockType): Int? = lesson?.let { now ->
            val opens = when (type.family) {
                RollingStockFamily.METRO -> if (type.offer == RollingStockOffer.REFERENCE_MAIN) 1 else 3
                RollingStockFamily.HIGH_SPEED -> 5
                RollingStockFamily.SPECIAL -> 6
                RollingStockFamily.RAILWAY -> if (type.isSightseeing) 9 else 4
            }
            opens.takeIf { it > now }
        }

        override fun purchaseCost(type: RollingStockType, cars: Int): Long =
            if (economics) cents(type, "firstDollars") + cents(type, "carDollars") * (cars - 1) else 45_000_000L + 12_000_000L * (cars - 1)

        override fun carPrice(type: RollingStockType): Long = if (economics) cents(type, "carDollars") else 12_000_000

        override fun dailyRunningCost(type: RollingStockType, cars: Int): Long {
            val weight = if (economics) number(row(type).getValue("operatingPermille")) * cars else 1_000
            return (3_096 * weight + 500) / 1_000 * 100
        }

        override fun canAfford(amount: Long): Boolean = balance >= amount
        override fun lineTrack(line: Long): RollingStockLineTrack = tracks.getValue(line)
        override fun lineStock(line: Long): RollingStockLineStock? = stocks[line]
    }

    /** The demo world of iOS's tests: one price for every type. */
    private val demo = TestWorld(economics = false, balance = 212_640_000)

    private fun track(kind: RollingStockTrackKind, gauge: RollingStockTrackGauge? = RollingStockTrackGauge.CAPE) =
        RollingStockLineTrack(setOf(kind), setOfNotNull(gauge.takeIf { kind.system == RollingStockTrackSystem.CONVENTIONAL }))

    private fun worldWithLine(kind: RollingStockTrackKind) = TestWorld(tracks = mapOf(LINE to track(kind)))

    private fun List<RollingStockCatalog.Entry>.types() = map { it.type }

    // endregion

    // region Part 1: iOS's tests, by name

    // EventVenueCatalogTests

    @Test
    fun theCatalogIsTheToolsFile() {
        val root = StyleJson.parse(repository("tools/event-venues/event_venues.json")) as Map<*, *>
        val rows = root["venues"] as List<*>
        assertEquals(rows.size, EventVenueCatalog.venues.size)
        for ((item, venue) in rows.zip(EventVenueCatalog.venues)) {
            val row = item as Map<*, *>
            fun double(name: String) = (row[name] as StyleJsonNumber).text.toDouble()
            assertEquals(row["id"], venue.id)
            assertEquals(venue.id, row["name"], venue.name)
            assertEquals(venue.id, row["englishName"], venue.englishName)
            assertEquals(venue.id, row["kind"], venue.kind.rawValue)
            assertEquals(venue.id, (row["seats"] as StyleJsonNumber).text.toLong(), venue.seats)
            assertEquals(venue.id, double("lat"), venue.latitude, 1e-9)
            assertEquals(venue.id, double("lon"), venue.longitude, 1e-9)
        }
        assertEquals(EventVenueCatalog.venues.size, EventVenueCatalog.venues.map { it.id }.toSet().size)
    }

    @Test
    fun aMapHoldsTheVenuesInsideIt() {
        val taipei = EventVenueCatalog.venues(frame(25.0505, 121.5507)).map { it.id }
        assertTrue("$taipei", taipei.containsAll(listOf("tw01", "tw02", "tw03")))
        assertFalse("tw19" in taipei)
        assertTrue("tw19" in EventVenueCatalog.venues(frame(22.67, 120.30)).map { it.id })
    }

    @Test
    fun theEventNamesItsVenue() {
        assertEquals("臺北小巨蛋", EventVenueCatalog.venue("tw02")?.title(TRADITIONAL_CHINESE))
        assertEquals("Hong Kong Coliseum", EventVenueCatalog.venue("hk03")?.title(ENGLISH))
        assertNull(EventVenueCatalog.venue("nowhere"))
    }

    // FestivalTextTests

    @Test
    fun theCatalogsPlacesAreSightsAndOnlyThoseOnTheMap() {
        val taipei = CatalogWorldFrame(CatalogGeoAnchor(250_479_308, 1_215_170_046), standardBounds)
        val sites = FestivalCatalog.sites(taipei).map { it.kind }
        assertTrue(FestivalKind.NEW_YEARS_EVE in sites)
        assertFalse("Dajia is 100 km from Taipei", FestivalKind.MAZU_PROCESSION in sites)
        val paris = CatalogWorldFrame(CatalogGeoAnchor(488_566_000, 23_522_000), standardBounds)
        assertTrue(FestivalCatalog.sites(paris).isEmpty())
    }

    @Test
    fun everyFestivalHasBothLanguagesAndTheHoursOnlyWhenNotAllDay() {
        for (kind in FestivalKind.entries) {
            for (language in AdvisorLanguage.entries) {
                assertTrue(kind.title(language).isNotEmpty())
                assertEquals(kind.firstHour == 0 && kind.endHour == 24, kind.hoursText(language).isEmpty())
            }
        }
        assertTrue("20:00 to 24:00" in FestivalKind.NEW_YEARS_EVE.hoursText(ENGLISH))
    }

    // RollingStockCatalogTests

    @Test
    fun theShowroomHasEveryOfferedTypeOnceInItsFamily() {
        val catalog = RollingStockCatalog.of(demo)
        assertEquals(demo.offeredTypes.toSet(), catalog.entries.types().toSet())
        assertEquals(demo.offeredTypes.size, catalog.entries.size)
        for (entry in catalog.entries) {
            assertEquals(entry.type.family, entry.family)
            assertEquals(RollingStockCard.of(entry.type, demo), entry.card)
            assertEquals(entry.type.doorsPerCar, entry.doorsPerCar)
        }
        assertEquals(RollingStockFamily.entries.filter { family -> catalog.entries.any { it.family == family } }, catalog.families)
    }

    @Test
    fun theArrowsGoRoundAFamily() {
        val catalog = RollingStockCatalog.of(demo)
        for (family in catalog.families) {
            val types = catalog.entries(family).types()
            if (types.size <= 1) {
                assertNull(catalog.next(types.single()))
                continue
            }
            assertEquals(types.first(), catalog.next(types.last()))
            assertEquals(types.last(), catalog.previous(types.first()))
            assertEquals(types[1], catalog.next(types.first()))
        }
    }

    @Test
    fun aTrainsFiguresAreTheWorldsPrices() {
        val train = RollingStockCatalog.train(RollingStockType.A, 4, demo)
        assertEquals(RollingStockType.A.capacityPerCar * 4, train.riders)
        assertEquals(demo.purchaseCost(RollingStockType.A, 4), train.price)
        assertEquals(demo.dailyRunningCost(RollingStockType.A, 4), train.daily)
        assertEquals(RollingStockType.A.capacityPerCar * 16, RollingStockCatalog.train(RollingStockType.A, 99, demo).riders)
        assertEquals(RollingStockCatalog.train(RollingStockType.A, 1, demo), RollingStockCatalog.train(RollingStockType.A, 0, demo))
    }

    @Test
    fun theFamiliesNames() {
        assertEquals(listOf("捷運", "鐵路", "高鐵", "特殊"), RollingStockFamily.entries.map { it.title(TRADITIONAL_CHINESE) })
        assertEquals(RollingStockFamily.RAILWAY, RollingStockType.EMU3000.family)
        assertEquals(RollingStockFamily.HIGH_SPEED, RollingStockType.HIGH_SPEED.family)
    }

    @Test
    fun aCarWithNoSizeYetHasOneWindow() {
        assertEquals(1, RollingStockCatalog.sideWindows(0.0, 0.0))
        assertEquals(1, RollingStockCatalog.sideWindows(40.0, 0.0))
        assertEquals(1, RollingStockCatalog.sideWindows(-1.0, -0.45))
        assertEquals(1, RollingStockCatalog.sideWindows(Double.NaN, 10.0))
        assertEquals(1, RollingStockCatalog.sideWindows(Double.POSITIVE_INFINITY, 10.0))
        assertEquals(100, RollingStockCatalog.sideWindows(40.0, 0.001))
        // The quotient itself runs over: one, as the Swift answers.
        assertEquals(1, RollingStockCatalog.sideWindows(1.0, 1e-320))
    }

    @Test
    fun aCarHasAsManyWindowsAsFitAtSevenTenthsOfItsHeight() {
        assertEquals(5, RollingStockCatalog.sideWindows(70.0, 20.0))
        assertEquals(1, RollingStockCatalog.sideWindows(13.0, 20.0))
        assertEquals(3, RollingStockCatalog.sideWindows(33.0, 14.85))
    }

    @Test
    fun theListKeepsAFamilyAndOrdersIt() {
        for (world in listOf(demo, TestWorld())) {
            val catalog = RollingStockCatalog.of(world)
            fun listed(order: RollingStockCatalog.Order) = catalog.listed(null, order, 4, false, world)
            assertEquals(catalog.entries, listed(RollingStockCatalog.Order.FAMILY))
            assertEquals(
                catalog.entries(RollingStockFamily.RAILWAY),
                catalog.listed(RollingStockFamily.RAILWAY, RollingStockCatalog.Order.FAMILY, 4, false, world),
            )
            val byPrice = listed(RollingStockCatalog.Order.PRICE)
            val prices = byPrice.map { RollingStockCatalog.train(it.type, 4, world).price }
            assertEquals(prices.sorted(), prices)
            assertEquals(catalog.entries.types().toSet(), byPrice.types().toSet())
            val capacities = listed(RollingStockCatalog.Order.CAPACITY).map { it.card.capacityPerCar }
            assertEquals(capacities.sortedDescending(), capacities)
            val speeds = listed(RollingStockCatalog.Order.SPEED).map { it.card.topSpeed }
            assertEquals(speeds.sortedDescending(), speeds)
            val hourly = listed(RollingStockCatalog.Order.HOURLY_COST).map { RollingStockCatalog.train(it.type, 4, world).hourly }
            assertEquals(hourly.sorted(), hourly)
        }
    }

    @Test
    fun tiesKeepTheMenusOrder() {
        val catalog = RollingStockCatalog.of(demo)
        val menu = catalog.entries.types()
        val byCapacity = catalog.listed(null, RollingStockCatalog.Order.CAPACITY, 4, false, demo)
        val ties = byCapacity.zipWithNext().filter { (a, b) -> a.card.capacityPerCar == b.card.capacityPerCar }
        assertTrue(ties.isNotEmpty())
        for ((a, b) in ties) assertTrue("${a.type} ${b.type}", menu.indexOf(a.type) < menu.indexOf(b.type))
    }

    @Test
    fun onlyAffordableLeavesOutWhatTheCompanyCannotPayFor() {
        val world = TestWorld(balance = 150_000_000)
        val catalog = RollingStockCatalog.of(world)
        val affordable = catalog.listed(null, RollingStockCatalog.Order.FAMILY, 8, true, world)
        for (entry in catalog.entries) {
            val price = RollingStockCatalog.train(entry.type, 8, world).price
            assertEquals("${entry.type}", world.canAfford(price), entry in affordable)
        }
        assertTrue(affordable.isNotEmpty() && affordable.size < catalog.entries.size)
    }

    @Test
    fun theArrowsGoRoundTheList() {
        val list = RollingStockCatalog.of(demo).listed(null, RollingStockCatalog.Order.PRICE, 4, false, demo)
        val first = list.first().type
        val last = list.last().type
        assertEquals(first, RollingStockCatalog.step(list, last, 1))
        assertEquals(last, RollingStockCatalog.step(list, first, -1))
        assertNull(RollingStockCatalog.step(list.take(1), first, 1))
        assertNull(RollingStockCatalog.step(list, RollingStockType.STEAM, 1))
    }

    @Test
    fun theOrdersNames() {
        assertEquals(
            listOf("類別", "價格", "每節人數", "最高速度", "每小時成本"),
            RollingStockCatalog.Order.entries.map { it.title(TRADITIONAL_CHINESE) },
        )
    }

    // CatalogTrackFilterTests

    @Test
    fun aLineOnAGuidewayListsOnlyItsTrain() {
        val world = worldWithLine(RollingStockTrackKind.STRADDLE)
        val catalog = RollingStockCatalog.of(world, LINE)
        assertEquals(listOf(RollingStockType.MONORAIL), catalog.entries.types())
        assertEquals(listOf(RollingStockFamily.SPECIAL), catalog.families)
        assertEquals(RollingStockType.MONORAIL, catalog.firstOpen)
        assertFalse(catalog.carriesStandardCar)
        assertEquals("只列這條線的軌道跑得了的車種。", catalog.trackNote(TRADITIONAL_CHINESE))
        assertEquals(
            listOf(RollingStockType.MONORAIL), catalog.listed(null, RollingStockCatalog.Order.PRICE, 4, false, world).types(),
        )
    }

    @Test
    fun aLineOnOrdinaryTrackListsNoGuidewayTrain() {
        val world = worldWithLine(RollingStockTrackKind.CONVENTIONAL)
        val catalog = RollingStockCatalog.of(world, LINE)
        assertTrue(catalog.entries.isNotEmpty())
        assertTrue(catalog.entries.none { it.type in GUIDED })
        assertEquals(
            world.offeredTypes.filter { it !in GUIDED && RollingStockLineTrack.runs(it, RollingStockTrackGauge.CAPE) }.toSet(),
            catalog.entries.types().toSet(),
        )
        assertFalse("the high-speed set needs Shinkansen-size track", RollingStockType.HIGH_SPEED in catalog.entries.types())
        assertTrue(catalog.carriesStandardCar)
        assertEquals("Only the types this line's track carries are listed.", catalog.trackNote(ENGLISH))
        assertEquals("No train type the company can pay for now.", catalog.emptyListText(ENGLISH))
    }

    @Test
    fun aLineOnMountainTrackListsOnlyMountainTrains() {
        val world = TestWorld(tracks = mapOf(LINE to track(RollingStockTrackKind.MOUNTAIN, RollingStockTrackGauge.FOREST)))
        val catalog = RollingStockCatalog.of(world, LINE)
        assertEquals(listOf(RollingStockType.ALISHAN), catalog.entries.types())
        assertTrue(catalog.entries.all { it.type.climbsMountains })
        assertFalse(catalog.carriesStandardCar)
    }

    @Test
    fun withNoLineEveryTypeIsListed() {
        val world = worldWithLine(RollingStockTrackKind.CONVENTIONAL)
        val catalog = RollingStockCatalog.of(world)
        assertEquals(RollingStockCatalog.of(world, null), catalog)
        assertEquals(world.offeredTypes.toSet(), catalog.entries.types().toSet())
        assertTrue(catalog.carriesStandardCar)
        assertNull(catalog.trackNote(ENGLISH))
        assertEquals("目前沒有買得起的車種。", catalog.emptyListText(TRADITIONAL_CHINESE))
    }

    @Test
    fun anEmptyListSaysTheTrackCarriesNothing() {
        val world = TestWorld(
            offeredTypes = listOf(RollingStockType.STEAM), tracks = mapOf(LINE to track(RollingStockTrackKind.MAGLEV)),
        )
        val catalog = RollingStockCatalog.of(world, LINE)
        assertTrue(catalog.entries.isEmpty())
        assertNull(catalog.firstOpen)
        assertEquals("No train type runs on this line's track.", catalog.emptyListText(ENGLISH))
        assertEquals("沒有車種跑得了這條線的軌道。", catalog.emptyListText(TRADITIONAL_CHINESE))
    }

    /** iOS asks `GameSession`; here, the rule it lists the lines by. */
    @Test
    fun theFleetOffersOnlyTheLinesATrainRunsOn() {
        val beam = track(RollingStockTrackKind.STRADDLE)
        val rails = track(RollingStockTrackKind.CONVENTIONAL)
        assertTrue(beam.carries(RollingStockType.MONORAIL))
        assertFalse(rails.carries(RollingStockType.MONORAIL))
        assertFalse(beam.carries(null))
        assertTrue(rails.carries(null))
        // A line with no way through says no to nothing.
        assertTrue((RollingStockType.entries + null).all { RollingStockLineTrack(emptySet(), emptySet()).carries(it) })
    }

    // CatalogLineStockTests

    @Test
    fun theBoughtLineShowsItsOwnN700SAndWalksItsTrackOnce() {
        val kamome = RollingStockLineStock("n700sKamome", setOf(RollingStockType.HIGH_SPEED)) {
            it.pick("N700S Kamome", "N700S かもめ", "N700S かもめ")
        }
        var walks = 0
        val base = TestWorld(
            tracks = mapOf(LINE to track(RollingStockTrackKind.CONVENTIONAL, RollingStockTrackGauge.SHINKANSEN)),
            stocks = mapOf(LINE to kamome),
        )
        val world = object : RollingStockWorld by base {
            override fun lineTrack(line: Long): RollingStockLineTrack = base.lineTrack(line).also { walks += 1 }
        }
        val catalog = RollingStockCatalog.of(world, LINE)
        assertEquals("the track is asked for once, not once a type", 1, walks)
        val highSpeed = catalog.entries.single { it.type == RollingStockType.HIGH_SPEED }
        assertEquals("n700sKamome", highSpeed.portraitKey)
        assertEquals("高鐵列車（N700S かもめ）", highSpeed.title(TRADITIONAL_CHINESE))
        assertEquals("High-speed set (N700S Kamome)", highSpeed.title(ENGLISH))
        assertEquals("高速鉄道車両 (N700S かもめ)", highSpeed.title(JAPANESE))
        val others = catalog.entries.filter { it.type != RollingStockType.HIGH_SPEED }
        assertTrue(others.isNotEmpty())
        for (entry in others) {
            assertNull(entry.stock)
            assertEquals(entry.type.code, entry.portraitKey)
            assertEquals(entry.type.title(ENGLISH), entry.title(ENGLISH))
        }
        assertTrue(RollingStockCatalog.of(world).entries.all { it.stock == null })
        // A line with no trains has no stock to show; a set without a name leaves the type's.
        val none = TestWorld(tracks = base.tracks, stocks = mapOf(LINE to kamome.copy(types = emptySet())))
        assertTrue(RollingStockCatalog.of(none, LINE).entries.all { it.stock == null })
        assertEquals("高鐵列車", highSpeed.copy(stock = kamome.copy(name = null)).title(TRADITIONAL_CHINESE))
    }

    // The demos' tests that read only the spec

    @Test
    fun aDepotsLinesFollowTheKindsNamesNotTheirOrder() {
        val kinds = RealLineDemos.highSpeed.kinds
        val (nangang, liujia, wuri) = RealLineDemos.highSpeed.depots
        assertEquals(listOf(0, 1), nangang.lineIndices(kinds))
        assertEquals(listOf(2), liujia.lineIndices(kinds))
        assertEquals(listOf(2, 1), nangang.lineIndices(kinds.reversed()))
        assertEquals(listOf(0), liujia.lineIndices(kinds.reversed()))
        assertNull("Wuri keeps every line's sets", wuri.lineIndices(kinds))
        // `testADepotKeepingAnUnknownLineThrows`: a name no kind has.
        assertNull(nangang.copy(lines = listOf("THSR Seven Stops")).lineIndices(kinds))
    }

    @Test
    fun theRealFareTableHoldsTogether() {
        val table = RealLineDemos.highSpeedFaresInDollars
        assertEquals(RealLineDemos.highSpeed.stationNames.size, table.size)
        for ((i, row) in table.withIndex()) {
            assertEquals(table.size, row.size)
            assertEquals(0L, row[i])
            for (j in row.indices) {
                assertEquals("$i–$j either way", table[j][i], row[j])
                if (j > i + 1) assertTrue("$i: $j is farther", row[j] > row[j - 1])
                if (j < i - 1) assertTrue("$i: $j is farther", row[j] > row[j + 1])
            }
        }
        assertEquals(153_000L, RealLineDemos.highSpeed.fares!![0][11])
    }

    @Test
    fun everyVenueAndAttractionHasAJapaneseTranslationEntry() {
        for (venue in EventVenueCatalog.venues) {
            val expected = japanese[venue.englishName]
            assertNotNull("Missing Japanese translation for venue ${venue.englishName}", expected)
            assertEquals(expected, venue.japaneseName)
        }
    }

    @Test
    fun everyIosCatalogTestIsHereByItsName() {
        val files = listOf(
            "GamePresentationStandaloneTests/EventVenueCatalogTests", "GamePresentationStandaloneTests/FestivalTextTests",
            "GamePresentationStandaloneTests/RollingStockCatalogTests", "GamePresentationStandaloneTests/CatalogTrackFilterTests",
            "GamePresentationTests/CatalogLineStockTests",
        )
        val ios = files.flatMap { all("""func test(\w+)\(""", repository("Tests/$it.swift")) }.map { (name) -> name.lowercase(Locale.ROOT) }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name.lowercase(Locale.ROOT) }.toSet()
        // `RealLineStock`'s names of the 3D map's sets, which Android does not have yet.
        assertEquals(listOf("theshinkansensetshavenames"), ios.filter { it !in here })
        assertEquals(25, ios.size)
    }

    // endregion

    // region Part 2: the Swift sources

    @Test
    fun swiftSourceDigestsAreTheOnesPorted() {
        val files = mapOf(
            "EventVenueCatalog" to "823a44f3e80edd6",
            "FestivalCatalog" to "905d957eb5ec5119",
            "RollingStockCatalog" to "709106e1be0b2b20",
            "RealLineDemoSpec" to "80b2a39cc589e5ec",
        )
        assertEquals(files, files.keys.associateWith { fnv64(stripSwift(presentation(it))) })
        // The parts of iOS's demos the two specs are copied from; the rest of those files builds worlds.
        val demo = presentation("HighSpeedDemo")
        val yilan = presentation("TRADemo")
        val spec = "    static let spec = RealLineDemoSpec("
        val parts = listOf(
            slice(demo, spec, "\n    )\n") to "b6c8fc37f8afa152",
            slice(demo, "    static let realDepots = [", "\n    ]\n") to "d0ac02e5d74ab2d0",
            slice(presentation("HighSpeedTimetable"), "    static let kinds: [", "\n    ]\n") to "66ed249ca75aa3b0",
            slice(yilan, "    static let stationNames", "\n    /// What the demo is built from.") to "f87798dfed8e9286",
            slice(yilan, spec, "\n    )\n") to "ddb415e3cde3d3cd",
        )
        assertEquals(parts.map { it.second }, parts.map { fnv64(stripSwift(it.first)) })
    }

    @Test
    fun everyVenueIsTheSwiftRow() {
        val rows = all(
            """Venue\("(\w+)", "([^"]+)", "([^"]+)", \.(\w+), ([\d_]+), ([\d.]+), ([\d.]+)\)""", presentation("EventVenueCatalog"),
        ).map { row ->
            val (id, name, english, kind, seats) = row
            EventVenueCatalog.Venue(
                id, name, english, EventVenueKind.entries.single { it.rawValue == kind }, number(seats),
                row[5].toDouble(), row[6].toDouble(), japanese[english] ?: english,
            )
        }
        assertEquals(31, rows.size)
        assertEquals(rows, EventVenueCatalog.venues)
        val kinds = slice(repository("Sources/GameCore/Passenger/EventVenues.swift"), "public enum EventVenueKind", "public func holds")
        assertEquals(all("""(?m)^    case (\w+)$""", kinds).flatten(), EventVenueKind.entries.map { it.rawValue })
    }

    @Test
    fun everyFestivalIsTheSwiftOne() {
        val core = repository("Sources/GameCore/Passenger/TaiwanFestivals.swift")
        val kinds = all("""(?m)^    case (\w+)$""", slice(core, "public enum FestivalKind", "\n}\n")).flatten()
        assertEquals(kinds, FestivalKind.entries.map { it.rawValue })
        assertEquals(kinds.map(::upper), FestivalKind.entries.map { it.name })

        /** The values of a `switch` over the kinds, by kind. */
        fun values(property: String, value: String): Map<String, List<String>> =
            all("""case ([.\w, ]+): $value""", slice(core, "public var $property:", "\n    }\n"))
                .flatMap { row -> row[0].split(", ").map { it.removePrefix(".") to row.drop(1) } }.toMap()
        val days = values("days", """(\d+)""")
        val notice = values("notice", """(\d+)""")
        val hours = values("hours", """(\d+)\.\.<(\d+)""")
        val names = all("""case \.(\w+): language\.text\("([^"]+)", "([^"]+)"\)""", presentation("FestivalCatalog"))
        assertEquals(kinds, names.map { it[0] })
        for ((kind, name) in FestivalKind.entries.zip(names)) {
            assertEquals(days.getValue(kind.rawValue).single().toLong(), kind.days)
            assertEquals(notice.getValue(kind.rawValue).single().toLong(), kind.notice)
            assertEquals(hours.getValue(kind.rawValue).map { it.toInt() }, listOf(kind.firstHour, kind.endHour))
            assertEquals(listOf(name[1], name[2], japanese.getValue(name[1])), titles(kind::title))
        }
        val template = japanese.getValue(" It draws crowds from {0}:00 to {1}.")
        assertEquals(template.replace("{0}", "17").replace("{1}", "23:00"), FestivalKind.MID_AUTUMN.hoursText(JAPANESE))

        val dates = all("""\[(\d+), (\d+)\], // (\d{4})""", core)
        assertEquals((2025..2100).map { it.toString() }, dates.map { it[2] })
        assertEquals(dates.map { it[0].toInt() to it[1].toInt() }, FestivalKind.lunarDates)

        val places = all("""Place\(kind: \.(\w+), spot: (nil|"\w+"), latitude: ([\d.]+), longitude: ([\d.]+)\)""", presentation("FestivalCatalog"))
        assertEquals(
            places.map { (kind, spot, latitude, longitude) ->
                FestivalCatalog.Place(
                    FestivalKind.valueOf(upper(kind)), spot.trim('"').takeIf { it != "nil" }, latitude.toDouble(), longitude.toDouble(),
                )
            },
            FestivalCatalog.places,
        )
        val sights = all("""Spot\("(\w+)", "([^"]+)", "([^"]+)", \.\w+, \d+, ([\d.]+), ([\d.]+)\)""", presentation("AttractionCatalog"))
            .filter { row -> places.any { it[1] == "\"${row[0]}\"" } }
        assertEquals(
            sights.map { (id, name, english, latitude, longitude) ->
                FestivalCatalog.Spot(id, name, english, latitude.toDouble(), longitude.toDouble())
            }.sortedBy { it.id },
            FestivalCatalog.spots,
        )
    }

    @Test
    fun everyTrainTypeIsTheSwiftRow() {
        val nameTable = slice(presentation("DisplayText"), "extension TrainType {", "\n    ]\n")
        val names = all("""(?m)^        "(\w+)": \("([^"]+)", "([^"]+)"\)""", nameTable).associateBy { it[0] }
        val constants = all("""static let (\w+) = TrainType\(listed: "(\w+)"\)""", repository("Sources/GameCore/Railway/TrainType.swift"))
            .associate { (name, code) -> code to name }
        val tourism = repository("Sources/GameCore/Passenger/Tourism.swift")
        val swift = swiftTypes
        assertEquals(33, swift.size)
        assertEquals(swift.map { it.getValue("code").trim('"') }, RollingStockType.entries.map { it.code })
        assertEquals(swift.size, names.size)
        for ((row, type) in swift.zip(RollingStockType.entries)) {
            fun case(name: String): String? = row[name]?.takeIf { it != "nil" }?.let { upper(it.removePrefix(".")) }
            assertEquals(type.code, upper(constants.getValue(type.code)), type.name)
            assertEquals(type.code, case("family"), type.family.name)
            assertEquals(type.code, case("offer"), type.offer.name)
            assertEquals(type.code, number(row.getValue("capacity")), type.capacityPerCar)
            assertEquals(type.code, number(row.getValue("doors")), type.doorsPerCar)
            val (metres, tenths) = row.getValue("carMetres").trim('(', ')').split(", ").map { it.toInt() }
            assertEquals(type.code, metres * 10 + tenths, type.carDecimetres)
            assertEquals(type.code, case("performance")?.let(performances::getValue), type.performance)
            assertEquals(type.code, case("trackSystem") ?: "CONVENTIONAL", type.trackSystem.name)
            assertEquals(type.code, case("gauge")?.let(trainGauges::getValue), type.gauge)
            assertEquals(type.code, row["climbsMountains"] == "true", type.climbsMountains)
            assertEquals(type.code, row["fareClass"]?.let(::number) ?: 1_000L, type.fareClass)
            val legacyLimit = if (row.getValue("overloads") == "true") 1_100L else 1_000L
            assertEquals(type.code, row["loadLimit"]?.let(::number) ?: legacyLimit, type.loadLimit)
            val stars = row["sightseeingStars"]?.let {
                Regex("""static let ${it.removePrefix("Tourism.")} = (\d+)""").find(tourism)!!.groupValues[1].toInt()
            }
            assertEquals(type.code, stars ?: 0, type.sightseeingStars)
            val name = names.getValue(type.code)
            assertEquals(listOf(name[1], name[2], japanese.getValue(name[1])), titles(type::title))
            assertEquals(type, RollingStockType.ofCode(type.code))
        }
        assertNull(RollingStockType.ofCode("NONE"))
        val withdrawn = Regex("""withdrawnFromSale: Set<TrainType> = \[(.+)]""").find(presentation("Scenarios"))!!.groupValues[1]
        assertEquals(withdrawn.split(", ").map { upper(it.removePrefix(".")) }, RollingStockType.withdrawnFromSale.map { it.name })
    }

    private val performances = mapOf(
        "STEAM" to RollingStockPerformance.STEAM, "HIGH_SPEED" to RollingStockPerformance.HIGH_SPEED,
        "EMU3000" to RollingStockPerformance.EMU3000, "EMU100" to RollingStockPerformance.EMU100,
        "E200_CHU_KUANG" to RollingStockPerformance.E200_CHU_KUANG, "E500_CHU_KUANG" to RollingStockPerformance.E500_CHU_KUANG,
        "R100_CHU_KUANG" to RollingStockPerformance.R100_CHU_KUANG, "R200_CHU_KUANG" to RollingStockPerformance.R200_CHU_KUANG,
        "HAI_FENG" to RollingStockPerformance.HAI_FENG, "MING_RI" to RollingStockPerformance.MING_RI,
        "FORMOSA_STAR" to RollingStockPerformance.FORMOSA_STAR, "MIDSUMMER_FORMOSA" to RollingStockPerformance.MIDSUMMER_FORMOSA,
        "FOREST_RAILWAY" to RollingStockPerformance.FOREST_RAILWAY, "TILTING_TAROKO" to RollingStockPerformance.TILTING_TAROKO,
        "TILTING_PUYUMA" to RollingStockPerformance.TILTING_PUYUMA, "EMU800" to RollingStockPerformance.EMU800,
        "PUSH_PULL" to RollingStockPerformance.PUSH_PULL, "DIESEL_EXPRESS" to RollingStockPerformance.DIESEL_EXPRESS,
        "DIESEL_RAILCAR" to RollingStockPerformance.DIESEL_RAILCAR, "METRO_C381" to RollingStockPerformance.METRO_C381,
        "KEIKYU_NEW1000" to RollingStockPerformance.KEIKYU_NEW1000, "STANDARD" to RollingStockPerformance.STANDARD,
    )

    private val trainGauges = mapOf(
        "CAPE" to RollingStockTrainGauge.CAPE, "STANDARD" to RollingStockTrainGauge.STANDARD,
        "SHINKANSEN" to RollingStockTrainGauge.SHINKANSEN, "FOREST" to RollingStockTrainGauge.FOREST,
    )

    @Test
    fun everyPerformanceAndGaugeIsTheSwiftOne() {
        val swift = all("""static let (\w+) = TrainPerformance\(([^)]*(?:\([^)]*\))?[^)]*)\)""", repository("Sources/GameCore/Railway/RunningCurve.swift"))
            .associate { (name, arguments) ->
                val values = all("""(\w+): (\d+)""", arguments).associate { (key, value) -> key to value.toLong() }
                upper(name) to RollingStockPerformance(
                    values.getValue("acceleration"), values.getValue("braking"), values.getValue("topSpeed"),
                    values["alternativeAcceleration"], values["alternativeBraking"],
                    values["deceleration"]?.let { RollingStockPerformance.Coast(it, values.getValue("speedRatio")) },
                )
            }
        for ((name, performance) in performances) assertEquals(name, swift[name], performance)

        val gauges = repository("Sources/GameCore/Railway/TrackGauge.swift")
        assertEquals(
            all("""(?m)^    case (\w+) = ([\d_]+)$""", gauges).map { (name, millimetres) -> upper(name) to number(millimetres).toInt() },
            RollingStockRailGauge.entries.map { it.name to it.millimetres },
        )
        // Every system `ofRealLine` names, asked bare and with a line.
        val body = slice(gauges, "public static func ofRealLine", "\n    }\n")
        val systems = all(""""(\w{2,})"""", body).flatten().toSet()
        assertEquals(34, systems.size)
        for (system in systems) assertNotNull(system, RollingStockTrackGauge.ofRealLine("$system:X"))
        val digest = systems.sorted().flatMap { system -> listOf("", ":A", ":F", ":N", ":O", ":P").map { system + it } }
            .joinToString(",") { "$it=${RollingStockTrackGauge.ofRealLine(it)?.code}" }
        assertEquals("d11e72ad8e675f32", fnv64(digest))
        assertNull(RollingStockTrackGauge.ofRealLine("nope"))
        assertNull(RollingStockTrackGauge.ofRealLine(""))
        assertNull(RollingStockTrackGauge.ofRealLine(":"))
        assertEquals("1067+1435s", MIXED.code)
    }

    @Test
    fun theCatalogsWordsAreTheSwiftOnes() {
        val swift = presentation("RollingStockCatalog")
        fun text(pattern: String): List<List<String>> = all(pattern, swift)
            .map { (_, english, chinese) -> listOf(english, chinese, japanese.getValue(english)) }
        val single = """case \.(\w+): language\.text\("([^"]+)", "([^"]+)"\)"""
        assertEquals(
            text(single),
            RollingStockCatalog.Order.entries.map { titles(it::title) } + RollingStockFamily.entries.map { titles(it::title) },
        )
        val none = RollingStockCatalog(emptyList(), LINE, leavesOutForTrack = true, carriesStandardCar = false)
        val messages = text("""language\.text\((\s*)"([^"\\]+)",\s*"([^"\\]+)"\s*\)""").filter { it[0].endsWith(".") }
        assertEquals(
            messages,
            listOf(titles { none.trackNote(it)!! }, titles(none::emptyListText), titles(none.copy(leavesOutForTrack = false)::emptyListText)),
        )
        assertEquals(all("""(?m)^        case (\w+)$""", swift).flatten(), RollingStockCatalog.Order.entries.map { it.rawValue })
    }

    private fun titles(title: (AdvisorLanguage) -> String): List<String> = AdvisorLanguage.entries.map(title)

    @Test
    fun theSpecHasTheSwiftFieldsAndDefaults() {
        val swift = presentation("RealLineDemoSpec")
        fun fields(text: String, indent: String) =
            all("""(?m)^$indent(?:let|var) (\w+)(?::[^{\n]*)?(?: = .*)?$""", text).flatten()

        fun kotlin(type: Class<*>) = type.declaredFields.filter { !it.isSynthetic && !java.lang.reflect.Modifier.isStatic(it.modifiers) }.map { it.name }
        val kind = slice(swift, "struct Kind", "\n    }\n")
        assertEquals(fields(kind, "        ") + "japanese", kotlin(RealLineDemoSpec.Kind::class.java))
        assertEquals(fields(swift.replace(kind, ""), "    "), kotlin(RealLineDemoSpec::class.java))
        val depot = slice(presentation("HighSpeedDemo"), "    struct RealDepot", "/// Decision 661: the indices")
        assertEquals(fields(depot, "        "), kotlin(RealLineDemoDepot::class.java))

        // The Yilan Line's spec leaves these out; the high-speed demo's these.
        val plain = RealLineDemoSpec(
            path = { _, _ -> emptyList() }, stationNames = emptyList(), stationIDPrefix = "none|", schedule = "", kinds = emptyList(),
            endTrackSides = RealLineDemos.yilan.endTrackSides, islandStations = emptySet(), depots = emptyList(),
            tolerance = 1.0, longestEdge = 1.0, landAt = 0, opensAt = 0,
        )
        assertEquals(1, plain.spareSidings)
        assertEquals(64.0, plain.heightFit, 0.0)
        assertFalse(plain.rampsFollowTrack || plain.keepLeft || plain.followsRealStructures || plain.depotLeads)
        assertNull(plain.fares)
        assertTrue(plain.islandPlatforms.isEmpty() && plain.outerIslandPlatforms.isEmpty())
        assertEquals(RealLineDemoSpec.Ends(0, 0), plain.endIslands)
        assertEquals("no kinds: one car", 1, plain.cars)
        assertNull(plain.gauge)
    }

    @Test
    fun theDemosKindsDepotsAndFaresAreTheSwiftRows() {
        val yilan = presentation("TRADemo")
        val kinds = all(
            """\.init\(english: "([^"]+)", chinese: "([^"]+)", stops: (\w+), models: [^\n]+\n\s*type: (\S+), cars: (\d+), """ +
                """performance: \.(\w+), set: \("([^"]+)", "([^"]+)"\)(, endToEnd: true)?\)""",
            yilan,
        )
        assertEquals(8, kinds.size)
        for ((row, kind) in kinds.zip(RealLineDemos.yilan.kinds)) {
            assertEquals(row[0], kind.english)
            assertEquals(row[1], kind.chinese)
            assertEquals(row[0], row[3].takeIf { it != "nil" }?.let { upper(it.removePrefix(".")) }, kind.type?.name)
            assertEquals(row[0], row[4].toInt(), kind.cars)
            assertEquals(row[0], performances.getValue(upper(row[5])), kind.performance)
            assertEquals(row[0], RealLineDemoSpec.SetName(row[6], row[7]), kind.set)
            assertEquals(row[0], row[8].isNotEmpty(), kind.endToEnd)
            // iOS finds "TRA {0}" in its table.
            assertEquals(japanese.getValue("TRA {0}").replace("{0}", row[0].removePrefix("TRA ")), kind.title(JAPANESE))
        }
        for ((source, spec) in listOf(presentation("HighSpeedDemo") to RealLineDemos.highSpeed, yilan to RealLineDemos.yilan)) {
            val depots = all("""RealDepot\(english: "([^"]+)", chinese: "([^"]+)", latitude: ([\d.]+), longitude: ([\d.]+)""", source)
            assertEquals(
                depots,
                spec.depots.map { listOf(it.english, it.chinese, "%.6f".format(Locale.ROOT, it.latitude), "%.6f".format(Locale.ROOT, it.longitude)) },
            )
            val names = Regex("""static let stationNames = \[([^]]+)]""").find(source)!!.groupValues[1]
            assertEquals(all(""""([^"]+)"""", names).flatten(), spec.stationNames)
        }
        val fares = slice(presentation("HighSpeedFares"), "static let newTaiwanDollars", "\n    ]\n")
        assertEquals(
            all("""\[([\d, ]+)], //""", fares).map { (row) -> row.split(",").map { it.trim().toLong() } },
            RealLineDemos.highSpeedFaresInDollars,
        )
    }

    @Test
    fun kotlinFilesArePure() {
        for (name in listOf("EventVenueCatalog", "FestivalCatalog", "RollingStockCatalog", "RealLineDemoSpec")) {
            val code = StringsAndWiringTestSources.source("$name.kt")
            assertFalse(name, Regex("""\b(android|androidx|java|System)\.|\bRandom\b""").containsMatchIn(code))
            for (import in all("""(?m)^import (\S+)$""", code).flatten()) {
                assertTrue("$name: $import", import.startsWith("kotlin.math.") || import.startsWith("io.github.a91453.railwaygame."))
            }
        }
    }

    // endregion

    // region Part 3: what the Swift answered

    @Test
    fun placesLieWhereTheSwiftPutsThem() {
        val frames = mapOf(
            "taipei" to frame(25.0505, 121.5507), "kaohsiung" to frame(22.67, 120.30), "hongkong" to frame(22.3, 114.18),
            "osaka" to frame(34.69, 135.42), "taichung" to frame(24.3, 120.66), "pingxi" to frame(25.04, 121.75),
            "whole" to RealLineDemos.frame,
        )
        assertEquals(SWIFT_VENUES.keys, frames.keys)
        for ((name, frame) in frames) {
            assertEquals(name, SWIFT_VENUES.getValue(name), EventVenueCatalog.venues(frame).joinToString(" ") { "${it.id}:${it.point.x}:${it.point.y}" })
            assertEquals(name, SWIFT_SITES.getValue(name), FestivalCatalog.sites(frame).joinToString(" ") { "${it.kind.rawValue}:${it.point.x}:${it.point.y}" })
            for (venue in EventVenueCatalog.venues(frame)) {
                val row = EventVenueCatalog.venue(venue.id)!!
                assertEquals(row.kind to row.seats, venue.kind to venue.seats)
            }
        }
    }

    @Test
    fun anchorsAndBoundsRefuseWhatIsNotOnTheEarth() {
        assertNull(CatalogGeoAnchor.ofDegrees(90.1, 0.0))
        assertNull(CatalogGeoAnchor.ofDegrees(Double.NaN, 0.0))
        assertNull(CatalogGeoAnchor.ofDegrees(0.0, Double.POSITIVE_INFINITY))
        assertNull(CatalogGeoAnchor.of(0, CatalogGeoAnchor.LONGITUDE_LIMIT))
        assertEquals(CatalogGeoAnchor(0, -1_700_000_000), CatalogGeoAnchor.ofDegrees(0.0, 190.0))
        assertEquals(CatalogGeoAnchor(0, -1_800_000_000), CatalogGeoAnchor.ofDegrees(0.0, 180.0))
        assertEquals(CatalogGeoAnchor(0, 1_700_000_000), CatalogGeoAnchor.ofDegrees(0.0, -190.0))
        // The north-west edge is in the world, the south-east one is not.
        assertTrue(standardBounds.contains(0.0, 0.0))
        assertFalse(standardBounds.contains(1_048_576.0, 0.0))
        assertFalse(standardBounds.contains(0.0, -0.001))
        assertEquals(listOf(3.0, -3.0, 2.0, 0.0), listOf(2.5, -2.5, 2.4, 0.49999999999999994).map(::roundedHalfAway))
    }

    @Test
    fun festivalsStartOnTheSwiftDays() {
        for (kind in FestivalKind.entries) {
            val starts = (-25L..100L).map(kind::start)
            assertEquals(kind.rawValue, SWIFT_STARTS.getValue(kind.rawValue), fnv64(starts.joinToString(",")))
            for (start in starts) {
                assertTrue(kind.startsOn(start))
                assertFalse(kind.startsOn(start + 1))
            }
        }
        val dates = FestivalKind.entries.map { GameHolidayCalendar.dateOfDay(it.start(0)) }
        assertEquals(listOf(4 to 17, 3 to 3, 12 to 31, 9 to 25), dates.map { it.month to it.day })
        assertEquals("人潮多在 17:00 到 23:00。", FestivalKind.LANTERN_FESTIVAL.hoursText(TRADITIONAL_CHINESE))
        assertEquals(" It draws crowds from 17:00 to 23:00.", FestivalKind.LANTERN_FESTIVAL.hoursText(ENGLISH))
        assertEquals("20:00〜24:00に人出が多くなります。", FestivalKind.NEW_YEARS_EVE.hoursText(JAPANESE))
    }

    @Test
    fun listsAndFiguresAreTheSwiftOnes() {
        val world = TestWorld()
        val catalog = RollingStockCatalog.of(world)
        for ((key, codes) in SWIFT_LISTS) {
            val (order, cars) = key
            assertEquals("$key", codes, catalog.listed(null, order, cars, false, world).joinToString(",") { it.type.code })
        }
        assertEquals(
            SWIFT_TRAINS,
            RollingStockType.entries.map { type ->
                val train = RollingStockCatalog.train(type, 8, world)
                val card = RollingStockCard.of(type, world)
                listOf(train.riders, train.price, train.daily, train.hourly, card.firstCarPrice, card.carPrice, card.dailyCost, card.topSpeed)
                    .joinToString(" ", prefix = "${type.code} ")
            }.let { fnv64(it.joinToString("\n")) },
        )
        assertEquals(
            listOf(0L, 0L, 0L, 100L, 100L, 200L, 12_900L, 430_000L),
            listOf(-5L, 0L, 1_199L, 1_200L, 3_599L, 3_600L, 309_600L, 10_320_000L).map(RollingStockCatalog::hourlyCost),
        )
        assertEquals(
            listOf(4, 4, 2, 2, 2, 1, 1, 4, 4),
            listOf(0.5, 1.0, 1.1, 1.2, 2.19, 2.2, 5.0, Double.NaN, Double.POSITIVE_INFINITY).map(RollingStockCatalog::figureColumns),
        )
    }

    @Test
    fun typesRunOnTheTrackTheSwiftSays() {
        val gauges = with(RollingStockTrackGauge) { listOf(CAPE, STANDARD, SHINKANSEN, FOREST, BROAD) } + MIXED
        fun bits(values: List<Boolean>) = values.joinToString("") { if (it) "1" else "0" }
        for (type in RollingStockType.entries) {
            val kinds = when (type) {
                RollingStockType.MAGLEV -> "00010"
                RollingStockType.SKY_RAIL -> "00001"
                RollingStockType.MONORAIL -> "00100"
                RollingStockType.ALISHAN -> "11000"
                else -> "10000"
            }
            val rails = when (type) {
                RollingStockType.HIGH_SPEED -> "001001"
                RollingStockType.ALISHAN -> "000100"
                RollingStockType.C381, RollingStockType.KEIKYU_NEW1000 -> "011001"
                else -> if (type.gauge == null) "111011" else "100001"
            }
            assertEquals(type.code, kinds, bits(RollingStockTrackKind.entries.map { RollingStockLineTrack.runs(type, it) }))
            assertEquals(type.code, rails, bits(gauges.map { RollingStockLineTrack.runs(type, it) }))
        }
    }

    @Test
    fun aLessonsShutTypesAreListedWithTheLessonThatOpensThem() {
        val catalog = RollingStockCatalog.of(TestWorld(lesson = 4))
        assertEquals(RollingStockType.offeredWithoutEra.size, catalog.entries.size)
        fun opens(type: RollingStockType) = catalog.entries.single { it.type == type }.opensInLesson
        val asked = listOf(
            RollingStockType.A, RollingStockType.EMU800, RollingStockType.HIGH_SPEED, RollingStockType.MAGLEV, RollingStockType.BLUE_TRAIN,
        )
        assertEquals(listOf(null, null, 5, 6, 9), asked.map(::opens))
        assertEquals(RollingStockType.A, catalog.firstOpen)
        // With every type shut, the showroom's first is still shown.
        val shut = TestWorld(offeredTypes = listOf(RollingStockType.MAGLEV, RollingStockType.HIGH_SPEED), lesson = 1)
        assertEquals(RollingStockType.HIGH_SPEED, RollingStockCatalog.of(shut).firstOpen)
        assertFalse(RollingStockCatalog.of(shut).entries.any { it.isOpen })
    }

    @Test
    fun theDemosAreAsTheSwiftBuildsThem() {
        val railways = railways()
        val highSpeed = RealLineDemos.highSpeed
        val yilan = RealLineDemos.yilan
        assertEquals(listOf("thsr_sched", "tra_sched"), listOf(highSpeed.system, yilan.system))
        assertEquals(listOf("1435s", "1067"), listOf(highSpeed.gauge?.code, yilan.gauge?.code))
        for (spec in listOf(highSpeed, yilan)) {
            assertEquals(12, spec.cars)
            assertEquals(13_312L, spec.platformLength)
            assertEquals(21_760.0, spec.sidingRun, 0.0)
            assertTrue(spec.followsRealStructures)
            assertEquals(420L, spec.opensAt)
            assertTrue(spec.kinds.all { kind -> kind.stops == kind.stops.sorted() && kind.stops.all { it in spec.stationNames.indices } })
            // Every station the spec names is in the data.
            for (name in spec.stationNames) assertTrue(name, railways.stations.any { it.id == spec.stationIDPrefix + name })
        }
        fun numbers(spec: RealLineDemoSpec) = listOf(
            spec.tolerance, spec.longestEdge, spec.landAt, spec.rampsFollowTrack, spec.spareSidings, spec.keepLeft, spec.heightFit,
            spec.depotLeads, spec.islandStations, spec.islandPlatforms, spec.outerIslandPlatforms,
            spec.endIslands.north, spec.endIslands.south, spec.endTrackSides.north.east, spec.endTrackSides.north.west,
            spec.endTrackSides.south.east, spec.endTrackSides.south.west, spec.schedule, spec.fares?.size,
        )
        assertEquals(
            listOf(640.0, 256_000.0, 330L, false, 1, false, 128.0, true, setOf(1, 2), setOf(1, 2), setOf(6), 0, 3, 3, 2, 4, 3, "thsr", 12),
            numbers(highSpeed),
        )
        assertEquals(
            listOf(320.0, 128_000.0, 270L, true, 4, true, 64.0, false, setOf(2, 4, 7), setOf(2, 4, 5, 6), emptySet<Int>(), 1, 1, 3, 1, 4, 1, "tra-yilan", null),
            numbers(yilan),
        )
        assertEquals(listOf(0.0, 160_000.0, -217_600.0), yilan.depots.map { it.shift })
        assertEquals(listOf(8, 8, null, null), highSpeed.depots.map { it.sidings })
        assertEquals(listOf(null, 26_880.0, null, null), highSpeed.depots.map { it.trackLength })
        assertEquals(listOf((0..11).toList(), listOf(0, 1, 2, 3, 4, 6, 9, 10, 11), listOf(0, 1, 2, 6, 11)), highSpeed.kinds.map { it.stops })
        val jiaoxi = listOf(0, 2, 4, 7, 9)
        val express = listOf(0, 4, 7, 9)
        assertEquals(
            listOf((0..9).toList(), listOf(0, 2, 4, 7, 8, 9), express, jiaoxi, express, jiaoxi, express, jiaoxi), yilan.kinds.map { it.stops },
        )
        assertEquals(setOf("區間車", "區間快"), yilan.kinds[0].models)
        assertEquals(setOf("自強(PP障)", "自強(PP障12)", "自強(D31)", "自強(商專)", "莒光"), yilan.kinds[7].models)
        assertTrue(highSpeed.kinds.all { it.models == null && it.type == RollingStockType.HIGH_SPEED })
        assertEquals("高鐵 7", highSpeed.kinds[0].set.title(7, TRADITIONAL_CHINESE))
        assertEquals("THSR 7", highSpeed.kinds[0].set.title(7, JAPANESE))
        assertEquals("Wuri Depot", highSpeed.depots[2].title(JAPANESE))
    }

    @Test
    fun theDemosRunAlongTheRealAlignment() {
        val railways = railways()
        fun check(spec: RealLineDemoSpec, count: Int, length: Double, first: CatalogWorldVector, middle: CatalogWorldVector, last: CatalogWorldVector) {
            val path = spec.path(railways, RealLineDemos.frame)
            assertEquals(count, path.size)
            assertEquals(length, path.zipWithNext { a, b -> kotlin.math.hypot(b.x - a.x, b.y - a.y) }.sum(), 0.01)
            for ((expected, point) in listOf(first to path.first(), middle to path[path.size / 2], last to path.last())) {
                assertEquals(expected.x, point.x, 0.01)
                assertEquals(expected.y, point.y, 0.01)
            }
        }
        check(
            RealLineDemos.highSpeed, 978, 22_644_896.42251548, CatalogWorldVector(15477227.242102358, 2131528.3530457877),
            CatalogWorldVector(9101267.840692367, 7933661.289940696), CatalogWorldVector(6835863.764649779, 19100834.043870285),
        )
        check(
            RealLineDemos.yilan, 203, 2_470_919.649845168, CatalogWorldVector(16915435.515228897, 3395397.7401290117),
            CatalogWorldVector(16481552.966163136, 4654795.488475046), CatalogWorldVector(16873394.780103996, 5416765.443045593),
        )
        // Without the line or its stations there is no path.
        for (spec in listOf(RealLineDemos.highSpeed, RealLineDemos.yilan)) {
            assertTrue(spec.path(RealLineDemoRailways(emptyList(), railways.stations), RealLineDemos.frame).isEmpty())
        }
        assertTrue(RealLineDemos.yilan.path(railways.copy(stations = emptyList()), RealLineDemos.frame).isEmpty())
    }

    @Test
    fun aPathIsMeasuredAlongItsWay() {
        fun at(x: Double, y: Double) = CatalogWorldVector(x, y)
        // The second point repeats the first to within a centimetre.
        val path = RealLineDemoPath(listOf(at(0.0, 0.0), at(0.5, 0.0), at(100.0, 0.0), at(100.0, 50.0)))
        assertEquals(3, path.points.size)
        assertEquals(150.0, path.length, 0.0)
        assertEquals(at(100.0, 20.0), path.point(120.0))
        assertEquals(at(0.0, 0.0), path.point(-5.0))
        assertEquals(at(100.0, 50.0), path.point(999.0))
        assertEquals(40.0, path.project(at(40.0, -30.0)), 0.0)
        assertEquals(150.0, path.project(at(100.0, 80.0)), 0.0)
        assertEquals(listOf(at(60.0, 0.0), at(100.0, 0.0), at(100.0, 10.0)), path.points(60.0, 110.0))
        assertEquals(listOf(at(100.0, 0.0), at(100.0, 50.0)), path.points(100.0, 200.0))
        assertEquals(0.0, RealLineDemoPath(listOf(at(1.0, 1.0))).project(at(9.0, 9.0)), 0.0)
    }

    /** The app's own copy of Taiwan's lines and stations, as iOS reads it. */
    private fun railways(): RealLineDemoRailways {
        fun features(name: String): List<Map<*, *>> =
            ((StyleJson.parse(repository("RailwayGameApp/Resources/RealRailways/$name")) as Map<*, *>)["features"] as List<*>).map { it as Map<*, *> }
        fun coordinate(pair: Any?): RealLineDemoRailways.Coordinate {
            val (longitude, latitude) = (pair as List<*>).map { (it as StyleJsonNumber).text.toDouble() }
            return RealLineDemoRailways.Coordinate(latitude, longitude)
        }
        fun coordinates(feature: Map<*, *>) = (feature["geometry"] as Map<*, *>)["coordinates"] as List<*>
        return RealLineDemoRailways(
            features("track_lines.geojson").mapIndexed { index, line ->
                RealLineDemoRailways.Line(index, (line["properties"] as Map<*, *>)["name"] as String, coordinates(line).map(::coordinate))
            },
            features("track_stations.geojson").map { station ->
                val properties = station["properties"] as Map<*, *>
                RealLineDemoRailways.Station("${properties["sys"]}|${properties["name"]}", coordinate(coordinates(station)))
            },
        )
    }

    // endregion

    private companion object {
        const val LINE = 7L
        val GUIDED = setOf(RollingStockType.MONORAIL, RollingStockType.MAGLEV, RollingStockType.SKY_RAIL)

        /** Three-rail track at the Shinkansen's loading gauge. */
        val MIXED = RollingStockTrackGauge(
            setOf(RollingStockRailGauge.STANDARD, RollingStockRailGauge.CAPE), RollingStockLoadingGauge.SHINKANSEN,
        )

        /** `id:x:y` of each venue on a map, by the map. */
        val SWIFT_VENUES = mapOf(
            "taipei" to 
                "tw01:581615:582080 tw02:520590:522742 tw03:530975:530728 tw04:410350:73914 tw05:490835:730224 " +
                "tw06:839483:510887 tw21:959797:481234 tw22:598583:641591",
            "kaohsiung" to "tw17:911563:634896 tw18:491214:290400 tw19:536811:533835 tw20:457187:895159 tw23:514184:967143",
            "hongkong" to 
                "hk01:638692:366020 hk02:635482:340332 hk03:537194:515147 hk04:583263:715347 hk05:517031:701279 " +
                "hk06:474627:647989",
            "osaka" to "jp01:852882:671731 jp02:182419:300709",
            "taichung" to "",
            "pingxi" to "",
            "whole" to 
                "tw01:15076944:2219243 tw02:15015221:2159228 tw03:15025725:2167306 tw04:14903723:1705274 tw05:14985127:2369080 " +
                "tw06:15337757:2147237 tw07:14347048:2228632 tw08:14372475:2230923 tw09:13927448:2275486 tw10:12732237:2517789 " +
                "tw11:13532896:2559370 tw12:11168384:3915412 tw13:9367734:8273062 tw15:8397961:11715025 tw16:6242227:16956232 " +
                "tw17:7238961:19264457 tw18:6821554:18922373 tw19:6866833:19164103 tw20:6787765:19522899 tw21:15459445:2117246 " +
                "tw22:15094106:2279435 tw23:6844363:19594379",
        )

        val SWIFT_SITES = mapOf(
            "taipei" to "newYearsEve:614067:642332 midAutumn:424892:359698",
            "kaohsiung" to "",
            "hongkong" to "",
            "osaka" to "",
            "taichung" to "mazuProcession:287025:201707",
            "pingxi" to "lanternFestival:697149:505337",
            "whole" to "mazuProcession:8965942:7228112 lanternFestival:16494811:2217283 newYearsEve:15109766:2280184 midAutumn:14918431:1994322",
        )

        /** The first days of game years -25 to 100, joined by commas, as FNV-1a 64. */
        val SWIFT_STARTS = mapOf(
            "mazuProcession" to "abf5e6b8101d2cb3",
            "lanternFestival" to "a50cfd9bbadda8c8",
            "newYearsEve" to "8a58fd18b1cd3f3b",
            "midAutumn" to "2cf1a38c7a584733",
        )

        /** A new game's list in each order, for trains of so many cars. */
        val SWIFT_LISTS = mapOf(
            (RollingStockCatalog.Order.FAMILY to 4) to
                "A,B,C,L,D,APM,C381,EMU3000,EMU100,E200CK,E500CK,R100CK,HAIFENG,BLUE,SHANLAN,MINGRI," +
                "STAR,SUMMER,ALISHAN,TAROKO,PUYUMA,EMU800,PUSHPULL,DR3100,DR1000,KEIKYU1000,HSR,MAGLEV,SKYRAIL,MONORAIL",
            (RollingStockCatalog.Order.FAMILY to 8) to
                "A,B,C,L,D,APM,C381,EMU3000,EMU100,E200CK,E500CK,R100CK,HAIFENG,BLUE,SHANLAN,MINGRI," +
                "STAR,SUMMER,ALISHAN,TAROKO,PUYUMA,EMU800,PUSHPULL,DR3100,DR1000,KEIKYU1000,HSR,MAGLEV,SKYRAIL,MONORAIL",
            (RollingStockCatalog.Order.PRICE to 4) to
                "L,APM,DR1000,D,R100CK,A,B,C,C381,ALISHAN,MONORAIL,EMU800,KEIKYU1000,SKYRAIL,E200CK,EMU100," +
                "DR3100,HAIFENG,SHANLAN,BLUE,E500CK,EMU3000,SUMMER,TAROKO,PUYUMA,PUSHPULL,STAR,MINGRI,MAGLEV,HSR",
            (RollingStockCatalog.Order.PRICE to 8) to
                "L,APM,D,DR1000,ALISHAN,R100CK,A,B,C,C381,EMU800,KEIKYU1000,E200CK,MONORAIL,EMU100,DR3100," +
                "SKYRAIL,E500CK,BLUE,HAIFENG,SHANLAN,SUMMER,PUSHPULL,EMU3000,STAR,TAROKO,PUYUMA,MINGRI,MAGLEV,HSR",
            (RollingStockCatalog.Order.CAPACITY to 4) to
                "A,C381,B,L,MAGLEV,D,MONORAIL,C,EMU800,SKYRAIL,APM,KEIKYU1000,DR1000,HSR,PUSHPULL,DR3100," +
                "E200CK,E500CK,R100CK,BLUE,SUMMER,TAROKO,PUYUMA,EMU3000,EMU100,HAIFENG,SHANLAN,ALISHAN,STAR,MINGRI",
            (RollingStockCatalog.Order.CAPACITY to 8) to
                "A,C381,B,L,MAGLEV,D,MONORAIL,C,EMU800,SKYRAIL,APM,KEIKYU1000,DR1000,HSR,PUSHPULL,DR3100," +
                "E200CK,E500CK,R100CK,BLUE,SUMMER,TAROKO,PUYUMA,EMU3000,EMU100,HAIFENG,SHANLAN,ALISHAN,STAR,MINGRI",
            (RollingStockCatalog.Order.SPEED to 4) to
                "HSR,EMU3000,TAROKO,PUYUMA,EMU800,PUSHPULL,EMU100,E500CK,KEIKYU1000,A,B,C,L,D,APM,E200CK," +
                "HAIFENG,SHANLAN,MINGRI,STAR,DR3100,DR1000,MAGLEV,SKYRAIL,MONORAIL,R100CK,BLUE,SUMMER,C381,ALISHAN",
            (RollingStockCatalog.Order.SPEED to 8) to
                "HSR,EMU3000,TAROKO,PUYUMA,EMU800,PUSHPULL,EMU100,E500CK,KEIKYU1000,A,B,C,L,D,APM,E200CK," +
                "HAIFENG,SHANLAN,MINGRI,STAR,DR3100,DR1000,MAGLEV,SKYRAIL,MONORAIL,R100CK,BLUE,SUMMER,C381,ALISHAN",
            (RollingStockCatalog.Order.HOURLY_COST to 4) to
                "L,APM,A,B,C,C381,EMU800,KEIKYU1000,SKYRAIL,MONORAIL,EMU100,EMU3000,E500CK,D,E200CK,HAIFENG," +
                "SHANLAN,STAR,TAROKO,PUYUMA,PUSHPULL,MINGRI,DR1000,R100CK,BLUE,ALISHAN,DR3100,SUMMER,MAGLEV,HSR",
            (RollingStockCatalog.Order.HOURLY_COST to 8) to
                "L,APM,A,B,C,C381,EMU800,KEIKYU1000,SKYRAIL,MONORAIL,EMU100,EMU3000,E500CK,D,E200CK,HAIFENG," +
                "SHANLAN,STAR,TAROKO,PUYUMA,PUSHPULL,MINGRI,DR1000,R100CK,BLUE,ALISHAN,DR3100,SUMMER,MAGLEV,HSR",
        )

        /** Each type's eight-car train and card in a new game, a line each, as FNV-1a 64. */
        const val SWIFT_TRAINS = "8f76d86b915f5c91"
    }
}
